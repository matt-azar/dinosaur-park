//! Medical.report and _dispatch use world coordinates, including elevation.
//! Keep the same real party and path for the boundary tests so reach is
//! the only thing deciding whether to walk, call the clinic or wait.
const std = @import("std");
const t = std.testing;
const expect = t.expect;
const equal = t.expectEqual;
const park = @import("park");
const fixture = @import("operation_test.zig");
const ops = @import("operations.zig");
const dispatch = @import("dispatch.zig");
const medical = @import("dispatch_medical.zig");
const air = @import("dispatch_air.zig");
const walk = @import("staff_walk.zig");
const travel = @import("../vehicles/vehicle_travel.zig");
const Sim = @import("../simulation/simulation.zig").Simulation;
const HZ = @import("../../integration/clock.zig").HZ;

fn center(s: *const Sim) park.map.Point {
    const site = s.buildings.get(19).?.site;
    var p = air.pad(s, 19);
    p.y = park.world.get().map.cornerHeight(site.x, site.z);
    return p;
}

// Build a 3D triangle with the requested hypotenuse. The walkable ground
// tile stays fixed and the controlled height is reset before normal play.
fn elevated(at: park.map.Point, home: park.map.Point, radius: f64) park.map.Point {
    const x = home.x - at.x;
    const z = home.z - at.z;
    return .{ .x = at.x, .y = home.y + @sqrt(radius * radius - x * x - z * z), .z = at.z };
}

test "staff medical: a walk-in must be inside 36 m and only visible witnesses inside 20 m see the outcome" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const h = try fixture.firstCouple(s);
    const p = &s.visits.parties.items[0];
    const other = p.members[1].handle;
    const base = center(s);
    const tile = walk.center(&park.world.get().map, s.ops.at(19, 0).?.duty.base);
    travel.place(s, p, tile, null);
    const patient = s.population.?.registry.get(h).?;
    const witness = s.population.?.registry.get(other).?;
    walk.place(patient, elevated(tile, base, 36.001));
    walk.place(witness, .{ .x = patient.x, .y = patient.y - 20.001, .z = patient.z });
    try expect(try ops.emergency(s, h, .fall));
    const order = &s.ops.orders.items[0];
    const case = s.ops.cases.get(order.id).?;
    try equal(0, case.witnesses.items.len);
    try equal(150 * HZ, order.deadline - order.opened);
    const clinic = s.buildings.get(19).?;
    try equal(@as(f64, 36 * 36), medical.clinicDistanceSquared(s, clinic, .{ .x = base.x + 36, .y = base.y, .z = base.z }));
    s.time.tick += 1;
    try equal(null, try medical.walking(s, order));
    try equal(0, case.visit.clinic);
    walk.place(patient, elevated(tile, base, 35.999));
    try equal(false, (try medical.walking(s, order)).?);
    try equal(19, case.visit.clinic);
    try expect(order.worker == null);
    travel.place(s, p, tile, null);
    const through = p.through;
    for (0..18 * HZ) |_| try s.step();
    try equal(1, s.ops.services.totals.walked);
    try equal(0, s.ops.cases.rows.items.len);
    try expect(!s.visits.feedback.note(other.index).saw(.treated));
    try equal(through, s.visits.parties.items[0].through);
    try ops.validate(s);
}

test "staff medical: a medic covers the 180 m boundary and loses to a closer helicopter only for a critical case" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const heli = try fixture.helipad(s);
    const h = try fixture.firstCouple(s);
    const base = center(s);
    const guest = s.population.?.registry.get(h).?;
    const at = park.map.Point{ .x = guest.x, .y = guest.y, .z = guest.z };
    const craft = s.population.?.registry.get(s.ops.at(heli, 0).?.duty.person).?;
    try expect(try ops.emergency(s, h, .asthma));
    const order = &s.ops.orders.items[0];
    const case = s.ops.cases.get(order.id).?;
    const position = park.map.Point{ .x = craft.x, .y = craft.y, .z = craft.z };
    walk.place(craft, at);
    try expect(air.nearest(s, order, at, 180) == null);
    case.visit.cause = .heart;
    // 75 m by road at 7.5 m/s plus 5 s ties an overhead craft's 15 s.
    try expect(air.nearest(s, order, at, 75) == null);
    try expect(air.nearest(s, order, at, 75.01) != null);
    craft.y += 30;
    try expect(air.nearest(s, order, at, 81) == null);
    try expect(air.nearest(s, order, at, 85) != null);
    walk.place(craft, position);
    // Hold just the aircraft out of service to check clinic coverage.
    const station = &s.ops.at(heli, 0).?.duty;
    const pad = station.base;
    station.base = -1;
    walk.place(guest, elevated(at, base, 180.01));
    s.time.tick += 1;
    try dispatch.update(s);
    try expect(order.worker == null);
    try equal(@as(f64, 180 * 180), medical.clinicDistanceSquared(s, s.buildings.get(19).?, .{ .x = base.x, .y = base.y + 180, .z = base.z }));
    walk.place(guest, elevated(at, base, 179.99));
    try dispatch.update(s);
    try expect(order.worker.?.eql(s.ops.at(19, 0).?.duty.person));
    station.base = pad;
    walk.place(guest, at);
}

test "staff medical: a helicopter diverts to the mainland after losing the receiving clinic, including after a loaded save" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const id = try fixture.helipad(s);
    const h = try fixture.firstCouple(s);
    const witness = s.visits.parties.items[0].members[1].handle;
    s.ops.at(19, 0).?.duty.until = s.time.tick + 120 * HZ;
    try expect(try ops.emergency(s, h, .heart));
    const deadline = s.time.tick + 90 * HZ;
    while (s.time.tick < deadline) {
        const a = s.ops.at(id, 0).?;
        if (a.duty.seats != 0 and a.flight.stage == .cruising) break;
        try s.step();
    }
    const loaded = s.ops.at(id, 0).?;
    try equal(2, loaded.duty.seats);
    try equal(.clinic, loaded.flight.landing);
    try equal(19, loaded.flight.clinic);
    try ops.validate(s);
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    var at: u64 = 0;
    for ([_]bool{ false, true, true }, 0..) |divert, pass| {
        if (pass != 0) try fixture.resumePark(s, saved);
        if (divert) try s.submit(.{ .demolish = 19 });
        try s.step();
        const a = s.ops.at(id, 0).?;
        try equal(2, a.duty.seats);
        try expect(a.flight.landing == if (divert) @as(@TypeOf(a.flight.landing), .coast) else .clinic);
        try expect(s.population.?.registry.get(h).?.vehicle.?.eql(a.duty.person));
        try expect(s.population.?.registry.get(witness).?.vehicle.?.eql(a.duty.person));
        while (s.time.tick < deadline + 120 * HZ and s.ops.at(id, 0).?.duty.phase != .idle) try s.step();
        try equal(.idle, s.ops.at(id, 0).?.duty.phase);
        try equal(0, s.ops.at(id, 0).?.duty.seats);
        try equal(1, s.ops.services.totals.flown);
        try equal(1, s.ops.stats.treated);
        try equal(0, s.ops.stats.expired);
        try equal(0, s.ops.cases.rows.items.len);
        if (pass == 1) at = s.time.tick;
        if (pass == 2) try equal(at, s.time.tick);
        try ops.validate(s);
    }
}

test "staff medical: a clinic disappears during the walk, and the same party goes home after a mainland flight" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const helipad = try fixture.helipad(s);
    const h = try fixture.firstCouple(s);
    const p = &s.visits.parties.items[0];
    const party = p.id;
    const through = p.through;
    const site = park.world.get().map.cellCenter(67, 18);
    travel.place(s, p, site, null);
    for (p.people()) |member| walk.place(s.population.?.registry.get(member.handle).?, site);
    try expect(try ops.emergency(s, h, .fall));
    for (0..HZ) |_| try s.step();
    const id = s.ops.cases.rows.items[0].visit.id;
    const clock = s.ops.request(id).?.opened + 150 * HZ;
    try equal(19, s.ops.cases.get(id).?.visit.clinic);
    try expect(s.ops.cases.get(id).?.visit.treated_at == 0);
    try expect(s.ops.request(id).?.worker == null);
    try s.submit(.{ .demolish = 19 });
    for (0..HZ) |_| try s.step();
    try equal(0, s.ops.cases.get(id).?.visit.clinic);
    // A passing guard at this crossing gives first aid for part of the
    // walk. Two guarded ticks buy one extra tick on the original clock.
    const redispatched = s.ops.request(id).?;
    const deadline = redispatched.deadline;
    try equal(clock + redispatched.aided / 2, deadline);
    try expect(redispatched.aided > 0);
    try expect(s.ops.request(id).?.worker.?.eql(s.ops.at(helipad, 0).?.duty.person));
    try ops.validate(s);
    while (s.time.tick < deadline and s.ops.request(id) != null) try s.step();
    try expect(s.ops.request(id) == null);
    try equal(1, s.ops.services.totals.flown);
    try equal(0, s.ops.services.totals.walked);
    try equal(0, s.ops.stats.expired);
    const helped = s.visits.party(party) orelse return error.MissingPatient;
    try expect(helped.through < through and helped.through <= s.time.tick);
    try equal(2, helped.size);
    for (helped.people()) |member| {
        const e = s.population.?.registry.get(member.handle).?;
        try expect(e.vehicle == null and e.visible);
    }
    try ops.validate(s);
}
