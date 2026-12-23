//! Which carnivores are prey to a carnivore of another kind, and fear it
//! (Matt, 2026-12-22: "Large carnivores should eat smaller carnivores if
//! they get hungry enough. Small carnivores should be afraid of large
//! carnivores"). One rule by body mass, for the hunter's choice
//! (`hunting_select.takes`) and for the fear (`herd.alert`, `wary.giveWay`),
//! in parks and reserves.
const std = @import("std");
const park = @import("park");
const damage = @import("dino_damage.zig");
const Batch = @import("dinos.zig").DinoBatch;
const Plan = @import("dinos.zig").Plan;
const an = park.animals;
const sp = park.spatial;

/// The heaviest carnivore another one takes on, as a share of its own mass.
/// A grown Allosaurus is half a Tyrannosaurus.
pub const most = 0.55;
/// How hungry it has to be for one that is no match for it at all, and for
/// one of the heaviest. Meat that bites back comes after easier meals. At
/// 0.55 Deinonychus and Quetzalcoatlus died out in most reserves by day 60.
const peckish = 0.75;
const starving = 0.85;
/// How much farther off such prey counts than a plant eater at that place.
const reluctance = 1.5;

/// The prey's share of the hunter's mass. Null unless they are carnivores of
/// two kinds and the prey is small enough.
fn share(hunter: *const an.Dino, plan: *const Plan, prey: *const an.Dino, prey_plan: *const Plan) ?f64 {
    if (!hunter.has(sp.CARNIVORE) or !prey.has(sp.CARNIVORE) or plan.wild.species == prey_plan.wild.species or plan.attack <= 0) return null;
    const ratio = damage.massOf(prey, prey_plan) / @max(1, damage.massOf(hunter, plan));
    return if (ratio <= most) ratio else null;
}

/// Whether the carnivore `foe` is big enough for the carnivore `i` to fear.
pub fn menaces(b: *const Batch, foe: usize, i: usize) bool {
    return share(b.kernel.dinoRow(foe), &b.plans[foe], b.kernel.dinoRow(i), &b.plans[i]) != null;
}

/// Whether the hunter `d` is hungry enough to eat this carnivore.
pub fn tempts(b: *const Batch, d: *const an.Dino, p: *const Plan, prey: usize) bool {
    const ratio = share(d, p, b.kernel.dinoRow(prey), &b.plans[prey]) orelse return false;
    return d.hunger >= std.math.lerp(peckish, starving, ratio / most);
}

/// How much farther off this carnivore counts than an easy meal in the same
/// place. A faster one gets away from a long run, so it is worth going for
/// only near by, unless it is asleep or badly hurt.
pub fn trouble(d: *const an.Dino, prey: *const an.Dino) f64 {
    if (prey.state == an.DS.DS_SLEEP or prey.state == an.DS.DS_DOZE or prey.health < 0.5) return reluctance;
    const faster = @max(1, prey.run / @max(0.1, d.run));
    return reluctance * faster * faster;
}

test {
    _ = @import("outsized_test.zig");
}
