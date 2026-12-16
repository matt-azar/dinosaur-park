//! Shared head count, hand release and breeding of goats and pigs.
const std = @import("std");
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const SF = an.SF;
const Batch = @import("dinos.zig").DinoBatch;
const rules = @import("data/rules.zig");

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
