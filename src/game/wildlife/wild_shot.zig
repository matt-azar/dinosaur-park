//! A fired round or dart lives in the island simulation until it meets
//! something or leaves range. No camera, frame rate or selected tool is
//! involved after launch. The two kinds can overlap during a switch.
const std = @import("std");
const park = @import("park");
const wild = @import("wild_target.zig");
const Sim = @import("../simulation/simulation.zig").Simulation;
const Event = @import("../simulation/events.zig").Event;
const Vec = @Vector(3, f64);
const gravity = Vec{ 0, -9.8, 0 };

fn mul(v: Vec, k: f64) Vec {
    return v * @as(Vec, @splat(k));
}
fn magnitude(v: Vec) f64 {
    return @sqrt(@reduce(.Add, v * v));
}

pub const Impact = struct {
    x: f64 = 0,
    y: f64 = 0,
    z: f64 = 0,
    tick: u64 = 0,
    water: bool = false,
};

pub const Shot = struct {
    from: [3]f64,
    position: [3]f64,
    velocity: [3]f64,
    remaining: f64,

    pub fn launch(l: wild.Line, dart: bool) Shot {
        const speed: f64 = if (dart) 110 else 820;
        const zero: f64 = if (dart) 30 else 100;
        const flat = park.animals.hyp(l.dir[0], l.dir[2]);
        const up: Vec = if (flat < 0.00001) .{ 0, 0, 1 } else .{ -l.dir[0] * l.dir[1] / flat, flat, -l.dir[2] * l.dir[1] / flat };
        const elevated = l.dir + mul(up, 4.9 * zero / (speed * speed));
        const direction = mul(elevated, 1 / magnitude(elevated));
        const reach: f64 = if (dart) 160 else 700;
        return .{
            .from = l.origin,
            .position = l.origin + mul(direction, 0.6),
            .velocity = mul(direction, speed),
            .remaining = reach - 0.6,
        };
    }

    pub fn valid(b: *const Shot, dart: bool) bool {
        const reach: f64 = if (dart) 160 else 700;
        const speed: f64 = if (dart) 110 else 820;
        if (b.remaining <= 0 or b.remaining > reach - 0.6 or @abs(magnitude(b.velocity) - speed) > 18) return false;
        for ([_][3]f64{ b.from, b.position }) |p| {
            if (@abs(p[0]) > 8192 or @abs(p[2]) > 8192 or @abs(p[1]) > 1800) return false;
        }
        return magnitude(@as(Vec, b.position) - @as(Vec, b.from)) <= reach - b.remaining + 0.001;
    }

    pub fn step(b: *Shot, s: *Sim, dart: bool) bool {
        var left: f64 = @import("../../integration/clock.zig").TICK;
        while (left > 0) {
            // Match the short swept segments in Rifle._fly even at 15 Hz.
            const dt = @min(left, 0.02);
            left -= dt;
            const v: Vec = b.velocity;
            const delta = mul(v, dt) + mul(gravity, 0.5 * dt * dt);
            const distance = magnitude(delta);
            const length = @min(distance, b.remaining);
            const line = wild.Line{ .origin = b.position, .dir = mul(delta, 1 / distance) };
            const hit = wild.trace(s, line, length);
            const at = line.at(hit.distance);
            const map = &park.world.get().map;
            const cell = map.cellOf(at[0], at[2]);
            if (!map.inBounds(cell.x, cell.z)) return true;
            if (hit.zone != null or hit.distance < length) {
                b.impact(s, dart, at, hit);
                return true;
            }
            if (distance >= b.remaining) return true;
            b.position = at;
            b.velocity = v + mul(gravity, dt);
            b.remaining -= distance;
        }
        return false;
    }

    fn impact(b: *const Shot, s: *Sim, dart: bool, at: Vec, hit: wild.Pick) void {
        const g = &s.survival.gear;
        const map = &park.world.get().map;
        const cell = map.cellOf(at[0], at[2]);
        g.impact = .{ .x = at[0], .y = at[1], .z = at[2], .tick = s.time.tick, .water = hit.zone == null and map.isWater(cell.x, cell.z) and at[1] <= map.water_level + 0.1 };
        var e = Event{ .kind = .survival_action, .tick = s.time.tick, .detail = "shot_ground" };
        if (hit.zone) |zone| {
            if (dart) {
                if (zone != .stock) {
                    const h = s.population.?.registry.handle(.dinosaur, hit.row) orelse return;
                    g.current.hits +|= 1;
                    @import("../survival/survival_gear.zig").dartHit(s, h, b.from, &e);
                } else e.value = @intFromFloat(s.population.?.herd.kernel.stockRow(hit.row).kind);
            } else {
                g.current.hits +|= 1;
                wild.apply(s, hit, .rifle, b.from, &e);
            }
        }
        if (!dart or hit.zone == .stock) @import("../dinosaurs/herd.zig").gunfire(s, at, 25, 25);
        s.events.emit(e);
    }
};
