//! The kit's sounds follow accepted actions and the saved animation clocks.
//! Never use mouse presses here. Rejected actions must be silent, and a
//! held pause or a newly loaded save must not repeat a completed cue.
const std = @import("std");
const mix = @import("mixer.zig");
const Sim = @import("../simulation.zig").Simulation;
const Event = @import("../events.zig").Event;
const park = @import("park");
const gear = @import("../survival_gear.zig");
const camp = @import("../camp.zig");
const HZ = @import("../clock.zig").HZ;
const Vec = mix.Vec;

fn point(p: anytype) Vec {
    return .{ @floatCast(p.x), @floatCast(p.y), @floatCast(p.z) };
}

fn raised(p: Vec, y: f32) Vec {
    return .{ p[0], p[1] + y, p[2] };
}

fn eq(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

const Pending = struct {
    blow: enum { none, progress, finished } = .none,
    stake: bool = false,
    built: bool = false,
    result: enum { none, miss, hit, down } = .none,
    reload: bool = false,
    dart: enum { none, miss, hit } = .none,
};

const Phase = struct {
    cycle: u8,
    reload: u8,
    count: u8,
    shots: u32,

    fn read(s: *const Sim) Phase {
        const g = &s.survival.gear;
        return .{
            .cycle = g.cycle,
            .reload = g.reload,
            .count = @min(gear.full - g.loaded, g.spare),
            .shots = g.current.shots,
        };
    }
};

// Rifle._cue crosses each marker exactly once, even if a frame included
// several game ticks. All timings are in seconds along the clip.
fn crossed(before: u8, after: u8, duration: u8, seconds: f64) bool {
    const marker: u8 = @intFromFloat(@ceil(seconds * HZ));
    return duration - before < marker and duration - after >= marker;
}

pub const Tracker = struct {
    pending: Pending = .{},
    previous: ?Phase = null,
    dart_at: f64 = 0,

    pub fn event(self: *Tracker, e: Event) void {
        const p = &self.pending;
        const d = e.detail;
        switch (e.kind) {
            .survival_action => {
                if (eq(d, "working")) p.blow = .progress;
                if (eq(d, "wood")) p.blow = .finished;
                if (eq(d, "fence") or eq(d, "gate")) p.stake = true;
                if (eq(d, "cabin") or eq(d, "tower")) p.built = true;
                if (eq(d, "reload")) p.reload = true;
                if (eq(d, "miss")) p.result = .miss;
                if (eq(d, "game_hit")) p.result = .hit;
                if (eq(d, "game_down")) p.result = .down;
                if (eq(d, "dart")) p.dart = .miss;
                if (eq(d, "darted")) p.dart = .hit;
            },
            .survival_death, .survival_respawn => self.* = .{},
            else => {},
        }
    }

    fn tools(p: Pending, s: *const Sim, q: *mix.Queue) void {
        const feet = point(&s.owner);
        if (p.built) q.request(.build);
        if (p.stake) q.add(.{ .cue = .axe_chop, .pos = raised(feet, 0.6), .db = -3, .pitch = 1.3 });
        if (p.blow == .none or !s.owner.exposed()) return;
        const mark = s.survival.impact orelse return;
        const center = point(camp.point(mark.cell));
        q.add(.{ .cue = .axe_chop, .pos = if (mark.kind == .tree) raised(center, 1.2) else raised(feet, 1) });
        if (p.blow == .finished and (mark.kind == .tree or mark.kind == .building)) q.add(.{ .cue = .tree_fall, .pos = center });
    }

    pub fn observe(self: *Tracker, s: *const Sim, f: *mix.Frame, q: *mix.Queue, listener: anytype) void {
        if (!s.isReserve()) {
            self.* = .{};
            return;
        }
        for (s.survival.sites.items) |fire| {
            if (!fire.lit()) continue;
            // Vehicle keys have a nonzero generation in their high word.
            f.engines.add(f.listener, .{ .key = @intCast(fire.cell), .cue = .fire_loop, .pos = point(camp.point(fire.cell)) });
        }
        const p = self.pending;
        self.pending = .{};
        tools(p, s, q);
        const current = Phase.read(s);
        const old = self.previous orelse current;
        defer self.previous = current;
        const runner = s.scenario.id == .rex;
        if (!runner and (!s.owner.active() or s.owner.dead)) {
            self.dart_at = 0;
            return;
        }
        // In The Tables Turn the crouching owner is a separate actor.
        const eye: Vec = if (runner) blk: {
            const r = &s.scenario.runner;
            const ground = park.world.get().map.groundY(r.x, r.z);
            break :blk .{ @floatCast(r.x), @floatCast(ground + 1.05), @floatCast(r.z) };
        } else raised(point(&s.owner), @floatCast(s.owner.eye()));
        // The Stray uses the quieter dart cue and its own delayed sound.
        if (p.dart != .none) {
            q.add(.{ .cue = .rifle, .pos = eye, .db = -16, .pitch = listener.varying(1.7, 1.8) });
            if (p.dart == .hit) q.add(.{ .cue = .hit_flesh, .pos = eye, .pitch = listener.varying(0.96, 1.04) });
            self.dart_at = listener.now + 0.35;
        }
        if (self.dart_at != 0 and listener.now >= self.dart_at) {
            q.add(.{ .cue = .rifle_bolt, .pos = eye, .db = -4 });
            self.dart_at = 0;
        }

        // The spear can report the same outcomes. The shot counter
        // distinguishes them, including a spear landing during a cycle.
        const fired = p.result != .none and (current.shots > old.shots or (self.previous == null and current.cycle > 0));
        if (fired) {
            q.add(.{ .cue = .rifle, .pos = eye, .pitch = listener.varying(0.96, 1.04) });
            if (p.result == .hit or p.result == .down) q.add(.{
                .cue = if (p.result == .hit) .hit_flesh else .hit_kill,
                .pos = eye,
                .pitch = listener.varying(0.96, 1.04),
            });
        }
        const before = if (fired or current.cycle > old.cycle) gear.cycle_ticks else old.cycle;
        if (crossed(before, current.cycle, gear.cycle_ticks, 0.3)) q.add(.{ .cue = .bolt_open, .pos = eye, .pitch = listener.varying(0.97, 1.03) });
        if (crossed(before, current.cycle, gear.cycle_ticks, 1.15 - 0.16)) q.add(.{ .cue = .bolt_close, .pos = eye, .pitch = listener.varying(0.97, 1.03) });

        const started = p.reload or current.reload > old.reload;
        const from = if (started) gear.refill_ticks else old.reload;
        if (from == current.reload) return;
        if (crossed(from, current.reload, gear.refill_ticks, 0.25)) q.add(.{ .cue = .bolt_open, .pos = eye, .pitch = listener.varying(0.97, 1.03) });
        const count = if (started) current.count else old.count;
        for (0..count) |i| {
            const n: f32 = @floatFromInt(i);
            if (crossed(from, current.reload, gear.refill_ticks, 0.7 + 0.36 * @as(f64, n))) {
                q.add(.{ .cue = .round_in, .pos = eye, .pitch = (1 + 0.03 * n) * listener.varying(0.97, 1.03) });
            }
        }
        if (crossed(from, current.reload, gear.refill_ticks, 3 - 0.16)) q.add(.{ .cue = .bolt_close, .pos = eye, .pitch = listener.varying(0.97, 1.03) });
    }
};
