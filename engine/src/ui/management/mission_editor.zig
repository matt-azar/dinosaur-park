//! The developer bar reuses normal park and reserve tools. File writes,
//! returning to title and launching a playtest belong to the scene host.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../../game/simulation/simulation.zig").Simulation;
const layout = @import("../../game/missions/mission_layout.zig");
const Orbit = @import("../../presentation/rendering/camera.zig").Orbit;
const hud = @import("../hud/hud.zig");
const dev = @import("development.zig");
const print = std.fmt.bufPrint;
pub const Action = enum { spawn, goal, save, save_play, exit, stock, remove, clear };
pub const Effect = enum { done, save, save_play, exit };

fn point(s: *const Simulation, orbit: Orbit) ?i32 {
    const m = &park.world.get().map;
    const p = &s.owner;
    const aim = if (p.active()) m.cellOf(p.x, p.z) else m.cellOf(orbit.target[0], orbit.target[2]);
    var radius: i32 = 0;
    while (radius <= 12) : (radius += 1) {
        var z = -radius;
        while (z <= radius) : (z += 1) {
            var x = -radius;
            while (x <= radius) : (x += 1) {
                if (@max(@abs(x), @abs(z)) != radius) continue;
                if (!m.inBounds(aim.x + x, aim.z + z)) continue;
                const cell: i32 = @intCast(m.index(aim.x + x, aim.z + z));
                if (layout.site(cell)) return cell;
            }
        }
    }
    return null;
}

pub fn click(ui: *hud.Ui, s: *Simulation, orbit: Orbit, a: Action) !Effect {
    const st = &s.scenario;
    if (st.id == .none or st.status != .editing) return error.ScenarioEditorRequired;
    switch (a) {
        .save => return .save,
        .save_play => return .save_play,
        .exit => return .exit,
        .spawn, .goal => {
            const cell = point(s, orbit) orelse return error.FindOpenGround;
            try s.submit(.{ .scenario = if (a == .spawn) .{ .spawn = cell } else .{ .goal = cell } });
            var b: [96]u8 = undefined;
            const n = park.world.get().map.n;
            ui.message(try print(&b, "{s} set to cell {d}, {d}. Save the island to keep this change.", .{ if (a == .spawn) "Start" else "Goal", @abs(@rem(cell, n)), @abs(@divTrunc(cell, n)) }));
        },
        .stock => {
            try s.submit(.{ .scenario = .stock });
            ui.message("Animals released. Save the island to keep them.");
        },
        .remove => {
            if (ui.range.tracking) |n| {
                try s.submit(.{ .scenario = .{ .remove_stock = n } });
                ui.range.tracking = null;
            } else {
                const i = orbit.follow orelse return error.SelectAnAnimal;
                const h = s.population.?.registry.handle(.dinosaur, i) orelse return error.SelectAnAnimal;
                if (h.generation != orbit.generation) return error.SelectAnAnimal;
                try s.submit(.{ .remove = h });
            }
            ui.message("Animal removed. Save the island to keep the change.");
        },
        .clear => {
            try s.submit(.{ .scenario = .clear });
            ui.range.tracking = null;
            ui.message("Herd cleared. Leave it empty to start with the usual herds.");
        },
    }
    return .done;
}

pub fn draw(c: hud.Canvas, s: *const Simulation, orbit: Orbit) !void {
    const st = &s.scenario;
    if (st.id == .none or st.status != .editing or c.ui.panel != .none) return;
    const has_goal = st.id == .stray or st.id == .summit;
    const mission = st.mission();
    const width: f32 = if (mission) 782 else 548;
    const dock: f32 = if (c.ui.settings.labels) 170 else 68;
    const w = @max(270, @min(width, c.width - dock - 18));
    const x = @max(dock, (c.width - w) * 0.5);
    const k = w / width;
    const y: f32 = 64;
    const h: f32 = if (mission) 104 else 44;
    var b: [140]u8 = undefined;
    try c.plate(x, y, w, h);
    _ = c.area(x, y, w, h, .block);
    try c.centered(x + 6, y + 16, 191 * k, try print(&b, "Editing  {s}", .{st.definition().title}), 12, dev.teal);
    var at = x + 205 * k;
    if (mission) {
        try c.button(at, y + 7, 104 * k, 30, "Start here", .{ .editor = .spawn }, false);
        if (has_goal) try c.button(at + 110 * k, y + 7, 116 * k, 30, if (st.id == .stray) "Stray here" else "Goal here", .{ .editor = .goal }, false);
        at += 234 * k;
    }
    try c.button(at, y + 7, 99 * k, 30, "Save island", .{ .editor = .save }, false);
    try c.button(at + 105 * k, y + 7, 111 * k, 30, "Save and play", .{ .editor = .save_play }, true);
    try c.button(at + 222 * k, y + 7, 112 * k, 30, "Developer tools", .{ .editor = .exit }, false);
    if (!mission) return;
    const n = @import("../../game/wildlife/stock_birth.zig").census(&s.population.?.herd);
    try c.centered(x + 5, y + 54, 267 * k, try print(&b, "{d} dinosaurs, {d} goats and pigs", .{ n.dinosaurs, n.stock }), 12, dev.teal);
    try c.button(x + 282 * k, y + 44, 151 * k, 30, "Stock the island", .{ .editor = .stock }, false);
    try c.button(x + 439 * k, y + 44, 168 * k, 30, "Remove selected", .{ .editor = .remove }, false);
    try c.button(x + 613 * k, y + 44, 160 * k, 30, "Clear animals", .{ .editor = .clear }, false);
    const cell = point(s, orbit);
    const m = &park.world.get().map;
    var goal_buffer: [42]u8 = undefined;
    const goal = if (has_goal) try print(&goal_buffer, "       {s}   {d}, {d}", .{
        if (st.id == .stray) @as([]const u8, "Stray") else "Flag", @abs(@rem(st.goal, m.n)), @abs(@divTrunc(st.goal, m.n)),
    }) else "";
    const text = if (cell) |i| try print(&b, "View center   {d}, {d}       Start   {d}, {d}{s}       Center the view to choose a new spot.", .{
        @abs(@rem(i, m.n)), @abs(@divTrunc(i, m.n)), @abs(@rem(st.spawn, m.n)), @abs(@divTrunc(st.spawn, m.n)), goal,
    }) else "Center the view on dry ground.";
    try c.centered(x + 6, y + 83, w - 12, text, 11, dev.ink);
}
