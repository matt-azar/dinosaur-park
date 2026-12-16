//! Display the shipped notices verbatim. The reader keeps the original
//! section for copying and wraps slices of that same text once on load.
const std = @import("std");
const font = @import("font.zig");
const Allocator = std.mem.Allocator;
const Text = []const u8;
const teal = 0x1e4a48;
const ink = 0x2b231d;
const sand = 0xd8c49a;
const cap = 12;
const text_width = 562;
const visible = 16;
const section_count = 10;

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
                if (font.measure(rest[0..mid], cap, .sans) <= text_width) {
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
        const x = @round((c.width - 856) / 2);
        const y = @round((c.height - 536) / 2);
        try c.plate(x, y, 856, 536);
        try c.title(x + 26, y + 24, "Credits and licenses", 23, teal);
        try c.button(x + 714, y + 18, 118, 36, "Back", .{ .credit = .back }, true);
        try c.rect(x + 22, y + 69, 812, 1, sand);
        if (self.sections.items.len == 0) {
            try c.centered(x, y + 246, 856, "Could not open the credits file.", 14, ink);
            return;
        }
        const chapters = self.sections.items;
        const base = self.selected / section_count * section_count;
        const limit = @min(chapters.len, base + section_count);
        for (chapters[base..limit], base..) |s, i| {
            const top = y + 86 + 38 * @as(f32, @floatFromInt(i - base));
            try c.button(x + 22, top, 190, 32, s.title, .{ .credit = .{ .section = i } }, self.selected == i);
        }
        if (base != 0) try c.button(x + 22, y + 481, 91, 34, "Earlier", .{ .credit = .{ .section = base - section_count } }, false);
        if (limit < chapters.len) try c.button(x + 121, y + 481, 91, 34, "More", .{ .credit = .{ .section = limit } }, false);
        try c.rect(x + 230, y + 86, 1, 428, sand);

        const s = chapters[self.selected];
        const left = x + 250;
        try c.title(left, y + 94, s.title, @min(17, 17 * 398 / @max(1, font.measure(s.title, 17, .serif))), teal);
        try c.button(x + 674, y + 86, 158, 32, "Copy section", .{ .credit = .copy }, false);
        const count = s.end - s.begin;
        const end = @min(self.first + visible, count);
        for (self.lines.items[s.begin + self.first .. s.begin + end], 0..) |line, i| {
            try c.text(left, y + 136 + 21 * @as(f32, @floatFromInt(i)), line, cap, ink);
        }
        if (count <= visible) return;
        const h = 334 * @as(f32, visible) / @as(f32, @floatFromInt(count));
        const offset = (334 - h) * @as(f32, @floatFromInt(self.first)) / @as(f32, @floatFromInt(count - visible));
        try c.rect(x + 827, y + 131, 4, 334, sand);
        try c.rect(x + 827, y + 131 + offset, 4, h, teal);
        if (self.first > 0) try c.button(left, y + 481, 118, 34, "Page up", .{ .credit = .previous }, false);
        var buf: [64]u8 = undefined;
        const range = try std.fmt.bufPrint(&buf, "Lines {d} - {d} of {d}", .{ self.first + 1, end, count });
        try c.centered(left + 118, y + 492, 346, range, 11, teal);
        if (end < count) try c.button(x + 714, y + 481, 118, 34, "Page down", .{ .credit = .next }, false);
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
            try t.expect(font.measure(line, cap, .sans) <= text_width);
        }
    }
    try t.expectEqual(credits.source.len, length);
}
