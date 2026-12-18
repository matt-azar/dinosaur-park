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

test "drive parity steering and brake into reverse keep wall time without queued motion" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    try s.submit(.{ .staff = .{ .role = .bus_depot, .count = 0 } });
    const h = s.ops.at(29, 0).?.duty.person;
    const car = s.population.?.registry.get(h).?;
    put(car, 164, 120);
    s.ops.find(h).?.duty.motor.yaw = 0;
    s.ops.find(h).?.duty.motor.oriented = true;
    try s.submit(.{ .owner = .{ .take = h } });
    const start = try s.checkpoint(t.allocator);
    defer t.allocator.free(start);
    const p = &s.owner;
    var baseline: [3][5]f64 = undefined;
    for ([_]u8{ 1, 0, 2, 4 }, [_]u32{ 60, 144, 30, 120 }) |speed, fps| {
        errdefer std.debug.print("Steering speed {d} fps {d}\n", .{ speed, fps });
        try fixture.resumePark(s, start);
        try s.time.setSpeed(speed);
        var paused = ride.PausedDrive{};
        const e = s.population.?.registry.get(h).?;
        const begin = s.time.tick;
        for ([_]f64{ 1, -1, 0 }, [_]f64{ 0.55, -0.65, 0 }, 0..) |throttle, side, phase| {
            try owner.steer(s, .{ .forward = throttle, .side = side, .ticks = 300, .yaw = p.yaw });
            try seconds(s, &paused, fps, 1);
            const sample = [5]f64{ e.x, e.z, p.velocity, p.driver_yaw, p.steering };
            if (speed == 1) baseline[phase] = sample;
            for (baseline[phase], sample) |expected, seen| try close(expected, seen);
            switch (phase) {
                0 => {
                    try t.expect(p.velocity > 3 and @abs(p.driver_yaw) > 0.05);
                    try t.expectError(error.StopFirst, ride.leave(s));
                },
                1 => try t.expect(p.velocity < -1),
                2 => {
                    try close(0, p.steering);
                    try close(0, p.velocity);
                },
                else => unreachable,
            }
        }
        try t.expectEqual(begin + @as(u64, speed) * 45, s.time.tick);
        try s.time.setSpeed(1);
        try seconds(s, &paused, fps, 1);
        try close(baseline[2][0], e.x);
        try close(baseline[2][1], e.z);
        try close(0, p.velocity);
    }
}

test "drive parity angular front and rear sweeps respect structures, fence, shoulder and water" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const h = try take(s, 29, 0);
    const e = s.population.?.registry.get(h).?;
    const p = &s.owner;
    const m = &park.world.get().map;
    const shape = motion.fullBody(e.role);
    const turn = std.math.pi * 0.5;
    const wall = 85 * m.cellSize();
    const z = 60 * m.cellSize();
    const ax = @as(i64, 85);
    for (40..76) |row| {
        for (70..91) |column| {
            const i = m.index(@intCast(column), @intCast(row));
            _ = m.setCell(@intCast(i), if (row == 59) park.map.ROAD else 0, 0, 0, 0, false);
        }
    }
    const Barrier = enum { wall, fence, water, shoulder };
    for ([_]Barrier{ .wall, .fence, .water, .shoulder }) |barrier| {
        for (54..66) |row| {
            const offset: i64 = @intCast(row);
            const edge = offset * (m.n + 1) + ax;
            _ = m.setEdge(1, edge, if (barrier == .fence) park.map.FENCE_BASIC else park.map.FENCE_NONE);
            _ = m.setCell(@intCast(m.index(ax, offset)), switch (barrier) {
                .wall => park.map.BUILT,
                .water => park.map.WATER,
                else => 0,
            }, 0, 0, 0, false);
        }
        for ([_]f64{ -1, 1 }) |direction| {
            errdefer std.debug.print("Barrier {s} forward {d} x={d:.3} edge={d} speed={d:.3}\n", .{ @tagName(barrier), direction, e.x, wall, p.velocity });
            put(e, wall - 5, z - 1);
            p.driver_yaw = direction * turn + 0.22;
            p.velocity = direction * 10;
            p.steering = 0;
            for (0..60) |_| {
                motor.drive(s, e, .{ .forward = direction });
                if (barrier == .fence or barrier == .wall)
                    try t.expect(m.bodyFits(e.x, e.z, p.driver_yaw, &.{shape}, park.map.BODY_WALLS | park.map.BODY_OPEN));
            }
            if (barrier == .shoulder) {
                try t.expect(e.x > wall and p.velocity * direction > 1);
                continue;
            }
            if (barrier == .water) {
                try t.expect(e.x < wall and e.x > wall - 0.4);
            } else try t.expect(e.x < wall - shape.front and e.x > wall - shape.front - 1);
            try close(0, p.velocity);
            const blocked = e.x;
            for (0..30) |_| motor.drive(s, e, .{ .forward = -direction, .side = 0.35 });
            try t.expect(e.x < blocked - 0.18 and @abs(p.steering) > 0.05);
        }
    }
}

test "drive parity joined gate leaves hold for the rear bumper in both directions and ignore the bus" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const h = try take(s, 29, 0);
    const e = s.population.?.registry.get(h).?;
    const p = &s.owner;
    const m = &park.world.get().map;
    const at = 79 * m.cellSize();
    const z = 44 * m.cellSize();
    const role = e.role;
    for ([_]bool{ false, true }) |bus| {
        for ([_]f64{ -1, 1 }) |dir| {
            e.role = if (bus) .bus else role;
            put(e, at + 6, z);
            p.driver_yaw = -dir * std.math.pi * 0.5;
            p.steering = 0;
            p.velocity = dir * 8;
            var passed = false;
            var waited = false;
            for (0..80) |tick| {
                s.gates.driving(s, e, p.driver_yaw, dir * 8);
                s.gates.advance();
                const opening = s.gates.amount(79, 43, true);
                errdefer std.debug.print("Gate bus={} dir={d} tick={d} x={d:.2} gap={d:.2}\n", .{ bus, dir, tick, e.x, opening });
                try t.expectEqual(opening, s.gates.amount(79, 44, true));
                if (bus) try t.expectEqual(0, opening);
                for (0..motor.substeps) |_| motor.drive(s, e, .{ .forward = dir });
                if (opening < 0.92) {
                    try t.expect(e.x > at + 2);
                    if (p.velocity == 0) waited = true;
                }
                if (e.x < at - 2.2) {
                    passed = true;
                    break;
                }
            }
            try t.expect(waited);
            try t.expectEqual(!bus, passed);
            for (0..60) |_| s.gates.advance();
            try t.expectEqual(0, s.gates.amount(79, 43, true));
            try t.expectEqual(0, s.gates.amount(79, 44, true));
        }
    }
}

test "drive parity flight floor, exit and sling clearance follow buildings, trees, water and helipads" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const id = try fixture.helipad(s);
    const h = s.ops.at(id, 0).?.duty.person;
    try s.submit(.{ .owner = .{ .take = h } });
    const e = s.population.?.registry.get(h).?;
    const p = &s.owner;
    const m = &park.world.get().map;
    p.rotor_wait = 0;
    const skid = m.groundY(e.x, e.z) + 0.3;
    try close(skid, e.y);
    try t.expect(motor.canLand(s, e));
    const x: f64 = 164.5;
    const z: f64 = 120.5;
    const cell = m.cellOf(x, z);
    const index: i64 = @intCast(m.index(cell.x, cell.z));
    const ground = m.groundY(x, z);
    const Surface = enum { tree, roof, water, grass, sea };
    for ([_]Surface{ .tree, .roof, .water, .grass, .sea }) |site| {
        _ = m.setCell(index, switch (site) {
            .roof => park.map.BUILT,
            .water => park.map.WATER,
            else => 0,
        }, 0, if (site == .tree) 1 else 0, 0, false);
        const floor = switch (site) {
            .tree => ground + 10,
            .roof => ground + 9,
            .grass => ground,
            .water => @max(ground, m.water_level) + 1,
            .sea => m.water_level + 1,
        };
        for ([_]bool{ false, true }) |loaded| {
            errdefer std.debug.print("Landing {s} sling={} floor expected {d:.2} got {d:.2}\n", .{ @tagName(site), loaded, floor, e.y });
            s.ops.find(h).?.duty.phase = if (loaded) .delivering else .idle;
            e.x = if (site == .sea) -50 else x;
            e.z = z;
            e.y = floor + 16;
            e.vx = 0;
            e.vz = 0;
            p.climb = 0;
            for (0..180) |_| motor.fly(s, e, .{ .lift = -1 });
            try close(floor + @as(f64, if (loaded) 8.5 else 0), e.y);
            try close(0, p.climb);
            try t.expectEqual(!loaded, motor.landed(s, e));
            try t.expectEqual(!loaded and site == .grass, motor.canLand(s, e));
            if (site != .grass or loaded) try t.expectError(error.LandFirst, ride.leave(s));
        }
    }
}

const wildlife = @import("../wildlife/wildlife.zig");

fn positionAnimal(s: *Sim, index: usize, x: f64, z: f64) entities.Handle {
    const pop = &s.population.?;
    const h = pop.registry.handle(.dinosaur, index).?;
    const d = pop.herd.kernel.dinoRow(index);
    const e = pop.registry.get(h).?;
    put(e, x, z);
    d.x = x;
    d.z = z;
    d.y = e.y;
    d.px = d.x;
    d.pz = d.z;
    d.py = d.y;
    pop.herd.kernel.buildIndex();
    return h;
}

test "drive parity ranger prefers the loose animal at dart range, then treatment and spay over nearer healthy stock" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const jeep = try take(s, 29, 0);
    const pop = &s.population.?;
    const e = pop.registry.get(jeep).?;
    put(e, 149, 88);
    const resident = positionAnimal(s, 0, 147, 88);
    const loose = positionAnimal(s, 1, 167, 88);
    try t.expect(!wildlife.escaped(s, resident) and wildlife.escaped(s, loose));
    var words: [240]u8 = undefined;
    try has(manual.prompt(s, jeep, &words), "Thescelosaurus");
    _ = positionAnimal(s, 1, 167.01, 88);
    try has(manual.prompt(s, jeep, &words), "Edmontosaurus");
    _ = positionAnimal(s, 0, 111, 87);
    _ = positionAnimal(s, 1, 150, 88);
    const patient = pop.herd.kernel.dinoRow(0);
    patient.dflags = @floatFromInt(@as(u32, @intFromFloat(patient.dflags)) | park.animals.DF.DF_SICK);
    const paid = s.ops.stats.work_cost;
    const fee = s.catalog.?.data().settings.treat_cost;
    const m = &park.world.get().map;
    for (59..71) |i| m.tree[m.index(@intCast(i), 44)] = 1;
    // Across the locked fence a sick patient cannot be treated.
    put(e, 167, 88);
    try t.expect(std.mem.indexOf(u8, manual.prompt(s, jeep, &words), "Treat") == null);
    put(e, 149, 88);
    try has(manual.prompt(s, jeep, &words), "Treat Edmontosaurus");
    try manual.work(s, jeep);
    try t.expectEqual(1, s.ops.stats.care);
    try t.expectEqual(paid + fee, s.ops.stats.work_cost);
    _ = positionAnimal(s, 0, 142, 88);
    pop.herd.plans[0].wild.spay_wanted = true;
    const cost = wildlife.spayCost(s, resident);
    try has(manual.prompt(s, jeep, &words), "Edmontosaurus");
    try manual.work(s, jeep);
    try t.expect(pop.herd.plans[0].wild.sterile);
    try t.expectEqual(1, s.ops.services.totals.sterilized);
    try t.expectEqual(paid + fee + cost, s.ops.stats.work_cost);
}

test "drive parity helicopter dart, hover window, ground clearance, loaded restart and landing" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const id = try fixture.helipad(s);
    const craft = try take(s, id, 0);
    var e = s.population.?.registry.get(craft).?;
    const animal = positionAnimal(s, 0, 131, 88);
    _ = positionAnimal(s, 1, 153, 70);
    const d = s.population.?.herd.kernel.dinoRow(animal.index);
    const initial = s.ops.stats.work_cost;
    const fee = s.catalog.?.data().settings.tranq_cost;
    var words: [240]u8 = undefined;
    put(e, 98.99, 88);
    e.y = d.y + 22;
    try t.expectError(error.NoWorkHere, manual.work(s, craft));
    e.x = 99;
    e.y = d.y + 45;
    try t.expectError(error.NoWorkHere, manual.work(s, craft));
    e.y = d.y + 22;
    try has(manual.prompt(s, craft, &words), "Sedate");
    try manual.work(s, craft);
    try t.expectEqual(initial + fee, s.ops.stats.work_cost);
    try t.expectEqual(park.animals.DS.DS_SLEEP, d.state);
    e.x = 124;
    for ([_]f64{ 6.99, 7, 16, 16.01 }, [_][]const u8{ "Hover higher", "Lift", "Lift", "Hover lower" }) |height, label| {
        e.y = d.y + height;
        try has(manual.prompt(s, craft, &words), label);
        if (height < 7 or height > 16) try t.expectError(error.NoWorkHere, manual.work(s, craft));
    }
    e.y = d.y + 12;
    try manual.work(s, craft);
    try t.expect(d.has(park.spatial.CARRIED));
    try close(e.y - 8, d.y);
    try t.expect(s.ops.find(craft).?.duty.job.subject.?.eql(animal));
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    try fixture.resumePark(s, saved);
    e = s.population.?.registry.get(craft).?;
    const carried = s.population.?.herd.kernel.dinoRow(animal.index);
    try t.expect(carried.has(park.spatial.CARRIED));
    e.x = -40;
    e.y = park.world.get().map.water_level + 10;
    try t.expectError(error.NoWorkHere, manual.work(s, craft));
    put(e, 131, 88);
    e.y += 14.01;
    try t.expectError(error.NoWorkHere, manual.work(s, craft));
    e.y -= 0.02;
    try has(manual.prompt(s, craft, &words), "Set down");
    try manual.work(s, craft);
    try t.expect(!carried.has(park.spatial.CARRIED));
    try t.expectEqual(initial + fee, s.ops.stats.work_cost);
    try t.expectEqual(0, s.ops.services.totals.recovered);
    try t.expectEqual(1, s.ops.services.totals.rescued);
    try ops.validate(s);
}

test "drive parity manual recovery counts an escapee delivered to its original enclosure only" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const jeep = try take(s, 29, 0);
    const e = s.population.?.registry.get(jeep).?;
    const animal = s.population.?.registry.handle(.dinosaur, 0).?;
    const m = &park.world.get().map;
    const ranger = @import("../staff/dispatch_ranger.zig");
    const home = s.population.?.herd.plans[animal.index].home;
    const exhibit = ranger.exhibit(home).?;
    try t.expect(wildlife.sedate(s, animal));
    try t.expect(wildlife.load(s, animal));
    try t.expect(wildlife.unload(s, animal, 12 * 128 + 48));
    try t.expect(wildlife.escaped(s, animal));
    const escaped = s.population.?.registry.read(animal).?;
    put(e, escaped.x, escaped.z);
    try manual.work(s, jeep);
    try t.expect(s.population.?.herd.kernel.dinoRow(animal.index).has(park.spatial.CARRIED));
    const cargo = try s.checkpoint(t.allocator);
    defer t.allocator.free(cargo);
    for ([_]bool{ true, false }) |inside| {
        try fixture.resumePark(s, cargo);
        const carrier = s.population.?.registry.get(jeep).?;
        put(carrier, -25, 10);
        try t.expectError(error.NoWorkHere, manual.work(s, jeep));
        const destination = if (inside) m.cellCenter(65, 43) else m.cellCenter(48, 12);
        put(carrier, destination.x, destination.z);
        try manual.work(s, jeep);
        const released = s.population.?.registry.read(animal).?;
        const cell = m.cellOf(released.x, released.z);
        try t.expectEqual(inside, exhibit == m.regionOf(cell.x, cell.z));
        try t.expectEqual(inside, !wildlife.escaped(s, animal));
        try t.expectEqual(@as(u32, @intFromBool(inside)), s.ops.services.totals.recovered);
        try t.expectEqual(1, s.ops.services.totals.rescued);
        try ops.validate(s);
    }
}

test "drive parity repair prioritizes the restaurant, then the closest fence strictly inside eight meters" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const grid = @import("../../world/edit_fence.zig");
    const edit = @import("../../world/edit.zig");
    const fence = @import("../staff/operation_fence.zig");
    const advice = @import("../advisers/adviser_safety.zig");
    const truck = try take(s, 30, 0);
    const e = s.population.?.registry.get(truck).?;
    const a = grid.Edge{ .axis = .x, .x = 66, .z = 30 };
    const b = grid.Edge{ .axis = .x, .x = 68, .z = 30 };
    try edit.damageFence(s, a, 40);
    try edit.damageFence(s, b, 10000);
    s.buildings.rows.items[s.buildings.index(12).?].broken = true;
    var buf: [256]u8 = undefined;
    const cash = s.economy.?.cash;
    const work = s.ops.stats.work_cost;
    put(e, 133, 56);
    const hint = manual.prompt(s, truck, &buf);
    try has(hint, "Fix Restaurant #12");
    try has(hint, "($100)");
    try manual.work(s, truck);
    try t.expectEqual(1, s.ops.stats.repaired);
    try t.expect(!advice.needsContractor(s, s.buildings.get(12).?));
    try t.expectEqual(cash - 100, s.economy.?.cash);
    try t.expect(fence.needed(s, @intCast(a.id())) and fence.needed(s, @intCast(b.id())));
    try has(manual.prompt(s, truck, &buf), "($30)");
    try manual.work(s, truck);
    try t.expect(!fence.needed(s, @intCast(a.id())) and fence.needed(s, @intCast(b.id())));
    try t.expectEqual(1, s.ops.mended);
    put(e, 137, 52);
    try t.expectError(error.NoWorkHere, manual.work(s, truck));
    put(e, 137, 52.01);
    try has(manual.prompt(s, truck, &buf), "Mend the fence");
    try manual.work(s, truck);
    try t.expect(!fence.needed(s, @intCast(b.id())));
    try t.expectError(error.NoWorkHere, manual.work(s, truck));
    try t.expectEqual(2, s.ops.mended);
    try t.expectEqual(cash - 160, s.economy.?.cash);
    try t.expectEqual(work + 160, s.ops.stats.work_cost);
}

test "drive parity pilot relieves a dispatched medic and brings the same two people to the clinic once" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const id = try fixture.helipad(s);
    const guest = try fixture.firstCouple(s);
    const h = try take(s, id, 0);
    const task = try ops.requestAs(s, .{ .task = .medical, .subject = guest }, .heart);
    while (s.ops.request(task).?.worker == null and s.time.tick < 1260) try s.step();
    const medic = s.ops.request(task).?.worker orelse return error.NoResponder;
    try t.expectEqual(.medic, s.population.?.registry.read(medic).?.role);
    const patient = s.population.?.registry.read(guest).?;
    const e = s.population.?.registry.get(h).?;
    put(e, patient.x, patient.z);
    try manual.work(s, h);
    try t.expect(s.ops.request(task).?.worker.?.eql(h));
    try t.expectEqual(0, s.ops.find(medic).?.duty.job.order);
    try t.expectEqual(2, s.ops.find(h).?.duty.seats);
    const door = station.pad(s, 19);
    put(e, door.x, door.z);
    try manual.work(s, h);
    try t.expectEqual(0, s.ops.find(h).?.duty.seats);
    try t.expectEqual(1, s.ops.stats.treated);
    try t.expectEqual(1, s.ops.services.totals.flown);
    try t.expect(s.ops.request(task) == null);
    try t.expectError(error.NoWorkHere, manual.work(s, h));
    try ops.validate(s);
}

test "drive parity dismount uses the clear side and completes a critical case once with and without a route" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const guest = try fixture.firstCouple(s);
    try t.expect(try ops.emergency(s, guest, .heart));
    const h = try take(s, 19, 0);
    const e = s.population.?.registry.get(h).?;
    const patient = s.population.?.registry.get(guest).?;
    // A path along the restaurant wall. Facing the clinic, the driver's
    // left door opens into the building. No road reaches the clinic.
    put(patient, 129, 53);
    put(e, 129, 53);
    s.owner.driver_yaw = std.math.pi;
    try manual.work(s, h);
    const order = s.ops.find(h).?.duty.job.order;
    try t.expectEqual(2, s.ops.find(h).?.duty.seats);
    e.vz = 1;
    try t.expectError(error.StopFirst, ride.leave(s));
    e.vz = 0;
    const m = &park.world.get().map;
    try t.expect(m.isBuilt(65, 26) and m.isWalkable(63, 26));
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    try ride.leave(s);
    try t.expectEqual(.foot, s.owner.mode);
    try t.expect(s.owner.x < 128);
    try t.expectEqual(1, s.ops.stats.treated);
    try t.expectEqual(1, s.ops.services.totals.onsite);
    try t.expectEqual(0, s.ops.find(h).?.duty.seats);
    try t.expect(s.ops.request(order) == null);
    try ops.validate(s);

    // Repeat at the clinic's actual parking place. Keep both riders
    // on board until the automatic medic has completed the handover.
    try fixture.resumePark(s, saved);
    const base = s.ops.find(h).?.duty.base;
    const curb = @import("../staff/staff_walk.zig").center(m, base);
    const driver = s.population.?.registry.get(h).?;
    put(driver, curb.x, curb.z);
    manual.follow(s, h);
    try ride.leave(s);
    try t.expectEqual(.foot, s.owner.mode);
    try t.expectEqual(order, s.ops.find(h).?.duty.job.order);
    try t.expect(s.ops.find(h).?.duty.job.subject.?.eql(guest));
    try t.expectEqual(2, s.ops.find(h).?.duty.seats);
    while (s.time.tick < 2700 and s.ops.request(order) != null) try s.step();
    try t.expectEqual(1, s.ops.stats.treated);
    try t.expectEqual(0, s.ops.services.totals.onsite);
    try t.expectEqual(0, s.ops.find(h).?.duty.seats);
    try t.expect(s.ops.request(order) == null);
    try ops.validate(s);
}

test "drive parity balloon shares the family flight, stays outside the fabric and returns the owner on foot" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    _ = try fixture.firstCouple(s);
    const rides = @import("../visitors/attractions.zig");
    const service = @import("../visitors/visitor_service.zig");
    const prep = @import("../visitors/visitor_decisions.zig");
    try prep.prepare(s);
    const i = s.buildings.index(14).?;
    const door = s.visits.loads.items[i].door;
    const family = &s.visits.parties.items[0];
    family.goal = .{ .service = .view, .lot = 14, .cell = door };
    const purse = family.purse;
    try service.arrived(s, family);
    try prep.prepare(s);
    try service.serve(s, family, 0);
    try t.expectEqual(.riding, family.phase);
    try t.expectEqual(120, purse - family.purse);
    const end = family.due - 75;
    try t.expectEqual(s.time.tick + 120, s.buildings.get(14).?.flight.?.start);
    const from = @import("../staff/staff_walk.zig").center(&park.world.get().map, door);
    const to = station.pad(s, 14);
    try owner.place(s, from.x, from.z, std.math.atan2(to.x - from.x, to.z - from.z));
    const pad = rides.balloonPosition(s, 14).?;
    try s.submit(.{ .owner = .use });
    try t.expectEqual(.balloon, s.owner.mode);
    try t.expectEqual(end, s.buildings.get(14).?.flight.?.end);
    const takeoff = s.buildings.get(14).?.flight.?.start;
    try t.expectEqual(s.time.tick + 45, takeoff);
    try t.expectEqual(end, family.due);
    for (family.people()) |person| try close(@as(f64, @floatFromInt(end - s.time.tick)) / 15, person.row(&s.visitors)[park.guests.WAIT]);
    try close(pad[0] - 0.5, s.owner.x);
    try close(pad[1] + 1.77, s.owner.y + s.owner.eye());
    try close(pad[2] + 0.59, s.owner.z);
    while (s.time.tick < takeoff + 380) try s.step();
    try t.expect(!rides.canBoard(s, 14));
    try t.expect(s.owner.y > pad[1] + 25);
    try t.expectError(error.WaitUntilLanding, s.submit(.{ .owner = .use }));
    try t.expectError(error.ExitFirst, s.submit(.{ .owner = .map }));
    const save = try s.checkpoint(t.allocator);
    defer t.allocator.free(save);
    try fixture.resumePark(s, save);
    try t.expectEqual(.balloon, s.owner.mode);
    try t.expectEqual(end, s.buildings.get(14).?.flight.?.end);
    var control = walk.Controls{};
    var camera = @import("../../presentation/rendering/camera.zig").Orbit{ .target = @splat(0), .distance = 25, .extent = 256 };
    for ([_]f32{ 2, 4.6, 11 }) |width| {
        control.width = width;
        for ([_]f64{ -1.47, -0.90, -0.30, 0 }) |pitch| {
            s.owner.first = false;
            s.owner.pitch = pitch;
            control.orient(s, &camera);
            try t.expect(camera.pitch <= 0.56 and camera.distance >= 5.4);
            s.owner.first = true;
            control.orient(s, &camera);
            try close(0, camera.distance);
            try close(-pitch, camera.pitch);
        }
    }
    while (s.time.tick < end + 2) try s.step();
    try t.expectEqual(.foot, s.owner.mode);
    try close(s.owner.x, from.x);
    try close(s.owner.z, from.z);
    try t.expectEqual(pad, rides.balloonPosition(s, 14).?);
    try t.expect(s.visits.parties.items[0].phase != .riding);
    try s.submit(.{ .owner = .map });
}

test "drive parity pilot takes the loaded sling without losing the passenger seat above roofs" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const id = try fixture.helipad(s);
    const h = try take(s, id, 0);
    const e = s.population.?.registry.get(h).?;
    const animal = positionAnimal(s, 0, 131, 88);
    _ = positionAnimal(s, 1, 153, 70);
    try t.expect(wildlife.sedate(s, animal));
    put(e, 131, 88);
    e.y += 9;
    try manual.work(s, h);
    const order = s.ops.find(h).?.duty.job.order;
    try t.expect(s.population.?.herd.kernel.dinoRow(animal.index).has(park.spatial.CARRIED));
    const over = station.pad(s, 12);
    put(e, over.x, over.z);
    e.y += 27;
    manual.follow(s, h);
    try s.submit(.{ .owner = .pilot });
    try t.expectEqual(.ride, s.owner.mode);
    try t.expectError(error.PilotBusy, ride.leave(s));
    try t.expectEqual(order, s.ops.find(h).?.duty.job.order);
    s.owner.first = false;
    var control = walk.Controls{};
    var camera = @import("../../presentation/rendering/camera.zig").Orbit{ .target = @splat(0), .distance = 25, .extent = 256 };
    control.orient(s, &camera);
    try t.expect(camera.distance >= 15);
    const save = try s.checkpoint(t.allocator);
    defer t.allocator.free(save);
    try fixture.resumePark(s, save);
    try t.expectEqual(.ride, s.owner.mode);
    while (s.time.tick < 2950 and s.owner.mode == .ride) try s.step();
    try t.expectEqual(.fly, s.owner.mode);
    try t.expect(!s.population.?.herd.kernel.dinoRow(animal.index).has(park.spatial.CARRIED));
    try t.expect(s.ops.request(order) == null);
    try t.expectEqual(1, s.ops.services.totals.rescued);
    try ops.validate(s);
}

test "drive parity cold gun waits for power, cuts off on release and stays safe on foot" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const id = try fixture.helipad(s);
    const h = s.ops.at(id, 0).?.duty.person;
    const g = &s.story.gun;
    try t.expectError(error.FlyHelicopter, gun.toggle(s));
    try s.submit(.{ .owner = .{ .take = h } });
    try t.expectError(error.GunSafe, gun.trigger(s, 1));
    try gun.toggle(s);
    try t.expect(!gun.ready(s));
    try gun.trigger(s, 80);
    for (0..44) |_| {
        try s.step();
        try t.expect(!g.firing);
    }
    for (0..3) |_| try s.step();
    try t.expect(g.firing and g.held > 0);
    try t.expect(g.strike[0] != 0 or g.strike[2] != 0);
    gun.controls(s, false, 0);
    try t.expect(!g.firing and g.held == 0);
    gun.controls(s, true, 0);
    try s.step();
    try t.expect(g.firing);
    try gun.toggle(s);
    try t.expect(!g.armed and !g.firing and g.held == 0);
    try ride.leave(s);
    try t.expectEqual(.foot, s.owner.mode);
    try t.expectError(error.GunSafe, gun.trigger(s, 1));
}

test "drive parity detached mechanics and security answer by name without abandoning the parked vehicle" {
    const interaction = @import("interaction.zig");
    for ([_]bool{ false, true }) |security| {
        var f = try fixture.Park.init();
        defer f.deinit();
        const s = &f.s;
        const id = try ops.request(s, .{ .task = if (security) .security else .repair, .lot = if (security) 12 else 6 });
        while (s.time.tick < 1700 and s.ops.request(id).?.worker == null) try s.step();
        const h = s.ops.request(id).?.worker orelse return error.Unassigned;
        const role = s.ops.find(h).?.duty.post.role;
        try t.expectEqual(if (security) entities.Role.security else .maintenance, role);
        while (s.time.tick < 2100 and !s.ops.find(h).?.crew.onFoot()) try s.step();
        const person = s.ops.find(h).?.crew;
        errdefer std.debug.print("Detached {s} stage {s} tick={d}\n", .{ @tagName(role), @tagName(person.stage), s.time.tick });
        try t.expectEqual(.walking, person.stage);
        try t.expect(!manual.canTake(s, h));
        try t.expectError(error.VehicleUnavailable, s.submit(.{ .owner = .{ .take = h } }));
        for (0..12) |_| try s.step();
        const step = s.ops.find(h).?.crew;
        try owner.place(s, step.x, step.z, 0);
        const talk = interaction.target(s) orelse return error.NoTalkPrompt;
        try t.expectEqual(.worker, talk.kind);
        try t.expect(talk.h.?.eql(h));
        var line: [168]u8 = undefined;
        const words = talk.promptKeys(&line, "J", "V");
        try has(words, "J");
        try has(words, names.staff(s, h).?.first);
        try has(words, names.staff(s, h).?.last);
        try s.submit(.{ .owner = .use });
        try t.expect(s.owner.boosted(h, s.time.tick));
        try s.submit(.{ .owner = .map });
        while (s.time.tick < 3900 and s.ops.find(h).?.duty.phase != .idle) try s.step();
        try t.expectEqual(.idle, s.ops.find(h).?.duty.phase);
        try t.expect(s.ops.request(id) == null);
        try t.expect(manual.canTake(s, h));
        try ops.validate(s);
    }
}

test "drive parity a stop without service refuses a wait and a waiting owner can leave before demolition" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const stop = s.network.stop(33).?;
    const from = @import("../staff/staff_walk.zig").center(&park.world.get().map, stop.walk);
    const to = station.pad(s, 33);
    try owner.place(s, from.x, from.z, std.math.atan2(to.x - from.x, to.z - from.z));
    try s.submit(.{ .owner = .use });
    try t.expectEqual(33, s.owner.lot);
    try s.submit(.{ .staff = .{ .role = .bus_depot, .count = 0 } });
    try s.step();
    try t.expectEqual(0, s.owner.lot);
    try t.expectError(error.NoBusService, s.submit(.{ .owner = .use }));
    try t.expect(s.owner.vehicle == null);
    try s.submit(.{ .owner = .map });
    try s.submit(.{ .demolish = 33 });
    try s.step();
    try t.expect(s.network.stop(33) == null);
    try ops.validate(s);
}

// Fill the same entrance during a single arrival interval. The normal
// market still draws the party sizes, members, budgets and names.
fn rush(s: *Sim) !void {
    s.visits.forecast.?.cap = 40;
    s.visits.forecast.?.tick = s.time.tick;
    s.visits.stats.credit = 40;
    try @import("../visitors/visitor_people.zig").arrivals(s);
}

test "drive parity safari keeps families together and refuses early exits at the station boundary" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    _ = try fixture.firstCouple(s);
    try rush(s);
    const lot = s.ops.stations.items[0].lot;
    const jeep = s.ops.at(lot, 0).?.duty.person;
    try s.submit(.{ .owner = .{ .take = jeep } });
    try @import("../visitors/visitor_decisions.zig").prepare(s);
    const door = s.visits.loads.items[s.buildings.index(lot).?].door;
    const dest = @import("../staff/staff_walk.zig").center(&park.world.get().map, door);
    var queued: u32 = 0;
    for (s.visits.parties.items) |*party| {
        party.goal = .{ .service = .tour, .lot = lot, .cell = door };
        try @import("../visitors/visitor_service.zig").arrived(s, party);
        queued += party.size;
        if (queued > 6) break;
    }
    try t.expect(queued > 6);
    try manual.work(s, jeep);
    const count = s.ops.find(jeep).?.duty.seats;
    try t.expect(count > 0 and count <= 6);
    var loaded: u32 = 0;
    for (s.visits.parties.items) |*party| {
        if (party.phase == .queuing) {
            try t.expect(loaded + party.size > 6);
            break;
        }
        if (party.phase != .riding) continue;
        for (party.people()) |person| {
            try t.expect(s.population.?.registry.read(person.handle).?.vehicle.?.eql(jeep));
        }
        loaded += party.size;
    }
    try t.expectEqual(count, loaded);
    const e = s.population.?.registry.get(jeep).?;
    const here = @import("../staff/staff_walk.zig").center(&park.world.get().map, s.ops.station(lot).?.access);
    put(e, here.x, here.z + 9.01);
    try t.expectError(error.NoWorkHere, manual.work(s, jeep));
    try t.expectEqual(count, s.ops.find(jeep).?.duty.seats);
    put(e, here.x, here.z + 9);
    s.owner.velocity = 1;
    try t.expectError(error.NoWorkHere, manual.work(s, jeep));
    s.owner.velocity = 0;
    try manual.work(s, jeep);
    try t.expectEqual(1, s.ops.stats.tours);
    try t.expectEqual(count, s.ops.stats.safari_guests);
    const guest = s.population.?.registry.read(s.visits.parties.items[0].leader()).?;
    try t.expect(guest.vehicle == null);
    try close(dest.x, guest.x);
    try close(dest.z, guest.z);
    try ops.validate(s);
}

test "drive parity full bus seats a commuter with whole parties and reports the nearest requested stop" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const mark = @import("../staff/staff_walk.zig");
    const doors = @import("../vehicles/bus_doors.zig");
    const via = s.buildings.next_id;
    try s.submit(.{ .build = .{ .type = "bus_stop", .x = 79, .z = 16, .rotation = 1 } });
    try s.submit(.{ .staff = .{ .role = .bus_depot, .count = 1 } });
    const first = try fixture.firstCouple(s);
    try rush(s);
    while (s.time.tick < 1600 and s.network.stop(via) == null) try s.step();
    try t.expect(s.network.stop(via) != null);
    const group = try fixture.waitingGroup(s, 0, 32, via);
    const employee = try fixture.queueRelief(s, s.ops.inTransit(group).?.*);
    var seats: u16 = 3;
    for (s.visits.parties.items[1..], 1..) |p, i| {
        if (seats + p.size > doors.capacity) continue;
        _ = try fixture.waitingGroup(s, i, 32, 33);
        seats += p.size;
        if (seats == doors.capacity) break;
    }
    try t.expectEqual(doors.capacity, seats);
    const m = &park.world.get().map;
    const a = s.ops.at(31, 0).?;
    const h = a.duty.person;
    const bus = s.population.?.registry.get(h).?;
    var departure = mark.center(m, s.network.stop(32).?.road);
    departure.x += 1;
    mark.place(bus, departure);
    a.duty.motor.yaw = 0;
    a.duty.motor.oriented = true;
    try s.submit(.{ .owner = .{ .take = h } });
    var hold: u64 = 0;
    var peak: f64 = 0;
    for (0..450) |_| {
        try s.step();
        const current = s.ops.find(h).?;
        if (doors.holding(s, &current.duty)) hold += 1;
        peak = @max(peak, doors.openness(s, &current.duty));
        if (manual.requests(s, h).aboard == doors.capacity and doors.openness(s, &current.duty) == 0) break;
    }
    const requests = manual.requests(s, h);
    try t.expect(hold > 0 and peak == 1);
    try t.expectEqual(doors.capacity, requests.aboard);
    try t.expectEqual(1, requests.staff);
    try t.expectEqual(via, requests.stop);
    try t.expectEqual(3, requests.people);
    const nearer = mark.center(m, s.network.stop(via).?.road);
    try close(std.math.hypot(nearer.x - departure.x, nearer.z - departure.z), requests.meters);
    try t.expectEqualStrings("N", requests.direction);
    const cabin = s.ops.find(h).?.cabin;
    try t.expect(cabin.contains(first) and cabin.contains(employee));
    var aisle: usize = 0;
    for (cabin.places, 0..) |slot, i| {
        const current = slot orelse return error.EmptySeat;
        const person = s.population.?.registry.read(current).?;
        try t.expect(person.vehicle.?.eql(h));
        const pos = ride.passenger(.bus, i).?;
        try t.expect(!std.meta.eql(pos, ride.driver(.bus, true)));
        try t.expect(!std.meta.eql(pos, ride.driver(.bus, false)));
        if (pos.standing) aisle += 1;
    }
    try t.expectEqual(6, aisle);
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    try fixture.resumePark(s, saved);
    try @import("../staff/staff_roster.zig").ensureRoutes(s);
    try t.expectEqualDeep(cabin, s.ops.find(h).?.cabin);
    try t.expectEqualDeep(requests, manual.requests(s, h));
    try ops.validate(s);
}

test "drive parity balloon honors a late rider and a full basket launches without an extra wait" {
    const rides = @import("../visitors/attractions.zig");
    const service = @import("../visitors/visitor_service.zig");
    const prep = @import("../visitors/visitor_decisions.zig");
    for ([_]usize{ 0, 1, 3 }) |count| {
        var f = try fixture.Park.init();
        defer f.deinit();
        const s = &f.s;
        _ = try fixture.firstCouple(s);
        try rush(s);
        try prep.prepare(s);
        const i = s.buildings.index(14).?;
        const door = s.visits.loads.items[i].door;
        for (0..count) |n| {
            const p = &s.visits.parties.items[n];
            p.goal = .{ .service = .view, .lot = 14, .cell = door };
            const purse = p.purse;
            try service.arrived(s, p);
            try prep.prepare(s);
            try service.serve(s, p, n);
            try t.expectEqual(.riding, p.phase);
            try t.expectEqual(@as(u32, p.size) * 60, purse - p.purse);
        }
        if (count == 1) {
            const before = s.time.tick;
            while (s.time.tick < before + 105) try s.step();
        }
        try t.expect(rides.canBoard(s, 14));
        rides.boardOwner(s, 14);
        const flight = s.buildings.get(14).?.flight.?;
        const expected: u64 = switch (count) {
            0 => 45,
            1 => 15,
            else => 1,
        };
        try t.expectEqual(expected, flight.start - s.time.tick);
        try t.expect(s.buildings.next_due <= flight.start);
        for (s.visits.parties.items[0..count]) |p| try t.expectEqual(flight.end, p.due);
        while (s.time.tick < flight.start) try s.step();
        try t.expect(!rides.canBoard(s, 14));
    }
}
