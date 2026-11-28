use std::fs;
use std::io::Write;
use std::path::Path;

/// Atomically writes content to a file by writing to a temporary file in the same
/// directory and then renaming it. This prevents partial reads and file corruption
/// when multiple processes (e.g., Quickshell and nexad) access the file concurrently.
pub fn atomic_write<P: AsRef<Path>, C: AsRef<[u8]>>(path: P, content: C) -> Result<(), String> {
    let path = path.as_ref();
    let parent = path.parent().unwrap_or_else(|| Path::new("."));
    fs::create_dir_all(parent)
        .map_err(|e| format!("Failed to create directory {}: {}", parent.display(), e))?;

    // Create a temporary file in the same directory to guarantee atomic rename across the same filesystem
    let file_stem = path.file_name().and_then(|s| s.to_str()).unwrap_or("tmp");
    let tmp_path = parent.join(format!(".{}.tmp.{}", file_stem, std::process::id()));

    {
        let mut file = fs::File::create(&tmp_path).map_err(|e| {
            format!(
                "Failed to create temporary file {}: {}",
                tmp_path.display(),
                e
            )
        })?;
        file.write_all(content.as_ref())
            .map_err(|e| format!("Failed to write data to {}: {}", tmp_path.display(), e))?;
        file.flush()
            .map_err(|e| format!("Failed to flush {}: {}", tmp_path.display(), e))?;
    }

    fs::rename(&tmp_path, path).map_err(|e| {
        let _ = fs::remove_file(&tmp_path);
        format!(
            "Failed to atomically rename {} to {}: {}",
            tmp_path.display(),
            path.display(),
            e
        )
    })
}

/// Acquires an exclusive non-blocking advisory lock in `$XDG_RUNTIME_DIR/nexa/<name>.lock`.
/// Keep the returned `File` alive for the lifetime of the singleton daemon.
pub fn try_acquire_lock(name: &str) -> Option<fs::File> {
    use std::os::unix::io::AsRawFd;
    let runtime = std::env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".to_string());
    let dir = Path::new(&runtime).join("nexa");
    let _ = fs::create_dir_all(&dir);
    let lock_path = dir.join(format!("{name}.lock"));
    let file = fs::OpenOptions::new()
        .create(true)
        .write(true)
        .truncate(false)
        .open(lock_path)
        .ok()?;
    let rc = unsafe { libc::flock(file.as_raw_fd(), libc::LOCK_EX | libc::LOCK_NB) };
    if rc == 0 {
        Some(file)
    } else {
        None
    }
}
