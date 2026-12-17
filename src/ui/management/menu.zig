//! The in-park and title settings share the same tab strip and the same
//! controls. Opening an option list takes input until it is dismissed.
const std = @import("std");
const prefs = @import("preferences.zig");
const bindings = @import("../bindings.zig");
const web = @import("../../web/edition.zig").browser;
const hud = @import("../hud/hud.zig");
const frame = @import("menu_frame.zig");
const Canvas = hud.Canvas;
const Choice = frame.Choice;
const teal = frame.teal;
const ink = frame.ink;
const dim = frame.dim;
const paper = frame.paper;
const sand = frame.sand;
const Text = []const u8;
const print = std.fmt.bufPrint;
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
pub const page_size = 10;

fn f(n: anytype) f32 {
    return @floatFromInt(n);
}

pub fn draw(c: Canvas, world: ?*const Sim) !void {
    const ui = c.ui;
    var page = ui.menu orelse return;
    if (ui.at_title and ui.browser.mode != .closed) return @import("browser.zig").draw(c);
    if (ui.at_title and page == .game) page = .graphics;
    const allow = if (world) |s| s.catalog != null and (s.progress.mode == .park or s.progress.mode == .sandbox) and s.scenario.id == .none else false;
    if (page == .sandbox and !allow) page = if (ui.at_title) .graphics else .game;
    const tab: frame.Tab = switch (page) {
        inline else => |tag| @field(frame.Tab, @tagName(tag)),
    };
    const body = try frame.begin(c, tab, allow, .close);
    var options = Options{ .c = c, .x = body.x, .y = body.y };
    switch (page) {
        .game => try game(&options),
        .sandbox => try sandbox(c, world.?, body.x, body.y),
        .graphics => try graphics(&options),
        .settings => try settings(&options),
        .controls => try controls(c, body),
        .sound => try sound(&options),
    }
    try options.popup();
    if (ui.browser.mode != .closed) try @import("browser.zig").draw(c);
}

const toggles = &[_]Text{ "Off", "On" };
const scales = [_]f32{ 0.85, 1, 1.15, 1.3 };

const Options = struct {
    c: Canvas,
    x: f32,
    y: f32,
    open: ?struct { x: f32, y: f32, w: f32, key: Choice, names: []const Text, selected: usize } = null,

    fn row(o: *Options, label: Text, key: Choice, names: []const Text, selected: usize) !void {
        const c = o.c;
        var w: f32 = 53;
        for (names) |s| w = @max(w, @ceil(c.bodyWidth(s, 10)) + 36);
        const x = o.x + frame.width - w;
        const y = o.y;
        const open = c.ui.menu_nav.popup == key;
        try c.text(o.x, y + 10, label, 10, ink);
        try frame.selectBox(c, x, y, w, names[selected], .{ .menu_action = .{ .open = key } }, open);
        if (open) o.open = .{ .x = x, .y = y, .w = w, .key = key, .names = names, .selected = selected };
        o.y += 38;
    }

    fn toggle(o: *Options, label: Text, key: Choice, enabled: bool) !void {
        try o.row(label, key, toggles, @intFromBool(enabled));
    }

    fn popup(o: *Options) !void {
        const p = o.open orelse return;
        const c = o.c;
        const h = f(p.names.len) * 30 + 2;
        const top = if (p.y + 30 + h > c.height) p.y - h else p.y + 30;
        _ = c.area(0, 0, c.width, c.height, .{ .menu_action = .cancel });
        try c.box(p.x, top, p.w, h, 4, teal);
        try c.box(p.x + 1, top + 1, p.w - 2, h - 2, 3, paper);
        for (p.names, 0..) |name, i| {
            const y = top + 1 + f(i) * 30;
            const active = i == p.selected;
            const toggle_only = switch (p.key) {
                .autosave, .labels, .minimap, .glow, .stats, .mute, .music, .manager_voice, .guest_remarks => true,
                else => false,
            };
            const a: hud.Action = if (active and (toggle_only or (p.key == .quality and i == 4))) .{ .menu_action = .cancel } else optionAction(p.key, @intCast(i));
            const hot = c.area(p.x + 1, y, p.w - 2, 30, a);
            if (hot or active) try c.rect(p.x + 1, y, p.w - 2, 30, if (hot) teal else 0xe6d6b2);
            try c.text(p.x + 8, y + 10, name, 10, if (hot) paper else teal);
        }
    }
};

fn optionAction(key: Choice, i: u8) hud.Action {
    return switch (key) {
        .scale => .{ .scale = scales[i] },
        .dist_unit => .{ .dist_unit = @fromBackingInt(@intCast(i)) },
        .height_unit => .{ .height_unit = @fromBackingInt(@intCast(i)) },
        inline .quality, .view_range, .model_detail, .shadow, .clutter, .surface, .night, .msaa, .render_scale => |tag| @unionInit(hud.Action, @tagName(tag), i),
        inline .autosave, .labels, .minimap, .glow, .stats => |tag| @unionInit(hud.Action, @tagName(tag), {}),
        inline .mute, .music, .manager_voice, .guest_remarks => |tag| .{ .sound = @field(@FieldType(hud.Action, "sound"), @tagName(tag)) },
        .licenses => unreachable,
    };
}

fn game(o: *Options) !void {
    const c = o.c;
    const ui = c.ui;
    const x = o.x;
    const level = &ui.challenge;
    var buf: [180]u8 = undefined;
    if (level.id.mission() or level.editing) {
        try c.text(x, o.y + 5, level.id.definition().title, 10, dim);
        o.y += 30;
        if (level.editing) {
            try c.button(x, o.y, 308, 30, "Save island", .{ .editor = .save }, false);
            try c.button(x + 312, o.y, 308, 30, "Save and play", .{ .editor = .save_play }, false);
        } else {
            try c.button(x, o.y, 308, 30, "Restart mission", .{ .challenge = .retry }, false);
            try c.button(x + 312, o.y, 308, 30, "Try another", .{ .challenge = .choose }, false);
        }
        o.y += 38;
    } else {
        const heading = try print(&buf, "Save and load  ({s} quick-saves, {s} quick-loads)", .{ ui.settings.label(.quick_save), ui.settings.label(.quick_load) });
        try c.text(x, o.y + 5, heading, 10, dim);
        o.y += 30;
        const browser = &ui.browser;
        const status = if (browser.current == 0) "This park has not been saved yet." else try print(&buf, "Saving to {s}", .{browser.title[0..browser.title_len]});
        try c.text(x, o.y + 10, status, @min(10, 555 / c.bodyWidth(status, 1)), ink);
        try c.button(x + 571, o.y, 49, 30, "Save", .{ .file = .save }, false);
        o.y += 38;
        try c.button(x, o.y, 308, 30, "Save as or overwrite...", .{ .file = .save_as }, false);
        try c.button(x + 312, o.y, 308, 30, "Open...", .{ .file = .open }, false);
        o.y += 38;
        try o.toggle("Autosave at the end of each day", .autosave, ui.settings.autosave);
        if (level.id != .none) {
            try c.button(x, o.y, 620, 30, "Restart exercise", .{ .challenge = .retry }, false);
            o.y += 38;
        }
    }
    if (level.editing) {
        try c.button(x, o.y, 620, 30, "Developer tools", .{ .editor = .exit }, false);
    } else {
        const confirm = ui.menu_nav.quitting;
        try c.button(x, o.y, 620, 30, if (confirm) "Are you sure?" else "Quit to main menu", if (confirm) .to_title else .{ .menu_action = .confirm_quit }, false);
    }
    o.y += 38;
    if (!web) {
        try c.button(x, o.y, 620, 30, "Quit to desktop", .quit, false);
        o.y += 38;
    }
    if (ui.seed) |seed| {
        const n = ui.map.cells;
        const size: Text = switch (n) {
            128 => "Small",
            192 => "Medium",
            256 => "Large",
            else => "Huge",
        };
        const label = try print(&buf, "Island seed {d} ({s} ({d} m))", .{ seed, size, n * 2 });
        try c.text(x, o.y + 5, label, 10, dim);
    }
}

fn graphics(o: *Options) !void {
    const p = &o.c.ui.settings;
    const custom = &[_]Text{ "Low", "Medium", "High", "Ultra", "Custom" };
    try o.row("Quality preset", .quality, if (p.custom) custom else &prefs.presets, if (p.custom) 4 else p.quality);
    try o.row("Render distance", .view_range, &.{ "Short", "Normal", "Far", "Very far" }, p.view_range);
    try o.row("Model detail", .model_detail, &.{ "Low", "Medium", "High", "Very high" }, p.quality);
    try o.row("Shadows", .shadow, &.{ "Off", "Low", "Medium", "High" }, p.shadow);
    try o.row("Ground detail (grass, flowers)", .clutter, &.{ "Off", "Low", "Medium", "Dense" }, p.clutter);
    try o.row("Grass and water", .surface, &prefs.presets, p.surface);
    try o.toggle("Glow", .glow, p.glow);
    try o.row("Nights in a reserve", .night, &.{ "Dark", "Moonlit", "Bright", "Very bright" }, p.night);
    try o.row("Anti-aliasing", .msaa, &.{ "Off", "2x", "4x" }, p.msaa);
    try o.row("3D resolution", .render_scale, &.{ "50%", "75%", "100%", "125%" }, p.render_scale);
}

fn settings(o: *Options) !void {
    const p = &o.c.ui.settings;
    const selected = std.mem.findScalar(f32, &scales, p.scale) orelse 1;
    try o.row("Interface size", .scale, &.{ "Small", "Normal", "Large", "Larger" }, selected);
    try o.row("Distances", .dist_unit, &.{ "Meters", "Yards", "Feet" }, @backingInt(p.dist_unit));
    try o.row("Elevations", .height_unit, &.{ "Meters", "Feet" }, @backingInt(p.height_unit));
    try o.row("Frame rate (F3)", .stats, &.{ "Hidden", "Shown" }, @intFromBool(p.stats));
    try o.row("Management dock", .labels, &.{ "Icons", "Icons and names" }, @intFromBool(p.labels));
    try o.toggle("Show minimap", .minimap, p.minimap);
}

fn controls(c: Canvas, body: frame.Body) !void {
    const group = c.ui.control_group;
    const x = body.x;
    const y = body.y;
    try c.text(x, y + 10, if (c.ui.rebinding != null) "Press the new key. Esc cancels." else "Click a key, then press the new one. Esc cancels.", 10, dim);
    try c.button(x + 495, y, 113, 30, "Reset all keys", .reset, false);
    const labels = [_]Text{ "Park view", "Walking", "Driving", "Helicopter", "Reserve", "Missions" };
    var left = x;
    for (std.enums.values(bindings.Section), labels) |section, label| {
        const w = @ceil(c.bodyWidth(label, 10)) + 18;
        try c.button(left, y + 38, w, 30, label, .{ .control_group = section }, group == section);
        left += w + 4;
    }
    const note = switch (group) {
        .park_view => "Left click inspects. Right click builds. Middle drag turns. Esc goes back.",
        .walking => "Move the mouse to look around. Pick a reply with 1 to 9.",
        .driving => "Drive up to the job. Use the mouse to look around.",
        .helicopter => "Move the mouse to look around. Hold left click to fire when armed.",
        .reserve => "Right click to aim or build. Left click to use a tool. Wheel to switch tools.",
        .missions => "Use the reserve keys on foot. Walk mode stays on in a mission.",
    };
    try c.text(x, y + 81, note, 10, teal);
    const shortcuts = &c.ui.settings.shortcuts;
    var rows: [bindings.ids.len]bindings.Id = undefined;
    var count: usize = 0;
    for (bindings.ids) |id| if (group.shows(id)) {
        rows[count] = id;
        count += 1;
    };
    const first = try body.scroll(c, count, page_size);
    const end = @min(first + page_size, count);
    for (rows[first..end], first..) |id, index| {
        const top = y + 103 + 34 * f(index - first);
        const waiting = c.ui.rebinding == id;
        const changed = shortcuts.changed(id);
        const clash = shortcuts.clash(id);
        const label = bindings.catalog.get(id).title;
        var key: [56]u8 = undefined;
        try c.button(x, top, 166, 30, if (waiting) "Press a key" else shortcuts.names(id, &key), .{ .rebind = id }, waiting);
        try c.text(x + 180, top + @as(f32, if (clash == null) 10 else 1), label, 10, if (changed) teal else ink);
        if (clash) |other| {
            var buf: [96]u8 = undefined;
            try c.text(x + 180, top + 17, try print(&buf, "Also assigned to {s}", .{bindings.catalog.get(other).title}), 9, 0xa8432f);
        }
        if (changed) try c.button(x + 531, top, 68, 30, "Reset", .{ .reset_key = id }, false);
    }
}

fn slider(o: *Options, label: Text, tag: hud.Level, saved: u8) !void {
    const c = o.c;
    const top = o.y;
    const start = o.x + 381;
    // The thumb follows the pointer while held. Commit and sample the
    // volume once on release, including outside the original hit target.
    var value = saved;
    if (c.ui.pressed) |*held| {
        if (held.* == .volume and held.volume.which == tag) {
            const step = std.math.clamp(@round((c.ui.mouse[0] - start) / 9.2), 0, 20);
            value = @as(u8, @intFromFloat(step)) * 5;
            held.volume.value = value;
        }
    }
    try c.text(o.x, top + 10, label, 10, ink);
    try c.box(start, top + 11, 184, 8, 4, sand);
    const pos = f(value) * 1.84;
    if (value > 0) try c.box(start, top + 11, pos, 8, 4, teal);
    try c.box(start + pos - 6, top + 7, 12, 16, 5, teal);
    for (0..21) |j| _ = c.area(start - 4.6 + f(j) * 9.2, top, 9.2, 30, .{ .volume = .{ .which = tag, .value = @intCast(j * 5) } });
    var buf: [8]u8 = undefined;
    const percent = try print(&buf, "{d}%", .{value});
    try c.text(o.x + 620 - c.bodyWidth(percent, 10), top + 10, percent, 10, ink);
    o.y += 38;
}

fn sound(o: *Options) !void {
    const p = o.c.ui.settings.audio;
    try o.row("Sound", .mute, &.{ "On", "Muted" }, @intFromBool(p.mute));
    try slider(o, "Master volume", .master, p.vol_master);
    try slider(o, "Dinosaurs, vehicles and footsteps", .effects, p.vol_effects);
    try slider(o, "Ambience (wind, birds, surf, rain, crowds)", .ambience, p.vol_ambience);
    try slider(o, "Interface", .ui, p.vol_ui);
    try o.toggle("Background music", .music, p.music);
    try slider(o, "Music volume", .music, p.vol_music);
    if (!web) {
        try slider(o, "Voices (guests, staff, the manager)", .speech, p.vol_speech);
        try o.toggle("Advisers speak their advice", .manager_voice, p.manager_voice);
        try o.toggle("Guests remark as you walk past", .guest_remarks, p.guest_remarks);
    }
    try o.c.text(o.x, o.y + 5, "Every sound is synthesized for the game. Calls and engines are heard near the camera.", 10, dim);
    try o.c.text(o.x, o.y + 30, if (web) "Voices are in the desktop version only." else "Walking brings the ambience closer. Voices use a text-to-speech model.", 10, dim);
}

fn sandbox(c: Canvas, w: *const Sim, x: f32, y: f32) !void {
    if (w.progress.mode == .park) {
        try c.text(x, y + 5, "Sandbox grants and unlocks belong to a separate copy of this island.", 10, dim);
        try c.text(x, y + 30, "Load the original park to continue its research, story and achievements.", 10, dim);
        try c.button(x, y + 55, 620, 30, "Save and open sandbox copy", .sandbox_copy, false);
        return;
    }
    try c.text(x, y + 5, "Grants appear in Finances and do not count as profit.", 10, dim);
    var buf: [28]u8 = undefined;
    const money = hud.dollars(&buf, w.economy.?.cash);
    try c.text(x + 620 - c.bodyWidth(money, 10), y + 5, money, 10, ink);
    for ([_]u32{ 10000, 100000, 1000000 }, [_]Text{ "+$10,000", "+$100,000", "+$1,000,000" }, 0..) |amount, label, i| {
        try c.button(x + 208 * f(i), y + 30, 204, 30, label, .{ .grant = amount }, false);
    }
    try c.text(x, y + 73, "Every project and dinosaur species is unlocked. This copy has no achievements or story.", 10, dim);
    if (w.story.moby.active()) {
        try c.text(x, y + 105, "Moby is already on the island.", 10, teal);
    } else try c.button(x, y + 98, 620, 30, "Release Moby", .{ .story = .summon }, false);
}
pub fn choiceFor(a: @import("../hud/hud.zig").Action) ?@import("menu_frame.zig").Choice {
    return switch (a) {
        inline .quality, .render_scale, .msaa, .model_detail, .shadow, .clutter, .view_range, .surface, .night, .glow, .scale, .stats, .labels, .minimap, .autosave, .dist_unit, .height_unit => |_, tag| @field(Choice, @tagName(tag)),
        .sound => |key| switch (key) {
            inline else => |tag| @field(Choice, @tagName(tag)),
        },
        else => null,
    };
}
