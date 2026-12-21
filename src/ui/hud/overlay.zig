//! Hover the minimap for its layer selector. The selected legend remains
//! visible, as in Hud._update_map_head and Minimap._draw_overlay.
const std = @import("std");
const park = @import("park");
const hud = @import("hud.zig");
const Canvas = hud.Canvas;
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const data = @import("overlay_data.zig");
const shapes = @import("overlay_shapes.zig");
const Point = shapes.Point;
const both = shapes.both;
const f = shapes.f;
const Text = []const u8;
const teal = 0x1e4a48;
const ink = 0x2b231d;

pub const Mode = enum {
    terrain,
    guests,
    needs,
    viewing,
    takings,
    staff,

    pub fn label(self: Mode) Text {
        return switch (self) {
            .terrain => "Terrain",
            .guests => "Guests",
            .needs => "Unmet needs",
            .viewing => "Viewing",
            .takings => "Takings",
            .staff => "Staff reach",
        };
    }

    fn caption(self: Mode) Text {
        return switch (self) {
            .terrain => "",
            .guests => "Guests per 32 m square",
            .needs => "Last day • Squares offer help",
            .viewing => "Views from nearby paths",
            .takings => "Income today and yesterday",
            .staff => "Service area by building",
        };
    }

    fn legend(self: Mode) []const Legend {
        return switch (self) {
            .terrain => &.{},
            .guests => &.{ .{ 0xf9d95a, "A few" }, .{ 0xef604b, "Crowded" } },
            .needs => &.{ .{ 0xffa34c, "Food" }, .{ 0x68baff, "Drink" }, .{ 0xd08aff, "Restroom" }, .{ shapes.white, "Seat" } },
            .viewing => &.{ .{ 0x54ef82, "Clear" }, .{ 0xef604b, "Blocked" } },
            .takings => &.{ .{ 0x54ef82, "Higher sales" }, .{ 0xef604b, "No sales" } },
            .staff => &.{ .{ shapes.white, "Clinic" }, .{ 0x54ef82, "Landscaping" }, .{ 0x68baff, "Security" } },
        };
    }
};

const Legend = struct { u32, Text };
pub const Action = union(enum) { choose: Mode, toggle, fit };

pub const State = struct {
    walking: bool = false,
    mode: Mode = .terrain,
    menu: bool = false,
    following: bool = false,
    drawn: usize = 0,
    views: data.Views = .{},

    pub fn deinit(self: *State) void {
        self.views.deinit();
        self.* = .{};
    }

    pub fn draw(self: *State, s: *const Sim, sheet: shapes.Sheet) !void {
        self.drawn = 0;
        if (s.catalog == null or s.isReserve() or self.mode == .terrain) return;
        try sheet.square(sheet.lo, sheet.width, ink, 0.37);
        self.drawn = switch (self.mode) {
            .terrain => 0,
            .guests => try data.crowds(s, sheet),
            .needs => try data.needs(s, sheet),
            .viewing => try self.views.draw(s, sheet),
            .takings => try data.takings(s, sheet),
            .staff => try data.staff(s, sheet),
        };
    }
};

fn fit(ui: *hud.Ui, s: *const Sim) void {
    const m = &ui.map;
    m.origin = both(0);
    m.span = 1;
    if (m.cells == 0 or s.catalog == null) return;
    const catalog = s.catalog.?.data();
    var lo = both(1);
    var hi = both(0);
    const n = f(m.cells);
    for (s.buildings.rows.items) |e| {
        const point = both(1) - data.center(catalog, e) / both(n);
        lo = @min(lo, point);
        hi = @max(hi, point);
    }
    if (s.population) |*pop| {
        const herd = &pop.herd;
        const scale = n * @as(f32, @floatCast(park.world.get().map.cellSize()));
        for (0..herd.slots) |i| {
            if (herd.kernel.d_live[i] == 0) continue;
            const d = herd.kernel.dinoRow(i);
            if (d.has(park.spatial.DEAD | park.spatial.GONE)) continue;
            const p = both(1) - Point{ @floatCast(d.x), @floatCast(d.z) } / both(scale);
            lo = @min(lo, p);
            hi = @max(hi, p);
        }
    }
    if (@reduce(.Or, lo > hi)) return;
    m.span = std.math.clamp(@reduce(.Max, hi - lo) * 1.3 + 0.04, 0.08, 1);
    m.origin = @min(both(1 - m.span), @max(both(0), (lo + hi - both(m.span)) * both(0.5)));
}

pub fn click(ui: *hud.Ui, s: *const Sim, a: Action) void {
    const m = &ui.map;
    ui.settings.minimap = true;
    switch (a) {
        .toggle => m.layers.menu = !m.layers.menu,
        .fit => {
            m.layers.menu = false;
            fit(ui, s);
        },
        .choose => |mode| {
            m.layers.views.deinit();
            m.layers.menu = false;
            m.layers.mode = if (s.catalog == null or s.isReserve()) .terrain else mode;
            if (m.layers.mode == .terrain) {
                m.span = 1;
                m.origin = both(0);
            } else fit(ui, s);
        },
    }
}

pub fn links(b: *@import("../management/counsel.zig").Body, modes: []const Mode) !void {
    b.y += 8;
    try b.text("Show on map", teal);
    const cols = @min(modes.len, @as(usize, if (b.w < 380) 3 else if (b.w < 485) 4 else 5));
    const step = (b.w + 5) / f(cols);
    for (modes, 0..) |mode, i| {
        if (i != 0 and i % cols == 0) b.y += 35;
        if (b.visible(b.y, 30)) {
            const c = b.c.?;
            try c.button(b.x + f(i % cols) * step, b.y, step - 5, 30, mode.label(), .{ .map_control = .{ .choose = mode } }, c.ui.settings.minimap and c.ui.map.layers.mode == mode);
        }
    }
    b.y += 36;
}

const clay = @import("../clay.zig");
const Rect = clay.Rect;
const head_height = 37;
const gap = 4;

pub const Layout = struct {
    left: f32,
    top: f32,
    side: f32,
    footer: f32,

    pub fn over(self: Layout, c: Canvas) bool {
        const mouse = c.ui.mouse;
        return mouse[0] >= self.left - 6 and mouse[0] < c.width - 4 and mouse[1] >= self.top - head_height - 6 and mouse[1] < c.height - 56;
    }

    pub fn hasHeader(self: Layout, c: Canvas) bool {
        return self.over(c) or c.ui.map.layers.menu or c.ui.map.layers.mode != .terrain;
    }

    pub fn frame(self: Layout, c: Canvas) Rect {
        // Grow upward on hover. The map image and its jump target stay put.
        const extra: f32 = if (self.hasHeader(c)) head_height else 0;
        return .{ .x = self.left, .y = self.top - extra, .w = self.side + 16, .h = self.side + 16 + self.footer + extra };
    }
};

pub fn bounds(c: Canvas, editing: bool) Layout {
    const mode = c.ui.map.layers.mode;
    const lines = mode.legend().len;
    const footer: f32 = if (lines == 0) 0 else if (lines > 2) 66 else 45;
    var available = c.height - 180 - footer;
    // Reserve the player meters, two tools and a gutter beside the map.
    if (c.ui.map.layers.walking) available = @min(available, c.width - 452);
    // A tall inspector can stay to the left of an enlarged map. The
    // shorter lot and fence cards instead sit above the map.
    if (c.ui.map.layers.following) {
        const left: f32 = if (c.ui.settings.labels) 167 else 66;
        available = @min(available, c.width - 26 - 338 - left - 10);
    }
    if (c.ui.panel == .inspection) available = @min(available, c.height - 76 - footer - 44 - 64 - 168);
    if (c.ui.panel == .report or c.ui.panel == .feedback or c.ui.panel == .advice) {
        available = @min(available, c.width - 26 - c.besideDock().inset - 600);
    }
    // Leave room for four construction choices and their scroll track.
    if (editing) available = @min(available, (c.width - 364) / 2 - 52);
    const side: f32 = @floor(@min(@max(146, available), if (c.ui.large_map) @as(f32, 520) else 208));
    const panel = clay.anchor(.{ .w = c.width - 10, .h = c.height - 60 }, side + 16, side + 16 + footer, .end, .end);
    return .{ .left = panel.x, .top = panel.y, .side = side, .footer = footer };
}

pub fn inspectorHeight(c: Canvas) f32 {
    if (!c.ui.settings.minimap) return @max(168, c.height - 134);
    const box = bounds(c, false);
    return @max(168, box.top - 64 - 44);
}

fn legend(c: Canvas, box: Layout, mode: Mode) !void {
    const layer = &c.ui.map.layers;
    const title: Text = if (layer.drawn != 0) mode.caption() else switch (mode) {
        .terrain => "",
        .guests => "No guests on paths yet",
        .needs => "No unmet needs in the last day",
        .takings => "No priced venues yet",
        .staff => "No staff posts on this map",
        .viewing => if (!layer.views.surveyed) "Checking views along paths" else "No paths near an animal",
    };
    const rows = (mode.legend().len + 1) / 2;
    var slots: [3]Rect = undefined;
    clay.column(.{ .x = box.left + 8, .y = box.top + box.side + 15, .w = box.side, .h = box.footer - 7 }, 2, (&[_]f32{ 0, 0, 0 })[0 .. 1 + rows], slots[0 .. 1 + rows]);
    const heading = slots[0];
    const compact: Text = switch (mode) {
        .terrain => "",
        .guests => if (layer.drawn != 0) "Guests per square" else "No guests on paths",
        .needs => if (layer.drawn != 0) "Needs in last day" else "No unmet needs",
        .takings => if (layer.drawn != 0) "Two-day income" else "No paid venues",
        .staff => if (layer.drawn != 0) "Staff coverage" else "No staff posts",
        .viewing => if (layer.drawn != 0) "Views from paths" else if (!layer.views.surveyed) "Checking views" else "No nearby paths",
    };
    try c.centered(heading.x, heading.y + 1, heading.w, if (c.bodyWidth(title, 11) <= heading.w - 4) title else compact, 11, teal);
    for (0..rows) |row| {
        var keys: [2]Rect = undefined;
        clay.row(slots[1 + row], 2, &.{ 0, 0 }, &keys);
        for (keys, 0..) |key, col| {
            const i = row * 2 + col;
            if (i >= mode.legend().len) break;
            const item = mode.legend()[i];
            const y = key.y + (key.h - 11) / 2;
            const x = key.x + 3;
            if (mode == .takings or mode == .staff) {
                try c.box(x, y, 11, 11, 5.5, ink);
                try c.box(x + 1, y + 1, 9, 9, 4.5, item[0]);
                if (mode == .takings and i == 1) try c.box(x + 3, y + 3, 5, 5, 2.5, 0xf3e7cb);
            } else {
                try c.rect(x, y, 11, 11, ink);
                try c.rect(x + 1, y + 1, 9, 9, item[0]);
            }
            const label: Text = if (c.bodyWidth(item[1], 10) <= key.w - 16) item[1] else switch (mode) {
                .guests => "Busy",
                .needs => "Toilet",
                .staff => if (i == 1) "Grounds" else "Guards",
                .takings => if (i == 0) "Sales" else "None",
                else => item[1],
            };
            try c.line(x + 13, y + 0.5, key.w - 16, label, 10, ink);
        }
    }
}

fn button(c: Canvas, slot: Rect, label: Text, action: hud.Action, selected: bool) !void {
    try c.button(slot.x, slot.y, slot.w, slot.h, label, action, selected);
}

pub fn controls(c: Canvas, box: Layout, can_manage: bool) !void {
    const a = &c.ui.map.layers;
    if (box.footer > 0) try legend(c, box, a.mode);
    if (!box.hasHeader(c)) return;
    var head: [2]Rect = undefined;
    clay.row(.{ .x = box.left + 8, .y = box.top + 8 - head_height, .w = box.side, .h = 30 }, gap, &.{ 0, std.math.clamp(box.side - 108, 62, 85) }, &head);
    if (!can_manage) {
        try button(c, head[0], "Home", .home, false);
    } else {
        const selector = head[0];
        const label = if (a.mode == .needs and selector.w < 101) "Needs" else a.mode.label();
        try button(c, selector, label, .{ .map_control = .toggle }, a.menu);
        const arrow = Point{ selector.x + selector.w - 10, selector.y + selector.h / 2 };
        if (selector.w >= c.bodyWidth(label, Canvas.button_size) + 31) {
            const dy: f32 = if (a.menu) -1 else 1;
            try c.tri(arrow - Point{ 4, 2 * dy }, arrow + Point{ 4, -2 * dy }, arrow + Point{ 0, 3 * dy }, if (a.menu) shapes.white else teal);
        }
    }
    try button(c, head[1], if (c.ui.large_map) "Smaller" else "Larger", .map_size, false);
    if (a.menu and can_manage) {
        // Keep the selector itself accessible to close the menu. On a
        // small inspector map open above it when the rows won't fit below.
        const choices = std.enums.values(Mode);
        const menu_h = (choices.len + 1) * 28 + choices.len * 2 + 8;
        const below = box.top + 4;
        const menu: Rect = .{ .x = box.left + 4, .y = if (below + f(menu_h) <= c.height - 56) below else head[0].y - f(menu_h) - gap, .w = @min(box.side + 8, 216), .h = f(menu_h) };
        try c.plate(menu.x, menu.y, menu.w, menu.h);
        try c.box(menu.x + 2, menu.y + 2, menu.w - 4, menu.h - 4, 5, 0xf3e7cb);
        var slots: [choices.len + 1]Rect = undefined;
        clay.column(menu.inset(4, 4), 2, &@as([slots.len]f32, @splat(0)), &slots);
        for (choices, 0..) |mode, i| try button(c, slots[i], mode.label(), .{ .map_control = .{ .choose = mode } }, a.mode == mode);
        var actions: [2]Rect = undefined;
        clay.row(slots[choices.len], gap, &.{ 0, 0 }, &actions);
        try button(c, actions[0], "Fit park", .{ .map_control = .fit }, false);
        try button(c, actions[1], "Home", .home, false);
    }
}

test "map hover preserves jump coordinates and Clay keeps layer controls on screen" {
    const t = std.testing;
    var ui = hud.Ui{};
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    for ([_]Point{ .{ 900, 580 }, .{ 1280, 840 } }) |size| {
        const c = Canvas{ .width = size[0], .height = size[1], .ui = &ui, .mesh = &mesh };
        for ([_]bool{ false, true }) |large| {
            ui.large_map = large;
            for ([_]hud.Panel{ .none, .inspection, .report }) |panel| {
                ui.panel = panel;
                for (std.enums.values(Mode)) |mode| {
                    ui.map.layers.mode = mode;
                    ui.map.layers.menu = false;
                    ui.mouse = .{ 0, 0 };
                    const box = bounds(c, false);
                    try t.expectEqual(mode != .terrain, box.hasHeader(c));
                    ui.mouse = .{ box.left + 22, box.top + 28 };
                    try t.expect(box.hasHeader(c));
                    try t.expectEqual(box, bounds(c, false));
                    ui.map.layers.menu = true;
                    mesh.clear();
                    ui.used = 0;
                    try controls(c, box, true);
                    try t.expectEqual(std.enums.values(Mode).len + 5, ui.used);
                    try t.expect(ui.hits[0].action == .map_control);
                    try t.expect(ui.hits[1].action == .map_size);
                    try t.expect(ui.hits[2].action == .block);
                    for (ui.hits[0..ui.used]) |hit| {
                        const r = hit.rect;
                        try t.expect(r.x >= 0 and r.y >= 0 and r.x + r.w <= c.width and r.y + r.h <= c.height - 56);
                    }
                }
            }
        }
    }
}
