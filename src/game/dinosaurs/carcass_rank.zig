//! Dinosaur._boss_at. Only hunters actually competing for this carcass
//! count. Four small packmates can outweigh a solitary larger rival.
const std = @import("std");
const park = @import("park");
const tm = park.timers;
const ai = @import("behavior.zig");
const an = park.animals;
const sp = park.spatial;
const hunting = @import("hunting.zig");
const Batch = @import("dinos.zig").DinoBatch;
const Plan = @import("dinos.zig").Plan;
const Target = hunting.Target;
const reach = 14;

fn number(b: *const Batch, t: Target) u64 {
    return @intFromFloat(if (t.kind == .dinosaur) b.kernel.dinoRow(t.row).number else b.kernel.stockRow(t.row).number);
}

pub fn shuns(b: *const Batch, d: *const an.Dino, p: *const Plan, t: Target) bool {
    return d.hunger <= 0.92 and d.shun_t > 0 and p.routine.shunned_stock == (t.kind == .livestock) and
        p.routine.shunned == number(b, t);
}

pub fn strength(d: *const an.Dino, p: *const Plan) f64 {
    return p.attack * (0.4 + 0.6 * d.growth) * d.health;
}

fn boss(r: *ai.Routine, t: Target) ?*const an.Dino {
    const b = r.turn.batch;
    const own = r.plan.wild.species;
    var totals: [256]f64 = @splat(0);
    var leader: [256]usize = undefined;
    totals[own] = strength(r.d, r.plan);
    const target: f64 = @floatFromInt(t.row);
    var near = b.kernel.index.near(t.x, t.z, reach);
    var top: ?u8 = null;
    while (near.next()) |e| {
        if (e.kind() != sp.DINO or e.row() == r.id or e.flags & (sp.CARNIVORE | sp.DEAD | sp.CARRIED) != sp.CARNIVORE) continue;
        const d = b.kernel.dinoRow(e.row());
        if (d.has(sp.DEAD | sp.CARRIED) or (ai.state(d) != .eat and ai.state(d) != .to_food)) continue;
        if ((if (t.kind == .dinosaur) d.skip else d.target) != target or t.distance(d) > reach) continue;
        const p = &b.plans[e.row()];
        if (p.wild.airborne) continue;
        const species = p.wild.species;
        if (totals[species] == 0 or ai.state(d) == .eat) leader[species] = e.row();
        totals[species] += strength(d, p);
        if (species != own and (top == null or totals[species] > totals[top.?])) top = species;
    }
    const species = top orelse return null;
    if (totals[species] <= totals[own] * 1.2) return null;
    return b.kernel.dinoRow(leader[species]);
}

fn backOff(r: *ai.Routine, t: Target, rival: *const an.Dino) !void {
    const d = r.d;
    const p = r.plan;
    var dx = d.x - rival.x;
    var dz = d.z - rival.z;
    if (an.hyp(dx, dz) < 0.5) {
        dx = d.x - t.x;
        dz = d.z - t.z;
    }
    const heading = if (an.hyp(dx, dz) < 0.5) d.heading else std.math.atan2(dx, dz);
    ai.pause(p, d, .yield, 24);
    for ([_]f64{ 0, 0.7, -0.7, 1.5, -1.5 }) |turn| {
        const x = r.g.cellOf(t.x + @sin(heading + turn) * 11);
        const z = r.g.cellOf(t.z + @cos(heading + turn) * 11);
        if (r.g.regionAt(x, z) != r.region) continue;
        const goal: i32 = @intCast(r.g.m.index(x, z));
        if (r.stance(goal) != .none and try r.routeTo(goal, .yield)) break;
    }
    t.choose(d, p);
    p.timer = 24;
    p.think = 2;
    d.shun_t = 30;
    p.routine.shunned_stock = t.kind == .livestock;
    p.routine.shunned = number(r.turn.batch, t);
}

/// A rival's roar over the kill (`calls.zig`). It backs off like an animal
/// outranked, and gives the rival ten seconds to start eating before it
/// looks again. A starving hunter never yields.
pub fn yieldTo(r: *ai.Routine, rival: *const an.Dino) !bool {
    const d = r.d;
    if (d.hunger > 0.92 or (ai.state(d) != .to_food and ai.state(d) != .eat)) return false;
    const t = hunting.current(r.turn.batch, d, r.region) orelse return false;
    if (t.living()) return false;
    try backOff(r, t, rival);
    r.plan.think = 10;
    return true;
}

pub fn live(r: *ai.Routine, dt: f64, thinking: bool) !bool {
    const d = r.d;
    const p = r.plan;
    const waiting = ai.state(d) == .yield;
    if (!waiting and (!thinking or d.hunger > 0.92 or !d.has(sp.CARNIVORE) or
        (ai.state(d) != .to_food and ai.state(d) != .eat))) return false;

    const t = hunting.current(r.turn.batch, d, r.region);
    if (waiting) {
        p.timer = tm.sub(p.timer, dt);
        if (p.timer <= 0 or t == null or t.?.living() or d.thirst > 0.85) {
            ai.pause(p, d, .idle, 0);
        } else if (d.hunger > 0.92 or (thinking and boss(r, t.?) == null)) {
            d.shun_t = 0;
            ai.pause(p, d, .idle, 0);
            p.think = 0;
        } else {
            if (p.route.empty()) r.facePoint(t.?.x, t.?.z);
            if (thinking) p.think = 2;
        }
        return true;
    }
    const meal = t orelse return false;
    if (meal.living() or meal.distance(d) > reach) return false;
    const rival = boss(r, meal) orelse return false;
    try backOff(r, meal, rival);
    return true;
}
