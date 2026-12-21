//! Lighting derived from visible game state. No random draws or persistent
//! light IDs. All three scene pipelines use the same eye-relative positions.
const std = @import("std");
const geo = @import("rendering/mesh.zig");
const Camera = @import("rendering/types.zig").Camera;
const Lights = @import("rendering/types.zig").Lights;
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const rooms = @import("../game/buildings/rooms.zig");
const Vec = geo.Vec;

fn v(p: [3]f64) Vec {
    return .{ @floatCast(p[0]), @floatCast(p[1]), @floatCast(p[2]) };
}

pub fn lamp(camera: *Camera, at: Vec, color: Vec, energy: f32, radius: f32, falloff: f32) void {
    const p = geo.sub(at, camera.eye);
    const distance = geo.dot(p, p);
    const end = camera.fog_end + radius;
    if (distance > end * end) return;
    const a = &camera.lights;
    var i = a.count;
    // Keep the torch at slot zero and retain the closest fires when a
    // player has built many. Room layouts have at most two light sources.
    if (i == Lights.limit) {
        var d = distance;
        for (a.spot..i) |j| {
            const pos = a.sources[j][0..3].*;
            const farther = geo.dot(pos, pos);
            if (farther > d) {
                d = farther;
                i = @intCast(j);
            }
        }
        if (i == Lights.limit) return;
    } else a.count += 1;
    a.sources[i] = .{ p[0], p[1], p[2], 1 / radius };
    a.colors[i] = .{ energy * color[0], energy * color[1], energy * color[2], falloff };
}

pub fn collect(camera: *Camera, w: *const Sim, room: ?rooms.Frame) void {
    if (room) |r| {
        const l = r.layout;
        const clean = for ([_][]const u8{ "clinic", "restroom", "lab", "hatchery" }) |key| {
            if (std.mem.eql(u8, l.key, key)) break true;
        } else false;
        const tint: Vec = if (clean) .{ 239.0 / 255.0, 230.0 / 255.0, 207.0 / 255.0 } else .{ 243.0 / 255.0, 231.0 / 255.0, 203.0 / 255.0 };
        for (l.lights) |pt| lamp(camera, geo.add(v(r.origin), pt[0..3].*), tint, pt[3], @floatCast(l.depth * 0.5 + 2.1), 0.65);
        return;
    }
    const life = &w.survival.life;
    const p = &w.owner;
    if (life.torch and !life.asleep and !p.dead and !p.swimming and (p.mode == .foot or p.mode == .deck)) {
        const eye = geo.add(v(p.position(w.time.alpha())), .{ 0, @floatCast(p.eye() + 0.1), 0 });
        lamp(camera, eye, .{ 1, 0.93, 0.78 }, 2.6, 38, 1);
        if (camera.lights.count > 0) {
            camera.lights.spot = 1;
            // The fourth row projects depth along the active camera ray,
            // including the shoulder offset in third person.
            const m = camera.mvp;
            camera.lights.axis = .{ m[3], m[7], m[11], @cos(std.math.degreesToRadians(@as(f32, 24))) };
        }
    }
    const t = camera.details[0];
    for (w.survival.sites.items) |site| {
        if (!site.lit()) continue;
        const at = @import("../game/survival/camp.zig").point(site.cell);
        const strength = std.math.clamp(@as(f32, @floatCast(site.remaining / 60)), 0.35, 1);
        const flicker = 1.4 + 0.35 * @sin(t * 13) + 0.2 * @sin(t * 31);
        lamp(camera, .{ @floatCast(at.x), @floatCast(at.y + 0.9), @floatCast(at.z) }, .{ 1, 0.62, 0.3 }, flicker * strength, 11, 1.4);
    }
}
