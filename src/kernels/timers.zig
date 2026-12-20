//! Exact time for countdowns, cooldowns and ages.
//!
//! A tick is 1/15 s, which a float cannot hold exactly, so `timer -= dt`
//! drifts: a 0.5 s timer fires after 7 or 8 ticks depending on rounding, and
//! two ages summed from the same ticks need not compare equal. These helpers
//! do the arithmetic in whole units of 1/3600 s (a tick is 240 of them, and
//! the steps tests use, such as 0.1, 0.25 or 1/30 s, are whole units too) and
//! store the result as the float nearest to that count of seconds. Fields keep
//! their unit (seconds, or days for ages), so saves, the interface and tests
//! read them as before, while every value stepped here is an exact count.
const std = @import("std");

/// Simulation ticks a second. Same as `integration/clock.zig` HZ.
pub const HZ = 15;
/// Units a second.
pub const UNITS: f64 = 3600.0;
/// One tick in seconds, as the clock gives it.
pub const TICK: f64 = 1.0 / @as(f64, HZ);

/// Seconds to whole units.
pub inline fn units(s: f64) f64 {
    return @round(s * UNITS);
}

/// Whole units back to seconds.
pub inline fn secs(n: f64) f64 {
    return n / UNITS;
}

/// `x` seconds snapped to the unit grid.
pub inline fn snap(x: f64) f64 {
    return secs(units(x));
}

/// `x - dt`, exactly.
pub inline fn sub(x: f64, dt: f64) f64 {
    return secs(units(x) - units(dt));
}

/// `x + dt`, exactly.
pub inline fn add(x: f64, dt: f64) f64 {
    return secs(units(x) + units(dt));
}

/// A cooldown: `x - dt`, not below zero.
pub inline fn down(x: f64, dt: f64) f64 {
    return @max(0.0, sub(x, dt));
}

/// An age in days of `day` seconds, grown by `dt` seconds, exactly.
pub inline fn addDays(age: f64, dt: f64, day: f64) f64 {
    const per = units(day);
    return (@round(age * per) + units(dt)) / per;
}

/// The same, taken off and not below zero.
pub inline fn downDays(x: f64, dt: f64, day: f64) f64 {
    const per = units(day);
    return @max(0.0, (@round(x * per) - units(dt)) / per);
}

/// `1 - e^(-k dt)`, the share of the way an eased value moves in `dt`. At the
/// simulation's own tick it is a constant the compiler works out, so no
/// platform math library decides it. Other steps (tests) compute it.
pub inline fn ease(comptime k: f64, dt: f64) f64 {
    const at_tick = comptime 1.0 - @exp(-k * TICK);
    return if (dt == TICK) at_tick else 1.0 - @exp(-k * dt);
}

/// `e^(-k dt)`, a drag kept over `dt`, constant at the tick like `ease`.
pub inline fn keep(comptime k: f64, dt: f64) f64 {
    const at_tick = comptime @exp(-k * TICK);
    return if (dt == TICK) at_tick else @exp(-k * dt);
}

/// `1 - e^(-x)` for small `x` (up to 0.05) by its series in plain
/// arithmetic, the same on every platform. Larger `x` falls back to `@exp`.
pub fn easeSmall(x: f64) f64 {
    if (!(x >= 0.0 and x <= 0.05)) return 1.0 - @exp(-x);
    // x (1 - x/2 (1 - x/3 (1 - ...))): ten terms leave under 1e-20 of x.
    var acc: f64 = 1.0;
    var n: f64 = 10.0;
    while (n >= 2.0) : (n -= 1.0) acc = 1.0 - x / n * acc;
    return x * acc;
}

test "a countdown fires on the same tick every time" {
    var t: f64 = 0.5;
    var n: u32 = 0;
    while (t > 0.0) : (n += 1) t = sub(t, TICK);
    try std.testing.expectEqual(@as(u32, 8), n);
    try std.testing.expectEqual(@as(f64, 0.0) - secs(120), t);
    // Plain floats: the same count needs luck.
    var a: f64 = 0.0;
    var b: f64 = 0.0;
    for (0..7200) |_| a = add(a, TICK);
    for (0..3600) |_| b = add(b, 2 * TICK);
    try std.testing.expectEqual(a, b);
    try std.testing.expectEqual(@as(f64, 480.0), a);
}

test "ages in days add up exactly" {
    var a: f64 = 0.0;
    var b: f64 = 0.0;
    for (0..7200) |_| a = addDays(a, TICK, 480.0);
    for (0..720) |_| b = addDays(b, 10 * TICK, 480.0);
    try std.testing.expectEqual(@as(f64, 1.0), a);
    try std.testing.expectEqual(a, b);
    try std.testing.expectEqual(@as(f64, 0.0), downDays(0.5, 300.0, 480.0));
}

test "test steps are whole units" {
    try std.testing.expectEqual(@as(f64, 240), units(TICK));
    for ([_]f64{ 0.1, 0.25, 1.0 / 30.0, 0.05, 1.0 / 60.0, 0.5 }) |dt| {
        try std.testing.expectEqual(dt, secs(units(dt)));
    }
}

test "ease at the tick is the constant" {
    try std.testing.expectApproxEqAbs(1.0 - @exp(-9.0 / 15.0), ease(9.0, TICK), 1e-15);
    try std.testing.expectApproxEqAbs(1.0 - @exp(-9.0 * 0.2), ease(9.0, 0.2), 1e-15);
    try std.testing.expectApproxEqAbs(@exp(-0.9 / 15.0), keep(0.9, TICK), 1e-15);
    for ([_]f64{ 0.0, 1e-9, 0.2 / 7200.0, 0.2 / 15.0, 0.05 }) |x| {
        // `1 - @exp(-x)` loses digits to cancellation for small x: compare with expm1.
        try std.testing.expectApproxEqRel(-std.math.expm1(-x), easeSmall(x), 1e-15);
    }
}
