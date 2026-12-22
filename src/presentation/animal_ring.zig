//! One ring marks what a played animal can act on: the animal its attack
//! will hit and the animal, carcass or nest it can inspect (Matt,
//! 2026-12-21, in place of the orange ring and the cone over the target).
//! It asks `played_sense`, so the ringed animal is the one struck or
//! inspected. A tail swinger can have two: the animal it looks at and the
//! one behind. Drawing changes nothing.
const std = @import("std");
const park = @import("park");
const geo = @import("rendering/mesh.zig");
const sense = @import("../game/player/played_sense.zig");
const Sim = @import("../game/simulation/simulation.zig").Simulation;

/// A light blue, clear on grass, sand and rock without reading as a
/// warning.
const color = 0x8fc4dc;

pub fn draw(mesh: *geo.Mesh, s: *const Sim) !void {
    const ahead = sense.focus(s);
    if (ahead) |t| try ring(mesh, sense.place(s, t) orelse return);
    const struck = sense.prey(s) orelse return;
    if (ahead == null or !std.meta.eql(ahead.?, struck)) try ring(mesh, sense.place(s, struck) orelse return);
}

fn ring(mesh: *geo.Mesh, at: sense.Place) !void {
    const radius: f32 = @floatCast(@max(0.6, at.radius));
    const m = &park.world.get().map;
    const stroke = 0.05 + radius * 0.03;
    const steps = 32;
    var last: geo.Vec = undefined;
    for (0..steps + 1) |n| {
        const angle = @as(f64, @floatFromInt(n)) * std.math.tau / steps;
        const px = at.x + @cos(angle) * radius;
        const pz = at.z + @sin(angle) * radius;
        const ground = if (m.n > 0) @max(m.groundY(px, pz), m.waterY(px, pz)) else at.y;
        const p: geo.Vec = .{ @floatCast(px), @as(f32, @floatCast(@max(ground, at.y - 0.5))) + 0.12, @floatCast(pz) };
        if (n != 0) try mesh.tube(last, p, stroke, stroke, 5, color);
        last = p;
    }
}
