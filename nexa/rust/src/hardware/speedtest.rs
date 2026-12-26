use reqwest::blocking::Client;
use reqwest::header::HeaderMap;
use serde::Serialize;
use std::io::{self, Read, Write};
use std::net::{IpAddr, Ipv4Addr};
use std::time::{Duration, Instant};

const DOWNLOAD_URL: &str = "https://speed.cloudflare.com/__down";
const UPLOAD_URL: &str = "https://speed.cloudflare.com/__up";
const DOWNLOAD_SIZES: &[usize] = &[1_000_000, 5_000_000, 10_000_000, 25_000_000];
const UPLOAD_SIZES: &[usize] = &[250_000, 1_000_000, 5_000_000, 10_000_000];
const TARGET_PHASE_MS: f64 = 450.0;

#[derive(Serialize)]
struct Event<'a> {
    phase: &'a str,
    #[serde(skip_serializing_if = "Option::is_none")]
    ping_ms: Option<f64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    mbps: Option<f64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    download_mbps: Option<f64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    upload_mbps: Option<f64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    edge: Option<&'a str>,
    #[serde(skip_serializing_if = "Option::is_none")]
    country: Option<&'a str>,
    #[serde(skip_serializing_if = "Option::is_none")]
    error: Option<&'a str>,
}

fn emit(ev: Event<'_>) {
    if let Ok(line) = serde_json::to_string(&ev) {
        let stdout = io::stdout();
        let mut handle = stdout.lock();
        let _ = writeln!(handle, "{line}");
        let _ = handle.flush();
    }
}

fn build_client(ipv4_only: bool) -> Result<Client, String> {
    let mut builder = Client::builder()
        .connect_timeout(Duration::from_secs(6))
        .timeout(Duration::from_secs(20))
        .pool_idle_timeout(Duration::from_secs(30))
        .user_agent("nexa-speedtest/1.0");
    if ipv4_only {
        builder = builder.local_address(IpAddr::V4(Ipv4Addr::UNSPECIFIED));
    }
    builder
        .build()
        .map_err(|e| format!("Failed to initialize HTTP client: {e}"))
}

fn median(values: &mut [f64]) -> f64 {
    if values.is_empty() {
        return 0.0;
    }
    values.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    values[values.len() / 2]
}

fn capture_meta(headers: &HeaderMap, edge: &mut String, country: &mut String) {
    if edge.is_empty() {
        for name in ["cf-meta-colo", "colo"] {
            if let Some(val) = headers.get(name).and_then(|v| v.to_str().ok()) {
                let cleaned = val.trim().to_ascii_uppercase();
                if cleaned.len() == 3 && cleaned.bytes().all(|b| b.is_ascii_alphabetic()) {
                    *edge = cleaned;
                    break;
                }
            }
        }
    }
    if country.is_empty() {
        for name in ["cf-meta-country", "country"] {
            if let Some(val) = headers.get(name).and_then(|v| v.to_str().ok()) {
                let cleaned = val.trim().to_ascii_uppercase();
                if cleaned.len() == 2 && cleaned.bytes().all(|b| b.is_ascii_alphabetic()) {
                    *country = cleaned;
                    break;
                }
            }
        }
    }
}

fn read_all_discard(resp: &mut reqwest::blocking::Response) -> Result<u64, String> {
    let mut buf = [0u8; 65_536];
    let mut total: u64 = 0;
    loop {
        match resp.read(&mut buf) {
            Ok(0) => return Ok(total),
            Ok(n) => total += n as u64,
            Err(e) => return Err(format!("Read error: {e}")),
        }
    }
}

fn ping_once(client: &Client, edge: &mut String, country: &mut String) -> Result<f64, String> {
    let url = format!("{DOWNLOAD_URL}?bytes=0");
    let start = Instant::now();
    let mut resp = client
        .get(&url)
        .send()
        .map_err(|e| format!("Latency request failed: {e}"))?;
    let elapsed_ms = start.elapsed().as_secs_f64() * 1000.0;
    if !resp.status().is_success() {
        return Err(format!("Latency HTTP {}", resp.status()));
    }
    capture_meta(resp.headers(), edge, country);
    let _ = read_all_discard(&mut resp);
    Ok(elapsed_ms)
}

fn download_once(
    client: &Client,
    bytes: usize,
    edge: &mut String,
    country: &mut String,
) -> Result<(f64, f64), String> {
    let url = format!("{DOWNLOAD_URL}?bytes={bytes}");
    let mut resp = client
        .get(&url)
        .send()
        .map_err(|e| format!("Download request failed: {e}"))?;
    if !resp.status().is_success() {
        return Err(format!("Download HTTP {}", resp.status()));
    }
    capture_meta(resp.headers(), edge, country);
    let start = Instant::now();
    let received = read_all_discard(&mut resp)?;
    let elapsed_s = start.elapsed().as_secs_f64().max(0.001);
    let elapsed_ms = elapsed_s * 1000.0;
    if received == 0 {
        return Err("Empty download response".to_string());
    }
    let mbps = (received as f64) * 8.0 / elapsed_s / 1_000_000.0;
    Ok((mbps, elapsed_ms))
}

fn upload_once(
    client: &Client,
    bytes: usize,
    ping_ms: f64,
    edge: &mut String,
    country: &mut String,
) -> Result<(f64, f64), String> {
    let url = format!("{UPLOAD_URL}?bytes={bytes}");
    let payload = vec![0u8; bytes];
    let start = Instant::now();
    let mut resp = client
        .post(&url)
        .header("Content-Type", "application/octet-stream")
        .body(payload)
        .send()
        .map_err(|e| format!("Upload request failed: {e}"))?;
    let total_ms = start.elapsed().as_secs_f64() * 1000.0;
    if !resp.status().is_success() {
        return Err(format!("Upload HTTP {}", resp.status()));
    }
    capture_meta(resp.headers(), edge, country);
    let _ = read_all_discard(&mut resp);
    // Subtract single RTT so small uploads aren't skewed downward
    let payload_ms = (total_ms - ping_ms).max(total_ms * 0.25).max(10.0);
    let mbps = (bytes as f64) * 8.0 / (payload_ms / 1000.0) / 1_000_000.0;
    Ok((mbps, payload_ms))
}

fn pick_client_and_warmup(edge: &mut String, country: &mut String) -> Result<Client, String> {
    // Prefer IPv4 first to avoid broken/stalled IPv6 routes, with dual-stack fallback
    let v4_client = build_client(true)?;
    if ping_once(&v4_client, edge, country).is_ok() {
        return Ok(v4_client);
    }
    let dual_client = build_client(false)?;
    ping_once(&dual_client, edge, country)?;
    Ok(dual_client)
}

fn round1(v: f64) -> f64 {
    (v * 10.0).round() / 10.0
}

pub fn handle(_args: &[String]) -> Result<(), String> {
    let mut edge = String::new();
    let mut country = String::new();

    emit(Event {
        phase: "latency",
        ping_ms: None,
        mbps: None,
        download_mbps: None,
        upload_mbps: None,
        edge: None,
        country: None,
        error: None,
    });

    let client = pick_client_and_warmup(&mut edge, &mut country)?;

    // 1. Latency (6 samples after warmup)
    let mut pings = Vec::with_capacity(6);
    for _ in 0..6 {
        if let Ok(ms) = ping_once(&client, &mut edge, &mut country) {
            if ms > 0.0 && ms.is_finite() {
                pings.push(ms);
            }
        }
    }
    if pings.is_empty() {
        return Err("Unable to measure latency".to_string());
    }
    let ping_ms = round1(median(&mut pings));
    emit(Event {
        phase: "latency",
        ping_ms: Some(ping_ms),
        mbps: None,
        download_mbps: None,
        upload_mbps: None,
        edge: if edge.is_empty() { None } else { Some(&edge) },
        country: if country.is_empty() { None } else { Some(&country) },
        error: None,
    });

    // 2. Download calibration + 2 repeats
    emit(Event {
        phase: "download",
        ping_ms: Some(ping_ms),
        mbps: None,
        download_mbps: None,
        upload_mbps: None,
        edge: if edge.is_empty() { None } else { Some(&edge) },
        country: if country.is_empty() { None } else { Some(&country) },
        error: None,
    });

    let mut dl_size = DOWNLOAD_SIZES[0];
    let mut dl_samples = Vec::with_capacity(3);
    for (idx, &size) in DOWNLOAD_SIZES.iter().enumerate() {
        let (mbps, dur_ms) = download_once(&client, size, &mut edge, &mut country)?;
        let rounded = round1(mbps);
        emit(Event {
            phase: "download",
            ping_ms: Some(ping_ms),
            mbps: Some(rounded),
            download_mbps: Some(rounded),
            upload_mbps: None,
            edge: if edge.is_empty() { None } else { Some(&edge) },
            country: if country.is_empty() { None } else { Some(&country) },
            error: None,
        });
        dl_size = size;
        if dur_ms >= TARGET_PHASE_MS || idx == DOWNLOAD_SIZES.len() - 1 {
            dl_samples.push(mbps);
            break;
        }
    }
    for _ in 0..2 {
        let (mbps, _) = download_once(&client, dl_size, &mut edge, &mut country)?;
        let rounded = round1(mbps);
        dl_samples.push(mbps);
        emit(Event {
            phase: "download",
            ping_ms: Some(ping_ms),
            mbps: Some(rounded),
            download_mbps: Some(rounded),
            upload_mbps: None,
            edge: if edge.is_empty() { None } else { Some(&edge) },
            country: if country.is_empty() { None } else { Some(&country) },
            error: None,
        });
    }
    let dl_mbps = round1(median(&mut dl_samples));

    // 3. Upload calibration + 2 repeats
    emit(Event {
        phase: "upload",
        ping_ms: Some(ping_ms),
        mbps: None,
        download_mbps: Some(dl_mbps),
        upload_mbps: None,
        edge: if edge.is_empty() { None } else { Some(&edge) },
        country: if country.is_empty() { None } else { Some(&country) },
        error: None,
    });

    let mut ul_size = UPLOAD_SIZES[0];
    let mut ul_samples = Vec::with_capacity(3);
    for (idx, &size) in UPLOAD_SIZES.iter().enumerate() {
        let (mbps, dur_ms) = upload_once(&client, size, ping_ms, &mut edge, &mut country)?;
        let rounded = round1(mbps);
        emit(Event {
            phase: "upload",
            ping_ms: Some(ping_ms),
            mbps: Some(rounded),
            download_mbps: Some(dl_mbps),
            upload_mbps: Some(rounded),
            edge: if edge.is_empty() { None } else { Some(&edge) },
            country: if country.is_empty() { None } else { Some(&country) },
            error: None,
        });
        ul_size = size;
        if dur_ms >= TARGET_PHASE_MS || idx == UPLOAD_SIZES.len() - 1 {
            ul_samples.push(mbps);
            break;
        }
    }
    for _ in 0..2 {
        let (mbps, _) = upload_once(&client, ul_size, ping_ms, &mut edge, &mut country)?;
        let rounded = round1(mbps);
        ul_samples.push(mbps);
        emit(Event {
            phase: "upload",
            ping_ms: Some(ping_ms),
            mbps: Some(rounded),
            download_mbps: Some(dl_mbps),
            upload_mbps: Some(rounded),
            edge: if edge.is_empty() { None } else { Some(&edge) },
            country: if country.is_empty() { None } else { Some(&country) },
            error: None,
        });
    }
    let ul_mbps = round1(median(&mut ul_samples));

    emit(Event {
        phase: "success",
        ping_ms: Some(ping_ms),
        mbps: None,
        download_mbps: Some(dl_mbps),
        upload_mbps: Some(ul_mbps),
        edge: if edge.is_empty() { None } else { Some(&edge) },
        country: if country.is_empty() { None } else { Some(&country) },
        error: None,
    });
    Ok(())
}
