//! How often dinosaurs of one kind stand inside each other, for
//! `park run --stats` (CROWD). It uses the widths the models are drawn
//! with, not the narrower ones a body squeezes through a gate with.
const std = @import("std");
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const ai = @import("behavior.zig");
const Batch = @import("dinos.zig").DinoBatch;

/// Ticks between samples.
const every = 15;
/// Torsos this deep in each other show, in meters. Less is a brush.
const deep = 0.15;

pub const Doing = enum { resting, feeding, walking, running, other };

pub const Tally = struct {
    /// Animals sampled on land with one of their kind within 20 m, those
    /// whose torso was in another's, and those whose neck and head were.
    seen: std.EnumArray(Doing, u64) = .initFill(0),
    torso: std.EnumArray(Doing, u64) = .initFill(0),
    head: std.EnumArray(Doing, u64) = .initFill(0),
    /// Sum of the distances to the nearest of its kind, in centimeters.
    gap_cm: u64 = 0,

    fn sum(a: *const std.EnumArray(Doing, u64)) u64 {
        var n: u64 = 0;
        for (a.values) |v| n += v;
        return n;
    }

    pub fn print(t: *const Tally, out: *std.Io.Writer) !void {
        const n = sum(&t.seen);
        try out.print("CROWD seen={d} torso={d} head={d} nearest_mean_cm={d}", .{ n, sum(&t.torso), sum(&t.head), t.gap_cm / @max(n, 1) });
        for (std.enums.values(Doing)) |w| try out.print(" {s}={d}/{d}/{d}", .{ @tagName(w), t.torso.get(w), t.head.get(w), t.seen.get(w) });
        try out.writeAll("\n");
    }
};

fn doing(d: *const an.Dino) Doing {
    return switch (ai.state(d)) {
        .sleep, .doze, .bask, .wallow, .idle, .watch, .greet, .investigate => .resting,
        .eat, .drink => .feeding,
        .hunt, .flee => .running,
        .wander, .patrol, .follow, .to_food, .to_water, .to_rest => .walking,
        else => .other,
    };
}

const Box = struct { x: f64, z: f64, along: [2]f64, length: f64, half: f64 };

fn box(heading: f64, x: f64, z: f64, back: f64, front: f64, half: f64) Box {
    const f = [2]f64{ @sin(heading), @cos(heading) };
    const mid = 0.5 * (front - back);
    return .{ .x = x + f[0] * mid, .z = z + f[1] * mid, .along = f, .length = 0.5 * (front + back), .half = half };
}

/// How deep two boxes are in each other, below 0 if they are apart.
fn depth(a: Box, b: Box) f64 {
    const dx = a.x - b.x;
    const dz = a.z - b.z;
    var least = std.math.inf(f64);
    for ([_][2]f64{ a.along, .{ a.along[1], -a.along[0] }, b.along, .{ b.along[1], -b.along[0] } }) |axis| {
        var room = -@abs(dx * axis[0] + dz * axis[1]);
        for ([_]Box{ a, b }) |q| {
            const c = @abs(q.along[0] * axis[0] + q.along[1] * axis[1]);
            const s = @abs(q.along[1] * axis[0] - q.along[0] * axis[1]);
            room += q.length * c + q.half * s;
        }
        least = @min(least, room);
    }
    return least;
}

pub fn sample(b: *const Batch, tick: u64, t: *Tally) void {
    if (tick % every != 0) return;
    const k = b.kernel;
    const m = &park.world.get().map;
    for (k.d_live, 0..) |live, i| {
        if (live == 0 or !onLand(b, m, i)) continue;
        const d = k.dinoRow(i);
        const wide = b.plans[i].growth.flank(d);
        const torso = box(d.heading, d.x, d.z, d.trunk_back, d.trunk_front, wide);
        const joint = [2]f64{ d.x + @sin(d.heading) * d.neck_at, d.z + @cos(d.heading) * d.neck_at };
        const head = box(d.heading + d.neck_bend, joint[0], joint[1], 0, d.head_front - d.neck_at, 0.5 * d.head_half);
        var nearest: f64 = 20;
        var body = false;
        var nose = false;
        for (k.d_live, 0..) |other, j| {
            if (other == 0 or i == j or b.plans[j].wild.species != b.plans[i].wild.species or !onLand(b, m, j)) continue;
            const o = k.dinoRow(j);
            const gap = an.hyp(d.x - o.x, d.z - o.z);
            if (gap >= 20) continue;
            nearest = @min(nearest, gap);
            const theirs = box(o.heading, o.x, o.z, o.trunk_back, o.trunk_front, b.plans[j].growth.flank(o));
            body = body or depth(torso, theirs) > deep;
            nose = nose or depth(head, theirs) > deep;
        }
        if (nearest >= 20) continue;
        const what = doing(d);
        t.seen.getPtr(what).* += 1;
        t.gap_cm += @intFromFloat(nearest * 100);
        if (body) t.torso.getPtr(what).* += 1;
        if (nose) t.head.getPtr(what).* += 1;
    }
}

fn onLand(b: *const Batch, m: *const park.map.Map, i: usize) bool {
    const d = b.kernel.dinoRow(i);
    if (d.has(sp.DEAD | sp.CARRIED | sp.GONE) or b.plans[i].wild.airborne or d.trunk_front <= 0) return false;
    const c = m.cellOf(d.x, d.z);
    return m.inBounds(c.x, c.z) and !m.isWater(c.x, c.z);
}
