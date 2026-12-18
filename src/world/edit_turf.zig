//! BuildTool.grass_plan. A brush selects whole pasture patches, once each.
//! A partially paved patch still grows wherever an animal can graze.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../game/simulation/simulation.zig").Simulation;
const Pasture = park.animals.Pasture;
const Ground = park.animals.Ground;

fn worn(grass: *const Pasture, g: Ground, bx: usize, bz: usize) bool {
    const side: usize = @intCast(grass.patch);
    const n: usize = @intCast(g.n());
    for (bz * side..@min(n, (bz + 1) * side)) |z| {
        for (bx * side..@min(n, (bx + 1) * side)) |x| {
            if (g.m.flags[z * n + x] & (park.map.WATER | park.map.BUILT | park.map.PATH | park.map.ROAD | park.map.TRACK) != 0) continue;
            return grass.at(g, @intCast(x), @intCast(z)) < 0.97;
        }
    }
    return false;
}

pub const Brush = struct {
    x: u16,
    z: u16,
    width: u16 = 1,
    depth: u16 = 1,
    disc: ?@import("paint.zig").Disc = null,

    pub fn lay(self: Brush, s: *Simulation) !u64 {
        return self.brush(s, true);
    }
    pub fn quote(self: Brush, s: *Simulation) !u64 {
        return self.brush(s, false);
    }
    fn brush(self: Brush, s: *Simulation, submit: bool) !u64 {
        const economy = if (s.economy) |*book| book else return error.GeneratedParkRequired;
        const g = Ground.now();
        const n: usize = @intCast(g.n());
        const x: usize = self.x;
        const z: usize = self.z;
        if (self.width == 0 or self.depth == 0 or x + self.width > n or z + self.depth > n) return error.InvalidEditBounds;
        const grass = s.population.?.herd.kernel.grass();
        if (grass.side == 0) return error.OutOfMemory;
        const patch: usize = @intCast(grass.patch);
        const cost = if (s.isReserve()) 0 else s.catalog.?.data().settings.cost_grass;
        const budget: u64 = @intCast(@max(0, economy.cash));
        var selected: std.ArrayList(usize) = .empty;
        defer selected.deinit(s.allocator);
        var amount: u64 = 0;
        // Shipping spends per patch, in brush order, until funds run out.
        rows: for (z / patch..(z + self.depth - 1) / patch + 1) |bz| {
            for (x / patch..(x + self.width - 1) / patch + 1) |bx| {
                if (self.disc) |circle| if (!circle.touches(bx * patch, bz * patch, patch, patch)) continue;
                if (!worn(grass, g, bx, bz)) continue;
                if (amount + cost > budget) {
                    if (selected.items.len == 0) return error.InsufficientFunds;
                    break :rows;
                }
                try selected.append(s.allocator, bz * grass.side + bx);
                amount += cost;
            }
        }
        if (selected.items.len == 0) return error.NoChange;
        if (!submit) return amount;
        try economy.check(.{ .category = .construction, .amount = amount });
        for (selected.items) |i| {
            grass.left[i] = 1;
            grass.then[i] = grass.clock;
        }
        return amount;
    }
};
