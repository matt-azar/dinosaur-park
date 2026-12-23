//! BuildTool.tree_plan. All stamps on a single drag use the same scatter.
//! Only eligible cells become edits, in row order, so each tree in the
//! preview has exactly one entry in the existing paid landscape command.
const std = @import("std");
const park = @import("park");
const edit = @import("../world/edit.zig");
const Simulation = @import("../game/simulation/simulation.zig").Simulation;
const Map = park.map.Map;
const density = [_]f64{ 1, 1, 0.3, 0.2, 0.14, 0.1, 0.07 };
/// Undergrowth stands closer than trees.
const low_density = [density.len]f64{ 1, 1, 0.7, 0.55, 0.45, 0.4, 0.35 };
pub const max_radius = density.len - 1;
const side = max_radius * 2 + 1;
pub const Batch = [side * side]edit.Action;
const Cell = struct { x: u16, z: u16 };

pub const Mask = std.StaticBitSet(side * side);
const Footprint = struct {
    map: *const Map,
    x0: i64,
    z0: i64,
    blocked: Mask = .empty,

    fn block(self: *Footprint, x: f64, z: f64) error{}!void {
        const c = self.map.cellOf(x, z);
        const u = c.x - self.x0;
        const v = c.z - self.z0;
        if (u >= 0 and u < side and v >= 0 and v < side) self.blocked.set(@intCast(v * side + u));
    }
};

pub const Plan = struct {
    marked: Mask = .empty,
    trees: [side * side]Cell = undefined,
    count: usize = 0,
    limited: bool = false,

    pub fn actions(p: *const Plan, brush: edit.Tool, storage: *Batch) ![]const edit.Action {
        if (p.count == 0) return if (p.limited) error.InsufficientFunds else error.NoTreeSites;
        for (p.trees[0..p.count], 0..) |c, i| storage[i] = .{ .tool = brush, .x = c.x, .z = c.z };
        return storage[0..p.count];
    }

    fn close(p: *const Plan, x: i64, z: i64, gap: i64) bool {
        for (p.trees[0..p.count]) |c| if (@abs(x - c.x) <= gap and @abs(z - c.z) <= gap) return true;
        return false;
    }
};

fn affordable(s: *const Simulation, tool: edit.Tool) usize {
    if (s.isReserve() or s.economy == null or s.catalog == null) return side * side;
    const settings = &s.catalog.?.data().settings;
    const price = switch (tool) {
        .giant_tree => settings.cost_giant_tree,
        .low_plant => settings.cost_low_plant,
        else => settings.cost_tree,
    };
    if (price == 0) return side * side;
    const cash: u64 = @intCast(@max(0, s.economy.?.cash));
    return @intCast(@min(side * side, cash / price));
}

fn reachSquared(radius: i64) i64 {
    return radius * (radius + 1);
}

/// The scatter test uses cell centers. Enclose even the far corner of
/// an eligible square, with enough room to separate the two outlines.
/// The circle keeps its size when a tree or resident blocks a site.
pub fn outlineRadius(radius: u8) f64 {
    return @sqrt(@as(f64, @floatFromInt(reachSquared(radius)))) + @sqrt(0.5) + 0.11;
}

fn keep(x: i64, z: i64, stroke: i64, share: f64) bool {
    // Terrain._hash01 with the shipping coordinate offsets. Scatter
    // never advances the park's random streams, even during a preview.
    const a = x * 29 + 7 + stroke * 131;
    const b = z * 53 + 11 + stroke * 77;
    const h = (a *% 73856093) ^ (b *% 19349663);
    const value = (h ^ (h >> 13)) *% 1274126177;
    return @as(f64, @floatFromInt(value & 0xffff)) < share * 65535;
}

pub fn plan(m: *const Map, s: *Simulation, a: edit.Action, radius: u8, stroke: u32) Plan {
    const r: i64 = radius;
    const gap: i64 = if (r == 0) 2 else 4;
    const low = a.tool == .low_plant;
    const share = if (low) low_density[radius] else density[radius];
    const x0 = @as(i64, a.x) - r;
    const z0 = @as(i64, a.z) - r;
    // Filter before spacing the giant trees so a blocked site can't
    // displace a viable one. A click still validates the entire draft.
    var footprint = Footprint{ .map = m, .x0 = x0, .z0 = z0 };
    for (s.scenery.rows) |row| if (row.kind == .rock or (low and row.kind == .low_plant)) footprint.block(row.x, row.z) catch unreachable;
    // Anyone can stand among low plants.
    if (!low) edit.visitResidents(s, true, &footprint, Footprint.block) catch unreachable;
    // As in BuildTool._paint, buy the affordable prefix of the scatter.
    // A single published edit preserves the preview order and avoids
    // rebuilding the island once for every tree.
    const budget = affordable(s, a.tool);
    var p = Plan{};
    var dz = -r;
    while (dz <= r) : (dz += 1) {
        var dx = -r;
        while (dx <= r) : (dx += 1) {
            if (dx * dx + dz * dz > reachSquared(r)) continue;
            const x = @as(i64, a.x) + dx;
            const z = @as(i64, a.z) + dz;
            if (!m.inBounds(x, z) or !keep(x, z, stroke, share)) continue;
            const slot: usize = @intCast((dz + r) * side + dx + r);
            if (footprint.blocked.isSet(slot)) continue;
            const scenery = @import("../world/edit_scenery.zig");
            if (!(if (low) scenery.openForLowPlant(m, x, z) else scenery.openForTree(m, x, z))) continue;
            if (a.tool == .giant_tree and (m.giantNear(x, z, gap) or p.close(x, z, gap))) continue;
            if (p.count == budget) {
                p.limited = true;
                return p;
            }
            p.marked.set(slot);
            p.trees[p.count] = .{ .x = @intCast(x), .z = @intCast(z) };
            p.count += 1;
        }
    }
    return p;
}
