//! Woods that spread and shrink in a reserve (Matt, 2026-12-23). Trees seed
//! the ground around them, seedlings come up where grazers leave the grass
//! alone, saplings grow, and old trees die, more of them in a drought. How
//! damp the ground is (`forest.support`) sets how many trees it can hold, so
//! an island never fills up with trees the renderer has to draw.
//!
//! Matt asked that this cost as little frame rate as possible. A change of
//! trees is an edit of the map, so they are saved up and ride along with the
//! steps of the lakes, which edit the map and redraw the ground on a thread
//! anyway (`lakes.advance`). With still lakes they get one edit a day.
//! Deciding what seeds and dies takes one strip of the island a second.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const Plant = @import("../dinosaurs/ecology.zig").Plant;
const Draft = @import("../../world/edit.zig").Draft;
const forest = @import("../../world/generation/forest.zig");
const scenery = @import("../../presentation/scenery.zig");
const plants = @import("wild_plants.zig");
const lakes = @import("../../world/lakes.zig");
const trees = @import("wild_trees.zig");
const HZ = @import("../../integration/clock.zig").HZ;

test {
    _ = @import("woodland_test.zig");
}

/// Growing days a dead tree stands, and a seed lies before it comes up.
const snag_days = 4;
const seed_days = 12;
/// Days an ordinary tree lives where it has room and rain.
const life_days = 200.0;
/// Days between the seeds of one tree that land on some ground.
const seeding_days = 3.0;
/// A seedling comes up through at least this much grass. Grazers eat or
/// trample it on ground they keep shorter.
const least_grass = 0.6;
/// Sizes a sapling is drawn at on its way to full growth.
const steps = 8;
/// Cells around a tree that share its light and water (`forest.support`).
const around = 6;

const stream = 0x776f6f646c616e64;

/// Only where the lakes move too. A park keeps the trees its owner planted.
pub fn lives(s: *const Sim) bool {
    return s.hasLakes();
}

/// The share of its full height a sapling has at `growth`, 0 to 1.
pub fn sizeOf(growth: f64) f64 {
    return 0.2 + 0.8 * std.math.clamp(growth, 0, 1);
}

fn stepOf(growth: f64) u8 {
    return @intFromFloat(@floor(std.math.clamp(growth, 0, 1) * steps));
}

fn support(s: *const Sim, x: usize, z: usize) f64 {
    const m = &park.world.get().map;
    const cx: i64 = @intCast(x);
    const cz: i64 = @intCast(z);
    return forest.support(s.input.seed, s.climate(), x, z, m.cellHeight(cx, cz) - m.water_level, m.cellSlope(cx, cz));
}

fn dayTicks(s: *const Sim) u64 {
    return @intFromFloat(s.population.?.herd.kernel.tune.Game_DAY_LENGTH * HZ);
}

pub fn advance(s: *Sim) !void {
    if (s.time.tick % HZ != 0) return;
    const day = dayTicks(s);
    const at = s.time.tick % day;
    const n: u64 = @intCast(park.world.get().map.n);
    for (at * n / day..(at + HZ) * n / day) |z| try strip(s, @intCast(z), s.time.tick / day);
    // Half a day without a step of the lakes, and the trees go alone.
    if (at != 0 or !try collect(s, null)) return;
    var draft = try Draft.init(s);
    defer draft.deinit();
    if (!try collect(s, &draft)) return;
    draft.level(s) catch |err| if (err != error.NoChange) return err;
}

/// Add every change that is due to a draft on its way to the map.
pub fn ride(s: *Sim, draft: *Draft) !void {
    _ = try collect(s, draft);
}

/// One row of cells, once a day: which trees die of age, drought or crowding,
/// and where the others drop seeds that take.
fn strip(s: *Sim, z: usize, day: u64) !void {
    const m = &park.world.get().map;
    const n: usize = @intCast(m.n);
    const b = &s.population.?.herd;
    const drought = std.math.clamp(s.lakes.due / lakes.lowest_m, 0, 1);
    for (0..n) |x| {
        const cell = z * n + x;
        // Giants outlive every reserve. Only browsing kills them.
        if (m.tree[cell] != park.map.TREE) continue;
        const row = plants.now(b, @intCast(cell));
        if (row.stage != .growing) continue;
        var rng = park.rng.at(s.input.seed, cell, day, stream);
        const room = support(s, x, z);
        const cover = m.treeFraction(@intCast(x), @intCast(z), around);
        const crowding = @max(0, cover / @max(room, 0.02) - 1);
        if (rng.float() < (1 + 2 * drought * drought + 2 * @min(crowding, 3)) / life_days) {
            var dead = row;
            dead.stage = .snag;
            dead.leaves = 0;
            dead.fruit = 0;
            dead.strain = 1;
            dead.last = b.kernel.pasture.clock;
            try plants.update(b, dead);
            continue;
        }
        // Few seeds take in a drought.
        if (row.leaves < 0.5 or rng.float() >= (1 - 0.8 * drought) / seeding_days) continue;
        // Most fall close by. Birds carry the rest.
        const far = if (rng.float() < 0.12) rng.range(8, 40) else rng.range(1.5, 7);
        const angle = rng.float() * std.math.tau;
        const tx = @as(i64, @intCast(x)) + @as(i64, @intFromFloat(@round(far * @cos(angle))));
        const tz = @as(i64, @intCast(z)) + @as(i64, @intFromFloat(@round(far * @sin(angle))));
        if (!open(s, tx, tz)) continue;
        const there = support(s, @intCast(tx), @intCast(tz));
        if (there <= 0 or rng.float() >= 1 - m.treeFraction(tx, tz, around) / there) continue;
        const spot: i32 = @intCast(m.index(tx, tz));
        if (plants.now(b, spot).seed()) continue;
        try plants.update(b, .{ .cell = spot, .last = b.kernel.pasture.clock, .leaves = 0, .fruit = 0, .stage = .seed });
    }
}

/// Whether a seed has a place here: bare land, clear of other trees, camps,
/// buildings and the helicopter's pad.
fn open(s: *const Sim, x: i64, z: i64) bool {
    const m = &park.world.get().map;
    if (!m.inBounds(x, z) or !@import("../../world/edit_scenery.zig").plantable(m, x, z)) return false;
    const room = support(s, @intCast(x), @intCast(z));
    if (m.treeFraction(x, z, if (room > 0.12) 1 else if (room > 0.05) 2 else 3) > 0) return false;
    return clearOfCamp(s, x, z);
}

/// Room for a tree beside camps, buildings and the helicopter's pad.
pub fn clearOfCamp(s: *const Sim, x: i64, z: i64) bool {
    const m = &park.world.get().map;
    for (s.survival.sites.items) |site| {
        if (@abs(@rem(site.cell, m.n) - x) <= 4 and @abs(@divTrunc(site.cell, m.n) - z) <= 4) return false;
    }
    if (s.catalog) |*catalog| for (s.buildings.rows.items) |e| {
        const w, const d = e.size(catalog.data());
        if (x >= @as(i64, e.site.x) - 5 and x < @as(i64, e.site.x) + w + 5 and
            z >= @as(i64, e.site.z) - 5 and z < @as(i64, e.site.z) + d + 5) return false;
    };
    const pad: i64 = s.survival.outpost.pad;
    if (pad != 0 and @abs(@rem(pad, m.n) - x) <= 8 and @abs(@divTrunc(pad, m.n) - z) <= 8) return false;
    return true;
}

/// What waits to change on the map. With a draft, puts all of it there. With
/// none, tells whether some of it has waited for half a day.
fn collect(s: *Sim, draft: ?*Draft) !bool {
    const b = &s.population.?.herd;
    const m = &park.world.get().map;
    const g = park.animals.Ground.now();
    const n: usize = @intCast(m.n);
    const day = b.kernel.tune.Game_DAY_LENGTH;
    const clock = b.kernel.pasture.clock - @as(f64, if (draft == null) 0.5 * day else 0);
    const rows = &b.ecology.plants;
    var found = false;
    var saplings = false;
    var sprouts: std.ArrayList(usize) = .empty;
    defer sprouts.deinit(s.allocator);
    var used: usize = 0;
    for (rows.items) |row| {
        const age = (clock - row.last) / day;
        const x: i32 = @intCast(@rem(row.cell, m.n));
        const z: i32 = @intCast(@divTrunc(row.cell, m.n));
        switch (row.stage) {
            .growing => {},
            .sapling => saplings = true,
            .snag => if (age >= snag_days) {
                found = true;
                if (draft) |d| try d.paint(.{ .tool = .clear, .x = @intCast(x), .z = @intCast(z) });
            },
            .seed => if (age >= seed_days) {
                // The map has no rocks. Only a draft knows where they lie.
                if (draft) |d| if (d.changed[@intCast(row.cell)].existing_rock) continue;
                if (!open(s, x, z) or b.kernel.grass().at(g, x, z) < least_grass) continue;
                // Something stands on it for now.
                if (!trees.occupied(s, row.cell)) try sprouts.append(s.allocator, @intCast(row.cell));
            },
            .giant_seed => if (age >= seed_days and trees.giantFits(s, row.cell) and !trees.occupied(s, row.cell)) {
                found = true;
                if (draft) |d| d.paint(.{ .tool = .giant_tree, .x = @intCast(x), .z = @intCast(z) }) catch |err| switch (err) {
                    error.SceneryBlocked, error.GiantTooClose => {},
                    else => return err,
                };
            },
        }
        rows.items[used] = row;
        used += 1;
    }
    rows.shrinkRetainingCapacity(used);
    found = found or sprouts.items.len != 0;
    const d = draft orelse {
        if (found or !saplings) return found;
        for (s.scenery.rows) |row| {
            const cell = treeCell(n, row) orelse continue;
            const plant = plants.now(b, @intCast(cell));
            if (plant.stage == .sapling and grownRow(s, m.field.heights, cell, row, plant.fruit - 0.5 / @as(f64, plants.sapling_days)).height > row.height * 1.001) return true;
        }
        return false;
    };
    // Which tree stands on each cell, so a sprout looks only around itself.
    const standing = try s.allocator.alloc(u32, if (sprouts.items.len == 0) 0 else n * n);
    defer s.allocator.free(standing);
    @memset(standing, none);
    for (s.scenery.rows, 0..) |row, i| {
        const cell = treeCell(n, row) orelse continue;
        if (standing.len != 0 and row.kind != .giant) standing[cell] = @intCast(i);
        if (!saplings) continue;
        const plant = plants.now(b, @intCast(cell));
        // Trees stand where they are drawn, so a sapling under a new lake or
        // a player's axe is out of the draft already.
        if (plant.stage != .sapling or d.changed[cell].op != .keep) continue;
        const next = grownRow(s, d.grid.heights, cell, row, plant.fruit);
        if (next.height <= row.height * 1.001 and plant.fruit < 1) continue;
        try d.grow(cell, next);
        found = true;
    }
    for (sprouts.items) |sprout| {
        // Two that come up at once side by side: the first keeps the place.
        const x = sprout % n;
        const z = sprout / n;
        const beside = for (z -| 1..@min(n, z + 2)) |j| {
            if (std.mem.findNone(u8, d.grid.tree[j * n + (x -| 1) .. j * n + @min(n, x + 2)], &.{0}) != null) break true;
        } else false;
        if (beside or d.changed[sprout].op != .keep) continue;
        const parent = nearest(s.scenery.rows, standing, n, sprout) orelse forest.treeRow(s.input.seed, n, m.cellSize(), d.grid.heights, sprout, park.map.TREE);
        try d.grow(sprout, grownRow(s, d.grid.heights, sprout, parent, 0));
    }
    d.natural = true;
    return found;
}

/// No tree on a cell.
const none = std.math.maxInt(u32);
/// Cells a seed can come from, a little more than birds carry one.
const farthest = 48;

/// The tree closest to a cell, searched outward in rings.
fn nearest(rows: []const scenery.Row, standing: []const u32, n: usize, cell: usize) ?scenery.Row {
    const size = park.world.get().map.cellSize();
    const x = cell % n;
    const z = cell / n;
    var far = std.math.inf(f64);
    var found: ?scenery.Row = null;
    for (0..farthest) |r| {
        // A tree stands anywhere in its cell, so the next ring may be closer.
        if (r > 1 and @as(f64, @floatFromInt((r - 1) * (r - 1))) >= far) break;
        for (z -| r..@min(n, z + r + 1)) |j| {
            const edge = j + r == z or j == z + r;
            var i = if (x >= r) x - r else if (edge) 0 else x + r;
            while (i < @min(n, x + r + 1)) : (i += if (edge or r == 0) 1 else 2 * r) {
                const at = standing[j * n + i];
                if (at == none) continue;
                const row = rows[at];
                const dx = row.x / size - @as(f64, @floatFromInt(x));
                const dz = row.z / size - @as(f64, @floatFromInt(z));
                if (dx * dx + dz * dz >= far) continue;
                far = dx * dx + dz * dz;
                found = row;
            }
        }
    }
    return found;
}

fn treeCell(n: usize, row: scenery.Row) ?usize {
    switch (row.kind) {
        .conifer, .cycad, .broadleaf, .giant => {},
        else => return null,
    }
    const cell = park.world.get().map.cellSize();
    const x: usize = @intFromFloat(row.x / cell);
    const z: usize = @intFromFloat(row.z / cell);
    return if (x < n and z < n) z * n + x else null;
}

/// A tree of `like`'s kind on a cell, as big as `growth` makes it.
fn grownRow(s: *const Sim, heights: []const f32, cell: usize, like: scenery.Row, growth: f64) scenery.Row {
    const m = &park.world.get().map;
    const n: usize = @intCast(m.n);
    const ground = s.climate();
    const dry = if (ground.known()) ground.savanna(@as(f64, @floatFromInt(cell % n)) + 0.5, @as(f64, @floatFromInt(cell / n)) + 0.5) else 0;
    const size = sizeOf(@as(f64, @floatFromInt(stepOf(growth))) / steps);
    return forest.wildRow(s.input.seed, n, m.cellSize(), heights, cell, like.kind, like.variant, @floatCast(size), @floatCast(0.75 * dry));
}
