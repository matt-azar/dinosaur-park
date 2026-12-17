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
        const moved = try st.paint(&draft.grid);
        draft.grading = true;
        const amount = if (!moved or s.isReserve() or s.economy == null) 0 else cost(s.catalog.?.data().settings.cost_terrain, st.size);
        if (submit) {
            if (amount != 0) try s.economy.?.check(.{ .category = .construction, .amount = amount });
            try draft.publish(s);
        }
        return amount;
    }

    fn paint(st: Stroke, g: *Grid) !bool {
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
            if (distance > r or ground.locked(g, vx, vz)) continue;
            const t = 1 - distance / r;
            const weight = t * t * (3 - 2 * t);
            const value = switch (st.mode) {
                .raise => old + 0.35 * weight,
                .lower => old - 0.35 * weight,
                .level => std.math.lerp(old, st.target, 0.5 * (0.35 + weight)),
                .pond => std.math.lerp(old, sea - 1.6, 0.35 * (0.35 + weight)),
            };
            const next: f32 = @floatCast(std.math.clamp(value, sea - 6, sea + 72));
            if (@abs(old - next) <= @max(0.00001, 0.00001 * @abs(old))) continue;
            if ((vx == 0 or vz == 0 or vx == g.h.n or vz == g.h.n) and old < sea and next >= sea) return error.IslandBorder;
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
    const st = Stroke{ .mode = .raise, .x = 6, .z = 6 };
    try t.expect(try st.paint(&g));
    try t.expectEqual(1, g.heights[5 * 17 + 5]);
    try t.expectApproxEqAbs(1.35, g.heights[6 * 17 + 6], 0.0001);
    try t.expectEqual(1, g.heights[8 * 17 + 8]);
    try t.expectApproxEqAbs(1.0364, g.heights[8 * 17 + 6], 0.0001);
    const pond = Stroke{ .mode = .pond, .x = 9, .z = 8 };
    for (0..4) |_| _ = try pond.paint(&g);
    try t.expect(g.water[8 * 16 + 9] != 0);
    try t.expectEqual(2, cost(10, 0));
    try t.expectEqual(10, cost(10, 2));
    try t.expectEqual(116, cost(10, 10));
}
