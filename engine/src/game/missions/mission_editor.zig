//! A frozen island can be edited and saved repeatedly. The animal a mission
//! is about stays separate from the incidental population, as in DevBar.
const park = @import("park");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const wildlife = @import("../wildlife/wildlife.zig");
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
    const n = @import("../wildlife/stock_birth.zig").census(&s.population.?.herd);
    const hero: usize = if (st.subject != null or st.stock != 0) 1 else 0;
    if (st.id == .rex) st.runner = try layout.hide(s, st.spawn);
    if (n.dinosaurs + n.stock > hero) return;
    if (st.options().stock) return stock(s);
    const region = m.regionOf(@rem(st.spawn, m.n), @divTrunc(st.spawn, m.n));
    try layout.herd(s, m.regionInfo(region) orelse return error.FindOpenGround);
    try s.population.?.sync(&s.visitors);
}

// Overlay a revised definition on a copy of the saved island. Briefing,
// equipment and marker edits preserve hand-placed animals. A new roster
// replaces the old one only in this working world until Save island.
pub fn revise(s: *Simulation, next: @import("scenarios/custom.zig").Spec) !void {
    const std = @import("std");
    const st = &s.scenario;
    const old = st.options();
    const prior = st.herd();
    st.spec = next;
    const cfg = st.options();
    const changed = old.stock != cfg.stock or !std.meta.eql(prior, st.herd());
    const replace = old.stray != cfg.stray or old.animal != cfg.animal or old.livestock != cfg.livestock;
    if (changed) try clear(s);
    if (!std.meta.eql(old.start_cell, cfg.start_cell)) {
        st.spawn = if (cfg.start_cell) |c| try layout.openCell(c) else @intCast(@import("../../world/island.zig").landingCell(st.definition().size));
        if (!replace) try @import("mission.zig").respawn(s, st.spawn);
    }
    if (replace) {
        if (st.subject) |h| {
            st.subject = null;
            _ = try s.population.?.remove(&s.visitors, h);
        }
        if (st.stock != 0) {
            const n = st.stock;
            st.stock = 0;
            try removeStock(s, n);
        }
        try layout.place(s, false);
    } else if (!std.meta.eql(old.goal_cell, cfg.goal_cell) or old.summit_least != cfg.summit_least or
        old.stray_from != cfg.stray_from or old.stray_to != cfg.stray_to)
    {
        st.goal = try layout.goal(s);
        if (st.id == .stray) try @import("mission.zig").moveSubject(s, st.goal);
    }
    if (st.id == .stray) {
        const bio = &s.population.?.herd.plans[st.subject.?.index].wild;
        bio.name = cfg.name;
        bio.name_len = @intCast(cfg.label().len);
        st.attempts = cfg.darts;
    }
    if (changed) {
        if (cfg.stock) {
            try stock(s);
        } else {
            const m = &park.world.get().map;
            const region = m.regionOf(@rem(st.spawn, m.n), @divTrunc(st.spawn, m.n));
            try layout.herd(s, m.regionInfo(region) orelse return error.FindOpenGround);
        }
    }
    if (old.hunger != cfg.hunger) {
        const k = s.population.?.herd.kernel;
        for (k.d_live, 0..) |live, i| {
            if (live == 0 or (st.subject != null and st.subject.?.index == i)) continue;
            const row = k.dinoRow(i);
            row.hunger = @max(row.hunger, cfg.hunger);
        }
    }
    try s.population.?.sync(&s.visitors);
}
