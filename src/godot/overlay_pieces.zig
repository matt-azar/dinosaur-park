//! Which pieces of a vertex list changed since last frame (item-214).
//!
//! godot/scripts/host.gd builds the world overlay and the HUD as Godot
//! meshes. It used to build both whole every frame. The minimap moves every
//! frame, so the HUD as a whole nearly always differs, but most of it does
//! not. The HUD is therefore cut into fixed pieces drawn in order, and only
//! pieces whose bytes differ from the last frame's are built again.
const std = @import("std");

pub const Pieces = struct {
    gpa: std.mem.Allocator,
    last: std.ArrayList(u8) = .empty,
    /// Pieces that differ, in order. A piece past the new end counts too.
    changed: std.ArrayList(i32) = .empty,
    fresh: bool = true,

    pub fn deinit(self: *Pieces) void {
        self.last.deinit(self.gpa);
        self.changed.deinit(self.gpa);
    }

    /// Send every piece next time.
    pub fn dirty(self: *Pieces) void {
        self.fresh = true;
    }

    /// Compares `now` with the last list, `piece` bytes at a time.
    pub fn update(self: *Pieces, now: []const u8, piece: usize) ![]const i32 {
        self.changed.clearRetainingCapacity();
        const old = self.last.items;
        const count = std.math.divCeil(usize, @max(now.len, old.len), piece) catch unreachable;
        try self.changed.ensureTotalCapacity(self.gpa, count);
        for (0..count) |i| {
            if (self.fresh or !std.mem.eql(u8, cut(now, i, piece), cut(old, i, piece)))
                self.changed.appendAssumeCapacity(@intCast(i));
        }
        if (self.changed.items.len > 0) {
            // Until the copy is whole, a failure sends everything again.
            self.fresh = true;
            try self.last.resize(self.gpa, now.len);
            @memcpy(self.last.items, now);
        }
        self.fresh = false;
        return self.changed.items;
    }
};

/// Piece `i` of a list, empty past its end.
pub fn cut(all: anytype, i: usize, piece: usize) @TypeOf(all) {
    const start = @min(i * piece, all.len);
    return all[start..@min(start + piece, all.len)];
}

test "only pieces that differ are sent" {
    var p: Pieces = .{ .gpa = std.testing.allocator };
    defer p.deinit();
    try std.testing.expectEqualSlices(i32, &.{ 0, 1, 2 }, try p.update("aabbc", 2));
    try std.testing.expectEqual(0, (try p.update("aabbc", 2)).len);
    try std.testing.expectEqualSlices(i32, &.{1}, try p.update("aaxbc", 2));
    // Growing within the last piece, then shrinking past two pieces.
    try std.testing.expectEqualSlices(i32, &.{2}, try p.update("aaxbcd", 2));
    try std.testing.expectEqualSlices(i32, &.{ 1, 2 }, try p.update("aa", 2));
    try std.testing.expectEqual(0, (try p.update("aa", 2)).len);
    p.dirty();
    try std.testing.expectEqualSlices(i32, &.{0}, try p.update("aa", 2));
    try std.testing.expectEqualSlices(i32, &.{0}, try p.update("", 2));
    try std.testing.expectEqual(0, (try p.update("", 2)).len);
}
