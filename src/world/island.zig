//! A new park starts on an unbuilt island. The save owns its generated
//! landscape and game definitions, so resuming never reruns the generator.
const std = @import("std");
const park = @import("park");
const Grid = @import("world_grid.zig").Grid;
const terrain = @import("generation/terrain.zig");
const forest = @import("generation/forest.zig");
const climate = @import("generation/climate.zig");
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

/// The middle of the south shore of an island of `size` cells. The
/// built-in parks and scripted layouts level their ground there. A new island keeps its own
/// ground (Matt, 2026-12-13), so the sea often covers this cell. Ask
/// `landing` or `shore` for where the island's landing actually is.
pub fn landingCell(size: u32) u32 {
    return 7 * size + size / 2;
}

/// Meters above the sea that a cell stands to hold the landing.
const landing_dry = 0.3;

/// The landing on this ground: `landingCell`, or where the island's shore
/// is when the sea covers it. Walk inland up the middle column to the
/// first cell that stands `landing_dry` above the sea on the island's open
/// land, past any islet or sandbar offshore. `open(context, cell)` says
/// which land that is. `landingCell` if the column never reaches it.
fn walkInland(heights: []const f32, size: u32, level: f64, context: anytype, comptime open: fn (@TypeOf(context), u32) bool) u32 {
    const n: usize = size;
    const w = n + 1;
    if (n <= 7 or heights.len != w * w) return landingCell(size);
    for (7..n) |z| {
        const i = z * w + n / 2;
        const mean = (@as(f64, heights[i]) + heights[i + 1] + heights[i + w] + heights[i + w + 1]) * 0.25;
        const cell: u32 = @intCast(z * n + n / 2);
        if (mean > level + landing_dry and open(context, cell)) return cell;
    }
    return landingCell(size);
}

fn onOpenLand(map: *const park.map.Map, cell: u32) bool {
    const n: u32 = @intCast(map.n);
    return map.largest >= 0 and map.regionAt(cell % n, cell / n) == map.largest;
}

/// Where a park begins on the loaded map: the island's open land is its
/// largest region. Reads the regions, so they must be settled.
pub fn landing(map: *const park.map.Map) u32 {
    return walkInland(map.field.heights, @intCast(map.n), map.water_level, map, onOpenLand);
}

/// `landing` on a new island's corner heights, before there is a map (the
/// title's island preview). The island's open land is then its largest
/// stretch of dry cells, as the map's regions find it on a fresh island.
pub fn shore(allocator: std.mem.Allocator, heights: []const f32, size: u32, level: f64) !u32 {
    const n: usize = size;
    const w = n + 1;
    if (n <= 7 or heights.len != w * w) return landingCell(size);
    const label = try allocator.alloc(i32, n * n);
    defer allocator.free(label);
    const queue = try allocator.alloc(u32, n * n);
    defer allocator.free(queue);
    // Number the stretches of land in cell order, like Map.flood, so a tie
    // between two of the same size keeps the same one.
    @memset(label, -1);
    var count: i32 = 0;
    var largest: i32 = -1;
    var largest_size: usize = 0;
    for (0..n * n) |first| {
        if (label[first] != -1 or !dryCell(heights, n, level, first)) continue;
        label[first] = count;
        queue[0] = @intCast(first);
        var head: usize = 0;
        var tail: usize = 1;
        while (head < tail) : (head += 1) {
            const i: usize = queue[head];
            const x = i % n;
            const z = i / n;
            const near = [4]?usize{
                if (x + 1 < n) i + 1 else null,
                if (x > 0) i - 1 else null,
                if (z + 1 < n) i + n else null,
                if (z > 0) i - n else null,
            };
            for (near) |maybe| {
                const j = maybe orelse continue;
                if (label[j] != -1 or !dryCell(heights, n, level, j)) continue;
                label[j] = count;
                queue[tail] = @intCast(j);
                tail += 1;
            }
        }
        if (tail > largest_size) {
            largest_size = tail;
            largest = count;
        }
        count += 1;
    }
    const Open = struct {
        label: []const i32,
        largest: i32,
        fn on(self: @This(), cell: u32) bool {
            return self.largest >= 0 and self.label[cell] == self.largest;
        }
    };
    return walkInland(heights, size, level, Open{ .label = label, .largest = largest }, Open.on);
}

/// Above the sea by the map's own rule (Grid.updateWater).
fn dryCell(heights: []const f32, n: usize, level: f64, cell: usize) bool {
    const w = n + 1;
    const i = cell + cell / n;
    return (@as(f64, heights[i]) + heights[i + 1] + heights[i + w] + heights[i + w + 1]) * 0.25 >= level;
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
    return startLayout(alloc, catalog, seed, size, mode, stock, tick, layoutFor(mode));
}

/// `start` for a layout scripted at the landing: see `leveled`.
pub fn startLeveled(alloc: std.mem.Allocator, catalog: *const Catalog, seed: u64, size: u32, mode: Mode, stock: Stock) !Island {
    return startLayout(alloc, catalog, seed, size, mode, stock, 0, levelFor(mode));
}

fn startLayout(alloc: std.mem.Allocator, catalog: *const Catalog, seed: u64, size: u32, mode: Mode, stock: Stock, tick: u64, layout: Ground) !Island {
    if (stock != .normal and mode != .reserve) return error.ReserveRequired;
    var land = try generate(alloc, catalog, seed, size, mode, tick, layout);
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
    return generate(alloc, catalog, seed, size, mode, tick, layoutFor(mode));
}

/// A new island for a layout scripted at its landing, such as a test
/// that builds or stands there: the landing is leveled and cleared as on
/// the islands made before 2026-12-19. A player's new island never is
/// (Matt, 2026-12-13: "Stop generating islands with a flat square at the
/// bottom. The player has terrain development tools.").
pub fn leveled(alloc: std.mem.Allocator, catalog: *const Catalog, seed: u64, size: u32, mode: Mode) !Island {
    return generate(alloc, catalog, seed, size, mode, 0, levelFor(mode));
}

/// Where an island's ground comes from. There is one generator
/// (Matt, 2026-12-13): `generated` is a new island, `leveled` the same
/// island with its landing leveled for a layout scripted there. `stored`
/// is a built-in park's ground, saved in data/islands.
const Ground = enum { stored, generated, leveled };

fn layoutFor(mode: Mode) Ground {
    return switch (mode) {
        .mission => .stored,
        else => .generated,
    };
}

fn levelFor(mode: Mode) Ground {
    return if (layoutFor(mode) == .stored) .stored else .leveled;
}

/// The two built-in parks own fixed opening plans tied to their ground.
pub fn showcase(alloc: std.mem.Allocator, catalog: *const Catalog, seed: u64, size: u32, mode: Mode) !Island {
    return generate(alloc, catalog, seed, size, mode, 0, .stored);
}

/// The ground of the built-in parks (starter, showcase base and missions),
/// saved once from the island shape they were made on. Each
/// file is a u32 plain length and a zlib stream of "GRD1", seed u64,
/// size u32, the height corners as f32, the tree grid and the scenery.
const stored_grounds = [_]struct { seed: u64, size: u32, bytes: []const u8 }{
    .{ .seed = 8, .size = 128, .bytes = @import("content").file("islands/8-128.ground") },
    .{ .seed = 12345, .size = 128, .bytes = @import("content").file("islands/12345-128.ground") },
    .{ .seed = 24, .size = 192, .bytes = @import("content").file("islands/24-192.ground") },
    .{ .seed = 12, .size = 256, .bytes = @import("content").file("islands/12-256.ground") },
};

/// Whether a built-in park's ground is stored for this seed and size.
pub fn hasStoredGround(seed: u64, size: u32) bool {
    for (stored_grounds) |g| if (g.seed == seed and g.size == size) return true;
    return false;
}

/// The islands the game's tests and scenario scripts build their fixed
/// layouts on, frozen as the generator made them before rain erosion came
/// back (2026-12-20), so the generator can change without moving every
/// test's roads and buildings. Same file format as `stored_grounds`. Only
/// these seeds, sizes and layouts are frozen; every other island is
/// generated afresh.
const fixture_grounds = [_]struct { seed: u64, size: u32, layout: terrain.Layout, bytes: []const u8 }{
    .{ .seed = 12345, .size = 128, .layout = .generated, .bytes = @import("content").file("islands/fixtures/generated-12345-128.ground") },
    .{ .seed = 12345, .size = 128, .layout = .leveled, .bytes = @import("content").file("islands/fixtures/leveled-12345-128.ground") },
    .{ .seed = 987, .size = 128, .layout = .leveled, .bytes = @import("content").file("islands/fixtures/leveled-987-128.ground") },
    .{ .seed = 1002, .size = 128, .layout = .leveled, .bytes = @import("content").file("islands/fixtures/leveled-1002-128.ground") },
};

fn fixtureGround(seed: u64, size: u32, layout: terrain.Layout) ?[]const u8 {
    for (fixture_grounds) |g| if (g.seed == seed and g.size == size and g.layout == layout) return g.bytes;
    return null;
}

/// A generated island in the stored ground's plain form (before zlib):
/// "GRD1", seed, size, height corners, tree grid and scenery. `park
/// ground-file` writes it so a built-in park can be laid out on a new
/// seed or size and its ground frozen in `data/islands/`.
pub fn groundPlain(alloc: std.mem.Allocator, catalog: *const Catalog, seed: u64, size: u32) ![]u8 {
    const settings = &catalog.data().settings;
    if (!settings.supportsSize(size)) return error.UnsupportedIslandSize;
    var grid = try Grid.init(alloc, size, settings.cell, settings.water_level);
    defer grid.deinit();
    try terrain.generateLayout(alloc, seed, size, settings.water_level, grid.heights, .generated);
    grid.updateWater();
    const samples = try climate.survey(alloc, seed, size, settings.water_level, grid.heights, grid.water);
    defer alloc.free(samples);
    const made = try forest.generate(alloc, seed, size, settings.cell, settings.water_level, grid.heights, grid.water, grid.tree, try .read(samples, size), .generated);
    defer alloc.free(made);
    const scenery = try Scenery.encode(alloc, made);
    defer alloc.free(scenery);
    var out = std.Io.Writer.Allocating.init(alloc);
    errdefer out.deinit();
    try out.writer.writeAll("GRD1");
    try out.writer.writeInt(u64, seed, .little);
    try out.writer.writeInt(u32, size, .little);
    for (grid.heights) |h| try out.writer.writeInt(u32, @bitCast(h), .little);
    try out.writer.writeAll(grid.tree);
    try out.writer.writeAll(scenery);
    return out.toOwnedSlice();
}

/// Fill `grid` with a stored ground and return its scenery section.
fn storedGround(alloc: std.mem.Allocator, seed: u64, size: u32, grid: *Grid) ![]u8 {
    const packed_bytes = for (stored_grounds) |g| {
        if (g.seed == seed and g.size == size) break g.bytes;
    } else return error.NoStoredGround;
    return unpackGround(alloc, packed_bytes, seed, size, grid);
}

fn unpackGround(alloc: std.mem.Allocator, packed_bytes: []const u8, seed: u64, size: u32, grid: *Grid) ![]u8 {
    const plain_len = std.mem.readInt(u32, packed_bytes[0..4], .little);
    const plain = try alloc.alloc(u8, plain_len);
    defer alloc.free(plain);
    var stream = std.Io.Reader.fixed(packed_bytes[4..]);
    var window: [std.compress.flate.max_window_len]u8 = undefined;
    var inflate = std.compress.flate.Decompress.init(&stream, .zlib, &window);
    inflate.reader.readSliceAll(plain) catch return error.CorruptStoredGround;
    var in = std.Io.Reader.fixed(plain);
    if (!std.mem.eql(u8, try in.takeArray(4), "GRD1")) return error.CorruptStoredGround;
    if (try in.takeInt(u64, .little) != seed or try in.takeInt(u32, .little) != size) return error.CorruptStoredGround;
    if (grid.heights.len != (size + 1) * (size + 1) or grid.tree.len != size * size) return error.CorruptStoredGround;
    for (grid.heights) |*h| h.* = @bitCast(try in.takeInt(u32, .little));
    @memcpy(grid.tree, try in.take(grid.tree.len));
    grid.updateWater();
    return alloc.dupe(u8, try in.take(in.bufferedLen()));
}

fn generate(alloc: std.mem.Allocator, catalog: *const Catalog, seed: u64, size: u32, mode: Mode, tick: u64, ground: Ground) !Island {
    const settings = &catalog.data().settings;
    if (!settings.supportsSize(size)) return error.UnsupportedIslandSize;
    const world = park.world.get();
    if (world.map.n != 0) return error.MapNotEmpty;
    var grid = try Grid.init(alloc, size, settings.cell, settings.water_level);
    defer grid.deinit();
    // The built-in parks keep the ground they were made on. A mission
    // given another seed or size levels its landing instead,
    // as every layout scripted there does.
    const stored = ground == .stored and hasStoredGround(seed, size);
    const layout: terrain.Layout = if (ground == .generated) .generated else .leveled;
    const fixed = if (stored) null else fixtureGround(seed, size, layout);
    // Only a freshly made island has a climate. Stored ground keeps its look.
    var samples: []u8 = &.{};
    defer alloc.free(samples);
    const scenery = if (stored) stored: {
        if (settings.cell != 2 or settings.water_level != 0) return error.StoredGroundSettings;
        break :stored try storedGround(alloc, seed, size, &grid);
    } else if (fixed) |bytes| fixed: {
        if (settings.cell != 2 or settings.water_level != 0) return error.StoredGroundSettings;
        break :fixed try unpackGround(alloc, bytes, seed, size, &grid);
    } else made: {
        try terrain.generateLayout(alloc, seed, size, settings.water_level, grid.heights, layout);
        grid.updateWater();
        samples = try climate.survey(alloc, seed, size, settings.water_level, grid.heights, grid.water);
        const made = try forest.generate(alloc, seed, size, settings.cell, settings.water_level, grid.heights, grid.water, grid.tree, try .read(samples, size), layout);
        defer alloc.free(made);
        if (layout != .generated) break :made try Scenery.encode(alloc, made);
        const grown = try forest.undergrowth(alloc, made, seed, size, settings.cell, settings.water_level, grid.heights, grid.water, try .read(samples, size));
        defer alloc.free(grown);
        break :made try Scenery.encode(alloc, grown);
    };
    defer alloc.free(scenery);
    var decoded = try Scenery.init(alloc, scenery);
    defer decoded.deinit();
    const rows = decoded.rows;
    const map = try grid.bake(alloc, &world.map);
    defer alloc.free(map);
    errdefer {
        world.map.deinit();
        world.map.init();
    }
    // Settle the regions, then begin on the island's open land.
    const open = world.map.regionLargest();
    var result: Island = .{ .bytes = undefined, .landing = landing(&world.map), .peak = undefined };
    result.measure(rows);
    if (open < 0 or world.map.regionAt(result.landing % size, result.landing / size) != open)
        return error.UnusableLanding;

    var research = std.Io.Writer.Allocating.init(alloc);
    defer research.deinit();
    if (mode == .park) {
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
        .climate = samples,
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

test "every stored ground unpacks whole" {
    const a = std.testing.allocator;
    for (stored_grounds) |g| {
        var grid = try Grid.init(a, g.size, 2, 0);
        defer grid.deinit();
        const scenery = try storedGround(a, g.seed, g.size, &grid);
        defer a.free(scenery);
        var rows = try Scenery.init(a, scenery);
        defer rows.deinit();
        try std.testing.expect(rows.rows.len > 500);
        try std.testing.expect(std.mem.indexOfScalar(u8, grid.tree, 0) != null);
    }
    for (fixture_grounds) |g| {
        var grid = try Grid.init(a, g.size, 2, 0);
        defer grid.deinit();
        const scenery = try unpackGround(a, g.bytes, g.seed, g.size, &grid);
        defer a.free(scenery);
        var rows = try Scenery.init(a, scenery);
        defer rows.deinit();
        try std.testing.expect(rows.rows.len > 100);
    }
    var grid = try Grid.init(a, 128, 2, 0);
    defer grid.deinit();
    try std.testing.expectError(error.NoStoredGround, storedGround(a, 4, 128, &grid));
}

test {
    _ = @import("island_test.zig");
}
