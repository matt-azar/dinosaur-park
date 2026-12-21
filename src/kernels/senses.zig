//! One set of senses for every animal: how clearly an animal notices a
//! hunter by sight, scent and sound. Callers pass what the hunter is doing.
//! The answer is 1 at the edge of noticing and grows as the hunter gets
//! closer or easier to notice.
const std = @import("std");
const map_zig = @import("map.zig");
const Point = @import("storage.zig").host.Vector3;

/// The direction the wind blows toward, and its strength from 0 to 1.
pub const Wind = struct { x: f64 = 0, z: f64 = 0, strength: f64 = 0 };

/// From this much notice an animal lifts its head and looks. At 1 it is
/// alarmed.
pub const uneasy = 0.75;
/// Scent reaches this share of the sight radius straight downwind in the
/// strongest wind.
pub const scent_share = 0.85;
/// Every animal hears a moving hunter this near, however softly it treads.
pub const tread_m = 3.0;
/// How much farther a flat-out run carries for a hunter one meter in girth.
pub const run_m = 30.0;

/// How far from its source a scent carries toward an animal that lies
/// (dx, dz) from the source, `gap` m away. Only a cone downwind smells it.
pub fn scentRange(wind: Wind, dx: f64, dz: f64, gap: f64, reach: f64) f64 {
    const along = (dx * wind.x + dz * wind.z) / gap;
    return reach * scent_share * @max(0, along * 2 - 1) * wind.strength;
}

/// How far footfalls carry. `effort` is speed over running speed.
pub fn soundRange(effort: f64, girth_m: f64) f64 {
    if (effort <= 0.01) return 0;
    const e = @min(1, effort);
    return tread_m + run_m * e * e * girth_m;
}

/// Animals see best ahead and least behind: 1 within about 80 degrees of
/// the nose, falling to 0.5 straight behind.
pub fn facing(heading: f64, dx: f64, dz: f64) f64 {
    const off = @abs(map_zig.wrapPi(std.math.atan2(dx, dz) - heading));
    return 1 - 0.5 * std.math.clamp((off - 1.4) / (std.math.pi - 1.4), 0, 1);
}

pub const Observer = struct { x: f64, eye: f64, z: f64, heading: f64 };
pub const Hunter = struct {
    x: f64,
    /// The height of the part of its body that shows.
    y: f64,
    z: f64,
    /// The share of the observer's sight radius at which its bearing shows.
    seen: f64 = 1,
    /// How far its footfalls carry, in meters.
    sound: f64 = 0,
};

/// How clearly the observer notices the hunter. `sight` is how far it sees
/// an animal in the open now, `nose` how far it smells one in a full wind.
pub fn exposure(m: *const map_zig.Map, wind: Wind, a: Observer, h: Hunter, sight: f64, nose: f64) f64 {
    const dx = a.x - h.x;
    const dz = a.z - h.z;
    const gap = @max(0.1, std.math.hypot(dx, dz));
    const other = @max(scentRange(wind, dx, dz, gap, nose), h.sound) / gap;
    const open = sight * h.seen * facing(a.heading, -dx, -dz) / gap;
    // The sight line costs most, so ask for it only when it can matter.
    if (open <= other or open < uneasy) return other;
    const clear = m.sight(point(a.x, a.eye, a.z), point(h.x, h.y, h.z));
    return @max(other, open * clear);
}

pub fn point(x: f64, y: f64, z: f64) Point {
    return .{ .x = @floatCast(x), .y = @floatCast(y), .z = @floatCast(z) };
}
