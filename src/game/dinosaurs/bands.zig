//! Rebalance reserve families after counting all members. An adult's
//! place depends on kin and age, never on which native row was reused.
const std = @import("std");
const park = @import("park");
const sp = park.spatial;
const eco = @import("ecology.zig");
const memory = @import("memory.zig");
const Batch = @import("dinos.zig").DinoBatch;
const alloc = park.storage.host.allocator;
const key = @import("breeding.zig").key;

fn rehome(b: *Batch, i: usize, band: u32) void {
    const p = &b.plans[i];
    const before = memory.dinosaur(b, i);
    p.wild.band = band;
    memory.share(b, before, memory.dinosaur(b, i));
    p.patrol_post = -1;
    p.bed = -1;
    // Her clutch goes with her, so her new herd guards it.
    const number = b.kernel.dinoRow(i).number;
    for (b.ecology.nests.items) |*n| {
        if (@as(f64, @floatFromInt(n.mother)) == number and n.species == p.wild.species) n.band = band;
    }
}

fn nextBand(b: *Batch) !u32 {
    const n = b.ecology.next_band;
    b.ecology.next_band = try std.math.add(u32, n, 1);
    return n;
}

const ByDistance = struct {
    b: *Batch,
    dx: f64,
    dz: f64,

    fn further(order: ByDistance, i: usize, j: usize) bool {
        const a = order.b.kernel.dinoRow(i);
        const f = order.b.kernel.dinoRow(j);
        const dot = (a.x - f.x) * order.dx + (a.z - f.z) * order.dz;
        return dot > 0 or (dot == 0 and a.number < f.number);
    }
};

// Herds.part_way and by_way_out split adults along the line toward
// the furthest member. A young animal goes where its mother goes.
fn split(b: *Batch, band: *const eco.Band) !void {
    const e = &b.ecology;
    const n: f64 = @floatFromInt(band.size);
    const x = band.x / n;
    const z = band.z / n;
    var far: f64 = 0.5;
    var order = ByDistance{ .b = b, .dx = 1, .dz = 0 };
    e.adults.clearRetainingCapacity();
    try e.adults.ensureTotalCapacity(alloc, band.adults);
    var member = band.first;
    while (member) |i| : (member = e.next.items[i]) {
        const d = b.kernel.dinoRow(i);
        const dist = park.animals.hyp(d.x - x, d.z - z);
        if (dist > far) {
            far = dist;
            order.dx = (d.x - x) / dist;
            order.dz = (d.z - z) / dist;
        }
        if (d.growth >= 1) e.adults.appendAssumeCapacity(i);
    }
    std.mem.sort(usize, e.adults.items, order, ByDistance.further);
    const fresh = try nextBand(b);
    const leaving = e.adults.items[0 .. e.adults.items.len / 2];
    for (leaving) |i| rehome(b, i, fresh);
    member = band.first;
    while (member) |i| : (member = e.next.items[i]) {
        if (b.kernel.dinoRow(i).growth >= 1) continue;
        const mother: f64 = @floatFromInt(b.plans[i].wild.mother);
        for (leaving) |j| {
            if (b.kernel.dinoRow(j).number != mother) continue;
            rehome(b, i, fresh);
            break;
        }
    }
}

fn separate(b: *Batch, band: *const eco.Band, profile: eco.Profile) !void {
    var out: ?usize = null;
    const excess_males = band.males > profile.males;
    var member = band.first;
    while (member) |i| : (member = b.ecology.next.items[i]) {
        const d = b.kernel.dinoRow(i);
        if (d.growth < 1 or (excess_males and !d.has(sp.MALE))) continue;
        if (!excess_males and band.adults > band.males and d.has(sp.MALE)) continue;
        if (out == null or d.age < b.kernel.dinoRow(out.?).age) out = i;
    }
    if (out) |i| rehome(b, i, try nextBand(b));
}

/// How far a band finds others of its kind to join, in meters: by call, not
/// by sight. Goats and pigs look as far (`stock_bands.zig`).
const call_m = 250;

fn join(b: *Batch, i: usize, band: *eco.Band, profile: eco.Profile) !bool {
    const e = &b.ecology;
    const n: f64 = @floatFromInt(band.size);
    const x = band.x / n;
    const z = band.z / n;
    const w = &b.plans[i].wild;
    var member = band.first;
    while (member) |id| : (member = e.next.items[id]) if (b.kernel.dinoRow(id).beaten > 0) return false;
    var candidates = b.kernel.index.near(x, z, call_m);
    var best: ?u32 = null;
    var distance: f64 = call_m;
    while (candidates.next()) |entry| {
        if (entry.kind() != sp.DINO or entry.flags & (sp.DEAD | sp.CARRIED | sp.GONE) != 0) continue;
        const other = &b.plans[entry.row()].wild;
        if (other.species != w.species or other.band == w.band or other.band == 0) continue;
        const peer = e.bands.getPtr(key(other.band, w.species)) orelse continue;
        if (peer.changed or peer.region != band.region or band.males + peer.males > profile.males) continue;
        const mates = profile.territory > 0 and band.adults > 0 and band.adults == band.males and peer.males == 0 and peer.adults > 0;
        if (!mates and peer.adults + band.adults > profile.herd) continue;
        const total: f64 = @floatFromInt(peer.size);
        const gap = park.animals.hyp(peer.x / total - x, peer.z / total - z);
        if (gap >= distance) continue;
        distance = gap;
        best = other.band;
    }
    const into = best orelse return false;
    const other = e.bands.getPtr(key(into, w.species)).?;
    other.changed = true;
    // A lone male can join a full female group. The youngest female
    // leaves, preserving the pair instead of denying them a mate.
    if (band.adults + other.adults > profile.herd) try separate(b, other, profile);
    member = band.first;
    while (member) |id| : (member = e.next.items[id]) rehome(b, id, into);
    return true;
}

pub fn tidy(b: *Batch) !bool {
    var changed = false;
    // Use the stable row order, independent of hash table capacity on
    // restore. A band participates in at most one operation per census.
    for (b.kernel.d_live, 0..) |live, i| {
        if (live == 0 or b.kernel.dinoRow(i).has(sp.DEAD | sp.CARRIED)) continue;
        const w = &b.plans[i].wild;
        const band = b.ecology.bands.getPtr(key(w.band, w.species)) orelse continue;
        if (band.first != i or band.changed or band.region < 0) continue;
        const profile = w.kind.profile();
        if (band.adults > profile.herd or band.males > profile.males) {
            if (profile.territory > 0) try separate(b, band, profile) else try split(b, band);
        } else if (band.adults >= @min(3, profile.herd) or !try join(b, i, band, profile)) continue;
        band.changed = true;
        changed = true;
    }
    return changed;
}
