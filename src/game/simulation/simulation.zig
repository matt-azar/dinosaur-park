//! One running park. The executable and viewer share the same ticks and saves.
//! A capture owns its input bytes for the lifetime of the simulation.
const std = @import("std");
const park = @import("park");
const trace = park.trace;
const Climate = @import("../../world/generation/climate.zig").Climate;
const format = @import("../../saves/format.zig");
const world = @import("../../world/world.zig");
const clock = @import("../../integration/clock.zig");

comptime {
    std.debug.assert(park.timers.HZ == clock.HZ);
}
const guests = @import("../visitors/guests.zig");
const walks = @import("../visitors/guest_routes.zig");
const command = @import("command.zig");
const event_stream = @import("events.zig");
const Catalog = @import("../../integration/catalog.zig").Catalog;
const Buildings = @import("../buildings/building_records.zig").Table;
const books = @import("../economy/economy.zig");
const Visits = @import("../visitors/visitor_records.zig").Visits;
const Office = @import("../staff/operation_records.zig").Office;
const operations = @import("../staff/operations.zig");
const Population = @import("population.zig").Population;
const behavior = @import("../dinosaurs/behavior.zig");
const Scenery = @import("../../presentation/scenery.zig").Scenery;
const save = @import("../../saves/save.zig");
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
    /// The map section before the last edit, kept to copy the next edit
    /// into without mapping fresh memory (world/edit.zig `Draft`).
    spare: []u8 = &.{},
    /// The last edit was the lakes' or the woods' own, not the player's.
    natural: bool = false,

    pub fn deinit(self: Landscape, alloc: Allocator) void {
        alloc.free(self.map);
        alloc.free(self.scenery);
        if (self.spare.len != 0) alloc.free(self.spare);
    }
};

pub const Simulation = struct {
    allocator: Allocator,
    landscape: ?Landscape = null,
    commands: command.Queue = .{},
    events: event_stream.Stream = .{},
    output: ?*std.Io.Writer = null,
    input: format.Capture,
    time: clock.Clock,
    visitors: guests.GuestBatch,
    population: ?Population,
    scenery: Scenery,
    catalog: ?Catalog = null,
    buildings: Buildings = .{},
    advisers: @import("../advisers/advisers.zig").State = .{},
    owner: @import("../player/owner.zig").State = .{},
    // Cosmetic dirt, independent of saves and gameplay state.
    clothing: @import("../player/owner.zig").Clothing = .{},
    // Render interpolation only. A restored vehicle starts at its saved pose.
    previous_vehicle: ?@import("../player/owner_ride.zig").Pose = null,
    suspension: @import("../player/owner_suspension.zig").Suspension = .{},
    footing: @import("../player/owner_terrain.zig").Footing = .{},
    story: @import("../missions/story.zig").State = .{},
    survival: @import("../survival/survival.zig").State = .{},
    scenario: @import("../missions/scenario.zig").State = .{},
    gates: @import("../../world/park_gates.zig").State = .{},
    research: ?@import("../research/research.zig").State = null,
    progress: @import("../progression/progress.zig").State = .{},
    economy: ?books.Economy = null,
    visits: Visits = .{},
    ops: Office = .{},
    network: @import("../vehicles/bus_map.zig").Network = .{},
    dinosaur_stats: behavior.Stats = .{},
    guest_routes: u64 = 0,
    // Derived each tick before the animals decide. Never saved.
    dome_guests: @import("../buildings/dome_guests.zig").Watchers = .{},
    forecast: ?@import("../../world/weather.zig").State = null,
    // The weather's part, worked out from the calendar. Never saved.
    lakes: @import("../../world/lakes.zig").State = .{},

    /// How dry or lush the island was made. Unknown on one from before
    /// 2026-12-21. `init` checked the section.
    pub fn climate(self: *const Simulation) Climate {
        return Climate.read(self.input.climate, @intCast(park.world.get().map.n)) catch unreachable;
    }

    pub fn init(input: format.Capture, alloc: Allocator) !Simulation {
        _ = try Climate.read(input.climate, @intCast(park.world.get().map.n));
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
        const progress = try @import("../progression/progress.zig").State.restore(alloc, input.progress, input.research.len != 0);
        var buildings = Buildings{};
        var economy: ?books.Economy = null;
        var ops = Office{};
        errdefer ops.deinit(alloc);
        var visits = Visits{};
        errdefer visits.deinit(alloc);
        errdefer buildings.deinit(alloc);
        if (catalog) |*data| {
            const map = &park.world.get().map;
            const settings = &data.data().settings;
            if (population == null or settings.day_length != population.?.herd.kernel.tune.Game_DAY_LENGTH or
                !settings.supportsSize(@intCast(map.n)) or map.field.cell != settings.cell or map.water_level != settings.water_level)
                return error.InconsistentCatalog;
            if (input.buildings.len != 0)
                buildings = try Buildings.restoreMode(alloc, data.data(), input.buildings, input.tick, @intCast(map.n), progress.mode);
            economy = try books.Economy.restore(data.data(), input.tick, input.finance);
            try economy.?.studies.validate(data.data(), &buildings);
            visits = try Visits.restore(alloc, input.visits, &population.?.registry, &visitors, &buildings, &economy.?, data.data(), input.tick, input.graph_version);
            ops = try Office.restore(alloc, input.operations, &population.?.registry, &buildings, input.tick, input.graph_version);
            try @import("../buildings/building_world.zig").validate(alloc, input.map, map, scenery.rows, &buildings, data.data(), input.tick);
            try @import("../buildings/building_feed.zig").Update.validate(map, &population.?.herd, data.data(), buildings.rows.items, input.tick);
        }
        var instance: Simulation = .{
            .allocator = alloc,
            .input = input,
            .commands = if (input.commands.len == 0) .{} else try command.Queue.restore(alloc, input.commands, input.tick),
            .time = input.time,
            .visitors = visitors,
            .scenery = scenery,
            .catalog = catalog,
            .buildings = buildings,
            .economy = economy,
            .visits = visits,
            .ops = ops,
            .population = population,
        };
        errdefer instance.commands.deinit(alloc);
        @import("../economy/price_study.zig").follow(&instance);
        instance.progress = progress;
        // Mission equipment limits must be known before validating the
        // inventory.
        instance.scenario = try @import("../missions/scenario.zig").State.restore(input.scenario);
        if (input.research.len != 0) {
            instance.research = try @import("../research/research.zig").State.init(alloc, instance.catalog.?.data(), input.seed, input.research);
        }
        errdefer if (instance.research) |*state| state.deinit();
        if (input.operations.len != 0) {
            try operations.validate(&instance);
        } else if (catalog != null) {
            // Earlier checkpoints have no staff records. Their legacy
            // timed rides can finish, but no live bus journey can exist.
            try @import("../staff/operation_validation.zig").validate(&instance);
        }
        if (input.advisers.len > 0) instance.advisers = try @import("../advisers/advisers.zig").State.restore(input.advisers, (instance.catalog orelse return error.GeneratedParkRequired).data(), input.tick);
        instance.owner = try @import("../player/owner.zig").State.restore(input.owner, &instance);
        if (input.story.len > 0) instance.story = try @import("../missions/story.zig").State.restore(alloc, input.story, (instance.catalog orelse return error.GeneratedParkRequired).data(), input.tick);
        errdefer instance.story.deinit(alloc);
        instance.survival = try @import("../survival/survival.zig").State.restore(input.survival);
        errdefer instance.survival.deinit();
        try @import("../survival/survival.zig").validate(&instance);
        try @import("../../world/lakes.zig").restore(&instance);
        @import("../wildlife/wildlife.zig").prepare(&instance);
        try @import("../wildlife/wildlife.zig").validate(&instance);
        try @import("../missions/scenario.zig").validate(&instance);
        try @import("../player/played_animal.zig").validate(&instance);
        instance.events.log = try @import("park_log.zig").Log.restore(input.park_log, input.tick);
        try instance.gates.restore(alloc, input.gates);
        return instance;
    }

    pub fn deinit(self: *Simulation) void {
        if (self.research) |*state| state.deinit();
        self.commands.deinit(self.allocator);
        self.survival.deinit();
        self.story.deinit(self.allocator);
        self.gates.deinit(self.allocator);
        self.network.deinit(self.allocator);
        self.ops.deinit(self.allocator);
        self.visits.deinit(self.allocator);
        self.buildings.deinit(self.allocator);
        if (self.population) |*p| p.deinit();
        if (self.catalog) |*data| data.deinit();
        self.scenery.deinit();
        self.visitors.deinit();
        if (self.landscape) |data| data.deinit(self.allocator);
    }

    /// Both clients submit immediate actions through the same dispatcher.
    /// A direct caller also receives the exact reason for a refusal.
    pub fn submit(self: *Simulation, action: command.Action) !void {
        try self.flush();
        const now = self.time.tick;
        try self.commands.schedule(self.allocator, now, &.{.{ .tick = now, .action = action }});
        try self.executeFront();
    }

    fn executeFront(self: *Simulation) !void {
        const record = self.commands.front().?;
        defer self.commands.discard(self.allocator);
        const outcome = command.execute(self, record);
        if (outcome) |_| {
            if (self.catalog != null) try operations.synchronize(self);
        } else |_| {}
        if (self.output) |out| try self.events.write(out);
        try outcome;
    }

    /// A rejected player action is an event. It does not cancel later
    /// actions on the same boundary or consume extra simulation time.
    pub fn flush(self: *Simulation) !void {
        while (self.commands.front()) |next| {
            if (next.tick > self.time.tick) break;
            self.executeFront() catch |err| switch (err) {
                error.OutOfMemory, error.WriteFailed => return err,
                else => {},
            };
        }
        if (self.output) |out| try self.events.write(out);
    }

    pub fn deckHeight(self: *const Simulation, cell: i32) ?f64 {
        const data = if (self.catalog) |*c| c.data() else return null;
        const n = park.world.get().map.n;
        if (cell < 0 or cell >= n * n) return null;
        const id = self.buildings.at(data, @intCast(@mod(cell, n)), @intCast(@divTrunc(cell, n))) orelse return null;
        const entry = self.buildings.get(id).?;
        if (entry.ready > self.time.tick or entry.broken) return null;
        return @import("../buildings/decks.zig").level(entry.definition(data).kind);
    }

    pub fn isReserve(self: *const Simulation) bool {
        return self.progress.mode == .reserve or self.isSurvival() or self.progress.mode == .mission;
    }

    pub fn isSurvival(self: *const Simulation) bool {
        return self.progress.mode == .survival;
    }

    /// Only a reserve's lakes rise and fall. Missions are balanced on full ones.
    pub fn hasLakes(self: *const Simulation) bool {
        return self.progress.mode == .reserve or self.isSurvival();
    }

    pub fn step(self: *Simulation) !void {
        return self.stepWithDriver(1);
    }

    fn stepWithDriver(self: *Simulation, drive_rate: u8) !void {
        const tick_zone = trace.zone(@src(), "Sim tick");
        defer tick_zone.end();
        try self.flush();
        if (self.scenario.locked()) return;
        if (self.time.tick == std.math.maxInt(i64)) return error.TickOverflow;
        if (self.catalog != null) try operations.synchronize(self);
        const tick = try self.time.step();
        park.world.get().tick = tick;
        tick_zone.value(@intCast(@max(0, tick)));
        if (self.population) |*p| {
            if (self.catalog != null) {
                const z = trace.zone(@src(), "Weather, owner, story");
                defer z.end();
                try @import("../../world/weather.zig").advance(self);
                try @import("../../world/lakes.zig").advance(self);
                self.gates.advance();
                try @import("../player/owner.zig").advance(self, drive_rate);
                try @import("../missions/story.zig").advance(self);
                try operations.before(self);
            }
            // The game ticks visitors first, before any of the animal decisions.
            const guests_zone = trace.zone(@src(), "Guests");
            try p.traffic(&self.visitors);
            if (self.catalog != null) {
                const count = self.visits.count();
                self.visitors.budget = @max(8, (count * 2 + 14) / 15 + 2);
                self.visitors.starts = @max(3, (count + 99) / 100);
            }
            var events = self.visitors.tickEvents(clock.TICK);
            defer events.deinit();
            const routes = if (self.catalog != null)
                try @import("../visitors/visitors.zig").step(self, &events)
            else
                walks.continueWalks(&self.visitors, events.steps.items());
            guests_zone.end();
            const animals_zone = trace.zone(@src(), "Animals");
            @import("../wildlife/wildlife.zig").prepare(self);
            @import("../buildings/dome_guests.zig").refresh(self);
            const stats = try behavior.stepWithGuests(&p.herd, tick, clock.TICK, &p.registry, self.dome_guests.items());
            self.guest_routes += routes;
            self.dinosaur_stats.add(stats);
            if (self.catalog != null) try books.payFeeders(self);
            if (self.catalog != null) try @import("../wildlife/wildlife.zig").advance(self);
            try @import("../player/played_animal.zig").step(self);
            try p.sync(&self.visitors);
            animals_zone.end();

            const rest_zone = trace.zone(@src(), "Buildings, research, books, advisers");
            defer rest_zone.end();
            if (stats.deaths != 0 or tick % (15 * clock.HZ) == 0) @import("../buildings/construction.zig").refreshStock(self);
            if (self.research != null) try @import("../research/research.zig").returns(self);
            try @import("../buildings/construction.zig").tick(self);
            if (self.research != null) try @import("../research/research.zig").advance(self);
            if (self.catalog != null) try operations.after(self);
            if (self.owner.mode == .ride) try @import("../player/owner_ride.zig").follow(self);
            try books.advance(self);
            if (self.catalog != null) {
                try @import("../economy/marketing.zig").advance(self);
                try @import("../progression/progress.zig").advance(self);
                try @import("../missions/scenario.zig").step(self);
                if (!self.isReserve()) try @import("../advisers/advisers.zig").advance(self);
            }
            command.activity(self, routes, stats);
        } else {
            // The original DPARK001 fixtures have only guest movement inputs.
            self.visitors.step(clock.TICK);
        }
        try self.flush();
    }

    pub fn frame(self: *Simulation, ns: u64) !void {
        return self.runFrame(ns, 1);
    }

    /// Live controls stay in real seconds at every park speed. Scripted inputs
    /// keep their documented duration in simulation ticks, including replays.
    pub fn playerFrame(self: *Simulation, ns: u64) !void {
        const played = @import("../player/played_animal.zig");
        if (played.resting(self)) {
            // A sleeping animal borrows 4x as the sleeping owner does.
            const selected = self.time.speed;
            defer self.time.speed = selected;
            self.time.speed = 4;
            return self.runFrame(ns, 4);
        }
        if (!self.isReserve() or played.active(self)) return self.runFrame(ns, self.time.speed);
        if (self.scenario.locked()) return;
        const controls = @import("../survival/control_time.zig");
        // Sleep borrows 4x without changing the selected speed saved in
        // the clock. Menus and explicit pause still stop the world.
        const speed: u8 = if (self.survival.life.asleep) 4 else self.time.speed;
        const phase = self.time.phase;
        const due = blk: {
            const selected = self.time.speed;
            defer self.time.speed = selected;
            self.time.speed = speed;
            break :blk try self.time.frame(ns);
        };
        self.survival.live_controls = true;
        defer self.survival.live_controls = false;
        // Account for exactly the elapsed real time up to each simulation
        // boundary, including a partial tick at the beginning and end.
        var used: u64 = 0;
        for (0..due) |i| {
            const at = (@as(u64, i + 1) * controls.tick - @as(u64, phase) * controls.scale) / speed;
            try controls.advance(self, at - used);
            used = at;
            try self.stepWithDriver(speed);
            if (self.scenario.locked()) return;
        }
        const elapsed = @as(u64, @min(ns, 60 * std.time.ns_per_s)) * controls.per_ns;
        try controls.advance(self, elapsed - used);
    }

    fn runFrame(self: *Simulation, ns: u64, drive_rate: u8) !void {
        if (self.scenario.locked()) return;
        const due = try self.time.frame(ns);
        for (0..due) |_| try self.stepWithDriver(drive_rate);
    }

    pub fn checkpoint(self: *Simulation, alloc: Allocator) ![]u8 {
        const bytes = try self.checkpointOpen(alloc);
        save.seal(bytes);
        return bytes;
    }

    /// `checkpoint` without its digest, for a caller that seals the bytes
    /// off the main thread (`save.seal`). Nothing else may read them first.
    pub fn checkpointOpen(self: *Simulation, alloc: Allocator) ![]u8 {
        const p = if (self.population) |*p| p else return error.CaptureRequired;
        try p.validate(&self.visitors);
        var input = self.input;
        var scheduled = std.Io.Writer.Allocating.init(alloc);
        defer scheduled.deinit();
        if (self.commands.next_id != 1 or input.commands.len != 0) {
            try self.commands.writeState(&scheduled.writer);
            input.commands = scheduled.written();
        }
        var lots = std.Io.Writer.Allocating.init(alloc);
        defer lots.deinit();
        if (self.buildings.next_id != 1 or input.buildings.len != 0) {
            try self.buildings.writeState(&lots.writer);
            input.buildings = lots.written();
        }
        var studies = std.Io.Writer.Allocating.init(alloc);
        defer studies.deinit();
        if (self.research) |*state| {
            try state.write(&studies.writer);
            input.research = studies.written();
        }
        var progress = std.Io.Writer.Allocating.init(alloc);
        defer progress.deinit();
        try self.progress.write(&progress.writer);
        input.progress = progress.written();
        var advisers_out = std.Io.Writer.Allocating.init(alloc);
        defer advisers_out.deinit();
        try self.advisers.write(&advisers_out.writer);
        input.advisers = advisers_out.written();
        var owner_out = std.Io.Writer.Allocating.init(alloc);
        defer owner_out.deinit();
        try self.owner.write(&owner_out.writer);
        input.owner = owner_out.written();
        var story_out = std.Io.Writer.Allocating.init(alloc);
        defer story_out.deinit();
        try self.story.write(&story_out.writer);
        input.story = story_out.written();
        var survival_out = std.Io.Writer.Allocating.init(alloc);
        defer survival_out.deinit();
        try self.survival.write(&survival_out.writer);
        input.survival = survival_out.written();
        var scenario_out = std.Io.Writer.Allocating.init(alloc);
        defer scenario_out.deinit();
        try self.scenario.write(&scenario_out.writer);
        input.scenario = scenario_out.written();
        var park_log_out = std.Io.Writer.Allocating.init(alloc);
        defer park_log_out.deinit();
        try self.events.log.write(&park_log_out.writer);
        input.park_log = park_log_out.written();
        var gates = std.Io.Writer.Allocating.init(alloc);
        defer gates.deinit();
        try self.gates.write(&gates.writer);
        input.gates = gates.written();
        var finances = std.Io.Writer.Allocating.init(alloc);
        defer finances.deinit();
        if (self.economy) |*e| {
            if (e.modified() or input.finance.len != 0) {
                try e.writeState(&finances.writer);
                input.finance = finances.written();
            }
        }
        var guests_out = std.Io.Writer.Allocating.init(alloc);
        defer guests_out.deinit();
        if (self.visits.modified() or input.visits.len != 0) {
            try self.visits.writeState(&guests_out.writer);
            input.visits = guests_out.written();
        }
        var staff_out = std.Io.Writer.Allocating.init(alloc);
        defer staff_out.deinit();
        if (self.ops.changed() or input.operations.len != 0) {
            try self.ops.writeState(&staff_out.writer);
            input.operations = staff_out.written();
        }
        var lakes_out = std.Io.Writer.Allocating.init(alloc);
        defer lakes_out.deinit();
        try @import("../../world/lakes.zig").write(&park.world.get().map, &lakes_out.writer);
        input.lakes = lakes_out.written();
        return save.encodeOpen(alloc, input, self.time, &p.registry, &self.visitors, &p.herd);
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
        hash.update(snapshot.commands);
        hash.update(snapshot.catalog);
        digestOptional(&hash, &snapshot);
        hash.final(&output);
        return output;
    }
};

// Save order differs after progress. Digest order is part of replay identity.
const digest_fields = [_][]const u8{
    "buildings", "finance", "visits", "operations", "research", "progress", "advisers", "owner", "story", "survival", "scenario", "park_log", "gates", "climate", "lakes",
};
comptime {
    if (digest_fields.len != format.optional_fields.len) @compileError("incomplete digest");
    for (format.optional_fields) |name| {
        var count: usize = 0;
        for (digest_fields) |field| count += @intFromBool(std.mem.eql(u8, field, name));
        if (count != 1) @compileError("expected one digest field for " ++ name);
    }
}

fn digestOptional(hash: *Sha256, snapshot: *const format.Capture) void {
    inline for (digest_fields) |field| hash.update(@field(snapshot, field));
}

test "populated optional sections retain the historical replay digest" {
    var snapshot: format.Capture = undefined;
    inline for (format.optional_fields) |field| @field(snapshot, field) = field;
    // An island from before 2026-12-21 has none.
    snapshot.climate = "";
    // Before 2026-12-23 drinking took nothing from a lake.
    snapshot.lakes = "";
    var hash = Sha256.init(.{});
    digestOptional(&hash, &snapshot);
    var bytes: [32]u8 = undefined;
    hash.final(&bytes);
    try std.testing.expectEqualStrings("295efbde97cf0f88acac4046984cc7b09dbf95b1e22e870098ba4914aa961b00", &std.fmt.bytesToHex(bytes, .lower));
}
