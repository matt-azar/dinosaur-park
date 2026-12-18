//! The in-park and title settings share the same tab strip and the same
//! controls. Opening an option list takes input until it is dismissed.
const std = @import("std");
const clay = @import("../clay.zig");
const Rect = clay.Rect;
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
    var options = Options.init(c, body);
    switch (page) {
        .game => try game(&options),
        .sandbox => try sandbox(c, world.?, body),
        .graphics => try graphics(&options),
        .settings => try settings(&options),
        .controls => try controls(c, body),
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

const Options = struct {
    c: Canvas,
    rows: [12]Rect = undefined,
    index: usize = 0,
    open: ?struct { box: Rect, key: Choice, names: []const Text, selected: usize } = null,

    fn init(c: Canvas, body: frame.Body) Options {
        var result = Options{ .c = c };
        const count: usize = if (c.ui.menu == .graphics) result.rows.len else 10;
        const heights: [result.rows.len]f32 = @splat(30);
        clay.column(body.rect(), if (count == 12) 7 else 10, heights[0..count], result.rows[0..count]);
        return result;
    }

    fn next(o: *Options) Rect {
        const box = o.rows[o.index];
        o.index += 1;
        return box;
    }

    fn row(o: *Options, label: Text, key: Choice, names: []const Text, selected: usize) !void {
        const c = o.c;
        var parts: [2]Rect = undefined;
        clay.row(o.next(), 12, &.{ 0, 178 }, &parts);
        const open = c.ui.menu_nav.popup == key;
        try c.text(parts[0].x, parts[0].y + 9, label, 11.5, ink);
        const box = parts[1];
        try frame.selectBox(c, box.x, box.y, box.w, names[selected], .{ .menu_action = .{ .open = key } }, open);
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
        c.ui.tip_len = 0;
        _ = c.area(0, 0, c.width, c.height, .{ .menu_action = .cancel });
        try c.box(p.box.x, top, p.box.w, h, 4, teal);
        try c.box(p.box.x + 1, top + 1, p.box.w - 2, h - 2, 3, paper);
        var rows: [5]Rect = undefined;
        const heights: [rows.len]f32 = @splat(32);
        const menu: Rect = .{ .x = p.box.x, .y = top, .w = p.box.w, .h = h };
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
            try c.text(box.x + 8, box.y + 10, name, 11.5, if (hot) paper else teal);
        }
    }
};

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
    const heading = o.next();
    var buf: [180]u8 = undefined;
    var pair: [2]Rect = undefined;
    if (level.id.mission() or level.editing) {
        try c.title(heading.x, heading.y + 6, level.id.definition().title, 14, teal);
        clay.row(o.next(), 8, &.{ 0, 0 }, &pair);
        if (level.editing) {
            try c.control(pair[0], "Save island", .{ .editor = .save }, false);
            try c.control(pair[1], "Save and play", .{ .editor = .save_play }, false);
        } else {
            try c.control(pair[0], "Restart mission", .{ .challenge = .retry }, false);
            try c.control(pair[1], "Try another", .{ .challenge = .choose }, false);
        }
    } else {
        const keys = try print(&buf, "{s} quick-saves, {s} quick-loads", .{ ui.settings.label(.quick_save), ui.settings.label(.quick_load) });
        try c.title(heading.x, heading.y + 6, "Save and load", 14, teal);
        try c.text(heading.x + heading.w - c.bodyWidth(keys, 10.5), heading.y + 9, keys, 10.5, dim);
        const browser = &ui.browser;
        const status = if (browser.current == 0) "This park has not been saved yet." else try print(&buf, "Saving to {s}", .{browser.title[0..browser.title_len]});
        clay.row(o.next(), 12, &.{ 0, 100 }, &pair);
        try c.line(pair[0].x, pair[0].y + 9, pair[0].w, status, 11.5, ink);
        try c.control(pair[1], "Save", .{ .file = .save }, false);
        clay.row(o.next(), 8, &.{ 0, 0 }, &pair);
        try c.control(pair[0], "Save as or overwrite…", .{ .file = .save_as }, false);
        try c.control(pair[1], "Open…", .{ .file = .open }, false);
        try o.toggle("Autosave at the end of each day", .autosave, ui.settings.autosave);
        if (level.id != .none) try c.control(o.next(), "Restart exercise", .{ .challenge = .retry }, false);
    }
    const separator = o.next();
    try c.rect(separator.x, separator.y + 15, separator.w, 1, sand);
    if (level.editing) {
        try c.control(o.next(), "Developer tools", .{ .editor = .exit }, false);
    } else {
        const confirm = ui.menu_nav.quitting;
        try c.control(o.next(), if (confirm) "Are you sure?" else "Quit to main menu", if (confirm) .to_title else .{ .menu_action = .confirm_quit }, false);
    }
    if (!web) try c.control(o.next(), "Quit to desktop", .quit, false);
    if (ui.seed) |seed| {
        const n = ui.map.cells;
        const size: Text = switch (n) {
            128 => "Small",
            192 => "Medium",
            256 => "Large",
            else => "Huge",
        };
        const label = try print(&buf, "Island seed {d}   •   {s} ({d} m)", .{ seed, size, n * 2 });
        const info = o.next();
        try c.text(info.x, info.y + 9, label, 11, dim);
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
    try o.row("Surface detail", .surface, &prefs.presets, p.surface);
    try o.row("Water", .water, &prefs.presets, p.water);
    try o.toggle("Effects (dust, birds, cloud shadows)", .effects, p.effects);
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
    var caption: [64]u8 = undefined;
    try o.row(try print(&caption, "Frame statistics ({s})", .{p.label(.stats)}), .stats, &.{ "Hidden", "Shown" }, @intFromBool(p.stats));
    try o.row("Management dock", .labels, &.{ "Icons", "Icons and names" }, @intFromBool(p.labels));
    try o.toggle("Show minimap", .minimap, p.minimap);
}

fn controls(c: Canvas, body: frame.Body) !void {
    const group = c.ui.control_group;
    const x = body.x;
    const y = body.y;
    var heading: [2]Rect = undefined;
    clay.row(.{ .x = x, .y = y, .w = body.w - 20, .h = 30 }, 8, &.{ 0, 125 }, &heading);
    try c.text(x, y + 9, if (c.ui.rebinding != null) "Press the new key. Esc cancels." else "Click a key, then press the new one. Esc cancels.", 11, dim);
    try c.control(heading[1], "Reset all keys", .reset, false);
    const labels = [_]Text{ "Park view", "Walking", "Driving", "Helicopter", "Reserve", "Missions" };
    var groups: [labels.len]Rect = undefined;
    const widths: [labels.len]f32 = @splat(0);
    clay.row(.{ .x = x, .y = y + 38, .w = body.w - 20, .h = 30 }, 5, &widths, &groups);
    for (std.enums.values(bindings.Section), labels, groups) |section, label, r| {
        try c.control(r, label, .{ .control_group = section }, group == section);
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
    const rows = group.actions();
    const first = try body.scroll(c, rows.len, page_size);
    const end = @min(first + page_size, rows.len);
    var boxes: [page_size]Rect = undefined;
    const heights: [page_size]f32 = @splat(30);
    clay.column(.{ .x = x, .y = y + 103, .w = body.w - 20, .h = 347 }, 5, &heights, &boxes);
    for (rows[first..end], boxes[0 .. end - first]) |id, box| {
        const top = box.y;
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
        if (changed) try c.button(x + box.w - 70, top, 70, 30, "Reset", .{ .reset_key = id }, false);
    }
}

fn slider(o: *Options, label: Text, tag: hud.Level, saved: u8) !void {
    const c = o.c;
    var parts: [3]Rect = undefined;
    const r = o.next();
    clay.row(r, 14, &.{ 0, @round(r.w * 0.31), 46 }, &parts);
    const track = parts[1];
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
    try c.line(r.x, r.y + 9, parts[0].w, label, 11.5, ink);
    try c.box(track.x, r.y + 11, track.w, 8, 4, sand);
    const pos = f(value) * track.w / 100;
    if (value > 0) try c.box(track.x, r.y + 11, pos, 8, 4, teal);
    try c.box(track.x + pos - 6, r.y + 7, 12, 16, 5, teal);
    for (0..21) |j| _ = c.area(track.x + (f(j) - 0.5) * step, r.y, step, r.h, .{ .volume = .{ .which = tag, .value = @intCast(j * 5) } });
    var buf: [8]u8 = undefined;
    const percent = try print(&buf, "{d}%", .{value});
    try c.text(r.x + r.w - c.bodyWidth(percent, 11), r.y + 9, percent, 11, ink);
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
    const bottom = o.rows[o.index - 1];
    try o.c.text(bottom.x, bottom.y + 43, "Every sound is synthesized for the game. Calls and engines are heard near the camera.", 10, dim);
    try o.c.text(bottom.x, bottom.y + 65, if (web) "Voices are in the desktop version only." else "Walking brings the ambience closer. Voices use a text-to-speech model.", 10, dim);
}

fn sandbox(c: Canvas, w: *const Sim, b: frame.Body) !void {
    const x = b.x;
    const y = b.y;
    if (w.progress.mode == .park) {
        try c.text(x, y + 5, "Sandbox grants and unlocks belong to a separate copy of this island.", 10, dim);
        try c.text(x, y + 30, "Load the original park to continue its research, story and achievements.", 10, dim);
        try c.button(x, y + 55, b.w, 30, "Save and open sandbox copy", .sandbox_copy, false);
        return;
    }
    try c.text(x, y + 5, "Grants appear in Finances and do not count as profit.", 10, dim);
    var buf: [28]u8 = undefined;
    const money = hud.dollars(&buf, w.economy.?.cash);
    try c.text(x + b.w - c.bodyWidth(money, 10), y + 5, money, 10, ink);
    var grants: [3]Rect = undefined;
    clay.row(.{ .x = x, .y = y + 30, .w = b.w, .h = 30 }, 8, &.{ 0, 0, 0 }, &grants);
    for ([_]u32{ 10000, 100000, 1000000 }, [_]Text{ "+$10,000", "+$100,000", "+$1,000,000" }, 0..) |amount, label, i| {
        try c.control(grants[i], label, .{ .grant = amount }, false);
    }
    try c.text(x, y + 73, "Every project and dinosaur species is unlocked. This copy has no achievements or story.", 10, dim);
    if (w.story.moby.active()) {
        try c.text(x, y + 105, "Moby is already on the island.", 10, teal);
    } else try c.button(x, y + 98, b.w, 30, "Release Moby", .{ .story = .summon }, false);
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
