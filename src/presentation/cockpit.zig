//! Seat-relative sight lines measured inside the vehicle meshes. The two
//! utility trucks need an interior as the outside glass is painted on.
const std = @import("std");
const geo = @import("rendering/mesh.zig");
const ride = @import("../game/player/owner_ride.zig");
const Role = @import("../game/simulation/entities.zig").Role;
const Vec = geo.Vec;
const point = @import("rendering/bounds.zig").point;
const Mat = @import("../core/assets/model_data.zig").Mat4;

pub const Tilt = struct {
    pitch: f32 = 0,
    roll: f32 = 0,

    pub fn of(pose: ride.Pose) Tilt {
        return .{ .pitch = @floatCast(pose.pitch), .roll = @floatCast(pose.roll) };
    }

    pub fn matrix(t: Tilt, base: Vec, yaw: f32) Mat {
        return @import("vehicle_wheels.zig").body(base, yaw, t.pitch, t.roll);
    }

    pub fn offset(t: Tilt, base: Vec, yaw: f32, seat: Vec) Vec {
        return point(t.matrix(base, yaw), seat);
    }
};

/// Keep the near plane clear even looking diagonally back across a bus.
pub fn chaseClearance(role: Role) f32 {
    if (role == .helicopter) return 6;
    const shell = @import("../game/vehicles/vehicle_motion.zig").fullBody(role);
    return @floatCast(@max(3.9, std.math.hypot(shell.front, shell.half) + 0.3));
}

pub fn eye(role: Role, passenger: bool) Vec {
    return switch (role) {
        .helicopter => .{ 0, 1.72, 1.35 },
        .maintenance => .{ 0.34, 1.975, 0.31 },
        .old_truck => .{ 0.34, 1.785, 0.09 },
        .ranger => .{ 0.4, 1.82, 0.05 },
        .security => .{ 0.30, 1.57, -0.15 },
        .medic => .{ 0.33, 1.50, -0.15 },
        else => {
            const seat = ride.driver(role, passenger).offset;
            return .{ @floatCast(seat[0]), @floatCast(seat[1] + 1.27), @floatCast(seat[2]) };
        },
    };
}

// Sill, lintel, rear edge, bottom of the front pillar. The end points
// follow the slope used by the inside-only mask in model.frag.
pub fn windows(role: Role) [4]f32 {
    return if (role == .maintenance) .{ 1.55, 2.20, -0.37, 1.05 } else .{ 1.465, 2.02, -0.51, 0.82 };
}

fn wheelPoint(hub: Vec, spoke: usize, steering: f32) Vec {
    // Forward is +Z, so the driver's left is +X. Positive steering
    // turns the top of the wheel left with the front tyres.
    const angle = @as(f32, @floatFromInt(spoke)) * (std.math.pi / 12.0) - steering * 3;
    return geo.add(hub, .{ @cos(angle) * 0.183, @sin(angle) * 0.145, @sin(angle) * 0.111 });
}

// The dashboard slopes back from the windshield. Angle the face up
// towards the seat and keep the entire bezel below the driver's sight line.
fn dialPoint(center: Vec, fraction: f32, radius: f32) Vec {
    const angle = (fraction - 0.5) * 4.2;
    const height = @cos(angle) * radius;
    return geo.add(center, .{ -@sin(angle) * radius, height * 0.96, height * 0.28 });
}

fn speedometer(mesh: *geo.Mesh, dash: Vec, role: Role, velocity: f32) !void {
    const face = geo.add(dash, .{ 0.34, 0.063, -0.168 });
    const normal: Vec = .{ 0, 0.28, -0.96 };
    const rim = geo.sub(face, geo.mul(normal, 0.004));
    try mesh.tube(geo.sub(face, geo.mul(normal, 0.12)), rim, 0.074, 0.091, 24, 0x393934);
    try mesh.tube(rim, face, 0.087, 0.084, 24, 0xc9b997);
    const dial = geo.add(face, geo.mul(normal, 0.002));
    try mesh.tube(face, dial, 0.079, 0.078, 24, 0x262c2b);
    const marks = geo.add(dial, geo.mul(normal, 0.003));
    for (0..11) |i| {
        const f = @as(f32, @floatFromInt(i)) * 0.1;
        const length: f32 = if (i % 5 == 0) 0.019 else 0.011;
        try mesh.tube(dialPoint(marks, f, 0.071 - length), dialPoint(marks, f, 0.071), 0.0025, 0.0025, 4, 0xe7d8b4);
    }
    const top: f32 = @floatCast(@import("../game/player/owner_motor.zig").Car.of(role).top);
    const pin = geo.add(dial, geo.mul(normal, 0.008));
    try mesh.tube(pin, dialPoint(pin, @min(@abs(velocity) / top, 1), 0.058), 0.005, 0.0015, 5, 0xe97c48);
    try mesh.tube(dial, geo.add(pin, geo.mul(normal, 0.005)), 0.012, 0.009, 10, 0xc9b997);
}

pub fn draw(mesh: *geo.Mesh, role: Role, chassis: Mat, steering: f32, velocity: f32) !void {
    if (role != .old_truck and role != .maintenance) return;
    const w = windows(role);
    const first = mesh.vertices.items.len;
    const dash = Vec{ 0, w[0], w[3] };
    const yaw = 0;
    const rubber = 0x27272a;
    const trim = if (role == .old_truck) @as(u32, 0x465849) else 0x435156;
    // Close the bottom of the opening behind the hood.
    try mesh.box(geo.local(dash, yaw, .{ 0, -0.091, -0.12 }), .{ 1.59, 0.196, 0.38 }, yaw, trim);
    try mesh.box(geo.local(dash, yaw, .{ 0, 0.005, -0.115 }), .{ 1.59, 0.024, 0.41 }, yaw, rubber);
    for ([_]f32{ -0.728, 0.728 }) |side| {
        const height = w[1] - w[0];
        try mesh.tube(geo.local(dash, yaw, .{ side, 0, 0 }), geo.local(dash, yaw, .{ side, height, -height * 0.38 }), 0.052, 0.045, 8, trim);
    }
    try speedometer(mesh, dash, role, velocity);
    const hub = geo.local(dash, yaw, .{ 0.34, -0.048, -0.34 });
    try mesh.tube(hub, geo.local(hub, yaw, .{ 0, -0.035, 0.09 }), 0.055, 0.044, 14, rubber);
    var last: Vec = undefined;
    for (0..25) |i| {
        const at = wheelPoint(hub, i, steering);
        if (i > 0) try mesh.tube(last, at, 0.016, 0.016, 7, rubber);
        if (i % 8 == 0 and i < 24) try mesh.tube(hub, at, 0.024, 0.013, 6, trim);
        last = at;
    }
    var rotation = chassis;
    @memset(rotation[12..15], 0);
    for (mesh.vertices.items[first..]) |*v| {
        v.pos = point(chassis, v.pos);
        v.normal = point(rotation, v.normal);
    }
}

test "both truck eyes sit inside the windscreen opening" {
    for ([_]Role{ .maintenance, .old_truck }) |role| {
        const w = windows(role);
        const head = eye(role, false);
        try std.testing.expect(head[1] > w[0] + 0.30 and head[1] < w[1] - 0.18);
        try std.testing.expect(head[2] > w[2] and head[2] < w[3] - 0.5);
        try std.testing.expect(@abs(head[0]) < 0.68);
    }
}

test "cockpit steering follows the front tyres and chase stays outside the cabin" {
    const t = std.testing;
    const hub: Vec = @splat(0);
    try t.expect(wheelPoint(hub, 6, 0.2)[0] > 0.08);
    try t.expect(wheelPoint(hub, 6, -0.2)[0] < -0.08);
    try t.expectApproxEqAbs(@as(f32, 0), wheelPoint(hub, 6, 0)[0], 1e-6);
    for ([_]Role{ .ranger, .maintenance, .tour, .old_truck, .security, .medic, .bus, .helicopter }) |role| {
        const min: f32 = switch (role) {
            .bus => 4.7,
            .helicopter => 6,
            else => 3.9,
        };
        try t.expect(chaseClearance(role) >= min);
    }
}

test "cockpit truck dials sweep left to right below the windshield" {
    const t = std.testing;
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    for ([_]Role{ .old_truck, .maintenance }) |role| {
        const w = windows(role);
        mesh.clear();
        try speedometer(&mesh, .{ 0, w[0], w[3] }, role, -5);
        try t.expect(mesh.vertices.items.len > 0);
        const head = eye(role, false);
        for (mesh.vertices.items) |v| {
            try t.expect(v.pos[1] < head[1] - 0.15);
            try t.expect(v.pos[2] > head[2] + 0.4);
        }
    }
    try t.expect(dialPoint(@splat(0), 0, 1)[0] > 0.8);
    try t.expect(dialPoint(@splat(0), 1, 1)[0] < -0.8);
}
