//! One step of the shipping BuildTool terrain brush. The unrounded center
//! is in grid corners. A held Flatten drag keeps the first corner's height.
//! Scripts and precise rectangles continue to use the rectangular edit.
const std = @import("std");
const edit = @import("edit.zig");
const ground = @import("edit_ground.zig");
const Grid = @import("world_grid.zig").Grid;
const Sim = @import("../game/simulation/simulation.zig").Simulation;

pub const max_size = 10;
pub fn cost(unit: u32, size: u8) u64 {
    // r = 1 + 0.75 * size. Radius 2.5 is one base charge. The half
    // corner of extra reach used to grade pond banks is never billed.
    const quarters: u64 = 4 + 3 * @as(u64, size);
    return @max(2, (@as(u64, unit) * quarters * quarters + 50) / 100);
}

pub const Stroke = struct {
    mode: enum { raise, lower, level, pond },
    x: f64,
    z: f64,
    target: f64 = 0,
    size: u8 = 2,

    pub fn validate(st: Stroke) !void {
        if (!std.math.isFinite(st.x) or !std.math.isFinite(st.z) or st.x < 0 or st.z < 0 or st.size > max_size) return error.InvalidEditBounds;
        if (!std.math.isFinite(st.target)) return error.InvalidTerrainAmount;
    }
    pub fn radius(st: Stroke) f64 {
        return 1 + 0.75 * @as(f64, @floatFromInt(st.size)) + (if (st.mode == .pond) @as(f64, 0.5) else 0);
    }

    pub fn apply(st: Stroke, s: *Sim, submit: bool) !u64 {
        var draft = try edit.Draft.init(s);
        defer draft.deinit();
        try draft.grading(s);
        const moved = try st.paint(&draft.grid, draft.guards.?);
        const amount = if (!moved or s.isReserve() or s.economy == null) 0 else cost(s.catalog.?.data().settings.cost_terrain, st.size);
        if (submit) {
            if (amount != 0) try s.economy.?.check(.{ .category = .construction, .amount = amount });
            try draft.publish(s);
        }
        return amount;
    }

    fn paint(st: Stroke, g: *Grid, guards: []const ground.Guard) !bool {
        try st.validate();
        const edge: f64 = @floatFromInt(g.h.n);
        if (st.x > edge or st.z > edge) return error.InvalidEditBounds;
        const r = st.radius();
        const x: usize = @intFromFloat(@max(0, @floor(st.x - r)));
        const z: usize = @intFromFloat(@max(0, @floor(st.z - r)));
        const right: usize = @intFromFloat(@min(edge, @ceil(st.x + r)));
        const bottom: usize = @intFromFloat(@min(edge, @ceil(st.z + r)));
        const w = right - x;
        const d = bottom - z;
        const sea = g.h.level;
        var storage: [21 * 21]f32 = undefined;
        const heights = storage[0 .. (w + 1) * (d + 1)];
        var moved = false;
        var changed = false;
        for (z..bottom + 1) |vz| for (x..right + 1) |vx| {
            const i = vz * (g.h.n + 1) + vx;
            const height = &heights[(vz - z) * (w + 1) + vx - x];
            height.* = g.heights[i];
            const old: f64 = height.*;
            const distance = std.math.hypot(@as(f64, @floatFromInt(vx)) - st.x, @as(f64, @floatFromInt(vz)) - st.z);
            if (distance > r) continue;
            const t = 1 - distance / r;
            const weight = t * t * (3 - 2 * t);
            const value = switch (st.mode) {
                .raise => old + 0.35 * weight,
                .lower => old - 0.35 * weight,
                .level => std.math.lerp(old, st.target, 0.5 * (0.35 + weight)),
                .pond => std.math.lerp(old, sea - 1.6, 0.35 * (0.35 + weight)),
            };
            const next = ground.constrain(g, guards, vx, vz, @floatCast(std.math.clamp(value, sea - 6, sea + 72)));
            if (@abs(old - next) <= @max(0.00001, 0.00001 * @abs(old))) continue;
            moved = moved or @abs(next - old) > 0.003;
            changed = true;
            height.* = next;
        };
        if (!changed) return error.NoChange;
        try ground.install(g, heights, x, z, w, d);
        return moved;
    }
};

test "round grading respects occupied corners, soft edges, pond banks and per-step prices" {
    const t = std.testing;
    var g = try Grid.init(t.allocator, 16, 2, 0);
    defer g.deinit();
    @memset(g.heights, 1);
    g.updateWater();
    g.built[4 * 16 + 4] = 1;
    const guards: [16 * 16]ground.Guard = @splat(.open);
    const st = Stroke{ .mode = .raise, .x = 6, .z = 6 };
    try t.expect(try st.paint(&g, &guards));
    try t.expectEqual(1, g.heights[5 * 17 + 5]);
    try t.expectApproxEqAbs(1.35, g.heights[6 * 17 + 6], 0.0001);
    try t.expectEqual(1, g.heights[8 * 17 + 8]);
    try t.expectApproxEqAbs(1.0364, g.heights[8 * 17 + 6], 0.0001);
    const pond = Stroke{ .mode = .pond, .x = 9, .z = 8 };
    for (0..4) |_| _ = try pond.paint(&g, &guards);
    try t.expect(g.water[8 * 16 + 9] != 0);
    try t.expectEqual(2, cost(10, 0));
    try t.expectEqual(10, cost(10, 2));
    try t.expectEqual(116, cost(10, 10));
}

test "shipping terrain probe matches every quote and vertex and cell-center samples" {
    const t = std.testing;
    const prices = [_]u64{ 2, 5, 10, 17, 26, 36, 48, 63, 78, 96, 116 };
    for (prices, 0..) |price, size| try t.expectEqual(price, cost(10, @intCast(size)));
    var g = try Grid.init(t.allocator, 32, 2, 0);
    defer g.deinit();
    const guards: [32 * 32]ground.Guard = @splat(.open);
    // The measurements are from grade.gd. Each row gives the heights at
    // the central vertex and two corners to its right, starting at 2 m.
    const expected = [_][4][2]f32{
        .{ .{ 2.35, 2.0364 }, .{ 1.65, 1.9636 }, .{ 1.325, 1.773 }, .{ 0.299, 1.2323333 } },
        .{ .{ 2.281839, 2.107088 }, .{ 1.718161, 1.892913 }, .{ 1.422373, 1.672018 }, .{ 0.476002, 0.980068 } },
    };
    const center = 16 * 33 + 16;
    for ([_]f64{ 16, 16.5 }, expected) |at, table| {
        for (std.enums.values(@FieldType(Stroke, "mode")), table) |mode, pair| {
            @memset(g.heights, 2);
            g.updateWater();
            const brush = Stroke{ .mode = mode, .target = 1, .x = at, .z = at };
            try t.expect(try brush.paint(&g, &guards));
            try t.expectApproxEqAbs(pair[0], g.heights[center], 0.00001);
            try t.expectApproxEqAbs(pair[1], g.heights[center + 2], 0.00001);
        }
    }
    @memset(g.heights, 2);
    g.updateWater();
    const nearly = Stroke{ .mode = .level, .target = 1.998, .x = 16, .z = 16 };
    try t.expect(!try nearly.paint(&g, &guards));
    try t.expectApproxEqAbs(1.99865, g.heights[center], 0.00001);
    @memset(g.heights, 2);
    g.updateWater();
    const pond = Stroke{ .mode = .pond, .x = 16.5, .z = 16.5, .size = 5 };
    for (0..8) |_| try t.expect(try pond.paint(&g, &guards));
    try t.expectApproxEqAbs(-1.5720464, g.heights[center], 0.00001);
    try t.expect(g.water[16 * 32 + 16] != 0);
    for ([_]f32{ 71.95, -5.95 }, [_]f32{ 72, -6 }) |h, limit| {
        @memset(g.heights, h);
        g.updateWater();
        const brush = Stroke{ .mode = if (h > 0) .raise else .lower, .x = 16, .z = 16 };
        try t.expect(try brush.paint(&g, &guards));
        try t.expectEqual(limit, g.heights[center]);
    }
}
