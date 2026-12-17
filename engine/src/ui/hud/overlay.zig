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
            .needs => "Last day    •    Squares serve needs",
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
            .takings => &.{ .{ 0x54ef82, "Larger earns more" }, .{ 0xef604b, "No sales" } },
            .staff => &.{ .{ shapes.white, "Clinic" }, .{ 0x54ef82, "Landscaping" }, .{ 0x68baff, "Security" } },
        };
    }
};

const Legend = struct { u32, Text };
pub const Action = union(enum) { choose: Mode, toggle, fit };

pub const State = struct {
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

pub const Layout = struct {
    left: f32,
    top: f32,
    side: f32,
    footer: f32,

    pub fn over(self: Layout, c: Canvas) bool {
        const mouse = c.ui.mouse;
        return mouse[0] >= self.left and mouse[0] < c.width - 10 and mouse[1] >= self.top - 38 and mouse[1] < c.height - 56;
    }
};

pub fn bounds(c: Canvas, editing: bool) Layout {
    const mode = c.ui.map.layers.mode;
    const lines = mode.legend().len;
    const footer: f32 = if (lines == 0) 0 else if (lines > 2) 59 else 41;
    var available = c.height - 180 - footer;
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
    available = @max(146, available);
    const side: f32 = @min(available, if (c.ui.large_map and !editing) @as(f32, 520) else if (editing or (c.width < 1060 and mode == .terrain)) @as(f32, 146) else 208);
    return .{ .left = c.width - side - 26, .top = c.height - 76 - side - footer, .side = side, .footer = footer };
}

pub fn inspectorHeight(c: Canvas) f32 {
    if (!c.ui.settings.minimap) return @max(168, c.height - 134);
    const box = bounds(c, false);
    return @max(168, box.top - 64 - 44);
}

fn legend(c: Canvas, box: Layout, mode: Mode) !void {
    const x = box.left + 8;
    const top = box.top + box.side + 13;
    const layer = &c.ui.map.layers;
    const title: Text = if (layer.drawn != 0) mode.caption() else switch (mode) {
        .terrain => "",
        .guests => "No guests on paths yet",
        .needs => "No unmet needs in the last day",
        .takings => "No priced venues yet",
        .staff => "No staff posts on this map",
        .viewing => if (layer.views.cursor != 0) "Checking views along paths" else "No paths near an animal (28 m)",
    };
    try c.centered(x, top, box.side, title, 10, teal);
    const w = box.side * 0.5;
    for (mode.legend(), 0..) |item, i| {
        const left = x + w * f(i % 2);
        const y = top + 16 + f(i / 2) * 18;
        try c.box(left + 3, y + 1, 11, 11, 2, ink);
        try c.rect(left + 4, y + 2, 9, 9, item[0]);
        try c.centered(left + 15, y + 2, w - 16, item[1], 10, ink);
    }
}

pub fn controls(c: Canvas, box: Layout, editing: bool, can_manage: bool) !void {
    const a = &c.ui.map.layers;
    if (box.footer > 0) try legend(c, box, a.mode);
    if (editing or !(box.over(c) or a.menu or a.mode != .terrain)) return;
    const x = box.left + 8;
    const y = box.top - 31;
    const w = @min(85, box.side * 0.37);
    try c.plate(box.left, box.top - 37, box.side + 16, 43);
    if (!can_manage) {
        try c.button(x, y, box.side - w - 4, 30, "Home", .home, false);
    } else {
        const selector = box.side - w - 4;
        try c.button(x, y, selector, 30, a.mode.label(), .{ .map_control = .toggle }, a.menu);
        const arrow = Point{ x + selector - 10, y + 15 };
        if (selector >= 114) try c.tri(arrow - Point{ 4, 2 }, arrow + Point{ 4, -2 }, arrow + Point{ 0, 3 }, if (a.menu) shapes.white else ink);
    }
    try c.button(x + box.side - w, y, w, 30, if (c.ui.large_map) "Smaller" else "Larger", .map_size, false);
    if (a.menu and can_manage) {
        const menu_w = @min(box.side, 183);
        const menu_h = 8 * 28 + 8;
        const start = @min(y + 31, c.height - 65 - menu_h);
        _ = c.area(x - 4, start, menu_w + 8, menu_h, .block);
        try c.plate(x - 4, start, menu_w + 8, menu_h);
        for (std.enums.values(Mode), 0..) |mode, i| {
            try c.button(x, start + 4 + 28 * f(i), menu_w, 27, mode.label(), .{ .map_control = .{ .choose = mode } }, a.mode == mode);
        }
        try c.button(x, start + 172, menu_w, 27, "Fit park", .{ .map_control = .fit }, false);
        try c.button(x, start + 200, menu_w, 27, "Home", .home, false);
    }
}
