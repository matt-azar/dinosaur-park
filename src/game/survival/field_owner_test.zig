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
