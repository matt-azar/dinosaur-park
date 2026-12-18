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

const motion = @import("../vehicles/vehicle_motion.zig");

// Keep the body at the same unobstructed point between substeps, just as in
// the Drive.manual measurements. Actual sweep, inputs and speed stay live.
fn roll(s: *Sim, role: entities.Role, throttle: f64, side: f64) f64 {
    const m = &park.world.get().map;
    const start = m.cellCenter(64, 9);
    var e: entities.Entity = .{ .role = role, .half_width = motion.halfWidth(role) };
    put(&e, start.x, start.z);
    motor.drive(s, &e, .{ .forward = throttle, .side = side });
    return std.math.hypot(e.x - start.x, e.z - start.z) * std.math.sign(s.owner.velocity);
}

fn close(a: f64, b: f64) !void {
    try t.expectApproxEqAbs(a, b, 1e-5);
}

test "drive parity seven vehicles accelerate, coast, reverse and turn at the original rates" {
    var data = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    defer park.world.shutdown();
    const archive = try @import("../../world/island.zig").start(t.allocator, &data, 1002, 128, .reserve, .empty);
    defer t.allocator.free(archive.bytes);
    var s = try Sim.init(try @import("../../saves/format.zig").Capture.parse(archive.bytes), t.allocator);
    defer s.deinit();
    const p = &s.owner;
    p.mode = .drive;
    p.vehicle = s.survival.outpost.truck.?;
    const m = &park.world.get().map;
    const cell = m.index(64, 9);
    // 0.3.1 drive.gd curve output, meters and radians. The second values
    // in the coast and brake pairs are signed stopping distances.
    const Curve = struct {
        role: entities.Role,
        road: f64,
        rough: f64,
        two_seconds: f64,
        coast: [2]f64,
        brake: [2]f64,
        reverse_at_crossing: f64,
        headings: [3]f64,
    };
    for ([_]Curve{
        .{ .role = .ranger, .road = 21, .rough = 12.6, .two_seconds = 10, .coast = .{ 240, 19.9166667 }, .brake = .{ 60, 4.9166667 }, .reverse_at_crossing = 0, .headings = .{ 0.7069272, 2.0614319, -1.3827113 } },
        .{ .role = .maintenance, .road = 21, .rough = 12.6, .two_seconds = 8, .coast = .{ 192, 12.7333333 }, .brake = .{ 57, 3.6970833 }, .reverse_at_crossing = -0.075, .headings = .{ 0.6008881, 1.7522171, -1.1753046 } },
        .{ .role = .tour, .road = 13.5, .rough = 13.5, .two_seconds = 5.2, .coast = .{ 125, 5.3647222 }, .brake = .{ 32, 1.3066667 }, .reverse_at_crossing = -0.1333333, .headings = .{ 0.6246028, 1.5124651, -0.93444 } },
        .{ .role = .bus, .road = 16.5, .rough = 9.9, .two_seconds = 6.4, .coast = .{ 154, 8.13875 }, .brake = .{ 55, 2.8722222 }, .reverse_at_crossing = -0.0166667, .headings = .{ 0.3859351, 1.0229866, -0.655362 } },
        .{ .role = .medic, .road = 18, .rough = 11.7, .two_seconds = 12, .coast = .{ 288, 28.7 }, .brake = .{ 52, 5.0411111 }, .reverse_at_crossing = -0.1333333, .headings = .{ 0.9487707, 2.6202078, -1.7030564 } },
        .{ .role = .security, .road = 18, .rough = 11.7, .two_seconds = 12, .coast = .{ 288, 28.7 }, .brake = .{ 52, 5.0411111 }, .reverse_at_crossing = -0.1333333, .headings = .{ 0.9487707, 2.6202078, -1.7030564 } },
        .{ .role = .old_truck, .road = 11, .rough = 11, .two_seconds = 10, .coast = .{ 240, 19.9166667 }, .brake = .{ 60, 4.9166667 }, .reverse_at_crossing = 0, .headings = .{ 0.7069272, 1.5856096, -0.9313345 } },
    }) |c| {
        errdefer std.debug.print("Drive curve {s}\n", .{@tagName(c.role)});
        const before = m.flags[cell];
        defer m.flags[cell] = before;
        for ([_]f64{ c.rough, c.road }, 0..) |top, road| {
            if (road == 0) m.flags[cell] &= ~park.map.ROAD else m.flags[cell] |= park.map.ROAD;
            for ([_]f64{ 1, -1 }) |throttle| {
                p.velocity = 0;
                p.driver_yaw = 0;
                p.steering = 0;
                for (0..360) |step| {
                    _ = roll(&s, c.role, throttle, 0);
                    if (step == 119 and throttle > 0) try close(@min(top, c.two_seconds), p.velocity);
                }
                try close(if (throttle > 0) top else -top * 0.4, p.velocity);
            }
        }
        for ([_]f64{ 0, -1 }, [_][2]f64{ c.coast, c.brake }) |throttle, stop| {
            p.velocity = c.two_seconds;
            var distance: f64 = 0;
            for (0..@as(usize, @intFromFloat(stop[0]))) |_| distance += roll(&s, c.role, throttle, 0);
            try close(if (throttle == 0) 0 else c.reverse_at_crossing, p.velocity);
            try close(stop[1], distance);
        }
        for ([_]f64{ -1, 1 }) |side| {
            for ([_]f64{ 0, 3, c.road, -c.road * 0.4 }, [_]f64{ 0, c.headings[0], c.headings[1], c.headings[2] }) |rate, heading| {
                p.steering = 0;
                p.driver_yaw = 0;
                for (0..60) |_| {
                    p.velocity = rate;
                    _ = roll(&s, c.role, 0, side);
                }
                try close(-side * heading, p.driver_yaw);
                const direction = p.driver_yaw;
                for (0..30) |_| {
                    p.velocity = 0;
                    _ = roll(&s, c.role, 0, 0);
                }
                try close(0, p.steering);
                try close(direction, p.driver_yaw);
            }
        }
    }
}

const owner = @import("owner.zig");
const ride = @import("owner_ride.zig");
const gun = @import("../missions/moby_gun.zig");
const aim = @import("../missions/moby_aim.zig");

fn seconds(s: *Sim, paused: *ride.PausedDrive, fps: u32, count: u32) !void {
    for (0..fps * count) |index| {
        const dt = @import("../simulation/simulation.zig").frameDuration(index, fps);
        try paused.update(s, dt, true);
        try s.playerFrame(dt);
    }
}

test "drive parity rotor starts in three real seconds through pause, speed changes, restart and loss of focus" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const id = try fixture.helipad(s);
    const h = s.ops.at(id, 0).?.duty.person;
    try s.submit(.{ .owner = .{ .take = h } });
    const start = try s.checkpoint(t.allocator);
    defer t.allocator.free(start);
    const tick = s.time.tick;
    const state = &s.owner;
    for ([_]u8{ 0, 1, 2, 4 }, [_]u32{ 60, 30, 144, 60 }) |speed, fps| {
        errdefer std.debug.print("Flight speed {d}\n", .{speed});
        try fixture.resumePark(s, start);
        try s.time.setSpeed(speed);
        const floor = s.population.?.registry.read(h).?.y;
        var paused = ride.PausedDrive{};
        try t.expect(!gun.ready(s));
        try owner.steer(s, .{ .lift = 1, .ticks = 900, .yaw = state.yaw });
        for (0..35) |_| try paused.update(s, 100_000_000, false);
        try t.expect(!gun.ready(s));
        try seconds(s, &paused, fps, 1);
        try t.expect(!gun.ready(s));
        const mid = try s.checkpoint(t.allocator);
        defer t.allocator.free(mid);
        try fixture.resumePark(s, mid);
        try t.expect(!gun.ready(s));
        paused = .{};
        try seconds(s, &paused, fps, 2);
        try t.expect(gun.ready(s));
        const e = s.population.?.registry.read(h).?;
        try close(floor, e.y);
        try seconds(s, &paused, fps, 1);
        try close(floor + 5.5266667, e.y);
        try close(7, state.climb);
        try t.expectEqual(tick + @as(u64, speed) * 60, s.time.tick);
        try t.expectError(error.LandFirst, ride.leave(s));
        if (speed == 0) {
            const current = e.y;
            try owner.steer(s, .{ .yaw = state.yaw });
            try paused.update(s, 100_000_000, false);
            try paused.update(s, 100_000_000, true);
            try close(current, e.y);
        }
        try owner.steer(s, .{ .lift = -1, .ticks = 900, .yaw = state.yaw });
        try seconds(s, &paused, fps, 3);
        try close(floor, e.y);
        try close(0, state.climb);
        try ride.leave(s);
        try t.expectEqual(.foot, state.mode);
    }
}

test "drive parity cockpit, bank and gun share an eye line through hover, cruise and reverse" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const id = try fixture.helipad(s);
    const h = s.ops.at(id, 0).?.duty.person;
    try s.submit(.{ .owner = .{ .take = h } });
    const p = &s.owner;
    p.first = true;
    const e = s.population.?.registry.get(h).?;
    for (0..45) |_| try s.step();
    e.y += 40;
    p.driver_yaw = 0;
    s.time.pause();
    var paused = ride.PausedDrive{};
    try owner.steer(s, .{ .side = -1, .ticks = 900 });
    for (0..5) |_| try paused.update(s, 100_000_000, true);
    try close(0.75, p.driver_yaw);
    try close(-0.2184468, ride.pose(s, e, 1).roll);
    var c = walk.Controls{};
    var camera = @import("../../presentation/rendering/camera.zig").Orbit{ .target = @splat(0), .distance = 25, .extent = 256 };
    for ([_]f64{ 1, 0, -1 }, [_]f64{ 32, 0, -12.8 }) |input, want| {
        p.driver_yaw = 0;
        try owner.steer(s, .{ .forward = input, .ticks = 900, .pitch = -0.12 });
        for (0..35) |_| {
            e.x = 130;
            e.z = 85;
            try paused.update(s, 100_000_000, true);
        }
        try close(want, e.vz);
        const pose = ride.pose(s, e, 1);
        try close(want / 32 * 0.22, pose.pitch);
        try close(0, pose.roll);
        for ([_]f64{ 0, 0.77, -1.4 }) |glance| {
            p.yaw = glance;
            c.orient(s, &camera);
            const sight = aim.sight(s, e, 0);
            inline for (0..3) |axis| try close(camera.target[axis], sight.eye.origin[axis]);
            try close(-@sin(camera.pitch), sight.eye.dir[1]);
            const contact = sight.eye.at(sight.eye.surface(aim.reach, 1.5, 2));
            const target = contact - sight.muzzle.origin;
            const hit = sight.muzzle.at(@sqrt(aim.dot(target, target)));
            inline for (0..3) |axis| try close(contact[axis], hit[axis]);
        }
    }
}

test "drive parity old flight saves recover rotor timing and reject invalid extensions" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const id = try fixture.helipad(s);
    const h = s.ops.at(id, 0).?.duty.person;
    try s.submit(.{ .owner = .{ .take = h } });
    var out = std.Io.Writer.Allocating.init(t.allocator);
    defer out.deinit();
    try s.owner.write(&out.writer);
    const bytes = out.written();
    try t.expectEqualStrings("ROTR", bytes[bytes.len - 5 .. bytes.len - 1]);
    const legacy = bytes[0 .. bytes.len - 5];
    for ([_]u64{ 0, 15, 45, 100 }, [_]u8{ 180, 120, 0, 0 }) |elapsed, delay| {
        s.time.tick = s.owner.entered + elapsed;
        try t.expectEqual(delay, (try owner.State.restore(legacy, s)).rotor_wait);
        try t.expectEqual(180, (try owner.State.restore(bytes, s)).rotor_wait);
    }
    bytes[bytes.len - 1] = 181;
    try t.expectError(error.InvalidOwner, owner.State.restore(bytes, s));
    bytes[bytes.len - 1] = 0;
    bytes[bytes.len - 5] = 'X';
    try t.expectError(error.InvalidOwner, owner.State.restore(bytes, s));
}
