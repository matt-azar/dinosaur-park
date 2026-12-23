const std = @import("std");
const testing = std.testing;
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const SF = an.SF;
const ST = an.ST;
const scene = @import("../dinosaurs/life_test.zig").Scene;
const behavior = @import("../dinosaurs/behavior.zig");
const Registry = @import("../simulation/entities.zig").Registry;
const birth = @import("stock_birth.zig");
const dt = @import("../../integration/clock.zig").TICK;
const Hz = @import("../../integration/clock.zig").HZ;

test "stock traffic: a billy approaches a still visitor and the same goat gives a moving one room" {
    var p = try scene.init(true);
    defer p.deinit();
    const s = &p.s;
    s.progress.mode = .park;
    const b = &s.population.?.herd;
    b.stock.counter = 2;
    const number = try birth.grown(b, sp.GOAT, 50, 54);
    try testing.expectEqual(3, number);
    const a = b.kernel.stockRow(0);
    a.think = 0;
    s.owner = .{ .mode = .foot, .x = a.x - 10, .z = a.z };
    @import("wildlife.zig").prepare(s);
    const t = &b.ecology.traveler;
    try testing.expect(t.active and !t.moving);
    var nearest: f64 = 1000;
    var approach = false;
    for (1..18 * Hz) |tick| {
        _ = try behavior.step(b, tick, dt);
        nearest = @min(nearest, an.hyp(t.x - a.x, t.z - a.z));
        if (a.state == ST.ST_CURIOUS) approach = true;
        if (approach and !a.has(SF.SF_GOAL) and nearest < 3.5) break;
    }
    try testing.expect(approach and nearest >= 2 and nearest <= 3.5);
    try testing.expect(b.stock.social[0].pastime_cool > 0);
    s.owner.speed = 2;
    @import("wildlife.zig").prepare(s);
    try testing.expect(t.moving);
    a.think = 0;
    _ = try behavior.step(b, 18 * Hz, dt);
    try testing.expect(a.state == ST.ST_SHY and an.hyp(t.x - a.goal_x, t.z - a.goal_z) > 10);
    for (18 * Hz + 1..30 * Hz) |tick| _ = try behavior.step(b, tick, dt);
    try testing.expect(an.hyp(t.x - a.x, t.z - a.z) >= 9.5);
}

test "stock traffic: reserve stance and wind change detection, then a neighbor relays the alarm and regroups" {
    var p = try scene.init(true);
    defer p.deinit();
    const s = &p.s;
    const b = &s.population.?.herd;
    const k = b.kernel;
    for (0..2) |i| {
        _ = try birth.grown(b, sp.GOAT, @intCast(50 + i * 5), 54);
        k.stockRow(i).band = 7;
        k.stockRow(i).think = 0;
    }
    const first = k.stockRow(0);
    const second = k.stockRow(1);
    s.owner = .{ .mode = .foot, .stance = .prone, .x = first.x - 19, .z = first.z };
    @import("wildlife.zig").prepare(s);
    const t = &b.ecology.traveler;
    t.breeze = .{ .x = -1, .z = 0, .strength = 1 };
    _ = try behavior.step(b, 1, dt);
    try testing.expect(first.state != ST.ST_FLEE and second.state != ST.ST_FLEE);
    t.breeze.x = 1;
    try testing.expect(t.noticesAt(first.x, first.y + 0.8, first.z, 30));
    s.owner.stance = .stand;
    @import("wildlife.zig").prepare(s);
    t.breeze = .{ .x = -1, .z = 0, .strength = 1 };
    first.think = 0;
    _ = try behavior.step(b, 2, dt);
    try testing.expect(first.state == ST.ST_FLEE and first.hops == 0);
    second.think = 0;
    _ = try behavior.step(b, 3, dt);
    try testing.expect(second.state == ST.ST_FLEE and second.hops == 1);
    try testing.expectEqual(first.threat_x, second.threat_x);
    s.owner = .{};
    @import("wildlife.zig").prepare(s);
    for (4..Hz * 30) |tick| _ = try behavior.step(b, tick, dt);
    try testing.expect(first.state != ST.ST_FLEE and second.state != ST.ST_FLEE);
    try testing.expect(first.herd == 2 and second.herd == 2 and an.hyp(first.x - second.x, first.z - second.z) < 30);
}

test "stock traffic: forward and reversing trucks trigger the correct sidestep after reload, unlike parked or passing traffic" {
    for ([_]f64{ 3, -3, 0, 1.99 }) |speed| {
        var p = try scene.init(false);
        defer p.deinit();
        const b = &p.s.population.?.herd;
        const m = &park.world.get().map;
        const c = outer: for (25..95) |x| {
            for (25..95) |z| {
                const wx: i32 = @intCast(x);
                const wz: i32 = @intCast(z);
                const region = m.regionOf(wx, wz);
                if (region < 0 or m.regionOf(wx - 3, wz) != region or m.regionOf(wx + 3, wz) != region or m.regionOf(wx, wz + 4) != region) continue;
                break :outer [2]u16{ @intCast(x), @intCast(z) };
            }
        } else return error.NoOpenField;
        _ = try birth.grown(b, sp.PIG, c[0], c[1]);
        const at = m.cellCenter(c[0], c[1]);
        b.kernel.stockRow(0).think = 0;
        var bytes = std.Io.Writer.Allocating.init(testing.allocator);
        defer bytes.deinit();
        const truck = blk: {
            var actors = Registry.init(testing.allocator);
            defer actors.deinit();
            const h = try actors.create(.vehicle, .{ .role = .maintenance, .x = at.x + @as(f64, if (speed < 0) 6 else -6), .z = at.z - 0.3, .vx = speed, .half_width = 1 });
            try actors.writeState(&bytes.writer);
            break :blk h;
        };
        try p.reload();
        var actors = try Registry.restore(bytes.written(), testing.allocator);
        defer actors.deinit();
        _ = try behavior.stepWithGuests(b, 1, dt, &actors, &.{});
        const a = b.kernel.stockRow(0);
        if (@abs(speed) < 2) {
            try testing.expect(a.state != ST.ST_TRAFFIC);
        } else {
            try testing.expect(a.state == ST.ST_TRAFFIC and a.goal_z >= at.z + 6 and @abs(a.goal_x - at.x) < 0.1);
            actors.get(truck).?.vx = -speed;
            @import("stock_traffic.zig").snapshot(b.kernel, &actors);
            try testing.expect(b.kernel.vehicles.aside(at.x, at.z, 14) == null);
        }
    }
}

test "stock traffic: the broad phase keeps lane order with 1500 targets and 512 vehicles" {
    var p = try scene.init(true);
    defer p.deinit();
    const traffic = &p.s.population.?.herd.kernel.vehicles;
    for (0..8) |i| {
        const x: f64 = @floatFromInt(64 + i);
        traffic.add(x, 59, 0, 3, 1);
    }
    traffic.build();
    const first = traffic.aside(66, 64, 14).?;
    for (8..512) |i| {
        const x: f64 = @floatFromInt(i % 32 * 8);
        const z: f64 = @floatFromInt(i / 32 * 16);
        traffic.add(x, z, 3, 0, 1);
    }
    traffic.build();
    try testing.expectEqual(first, traffic.aside(66, 64, 14).?);
    var blocked: usize = 0;
    for (0..1500) |i| {
        const x: f64 = @floatFromInt(i % 50 * 5);
        const z: f64 = @floatFromInt(i / 50 * 8);
        blocked += @intFromBool(traffic.aside(x, z, 14) != null);
    }
    try testing.expect(blocked > 250 and blocked < 1500);
    traffic.clear();
    traffic.build();
    try testing.expect(traffic.aside(66, 64, 14) == null);
}
