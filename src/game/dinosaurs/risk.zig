//! Need weighed against danger, for every animal (Matt, 2026-12-23:
//! "animals should rarely die of thirst if they know of a viable water
//! source because they should be willing to take any risk to satisfy their
//! needs in desperate situations, including leaving their herd").
//!
//! One figure, `care`, says how much danger still counts: 1 for an animal
//! that can afford to wait, falling to 0 as death comes near. Danger is
//! put in meters. A place where the herd was attacked, or with a carnivore
//! in sight, counts as that much farther away (`needs.zig` says how far an
//! animal goes for its need). So a slightly thirsty herd walks to a safer
//! lake or waits, and a desperate animal drinks beside the hunter. The same
//! figure shrinks how near a carnivore may come before the animal minds
//! (`herd.alert`, `wary.zig`).
const std = @import("std");
const park = @import("park");
const ai = @import("behavior.zig");
const memory = @import("memory.zig");
const wary = @import("wary.zig");
const herd = @import("herd.zig");
const Batch = @import("dinos.zig").DinoBatch;
const an = park.animals;
const sp = park.spatial;

/// How much farther a place counts where the herd has just lost a member.
const attack_m = 150.0;
/// And how far from the spot that still counts.
const attack_reach = 45.0;
/// The same for a carnivore it sees there now.
const seen_m = 120.0;
const seen_reach = 35.0;
/// Even an animal that takes any risk picks the bank away from the hunter if
/// it is hardly farther.
const beside_m = 15.0;
/// A bank where a big herbivore would charge it is no use however thirsty it
/// is, unless the next one is this much farther.
const charge_m = 40.0;
/// Water it does not know is safe counts as this much farther. It is only a
/// preference between banks: nobody passes up a drink for it.
const strange_m = 20.0;
pub const known_reach = 45.0;

/// It has so little time left that it sleeps and socializes no more.
pub const parched = 0.85;

/// How far the nearest water its band remembers is, in meters.
pub fn known(b: *const Batch, i: usize) ?f64 {
    const d = b.kernel.dinoRow(i);
    var best: ?f64 = null;
    for (memory.of(b, memory.dinosaur(b, i))) |p| {
        if (!p.wet()) continue;
        const gap = an.hyp(p.x - d.x, p.z - d.z);
        if (best == null or gap < best.?) best = gap;
    }
    return best;
}

/// Whether it has to set out for water now to arrive in good time. The way
/// round takes longer than the straight line.
pub fn late(b: *const Batch, i: usize) bool {
    const d = b.kernel.dinoRow(i);
    if (d.thirst < 0.3) return false;
    const gap = known(b, i) orelse return false;
    return d.thirst + 1.6 * gap / @max(0.1, d.walk) * d.thirst_rate > 0.8;
}

/// Whether its thirst comes before its hunger, however hungry it is. An
/// empty stomach takes days to kill, a dry one 90 s.
pub fn pressing(b: *const Batch, i: usize) bool {
    const d = b.kernel.dinoRow(i);
    if (d.thirst > 0.8 or late(b, i)) return true;
    // With no water known it needs the time to find some.
    return d.thirst > 0.45 and @import("explore.zig").lost(b, an.Ground.now(), memory.dinosaur(b, i), b.kernel.dino_region.items[i]);
}

/// How much danger counts for this animal now, 1 to 0. Hunger makes it bold
/// only while it eats or is on its way to food. Otherwise nothing is gained.
pub fn care(b: *const Batch, i: usize) f64 {
    const d = b.kernel.dinoRow(i);
    const feeding = switch (ai.state(d)) {
        .to_food, .eat, .fish => true,
        else => false,
    };
    const hungry = an.care(0, d.hunger);
    return @min(an.care(d.thirst, 0), if (feeding) hungry else @max(hungry, 0.4));
}

/// The dangers an animal knows of, for the choice of a place.
pub const Dangers = struct {
    buf: [40]an.Danger = undefined,
    n: usize = 0,

    pub fn slice(self: *const Dangers) []const an.Danger {
        return self.buf[0..self.n];
    }

    fn add(self: *Dangers, d: an.Danger) void {
        if (self.n == self.buf.len or d.cost <= 0) return;
        self.buf[self.n] = d;
        self.n += 1;
    }

    /// The places its band was attacked at, at `mind` of their weight.
    pub fn recall(self: *Dangers, b: *const Batch, who: ?memory.Who, mind: f64) void {
        if (mind <= 0) return;
        const tick = park.world.get().tick;
        for (memory.of(b, who)) |*p| {
            if (p.kind != .attack) continue;
            self.add(.{ .x = p.x, .z = p.z, .reach = attack_reach, .cost = attack_m * mind * p.now(tick) });
        }
    }

    /// The carnivores it notices round it now. A small carnivore also keeps
    /// off a bank with a big herbivore, which would charge it there.
    fn look(self: *Dangers, r: *ai.Routine, mind: f64) void {
        const b = r.turn.batch;
        const d = r.d;
        const k = b.kernel;
        const sight = r.plan.wild.kind.profile().keen.sight * 36 * @as(f64, if (k.env.reserve and k.env.dark) k.tune.Dinosaur_NIGHT_SIGHT else 1);
        var near = k.index.near(d.x, d.z, 60);
        while (near.next()) |e| {
            if (e.kind() != sp.DINO or e.row() == r.id or e.flags & (sp.DEAD | sp.CARRIED) != 0) continue;
            const f = k.dinoRow(e.row());
            if (!f.has(sp.CARNIVORE)) {
                if (d.has(sp.CARNIVORE) and self.n < 24 and herd.undersized(b, e.row(), r.id))
                    self.add(.{ .x = f.x, .z = f.z, .reach = herd.confrontRange(b, e.row(), r.id) + 4, .cost = charge_m });
                continue;
            }
            const shown = wary.shows(b, e.row());
            if (shown == 0 or wary.harmless(b, r.id, e.row())) continue;
            if (herd.notice(r, e.row(), if (f.has(sp.STALKING)) null else shown, null, sight, 36) < 1) continue;
            self.add(.{ .x = f.x, .z = f.z, .reach = seen_reach, .cost = beside_m + seen_m * mind });
        }
    }

    /// All a dinosaur weighs before it chooses where to go.
    pub fn around(r: *ai.Routine) Dangers {
        const b = r.turn.batch;
        var all: Dangers = .{};
        if (b.ecology.species.len == 0) return all;
        const mind = care(b, r.id);
        all.look(r, mind);
        all.recall(b, memory.dinosaur(b, r.id), mind);
        return all;
    }
};

/// How far a goat or pig goes for water: to the farthest its herd remembers,
/// or `usual` meters if it knows none so far off.
pub fn range(b: *const Batch, who: ?memory.Who, a: *const an.Stock, usual: f64) f64 {
    var far = usual;
    for (memory.of(b, who)) |p| {
        if (p.wet()) far = @max(far, an.hyp(p.x - a.x, p.z - a.z) + known_reach);
    }
    return far;
}

/// Good water a band remembers, as centers of the banks it prefers.
pub const Known = struct {
    buf: [4]an.Danger = undefined,
    n: usize = 0,

    pub fn of(b: *const Batch, who: ?memory.Who) Known {
        var all: Known = .{};
        for (memory.of(b, who)) |p| {
            if (p.kind != .water) continue;
            all.buf[all.n] = .{ .x = p.x, .z = p.z, .reach = known_reach, .cost = strange_m };
            all.n += 1;
        }
        return all;
    }

    pub fn slice(self: *const Known) []const an.Danger {
        return self.buf[0..self.n];
    }
};

/// The memory of attacks at (x, z), 0 to 1, for a choice between places that
/// are not a matter of need. An animal in need cares less.
pub fn dread(b: *const Batch, who: ?memory.Who, x: f64, z: f64) f64 {
    const tick = park.world.get().tick;
    var worst: f64 = 0;
    for (memory.of(b, who)) |*p| {
        if (p.kind != .attack) continue;
        const gap = an.hyp(p.x - x, p.z - z);
        if (gap < attack_reach) worst = @max(worst, p.now(tick) * (1 - gap / attack_reach));
    }
    return worst;
}

test {
    _ = @import("risk_test.zig");
}
