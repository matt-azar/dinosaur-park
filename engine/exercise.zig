//! Six park exercises use the same prices, arrivals, books and wildlife
//! as an ordinary game. Only the initial situation and goal differ.
const std = @import("std");
const park = @import("park");
const Simulation = @import("simulation.zig").Simulation;
const Catalog = @import("catalog.zig").Catalog;
const scenario = @import("scenario.zig");
const HZ = @import("clock.zig").HZ;
const wildlife = @import("wildlife.zig");
const arrival = @import("visitor_arrivals.zig");
const Text = []const u8;

pub fn rules(a: std.mem.Allocator, catalog: *const Catalog, def: *const scenario.Definition) !Catalog {
    // The opening balance is part of the scenario's own catalog. It is
    // neither a grant nor a receipt, so every statement reconciles.
    var data = catalog.data().*;
    data.settings.start_money = @intCast(def.money);
    const bytes = try std.json.Stringify.valueAlloc(a, data, .{});
    defer a.free(bytes);
    return Catalog.parse(a, bytes);
}

fn unlock(rows: anytype, flags: []bool, id: Text) !void {
    for (rows, 0..) |row, i| {
        if (!std.mem.eql(u8, id, row.id)) continue;
        if (flags[i]) return;
        flags[i] = true;
        for (row.needs) |need| try unlock(rows, flags, need);
        return;
    }
    return error.UnknownResearch;
}

fn funding(s: *Simulation, edit: bool) !void {
    const def = s.scenario.definition();
    const data = s.catalog.?.data();
    const r = &s.research.?.r;
    @memset(r.unlocked, edit);
    @memset(r.studied, edit);
    for (r.species, 0..) |*sp, i| sp.genome = if (i == 0 or edit) 1 else 0;
    for (def.unlock) |id| try unlock(data.tech, r.unlocked, id);
    if (def.genome) |species| {
        const i = try @import("hatch.zig").speciesIndex(data, species);
        r.species[i].genome = 1;
        for (data.paleo, 0..) |p, j| if (std.mem.eql(u8, p.species orelse continue, species)) {
            r.studied[j] = true;
            r.sponsored = @intCast(j);
        };
    }
    const e = &s.economy.?;
    if (e.prices.fee != def.fee) try e.prices.apply(data, .{ .key = "entrance", .value = @floatFromInt(def.fee) }, e.day);
    for (def.prices) |price| try e.prices.apply(data, .{ .key = price.key, .value = @floatFromInt(price.value) }, e.day);
    if (edit) e.record(.{ .category = .grants, .amount = @intCast(10_000_000 - def.money) }, &s.events, 0, 0);
}

pub fn setup(s: *Simulation) !void {
    const def = s.scenario.definition();
    try funding(s, s.scenario.status == .editing);
    try @import("exercise_layout.zig").install(s, def.layout);
    const stats = &s.visits.stats;
    const data = s.catalog.?.data();
    while (s.visits.count() < def.guests) {
        var group = arrival.roll(data, &s.economy.?.prices, stats.sequence + 1);
        // The guests in an authored park bought their tickets before the
        // challenge began. No initial sales count toward the profit goal.
        group.tickets = 0;
        for (group.members[0..group.size]) |*m| m.ticket = 0;
        try @import("visitor_people.zig").admit(s, &group, stats.sequence + 1);
        stats.sequence += 1;
    }
    try s.population.?.sync(&s.visitors);
    try s.ops.fences.refresh(s);
}

pub fn prepare(s: *Simulation) !void {
    if (s.time.tick != 0) return error.EditorRequiresInitialState;
    // A budget changed after saving an island becomes its new opening
    // balance. Keep all cross-references into the catalog alive, and write
    // the same settings to the checkpoint as to the live statement.
    const catalog = &s.catalog.?;
    const money: u32 = @intCast(s.scenario.definition().money);
    if (catalog.data().settings.start_money != money) {
        var data = catalog.data().*;
        data.settings.start_money = money;
        const bytes = try std.json.Stringify.valueAlloc(catalog.parsed.arena.allocator(), data, .{});
        catalog.parsed.value.settings.start_money = money;
        catalog.document = bytes;
        std.crypto.hash.sha2.Sha256.hash(bytes, &catalog.digest, .{});
        s.input.catalog = bytes;
    }
    s.economy = @import("economy.zig").Economy.init(catalog.data(), 0);
    try funding(s, false);
}

pub const Security = enum { absent, loose, weak, dry, secure };
pub const Progress = struct {
    day: u64,
    profit: i64,
    cash: i64,
    stars: f64,
    reviews: u32,
    deaths: u64,
    loose: u32 = 0,
    carried: u32 = 0,
    gaps: usize = 0,
    escaped_rex: bool = false,
    security: Security = .absent,

    pub fn met(p: Progress, s: *const Simulation) bool {
        const st = &s.scenario;
        const def = st.definition();
        if (p.reviews < def.reviews or p.stars < @as(f64, @floatFromInt(def.stars))) return false;
        return switch (st.id) {
            .turnaround => p.day > 1 and p.profit >= def.profit,
            .breakout => p.loose == 0 and p.carried == 0 and p.gaps == 0,
            .transit => st.riders >= def.riders,
            .storm_season => p.day > def.days and p.loose == 0 and p.carried == 0,
            .five_star => true,
            .apex => p.security == .secure,
            else => false,
        };
    }
};

// A player can fix the breach and open Objective before the dispatch
// cycle runs again, particularly while paused. Read the edited fence planes
// in that interval, without advancing jobs or modifying the cache from a HUD.
fn gaps(s: *const Simulation) usize {
    const stored = &s.ops.fences;
    if (s.scenario.id != .breakout or stored.graph == s.input.graph_version) return stored.gaps.items.len;
    const fence = @import("operation_fence.zig");
    const map = fence.Planes.read(s.input.map);
    var count: usize = 0;
    for (0..2 * map.len) |i| count += @intFromBool(map.health(i) == fence.destroyed);
    return count;
}

pub fn progress(s: *const Simulation) Progress {
    const e = &s.economy.?;
    var report = Progress{
        .day = e.day,
        .profit = e.lastProfit(),
        .cash = e.cash,
        .stars = 5 * (s.visits.rating() orelse 0),
        .reviews = s.visits.stats.recent_count,
        .deaths = s.ops.services.totals.lost,
        .gaps = gaps(s),
    };
    const p = &s.population.?;
    const m = &park.world.get().map;
    const species = s.catalog.?.data().species;
    for (p.herd.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = p.herd.kernel.dinoRow(i);
        if (d.has(park.spatial.DEAD | park.spatial.GONE)) continue;
        const h = p.registry.handle(.dinosaur, i) orelse continue;
        const loose = wildlife.escaped(s, h);
        const carried = d.has(park.spatial.CARRIED);
        if (loose) report.loose += 1;
        if (carried) report.carried += 1;
        const plan = &p.herd.plans[i];
        if (!std.mem.eql(u8, species[plan.wild.species].id, "tyrannosaurus")) continue;
        if (loose) report.escaped_rex = true;
        if (report.security == .secure) continue;
        report.security = .loose;
        if (loose or carried) continue;
        const c = m.cellOf(d.x, d.z);
        const region = if (m.isWater(c.x, c.z) and plan.home >= 0) m.region[@intCast(plan.home)] else m.regionOf(c.x, c.z);
        if (!m.isExhibit(region)) continue;
        const info = m.regionInfo(region) orelse continue;
        report.security = if (info.weak) .weak else if (info.shore.len == 0) .dry else .secure;
    }
    return report;
}

pub fn evaluate(s: *Simulation) !void {
    const st = &s.scenario;
    const def = st.definition();
    if (st.id == .breakout) try s.ops.fences.refresh(s);
    const p = progress(s);
    st.loose = if (p.loose != 0) st.loose + HZ else 0;
    const met = p.met(s);
    st.hold = if (met) st.hold + HZ else 0;
    // The day just closed counts before a deadline is declared missed.
    if (met and st.hold >= @as(u64, def.hold) * HZ) return scenario.finish(s, .none);
    if (st.id == .apex and p.escaped_rex) return scenario.finish(s, .escape);
    if (def.deaths != 0 and p.deaths >= def.deaths) return scenario.finish(s, .deaths);
    if (def.loose != 0 and st.loose > @as(u64, def.loose) * HZ) return scenario.finish(s, .loose);
    if (def.debt != 0 and p.cash < -def.debt) return scenario.finish(s, .debt);
    if (p.day > def.days) return scenario.finish(s, .time);
}

pub fn line(s: *const Simulation, buf: []u8) []const u8 {
    const st = &s.scenario;
    const def = st.definition();
    switch (st.status) {
        .editing => return std.fmt.bufPrint(buf, "Editing {s}", .{def.title}) catch def.title,
        .won => return std.fmt.bufPrint(buf, "{s} complete", .{def.title}) catch def.title,
        .lost => return std.fmt.bufPrint(buf, "{s} failed. {s}", .{ def.title, st.reason.label() }) catch def.title,
        else => {},
    }
    const p = progress(s);
    var tmp: [128]u8 = undefined;
    const brief: []const u8 = if (def.hold > 0 and p.met(s))
        std.fmt.bufPrint(&tmp, "Hold for {d} s", .{def.hold -| st.hold / HZ}) catch unreachable
    else switch (st.id) {
        .turnaround => if (p.day == 1) std.fmt.bufPrint(&tmp, "Earn ${d} in one day", .{def.profit}) catch unreachable else std.fmt.bufPrint(&tmp, "Last day {s}${d} of ${d}", .{ if (p.profit < 0) "-" else "", @abs(p.profit), @abs(def.profit) }) catch unreachable,
        .breakout => std.fmt.bufPrint(&tmp, "{d} loose, {d} in transit, {d} gaps", .{ p.loose, p.carried, p.gaps }) catch unreachable,
        .transit => std.fmt.bufPrint(&tmp, "{d} of {d} guests by bus", .{ st.riders, def.riders }) catch unreachable,
        .storm_season => std.fmt.bufPrint(&tmp, "{d:.1} of {d} stars, {d}/{d} reviews, {d} outside", .{ p.stars, def.stars, p.reviews, def.reviews, p.loose + p.carried }) catch unreachable,
        .five_star => std.fmt.bufPrint(&tmp, "{d:.1} of {d} stars, {d}/{d} reviews", .{ p.stars, def.stars, p.reviews, def.reviews }) catch unreachable,
        .apex => switch (p.security) {
            .absent => "Hatch a Tyrannosaurus",
            .loose => "Get the tyrant behind a fence",
            .weak => "Upgrade to high-security fence",
            .dry => "Add water to the exhibit",
            .secure => "Keep the tyrant secure",
        },
        else => return "",
    };
    return std.fmt.bufPrint(buf, "{s}   {s}   (day {d} of {d})", .{ def.title, brief, @min(p.day, def.days), def.days }) catch def.goal;
}
