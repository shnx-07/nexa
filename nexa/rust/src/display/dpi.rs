//! Physical Hardware DPI Autoscale & Toolkit Synchronization Engine (`dpi.rs`)
//!
//! Queries physical panel dimensions (width_mm) from EDID/DRM and computes
//! pixel density: `DPI = (pixels / physical_mm) * 25.4`.
//!
//! Applies calibrated density tiers:
//! - DPI <= 120  -> 1.00x (Standard 24" 1080p, 27" 1440p)
//! - DPI <= 150  -> 1.25x (Compact 15.6" 1080p, 24" 1440p)
//! - DPI <= 230  -> 1.50x (14" 2.2K/2.5K, 27" 4K)
//! - DPI <= 290  -> 1.75x (14" 2.8K OLED, 16" 3.2K)
//! - DPI > 290   -> 2.00x (13.3" 4K, 15.6" 4K, Retina)
//!
//! Every target scale is strictly snapped through `math::snap_scale` to guarantee
//! integer compositor divisors.
//! Also computes synchronous `GDK_SCALE` integers for GTK and XWayland crispness.

use crate::display::math::snap_scale;
use std::fs;

/// Computes raw pixel density in dots per inch.
pub fn calculate_dpi(width: u32, physical_width_mm: u32) -> f32 {
    if physical_width_mm == 0 {
        return 96.0; // standard default DPI
    }
    (width as f32 * 25.4) / physical_width_mm as f32
}

/// Classifies raw DPI into calibrated human-ergonomic scale tiers.
pub fn dpi_bucket(dpi: f32) -> f32 {
    if dpi < 40.0 || dpi > 700.0 {
        // Fictitious or broken EDID -> standard 1.0x fallback
        1.0
    } else if dpi <= 120.0 {
        1.0
    } else if dpi <= 150.0 {
        1.25
    } else if dpi <= 230.0 {
        1.5
    } else if dpi <= 290.0 {
        1.75
    } else {
        2.0
    }
}

/// Detects whether Nexa is running inside a virtual machine guest (QEMU, KVM, VirtualBox, VMware, Hyper-V, Xen).
/// Pure Rust sysfs/procfs inspection — zero external process spawns.
pub fn is_vm_guest() -> bool {
    if let Ok(v) = std::env::var("NEXA_DISPLAY_VM") {
        match v.trim() {
            "1" | "true" => return true,
            "0" | "false" => return false,
            _ => {}
        }
    }

    const VM_SIGNATURES: &[&str] = &[
        "qemu",
        "kvm",
        "virtualbox",
        "oracle vm",
        "vmware",
        "bochs",
        "xen",
        "parallels",
        "bhyve",
        "microsoft corporation virtual machine",
        "amazon ec2",
        "google compute engine",
    ];

    for dmi_file in [
        "/sys/class/dmi/id/product_name",
        "/sys/class/dmi/id/sys_vendor",
        "/sys/class/dmi/id/board_vendor",
        "/sys/class/dmi/id/chassis_vendor",
        "/sys/hypervisor/type",
    ] {
        if let Ok(raw) = fs::read_to_string(dmi_file) {
            let lower = raw.trim().to_ascii_lowercase();
            if !lower.is_empty() && VM_SIGNATURES.iter().any(|sig| lower.contains(sig)) {
                return true;
            }
        }
    }

    if let Ok(cpuinfo) = fs::read_to_string("/proc/cpuinfo") {
        for line in cpuinfo.lines() {
            if line.starts_with("flags") && line.split_whitespace().any(|w| w == "hypervisor") {
                return true;
            }
        }
    }

    false
}

/// Computes the mathematically snapped auto-scale for a monitor based on physical DPI.
pub fn autoscale_for_monitor(
    name: &str,
    width: u32,
    height: u32,
    physical_width_mm: u32,
    is_vm: bool,
) -> f32 {
    if is_vm
        || name.starts_with("Virtual-")
        || name.starts_with("HEADLESS-")
        || name.starts_with("XWAYLAND-")
        || physical_width_mm == 0
        || width == 0
        || height == 0
    {
        return 1.0;
    }

    let dpi = calculate_dpi(width, physical_width_mm);
    let target = dpi_bucket(dpi);
    snap_scale(width, height, target)
}

/// Calculates `GDK_SCALE` environment integer for GTK and XWayland apps.
/// Returns nearest integer (minimum 1) when every active display agrees on scale,
/// otherwise 1 (since fractional native Wayland displays scale themselves).
pub fn calculate_gdk_scale(active_scales: &[f32]) -> i32 {
    if active_scales.is_empty() {
        return 1;
    }

    let first = active_scales[0];
    let all_agree = active_scales.iter().all(|&s| (s - first).abs() < 0.05);

    if all_agree {
        ((first + 0.5).floor() as i32).max(1)
    } else {
        1
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_dpi_calculation() {
        // 14" laptop 1920x1080 (approx 310mm wide) -> ~157 DPI
        let dpi = calculate_dpi(1920, 310);
        assert!((dpi - 157.0).abs() < 2.0);
        assert_eq!(dpi_bucket(dpi), 1.5);
    }

    #[test]
    fn test_gdk_scale() {
        assert_eq!(calculate_gdk_scale(&[1.0, 1.0]), 1);
        assert_eq!(calculate_gdk_scale(&[1.5, 1.5]), 2);
        assert_eq!(calculate_gdk_scale(&[2.0, 2.0]), 2);
        assert_eq!(calculate_gdk_scale(&[1.0, 2.0]), 1);
    }
}
