//! Guest exposure at a breach. Visitors own the alarm and the escape
//! route. Medical staff own the case, witnesses, recovery and expenses.
const park = @import("park");
const g = park.guests;
const ops = @import("../staff/operations.zig");
const an = park.animals;
const Sim = @import("../simulation/simulation.zig").Simulation;
const Handle = @import("../simulation/entities.zig").Handle;
const Hz = @import("../../integration/clock.zig").HZ;

// Seed the roll and its delay at the original sighting. The memory of
// that event already survives a checkpoint, so no running timer is needed.
pub fn frightDelay(seed: u64, index: usize, tick: u64) ?u64 {
    var rng = park.rng.at(seed, index, tick, 0x667269676874);
    if (rng.float() >= 0.05) return null;
    return 3 * Hz + rng.below(7 * Hz + 1);
}

pub fn alarm(s: *Sim) !void {
    if (s.isReserve()) return;
    for (s.visits.parties.items) |*p| {
        if (p.phase == .serving or p.phase == .riding or p.phase == .assisted) continue;
        for (p.people()) |person| {
            const memory = s.visits.feedback.note(person.handle.index);
            const seen = memory.alarm orelse continue;
            if (seen.hops != 0 or !memory.saw(.fright_eligible)) continue;
            const elapsed = s.time.tick - seen.tick;
            if (elapsed < 3 * Hz or elapsed > 10 * Hz) continue;
            const delay = frightDelay(park.world.get().seed, person.handle.index, seen.tick) orelse continue;
            if (elapsed != delay) continue;
            var rng = park.world.get().random(person.handle.index, 0x66616c6c);
            const row = person.row(&s.visitors);
            const fall = row[g.STATE] == g.S_FLEE and rng.float() < 0.5;
            if (try ops.emergency(s, person.handle, if (fall) .fright_fall else .panic)) break;
        }
    }
}

pub fn loose(s: *Sim, i: usize) !void {
    const b = &s.population.?.herd;
    const d = b.kernel.dinoRow(i);
    const p = &b.plans[i];
    const w = &p.wild;
    if (!w.loose or !d.has(park.spatial.CARNIVORE) or d.growth < 0.3 or d.hunger <= 0.3 or
        d.hunt_rest > 0 or d.state == an.DS.DS_SLEEP or d.has(park.spatial.CARRIED) or w.airborne)
    {
        w.pursuit = -1;
        return;
    }
    const m = &park.world.get().map;
    const ground = an.Ground.now();
    const region = ground.regionOf(d.x, d.z);
    if (region < 0) {
        w.pursuit = -1;
        return;
    }
    var nearest: f64 = 40;
    var target: ?Handle = null;
    var cell: i32 = -1;
    var clear = false;
    for (s.visits.parties.items) |*party| {
        if (party.phase == .serving or party.phase == .riding or party.phase == .assisted) continue;
        for (party.people()) |person| {
            const row = person.row(&s.visitors);
            if (g.int(row[g.FLAGS]) & g.HIDDEN != 0) continue;
            const x = row[g.SX];
            const z = row[g.SZ];
            const gap = an.hyp(x - d.x, z - d.z);
            if (gap >= nearest or ground.regionOf(x, z) != region) continue;
            if (ops.guardNear(s, x, z, 18)) continue;
            nearest = gap;
            target = person.handle;
            clear = ground.clear(x, z, d.x, d.z);
            cell = @intCast(m.index(ground.cellOf(x), ground.cellOf(z)));
        }
    }
    w.pursuit = cell;
    if (target == null or !clear or nearest > 1.1 + 3.4 * p.growth.scale * p.growth.build * (0.4 + 0.6 * d.growth)) return;
    var rng = park.world.get().random(@intFromFloat(d.number), 0x6d61756c);
    const registered = if (rng.float() < 0.7) try ops.emergency(s, target.?, .mauled) else try ops.fatality(s, target.?);
    if (registered) {
        w.pursuit = -1;
        d.hunger = @max(0, d.hunger - 0.25);
        d.hunt_rest = 5;
    }
}
