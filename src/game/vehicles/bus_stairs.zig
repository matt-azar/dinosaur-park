//! Vehicle._walk_on and _walk_off use the same route and pace for the
//! driver's clock and every view. A hidden visitor stays with the bus.
//! Only the walk to the steps and its start tick need recording.
const std = @import("std");
const clock = @import("../../integration/clock.zig");
const doors = @import("bus_doors.zig");
const seating = @import("../player/owner_ride.zig");

const Point = [3]f64;
const aisle = -0.235;
const floor = 0.95;
const outside = Point{ -1.8, 0, 1.63 };
const step = Point{ -1.16, 0.5, 1.63 };
const door = Point{ -0.77, floor, 1.63 };
const pace = 2.2;

pub const Pose = struct {
    offset: Point,
    yaw: f64,
    moving: bool,
    done: bool = false,
};

fn stand(i: usize) Point {
    const place = seating.passenger(.bus, i).?;
    var p = place.offset;
    p[1] = floor;
    if (!place.standing) p[2] += 0.3;
    return p;
}

/// Window seats at the back first on entry. On leaving, those closest
/// to the steps go first. Stable ties follow the place number.
pub fn first(a: usize, b: usize, exiting: bool) bool {
    const p = stand(a);
    const q = stand(b);
    if (exiting) return p[2] > q[2];
    return if (@abs(p[2] - q[2]) > 0.05) p[2] < q[2] else @abs(p[0]) > @abs(q[0]);
}

pub const Walk = struct {
    x: f32,
    z: f32,
    exiting: bool,
    start: u64 = 0,

    pub fn arrive(from: doors.Point) Walk {
        return .{ .x = @floatCast(from.x), .z = @floatCast(from.z), .exiting = false };
    }

    pub fn leave(member: usize, n: usize) Walk {
        // Keep the group beside the door until its last member is out.
        return .{
            .x = -2.55 - 0.55 * @as(f32, @floatFromInt(member % 2)),
            .z = 0.93 - 0.6 * @as(f32, @floatFromInt(member / 2)) - 0.35 * @as(f32, @floatFromInt(n % 3)),
            .exiting = true,
        };
    }

    /// Vehicle._walk_off releases the aisle once the last person has
    /// reached the street, before the party reforms on the pavement.
    pub fn clearAt(w: Walk, seat: usize) u64 {
        const place = stand(seat);
        const distance = @abs(place[0] - aisle) + @abs(door[2] - place[2]) + 2.2;
        const ticks: u64 = @intFromFloat(@ceil(distance * clock.HZ / pace));
        return w.start +| ticks;
    }

    pub fn at(w: Walk, seat: usize, now: u64, alpha: f64) Pose {
        const seconds = (@as(f64, @floatFromInt(now -| w.start)) + alpha - 1) * clock.TICK;
        var remaining = @max(0, seconds * pace);
        const curb = Point{ w.x, 0, w.z };
        const place = stand(seat);
        const row = Point{ aisle, floor, place[2] };
        const front = Point{ aisle, floor, door[2] };
        var path: [9]Point = undefined;
        var n: usize = 0;
        if (w.exiting) {
            path[0..7].* = .{ place, row, front, door, step, outside, curb };
            n = 7;
        } else {
            path[0] = curb;
            n = 1;
            if (w.x > -1.35) {
                const end: f64 = if (w.z > 0.3) 4.8 else -4.7;
                if (@abs(w.z) < @abs(end)) {
                    path[n] = .{ @max(1.75, w.x), 0, end };
                    n += 1;
                }
                path[n] = .{ outside[0], 0, end };
                n += 1;
            }
            path[n..][0..6].* = .{ outside, step, door, front, row, place };
            n += 6;
        }
        var from = path[0];
        for (path[1..n]) |to| {
            const dx = to[0] - from[0];
            const dy = to[1] - from[1];
            const dz = to[2] - from[2];
            const length = @sqrt(dx * dx + dy * dy + dz * dz);
            if (length > remaining) {
                const t = remaining / length;
                return .{
                    .offset = .{ from[0] + dx * t, from[1] + dy * t, from[2] + dz * t },
                    .yaw = std.math.atan2(dx, dz),
                    .moving = seconds > 0,
                };
            }
            remaining -= length;
            from = to;
        }
        return .{ .offset = from, .yaw = if (w.exiting) -std.math.pi * 0.5 else 0, .moving = false, .done = true };
    }
};

test "door steps round the far side before entering and stop on the curb outside" {
    const t = std.testing;
    var person = Walk.arrive(.{ .x = 3.5, .z = 0.8 });
    person.start = 80;
    try t.expect(!person.at(7, 75, 1).moving);
    const round = person.at(7, 100, 1);
    try t.expect(round.moving and round.offset[0] > 3 and round.offset[2] > 3);
    const inside = person.at(7, 320, 1);
    try t.expect(inside.done and inside.offset[1] == floor);
    const exit = Walk.leave(0, 0);
    try t.expectEqualDeep(inside.offset, exit.at(7, 0, 1).offset);
    const ground = exit.at(7, 160, 1);
    try t.expect(ground.done and ground.offset[0] < outside[0] and ground.offset[1] == 0);
    try t.expect(first(14, 13, false) and first(0, 14, true));
}
