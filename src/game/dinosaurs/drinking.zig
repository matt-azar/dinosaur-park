//! What a drink does to the animal and to the lake, for every animal that
//! drinks (Matt, 2026-12-23: "Large populations shouldn't be able to sustain
//! themselves on tiny ponds"). In a reserve the water comes out of the lake,
//! and whoever drinks tramples the edge and leaves dung. So a small pond
//! with a big herd turns to mud, which quenches less and makes animals ill.
//! A big lake hardly changes. A park's ponds are looked after.
const std = @import("std");
const park = @import("park");
const needs = @import("needs.zig");
const damage = @import("dino_damage.zig");
const contagion = @import("../wildlife/contagion.zig");
const Batch = @import("dinos.zig").DinoBatch;
const an = park.animals;
const sp = park.spatial;

/// A day and night of a reserve, in seconds.
const day_s = 720.0;
/// How much of a drink from the foulest water does no good.
const waste = 0.5;
/// The chance that a full drink of the foulest water makes it ill. It falls
/// with the cube of how foul the water is, so clean water never does.
const sickening = 0.05;
/// Water this foul is not remembered as a good place to drink.
pub const bad = 0.4;
/// Meters farther that the foulest water counts for an animal that can wait.
pub const avoid_m = 100.0;

/// Liters an animal of this mass drinks in a day (Calder and Braun, 1983:
/// 0.099 of its kilograms to the power 0.9), about 210 at five tonnes.
fn daily(kg: f64) f64 {
    return 0.099 * std.math.pow(f64, kg, 0.9);
}

/// How foul the water at a bank is, 0 to 1.
pub fn foul(x: f64, z: f64) f64 {
    const m = &park.world.get().map;
    const c = m.cellOf(x, z);
    const l = m.lakeAt(c.x, c.z) orelse return 0;
    return l.foul();
}

/// Lowers the thirst of dinosaur `i` by `dt` seconds of drinking.
pub fn dinosaur(b: *Batch, i: usize, dt: f64) void {
    const d = b.kernel.dinoRow(i);
    const tank = daily(damage.massOf(d, &b.plans[i])) / (day_s * @max(1e-5, d.thirst_rate));
    swallow(b, .{ .dinosaur = i }, &d.thirst, d.x, d.z, tank, dt);
}

/// What a goat or pig weighs, in kilograms.
pub fn stockMass(a: *const an.Stock) f64 {
    return @as(f64, if (a.kind == sp.GOAT) 60 else 90) * (0.2 + 0.8 * a.growth);
}

/// The same for goat or pig `i`.
pub fn stock(b: *Batch, i: usize, dt: f64) void {
    const a = b.kernel.stockRow(i);
    const days = b.kernel.thirstDays(a) * b.kernel.tune.Game_DAY_LENGTH / day_s;
    swallow(b, .{ .stock = i }, &a.thirst, a.x, a.z, daily(stockMass(a)) * days, dt);
}

fn swallow(b: *Batch, who: contagion.Patient, thirst: *f64, x: f64, z: f64, tank: f64, dt: f64) void {
    // An animal afloat drinks only while it wants to.
    if (thirst.* <= 0) return;
    const part = dt / needs.drink_s;
    const m = &park.world.get().map;
    const c = m.cellOf(x, z);
    const l = m.lakeAt(c.x, c.z) orelse {
        thirst.* = @max(0, thirst.* - part);
        return;
    };
    const bad_water = l.foul();
    thirst.* = @max(0, thirst.* - part * (1 - waste * bad_water));
    if (l.area > 0) l.taken = @min(@import("../../world/lakes.zig").lowest_m, l.taken + part * tank / 1000 / l.area);
    l.fouling += part * tank;
    if (bad_water > 0) contagion.swallowed(b, who, park.world.get().tick, part * sickening * bad_water * bad_water * bad_water);
}

test {
    _ = @import("waterside_test.zig");
}
