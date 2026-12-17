//! Pause the park while the player reviews controls or changes settings.
//! Every page uses the HUD's own button hit regions and logical pixel scale.
const std = @import("std");
const prefs = @import("preferences.zig");
const bindings = @import("bindings.zig");
const web = @import("../web/edition.zig").browser;

const teal = 0x1e4a48;
const ink = 0x2b231d;
const sand = 0xd8c49a;
const umber = 0x754817;
const width = 620;
const height = 520;
const inset = 28;
const inner = width - 2 * inset;
pub const page_size = 8;

const Sim = @import("../simulation.zig").Simulation;

pub fn draw(c: anytype, world: ?*const Sim) !void {
    const at_title = c.ui.at_title;
    var page = c.ui.menu orelse return;
    if (at_title and page == .game) page = .graphics;
    if (c.ui.browser.mode != .closed) return @import("browser.zig").draw(c);
    const x = @round((c.width - width) / 2) + inset;
    const y = @round((c.height - height) / 2);
    try c.plate(x - inset, y, width, height);
    try c.picture(x - 4, y + 10, 58, "dino_triceratops");
    try c.title(x + 64, y + 25, if (at_title) "Settings" else "Park paused", 23, teal);
    try c.button(x + inner - 126, y + 20, 126, 38, if (at_title) "Back" else "Resume", .close, true);

    const allow = if (world) |s| s.catalog != null and (s.progress.mode == .park or s.progress.mode == .sandbox) and s.scenario.id == .none else false;
    if (page == .sandbox and !allow) page = if (at_title) .graphics else .game;
    const tabs = [_]@import("hud.zig").Page{ .game, .graphics, .settings, .sound, .controls, .sandbox };
    const labels = [_][]const u8{ "Game", "Graphics", "Interface", "Sound", "Controls", "Sandbox" };
    const first: usize = @intFromBool(at_title);
    const last: usize = if (allow) tabs.len else tabs.len - 1;
    const step = (inner + 6) / @as(f32, @floatFromInt(last - first));
    for (tabs[first..last], labels[first..last], 0..) |tag, label, i| {
        const pos = x + @as(f32, @floatFromInt(i)) * step;
        try c.button(pos, y + 74, step - 6, 36, label, .{ .page = tag }, page == tag);
    }
    switch (page) {
        .game => try game(c, x, y),
        .sandbox => try sandbox(c, world.?, x, y),
        .graphics => try graphics(c, x, y),
        .settings => try settings(c, x, y),
        .controls => try controls(c, x, y),
        .sound => try sound(c, x, y),
    }
}

fn game(c: anytype, x: f32, y: f32) !void {
    const level = &c.ui.challenge;
    if (level.id.mission() or level.editing) {
        try c.title(x, y + 143, level.id.definition().title, 21, teal);
        try c.text(x, y + 184, if (level.editing) "Designs are saved separately in Developer tools." else "Missions use timed runs. Retrying starts at the beginning.", 14, ink);
        if (level.editing) {
            try c.button(x, y + 226, 220, 40, "Save island", .{ .editor = .save }, true);
            try c.button(x + 236, y + 226, 220, 40, "Save and play", .{ .editor = .save_play }, false);
        } else {
            try c.button(x, y + 226, 220, 40, "Retry", .{ .challenge = .retry }, true);
            try c.button(x + 236, y + 226, 220, 40, "Try another", .{ .challenge = .choose }, false);
        }
        try c.button(x, y + 463, 275, 36, if (level.editing) "Developer tools" else "Return to title", if (level.editing) .{ .editor = .exit } else .to_title, false);
        if (!web) try c.button(x + 290, y + 463, 274, 36, "Quit game", .quit, false);
        return;
    }
    try c.button(x, y + 132, 180, 40, "Save", .{ .file = .save }, true);
    try c.button(x + 192, y + 132, 180, 40, "Save as", .{ .file = .save_as }, false);
    try c.button(x + 384, y + 132, 180, 40, "Load", .{ .file = .open }, false);
    const b = &c.ui.browser;
    if (b.current == 0) {
        try c.title(x, y + 200, "Getting around", 17, teal);
    } else {
        const title = b.title[0..b.title_len];
        const width_px = @import("font.zig").measure(title, 15, .sans);
        try c.text(x, y + 201, "Saving to", 14, umber);
        try c.text(x + 112, y + 200, title, @min(15, 15 * 450 / @max(1, width_px)), teal);
    }
    var keybuf: [60]u8 = undefined;
    const quick = try std.fmt.bufPrint(&keybuf, "{s} / {s}", .{ c.ui.settings.label(.quick_save), c.ui.settings.label(.quick_load) });
    const rows = [_][2][]const u8{
        .{ "Left click", "Select an object" },
        .{ "Left drag", "Pan across the park" },
        .{ "Right drag", "Orbit the camera" },
        .{ "Scroll wheel", "Zoom in or out" },
        .{ "Right click", "Apply the selected tool" },
        .{ "Esc", "Go back or open this menu" },
        .{ quick, "Quick save / quick load" },
    };
    for (rows, 0..) |row, i| {
        const top = y + 239 + @as(f32, @floatFromInt(i)) * 28;
        if (i != 0) try c.rect(x, top - 7, inner, 1, sand);
        try c.text(x + 4, top, row[0], 13, teal);
        try c.text(x + 196, top, row[1], 13, ink);
    }
    if (level.id != .none) try c.button(x + inner - 138, y + 426, 138, 28, "Retry", .{ .challenge = .retry }, false) else try c.button(x + inner - 138, y + 426, 138, 28, "Achievements", .{ .challenge = .{ .browse = .achievements } }, false);
    if (c.ui.seed) |seed| {
        var buf: [32]u8 = undefined;
        try c.rect(x, y + 428, inner, 1, sand);
        try c.text(x + 4, y + 435, "Island seed", 12, teal);
        try c.text(x + 196, y + 435, try std.fmt.bufPrint(&buf, "{d}", .{seed}), 12, ink);
    }
    try c.button(x, y + 463, 180, 36, "Quick save", .quicksave, true);
    try c.button(x + 192, y + 463, 180, 36, "Return to title", .to_title, false);
    if (!web) try c.button(x + 384, y + 463, 180, 36, "Quit game", .quit, false);
}

fn graphicsRow(c: anytype, x: f32, y: f32, title: []const u8, comptime field: []const u8, active: u8, labels: []const []const u8) !void {
    try c.text(x, y + 8, title, 12, ink);
    const stride = 408 / @as(f32, @floatFromInt(labels.len));
    for (labels, 0..) |label, i| {
        const left = x + 164 + stride * @as(f32, @floatFromInt(i));
        const action = @unionInit(@import("hud.zig").Action, field, @as(u8, @intCast(i)));
        try c.button(left, y, stride - 8, 28, label, action, active == i);
    }
}

fn graphics(c: anytype, x: f32, y: f32) !void {
    const p = &c.ui.settings;
    try c.title(x, y + 135, if (p.custom) "Custom" else "Quality", 16, teal);
    for (prefs.presets, 0..) |name, i| {
        const left = x + 164 + 102 * @as(f32, @floatFromInt(i));
        try c.button(left, y + 126, 94, 34, name, .{ .quality = @intCast(i) }, !p.custom and p.quality == i);
    }
    try c.rect(x, y + 169, inner, 1, sand);
    try graphicsRow(c, x, y + 178, "Render scale", "render_scale", p.render_scale, &.{ "50%", "75%", "100%", "125%" });
    try graphicsRow(c, x, y + 213, "Antialiasing", "msaa", p.msaa, &.{ "Off", "2x", "4x" });
    try graphicsRow(c, x, y + 248, "Model detail", "model_detail", p.quality, &prefs.presets);
    try graphicsRow(c, x, y + 283, "Shadows", "shadow", p.shadow, &.{ "Off", "Medium", "High", "Ultra" });
    try graphicsRow(c, x, y + 318, "Ground cover", "clutter", p.clutter, &.{ "Off", "Low", "High", "Very high" });
    try graphicsRow(c, x, y + 353, "View distance", "view_range", p.view_range, &.{ "Short", "Medium", "Far", "Very far" });
    try graphicsRow(c, x, y + 388, "Grass and water", "surface", p.surface, &prefs.presets);
    try graphicsRow(c, x, y + 423, "Night light", "night", p.night, &.{ "Dark", "Moonlit", "Bright", "Very bright" });
    try c.rect(x, y + 460, inner, 1, sand);
    try c.text(x, y + 479, "Glow", 12, ink);
    try c.button(x + 164, y + 470, 94, 30, if (p.glow) "On" else "Off", .glow, p.glow);
    try c.text(x + 306, y + 479, "Show frame rate", 12, ink);
    try c.button(x + 470, y + 470, 94, 30, if (p.stats) "On" else "Off", .stats, p.stats);
}

fn settings(c: anytype, x: f32, y: f32) !void {
    const p = &c.ui.settings;
    try c.title(x, y + 142, "Interface size", 17, teal);
    const Scale = struct { value: f32, label: []const u8 };
    const choices = [_]Scale{
        .{ .value = 0.85, .label = "85%" },
        .{ .value = 1, .label = "100%" },
        .{ .value = 1.15, .label = "115%" },
        .{ .value = 1.3, .label = "130%" },
    };
    for (choices, 0..) |choice, i| {
        const left = x + 144 * @as(f32, @floatFromInt(i));
        try c.button(left, y + 181, 132, 38, choice.label, .{ .scale = choice.value }, choice.value == p.scale);
    }
    for ([_]f32{ 240, 300, 360, 420 }) |offset| try c.rect(x, y + offset, inner, 1, sand);
    try c.text(x, y + 264, "Show minimap", 14, ink);
    try c.button(x + 432, y + 252, 132, 38, if (p.minimap) "On" else "Off", .minimap, p.minimap);
    try c.text(x, y + 324, "Show dock labels", 14, ink);
    try c.button(x + 432, y + 312, 132, 38, if (p.labels) "On" else "Off", .labels, p.labels);
    try c.text(x, y + 384, "Autosave", 14, ink);
    try c.button(x + 432, y + 372, 132, 38, if (p.autosave) "On" else "Off", .autosave, p.autosave);
    try c.text(x, y + 446, "Distances", 13, ink);
    for ([_]prefs.Distance{ .meters, .yards, .feet }, [_][]const u8{ "m", "yd", "ft" }, 0..) |u, text, i| try c.button(x + 92 + @as(f32, @floatFromInt(i)) * 52, y + 434, 48, 36, text, .{ .dist_unit = u }, u == p.dist_unit);
    try c.text(x + 310, y + 446, "Elevations", 13, ink);
    for ([_]prefs.Height{ .meters, .feet }, [_][]const u8{ "m", "ft" }, 0..) |u, text, i| try c.button(x + 434 + @as(f32, @floatFromInt(i)) * 67, y + 434, 63, 36, text, .{ .height_unit = u }, u == p.height_unit);
}

fn controls(c: anytype, x: f32, y: f32) !void {
    const group = c.ui.control_group;
    const labels = [_][]const u8{ "Park view", "Walking", "Driving", "Helicopter", "Reserve", "Missions" };
    for (std.enums.values(bindings.Section), labels, 0..) |section, label, i| {
        try c.button(x + 95 * @as(f32, @floatFromInt(i)), y + 120, 89, 29, label, .{ .control_group = section }, group == section);
    }
    const shortcuts = &c.ui.settings.shortcuts;
    var rows: [bindings.ids.len]bindings.Id = undefined;
    var count: usize = 0;
    for (bindings.ids) |id| if (group.shows(id)) {
        rows[count] = id;
        count += 1;
    };
    c.ui.max_scroll = count -| page_size;
    const first = @min(c.ui.scroll, c.ui.max_scroll.?);
    const end = @min(first + page_size, count);
    const status = if (c.ui.rebinding != null) "Press a key to assign it. Esc cancels." else switch (group) {
        .park_view => "Left click inspects. Right click builds. Middle drag turns. Esc goes back.",
        .walking => "Move the mouse to look around. Pick a reply with 1 to 9.",
        .driving => "Drive up to the job. Use the mouse to look around.",
        .helicopter => "Move the mouse to look around. Hold left click to fire when armed.",
        .reserve => "Right click to aim or build. Left click to use a tool. Wheel to switch tools.",
        .missions => "Use the reserve keys on foot. Walk mode stays on in a mission.",
    };
    try c.text(x, y + 157, status, 11, if (c.ui.rebinding != null) umber else teal);
    for (rows[first..end], first..) |id, index| {
        const top = y + 178 + 34 * @as(f32, @floatFromInt(index - first));
        const waiting = c.ui.rebinding == id;
        const changed = shortcuts.changed(id);
        const clash = shortcuts.clash(id);
        const title = bindings.catalog.get(id).title;
        if (index != first) try c.rect(x, top - 3, 300, 1, sand);
        try c.text(x + 4, top + @as(f32, if (clash == null) 8 else 0), title, 13, if (waiting) umber else if (changed) teal else ink);
        if (clash) |other| {
            var buf: [80]u8 = undefined;
            const message = try std.fmt.bufPrint(&buf, "Also assigned to {s}", .{bindings.catalog.get(other).title});
            try c.text(x + 4, top + 16, message, 10, 0xa8432f);
        }
        var key: [56]u8 = undefined;
        try c.button(x + 312, top, 172, 29, if (waiting) "Press a key" else shortcuts.names(id, &key), .{ .rebind = id }, waiting);
        if (changed) try c.button(x + 490, top, 74, 29, "Reset", .{ .reset_key = id }, false);
    }
    var buffer: [48]u8 = undefined;
    const range = try std.fmt.bufPrint(&buffer, "{d} - {d} of {d}", .{ first + 1, end, count });
    if (first != 0) try c.button(x, y + 456, 102, 36, "Previous", .{ .scroll = -page_size }, false);
    try c.centered(x + 106, y + 468, 142, range, 12, ink);
    if (end < count) try c.button(x + 252, y + 456, 102, 36, "Next", .{ .scroll = page_size }, false);
    try c.button(x + 392, y + 456, 172, 36, "Reset all keys", .reset, false);
}

fn sound(c: anytype, x: f32, y: f32) !void {
    const p = c.ui.settings.audio;
    const hud = @import("hud.zig");
    const labels = [_][]const u8{ "Master volume", "Animals, engines and steps", "Ambience", "Interface", "Music", "Voices" };
    const names = [_][]const u8{ "Sound", "Background music", "Adviser voices", "Guest remarks" };
    inline for (.{ .mute, .music, .manager_voice, .guest_remarks }, 0..) |item, i| {
        if (web and i >= 2) continue;
        const enabled = if (i == 0) !p.mute else @field(p, @tagName(item));
        const left = x + (i % 2) * 290;
        const top = y + 127 + (i / 2) * 39;
        try c.text(left, top + 9, names[i], 13, ink);
        try c.button(left + 190, top, 84, 31, if (enabled) "On" else if (i == 0) "Muted" else "Off", .{ .sound = item }, enabled);
    }
    inline for (std.enums.values(hud.Level), 0..) |tag, i| {
        if (web and tag == .speech) continue;
        const value = @field(p, "vol_" ++ @tagName(tag));
        const top = y + @as(f32, if (web) 179 else 216) + i * 41;
        try c.text(x, top + 9, labels[i], 13, ink);
        try c.button(x + 259, top, 31, 30, "-", .{ .volume = .{ .which = tag, .value = value -| 5 } }, false);
        const start = x + 302;
        try c.box(start, top + 11, 153, 8, 4, sand);
        const pos = @as(f32, @floatFromInt(value)) * 1.53;
        if (value > 0) try c.box(start, top + 11, pos, 8, 4, teal);
        try c.box(start + pos - 6, top + 5, 12, 20, 5, umber);
        for (0..21) |j| _ = c.area(start - 3.825 + @as(f32, @floatFromInt(j)) * 7.65, top, 7.65, 30, .{ .volume = .{ .which = tag, .value = @intCast(j * 5) } });
        try c.button(x + 467, top, 31, 30, "+", .{ .volume = .{ .which = tag, .value = @min(100, value + 5) } }, false);
        var buf: [8]u8 = undefined;
        try c.centered(x + 500, top + 9, 64, try std.fmt.bufPrint(&buf, "{d}%", .{value}), 13, teal);
    }
    if (web) {
        try c.centered(x, y + 414, inner, "Move closer to hear animals and vehicles. Walk to hear more of the park.", 12, teal);
        try c.centered(x, y + 441, inner, "Conversations appear as text. Voices are in the desktop version only.", 12, teal);
    } else try c.centered(x, y + 475, inner, "Move closer to hear individual animals, vehicles and conversations.", 12, teal);
}

fn sandbox(c: anytype, w: *const Sim, x: f32, y: f32) !void {
    const print = std.fmt.bufPrint;
    var buf: [96]u8 = undefined;
    if (w.progress.mode == .park) {
        try c.title(x, y + 148, "Try this park in Sandbox", 20, teal);
        try c.text(x, y + 192, "Keep your current park and open a separate copy of the island.", 14, ink);
        try c.text(x, y + 220, "The copy keeps your guests, buildings, animals and accounts.", 14, ink);
        try c.text(x, y + 248, "All development and species are available, with grants and Moby.", 14, ink);
        try c.rect(x, y + 293, inner, 1, sand);
        try c.text(x, y + 320, "Continue research, the story and achievements in the original park.", 14, umber);
        try c.text(x, y + 347, "Choose Load to return to it at any time.", 14, umber);
        try c.button(x, y + 399, 270, 42, "Save and open sandbox copy", .sandbox_copy, true);
        return;
    }
    try c.title(x, y + 143, "Grants", 19, teal);
    try c.text(x + 152, y + 147, try print(&buf, "Cash   \u{24}{d}", .{w.economy.?.cash}), 15, ink);
    try c.text(x, y + 180, "Grants have their own line in Finances and don’t count as profit.", 14, ink);
    for ([_]u32{ 10000, 100000, 1000000 }, [_][]const u8{ "+$10,000", "+$100,000", "+$1,000,000" }, 0..) |amount, label, i| {
        try c.button(x + 192 * @as(f32, @floatFromInt(i)), y + 212, 180, 39, label, .{ .grant = amount }, false);
    }
    try c.rect(x, y + 276, inner, 1, sand);
    try c.title(x, y + 298, "Park development", 18, teal);
    try c.text(x, y + 332, "Every project and dinosaur species is unlocked in Sandbox.", 14, ink);
    try c.text(x, y + 361, "This park is excluded from achievements and the story.", 14, umber);
    if (w.story.moby.active()) {
        try c.text(x, y + 418, "Moby is already on the island.", 15, teal);
    } else {
        try c.button(x, y + 405, 180, 40, "Release Moby", .{ .story = .summon }, false);
        try c.text(x + 195, y + 417, "The white rex can damage exhibits.", 13, umber);
    }
}
