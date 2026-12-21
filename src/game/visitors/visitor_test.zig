const std = @import("std");
const t = std.testing;
const park = @import("park");
const g = park.guests;
const catalog = @import("../../integration/catalog.zig");
const sim = @import("../simulation/simulation.zig");
const command = @import("../simulation/command.zig");
const capture = @import("../../saves/format.zig").Capture;
const people = @import("visitor_people.zig");
const records = @import("visitor_records.zig");
const decisions = @import("visitor_decisions.zig");
const service = @import("visitor_service.zig");
const HZ = @import("../../integration/clock.zig").HZ;

const Fixture = struct {
    bytes: []u8,
    s: sim.Simulation,

    fn init() !Fixture {
        errdefer park.world.shutdown();
        var data = try catalog.Catalog.defaults(t.allocator);
        defer data.deinit();
        const island = try @import("../../world/island.zig").create(t.allocator, &data, 12345, 128);
        errdefer t.allocator.free(island.bytes);
        var s = try sim.Simulation.init(try capture.parse(island.bytes), t.allocator);
        errdefer s.deinit();
        try command.load(&s, @import("content").file("examples/open.json"));
        while (s.time.tick < 959) try s.step();
        try t.expect(s.buildings.open);
        try t.expectEqual(0, s.visits.count());
        s.visits.stats.credit = 100;
        try s.step();
        try t.expect(s.visits.parties.items.len >= 2);
        try t.expect(s.visits.parties.items[0].size >= 2);
        return .{ .bytes = island.bytes, .s = s };
    }

    fn deinit(self: *Fixture) void {
        self.s.deinit();
        park.world.shutdown();
        t.allocator.free(self.bytes);
    }

    fn check(self: *Fixture) !void {
        const s = &self.s;
        const bytes = try s.checkpoint(t.allocator);
        defer t.allocator.free(bytes);
        const input = try capture.parse(bytes);
        var restored = try self.recover(input.visits);
        defer restored.deinit(t.allocator);
        var second = std.Io.Writer.Allocating.init(t.allocator);
        defer second.deinit();
        try restored.writeState(&second.writer);
        try t.expectEqualSlices(u8, input.visits, second.written());
    }

    fn recover(self: *Fixture, bytes: []const u8) !records.Visits {
        const s = &self.s;
        return records.Visits.restore(t.allocator, bytes, &s.population.?.registry, &s.visitors, &s.buildings, &s.economy.?, s.catalog.?.data(), s.time.tick, s.input.graph_version);
    }

    fn invalid(self: *Fixture, expected: anyerror) !void {
        const s = &self.s;
        const bytes = try s.checkpoint(t.allocator);
        defer t.allocator.free(bytes);
        try t.expectError(expected, self.recover((try capture.parse(bytes)).visits));
    }

    fn firstOnly(self: *Fixture) !void {
        const s = &self.s;
        while (s.visits.parties.items.len > 1) try s.submit(.{ .remove = s.visits.parties.items[1].leader() });
        s.visits.stats.credit = 0;
    }
};

fn moveTo(s: *sim.Simulation, p: *records.Party, at: i32) !void {
    const m = &park.world.get().map;
    const pos = m.cellCenter(@mod(at, m.n), @divTrunc(at, m.n));
    for (p.people()) |mbr| {
        const r = mbr.row(&s.visitors);
        r[g.SX] = pos.x;
        r[g.SY] = pos.y;
        r[g.SZ] = pos.z;
    }
    try s.population.?.sync(&s.visitors);
}

test "paid meals finish once on schedule, relocation or demolition" {
    const lots = @import("../buildings/construction.zig");
    const policy = enum { wait, move, remove };
    for ([_]policy{ .wait, .move, .remove }) |change| {
        var f = try Fixture.init();
        defer f.deinit();
        try f.firstOnly();
        const s = &f.s;
        const p = &s.visits.parties.items[0];
        const cost = s.economy.?.prices.price(s.catalog.?.data(), s.buildings.get(6).?.kind);
        const before = s.economy.?.cash;
        const cash = p.purse;
        for (p.people()) |m| m.row(&s.visitors)[g.HUNGER] = 0.85;
        try decisions.prepare(s);
        const goal = decisions.choose(s, p).?;
        try t.expectEqual(6, goal.lot);
        try t.expectEqual(.hunger, goal.service);
        try moveTo(s, p, goal.cell);
        p.goal = goal;
        try service.arrived(s, p);
        try s.step();
        try t.expectEqual(.serving, p.phase);
        const total = cost * p.size;
        try t.expectEqual(total, s.visits.stats.spent);
        try t.expectEqual(cash - total, p.purse);
        try t.expectEqual(before + total, s.economy.?.cash);
        const to = lots.Move{ .id = 6, .x = 62, .z = 17, .rotation = 1 };
        try t.expectError(error.BuildingSiteBlocked, s.submit(.{ .relocate = .{ .id = 6, .x = 54, .z = 26 } }));
        try lots.checkRemoval(s, 6);
        try lots.planMove(s, to, false);
        try t.expectEqual(.serving, p.phase);
        try t.expectEqual(before + total, s.economy.?.cash);
        try f.check();
        const when = p.due;
        switch (change) {
            .wait => while (s.time.tick < when) try s.step(),
            .move => try s.submit(.{ .relocate = to }),
            .remove => try s.submit(.{ .demolish = 6 }),
        }
        if (change != .wait) {
            try t.expectEqual(.choosing, p.phase);
            try t.expectEqual(0, p.served);
            try t.expectEqual(cash - total, p.purse);
            try t.expectEqual(total, s.visits.stats.spent);
            try f.check();
        }
        for (p.people()) |m| {
            try t.expectEqual(0, m.row(&s.visitors)[g.HUNGER]);
            try t.expect(m.mood.used(.hunger) and m.row(&s.visitors)[g.LITTER] > 0);
        }
        try t.expectEqual(1, s.visits.stats.purchases);
        if (change != .remove) try s.submit(.{ .demolish = 6 });
        try t.expectEqual(0, s.visits.venues.items.len);
        try f.check();
    }
}

test "queue order, price refusal and patience leave a party's remaining money untouched" {
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    try s.submit(.{ .price = .{ .key = "food_stand", .value = 48 } });
    try decisions.prepare(s);
    const at = s.visits.loads.items[s.buildings.index(6).?].door;
    for (s.visits.parties.items[0..2]) |*p| {
        try moveTo(s, p, at);
        p.goal = .{ .lot = 6, .cell = at, .service = .hunger };
        try service.arrived(s, p);
    }
    const a = &s.visits.parties.items[0];
    const b = &s.visits.parties.items[1];
    const cash = s.economy.?.cash;
    b.queued -= 1;
    try s.step();
    try t.expectEqual(.queuing, a.phase);
    try t.expectEqual(.choosing, b.phase);
    try t.expectEqual(1, s.visits.stats.refusals);
    try t.expectEqual(b.budget, b.purse);
    try t.expect(b.members[0].mood.refused != 0);
    a.due = s.time.tick + 1;
    try s.step();
    try t.expectEqual(1, s.visits.stats.timed_out);
    try t.expectEqual(cash, s.economy.?.cash);
    try t.expectEqual(0, s.visits.stats.spent);
    try f.check();
}

test "removing the leader promotes a real follower, preserves the purse and rejects stale handles" {
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    const p = &s.visits.parties.items[0];
    const h = p.leader();
    const next = p.members[1].handle;
    const cash = p.purse;
    const count = s.visits.count();
    for (0..20) |_| try s.step();
    try s.submit(.{ .remove = h });
    try t.expectError(error.StaleHandle, s.submit(.{ .remove = h }));
    try t.expect(p.leader().eql(next));
    try t.expectEqual(-1, p.members[0].row(&s.visitors)[g.LEADER]);
    try t.expect(s.population.?.registry.get(next).?.leader == null);
    try t.expectEqual(cash, p.purse);
    try t.expectEqual(count - 1, s.visits.count());
    try f.check();
    try s.step();
    try t.expect(p.revision == s.input.graph_version);
    try f.check();
}

test "open-operate a severed exit checks all routes and releases the whole party on the same step" {
    for ([_]bool{ true, false }) |restore_path| {
        var f = try Fixture.init();
        defer f.deinit();
        try f.firstOnly();
        const s = &f.s;
        const p = &s.visits.parties.items[0];
        const admitted = s.visits.stats.admissions;
        const n = p.size;
        try moveTo(s, p, 28 * 128 + 64);
        try s.submit(.{ .open = false });
        try s.step();
        try t.expectEqual(.leaving, p.phase);
        try s.submit(.{ .edit = &.{.{ .tool = .remove_path, .x = 64, .z = 17 }} });
        const reviews = s.visits.feedback.count;
        if (restore_path) {
            try s.submit(.{ .edit = &.{.{ .tool = .path, .x = 64, .z = 17 }} });
        }
        try s.step();
        if (restore_path) {
            try t.expectEqual(.leaving, p.phase);
        } else {
            try t.expectEqual(0, s.visits.count());
            try t.expectEqual(0, s.visits.rooms());
            try t.expectEqual(@min(100, @as(u16, reviews) + n), s.visits.feedback.count);
        }
        try f.check();
        for (0..90 * HZ) |_| try s.step();
        try t.expectEqual(0, s.visits.count());
        try t.expectEqual(0, s.population.?.registry.count(.guest));
        try t.expectEqual(admitted, s.visits.stats.departures);
        try t.expectEqual(if (restore_path) @as(u8, 0) else n, s.visits.stats.escorted);
        try f.check();
    }
}

test "an urgent family detour resumes the original service at its new door" {
    var f = try Fixture.init();
    defer f.deinit();
    try f.firstOnly();
    const s = &f.s;
    const p = &s.visits.parties.items[0];
    try decisions.prepare(s);
    const at = s.visits.loads.items[s.buildings.index(6).?].door;
    p.goal = .{ .lot = 6, .cell = at, .service = .hunger };
    p.members[1].row(&s.visitors)[g.BLADDER] = 0.97;
    const stop = (try decisions.detour(s, p)).?;
    try t.expectEqual(.bladder, stop.service);
    p.interrupted = p.goal;
    p.goal = stop;
    try s.submit(.{ .relocate = .{ .id = 6, .x = 62, .z = 17, .rotation = 1 } });
    try moveTo(s, p, stop.cell);
    try decisions.prepare(s);
    try service.arrived(s, p);
    try s.step();
    try t.expectEqual(.serving, p.phase);
    try f.check();
    const end = p.due;
    while (s.time.tick <= end) try s.step();
    try t.expectEqual(.walking, p.phase);
    try t.expectEqual(6, p.goal.lot);
    try t.expect(p.goal.cell != at);
    try t.expectEqual(.hunger, p.goal.service);
    try t.expectEqual(1, s.visits.stats.resumed);
    try t.expect(p.members[1].row(&s.visitors)[g.BLADDER] < 0.1);
    try f.check();
}

test "guest checkpoints reject forged receipts, links, purses, rooms and duplicate people" {
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    const p = &s.visits.parties.items[0];
    const original = p.*;
    try f.check();
    try t.expectError(error.MissingGuestDecisions, f.recover(&.{}));
    s.visits.stats.tickets += 1;
    try f.invalid(error.InconsistentVisitTotals);
    s.visits.stats.tickets -= 1;
    p.purse = p.budget + 1;
    try f.invalid(error.InvalidVisit);
    p.* = original;
    p.members[1].handle = p.leader();
    try f.invalid(error.InvalidPartyMember);
    p.* = original;
    p.members[0].handle.generation += 1;
    try f.invalid(error.InvalidPartyMember);
    p.* = original;
    p.lodging = 4;
    try f.invalid(error.InvalidLodging);
    p.* = original;
    p.goal = .{ .lot = 8, .cell = 100, .service = .museum };
    try f.invalid(error.InvalidVisitPlan);
    p.* = original;
    p.members[0].spent = 1;
    try f.invalid(error.InvalidPartyBudget);
    p.* = original;
    const bytes = try s.checkpoint(t.allocator);
    defer t.allocator.free(bytes);
    const body = (try capture.parse(bytes)).visits;
    try t.expectError(error.EndOfStream, f.recover(body[0 .. body.len - 1]));
}

test "a storm changes demand, shelter choice and exposure without charging for refuge" {
    var f = try Fixture.init();
    defer f.deinit();
    try f.firstOnly();
    const s = &f.s;
    const p = &s.visits.parties.items[0];
    try s.submit(.{ .build = .{ .type = "shelter", .x = 50, .z = 26 } });
    const id = s.buildings.next_id - 1;
    while (s.time.tick < s.buildings.get(id).?.ready) try s.step();
    try decisions.prepare(s);
    const door = s.visits.loads.items[s.buildings.index(id).?].door;
    try t.expect(door >= 0);
    try moveTo(s, p, p.entrance);
    for (p.people()) |member| {
        const r = member.row(&s.visitors);
        r[g.HUNGER] = 0;
        r[g.THIRST] = 0;
        r[g.BLADDER] = 0;
        r[g.ENERGY] = 0.65;
    }
    const e = &s.visits.exposure;
    var state = @import("../../world/weather.zig").at(12345, 2040 * HZ, 0, 480 * HZ);
    try t.expectEqual(0.55, state.arrivalFactor());
    state.severe = true;
    try t.expectEqual(0.30, state.arrivalFactor());
    try e.prepare(s, state);
    const index = p.leader().index;
    const row = p.members[0].row(&s.visitors);
    try t.expect(!e.covered(row));
    const cash = s.economy.?.cash;
    const purse = p.purse;
    p.goal = decisions.choose(s, p).?;
    try t.expectEqual(id, p.goal.lot);
    try t.expectEqual(.shelter, p.goal.service);
    for (0..20) |_| e.think(s, p);
    try t.expect(g.int(row[g.FLAGS]) & g.HURRY != 0);
    try t.expectEqual(15, e.soaked(index));
    people.rate(s, p);
    try t.expectEqualStrings("storm", p.members[0].mood.primary());
    try f.check();
    try moveTo(s, p, door);
    try t.expect(e.covered(row));
    // Guests wait out the storm inside the shelter's room, free of charge.
    try service.arrived(s, p);
    try t.expectEqual(.queuing, p.phase);
    try decisions.prepare(s);
    try service.serve(s, p, 0);
    try t.expectEqual(.serving, p.phase);
    try t.expectEqual(s.time.tick + 10 * HZ, p.due);
    try t.expect(p.served & 1 != 0);
    service.finish(s, p);
    try t.expectApproxEqAbs(0.8, row[g.ENERGY], 0.00001);
    e.clear(index);
    e.think(s, p);
    try t.expectEqual(0, e.soaked(index));
    state.rain = 0.45;
    try t.expectEqual(1, state.arrivalFactor());
    try e.prepare(s, state);
    e.think(s, p);
    try t.expectEqual(0, g.int(row[g.FLAGS]) & g.HURRY);
    try t.expectEqual(cash, s.economy.?.cash);
    try t.expectEqual(purse, p.purse);
    try f.check();
}

test "campaign debits, half-day ramp, stop, mascot and launch survive a restart" {
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    const m = &s.visits.market;
    const market = @import("../economy/marketing.zig");
    const now = s.time.tick;
    const day = @import("../economy/economy.zig").dayTicks(s.catalog.?.data());
    const initial = s.economy.?.cash;
    const buy: market.Request = .{ .campaign = .{ .audience = .families, .days = 3 } };
    try t.expectError(error.InvalidCampaignDuration, market.quote(s, .{ .campaign = .{ .audience = .thrill, .days = 2 } }));
    try t.expectError(error.NoCampaign, market.quote(s, .{ .stop = .families }));
    _ = try market.apply(s, buy, 0);
    try t.expectError(error.CampaignRunning, market.quote(s, buy));
    try t.expectEqual(initial - 1500, s.economy.?.cash);
    try t.expectEqual(0, m.strength(.families, now, day));
    try t.expectEqual(0.5, m.strength(.families, now + day / 4, day));
    try t.expectEqual(1, m.strength(.families, now + day / 2, day));
    try t.expectEqual(0, m.strength(.families, now + day * 6, day));
    _ = try market.apply(s, .{ .mascot = "edmontosaurus" }, 0);
    try t.expectError(error.AlreadyMascot, market.quote(s, .{ .mascot = "edmontosaurus" }));
    const launch: market.Request = .{ .launch = .{ .kind = .building, .key = "viewing_tower" } };
    _ = try market.apply(s, launch, 0);
    try t.expectError(error.LaunchPending, market.quote(s, launch));
    try t.expectEqual(@as(u64, 15000), s.economy.?.lifetime.get(.marketing));
    try f.check();
    _ = try market.apply(s, .{ .stop = .families }, 0);
    try t.expect(!m.running(.families, now));
    try t.expectEqual(initial - 15000, s.economy.?.cash);
    try f.check();
    m.reputation = 101;
    try f.invalid(error.InvalidReputation);
}

test "guest notes leave with their owners and the latest fifty set the rating" {
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    const p = &s.visits.parties.items[0];
    const guest = p.members[1].handle;
    people.incident(s, guest, .robbed);
    people.rate(s, p);
    try f.check();
    try s.submit(.{ .remove = guest });
    const feed = &s.visits.feedback;
    try t.expectEqual(1, feed.count);
    try t.expectEqual(1, feed.summary().said(.robbed));
    try t.expect(!feed.note(guest.index).saw(.robbed));
    try f.check();
    var person = p.members[0];
    for (0..101) |i| {
        person.rating = if (i < 51) 0.1 else 1;
        _ = feed.leave(&s.visits.glances, s.catalog.?.data(), p, &person, .{});
    }
    try t.expectEqual(1, feed.rating().?);
    try t.expectEqual(100, feed.summary().count);
    try t.expectEqual(50, feed.summary().stars[4]);
}

test "a holding pen keeps welfare but supplies no demand, mascot, sighting or show" {
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    const cards = &s.visits.exhibits;
    const map = &park.world.get().map;
    const herd = &s.population.?.herd;
    const data = s.catalog.?.data();
    const sp_index = herd.plans[0].wild.species;
    try t.expect(cards.animal(0).?.on_display);
    try t.expect(people.report(s).displayed > 0);
    try t.expect(@import("../economy/marketing.zig").onShow(s, sp_index));

    // Leave the enclosure and its occupied cells unchanged while comparing
    // the same card with every guest viewpoint removed.
    const original = try t.allocator.dupe(u8, map.flags);
    defer t.allocator.free(original);
    defer @memcpy(map.flags, original);
    for (map.flags) |*cell| cell.* &= ~park.map.PATH;
    for (s.buildings.rows.items) |*lot| {
        if (lot.definition(data).kind == .viewing) lot.broken = true;
    }
    cards.revision +%= 1;
    // The hover forecast can see a paused edit. It must not replace the
    // published score or the guest sightings that the next tick will use.
    const last = cards.measured_at;
    try t.expectEqual(0, people.report(s).displayed);
    try t.expect(!@import("exhibits.zig").previewAnimal(s, 0).?.on_display);
    try t.expectEqual(last, cards.measured_at);
    try t.expect(cards.animal(0).?.on_display);
    try cards.update(s);
    const c = cards.animal(0).?;
    try t.expect(!c.on_display and c.welfare > 0 and c.draw() == 0);
    try t.expectEqual(0, cards.shows.items.len);
    try t.expectEqual(0, people.report(s).displayed);
    try t.expect(!@import("../economy/marketing.zig").onShow(s, sp_index));
    const p = &s.visits.parties.items[0];
    try t.expect(decisions.sight(s, p, @intCast(map.index(64, 28)), 0) == null);
}

test "visible kill reactions differ by taste and a closed sight line gives none" {
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    const p = &s.visits.parties.items[0];
    const map = &park.world.get().map;
    const c: i32 = @intCast(map.index(64, 28));
    try moveTo(s, p, c);
    p.members[0].taste = .thrill;
    p.members[1].taste = .family;
    p.members[1].mood.excitement = 0.4;
    const w = &s.population.?.herd.plans[0].wild;
    w.killed_tick = s.time.tick;
    const where = map.cellCenter(64, 31);
    w.kill_x = where.x;
    w.kill_z = where.z;
    const card = &s.visits.exhibits.cards.items[0];
    card.on_display = false;
    @import("visitor_viewing.zig").witness(s);
    try t.expectEqual(0, p.members[0].mood.excitement);
    try t.expectEqual(0.4, p.members[1].mood.excitement);
    card.on_display = true;
    @import("visitor_viewing.zig").witness(s);
    try t.expectEqual(0.2, p.members[0].mood.excitement);
    try t.expectApproxEqAbs(0.15, p.members[1].mood.excitement, 1e-12);
    try t.expect(s.visits.feedback.note(p.members[1].handle.index).upset);
    try f.check();
}

test "one death supplies four safety reviews and a single ticket" {
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    const guest = s.visits.parties.items[0].members[0];
    people.incident(s, guest.handle, .death);
    try s.submit(.{ .remove = guest.handle });
    const recent = s.visits.feedback.summary();
    try t.expectEqual(4, recent.count);
    try t.expectEqual(4, recent.said(.death));
    try t.expectEqual(1, recent.persons());
    try t.expectEqual(1, s.visits.stats.departures);
    try t.expectEqual(guest.ticket, recent.visitor_spend + recent.local_spend);
    try f.check();
}

test "unfunded campaign warns once at dawn and fades without a second charge" {
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    const market = @import("../economy/marketing.zig");
    const day = @import("../economy/economy.zig").dayTicks(s.catalog.?.data());
    _ = try market.apply(s, .{ .campaign = .{ .audience = .families, .days = 3 } }, 0);
    const paid = s.economy.?.lifetime.get(.marketing);
    s.time.tick = day;
    s.economy.?.day = 2;
    s.economy.?.cash = 1499;
    s.events.log.clear();
    try market.advance(s);
    try t.expect(!s.visits.market.running(.families, day));
    try t.expectEqual(1, s.visits.market.strength(.families, day, day));
    try t.expectEqual(0, s.visits.market.strength(.families, 4 * day, day));
    try t.expectEqual(paid, s.economy.?.lifetime.get(.marketing));
    try t.expectEqual(1499, s.economy.?.cash);
    const log = &s.events.log;
    var warnings: usize = 0;
    for (1..log.count() + 1) |serial| {
        const entry = log.find(serial).?;
        if (entry.kind != .campaign_ended) continue;
        try t.expectEqual(.warning, entry.display().level);
        try t.expectEqual(1500, entry.value);
        try t.expectEqualStrings("families", entry.detail());
        warnings += 1;
    }
    try t.expectEqual(1, warnings);
}

test "the prompt names the guest under the cursor, including a party follower" {
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    const party = &s.visits.parties.items[0];
    const member = &party.members[1];
    const h = member.handle;
    const reg = &s.population.?.registry;
    const e = reg.get(h).?;
    const pos = park.world.get().map.cellCenter(64, 64);
    e.x = pos.x;
    e.z = pos.y;
    e.visible = true;
    s.owner = .{ .mode = .foot, .x = e.x, .z = e.z, .y = e.y };
    const interaction = @import("../player/interaction.zig");
    const who = @import("../simulation/people_names.zig").guest(s, party, member);
    var expected: [112]u8 = undefined;
    var buf: [112]u8 = undefined;
    const target = interaction.target(s).?;
    try t.expectEqual(.guest, target.kind);
    try t.expectEqualStrings(try std.fmt.bufPrint(&expected, "R   Talk to {s} {s}", .{ who.first, who.last }), target.promptKeys(&buf, "R", "E"));
    var event = @import("../simulation/events.zig").Event{ .tick = s.time.tick, .kind = .owner };
    try interaction.apply(s, 0, &event);
    try t.expect(event.subject.?.eql(h));
    try t.expectEqualStrings("guest_first", event.detail);
}

fn comfortable(s: *sim.Simulation, p: *records.Party) void {
    for (p.people()) |guest| {
        const row = guest.row(&s.visitors);
        row[g.HUNGER] = 0;
        row[g.THIRST] = 0;
        row[g.BLADDER] = 0;
        row[g.ENERGY] = 1;
    }
}

test "open-operate a comfortable leader serves each urgent need of a companion" {
    var f = try Fixture.init();
    defer f.deinit();
    try f.firstOnly();
    const s = &f.s;
    const p = &s.visits.parties.items[0];
    for ([_]usize{ g.HUNGER, g.THIRST, g.BLADDER, g.ENERGY }, [_]catalog.Service{ .hunger, .thirst, .bladder, .rest }) |field, what| {
        comfortable(s, p);
        const row = p.members[1].row(&s.visitors);
        row[field] = if (field == g.ENERGY) 0.2 else 0.9;
        try decisions.prepare(s);
        const goal = decisions.choose(s, p) orelse return error.NoUrgentService;
        try t.expectEqual(what, goal.service);
        try moveTo(s, p, goal.cell);
        p.goal = goal;
        try service.arrived(s, p);
        try decisions.prepare(s);
        try service.serve(s, p, 0);
        try t.expectEqual(.serving, p.phase);
        try t.expect(p.served & 2 != 0);
        service.finish(s, p);
        try t.expectEqual(if (field == g.ENERGY) @as(f64, 0.7) else 0, row[field]);
        try t.expectEqual(if (field == g.ENERGY) @as(f64, 1) else 0, p.members[0].row(&s.visitors)[field]);
    }
}

test "open-operate a walking family stops for a show and urgent needs or crowds override it" {
    var f = try Fixture.init();
    defer f.deinit();
    try f.firstOnly();
    const s = &f.s;
    const p = &s.visits.parties.items[0];
    const shows = @import("visitor_shows.zig");
    const m = &park.world.get().map;
    const at: i32 = @intCast(m.index(64, 28));
    try moveTo(s, p, at);
    comfortable(s, p);
    s.time.tick += 2 * HZ - (s.time.tick + p.id) % (2 * HZ);
    p.phase = .walking;
    p.goal = .{ .cell = at, .service = .view };
    const herd = &s.population.?.herd;
    const d = herd.kernel.dinoRow(0);
    const center = m.cellCenter(64, 31);
    d.x = center.x;
    d.y = center.y;
    d.z = center.z;
    d.state = park.animals.DS.DS_HUNT;
    try decisions.prepare(s);
    const cards = &s.visits.exhibits;
    cards.shows.clearRetainingCapacity();
    try cards.shows.append(s.allocator, 0);
    @memset(s.visits.outings.crowd.items, 29);
    try t.expectEqual(null, shows.diversion(s, p));
    @memset(s.visits.outings.crowd.items, 0);
    const row = p.members[1].row(&s.visitors);
    row[g.THIRST] = 0.63;
    try t.expectEqual(null, shows.diversion(s, p));
    row[g.THIRST] = 0.62;
    p.goal = shows.diversion(s, p) orelse return error.MissingShow;
    try moveTo(s, p, p.goal.cell);
    const delay = shows.begin(s, p).?;
    try t.expect(delay >= 10 * HZ and delay <= 16 * HZ);
    p.phase = .serving;
    s.time.tick += delay;
    p.due = s.time.tick;
    shows.extend(s, p);
    try t.expectEqual(s.time.tick + 3 * HZ, p.due);
    s.time.tick = p.due;
    row[g.ENERGY] = 0.2;
    shows.extend(s, p);
    try t.expectEqual(s.time.tick, p.due);
    row[g.ENERGY] = 1;
    s.visits.exposure.rain = 1;
    shows.extend(s, p);
    try t.expectEqual(s.time.tick, p.due);
    s.visits.exposure.rain = 0;
    const stop = s.visits.feedback.note(p.leader().index).show.?.until;
    while (s.time.tick < stop) {
        shows.extend(s, p);
        try t.expect(p.due > s.time.tick and p.due <= stop);
        s.time.tick = p.due;
    }
    shows.extend(s, p);
    try t.expectEqual(stop, p.due);
}

test "open-operate moving a counter clears both waiting parties without a sale" {
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    try decisions.prepare(s);
    const i = s.buildings.index(6).?;
    const old = s.visits.loads.items[i].door;
    const before = s.visits.stats.spent;
    for (s.visits.parties.items[0..2]) |*p| {
        try moveTo(s, p, old);
        p.goal = .{ .cell = old, .lot = 6, .service = .hunger };
        try service.arrived(s, p);
    }
    try decisions.prepare(s);
    try t.expectEqual(0, s.visits.loads.items[i].first.?);
    try t.expect(s.visits.loads.items[i].waiting >= 3);
    try s.submit(.{ .relocate = .{ .id = 6, .x = 62, .z = 17, .rotation = 1 } });
    try s.step();
    try decisions.prepare(s);
    try t.expectEqual(before, s.visits.stats.spent);
    try t.expectEqual(0, s.visits.loads.items[i].waiting);
    try t.expectEqual(null, s.visits.loads.items[i].first);
    for (s.visits.parties.items[0..2]) |*p| try t.expect(p.phase != .queuing or p.goal.cell != old);
    try f.check();
}

test "open-operate all four tastes keep distinct verdicts and witness reactions through the exit interview" {
    const mood = @import("visitor_mood.zig");
    const viewing = @import("visitor_viewing.zig");
    const arrivals = @import("visitor_arrivals.zig");
    const tastes = [_]arrivals.Taste{ .thrill, .nature, .family, .learner };
    const setup = @import("../../tests/open_operate_test.zig");
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    const map = &park.world.get().map;
    const feedback = &s.visits.feedback;
    for ([_]bool{ false, true }) |met| {
        try setup.admitFamily(s);
        const group = &s.visits.parties.items[s.visits.parties.items.len - 1];
        try moveTo(s, group, @intCast(map.index(64, 28)));
        for (group.people(), tastes) |*member, taste| {
            member.taste = taste;
            member.mood.excitement = 0.25;
        }
        const w = &s.population.?.herd.plans[0].wild;
        w.killed_tick = s.time.tick;
        const site = map.cellCenter(64, 35);
        w.kill_x = site.x;
        w.kill_z = site.z;
        // Put a real opaque line between the path and the kill, not just a
        // closed exhibit. A later visitor at the same rail can see it.
        if (!met) {
            for (31..34) |z| map.tree[z * 128 + 64] = 1;
            viewing.witness(s);
            for (31..34) |z| map.tree[z * 128 + 64] = 0;
            for (group.people()) |member| try t.expectEqual(0.25, member.mood.excitement);
        } else {
            viewing.witness(s);
            try t.expectApproxEqAbs(0.45, group.members[0].mood.excitement, 1e-6);
            try t.expectEqual(0, group.members[1].mood.excitement);
            try t.expectEqual(0, group.members[2].mood.excitement);
            try t.expect(group.members[3].mood.excitement > 0.25);
            const herb = try @import("../dinosaurs/hatch.zig").speciesIndex(s.catalog.?.data(), "edmontosaurus");
            _ = try s.visits.glances.credit(s.allocator, group, @intCast(herb), 6, 2);
            const nature = feedback.note(group.members[1].handle.index);
            try t.expect(!nature.satisfied(&s.visits.glances, s.catalog.?.data(), group, &group.members[1]));
            nature.scenery = 1;
            feedback.note(group.members[2].handle.index).play = 1;
            group.members[2].mood.service(.play);
            group.members[3].mood.service(.museum);
            for (group.people(), 0..) |*member, index| {
                const n = feedback.note(member.handle.index);
                const favorite = s.visits.glances.favorite(group, index);
                try t.expectEqual(index == 1, favorite != null);
                try t.expect(n.satisfied(&s.visits.glances, s.catalog.?.data(), group, member));
            }
        }
        try f.check();
        try people.depart(s, group, false);
        _ = s.visits.parties.pop();
        for (tastes, [_]mood.Thought{ .saw_kill, .kill_upset, .kill_upset, .saw_hunt }, 0..) |taste, reason, i| {
            const review = feedback.previous(3 - i);
            try t.expectEqual(taste, review.taste);
            try t.expectEqual(met, review.met);
            try t.expectEqual(met, review.parts.reasons & mood.flag(reason) != 0);
        }
        try f.check();
    }
}

test "open-operate sighting a few goats stays pleasant until a persistent nuisance and needs a fresh sighting to return" {
    const reaction = @import("visitor_mood.zig");
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    const group = &s.visits.parties.items[0];
    const observer = &group.members[0];
    const note = s.visits.feedback.note(observer.handle.index);
    const count = [_]usize{ 2, 7, 7, 7, 0, 0, 0, 0, 0, 0, 0, 0, 2 };
    const reason = [_]i8{ 1, 1, 1, -1, -1, -1, -1, -1, -1, -1, -1, 0, 1 };
    for (count, reason, 0..) |wild, want, index| {
        note.noticeWild(wild);
        const opinion = people.opinion(s, group, observer);
        try t.expectEqual(want > 0, note.saw(.saw_wild));
        try t.expectEqual(want < 0, note.saw(.wild_pests));
        try t.expectEqual(want > 0, opinion.parts.reasons & reaction.flag(.saw_wild) != 0);
        try t.expectEqual(want < 0, opinion.parts.reasons & reaction.flag(.wild_pests) != 0);
        if (index == 3 or index == 7 or index == 11) try f.check();
    }
    note.record(.wild_pests);
    try f.invalid(error.InvalidGuestMemory);
}

test {
    _ = @import("visitor_rides_test.zig");
}
