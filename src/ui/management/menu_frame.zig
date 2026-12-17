//! Shared frame for the title's tabbed dialog and the in-park pause menu.
//! Coordinates in Body are the usable area inside the tab's paper.
const std = @import("std");
const hud = @import("../hud/hud.zig");
const Canvas = hud.Canvas;
const Text = []const u8;
pub const teal = 0x1e4a48;
pub const paper = 0xf3e7cb;
pub const ink = 0x2b231d;
pub const dim = 0x594e42;
pub const sand = 0xd8c49a;
pub const ochre = 0xc68a2e;
const clay = @import("../clay.zig");
const Rect = clay.Rect;
pub const height = 450;

pub const Tab = enum { game, load, exercises, missions, graphics, settings, sound, controls, sandbox, achievements, credits, developer };
pub const Choice = enum { autosave, quality, view_range, model_detail, shadow, clutter, surface, glow, night, msaa, render_scale, scale, dist_unit, height_unit, stats, labels, minimap, mute, music, manager_voice, guest_remarks, licenses };
pub const Action = union(enum) { open: Choice, cancel, confirm_quit };

pub const Navigation = struct {
    tab: ?Tab = null,
    popup: ?Choice = null,
    quitting: bool = false,

    pub fn act(self: *Navigation, a: Action) void {
        self.popup = if (a == .open) a.open else null;
        self.quitting = a == .confirm_quit;
    }

    pub fn cancel(self: *Navigation) bool {
        const was_open = self.popup != null or self.quitting;
        self.act(.cancel);
        return was_open;
    }
};

pub const Body = struct {
    x: f32,
    y: f32,
    w: f32,

    pub fn rect(b: Body) Rect {
        return .{ .x = b.x, .y = b.y, .w = b.w, .h = height };
    }

    pub fn inside(b: Body, top: f32, h: f32) bool {
        return top >= b.y and top + h <= b.y + height;
    }

    pub fn scroll(b: Body, c: Canvas, total: usize, visible: usize) !usize {
        return c.scrollbar(b.x + b.w - 12, b.y, height, visible, total);
    }
};

const title_tabs = [_]Tab{ .load, .exercises, .missions, .graphics, .settings, .sound, .controls, .achievements, .credits, .developer };
const game_tabs = [_]Tab{ .game, .graphics, .settings, .sound, .controls, .sandbox, .achievements };
const reserve_tabs = [_]Tab{ .game, .graphics, .settings, .sound, .controls, .achievements };

fn tabTitle(t: Tab) Text {
    return switch (t) {
        .game => "Game",
        .load => "Load",
        .exercises => "Exercises",
        .missions => "Missions",
        .graphics => "Graphics",
        .settings => "Interface",
        .sound => "Sound",
        .controls => "Controls",
        .sandbox => "Sandbox",
        .achievements => "Achievements",
        .credits => "Credits",
        .developer => "Developer",
    };
}

fn tabAction(t: Tab) hud.Action {
    return switch (t) {
        .load => .{ .file = .open },
        .credits => .{ .title = .credits },
        inline .exercises, .missions, .achievements, .developer => |tag| .{ .challenge = .{ .browse = @field(@import("scenario.zig").Page, @tagName(tag)) } },
        inline else => |tag| .{ .page = @field(hud.Page, @tagName(tag)) },
    };
}

/// All tabs remain under the same pointer on every page. On the title
/// each half of the navigation strip has its own permanent row.
const Layout = struct {
    panel: Rect,
    paper_area: Rect,
    content: Rect,
    close: Rect,
    tabs: [title_tabs.len]Rect = undefined,

    fn init(screen: Rect, count: usize) Layout {
        const rows: usize = if (count == title_tabs.len) 2 else 1;
        const across = count / rows;
        const nav_height: f32 = if (rows == 2) 76 else 35;
        const w = std.math.clamp(@round(screen.w * 0.62), 684, 806);
        const h = nav_height + height + 103;
        const panel = clay.anchor(screen, w, h, .center, .center);
        var parts: [3]Rect = undefined;
        clay.column(panel.inset(12, 12), 10, &.{ nav_height, 0, 35 }, &parts);
        var result: Layout = .{
            .panel = panel,
            .paper_area = parts[1],
            .content = parts[1].inset(20, 12),
            .close = parts[2],
        };
        var lines: [2]Rect = undefined;
        const heights: [2]f32 = @splat(0);
        clay.column(parts[0].inset(4, 0), 6, heights[0..rows], lines[0..rows]);
        var widths: [game_tabs.len]f32 = @splat(0);
        if (rows == 1) widths[across - 1] = -122;
        for (lines[0..rows], 0..) |line, i| {
            clay.row(line, 5, widths[0..across], result.tabs[i * across ..][0..across]);
        }
        return result;
    }
};

pub fn begin(c: Canvas, active: Tab, allow_sandbox: bool, close: hud.Action) !Body {
    const ui = c.ui;
    const nav = &ui.menu_nav;
    const tabs: []const Tab = if (ui.at_title) &title_tabs else if (allow_sandbox) &game_tabs else &reserve_tabs;
    const layout = Layout.init(.{ .w = c.width, .h = c.height }, tabs.len);
    const p = layout.panel;
    if (!ui.at_title) try c.shade(0, 0, c.width, c.height, 0, 0x071811, 0.58);
    _ = c.area(0, 0, c.width, c.height, .block);
    try c.shade(p.x + 3, p.y + 6, p.w, p.h, 10, 0x04140c, 0.36);
    try c.box(p.x, p.y, p.w, p.h, 9, 0xcda966);
    try c.box(p.x + 1, p.y + 1, p.w - 2, p.h - 2, 8, 0x183e35);
    if (nav.tab != active) {
        nav.* = .{ .tab = active };
        ui.scroll = 0;
    }
    for (tabs, layout.tabs[0..tabs.len]) |tab, r| {
        const hot = c.area(r.x, r.y, r.w, r.h, tabAction(tab));
        const selected = active == tab;
        try c.box(r.x, r.y, r.w, r.h, 5, if (selected) 0xf6d591 else if (hot) 0x477864 else 0x285347);
        try c.centered(r.x, r.y + (r.h - 11.5) / 2, r.w, tabTitle(tab), 11.5, if (selected) 0x102f28 else 0xfff5dd);
    }
    const sheet = layout.paper_area;
    try c.box(sheet.x, sheet.y, sheet.w, sheet.h, 6, 0xf7eed9);
    _ = c.area(sheet.x, sheet.y, sheet.w, sheet.h, .block);
    const back = layout.close;
    try c.control(back, if (ui.at_title or ui.at_desk) "Back" else "Resume", close, false);
    return .{ .x = layout.content.x, .y = layout.content.y, .w = layout.content.w };
}

test "Clay keeps every menu tab visible, in order and clear of the paper at every scale" {
    for ([_][]const Tab{ &title_tabs, &game_tabs, &reserve_tabs }) |tabs| {
        for ([_]f32{ 716, 1070, 1440, 2560 }) |w| {
            const screen = Rect{ .w = w, .h = if (tabs.len == 10) 660 else 622 };
            const layout = Layout.init(screen, tabs.len);
            try std.testing.expect(layout.panel.x >= 0 and layout.panel.y >= 0);
            try std.testing.expect(layout.content.w >= 620 and layout.content.h == height);
            try std.testing.expect(layout.close.y + layout.close.h <= screen.h);
            for (layout.tabs[0..tabs.len], 0..) |r, i| {
                try std.testing.expect(r.x >= layout.panel.x and r.x + r.w <= layout.panel.x + layout.panel.w);
                try std.testing.expect(r.y + r.h < layout.paper_area.y);
                try std.testing.expect(r.w >= 80 and r.h >= 34);
                for (layout.tabs[0..i]) |prior| try std.testing.expect(prior.x + prior.w < r.x or prior.y + prior.h < r.y);
            }
        }
    }
}

pub fn selectBox(c: Canvas, x: f32, y: f32, w: f32, label: Text, action: hud.Action, open: bool) !void {
    const hot = c.area(x, y, w, 30, action);
    try c.box(x, y, w, 30, 4, teal);
    try c.box(x + 1, y + 1, w - 2, 28, 3, if (hot or open) 0xe6d6b2 else paper);
    try c.text(x + 8, y + 9, label, @min(11.5, (w - 28) / @max(1, c.bodyWidth(label, 1))), teal);
    const tip = x + w - 10;
    try c.quad(.{ tip - 5, y + 12 }, .{ tip, y + 16 }, .{ tip, y + 19 }, .{ tip - 5, y + 15 }, teal);
    try c.quad(.{ tip, y + 16 }, .{ tip + 5, y + 12 }, .{ tip + 5, y + 15 }, .{ tip, y + 19 }, teal);
}
