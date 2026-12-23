//! One-second wildlife census. Count a region or band once, then use its
//! members for courtship, social comfort, herd movement and nest capacity.
const std = @import("std");
const park = @import("park");
const alloc = park.storage.host.allocator;
const sp = park.spatial;
const an = park.animals;
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Species = @import("../../integration/catalog.zig").Species;
const eco = @import("ecology.zig");
const memory = @import("memory.zig");
const wildlife = @import("../wildlife/wildlife.zig");
const condition = @import("condition.zig");
const nesting = @import("nesting.zig");
const hatch = @import("hatch.zig");
const Batch = @import("dinos.zig").DinoBatch;
const stock = @import("../wildlife/stock_birth.zig");
const Hz = @import("../../integration/clock.zig").HZ;
const DS = an.DS;

fn float(n: anytype) f64 {
    return @floatFromInt(n);
}

const Island = struct {
    free: usize = 0,
};

fn regionOf(b: *const Batch, i: usize) i32 {
    const d = b.kernel.dinoRow(i);
    const p = &b.plans[i];
    const m = &park.world.get().map;
    const c = m.cellOf(d.x, d.z);
    if (p.home >= 0 and (p.wild.airborne or p.wild.foray >= 0 or m.isWater(c.x, c.z))) return m.region[@intCast(p.home)];
    return m.regionAt(c.x, c.z);
}

/// The most recent completed ecological census. Freshly loaded games
/// rebuild these scratch records on the next census.
pub fn currentPen(b: *const Batch, i: usize) ?eco.Pen {
    return b.ecology.pens.get(regionOf(b, i));
}

pub fn bandFor(b: *const Batch, i: usize) ?eco.Band {
    return b.ecology.bands.get(groupOf(b, i));
}

pub fn key(group: u32, species: u8) u64 {
    return (@as(u64, group) << 8) | species;
}

fn groupOf(b: *const Batch, i: usize) u64 {
    const w = &b.plans[i].wild;
    return key(if (b.kernel.env.reserve) w.band else @bitCast(regionOf(b, i)), w.species);
}

/// Whether two living dinosaurs keep one herd, as the census counts it:
/// a band in a reserve, a species' exhibit in a park.
pub fn together(b: *const Batch, i: usize, j: usize) bool {
    if (b.kernel.env.reserve and b.plans[i].wild.band == 0) return false;
    return groupOf(b, i) == groupOf(b, j);
}

fn canJoin(band: *const eco.Band, d: *const an.Dino, profile: eco.Profile) bool {
    return d.growth < 1 or (band.adults < profile.herd and (!d.has(sp.MALE) or band.males < profile.males));
}

// Keep young in their mother's band. A grown male can be pushed out of
// an established pair. Give him the nearest compatible group or a new one.
fn assign(b: *Batch, i: usize) !void {
    const d = b.kernel.dinoRow(i);
    const w = &b.plans[i].wild;
    const e = &b.ecology;
    const profile = w.kind.profile();
    const before = memory.dinosaur(b, i);
    defer memory.share(b, before, memory.dinosaur(b, i));
    if (w.band != 0) {
        if (e.bands.getPtr(key(w.band, w.species))) |band| {
            if (band.region == regionOf(b, i)) return;
            // A new channel or fence divided this group.
            w.band = 0;
            b.plans[i].bed = -1;
            b.plans[i].patrol_post = -1;
        } else return;
    }
    var near = b.kernel.index.near(d.x, d.z, 60);
    var nearest: f64 = 60;
    const r = regionOf(b, i);
    while (near.next()) |other| {
        if (d.beaten > 0) break;
        if (other.kind() != sp.DINO or other.row() == i or other.flags & (sp.DEAD | sp.CARRIED) != 0) continue;
        const oi = other.row();
        const kin = &b.plans[oi].wild;
        if (kin.species != w.species or kin.band == 0 or regionOf(b, oi) != r) continue;
        const band = e.bands.getPtr(key(kin.band, w.species)) orelse continue;
        if (band.region != r or !canJoin(band, d, profile)) continue;
        const distance = an.hyp(d.x - other.x, d.z - other.z);
        if (distance < nearest) {
            w.band = kin.band;
            nearest = distance;
        }
    }
    if (w.band == 0) {
        w.band = e.next_band;
        e.next_band = try std.math.add(u32, e.next_band, 1);
    }
}

fn include(b: *Batch, i: usize) !void {
    const k = b.kernel;
    const e = &b.ecology;
    const d = k.dinoRow(i);
    const w = &b.plans[i].wild;
    if (k.env.reserve) try assign(b, i);
    const entry = try e.bands.getOrPut(alloc, groupOf(b, i));
    const band = entry.value_ptr;
    if (!entry.found_existing) band.* = .{ .region = regionOf(b, i) };
    e.next.items[i] = band.first;
    band.first = i;
    band.size += 1;
    band.x += d.x;
    band.z += d.z;
    if (d.growth >= 1) {
        band.adults += 1;
        if (d.has(sp.MALE)) band.males += 1 else if (!w.sterile and d.age <= d.life * 0.9 and
            (band.eldest == null or d.age > k.dinoRow(band.eldest.?).age)) band.eldest = i;
    }
    if (band.lead == null or d.growth > k.dinoRow(band.lead.?).growth or
        (d.growth == k.dinoRow(band.lead.?).growth and w.wins > b.plans[band.lead.?].wild.wins)) band.lead = i;
}

fn penFor(b: *Batch, r: i32) !*eco.Pen {
    const item = try b.ecology.pens.getOrPut(alloc, r);
    const pen = item.value_ptr;
    if (item.found_existing) return pen;
    pen.* = .{};
    const m = &park.world.get().map;
    const info = m.regionInfo(r) orelse return pen;
    pen.cells = info.cells.len;
    pen.weak = info.weak;
    pen.water = info.shore.len > 0;
    if (m.isExhibit(r)) {
        var land: usize = 0;
        var trees: usize = 0;
        for (info.cells) |cell| {
            const x = @rem(cell, m.n);
            const z = @divTrunc(cell, m.n);
            if (m.isWater(x, z)) continue;
            land += 1;
            trees += @intFromBool(m.treeAt(x, z) != 0);
        }
        pen.forest = float(trees) / float(@max(1, land));
    }
    return pen;
}

fn survey(s: *Simulation) !Island {
    const p = &s.population.?;
    const b = &p.herd;
    const k = b.kernel;
    const e = &b.ecology;
    const m = &park.world.get().map;
    m.settle();
    e.bands.clearRetainingCapacity();
    e.pens.clearRetainingCapacity();
    try e.next.resize(alloc, b.slots);
    const counts = Island{ .free = stock.census(b).room() };
    for (k.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = k.dinoRow(i);
        if (d.has(sp.DEAD | sp.CARRIED)) continue;
        const plan = &b.plans[i];
        const w = &plan.wild;
        const def = &e.species[w.species];
        const here = m.cellOf(d.x, d.z);
        if (!w.airborne and w.foray < 0 and m.isWalkable(here.x, here.z) and !m.isWater(here.x, here.z) and
            (k.env.reserve or m.isExhibit(m.regionAt(here.x, here.z)))) plan.home = @intCast(m.index(here.x, here.z));
        try include(b, i);
        if (!k.env.reserve) {
            const region = regionOf(b, i);
            const pen = try penFor(b, region);
            if (def.aquatic and pen.pool == 0) pen.pool = (try @import("../wildlife/fishery.zig").pool(b, region)).cells.items.len;
            pen.count += 1;
            pen.predators += @intFromBool(d.has(sp.CARNIVORE));
            pen.space += def.space;
            if (!d.has(sp.CARNIVORE)) pen.herbivore_kg += plan.food_kg * (0.25 + 0.75 * d.growth);
        }
    }
    if (k.env.reserve and try @import("bands.zig").tidy(b)) {
        e.bands.clearRetainingCapacity();
        for (k.d_live, 0..) |live, i| {
            if (live != 0 and !k.dinoRow(i).has(sp.DEAD | sp.CARRIED)) try include(b, i);
        }
    }
    if (!k.env.reserve) {
        var previous: i32 = -1;
        for (b.feeders) |f| {
            const r = m.region[@intCast(f.access)];
            const pen = e.pens.getPtr(r) orelse continue;
            if (f.inside != previous) pen.feeders += 1;
            previous = f.inside;
        }
    }
    if (!k.env.reserve) for (e.nests.items) |n| {
        const pen = try penFor(b, m.region[n.cell]);
        pen.space += @as(usize, n.count) * e.species[n.species].space;
    };
    return counts;
}

/// Keep the score, inspector and adviser on the same thresholds. Room
/// includes enclosed water only for animals that can actually swim.
pub const Welfare = struct {
    cover: f64,
    need_cover: bool,
    available: usize = 0,
    needed: usize = 0,
    weak: bool = false,
    dry: bool = false,
    predators: bool = false,
    pool_target: usize = 0,
    lonely: bool,
    overfull: bool,
    hungry: bool,
    storm: bool,
    beaten: bool,
};

pub fn welfare(b: *const Batch, i: usize, pen: ?*const eco.Pen) Welfare {
    const d = b.kernel.dinoRow(i);
    const w = &b.plans[i].wild;
    const def = &b.ecology.species[w.species];
    const m = &park.world.get().map;
    const c = m.cellOf(d.x, d.z);
    const cover = @max(m.treeFraction(c.x, c.z, 6), if (pen) |r| r.forest else 0);
    var needs = Welfare{
        .cover = cover,
        .need_cover = cover < 0.9 * @as(f64, def.forest),
        .lonely = w.group_size < def.social[0],
        .overfull = pen != null and w.group_size > def.social[1],
        .hungry = d.hunger > 0.6 or d.thirst > 0.6,
        .storm = b.ecology.storm,
        .beaten = b.kernel.env.reserve and d.beaten > 0,
    };
    if (pen) |room| {
        needs.needed = @as(usize, room.count) * def.space;
        needs.available = room.cells + if (def.aquatic) room.pool else 0;
        needs.weak = def.security == 1 and room.weak;
        needs.predators = room.predators > 0 and !d.has(sp.CARNIVORE);
        if (def.aquatic) {
            if (room.pool < 120) needs.pool_target = if (room.pool < 48) 48 else 120;
        } else needs.dry = !room.water;
    }
    return needs;
}

fn comfort(b: *const Batch, i: usize, pen: ?*eco.Pen) f64 {
    const d = b.kernel.dinoRow(i);
    const w = &b.plans[i].wild;
    const def = &b.ecology.species[w.species];
    const needs = welfare(b, i, pen);
    var value: f64 = 1;
    if (pen) |room| {
        if (needs.available < needs.needed) value -= 0.45 * (1 - float(needs.available) / float(needs.needed));
        if (needs.overfull) value -= @min(0.3, 0.1 * float(w.group_size - def.social[1]));
        if (needs.weak) value -= 0.15;
        if (needs.predators) value -= 0.35;
        if (needs.pool_target == 48) value -= 0.75 * (1 - float(room.pool) / 48) else if (needs.pool_target == 120) value -= 0.15 * (1 - float(room.pool - 48) / 72);
        if (needs.dry) value -= 0.1;
        if (@as(u32, @intFromFloat(d.dflags)) & an.DF.DF_SICK != 0) value -= 0.2;
    } else if (needs.beaten) value -= 0.15;
    if (needs.lonely) value -= @min(0.3, 0.15 * float(def.social[0] - w.group_size));
    if (needs.need_cover) value -= @as(f64, if (pen == null) 0.2 else 0.3) * (1 - needs.cover / def.forest);
    value -= 0.6 * (@max(0, d.hunger - 0.6) + @max(0, d.thirst - 0.6));
    if (needs.storm) value -= 0.15;
    return std.math.clamp(value + 0.06 * w.ease, 0, 1);
}

/// How near a herbivore father has to be when she lays, in meters.
pub const sire_reach = 45;
/// A carnivore's.
const pack_sire_reach = 250;

fn sire(b: *const Batch, f: *const an.Dino, band: *const eco.Band, species: u8) ?usize {
    const reach: f64 = if (f.has(sp.CARNIVORE)) pack_sire_reach else sire_reach;
    var best: ?usize = null;
    var cursor = band.first;
    while (cursor) |i| : (cursor = b.ecology.next.items[i]) {
        const d = b.kernel.dinoRow(i);
        const w = &b.plans[i].wild;
        if (!d.has(sp.MALE) or d.growth < 1 or d.beaten > 0 or w.sterile) continue;
        const dx = d.x - f.x;
        const dy = d.y - f.y;
        const dz = d.z - f.z;
        if (dx * dx + dy * dy + dz * dz >= reach * reach) continue;
        if (best == null or w.wins >= b.plans[best.?].wild.wins) best = i;
    }
    // With none in her own herd, a male of another herd beside her will do.
    if (best == null and b.kernel.env.reserve and !f.has(sp.CARNIVORE)) best = suitorNear(b, f, species, reach);
    return best;
}

/// The male of her own group that `sire` picks for a carnivore, found from
/// the animals themselves: the census lists are not there yet after a load.
pub fn mate(b: *const Batch, i: usize) ?usize {
    const f = b.kernel.dinoRow(i);
    var best: ?usize = null;
    // From the last row down, as the census lists a group.
    var j = b.kernel.d_live.len;
    while (j > 0) {
        j -= 1;
        if (b.kernel.d_live[j] == 0 or !together(b, i, j) or !canSire(b, j)) continue;
        const d = b.kernel.dinoRow(j);
        if (an.hyp(an.hyp(d.x - f.x, d.z - f.z), d.y - f.y) >= pack_sire_reach) continue;
        if (best == null or b.plans[j].wild.wins >= b.plans[best.?].wild.wins) best = j;
    }
    return best;
}

/// The nearest grown male of a reserve that could father her young.
pub fn suitorNear(b: *const Batch, f: *const an.Dino, species: u8, reach: f64) ?usize {
    const g = an.Ground.now();
    const region = g.regionOf(f.x, f.z);
    var best: ?usize = null;
    var gap = reach;
    var near = b.kernel.index.near(f.x, f.z, reach);
    while (near.next()) |entry| {
        const i = entry.row();
        if (entry.kind() != sp.DINO or b.plans[i].wild.species != species or !canSire(b, i)) continue;
        const d = b.kernel.dinoRow(i);
        const at = an.hyp(an.hyp(d.x - f.x, d.z - f.z), d.y - f.y);
        if (at >= gap or g.regionOf(d.x, d.z) != region) continue;
        gap = at;
        best = i;
    }
    return best;
}

/// How near the played male must stand to court a female, and to be
/// taken as the father of her next clutch.
pub const court_reach: f64 = 6;
const suitor_reach: f64 = 14;

/// A male that could father a clutch: grown, fertile and not just beaten.
pub fn canSire(b: *const Batch, i: usize) bool {
    const d = b.kernel.dinoRow(i);
    return d.has(sp.MALE) and !d.has(sp.DEAD | sp.CARRIED | sp.GONE) and d.growth >= 1 and d.beaten <= 0 and !b.plans[i].wild.sterile;
}

/// A grown, fertile female ready to mate (Matt, 2026-12-20): at the last
/// census nothing but the wait or a missing male kept her from laying.
/// She must have rested at least half her interval since her last clutch,
/// so the player can at most double her rate.
pub fn receptive(b: *const Batch, i: usize) bool {
    const d = b.kernel.dinoRow(i);
    const w = &b.plans[i].wild;
    if (d.has(sp.MALE | sp.DEAD | sp.CARRIED | sp.GONE) or d.growth < 1 or w.sterile) return false;
    if (d.state == DS.DS_SLEEP or w.airborne) return false;
    const every = w.kind.profile().every;
    if (w.breed_days + 1e-10 >= every) return false;
    // Her last clutch has to hatch first.
    for (b.ecology.nests.items) |n| if (n.mother == @as(u32, @intFromFloat(d.number))) return false;
    return switch (w.breeding) {
        .ready => w.breed_days >= every * 0.5,
        .unmated, .mate_far, .neutered => w.breed_days >= every * 0.5,
        else => false,
    };
}

/// Whether male `m` may court female `f` now: same species and side of
/// the fence, both able, and close.
pub fn canCourt(b: *const Batch, m: usize, f: usize) bool {
    if (m == f or b.plans[m].wild.species != b.plans[f].wild.species) return false;
    if (!canSire(b, m) or !receptive(b, f)) return false;
    const a = b.kernel.dinoRow(m);
    const d = b.kernel.dinoRow(f);
    if (an.hyp(a.x - d.x, a.z - d.z) > court_reach) return false;
    const map = &park.world.get().map;
    const ca = map.cellOf(a.x, a.z);
    const cd = map.cellOf(d.x, d.z);
    return map.regionAt(ca.x, ca.z) == map.regionAt(cd.x, cd.z);
}

/// The two mate. She lays at the next census through `lay`, with every
/// usual check (room, comfort, food), and he is the father while near.
pub fn court(b: *Batch, m: usize, f: usize) !void {
    if (!canCourt(b, m, f)) return error.NotReadyToMate;
    const w = &b.plans[f].wild;
    w.breed_days = w.kind.profile().every;
}

// The played male is the father of a female he stands beside.
fn suitorFor(b: *const Batch, f: *const an.Dino, species: u8, suitor: ?usize) ?usize {
    const m = suitor orelse return null;
    if (b.plans[m].wild.species != species) return null;
    const d = b.kernel.dinoRow(m);
    const dx = d.x - f.x;
    const dz = d.z - f.z;
    if (dx * dx + dz * dz > suitor_reach * suitor_reach) return null;
    const map = &park.world.get().map;
    const cm = map.cellOf(d.x, d.z);
    const cf = map.cellOf(f.x, f.z);
    return if (map.regionAt(cm.x, cm.z) == map.regionAt(cf.x, cf.z)) m else null;
}

fn unavailableMate(b: *const Batch, band: *const eco.Band) eco.Block {
    var result: eco.Block = .unmated;
    var cursor = band.first;
    while (cursor) |i| : (cursor = b.ecology.next.items[i]) {
        const d = b.kernel.dinoRow(i);
        if (!d.has(sp.MALE) or d.growth < 1 or d.beaten > 0) continue;
        if (!b.plans[i].wild.sterile) return .mate_far;
        result = .neutered;
    }
    return result;
}

fn roomFor(pen: *const eco.Pen, def: *const Species) usize {
    const room = pen.cells + if (def.aquatic) pen.pool else 0;
    return (room -| pen.space) / def.space;
}

fn lay(s: *Simulation, i: usize, band: *const eco.Band, pen: ?*eco.Pen, counts: *Island, days: f64, season: f64, suitor: ?usize) !eco.Block {
    const b = &s.population.?.herd;
    const k = b.kernel;
    const e = &b.ecology;
    const d = k.dinoRow(i);
    const p = &b.plans[i];
    const w = &p.wild;
    const def = &e.species[w.species];
    const profile = w.kind.profile();
    if (w.sterile) return .sterile;
    if (d.has(sp.MALE)) return .male;
    if (d.growth < 1) return .immature;
    if (pen != null and !park.world.get().map.isExhibit(regionOf(b, i))) return .outside;
    if (d.age > d.life * 0.9) return .old;
    const hunter = d.has(sp.CARNIVORE);
    if (d.hunger >= 1 or d.thirst > 0.7) return .hungry;
    // How she has fed for days decides when she lays and how many eggs. The
    // stomach of the moment does not.
    const vigor = condition.vigor(p);
    if (vigor == 0) return .thin;
    const rested = days * vigor * season;
    if (d.health < 0.5) return .injured;
    if (pen != null and w.comfort < 0.35) return .comfort;
    if (profile.one_mother and band.eldest != i) return .subordinate;
    const courted = suitorFor(b, d, w.species, suitor);
    const father = courted orelse sire(b, d, band, w.species) orelse {
        // Rest is rest, with or without a male about. It stops just short
        // of her interval, so she lays soon after one comes near and a
        // played male can still court her (Matt, 2026-12-20).
        w.breed_days = @max(w.breed_days, @min(profile.every * 0.999, w.breed_days + rested));
        return unavailableMate(b, band);
    };
    if (k.env.reserve and hunter and @import("territory.zig").contested(b, i)) return .contested;
    if (counts.free == 0) return .capacity;
    const room = if (pen) |space| @min(counts.free, roomFor(space, def)) else counts.free;
    if (room == 0) return .crowded;
    w.breed_days = @min(profile.every, w.breed_days + rested);
    if (w.breed_days + 1e-10 < profile.every) return .ready;
    const m = &park.world.get().map;
    const c = m.cellOf(d.x, d.z);
    if (w.airborne or w.foray >= 0 or d.state == DS.DS_SLEEP or m.isWater(c.x, c.z) or !m.isWalkable(c.x, c.z)) return .asleep;
    // Courted by the player's male, she lays beside him at once.
    if (courted == null and @import("nest_site.zig").scout(b, i, father) != null) return .scouting;
    const site = @import("nest_site.zig").nearby(b, i) orelse return .crowded;
    var rng = park.rng.at(park.world.get().seed, @intFromFloat(d.number), s.time.tick, 0x62726f6f64);
    const eggs: u8 = @intCast(@min(room, condition.clutch(p, @intCast(profile.brood[0] + rng.below(profile.brood[1] - profile.brood[0] + 1)))));
    if (e.next_nest == std.math.maxInt(u32)) return error.AnimalLimit;
    const father_plan = &b.plans[father];
    try e.nests.append(alloc, .{
        .id = e.next_nest,
        .cell = site,
        .species = w.species,
        .count = eggs,
        .days = rng.range(eco.incubation[0], eco.incubation[1]),
        .band = w.band,
        .mother = @intFromFloat(d.number),
        .sire = @intFromFloat(k.dinoRow(father).number),
        .genes = .{ w.gene(p.growth.build), father_plan.wild.gene(father_plan.growth.build) },
    });
    w.breed_days = 0;
    e.next_nest += 1;
    counts.free -= eggs;
    if (pen) |where| where.space += @as(usize, eggs) * def.space;
    s.events.emit(.{ .kind = .nest_laid, .tick = s.time.tick, .subject = s.population.?.registry.handle(.dinosaur, i), .detail = def.id, .value = eggs });
    return .ready;
}

fn birth(s: *Simulation, nest: eco.Nest, home: park.map.Cell, genome: f64) !?@import("../simulation/entities.zig").Handle {
    const p = &s.population.?;
    const data = s.catalog.?.data();
    const m = &park.world.get().map;
    const region = m.regionOf(home.x, home.z);
    if (!s.isReserve() and !m.isExhibit(region)) return null;
    // A twig, building entrance or visitor may have appeared after laying.
    // Stay on the same side of the fence and search outward from the nest.
    for (0..13) |radius| {
        const r: i64 = @intCast(radius);
        var dz: i64 = -r;
        while (dz <= r) : (dz += 1) {
            var dx: i64 = -r;
            while (dx <= r) : (dx += 1) {
                if (@abs(dx) != radius and @abs(dz) != radius) continue;
                const x = home.x + dx;
                const z = home.z + dz;
                if (m.regionOf(x, z) != region or !m.isWalkable(x, z)) continue;
                const req = hatch.Request{ .x = @intCast(x), .z = @intCast(z), .species = data.species[nest.species].id };
                return hatch.hatchNest(p, data, req, nest, genome) catch |err| switch (err) {
                    error.HatchSiteBlocked, error.HatchSiteOccupied, error.NoRoomForHatchling => continue,
                    error.AnimalLimit => return null,
                    else => return err,
                };
            }
        }
    }
    return null;
}

fn incubate(s: *Simulation, days: f64) !void {
    const nests = &s.population.?.herd.ecology.nests;
    // An egg the player is waits for the player to break out (Matt,
    // 2026-12-20). Its clutch hatches with it, as real clutches hatch
    // together once the first chick calls.
    const held = s.owner.animal.egg();
    var refresh = false;
    var i: usize = 0;
    while (i < nests.items.len) {
        nests.items[i].days = @max(0, nests.items[i].days - days);
        if (nests.items[i].days > 1e-10 or held == nests.items[i].id) {
            i += 1;
            continue;
        }
        if (try hatchClutch(s, nests.orderedRemove(i)) != null) refresh = true;
    }
    if (refresh) @import("../buildings/construction.zig").refreshStock(s);
}

/// Hatches a clutch that has left the nest list. Returns the first
/// hatchling, the one the player becomes when the clutch was theirs.
/// Eggs with no room in a park wait at the hatchery.
pub fn hatchClutch(s: *Simulation, n: eco.Nest) !?@import("../simulation/entities.zig").Handle {
    const m = &park.world.get().map;
    const b = &s.population.?.herd;
    const data = s.catalog.?.data();
    const home = m.nearestWalkable(@rem(n.cell, m.n), @divTrunc(n.cell, m.n), 12);
    const genome = if (s.research) |*r| r.r.species[n.species].genome else 1;
    var born: u8 = 0;
    var first: ?@import("../simulation/entities.zig").Handle = null;
    var last: ?@import("../simulation/entities.zig").Handle = null;
    if (m.inBounds(home.x, home.z)) {
        for (0..n.count) |_| {
            const h = try birth(s, n, home, genome) orelse break;
            if (first == null) first = h;
            last = h;
            born += 1;
        }
    }
    const id = data.species[n.species].id;
    @import("../survival/reserve_records.zig").birth(b, born);
    if (born > 0) s.events.emit(.{ .kind = .nest_hatched, .tick = s.time.tick, .subject = last, .value = born, .detail = id });
    if (born == n.count) return first;
    if (!s.isReserve() and m.inBounds(home.x, home.z)) {
        const waiting = &s.buildings.waiting[n.species];
        waiting.* = try std.math.add(u64, waiting.*, n.count - born);
        s.events.emit(.{ .kind = .hatchling_ready, .tick = s.time.tick, .value = n.count - born, .detail = id });
    } else s.events.emit(.{ .kind = .hatch_failed, .tick = s.time.tick, .value = n.count - born, .detail = id });
    return first;
}

// The dinosaur the player is playing in a park or reserve, if it could
// father a clutch. Only takeovers: a mission's animal is in the scenario.
fn played(s: *const Simulation) ?usize {
    const t = s.owner.animal.target() orelse return null;
    if (t != .dinosaur or !s.population.?.registry.contains(t.dinosaur)) return null;
    return if (canSire(&s.population.?.herd, t.dinosaur.index)) t.dinosaur.index else null;
}

pub fn advance(s: *Simulation) !void {
    try @import("explore.zig").survey(&s.population.?.herd, s.time.tick);
    if (s.time.tick % Hz != 0) return;
    const b = &s.population.?.herd;
    try memory.tidy(b);
    try @import("lessons.zig").tidy(b);
    const k = b.kernel;
    const e = &b.ecology;
    const days = 1 / k.tune.Game_DAY_LENGTH;
    try incubate(s, days);
    if (k.dinos.used == 0) return;
    var counts = try survey(s);
    const suitor = played(s);
    const season = nesting.Calendar.of(b, s.time.tick).now();
    for (k.d_live, 0..) |live, i| {
        if (live == 0 or k.dinoRow(i).has(sp.DEAD | sp.CARRIED)) continue;
        const w = &b.plans[i].wild;
        const band = e.bands.getPtr(groupOf(b, i)).?;
        if (k.env.reserve and band.first == i) try @import("territory.zig").refresh(b, band, s.time.tick);
        w.group_size = band.size;
        w.center_x = band.x / float(band.size);
        w.center_z = band.z / float(band.size);
        w.leader = @intFromFloat(k.dinoRow(band.lead.?).number);
        const pen = if (k.env.reserve) null else e.pens.getPtr(regionOf(b, i));
        if (pen) |room| w.feeder_coverage = @min(1.0, float(room.feeders) * 400 / @max(1.0, room.herbivore_kg));
        w.comfort = comfort(b, i, pen);
        w.breeding = try lay(s, i, band, pen, &counts, days, season, suitor);
    }
    if (k.env.reserve and s.time.tick % (2 * Hz) == 0) {
        for (k.d_live, 0..) |live, i| {
            if (live != 0) @import("rivalry.zig").challenge(b, i);
        }
    }
}
