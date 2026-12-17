//! The developer bar reuses normal park and reserve tools. File writes,
//! returning to title and launching a playtest belong to the scene host.
const std = @import("std");
const clay = @import("../clay.zig");
const Rect = clay.Rect;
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
    const bar = slots(c, mission, has_goal);
    const frame = bar.frame;
    var b: [140]u8 = undefined;
    try c.plate(frame.x, frame.y, frame.w, frame.h);
    try c.centered(bar.title.x, bar.title.y + (bar.title.h - 13) / 2, bar.title.w, try print(&b, "Editing  {s}", .{st.definition().title}), 13, dev.teal);
    if (mission) {
        try c.control(bar.start, "Start here", .{ .editor = .spawn }, false);
        if (has_goal) try c.control(bar.goal, if (st.id == .stray) "Stray here" else "Goal here", .{ .editor = .goal }, false);
    }
    try c.control(bar.save, "Save island", .{ .editor = .save }, false);
    try c.control(bar.play, "Save and play", .{ .editor = .save_play }, true);
    try c.control(bar.exit, "Developer tools", .{ .editor = .exit }, false);
    if (!mission) return;
    const n = @import("../../game/wildlife/stock_birth.zig").census(&s.population.?.herd);
    try c.centered(bar.tally.x, bar.tally.y + 10, bar.tally.w, try print(&b, "{d} dinosaurs, {d} goats and pigs", .{ n.dinosaurs, n.stock }), 12, dev.teal);
    try c.control(bar.stock, "Stock the island", .{ .editor = .stock }, false);
    try c.control(bar.remove, "Remove selected", .{ .editor = .remove }, false);
    try c.control(bar.clear, "Clear animals", .{ .editor = .clear }, false);
    const cell = point(s, orbit);
    const m = &park.world.get().map;
    var goal_buffer: [42]u8 = undefined;
    const goal = if (has_goal) try print(&goal_buffer, "       {s}   {d}, {d}", .{
        if (st.id == .stray) @as([]const u8, "Stray") else "Flag", @abs(@rem(st.goal, m.n)), @abs(@divTrunc(st.goal, m.n)),
    }) else "";
    const text = if (cell) |i| try print(&b, "View center   {d}, {d}       Start   {d}, {d}{s}       Center the view to choose a new spot.", .{
        @abs(@rem(i, m.n)), @abs(@divTrunc(i, m.n)), @abs(@rem(st.spawn, m.n)), @abs(@divTrunc(st.spawn, m.n)), goal,
    }) else "Center the view on dry ground.";
    try c.centered(bar.note.x, bar.note.y + 3, bar.note.w, text, 11, dev.ink);
}

const Bar = struct {
    frame: Rect,
    title: Rect,
    start: Rect = undefined,
    goal: Rect = undefined,
    save: Rect,
    play: Rect,
    exit: Rect,
    tally: Rect = undefined,
    stock: Rect = undefined,
    remove: Rect = undefined,
    clear: Rect = undefined,
    note: Rect = undefined,
};

// On a narrow view give the mission name and location tools their own
// row instead of shrinking all five action targets to fit beside them.
fn slots(c: hud.Canvas, mission: bool, has_goal: bool) Bar {
    const dock = c.besideDock().inset + 14;
    const width = @min(if (mission) @as(f32, 836) else 586, c.width - dock - 14);
    const stacked = mission and width < 750;
    const h: f32 = if (stacked) 151 else if (mission) 113 else 48;
    const frame = Rect{ .x = @max(dock, (c.width - width) * 0.5), .y = 64, .w = width, .h = h };
    var rows: [4]Rect = undefined;
    const heights = [_]f32{ 32, 32, 32, 21 };
    const top: usize = if (stacked) 0 else 1;
    const end: usize = if (mission) 4 else 2;
    clay.column(frame.inset(8, 8), 6, heights[top..end], rows[top..end]);
    var actions: [4]Rect = undefined;
    if (stacked) {
        clay.row(rows[1], 6, &.{ 0, 0, 0 }, actions[1..]);
        actions[0] = rows[0];
    } else clay.row(rows[1], 6, &.{ 0, 105, 113, 121 }, &actions);
    var bar = Bar{ .frame = frame, .title = actions[0], .save = actions[1], .play = actions[2], .exit = actions[3] };
    if (!mission) return bar;
    var locations: [3]Rect = undefined;
    const n: usize = if (has_goal) 3 else 2;
    clay.row(actions[0], 6, ([_]f32{ 0, 91, 96 })[0..n], locations[0..n]);
    bar.title = locations[0];
    bar.start = locations[1];
    if (has_goal) bar.goal = locations[2];
    var herd: [4]Rect = undefined;
    if (stacked) {
        clay.row(rows[2], 6, &.{ 0, 106, 112, 96 }, &herd);
    } else clay.row(rows[2], 6, &.{ 0, 146, 151, 139 }, &herd);
    bar.tally = herd[0];
    bar.stock = herd[1];
    bar.remove = herd[2];
    bar.clear = herd[3];
    bar.note = rows[3];
    return bar;
}

test "Clay stacks mission controls when the dock leaves less space" {
    const t = std.testing;
    var ui = hud.Ui{};
    ui.settings.labels = true;
    for ([_]f32{ 716, 1440 }) |w| {
        const c = hud.Canvas{ .ui = &ui, .mesh = undefined, .width = w, .height = 660 };
        const bar = slots(c, true, true);
        try t.expect(bar.frame.x >= c.besideDock().inset and bar.frame.x + bar.frame.w <= w);
        try t.expect((bar.goal.y < bar.save.y) == (w == 716));
        const targets = [_]Rect{ bar.start, bar.goal, bar.save, bar.play, bar.exit, bar.stock, bar.remove, bar.clear };
        for (targets, 0..) |r, i| {
            try t.expect(r.w >= 90 and r.h >= 31);
            for (targets[0..i]) |other| try t.expect(r.x >= other.x + other.w or other.x >= r.x + r.w or r.y >= other.y + other.h or other.y >= r.y + r.h);
        }
    }
}
