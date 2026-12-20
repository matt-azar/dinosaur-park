//! Printed park map on the left wall panel of the bus shelter: the park's
//! ground, water, paths, roads, buildings and fences, with the bus lines,
//! the buses where they are now and a "you are here" pin on top. North is
//! at the top and east to the right on every wall, as on the minimap.
const std = @import("std");
const world = @import("park");
const cells = world.map;
const geo = @import("rendering/mesh.zig");
const View = @import("rendering/bounds.zig").View;
const Frame = @import("../game/buildings/decks.zig").Frame;
const Entry = @import("../game/buildings/building_records.zig").Entry;
const Simulation = @import("../game/simulation/simulation.zig").Simulation;
const P = @Vector(2, f32);
const ink = 0x123c3c;
const paper = 0xfff1cb;
const red = 0xe33321;
const colors = [_]u32{ 0x007f78, 0x3655a2, 0xc56913, 0x813f79, 0x487822 };

// The map's own printed colors, lighter than the minimap so lines read on it.
const sea = 0x93c7cf;
const grass = 0xb4cc86;
const upland = 0xd6ccb0;
const woods = 0x8daf77;
const sand = 0xf0e4bb;
const path_ink = 0xfffaee;
const road_ink = 0x8b8f96;
const track_ink = 0x8a6a4c;
const roof = 0xd28d58;
const fence_ink = 0x4b5845;

/// Half the paper the map is printed on, in board units.
const area = P{ 0.6, 0.37 };
/// Board.at squeezes x by this much, so the map stretches x to keep its
/// cells square on the wall.
const squeeze = 0.96;
/// Cells of open ground kept around the park.
const margin = 6;
const cols_most = 80;
const rows_most = 56;

/// A stop's center in map space: cells, x to the east (-X), y to the north (+Z).
fn position(s: *const Simulation, id: u32) P {
    const lot = s.buildings.get(id).?;
    const w, const d = lot.size(s.catalog.?.data());
    return north(@as(f32, @floatFromInt(lot.site.x)) + @as(f32, @floatFromInt(w)) / 2, @as(f32, @floatFromInt(lot.site.z)) + @as(f32, @floatFromInt(d)) / 2);
}

fn north(x: f32, z: f32) P {
    return .{ -x, z };
}

/// Where the map space lands on the board.
const Chart = struct {
    center: P,
    scale: f32,

    /// Fit `min`..`max` (map space) to the paper with square cells.
    fn fit(min: P, max: P) Chart {
        const span = @max(max - min, P{ 1, 1 });
        const scale = @min(2 * area[0] * squeeze / span[0], 2 * area[1] / span[1]);
        return .{ .center = (min + max) * @as(P, @splat(0.5)), .scale = scale };
    }

    fn project(c: Chart, p: P) P {
        return (p - c.center) * P{ c.scale / squeeze, c.scale };
    }

    /// The map-space box the paper shows.
    fn shown(c: Chart) [2]P {
        const half = area / P{ c.scale / squeeze, c.scale };
        return .{ c.center - half, c.center + half };
    }
};

const Rect = struct { center: P, half: P, color: u32 };

/// The printed ground, worked out again only when the map or the stops change.
const Print = struct {
    key: [7]i64 = @splat(std.math.minInt(i64)),
    chart: Chart = .{ .center = .{ 0, 0 }, .scale = 1 },
    rects: [cols_most * rows_most]Rect = undefined,
    len: usize = 0,
};
var sheet: Print = .{};

fn kind(m: *const cells.Map, x: i64, z: i64) u8 {
    if (!m.inBounds(x, z)) return 0;
    const i = m.index(x, z);
    const f = m.flags[i];
    if (f & cells.BUILT != 0) return 1;
    if (f & cells.ROAD != 0) return 2;
    if (f & cells.PATH != 0 or m.bridge[i] != 0) return 3;
    if (m.fence_h[i] != 0 or m.fence_v[i + @as(usize, @intCast(z))] != 0) return 4;
    if (f & cells.TRACK != 0) return 5;
    if (f & cells.WATER != 0) return 0;
    if (m.tree[i] != 0) return 6;
    return 7;
}

/// The color of one block of the printed map, from every cell in it.
fn block(m: *const cells.Map, x0: i64, z0: i64, x1: i64, z1: i64) u32 {
    var count: [8]u32 = @splat(0);
    var z = z0;
    while (z < z1) : (z += 1) {
        var x = x0;
        while (x < x1) : (x += 1) count[kind(m, x, z)] += 1;
    }
    const total: u32 = @intCast(@max(1, (x1 - x0) * (z1 - z0)));
    if (count[1] * 3 >= total) return roof;
    if (count[2] * 4 >= total) return road_ink;
    if (count[3] * 4 >= total) return path_ink;
    if (count[4] > 0) return fence_ink;
    if (count[5] * 4 >= total) return track_ink;
    if (count[0] * 2 > total) return sea;
    if (count[6] * 2 >= total) return woods;
    const cx = @divFloor(x0 + x1, 2);
    const cz = @divFloor(z0 + z1, 2);
    if (!m.inBounds(cx, cz)) return sea;
    const h = m.cellHeight(cx, cz) - m.water_level;
    if (h < 0.5) return sand;
    return if (h > 14) upland else grass;
}

fn paint(s: *const Simulation, m: *const cells.Map) void {
    var min = P{ std.math.inf(f32), std.math.inf(f32) };
    var max = -min;
    for (s.network.stops) |stop| {
        const p = position(s, stop.id);
        min = @min(min, p);
        max = @max(max, p);
    }
    var lo: [2]i64 = .{ m.n, m.n };
    var hi: [2]i64 = .{ -1, -1 };
    if (m.flags.len > 0) {
        var z: i64 = 0;
        while (z < m.n) : (z += 1) {
            var x: i64 = 0;
            while (x < m.n) : (x += 1) {
                const k = kind(m, x, z);
                if (k < 1 or k > 5) continue;
                lo = .{ @min(lo[0], x), @min(lo[1], z) };
                hi = .{ @max(hi[0], x + 1), @max(hi[1], z + 1) };
            }
        }
    }
    if (hi[0] >= 0) {
        min = @min(min, north(@floatFromInt(hi[0]), @floatFromInt(lo[1])));
        max = @max(max, north(@floatFromInt(lo[0]), @floatFromInt(hi[1])));
    }
    if (!(min[0] <= max[0])) {
        sheet.len = 0;
        sheet.chart = Chart.fit(.{ -1, -1 }, .{ 1, 1 });
        return;
    }
    const pad: P = @splat(margin);
    sheet.chart = Chart.fit(min - pad, max + pad);
    sheet.len = 0;
    if (m.flags.len == 0) return;

    // Blocks of whole cells: as many as the paper can show crisply.
    const box = sheet.chart.shown();
    const span = box[1] - box[0];
    const side: i64 = @max(1, @as(i64, @intFromFloat(@ceil(@max((span[0] + 1) / (cols_most - 1), (span[1] + 1) / (rows_most - 1))))));
    // Map space x is -cell x: the paper's west edge is the largest cell x.
    const west: i64 = @intFromFloat(@ceil(-box[0][0]));
    const south: i64 = @intFromFloat(@floor(box[0][1]));
    const cols: usize = @intCast(@min(cols_most, @divFloor(@as(i64, @intFromFloat(@ceil(span[0]))) + 1 + side - 1, side)));
    const rows: usize = @intCast(@min(rows_most, @divFloor(@as(i64, @intFromFloat(@ceil(span[1]))) + 1 + side - 1, side)));
    for (0..rows) |r| {
        const z0 = south + @as(i64, @intCast(r)) * side;
        var run_from: usize = 0;
        var run_color: u32 = 0;
        for (0..cols + 1) |c| {
            const color = if (c == cols) 0 else blk: {
                const x1 = west - @as(i64, @intCast(c)) * side;
                break :blk block(m, x1 - side, z0, x1, z0 + side);
            };
            if (c > 0 and color == run_color) continue;
            if (c > 0) {
                // Columns run west to east: map space x from -west upward.
                const a = north(@floatFromInt(west - @as(i64, @intCast(run_from)) * side), @floatFromInt(z0));
                const b = north(@floatFromInt(west - @as(i64, @intCast(c)) * side), @floatFromInt(z0 + side));
                const lo_p = @max(sheet.chart.project(a), -area);
                const hi_p = @min(sheet.chart.project(b), area);
                if (lo_p[0] < hi_p[0] and lo_p[1] < hi_p[1]) {
                    sheet.rects[sheet.len] = .{ .center = (lo_p + hi_p) * @as(P, @splat(0.5)), .half = (hi_p - lo_p) * @as(P, @splat(0.5)), .color = run_color };
                    sheet.len += 1;
                }
            }
            run_from = c;
            run_color = color;
        }
    }
}

fn printed(s: *const Simulation) *const Print {
    const m = &world.world.get().map;
    var stops: i64 = 0;
    for (s.network.stops) |stop| stops = stops *% 31 +% @as(i64, stop.id);
    const key = [7]i64{ m.n, m.cells_rev, m.tree_rev, m.fence_rev, m.ground_rev, stops, @intCast(@intFromPtr(m.flags.ptr)) };
    if (!std.mem.eql(i64, &key, &sheet.key)) {
        paint(s, m);
        sheet.key = key;
    }
    return &sheet;
}

const Board = struct {
    mesh: *geo.Mesh,
    frame: Frame,

    fn at(b: Board, p: P, layer: f32) geo.Vec {
        const v = b.frame.world(.{ p[0] * 0.96 - 0.79, p[1] + 1.42, -0.59 + layer * 0.003 });
        return .{ @floatCast(v[0]), @floatCast(v[1]), @floatCast(v[2]) };
    }

    fn rect(b: Board, p: P, half: P, layer: f32, color: u32) !void {
        const q = P{ half[0], -half[1] };
        try b.mesh.quad(b.at(p - half, layer), b.at(p + q, layer), b.at(p + half, layer), b.at(p - q, layer), color);
    }

    fn dot(b: Board, p: P, r: f32, layer: f32, color: u32) !void {
        const ring = [_]P{ .{ 1, 0 }, .{ 0.707, 0.707 }, .{ 0, 1 }, .{ -0.707, 0.707 }, .{ -1, 0 }, .{ -0.707, -0.707 }, .{ 0, -1 }, .{ 0.707, -0.707 } };
        for (ring, 0..) |v, i| try b.mesh.tri(b.at(p, layer), b.at(p + v * @as(P, @splat(r)), layer), b.at(p + ring[(i + 1) % ring.len] * @as(P, @splat(r)), layer), color);
    }

    fn link(b: Board, a: P, z: P, color: u32, directed: bool) !void {
        const d = z - a;
        const len = @sqrt(@reduce(.Add, d * d));
        if (len == 0) return;
        const u = d / @as(P, @splat(len));
        const n = P{ -u[1], u[0] };
        const side = n * @as(P, @splat(0.013));
        // A pale casing keeps the line clear of the printed ground.
        const casing = n * @as(P, @splat(0.022));
        try b.mesh.quad(b.at(a - casing, 1.7), b.at(z - casing, 1.7), b.at(z + casing, 1.7), b.at(a + casing, 1.7), paper);
        try b.mesh.quad(b.at(a - side, 2), b.at(z - side, 2), b.at(z + side, 2), b.at(a + side, 2), color);
        if (directed and len > 0.21) {
            const mid = (a + z) * @as(P, @splat(0.5));
            const tip = u * @as(P, @splat(0.043));
            const wing = n * @as(P, @splat(0.044));
            try b.mesh.tri(b.at(mid - tip - wing, 3), b.at(mid + tip, 3), b.at(mid - tip + wing, 3), color);
        }
    }
};

/// A small north arrow in the paper's top-right corner.
fn northArrow(b: Board) !void {
    const at = P{ area[0] - 0.035, area[1] - 0.06 };
    try b.dot(at, 0.03, 9, paper);
    try b.mesh.tri(b.at(at + P{ -0.018, -0.022 }, 10), b.at(at + P{ 0, 0.028 }, 10), b.at(at + P{ 0, -0.01 }, 10), ink);
    try b.mesh.tri(b.at(at + P{ 0, -0.01 }, 10), b.at(at + P{ 0, 0.028 }, 10), b.at(at + P{ 0.018, -0.022 }, 10), 0x6d7d77);
}

pub fn draw(mesh: *geo.Mesh, s: *Simulation, lot: Entry, view: *const View) !void {
    const b = Board{ .mesh = mesh, .frame = Frame.init(s, lot) };
    const center = b.at(.{ 0, 0 }, 0);
    if (view.distance2(center) > 20 * 20 or !view.sees(.{ .center = center, .radius = 0.82 })) return;
    if (b.frame.local(.{ view.eye[0], view.eye[1], view.eye[2] })[2] < -0.59) return;

    // A paused save has its drivers but no derived route tables yet.
    try @import("../game/staff/staff_roster.zig").ensureRoutes(s);
    const here = position(s, lot.id);
    const map = printed(s);
    const chart = map.chart;
    try b.rect(.{ 0, 0 }, .{ 0.65, 0.42 }, 0, ink);
    try b.rect(.{ 0, 0 }, .{ 0.62, 0.39 }, 1, paper);
    for (map.rects[0..map.len]) |r| try b.rect(r.center, r.half, 1.4, r.color);
    try northArrow(b);
    for (s.network.lines, 0..) |line, i| {
        const color = colors[i % colors.len];
        for (line.stops, 0..) |id, j| {
            if (line.stops.len == 2 and j == 1) break;
            const next = line.stops[(j + 1) % line.stops.len];
            try b.link(chart.project(position(s, id)), chart.project(position(s, next)), color, line.stops.len > 2);
        }
    }
    for (s.network.stops) |stop| {
        const p = chart.project(position(s, stop.id));
        try b.dot(p, 0.043, 4, ink);
        try b.dot(p, 0.023, 5, paper);
    }
    // Follow the bus along the diagram, using its current road waypoint
    // rather than predicting arrivals from a clock while traffic is stopped.
    for (s.network.lines) |line| for (line.depots) |depot| {
        for (0..2) |slot| {
            const a = s.ops.at(depot, @intCast(slot)) orelse continue;
            const d = &a.duty;
            if (d.stop == 0 or line.index(d.stop) == null) continue;
            var bus = chart.project(position(s, d.stop));
            if (d.phase == .driving and d.next_stop != 0 and line.next(d.stop) == d.next_stop) {
                const end = chart.project(position(s, d.next_stop));
                const progress = @as(f32, @floatFromInt(d.motor.index)) / @as(f32, @floatFromInt(@max(1, a.path.cells.items.len)));
                bus += (end - bus) * @as(P, @splat(progress));
            } else if (d.phase != .calling) continue;
            try b.rect(bus, .{ 0.037, 0.042 }, 6, ink);
            try b.rect(bus, .{ 0.028, 0.033 }, 7, 0xffbc32);
            try b.rect(bus + P{ 0, 0.009 }, .{ 0.021, 0.012 }, 8, ink);
        }
    };
    // Anchor the pin's tip at this shelter even when it has no service.
    const p = chart.project(here);
    const head = p + P{ 0, 0.075 };
    try b.dot(p, 0.032, 9, paper);
    try b.dot(p, 0.019, 10, red);
    try b.mesh.tri(b.at(p, 10), b.at(head + P{ 0.05, -0.025 }, 10), b.at(head - P{ 0.05, 0.025 }, 10), red);
    try b.dot(head, 0.057, 10, red);
    try b.dot(head, 0.024, 11, paper);
}

test "the printed map keeps north up, east to the right and cells square" {
    const t = std.testing;
    // A park three times as long east-west as north-south.
    const chart = Chart.fit(north(90, 10), north(30, 30));
    const ne = chart.project(north(30, 30));
    const sw = chart.project(north(90, 10));
    try t.expect(ne[0] > 0 and ne[1] > 0 and sw[0] < 0 and sw[1] < 0);
    try t.expect(ne[0] <= area[0] + 0.001 and ne[1] <= area[1] + 0.001);
    // One cell is as wide as it is tall once Board.at squeezes x.
    const east = chart.project(north(59, 20)) - chart.project(north(60, 20));
    const up = chart.project(north(60, 21)) - chart.project(north(60, 20));
    try t.expect(east[1] == 0 and up[0] == 0);
    try t.expectApproxEqAbs(up[1], east[0] * squeeze, 0.0001);
}

test "shelter map restores live lines on a paused load without changing the park" {
    const t = std.testing;
    const fixture = @import("../game/staff/operation_test.zig");
    var park = try fixture.Park.init();
    defer park.deinit();
    const s = &park.s;
    const save = try s.checkpoint(t.allocator);
    defer t.allocator.free(save);
    try fixture.resumePark(s, save);
    const before = try s.digest(t.allocator);
    const lot = s.buildings.get(33).?;
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    const b = Board{ .mesh = &mesh, .frame = Frame.init(s, lot) };
    var view = std.mem.zeroes(View);
    view.fog_end = 100;
    view.eye = b.at(.{ 0, 0 }, 10000);
    try draw(&mesh, s, lot, &view);
    try t.expectEqual(0, mesh.vertices.items.len);
    try t.expectEqual(0, s.network.lines.len);
    view.eye = b.at(.{ 0, 0 }, 1000);
    try draw(&mesh, s, lot, &view);
    try t.expect(s.network.stop(lot.id) != null);
    try t.expectEqualDeep(before, try s.digest(t.allocator));
    for ([_]u32{ colors[0], red }) |color| {
        for (mesh.vertices.items) |v| {
            if (std.mem.eql(f32, &v.color, &geo.color(color))) break;
        } else return error.MissingMapInk;
    }

    // Reuse the same board after the last driver goes off duty.
    try s.submit(.{ .staff = .{ .role = .bus_depot, .count = 0 } });
    mesh.clear();
    try draw(&mesh, s, lot, &view);
    try t.expectEqual(0, s.network.lines.len);
    var pin = false;
    for (mesh.vertices.items) |v| {
        try t.expect(!std.mem.eql(f32, &v.color, &geo.color(colors[0])));
        if (std.mem.eql(f32, &v.color, &geo.color(red))) pin = true;
    }
    try t.expect(pin);
}
