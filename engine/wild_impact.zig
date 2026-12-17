//! Dinosaur.shot and Dinosaur.dart. The caller owns the game's damage
//! values, dose and timing. Reactions use ordinary herd routes and senses.
const std = @import("std");
const park = @import("park");
const ai = @import("behavior.zig");
const an = park.animals;
const sp = park.spatial;
const Sim = @import("simulation.zig").Simulation;
const Handle = @import("entities.zig").Handle;
const Point = [3]f64;

pub fn hit(s: *Sim, i: usize, share: f64, from: Point, limb: bool) void {
    react(s, i, share, from, limb, true);
}

pub fn mounted(s: *Sim, i: usize, share: f64, from: Point) void {
    react(s, i, share, from, false, false);
}

fn react(s: *Sim, i: usize, share: f64, from: Point, limb: bool, on_foot: bool) void {
    const b = &s.population.?.herd;
    const d = b.kernel.dinoRow(i);
    if (d.has(sp.DEAD | sp.GONE)) return;
    if (limb) d.lame = @min(0.9, d.lame + 0.5);
    if (d.has(sp.CARRIED) or ai.state(d) == .sleep) return;
    const strength = std.math.clamp(0.35 + 3 * share, 0.35, 1);
    d.stagger = @max(d.stagger, 0.5 + 0.7 * ((strength - 0.35) / 0.65));
    b.plans[i].wild.called = s.time.tick;
    if (on_foot and charge(s, i, from)) return;
    scatter(s, i, from, 28);
}

/// A dart in a sleeping animal tops up its sleep without a fresh onset.
pub fn dart(s: *Sim, h: Handle, from: Point, sleep: f64) bool {
    if (h.kind != .dinosaur or s.population == null or !s.population.?.registry.contains(h)) return false;
    const b = &s.population.?.herd;
    const d = b.kernel.dinoRow(h.index);
    if (d.has(sp.DEAD | sp.GONE | sp.CARRIED)) return false;
    if (ai.state(d) == .sleep) {
        b.plans[h.index].timer = @max(b.plans[h.index].timer, sleep);
        return true;
    }
    scatter(s, h.index, from, 12);
    return false;
}

fn charge(s: *Sim, i: usize, from: Point) bool {
    const b = &s.population.?.herd;
    const d = b.kernel.dinoRow(i);
    const p = &s.owner;
    if (d.growth < 0.4 or !d.has(sp.CARNIVORE) or ai.state(d) == .fight or
        an.hyp(d.x - from[0], d.z - from[2]) >= 100 or !p.exposed() or p.spared_until > s.time.tick) return false;
    if (!s.isReserve() and @import("operations.zig").guardNear(s, p.x, p.z, 12)) return false;
    const g = an.Ground.now();
    const r = g.regionOf(d.x, d.z);
    if (r < 0 or g.regionOf(p.x, p.z) != r) return false;
    const cell = g.m.cellOf(p.x, p.z);
    const goal: i32 = @intCast(g.m.index(cell.x, cell.z));
    var turn = ai.Turn{ .batch = b };
    var routine = ai.Routine.init(&turn, i, r, s.time.tick);
    if (!(routine.routeTo(goal, .hunt) catch false)) return false;
    @import("hunting.zig").forget(d);
    d.lease = 0;
    routine.plan.wild.pursuit = goal;
    routine.plan.think = 0.4;
    return true;
}

fn canFlee(d: *const an.Dino) bool {
    if (d.has(sp.DEAD | sp.CARRIED | sp.GONE) or @as(u32, @intFromFloat(d.dflags)) & an.DF.DF_CONTROLLED != 0) return false;
    return switch (ai.state(d)) {
        .sleep, .rampage, .fight, .hunt, .defend, .ambush, .to_swim, .swim, .fish, .return_bank, .wade, .flee => false,
        else => true,
    };
}

fn bolt(turn: *ai.Turn, i: usize, region: i32, tick: u64, from: Point) bool {
    var routine = ai.Routine.init(turn, i, region, tick);
    if (!(@import("herd.zig").fleeFrom(&routine, from[0], from[2]) catch false)) return false;
    @import("hunting.zig").forget(routine.d);
    routine.d.lease = 0;
    return true;
}

fn scatter(s: *Sim, i: usize, from: Point, reach: f64) void {
    const b = &s.population.?.herd;
    const k = b.kernel;
    const d = k.dinoRow(i);
    if (!canFlee(d)) return;
    const g = an.Ground.now();
    const r = g.regionOf(d.x, d.z);
    var turn = ai.Turn{ .batch = b };
    if (r < 0 or !bolt(&turn, i, r, s.time.tick, from)) return;
    for (k.d_live, 0..) |live, j| {
        if (turn.searches == 0) break;
        if (live == 0 or i == j or b.plans[i].wild.species != b.plans[j].wild.species) continue;
        const peer = k.dinoRow(j);
        if (!canFlee(peer) or b.plans[j].wild.airborne or g.regionOf(peer.x, peer.z) != r or
            an.hyp(d.x - peer.x, d.z - peer.z) >= reach) continue;
        _ = bolt(&turn, j, r, s.time.tick, from);
    }
}
