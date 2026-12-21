//! Which ground cover chunks changed visibility this frame (item-214).
//!
//! godot/scripts/host.gd owns the cover chunk nodes. It used to test every
//! chunk's box against the eye each frame and set `visible` on every node:
//! about 1,300 chunks on Huge, 0.7-0.9 ms in cloud. This table keeps the
//! boxes and each chunk's last visibility, makes the same test, and hands
//! back only the chunks whose visibility changed.
//!
//! The rule is `_update_terrain`'s: with cover off (Clutter off, or the
//! title screen) every chunk hides. Otherwise a chunk shows when the closest
//! point of its box lies within the clutter distance of the eye.
const std = @import("std");

/// Floats per box: min x, y, z, then max x, y, z.
pub const box_floats = 6;

const unknown: u8 = 2;

pub const Vis = struct {
    gpa: std.mem.Allocator,
    boxes: std.ArrayList([box_floats]f32) = .empty,
    /// 0 hidden, 1 shown, `unknown` until first sent.
    shown: std.ArrayList(u8) = .empty,
    ops: std.ArrayList(i32) = .empty,

    pub fn deinit(self: *Vis) void {
        self.boxes.deinit(self.gpa);
        self.shown.deinit(self.gpa);
        self.ops.deinit(self.gpa);
    }

    /// New chunks (after a terrain rebuild): every chunk is sent again.
    pub fn setBoxes(self: *Vis, flat: []const f32) !void {
        const n = flat.len / box_floats;
        try self.boxes.resize(self.gpa, n);
        try self.shown.resize(self.gpa, n);
        for (self.boxes.items, 0..) |*b, i| b.* = flat[i * box_floats ..][0..box_floats].*;
        @memset(self.shown.items, unknown);
    }

    /// Chunks whose visibility changed, one lane each: `index * 2 + shown`.
    pub fn update(self: *Vis, eye: [3]f32, dist: f32, show: bool) ![]const i32 {
        self.ops.clearRetainingCapacity();
        const max_d2 = dist * dist;
        for (self.boxes.items, self.shown.items, 0..) |b, *was, i| {
            const now: u8 = if (show) @intFromBool(closestD2(b, eye) <= max_d2) else 0;
            if (now == was.*) continue;
            was.* = now;
            try self.ops.append(self.gpa, @intCast(i * 2 + now));
        }
        return self.ops.items;
    }
};

fn closestD2(b: [box_floats]f32, eye: [3]f32) f32 {
    var d2: f32 = 0;
    inline for (0..3) |k| {
        const d = std.math.clamp(eye[k], b[k], b[k + 3]) - eye[k];
        d2 += d * d;
    }
    return d2;
}

test "only changes are sent, cover off hides all, new boxes send again" {
    var v: Vis = .{ .gpa = std.testing.allocator };
    defer v.deinit();
    try v.setBoxes(&.{ 0, 0, 0, 10, 1, 10, 100, 0, 0, 110, 1, 10 });
    try std.testing.expectEqualSlices(i32, &.{ 1, 2 }, try v.update(.{ 5, 2, 5 }, 45, true));
    try std.testing.expectEqual(0, (try v.update(.{ 6, 2, 5 }, 45, true)).len);
    // Moving east: the far chunk comes into reach, the near one leaves.
    try std.testing.expectEqualSlices(i32, &.{ 0, 3 }, try v.update(.{ 80, 2, 5 }, 25, true));
    try std.testing.expectEqualSlices(i32, &.{2}, try v.update(.{ 80, 2, 5 }, 25, false));
    try std.testing.expectEqual(0, (try v.update(.{ 5, 2, 5 }, 45, false)).len);
    try v.setBoxes(&.{ 0, 0, 0, 10, 1, 10 });
    try std.testing.expectEqualSlices(i32, &.{0}, try v.update(.{ 5, 2, 5 }, 45, false));
}

test "a box edge exactly at the distance shows" {
    var v: Vis = .{ .gpa = std.testing.allocator };
    defer v.deinit();
    try v.setBoxes(&.{ 45, 0, 0, 50, 1, 1 });
    try std.testing.expectEqualSlices(i32, &.{1}, try v.update(.{ 0, 0, 0 }, 45, true));
}
