//! Body condition (Matt, 2026-12-23): the fat and muscle a dinosaur carries.
//! `Dino.hunger` is its stomach, which one good meal fills. Its body answers
//! to how well it has fed for days, so a hungry spell shows and lasts. Thin
//! animals lay later and fewer eggs, catch and die of illness more easily,
//! and last less long on an empty stomach. One rule for the AI and the
//! played animal, in every mode.
const std = @import("std");
const park = @import("park");
const an = park.animals;
const Batch = @import("dinos.zig").DinoBatch;
const Plan = @import("dinos.zig").Plan;
const massOf = @import("dino_damage.zig").massOf;

/// At this hunger or less it keeps all its fat. From there the condition it
/// settles at falls evenly, to nothing before the stomach is empty.
const well_fed = 0.35;
const falls = 2.0;

/// Days in which it goes most of the way (63%) to that condition, for an
/// animal of a ton. Large bodies live off their fat for longer, by the
/// fourth root of the weight. A year is 24 days, so a day stands for two
/// weeks: 1.3 days for a Deinonychus, over four for a Tyrannosaurus.
const change_days = 2.5;
const least_kg = 20.0;

/// Below `thin` a female lays nothing. From `sound` up, condition costs an
/// animal nothing.
const thin = 0.25;
const sound = 0.7;
/// Living off its fat, an animal with an empty stomach loses no health until
/// this is left.
const spent = 0.5;

/// The condition it would settle at if it stayed this hungry. Below zero for
/// an empty stomach, so that a starving body does run out.
fn settles(hunger: f64) f64 {
    return 1 - falls * @max(0, hunger - well_fed);
}

fn changeDays(d: *const an.Dino, p: *const Plan) f64 {
    return change_days * std.math.pow(f64, @max(least_kg, massOf(d, p)) / 1000, 0.25);
}

/// One step, after the herd's needs.
pub fn step(b: *Batch, i: usize, dt: f64) void {
    const d = b.kernel.dinoRow(i);
    const p = &b.plans[i];
    const goal = settles(d.hunger);
    // Most animals are well fed and in full condition.
    if (goal == 1 and p.flesh == 1) return;
    const share = dt / (b.kernel.tune.Game_DAY_LENGTH * changeDays(d, p));
    p.flesh = std.math.clamp(p.flesh + (goal - p.flesh) * @min(1, share), 0, 1);
    // An approach never quite ends. Full is full.
    if (goal == 1 and p.flesh > 0.999) p.flesh = 1;
}

/// How far condition carries an animal's body beyond bare survival: 0 when
/// thin, 1 from sound condition up.
pub fn vigor(p: *const Plan) f64 {
    return std.math.clamp((p.flesh - thin) / (sound - thin), 0, 1);
}

/// Calendar days until she lays, at her present condition.
pub fn layDays(b: *const Batch, p: *const Plan, tick: u64) f64 {
    const left = @max(0, p.wild.kind.profile().every - p.wild.breed_days);
    return @import("nesting.zig").Calendar.of(b, tick).wait(left, @max(0.1, vigor(p)));
}

/// The eggs of a clutch that a well-fed female would have laid `full` of.
pub fn clutch(p: *const Plan, full: u8) u8 {
    const eggs = @as(f64, @floatFromInt(full)) * (0.5 + 0.5 * vigor(p));
    return @max(1, @as(u8, @intFromFloat(@round(eggs))));
}

/// How much likelier it is to catch an illness, and to die of it.
pub fn frailty(p: *const Plan) f64 {
    return 2 - vigor(p);
}

/// How fast an empty stomach takes its health, beside `Dino.starve`.
pub fn drain(p: *const Plan) f64 {
    return 1.5 * std.math.clamp(1 - p.flesh / spent, 0, 1);
}

/// How gaunt it looks, 0 to 1.
pub fn gaunt(p: *const Plan) f64 {
    return std.math.clamp((0.75 - p.flesh) / 0.6, 0, 1);
}

/// A word for the player, or null while there is nothing to say.
pub fn word(p: *const Plan) ?[]const u8 {
    return if (p.flesh < thin) "Starved" else if (p.flesh < 0.5) "Very thin" else if (p.flesh < sound) "Thin" else null;
}

test {
    _ = @import("condition_test.zig");
}
