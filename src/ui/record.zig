//! What the interface drew, element by element, for the interface comparison
//! with 0.3.1 (tools/uidiff/README.md). `sink` is null except in that test,
//! so each hook costs one load and branch. Canvas calls nest (a plate draws
//! shades and rules, a box draws rects), so only the outermost call of a
//! nest is recorded. Positions are canvas pixels with the inset applied.
const std = @import("std");

pub const Kind = enum { plate, box, shade, rule, rect, text, picture, area };

pub const Element = struct {
    kind: Kind,
    x: f32,
    y: f32,
    w: f32 = 0,
    h: f32 = 0,
    /// Corner radius of boxes and rules.
    radius: f32 = 0,
    rgb: u32 = 0,
    alpha: f32 = 1,
    /// Text, picture id or the area's action.
    text: []const u8 = "",
    /// Capital height for text (`font.zig`).
    size: f32 = 0,
    face: u8 = 0,
};

pub const Sink = struct {
    context: *anyopaque,
    add: *const fn (*anyopaque, Element) void,
    depth: u32 = 0,
};

pub var sink: ?*Sink = null;

/// Called with each text that did not fit its room and was drawn cut, with
/// that room and its size. Null except in the text-fit check
/// (`src/integration/ui_fit_test.zig`).
pub var cut: ?*const fn ([]const u8, f32, f32) void = null;

/// Record `e` unless an enclosing call is already recorded, then nest.
pub inline fn begin(e: Element) void {
    if (sink) |s| {
        if (s.depth == 0) s.add(s.context, e);
        s.depth += 1;
    }
}

pub inline fn end() void {
    if (sink) |s| s.depth -= 1;
}

/// A leaf that draws nothing nested (an area, a glyph run).
pub inline fn leaf(e: Element) void {
    if (sink) |s| if (s.depth == 0) s.add(s.context, e);
}
