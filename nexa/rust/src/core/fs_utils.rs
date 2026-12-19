use std::fs::{self, OpenOptions};
use std::io::Write;
use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};
use std::path::Path;

/// Atomically writes content to a file by writing to a temporary file in the same
/// directory and then renaming it. This prevents partial reads and file corruption
/// when multiple processes (e.g., Quickshell and nexad) access the file concurrently.
pub fn atomic_write<P: AsRef<Path>, C: AsRef<[u8]>>(path: P, content: C) -> Result<(), String> {
    atomic_write_with_mode(path, content, 0o600)
}

/// Atomically writes content to a file with explicit Unix permissions (e.g., 0o600 for
/// private state/caches) and ensures private cache directories use 0o700.
pub fn atomic_write_with_mode<P: AsRef<Path>, C: AsRef<[u8]>>(
    path: P,
    content: C,
    file_mode: u32,
) -> Result<(), String> {
    let path = path.as_ref();
    let parent = path.parent().unwrap_or_else(|| Path::new("."));
    fs::create_dir_all(parent)
        .map_err(|e| format!("Failed to create directory {}: {}", parent.display(), e))?;

    // Tighten ~/.cache/nexa (and subdirectories) to 0700 so sensitive notifications/clipboard stay private
    if parent.to_string_lossy().contains("/.cache/nexa") {
        let _ = fs::set_permissions(parent, fs::Permissions::from_mode(0o700));
    }

    // Create a temporary file in the same directory to guarantee atomic rename across the same filesystem
    let file_stem = path.file_name().and_then(|s| s.to_str()).unwrap_or("tmp");
    let tmp_path = parent.join(format!(".{}.tmp.{}", file_stem, std::process::id()));

    {
        let mut file = OpenOptions::new()
            .write(true)
            .create(true)
            .truncate(true)
            .mode(file_mode)
            .open(&tmp_path)
            .map_err(|e| {
                format!(
                    "Failed to create temporary file {}: {}",
                    tmp_path.display(),
                    e
                )
            })?;
        let _ = fs::set_permissions(&tmp_path, fs::Permissions::from_mode(file_mode));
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
