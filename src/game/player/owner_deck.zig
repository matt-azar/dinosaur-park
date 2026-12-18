//! The narrow stairs and tunnels share the guest route. The open floor
//! uses world-space movement until the owner returns to the stairhead.
const std = @import("std");
const decks = @import("../buildings/decks.zig");
const State = @import("owner.zig").State;

pub fn move(p: *State, way: *const decks.Way, forward: f64, dx: f64, dz: f64) bool {
    var along = forward;
    if (p.deck_dist >= way.total) {
        const head = way.points[way.size - 1];
        const gap = std.math.hypot(p.x - head[0], p.z - head[2]);
        if (forward >= 0 or gap > -forward) {
            // Slide along the handrail, including when backing up. Walking
            // backwards at the far rail must never teleport to the stairs.
            if (way.canStand(.{ p.x + dx, p.y, p.z })) p.x += dx;
            if (way.canStand(.{ p.x, p.y, p.z + dz })) p.z += dz;
            return true;
        }
        along += gap;
    }
    const dist = p.deck_dist + along;
    if (dist < 0) return false;
    p.deck_dist = @min(dist, way.total);
    const pose = way.sample(p.deck_dist, false);
    p.x = pose.pos[0];
    p.y = pose.pos[1];
    p.z = pose.pos[2];
    return true;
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
