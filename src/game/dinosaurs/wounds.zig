//! Wounds that last (Matt, 2026-12-23). `Dino.health` is how fit an animal
//! is now. Hunger, thirst and illness wear it down, and a few minutes of
//! food and water bring it back. A wound holds part of it down until the
//! flesh has closed, which takes days. The AI and the played animal share
//! this, in every mode, and so do goats and pigs (`stock_body.zig`).
const std = @import("std");
const park = @import("park");
const an = park.animals;
const tm = park.timers;
const Batch = @import("dinos.zig").DinoBatch;
const Plan = @import("dinos.zig").Plan;
const strike = @import("strike.zig");

/// Share of a mortal wound that closes in a day on its feet. Lying down it
/// closes twice as fast, so with ordinary sleep the worst takes about four
/// days, two months in the reserve's year of 24 days.
const heal_a_day = 0.2;
const lying = 2.0;
/// Hungry or thirsty it heals half as fast, starving or sick not at all.
const wanting = 0.5;
/// Seconds a wound leaves a trail of blood that a hunter can follow.
pub const bleeds_s = 240.0;
/// A blow that takes this share of its health can lame it.
const hard = 0.06;

pub const Wound = extern struct {
    /// The share of its health it cannot get back yet.
    depth: f64 = 0,
    bleed_s: f64 = 0,
    /// 1 once a ranger has seen to it, until the next wound.
    dressed: f64 = 0,

    pub fn valid(w: Wound) bool {
        return w.depth >= 0 and w.depth <= 1 and w.bleed_s >= 0 and w.bleed_s <= bleeds_s and (w.dressed == 0 or w.dressed == 1);
    }

    /// How its owner fares: the worse of hunger and thirst, illness, and
    /// whether it lies down.
    pub const Rest = struct { want: f64, sick: bool, down: bool };

    /// `dt` seconds of healing.
    pub fn close(w: *Wound, dt: f64, day: f64, how: Rest) void {
        if (std.meta.eql(w.*, .{})) return;
        w.bleed_s = tm.down(w.bleed_s, dt);
        if (how.want >= 1 or how.sick) return;
        const rate = heal_a_day * (if (how.down) @as(f64, lying) else 1) * (if (how.want < 0.7) @as(f64, 1) else wanting);
        w.depth = @max(0, w.depth - rate * dt / @max(1, day));
        if (w.depth == 0) w.dressed = 0;
    }

    /// The most health it can have now.
    pub fn limit(w: Wound) f64 {
        return 1 - w.depth;
    }

    /// Days until it has closed, fed and with ordinary sleep.
    pub fn days(w: Wound) f64 {
        return w.depth / (heal_a_day * (1 + (lying - 1) / 3.0));
    }
};

/// Two rivals of a kind shove and nip until one gives way. What such a
/// duel takes is mostly breath, and this share of it is a wound.
const duel = 0.25;

/// How much of what this attacker's blow takes is a wound.
pub fn depth(b: *const Batch, by: usize) f64 {
    return if (b.kernel.dinoRow(by).state == an.DS.DS_FIGHT) duel else 1;
}

/// A blow has just taken `share` of its health.
pub fn cut(w: *Wound, share: f64) void {
    if (share <= 0) return;
    w.depth = @min(1, w.depth + share);
    w.bleed_s = bleeds_s;
    w.dressed = 0;
}

/// A hard natural blow may land on a leg. A tail swings low, so it does
/// more often. `Dino.lame` slows the animal and shows in its walk.
pub fn lame(b: *Batch, i: usize, share: f64, by: usize) void {
    const d = b.kernel.dinoRow(i);
    buckle(&d.lame, share, if (strike.weapon(b, by) == .tail) 0.5 else leg_odds, d.number, 0x6c616d65);
}

/// How often a hard blow lands on a leg.
pub const leg_odds = 0.3;

/// The limp such a blow leaves. `stream` keeps the draws of the two tables
/// apart, whose animals are numbered alike.
pub fn buckle(limp: *f64, share: f64, odds: f64, number: f64, stream: u64) void {
    if (share < hard) return;
    const w = park.world.get();
    var rng = park.rng.at(w.seed, @intFromFloat(number), w.tick, stream);
    if (rng.float() >= odds) return;
    limp.* = @min(0.9, limp.* + std.math.clamp(2 * share, 0.2, 0.6));
}

/// One step of healing, after the herd's needs.
pub fn heal(b: *Batch, i: usize, dt: f64) void {
    const p = &b.plans[i];
    const d = b.kernel.dinoRow(i);
    p.wound.close(dt, b.kernel.tune.Game_DAY_LENGTH, .{
        .want = @max(d.hunger, d.thirst),
        .sick = @as(u32, @intFromFloat(d.dflags)) & an.DF.DF_SICK != 0,
        .down = d.state == an.DS.DS_SLEEP or d.state == an.DS.DS_DOZE or p.wild.manual.action == .rest,
    });
    hold(d, p);
}

/// Health never passes what its wounds allow.
pub fn hold(d: *an.Dino, p: *const Plan) void {
    d.health = @min(d.health, p.wound.limit());
}

/// A ranger cleans and closes what can be closed: half of the wound and of
/// the limp are left.
pub fn dress(health: *f64, w: *Wound, limp: *f64) void {
    w.* = .{ .depth = 0.5 * w.depth, .dressed = if (w.depth > 0) 1 else 0 };
    limp.* *= 0.5;
    health.* = @min(w.limit(), health.* + 0.15);
}

test {
    _ = @import("wounds_test.zig");
}
