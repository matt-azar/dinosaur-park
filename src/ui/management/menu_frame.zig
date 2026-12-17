//! Shared frame for the title's tabbed dialog and the in-park pause menu.
//! Coordinates in Body are the usable area inside the tab's paper.
const std = @import("std");
const hud = @import("../hud/hud.zig");
const font = @import("../font.zig");
const Canvas = hud.Canvas;
const Text = []const u8;
pub const teal = 0x1e4a48;
pub const paper = 0xf3e7cb;
pub const ink = 0x2b231d;
pub const dim = 0x594e42;
pub const sand = 0xd8c49a;
pub const ochre = 0xc68a2e;
pub const width = 620;
pub const height = 450;

pub const Tab = enum { game, load, exercises, missions, graphics, settings, sound, controls, sandbox, achievements, credits, developer };
pub const Choice = enum { autosave, quality, view_range, model_detail, shadow, clutter, surface, glow, night, msaa, render_scale, scale, dist_unit, height_unit, stats, labels, minimap, mute, music, manager_voice, guest_remarks, licenses };
pub const Action = union(enum) { left, right, open: Choice, cancel, confirm_quit };

pub const Navigation = struct {
    tab: ?Tab = null,
    first: usize = 0,
    popup: ?Choice = null,
    quitting: bool = false,

    pub fn act(self: *Navigation, a: Action) void {
        self.popup = if (a == .open) a.open else null;
        self.quitting = a == .confirm_quit;
        switch (a) {
            .left => self.first -|= 1,
            .right => self.first += 1,
            else => {},
        }
    }

    pub fn cancel(self: *Navigation) bool {
        const was_open = self.popup != null or self.quitting;
        self.act(.cancel);
        return was_open;
    }
};

fn f(n: anytype) f32 {
    return @floatFromInt(n);
}

pub const Body = struct {
    x: f32,
    y: f32,

    pub fn inside(b: Body, top: f32, h: f32) bool {
        return top >= b.y and top + h <= b.y + height;
    }

    pub fn scroll(b: Body, c: Canvas, total: usize, visible: usize) !usize {
        return c.scrollbar(b.x + width - 12, b.y, height, visible, total);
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

fn arrow(c: Canvas, x: f32, y: f32, right: bool, enabled: bool) !void {
    const hot = enabled and c.area(x - 2, y, 16, 30, .{ .menu_action = if (right) .right else .left });
    try c.box(x, y + 9, 12, 12, 6, if (hot) teal else 0xfff7e6);
    const d: f32 = if (right) 1 else -1;
    const rgb: u32 = if (hot) paper else if (enabled) ink else 0xac9f8a;
    try c.quad(.{ x + 6 - 2 * d, y + 11 }, .{ x + 6, y + 11 }, .{ x + 6 + 3 * d, y + 15 }, .{ x + 6, y + 15 }, rgb);
    try c.quad(.{ x + 6 - 2 * d, y + 19 }, .{ x + 6, y + 19 }, .{ x + 6 + 3 * d, y + 15 }, .{ x + 6, y + 15 }, rgb);
}

pub fn begin(c: Canvas, active: Tab, allow_sandbox: bool, close: hud.Action) !Body {
    const ui = c.ui;
    const nav = &ui.menu_nav;
    const tabs: []const Tab = if (ui.at_title) &title_tabs else if (allow_sandbox) &game_tabs else &reserve_tabs;
    const x = @round(@min(c.width - 662, c.width * @as(f32, if (ui.at_title) 0.65 else 0.5) - 328));
    const y = @round((c.height - 592) / 2);
    if (!ui.at_title) try c.shade(0, 0, c.width, c.height, 0, 0, 0.45);
    _ = c.area(0, 0, c.width, c.height, .block);
    try c.plate(x, y, 656, 592);
    const label = "Dinosaur Park";
    try c.title(x + 328 - font.measure(label, 17, .heading) / 2, y + 14, label, 17, teal);
    if (nav.tab != active) {
        nav.* = .{ .tab = active };
        if (ui.at_title) nav.first = switch (active) {
            .missions => 2,
            .credits, .developer => 3,
            else => 0,
        };
        ui.scroll = 0;
    }
    var left = x + 16;
    var end = @min(nav.first, tabs.len - 1);
    while (end < tabs.len) : (end += 1) {
        const tab = tabs[end];
        const title = tabTitle(tab);
        const w = @round(c.bodyWidth(title, 10)) + 18;
        if (left + w > x + 616 and ui.at_title) break;
        const hot = c.area(left, y + 46, w, 30, tabAction(tab));
        try c.box(left, y + 46, w, 30, 4, if (active == tab) teal else 0xbca574);
        if (active != tab) try c.box(left + 1, y + 47, w - 2, 28, 3, if (hot) paper else 0xe9dcc0);
        try c.centered(left, y + 56, w, title, 10, if (active == tab) paper else teal);
        left += w;
    }
    if (ui.at_title) {
        try arrow(c, x + 618, y + 46, false, nav.first != 0);
        try arrow(c, x + 634, y + 46, true, end < tabs.len);
    }
    try c.box(x + 8, y + 76, 640, 470, 4, sand);
    try c.box(x + 9, y + 77, 638, 468, 3, paper);
    _ = c.area(x + 8, y + 76, 640, 470, .block);
    try c.button(x + 8, y + 554, 640, 30, if (ui.at_title or ui.at_desk) "Back" else "Resume", close, true);
    return .{ .x = x + 18, .y = y + 86 };
}

pub fn selectBox(c: Canvas, x: f32, y: f32, w: f32, label: Text, action: hud.Action, open: bool) !void {
    const hot = c.area(x, y, w, 30, action);
    try c.box(x, y, w, 30, 4, teal);
    try c.box(x + 1, y + 1, w - 2, 28, 3, if (hot or open) 0xe6d6b2 else paper);
    try c.text(x + 8, y + 10, label, @min(10, (w - 28) / @max(1, c.bodyWidth(label, 1))), teal);
    const tip = x + w - 10;
    try c.quad(.{ tip - 5, y + 12 }, .{ tip, y + 16 }, .{ tip, y + 19 }, .{ tip - 5, y + 15 }, teal);
    try c.quad(.{ tip, y + 16 }, .{ tip + 5, y + 12 }, .{ tip + 5, y + 15 }, .{ tip, y + 19 }, teal);
}
