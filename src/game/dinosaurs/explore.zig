//! What a band has found out about a reserve, and how it finds out more
//! (Matt, 2026-12-23: "No free knowledge. Animals know only the water they or
//! their herd have found" and "make animals explore more often, especially
//! carnivores").
//!
//! Every few seconds an animal takes in the ground round it. Water it can
//! smell and ground it has been over go into its band's memory
//! (`memory.zig`), and it drinks only at water that is near or remembered
//! (`Aware`). One that knows of none looks for some on ground its band has
//! not seen, low ground first. A band new to the island knows the nearest
//! water. In a park everything lies inside the exhibit's fence, so nothing
//! here applies.
const std = @import("std");
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const Batch = @import("dinos.zig").DinoBatch;
const Routine = @import("behavior.zig").Routine;
const memory = @import("memory.zig");
const risk = @import("risk.zig");
const hz = @import("../../integration/clock.zig").HZ;

/// How far off an animal smells water, in meters.
pub const sense_m = 60.0;
/// How often it takes in the ground round it, in seconds.
const look_s = 8;
/// Places on one shore, and places it has been to, are this far apart.
const shore_m = risk.known_reach;
const ground_m = 40.0;
/// Ground this far from any the band has been to is all new to it.
const new_m = 120.0;
/// Nearer than this it has seen it all.
const seen_m = 55.0;
/// From this need on, one that knows of no water goes looking.
const search_from = 0.2;

/// Takes in the ground round the animals whose turn it is.
pub fn survey(b: *Batch, tick: u64) !void {
    const k = b.kernel;
    if (!k.env.reserve or b.ecology.species.len == 0) return;
    const g = an.Ground.now();
    for (k.d_live, 0..) |live, i| {
        if (live == 0 or !turn(k.dinoRow(i).number, tick)) continue;
        const d = k.dinoRow(i);
        if (d.has(sp.DEAD | sp.CARRIED | sp.GONE)) continue;
        lookAround(b, g, memory.dinosaur(b, i) orelse continue, d.x, d.z);
    }
    for (k.s_live, 0..) |live, i| {
        if (live == 0 or !turn(k.stockRow(i).number, tick)) continue;
        const a = k.stockRow(i);
        if (a.has(an.SF.SF_DEAD | an.SF.SF_GONE)) continue;
        lookAround(b, g, memory.livestock(a) orelse continue, a.x, a.z);
    }
}

fn turn(number: f64, tick: u64) bool {
    return (@as(u64, @intFromFloat(number)) *% 7 + tick) % (look_s * hz) == 0;
}

fn lookAround(b: *Batch, g: an.Ground, who: memory.Who, x: f64, z: f64) void {
    const tick = park.world.get().tick;
    const c = g.m.cellOf(x, z);
    if (!g.m.inBounds(c.x, c.z)) return;
    var been = false;
    for (memory.of(b, who)) |*p| {
        if (p.kind != .scouted) continue;
        been = true;
        // Another of the band has just looked from here.
        if (tick -| p.tick < 2 * look_s * hz and an.hyp(p.x - x, p.z - z) < 12) return;
    }
    const region = g.m.regionOf(c.x, c.z);
    if (region < 0) {
        // A swimmer knows the water it is in.
        if (g.m.isFresh(c.x, c.z)) memory.sight(b, who, .sighted, x, z, shore_m);
    } else if (g.m.regionInfo(region)) |info| {
        if (!been and !knows(b, who)) {
            const bank = b.kernel.bank(.{ .x = x, .z = z, .region = region });
            if (bank >= 0) note(b, g, who, bank);
        }
        shore(b, g, who, region, info.fresh, x, z);
    }
    memory.sight(b, who, .scouted, x, z, ground_m);
}

fn note(b: *Batch, g: an.Ground, who: memory.Who, cell: i64) void {
    const at = g.m.cellCenter(@rem(cell, g.n()), @divTrunc(cell, g.n()));
    memory.sight(b, who, .sighted, at.x, at.z, shore_m);
}

/// Notes the nearest shore in reach of its nose, and forgets remembered
/// water that has gone.
fn shore(b: *Batch, g: an.Ground, who: memory.Who, region: i32, banks: []const i32, x: f64, z: f64) void {
    var near: [memory.waters]memory.Place = undefined;
    var there: [memory.waters]bool = @splat(false);
    var count: usize = 0;
    for (memory.of(b, who)) |p| {
        if (!p.wet() or an.hyp(p.x - x, p.z - z) > sense_m) continue;
        // Its own land, or a shore that the lake has risen over. The other
        // bank of a river is not for it to judge.
        const on = g.regionOf(p.x, p.z);
        if (on >= 0 and on != region) continue;
        near[count] = p;
        count += 1;
    }
    const n = g.n();
    var best: i32 = -1;
    var gap: f64 = sense_m * sense_m;
    const far = (sense_m + shore_m) * (sense_m + shore_m);
    for (banks) |cell| {
        const cx = g.center(@rem(cell, n));
        const cz = g.center(@divTrunc(cell, n));
        const d2 = (cx - x) * (cx - x) + (cz - z) * (cz - z);
        if (d2 > far) continue;
        if (d2 < gap) {
            gap = d2;
            best = cell;
        }
        for (near[0..count], there[0..count]) |*p, *found| {
            if (!found.*) found.* = an.hyp(p.x - cx, p.z - cz) < shore_m;
        }
    }
    for (near[0..count], there[0..count]) |*p, found| if (!found) memory.drop(b, p);
    if (best >= 0) note(b, g, who, best);
}

fn knows(b: *const Batch, who: ?memory.Who) bool {
    for (memory.of(b, who)) |*p| if (p.wet()) return true;
    return false;
}

/// Whether a band that has looked round here remembers no water on this
/// land. A place on no land is a shore the lake has risen over.
pub fn lost(b: *const Batch, g: an.Ground, who: ?memory.Who, region: i32) bool {
    if (!b.kernel.env.reserve) return false;
    var been = false;
    for (memory.of(b, who)) |*p| {
        if (p.wet()) {
            const on = g.regionOf(p.x, p.z);
            if (on < 0 or on == region) return false;
        } else been = been or p.kind == .scouted;
    }
    return been;
}

/// The banks an animal can choose among: round it and round the water its
/// band remembers.
pub const Aware = struct {
    buf: [memory.waters + 2]an.Danger = undefined,
    n: usize = 0,
    /// It has yet to look round for the first time, or is in a park.
    all: bool = false,

    pub fn of(b: *const Batch, who: ?memory.Who, x: f64, z: f64) Aware {
        var aware: Aware = .{ .all = true };
        if (!b.kernel.env.reserve) return aware;
        aware.add(x, z, sense_m);
        for (memory.of(b, who)) |*p| {
            if (p.kind == .scouted) aware.all = false;
            if (p.wet()) aware.add(p.x, p.z, risk.known_reach);
        }
        return aware;
    }

    pub fn add(self: *Aware, x: f64, z: f64, reach: f64) void {
        self.buf[self.n] = .{ .x = x, .z = z, .reach = reach, .cost = 0 };
        self.n += 1;
    }

    pub fn slice(self: *const Aware) ?[]const an.Danger {
        return if (self.all) null else self.buf[0..self.n];
    }

    pub fn has(self: *const Aware, x: f64, z: f64) bool {
        if (self.all) return true;
        for (self.buf[0..self.n]) |*p| if (an.hyp(p.x - x, p.z - z) < p.reach) return true;
        return false;
    }
};

/// How new the ground at (x, z) is to a band, in meters up to `new_m`. What
/// it saw days ago is worth another look.
pub fn novelty(b: *const Batch, who: ?memory.Who, x: f64, z: f64) f64 {
    const tick = park.world.get().tick;
    var least: f64 = new_m;
    for (memory.of(b, who)) |*p| {
        if (p.kind == .scouted) least = @min(least, an.hyp(p.x - x, p.z - z) + new_m * (1 - p.now(tick)));
    }
    return least;
}

pub const Quest = struct {
    /// How far off it looks for a goal, in cells.
    least: f64,
    most: f64,
    /// It is after water, which lies low.
    water: bool = false,
    /// It has to go somewhere, new or not.
    must: bool = false,
};

/// Ground a band has not seen, some way off (x, z).
pub fn pick(b: *const Batch, g: an.Ground, who: ?memory.Who, region: i32, x: f64, z: f64, quest: Quest, rng: *park.rng.Rng) ?i32 {
    const y = g.m.groundY(x, z);
    var best: ?i32 = null;
    var top = -std.math.inf(f64);
    for (0..16) |_| {
        const angle = rng.range(0, std.math.tau);
        const far = rng.range(quest.least, quest.most) * g.cell();
        const c = g.m.cellOf(x + @cos(angle) * far, z + @sin(angle) * far);
        if (g.m.regionOf(c.x, c.z) != region or !g.m.isWalkable(c.x, c.z)) continue;
        const at = g.m.cellCenter(c.x, c.z);
        const fresh = novelty(b, who, at.x, at.z);
        if (!quest.must and fresh < seen_m) continue;
        var score = 10 * fresh / new_m - 6 * risk.dread(b, who, at.x, at.z) + rng.range(0, 2);
        if (quest.water) score += std.math.clamp(0.5 * (y - at.y), -5, 5);
        if (score <= top) continue;
        top = score;
        best = @intCast(g.m.index(c.x, c.z));
    }
    return best;
}

/// How often a band sends one of its own to look round, as the chance at
/// each idle moment of one member. There are about 50 of those in a day.
const scout_herd = 0.02;
const scout_hunter = 0.04;

/// One with nothing to do goes for a look at ground its band has not seen,
/// and comes back. A band that knows no second water sends more, and one
/// whose water is failing more still. The curious go most. So a herd held by a
/// clutch learns the land too. Goats and pigs go only as a herd, because one
/// alone is easy prey (`trek.outing`).
pub fn scout(r: *Routine) !bool {
    const b = r.turn.batch;
    const d = r.d;
    const w = &r.plan.wild;
    if (!b.kernel.env.reserve or b.ecology.species.len == 0 or r.region < 0 or r.turn.searches == 0) return false;
    const species = &b.ecology.species[w.species];
    if (species.aquatic or species.flies or d.growth < 0.8 or @max(d.hunger, d.thirst) > 0.5 or r.plan.fatigue > 0.5 or
        @import("habits.zig").nightRest(r) or @import("brood.zig").needed(r)) return false;
    const who = memory.dinosaur(b, r.id);
    if (memory.single(b, who, .bound) != null) return false;
    var chance: f64 = if (d.has(sp.CARNIVORE)) scout_hunter else scout_herd;
    if (w.temperament(d.number) == .curious) chance *= 2;
    if (sources(b, who) < 2) chance *= 3;
    // Their water is failing.
    if (@import("trek.zig").supply(b, who) < @import("trek.zig").dry) chance *= 3;
    if (r.rng.float() >= chance / @as(f64, @floatFromInt(@max(1, w.group_size)))) return false;
    const goal = pick(b, r.g, who, r.region, d.x, d.z, .{ .least = 25, .most = 55 }, &r.rng) orelse return false;
    if (!try r.routeTo(goal, .patrol)) return false;
    d.prowl_t = 60;
    return true;
}

/// How many waters a band knows, those on one shore as one.
pub fn sources(b: *const Batch, who: ?memory.Who) usize {
    const all = memory.of(b, who);
    var n: usize = 0;
    for (all, 0..) |*p, i| {
        if (!p.wet()) continue;
        n += @intFromBool(for (all[0..i]) |*q| {
            if (q.wet() and an.hyp(p.x - q.x, p.z - q.z) < 2 * shore_m) break false;
        } else true);
    }
    return n;
}

/// The members of a band look the same way for a while, so that they search
/// together.
fn together(who: ?memory.Who, tick: u64, salt: u64) park.rng.Rng {
    const w = who orelse memory.Who{ .species = 0, .band = 0 };
    return park.rng.at(park.world.get().seed, w.band, tick / (60 * hz), salt + w.species);
}

/// One that needs a drink and knows of none sets out to find some.
pub fn forWater(r: *Routine, need: f64) !bool {
    const b = r.turn.batch;
    const d = r.d;
    if (!b.kernel.env.reserve or need < search_from or r.region < 0) return false;
    if (@import("behavior.zig").state(d) == .patrol and d.prowl_t > 0 and !r.plan.route.empty()) return true;
    const w = &r.plan.wild;
    const who = memory.dinosaur(b, r.id);
    var rng = together(who, park.world.get().tick, 0x7365656b);
    const herd = w.group_size > 1 and an.hyp(w.center_x - d.x, w.center_z - d.z) < 40;
    for (0..3) |_| {
        if (r.turn.searches == 0) break;
        const goal = pick(b, r.g, who, r.region, if (herd) w.center_x else d.x, if (herd) w.center_z else d.z, .{ .least = 20, .most = 50, .water = true, .must = true }, &rng) orelse break;
        if (!try r.routeTo(@import("elbow_room.zig").near(r, goal, .stand), .patrol)) continue;
        d.prowl_t = 60;
        return true;
    }
    return false;
}

/// The same for the leader of a herd of goats or pigs, or one that is badly
/// off.
pub fn stockForWater(b: *const Batch, a: *const an.Stock, tick: u64) ?park.map.Point {
    const g = an.Ground.now();
    const who = memory.livestock(a);
    var rng = together(who, tick, 0x7365656b);
    const goal = pick(b, g, who, @intFromFloat(a.region), a.x, a.z, .{ .least = 20, .most = 50, .water = true, .must = true }, &rng) orelse return null;
    return g.m.cellCenter(@rem(goal, g.n()), @divTrunc(goal, g.n()));
}

test {
    _ = @import("explore_test.zig");
}
