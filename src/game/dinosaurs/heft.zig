//! What an animal's size does to a blow (Matt, 2026-12-23: yes to "make
//! large prey harder for one small hunter to bring down"). Catalog health
//! hardly grows with the body: an Edmontosaurus weighs 70 Deinonychus and
//! has little more than three times their health, which let one of them kill
//! it alone in half a minute. Two things follow from size instead. Small
//! jaws only get through the hide of a much bigger animal, so a bite does
//! less. And the kick of a much bigger animal does more, and throws a small
//! one off, so it has to come back before it can bite again.
//!
//! There is no rule for packs. A kicking animal hits one hunter at a time,
//! so the others go on biting while a lone one is thrown again and again.
const std = @import("std");
const park = @import("park");
const damage = @import("dino_damage.zig");
const riding = @import("riding.zig");
const Batch = @import("dinos.zig").DinoBatch;
const an = park.animals;

/// Up to this many times heavier, about twice as long, a body is no trouble
/// to get through, and a blow is worth what the catalog says.
const fair = 8.0;
/// Seconds before one that was thrown can bite again.
const thrown_s = 1.5;

/// How much of an ordinary blow one does that weighs `by` to one that weighs
/// `on`. It goes by length, how deep teeth reach into a body: an animal of
/// 64 times the weight is four times as thick and takes half.
pub fn between(by: f64, on: f64) f64 {
    const ratio = on / @max(1e-6, by);
    if (ratio > fair) return std.math.cbrt(fair / ratio);
    if (ratio * fair < 1) return std.math.cbrt(1 / @max(1e-6, ratio * fair));
    return 1;
}

/// The same between two animals. A hatchling of a giant has soft skin and no
/// force in its legs yet, so its weight counts only as it grows.
pub fn of(b: *const Batch, by: usize, on: usize) f64 {
    const from = damage.bodyMass(b, by);
    const to = damage.bodyMass(b, on);
    const bigger = b.kernel.dinoRow(if (from > to) by else on);
    return std.math.lerp(1, between(from, to), std.math.clamp(bigger.growth, 0, 1));
}

/// How much of an ordinary bite gets through. Big jaws gain nothing: their
/// bite is already more than a small animal survives.
pub fn hide(b: *const Batch, by: usize, on: usize) f64 {
    return @min(1, of(b, by, on));
}

/// A blow from a much bigger animal has landed on `i`. It loses its footing
/// and the bite, meal or drink it was at. False if the attacker is not that much bigger.
pub fn throw(b: *Batch, i: usize, by: usize) bool {
    if (of(b, by, i) <= 1) return false;
    const a = &b.plans[i].wild.manual;
    if (a.action == .ride) riding.leave(b, i, thrown_s);
    const stops = switch (a.action) {
        .none, .strike, .eat, .drink, .fish => true,
        .rest, .lunge, .grip, .held, .ride => false,
    };
    if (stops) a.* = .{ .remaining = thrown_s, .dx = a.dx, .dz = a.dz, .run = a.run };
    const d = b.kernel.dinoRow(by);
    damage.recoil(b, i, 1, d.x, d.z);
    return true;
}

test {
    _ = @import("heft_test.zig");
}
