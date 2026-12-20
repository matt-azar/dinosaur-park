//! Founder herds mirror Wildlife.stock_island. Keep predators and prey
//! apart by picking the best of sixty samples on the main connected land.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const hatch = @import("../dinosaurs/hatch.zig");
const stock = @import("stock_birth.zig");
const Wildlife = @import("wildlife.zig");
const Kind = @import("../dinosaurs/ecology.zig").SpeciesId;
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
/// Islands up to 384 cells get the founder groups once. Bigger ones get
/// them once per 384 x 384 cells of map (Matt, 2026-12-20: the 768-cell
/// Huge island would otherwise have a quarter of the density), each round
/// at new spots.
const round_cells = 384 * 384;
const max_rounds = 8;

fn rounds(n: i32) usize {
    const cells: usize = @intCast(n * n);
    return @min(max_rounds, @max(1, cells / round_cells));
}

const Land = struct {
    region: i32,
    n: i32,
    fields: []const i32,
    shore: []const i32,
    avoid: []const i32,
    taken: [(groups.len + 4) * max_rounds]i32 = undefined,
    count: usize = 0,
    rng: park.rng.Rng,

    fn distance(self: *const Land, a: i32, b: i32) f64 {
        return park.animals.hyp(@floatFromInt(@rem(a, self.n) - @rem(b, self.n)), @floatFromInt(@divTrunc(a, self.n) - @divTrunc(b, self.n)));
    }

    fn spot(self: *Land, swimmer: bool) i32 {
        const m = &park.world.get().map;
        const candidates = if (swimmer and self.shore.len != 0) self.shore else self.fields;
        var best: i32 = candidates[0];
        var score: f64 = -1e6;
        for (0..60) |_| {
            const c = candidates[@intCast(self.rng.below(candidates.len))];
            const x = @rem(c, self.n);
            const z = @divTrunc(c, self.n);
            if (x < 4 or z < 4 or x >= self.n - 4 or z >= self.n - 4 or !m.isWalkable(x, z)) continue;
            var nearest: f64 = 1000;
            for (self.taken[0..self.count]) |other| nearest = @min(nearest, self.distance(c, other));
            for (self.avoid) |other| nearest = @min(nearest, self.distance(c, other));
            if (!swimmer) {
                // Favor land no farther than forty cells from fresh water.
                for (self.shore) |shore| {
                    if (@abs(@rem(shore, self.n) - x) > 40 or @abs(@divTrunc(shore, self.n) - z) > 40) continue;
                    if (self.distance(c, shore) <= 40) break;
                } else nearest -= 60;
            }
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
    var land: Land = .{
        .region = region,
        .n = @intCast(m.n),
        .fields = info.cells,
        .shore = if (info.fresh.len != 0) info.fresh else info.shore,
        .avoid = opts.avoid,
        .rng = park.rng.at(park.world.get().seed, p.registry.count(.dinosaur) + p.herd.stock.counter, s.time.tick, 0x73656564),
    };
    var added: u32 = 0;
    for (0..rounds(land.n)) |_| added += try releaseRound(p, data, &land, opts, @as(u32, @intCast(budget)) - added);
    return added;
}

fn releaseRound(p: anytype, data: anytype, land: *Land, opts: Stocking, budget: u32) !u32 {
    const m = &park.world.get().map;
    var added: u32 = 0;
    for (groups) |group| {
        const def = data.speciesById(@tagName(group.kind)) orelse continue;
        const center = land.spot(def.aquatic);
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
        const center = land.spot(false);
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
