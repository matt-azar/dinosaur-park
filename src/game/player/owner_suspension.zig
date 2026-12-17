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
            .rise = std.math.clamp((fl + fr + bl + br) * 0.25 - e.y, -0.15, 0.2),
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
        for (0..steps) |_| {
            self.pitch.approach(pitch, 0.42);
            self.roll.approach(roll, 0.28);
            self.rise += (contact.rise - self.rise) * 0.25;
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
