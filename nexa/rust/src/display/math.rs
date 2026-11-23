//! Hyprland Exact Integer Divisor Math Engine (`math.rs`)
//!
//! Hyprland compositor (`src/output/Monitor.cpp`) enforces that valid scales MUST be
//! a 1/120th multiple AND MUST divide both mode pixel width and height into whole
//! logical pixels:
//!   `((w * 120) % k == 0) && ((h * 120) % k == 0)`
//!
//! Passing any non-divisor scale triggers Hyprland's intrusive red "Invalid scale"
//! text overlay, silent compositor overrides, fractional font blur, and frame stutters.
//!
//! This module provides pure Rust integer arithmetic reproducing Hyprland's exact
//! acceptance set, snapping targets, and calculating user-facing scale ladders.

/// Generates the exact set of valid scales accepted by Hyprland for a given resolution.
/// `k` represents the 1/120 multiplier (e.g. k=120 -> 1.0x, k=150 -> 1.25x, k=180 -> 1.5x, k=240 -> 2.0x).
/// Scale range checked is 0.25x (k=30) through 6.0x (k=720).
pub fn valid_scales(width: u32, height: u32) -> Vec<f32> {
    if width == 0 || height == 0 {
        return vec![1.0];
    }

    let w120 = width as u64 * 120;
    let h120 = height as u64 * 120;

    let mut scales = Vec::new();
    for k in 30..=720 {
        if (w120 % k == 0) && (h120 % k == 0) {
            let scale = ((k as f64 / 120.0) * 10000.0).round() / 10000.0;
            scales.push(scale as f32);
        }
    }

    if scales.is_empty() {
        vec![1.0]
    } else {
        scales
    }
}

/// Snaps an arbitrary target scale (e.g. from DPI calculation or user input)
/// to the closest mathematically valid divisor for `(width, height)`.
/// k=120 (1.0x) is always an exact divisor, guaranteeing a result is always found.
pub fn snap_scale(width: u32, height: u32, target: f32) -> f32 {
    let valid = valid_scales(width, height);
    let mut best_scale = 1.0;
    let mut min_diff = f32::MAX;

    for &s in &valid {
        let diff = (s - target).abs();
        if diff < min_diff {
            min_diff = diff;
            best_scale = s;
        }
    }

    best_scale
}

/// Returns the user-facing scale ladder for UI selectors (e.g. QuickShell chips or sliders).
/// Constrained to range [1.0, 3.0], ensuring logical width >= 640 and logical height >= 360
/// so desktop viewports remain usable.
pub fn ladder_scales(width: u32, height: u32, is_transformed_90_or_270: bool) -> Vec<f32> {
    let (lw, lh) = if is_transformed_90_or_270 {
        (height, width)
    } else {
        (width, height)
    };

    let all_valid = valid_scales(width, height);
    let ladder: Vec<f32> = all_valid
        .into_iter()
        .filter(|&s| {
            s >= 1.0
                && s <= 3.0
                && ((lw as f32 / s) >= 640.0)
                && ((lh as f32 / s) >= 360.0)
        })
        .collect();

    if ladder.is_empty() {
        vec![1.0]
    } else {
        ladder
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_valid_scales_1080p() {
        let scales = valid_scales(1920, 1080);
        assert!(scales.contains(&1.0));
        assert!(scales.contains(&1.25)); // 1920/1.25 = 1536, 1080/1.25 = 864
        // 1.5 on 1920x1080: 1920 / 1.5 = 1280, 1080 / 1.5 = 720 (integer)
        assert!(scales.contains(&1.5));
    }

    #[test]
    fn test_snap_scale() {
        // 1920x1080 snapped to 1.25 should be exactly 1.25
        assert_eq!(snap_scale(1920, 1080, 1.25), 1.25);
        // Snapping an invalid float near 1.25 should round to 1.25
        assert_eq!(snap_scale(1920, 1080, 1.26), 1.25);
    }

    #[test]
    fn test_ladder() {
        let ladder = ladder_scales(1920, 1080, false);
        assert!(!ladder.is_empty());
        assert!(ladder[0] >= 1.0);
        assert!(*ladder.last().unwrap() <= 3.0);
    }
}
