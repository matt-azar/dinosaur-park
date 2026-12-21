//! Sweep the same world-space skinned meshes that field shots use.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const field = @import("field_test.zig");
const Sim = @import("../simulation/simulation.zig").Simulation;
const target = @import("../wildlife/wild_target.zig");
const pose = @import("../../presentation/wild_pose.zig");
const hatch = @import("../dinosaurs/hatch.zig");
const Vec = @Vector(3, f64);

fn point(world: [16]f32, local: @Vector(3, f32)) Vec {
    var xyz: Vec = undefined;
    inline for (0..3) |axis| xyz[axis] = world[12 + axis] + world[axis] * local[0] + world[4 + axis] * local[1] + world[8 + axis] * local[2];
    return xyz;
}

fn traceZone(s: *Sim, row: usize, model: anytype, zone: target.Zone) !void {
    const mesh = model.mesh;
    var probes: usize = 0;
    errdefer std.debug.print("{s} missed at tick {d} after {d} rays\n", .{ @tagName(zone), s.time.tick, probes });
    var i: usize = 0;
    while (i < mesh.faces.len) : (i += 3) {
        const tri = mesh.faces[i..][0..3];
        if (mesh.vertices[tri[0]].zone != zone or mesh.vertices[tri[1]].zone != zone or mesh.vertices[tri[2]].zone != zone) continue;
        const center = (mesh.scratch[tri[0]] + mesh.scratch[tri[1]] + mesh.scratch[tri[2]]) / @as(@Vector(3, f32), @splat(3));
        const world = point(model.world, center);
        const map = &park.world.get().map;
        if (world[1] < map.heightAt(world[0], world[2]) + 0.14) continue;
        for ([_]f64{ -1, 1 }) |side| {
            const ray = target.Line{ .origin = world + Vec{ side * 5, 0, 0 }, .dir = .{ -side, 0, 0 } };
            var surface = target.Pick{ .distance = 7 };
            mesh.cast(model.world, ray, row, &surface);
            probes += 1;
            if (surface.zone != zone) continue;
            const actual = target.trace(s, ray, 7);
            if (actual.zone != zone) continue;
            try t.expectEqual(row, actual.row);
            try t.expectApproxEqAbs(surface.distance, actual.distance, 0.00001);
            try t.expect(actual.distance > 0 and actual.distance <= 5.0001);
            return;
        }
        if (probes >= 64) break;
    }
    return error.MissedAnatomicalZone;
}

test "field parity translating animated skins resolve all six zones and miss just above the silhouette" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    for ([_][]const u8{ "deinonychus", "edmontosaurus" }) |species| {
        defer park.world.shutdown();
        var s = try field.load(bytes);
        defer s.deinit();
        const h = try hatch.founder(&s.population.?, s.catalog.?.data(), .{ .species = species, .x = 64, .z = 10 }, true);
        const d = s.population.?.herd.kernel.dinoRow(h.index);
        d.heading = 0;
        d.speed = 1.5;
        d.growth = 1;
        var start: ?@Vector(3, f32) = null;
        for (0..8) |tick| {
            s.time.tick += 1;
            d.pz = d.z;
            d.z += 0.1;
            try pose.advance(&s);
            if (tick != 0 and tick != 7) continue;
            const model = try pose.sample(&s, h.index);
            const pt = model.mesh.scratch[0];
            if (start) |first| try t.expect(@reduce(.Max, @abs(first - pt)) > 0.0001);
            start = pt;
            for ([_]target.Zone{ .head, .neck, .chest, .body, .limb, .tail }) |zone| try traceZone(&s, h.index, model, zone);
            var top = point(model.world, model.mesh.scratch[0]);
            for (model.mesh.scratch[1..]) |v| {
                const xyz = point(model.world, v);
                if (xyz[1] > top[1]) top = xyz;
            }
            const graze = target.Line{ .origin = top + Vec{ -5, 0.002, 0 }, .dir = .{ 1, 0, 0 } };
            try t.expectEqual(null, target.trace(&s, graze, 10).zone);
        }
    }
}

test "field parity a high chase camera fires from the eye into intervening terrain" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    s.progress.mode = .sandbox;
    try s.submit(.{ .edit = &.{
        .{ .tool = .level, .x = 59, .z = 6, .width = 11, .depth = 13, .amount = 2 },
        .{ .tool = .level, .x = 60, .z = 12, .width = 9, .depth = 3, .amount = 7 },
    } });
    s.progress.mode = .reserve;
    try field.place(&s, 64, 9, 0);
    s.time.tick = 7;
    const p = &s.owner;
    p.first = false;
    p.pitch = -0.17;
    var control = @import("../../presentation/walk.zig").Controls{ .width = 11 };
    var camera = @import("../../presentation/rendering/camera.zig").Orbit{ .target = @splat(0), .distance = 26, .extent = 256 };
    control.orient(&s, &camera);
    try t.expect(camera.distance > 9);
    const eye = camera.camera(1).eye;
    try t.expect(eye[1] > p.y + p.eye() + 3);
    try s.submit(.{ .wildlife = .{ .livestock = .{ .kind = .goat, .x = 64, .z = 16 } } });
    try s.submit(.{ .survival = .{ .fire = .chase } });
    var bullet = s.survival.gear.air[0].?;
    try t.expectApproxEqAbs(p.y + p.eye(), bullet.from[1], 1e-6);
    try t.expectApproxEqAbs(p.z, bullet.from[2], 1e-6);
    try t.expect(bullet.step(&s, false));
    const hit = s.survival.gear.impact;
    try t.expectEqual(s.time.tick, hit.tick);
    try t.expect(hit.z > p.z and hit.z < 30 and !hit.water);
    try t.expect(!s.population.?.herd.kernel.stockRow(0).has(park.animals.SF.SF_DEAD));
}

test "field parity the nearest trunk takes the axe before a low goat, then the goat in front takes exactly one blow" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    for ([_]bool{ false, true }) |giant| {
        defer park.world.shutdown();
        var s = try field.load(bytes);
        defer s.deinit();
        try s.submit(.{ .wildlife = .{ .livestock = .{ .kind = .goat, .x = 64, .z = 11 } } });
        try s.submit(.{ .edit = &.{.{ .tool = if (giant) .giant_tree else .tree, .x = 64, .z = 10 }} });
        const map = &park.world.get().map;
        const goat = s.population.?.herd.kernel.stockRow(0);
        const tree = for (s.scenery.rows) |r| {
            const c = map.cellOf(r.x, r.z);
            if (c.x == 64 and c.z == 10 and r.kind != .rock) break r;
        } else return error.NoTree;
        const owner = @import("../player/owner.zig");
        try owner.place(&s, tree.x, tree.z - 1.42, 0);
        s.time.pause();
        s.owner.stance = .crouch;
        s.owner.pitch = -0.25;
        goat.growth = 1;
        goat.x = tree.x;
        goat.z = tree.z + 0.55;
        goat.y = s.owner.y;
        const camp = @import("camp.zig");
        const steps = camp.workLeft(&s).?;
        try s.submit(.{ .survival = .harvest });
        try s.playerFrame(720_000_000);
        try t.expect(!goat.has(park.animals.SF.SF_DEAD));
        try t.expectEqual(steps - 1, camp.workLeft(&s).?);
        // Turn around and swing with the animal between us and the tree.
        try owner.place(&s, tree.x, tree.z + 2.28, std.math.pi);
        s.owner.stance = .crouch;
        s.owner.pitch = -0.25;
        goat.z = tree.z + 1.1;
        goat.y = s.owner.y;
        try s.submit(.{ .survival = .harvest });
        try s.playerFrame(420_000_000);
        try t.expect(goat.has(park.animals.SF.SF_DEAD));
        try t.expectEqual(steps - 1, camp.workLeft(&s).?);
        try s.playerFrame(300_000_000);
        try t.expectEqual(1, s.survival.gear.current.stock);
    }
}

test "field parity a moving dinosaur crosses the 2.4 metre axe boundary during the raise" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    const h = try hatch.founder(&s.population.?, s.catalog.?.data(), .{ .species = "allosaurus", .x = 64, .z = 10 }, true);
    const d = s.population.?.herd.kernel.dinoRow(h.index);
    s.time.pause();
    d.growth = 1;
    d.heading = std.math.pi * 0.5;
    d.health = 1;
    const model = try pose.sample(&s, h.index);
    const mesh = model.mesh;
    // Broadside with the horizontal eye ray through the nearest triangle.
    // The other strokes drop at least 27 cm and cannot extend beyond it.
    var nearest: f64 = std.math.inf(f64);
    var center: Vec = @splat(std.math.inf(f64));
    var i: usize = 0;
    while (i < mesh.faces.len) : (i += 3) {
        const tri = mesh.faces[i..][0..3];
        const a = point(model.world, mesh.scratch[tri[0]]);
        const b = point(model.world, mesh.scratch[tri[1]]);
        const c = point(model.world, mesh.scratch[tri[2]]);
        nearest = @min(nearest, a[2], b[2], c[2]);
        const mid = (a + b + c) / @as(Vec, @splat(3));
        if (mid[2] < center[2] and mid[1] > d.y + 0.8) center = mid;
    }
    const p = &s.owner;
    p.x = center[0];
    p.y = center[1] - p.eye();
    p.z = nearest - 2.401;
    p.yaw = 0;
    p.pitch = 0;
    p.sync();
    // Placing the owner can turn the head toward the eye. Measure again
    // with that look target active before moving the body into the swing.
    const aim = target.Line.from(p, 0, 0);
    const before = target.trace(&s, aim, 3);
    try t.expect(before.zone != null and before.distance > 2.4 and before.distance < 2.5);
    try s.submit(.{ .survival = .harvest });
    try s.playerFrame(720_000_000);
    try t.expectEqual(1, d.health);
    try t.expectEqual(0, s.survival.gear.axe);
    try s.submit(.{ .survival = .harvest });
    try s.playerFrame(410_000_000);
    d.z -= before.distance - 2.385;
    const hit = target.trace(&s, aim, 3);
    errdefer std.debug.print("Axe from {any} toward {any} nearest {d:.3}, distance {d:.3}, zone {any}, health {d:.3}\n", .{ aim.origin, center, nearest, hit.distance, hit.zone, d.health });
    try t.expect(hit.zone != null and hit.distance <= 2.4 and hit.distance >= 2.35);
    try t.expectEqual(1, d.health);
    try s.playerFrame(10_000_000);
    try t.expect(d.health < 1 and d.health > 0);
    const wounded = d.health;
    try s.playerFrame(300_000_000);
    try t.expectEqual(wounded, d.health);
}

test "field parity Summit Run jump stops at a fence and continues through a replacement gate" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    try field.place(&s, 64, 9, 0);
    s.survival.life.pack.wood = 10;
    const owner = @import("../player/owner.zig");
    for ([_]bool{ false, true }) |open| {
        s.progress.mode = .reserve;
        s.scenario.id = .none;
        try s.submit(.{ .survival = .{ .build = if (open) .gate else .fence } });
        s.progress.mode = .mission;
        s.scenario.id = .summit;
        try owner.steer(&s, .{ .forward = 1, .jump = true, .ticks = 35 });
        for (0..35) |_| {
            s.gates.advance();
            try owner.advance(&s, 1);
        }
        try t.expectEqual(open, s.owner.z > 20);
    }
}
