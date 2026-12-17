//! Seed selection for a new park. Survey the same corner heights as
//! island.create without loading a world or scattering the trees.
const std = @import("std");
const terrain = @import("../generation/terrain.zig");
const edition = @import("../web/edition.zig");
const Catalog = @import("../catalog.zig").Catalog;
const tint = @import("mesh.zig").tint;
const Allocator = std.mem.Allocator;
const print = std.fmt.bufPrint;
const teal = 0x1e4a48;
const ink = 0x2b231d;
const paper = 0xf3e7cb;
const sand = 0xd8c49a;
const madder = 0xa8432f;

pub const Action = union(enum) { back, start, edit, previous, next, random, size: u32, mode: @import("../island.zig").Mode };

const Profile = struct {
    sizes: [4]u16,
    cell: f64,
    water: f64,

    fn load(a: Allocator) !Profile {
        var game = try Catalog.defaults(a);
        defer game.deinit();
        const settings = game.data().settings;
        if (settings.map_sizes.len != 4) return error.InvalidMapSettings;
        return .{ .sizes = settings.map_sizes[0..4].*, .cell = settings.cell, .water = settings.water_level };
    }
};

const side = 384;
const samples = 128;
const step = side / samples;
const Survey = struct {
    seed: u64,
    size: u32,
    level: f64,
    done: std.atomic.Value(bool) = .init(false),
    failure: ?anyerror = null,
    land: usize = 0,
    peak: f32 = 0,
    pixels: [samples][samples]u32 = undefined,

    fn run(self: *Survey) void {
        defer self.done.store(true, .release);
        // The HUD allocator belongs to the main thread. The worker only
        // owns the generation scratch and this fixed-size result.
        self.generate(std.heap.page_allocator) catch |err| {
            self.failure = err;
        };
    }

    fn generate(self: *Survey, a: Allocator) !void {
        const n: usize = self.size;
        const w = n + 1;
        const heights = try a.alloc(f32, w * w);
        defer a.free(heights);
        try terrain.generate(a, self.seed, n, self.level, heights);
        for (heights) |h| self.peak = @max(self.peak, h - @as(f32, @floatCast(self.level)));
        // Count every cell for the summary, using the game's four-corner
        // water boundary. For display sample the center of each pixel.
        for (0..n) |z| {
            for (0..n) |x| {
                const i = z * w + x;
                const h = (@as(f64, heights[i]) + heights[i + 1] + heights[i + w] + heights[i + w + 1]) * 0.25;
                self.land += @intFromBool(h >= self.level);
            }
        }
        for (&self.pixels, 0..) |*row, r| {
            // North is +Z and east is -X, as on the park minimap.
            const z = n - 1 - (r * 2 + 1) * n / (2 * samples);
            for (row, 0..) |*pixel, col| {
                const x = n - 1 - (col * 2 + 1) * n / (2 * samples);
                const i = z * w + x;
                const h = (heights[i] + heights[i + 1] + heights[i + w] + heights[i + w + 1]) * 0.25 - @as(f32, @floatCast(self.level));
                const slope = @max(@abs(heights[i + 1] - heights[i]), @abs(heights[i + w] - heights[i]));
                pixel.* = shade(h, slope, heights[i + w + 1] - heights[i]);
            }
        }
    }

    // Relief in broad bands, with light coming from the northwest.
    fn shade(h: f32, slope: f32, rise: f32) u32 {
        if (h < -3.4) return 0x235358;
        if (h < -2.1) return 0x2b686c;
        if (h < -1) return 0x408384;
        if (h < 0) return 0x6aa994;
        const base: u32 = if (h < 0.65) 0xe1c995 else if (h > 35) 0xc6b9a7 else if (h > 23 or slope > 1.6) 0xa39a88 else if (h > 15) 0xb8a469 else if (h > 8) 0x9eaa5c else if (h > 4) 0x79954e else 0x62854c;
        return tint(base, 1 + 0.09 * @round(std.math.clamp(rise * 2.4, -4, 3)));
    }

    fn draw(self: *const Survey, c: anytype, x: f32, y: f32) !void {
        // One rectangle per horizontal run, including the broad open sea.
        for (&self.pixels, 0..) |*row, r| {
            var first: usize = 0;
            while (first < samples) {
                var end = first + 1;
                while (end < samples and row[end] == row[first]) end += 1;
                try c.rect(x + f(first * step), y + f(r * step), f((end - first) * step), step, row[first]);
                first = end;
            }
        }
        const landing = @import("../island.zig").landingCell(self.size);
        const dx = side - (f(landing % self.size) + 0.5) * side / f(self.size);
        const dy = side - (f(landing / self.size) + 0.5) * side / f(self.size);
        try marker(c, x + dx, y + dy);
        try c.text(x + side - 26, y + 11, "N", 11, paper);
        try c.tri(.{ x + side - 21, y + 27 }, .{ x + side - 21, y + 40 }, .{ x + side - 28, y + 44 }, paper);
        try c.tri(.{ x + side - 21, y + 27 }, .{ x + side - 21, y + 40 }, .{ x + side - 14, y + 44 }, sand);
        var buf: [80]u8 = undefined;
        const land = (self.land * 100 + self.size * self.size / 2) / (self.size * self.size);
        const summary = try print(&buf, "{d}% land   •   Peak {d:.0} m", .{ land, self.peak });
        try c.centered(x + 136, y + 18 + side, 248, summary, 12, teal);
    }
};

fn f(value: anytype) f32 {
    return @floatFromInt(value);
}

fn marker(c: anytype, x: f32, y: f32) !void {
    try c.box(x - 7, y - 7, 14, 14, 7, paper);
    try c.box(x - 5, y - 5, 10, 10, 5, madder);
}

pub const Picker = struct {
    seed: u64 = 7,
    mode: @import("../island.zig").Mode = .park,
    size: u32 = 256,
    editing: bool = false,
    selected: bool = false,
    overflow: bool = false,
    profile: ?Profile = null,
    survey: ?*Survey = null,
    worker: ?std.Thread = null,

    pub fn reset(self: *Picker, seed: u64, size: u32) void {
        self.seed = seed;
        self.mode = .park;
        self.size = edition.selected(size);
        self.editing = false;
        self.selected = false;
        self.overflow = false;
    }

    pub fn deinit(self: *Picker, alloc: Allocator) void {
        if (self.worker) |thread| thread.join();
        if (self.survey) |s| alloc.destroy(s);
        self.* = .{};
    }

    pub fn act(self: *Picker, action: Action, random: u64) void {
        self.editing = action == .edit;
        self.selected = self.editing;
        self.overflow = false;
        switch (action) {
            .random => self.seed = random,
            .previous => self.seed -|= 1,
            .next => self.seed +|= 1,
            .size => |size| if (edition.playable(size)) {
                self.size = size;
            },
            .mode => |mode| self.mode = mode,
            .edit, .back, .start => {},
        }
    }

    pub fn typeSeed(self: *Picker, text: []const u8) void {
        if (!self.editing) return;
        for (text) |ch| {
            if (!std.ascii.isDigit(ch)) continue;
            const before = if (self.selected) 0 else self.seed;
            const digit: u64 = ch - '0';
            if (before > (std.math.maxInt(u64) - digit) / 10) {
                self.overflow = true;
                return;
            }
            self.overflow = false;
            self.selected = false;
            self.seed = before * 10 + digit;
        }
    }

    pub fn backspace(self: *Picker) void {
        if (!self.editing) return;
        self.seed = if (self.selected) 0 else self.seed / 10;
        self.selected = false;
        self.overflow = false;
    }

    fn preview(self: *Picker, a: Allocator) !?*const Survey {
        if (self.worker) |thread| {
            if (!self.survey.?.done.load(.acquire)) return null;
            thread.join();
            self.worker = null;
        }
        // Rapid typing or several clicks coalesce into a single latest
        // request. Never show an older result next to a new seed.
        if (self.survey) |s| {
            if (s.seed == self.seed and s.size == self.size) {
                if (s.failure) |err| return err;
                return s;
            }
        } else self.survey = try a.create(Survey);
        const s = self.survey.?;
        s.* = .{ .size = self.size, .seed = self.seed, .level = self.profile.?.water };
        if (@import("builtin").single_threaded) {
            try s.generate(a);
            return s;
        }
        self.worker = try std.Thread.spawn(.{}, Survey.run, .{s});
        return null;
    }

    pub fn draw(self: *Picker, c: anytype) !void {
        const alloc = c.mesh.allocator;
        if (self.profile == null) self.profile = try Profile.load(alloc);
        const p = self.profile.?;
        if (std.mem.findScalar(u16, &p.sizes, std.math.cast(u16, self.size) orelse 0) == null) self.size = edition.selected(p.sizes[2]);
        const x = @round((c.width - 812) / 2);
        const y = @round((c.height - 528) / 2);
        const left = x + 446;
        var buf: [80]u8 = undefined;

        try c.plate(x, y, 812, 528);
        try c.picture(x + 23, y + 10, 58, "dino_brachiosaurus");
        try c.title(x + 91, y + 27, "New park", 24, teal);
        try c.button(x + 676, y + 20, 106, 37, "Back", .{ .island = .back }, false);
        try c.rect(x + 28, y + 72, 756, 1, sand);

        try c.rect(x + 28, y + 87, 390, 390, teal);
        try c.rect(x + 30, y + 89, 386, 386, sand);
        if (try self.preview(alloc)) |survey| {
            try survey.draw(c, x + 31, y + 90);
        } else {
            try c.rect(x + 31, y + 90, side, side, teal);
            try c.centered(x + 31, y + 277, side, "Surveying the island…", 14, paper);
        }
        try marker(c, x + 41, y + 498);
        try c.text(x + 56, y + 492, "Landing", 12, ink);

        try c.title(left, y + 93, "Island size", 17, teal);
        for (p.sizes, [_][]const u8{ "Small", "Medium", "Large", "Huge" }, 0..) |n, label, i| {
            if (!edition.playable(n)) {
                const bx = left + f(i % 2) * 173;
                const by = y + 126 + f(i / 2) * 48;
                try c.box(bx, by, 163, 39, 5, sand);
                try c.centered(bx, by + 5, 163, label, 12, ink);
                try c.centered(bx, by + 23, 163, edition.label, 10, ink);
                continue;
            }
            const meters = @as(f64, @floatFromInt(n)) * p.cell;
            const text = try print(&buf, "{s}   {d:.0} m", .{ label, meters });
            try c.button(left + f(i % 2) * 173, y + 126 + f(i / 2) * 48, 163, 39, text, .{ .island = .{ .size = n } }, self.size == n);
        }
        try c.rect(left, y + 234, 336, 1, sand);
        try c.title(left, y + 255, "Island seed", 17, teal);
        const hot = c.area(left, y + 287, 336, 43, .{ .island = .edit });
        try c.box(left, y + 287, 336, 43, 6, if (hot or self.editing) 0xc68a2e else teal);
        try c.box(left + 2, y + 289, 332, 39, 5, if (self.selected) teal else 0xfff6df);
        const number = try print(&buf, "{d}", .{self.seed});
        try c.text(left + 13, y + 301, number, 15, if (self.selected) paper else ink);
        if (self.editing and !self.selected) {
            const w = @import("font.zig").measure(number, 15, .sans);
            try c.rect(left + 16 + w, y + 298, 2, 21, teal);
        }
        for ([_][]const u8{ "Previous", "Next", "Random" }, [_]Action{ .previous, .next, .random }, 0..) |label, a, i| {
            try c.button(left + f(i) * 115, y + 341, 106, 37, label, .{ .island = a }, false);
        }
        if (self.overflow) {
            try c.text(left, y + 398, "Maximum seed is 18446744073709551615.", 11, madder);
        } else {
            for ([_][]const u8{ "Park", "Sandbox", "Reserve" }, [_]@import("../island.zig").Mode{ .park, .sandbox, .reserve }, 0..) |label, mode, i|
                try c.button(left + 114 * f(i), y + 389, 108, 31, label, .{ .island = .{ .mode = mode } }, self.mode == mode);
            const hint: []const u8 = switch (self.mode) {
                .reserve => "Choose wild groups, an empty island or 1,500 animals on arrival.",
                .park => "Earn money, research species and develop your park.",
                .sandbox => "All species and buildings available. Grants enabled.",
                else => unreachable,
            };
            try c.centered(left, y + 432, 336, hint, 12, ink);
        }
        try c.button(left, y + 463, 336, 41, if (self.mode == .reserve) "Start reserve" else "Start park", .{ .island = .start }, true);
    }
};

test "new park edits the whole seed and reuses the matching survey" {
    const t = std.testing;
    const hud = @import("hud.zig");
    var ui: hud.Ui = .{};
    var mesh = @import("mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    const c = hud.Canvas{ .ui = &ui, .mesh = &mesh, .width = 900, .height = 580 };
    var picker: Picker = .{};
    defer picker.deinit(t.allocator);
    picker.reset(7, 128);
    picker.act(.edit, 0);
    picker.typeSeed("18446744073709551615");
    try t.expectEqual(std.math.maxInt(u64), picker.seed);
    picker.typeSeed("1");
    try t.expect(picker.overflow);
    picker.backspace();
    try t.expectEqual(std.math.maxInt(u64) / 10, picker.seed);
    picker.act(.random, 77);
    picker.act(.previous, 0);
    try picker.draw(c);
    if (picker.worker) |thread| {
        thread.join();
        picker.worker = null;
    }
    ui.used = 0;
    mesh.clear();
    try picker.draw(c);
    try t.expect(picker.worker == null);
    const s = picker.survey.?;
    try t.expectEqual(76, s.seed);
    try t.expect(s.land > 0 and s.land < 128 * 128 and s.peak > 0);
}
