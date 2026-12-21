//! Shared, distance-parameterised walking surfaces. Dimensions are in metres,
//! measured in the local frames from world/deck.gd, way.gd and tunnel.gd.
//! Compute a pose from the party's saved finish tick. No render-time clock.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Entry = @import("building_records.zig").Entry;
const Party = @import("../visitors/visitor_records.zig").Party;
const Kind = @import("content").building.Kind;
const HZ = @import("../../integration/clock.zig").HZ;
pub const Point = @Vector(3, f64);
pub const Pose = struct { pos: Point, yaw: f64, speed: f64 = 0 };
const pace: f64 = 1.25;
const spacing = 9; // 0.6 seconds between members at 15 Hz.
const pi: f64 = std.math.pi;

pub fn level(k: Kind) ?f64 {
    return switch (k) {
        .viewing => 1.86,
        .tower, .lookout => 8.56,
        .dome => 0.16,
        else => null,
    };
}

pub const Frame = struct {
    origin: Point,
    turns: u8,

    pub fn init(s: *const Simulation, e: Entry) Frame {
        const m = &park.world.get().map;
        const w, const d = e.size(s.catalog.?.data());
        const x = m.cellSize() * (number(e.site.x) + number(w) / 2);
        const z = m.cellSize() * (number(e.site.z) + number(d) / 2);
        return .{ .origin = .{ x, m.heightAt(x, z), z }, .turns = e.site.rotation };
    }

    fn rotate(p: Point, turns: u8) Point {
        return switch (turns & 3) {
            0 => p,
            1 => .{ p[2], p[1], -p[0] },
            2 => .{ -p[0], p[1], -p[2] },
            else => .{ -p[2], p[1], p[0] },
        };
    }

    pub fn world(f: Frame, p: Point) Point {
        return f.origin + rotate(p, f.turns);
    }

    pub fn local(f: Frame, p: Point) Point {
        return rotate(p - f.origin, 4 - f.turns);
    }

    fn bearing(f: Frame, yaw: f64) f64 {
        return number(f.turns) * (pi / 2) + yaw;
    }
};

fn number(x: anytype) f64 {
    return @floatFromInt(x);
}

fn length(v: Point) f64 {
    return @sqrt(@reduce(.Add, v * v));
}

fn mix(a: Point, b: Point, t: f64) Point {
    return a + (b - a) * @as(Point, @splat(std.math.clamp(t, 0, 1)));
}

pub const Way = struct {
    points: [64]Point = undefined,
    lengths: [64]f64 = undefined,
    size: usize = 0,
    total: f64 = 0,
    kind: Kind,
    frame: Frame,

    fn push(w: *Way, p: Point) void {
        if (w.size != 0) {
            const dist = length(p - w.points[w.size - 1]);
            if (dist < 0.0001) return;
            w.total += dist;
        }
        w.points[w.size] = p;
        w.lengths[w.size] = w.total;
        w.size += 1;
    }

    fn add(w: *Way, p: Point) void {
        w.push(w.frame.world(p));
    }

    pub fn sample(w: *const Way, dist: f64, returning: bool) Pose {
        var i: usize = 1;
        while (i + 1 < w.size and dist > w.lengths[i]) i += 1;
        const p = w.points[i - 1];
        const q = w.points[i];
        const t = (dist - w.lengths[i - 1]) / (w.lengths[i] - w.lengths[i - 1]);
        // Start looking through a turn before taking the corner. Keep
        // the feet on the centreline even on the narrowest landing.
        const turn = 0.45;
        const yaw = w.heading(i);
        const into = dist - w.lengths[i - 1];
        const left = w.lengths[i] - dist;
        const eased = if (i > 1 and into < turn)
            blendYaw(yaw, w.heading(i - 1), 0.5 - 0.5 * into / turn)
        else if (i + 1 < w.size and left < turn)
            blendYaw(yaw, w.heading(i + 1), 0.5 - 0.5 * left / turn)
        else
            yaw;
        return .{ .pos = mix(p, q, t), .yaw = eased + (if (returning) @as(f64, pi) else 0), .speed = pace };
    }

    fn heading(w: *const Way, i: usize) f64 {
        const d = w.points[i] - w.points[i - 1];
        return std.math.atan2(d[0], d[2]);
    }

    fn blendYaw(a: f64, b: f64, t: f64) f64 {
        return a + (@mod(b - a + pi, 2 * pi) - pi) * t;
    }

    fn tower(w: *Way, side: Point) void {
        w.add(side * @as(Point, @splat(3.3)));
        w.add(side * @as(Point, @splat(2.2)));
        if (side[0] > 0) w.add(.{ 1.9, 0, 1.3 });
        if (side[0] > 0 or side[2] > 0) w.add(.{ -1.7, 0, 1.3 }) else if (side[2] < 0) w.add(.{ -1.7, 0, -1.4 });
        w.add(.{ -1.7, 0, -0.5 });
        for (0..4) |i| {
            const sign: f64 = if (i & 1 == 0) 1 else -1;
            const z = -sign * 0.5;
            const y = number(i + 1) * 2.14;
            w.add(.{ -sign * 1.2, y - 2.14, z });
            w.add(.{ sign * 1.2, y, z });
            w.add(.{ sign * 1.7, y, z });
            if (i < 3) w.add(.{ sign * 1.7, y, -z });
        }
    }

    pub fn passage(w: *Way, hut: Frame) void {
        const near = hut.world(.{ 0, -2.60, -2.08 });
        const far = w.frame.world(.{ 0, -2.60, -2.68 });
        const lead = hut.world(.{ 0, -2.60, -3.68 });
        const tail = w.frame.world(.{ 0, -2.60, -4.28 });
        w.push(hut.world(.{ 0, 0.03, 2.45 }));
        w.push(hut.world(.{ 0, 0.15, 1.15 }));
        w.push(hut.world(.{ 0, 0.15, 1.0 }));
        w.push(near);

        // Leave both stairs straight. When a door faces away from the other
        // end, step aside before doubling back so we miss the stair shaft.
        var plan: [6]Point = undefined;
        plan[0] = near;
        plan[1] = lead;
        var n: usize = 2;
        if (jog(near, lead, tail)) |turn| {
            plan[n] = turn;
            n += 1;
        }
        if (jog(far, tail, plan[n - 1])) |turn| {
            plan[n] = turn;
            n += 1;
        }
        plan[n] = tail;
        plan[n + 1] = far;
        n += 2;

        // Cross sections at each corner and every 1.5 metres. Reserve room
        // for all remaining corners on imported maps with larger cells.
        var first: usize = undefined;
        var last: usize = undefined;
        for (1..n) |k| {
            const a = plan[k - 1];
            const b = plan[k];
            const left = w.points.len - w.size - (n - 1 - k) - 2;
            const steps: usize = @intFromFloat(@min(number(left), @max(1, @ceil(gap(a, b) / 1.5))));
            for (1..steps + 1) |j| w.push(mix(a, b, number(j) / number(steps)));
            if (k == 1) first = w.size - 1;
            if (k == n - 2) last = w.size - 1;
        }
        const m = &park.world.get().map;
        // The approaches need level landings. Lower the floor below ponds
        // and spread each dip along the ramp instead of following the bank.
        if (last > first + 1) {
            for (first + 1..last) |i| {
                const p = &w.points[i];
                const t = number(i - first) / number(last - first);
                p[1] = @min(std.math.lerp(near[1], far[1], t), m.heightAt(p[0], p[2]) - 2.9);
                p[1] = @min(p[1], w.points[i - 1][1] + 0.3 * gap(p.*, w.points[i - 1]));
            }
            var i = last;
            while (i > first + 1) {
                i -= 1;
                const p = &w.points[i];
                p[1] = @min(p[1], w.points[i + 1][1] + 0.3 * gap(p.*, w.points[i + 1]));
            }
            for (first + 1..w.size) |j| w.lengths[j] = w.lengths[j - 1] + length(w.points[j] - w.points[j - 1]);
            w.total = w.lengths[w.size - 1];
        }
        w.add(.{ 0, 0.16, 0.40 });
        w.add(.{ 0, 0.16, 0.72 });
    }

    fn gap(a: Point, b: Point) f64 {
        const d = a - b;
        return @sqrt(d[0] * d[0] + d[2] * d[2]);
    }

    fn jog(foot: Point, lead: Point, other: Point) ?Point {
        const dir = (lead - foot) / @as(Point, @splat(1.6));
        const to = other - lead;
        if (dir[0] * to[0] + dir[2] * to[2] >= -0.3 * gap(other, lead)) return null;
        const side = Point{ -dir[2], 0, dir[0] };
        const sign: f64 = if (side[0] * to[0] + side[2] * to[2] >= 0) 1 else -1;
        return lead + side * @as(Point, @splat(2.6 * sign));
    }

    pub fn canStand(w: *const Way, world: Point) bool {
        const p = w.frame.local(world);
        return switch (w.kind) {
            .viewing => @abs(p[0]) <= 0.65 and @abs(p[2] + 0.37) <= 0.30,
            .tower, .lookout => @abs(p[0]) <= 2.06 and @abs(p[2]) <= 2.07 and !(p[0] >= -1.2 and p[2] >= -0.27 and p[2] <= 1.27),
            .dome => p[0] * p[0] + p[2] * p[2] <= 2.15 * 2.15 and !(@abs(p[0]) < 0.82 and p[2] < 0.42),
            else => false,
        };
    }

    pub fn rail(w: *const Way, seat: usize) Pose {
        const y = level(w.kind).?;
        var p: Point = .{ 0, y, 0 };
        var yaw: f64 = pi;
        switch (w.kind) {
            .viewing => {
                const xs = [_]f64{ -0.2, 0.2, -0.6, 0.6, -0.42, 0.42 };
                p = .{ xs[seat % 6], y, if (seat % 6 < 4) -0.67 else -0.12 };
            },
            .tower, .lookout => {
                const i = seat % 23;
                if (i < 7) {
                    p = .{ (number(i) - 3) * 0.68, y, -2.06 };
                } else if (i < 14) {
                    p = .{ (number(i) - 10) * 0.68, y, 2.06 };
                    yaw = 0;
                } else if (i < 19) {
                    p = .{ -2.05, y, (number(i) - 16) * 0.68 };
                    yaw = -pi / 2;
                } else {
                    p = .{ 2.05, y, -1.75 + 0.36 * number(i - 19) };
                    yaw = pi / 2;
                }
            },
            .dome => {
                const i = seat % 17;
                yaw = (number(i) - 8) * pi / 10;
                p = .{ @sin(yaw) * 2.1, y, @cos(yaw) * 2.1 };
            },
            else => unreachable,
        }
        return .{ .pos = w.frame.world(p), .yaw = w.frame.bearing(yaw) };
    }

    fn duration(w: *const Way) u64 {
        return @intFromFloat(@ceil(@min(30, w.total / pace) * HZ));
    }
};

pub fn route(s: *const Simulation, lot: u32) ?Way {
    const e = s.buildings.get(lot) orelse return null;
    const data = s.catalog.?.data();
    const k = e.definition(data).kind;
    const deck = if (k == .dome_entrance) s.buildings.get(e.pair) orelse return null else e;
    const kind = deck.definition(data).kind;
    if (level(kind) == null or deck.ready > s.time.tick or deck.broken or e.ready > s.time.tick or e.broken) return null;
    var w = Way{ .frame = Frame.init(s, deck), .kind = kind };
    switch (kind) {
        .tower, .lookout => {
            var side: Point = .{ 0, 0, 1 };
            const cell = @import("construction.zig").door(e, data, s.time.tick);
            const m = &park.world.get().map;
            if (cell >= 0) {
                const v = m.cellCenter(@mod(cell, m.n), @divTrunc(cell, m.n));
                const l = w.frame.local(.{ v.x, v.y, v.z });
                side = if (@abs(l[0]) > @abs(l[2])) .{ std.math.sign(l[0]), 0, 0 } else .{ 0, 0, std.math.sign(l[2]) };
            }
            w.tower(side);
        },
        .viewing => {
            w.add(.{ 0, 0, 1.3 });
            w.add(.{ 0, 0.05, 0.98 });
            w.add(.{ 0, 1.86, 0.01 });
            w.add(.{ 0, 1.86, -0.09 });
        },
        .dome => {
            const hut = if (k == .dome_entrance) e else s.buildings.get(deck.pair) orelse return null;
            if (hut.ready > s.time.tick or hut.broken) return null;
            w.passage(Frame.init(s, hut));
        },
        else => unreachable,
    }
    return w;
}

pub fn visitTicks(s: *const Simulation, lot: u32, seconds: f64, size: u8) u64 {
    const stay: u64 = @intFromFloat(@ceil(seconds * HZ));
    var w = route(s, lot) orelse return stay;
    return stay + 2 * (w.duration() + (size -| 1) * spacing);
}

fn stayTicks(s: *const Simulation, lot: u32) u64 {
    const b = s.buildings.get(lot).?.definition(s.catalog.?.data());
    const seconds: f64 = if (b.view) |v| v.time else 10;
    return @intFromFloat(@ceil(seconds * HZ));
}

pub fn watching(s: *const Simulation, p: *const Party) bool {
    var w = route(s, p.goal.lot) orelse return true;
    const left = p.due -| s.time.tick;
    const walk = w.duration() + (p.size -| 1) * spacing;
    return left > walk and left <= walk + stayTicks(s, p.goal.lot);
}

pub fn pose(s: *const Simulation, p: *const Party, seat: usize, member: usize) ?Pose {
    var w = route(s, p.goal.lot) orelse return null;
    const flight = w.duration();
    const walk = flight + (p.size -| 1) * spacing;
    const left = p.due -| s.time.tick;
    const stay = stayTicks(s, p.goal.lot);
    const elapsed = (2 * walk + stay) -| left;
    const up = elapsed -| (member * spacing);
    const down = left -| ((p.size - 1 - member) * spacing);
    if (up < flight) return w.sample(w.total * number(up) / number(flight), false);
    if (down < flight) return w.sample(w.total * number(down) / number(flight), true);
    return w.rail(seat);
}

test "a rotated tower has four flights, a safe landing and accessible rail" {
    const t = std.testing;
    var w = Way{ .frame = .{ .origin = .{ 6, 2, 3 }, .turns = 1 }, .kind = .tower };
    w.tower(.{ 0, 0, 1 });
    try t.expect(w.total > 20 and w.total < 28);
    try t.expect(w.canStand(w.sample(w.total, false).pos));
    try t.expectApproxEqAbs(@as(f64, 10.56), w.rail(2).pos[1], 0.001);
    for (0..23) |i| try t.expect(w.canStand(w.rail(i).pos));
    try t.expectApproxEqAbs(@as(f64, 9.3), w.sample(0, true).pos[0], 0.001);
}
