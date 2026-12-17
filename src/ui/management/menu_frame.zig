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
pub const width = 620;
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

/// All tabs are targets in the same place on every page. Use two
/// permanent rows at the title instead of an automatically scrolled strip.
fn tabRect(i: usize, count: usize) [4]f32 {
    const layout = @import("tab_layout.zig");
    return switch (count) {
        6 => layout.tabs6[i],
        7 => layout.tabs7[i],
        10 => layout.tabs10[i],
        else => unreachable,
    };
}

pub fn begin(c: Canvas, active: Tab, allow_sandbox: bool, close: hud.Action) !Body {
    const ui = c.ui;
    const nav = &ui.menu_nav;
    const tabs: []const Tab = if (ui.at_title) &title_tabs else if (allow_sandbox) &game_tabs else &reserve_tabs;
    const top: f32 = if (ui.at_title) 106 else 68;
    const h = top + height + 78;
    const x = @round((c.width - 684) / 2);
    const y = @round((c.height - h) / 2);
    if (!ui.at_title) try c.shade(0, 0, c.width, c.height, 0, 0x071811, 0.58);
    _ = c.area(0, 0, c.width, c.height, .block);
    try c.shade(x + 3, y + 6, 684, h, 10, 0x04140c, 0.36);
    try c.box(x, y, 684, h, 9, 0xcda966);
    try c.box(x + 1, y + 1, 682, h - 2, 8, 0x183e35);
    if (nav.tab != active) {
        nav.* = .{ .tab = active };
        ui.scroll = 0;
    }
    const left = x + 32;
    for (tabs, 0..) |tab, i| {
        const r = tabRect(i, tabs.len);
        const tx = left + r[0];
        const ty = y + 16 + r[1];
        const hot = c.area(tx, ty, r[2], r[3], tabAction(tab));
        const selected = active == tab;
        try c.box(tx, ty, r[2], r[3], 5, if (selected) 0xf6d591 else if (hot) 0x477864 else 0x285347);
        try c.centered(tx, ty + 11, r[2], tabTitle(tab), 10.5, if (selected) 0x102f28 else 0xfff5dd);
    }
    try c.box(x + 12, y + top - 6, 660, height + 24, 6, 0xf7eed9);
    _ = c.area(x + 12, y + top - 6, 660, height + 24, .block);
    try c.button(x + 12, y + h - 47, 660, 35, if (ui.at_title or ui.at_desk) "Back" else "Resume", close, false);
    return .{ .x = left, .y = y + top + 6 };
}

test "all menu tabs fit without paging or overlapping" {
    for ([_][]const Tab{ &title_tabs, &game_tabs, &reserve_tabs }) |tabs| {
        for (tabs, 0..) |_, i| {
            const r = tabRect(i, tabs.len);
            try std.testing.expect(r[0] >= 0 and r[0] + r[2] <= width);
            try std.testing.expect(r[1] >= 0 and r[1] + r[3] <= 71);
            for (0..i) |j| {
                const prior = tabRect(j, tabs.len);
                try std.testing.expect(prior[0] + prior[2] < r[0] or prior[1] + prior[3] < r[1]);
            }
        }
    }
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
