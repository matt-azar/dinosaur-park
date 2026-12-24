//! The camera, caption and crosshair describe the same fixed-step action.
//! Drawing them must not start a new hunt, consume food or reset a timer.
const std = @import("std");
const park = @import("park");
const geo = @import("rendering/mesh.zig");
const clock = @import("../integration/clock.zig");
const controls = @import("../game/dinosaurs/animal_control.zig");
const eco = @import("../game/dinosaurs/ecology.zig");
const rest = @import("../game/dinosaurs/rest.zig");
const strike = @import("../game/dinosaurs/strike.zig");
const lurker = @import("../game/wildlife/lurker.zig");
const Sim = @import("../game/simulation/simulation.zig").Simulation;

pub const View = struct {
    input: eco.Manual,
    pig: bool = false,
    move: eco.Weapon = .bite,
    height: f64,
    length: f64,
    head: f64 = 0,
    bite_s: f64,
    water: bool = false,
    /// Too sleepy to run, and out of stamina or, in the air, nearly.
    weary: bool = false,
    blown: bool = false,
    asleep: bool = false,
    aloft: bool = false,
    /// For an ambusher in the water: 0 floating high, 1 with only its eyes out.
    sunk: ?f64 = null,
    hidden: bool = false,
    /// It hunts from the water, and whether it is told to lie low there.
    lurks: bool = false,
    low: bool = false,
    shallow: bool = false,
    /// Its kind stalks on land, and whether it does now.
    stalks: bool = false,
    stalking: bool = false,
    /// The share of its height the eye loses on a stalk, before and after
    /// the last step.
    stoop: [2]f64 = @splat(0),
    drags: bool = false,
    roots: bool = false,
    fruit: bool = false,
    scavenging: bool = false,
    calling: bool = false,

    /// The widest of the words below. The plate leaves room for it.
    pub const longest = "Making waves";

    pub fn status(v: View) []const u8 {
        return switch (v.input.action) {
            .strike => switch (v.move) {
                .bite => "Biting",
                .kick => "Kicking",
                .gore => "Goring",
                .tail => "Tail swing",
                .rear => "Rearing",
                .tusk => "Defending",
            },
            .drink => "Drinking",
            .eat => if (v.roots) "Rooting" else if (v.fruit) "Picking fruit" else if (v.scavenging) "Scavenging" else "Eating",
            .rest => if (v.asleep) "Asleep" else "Getting up",
            .lunge => "Lunging",
            .grip => if (v.drags) "Dragging" else "Holding on",
            .held => "Caught",
            .fish => "Fishing",
            .ride => if (v.input.run) "Jumping off" else "Riding",
            .none => if (v.calling) "Calling" else if (v.sunk) |deep| (if (v.hidden) "Hidden" else if (deep > 0.95) "Making waves" else if (v.low) (if (v.shallow) "Too shallow" else "Sinking") else "Swimming") else if (v.water) "Swimming" else if (v.blown) (if (v.aloft) "Tiring" else "Out of breath") else if (v.stalking) "Stalking" else if (v.weary) "Weary" else "",
        };
    }

    /// AnimalControl.shown_at. First-person dips, thrusts and recoveries
    /// use time already elapsed on the action, including mid-cycle reload.
    pub fn eye(v: View, base: geo.Vec, yaw: f64, first: bool, alpha: f64) geo.Vec {
        var advance: f64 = if (v.pig and first) v.length * 0.65 else 0;
        // In third person the camera only follows it half the way down.
        const stoop = std.math.lerp(v.stoop[0], v.stoop[1], alpha) * @as(f64, if (first) 1 else 0.5);
        var height = v.height * (1 - stoop);
        if (first) switch (v.input.action) {
            .strike => {
                const t = 1 - (v.input.remaining - alpha * clock.TICK) / v.bite_s;
                const thrust = smooth(0.08, controls.impact, t) * (1 - smooth(controls.impact, 0.8, t));
                advance += thrust * v.height * 0.18;
                height -= if (v.pig) 0.15 * v.head else v.height * 0.14 * thrust;
            },
            .eat, .drink => {
                const period = if (v.input.action == .eat) controls.mouthful else controls.drink_time;
                const t = std.math.clamp(v.input.remaining / period, 0, 1);
                height -= v.height * 0.22 * @sin(std.math.pi * t);
            },
            .rest => {
                const t = smooth(0, 1, 1 - (v.input.remaining - alpha * clock.TICK) / controls.rise_s);
                height *= if (v.asleep) 1 - 0.6 * t else 0.4 + 0.6 * t;
            },
            .none, .lunge, .grip, .held, .fish, .ride => {},
        };
        return geo.local(base, @floatCast(yaw), .{ 0, @floatCast(height), @floatCast(advance) });
    }
};

fn smooth(start: f64, end: f64, t: f64) f64 {
    const p = std.math.clamp((t - start) / (end - start), 0, 1);
    return p * p * (3 - 2 * p);
}

/// Whether a played lunger still recovers from its last lunge.
pub fn breathless(s: *const Sim) bool {
    const t = @import("../game/player/played_animal.zig").target(s) orelse return false;
    if (t != .dinosaur) return false;
    const w = &s.population.?.herd.plans[t.dinosaur.index].wild;
    return w.water.rest > 0 and w.manual.action == .none;
}

pub fn current(s: *const Sim) ?View {
    const t = @import("../game/player/played_animal.zig").target(s) orelse return null;
    const b = &s.population.?.herd;
    // An egg sees from its own crown and keeps the camera close.
    if (t == .egg) {
        const body = @import("../game/player/played_animal.zig").body(s) orelse return null;
        return .{ .input = .{}, .height = 0.9 * body.size, .length = 4.5, .bite_s = 1 };
    }
    if (t == .stock) {
        const i = controls.stockRow(s, t.stock) orelse return null;
        const a = b.kernel.stockRow(i);
        return .{
            .input = b.stock.social[i].manual,
            .pig = true,
            .move = strike.stockWeapon(a),
            .height = 0.7,
            .length = 1.35,
            .head = a.head,
            .bite_s = strike.stockPeriod(a),
            .water = controls.swimming(a),
            .roots = a.state == park.animals.ST.ST_GRAZE,
            .fruit = a.state == park.animals.ST.ST_FORAGE,
            .scavenging = a.state == park.animals.ST.ST_SCAVENGE,
            .calling = calling(s),
            .asleep = controls.stockAsleep(b, i),
            .weary = a.has(park.animals.SF.SF_WINDED),
            .blown = a.has(park.animals.SF.SF_BLOWN),
        };
    }
    const h = t.dinosaur;
    if (!s.population.?.registry.contains(h)) return null;
    const p = &b.plans[h.index];
    const d = b.kernel.dinoRow(h.index);
    const size = p.growth.scale * p.growth.build * (0.4 + 0.6 * d.growth);
    // How low the head goes with the body (`motion.prowl`).
    const bow = 0.15 + 0.35 * @import("../game/dinosaurs/stalking.zig").of(p.wild.kind).low;
    return .{
        .input = p.wild.manual,
        .height = @import("../game/wildlife/wild_water.zig").head(p, d),
        .length = (p.growth.body[3] + p.growth.body[5]) * size,
        .move = strike.weapon(b, h.index),
        .bite_s = strike.period(b, h.index),
        .asleep = d.state == @import("park").animals.DS.DS_DOZE,
        .aloft = p.wild.airborne,
        .weary = p.fatigue >= rest.winded,
        .blown = if (p.wild.airborne) p.spent >= 0.75 else rest.isBlown(d),
        .calling = calling(s),
        .water = lurker.ambusher(b, h.index) and lurker.inWater(d),
        .lurks = lurker.ambusher(b, h.index),
        .low = b.ecology.crouched,
        .shallow = lurker.shallow(b, h.index),
        .stalks = @import("../game/player/played_animal.zig").canStalk(s),
        .stoop = .{ b.ecology.stoop[0] * bow, b.ecology.stoop[1] * bow },
        .stalking = @import("park").animals.creeping(d),
        .sunk = if (lurker.ambusher(b, h.index) and lurker.inWater(d)) lurker.sunk(b, h.index) else null,
        .hidden = lurker.hidden(b, h.index),
        .drags = lurker.inWater(d),
    };
}

fn calling(s: *const Sim) bool {
    const c = &s.owner.call;
    return c.tick != 0 and s.time.tick < c.tick + 3 * clock.HZ / 2;
}
