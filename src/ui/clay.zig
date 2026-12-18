//! Runtime Clay layout. Work in logical pixels so drawing and input use the
//! same bounds at any UI scale. All groups are resolved on the UI thread.
const std = @import("std");
pub const Align = enum(c_int) { start, end, center };
pub const Rect = extern struct {
    x: f32 = 0,
    y: f32 = 0,
    w: f32,
    h: f32,

    pub fn contains(self: Rect, x: f32, y: f32) bool {
        return x >= self.x and y >= self.y and x < self.x + self.w and y < self.y + self.h;
    }
    pub fn inset(self: Rect, dx: f32, dy: f32) Rect {
        return .{ .x = self.x + dx, .y = self.y + dy, .w = @max(0, self.w - 2 * dx), .h = @max(0, self.h - 2 * dy) };
    }
};

const max_children = 256;
comptime {
    std.debug.assert(@sizeOf(Rect) == 16 and @alignOf(Rect) == 4);
    for (.{ "x", "y", "w", "h" }, 0..) |field, i| {
        std.debug.assert(@FieldType(Rect, field) == f32 and @offsetOf(Rect, field) == i * 4);
    }
    std.debug.assert(@sizeOf(Align) == @sizeOf(c_int));
    std.debug.assert(@backingInt(Align.start) == 0 and @backingInt(Align.end) == 1 and @backingInt(Align.center) == 2);
}

extern fn dp_clay_flow(parent: *const Rect, vertical: c_int, ax: Align, ay: Align, gap: u16, count: c_int, sizes: [*]const f32, cross: f32, out: [*]Rect) c_int;

/// Positive lengths are fixed. Zero shares the free space. A negative
/// length gives a growing element a minimum size.
pub fn flow(parent: Rect, vertical: bool, ax: Align, ay: Align, gap: u16, sizes: []const f32, cross: f32, boxes: []Rect) void {
    std.debug.assert(sizes.len == boxes.len);
    if (sizes.len == 0) return;
    if (dp_clay_flow(&parent, @intFromBool(vertical), ax, ay, gap, @intCast(sizes.len), sizes.ptr, cross, boxes.ptr) == 0)
        @panic("Clay layout capacity exceeded");
}

pub fn row(parent: Rect, gap: u16, widths: []const f32, boxes: []Rect) void {
    flow(parent, false, .start, .center, gap, widths, -1, boxes);
}
pub fn column(parent: Rect, gap: u16, heights: []const f32, boxes: []Rect) void {
    flow(parent, true, .center, .start, gap, heights, -1, boxes);
}
pub fn anchor(parent: Rect, w: f32, h: f32, horizontal: Align, vertical: Align) Rect {
    var result: [1]Rect = undefined;
    // A zero-sized point uses the corresponding end of a unit box.
    flow(parent, false, horizontal, vertical, 0, &.{if (w == 0) 1 else w}, h, &result);
    var r = result[0];
    if (w == 0) {
        r.x += switch (horizontal) {
            .start => @as(f32, 0),
            .center => 0.5,
            .end => 1,
        };
        r.w = 0;
    }
    return r;
}

test "Clay sizes a growing center and anchors the aim point" {
    const t = std.testing;
    var slots: [3]Rect = undefined;
    const frame: Rect = .{ .x = 7, .y = 12, .w = 513, .h = 205 };
    row(frame, 5, &.{ 80, 0, 91 }, &slots);
    try t.expectEqual(332, slots[1].w);
    try t.expectEqual(429, slots[2].x);
    const center = anchor(frame, 0, 0, .center, .center);
    try t.expectEqual(263.5, center.x);
    try t.expectEqual(114.5, center.y);
    column(frame, 5, &.{ 42, 0, 33 }, &slots);
    try t.expectEqual(120, slots[1].h);
    try t.expectEqual(184, slots[2].y);
}

/// Pack measured tiles into the available width. Only resolve visible rows.
/// Leaves the final row centered, including when its last tile is wider.
pub fn wrap(parent: Rect, gap: u16, height: f32, widths: []const f32, first: usize, visible: usize, boxes: []Rect) usize {
    std.debug.assert(widths.len == boxes.len);
    @memset(boxes, .{ .w = 0, .h = 0 });
    var start: usize = 0;
    var rows: usize = 0;
    const spacing: f32 = @floatFromInt(gap);
    while (start < widths.len) : (rows += 1) {
        var end = start + 1;
        var used = widths[start];
        while (end < widths.len and end - start < max_children and used + spacing + widths[end] <= parent.w) : (end += 1) {
            used += spacing + widths[end];
        }
        if (rows >= first and rows - first < visible) {
            const y = parent.y + @as(f32, @floatFromInt(rows - first)) * (height + spacing);
            const strip = Rect{ .x = parent.x, .y = y, .w = parent.w, .h = height };
            flow(strip, false, .center, .center, gap, widths[start..end], -1, boxes[start..end]);
        }
        start = end;
    }
    return rows;
}

test "wrapped tile groups center partial rows and hide offscreen actions" {
    var boxes: [4]Rect = undefined;
    const n = wrap(.{ .x = 10, .y = 20, .w = 204, .h = 128 }, 4, 62, &.{ 100, 100, 115, 123 }, 1, 2, &boxes);
    try std.testing.expectEqual(3, n);
    try std.testing.expectEqual(0, boxes[1].w);
    try std.testing.expectEqual(54.5, boxes[2].x);
    try std.testing.expectEqual(86, boxes[3].y);
}

test "Clay supports 256 children and wraps the next child" {
    const parent: Rect = .{ .w = 512, .h = 8 };
    const sizes: [max_children + 1]f32 = @splat(1);
    var boxes: [sizes.len]Rect = undefined;
    try std.testing.expectEqual(0, dp_clay_flow(&parent, 0, .start, .center, 0, sizes.len, &sizes, -1, &boxes));
    try std.testing.expectEqual(2, wrap(parent, 0, 4, &sizes, 0, 2, &boxes));
    try std.testing.expectEqual(383, boxes[255].x);
    try std.testing.expectEqual(4, boxes[256].y);
}
