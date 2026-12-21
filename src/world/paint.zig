//! Cell-center test from BuildTool._paint_cells. The bounding rectangle
//! can be clipped at a map edge without moving the center of the stroke.
const std = @import("std");

pub const Disc = struct {
    x: u16,
    z: u16,
    radius: u8,

    pub fn contains(self: Disc, x: usize, z: usize) bool {
        const dx = @max(x, self.x) - @min(x, self.x);
        const dz = @max(z, self.z) - @min(z, self.z);
        const r: usize = self.radius;
        return dx * dx + dz * dz <= r * (r + 1);
    }

    pub fn touches(self: Disc, x: usize, z: usize, w: usize, d: usize) bool {
        return self.contains(std.math.clamp(@as(usize, self.x), x, x + w - 1), std.math.clamp(@as(usize, self.z), z, z + d - 1));
    }
};

test "paint reaches the near edge without clipping the corners of the enclosing square" {
    const brush = Disc{ .x = 6, .z = 6, .radius = 4 };
    var count: usize = 0;
    for (0..13) |z| for (0..13) |x| {
        if (brush.contains(x, z)) count += 1;
    };
    try std.testing.expectEqual(69, count);
    try std.testing.expect(brush.contains(2, 6) and brush.contains(8, 10));
    for ([_]usize{ 2, 10 }) |z| for ([_]usize{ 2, 10 }) |x| {
        try std.testing.expect(!brush.contains(x, z));
    };
    try std.testing.expect(!brush.touches(0, 0, 3, 3));
    try std.testing.expect(brush.touches(0, 0, 4, 4));
}
