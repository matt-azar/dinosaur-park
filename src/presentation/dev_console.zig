//! Local diagnostics on stderr. Observe the existing notice ring without
//! consuming messages, changing the read cursor, or replaying save history.
//! Identical lines are collapsed: the first is printed, later ones within
//! `repeat_window` are counted and summed up once a window closes. The
//! Godot frontend prints frame figures itself (godot/scripts/diagnostics.gd)
//! and calls `periodic`; the SDL viewer calls `frame`.
const std = @import("std");
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const Event = @import("../game/simulation/events.zig").Event;
const print = std.debug.print;
const second = std.time.ns_per_s;
const repeat_window = 10 * second;

/// One line kind seen recently, keyed by its text without the tick.
const Seen = struct {
    key: u64 = 0,
    since: u64 = 0,
    more: u32 = 0,
    last_tick: u64 = 0,
    len: u8 = 0,
    text: [160]u8 = undefined,
};

pub const Console = struct {
    enabled: bool = false,
    last_notice: u64 = 0,
    interval: u64 = second,
    elapsed: u64 = 0,
    slowest: u64 = 0,
    frames: usize = 0,
    model_triangles: u64 = 0,
    model_calls: u64 = 0,
    warming: bool = true,
    last_tick: u64 = 0,
    blocked: u64 = 0,
    /// Wall clock of the latest `periodic` or `frame` call, for collapsing.
    now: u64 = 0,
    next_report: u64 = 0,
    seen: [12]Seen = @splat(.{}),
    /// Static park mesh rebuilds (`Scene.load` after an edit) since the
    /// last report, and the one that just happened for hitch attribution.
    rebuilds: u32 = 0,
    rebuild_ns: u64 = 0,
    rebuild_longest: u64 = 0,
    loaded_once: bool = false,

    pub fn start(self: *Console, scene: anytype) void {
        if (!self.enabled) return;
        const w = scene.world;
        const keep_now = self.now;
        self.* = .{ .enabled = true, .last_notice = w.events.log.total, .now = keep_now, .loaded_once = self.loaded_once };
        print("[loaded] {s}  seed {d}  tick {d}  {d} scenery objects  models {s}  audio {s}\n", .{
            @tagName(w.progress.mode),                      w.input.seed,                               w.time.tick, w.scenery.rows.len,
            if (scene.models != null) "on" else "fallback", if (scene.audio.enabled()) "on" else "off",
        });
    }

    pub fn event(self: *Console, e: Event) void {
        if (!self.enabled) return;
        switch (e.kind) {
            .survival_action, .survival_hurt, .owner => if (e.detail.len > 0) {
                var buf: [200]u8 = undefined;
                const text = std.fmt.bufPrint(&buf, "[{s}] {s}", .{ @tagName(e.kind), e.detail }) catch return;
                self.say(text, e.tick);
            },
            else => {},
        }
    }

    /// A command the simulation refused: name the command, what it was
    /// about and why. A held key or a repeated click shows as one line and
    /// a count rather than a line a tick.
    pub fn refused(self: *Console, s: *const Sim, e: Event) void {
        const note = s.events.refusal(e.id);
        var who_buf: [96]u8 = undefined;
        const who = if (note) |n| subjectText(s, n.action, e, &who_buf) else subjectText(s, "", e, &who_buf);
        var buf: [240]u8 = undefined;
        const text = (if (note) |n|
            std.fmt.bufPrint(&buf, "[refused] {s}{s}{s}{s}{s}: {s}", .{ n.action, if (n.sub.len > 0) " " else "", n.sub, if (who.len > 0) " by " else "", who, e.detail })
        else
            std.fmt.bufPrint(&buf, "[refused] command {d}: {s}", .{ e.id, e.detail })) catch return;
        if (!self.enabled) {
            print("{s} at tick {d}\n", .{ text, e.tick });
            return;
        }
        self.say(text, e.tick);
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
            var line: [800]u8 = undefined;
            self.say(std.fmt.bufPrint(&line, "[{s}] {s}", .{ @tagName(item.display().level), text }) catch continue, item.tick);
        }
    }

    /// The park's static mesh was built: the full count on the first build
    /// of a session, then rebuilds after edits summed up in `periodic`.
    pub fn parkBuilt(self: *Console, line: []const u8, ns: u64) void {
        self.rebuild_ns = ns;
        if (!self.loaded_once or !self.enabled) {
            self.loaded_once = true;
            print("{s} built_ms={d:.1}\n", .{ line, ms(ns) });
            return;
        }
        if (self.rebuilds == 0) print("[rebuild] park mesh rebuilt after an edit in {d:.1} ms\n", .{ms(ns)});
        self.rebuilds += 1;
        self.rebuild_longest = @max(self.rebuild_longest, ns);
    }

    /// Print `text` unless the same text was printed within the window.
    fn say(self: *Console, text: []const u8, tick: u64) void {
        const key = std.hash.Wyhash.hash(0, text);
        var free: ?usize = null;
        for (&self.seen, 0..) |*row, i| {
            if (row.key == key and row.len != 0 and self.now -| row.since < repeat_window) {
                row.more += 1;
                row.last_tick = tick;
                return;
            }
            if (row.len == 0 and free == null) free = i;
        }
        // Flush the oldest row to make room.
        const i = free orelse blk: {
            var oldest: usize = 0;
            for (self.seen, 0..) |row, j| if (row.since < self.seen[oldest].since) {
                oldest = j;
            };
            self.flushRow(&self.seen[oldest]);
            break :blk oldest;
        };
        print("{s}  (tick {d})\n", .{ text, tick });
        const row = &self.seen[i];
        row.* = .{ .key = key, .since = self.now, .last_tick = tick };
        const n = @min(text.len, row.text.len);
        @memcpy(row.text[0..n], text[0..n]);
        row.len = @intCast(n);
    }

    fn flushRow(self: *Console, row: *Seen) void {
        _ = self;
        if (row.len != 0 and row.more > 0)
            print("{s}  (repeated {d} more times, last at tick {d})\n", .{ row.text[0..row.len], row.more, row.last_tick });
        row.* = .{};
    }

    /// Every frame on any frontend. Every 10 s: repeated lines, rebuilds
    /// and the herd's longest wait at a fence.
    pub fn periodic(self: *Console, w: *const Sim, now: u64) void {
        if (!self.enabled) return;
        self.now = now;
        for (&self.seen) |*row| if (row.len != 0 and now -| row.since >= repeat_window) self.flushRow(row);
        if (now < self.next_report) return;
        self.next_report = now + repeat_window;
        if (self.rebuilds > 1) print("[rebuild] park mesh rebuilt {d} times in the last 10 s, longest {d:.1} ms\n", .{ self.rebuilds, ms(self.rebuild_longest) });
        self.rebuilds = 0;
        self.rebuild_longest = 0;
        if (self.last_tick != w.time.tick) self.herd(w);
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
        // Like the benchmark, pair each interval with the preceding draw.
        if (scene.models) |models| {
            self.model_triangles += models.batch.triangles;
            self.model_calls += models.batch.calls;
        }
        self.periodic(scene.world, self.now + ns);
        if (self.elapsed < self.interval) return;
        const w = scene.world;
        const settings = &scene.ui.settings;
        const avg = @as(f64, @floatFromInt(self.elapsed)) * 1e-6 / @as(f64, @floatFromInt(self.frames));
        const worst = @as(f64, @floatFromInt(self.slowest)) * 1e-6;
        print("[frames] {s} {d}x{d}  {d:.1} fps  {d:.1} ms average  {d:.1} ms longest  tick {d}  {d}x  {s}  model_triangles={d} model_calls={d} scene={d}x{d}\n", .{
            if (settings.custom) "Custom" else @import("../ui/management/preferences.zig").presets[settings.quality],
            scene.renderer.width,
            scene.renderer.height,
            1000 / avg,
            avg,
            worst,
            w.time.tick,
            if (w.time.paused) 0 else w.time.speed,
            @tagName(w.owner.mode),
            self.model_triangles / self.frames,
            self.model_calls / self.frames,
            if (scene.renderer.targets) |t| t.view.width else 0,
            if (scene.renderer.targets) |t| t.view.height else 0,
        });
        self.interval = 10 * second;
        self.elapsed = 0;
        self.slowest = 0;
        self.frames = 0;
        self.model_triangles = 0;
        self.model_calls = 0;
    }

    // The longest active wait by a fence is much more useful than a
    // stream of every animal's decisions. Sample only as the park moves.
    fn herd(self: *Console, w: *const Sim) void {
        self.last_tick = w.time.tick;
        const blocked = w.dinosaur_stats.blocked -| self.blocked;
        self.blocked = w.dinosaur_stats.blocked;
        const p = if (w.population) |*pop| pop else return;
        const b = &p.herd;
        var longest: f64 = 3;
        var animal: ?usize = null;
        for (b.kernel.d_live[0..b.slots], 0..) |live, id| {
            if (live == 0 or b.plans[id].route.empty()) continue;
            const d = b.kernel.dinoRow(id);
            if (d.fence_seen <= 1 or d.held < longest) continue;
            animal = id;
            longest = d.held;
        }
        if (blocked > 0) print("[herd] {d} blocked approaches since last report\n", .{blocked});
        if (animal) |id| {
            const d = b.kernel.dinoRow(id);
            const p0 = &b.plans[id];
            const n = @import("park").world.get().map.n;
            print("[herd] #{d:.0} near fence at {d:.1},{d:.1} m, {d:.1} s without 2 m progress, goal cell {d},{d}, {d} steps left, turning {}\n", .{
                d.number, d.x, d.z, longest, @mod(p0.goal, n), @divTrunc(p0.goal, n), p0.route.left(), b.kernel.footwork.items[id].active(),
            });
        }
    }
};

fn ms(ns: u64) f64 {
    return @as(f64, @floatFromInt(ns)) * 1e-6;
}

/// The animal a played-animal command was for, or the event's subject.
fn subjectText(s: *const Sim, action: []const u8, e: Event, buf: []u8) []const u8 {
    const played = @import("../game/player/played_animal.zig");
    const animal_command = std.mem.eql(u8, action, "animal") or std.mem.eql(u8, action, "scenario");
    const h = if (animal_command) switch (played.target(s) orelse return "") {
        .stock => |n| return std.fmt.bufPrint(buf, "livestock {d}", .{n}) catch "",
        .egg => |n| return std.fmt.bufPrint(buf, "egg in nest {d}", .{n}) catch "",
        .dinosaur => |d| d,
    } else e.subject orelse return "";
    if (h.kind != .dinosaur) return std.fmt.bufPrint(buf, "{s} {d}", .{ @tagName(h.kind), h.index }) catch "";
    const p = if (s.population) |*pop| pop else return "";
    if (p.registry.read(h) == null) return "a dinosaur no longer there";
    const d = p.herd.kernel.dinoRow(h.index);
    const wild = &p.herd.plans[h.index].wild;
    const species = if (s.catalog) |*cat| blk: {
        const list = cat.data().species;
        break :blk if (wild.species < list.len) list[wild.species].name else "dinosaur";
    } else "dinosaur";
    return std.fmt.bufPrint(buf, "{s} #{d:.0}", .{ species, d.number }) catch "";
}
