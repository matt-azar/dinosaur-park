//! Livestock form local groups, join a nearby herd when too few remain
//! and leave with their young for fresh grazing when the herd gets large.
//! Only band numbers and grazing grounds survive a save. Rebuild membership
//! from live slots once a second, including after a fence divides a pasture.
const std = @import("std");
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const SF = an.SF;
const memory = @import("../dinosaurs/memory.zig");
const alloc = park.storage.host.allocator;
const Batch = @import("../dinosaurs/dinos.zig").DinoBatch;
const Key = struct { kind: u32, region: u32, band: u32 };
pub const Group = struct { first: u16, last: u16, count: u16 };
const Point = struct { x: f64, z: f64 };

pub fn key(a: *const an.Stock) Key {
    return .{ .kind = @intFromFloat(a.kind), .region = @intFromFloat(a.region), .band = @intFromFloat(a.band) };
}

fn limit(a: *const an.Stock) u16 {
    return if (a.kind == sp.GOAT) 16 else 10;
}

/// A few left on their own set out to find another herd this far off, by its
/// scent and tracks, meters.
const search = 250;

pub fn spread(a: *const an.Stock) f64 {
    return if (a.kind == sp.GOAT) 9 else 5.5;
}

/// Whether two belong to one herd.
pub fn together(a: *const an.Stock, o: *const an.Stock) bool {
    return a.kind == o.kind and a.band == o.band and a.region == o.region and !a.has(SF.SF_DEAD | SF.SF_GONE);
}

/// What other herds of its kind that graze within 20 m of (x, z) count
/// against the place, 3 each as for the dinosaurs (`territory.spacing`).
pub fn room(b: *const Batch, a: *const an.Stock, x: f64, z: f64) f64 {
    var seen: [8]f64 = undefined;
    var count: usize = 0;
    var nearby = b.kernel.index.near(x, z, 40);
    while (nearby.next()) |e| {
        if (e.kind() != @as(u32, @intFromFloat(a.kind)) or e.flags & sp.DEAD != 0) continue;
        const o = b.kernel.stockRow(e.row());
        if (o.band == a.band or o.band == 0 or an.hyp(o.anchor_x - x, o.anchor_z - z) >= 20 or
            std.mem.findScalar(f64, seen[0..count], o.band) != null) continue;
        seen[count] = o.band;
        count += 1;
        if (count == seen.len) break;
    }
    return -3 * @as(f64, @floatFromInt(count));
}

fn newBand(next: *u32) !f64 {
    const n = @max(next.*, 1);
    next.* = try std.math.add(u32, n, 1);
    return @floatFromInt(n);
}

fn join(b: *Batch, a: *an.Stock, other: *const an.Stock) void {
    const before = memory.livestock(a);
    a.band = other.band;
    memory.share(b, before, memory.livestock(other));
    a.anchor_x = other.anchor_x;
    a.anchor_z = other.anchor_z;
    a.put(SF.SF_ANCHOR, true);
}

const Axis = struct {
    b: *const Batch,
    x: f64,
    z: f64,

    fn left(self: Axis, i: u16, j: u16) bool {
        const a = self.b.kernel.stockRow(i);
        const b = self.b.kernel.stockRow(j);
        const p = a.x * self.x + a.z * self.z;
        const q = b.x * self.x + b.z * self.z;
        return if (p == q) a.number < b.number else p > q;
    }
};

pub const Bands = struct {
    groups: std.AutoHashMapUnmanaged(Key, Group) = .empty,
    // Slots are bounded by the stock table's 8,192-row maximum. A full
    // group may exceed the usual split threshold after simultaneous litters.
    links: std.ArrayList(u16) = .empty,
    order: std.ArrayList(u16) = .empty,

    pub fn deinit(self: *Bands, allocator: std.mem.Allocator) void {
        self.groups.deinit(allocator);
        self.links.deinit(allocator);
        self.order.deinit(allocator);
    }

    fn append(self: *Bands, a: *an.Stock, row: u16) void {
        const entry = self.groups.getOrPutAssumeCapacity(key(a));
        const g = entry.value_ptr;
        if (!entry.found_existing) {
            g.* = .{ .first = row, .last = row, .count = 1 };
        } else {
            self.links.items[g.last] = row;
            g.last = row;
            g.count += 1;
        }
        self.links.items[row] = row;
    }

    fn neighbor(self: *Bands, k: *an.Animals, a: *const an.Stock, count: u16, range: f64) ?*an.Stock {
        var closest: ?*an.Stock = null;
        var best = range * range;
        var nearby = k.index.near(a.x, a.z, range);
        while (nearby.next()) |other| {
            if (other.kind() != @as(u32, @intFromFloat(a.kind)) or other.flags & sp.DEAD != 0) continue;
            const o = k.stockRow(other.row());
            if (o.band == 0 or o.band == a.band or o.region != a.region or o.has(SF.SF_DEAD | SF.SF_GONE)) continue;
            const dx = o.x - a.x;
            const dy = o.y - a.y;
            const dz = o.z - a.z;
            const dist = dx * dx + dy * dy + dz * dz;
            if (dist >= best) continue;
            const g = self.groups.get(key(o)) orelse continue;
            if (g.count + count > limit(a)) continue;
            best = dist;
            closest = o;
            if (best == 0) break;
        }
        return closest;
    }

    pub fn gather(self: *Bands, b: *Batch, next: *u32) !void {
        const k = b.kernel;
        const m = &park.world.get().map;
        m.settle();
        self.groups.clearRetainingCapacity();
        try self.groups.ensureTotalCapacity(alloc, @intCast(k.stock.used));
        try self.links.resize(alloc, k.stock.slots);
        for (k.s_live, 0..) |live, i| {
            if (live == 0) continue;
            const a = k.stockRow(i);
            if (a.has(SF.SF_DEAD | SF.SF_GONE)) continue;
            const c = m.cellOf(a.x, a.z);
            a.region = @floatFromInt(m.regionAt(c.x, c.z));
            if (a.region < 0) continue;
            if (!a.has(SF.SF_ANCHOR)) {
                a.anchor_x = a.x;
                a.anchor_z = a.z;
                a.put(SF.SF_ANCHOR, true);
            }
            if (!(a.band > 0 and a.band < std.math.maxInt(u32) and a.band == @trunc(a.band))) {
                a.band = 0;
                continue;
            }
            next.* = @max(next.*, key(a).band + 1);
            self.append(a, @intCast(i));
        }
        if (k.env.reserve) try self.divide(b, next);
        // All old bands count before a feeder or new founder looks for a
        // vacancy, even when it reused an earlier hole in the table.
        for (k.s_live, 0..) |live, i| {
            if (live == 0) continue;
            const a = k.stockRow(i);
            if (a.band != 0 or a.region < 0 or a.has(SF.SF_DEAD | SF.SF_GONE)) continue;
            if (self.neighbor(k, a, 1, 32)) |o| join(b, a, o) else a.band = try newBand(next);
            self.append(a, @intCast(i));
        }
        // Visit each first member in slot order. Hash iteration would change
        // the destination of simultaneous merges across save and restore.
        for (k.s_live, 0..) |live, i| {
            if (live == 0) continue;
            const a = k.stockRow(i);
            if (a.region < 0 or a.has(SF.SF_DEAD | SF.SF_GONE)) continue;
            const g = self.groups.getPtr(key(a)) orelse continue;
            if (g.first != i) continue;
            if (g.count >= limit(a)) {
                try self.part(b, g.*, next);
            } else if (g.count < 4) {
                const o = self.neighbor(k, a, g.count, search) orelse continue;
                var row = g.first;
                for (0..g.count) |_| {
                    const member = k.stockRow(row);
                    const following = self.links.items[row];
                    join(b, member, o);
                    self.append(member, row);
                    row = following;
                }
                g.count = 0;
            }
        }
    }

    /// Those cut off from most of their herd, by a new channel or on an islet,
    /// become a herd of their own, as dinosaurs do (`breeding.assign`). With
    /// one memory for both sides the few would call off the others' journeys.
    fn divide(self: *Bands, b: *Batch, next: *u32) !void {
        const k = b.kernel;
        for (k.s_live, 0..) |live, i| {
            if (live == 0) continue;
            const a = k.stockRow(i);
            if (a.region < 0 or !(a.band > 0) or a.has(SF.SF_DEAD | SF.SF_GONE)) continue;
            const own = key(a);
            const g = self.groups.get(own) orelse continue;
            if (g.first != i or !self.fewer(own, g)) continue;
            _ = self.groups.remove(own);
            const band = try newBand(next);
            const before = memory.livestock(a);
            memory.share(b, before, if (before) |w| .{ .species = w.species, .band = @intFromFloat(band) } else null);
            var row = g.first;
            for (0..g.count) |_| {
                const member = k.stockRow(row);
                const following = self.links.items[row];
                member.band = band;
                member.anchor_x = member.x;
                member.anchor_z = member.z;
                self.append(member, row);
                row = following;
            }
        }
    }

    /// Whether more of the band live in some other region.
    fn fewer(self: *const Bands, own: Key, g: Group) bool {
        var it = self.groups.iterator();
        while (it.next()) |e| {
            const o = e.key_ptr;
            if (o.kind != own.kind or o.band != own.band or o.region == own.region) continue;
            if (e.value_ptr.count > g.count or (e.value_ptr.count == g.count and e.value_ptr.first < g.first)) return true;
        }
        return false;
    }

    fn part(self: *Bands, b: *Batch, g: Group, next: *u32) !void {
        const k = b.kernel;
        try self.order.resize(alloc, g.count);
        const rows = self.order.items;
        var center = Point{ .x = 0, .z = 0 };
        var cy: f64 = 0;
        var id = g.first;
        for (rows) |*row| {
            row.* = id;
            const a = k.stockRow(id);
            center.x += a.x;
            center.z += a.z;
            cy += a.y;
            id = self.links.items[id];
        }
        const n: f64 = @floatFromInt(rows.len);
        center.x /= n;
        center.z /= n;
        cy /= n;
        var axis = Axis{ .b = b, .x = 0, .z = 0 };
        var far: f64 = -1;
        for (rows) |row| {
            const a = k.stockRow(row);
            const dx = a.x - center.x;
            const dy = a.y - cy;
            const dz = a.z - center.z;
            const dist = dx * dx + dy * dy + dz * dz;
            if (dist <= far) continue;
            far = dist;
            axis.x = dx;
            axis.z = dz;
        }
        const world = park.world.get();
        const old = key(k.stockRow(g.first));
        var rng = park.rng.at(world.seed, old.band, world.tick, 0x70617274);
        const len = an.hyp(axis.x, axis.z);
        if (len > 0.1) {
            axis.x /= len;
            axis.z /= len;
        } else {
            const angle = rng.range(0, std.math.tau);
            axis.x = @sin(angle);
            axis.z = @cos(angle);
        }
        std.mem.sort(u16, rows, axis, Axis.left);
        const band = try newBand(next);
        const before = memory.livestock(k.stockRow(g.first));
        // First, so that the half that leaves keeps the old home too.
        memory.share(b, before, if (before) |w| .{ .species = w.species, .band = @intFromFloat(band) } else null);
        for (rows[0 .. rows.len / 2]) |row| k.stockRow(row).band = band;
        var lead: ?*an.Stock = null;
        for (rows) |row| {
            const a = k.stockRow(row);
            if (a.mother >= 0 and a.growth < 1) {
                if (k.stockAt(@intFromFloat(a.mother))) |mother| {
                    if (!mother.has(SF.SF_DEAD) and mother.kind == a.kind and mother.region == a.region and
                        (mother.band == band or mother.band == @as(f64, @floatFromInt(old.band)))) a.band = mother.band;
                }
            }
            if (a.band != band) continue;
            if (lead == null or a.age > lead.?.age or (a.age == lead.?.age and a.number < lead.?.number)) lead = a;
        }
        const elder = lead orelse return;
        const ground = freshGround(axis, center, elder, &rng);
        for (rows) |row| {
            const a = k.stockRow(row);
            if (a.band != band) continue;
            a.anchor_x = ground.x;
            a.anchor_z = ground.z;
        }
    }
};

fn freshGround(axis: Axis, center: Point, lead: *an.Stock, rng: *park.rng.Rng) Point {
    for ([_]f64{ 5, 3.5, 2 }) |reach| {
        const x = center.x + spread(lead) * reach * axis.x;
        const z = center.z + spread(lead) * reach * axis.z;
        const ground = @import("stock_day.zig").fresh(axis.b, lead, x, z, 4, rng, false) orelse continue;
        return .{ .x = ground.x, .z = ground.z };
    }
    return .{ .x = lead.x, .z = lead.z };
}
