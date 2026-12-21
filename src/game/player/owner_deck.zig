//! The owner walks the stairs, the dome's hut and tunnel and the decks
//! freely, as 0.3.1's Walkway did (Matt, 2026-12-12: "just walk in/up
//! them"; 2026-12-20: walk freely in the tunnel). The floors are strips
//! along the guests' route, each with its own width, plus the deck's open
//! floor. Walls, rails and the stairs' sides are where the floors stop.
const std = @import("std");
const decks = @import("../buildings/decks.zig");
const State = @import("owner.zig").State;
const Point = decks.Point;

/// How far up or down one move may take him. Floors over one another
/// (flights over flights) are told apart by height.
const step_up = 0.4;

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

/// The floor at (x, z) nearest the height `near`, within a step.
fn floorAt(way: *const decks.Way, x: f64, z: f64, near: f64) ?Floor {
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
    return best;
}

/// True when (x, z) is out on the open ground behind the way's start.
fn outside(way: *const decks.Way, x: f64, z: f64) bool {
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
        if (p.deck_dist < way.lengths[1] + 0.001 and outside(way, x, z)) {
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

/// He steps onto the way when he walks into its start from outside.
pub fn entering(way: *const decks.Way, x: f64, z: f64, dx: f64, dz: f64) bool {
    const a = way.points[0];
    const b = way.points[1];
    if (std.math.hypot(x + dx - a[0], z + dz - a[2]) > 0.6) return false;
    return dx * (b[0] - a[0]) + dz * (b[2] - a[2]) > 0;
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
