//! Compare an uninterrupted staff shift against a fresh native world loaded
//! at the same tick. Run with tools/comparison/probe.py. No profile needed.
const std = @import("std");
const park = @import("park");
const Session = @import("src/presentation/platform/session.zig").Session;
const Simulation = @import("src/game/simulation/simulation.zig").Simulation;
const Capture = @import("src/saves/format.zig").Capture;
const Catalog = @import("src/integration/catalog.zig").Catalog;
const island = @import("src/world/island.zig");
const economy = @import("src/game/economy/economy.zig");
const hatch = @import("src/game/dinosaurs/hatch.zig");
const ops = @import("src/game/staff/operations.zig");

fn advance(s: *Simulation, ticks: u64) !void {
    for (0..ticks) |_| {
        try s.step();
        s.events.clear();
    }
}

fn setup(s: *Simulation) !void {
    try @import("src/game/simulation/command.zig").load(s, @import("content").file("examples/operations.json"));
    try advance(s, 1100);
    try s.submit(.{ .dispatch = .{ .task = .repair, .lot = 6 } });
    while (s.time.tick < 1700 and s.ops.orders.items[0].worker == null) try advance(s, 1);
    if (s.ops.orders.items[0].worker == null) return error.Unassigned;
    try s.submit(.{ .price = .{ .key = "entrance", .value = 360 } });
    try s.submit(.{ .adviser = .{ .ask = .{ .text = "How much should I charge for tickets?" } } });
    try s.submit(.{ .adviser = .{ .seen = .dave } });
    try s.submit(.{ .owner = .{ .place = .{ .x = 129, .z = 39 } } });
    try s.submit(.{ .owner = .{ .move = .{ .forward = 1, .ticks = 15 } } });
    // Introduce one loose carnivore outside its pen. The normal incident
    // tracker, press, rescue orders and staff reactions all remain live.
    const herd = &s.population.?.herd;
    const h = try hatch.spawn(&s.population.?, s.catalog.?.data(), .{ .species = "allosaurus", .x = 68, .z = 35 });
    const d = herd.kernel.dinoRow(h.index);
    const m = &park.world.get().map;
    const spot = m.cellCenter(45, 20);
    d.x = spot.x;
    d.z = spot.z;
    d.y = spot.y;
    const goat = try @import("src/game/wildlife/stock_birth.zig").grown(herd, park.spatial.GOAT, 65, 36);
    for (herd.kernel.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const a = herd.kernel.stockRow(i);
        if (a.number != @as(f64, @floatFromInt(goat))) continue;
        @import("src/game/dinosaurs/hunting.zig").perish(herd, i, a, false);
        try advance(s, 1);
        herd.stock.extra[i].meat_kg = 12.5;
        herd.stock.extra[i].dead_s = 20;
        if (!herd.plans[h.index].wild.loose or !s.ops.repairing(6) or s.owner.z == 39) return error.BadFixture;
        if (s.advisers.replies[0] == null or s.advisers.unseen(.dave) != 0) return error.Advice;
        return;
    }
    return error.MissingGoat;
}

fn sample(s: *Simulation, stage: []const u8) ![32]u8 {
    try ops.validate(s);
    var loose: usize = 0;
    for (s.visits.market.press) |maybe| {
        const news = maybe orelse continue;
        if (news.event == .loose_carnivore) loose += 1;
    }
    const b = &s.economy.?;
    const p = &s.owner;
    const hash = try s.digest(s.allocator);
    std.debug.print("SAVE {s} at {d} day {d} cash {d} fee {d} owner {d:.5},{d:.5} hunger {d:.6} thirst {d:.6} energy {d:.6} orders {d} repairs {d} loose {d} sha256 {x}\n", .{ stage, s.time.tick, b.day, b.cash, b.prices.fee, p.x, p.z, p.hunger, p.thirst, p.energy, s.ops.orders.items.len, s.ops.stats.repaired, loose, hash });
    if (s.time.tick < 1700) {
        const w = s.ops.orders.items[0].worker orelse return error.Unassigned;
        std.debug.print("WORKER {any} deadline {d}\n", .{ w, s.ops.orders.items[0].deadline });
        if (loose != 1 or b.prices.fee != 360) return error.LostReport;
        for (s.population.?.herd.stock.extra) |row| {
            if (row.meat_kg == 12.5 and row.dead_s >= 20 and row.dead_s < 20.2) {
                std.debug.print("MEAT {d} age {d:.5}\n", .{ row.meat_kg, row.dead_s });
                return hash;
            }
        }
        return error.LostMeat;
    }
    if (s.ops.stats.repaired == 0 or b.day < 2) return error.LostWork;
    return hash;
}

fn through(s: *Simulation) ![3][32]u8 {
    const start = try sample(s, "before");
    try advance(s, 1);
    const next = try sample(s, "first");
    try advance(s, economy.dayTicks(s.catalog.?.data()) - 1);
    return .{ start, next, try sample(s, "day") };
}

pub fn main(init: std.process.Init) !void {
    const a = init.gpa;
    var data = try Catalog.defaults(a);
    defer data.deinit();
    var expected: [3][32]u8 = undefined;
    const saved = blk: {
        defer park.world.shutdown();
        const initial = try island.create(a, &data, 12345, 128);
        defer a.free(initial.bytes);
        var s = try Simulation.init(try Capture.parse(initial.bytes), a);
        defer s.deinit();
        try setup(&s);
        const raw = try s.checkpoint(a);
        errdefer a.free(raw);
        expected = try through(&s);
        break :blk raw;
    };
    defer park.world.shutdown();
    var session = Session.init(a, saved) catch |err| {
        a.free(saved);
        return err;
    };
    defer session.deinit();
    const after = try through(&session.world);
    for (expected, after) |left, right| if (!std.mem.eql(u8, &left, &right)) return error.ReplayDiverged;
    std.debug.print("SAVE SNAPSHOT PASS\n", .{});
}
