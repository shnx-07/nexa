use pam::Client;
use serde_json::json;
use std::env;
use std::ffi::CStr;
use std::fs;
use std::io;
use std::os::unix::fs::{MetadataExt, PermissionsExt};
use std::path::PathBuf;
use std::process::Command;
use std::sync::atomic::{Ordering, compiler_fence};

pub fn runtime_dir() -> PathBuf {
    let uid = unsafe { libc::geteuid() };
    let candidate = match env::var("XDG_RUNTIME_DIR") {
        Ok(dir) if !dir.trim().is_empty() && PathBuf::from(&dir).is_absolute() => {
            PathBuf::from(dir).join("nexa")
        }
        _ => std::env::temp_dir().join(format!("nexa-{uid}")),
    };
    let _ = fs::create_dir_all(&candidate);
    if let Ok(meta) = fs::symlink_metadata(&candidate) {
        if !meta.file_type().is_symlink() && meta.uid() == uid {
            let _ = fs::set_permissions(&candidate, fs::Permissions::from_mode(0o700));
        }
    }
    candidate
}

fn current_effective_username() -> Result<String, String> {
    let uid = unsafe { libc::geteuid() };
    let mut pwd = unsafe { std::mem::zeroed::<libc::passwd>() };
    let mut result: *mut libc::passwd = std::ptr::null_mut();
    let mut buf = vec![0u8; 4096];

    let rc = unsafe {
        libc::getpwuid_r(
            uid,
            &mut pwd,
            buf.as_mut_ptr() as *mut libc::c_char,
            buf.len(),
            &mut result,
        )
    };
    if rc == 0 && !result.is_null() && !pwd.pw_name.is_null() {
        let cname = unsafe { CStr::from_ptr(pwd.pw_name) };
        if let Ok(s) = cname.to_str() {
            if !s.is_empty() {
                return Ok(s.to_string());
            }
        }
    }
    env::var("USER").map_err(|_| "Unable to determine current user".to_string())
}

fn zeroize_bytes(buf: &mut [u8]) {
    for b in buf.iter_mut() {
        unsafe { std::ptr::write_volatile(b, 0) };
    }
    compiler_fence(Ordering::SeqCst);
}

pub fn lock_flag_path() -> PathBuf {
    runtime_dir().join("locked")
}

/// Triggers the Nexa Lock Screen via Hyprland global shortcut and Quickshell IPC.
pub fn trigger_lock() -> Result<(), String> {
    let home = env::var("HOME").unwrap_or_else(|_| ".".to_string());
    let qs_path = format!("{}/.config/nexa/quickshell", home);

    // Dispatch native Hyprland global shortcut
    let hypr_status = Command::new("hyprctl")
        .args(["dispatch", "global", "nexa:lock"])
        .output();

    let dispatched = hypr_status.map(|o| o.status.success()).unwrap_or(false);

    // Also send Quickshell IPC call if global shortcut wasn't handled
    if !dispatched {
        let _ = Command::new("qs")
            .args(["-p", &qs_path, "ipc", "call", "lockScreen", "lock"])
            .output();
    }

    crate::hardware::sound::play_sound("lock");

    Ok(())
}

pub fn handle(args: &[String]) -> Result<(), String> {
    if args.is_empty() {
        return Err("Usage: nexad lock <auth|status|trigger>".to_string());
    }

    match args[0].as_str() {
        "auth" => authenticate_from_stdin(),
        "status" => {
            let is_locked = lock_flag_path().exists();
            println!("{}", json!({ "locked": is_locked }));
            Ok(())
        }
        "trigger" | "screen" => trigger_lock(),
        action => Err(format!("Unknown lock action: {action}")),
    }
}

fn authenticate_from_stdin() -> Result<(), String> {
    let username = current_effective_username()?;

    // Password comes from stdin instead of argv
    let mut password = String::new();
    io::stdin()
        .read_line(&mut password)
        .map_err(|error| format!("Unable to read password: {error}"))?;

    let trimmed_len = password.trim_end_matches(['\r', '\n']).len();

    let mut client = Client::with_password("system-auth")
        .map_err(|error| format!("Unable to initialize PAM: {error}"))?;

    client
        .conversation_mut()
        .set_credentials(&username, &password[..trimmed_len]);

    let auth_result = client.authenticate();

    // Overwrite PAM conversation copy and wipe input password buffer with volatile writes
    client.conversation_mut().set_credentials("", "");
    unsafe {
        let cap = password.capacity();
        let slice = std::slice::from_raw_parts_mut(password.as_mut_ptr(), cap);
        zeroize_bytes(slice);
    }

    match auth_result {
        Ok(()) => {
            crate::hardware::sound::play_sound("unlock");
            println!("{}", json!({ "success": true }));
            Ok(())
        }
        Err(_) => {
            println!("{}", json!({ "success": false }));
            Ok(())
        }
    }
}
