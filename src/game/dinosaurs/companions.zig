//! Keep a little distance when going to a friend. A grazer walking
//! behind its mother can follow her without interrupting her meal.
const std = @import("std");
const park = @import("park");
const tm = park.timers;
const ai = @import("behavior.zig");
const Routine = ai.Routine;
const Plan = @import("dinos.zig").Plan;
const an = park.animals;
const sp = park.spatial;
const rivalry = @import("rivalry.zig");
const hz = @import("../../integration/clock.zig").HZ;

fn available(p: *const Plan, d: *const an.Dino) bool {
    if (p.wild.airborne or p.routine.errand == .ranger or p.ranger_tick == park.world.get().tick or
        d.has(sp.DEAD | sp.CARRIED | sp.GONE) or @as(u32, @intFromFloat(d.dflags)) & (an.DF.DF_CONTROLLED | an.DF.DF_WINDED) != 0) return false;
    return switch (ai.state(d)) {
        .idle, .wander, .patrol, .watch, .investigate, .to_food, .eat, .to_water, .drink, .to_rest, .doze => true,
        else => false,
    };
}

fn ready(p: *const Plan, d: *const an.Dino) bool {
    return p.reply_at == 0 and p.routine.available <= park.world.get().tick and d.hunger <= 0.5 and d.thirst <= 0.5;
}

fn near(r: *Routine, f: *const an.Dino) bool {
    const d = r.d;
    const gap = an.hyp(d.x - f.x, d.z - f.z);
    const space = rivalry.space(d, f);
    return gap >= @max(space * 0.8, d.trunk_front + f.trunk_front - 0.5) and gap <= space + 3 and r.g.clear(d.x, d.z, f.x, f.z);
}

fn meet(r: *Routine, i: usize, spar: bool) bool {
    const b = r.turn.batch;
    const d = r.d;
    const other = b.kernel.dinoRow(i);
    switch (ai.state(other)) {
        .idle, .wander, .patrol, .watch, .investigate => {},
        else => return false,
    }
    if (!ready(r.plan, d) or !ready(&b.plans[i], other)) return false;
    if (spar and rivalry.spar(r, i)) return true;
    const now = park.world.get().tick;
    var reply = Routine.init(r.turn, i, r.region, now);
    for ([_]*Routine{ r, &reply }, [_]*const an.Dino{ other, d }) |actor, partner| {
        const p = actor.plan;
        ai.pause(p, actor.d, .greet, 4);
        actor.d.skip = @floatFromInt(if (actor == r) i else r.id);
        p.familiar = @intFromFloat(partner.number);
        p.wild.ease = @min(1, p.wild.ease + 0.15);
        const delay = if (p.wild.temperament(actor.d.number) == .sociable) 18 + actor.rng.below(13) else 30 + actor.rng.below(19);
        p.routine.available = now + delay * hz;
    }
    r.plan.wild.called = now;
    reply.plan.reply_at = now + 26; // 1.7 s at 15 Hz
    return true;
}

fn follow(r: *Routine, i: usize, seconds: f64) !bool {
    const d = r.d;
    const other = r.turn.batch.kernel.dinoRow(i);
    const g = r.g;
    const angle = if (d.x == other.x and d.z == other.z) d.number * 2.4 else std.math.atan2(d.x - other.x, d.z - other.z);
    const space = rivalry.space(d, other);
    const at = g.m.cellOf(other.x, other.z);
    // On a side of its friend that nobody else has, if there is one.
    const sides = [_]f64{ 0, 1, -1, 2, -2, 3 };
    for (0..2 * sides.len) |k| {
        const turn = sides[k % sides.len] * std.math.pi / 3.0;
        const x = g.cellOf(other.x + @sin(angle + turn) * space);
        const z = g.cellOf(other.z + @cos(angle + turn) * space);
        if (g.regionAt(x, z) != r.region or (x == at.x and z == at.z)) continue;
        if (k < sides.len and @import("elbow_room.zig").taken(r, g.center(x), g.center(z), i)) continue;
        if (!try r.routeTo(@intCast(g.m.index(x, z)), .follow)) continue;
        r.plan.timer = seconds;
        r.plan.routine.focus = @intCast(g.m.index(at.x, at.z));
        d.skip = @floatFromInt(i);
        return true;
    }
    return false;
}

pub fn choose(r: *Routine) !bool {
    const b = r.turn.batch;
    const d = r.d;
    const w = &r.plan.wild;
    if (!ready(r.plan, d) or d.number <= 0 or d.number > std.math.maxInt(u32)) return false;
    var neighbors = b.kernel.index.near(d.x, d.z, 40);
    var best: ?usize = null;
    var closest = std.math.inf(f64);
    while (neighbors.next()) |entry| {
        if (entry.kind() != sp.DINO or entry.flags & (sp.DEAD | sp.CARRIED | sp.GONE) != 0) continue;
        const i = entry.row();
        if (i == r.id or b.plans[i].wild.species != w.species) continue;
        if (b.kernel.env.reserve and w.band != b.plans[i].wild.band) continue;
        const other = b.kernel.dinoRow(i);
        if (other.number <= 0 or other.number > std.math.maxInt(u32) or !available(&b.plans[i], other)) continue;
        var score = an.hyp(d.x - other.x, d.z - other.z);
        if (score > 40 or r.g.regionOf(other.x, other.z) != r.region) continue;
        if (d.growth < 0.6 and other.growth >= 0.8) score -= 30;
        const number: u32 = @intFromFloat(other.number);
        if (number == r.plan.familiar) score -= 6;
        if (number == w.mother) score -= 40;
        if (best == null or score < closest or (score == closest and i < best.?)) {
            best = i;
            closest = score;
        }
    }
    const slot = best orelse return false;
    const other = b.kernel.dinoRow(slot);
    if ((ai.state(other) == .to_water or ai.state(other) == .drink) and d.thirst > 0.26 and
        b.plans[slot].goal >= 0 and try r.goDrink(b.plans[slot].goal, @import("std").math.inf(f64))) return true;
    if (!near(r, other)) return follow(r, slot, 20);
    if (meet(r, slot, true)) return true;
    if (d.growth >= 0.6 or other.growth < 0.8) return false;
    ai.pause(r.plan, d, .watch, r.rng.range(3, 7));
    r.facePoint(other.x, other.z);
    return true;
}

fn findPartner(r: *Routine) ?usize {
    const b = r.turn.batch;
    const d = r.d;
    if (d.skip < 0 and ai.state(d) == .greet and r.plan.familiar != 0) {
        // ECO3 and ECO4 saved the friend's permanent number only.
        var mates = b.kernel.index.near(d.x, d.z, 30);
        while (mates.next()) |entry| {
            if (entry.kind() != sp.DINO or entry.row() == r.id) continue;
            const i = entry.row();
            const other = b.kernel.dinoRow(i);
            if (other.number != @as(f64, @floatFromInt(r.plan.familiar)) or ai.state(other) != .greet or
                @as(f64, @floatFromInt(b.plans[i].familiar)) != d.number or other.skip >= 0) continue;
            d.skip = @floatFromInt(i);
            other.skip = @floatFromInt(r.id);
            break;
        }
    }
    if (d.skip < 0) return null;
    const i: usize = @intFromFloat(d.skip);
    const f = b.kernel.dinoAt(@intCast(i)) orelse return null;
    if (f.has(sp.DEAD | sp.CARRIED | sp.GONE) or r.g.regionOf(f.x, f.z) != r.region) return null;
    return i;
}

pub fn step(r: *Routine, dt: f64) !void {
    const p = r.plan;
    const d = r.d;
    const now = park.world.get().tick;
    const greeting = ai.state(d) == .greet;
    const prior = p.timer;
    p.timer = tm.sub(p.timer, dt);
    if (p.timer <= 0 or d.hunger >= 0.75 or d.thirst >= 0.75) return ai.pause(p, d, .idle, 0);
    if (!greeting) {
        if (p.routine.focus < 0) { // Rejoining a dispersed band.
            if (p.route.empty()) ai.pause(p, d, .idle, 0);
            return;
        }
        if (!p.route.empty() and @floor((20 - prior) / 1.5) == @floor((20 - p.timer) / 1.5)) return;
    }
    const i = findPartner(r) orelse return ai.pause(p, d, .idle, 0);
    const b = r.turn.batch;
    const other = b.kernel.dinoRow(i);
    if (greeting) {
        if (ai.state(other) != .greet or other.skip != @as(f64, @floatFromInt(r.id)) or
            other.number != @as(f64, @floatFromInt(p.familiar)) or !near(r, other)) return ai.pause(p, d, .idle, 0);
        const turn = park.map.wrapPi(std.math.atan2(other.x - d.x, other.z - d.z) - d.heading);
        ai.orient(r.g, d, d.heading + std.math.clamp(turn, -1.6 * dt, 1.6 * dt));
        if (p.reply_at != 0 and now >= p.reply_at) {
            p.wild.called = now;
            p.reply_at = 0;
        }
        return;
    }
    if (available(&b.plans[i], other)) {
        if (near(r, other)) {
            if (meet(r, i, false)) return;
            ai.pause(p, d, .watch, 3);
            r.facePoint(other.x, other.z);
            p.routine.available = now + 5 * hz;
            return;
        }
        const at = r.g.m.cellOf(other.x, other.z);
        if (!p.route.empty() and p.routine.focus == r.g.m.index(at.x, at.z)) return;
        if (try follow(r, i, p.timer)) return;
    }
    ai.pause(p, d, .watch, 3);
    p.routine.available = now + (4 + r.rng.below(6)) * hz;
}
