//! A new park starts on an unbuilt island. The save owns its generated
//! landscape and game definitions, so resuming never reruns the generator.
const std = @import("std");
const park = @import("park");
const Grid = @import("world_grid.zig").Grid;
const terrain = @import("generation/terrain.zig");
const forest = @import("generation/forest.zig");
const Scenery = @import("../presentation/scenery.zig").Scenery;
const Population = @import("../game/simulation/population.zig").Population;
const GuestBatch = @import("../game/visitors/guests.zig").GuestBatch;
const Catalog = @import("../integration/catalog.zig").Catalog;
const Capture = @import("../saves/format.zig").Capture;
const save = @import("../saves/save.zig");

pub const Island = struct {
    bytes: []u8,
    landing: u32,
    land: usize = 0,
    freshwater: usize = 0,
    ocean: usize = 0,
    trees: usize = 0,
    rocks: usize = 0,
    peak: f32,

    fn measure(self: *Island, rows: []const @import("../presentation/scenery.zig").Row) void {
        const map = &park.world.get().map;
        self.trees = 0;
        self.rocks = 0;
        self.land = 0;
        self.ocean = 0;
        self.freshwater = 0;
        self.peak = map.field.heights[0];
        for (map.field.heights) |h| self.peak = @max(self.peak, h);
        for (map.flags, map.sea) |flags, ocean| {
            if (flags & park.map.WATER == 0) self.land += 1 else if (ocean != 0) self.ocean += 1 else self.freshwater += 1;
        }
        for (rows) |row| switch (row.kind) {
            .conifer, .broadleaf, .cycad, .giant => self.trees += 1,
            .rock => self.rocks += 1,
            else => {},
        };
    }
};

pub fn landingCell(size: u32) u32 {
    return 7 * size + size / 2;
}

/// Requires a free world. As for a loaded simulation, the caller shuts
/// down park.world when finished with the generated map.
pub fn create(alloc: std.mem.Allocator, catalog: *const Catalog, seed: u64, size: u32) !Island {
    return createMode(alloc, catalog, seed, size, .sandbox);
}

pub const Mode = @import("../game/progression/progress.zig").Mode;
pub const Stock = enum { normal, empty, full };

/// A new game's founders are part of its very first save. Loading a game
/// never re-enters the new-game path or duplicates the founding herd.
pub fn start(alloc: std.mem.Allocator, catalog: *const Catalog, seed: u64, size: u32, mode: Mode, stock: Stock) !Island {
    return startAt(alloc, catalog, seed, size, mode, stock, 0);
}

// Game.reset opens a new island 30% of the way through its daylight.
// Scheduled scenarios and CLI replays keep their own time origin.
pub fn openingTick(catalog: *const Catalog) u64 {
    return @import("../game/economy/economy.zig").dayTicks(catalog.data()) * 3 / 10;
}

pub fn startAt(alloc: std.mem.Allocator, catalog: *const Catalog, seed: u64, size: u32, mode: Mode, stock: Stock, tick: u64) !Island {
    if (stock != .normal and mode != .reserve) return error.ReserveRequired;
    var land = try createAt(alloc, catalog, seed, size, mode, tick);
    if (mode == .reserve or mode == .survival) {
        const bytes = land.bytes;
        defer alloc.free(bytes);
        var s = try @import("../game/simulation/simulation.zig").Simulation.init(try Capture.parse(bytes), alloc);
        defer s.deinit();
        try @import("../game/survival/survival_sites.zig").place(&s);
        // The outpost levels its foundations and grows trees around its
        // buildings. Report the same landscape that the first save owns.
        if (s.survival.outpost.count != 0) land.measure(s.scenery.rows);
        if (mode == .reserve and stock != .empty) try s.submit(.{ .wildlife = .{ .stock_island = if (stock == .full) @import("content").rules.ceiling else 0 } });
        land.bytes = try s.checkpoint(alloc);
    }
    return land;
}

pub fn createMode(alloc: std.mem.Allocator, catalog: *const Catalog, seed: u64, size: u32, mode: Mode) !Island {
    return createAt(alloc, catalog, seed, size, mode, 0);
}

pub fn createAt(alloc: std.mem.Allocator, catalog: *const Catalog, seed: u64, size: u32, mode: Mode, tick: u64) !Island {
    const layout: terrain.Layout = switch (mode) {
        .mission, .exercise => .authored,
        else => .generated,
    };
    return generate(alloc, catalog, seed, size, mode, tick, layout);
}

/// The two built-in parks own fixed opening plans tied to this survey.
pub fn showcase(alloc: std.mem.Allocator, catalog: *const Catalog, seed: u64, size: u32, mode: Mode) !Island {
    return generate(alloc, catalog, seed, size, mode, 0, .authored);
}

fn generate(alloc: std.mem.Allocator, catalog: *const Catalog, seed: u64, size: u32, mode: Mode, tick: u64, layout: terrain.Layout) !Island {
    const settings = &catalog.data().settings;
    if (!settings.supportsSize(size)) return error.UnsupportedIslandSize;
    const world = park.world.get();
    if (world.map.n != 0) return error.MapNotEmpty;
    var grid = try Grid.init(alloc, size, settings.cell, settings.water_level);
    defer grid.deinit();
    try terrain.generateLayout(alloc, seed, size, settings.water_level, grid.heights, layout);
    grid.updateWater();
    const rows = try forest.generateLayout(alloc, seed, size, settings.cell, settings.water_level, grid.heights, grid.water, grid.tree, layout);
    defer alloc.free(rows);
    const scenery = try Scenery.encode(alloc, rows);
    defer alloc.free(scenery);
    const map = try grid.bake(alloc, &world.map);
    defer alloc.free(map);
    errdefer {
        world.map.deinit();
        world.map.init();
    }
    var result: Island = .{ .bytes = undefined, .landing = landingCell(size), .peak = undefined };
    result.measure(rows);
    const beginning = world.map.regionAt(size / 2, 7);
    if (beginning < 0 or beginning != world.map.regionAt(size / 2, 19) or grid.tree[result.landing] != 0)
        return error.UnusableLanding;

    var research = std.Io.Writer.Allocating.init(alloc);
    defer research.deinit();
    if (mode == .park or mode == .exercise) {
        var state = try @import("../game/research/research.zig").State.init(alloc, catalog.data(), seed, &.{});
        defer state.deinit();
        try state.write(&research.writer);
    }
    var progress = std.Io.Writer.Allocating.init(alloc);
    defer progress.deinit();
    try (@import("../game/progression/progress.zig").State{ .mode = mode }).write(&progress.writer);
    const input = Capture{
        .progress = progress.written(),
        .research = research.written(),
        .kind = .save,
        .seed = seed,
        .tick = tick,
        .graph_version = 1,
        .map = map,
        .routes = &.{},
        .guests = &.{},
        .scenery = scenery,
        .catalog = catalog.document,
        .time = .{ .tick = tick },
    };
    world.seed = seed;
    world.tick = tick;
    var visitors = try GuestBatch.empty(input.graph_version);
    defer visitors.deinit();
    var population = try Population.empty(alloc);
    defer population.deinit();
    population.herd.kernel.tune.Game_DAY_LENGTH = settings.day_length;
    result.bytes = try save.encode(alloc, input, input.time, &population.registry, &visitors, &population.herd);
    return result;
}

test {
    _ = @import("island_test.zig");
}
