use serde::Serialize;
use std::net::IpAddr;
use std::process::Command;

#[derive(Serialize)]
struct DnsStatus {
    provider: String,
    current: String,
    in_use: String,
    profile: String,
    interface: String,
}

#[derive(Serialize)]
struct DnsSetResult {
    success: bool,
    provider: String,
    dns: String,
}

pub fn handle(args: &[String]) -> Result<(), String> {
    let iface = detect_interface();
    let (uuid, profile) = detect_active_connection(&iface);
    let target = if !uuid.is_empty() {
        uuid.clone()
    } else {
        profile.clone()
    };

    let mut effective_args = args;
    if effective_args.first().map(|s| s.as_str()) == Some("set") {
        effective_args = &effective_args[1..];
    }

    let action = effective_args.first().map(|s| s.as_str()).unwrap_or("get");
    if action == "get" || action == "status" {
        let current_v4 = if !target.is_empty() && target != "--" {
            nmcli_single(&["-e", "no", "-g", "ipv4.dns", "connection", "show", &target])
        } else {
            String::new()
        };
        let current_v6 = if !target.is_empty() && target != "--" {
            nmcli_single(&["-e", "no", "-g", "ipv6.dns", "connection", "show", &target])
        } else {
            String::new()
        };
        let current = [current_v4.as_str(), current_v6.as_str()]
            .into_iter()
            .filter(|s| !s.is_empty())
            .collect::<Vec<_>>()
            .join(" ");

        let live_dns = nmcli_single(&["-e", "no", "-g", "IP4.DNS", "device", "show", &iface]);

        let (provider, in_use) = if current.trim().is_empty() {
            let msg = if live_dns.is_empty() {
                "The network's own servers (DHCP)".to_string()
            } else {
                live_dns
            };
            ("DHCP".to_string(), msg)
        } else if current.contains("1.1.1.1") {
            ("Cloudflare".to_string(), "1.1.1.1, 1.0.0.1".to_string())
        } else if current.contains("8.8.8.8") {
            ("Google".to_string(), "8.8.8.8, 8.8.4.4".to_string())
        } else {
            ("Custom".to_string(), current.clone())
        };

        let status = DnsStatus {
            provider,
            current,
            in_use,
            profile: if profile.is_empty() {
                "none".to_string()
            } else {
                profile
            },
            interface: iface,
        };
        println!(
            "{}",
            serde_json::to_string(&status).map_err(|e| format!("JSON error: {e}"))?
        );
        return Ok(());
    }

    let prov = action.to_ascii_lowercase();
    let (display_prov, v4_list, v6_list, ignore_auto): (&str, Vec<String>, Vec<String>, &str) =
        match prov.as_str() {
            "dhcp" => ("DHCP", vec![], vec![], "no"),
            "cloudflare" => (
                "Cloudflare",
                vec!["1.1.1.1".to_string(), "1.0.0.1".to_string()],
                vec![],
                "yes",
            ),
            "google" => (
                "Google",
                vec!["8.8.8.8".to_string(), "8.8.4.4".to_string()],
                vec![],
                "yes",
            ),
            "custom" => {
                let raw = effective_args
                    .get(1)
                    .map(|s| s.as_str())
                    .unwrap_or("")
                    .trim();
                if raw.is_empty() {
                    return Err("Missing custom DNS servers".to_string());
                }
                let mut v4 = Vec::new();
                let mut v6 = Vec::new();
                for token in raw.split(|c: char| c.is_ascii_whitespace() || c == ',') {
                    let tok = token.trim();
                    if tok.is_empty() {
                        continue;
                    }
                    let ip: IpAddr = tok
                        .parse()
                        .map_err(|_| format!("Invalid DNS IP address: {tok}"))?;
                    match ip {
                        IpAddr::V4(_) => v4.push(ip.to_string()),
                        IpAddr::V6(_) => v6.push(ip.to_string()),
                    }
                }
                if v4.is_empty() && v6.is_empty() {
                    return Err("Missing custom DNS servers".to_string());
                }
                ("Custom", v4, v6, "yes")
            }
            _ => {
                return Err(
                    "Usage: nexad network dns [get|set] [dhcp|cloudflare|google|custom <ips>]"
                        .to_string(),
                );
            }
        };

    let v4_joined = v4_list.join(" ");
    let v6_joined = v6_list.join(" ");
    let all_ips: Vec<String> = v4_list
        .iter()
        .chain(v6_list.iter())
        .cloned()
        .collect();
    let all_joined = all_ips.join(" ");

    if !target.is_empty() && target != "--" {
        let mut mod_args = vec![
            "connection",
            "modify",
            target.as_str(),
            "ipv4.ignore-auto-dns",
            ignore_auto,
            "ipv4.dns",
            v4_joined.as_str(),
        ];
        let v6_ignore = if v6_list.is_empty() { "no" } else { "yes" };
        if prov == "dhcp" || !v6_list.is_empty() {
            mod_args.extend([
                "ipv6.ignore-auto-dns",
                v6_ignore,
                "ipv6.dns",
                v6_joined.as_str(),
            ]);
        }
        let status = Command::new("nmcli")
            .args(&mod_args)
            .output()
            .map_err(|e| format!("Failed to invoke nmcli: {e}"))?;
        if !status.status.success() {
            let err = String::from_utf8_lossy(&status.stderr).trim().to_string();
            if !err.is_empty() {
                return Err(err);
            }
            return Err("Failed to update NetworkManager DNS settings".to_string());
        }

        let _ = Command::new("nmcli")
            .args(["connection", "up", target.as_str()])
            .output();
    }

    // Sync systemd-resolved when available
    if !iface.is_empty() {
        if prov == "dhcp" {
            let _ = Command::new("resolvectl").args(["revert", &iface]).output();
        } else if !all_ips.is_empty() {
            let mut r_args = vec!["dns".to_string(), iface.clone()];
            r_args.extend(all_ips.clone());
            let _ = Command::new("resolvectl").args(&r_args).output();
        }
    }

    let result = DnsSetResult {
        success: true,
        provider: display_prov.to_string(),
        dns: all_joined,
    };
    println!(
        "{}",
        serde_json::to_string(&result).map_err(|e| format!("JSON error: {e}"))?
    );
    Ok(())
}

fn detect_interface() -> String {
    if let Some(dev) = route_dev(&["route", "show", "default"]) {
        return dev;
    }
    if let Some(dev) = route_dev(&["route", "get", "1.1.1.1"]) {
        return dev;
    }
    if let Ok(out) = Command::new("nmcli")
        .args(["-t", "-f", "DEVICE,TYPE,STATE", "device", "status"])
        .output()
    {
        for line in String::from_utf8_lossy(&out.stdout).lines() {
            let parts: Vec<&str> = line.split(':').collect();
            if parts.len() >= 3 && parts[2] == "connected" && !parts[0].is_empty() {
                return parts[0].to_string();
            }
        }
    }
    "wlan0".to_string()
}

fn route_dev(args: &[&str]) -> Option<String> {
    let out = Command::new("ip").args(args).output().ok()?;
    let text = String::from_utf8_lossy(&out.stdout);
    let mut iter = text.split_whitespace();
    while let Some(tok) = iter.next() {
        if tok == "dev" {
            return iter.next().map(|s| s.to_string());
        }
    }
    None
}

fn detect_active_connection(iface: &str) -> (String, String) {
    let mut uuid = String::new();
    let mut fallback_uuid = String::new();
    let mut any_uuid = String::new();

    if let Ok(out) = Command::new("nmcli")
        .args(["-t", "-f", "UUID,DEVICE,TYPE", "connection", "show", "--active"])
        .output()
    {
        for line in String::from_utf8_lossy(&out.stdout).lines() {
            let parts: Vec<&str> = line.split(':').collect();
            if parts.len() < 3 {
                continue;
            }
            let u = parts[0].trim();
            let d = parts[1].trim();
            let t = parts[2].trim();
            if any_uuid.is_empty() && !u.is_empty() {
                any_uuid = u.to_string();
            }
            if d == iface && !u.is_empty() {
                uuid = u.to_string();
                break;
            }
            if fallback_uuid.is_empty()
                && !u.is_empty()
                && (t.contains("wireless") || t.contains("wifi") || t.contains("ethernet"))
            {
                fallback_uuid = u.to_string();
            }
        }
    }

    if uuid.is_empty() {
        uuid = if !fallback_uuid.is_empty() {
            fallback_uuid
        } else {
            any_uuid
        };
    }

    let mut profile = nmcli_single(&["-e", "no", "-g", "GENERAL.CONNECTION", "device", "show", iface]);
    if profile == "--" {
        profile.clear();
    }
    if profile.is_empty() && !uuid.is_empty() {
        profile = nmcli_single(&["-e", "no", "-g", "connection.id", "connection", "show", &uuid]);
        if profile == "--" {
            profile.clear();
        }
    }
    (uuid, profile)
}

fn nmcli_single(args: &[&str]) -> String {
    let Ok(out) = Command::new("nmcli").args(args).output() else {
        return String::new();
    };
    if !out.status.success() {
        return String::new();
    }
    String::from_utf8_lossy(&out.stdout)
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
}
