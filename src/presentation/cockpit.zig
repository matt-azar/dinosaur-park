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
        .helicopter => if (passenger)
            .{ -0.31, 1.72, 1.10 }
        else
            @as(@Vector(3, f32), @floatCast(@import("../game/player/owner_motor.zig").pilot_eye)),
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

// Raised 12 mm so more of the lower marks clear the padded top (tools/blender/props cab_dash).
const speedometer_face: Vec = .{ 0.34, 0.075, -0.168 };
const dial_normal: Vec = .{ 0, 0.28, -0.96 };
const dial_right: Vec = .{ -1, 0, 0 };
const dial_up: Vec = .{ 0, 0.96, 0.28 };

fn speedReading(role: Role, velocity: f32) f32 {
    const top: f32 = @floatCast(@import("../game/player/owner_motor.zig").Car.of(role).top);
    return @abs(velocity) / top;
}

fn speedometer(mesh: *geo.Mesh, dash: Vec, role: Role, velocity: f32) !void {
    try gauge(mesh, geo.add(dash, speedometer_face), speedReading(role, velocity));
}

fn gauge(mesh: *geo.Mesh, face: Vec, reading: f32) !void {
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
    const pin = geo.add(dial, geo.mul(normal, 0.008));
    try mesh.tube(pin, dialPoint(pin, std.math.clamp(reading, 0, 1), 0.058), 0.005, 0.0015, 5, 0xe97c48);
    try mesh.tube(dial, geo.add(pin, geo.mul(normal, 0.005)), 0.012, 0.009, 10, 0xc9b997);
}

/// `cutaway`: the cab's windows are cut open for the driver's eye (the
/// owner at the wheel), so the pillars and headliner stand in for the cut
/// shell. Seen from outside through the glass, only the dash and wheel.
pub fn draw(mesh: *geo.Mesh, role: Role, chassis: Mat, steering: f32, velocity: f32, cutaway: bool) !void {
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
    if (cutaway) try frame(mesh, w, dash, trim, rubber);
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
    place(mesh, first, chassis);
}

/// Where the Blender cab sits in a vehicle: the dash model's origin in
/// vehicle space and its width against the trucks' (the wheel and the
/// speedometer move with it). The utility trucks' dash meets their window
/// sills. The carts, the ranger jeep and the tour truck had a static wheel
/// and dash in their shells, cut out by tools/environment/cab_cut.py
/// (Matt, 2026-12-21), and take the same dash fitted to their cowls.
pub const Cab = struct { dash: Vec, width: f32 = 1 };

pub fn cab(role: Role) ?Cab {
    return switch (role) {
        .old_truck, .maintenance => {
            const w = windows(role);
            return .{ .dash = .{ 0, w[0], w[3] } };
        },
        .security => .{ .dash = .{ 0, 1.02, 0.72 }, .width = 0.82 },
        .medic => .{ .dash = .{ 0, 0.98, 0.72 }, .width = 0.82 },
        .ranger => .{ .dash = .{ 0, 1.30, 0.62 }, .width = 1.1 },
        .tour => .{ .dash = .{ 0, 1.48, 1.1 }, .width = 1.3 },
        else => null,
    };
}

/// A transform in the chassis frame: origin and axes in vehicle space.
fn frameAt(chassis: Mat, origin: Vec, x: Vec, y: Vec, z: Vec) Mat {
    const zero = point(chassis, .{ 0, 0, 0 });
    const o = point(chassis, origin);
    var m: Mat = undefined;
    for ([_]Vec{ x, y, z }, 0..) |axis, k| {
        const v = geo.sub(point(chassis, axis), zero);
        m[k * 4 ..][0..4].* = .{ v[0], v[1], v[2], 0 };
    }
    m[12..16].* = .{ o[0], o[1], o[2], 1 };
    return m;
}

/// A gauge needle model (along +Y, +Z out of the face) at a dial's pin.
fn needle(lib: anytype, chassis: Mat, face: Vec, fraction: f32) !void {
    const angle = (std.math.clamp(fraction, 0, 1) - 0.5) * 4.2;
    const c = @cos(angle);
    const s = @sin(angle);
    const y = geo.add(geo.mul(dial_up, c), geo.mul(dial_right, s));
    const x = geo.sub(geo.mul(dial_right, c), geo.mul(dial_up, s));
    _ = try lib.furnishing("camp/gauge_needle", frameAt(chassis, geo.add(face, geo.mul(dial_normal, 0.004)), x, y, dial_normal));
}

/// The Blender cab (tools/blender/props cab_dash, cab_wheel, gauge_needle,
/// cab_frame_*)
/// with the wheel and the needle moving on their own. Without the models,
/// the code cab of `draw`. `lib` is the model Library (anytype keeps it out
/// of the unit tests, see docs/handoffs/standins-audit.md).
pub fn drawModeled(mesh: *geo.Mesh, lib: anytype, role: Role, chassis: Mat, steering: f32, velocity: f32, cutaway: bool) !void {
    const c = cab(role) orelse return;
    const dash = c.dash;
    const at = frameAt(chassis, dash, .{ c.width, 0, 0 }, .{ 0, 1, 0 }, .{ 0, 0, 1 });
    if (!try lib.furnishing("camp/cab_dash", at))
        return draw(mesh, role, chassis, steering, velocity, cutaway);
    // The wheel's plane leans back toward the driver (wheelPoint); it turns
    // three times the front tires' angle.
    const turn = -steering * 3;
    const across: Vec = .{ 1, 0, 0 };
    const lean: Vec = .{ 0, 0.794, 0.608 };
    const x = geo.add(geo.mul(across, @cos(turn)), geo.mul(lean, @sin(turn)));
    const y = geo.sub(geo.mul(lean, @cos(turn)), geo.mul(across, @sin(turn)));
    _ = try lib.furnishing("camp/cab_wheel", frameAt(chassis, geo.add(dash, .{ 0.34 * c.width, -0.048, -0.34 }), x, y, .{ 0, -0.608, 0.794 }));
    try needle(lib, chassis, geo.add(dash, .{ speedometer_face[0] * c.width, speedometer_face[1], speedometer_face[2] }), speedReading(role, velocity));
    if (role != .old_truck and role != .maintenance) return;
    const w = windows(role);
    // The pillars and headliner of each truck's window figures
    // (tools/blender/props/shapes_gear.py cab_frame_*), or the code frame.
    const shell = if (role == .old_truck) "camp/cab_frame_old_truck" else "camp/cab_frame_maintenance";
    if (cutaway and !try lib.furnishing(shell, at)) {
        const first = mesh.vertices.items.len;
        try frame(mesh, w, dash, if (role == .old_truck) @as(u32, 0x465849) else 0x435156, 0x27272a);
        place(mesh, first, chassis);
    }
}

fn frame(mesh: *geo.Mesh, w: [4]f32, dash: Vec, trim: u32, rubber: u32) !void {
    const yaw = 0;
    for ([_]f32{ -0.728, 0.728 }) |side| {
        const height = w[1] - w[0];
        try mesh.tube(geo.local(dash, yaw, .{ side, 0, 0 }), geo.local(dash, yaw, .{ side, height, -height * 0.38 }), 0.052, 0.045, 8, trim);
    }
    // A continuous headliner hides the exterior roof's one-sided surfaces
    // when the driver glances across the top of the passenger window.
    const front = w[3] - 0.38 * (w[1] - w[0]);
    const span = front - w[2] + 0.09;
    const middle = front + 0.04 - span / 2;
    try mesh.box(.{ 0, w[1] + 0.014, middle }, .{ 1.73, 0.04, span }, 0, trim);
    try mesh.box(.{ 0, w[1] - 0.018, front }, .{ 1.58, 0.037, 0.072 }, 0, rubber);
    for ([_]f32{ -1, 1 }) |sign| {
        try mesh.box(.{ sign * 0.764, w[1] - 0.014, middle }, .{ 0.060, 0.056, span }, 0, rubber);
        try mesh.box(.{ sign * 0.789, w[0] + 0.01, middle }, .{ 0.061, 0.055, span }, 0, trim);
    }
}

fn place(mesh: *geo.Mesh, first: usize, chassis: Mat) void {
    var rotation = chassis;
    @memset(rotation[12..15], 0);
    for (mesh.vertices.items[first..]) |*v| {
        v.pos = point(chassis, v.pos);
        v.normal = point(rotation, v.normal);
    }
}

// The exterior canopy is solid. Build the inner shell around the original
// pilot eye, leaving the center and lower corners clear for sling work.
fn instrumentPoint(position: Vec, x: f32, y: f32) Vec {
    return geo.add(position, .{ x, 0.96 * y, 0.28 * y });
}

fn attitude(mesh: *geo.Mesh, face: Vec, tilt: Tilt, bezel: bool) !void {
    const normal: Vec = .{ 0, 0.28, -0.96 };
    const rim = geo.sub(face, geo.mul(normal, 0.007));
    if (bezel) {
        try mesh.tube(geo.sub(face, geo.mul(normal, 0.10)), rim, 0.082, 0.103, 24, 0x24302e);
        try mesh.tube(rim, face, 0.102, 0.096, 24, 0xb5b49c);
    }
    const center = geo.add(face, geo.mul(normal, 0.002));
    const bank = std.math.clamp(tilt.roll, -0.6, 0.6);
    const shift = std.math.clamp(tilt.pitch * 0.18, -0.055, 0.055);
    const sn = @sin(bank);
    const cs = @cos(bank);
    const radius = 0.087;
    // Rotate the sky and earth opposite the cabin. Clip each chord to the
    // circular face so a bank or climb never paints over the bezel.
    var last: [2]Vec = undefined;
    for (0..17) |k| {
        const h = @as(f32, @floatFromInt(k)) / 8 - 1;
        const y = shift + h * (radius - std.math.sign(h) * shift);
        const width = @sqrt(@max(0, radius * radius - y * y));
        const edge = [2]Vec{
            instrumentPoint(center, sn * y - cs * width, cs * y + sn * width),
            instrumentPoint(center, sn * y + cs * width, cs * y - sn * width),
        };
        const tone: u32 = if (k <= 8) 0x966841 else 0x5a98a5;
        if (k > 1) try mesh.tri(last[0], edge[0], last[1], tone);
        if (k > 0 and k < 16) try mesh.tri(last[1], edge[0], edge[1], tone);
        last = edge;
    }
    const marker = geo.add(center, geo.mul(normal, 0.006));
    for ([_]f32{ -1, 1 }) |side| {
        try mesh.tube(instrumentPoint(marker, side * 0.067, 0), instrumentPoint(marker, side * 0.018, 0), 0.003, 0.003, 5, 0xffd079);
        try mesh.tube(instrumentPoint(marker, side * 0.018, 0), instrumentPoint(marker, 0, -0.009), 0.003, 0.003, 5, 0xffd079);
    }
}

const flight_dial: Vec = .{ 0, 1.398, 2.175 };

pub fn flight(mesh: *geo.Mesh, base: Vec, yaw: f32, tilt: Tilt, speed: f32, height: f32) !void {
    const first = mesh.vertices.items.len;
    const trim = 0x344842;
    const seal = 0x232a29;
    const brass = 0xbe9b5a;
    // Continuous brow, side sills and rear bulkhead. Short stays around
    // each side pane put the upright outside the middle of the windscreen.
    try mesh.box(.{ 0, 2.203, 1.06 }, .{ 1.78, 0.10, 1.72 }, 0, trim);
    try mesh.box(.{ 0, 2.148, 1.895 }, .{ 1.60, 0.034, 0.105 }, 0, seal);
    try mesh.box(.{ 0, 1.39, 0.238 }, .{ 1.78, 1.57, 0.08 }, 0, trim);
    try mesh.box(.{ 0, 0.62, 1.23 }, .{ 1.74, 0.16, 2.04 }, 0, seal);
    for ([_]f32{ -1, 1 }) |sign| {
        const post: Vec = .{ sign * 0.70, 1.035, 2.197 };
        const brow: Vec = .{ sign * 0.73, 2.16, 1.91 };
        const rear: Vec = .{ sign * 0.85, 1.045, 0.43 };
        const ridge: Vec = .{ sign * 0.863, 2.16, 0.43 };
        try mesh.tube(post, brow, 0.048, 0.037, 9, trim);
        try mesh.tube(geo.add(post, .{ 0, 0, -0.027 }), geo.add(brow, .{ 0, 0, -0.027 }), 0.032, 0.028, 7, seal);
        try mesh.tube(brow, ridge, 0.044, 0.058, 8, trim);
        try mesh.tube(rear, ridge, 0.061, 0.062, 8, seal);
        try mesh.tube(rear, post, 0.052, 0.049, 8, trim);
        try mesh.box(.{ sign * 0.841, 0.838, 1.22 }, .{ 0.10, 0.47, 1.91 }, 0, trim);
        try mesh.box(.{ sign * 0.781, 0.955, 1.23 }, .{ 0.03, 0.028, 0.25 }, 0, brass);
        try mesh.box(.{ sign * 0.52, 0.816, 1.01 }, .{ 0.42, 0.31, 0.73 }, 0, seal);
        try mesh.box(.{ sign * 0.52, 1.276, 0.683 }, .{ 0.42, 0.82, 0.134 }, 0, seal);
    }
    // The centre dial sits in the lower third of the default 70° view.
    // Leave the foot of the screen for the driving readout.
    try mesh.box(.{ 0, 1.198, 2.339 }, .{ 0.87, 0.625, 0.214 }, 0, trim);
    try mesh.box(.{ 0, 1.514, 2.318 }, .{ 0.91, 0.030, 0.238 }, 0, seal);
    try mesh.box(.{ 0, 1.258, 2.227 }, .{ 0.84, 0.417, 0.02 }, 0, 0x303737);
    try mesh.box(.{ 0, 1.251, 2.213 }, .{ 0.81, 0.009, 0.015 }, 0, brass);
    try gauge(mesh, geo.add(flight_dial, .{ 0.225, 0, 0 }), speed / 32);
    try attitude(mesh, flight_dial, tilt, true);
    try gauge(mesh, geo.add(flight_dial, .{ -0.225, 0, 0 }), height / 140);
    for (0..6) |i| {
        const x = @as(f32, @floatFromInt(i)) * 0.124 - 0.31;
        try mesh.tube(.{ x, 1.189, 2.218 }, .{ x, 1.189, 2.194 }, 0.028, 0.023, 8, seal);
        const tip: Vec = .{ x, 1.209, 2.163 };
        try mesh.tube(.{ x, 1.189, 2.193 }, tip, 0.006, 0.005, 6, 0xc3b9a9);
        try mesh.tube(tip, geo.add(tip, .{ 0, 0.006, -0.01 }), 0.011, 0.01, 6, if (i == 0) 0xba4c2b else 0xb8bda3);
    }
    place(mesh, first, tilt.matrix(base, yaw));
}

/// The Blender cockpit (tools/blender/props heli_cockpit) with the two
/// needles as their own models and the attitude face drawn over it. Without
/// the models, the code cockpit of `flight`.
pub fn flightModeled(mesh: *geo.Mesh, lib: anytype, base: Vec, yaw: f32, tilt: Tilt, speed: f32, height: f32) !void {
    const chassis = tilt.matrix(base, yaw);
    if (!try lib.furnishing("camp/heli_cockpit", chassis)) return flight(mesh, base, yaw, tilt, speed, height);
    try needle(lib, chassis, geo.add(flight_dial, .{ 0.225, 0, 0 }), speed / 32);
    try needle(lib, chassis, geo.add(flight_dial, .{ -0.225, 0, 0 }), height / 140);
    const first = mesh.vertices.items.len;
    try attitude(mesh, flight_dial, tilt, false);
    place(mesh, first, chassis);
}

test "the needle model frame matches the code needle" {
    const t = std.testing;
    for ([_]f32{ 0, 0.3, 0.5, 1 }) |f| {
        const angle = (f - 0.5) * 4.2;
        const y = geo.add(geo.mul(dial_up, @cos(angle)), geo.mul(dial_right, @sin(angle)));
        const tip = dialPoint(@splat(0), f, 1);
        for (0..3) |i| try t.expectApproxEqAbs(tip[i], y[i], 1e-5);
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

fn hitsCab(mesh: *const geo.Mesh, origin: Vec, direction: Vec) bool {
    const vertices = mesh.vertices.items;
    var i: usize = 0;
    while (i < vertices.len) : (i += 3) {
        const a = vertices[i].pos;
        const u = geo.sub(vertices[i + 1].pos, a);
        const v = geo.sub(vertices[i + 2].pos, a);
        const cross = geo.cross(direction, v);
        const det = geo.dot(u, cross);
        if (@abs(det) < 1e-7) continue;
        const offset = geo.sub(origin, a);
        const x = geo.dot(offset, cross) / det;
        if (x < 0 or x > 1) continue;
        const other = geo.cross(offset, u);
        const y = geo.dot(direction, other) / det;
        if (y >= 0 and x + y <= 1 and geo.dot(other, v) / det > 0.01) return true;
    }
    return false;
}

test "cockpit pilot sees through the canopy and the instruments move with the aircraft" {
    const t = std.testing;
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    const start = eye(.helicopter, false);
    try flight(&mesh, @splat(0), 0, .{}, 0, 0);
    try t.expect(mesh.vertices.items.len < 12_000);
    for ([_]f32{ 0, 0.72, -0.72, 1.46, -1.46 }) |bearing|
        try t.expect(!hitsCab(&mesh, start, .{ @sin(bearing), -0.10, @cos(bearing) }));
    const to_face = geo.sub(flight_dial, start);
    const half_height = to_face[2] * @tan(@as(f32, 35 * std.math.pi / 180.0));
    try t.expect((0.1 - to_face[1]) / half_height < 0.74);
    for ([_]f32{ -0.225, 0, 0.225 }) |x|
        try t.expect(hitsCab(&mesh, start, geo.add(to_face, .{ x, 0, 0 })));
    try t.expect(hitsCab(&mesh, start, .{ 0, -0.72, 1 }));
    try t.expect(hitsCab(&mesh, start, .{ 0, 1, 0 }));
    for (mesh.vertices.items) |v| {
        const dir = geo.sub(start, v.pos);
        try t.expect(geo.dot(dir, dir) > 0.09);
        try t.expectApproxEqAbs(@as(f32, 1), geo.dot(v.normal, v.normal), 1e-4);
    }
    const idle = try t.allocator.dupe(@TypeOf(mesh.vertices.items[0]), mesh.vertices.items);
    defer t.allocator.free(idle);
    mesh.clear();
    try flight(&mesh, @splat(0), 0, .{}, 32, 140);
    var changed: usize = 0;
    for (mesh.vertices.items, idle) |v, w| changed += @intFromBool(!std.meta.eql(v.pos, w.pos));
    try t.expect(changed > 10);
    mesh.clear();
    try flight(&mesh, .{ 100, 120, 100 }, 0.8, .{ .pitch = 0.22, .roll = -0.25 }, 25, 110);
    for (mesh.vertices.items) |v| try t.expectApproxEqAbs(@as(f32, 1), geo.dot(v.normal, v.normal), 1e-4);
}

test "cockpit truck headliners span the cab without covering the road" {
    var mesh = geo.Mesh.init(std.testing.allocator);
    defer mesh.deinit();
    for ([_]Role{ .maintenance, .old_truck }) |role| {
        mesh.clear();
        try draw(&mesh, role, (Tilt{}).matrix(@splat(0), 0), 0, 0, true);
        const driver = eye(role, false);
        try std.testing.expect(!hitsCab(&mesh, driver, .{ 0, -0.1, 1 }));
        for ([_]f32{ -0.6, 0, 0.6 }) |x| {
            const origin: Vec = .{ x, driver[1], driver[2] };
            try std.testing.expect(hitsCab(&mesh, origin, .{ 0, 1, 0 }));
        }
    }
}

test "cockpit seen through a truck's glass leaves out the stand-in pillars and headliner" {
    var mesh = geo.Mesh.init(std.testing.allocator);
    defer mesh.deinit();
    for ([_]Role{ .maintenance, .old_truck }) |role| {
        mesh.clear();
        try draw(&mesh, role, (Tilt{}).matrix(@splat(0), 0), 0, 0, false);
        const outside = mesh.vertices.items.len;
        const driver = eye(role, false);
        try std.testing.expect(!hitsCab(&mesh, driver, .{ 0, 1, 0 }));
        mesh.clear();
        try draw(&mesh, role, (Tilt{}).matrix(@splat(0), 0), 0, 0, true);
        try std.testing.expect(outside > 0 and outside < mesh.vertices.items.len);
    }
}
