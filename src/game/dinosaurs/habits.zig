//! DinoRoutine's daily rhythm and remembered places. A location is a
//! preference, never permission to cross a changed fence or ignore hunger.
const park = @import("park");
const Routine = @import("behavior.zig").Routine;
const tired = @import("rest.zig");
const needs = @import("needs.zig");
const Batch = @import("dinos.zig").DinoBatch;
const Plan = @import("dinos.zig").Plan;
const sp = park.spatial;
const Cell = park.map.Cell;
const niche = @import("../wildlife/niche.zig");

pub fn localTime(r: *Routine) f64 {
    return timeOf(r.turn.batch, r.d);
}

pub fn timeOf(b: *const Batch, d: *const park.animals.Dino) f64 {
    // Derive the offset from the hatch number so a restart or rename can't
    // synchronize the entire herd. Keep it out of the movement stream.
    var rng = park.rng.at(park.world.get().seed, @intFromFloat(d.number), 0, 0x646179);
    return b.ecology.day_fraction + rng.range(-0.045, 0.045);
}

pub fn nightRest(r: *Routine) bool {
    return sleepsNow(r.turn.batch, r.plan);
}

/// Night in a reserve, for an animal that is up by day.
pub fn sleepsNow(b: *const Batch, p: *const Plan) bool {
    return b.kernel.env.reserve and b.kernel.env.dark and !p.wild.kind.profile().night;
}

/// Whether it goes looking for a meal now. A hunter always takes a look
/// (`needs.detour` and `needs.chase` say how far), a grazer the more often
/// the hungrier it is.
pub fn wantsFood(r: *Routine) bool {
    const b = r.turn.batch;
    if (b.ecology.species.len == 0) return r.d.hunger > @as(f64, if (nightRest(r)) 0.75 else 0.5);
    const need = needs.hunger(b, r.d, r.plan);
    if (r.d.has(sp.CARNIVORE)) return need > 0;
    return r.rng.float() < needs.eager(need);
}

pub fn timeToRest(r: *Routine) bool {
    const b = r.turn.batch;
    const d = r.d;
    if (r.plan.fatigue >= tired.winded) return true;
    if (b.ecology.species.len == 0) return false;
    const nocturnal = b.kernel.env.reserve and r.plan.wild.kind.profile().night;
    if (nightRest(r)) return true;
    if (r.plan.fatigue <= tired.rested) return false;
    if (b.ecology.storm) return true;
    const t = localTime(r);
    if (nocturnal) return t > 0.30 and t < 0.75;
    return (t > 0.36 and t < 0.62) or (t > 0.89 and !d.has(sp.CARNIVORE));
}

fn cell(r: *Routine, goal: i32) Cell {
    return .{ .x = @rem(goal, r.g.n()), .z = @divTrunc(goal, r.g.n()) };
}

fn distanceSquared(a: Cell, b: Cell) i64 {
    const x = a.x - b.x;
    const z = a.z - b.z;
    return x * x + z * z;
}

pub fn reachable(r: *Routine, goal: i32) bool {
    if (goal < 0 or r.region < 0) return false;
    const c = cell(r, goal);
    return r.g.m.regionOf(c.x, c.z) == r.region and !r.refuses(goal);
}

pub fn returnToPost(r: *Routine) !bool {
    const post = &r.plan.patrol_post;
    if (reachable(r, post.*)) {
        const here = r.g.m.cellOf(r.d.x, r.d.z);
        if (distanceSquared(here, cell(r, post.*)) <= 36) return false;
        if (try r.routeTo(post.*, .patrol)) return true;
    }
    post.* = -1;
    return false;
}

fn nearbyBeds(r: *Routine, here: Cell, beds: *[12]Cell) []const Cell {
    const b = r.turn.batch;
    const w = &r.plan.wild;
    if (b.ecology.species.len == 0 or (!b.kernel.env.reserve and b.ecology.species[w.species].social[0] <= 1)) return &.{};
    var count: usize = 0;
    var nearby = b.kernel.index.near(r.d.x, r.d.z, 24 * r.g.cell());
    // Only sampled on choosing a new site. Bound dense releases too.
    for (0..96) |_| {
        const e = nearby.next() orelse break;
        if (e.kind() != sp.DINO or e.flags & (sp.GONE | sp.DEAD | sp.CARRIED) != 0 or e.row() == r.id) continue;
        const p = &b.plans[e.row()];
        if (p.wild.species != w.species or p.bed < 0 or (b.kernel.env.reserve and p.wild.band != w.band)) continue;
        const c = cell(r, p.bed);
        if (distanceSquared(c, here) >= 24 * 24 or r.g.m.regionOf(c.x, c.z) != r.region) continue;
        beds[count] = c;
        count += 1;
        if (count == beds.len) break;
    }
    return beds[0..count];
}

fn score(r: *Routine, c: Cell, kin: []const Cell, swimmer: bool) f64 {
    const m = r.g.m;
    if (m.regionOf(c.x, c.z) != r.region or r.refuses(@intCast(m.index(c.x, c.z)))) return -1;
    var beside = false;
    for (kin) |other| {
        const dist = distanceSquared(c, other);
        if (dist == 0) return -1;
        if (dist <= 16) beside = true;
    }
    var value = 0.5 * niche.suit(m, .{ .dinosaur = r.plan.wild.kind }, c.x, c.z);
    if (beside) value += 0.35;
    if (swimmer) {
        var z = c.z - 2;
        while (z <= c.z + 2) : (z += 1) {
            var x = c.x - 2;
            while (x <= c.x + 2) : (x += 1) {
                if (m.isWater(x, z)) return value + 0.6;
            }
        }
    }
    return value;
}

fn chooseBed(r: *Routine, here: Cell) i32 {
    const defs = r.turn.batch.ecology.species;
    const swimmer = defs.len > 0 and defs[r.plan.wild.species].aquatic;
    var beds: [12]Cell = undefined;
    const kin = nearbyBeds(r, here, &beds);
    var best = score(r, here, kin, swimmer);
    var chosen = here;
    for (0..18 + kin.len) |i| {
        const base = if (i < 18) here else kin[i - 18];
        const radius: i64 = if (i < 18) 9 else 2;
        const span: u64 = @intCast(2 * radius + 1);
        const c = Cell{
            .x = base.x + @as(i64, @intCast(r.rng.below(span))) - radius,
            .z = base.z + @as(i64, @intCast(r.rng.below(span))) - radius,
        };
        const value = score(r, c, kin, swimmer);
        if (value < 0) continue;
        const weighted = value + r.rng.range(0, 0.12);
        if (weighted > best) {
            best = weighted;
            chosen = c;
        }
    }
    if (best < 0) return -1;
    return @intCast(r.g.m.index(chosen.x, chosen.z));
}

pub fn seekBed(r: *Routine) !void {
    const bed = &r.plan.bed;
    const here = r.g.m.cellOf(r.d.x, r.d.z);
    if (!reachable(r, bed.*)) bed.* = chooseBed(r, here);
    // Another may lie there tonight.
    if (bed.* >= 0) bed.* = @import("elbow_room.zig").near(r, bed.*, .stand);
    if (bed.* >= 0 and !here.eql(cell(r, bed.*))) {
        if (try r.routeTo(bed.*, .to_rest)) return;
        bed.* = -1;
    }
    r.rest();
}

test "a herd returns to nearby distinct beds, a hunter revisits its post and neither crosses a changed exhibit" {
    const std = @import("std");
    const t = std.testing;
    const fixture = @import("behavior_test.zig");
    const ai = @import("behavior.zig");
    const side = fixture.side;
    defer park.world.shutdown();
    const m = try fixture.exhibit();
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    const species = catalog.data().species;
    const social = for (species, 0..) |def, i| {
        if (def.social[0] == 1 and !def.aquatic) break i;
    } else unreachable;
    var saved = std.Io.Writer.Allocating.init(t.allocator);
    defer saved.deinit();
    const first = 6 * side + 5;
    const post = 3 * side + 2;
    var remembered: i32 = -1;
    {
        var b = try Batch.empty(&.{});
        defer b.deinit();
        b.ecology.species = species;
        b.kernel.env.reserve = true;
        b.kernel.env.dark = true;
        const bio = @import("ecology.zig").Bio{ .species = @intCast(social) };
        _ = try b.add(fixture.at(5, 6), .{ .wild = bio, .bed = first });
        var second = fixture.at(13, 6);
        second.number = 77;
        const i = try b.add(second, .{ .wild = bio });
        var hunter = fixture.at(14, 12);
        hunter.number = 78;
        hunter.flags = sp.CARNIVORE;
        const j = try b.add(hunter, .{ .patrol_post = post });
        b.begin(0, @import("../../integration/clock.zig").TICK);
        var turn = ai.Turn{ .batch = &b };
        var animal = Routine.init(&turn, i, b.kernel.dino_region.items[i], 1);
        try t.expect(timeToRest(&animal));
        const appetite = @import("habitat_test.zig").appetite;
        animal.d.hunger = 0.6;
        try t.expectEqual(0, appetite(&animal));
        animal.d.hunger = 0.85;
        try t.expect(appetite(&animal) > 0.8);
        b.kernel.env.dark = false;
        animal.d.hunger = 0.4;
        b.ecology.day_fraction = 0.1;
        const morning = appetite(&animal);
        b.ecology.day_fraction = 0.5;
        try t.expect(morning > 2 * appetite(&animal));
        b.kernel.env.dark = true;
        try seekBed(&animal);
        remembered = animal.plan.bed;
        try t.expect(remembered >= 0 and remembered != first and distanceSquared(cell(&animal, remembered), cell(&animal, first)) <= 16);
        try t.expectEqual(ai.State.to_rest, ai.state(animal.d));
        var predator = Routine.init(&turn, j, b.kernel.dino_region.items[j], 1);
        try t.expect(try returnToPost(&predator));
        try t.expectEqual(post, predator.plan.goal);
        try b.writeState(&saved.writer);
    }
    var b = try Batch.restore(saved.written());
    defer b.deinit();
    b.ecology.species = species;
    var turn = ai.Turn{ .batch = &b };
    const region = m.regionOf(13, 6);
    var animal = Routine.init(&turn, 1, region, 10801);
    ai.pause(animal.plan, animal.d, .idle, 0);
    try seekBed(&animal);
    try t.expectEqual(remembered, animal.plan.goal);
    var predator = Routine.init(&turn, 2, region, 10801);
    try t.expectEqual(post, predator.plan.patrol_post);
    for (0..side) |z| try t.expect(m.setCell(@intCast(z * side + 10), park.map.BUILT, 0, 0, 0, false));
    animal.region = m.regionOf(13, 6);
    predator.region = m.regionOf(14, 12);
    try t.expect(!try returnToPost(&predator));
    try t.expectEqual(-1, predator.plan.patrol_post);
    ai.pause(animal.plan, animal.d, .idle, 0);
    try seekBed(&animal);
    try t.expect(remembered != animal.plan.bed and reachable(&animal, animal.plan.bed));
    animal.plan.bed = side * side;
    try t.expectError(error.InvalidDinoPlan, animal.plan.checkPlaces(side * side));
}
