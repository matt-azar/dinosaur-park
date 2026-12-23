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

/// The picture without the renderer, which tests read: the day, a bar and
/// every species with its count now and since the run began.
pub fn interface(scene: anytype) !void {
    const s = scene.world;
    const run = &scene.skip.?;
    const c = try title.backdrop(scene);
    const em = @TypeOf(c).em;
    const w = @min(1240, c.width - 80);
    const x = (c.width - w) * 0.5;
    var buf: [128]u8 = undefined;

    const cycle = reserve.dayTicks(s);
    const total = (run.last - run.first) / cycle;
    const progress = run.progress(s);
    try c.text(x, 70, try std.fmt.bufPrint(&buf, "Day {d} of {d}", .{ @min(total, 1 + (s.time.tick - run.first) / cycle), total }), em(40), text_color);
    try c.right(x, 84, w, try std.fmt.bufPrint(&buf, "{d}%", .{@as(u8, @intFromFloat(@round(progress * 100)))}), em(24), dim);
    try c.shade(x, 116, w, 12, 6, 0xffffff, 0.08);
    try c.box(x, 116, @max(12, w * progress), 12, 6, gold);

    const now = reserve.census(s);
    const species = s.catalog.?.data().species.len;
    const rows = species + 2;
    const half = (rows + 1) / 2;
    const top: f32 = 166;
    const pitch = @min(64, (c.height - 110 - top - 34) / @as(f32, @floatFromInt(half)));
    const col_w = (w - 40) * 0.5;
    for (0..2) |side| {
        const left = x + @as(f32, @floatFromInt(side)) * (col_w + 40);
        try c.text(left + 14, top, "Species", em(18), dim);
        for ([_]Text{ "Living", "Change", "Eggs" }, 0..) |head, i| try c.right(left + numbers[i], top, 90, head, em(18), dim);
    }
    for (0..rows) |row| {
        const left = x + @as(f32, @floatFromInt(row / half)) * (col_w + 40);
        const y = top + 34 + @as(f32, @floatFromInt(row % half)) * pitch;
        if (row % half % 2 == 0) try c.shade(left, y, col_w, pitch, 6, 0xffffff, 0.05);
        const i = reserve.index(species, row);
        const living: i32 = now.animals[i].living();
        const change = living - run.start.animals[i].living();
        const line = y + (pitch - em(24)) * 0.5;
        const gone = living == 0;
        try c.line(left + 14, line, numbers[0] - 14, reserve.name(s, i), em(24), if (gone) dim else text_color);
        // A species that was never here has nothing to report.
        if (gone and change == 0 and now.animals[i].eggs == 0) {
            try c.right(left + numbers[0], line, 90, "–", em(24), dim);
            continue;
        }
        try c.right(left + numbers[0], line, 90, try std.fmt.bufPrint(&buf, "{d}", .{living}), em(24), if (gone) red else text_color);
        if (change != 0) try c.right(left + numbers[1], line, 90, try std.fmt.bufPrint(&buf, "{s}{d}", .{ if (change > 0) "+" else "", change }), em(24), if (change > 0) green else red);
        if (now.animals[i].eggs != 0) try c.right(left + numbers[2], line, 90, try std.fmt.bufPrint(&buf, "{d}", .{now.animals[i].eggs}), em(24), dim);
    }
    // The usual button, with its label sized like this page's text.
    const stop_y = top + 34 + pitch * @as(f32, @floatFromInt(half)) + 30;
    try c.button(c.width * 0.5 - 90, stop_y, 180, 48, "", .{ .reserve = .stop }, false);
    try c.centered(c.width * 0.5 - 90, stop_y + 24 - em(22) * 0.5, 180, "Stop here", em(22), 0x1d4d47);
}

/// Where the three number columns start in each half of the list.
const numbers = [3]f32{ 270, 370, 470 };
