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
    length: f64,
    half: f64,
    offset: f64,

    fn side(self: Trunk) Axis {
        return .{ .x = self.along.z, .z = -self.along.x };
    }
    fn make(d: *const Dino, axis: Axis, flank: f64) Trunk {
        return .{
            .along = axis,
            .length = (d.trunk_front + d.trunk_back) * 0.5,
            .half = flank,
            .offset = (d.trunk_front - d.trunk_back) * 0.5,
        };
    }

    fn direction(yaw: f64) Axis {
        return .{ .x = @sin(yaw), .z = @cos(yaw) };
    }
};

/// The room an animal likes to keep beside it, in meters.
const elbow = 0.9;

/// Freeze geometry before the parallel walk. A large animal can occur in
/// many neighbors' queries, but its bearing needs at most one sin/cos pair
/// per tick. Rebuild the extent even when an animal grows without turning.
pub const Snapshot = struct {
    x: f64 = 0,
    z: f64 = 0,
    girth: f64 = 0,
    reach: f64 = 0,
    margin: f64 = 0,
    still: bool = false,
    yaw: f64 = std.math.inf(f64),
    trunk: Trunk = undefined,

    /// `flank` is half the width of the body as it is drawn. The row's
    /// `trunk_half` is narrower, for squeezing through gates.
    pub fn update(self: *Snapshot, d: *const Dino, yaw: f64, flank: f64) void {
        const half = @max(flank, d.trunk_half);
        const along = if (self.yaw == yaw) self.trunk.along else Trunk.direction(yaw);
        self.* = .{
            .x = d.x,
            .z = d.z,
            .girth = d.girth,
            .reach = @max(d.trunk_back, d.trunk_front),
            .margin = @min(elbow, half * 0.7),
            .still = d.speed < 0.1,
            .yaw = yaw,
            .trunk = Trunk.make(d, along, half),
        };
    }

    // The querying animal may already have turned since the snapshot.
    pub fn facing(self: *const Snapshot, d: *const Dino) Trunk {
        return if (self.yaw == d.heading) self.trunk else Trunk.make(d, Trunk.direction(d.heading), self.trunk.half);
    }
};

/// Whether a walker `half` wide has no room at a point `dx`, `dz` from the
/// middle of this trunk.
pub fn covers(q: Trunk, half: f64, dx: f64, dz: f64) bool {
    const at = Axis{ .x = dx - q.along.x * q.offset, .z = dz - q.along.z * q.offset };
    return @abs(at.dot(q.along)) < q.length + half and @abs(at.dot(q.side())) < q.half + half;
}

pub const Contact = struct { x: f64, z: f64, depth: f64 };

/// How deep one trunk is in another, and the shortest way out of it,
/// counting `room` meters between them. Null if they are farther apart.
pub fn contact(p: Trunk, q: Trunk, dx: f64, dz: f64, room: f64) ?Contact {
    const center = Axis{ .x = dx + p.along.x * p.offset - q.along.x * q.offset, .z = dz + p.along.z * p.offset - q.along.z * q.offset };
    const c = @abs(p.along.dot(q.along));
    const s = @abs(p.along.dot(q.side()));
    const axes = [_]Axis{ p.side(), q.side(), p.along, q.along };
    const reach = [_]f64{
        p.half + q.length * s + q.half * c,   q.half + p.length * s + p.half * c,
        p.length + q.length * c + q.half * s, q.length + p.length * c + p.half * s,
    };
    var out: ?Contact = null;
    for (axes, reach) |axis, most| {
        const off = center.dot(axis);
        const deep = most + room - @abs(off);
        if (deep <= 0) return null;
        if (out != null and deep >= out.?.depth) continue;
        const way: f64 = if (off < 0) -1 else 1;
        out = .{ .x = axis.x * way, .z = axis.z * way, .depth = deep };
    }
    return out;
}

// Test side-to-side clearance first. Most pairs within the broad radius
// separate on one of these two axes; only choose a response on contact.
pub fn steer(p: Trunk, q: Trunk, dx: f64, dz: f64, first: bool, widths: f64, margin: f64, still: bool) [2]f64 {
    const clear = [2]f64{ 0, 0 };
    const center = Axis{ .x = dx + p.along.x * p.offset - q.along.x * q.offset, .z = dz + p.along.z * p.offset - q.along.z * q.offset };
    const alignment = p.along.dot(q.along);
    const c = @abs(alignment);
    const s = @abs(p.along.dot(q.side()));
    const lateral = p.side();
    const cross = q.side();
    const one = p.half + q.length * s + q.half * c - @abs(center.dot(lateral));
    if (one <= -margin) return clear;
    const two = q.half + p.length * s + p.half * c - @abs(center.dot(cross));
    if (two <= -margin) return clear;
    const along = center.dot(p.along);
    const three = p.length + q.length * c + q.half * s - @abs(along);
    if (three <= -margin) return clear;
    const four = q.length + p.length * c + p.half * s - @abs(center.dot(q.along));
    if (four <= -margin) return clear;
    const best = @min(@min(one, two), @min(three, four));
    // In single file the rear animal yields. Steering the leader round
    // its follower slows it down and lets a long neck overtake the rump.
    // Behind one that stands there it goes round instead of waiting.
    const file = alignment > 0.65 and @abs(along) > widths * 0.5;
    if (file and along > 0) return clear;
    if (file and !still) {
        const pressure = @min(1, (best + margin) / @max(0.2, margin));
        const back = pressure * 0.61;
        const side = if (center.dot(p.side()) > 0) pressure * 0.12 else -pressure * 0.12;
        return .{ side * lateral.x - back * p.along.x, side * lateral.z - back * p.along.z };
    }
    const axis = if (best == one) lateral else if (best == two) cross else if (best == three) p.along else q.along;
    const offset = center.dot(axis);
    // A perfectly centered pair still needs two opposite directions.
    const positive = if (@abs(offset) < 0.02) first == (axis.x > 0 or (axis.x == 0 and axis.z > 0)) else offset > 0;
    const away = if (positive) axis else Axis{ .x = -axis.x, .z = -axis.z };
    const pressure = @min(1, (best + margin) / (widths * 0.55 + margin));
    // Opposing walkers pass on the same side relative to each heading.
    const head_on = @max(0, -away.dot(p.along));
    return .{ (0.56 * away.x + 0.69 * head_on * lateral.x) * pressure, (0.56 * away.z + 0.69 * head_on * lateral.z) * pressure };
}
