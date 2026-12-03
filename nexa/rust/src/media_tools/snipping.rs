use serde::Serialize;
use std::{
    env, fs,
    path::PathBuf,
    process::{Command, Stdio},
    time::{SystemTime, UNIX_EPOCH},
};

#[derive(Debug, Serialize)]
struct SnippingResponse {
    success: bool,
    action: &'static str,
    path: Option<String>,
    message: String,
}

fn print_json<T: Serialize>(value: &T) {
    match serde_json::to_string(value) {
        Ok(json) => println!("{json}"),

        Err(error) => {
            eprintln!("Failed to serialize snipping response: {error}");
        }
    }
}

fn snipping_dir() -> PathBuf {
    let home = env::var("HOME").unwrap_or_else(|_| ".".to_string());

    PathBuf::from(home).join("Pictures").join("Snippings")
}

fn timestamp() -> String {
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs();

    crate::core::system::format_timestamp(now as i64)
}

fn configured_snipping_tool() -> String {
    let home = std::env::var("HOME").unwrap_or_else(|_| ".".to_string());
    let cfg_path = PathBuf::from(home).join(".config/nexa/config/recorder.json");
    if let Ok(raw) = fs::read_to_string(cfg_path) {
        if let Ok(val) = serde_json::from_str::<serde_json::Value>(&raw) {
            if let Some(tool) = val.get("snippingTool").and_then(|v| v.as_str()) {
                return tool.trim().to_lowercase();
            }
        }
    }
    "simple".to_string()
}

pub fn capture() {
    capture_with_options(None);
}

/// Captures either an interactive region (`requested_monitor == None`)
/// or an exact monitor (`Some("focused")` / `Some("HDMI-A-1")` / `Some("all")`).
pub fn capture_with_options(requested_monitor: Option<&str>) {
    if let Some(mon_req) = requested_monitor {
        let directory = snipping_dir();
        if let Err(error) = fs::create_dir_all(&directory) {
            print_json(&SnippingResponse {
                success: false,
                action: "capture",
                path: None,
                message: format!("Failed to create snipping directory: {error}"),
            });
            return;
        }

        let resolved_mon = super::recorder::resolve_target_monitor(Some(mon_req));
        let filename = if let Some(ref m) = resolved_mon {
            format!("Snip_{}_{}.png", m, timestamp())
        } else {
            format!("Snip_{}.png", timestamp())
        };
        let path = directory.join(filename);

        let mut cmd = Command::new("grim");
        if let Some(ref m) = resolved_mon {
            cmd.arg("-o").arg(m);
        }
        match cmd.arg(&path).status() {
            Ok(status) if status.success() => {
                #[cfg(unix)]
                {
                    use std::os::unix::fs::PermissionsExt;
                    let _ = fs::set_permissions(&path, fs::Permissions::from_mode(0o600));
                }
                if let Ok(file) = fs::File::open(&path) {
                    let _ = Command::new("wl-copy")
                        .args(["--type", "image/png"])
                        .stdin(Stdio::from(file))
                        .stdout(Stdio::null())
                        .stderr(Stdio::null())
                        .status();
                }
                let path_str = path.to_string_lossy().to_string();
                let _ = Command::new("notify-send")
                    .args([
                        "-a",
                        "Snipping",
                        "-i",
                        &path_str,
                        "Monitor Captured",
                        "Saved to Pictures/Snippings and copied to clipboard",
                    ])
                    .spawn();
                print_json(&SnippingResponse {
                    success: true,
                    action: "capture",
                    path: Some(path_str),
                    message: "Monitor snip saved and copied to clipboard".to_string(),
                });
                return;
            }
            Ok(status) => {
                print_json(&SnippingResponse {
                    success: false,
                    action: "capture",
                    path: None,
                    message: format!("grim failed with status: {status}"),
                });
                return;
            }
            Err(error) => {
                print_json(&SnippingResponse {
                    success: false,
                    action: "capture",
                    path: None,
                    message: format!("Failed to start grim: {error}"),
                });
                return;
            }
        }
    }

    if configured_snipping_tool() == "nexashot" {
        let home = std::env::var("HOME").unwrap_or_else(|_| ".".to_string());
        let shell_qml = PathBuf::from(&home).join(".config/nexa/quickshell/nexashot/shell.qml");
        if shell_qml.exists() {
            use std::os::unix::process::CommandExt;
            use std::process::Stdio;
            let mut cmd = Command::new("quickshell");
            cmd.arg("-p")
                .arg(&shell_qml)
                .stdin(Stdio::null())
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .process_group(0);
            match cmd.spawn() {
                Ok(_) => {
                    print_json(&SnippingResponse {
                        success: true,
                        action: "capture",
                        path: None,
                        message: "Launched Nexashot".to_string(),
                    });
                    return;
                }
                Err(error) => {
                    eprintln!("Failed to launch Nexashot ({error}), falling back to simple");
                }
            }
        }
    }

    // ============================================================
    // SELECT REGION
    // ============================================================

    let slurp_output = match Command::new("slurp").output() {
        Ok(output) => output,

        Err(error) => {
            print_json(&SnippingResponse {
                success: false,
                action: "capture",
                path: None,
                message: format!("Failed to start slurp: {error}"),
            });

            return;
        }
    };

    if !slurp_output.status.success() {
        print_json(&SnippingResponse {
            success: false,
            action: "capture",
            path: None,
            message: "Snipping cancelled".to_string(),
        });

        return;
    }

    let geometry = String::from_utf8_lossy(&slurp_output.stdout)
        .trim()
        .to_string();

    if geometry.is_empty() {
        print_json(&SnippingResponse {
            success: false,
            action: "capture",
            path: None,
            message: "No region selected".to_string(),
        });

        return;
    }

    // ============================================================
    // CREATE OUTPUT DIRECTORY
    // ============================================================

    let directory = snipping_dir();

    if let Err(error) = fs::create_dir_all(&directory) {
        print_json(&SnippingResponse {
            success: false,
            action: "capture",
            path: None,
            message: format!("Failed to create snipping directory: {error}"),
        });

        return;
    }

    let filename = format!("Snip_{}.png", timestamp());

    let path = directory.join(filename);

    // ============================================================
    // CAPTURE SELECTED REGION
    // ============================================================

    let grim_status = Command::new("grim")
        .arg("-g")
        .arg(&geometry)
        .arg(&path)
        .status();

    match grim_status {
        Ok(status) if status.success() => {
            #[cfg(unix)]
            {
                use std::os::unix::fs::PermissionsExt;
                let _ = fs::set_permissions(&path, fs::Permissions::from_mode(0o600));
            }
        }

        Ok(status) => {
            print_json(&SnippingResponse {
                success: false,
                action: "capture",
                path: None,
                message: format!("grim failed with status: {status}"),
            });

            return;
        }

        Err(error) => {
            print_json(&SnippingResponse {
                success: false,
                action: "capture",
                path: None,
                message: format!("Failed to start grim: {error}"),
            });

            return;
        }
    }

    // ============================================================
    // COPY TO CLIPBOARD
    // ============================================================

    let file = match fs::File::open(&path) {
        Ok(file) => file,

        Err(error) => {
            print_json(&SnippingResponse {
                success: true,
                action: "capture",
                path: Some(path.to_string_lossy().to_string()),
                message: format!("Snip saved but failed to open it for clipboard copy: {error}"),
            });

            return;
        }
    };

    let clipboard_status = Command::new("wl-copy")
        .arg("--type")
        .arg("image/png")
        .stdin(Stdio::from(file))
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();

    let path_str = path.to_string_lossy().to_string();
    let _ = Command::new("notify-send")
        .arg("-a")
        .arg("Snipping")
        .arg("-i")
        .arg(&path_str)
        .arg("-n")
        .arg(&path_str)
        .arg("Snip Captured")
        .arg("Saved to Pictures/Snippings and copied to clipboard")
        .spawn();

    match clipboard_status {
        Ok(status) if status.success() => {
            print_json(&SnippingResponse {
                success: true,
                action: "capture",

                path: Some(path.to_string_lossy().to_string()),

                message: "Snip saved and copied to clipboard".to_string(),
            });
        }

        Ok(status) => {
            print_json(&SnippingResponse {
                success: true,
                action: "capture",

                path: Some(path.to_string_lossy().to_string()),

                message: format!("Snip saved, but clipboard copy failed with status: {status}"),
            });
        }

        Err(error) => {
            print_json(&SnippingResponse {
                success: true,
                action: "capture",

                path: Some(path.to_string_lossy().to_string()),

                message: format!("Snip saved, but failed to start wl-copy: {error}"),
            });
        }
    }
}
