//! Cross-check the driver, work prompt and actual order in the same park.
//! The owner takes real vehicles and both patients have saved visitor identities.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const entities = @import("../simulation/entities.zig");
const names = @import("../simulation/people_names.zig");
const fixture = @import("../staff/operation_test.zig");
const ops = @import("../staff/operations.zig");
const station = @import("../staff/dispatch_air.zig");
const manual = @import("../vehicles/vehicle_manual.zig");
const motor = @import("owner_motor.zig");
const walk = @import("../../presentation/walk.zig");

fn has(text: []const u8, expected: []const u8) !void {
    if (std.mem.indexOf(u8, text, expected) != null) return;
    std.debug.print("Expected '{s}' in '{s}'\n", .{ expected, text });
    return error.MissingDriverHint;
}

fn take(s: *Sim, lot: u32, slot: u8) !entities.Handle {
    const h = s.ops.at(lot, slot).?.duty.person;
    try manual.take(s, h);
    s.owner = .{ .mode = if (s.population.?.registry.read(h).?.role == .helicopter) .fly else .drive, .lot = lot, .vehicle = h };
    return h;
}

fn put(e: *entities.Entity, x: f64, z: f64) void {
    e.x = x;
    e.z = z;
    e.y = park.world.get().map.roadY(x, z);
}

fn patients(s: *Sim) ![2]entities.Handle {
    const first = try fixture.firstCouple(s);
    const firstName = names.visitor(s, first).?.first;
    for (s.visits.parties.items[1..]) |*party| {
        const second = party.leader();
        if (std.mem.eql(u8, firstName, names.visitor(s, second).?.first)) continue;
        try t.expect(try ops.emergency(s, first, .faint));
        try t.expect(try ops.emergency(s, second, .heart));
        for ([_]entities.Handle{ first, second }, [_]f64{ 5, 2 }) |h, d| {
            const person = s.population.?.registry.get(h).?;
            put(person, 164, 120 + d);
            person.visible = true;
        }
        return .{ first, second };
    }
    return error.MissingSecondPatient;
}

test "drive parity medic follows the nearest named patient and hands over the same person" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const cases = try patients(s);
    const minor = names.visitor(s, cases[0]).?.first;
    const serious = names.visitor(s, cases[1]).?.first;
    const h = try take(s, 19, 0);
    const e = s.population.?.registry.get(h).?;
    put(e, 164, 120);
    var line: [256]u8 = undefined;
    s.owner.velocity = 0.6;
    try has(manual.prompt(s, h, &line), serious);
    try t.expectError(error.NoWorkHere, manual.work(s, h));
    s.owner.velocity = 0;
    try has(manual.prompt(s, h, &line), serious);
    try manual.work(s, h);
    try t.expect(s.ops.find(h).?.duty.job.subject.?.eql(cases[1]));
    try has(manual.prompt(s, h, &line), serious);
    const door = station.pad(s, 19);
    put(e, door.x, door.z);
    try has(manual.prompt(s, h, &line), serious);
    try manual.work(s, h);
    try t.expectEqual(1, s.ops.stats.treated);
    put(e, 164, 120);
    try has(manual.prompt(s, h, &line), minor);
    try manual.work(s, h);
    try t.expectEqual(2, s.ops.stats.treated);
    try t.expectEqual(0, s.ops.find(h).?.duty.seats);
}

test "drive parity pilot names the waiting call, patient and both destinations" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const id = try fixture.helipad(s);
    const cases = try patients(s);
    const serious = names.visitor(s, cases[1]).?.first;
    const h = try take(s, id, 0);
    const e = s.population.?.registry.get(h).?;
    var line: [256]u8 = undefined;
    put(e, 100, 58);
    var hud: [320]u8 = undefined;
    const hint = manual.notice(s, h, &line);
    try has(walk.driverJob(&hud, hint, .meters), "90 m NW");
    try has(walk.driverJob(&hud, hint, .feet), "300 ft NW");
    try has(walk.driverJob(&hud, hint, .yards), "100 yd NW");
    try has(manual.prompt(s, h, &line), serious);
    put(e, 164, 120);
    try has(manual.prompt(s, h, &line), serious);
    try manual.work(s, h);
    try t.expect(s.ops.find(h).?.duty.job.subject.?.eql(cases[1]));
    try has(manual.prompt(s, h, &line), serious);
    const door = station.pad(s, 19);
    put(e, door.x, door.z);
    try has(manual.prompt(s, h, &line), serious);
    try has(manual.prompt(s, h, &line), "clinic");
    put(e, -41, 20);
    try has(manual.prompt(s, h, &line), serious);
    try has(manual.prompt(s, h, &line), "mainland");
    try manual.work(s, h);
    try t.expectEqual(1, s.ops.stats.treated);
    try t.expectEqual(1, s.ops.services.totals.flown);
}

test "drive parity security reports distance and bearing, stops and calms one scene" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    while (s.time.tick < 1200) try s.step();
    const h = try take(s, 26, 2);
    try s.submit(.{ .dispatch = .{ .task = .security, .lot = 12 } });
    const at = station.pad(s, 12);
    const e = s.population.?.registry.get(h).?;
    var line: [256]u8 = undefined;
    var venue: [128]u8 = undefined;
    const name = try s.buildings.get(12).?.displayName(s.catalog.?.data(), &venue);
    s.owner.velocity = 1;
    put(e, at.x + 30, at.z - 40);
    var hud: [320]u8 = undefined;
    const hint = manual.notice(s, h, &line);
    try has(walk.driverJob(&hud, hint, .meters), "50 m NE");
    try has(walk.driverJob(&hud, hint, .feet), "164 ft NE");
    try has(walk.driverJob(&hud, hint, .yards), "55 yd NE");
    try has(manual.prompt(s, h, &line), name);
    put(e, at.x - 56, at.z);
    try has(walk.driverJob(&hud, manual.notice(s, h, &line), .meters), "56 m W");
    put(e, at.x, at.z + 2);
    try has(manual.prompt(s, h, &line), "Stop at");
    try t.expectError(error.NoWorkHere, manual.work(s, h));
    s.owner.velocity = 0;
    try has(manual.prompt(s, h, &line), "Calm");
    try manual.work(s, h);
    try t.expectEqual(0, s.ops.orders.items.len);
    try t.expectError(error.NoWorkHere, manual.work(s, h));
}

test "drive parity brakes across either bumper, passes under people and reverses away from another truck" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    try s.submit(.{ .staff = .{ .role = .bus_depot, .count = 0 } });
    const guest = try fixture.firstCouple(s);
    const h = try take(s, 30, 0);
    const reg = &s.population.?.registry;
    const e = reg.get(h).?;
    const m = &park.world.get().map;
    const nose = @import("../vehicles/vehicle_motion.zig").bodyLength(e.role) / 2;
    s.owner.driver_yaw = 0;
    // Use the same flat, unobstructed road for all starts. Change which
    // person is in the strip and whether that person is on the bridge.
    for ([_]entities.Handle{ guest, reg.handle(.staff, 0).? }) |pedestrian| {
        const person = reg.get(pedestrian).?;
        person.visible = true;
        person.vehicle = null;
        for ([_]f64{ 1, -1 }) |sign| {
            const wide = e.half_width + 0.4;
            for ([_]f64{ wide - 0.01, wide + 0.01, 0, 0, 0, 0 }, [_]f64{ nose + 0.68, nose + 0.68, nose - 0.51, -nose - 0.68, nose + 0.68, nose + 0.68 }, 0..) |x, z, i| {
                put(e, 164, 120);
                put(person, e.x + x * sign, e.z + z * sign);
                const c = m.cellOf(person.x, person.z);
                const cell = m.index(c.x, c.z);
                const bridge = m.bridge[cell];
                defer m.bridge[cell] = bridge;
                if (i == 4) m.bridge[cell] |= park.map.BRIDGE_OVER;
                if (i == 5) person.y = e.y + 3;
                s.owner.velocity = 0;
                motor.drive(s, e, .{ .forward = sign });
                if (i == 0) try t.expectEqual(0, s.owner.velocity) else try t.expect(s.owner.velocity * sign > 0);
            }
        }
        person.visible = false;
    }
    put(e, 164, 120);
    const driver = &s.ops.at(29, 0).?.duty;
    driver.motor.yaw = std.math.pi;
    driver.motor.oriented = true;
    const other = reg.get(driver.person).?;
    put(other, e.x, e.z + nose + 1.8);
    other.visible = true;
    s.owner.velocity = 0;
    motor.drive(s, e, .{ .forward = 1 });
    try t.expectEqual(0, s.owner.velocity);
    motor.drive(s, e, .{ .forward = -1 });
    try t.expect(s.owner.velocity < 0);
}
