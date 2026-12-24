//! The owner walks the stairs, the dome's hut and tunnel and the decks
//! freely, as 0.3.1's Walkway did (Matt, 2026-12-12: "just walk in/up
//! them"; 2026-12-20: walk freely in the tunnel). The floors are strips
//! along the guests' route, each with its own width, plus the deck's open
//! floor. Walls, rails and the stairs' sides are where the floors stop.
//! Under a tower he walks in from any side, round the stairs and the legs.
//! Pushing at the frame beside a stair slides him over to its foot.
const std = @import("std");
const decks = @import("../buildings/decks.zig");
const State = @import("owner.zig").State;
const Point = decks.Point;

/// How far up or down one move may take him. Floors over one another
/// (flights over flights) are told apart by height.
const step_up = 0.4;

/// A move is taken in pieces no longer than this. A whole running tick on
/// the platform's steep stair would rise by more than a step.
const piece = 0.08;

/// Half a tower's footprint. The ground under its deck is open.
const tower_edge = 3.0;

const Floor = struct {
    /// Height of the floor under the point.
    y: f64,
    /// Distance along the guests' route, for the code that asks how far
    /// in he is (the tunnel's light, the stair camera, the deck's guests).
    dist: f64,
    /// Past either end of its strip.
    beyond: bool,
    /// Rise over run of its strip.
    grade: f64 = 0,
};

/// Half the width he can use on the strip that ends at point `k`, and how
/// far it runs on past its ends. Room for the body is already taken off.
fn strip(way: *const decks.Way, k: usize) struct { half: f64, pad: f64 } {
    return switch (way.kind) {
        .dome => if (k == 1)
            .{ .half = 0.45, .pad = 0.06 }
        else if (k <= 3 or k >= way.size - 2)
            .{ .half = 0.35, .pad = 0.12 }
        else
            .{ .half = 0.55, .pad = 0.55 },
        .viewing => .{ .half = 0.25, .pad = 0.08 },
        else => .{ .half = 0.27, .pad = 0.27 },
    };
}

fn onStrip(way: *const decks.Way, k: usize, x: f64, z: f64) ?Floor {
    const a = way.points[k - 1];
    const b = way.points[k];
    const ux = b[0] - a[0];
    const uz = b[2] - a[2];
    const len = std.math.hypot(ux, uz);
    const r = strip(way, k);
    var s: f64 = 0;
    var across: f64 = std.math.hypot(x - a[0], z - a[2]);
    if (len > 0.0001) {
        s = ((x - a[0]) * ux + (z - a[2]) * uz) / len;
        across = @abs((x - a[0]) * uz - (z - a[2]) * ux) / len;
    }
    // The way in from the open ground starts exactly at its first point.
    const pad = if (k == 1) 0 else r.pad;
    if (across > r.half or s < -pad or s > len + pad) return null;
    const t = if (len > 0.0001) std.math.clamp(s / len, 0, 1) else 1;
    return .{
        .y = std.math.lerp(a[1], b[1], t),
        .dist = std.math.lerp(way.lengths[k - 1], way.lengths[k], t),
        .beyond = s < 0 or s > len,
        .grade = if (len > 0.0001) @abs(b[1] - a[1]) / len else 0,
    };
}

/// A tower's level floors besides the guests' route, in its own frame: the
/// landings between flights, their whole width, and the ground round the
/// stairs and the four legs.
fn level(way: *const decks.Way, x: f64, z: f64, near: f64) ?Floor {
    if (!isTower(way.kind)) return null;
    const p = way.frame.local(.{ x, near, z });
    const ax = @abs(p[0]);
    const az = @abs(p[2]);
    if (@abs(p[1]) <= step_up) {
        if (ax > tower_edge or az > tower_edge or (ax < 1.15 and az < 1.05)) return null;
        if (std.math.hypot(ax - 2.33, az - 2.33) < 0.3) return null;
        return .{ .y = way.frame.origin[1], .dist = 0, .beyond = false };
    }
    if (ax < 1.15 or ax > 2.0 or az > 0.8) return null;
    for (1..way.size) |k| {
        // A landing's route crosses from one lane to the other.
        const a = way.frame.local(way.points[k - 1]);
        const b = way.frame.local(way.points[k]);
        if (a[1] < 0.1 or @abs(a[1] - p[1]) > step_up or a[0] * p[0] < 0 or @abs(b[2] - a[2]) < 0.5) continue;
        const t = std.math.clamp((p[2] - a[2]) / (b[2] - a[2]), 0, 1);
        return .{
            .y = way.points[k][1],
            .dist = std.math.lerp(way.lengths[k - 1], way.lengths[k], t),
            .beyond = false,
        };
    }
    return null;
}

pub fn isTower(kind: @TypeOf(@as(decks.Way, undefined).kind)) bool {
    return kind == .tower or kind == .lookout;
}

/// Standing on the ground under a tower, not on its stairs or deck.
pub fn onGround(p: *const State, way: *const decks.Way) bool {
    return isTower(way.kind) and @abs(p.y - way.frame.origin[1]) < 0.3;
}

/// Where the use key sets him down: the way's start, or just inside the
/// nearest side of a tower.
pub fn threshold(way: *const decks.Way, x: f64, z: f64) Point {
    if (!isTower(way.kind)) return way.points[0];
    const edge = tower_edge - 0.1;
    const at = way.frame.local(.{ x, way.frame.origin[1], z });
    return way.frame.world(.{ std.math.clamp(at[0], -edge, edge), 0, std.math.clamp(at[2], -edge, edge) });
}

/// The floor at (x, z) nearest the height `near`, within a step.
fn floorAt(way: *const decks.Way, x: f64, z: f64, near: f64) ?Floor {
    // The guests' route starts outside the footprint. He leaves a tower at
    // its edge, where fences and neighbors are checked.
    if (outsideTower(way, x, z, near)) return null;
    var best: ?Floor = null;
    var score: f64 = std.math.inf(f64);
    if (decks.level(way.kind)) |lvl| {
        const y = way.frame.world(.{ 0, lvl, 0 })[1];
        if (way.canStand(.{ x, y, z }) and @abs(y - near) <= step_up) {
            best = .{ .y = y, .dist = way.total, .beyond = false };
            score = @abs(y - near);
        }
    }
    for (1..way.size) |k| {
        const f = onStrip(way, k, x, z) orelse continue;
        const d = @abs(f.y - near);
        if (d > step_up) continue;
        // A strip's own length comes before where it runs on past its
        // ends, so a landing's run-on never keeps him off the next stair.
        const rank = d + @as(f64, if (f.beyond) 1 else 0);
        if (rank < score) {
            best = f;
            score = rank;
        }
    }
    if (best == null or best.?.beyond) {
        if (level(way, x, z, near)) |f| if (@abs(f.y - near) <= step_up) return f;
    }
    return best;
}

/// How far to either side of a stair's middle pushing at the frame still
/// brings him to it.
fn catchment(way: *const decks.Way, k: usize, foot: bool) f64 {
    return switch (way.kind) {
        .viewing => if (foot) 1.0 else 0.65,
        .dome => 0.8,
        // Two flights share each landing. Only the last has the deck's
        // whole opening to itself, and the first the whole end of the
        // stairs, both lanes, on the ground.
        else => if (!foot and k + 2 == way.size)
            0.75
        else if (foot and way.points[k - 1][1] == way.frame.origin[1])
            1.55
        else
            0.5,
    };
}

/// The sideways step toward a line from `a` along (ux, uz) when he pushes
/// that way at (x, z), just in front of `a` but off to the side.
fn nudge(a: Point, ux: f64, uz: f64, half: f64, width: f64, reach: f64, x: f64, z: f64, dx: f64, dz: f64) ?[2]f64 {
    const s = (x - a[0]) * ux + (z - a[2]) * uz;
    if (s < -reach or s > reach) return null;
    const d = std.math.hypot(dx, dz);
    if (dx * ux + dz * uz < 0.7 * d) return null;
    // To the side: positive along (uz, -ux).
    const side = (x - a[0]) * uz - (z - a[2]) * ux;
    if (@abs(side) <= half or @abs(side) > width) return null;
    const over = -std.math.sign(side) * @min(d, @abs(side) - 0.8 * half);
    return .{ uz * over, -ux * over };
}

/// Toward the stair he is pushing at from beside it, at its foot or its head.
fn toStair(way: *const decks.Way, p: *const State, dx: f64, dz: f64) ?[2]f64 {
    for (1..way.size) |k| {
        const a = way.points[k - 1];
        const b = way.points[k];
        const len = std.math.hypot(b[0] - a[0], b[2] - a[2]);
        if (len < 0.0001 or @abs(b[1] - a[1]) < 0.5 * len) continue;
        const ux = (b[0] - a[0]) / len;
        const uz = (b[2] - a[2]) / len;
        const half = strip(way, k).half;
        for ([_]Point{ a, b }, [_]f64{ 1, -1 }) |end, sign| {
            if (@abs(end[1] - p.y) > 0.1) continue;
            const d = nudge(end, ux * sign, uz * sign, half, catchment(way, k, sign > 0), 0.4, p.x, p.z, dx, dz) orelse continue;
            if (floorAt(way, p.x + d[0], p.z + d[1], p.y) != null) return d;
        }
    }
    return null;
}

fn outsideTower(way: *const decks.Way, x: f64, z: f64, y: f64) bool {
    if (!isTower(way.kind)) return false;
    const at = way.frame.local(.{ x, y, z });
    return @abs(at[1]) <= step_up and @max(@abs(at[0]), @abs(at[2])) > tower_edge;
}

/// True when (x, z) is out on the open ground: behind the way's start, or
/// past any side of a tower.
fn outside(way: *const decks.Way, p: *const State, x: f64, z: f64) bool {
    if (isTower(way.kind)) return outsideTower(way, x, z, p.y);
    if (p.deck_dist >= way.lengths[1] + 0.001) return false;
    const a = way.points[0];
    const b = way.points[1];
    const ux = b[0] - a[0];
    const uz = b[2] - a[2];
    const len = std.math.hypot(ux, uz);
    if (len < 0.0001) return false;
    const s = ((x - a[0]) * ux + (z - a[2]) * uz) / len;
    const across = @abs((x - a[0]) * uz - (z - a[2]) * ux) / len;
    return s < 0 and across <= strip(way, 1).half + 0.3;
}

/// Move by (dx, dz) in the world. False when he has walked back out onto
/// the open ground, with his place set to where he stepped off.
pub fn move(p: *State, way: *const decks.Way, dx: f64, dz: f64) bool {
    if (dx == 0 and dz == 0) {
        settle(p, way);
        return true;
    }
    const n = @ceil(std.math.hypot(dx, dz) / piece);
    for (0..@intFromFloat(n)) |_| if (!step(p, way, dx / n, dz / n)) return false;
    return true;
}

fn step(p: *State, way: *const decks.Way, dx0: f64, dz0: f64) bool {
    var dx = dx0;
    var dz = dz0;
    if (floorAt(way, p.x + dx, p.z + dz, p.y) == null) {
        if (toStair(way, p, dx, dz)) |d| dx, dz = d;
    }
    const tries = [_][2]f64{ .{ dx, dz }, .{ dx, 0 }, .{ 0, dz } };
    for (tries) |d| {
        var x = p.x + d[0];
        var z = p.z + d[1];
        if (floorAt(way, x, z, p.y)) |first| {
            // On a stair he covers the same distance along its slope as on
            // the flat, so a steep flight is climbed at a walking pace.
            var f = first;
            const here = floorAt(way, p.x, p.z, p.y);
            const grade = @max(f.grade, if (here) |h| h.grade else 0);
            if (grade > 0.001) {
                const k = 1 / @sqrt(1 + grade * grade);
                if (floorAt(way, p.x + d[0] * k, p.z + d[1] * k, p.y)) |slower| {
                    x = p.x + d[0] * k;
                    z = p.z + d[1] * k;
                    f = slower;
                }
            }
            p.x = x;
            p.z = z;
            p.y = f.y;
            p.deck_dist = f.dist;
            return true;
        }
        if (outside(way, p, x, z)) {
            p.x = x;
            p.z = z;
            return false;
        }
    }
    return true;
}

/// Keep his height and distance in step with the floor he stands on
/// (after a load, or when the route was rebuilt under him).
fn settle(p: *State, way: *const decks.Way) void {
    const f = floorAt(way, p.x, p.z, p.y) orelse return;
    p.y = f.y;
    p.deck_dist = f.dist;
}

pub const Entry = union(enum) {
    /// Onto the way, here.
    at: Point,
    /// Beside its foot: over toward it.
    toward: [2]f64,
};

/// What walking by (dx, dz) from (x, z) on the open ground does at the way's
/// foot. A tower is entered over any side of its footprint.
pub fn entering(way: *const decks.Way, x: f64, z: f64, dx: f64, dz: f64) ?Entry {
    if (isTower(way.kind)) {
        const y = way.frame.origin[1];
        const f = level(way, x + dx, z + dz, y) orelse return null;
        return .{ .at = .{ x + dx, f.y, z + dz } };
    }
    const a = way.points[0];
    const b = way.points[1];
    const len = std.math.hypot(b[0] - a[0], b[2] - a[2]);
    const ux = (b[0] - a[0]) / len;
    const uz = (b[2] - a[2]) / len;
    const half = strip(way, 1).half;
    const s = (x + dx - a[0]) * ux + (z + dz - a[2]) * uz;
    const side = (x + dx - a[0]) * uz - (z + dz - a[2]) * ux;
    // He has to be going in, not past.
    if (s < 0 or s > 0.8 or dx * ux + dz * uz < 0.35 * std.math.hypot(dx, dz)) return null;
    // A running step can carry him over the foot and past it, so look at
    // both ends of the step.
    const was = (x - a[0]) * uz - (z - a[2]) * ux;
    if (@min(@abs(side), @abs(was)) <= half + 0.1 or side * was < 0) {
        const t = @min(s, len);
        const l = std.math.clamp(side, -half, half);
        return .{ .at = .{ a[0] + ux * t + uz * l, std.math.lerp(a[1], b[1], t / len), a[2] + uz * t - ux * l } };
    }
    return .{ .toward = nudge(a, ux, uz, half, catchment(way, 1, true), 0.6, x, z, dx, dz) orelse return null };
}

/// Inside the hut and its passage there is no room for a chase camera.
/// A sample either side of the eye eases the tilt across the landings.
/// Facing down a stair reverses the angle and looking sideways levels it.
pub fn enclosedPitch(way: *const decks.Way, p: *const State) ?f64 {
    if (way.kind != .dome or p.deck_dist < way.lengths[1] or p.deck_dist > way.lengths[way.size - 2]) return null;
    const a = way.sample(@max(0, p.deck_dist - 0.4), false).pos;
    const b = way.sample(@min(way.total, p.deck_dist + 0.4), false).pos;
    const d = b - a;
    const along = d[0] * @sin(p.yaw) + d[2] * @cos(p.yaw);
    return 0.75 * std.math.atan2(d[1] * along, d[0] * d[0] + d[2] * d[2]);
}

/// The bearing that walks him on along the guests' route (deeper in, or
/// back out past the start), for scripted walks and tests.
pub fn aim(way: *const decks.Way, p: *const State, back: bool) f64 {
    var goal = way.sample(std.math.clamp(p.deck_dist + @as(f64, if (back) -0.6 else 0.6), 0, way.total), false).pos;
    if (back and p.deck_dist < 0.7) {
        const a = way.points[0];
        const b = way.points[1];
        goal = a + (a - b) * @as(Point, @splat(1.5 / @max(0.001, std.math.hypot(a[0] - b[0], a[2] - b[2]))));
    }
    if (!back and p.deck_dist >= way.total - 0.6) goal = way.points[way.size - 1] + (way.points[way.size - 1] - way.points[way.size - 2]);
    return std.math.atan2(goal[0] - p.x, goal[2] - p.z);
}
