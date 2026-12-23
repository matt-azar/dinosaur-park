//! What a meal could cost a hunter that can fly to the next one (Matt,
//! 2026-12-23: Quetzalcoatlus "should be more selective in going after
//! primarily safe prey, since they can easily travel long distances").
//!
//! `danger` is the share of its health a hunter stands to lose at a meal:
//! by the prey itself, by a herd that charges for it, and by a bigger
//! carnivore beside it. A flyer passes up what costs too much and goes
//! farther for something safer. Real hunger outweighs it, on the curve all
//! animals share (`risk.zig`).
const std = @import("std");
const park = @import("park");
const damage = @import("dino_damage.zig");
const heft = @import("heft.zig");
const strike = @import("strike.zig");
const herd = @import("herd.zig");
const outsized = @import("outsized.zig");
const wary = @import("wary.zig");
const risk = @import("risk.zig");
const memory = @import("memory.zig");
const tired = @import("rest.zig");
const eco = @import("ecology.zig");
const Target = @import("hunting.zig").Target;
const Batch = @import("dinos.zig").DinoBatch;
const an = park.animals;
const sp = park.spatial;
const DS = an.DS;

/// The most a hunter that can wait risks for a meal. One bitten back by a
/// goat loses about a twentieth of its health.
const most = 0.15;
/// How much farther off a meal counts for each whole life it could cost.
const dread = 5.0;
/// A bigger carnivore spoils a place from this near, meters, and is as good
/// as on top of it from `beside_m`.
const beware_m = 40.0;
const beside_m = 15.0;
/// How near one of the herd stands to its young to charge for them, and how
/// near a stranger's meal annoys a big herbivore.
const kin_m = 24.0;
const stranger_m = 8.0;
/// Seconds of blows it takes from a charging giant before it gets away.
const mauled_s = 4.0;

/// How far a flyer sees a meal from the air, in meters, and how much farther
/// it goes for living prey than a hunter on foot. Gliding costs it little.
pub const soar_m = 320.0;
pub const range = 2.5;

/// Whether this hunter picks its meals by their danger: any grown enough to
/// fly on. A played one leaves that to the player.
pub fn choosy(b: *const Batch, d: *const an.Dino, p: *const @import("dinos.zig").Plan) bool {
    return b.ecology.species.len != 0 and d.growth >= 0.5 and b.ecology.species[p.wild.species].flies and
        @as(u32, @intFromFloat(d.dflags)) & an.DF.DF_CONTROLLED == 0;
}

/// Whether it can go far for a meal now.
pub fn soars(b: *const Batch, d: *const an.Dino, p: *const @import("dinos.zig").Plan) bool {
    return choosy(b, d, p) and tired.canLaunch(d, p) and p.wild.foray < 0 and !p.wild.airborne;
}

/// Whether a hunter this hungry takes the risk.
pub fn accepts(d: *const an.Dino, share: f64) bool {
    return share * an.care(0, d.hunger) <= most;
}

/// The factor on the distance to a meal, for the choice between two.
pub fn weight(share: f64) f64 {
    return 1 + dread * share;
}

/// The row of the hunter this plan belongs to.
fn rowOf(b: *const Batch, p: *const @import("dinos.zig").Plan) usize {
    return @divExact(@intFromPtr(p) - @intFromPtr(b.plans.ptr), @sizeOf(@import("dinos.zig").Plan));
}

/// The danger of this meal to a hunter that picks by it, null if it is not
/// worth that to it now. No other hunter minds (0).
pub fn cost(b: *const Batch, d: *const an.Dino, p: *const @import("dinos.zig").Plan, t: Target) ?f64 {
    if (!choosy(b, d, p)) return 0;
    const share = danger(b, rowOf(b, p), t);
    return if (accepts(d, share)) share else null;
}

/// The danger to dinosaur `i` of going after this prey or carcass.
pub fn danger(b: *const Batch, i: usize, t: Target) f64 {
    const d = b.kernel.dinoRow(i);
    const plan = &b.plans[i];
    const whole = @max(1, damage.health(b, i) * d.health);
    const bite = @max(1, plan.attack * (0.4 + 0.6 * d.growth));
    const blows: f64 = switch (t.kind) {
        .quarry => heft.of(b, t.row, i) * strike.retaliation(b, t.row, d.growth) * damage.health(b, t.row) * t.health / (bite * heft.hide(b, i, t.row)),
        .alive => stock: {
            const a = b.kernel.stockRow(t.row);
            // Only grown ones hit back.
            if (a.growth < 1) break :stock 0;
            const hp = b.stock.kinds[@intFromFloat(a.kind)].hp;
            break :stock @as(f64, if (a.kind == sp.GOAT) eco.StockWeapon.goat_damage else pig_damage) * hp * t.health / bite;
        },
        .dinosaur, .livestock => 0,
    };
    return blows / whole + around(b, i, t.x, t.z, if (t.kind == .quarry) t.row else null);
}
const pig_damage = 6.0;

/// The danger to dinosaur `i` of being at (x, z), among whatever stands
/// round it now and with what its band remembers of the place. `prey`: the
/// row whose herd would defend it.
pub fn around(b: *const Batch, i: usize, x: f64, z: f64, prey: ?usize) f64 {
    const d = b.kernel.dinoRow(i);
    const whole = @max(1, damage.health(b, i) * d.health);
    var share: f64 = 0.5 * risk.dread(b, memory.dinosaur(b, i), x, z);
    var near = b.kernel.index.near(x, z, beware_m);
    while (near.next()) |e| {
        const j = e.row();
        if (e.kind() != sp.DINO or j == i or j == prey or e.flags & (sp.DEAD | sp.CARRIED | sp.GONE) != 0) continue;
        const other = b.kernel.dinoRow(j);
        const gap = an.hyp(other.x - x, other.z - z);
        if (gap >= beware_m or b.plans[j].wild.airborne or other.state == DS.DS_SLEEP) continue;
        if (other.has(sp.CARNIVORE)) {
            // One it can't see, such as a Deinosuchus under water, is not weighed.
            if (outsized.menaces(b, j, i) and wary.shows(b, j) > 0)
                share += @min(1, (beware_m - gap) / (beware_m - beside_m));
        } else {
            const kin = prey != null and b.plans[j].wild.species == b.plans[prey.?].wild.species;
            if (gap < @as(f64, if (kin) kin_m else stranger_m) and herd.undersized(b, j, i))
                share += heft.of(b, j, i) * strike.retaliation(b, j, d.growth) * mauled_s / whole;
        }
    }
    return share;
}

test {
    _ = @import("safe_prey_test.zig");
}
