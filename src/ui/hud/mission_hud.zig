//! Mirrors SurvivalHud: compass with off-screen pointers, clock below
//! the menu, status at lower left and the goals on the ground map.
const std = @import("std");
const park = @import("park");
const felt = park.animals.felt;
const clay = @import("../clay.zig");
const field = @import("camp_hud.zig");
const Rect = clay.Rect;
const Canvas = @import("hud.zig").Canvas;
const scenario = @import("../../game/missions/scenario.zig");
const play = @import("../../game/missions/mission.zig");
const played = @import("../../game/player/played_animal.zig");
const Simulation = @import("../../game/simulation/simulation.zig").Simulation;
const pi = std.math.pi;
const Text = []const u8;
const prefs = @import("../management/preferences.zig");
const print = std.fmt.bufPrint;
const dark = 0x202c26;
const warm = 0xffffec;
const gold = 0xf4c764;
const sage = 0xbdd7cc;
const signal = 0x90ef9d;
const flag = 0xff6451;
fn color(id: scenario.Id) u32 {
    return switch (id) {
        .stray => signal,
        .summit, .ridge => flag,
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
    return if (played.active(s)) played.input(s).yaw else s.owner.yaw;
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

// Keep range visible when the destination is behind the player. If the
// timer has its own objective count or countdown, use the compass instead.
fn rangeByClock(st: *const scenario.State) bool {
    return st.id == .summit or st.id == .rex or (st.id == .stray and st.phase == .find);
}

fn clockWidth(c: Canvas, st: *const scenario.State) f32 {
    // Leave room for the menu, both insets and the compass readout.
    return @min(@max(218, @ceil(c.bodyWidth(st.definition().title, 14)) + 88), @max(218, c.width - 170));
}
fn clock(c: Canvas, s: *const Simulation, d: play.Body, target: ?play.Mark) !void {
    var buf: [128]u8 = undefined;
    const st = &s.scenario;
    const best = c.ui.mission_best;
    const deadline = st.rules().deadline;
    const detail = best > 0 or deadline != 0;
    const panel = clay.anchor(c.bounds().inset(10, 10), clockWidth(c, st), if (detail) 138 else 116, .start, .start);
    var stack: [2]Rect = undefined;
    clay.column(panel, 6, &.{ 46, 0 }, &stack);
    const top = stack[0];
    try c.plate(top.x, top.y, top.w, top.h);
    var title: [2]Rect = undefined;
    clay.row(top.inset(6, 6), 5, &.{ 64, 0 }, &title);
    try c.control(title[0], "Menu", .menu, false);
    try c.centered(title[1].x, title[1].y + 10, title[1].w, st.definition().title, 14, dark);
    const box = stack[1];
    try field.plate(c, box.x, box.y, box.w, box.h);
    var rows: [3]Rect = undefined;
    const count: usize = if (detail) 3 else 2;
    clay.column(box.inset(7, 7), 4, (&[_]f32{ 27, 0, 0 })[0..count], rows[0..count]);
    try c.centered(rows[0].x, rows[0].y, rows[0].w, scenario.timeText(&buf, st.elapsed), 24, warm);
    const line = if (rangeByClock(st) and target != null)
        try caption(&buf, c.ui.settings.dist_unit, st, d, target.?, .clock)
    else
        scenario.line(s, &buf);
    try c.centered(rows[1].x, rows[1].y + 1, rows[1].w, line, 13, sage);
    if (deadline != 0) {
        var b: [40]u8 = undefined;
        const remaining = @as(u64, deadline) * @import("../../integration/clock.zig").HZ -| st.elapsed;
        try c.centered(rows[2].x, rows[2].y + 1, rows[2].w, try print(&buf, "Time left   {s}", .{scenario.timeText(&b, remaining)}), 12, gold);
    } else if (best > 0) {
        var b: [40]u8 = undefined;
        try c.centered(rows[2].x, rows[2].y + 1, rows[2].w, try print(&buf, "Best   {s}", .{scenario.timeText(&b, best)}), 12, gold);
    }
}
fn compass(c: Canvas, s: *const Simulation, d: play.Body, target: ?play.Mark) !void {
    const strip = try field.compass(c, heading(s), clockWidth(c, &s.scenario) + 20, c.width - 10) orelse return;
    const span = field.Compass.span;
    const head = strip.bearing;
    const mid = strip.mid;
    const wide = strip.width;
    const x = mid - wide / 2;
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
        if (rangeByClock(&s.scenario)) return;
        var buf: [160]u8 = undefined;
        const text = try caption(&buf, c.ui.settings.dist_unit, &s.scenario, d, mark, .compass);
        const w = @min(wide, c.bodyWidth(text, 12) + 22);
        const left = std.math.clamp(u - w / 2, x, x + wide - w);
        try field.plate(c, left, 50, w, 26);
        try c.centered(left, 57, w, text, 12, rgb);
    }
}

fn map(c: Canvas, s: *const Simulation, d: play.Body, target: ?play.Mark) !void {
    if (c.ui.map.cells == 0) return;
    const m = &park.world.get().map;
    const frame = field.missionMap(c);
    const side = frame.w - 16;
    const x = frame.x + 8;
    const y = frame.y + 8;
    const orbit = @import("../../presentation/rendering/camera.zig").Orbit{
        .distance = 0,
        .extent = f(m.n) * f32of(m.cellSize()),
        .target = .{ f32of(d.x), f32of(d.y), f32of(d.z) },
        .yaw = f32of(heading(s) + pi),
    };
    try c.plate(frame.x, frame.y, frame.w, frame.h);
    const full = @import("minimap.zig").Map{ .cells = c.ui.map.cells };
    // A collar area can be much larger than a single map dot. Do not
    // reveal Jessica under it by drawing the real dinosaur positions.
    if (s.scenario.id == .stray and s.scenario.radius > 0) {
        const terrain = struct { population: ?@import("../../game/simulation/population.zig").Population = null }{};
        try full.draw(c, x, y, side, orbit, &terrain);
    } else try full.draw(c, x, y, side, orbit, s);
    const mark = target orelse return;
    const sheet = @import("overlay_shapes.zig").Sheet.viewport(c, x, y, side, orbit.extent, @splat(0), 1);
    const p = sheet.at(f32of(mark.map_x), f32of(mark.map_z));
    const rgb = color(s.scenario.id);
    if (s.scenario.id == .summit or s.scenario.id == .ridge) return sheet.flag(p, rgb);
    try sheet.goal(p, f32of(mark.radius) * sheet.unit, rgb);
}

/// Answers to the player's call: a small arrow round the middle of the
/// view points to each animal of its kind that calls, then shrinks away.
fn answers(c: Canvas, s: *const Simulation, d: play.Body) !void {
    const calls = @import("../../game/dinosaurs/calls.zig");
    var heard: [12]calls.Voice = undefined;
    const middle = clay.anchor(c.bounds(), 0, 0, .center, .center);
    const ring = @min(c.width, c.height) * 0.3;
    for (calls.voices(s, &heard)) |v| {
        const dx = v.x - d.x;
        const dz = v.z - d.z;
        if (std.math.hypot(dx, dz) < 3) continue;
        const a = f32of(std.math.atan2(dx, dz) - played.input(s).yaw);
        // Ahead is up. The yaw turns to the left as it grows.
        const ux = -@sin(a);
        const uy = -@cos(a);
        const size = 9 * f32of(@min(1, (calls.voice_time - v.age) * 2)) * f32of(@min(1, 0.4 + v.age * 4));
        const x = middle.x + ux * ring;
        const y = middle.y + uy * ring;
        for ([_]f32{ 2.5, 0 }, [_]u32{ dark, sage }) |edge, rgb| {
            const tip = size * 1.5 + 2 * edge;
            const back = size * 0.7 + edge;
            const side = size * 0.75 + 1.3 * edge;
            try c.tri(.{ x + ux * tip, y + uy * tip }, .{ x - ux * back - uy * side, y - uy * back + ux * side }, .{ x - ux * back + uy * side, y - uy * back - ux * side }, rgb);
        }
    }
}

fn animal(c: Canvas, s: *const Simulation, d: play.Body) !void {
    try answers(c, s, d);
    const box = animalPlate(c, s, d);
    try field.plate(c, box.x, box.y, box.w, box.h);
    // Only an animal that tires has the last two. "Rest" is the owner's.
    const needs: usize = 3 + tiring(d);
    var rows: [6]Rect = undefined;
    clay.column(box.inset(10, 8), 3, ([_]f32{ 20, 0, 0, 0, 0, 0 })[0 .. needs + 1], rows[0 .. needs + 1]);
    var name: [64]u8 = undefined;
    const who = played.title(s, &name);
    var header: [2]Rect = undefined;
    clay.row(rows[0], 8, &.{ 0, statusWidth(c) }, &header);
    try c.line(header[0].x, header[0].y + 3, header[0].w, who, 12, gold);
    if (@import("../../presentation/animal_play.zig").current(s)) |view| {
        const status = view.status();
        if (status.len > 0) try c.right(header[1].x, header[1].y + 3, header[1].w, status, 12, if (view.water) 0x8fd1ef else sage);
    }
    if (played.target(s)) |t| if (t == .egg) return egg(c, s, t.egg, rows[1..4]);
    const left: played.Vigor = d.vigor orelse .{ .stamina = 0, .rest = null };
    const values = [_]f64{ d.health, 1 - felt(d.hunger), 1 - felt(d.thirst), left.stamina, left.rest orelse 0 };
    const names = [_]Text{ "Health", "Food", "Water", "Stamina", "Rest" };
    const colors = [_]u32{ 0xe45644, 0xf09e42, 0x53c7e8, 0xd9d45c, 0xa885eb };
    try field.meters(c, s, rows[1 .. needs + 1], names[0..needs], values[0..needs], colors[0..needs]);
    const interactive = @import("../../game/dinosaurs/animal_control.zig").canCatch(s);
    const point = clay.anchor(c.bounds(), 0, 0, .center, .center);
    const cx = point.x;
    const cy = point.y;
    // Third person shows the animal itself: the dot only when a bite lands.
    if (!played.first(s) and !interactive) return;
    try c.box(cx - 3, cy - 3, 6, 6, 3, dark);
    try c.box(cx - 2, cy - 2, 4, 4, 2, if (interactive) signal else warm);
}

/// An egg's plate: how long until it can hatch, then how to break out.
fn egg(c: Canvas, s: *const Simulation, nest: u32, rows: []const Rect) !void {
    const hatch = @import("../../game/player/played_egg.zig");
    var line: [96]u8 = undefined;
    if (hatch.due(s, nest)) {
        try c.text(rows[0].x, rows[0].y + 2, "Ready to hatch", 12, signal);
        var buf: [48]u8 = undefined;
        const hints = @import("key_hints.zig");
        const keys = print(&line, "{s} or click to break out", .{hints.keyText(&c.ui.settings.shortcuts, hints.move, &buf)}) catch "Move or click to break out";
        try c.text(rows[1].x, rows[1].y + 2, keys, 12, warm);
        return;
    }
    const when = @import("../../presentation/animal.zig").hatching(&line, hatch.days(s, nest));
    try c.text(rows[0].x, rows[0].y + 2, when, 12, sage);
    try c.text(rows[1].x, rows[1].y + 2, "Move or click to rock the egg", 12, warm);
}

const sense = @import("sense_card.zig").draw;

/// How many of the stamina and rest meters it has.
fn tiring(d: play.Body) usize {
    return if (d.vigor) |v| (if (v.rest == null) 1 else 2) else 0;
}
/// Room for the longest status, so the plate keeps its size as it changes.
fn statusWidth(c: Canvas) f32 {
    return @ceil(c.bodyWidth(@import("../../presentation/animal_play.zig").View.longest, 12)) + 2;
}
fn animalPlate(c: Canvas, s: *const Simulation, d: play.Body) Rect {
    var name: [64]u8 = undefined;
    const who = @ceil(c.bodyWidth(played.title(s, &name), 12)) + 2;
    return clay.anchor(c.bounds().inset(12, 12), std.math.clamp(who + statusWidth(c) + 28, 240, 340), ([_]f32{ 109, 132, 155 })[tiring(d)], .start, .end);
}

/// What the inspect key does, over the plate. Returns the room it took.
fn inspectLine(c: Canvas, s: *const Simulation, box: Rect) !f32 {
    var buf: [128]u8 = undefined;
    const ask = @import("sense_card.zig").prompt(c, s, &buf) orelse return 0;
    try c.text(box.x + 2, box.y - 18, ask, 12, warm);
    return 18;
}

/// A park or reserve takeover: the animal's plate and crosshair.
pub fn animalOnly(c: Canvas, s: *const Simulation) !void {
    const d = played.body(s) orelse return;
    try animal(c, s, d);
    const box = animalPlate(c, s, d);
    // The key that hands the player back shows only on the brief key-hint
    // card (Matt, 2026-12-21: no standing Tab line).
    var row: f32 = 18 + try inspectLine(c, s, box);
    // Shown only while it is weary, not as a standing line.
    if (d.vigor) |v| if ((v.rest orelse 1) <= 0.25 and !played.resting(s) and !played.flying(s)) {
        var line: [48]u8 = undefined;
        try c.text(box.x + 2, box.y - row, print(&line, "{s}: sleep", .{c.ui.settings.label(.sleep)}) catch "B: sleep", 12, warm);
        row += 18;
    };
    // Above every prompt a flyer on the ground can have.
    try sense(c, s, box, row);
    if (@import("../../presentation/animal_play.zig").current(s)) |view| if (view.input.action == .grip) {
        const line: Text = if (view.drags) "Hold it under until it drowns" else "Back into the water with it";
        try c.text(box.x + 2, box.y - row, line, 12, warm);
        return;
    };
    if (@import("../../presentation/animal_play.zig").current(s)) |view| if (view.input.action == .ride and !view.input.run) {
        var off: [48]u8 = undefined;
        const line = print(&off, "Click or {s}: jump off", .{c.ui.settings.label(.bite)}) catch "Click: jump off";
        try c.text(box.x + 2, box.y - row, line, 12, warm);
        return;
    };
    if (!played.canFly(s) and !played.flying(s)) return;
    var keys: [64]u8 = undefined;
    const up = c.ui.settings.label(.climb);
    const down = c.ui.settings.label(.descend);
    const fly = if (played.flying(s))
        print(&keys, "{s}: climb, {s}: descend", .{ up, down }) catch "Space: climb, C: descend"
    else
        print(&keys, "{s}: fly", .{up}) catch "Space: fly";
    try c.text(box.x + 2, box.y - row, fly, 12, warm);
    // Flying low, the attack swoops. Carrying, it lets go.
    if (played.target(s)) |held| if (held == .dinosaur and played.flying(s)) {
        const swoop = @import("../../game/player/played_swoop.zig");
        var grab: [64]u8 = undefined;
        const attack = c.ui.settings.label(.bite);
        const say: ?[]const u8 = if (swoop.carrying(s) != .none)
            print(&grab, "Click or {s}: drop {s}", .{ attack, swoop.heldName(s) }) catch "Click: drop"
        else if (swoop.canSwoop(s, held.dinosaur))
            print(&grab, "Click or {s}: swoop", .{attack}) catch "Click: swoop"
        else
            null;
        if (say) |line| {
            row += 18;
            try c.text(box.x + 2, box.y - row, line, 12, warm);
        }
    };
    // A variometer, as a glider pilot has: thermals to circle in.
    const t = played.target(s) orelse return;
    if (t != .dinosaur or !played.flying(s)) return;
    const air = @import("../../game/player/played_flight.zig").risingAir(s, t.dinosaur);
    if (@abs(air) < 0.3) return;
    var vario: [48]u8 = undefined;
    const reading = if (air > 0)
        print(&vario, "Rising air {d:.1} m/s", .{air}) catch "Rising air"
    else
        print(&vario, "Sinking air {d:.1} m/s", .{-air}) catch "Sinking air";
    try c.text(box.x + 2, box.y - row - 18, reading, 12, if (air > 0) sage else warm);
}

pub fn draw(c: Canvas, s: *const Simulation) !void {
    if (!s.scenario.mission() or s.scenario.status != .running) return;
    const d = scenario.body(s) orelse return;
    const mark = scenario.marker(s);
    try clock(c, s, d, mark);
    try compass(c, s, d, mark);
    if (c.ui.settings.minimap) try map(c, s, d, mark);
    if (s.scenario.playingAnimal()) {
        try animal(c, s, d);
        const box = animalPlate(c, s, d);
        return sense(c, s, box, try inspectLine(c, s, box));
    }
    const ui = @import("../../presentation/survival.zig");
    try ui.status(c, s);
    if (c.ui.panel == .inventory) return @import("../management/camp_inventory.zig").draw(c, s);
    try ui.tools(c, s);
    try ui.reticle(c, s);
}

test "Clay mission compass, objective and timer fit beside the menu at compact and wide sizes" {
    const t = std.testing;
    var s = Simulation{ .allocator = t.allocator, .input = undefined, .time = undefined, .visitors = undefined, .population = null, .scenery = undefined };
    s.progress.mode = .mission;
    s.scenario.id = .summit;
    const d = std.mem.zeroes(play.Body);
    const target = play.Mark{ .x = 3, .y = 0, .z = 75, .map_x = 3, .map_z = 75, .label = "Flag", .meters = 75 };
    var ui = @import("hud.zig").Ui{};
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    for ([_]f32{ 640, 800, 900, 1440 }) |width| {
        const c = Canvas{ .ui = &ui, .mesh = &mesh, .width = width, .height = 580 };
        for (scenario.list) |definition| {
            s.scenario.id = definition.id;
            try t.expect(c.bodyWidth(definition.title, 14) <= clockWidth(c, &s.scenario) - 85);
        }
        s.scenario.id = .summit;
        mesh.clear();
        ui.used = 0;
        try clock(c, &s, d, target);
        try t.expect(ui.hit(40, 31).?.action == .menu);
        const start = mesh.vertices.items.len;
        try compass(c, &s, d, target);
        try t.expect(mesh.vertices.items.len > start);
        for (mesh.vertices.items[start..]) |v| try t.expect((v.pos[0] + 1) * width / 2 >= clockWidth(c, &s.scenario) + 10);
    }
}

test "Clay mission compass keeps live human and animal markers clear of the meter panel and gear" {
    const t = std.testing;
    var data = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    for ([_]scenario.Id{ .stray, .cull, .summit, .ridge, .pig, .rex }) |id| {
        defer park.world.shutdown();
        const bytes = (try scenario.start(t.allocator, &data, id, false)).bytes;
        defer t.allocator.free(bytes);
        var s = try Simulation.init(try @import("../../saves/format.zig").Capture.parse(bytes), t.allocator);
        defer s.deinit();
        try s.submit(.{ .scenario = .begin });
        var ui = @import("hud.zig").Ui{};
        ui.map.cells = @intCast(park.world.get().map.n);
        ui.mission_best = 1538;
        const d = scenario.body(&s).?;
        const mark = scenario.marker(&s);
        try t.expectEqual(id != .pig, mark != null);
        const bearing = if (mark) |m| std.math.atan2(m.x - d.x, m.z - d.z) else 0;
        for ([_]f32{ 640, 800, 960, 1440 }) |width| {
            const c = Canvas{ .ui = &ui, .mesh = &mesh, .width = width, .height = width * 9 / 16 };
            const side: f32 = if (c.height < 660 or c.width < 960) 160 else 208;
            for ([_]f64{ 0, 2.9, -2.9 }) |turn| {
                if (s.scenario.playingAnimal()) s.scenario.input.yaw = bearing + turn else s.owner.yaw = bearing + turn;
                mesh.clear();
                ui.used = 0;
                try draw(c, &s);
                try t.expect(ui.hit(40, 31).?.action == .menu);
                var slots: usize = 0;
                for (ui.hits[0..ui.used]) |button| {
                    if (button.action != .survival or button.action.survival != .equip) continue;
                    const r = button.rect;
                    try t.expect(r.x >= 260 and r.x + r.w <= width - side - 34);
                    try t.expect(r.w >= 70 and r.y >= c.height / 2 + 20);
                    try t.expectEqual(button.action.survival.equip, ui.hit(r.x + r.w / 2, r.y + r.h / 2).?.action.survival.equip);
                    slots += 1;
                }
                if (s.scenario.playingAnimal()) try t.expectEqual(0, slots) else try t.expect(slots >= 2);
                for (mesh.vertices.items) |v| try t.expect(@abs(v.pos[0]) <= 1.001 and @abs(v.pos[1]) <= 1.001);
            }
        }
    }
}
