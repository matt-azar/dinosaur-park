//! Comparative visitor and finance scenarios from the 0.3.1 test parks.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const content = @import("content");
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const visits = @import("../game/visitors/visitor_records.zig");
const books = @import("../game/visitors/visitor_books.zig");
const feedback = @import("../game/visitors/visitor_feedback.zig");
const mood = @import("../game/visitors/visitor_mood.zig");
const opened = @import("../game/missions/story_comparison_test.zig").opened;
const Park = @import("../game/research/program_test.zig").Park;

test "open-operate old and detailed daily sales and guest surveys round-trip independently" {
    var p = try Park.init();
    defer p.deinit();
    try p.place("souvenir_shop");
    const s = &p.sim;
    const data = s.catalog.?.data();
    const lot = s.buildings.rows.items[0].id;
    const venue = try s.visits.venue(t.allocator, lot);
    venue.sold = 8;
    var accounts = books.State{};
    defer accounts.deinit(t.allocator);
    try accounts.items.append(t.allocator, .{ .lot = lot, .item = 1, .units = 8, .start = 7 });
    for ([_]u64{ 0, 5, 8 }) |yesterday| {
        accounts.items.items[0].yesterday = yesterday;
        var bytes = std.Io.Writer.Allocating.init(t.allocator);
        defer bytes.deinit();
        try accounts.write(&bytes.writer);
        try t.expectEqualStrings(if (yesterday == 0) "DAY1" else "DAY2", bytes.written()[0..4]);
        var reader = std.Io.Reader.fixed(bytes.written());
        var decoded = books.State{};
        defer decoded.deinit(t.allocator);
        const attempt = decoded.read(t.allocator, &reader, &.{venue.*}, &s.buildings, data, s.time.tick);
        if (yesterday == 8) {
            try t.expectError(error.InvalidVenueTotals, attempt);
            continue;
        }
        try attempt;
        try t.expectEqual(yesterday, decoded.lastSold(lot, 1));
        try t.expectEqual(1, decoded.sold(lot, 1, true));
        try t.expectEqual(8, decoded.sold(lot, 1, false));
        try t.expectEqual(0, reader.bufferedLen());
    }
    for ([_]mood.Thought{ .pricey_room, .bus_slow }) |reason| {
        var reviews = feedback.Feedback{};
        reviews.reviews[0] = .{ .rating = 0.5, .taste = .nature, .age = .adult, .tourist = false, .reach = 4, .met = false, .primary = reason, .parts = .{ .reasons = mood.flag(reason) }, .ticket = 300, .spent = 0 };
        reviews.count = 1;
        reviews.next = 1;
        reviews.report = .{ .tick = 0, .due = 1, .staff = 2, .summary = reviews.summary() };
        var bytes = std.Io.Writer.Allocating.init(t.allocator);
        defer bytes.deinit();
        try reviews.write(&bytes.writer);
        try t.expectEqualStrings(if (reason == .bus_slow) "REV2" else "REV1", bytes.written()[0..4]);
        var reader = std.Io.Reader.fixed(bytes.written());
        var decoded = feedback.Feedback{};
        defer decoded.deinit(t.allocator);
        try decoded.read(t.allocator, &reader, &.{}, s.time.tick, 1);
        try t.expectEqualDeep(reviews.report, decoded.report);
        try t.expectEqual(1, decoded.report.?.summary.said(reason));
        try t.expectEqual(0, reader.bufferedLen());
    }
}

const people = @import("../game/visitors/visitor_people.zig");
const arrival = @import("../game/visitors/visitor_arrivals.zig");
const buildings = @import("../game/buildings/building_records.zig");
const service = @import("../game/visitors/visitor_service.zig");
const ui = @import("../ui/management/guests.zig");
const HZ = @import("../integration/clock.zig").HZ;

fn operations() !Park {
    var data = try @import("../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    errdefer park.world.shutdown();
    const island = try @import("../world/island.zig").create(t.allocator, &data, 12345, 128);
    errdefer t.allocator.free(island.bytes);
    var s = try Sim.init(try @import("../saves/format.zig").Capture.parse(island.bytes), t.allocator);
    errdefer s.deinit();
    try @import("../game/simulation/command.zig").load(&s, content.file("examples/operations.json"));
    while (s.time.tick < 1100) try s.step();
    return .{ .bytes = island.bytes, .sim = s };
}

fn lotOf(s: *const Sim, name: []const u8) !u32 {
    const kind = try buildings.typeIndex(s.catalog.?.data(), name);
    for (s.buildings.rows.items) |e| if (e.kind == kind) return e.id;
    return error.LotUnavailable;
}

fn admitFamily(s: *Sim) !void {
    const id = s.visits.stats.sequence + 1;
    var group = arrival.rollSelected(s.catalog.?.data(), &s.economy.?.prices, id, 1, .{});
    group.tourist = true;
    group.purse = 50000;
    try people.admit(s, &group, id);
    s.visits.stats.sequence = id;
    try s.population.?.sync(&s.visitors);
}

fn purchase(s: *Sim, party_index: usize, venue: u32, kind: @import("../integration/catalog.zig").Service) !void {
    const party = &s.visits.parties.items[party_index];
    const decisions = @import("../game/visitors/visitor_decisions.zig");
    try decisions.prepare(s);
    const load = &s.visits.loads.items[s.buildings.index(venue).?];
    if (load.door < 0) return error.NoDoor;
    const m = &park.world.get().map;
    const pos = m.cellCenter(@mod(load.door, m.n), @divTrunc(load.door, m.n));
    for (party.people()) |member| {
        const row = member.row(&s.visitors);
        row[park.guests.SX] = pos.x;
        row[park.guests.SY] = pos.y;
        row[park.guests.SZ] = pos.z;
    }
    try s.population.?.sync(&s.visitors);
    party.goal = .{ .cell = load.door, .lot = venue, .service = kind };
    try service.arrived(s, party);
    try decisions.prepare(s);
    try service.serve(s, party, party_index);
    try t.expectEqual(.serving, party.phase);
}

test "open-operate inspectors retain each buyer's food and lodging receipts, reasons and remaining budget" {
    var p = try operations();
    defer p.deinit();
    const s = &p.sim;
    const food = try lotOf(s, "food_stand");
    const hotel = try lotOf(s, "resort");
    const index = s.visits.parties.items.len;
    try admitFamily(s);
    const party = &s.visits.parties.items[index];
    for (party.people()) |member| member.row(&s.visitors)[park.guests.HUNGER] = 0.9;
    try purchase(s, index, food, .hunger);
    service.finish(s, party);
    for (party.people()) |*member| {
        try t.expectEqual(0, member.row(&s.visitors)[park.guests.HUNGER]);
        member.rating = 1;
    }
    try purchase(s, index, hotel, .room);
    const r = s.visits.purchases.at(party.leader().index);
    try t.expect(r.food > 0 and r.resort > 0);
    const stay = r.booking orelse return error.MissingBooking;
    try t.expect(stay.reasons().nights >= 3 and stay.tourist);
    var tip: [768]u8 = undefined;
    const list = try ui.spending(s, &party.members[0], &tip);
    try t.expect(std.mem.find(u8, list, "Ticket $") != null and std.mem.find(u8, list, "Food $") != null and std.mem.find(u8, list, "Resort $") != null);
    const why = try ui.stayReasons(s, stay, &tip);
    try t.expect(std.mem.find(u8, why, "+2 for enjoying") != null and std.mem.find(u8, why, "+1 for traveling") != null);
    const follower = &party.members[1];
    try t.expect(std.mem.find(u8, try ui.spending(s, follower, &tip), "Resort") == null);
    try t.expectEqualDeep(stay, s.visits.purchases.at(follower.handle.index).booking.?);
    const balance = party.purse;
    const handle = party.leader();
    try p.restart();
    const back = &s.visits.parties.items[index];
    try t.expectEqualDeep(r, s.visits.purchases.at(handle.index));
    try t.expectEqual(balance, back.purse);
    try t.expectEqual(hotel, back.lodging);
    const paid = s.economy.?.cash;
    service.finish(s, back);
    try purchase(s, index, hotel, .room);
    try t.expectEqual(paid, s.economy.?.cash);
    try t.expectEqualDeep(r, s.visits.purchases.at(handle.index));
    try s.submit(.{ .open = false });
    try s.step();
    try t.expectEqual(hotel, s.visits.parties.items[index].lodging);
}

test "open-operate admission credit fills every tick, a whole family waits for space, and the forecast survives a save" {
    var p = try opened();
    defer p.deinit();
    const s = &p.sim;
    const count = s.visits.count();
    const seq = s.visits.stats.sequence;
    s.visits.market.queued = 1; // four people
    s.visits.stats.credit = 0;
    s.visits.forecast = .{ .rate = 15, .cap = count + 1, .tick = s.time.tick };
    for (1..4) |i| {
        try s.step();
        try t.expectEqual(@as(f64, @floatFromInt(i)), s.visits.stats.credit);
        try t.expectEqual(count, s.visits.count());
    }
    try p.restart();
    try t.expectEqual(3, s.visits.stats.credit);
    for (0..2) |_| try s.step();
    try t.expectEqual(4, s.visits.stats.credit);
    try t.expectEqual(seq, s.visits.stats.sequence);
    try t.expectEqual(count, s.visits.count());
    s.visits.forecast.?.cap = count + 4;
    try s.step();
    try t.expectEqual(count + 4, s.visits.count());
    try t.expectEqual(seq + 1, s.visits.stats.sequence);
    try t.expectEqual(4, s.visits.parties.items[s.visits.parties.items.len - 1].size);
    try t.expect(s.time.tick % HZ != 0);
    try p.restart();
    const sent = s.visits.stats.sequence;
    s.visits.forecast.?.cap = 1;
    s.visits.market.queued = 1;
    s.visits.stats.credit = 5;
    try s.step();
    try t.expect(s.visits.stats.sequence > sent);
    try t.expectEqual(count + 4, s.visits.count());
}

test "open-operate bus estimates learn seats, queues, waits and travel across a saved lap" {
    const History = @import("../game/visitors/visitor_transit.zig").History;
    const line = @import("../game/vehicles/bus_map.zig").Line{
        .id = 1,
        .stops = &.{ 2, 3 },
        .depots = &.{1},
        .buses = 1,
        .times = &.{ 0, 20 },
        .lap = 40,
        .parent = null,
        .hub = 0,
        .depth = 0,
    };
    var h = History{};
    defer h.deinit(t.allocator);
    try t.expectEqual(20, h.wait(line, 2, 4));
    for (0..4) |_| h.room(t.allocator, 1, 2, 0);
    try t.expectEqual(60, h.wait(line, 2, 4));
    try t.expectEqual(100, h.wait(line, 2, 8));
    h.learnWait(t.allocator, line, 2, 100);
    try t.expectEqual(40, h.wait(line, 2, 1));
    h.depart(t.allocator, 1, 0, line, 2, 3, 1);
    var bytes = std.Io.Writer.Allocating.init(t.allocator);
    defer bytes.deinit();
    try h.write(&bytes.writer);
    try t.expectEqualStrings("BUS1", bytes.written()[0..4]);
    var reader = std.Io.Reader.fixed(bytes.written());
    var restored = History{};
    defer restored.deinit(t.allocator);
    try restored.read(t.allocator, &reader, 1, 5);
    try t.expectEqual(0, reader.bufferedLen());
    for ([_]*History{ &h, &restored }) |state| {
        state.depart(t.allocator, 1, 0, line, 3, 2, 1 + 40 * HZ);
        try t.expectEqual(25, state.duration(line, 0, 1));
        try t.expectEqual(20, state.duration(line, 1, 0));
        try t.expectEqual(45, state.gap(line));
        try t.expectEqual(67.5, state.wait(line, 2, 4));
        try t.expectEqual(112.5, state.wait(line, 2, 8));
        var changed = line;
        changed.stops = &.{ 2, 4 };
        try t.expectEqual(20, state.duration(changed, 0, 1));
        state.forget(1, 0);
        state.depart(t.allocator, 1, 0, line, 2, 3, 1 + 80 * HZ);
        try t.expectEqual(20, state.duration(line, 1, 0));
    }
    var malformed = std.Io.Reader.fixed(bytes.written());
    var too_early = History{};
    defer too_early.deinit(t.allocator);
    try t.expectError(error.InvalidBusMeasurements, too_early.read(t.allocator, &malformed, 0, 5));
}

test "open-operate the same family walks instead once the queue costs another lap" {
    var p = try operations();
    defer p.deinit();
    const s = &p.sim;
    const m = &park.world.get().map;
    const depot = try lotOf(s, "bus_depot");
    var net = try @import("../game/vehicles/bus_map.zig").Network.init(s.allocator, m, s.catalog.?.data(), s.buildings.rows.items, s.time.tick, &.{depot});
    defer net.deinit(s.allocator);
    const line = net.line(depot) orelse return error.NoBus;
    const from = net.stop(line.stops[0]).?.walk;
    const to = net.stop(line.stops[1]).?.walk;
    const graph = &s.visits.graph;
    try graph.ensure(s.allocator, m, s.input.graph_version);
    graph.search(from, .guest);
    const walk = graph.distance(to) orelse return error.NoFootpath;
    try t.expect(walk > 60);
    const trip = net.transfer(line.stops[0], line.stops[1]).?;
    const threshold = net.cell * @as(f64, @floatFromInt(walk)) / trip.cost;
    s.visits.transit.deinit(s.allocator);
    for (0..2) |_| s.visits.transit.room(s.allocator, line.id, trip.board, 0);
    try t.expectEqual(null, net.planFor(graph, to, threshold * 1.01, s, 4, 1));
    const alone = net.planFor(graph, to, threshold * 0.99, s, 4, 1).?;
    try t.expectEqualDeep(trip, alone);
    try admitFamily(s);
    const party = s.visits.parties.items[s.visits.parties.items.len - 1];
    try t.expectEqual(4, party.size);
    try s.ops.rides.append(s.allocator, .{ .party = party.id, .line = line.id, .board = trip.board, .alight = trip.alight, .final = trip.final, .phase = .waiting, .from = s.time.tick, .version = s.input.graph_version });
    try t.expectEqual(null, net.planFor(graph, to, threshold * 0.99, s, 4, 1));
    try t.expect(net.planFor(graph, to, threshold * 0.99, s, 1, 1) != null);
    try t.expectEqual(from, graph.origin);
}
