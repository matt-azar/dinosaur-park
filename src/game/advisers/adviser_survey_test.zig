//! Compare the live adviser's survey with the cards and accepted orders.
//! Synthetic guest clusters remove path-choice noise from the threshold tests.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const advice = @import("advisers.zig");
const Sim = @import("../simulation/simulation.zig").Simulation;
const Park = @import("../research/program_test.zig").Park;
const opened = @import("../missions/story_comparison_test.zig").opened;
const records = @import("../buildings/building_records.zig");
const Summary = @import("../visitors/visitor_feedback.zig").Summary;
const Thought = @import("../visitors/visitor_mood.zig").Thought;
const Text = []const u8;

fn find(list: *const advice.List, issue: advice.Issue) ?advice.Card {
    for (list.items()) |c| if (c.issue == issue) return c;
    return null;
}
fn lookup(s: *const Sim, role: advice.Role, issue: advice.Issue) ?advice.Card {
    return find(&advice.list(s, role), issue);
}
fn known(list: *const advice.List, key: u32) ?advice.Card {
    for (list.items()) |c| if (c.issue == .needs and c.key == key) return c;
    return null;
}
fn includes(text: Text, needle: Text) !void {
    errdefer std.debug.print("missing '{s}' from '{s}'\n", .{ needle, text });
    try t.expect(std.mem.indexOf(u8, text, needle) != null);
}
fn line(s: *const Sim, id: Text) !u32 {
    const kind = try records.typeIndex(s.catalog.?.data(), id);
    for (s.buildings.rows.items) |e| if (e.kind == kind) return e.id;
    return error.AbsentVenue;
}

test "research-story Paula weighs fossils and teams in flight, reprices lab help and protects the reserve" {
    var p = try Park.init();
    defer p.deinit();
    const s = &p.sim;
    try s.submit(.{ .adviser = .review });
    try t.expectEqual(.headquarters, advice.list(s, .dave).cards[0].issue);
    try t.expectEqual(.lab, advice.list(s, .paula).cards[0].issue);
    try p.place("fossil_lab");
    const first = lookup(s, .paula, .expedition).?;
    try includes(first.line.text(), "2 of 2");
    try t.expectApproxEqAbs(5.41666666666667, first.score, 1e-6);
    const cash = s.economy.?.cash;
    try s.submit(.{ .adviser = .{ .accept = first.id() } });
    try t.expectEqual(cash - first.cost, s.economy.?.cash);
    try t.expect(lookup(s, .paula, .expedition) == null);
    const again = s.time.tick + 72;
    while (s.time.tick < again) try s.step();
    const second = lookup(s, .paula, .expedition).?;
    try includes(second.line.text(), "1 of 2");
    try t.expectApproxEqAbs(5.41666666666667, second.score, 1e-6);
    for (s.catalog.?.data().dig_sites[first.key].species) |entry| {
        const i = try @import("../dinosaurs/hatch.zig").speciesIndex(s.catalog.?.data(), entry.id);
        s.research.?.r.species[i].fossils = 6;
    }
    const backlog = lookup(s, .paula, .lab).?;
    try includes(backlog.line.text(), "fossils");
    const revised = lookup(s, .paula, .expedition);
    try t.expectApproxEqAbs(0.4625, revised.?.score, 1e-6);
    if (revised) |trip| {
        try t.expect(trip.score < second.score or trip.key != second.key);
        try s.submit(.{ .adviser = .{ .accept = trip.id() } });
    }
    try t.expect(lookup(s, .paula, .expedition) == null);
    s.economy.?.cash = 10000;
    try t.expect(lookup(s, .paula, .lab) == null);
    const cheap = lookup(s, .paula, .study).?;
    try t.expect(cheap.action == .none);
    try includes(cheap.line.text(), "reserve");
    s.economy.?.cash = cash;
    const study = lookup(s, .paula, .study).?;
    try s.submit(.{ .adviser = .{ .accept = study.id() } });
    try t.expectEqual(cash - study.cost, s.economy.?.cash);
    try t.expect(lookup(s, .paula, .study) == null);
}

fn survey(s: *const Sim, summary: *const Summary) advice.List {
    var result = advice.List{ .role = .dave, .state = &s.advisers, .tick = s.time.tick };
    @import("adviser_services.zig").survey(s, &result, summary);
    return result;
}

test "research-story concentrated thirst, fatigue and medical access carry a build shortcut and a real map cell" {
    var p = try opened();
    defer p.deinit();
    const s = &p.sim;
    const data = s.catalog.?.data();
    while (s.visits.count() < 36) {
        const id = s.visits.stats.sequence + 1;
        const group = @import("../visitors/visitor_arrivals.zig").roll(data, &s.economy.?.prices, id);
        try @import("../visitors/visitor_people.zig").admit(s, &group, id);
        s.visits.stats.sequence = id;
    }
    const pos = park.world.get().map.cellCenter(57, 28);
    for (s.visits.parties.items) |*party| {
        for (party.members[0..party.size]) |*person| {
            const e = s.population.?.registry.get(person.handle).?;
            e.visible = true;
            e.x = pos.x;
            e.z = pos.z;
            person.row(&s.visitors)[park.guests.THIRST] = 0.95;
            person.row(&s.visitors)[park.guests.ENERGY] = 0.05;
        }
    }
    const drinks = try line(s, "drinks_stand");
    const seats = try line(s, "picnic_area");
    s.buildings.rows.items[s.buildings.index(drinks).?].broken = true;
    s.buildings.rows.items[s.buildings.index(seats).?].broken = true;
    var summary = Summary{ .count = 50 };
    const thirst = @backingInt(@as(Thought, .no_drink));
    summary.thoughts[thirst] = 5;
    try t.expect(known(&survey(s, &summary), 257) == null);
    summary.thoughts[thirst] = 6;
    summary.thoughts[@backingInt(@as(Thought, .far_seat))] = 8;
    const cards = survey(s, &summary);
    const thirsty = known(&cards, 257).?;
    try t.expectEqual(1, thirsty.priority);
    try t.expectEqual(try records.typeIndex(data, "drinks_stand"), thirsty.action.build);
    try t.expectEqual([2]f64{ pos.x, pos.z }, thirsty.target.position(s).?);
    try t.expectEqual(2, known(&cards, 259).?.priority);
    try t.expectEqual(try records.typeIndex(data, "first_aid"), known(&cards, 260).?.action.build);
    reviews(s, .no_drink, 8);
    const ask = @import("dave_guests.zig");
    const Analysis = @import("questions.zig").Analysis;
    var reply = advice.Exchange{ .intent = .needs };
    ask.answer(s, &Analysis{}, &reply);
    try t.expectEqual(thirsty.id(), reply.advice);
    try t.expectEqual(thirsty.target, reply.target);
    try includes(reply.answer.text(), "m from the");
    s.buildings.rows.items[s.buildings.index(drinks).?].broken = false;
    s.buildings.rows.items[s.buildings.index(seats).?].broken = false;
    const served = survey(s, &summary);
    try t.expect(known(&served, 257) == null and known(&served, 259) == null);
    const medical = @import("../staff/dispatch_medical.zig");
    try p.place("first_aid");
    const clinic = &s.buildings.rows.items[s.buildings.index(try line(s, "first_aid")).?];
    clinic.site = .{ .x = 118, .z = 118 };
    const h = s.visits.parties.items[0].members[0].handle;
    try t.expect(try medical.emergency(s, h, .fall));
    try t.expectEqual(.fall, s.ops.cases.rows.items[0].visit.cause);
    try t.expect(medical.distanceSquared(s, clinic.*, pos.x, pos.z) > 180 * 180);
    try t.expectEqual(1, known(&survey(s, &summary), 260).?.priority);
    summary.thoughts[@backingInt(@as(Thought, .no_help))] = 2;
    const urgent = known(&survey(s, &summary), 260).?;
    try t.expectEqual(2, urgent.priority);
    try t.expectEqual(thirsty.target, urgent.target);
    clinic.site = .{ .x = 57, .z = 29 };
    try t.expect(known(&survey(s, &summary), 260) == null);
    clinic.broken = true;
    try t.expect(known(&survey(s, &summary), 260) != null);
    try p.place("helipad");
    try t.expect(known(&survey(s, &summary), 260) == null);
}

test "research-story losing streak, two cheap shop items and an expensive entrance change one price at a time" {
    var p = try opened();
    defer p.deinit();
    const s = &p.sim;
    const data = s.catalog.?.data();
    const kind = try records.typeIndex(data, "souvenir_shop");
    const lot = try line(s, "souvenir_shop");
    const book = &s.economy.?;
    const venue = try s.visits.venue(s.allocator, lot);
    const def = data.buildings[kind];
    var key: [129]u8 = undefined;
    for (def.items[0..2]) |item| {
        try book.prices.apply(data, .{ .key = try std.fmt.bufPrint(&key, "{s}/{s}", .{ def.id, item.id }), .value = 1 }, book.day);
    }
    try s.visits.books.items.append(s.allocator, .{ .lot = lot, .item = 0, .units = 6, .start = 5, .yesterday = 5 });
    try s.visits.books.items.append(s.allocator, .{ .lot = lot, .item = 1, .units = 2, .start = 2, .yesterday = 2 });
    s.visits.stats.recent_count = 20;
    s.visits.stats.recent_rating = 0.8;
    for (venue.days[0..3], 0..) |*d, i| {
        d.* = .{ .total = .{ .customers = 40, .income = 200, .refused = 20 }, .cost = 500 };
        var l = advice.List{ .role = .dave, .state = &s.advisers, .tick = s.time.tick };
        @import("adviser_business.zig").survey(s, &l);
        try t.expectEqual(i == 2, find(&l, .losing) != null);
    }
    const loss = lookup(s, .dave, .losing).?;
    try includes(loss.line.text(), "3 days");
    try includes(loss.line.text(), "20 guests");
    // Without a price study he only knows how many the prices put off.
    const hunch = lookup(s, .dave, .price).?;
    try includes(hunch.line.text(), "put off 20 guests");
    try t.expect(hunch.action == .panel);
    book.prices.market = .{};
    book.studies.learn(.{ .subject = kind, .day = book.day });
    // He doesn't raise prices guests already refuse.
    try t.expect(lookup(s, .dave, .price) == null);
    venue.days[0].?.total.refused = 0;
    const restore = lookup(s, .dave, .price).?;
    try includes(restore.line.text(), def.items[0].name);
    try includes(restore.line.text(), def.items[1].name);
    try includes(restore.line.text(), "up to $69 per day");
    try s.submit(.{ .adviser = .{ .accept = restore.id() } });
    for (def.items[0..2], 0..) |item, i| try t.expectEqual(item.price, book.prices.item(data, kind, i));
    try t.expect(lookup(s, .dave, .price) == null);
    // Yesterday's refusals count against a study only when it is older.
    venue.days[0].?.total.refused = 20;
    const fresh = @TypeOf(s.advisers){}; // the accepted card is hushed for a while
    for ([_]u64{ 0, 2 }) |days| {
        book.day += days;
        defer book.day -= days;
        var l = advice.List{ .role = .dave, .state = &fresh, .tick = s.time.tick };
        @import("adviser_business.zig").survey(s, &l);
        const card = find(&l, .price);
        if (days == 0) try t.expect(card == null) else try includes(card.?.line.text(), "out of date");
    }
    venue.days[0].?.total.refused = 0;
    // The exact $640 -> $555 example in manager_test.gd.
    book.prices.fee = 640;
    reviews(s, .expensive, 50);
    const f = &s.visits.feedback;
    for (f.reviews[0..50]) |*row| row.parts.dinosaurs = 0.45 * 0.6;
    f.count = 19;
    try t.expect(lookup(s, .dave, .fee) == null);
    f.count = 20;
    const fee = lookup(s, .dave, .fee) orelse return error.MissingFee;
    try s.submit(.{ .adviser = .{ .accept = fee.id() } });
    try t.expectEqual(555, book.prices.fee);
    try t.expect(lookup(s, .dave, .fee) == null);
}

test "research-story order at two path counters, then eat at a restaurant indoors" {
    var p = try Park.init();
    defer p.deinit();
    const s = &p.sim;
    const rooms = @import("../buildings/rooms.zig");
    const interaction = @import("../player/interaction.zig");
    const cell = park.world.get().map.cellSize();
    const cash = s.economy.?.cash;
    for ([_]Text{ "food_stand", "drinks_stand", "restaurant" }, 0..) |key, i| {
        try p.place(key);
        const lot = s.buildings.rows.items[i];
        s.owner = .{ .mode = .foot, .x = cell * @as(f64, @floatFromInt(lot.site.x)) + 0.5, .z = 28 * cell - 0.5, .hunger = 0.88, .thirst = 0.88, .energy = 0.3 };
        var event = @import("../simulation/events.zig").Event{ .tick = s.time.tick, .kind = .owner };
        if (i < 2) {
            const counter = interaction.target(s).?;
            try t.expectEqual(.counter, counter.kind);
            try t.expect(counter.order != null);
            try interaction.apply(s, 0, &event);
            try t.expectEqualStrings(if (i == 0) "food" else "drink", event.detail);
            try t.expectEqual(if (i == 0) @as(f64, 0) else 0.88, s.owner.hunger);
            try t.expectEqual(if (i == 1) @as(f64, 0) else 0.88, s.owner.thirst);
            try t.expect(rooms.current(s) == null);
        } else {
            try rooms.enter(s, lot.id);
            const interior = rooms.current(s).?;
            const post = interior.layout.posts[0];
            s.owner.x = interior.origin[0] + post.x;
            s.owner.z = interior.origin[2] + post.z + 0.65;
            try rooms.use(s, 1, &event);
            try t.expect(s.owner.hunger == 0 and s.owner.thirst == 0 and s.owner.energy > 0.3);
        }
        try t.expectEqual(cash, s.economy.?.cash);
    }
}

test "research-story greet a named guest twice and remember meeting the owner" {
    var p = try opened();
    defer p.deinit();
    const s = &p.sim;
    const interaction = @import("../player/interaction.zig");
    const h = s.visits.parties.items[0].leader();
    const e = s.population.?.registry.get(h).?;
    const pos = park.world.get().map.cellCenter(50, 28);
    e.visible = true;
    e.x = pos.x;
    e.z = pos.z;
    s.owner = .{ .mode = .foot, .x = e.x, .z = e.z + 0.3 };
    const target = interaction.target(s).?;
    try t.expectEqual(.guest, target.kind);
    try t.expectEqual(h, target.h.?);
    var text: [192]u8 = undefined;
    try includes(target.prompt(&text), target.person.?.first);
    try includes(target.prompt(&text), target.person.?.last);
    for ([_]Text{ "guest_first", "guest" }) |expected| {
        var event = @import("../simulation/events.zig").Event{ .tick = s.time.tick, .kind = .owner };
        try interaction.apply(s, 0, &event);
        try t.expectEqualStrings(expected, event.detail);
        try t.expectEqual(h, event.subject.?);
        try t.expect(s.visits.feedback.note(h.index).saw(.met_owner));
    }
}

pub fn reviews(s: *Sim, reason: Thought, count: u32) void {
    const f = &s.visits.feedback;
    const mood = @import("../visitors/visitor_mood.zig");
    f.count = 50;
    f.next = 50;
    for (f.reviews[0..50], 0..) |*row, i| {
        const key: Thought = if (i < count) reason else .dinosaurs;
        row.* = .{ .rating = 0.5, .taste = .nature, .age = .adult, .tourist = false, .reach = 4, .met = false, .primary = key, .parts = .{ .reasons = mood.flag(key) }, .ticket = 300, .spent = 0 };
    }
    s.visits.stats.recent_rating = 0.5;
    s.visits.stats.recent_count = 50;
}

test "research-story Dave clears obstructing trees and Paula restores cover and notices browse losses" {
    var p = try opened();
    defer p.deinit();
    const s = &p.sim;
    const m = &park.world.get().map;
    const herd = &s.population.?.herd;
    const first = &s.visits.exhibits.rows.items[0];
    const region = first.region;
    first.watch.total = .{ 100, 10, 0 };
    const path = lookup(s, .dave, .hidden) orelse return error.NoPathAdvice;
    try includes(path.line.text(), "10%");
    try t.expect(path.action == .panel);
    const cover = lookup(s, .paula, .cover) orelse return error.NoPlantingAdvice;
    try t.expectEqual(region, cover.action.plant);
    const cash = s.economy.?.cash;
    try s.submit(.{ .adviser = .{ .accept = cover.id() } });
    try t.expectEqual(cash - cover.cost, s.economy.?.cash);
    try t.expectEqual(0, @import("adviser_exhibits.zig").plant(s, region).len);
    try s.submit(.{ .edit = &.{.{ .tool = .tree, .x = 50, .z = 31, .width = 28, .depth = 2 }} });
    const trim = lookup(s, .dave, .hidden) orelse return error.NoPruningAdvice;
    try t.expectEqual(region, trim.action.clear);
    const before = trim.target.id;
    try t.expect(m.tree[before] != 0);
    const funds = s.economy.?.cash;
    try s.submit(.{ .adviser = .{ .accept = trim.id() } });
    try t.expectEqual(0, m.tree[before]);
    try t.expectEqual(funds, s.economy.?.cash);
    try t.expectEqual(0, @import("adviser_exhibits.zig").plant(s, region).len);
    // Follow an actual family along the improved sightline. The displayed
    // mark eases into the new score but the measured visibility changes at once.
    const viewing = @import("../visitors/visitor_viewing.zig");
    const service = @import("../visitors/visitor_service.zig");
    const table = &s.visits.exhibits;
    try table.update(s);
    herd.kernel.buildIndex();
    const rail = for (49..79) |x| {
        const at: i32 = @intCast(28 * 128 + x);
        const v = viewing.preview(s, at, null, @splat(0), .nature) orelse continue;
        if (v.visibility > 0.5) break at;
    } else return error.NoImprovedView;
    try @import("../../tests/open_operate_test.zig").admitFamily(s);
    const group = &s.visits.parties.items[s.visits.parties.items.len - 1];
    const origin = m.cellCenter(@mod(rail, m.n), 28);
    for (group.people()) |member| {
        const row = member.row(&s.visitors);
        row[park.guests.SX] = origin.x;
        row[park.guests.SY] = origin.y;
        row[park.guests.SZ] = origin.z;
    }
    try s.population.?.sync(&s.visitors);
    const poor = table.card(region).?.*;
    for (0..20) |_| try service.watch(s, group, rail, 0, 1);
    table.revision = s.input.graph_version + 1;
    try table.update(s);
    const improved = table.card(region).?.*;
    try t.expect(improved.visibility > poor.visibility and group.observed() > 0);
    const full = 10 * (0.3 * improved.welfare + 0.35 * improved.visibility + 0.15 * improved.showing + 0.2 * improved.access);
    try t.expectApproxEqAbs(poor.mark + 0.35 * (full - poor.mark), improved.mark, 0.0001);
    herd.plans[0].wild.comfort = 0.25;
    const low = lookup(s, .paula, .comfort) orelse return error.NoWelfareAdvice;
    try t.expectEqual(1, low.priority);
    try t.expectEqual(3, low.score);
    try t.expectEqual(first.number, low.target.id);
    try includes(low.line.text(), "group");
    herd.plans[0].wild.comfort = 0.8;
    const grass = herd.kernel.grass();
    const day = herd.kernel.tune.Game_DAY_LENGTH;
    grass.clock = day * 0.5;
    herd.ecology.plants.clearRetainingCapacity();
    for (m.tree, 0..) |tree, cell| {
        if (tree == 0 or m.region[cell] != region) continue;
        try herd.ecology.plants.append(park.storage.host.allocator, .{ .cell = @intCast(cell), .leaves = 0.02, .strain = 0.99 });
        if (herd.ecology.plants.items.len == 2) break;
    }
    try t.expectEqual(2, herd.ecology.plants.items.len);
    @import("../wildlife/wild_plants.zig").tend(s);
    const grazing = lookup(s, .paula, .cover) orelse return error.MissingBrowseWarning;
    try includes(grazing.line.text(), "overgrazed");
    try t.expectEqual(@as(u32, @intCast(herd.ecology.plants.items[0].cell)), grazing.target.id);
    grass.clock += day;
    try t.expect(lookup(s, .paula, .cover) == null);
}

test "research-story vacant posts, missed buses and a full lodge switch between hires and a depot" {
    const eco = @import("../economy/economy.zig");
    var data = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    defer park.world.shutdown();
    const island = try @import("../../world/island.zig").create(t.allocator, &data, 12345, 128);
    defer t.allocator.free(island.bytes);
    var sim = try Sim.init(try @import("../../saves/format.zig").Capture.parse(island.bytes), t.allocator);
    defer sim.deinit();
    const s = &sim;
    try @import("../simulation/command.zig").load(s, @import("content").file("examples/operations.json"));
    while (s.time.tick < 1100) try s.step();
    try s.submit(.{ .staff = .{ .role = .cleaning, .count = 0 } });
    const offer = lookup(s, .dave, .staffing) orelse return error.MissingStaffAdvice;
    try t.expectEqual(.cleaning, offer.action.staff.role);
    try s.submit(.{ .adviser = .{ .accept = offer.id() } });
    try t.expectEqual(1, eco.projected(s).filled.get(.cleaning));
    try s.submit(.{ .staff = .{ .role = .bus_depot, .count = 0 } });
    const unstaffed = lookup(s, .dave, .staffing) orelse return error.MissingBusOffer;
    try t.expectEqual(.bus_depot, unstaffed.action.staff.role);
    try s.submit(.{ .adviser = .{ .accept = unstaffed.id() } });
    const bill = eco.projected(s);
    try t.expectEqual(bill.capacity.get(.bus_depot), bill.filled.get(.bus_depot));
    try t.expect(bill.lodged == bill.beds);
    const home = lookup(s, .dave, .staff_housing) orelse return error.MissingHousingOffer;
    try includes(home.line.text(), "Employee Lodge");
    try t.expect(home.target.position(s) != null);
    reviews(s, .bus_slow, 4);
    try t.expect(known(&advice.list(s, .dave), 300) == null);
    reviews(s, .bus_slow, 5);
    const slow = known(&advice.list(s, .dave), 300) orelse return error.MissingDepot;
    try t.expectEqual(try records.typeIndex(s.catalog.?.data(), "bus_depot"), slow.action.build);
    try t.expect(s.network.stop(slow.target.id) != null);
    {
        const routes = s.network.lines;
        const stops = routes[0].stops;
        const HZ = @import("../../integration/clock.zig").HZ;
        // Same two stops in opposite orders. A slow observed departure
        // changes the longer gap and with it the recommended map target.
        var lines = [_]@import("../vehicles/bus_map.zig").Line{ routes[0], routes[0] };
        lines[0].id = 10;
        lines[0].lap = 40;
        lines[0].buses = 1;
        lines[0].times = &.{ 0, 20 };
        lines[1].id = 11;
        lines[1].lap = 50;
        lines[1].buses = 1;
        lines[1].stops = &.{ stops[1], stops[0] };
        lines[1].times = &.{ 0, 25 };
        s.network.lines = &lines;
        defer s.network.lines = routes;
        var stats = Summary{ .count = 50 };
        stats.thoughts[@backingInt(@as(Thought, .bus_slow))] = 5;
        const serve = @import("adviser_services.zig");
        var offers = advice.List{ .role = .dave, .state = &s.advisers, .tick = s.time.tick };
        serve.transit(s, &offers, &stats, &bill);
        try t.expectEqual(stops[0], known(&offers, 300).?.target.id);
        try includes(known(&offers, 300).?.line.text(), "50 seconds");
        s.visits.transit.depart(s.allocator, 31, 0, lines[0], stops[0], stops[1], 1);
        s.visits.transit.depart(s.allocator, 31, 0, lines[0], stops[1], stops[0], 1 + 100 * HZ);
        offers.len = 0;
        serve.transit(s, &offers, &stats, &bill);
        try t.expectEqual(stops[1], known(&offers, 300).?.target.id);
        try includes(known(&offers, 300).?.line.text(), "60 seconds");
        lines[0].buses = 0;
        lines[1].buses = 0;
        offers.len = 0;
        serve.transit(s, &offers, &stats, &bill);
        try t.expectEqual(.staff, known(&offers, 300).?.action.panel);
    }
    reviews(s, .bus_slow, 0);
    try t.expect(known(&advice.list(s, .dave), 300) == null);
}

fn publicity(s: *const Sim) advice.List {
    var offers = advice.List{ .role = .dave, .state = &s.advisers, .tick = s.time.tick };
    _ = @import("adviser_market.zig").survey(s, &offers);
    return offers;
}

test "research-story a recent bad headline outranks ordinary ads and the accepted campaign suppresses repeats" {
    const market = @import("../economy/marketing.zig");
    var p = try opened();
    defer p.deinit();
    const s = &p.sim;
    const state = &s.visits.market;
    state.press[0] = .{ .day = 1, .event = .death, .item = null };
    state.press[1] = .{ .day = 1, .event = .mauled, .item = null };
    state.press[2] = .{ .day = 1, .event = .giant_down, .item = null };
    state.reputation = 35;
    try t.expect(find(&publicity(s), .campaign) == null);
    state.reputation = 34;
    const card = find(&publicity(s), .campaign) orelse return error.MissingCampaign;
    try t.expectEqual(2, card.priority);
    try t.expectEqual(3, card.score);
    try includes(card.line.text(), "Visitor hurt in dinosaur attack");
    try t.expect(std.mem.find(u8, card.line.text(), "Guest killed") == null);
    try t.expectEqual(market.audiences[@backingInt(card.action.campaign)].cost, card.cost);
    const cash = s.economy.?.cash;
    try s.submit(.{ .adviser = .{ .accept = card.id() } });
    try t.expectEqual(cash - card.cost, s.economy.?.cash);
    const active = state.campaigns[@backingInt(card.action.campaign)].?;
    try t.expectEqual(7 * @import("../economy/economy.zig").dayTicks(s.catalog.?.data()), active.end - s.time.tick);
    try t.expect(find(&publicity(s), .campaign) == null);
    try t.expectError(error.AdviceExpired, s.submit(.{ .adviser = .{ .accept = card.id() } }));
    try t.expectEqual(cash - card.cost, s.economy.?.cash);
}

test "research-story Dave weighs the day crowd, discounted senior fare, launch funds and displayed species" {
    const market = @import("../economy/marketing.zig");
    var p = try opened();
    defer p.deinit();
    const s = &p.sim;
    const data = s.catalog.?.data();
    try p.place("playground");
    try p.place("resort");
    s.economy.?.prices.senior = 0.5;
    while (s.visits.count() < 30) {
        const id = s.visits.stats.sequence + 1;
        const next = @import("../visitors/visitor_arrivals.zig").rollSelected(data, &s.economy.?.prices, id, 2, .{});
        try @import("../visitors/visitor_people.zig").admit(s, &next, id);
        s.visits.stats.sequence = id;
    }
    for (s.visits.parties.items) |*party| {
        for (party.members[0..party.size]) |*member| member.age = .adult;
    }
    var cards = publicity(s);
    for ([_]market.Audience{ .families, .wealthy, .seniors }, [_]f64{ 0.5, 0.45, 0.3 }) |which, score| {
        for (cards.items()) |offer| {
            if (offer.issue != .campaign or offer.action.campaign != which) continue;
            try t.expectEqual(score, offer.score);
            try t.expectEqual(market.audiences[@backingInt(which)].cost, offer.cost);
            break;
        } else return error.MissingAudience;
    }
    s.visits.market.reputation = 34;
    try t.expectEqual(.wealthy, find(&publicity(s), .campaign).?.action.campaign);
    s.visits.market.reputation = 35;
    for (s.visits.parties.items) |*party| {
        party.lodging = 1;
    }
    try t.expect(find(&publicity(s), .campaign) == null);
    for (s.visits.parties.items) |*party| party.lodging = 0;
    const species = try @import("../dinosaurs/hatch.zig").speciesIndex(data, "tyrannosaurus");
    s.research.?.r.species[species].genome = 1;
    s.buildings.waiting[species] = 1;
    try t.expectError(error.EmbryologyRequired, s.research.?.canHatch(data, species));
    @memset(s.research.?.r.studied, true);
    try s.research.?.canHatch(data, species);
    s.economy.?.cash = market.launch_cost - 1;
    try t.expect(find(&publicity(s), .launch) == null);
    s.economy.?.cash = market.launch_cost;
    cards = publicity(s);
    const offer = find(&cards, .launch) orelse return error.MissingRelease;
    try t.expectEqual(species, offer.action.launch);
    try t.expectEqual(0.8, offer.score);
    try t.expectEqual(market.launch_cost, offer.cost);
    _ = @import("../visitors/visitor_viewing.zig").mark(&s.visits.market.shown, @intCast(species));
    try t.expect(find(&publicity(s), .launch) == null);
}

test "research-story each adviser has independent unread badges and one day of quiet after dismissal" {
    var p = try Park.init();
    defer p.deinit();
    const s = &p.sim;
    const day = @import("../economy/economy.zig").dayTicks(s.catalog.?.data());
    try s.submit(.{ .adviser = .review });
    const hq = advice.list(s, .dave).cards[0];
    const lab = advice.list(s, .paula).cards[0];
    try t.expectEqual(.headquarters, hq.issue);
    try t.expectEqual(.lab, lab.issue);
    try t.expectEqual(1, s.advisers.unseen(.dave));
    try t.expectEqual(1, s.advisers.unseen(.paula));
    try s.submit(.{ .adviser = .{ .seen = .dave } });
    try t.expectEqual(0, s.advisers.unseen(.dave));
    try t.expectEqual(1, s.advisers.unseen(.paula));
    const cash = s.economy.?.cash;
    try t.expectError(error.NoDirectAction, s.submit(.{ .adviser = .{ .accept = hq.id() } }));
    try t.expectEqual(cash, s.economy.?.cash);
    try s.submit(.{ .adviser = .{ .dismiss = lab.id() } });
    try t.expectEqual(0, s.advisers.unseen(.paula));
    try t.expectError(error.AdviceExpired, s.submit(.{ .adviser = .{ .dismiss = lab.id() } }));
    try t.expectEqual(1, s.advisers.dismissed);
    s.time.tick += day - 1;
    try s.submit(.{ .adviser = .review });
    try t.expect(advice.find(s, lab.id()) == null);
    s.time.tick += 1;
    try s.submit(.{ .adviser = .review });
    try t.expectEqual(lab.id(), advice.find(s, lab.id()).?.id());
    try t.expectEqual(1, s.advisers.unseen(.paula));
    try t.expectEqual(0, s.advisers.unseen(.dave));
}

test "research-story Paula visits an uncomfortable animal, talks on foot, returns through a save and loses her post with the lab" {
    const ops_test = @import("../staff/operation_test.zig");
    const walk = @import("../staff/staff_walk.zig");
    const adviser = @import("../staff/staff_adviser.zig");
    const HZ = @import("../../integration/clock.zig").HZ;
    var f = try ops_test.Park.init();
    defer f.deinit();
    const s = &f.s;
    const id = try line(s, "fossil_lab");
    const paula = s.ops.at(id, 0).?.duty.person;
    while (s.time.tick < 3000 and s.ops.find(paula).?.duty.phase != .idle) try s.step();
    const a = s.ops.find(paula).?;
    try t.expectEqualStrings("paula_desk", adviser.line(&a.duty));
    const map = &park.world.get().map;
    const b = &s.population.?.herd;
    for (b.kernel.d_live, 0..) |live, i| {
        if (live != 0) b.plans[i].wild.comfort = 0.1;
    }
    a.duty.until = s.time.tick;
    try adviser.tick(s, a, s.population.?.registry.get(paula).?);
    try t.expectEqual(.inspect, a.duty.job.task);
    try t.expectEqualStrings("paula_out", adviser.line(&a.duty));
    const at = a.duty.job.cell;
    const stop = s.time.tick + 170 * HZ;
    while (s.time.tick < stop and s.ops.find(paula).?.duty.phase == .outbound) try s.step();
    const duty = &s.ops.find(paula).?.duty;
    try t.expectEqual(.working, duty.phase);
    try t.expectEqual(8 * HZ, duty.until - s.time.tick);
    const e = s.population.?.registry.read(paula).?;
    try t.expectEqual(at, walk.cell(map, e));
    try s.submit(.{ .owner = .{ .place = .{ .x = e.x, .z = e.z } } });
    const who = @import("../player/interaction.zig").target(s) orelse return error.NoPaula;
    try t.expectEqual(.adviser, who.kind);
    try t.expectEqualStrings("Paula", who.label);
    try s.submit(.{ .owner = .use });
    try t.expect(!s.owner.boosted(paula, s.time.tick));
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    try ops_test.resumePark(s, saved);
    for (0..8 * HZ) |_| try s.step();
    try t.expectEqualStrings("paula_back", adviser.line(&s.ops.find(paula).?.duty));
    const home = s.time.tick + 170 * HZ;
    while (s.time.tick < home and s.ops.find(paula).?.duty.phase != .idle) try s.step();
    try t.expectEqualStrings("paula_desk", adviser.line(&s.ops.find(paula).?.duty));
    try t.expectEqual(s.ops.find(paula).?.duty.base, walk.cell(map, s.population.?.registry.read(paula).?));
    try ops_test.resumePark(s, saved);
    try s.submit(.{ .demolish = id });
    try s.step();
    try t.expect(s.ops.find(paula) == null);
    try t.expect(!s.population.?.registry.contains(paula));
    try @import("../staff/operations.zig").validate(s);
}

test "research-story Dave sends crowds, storms and long queues to the right public path" {
    var p = try opened();
    defer p.deinit();
    const s = &p.sim;
    const data = s.catalog.?.data();
    const m = &park.world.get().map;
    const spot = m.cellCenter(57, 28);
    const g = park.guests;
    for (s.visits.parties.items) |*party| {
        for (party.people()) |person| {
            const row = person.row(&s.visitors);
            row[g.SX] = spot.x;
            row[g.SZ] = spot.z;
            row[g.FLAGS] = @floatFromInt(g.IN_PARK);
        }
    }
    const surveyor = @import("adviser_services.zig");
    const peak = surveyor.busiest(s, false).?;
    const pos = peak.target.position(s).?;
    try t.expectEqual(s.visits.count(), peak.guests);
    try t.expect(@floor(pos[0] / 32) == 3 and @floor(pos[1] / 32) == 1);
    try t.expect(m.flags[peak.target.id] & park.map.PATH != 0 and m.reach[peak.target.id] != 0);
    var l = advice.List{ .role = .dave, .state = &s.advisers, .tick = s.time.tick };
    var stats = Summary{ .count = 50 };
    stats.parts.crowding = -0.018;
    stats.parts.weather = -0.018;
    const station = try records.typeIndex(data, "tour_station");
    const first = try s.buildings.add(t.allocator, data, station, .{ .x = 10, .z = 10 }, 0);
    const next = try s.buildings.add(t.allocator, data, station, .{ .x = 30, .z = 10 }, 0);
    s.time.tick = @max(s.time.tick, s.buildings.get(next).?.ready);
    const ahead = &s.visits.parties.items[0];
    ahead.phase = .queuing;
    ahead.goal.lot = next;
    ahead.queued = s.time.tick;
    stats.thoughts[@backingInt(@as(Thought, .queue))] = 3;
    _ = surveyor.comfort(s, &l, &stats);
    try t.expectEqual(0, l.len);
    stats.parts.crowding = -0.02;
    stats.parts.weather = -0.02;
    stats.thoughts[@backingInt(@as(Thought, .queue))] = 4;
    const offer = surveyor.comfort(s, &l, &stats);
    try t.expect(offer.crowd and offer.shelter);
    const crowd = find(&l, .crowd).?;
    try t.expectEqual(peak.target, crowd.target);
    try t.expectEqual(.paths, crowd.action);
    try t.expectEqual(0.5, crowd.score);
    try t.expectEqual(try records.typeIndex(data, "shelter"), known(&l, 301).?.action.build);
    try t.expectEqual(peak.target, known(&l, 301).?.target);
    const waiting = known(&l, 302).?;
    try t.expect(waiting.target.id == next and waiting.target.id != first and waiting.action.build == station);
    const shelter = try s.buildings.add(t.allocator, data, try records.typeIndex(data, "shelter"), .{ .x = 57, .z = 25 }, 0);
    s.time.tick = @max(s.time.tick, s.buildings.get(shelter).?.ready);
    if (surveyor.busiest(s, true)) |other| try t.expect(other.target.id != peak.target.id);
}

// These are the six exact requests made by research_story.gd in 0.3.1.
pub const Speaker = struct {
    number: u32,
    model: u8,
    voice: Text,
    pitch: f32,
    suffix: Text,
    next: Text,
};
pub const speakers = [_]Speaker{
    .{ .number = 17, .model = 0, .voice = "m3", .pitch = 0.976, .suffix = "_v3", .next = "" },
    .{ .number = 16, .model = 4, .voice = "f3", .pitch = 0.964, .suffix = "_v2", .next = "_v3" },
    .{ .number = 19, .model = 8, .voice = "boy", .pitch = 0.976, .suffix = "_v2", .next = "_v3" },
    .{ .number = 20, .model = 9, .voice = "girl", .pitch = 0.976, .suffix = "_v3", .next = "" },
    .{ .number = 24, .model = 11, .voice = "old_f", .pitch = 0.936, .suffix = "", .next = "_v2" },
    .{ .number = 23, .model = 10, .voice = "m3", .pitch = 0.936, .suffix = "_v3", .next = "" },
};

pub fn stageSpeakers(s: *Sim) ![speakers.len]@import("../simulation/entities.zig").Handle {
    const g = park.guests;
    const index = s.visits.parties.items.len;
    for ([_]u8{ 1, 6 }) |kind| {
        const seq = s.visits.stats.sequence + 1;
        const group = @import("../visitors/visitor_arrivals.zig").rollSelected(s.catalog.?.data(), &s.economy.?.prices, seq, kind, .{});
        try @import("../visitors/visitor_people.zig").admit(s, &group, seq);
        s.visits.stats.sequence = seq;
    }
    try s.population.?.sync(&s.visitors);
    const pos = park.world.get().map.cellCenter(50, 28);
    s.owner = .{ .mode = .foot, .x = pos.x, .z = pos.z + 0.3 };
    for (s.visits.parties.items) |*p| for (p.people()) |member| {
        s.population.?.registry.get(member.handle).?.visible = false;
    };
    var guests: [speakers.len]@import("../simulation/entities.zig").Handle = undefined;
    for (speakers, 0..) |speaker, i| {
        const p = &s.visits.parties.items[index + i / 4];
        const m = &p.members[i % 4];
        const handle = m.handle;
        guests[i] = handle;
        const e = s.population.?.registry.get(handle).?;
        e.number = speaker.number;
        e.x = pos.x;
        e.z = pos.z;
        const row = m.row(&s.visitors);
        row[g.VARIANT] = speaker.model;
        row[g.HUNGER] = 0.86;
        row[g.THIRST] = 0.84;
        row[g.BLADDER] = 0;
        row[g.ENERGY] = 1;
    }
    return guests;
}

fn compareLine(phrase: @import("speech.zig").Phrase, id: Text, suffix: Text, speaker: Speaker) !void {
    var text: [128]u8 = undefined;
    try t.expectEqualStrings(try std.fmt.bufPrint(&text, "{s}{s}", .{ id, suffix }), phrase.id);
    try t.expectEqualStrings(speaker.voice, phrase.voice);
    try t.expectApproxEqAbs(speaker.pitch, phrase.pitch, 1e-6);
    try t.expect(phrase.text.len > 5);
}

test "research-story six speakers keep their own greetings needs favorite and exact Godot wordings" {
    const g = park.guests;
    var decoder = try @import("../../presentation/audio/library.zig").Decoder.textOnly(t.allocator, t.io, "assets");
    defer decoder.deinit();
    var index = @import("speech.zig").Index.init(&decoder) catch |err| switch (err) {
        error.FileNotFound => return error.SkipZigTest,
        else => return err,
    };
    defer index.deinit();
    var park_data = try @import("../../tests/open_operate_test.zig").operations();
    defer park_data.deinit();
    const s = &park_data.sim;
    const at = s.visits.parties.items.len;
    const guests = try stageSpeakers(s);
    const species = @import("../dinosaurs/hatch.zig").speciesIndex;
    const stego: u16 = @intCast(try species(s.catalog.?.data(), "stegosaurus"));
    const ed: u16 = @intCast(try species(s.catalog.?.data(), "edmontosaurus"));
    for (guests, speakers, 0..) |handle, speaker, i| {
        const e = s.population.?.registry.get(handle).?;
        e.visible = true;
        defer e.visible = false;
        const p = &s.visits.parties.items[at + i / 4];
        const member = i % 4;
        const m = &p.members[member];
        const row = m.row(&s.visitors);
        const interaction = @import("../player/interaction.zig");
        var event = @import("../simulation/events.zig").Event{ .tick = s.time.tick, .kind = .owner };
        try interaction.apply(s, 0, &event);
        try t.expectEqualStrings("guest_first", event.detail);
        try t.expectEqual(handle, event.subject.?);
        const first = index.reply(s, handle, 0, event.detail).?;
        try compareLine(first.first, "meet_owner", speaker.suffix, speaker);
        try compareLine(first.then.?, "hungry", speaker.suffix, speaker);
        var subtitle: [256]u8 = undefined;
        const greeting = first.subtitle(&subtitle);
        try includes(greeting, first.first.text);
        try includes(greeting, first.then.?.text);
        try interaction.apply(s, 0, &event);
        try t.expectEqualStrings("guest", event.detail);
        const second = index.reply(s, handle, 1, event.detail).?;
        try t.expectEqual(null, second.then);
        try compareLine(second.first, "hungry", speaker.next, speaker);
        row[g.HUNGER] = 0;
        try compareLine(index.talk(s, handle, 1, false).?, "thirsty", speaker.next, speaker);
        row[g.THIRST] = 0;
        const history = &s.visits.glances;
        const bit = @as(u8, 1) << @intCast(member);
        _ = try history.credit(s.allocator, p, stego, 5, bit);
        try t.expectEqual(null, history.favorite(p, member));
        _ = try history.credit(s.allocator, p, stego, 1, bit);
        _ = try history.credit(s.allocator, p, ed, 6, bit);
        try t.expectEqual(stego, history.favorite(p, member).?);
        _ = try history.credit(s.allocator, p, ed, 1, bit);
        try t.expectEqual(ed, history.favorite(p, member).?);
        m.mood.feedback = @backingInt(Thought.dinosaurs);
        try compareLine(index.talk(s, handle, 0, false).?, "saw_edmontosaurus", speaker.suffix, speaker);
    }
}

test "research-story a seated driver keeps a name and a separate drive key before takeover" {
    const speech = @import("speech.zig");
    const interaction = @import("../player/interaction.zig");
    const ride = @import("../player/owner_ride.zig");
    var p = try @import("../../tests/open_operate_test.zig").operations();
    defer p.deinit();
    const s = &p.sim;
    const actor = for (s.ops.actors.items) |*a| {
        if (a.duty.post.role == .maintenance) break a;
    } else return error.MissingMaintenance;
    const h = actor.duty.person;
    const e = s.population.?.registry.get(h).?;
    const pos = park.world.get().map.cellCenter(50, 28);
    actor.crew = .{};
    e.visible = true;
    e.x = pos.x;
    e.y = pos.y;
    e.z = pos.z;
    s.owner = .{ .mode = .foot, .x = e.x, .y = e.y, .z = e.z + 1.3 };
    const target = interaction.target(s).?;
    try t.expectEqual(.drive, target.kind);
    try t.expectEqual(h, target.h.?);
    const who = speech.speakerName(s, h).?;
    try t.expectEqualStrings(who.first, target.person.?.first);
    try t.expectEqualStrings(who.last, target.person.?.last);
    var buf: [256]u8 = undefined;
    const prompt = target.promptKeys(&buf, "Use", "Take");
    try includes(prompt, "Use  Talk to");
    try includes(prompt, "Take  Drive");
    try includes(prompt, who.first);
    try includes(prompt, who.last);
    var event = @import("../simulation/events.zig").Event{ .tick = s.time.tick, .kind = .owner };
    for ([_]Text{ "crew_fresh", "crew_talk" }) |detail| {
        try interaction.apply(s, 0, &event);
        try t.expectEqual(.foot, s.owner.mode);
        try t.expectEqual(h, event.subject.?);
        try t.expectEqualStrings(detail, event.detail);
    }
    try ride.use(s, true, &event);
    try t.expectEqual(.drive, s.owner.mode);
    try t.expectEqual(h, s.owner.vehicle.?);
}
