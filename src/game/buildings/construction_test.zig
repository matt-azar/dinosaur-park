const std = @import("std");
const t = std.testing;
const park = @import("park");
const catalog = @import("../../integration/catalog.zig");
const command = @import("../simulation/command.zig");
const lots = @import("construction.zig");
const sim = @import("../simulation/simulation.zig");
const capture = @import("../../saves/format.zig").Capture;

const Fixture = struct {
    bytes: []u8,
    s: sim.Simulation,

    fn init() !Fixture {
        errdefer park.world.shutdown();
        var data = try catalog.Catalog.defaults(t.allocator);
        defer data.deinit();
        const island = try @import("../../world/island.zig").create(t.allocator, &data, 12345, 128);
        errdefer t.allocator.free(island.bytes);
        return .{ .bytes = island.bytes, .s = try sim.Simulation.init(try capture.parse(island.bytes), t.allocator) };
    }

    fn deinit(self: *Fixture) void {
        self.s.deinit();
        park.world.shutdown();
        t.allocator.free(self.bytes);
    }
};

fn reach(s: *sim.Simulation, to: u64) !void {
    try s.flush();
    while (s.time.tick < to) try s.step();
}

fn open(s: *sim.Simulation) !void {
    try command.load(s, @import("content").file("examples/open.json"));
    try reach(s, 615);
}

test "same-tick finishing, first admission gate, access loss and opening controls" {
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    const data = s.catalog.?.data();
    const map = &park.world.get().map;
    try t.expectError(error.HeadquartersRequired, s.submit(.{ .build = .{ .type = "entrance", .x = 62, .z = 6 } }));
    try t.expectError(error.EntranceRequired, s.submit(.{ .open = true }));
    try command.load(s, @import("content").file("examples/open.json"));
    try reach(s, 29);
    try t.expectError(error.HatcheryRequired, s.submit(.{ .hatch = .{ .species = "edmontosaurus", .x = 62, .z = 37 } }));
    try reach(s, 45);
    try t.expectError(error.ExhibitDinosaurRequired, s.submit(.{ .build = .{ .type = "entrance", .x = 62, .z = 6 } }));
    try t.expectError(error.HatcheryBusy, s.submit(.{ .demolish = 2 }));
    const clutch = s.buildings.get(2).?.eggs;
    try s.submit(.{ .relocate = .{ .id = 2, .x = 54, .z = 17 } });
    try t.expectEqualDeep(clutch, s.buildings.get(2).?.eggs);
    try t.expectEqual(495, s.buildings.get(2).?.eggs[0].?.due);
    try reach(s, 495);
    try t.expectEqual(1, s.population.?.registry.count(.dinosaur));
    try t.expectEqual(12, s.buildings.rows.items.len);
    try t.expectEqual(615, s.buildings.get(12).?.ready);
    try t.expectEqual(945, s.buildings.get(2).?.eggs[0].?.due);
    try t.expectError(error.InvalidEntranceFront, s.submit(.{ .edit = &.{.{ .tool = .remove_path, .x = 64, .z = 12 }} }));
    try reach(s, 614);
    try t.expect(!s.buildings.open);
    try t.expectEqual(-1, map.gate[0]);
    try t.expectEqual(-1, lots.door(s.buildings.get(6).?, data, s.time.tick));
    try reach(s, 615);
    try t.expect(s.buildings.open);
    try t.expectEqual(1600, map.gate[0]);
    try t.expect(lots.door(s.buildings.get(6).?, data, s.time.tick) >= 0);
    try s.submit(.{ .open = false });
    try t.expect(!s.buildings.open);
    const cash = s.economy.?.cash;
    try t.expectError(error.MoveEntranceInstead, s.submit(.{ .demolish = 12 }));
    try t.expectEqual(1600, map.gate[0]);
    try t.expectEqual(cash, s.economy.?.cash);
    try s.submit(.{ .open = true });
    try s.submit(.{ .edit = &.{.{ .tool = .remove_path, .x = 64, .z = 17 }} });
    try t.expectEqual(-1, lots.door(s.buildings.get(6).?, data, s.time.tick));
    try s.submit(.{ .edit = &.{.{ .tool = .path, .x = 64, .z = 17 }} });
    try t.expect(lots.door(s.buildings.get(6).?, data, s.time.tick) >= 0);
    try t.expectError(error.HeadquartersRequired, s.submit(.{ .demolish = 1 }));
}

test "lot occupants stay during a preview and step outside a removed room or deck" {
    const owner = @import("../player/owner.zig");
    const rooms = @import("rooms.zig");
    const decks = @import("decks.zig");
    const economy = @import("../economy/economy.zig");
    for ([_]u32{ 4, 8 }) |id| {
        var f = try Fixture.init();
        defer f.deinit();
        const s = &f.s;
        try open(s);
        const data = s.catalog.?.data();
        const map = &park.world.get().map;
        const front = lots.door(s.buildings.get(id).?, data, s.time.tick);
        try t.expect(front >= 0);
        const at = map.cellCenter(@mod(front, map.n), @divTrunc(front, map.n));
        if (id == 4) {
            const way = decks.route(s, id).?;
            try owner.place(s, way.points[0][0], way.points[0][2], 0);
            try owner.enterDeck(s, id);
        } else {
            try owner.place(s, at.x, at.z, 0);
            try rooms.enter(s, id);
        }
        const prior = s.owner;
        const cash = s.economy.?.cash;
        const credit = economy.refund(data, &s.buildings, id);
        try t.expectError(error.BuildingInUse, lots.planMove(s, .{ .id = id, .x = 74, .z = 18 }, false));
        try lots.checkRemoval(s, id);
        try t.expectEqualDeep(prior, s.owner);
        try t.expectEqual(cash, s.economy.?.cash);
        try s.submit(.{ .demolish = id });
        try t.expectEqual(.foot, s.owner.mode);
        try t.expectEqual(0, s.owner.lot);
        try t.expect(std.math.hypot(s.owner.x - prior.entrance_x, s.owner.z - prior.entrance_z) <= 3);
        try t.expectEqual(cash + @as(i64, @intCast(credit)), s.economy.?.cash);
        const bytes = try s.checkpoint(t.allocator);
        defer t.allocator.free(bytes);
        _ = try capture.parse(bytes);
    }
}

test "failed moves preserve lots, feeder approaches, garden paths and gate reachability" {
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    try open(s);
    const data = s.catalog.?.data();
    const before = s.input.graph_version;
    const original = s.buildings.get(6).?;
    try t.expectError(error.BuildingSiteBlocked, s.submit(.{ .relocate = .{ .id = 6, .x = 54, .z = 26 } }));
    try t.expectError(error.BuildingNeedsPath, s.submit(.{ .relocate = .{ .id = 6, .x = 50, .z = 26, .rotation = 2 } }));
    try t.expectError(error.DuplicateBuilding, s.submit(.{ .build = .{ .type = "park_hq", .x = 48, .z = 6 } }));
    try t.expectError(error.HiddenBuilding, s.submit(.{ .build = .{ .type = "ruin_tank", .x = 48, .z = 6 } }));
    try t.expectEqual(before, s.input.graph_version);
    try t.expectEqualDeep(original, s.buildings.get(6).?);
    try s.submit(.{ .relocate = .{ .id = 6, .x = 62, .z = 17, .rotation = 1 } });
    try t.expectEqual(6, s.buildings.at(data, 62, 17).?);
    try t.expectEqual(null, s.buildings.at(data, 58, 26));
    try t.expectEqual(1, s.buildings.get(6).?.site.rotation);
    try t.expectEqual(4, s.population.?.herd.feeders.len);
    try s.submit(.{ .relocate = .{ .id = 3, .x = 55, .z = 37 } });
    try t.expectEqual(4, s.population.?.herd.feeders.len);
    try s.submit(.{ .demolish = 3 });
    try t.expectEqual(0, s.population.?.herd.feeders.len);
    try t.expectError(error.NoSuchBuilding, s.submit(.{ .demolish = 3 }));
    try s.submit(.{ .build = .{ .type = "grand_garden", .x = 72, .z = 8 } });
    try t.expectError(error.BuildingFootprintMismatch, s.submit(.{ .edit = &.{.{ .tool = .remove_path, .x = 76, .z = 8 }} }));
    try s.submit(.{ .demolish = 13 });
    try t.expect(!park.world.get().map.isPath(76, 8));
    try t.expectEqual(14, s.buildings.next_id);
}

test "viewing domes share entrances, keep separate refunds and recover orphaned tunnels" {
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    try open(s);
    try t.expectError(error.InvalidDomePair, s.submit(.{ .build = .{ .type = "viewing_dome", .x = 50, .z = 33 } }));
    try t.expectError(error.DomeTooFar, s.submit(.{ .build = .{ .type = "viewing_dome", .x = 75, .z = 48, .door = .{ .x = 49, .z = 26 } } }));
    try t.expectEqual(13, s.buildings.next_id);
    try s.submit(.{ .build = .{ .type = "viewing_dome", .x = 51, .z = 36, .door = .{ .x = 51, .z = 26 } } });
    try t.expectEqual(14, s.buildings.get(13).?.pair);
    try t.expectEqual(13, s.buildings.get(14).?.pair);
    try t.expect(park.world.get().map.isBuilt(51, 36));
    try t.expect(park.world.get().map.isBuilt(51, 26));
    const cash = s.economy.?.cash;
    try t.expectError(error.InvalidDomePair, s.submit(.{ .build = .{ .type = "dome_entrance", .x = 52, .z = 26, .dome = 14 } }));
    try s.submit(.{ .build = .{ .type = "dome_entrance", .x = 52, .z = 26, .dome = 13 } });
    try t.expectEqual(cash - 2500, s.economy.?.cash);
    try t.expectEqual(13, s.buildings.get(15).?.pair);
    try t.expectError(error.DomeTooFar, s.submit(.{ .relocate = .{ .id = 15, .x = 114, .z = 26 } }));
    try s.submit(.{ .demolish = 14 });
    try t.expectEqual(cash - 1250, s.economy.?.cash);
    try t.expectEqual(15, s.buildings.get(13).?.pair);
    try t.expect(park.world.get().map.isBuilt(51, 36));
    try t.expect(!park.world.get().map.isBuilt(51, 26));
    try s.submit(.{ .demolish = 13 });
    try t.expectEqual(cash + 6250, s.economy.?.cash);
    try t.expectEqual(0, s.buildings.get(15).?.pair);
    try t.expect(park.world.get().map.isBuilt(52, 26));
    try s.submit(.{ .build = .{ .type = "viewing_dome", .x = 51, .z = 36, .door = .{ .x = 51, .z = 26 } } });
    try t.expectEqual(16, s.buildings.get(15).?.pair);
    try t.expectEqual(17, s.buildings.get(16).?.pair);
}

test "a breached exhibit cannot receive a hatchling from an old egg" {
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    try command.load(s, @import("content").file("examples/open.json"));
    try reach(s, 494);
    try s.submit(.{ .edit = &.{.{ .tool = .remove_fence, .x = 51, .z = 30 }} });
    try reach(s, 495);
    try t.expectEqual(0, s.population.?.registry.count(.dinosaur));
    try t.expectEqual(null, s.buildings.get(2).?.eggs[0]);
    try t.expectEqual(0, s.buildings.count(s.catalog.?.data(), .entrance, 9999));
    var failed = false;
    while (s.events.pop()) |e| if (e.kind == .hatch_failed) {
        try t.expectEqualStrings("ExhibitRequired", e.detail);
        failed = true;
    };
    try t.expect(failed);
}

test "shared balloon returns from a midflight save to the same paid field" {
    const air = @import("../visitors/attractions.zig");
    var f = try Fixture.init();
    var active = true;
    defer if (active) f.deinit();
    const s = &f.s;
    try open(s);
    try s.submit(.{ .edit = &.{.{ .tool = .path, .x = 65, .z = 18, .width = 13 }} });
    try s.submit(.{ .build = .{ .type = "balloon_field", .x = 72, .z = 19, .rotation = 2 } });
    try reach(s, 780);
    try t.expect(air.canBoard(s, 13));
    const pad = air.balloonPosition(s, 13).?;
    const end = air.board(s, 13);
    try t.expectEqual(end, air.board(s, 13));
    try reach(s, 1110);
    try t.expect(!air.canBoard(s, 13));
    try t.expectError(error.BuildingInUse, s.submit(.{ .demolish = 13 }));
    const at = air.balloonPosition(s, 13).?;
    try t.expect(at[1] > pad[1] + 10);
    const save = try s.checkpoint(t.allocator);
    defer t.allocator.free(save);
    try reach(s, end);
    try t.expect(air.canBoard(s, 13));
    try t.expectEqual(pad, air.balloonPosition(s, 13).?);
    const after = try s.checkpoint(t.allocator);
    defer t.allocator.free(after);
    f.deinit();
    active = false;
    defer park.world.shutdown();
    try sim.loadMap(try capture.parse(save), t.allocator);
    var restored = try sim.Simulation.init(try capture.parse(save), t.allocator);
    defer restored.deinit();
    try t.expectEqual(at, air.balloonPosition(&restored, 13).?);
    try reach(&restored, end);
    const resumed = try restored.checkpoint(t.allocator);
    defer t.allocator.free(resumed);
    try t.expectEqualSlices(u8, after, resumed);
}

test "moving a ranger station keeps both parked jeeps in the new bays at the original quote" {
    const garage = @import("../vehicles/vehicle_garage.zig");
    const fixture = @import("../staff/operation_test.zig");
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const move = lots.Move{ .id = 29, .x = 84, .z = 49, .rotation = 3 };
    const before = s.economy.?.cash;
    const old = s.ops.at(29, 0).?.duty;
    const prior = garage.forPost(s, old.post).?;
    try lots.planMove(s, move, false);
    try t.expect(prior.parked(s.population.?.registry.get(old.person).?));
    try t.expectEqual(before, s.economy.?.cash);
    try s.submit(.{ .relocate = move });
    try t.expectEqual(before - 1500, s.economy.?.cash);
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    for (0..2) |pass| {
        if (pass != 0) try fixture.resumePark(s, saved);
        try t.expectEqualDeep(old.person, s.ops.at(29, 0).?.duty.person);
        for (0..2) |slot| {
            const d = s.ops.at(29, @intCast(slot)).?.duty;
            const jeep = s.population.?.registry.get(d.person).?;
            const bay = garage.forPost(s, d.post) orelse return error.NoNewGarage;
            try t.expect(!prior.parked(jeep));
            try t.expect(bay.parked(jeep));
        }
    }
}

test "relocating the workshop during a call preserves the repair, worker, price and return bay across a save" {
    const garage = @import("../vehicles/vehicle_garage.zig");
    const fixture = @import("../staff/operation_test.zig");
    const ops = @import("../staff/operations.zig");
    const economy = @import("../economy/economy.zig");
    const Stage = enum { reversing, dispatched, docking };
    for ([_]Stage{ .reversing, .dispatched, .docking }) |stage| {
        var f = try fixture.Park.init();
        defer f.deinit();
        const s = &f.s;
        try s.submit(.{ .dispatch = .{ .task = .repair, .lot = 6 } });
        while (s.time.tick < 1800 and s.ops.orders.items[0].worker == null) try s.step();
        const h = s.ops.orders.items[0].worker.?;
        const order = s.ops.orders.items[0].id;
        // Room for the drive back in the lane and the walk from a verge stop.
        while (s.time.tick < 3100) {
            const a = s.ops.find(h).?;
            if (switch (stage) {
                .reversing => a.garage.stage == .reversing and a.garage.through >= 2,
                .dispatched => a.garage.stage == .none and a.duty.phase == .outbound,
                .docking => a.garage.stage == .docking and a.garage.through >= 0.25,
            }) break;
            try s.step();
        } else return error.MissedGarageTransition;
        const move = lots.Move{ .id = 30, .x = 84, .z = 49, .rotation = 3 };
        const cost = economy.moveCost(s.catalog.?.data(), s.buildings.get(30).?.kind);
        const before = s.economy.?.cash;
        const truck = s.population.?.registry.get(h).?.*;
        try t.expectError(error.BuildingInUse, s.submit(.{ .demolish = 30 }));
        try lots.planMove(s, move, false);
        try t.expectEqualDeep(truck, s.population.?.registry.get(h).?.*);
        try t.expectEqual(before, s.economy.?.cash);
        try s.submit(.{ .relocate = move });
        try t.expectEqual(before - @as(i64, @intCast(cost)), s.economy.?.cash);
        const after = s.population.?.registry.get(h).?;
        try t.expectEqual(truck.x, after.x);
        try t.expectEqual(truck.z, after.z);
        if (stage != .docking) try t.expectEqualDeep(h, s.ops.request(order).?.worker.?);
        try ops.validate(s);
        const saved = try s.checkpoint(t.allocator);
        defer t.allocator.free(saved);
        // End on the first return. A later census may dispatch a
        // newly available mechanic on an independent inspection.
        const limit = s.time.tick + 2500;
        while (s.time.tick < limit and s.ops.find(h).?.duty.phase != .idle) try s.step();
        const end = s.time.tick;
        const digest = try s.digest(t.allocator);
        try fixture.resumePark(s, saved);
        try reach(s, end);
        try t.expectEqualDeep(digest, try s.digest(t.allocator));
        try t.expectEqual(1, s.ops.stats.repaired);
        try t.expectEqual(0, s.ops.stats.expired);
        try t.expectEqual(.idle, s.ops.find(h).?.duty.phase);
        try t.expect(garage.parkedAtPost(s, h, s.population.?.registry.get(h).?));
        try ops.validate(s);
    }
}

test "a workshop dispatch follows a moving repair target instead of completing at the old door" {
    const fixture = @import("../staff/operation_test.zig");
    const ops = @import("../staff/operations.zig");
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    try s.submit(.{ .dispatch = .{ .task = .repair, .lot = 6 } });
    const id = s.ops.orders.items[0].id;
    while (s.time.tick < 2300 and !s.ops.request(id).?.helped) try s.step();
    const call = s.ops.request(id).?;
    try t.expect(call.helped);
    const h = call.worker.?;
    const old = call.work.cell;
    try t.expectError(error.BuildingInUse, s.submit(.{ .demolish = 6 }));
    try s.submit(.{ .relocate = .{ .id = 6, .x = 51, .z = 26 } });
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    try fixture.resumePark(s, saved);
    try s.step();
    const moved = s.ops.request(id) orelse return error.RepairLost;
    try t.expectEqualDeep(h, moved.worker.?);
    try t.expect(moved.work.cell != old and !moved.helped);
    try t.expectEqual(0, s.ops.stats.repaired);
    while (s.time.tick < 3600 and s.ops.request(id) != null) try s.step();
    try t.expectEqual(1, s.ops.stats.repaired);
    try t.expectEqual(0, s.ops.stats.expired);
    try ops.validate(s);
}

test "pond passage follows the measured grade and carries guests in both directions" {
    const decks = @import("decks.zig");
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    try open(s);
    try s.submit(.{ .edit = &.{.{ .tool = .path, .x = 52, .z = 25 }} });
    const id = s.buildings.next_id;
    try s.submit(.{ .build = .{ .type = "viewing_dome", .x = 51, .z = 47, .door = .{ .x = 52, .z = 26, .rotation = 2 } } });
    for (0..8) |_| try s.submit(.{ .sculpt = .{ .mode = .pond, .x = 52.5, .z = 38, .size = 3 } });
    const hut = id + 1;
    try reach(s, @max(s.buildings.get(id).?.ready, s.buildings.get(hut).?.ready));
    const original = decks.route(s, hut).?;
    // 0.3.1, tools/comparison/tunnel.gd on the same flat pad and pond.
    try t.expectEqual(34, original.size);
    try t.expectApproxEqAbs(@as(f64, 49.31172), original.total, 0.001);
    const at = original.sample(original.total / 2, false);
    inline for ([_]f64{ 105, -4.439186, 74.63674 }, 0..) |want, i| try t.expectApproxEqAbs(want, at.pos[i], 0.001);
    const duration = decks.visitTicks(s, hut, 20, 1);
    const halfway = (duration - 300) / 4;
    var party = @import("../visitors/visitor_records.zig").Party{
        .id = 1,
        .kind = .alone,
        .tourist = false,
        .joined = s.time.tick,
        .through = s.time.tick + duration,
        .entrance = 0,
        .purse = 0,
        .budget = 0,
        .size = 1,
        .goal = .{ .lot = hut },
        .due = s.time.tick + duration - halfway,
    };
    const outbound = decks.pose(s, &party, 0, 0).?;
    try t.expect(!decks.watching(s, &party));
    party.due = s.time.tick + duration / 2;
    try t.expect(decks.watching(s, &party));
    party.due = s.time.tick + halfway;
    const back = decks.pose(s, &party, 0, 0).?;
    try t.expectApproxEqAbs(@as(f64, std.math.pi), back.yaw - outbound.yaw, 0.0001);
    inline for (0..3) |i| {
        try t.expectApproxEqAbs(outbound.pos[i], back.pos[i], 0.0001);
        try t.expectApproxEqAbs(outbound.pos[i], at.pos[i], 0.06);
    }
    // Rotate both shells without changing the ground. Check every
    // landing and turn including pairs that face away from one another.
    const a = &s.buildings.rows.items[s.buildings.index(hut).?];
    const b = &s.buildings.rows.items[s.buildings.index(id).?];
    for (0..4) |near| for (0..4) |far| {
        a.site.rotation = @intCast(near);
        b.site.rotation = @intCast(far);
        const path = decks.route(s, hut).?;
        try t.expectEqualDeep(path.points[path.size - 1], path.frame.world(.{ 0, 0.16, 0.72 }));
        for (4..path.size - 2) |i| {
            const gap = path.points[i] - path.points[i - 1];
            const d = std.math.hypot(gap[0], gap[2]);
            try t.expect(d > 0.0001 and d <= 1.50001);
            try t.expect(@abs(gap[1]) <= d * 0.30001);
            try t.expectApproxEqAbs(std.math.hypot(d, gap[1]), path.lengths[i] - path.lengths[i - 1], 0.00001);
        }
    };
}

test "the owner walks a dome's tunnel freely, turns about and walks back out" {
    const decks = @import("decks.zig");
    const walk = @import("../player/owner_deck.zig");
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    try open(s);
    try s.submit(.{ .edit = &.{.{ .tool = .path, .x = 52, .z = 25 }} });
    const id = s.buildings.next_id;
    try s.submit(.{ .build = .{ .type = "viewing_dome", .x = 51, .z = 47, .door = .{ .x = 52, .z = 26, .rotation = 2 } } });
    const hut = id + 1;
    try reach(s, @max(s.buildings.get(id).?.ready, s.buildings.get(hut).?.ready));
    const w = decks.route(s, hut).?;
    var p = @import("../player/owner.zig").State{};
    const start = w.points[0];
    p.x = start[0];
    p.y = start[1];
    p.z = start[2];
    // Down the stair, along the tunnel and up into the dome, drifting from
    // side to side: the walls take the drift off and he never gets stuck.
    var i: usize = 0;
    var steps: usize = 0;
    while (i + 1 < w.size and steps < 6000) : (steps += 1) {
        const goal = w.points[i + 1];
        const dx = goal[0] - p.x;
        const dz = goal[2] - p.z;
        const d = std.math.hypot(dx, dz);
        if (d < 0.1) {
            i += 1;
            continue;
        }
        const sway: f64 = if (steps / 6 % 2 == 0) 0.05 else -0.05;
        try t.expect(walk.move(&p, &w, dx / d * 0.08 + sway * dz / d, dz / d * 0.08 - sway * dx / d));
    }
    try t.expectEqual(w.size, i + 1);
    try t.expectApproxEqAbs(w.points[w.size - 1][1], p.y, 0.05);
    try t.expect(p.deck_dist > w.total - 0.5);
    // Halfway along, a sideways walk stops at the tunnel's wall.
    const mid = w.points[w.size / 2];
    p.x = mid[0];
    p.y = mid[1];
    p.z = mid[2];
    p.deck_dist = w.lengths[w.size / 2];
    const a = w.points[w.size / 2 - 1];
    const along = std.math.hypot(mid[0] - a[0], mid[2] - a[2]);
    for (0..60) |_| try t.expect(walk.move(&p, &w, -(mid[2] - a[2]) / along * 0.08, (mid[0] - a[0]) / along * 0.08));
    try t.expect(std.math.hypot(p.x - mid[0], p.z - mid[2]) < 0.9);
    // Back at the door, walking out leaves the way.
    p.x = w.points[1][0];
    p.y = w.points[1][1];
    p.z = w.points[1][2];
    p.deck_dist = w.lengths[1];
    const ox = start[0] - w.points[1][0];
    const oz = start[2] - w.points[1][2];
    const on = std.math.hypot(ox, oz);
    var out = false;
    for (0..60) |_| if (!walk.move(&p, &w, ox / on * 0.08, oz / on * 0.08)) {
        out = true;
        break;
    };
    try t.expect(out);
}
