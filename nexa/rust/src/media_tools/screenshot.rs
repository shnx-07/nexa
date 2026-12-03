use serde::Serialize;
use std::{
    env, fs,
    path::PathBuf,
    process::{Command, Stdio},
    time::{SystemTime, UNIX_EPOCH},
};

#[derive(Debug, Serialize)]
struct ScreenshotResponse {
    success: bool,
    action: &'static str,
    path: Option<String>,
    message: String,
}

fn print_json<T: Serialize>(value: &T) {
    match serde_json::to_string(value) {
        Ok(json) => println!("{json}"),

        Err(error) => {
            eprintln!("Failed to serialize screenshot response: {error}");
        }
    }
}

fn screenshot_dir() -> PathBuf {
    let home = env::var("HOME").unwrap_or_else(|_| ".".to_string());

    PathBuf::from(home).join("Pictures").join("Screenshots")
}

fn timestamp() -> String {
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs();

    crate::core::system::format_timestamp(now as i64)
}

pub fn capture() {
    capture_with_options(Some("focused"));
}

/// Captures a screenshot of the focused monitor (`Some("focused")`), a specific monitor (`Some("HDMI-A-1")`),
/// or the entire stitched multi-monitor desktop (`Some("all")` / `None`).
pub fn capture_with_options(requested_monitor: Option<&str>) {
    let directory = screenshot_dir();

    if let Err(error) = fs::create_dir_all(&directory) {
        print_json(&ScreenshotResponse {
            success: false,
            action: "capture",
            path: None,
            message: format!("Failed to create screenshot directory: {error}"),
        });

        return;
    }

    let resolved_monitor = super::recorder::resolve_target_monitor(requested_monitor);

    let filename = if let Some(ref mon) = resolved_monitor {
        format!("Screenshot_{}_{}.png", mon, timestamp())
    } else {
        format!("Screenshot_{}.png", timestamp())
    };

    let path = directory.join(filename);

    // ============================================================
    // CAPTURE TO FILE (Monitor-aware via `grim -o <output>`)
    // ============================================================

    let mut cmd = Command::new("grim");
    if let Some(ref mon) = resolved_monitor {
        cmd.arg("-o").arg(mon);
    }
    let status = cmd.arg(&path).status();

    match status {
        Ok(status) if status.success() => {
            #[cfg(unix)]
            {
                use std::os::unix::fs::PermissionsExt;
                let _ = fs::set_permissions(&path, fs::Permissions::from_mode(0o600));
            }
            crate::hardware::sound::play_sound("screenshot_sound");
        }

        Ok(status) => {
            print_json(&ScreenshotResponse {
                success: false,
                action: "capture",
                path: None,
                message: format!("grim failed with status: {status}"),
            });

            return;
        }

        Err(error) => {
            print_json(&ScreenshotResponse {
                success: false,
                action: "capture",
                path: None,
                message: format!("Failed to start grim: {error}"),
            });

            return;
        }
    }

    // ============================================================
    // COPY SAVED IMAGE TO CLIPBOARD
    // ============================================================

    let file = match fs::File::open(&path) {
        Ok(file) => file,

        Err(error) => {
            print_json(&ScreenshotResponse {
                success: false,
                action: "capture",
                path: Some(path.to_string_lossy().to_string()),
                message: format!(
                    "Screenshot saved but failed to open it for clipboard copy: {error}"
                ),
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
        .arg("Screenshot")
        .arg("-i")
        .arg(&path_str)
        .arg("-n")
        .arg(&path_str)
        .arg("Screenshot Saved")
        .arg("Saved to Pictures/Screenshots and copied to clipboard")
        .spawn();

    match clipboard_status {
        Ok(status) if status.success() => {
            print_json(&ScreenshotResponse {
                success: true,
                action: "capture",

                path: Some(path.to_string_lossy().to_string()),

                message: "Screenshot saved and copied to clipboard".to_string(),
            });
        }

        Ok(status) => {
            print_json(&ScreenshotResponse {
                success: true,
                action: "capture",

                path: Some(path.to_string_lossy().to_string()),

                message: format!(
                    "Screenshot saved, but clipboard copy failed with status: {status}"
                ),
            });
        }

        Err(error) => {
            print_json(&ScreenshotResponse {
                success: true,
                action: "capture",

                path: Some(path.to_string_lossy().to_string()),

                message: format!("Screenshot saved, but failed to start wl-copy: {error}"),
            });
        }
    }
}
