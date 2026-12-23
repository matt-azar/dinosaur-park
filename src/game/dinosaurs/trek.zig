//! Herds follow the seasons in a reserve (Matt, 2026-12-23). In the dry
//! season ponds dry up and grass eaten off stays bare. A herd whose ground
//! fails it walks together to a better place, by a lake that lasts if the
//! lakes are low. Hunters left without prey go and wait at such lakes too. When the rains have brought back the grass and water at home, the
//! herd returns, or it stays if the new ground is as good.
//!
//! Only the state of the land counts, never the date. The band's ground
//! (`territory.zig`) moves ahead of it one leg at a time and waits until
//! most have caught up. Where it is bound and the home it left are places in
//! its memory (`memory.zig`), so they are saved with it.
const std = @import("std");
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const Map = park.map.Map;
const Batch = @import("dinos.zig").DinoBatch;
const Band = @import("ecology.zig").Band;
const Routine = @import("behavior.zig").Routine;
const Rng = park.rng.Rng;
const land = @import("../../world/land.zig");
const lakes = @import("../../world/lakes.zig");
const niche = @import("../wildlife/niche.zig");
const plants = @import("../wildlife/wild_plants.zig");
const memory = @import("memory.zig");
const risk = @import("risk.zig");
const territory = @import("territory.zig");
const habits = @import("habits.zig");
const hz = @import("../../integration/clock.zig").HZ;

/// How near its ground a herd wants water, in cells.
pub const water_reach = 38;
/// Cells it goes in one leg, about 50 m.
const leg = 25;
/// The share of the band that has to be there before it goes on, and how
/// long it waits for them by day, in seconds. The herd beds down at night.
const together = 0.6;
const wait_s = 360;
/// Below these a herd looks for other ground across the island.
const bare = 0.3;
const dry = 0.35;
/// What its home has to offer again before it goes back.
const recovered = 0.5;
const refilled = 0.45;
/// All the food a herd needs of a place.
const plenty = 0.5;
/// How much better a far place has to be than its own, on the scale of
/// `score`, or it would wander between two that are alike.
const margin = 3;
/// Up to this hunger and thirst the journey comes first.
const keep_up = 0.6;
/// Nearer than this is no journey, in cells.
const near = 25;

/// What a place offers a herd, 0 to 1 each.
pub const Worth = struct {
    food: f64,
    water: f64,

    fn failing(w: Worth) bool {
        return w.food < bare or w.water < dry;
    }
};

pub fn worth(b: *Batch, g: an.Ground, lead: usize, region: i32, x: i32, z: i32) Worth {
    const browse = b.plans[lead].wild.kind.profile().browse;
    var food: f64 = 0;
    if (browse < 1) food += (1 - browse) * grass(b, g, region, x, z);
    if (browse > 0) food += browse * leaves(b, g, region, x, z);
    return .{ .food = food, .water = water(g.m, region, x, z) };
}

/// The grass round a place, where the herd would graze.
fn grass(b: *Batch, g: an.Ground, region: i32, x: i32, z: i32) f64 {
    var sum: f64 = 0;
    var count: f64 = 0;
    for ([_]i32{ -14, -7, 0, 7, 14 }) |dz| for ([_]i32{ -14, -7, 0, 7, 14 }) |dx| {
        if (g.regionAt(x + dx, z + dz) != region) continue;
        sum += b.kernel.grass().at(g, x + dx, z + dz);
        count += 1;
    };
    return if (count == 0) 0 else sum / count;
}

/// Leaves round a place. This many leafy trees feed a herd.
const enough_trees = 12.0;
fn leaves(b: *const Batch, g: an.Ground, region: i32, x: i32, z: i32) f64 {
    var sum: f64 = 0;
    var cz = z - 14;
    while (cz <= z + 14) : (cz += 1) {
        var cx = x - 14;
        while (cx <= x + 14) : (cx += 1) {
            if (g.regionAt(cx, cz) != region or g.m.treeAt(cx, cz) == 0) continue;
            const row = plants.now(b, @intCast(g.m.index(cx, cz)));
            if (row.alive()) sum += row.leaves;
        }
        if (sum >= enough_trees) return 1;
    }
    return sum / enough_trees;
}

/// Lakes this far below their full shore make every herd think of the
/// drought, in meters. In the rains they stand higher.
const drought_m = 0.5;
/// What ground out of reach of water is worth while the lakes are full. A
/// herd in the rains can graze far out and walk to drink.
const far_out = 0.6;

/// The fresh water within reach of a place. While the lakes are full a pond
/// is as good as a lake. The lower they stand, the more it counts how much
/// of it will last.
pub fn water(m: *Map, region: i32, x: i32, z: i32) f64 {
    const shore = (m.regionInfo(region) orelse return 0).fresh;
    const low = std.math.clamp(m.lake_drop / drought_m, 0, 1);
    var last: ?f64 = null;
    const count = @min(256, shore.len);
    for (0..count) |j| {
        const c = shore[j * shore.len / count];
        const dx = @rem(c, m.n) - x;
        const dz = @divTrunc(c, m.n) - z;
        if (dx * dx + dz * dz > water_reach * water_reach) continue;
        if (low == 0) return 1;
        last = @max(last orelse 0, lakes.lasting(m, c));
    }
    // A small pond can slip between the samples of a long shore.
    if (last == null and land.waterWithin(m, x, z, water_reach, false) < water_reach) last = 0;
    return if (last) |share| 1 - low * (1 - share) else far_out * (1 - low);
}

fn cellAt(g: an.Ground, p: *const memory.Place) i32 {
    const c = g.m.cellOf(p.x, p.z);
    return if (g.m.inBounds(c.x, c.z)) @intCast(g.m.index(c.x, c.z)) else -1;
}

fn cells(g: an.Ground, a: i32, b: i32) f64 {
    const dx: f64 = @floatFromInt(@rem(a, g.n()) - @rem(b, g.n()));
    const dz: f64 = @floatFromInt(@divTrunc(a, g.n()) - @divTrunc(b, g.n()));
    return @sqrt(dx * dx + dz * dz);
}

/// Whether this band is on a journey. Its ground then stays where the next
/// leg ends.
pub fn follow(b: *Batch, g: an.Ground, band: *const Band, anchor: i32) !?i32 {
    const who = memory.dinosaur(b, band.lead.?) orelse return null;
    const bound = memory.single(b, who, .bound) orelse return null;
    const goal = cellAt(g, bound);
    // A clutch keeps the band where it is.
    if (!territory.valid(g, goal, band.region) or nesting(b, band)) {
        memory.forget(b, who, .bound);
        return null;
    }
    const tick = park.world.get().tick;
    if (habits.sleepsNow(b, &b.plans[band.lead.?])) {
        bound.tick = @max(bound.tick, tick -| wait_s * hz / 2);
        return anchor;
    }
    if (!gathered(b, g, band, anchor) and tick -| bound.tick < wait_s * hz) return anchor;
    if (anchor == goal) {
        memory.forget(b, who, .bound);
        if (memory.single(b, who, .home)) |home| if (cells(g, cellAt(g, home), goal) < near) memory.forget(b, who, .home);
        return anchor;
    }
    const path = try b.search.findWet(g.m, .dinosaur, anchor, goal, 1, .{});
    if (path.len == 0) {
        memory.forget(b, who, .bound);
        return null;
    }
    bound.tick = tick;
    return if (path.len <= leg + leg / 2) goal else path[leg];
}

fn nesting(b: *const Batch, band: *const Band) bool {
    const w = &b.plans[band.lead.?].wild;
    for (b.ecology.nests.items) |n| if (n.band == w.band and n.species == w.species) return true;
    return false;
}

fn gathered(b: *Batch, g: an.Ground, band: *const Band, anchor: i32) bool {
    const at = g.m.cellCenter(@rem(anchor, g.n()), @divTrunc(anchor, g.n()));
    const reach = @as(f64, @floatFromInt(territory.roams(b.plans[band.lead.?].wild.kind.profile()) + 5)) * g.cell();
    var there: f64 = 0;
    var i = band.first;
    while (i) |id| : (i = b.ecology.next.items[id]) {
        const d = b.kernel.dinoRow(id);
        if (an.hyp(d.x - at.x, d.z - at.z) <= reach) there += 1;
    }
    return there >= together * @as(f64, @floatFromInt(band.size));
}

/// Swimmers keep to their water (`wild_water.zig`) and flyers cross the
/// island anyway.
fn walks(b: *const Batch, i: usize) bool {
    const species = b.plans[i].wild.species;
    if (species >= b.ecology.species.len) return false;
    const def = &b.ecology.species[species];
    return !def.aquatic and !def.flies;
}

/// A herd whose ground no longer feeds or waters it sets out for the best
/// place it can find on the island, or back home when that has recovered.
pub fn migrate(b: *Batch, g: an.Ground, band: *const Band, anchor: i32, rng: *Rng) bool {
    const lead = band.lead.?;
    const who = memory.dinosaur(b, lead) orelse return false;
    if (!walks(b, lead) or nesting(b, band)) return false;
    const n = g.n();
    const here = worth(b, g, lead, band.region, @rem(anchor, n), @divTrunc(anchor, n));
    var left: i32 = -1;
    if (memory.single(b, who, .home)) |home| {
        left = cellAt(g, home);
        if (territory.valid(g, left, band.region) and cells(g, left, anchor) >= near) {
            const there = worth(b, g, lead, band.region, @rem(left, n), @divTrunc(left, n));
            if (there.food >= recovered and there.water >= refilled and
                (there.food > here.food + 0.1 or there.water > here.water + 0.1)) return depart(b, g, who, left);
        } else {
            memory.forget(b, who, .home);
            left = -1;
        }
    }
    if (!here.failing()) return false;
    const goal = search(b, g, band, anchor, score(b, g, band, anchor, anchor, false) + margin, false, rng) orelse return false;
    if (left < 0) {
        const at = g.m.cellCenter(@rem(anchor, n), @divTrunc(anchor, n));
        memory.set(b, who, .home, at.x, at.z);
    }
    return depart(b, g, who, goal);
}

/// Whether anything a hunter could eat lives within scent of its ground.
pub fn game(b: *Batch, g: an.Ground, anchor: i32) bool {
    const at = g.m.cellCenter(@rem(anchor, g.n()), @divTrunc(anchor, g.n()));
    const reach = @import("hunting_select.zig").scent_m;
    var around = b.kernel.index.near(at.x, at.z, reach);
    while (around.next()) |e| {
        if (e.flags & (sp.DEAD | sp.CARRIED | sp.GONE | sp.CARNIVORE) == 0 and (e.kind() == sp.DINO or e.kind() == sp.GOAT or e.kind() == sp.PIG) and
            an.hyp(e.x - at.x, e.z - at.z) < reach) return true;
    }
    return false;
}

/// Hunters whose prey has moved away go and wait where prey comes to
/// drink, away from others of their kind. Once there they stay, unless some
/// other water is clearly better.
pub fn ambush(b: *Batch, g: an.Ground, band: *const Band, anchor: i32, rng: *Rng) bool {
    const lead = band.lead.?;
    const who = memory.dinosaur(b, lead) orelse return false;
    if (!walks(b, lead) or nesting(b, band)) return false;
    return depart(b, g, who, search(b, g, band, anchor, score(b, g, band, anchor, anchor, true) + margin, true, rng) orelse return false);
}

fn depart(b: *Batch, g: an.Ground, who: memory.Who, goal: i32) bool {
    const at = g.m.cellCenter(@rem(goal, g.n()), @divTrunc(goal, g.n()));
    memory.set(b, who, .bound, at.x, at.z);
    // The first leg starts at once.
    memory.single(b, who, .bound).?.tick -|= wait_s * hz;
    return true;
}

fn score(b: *Batch, g: an.Ground, band: *const Band, from: i32, cell: i32, hunter: bool) f64 {
    const lead = band.lead.?;
    const x = @rem(cell, g.n());
    const z = @divTrunc(cell, g.n());
    const suited = niche.suit(g.m, .{ .dinosaur = b.plans[lead].wild.kind }, x, z);
    const room = territory.spacing(b, g, lead, x, z, hunter);
    if (hunter) return 10 * water(g.m, band.region, x, z) + 8 * suited + 0.3 * room - cells(g, from, cell) / 20;
    const w = worth(b, g, lead, band.region, x, z);
    const at = g.m.cellCenter(x, z);
    // Grass above `plenty` is no reason to walk, and a herd rather walks to
    // a distant drink than starves on a bare shore.
    return 10 * @min(1, w.food / plenty) + 6 * w.water + 4 * suited + room - cells(g, from, cell) / 30 -
        12 * risk.dread(b, memory.dinosaur(b, lead), at.x, at.z);
}

/// The best of some places across the island: by the waters the band
/// remembers, by other fresh water and, for a herd, anywhere.
fn search(b: *Batch, g: an.Ground, band: *const Band, from: i32, least: f64, hunter: bool, rng: *Rng) ?i32 {
    const region = g.m.regionInfo(band.region) orelse return null;
    const n = g.n();
    var known: [4]i32 = undefined;
    var count: usize = 0;
    for (memory.of(b, memory.dinosaur(b, band.lead.?))) |*p| if (p.kind == .water) {
        known[count] = cellAt(g, p);
        count += 1;
    };
    var top = least;
    var best: ?i32 = null;
    for (0..32) |k| {
        var x: i32 = undefined;
        var z: i32 = undefined;
        if (k < count or (region.fresh.len > 0 and (hunter or k < 24))) {
            const bank = if (k < count) known[k] else region.fresh[rng.below(region.fresh.len)];
            // Hunters lie by the water itself, herds graze round it.
            const reach: i32 = if (hunter) 6 else 24;
            x = @rem(bank, n) + territory.offset(rng, reach);
            z = @divTrunc(bank, n) + territory.offset(rng, reach);
        } else {
            const cell = region.cells[rng.below(region.cells.len)];
            x = @rem(cell, n);
            z = @divTrunc(cell, n);
        }
        if (g.m.regionOf(x, z) != band.region or !g.m.isWalkable(x, z)) continue;
        const cell: i32 = @intCast(g.m.index(x, z));
        if (cells(g, from, cell) < near) continue;
        const value = score(b, g, band, from, cell, hunter);
        if (value <= top) continue;
        top = value;
        best = cell;
    }
    return best;
}

/// How far ahead on its way a traveling animal looks for food, in cells.
const graze_ahead = 14;

/// Where one of a band on a journey looks for food: some way on toward the
/// end of the leg, so that the herd grazes as it goes and does not scatter.
/// A played one eats where the player takes it.
pub fn ahead(b: *const Batch, d: *const an.Dino, p: *const @import("dinos.zig").Plan) ?[2]i32 {
    if (!b.kernel.env.reserve or p.patrol_post < 0 or @as(u32, @intFromFloat(d.dflags)) & an.DF.DF_CONTROLLED != 0 or memory.single(b, memory.hunter(b, p), .bound) == null) return null;
    const g = an.Ground.now();
    const x = g.cellOf(d.x);
    const z = g.cellOf(d.z);
    const at = [2]i32{ @rem(p.patrol_post, g.n()), @divTrunc(p.patrol_post, g.n()) };
    const gap = cells(g, @intCast(g.m.index(x, z)), p.patrol_post);
    if (gap <= graze_ahead) return at;
    const part = graze_ahead / gap;
    return .{ x + @as(i32, @intFromFloat(part * @as(f64, @floatFromInt(at[0] - x)))), z + @as(i32, @intFromFloat(part * @as(f64, @floatFromInt(at[1] - z)))) };
}

/// On a journey a member with nothing more urgent to do walks on to where
/// the leg ends. The young stay by their mothers (`territory.around`).
/// It is asked twice, first as `urgent` before the animal looks for food:
/// one that is not very hungry or thirsty keeps up with the others.
pub fn walk(r: *Routine, urgent: bool) !bool {
    const b = r.turn.batch;
    if (urgent and @max(r.d.hunger, r.d.thirst) > keep_up) return false;
    if (!b.kernel.env.reserve or memory.single(b, memory.dinosaur(b, r.id), .bound) == null or
        habits.nightRest(r) or r.plan.fatigue >= @import("rest.zig").winded) return false;
    const to = territory.around(r);
    const cell = r.g.cell();
    const at = r.g.m.cellCenter(to.x, to.z);
    if (an.hyp(at.x - r.d.x, at.z - r.d.z) <= @as(f64, @floatFromInt(to.reach)) * cell) return false;
    const loose = @divTrunc(@min(to.reach, r.plan.wild.kind.profile().spread) * 2, 3);
    for (0..4) |_| {
        const x = to.x + territory.offset(&r.rng, loose);
        const z = to.z + territory.offset(&r.rng, loose);
        if (r.g.m.regionOf(x, z) != r.region or !r.g.m.isWalkable(x, z)) continue;
        const goal: i32 = @intCast(r.g.m.index(x, z));
        if (try r.routeTo(@import("elbow_room.zig").near(r, goal, .stand), if (r.d.has(sp.CARNIVORE)) .patrol else .wander)) return true;
    }
    return false;
}

test {
    _ = @import("trek_test.zig");
}
