//! When an animal goes for food or water (Matt, 2026-12-22). One curve for
//! dinosaurs, goats and pigs, in parks and reserves. A need starts to count
//! as soon as the animal is less than full, and decides how far it will go:
//! a few steps at first, any distance once it is badly off. What it does
//! when it gets there belongs to the hunt, the grazing and the water visit.
const std = @import("std");
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const ai = @import("behavior.zig");
const Batch = @import("dinos.zig").DinoBatch;
const Plan = @import("dinos.zig").Plan;
const habits = @import("habits.zig");
const tired = @import("rest.zig");

pub const felt = an.felt;

/// Seconds from empty to full, for any animal. A drink or a meal has to last
/// long enough to be a risk (Matt, 2026-12-22: "An herbivore should have to
/// take more of a risk to drink"). Most go at a third to half empty.
pub const drink_s = 45.0;
/// Grass or leaves, for a dinosaur. Its steps to fresh grass come on top
/// (`cropping.zig`). Goats and pigs take 120 s (`Stock_MEAL_DAYS`).
pub const plants_s = 40.0;
/// How long it feeds at one tree before it looks up and chooses again.
pub const plants_stop_s = 16.0;
/// A feeder's food lies in a heap, and others wait for the place.
pub const feeder_s = 12.0;
/// A goat or pig, in parks and reserves alike.
pub const meat_s = 50.0;
/// A dinosaur's carcass, which has more to bite off at a time.
pub const carcass_s = 31.0;

/// Needs an animal at rest does not get up for, and that a wild day animal
/// sleeps through at night.
const lying_down = 0.25;
const at_night = 0.6;
/// Grazers rest at midday and late in the evening.
const off_hours = 0.2;

/// Something free this near is taken in passing, on the way elsewhere.
const passing_m = 30.0;

fn over(need: f64, cost: f64) f64 {
    return @max(0, (need - cost) / (1 - cost));
}

/// How far out of its way an animal goes for free food or water, in meters.
/// About 8 at first, 15 at a need of 0.1, 43 at 0.2, 110 at 0.3, and any
/// distance from `anywhere`.
pub fn detour(need: f64) f64 {
    if (need <= 0) return 0;
    if (need >= anywhere) return std.math.inf(f64);
    return 8 + 400 * need * need / (anywhere - need);
}
pub const anywhere = 0.65;

/// How far off a hunter starts after living prey, in meters. A hunt costs
/// more than a carcass, so appetite counts for less. Penned livestock cannot
/// get away and the park pays for it, so an exhibit's hunter waits until it
/// has room for the meal.
pub fn chase(b: *const Batch, need: f64) f64 {
    const pull = if (b.kernel.env.reserve) need else over(need, 0.25);
    return 400 * pull * pull;
}

/// How eager an animal is to start something it could do anywhere, as the
/// chance for each decision.
pub fn eager(need: f64) f64 {
    return @min(1, 4 * need * need);
}

/// How hungry a dinosaur feels, less what it takes to rouse it.
pub fn hunger(b: *const Batch, d: *const an.Dino, p: *const Plan) f64 {
    const least = bar(b, d, p);
    const f = over(felt(d.hunger), least);
    return if (least == 0 and !d.has(sp.CARNIVORE) and f < 0.5 and offHours(b, d)) over(f, off_hours) else f;
}

pub fn thirst(b: *const Batch, d: *const an.Dino, p: *const Plan) f64 {
    return over(felt(d.thirst), bar(b, d, p));
}

fn bar(b: *const Batch, d: *const an.Dino, p: *const Plan) f64 {
    if (@as(u32, @intFromFloat(d.dflags)) & an.DF.DF_CONTROLLED != 0) return 0;
    return if (habits.sleepsNow(b, p)) at_night else if (tired.lying(d)) lying_down else 0;
}

fn offHours(b: *const Batch, d: *const an.Dino) bool {
    if (b.ecology.species.len == 0) return false;
    const t = habits.timeOf(b, d);
    return !(t < 0.29 or (t > 0.66 and t < 0.89));
}

/// How thirsty a goat or pig feels, less what it takes to rouse it.
pub fn stockThirst(b: *const Batch, a: *const an.Stock) f64 {
    return over(felt(a.thirst), switch (@as(u8, @intFromFloat(a.state))) {
        an.ST.ST_REST, an.ST.ST_WALLOW, an.ST.ST_SHADE, an.ST.ST_SHELTER => if (b.kernel.env.dark) at_night else lying_down,
        else => 0,
    });
}

/// Looking along every shore is dear, so an animal in no hurry does it on
/// every other decision. It cannot walk past a pond in that time.
pub fn looks(need: f64, rng: *park.rng.Rng) bool {
    return need >= 0.5 or (need > 0 and rng.float() < 0.5);
}

/// Takes a carcass or a drink within a few steps, whatever errand it is on.
/// On an errand it only turns aside for something nearer than half the way
/// left to go. Returns whether it set out.
pub fn passing(r: *ai.Routine) !bool {
    const b = r.turn.batch;
    const d = r.d;
    const p = r.plan;
    if (b.ecology.species.len == 0 or r.turn.searches == 0 or tired.lying(d)) return false;
    const was = ai.state(d);
    var most: f64 = passing_m;
    switch (was) {
        .idle, .wander, .patrol, .watch, .investigate, .follow, .to_rest => {},
        .to_food, .to_water, .to_swim => {
            if (p.goal < 0 or p.route.empty()) return false;
            const at = r.center(p.goal);
            most = @min(most, 0.5 * an.hyp(at.x - d.x, at.z - d.z));
        },
        // Creeping up on prey, a meal that costs nothing is better. Once
        // it rushes it sees nothing else.
        .hunt => if (!d.has(sp.STALKING)) return false,
        else => return false,
    }
    // Meat it already makes for is not swapped for other meat.
    const fed = was == .to_food and d.has(sp.CARNIVORE);
    // The lesser need does not hold up the greater one: the stronger that
    // one is, the closer the other has to be.
    const dry = thirst(b, d, p);
    const hungry = hunger(b, d, p);
    if (d.has(sp.CARNIVORE) and !fed) {
        const near = if (dry > hungry) most * (1 - dry) * (1 - dry) else most;
        const reach = @min(near, detour(hungry));
        if (reach > 0) if (@import("hunting_select.zig").carrion(b, d, p, r.region, reach)) |meat| {
            if (try r.routeTo(meat.cell, .to_food)) {
                meat.choose(d, p);
                return true;
            }
            ai.passOver(p, d, meat.cell);
        };
    }
    if (was == .to_water or was == .hunt) return false;
    // Badly off for water, it turns aside whatever its hunger, or it dies of
    // thirst on the way to food.
    if (dry >= anywhere) most = passing_m else if (hungry > dry) most *= (1 - hungry) * (1 - hungry);
    // The lake a swimmer is bound for can be far. Badly off, it drinks at
    // the first water there is.
    if (was == .to_swim and dry >= anywhere) most = std.math.inf(f64);
    return looks(dry, &r.rng) and try r.drinkInPassing(@min(most, detour(dry)));
}

test "a need reaches a few steps at first and any distance when desperate" {
    const t = std.testing;
    try t.expectEqual(0, detour(0));
    try t.expect(detour(0.01) > 7 and detour(0.01) < 9);
    var last: f64 = 0;
    for (1..100) |i| {
        const f = @as(f64, @floatFromInt(i)) / 100;
        try t.expect(detour(f) >= last and eager(f) <= 1);
        last = detour(f);
    }
    try t.expect(std.math.isInf(detour(anywhere)));
    // Full for a while after a meal, and then empty at the same moment.
    try t.expectEqual(0, felt(0.1));
    try t.expectEqual(1, felt(1));
}
