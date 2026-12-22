//! Fast forward in a nature reserve (item-239): run a chosen number of days
//! without drawing the island. The days are ordinary simulation steps, so
//! the reserve ends exactly as it would have at any speed. Each frame runs a
//! slice of them behind the loading screen, which shows the day, the animals
//! and a Stop button.
const std = @import("std");
const reserve = @import("../game/survival/reserve.zig");
const played = @import("../game/player/played_animal.zig");
const title = @import("../ui/management/title.zig");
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

pub const Run = struct {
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
    scene.lobby.clock.reset(sdl.SDL_GetTicksNS(), scene.world.time.tick);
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

/// The picture without the renderer, which tests read.
pub fn interface(scene: anytype) !void {
    const s = scene.world;
    const run = &scene.skip.?;
    const animals = reserve.census(s);
    var buf: [128]u8 = undefined;
    const cycle = reserve.dayTicks(s);
    const total = (run.last - run.first) / cycle;
    const text = try std.fmt.bufPrint(&buf, "Day {d} of {d}. {d} herbivores, {d} carnivores", .{
        @min(total, 1 + (s.time.tick - run.first) / cycle), total, animals.herbivores, animals.carnivores,
    });
    try title.fastForward(scene, sdl.SDL_GetTicksNS(), run.progress(s), text);
}
