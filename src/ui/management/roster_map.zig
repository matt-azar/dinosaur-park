//! Reuse the live island map. The line follows the remaining cells of the
//! assigned path, including a relief worker's ride on a shuttle.
const std = @import("std");
const park = @import("park");
const font = @import("../font.zig");
const hud = @import("../hud/hud.zig");
const ro = @import("roster.zig");
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const rec = @import("../../game/staff/operation_records.zig");
const Point = @Vector(2, f32);
const f = ro.f;
const size: f32 = 94;

fn tile(n: i64, cell: i32) Point {
    return .{ f(n - @mod(cell, n)) - 0.5, f(n - @divTrunc(cell, n)) - 0.5 };
}
fn line(c: hud.Canvas, a: Point, b: Point) !void {
    const v = b - a;
    const len = std.math.hypot(v[0], v[1]);
    if (len < 0.05) return;
    const width = Point{ v[1], -v[0] } * @as(Point, @splat(1 / len));
    try c.quad(a + width, b + width, b - width, a - width, 0xffde78);
}

pub fn draw(c: hud.Canvas, x: f32, y: f32, s: *const Sim, a: *const rec.Actor, who: rec.Handle) !void {
    const m = &park.world.get().map;
    if (c.ui.map.cells == 0 or c.ui.map.cells != m.n) return;
    const registry = &s.population.?.registry;
    const passenger = registry.read(who) orelse return;
    const actor = if (passenger.vehicle) |h| s.ops.find(h) orelse a else a;
    const e = if (passenger.vehicle) |h| registry.read(h) orelse passenger else passenger;
    const d = &actor.duty;
    const vehicle = e.role != .commuter and d.person.kind == .vehicle;
    const path = if (e.role == .commuter) &actor.commute else &actor.path;
    const index = if (vehicle) d.motor.index else path.cursor;
    const raw = path.cells.items[@min(index, path.cells.items.len)..];
    const point = Point{ @floatCast(f(m.n) - e.x / m.cellSize()), @floatCast(f(m.n) - e.z / m.cellSize()) };
    const far = if (vehicle and d.post.role == .helicopter) actor.flight.goal else -1;
    const end = if (far >= 0) tile(m.n, far) else point;
    var lo = @min(point, end);
    var hi = @max(point, end);
    // A long island-width trip does not need thousands of overlapping
    // line segments on a small map. Always retain both endpoints.
    const stride = @max(1, raw.len / 192);
    var i: usize = 0;
    while (i < raw.len) : (i += stride) {
        const p = tile(m.n, raw[i]);
        lo = @min(lo, p);
        hi = @max(hi, p);
    }
    if (raw.len > 0) {
        const last = tile(m.n, raw[raw.len - 1]);
        lo = @min(lo, last);
        hi = @max(hi, last);
    }
    const span = @min(f(m.n), @max(26, (hi[0] - lo[0]) + 12, (hi[1] - lo[1]) + 12));
    const half = @as(Point, @splat(0.5));
    const origin = @max(@as(Point, @splat(0)), @min(@as(Point, @splat(f(m.n) - span)), (lo + hi - @as(Point, @splat(span))) * half));
    const base = Point{ x, y };
    const scale = @as(Point, @splat(size / span));
    try c.box(x - 2, y - 2, size + 4, size + 4, 3, ro.teal);
    try font.quad(c.mesh, c.width, c.height, .{ x + c.inset, y, size, size }, .{ origin[0] + 0.5, origin[1] + font.map_y + 0.5, span - 1, span - 1 }, 0xffffff);
    const from = base + (point - origin) * scale;
    var last = from;
    i = 0;
    while (i < raw.len) : (i += stride) {
        const next = base + (tile(m.n, raw[i]) - origin) * scale;
        try line(c, last, next);
        last = next;
    }
    if (far >= 0 or raw.len > 0) {
        const goal = if (far >= 0) end else tile(m.n, raw[raw.len - 1]);
        const p = base + (goal - origin) * scale;
        try line(c, last, p);
        try c.rect(p[0] - 3, p[1] - 3, 6, 6, ro.teal);
        try c.rect(p[0] - 2, p[1] - 2, 4, 4, 0xffde78);
    }
    try c.box(from[0] - 5, from[1] - 5, 10, 10, 5, ro.bone);
    try c.box(from[0] - 3, from[1] - 3, 6, 6, 3, ro.bad);
}
