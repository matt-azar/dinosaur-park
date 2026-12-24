//! Wounds and condition of a goat or pig, by the dinosaurs' own rules
//! (`wounds.zig`, `condition.zig`), for the AI and the played animal in
//! every mode. A dinosaur keeps the same in its `Plan` and its row.
const std = @import("std");
const park = @import("park");
const an = park.animals;
const SF = an.SF;
const wounds = @import("../dinosaurs/wounds.zig");
const condition = @import("../dinosaurs/condition.zig");
const Batch = @import("../dinosaurs/dinos.zig").DinoBatch;

pub const Body = extern struct {
    wound: wounds.Wound = .{},
    /// 0 sound, up to 0.9. It slows the animal and shows in its walk.
    lame: f64 = 0,
    /// The fat and muscle it carries, 0 to 1.
    flesh: f64 = 1,

    pub fn valid(c: Body) bool {
        return c.wound.valid() and c.lame >= 0 and c.lame <= 1 and c.flesh >= 0 and c.flesh <= 1;
    }
};

/// A blow takes `share` of its full health. The caller sees to its death.
pub fn hurt(b: *Batch, i: usize, share: f64) void {
    const a = b.kernel.stockRow(i);
    const body = &b.stock.bodies[i];
    const lost = @min(share, @max(0, a.health));
    a.health -= share;
    wounds.cut(&body.wound, lost);
    if (a.health > 0) wounds.buckle(&body.lame, lost, wounds.leg_odds, a.number, 0x686f6f66);
}

pub fn sick(b: *const Batch, i: usize) bool {
    return b.stock.illness[i].left > 0;
}

/// One step of healing and of living off its fat, as the tick begins. The
/// kernel reads the rest of the tick what that leaves it.
pub fn step(b: *Batch, i: usize, dt: f64) void {
    const k = b.kernel;
    const a = k.stockRow(i);
    if (a.has(SF.SF_DEAD | SF.SF_GONE)) return;
    const body = &b.stock.bodies[i];
    const day = k.tune.Game_DAY_LENGTH;
    const ill = sick(b, i);
    body.wound.close(dt, day, .{
        .want = @max(a.hunger, a.thirst),
        .sick = ill,
        .down = an.Animals.stockLies(a),
    });
    a.health = @min(a.health, body.wound.limit());
    if (body.lame > 0) body.lame = @max(0, body.lame - dt * k.tune.Dinosaur_LAME_HEAL / day);
    condition.settle(&body.flesh, a.hunger, @import("../dinosaurs/dino_damage.zig").stockMass(b, a), dt / day);
    fit(b, i);
}

/// Whether a ranger's visit would help. Time does the rest once a wound is
/// dressed.
pub fn treatable(b: *const Batch, i: usize) bool {
    const body = &b.stock.bodies[i];
    return sick(b, i) or (body.wound.dressed == 0 and (body.wound.depth >= 0.03 or body.lame >= 0.1));
}

/// A ranger cures it and sees to its wounds, as for a dinosaur.
pub fn treat(b: *Batch, i: usize) void {
    const body = &b.stock.bodies[i];
    b.stock.illness[i] = .{};
    wounds.dress(&b.kernel.stockRow(i).health, &body.wound, &body.lame);
    fit(b, i);
}

/// What the kernel reads, from what is saved. A played animal's needs run
/// before the tick begins, so they ask for it themselves. Left over from
/// the last tick it would differ after a reload.
pub fn fit(b: *Batch, i: usize) void {
    const body = &b.stock.bodies[i];
    b.kernel.stock_fit.items[i] = .{ .lame = body.lame, .drain = condition.drain(body), .most = body.wound.limit(), .sick = sick(b, i) };
}

test {
    _ = @import("stock_body_test.zig");
}
