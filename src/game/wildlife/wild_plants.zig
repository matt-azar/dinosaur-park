//! Seasonal stocks of leaves, pasture and fruit. Only plants touched
//! by an animal or the player need a record. Keep them in cell order.
const std = @import("std");
const park = @import("park");
const alloc = park.storage.host.allocator;
const an = park.animals;
const Sim = @import("../simulation/simulation.zig").Simulation;
const Batch = @import("../dinosaurs/dinos.zig").DinoBatch;
const Plan = @import("../dinosaurs/dinos.zig").Plan;
const Plant = @import("../dinosaurs/ecology.zig").Plant;
const clock = @import("../../integration/clock.zig");
const niche = @import("niche.zig");
const cropping = @import("cropping.zig");
const risk = @import("../dinosaurs/risk.zig");
const trek = @import("../dinosaurs/trek.zig");

/// Grass on a full patch of pasture, kilograms.
pub const patch_kg = 90;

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

pub fn growth(b: *const Batch, row: *Plant) void {
    const t = b.kernel.pasture.clock;
    if (!row.alive()) return;
    const elapsed = @max(0, t - row.last) / b.kernel.tune.Game_DAY_LENGTH;
    const under = std.math.clamp((0.4 - row.leaves) * 8, 0, elapsed);
    // A stripped sapling has no reserves. One bare spell can kill it.
    const young = row.stage == .sapling;
    const frail = if (young) 4 - 3 * row.fruit else 1;
    row.strain = std.math.clamp(row.strain + (2 * under * frail - elapsed) / 8, 0, 1);
    row.leaves = @min(1, row.leaves + elapsed / 8);
    row.fruit = @min(1, row.fruit + elapsed / @as(f64, if (young) sapling_days else 12));
    row.last = t;
}

pub fn now(b: *const Batch, cell: i32) Plant {
    const at = index(b, cell);
    const rows = b.ecology.plants.items;
    var row = if (at < rows.len and rows[at].cell == cell) rows[at] else Plant{ .cell = cell, .last = b.kernel.pasture.clock };
    growth(b, &row);
    return row;
}

/// Growing days from a sapling to a full-grown tree.
pub const sapling_days = 20;

/// Kilograms of leaves on an ordinary tree, by its size.
fn leafage(row: *const Plant) f64 {
    if (row.stage != .sapling) return leaves_kg;
    const size = @import("woodland.zig").sizeOf(row.fruit);
    return leaves_kg * size * size;
}

pub fn snag(b: *const Batch, cell: i32) bool {
    return now(b, cell).stage == .snag;
}

/// GrazeMarks uses lost foliage and vigor to draw a thinning tree.
pub fn damage(b: *const Batch, cell: i32) [2]f32 {
    if (b.ecology.plants.items.len == 0) return .{ 0, 0 };
    const row = now(b, cell);
    if (!row.alive()) return .{ 1, 1 };
    return .{ @floatCast(1 - row.leaves), @floatCast(row.strain * 0.85) };
}

pub fn update(b: *Batch, row: Plant) !void {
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

/// The fruit and nuts on a tree, 0 to 1. One in four bears any.
fn fruit(b: *const Batch, cell: i32) f64 {
    if (tree(cell) != 1) return 0;
    var rng = park.rng.at(park.world.get().seed, @intCast(cell), 0, 0x6672756974);
    if (rng.float() >= 0.25) return 0;
    const row = now(b, cell);
    return if (row.stage != .growing) 0 else row.fruit;
}

pub fn forageLeft(s: *const Sim, cell: i32) f64 {
    return if (s.population == null) 0 else fruit(&s.population.?.herd, cell);
}

/// Leaves on an ordinary tree and on a giant one, kilograms.
const leaves_kg = 350;
const giant_kg = 1750;
/// Fruit under a tree in full crop: five handfuls (`forage.handful`).
const fruit_kg = 35;

/// The best tree a goat or pig can feed from where it stands, and how much
/// it has left, 0 to 1. A goat strips the leaves within its reach. A pig
/// roots for the fruit and nuts on the ground.
pub const Fodder = struct { cell: i32 = -1, left: f64 = 0 };
pub fn fodder(b: *const Batch, a: *const an.Stock, cx: i32, cz: i32) Fodder {
    const m = &park.world.get().map;
    var best: Fodder = .{};
    for ([_]i32{ -1, 0, 1 }) |dz| for ([_]i32{ -1, 0, 1 }) |dx| {
        if (!m.inBounds(cx + dx, cz + dz) or m.treeAt(cx + dx, cz + dz) != 1) continue;
        // `canStep` within one cell would ask about the fence along its edge.
        if ((dx != 0 or dz != 0) and !m.canStep(cx, cz, cx + dx, cz + dz)) continue;
        const cell: i32 = @intCast(m.index(cx + dx, cz + dz));
        const left = if (a.kind == park.spatial.PIG) fruit(b, cell) else blk: {
            const row = now(b, cell);
            break :blk if (row.alive()) row.leaves else 0;
        };
        if (left > best.left) best = .{ .cell = cell, .left = left };
    };
    return best;
}

/// Takes up to `kg` of it. What it got.
pub fn strip(b: *Batch, a: *const an.Stock, cell: i32, kg: f64) !f64 {
    var row = now(b, cell);
    const pig = a.kind == park.spatial.PIG;
    if (if (pig) row.stage != .growing else !row.alive()) return 0;
    const left = if (pig) &row.fruit else &row.leaves;
    const cap: f64 = if (pig) fruit_kg else leafage(&row);
    const got = @min(kg, left.* * cap);
    left.* = @max(0, left.* - got / cap);
    try update(b, row);
    return got;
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
    var used: usize = 0;
    for (rows.items) |item| {
        var row = item;
        if (row.seed() != (tree(row.cell) == 0)) continue;
        if (row.alive()) {
            var fresh = row;
            growth(b, &fresh);
            if (fresh.strain >= 1) {
                row = .{ .cell = row.cell, .last = fresh.last, .leaves = 0, .fruit = 0, .strain = 1, .stage = .snag };
                b.ecology.lost_trees +|= 1;
                if (b.kernel.env.reserve) b.ecology.records.today.trees +|= 1;
            } else if (row.stage == .growing and fresh.leaves >= 1 and fresh.fruit >= 1 and fresh.strain == 0) continue;
        }
        rows.items[used] = row;
        used += 1;
    }
    rows.shrinkRetainingCapacity(used);
}

pub const Site = struct { goal: i32, plant: i32 };

fn reachesGiants(d: *const an.Dino, p: *const Plan) bool {
    // ParkMap.GIANT_REACH is the mouth height in metres. Age alone
    // cannot tell a tall calf from a slight, newly grown browser.
    return !d.has(park.spatial.CARNIVORE) and @import("wild_water.zig").head(p, d) >= 7;
}

const Choice = struct {
    site: ?Site = null,
    score: f64 = std.math.inf(f64),
    leafy: bool = false,
};

/// Dinosaur._go_browse searches the local ten-cell patch first. A leafy
/// giant takes priority for animals that can reach it. Only widen a
/// regular browser's search when hungry or the nearby foliage is thin.
pub fn browse(b: *const Batch, d: *const an.Dino, p: *const Plan, r: i32, reach: i32) ?Site {
    const g = an.Ground.now();
    const m = g.m;
    const cx, const cz = trek.ahead(b, d, p) orelse .{ g.cellOf(d.x), g.cellOf(d.z) };
    const tall = reachesGiants(d, p);
    const threshold: f64 = if (d.hunger >= 0.6) 0.25 else 0.4;
    var giant = Choice{};
    var nearest = Choice{};
    var best = Choice{};
    const inner = @min(reach, 10);
    for ([_]i32{ inner, reach }, 0..) |radius, pass| {
        if (pass == 1 and (inner == reach or (!tall and (nearest.leafy or (nearest.site == null and d.hunger <= 0.5))))) break;
        var z = @max(0, cz - radius);
        while (z <= @min(g.n() - 1, cz + radius)) : (z += 1) {
            var x = @max(0, cx - radius);
            while (x <= @min(g.n() - 1, cx + radius)) : (x += 1) {
                if (pass == 1 and @abs(z - cz) <= inner and @abs(x - cx) <= inner) continue;
                const kind = m.treeAt(x, z);
                if (kind == 0 or (kind == 2 and !tall) or m.regionAt(x, z) != r) continue;
                const cell: i32 = @intCast(m.index(x, z));
                if (std.mem.findScalar(i32, &p.refused, cell) != null) continue;
                const row = now(b, cell);
                if (!row.alive() or row.leaves < threshold) continue;
                const sq = row.leaves * row.leaves;
                const score = @as(f64, @floatFromInt((x - cx) * (x - cx) + (z - cz) * (z - cz) + 4)) / (sq * sq);
                if (score >= best.score and (kind != 2 or score >= giant.score)) continue;
                // Reject a boxed-in crown before committing to it. For
                // diagonals require both routes around the corner clear.
                var goal: i32 = -1;
                var gap = std.math.inf(f64);
                for ([_][2]i32{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 }, .{ 1, 1 }, .{ 1, -1 }, .{ -1, 1 }, .{ -1, -1 } }) |side| {
                    const gx = x + side[0];
                    const gz = z + side[1];
                    if (m.regionAt(gx, gz) != r or !m.canStep(gx, gz, x, z)) continue;
                    const at: i32 = @intCast(m.index(gx, gz));
                    if (std.mem.findScalar(i32, &p.refused, at) != null) continue;
                    const distance = an.hyp(g.center(gx) - d.x, g.center(gz) - d.z);
                    if (distance < gap) {
                        gap = distance;
                        goal = at;
                    }
                }
                if (goal < 0) continue;
                const pick = Choice{ .site = .{ .goal = goal, .plant = cell }, .score = score, .leafy = row.leaves >= 0.6 };
                if (score < best.score) best = pick;
                if (kind == 2 and score < giant.score) giant = pick;
            }
        }
        if (pass == 0) nearest = best;
    }
    if (giant.leafy) return giant.site;
    if (nearest.leafy) return nearest.site;
    if (nearest.site != null or d.hunger > 0.5) return best.site;
    return giant.site;
}

/// Whether the grass within about 20 m is grazed off: no more than one spot
/// in ten is worth a bite. A grazer that lives on grass turns to leaves then.
pub fn grazedOff(b: *const Batch, d: *const an.Dino, r: i32) bool {
    const g = an.Ground.now();
    const cx = g.cellOf(d.x);
    const cz = g.cellOf(d.z);
    const grass = b.kernel.grass();
    var ground: usize = 0;
    var green: usize = 0;
    var z = cz - 9;
    while (z <= cz + 9) : (z += 3) {
        var x = cx - 9;
        while (x <= cx + 9) : (x += 3) {
            if (g.regionAt(x, z) != r or !g.walkable(x, z)) continue;
            ground += 1;
            green += @intFromBool(grass.at(g, x, z) >= 0.25);
        }
    }
    return green * 10 <= ground;
}

pub fn pasture(b: *Batch, d: *const an.Dino, p: *const Plan, r: i32, rng: *park.rng.Rng) ?i32 {
    const g = an.Ground.now();
    const onward = trek.ahead(b, d, p);
    var cx, var cz = onward orelse .{ g.cellOf(d.x), g.cellOf(d.z) };
    const grass = b.kernel.grass();
    const gap = cropping.dinosaurReach(d);
    const fresh = p.crop.fresh(d.x, d.z, gap, cropping.dinosaur_s);
    if (fresh and onward == null and grass.at(g, cx, cz) >= 0.25) return @intCast(g.m.index(cx, cz));
    const reserve = b.kernel.env.reserve;
    const far = if (reserve) @import("../dinosaurs/herd.zig").critical(b, d) else d.hunger > 0.85;
    var reach: i32 = if (far) 60 else if (d.hunger > 0.7) 28 else 9;
    // A mother feeds round her clutch until she is hungry.
    if (d.hunger <= 0.7) if (@import("../dinosaurs/brood.zig").clutch(b, d, p.wild.species)) |nest| {
        cx = @rem(nest, g.n());
        cz = @divTrunc(nest, g.n());
        reach = 7;
    };
    const width: u64 = @intCast(2 * reach + 1);
    var best: ?i32 = null;
    // In a reserve a distant lush patch beats the scraps underfoot.
    // Keep the closer, denser search inside narrow park exhibits.
    const bare: f64 = if (reserve) 0.25 else 0;
    var top = bare;
    const attempts: usize = if (reserve) 8 else 32;
    // The hungrier, the less it minds ground where its herd was attacked.
    const who = @import("../dinosaurs/memory.zig").hunter(b, p);
    const wary = an.care(d.thirst, d.hunger);
    for (0..attempts) |_| {
        const x = cx + @as(i32, @intCast(rng.below(width))) - reach;
        const z = cz + @as(i32, @intCast(rng.below(width))) - reach;
        if (g.regionAt(x, z) != r or !g.walkable(x, z)) continue;
        const id: i32 = @intCast(g.m.index(x, z));
        if (std.mem.findScalar(i32, &p.refused, id) != null) continue;
        // The spot it has just cropped is no fresh ground.
        if (!fresh and an.hyp(g.center(x) - p.crop.x, g.center(z) - p.crop.z) < gap) continue;
        const bias = if (reserve) rng.float() * 0.1 else -0.008 * an.hyp(g.center(x) - d.x, g.center(z) - d.z);
        // Starving, it takes the grass wherever it grows.
        const suited = if (far) 0 else 0.25 * niche.suit(g.m, .{ .dinosaur = p.wild.kind }, x, z);
        // A big grazer leaves a crag's grass to goats unless it is starving.
        if (d.hunger <= 0.85 and an.bulk(d) >= 0.3 and g.m.grade(x, z, 1) >= 0.8) continue;
        const lush = grass.at(g, x, z);
        const value = lush + bias + suited - wary * risk.dread(b, who, g.center(x), g.center(z));
        if (lush + bias <= bare or value <= top) continue;
        top = value;
        best = id;
    }
    return best;
}

pub fn eat(b: *Batch, d: *an.Dino, p: *Plan, dt: f64) !bool {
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
    // The player may have replaced an ordinary tree on the walk over.
    if (giant and !reachesGiants(d, p)) return false;
    const time = if (grazing) p.crop.take(d.x, d.z, cropping.dinosaurReach(d), cropping.dinosaur_s, dt) else dt;
    if (time <= 0) return false;
    const wanted = stomach * @min(d.hunger, time / @import("../dinosaurs/needs.zig").plants_s * @as(f64, if (giant) 1.8 else 1));
    const kg = if (grazing)
        b.kernel.grass().graze(g, x, z, wanted / patch_kg) * patch_kg
    else blk: {
        if (tree(w.food_cell) == 0) return false;
        var row = now(b, w.food_cell);
        if (!row.alive()) return false;
        const cap: f64 = if (giant) giant_kg else leafage(&row);
        const got = @min(wanted, row.leaves * cap);
        row.leaves = @max(0, row.leaves - got / cap);
        try update(b, row);
        break :blk got;
    };
    d.hunger = @max(0, d.hunger - kg / stomach);
    return kg >= wanted * 0.3 and d.hunger > 0.02;
}
