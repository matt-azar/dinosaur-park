//! Shared head count, hand release and breeding of goats and pigs.
const std = @import("std");
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const SF = an.SF;
const Batch = @import("../dinosaurs/dinos.zig").DinoBatch;
const rules = @import("content").rules;
const condition = @import("../dinosaurs/condition.zig");

pub const Census = struct {
    dinosaurs: usize = 0,
    stock: usize = 0,
    eggs: usize = 0,
    pub fn room(self: Census) usize {
        return rules.ceiling -| (self.dinosaurs + self.eggs + self.stock);
    }
};
pub fn census(batch: *const Batch) Census {
    const k = batch.kernel;
    var count: Census = .{ .eggs = batch.ecology.eggCount() };
    for (k.d_live, 0..) |live, i| {
        if (live != 0 and !k.dinoRow(i).has(sp.DEAD | sp.GONE)) count.dinosaurs += 1;
    }
    for (k.s_live, 0..) |live, i| {
        if (live != 0 and !k.stockRow(i).has(SF.SF_DEAD | SF.SF_GONE)) count.stock += 1;
    }
    return count;
}

pub fn grown(batch: *Batch, kind: usize, x: u16, z: u16) !u32 {
    if (census(batch).room() == 0) return error.AnimalLimit;
    const map = &park.world.get().map;
    const region = map.regionOf(x, z);
    if (region < 0 or !map.isWalkable(x, z) or map.isWater(x, z)) return error.HatchSiteBlocked;
    const k = batch.kernel;
    const spot = map.cellCenter(x, z);
    var same: usize = 0;
    for (k.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const other = k.stockRow(i);
        if (other.kind == @as(f64, @floatFromInt(kind)) and !other.has(SF.SF_DEAD | SF.SF_GONE)) same += 1;
    }
    const stock = &batch.stock;
    const n = try std.math.add(u32, stock.counter, 1);
    const def = stock.kinds[kind];
    var rng = park.world.get().random(n, 0x73746f636b);
    var a = an.defaultStock();
    a.x = spot.x;
    a.y = spot.y;
    a.z = spot.z;
    a.px = a.x;
    a.py = a.y;
    a.pz = a.z;
    a.heading = rng.range(0, std.math.tau);
    a.pheading = a.heading;
    a.kind = @floatFromInt(kind);
    a.number = @floatFromInt(n);
    a.region = @floatFromInt(region);
    a.put(SF.SF_MALE, same % 2 == 1);
    a.age = k.kinds[kind].mature;
    a.life = rng.range(def.life_min, def.life_max) + a.age;
    a.side = if (rng.float() < 0.5) 1 else -1;
    a.think = rng.range(0, 0.5);
    _ = try stock.add(a, .{});
    stock.counter = n;
    return n;
}

const Sim = @import("../simulation/simulation.zig").Simulation;
const Hz = @import("../../integration/clock.zig").HZ;
fn asFloat(n: anytype) f64 {
    return @floatFromInt(n);
}
fn kindName(a: *const an.Stock) []const u8 {
    return if (a.kind == sp.GOAT) "goat" else "pig";
}

pub fn pace(population: usize) f64 {
    const m = &park.world.get().map;
    var cells: usize = 0;
    for (0..m.regionCount()) |i| cells += m.regionInfo(@intCast(i)).?.cells.len;
    // Livestock.wild_most. 15% of the island's 4x4 pasture patches.
    const capacity = @max(1, asFloat(cells) * 0.15 / 16);
    return @max(0, 1 - asFloat(population) / capacity);
}

fn litter(s: *Sim, row: usize, room: usize) !usize {
    const b = &s.population.?.herd;
    const stock = &b.stock;
    // Copy the mother before stock.add can move the underlying table.
    const mother = b.kernel.stockRow(row).*;
    var rng = park.rng.at(park.world.get().seed, @intFromFloat(mother.number), s.time.tick, 0x6c6974746572);
    const goat = mother.kind == sp.GOAT;
    const count: usize = @min(room, condition.clutch(&stock.bodies[row], @intCast(if (goat) 1 + rng.below(3) else 2 + rng.below(4))));
    const def = stock.kinds[@intFromFloat(mother.kind)];
    const g = an.Ground.now();
    for (0..count) |_| {
        var a = an.defaultStock();
        a.kind = mother.kind;
        const n = try std.math.add(u32, stock.counter, 1);
        a.number = asFloat(n);
        a.growth = 0;
        a.mother = asFloat(row);
        a.life = rng.range(def.life_min, def.life_max);
        a.put(SF.SF_MALE, rng.float() < 0.5);
        a.x = mother.x + rng.range(-0.8, 0.8);
        a.z = mother.z + rng.range(-0.8, 0.8);
        if (!g.clear(mother.x, mother.z, a.x, a.z) or g.regionOf(a.x, a.z) != @as(i32, @intFromFloat(mother.region))) {
            a.x = mother.x;
            a.z = mother.z;
        }
        a.y = g.roadY(a.x, a.z);
        a.px = a.x;
        a.py = a.y;
        a.pz = a.z;
        a.heading = rng.range(0, std.math.tau);
        a.pheading = a.heading;
        a.side = if (rng.float() < 0.5) 1 else -1;
        a.region = mother.region;
        a.band = mother.band;
        a.anchor_x = mother.anchor_x;
        a.anchor_z = mother.anchor_z;
        a.put(SF.SF_ANCHOR, true);
        const i = try stock.add(a, .{});
        stock.counter = n;
        stock.social[i].born = true;
    }
    @import("../survival/reserve_records.zig").birth(&s.population.?.herd, count);
    s.events.emit(.{ .tick = s.time.tick, .kind = .stock_born, .value = @intCast(count), .detail = kindName(&mother) });
    return count;
}

/// How near the played male must stand to court a female.
pub const court_reach: f64 = 4;
/// Days between a female's litters (Matt, 2026-12-20: twice the old 3).
pub const litter_days: f64 = 6;

fn courted(st: anytype, i: usize) bool {
    return st.social[i].breed_days + 1e-10 >= litter_days;
}

/// How fast she gets ready for a litter, 0 to 1. How she has fed for days
/// decides it, as for a dinosaur. The stomach of the moment does not.
pub fn vigor(b: *const Batch, i: usize) f64 {
    const a = b.kernel.stockRow(i);
    return if (a.hunger >= 1 or a.thirst > 0.7) 0 else condition.vigor(&b.stock.bodies[i]);
}

fn adult(k: anytype, a: *const an.Stock) bool {
    return a.growth >= 1 and a.age >= k.kinds[@intFromFloat(a.kind)].mature;
}

/// A grown, fed female (Matt, 2026-12-20) rested at least half her
/// interval since her last litter.
pub fn receptive(batch: *const Batch, i: usize) bool {
    const k = batch.kernel;
    const a = k.stockRow(i);
    if (a.has(SF.SF_MALE | SF.SF_DEAD | SF.SF_GONE | SF.SF_CONTROLLED) or !adult(k, a)) return false;
    if (vigor(batch, i) == 0) return false;
    const days = batch.stock.social[i].breed_days;
    if (days + 1e-10 >= litter_days) return false;
    return days >= litter_days / 2;
}

/// A grown male that could father a litter.
pub fn canSire(batch: *const Batch, i: usize) bool {
    const a = batch.kernel.stockRow(i);
    return a.has(SF.SF_MALE) and !a.has(SF.SF_DEAD | SF.SF_GONE) and adult(batch.kernel, a);
}

/// Whether male `m` may court female `f`: the same kind, both grown, close
/// and on the same side of the fence.
pub fn canCourt(batch: *const Batch, m: usize, f: usize) bool {
    const k = batch.kernel;
    const a = k.stockRow(m);
    const b = k.stockRow(f);
    if (m == f or a.kind != b.kind or a.region != b.region) return false;
    if (!canSire(batch, m) or !receptive(batch, f)) return false;
    return an.hyp(a.x - b.x, a.z - b.z) <= court_reach;
}

/// The two mate. She bears her litter at her next look about through
/// `advance`, when the island has room for it.
pub fn court(batch: *Batch, m: usize, f: usize) !void {
    if (!canCourt(batch, m, f)) return error.NotReadyToMate;
    batch.stock.social[f].breed_days = litter_days;
}

pub fn advance(s: *Sim) !void {
    const b = &s.population.?.herd;
    const k = b.kernel;
    if (k.stock.used == 0) return;
    const st = &b.stock;
    if (s.time.tick % Hz == 0) {
        try st.bands.gather(b, &st.next_band);
        try @import("stock_trek.zig").census(b, s.time.tick);
    }
    for (k.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const a = k.stockRow(i);
        if (a.kind == sp.GOAT and (a.state == an.ST.ST_BUTT or st.social[i].opponent >= 0))
            @import("stock_bout.zig").step(b, i, s.time.tick);
        if (a.has(SF.SF_DEAD) and !st.social[i].dead) {
            st.social[i].dead = true;
            s.events.emit(.{ .tick = s.time.tick, .kind = .stock_died, .value = @intFromFloat(a.number), .detail = kindName(a) });
        }
        if (a.mother >= 0 and a.growth >= 1) a.mother = -1;
    }
    const records = k.recs.slice();
    var rate: ?f64 = null;
    var free: usize = 0;
    // Consume StockSense results after movement. There are no active row
    // borrows when a litter grows the tables.
    for (0..records.len / an.REC_W) |n| {
        const rec = records[n * an.REC_W ..][0..an.REC_W];
        const flags: u32 = @intFromFloat(rec[@backingInt(an.Rec.R_FLAGS)]);
        if (flags & an.RF.RF_ADULT == 0) continue;
        const i: usize = @intFromFloat(rec[@backingInt(an.Rec.R_ROW)]);
        const a = k.stockRow(i);
        if (a.has(SF.SF_MALE | SF.SF_DEAD | SF.SF_GONE | SF.SF_CONTROLLED)) continue;
        const ready = vigor(b, i);
        if (ready == 0) continue;
        if (rate == null) {
            const all = census(b);
            free = if (k.env.reserve) all.room() else @min(all.room(), 1000 -| all.stock);
            rate = if (k.env.reserve) pace(all.stock) else 1;
        }
        if (free == 0 or rate.? == 0) break;
        const days = ready * rec[@backingInt(an.Rec.R_T)] / k.tune.Game_DAY_LENGTH;
        const bio = &st.social[i];
        // A female the played male courted needs no herd mate nearby.
        // Alone, her rest counts up to the half a played male needs.
        if (flags & an.RF.RF_MATES == 0 and !courted(st, i)) {
            bio.breed_days = @max(bio.breed_days, @min(litter_days / 2, bio.breed_days + days * rate.?));
            continue;
        }
        bio.breed_days += days * rate.?;
        if (bio.breed_days + 1e-10 < litter_days) continue;
        bio.breed_days = 0;
        free -= try litter(s, i, free);
    }
}
