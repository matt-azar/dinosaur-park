//! Orthographic view for model shadows. Snap the center to the texture grid
//! so small camera movements keep the sun fixed on the ground.
const std = @import("std");
const geo = @import("rendering/mesh.zig");
const data = @import("../core/assets/model_data.zig");
const Vec = data.Vec;
const bounds = @import("rendering/bounds.zig");
const Spheres = bounds.Spheres;
const Lane = bounds.Lane;
const each = bounds.each;
/// Medium's map. 1536² is 44% fewer texels than 2048² for 0.0 to 0.3% of
/// pixels changed (Matt, 2026-12-19, performance audit choice 1).
const resolution = 1536;

/// A one-texel depth texture keeps the sampler binding valid when the
/// fragment shader bypasses shadows. It needs only an initial clear.
pub fn mapSize(level: f32) u32 {
    return if (level < 1) 1 else if (level < 2) resolution else if (level < 3) 3072 else 4096;
}
const sun = geo.unit(.{ -0.46, 0.82, 0.34 });
const right = geo.unit(geo.cross(.{ 0, 1, 0 }, sun));

fn ramp(a: f32, b: f32, value: f32) f32 {
    const t = std.math.clamp((value - a) / (b - a), 0, 1);
    return t * t * (3 - 2 * t);
}

/// Match the daylight arc of the park clock. Both ends are fully in
/// twilight so resetting the solar azimuth cannot flip a visible shadow.
pub fn illuminate(camera: *@import("rendering/types.zig").Camera, phase: f32) void {
    const edge = @min(phase, 1 - phase);
    const daylight = ramp(0.005, 0.022, edge);
    const warm = 1 - ramp(0, 0.22, edge);
    const arc = ramp(@sin(0.022 * std.math.pi), 1, @sin(phase * std.math.pi));
    const altitude = std.math.degreesToRadians(7 + daylight * (11 + 37 * arc));
    const yaw = std.math.degreesToRadians(-35 + phase * 180);
    // sun_rotation maps local +Z onto the direction to the light. For
    // positive yaw the light comes from +X and shadows fall toward -X.
    camera.sunlight = .{ @sin(yaw) * @cos(altitude), @sin(altitude), @cos(yaw) * @cos(altitude), daylight };
    camera.details[3] = warm;
    const sunset = Vec{ 0.98, 0.74, 0.50 };
    const twilight = Vec{ 0.46, 0.50, 0.62 };
    for (&camera.sky, sunset, twilight) |*v, gold, blue| {
        v.* = std.math.lerp(blue, std.math.lerp(v.*, gold, warm), daylight);
    }
}

/// Reserves continue for eight hours between dusk and dawn. Fade the
/// colors through blue twilight while keeping the daylight shadows off.
pub fn night(camera: *@import("rendering/types.zig").Camera, phase: f32) void {
    illuminate(camera, if (phase < 0.5) 1 else 0);
    const deep = ramp(0, 0.21, @min(phase, 1 - phase));
    const midnight = Vec{ 0.067, 0.118, 0.224 };
    for (&camera.sky, midnight) |*v, blue| v.* = std.math.lerp(v.*, blue, deep);
    camera.details[3] = 1 - deep;
}

/// Apply after illuminate. Keep twilight brightness tied to time of day
/// even when a storm blocks the direct sun at noon.
pub fn weather(camera: *@import("rendering/types.zig").Camera, state: @import("../world/weather.zig").State) void {
    const daylight = camera.sunlight[3];
    const blocked = daylight * (0.25 * state.cloud + 0.42 * state.rain);
    camera.weather = .{ state.cloud, state.rain, state.dryness, blocked };
    camera.sunlight[3] -= blocked;
    camera.details[3] *= 1 - state.cloud * 0.85;
    // Rain veils the far hills. Keep the orbit target inside the clear zone.
    camera.fog_end = std.math.lerp(camera.fog_end, camera.fog_start, 0.12 * state.cloud + 0.55 * state.rain);
    const overcast = Vec{ 0.77, 0.80, 0.84 };
    for (&camera.sky, overcast) |*v, gray| {
        v.* = std.math.lerp(v.*, gray * (0.57 + 0.43 * daylight - 0.22 * state.rain), state.cloud);
    }
}

/// What a caster's shadow can cross on its way to the ground, as a sphere
/// for each of eight casters. A crown just behind the camera can still
/// shade the path ahead. The sun's angle bounds the reach.
pub fn shade8(direction: Vec, s: Spheres) Spheres {
    const r: Lane = s.r;
    const half = @min(each(48), (r + each(2)) / each(@max(0.12, direction[1])));
    return .{
        .x = @as(Lane, s.x) - each(direction[0]) * half,
        .y = @as(Lane, s.y) - each(direction[1]) * half,
        .z = @as(Lane, s.z) - each(direction[2]) * half,
        .r = r + half,
    };
}

pub const Light = extern struct {
    projection: data.Mat4,
    eye: Vec,
    bias: f32,
    // CPU-only clipping information follows the fragment uniform.
    inv_radius: f32,
    inv_span: f32,

    /// The first two matrix rows have unit length divided by radius.
    /// The third maps the full depth span into 0..1. Test the caster
    /// sphere against each axis before spending vertex work on it.
    pub fn covers(self: *const Light, sphere: @import("rendering/bounds.zig").Sphere) bool {
        if (self.bias == 0) return false;
        const p = @import("rendering/bounds.zig").point(self.projection, sphere.center);
        const z = sphere.radius * self.inv_span;
        const xy = sphere.radius * self.inv_radius;
        return @max(@abs(p[0]), @abs(p[1])) <= 1 + xy and p[2] >= -z and p[2] <= 1 + z;
    }

    /// `covers` for eight spheres, bit `k` for sphere `k`, by the same
    /// operations in the same order.
    pub fn covers8(self: *const Light, s: Spheres) u8 {
        if (self.bias == 0) return 0;
        const m = self.projection;
        const r: Lane = s.r;
        var p: [3]Lane = undefined;
        for (&p, 0..) |*v, i| v.* = each(m[i]) * @as(Lane, s.x) + each(m[i + 4]) * @as(Lane, s.y) + each(m[i + 8]) * @as(Lane, s.z) + each(m[i + 12]);
        const z = r * each(self.inv_span);
        const xy = r * each(self.inv_radius);
        const across: u8 = @bitCast(@max(@abs(p[0]), @abs(p[1])) <= each(1) + xy);
        const near: u8 = @bitCast(p[2] >= -z);
        const far: u8 = @bitCast(p[2] <= each(1) + z);
        return across & near & far;
    }

    pub fn init(eye: Vec, focus: Vec, distance: f32) Light {
        return directed(eye, focus, distance, sun, 1);
    }

    pub fn directed(eye: Vec, focus: Vec, distance: f32, direction: Vec, level: f32) Light {
        const scale: f32 = if (level < 2) 1 else if (level < 3) 1.12 else 1.28;
        const east = geo.unit(geo.cross(.{ 0, 1, 0 }, direction));
        const radius = @max(12, 1.15 * distance * scale + 6);
        const span = 2 * radius + 96;
        const up = geo.cross(direction, east);
        const texel = 2 * radius / @as(f32, @floatFromInt(mapSize(level)));
        const x = @round(geo.dot(east, focus) / texel) * texel;
        const y = @round(geo.dot(up, focus) / texel) * texel;
        var m: data.Mat4 = undefined;
        for (0..3) |i| m[4 * i ..][0..4].* = .{ east[i] / radius, up[i] / radius, -direction[i] / span, 0 };
        m[12..16].* = .{ -x / radius, -y / radius, 0.5 + geo.dot(direction, focus) / span, 1 };
        return .{ .projection = m, .eye = eye, .bias = if (level < 1) 0 else texel / span, .inv_radius = 1 / radius, .inv_span = 1 / span };
    }
};

test "a point blocking the sun lands on the same shadow texel at a smaller depth" {
    const p: Vec = .{ 250, 12, 988 };
    const light = Light.init(.{ 270, 9, 949 }, p, 33);
    const project = @import("rendering/bounds.zig").point;
    const ground = project(light.projection, p);
    const high = project(light.projection, geo.add(p, geo.mul(sun, 12)));
    try std.testing.expect(@abs(ground[0]) < @as(f32, 1.1) / resolution and @abs(ground[1]) < @as(f32, 1.1) / resolution);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), ground[2], 1e-5);
    try std.testing.expectApproxEqAbs(ground[0], high[0], 1e-5);
    try std.testing.expectApproxEqAbs(ground[1], high[1], 1e-5);
    try std.testing.expect(high[2] < ground[2] - light.bias);
}

test "casters touching the edge of the shadow map survive clipping" {
    const p: Vec = .{ 20, 5, 90 };
    const light = Light.init(p, p, 1);
    const outside = geo.add(p, geo.mul(right, 13));
    try std.testing.expect(light.covers(.{ .center = outside, .radius = 1.2 }));
    try std.testing.expect(!light.covers(.{ .center = outside, .radius = 0.5 }));
    try std.testing.expect(!light.covers(.{ .center = geo.add(p, geo.mul(sun, 100)), .radius = 1 }));
}

test "eight casters at a time are clipped and reach the ground exactly as one at a time" {
    var prng = std.Random.DefaultPrng.init(43);
    const r = prng.random();
    for ([_]f32{ 8, 60, 400 }, [_]Vec{ sun, geo.unit(.{ 0.7, 0.05, -0.2 }), geo.unit(.{ 0.1, 0.99, 0.1 }) }) |distance, direction| {
        const focus: Vec = .{ 200, 3, 150 };
        const light = Light.directed(.{ 200, 3 + distance, 150 + distance }, focus, distance, direction, 2);
        var inside: usize = 0;
        for (0..4000) |_| {
            var block: Spheres = .{};
            for (0..bounds.lanes) |k| {
                const reach = 3 * (distance + 60) * r.float(f32);
                block.set(k, .{ .center = .{ 200 + reach * (r.float(f32) * 2 - 1), 40 * r.float(f32) - 5, 150 + reach * (r.float(f32) * 2 - 1) }, .radius = 9 * r.float(f32) });
            }
            const mask = light.covers8(block);
            const shade = shade8(direction, block);
            for (0..bounds.lanes) |k| {
                const one = block.get(k);
                inside += @intFromBool(light.covers(one));
                try std.testing.expectEqual(light.covers(one), mask >> @intCast(k) & 1 != 0);
                // As `Library.begin` worked it out for one caster.
                const half = @min(48, (one.radius + 2) / @max(0.12, direction[1]));
                const want: bounds.Sphere = .{ .center = geo.sub(one.center, geo.mul(direction, half)), .radius = one.radius + half };
                try std.testing.expectEqual(@as([4]u32, @bitCast([4]f32{ want.center[0], want.center[1], want.center[2], want.radius })), @as([4]u32, @bitCast([4]f32{ shade.x[k], shade.y[k], shade.z[k], shade.r[k] })));
            }
        }
        try std.testing.expect(inside > 2000 and inside < 30000);
    }
    var off = Light.directed(.{ 0, 9, 9 }, @splat(0), 9, sun, 0);
    try std.testing.expectEqual(@as(f32, 0), off.bias);
    try std.testing.expectEqual(@as(u8, 0), off.covers8(.{}));
}

test "clock changes solar direction only in full twilight" {
    const t = std.testing;
    const orbit = @import("rendering/camera.zig").Orbit{ .target = @splat(0), .extent = 256, .distance = 32 };
    var rise = orbit.camera(1);
    var set = rise;
    var noon = rise;
    illuminate(&rise, 0);
    illuminate(&set, 1);
    illuminate(&noon, 0.5);
    try t.expectEqual(rise.sky, set.sky);
    try t.expectEqual(0, rise.sunlight[3]);
    try t.expectEqual(0, set.sunlight[3]);
    try t.expectApproxEqAbs(@as(f32, 0.81915), noon.sunlight[1], 1e-4);
    try t.expectEqual(1, noon.sunlight[3]);
    // An observer looking down the entrance street (+Z) sees the left
    // eaves cast across the path at both reference hours.
    var street = rise;
    for ([_]f32{ 0.30, 0.79 }) |phase| {
        illuminate(&street, phase);
        try t.expect(street.sunlight[0] > 0);
        try t.expect((street.sunlight[2] > 0) == (phase == 0.30));
    }
}

test "shadow presets expand coverage while sharpening the projected texel" {
    const t = std.testing;
    const p: Vec = .{ 11, 3, 80 };
    var light = Light.directed(p, p, 30, sun, 0);
    try t.expect(!light.covers(.{ .center = p, .radius = 2 }));
    var texel: f32 = std.math.inf(f32);
    var radius: f32 = 0;
    for ([_]f32{ 1, 2, 3 }) |level| {
        light = Light.directed(p, p, 30, sun, level);
        try t.expect(light.covers(.{ .center = p, .radius = 2 }));
        try t.expect(1 / light.inv_radius > radius);
        try t.expect(light.bias / light.inv_span < texel);
        radius = 1 / light.inv_radius;
        texel = light.bias / light.inv_span;
    }
}

test "weather leaves dry skies alone and puts rain in the moving mesh" {
    const t = std.testing;
    const rain = @import("rain.zig");
    const orbit = @import("rendering/camera.zig").Orbit{ .target = @splat(0), .extent = 256, .distance = 32 };
    var camera = orbit.camera(1.6);
    illuminate(&camera, 0.5);
    const clear = camera;
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    var state = @import("../world/weather.zig").at(0, 0, 0, 480 * 15);
    weather(&camera, state);
    try t.expectEqual(clear, camera);
    try rain.draw(&mesh, camera);
    try t.expectEqual(0, mesh.vertices.items.len);
    state.cloud = 1;
    state.rain = 0.8;
    weather(&camera, state);
    try t.expect(camera.sunlight[3] < clear.sunlight[3] and camera.fog_end < clear.fog_end);
    try rain.draw(&mesh, camera);
    try t.expect(mesh.vertices.items.len > 0);
    try t.expectEqual(-8, mesh.vertices.items[0].color[3]);
}
