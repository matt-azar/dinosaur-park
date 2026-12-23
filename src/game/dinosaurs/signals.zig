//! Distinguish spontaneous calls and delayed replies from ordinary
//! greetings, gunfire and attacks. Only the resulting call goes to audio.
const std = @import("std");
const park = @import("park");
const ai = @import("behavior.zig");
const herd = @import("herd.zig");
const calls = @import("calls.zig");
const Batch = @import("dinos.zig").DinoBatch;
const an = park.animals;
const sp = park.spatial;
const hz = @import("../../integration/clock.zig").HZ;

fn autonomous(d: *const park.animals.Dino) bool {
    return !d.has(sp.DEAD | sp.CARRIED | sp.GONE) and
        @as(u32, @intFromFloat(d.dflags)) & park.animals.DF.DF_CONTROLLED == 0;
}

pub fn dusk(r: *ai.Routine, thinking: bool) void {
    const d = r.d;
    if (!d.has(sp.CARNIVORE) or d.growth <= 0.6) return;
    const b = r.turn.batch;
    const s = &r.plan.routine;
    if (s.chorus_day == b.ecology.day) return;
    const world = park.world.get();
    const now = world.tick;
    if (s.answer_at != 0) {
        if (now < s.answer_at) return;
        s.answer_at = 0;
        switch (ai.state(d)) {
            .idle, .watch, .patrol, .investigate, .wander, .doze, .wallow, .bask => {
                s.chorus_day = b.ecology.day;
                r.plan.wild.called = now;
            },
            else => {},
        }
        return;
    }
    if (!thinking or b.ecology.day_fraction < 0.86 or b.ecology.day_fraction > 0.96) return;
    switch (ai.state(d)) {
        .idle, .watch, .patrol, .investigate, .wander => {},
        else => return,
    }
    var chance = park.rng.at(world.seed, @intFromFloat(d.number), now, 0x6475736b);
    if (chance.float() > 0.12) return;
    s.chorus_day = b.ecology.day;
    r.plan.wild.called = now;
    var near = b.kernel.index.near(d.x, d.z, 220);
    while (near.next()) |entry| {
        if (entry.kind() != sp.DINO or entry.row() == r.id) continue;
        const p = &b.plans[entry.row()];
        if (p.wild.species != r.plan.wild.species or p.routine.chorus_day == b.ecology.day or p.routine.answer_at != 0) continue;
        const partner = b.kernel.dinoRow(entry.row());
        if (!autonomous(partner) or partner.growth <= 0.6 or park.animals.hyp(partner.x - d.x, partner.z - d.z) >= 220) continue;
        // Earliest whole tick at or after 1.5 s. A second caller cannot
        // defer an already scheduled answer for the rest of the evening.
        p.routine.answer_at = now + @as(u64, @intFromFloat(@ceil(chance.range(1.5, 5) * hz)));
    }
}

pub fn canStartle(d: *const park.animals.Dino) bool {
    return switch (ai.state(d)) {
        .sleep, .rampage, .fight, .hunt, .defend, .ambush, .to_swim, .swim, .fish, .return_bank, .wade, .flee => false,
        else => true,
    };
}

/// Events._lightning is heard throughout the park. Give direct reactions
/// priority, then allow one alarm hop using the same limited route budget.
pub fn thunder(turn: *ai.Turn, now: u64) !void {
    const b = turn.batch;
    const k = b.kernel;
    if (b.ecology.species.len == 0) return;
    const Source = struct { id: usize, x: f64, z: f64 };
    var sources: [@import("dinos.zig").route_budget]Source = undefined;
    var n: usize = 0;
    const start = @import("dinos.zig").firstDue(now, b.slots);
    for (0..b.slots) |offset| {
        const i = (start + offset) % b.slots;
        if (k.d_live[i] == 0 or b.plans[i].wild.airborne) continue;
        const d = k.dinoRow(i);
        if (!autonomous(d) or !canStartle(d)) continue;
        var chance = park.rng.at(park.world.get().seed, @intFromFloat(d.number), now, 0x626f6c74);
        if (d.has(sp.CARNIVORE)) {
            const bulk: f64 = b.ecology.species[b.plans[i].wild.species].bulk;
            if (bulk * (0.4 + 0.6 * d.growth) >= 1 and chance.float() < 0.3) switch (ai.state(d)) {
                .idle, .watch, .patrol, .investigate => b.plans[i].wild.called = now,
                else => {},
            };
            continue;
        }
        if (turn.searches == 0 or (d.armed != 0 and d.growth > 0.7) or chance.float() > 0.25) continue;
        const region = k.dino_region.items[i];
        if (region < 0) continue;
        const angle = chance.range(0, 2 * std.math.pi);
        const at = Source{ .id = i, .x = d.x + 10 * @sin(angle), .z = d.z + 10 * @cos(angle) };
        var r = ai.Routine.init(turn, i, region, now);
        if (try herd.fleeFrom(&r, at.x, at.z)) {
            d.lease = 0;
            sources[n] = at;
            n += 1;
        }
    }
    for (sources[0..n]) |at| try warnHerd(turn, at.id, at.x, at.z, 12);
}

/// How far a guard rouses its herd, and a giant's alarm carries to others.
const rally_m = 28.0;
const heed_m = 40.0;
/// How far the call of a species that warns its herd carries.
const call_m = 60.0;
/// An animal in some need still runs from a hunter this near, a desperate
/// one hardly at all.
const near_m = 28.0;

/// One armed adult has noticed a hunter at (x, z). The others near it turn
/// to face it too, and the young get behind them.
pub fn rally(turn: *ai.Turn, source: usize, x: f64, z: f64) !void {
    const b = turn.batch;
    const k = b.kernel;
    const d = k.dinoRow(source);
    var near = k.index.near(d.x, d.z, rally_m);
    while (near.next()) |e| {
        const i = e.row();
        if (e.kind() != sp.DINO or i == source or b.plans[i].wild.species != b.plans[source].wild.species) continue;
        if (!listens(b, i, source, rally_m)) continue;
        const other = k.dinoRow(i);
        var r = ai.Routine.init(turn, i, k.dino_region.items[i], park.world.get().tick);
        if (other.armed != 0 and other.growth > 0.7) {
            calls.look(&r, x, z);
        } else if (turn.searches != 0) try fright(&r, x, z);
    }
}

/// A giant sees a hunter at (x, z) from high up and calls. Smaller plant
/// eaters of any kind look that way, and its own young come close.
pub fn heed(turn: *ai.Turn, source: usize, x: f64, z: f64) !void {
    const b = turn.batch;
    const k = b.kernel;
    const d = k.dinoRow(source);
    var near = k.index.near(d.x, d.z, heed_m);
    while (near.next()) |e| {
        const i = e.row();
        if (e.kind() != sp.DINO) {
            const a = k.stockRow(i);
            if (@as(i32, @intFromFloat(a.region)) == k.dino_region.items[source] and an.hyp(a.x - d.x, a.z - d.z) < heed_m)
                _ = @import("../wildlife/stock_day.zig").uneasy(b, i, a, x, z);
            continue;
        }
        if (i == source or e.flags & sp.CARNIVORE != 0 or !listens(b, i, source, heed_m)) continue;
        var r = ai.Routine.init(turn, i, k.dino_region.items[i], park.world.get().tick);
        const own = b.plans[i].wild.species == b.plans[source].wild.species;
        if (!own) {
            calls.look(&r, x, z);
        } else if (k.dinoRow(i).growth < 0.7 and turn.searches != 0) try fright(&r, x, z);
    }
}

/// A herd mate's alarm sends it running or to shelter. One that badly needs
/// water or food only looks up while the hunter is far off.
fn fright(r: *ai.Routine, x: f64, z: f64) !void {
    const d = r.d;
    const care = @import("risk.zig").care(r.turn.batch, r.id);
    if (care < 0.75 and an.hyp(x - d.x, z - d.z) > near_m * care) return calls.look(r, x, z);
    if (try herd.warned(r, x, z)) d.lease = 0;
}

/// Awake, on the ground, in the same region and within `reach`.
fn listens(b: *const Batch, i: usize, source: usize, reach: f64) bool {
    const k = b.kernel;
    const d = k.dinoRow(source);
    const other = k.dinoRow(i);
    return !b.plans[i].wild.airborne and autonomous(other) and canStartle(other) and
        an.hyp(d.x - other.x, d.z - other.z) < reach and k.dino_region.items[i] == k.dino_region.items[source];
}

/// Only a direct sighting or startle can issue an alarm. A neighbor
/// hearing it may shelter or flee but does not start a second wave.
pub fn warnHerd(turn: *ai.Turn, source: usize, x: f64, z: f64, reach: f64) !void {
    const b = turn.batch;
    const k = b.kernel;
    const d = k.dinoRow(source);
    const loud = b.plans[source].wild.kind.profile().calls;
    var near = k.index.near(d.x, d.z, if (loud) @max(reach, call_m) else reach);
    while (near.next()) |e| {
        if (turn.searches == 0) return;
        if (e.kind() != sp.DINO or e.row() == source) continue;
        const i = e.row();
        if (b.plans[i].wild.species != b.plans[source].wild.species or b.plans[i].wild.airborne) continue;
        const other = k.dinoRow(i);
        if (!autonomous(other) or !canStartle(other)) continue;
        const gap = an.hyp(d.x - other.x, d.z - other.z);
        if (gap >= reach and !(loud and gap < call_m)) continue;
        if (k.dino_region.items[i] != k.dino_region.items[source]) continue;
        var r = ai.Routine.init(turn, i, k.dino_region.items[i], park.world.get().tick);
        // Out of the fright's own reach, a call only lifts their heads.
        if (gap >= reach) calls.look(&r, x, z) else try fright(&r, x, z);
    }
}
