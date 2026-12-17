const std = @import("std");
const t = std.testing;
const park = @import("park");
const g = park.guests;
const Handle = @import("entities.zig").Handle;
const Population = @import("population.zig").Population;
const Registry = @import("entities.zig").Registry;
const GuestBatch = @import("../visitors/guests.zig").GuestBatch;
const dinos = @import("../dinosaurs/dinos.zig");

const n = 8;

fn setup() !GuestBatch {
    const m = &park.world.get().map;
    const empty: [n * n]u8 = @splat(0);
    const deck: [n * n]f32 = @splat(0);
    var heights = park.storage.host.PackedFloat32Array.fromSlice(&@as([(n + 1) * (n + 1)]f32, @splat(1)));
    defer heights.deinit();
    try t.expect(m.setHeights(&heights, n, 2));
    try t.expect(m.setCells(n, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
    for (1..7) |x| _ = m.setCell(@intCast(n + x), park.map.PATH, 0, 0, 0, false);
    m.regionsStale(n + 1, -1, &.{});
    m.settle();

    var batch = GuestBatch{
        .kernel = undefined,
        .traffic = .init(),
        .version = 0,
        .slots = 0,
        .starts = 1,
        .budget = 7,
        .every = 1,
        .space = 0.6,
        .most = 0.36,
    };
    batch.kernel.init();
    return batch;
}

test "rows, handles, party links and traffic survive births and removals" {
    defer park.world.shutdown();
    var batch = try setup();
    defer batch.deinit();
    var p = Population{ .registry = Registry.init(t.allocator), .herd = try dinos.DinoBatch.empty(&.{}) };
    defer p.deinit();

    const lead = try p.admit(&batch, .{ .number = 300, .x = 2 });
    const member = try p.admit(&batch, .{ .number = 301, .x = 1 });
    p.registry.get(member).?.leader = lead;
    try t.expectError(error.GuestLinkMismatch, p.validate(&batch));
    batch.kernel.setF(member.index, park.guests.LEADER, @floatFromInt(lead.index));
    const bus = try p.registry.create(.vehicle, .{ .role = .bus, .x = 21, .vz = 3, .half_width = 1.2 });
    const staff = try p.registry.create(.staff, .{ .role = .commuter, .vehicle = bus, .target = lead });
    try t.expectError(error.TrafficMismatch, p.validate(&batch));
    try p.traffic(&batch);
    try p.validate(&batch);
    const dinosaur = try p.hatch(dinos.defaultRow(), .{});
    p.registry.get(member).?.target = dinosaur;
    try p.validate(&batch);
    p.herd.kernel.dinoRow(dinosaur.index).z = 1.25;
    try t.expectError(error.DinosaurMismatch, p.validate(&batch));
    try p.sync(&batch);
    try p.validate(&batch);
    try t.expect(try p.remove(&batch, lead));
    try t.expect(p.registry.get(member).?.leader == null);
    try t.expect(p.registry.get(staff).?.target == null);
    try t.expectEqual(-1, batch.kernel.getF(member.index, park.guests.LEADER));
    // A corrupt file can point at an empty row with a null registry link.
    for ([_]usize{ park.guests.LEADER, park.guests.STANDBY }) |field| {
        batch.kernel.setF(member.index, @intCast(field), @floatFromInt(lead.index));
        try t.expectError(error.GuestLinkMismatch, p.validate(&batch));
        batch.kernel.setF(member.index, @intCast(field), -1);
    }
    const new_lead = try p.admit(&batch, .{ .number = 302, .x = 2 });
    try t.expectEqual(lead.index, new_lead.index);
    try t.expect(!try p.remove(&batch, lead));
    try t.expect(try p.remove(&batch, dinosaur));
    try t.expect(p.registry.get(member).?.target == null);
    const new_dino = try p.hatch(dinos.defaultRow(), .{});
    try t.expectEqual(dinosaur.index, new_dino.index);
    try t.expect(!try p.remove(&batch, dinosaur));
    try t.expect(try p.remove(&batch, bus));
    try t.expect(p.registry.get(staff).?.vehicle == null);
    try t.expectEqual(0, batch.traffic.len());
    try t.expect(try p.remove(&batch, staff));
    try t.expectError(error.InvalidEntityMotion, p.admit(&batch, .{ .x = std.math.inf(f64) }));
    try p.validate(&batch);
}

test "eaten and spoiled dinosaur carcasses release both rows and all references" {
    defer park.world.shutdown();
    var batch = try setup();
    defer batch.deinit();
    var p = Population{ .registry = Registry.init(t.allocator), .herd = try dinos.DinoBatch.empty(&.{}) };
    defer p.deinit();

    const reg = &p.registry;
    const k = p.herd.kernel;
    var dead = dinos.defaultRow();
    dead.flags = park.spatial.DEAD;
    dead.state = 10;
    const spoiled = try p.hatch(dead, .{ .meat_kg = 24, .dead_s = 359.95 });
    dead.number = 1;
    const eaten = try p.hatch(dead, .{ .meat_kg = 2 });
    dead.number = 2;
    const fresh = try p.hatch(dead, .{ .meat_kg = 20 });
    const visitor = try p.admit(&batch, .{});
    reg.get(visitor).?.target = spoiled;
    var hunter = dinos.defaultRow();
    hunter.number = 3;
    hunter.skip = @floatFromInt(eaten.index);
    const live = try p.hatch(hunter, .{});
    try p.sync(&batch);
    try t.expectEqual(4, reg.count(.dinosaur));

    @import("../dinosaurs/hunting.zig").spoil(&p.herd.plans[spoiled.index], 0.1, k.tune.Game_DAY_LENGTH);
    p.herd.plans[eaten.index].meat_kg = 0;
    try p.sync(&batch);
    try t.expectEqual(2, reg.count(.dinosaur));
    try t.expectEqual(2, k.dinos.used);
    try t.expect(!reg.contains(spoiled) and !reg.contains(eaten));
    try t.expect(reg.contains(fresh) and reg.contains(live));
    try t.expect(reg.get(visitor).?.target == null);
    try t.expectEqual(-1, k.dinoRow(live.index).skip);
    const first = try p.hatch(dinos.defaultRow(), .{});
    const second = try p.hatch(dinos.defaultRow(), .{});
    try t.expectEqual(spoiled.index, first.index);
    try t.expectEqual(eaten.index, second.index);
    try t.expect(!try p.remove(&batch, spoiled));
    try t.expect(!try p.remove(&batch, eaten));
    try p.validate(&batch);
}

fn ride(p: *Population, batch: *GuestBatch, vehicle: Handle) !Handle {
    const h = try p.admit(batch, .{ .x = 12, .z = 14, .visible = false, .vx = 2 });
    p.registry.get(h).?.vehicle = vehicle;
    batch.kernel.setFlag(h.index, g.HIDDEN | g.BUS_WALK | g.FIRM, 1);
    batch.kernel.setF(h.index, g.STATE, g.S_RIDE);
    return h;
}

test "tour riders resume walking at the entrance, bus riders at the stop" {
    defer park.world.shutdown();
    var batch = try setup();
    defer batch.deinit();
    var p = Population{ .registry = Registry.init(t.allocator), .herd = try dinos.DinoBatch.empty(&.{}) };
    defer p.deinit();
    const reg = &p.registry;
    const k = &batch.kernel;
    const tour = try reg.create(.vehicle, .{ .role = .tour, .x = 9, .z = 3 });
    const bus = try reg.create(.vehicle, .{ .role = .bus, .x = 11.5, .z = 3 });
    const leader = try ride(&p, &batch, tour);
    const child = try ride(&p, &batch, tour);
    const passenger = try ride(&p, &batch, bus);
    const staff = try reg.create(.staff, .{ .role = .commuter, .vehicle = bus, .visible = false });
    reg.get(child).?.leader = leader;
    k.setF(child.index, g.LEADER, @floatFromInt(leader.index));
    var route = park.storage.host.PackedVector3Array.fromSlice(&.{.{ .x = 15, .z = 7 }});
    defer route.deinit();
    k.setRoute(leader.index, &route);
    try p.traffic(&batch);
    try t.expect(try p.remove(&batch, tour));
    try p.validate(&batch);
    for ([_]Handle{ leader, child }) |h| {
        const e = reg.get(h).?;
        try t.expect(e.visible and e.vehicle == null);
        try t.expect(e.x == 3 and e.y == 1 and e.z == 3 and e.vx == 0 and e.vz == 0);
        try t.expectEqual(e.x, k.getF(h.index, g.PX));
        try t.expectEqual(e.y, k.getF(h.index, g.PY));
        try t.expectEqual(e.z, k.getF(h.index, g.PZ));
        try t.expectEqual(0, k.flagOf(h.index, g.HIDDEN | g.BUS_WALK | g.FIRM));
        try t.expectEqual(g.S_WALK, g.int(k.getF(h.index, g.STATE)));
        try t.expectEqual(0, k.routes[h.index].left());
    }
    try t.expect(reg.get(child).?.leader.?.eql(leader));
    try t.expect(reg.get(passenger).?.vehicle.?.eql(bus));
    try t.expectEqual(g.S_RIDE, g.int(k.getF(passenger.index, g.STATE)));
    const replacement = try reg.create(.vehicle, .{ .role = .tour });
    try t.expectEqual(tour.index, replacement.index);
    try t.expect(!try p.remove(&batch, tour));
    try t.expect(try p.remove(&batch, bus));
    try p.validate(&batch);
    for ([_]Handle{ passenger, staff }) |h| {
        const e = reg.get(h).?;
        try t.expect(e.visible and e.vehicle == null and e.x == 11 and e.z == 3);
    }
    try t.expect(reg.get(leader).?.vehicle == null);
    var events = batch.tickEvents(@import("../../integration/clock.zig").TICK);
    defer events.deinit();
    try t.expectEqual(2, @import("../visitors/guest_routes.zig").continueWalks(&batch, events.steps.items()));
    try t.expect(k.routes[leader.index].left() > 0 and k.routes[passenger.index].left() > 0);
}

test "a failed disembarkation changes no riders, traffic or handles" {
    defer park.world.shutdown();
    var batch = try setup();
    defer batch.deinit();
    var p = Population{ .registry = Registry.init(t.allocator), .herd = try dinos.DinoBatch.empty(&.{}) };
    defer p.deinit();
    const reg = &p.registry;
    const m = &park.world.get().map;
    const bus = try reg.create(.vehicle, .{ .role = .bus, .x = 11, .z = 3 });
    const other = try reg.create(.vehicle, .{ .role = .tour, .x = 3, .z = 3 });
    const first = try ride(&p, &batch, bus);
    const last = try ride(&p, &batch, bus);
    try p.traffic(&batch);
    const before = batch.traffic.items()[0..10].*;
    reg.get(bus).?.role = .medic;
    try t.expectError(error.PassengerRequiresCare, p.remove(&batch, bus));
    reg.get(bus).?.role = .bus;
    batch.kernel.setFlag(last.index, g.DOWN, 1);
    try t.expectError(error.PassengerRequiresCare, p.remove(&batch, bus));
    batch.kernel.setFlag(last.index, g.DOWN, 0);
    const cargo = try p.hatch(dinos.defaultRow(), .{});
    reg.get(cargo).?.vehicle = bus;
    try t.expectError(error.DinosaurInTransit, p.remove(&batch, bus));
    try t.expect(reg.get(cargo).?.vehicle.?.eql(bus));
    reg.get(cargo).?.vehicle = null;
    reg.get(other).?.half_width = 90;
    try t.expectError(error.InvalidEntityMotion, p.remove(&batch, bus));
    reg.get(other).?.half_width = 0;
    m.water_level = 2;
    try t.expectError(error.NoSafeDropOff, p.remove(&batch, bus));
    try t.expect(reg.get(bus).?.visible);
    try t.expectEqualSlices(f64, &before, batch.traffic.items());
    for ([_]Handle{ first, last }) |h| {
        try t.expect(!reg.get(h).?.visible and reg.get(h).?.vehicle.?.eql(bus));
        try t.expectEqual(g.S_RIDE, g.int(batch.kernel.getF(h.index, g.STATE)));
        try t.expectEqual(12, batch.kernel.getF(h.index, g.SX));
    }
    try p.validate(&batch);
    _ = m.setCell(n + 4, park.map.PATH | park.map.WATER, park.map.BRIDGE_FOOT, 0, 4, false);
    try t.expect(try p.remove(&batch, bus));
    try t.expectEqual(9, reg.get(first).?.x);
    try t.expectEqual(4, reg.get(first).?.y);
    try p.validate(&batch);
}
