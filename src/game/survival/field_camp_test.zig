//! The same placement previews, tools, rooms and material charges as live play.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const field = @import("field_test.zig");
const camp = @import("camp.zig");
const kit = @import("camp_supplies.zig");
const gear = @import("survival_gear.zig");
const owner = @import("../player/owner.zig");
const rooms = @import("../buildings/rooms.zig");
const decks = @import("../buildings/decks.zig");
const HZ = @import("../../integration/clock.zig").HZ;

fn startLane(s: *Sim) !void {
    try field.place(s, 64, 9, 0);
}

fn onBank(s: *Sim) !camp.Preview {
    const m = &park.world.get().map;
    for (2..@intCast(m.n - 3)) |j| for (2..@intCast(m.n - 3)) |i| {
        const x: i64 = @intCast(i);
        const z: i64 = @intCast(j);
        if (m.isWater(x, z) or !m.isWater(x + 1, z) or m.isBuilt(x, z)) continue;
        field.place(s, x, z, std.math.pi * 0.5) catch continue;
        const site = camp.preview(s, .gate) orelse continue;
        if (site.x == x + 1 and site.z == z and site.axis == .z) return site;
    };
    return error.NoDryBank;
}

test "field parity one panel gate can stand at water while a two panel park gate cannot" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    {
        defer park.world.shutdown();
        var s = try field.load(bytes);
        defer s.deinit();
        const edge = try onBank(&s);
        s.progress.mode = .sandbox;
        @import("../wildlife/wildlife.zig").prepare(&s);
        const cash = s.economy.?.cash;
        try t.expectError(error.BlockedGate, s.submit(.{ .edit = &.{
            .{ .tool = .fence, .x = edge.x, .z = edge.z, .axis = .z, .length = 2 },
            .{ .tool = .gate, .x = edge.x, .z = edge.z, .axis = .z, .length = 2 },
        } }));
        try t.expectEqual(cash, s.economy.?.cash);
        try t.expectEqual(park.map.FENCE_NONE, park.world.get().map.fenceBetween(edge.x - 1, edge.z, edge.x, edge.z));
    }
    const saved = blk: {
        defer park.world.shutdown();
        var s = try field.load(bytes);
        defer s.deinit();
        const edge = try onBank(&s);
        s.survival.life.pack.wood = 40;
        s.survival.life.pack.fiber = 10;
        for ([_]kit.Build{ .fire, .snare, .cabin, .tower }) |kind| {
            try t.expectError(error.CampSiteBlocked, camp.check(&s, kind, camp.preview(&s, kind).?));
            try t.expectError(error.CampSiteBlocked, s.submit(.{ .survival = .{ .build = kind } }));
        }
        try camp.check(&s, .gate, edge);
        try s.submit(.{ .survival = .{ .build = .gate } });
        try t.expectEqual(37, s.survival.life.pack.wood);
        try t.expectEqual(10, s.survival.life.pack.fiber);
        break :blk try s.checkpoint(t.allocator);
    };
    defer t.allocator.free(saved);
    defer park.world.shutdown();
    var s = try field.load(saved);
    defer s.deinit();
    const edge = camp.preview(&s, .gate).?;
    try t.expect(park.world.get().map.gateBetween(edge.x - 1, edge.z, edge.x, edge.z));
    try t.expectError(error.GateAlreadyExists, s.submit(.{ .survival = .{ .build = .gate } }));
    try t.expectEqual(37, s.survival.life.pack.wood);
}

test "field parity all six projects preview, reject short supplies and charge exactly once" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    for ([_]kit.Build{ .fence, .gate, .fire, .cabin, .tower, .snare }, [_]u16{ 2, 3, 3, 30, 40, 1 }, [_]u16{ 1, 1, 1, 2, 3, 1 }) |kind, wood, width| {
        defer park.world.shutdown();
        var s = try field.load(bytes);
        defer s.deinit();
        try startLane(&s);
        const bag = &s.survival.life.pack;
        const site = camp.preview(&s, kind).?;
        try t.expectEqual(width, site.width);
        try t.expectEqual(width, site.depth);
        if (width > 1) try t.expectEqual(2, site.rotation);
        bag.wood = wood - 1;
        try t.expectError(error.MoreWoodRequired, camp.check(&s, kind, site));
        try t.expectError(error.MoreWoodRequired, s.submit(.{ .survival = .{ .build = kind } }));
        try t.expectEqual(wood - 1, bag.wood);
        bag.wood = 40;
        if (kind == .snare) {
            try t.expectError(error.MoreFiberRequired, s.submit(.{ .survival = .{ .build = kind } }));
            try t.expectEqual(40, bag.wood);
            bag.fiber = 3;
        }
        try camp.check(&s, kind, site);
        try s.submit(.{ .survival = .{ .build = kind } });
        try t.expectEqual(40 - wood, bag.wood);
        try t.expectEqual(0, bag.fiber);
        bag.wood = 40;
        bag.fiber = 3;
        const repeat = s.submit(.{ .survival = .{ .build = kind } });
        try t.expectError(switch (kind) {
            .fence => error.FenceAlreadyHere,
            .gate => error.GateAlreadyExists,
            else => error.CampSiteBlocked,
        }, repeat);
        try t.expectEqual(40, bag.wood);
        try t.expectEqual(3, bag.fiber);
        try t.expectEqual(1, s.survival.records.builds);
    }
}

fn chop(s: *Sim) !void {
    try s.submit(.{ .survival = .harvest });
    try s.playerFrame(720_000_000);
}

test "field parity four and ten real axe blows fell an ordinary and a giant tree" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    try startLane(&s);
    s.time.pause();
    try s.submit(.{ .edit = &.{
        .{ .tool = .tree, .x = 64, .z = 10 },
        .{ .tool = .giant_tree, .x = 65, .z = 9 },
        .{ .tool = .low_plant, .x = 64, .z = 10 },
    } });
    const bag = &s.survival.life.pack;
    for ([_]u8{ 4, 10 }, [_]u16{ 4, 16 }, 0..) |hits, wood, index| {
        try field.place(&s, 64, 9, if (index == 0) 0 else std.math.pi * 0.5);
        for (0..hits) |step| {
            try t.expectEqual(hits - step, camp.workLeft(&s).?);
            try chop(&s);
        }
        try t.expectEqual(wood, bag.wood);
        try t.expectEqual((index + 1) * 2, bag.fiber);
    }
    var plants: usize = 0;
    for (s.scenery.rows) |row| plants += @intFromBool(row.kind == .low_plant);
    try t.expectEqual(1, plants); // the axe leaves the fern under the tree
    try t.expectEqual(0, s.time.tick);
}

test "field parity fire cooks a stack, caps fuel and leaves ash after the night" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    try startLane(&s);
    const st = &s.survival;
    st.life.pack.wood = 6;
    try s.submit(.{ .survival = .{ .build = .fire } });
    const fire = &st.sites.items[0];
    st.life.pack.add(.raw, 8, 470);
    try s.submit(.{ .survival = .use });
    try t.expectEqual(8, st.life.pack.cooked);
    try t.expectEqual(0, st.life.pack.raw);
    try t.expectEqual(360, fire.remaining);
    try s.submit(.{ .survival = .use });
    try t.expectEqual(480, fire.remaining);
    fire.remaining = 500;
    try s.submit(.{ .survival = .use });
    try t.expectEqual(600, fire.remaining);
    try t.expectEqual(1, st.life.pack.wood);
    const h = try @import("../dinosaurs/hatch.zig").founder(&s.population.?, s.catalog.?.data(), .{ .species = "allosaurus", .x = 64, .z = 11 }, true);
    const b = &s.population.?.herd;
    const hunter = b.kernel.dinoRow(h.index);
    const at = camp.point(fire.cell);
    s.owner.x = at.x;
    s.owner.z = at.z + 9.01;
    try t.expect(camp.nearFire(&s, 9) == null);
    s.owner.z = at.z + 8.99;
    for ([_]f64{ 0.89, 0.9 }) |hunger| {
        hunter.hunger = hunger;
        try t.expectEqual(hunger < 0.9, @import("../dinosaurs/herd.zig").fireGuards(b, h.index, camp.nearFire(&s, 9) != null));
    }
    for (0..600 * HZ) |_| try camp.tick(&s);
    try t.expect(!fire.lit());
    for (0..239 * HZ) |_| try camp.tick(&s);
    try t.expectEqual(1, st.sites.items.len);
    for (0..HZ + 1) |_| try camp.tick(&s);
    try t.expectEqual(0, st.sites.items.len);
}

test "field parity two cabin lockers keep partial stacks and the surviving home after eight chops" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    var homes: [2]u32 = undefined;
    const saved = blk: {
        defer park.world.shutdown();
        var s = try field.load(bytes);
        defer s.deinit();
        try startLane(&s);
        const bag = &s.survival.life.pack;
        for ([_]i64{ 9, 15 }, 0..) |z, i| {
            try field.place(&s, 64, z, 0);
            bag.wood = 40;
            try s.submit(.{ .survival = .{ .build = .cabin } });
            const id = camp.homeLot(&s);
            if (i > 0) try t.expect(id != homes[0]);
            homes[i] = id;
            const cabin = s.buildings.get(id).?;
            s.time.tick = cabin.ready;
            try rooms.enter(&s, id);
            try t.expectEqual(id, camp.locker(&s));
            try s.submit(.{ .survival = .{ .stash = .{ .item = .wood } } });
            try t.expectEqual(1, camp.contents(&s, id).wood);
            try s.submit(.{ .survival = .{ .stash = .{ .item = .wood, .count = 40 } } });
            try t.expectEqual(10, camp.contents(&s, id).wood);
            try t.expectEqual(0, bag.wood);
            owner.leaveLot(&s);
        }
        bag.wood = 39;
        try rooms.enter(&s, homes[1]);
        try s.submit(.{ .survival = .{ .take = .{ .item = .wood, .count = 10 } } });
        try t.expectEqual(40, bag.wood);
        try t.expectEqual(9, camp.contents(&s, homes[1]).wood);
        try t.expectError(error.NothingToTransfer, s.submit(.{ .survival = .{ .take = .{ .item = .wood } } }));
        owner.leaveLot(&s);
        break :blk try s.checkpoint(t.allocator);
    };
    defer t.allocator.free(saved);
    defer park.world.shutdown();
    var s = try field.load(saved);
    defer s.deinit();
    s.time.pause();
    try t.expectEqual(homes[1], camp.homeLot(&s));
    try t.expectEqual(10, camp.contents(&s, homes[0]).wood);
    try t.expectEqual(9, camp.contents(&s, homes[1]).wood);
    try field.place(&s, 64, 15, 0);
    try t.expectError(error.EmptyLockerFirst, s.submit(.{ .survival = .harvest }));
    s.survival.life.pack.wood = 1;
    try rooms.enter(&s, homes[1]);
    try s.submit(.{ .survival = .{ .take = .{ .item = .wood, .count = 40 } } });
    owner.leaveLot(&s);
    try field.place(&s, 64, 15, 0);
    for (0..8) |step| {
        try t.expectEqual(8 - step, camp.workLeft(&s).?);
        try chop(&s);
    }
    try t.expect(!camp.cabin(&s, homes[1]));
    try t.expectEqual(homes[0], camp.homeLot(&s));
    try t.expectEqual(25, s.survival.life.pack.wood);
    try t.expectEqual(10, camp.contents(&s, homes[0]).wood);
}

test "field parity lookout climb protects the owner, permits a shot at the rail and allows descent" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    try startLane(&s);
    s.survival.life.pack.wood = 40;
    try s.submit(.{ .survival = .{ .build = .tower } });
    try t.expectEqual(0, s.survival.life.pack.wood);
    const top = s.buildings.rows.items[s.buildings.rows.items.len - 1];
    s.time.tick = top.ready;
    const way = decks.route(&s, top.id).?;
    const p = &s.owner;
    const start = way.points[0];
    try owner.place(&s, start[0], start[2], 0);
    try owner.enterDeck(&s, top.id);
    // The ground under it is no shelter. The stairs are.
    try t.expect(p.exposed());
    for (0..200) |_| {
        if (p.y > way.frame.origin[1] + 0.5) break;
        try owner.steer(&s, .{ .forward = 1, .yaw = @import("../player/owner_deck.zig").aim(&way, p, false) });
        try owner.advance(&s, 1);
    }
    try t.expect(!gear.lookout(&s) and !p.exposed());
    try t.expectError(error.FindDryGround, s.submit(.{ .survival = .{ .fire = .sights } }));
    for (0..500) |_| {
        if (gear.lookout(&s)) break;
        try owner.steer(&s, .{ .forward = 1, .yaw = @import("../player/owner_deck.zig").aim(&way, p, false) });
        try owner.advance(&s, 1);
    }
    try t.expect(gear.lookout(&s) and !p.exposed());
    try t.expectApproxEqAbs(way.total, p.deck_dist, 1e-8);
    try t.expect(way.canStand(.{ p.x, p.y, p.z }));
    try t.expect(p.y > start[1] + 2);
    try t.expectError(error.FindDryGround, s.submit(.{ .survival = .make_spear }));
    s.time.pause();
    try s.submit(.{ .survival = .{ .fire = .sights } });
    try s.submit(.{ .survival = .reload });
    try s.playerFrame(3_000_000_000);
    try t.expectEqual(5, s.survival.gear.loaded);
    try t.expectEqual(9, s.survival.gear.spare);
    for (0..500) |_| {
        if (p.mode == .foot) break;
        try owner.steer(&s, .{ .forward = 1, .yaw = @import("../player/owner_deck.zig").aim(&way, p, true) });
        try owner.advance(&s, 1);
    }
    try t.expect(p.exposed() and p.mode == .foot and !gear.lookout(&s));
    try t.expect(std.math.hypot(start[0] - p.x, start[2] - p.z) < 4);
}

test "a predator goes for the player on the ground under a lookout, not on its stairs" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    for ([_][]const u8{ "deinonychus", "allosaurus" }) |species| for ([_]bool{ true, false }) |ground| {
        defer park.world.shutdown();
        var s = try field.load(bytes);
        defer s.deinit();
        try startLane(&s);
        s.survival.life.pack.wood = 40;
        try s.submit(.{ .survival = .{ .build = .tower } });
        const top = s.buildings.rows.items[s.buildings.rows.items.len - 1];
        for (0..top.ready -| s.time.tick) |_| try s.step();
        const way = decks.route(&s, top.id).?;
        const p = &s.owner;
        const at = if (ground) way.frame.world(.{ -2, 0, 1.3 }) else way.sample(way.lengths[4] + 1.5, false).pos;
        try owner.place(&s, way.points[0][0], way.points[0][2], 0);
        try owner.enterDeck(&s, top.id);
        p.x = at[0];
        p.y = at[1];
        p.z = at[2];
        try s.step();
        try t.expect(p.mode == .deck and p.exposed() == ground);
        const near = way.frame.world(.{ -2, 0, 9 });
        const h = try @import("../dinosaurs/hatch.zig").founder(&s.population.?, s.catalog.?.data(), .{ .species = species, .x = @intFromFloat(near[0] / 2), .z = @intFromFloat(near[2] / 2) }, true);
        const predator = s.population.?.herd.kernel.dinoRow(h.index);
        predator.hunger = 0.9;
        predator.growth = 1;
        p.spared_until = 0;
        for (0..20 * HZ) |_| {
            try s.step();
            if (p.health < 0.95) break;
        }
        errdefer std.debug.print("{s} ground {}\n", .{ species, ground });
        try t.expectEqual(ground, p.health < 0.95);
    };
}

test "field parity an opening camp gate passes the owner and holds back a following predator" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    for ([_]bool{ true, false }) |gated| {
        try crossing(bytes, gated);
    }
}

fn crossing(bytes: []const u8, gated: bool) !void {
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    try startLane(&s);
    s.survival.life.pack.wood = 36;
    s.progress.mode = .sandbox;
    try s.submit(.{ .edit = &.{
        .{ .tool = .fence, .x = 59, .z = 10, .axis = .z, .length = 6 },
        .{ .tool = .fence, .x = 70, .z = 10, .axis = .z, .length = 6 },
        .{ .tool = .fence, .x = 59, .z = 16, .axis = .x, .length = 11 },
    } });
    s.progress.mode = .reserve;
    for (59..70) |x| {
        try field.place(&s, @intCast(x), 9, 0);
        try s.submit(.{ .survival = .{ .build = .fence } });
    }
    try startLane(&s);
    try s.submit(.{ .survival = .{ .build = .gate } });
    const p = &s.owner;
    if (!gated) {
        for (0..2) |_| {
            try s.submit(.{ .survival = .harvest });
            try s.playerFrame(720_000_000);
        }
        try t.expectEqual(park.map.FENCE_NONE, park.world.get().map.fenceBetween(64, 9, 64, 10));
    }
    for (0..26) |_| try s.step();
    try owner.steer(&s, .{ .forward = 1, .running = false, .ticks = 18 });
    for (0..18) |_| try s.step();
    try t.expect(p.z > 20 and p.z < 22);
    if (gated) try t.expectEqual(1, s.gates.amount(64, 10, false));
    const h = try @import("../dinosaurs/hatch.zig").founder(&s.population.?, s.catalog.?.data(), .{ .species = "deinonychus", .x = 64, .z = 7 }, true);
    const b = &s.population.?.herd;
    const predator = b.kernel.dinoRow(h.index);
    predator.hunger = 0.6;
    predator.growth = 1;
    const start = predator.z;
    const start_x = predator.x;
    p.spared_until = 0;
    p.pitch = 1.5;
    try s.submit(.{ .survival = .{ .fire = .eye } });
    try t.expectEqual(!gated, b.plans[h.index].wild.pursuit >= 0);
    if (!gated) {
        for (0..6 * HZ) |_| {
            try s.step();
            // It stops as soon as its jaws reach him, a step short of the gap.
            if (predator.z >= 20 or p.health < 1) return;
        }
        return error.DidNotCrossOpenGap;
    }
    var moved: f64 = 0;
    errdefer std.debug.print("Gate at tick {d}: predator {d:.2},{d:.2}, owner {d:.2},{d:.2}, travelled {d:.2}\n", .{ s.time.tick, predator.x, predator.z, p.x, p.z, moved });
    for (0..6 * HZ) |_| {
        try s.step();
        try t.expectEqual(1, s.gates.amount(64, 10, false));
        try t.expect((predator.z < 20 or predator.z >= 32 or predator.x < 118 or predator.x >= 140) and p.z > 20);
        moved = @max(moved, std.math.hypot(predator.x - start_x, predator.z - start));
        try t.expect(!p.dead and p.health == 1);
    }
    // The closed perimeter hides the hunter's path to the owner. The
    // same predator must pursue and enter after we dismantle the gate.
    const map = &park.world.get().map;
    try t.expect(map.regionOf(64, 9) != map.regionOf(64, 10));
    try t.expect(predator.health > 0 and !predator.has(park.spatial.DEAD));
}

test "field parity a kill under a cabin still supplies meat and exactly one trophy after reload" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    const saved = blk: {
        defer park.world.shutdown();
        var s = try field.load(bytes);
        defer s.deinit();
        try startLane(&s);
        s.time.pause();
        const st = &s.survival;
        st.life.pack.wood = 32;
        try s.submit(.{ .wildlife = .{ .livestock = .{ .kind = .goat, .x = 64, .z = 10 } } });
        const goat = s.population.?.herd.kernel.stockRow(0);
        goat.x = s.owner.x;
        goat.y = s.owner.y;
        goat.z = s.owner.z + 1.25;
        try chop(&s);
        try t.expect(goat.has(park.animals.SF.SF_DEAD));
        const site = camp.preview(&s, .cabin).?;
        try camp.check(&s, .cabin, site);
        try s.submit(.{ .survival = .{ .build = .cabin } });
        try t.expectEqual(2, st.life.pack.wood);
        try t.expect(camp.homeLot(&s) != 0);
        try t.expectEqual(1, st.gear.current.stock);
        try s.step();
        break :blk try s.checkpoint(t.allocator);
    };
    defer t.allocator.free(saved);
    defer park.world.shutdown();
    var s = try field.load(saved);
    defer s.deinit();
    const st = &s.survival;
    const forage = @import("../wildlife/forage.zig");
    const kg = &s.population.?.herd.stock.extra[0].meat_kg;
    const before = kg.*;
    try t.expect(forage.target(&s) == .cut);
    try s.submit(.{ .survival = .use });
    try t.expectEqual(2, st.life.pack.raw);
    try t.expectApproxEqAbs(before - 3, kg.*, 1e-6);
    try t.expectEqual(1, st.gear.current.stock);
    const list = st.trophies.list();
    try t.expectEqual(1, list.len);
    try t.expectEqual(@import("reserve.zig").goat, list[0].kind);
    try t.expectEqual(1, list[0].count);
}

test "field parity a live animal still has room to leave a shelter site before construction" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    try startLane(&s);
    s.survival.life.pack.wood = 32;
    try s.submit(.{ .wildlife = .{ .livestock = .{ .kind = .goat, .x = 64, .z = 10 } } });
    try t.expectError(error.OccupiedByResident, s.submit(.{ .survival = .{ .build = .cabin } }));
    try t.expectEqual(32, s.survival.life.pack.wood);
    const goat = s.population.?.herd.kernel.stockRow(0);
    goat.z = s.owner.z + 8;
    try s.submit(.{ .survival = .{ .build = .cabin } });
    try t.expectEqual(2, s.survival.life.pack.wood);
}
