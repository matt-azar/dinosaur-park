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

pub fn draw(mesh: *geo.Mesh, role: Role, chassis: Mat, steering: f32) !void {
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
    const hub = geo.local(dash, yaw, .{ 0.34, -0.048, -0.34 });
    try mesh.tube(hub, geo.local(hub, yaw, .{ 0, -0.035, 0.09 }), 0.055, 0.044, 14, rubber);
    var last: Vec = undefined;
    for (0..25) |i| {
        const angle = @as(f32, @floatFromInt(i)) * (std.math.pi / 12.0) + steering * 3;
        const at = geo.local(hub, yaw, .{ @cos(angle) * 0.183, @sin(angle) * 0.145, @sin(angle) * 0.111 });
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
