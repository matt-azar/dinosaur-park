//! Somewhere to stand that no other dinosaur has (Matt, 2026-12-23:
//! "Dinosaurs in packs/herds often stay unrealistically close to each
//! other"). A place counts as taken by whoever stands there and by whoever
//! is on the way there. It is a preference: with nowhere else to go, an
//! animal takes the place it was after.
const std = @import("std");
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const Batch = @import("dinos.zig").DinoBatch;
const Routine = @import("behavior.zig").Routine;

/// Between two bodies, in meters.
const gap = 1.0;
/// How much of a tail others stay clear of. The thin end moves out of the way.
const tail = 0.6;
/// How far around a place it looks for a free one, in cells.
const search = 5;
/// Any place clear of necks and tails comes before one that is not.
const cramped = 1000.0;
/// No two bodies reach farther than this toward each other, in meters.
const farthest = 20.0;

/// How far a body reaches from its middle, whichever way it comes to stand:
/// halfway between its length and its width.
fn extent(b: *const Batch, i: usize) f64 {
    const d = b.kernel.dinoRow(i);
    if (d.trunk_front <= 0) return d.girth;
    return 0.5 * (0.5 * (d.trunk_front + d.trunk_back) + b.plans[i].growth.flank(d));
}

/// Clear of the trunk only, or of the neck and tail as well.
const Room = enum(u1) { trunk, all };

/// A circle for one on its way, since it can come to stand any way round.
/// One that stands there takes up its own length and width, with half its
/// neck and most of its tail.
const Spot = struct {
    x: f64,
    z: f64,
    room: f64,
    along: [2]f64 = .{ 0, 1 },
    /// Its trunk, and then with neck and tail.
    front: [2]f64 = .{ 0, 0 },
    back: [2]f64 = .{ 0, 0 },

    fn covers(s: Spot, x: f64, z: f64, how: Room) bool {
        const w = @backingInt(how);
        const dx = x - s.x;
        const dz = z - s.z;
        const ahead = dx * s.along[0] + dz * s.along[1];
        return an.hyp(ahead - std.math.clamp(ahead, -s.back[w], s.front[w]), dx * s.along[1] - dz * s.along[0]) < s.room;
    }
};

/// The places taken near a point.
const Taken = struct {
    list: [96]Spot = undefined,
    n: usize = 0,

    /// Those that could reach a point within `reach` meters of this one.
    fn around(r: *const Routine, x: f64, z: f64, within: f64, skip: ?usize) Taken {
        const b = r.turn.batch;
        const mine = extent(b, r.id) + gap;
        var t: Taken = .{};
        const reach = within + farthest;
        // Those on their way here are still some way off.
        var it = b.kernel.index.near(x, z, reach + 10);
        while (it.next()) |e| {
            if (e.kind() != sp.DINO or e.row() == r.id or e.flags & (sp.DEAD | sp.CARRIED | sp.GONE) != 0) continue;
            const i = e.row();
            const p = &b.plans[i];
            if (p.wild.airborne or (skip != null and skip.? == i)) continue;
            const d = b.kernel.dinoRow(i);
            var at = park.map.Point{ .x = d.x, .y = 0, .z = d.z };
            if (!p.route.empty()) {
                const last = p.route.get(p.route.left() - 1);
                at = .{ .x = last.x, .y = 0, .z = last.z };
            }
            if (an.hyp(at.x - x, at.z - z) >= reach) continue;
            t.list[t.n] = .{ .x = at.x, .z = at.z, .room = mine + extent(b, i) };
            if (p.route.empty()) {
                const flank = p.growth.flank(d);
                const s = &t.list[t.n];
                s.room = mine + flank;
                s.along = .{ @sin(d.heading), @cos(d.heading) };
                for (&s.front, [_]f64{ d.trunk_front, 0.5 * (d.trunk_front + d.head_front) }) |*to, from| to.* = @max(0, from - flank);
                for (&s.back, [_]f64{ d.trunk_back, @max(d.trunk_back, tail * d.tail_back) }) |*to, from| to.* = @max(0, from - flank);
            }
            t.n += 1;
            if (t.n == t.list.len) break;
        }
        return t;
    }

    fn has(t: *const Taken, x: f64, z: f64, how: Room) bool {
        for (t.list[0..t.n]) |s| {
            if (s.covers(x, z, how)) return true;
        }
        return false;
    }
};

/// Whether another dinosaur stands at a place or is about to. `skip` is the
/// row of one that does not count.
pub fn taken(r: *const Routine, x: f64, z: f64, skip: ?usize) bool {
    return Taken.around(r, x, z, 0, skip).has(x, z, .trunk);
}

/// `goal`, or the free cell nearest to it if it is taken. A grazer's has
/// grass that it has not just cropped.
pub fn near(r: *Routine, goal: i32, what: enum { stand, graze }) i32 {
    const at = r.center(goal);
    const t = Taken.around(r, at.x, at.z, search * r.g.cell(), null);
    if (!t.has(at.x, at.z, .all)) return goal;
    const m = r.g.m;
    const n = r.g.n();
    const cx = @rem(goal, n);
    const cz = @divTrunc(goal, n);
    var best = goal;
    var least = std.math.inf(f64);
    var dz: i32 = -search;
    while (dz <= search) : (dz += 1) {
        var dx: i32 = -search;
        while (dx <= search) : (dx += 1) {
            const x = cx + dx;
            const z = cz + dz;
            const far: f64 = @floatFromInt(dx * dx + dz * dz);
            if (far > search * search or m.regionOf(x, z) != r.region or !r.g.walkable(x, z)) continue;
            const id: i32 = @intCast(m.index(x, z));
            const c = r.center(id);
            // Of two as near, the one it reaches first.
            var cost = far + 0.02 * an.hyp(c.x - r.d.x, c.z - r.d.z);
            if (cost >= least) continue;
            // In a small exhibit a place beside a tail has to do.
            if (t.has(c.x, c.z, .all)) cost += cramped;
            if (cost >= least or (cost >= cramped and t.has(c.x, c.z, .trunk)) or r.refuses(id) or r.stance(id) != .forward) continue;
            if (what == .graze and !r.grazes(id)) continue;
            least = cost;
            best = id;
        }
    }
    return best;
}

test "a walker goes round one that stands in its way, and picks a place beside it to rest" {
    const t = std.testing;
    const fixture = @import("behavior_test.zig");
    const ai = @import("behavior.zig");
    defer park.world.shutdown();
    const width = 32;
    const m = try fixture.habitat(width);
    var b = try Batch.empty(&.{});
    defer b.deinit();
    var ids: [2]usize = undefined;
    for (&ids, [_]f64{ 17, 33 }, 0..) |*id, x, i| {
        var d = park.animals.defaultDino();
        d.x = x;
        d.z = 33;
        d.number = @floatFromInt(i + 1);
        d.walk = 2;
        d.run = 6;
        d.girth = 1.2;
        d.trunk_front = 2;
        d.trunk_back = 2;
        d.trunk_half = 0.75;
        // The one in the way stands across it.
        d.heading = if (i == 0) 0.5 * std.math.pi else 0;
        d.state = @floatFromInt(@backingInt(ai.State.doze));
        // Drawn 2.8 m wide, more than the 1.5 m that goes through a gate.
        id.* = try b.add(d, .{ .timer = 1e5, .think = 1e5, .growth = .{ .girth = 1.2, .body = .{ 2, 2, 1.4, 0, 0, 0, 0, 0, 0 } } });
    }
    const walker, const sleeper = ids;
    b.begin(0, 1.0 / 15.0);
    var turn = ai.Turn{ .batch = &b };
    var r = Routine.init(&turn, walker, b.kernel.dino_region.items[walker], 1);
    const o = b.kernel.dinoRow(sleeper);
    const under: i32 = @intCast(m.index(m.cellOf(o.x, o.z).x, m.cellOf(o.x, o.z).z));
    try t.expect(taken(&r, o.x, o.z, null) and !taken(&r, o.x, o.z, sleeper));
    const beside = near(&r, under, .stand);
    const c = r.center(beside);
    try t.expect(beside != under and an.hyp(c.x - o.x, c.z - o.z) > 3.5 and an.hyp(c.x - o.x, c.z - o.z) < 9);
    const free: i32 = 5 * width + 5;
    try t.expectEqual(free, near(&r, free, .stand));

    // Straight through it to the far side.
    try t.expect(try r.routeTo(16 * width + 25, .to_rest));
    const d = b.kernel.dinoRow(walker);
    var ticks: usize = 0;
    while (d.x < 46 and ticks < 15 * 40) : (ticks += 1) {
        b.begin(ticks + 1, 1.0 / 15.0);
        b.go(walker, 0);
        _ = try b.finishMove(1.0 / 15.0);
        // The trunks at their drawn widths never meet.
        const spacing = park.animals.spacing;
        var one: spacing.Snapshot = .{};
        var two: spacing.Snapshot = .{};
        one.update(d, d.heading, 1.4);
        two.update(o, o.heading, 1.4);
        if (spacing.contact(one.trunk, two.trunk, d.x - o.x, d.z - o.z, 0)) |hit| try t.expect(hit.depth < 0.15);
    }
    try t.expect(d.x >= 46);
    try t.expectEqual(33, o.x);
}
