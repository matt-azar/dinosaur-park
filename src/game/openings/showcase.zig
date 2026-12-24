//! Native starting parks distributed with the viewer. The two CLI recipes
//! always produce fresh standalone saves and never open a player's profile.
const std = @import("std");
const park = @import("park");
const island = @import("../../world/island.zig");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Catalog = @import("../../integration/catalog.zig").Catalog;
const Capture = @import("../../saves/format.zig").Capture;
const economy = @import("../economy/economy.zig");
const research = @import("../research/research.zig");
const hz = @import("../../integration/clock.zig").HZ;

pub fn create(init: std.process.Init, args: []const [:0]const u8, out: *std.Io.Writer) !void {
    if (args.len != 4 or !std.mem.eql(u8, args[2], "--save")) return error.InvalidArguments;
    const starter = std.mem.eql(u8, args[1], "starter");
    const a = init.gpa;
    var catalog = try Catalog.defaults(a);
    defer catalog.deinit();
    defer park.world.shutdown();
    const land = if (starter)
        try island.showcase(a, &catalog, 12345, 128, .sandbox)
    else
        try island.showcase(a, &catalog, 12, 256, .park);
    defer a.free(land.bytes);
    var s = try Simulation.init(try Capture.parse(land.bytes), a);
    defer s.deinit();
    if (starter) {
        // Staffed Park uses the same sandbox commands, including its own
        // construction grants and incubation queue, as the in-game button.
        try @import("../simulation/command.zig").load(&s, @import("content").file("examples/operations.json"));
        try advance(&s, 3320);
    } else try furnish(&s);
    try s.saveTo(a, init.io, args[3]);
    try out.print("PARK recipe={s} mode={s} tick={d} lots={d} animals={d} guests={d} cash={d}\n", .{
        args[1],                                  @tagName(s.progress.mode), s.time.tick,      s.buildings.rows.items.len,
        s.population.?.registry.count(.dinosaur), s.visits.count(),          s.economy.?.cash,
    });
}

/// Showcase Park on a fresh `island.showcase(.., 12, 256, .park)` island, as
/// the recipe saves it. The interface comparison builds it in place.
pub fn furnish(s: *Simulation) !void {
    const data = s.catalog.?.data();
    s.time.tick = 12 * economy.dayTicks(data);
    park.world.get().tick = s.time.tick;
    s.economy = economy.Economy.init(data, s.time.tick);
    @import("../economy/price_study.zig").follow(s);
    const morning: usize = @intFromFloat(@round(0.53139 * @as(f64, @floatFromInt(economy.dayTicks(data)))));
    try @import("showcase_layout.zig").publish(s);
    try @import("showcase_animals.zig").install(s, morning);
    try s.visits.exhibits.update(s);
    _ = try @import("../economy/marketing.zig").apply(s, .{ .mascot = "triceratops" }, 0);
    // Open for just over half a day. The authored park was saved
    // 0.53139 days into day 13. All visitors pay and navigate normally.
    for (0..morning) |i| {
        if (i % (2 * hz) == 0) try sendTeam(s);
        try advance(s, 1);
    }
    try inherit(s, 960940);
    try check(s);
}

fn advance(s: *Simulation, count: usize) !void {
    for (0..count) |_| {
        try s.step();
        while (s.events.pop()) |event| {
            if (event.kind == .rejected or event.kind == .hatch_failed) {
                std.log.err("Starting park at tick {d}: {s}", .{ event.tick, event.detail });
                return error.StartingParkFailed;
            }
        }
    }
}

// As in ShowcaseBuilder._step, prefer sites containing the largest
// weighted share of incomplete genomes. A free team departs every 2 s.
fn sendTeam(s: *Simulation) !void {
    const data = s.catalog.?.data();
    const r = &s.research.?.r;
    if (r.digs[r.teams(data) - 1] != null or s.economy.?.cash <= 60000) return;
    var best: ?[]const u8 = null;
    var score: f64 = 0;
    for (data.dig_sites) |site| {
        _ = research.quote(s, .expedition, site.id) catch |err| switch (err) {
            error.InsufficientFunds, error.SurveyRequired => continue,
            else => return err,
        };
        var weight: f64 = 0;
        for (site.species) |find| {
            const i = try @import("../dinosaurs/hatch.zig").speciesIndex(data, find.id);
            weight += (1 - r.species[i].genome) * @as(f64, @floatFromInt(find.weight));
        }
        if (weight > score) {
            best = site.id;
            score = weight;
        }
    }
    if (best) |site| _ = try research.start(s, .expedition, site, 0);
}

// The authored survey supplies the closing balance, not eleven days of
// itemized sales. Put a single capital grant in the opening statement and
// retain the morning's live receipts, expenses, prizes and guests verbatim.
fn inherit(s: *Simulation, cash: i64) !void {
    const book = &s.economy.?;
    if (book.cash > cash or book.day != 13 or book.history.len != 0 or book.debt != 0)
        return error.InvalidShowcaseOpening;
    const grant = economy.Line{ .category = .grants, .amount = @intCast(cash - book.cash) };
    try book.check(grant);
    var opening = @import("../economy/finance.zig").Totals{};
    opening.record(grant);
    book.first = book.day - 1;
    book.history.append(.{
        .day = book.first,
        .cash = s.catalog.?.data().settings.start_money + opening.net(),
        .debt = 0,
        .fee = book.prices.fee,
        .peak = 0,
        .totals = opening,
    });
    book.lifetime.record(grant);
    book.cash += grant.delta();
}

fn check(s: *Simulation) !void {
    const stats = s.visits.stats;
    if (!s.buildings.open or s.visits.count() == 0 or stats.tickets == 0 or
        stats.views == 0 or stats.purchases == 0) return error.InactiveShowcase;
    if (s.story.stage != 0 or s.story.written != 0 or s.story.moby.mode != .away)
        return error.ShowcaseStoryStarted;
    if (s.research.?.r.digs[0] == null or s.visits.market.mascot == null)
        return error.IncompleteShowcase;
    if (s.network.lines.len != 1 or s.network.lines[0].stops.len != 5 or
        s.ops.stats.stops < 5 or s.ops.stats.boardings == 0)
        return error.BadShowcaseRoute;
    if (s.ops.stations.items.len != 1 or s.ops.stations.items[0].route.len < 6)
        return error.BadShowcaseTour;
    const pop = &s.population.?;
    for (pop.herd.kernel.d_live, 0..) |live, i| {
        if (live != 0 and !@import("../buildings/construction.zig").exhibited(s, i)) return error.ShowcaseEscape;
    }
}
