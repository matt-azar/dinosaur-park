//! Museum plates for the standalone viewer. Append after all world geometry.
//! The vertex shader treats alpha -1 as unlit clip space at the near plane.
const workstation = @import("../office/workstation.zig");
const office = @import("../office/office.zig");
const park_hud = @import("park_hud.zig");
const std = @import("std");
const geo = @import("../../presentation/rendering/mesh.zig");
const font = @import("../font.zig");
const Selection = @import("../../presentation/edit.zig").Selection;
const Feedback = @import("../../presentation/edit.zig").Feedback;
const Preview = @import("../management/build_tools.zig").Preview;
const finance = @import("../management/finance.zig");
const visits = @import("../../presentation/visits.zig");
const staff = @import("../../presentation/staff.zig");
const record = @import("../record.zig");

pub const Info = struct {
    guests: usize,
    dinos: usize,
    tick: u64,
    paused: bool,
    speed: u8,
    following: ?u32,
    health: f32 = 0,
    hunger: f32 = 0,
    thirst: f32 = 0,
    editing: ?Selection = null,
    can_build: bool = false,
    estimate: ?@import("../management/estimate.zig").Estimate = null,
    building: ?Preview = null,
    cash: ?i64 = null,
    finances: ?finance.Report = null,
    visitors: ?visits.Report = null,
    roster: ?staff.Report = null,
};

const paper = 0xf3e7cb;
const teal = 0x1e4a48;
const ink = 0x2b231d;
const ochre = 0xc68a2e;
const sand = 0xd8c49a;
const jade = 0x3f7f6d;
const madder = 0xa8432f;
const road_paint = 0xe6d6b2;
const Point = @Vector(2, f32);
const margin = 16;
const bar_height = 64;

const prefs = @import("../management/preferences.zig");
const bindings = @import("../bindings.zig");
const minimap = @import("minimap.zig");
const Simulation = @import("../../game/simulation/simulation.zig").Simulation;
const Orbit = @import("../../presentation/rendering/camera.zig").Orbit;
const Tools = @import("../management/build_tools.zig").Tools;
const brushes = @import("../../presentation/edit.zig").brushes;
const Text = []const u8;
const print = std.fmt.bufPrint;

pub const Page = enum { game, graphics, settings, sound, controls, sandbox };
pub const Level = enum { master, effects, ambience, ui, music, speech };
pub const Panel = enum { none, office, solitaire, pinball, inventory, journal, notices, advice, marketing, reserve, paleo, engineering, goals, inspection, report, dinosaurs, feedback };
pub const TitleAction = enum { new, starter, showcase, resume_park, settings, credits, next, previous };
pub const Action = union(enum) {
    title: TitleAction,
    welcome: @import("../management/welcome.zig").Choice,
    island: @import("../management/islands.zig").Action,
    credit: @import("../management/credits.zig").Action,
    to_title,
    file: @import("../management/browser.zig").Action,
    block,
    menu,
    close,
    quit,
    reset,
    minimap,
    dist_unit: prefs.Distance,
    height_unit: prefs.Height,
    volume: struct { which: Level, value: u8 },
    sound: enum { mute, music, manager_voice, guest_remarks },
    labels,
    quality: u8,
    model_detail: u8,
    render_scale: u8,
    msaa: u8,
    glow,
    shadow: u8,
    clutter: u8,
    view_range: u8,
    surface: u8,
    water: u8,
    effects,
    night: u8,
    stats,
    autosave,
    quicksave,
    home,
    walk,
    walk_view,
    office,
    desktop: office.Action,
    solitaire,
    pinball,
    pin: @import("../office/pinball.zig").Action,
    cards: @import("../office/solitaire.zig").Action,
    survival: @import("../../presentation/survival.zig").Action,
    story: @import("../../game/missions/story.zig").Request,
    challenge: @import("../management/scenario.zig").Action,
    menu_action: @import("../management/menu_frame.zig").Action,
    take_vehicle: @import("../../game/simulation/entities.zig").Handle,
    map_control: @import("overlay.zig").Action,
    fence_control: @import("../management/inspection.zig").FenceAction,
    notice_action: @import("../management/advice.zig").Action,
    staff: staff.Action,
    park_control: @import("../management/report.zig").Action,
    editor: @import("../management/mission_editor.zig").Action,
    guests: @import("../management/guests.zig").Action,
    animal_action: @import("../../presentation/animal.zig").Action,
    story_ui: @import("../../presentation/story.zig").Action,
    map_size,
    north,
    ruler,
    jump,
    inspect,
    terrain,
    build,
    hatch,
    animals,
    account: finance.Action,
    brush_size: i8,
    brush_shape,
    venue_style: @import("../../game/buildings/venue_design.zig").Style,
    variant: i8,
    report,
    advice,
    marketing,
    census,
    reserve: @import("../../presentation/reserve.zig").Action,
    livestock: @import("../../presentation/livestock.zig").Action,
    wild_tool: @import("../management/range.zig").Tool,
    counsel: @import("../management/counsel.zig").Action,
    journal,
    gate,
    move,
    remove,
    previous,
    next,
    member,
    rotate,
    apply,
    landing,
    key: u32,
    speed: u8,
    select: @import("../palette.zig").Choice,
    category: @import("../palette.zig").Group,
    animal: usize,
    dinosaurs,
    paleo,
    engineering,
    goals,
    dev: @import("../management/development.zig").Action,
    feedback,
    notices,
    scale: f32,
    page: Page,
    sandbox_copy,
    grant: u32,
    control_group: bindings.Section,
    rebind: bindings.Id,
    reset_key: bindings.Id,
    scroll: i32,
    advice_action: usize,
    topic: u8,
};

const clay = @import("../clay.zig");
pub const Rect = clay.Rect;

pub const Hit = struct { action: Action, rect: Rect };
pub const Ui = struct {
    food_theme: @import("../../game/buildings/venue_design.zig").Style = .juniper,
    quote: @import("../management/estimate.zig").Cache = .{},
    at_title: bool = false,
    seed: ?u64 = null,
    browser: @import("../management/browser.zig").Browser = .{},
    settings: prefs.Preferences = .{},
    fps: u32 = 0,
    submissions: @import("frame_stats.zig").Stats = .{},
    performance: @import("frame_stats.zig").Watch = .{},
    scale: f32 = 1,
    mouse: Point = .{ -1, -1 },
    pressed: ?Action = null,
    panel: Panel = .none,
    at_desk: bool = false,
    desktop: office.State = .{},
    cards: @import("../office/solitaire.zig").Game = .{},
    pinball: @import("../office/pinball.zig").Game = .{},
    survival: @import("../../presentation/survival.zig").Ui = .{},
    park_control: @import("../management/report.zig").Ui = .{},
    challenge: @import("../management/scenario.zig").Ui = .{},
    awards: @import("../../game/progression/achievements.zig").State = .{},
    show_awards: bool = false,
    welcome: bool = false,
    mode: @import("../../game/progression/progress.zig").Mode = .park,
    notice_ui: @import("../management/advice.zig").Ui = .{},
    mission_best: u64 = 0,
    guests: @import("../management/guests.zig").Ui = .{},
    animal: @import("../../presentation/animal.zig").Ui = .{},
    relocating: ?@import("../../presentation/animal.zig").Choice = null,
    story_ui: @import("../../presentation/story.zig").Ui = .{},
    attack: @import("../../presentation/attack_bar.zig").State = .{},
    sense: @import("sense_card.zig").State = .{},
    counsel: @import("../management/counsel.zig").Ui = .{},
    reserve: @import("../../presentation/reserve.zig").Ui = .{},
    range: @import("../management/range.zig").State = .{},
    dev: @import("../management/development.zig").State = .{},
    max_scroll: ?usize = null,
    scroll_area: ?Rect = null,
    scroll_travel: f32 = 0,
    scroll_drag: ?struct { mouse_y: f32, start: usize, travel: f32, limit: usize } = null,

    topic: u8 = 0,
    menu: ?Page = null,
    menu_nav: @import("../management/menu_frame.zig").Navigation = .{},
    control_group: bindings.Section = .park_view,
    rebinding: ?bindings.Id = null,
    scroll: usize = 0,
    inspected: ?u32 = null,
    inspected_fence: ?u32 = null,
    has_cursor: bool = false,
    placing_owner: bool = false,
    walk_valid: bool = false,
    large_map: bool = false,
    measuring: bool = false,
    animal_count: usize = 0,
    hover_point: ?geo.Vec = null,
    from: ?geo.Vec = null,
    to: ?geo.Vec = null,
    hits: [384]Hit = undefined,
    used: usize = 0,
    map: minimap.Map = .{},
    unread: usize = 0,
    notice: [128]u8 = undefined,
    notice_len: usize = 0,
    news: park_hud.Feed = .{},
    fresh_notice: bool = false,
    tip: [720]u8 = undefined,
    tip_len: usize = 0,
    attendant: ?Text = null,
    speaker_surname: Text = "",
    observation: [176]u8 = undefined,
    observation_len: usize = 0,
    remaining: f32 = 0,
    intro: f32 = 0,
    walk_tips: f32 = 0,
    key_hints: @import("key_hints.zig").State = .{},
    encouragement: @import("../../presentation/walk.zig").Encouragement = .{},

    pub fn dragScroll(self: *Ui) void {
        const drag = self.scroll_drag orelse return;
        const delta = (self.mouse[1] - drag.mouse_y) / drag.travel;
        self.scroll = @intFromFloat(@round(std.math.clamp(f(drag.start) + delta * f(drag.limit), 0, f(drag.limit))));
    }

    pub fn modal(self: *const Ui, world: *const Simulation) bool {
        return self.welcome or self.challenge.modal(world);
    }

    pub fn usesFeed(self: *const Ui, world: *const Simulation) bool {
        return !self.at_desk and !world.scenario.mission() and (!world.isReserve() or !world.owner.active());
    }

    pub fn feedVisible(self: *const Ui, world: *const Simulation) bool {
        return self.menu == null and !self.welcome and !self.show_awards and world.story.talk == null and
            (self.attendant == null or self.remaining <= 0);
    }

    pub fn watchPerformance(self: *Ui, ns: u64, focused: bool, playing: bool) void {
        const low = self.settings.quality == 0 and !self.settings.custom;
        const active = playing and !self.at_title and !self.at_desk and !self.show_awards and self.menu == null;
        if (self.performance.sample(ns, focused, active, low)) |rate| {
            var buf: [100]u8 = undefined;
            const hint = std.fmt.bufPrint(&buf, "Averaging {d} FPS. For smoother play, try a lower preset in Menu > Graphics.", .{rate}) catch unreachable;
            self.news.post(hint, .info);
        }
    }

    pub fn message(self: *Ui, text: Text) void {
        self.attendant = null;
        self.speaker_surname = "";
        self.observation_len = 0;
        const n = @min(self.notice.len, text.len);
        @memcpy(self.notice[0..n], text[0..n]);
        self.notice_len = n;
        self.fresh_notice = !self.at_desk and self.menu == null and !self.at_title;
        self.remaining = 3;
    }
    pub fn hit(self: *const Ui, x: f32, y: f32) ?Hit {
        var i = self.used;
        while (i > 0) {
            i -= 1;
            const h = self.hits[i];
            if (h.rect.contains(x, y)) return h;
        }
        return null;
    }
    pub fn scrollBy(self: *Ui, delta: i32) void {
        const rows = if (self.menu == .controls) bindings.ids.len else if (self.panel == .dinosaurs) self.animal_count else 0;
        const visible: usize = if (self.menu == .controls) 8 else 7;
        self.scroll = @intCast(std.math.clamp(@as(i64, @intCast(self.scroll)) + delta, 0, @as(i64, @intCast(self.max_scroll orelse (rows -| visible)))));
    }
};

fn f(n: anytype) f32 {
    return @floatFromInt(n);
}

pub const Canvas = struct {
    ui: *Ui,
    mesh: *geo.Mesh,
    width: f32,
    height: f32,
    inset: f32 = 0,
    window: ?*workstation.Layer = null,

    pub fn bounds(c: Canvas) Rect {
        return .{ .w = c.width - c.inset, .h = c.height };
    }

    pub fn besideDock(c: Canvas) Canvas {
        if (c.window != null) return c;
        var panel = c;
        var panes: [2]Rect = undefined;
        // Windows open 8 px right of 0.3.1's dock plate (48 or 140 px
        // wide at x 10), at 16 px inside this canvas.
        clay.row(c.bounds(), 8, &.{ if (c.ui.settings.labels) 134 else 42, 0 }, &panes);
        panel.inset = panes[1].x;
        return panel;
    }

    pub fn tri(c: Canvas, a: Point, b: Point, d: Point, rgb: u32) !void {
        var rgba = geo.color(rgb);
        rgba[3] = -1;
        const verts = try c.mesh.vertices.addManyAsArray(c.mesh.allocator, 3);
        for (verts, [3]Point{ a, b, d }) |*v, pt| v.* = .{
            .pos = .{ 2 * (pt[0] + c.inset) / c.width - 1, 1 - 2 * pt[1] / c.height, 0 },
            .normal = .{ 0, 0, 0 },
            .color = rgba,
        };
    }

    pub fn quad(c: Canvas, a: Point, b: Point, d: Point, e: Point, rgb: u32) !void {
        try c.tri(a, b, d, rgb);
        try c.tri(a, d, e, rgb);
    }

    pub fn rect(c: Canvas, x: f32, y: f32, w: f32, h: f32, rgb: u32) !void {
        record.begin(.{ .kind = .rect, .x = x + c.inset, .y = y, .w = w, .h = h, .rgb = rgb });
        defer record.end();
        try c.quad(.{ x, y }, .{ x + w, y }, .{ x + w, y + h }, .{ x, y + h }, rgb);
    }

    pub fn box(c: Canvas, x: f32, y: f32, w: f32, h: f32, r: f32, rgb: u32) !void {
        record.begin(.{ .kind = .box, .x = x + c.inset, .y = y, .w = w, .h = h, .radius = r, .rgb = rgb });
        defer record.end();
        // Horizontal strips across the top and bottom quarter-circles.
        const arc = [_]f32{ 0, 0.38268343, 0.70710678, 0.92387953, 1 };
        for (1..arc.len) |i| {
            const dx0 = r * (1 - arc[i - 1]);
            const dx1 = r * (1 - arc[i]);
            const dy0 = r * (1 - arc[arc.len - i]);
            const dy1 = r * (1 - arc[arc.len - 1 - i]);
            for ([_]bool{ true, false }) |top| {
                const a = if (top) y + dy0 else y + h - dy0;
                const b = if (top) y + dy1 else y + h - dy1;
                try c.quad(.{ x + dx0, a }, .{ x + w - dx0, a }, .{ x + w - dx1, b }, .{ x + dx1, b }, rgb);
            }
        }
        if (h > r * 2) try c.rect(x, y + r, w, h - 2 * r, rgb);
    }

    /// The same premultiplied overlay path as the map. Give the sheet
    /// its own fill so the park remains visible through the paper.
    pub fn shade(c: Canvas, x: f32, y: f32, w: f32, h: f32, r: f32, rgb: u32, alpha: f32) !void {
        record.begin(.{ .kind = .shade, .x = x + c.inset, .y = y, .w = w, .h = h, .radius = r, .rgb = rgb, .alpha = alpha });
        defer record.end();
        const first = c.mesh.vertices.items.len;
        if (r > 0) try c.box(x, y, w, h, r, rgb) else try c.rect(x, y, w, h, rgb);
        c.opacity(first, alpha);
    }

    pub fn opacity(c: Canvas, first: usize, alpha: f32) void {
        for (c.mesh.vertices.items[first..]) |*v| v.normal = .{ alpha, 0, -1 };
    }

    pub const Snapped = struct { x: f32, y: f32, w: f32, h: f32, edge: f32 };

    pub fn snapRect(c: Canvas, x: f32, y: f32, w: f32, h: f32) Snapped {
        const s = if (c.ui.scale > 0) c.ui.scale else 1.0;
        const px0 = @round((x + c.inset) * s);
        const py0 = @round(y * s);
        const px1 = @round((x + c.inset + w) * s);
        const py1 = @round((y + h) * s);
        const bp = @max(1.0, @round(s));
        return .{
            .x = px0 / s - c.inset,
            .y = py0 / s,
            .w = @max(0, (px1 - px0) / s),
            .h = @max(0, (py1 - py0) / s),
            .edge = bp / s,
        };
    }

    pub fn outlinedBox(c: Canvas, x: f32, y: f32, w: f32, h: f32, r: f32, border: u32, fill: ?u32) !void {
        if (w <= 0 or h <= 0) return;
        const sr = c.snapRect(x, y, w, h);
        const s = if (c.ui.scale > 0) c.ui.scale else 1.0;
        const r_out = @min(@min(sr.w, sr.h) * 0.5, @max(sr.edge, @round(r * s) / s));
        {
            record.begin(.{ .kind = .box, .x = x + c.inset, .y = y, .w = w, .h = h, .radius = r, .rgb = border });
            defer record.end();
            try c.box(sr.x, sr.y, sr.w, sr.h, r_out, border);
        }
        if (fill) |inner_rgb| {
            if (sr.w > sr.edge * 2 and sr.h > sr.edge * 2) {
                record.begin(.{ .kind = .box, .x = x + 1 + c.inset, .y = y + 1, .w = @max(0, w - 2), .h = @max(0, h - 2), .radius = @max(0, r - 1), .rgb = inner_rgb });
                defer record.end();
                try c.box(sr.x + sr.edge, sr.y + sr.edge, sr.w - sr.edge * 2, sr.h - sr.edge * 2, @max(0, r_out - sr.edge), inner_rgb);
            }
        }
    }

    pub fn rule(c: Canvas, x: f32, y: f32, w: f32, h: f32, r: f32, rgb: u32) !void {
        return c.ruleAlpha(x, y, w, h, r, rgb, 1.0);
    }

    pub fn ruleAlpha(c: Canvas, x: f32, y: f32, w: f32, h: f32, r: f32, rgb: u32, alpha: f32) !void {
        record.begin(.{ .kind = .rule, .x = x + c.inset, .y = y, .w = w, .h = h, .radius = r, .rgb = rgb, .alpha = alpha });
        defer record.end();
        const sr = c.snapRect(x, y, w, h);
        const s = if (c.ui.scale > 0) c.ui.scale else 1.0;
        const e = sr.edge;
        const r0 = @min(@min(sr.w, sr.h) * 0.5, @max(e, @round(r * s) / s));
        const sx0 = sr.x;
        const sy0 = sr.y;
        const sw = sr.w;
        const sh = sr.h;
        const first = c.mesh.vertices.items.len;
        try c.rect(sx0 + r0, sy0, sw - 2 * r0, e, rgb);
        try c.rect(sx0 + r0, sy0 + sh - e, sw - 2 * r0, e, rgb);
        try c.rect(sx0, sy0 + r0, e, sh - 2 * r0, rgb);
        try c.rect(sx0 + sw - e, sy0 + r0, e, sh - 2 * r0, rgb);
        for ([_]f32{ -1, 1 }) |sx| for ([_]f32{ -1, 1 }) |sy| {
            const cx = if (sx < 0) sx0 + r0 else sx0 + sw - r0;
            const cy = if (sy < 0) sy0 + r0 else sy0 + sh - r0;
            var outer = Point{ cx + sx * r0, cy };
            var inner = Point{ cx + sx * (r0 - e), cy };
            inline for (1..7) |i| {
                const theta = std.math.pi * @as(f32, i) / 12;
                const dx = sx * @cos(theta);
                const dy = sy * @sin(theta);
                const next = Point{ cx + dx * r0, cy + dy * r0 };
                const inset = Point{ cx + dx * (r0 - e), cy + dy * (r0 - e) };
                try c.quad(outer, next, inset, inner, rgb);
                outer = next;
                inner = inset;
            }
        };
        if (alpha < 1.0) c.opacity(first, alpha);
    }

    pub fn scrollbar(c: Canvas, x: f32, y: f32, h: f32, visible: usize, content_len: usize) !usize {
        const ui = c.ui;
        const limit = content_len -| visible;
        ui.max_scroll = limit;
        ui.scroll = @min(limit, ui.scroll);
        if (limit == 0 or h <= 22) return ui.scroll;
        // Only this window owns the wheel. The map, dock and toolbar
        // remain independently usable alongside a long report.
        var i = ui.used;
        while (i > 0) {
            i -= 1;
            const hit = ui.hits[i];
            if (hit.action == .block and hit.rect.contains(x + c.inset, y)) {
                ui.scroll_area = hit.rect;
                break;
            }
        }
        const thumb = @max(22, h * f(visible) / f(content_len));
        const travel = h - thumb;
        const off = travel * f(ui.scroll) / f(limit);
        const step: i32 = @intCast(@max(1, visible -| 1));
        try c.box(x, y, 12, h, 3, sand);
        if (off > 0) _ = c.area(x, y, 12, off, .{ .scroll = -step });
        if (off < travel) _ = c.area(x, y + off + thumb, 12, travel - off, .{ .scroll = step });
        const hot = c.area(x, y + off, 12, thumb, .{ .scroll = 0 });
        try c.outlinedBox(x, y + off, 12, thumb, 3, teal, if (!hot and ui.scroll_drag == null) jade else null);
        ui.scroll_travel = travel;
        return ui.scroll;
    }

    /// 0.3.1's Plate (hud.gd): an ochre rule around a sand hairline and
    /// paper the park shows through slightly (PANE_ALPHA).
    pub fn plate(c: Canvas, x: f32, y: f32, w: f32, h: f32) !void {
        if (c.window) |layer| {
            record.begin(.{ .kind = .plate, .x = x + c.inset, .y = y, .w = w, .h = h, .radius = 8, .rgb = paper, .alpha = 0.92 });
            defer record.end();
            layer.window(c, x + c.inset, y, w, h);
            _ = c.area(x, y, w, h, .block);
            return office.frame(c, x, y, w, h);
        }
        const sr = c.snapRect(x, y, w, h);
        {
            record.begin(.{ .kind = .plate, .x = x + c.inset, .y = y, .w = w, .h = h, .radius = 8, .rgb = paper, .alpha = 0.92 });
            defer record.end();
            _ = c.area(x, y, w, h, .block);
            try c.shade(sr.x + sr.edge, sr.y + sr.edge, sr.w - 2 * sr.edge, sr.h - 2 * sr.edge, 7, paper, 0.92);
            try c.rule(sr.x + sr.edge, sr.y + sr.edge, sr.w - 2 * sr.edge, sr.h - 2 * sr.edge, 7, sand);
        }
        {
            record.begin(.{ .kind = .rule, .x = x + c.inset, .y = y, .w = w, .h = h, .radius = 8, .rgb = ochre, .alpha = 1.0 });
            defer record.end();
            try c.rule(sr.x, sr.y, sr.w, sr.h, 8, ochre);
        }
    }

    pub fn label(c: Canvas, x: f32, y: f32, s: []const u8, rgb: u32) !void {
        try font.draw(c.mesh, c.width, c.height, x + c.inset, y, s, rgb, 14, .sans);
    }

    pub fn area(c: Canvas, x: f32, y: f32, w: f32, h: f32, action: Action) bool {
        const r = Rect{ .x = x + c.inset, .y = y, .w = w, .h = h };
        record.leaf(.{ .kind = .area, .x = r.x, .y = y, .w = w, .h = h, .text = @tagName(action) });
        const u = c.ui;
        u.hits[u.used] = .{ .rect = r, .action = action };
        u.used += 1;
        return r.contains(u.mouse[0], u.mouse[1]);
    }

    fn bodyFace(c: Canvas) font.Face {
        return if (c.window != null or c.ui.at_desk) .sans else .body;
    }

    fn titleFace(c: Canvas) font.Face {
        return if (c.window != null) .sans else if (c.ui.at_desk) .serif else .heading;
    }

    pub fn bodyWidth(c: Canvas, s: Text, size: f32) f32 {
        return font.measure(s, size, c.bodyFace());
    }
    pub fn titleWidth(c: Canvas, s: Text, size: f32) f32 {
        return font.measure(s, size, c.titleFace());
    }
    pub fn text(c: Canvas, x: f32, y: f32, s: Text, size: f32, rgb: u32) !void {
        try font.draw(c.mesh, c.width, c.height, x + c.inset, y, s, rgb, size, c.bodyFace());
    }
    pub fn title(c: Canvas, x: f32, y: f32, s: Text, size: f32, rgb: u32) !void {
        try font.draw(c.mesh, c.width, c.height, x + c.inset, y, s, rgb, size, c.titleFace());
    }
    pub fn picture(c: Canvas, x: f32, y: f32, side: f32, id: Text) !void {
        try font.picture(c.mesh, c.width, c.height, x + c.inset, y, side, id);
    }

    // The caller chooses the text style for the entire row, column or set of
    // controls. A label slightly too long for its slot is set a little
    // smaller, on the same baseline, before it is cut short. Buttons keep one
    // size.
    fn bounded(c: Canvas, x: f32, top: f32, w: f32, s: Text, full: f32, rgb: u32, face: font.Face, alignment: enum { left, center, right, button }) !void {
        if (s.len == 0 or w <= 0) return;
        var size = full;
        var shown = font.prefix(s, w, size, face);
        for ([_]f32{ 0.94, 0.88, 0.83 }) |scale| {
            if (shown.text.len == s.len or alignment == .button) break;
            size = full * scale;
            shown = font.prefix(s, w, size, face);
        }
        const y = top + (full - size) * 0.8;
        const cut = shown.text.len < s.len;
        var suffix: f32 = 0;
        if (cut) {
            if (record.cut) |note| note(s, w, size);
            const slot = Rect{ .x = x + c.inset, .y = y - 3, .w = w, .h = size + 7 };
            if (c.ui.tip_len == 0 and slot.contains(c.ui.mouse[0], c.ui.mouse[1]))
                @import("../management/development.zig").hint(c, s);
            suffix = font.measure("…", size, face);
            if (suffix > w) return;
            shown = font.prefix(shown.text, w - suffix, size, face);
        }
        const gap = w - shown.width - suffix;
        const left = x + c.inset + switch (alignment) {
            .left => @as(f32, 0),
            .center, .button => gap / 2,
            .right => gap,
        };
        try font.draw(c.mesh, c.width, c.height, left, y, shown.text, rgb, size, face);
        if (cut) try font.draw(c.mesh, c.width, c.height, left + shown.width, y, "…", rgb, size, face);
    }

    pub fn line(c: Canvas, x: f32, y: f32, w: f32, s: Text, size: f32, rgb: u32) !void {
        try c.bounded(x, y, w, s, size, rgb, c.bodyFace(), .left);
    }

    pub fn titleLine(c: Canvas, x: f32, y: f32, w: f32, s: Text, size: f32, rgb: u32) !void {
        try c.bounded(x, y, w, s, size, rgb, c.titleFace(), .left);
    }

    pub fn right(c: Canvas, x: f32, y: f32, w: f32, s: Text, size: f32, rgb: u32) !void {
        try c.bounded(x, y, w, s, size, rgb, c.bodyFace(), .right);
    }

    pub fn centered(c: Canvas, x: f32, y: f32, w: f32, s: Text, size: f32, rgb: u32) !void {
        try c.bounded(x + 2, y, w - 4, s, size, rgb, c.bodyFace(), .center);
    }

    // A field edited at its end must keep the caret and newest character
    // together. Shrink the visible range by complete UTF-8 characters.
    pub fn editTail(c: Canvas, s: Text, w: f32, size: f32) Text {
        var visible = s;
        while (visible.len != 0 and c.bodyWidth(visible, size) > w) {
            const n = std.unicode.utf8ByteSequenceLength(visible[0]) catch 1;
            visible = visible[@min(visible.len, n)..];
        }
        return visible;
    }

    pub fn wrap(c: Canvas, rest: *Text, w: f32, size: f32) Text {
        const s = rest.*;
        const line_end = std.mem.findScalar(u8, s, '\n') orelse s.len;
        var n = font.prefix(s[0..line_end], w, size, c.bodyFace()).text.len;
        if (n == line_end and n < s.len) {
            rest.* = s[n + 1 ..];
            return std.mem.trimEnd(u8, s[0..n], " \r");
        }
        if (n < s.len and s[n] != ' ') {
            if (std.mem.lastIndexOfScalar(u8, s[0..n], ' ')) |space| n = space;
            // Always consume a code point, even in a sub-glyph column.
            if (n == 0) n = @min(s.len, std.unicode.utf8ByteSequenceLength(s[0]) catch 1);
        }
        rest.* = std.mem.trimStart(u8, s[n..], " ");
        return std.mem.trimEnd(u8, s[0..n], " ");
    }

    /// The width Godot gives a label: its advances, rounded as 0.3.1's
    /// text server does. Buttons add 9 px margins to it on both sides.
    pub fn labelWidth(s: Text, size: f32) f32 {
        return @ceil(font.measure(s, size, .body));
    }

    /// A 0.3.1 font size (Godot em pixels) as the capital height
    /// `font.draw` takes. Source Sans 3 capitals are 31/48 of the em.
    pub fn em(size: f32) f32 {
        return size * 31.0 / 48.0;
    }

    /// 0.3.1's theme default_font_size.
    pub const button_size: f32 = em(15);

    pub fn buttonLabel(c: Canvas, x: f32, y: f32, w: f32, h: f32, s: Text, rgb: u32) !void {
        const y0 = y + (h - button_size) / 2;
        if (h >= 34 and c.bodyWidth(s, button_size) > w - 4) {
            var rest = s;
            const first = c.wrap(&rest, w - 4, button_size);
            if (first.len < s.len and s[first.len] == ' ' and c.bodyWidth(rest, button_size) <= w - 4) {
                try c.centered(x, y0 - 8, w, first, button_size, rgb);
                return c.centered(x, y0 + 8, w, rest, button_size, rgb);
            }
        }
        try c.bounded(x + 2, y0, w - 4, s, button_size, rgb, c.bodyFace(), .button);
    }

    pub fn control(c: Canvas, rect_: Rect, s: Text, action: Action, on: bool) !void {
        try c.button(rect_.x, rect_.y, rect_.w, rect_.h, s, action, on);
    }

    pub fn button(c: Canvas, x: f32, y: f32, w: f32, h: f32, s: Text, action: Action, on: bool) !void {
        const hot = c.area(x, y, w, h, action);
        const down = hot and c.ui.pressed != null and std.meta.eql(c.ui.pressed.?, action);
        if (c.window != null) return office.button(c, x, y, w, h, s, on, hot, down);
        const solid = on or down;
        // 0.3.1's Button theme (hud.gd make_theme): outline, hover and solid.
        try c.outlinedBox(x, y, w, h, 3, teal, if (solid) null else if (hot) road_paint else paper);
        try c.buttonLabel(x, y, w, h, s, if (solid) paper else teal);
    }

    /// A button that stands apart from its neighbors (Matt, 2026-12-20:
    /// Play on an animal's card): solid ochre with a dark outline, lighter
    /// under the pointer, dark while pressed.
    pub fn featured(c: Canvas, rect_: Rect, s: Text, action: Action) !void {
        const x, const y, const w, const h = .{ rect_.x, rect_.y, rect_.w, rect_.h };
        const hot = c.area(x, y, w, h, action);
        const down = hot and c.ui.pressed != null and std.meta.eql(c.ui.pressed.?, action);
        if (c.window != null) return office.button(c, x, y, w, h, s, true, hot, down);
        try c.outlinedBox(x, y, w, h, 3, ink, if (down) ink else if (hot) 0xe0a84a else ochre);
        try c.buttonLabel(x, y, w, h, s, if (down) paper else ink);
    }

    pub fn paragraph(c: Canvas, x: f32, y: f32, w: f32, s: Text, max_lines: usize) !void {
        var rest = s;
        for (0..max_lines) |i| {
            if (rest.len == 0) break;
            try c.line(x, y + f(i) * 21, w, c.wrap(&rest, w, 12), 12, ink);
        }
    }
};
fn meter(c: Canvas, x: f32, y: f32, name: []const u8, value: f32, need: bool) !void {
    const level = @min(@max(value, 0), 1);
    const risk = if (need) level else 1 - level;
    const fill: u32 = if (risk >= 0.8) madder else if (risk >= 0.55) ochre else jade;
    try c.label(x, y, name, ink);
    try c.rect(x + 98, y + 3, 100, 8, sand);
    const amount = @round(level * 100);
    if (amount > 0) try c.rect(x + 98, y + 3, amount, 8, fill);
    var buf: [4]u8 = undefined;
    const percent = try std.fmt.bufPrint(&buf, "{d}%", .{@as(u8, @intFromFloat(amount))});
    try c.label(x + 254 - font.width(percent), y, percent, ink);
}

fn reason(buffer: []u8, name: []const u8) []const u8 {
    var len: usize = 0;
    for (name) |ch| {
        if (len + 2 > buffer.len) break;
        if (len > 0 and std.ascii.isUpper(ch)) {
            buffer[len] = ' ';
            len += 1;
        }
        buffer[len] = if (std.ascii.isAlphanumeric(ch)) std.ascii.toUpper(ch) else ' ';
        len += 1;
    }
    return buffer[0..len];
}

fn reticle(c: Canvas, feedback: Feedback) !u32 {
    const accent: u32 = switch (feedback) {
        .ready => teal,
        .applied => jade,
        .rejected => madder,
    };
    // The ground outline can be hidden by canopy. Leave a small fixed sight
    // at the orbit target as well, with its center clear to show the edit.
    const cx = @floor(c.width / 2);
    const cy = @floor(c.height / 2);
    for ([_]f32{ -11, 4 }) |offset| {
        try c.rect(cx + offset - 1, cy - 2, 9, 4, accent);
        try c.rect(cx + offset, cy - 1, 7, 2, paper);
        try c.rect(cx - 2, cy + offset - 1, 4, 9, accent);
        try c.rect(cx - 1, cy + offset, 2, 7, paper);
    }

    return accent;
}

fn caption(buf: []u8, name: []const u8, room: f32) []const u8 {
    var n: usize = 0;
    var w: f32 = 0;
    for (name) |byte| {
        const ch = if (std.ascii.isAlphanumeric(byte)) std.ascii.toUpper(byte) else ' ';
        if (ch == ' ' and (n == 0 or buf[n - 1] == ' ')) continue;
        w += font.advance(ch);
        if (w > room or n >= buf.len) break;
        buf[n] = ch;
        n += 1;
    }
    return buf[0..n];
}

// Whole dollars. A signed 64-bit balance takes at most 27 characters
// including separators.
pub fn dollars(buf: *[28]u8, value: i64) []const u8 {
    var n = @abs(value);
    var pos = buf.len;
    var digits: usize = 0;
    while (true) {
        if (digits != 0 and digits % 3 == 0) {
            pos -= 1;
            buf[pos] = ',';
        }
        pos -= 1;
        buf[pos] = '0' + @as(u8, @intCast(n % 10));
        digits += 1;
        n /= 10;
        if (n == 0) break;
    }
    pos -= 1;
    buf[pos] = '$';
    if (value < 0) {
        pos -= 1;
        buf[pos] = '-';
    }
    return buf[pos..];
}

fn figure(c: Canvas, x: f32, y: f32, w: f32, label: []const u8, value: i64) !void {
    var buf: [28]u8 = undefined;
    const amount = dollars(&buf, value);
    try c.label(x, y, label, ink);
    try c.label(x + w - font.width(amount), y, amount, if (value < 0) madder else teal);
}

fn total(c: Canvas, x: f32, y: f32, name: []const u8, count: u64) !void {
    var buf: [32]u8 = undefined;
    var number = try std.fmt.bufPrint(&buf, "{d}", .{count});
    if (font.width(number) + font.width(name) + 8 > 282) {
        var n = count;
        for ("KMBT") |unit| {
            n /= 1000;
            number = try std.fmt.bufPrint(&buf, "{d}{c}", .{ n, unit });
            if (font.width(number) + font.width(name) + 8 <= 282) break;
        }
    }
    try c.label(x, y, name, ink);
    try c.label(x + 282 - font.width(number), y, number, teal);
}

fn guestDetails(c: Canvas, g: visits.Guest, y: f32) !void {
    const x = clay.anchor(c.bounds().inset(margin, 0), 290, 280, .end, .start).x;
    try c.plate(x, y, 290, 274);
    var buf: [128]u8 = undefined;
    const left = x + 18;
    try c.label(left, y + 16, caption(&buf, g.age, 100), teal);
    const taste = caption(&buf, g.taste, 130);
    try c.label(left + 254 - font.width(taste), y + 16, taste, ink);
    try c.rect(left, y + 39, 254, 1, ochre);
    try meter(c, left, y + 51, "MOOD", g.rating, false);
    try c.box(x + 12, y + 73, 266, 28, 5, teal);
    try c.label(left + 5, y + 80, caption(&buf, g.thought, 244), paper);
    try meter(c, left, y + 112, "HUNGER", g.hunger, true);
    try meter(c, left, y + 136, "THIRST", g.thirst, true);
    try meter(c, left, y + 160, "BLADDER", g.bladder, true);
    try meter(c, left, y + 184, "ENERGY", g.energy, false);
    try c.rect(left, y + 209, 254, 1, sand);
    try figure(c, left, y + 221, 254, "TICKET", g.ticket);
    try figure(c, left, y + 245, 254, "SPENT", g.spent);
}

fn visitorCards(c: Canvas, report: visits.Report, paused: bool) !void {
    const y: f32 = margin + bar_height + 10;
    const x = clay.anchor(c.bounds().inset(margin, 0), 318, 300, if (report.guest != null) .start else .center, .start).x;
    const left = x + 18;
    const right = left + 282;
    const rows: f32 = if (report.guest != null) 172 else 49;
    try c.plate(x, y, 318, rows + 128);
    if (report.guest) |g| {
        var buf: [128]u8 = undefined;
        const id = try std.fmt.bufPrint(&buf, "PARTY #{d}", .{g.party});
        try c.label(left, y + 15, id, teal);
        const index = try std.fmt.bufPrint(&buf, "{d} OF {d}", .{ g.member + 1, g.size });
        try c.label(right - font.width(index), y + 15, index, ink);
        const home: []const u8 = if (g.tourist) "TOURIST" else "LOCAL";
        try c.label(left, y + 40, caption(&buf, g.group, 175), ink);
        try c.label(right - font.width(home), y + 40, home, ink);

        try c.box(x + 12, y + 64, 294, 56, 6, if (g.phase == .stranded) madder else teal);
        const phase = caption(&buf, switch (g.phase) {
            .transit => "BUS TRANSIT",
            .assisted => "MEDICAL",
            else => @tagName(g.phase),
        }, 138);
        try c.label(left + 5, y + 73, phase, paper);
        const clock: []const u8 = switch (g.phase) {
            .queuing => "WAIT",
            .riding, .serving => "LEFT",
            else => "VISIT",
        };
        const timer = try std.fmt.bufPrint(&buf, "{s} {d}S", .{ clock, g.seconds });
        if (font.width(timer) <= 138) try c.label(right - 5 - font.width(timer), y + 73, timer, paper);
        try c.label(left + 5, y + 97, caption(&buf, g.destination, 272), paper);
        try figure(c, left, y + 131, 282, "PARTY CASH", g.purse);
        try total(c, left, y + 155, "SPECIES SEEN", g.species);
        try guestDetails(c, g, y);
    } else {
        try c.label(left, y + 17, if (report.open) "WAITING FOR GUESTS" else "PARK CLOSED", teal);
    }
    const at = y + rows;
    try c.rect(left, at + 7, 282, 1, ochre);
    try c.label(left, at + 16, "PARK TOTALS", teal);
    try total(c, left, at + 39, "ADMITTED", report.stats.admissions);
    try total(c, left, at + 60, "PURCHASES", report.stats.purchases);
    try total(c, left, at + 81, "QUEUE JOINS", report.stats.queued);
    try total(c, left, at + 102, "TOURS", report.stats.tours);

    _ = paused;
    try controls(c, &.{ .{ "Previous party", .previous }, .{ "Next party", .next }, .{ "Next guest", .member }, .{ "Finances", .{ .key = 'f' } }, .{ "Done", .close } });
}

test "plates append unlit clip-space triangles and leave the world untouched" {
    const t = std.testing;
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    const defaults: Info = .{ .guests = 213, .dinos = 17, .tick = 6840, .speed = 1, .paused = false, .following = null };
    try mesh.tri(.{ 0, 0, 1 }, .{ 1, 0, 1 }, .{ 0, 1, 1 }, paper);
    const world = mesh.vertices.items[0..3].*;
    try add(&mesh, 0, 720, defaults);
    try t.expectEqual(3, mesh.vertices.items.len);
    try add(&mesh, 1280, 720, defaults);
    try t.expectEqualDeep(world, mesh.vertices.items[0..3].*);
    const ordinary = mesh.vertices.items.len;
    try t.expect(ordinary > 3);
    var detail = defaults;
    detail.following = 12;
    detail.health = 0.91;
    detail.thirst = 0.67;
    detail.hunger = 0.89;
    detail.speed = 4;
    mesh.clear();
    try add(&mesh, 1280, 720, detail);
    try t.expect(mesh.vertices.items.len > ordinary);

    detail.guests = std.math.maxInt(usize);
    detail.dinos = detail.guests;
    detail.tick = std.math.maxInt(u64);
    detail.following = std.math.maxInt(u32);
    detail.health = 1.2;
    detail.thirst = -0.01;
    detail.paused = true;
    const sizes = [_][2]u32{ .{ 160, 90 }, .{ 320, 240 }, .{ 799, 423 }, .{ 1280, 720 }, .{ 1920, 1080 }, .{ 3840, 2160 } };
    for ([_]Info{ defaults, detail }) |info| {
        for (sizes) |size| {
            mesh.clear();
            try add(&mesh, size[0], size[1], info);
            try t.expect(mesh.vertices.items.len > 0 and mesh.vertices.items.len % 3 == 0);
            for (mesh.vertices.items) |v| {
                try t.expectEqual(@as(f32, -1), v.color[3]);
                try t.expectEqual(@as(f32, 0), v.pos[2]);
                try t.expect(@abs(v.pos[0]) <= 1 and @abs(v.pos[1]) <= 1);
                if (v.normal[2] == -1) {
                    try t.expect(v.normal[0] >= 0 and v.normal[0] <= 1);
                } else try t.expect(v.normal[2] == 0 or v.normal[2] == 1 or v.normal[2] == 2);
            }
        }
    }
}

test "editing coordinates and error labels stay on the screen" {
    const t = std.testing;
    var bytes: [40]u8 = undefined;
    try t.expectEqualStrings("OCCUPIED BY RESIDENT", reason(&bytes, "OccupiedByResident"));
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    var info = Info{
        .guests = 0,
        .dinos = 0,
        .tick = 0,
        .speed = 1,
        .paused = false,
        .following = null,
        .editing = .{
            .x = 1023,
            .z = 1023,
            .brush = .{ .tool = .high_fence, .title = "HIGH FENCE", .edge = true },
            .vertical = true,
            .feedback = .ready,
        },
    };
    const sizes = [_][2]u32{ .{ 160, 90 }, .{ 320, 240 }, .{ 800, 450 }, .{ 1280, 720 } };
    for ([_]Feedback{ .ready, .applied, .{ .rejected = "OccupiedByResident" }, .{ .rejected = "Unsupported_Values!123" } }) |status| {
        info.editing.?.feedback = status;
        for (sizes) |size| {
            mesh.clear();
            try add(&mesh, size[0], size[1], info);
            try t.expect(mesh.vertices.items.len > 0 and mesh.vertices.items.len % 3 == 0);
            for (mesh.vertices.items) |v| {
                try t.expect(@abs(v.pos[0]) <= 1 and @abs(v.pos[1]) <= 1);
            }
        }
    }
}

test "construction labels fit small screens, long names and unsupported catalog punctuation" {
    const t = std.testing;
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    var info = Info{
        .guests = 0,
        .dinos = 0,
        .tick = 12,
        .speed = 1,
        .paused = false,
        .following = null,
        .editing = .{ .x = 1023, .z = 1023, .brush = .{ .tool = .path, .title = "PATH" }, .vertical = false, .feedback = .ready },
        .building = .{ .site = .{ .x = 1023, .z = 1023 }, .name = "R&D Workshop – Museum Annex With A Long Custom Name And Unusual Punctuation", .size = .{ 1, 1 }, .mode = .build, .cost = 200_000_000, .open = true },
    };
    const sizes = [_][2]u32{ .{ 160, 90 }, .{ 230, 120 }, .{ 320, 240 }, .{ 800, 450 }, .{ 1280, 720 } };
    for ([_]Feedback{ .ready, .applied, .{ .rejected = "BuildingSiteBlockedByResidentsOnPath" } }) |status| {
        info.editing.?.feedback = status;
        if (status == .applied) info.building.?.due = 332;
        for (sizes) |size| {
            mesh.clear();
            try add(&mesh, size[0], size[1], info);
            try t.expect(mesh.vertices.items.len > 0);
            for (mesh.vertices.items) |v| try t.expect(@abs(v.pos[0]) <= 1 and @abs(v.pos[1]) <= 1);
        }
    }
}

test "cash badge and ledger always show whole dollars" {
    const check = std.testing.expectEqualStrings;
    var buf: [28]u8 = undefined;
    try check("$999,999", dollars(&buf, 999_999));
    try check("$1,000,000", dollars(&buf, 1_000_000));
    try check("$1,100,000", dollars(&buf, 1_100_000));
    try check("-$1,150,000", dollars(&buf, -1_150_000));
    try check("$999,950,000", dollars(&buf, 999_950_000));
    try check("$2,532,000,000", dollars(&buf, 2_532_000_000));
    try check("$1,100,000", dollars(&buf, 1_100_000));
}

test "finance panel and cash badge handle negative and large balances on narrow windows" {
    const t = std.testing;
    var buf: [28]u8 = undefined;
    try t.expectEqualStrings("$0", dollars(&buf, 0));
    try t.expectEqualStrings("-$1,200", dollars(&buf, -1200));
    try t.expectEqualStrings("-$9,223,372,036,854,775,808", dollars(&buf, std.math.minInt(i64)));
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    var info = Info{
        .guests = 128,
        .dinos = 12,
        .tick = 42,
        .speed = 1,
        .paused = false,
        .following = null,
        .cash = std.math.minInt(i64),
        .finances = .{
            .day = std.math.maxInt(u64),
            .cash = std.math.minInt(i64),
            .debt = 250000,
            .income = 0,
            .expenses = std.math.maxInt(i64),
            .profit = std.math.minInt(i64),
            .last_profit = std.math.maxInt(i64),
            .quote = .{ .name = "Resort & Grill With A Very Long Title", .price = 4_000_000, .meal = true },
            .feedback = .ready,
        },
    };
    const sizes = [_][2]u32{ .{ 160, 90 }, .{ 230, 120 }, .{ 320, 240 }, .{ 800, 450 }, .{ 1280, 720 } };
    for ([_]Feedback{ .ready, .{ .rejected = "NotEnoughCash" } }) |status| {
        info.finances.?.feedback = status;
        if (status == .rejected) info.finances.?.quote = .{ .name = "Child ticket", .price = 150, .share = 0.5 };
        for (sizes) |size| {
            mesh.clear();
            try add(&mesh, size[0], size[1], info);
            try t.expect(mesh.vertices.items.len > 0);
            for (mesh.vertices.items) |v| try t.expect(@abs(v.pos[0]) <= 1 and @abs(v.pos[1]) <= 1);
        }
    }
}

test "guest inspector cards and totals stay visible at small sizes with zero or many visitors" {
    const t = std.testing;
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    var info = Info{
        .guests = 0,
        .dinos = 3,
        .tick = 0,
        .speed = 2,
        .paused = false,
        .following = null,
        .cash = 2_000,
        .visitors = .{ .stats = .{ .admissions = std.math.maxInt(u32), .queued = std.math.maxInt(u64), .purchases = std.math.maxInt(u64) }, .open = false },
    };
    const sizes = [_][2]u32{ .{ 160, 90 }, .{ 230, 120 }, .{ 320, 240 }, .{ 800, 450 }, .{ 1280, 720 }, .{ 3840, 2160 } };
    for (0..5) |i| {
        info.visitors.?.open = i != 0;
        if (i == 2) info.visitors.?.guest = .{
            .party = std.math.maxInt(u32),
            .member = 4,
            .size = 5,
            .group = "single_parent",
            .tourist = true,
            .age = "senior",
            .taste = "learner",
            .purse = std.math.maxInt(u32),
            .ticket = 1_000_000,
            .spent = 4_000_000,
            .phase = .stranded,
            .destination = "An unusually long guest destination – near the visitor center",
            .seconds = std.math.maxInt(u64),
            .species = 255,
            .hunger = 0.75,
            .thirst = 0.01,
            .energy = 1,
            .bladder = 0.99,
            .rating = 0.23,
            .thought = "no_restroom",
            .visible = true,
            .position = .{ 1, 2, 3 },
        };
        if (i == 3) info.visitors.?.guest.?.phase = .transit;
        if (i == 4) info.visitors.?.guest.?.phase = .assisted;
        for (sizes) |size| {
            mesh.clear();
            try add(&mesh, size[0], size[1], info);
            try t.expect(mesh.vertices.items.len > 0);
            for (mesh.vertices.items) |v| try t.expect(@abs(v.pos[0]) <= 1 and @abs(v.pos[1]) <= 1);
        }
    }
}

test "staff panel fits narrow windows with no jobs, a full bus and fixed staffing" {
    const t = std.testing;
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    var info = Info{
        .guests = 23,
        .dinos = 3,
        .tick = 370,
        .speed = 1,
        .paused = true,
        .following = null,
        .cash = -1_000,
        .roster = .{
            .role = .guest_services,
            .wage = 100,
            .capacity = 0,
            .filled = 0,
            .bill = .{ .beds = 32, .lodged = 32, .commuters = 9, .transport = 1350, .crew_wages = 4930 },
            .orders = 1024,
            .lines = 12,
            .aboard = 200,
            .boardings = std.math.maxInt(u64),
            .tours = 100,
            .feedback = .ready,
        },
    };
    for (0..3) |page| {
        const report = &info.roster.?;
        if (page == 1) {
            report.role = .bus_depot;
            report.capacity = 10;
            report.filled = 9;
            report.feedback = .{ .rejected = "CannotDismissOccupiedVehicle" };
            report.worker = .{
                .role = .bus,
                .number = 9,
                .lot = 200,
                .phase = .driving,
                .task = .patrol,
                .shift = 0,
                .seconds = 18,
                .handover = true,
                .blocked = false,
                .seats = 24,
                .trips = 500,
                .finished = 0,
                .vehicle = true,
                .position = .{ 1, 2, 3 },
            };
        }
        if (page == 2) {
            report.role = null;
            report.feedback = .ready;
            report.worker.?.role = .medic;
            report.worker.?.shift = null;
            report.worker.?.phase = .outbound;
            report.worker.?.task = .medical;
        }
        for ([_][2]u32{ .{ 160, 90 }, .{ 230, 120 }, .{ 800, 450 }, .{ 3840, 2160 } }) |size| {
            mesh.clear();
            try add(&mesh, size[0], size[1], info);
            try t.expect(mesh.vertices.items.len > 0);
            for (mesh.vertices.items) |v| try t.expect(@abs(v.pos[0]) <= 1 and @abs(v.pos[1]) <= 1);
        }
    }
}
const Control = struct { Text, Action };
fn controls(c: Canvas, items: []const Control) !void {
    const strip = clay.anchor(c.bounds().inset(16, 16), @min(c.width - 32, f(items.len) * 132 + 14), 56, .center, .end);
    try c.plate(strip.x, strip.y, strip.w, strip.h);
    var tabs: [16]Rect = undefined;
    const sizes: [tabs.len]f32 = @splat(0);
    clay.row(strip.inset(10, 10), 6, sizes[0..items.len], tabs[0..items.len]);
    for (items, tabs[0..items.len], 0..) |item, cell, i| try c.control(cell, item[0], item[1], i + 1 == items.len);
}

fn animalCard(c: Canvas, info: Info, id: u32, world: ?*Simulation, orbit: Orbit) !void {
    var buf: [80]u8 = undefined;
    var name: Text = "Dinosaur";
    var art: Text = "dino_triceratops";
    var id_buf: [128]u8 = undefined;
    if (world) |w| if (orbit.follow) |slot| {
        const model = @import("../../game/dinosaurs/hatch.zig").modelOf(w.population.?.herd.plans[slot].growth);
        if (w.catalog) |*cat| {
            for (cat.data().species) |s| if (std.mem.eql(u8, s.model, model orelse "")) {
                name = s.name;
                art = print(&id_buf, "dino_{s}", .{s.id}) catch "";
                break;
            };
        } else if (model) |kind| {
            name = kind;
            art = "";
        }
    };
    try c.plate(16, 90, 306, 242);
    try c.picture(30, 101, 66, art);
    try c.centered(93, 119, 165, name, 15, teal);
    try c.centered(93, 145, 165, try print(&buf, "Animal #{d}", .{id}), 11, ink);
    try c.button(266, 104, 40, 32, "X", .close, false);
    try meter(c, 42, 185, "Health", info.health, false);
    try meter(c, 42, 214, "Hunger", info.hunger, true);
    try meter(c, 42, 243, "Thirst", info.thirst, true);
    try c.button(32, 278, 274, 38, "Follow next animal", .animals, true);
}

// The dimmed scenery behind the menu must use the same shelf as live play.
fn constructionBar(c: Canvas, info: Info, w: *Simulation, tools: ?*const Tools) !void {
    if (w.isReserve()) try @import("../management/range.zig").draw(c, info, w, tools) else try @import("../palette.zig").draw(c, info, w, tools);
}

pub fn render(ui: *Ui, mesh: *geo.Mesh, width: u32, height: u32, info: Info, world: ?*Simulation, orbit: Orbit, tools: ?*const Tools) !void {
    ui.used = 0;
    ui.max_scroll = null;
    ui.scroll_area = null;
    ui.scroll_travel = 0;
    ui.tip_len = 0;
    ui.attack.showing = false;
    if (width < 160 or height < 90) return;
    const menu = ui.show_awards or ui.menu != null;
    // 1:1 at 0.3.1's 1600x900 viewport, larger only on taller screens.
    const density = @max(1, @min(2, f(height) / 900));
    ui.scale = @min(ui.settings.scale * density, f(width) / 900, f(height) / @as(f32, if (menu) 622 else 580));
    const c = Canvas{ .mesh = mesh, .width = f(width) / ui.scale, .height = f(height) / ui.scale, .ui = ui };
    ui.map.layers.following = orbit.follow != null or ui.range.tracking != null or (info.roster != null and info.roster.?.on_map) or
        (info.visitors != null and info.visitors.?.guest != null and ui.guests.page != .list);
    if (ui.at_desk and ui.menu == null and world != null and world.?.owner.mode == .room and !ui.modal(world.?) and world.?.story.talk == null)
        return workstation.draw(c, world.?, info, orbit);
    if (world) |w| if (!w.owner.active() and !w.scenario.mission() and ui.menu == null and !ui.show_awards)
        try @import("ruler.zig").selection(c, orbit, w, info);
    if ((ui.show_awards or ui.menu != null) and world != null and !world.?.owner.active() and !world.?.scenario.mission()) {
        try park_hud.status(c, info, world);
        try park_hud.dock(c, info, world);
        try park_hud.navigation(c, world.?, orbit, info.editing != null);
        try constructionBar(c, info, world.?, tools);
        ui.tip_len = 0;
        ui.used = 0;
        ui.max_scroll = null;
        ui.scroll_area = null;
        ui.scroll_travel = 0;
    }
    if (ui.show_awards) {
        try @import("../management/scenario.zig").browse(c);
    } else if (ui.menu != null) {
        _ = c.area(0, 0, c.width, c.height, .block);
        try @import("../management/menu.zig").draw(c, world);
    } else if (world != null and ui.challenge.modal(world.?)) {
        try @import("../management/scenario.zig").dialog(c, world.?);
    } else if (world != null and world.?.scenario.mission() and world.?.scenario.status == .running) {
        try @import("../../presentation/mission.zig").draw(c, world.?);
    } else if (world != null and @import("../../game/player/played_animal.zig").active(world.?)) {
        try park_hud.status(c, info, world);
        try @import("mission_hud.zig").animalOnly(c, world.?);
    } else if (world != null and world.?.owner.active()) {
        const w = world.?;
        try park_hud.status(c, info, world);
        if (ui.panel == .none and info.finances == null and info.visitors == null and info.roster == null and w.story.talk == null)
            try park_hud.navigation(c, w, orbit, false);
        try @import("../../presentation/walk.zig").panel(c, w);
        try management(c, w, info);
    } else {
        try park_hud.status(c, info, world);
        if (world) |w| if (w.scenario.status == .editing and ui.panel == .none and info.visitors == null and info.roster == null and info.finances == null) try @import("../management/mission_editor.zig").draw(c, w, orbit);
        try park_hud.dock(c, info, world);
        if (world) |w| {
            try park_hud.navigation(c, w, orbit, info.editing != null);
            if (info.editing) |sel| {
                if (!ui.has_cursor) _ = try reticle(c, sel.feedback);
            }
            try constructionBar(c, info, w, tools);
        }
        // A tool's own hint stays beside Finances or Staff (item-151).
        if (world != null and (info.finances != null or info.roster != null)) {
            if (ui.placing_owner) try @import("../../presentation/walk.zig").hint(c);
            if (ui.measuring) try @import("ruler.zig").draw(c, orbit);
        }
        if (info.finances) |r| {
            try @import("../management/accounts.zig").draw(c, r, world);
        } else if (info.visitors) |v| {
            if (world) |w| try @import("../management/guests.zig").draw(c, w, v) else try visitorCards(c, v, info.paused);
        } else if (info.roster) |r| {
            try staff.draw(c, r, world);
        } else {
            if (world) |w| {
                if (ui.panel == .none and info.editing == null and info.following == null) {
                    if (ui.range.tracking) |n| try @import("../../presentation/livestock.zig").draw(c, w, n);
                }
                if (ui.placing_owner) try @import("../../presentation/walk.zig").hint(c);
                if (ui.measuring) try @import("ruler.zig").draw(c, orbit);
                try panels(c, w);
            }
            if (info.following) |id| if (ui.panel == .none) {
                if (world != null and world.?.catalog != null) try @import("../../presentation/animal.zig").draw(c, info, world.?, orbit) else try animalCard(c.besideDock(), info, id, world, orbit);
            };
            if (ui.relocating != null) {
                const x = clay.anchor(c.bounds(), 374, 39, .center, .end).x;
                try c.plate(x, c.height - 106, 374, 39);
                try c.centered(x, c.height - 93, 374, "Right-click the destination   •   Esc to cancel", 13, teal);
            }
        }
    }
    if (!ui.show_awards and ui.menu == null) if (world) |w| {
        if (w.story.talk != null) {
            _ = c.area(0, 0, c.width, c.height, .block);
            try @import("../../presentation/story.zig").dialog(c, w);
        } else {
            try @import("../../presentation/story.zig").encounter(c, w);
            try @import("../../presentation/attack_bar.zig").draw(c, w, orbit);
        }
    };
    const use_feed = world != null and ui.usesFeed(world.?);
    if (ui.fresh_notice) {
        if (use_feed and ui.remaining > 0 and ui.attendant == null) ui.news.post(ui.notice[0..ui.notice_len], .info);
        ui.fresh_notice = false;
    }
    if (use_feed and ui.feedVisible(world.?))
        try park_hud.messages(c, world.?);
    if (world) |w| {
        if (!w.isReserve() and !ui.at_title and !ui.welcome and !ui.show_awards and ui.menu == null and ui.panel == .none and
            info.following == null and info.finances == null and info.visitors == null and info.roster == null and w.story.talk == null and
            !ui.challenge.modal(w) and info.can_build and !w.owner.active() and !@import("../../game/player/played_animal.zig").active(w))
            try @import("adviser_cards.zig").draw(c, w);
    }
    if (world) |w| if (!menu and !ui.welcome and ui.panel == .none and w.story.talk == null and !ui.challenge.modal(w) and
        (!w.scenario.mission() or w.scenario.status == .running))
        try @import("key_hints.zig").draw(c, w);
    if (ui.welcome) if (world) |w| try @import("../management/welcome.zig").draw(c, w);
    if (ui.remaining > 0 and ui.attendant != null and ui.panel == .none and ui.menu == null) {
        try replyCaption(c);
    } else if (ui.remaining > 0 and ui.attendant == null and (!use_feed or ui.menu != null or ui.show_awards)) {
        const y = if (ui.menu != null) c.height - 39 else if (ui.panel != .none) c.height - 101 else if (world != null and (world.?.story.moby.active() or ui.attack.showing)) @as(f32, 157) else 85;
        // Keep the minimap and the reports' scroll tracks clear.
        const x = clay.anchor(c.bounds(), 400, 34, .center, .start).x;
        try c.box(x, y, 400, 34, 8, teal);
        try c.centered(x, y + 10, 400, ui.notice[0..ui.notice_len], 13, paper);
    }
    if (menu or (!ui.welcome and (world == null or world.?.story.talk == null)))
        try @import("../management/development.zig").tooltip(c);
}

fn captionLines(c: Canvas, words: Text, width: f32, size: f32, color: u32, pos: ?[2]f32) !f32 {
    var rest = words;
    var height: f32 = 0;
    while (rest.len != 0) {
        const line = c.wrap(&rest, width, size);
        if (pos) |at| try c.text(at[0], at[1] + height, line, size, color);
        height += size + 6;
    }
    return height;
}

/// Fit a two-part greeting and the employee's optional park observation
/// without clipping either sentence or obscuring the use prompt below.
pub fn replyCaption(c: Canvas) !void {
    const ui = c.ui;
    const first = ui.attendant orelse return;
    var buf: [128]u8 = undefined;
    const title = if (ui.speaker_surname.len == 0) first else try std.fmt.bufPrint(&buf, "{s} {s}", .{ first, ui.speaker_surname });
    const words = ui.notice[0..ui.notice_len];
    const fact = ui.observation[0..ui.observation_len];
    const width = @min(654, @max(1, c.bounds().w - 28));
    const inner = @max(1, width - 30);
    const body = try captionLines(c, words, inner, 13, ink, null);
    const extra = if (fact.len == 0) 0 else 5 + try captionLines(c, fact, inner, 12, teal, null);
    const panel = clay.anchor(c.bounds(), width, 43 + body + extra, .center, .start);
    const x = panel.x + 15;
    const y: f32 = 68;
    try c.plate(panel.x, y, panel.w, panel.h);
    try c.title(x, y + 10, title, 15, teal);
    _ = try captionLines(c, words, inner, 13, ink, .{ x, y + 35 });
    if (fact.len != 0) _ = try captionLines(c, fact, inner, 12, teal, .{ x, y + 40 + body });
}

fn add(mesh: *geo.Mesh, width: u32, height: u32, info: Info) !void {
    var ui = Ui{};
    try render(&ui, mesh, width, height, info, null, .{ .target = @splat(0), .distance = 20, .extent = 256 }, null);
}

test "overlapping panels own pointer events, preserving press identity" {
    var ui = Ui{};
    const c = Canvas{ .mesh = undefined, .width = 900, .height = 580, .ui = &ui };
    _ = c.area(0, 0, 90, 65, .menu);
    _ = c.area(25, 25, 30, 30, .block);
    try std.testing.expect(ui.hit(10, 10).?.action == .menu);
    try std.testing.expect(ui.hit(25, 25).?.action == .block);
    try std.testing.expect(ui.hit(90, 10) == null);
}

pub fn management(c: Canvas, w: *Simulation, info: Info) !void {
    if (c.ui.show_awards) return @import("../management/scenario.zig").browse(c);
    if (info.finances) |r| {
        try @import("../management/accounts.zig").draw(c, r, w);
    } else if (info.visitors) |v| {
        try @import("../management/guests.zig").draw(c, w, v);
    } else if (info.roster) |r| {
        try staff.draw(c, r, w);
    } else try panels(c, w);
}

fn panels(c: Canvas, w: *Simulation) !void {
    switch (c.ui.panel) {
        .none, .inventory, .office, .solitaire, .pinball => {},
        .reserve => try @import("../../presentation/reserve.zig").draw(c.besideDock(), w),
        .dinosaurs => try @import("../management/hatchery.zig").draw(c.besideDock(), w),
        .feedback => try @import("../management/report.zig").feedback(c, w),
        .report => try @import("../management/report.zig").draw(c, w),
        .inspection => try @import("../management/inspection.zig").draw(c, w),
        .paleo => try @import("../management/paleo.zig").draw(c.besideDock(), w),
        .engineering => try @import("../management/development.zig").engineering(c.besideDock(), w),
        .goals => if (w.progress.mode == .park) try @import("../../presentation/story.zig").goals(c.besideDock(), w) else try @import("../management/development.zig").goals(c.besideDock(), w),
        .advice, .marketing => try @import("../management/counsel.zig").draw(c.besideDock(), w),
        .journal => if (w.progress.mode == .park or w.isReserve()) try @import("../../presentation/story.zig").journal(c.besideDock(), w) else try @import("../management/advice.zig").draw(c.besideDock(), w),
        .notices => try @import("../management/advice.zig").draw(c.besideDock(), w),
    }
}

fn noticeTestWorld() Simulation {
    return .{ .allocator = std.testing.allocator, .input = undefined, .time = undefined, .visitors = undefined, .population = null, .scenery = undefined };
}

test "walking prompt follows the bound drive key independently of use" {
    const t = std.testing;
    var w = noticeTestWorld();
    w.owner.mode = .foot;
    var ui = Ui{ .walk_tips = 3 };
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    const c = Canvas{ .ui = &ui, .mesh = &mesh, .width = 900, .height = 580 };
    try park_hud.messages(c, &w);
    const original = mesh.vertices.items.len;
    mesh.clear();
    try ui.settings.shortcuts.bind(.drive, ' ');
    try park_hud.messages(c, &w);
    // The drive label now contains five letters instead of one.
    try t.expect(mesh.vertices.items.len > original);
}

test "park notices keep distinct alerts, severity and click feedback without replaying history" {
    const t = std.testing;
    const notify = @import("../management/advice.zig").notify;
    var w = noticeTestWorld();
    var ui = Ui{};
    const log = &w.events.log;
    log.record(.{ .kind = .park_closed, .tick = 0 });
    notify(&ui, &w);
    ui.message("Follow the ranger.");
    log.record(.{ .kind = .lightning, .tick = 1 });
    log.record(.{ .kind = .rescued, .tick = 1 });
    log.record(.{ .kind = .fence_broken, .tick = 1 });
    log.record(.{ .kind = .lightning, .tick = 1 });
    log.record(.{ .kind = .park_opened, .tick = 1 });
    notify(&ui, &w);
    const lines = &ui.news.lines;
    try t.expect(lines[3].life == 0 and lines[4].level == .alert and lines[5].level == .warning and lines[6].level == .good);
    try t.expectEqualStrings("The park is open.", lines[6].bytes[0..lines[6].len]);
    try t.expect(ui.fresh_notice);
    try t.expectEqualStrings("Follow the ranger.", ui.notice[0..ui.notice_len]);
    try t.expectEqual(5, log.unread);
    ui.news.advance(2);
    notify(&ui, &w);
    try t.expectEqual(8, lines[6].life);
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    try park_hud.messages(.{ .ui = &ui, .mesh = &mesh, .width = 900, .height = 580 }, &w);
    for ([_]u32{ 0x913523, 0x6b5139, 0x205644 }) |rgb| {
        const color = geo.color(rgb);
        for (mesh.vertices.items) |v| {
            if (std.mem.eql(f32, v.color[0..3], color[0..3])) break;
        } else return error.MissingSeverityColor;
    }
}

test "park notices wait behind conversations, ignore read entries and preserve single-line flashes" {
    const t = std.testing;
    const notify = @import("../management/advice.zig").notify;
    var w = noticeTestWorld();
    var ui = Ui{ .attendant = "Dave", .remaining = 2 };
    const log = &w.events.log;
    notify(&ui, &w);
    log.record(.{ .kind = .day, .tick = 1 });
    log.read();
    log.record(.{ .kind = .park_opened, .tick = 2 });
    notify(&ui, &w);
    try t.expectEqual(0, ui.news.lines[6].life);
    ui.remaining = 0;
    notify(&ui, &w);
    try t.expect(ui.news.lines[5].life == 0 and ui.news.lines[6].level == .good);
    ui.news.advance(10);
    w.progress.mode = .reserve;
    w.owner.mode = .foot;
    ui.message("Walking.");
    log.record(.{ .kind = .fence_broken, .tick = 3 });
    log.record(.{ .kind = .lightning, .tick = 3 });
    notify(&ui, &w);
    try t.expectEqualStrings("Walking.", ui.notice[0..ui.notice_len]);
    ui.remaining = 0;
    notify(&ui, &w);
    try t.expectEqualStrings("A fence is down.", ui.notice[0..ui.notice_len]);
    try t.expectEqual(0, ui.news.lines[6].life);
}

test "buttons keep the same glyph height across widths, heights and states" {
    const t = std.testing;
    var ui = Ui{};
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    var c = Canvas{ .ui = &ui, .mesh = &mesh, .width = 900, .height = 580 };
    var layer = workstation.Layer.begin(c);
    for ([_]bool{ false, true }) |desk| {
        ui.at_desk = desk;
        c.window = if (desk) &layer else null;
        ui.mouse = .{ 114, 26 };
        ui.pressed = .close;
        mesh.clear();
        try c.text(0, 0, "M", Canvas.button_size, ink);
        try c.button(0, 16, 100, 24, "M", .menu, false);
        try c.button(104, 16, 48, 30, "MMMMMMM", .close, false);
        try c.button(156, 16, 60, 40, "MM MM", .menu, true);
        try @import("../management/development.zig").disabled(c, 220, 16, 95, "MM", "");
        if (desk) try t.expectEqualStrings("MMMMMMM", ui.notice[0..ui.notice_len]) else try t.expectEqualStrings("MMMMMMM", ui.tip[0..ui.tip_len]);
        ui.tip_len = 0;
        const v = mesh.vertices.items;
        const height = v[0].pos[1] - v[2].pos[1];
        var glyphs: usize = 0;
        for (v, 0..) |vertex, i| {
            if (vertex.normal[2] != 2 or i % 6 != 0 or vertex.normal[0] != v[0].normal[0] or vertex.normal[1] != v[0].normal[1]) continue;
            try t.expectApproxEqAbs(height, vertex.pos[1] - v[i + 2].pos[1], 0.000001);
            glyphs += 1;
        }
        try t.expectEqual(10, glyphs);
    }
}

test "narrow fixed-size labels preserve UTF-8, full hover text and the editing tail" {
    const t = std.testing;
    var ui = Ui{ .mouse = .{ 42, 42 } };
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    const c = Canvas{ .ui = &ui, .mesh = &mesh, .inset = 30, .width = 900, .height = 580 };
    const s = "ÉtéÉté";
    const room = c.bodyWidth("É…", 11);
    try c.line(10, 40, room, s, 11, ink);
    try t.expectEqual(12, mesh.vertices.items.len);
    try t.expectEqualStrings(s, ui.tip[0..ui.tip_len]);
    try t.expectEqualStrings("té", c.editTail(s, c.bodyWidth("té", 11), 11));
    var rest: Text = s;
    try t.expectEqualStrings("Été", c.wrap(&rest, c.bodyWidth("Été", 11), 11));
    try t.expectEqualStrings("É", c.wrap(&rest, 0, 11));
    try t.expectEqualStrings("té", rest);
    rest = "Day 3  Sold 1\r\nIncome $60\n\nProfit -$240";
    try t.expectEqualStrings("Day 3  Sold 1", c.wrap(&rest, 300, 10));
    try t.expectEqualStrings("Income $60", c.wrap(&rest, 300, 10));
    try t.expectEqualStrings("", c.wrap(&rest, 300, 10));
    try t.expectEqualStrings("Profit -$240", c.wrap(&rest, 300, 10));
    try t.expectEqualStrings("", rest);
}

test "button borders cover physical pixel centers on all four sides across fractional scales" {
    const t = std.testing;
    const scales = [_]f32{ 0.585, 0.75, 0.85, 0.868, 1.0, 1.15, 1.2, 1.3, 1.329, 1.5, 2.0 };
    const offsets = [_]f32{ 0.0, 0.3, 0.5, 0.7 };
    const phys_w: f32 = 1024;
    const phys_h: f32 = 638;
    const teal_rgb = geo.color(teal);
    const paper_rgb = geo.color(paper);
    for (scales) |s| {
        const expected: usize = @max(1, @as(usize, @intFromFloat(@round(s))));
        for (offsets) |ox| {
            for (offsets) |oy| {
                var ui = Ui{ .scale = s };
                var mesh = geo.Mesh.init(t.allocator);
                defer mesh.deinit();
                const c = Canvas{ .ui = &ui, .mesh = &mesh, .width = phys_w / s, .height = phys_h / s };
                const bx: f32 = 18.0 + ox;
                const by: f32 = 18.0 + oy;
                const bw: f32 = 34.0;
                const bh: f32 = 30.0;
                try c.button(bx, by, bw, bh, "Test", .close, false);
                const px0 = @round(bx * s);
                const py0 = @round(by * s);
                const px1 = @round((bx + bw) * s);
                const py1 = @round((by + bh) * s);
                const mid_x = @floor((px0 + px1) * 0.5) + 0.5;
                const mid_y = @floor((py0 + py1) * 0.5) + 0.5;
                const hit = struct {
                    fn colorAt(verts: []const @import("../../presentation/rendering/types.zig").Vertex, w: f32, h: f32, px: f32, py: f32) ?[3]f32 {
                        var last: ?[3]f32 = null;
                        var i: usize = 0;
                        while (i + 2 < verts.len) : (i += 3) {
                            const a = verts[i];
                            if (a.color[3] != -1 or a.normal[2] != 0) continue;
                            const x0 = (a.pos[0] * 0.5 + 0.5) * w;
                            const y0 = (0.5 - a.pos[1] * 0.5) * h;
                            const x1 = (verts[i + 1].pos[0] * 0.5 + 0.5) * w;
                            const y1 = (0.5 - verts[i + 1].pos[1] * 0.5) * h;
                            const x2 = (verts[i + 2].pos[0] * 0.5 + 0.5) * w;
                            const y2 = (0.5 - verts[i + 2].pos[1] * 0.5) * h;
                            const d1 = (px - x1) * (y0 - y1) - (x0 - x1) * (py - y1);
                            const d2 = (px - x2) * (y1 - y2) - (x1 - x2) * (py - y2);
                            const d3 = (px - x0) * (y2 - y0) - (x2 - x0) * (py - y0);
                            const has_neg = (d1 < 0) or (d2 < 0) or (d3 < 0);
                            const has_pos = (d1 > 0) or (d2 > 0) or (d3 > 0);
                            if (!(has_neg and has_pos)) last = .{ a.color[0], a.color[1], a.color[2] };
                        }
                        return last;
                    }
                    fn eq(col: ?[3]f32, target: [4]f32) bool {
                        const val = col orelse return false;
                        return @abs(val[0] - target[0]) < 0.002 and @abs(val[1] - target[1]) < 0.002 and @abs(val[2] - target[2]) < 0.002;
                    }
                };
                var left_px: usize = 0;
                var right_px: usize = 0;
                var ix = @as(i32, @intFromFloat(px0));
                const ix_mid = @as(i32, @intFromFloat(@floor((px0 + px1) * 0.5)));
                while (ix < ix_mid) : (ix += 1) {
                    const col = hit.colorAt(mesh.vertices.items, phys_w, phys_h, @as(f32, @floatFromInt(ix)) + 0.5, mid_y);
                    if (hit.eq(col, teal_rgb)) left_px += 1 else if (hit.eq(col, paper_rgb)) break;
                }
                ix = @as(i32, @intFromFloat(px1)) - 1;
                while (ix >= ix_mid) : (ix -= 1) {
                    const col = hit.colorAt(mesh.vertices.items, phys_w, phys_h, @as(f32, @floatFromInt(ix)) + 0.5, mid_y);
                    if (hit.eq(col, teal_rgb)) right_px += 1 else if (hit.eq(col, paper_rgb)) break;
                }
                var top_px: usize = 0;
                var bot_px: usize = 0;
                var iy = @as(i32, @intFromFloat(py0));
                const iy_mid = @as(i32, @intFromFloat(@floor((py0 + py1) * 0.5)));
                while (iy < iy_mid) : (iy += 1) {
                    const col = hit.colorAt(mesh.vertices.items, phys_w, phys_h, mid_x, @as(f32, @floatFromInt(iy)) + 0.5);
                    if (hit.eq(col, teal_rgb)) top_px += 1 else if (hit.eq(col, paper_rgb)) break;
                }
                iy = @as(i32, @intFromFloat(py1)) - 1;
                while (iy >= iy_mid) : (iy -= 1) {
                    const col = hit.colorAt(mesh.vertices.items, phys_w, phys_h, mid_x, @as(f32, @floatFromInt(iy)) + 0.5);
                    if (hit.eq(col, teal_rgb)) bot_px += 1 else if (hit.eq(col, paper_rgb)) break;
                }
                try t.expectEqual(expected, left_px);
                try t.expectEqual(expected, right_px);
                try t.expectEqual(expected, top_px);
                try t.expectEqual(expected, bot_px);
            }
        }
    }
}
