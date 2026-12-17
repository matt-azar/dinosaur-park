//! Six park exercises use the same prices, arrivals, books and wildlife
//! as an ordinary game. Only the initial situation and goal differ.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Catalog = @import("../../integration/catalog.zig").Catalog;
const scenario = @import("scenario.zig");
const HZ = @import("../../integration/clock.zig").HZ;
const wildlife = @import("../wildlife/wildlife.zig");
const arrival = @import("../visitors/visitor_arrivals.zig");
const Text = []const u8;
const criteria = @import("scenarios/criteria.zig");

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

fn decode(s: *Simulation, id: Text, amount: f64, sponsor: bool) !void {
    const data = s.catalog.?.data();
    const research = &s.research.?.r;
    const i = try @import("../dinosaurs/hatch.zig").speciesIndex(data, id);
    research.species[i].genome = amount;
    if (amount < data.settings.hatch_genome) return;
    for (data.paleo, 0..) |study, index| {
        if (!std.mem.eql(u8, study.species orelse continue, id)) continue;
        research.studied[index] = true;
        if (sponsor) research.sponsored = @intCast(index);
    }
}

fn price(s: *Simulation, key: Text, amount: f64) !void {
    const e = &s.economy.?;
    e.prices.apply(s.catalog.?.data(), .{ .key = key, .value = amount }, e.day) catch |err| {
        if (err != error.NoChange) return err;
    };
}

fn funding(s: *Simulation, edit: bool) !void {
    const def = s.scenario.definition();
    const data = s.catalog.?.data();
    const r = &s.research.?.r;
    var arena = std.heap.ArenaAllocator.init(s.allocator);
    defer arena.deinit();
    const settings = if (s.scenario.opening()) |opening| (try opening.read(arena.allocator())).object else null;

    r.sponsored = null;
    @memset(r.unlocked, edit);
    @memset(r.studied, edit);
    for (r.species, 0..) |*sp, i| sp.genome = if (i == 0 or edit) 1 else 0;
    if (if (settings) |v| v.get("unlock") else null) |tech| {
        for (tech.array.items) |key| {
            if (std.mem.eql(u8, key.string, "all")) {
                @memset(r.unlocked, true);
                @memset(r.studied, true);
            } else try unlock(data.tech, r.unlocked, key.string);
        }
    } else for (def.unlock) |id| try unlock(data.tech, r.unlocked, id);

    if (if (settings) |v| v.get("genome") else null) |genomes| {
        if (!edit) {
            var rows = genomes.object.iterator();
            while (rows.next()) |row| try decode(s, row.key_ptr.*, try criteria.number(row.value_ptr.*), false);
        }
    } else if (def.genome) |id| try decode(s, id, 1, true);

    try price(s, "entrance", @floatFromInt(def.fee));
    if (if (settings) |v| v.get("prices") else null) |prices| {
        var rows = prices.object.iterator();
        while (rows.next()) |row| try price(s, row.key_ptr.*, try criteria.number(row.value_ptr.*));
    } else for (def.prices) |item| try price(s, item.key, @floatFromInt(item.value));
    if (edit and def.money < 10_000_000) s.economy.?.record(.{ .category = .grants, .amount = @intCast(10_000_000 - def.money) }, &s.events, 0, 0);
}

pub fn setup(s: *Simulation, layout: []const @import("scenarios/list.zig").Step) !void {
    const def = s.scenario.definition();
    try funding(s, s.scenario.status == .editing);
    try @import("exercise_layout.zig").install(s, layout);
    const stats = &s.visits.stats;
    const data = s.catalog.?.data();
    while (s.buildings.open and s.visits.count() < def.guests) {
        var group = arrival.roll(data, &s.economy.?.prices, stats.sequence + 1);
        // The guests in an authored park bought their tickets before the
        // challenge began. No initial sales count toward the profit goal.
        group.tickets = 0;
        for (group.members[0..group.size]) |*m| m.ticket = 0;
        try @import("../visitors/visitor_people.zig").admit(s, &group, stats.sequence + 1);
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
    s.economy = @import("../economy/economy.zig").Economy.init(catalog.data(), 0);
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
    security: Security = .absent,
    by_kind: [kinds]Security = @splat(.absent),
    escaped: [kinds]bool = @splat(false),

    const kinds = std.enums.values(criteria.Species).len;

    pub fn meets(p: *const Progress, st: *const scenario.State, c: criteria.Condition) bool {
        return switch (c.kind) {
            .profit => p.day > 1 and p.profit >= c.amount,
            .money => p.cash >= c.amount,
            .rating => p.reviews >= c.amount and p.stars >= c.stars,
            .contained => p.loose == 0 and p.carried == 0,
            .fences_whole => p.gaps == 0,
            .bus_riders => st.riders >= c.amount,
            .day => p.day >= c.amount,
            .secure => p.by_kind[@backingInt(c.species)] == .secure,
            .species_loose => p.escaped[@backingInt(c.species)],
            .debt => p.cash < -@as(i64, c.amount),
            .deaths => p.deaths >= c.amount,
            .loose_time => st.loose > @as(u64, @intCast(c.amount)) * HZ,
        };
    }

    pub fn summary(p: *const Progress, st: *const scenario.State, buf: []u8) []const u8 {
        const win = st.criteria(false);
        var count: usize = 0;
        var first: ?criteria.Condition = null;
        for (win.items()) |goal| {
            if (p.meets(st, goal)) count += 1 else if (first == null) {
                first = goal;
            }
        }
        const c = first orelse return "All goals met";
        const print = std.fmt.bufPrint;
        var where: [80]u8 = undefined;
        const hint: []const u8 = switch (c.kind) {
            .money => print(&where, "Cash ${d} of ${d}", .{ p.cash, c.amount }) catch "",
            .profit => print(&where, "Earn ${d} in one day", .{c.amount}) catch "",
            .day => print(&where, "Reach day {d}", .{c.amount}) catch "",
            .contained => print(&where, "{d} outside", .{p.loose + p.carried}) catch "",
            .fences_whole => print(&where, "{d} fence gaps", .{p.gaps}) catch "",
            .secure => print(&where, "Secure {s} with water", .{@tagName(c.species)}) catch "",
            .bus_riders => print(&where, "{d} of {d} by bus", .{ st.riders, c.amount }) catch "",
            .rating => print(&where, "{d:.1} stars from {d} guests", .{ c.stars, c.amount }) catch "",
            else => unreachable,
        };
        return print(buf, "{d}/{d} goals    {s}", .{ count, win.count, hint }) catch "View goals";
    }

    pub fn met(p: *const Progress, s: *const Simulation) bool {
        const win = s.scenario.criteria(false);
        for (win.items()) |c| if (!p.meets(&s.scenario, c)) return false;
        return win.count > 0;
    }
};

// A player can fix the breach and open Objective before the dispatch
// cycle runs again, particularly while paused. Read the edited fence planes
// in that interval, without advancing jobs or modifying the cache from a HUD.
fn gaps(s: *const Simulation) usize {
    const stored = &s.ops.fences;
    if (stored.graph == s.input.graph_version) return stored.gaps.items.len;
    const fence = @import("../staff/operation_fence.zig");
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
        const kind = @backingInt(criteria.Species.of(species[plan.wild.species].id));
        if (loose) report.escaped[kind] = true;
        if (report.by_kind[kind] == .secure) continue;
        report.by_kind[kind] = .loose;
        if (loose or carried) continue;
        const c = m.cellOf(d.x, d.z);
        const region = if (m.isWater(c.x, c.z) and plan.home >= 0) m.region[@intCast(plan.home)] else m.regionOf(c.x, c.z);
        if (!m.isExhibit(region)) continue;
        const info = m.regionInfo(region) orelse continue;
        report.by_kind[kind] = if (info.weak) .weak else if (info.shore.len == 0) .dry else .secure;
    }
    report.security = report.by_kind[@backingInt(criteria.Species.tyrannosaurus)];
    return report;
}

pub fn evaluate(s: *Simulation) !void {
    const st = &s.scenario;
    const def = st.definition();
    try s.ops.fences.refresh(s);
    const p = progress(s);
    st.loose = if (p.loose != 0) st.loose + HZ else 0;
    const met = p.met(s);
    st.hold = if (met) st.hold + HZ else 0;
    // The day just closed counts before a deadline is declared missed.
    if (met and st.hold >= @as(u64, def.hold) * HZ) return scenario.finish(s, .none);
    const loss = st.criteria(true);
    for (loss.items()) |c| if (p.meets(st, c)) {
        return scenario.finish(s, switch (c.kind) {
            .species_loose => .escape,
            .deaths => .deaths,
            .loose_time => .loose,
            .debt => .debt,
            else => unreachable,
        });
    };
    if (p.day > def.days) return scenario.finish(s, .time);
}

pub fn line(s: *const Simulation, buf: []u8) []const u8 {
    const st = &s.scenario;
    const def = st.definition();
    switch (st.status) {
        .editing => return std.fmt.bufPrint(buf, "Editing {s}", .{def.title}) catch def.title,
        .won => return std.fmt.bufPrint(buf, "{s} complete", .{def.title}) catch def.title,
        .lost => {
            var reason: [128]u8 = undefined;
            return std.fmt.bufPrint(buf, "{s} failed. {s}", .{ def.title, st.result(&reason) }) catch def.title;
        },
        else => {},
    }
    const p = progress(s);
    var tmp: [128]u8 = undefined;
    const brief: []const u8 = if (def.hold > 0 and p.met(s))
        std.fmt.bufPrint(&tmp, "Hold for {d} s", .{def.hold -| st.hold / HZ}) catch unreachable
    else if (st.customGoals()) p.summary(st, &tmp) else switch (st.id) {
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
