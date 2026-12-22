//! Nest centers use the same cell for drawing, egg theft, picking and hatching.
//! A tree is passable to a walking animal. Its trunk still occupies ground.
const std = @import("std");
const park = @import("park");
const Batch = @import("dinos.zig").DinoBatch;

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
