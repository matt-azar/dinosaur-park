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
const font = @import("../font.zig");
const Rect = clay.Rect;
pub const height = 450;

pub const Tab = enum { game, load, exercises, missions, graphics, settings, sound, controls, sandbox, achievements, credits, developer };
pub const Choice = enum { autosave, quality, view_range, model_detail, shadow, clutter, surface, water, effects, glow, night, msaa, render_scale, scale, dist_unit, height_unit, stats, labels, minimap, mute, music, manager_voice, guest_remarks, licenses };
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

    pub fn scrollIn(b: Body, c: Canvas, h: f32, total: usize, visible: usize) !usize {
        return c.scrollbar(b.x + b.w - 12, b.y, h, visible, total);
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

/// 0.3.1's pause menu (menu.gd): a Plate holding a centered Fraunces
/// title, a 640 by 500 TabContainer and a solid Resume button. Tabs are
/// as wide as their captions. A row that runs out of room wraps, so the
/// title's longer list stays reachable.
const Layout = struct {
    panel: Rect,
    paper_area: Rect,
    content: Rect,
    close: Rect,
    title_top: f32,
    tabs: [title_tabs.len]Rect = undefined,

    const tab_height: f32 = 30;

    fn init(screen: Rect, tabs: []const Tab, at_title: bool) Layout {
        var widths: [title_tabs.len]f32 = undefined;
        var rows: f32 = 1;
        var run: f32 = 0;
        for (tabs, 0..) |t, i| {
            widths[i] = Canvas.labelWidth(tabTitle(t), Canvas.button_size) + 18;
            if (run + widths[i] > 640 - 16 and run > 0) {
                rows += 1;
                run = 0;
            }
            run += widths[i];
        }
        const extra = (rows - 1) * tab_height;
        const w: f32 = 656;
        const h: f32 = 593 + extra;
        const left: f32 = if (at_title) @min(@round(screen.w * 0.3), @max(0, screen.w - w)) else 0;
        const panel = Rect{
            .x = std.math.clamp(@floor(left + (screen.w - left - w) / 2), 0, @max(0, screen.w - w)),
            .y = std.math.clamp(@floor((screen.h - h) / 2), 0, @max(0, screen.h - h)),
            .w = w,
            .h = h,
        };
        const sheet = Rect{ .x = panel.x + 8, .y = panel.y + 47, .w = 640, .h = 500 + extra };
        var result: Layout = .{
            .panel = panel,
            .paper_area = sheet,
            .content = .{ .x = sheet.x + 10, .y = sheet.y + rows * tab_height + 10, .w = 620, .h = height },
            .close = .{ .x = sheet.x, .y = sheet.y + sheet.h + 8, .w = 640, .h = 30 },
            .title_top = panel.y + 15,
        };
        var x = sheet.x + 8;
        var y = sheet.y;
        for (widths[0..tabs.len], 0..) |tw, i| {
            if (x + tw > sheet.x + 640 - 8 and x > sheet.x + 8) {
                x = sheet.x + 8;
                y += tab_height;
            }
            result.tabs[i] = .{ .x = x, .y = y, .w = tw, .h = tab_height };
            x += tw;
        }
        return result;
    }
};

pub fn begin(c: Canvas, active: Tab, allow_sandbox: bool, close: hud.Action) !Body {
    const ui = c.ui;
    const nav = &ui.menu_nav;
    const tabs: []const Tab = if (ui.at_title) &title_tabs else if (allow_sandbox) &game_tabs else &reserve_tabs;
    const layout = Layout.init(.{ .w = c.width, .h = c.height }, tabs, ui.at_title);
    const p = layout.panel;
    if (!ui.at_title) try c.shade(0, 0, c.width, c.height, 0, 0x000000, 0.45);
    _ = c.area(0, 0, c.width, c.height, .block);
    try c.plate(p.x, p.y, p.w, p.h);
    const name = "Dinosaur Park";
    const size = 24.0 * 34.0 / 48.0;
    try c.title(p.x + (p.w - font.measure(name, size, .heading)) / 2, layout.title_top, name, size, teal);
    if (nav.tab != active) {
        nav.* = .{ .tab = active };
        ui.scroll = 0;
    }
    const sheet = layout.paper_area;
    try c.box(sheet.x, sheet.y, sheet.w, sheet.h, 3, sand);
    try c.box(sheet.x + 1, sheet.y + 1, sheet.w - 2, sheet.h - 2, 2, paper);
    for (tabs, layout.tabs[0..tabs.len]) |tab, r| {
        const hot = c.area(r.x, r.y, r.w, r.h, tabAction(tab));
        const selected = active == tab;
        // 0.3.1 tabs: solid teal when selected, muted plaster otherwise.
        try c.box(r.x, r.y, r.w, r.h, 3, if (selected) teal else 0xb9a77a);
        if (!selected) try c.box(r.x + 1, r.y + 1, r.w - 2, r.h - 2, 2, if (hot) 0xe6d6b2 else 0xe9dcc0);
        try c.buttonLabel(r.x, r.y, r.w, r.h, tabTitle(tab), if (selected) paper else teal);
    }
    const back = layout.close;
    try c.control(back, if (ui.at_title or ui.at_desk) "Back" else "Resume", close, true);
    return .{ .x = layout.content.x, .y = layout.content.y, .w = layout.content.w };
}

test "every menu tab stays visible, in order and clear of the paper at every scale" {
    for ([_][]const Tab{ &title_tabs, &game_tabs, &reserve_tabs }) |tabs| {
        for ([_]f32{ 716, 1070, 1440, 2560 }) |w| {
            const screen = Rect{ .w = w, .h = if (tabs.len == 10) 660 else 622 };
            const layout = Layout.init(screen, tabs, tabs.len == title_tabs.len);
            try std.testing.expect(layout.panel.x >= 0 and layout.panel.y >= 0 and layout.panel.x + layout.panel.w <= screen.w);
            try std.testing.expect(layout.content.w >= 620 and layout.content.h == height);
            try std.testing.expect(layout.close.y + layout.close.h <= screen.h);
            for (layout.tabs[0..tabs.len], 0..) |r, i| {
                try std.testing.expect(r.x >= layout.panel.x and r.x + r.w <= layout.panel.x + layout.panel.w);
                try std.testing.expect(r.y + r.h <= layout.content.y);
                try std.testing.expect(r.w >= 40 and r.h >= 30);
                for (layout.tabs[0..i]) |prior| try std.testing.expect(prior.x + prior.w <= r.x or prior.y + prior.h <= r.y);
            }
        }
    }
}

pub fn selectBox(c: Canvas, x: f32, y: f32, w: f32, label: Text, action: hud.Action, open: bool) !void {
    const hot = c.area(x, y, w, 30, action);
    // 0.3.1's OptionButton: the Button theme with an arrow at the right.
    try c.box(x, y, w, 30, 3, teal);
    try c.box(x + 1, y + 1, w - 2, 28, 2, if (hot or open) 0xe6d6b2 else paper);
    try c.line(x + 9, y + (30 - Canvas.button_size) / 2, w - 28, label, Canvas.button_size, teal);
    const tip = x + w - 10;
    try c.quad(.{ tip - 5, y + 12 }, .{ tip, y + 16 }, .{ tip, y + 19 }, .{ tip - 5, y + 15 }, teal);
    try c.quad(.{ tip, y + 16 }, .{ tip + 5, y + 12 }, .{ tip + 5, y + 15 }, .{ tip, y + 19 }, teal);
}
