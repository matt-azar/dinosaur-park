const std = @import("std");
const t = std.testing;
const park = @import("park");
const g = park.guests;
const map = park.map;
const GuestBatch = @import("guests.zig").GuestBatch;
const continueWalks = @import("guest_routes.zig").continueWalks;
const dt = @import("../../integration/clock.zig").TICK;
const n = 40;

fn setup(count: usize) !GuestBatch {
    const m = &park.world.get().map;
    const empty: [n * n]u8 = @splat(0);
    const deck: [n * n]f32 = @splat(0);
    var heights = park.storage.host.PackedFloat32Array.fromSlice(&@as([(n + 1) * (n + 1)]f32, @splat(1)));
    defer heights.deinit();
    try t.expect(m.setHeights(&heights, n, 2));
    try t.expect(m.setCells(n, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
    var b: GuestBatch = .{
        .kernel = undefined,
        .traffic = .init(),
        .version = 9,
        .slots = count,
        .starts = 3,
        .budget = 8,
        .every = 1,
        .space = 0.6,
        .most = 0.36,
    };
    b.kernel.init();
    for (0..count) |_| {
        const id = b.kernel.add();
        b.kernel.setFlag(id, g.IN_PARK, 1);
        b.kernel.place(id, &.{ .x = 3, .y = 1, .z = 5 });
    }
    return b;
}

fn advance(batch: *GuestBatch) usize {
    var events = batch.tickEvents(dt);
    defer events.deinit();
    return continueWalks(batch, events.steps.items());
}

test "the walk uses a bridge only lengthwise, stays behind the fence and follows the deck" {
    defer park.world.shutdown();
    var b = try setup(1);
    defer b.deinit();
    const m = &park.world.get().map;
    for (1..9) |x| _ = m.setCell(@intCast(2 * n + x), map.PATH, 0, 0, 0, false);
    _ = m.setCell(2 * n + 2, map.PATH | map.WATER, map.BRIDGE_FOOT, 0, 4, false);
    _ = m.setCell(n + 2, map.PATH, 0, 0, 0, false);
    _ = m.setCell(2, map.PATH, 0, 0, 0, false);
    try t.expect(m.setEdge(1, 2 * (n + 1) + 5, map.FENCE_BASIC));
    const k = &b.kernel;
    k.setOpening(0, 1);
    try t.expectEqual(1, advance(&b));
    try t.expect(!k.crowd[0].opening);
    try t.expectEqualSlices(f32, &.{ 5, 5, 7, 5, 9, 5 }, k.routes[0].pts[0..6]);
    try t.expectEqual(3, k.getF(0, g.SX));
    try t.expectEqual(9, k.getF(0, g.ROUTE_VER));
    var deck = false;
    var again = false;
    for (1..100) |tick| {
        park.world.get().tick = tick;
        const before = k.getF(0, g.SX);
        if (advance(&b) == 1) again = true;
        const x = k.getF(0, g.SX);
        try t.expect(@abs(x - before) <= 1.4 * dt + 1e-12);
        try t.expect(x >= 3 and x <= 9);
        try t.expectEqual(m.groundY(x, 5), k.getF(0, g.SY));
        if (k.getF(0, g.SY) > 3.5) deck = true;
    }
    try t.expect(deck and again);
}

test "walks prefer a quieter destination and preserve party links and offsets" {
    defer park.world.shutdown();
    var b = try setup(3);
    defer b.deinit();
    const m = &park.world.get().map;
    for (0..5) |x| _ = m.setCell(@intCast(2 * n + x), map.PATH, 0, 0, 0, false);
    const k = &b.kernel;
    k.place(0, &.{ .x = 5.25, .y = 1, .z = 5.5 });
    k.setFlag(0, g.GROUP, 1);
    k.setF(1, g.LEADER, 0);
    k.setFlag(2, g.FROZEN, 1);
    k.place(2, &.{ .x = 1, .y = 1, .z = 5 });
    try t.expectEqual(1, advance(&b));
    try t.expectEqualSlices(f32, &.{ 7.25, 5.5, 9.25, 5.5 }, k.routes[0].pts[0..4]);
    try t.expectEqual(0, k.getF(1, g.LEADER));
    try t.expectEqual(0, k.routes[1].left());
    try t.expectEqual(0, k.routes[2].left());
}

test "a path closure cancels the obsolete route without jumping or crossing a bollard" {
    defer park.world.shutdown();
    var b = try setup(1);
    defer b.deinit();
    const m = &park.world.get().map;
    for (1..4) |x| _ = m.setCell(@intCast(2 * n + x), map.PATH, 0, 0, 0, false);
    try t.expectEqual(1, advance(&b));
    _ = m.setCell(2 * n + 2, map.PATH | map.BOLLARD, 0, 0, 0, false);
    b.version += 1;
    try t.expectEqual(0, advance(&b));
    try t.expectEqual(0, b.kernel.routes[0].left());
    try t.expectEqual(3, b.kernel.getF(0, g.SX));
    try t.expectEqual(g.S_PAUSE, g.int(b.kernel.getF(0, g.STATE)));
    try t.expect(b.kernel.getF(0, g.WAIT) > 0);
    _ = m.setCell(2 * n + 2, map.PATH, 0, 0, 0, false);
    var renewed: usize = 0;
    for (0..32) |_| renewed += advance(&b);
    try t.expectEqual(1, renewed);
}

test "a new walk crosses a road without stopping on it and yields at the curb" {
    defer park.world.shutdown();
    var b = try setup(1);
    defer b.deinit();
    const m = &park.world.get().map;
    _ = m.setCell(2 * n + 1, map.PATH, 0, 0, 0, false);
    _ = m.setCell(2 * n + 2, map.PATH | map.ROAD, 0, 0, 0, false);
    _ = m.setCell(2 * n + 3, map.PATH, 0, 0, 0, false);
    _ = m.setCell(2 * n + 4, map.PATH | map.ROAD, 0, 0, 0, false);
    b.traffic = .fromSlice(&.{ 5, 1, 0, 4, 1 });
    try t.expectEqual(1, advance(&b));
    try t.expectEqual(2, b.kernel.routes[0].left());
    for (0..10) |_| try t.expectEqual(0, advance(&b));
    try t.expectEqual(3, b.kernel.getF(0, g.SX));
    try t.expectApproxEqAbs(10 * dt, b.kernel.getF(0, g.CURB_WAIT), 1e-12);
    b.traffic.resize(0);
    _ = advance(&b);
    try t.expect(b.kernel.getF(0, g.SX) > 3);
    try t.expectEqual(0, b.kernel.getF(0, g.CURB_WAIT));
}

test "no navigation decisions for passengers, service, followers, patients or departures" {
    defer park.world.shutdown();
    var b = try setup(2);
    defer b.deinit();
    const m = &park.world.get().map;
    _ = m.setCell(2 * n + 1, map.PATH, 0, 0, 0, false);
    _ = m.setCell(2 * n + 2, map.PATH, 0, 0, 0, false);
    const k = &b.kernel;
    const events = [_]i32{ 0, g.ARRIVED, 0, g.WAITED, 0, g.REROUTE };
    for ([_]i64{ g.S_USE, g.S_QUEUE, g.S_RIDE, g.S_WAIT_BUS, g.S_DOWN, g.S_LEAVE, g.S_FLEE }) |state| {
        k.setF(0, g.STATE, @floatFromInt(state));
        try t.expectEqual(0, continueWalks(&b, &events));
        try t.expectEqual(state, g.int(k.getF(0, g.STATE)));
    }
    k.setF(0, g.STATE, g.S_WALK);
    for ([_]i64{ g.HIDDEN, g.BUS_WALK, g.FROZEN, g.DEAD, g.DOWN, g.NO_NEEDS }) |flag| {
        k.setFlag(0, flag, 1);
        try t.expectEqual(0, continueWalks(&b, &events));
        k.setFlag(0, flag, 0);
    }
    for ([_]i64{ g.LEADER, g.STANDBY }) |field| {
        k.setF(0, field, 1);
        try t.expectEqual(0, continueWalks(&b, &events));
        try t.expectEqual(1, k.getF(0, field));
        k.setF(0, field, -1);
    }
    k.remove(1);
    try t.expectEqual(0, continueWalks(&b, &.{ -1, g.ARRIVED, 1, g.WAITED, 10000, g.WAITED, 0 }));
    try t.expectEqual(0, k.routes[0].left());
    try t.expectEqual(1, continueWalks(&b, &events));
}

test "a restart partway through a walk preserves future choices without saving search data" {
    defer park.world.shutdown();
    var b = try setup(2);
    defer b.deinit();
    const world = park.world.get();
    world.seed = 73;
    for (0..n * n) |i| _ = world.map.setCell(@intCast(i), map.PATH, 0, 0, 0, false);
    b.kernel.place(0, &.{ .x = 43, .y = 1, .z = 41 });
    b.kernel.place(1, &.{ .x = 79, .y = 1, .z = 79 });
    for (0..75) |i| {
        world.tick = i;
        _ = advance(&b);
    }
    var state = std.Io.Writer.Allocating.init(t.allocator);
    defer state.deinit();
    try b.writeState(&state.writer);
    var copy = try GuestBatch.restore(state.written());
    defer copy.deinit();
    var walks: usize = 0;
    for (75..500) |i| {
        world.tick = i;
        const started = advance(&b);
        try t.expectEqual(started, advance(&copy));
        walks += started;
    }
    try t.expect(walks >= 2);
    var straight = std.Io.Writer.Allocating.init(t.allocator);
    defer straight.deinit();
    var resumed = std.Io.Writer.Allocating.init(t.allocator);
    defer resumed.deinit();
    try b.writeState(&straight.writer);
    try copy.writeState(&resumed.writer);
    try t.expectEqualSlices(u8, straight.written(), resumed.written());
}

test "a family and a queue step aside for a stopped truck and resume after a checkpoint" {
    defer park.world.shutdown();
    var b = try setup(4);
    defer b.deinit();
    const m = &park.world.get().map;
    for (1..6) |x| _ = m.setCell(@intCast(2 * n + x), map.PATH, 0, 0, 0, false);
    const k = &b.kernel;
    k.setF(0, g.STATE, g.S_WALK);
    k.setF(0, g.ROUTE_VER, b.version);
    var route = park.storage.host.PackedVector3Array.fromSlice(&.{.{ .x = 7, .z = 5 }});
    defer route.deinit();
    k.setRoute(0, &route);
    k.setF(1, g.LEADER, 0);
    k.setF(1, g.SLOTX, -0.55);
    k.setF(2, g.STATE, g.S_QUEUE);
    k.setF(2, g.WAIT, 20);
    k.setFlag(2, g.FIRM, 1);
    k.setF(3, g.STATE, g.S_DOWN);
    k.setFlag(3, g.DOWN, 1);
    b.traffic = .fromSlice(&.{ 0, 5, 0, 0, 1.1 });
    for (0..9) |_| {
        k.traffic.makeWay(0, 5, 1, 0, 1.1, 2.45, 0);
        b.step(dt);
        for (0..3) |i| {
            const r = k.d[g.ROW * i ..][0..g.ROW];
            try t.expect(@abs(r[g.SZ] - r[g.PZ]) <= dt * g.RUN_SPEED);
            try t.expectEqual(2, g.pathCell(r, m).z);
        }
    }
    try t.expect(k.getF(0, g.SZ) > 6 and k.getF(1, g.SZ) < 4 and k.getF(2, g.SZ) > 6);
    try t.expectEqual(5, k.getF(3, g.SZ));
    try t.expectEqual(1, k.routes[0].left());
    try t.expectApproxEqAbs(20 - dt * 9, k.getF(2, g.WAIT), 1e-10);

    var state = std.Io.Writer.Allocating.init(t.allocator);
    defer state.deinit();
    try b.writeState(&state.writer);
    var copy = try GuestBatch.restore(state.written());
    defer copy.deinit();
    try t.expectEqualSlices(f64, b.traffic.items(), copy.traffic.items());
    // Advance the bumper and tail through the family, then park. A
    // stopped vehicle without a fresh request must not hold the path.
    for ([_]*GuestBatch{ &b, &copy }) |run| {
        for (0..30) |i| {
            const x = @as(f64, @floatFromInt(i)) * 0.2;
            run.kernel.traffic.makeWay(x, 5, 1, 0, 1.1, 2.45, 3);
            run.step(dt);
            if (i > 3) {
                for (0..3) |id| try t.expect(@abs(run.kernel.getF(@intCast(id), g.SZ) - 5) > 1.5);
            }
        }
        for (0..70) |_| run.step(dt);
        try t.expectEqual(0, run.kernel.routes[0].left());
        try t.expectEqual(7, run.kernel.getF(0, g.SX));
        try t.expectEqual(5, run.kernel.getF(0, g.SZ));
        try t.expectEqual(0, run.kernel.getF(1, g.LEADER));
        for (0..3) |id| try t.expectEqual(0, run.kernel.flagOf(@intCast(id), g.ASIDE));
    }
    var direct = std.Io.Writer.Allocating.init(t.allocator);
    defer direct.deinit();
    var resumed = std.Io.Writer.Allocating.init(t.allocator);
    defer resumed.deinit();
    try b.writeState(&direct.writer);
    try copy.writeState(&resumed.writer);
    try t.expectEqualSlices(u8, direct.written(), resumed.written());
}

test "guests on a shared path respect fences, bollards, wet shoulders and edits while yielding" {
    defer park.world.shutdown();
    var b = try setup(1);
    defer b.deinit();
    const m = &park.world.get().map;
    const k = &b.kernel;
    _ = m.setCell(2 * n + 1, map.PATH, 0, 0, 0, false);
    try t.expect(m.setEdge(0, 3 * n + 1, map.FENCE_BASIC));
    for ([_]u8{ map.WATER, map.BUILT, map.PATH | map.BOLLARD, map.ROAD, map.TRACK, map.PATH | map.ROAD }) |blocked| {
        _ = m.setCell(n + 1, blocked, 0, 0, 0, false);
        k.place(0, &.{ .x = 3, .y = 1, .z = 5 });
        for (0..20) |_| {
            k.traffic.makeWay(6.3, 5, -1, 0, 1.1, 2.45, 0);
            b.step(dt);
            try t.expectEqual(2, m.cellOf(k.getF(0, g.SX), k.getF(0, g.SZ)).z);
        }
        try t.expect(k.getF(0, g.SZ) > 5.5);
    }
    _ = m.setCell(n + 1, map.PATH, 0, 0, 0, false);
    for (0..24) |_| {
        k.traffic.makeWay(6.3, 5, -1, 0, 1.1, 2.45, 0);
        b.step(dt);
    }
    try t.expect(k.getF(0, g.SZ) < 3.5);
    try t.expectEqual(2, g.pathCell(k.d[0..g.ROW], m).z);
    try t.expect(m.setEdge(0, 2 * n + 1, map.FENCE_BASIC));
    try t.expectEqual(1, g.pathCell(k.d[0..g.ROW], m).z);
    for (0..15) |_| b.step(dt);
    try t.expect(k.getF(0, g.SZ) < 3.5);
    try t.expectEqual(0, k.flagOf(0, g.ASIDE));
}

test "visitors clear a player-driven work vehicle from rest in either direction, then resume queuing" {
    const Simulation = @import("../simulation/simulation.zig").Simulation;
    const Population = @import("../simulation/population.zig").Population;
    const entities = @import("../simulation/entities.zig");
    const manual = @import("../vehicles/vehicle_manual.zig");
    const motion = @import("../vehicles/vehicle_motion.zig");
    const owner = @import("../player/owner.zig");

    for ([_]entities.Role{ .maintenance, .ranger, .medic, .security }) |role| for ([_]f64{ 1, -1 }) |sign| {
        defer park.world.shutdown();
        var s = Simulation{ .allocator = t.allocator, .time = .{}, .input = undefined, .scenery = undefined, .visitors = try setup(2), .population = null };
        defer s.visitors.deinit();
        s.population = try Population.empty(t.allocator);
        defer s.population.?.deinit();
        defer s.ops.deinit(t.allocator);
        const m = &park.world.get().map;
        for (1..20) |x| _ = m.setCell(@intCast(2 * n + x), map.PATH, 0, 0, 0, false);
        const reg = &s.population.?.registry;
        const body = try reg.create(.vehicle, .{ .role = role, .x = 15, .y = 1, .z = 5, .half_width = motion.halfWidth(role) });
        try s.ops.actors.append(t.allocator, .{ .duty = .{ .person = body, .post = .{ .lot = 0, .slot = 0, .role = role, .job = null }, .next_shift = 0 } });
        s.owner = .{ .mode = .drive, .vehicle = body, .driver_yaw = std.math.pi / 2.0 };
        const b = &s.visitors;
        const k = &b.kernel;
        // Put a person just past each bumper. The motor cannot start until
        // one moves, but the person on the other side should stay put.
        const gap = motion.bodyLength(role) * 0.5 + 0.6;
        for ([_]f64{ sign, -sign }, 0..) |side, id| {
            const x: f32 = @floatCast(15 + side * gap);
            _ = try reg.create(.guest, .{ .x = x, .y = 1, .z = 5 });
            k.place(@intCast(id), &.{ .x = x, .y = 1, .z = 5 });
            k.setF(@intCast(id), g.STATE, g.S_QUEUE);
            k.setF(@intCast(id), g.WAIT, 20);
            k.setFlag(@intCast(id), g.FIRM, 1);
        }
        // Expired input, a paused game and a parked driver do not produce
        // pending requests to be consumed on a later tick.
        s.owner.input = .{ .forward = sign, .ticks = 0 };
        manual.follow(&s, body);
        s.owner.input.ticks = 1;
        s.time.pause();
        manual.follow(&s, body);
        s.time.unpause();
        s.owner.input = .{};
        manual.follow(&s, body);
        try t.expectEqual(0, k.traffic.pending.len);

        for (0..55) |step| {
            s.owner.input = .{ .forward = sign, .ticks = 1 };
            try owner.advance(&s, 1);
            try manual.tick(&s, s.ops.find(body).?);
            try t.expectEqual(0, s.owner.input.ticks);
            try t.expectEqual(1, k.traffic.pending.len);
            try s.population.?.traffic(b);
            b.step(dt);
            try s.population.?.sync(b);
            if (step == 0) try t.expectEqual(0, s.owner.velocity);
            const travel = sign * (reg.read(body).?.x - 15);
            if (travel > 0.5 and travel < gap + motion.bodyLength(role) * 0.5) try t.expect(@abs(k.getF(0, g.SZ) - 5) > motion.halfWidth(role) + 0.4);
            try t.expectEqual(5, k.getF(1, g.SZ));
        }
        try t.expect(sign * (reg.read(body).?.x - 15) > gap * 2);
        try t.expectEqual(0, k.flagOf(0, g.ASIDE));
        try t.expectEqual(g.S_QUEUE, k.getF(0, g.STATE));
    };
}
test "a leader and followers on different job chunks step aside and rejoin identically" {
    if (comptime @import("builtin").single_threaded) return error.SkipZigTest;
    defer park.world.shutdown();
    var a = try setup(1024);
    defer a.deinit();
    var b = try setup(1024);
    defer b.deinit();
    const m = &park.world.get().map;
    for (1..6) |x| _ = m.setCell(@intCast(2 * n + x), map.PATH, 0, 0, 0, false);
    for ([_]*GuestBatch{ &a, &b }, [_]usize{ 1, 4 }) |batch, threads| {
        try park.jobs.start(std.testing.io, threads);
        defer park.jobs.halt();
        const k = &batch.kernel;
        for (0..1024) |i| {
            const id: i64 = @intCast(i);
            k.setF(id, g.STATE, g.S_WALK);
            k.setF(id, g.ROUTE_VER, batch.version);
            if (i / 256 == 0) continue;
            k.setF(id, g.LEADER, @floatFromInt(255 - i % 256));
            k.setF(id, g.SLOTX, -0.5);
        }
        batch.traffic = .fromSlice(&.{ 0, 5, 0, 0, 1.1 });
        for (0..45) |tick| {
            if (tick < 9) k.traffic.makeWay(0, 5, 1, 0, 1.1, 2.45, 0);
            batch.step(dt);
            if (tick == 6) {
                try t.expect(g.int(k.getF(255, g.FLAGS)) & g.ASIDE != 0);
                try t.expect(g.int(k.getF(256, g.FLAGS)) & g.ASIDE != 0);
            }
        }
    }
    try t.expectEqualSlices(u8, std.mem.sliceAsBytes(a.kernel.d), std.mem.sliceAsBytes(b.kernel.d));
}
