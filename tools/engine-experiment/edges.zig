//! Alternative boundary condition for the experiment only. A repeated last
//! row and column move the kernel's safety margin beyond the playable grid.
const std = @import("std");
const HeightField = @import("height_field").HeightField;

pub fn extend(allocator: std.mem.Allocator, field: HeightField) !HeightField {
    const side: usize = @intCast(field.n + 1);
    const stride = side + 1;
    const grid = try allocator.alloc(f32, stride * stride);
    for (0..side) |z| {
        const row = grid[z * stride ..][0..stride];
        @memcpy(row[0..side], field.heights[z * side ..][0..side]);
        row[side] = row[side - 1];
    }
    @memcpy(grid[side * stride ..], grid[(side - 1) * stride ..][0..stride]);
    return .{ .heights = grid, .n = field.n + 1, .cell = field.cell };
}

pub const Comparison = struct {
    changed: usize = 0,
    interior_changed: usize = 0,
    max_delta: f64 = 0,

    pub fn record(self: *Comparison, padded: HeightField, x: f64, z: f64, baseline: f64) void {
        const delta = @abs(padded.heightAt(x, z) - baseline);
        if (delta == 0) return;
        self.changed += 1;
        self.max_delta = @max(self.max_delta, delta);
        const limit = @as(f64, @floatFromInt(padded.n - 1)) - 0.001;
        if (x / padded.cell <= limit and z / padded.cell <= limit) self.interior_changed += 1;
    }

    // Compare to actual mesh vertices, independently of the captured answers.
    pub fn report(self: Comparison, original: HeightField, padded: HeightField, out: *std.Io.Writer) !void {
        const side: usize = @intCast(original.n + 1);
        var original_error: f64 = 0;
        var padded_error: f64 = 0;
        var improved: usize = 0;
        var worse: usize = 0;
        for (original.heights, 0..) |height, i| {
            const x = @as(f64, @floatFromInt(i % side)) * original.cell;
            const z = @as(f64, @floatFromInt(i / side)) * original.cell;
            const before = @abs(original.heightAt(x, z) - height);
            const after = @abs(padded.heightAt(x, z) - height);
            original_error = @max(original_error, before);
            padded_error = @max(padded_error, after);
            if (after < before) improved += 1;
            if (after > before) worse += 1;
        }
        try out.print("EDGES changed={d} interior_changed={d} max_delta_m={d} extra_grid_bytes={d}\n", .{
            self.changed, self.interior_changed, self.max_delta, (padded.heights.len - original.heights.len) * @sizeOf(f32),
        });
        try out.print("VERTICES improved={d} worse={d} original_max_error_m={d} padded_max_error_m={d}\n", .{
            improved, worse, original_error, padded_error,
        });
    }
};
