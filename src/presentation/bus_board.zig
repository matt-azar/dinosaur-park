//! Printed stop diagram on the left wall panel of the bus shelter.
//! Draw in shelter coordinates, keeping north at the top on all four walls.
const std = @import("std");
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

fn position(s: *const Simulation, id: u32) P {
    const lot = s.buildings.get(id).?;
    const w, const d = lot.size(s.catalog.?.data());
    return .{ @floatFromInt(2 * lot.site.x + w), -@as(f32, @floatFromInt(2 * lot.site.z + d)) };
}

const Chart = struct {
    min: P,
    max: P,

    fn include(c: *Chart, p: P) void {
        c.min = @min(c.min, p);
        c.max = @max(c.max, p);
    }

    fn project(c: Chart, p: P) P {
        const span = @max(c.max - c.min, P{ 1, 1 });
        return (p - (c.min + c.max) * @as(P, @splat(0.5))) / span * P{ 1.04, 0.40 } + P{ 0, 0.04 };
    }
};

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
        const side = n * @as(P, @splat(0.016));
        try b.mesh.quad(b.at(a - side, 2), b.at(z - side, 2), b.at(z + side, 2), b.at(a + side, 2), color);
        if (directed and len > 0.21) {
            const mid = (a + z) * @as(P, @splat(0.5));
            const tip = u * @as(P, @splat(0.043));
            const wing = n * @as(P, @splat(0.044));
            try b.mesh.tri(b.at(mid - tip - wing, 3), b.at(mid + tip, 3), b.at(mid - tip + wing, 3), color);
        }
    }

    fn label(b: Board) !void {
        // Three-column stencil. Merge adjacent ink within each row.
        const letters = [_][5]u3{
            .{ 5, 5, 2, 2, 2 }, .{ 7, 5, 5, 5, 7 }, .{ 5, 5, 5, 5, 7 }, @splat(0),
            .{ 2, 5, 7, 5, 5 }, .{ 6, 5, 6, 5, 5 }, .{ 7, 4, 6, 4, 7 }, @splat(0),
            .{ 5, 5, 7, 5, 5 }, .{ 7, 4, 6, 4, 7 }, .{ 6, 5, 6, 5, 5 }, .{ 7, 4, 6, 4, 7 },
        };
        for (letters, 0..) |glyph, i| for (glyph, 0..) |row, j| {
            const p = P{ (@as(f32, @floatFromInt(i)) * 4 - 23) * 0.022, -0.326 + (@as(f32, 2) - @as(f32, @floatFromInt(j))) * 0.022 };
            if (row == 5) {
                try b.rect(p, .{ 0.011, 0.0111 }, 2, paper);
                try b.rect(p + P{ 0.044, 0 }, .{ 0.011, 0.0111 }, 2, paper);
            } else if (row != 0) {
                const width = @as(f32, @floatFromInt(@popCount(row))) * 0.011;
                try b.rect(p + P{ if (row == 2) 0.022 else width - 0.011, 0 }, .{ width, 0.0111 }, 2, paper);
            }
        };
    }
};

pub fn draw(mesh: *geo.Mesh, s: *Simulation, lot: Entry, view: *const View) !void {
    const b = Board{ .mesh = mesh, .frame = Frame.init(s, lot) };
    const center = b.at(.{ 0, 0 }, 0);
    if (view.distance2(center) > 20 * 20 or !view.sees(.{ .center = center, .radius = 0.82 })) return;
    if (b.frame.local(.{ view.eye[0], view.eye[1], view.eye[2] })[2] < -0.59) return;

    // A paused save has its drivers but no derived route tables yet.
    try @import("../game/staff/staff_roster.zig").ensureRoutes(s);
    const here = position(s, lot.id);
    var chart = Chart{ .min = here, .max = here };
    for (s.network.stops) |stop| chart.include(position(s, stop.id));
    try b.rect(.{ 0, 0 }, .{ 0.65, 0.42 }, 0, ink);
    try b.rect(.{ 0, 0.073 }, .{ 0.62, 0.317 }, 1, paper);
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
    try b.label();
}

test "diagram includes the local stop and stays centered for a single north-south route" {
    var chart = Chart{ .min = .{ 42, 8 }, .max = .{ 42, 8 } };
    try std.testing.expectEqual(P{ 0, 0.04 }, chart.project(.{ 42, 8 }));
    chart.include(.{ 42, -30 });
    const north = chart.project(.{ 42, 8 });
    const south = chart.project(.{ 42, -30 });
    try std.testing.expect(north[0] == 0 and south[0] == 0 and north[1] > south[1]);
    chart.include(.{ 90, 0 });
    try std.testing.expect(chart.project(.{ 90, 0 })[0] > chart.project(.{ 42, 8 })[0]);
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
