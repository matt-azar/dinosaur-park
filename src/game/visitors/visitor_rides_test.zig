//! Paying groups remain together even when another guest owns the vehicle.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const g = park.guests;
const Sim = @import("../simulation/simulation.zig").Simulation;
const ref = @import("../../tests/open_operate_test.zig");
const arrival = @import("visitor_arrivals.zig");
const decisions = @import("visitor_decisions.zig");
const service = @import("visitor_service.zig");
const people = @import("visitor_people.zig");
const rides = @import("attractions.zig");
const mood = @import("visitor_mood.zig");
const HZ = @import("../../integration/clock.zig").HZ;

fn queue(s: *Sim, lot: u32, layout: u8, purse: u32) !u32 {
    const id = s.visits.stats.sequence + 1;
    var party = arrival.rollSelected(s.catalog.?.data(), &s.economy.?.prices, id, layout, .{});
    party.tourist = true;
    party.duration = 400 * HZ;
    party.purse = purse;
    try people.admit(s, &party, id);
    s.visits.stats.sequence = id;
    try decisions.prepare(s);
    const p = s.visits.party(id).?;
    const at = s.visits.loads.items[s.buildings.index(lot).?].door;
    try t.expect(at >= 0);
    const map = &park.world.get().map;
    const where = map.cellCenter(@mod(at, map.n), @divTrunc(at, map.n));
    for (p.people()) |m| {
        const row = m.row(&s.visitors);
        row[g.SX] = where.x;
        row[g.SY] = where.y;
        row[g.SZ] = where.z;
    }
    try s.population.?.sync(&s.visitors);
    p.goal = .{ .cell = at, .lot = lot, .service = if (s.ops.station(lot) == null) .view else .tour };
    try service.arrived(s, p);
    try decisions.prepare(s);
    try service.serve(s, p, s.visits.parties.items.len - 1);
    return id;
}

fn costs(s: *Sim, id: u32, fare: u32) !void {
    const p = s.visits.party(id).?;
    try t.expectEqual(p.budget - fare * p.size, p.purse);
    for (p.people()) |m| {
        try t.expectEqual(fare, m.spent);
        try t.expectEqual(fare, s.visits.purchases.at(m.handle.index).tours);
    }
}

test "open-operate a partial balloon waits for the second family and passes a short purse without skipping its timeout" {
    var f = try ref.operations();
    defer f.deinit();
    const s = &f.sim;
    const lot = try ref.lotOf(s, "balloon_field");
    const pad = rides.balloonPosition(s, lot).?;
    const start = s.time.tick;
    const short = try queue(s, lot, 2, 179);
    try t.expectEqual(.queuing, s.visits.party(short).?.phase);
    try t.expectEqual(start + 90 * HZ, s.visits.party(short).?.due);
    const first = try queue(s, lot, 0, 50000);
    try t.expectEqual(.riding, s.visits.party(first).?.phase);
    while (s.time.tick < start + 5 * HZ) try s.step();
    const second = try queue(s, lot, 1, 50000);
    try t.expectEqual(.riding, s.visits.party(second).?.phase);
    const plan = s.buildings.get(lot).?.flight.?;
    try t.expectEqual(start + 8 * HZ, plan.start);
    try t.expectEqual(plan.end, s.visits.party(first).?.due);
    try t.expectEqual(plan.end, s.visits.party(second).?.due);
    try t.expectEqual(360, s.economy.?.lifetime.get(.tours));
    try t.expect(rides.canBoard(s, lot));
    while (s.time.tick < plan.start) try s.step();
    try t.expect(!rides.canBoard(s, lot));
    try f.restart();
    while (s.time.tick < plan.start + 8) try s.step();
    const before = rides.balloonPosition(s, lot).?;
    try s.step();
    const after = rides.balloonPosition(s, lot).?;
    const shown = rides.balloonShown(s, lot, 0.5).?;
    try t.expectApproxEqAbs((before[0] + after[0]) * 0.5, shown[0], 0.0001);
    try t.expectApproxEqAbs((before[1] + after[1]) * 0.5, shown[1], 0.0001);
    try t.expectApproxEqAbs((before[2] + after[2]) * 0.5, shown[2], 0.0001);
    var ceiling: f64 = 0;
    var left: f64 = 0;
    var right: f64 = 0;
    var crossed: usize = 0;
    while (s.time.tick < plan.end) {
        const basket = rides.balloonPosition(s, lot).?;
        const x = basket[0] - pad[0] - plan.target[0];
        const z = basket[2] - pad[2] - plan.target[1];
        const height = basket[1] - pad[1];
        ceiling = @max(ceiling, height);
        if (height > 27.99 and @abs(@sqrt(x * x + z * z) - 16) < 0.05) {
            crossed += 1;
            left = @min(left, x);
            right = @max(right, x);
        }
        try s.step();
    }
    try t.expectApproxEqAbs(28, ceiling, 0.001);
    // Of the sixteen seconds circling, four ease out to the full radius.
    // The remaining twelve describe 3.375 radians, not a complete loop.
    try t.expect(crossed >= 179 and crossed <= 182);
    try t.expect(left < -15.9 and right > 6 and right < 7);
    try t.expect(rides.canBoard(s, lot));
    try t.expectEqualDeep(pad, rides.balloonPosition(s, lot).?);
    try f.restart();
    for ([_]u32{ first, second }) |id| {
        try costs(s, id, 60);
        const p = s.visits.party(id).?;
        try t.expect(p.phase != .riding);
        for (p.people()) |m| {
            try t.expect(s.visits.feedback.note(m.handle.index).balloon and m.mood.used(.view));
            try t.expectApproxEqAbs(0.04, m.mood.amenity, 1e-10);
            try t.expect(g.int(m.row(&s.visitors)[g.FLAGS]) & g.HIDDEN == 0);
        }
    }
    while (s.time.tick < start + 90 * HZ) try s.step();
    try t.expect(s.visits.party(short).?.phase != .queuing);
    try costs(s, short, 0);
    for (s.visits.party(short).?.people()) |m| {
        const n = s.visits.feedback.note(m.handle.index);
        try t.expect(n.complaints & mood.flag(.balloon_queue) != 0);
        try t.expect(!n.balloon and !m.mood.used(.view));
    }
}

test "open-operate three paid safari guests earn their own memories or recover the fare after a track cut" {
    for ([_]bool{ false, true }) |cut| {
        var f = try ref.operations();
        defer f.deinit();
        const s = &f.sim;
        const lot = try ref.lotOf(s, "tour_station");
        const poor = try queue(s, lot, 2, 149);
        try costs(s, poor, 0);
        try t.expectEqual(.choosing, s.visits.party(poor).?.phase);
        const first = try queue(s, lot, 2, 50000);
        const next = try queue(s, lot, 1, 50000);
        try t.expectEqual(.queuing, s.visits.party(next).?.phase);
        try t.expectEqual(3, s.ops.at(lot, 0).?.duty.seats);
        try costs(s, first, 50);
        try costs(s, next, 0);
        try t.expectEqual(150, s.economy.?.lifetime.get(.tours));
        for (0..180) |_| try s.step();
        try t.expectEqual(.touring, s.ops.at(lot, 0).?.duty.phase);
        try f.restart();
        if (cut) try s.submit(.{ .edit = &.{.{ .tool = .remove_track, .x = 39, .z = 33, .width = 2, .depth = 2 }} });
        const deadline = s.time.tick + 1800;
        while (s.visits.party(first).?.phase == .riding and s.time.tick < deadline) try s.step();
        try t.expect(s.visits.party(first).?.phase != .riding);
        try f.restart();
        try costs(s, first, if (cut) 0 else 50);
        try t.expectEqual(@as(u64, if (cut) 150 else 0), s.ops.stats.compensation);
        for (s.visits.party(first).?.people()) |m| {
            try t.expect(!m.mood.used(.tour) == cut);
            try t.expectApproxEqAbs(@as(f64, if (cut) 0 else 0.05), m.mood.amenity, 1e-10);
            try t.expect(s.population.?.registry.read(m.handle).?.vehicle == null);
        }
    }
}
