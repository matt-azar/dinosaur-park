//! Seasonal stocks of leaves, pasture and fruit. Only plants touched
//! by an animal or the player need a record. Keep them in cell order.
const std = @import("std");
const park = @import("park");
const alloc = park.storage.host.allocator;
const an = park.animals;
const Sim = @import("simulation.zig").Simulation;
const Batch = @import("dinos.zig").DinoBatch;
const Plan = @import("dinos.zig").Plan;
const Plant = @import("ecology.zig").Plant;
const clock = @import("clock.zig");

fn index(b: *const Batch, cell: i32) usize {
    const rows = b.ecology.plants.items;
    var lo: usize = 0;
    var hi = rows.len;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        if (rows[mid].cell < cell) lo = mid + 1 else hi = mid;
    }
    return lo;
}

fn growth(b: *const Batch, row: *Plant) void {
    const t = b.kernel.pasture.clock;
    if (row.dead) return;
    const elapsed = @max(0, t - row.last) / b.kernel.tune.Game_DAY_LENGTH;
    const under = std.math.clamp((0.4 - row.leaves) * 8, 0, elapsed);
    row.strain = std.math.clamp(row.strain + (2 * under - elapsed) / 8, 0, 1);
    row.leaves = @min(1, row.leaves + elapsed / 8);
    row.fruit = @min(1, row.fruit + elapsed / 12);
    row.last = t;
}

fn now(b: *const Batch, cell: i32) Plant {
    const at = index(b, cell);
    const rows = b.ecology.plants.items;
    var row = if (at < rows.len and rows[at].cell == cell) rows[at] else Plant{ .cell = cell, .last = b.kernel.pasture.clock };
    growth(b, &row);
    return row;
}

/// GrazeMarks uses lost foliage and vigor to draw a thinning tree.
pub fn damage(b: *const Batch, cell: i32) [2]f32 {
    if (b.ecology.plants.items.len == 0) return .{ 0, 0 };
    const row = now(b, cell);
    if (row.dead) return .{ 1, 1 };
    return .{ @floatCast(1 - row.leaves), @floatCast(row.strain * 0.85) };
}

fn update(b: *Batch, row: Plant) !void {
    const at = index(b, row.cell);
    const rows = &b.ecology.plants;
    if (at < rows.items.len and rows.items[at].cell == row.cell)
        rows.items[at] = row
    else
        try rows.insert(alloc, at, row);
}

fn tree(cell: i32) u8 {
    const m = &park.world.get().map;
    if (cell < 0 or cell >= m.n * m.n) return 0;
    return m.treeAt(@rem(cell, m.n), @divTrunc(cell, m.n));
}

pub fn forageLeft(s: *const Sim, cell: i32) f64 {
    if (s.population == null or tree(cell) != 1) return 0;
    var rng = park.rng.at(park.world.get().seed, @intCast(cell), 0, 0x6672756974);
    if (rng.float() >= 0.25) return 0;
    const row = now(&s.population.?.herd, cell);
    return if (row.dead) 0 else row.fruit;
}

pub fn takeForage(s: *Sim, cell: i32, want: f64) !f64 {
    if (!std.math.isFinite(want) or want < 0) return error.InvalidForage;
    const got = @min(forageLeft(s, cell), want);
    if (got <= 0) return 0;
    const b = &s.population.?.herd;
    var row = now(b, cell);
    row.fruit -= got;
    try update(b, row);
    return got;
}

pub fn tend(s: *Sim) void {
    if (s.time.tick % clock.HZ != 0) return;
    const b = &s.population.?.herd;
    const rows = &b.ecology.plants;
    const g = an.Ground.now();
    var used: usize = 0;
    for (rows.items) |item| {
        var row = item;
        if (tree(row.cell) == 0) continue;
        if (row.dead) {
            // A snag stands for four days, then the sapling waits twelve
            // more days and needs a patch of grass at least 60% full.
            const age = (b.kernel.pasture.clock - row.last) / b.kernel.tune.Game_DAY_LENGTH;
            const x = @rem(row.cell, g.n());
            const z = @divTrunc(row.cell, g.n());
            if (age >= 16 and b.kernel.grass().at(g, x, z) >= 0.6) row = .{ .cell = row.cell, .leaves = 0.3, .last = b.kernel.pasture.clock };
        } else {
            var fresh = row;
            growth(b, &fresh);
            if (fresh.strain >= 1) {
                row = .{ .cell = row.cell, .last = fresh.last, .leaves = 0, .fruit = 0, .strain = 1, .dead = true };
                b.ecology.lost_trees +|= 1;
                if (b.kernel.env.reserve) b.ecology.records.today.trees +|= 1;
            } else if (fresh.leaves >= 1 and fresh.fruit >= 1 and fresh.strain == 0) continue;
        }
        rows.items[used] = row;
        used += 1;
    }
    rows.shrinkRetainingCapacity(used);
}

pub const Site = struct { goal: i32, plant: i32 };

pub fn browse(b: *const Batch, d: *const an.Dino, p: *const Plan, r: i32, reach: i32) ?Site {
    const g = an.Ground.now();
    const m = g.m;
    const cx = g.cellOf(d.x);
    const cz = g.cellOf(d.z);
    const tall = p.wild.kind == .brachiosaurus and d.growth >= 0.4;
    var score: f64 = -1e9;
    var best: ?Site = null;
    var x = @max(0, cx - reach);
    while (x <= @min(g.n() - 1, cx + reach)) : (x += 1) {
        var z = @max(0, cz - reach);
        while (z <= @min(g.n() - 1, cz + reach)) : (z += 1) {
            const kind = m.treeAt(x, z);
            if (kind == 0 or (kind == 2 and !tall) or m.regionAt(x, z) != r) continue;
            const cell: i32 = @intCast(m.index(x, z));
            if (std.mem.findScalar(i32, &p.refused, cell) != null) continue;
            const row = now(b, cell);
            if (row.dead or row.leaves < 0.25) continue;
            const dist = an.hyp(g.center(x) - d.x, g.center(z) - d.z);
            const value = 50 * row.leaves - dist + @as(f64, if (kind == 2) 8 else 0);
            if (value <= score) continue;
            // Stand on the nearest open side instead of walking through
            // a trunk. The mouth check runs again on arrival.
            var goal: i32 = -1;
            var gap = std.math.inf(f64);
            for ([_][2]i32{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } }) |side| {
                const gx = x + side[0];
                const gz = z + side[1];
                if (m.regionAt(gx, gz) != r or !m.isWalkable(gx, gz) or m.fenceBetween(x, z, gx, gz) != park.map.FENCE_NONE) continue;
                const at: i32 = @intCast(m.index(gx, gz));
                if (std.mem.findScalar(i32, &p.refused, at) != null) continue;
                const distance = an.hyp(g.center(gx) - d.x, g.center(gz) - d.z);
                if (distance < gap) {
                    gap = distance;
                    goal = at;
                }
            }
            if (goal < 0) continue;
            best = .{ .goal = goal, .plant = cell };
            score = value;
        }
    }
    return best;
}

pub fn pasture(b: *Batch, d: *const an.Dino, p: *const Plan, r: i32, rng: *park.rng.Rng) ?i32 {
    const g = an.Ground.now();
    const cx = g.cellOf(d.x);
    const cz = g.cellOf(d.z);
    const grass = b.kernel.grass();
    if (grass.at(g, cx, cz) >= 0.25) return @intCast(g.m.index(cx, cz));
    const reach: i32 = if (d.hunger > 0.85) 60 else if (d.hunger > 0.7) 28 else 9;
    const width: u64 = @intCast(2 * reach + 1);
    var best: ?i32 = null;
    var top: f64 = 0;
    for (0..32) |_| {
        const x = cx + @as(i32, @intCast(rng.below(width))) - reach;
        const z = cz + @as(i32, @intCast(rng.below(width))) - reach;
        if (g.regionAt(x, z) != r or !g.walkable(x, z)) continue;
        const id: i32 = @intCast(g.m.index(x, z));
        if (std.mem.findScalar(i32, &p.refused, id) != null) continue;
        const distance = an.hyp(g.center(x) - d.x, g.center(z) - d.z);
        const value = grass.at(g, x, z) - 0.008 * distance;
        if (value <= top) continue;
        top = value;
        best = id;
    }
    return best;
}

pub fn eat(b: *Batch, d: *an.Dino, p: *const Plan, dt: f64) !bool {
    const g = an.Ground.now();
    const w = &p.wild;
    if (w.food_cell < 0) return false;
    const x = @rem(w.food_cell, g.n());
    const z = @divTrunc(w.food_cell, g.n());
    const at = g.m.cellCenter(x, z);
    const grazing = w.food == .grass;
    if (an.hyp(d.x - at.x, d.z - at.z) > @max(g.cell(), d.head_front) + @as(f64, if (grazing) 1 else 3) or !g.clear(d.x, d.z, at.x, at.z)) return false;
    const stomach = p.food_kg * (0.25 + 0.75 * d.growth) * @max(0.01, d.meal);
    const giant = !grazing and tree(w.food_cell) == 2;
    const wanted = stomach * @min(d.hunger, dt / 20 * @as(f64, if (giant) 1.8 else 1));
    const kg = if (grazing)
        b.kernel.grass().graze(g, x, z, wanted / 90) * 90
    else blk: {
        if (tree(w.food_cell) == 0) return false;
        var row = now(b, w.food_cell);
        if (row.dead) return false;
        const cap: f64 = if (giant) 1750 else 350;
        const got = @min(wanted, row.leaves * cap);
        row.leaves = @max(0, row.leaves - got / cap);
        try update(b, row);
        break :blk got;
    };
    d.hunger = @max(0, d.hunger - kg / stomach);
    return kg >= wanted * 0.3 and d.hunger > 0.02;
}
