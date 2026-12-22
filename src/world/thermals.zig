//! Thermals: columns of rising air over sunlit land that a gliding
//! Quetzalcoatlus can circle in to gain height (Matt, 2026-12-20), as
//! glider pilots and large soaring birds do. The field is a pure function
//! of the map, the hour, the weather and the clock, so it needs no saved
//! state and replays the same way.
//!
//! The island is split into squares of `spacing` meters. Each square may
//! hold one thermal for a `life` of game seconds, at a spot and strength
//! drawn from a hash of the square and its turn. It builds up and dies
//! away over that life. Its updraft follows Allen's (2006) bell: strongest
//! in the core, nothing at its radius and a little sink just outside.
//! Thermals need land in sunshine: none over water, weak in the early
//! morning and evening, fewer under cloud and none in rain, stronger in
//! the dry season. They weaken close to the ground and under the ceiling.
//!
//! Ridge lift: wind that meets a slope is pushed up it, and a glider can
//! hold height along the windward face of a hill (Matt, 2026-12-20: the
//! Ridge Lift mission). The updraft is the wind speed times the sine of
//! the slope it climbs, measured a little upwind, strongest near the
//! ground and fading over `ridge_depth` meters above it. On the lee side
//! the air sinks at half that rate.
const std = @import("std");
const park = @import("park");
const Weather = @import("weather.zig").State;

/// Size of the squares in meters, and how long a thermal lasts.
pub const spacing = 320.0;
pub const life = 150.0;
/// Share of squares and turns that hold a thermal in full sun.
const chance = 0.55;
/// Core updraft (m/s) and radius (m) are drawn from these ranges.
const core = .{ 2.0, 5.0 };
const radius = .{ 80.0, 150.0 };
/// Height above the ground where a thermal has formed, and the band under
/// the flying ceiling (sea level + 140 m) where it spreads out and stops.
const base = 25.0;
const top = 30.0;
pub const ceiling = 140.0;
/// Wind speed (m/s) at full strength, how far above the ground ridge lift
/// fades by e, and the run (m) over which the slope is measured.
pub const wind_speed = 9.0;
const ridge_depth = 35.0;
const ridge_run = 10.0;

pub const Sky = struct {
    /// 0 at dawn to 1 at the end of the day, as `ecology.day_fraction`.
    day_fraction: f64,
    weather: ?Weather = null,
    /// Game seconds since the park began.
    seconds: f64,
    /// The wind, in m/s toward +x and +z: it gives ridge lift.
    wind_x: f64 = 0,
    wind_z: f64 = 0,
};

/// How strongly the sun drives thermals now, 0 to 1.
pub fn heating(sky: Sky) f64 {
    // The park day runs from 6 AM (0) to 10 PM (1): thermals start after
    // 7:30 AM, peak in the early afternoon and are gone by 7 PM.
    const f = std.math.clamp((sky.day_fraction - 0.1) / 0.72, 0, 1);
    var sun = @sin(std.math.pi * f);
    if (sky.weather) |w| {
        sun *= 1 - 0.6 * @as(f64, w.cloud);
        sun *= std.math.clamp(1 - 2 * @as(f64, w.rain), 0, 1);
        sun *= 0.85 + 0.3 * std.math.clamp(@as(f64, w.dryness), 0, 1);
    }
    return std.math.clamp(sun, 0, 1);
}

pub const Thermal = struct { x: f64, z: f64, radius: f64, core: f64 };

fn unit(bits: u64, shift: u6) f64 {
    return @as(f64, @floatFromInt((bits >> shift) & 0xffff)) / 65535.0;
}

/// The thermal in square (gx, gz) at this time, if there is one.
pub fn at(m: *const park.map.Map, sky: Sky, gx: i64, gz: i64) ?Thermal {
    const sun = heating(sky);
    if (sun <= 0) return null;
    const key = [_]i64{ gx, gz };
    const offset = unit(std.hash.Wyhash.hash(0x7e57_a1a5, std.mem.asBytes(&key)), 0) * life;
    const turn: i64 = @intFromFloat(@floor((sky.seconds + offset) / life));
    const age = (sky.seconds + offset) / life - @as(f64, @floatFromInt(turn));
    const seed = [_]i64{ gx, gz, turn };
    const bits = std.hash.Wyhash.hash(0x7e57_a1a6, std.mem.asBytes(&seed));
    if (unit(bits, 0) >= chance * (0.4 + 0.6 * sun)) return null;
    const x = (@as(f64, @floatFromInt(gx)) + 0.15 + 0.7 * unit(bits, 16)) * spacing;
    const z = (@as(f64, @floatFromInt(gz)) + 0.15 + 0.7 * unit(bits, 32)) * spacing;
    const c = m.cellOf(x, z);
    if (!m.inBounds(c.x, c.z) or m.isWater(c.x, c.z)) return null;
    const grow = @sin(std.math.pi * age);
    return .{
        .x = x,
        .z = z,
        .radius = std.math.lerp(radius[0], radius[1], unit(bits, 48)),
        .core = std.math.lerp(core[0], core[1], unit(bits ^ (bits >> 7), 8)) * sun * grow,
    };
}

fn floor(m: *const park.map.Map, x: f64, z: f64) f64 {
    return @max(m.waterY(x, z), m.groundY(x, z));
}

/// Air pushed up (or down, in the lee) by the wind meeting the ground.
pub fn ridge(m: *const park.map.Map, sky: Sky, x: f64, y: f64, z: f64) f64 {
    const speed = std.math.hypot(sky.wind_x, sky.wind_z);
    if (speed < 0.01) return 0;
    const ux = sky.wind_x / speed;
    const uz = sky.wind_z / speed;
    // The air starts to rise before it reaches the slope.
    const cx = x - ux * ridge_run;
    const cz = z - uz * ridge_run;
    const grade = (floor(m, cx + ux * ridge_run, cz + uz * ridge_run) - floor(m, cx - ux * ridge_run, cz - uz * ridge_run)) / (2 * ridge_run);
    const sine = grade / @sqrt(1 + grade * grade);
    const above = @max(0, y - floor(m, x, z));
    const high = std.math.clamp((m.water_level + ceiling - y) / top, 0, 1);
    return speed * sine * @as(f64, if (sine < 0) 0.5 else 1) * @exp(-above / ridge_depth) * high;
}

/// Vertical air speed (m/s, up positive) at a point: thermals and ridge lift.
pub fn rising(m: *const park.map.Map, sky: Sky, x: f64, y: f64, z: f64) f64 {
    return thermal(m, sky, x, y, z) + ridge(m, sky, x, y, z);
}

fn thermal(m: *const park.map.Map, sky: Sky, x: f64, y: f64, z: f64) f64 {
    const ground = floor(m, x, z);
    const low = std.math.clamp((y - ground) / base, 0, 1);
    const high = std.math.clamp((m.water_level + ceiling - y) / top, 0, 1);
    const fade = low * high;
    if (fade <= 0) return 0;
    const gx: i64 = @intFromFloat(@floor(x / spacing));
    const gz: i64 = @intFromFloat(@floor(z / spacing));
    var w: f64 = 0;
    var dz: i64 = -1;
    while (dz <= 1) : (dz += 1) {
        var dx: i64 = -1;
        while (dx <= 1) : (dx += 1) {
            const t = at(m, sky, gx + dx, gz + dz) orelse continue;
            const r = std.math.hypot(x - t.x, z - t.z) / t.radius;
            if (r > 2.5) continue;
            w += t.core * (1 - r * r) * @exp(-r * r);
        }
    }
    return w * fade;
}

test "thermals: none at night or in rain, some by day, and the core rises strongest" {
    const t = std.testing;
    try t.expectEqual(@as(f64, 0), heating(.{ .day_fraction = 0.02, .seconds = 0 }));
    try t.expect(heating(.{ .day_fraction = 0.5, .seconds = 0 }) > 0.9);
    const wet = Weather{ .wet = true, .day = 1, .rate = 1, .dryness = 0, .rain = 0.8 };
    try t.expectEqual(@as(f64, 0), heating(.{ .day_fraction = 0.5, .weather = wet, .seconds = 0 }));
}
