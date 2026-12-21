//! 0.3.1's UiKit (scripts/ui/ui_kit.gd) for the Zig windows: colors, text
//! sizes, small-caps section and table headings, striped table rows and
//! dim notes. Every management window draws its tables through these so
//! one change restyles all of them.
const std = @import("std");
const hud = @import("../hud/hud.zig");
const clay = @import("../clay.zig");
const Canvas = hud.Canvas;
const Rect = clay.Rect;
const Text = []const u8;

pub const head: u32 = 0x1e4a48;
pub const text: u32 = 0x2b231d;
pub const dim: u32 = 0x554b3f;
pub const good: u32 = 0x205644;
pub const bad: u32 = 0x913523;
pub const warn: u32 = 0x6b5139;
pub const accent: u32 = head;
pub const line_a: u32 = 0x1f6e69;
pub const line_b: u32 = 0xa8681c;
pub const track: u32 = 0xd3c4a2;
pub const ochre: u32 = 0xc68a2e;
pub const madder: u32 = 0xa8432f;
pub const jade: u32 = 0x3f7f6d;
pub const sand: u32 = 0xd8c49a;
pub const paper: u32 = 0xf3e7cb;

/// Font sizes as Canvas cap heights: body 15, SMALL 13, TINY 12.
pub const body = Canvas.button_size;
pub const small = Canvas.em(13);
pub const tiny = Canvas.em(12);

/// Godot line boxes for Source Sans 3: the height of one label and where
/// its baseline sits, by font size in em pixels.
pub fn lineHeight(em: f32) f32 {
    return @round(em * 22.0 / 15.0);
}

pub fn baseline(em: f32) f32 {
    return @round(em * 16.0 / 15.0);
}

/// The cap top for text whose label box starts at `top`.
pub fn capTop(top: f32, em: f32) f32 {
    return top + baseline(em) - Canvas.em(em);
}

/// The cap top for text centered in a box `h` tall.
pub fn middle(top: f32, h: f32, em: f32) f32 {
    return top + (h - Canvas.em(em)) / 2;
}

pub fn upper(buf: []u8, s: Text) Text {
    const n = @min(buf.len, s.len);
    for (s[0..n], buf[0..n]) |ch, *o| o.* = std.ascii.toUpper(ch);
    return buf[0..n];
}

/// UiKit.section: an all-caps TINY heading in the header color. Every
/// heading but the first gets 26 px with its text at the bottom. Returns
/// the height used.
pub fn section(c: Canvas, x: f32, y: f32, w: f32, s: Text, first: bool, color: u32) !f32 {
    var buf: [96]u8 = undefined;
    const h: f32 = if (first) lineHeight(12) else 26;
    try c.line(x, y + h - lineHeight(12) + capTop(0, 12), w, upper(&buf, s), tiny, color);
    return h;
}

/// UiKit.note: a line of SMALL dim text, wrapped. Returns the height.
pub fn note(c: Canvas, x: f32, y: f32, w: f32, s: Text, color: u32) !f32 {
    var rest = s;
    var top = y;
    while (rest.len != 0) {
        const one = c.wrap(&rest, w, small);
        try c.text(x, capTop(top, 13), one, small, color);
        top += lineHeight(13);
    }
    return top - y;
}

pub const Align = enum { left, center, right };

/// A table column: its caption, a fixed width (0 expands, at least 60)
/// and the alignment of its cells.
pub const Col = struct {
    title: Text,
    width: f32 = 0,
    alignment: Align = .left,
};

/// Lays out cells as UiKit.table does: `pad` px from the left (9 for the
/// header, 12 for a row after its 3 px margin, mark and gap), 6 px between
/// cells and 6 px at the right. Expanding columns share what is left.
pub fn cells(x: f32, w: f32, cols: []const Col, pad: f32, out: []Rect) void {
    var fixed: f32 = 0;
    var expand: f32 = 0;
    for (cols) |col| {
        if (col.width > 0) fixed += col.width else expand += 1;
    }
    const gaps = 6 * @as(f32, @floatFromInt(cols.len -| 1));
    const room = w - pad - 6 - gaps - fixed;
    const share = if (expand > 0) @max(60, @floor(room / expand)) else 0;
    var left = x + pad;
    for (cols, out[0..cols.len]) |col, *r| {
        const cw = if (col.width > 0) col.width else share;
        r.* = .{ .x = left, .y = 0, .w = cw, .h = 0 };
        left += cw + 6;
    }
}

/// A cell's text at its column's alignment, clipped with an ellipsis.
pub fn cell(c: Canvas, r: Rect, top: f32, h: f32, s: Text, em: f32, color: u32, alignment: Align) !void {
    const y = middle(top, h, em * 48.0 / 31.0);
    switch (alignment) {
        .left => try c.line(r.x, y, r.w, s, em, color),
        .center => try c.centered(r.x - 2, y, r.w + 4, s, em, color),
        .right => try c.right(r.x, y, r.w, s, em, color),
    }
}

/// UiKit.table's header row: TINY all-caps captions in the header color.
/// Returns its height.
pub fn header(c: Canvas, x: f32, y: f32, w: f32, cols: []const Col) !f32 {
    var rects: [16]Rect = undefined;
    cells(x, w, cols, 9, &rects);
    const h = lineHeight(12);
    for (cols, rects[0..cols.len]) |col, r| {
        var buf: [64]u8 = undefined;
        try cell(c, r, y, h, upper(&buf, col.title), tiny, head, col.alignment);
    }
    return h;
}

/// UiKit.row's panel: ROW_ODD on every other row (the first is shaded),
/// ROW_HOVER under the pointer when the row acts, and a 3 px mark at the
/// left edge for an animal in trouble or an urgent message.
pub fn row(c: Canvas, x: f32, y: f32, w: f32, h: f32, index: usize, hot: bool, mark: ?u32) !void {
    if (hot) {
        try c.shade(x, y, w, h, 4, ochre, 0.18);
    } else if (index % 2 == 0) try c.shade(x, y, w, h, 4, text, 0.05);
    if (mark) |rgb| try c.rect(x + 3, y + 2, 3, h - 4, rgb);
}

/// Whether the pointer is over a box given in the canvas's coordinates.
pub fn pointing(c: Canvas, x: f32, y: f32, w: f32, h: f32) bool {
    const r = Rect{ .x = x + c.inset, .y = y, .w = w, .h = h };
    return r.contains(c.ui.mouse[0], c.ui.mouse[1]);
}

/// A label at the left with its control or value at the far right, as in
/// the settings tabs and the books (Matt, 2026-12-20: the eye lost which
/// control belonged to which label). Every other row is shaded like a
/// table row and the row under the pointer lights up from edge to edge.
/// With an action the whole row acts, so clicking the label works like
/// clicking its control (register the control afterward so it wins).
/// Without one the hover is fainter. Draw it before the row's contents.
/// Returns whether the pointer is over the row.
pub fn pair(c: Canvas, x: f32, y: f32, w: f32, h: f32, index: usize, action: ?hud.Action, quiet: bool) !bool {
    const over = if (action) |a| c.area(x, y, w, h, a) else pointing(c, x, y, w, h);
    const hot = over and !quiet;
    if (hot) {
        try c.shade(x, y, w, h, 4, ochre, if (action != null) 0.18 else 0.11);
    } else if (index % 2 == 0) try c.shade(x, y, w, h, 4, text, 0.07);
    return hot;
}

/// The cells of a row, as `cells` places them after the row's mark.
pub fn rowCells(x: f32, w: f32, cols: []const Col, out: []Rect) void {
    cells(x, w, cols, 12, out);
}

/// UiKit.mini_bar: a slim share bar on the LIMESTONE track.
pub fn miniBar(c: Canvas, x: f32, y: f32, w: f32, h: f32, value: f32, color: u32) !void {
    try c.box(x, y, w, h, 3, track);
    const n = std.math.clamp(value, 0, 1) * w;
    if (n > 0.5) try c.box(x, y, n, h, @min(3, n / 2), color);
}

/// UiKit.need_color: madder below a quarter, umber to ochre to a half
/// and more, teal to jade when full.
pub fn needColor(v: f32) u32 {
    if (v < 0.25) return madder;
    if (v < 0.6) return mix(warn, ochre, (v - 0.25) / 0.35);
    return mix(head, jade, (@min(v, 1) - 0.6) / 0.4);
}

pub fn mix(a: u32, b: u32, t: f32) u32 {
    var out: u32 = 0;
    inline for (.{ 16, 8, 0 }) |shift| {
        const x: f32 = @floatFromInt((a >> shift) & 0xff);
        const y: f32 = @floatFromInt((b >> shift) & 0xff);
        out |= @as(u32, @intFromFloat(@round(x + (y - x) * t))) << shift;
    }
    return out;
}

test "table cells share the width like UiKit" {
    var rects: [3]Rect = undefined;
    cells(74, 548, &.{ .{ .title = "Role" }, .{ .title = "Wage", .width = 64 }, .{ .title = "A day", .width = 64 } }, 9, &rects);
    try std.testing.expectEqual(83, rects[0].x);
    try std.testing.expectApproxEqAbs(74 + 548 - 6 - 64, rects[2].x, 1);
    try std.testing.expectEqual(0xa8432f, needColor(0.1));
    try std.testing.expectEqual(0x3f7f6d, needColor(1));
}
