//! Shared head count, hand release and breeding of goats and pigs.
const std = @import("std");
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const SF = an.SF;
const Batch = @import("../dinosaurs/dinos.zig").DinoBatch;
const rules = @import("../../../data/rules.zig");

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

const alloc = park.storage.host.allocator;
const Sim = @import("../simulation/simulation.zig").Simulation;
const Hz = @import("../../integration/clock.zig").HZ;
fn asFloat(n: anytype) f64 {
    return @floatFromInt(n);
}
fn kindName(a: *const an.Stock) []const u8 {
    return if (a.kind == sp.GOAT) "goat" else "pig";
}

fn sizeFor(a: *const an.Stock) u16 {
    return if (a.kind == sp.GOAT) 16 else 10;
}

// StockSense does the expensive social and threat observations. It
// deliberately ignores unassigned stock, so form their bands first.
fn gather(batch: *Batch) !void {
    const k = batch.kernel;
    const stock = &batch.stock;
    const m = &park.world.get().map;
    m.settle();
    stock.bands.clearRetainingCapacity();
    try stock.bands.ensureTotalCapacity(alloc, @intCast(k.stock.used));
    for (k.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const a = k.stockRow(i);
        if (a.has(SF.SF_DEAD | SF.SF_GONE)) continue;
        const c = m.cellOf(a.x, a.z);
        const r = m.regionAt(c.x, c.z);
        if (r < 0) continue;
        a.region = asFloat(r);
        var band: u32 = if (a.band > 0 and a.band < std.math.maxInt(u32)) @intFromFloat(a.band) else 0;
        if (band != 0 and (stock.bands.get(band) orelse 0) >= sizeFor(a)) band = 0;
        if (band == 0) {
            var near = k.index.near(a.x, a.z, 32);
            var best: f64 = 32;
            while (near.next()) |other| {
                if (other.kind() != @as(u32, @intFromFloat(a.kind)) or other.row() == i or other.flags & sp.DEAD != 0) continue;
                const o = k.stockRow(other.row());
                if (o.band <= 0 or o.band >= std.math.maxInt(u32) or o.region != a.region or o.has(SF.SF_DEAD)) continue;
                const candidate: u32 = @intFromFloat(o.band);
                if ((stock.bands.get(candidate) orelse 0) >= sizeFor(a)) continue;
                const dist = an.hyp(o.x - a.x, o.z - a.z);
                if (dist >= best) continue;
                best = dist;
                band = candidate;
            }
            if (band == 0) {
                band = stock.next_band;
                stock.next_band = try std.math.add(u32, stock.next_band, 1);
            }
            a.band = asFloat(band);
            a.anchor_x = a.x;
            a.anchor_z = a.z;
            a.put(SF.SF_ANCHOR, true);
        }
        const count = stock.bands.getOrPutAssumeCapacity(band);
        if (!count.found_existing) count.value_ptr.* = 0;
        count.value_ptr.* += 1;
    }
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
    const count: usize = @min(room, if (goat) 1 + rng.below(3) else 2 + rng.below(4));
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

pub fn advance(s: *Sim) !void {
    const b = &s.population.?.herd;
    const k = b.kernel;
    if (k.stock.used == 0) return;
    const st = &b.stock;
    if (s.time.tick % Hz == 0) try gather(b);
    for (k.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const a = k.stockRow(i);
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
        const need = an.RF.RF_ADULT | an.RF.RF_MATES;
        if (flags & need != need) continue;
        const i: usize = @intFromFloat(rec[@backingInt(an.Rec.R_ROW)]);
        const a = k.stockRow(i);
        if (a.has(SF.SF_MALE | SF.SF_DEAD | SF.SF_GONE | SF.SF_CONTROLLED) or a.hunger > 0.7 or a.thirst > 0.7) continue;
        if (rate == null) {
            const all = census(b);
            free = if (k.env.reserve) all.room() else @min(all.room(), 1000 -| all.stock);
            rate = if (k.env.reserve) pace(all.stock) else 1;
        }
        if (free == 0 or rate.? == 0) break;
        const days = rec[@backingInt(an.Rec.R_T)] / k.tune.Game_DAY_LENGTH;
        const bio = &st.social[i];
        bio.breed_days += days * rate.?;
        if (bio.breed_days + 1e-10 < 3) continue;
        bio.breed_days = 0;
        free -= try litter(s, i, free);
    }
}
