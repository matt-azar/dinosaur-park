//! Exercise the live camera, movement, collision and service paths with
//! real map data. Keep park consequences distinct from reserve survival.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const field = @import("field_test.zig");
const owner = @import("../player/owner.zig");
const health = @import("survival_health.zig");
const terrain = @import("../player/owner_terrain.zig");
const walk = @import("../../presentation/walk.zig");
const Orbit = @import("../../presentation/rendering/camera.zig").Orbit;
const target = @import("../wildlife/wild_target.zig");
const HZ = @import("../../integration/clock.zig").HZ;

fn rig() Orbit {
    return .{ .target = @splat(0), .distance = 25, .extent = 256 };
}

fn eq(want: f64, got: f64) !void {
    try t.expectApproxEqAbs(want, got, 2e-5);
}

test "field parity prone and swimming eyes lead the body and retract at a fence" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    const p = &s.owner;
    var controls: walk.Controls = .{};
    var camera = rig();
    p.first = true;
    for ([_]owner.Stance{ .stand, .crouch, .prone }, [_]f64{ 1.65, 1.05, 0.38 }) |pose, height| {
        p.stance = pose;
        controls.orient(&s, &camera);
        try eq(p.y + height, camera.target[1]);
        try eq(p.z + @as(f64, if (pose == .prone) 1.3 else 0), camera.target[2]);
        const ray = target.Line.from(p, 0, 0);
        inline for (0..3) |axis| try eq(ray.origin[axis], camera.target[axis]);
        try eq(0, camera.distance);
    }
    s.survival.life.pack.wood = 2;
    try s.submit(.{ .survival = .{ .build = .fence } });
    controls.orient(&s, &camera);
    try t.expect(camera.target[2] < p.z + 1);
    const aim = target.Line.from(p, 0, 0);
    try eq(camera.target[2], aim.origin[2]);

    p.stance = .stand;
    p.yaw = std.math.pi;
    p.swimming = true;
    controls.orient(&s, &camera);
    try eq(p.z - 1.5, camera.target[2]);
}

test "field parity walk and run are normalized across diagonals, jump lands, prone stands up first" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    const p = &s.owner;
    for ([_]owner.Stance{ .stand, .stand, .crouch, .prone }, [_]f64{ 1.6, 5.5, 1.1, 0.45 }, 0..) |pose, pace, i| {
        try field.place(&s, 64, 9, 0);
        const before = p.walked;
        try owner.steer(&s, .{ .ticks = HZ, .running = i == 1, .stance = pose, .forward = 1, .side = if (i == 1) 1 else 0 });
        for (0..HZ) |_| try owner.advance(&s, 1);
        try eq(pace, p.walked - before);
    }
    var ctrl = walk.Controls{ .stance = .prone };
    ctrl.press(p, .jump);
    try t.expect(!ctrl.jumping and ctrl.stance == .stand);
    ctrl.press(p, .jump);
    try owner.steer(&s, .{ .jump = ctrl.jumping });
    var peak: f64 = 0;
    for (0..HZ) |_| {
        try owner.advance(&s, 1);
        peak = @max(peak, p.jump);
    }
    try t.expect(peak > 0.5 and peak < 0.71);
    try eq(0, p.jump);
    try eq(0, p.falling);
}

test "field parity shallow water forbids rough sleep, deep water stows weapons and raises the swimmer" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    const m = &park.world.get().map;
    const p = &s.owner;
    var waded = false;
    var swam = false;
    search: for (1..@intCast(m.n - 1)) |i| {
        for (1..@intCast(m.n - 1)) |j| {
            const at = m.cellCenter(@intCast(i), @intCast(j));
            const water = terrain.depth(m, .{ .x = at.x, .z = at.z });
            if (water <= 0.3) continue;
            if (water <= terrain.swim_depth and waded or water > terrain.swim_depth and swam) continue;
            p.x = at.x;
            p.z = at.z;
            p.stance = .prone;
            p.energy = 0.5;
            try owner.advance(&s, 1);
            try t.expect(p.stance == .stand);
            try t.expectError(error.FindDryGround, s.submit(.{ .survival = .rest }));
            if (water > terrain.swim_depth) {
                try t.expect(p.swimming);
                try t.expectError(error.FindDryGround, s.submit(.{ .survival = .{ .fire = .eye } }));
                try eq(m.water_level + 0.27, p.y + p.eye());
                try owner.steer(&s, .{ .running = true, .forward = 1, .jump = true });
                try owner.advance(&s, 1);
                try eq(2, p.speed);
                try eq(0, p.jump);
                swam = true;
            } else {
                try t.expect(!p.swimming);
                waded = true;
            }
            if (swam and waded) break :search;
        }
    }
    try t.expect(swam and waded);
    try field.place(&s, 64, 9, 0);
    try owner.advance(&s, 1);
    try t.expect(!p.swimming);
}

test "field parity click a blocked lot, prefer a nearby path, reject open sea and cancel the marker" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    const m = &park.world.get().map;
    try field.place(&s, 64, 9, 0);
    s.survival.life.pack.wood = 40;
    try s.submit(.{ .survival = .{ .build = .cabin } });
    {
        var draft = try @import("../../world/edit.zig").Draft.init(&s);
        defer draft.deinit();
        try draft.paint(.{ .tool = .path, .x = 65, .z = 9 });
        try draft.publish(&s);
    }
    const blocked = m.cellCenter(64, 10);
    try t.expect(m.isBuilt(64, 10));
    const spot = owner.startSpot(blocked.x, blocked.z, false).?;
    const fallback = m.cellOf(spot[0], spot[2]);
    try t.expect(!m.isBuilt(fallback.x, fallback.z));
    const near = owner.startSpot(blocked.x, blocked.z, true).?;
    const path = m.cellOf(near[0], near[2]);
    try t.expect(m.isVisitorCell(path.x, path.z));
    var camera = rig();
    camera.yaw = 0.36;
    try owner.place(&s, near[0], near[2], walk.facing(camera));
    try eq(near[0], s.owner.x);
    try eq(std.math.pi + 0.36, s.owner.yaw);
    const ocean = m.cellCenter(0, 0);
    try t.expect(owner.startSpot(ocean.x, ocean.z, false) == null);
    try t.expectError(error.FindOpenGround, owner.place(&s, ocean.x, ocean.z, 0));
    // The optional player preview imports the native model renderer.
    if (!@hasDecl(@import("sdl"), "SDL_CreateGPUTexture")) return;
    var ui = @import("../../ui/hud/hud.zig").Ui{};
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    try walk.marker(&ui, &mesh, null, &s, camera, .{ @floatCast(blocked.x), 0, @floatCast(blocked.z) });
    try t.expect(ui.walk_valid and mesh.vertices.items.len > 0);
    mesh.clear();
    try walk.marker(&ui, &mesh, null, &s, camera, null);
    try t.expect(!ui.walk_valid and mesh.vertices.items.len == 0);
}

test "field parity one real second of walking follows fixed ticks and slows uphill" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    const p = &s.owner;
    for ([_]u8{ 0, 1, 2, 4 }) |rate| {
        try field.place(&s, 64, 7, 0);
        try s.time.setSpeed(rate);
        const before = p.walked;
        try owner.steer(&s, .{ .forward = 1, .running = false, .ticks = 60 });
        for (0..100) |_| try s.playerFrame(10_000_000);
        try eq(1.6 * @as(f64, @floatFromInt(rate)), p.walked - before);
    }
    const m = &park.world.get().map;
    var slope = false;
    search: for (2..126) |x| {
        for (2..126) |z| {
            const site = m.cellCenter(@intCast(x), @intCast(z));
            if (m.isWater(@intCast(x), @intCast(z)) or m.isBuilt(@intCast(x), @intCast(z))) continue;
            const grade = (m.groundY(site.x, site.z + 0.6) - m.groundY(site.x, site.z)) / 0.6;
            if (grade < 0.4 or grade > 1.1) continue;
            const to = terrain.walk(&s, .{ .x = site.x, .z = site.z }, 0, 0.1, false);
            if (to.z == site.z) continue;
            try eq(0.1 / (1 + 2.2 * (grade - 0.2)), to.z - site.z);
            slope = true;
            break :search;
        }
    }
    try t.expect(slope);
}

test "field parity jump stops at a fence and a pedestrian can cross the replacement gate" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    try field.place(&s, 64, 9, 0);
    s.survival.life.pack.wood = 12;
    try s.submit(.{ .survival = .{ .build = .fence } });
    const p = &s.owner;
    const before = p.z;
    try owner.steer(&s, .{ .ticks = HZ, .forward = 1, .jump = true });
    for (0..HZ) |_| try s.step();
    try t.expect(p.z < before + 1 and p.z >= before);
    try s.submit(.{ .survival = .{ .build = .gate } });
    try owner.steer(&s, .{ .ticks = 4 * HZ, .forward = 1, .running = false });
    for (0..4 * HZ) |_| try s.step();
    try t.expect(p.z > before + 1.5);
    for (0..6 * HZ) |_| try s.step();
    try t.expectEqual(0, s.gates.amount(64, 10, false));
    try field.place(&s, 64, 9, 0);
    try s.submit(.{ .survival = .harvest });
    try s.playerFrame(720_000_000);
    try s.submit(.{ .survival = .harvest });
    try s.playerFrame(720_000_000);
    try t.expectEqual(8, s.survival.life.pack.wood);
    try t.expectEqual(park.map.FENCE_NONE, park.world.get().map.fenceBetween(64, 9, 64, 10));
}

test "field parity trunks, giants and boulders slide the same way in Summit Run" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    try s.submit(.{ .edit = &.{
        .{ .tool = .tree, .x = 62, .z = 10 },
        .{ .tool = .giant_tree, .x = 65, .z = 10 },
        .{ .tool = .rock, .x = 68, .z = 10, .size = 5 },
    } });
    const m = &park.world.get().map;
    var tested: u8 = 0;
    for (s.scenery.rows) |r| {
        const cell = m.cellOf(r.x, r.z);
        if (cell.z != 10 or (cell.x != 62 and cell.x != 65 and cell.x != 68)) continue;
        const radius: f64 = switch (r.kind) {
            .rock => @import("../../world/generation/forest.zig").rockWidth(r) * 0.4 + 0.2,
            .giant => 1.1,
            .conifer, .cycad, .broadleaf => 0.4,
            else => continue,
        };
        for ([_]bool{ false, true }) |summit| {
            s.scenario.id = if (summit) .summit else .none;
            s.progress.mode = if (summit) .mission else .reserve;
            const from = terrain.Position{ .x = r.x - radius - 0.04, .z = r.z };
            const to = terrain.walk(&s, from, 0.15, 0.1, false);
            try t.expect(std.math.hypot(to.x - r.x, to.z - r.z) >= radius - 0.0001);
            try t.expect(to.z > from.z);
            tested += 1;
        }
    }
    try t.expectEqual(6, tested);
}

test "field parity crawling soils clothing, shallow water adds mud and swimming washes it off" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    const m = &park.world.get().map;
    const p = &s.owner;
    try field.place(&s, 64, 9, 0);
    p.first = true;
    try owner.steer(&s, .{ .ticks = 4 * HZ, .stance = .prone, .forward = 1 });
    for (0..4 * HZ) |_| try owner.advance(&s, 1);
    try eq(0.29766666666667, s.clothing.mud);
    p.first = false;
    try owner.steer(&s, .{ .ticks = 2 * HZ });
    for (0..2 * HZ) |_| try owner.advance(&s, 1);
    try eq(0.29433333333333, s.clothing.mud);

    for ([_]bool{ false, true }) |deep| {
        for (0..@intCast(m.n * m.n)) |i| {
            const flat: i64 = @intCast(i);
            const at = m.cellCenter(@mod(flat, m.n), @divTrunc(flat, m.n));
            const depth = terrain.depth(m, .{ .x = at.x, .z = at.z });
            if (depth <= 0.05 or (depth > terrain.swim_depth) != deep) continue;
            p.x = at.x;
            p.z = at.z;
            break;
        } else return error.MissingWater;
        if (!deep) {
            for (0..3 * HZ) |_| try owner.advance(&s, 1);
            try t.expect(!p.swimming);
            try eq(0.73933333333333, s.clothing.mud);
            const dirty = try s.checkpoint(t.allocator);
            defer t.allocator.free(dirty);
            const before = s.clothing;
            s.clothing = .{};
            const clean = try s.checkpoint(t.allocator);
            defer t.allocator.free(clean);
            try t.expectEqualSlices(u8, dirty, clean);
            s.clothing = before;
        } else {
            for (0..2 * HZ) |_| try owner.advance(&s, 1);
            try t.expect(p.swimming);
            try eq(0.336, s.clothing.mud);
            for (0..2 * HZ) |_| try owner.advance(&s, 1);
            try eq(0, s.clothing.mud);
        }
    }
}

test "field parity climbing owner changes stance while moving and fires from the same sight line" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    const m = &park.world.get().map;
    const p = &s.owner;
    // Select a dry triangle that keeps a constant uphill grade through
    // all three short steps and their 60 cm look-ahead probes.
    search: for (3..125) |x| {
        for (3..125) |z| {
            if (m.isWater(@intCast(x), @intCast(z)) or m.isBuilt(@intCast(x), @intCast(z))) continue;
            const site = m.cellCenter(@intCast(x), @intCast(z));
            const rise = m.groundY(site.x, site.z + 0.6) - m.groundY(site.x, site.z);
            if (rise < 0.25 or rise > 0.44) continue;
            const clear = terrain.walk(&s, .{ .x = site.x, .z = site.z }, 0, 0.5, false);
            if (clear.x != site.x or clear.z <= site.z + 0.20) continue;
            try owner.place(&s, site.x, site.z, 0);
            if (p.x == site.x and p.z == site.z) break :search;
        }
    } else return error.NoSlope;
    s.time.pause();
    p.first = true;
    var camera = rig();
    var controls = walk.Controls{};
    for ([_]owner.Stance{ .stand, .crouch, .prone }, [_]f64{ 1.6, 1.1, 0.45 }, [_]f64{ 1.65, 1.05, 0.38 }, 0..) |stance, speed, height, n| {
        const before = p.z;
        const grade = (m.groundY(p.x, p.z + 0.6) - m.groundY(p.x, p.z)) / 0.6;
        try owner.steer(&s, .{ .forward = 1, .stance = stance, .running = false, .pitch = 0.6, .jump = stance != .stand });
        try owner.advance(&s, 1);
        try t.expectEqual(stance, p.stance);
        try eq(0, p.jump);
        try eq(speed / HZ / (1 + 2.2 * (grade - 0.2)), p.z - before);
        try eq(p.y, m.groundY(p.x, p.z));
        // A paused frame can clear the sub-tick remainder.
        s.time.phase = std.time.ns_per_s - 1;
        controls.orient(&s, &camera);
        try eq(p.y + height, camera.target[1]);
        const ray = target.Line.from(p, 0, 0);
        inline for (0..3) |axis| try eq(ray.origin[axis], camera.target[axis]);
        if (stance == .prone) try t.expect(ray.origin[2] - p.z < 1.3);
        try s.submit(.{ .survival = .{ .fire = .eye } });
        try t.expectEqual(4 - n, s.survival.gear.loaded);
        try s.playerFrame(1_150_000_000);
    }
}

test "field parity the owner cannot squeeze a closed gap between a building corner and a giant tree in Summit Run" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    try s.submit(.{ .edit = &.{.{ .tool = .giant_tree, .x = 64, .z = 10 }} });
    const m = &park.world.get().map;
    const tree = for (s.scenery.rows) |row| {
        const c = m.cellOf(row.x, row.z);
        if (c.x == 64 and c.z == 10 and row.kind == .giant) break row;
    } else return error.NoTree;
    const sign: f64 = if (tree.x < 129) -1 else 1;
    const wall: f64 = if (sign < 0) 128 else 130;
    const at: i32 = if (sign < 0) 63 else 65;
    _ = m.setCell(10 * 128 + at, park.map.BUILT, 0, 0, 0, false);
    for ([_]bool{ false, true }) |summit| {
        s.scenario.id = if (summit) .summit else .none;
        s.progress.mode = if (summit) .mission else .reserve;
        var here = terrain.Position{ .x = wall - sign * 0.02, .z = tree.z - 1.6 };
        for (0..60) |_| {
            here = terrain.walk(&s, here, 0, 0.10, summit);
            const c = m.cellOf(here.x, here.z);
            try t.expect(!m.isBuilt(c.x, c.z));
            try t.expect(std.math.hypot(here.x - tree.x, here.z - tree.z) >= 1.0999);
        }
        try t.expect(here.z < tree.z and here.z > tree.z - 1.6);
        // The path remains passable around the opposite side.
        for (0..18) |_| here = terrain.walk(&s, here, 0, -0.1, summit);
        for (0..27) |_| here = terrain.walk(&s, here, -sign * 0.1, 0, summit);
        for (0..45) |_| here = terrain.walk(&s, here, 0, 0.1, summit);
        try t.expect(here.z > tree.z + 1);
    }
}

test "field parity a chase view comes in before a trunk and recovers in the clear" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    try s.submit(.{ .edit = &.{.{ .tool = .tree, .x = 64, .z = 10 }} });
    const m = &park.world.get().map;
    const tree = for (s.scenery.rows) |row| {
        const cell = m.cellOf(row.x, row.z);
        if (cell.x == 64 and cell.z == 10 and row.kind != .rock) break row;
    } else return error.NoTree;
    try owner.place(&s, tree.x, tree.z - 3.2, std.math.pi);
    s.owner.first = false;
    var controls = walk.Controls{};
    var view = rig();
    controls.orient(&s, &view);
    try t.expect(view.distance > 0.6 and view.distance < 3.2);
    const shortened = view;
    try s.submit(.{ .owner = .view });
    controls.orient(&s, &view);
    try t.expectEqual(0, view.distance);
    try s.submit(.{ .owner = .view });
    controls.orient(&s, &view);
    try t.expectEqual(shortened, view);
    s.owner.yaw = std.math.pi / 2.0;
    controls.orient(&s, &view);
    try t.expectEqual(controls.width, view.distance);
}

test "field parity with a wall at the owner's back the borrowed eyes keep the same lens" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    try field.place(&s, 64, 9, 0);
    s.survival.life.pack.wood = 30;
    try s.submit(.{ .survival = .{ .build = .cabin } });
    try owner.place(&s, 129.55, 19.6, std.math.pi);
    const p = &s.owner;
    p.first = true;
    var controls = walk.Controls{};
    var view = rig();
    for ([_]f64{ -0.1, 0, 0.3 }) |pitch| {
        p.pitch = pitch;
        controls.orient(&s, &view);
        const eyes = view;
        try s.submit(.{ .owner = .view });
        controls.orient(&s, &view);
        try t.expect(!p.first);
        try t.expectEqual(0, view.distance);
        try t.expectEqual(eyes.vertical_fov, view.vertical_fov);
        try t.expectEqual(eyes, view);
        try s.submit(.{ .owner = .view });
    }
    p.yaw = 0;
    p.first = false;
    controls.orient(&s, &view);
    try t.expectEqual(controls.width, view.distance);
}
