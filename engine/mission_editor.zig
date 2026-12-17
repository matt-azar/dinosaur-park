//! A frozen island can be edited and saved repeatedly. The animal a mission
//! is about stays separate from the incidental population, as in DevBar.
const park = @import("park");
const Simulation = @import("simulation.zig").Simulation;
const wildlife = @import("wildlife.zig");
const layout = @import("mission_layout.zig");

pub fn stock(s: *Simulation) !void {
    const st = &s.scenario;
    const count = try wildlife.stockIsland(s, .{ .avoid = &.{ st.spawn, st.goal } });
    if (count == 0) return error.AnimalLimit;
    try s.population.?.sync(&s.visitors);
}

pub fn removeStock(s: *Simulation, number: u32) !void {
    if (number == 0) return error.InvalidStockId;
    if (number == s.scenario.stock) return error.MissionAnimalRequired;
    const b = &s.population.?.herd;
    const row = wildlife.stockAt(s, number) orelse return error.InvalidStockId;
    for (b.kernel.s_live, 0..) |live, i| {
        if (live != 0 and b.kernel.stockRow(i) == row) return b.stock.remove(i);
    }
    return error.InvalidStockId;
}

pub fn clear(s: *Simulation) !void {
    const st = &s.scenario;
    const p = &s.population.?;
    const k = p.herd.kernel;
    for (k.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const h = p.registry.handle(.dinosaur, i) orelse continue;
        if (st.subject != null and st.subject.?.eql(h)) continue;
        _ = try p.remove(&s.visitors, h);
    }
    for (k.s_live, 0..) |live, i| {
        if (live == 0) continue;
        if (st.stock != 0 and k.stockRow(i).number == @as(f64, @floatFromInt(st.stock))) continue;
        try p.herd.stock.remove(i);
    }
    try p.sync(&s.visitors);
}

pub fn prepare(s: *Simulation) !void {
    const st = &s.scenario;
    const m = &park.world.get().map;
    if (!layout.site(st.spawn)) return error.FindOpenGround;
    if (st.goal >= 0 and !layout.site(st.goal)) return error.FindOpenGround;
    // With no custom herd, replay the mission's usual stocking. This is
    // automatic only for the authored objectives, never for normal reserves.
    const n = @import("stock_birth.zig").census(&s.population.?.herd);
    const hero: usize = if (st.subject != null or st.stock != 0) 1 else 0;
    if (st.id == .rex) st.runner = try layout.hide(s, st.spawn);
    if (n.dinosaurs + n.stock > hero) return;
    if (st.id.definition().stock) return stock(s);
    const region = m.regionOf(@rem(st.spawn, m.n), @divTrunc(st.spawn, m.n));
    try layout.herd(s, m.regionInfo(region) orelse return error.FindOpenGround);
    try s.population.?.sync(&s.visitors);
}
