//! Immutable Hardware Identity & Topology Fingerprinting (`identity.rs`)
//!
//! Linux kernel DRM frequently renumbers connector names (`DP-1` -> `DP-2`, `HDMI-A-1` -> `HDMI-A-2`)
//! across reboots, dock reconnects, or multi-port adapters.
//! Keying monitor profiles by raw connector names causes lost scales, scrambled arrangements,
//! and repeated setup prompts.
//!
//! This module implements immutable hardware fingerprinting:
//! - `mon_id`: `make|model|serial` (exact hardware serial)
//! - `id_mm`: `make|model` (resilient fallback for displays with volatile serials, like LG/Samsung TVs)
//! - Fallback to connector name only if the EDID is completely blank.

/// Generates an immutable hardware identity key (`make|model|serial`).
/// Falls back to connector name if EDID contains no make, model, or serial.
pub fn build_mon_id(make: &str, model: &str, serial: &str, connector_name: &str) -> String {
    let m = make.trim();
    let modl = model.trim();
    let s = serial.trim();

    if m.is_empty() && modl.is_empty() && s.is_empty() {
        return connector_name.to_string();
    }

    let combined = format!("{}|{}|{}", m, modl, s);
    if combined == "||" {
        connector_name.to_string()
    } else {
        combined
    }
}

/// Extracts make and model key (`make|model`) from a full `mon_id` or raw fields.
pub fn build_id_mm(make: &str, model: &str) -> String {
    format!("{}|{}", make.trim(), model.trim())
}

/// Parses an existing `mon_id` string into its `id_mm` prefix.
pub fn extract_id_mm(mon_id: &str) -> String {
    let parts: Vec<&str> = mon_id.split('|').collect();
    if parts.len() >= 2 {
        format!("{}|{}", parts[0], parts[1])
    } else {
        mon_id.to_string()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_build_mon_id() {
        assert_eq!(
            build_mon_id("LG Electronics", "27GP850", "102NTPQ94812", "DP-1"),
            "LG Electronics|27GP850|102NTPQ94812"
        );
        assert_eq!(build_mon_id("", "", "", "DP-2"), "DP-2");
    }

    #[test]
    fn test_extract_id_mm() {
        assert_eq!(
            extract_id_mm("LG Electronics|27GP850|102NTPQ94812"),
            "LG Electronics|27GP850"
        );
    }
}
