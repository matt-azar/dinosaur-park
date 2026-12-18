//! The girth around a dinosaur's hips can be much smaller than its trunk.
//! Give an approaching animal a steering cue along the shortest separating
//! axis of the two trunks. This does not move either animal or its waypoint.
const std = @import("std");
const Dino = @import("animals.zig").Dino;
const Axis = struct {
    x: f64,
    z: f64,

    fn dot(a: Axis, b: Axis) f64 {
        return a.x * b.x + a.z * b.z;
    }
};

pub const Trunk = struct {
    along: Axis,
    side: Axis,
    length: f64,
    half: f64,
    offset: f64,

    pub fn init(d: *const Dino, yaw: f64) Trunk {
        const c = @cos(yaw);
        const s = @sin(yaw);
        return .{
            .along = .{ .x = s, .z = c },
            .side = .{ .x = c, .z = -s },
            .length = (d.trunk_front + d.trunk_back) * 0.5,
            .half = d.trunk_half,
            .offset = (d.trunk_front - d.trunk_back) * 0.5,
        };
    }
};

// Use the current neighborhood and cadence of dinoShy. Skip pairs outside
// the bounding circles before either heading needs trigonometry. Like x and
// z, the neighbor's heading must be the one before the parallel movement job.
pub fn steer(cached: *?Trunk, a: *const Dino, b: *const Dino, dx: f64, dz: f64, other_heading: f64, first: bool) [2]f64 {
    const clear = [2]f64{ 0, 0 };
    if (a.trunk_half <= 0 or b.trunk_half <= 0) return clear;
    const margin = @min(0.45, @min(a.trunk_half, b.trunk_half) * 0.7);
    const reach = @max(a.trunk_front, a.trunk_back) + @max(b.trunk_front, b.trunk_back) + margin;
    const widths = a.trunk_half + b.trunk_half;
    if (dx * dx + dz * dz > reach * reach + widths * widths) return clear;
    if (cached.* == null) cached.* = Trunk.init(a, a.heading);
    const p = cached.*.?;
    const q = Trunk.init(b, other_heading);
    const center = Axis{ .x = dx + p.along.x * p.offset - q.along.x * q.offset, .z = dz + p.along.z * p.offset - q.along.z * q.offset };
    const c = @abs(p.along.dot(q.along));
    const s = @abs(p.along.dot(q.side));
    const directions = [_]Axis{ p.side, q.side, p.along, q.along };
    const widths_on_axis = [_]f64{
        p.half + q.length * s + q.half * c,
        q.half + p.length * s + p.half * c,
        p.length + q.length * c + q.half * s,
        q.length + p.length * c + p.half * s,
    };
    var best = std.math.inf(f64);
    var away: Axis = undefined;
    for (directions, widths_on_axis) |axis, width| {
        const offset = center.dot(axis);
        const overlap = width - @abs(offset);
        if (overlap <= -margin) return clear;
        if (overlap >= best) continue;
        best = overlap;
        // A perfectly centered pair still needs two opposite directions.
        const positive = if (@abs(offset) < 0.02) first == (axis.x > 0 or (axis.x == 0 and axis.z > 0)) else offset > 0;
        away = if (positive) axis else .{ .x = -axis.x, .z = -axis.z };
    }
    // In single file the rear animal yields. Steering the leader round
    // its follower slows it down and lets a long neck overtake the rump.
    const along = center.dot(p.along);
    if (p.along.dot(q.along) > 0.65 and @abs(along) > widths * 0.5) {
        if (along > 0) return clear;
        const pressure = @min(1, (best + margin) / @max(0.2, margin));
        const back = pressure * 0.61;
        const side = if (center.dot(p.side) > 0) pressure * 0.12 else -pressure * 0.12;
        return .{ side * p.side.x - back * p.along.x, side * p.side.z - back * p.along.z };
    }
    const pressure = @min(1, (best + margin) / (widths * 0.55 + margin));
    // Opposing walkers pass on the same side relative to each heading.
    const head_on = @max(0, -away.dot(p.along));
    return .{ (0.56 * away.x + 0.69 * head_on * p.side.x) * pressure, (0.56 * away.z + 0.69 * head_on * p.side.z) * pressure };
}
