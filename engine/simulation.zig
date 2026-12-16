//! One running park. The executable and viewer share the same ticks and saves.
//! A capture owns its input bytes for the lifetime of the simulation.
const std = @import("std");
const park = @import("park");
const format = @import("format.zig");
const world = @import("world.zig");
const clock = @import("clock.zig");
const guests = @import("guests.zig");
const walks = @import("guest_routes.zig");
const Catalog = @import("catalog.zig").Catalog;
const Population = @import("population.zig").Population;
const behavior = @import("behavior.zig");
const Scenery = @import("viewer/scenery.zig").Scenery;
const save = @import("save.zig");
const Allocator = std.mem.Allocator;
const Sha256 = std.crypto.hash.sha2.Sha256;

/// Synthetic frames for the CLI and offscreen viewer. Subtract successive
/// timestamps rounded up to whole nanoseconds. Each second totals exactly
/// one billion nanoseconds, even at rates such as 60 or 144 Hz.
pub fn frameDuration(index: u64, fps: u32) u64 {
    std.debug.assert(fps != 0);
    const start = (index % fps) * std.time.ns_per_s + fps - 1;
    return (start + std.time.ns_per_s) / fps - start / fps;
}

test "a second of synthetic frames preserves a saved phase next to a tick boundary" {
    const phase = 999_999_995;
    for ([_]u32{ 24, 30, 59, 60, 144, 1000 }) |fps| {
        for ([_]u8{ 1, 2, 4 }) |speed| {
            var time = clock.Clock{ .phase = phase, .speed = speed };
            var due: u32 = 0;
            for (0..fps) |index| due += try time.frame(frameDuration(index, fps));
            try std.testing.expectEqual(@as(u32, clock.HZ * speed), due);
            try std.testing.expectEqual(phase, time.phase);
        }
    }
}

/// Each host calls park.world.shutdown() after its last simulation and search.
pub fn loadMap(input: format.Capture, alloc: Allocator) !void {
    const w = park.world.get();
    w.seed = input.seed;
    w.tick = input.tick;
    try world.load(&w.map, input.map, alloc);
}

/// Runtime replacements for the two initially borrowed landscape sections.
pub const Landscape = struct {
    map: []u8,
    scenery: []u8,

    pub fn deinit(self: Landscape, alloc: Allocator) void {
        alloc.free(self.map);
        alloc.free(self.scenery);
    }
};

pub const Simulation = struct {
    allocator: Allocator,
    landscape: ?Landscape = null,
    input: format.Capture,
    time: clock.Clock,
    visitors: guests.GuestBatch,
    population: ?Population,
    scenery: Scenery,
    catalog: ?Catalog = null,
    dinosaur_stats: behavior.Stats = .{},
    guest_routes: u64 = 0,

    pub fn init(input: format.Capture, alloc: Allocator) !Simulation {
        var visitors = if (input.kind == .save)
            try guests.GuestBatch.restore(input.guests)
        else
            try guests.GuestBatch.init(input.guests);
        errdefer visitors.deinit();
        if (visitors.version != @as(f64, @floatFromInt(input.graph_version))) return error.InvalidGraphVersion;
        var scenery = try Scenery.init(alloc, if (input.kind == .legacy) "\x00\x00\x00\x00" else input.scenery);
        errdefer scenery.deinit();
        var catalog = if (input.catalog.len != 0) try Catalog.parse(alloc, input.catalog) else null;
        errdefer if (catalog) |*data| data.deinit();
        var population = if (input.kind == .legacy) null else try Population.init(input, &visitors, alloc);
        errdefer if (population) |*p| p.deinit();
        if (catalog) |*data| {
            const map = &park.world.get().map;
            const settings = &data.data().settings;
            if (population == null or settings.day_length != population.?.herd.kernel.tune.Game_DAY_LENGTH or
                !settings.supportsSize(@intCast(map.n)) or map.field.cell != settings.cell or map.water_level != settings.water_level)
                return error.InconsistentCatalog;
        }
        return .{
            .allocator = alloc,
            .input = input,
            .time = input.time,
            .visitors = visitors,
            .scenery = scenery,
            .catalog = catalog,
            .population = population,
        };
    }

    pub fn deinit(self: *Simulation) void {
        if (self.population) |*p| p.deinit();
        if (self.catalog) |*data| data.deinit();
        self.scenery.deinit();
        self.visitors.deinit();
        if (self.landscape) |data| data.deinit(self.allocator);
    }

    pub fn step(self: *Simulation) !void {
        if (self.time.tick == std.math.maxInt(i64)) return error.TickOverflow;
        const tick = try self.time.step();
        park.world.get().tick = tick;
        if (self.population) |*p| {
            // The game ticks visitors first, before any of the animal decisions.
            try p.traffic(&self.visitors);
            var events = self.visitors.tickEvents(clock.TICK);
            defer events.deinit();
            self.guest_routes += walks.continueWalks(&self.visitors, events.steps.items());
            self.dinosaur_stats.add(try behavior.step(&p.herd, tick, clock.TICK));
            try p.sync(&self.visitors);
        } else {
            // The original DPARK001 fixtures have only guest movement inputs.
            self.visitors.step(clock.TICK);
        }
    }

    pub fn frame(self: *Simulation, ns: u64) !void {
        const due = try self.time.frame(ns);
        for (0..due) |_| try self.step();
    }

    pub fn checkpoint(self: *Simulation, alloc: Allocator) ![]u8 {
        const p = if (self.population) |*p| p else return error.CaptureRequired;
        try p.validate(&self.visitors);
        return save.encode(alloc, self.input, self.time, &p.registry, &self.visitors, &p.herd);
    }

    pub fn saveTo(self: *Simulation, alloc: Allocator, io: std.Io, path: []const u8) !void {
        const bytes = try self.checkpoint(alloc);
        defer alloc.free(bytes);
        try save.create(.cwd(), io, path, bytes);
    }

    /// Compare simulation state at the same tick even if the host is paused
    /// or delivering frames at a different speed. The save digest also covers
    /// the frame accumulator, speed and pause flag.
    pub fn digest(self: *Simulation, alloc: Allocator) ![32]u8 {
        var output: [32]u8 = undefined;
        if (self.population == null) {
            var bytes = std.Io.Writer.Allocating.init(alloc);
            defer bytes.deinit();
            try self.visitors.writeState(&bytes.writer);
            Sha256.hash(bytes.written(), &output, .{});
            return output;
        }
        const bytes = try self.checkpoint(alloc);
        defer alloc.free(bytes);
        const snapshot = try format.Capture.parse(bytes);
        var hash = Sha256.init(.{});
        hash.update(bytes[0..32]);
        for ([_][]const u8{ snapshot.map, snapshot.scenery, snapshot.entities, snapshot.guests, snapshot.dinos }) |section| {
            var size: [4]u8 = undefined;
            std.mem.writeInt(u32, &size, @intCast(section.len), .little);
            hash.update(&size);
            hash.update(section);
        }
        hash.update(snapshot.catalog);
        hash.final(&output);
        return output;
    }
};
