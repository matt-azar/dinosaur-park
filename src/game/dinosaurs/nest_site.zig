//! Nest centers use the same cell for drawing, egg theft, picking and hatching.
//! A tree is passable to a walking animal. Its trunk still occupies ground.
const std = @import("std");
const park = @import("park");
const Batch = @import("dinos.zig").DinoBatch;
const land = @import("../../world/land.zig");
const safe = @import("safe_prey.zig");
const an = park.animals;

pub fn size(bulk: f32) f32 {
    return std.math.clamp(bulk, 0.6, 1.8);
}

fn radius(b: *const Batch, species: u8) f64 {
    return 1.05 * @as(f64, size(b.ecology.species[species].bulk));
}

fn dirt(m: *const park.map.Map, x: i64, z: i64) bool {
    return m.isWalkable(x, z) and !m.isWater(x, z) and !m.isLakeBed(x, z) and !m.isBridge(x, z) and
        !m.isPath(x, z) and !m.isRoad(x, z) and !m.isTrack(x, z) and !m.isBuilt(x, z);
}

/// A move excludes the clutch being carried. Large species also need the
/// part of their rim crossing a cell boundary clear of trunks and fences.
pub fn usable(b: *const Batch, species: u8, exclude: u32, x: i64, z: i64) bool {
    const m = &park.world.get().map;
    const span = m.cellSize();
    if (!dirt(m, x, z) or m.treeAt(x, z) != 0 or m.cellSlope(x, z) > 0.6 * span) return false;
    const r = radius(b, species);
    for ([_]i64{ -1, 0, 1 }) |dx| {
        for ([_]i64{ -1, 0, 1 }) |dz| {
            if (dx == 0 and dz == 0) continue;
            const xx = x + dx;
            const zz = z + dz;
            const dist = if (dx == 0 or dz == 0) span else span * std.math.sqrt2;
            const tree = m.treeAt(xx, zz);
            if (tree != 0 and dist < r + if (tree == park.map.TREE_GIANT) @as(f64, 1.8) else 1.1) return false;
            if (dist * 0.5 <= r + 0.2 and (!dirt(m, xx, zz) or m.fenced(x, z, xx, zz))) return false;
        }
    }
    for (b.ecology.nests.items) |other| {
        if (other.id == exclude) continue;
        const dx = x - @mod(@as(i64, other.cell), m.n);
        const dz = z - @divTrunc(@as(i64, other.cell), m.n);
        const reach = r + radius(b, other.species);
        if (@as(f64, @floatFromInt(dx * dx + dz * dz)) * span * span < reach * reach) return false;
    }
    return true;
}

/// Stay at the mother's feet whenever possible. For an obstructed spot
/// look at nearby clear ground on her side of the fence. No random draws
/// or changes to her breeding clock when she must wait for more room.
pub fn nearby(b: *const Batch, i: usize) ?u32 {
    const d = b.kernel.dinoRow(i);
    const m = &park.world.get().map;
    const at = m.cellOf(d.x, d.z);
    const species = b.plans[i].wild.species;
    if (usable(b, species, 0, at.x, at.z)) return @intCast(m.index(at.x, at.z));
    const g = park.animals.Ground.now();
    var best: ?u32 = null;
    var cost = std.math.inf(f64);
    var z = at.z - 3;
    while (z <= at.z + 3) : (z += 1) {
        var x = at.x - 3;
        while (x <= at.x + 3) : (x += 1) {
            if (!m.inBounds(x, z) or (x == at.x and z == at.z)) continue;
            const point = m.cellCenter(x, z);
            const dx = point.x - d.x;
            const dz = point.z - d.z;
            const slope = m.cellSlope(x, z);
            const score = dx * dx + dz * dz + 9 * slope * slope;
            if (score >= cost or !usable(b, species, 0, x, z) or !g.clear(d.x, d.z, point.x, point.z)) continue;
            best = @intCast(m.index(x, z));
            cost = score;
        }
    }
    return best;
}

/// How much farther a nest counts for a raider on foot, by how steep the
/// ground round it is: up to three times.
pub fn climb(cell: u32) f64 {
    const m = &park.world.get().map;
    return 1 + 2 * land.steepness(m, @rem(@as(i64, cell), m.n), @divTrunc(@as(i64, cell), m.n));
}

/// How far a flyer looks for a nest site, and how far from the father it may
/// be, in meters. He has to come within `breeding.sire`'s reach.
pub const scout_m = 240.0;
const father_m = 200.0;
/// She looks at one place in this many cells each way. A fixed grid, so the
/// best place from afar is still the best once she is there.
const stride = 6;
/// Ground this good is good enough, and elsewhere has to be this much better
/// to be worth the flight. In a flat exhibit she nests where she is.
const good = 0.75;
const better = 0.2;
/// Land this high above the sea counts in full, in meters.
const lofty_m = 40.0;
/// Cells to fresh water the young can walk, and past them where it is too far.
const walk_cells = 40;
const thirsty_cells = 80;

/// How hard a place is to reach on foot and how easy to fly from, 0 to 1:
/// steep all round, high and open.
pub fn crag(m: *const park.map.Map, x: i64, z: i64) f64 {
    return relief(m, x, z) - 0.5 * land.cover(m, x, z);
}

fn relief(m: *const park.map.Map, x: i64, z: i64) f64 {
    const high = std.math.clamp(land.height(m, x, z) / lofty_m, 0, 1);
    return 0.65 * land.steepness(m, x, z) + 0.35 * high;
}

/// What counts against it: water far off for the young, and danger near.
fn drawback(b: *const Batch, i: usize, x: i64, z: i64) f64 {
    const m = &park.world.get().map;
    const at = m.cellCenter(x, z);
    const far = land.waterWithin(m, x, z, thirsty_cells, false);
    return 0.15 * std.math.clamp((far - walk_cells) / (thirsty_cells - walk_cells), 0, 1) +
        0.5 * @min(1, safe.around(b, i, at.x, at.z, null));
}

/// The nearest ground to a cell where a nest fits, a few cells round it.
fn ledge(b: *const Batch, species: u8, region: i32, x: i64, z: i64) ?u32 {
    const m = &park.world.get().map;
    var r: i64 = 0;
    while (r <= 3) : (r += 1) {
        var dz: i64 = -r;
        while (dz <= r) : (dz += 1) {
            var dx: i64 = -r;
            while (dx <= r) : (dx += 1) {
                if (@max(@abs(dx), @abs(dz)) != r or !m.inBounds(x + dx, z + dz) or m.regionOf(x + dx, z + dz) != region) continue;
                if (usable(b, species, 0, x + dx, z + dz)) return @intCast(m.index(x + dx, z + dz));
            }
        }
    }
    return null;
}

/// Where a flyer ready to lay goes first (Matt, 2026-12-23: Quetzalcoatlus
/// "should be able to establish their nests in safe areas like mountains"):
/// high, steep, open ground away from bigger carnivores and rivals, in reach
/// of the father and of water. Null when she may lay where she is. Read from
/// the land as it stands, so nothing is stored and a mountain the player
/// raises counts. In a park she stays in her exhibit.
pub fn scout(b: *const Batch, i: usize, father: usize) ?u32 {
    const d = b.kernel.dinoRow(i);
    const p = &b.plans[i];
    if (!safe.choosy(b, d, p)) return null;
    const m = &park.world.get().map;
    const here = m.cellOf(d.x, d.z);
    const region = m.regionOf(here.x, here.z);
    return crest(b, i, d.x, d.z, region, father);
}

/// The best crag within reach of (x0, z0) for dinosaur `i`, in this region
/// and near the father if there is one. A flyer eats its catch there too
/// (`wildlife/flyer_hunt.zig`). Null if (x0, z0) is about as good.
pub fn crest(b: *const Batch, i: usize, x0: f64, z0: f64, region: i32, father: ?usize) ?u32 {
    const p = &b.plans[i];
    const m = &park.world.get().map;
    const here = m.cellOf(x0, z0);
    const own = crag(m, here.x, here.z) - drawback(b, i, here.x, here.z);
    if (own >= good) return null;
    const he = if (father) |row| b.kernel.dinoRow(row) else null;
    const territory = @import("territory.zig");
    var top = own + better;
    var best: ?u32 = null;
    const reach: i64 = @intFromFloat(scout_m / m.cellSize());
    var z = @max(0, @divTrunc(here.z - reach, stride) * stride);
    while (z <= @min(m.n - 1, here.z + reach)) : (z += stride) {
        var x = @max(0, @divTrunc(here.x - reach, stride) * stride);
        while (x <= @min(m.n - 1, here.x + reach)) : (x += stride) {
            const at = m.cellCenter(x, z);
            const gap = an.hyp(at.x - x0, at.z - z0);
            // The cheap tests first. Most of an island is low and flat.
            const most = 1 - 0.15 * gap / scout_m;
            if (gap > scout_m or most <= top or he != null and an.hyp(at.x - he.?.x, at.z - he.?.z) > father_m or m.regionOf(x, z) != region) continue;
            const flown = 0.15 * gap / scout_m;
            if (relief(m, x, z) - flown <= top or crag(m, x, z) - flown <= top) continue;
            // From here on the very cell, so that she agrees once she is there.
            const site = ledge(b, p.wild.species, region, x, z) orelse continue;
            const sx = @rem(@as(i64, site), m.n);
            const sz = @divTrunc(@as(i64, site), m.n);
            const value = crag(m, sx, sz) - flown;
            if (value <= top or std.mem.findScalar(i32, &p.refused, @intCast(site)) != null) continue;
            const to = m.cellCenter(sx, sz);
            if (b.kernel.env.reserve and territory.contestedAt(b, i, to.x, to.z)) continue;
            const net = value - drawback(b, i, sx, sz);
            if (net <= top) continue;
            top = net;
            best = site;
        }
    }
    return best;
}

/// Flies to the site she lays at next.
pub fn seek(r: *@import("behavior.zig").Routine) !bool {
    const b = r.turn.batch;
    if (r.plan.wild.breeding != .scouting or !safe.soars(b, r.d, r.plan) or r.turn.searches == 0 or b.ecology.storm) return false;
    const father = @import("breeding.zig").mate(b, r.id) orelse return false;
    return try r.routeTo(@intCast(scout(b, r.id, father) orelse return false), .patrol);
}

test "herd life: an overdue mother waits rather than nesting inside a trunk or across a fence, then lays on clear ground" {
    const fixture = @import("life_test.zig").Scene;
    const t = std.testing;
    const n = 128;
    var f = try fixture.init(true);
    defer f.deinit();
    const m = &park.world.get().map;
    const h = try f.founder("triceratops", 40, 40, false);
    _ = try f.founder("triceratops", 44, 40, true);
    const b = &f.s.population.?.herd;
    const hen = &b.plans[h.index].wild;
    hen.breed_days = hen.kind.profile().every;
    // A dry clearing behind a fence does not make a valid laying site.
    for (37..44) |z| {
        for (37..44) |x| {
            if (x >= 41) continue;
            _ = m.setCell(@intCast(z * n + x), 0, 0, park.map.TREE, 0, false);
        }
        _ = m.setEdge(1, @intCast(z * (n + 1) + 41), park.map.FENCE_HIGH);
    }
    try f.census();
    try t.expectEqual(0, b.ecology.nests.items.len);
    try t.expectEqual(hen.kind.profile().every, hen.breed_days);
    for (39..42) |z| for (37..40) |x| {
        _ = m.setCell(@intCast(z * n + x), 0, 0, 0, 0, false);
    };
    try f.census();
    try t.expectEqual(1, b.ecology.nests.items.len);
    const nest = b.ecology.nests.items[0];
    const x = nest.cell % n;
    const z = nest.cell / n;
    try t.expect(x < 40 and m.treeAt(x, z) == 0);
    try t.expect(usable(b, nest.species, nest.id, x, z));
    try t.expect(!usable(b, nest.species, 0, x, z));
    try t.expect(!usable(b, nest.species, nest.id, 40, 40));
    try t.expectEqual(0, hen.breed_days);
}

test "herd life: moving a nest keeps it off paths, cliff rims, adjacent giant trunks and overlapping clutches without charging" {
    const fixture = @import("life_test.zig").Scene;
    const t = std.testing;
    const n = 128;
    var f = try fixture.init(true);
    defer f.deinit();
    const m = &park.world.get().map;
    const s = &f.s;
    const first = try f.founder("brachiosaurus", 40, 40, false);
    _ = try f.founder("brachiosaurus", 46, 40, true);
    const b = &s.population.?.herd;
    const hen = &b.plans[first.index].wild;
    hen.breed_days = hen.kind.profile().every;
    try f.census();
    try t.expectEqual(1, b.ecology.nests.items.len);
    s.progress.mode = .park;
    const egg = b.ecology.nests.items[0];
    const cash = s.economy.?.cash;
    const place = @import("../wildlife/wildlife.zig").Action{ .move_nest = .{ .id = egg.id, .x = 60, .z = 60 } };
    for ([_]u8{ park.map.PATH, park.map.ROAD, park.map.TRACK }) |flag| {
        _ = m.setCell(60 * n + 60, flag, 0, 0, 0, false);
        try t.expectError(error.HatchSiteBlocked, s.submit(.{ .wildlife = place }));
    }
    _ = m.setCell(60 * n + 60, 0, 0, 0, 0, false);
    _ = m.setCell(60 * n + 61, 0, 0, park.map.TREE_GIANT, 0, false);
    try t.expectError(error.HatchSiteBlocked, s.submit(.{ .wildlife = place }));
    _ = m.setCell(60 * n + 61, park.map.WATER, 0, 0, 0, false);
    try t.expectError(error.HatchSiteBlocked, s.submit(.{ .wildlife = place }));
    try t.expectEqual(egg.cell, b.ecology.nests.items[0].cell);
    try t.expectEqual(cash, s.economy.?.cash);
    _ = m.setCell(60 * n + 61, 0, 0, 0, 0, false);
    try s.submit(.{ .wildlife = place });
    try t.expectEqual(60 * n + 60, b.ecology.nests.items[0].cell);
    try t.expectEqual(cash - 500, s.economy.?.cash);
}
