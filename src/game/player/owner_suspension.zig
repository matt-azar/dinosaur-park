//! Render-only suspension of the occupied vehicle. The four tyres follow
//! the road under an overpass, or its deck on a road bridge. Body lean has
//! no effect on the collision shape, passenger positions or saved state.
const std = @import("std");
const park = @import("park");
const motor = @import("owner_motor.zig");
const Entity = @import("../simulation/entities.zig").Entity;

const Spring = struct {
    angle: f64 = 0,
    velocity: f64 = 0,

    fn approach(self: *Spring, target: f64, limit: f64) void {
        const displacement = std.math.clamp(target, -limit, limit) - self.angle;
        self.velocity += (90 * displacement - 11 * self.velocity) * motor.dt;
        self.angle = std.math.clamp(self.angle + self.velocity * motor.dt, -limit, limit);
    }
};

const Contact = struct {
    rise: f64,
    pitch: f64,
    roll: f64,

    fn sample(e: *const Entity, heading: f64) Contact {
        const m = &park.world.get().map;
        const wheelbase = motor.Car.of(e.role).wheelbase;
        const track: f64 = switch (e.role) {
            .bus => 2.05,
            .medic, .security => 1.3,
            else => 1.6,
        };
        const sn = @sin(heading);
        const cs = @cos(heading);
        var heights: [4]f64 = undefined;
        for (&heights, 0..) |*height, i| {
            const along = wheelbase * (if (i < 2) @as(f64, 0.5) else -0.5);
            const across = track * (if (i % 2 == 0) @as(f64, -0.5) else 0.5);
            const x = e.x + along * sn + across * cs;
            const z = e.z + along * cs - across * sn;
            const at = m.cellOf(x, z);
            // A tyre overhanging a bank should never follow the riverbed.
            height.* = if (!m.inBounds(at.x, at.z) or (m.isWater(at.x, at.z) and !m.isDrivable(at.x, at.z))) e.y else m.roadY(x, z);
        }
        const fl, const fr, const bl, const br = heights;
        return .{
            // A crest can be much higher than both axles. Limit only
            // discontinuities steeper than the bank the chassis can follow.
            .rise = std.math.clamp((fl + fr + bl + br) * 0.25 - e.y, -wheelbase * 0.25, wheelbase * 0.25),
            .pitch = std.math.atan2((bl + br) - (fl + fr), 2 * wheelbase),
            .roll = std.math.atan2((fr + br) - (fl + bl), 2 * track),
        };
    }
};

pub const Suspension = struct {
    pitch: Spring = .{},
    roll: Spring = .{},
    rise: f64 = 0,

    /// Signed turn in radians and speed change over one control interval.
    /// Advancing here keeps drawing side-effect free, even with two cameras.
    pub fn settle(self: *Suspension, e: *const Entity, heading: f64, turn: f64, speed: f64, delta_speed: f64, travelled: f64, steps: u8) void {
        if (e.role == .helicopter) return;
        const duration = motor.dt * @as(f64, @floatFromInt(steps));
        const softness: f64 = if (e.role == .bus) 0.7 else 1;
        const contact = Contact.sample(e, heading);
        var pitch = contact.pitch - std.math.clamp(delta_speed / duration, -12, 12) * 0.0075 * softness;
        var roll = contact.roll - std.math.clamp(turn * speed / duration, -9, 9) * 0.012 * softness;
        const m = &park.world.get().map;
        const c = m.cellOf(e.x, e.z);
        if (e.role != .tour and @abs(speed) > 0.5 and !m.isRoad(c.x, c.z) and !m.isBuilt(c.x, c.z)) {
            const rough = @min(1, @abs(speed) / 6) * 0.022;
            pitch += (@sin(travelled * 1.9) + 0.6 * @sin(travelled * 4.3 + 1)) * rough;
            roll += (@sin(travelled * 1.3 + 2) + 0.6 * @sin(travelled * 3.7)) * rough;
        }
        // Pose.current already interpolates world elevation between
        // ticks. Filtering the difference from center height a second
        // time lifts all four wheels as the center crosses a ridge.
        self.rise = contact.rise;
        for (0..steps) |_| {
            self.pitch.approach(pitch, 0.42);
            self.roll.approach(roll, 0.28);
        }
    }
};

test "vehicle springs follow a banked road and lean under braking and turning" {
    const t = std.testing;
    defer park.world.shutdown();
    const m = &park.world.get().map;
    const n = 16;
    const cells: [n * n]u8 = @splat(0);
    const road: [n * n]u8 = @splat(1);
    const deck: [n * n]f32 = @splat(0);
    var hill: [(n + 1) * (n + 1)]f32 = undefined;
    for (&hill, 0..) |*h, i| {
        const x: f32 = @floatFromInt(i % (n + 1));
        const z: f32 = @floatFromInt(i / (n + 1));
        h.* = 1 + 0.44 * x + 0.64 * z;
    }
    var heights = park.storage.host.PackedFloat32Array.fromSlice(&hill);
    defer heights.deinit();
    try t.expect(m.setHeights(&heights, n, 2));
    try t.expect(m.setCells(n, &cells, &cells, &road, &cells, &cells, &cells, &cells, &cells, &cells, &deck));
    var e = Entity{ .x = 16, .z = 16, .y = m.roadY(16, 16), .role = .maintenance };
    var springs = Suspension{};
    for (0..45) |_| springs.settle(&e, 0, 0, 0, 0, 0, 4);
    try t.expectApproxEqAbs(-std.math.atan(@as(f64, 0.32)), springs.pitch.angle, 1e-5);
    try t.expectApproxEqAbs(std.math.atan(@as(f64, 0.22)), springs.roll.angle, 1e-5);
    for (0..45) |_| springs.settle(&e, 0, 0.04, 10, -0.4, 0, 4);
    try t.expectApproxEqAbs(-std.math.atan(@as(f64, 0.32)) + 6 * 0.0075, springs.pitch.angle, 1e-5);
    try t.expectApproxEqAbs(std.math.atan(@as(f64, 0.22)) - 6 * 0.012, springs.roll.angle, 1e-5);
    e.role = .helicopter;
    springs = .{};
    springs.settle(&e, 0, 0.04, 10, -0.4, 0, 4);
    try t.expectEqual(Suspension{}, springs);
}

test "drive parity four tire heights, braking dive and spring rebound over a side sloped crest" {
    const t = std.testing;
    defer park.world.shutdown();
    const m = &park.world.get().map;
    const n = 16;
    const cells: [n * n]u8 = @splat(0);
    const road: [n * n]u8 = @splat(1);
    const deck: [n * n]f32 = @splat(0);
    var hill: [(n + 1) * (n + 1)]f32 = undefined;
    for (&hill, 0..) |*h, i| {
        const x = @as(f32, @floatFromInt(i % (n + 1))) - 8;
        const z = @as(f32, @floatFromInt(i / (n + 1))) - 8;
        h.* = 10 + 0.24 * x - 0.40 * @abs(z);
    }
    var heights = park.storage.host.PackedFloat32Array.fromSlice(&hill);
    defer heights.deinit();
    try t.expect(m.setHeights(&heights, n, 2));
    try t.expect(m.setCells(n, &cells, &cells, &road, &cells, &cells, &cells, &cells, &cells, &cells, &deck));
    // tools/comparison/drive.gd samples [chassis height, pitch, roll]
    // every 200 ms, for a whole simulation step and for each substep.
    const poses = [2][10][3]f64{
        .{
            .{ 9.3599997, -0.1592048, 0.0963229 },
            .{ 9.6800003, -0.2150706, 0.1301232 },
            .{ 9.6999998, -0.1043560, 0.1213784 },
            .{ 9.6999998, 0.1695972, 0.0761022 },
            .{ 9.5199995, 0.2957443, 0.0756258 },
            .{ 9.3999996, 0.2812585, 0.0967106 },
            .{ 9.3599997, 0.2702706, 0.1136822 },
            .{ 9.3599997, 0.2111429, 0.1208321 },
            .{ 9.3599997, 0.1908731, 0.1199241 },
            .{ 9.3599997, 0.1962373, 0.1193020 },
        },
        .{
            .{ 9.3599997, -0.1592048, 0.0963229 },
            .{ 9.6800003, -0.2150706, 0.1301232 },
            .{ 9.6999998, -0.1265839, 0.1213784 },
            .{ 9.6999998, 0.1443581, 0.0744576 },
            .{ 9.5199995, 0.2928948, 0.0735284 },
            .{ 9.3999996, 0.2835023, 0.0947615 },
            .{ 9.3599997, 0.2705037, 0.1117718 },
            .{ 9.3599997, 0.2109436, 0.1205529 },
            .{ 9.3599997, 0.1908542, 0.1200944 },
            .{ 9.3599997, 0.1962550, 0.1193252 },
        },
    };
    for ([_]usize{ 15, 60 }, poses) |fps, series| {
        var e = Entity{ .x = 16, .role = .maintenance };
        var springs = Suspension{};
        var previous: f64 = 8;
        for (1..2 * fps + 1) |tick| {
            const hz: f64 = @floatFromInt(fps);
            const seconds = @as(f64, @floatFromInt(tick)) / hz;
            const brake = std.math.clamp(seconds - 0.6, 0.0, 0.8);
            const speed = 8 - 10 * brake;
            const turn = if (brake > 0) 0.65 / hz else 0;
            e.z = 16 + 8 * @min(seconds - 0.6, 0.8) - 5 * brake * brake;
            e.y = m.roadY(e.x, e.z);
            springs.settle(&e, 0, turn, speed, speed - previous, 0, @intCast(60 / fps));
            previous = speed;
            if (tick * 5 % fps != 0) continue;
            const elevation, const pitch, const roll = series[tick * 5 / fps - 1];
            errdefer std.debug.print("At {d} Hz after {d} steps\n", .{ fps, tick });
            try t.expectApproxEqAbs(elevation, e.y + springs.rise, 0.0001);
            try t.expectApproxEqAbs(pitch, springs.pitch.angle, 0.0001);
            try t.expectApproxEqAbs(roll, springs.roll.angle, 0.0001);
        }
    }
}
