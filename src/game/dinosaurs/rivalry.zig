//! Social bouts cost no health. Territorial fights are separate, for
//! mature male hunters in a reserve. Resolve both sides together. Any grown
//! hunter drives other rivals off its band's ground without a fight.
const std = @import("std");
const memory = @import("memory.zig");
const park = @import("park");
const ai = @import("behavior.zig");
const Batch = @import("dinos.zig").DinoBatch;
const an = park.animals;
const sp = park.spatial;
const hz = @import("../../integration/clock.zig").HZ;

fn pair(b: *Batch, i: usize, j: usize, action: ai.State, duration: f64) void {
    const now = park.world.get().tick;
    for ([_]usize{ i, j }, [_]usize{ j, i }) |id, rival| {
        const p = &b.plans[id];
        const d = b.kernel.dinoRow(id);
        ai.pause(p, d, action, duration);
        d.skip = @floatFromInt(rival);
        p.wild.challenged = now;
        if (action == .spar) {
            var rng = park.rng.at(park.world.get().seed, @intFromFloat(d.number), now, 0x73706172);
            p.routine.available = now + @as(u64, @intFromFloat(rng.range(60, 100) * hz));
        }
    }
}

pub fn spar(r: *ai.Routine, i: usize) bool {
    const b = r.turn.batch;
    const d = r.d;
    const f = b.kernel.dinoRow(i);
    if (d.has(sp.CARNIVORE) or d.armed == 0 or @min(d.growth, f.growth) < 0.9 or
        @min(d.health, f.health) < 0.7 or @max(d.hunger, f.hunger) > 0.6) return false;
    if (b.kernel.env.reserve and (!d.has(sp.MALE) or !f.has(sp.MALE))) return false;
    switch (ai.state(f)) {
        .idle, .wander, .watch, .investigate => {},
        else => return false,
    }
    if (r.rng.float() >= 0.3) return false;
    pair(b, r.id, i, .spar, r.rng.range(11, 16));
    return true;
}

fn fit(b: *const Batch, i: usize) bool {
    const d = b.kernel.dinoRow(i);
    return d.has(sp.MALE) and able(b, i);
}

fn able(b: *const Batch, i: usize) bool {
    const d = b.kernel.dinoRow(i);
    const p = &b.plans[i];
    if (!d.has(sp.CARNIVORE) or d.has(sp.DEAD | sp.CARRIED | sp.GONE) or p.wild.airborne or
        d.growth < 1 or d.beaten > 0 or d.fight_cool > 0 or d.health <= 0.6 or d.hunger >= 0.8 or
        @as(u32, @intFromFloat(d.dflags)) & (an.DF.DF_CONTROLLED | an.DF.DF_WINDED) != 0) return false;
    return switch (ai.state(d)) {
        .idle, .wander, .patrol, .watch, .investigate, .follow, .greet, .to_rest, .doze => true,
        else => false,
    };
}

/// Called only after the two-second census has refreshed both bands.
/// Membership and their centers are derived from the same set of rows.
pub fn challenge(b: *Batch, i: usize) void {
    if (able(b, i) and !duel(b, i)) driveOff(b, i);
}

/// How far a hunter spots a rival on its ground.
const sight = 60;

/// A rival in a hunt, a fight, the water or its sleep is left to it.
pub fn givesWay(f: *const an.Dino) bool {
    return switch (ai.state(f)) {
        .sleep, .hunt, .flee, .fight, .defend, .swim, .wade, .return_bank, .fish, .ambush => false,
        else => true,
    };
}

/// A grown hunter goes for the nearest rival of its kind on its band's
/// ground. The rival runs before it is caught (`herd.yield`).
fn driveOff(b: *Batch, i: usize) void {
    const territory = @import("territory.zig");
    const d = b.kernel.dinoRow(i);
    const g = an.Ground.now();
    const region = g.regionOf(d.x, d.z);
    if (region < 0) return;
    var near = b.kernel.index.near(d.x, d.z, sight);
    var best: f64 = sight;
    var rival: ?usize = null;
    while (near.next()) |e| {
        if (e.kind() != sp.DINO or !territory.trespasses(b, i, e.row())) continue;
        const f = b.kernel.dinoRow(e.row());
        if (!givesWay(f)) continue;
        const gap = an.hyp(f.x - d.x, f.z - d.z);
        if (gap >= best or g.regionOf(f.x, f.z) != region) continue;
        best = gap;
        rival = e.row();
    }
    const j = rival orelse return;
    ai.pause(&b.plans[i], d, .defend, 14);
    d.skip = @floatFromInt(j);
    d.lease = 0;
}

fn duel(b: *Batch, i: usize) bool {
    if (!fit(b, i)) return false;
    const census = @import("breeding.zig");
    const band = census.bandFor(b, i) orelse return false;
    const d = b.kernel.dinoRow(i);
    const w = &b.plans[i].wild;
    const g = an.Ground.now();
    const region = g.regionOf(d.x, d.z);
    if (region < 0) return false;
    var near = b.kernel.index.near(d.x, d.z, 45);
    while (near.next()) |entry| {
        const j = entry.row();
        if (entry.kind() != sp.DINO or j <= i or b.plans[j].wild.species != w.species or !fit(b, j)) continue;
        const f = b.kernel.dinoRow(j);
        if (an.hyp(d.x - f.x, d.z - f.z) > 45 or g.regionOf(f.x, f.z) != region) continue;
        const other = &b.plans[j].wild;
        const rival = census.bandFor(b, j) orelse continue;
        if (w.band == other.band) {
            if (band.adults == band.males) continue;
            var rng = park.rng.at(park.world.get().seed, @intFromFloat(d.number), park.world.get().tick, @intFromFloat(f.number));
            if (rng.float() >= 0.02) continue;
        } else if ((band.adults > band.males) == (rival.adults > rival.males)) {
            const reach = 0.7 * g.cell() * @as(f64, @floatFromInt(w.kind.profile().territory));
            if (an.hyp(d.x - other.center_x, d.z - other.center_z) >= reach and
                an.hyp(f.x - w.center_x, f.z - w.center_z) >= reach) continue;
        }
        pair(b, i, j, .fight, 30);
        return true;
    }
    return false;
}

// The rig's hip radius is a poor proxy for a long animal's shoulder.
// Leave room for both planted torsos even when the heads dip together.
fn contact(d: *const an.Dino, f: *const an.Dino) f64 {
    const nose = @min(d.head_front, d.trunk_front + 0.75) + @min(f.head_front, f.trunk_front + 0.75);
    return @max(0.5 * (2 + d.girth + f.girth), d.trunk_front + f.trunk_front, 0.95 * nose);
}

pub fn space(d: *const an.Dino, f: *const an.Dino) f64 {
    return @max(2 + d.girth + f.girth, contact(d, f) + 1.5);
}

// The two animals spend three seconds pushing and a second and a half
// drawing back. A short step uses the same whole-body sweep as walking.
pub fn press(r: *ai.Routine, f: *const an.Dino, gap: f64, dt: f64) void {
    const d = r.d;
    const g = r.g;
    const elapsed = @as(f64, @floatFromInt(park.world.get().tick -| r.plan.wild.challenged)) / hz;
    const want = if (@mod(elapsed, 4.5) > 1.5) contact(d, f) else space(d, f);
    const step = std.math.clamp(gap - want, -1, 1) * 0.5 * d.walk * dt;
    if (gap < 0.1) return;
    const x = d.x + (f.x - d.x) * step / gap;
    const z = d.z + (f.z - d.z) * step / gap;
    const turn = park.map.wrapPi(std.math.atan2(f.x - d.x, f.z - d.z) - d.heading);
    const heading = d.heading + std.math.clamp(turn, -3.2 * dt, 3.2 * dt);
    var shapes: [3]park.map.Shape = undefined;
    const body = an.Animals.bodyOf(d, &shapes);
    var fences: park.map.Fences = .{};
    an.Animals.fencesNear(g, d, body, @abs(step), &fences);
    _ = an.Animals.bodyTo(g, d, body, &fences, d.x, d.z, heading);
    if (g.clear(d.x, d.z, x, z) and g.regionOf(x, z) == r.region) _ = an.Animals.bodyTo(g, d, body, &fences, x, z, d.heading);
}

pub fn strength(b: *const Batch, i: usize) f64 {
    const d = b.kernel.dinoRow(i);
    const p = &b.plans[i];
    var rng = park.rng.at(park.world.get().seed, @intFromFloat(d.number), p.wild.challenged, 0x6669676874);
    return 0.12 * p.attack * rng.range(0.75, 1.25) * (0.8 + 0.2 * d.health) *
        (1 + 0.05 * @as(f64, @floatFromInt(@min(4, p.wild.wins)))) * p.wild.life_factor;
}

fn score(b: *const Batch, i: usize, hard: bool) f64 {
    const d = b.kernel.dinoRow(i);
    if (hard) return d.health;
    const p = &b.plans[i];
    var rng = park.rng.at(park.world.get().seed, @intFromFloat(d.number), p.wild.challenged, 0x626f7574);
    return d.health * p.growth.build * rng.range(0.7, 1.3);
}

/// The loser is on its own from now on, and remembers what its band knew.
fn evict(b: *Batch, i: usize) void {
    const before = memory.dinosaur(b, i);
    b.plans[i].wild.band = b.ecology.next_band;
    b.ecology.next_band += 1;
    memory.share(b, before, memory.dinosaur(b, i));
}

fn displace(b: *Batch, winner: usize, loser: usize) void {
    const lead = &b.plans[winner].wild;
    const beaten = &b.plans[loser].wild;
    if (lead.band == beaten.band) {
        evict(b, loser);
        return;
    }
    // A contest may finish between censuses or immediately after loading.
    // Recheck living bandmates at settlement instead of using a stale count.
    var has_mate = false;
    var takes_band = false;
    for (b.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const w = &b.plans[i].wild;
        if (w.species != lead.species or w.band == 0) continue;
        const d = b.kernel.dinoRow(i);
        if (d.has(sp.DEAD | sp.CARRIED)) continue;
        if (w.band == beaten.band) b.plans[i].patrol_post = -1;
        if (d.has(sp.MALE) or d.growth < 1) continue;
        if (w.band == lead.band) has_mate = true;
        if (w.band == beaten.band) takes_band = true;
    }
    if (!has_mate and takes_band) {
        const before = memory.dinosaur(b, winner);
        lead.band = beaten.band;
        memory.share(b, before, memory.dinosaur(b, winner));
        b.plans[winner].patrol_post = -1;
        evict(b, loser);
    }
}

pub fn resolve(r: *ai.Routine, i: usize) !void {
    const b = r.turn.batch;
    const hard = ai.state(r.d) == .fight;
    const lose = score(b, r.id, hard) < score(b, i, hard);
    const winner = if (lose) i else r.id;
    const loser = if (lose) r.id else i;
    const now = park.world.get().tick;
    const w = &b.plans[winner].wild;
    w.wins +|= 1;
    w.called = now;
    if (hard) {
        b.kernel.dinoRow(loser).beaten = 2;
        displace(b, winner, loser);
    } else w.ease = 1;
    for ([_]usize{ winner, loser }) |id| {
        const rival = b.kernel.dinoRow(id);
        if (hard) rival.fight_cool = 60;
        if (!rival.has(sp.DEAD)) ai.pause(&b.plans[id], rival, .watch, 3);
    }
    const a = b.kernel.dinoRow(winner);
    const f = b.kernel.dinoRow(loser);
    if (f.has(sp.DEAD)) return;
    var retreat = ai.Routine.init(r.turn, loser, r.region, now);
    if (hard) {
        _ = try @import("herd.zig").fleeFrom(&retreat, a.x, a.z);
        return;
    }
    try withdraw(&retreat, a.x, a.z);
}

/// The loser of a contest without blood walks off a little way.
pub fn withdraw(r: *ai.Routine, x0: f64, z0: f64) !void {
    const d = r.d;
    const away = std.math.atan2(d.x - x0, d.z - z0);
    for ([_]f64{ 0, 0.8, -0.8 }) |angle| {
        for ([_]f64{ 7, 4 }) |cells| {
            const x = r.g.cellOf(d.x + @sin(away + angle) * cells * r.g.cell());
            const z = r.g.cellOf(d.z + @cos(away + angle) * cells * r.g.cell());
            if (r.g.regionAt(x, z) != r.region) continue;
            if (try r.routeTo(@intCast(r.g.m.index(x, z)), .wander)) return;
        }
    }
}
