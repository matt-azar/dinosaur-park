//! Herds follow the seasons in a reserve (Matt, 2026-12-23). In the dry
//! season ponds dry up and grass eaten off stays bare. A herd whose ground
//! fails it walks together to a better place, by a lake that lasts if the
//! lakes are low. Hunters left without prey go and wait at such lakes too.
//! When the rains have brought back the grass and water at home, the herd
//! returns, or it stays if the new ground is as good. Goats and pigs do all
//! this as herds of dinosaurs do. `wildlife/stock_trek.zig` moves them.
//!
//! A band weighs only places it knows (`explore.zig`). If none of them will
//! do, it walks on to ground it has not seen. Bands also go and look round on
//! days when nothing is wrong, hunters far more often, and hunters come back
//! to their own ground (`outing`).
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
const explore = @import("explore.zig");
const territory = @import("territory.zig");
const herds = @import("../wildlife/stock_bands.zig");
const daily = @import("../wildlife/stock_day.zig");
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
pub const dry = 0.35;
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
/// The same for hunters, who would rather take what they meet on the way.
const keep_up_hunter = 0.35;
/// Nearer than this is no journey, in cells.
const near = 25;

/// Whose memory a band goes by.
fn whose(b: *const Batch, band: *const Band) ?memory.Who {
    const lead = band.lead.?;
    return if (band.livestock) memory.livestock(b.kernel.stockRow(lead)) else memory.dinosaur(b, lead);
}

/// How far apart hunters of its kind live, in cells. 0 for a herd.
fn holds(b: *const Batch, band: *const Band) i32 {
    return if (band.livestock) 0 else b.plans[band.lead.?].wild.kind.profile().territory;
}

/// Goats and pigs sleep through the dark.
fn sleeps(b: *const Batch, band: *const Band) bool {
    return if (band.livestock) b.kernel.env.dark else habits.sleepsNow(b, &b.plans[band.lead.?]);
}

/// What a place offers a herd, 0 to 1 each.
pub const Worth = struct {
    food: f64,
    water: f64,

    fn failing(w: Worth) bool {
        return w.food < bare or w.water < dry;
    }
};

pub fn worth(b: *Batch, g: an.Ground, band: *const Band, x: i32, z: i32) Worth {
    const region = band.region;
    var food: f64 = 0;
    if (band.livestock) {
        food = pasture(b, g, region, x, z, b.kernel.stockRow(band.lead.?));
    } else {
        const browse = b.plans[band.lead.?].wild.kind.profile().browse;
        if (browse < 1) food += (1 - browse) * pasture(b, g, region, x, z, null);
        if (browse > 0) food += browse * leaves(b, g, region, x, z);
    }
    // Out of reach of water a place is only as good as the water the herd
    // knows elsewhere. With none, or a last pond that is failing, it has to
    // look for more.
    return .{ .food = food, .water = shore(g.m, region, x, z) orelse farOut(g.m) * supply(b, whose(b, band)) };
}

/// The grass round a place, where the herd would graze. Goats and pigs
/// (`eater`) also feed at the trees.
fn pasture(b: *Batch, g: an.Ground, region: i32, x: i32, z: i32, eater: ?*const an.Stock) f64 {
    var sum: f64 = 0;
    var count: f64 = 0;
    for ([_]i32{ -14, -7, 0, 7, 14 }) |dz| for ([_]i32{ -14, -7, 0, 7, 14 }) |dx| {
        if (g.regionAt(x + dx, z + dz) != region) continue;
        sum += if (eater) |a| daily.foodAt(b, a, x + dx, z + dz) else b.kernel.grass().at(g, x + dx, z + dz);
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
/// is as good as a lake. The lower one stands, from drought or from all that
/// drink there, the more it counts how much of it will last.
pub fn water(m: *Map, region: i32, x: i32, z: i32) f64 {
    return shore(m, region, x, z) orelse farOut(m);
}

/// Out of reach of water, while the lakes are full.
fn farOut(m: *const Map) f64 {
    return far_out * (1 - std.math.clamp(m.lake_drop / drought_m, 0, 1));
}

/// How well the lake at a shore cell keeps a herd as it stands now.
fn keeps(m: *const Map, cell: i32) f64 {
    const l = m.lakeAt(@rem(cell, m.n), @divTrunc(cell, m.n)) orelse return 1 - std.math.clamp(m.lake_drop / drought_m, 0, 1);
    const down = std.math.clamp((m.lake_drop + l.taken) / drought_m, 0, 1);
    return (1 - foul_share * l.foul()) * (1 - down * (1 - l.lasting));
}

/// The best water a band knows, 0 with none and 1 if it has yet to look
/// round for the first time.
pub fn supply(b: *const Batch, who: ?memory.Who) f64 {
    const g = an.Ground.now();
    var been = false;
    var best: f64 = 0;
    for (memory.of(b, who)) |*p| {
        been = been or p.kind == .scouted;
        if (!p.wet()) continue;
        const cell = cellAt(g, p);
        best = @max(best, if (cell < 0) 0 else keeps(g.m, cell));
    }
    return if (been or best > 0) best else 1;
}

/// The same, or null with no water within reach.
fn shore(m: *Map, region: i32, x: i32, z: i32) ?f64 {
    const banks = (m.regionInfo(region) orelse return null).fresh;
    const low = std.math.clamp(m.lake_drop / drought_m, 0, 1);
    var last: ?f64 = null;
    const count = @min(256, banks.len);
    for (0..count) |j| {
        const c = banks[j * banks.len / count];
        const dx = @rem(c, m.n) - x;
        const dz = @divTrunc(c, m.n) - z;
        if (dx * dx + dz * dz > water_reach * water_reach) continue;
        const good = keeps(m, c);
        if (good >= 1) return 1;
        last = @max(last orelse 0, good);
    }
    // A small pond can slip between the samples of a long shore.
    if (last == null and land.waterWithin(m, x, z, water_reach, false) < water_reach) last = 1 - low;
    return last;
}

/// What the foulest water is worth less than clean water.
const foul_share = 0.6;

fn cellAt(g: an.Ground, p: *const memory.Place) i32 {
    const c = g.m.cellOf(p.x, p.z);
    return if (g.m.inBounds(c.x, c.z)) @intCast(g.m.index(c.x, c.z)) else -1;
}

fn cells(g: an.Ground, a: i32, b: i32) f64 {
    const dx: f64 = @floatFromInt(@rem(a, g.n()) - @rem(b, g.n()));
    const dz: f64 = @floatFromInt(@divTrunc(a, g.n()) - @divTrunc(b, g.n()));
    return @sqrt(dx * dx + dz * dz);
}

/// Whether a goat or pig is on a journey with its herd.
pub fn travels(b: *const Batch, a: *const an.Stock) bool {
    return b.kernel.env.reserve and memory.single(b, memory.livestock(a), .bound) != null;
}

/// Whether this band is on a journey. Its ground then stays where the next
/// leg ends.
pub fn follow(b: *Batch, g: an.Ground, band: *const Band, anchor: i32) !?i32 {
    const who = whose(b, band) orelse return null;
    const bound = memory.single(b, who, .bound) orelse return null;
    const goal = cellAt(g, bound);
    // A clutch keeps the band where it is.
    if (!territory.valid(g, goal, band.region) or nesting(b, g, band)) {
        memory.forget(b, who, .bound);
        return null;
    }
    const tick = park.world.get().tick;
    if (sleeps(b, band)) {
        bound.tick = @max(bound.tick, tick -| wait_s * hz / 2);
        return anchor;
    }
    if (!gathered(b, g, band, anchor) and tick -| bound.tick < wait_s * hz) return anchor;
    if (anchor == goal) {
        memory.forget(b, who, .bound);
        if (memory.single(b, who, .home)) |home| if (cells(g, cellAt(g, home), goal) < near) memory.forget(b, who, .home);
        return anchor;
    }
    // Goats and pigs keep to dry land.
    const path = if (band.livestock) try b.search.find(g.m, .dinosaur, anchor, goal, 1) else try b.search.findWet(g.m, .dinosaur, anchor, goal, 1, .{});
    if (path.len == 0) {
        memory.forget(b, who, .bound);
        return null;
    }
    bound.tick = tick;
    return if (path.len <= leg + leg / 2) goal else path[leg];
}

/// Whether a clutch keeps the band where it is.
fn nesting(b: *Batch, g: an.Ground, band: *const Band) bool {
    if (band.livestock) return false;
    const w = &b.plans[band.lead.?].wild;
    for (b.ecology.nests.items) |n| {
        if (n.band == w.band and n.species == w.species and !forsaken(b, g, band, @intCast(n.cell))) return true;
    }
    return false;
}

/// With hardly any water or food left round a clutch the band gives it up.
/// The eggs are lost anyway if the herd dies beside them.
pub fn forsaken(b: *Batch, g: an.Ground, band: *const Band, cell: i32) bool {
    const at = worth(b, g, band, @rem(cell, g.n()), @divTrunc(cell, g.n()));
    return at.water < gone or (holds(b, band) == 0 and at.food < gone);
}
/// Below this nothing is left worth staying for.
const gone = 0.12;

fn gathered(b: *Batch, g: an.Ground, band: *const Band, anchor: i32) bool {
    const at = g.m.cellCenter(@rem(anchor, g.n()), @divTrunc(anchor, g.n()));
    var there: f64 = 0;
    if (band.livestock) {
        const lead = b.kernel.stockRow(band.lead.?);
        const reach = herds.spread(lead) + 5 * g.cell();
        for (b.kernel.s_live, 0..) |live, i| {
            if (live == 0) continue;
            const a = b.kernel.stockRow(i);
            if (herds.together(a, lead) and !a.has(an.SF.SF_CONTROLLED) and an.hyp(a.x - at.x, a.z - at.z) <= reach) there += 1;
        }
        return there >= together * @as(f64, @floatFromInt(band.size));
    }
    const reach = @as(f64, @floatFromInt(territory.roams(b.plans[band.lead.?].wild.kind.profile()) + 5)) * g.cell();
    var i = band.first;
    while (i) |id| : (i = b.ecology.next.items[id]) {
        const d = b.kernel.dinoRow(id);
        if (an.hyp(d.x - at.x, d.z - at.z) <= reach) there += 1;
    }
    return there >= together * @as(f64, @floatFromInt(band.size));
}

/// Swimmers keep to their water (`wild_water.zig`) and flyers cross the
/// island anyway.
fn walks(b: *const Batch, band: *const Band) bool {
    if (band.livestock) return true;
    const species = b.plans[band.lead.?].wild.species;
    if (species >= b.ecology.species.len) return false;
    const def = &b.ecology.species[species];
    return !def.aquatic and !def.flies;
}

/// A herd whose ground no longer feeds or waters it sets out for the best
/// place it can find on the island, or back home when that has recovered.
pub fn migrate(b: *Batch, g: an.Ground, band: *const Band, anchor: i32, rng: *Rng) bool {
    const who = whose(b, band) orelse return false;
    if (!walks(b, band) or nesting(b, g, band)) return false;
    const n = g.n();
    const here = worth(b, g, band, @rem(anchor, n), @divTrunc(anchor, n));
    var left: i32 = -1;
    if (memory.single(b, who, .home)) |home| {
        left = cellAt(g, home);
        if (territory.valid(g, left, band.region) and cells(g, left, anchor) >= near) {
            const there = worth(b, g, band, @rem(left, n), @divTrunc(left, n));
            if (there.food >= recovered and there.water >= refilled and
                (there.food > here.food + 0.1 or there.water > here.water + 0.1)) return depart(b, g, who, left);
        } else {
            memory.forget(b, who, .home);
            left = -1;
        }
    }
    if (!here.failing()) return false;
    const goal = search(b, g, band, anchor, score(b, g, band, anchor, anchor, false) + margin, false, rng) orelse
        // Nothing it knows is any better, so it looks farther afield.
        beyond(b, g, band, anchor, .{ .least = near, .most = 60, .water = here.water < dry }, rng) orelse return false;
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
    const who = whose(b, band) orelse return false;
    if (!walks(b, band) or nesting(b, g, band)) return false;
    const goal = search(b, g, band, anchor, score(b, g, band, anchor, anchor, true) + margin, true, rng) orelse return false;
    // It lives there now.
    memory.forget(b, who, .home);
    return depart(b, g, who, goal);
}

/// Unseen ground round a band's own, clear of rivals of its kind.
fn beyond(b: *Batch, g: an.Ground, band: *const Band, anchor: i32, quest: explore.Quest, rng: *Rng) ?i32 {
    const at = g.m.cellCenter(@rem(anchor, g.n()), @divTrunc(anchor, g.n()));
    const cell = explore.pick(b, g, whose(b, band), band.region, at.x, at.z, quest, rng) orelse return null;
    return if (held(b, g, band, cell)) null else cell;
}

/// Whether other hunters of its kind live there.
fn held(b: *Batch, g: an.Ground, band: *const Band, cell: i32) bool {
    const own: f64 = @floatFromInt(holds(b, band));
    return own > 0 and territory.spacing(b, g, band.lead.?, @rem(cell, g.n()), @divTrunc(cell, g.n()), true) < own;
}

/// How often a band goes to see what lies beyond its ground, as the chance
/// each time it thinks about its ground (every two minutes or so). Hunters
/// go about once a day, herds once in four or five.
const roam_hunter = 0.3;
const roam_herd = 0.05;

/// A band with no pressing need goes to look at ground it has not seen.
/// `now` for one with a reason to.
pub fn outing(b: *Batch, g: an.Ground, band: *const Band, anchor: i32, now: bool, rng: *Rng) bool {
    const who = whose(b, band) orelse return false;
    const hunts = holds(b, band) > 0;
    // A herd that has fled a drought stays by its lake.
    if (!hunts and memory.single(b, who, .home) != null) return false;
    var chance: f64 = if (hunts) roam_hunter else roam_herd;
    // No goat or pig scouts alone, so a herd that knows no second water goes
    // together (`explore.scout`).
    if (band.livestock and explore.sources(b, who) < 2) chance *= 3;
    if (!now and rng.float() >= chance) return false;
    // Goats and pigs run empty within a day, so a hungry herd stays and eats.
    if (band.livestock and b.kernel.stockRow(band.lead.?).hunger > keep_up) return false;
    const thirst = if (band.livestock) b.kernel.stockRow(band.lead.?).thirst else b.kernel.dinoRow(band.lead.?).thirst;
    if (!walks(b, band) or nesting(b, g, band) or sleeps(b, band) or thirst > 0.5) return false;
    const goal = beyond(b, g, band, anchor, if (hunts) .{ .least = 40, .most = 90 } else .{ .least = near, .most = 45 }, rng) orelse return false;
    // A herd stays wherever it likes it. Hunters come back to their own
    // ground, unless there was nothing left to eat.
    if (hunts and !now and memory.single(b, who, .home) == null) {
        const at = g.m.cellCenter(@rem(anchor, g.n()), @divTrunc(anchor, g.n()));
        memory.set(b, who, .home, at.x, at.z);
    }
    return depart(b, g, who, goal);
}

/// Hunters that have seen what there was to see go home, unless others have
/// taken their ground.
pub fn homeward(b: *Batch, g: an.Ground, band: *const Band, anchor: i32) bool {
    const who = whose(b, band) orelse return false;
    const home = cellAt(g, memory.single(b, who, .home) orelse return false);
    if (!territory.valid(g, home, band.region) or cells(g, home, anchor) < near or held(b, g, band, home)) {
        memory.forget(b, who, .home);
        return false;
    }
    // Hungry, they leave prey only for prey.
    if (b.kernel.dinoRow(band.lead.?).hunger > keep_up_hunter and game(b, g, anchor) and !game(b, g, home)) return false;
    return depart(b, g, who, home);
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
    const suited = niche.suit(g.m, if (!band.livestock) .{ .dinosaur = b.plans[lead].wild.kind } else if (b.kernel.stockRow(lead).kind == sp.GOAT) .goat else .pig, x, z);
    const room = if (band.livestock) herds.room(b, b.kernel.stockRow(lead), g.center(x), g.center(z)) else territory.spacing(b, g, lead, x, z, hunter);
    if (hunter) return 10 * water(g.m, band.region, x, z) + 8 * suited + 0.3 * room - cells(g, from, cell) / 20;
    const w = worth(b, g, band, x, z);
    const at = g.m.cellCenter(x, z);
    // Grass above `plenty` is no reason to walk, and a herd rather walks to
    // a distant drink than starves on a bare shore.
    return 10 * @min(1, w.food / plenty) + 6 * w.water + 4 * suited + room - cells(g, from, cell) / 30 -
        12 * risk.dread(b, whose(b, band), at.x, at.z);
}

/// The best of some places the band knows: by the waters it remembers and,
/// for a herd, on ground it has been over.
fn search(b: *Batch, g: an.Ground, band: *const Band, from: i32, least: f64, hunter: bool, rng: *Rng) ?i32 {
    const n = g.n();
    const places = memory.of(b, whose(b, band));
    var waters: [memory.waters]i32 = undefined;
    var wet: usize = 0;
    var grounds: [memory.grounds]i32 = undefined;
    var dryland: usize = 0;
    for (places) |*p| {
        if (p.wet()) {
            waters[wet] = cellAt(g, p);
            wet += 1;
        } else if (p.kind == .scouted and !hunter) {
            grounds[dryland] = cellAt(g, p);
            dryland += 1;
        }
    }
    if (wet + dryland == 0) return null;
    var top = least;
    var best: ?i32 = null;
    for (0..32) |k| {
        const bank = wet > 0 and (dryland == 0 or k < 24);
        const from_here = if (bank) waters[k % wet] else grounds[k % dryland];
        if (from_here < 0) continue;
        // Hunters lie by the water itself, herds graze round it.
        const reach: i32 = if (hunter) 6 else if (bank) 24 else 14;
        const x = @rem(from_here, n) + territory.offset(rng, reach);
        const z = @divTrunc(from_here, n) + territory.offset(rng, reach);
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
    return onward(an.Ground.now(), d.x, d.z, p.patrol_post);
}

/// The place `graze_ahead` cells on from (x, z) toward cell `post`.
pub fn onward(g: an.Ground, from_x: f64, from_z: f64, post: i32) [2]i32 {
    const x = g.cellOf(from_x);
    const z = g.cellOf(from_z);
    const at = [2]i32{ @rem(post, g.n()), @divTrunc(post, g.n()) };
    const gap = cells(g, @intCast(g.m.index(x, z)), post);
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
    if (urgent and (r.d.thirst > keep_up or r.d.hunger > @as(f64, if (r.d.has(sp.CARNIVORE)) keep_up_hunter else keep_up))) return false;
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
