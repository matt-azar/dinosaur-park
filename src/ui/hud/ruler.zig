//! Ground compass and elevation labels. The measure is horizontal distance
//! independent of the camera and of how much the ground slopes.
const std = @import("std");
const park = @import("park");
const prefs = @import("../management/preferences.zig");
const geo = @import("../../presentation/rendering/mesh.zig");
const Canvas = @import("hud.zig").Canvas;
const Orbit = @import("../../presentation/rendering/camera.zig").Orbit;
const Camera = @import("../../presentation/rendering/types.zig").Camera;
const Point = @Vector(2, f32);
const Vec = geo.Vec;
const ink = 0x213830;
const paper = 0xfff1d6;
const red = 0xb44730;
const print = std.fmt.bufPrint;
const points = [_][]const u8{ "north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west" };
const compass = [_][]const u8{ "N", "NE", "E", "SE", "S", "SW", "W", "NW" };

fn screen(c: Canvas, cam: Camera, v: Vec) ?Point {
    var p: [4]f32 = undefined;
    for (&p, 0..) |*cpt, i| cpt.* = cam.mvp[i] * v[0] + cam.mvp[i + 4] * v[1] + cam.mvp[i + 8] * v[2] + cam.mvp[i + 12];
    if (p[3] < 0.001 or p[2] < 0 or p[2] > p[3]) return null;
    return .{ (1 + p[0] / p[3]) * 0.5 * c.width, (1 - p[1] / p[3]) * 0.5 * c.height };
}

fn line(c: Canvas, a: Point, b: Point, width: f32, color: u32) !void {
    const v = b - a;
    const d = std.math.hypot(v[0], v[1]);
    if (d < 0.0001) return;
    const n = Point{ -v[1], v[0] } * @as(Point, @splat(0.5 * width / d));
    try c.quad(a - n, b - n, b + n, a + n, color);
}

const directions = @import("../../presentation/rendering/directions.zig");
const selection_arc = directions.circle(24, .divide_last);
const measure_arc = directions.circle(72, .divide_last);
const ticks = directions.circle(16, .divide_last);

fn round(center: Vec, r: f32, dir: directions.Sample) Vec {
    return geo.add(center, .{ -r * dir.sin, 0.3, r * dir.cos });
}

// Match Main._update_ring. Project the 24 gold segments onto the HUD so
// a selected animal stays identifiable in tall grass and behind a rail.
fn selected(c: Canvas, orbit: Orbit, at: Vec, radius: f32) !void {
    const cam = orbit.camera(c.width / c.height);
    const center = geo.add(at, .{ 0, -0.1, 0 });
    const first = c.mesh.vertices.items.len;
    defer c.opacity(first, 0.9);
    var prev: ?[2]Point = null;
    for (selection_arc) |dir| {
        const p = screen(c, cam, round(center, radius, dir)) orelse return;
        const inner = screen(c, cam, round(center, radius * 0.88, dir)) orelse return;
        // Keep the original proportions from above. At close range the
        // rim of a sauropod's circle would cover its legs and neck.
        const delta = inner - p;
        const span = std.math.hypot(delta[0], delta[1]);
        const q = if (span > 4) p + delta * @as(Point, @splat(4 / span)) else inner;
        if (prev) |last| try c.quad(last[0], p, q, last[1], 0xffe64d);
        prev = .{ p, q };
    }
}

pub fn selection(c: Canvas, orbit: Orbit, w: *@import("../../game/simulation/simulation.zig").Simulation, info: @import("hud.zig").Info) !void {
    if (info.editing != null or w.catalog == null) return;
    const m = &park.world.get().map;
    const cell: f32 = @floatCast(m.cellSize());
    const data = w.catalog.?.data();
    const ui = c.ui;
    if (ui.panel == .inspection) {
        var x: f32 = undefined;
        var z: f32 = undefined;
        var radius: f32 = 1.6;
        if (ui.inspected) |id| {
            const lot = w.buildings.get(id) orelse return;
            const dims = lot.size(data);
            x = cell * (@as(f32, @floatFromInt(lot.site.x)) + 0.5 * @as(f32, @floatFromInt(dims[0])));
            z = cell * (@as(f32, @floatFromInt(lot.site.z)) + 0.5 * @as(f32, @floatFromInt(dims[1])));
            radius = cell * 0.75 * @as(f32, @floatFromInt(@max(dims[0], dims[1])));
        } else if (ui.inspected_fence) |id| {
            const edge = @import("../../world/edit_fence.zig").Edge.decode(id);
            x = cell * (@as(f32, @floatFromInt(edge.x)) + if (edge.axis == .x) @as(f32, 0.5) else 0);
            z = cell * (@as(f32, @floatFromInt(edge.z)) + if (edge.axis == .z) @as(f32, 0.5) else 0);
        } else return;
        return selected(c, orbit, .{ x, @floatCast(m.groundY(x, z)), z }, radius);
    }
    if (ui.panel != .none) return;
    if (info.roster) |r| {
        if (r.on_map) if (r.worker) |worker| if (!worker.parked) {
            if (worker.position) |pos| try selected(c, orbit, pos, if (worker.vehicle) 2.6 else 1);
        };
    } else if (info.visitors) |report| {
        if (report.guest) |guest| if (guest.visible and ui.guests.page != .list) return selected(c, orbit, guest.position, 1);
    } else if (orbit.follow) |i| {
        const herd = &w.population.?.herd;
        const d = herd.kernel.dinoRow(i);
        const g = herd.plans[i].growth;
        const sp = herd.plans[i].wild.species;
        const bulk = if (sp < data.species.len) @max(1, data.species[sp].bulk) else 1;
        const radius = @max(1.5, 3.2 * g.scale * (0.4 + 0.6 * d.growth) * g.build * bulk);
        const pos = @import("../../presentation/residents.zig").dinosaurPosition(d, g.body[3], w.time.alpha());
        try selected(c, orbit, pos, @floatCast(radius));
    } else if (ui.range.tracking) |n| {
        const pos = @import("../../presentation/livestock.zig").position(w, n) orelse return;
        try selected(c, orbit, pos, 1);
    }
}

fn ring(c: Canvas, cam: Camera, v: Vec) !void {
    const delta = geo.sub(v, cam.eye);
    const r = std.math.clamp(@sqrt(geo.dot(delta, delta)) * 0.085, 1.5, 60);
    var arc: [measure_arc.len]Point = undefined;
    for (&arc, measure_arc) |*p, dir| p.* = screen(c, cam, round(v, r, dir)) orelse return;
    for ([_]u32{ ink, paper }, [_]f32{ 3.9, 1.5 }) |color, width| {
        for (0..arc.len - 1) |i| try line(c, arc[i], arc[i + 1], width, color);
    }
    for (ticks[0 .. ticks.len - 1], 0..) |dir, i| {
        const inner = screen(c, cam, round(v, r * if (i % 2 == 0) @as(f32, 0.86) else 0.93, dir)) orelse continue;
        const outer = screen(c, cam, round(v, r, dir)) orelse continue;
        try line(c, inner, outer, 4, ink);
        try line(c, inner, outer, if (i == 0) 3 else 1.6, if (i == 0) red else paper);
        if (i % 4 == 0) {
            const pt = screen(c, cam, round(v, r * 1.18, dir)) orelse continue;
            try c.box(pt[0] - 10, pt[1] - 10, 20, 20, 9, if (i == 0) red else ink);
            try c.centered(pt[0] - 10, pt[1] - 6, 20, compass[i / 2], 13, paper);
        }
    }
}

fn elevation(c: Canvas, cam: Camera, at: Vec) !void {
    const p = screen(c, cam, at) orelse return;
    if (p[0] < -36 or p[1] < 18 or p[0] > c.width + 36 or p[1] > c.height + 32) return;
    var buf: [32]u8 = undefined;
    const meters = @max(0, @as(f64, at[1]) - park.world.get().map.water_level);
    const label = prefs.surveyLength(&buf, meters, c.ui.settings.height_unit);
    const w = @import("../font.zig").measure(label, 13, .sans) + 32;
    const x = std.math.clamp(p[0] - w / 2, 4, @max(4, c.width - w - 4));
    const y = @max(4, p[1] - 32);
    try c.box(x, y, w, 21, 7, ink);
    try c.tri(.{ x + 6, y + 15 }, .{ x + 17, y + 15 }, .{ x + 12, y + 5 }, 0xfcc161);
    try c.text(x + 21, y + 4, label, 13, paper);
}

fn bearingLabel(buf: []u8, dx: f32, dz: f32) ![]const u8 {
    // North is +Z. Use the unrounded bearing to resolve sector boundaries.
    const angle = std.math.radiansToDegrees(std.math.atan2(-dx, dz));
    const degrees = @mod(@as(i32, @intFromFloat(@round(angle))), 360);
    const sector = @mod(@as(i32, @intFromFloat(@round(angle / 45))), 8);
    return print(buf, "{d:0>3}° {s}", .{ @as(u16, @intCast(degrees)), points[@intCast(sector)] });
}

pub fn draw(c: Canvas, orbit: Orbit) !void {
    const ui = c.ui;
    const start = ui.from;
    const cam = orbit.camera(c.width / c.height);
    const w = @min(c.width - 32, 460);
    try c.plate((c.width - w) / 2, c.height - 108, w, 36);
    try c.centered((c.width - w) / 2, c.height - 96, w, if (start == null) "Right-click to start    •    ▲ Elevation above sea level    •    Esc to leave" else if (ui.to == null) "Right-click to set the end    •    Esc to clear" else "Right-click to start a new line    •    Esc to clear", 12, ink);
    const a = start orelse ui.hover_point orelse return;
    try ring(c, cam, a);
    try elevation(c, cam, a);
    if (start == null) return;
    const b = ui.to orelse ui.hover_point orelse return;
    const dx = b[0] - a[0];
    const dz = b[2] - a[2];
    const run = std.math.hypot(dx, dz);
    if (ui.to != null) if (ui.hover_point) |p| {
        if (std.math.hypot(p[0] - b[0], p[2] - b[2]) > 2) try elevation(c, cam, p);
    };
    if (run <= 0.5) return;
    if (screen(c, cam, a)) |first| if (screen(c, cam, b)) |last| {
        try line(c, first, last, 4, ink);
        try line(c, first, last, 2, 0xffdf81);
        if (@abs(first[0] - last[0]) > 70 or @abs(first[1] - last[1]) > 24) try elevation(c, cam, b);
    };
    var mid = geo.mul(geo.add(a, b), 0.5);
    const map = &park.world.get().map;
    mid[1] = @floatCast(@max(map.groundY(mid[0], mid[2]), map.waterY(mid[0], mid[2])));
    const spot = screen(c, cam, mid) orelse return;
    var distance_buf: [32]u8 = undefined;
    var bearing_buf: [32]u8 = undefined;
    const distance = prefs.surveyLength(&distance_buf, run, c.ui.settings.dist_unit);
    const bearing = try bearingLabel(&bearing_buf, dx, dz);
    const font = @import("../font.zig");
    const width = @max(112, font.measure(distance, 20, .sans) + 22, font.measure(bearing, 13, .sans) + 22);
    const x = std.math.clamp(spot[0] - width / 2, 8, @max(8, c.width - width - 8));
    const y = std.math.clamp(if (spot[1] >= 130) spot[1] - 63 else spot[1] + 12, 65, @max(65, c.height - 167));
    const clay = @import("../clay.zig");
    var lines: [2]clay.Rect = undefined;
    clay.column(.{ .x = x, .y = y + 5, .w = width, .h = 41 }, 4, &.{ 21, 0 }, &lines);
    try c.box(x, y, width, 51, 10, ink);
    try c.centered(lines[0].x, lines[0].y, lines[0].w, distance, 20, 0xffdf81);
    try c.centered(lines[1].x, lines[1].y, lines[1].w, bearing, 13, paper);
}

test "construct survey line follows Godot measuretest for bearings, elevation and distance units" {
    const t = std.testing;
    var buf: [32]u8 = undefined;
    try t.expectEqualStrings("307° north-west", try bearingLabel(&buf, 40, 30));
    try t.expectEqualStrings("000° north", try bearingLabel(&buf, 0, 10));
    try t.expectEqualStrings("090° east", try bearingLabel(&buf, -1, 0));
    try t.expectEqualStrings("180° south", try bearingLabel(&buf, 0, -1));
    try t.expectEqualStrings("023° north-east", try bearingLabel(&buf, -0.42, 1));
    try t.expectEqualStrings("000° north", try bearingLabel(&buf, 0.001, 1));
    try t.expectEqualStrings("86.4 m", prefs.surveyLength(&buf, 86.44, prefs.Distance.meters));
    try t.expectEqualStrings("1,240 m", prefs.surveyLength(&buf, 1240.2, prefs.Distance.meters));
    try t.expectEqualStrings("109 yd", prefs.surveyLength(&buf, 100, prefs.Distance.yards));
    try t.expectEqualStrings("3,281 ft", prefs.surveyLength(&buf, 1000, prefs.Distance.feet));
    try t.expectEqualStrings("328 ft", prefs.surveyLength(&buf, 100, prefs.Height.feet));
    try t.expectEqualStrings("6.6 ft", prefs.surveyLength(&buf, 2, prefs.Height.feet));
    try t.expectEqualStrings("100 m", prefs.surveyLength(&buf, 100, prefs.Height.meters));
}
