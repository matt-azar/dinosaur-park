//! Reproduce a busy day with the same admissions, guest routes and visitor
//! needs used by an ordinary open park. Only the starting layout is authored.
//! See docs/perf/standalone.md for generation and verification.
const std = @import("std");
const park = @import("park");
const sim = @import("../game/simulation/simulation.zig");
const Simulation = sim.Simulation;
const Catalog = @import("../integration/catalog.zig").Catalog;
const records = @import("../game/buildings/building_records.zig");
const site = @import("../game/buildings/building_site.zig");
const construction = @import("../game/buildings/construction.zig");
const Draft = @import("../world/edit.zig").Draft;
const Text = []const u8;
const island = @import("../world/island.zig");
const reserve = @import("../game/survival/reserve.zig");
const print = std.debug.print;

const Layout = struct {
    s: *Simulation,
    d: *Draft,
    lots: records.Table = .{},

    fn lot(self: *Layout, name: Text, x: u16, z: u16, turn: u8) !void {
        const data = self.s.catalog.?.data();
        const kind = try records.typeIndex(data, name);
        const where = records.Site{ .x = x, .z = z, .rotation = turn };
        errdefer print("Failed {s} at {d},{d}\n", .{ name, x, z });
        try site.place(&self.d.grid, &data.buildings[kind], where);
        _ = try self.lots.add(self.s.allocator, data, kind, where, 0);
    }
    fn avenue(self: *Layout, x: u16, z: u16, w: u16, h: u16) !void {
        try self.d.paint(.{ .tool = .path, .x = x, .z = z, .width = w, .depth = h });
    }
};

const Group = struct { name: Text, count: u16 };
const pens = [_][]const Group{
    &.{ .{ .name = "edmontosaurus", .count = 6 }, .{ .name = "thescelosaurus", .count = 7 }, .{ .name = "triceratops", .count = 5 } },
    &.{.{ .name = "deinonychus", .count = 6 }},
    &.{ .{ .name = "brachiosaurus", .count = 4 }, .{ .name = "stegosaurus", .count = 6 }, .{ .name = "ankylosaurus", .count = 4 } },
    &.{.{ .name = "allosaurus", .count = 3 }},
    &.{.{ .name = "spinosaurus", .count = 2 }},
    &.{.{ .name = "deinosuchus", .count = 3 }},
    &.{.{ .name = "quetzalcoatlus", .count = 4 }},
    &.{.{ .name = "tyrannosaurus", .count = 2 }},
};

fn layout(s: *Simulation) !void {
    var draft = try Draft.init(s);
    defer draft.deinit();
    // A two-gate entrance plaza and a grid of 25 planted paddocks. The
    // ordinary construction clock completes these lots and opens the park.
    var plan = Layout{ .s = s, .d = &draft };
    defer plan.lots.deinit(s.allocator);
    try draft.paint(.{ .tool = .clear, .x = 14, .z = 5, .width = 162, .depth = 169 });
    try draft.paint(.{ .tool = .level, .x = 14, .z = 5, .width = 162, .depth = 169, .amount = 2 });
    try plan.avenue(17, 12, 155, 3);
    try plan.lot("entrance", 62, 6, 0);
    try plan.lot("entrance", 126, 6, 0);
    try plan.lot("park_hq", 91, 9, 0);
    for (0..5) |i| {
        const x: u16 = 18 + 32 * @as(u16, @intCast(i));
        const z: u16 = 21 + 31 * @as(u16, @intCast(i));
        for ([_]u16{ x - 1, x + 25 }) |cx| try plan.avenue(cx, 15, 1, 155);
        for ([_]u16{ z - 1, z + 24 }) |cz| try plan.avenue(17, cz, 155, 1);
        try plan.lot("guest_office", x + 1, 18, 0);
        try plan.lot("souvenir_shop", x + 6, 18, 0);
        try plan.lot("fossil_museum", x + 11, 17, 0);
        try plan.lot("cleaning_hut", x + 17, 18, 0);
        try plan.lot("first_aid", x + 21, 18, 0);
    }
    for (0..25) |i| {
        const x: u16 = 18 + 32 * @as(u16, @intCast(i % 5));
        const z: u16 = 21 + 31 * @as(u16, @intCast(i / 5));
        try draft.paint(.{ .tool = .level, .x = x + 3, .z = z + 13, .width = 8, .depth = 6, .amount = -1 });
        for ([_]u16{ z, z + 24 }) |cz| try draft.paint(.{ .tool = .high_fence, .x = x, .z = cz, .length = 25, .axis = .x });
        for ([_]u16{ x, x + 25 }) |cx| try draft.paint(.{ .tool = .high_fence, .x = cx, .z = z, .length = 24, .axis = .z });
        for ([_]u16{ x + 1, x + 7, x + 14, x + 20 }) |cx| {
            try draft.paint(.{ .tool = .tree, .x = cx, .z = z + 1, .width = 3, .depth = 3 });
            try draft.paint(.{ .tool = .tree, .x = cx, .z = z + 20, .width = 3, .depth = 3 });
        }
        const herb = pens[i % pens.len].len > 1;
        try plan.lot(if (herb) "herbivore_feeder" else "carnivore_feeder", x + 17, z + 15, 0);
        try plan.lot("restaurant", x + 1, z + 25, 2);
        try plan.lot("drinks_stand", x + 5, z + 25, 2);
        try plan.lot("viewing_tower", x + 8, z + 25, 2);
        try plan.lot("restroom", x + 12, z + 25, 2);
        try plan.lot("garden", x + 16, z + 25, 2);
        try plan.lot(if (i % 2 == 0) "picnic_area" else "food_stand", x + 19, z + 25, 2);
        try plan.lot("viewing_platform", x + 22, z + 25, 2);
    }
    try construction.commit(s, &draft, &plan.lots);
    construction.refreshStock(s);
    const p = &s.population.?;
    for (0..25) |i| {
        const x: u16 = 18 + 32 * @as(u16, @intCast(i % 5));
        const z: u16 = 21 + 31 * @as(u16, @intCast(i / 5));
        var n: u16 = 0;
        for (pens[i % pens.len]) |group| for (0..group.count) |_| {
            const handle = try @import("../game/dinosaurs/hatch.zig").spawn(p, s.catalog.?.data(), .{ .species = group.name, .x = x + 3 + (n % 7) * 3, .z = z + 5 + n / 7 * 3 });
            // Match the grown residents in the exercise starting layouts.
            const d = p.herd.kernel.dinoRow(handle.index);
            d.age = d.grow;
            d.growth = 1;
            d.shown = 1;
            p.herd.plans[handle.index].growth.resize(d);
            n += 1;
        };
    }
    try p.sync(&s.visitors);
    try s.ops.fences.refresh(s);
}

fn prepare(s: *Simulation) !void {
    try layout(s);
    while (s.visits.count() < 1000 and s.time.tick < 7200) {
        try s.step();
        if (s.time.tick % 1200 == 0) {
            const demand = @import("../game/visitors/visitor_people.zig").report(s);
            print("BUILD tick={d} guests={d} displayed={d} cap={d} rate={d:.2} admissions={d} exits={d}\n", .{ s.time.tick, s.visits.count(), demand.displayed, demand.cap, demand.rate, s.visits.stats.admissions, s.visits.stats.departures });
        }
    }
    // Never cut a party in half to reach exactly 1,000. The pinned seed
    // reaches that mark naturally. Keep a failed setup out of the report.
    if (s.visits.count() < 1000 or !s.buildings.open) return error.TooFewGuests;
    const stats = s.visits.stats;
    if (stats.tickets == 0 or stats.views == 0 or stats.services == 0) return error.InactiveGuests;
    print("ACTIVITY parties={d} admissions={d} exits={d} purchases={d} services={d} views={d}\n", .{
        s.visits.parties.items.len, stats.admissions, stats.departures, stats.purchases, stats.services, stats.views,
    });
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 3) return error.InvalidArguments;
    const full = std.mem.eql(u8, args[1], "reserve");
    if (!full and !std.mem.eql(u8, args[1], "park")) return error.InvalidArguments;
    const a = init.gpa;
    defer park.world.shutdown();
    var catalog = try Catalog.defaults(a);
    defer catalog.deinit();
    const land = try island.start(a, &catalog, 12345, 192, if (full) .reserve else .sandbox, if (full) .full else .normal);
    defer a.free(land.bytes);
    var s = try Simulation.init(try @import("../saves/format.zig").Capture.parse(land.bytes), a);
    defer s.deinit();
    if (!full) try prepare(&s);
    const census = reserve.census(&s);
    if (full and census.herbivores + census.carnivores + census.livestock != 1500) return error.IncompleteReserve;
    print("FIXTURE {s} tick={d} guests={d} tickets={d} dinosaurs={d} livestock={d} eggs={d}\n", .{ args[1], s.time.tick, s.visits.count(), s.visits.stats.tickets, census.herbivores + census.carnivores, census.livestock, census.eggs });
    try s.saveTo(a, init.io, args[2]);
}
