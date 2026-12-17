//! Mirrors SurvivalHud: compass with off-screen pointers, clock below
//! the menu, status at lower left and the goals on the ground map.
const std = @import("std");
const park = @import("park");
const Canvas = @import("hud.zig").Canvas;
const scenario = @import("../../game/missions/scenario.zig");
const play = @import("../../game/missions/mission.zig");
const Simulation = @import("../../game/simulation/simulation.zig").Simulation;
const pi = std.math.pi;
const Text = []const u8;
const prefs = @import("../management/preferences.zig");
const print = std.fmt.bufPrint;
const dark = 0x202c26;
const warm = 0xffffec;
const gold = 0xf4c764;
const sage = 0xbdd7cc;
const orange = 0xf49069;
const signal = 0x90ef9d;
const flag = 0xff6451;
fn color(id: scenario.Id) u32 {
    return switch (id) {
        .stray => signal,
        .summit => flag,
        else => gold,
    };
}
fn f(n: anytype) f32 {
    return @floatFromInt(n);
}
fn f32of(v: f64) f32 {
    return @floatCast(v);
}
fn heading(s: *const Simulation) f64 {
    return if (s.scenario.playingAnimal()) s.scenario.input.yaw else s.owner.yaw;
}
fn caption(buf: []u8, unit: prefs.Distance, st: *const scenario.State, d: play.Body, mark: play.Mark, where: enum { clock, compass }) !Text {
    // The CLI marker's meters are already rounded. Use the actual positions
    // here so switching to feet or yards does not round the signal twice.
    const flat = std.math.hypot(mark.x - d.x, mark.z - d.z);
    const meters = if (where == .clock and st.id == .rex) std.math.hypot(flat, mark.y - d.y) else flat;
    const collar = st.id == .stray and st.phase != .waiting;
    const step: u16 = if (mark.approximate) 50 else if (collar) 5 else 1;
    var tmp: [36]u8 = undefined;
    const far = prefs.steppedDistance(&tmp, meters, unit, step);
    if (where == .clock and st.id == .summit) return print(buf, "{s} to the flag", .{far});
    return print(buf, "{s} {s}{s}", .{ mark.label, if (mark.approximate) @as(Text, "about ") else "", far });
}

fn clock(c: Canvas, s: *const Simulation, d: play.Body, target: ?play.Mark) !void {
    var buf: [128]u8 = undefined;
    const st = &s.scenario;
    const w: f32 = if (c.width < 800) 184 else 212;
    try c.plate(10, 10, w, 44);
    try c.button(16, 16, 60, 32, "Menu", .menu, false);
    try c.centered(78, 25, w - 75, st.definition().title, 12, dark);
    const best = c.ui.mission_best;
    const deadline = st.rules().deadline;
    try c.box(10, 60, w, if (best > 0 or deadline != 0) 69 else 50, 4, dark);
    try c.centered(10, 64, w, scenario.timeText(&buf, st.elapsed), 23, warm);
    const show_distance = st.id == .summit or st.id == .rex or (st.id == .stray and st.phase == .find);
    const line = if (show_distance and target != null)
        try caption(&buf, c.ui.settings.dist_unit, st, d, target.?, .clock)
    else
        scenario.line(s, &buf);
    try c.centered(10, 92, w, line, 12, sage);
    if (deadline != 0) {
        var b: [40]u8 = undefined;
        const remaining = @as(u64, deadline) * @import("../../integration/clock.zig").HZ -| st.elapsed;
        try c.centered(10, 109, w, try print(&buf, "Time left   {s}", .{scenario.timeText(&b, remaining)}), 11, gold);
    } else if (best > 0) {
        var b: [40]u8 = undefined;
        try c.centered(10, 109, w, try print(&buf, "Best   {s}", .{scenario.timeText(&b, best)}), 11, gold);
    }
}
fn compass(c: Canvas, s: *const Simulation, d: play.Body, target: ?play.Mark) !void {
    if (c.width < 520) return;
    const wide = std.math.clamp(c.width - 480, 160, 420);
    const mid = @max(c.width / 2, 202 + wide / 2);
    const x = mid - wide / 2;
    const span: f32 = 2 * pi / 3.0;
    const head = @mod(-f32of(heading(s)), 2 * pi);
    try c.box(x, 10, wide, 28, 3, dark);
    try c.rect(mid - 1, 8, 2, 7, gold);
    const names = [_]Text{ "N", "NE", "E", "SE", "S", "SW", "W", "NW" };
    for (0..24) |k| {
        const off = @mod(f(k) * pi / 12 - head + pi, 2 * pi) - pi;
        if (@abs(off) > span * 0.49) continue;
        const u = mid + wide * off / span;
        if (k % 3 == 0) try c.centered(u - 14, 18, 28, names[k / 3], if (k % 6 == 0) 13 else 11, if (k == 0) gold else warm) else try c.rect(u, 31, 1, 5, sage);
    }
    var buf: [160]u8 = undefined;
    const degrees: u32 = @intFromFloat(@round(head * 180 / pi));
    try c.box(x + wide + 4, 10, 42, 28, 3, dark);
    try c.centered(x + wide + 4, 18, 42, try print(&buf, "{d:0>3}", .{degrees % 360}), 12, warm);
    const mark = target orelse return;
    if (std.math.hypot(mark.x - d.x, mark.z - d.z) < 3) return;
    const a = f32of(std.math.atan2(d.x - mark.x, mark.z - d.z));
    const off = @mod(a - head + pi, 2 * pi) - pi;
    const side = @abs(off) > span / 2;
    const u = mid + wide * std.math.clamp(off / span, -0.5, 0.5);
    const rgb = color(s.scenario.id);
    if (side) {
        const dx: f32 = if (off < 0) -1 else 1;
        try c.tri(.{ u - 2 * dx, 49 }, .{ u - 11 * dx, 43 }, .{ u - 11 * dx, 55 }, rgb);
    } else {
        try c.tri(.{ u, 39 }, .{ u - 6, 48 }, .{ u + 6, 48 }, rgb);
        const left = std.math.clamp(u - 68, x, x + wide - 136);
        try c.box(left, 50, 136, 20, 3, dark);
        try c.centered(left, 54, 136, try caption(&buf, c.ui.settings.dist_unit, &s.scenario, d, mark, .compass), 11, rgb);
    }
}

fn map(c: Canvas, s: *const Simulation, d: play.Body, target: ?play.Mark) !void {
    if (c.ui.map.cells == 0) return;
    const m = &park.world.get().map;
    const side: f32 = if (c.height < 660 or c.width < 960) 160 else 208;
    const x = c.width - side - 18;
    const y = c.height - side - 18;
    const orbit = @import("../../presentation/rendering/camera.zig").Orbit{
        .distance = 0,
        .extent = f(m.n) * f32of(m.cellSize()),
        .target = .{ f32of(d.x), f32of(d.y), f32of(d.z) },
        .yaw = f32of(heading(s) + pi),
    };
    try c.plate(x - 7, y - 7, side + 14, side + 14);
    const full = @import("minimap.zig").Map{ .cells = c.ui.map.cells };
    // A collar area can be much larger than a single map dot. Do not
    // reveal Jessica under it by drawing the real dinosaur positions.
    if (s.scenario.id == .stray and s.scenario.radius > 0) {
        const terrain = struct { population: ?@import("../../game/simulation/population.zig").Population = null }{};
        try full.draw(c, x, y, side, orbit, &terrain);
    } else try full.draw(c, x, y, side, orbit, s);
    const mark = target orelse return;
    const unit = side / orbit.extent;
    const u = x + side - f32of(mark.map_x) * unit;
    const v = y + side - f32of(mark.map_z) * unit;
    const rgb = color(s.scenario.id);
    if (s.scenario.id == .summit) {
        try c.rect(u - 1, v - 15, 3, 16, dark);
        try c.tri(.{ u + 2, v - 15 }, .{ u + 13, v - 11 }, .{ u + 2, v - 7 }, rgb);
        return;
    }
    const radius = @max(6, f32of(mark.radius) * unit);
    for (0..48) |i| {
        const a = f(i) * pi / 24;
        const dx = u + radius * @sin(a);
        const dy = v + radius * @cos(a);
        if (dx < x + 2 or dx > x + side - 2 or dy < y + 2 or dy > y + side - 2) continue;
        try c.rect(dx - 1.5, dy - 1.5, 3, 3, dark);
    }
    for (0..48) |i| {
        const a = f(i) * pi / 24;
        const dx = u + radius * @sin(a);
        const dy = v + radius * @cos(a);
        if (dx < x + 2 or dx > x + side - 2 or dy < y + 2 or dy > y + side - 2) continue;
        try c.rect(dx - 0.85, dy - 0.85, 1.7, 1.7, rgb);
    }
}

fn animal(c: Canvas, s: *const Simulation, d: play.Body) !void {
    const y = c.height - 109;
    try c.box(12, y, 240, 97, 4, dark);
    try c.text(22, y + 10, if (s.scenario.id == .pig) "Feral pig" else "Tyrannosaurus", 11, gold);
    if (@import("../../presentation/animal_play.zig").current(s)) |view| {
        const status = view.status();
        if (status.len > 0) try c.centered(136, y + 10, 110, status, 11, if (view.water) 0x8fd1ef else sage);
    }
    const values = [_]f64{ d.health, 1 - d.hunger, 1 - d.thirst };
    const names = [_]Text{ "Health", "Food", "Water" };
    const colors = [_]u32{ 0xe45644, 0xf09e42, 0x53c7e8 };
    var buf: [20]u8 = undefined;
    for (names, values, colors, 0..) |name, value, rgb, i| {
        const v = std.math.clamp(f32of(value), 0, 1);
        const top = y + 34 + f(i) * 21;
        try c.text(22, top, name, 9.5, warm);
        try c.rect(76, top + 1, 130, 10, 0x101910);
        if (v > 0) try c.rect(76, top + 1, 130 * v, 10, rgb);
        try c.centered(210, top, 32, try print(&buf, "{d:.0}", .{v * 100}), 9.5, if (v < 0.16) orange else sage);
    }
}

fn prompts(c: Canvas, s: *const Simulation) !void {
    const st = &s.scenario;
    const ui = @import("../../presentation/survival.zig");
    const width = @min(c.width - 460, 410);
    if (width < 135) return;
    const x = @max(264, (c.width - width) / 2);
    const y = c.height - 68;
    const interactive = st.id == .rex and @import("../../game/dinosaurs/animal_control.zig").canCatch(s);
    const k = &c.ui.settings;
    var b: [200]u8 = undefined;
    if (st.playingAnimal()) {
        const primary = if (width < 300)
            try print(&b, "{s} {s}   {s} Eat   {s}/{s} Drink", .{ k.label(.bite), if (st.id == .pig) @as(Text, "Defend") else "Bite", k.label(.eat), k.label(.use), k.label(.sip) })
        else
            try print(&b, "Click or {s}  {s}    Hold {s}  Eat    {s}/{s}  Drink", .{ k.label(.bite), if (st.id == .pig) @as(Text, "Defend") else "Bite", k.label(.eat), k.label(.use), k.label(.sip) });
        try c.box(x, y, width, 56, 4, dark);
        try c.centered(x + 4, y + 9, width - 8, primary, 12, if (interactive) signal else warm);
        var walk: [40]u8 = undefined;
        const controls = try print(&b, "{s}{s}{s}{s}   Move   {s}   {s}   View", .{ k.label(.forward), k.label(.left), k.label(.back), k.label(.right), if (width < 270) @as(Text, "") else try print(&walk, "{s}  {s}", .{ k.label(.run), if (st.input.running) @as(Text, "Walk") else "Run" }), k.label(.view) });
        try c.centered(x + 4, y + 32, width - 8, controls, 11, sage);
    } else {
        try ui.tools(c, s);
        try ui.reticle(c, s);
        try @import("../../presentation/animal_tracks.zig").hint(c, s, c.height - 202);
        return;
    }
    const cx = c.width / 2;
    const cy = c.height / 2;
    try c.box(cx - 3, cy - 3, 6, 6, 3, dark);
    try c.box(cx - 2, cy - 2, 4, 4, 2, if (interactive) signal else warm);
}

pub fn draw(c: Canvas, s: *const Simulation) !void {
    if (!s.scenario.mission() or s.scenario.status != .running) return;
    const d = scenario.body(s) orelse return;
    const mark = scenario.marker(s);
    try clock(c, s, d, mark);
    try compass(c, s, d, mark);
    if (s.scenario.playingAnimal()) try animal(c, s, d) else try @import("../../presentation/survival.zig").status(c, s);
    try map(c, s, d, mark);
    if (c.ui.panel == .inventory and !s.scenario.playingAnimal()) return @import("../management/camp_inventory.zig").draw(c, s);
    try prompts(c, s);
}
