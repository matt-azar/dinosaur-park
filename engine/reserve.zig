//! Scene-independent census and records for Nature Reserve.
const std = @import("std");
const park = @import("park");
const sp = park.spatial;
const an = park.animals;
const SF = an.SF;
const Simulation = @import("simulation.zig").Simulation;
const wildlife = @import("wildlife.zig");
const ceiling = @import("data/rules.zig").ceiling;
const Text = []const u8;
const Writer = std.Io.Writer;

pub const goat = 256;
pub const pig = 257;
pub const kinds = 258;

pub const Species = struct {
    males: u16 = 0,
    females: u16 = 0,
    eggs: u16 = 0,
    herds: u16 = 0,
    pub fn living(self: Species) u16 {
        return self.males + self.females;
    }
};

pub const Census = struct {
    animals: [kinds]Species = @splat(.{}),
    herbivores: u16 = 0,
    carnivores: u16 = 0,
    livestock: u16 = 0,
    eggs: u16 = 0,
    fresh: bool = false,

    pub fn used(c: *const Census) usize {
        return @as(usize, c.herbivores) + c.carnivores + c.livestock + c.eggs;
    }
    pub fn room(c: *const Census) usize {
        return ceiling -| c.used();
    }
};

// A reserve has at most 1,500 residents. Avoid per-frame heap allocation
// for transient herd keys. Stock bands are local to their land region.
const Seen = struct {
    const count = 4096;
    const Key = struct { species: u16, region: i32, band: i32 };
    keys: [count]?Key = @splat(null),
    fn mark(self: *Seen, kind: usize, region: i32, band: i32) bool {
        const entry = Key{ .species = @intCast(kind), .region = region, .band = band };
        const mix: u32 = @as(u32, @bitCast(band)) *% 2654435761 +% @as(u32, @bitCast(region)) *% 2246822519 +% @as(u32, entry.species) *% 63;
        var i: usize = mix % count;
        for (0..count) |_| {
            if (self.keys[i]) |other| {
                if (std.meta.eql(entry, other)) return false;
            } else {
                self.keys[i] = entry;
                return true;
            }
            i = (i + 1) % count;
        }
        return false;
    }
};

pub fn census(s: *const Simulation) Census {
    var c: Census = .{};
    if (s.population == null) return c;
    const b = &s.population.?.herd;
    const m = &park.world.get().map;
    m.settle();
    for (0..m.regionCount()) |r| {
        const info = m.regionInfo(@intCast(r)) orelse continue;
        if (info.fresh.len > 0) {
            c.fresh = true;
            break;
        }
    }
    var seen: Seen = .{};
    const k = b.kernel;
    for (k.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = k.dinoRow(i);
        if (d.has(sp.DEAD | sp.GONE)) continue;
        const w = &b.plans[i].wild;
        const row = &c.animals[w.species];
        if (d.has(sp.MALE)) row.males += 1 else row.females += 1;
        if (d.has(sp.CARNIVORE)) c.carnivores += 1 else c.herbivores += 1;
        if (w.band != 0 and seen.mark(w.species, -1, @bitCast(w.band))) row.herds += 1;
    }
    for (k.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const a = k.stockRow(i);
        if (a.has(SF.SF_DEAD | SF.SF_GONE)) continue;
        const kind: usize = if (a.kind == sp.GOAT) goat else pig;
        const row = &c.animals[kind];
        if (a.has(SF.SF_MALE)) row.males += 1 else row.females += 1;
        c.livestock += 1;
        if (seen.mark(kind, @intFromFloat(a.region), @intFromFloat(std.math.clamp(a.band, -1, std.math.maxInt(i32))))) row.herds += 1;
    }
    for (b.ecology.nests.items) |nest| {
        c.animals[nest.species].eggs += nest.count;
        c.eggs += nest.count;
    }
    return c;
}

pub fn name(s: *const Simulation, i: usize) Text {
    return switch (i) {
        goat => "Goats",
        pig => "Pigs",
        else => s.catalog.?.data().species[i].name,
    };
}
pub fn key(s: *const Simulation, i: usize) Text {
    return switch (i) {
        goat => "goat",
        pig => "pig",
        else => s.catalog.?.data().species[i].id,
    };
}
pub fn index(species: usize, i: usize) usize {
    return if (i < species) i else goat + (i - species);
}

pub fn inspect(s: *const Simulation, out: *Writer) !void {
    if (!s.isReserve() or s.catalog == null or s.population == null) return error.ReserveRequired;
    const c = census(s);
    const defs = s.catalog.?.data().species;
    try out.print("reserve herbivores {d} carnivores {d} livestock {d} eggs {d} room {d} fresh {} dark {}\n", .{ c.herbivores, c.carnivores, c.livestock, c.eggs, c.room(), c.fresh, wildlife.dark(s) });
    for (0..defs.len + 2) |n| {
        const i = index(defs.len, n);
        const a = c.animals[i];
        try out.print("species {s} males {d} females {d} eggs {d} herds {d}\n", .{ key(s, i), a.males, a.females, a.eggs, a.herds });
    }
}
