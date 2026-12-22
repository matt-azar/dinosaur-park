//! Founder herds mirror Wildlife.stock_island. Keep predators and prey
//! apart by picking the best of sixty samples on the main connected land.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const hatch = @import("../dinosaurs/hatch.zig");
const stock = @import("stock_birth.zig");
const Wildlife = @import("wildlife.zig");
const Kind = @import("../dinosaurs/ecology.zig").SpeciesId;
const niche = @import("niche.zig");
const fishery = @import("fishery.zig");
const Batch = @import("../dinosaurs/dinos.zig").DinoBatch;
const alloc = park.storage.host.allocator;
const rules = @import("content").rules;

pub const Stocking = struct {
    goats: u16 = 10,
    pigs: u16 = 8,
    /// Flattened start and goal cells to leave clear on a mission.
    avoid: []const i32 = &.{},
};

const Group = struct { kind: Kind, count: u16 };
const groups = [_]Group{
    .{ .kind = .edmontosaurus, .count = 12 },
    .{ .kind = .triceratops, .count = 8 },
    .{ .kind = .stegosaurus, .count = 6 },
    .{ .kind = .brachiosaurus, .count = 6 },
    .{ .kind = .edmontosaurus, .count = 10 },
    .{ .kind = .triceratops, .count = 6 },
    .{ .kind = .ankylosaurus, .count = 5 },
    .{ .kind = .thescelosaurus, .count = 12 },
    .{ .kind = .thescelosaurus, .count = 10 },
    .{ .kind = .deinonychus, .count = 5 },
    .{ .kind = .quetzalcoatlus, .count = 4 },
    .{ .kind = .allosaurus, .count = 3 },
    .{ .kind = .tyrannosaurus, .count = 2 },
    .{ .kind = .spinosaurus, .count = 2 },
    .{ .kind = .deinosuchus, .count = 3 },
};
const Land = struct {
    region: i32,
    n: i32,
    fields: []const i32,
    shore: []const i32,
    /// Banks of water wide enough to swim in.
    pools: []const i32,
    /// Cells with a drink close enough (`watered`).
    watered: []const bool,
    avoid: []const i32,
    taken: [groups.len + 4]i32 = undefined,
    count: usize = 0,
    rng: park.rng.Rng,

    fn distance(self: *const Land, a: i32, b: i32) f64 {
        return park.animals.hyp(@floatFromInt(@rem(a, self.n) - @rem(b, self.n)), @floatFromInt(@divTrunc(a, self.n) - @divTrunc(b, self.n)));
    }

    /// What ideal ground is worth, in cells of room from the next group.
    const ground = 60;
    /// Cells of room that come before ground, so a group is never drawn in
    /// close to another one or to a mission's start.
    const room = 30;

    fn spot(self: *Land, swimmer: bool, animal: niche.Animal) i32 {
        const m = &park.world.get().map;
        // Sixty places to choose from. If none has water near enough, sixty
        // more right by it.
        var candidates = if (swimmer and self.pools.len != 0) self.pools else if (swimmer and self.shore.len != 0) self.shore else self.fields;
        var best: i32 = candidates[0];
        var score: f64 = -1e6;
        for (0..120) |i| {
            if (i == 60) {
                if (swimmer or score > -1e6 or self.shore.len == 0) break;
                candidates = self.shore;
            }
            const c = candidates[@intCast(self.rng.below(candidates.len))];
            const x = @rem(c, self.n);
            const z = @divTrunc(c, self.n);
            if (x < 4 or z < 4 or x >= self.n - 4 or z >= self.n - 4 or !m.isWalkable(x, z)) continue;
            if (!swimmer and self.shore.len != 0 and !self.watered[@intCast(c)]) continue;
            var nearest: f64 = 1000;
            for (self.taken[0..self.count]) |other| nearest = @min(nearest, self.distance(c, other));
            for (self.avoid) |other| {
                const gap = self.distance(c, other);
                // As far from a mission's start as its own herds keep
                // (`mission_layout.zig`), if there is any such place.
                nearest = @min(nearest, if (gap < 24) gap - 1000 else gap);
            }
            nearest += niche.suit(m, animal, x, z) * std.math.clamp(nearest - room, 0, ground);
            if (nearest > score) {
                score = nearest;
                best = c;
            }
        }
        self.taken[self.count] = best;
        self.count += 1;
        return best;
    }

    fn near(self: *Land, center: i32, attempt: usize) ?struct { x: u16, z: u16 } {
        const m = &park.world.get().map;
        const reach: i32 = if (attempt < 24) 4 else 8;
        const width: u64 = @intCast(2 * reach + 1);
        const x = @rem(center, self.n) + @as(i32, @intCast(self.rng.below(width))) - reach;
        const z = @divTrunc(center, self.n) + @as(i32, @intCast(self.rng.below(width))) - reach;
        if (m.regionOf(x, z) != self.region or !m.isWalkable(x, z) or m.isWater(x, z) or
            m.isPath(x, z) or m.isRoad(x, z) or m.isTrack(x, z) or m.treeAt(x, z) != 0 or m.isBridge(x, z)) return null;
        for (self.avoid) |avoid| if (self.distance(z * self.n + x, avoid) < 6) return null;
        return .{ .x = @intCast(x), .z = @intCast(z) };
    }
};

pub fn stockIsland(s: *Simulation, opts: Stocking) !u32 {
    return release(s, opts, rules.ceiling);
}

/// Bring the total head count (including eggs) up to count. Repeated
/// calls at a fixed seed vary the cluster centers by current head count.
pub fn fillIsland(s: *Simulation, count: u16) !u32 {
    if (count > rules.ceiling) return error.AnimalLimit;
    var added: u32 = 0;
    while (true) {
        const n = try release(s, .{}, count);
        if (n == 0) return added;
        added += n;
    }
}

/// The banks of each pool big enough to keep a swimming species, which is
/// the 48 cells an exhibit needs (`breeding.zig`).
fn poolBanks(b: *Batch, region: i32) !std.ArrayList(i32) {
    const m = &park.world.get().map;
    const pool = try fishery.pool(b, region);
    var banks: std.ArrayList(i32) = .empty;
    errdefer banks.deinit(alloc);
    for (pool.starts.items, 0..) |start, i| {
        const end = if (i + 1 < pool.starts.items.len) pool.starts.items[i + 1] else pool.cells.items.len;
        if (end - start < 48) continue;
        for (pool.cells.items[start..end]) |cell| {
            const x = @rem(cell, m.n);
            const z = @divTrunc(cell, m.n);
            for (fishery.dirs) |dir| {
                const nx = x + dir[0];
                const nz = z + dir[1];
                if (m.regionOf(nx, nz) == region and m.isWalkable(nx, nz) and !m.isWater(nx, nz)) try banks.append(alloc, @intCast(m.index(nx, nz)));
            }
        }
    }
    return banks;
}

/// Steps to a drink from where a herd may start, about 100 m of walking.
/// The slowest cover several times that on a day's water, and goats and
/// pigs look for none beyond 240 m.
const drink_steps = 50;

/// Which cells lie within so many `steps` of a bank, on foot.
fn watered(shore: []const i32, steps: usize) ![]bool {
    const m = &park.world.get().map;
    const near = try alloc.alloc(bool, @intCast(m.n * m.n));
    errdefer alloc.free(near);
    @memset(near, false);
    var queue: std.ArrayList(i32) = .empty;
    defer queue.deinit(alloc);
    for (shore) |c| near[@intCast(c)] = true;
    try queue.appendSlice(alloc, shore);
    var i: usize = 0;
    for (0..steps) |_| {
        const end = queue.items.len;
        while (i < end) : (i += 1) {
            const x = @rem(queue.items[i], m.n);
            const z = @divTrunc(queue.items[i], m.n);
            for (fishery.dirs) |dir| {
                const nx = x + dir[0];
                const nz = z + dir[1];
                if (!m.inBounds(nx, nz) or !m.isWalkable(nx, nz) or !m.canStep(x, z, nx, nz)) continue;
                const next = m.index(nx, nz);
                if (near[next]) continue;
                near[next] = true;
                try queue.append(alloc, @intCast(next));
            }
        }
    }
    return near;
}

fn release(s: *Simulation, opts: Stocking, limit: u16) !u32 {
    if (!Wildlife.ecosystem(s) or s.catalog == null or s.population == null) return error.ReserveRequired;
    Wildlife.prepare(s);
    const m = &park.world.get().map;
    const region = m.regionLargest();
    const info = m.regionInfo(region) orelse return error.NoLand;
    const p = &s.population.?;
    const data = s.catalog.?.data();
    const budget = limit -| (rules.ceiling - stock.census(&p.herd).room());
    if (budget == 0) return 0;
    for (opts.avoid) |avoid| if (avoid < 0 or avoid >= m.n * m.n) return error.InvalidCell;
    var pools = try poolBanks(&p.herd, region);
    defer pools.deinit(alloc);
    const near_water = try watered(info.fresh, drink_steps);
    defer alloc.free(near_water);
    var land: Land = .{
        .region = region,
        .n = @intCast(m.n),
        .fields = info.cells,
        .shore = info.fresh,
        .pools = pools.items,
        .watered = near_water,
        .avoid = opts.avoid,
        .rng = park.rng.at(park.world.get().seed, p.registry.count(.dinosaur) + p.herd.stock.counter, s.time.tick, 0x73656564),
    };
    var added: u32 = 0;
    for (groups) |group| {
        const def = data.speciesById(@tagName(group.kind)) orelse continue;
        const center = land.spot(def.aquatic, .{ .dinosaur = group.kind });
        for (0..group.count) |i| {
            if (added >= budget) return added;
            for (0..48) |attempt| {
                const pt = land.near(center, attempt) orelse continue;
                const male = i % 3 == 0;
                _ = hatch.founder(p, data, .{ .species = def.id, .x = pt.x, .z = pt.z }, male) catch |err| switch (err) {
                    error.HatchSiteBlocked, error.HatchSiteOccupied, error.NoRoomForHatchling => continue,
                    error.AnimalLimit => return added,
                    else => return err,
                };
                added += 1;
                break;
            }
        }
    }
    for (0..4) |i| {
        const kind: usize = if (i % 2 == 0) park.spatial.GOAT else park.spatial.PIG;
        const center = land.spot(false, if (kind == park.spatial.GOAT) .goat else .pig);
        for (0..if (kind == park.spatial.GOAT) opts.goats else opts.pigs) |_| {
            if (added >= budget) return added;
            for (0..48) |attempt| {
                const pt = land.near(center, attempt) orelse continue;
                const at = m.cellCenter(pt.x, pt.z);
                const k = p.herd.kernel;
                k.buildIndex();
                if (k.countNear(at.x, at.z, 1.5, (1 << park.spatial.KINDS) - 1, 0, park.spatial.CARRIED) != 0) continue;
                _ = try stock.grown(&p.herd, kind, pt.x, pt.z);
                added += 1;
                break;
            }
        }
    }
    return added;
}

test "every animal of a new reserve starts within a short walk of a drink, and swimmers beside a pool to swim in" {
    const t = std.testing;
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    // Animals started 400 m from water on both of these.
    for ([_]u64{ 11, 13 }) |seed| {
        defer park.world.shutdown();
        const bytes = (try @import("../../world/island.zig").start(t.allocator, &catalog, seed, 256, .reserve, .normal)).bytes;
        defer t.allocator.free(bytes);
        var s = try Simulation.init(try @import("../../saves/format.zig").Capture.parse(bytes), t.allocator);
        defer s.deinit();
        Wildlife.prepare(&s);
        const m = &park.world.get().map;
        const region = m.regionLargest();
        const b = &s.population.?.herd;
        // A herd spreads up to eight cells each way from its center.
        const near = try watered(m.regionInfo(region).?.fresh, drink_steps + 16);
        defer alloc.free(near);
        var pools = try poolBanks(b, region);
        defer pools.deinit(alloc);
        try t.expect(pools.items.len > 0);
        const k = b.kernel;
        for (k.d_live, 0..) |live, i| {
            if (live == 0) continue;
            const c = m.cellOf(k.dinoRow(i).x, k.dinoRow(i).z);
            try t.expect(near[m.index(c.x, c.z)]);
            if (b.plans[i].wild.kind != .deinosuchus and b.plans[i].wild.kind != .spinosaurus) continue;
            for (pools.items) |bank| {
                if (@abs(@rem(bank, m.n) - c.x) <= 8 and @abs(@divTrunc(bank, m.n) - c.z) <= 8) break;
            } else return error.NoPool;
        }
        for (k.s_live, 0..) |live, i| if (live != 0) {
            const c = m.cellOf(k.stockRow(i).x, k.stockRow(i).z);
            try t.expect(near[m.index(c.x, c.z)]);
        };
    }
}
