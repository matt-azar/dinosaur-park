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

test "staff response: encouragement refreshes one worker without stacking or changing a second crew" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const effort = @import("staff_effort.zig");
    var first = s.ops.at(26, 0).?.duty;
    var second = s.ops.at(27, 0).?.duty;
    const start = s.time.tick;
    const end = start + 250 * hz;
    first.phase = .working;
    second.phase = .working;
    first.until = end;
    second.until = end;
    const refresh = start + 55 * hz;
    s.owner.encourage(first.person, start);
    while (s.time.tick < refresh + 120 * hz) : (s.time.tick += 1) {
        const now = s.time.tick;
        if (now == refresh) {
            try equal(65, effort.remaining(s, first.person));
            s.owner.encourage(first.person, now);
        }
        const expires = if (now >= refresh) refresh + 120 * hz else start + 120 * hz;
        try equal((expires - now + hz - 1) / hz, effort.remaining(s, first.person));
        try equal(0, effort.remaining(s, second.person));
        try t.expectApproxEqAbs(1.3 * clock.TICK, effort.tick(s, first.person), 1e-10);
        try equal(clock.TICK, effort.tick(s, second.person));
        effort.work(s, &first);
        effort.work(s, &second);
    }
    try equal(0, effort.remaining(s, first.person));
    try equal(clock.TICK, effort.tick(s, first.person));
    try equal(end, second.until);
    try expect(@abs(10 * @as(i64, @intCast(end - first.until)) - 3 * 175 * @as(i64, hz)) < 10);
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
