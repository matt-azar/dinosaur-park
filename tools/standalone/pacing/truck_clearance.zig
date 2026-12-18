// Copied into a disposable comparison build by trucks.py. Exercise the
// same packed single edges as Map.gatherFences, even ones near a bumper
// that would lose a vote if another wall already blocked the whole move.
const std = @import("std");
const park = @import("park");
const exact = @import("game/vehicles/vehicle_clearance.zig");
const double = @import("game/vehicles/clearance_double.zig");
const triple = @import("game/vehicles/clearance_triple.zig");
const motion = @import("game/vehicles/vehicle_motion.zig");

const Result = struct {
    false_clear: usize = 0,
    false_block: usize = 0,
    off_center: usize = 0,

    fn record(self: *Result, expected: bool, actual: bool, origin: bool) void {
        if (origin and actual != expected) self.off_center += 1;
        if (expected and !actual) self.false_block += 1;
        if (!expected and actual) self.false_clear += 1;
    }
};

test "truck clearance matrix" {
    defer park.world.shutdown();
    const m = &park.world.get().map;
    const shape = motion.body(.maintenance);
    const n = 20;
    var heights = park.storage.host.PackedFloat32Array.fromSlice(&@as([(n + 1) * (n + 1)]f32, @splat(1)));
    defer heights.deinit();
    for ([_]f64{ 2, 1.75 }) |cell| {
        try std.testing.expect(m.setHeights(&heights, n, cell));
        var turns: struct { exact.Turns, double.Turns, triple.Turns } = .{ exact.Turns{}, double.Turns{}, triple.Turns{} };
        var outcomes: [3]Result = @splat(.{});
        var total: usize = 0;
        var blocked: usize = 0;
        for (0..36) |position| {
            const x: u32 = @intCast(7 + position % 6);
            const z: u32 = @intCast(7 + position / 6);
            for ([_]u32{ 0, 1 << 25, 1 << 26 }) |kind| {
                for ([_]u32{ 0, 1 << 24 }) |axis| {
                    var fences = park.map.Fences{ .n = 1 };
                    fences.edges[0] = x | (z << 12) | axis | kind;
                    // One regular A* node and 81 possible starts in its cell.
                    for (0..82) |i| {
                        var p = m.cellCenter(10, 10);
                        if (i != 0) {
                            p.x += (@as(f64, @floatFromInt((i - 1) % 9)) - 4) * cell * 0.12;
                            p.z += (@as(f64, @floatFromInt((i - 1) / 9)) - 4) * cell * 0.12;
                        }
                        var edges: struct { exact.Edges, double.Edges, triple.Edges } = .{
                            exact.Edges{ .count = 1, .near_turn = true },
                            double.Edges{ .count = 1, .near_turn = true },
                            triple.Edges{ .count = 1, .near_turn = true },
                        };
                        for (0..exact.start_dir + 1) |from| {
                            if ((i != 0) != (from == exact.start_dir)) continue;
                            const prev: u8 = @intCast(from);
                            for (0..8) |k| {
                                const dir: u8 = @intCast(k);
                                if (exact.turns[prev][dir] == exact.prohibited) continue;
                                const q = m.cellCenter(10 + park.route.STEP_X[k], 10 + park.route.STEP_Z[k]);
                                const expected = exact.fullSweep(m, &fences, p, q, prev, dir, shape);
                                total += 1;
                                blocked += @intFromBool(!expected);
                                inline for (0..3) |j| {
                                    const answer = edges[j].clear(m, &turns[j], fences.edges[0..1], p, q, prev, dir, shape);
                                    outcomes[j].record(expected, answer, i != 0);
                                }
                            }
                        }
                    }
                }
            }
        }
        for ([_][]const u8{ "exact", "double", "triple" }, outcomes) |mode, result| {
            std.debug.print("\nMATRIX {s} grid={d} cases={d} blocked={d} false_clear={d} false_block={d} start_mismatches={d}", .{
                mode, cell, total, blocked, result.false_clear, result.false_block, result.off_center,
            });
        }
        std.debug.print("\n", .{});
        try std.testing.expect(blocked > 0 and blocked < total);
        try std.testing.expectEqual(Result{}, outcomes[0]);
    }
}
