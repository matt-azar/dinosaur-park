//! Timed response boundaries under a known draw and simultaneous assignments.
const std = @import("std");
const t = std.testing;
const equal = t.expectEqual;
const expect = t.expect;
const park = @import("park");
const fixture = @import("operation_test.zig");
const security = @import("staff_security.zig");
const clock = @import("../../integration/clock.zig");
const hz = clock.HZ;

test "staff response: encouragement lasts until the end of the day for one worker without changing a second crew" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const effort = @import("staff_effort.zig");
    var first = s.ops.at(26, 0).?.duty;
    var second = s.ops.at(27, 0).?.duty;
    const start = s.time.tick;
    const day = @import("../economy/economy.zig").dayTicks(s.catalog.?.data());
    const expires = (start / day + 1) * day;
    try equal(expires, effort.dayEnd(s));
    const end = expires + day;
    first.phase = .working;
    second.phase = .working;
    first.until = end;
    second.until = end;
    const again = start + 55 * hz;
    s.owner.encourage(first.person, effort.dayEnd(s));
    while (s.time.tick < expires + 30 * hz) : (s.time.tick += 1) {
        const now = s.time.tick;
        // Talking again the same day neither extends nor stacks the boost.
        if (now == again) s.owner.encourage(first.person, effort.dayEnd(s));
        const left = if (now < expires) (expires - now + hz - 1) / hz else 0;
        try equal(left, effort.remaining(s, first.person));
        try equal(0, effort.remaining(s, second.person));
        try t.expectApproxEqAbs(if (now < expires) 1.3 * clock.TICK else clock.TICK, effort.tick(s, first.person), 1e-10);
        try equal(clock.TICK, effort.tick(s, second.person));
        effort.work(s, &first);
        effort.work(s, &second);
    }
    try equal(0, effort.remaining(s, first.person));
    try equal(end, second.until);
    const boosted: i64 = @intCast(expires - start);
    try expect(@abs(10 * @as(i64, @intCast(end - first.until)) - 3 * boosted) < 10);
}

test "staff response: theft at 69, 70 and 71 cells updates the guard tally, unread log and money exactly once" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const guard = s.buildings.get(26).?;
    const till = s.economy.?.cash;
    const log = &s.events.log;
    log.read();
    const before = log.total;
    for ([_]u16{ 69, 70, 71, 71 }, 0..) |distance, i| {
        var site = s.buildings.get(if (i % 2 == 0) 10 else 16).?;
        site.site.x = guard.site.x + distance;
        site.site.z = guard.site.z;
        try equal(i < 2, security.covers(guard, site, 70));
        try security.theft(s, site);
        try equal(before + i + 1, log.total);
        const entry = log.find(log.total).?;
        try equal(site.id, entry.value);
        if (i < 2) {
            try equal(.theft_prevented, entry.kind);
            try expect(entry.display().minor);
            try equal(0, log.unread);
            try equal(till, s.economy.?.cash);
        } else {
            try equal(.theft, entry.kind);
            try equal(.alert, entry.display().level);
            try expect(!entry.display().minor);
            try equal(i - 1, log.unread);
        }
    }
    try equal(2, s.ops.services.totals.prevented);
    try equal(2, s.ops.services.results.items[0].kept);
    try equal(2, s.ops.services.totals.thefts);
    try equal(6000, s.ops.services.totals.losses);
    try equal(till - 6000, s.economy.?.cash);
}

test "staff response: same incident draw at 39, 40 and 41 guests, lost after 45 seconds with only nearby witnesses" {
    const dispatch = @import("dispatch.zig");
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const h = try fixture.firstCouple(s);
    const companion = s.visits.parties.items[0].members[1].handle;
    try s.submit(.{ .staff = .{ .role = .security, .count = 0 } });
    s.buildings.open = true;
    const lot = s.buildings.get(12).?;
    const size = lot.size(s.catalog.?.data());
    const w = park.world.get();
    const cell = w.map.cellSize();
    const x = @as(f64, @floatFromInt(2 * lot.site.x + size[0])) * cell / 2;
    const z = @as(f64, @floatFromInt(2 * lot.site.z + size[1])) * cell / 2;
    for ([_]@TypeOf(h){ h, companion }, 0..) |who, i| {
        const e = s.population.?.registry.get(who).?;
        e.visible = true;
        e.x = x + if (i == 0) @as(f64, 23.9) else 24;
        e.z = z;
    }
    const saved_tick = w.tick;
    defer w.tick = saved_tick;
    const original = s.visits.stats.admissions;
    defer s.visits.stats.admissions = original;
    // Isolate the park-events decision, leaving the party and graph intact.
    for (0..50000) |_| {
        var draw = w.random(12, 0x7363656e65);
        if (draw.float() < 1 / (4 * s.catalog.?.data().settings.day_length)) break;
        w.tick += hz;
    } else return error.MissingIncidentSample;
    for ([_]u32{ 39, 40, 41 }) |attendance| {
        s.visits.stats.admissions = s.visits.stats.departures + attendance;
        try dispatch.update(s);
        // Repeating the decision at 41 cannot issue the same scene twice.
        try equal(@as(u32, @intFromBool(attendance >= 40)), s.ops.stats.incidents);
    }
    const id = for (s.ops.orders.items) |o| {
        if (o.work.task == .security and o.work.lot == 12) break o.id;
    } else return error.MissingScene;
    const deadline = s.ops.request(id).?.deadline;
    try equal(s.time.tick + 45 * hz, deadline);
    s.visits.stats.admissions = original;
    s.time.tick = deadline - 1;
    w.tick = s.time.tick;
    try dispatch.update(s);
    try equal(0, s.ops.stats.compensation);
    try expect(!s.visits.feedback.note(h.index).saw(.rowdy));
    s.time.tick += 1;
    w.tick = s.time.tick;
    try dispatch.update(s);
    try equal(1000, s.ops.stats.compensation);
    try expect(s.ops.request(id) == null);
    try expect(s.visits.feedback.note(h.index).saw(.rowdy));
    try expect(!s.visits.feedback.note(companion.index).saw(.rowdy));
}

test "staff response: a mechanic keeps the call through a blocked perimeter and resumes at the new entrance after reload" {
    const ops = @import("operations.zig");
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    try s.submit(.{ .dispatch = .{ .task = .repair, .lot = 6 } });
    const id = s.ops.orders.items[0].id;
    while (s.time.tick < 1700 and s.ops.request(id).?.worker == null) try s.step();
    const worker = s.ops.request(id).?.worker orelse return error.NoMechanic;
    while (s.time.tick < 2200 and s.ops.find(worker).?.crew.stage != .working) try s.step();
    try equal(.working, s.ops.find(worker).?.crew.stage);
    const first = s.ops.find(worker).?.duty.job.cell;
    // The two-tile front is the guest door. A mechanic can also walk to
    // any free exterior wall. Close those before the last front tile.
    try s.submit(.{ .edit = &.{
        .{ .tool = .fence, .x = 59, .z = 28 },
        .{ .tool = .fence, .x = 58, .z = 26, .length = 2 },
        .{ .tool = .fence, .x = 58, .z = 26, .length = 2, .axis = .z },
        .{ .tool = .fence, .x = 60, .z = 26, .length = 2, .axis = .z },
    } });
    try s.step();
    const alternate = s.ops.request(id).?.work.cell;
    try expect(alternate != first);
    try equal(.walking, s.ops.find(worker).?.crew.stage);
    try s.submit(.{ .edit = &.{.{ .tool = .fence, .x = 58, .z = 28 }} });
    const expired = s.ops.stats.expired;
    for (0..90) |_| {
        try s.step();
        const order = s.ops.request(id) orelse return error.LostRepair;
        try expect(order.worker == null and !order.helped);
        try equal(0, s.ops.stats.work_cost);
        try equal(0, s.ops.stats.repaired);
    }
    try ops.validate(s);
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    try fixture.resumePark(s, saved);
    try expect(s.ops.request(id).?.worker == null);
    try s.submit(.{ .edit = &.{.{ .tool = .remove_fence, .x = 58, .z = 28 }} });
    const limit = s.time.tick + 2400;
    var visited = false;
    while (s.time.tick < limit and s.ops.request(id) != null) {
        try s.step();
        const order = s.ops.request(id) orelse break;
        if (order.helped) {
            try equal(alternate, order.work.cell);
            const a = s.ops.find(order.worker.?).?;
            try equal(.working, a.crew.stage);
            visited = true;
        }
    }
    try expect(visited);
    try equal(1, s.ops.stats.repaired);
    try equal(100, s.ops.stats.work_cost);
    try equal(expired, s.ops.stats.expired);
    try ops.validate(s);
}

test "staff response: booked resort rooms displace pairs after lodge demolition, daily rent and commuting update once" {
    const economy = @import("../economy/economy.zig");
    const payroll = @import("../economy/economy_payroll.zig");
    const roster = @import("staff_roster.zig");
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const data = s.catalog.?.data();
    var lodge: u32 = 0;
    var hotel: u32 = 0;
    for (s.buildings.rows.items) |entry| {
        const b = entry.definition(data);
        if (b.rooms == 48) hotel = entry.id;
        if (b.beds == 12) lodge = entry.id;
    }
    try expect(lodge > 0 and hotel > 0);
    const people = @import("../visitors/visitor_people.zig");
    for (0..20) |_| {
        if (s.visits.parties.items.len >= 45) break;
        for (s.visits.parties.items) |*guest| guest.lodging = hotel;
        s.visits.stats.credit = 24;
        try people.arrivals(s);
    }
    try expect(s.visits.parties.items.len >= 45);
    // One room per visiting party. Set the bookings on real parties and
    // rebuild staff housing before computing each production statement.
    for (s.visits.parties.items, 0..) |*guest, i| guest.lodging = if (i < 45) hotel else 0;
    try roster.synchronize(s);
    const before = economy.projected(s);
    try equal(45, s.visits.rooms());
    try equal(12, before.lodged);
    try equal(3, before.rooms);
    try equal(6, before.hotel);
    try equal(240, before.rent);
    try equal(0, before.transport);
    try s.submit(.{ .demolish = lodge });
    const e = &s.economy.?;
    const rent = e.lifetime.get(.staff_rent);
    const transport = e.lifetime.get(.staff_transport);
    for (0..2) |day| {
        if (day == 1) {
            for (s.visits.parties.items[39..45]) |*guest| guest.lodging = 0;
            try roster.synchronize(s);
        }
        const bill = economy.projected(s);
        try equal(0, bill.lodged);
        try equal(0, bill.rent);
        try equal(18, bill.employees);
        try equal(@as(u32, if (day == 0) 6 else 18), bill.hotel);
        try equal(@as(u32, if (day == 0) 12 else 0), bill.commuters);
        try equal(@as(u64, if (day == 0) 12 * payroll.commute_cost else 0), bill.transport);
        try e.close(bill, s.visits.count(), &s.events, s.time.tick);
        try equal(rent, e.lifetime.get(.staff_rent));
        try equal(transport + 12 * payroll.commute_cost, e.lifetime.get(.staff_transport));
        try equal(0, e.today.get(.staff_transport));
    }
}
