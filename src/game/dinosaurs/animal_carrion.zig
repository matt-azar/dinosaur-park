//! A living animal within six meters interrupts scavenging. Carcass age
//! and the wait for birds are separate clocks. A crowded dinosaur carcass
//! in a reserve spoils slowly while carnivores take turns at the meat.
const park = @import("park");
const tm = park.timers;
const sp = park.spatial;
const Batch = @import("dinos.zig").DinoBatch;
const hunting = @import("hunting.zig");
const air = @import("../wildlife/wild_flight.zig");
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
fn rot(kg: *f64, age: *f64, timer: *f64, lonely: bool, number: f64, dt: f64, life: f64, slow: bool, rate: f64) bool {
    age.* += dt * @as(f64, if (slow and !lonely) 0.25 else 1);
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
    const day = b.kernel.tune.Game_DAY_LENGTH;
    if (b.ecology.species.len == 0) return hunting.spoil(p, dt, day);
    const d = b.kernel.dinoRow(i);
    const reserve = b.kernel.env.reserve;
    const days = if (reserve) @min(3.0, 0.75 + @import("dino_damage.zig").bodyMass(b, i) * 0.0005) else 0.75;
    _ = rot(&p.meat_kg, &p.dead_s, &p.wild.vulture, reserve and alone(b, d.x, d.z), d.number, dt, day * days, reserve, 4);
}
pub fn livestock(b: *Batch, i: usize, dt: f64, refresh: bool) bool {
    const k = b.kernel;
    const a = k.stockRow(i);
    const body = &b.stock.extra[i];
    const state = &b.stock.social[i];
    if (air.aloft(b, i)) return false;
    if (refresh and b.ecology.species.len != 0) state.lonely = alone(b, a.x, a.z);
    return rot(&body.meat_kg, &body.dead_s, &state.vulture, state.lonely, a.number, dt, 0.5 * k.tune.Game_DAY_LENGTH, false, 1.5);
}

test "wildlife carrion draws scavengers unless live animals interrupt them" {
    const t = @import("std").testing;
    var kg: f64 = 45;
    var age: f64 = 0;
    var birds: f64 = 0;
    try t.expect(!rot(&kg, &age, &birds, true, 1, 36, 480, true, 1.5));
    try t.expectEqual(45, kg);
    try t.expect(!rot(&kg, &age, &birds, true, 1, 1, 480, true, 1.5));
    try t.expectEqual(43.5, kg);
    try t.expect(!rot(&kg, &age, &birds, false, 1, 4, 480, true, 1.5));
    try t.expectEqual(38, age);
    try t.expectEqual(0, birds);
}
