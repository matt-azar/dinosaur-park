//! The in-park and title settings share the same tab strip and the same
//! controls. Opening an option list takes input until it is dismissed.
const std = @import("std");
const clay = @import("../clay.zig");
const Rect = clay.Rect;
const prefs = @import("preferences.zig");
const bindings = @import("../bindings.zig");
const table = @import("controls_table.zig");
const web = @import("../../web/edition.zig").browser;
const hud = @import("../hud/hud.zig");
const frame = @import("menu_frame.zig");
const kit = @import("kit.zig");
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
    var options = Options.init(c, body);
    switch (page) {
        .game => try game(&options),
        .sandbox => try sandbox(&options, world.?),
        .graphics => try graphics(&options),
        .settings => try settings(&options),
        .controls => try controls(&options),
        .sound => try sound(&options),
    }
    try options.popup();
    if (ui.browser.mode != .closed) {
        ui.tip_len = 0;
        try @import("browser.zig").draw(c);
    }
}

const toggles = &[_]Text{ "Off", "On" };
const scales = [_]f32{ 0.85, 1, 1.15, 1.3 };

// 0.3.1's menu rows (menu.gd): a VBox with 8 px between rows. Labels
// are 22 px tall, buttons and option rows 30. Option buttons fit their
// longest choice and sit at the right edge.
const label_height: f32 = 22;
const wrap_step: f32 = 25;
const control_height: f32 = 30;
const em15 = Canvas.button_size;

/// The cap top of a label in a row `h` tall: 0.3.1 centers the line.
fn middle(top: f32, h: f32) f32 {
    return top + (h - em15) / 2;
}

const Options = struct {
    c: Canvas,
    body: frame.Body,
    y: f32,
    /// Rows drawn so far on this tab, for the striping.
    index: usize = 0,
    open: ?struct { box: Rect, key: Choice, names: []const Text, selected: usize } = null,

    fn init(c: Canvas, body: frame.Body) Options {
        return .{ .c = c, .body = body, .y = body.y };
    }

    fn next(o: *Options, h: f32) Rect {
        const box = Rect{ .x = o.body.x, .y = o.y, .w = o.body.w, .h = h };
        o.y += h + 8;
        return box;
    }

    /// The striped band behind a label-and-control row (kit.pair). It
    /// covers the 8 px gaps too, so the bands meet, and reaches 6 px past
    /// the text at each side. Returns whether the row is lit.
    fn band(o: *Options, r: Rect, action: ?hud.Action) !bool {
        const c = o.c;
        defer o.index += 1;
        return kit.pair(c, r.x - 6, r.y - 4, r.w + 12, r.h + 8, o.index, action, c.ui.menu_nav.popup != null);
    }

    /// A dim note that wraps across the tab like 0.3.1's _heading.
    fn heading(o: *Options, s: Text) !void {
        const c = o.c;
        var rest = s;
        var lines: f32 = 0;
        while (rest.len != 0) : (lines += 1) {
            const line = c.wrap(&rest, o.body.w, em15);
            try c.text(o.body.x, o.y + lines * wrap_step + 16 - em15, line, em15, dim);
        }
        o.y += label_height + @max(0, lines - 1) * wrap_step + 8;
    }

    fn button(o: *Options, label: Text, action: hud.Action) !void {
        try o.c.control(o.next(control_height), label, action, false);
    }

    fn row(o: *Options, label: Text, key: Choice, names: []const Text, selected: usize) !void {
        const c = o.c;
        const r = o.next(control_height);
        const w = optionWidth(names);
        const box = Rect{ .x = r.x + r.w - w, .y = r.y, .w = w, .h = r.h };
        const open = c.ui.menu_nav.popup == key;
        const action: hud.Action = .{ .menu_action = .{ .open = key } };
        // Clicking anywhere on the row opens its list, and pointing at the
        // label lights the list's box as well.
        const lit = try o.band(r, action);
        try c.line(r.x, middle(r.y, r.h), box.x - r.x - 4, label, em15, ink);
        try frame.selectBox(c, box.x, box.y, box.w, names[selected], action, open or lit);
        if (open) o.open = .{ .box = box, .key = key, .names = names, .selected = selected };
    }

    fn toggle(o: *Options, label: Text, key: Choice, enabled: bool) !void {
        try o.row(label, key, toggles, @intFromBool(enabled));
    }

    fn popup(o: *Options) !void {
        const p = o.open orelse return;
        const c = o.c;
        const h = f(p.names.len) * 32 + 2;
        const top = if (p.box.y + p.box.h + h > c.height) p.box.y - h else p.box.y + p.box.h;
        const w = @max(p.box.w, optionWidth(p.names) + 16);
        const left = p.box.x + p.box.w - w;
        c.ui.tip_len = 0;
        _ = c.area(0, 0, c.width, c.height, .{ .menu_action = .cancel });
        try c.outlinedBox(left, top, w, h, 3, teal, paper);
        var rows: [5]Rect = undefined;
        const heights: [rows.len]f32 = @splat(32);
        const menu: Rect = .{ .x = left, .y = top, .w = w, .h = h };
        clay.column(menu.inset(1, 1), 0, heights[0..p.names.len], rows[0..p.names.len]);
        for (p.names, rows[0..p.names.len], 0..) |name, box, i| {
            const active = i == p.selected;
            const toggle_only = switch (p.key) {
                .autosave, .labels, .minimap, .glow, .effects, .stats, .mute, .music, .manager_voice, .guest_remarks => true,
                else => false,
            };
            const a: hud.Action = if (active and (toggle_only or (p.key == .quality and i == 4))) .{ .menu_action = .cancel } else optionAction(p.key, @intCast(i));
            const hot = c.area(box.x, box.y, box.w, box.h, a);
            if (hot or active) try c.rect(box.x, box.y, box.w, box.h, if (hot) teal else 0xe6d6b2);
            try c.text(box.x + 9, middle(box.y, box.h), name, em15, if (hot) paper else teal);
        }
    }
};

/// 0.3.1's OptionButton: the widest choice, its margins and the arrow.
fn optionWidth(names: []const Text) f32 {
    var widest: f32 = 0;
    for (names) |n| widest = @max(widest, Canvas.labelWidth(n, em15));
    return widest + 34;
}

/// A button as wide as its caption plus 0.3.1's 9 px margins.
fn fitted(c: Canvas, s: Text) f32 {
    _ = c;
    return Canvas.labelWidth(s, em15) + 18;
}

fn optionAction(key: Choice, i: u8) hud.Action {
    return switch (key) {
        .scale => .{ .scale = scales[i] },
        .dist_unit => .{ .dist_unit = @fromBackingInt(@intCast(i)) },
        .height_unit => .{ .height_unit = @fromBackingInt(@intCast(i)) },
        inline .quality, .view_range, .model_detail, .shadow, .clutter, .surface, .water, .night, .msaa, .render_scale => |tag| @unionInit(hud.Action, @tagName(tag), i),
        inline .autosave, .labels, .minimap, .glow, .effects, .stats => |tag| @unionInit(hud.Action, @tagName(tag), {}),
        inline .mute, .music, .manager_voice, .guest_remarks => |tag| .{ .sound = @field(@FieldType(hud.Action, "sound"), @tagName(tag)) },
        .licenses => unreachable,
    };
}

fn game(o: *Options) !void {
    const c = o.c;
    const ui = c.ui;
    const level = &ui.challenge;
    var buf: [180]u8 = undefined;
    var pair: [2]Rect = undefined;
    if (level.id != .none or level.editing) {
        const heading = o.next(label_height);
        try c.text(heading.x, heading.y + 16 - em15, level.id.definition().title, em15, dim);
        clay.row(o.next(control_height), 4, &.{ 0, 0 }, &pair);
        if (level.editing) {
            try c.control(pair[0], "Save island", .{ .editor = .save }, false);
            try c.control(pair[1], "Save and play", .{ .editor = .save_play }, false);
        } else {
            try c.control(pair[0], "Restart mission", .{ .challenge = .retry }, false);
            try c.control(pair[1], "Try another", .{ .challenge = .choose }, false);
        }
    } else {
        try o.heading(try print(&buf, "Save and load  ({s} quick-saves, {s} quick-loads)", .{ ui.settings.label(.quick_save), ui.settings.label(.quick_load) }));
        const browser = &ui.browser;
        const status = if (browser.current == 0) "This park has not been saved yet." else try print(&buf, "Saving to {s}", .{browser.title[0..browser.title_len]});
        const r = o.next(control_height);
        _ = try o.band(r, null);
        const save_w = fitted(c, "Save");
        try c.line(r.x, middle(r.y, r.h), r.w - save_w - 4, status, em15, ink);
        try c.button(r.x + r.w - save_w, r.y, save_w, r.h, "Save", .{ .file = .save }, false);
        clay.row(o.next(control_height), 4, &.{ 0, 0 }, &pair);
        try c.control(pair[0], "Save as...", .{ .file = .save_as }, false);
        try c.control(pair[1], "Open...", .{ .file = .open }, false);
        try o.toggle("Autosave at the end of each day", .autosave, ui.settings.autosave);
    }
    if (level.editing) {
        try o.button("Developer tools", .{ .editor = .exit });
    } else {
        const confirm = ui.menu_nav.quitting;
        try o.button(if (confirm) "Are you sure?" else "Quit to main menu", if (confirm) .to_title else .{ .menu_action = .confirm_quit });
    }
    if (!web) try o.button("Quit to desktop", .quit);
    if (ui.seed) |seed| {
        const size: Text = @import("../../integration/settings.zig").Settings.islandName(ui.map.cells);
        try o.heading(try print(&buf, "Island seed {d} ({s})", .{ seed, size }));
    }
}

fn graphics(o: *Options) !void {
    const p = &o.c.ui.settings;
    const custom = &[_]Text{ "Low", "Medium", "High", "Ultra", "Custom" };
    // 0.3.1's order and captions. The Zig engine offers more steps.
    try o.row("Quality preset", .quality, if (p.custom) custom else &prefs.presets, if (p.custom) 4 else p.quality);
    try o.row("Render distance", .view_range, &.{ "Short", "Normal", "Far", "Very far" }, p.view_range);
    try o.row("Model detail", .model_detail, &.{ "Low", "Medium", "High", "Very high" }, p.quality);
    try o.row("Shadows", .shadow, &.{ "Off", "Low", "Medium", "High" }, p.shadow);
    try o.row("Ground detail (grass, flowers)", .clutter, &.{ "Off", "Low", "Medium", "Dense" }, p.clutter);
    try o.row("Water", .water, &prefs.presets, p.water);
    try o.toggle("Effects (dust, spray, birds, cloud shadows)", .effects, p.effects);
    try o.row("Surface detail", .surface, &prefs.presets, p.surface);
    try o.toggle("Glow", .glow, p.glow);
    try o.row("Nights in a reserve", .night, &.{ "Dark", "Moonlit", "Bright", "Very bright" }, p.night);
    try o.row("Anti-aliasing", .msaa, &.{ "Off", "2x", "4x" }, p.msaa);
    try o.row("3D resolution", .render_scale, &prefs.render_labels, p.render_scale);
}

fn settings(o: *Options) !void {
    const p = &o.c.ui.settings;
    const selected = std.mem.findScalar(f32, &scales, p.scale) orelse 1;
    try o.row("Interface size", .scale, &.{ "Small", "Normal", "Large", "Larger" }, selected);
    try o.row("Distances", .dist_unit, &.{ "Meters", "Yards", "Feet" }, @backingInt(p.dist_unit));
    try o.row("Elevations", .height_unit, &.{ "Meters", "Feet" }, @backingInt(p.height_unit));
    var caption: [64]u8 = undefined;
    try o.row(try print(&caption, "Frame rate and draw calls ({s})", .{p.label(.stats)}), .stats, &.{ "Hidden", "Shown" }, @intFromBool(p.stats));
    try o.row("Management dock", .labels, &.{ "Icons", "Icons and names" }, @intFromBool(p.labels));
    try o.toggle("Show minimap", .minimap, p.minimap);
}

fn controls(o: *Options) !void {
    const c = o.c;
    const ui = c.ui;
    const group = ui.control_group;
    const shortcuts = &ui.settings.shortcuts;
    const top = o.next(control_height);
    const reset_w = fitted(c, "Reset all keys");
    try c.text(top.x, middle(top.y, top.h), if (ui.rebinding != null) "Press the new key. Esc cancels." else "Click a key, then press the new one. Esc cancels.", em15, dim);
    const any = for (bindings.ids) |id| {
        if (shortcuts.changed(id)) break true;
    } else false;
    const reset = Rect{ .x = top.x + top.w - 12 - reset_w, .y = top.y, .w = reset_w, .h = top.h };
    if (any) try c.control(reset, "Reset all keys", .reset, false) else {
        // 0.3.1 disables the button while every key is the default.
        _ = c.area(reset.x, reset.y, reset.w, reset.h, .block);
        try c.outlinedBox(reset.x, reset.y, reset.w, reset.h, 3, 0xb9a77a, 0xe9dcc0);
        try c.buttonLabel(reset.x, reset.y, reset.w, reset.h, "Reset all keys", dim);
    }
    const labels = [_]Text{ "Park view", "Walking", "Driving", "Helicopter", "Nature reserve", "Animal", "Missions" };
    const picks = o.next(control_height);
    var px = picks.x;
    for (std.enums.values(bindings.Section), labels) |section, label| {
        const w = fitted(c, label);
        try c.button(px, picks.y, w, picks.h, label, .{ .control_group = section }, group == section);
        px += w + 4;
    }
    // Groups of 24 px rows 3 apart under TINY captions, 6 px between.
    const groups = table.page(group);
    var total: usize = 0;
    for (groups) |g| total += 1 + g.rows.len;
    const bottom = o.body.y + frame.height;
    const area_top = o.y;
    var fits: usize = 0;
    var probe: f32 = area_top;
    while (probe + 24 <= bottom) : (fits += 1) probe += 27;
    const first = try (frame.Body{ .x = o.body.x, .y = area_top, .w = o.body.w }).scrollIn(c, bottom - area_top, total, fits);
    var y = area_top;
    var index: usize = 0;
    const key_w: f32 = 170;
    const what_x = o.body.x + key_w + 14;
    for (groups) |g| {
        if (index >= first) {
            if (y + 18 > bottom) break;
            try c.text(o.body.x, y + 13 - Canvas.em(12), g.title, Canvas.em(12), dim);
            y += 18 + 6;
        }
        index += 1;
        for (g.rows, 0..) |row, in_group| {
            defer index += 1;
            if (index < first) continue;
            if (y + 24 > bottom) break;
            const text_top = y + 17 - em15;
            // The whole row is striped and lit, and clicking its action
            // rebinds the key, so the key and its action read as one line.
            const action: ?hud.Action = switch (row) {
                .key => |k| .{ .rebind = k.id },
                .fixed => null,
            };
            const lit = try kit.pair(c, o.body.x - 6, y - 1.5, o.body.w - 8, 27, in_group, action, false);
            switch (row) {
                .fixed => |fixed| {
                    try c.shade(o.body.x, y, key_w, 24, 4, ink, 0.05);
                    try c.text(o.body.x + key_w - 8 - c.bodyWidth(fixed.key, em15), text_top, fixed.key, em15, dim);
                    try c.line(what_x, text_top, o.body.w - key_w - 30, fixed.what, em15, ink);
                },
                .key => |k| {
                    const id = k.id;
                    const waiting = ui.rebinding == id;
                    const changed = shortcuts.changed(id);
                    const clash = shortcuts.clash(id);
                    const hot = lit;
                    if (waiting) try c.box(o.body.x, y, key_w, 24, 4, sand) else if (hot) try c.shade(o.body.x, y, key_w, 24, 4, 0xc68a2e, 0.18) else try c.shade(o.body.x, y, key_w, 24, 4, teal, 0.09);
                    var key: [56]u8 = undefined;
                    const name = if (waiting) "Press a key..." else shortcuts.names(id, &key);
                    const color: u32 = if (waiting) 0x6b5139 else if (clash != null) 0x913523 else if (changed) 0x205644 else ink;
                    try c.text(o.body.x + key_w - 8 - c.bodyWidth(name, em15), text_top, name, em15, color);
                    try c.line(what_x, text_top, o.body.w - key_w - 30 - @as(f32, if (changed) 60 else 0), k.what orelse bindings.catalog.get(id).title, em15, ink);
                    if (hot and ui.tip_len == 0) {
                        var buf: [160]u8 = undefined;
                        var def: [56]u8 = undefined;
                        const also: Text = if (clash) |other| try print(&buf, "Also: {s}. ", .{bindings.catalog.get(other).title}) else "";
                        var tip: [256]u8 = undefined;
                        const fresh: bindings.Set = .{};
                        var was_buf: [72]u8 = undefined;
                        const was: Text = if (changed) try print(&was_buf, " Was {s}.", .{fresh.names(id, &def)}) else "";
                        @import("development.zig").hint(c, try print(&tip, "{s}Click, then press the new key.{s}", .{ also, was }));
                    }
                    if (changed) try c.button(o.body.x + o.body.w - 12 - 56, y, 56, 24, "Reset", .{ .reset_key = id }, false);
                },
            }
            y += 27;
        }
        y += 3;
    }
}

fn slider(o: *Options, label: Text, tag: hud.Level, saved: u8) !void {
    const c = o.c;
    // 0.3.1: the label, a 190 px HSlider and a 48 px percentage.
    const r = o.next(label_height);
    const track = Rect{ .x = r.x + r.w - 48 - 4 - 190, .y = r.y + 3, .w = 190, .h = 16 };
    const step = track.w / 20;
    // The thumb follows the pointer while held. Commit and sample the
    // volume once on release, including outside the original hit target.
    var value = saved;
    if (c.ui.pressed) |*held| {
        if (held.* == .volume and held.volume.which == tag) {
            const index = std.math.clamp(@round((c.ui.mouse[0] - track.x) / step), 0, 20);
            value = @as(u8, @intFromFloat(index)) * 5;
            held.volume.value = value;
        }
    }
    _ = try o.band(r, null);
    const top = r.y + 16 - em15;
    try c.line(r.x, top, track.x - r.x - 4, label, em15, ink);
    try c.box(track.x, track.y + 4, track.w, 8, 4, sand);
    const pos = f(value) * track.w / 100;
    if (value > 0) try c.box(track.x, track.y + 4, pos, 8, 4, teal);
    try c.box(track.x + pos - 6, track.y, 12, 16, 5, teal);
    for (0..21) |j| _ = c.area(track.x + (f(j) - 0.5) * step, r.y, step, r.h, .{ .volume = .{ .which = tag, .value = @intCast(j * 5) } });
    var buf: [8]u8 = undefined;
    const percent = try print(&buf, "{d}%", .{value});
    try c.text(r.x + r.w - c.bodyWidth(percent, em15), top, percent, em15, ink);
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
    var buf: [256]u8 = undefined;
    const walk = o.c.ui.settings.label(.walk_mode);
    if (web) return o.heading(try print(&buf, "Every sound is synthesized for the game. Calls and engines are heard near the camera. Walking ({s}) brings the ambience closer. Voices are in the desktop version only.", .{walk}));
    try slider(o, "Voices (guests, staff, the manager)", .speech, p.vol_speech);
    try o.toggle("Advisers speak their advice", .manager_voice, p.manager_voice);
    try o.toggle("Guests remark as you walk past", .guest_remarks, p.guest_remarks);
    try o.heading(try print(&buf, "Every sound is synthesized for the game, and the voices come from a text-to-speech model. Calls and engines are heard near the camera. Walking ({s}) brings the ambience closer.", .{walk}));
}

fn sandbox(o: *Options, w: *const Sim) !void {
    const c = o.c;
    if (w.progress.mode == .park) {
        try o.heading("Sandbox grants and unlocks belong to a separate copy of this island. Load the original park to continue its research, story and achievements.");
        return o.button("Save and open sandbox copy", .sandbox_copy);
    }
    var buf: [28]u8 = undefined;
    try o.heading("Sandbox  (for trying things out: grants show in Finances and do not count as profit)");
    const r = o.next(control_height);
    var x = r.x;
    for ([_]u32{ 10000, 100000, 1000000 }, [_]Text{ "+$10,000", "+$100,000", "+$1,000,000" }) |amount, label| {
        const bw = fitted(c, label);
        try c.button(x, r.y, bw, r.h, label, .{ .grant = amount }, false);
        x += bw + 4;
    }
    const money = hud.dollars(&buf, w.economy.?.cash);
    try c.text(r.x + r.w - c.bodyWidth(money, em15), middle(r.y, r.h), money, em15, ink);
    try o.heading("Every project and dinosaur species is unlocked. This copy has no achievements or story.");
    if (w.story.moby.active()) {
        try o.heading("Moby is already on the island.");
    } else try o.button("Release Moby", .{ .story = .summon });
}

pub fn choiceFor(a: @import("../hud/hud.zig").Action) ?@import("menu_frame.zig").Choice {
    return switch (a) {
        inline .quality, .render_scale, .msaa, .model_detail, .shadow, .clutter, .view_range, .surface, .water, .night, .glow, .effects, .scale, .stats, .labels, .minimap, .autosave, .dist_unit, .height_unit => |_, tag| @field(Choice, @tagName(tag)),
        .sound => |key| switch (key) {
            inline else => |tag| @field(Choice, @tagName(tag)),
        },
        else => null,
    };
}

test "Clay menu rows keep their hit targets when switching pages" {
    const t = std.testing;
    var ui: hud.Ui = .{ .at_title = true };
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    for ([_]f32{ 716, 1440 }) |width| {
        const c = Canvas{ .ui = &ui, .mesh = &mesh, .width = width, .height = 660 };
        var sound_tab: ?Rect = null;
        for ([_]hud.Page{ .graphics, .settings, .controls, .sound }) |page| {
            mesh.clear();
            ui.used = 0;
            ui.menu = page;
            try draw(c, null);
            var volume_steps: usize = 0;
            for (ui.hits[0..ui.used]) |h| {
                const r = h.rect;
                try t.expect(r.x >= 0 and r.y >= 0 and r.x + r.w <= width and r.y + r.h <= c.height);
                if (h.action == .page and h.action.page == .sound) {
                    if (sound_tab) |prev| try t.expectEqualDeep(prev, r);
                    sound_tab = r;
                }
                if (h.action == .volume and h.action.volume.which == .master) {
                    const actual = ui.hit(r.x + r.w / 2, r.y + r.h / 2).?;
                    try t.expectEqualDeep(h.action, actual.action);
                    volume_steps += 1;
                }
            }
            if (page == .sound) try t.expectEqual(21, volume_steps);
        }
        try t.expect(sound_tab != null);
    }
}
