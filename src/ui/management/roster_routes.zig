//! Bus numbers and transfer stops come from the operating network. The
//! timetable below uses the same estimates as a family planning a journey.
const std = @import("std");
const clay = @import("../clay.zig");
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const rec = @import("../../game/staff/operation_records.zig");
const bus = @import("../../game/vehicles/bus_service.zig");
const Line = @import("../../game/vehicles/bus_map.zig").Line;
const ro = @import("roster.zig");
const people = @import("roster_people.zig");
const Body = ro.Body;
const Text = ro.Text;
const print = std.fmt.bufPrint;

fn car(b: *Body, s: *const Sim, a: *const rec.Actor, index: usize) !void {
    const d = &a.duty;
    const y = ro.row(b, 36) orelse return;
    var buf: [142]u8 = undefined;
    try ro.band(b, y, 36, index);
    var cols: [4]clay.Rect = undefined;
    clay.row(.{ .x = 7, .w = b.w - 14, .h = 30 }, 7, &.{ 0, 0, 115, 80 }, &cols);
    const tour = d.post.role == .tour;
    const name = if (tour) try print(&buf, "Safari station #{d}", .{d.post.lot}) else try print(&buf, "Depot #{d}   •   Bus {d}", .{ d.post.lot, @as(u16, d.post.slot) + 1 });
    try ro.cell(b.*, cols[0].x, y + 11, cols[0].w, name, 11.5, ro.ink);
    const status = if (d.phase == .calling)
        try print(&buf, "At stop #{d}", .{d.stop})
    else if (d.phase == .driving)
        try print(&buf, "Heading to #{d}", .{d.next_stop})
    else
        people.activity(s, a);
    try ro.cell(b.*, cols[1].x, y + 11, cols[1].w, status, 11.5, if (d.base < 0 or d.blocked_since > 0) ro.bad else ro.dim);
    try ro.cell(b.*, cols[2].x, y + 11, cols[2].w, try print(&buf, "{d} / {d} aboard", .{ d.seats, @as(u8, if (tour) 6 else 22) }), 11.5, ro.teal);
    try b.c.?.button(b.x + cols[3].x, y + 3, cols[3].w, cols[3].h, "Follow", .{ .staff = .{ .inspect = d.person } }, false);
}

fn arrival(b: *Body, s: *const Sim, route: *const Line, id: u32, i: usize) !void {
    const y = ro.row(b, 32) orelse return;
    const c = b.c.?;
    if (i > 0) try c.rect(b.x + 12, y, 3, 16, ro.teal);
    if (i + 1 < route.stops.len) try c.rect(b.x + 12, y + 16, 3, 16, ro.teal);
    try c.box(b.x + 7, y + 9, 13, 13, 6, ro.teal);
    try c.box(b.x + 10, y + 12, 7, 7, 3, if (route.hub == id) 0xf0c764 else ro.bone);
    var cols: [4]clay.Rect = undefined;
    clay.row(.{ .x = 28, .w = b.w - 34, .h = 32 }, 6, &.{ 96, 98, 118, 0 }, &cols);
    var buf: [110]u8 = undefined;
    try ro.cell(b.*, cols[0].x, y + 9, cols[0].w, try print(&buf, "Stop #{d}", .{id}), 11.5, ro.ink);
    var waiting: u32 = 0;
    var leaving: u32 = 0;
    for (s.ops.rides.items) |ride| {
        if (ride.line != route.id) continue;
        if (ride.phase == .waiting and ride.board == id) waiting += bus.groupSize(s, ride);
        if ((ride.phase == .aboard or ride.phase == .alighting) and ride.alight == id) leaving += bus.groupSize(s, ride);
    }
    try ro.cell(b.*, cols[1].x, y + 9, cols[1].w, try print(&buf, "{d} waiting", .{waiting}), 11.5, ro.dim);
    try ro.cell(b.*, cols[2].x, y + 9, cols[2].w, try print(&buf, "{d} getting off", .{leaving}), 11.5, ro.dim);
    const link = for (s.network.lines, 1..) |*other, number| {
        if (other.id != route.id and other.index(id) != null) break number;
    } else null;
    if (link) |line| {
        try ro.cell(b.*, cols[3].x, y + 9, cols[3].w, try print(&buf, "Transfer to line {d}", .{line}), 11.5, ro.teal);
    } else {
        const next = (i + 1) % route.stops.len;
        const duration = if (next == 0) route.lap - route.times[i] else route.times[next] - route.times[i];
        try ro.cell(b.*, cols[3].x, y + 9, cols[3].w, try print(&buf, "{d:.0}s to #{d}", .{ duration, route.stops[next] }), 11.5, ro.dim);
    }
}

pub fn draw(b: *Body, s: *const Sim) !void {
    const stats = s.ops.stats;
    var buf: [256]u8 = undefined;
    var walking: u32 = 0;
    var waiting: u32 = 0;
    var aboard: u32 = 0;
    var doorway: u32 = 0;
    for (s.ops.rides.items) |ride| {
        const n = bus.groupSize(s, ride);
        switch (ride.phase) {
            .walking => walking += n,
            .boarding, .alighting => doorway += n,
            .waiting => waiting += n,
            .aboard => aboard += n,
        }
    }
    try ro.heading(b, "SHUTTLE BUSES");
    try ro.note(b, try print(&buf, "{d} walking to a stop, {d} waiting, {d} at the doors and {d} aboard. Each bus has 16 seats and 6 standing places.", .{ walking, waiting, doorway, aboard }));
    // BusLines assigns public numbers in map order. Route IDs refer to depots.
    for (s.network.lines, 1..) |*route, number| {
        if (ro.row(b, 32)) |y| {
            try b.c.?.box(b.x, y, b.w, 30, 5, ro.teal);
            try ro.cell(b.*, 10, y + 8, b.w - 22, try print(&buf, "Line {d}    •    {d} stops    •    {d} {s}    •    {d:.0}s circuit    •    {d:.0}s apart", .{
                number, route.stops.len, route.buses, if (route.buses == 1) "bus" else "buses", route.lap, route.gap(),
            }), 11.5, ro.bone);
        }
        for (route.stops, 0..) |id, i| try arrival(b, s, route, id, i);
        var count: usize = 0;
        for (route.depots) |lot| {
            for (0..2) |slot| if (s.ops.at(lot, @intCast(slot))) |a| {
                try car(b, s, a, count);
                count += 1;
            };
        }
        b.y += 7;
    }
    if (s.network.lines.len == 0) try ro.note(b, "Connect a staffed depot and at least two bus stops to the same road. Each stop needs a path for passengers.");
    var offline: usize = 0;
    const data = s.catalog.?.data();
    for (s.buildings.rows.items) |lot| {
        if (lot.ready > s.time.tick) continue;
        const kind = lot.definition(data).kind;
        const reason: Text = switch (kind) {
            .bus_depot => if (s.network.line(lot.id) != null) continue else if (s.ops.at(lot.id, 0) == null) "No driver" else "No connected line",
            .bus_stop => if (s.network.stop(lot.id) != null) continue else "No stop service",
            else => continue,
        };
        if (offline == 0) try ro.heading(b, "OUT OF SERVICE");
        const index = offline;
        offline += 1;
        if (ro.row(b, 33)) |y| {
            try ro.band(b, y, 33, index);
            try ro.cell(b.*, 8, y + 10, 274, try print(&buf, "{s} #{d}", .{ lot.definition(data).name, lot.id }), 11.5, ro.ink);
            try ro.cell(b.*, 288, y + 10, b.w - 300, reason, 11.5, ro.bad);
        }
    }
    try ro.note(b, try print(&buf, "{d} boardings including {d} staff trips, {d} transfers and {d} missed connections. Times are estimates. Select a bus to see its actual route.", .{ stats.boardings, stats.bus_staff, stats.transfers, stats.missed }));
    try ro.heading(b, "SAFARI TOURS");
    var stations: usize = 0;
    for (s.buildings.rows.items) |lot| {
        if (lot.ready > s.time.tick or lot.definition(data).kind != .tour) continue;
        const index = stations;
        stations += 1;
        if (s.ops.at(lot.id, 0)) |a| {
            try car(b, s, a, index);
        } else if (ro.row(b, 36)) |y| {
            try ro.band(b, y, 36, index);
            try ro.cell(b.*, 8, y + 11, 255, try print(&buf, "Safari station #{d}", .{lot.id}), 11.5, ro.ink);
            try ro.cell(b.*, 263, y + 11, 160, "No driver", 11.5, ro.bad);
        }
        if (ro.row(b, 27)) |y| {
            var queue: u32 = 0;
            for (s.visits.parties.items) |*p| {
                if (p.phase == .queuing and p.goal.lot == lot.id) queue += p.size;
            }
            const loop = s.ops.station(lot.id);
            const status: Text = if (lot.broken or s.ops.repairing(lot.id)) "Closed for repairs" else if (loop == null) "Needs a closed track loop" else "Track connected";
            try ro.cell(b.*, 8, y + 5, b.w - 17, try print(&buf, "{s}    •    {d} waiting", .{ status, queue }), 11, if (loop == null or lot.broken) ro.bad else ro.dim);
        }
    }
    if (stations == 0) try ro.note(b, "Build a station and a continuous track loop for a safari jeep.");
    try ro.note(b, try print(&buf, "{d} tours completed with {d} guests. Across the park, {d} vehicle trips were blocked and {d} rerouted.", .{ stats.tours, stats.safari_guests, stats.blocked, stats.reroutes }));
}

test "open-operate a transfer roster displays public line numbers in both directions" {
    const t = std.testing;
    const hud = @import("../hud/hud.zig");
    const label = @import("../../tests/hud_text.zig");
    var routes = try bus.Fixture.interchange();
    defer routes.deinit();
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    var ui = hud.Ui{};
    var body = Body{ .c = .{ .ui = &ui, .mesh = &mesh, .width = 960, .height = 600 }, .w = 560, .hi = 600 };
    try draw(&body, &routes.s);
    try label.expectText(&mesh, "Line 1");
    try label.expectText(&mesh, "Line 2");
    try label.expectText(&mesh, "Transfer to line 2");
    try label.expectText(&mesh, "Transfer to line 1");
    try t.expect(!try label.has(&mesh, "Line 7"));
    try t.expect(!try label.has(&mesh, "Transfer to line 7"));
}
