//! Paired with tools/comparison/research_story.gd. Keep the same catalog,
//! seed and simultaneous returns as the Godot measurements.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const research = @import("research.zig");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const records = @import("../buildings/building_records.zig");
const construction = @import("../buildings/construction.zig");
const capture = @import("../../saves/format.zig").Capture;
const dt = @import("../../integration/clock.zig").TICK;
const Text = []const u8;

pub const Park = struct {
    bytes: []u8,
    sim: Simulation,
    loaded: bool = true,

    pub fn init() !Park {
        var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
        defer catalog.deinit();
        errdefer park.world.shutdown();
        const bytes = (try @import("../../world/island.zig").createMode(t.allocator, &catalog, 12345, 128, .park)).bytes;
        errdefer t.allocator.free(bytes);
        return .{ .bytes = bytes, .sim = try Simulation.init(try capture.parse(bytes), t.allocator) };
    }

    pub fn restart(p: *Park) !void {
        const bytes = try p.sim.checkpoint(t.allocator);
        p.sim.deinit();
        t.allocator.free(p.bytes);
        p.bytes = bytes;
        p.loaded = false;
        p.sim = try Simulation.init(try capture.parse(bytes), t.allocator);
        p.loaded = true;
    }

    pub fn deinit(p: *Park) void {
        if (p.loaded) p.sim.deinit();
        t.allocator.free(p.bytes);
        park.world.shutdown();
    }

    pub fn place(p: *Park, id: Text) !void {
        const s = &p.sim;
        const data = s.catalog.?.data();
        const x: u16 = @intCast(24 + s.buildings.rows.items.len * 8);
        const lot = try s.buildings.add(t.allocator, data, try records.typeIndex(data, id), .{ .x = x, .z = 28 }, 0);
        s.time.tick = @max(s.time.tick, s.buildings.get(lot).?.ready);
    }

    // The research block can be read separately when a test is driving
    // controlled lab counts or artificial timings without advancing a day.
    fn reload(p: *Park) !void {
        const s = &p.sim;
        var saved = std.Io.Writer.Allocating.init(t.allocator);
        defer saved.deinit();
        try s.research.?.write(&saved.writer);
        const restored = try research.State.init(t.allocator, s.catalog.?.data(), 12345, saved.written());
        s.research.?.deinit();
        s.research = restored;
    }
};

test "research-story simultaneous digs resolve newest first after a one-tick reload" {
    var p = try Park.init();
    defer p.deinit();
    const s = &p.sim;
    const r = &s.research.?.r;
    const data = s.catalog.?.data();
    try t.expectEqual(2, r.teams(data));
    try t.expectEqual(250000, s.economy.?.cash);
    for (data.dig_sites, 0..) |row, i| try t.expectEqual(i == 0, r.siteOpen(data, row.id));
    try t.expectError(error.SurveyRequired, s.submit(.{ .expedition = "kestrel" }));
    s.economy.?.cash = 3999;
    try t.expectError(error.InsufficientFunds, s.submit(.{ .expedition = "ashfall" }));
    s.economy.?.cash = 250000;
    r.studied[0] = true;
    for ([_]Text{ "ashfall", "kestrel" }, [_]u32{ 4000, 6000 }, [_]f64{ 192, 288 }, 0..) |id, cost, seconds, i| {
        const q = try research.quote(s, .expedition, id);
        try t.expectEqual(cost, q.cost);
        try t.expectEqual(seconds, q.seconds);
        try s.submit(.{ .expedition = id });
        try t.expectEqual(seconds, r.digs[i].?.left);
        r.digs[i].?.left = dt;
    }
    try t.expectError(error.NoDigTeamAvailable, s.submit(.{ .expedition = "ashfall" }));
    try t.expectEqual(240000, s.economy.?.cash);
    try p.reload();
    s.events.clear();
    try research.returns(s);
    var warnings: u8 = 0;
    var back: u8 = 0;
    while (s.events.pop()) |e| switch (e.kind) {
        .dig_returned => {
            try t.expectEqualStrings(if (back == 0) "kestrel" else "ashfall", e.detail);
            try t.expectEqual(2, e.value);
            back += 1;
        },
        .fossil_lab_needed => warnings += 1,
        else => {},
    };
    try t.expectEqual(2, warnings);
    try t.expectEqual(2, back);
    try t.expectEqual(2, r.completed);
    try t.expectEqual(2, r.species[1].fossils);
    try t.expectEqual(2, r.species[2].fossils);
    for (r.digs) |job| try t.expect(job == null);
    r.studied[2] = true;
    try p.reload();
    try t.expectEqual(3, r.teams(data));
    for (0..3) |_| try s.submit(.{ .expedition = "ashfall" });
    try t.expectError(error.NoDigTeamAvailable, s.submit(.{ .expedition = "ashfall" }));
}

test "research-story duplicate fossils pay for both queued and returning finds" {
    var p = try Park.init();
    defer p.deinit();
    try p.place("fossil_lab");
    const s = &p.sim;
    const r = &s.research.?.r;
    const ledger = &s.economy.?;
    const cash = ledger.cash;
    r.species[1] = .{ .fossils = 1, .genome = 1 };
    r.lab_progress = 0.99999;
    try research.advance(s);
    try t.expectEqual(cash + 1300, ledger.cash);
    try t.expectEqual(0, r.species[1].fossils);
    try s.submit(.{ .expedition = "ashfall" });
    r.digs[0].?.left = dt;
    try research.returns(s);
    try t.expectEqual(3900, ledger.today.get(.fossil_sales));
    try t.expectEqual(4000, ledger.today.get(.research));
    try t.expectEqual(cash - 100, ledger.cash);
    try t.expectEqual(0, ledger.today.profit());
    try t.expectEqual(0, r.species[1].fossils);
    try t.expectEqual(1, r.species[1].genome);
}

test "research-story milestone order, lab loss, five-lab speed cap and decoding" {
    var p = try Park.init();
    defer p.deinit();
    const s = &p.sim;
    const data = s.catalog.?.data();
    const r = &s.research.?.r;
    try t.expectError(error.FossilLabRequired, s.submit(.{ .study = "survey_kestrel" }));
    try p.place("fossil_lab");
    try s.submit(.{ .study = "survey_kestrel" });
    r.species[0].fossils = 1;
    r.species[1] = .{ .genome = 0.4004, .fossils = 1 };
    r.species[2] = .{ .genome = 0.95, .fossils = 1 };
    try t.expectEqual(@as(?usize, 2), r.nextFossil(data));
    for ([_]f64{ 1, 1.25, 1.5, 1.75, 2, 2 }, 1..) |speed, n| {
        if (n > 1) try p.place("fossil_lab");
        const before = r.study.?.left;
        const done = r.lab_progress;
        try research.advance(s);
        try t.expectApproxEqAbs(before - dt * speed, r.study.?.left, 1e-9);
        try t.expectApproxEqAbs(done + dt * @as(f64, @floatFromInt(n)) / (18.0 * 0.8), r.lab_progress, 1e-9);
    }
    const left = r.study.?.left;
    s.buildings.rows.clearRetainingCapacity();
    try research.advance(s);
    try t.expectEqual(left, r.study.?.left);
    try t.expectEqual(0, r.lab_progress);
    try p.reload();
    try p.place("fossil_lab");
    s.events.clear();
    for ([_]usize{ 2, 1, 0 }) |i| {
        try t.expectEqual(@as(?usize, i), r.nextFossil(data));
        r.lab_progress = 0.999999;
        try research.advance(s);
        try t.expectEqual(0, r.species[i].fossils);
    }
    try t.expectApproxEqAbs(@as(f64, 0.5005), r.species[1].genome, 1e-9);
    try t.expectEqual(1, r.species[2].genome);
    var ready = false;
    var complete = false;
    while (s.events.pop()) |e| switch (e.kind) {
        .genome_ready => ready = e.value == 1 and std.mem.eql(u8, e.detail, "deinonychus"),
        .genome_complete => complete = std.mem.eql(u8, e.detail, "thescelosaurus"),
        else => {},
    };
    try t.expect(ready and complete);
    try t.expectError(error.EmbryologyRequired, s.research.?.canHatch(data, 1));
}

test "research-story every study and engineering project costs, conflicts and unlocks" {
    var p = try Park.init();
    defer p.deinit();
    const s = &p.sim;
    const data = s.catalog.?.data();
    const r = &s.research.?.r;
    try p.place("fossil_lab");
    try t.expectError(error.ResearchPrerequisite, s.submit(.{ .study = "field_camp" }));
    try t.expectError(error.ResearchPrerequisite, s.submit(.{ .project = "catering" }));
    try t.expectError(error.InsufficientGenome, s.submit(.{ .study = "embryo_deinonychus" }));
    s.economy.?.cash = 4999;
    try t.expectError(error.InsufficientFunds, s.submit(.{ .study = "survey_kestrel" }));
    s.economy.?.cash = 2_000_000;
    const initial = s.economy.?.cash;
    try t.expectEqual(18, data.paleo.len);
    for (data.paleo, 0..) |study, i| {
        if (study.species) |id| {
            const j = (try recordsFor(data.species, id));
            r.species[j].genome = data.settings.hatch_genome - 0.0001;
            try t.expectError(error.InsufficientGenome, s.submit(.{ .study = study.id }));
            r.species[j].genome = data.settings.hatch_genome;
            try t.expectError(error.EmbryologyRequired, s.research.?.canHatch(data, j));
        }
        if (study.site) |site| try t.expectError(error.SurveyRequired, research.quote(s, .expedition, site));
        const before = s.economy.?.cash;
        try s.submit(.{ .study = study.id });
        try t.expectEqual(study.cost, before - s.economy.?.cash);
        try t.expectEqual(480.0 * study.days, r.study.?.left);
        try t.expectError(error.StudyInProgress, s.submit(.{ .study = study.id }));
        r.study.?.left = dt;
        try research.advance(s);
        try t.expect(r.study == null and r.studied[i]);
        if (study.site) |site| _ = try research.quote(s, .expedition, site);
        if (study.species) |id| try s.research.?.canHatch(data, try recordsFor(data.species, id));
        try t.expectError(error.AlreadyStudied, s.submit(.{ .study = study.id }));
    }
    try t.expectEqual(3, r.teams(data));
    try t.expectEqual(276000, initial - s.economy.?.cash);
    const science = s.economy.?.cash;
    try t.expectEqual(13, data.tech.len);
    var unlocked: usize = 0;
    for (data.tech, 0..) |project, i| {
        for (project.unlocks) |key| try t.expectError(error.DevelopmentRequired, s.research.?.checkUnlock(data, key));
        const before = s.economy.?.cash;
        try s.submit(.{ .project = project.id });
        try t.expectEqual(project.cost, before - s.economy.?.cash);
        try t.expectEqual(480.0 * project.days, r.projects[0].?.left);
        try t.expectError(error.ProjectInProgress, s.submit(.{ .project = project.id }));
        r.projects[0].?.left = dt;
        try research.advance(s);
        try t.expect(r.projects[0] == null and r.unlocked[i]);
        for (project.unlocks) |key| {
            try s.research.?.checkUnlock(data, key);
            unlocked += 1;
        }
        try t.expectError(error.AlreadyDeveloped, s.submit(.{ .project = project.id }));
    }
    try t.expectEqual(31, unlocked);
    try t.expectEqual(122000, science - s.economy.?.cash);
    try p.reload();
    for (r.studied) |done| try t.expect(done);
    for (r.unlocked) |done| try t.expect(done);
}

pub fn recordsFor(rows: anytype, id: Text) !u8 {
    for (rows, 0..) |row, i| if (std.mem.eql(u8, row.id, id)) return @intCast(i);
    return error.UnknownRecord;
}

test "research-story workshop removal waits, promotes and preserves simultaneous projects" {
    for ([_]bool{ true, false }) |replace| {
        var p = try Park.init();
        defer p.deinit();
        const s = &p.sim;
        const r = &s.research.?.r;
        try s.submit(.{ .project = "guest_services" });
        try t.expectError(error.NoProjectSlot, s.submit(.{ .project = "engineering" }));
        try p.place("rd_workshop");
        try s.submit(.{ .project = "engineering" });
        s.buildings.rows.clearRetainingCapacity();
        r.projects[0].?.left = dt * 2;
        r.projects[1].?.left = dt;
        try p.reload();
        try research.advance(s);
        try t.expectEqual(dt, r.projects[1].?.left);
        if (replace) try p.place("rd_workshop");
        try research.advance(s);
        try t.expect(r.unlocked[0] and r.projects[1] == null);
        try t.expectEqual(replace, r.unlocked[2]);
        if (!replace) {
            try t.expectEqual(2, r.projects[0].?.index);
            try p.reload();
            try research.advance(s);
            try t.expect(r.unlocked[2]);
        }
        try t.expect(r.projects[0] == null);
    }
}

test "research-story hatcheries free both slots after thirty seconds and charge once" {
    var p = try Park.init();
    defer p.deinit();
    const s = &p.sim;
    const egg: @FieldType(@import("../simulation/command.zig").Action, "incubate") = .{ .species = "edmontosaurus" };
    try t.expectError(error.HatcheryRequired, s.submit(.{ .incubate = egg }));
    try p.place("hatchery");
    for (0..2) |_| try s.submit(.{ .incubate = egg });
    try t.expectError(error.HatcheryBusy, s.submit(.{ .incubate = egg }));
    try p.place("hatchery");
    _ = try construction.incubator(s, "edmontosaurus");
    try t.expectEqual(12000, s.economy.?.today.get(.incubation));
    s.time.tick += 449;
    try construction.tick(s);
    try t.expectEqual(0, s.buildings.waiting[0]);
    s.time.tick += 1;
    try construction.tick(s);
    try t.expectEqual(2, s.buildings.waiting[0]);
    for (s.buildings.rows.items) |lot| for (lot.eggs) |slot| try t.expect(slot == null);
    try t.expectError(error.HatchSiteBlocked, s.submit(.{ .release_hatchling = .{ .species = "edmontosaurus", .x = 0, .z = 0 } }));
    try t.expectEqual(2, s.buildings.waiting[0]);
    for (0..2) |_| try s.submit(.{ .sell_hatchling = egg });
    try t.expectEqual(1200, s.economy.?.today.get(.sales));
    try t.expectError(error.NoHatchlingReady, s.submit(.{ .sell_hatchling = egg }));
    try t.expectEqual(239200, s.economy.?.cash);
}

test "research-story park, Apex Exhibit, sandbox and reserve grants persist before tick one" {
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    const modes = @import("../progression/progress.zig");
    for ([_]modes.Mode{ .park, .exercise, .sandbox, .reserve }) |mode| {
        const source = if (mode == .exercise)
            try @import("../missions/scenario.zig").start(t.allocator, &catalog, .apex, false)
        else
            try @import("../../world/island.zig").createMode(t.allocator, &catalog, 12345, 128, mode);
        var p = Park{ .bytes = source.bytes, .sim = try Simulation.init(try capture.parse(source.bytes), t.allocator) };
        defer p.deinit();
        const s = &p.sim;
        const egg = @as(@FieldType(@import("../simulation/command.zig").Action, "sell_hatchling"), .{ .species = "edmontosaurus" });
        for (0..2) |round| {
            if (round != 0) try p.restart();
            try t.expectEqual(mode, s.progress.mode);
            try t.expectEqual(0, s.time.tick);
            if (mode == .reserve or mode == .sandbox) {
                try t.expect(s.research == null);
                try t.expectError(error.ResearchDisabled, research.quote(s, .expedition, "ashfall"));
                if (mode == .reserve) try t.expectError(error.ParkRequired, s.submit(.{ .sell_hatchling = egg }));
                continue;
            }
            const data = s.catalog.?.data();
            const r = &s.research.?.r;
            try t.expectEqual(if (mode == .exercise) @as(i64, 62000) else 250000, s.economy.?.cash);
            try t.expectEqual(2, r.teams(data));
            for (data.dig_sites, 0..) |row, i| try t.expectEqual(i == 0, r.siteOpen(data, row.id));
            for (data.species, r.species, 0..) |spec, state, i| {
                const known = i == 0 or (mode == .exercise and std.mem.eql(u8, spec.id, "tyrannosaurus"));
                try t.expectEqual(@as(f64, @floatFromInt(@intFromBool(known))), state.genome);
                if (known) try s.research.?.canHatch(data, i) else try t.expectError(error.InsufficientGenome, s.research.?.canHatch(data, i));
            }
            for (data.tech, r.unlocked) |project, done| {
                const given = std.mem.eql(u8, project.id, "guest_services") or std.mem.eql(u8, project.id, "engineering") or std.mem.eql(u8, project.id, "security");
                try t.expectEqual(mode == .exercise and given, done);
            }
        }
        if (mode == .exercise) {
            try s.submit(.{ .scenario = .begin });
            s.buildings.waiting[0] = 1;
            try s.submit(.{ .sell_hatchling = egg });
            try t.expectEqual(62600, s.economy.?.cash);
            try t.expectEqual(600, s.economy.?.today.get(.sales));
        }
    }
}
