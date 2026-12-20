//! How much a fall hurts (Matt, 2026-12-20: "Add fall damage"). One
//! curve for every body that falls: a goat or pig a Quetzalcoatlus lets
//! go of, or a guest (`player/played_swoop.zig`).
const std = @import("std");

/// Meters of drop that do no harm.
pub const safe = 3.0;
/// Meters of drop that take all of a body's health: about five floors,
/// where falls onto hard ground are usually fatal for people.
pub const deadly = 15.0;
/// Water breaks a fall: a drop into it counts as this share of its height.
pub const water_share = 0.35;
/// The share of health lost at which a guest dies of the fall rather
/// than being taken to the clinic.
pub const fatal = 0.75;

/// The share of its health (0 to 1) a body loses falling `drop` meters,
/// onto ground or into water.
pub fn injury(drop: f64, water: bool) f64 {
    const height = if (water) drop * water_share else drop;
    return std.math.clamp((height - safe) / (deadly - safe), 0, 1);
}

test "fall damage: harmless low, deadly high, softened by water" {
    const t = std.testing;
    try t.expectEqual(@as(f64, 0), injury(2.5, false));
    try t.expectEqual(@as(f64, 1), injury(20, false));
    try t.expect(injury(9, false) > 0.4 and injury(9, false) < 0.6);
    try t.expectEqual(@as(f64, 0), injury(8, true));
    try t.expect(injury(20, true) < injury(20, false));
}
