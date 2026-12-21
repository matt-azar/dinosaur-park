//! Spatial ranges in the packed static mesh. A snapshot belongs to a
//! particular successful upload, independent of subsequent park edits.
const std = @import("std");
const Vertex = @import("types.zig").Vertex;
const View = @import("bounds.zig").View;
const Vec = [3]f32;

/// A run of the static scene that stays in a cache between builds (a
/// ground tile's land or water, a meadow patch) and is handed to a
/// renderer that sorts its own chunks (Godot, `uploadSegments`) instead of
/// being copied into one buffer. Same `id`, same vertices.
pub const Segment = struct {
    vertices: []const Vertex,
    /// 0 ground, 1 cover, 2 water.
    layer: u8,
    id: u64,
};

pub const Box = struct {
    lo: Vec,
    hi: Vec,

    pub fn scan(vertices: []const Vertex) Box {
        var box = Box{ .lo = @splat(std.math.inf(f32)), .hi = @splat(-std.math.inf(f32)) };
        for (vertices) |v| {
            inline for (0..3) |i| {
                box.lo[i] = @min(box.lo[i], v.pos[i]);
                box.hi[i] = @max(box.hi[i], v.pos[i]);
            }
        }
        return box;
    }

    fn visible(box: Box, view: *const View) bool {
        // The plane's most positive corner must also be outside to
        // reject the box. Keep a little slack at clipped triangle edges.
        for (view.planes) |p| {
            var far = p[3];
            inline for (0..3) |i| far += p[i] * (if (p[i] < 0) box.lo[i] else box.hi[i]);
            if (far < -0.1) return false;
        }
        if (view.fog_end > 0) {
            var d2: f32 = 0;
            inline for (0..3) |i| {
                const d = view.eye[i] - std.math.clamp(view.eye[i], box.lo[i], box.hi[i]);
                d2 += d * d;
            }
            const limit = view.fog_end + 0.1;
            if (d2 > limit * limit) return false;
        }
        return true;
    }
};

pub const Range = struct {
    first: u32,
    count: u32,
    box: Box,
    key: u64,
};

pub const Span = struct { first: u32, count: u32 };

/// Include unpartitioned vertices at both ends (stand-ins, rails, sea
/// and sky). Dry water chunks and holes don't interrupt adjacent draws.
pub const Runs = struct {
    ranges: []const Range,
    cursor: u32,
    end: u32,

    pub fn next(self: *Runs, view: *const View) ?Span {
        var first = self.cursor;
        while (self.ranges.len != 0) {
            const r = self.ranges[0];
            self.ranges = self.ranges[1..];
            if (r.count == 0 or r.box.visible(view)) continue;
            self.cursor = r.first + r.count;
            if (r.first > first) return .{ .first = first, .count = r.first - first };
            first = self.cursor;
        }
        self.cursor = self.end;
        return if (first < self.end) .{ .first = first, .count = self.end - first } else null;
    }
};

/// Only skip a GPU copy if the same geometry is already at exactly
/// this offset. Shoreline edits can shift all subsequent water ranges.
pub fn changes(out: []Span, old: []const Range, new: []const Range, total: u32) []const Span {
    std.debug.assert(old.len == new.len and out.len > new.len);
    var cursor: u32 = 0;
    var count: usize = 0;
    for (old, new) |a, b| {
        if (b.count == 0 or a.key != b.key or a.first != b.first or a.count != b.count) continue;
        if (b.first > cursor) {
            out[count] = .{ .first = cursor, .count = b.first - cursor };
            count += 1;
        }
        cursor = b.first + b.count;
    }
    if (cursor < total) {
        out[count] = .{ .first = cursor, .count = total - cursor };
        count += 1;
    }
    return out[0..count];
}

test "terrain chunks keep crossing edges, merge visible runs and leave both tails" {
    const t = std.testing;
    var v = View{ .planes = @splat(@splat(0)), .eye = @splat(0), .focal = 1, .quality = 0, .forward = .{ 0, 0, 1 }, .fog_end = 20 };
    v.planes[0] = .{ 1, 0, 0, 0 };
    v.planes[1] = .{ -1, 0, 0, 10 };
    const edge = Box{ .lo = .{ -30, 0, 0 }, .hi = .{ 0, 3, 5 } };
    const fog = Box{ .lo = .{ 1, 0, 21 }, .hi = .{ 2, 0, 28 } };
    const right = Box{ .lo = .{ 11, 0, 1 }, .hi = .{ 15, 1, 2 } };
    const list = [_]Range{
        .{ .first = 3, .count = 6, .box = edge, .key = 1 },
        .{ .first = 9, .count = 0, .box = fog, .key = 2 },
        .{ .first = 9, .count = 3, .box = edge, .key = 3 },
        .{ .first = 12, .count = 6, .box = right, .key = 4 },
        .{ .first = 18, .count = 6, .box = fog, .key = 5 },
    };
    var runs = Runs{ .ranges = &list, .cursor = 0, .end = 27 };
    try t.expectEqual(Span{ .first = 0, .count = 12 }, runs.next(&v).?);
    try t.expectEqual(Span{ .first = 24, .count = 3 }, runs.next(&v).?);
    try t.expect(runs.next(&v) == null);
    v.fog_end = 0;
    try t.expect(fog.visible(&v));
    var moved = list;
    moved[0].key = 6;
    moved[3].count = 3;
    moved[4].first = 15;
    var scratch: [list.len + 1]Span = undefined;
    try t.expectEqualSlices(Span, &.{ .{ .first = 0, .count = 9 }, .{ .first = 12, .count = 12 } }, changes(&scratch, &list, &moved, 24));
}
