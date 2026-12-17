//! A small, repeating volume of world-space rain. Wrapping is outside the
//! visible sphere, so panning the camera never drags the drops with it.
const geo = @import("rendering/mesh.zig");
const Camera = @import("rendering/types.zig").Camera;
const Vec = geo.Vec;

pub fn draw(mesh: *geo.Mesh, camera: Camera) !void {
    const rain = camera.weather[1];
    if (rain <= 0) return;

    const m = camera.mvp;
    const right = Vec{ m[0], m[4], m[8] };
    const up = Vec{ m[1], m[5], m[9] };
    const forward = Vec{ m[3], m[7], m[11] };
    // Each component travels a whole number of boxes per 4096s clock.
    const velocity = Vec{ 3, -16, 1 };
    const travel = geo.mul(velocity, @mod(camera.details[0], 32));
    var offset = geo.sub(travel, camera.eye);
    for (&offset) |*v| v.* = @mod(v.* + 16, 32);

    var rng = @import("park").rng.at(0, 0, 0, 0x7261696e);
    const drops: usize = @intFromFloat(4096 * rain);
    for (0..drops) |_| {
        var ray: Vec = undefined;
        for (&ray, offset) |*v, shift| {
            const pos: f32 = @floatCast(rng.float() * 32);
            v.* = pos + shift - 16;
            if (v.* >= 16) v.* -= 32;
        }
        const z = geo.dot(ray, forward);
        if (z < 2 or @abs(geo.dot(ray, right)) > z + 1 or @abs(geo.dot(ray, up)) > z + 1) continue;
        const d2 = geo.dot(ray, ray);
        if (d2 >= 256) continue;

        const head = geo.add(camera.eye, ray);
        const tail = geo.sub(head, geo.mul(velocity, 0.018));
        const width = geo.mul(geo.unit(geo.cross(velocity, ray)), 0.0011 * z);
        const opacity = (0.32 + 0.20 * rain) * @min(1, (256 - d2) / 100, (z - 2) / 2);
        const vertices = try mesh.vertices.addManyAsArray(mesh.allocator, 3);
        for (vertices, [3]Vec{ geo.add(head, width), geo.sub(head, width), tail }, [_]f32{ opacity, opacity, 0 }) |*v, p, a| {
            v.* = .{ .pos = p, .normal = @splat(0), .color = .{ a, 0, 0, -8 } };
        }
    }
}
