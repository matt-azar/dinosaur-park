//! Grade the shared row where a bridge meets a dry bank. ParkMap._level_banks
//! works across the whole width so a vehicle does not meet a separate step
//! on each side. Adjacent foundations and existing decks own their corners.
const std = @import("std");
const Grid = @import("world_grid.zig").Grid;
const terrain = @import("edit_ground.zig");
const transport = @import("edit_transport.zig");
const max_lanes = @max(transport.foot_width_max, transport.road_width, transport.track_width);

pub fn level(g: *Grid, at: usize, along_z: bool, lanes: usize, end: bool) !void {
    const n: usize = g.h.n;
    const x = at % n;
    const z = at / n;
    const w: usize = if (along_z) lanes else 1;
    const d: usize = if (along_z) 1 else lanes;
    const stride = w + 1;
    const across: usize = if (along_z) 1 else stride;
    const step: usize = if (along_z) stride else 1;
    const inner = if (end) 0 else step;
    const outer = step - inner;
    var heights: [2 * (max_lanes + 1)]f32 = undefined;
    var free: [2 * (max_lanes + 1)]bool = undefined;
    var total: f64 = 0;
    var count: usize = 0;
    for (0..d + 1) |row| {
        for (0..w + 1) |col| {
            const k = row * stride + col;
            heights[k] = g.heights[(z + row) * (n + 1) + x + col];
            free[k] = !terrain.locked(g, x + col, z + row);
            if (free[k] and (if (along_z) row == inner / stride else col == inner)) {
                total += heights[k];
                count += 1;
            }
        }
    }
    if (count == 0) return;
    const h: f32 = @floatCast(@max(total / @as(f64, @floatFromInt(count)), g.h.level + 0.25));
    var moved = false;
    for (0..lanes + 1) |lane| {
        const i = inner + lane * across;
        if (!free[i]) continue;
        moved = moved or @abs(heights[i] - h) > 0.002;
        heights[i] = h;
    }
    if (!moved) return;
    // Keep the outer edge of a low landing dry. The full stencil below
    // also checks neighboring infrastructure and the rim of the island.
    for (0..lanes) |lane| {
        const i = inner + lane * across;
        const j = outer + lane * across;
        const mean = (@as(f64, heights[i]) + heights[i + across] + heights[j] + heights[j + across]) * 0.25;
        if (mean >= g.h.level + 0.03) continue;
        for ([_]usize{ j, j + across }) |k| {
            if (free[k]) heights[k] = @max(heights[k], @as(f32, @floatCast(g.h.level + 0.1)));
        }
    }

    // An unsafe bank keeps its old relief. install rolls the corners back
    // before reporting a flood. A refused purchase never publishes the draft.
    terrain.install(g, &heights, x, z, w, d) catch |err| switch (err) {
        error.WouldFloodInfrastructure, error.IslandBorder => return,
    };
    for (0..d + 1) |row| {
        for (0..w + 1) |col| {
            const index = (z + row) * (n + 1) + x + col;
            const before = heights[row * stride + col];
            const after = g.heights[index];
            if (before == after) continue;
            const change = try g.bank_grades.getOrPut(g.arena.allocator(), index);
            if (!change.found_existing or change.value_ptr.after != before)
                change.value_ptr.* = .{ .before = before, .after = after }
            else
                change.value_ptr.after = after;
        }
    }
}

test "bridge approaches level uneven banks in both axes without moving a building" {
    const t = std.testing;
    for ([_]bool{ true, false }) |along_z| {
        for ([_]bool{ false, true }) |end| {
            var g = try Grid.init(t.allocator, 16, 2, 0);
            defer g.deinit();
            @memset(g.heights, 1);
            const step: usize = if (along_z) 17 else 1;
            const across: usize = if (along_z) 1 else 17;
            const start: usize = 5 * 17 + 5 + if (end) @as(usize, 0) else step;
            for (0..5) |i| g.heights[start + i * across] = @floatFromInt(i + 1);
            try level(&g, 5 * 16 + 5, along_z, 4, end);
            for (0..5) |i| try t.expectEqual(@as(f32, 3), g.heights[start + i * across]);
            try t.expectEqual(4, g.bank_grades.count());
            g.heights[start] = 7;
            g.built[5 * 16 + 5 - (if (along_z) @as(usize, 1) else 16)] = 1;
            try level(&g, 5 * 16 + 5, along_z, 4, end);
            try t.expectEqual(@as(f32, 7), g.heights[start]);
        }
    }
}
