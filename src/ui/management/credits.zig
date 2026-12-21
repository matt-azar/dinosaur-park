//! Display the shipped notices verbatim. The reader keeps the original
//! section for copying and wraps slices of that same text once on load.
const std = @import("std");
const clay = @import("../clay.zig");
const font = @import("../font.zig");
const Allocator = std.mem.Allocator;
const Text = []const u8;
const teal = 0x1e4a48;
const ink = 0x2b231d;
const frame = @import("menu_frame.zig");
const cap = 10;
const text_width = 596;
const visible = 19;
const section_count = 12;

pub const Action = union(enum) { back, section: usize, previous, next, copy };

const Section = struct {
    title: Text,
    original: Text,
    begin: usize,
    end: usize,
};

pub const Credits = struct {
    source: Text = "",
    sections: std.ArrayList(Section) = .empty,
    lines: std.ArrayList(Text) = .empty,
    selected: usize = 0,
    first: usize = 0,
    synced: ?usize = null,
    picking: bool = false,

    pub fn deinit(self: *Credits, alloc: Allocator) void {
        self.lines.deinit(alloc);
        self.sections.deinit(alloc);
        alloc.free(self.source);
        self.* = .{};
    }

    pub fn load(self: *Credits, alloc: Allocator, io: std.Io, path: Text) !void {
        var result = Credits{};
        errdefer result.deinit(alloc);
        result.source = try std.Io.Dir.cwd().readFileAlloc(io, path, alloc, .limited(1024 * 1024));
        try result.index(alloc);
        self.deinit(alloc);
        self.* = result;
    }

    fn index(self: *Credits, alloc: Allocator) !void {
        if (!std.unicode.utf8ValidateSlice(self.source)) return error.InvalidCredits;
        var rest = self.source;
        while (rest.len != 0) {
            const end = if (std.mem.indexOf(u8, rest, "\n## ")) |at| at + 1 else rest.len;
            const section = rest[0..end];
            rest = rest[end..];
            if (!std.mem.startsWith(u8, section, "## ")) return error.InvalidCredits;
            const newline = std.mem.indexOfScalar(u8, section, '\n') orelse return error.InvalidCredits;
            const title = std.mem.trimEnd(u8, section[3..newline], "\r");
            const body = std.mem.trim(u8, section[newline..], "\r\n");
            const begin = self.lines.items.len;
            var it = std.mem.splitScalar(u8, body, '\n');
            while (it.next()) |line| try self.wrap(alloc, std.mem.trimEnd(u8, line, "\r"));
            try self.sections.append(alloc, .{ .title = title, .original = section, .begin = begin, .end = self.lines.items.len });
        }
        if (self.sections.items.len == 0) return error.InvalidCredits;
    }

    fn wrap(self: *Credits, alloc: Allocator, line: Text) !void {
        var rest = line;
        // Fit one line by word. Long URLs also break at UTF-8 boundaries.
        while (rest.len != 0) {
            // Bound the work on long license paragraphs and URLs. Even the
            // narrowest glyph at this size fills a line within 256 codepoints.
            var hi: usize = @min(1024, rest.len);
            var fit: usize = 0;
            while (fit < hi) {
                var mid = fit + (hi - fit + 1) / 2;
                while (mid < rest.len and rest[mid] & 0xc0 == 0x80) mid += 1;
                if (font.measure(rest[0..mid], cap, .body) <= text_width) {
                    fit = mid;
                } else {
                    mid -= 1;
                    while (rest[mid] & 0xc0 == 0x80) mid -= 1;
                    hi = mid;
                }
            }
            if (fit == rest.len) break;
            const split = if (std.mem.lastIndexOfScalar(u8, rest[0..fit], ' ')) |i| i + 1 else fit;
            try self.lines.append(alloc, rest[0..split]);
            rest = rest[split..];
        }
        try self.lines.append(alloc, rest);
    }

    pub fn currentText(self: *const Credits) Text {
        if (self.sections.items.len == 0) return "";
        return self.sections.items[self.selected].original;
    }

    pub fn act(self: *Credits, action: Action) void {
        switch (action) {
            .section => |i| if (i < self.sections.items.len) {
                self.selected = i;
                self.first = 0;
            },
            .previous => self.scroll(-visible),
            .next => self.scroll(visible),
            .back, .copy => {},
        }
    }

    pub fn scroll(self: *Credits, by: i32) void {
        if (self.sections.items.len == 0) return;
        const s = self.sections.items[self.selected];
        const last = (s.end - s.begin) -| visible;
        self.first = @intCast(std.math.clamp(@as(i64, @intCast(self.first)) + by, 0, @as(i64, @intCast(last))));
    }

    pub fn draw(self: *Credits, c: anytype) !void {
        const body = try frame.begin(c, .credits, false, .{ .credit = .back });
        const x = body.x;
        const y = body.y;
        const em15 = @import("../hud/hud.zig").Canvas.button_size;
        if (self.sections.items.len == 0) {
            try c.text(x, y + 16 - em15, "Could not load the credits.", em15, ink);
            return;
        }
        const chapters = self.sections.items;
        const s = chapters[self.selected];
        const open = c.ui.menu_nav.popup == .licenses;
        var parts: [2]clay.Rect = undefined;
        clay.column(body.rect(), 10, &.{ 30, 0 }, &parts);
        var header: [3]clay.Rect = undefined;
        clay.row(parts[0], 8, &.{ 94, 0, 112 }, &header);
        const picker = header[1];
        const h_em: f32 = 22.0 * 34.0 / 48.0;
        try c.title(x, y + 23 - h_em, "Licenses", h_em, teal);
        try frame.selectBox(c, picker.x, picker.y, picker.w, s.title, .{ .menu_action = .{ .open = .licenses } }, open);
        try c.button(header[2].x, y, header[2].w, 30, "Copy section", .{ .credit = .copy }, false);

        const count = s.end - s.begin;
        if (!open) {
            if (self.picking or self.synced != self.first) c.ui.scroll = self.first;
            self.first = try c.scrollbar(x + body.w - 12, parts[1].y, parts[1].h, visible, count);
            self.synced = self.first;
        }
        const end = @min(self.first + visible, count);
        for (self.lines.items[s.begin + self.first .. s.begin + end], 0..) |line, i| {
            try c.text(x, y + 72 - em15 + 22 * @as(f32, @floatFromInt(i)), line, em15, ink);
        }
        if (open) {
            if (!self.picking) c.ui.scroll = self.selected;
            _ = c.area(0, 0, c.width, c.height, .{ .menu_action = .cancel });
            const h = 30 * @as(f32, @floatFromInt(@min(chapters.len, section_count)));
            try c.outlinedBox(picker.x, y + 30, picker.w, h + 2, 4, teal, frame.paper);
            _ = c.area(picker.x + 1, y + 31, picker.w - 2, h, .block);
            const first = try c.scrollbar(picker.x + picker.w - 13, y + 31, h, section_count, chapters.len);
            for (chapters[first..@min(chapters.len, first + section_count)], first..) |section, i| {
                const top = y + 31 + 30 * @as(f32, @floatFromInt(i - first));
                const hot = c.area(picker.x + 1, top, picker.w - 14, 30, .{ .credit = .{ .section = i } });
                if (hot or i == self.selected) try c.rect(picker.x + 1, top, picker.w - 14, 30, if (hot) teal else frame.sand);
                try c.line(picker.x + 9, top + (30 - em15) * 0.5, picker.w - 30, section.title, em15, if (hot) frame.paper else ink);
            }
        }
        self.picking = open;
    }
};

test "all credit sections remain intact, every wrapped URL fits and the last line is reachable" {
    const t = std.testing;
    var credits = Credits{};
    defer credits.deinit(t.allocator);
    const sample = "## Park\nA museum.\n## Notices\n" ++
        "https://example.org/licenses/Überlange-Bestimmungen-mit-Urheberrechten-und-Ergänzungen.txt\n" ++
        "1\n2\n3\n4\n5\n6\n7\n8\n9\n10\n11\n12\n13\n14\n15\n16";
    credits.source = try t.allocator.dupe(u8, sample);
    try credits.index(t.allocator);
    try t.expectEqual(2, credits.sections.items.len);
    var length: usize = 0;
    for (credits.sections.items, 0..) |section, i| {
        credits.act(.{ .section = i });
        try t.expectEqual(0, credits.first);
        try t.expectEqualStrings(credits.source[length..][0..section.original.len], credits.currentText());
        length += section.original.len;
        credits.scroll(std.math.maxInt(i32));
        try t.expectEqual((section.end - section.begin) -| visible, credits.first);
        for (credits.lines.items[section.begin..section.end]) |line| {
            try t.expect(std.unicode.utf8ValidateSlice(line));
            try t.expect(font.measure(line, cap, .body) <= text_width);
        }
    }
    try t.expectEqual(credits.source.len, length);
}
