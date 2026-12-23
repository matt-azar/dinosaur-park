//! Room at the water's edge in a reserve (Matt, 2026-12-23: "Large
//! populations shouldn't be able to sustain themselves on tiny ponds"). Only
//! so many big bodies fit around a small pond. One that finds no room there
//! waits its turn in view of the water, or goes to a lake not much farther.
//! A much stronger animal sends a stranger from its place. One that would die
//! before its turn comes squeezes in anyway (`risk.care`).
const std = @import("std");
const park = @import("park");
const ai = @import("behavior.zig");
const damage = @import("dino_damage.zig");
const risk = @import("risk.zig");
const Batch = @import("dinos.zig").DinoBatch;
const an = park.animals;
const sp = park.spatial;

/// Between two flanks at the edge, in meters.
const gap = 0.5;
/// How much stronger one must be to take a stranger's place.
const stronger = 1.3;
/// It waits only this near the bank it would have, in meters. From farther
/// off it walks up first.
const near_m = 14.0;
/// Meters farther to another bank that a wait of up to 45 s is worth.
pub const wait_m = 60.0;
/// The widest two drinkers can stand apart and still be in each other's way.
const widest = 12.0;

/// Those that drink near a place and keep an animal from it.
pub const Drinkers = struct {
    buf: [32]an.Danger = undefined,
    n: usize = 0,

    pub fn slice(self: *const Drinkers) []const an.Danger {
        return self.buf[0..self.n];
    }
};

fn size(b: *const Batch, i: usize) f64 {
    return damage.bodyMass(b, i) * (0.5 + 0.5 * b.kernel.dinoRow(i).health);
}

fn flank(b: *const Batch, i: usize) f64 {
    return b.plans[i].growth.flank(b.kernel.dinoRow(i));
}

/// Whether drinker `j` gives its place up to `i`. Herds take turns, and one
/// in dire need holds on.
fn yields(b: *const Batch, j: usize, i: usize) bool {
    const mine = &b.plans[i].wild;
    const its = &b.plans[j].wild;
    if (mine.species == its.species and mine.band == its.band) return false;
    if (@as(u32, @intFromFloat(b.kernel.dinoRow(j).dflags)) & an.DF.DF_CONTROLLED != 0) return false;
    return risk.care(b, j) > 0 and size(b, i) > stronger * size(b, j);
}

fn drinks(b: *const Batch, e: *const sp.Entry, i: usize) bool {
    return e.kind() == sp.DINO and e.row() != i and e.flags & (sp.DEAD | sp.CARRIED | sp.GONE) == 0 and
        ai.state(b.kernel.dinoRow(e.row())) == .drink;
}

/// The places near `i` it can't have now.
pub fn held(b: *const Batch, i: usize) Drinkers {
    var all: Drinkers = .{};
    if (!b.kernel.env.reserve or risk.care(b, i) == 0) return all;
    const d = b.kernel.dinoRow(i);
    const room = flank(b, i) + gap;
    var near = b.kernel.index.near(d.x, d.z, 30);
    while (near.next()) |e| {
        if (!drinks(b, &e, i) or yields(b, e.row(), i)) continue;
        const f = b.kernel.dinoRow(e.row());
        all.buf[all.n] = .{ .x = f.x, .z = f.z, .reach = room + flank(b, e.row()), .cost = 0 };
        all.n += 1;
        if (all.n == all.buf.len) break;
    }
    return all;
}

/// Between a free bank `open` and the bank `best` it would have with nobody
/// there: whether it makes for `best` and its turn. Either is -1 for none.
pub fn prefers(r: *ai.Routine, open: i64, best: i64) bool {
    if (best < 0 or open == best) return false;
    switch (ai.state(r.d)) {
        .idle, .wander, .patrol, .watch, .investigate, .follow, .to_water => {},
        else => return false,
    }
    return open < 0 or far(r, open) >= far(r, best) + wait_m;
}

/// Close to the bank it wants, it stands and waits.
pub fn waits(r: *ai.Routine, best: i64) bool {
    if (far(r, best) > near_m) return false;
    const at = r.center(@intCast(best));
    stand(r, at.x, at.z);
    return true;
}

fn far(r: *ai.Routine, bank: i64) f64 {
    const at = r.center(@intCast(bank));
    return an.hyp(at.x - r.d.x, at.z - r.d.z);
}

fn stand(r: *ai.Routine, x: f64, z: f64) void {
    @import("herd.zig").watchFor(r, x, z, r.rng.range(4, 8));
}

/// It has come to the edge to drink. Sends off whoever yields to it. False
/// if it has to wait for others first.
pub fn arrive(r: *ai.Routine) !bool {
    const b = r.turn.batch;
    if (!b.kernel.env.reserve) return true;
    const d = r.d;
    const room = flank(b, r.id) + gap;
    const desperate = risk.care(b, r.id) == 0;
    var weaker: [8]usize = undefined;
    var n: usize = 0;
    var near = b.kernel.index.near(d.x, d.z, widest);
    while (near.next()) |e| {
        if (!drinks(b, &e, r.id)) continue;
        const f = b.kernel.dinoRow(e.row());
        if (an.hyp(f.x - d.x, f.z - d.z) >= room + flank(b, e.row())) continue;
        if (yields(b, e.row(), r.id)) {
            if (n == weaker.len) continue;
            weaker[n] = e.row();
            n += 1;
        } else if (!desperate) {
            stand(r, f.x, f.z);
            return false;
        }
    }
    for (weaker[0..n]) |j| {
        const f = b.kernel.dinoRow(j);
        ai.pause(&b.plans[j], f, .watch, 5);
        var other = ai.Routine.init(r.turn, j, b.kernel.dino_region.items[j], park.world.get().tick);
        try @import("rivalry.zig").withdraw(&other, d.x, d.z);
    }
    return true;
}
