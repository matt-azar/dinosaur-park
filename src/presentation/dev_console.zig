//! Optional local diagnostics. Observe the existing notice ring without
//! consuming messages, changing the read cursor, or replaying save history.
const std = @import("std");
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const Event = @import("../game/simulation/events.zig").Event;
const print = std.debug.print;
const second = std.time.ns_per_s;

pub const Console = struct {
    enabled: bool = false,
    last_notice: u64 = 0,
    interval: u64 = second,
    elapsed: u64 = 0,
    slowest: u64 = 0,
    frames: usize = 0,
    warming: bool = true,

    pub fn start(self: *Console, scene: anytype) void {
        if (!self.enabled) return;
        const w = scene.world;
        self.* = .{ .enabled = true, .last_notice = w.events.log.total };
        print("[loaded] {s}  seed {d}  tick {d}  {d} scenery objects  models {s}  audio {s}\n", .{
            @tagName(w.progress.mode),                      w.input.seed,                               w.time.tick, w.scenery.rows.len,
            if (scene.models != null) "on" else "fallback", if (scene.audio.enabled()) "on" else "off",
        });
    }

    pub fn event(self: Console, e: Event) void {
        if (!self.enabled) return;
        switch (e.kind) {
            .survival_action, .survival_hurt, .owner => if (e.detail.len > 0)
                print("[{s}] tick {d}  {s}\n", .{ @tagName(e.kind), e.tick, e.detail }),
            else => {},
        }
    }

    pub fn notices(self: *Console, s: *const Sim) void {
        if (!self.enabled) return;
        const log = &s.events.log;
        if (self.last_notice > log.total) self.last_notice = log.total;
        self.last_notice = @max(self.last_notice, log.total - log.count());
        while (self.last_notice < log.total) {
            self.last_notice += 1;
            const item = log.find(self.last_notice) orelse continue;
            if (item.display().minor or item.kind == .rejected or item.kind == .survival_hurt) continue;
            const data = if (s.catalog) |*cat| cat.data() else null;
            var buf: [768]u8 = undefined;
            const text = @import("../ui/management/advice.zig").entryText(item, data, &buf) catch @tagName(item.kind);
            print("[{s}] tick {d}  {s}\n", .{ @tagName(item.display().level), item.tick, text });
        }
    }

    pub fn frame(self: *Console, scene: anytype, ns: u64) void {
        if (!self.enabled) return;
        // Do not charge model upload and shader warm-up to steady play.
        if (self.warming) {
            self.warming = false;
            return;
        }
        self.frames += 1;
        self.elapsed += ns;
        self.slowest = @max(self.slowest, ns);
        if (self.elapsed < self.interval) return;
        const w = scene.world;
        const settings = &scene.ui.settings;
        const ms = @as(f64, @floatFromInt(self.elapsed)) * 1e-6 / @as(f64, @floatFromInt(self.frames));
        const worst = @as(f64, @floatFromInt(self.slowest)) * 1e-6;
        print("[frames] {s} {d}x{d}  {d:.1} fps  {d:.1} ms average  {d:.1} ms longest  tick {d}  {d}x  {s}\n", .{
            if (settings.custom) "Custom" else @import("../ui/management/preferences.zig").presets[settings.quality],
            scene.renderer.width,
            scene.renderer.height,
            1000 / ms,
            ms,
            worst,
            w.time.tick,
            if (w.time.paused) 0 else w.time.speed,
            @tagName(w.owner.mode),
        });
        self.interval = 10 * second;
        self.elapsed = 0;
        self.slowest = 0;
        self.frames = 0;
    }
};
