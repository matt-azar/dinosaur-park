//! A dinosaur's need for rest, the counterpart of the owner's energy
//! (`survival_health.zig`). One figure, `Plan.fatigue`, runs from 0
//! (rested) to 1 (spent) in parks, reserves and missions, for the AI's
//! animals and the played one alike (Matt, 2026-12-21).
//!
//! - It builds with time and effort and falls while the animal lies down.
//! - From `winded` on the animal cannot run, unless for its life, and
//!   looks for its bed first.
//! - Spent, it lies down where it stands, unless it is fleeing, fighting,
//!   eating, drinking, in the water or in the air.
//! - Having dropped, it sleeps on until it is no longer winded.
//!
//! Stamina is a separate figure with its own meter (Matt, 2026-12-22).
//! Sprinting and flapping use it up, `Plan.spent` (0 fresh, 1 spent), and
//! half a minute on the ground brings it back without sleep. A run costs
//! none. Neither figure changes the other. Out of stamina, an animal still
//! runs, but it cannot sprint or take off until it has some back.
const std = @import("std");
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const ai = @import("behavior.zig");
const dinos = @import("dinos.zig");
const winded_bit = an.DF.DF_WINDED;
const blown_bit = an.DF.DF_BLOWN;

/// The owner cannot run below 15% energy either (`survival.canRun`).
pub const winded = 0.85;
/// A nap ends here, or at the end of its usual time if that is later.
pub const rested = 0.24;
/// Below this, ordinary hunger and thirst can wake a sleeper.
const light = 0.5;
/// Game seconds asleep from spent to fully rested.
pub const recovery_s = 85.0;
/// A played animal is steered at a run most of the time, so it tires at a
/// third of the AI's rate: about 5 minutes of running, 10 of walking.
const played_share = 1.0 / 3.0;
/// 0.3.1's tiring rate had no consequences. Now that rest is compulsory it
/// builds a little slower, so big grazers keep the hours they need to eat.
const wild_share = 0.75;

/// Game seconds of sprinting from fresh to spent, for every dinosaur.
/// Matt (2026-12-22) had all stamina run out twice as fast as at first.
pub const sprint_s = 12.5;
/// This close to spent counts as out of stamina: a run gives a sliver back
/// between the step that spends the last of it and the check.
const empty = 0.98;
/// Out of stamina, it can sprint or take off again from here down.
const recovered = 0.7;
/// Game seconds standing still, or lying down, from spent to fresh.
/// Walking takes twice as long, a run four times.
pub const breath_s = 30.0;
/// The same for a flyer that glides. Soaring rests it, slowly.
const soar_s = 240.0;
/// Joules a grown Quetzalcoatlus of 250 kg flaps with from fresh to
/// spent: 37 s at cruise power, 12 s at a full burst. Animals its size
/// are thought to have flapped in short anaerobic bursts and soared in
/// between (Witton and Habib, 2010). In still air a glide gives back a
/// third of what staying level takes, so no mix of the two keeps it up.
const flap_j = 300e3;
/// Its flapping fades over this last share of its stamina.
const fade = 0.15;
/// The AI's flyers follow set arcs, so they pay by the flight: the leap
/// and climb, then so much a second for a flight that is mostly soaring.
const leap = 0.3;
const cruise = 1.0 / 120.0;

/// What is left, 0 to 1.
pub fn stamina(p: *const dinos.Plan) f64 {
    return 1 - p.spent;
}
/// Hard effort uses up stamina.
pub fn exert(p: *dinos.Plan, amount: f64) void {
    p.spent = @min(1, p.spent + amount);
}
/// A step of flapping that did `joules` of work.
pub fn flapped(p: *dinos.Plan, joules: f64) void {
    exert(p, joules / flap_j);
}
/// How hard a flyer can still beat its wings, 0 to 1.
pub fn wingPower(p: *const dinos.Plan) f64 {
    return @min(1, stamina(p) / fade);
}
/// Its wings gave out: it gets its breath back like one with none left.
pub fn wearOut(d: *an.Dino) void {
    d.dflags = @floatFromInt(bits(d) | blown_bit);
}
/// Whether a flyer has the strength to take off.
pub fn canLaunch(d: *const an.Dino, p: *const dinos.Plan) bool {
    return !isWinded(d) and !isBlown(d) and p.spent < winded;
}
/// An AI flyer's takeoff and a step of its flight.
pub fn launch(p: *dinos.Plan) void {
    exert(p, leap);
}
fn breathe(d: *const an.Dino, p: *dinos.Plan, dt: f64) void {
    if (p.wild.airborne) {
        // The played flyer pays for its flapping where it flies.
        if (p.wild.air.stray != .played) return exert(p, dt * cruise);
        p.spent = @max(0, p.spent - dt / soar_s);
        return;
    }
    const pace = d.speed / d.walk;
    if (sprinting(d)) return exert(p, dt / sprint_s);
    const ease: f64 = if (pace > 1.05) 0.25 else 1 - 0.5 * @min(1, pace);
    p.spent = @max(0, p.spent - dt * ease / breath_s);
}

fn bits(d: *const an.Dino) u32 {
    return @intFromFloat(d.dflags);
}
/// Too sleepy to run.
pub fn isWinded(d: *const an.Dino) bool {
    return bits(d) & winded_bit != 0;
}
/// Out of stamina, until enough of it is back.
pub fn isBlown(d: *const an.Dino) bool {
    return bits(d) & blown_bit != 0;
}
/// It is under way at a sprint, not just told to.
pub fn sprinting(d: *const an.Dino) bool {
    const go: u32 = @intFromFloat(d.go);
    return go & an.GO.GO_SPRINT != 0 and d.speed > 1.05 * d.walk and bits(d) & (winded_bit | blown_bit) == 0;
}
/// Too tired to be woken by anything short of a wound.
pub fn dropped(d: *const an.Dino, p: *const dinos.Plan) bool {
    return p.fatigue >= winded and (ai.state(d) == .doze or p.wild.manual.action == .rest);
}

/// One step of tiring or recovering. The walker reads the winded flag.
pub fn tire(d: *an.Dino, p: *dinos.Plan, dt: f64, day_s: f64) void {
    switch (ai.state(d)) {
        .sleep, .doze, .bask => p.fatigue = @max(0, p.fatigue - dt / recovery_s),
        else => {
            const played = bits(d) & an.DF.DF_CONTROLLED != 0;
            // A glide costs what a walk does, however fast it is.
            const effort = (1 + if (p.wild.airborne) 1 else d.speed / d.walk) * @as(f64, if (played) played_share else wild_share);
            p.fatigue = @min(1, p.fatigue + dt * effort / day_s);
        },
    }
    breathe(d, p, dt);
    mark(d, p);
}
/// Fear and a fight carry the AI's animal at a run until it is spent.
/// Without that a tired herd is run down far too easily in a reserve.
fn mark(d: *an.Dino, p: *const dinos.Plan) void {
    const limit: f64 = switch (ai.state(d)) {
        .flee, .fight, .defend => 1,
        else => winded,
    };
    var next = bits(d) & ~@as(u32, winded_bit | blown_bit);
    if (p.fatigue >= limit) next |= winded_bit;
    if (p.spent >= @as(f64, if (isBlown(d)) recovered else empty)) next |= blown_bit;
    d.dflags = @floatFromInt(next);
}
/// A mission's animal needs no sleep, for there is no time for it. A
/// mission's flyer flaps for free, as Ridge Lift was tuned.
pub fn refresh(d: *an.Dino, p: *dinos.Plan, flies: bool) void {
    p.fatigue = 0;
    if (flies) p.spent = 0;
    mark(d, p);
}

/// Whether it can lie down here: on dry ground, not in the air or carried.
pub fn canLie(d: *const an.Dino, p: *const dinos.Plan) bool {
    if (p.wild.airborne or d.has(sp.DEAD | sp.GONE | sp.CARRIED)) return false;
    const m = &park.world.get().map;
    const at = m.cellOf(d.x, d.z);
    return m.inBounds(at.x, at.z) and (!m.isWater(at.x, at.z) or m.isBridge(at.x, at.z));
}

/// A spent AI animal lies down on the spot.
pub fn collapse(r: *ai.Routine) bool {
    if (r.plan.fatigue < 1 or r.plan.wild.foray >= 0) return false;
    switch (ai.state(r.d)) {
        .idle, .wander, .patrol, .watch, .investigate, .to_food, .to_water, .to_rest, .hunt, .follow, .greet, .play, .spar => {},
        else => return false,
    }
    if (!canLie(r.d, r.plan)) return false;
    r.rest();
    return true;
}

/// A tired animal rests before it sees to ordinary hunger or thirst.
/// Returns whether the rest settles this decision.
pub fn first(r: *ai.Routine) !bool {
    const p = r.plan;
    const d = r.d;
    if (dropped(d, p)) return true;
    if (d.hunger >= 0.7 or d.thirst >= 0.7) return false;
    switch (ai.state(d)) {
        .doze => return p.fatigue > light,
        .to_rest => return p.fatigue >= winded,
        .idle, .wander, .patrol, .watch, .investigate => {
            if (p.fatigue < winded) return false;
            try @import("habits.zig").seekBed(r);
            return true;
        },
        else => return false,
    }
}

pub fn lying(d: *const an.Dino) bool {
    return switch (ai.state(d)) {
        .sleep, .doze, .bask, .wallow => true,
        else => false,
    };
}
/// Game seconds a waking animal takes to get to its feet. Only a threat
/// moves it sooner. The drawing's time is `pose.settle_s`.
pub const rise_s = 1.6;
pub fn rise(d: *an.Dino, p: *dinos.Plan) void {
    ai.pause(p, d, .idle, 0);
    p.think = rise_s;
}

/// How long a nap must last to leave the animal rested.
pub fn nap(p: *const dinos.Plan) f64 {
    return @max(0, p.fatigue - rested) * recovery_s;
}

test {
    _ = @import("rest_test.zig");
}
