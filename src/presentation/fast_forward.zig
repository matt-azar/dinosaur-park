//! Fast forward in a nature reserve (item-239): run a chosen number of days
//! without drawing the island. The days are ordinary simulation steps, so
//! the reserve ends exactly as it would have at any speed. Each frame runs a
//! slice of them behind a screen with the day, every species and its count,
//! and a Stop button.
const std = @import("std");
const reserve = @import("../game/survival/reserve.zig");
const played = @import("../game/player/played_animal.zig");
const title = @import("../ui/management/title.zig");
const typing = @import("../ui/typing.zig");
const files = @import("../ui/management/filing.zig");
const Simulation = @import("../game/simulation/simulation.zig").Simulation;
const Canvas = @import("../ui/hud/hud.zig").Canvas;
const Rect = @import("../ui/clay.zig").Rect;
const sdl = @import("rendering/gpu.zig").sdl;
const Text = []const u8;

/// The Reserve window charts up to 120 days.
pub const most_days = 100;
/// Real time spent on steps before each picture: long enough that drawing
/// costs little, short enough that Stop answers at once.
const slice_ns = 80 * std.time.ns_per_ms;

/// Why the days cannot be skipped now, or null. In survival and missions the
/// player is on the island and would come to harm unattended.
pub fn blocked(s: *const Simulation) ?Text {
    if (s.progress.mode != .reserve) return "Fast forward works in reserves only.";
    if (s.owner.active() or played.active(s)) return "Return to the map first.";
    return null;
}

pub const range_text = "Type a number from 1 to 100.";

/// The number of days as the player types it.
pub const Field = struct {
    buffer: [3]u8 = .{ '1', 0, 0 },
    used: usize = 1,
    typing: bool = false,
    all_selected: bool = false,

    pub fn text(self: *const Field) Text {
        return self.buffer[0..self.used];
    }
    pub fn number(self: *const Field) u16 {
        return std.fmt.parseInt(u16, self.text(), 10) catch 0;
    }
    /// Null while the field is empty or out of range.
    pub fn value(self: *const Field) ?u8 {
        const n = self.number();
        return if (n >= 1 and n <= most_days) @intCast(n) else null;
    }
    pub fn add(self: *Field, by: i8) void {
        const n: u16 = @intCast(std.math.clamp(@as(i32, self.number()) + by, 1, most_days));
        self.used = (std.fmt.bufPrint(&self.buffer, "{d}", .{n}) catch unreachable).len;
        self.all_selected = self.typing;
    }
    pub fn focus(self: *Field) void {
        self.typing = true;
        self.all_selected = true;
    }
    pub fn insert(self: *Field, entered: Text) void {
        for (entered) |char| if (std.ascii.isDigit(char)) typing.insert(self, &.{char});
    }
};

pub const Run = struct {
    /// The animals when the run began.
    start: reserve.Census,
    first: u64,
    last: u64,
    /// Totals for the days that ended during the run, less what the first
    /// day had already counted when it began.
    born: i64,
    died: i64,

    pub fn begin(s: *const Simulation, days: u8) !Run {
        if (blocked(s) != null) return error.ReserveRequired;
        const today = &s.population.?.herd.ecology.records.today;
        const span = reserve.dayTicks(s) * std.math.clamp(days, 1, most_days);
        return .{
            .start = reserve.census(s),
            .first = s.time.tick,
            .last = s.time.tick + span,
            .born = -@as(i64, today.born),
            .died = -@as(i64, today.died()),
        };
    }

    pub fn done(self: *const Run, s: *const Simulation) bool {
        return s.time.tick >= self.last;
    }

    pub fn step(self: *Run, s: *Simulation) !void {
        try s.step();
        // The viewer would sound and show each event. None of it is news by
        // the time the picture returns. Lasting notices stay in their log.
        s.events.clear();
        if (s.time.tick % reserve.dayTicks(s) != 0) return;
        const rows = s.population.?.herd.ecology.records.history.items;
        if (rows.len == 0) return;
        self.born += rows[rows.len - 1].flow.born;
        self.died += rows[rows.len - 1].flow.died();
    }

    pub fn progress(self: *const Run, s: *const Simulation) f32 {
        return @floatCast(@as(f64, @floatFromInt(s.time.tick - self.first)) / @as(f64, @floatFromInt(self.last - self.first)));
    }

    /// What happened, for the notice once the island is back in view.
    pub fn summary(self: *const Run, s: *const Simulation, buf: []u8) !Text {
        const today = &s.population.?.herd.ecology.records.today;
        const days = @as(f64, @floatFromInt(s.time.tick - self.first)) / @as(f64, @floatFromInt(reserve.dayTicks(s)));
        const whole = @round(days * 10) / 10;
        return std.fmt.bufPrint(buf, "{d} {s} passed. {d} born, {d} died.", .{
            whole, if (whole == 1) "day" else "days", self.born + today.born, self.died + today.died(),
        });
    }
};

/// Autosave first, so the player can go back to before the skipped days.
pub fn start(scene: anytype, days: u8) !void {
    const run = try Run.begin(scene.world, days);
    if (scene.ui.settings.autosave) files.autosave(scene) catch |err| files.report(scene, err);
    scene.ui.reserve.days.typing = false;
    scene.skip = run;
}

/// One frame's worth of steps, in place of the ordinary clock.
pub fn advance(scene: anytype) !void {
    const run = &scene.skip.?;
    const began = sdl.SDL_GetTicksNS();
    while (!run.done(scene.world)) {
        try run.step(scene.world);
        if (sdl.SDL_GetTicksNS() -| began >= slice_ns) break;
    }
    if (run.done(scene.world)) try finish(scene);
}

/// The end of the run, or Stop. Everything up to this tick has happened.
pub fn finish(scene: anytype) !void {
    const run = scene.skip orelse return;
    scene.skip = null;
    // The autosave's own message must not replace the summary.
    files.settle(scene);
    scene.ui.used = 0;
    scene.ui.notice_ui.observed = scene.world.events.log.total;
    scene.ui.notice_ui.pending = null;
    var buf: [96]u8 = undefined;
    scene.ui.message(try run.summary(scene.world, &buf));
}

pub fn draw(scene: anytype) !void {
    try interface(scene);
    scene.audio.frame(scene.ui.settings.audio, null, scene.orbit);
    try title.submit(scene, null);
}

const text_color = 0xebf0eb;
const dim = 0x9eaba3;
const gold = 0xfac75c;
const green = 0x8fd0a0;
const red = 0xf08a72;

const window = @import("reserve.zig");
const pick = "Click a species to show it on the graph.";
const look = window.Look{
    .size = 14,
    .ground = null,
    .ink = text_color,
    .dim = dim,
    .grid = 0x2b3330,
    .bright = true,
    .pick = pick,
};

/// The picture without the renderer, which tests read: the day, a bar, every
/// species with its count now and since the run began, and the Reserve
/// window's population graph. A click on a species puts it on the graph.
pub fn interface(scene: anytype) !void {
    const s = scene.world;
    const run = &scene.skip.?;
    const c = try title.backdrop(scene);
    const em = @TypeOf(c).em;
    const w = @min(1480, c.width - 80);
    const x = (c.width - w) * 0.5;
    var buf: [128]u8 = undefined;

    const cycle = reserve.dayTicks(s);
    const total = (run.last - run.first) / cycle;
    const progress = run.progress(s);
    try c.text(x, 50, try std.fmt.bufPrint(&buf, "Day {d} of {d}", .{ @min(total, 1 + (s.time.tick - run.first) / cycle), total }), em(40), text_color);
    try c.right(x, 64, w, try std.fmt.bufPrint(&buf, "{d}%", .{@as(u8, @intFromFloat(@round(progress * 100)))}), em(24), dim);
    try c.shade(x, 96, w, 12, 6, 0xffffff, 0.08);
    try c.box(x, 96, @max(12, w * progress), 12, 6, gold);

    const now = reserve.census(s);
    const species = s.catalog.?.data().species.len;
    const rows = species + 2;
    const top: f32 = 142;
    const pitch = @min(44, (c.height - 120 - top - 34) / @as(f32, @floatFromInt(rows)));
    const bottom = top + 34 + pitch * @as(f32, @floatFromInt(rows));
    try c.text(x + 34, top, "Species", em(18), dim);
    for ([_]Text{ "Living", "Change", "Eggs" }, 0..) |head, i| try c.right(x + numbers[i], top, 80, head, em(18), dim);

    var chosen: [reserve.kinds + 4]usize = undefined;
    var used: usize = 0;
    // The totals sit over the graph, the species beside it.
    const left = x + list_w + 40;
    const graph_w = w - list_w - 40;
    for ([_]usize{ 0, 1, window.last_pair, window.last_pair + 1 }, 0..) |i, n| {
        const key_w = (graph_w - 3 * 8) / 4;
        const r = Rect{ .x = left + @as(f32, @floatFromInt(n)) * (key_w + 8), .y = top - 8, .w = key_w, .h = 34 };
        try toggle(c, r, i, 0.05);
        try c.line(r.x + 30, r.y + (r.h - em(20)) * 0.5, r.w - 34, window.series(s, i), em(20), if (c.ui.reserve.shown[i]) text_color else dim);
        if (!c.ui.reserve.shown[i]) continue;
        chosen[used] = i;
        used += 1;
    }
    for (0..rows) |row| {
        const y = top + 34 + @as(f32, @floatFromInt(row)) * pitch;
        const i = reserve.index(species, row);
        const line = 2 + i;
        try toggle(c, .{ .x = x, .y = y, .w = list_w, .h = pitch - 2 }, line, if (row % 2 == 0) 0.05 else 0);
        if (c.ui.reserve.shown[line]) {
            chosen[used] = line;
            used += 1;
        }
        const living: i32 = now.animals[i].living();
        const change = living - run.start.animals[i].living();
        const at = y + (pitch - 2 - em(22)) * 0.5;
        const gone = living == 0;
        try c.line(x + 34, at, numbers[0] - 34, reserve.name(s, i), em(22), if (gone) dim else text_color);
        // A species that was never here has nothing to report.
        if (gone and change == 0 and now.animals[i].eggs == 0) {
            try c.right(x + numbers[0], at, 80, "–", em(22), dim);
            continue;
        }
        try c.right(x + numbers[0], at, 80, try std.fmt.bufPrint(&buf, "{d}", .{living}), em(22), if (gone) red else text_color);
        if (change != 0) try c.right(x + numbers[1], at, 80, try std.fmt.bufPrint(&buf, "{s}{d}", .{ if (change > 0) "+" else "", change }), em(22), if (change > 0) green else red);
        if (now.animals[i].eggs != 0) try c.right(x + numbers[2], at, 80, try std.fmt.bufPrint(&buf, "{d}", .{now.animals[i].eggs}), em(22), dim);
    }
    try c.line(x + 12, bottom + 8, list_w - 12, pick, em(20), dim);
    const graph_top = top + 38;
    const graph_h = bottom - graph_top - 30;
    try c.shade(left, graph_top, graph_w, graph_h, 6, 0xffffff, 0.04);
    try window.graph(.{ .c = c, .x = left, .w = graph_w, .hi = c.height }, graph_top, graph_h, s, chosen[0..used], look);

    // The usual button, with its label sized like this page's text.
    const stop_y = bottom + 30;
    try c.button(c.width * 0.5 - 90, stop_y, 180, 48, "", .{ .reserve = .stop }, false);
    try c.centered(c.width * 0.5 - 90, stop_y + 24 - em(22) * 0.5, 180, "Stop here", em(22), 0x1e4a48);
}

/// A row or key that puts a line on the graph: its color, bright while on.
fn toggle(c: Canvas, r: Rect, line: usize, shade: f32) !void {
    const on = c.ui.reserve.shown[line];
    const hot = c.area(r.x, r.y, r.w, r.h, .{ .reserve = .{ .toggle = @intCast(line) } });
    const alpha = shade + @as(f32, if (on) 0.08 else 0) + @as(f32, if (hot) 0.06 else 0);
    if (alpha > 0) try c.shade(r.x, r.y, r.w, r.h, 6, 0xffffff, alpha);
    try c.shade(r.x + 12, r.y + (r.h - 12) * 0.5, 12, 12, 3, look.color(line), if (on) 1 else 0.35);
}

const list_w: f32 = 520;
/// Where the three number columns start in the list.
const numbers = [3]f32{ 250, 340, 420 };
