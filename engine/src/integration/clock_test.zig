//! Compare frame pacing with exact tick numbers and check the state a save keeps.
const std = @import("std");
const sim = @import("clock.zig");
const Clock = sim.Clock;
const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;
const second = std.time.ns_per_s;

fn runFrame(clock: *Clock, elapsed_ns: u64) !u8 {
    const count = try clock.frame(elapsed_ns);
    const first = clock.tick;
    for (0..count) |i| try expectEqual(first + i + 1, try clock.step());
    return count;
}

test "15 Hz at all three game speeds across 30, 60 and 144 fps" {
    try expectEqual(@as(f64, 1.0 / 15.0), sim.TICK);
    for ([_]u8{ 1, 2, 4 }) |speed| {
        for ([_]u64{ 30, 60, 144 }) |fps| {
            var clock: Clock = .{};
            try clock.setSpeed(speed);
            var previous: u64 = 0;
            var frame: u64 = 1;
            while (frame <= fps * 90) : (frame += 1) {
                // The first whole nanosecond at or after this frame boundary.
                const now = (frame * second + fps - 1) / fps;
                _ = try runFrame(&clock, now - previous);
                try expectEqual(frame * 15 * speed / fps, clock.tick);
                previous = now;
            }
            try expectEqual(@as(u32, 0), clock.phase);
        }
    }
}

test "a fractional tick survives pause, speed changes and exact stepping" {
    var clock: Clock = .{};
    try clock.setSpeed(2);
    try expectEqual(1, try runFrame(&clock, 50_000_000));
    try expectEqual(0.5, clock.alpha());
    try clock.setSpeed(0);
    try expectEqual(0, try runFrame(&clock, 17 * second));
    try expectEqual(2, try clock.step());
    try expectEqual(0.5, clock.alpha());
    clock.unpause();
    try expectEqual(2, clock.speed);
    try clock.setSpeed(4);
    try expectEqual(2, try runFrame(&clock, 25_000_000));
    try expectEqual(4, clock.tick);
    try expectEqual(0.0, clock.alpha());
    clock.pause();
    try clock.setSpeed(1);
    try expectEqual(3, try runFrame(&clock, 200_000_000));
}

test "stall drops excess whole ticks without carrying debt into the next frame" {
    var clock: Clock = .{};
    try expectEqual(8, try runFrame(&clock, 650_000_000)); // 9.75 ticks
    try expectEqual(0.75, clock.alpha());
    try expectEqual(0, try runFrame(&clock, 0));
    try expectEqual(1, try runFrame(&clock, 16_666_667));
    try expectEqual(5, clock.phase);
    try clock.setSpeed(4);
    try expectEqual(8, try runFrame(&clock, std.math.maxInt(u64)));
    try expectEqual(17, clock.tick);
    try expectEqual(5 + (std.math.maxInt(u64) % second) * 60 % second, clock.phase);
}

test "resume from a partial tick gives the same future ticks and fractions" {
    var clock: Clock = .{ .tick = 1234, .speed = 4 };
    _ = try runFrame(&clock, 23_456_789);
    clock.pause();
    var restored: Clock = .{
        .tick = clock.tick,
        .phase = clock.phase,
        .speed = clock.speed,
        .paused = clock.paused,
    };
    try restored.validate();
    try expectEqual(0, try runFrame(&restored, second));
    clock.unpause();
    restored.unpause();
    for ([_]u64{ 1, 16_666_667, 56_789_123, 275_999_999 }) |elapsed_ns| {
        try expectEqual(try runFrame(&clock, elapsed_ns), try runFrame(&restored, elapsed_ns));
        try expectEqual(clock, restored);
    }
}

test "invalid saves, speed requests and counter overflow leave time untouched" {
    for ([_]u8{ 0, 3, 255 }) |bad| {
        const invalid: Clock = .{ .speed = bad, .paused = true };
        try expectError(error.InvalidSpeed, invalid.validate());
    }
    var clock: Clock = .{ .phase = second };
    try expectError(error.InvalidPhase, clock.frame(0));
    const before: Clock = .{ .tick = std.math.maxInt(u64) - 1, .phase = 2, .speed = 2 };
    clock = before;
    try expectError(error.InvalidSpeed, clock.setSpeed(3));
    try expectError(error.TickOverflow, clock.frame(100_000_000));
    try expectEqual(before, clock);
    try expectEqual(std.math.maxInt(u64), try clock.step());
    try expectError(error.TickOverflow, clock.step());
    try expectEqual(std.math.maxInt(u64), clock.tick);
}
