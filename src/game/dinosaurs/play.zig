//! Young animals take turns chasing, or practice on livestock. A game
//! uses the ordinary route and avoidance logic, never the attack path.
const std = @import("std");
const park = @import("park");
const tm = park.timers;
const ai = @import("behavior.zig");
const an = park.animals;
const sp = park.spatial;
const Routine = ai.Routine;
const hz = @import("../../integration/clock.zig").HZ;
const hunting = @import("hunting.zig");

fn begin(r: *Routine, seconds: f64, lead: bool) void {
    ai.pause(r.plan, r.d, .play, seconds);
    r.plan.routine.lead = lead;
    r.plan.routine.available = park.world.get().tick + @as(u64, @intFromFloat(r.rng.range(35, 60) * hz));
    r.plan.think = 0;
}

pub fn start(r: *Routine) bool {
    const b = r.turn.batch;
    const d = r.d;
    const now = park.world.get().tick;
    if (d.growth <= 0.25 or d.growth >= 0.6 or b.ecology.storm or @max(d.hunger, d.thirst) >= 0.6 or
        r.plan.routine.available > now or r.rng.float() >= 0.3) return false;
    var near = b.kernel.index.near(d.x, d.z, 25);
    var prey: ?usize = null;
    var mate: ?usize = null;
    var prey_dist: f64 = 25;
    var mate_dist: f64 = 25;
    while (near.next()) |entry| {
        if (entry.flags & (sp.DEAD | sp.CARRIED | sp.GONE) != 0) continue;
        const i = entry.row();
        if (entry.kind() != sp.DINO) {
            if (!d.has(sp.CARNIVORE)) continue;
            const target = hunting.lookup(b, i, true, r.region) orelse continue;
            if (target.kind != .alive or target.distance(d) >= prey_dist) continue;
            prey = i;
            prey_dist = target.distance(d);
            continue;
        }
        if (i == r.id or b.plans[i].wild.species != r.plan.wild.species or b.plans[i].wild.airborne or
            b.plans[i].routine.available > now or b.plans[i].ranger_tick == now) continue;
        const f = b.kernel.dinoRow(i);
        if (f.growth >= 0.6 or @max(f.hunger, f.thirst) > 0.6 or
            @as(u32, @intFromFloat(f.dflags)) & an.DF.DF_CONTROLLED != 0) continue;
        switch (ai.state(f)) {
            .idle, .wander, .patrol, .watch, .investigate => {},
            else => continue,
        }
        const dist = an.hyp(d.x - f.x, d.z - f.z);
        if (dist >= mate_dist or r.g.regionOf(f.x, f.z) != r.region) continue;
        mate = i;
        mate_dist = dist;
    }
    if (prey) |id| {
        begin(r, r.rng.range(8, 12), false);
        d.target = @floatFromInt(id);
    } else {
        const seconds = r.rng.range(10, 16);
        begin(r, seconds, true);
        if (mate) |id| {
            var partner = Routine.init(r.turn, id, r.region, now);
            begin(&partner, seconds, false);
            d.skip = @floatFromInt(id);
            partner.d.skip = @floatFromInt(r.id);
        }
    }
    return true;
}

fn finish(r: *Routine) void {
    r.plan.wild.ease = @min(1, r.plan.wild.ease + 0.5);
    ai.pause(r.plan, r.d, .idle, 0);
}

fn route(r: *Routine, goal: i32) !bool {
    const d = r.d;
    const target = d.target;
    const partner = d.skip;
    const remaining = r.plan.timer;
    if (!try r.routeTo(goal, .play)) return false;
    r.plan.timer = remaining;
    d.target = target;
    d.skip = partner;
    return true;
}

fn dash(r: *Routine) !void {
    const m = r.g.m;
    const here = m.cellOf(r.d.x, r.d.z);
    for (0..8) |_| {
        const dx = @as(i32, @intCast(r.rng.below(15))) - 7;
        const dz = @as(i32, @intCast(r.rng.below(15))) - 7;
        if (dx * dx + dz * dz < 9) continue;
        const x = here.x + dx;
        const z = here.z + dz;
        if (m.regionOf(x, z) != r.region) continue;
        const goal: i32 = @intCast(m.index(x, z));
        if (r.stance(goal) != .none and try route(r, goal)) return;
    }
    finish(r);
}

pub fn step(r: *Routine, dt: f64, thinking: bool) !void {
    const b = r.turn.batch;
    const d = r.d;
    const p = r.plan;
    p.timer = tm.sub(p.timer, dt);
    if (p.timer <= 0 or @max(d.hunger, d.thirst) > 0.7 or b.ecology.storm) return finish(r);
    if (d.target >= 0) {
        if (!thinking) return;
        p.think = 0.6;
        const prey = hunting.current(b, d, r.region) orelse return finish(r);
        if (prey.kind != .alive) return finish(r);
        if (prey.distance(d) < 2.5 + d.girth and r.g.clear(d.x, d.z, prey.x, prey.z)) {
            const a = b.kernel.stockRow(prey.row);
            b.kernel.scareNear(a.x, a.y, a.z, 12, 6);
            return finish(r);
        }
        if (r.turn.searches != 0 and !try route(r, prey.cell)) finish(r);
        return;
    }
    const mate = if (d.skip >= 0) b.kernel.dinoAt(@intFromFloat(d.skip)) else null;
    if (mate == null or ai.state(mate.?) != .play or mate.?.skip != @as(f64, @floatFromInt(r.id)) or
        r.g.regionOf(mate.?.x, mate.?.z) != r.region)
    {
        d.skip = -1;
        p.routine.lead = true;
    }
    if (p.routine.lead) {
        if (p.route.empty() and r.turn.searches != 0) try dash(r);
        return;
    }
    if (!thinking) return;
    p.think = 0.6;
    const f = mate.?;
    const other = &b.plans[@intFromFloat(d.skip)];
    if (an.hyp(f.x - d.x, f.z - d.z) < 2 + d.girth + f.girth and r.g.clear(d.x, d.z, f.x, f.z)) {
        // The old runner may already have handed its route to the kernel.
        // Cancel the lease before clearing and give the new runner a start.
        f.lease = 0;
        other.route.clear();
        other.routine.lead = false;
        other.think = 0.9;
        p.route.clear();
        p.routine.lead = true;
        if (r.turn.searches != 0) try dash(r);
    } else if (r.turn.searches != 0) {
        const c = r.g.m.cellOf(f.x, f.z);
        if (!try route(r, @intCast(r.g.m.index(c.x, c.z)))) d.skip = -1;
    }
}
