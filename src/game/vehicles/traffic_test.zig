//! Roadside, shared-lane and garage movements using the same actors
//! and simulation as regular dispatch.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const fixture = @import("../staff/operation_test.zig");
const ops = @import("../staff/operations.zig");
const motor = @import("../player/owner_motor.zig");
const close = @import("../player/drive_test.zig").close;

test "drive parity two roadless garages reverse and dock in their own bays at every rotation" {
    const garage = @import("../vehicles/vehicle_garage.zig");
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    try s.submit(.{ .grant = 100000 });
    try s.submit(.{ .edit = &.{
        .{ .tool = .level, .x = 89, .z = 55, .width = 21, .depth = 21, .amount = 2 },
        .{ .tool = .clear, .x = 89, .z = 55, .width = 21, .depth = 21 },
    } });
    const initial = try s.checkpoint(t.allocator);
    defer t.allocator.free(initial);
    const m = &park.world.get().map;
    for ([_]u32{ 29, 30 }) |lot| {
        for (0..4) |r| {
            try fixture.resumePark(s, initial);
            errdefer std.debug.print("Garage {d} rotation {d}\n", .{ lot, r });
            try s.submit(.{ .relocate = .{ .id = lot, .x = 97, .z = 63, .rotation = @intCast(r) } });
            for (0..2) |slot| {
                const d = &s.ops.at(lot, @intCast(slot)).?.duty;
                const bay = garage.forPost(s, d.post) orelse return error.MissingBay;
                const e = s.population.?.registry.get(d.person).?;
                errdefer std.debug.print("slot {d} {s} at {d:.2},{d:.2}, bay {d:.2},{d:.2}\n", .{ slot, @tagName(d.phase), e.x, e.z, bay.spot.x, bay.spot.z });
                const cell = m.cellOf(bay.line.x, bay.line.z);
                try t.expect(!m.isRoad(cell.x, cell.z));
                try t.expect(bay.parked(e));
                try s.submit(.{ .owner = .{ .take = d.person } });
                const back = std.math.hypot(bay.spot.x - bay.line.x, bay.spot.z - bay.line.z);
                for (0..240) |_| {
                    const out = std.math.hypot(e.x - bay.spot.x, e.z - bay.spot.z);
                    if (out >= back - 0.8) break;
                    motor.drive(s, e, .{ .forward = -1, .side = if (out < 4) 1 else 0 });
                    try close(0, park.map.wrapPi(s.owner.driver_yaw - bay.heading));
                }
                try t.expect(std.math.hypot(e.x - bay.line.x, e.z - bay.line.z) <= 0.81);
                for (0..90) |_| {
                    motor.drive(s, e, .{ .forward = if (s.owner.velocity < -0.20) 1 else 0 });
                    if (s.owner.velocity == 0) break;
                }
                try t.expectEqual(0, s.owner.velocity);
                try s.submit(.{ .owner = .map });
                const end = s.time.tick + 450;
                while (s.time.tick < end and !bay.parked(e)) {
                    const x = e.x;
                    const z = e.z;
                    try s.step();
                    try t.expect(std.math.hypot(e.x - x, e.z - z) < 0.75);
                }
                try t.expect(bay.parked(e));
                while (s.time.tick < end and d.phase != .idle) try s.step();
                try t.expectEqual(.idle, d.phase);
                try ops.validate(s);
            }
        }
    }
}

const walk = @import("../staff/staff_walk.zig");
const actor = @import("../staff/operation_records.zig").Actor;
const travel = @import("vehicle_travel.zig");
const car = @import("vehicle_motion.zig");
const g = park.guests;

fn causeway(m: *park.map.Map, deck: f32) void {
    for (87..114) |x| for (55..76) |z| {
        const id: i32 = @intCast(z * 128 + x);
        if ((z == 65 and x >= 89 and x <= 111) or (x == 93 and z >= 60 and z < 65)) {
            _ = m.setCell(id, park.map.ROAD | park.map.WATER, park.map.BRIDGE_ROAD, 0, deck, false);
        } else _ = m.setCell(id, park.map.WATER, 0, 0, 0, false);
    };
}

// Pin only the approaches, so the two assigned mechanics meet on the
// same path. Keep the regular drivers, route fallback, guests and events.
const Lane = enum { crowd, pinch, severed, standoff, jammed };
fn encounter(lane: Lane) !void {
    // The reloaded park reads its map from the saved bytes.
    var saved: []u8 = &.{};
    defer t.allocator.free(saved);
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const m = &park.world.get().map;
    const reg = &s.population.?.registry;
    try s.submit(.{ .grant = 100000 });
    try s.submit(.{ .edit = &.{
        .{ .tool = .level, .x = 87, .z = 55, .width = 27, .depth = 21, .amount = 2 },
        .{ .tool = .clear, .x = 87, .z = 55, .width = 27, .depth = 21 },
    } });
    if (lane == .crowd) {
        // Crews may cross a five-tile path but cannot follow its long axis.
        try s.submit(.{ .edit = &.{
            .{ .tool = .path, .x = 91, .z = 62, .width = 5, .depth = 7 },
            .{ .tool = .path, .x = 105, .z = 62, .width = 5, .depth = 7 },
        } });
    } else try s.submit(.{ .edit = &.{.{ .tool = .path, .x = 88, .z = 65, .width = 25 }} });
    const first = try ops.request(s, .{ .task = .repair, .lot = 6 });
    const second = try ops.request(s, .{ .task = .repair, .lot = 12 });
    while (s.time.tick < 1800 and (s.ops.request(first).?.worker == null or s.ops.request(second).?.worker == null)) try s.step();
    var a = s.ops.find(s.ops.request(first).?.worker orelse return error.MissingFirst).?;
    var b = s.ops.find(s.ops.request(second).?.worker orelse return error.MissingSecond).?;
    var drivers = [_]*actor{ a, b };
    _ = try fixture.firstCouple(s);
    const line = 65 * 128;
    const lateral = 131;
    for (drivers, 0..) |driver, i| {
        try t.expectEqual(.maintenance, driver.duty.post.role);
        driver.stop();
        driver.crew = .{};
        var tiles: [20]i32 = undefined;
        for (&tiles, 0..) |*cell, j| {
            const step: i32 = @intCast(j + 1);
            cell.* = line + if (i == 0) 90 + step else 110 - step;
        }
        const body = reg.get(driver.duty.person).?;
        walk.place(body, walk.center(m, if (i == 0) line + 90 else line + 110));
        body.visible = true;
        try driver.path.set(s.allocator, &tiles);
        driver.duty.job.cell = tiles[tiles.len - 1];
        driver.duty.phase = .outbound;
        driver.duty.motor = .{};
    }
    var east = reg.get(a.duty.person).?;
    var west = reg.get(b.duty.person).?;
    if (lane == .pinch) {
        for (97..104) |x| {
            const middle: i32 = @intCast(line + x);
            for ([_]i32{ -128, 128 }) |off| _ = m.setCell(middle + off, park.map.WATER, 0, 0, 0, false);
        }
    }
    if (lane == .standoff or lane == .jammed) {
        // A one-lane causeway with a dead-end spur three cells from the
        // east-bound truck's start. No other way round exists.
        causeway(m, @floatCast(east.y));
    }
    if (lane == .severed) {
        for (0..128) |z| _ = m.setCell(@intCast(z * 128 + 100), park.map.BUILT, 0, 0, 0, false);
        west.visible = false;
    }
    const people = &s.visitors;
    const k = &people.kernel;
    const positions = [_]f32{ 185, 188, 191, 211, 214, 217 };
    var queue: [positions.len]u32 = undefined;
    if (lane == .crowd) {
        s.visits.forecast.?.cap = 40;
        s.visits.forecast.?.tick = s.time.tick;
        s.visits.stats.credit = 40;
        try @import("../visitors/visitor_people.zig").arrivals(s);
        try t.expect(s.visits.parties.items.len >= queue.len);
        for (&queue, positions, s.visits.parties.items[0..queue.len]) |*entry, x, party| {
            const id = party.leader().index;
            entry.* = id;
            k.place(id, &.{ .x = x, .y = 2, .z = lateral });
            k.setF(id, g.STATE, g.S_QUEUE);
            k.setF(id, g.WAIT, 60);
            k.setF(id, g.FLAGS, g.USED | g.IN_PARK | g.FIRM);
            try t.expect(m.isVisitorCell(@intFromFloat(x / 2), 65));
        }
        try s.population.?.sync(people);
    }
    s.events.clear();
    var peak: [positions.len]f64 = @splat(0);
    var done = [_]bool{ false, lane == .severed };
    var crossed = false;
    var alerts: usize = 0;
    var blocked = false;
    const reroutes = s.ops.stats.reroutes;
    const fail = s.ops.stats.blocked;
    const start = s.time.tick;
    errdefer std.debug.print("{s} in {d} ticks trucks ({d:.2},{d:.2}) and ({d:.2},{d:.2}), reroutes {d}, blocked {d}, alerts {d}, guest sidesteps {any}\n", .{ @tagName(lane), s.time.tick - start, east.x, east.z, west.x, west.z, s.ops.stats.reroutes - reroutes, s.ops.stats.blocked - fail, alerts, peak });
    var farthest = east.x;
    var backed = false;
    var reloaded = false;
    var stopper: ?@TypeOf(a.duty.person) = null;
    const ticks: usize = if (lane == .standoff or lane == .jammed) 1200 else 510;
    var used: usize = 0;
    for (0..ticks) |_| {
        used += 1;
        _ = try s.time.step();
        for (drivers, 0..) |driver, i| {
            if (done[i]) continue;
            switch (travel.drive(s, driver)) {
                .blocked => blocked = true,
                .arrived => done[i] = true,
                else => {},
            }
        }
        while (s.events.pop()) |ev| {
            if (ev.kind == .trip_blocked and !ev.history_only) alerts += 1;
        }
        if (blocked or (done[0] and done[1])) break;
        try s.population.?.traffic(people);
        people.step(@import("../../integration/clock.zig").TICK);
        try s.population.?.sync(people);
        if (lane == .jammed and stopper == null and a.yield.stage == .backing) {
            // A broken-down truck now stands behind the one backing up.
            const p = walk.center(m, line + 95);
            stopper = try s.population.?.registry.create(.vehicle, .{ .x = p.x, .y = east.y, .z = p.z, .role = .maintenance, .half_width = car.halfWidth(.maintenance) });
        }
        if (lane == .standoff and !reloaded and a.yield.stage == .backing and a.yield.at > 0) {
            // Save and reload halfway back. The reverse leg carries on.
            reloaded = true;
            const before = a.yield;
            try ops.validate(s);
            saved = try s.checkpoint(t.allocator);
            const keys = [_]@TypeOf(a.duty.person){ a.duty.person, b.duty.person };
            try fixture.resumePark(s, saved);
            a = s.ops.find(keys[0]).?;
            b = s.ops.find(keys[1]).?;
            drivers = .{ a, b };
            east = s.population.?.registry.get(keys[0]).?;
            west = s.population.?.registry.get(keys[1]).?;
            // Cells set directly on the map are not part of the capture.
            causeway(m, @floatCast(west.y));
            try t.expectEqualDeep(before, a.yield);
            try ops.validate(s);
        }
        if (lane == .crowd) for (queue, &peak) |id, *side| {
            side.* = @max(side.*, @abs(k.getF(id, g.SZ) - lateral));
        };
        farthest = @max(farthest, east.x);
        if (farthest - east.x > 4) backed = true;
        if (lane == .standoff or lane == .jammed) {
            // The spur turns one body crosswise. Compare boxes round each
            // body at its own heading.
            var reach: [2][2]f64 = undefined;
            for (drivers, &reach) |driver, *r| {
                const yaw = driver.duty.motor.yaw;
                const long = car.bodyLength(.maintenance) * 0.5;
                const wide = car.halfWidth(.maintenance);
                r.* = .{ @abs(@sin(yaw)) * long + @abs(@cos(yaw)) * wide, @abs(@cos(yaw)) * long + @abs(@sin(yaw)) * wide };
            }
            if (@abs(east.x - west.x) < reach[0][0] + reach[1][0]) {
                crossed = true;
                try t.expect(@abs(east.z - west.z) >= reach[0][1] + reach[1][1]);
            }
        } else if (lane != .severed and @abs(east.x - west.x) < car.bodyLength(.maintenance)) {
            crossed = true;
            try t.expect(@abs(east.z - west.z) >= 1.9);
        }
    }
    if (lane == .severed) {
        try t.expect(blocked and alerts == 1);
        return;
    }
    if (lane == .jammed) {
        // Nobody can make room. The crews give up as they did before
        // backing up existed, instead of trying again and again.
        try t.expect(stopper != null and blocked and used < 20 * 15 + 200);
        return;
    }
    try t.expect(done[0] and done[1] and crossed);
    try t.expectEqual(fail, s.ops.stats.blocked);
    try t.expectEqual(0, alerts);
    if (lane == .crowd) for (peak) |shift| try t.expect(shift > 1);
    if (lane == .pinch) try t.expect(s.ops.stats.reroutes > reroutes);
    if (lane == .standoff) {
        // The east-bound truck had three cells back to the spur. The other
        // had the whole causeway behind it.
        try t.expect(backed);
        try t.expectEqual(.none, a.yield.stage);
        try t.expectEqual(.none, b.yield.stage);
        try t.expect(reloaded);
    }
}

test "drive parity opposing maintenance calls clear a crowd" {
    try encounter(.crowd);
}
test "drive parity opposing maintenance calls detour around the pinch" {
    try encounter(.pinch);
}
test "drive parity opposing maintenance calls report a severed route" {
    try encounter(.severed);
}
test "drive parity opposing maintenance calls meet head on and one backs up" {
    try encounter(.standoff);
}
test "drive parity a reverse blocked from behind ends the standoff as before" {
    try encounter(.jammed);
}
