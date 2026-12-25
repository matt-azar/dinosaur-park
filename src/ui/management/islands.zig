//! Seed selection for a new park. Survey the same corner heights as
//! island.create without loading a world or scattering the trees.
const std = @import("std");
const clay = @import("../clay.zig");
const hud = @import("../hud/hud.zig");
const terrain = @import("../../world/generation/terrain.zig");
const edition = @import("../../web/edition.zig");
const Catalog = @import("../../integration/catalog.zig").Catalog;
const Settings = @import("../../integration/settings.zig").Settings;
const Mode = @import("../../world/island.zig").Mode;
const modes = [_]Mode{ .park, .reserve, .sandbox };
const Allocator = std.mem.Allocator;
const print = std.fmt.bufPrint;
const teal = 0x1e4a48;
const ink = 0x2b231d;
const paper = 0xf3e7cb;
pub const width = 437;
pub const height = 212;

pub const Action = union(enum) { back, start, edit, previous, next, random, dismiss, sizes, modes, preview, size: u32, mode: Mode };

const Profile = struct {
    sizes: [5]u16,
    cell: f64,
    water: f64,

    fn index(self: *const Profile, size: u32) usize {
        return std.mem.findScalar(u16, &self.sizes, @intCast(size)) orelse 2;
    }

    fn sizeName(self: *const Profile, buf: []u8, i: usize) ![]const u8 {
        const meters = @as(f64, @floatFromInt(self.sizes[i])) * self.cell;
        const suffix = if (edition.playable(self.sizes[i])) "" else " - " ++ edition.label;
        return print(buf, "{s} ({d:.0} m){s}", .{ Settings.islandName(self.sizes[i]), meters, suffix });
    }

    fn load(a: Allocator) !Profile {
        var game = try Catalog.defaults(a);
        defer game.deinit();
        const settings = game.data().settings;
        if (settings.map_sizes.len != 5) return error.InvalidMapSettings;
        return .{ .sizes = settings.map_sizes[0..5].*, .cell = settings.cell, .water = settings.water_level };
    }
};

const side = 196;
const samples = 128;
const step: f32 = @as(f32, side) / samples;
const Survey = struct {
    seed: u64,
    size: u32,
    level: f64,
    done: std.atomic.Value(bool) = .init(false),
    failure: ?anyerror = null,
    land: usize = 0,
    peak: f32 = 0,
    landing: u32 = 0,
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
        self.landing = try @import("../../world/island.zig").shore(a, heights, self.size, self.level);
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
                pixel.* = shade(h, slope, heights[i + w + 1] - heights[i], @floatCast(self.level));
            }
        }
    }

    // Use the shipping minimap's depth, beach, slope and hill lighting.
    fn shade(h: f32, slope: f32, rise: f32, level: f32) u32 {
        if (h < 0) {
            const d = @min(-h / 4, 1);
            return rgb(0.2 - 0.12 * d, 0.5 - 0.2 * d, 0.62 - 0.12 * d);
        }
        const light = std.math.clamp(1 + rise * 0.22, 0.6, 1.4);
        if (h < 0.5) return rgb(0.8 * light, 0.75 * light, 0.55 * light);
        const t = std.math.clamp((h + level) / 14, 0, 1);
        const steep = std.math.clamp(slope + @max(0, h + level - 24) * 0.07 - 1.2, 0, 1);
        const rock = steep * steep * (3 - 2 * steep);
        return rgb(
            ((0.3 + 0.32 * t) * (1 - rock) + 0.52 * rock) * light,
            ((0.5 + 0.06 * t) * (1 - rock) + 0.49 * rock) * light,
            ((0.22 + 0.24 * t) * (1 - rock) + 0.46 * rock) * light,
        );
    }

    fn rgb(r: f32, g: f32, b: f32) u32 {
        var result: u32 = 0;
        for ([_]f32{ r, g, b }) |v| result = result << 8 | @as(u32, @intFromFloat(255 * std.math.clamp(v, 0, 1)));
        return result;
    }

    fn draw(self: *const Survey, c: anytype, x: f32, y: f32) !void {
        const record = @import("../record.zig");
        record.begin(.{ .kind = .picture, .x = x + c.inset, .y = y, .w = side, .h = side, .rgb = 0xffffff, .text = "island_preview" });
        defer record.end();
        // One rectangle per horizontal run, including the broad open sea.
        for (&self.pixels, 0..) |*row, r| {
            var first: usize = 0;
            while (first < samples) {
                var end = first + 1;
                while (end < samples and row[end] == row[first]) end += 1;
                try c.rect(x + f(first) * step, y + f(r) * step, f(end - first) * step, step, row[first]);
                first = end;
            }
        }
        const landing = self.landing;
        const dx = side - (f(landing % self.size) + 0.5) * side / f(self.size);
        const dy = side - (f(landing / self.size) + 0.5) * side / f(self.size);
        const mark = 5 * side / f(self.size);
        try c.rect(x + dx - mark / 2, y + dy - mark / 2, mark, mark, 0xeb3c2d);
    }

    fn tooltip(self: *const Survey, c: anytype, x: f32, y: f32) !void {
        var buf: [80]u8 = undefined;
        const land = (self.land * 100 + self.size * self.size / 2) / (self.size * self.size);
        const summary = try print(&buf, "{d}% land   •   Peak {d:.0} m", .{ land, self.peak });
        try c.box(x, y, 295, 56, 4, teal);
        try c.text(x + 10, y + 12, "North is up. Red marks the landing.", 10, paper);
        try c.text(x + 10, y + 34, summary, 10, paper);
    }
};

fn f(value: anytype) f32 {
    return @floatFromInt(value);
}

pub const Picker = struct {
    seed: u64 = 7,
    // Null until the player picks a park or a reserve. The island page
    // stays shut until then.
    mode: ?Mode = null,
    menu: enum { none, modes, sizes } = .none,
    hint: enum { none, preview, mode, seed } = .none,
    hovering_since: f32 = 0,
    size: u32 = 256,
    editing: bool = false,
    selected: bool = false,
    // Backspacing a selected number clears the field without changing the
    // last committed island. An explicit 0 is a valid seed.
    empty: bool = false,
    original_seed: u64 = 7,
    overflow: bool = false,
    profile: ?Profile = null,
    survey: ?*Survey = null,
    worker: ?std.Thread = null,

    pub fn reset(self: *Picker, seed: u64, size: u32) void {
        self.seed = seed;
        self.mode = null;
        self.menu = .none;
        self.hint = .none;
        self.size = edition.selected(size);
        self.editing = false;
        self.selected = false;
        self.empty = false;
        self.overflow = false;
    }

    pub fn deinit(self: *Picker, alloc: Allocator) void {
        if (self.worker) |thread| thread.join();
        if (self.survey) |s| alloc.destroy(s);
        self.* = .{};
    }

    pub fn closeMenu(self: *Picker) bool {
        const open = self.menu != .none;
        self.menu = .none;
        return open;
    }

    pub fn act(self: *Picker, action: Action, random: u64) void {
        self.editing = action == .edit;
        if (self.editing) self.original_seed = self.seed;
        self.selected = self.editing;
        self.empty = false;
        self.overflow = false;
        self.menu = switch (action) {
            .sizes => if (self.menu == .sizes) .none else .sizes,
            .modes => if (self.menu == .modes) .none else .modes,
            else => .none,
        };
        switch (action) {
            .random => self.seed = random,
            .previous => self.seed -|= 1,
            .next => self.seed +|= 1,
            .size => |size| if (edition.playable(size)) {
                self.size = size;
            },
            .mode => |mode| self.mode = mode,
            .sizes, .modes, .dismiss, .preview, .edit, .back, .start => {},
        }
    }

    pub fn wheel(self: *Picker, action: Action, by: i32) void {
        const p = self.profile orelse return;
        switch (action) {
            .sizes, .size => {
                const n = p.index(self.size);
                const i = @min(p.sizes.len - 1, if (by < 0) n -| 1 else n + 1);
                if (edition.playable(p.sizes[i])) self.size = p.sizes[i];
            },
            .modes, .mode => {
                const n = std.mem.findScalar(Mode, &modes, self.mode orelse return) orelse return;
                self.mode = modes[@min(modes.len - 1, if (by < 0) n -| 1 else n + 1)];
            },
            .previous, .next, .random, .edit, .preview => self.act(if (by < 0) .previous else .next, 0),
            else => {},
        }
    }

    pub fn typeSeed(self: *Picker, text: []const u8) void {
        if (!self.editing) return;
        // Reject a mixed paste as a whole instead of silently making
        // another player's "123-45" into island 12345.
        const digits = std.mem.trim(u8, text, " \t\r\n");
        for (digits) |ch| if (!std.ascii.isDigit(ch)) return;
        for (digits) |ch| {
            const before = if (self.selected or self.empty) 0 else self.seed;
            const digit: u64 = ch - '0';
            if (before > (std.math.maxInt(u64) - digit) / 10) {
                self.overflow = true;
                return;
            }
            self.overflow = false;
            self.selected = false;
            self.empty = false;
            self.seed = before * 10 + digit;
        }
    }

    pub fn backspace(self: *Picker) void {
        if (!self.editing) return;
        if (self.empty) return;
        self.empty = self.selected or self.seed < 10;
        self.seed = if (self.empty) self.original_seed else self.seed / 10;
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

    pub fn draw(self: *Picker, c: anytype, x: f32, y: f32, now: f32) !void {
        const alloc = c.mesh.allocator;
        if (self.profile == null) self.profile = try Profile.load(alloc);
        const p = self.profile.?;
        if (std.mem.findScalar(u16, &p.sizes, std.math.cast(u16, self.size) orelse 0) == null) self.size = edition.selected(p.sizes[2]);

        try c.plate(x, y, width, height);
        const mode = self.mode orelse return choose(c, x, y);
        var columns: [2]clay.Rect = undefined;
        const panel: clay.Rect = .{ .x = x, .y = y, .w = width, .h = height };
        clay.row(panel.inset(8, 8), 10, &.{ 0, side }, &columns);
        var rows: [6]clay.Rect = undefined;
        clay.column(columns[0], 6, &.{ 30, 30, 30, 30, 30, 0 }, &rows);
        const left = columns[0].x;
        const top = columns[0].y;
        var buf: [80]u8 = undefined;
        _ = try selectBox(c, left, top, try p.sizeName(&buf, p.index(self.size)), .sizes, self.menu == .sizes);
        const over_mode = try selectBox(c, left, rows[1].y, modeName(mode), .modes, self.menu == .modes);

        try c.text(left, rows[2].y + (30 - hud.Canvas.button_size) * 0.5, "Seed", hud.Canvas.button_size, ink);
        const field = left + 38;
        const hot = c.area(field, rows[2].y, 177, 30, .{ .island = .edit });
        try fieldBox(c, field, rows[2].y, 177, if (hot or self.editing) 0xc68a2e else teal, if (self.selected) teal else 0xf6ead2);
        const number = if (self.empty) "" else try print(&buf, "{d}", .{self.seed});
        const em15 = hud.Canvas.button_size;
        const cap: f32 = @min(em15, em15 * 163 / @max(1, c.bodyWidth(number, em15)));
        try c.text(field + 7, rows[2].y + 15 - cap / 2, number, cap, if (self.selected) paper else ink);
        if (self.editing and !self.selected) try c.rect(field + 9 + c.bodyWidth(number, cap), rows[2].y + 7, 1.5, 16, teal);
        var actions: [3]clay.Rect = undefined;
        clay.row(rows[3], 6, &.{ 74, 57, 72 }, &actions);
        try button(c, actions[0].x, actions[0].y, actions[0].w, "Previous", .previous);
        try button(c, actions[1].x, actions[1].y, actions[1].w, "Next", .next);
        try button(c, actions[2].x, actions[2].y, actions[2].w, "Random", .random);
        try button(c, left, rows[4].y, rows[4].w, "Start", .start);
        if (self.overflow) try c.centered(left, rows[5].y + 2, rows[5].w, "Max 18446744073709551615", 10, 0xa8432f);
        const map = columns[1].x;
        const over_map = c.area(map, top, side, side, .{ .island = .preview });
        const target: @TypeOf(self.hint) = if (self.menu != .none) .none else if (over_map) .preview else if (over_mode) .mode else if (hot and !self.editing) .seed else .none;
        if (target != self.hint) {
            self.hint = target;
            self.hovering_since = now;
        }
        const show_hint = now - self.hovering_since >= 0.5;
        if (try self.preview(alloc)) |survey| {
            try survey.draw(c, map, top);
            if (show_hint and self.hint == .preview) try survey.tooltip(c, x + width + 8, top);
        } else {
            try c.rect(map, top, side, side, 0x144d7f);
            try c.centered(map, top + 93, side, "Surveying the island…", 10, paper);
        }

        if (show_hint and (self.hint == .mode or self.hint == .seed)) {
            const hint: []const u8 = if (self.hint == .seed)
                "The same seed and size always make the same island."
            else
                about(mode);
            const ty = top + @as(f32, if (self.hint == .mode) 68 else 104);
            try c.box(left, ty, c.bodyWidth(hint, 10) + 20, 32, 4, teal);
            try c.text(left + 10, ty + 10, hint, 10, paper);
        }
        if (self.menu == .none) return;
        // Opening a list temporarily takes clicks from the controls behind it.
        // A click outside closes the list without launching anything.
        _ = c.area(0, 0, c.width, c.height, .{ .island = .dismiss });
        const sy = top + @as(f32, if (self.menu == .sizes) 30 else 66);
        const sw: f32 = if (edition.browser and self.menu == .sizes) 275 else 215;
        // Five sizes, or three modes and the staffed park.
        const lines: f32 = if (self.menu == .sizes) f(p.sizes.len) else 4;
        try c.box(left, sy, sw, lines * 30 + 2, 4, teal);
        try c.box(left + 1, sy + 1, sw - 2, lines * 30, 3, paper);
        if (self.menu == .sizes) {
            for (p.sizes, 0..) |n, i| {
                const label = try p.sizeName(&buf, i);
                const py = sy + 1 + f(i) * 30;
                if (edition.playable(n)) {
                    try option(c, left, py, sw, label, .{ .island = .{ .size = n } }, self.size == n);
                } else {
                    try c.text(left + 8, py + (30 - em15) * 0.5, label, em15, 0x756c5a);
                }
            }
        } else {
            for (modes, 0..) |m, i| try option(c, left, sy + 1 + f(i) * 30, sw, modeName(m), .{ .island = .{ .mode = m } }, mode == m);
            try option(c, left, sy + 91, sw, "Open staffed park", .{ .title = .starter }, false);
        }
    }
};

fn modeName(mode: Mode) []const u8 {
    return switch (mode) {
        .park => "Park",
        .reserve => "Nature reserve",
        .sandbox => "Sandbox",
        else => unreachable,
    };
}

fn about(mode: Mode) []const u8 {
    return switch (mode) {
        .park => "Build and run a dinosaur amusement park.",
        .reserve => "No guests, money or exhibits. Release dinosaurs into the wild and watch them hunt, breed, and survive in the wild.",
        .sandbox => "Park mode with unlimited money, and all species and buildings are available at the start.",
        else => unreachable,
    };
}

/// The first page of a new park: a park or a reserve, with nothing picked
/// for the player.
fn choose(c: anytype, x: f32, y: f32) !void {
    var cards: [2]clay.Rect = undefined;
    const panel: clay.Rect = .{ .x = x, .y = y, .w = width, .h = height };
    clay.column(panel.inset(8, 8), 8, &.{ 0, 0 }, &cards);
    for ([_]Mode{ .park, .reserve }, cards) |mode, card| {
        const hot = c.area(card.x, card.y, card.w, card.h, .{ .island = .{ .mode = mode } });
        try c.outlinedBox(card.x, card.y, card.w, card.h, 3, if (hot) 0xc68a2e else teal, if (hot) 0xe6d6b2 else 0xf6ead2);
        const title = hud.Canvas.em(21);
        const body = hud.Canvas.em(16);
        try c.text(card.x + 12, card.y + 14, modeName(mode), title, teal);
        var rest = about(mode);
        for ([_]f32{ 44, 65 }) |down| {
            try c.line(card.x + 12, card.y + down, card.w - 24, c.wrap(&rest, card.w - 24, body), body, ink);
            if (rest.len == 0) break;
        } else unreachable;
    }
}

// The title often scales below 1. Snap the outer edges to physical
// pixels so a thin rule cannot disappear along the bottom or right.
fn snap(c: anytype, value: f32) f32 {
    return @round(value * c.ui.scale) / c.ui.scale;
}

fn fieldBox(c: anytype, x: f32, y: f32, w: f32, border: u32, fill: u32) !void {
    const left = snap(c, x);
    const top = snap(c, y);
    const wide = snap(c, x + w) - left;
    const high = snap(c, y + 30) - top;
    const edge = @max(1, 1 / c.ui.scale);
    try c.box(left, top, wide, high, 3, border);
    try c.box(left + edge, top + edge, wide - edge * 2, high - edge * 2, 2, fill);
}

fn button(c: anytype, x: f32, y: f32, w: f32, label: []const u8, action: Action) !void {
    const left = snap(c, x);
    const top = snap(c, y);
    try c.button(left, top, snap(c, x + w) - left, snap(c, y + 30) - top, label, .{ .island = action }, false);
}

fn selectBox(c: anytype, x: f32, y: f32, text: []const u8, action: Action, open: bool) !bool {
    const em15 = hud.Canvas.button_size;
    const hot = c.area(x, y, 215, 30, .{ .island = action });
    try fieldBox(c, x, y, 215, teal, if (hot or open) 0xe6d6b2 else paper);
    try c.text(x + 9, y + (30 - em15) * 0.5, text, em15, teal);
    try c.quad(.{ x + 200, y + 12 }, .{ x + 205, y + 16 }, .{ x + 205, y + 19 }, .{ x + 200, y + 15 }, teal);
    try c.quad(.{ x + 205, y + 16 }, .{ x + 210, y + 12 }, .{ x + 210, y + 15 }, .{ x + 205, y + 19 }, teal);
    return hot;
}

fn option(c: anytype, x: f32, y: f32, w: f32, label: []const u8, action: @import("../hud/hud.zig").Action, selected: bool) !void {
    const em15 = hud.Canvas.button_size;
    const hot = c.area(x + 1, y, w - 2, 30, action);
    if (hot or selected) try c.rect(x + 1, y, w - 2, 30, if (hot) teal else 0xe6d6b2);
    try c.text(x + 9, y + (30 - em15) * 0.5, label, em15, if (hot) paper else teal);
}

test "new park edits the whole seed and reuses the matching survey" {
    const t = std.testing;
    var ui: hud.Ui = .{};
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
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
    // Nothing but the two choices until one is picked.
    try picker.draw(c, 110, 144, 0);
    try t.expect(picker.mode == null and picker.survey == null);
    // The panel itself and the two cards.
    try t.expectEqual(3, ui.used);
    picker.wheel(.modes, 1);
    try t.expect(picker.mode == null);
    try t.expectEqual(Mode.reserve, ui.hit(140, 300).?.action.island.mode);
    picker.act(ui.hit(140, 170).?.action.island, 0);
    try t.expectEqual(Mode.park, picker.mode);
    ui.used = 0;
    mesh.clear();
    try picker.draw(c, 110, 144, 0);
    if (picker.worker) |thread| {
        thread.join();
        picker.worker = null;
    }
    ui.used = 0;
    mesh.clear();
    try picker.draw(c, 110, 144, 0);
    try t.expect(picker.worker == null);
    const s = picker.survey.?;
    try t.expectEqual(76, s.seed);
    try t.expect(s.land > 0 and s.land < 128 * 128 and s.peak > 0);
    picker.act(.modes, 0);
    ui.used = 0;
    mesh.clear();
    try picker.draw(c, 110, 144, 0);
    const reserve = ui.hit(140, 258).?.action.island;
    try t.expectEqual(Mode.reserve, reserve.mode);
    picker.act(reserve, 0);
    try t.expect(picker.menu == .none and picker.mode == .reserve);
    picker.wheel(.modes, -1);
    try t.expectEqual(Mode.park, picker.mode);
    picker.wheel(.sizes, 1);
    try t.expectEqual(192, picker.size);
}

test "title seed entry distinguishes a cleared field, zero, paste and focus loss" {
    const t = std.testing;
    var picker = Picker{};
    picker.reset(42, 128);
    picker.act(.edit, 0);
    picker.backspace();
    picker.act(.dismiss, 0);
    try t.expectEqual(42, picker.seed);
    picker.act(.edit, 0);
    picker.typeSeed("12abc");
    picker.act(.dismiss, 0);
    try t.expectEqual(42, picker.seed);
    picker.act(.edit, 0);
    picker.typeSeed(" 000009 ");
    picker.act(.dismiss, 0);
    try t.expectEqual(9, picker.seed);
    picker.act(.edit, 0);
    picker.typeSeed("0");
    picker.act(.previous, 0);
    try t.expectEqual(0, picker.seed);
    picker.typeSeed("42"); // no keyboard focus
    try t.expectEqual(0, picker.seed);
    picker.act(.next, 0);
    try t.expectEqual(1, picker.seed);
    picker.act(.edit, 0);
    picker.typeSeed("999999999");
    try t.expectEqual(999999999, picker.seed);
    picker.act(.next, 0);
    try t.expectEqual(1000000000, picker.seed);
    picker.act(.edit, 0);
    picker.typeSeed("1234567890");
    try t.expectEqual(1234567890, picker.seed);
    picker.act(.edit, 0);
    picker.typeSeed("18446744073709551615");
    picker.act(.next, 0);
    try t.expectEqual(std.math.maxInt(u64), picker.seed);
    picker.act(.edit, 0);
    picker.typeSeed("18446744073709551616");
    try t.expect(picker.overflow);
    picker.act(.random, 54321);
    try t.expectEqual(54321, picker.seed);
    try t.expect(!picker.editing and !picker.overflow and !picker.selected);
}

test "title coalesces repeated seed and size edits into the actual island shoreline" {
    const t = std.testing;
    const park = @import("park");
    const island = @import("../../world/island.zig");
    var game = try Catalog.defaults(t.allocator);
    defer game.deinit();
    var picker: Picker = .{ .profile = try Profile.load(t.allocator) };
    defer picker.deinit(t.allocator);
    picker.reset(24, 384);
    _ = try picker.preview(t.allocator);
    for ([_]u32{ 256, 192, 128 }, 0..) |n, i| {
        picker.act(.{ .size = n }, 0);
        picker.act(.random, 142729 + i);
        if (try picker.preview(t.allocator)) |s| {
            try t.expectEqual(n, s.size);
            try t.expectEqual(142729 + i, s.seed);
        }
    }
    // Close and reopen immediately, while the previous worker may still be running.
    picker.act(.dismiss, 0);
    const survey = while (true) {
        if (try picker.preview(t.allocator)) |s| break s;
        picker.worker.?.join();
        picker.worker = null;
    };
    try t.expectEqual(142731, survey.seed);
    try t.expectEqual(128, survey.size);
    defer park.world.shutdown();
    const made = try island.create(t.allocator, &game, picker.seed, picker.size);
    defer t.allocator.free(made.bytes);
    try t.expectEqual(made.land, survey.land);
    try t.expectEqual(made.landing, survey.landing);
    try t.expectApproxEqAbs(made.peak - @as(f32, @floatCast(survey.level)), survey.peak, 0.001);
    const map = &park.world.get().map;
    const n: usize = picker.size;
    for (survey.pixels, 0..) |row, r| {
        for (row, 0..) |color, col| {
            const z = n - 1 - (r * 2 + 1) * n / (2 * samples);
            const x = n - 1 - (col * 2 + 1) * n / (2 * samples);
            const heights = map.field.heights;
            const j = z * (n + 1) + x;
            const h = (heights[j] + heights[j + 1] + heights[j + n + 1] + heights[j + n + 2]) * 0.25 - @as(f32, @floatCast(map.water_level));
            const slope = @max(@abs(heights[j + 1] - heights[j]), @abs(heights[j + n + 1] - heights[j]));
            try t.expectEqual(Survey.shade(h, slope, heights[j + n + 2] - heights[j], @floatCast(map.water_level)), color);
        }
    }
}
