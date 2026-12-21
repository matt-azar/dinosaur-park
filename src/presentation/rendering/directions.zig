//! Fixed samples for circular meshes. Keep the original f32 operation
//! order and the closing angle, whose sine need not be exactly zero.
const std = @import("std");

pub const Sample = struct { angle: f32, sin: f32, cos: f32 };
pub fn circle(comptime n: usize, comptime formula: enum { divide_last, fixed_step }) [n + 1]Sample {
    @setEvalBranchQuota(5000);
    var result: [n + 1]Sample = undefined;
    const count: f32 = @floatFromInt(n);
    for (&result, 0..) |*sample, i| {
        const index: f32 = @floatFromInt(i);
        const angle = switch (formula) {
            .divide_last => std.math.tau * index / count,
            .fixed_step => index * (std.math.tau / count),
        };
        sample.* = .{ .angle = angle, .sin = @sin(angle), .cos = @cos(angle) };
    }
    return result;
}

test "fixed rings preserve runtime f32 directions through the closing sample" {
    inline for (.{ 6, 10, 16, 24, 32, 36, 48, 72 }) |n| {
        const by_index = comptime circle(n, .divide_last);
        const by_step = comptime circle(n, .fixed_step);
        for (by_index, by_step, 0..) |a, b, i| {
            const x: f32 = @floatFromInt(i);
            const angle = std.math.tau * x / n;
            const spaced = x * (std.math.tau / @as(f32, n));
            try std.testing.expectEqual([2]f32{ @sin(angle), @cos(angle) }, [2]f32{ a.sin, a.cos });
            try std.testing.expectEqual([2]f32{ @sin(spaced), @cos(spaced) }, [2]f32{ b.sin, b.cos });
        }
    }
}
