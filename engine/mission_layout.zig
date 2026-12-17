const std = @import("std");
const park = @import("park");
const Simulation = @import("simulation.zig").Simulation;
const wildlife = @import("wildlife.zig");
const hatch = @import("hatch.zig");
const Handle = @import("entities.zig").Handle;

fn founder(s: *Simulation, id: []const u8, cell: i32, male: ?bool) !Handle {
    const m = &park.world.get().map;
    return hatch.founder(&s.population.?, s.catalog.?.data(), .{ .species = id, .x = @intCast(@rem(cell, m.n)), .z = @intCast(@divTrunc(cell, m.n)) }, male);
}

pub fn install(s: *Simulation) !void {
    const st = &s.scenario;
    const def = st.id.definition();
    const m = &park.world.get().map;
    const x = @rem(st.spawn, m.n);
    const z = @divTrunc(st.spawn, m.n);
    const p = m.cellCenter(x, z);
    const land = m.regionInfo(m.regionOf(x, z)) orelse return error.FindOpenGround;
    if (st.id == .pig) st.stock = try @import("stock_birth.zig").grown(&s.population.?.herd, park.spatial.PIG, @intCast(x), @intCast(z));
    if (st.id == .rex) st.subject = try founder(s, "tyrannosaurus", st.spawn, true);
    if (st.id == .stray) {
        var best: f64 = std.math.inf(f64);
        var spot: i32 = -1;
        for (land.fresh) |i| {
            const c = m.cellCenter(@rem(i, m.n), @divTrunc(i, m.n));
            const value = @abs(std.math.hypot(c.x - p.x, c.z - p.z) - 215);
            if (value < best and m.treeAt(@rem(i, m.n), @divTrunc(i, m.n)) == 0) {
                best = value;
                spot = i;
            }
        }
        if (spot < 0) return error.NoFreshWater;
        st.subject = try founder(s, "quetzalcoatlus", spot, false);
    }
    if (def.stock) _ = try wildlife.stockIsland(s, .{ .avoid = if (st.goal >= 0) &.{ st.spawn, st.goal } else &.{st.spawn} });
    var rng = park.rng.at(def.seed, 0, 0, 0x6d697373696f6e);
    for (def.herd) |entry| for (0..entry.count) |_| {
        for (0..1000) |_| {
            const i = land.cells[rng.below(land.cells.len)];
            const c = m.cellCenter(@rem(i, m.n), @divTrunc(i, m.n));
            if (std.math.hypot(c.x - p.x, c.z - p.z) < 30) continue;
            _ = founder(s, entry.species, i, null) catch continue;
            break;
        } else return error.NoHerdSite;
    };
    if (st.id == .rex) {
        const c = m.cellCenter(@divTrunc(m.n, 2), @divTrunc(m.n, 2));
        st.runner = .{ .x = c.x, .z = c.z };
    }
    try s.population.?.sync(&s.visitors);
}
