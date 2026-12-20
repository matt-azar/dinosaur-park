//! Comparative visitor and finance scenarios from the 0.3.1 test parks.
const std = @import("std");
const t = std.testing;
const park = @import("park");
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

pub fn operations() !Park {
    const f = try @import("../game/staff/operation_test.zig").Park.init();
    return .{ .bytes = f.input, .sim = f.s };
}

pub fn lotOf(s: *const Sim, name: []const u8) !u32 {
    const kind = try buildings.typeIndex(s.catalog.?.data(), name);
    for (s.buildings.rows.items) |e| if (e.kind == kind) return e.id;
    return error.LotUnavailable;
}

pub fn admitFamily(s: *Sim) !void {
    const id = s.visits.stats.sequence + 1;
    var group = arrival.rollSelected(s.catalog.?.data(), &s.economy.?.prices, id, 1, .{});
    group.tourist = true;
    group.purse = 50000;
    try people.admit(s, &group, id);
    s.visits.stats.sequence = id;
    try s.population.?.sync(&s.visitors);
}

pub fn purchase(s: *Sim, party_index: usize, venue: u32, kind: @import("../integration/catalog.zig").Service) !void {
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

const market = @import("../game/economy/marketing.zig");
const economy = @import("../game/economy/economy.zig");
const sales = @import("../game/visitors/visitor_sales.zig");

test "open-operate all 18 campaigns charge and quote the first day only when eligible" {
    var p = try Park.init();
    defer p.deinit();
    const s = &p.sim;
    const initial = s.economy.?.cash;
    const days = economy.dayTicks(s.catalog.?.data());
    for (market.audiences) |ad| {
        for (market.durations) |n| {
            const req = market.Request{ .campaign = .{ .audience = ad.id, .days = n } };
            s.buildings.open = false;
            try t.expectError(error.ParkClosed, market.apply(s, req, 0));
            s.buildings.open = true;
            const balance = s.economy.?.cash;
            s.economy.?.cash = ad.cost - 1;
            try t.expectError(error.InsufficientFunds, market.apply(s, req, 0));
            try t.expectEqual(ad.cost - 1, s.economy.?.cash);
            s.economy.?.cash = balance;
            try t.expectEqual(ad.cost, (try market.quote(s, req)).cost);
            _ = try market.apply(s, req, 0);
            const ads = &s.visits.market;
            try t.expectEqual(n, ads.daysLeft(ad.id, s.time.tick, days));
            try t.expectEqual(ad.cost, ads.cost(s.time.tick));
            try t.expectError(error.CampaignRunning, market.apply(s, req, 0));
            try t.expectEqual(balance - ad.cost, s.economy.?.cash);
            _ = try market.apply(s, .{ .stop = ad.id }, 0);
            try t.expectEqual(0, ads.cost(s.time.tick));
        }
    }
    try t.expectEqual(initial - 25500, s.economy.?.cash);
    try t.expectEqual(25500, s.economy.?.lifetime.get(.marketing));
    s.progress.mode = .reserve;
    try t.expectError(error.MarketingUnavailable, market.apply(s, .{ .campaign = .{ .audience = .nature, .days = 3 } }, 0));
}

fn fraction(n: u32, total: u32) f64 {
    return @as(f64, @floatFromInt(n)) / @as(f64, @floatFromInt(total));
}

test "open-operate eight promotion mixes track reference demographics and tastes" {
    var p = try Park.init();
    defer p.deinit();
    const s = &p.sim;
    const data = s.catalog.?.data();
    const prices = &s.economy.?.prices;
    // 4096 parties per OPEN mix row. The two engines draw independently.
    const counts = [_][7]u32{
        .{ 2810, 6166, 1137, 2471, 2778, 2955, 1909 },
        .{ 4508, 6494, 842, 1659, 2051, 6899, 1235 },
        .{ 1803, 6617, 668, 1218, 5647, 1141, 1082 },
        .{ 2810, 6166, 1137, 6305, 1410, 1415, 983 },
        .{ 2810, 6166, 1137, 1244, 1410, 1461, 5998 },
        .{ 2178, 4215, 3033, 2601, 2197, 2445, 2183 },
        .{ 2810, 6166, 1137, 2471, 2778, 2955, 1909 },
        .{ 2915, 5685, 1588, 2974, 2482, 1885, 2847 },
    };
    for (counts, 0..) |expected, idx| {
        var ads = market.State{};
        for (market.audiences, 0..) |_, i| {
            if (i + 1 == idx or idx == 7) ads.campaigns[i] = .{ .start = 1, .end = 101 };
        }
        const mix = arrival.Mix.at(&ads, 60, 100);
        var actual: [7]u32 = @splat(0);
        var wealthy: u32 = 0;
        var tourists: u32 = 0;
        for (1..4097) |i| {
            const seq: u32 = @intCast(i);
            const group = arrival.rollSelected(data, prices, seq, arrival.select(seq, mix), mix);
            for (group.members[0..group.size]) |member| {
                actual[@backingInt(member.age)] += 1;
                actual[3 + @as(usize, @backingInt(member.taste))] += 1;
                if (member.wealthy) {
                    wealthy += 1;
                    try t.expect(member.age != .child and member.cash >= 1000);
                }
                if (member.wealthy or group.tourist) tourists += 1;
            }
        }
        const n = actual[0] + actual[1] + actual[2];
        const ref = expected[0] + expected[1] + expected[2];
        for (actual, expected) |a, b| try t.expectApproxEqAbs(fraction(b, ref), fraction(a, n), 0.025);
        if (idx == 6 or idx == 7) {
            try t.expectApproxEqAbs(0.5, fraction(wealthy, n - actual[0]), 0.025);
            try t.expect(fraction(tourists, n) > 0.6);
        } else {
            try t.expectEqual(0, wealthy);
            try t.expectApproxEqAbs(0.45, fraction(tourists, n), 0.025);
        }
    }
}

test "open-operate wealthy guests keep their own tourist quote and share the resulting stay" {
    var p = try operations();
    defer p.deinit();
    const s = &p.sim;
    const data = s.catalog.?.data();
    const hotel = try lotOf(s, "resort");
    const kind = s.buildings.get(hotel).?.kind;
    var prices = s.economy.?.prices;
    for ([_]u32{ 250, 125, 375 }, [_]u8{ 4, 5, 2 }) |price, nights| {
        if (prices.price(data, kind) != price) try prices.apply(data, .{ .key = "resort", .value = @floatFromInt(price) }, 1);
        var seed: u64 = 1;
        while (seed < 128) : (seed += 1) {
            const bought = sales.quote(data, &prices, kind, .room, &.{.{ .happiness = 1, .wealthy = true }}, false, 50000, seed);
            if (bought.nights == 0) continue;
            try t.expectEqual(nights, bought.nights);
            try t.expectEqual(price * nights, bought.amount);
            try t.expect(bought.booking.?.tourist);
            break;
        } else return error.NoRoomsBought;
    }
    const index = s.visits.parties.items.len;
    try admitFamily(s);
    const party = &s.visits.parties.items[index];
    party.tourist = false;
    party.members[0].rating = 1;
    const leader = party.leader().index;
    s.visits.feedback.note(leader).wealthy = true;
    try t.expect(s.visits.feedback.note(leader).tourist(party));
    try t.expect(!s.visits.feedback.note(party.members[1].handle.index).tourist(party));
    try purchase(s, index, hotel, .room);
    const booking = s.visits.purchases.at(leader).booking.?;
    try t.expect(booking.tourist and booking.reasons().nights >= 4);
    try p.restart();
    for (s.visits.parties.items[index].people()) |member| try t.expectEqualDeep(booking, s.visits.purchases.at(member.handle.index).booking.?);
}

test "open-operate odd tickets round per person and 101 reviews use two separate windows" {
    var p = try operations();
    defer p.deinit();
    const s = &p.sim;
    const data = s.catalog.?.data();
    const prices = &s.economy.?.prices;
    try prices.apply(data, .{ .key = "entrance", .value = 301 }, 1);
    for ([_]f64{ 1, 0.5, 0 }, [_]u32{ 301, 151, 0 }) |share, price| {
        if (prices.child != share) try prices.apply(data, .{ .key = "child", .value = share }, 1);
        if (prices.senior != share) try prices.apply(data, .{ .key = "senior", .value = share }, 1);
        const family = arrival.rollSelected(data, prices, 1, 1, .{});
        const grandparents = arrival.rollSelected(data, prices, 1, 8, .{});
        try t.expectEqual(602 + price * 2, family.tickets);
        try t.expectEqual(price * 3, grandparents.tickets);
        try t.expectEqual(301, family.members[0].ticket);
        try t.expectEqual(price, family.members[2].ticket);
    }
    const at = s.visits.parties.items.len;
    const before = s.economy.?.cash;
    try admitFamily(s);
    try t.expectEqual(before + 602, s.economy.?.cash);
    try prices.apply(data, .{ .key = "entrance", .value = 471 }, 1);
    try admitFamily(s);
    try t.expectEqual(before + 602 + 942, s.economy.?.cash);
    const party = &s.visits.parties.items[at];
    try t.expectEqual(301, party.members[0].ticket);
    try t.expectEqual(471, s.visits.parties.items[at + 1].members[0].ticket);
    const m = &party.members[0];
    m.taste = .nature;
    m.mood.feedback = @backingInt(mood.Thought.no_food);
    const feed = &s.visits.feedback;
    try t.expectEqual(null, feed.rating());
    for (1..102) |i| {
        m.rating = if (i <= 50) 1 else 0;
        const stars = feed.leave(&s.visits.glances, data, party, m, .{}) * 5;
        const summary = feed.summary();
        try t.expectEqual(@min(i, 100), summary.count);
        try t.expectEqual(summary.count, summary.said(.no_food));
        try t.expectEqual(summary.count, summary.tastes[@backingInt(arrival.Taste.nature)].count);
        const low = @min(50, i -| 50);
        const high = @min(i, 50) - low;
        try t.expectApproxEqAbs(fraction(@intCast(high), @intCast(high + low)) * 5, stars, 0.00001);
        try t.expectEqual(high, summary.stars[4]);
        try t.expectEqual(low, summary.stars[0]);
    }
    try t.expectEqual(49, feed.summary().tastes[@backingInt(arrival.Taste.nature)].total);
}

const hud = @import("../ui/hud/hud.zig");
const attendance = @import("../ui/management/report_attendance.zig");
const Inspector = @import("../presentation/visits.zig").Inspector;

test "open-operate guest filtering, individual origins and following survive party changes" {
    var p = try operations();
    defer p.deinit();
    const s = &p.sim;
    const at = s.visits.parties.items.len;
    try admitFamily(s);
    try admitFamily(s);
    const party = &s.visits.parties.items[at];
    const leader = party.leader();
    const next = party.members[1].handle;
    const child = &party.members[2];
    const child_id = child.handle;
    const labels = @import("../ui/management/guests_labels.zig");
    const before = labels.name(s, party, child);
    party.tourist = false;
    s.visits.feedback.note(next.index).wealthy = true;
    s.visits.feedback.note(child_id.index).record(.ill);
    const row = child.row(&s.visitors);
    row[park.guests.HUNGER] = 1;
    row[park.guests.THIRST] = 1;
    row[park.guests.BLADDER] = 1;
    row[park.guests.ENERGY] = 0;
    try t.expect(people.opinion(s, party, child).rating < 0.4);
    var mesh = @import("../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    var panel = hud.Ui{};
    var orbit = @import("../presentation/rendering/camera.zig").Orbit.home(s, 256);
    var inspector = Inspector.init(&orbit);
    const canvas = hud.Canvas{ .ui = &panel, .mesh = &mesh, .width = 1100, .height = 720 };
    ui.click(&panel, s, &inspector, .list);
    ui.click(&panel, s, &inspector, .{ .filter = .unhappy });
    try ui.draw(canvas, s, inspector.report(s));
    const action = for (panel.hits[0..panel.used]) |area| {
        if (area.action != .guests or area.action.guests != .select or !area.action.guests.select.person.eql(child_id)) continue;
        const r = area.rect;
        const selected = panel.hit(r.x + r.w * 0.5, r.y + r.h * 0.5).?;
        break selected.action.guests;
    } else return error.NoUnhappyGuest;
    ui.click(&panel, s, &inspector, action);
    try t.expectEqual(.guest, panel.guests.page);
    const report = inspector.report(s);
    try t.expectEqualStrings("child", report.guest.?.age);
    try t.expect(!report.guest.?.tourist and report.guest.?.hunger == 1);
    panel.used = 0;
    mesh.clear();
    try ui.draw(canvas, s, report);
    try t.expect(mesh.vertices.items.len > 100);
    for (party.people(), 0..) |m, i| {
        ui.click(&panel, s, &inspector, .{ .select = .{ .party = party.id, .person = m.handle } });
        const current = inspector.report(s).guest.?;
        try t.expectEqual(i, current.member);
        try t.expectEqual(i == 1, current.tourist);
        try t.expectEqualStrings(before.last, labels.name(s, party, &m).last);
    }
    inspector.cycle(s.visits.parties.items, false);
    try t.expectEqual(s.visits.parties.items[at + 1].id, inspector.party_id);
    ui.click(&panel, s, &inspector, action);
    inspector.following = true;
    try s.submit(.{ .remove = leader });
    try t.expectEqual(1, inspector.report(s).guest.?.member);
    try t.expect(inspector.following and inspector.handle.?.eql(child_id));
    try t.expectEqual(next, party.leader());
    try t.expectEqualDeep(before, labels.name(s, party, &party.members[1]));
    try t.expect(s.visits.feedback.note(child_id.index).saw(.ill));
    try s.submit(.{ .remove = child_id });
    try admitFamily(s);
    try t.expectEqual(next, inspector.report(s).guest.?.handle);
    try t.expect(!inspector.following);
    ui.click(&panel, s, &inspector, action);
    try t.expectEqual(next, inspector.handle.?);
}

test "open-operate the tooltip and Park and Tickets read the same storm, tariff, top animals and gates" {
    var p = try opened();
    defer p.deinit();
    const s = &p.sim;
    const data = s.catalog.?.data();
    s.forecast = weather.at(12345, 2040 * HZ, 0, 480 * HZ);
    const base = attendance.Forecast.read(s);
    try t.expectEqual(0.55, base.demand.storm_factor);
    try t.expectEqual(1, base.rows.entrances);
    try t.expect(base.rows.total > 0 and base.day > 0 and base.staying == 0);
    try t.expectEqual(null, s.visits.rating());
    for (base.rows.items(), 0..) |row, i| {
        if (i > 0) try t.expect(base.rows.items()[i - 1].points >= row.points);
    }
    s.forecast.?.severe = true;
    const storm = attendance.Forecast.read(s);
    try t.expectEqual(0.3, storm.demand.storm_factor);
    try t.expectApproxEqAbs(base.arrivals * 0.30 / 0.55, storm.arrivals, 0.0001);
    try s.economy.?.prices.apply(data, .{ .key = "entrance", .value = 980 }, s.economy.?.day);
    const costly = attendance.Forecast.read(s);
    try t.expect(costly.arrivals < storm.arrivals);
    try t.expectEqualDeep(people.report(s), costly.demand);
    var mesh = @import("../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    var panel = hud.Ui{};
    for ([_]f32{ 720, 1280 }, [_]f32{ 450, 720 }) |w, h| {
        const c = hud.Canvas{ .ui = &panel, .mesh = &mesh, .width = w, .height = h };
        mesh.clear();
        try attendance.tip(c, s);
        try t.expect(mesh.vertices.items.len > 500);
        const tip = mesh.vertices.items.len;
        try @import("../ui/management/report.zig").draw(c, s);
        try t.expect(mesh.vertices.items.len > tip);
    }
    s.buildings.open = false;
    const closed = attendance.Forecast.read(s);
    try t.expectEqual(0, closed.rows.entrances);
    try t.expectEqual(0, closed.arrivals);
}

test "open-operate poor care, distant services, high prices and a weak taste have distinct remedies" {
    const ideal = mood.Parts{ .dinosaurs = 0.45, .amenities = 0.2, .value = 0.1 };
    var rep = feedback.Report{ .tick = 0, .due = 1, .staff = 2, .summary = .{ .count = 22, .parts = ideal } };
    var buf: [128]u8 = undefined;
    const stats = &rep.summary;
    try t.expectEqual(0, rep.advice().len);
    stats.parts.dinosaurs = 0.20;
    stats.thoughts[@backingInt(mood.Thought.unhappy_dino)] = 1;
    const care = rep.advice();
    try t.expectEqual(2, care.len);
    try t.expectEqual(.unhappy, care.rows[1].problem);
    try t.expectApproxEqAbs(0.5, care.rows[1].stars, 0.00001);
    try t.expect(std.mem.startsWith(u8, stats.remedy(.unhappy, &buf), "5% saw unhappy"));
    stats.count = 23;
    try t.expectEqual(1, rep.advice().len);
    stats.* = .{ .count = 22, .parts = ideal };
    stats.parts.amenities = 0.1;
    stats.thoughts[@backingInt(mood.Thought.far_seat)] = 1;
    const distance = rep.advice();
    try t.expectEqual(1, distance.len);
    try t.expectEqual(.distance, distance.rows[0].problem);
    try t.expectEqual(0.5, distance.rows[0].stars);
    stats.thoughts[@backingInt(mood.Thought.no_food)] = 1;
    const both = rep.advice();
    try t.expectEqual(2, both.len);
    try t.expectEqual(.amenities, both.rows[1].problem);
    try t.expectEqual(0.25, both.rows[0].stars);
    try t.expectEqual(0.25, both.rows[1].stars);
    try t.expect(std.mem.find(u8, stats.remedy(.distance, &buf), "seat") != null);
    try t.expect(std.mem.find(u8, stats.remedy(.amenities, &buf), "food stands") != null);
    stats.* = .{ .count = 22, .parts = ideal };
    stats.parts.value = 0;
    stats.thoughts[@backingInt(mood.Thought.pricey_drink)] = 3;
    try t.expectEqual(.value, rep.advice().rows[0].problem);
    try t.expect(std.mem.find(u8, stats.remedy(.value, &buf), "drink prices") != null);
    stats.thoughts[@backingInt(mood.Thought.expensive)] = 3;
    try t.expect(std.mem.find(u8, stats.remedy(.value, &buf), "Lower admission") != null);
    stats.* = .{ .count = 22, .parts = ideal };
    stats.tastes[@backingInt(arrival.Taste.family)] = .{ .count = 3, .total = 1.2 };
    stats.tastes[@backingInt(arrival.Taste.nature)] = .{ .count = 19, .total = 17.1 };
    const weak = rep.advice();
    try t.expectEqual(1, weak.len);
    try t.expectEqual(.family, weak.rows[0].problem);
    try t.expectApproxEqAbs(2.5 * 3.0 / 22.0, weak.rows[0].stars, 0.000001);
    // Extra safety weighting cannot dilute a taste group that was actually interviewed.
    stats.count = 40;
    try t.expectEqual(1, rep.advice().len);
    stats.tastes[@backingInt(arrival.Taste.family)].total = 2.7;
    try t.expectEqual(0, rep.advice().len);
}

test "open-operate restaurant rebates close once, split across kitchens and stop at daily upkeep" {
    var p = try Park.init();
    defer p.deinit();
    const s = &p.sim;
    const gun = &s.story.gun;
    for (0..3) |n| {
        if (n > 0) try p.place("restaurant");
        gun.shot_today = 5;
        const expected: u64 = if (n == 0) 0 else 500;
        try t.expectEqual(expected, books.kitchen(s, 0).rebate);
        for (s.buildings.rows.items) |lot| try t.expectEqual(@divExact(expected, n), books.kitchen(s, lot.id).share);
        s.economy.?.day += 1;
        try books.close(s);
        try t.expectEqual(expected, gun.rebate);
        try t.expectEqual(0, gun.shot_today);
        try t.expectEqual(0, books.kitchen(s, 0).rebate);
    }
    gun.shot_today = 1000;
    try t.expectEqual(2400, books.kitchen(s, 0).rebate);
}

test "open-operate soft guest cap and increasing billboard draw use the reference curve" {
    var p = try Park.init();
    defer p.deinit();
    const s = &p.sim;
    const data = s.catalog.?.data();
    for ([_]f64{ 199, 200, 201, 600, 1200 }, [_]f64{ 199, 200, 200.998005317384, 438.877861256859, 602.359478108525 }) |plain, eased| {
        const d = arrival.scale(data, &s.economy.?.prices, 1, null, 1, .{ .attraction = (plain - 1.5) / 1.4 });
        try t.expectApproxEqAbs(eased, d.ease * d.plain, 0.0001);
    }
    var prior: f64 = 1;
    for (0..6) |i| {
        try p.place("billboard");
        const add = market.billboardDraw(i + 1) - market.billboardDraw(i);
        try t.expect(add > 0 and add < prior);
        prior = add;
        s.time.tick += HZ - s.time.tick % HZ;
        try market.advance(s);
        try t.expectEqual(50 + @as(f64, @floatFromInt(@min(i + 1, 5))), s.visits.market.target);
    }
    try t.expectApproxEqAbs(0.11571912079833, market.billboardDraw(10), 0.000001);
    try t.expect(s.visits.market.reputation > 50 and s.visits.market.reputation < 55);
    const last = s.visits.market.reputation;
    s.buildings.rows.clearRetainingCapacity();
    s.time.tick += HZ;
    try market.advance(s);
    try t.expectEqual(50, s.visits.market.target);
    try t.expect(s.visits.market.reputation > 50 and s.visits.market.reputation < last);
}

test "open-operate an unready launch disappoints arriving families, a completed launch rewards them" {
    for ([_]bool{ false, true }) |ready| {
        var p = try opened();
        defer p.deinit();
        const s = &p.sim;
        const m = &s.visits.market;
        const data = s.catalog.?.data();
        const cash = s.economy.?.cash;
        try t.expectError(error.AlreadyOnShow, market.apply(s, .{ .launch = .{ .kind = .species, .key = "edmontosaurus" } }, 0));
        try t.expectError(error.AlreadyBuilt, market.apply(s, .{ .launch = .{ .kind = .building, .key = "viewing_platform" } }, 0));
        _ = try market.apply(s, .{ .launch = .{ .kind = .building, .key = "viewing_tower" } }, 0);
        try t.expectEqual(cash - 6000, s.economy.?.cash);
        try t.expectEqual(s.economy.?.day + 3, m.launch.?.day);
        const day = economy.dayTicks(data);
        const tick = (m.launch.?.day - 1) * day;
        const lot = try s.buildings.add(s.allocator, data, try buildings.typeIndex(data, "viewing_tower"), .{ .x = 31, .z = 28 }, tick);
        s.buildings.rows.items[s.buildings.index(lot).?].ready = tick + @as(u64, @intFromBool(!ready));
        s.economy.?.day = m.launch.?.day;
        s.time.tick = tick;
        try market.advance(s);
        try t.expectEqual(if (ready) market.LaunchResult.on else market.LaunchResult.flop, m.launch.?.result);
        try t.expectEqual(if (ready) @as(f64, 1.5) else 1.25, m.launchFactor());
        var headline = false;
        for (m.press) |row| if (row) |news| {
            if (news.event == .launch or news.event == .flop) {
                try t.expectEqual(if (ready) market.Headline.launch else market.Headline.flop, news.event);
                headline = true;
            }
        };
        try t.expect(headline);
        try admitFamily(s);
        const party = &s.visits.parties.items[s.visits.parties.items.len - 1];
        for (party.people()) |member| try t.expectEqual(!ready, s.visits.feedback.note(member.handle.index).flop);
        s.economy.?.day += 1;
        s.time.tick += day;
        try market.advance(s);
        try t.expectEqual(null, m.launch);
    }
}

test "open-operate promotion fades and the last thirty headlines survive a restart" {
    var p = try opened();
    defer p.deinit();
    const s = &p.sim;
    const m = &s.visits.market;
    const day = economy.dayTicks(s.catalog.?.data());
    const ad = market.Request{ .campaign = .{ .audience = .seniors, .days = 7 } };
    _ = try market.apply(s, ad, 0);
    const tick = s.time.tick;
    // The stop occurs midway through the booked run.
    const stop = tick + day * 3 + day / 2;
    s.time.tick = stop;
    _ = try market.apply(s, .{ .stop = .seniors }, 0);
    const run = m.campaigns[@backingInt(market.Audience.seniors)].?;
    try t.expectEqual(0, m.cost(stop));
    try t.expectEqual(1, run.strength(stop, day));
    try t.expectApproxEqAbs(2.0 / 3.0, run.strength(stop + day, day), 0.000001);
    try t.expectEqual(0, run.strength(stop + 3 * day, day));
    // Exercise the same serialized state with a campaign that started
    // and stopped this morning, without advancing other park systems.
    s.time.tick = tick;
    m.campaigns[@backingInt(market.Audience.seniors)] = .{ .start = 1, .end = tick - 1 };
    const species: u16 = s.population.?.herd.plans[0].wild.species;
    const item = market.Item{ .kind = .species, .index = species };
    m.shown = @splat(0);
    m.opened = @splat(0);
    m.press = @splat(null);
    try market.advance(s);
    var first: usize = 0;
    for (m.press) |row| if (row) |news| {
        if (news.event == .species or news.event == .attraction) first += 1;
    };
    try t.expect(first > 1);
    const before = m.press;
    try market.advance(s);
    try t.expectEqualDeep(before, m.press);
    m.reputation = 50;
    market.headline(s, .loose_carnivore, item);
    try t.expectEqual(44, m.reputation);
    market.headline(s, .death, null);
    try t.expectEqual(29, m.reputation);
    for (0..31) |i| market.headline(s, if (i == 1) .mauled else if (i == 30) .death else .loose, if (i == 1 or i == 30) null else item);
    try t.expectEqual(.mauled, m.press[0].?.event);
    try t.expectEqual(.death, m.press[29].?.event);
    const saved = m.*;
    try p.restart();
    try t.expectEqualDeep(saved.press, m.press);
    try t.expectEqualDeep(saved.campaigns, m.campaigns);
    try t.expectEqual(saved.strength(.seniors, tick, day), m.strength(.seniors, tick, day));
}

test "open-operate mascot follows popularity, changes plush names and respects the daily cap" {
    var p = try opened();
    defer p.deinit();
    const s = &p.sim;
    const data = s.catalog.?.data();
    const m = &s.visits.market;
    const store = try buildings.typeIndex(data, "souvenir_shop");
    const plush = for (data.buildings[store].items, 0..) |it, i| {
        if (std.mem.eql(u8, it.id, "plush")) break i;
    } else return error.MissingPlush;
    const prices = &s.economy.?.prices;
    const dollars = prices.item(data, store, plush);
    const balance = s.economy.?.cash;
    const first = s.population.?.herd.plans[0].wild.species;
    const second = s.population.?.herd.plans[1].wild.species;
    try t.expect(first != second);
    m.watching = @splat(0);
    m.watching[first] = 10;
    m.watching[second] = 2;
    _ = try market.apply(s, .{ .mascot = data.species[first].id }, 0);
    try t.expectEqual(1, m.mascotPull());
    const original = m.reputation;
    for (0..60) |_| m.soldSouvenir();
    try t.expectApproxEqAbs(original + 2, m.reputation, 0.00001);
    try t.expectEqual(2, m.mascot_rep);
    m.watching[second] = 50;
    try t.expectEqual(0.2, m.mascotPull());
    _ = try market.apply(s, .{ .mascot = data.species[second].id }, 0);
    try t.expectEqual(balance - 15000, s.economy.?.cash);
    try t.expectEqual(1, m.mascotPull());
    const item = data.buildings[store].items[plush];
    var buf: [100]u8 = undefined;
    const label = try @import("../ui/management/finance.zig").itemName(&buf, data, m.mascot, item);
    try t.expect(std.mem.find(u8, label, data.species[second].name) != null);
    try t.expectEqual(dollars, prices.item(data, store, plush));
}

test "open-operate a price follows the shop type across outlets, fair reset and a new outlet" {
    var p = try Park.init();
    defer p.deinit();
    const s = &p.sim;
    const data = s.catalog.?.data();
    const prices = &s.economy.?.prices;
    try p.place("souvenir_shop");
    try p.place("souvenir_shop");
    const kind = try buildings.typeIndex(data, "souvenir_shop");
    const fair = prices.item(data, kind, 0);
    var buf: [100]u8 = undefined;
    const key = try std.fmt.bufPrint(&buf, "souvenir_shop/{s}", .{data.buildings[kind].items[0].id});
    try prices.apply(data, .{ .key = key, .value = @floatFromInt(fair * 4) }, 2);
    try t.expectError(error.InvalidPrice, prices.apply(data, .{ .key = key, .value = @floatFromInt(fair * 4 + 1) }, 3));
    try p.place("souvenir_shop");
    for (s.buildings.rows.items) |lot| try t.expectEqual(4 * fair, prices.item(data, lot.kind, 0));
    try t.expectEqual(2, prices.changed(data, kind).?);
    try prices.apply(data, .{ .key = key, .value = @floatFromInt(fair) }, 5);
    try t.expectEqual(5, prices.changed(data, kind).?);
    for (s.buildings.rows.items) |lot| try t.expectEqual(fair, prices.item(data, lot.kind, 0));
    try p.place("drinks_stand");
    try prices.apply(data, .{ .key = "drinks_stand", .value = 15 }, 5);
    try p.place("drinks_stand");
    for (s.buildings.rows.items[3..]) |lot| try t.expectEqual(15, prices.price(data, lot.kind));
}

test {
    _ = @import("guest_journey_test.zig");
    _ = @import("guest_conversation_test.zig");
}

test "open-operate a family resumes a partial sighting after reload without crediting a passing crowd" {
    var p = try operations();
    defer p.deinit();
    const s = &p.sim;
    const index = s.visits.parties.items.len;
    for (0..6) |_| try admitFamily(s);
    const first = &s.visits.parties.items[index];
    const id = first.id;
    try t.expect(first.size > 1);
    const pending = &s.visits.glances;
    for (s.visits.parties.items[index..]) |*party| {
        try t.expect(!try pending.observe(s.allocator, party, 1, 1));
        try t.expect(!try pending.observe(s.allocator, party, 2, 2));
        try t.expect(!party.hasSeen(1) and !party.hasSeen(2));
    }
    try t.expect(!try pending.observe(s.allocator, first, 1, 4));
    try p.restart();
    const resumed = s.visits.party(id).?;
    try t.expectEqual(0, resumed.observed());
    try t.expect(try pending.observe(s.allocator, resumed, 1, 1));
    try t.expect(!try pending.observe(s.allocator, resumed, 1, 6));
    try t.expectEqual(1, resumed.observed());
    try t.expect(resumed.hasSeen(1) and !resumed.hasSeen(2));
    for (s.visits.parties.items[index + 1 ..]) |*other| try t.expectEqual(0, other.observed());
    try t.expect(pending.by_party.contains(id));
    try people.depart(s, resumed, false);
    try t.expect(!pending.by_party.contains(id));
    _ = s.visits.parties.orderedRemove(index);
    const next = &s.visits.parties.items[index];
    try t.expect(!try pending.observe(s.allocator, next, 2, 3));
    const next_id = next.id;
    const remaining = next.size;
    for (0..remaining) |i| {
        const member = s.visits.party(next_id).?.leader();
        try t.expect(try s.population.?.remove(&s.visitors, member));
        people.detached(s, member);
        try t.expectEqual(i + 1 < remaining, pending.by_party.contains(next_id));
    }
    try p.restart();
    try t.expect(s.visits.party(next_id) == null);
    try t.expect(try pending.observe(s.allocator, &s.visits.parties.items[index], 1, 5));
}

const passing = @import("../game/visitors/visitor_passing.zig");

test "open-operate a passed shop keeps separate 20 and 90 second windows, survives a glance and vanishes on demolition" {
    var p = try operations();
    defer p.deinit();
    const s = &p.sim;
    const food = try lotOf(s, "food_stand");
    const index = s.visits.parties.items.len;
    try admitFamily(s);
    const id = s.visits.parties.items[index].id;
    const visit = &s.visits.passing;
    const now = s.time.tick;
    const guest = s.visits.party(id).?;
    const offered = try visit.at(s.allocator, id, food);
    try t.expect(offered.look(now));
    try t.expect(offered.roll(now));
    offered.skip(guest, 0);
    offered.skip(guest, 0);
    try t.expectEqual(1, guest.passed[0]);
    try t.expect(!try s.visits.glances.observe(s.allocator, guest, 1, 4));
    try p.restart();
    const current = s.visits.party(id).?;
    const restored = try visit.at(s.allocator, id, food);
    try t.expect(!restored.look(now + 20 * HZ - 1));
    try t.expect(!restored.roll(now + 90 * HZ - 1));
    try t.expectEqual(1, current.passed[0]);
    try t.expect(!try s.visits.glances.observe(s.allocator, current, 1, 1));
    try t.expect(try s.visits.glances.observe(s.allocator, current, 1, 1));
    var copy = restored.*;
    try t.expect(copy.look(now + 20 * HZ));
    try t.expect(copy.roll(now + 90 * HZ));
    visit.trim(current, now + 90 * HZ, .{ 0.32, 0, 0 });
    try t.expectEqual(1, visit.by_party.get(id).?.items.len);
    visit.trim(current, now + 90 * HZ, .{ 0.30, 0, 0 });
    try t.expectEqual(0, current.passed[0]);
    try t.expectEqual(0, visit.by_party.get(id).?.items.len);
    const again = try visit.at(s.allocator, id, food);
    try t.expect(again.look(now));
    again.skip(current, 0);
    try s.submit(.{ .demolish = food });
    try t.expectEqual(0, current.passed[0]);
    try t.expectEqual(0, visit.by_party.get(id).?.items.len);
    try p.restart();
    try t.expect(!visit.by_party.contains(id));
    try t.expect(s.visits.party(id).?.hasSeen(1));
}

test "open-operate reject impossible passing history while leaving following observation bytes intact" {
    var p = try operations();
    defer p.deinit();
    const s = &p.sim;
    const food = try lotOf(s, "food_stand");
    const index = s.visits.parties.items.len;
    try admitFamily(s);
    const parties = s.visits.parties.items[index..];
    const guest = &parties[0];
    var history = passing.History{};
    defer history.deinit(t.allocator);
    const mark = try history.at(t.allocator, guest.id, food);
    try t.expect(mark.look(s.time.tick));
    try t.expect(mark.roll(s.time.tick));
    var storage: [128]u8 = undefined;
    var w = std.Io.Writer.fixed(&storage);
    try history.write(&w, parties);
    try w.writeAll("OBS1");
    const saved = w.buffered();
    try t.expectEqual(38, saved.len);
    for ([_]struct { usize, u8 }{ .{ 4, 0 }, .{ 6, 0 }, .{ 10, 0 }, .{ 12, 0 }, .{ 23, 1 }, .{ 31, 1 }, .{ 32, 5 }, .{ 33, 1 } }) |change| {
        const i, const value = change;
        const old = saved[i];
        saved[i] = value;
        var decoded = passing.History{};
        defer decoded.deinit(t.allocator);
        var r = std.Io.Reader.fixed(saved);
        try t.expectError(error.InvalidPassingHistory, decoded.read(t.allocator, &r, parties, &s.buildings, s.time.tick));
        saved[i] = old;
    }
    var decoded = passing.History{};
    defer decoded.deinit(t.allocator);
    var r = std.Io.Reader.fixed(saved);
    try decoded.read(t.allocator, &r, parties, &s.buildings, s.time.tick);
    try t.expectEqualStrings("OBS1", try r.peek(4));
    var older = passing.History{};
    defer older.deinit(t.allocator);
    try older.read(t.allocator, &r, parties, &s.buildings, s.time.tick);
    try t.expectEqual(4, r.bufferedLen());
}

test "open-operate a favorite follows the longest watch per member and survives a leader change" {
    var p = try operations();
    defer p.deinit();
    const s = &p.sim;
    const index = s.visits.parties.items.len;
    try admitFamily(s);
    const group = &s.visits.parties.items[index];
    const id = group.id;
    const glances = &s.visits.glances;
    const a = s.allocator;
    const child = group.members[2].handle;
    try t.expectEqual(0, try glances.credit(a, group, 1, 5, 7));
    try t.expectEqual(null, glances.favorite(group, 0));
    try t.expectEqual(3, try glances.credit(a, group, 1, 1, 3));
    try t.expect(glances.seen(group, 0, 1) and !glances.seen(group, 2, 1));
    try t.expectEqual(0, glances.count(group, 2));
    try t.expectEqual(5, try glances.credit(a, group, 2, 6, 5));
    // The adult has a six-second tie. The child saw only species 2.
    try t.expectEqual(1, glances.favorite(group, 0).?);
    try t.expectEqual(2, glances.favorite(group, 2).?);
    try t.expectEqual(0, try glances.credit(a, group, 2, 1, 1));
    try t.expectEqual(2, glances.favorite(group, 0).?);
    try p.restart();
    const before = s.visits.party(id).?;
    try t.expectEqual(2, glances.favorite(before, 0).?);
    try t.expectEqual(2, glances.count(before, 0));
    try s.submit(.{ .remove = before.leader() });
    const after = s.visits.party(id).?;
    try t.expectEqual(1, glances.favorite(after, 0).?);
    try t.expectEqual(2, glances.favorite(after, after.idAt(child).?).?);
    try t.expectEqual(1, glances.count(after, after.idAt(child).?));
    try t.expectEqual(2, try glances.credit(a, after, 1, 1, 2));
    try t.expectEqual(2, glances.count(after, after.idAt(child).?));
    try p.restart();
    try t.expectEqual(2, glances.count(s.visits.party(id).?, 1));
}

test "open-operate close the same books with wages rent a refund and a reward across a save" {
    const finance = @import("../game/economy/finance.zig");
    var p = try Park.init();
    defer p.deinit();
    const s = &p.sim;
    const book = &s.economy.?;
    @memset(s.research.?.r.unlocked, true);
    try s.submit(.{ .edit = &.{
        .{ .tool = .level, .x = 30, .z = 30, .width = 50, .depth = 25, .amount = 2 },
        .{ .tool = .clear, .x = 30, .z = 30, .width = 50, .depth = 25 },
        .{ .tool = .path, .x = 30, .z = 40, .width = 50 },
    } });
    for ([_]u16{ 34, 42, 50, 58, 66 }) |x| try s.submit(.{ .build = .{ .type = "security_post", .x = x, .z = 38 } });
    try s.submit(.{ .build = .{ .type = "staff_lodge", .x = 34, .z = 45 } });
    const fence = @import("../world/edit.zig").Action{ .tool = .fence, .x = 40, .z = 47 };
    try s.submit(.{ .edit = &.{fence} });
    const day = economy.dayTicks(s.catalog.?.data());
    while (s.time.tick < day) try s.step();
    const before = book.cash;
    const bill = economy.projected(s);
    try t.expectEqual(15, bill.employees);
    try t.expectEqual(12, bill.lodged);
    try t.expectEqual(3, bill.commuters);
    // Feed the same receipts as open_operate_year.gd without depending on
    // the unrelated choices of random guests. Leave payroll to the game.
    const receipts = [_]finance.Line{
        .{ .category = .tickets, .amount = 753 },
        .{ .category = .food, .amount = 187 },
        .{ .category = .souvenirs, .amount = 62 },
        .{ .category = .rewards, .amount = 5000 },
        .{ .category = .refunds, .amount = 100 },
        .{ .category = .marketing, .amount = 100 },
    };
    for (receipts) |line| {
        try book.check(line);
        book.record(line, &s.events, s.time.tick, 0);
    }
    s.visits.stats.tickets += 753;
    s.visits.stats.spent += 187 + 62;
    var rng = park.rng.at(42, 1, 0, 0);
    for (0..2) |_| {
        try @import("../world/edit.zig").strike(s, &rng, 50);
        try s.submit(.{ .edit = &.{fence} });
    }
    try t.expectEqual(60, book.today.get(.staff_work));
    while (s.time.tick < 2 * day - 1) try s.step();
    const edge = try s.checkpoint(t.allocator);
    defer t.allocator.free(edge);
    try s.step();
    const result = book.history.rows()[1];
    try t.expectEqual(2, result.day);
    const totals = result.totals;
    try t.expectEqual(1242, totals.income());
    try t.expectEqual(3330, totals.expenses());
    try t.expectEqual(240, totals.get(.staff_rent));
    try t.expectEqual(450, totals.get(.staff_transport));
    try t.expectEqual(920, totals.get(.upkeep));
    try t.expectEqual(1800, totals.get(.salaries));
    try t.expectEqual(-2088, totals.profit());
    try t.expectEqual(3012, book.cash - before);
    try t.expectEqual(book.cash, result.cash);
    try t.expect(book.today.empty());
    s.deinit();
    p.loaded = false;
    p.sim = try Sim.init(try @import("../saves/format.zig").Capture.parse(edge), t.allocator);
    p.loaded = true;
    try s.step();
    try t.expectEqualDeep(result, book.history.rows()[1]);
}

const weather = @import("../world/weather.zig");
const notice = @import("../ui/management/advice.zig");
test "open-operate weather follows wet and dry notices, vegetation and yearly odds" {
    const services = @import("../game/visitors/services.zig");
    var p = try Park.init();
    defer p.deinit();
    const s = &p.sim;
    const day = economy.dayTicks(s.catalog.?.data());
    const initial = services.growingClock(s);
    const dates = [_]struct { elapsed: u32, rate: f64, dry: f32, grown: f64 }{
        .{ .elapsed = 0, .rate = 1, .dry = 0, .grown = 0 },            .{ .elapsed = 6, .rate = 1.6, .dry = 0, .grown = 8.29183118 },
        .{ .elapsed = 12, .rate = 1, .dry = 0, .grown = 16.58366236 }, .{ .elapsed = 18, .rate = 0.4, .dry = 1, .grown = 20.29183118 },
        .{ .elapsed = 24, .rate = 1, .dry = 0, .grown = 24 },
    };
    for (dates) |sample| {
        s.time.tick = sample.elapsed * day;
        const state = weather.at(12345, s.time.tick, 0, day);
        try t.expectEqual(sample.elapsed % 24 < 12, state.wet);
        try t.expectEqual(sample.elapsed % 12 + 1, state.day);
        try t.expectApproxEqAbs(sample.dry, state.dryness, 0.00001);
        try t.expectApproxEqAbs(sample.rate, weather.growthRate(s.time.tick, day), 0.00001);
        try t.expectApproxEqAbs(sample.grown, services.growingClock(s) - initial, 0.00001);
        if (sample.elapsed == 12 or sample.elapsed == 24) {
            s.forecast = null;
            try weather.advance(s);
            const log = &s.events.log;
            const item = log.find(log.total).?;
            try t.expectEqual(.season, item.kind);
            var text: [256]u8 = undefined;
            const message = try notice.entryText(item, s.catalog.?.data(), &text);
            if (sample.elapsed == 12) try t.expectEqualStrings("The dry season has begun. Grass grows slowly and turns brown. Storms are rare.", message) else try t.expectEqualStrings("The wet season has begun. Grass grows fast, so there is more mowing, and storms come more often.", message);
        }
    }
    // A rainy interval lasts at least 40 seconds. Sampling every 30 seconds
    // catches all starts without walking all 22 million simulation ticks.
    var total: [6]u32 = @splat(0);
    var cloudy: [2]u32 = @splat(0);
    for (12345..12345 + 128) |seed| {
        var previous: weather.Kind = .clear;
        var tick: u64 = 0;
        while (tick < 24 * day) : (tick += 30 * HZ) {
            const state = weather.at(seed, tick, 0, day);
            defer previous = state.kind;
            if (state.kind == previous or state.kind == .clear) continue;
            const half: usize = if (state.wet) 0 else 1;
            if (state.kind == .cloudy) {
                cloudy[half] += 1;
                continue;
            }
            total[half * 3 + @backingInt(state.kind) - @backingInt(weather.Kind.shower)] += 1;
        }
    }
    std.debug.print("YEAR schedule {any} cloudy {any}\n", .{ total, cloudy });
    try t.expect(total[0] + total[1] + total[2] > total[3] + total[4]);
    try t.expect(total[2] > 0 and total[5] == 0);
    try t.expect(cloudy[0] > cloudy[1]);
}

const StormVisit = struct {
    warnings: u32 = 0,
    storms: u32 = 0,
    showers: u32 = 0,
    passes: u32 = 0,
    bolts: u32 = 0,
    hits: u32 = 0,
    bolt_trace: u64 = 0,
    mend: u32 = 0,
    completed: u64 = 0,
};

fn replayWeather(intensity: f32, checkpoints: bool) !StormVisit {
    // Use the Red Ink layout for its maintenance team and complete fence.
    const scenario = @import("../game/missions/scenario.zig");
    const settings = @import("../game/missions/scenarios/settings.zig");
    var fixture = try @import("../game/missions/scenario_test.zig").Fixture.init(.turnaround, false);
    defer fixture.deinit();
    const s = &fixture.s;
    var spec = scenario.custom.Spec.init(.turnaround);
    var schedule = settings.Storms{ .count = 1 };
    schedule.rows[0] = .{ .day = 1, .pct = 12, .fraction = 0.125, .intensity = intensity, .seconds = 60 };
    spec.extra.storms = schedule;
    s.scenario.practice = true;
    s.scenario.spec = spec;
    try s.submit(.{ .scenario = .begin });
    const start = economy.dayTicks(s.catalog.?.data()) / 8;
    const peak = start + 12 * HZ;
    const stop = start + 60 * HZ;
    const end = stop + 9 * HZ;
    var result = StormVisit{};
    while (s.time.tick < end) {
        try t.expect(!s.scenario.locked());
        try s.step();
        const now = s.time.tick;
        while (s.events.pop()) |event| switch (event.kind) {
            .storm_warning => {
                try t.expectEqual(start - 25 * HZ, now);
                const log = &s.events.log;
                const item = for (0..log.count()) |j| {
                    const candidate = log.find(log.total - j).?;
                    if (candidate.kind == .storm_warning) break candidate;
                } else return error.LostWarning;
                var text: [256]u8 = undefined;
                const warning = try notice.entryText(item, s.catalog.?.data(), &text);
                try t.expectEqualStrings(if (intensity < 0.85) "A storm is approaching. Guests will want shelter." else "A severe storm is approaching. Guests will want shelter.", warning);
                result.warnings += 1;
            },
            .storm_started => {
                try t.expectEqual(start, now);
                result.storms += 1;
            },
            .rain_shower => {
                try t.expectEqual(start, now);
                try t.expect(event.history_only);
                result.showers += 1;
            },
            .storm_passed => {
                try t.expectEqual(stop, now);
                result.passes += 1;
            },
            .lightning => {
                result.bolts += 1;
                result.bolt_trace = result.bolt_trace *% 31337 +% now;
            },
            .fence_damaged, .fence_broken => result.hits += 1,
            else => {},
        };
        for (s.ops.orders.items) |o| if (o.work.task == .mend) {
            result.mend = o.id;
            break;
        };
        if (now == peak) {
            try t.expectApproxEqAbs(intensity, s.forecast.?.rain, 0.0001);
            const want: f64 = if (intensity < 0.5) 1 else if (intensity < 0.85) 0.55 else 0.30;
            try t.expectApproxEqAbs(want, s.forecast.?.arrivalFactor(), 0.0001);
            try t.expectApproxEqAbs(want, @import("../game/visitors/visitor_people.zig").report(s).storm_factor, 0.0001);
        }
        if (checkpoints and (now == start or now == peak or now == stop)) {
            const before = s.forecast.?;
            const unread = s.events.log.unread;
            try fixture.restart();
            try t.expectEqualDeep(before, scenario.forecast(s, now, 0));
            try t.expectEqual(unread, s.events.log.unread);
            if (now == start and intensity < 0.5) {
                const log = &s.events.log;
                const item = for (0..log.count()) |j| {
                    const candidate = log.find(log.total - j).?;
                    if (candidate.kind == .rain_shower) break candidate;
                } else return error.LostShower;
                try t.expect(item.display().minor);
                var text: [128]u8 = undefined;
                try t.expectEqualStrings("A rain shower is passing over the park.", try notice.entryText(item, s.catalog.?.data(), &text));
            }
        }
    }
    try t.expectEqual(0, s.forecast.?.rain);
    if (result.hits > 0) {
        const expired = s.ops.stats.expired;
        while (s.time.tick < end + 120 * HZ) {
            try s.ops.fences.refresh(s);
            if (s.ops.fences.damaged.items.len == 0 and s.ops.fences.gaps.items.len == 0) break;
            try t.expect(!s.scenario.locked());
            try s.step();
        } else return error.UnrepairedAfterStorm;
        try t.expectEqual(expired, s.ops.stats.expired);
    }
    result.completed = s.ops.mended;
    return result;
}

test "open-operate weather resumes showers storms and severe damage without repeating warnings or repairs" {
    for ([_]f32{ 0.4, 0.7, 0.9 }) |intensity| {
        const storm = try replayWeather(intensity, false);
        std.debug.print("YEAR weather {d} {any}\n", .{ intensity, storm });
        try t.expectEqualDeep(storm, try replayWeather(intensity, true));
        if (intensity < 0.5) {
            try t.expectEqualDeep(StormVisit{ .showers = 1 }, storm);
        } else {
            try t.expectEqual(1, storm.warnings);
            try t.expectEqual(1, storm.storms);
            try t.expectEqual(1, storm.passes);
            try t.expectEqual(0, storm.showers);
            try t.expect(storm.bolts > 0);
            if (intensity >= 0.85) try t.expect(storm.hits > 0 and storm.mend > 0 and storm.completed > 0);
        }
    }
}
