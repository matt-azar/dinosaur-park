//! The same 90 m square storm cell follows the focal point at street
//! height and from the management camera. Wrap in world coordinates so
//! panning through a shower doesn't carry the drops along with the eye.
const std = @import("std");
const geo = @import("rendering/mesh.zig");
const Camera = @import("rendering/types.zig").Camera;
const Vec = geo.Vec;

const Drop = struct {
    x: f32,
    z: f32,
    phase: f32,
    speed: f32,
    direction: Vec,
};

const drops = blk: {
    @setEvalBranchQuota(500000);
    var field: [900]Drop = undefined;
    var rng = @import("park").rng.at(0, 0, 0, 0x7261696e);
    for (&field) |*drop| {
        drop.* = .{
            .x = @floatCast(rng.float() * 90),
            .z = @floatCast(rng.float() * 90),
            .phase = @floatCast(rng.float()),
            .speed = @floatCast(rng.range(40, 48)),
            .direction = geo.unit(.{ @floatCast(rng.range(0.045, 0.115)), -1, @floatCast(rng.range(-0.035, 0.035)) }),
        };
    }
    break :blk field;
};

pub fn draw(mesh: *geo.Mesh, camera: Camera) !void {
    try around(mesh, camera, camera.eye);
}

pub fn around(mesh: *geo.Mesh, camera: Camera, target: Vec) !void {
    if (camera.weather[1] <= 0.25) return;
    const m = camera.mvp;
    const forward = Vec{ m[3], m[7], m[11] };
    const right = Vec{ m[0], m[4], m[8] };
    const up = Vec{ m[1], m[5], m[9] };
    // 5120 whole lifetimes in the renderer's 4096 second clock.
    const clock = @mod(camera.details[0] * 1.25, 1);
    for (&drops) |*drop| {
        const age = @mod(clock + drop.phase, 1);
        const travel = geo.mul(drop.direction, drop.speed * 0.8 * age);
        const x = @mod(drop.x + travel[0] - target[0] + 45, 90) - 45;
        const z = @mod(drop.z + travel[2] - target[2] + 45, 90) - 45;
        const head = geo.add(target, .{ x, 28 + travel[1], z });
        const ray = geo.sub(head, camera.eye);
        const depth = geo.dot(ray, forward);
        if (depth <= 0.75 or @abs(geo.dot(ray, right)) > depth + 2 or @abs(geo.dot(ray, up)) > depth + 2) continue;
        const cross = geo.cross(drop.direction, ray);
        if (geo.dot(cross, cross) < 0.0001) continue;
        // One metre streaks. Allow a subpixel edge to survive downsampling
        // while keeping nearby streaks from filling the player's view.
        const radius = std.math.clamp(0.0035 * depth, 0.007, 0.025);
        const width = geo.mul(geo.unit(cross), radius);
        const tail = geo.sub(head, drop.direction);
        const edge = @min(1, (45 - @max(@abs(x), @abs(z))) / 6, (depth - 0.75) / 2, age * 18, (1 - age) * 16);
        const opacity = 0.55 * edge;
        const vertices = try mesh.vertices.addManyAsArray(mesh.allocator, 3);
        for (vertices, [3]Vec{ geo.add(head, width), geo.sub(head, width), tail }, [_]f32{ opacity, opacity, 0 }) |*v, p, a| {
            v.* = .{ .pos = p, .normal = @splat(0), .color = .{ a, 0, 0, -8 } };
        }
    }
}

test "rain crosses the original threshold and reaches a street from the overview camera" {
    const t = std.testing;
    for (drops) |d| {
        try t.expect(d.speed >= 40 and d.speed <= 48);
        try t.expectApproxEqAbs(@as(f32, 1), geo.dot(d.direction, d.direction), 0.00001);
    }
    const view = @import("rendering/camera.zig").Orbit{ .target = .{ 96, 2, 96 }, .extent = 256, .distance = 180 };
    var camera = view.camera(1.6);
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    camera.weather[1] = 0.25;
    try around(&mesh, camera, view.target);
    try t.expectEqual(0, mesh.vertices.items.len);
    camera.weather[1] = 0.251;
    try around(&mesh, camera, view.target);
    try t.expect(mesh.vertices.items.len > drops.len);
    try t.expect(mesh.vertices.items.len <= 3 * drops.len);
    for (mesh.vertices.items) |v| try t.expect(v.pos[1] <= 31.1);
}
