//! What becomes of a carcass nobody finishes. It spoils after a while, so
//! that one kill does not feed a hunter for days (Matt, 2026-12-22: "so
//! carnivores are forced to hunt more often"), and birds strip one left
//! alone. A living animal within six meters keeps the birds off. The two
//! clocks are separate.
const park = @import("park");
const tm = park.timers;
const sp = park.spatial;
const Batch = @import("dinos.zig").DinoBatch;
const hunting = @import("hunting.zig");
const loads = @import("../wildlife/flyer_load.zig");
pub fn wait(number: f64) f64 {
    const n: u64 = @intFromFloat(number);
    return 30 + @as(f64, @floatFromInt((n *% 37) % 31));
}

fn alone(b: *Batch, x: f64, z: f64) bool {
    const g = park.animals.Ground.now();
    const r = g.regionOf(x, z);
    if (r < 0 or g.m.isExhibit(r)) return false;
    return b.kernel.countNear(x, z, 6, (1 << sp.KINDS) - 1, 0, sp.DEAD | sp.CARRIED) == 0;
}

/// Days a goat or pig lasts, and a dinosaur in a park.
const stock_days = 0.5;
const park_days = 0.75;
/// A dinosaur in a reserve: a small one, and the most, from 5 tonnes. With
/// half as much time hunters ate so many that half the herbivores were gone
/// in 30 days.
const small_days = 1.0;
const large_days = 2.0;

/// Seconds after death at which a dinosaur's meat is spoiled.
pub fn dinosaurLife(b: *const Batch, i: usize) f64 {
    const mass = @import("dino_damage.zig").bodyMass(b, i);
    const days = if (b.kernel.env.reserve) @min(large_days, small_days + mass * 0.0002) else park_days;
    return days * b.kernel.tune.Game_DAY_LENGTH;
}
/// The same for a goat or pig.
pub fn livestockLife(b: *const Batch) f64 {
    return stock_days * b.kernel.tune.Game_DAY_LENGTH;
}

fn rot(kg: *f64, age: *f64, timer: *f64, lonely: bool, number: f64, dt: f64, life: f64, rate: f64) bool {
    age.* += dt;
    if (lonely) {
        timer.* = tm.add(timer.*, dt);
        if (timer.* > wait(number)) kg.* = @max(0, kg.* - rate * dt);
    } else timer.* = 0;
    if (kg.* > 0.05 and age.* <= life) return false;
    kg.* = 0;
    return true;
}
pub fn dinosaur(b: *Batch, i: usize, dt: f64) void {
    const p = &b.plans[i];
    if (b.ecology.species.len == 0) return hunting.spoil(p, dt, b.kernel.tune.Game_DAY_LENGTH);
    if (loads.aloft(b, false, i)) return;
    const d = b.kernel.dinoRow(i);
    _ = rot(&p.meat_kg, &p.dead_s, &p.wild.vulture, b.kernel.env.reserve and alone(b, d.x, d.z), d.number, dt, dinosaurLife(b, i), 4);
}
pub fn livestock(b: *Batch, i: usize, dt: f64, refresh: bool) bool {
    const k = b.kernel;
    const a = k.stockRow(i);
    const body = &b.stock.extra[i];
    const state = &b.stock.social[i];
    if (loads.aloft(b, true, i)) return false;
    if (refresh and b.ecology.species.len != 0) state.lonely = alone(b, a.x, a.z);
    return rot(&body.meat_kg, &body.dead_s, &state.vulture, state.lonely, a.number, dt, livestockLife(b), 1.5);
}

test "wildlife carrion draws scavengers unless live animals interrupt them" {
    const t = @import("std").testing;
    var kg: f64 = 45;
    var age: f64 = 0;
    var birds: f64 = 0;
    try t.expect(!rot(&kg, &age, &birds, true, 1, 36, 480, 1.5));
    try t.expectEqual(45, kg);
    try t.expect(!rot(&kg, &age, &birds, true, 1, 1, 480, 1.5));
    try t.expectEqual(43.5, kg);
    try t.expect(!rot(&kg, &age, &birds, false, 1, 4, 480, 1.5));
    try t.expectEqual(41, age);
    try t.expectEqual(0, birds);
    // Company keeps the birds off, not the rot.
    try t.expect(!rot(&kg, &age, &birds, false, 1, 400, 480, 1.5));
    try t.expect(kg > 0);
    try t.expect(rot(&kg, &age, &birds, false, 1, 40, 480, 1.5));
    try t.expectEqual(0, kg);
}
