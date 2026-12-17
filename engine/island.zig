//! A new park starts on an unbuilt island. The save owns its generated
//! landscape and game definitions, so resuming never reruns the generator.
const std = @import("std");
const park = @import("park");
const Grid = @import("world_grid.zig").Grid;
const terrain = @import("generation/terrain.zig");
const forest = @import("generation/forest.zig");
const Scenery = @import("viewer/scenery.zig").Scenery;
const Population = @import("population.zig").Population;
const GuestBatch = @import("guests.zig").GuestBatch;
const Catalog = @import("catalog.zig").Catalog;
const Capture = @import("format.zig").Capture;
const save = @import("save.zig");

pub const Island = struct {
    bytes: []u8,
    landing: u32,
    land: usize = 0,
    freshwater: usize = 0,
    ocean: usize = 0,
    trees: usize = 0,
    rocks: usize = 0,
    peak: f32,
};

pub fn landingCell(size: u32) u32 {
    return 7 * size + size / 2;
}

/// Requires a free world. As for a loaded simulation, the caller shuts
/// down park.world when finished with the generated map.
pub fn create(alloc: std.mem.Allocator, catalog: *const Catalog, seed: u64, size: u32) !Island {
    return createMode(alloc, catalog, seed, size, .sandbox);
}

pub const Mode = @import("progress.zig").Mode;
pub const Stock = enum { normal, empty, full };

/// A new game's founders are part of its very first save. Loading a game
/// never re-enters the new-game path or duplicates the founding herd.
pub fn start(alloc: std.mem.Allocator, catalog: *const Catalog, seed: u64, size: u32, mode: Mode, stock: Stock) !Island {
    if (stock != .normal and mode != .reserve) return error.ReserveRequired;
    var land = try createMode(alloc, catalog, seed, size, mode);
    if (mode == .reserve or mode == .survival) {
        const bytes = land.bytes;
        defer alloc.free(bytes);
        var s = try @import("simulation.zig").Simulation.init(try Capture.parse(bytes), alloc);
        defer s.deinit();
        try @import("survival_sites.zig").place(&s);
        if (mode == .reserve and stock != .empty) try s.submit(.{ .wildlife = .{ .stock_island = if (stock == .full) @import("data/rules.zig").ceiling else 0 } });
        land.bytes = try s.checkpoint(alloc);
    }
    return land;
}

pub fn createMode(alloc: std.mem.Allocator, catalog: *const Catalog, seed: u64, size: u32, mode: Mode) !Island {
    const settings = &catalog.data().settings;
    if (!settings.supportsSize(size)) return error.UnsupportedIslandSize;
    const world = park.world.get();
    if (world.map.n != 0) return error.MapNotEmpty;
    var grid = try Grid.init(alloc, size, settings.cell, settings.water_level);
    defer grid.deinit();
    try terrain.generate(alloc, seed, size, settings.water_level, grid.heights);
    grid.updateWater();
    const rows = try forest.generate(alloc, seed, size, settings.cell, settings.water_level, grid.heights, grid.water, grid.tree);
    defer alloc.free(rows);
    const scenery = try Scenery.encode(alloc, rows);
    defer alloc.free(scenery);
    const map = try grid.bake(alloc, &world.map);
    defer alloc.free(map);
    errdefer {
        world.map.deinit();
        world.map.init();
    }
    var result: Island = .{ .bytes = undefined, .landing = landingCell(size), .peak = grid.heights[0] };
    for (grid.heights) |height| result.peak = @max(result.peak, height);
    for (grid.water, grid.tree, world.map.sea) |wet, tree, ocean| {
        if (wet == 0) {
            result.land += 1;
        } else if (ocean != 0) {
            result.ocean += 1;
        } else result.freshwater += 1;
        if (tree != 0) result.trees += 1;
    }
    result.rocks = rows.len - result.trees;
    const beginning = world.map.regionAt(size / 2, 7);
    if (beginning < 0 or beginning != world.map.regionAt(size / 2, 19) or grid.tree[result.landing] != 0)
        return error.UnusableLanding;

    var research = std.Io.Writer.Allocating.init(alloc);
    defer research.deinit();
    if (mode == .park or mode == .exercise) {
        var state = try @import("research.zig").State.init(alloc, catalog.data(), seed, &.{});
        defer state.deinit();
        try state.write(&research.writer);
    }
    var progress = std.Io.Writer.Allocating.init(alloc);
    defer progress.deinit();
    try (@import("progress.zig").State{ .mode = mode }).write(&progress.writer);
    const input = Capture{
        .progress = progress.written(),
        .research = research.written(),
        .kind = .save,
        .seed = seed,
        .tick = 0,
        .graph_version = 1,
        .map = map,
        .routes = &.{},
        .guests = &.{},
        .scenery = scenery,
        .catalog = catalog.document,
        .time = .{},
    };
    world.seed = seed;
    world.tick = 0;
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
