const std = @import("std");
const t = std.testing;
const park = @import("park");
const catalog = @import("../../integration/catalog.zig");
const command = @import("../simulation/command.zig");
const sim = @import("../simulation/simulation.zig");
const capture = @import("../../saves/format.zig").Capture;
const econ = @import("economy.zig");
const book = @import("finance.zig");
const Economy = econ.Economy;
const stream = @import("../simulation/events.zig").Stream;

fn start(c: *const catalog.Catalog) ![]u8 {
    return (try @import("../../world/island.zig").create(t.allocator, c, 12345, 128)).bytes;
}

test "check borrowing, repayments, compulsory bills, overdraft and reconciliation across history rollover" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    const data = c.data();
    var e = Economy.init(data, 0);
    var events: stream = .{};
    try t.expect(!e.modified());
    try t.expectError(error.CreditLimit, e.check(.{ .category = .borrowed, .amount = 250001 }));
    try t.expectError(error.InvalidRepayment, e.check(.{ .category = .repaid, .amount = 10 }));
    const full = book.Line{ .category = .borrowed, .amount = 250000 };
    try e.check(full);
    e.record(full, &events, 0, 1);
    try t.expectEqual(500000, e.cash);
    try t.expectEqual(250000, e.debt);
    try t.expectError(error.CreditLimit, e.check(.{ .category = .borrowed, .amount = 1 }));
    try e.close(.{ .upkeep = 500001, .salaries = 250, .transport = 150, .rent = 20 }, 0, &events, 7200);
    try t.expectEqual(-2881, e.cash);
    try t.expectEqual(-500381, e.lastProfit());
    try t.expectError(error.InsufficientFunds, e.check(.{ .category = .repaid, .amount = 1 }));
    try t.expectError(error.InsufficientFunds, e.check(.{ .category = .construction, .amount = 1 }));
    try e.check(.{ .category = .construction, .amount = 0 });
    e.record(.{ .category = .tickets, .amount = 300000 }, &events, 7200, 0);
    try e.check(.{ .category = .repaid, .amount = 250000 });
    e.record(.{ .category = .repaid, .amount = 250000 }, &events, 7200, 2);
    try e.close(.{}, 100, &events, 14400);
    try t.expectEqual(300000, e.lastProfit());
    try t.expectEqual(0, e.debt);
    try t.expectEqual(47119, e.cash);
    for (3..64) |day| try e.close(.{ .upkeep = 10 }, 5, &events, day * 7200);
    try t.expectEqual(60, e.history.len);
    try t.expectEqual(4, e.history.entries[0].day);
    var out = std.Io.Writer.Allocating.init(t.allocator);
    defer out.deinit();
    try e.writeState(&out.writer);
    const now = 63 * 7200;
    const bytes = out.written();
    const again = try Economy.restore(data, now, bytes);
    try t.expectEqualSlices(book.Day, e.history.rows(), again.history.rows());
    try t.expectEqual(46509, again.cash);
    try t.expectError(error.InvalidParkBooks, Economy.restore(data, now - 1, bytes));
    bytes[0] ^= 1;
    try t.expectError(error.UnbalancedLedger, Economy.restore(data, now, bytes));
    bytes[0] ^= 1;
    bytes[8] ^= 1;
    try t.expectError(error.UnbalancedLedger, Economy.restore(data, now, bytes));
    bytes[8] ^= 1;
    try t.expectError(error.EndOfStream, Economy.restore(data, now, bytes[0 .. bytes.len - 1]));
    try out.writer.writeByte(0);
    try t.expectError(error.InvalidPriceStudy, Economy.restore(data, now, out.written()));
}

test "a declined construction, edit or duplicate sale leaves the balance and land alone" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    defer park.world.shutdown();
    const bytes = try start(&c);
    defer t.allocator.free(bytes);
    var s = try sim.Simulation.init(try capture.parse(bytes), t.allocator);
    defer s.deinit();
    const e = &s.economy.?;
    try command.load(&s, @import("content").file("examples/open.json"));
    for (0..495) |_| try s.step();
    try t.expectEqual(13000, e.today.get(.incubation));
    try t.expectEqual(54630, e.today.get(.construction));
    const h = s.population.?.registry.handle(.dinosaur, 0).?;
    const initial = e.cash;
    try s.submit(.{ .sell = h });
    try t.expectEqual(initial + 600, e.cash);
    try t.expectError(error.StaleHandle, s.submit(.{ .sell = h }));
    try t.expectEqual(initial + 600, e.cash);
    try t.expectEqual(0, e.today.profit());
    try s.submit(.{ .demolish = 7 });
    try t.expectEqual(initial + 1500, e.cash);
    try t.expectEqual(900, e.today.get(.refunds));
    const pay = book.Line{ .category = .construction, .amount = @intCast(e.cash) };
    try e.check(pay);
    e.record(pay, &s.events, s.time.tick, 0);
    const graph = s.input.graph_version;
    const next = s.buildings.next_id;
    try t.expectError(error.InsufficientFunds, s.submit(.{ .build = .{ .type = "hatchery", .x = 51, .z = 19 } }));
    try t.expectError(error.InsufficientFunds, s.submit(.{ .edit = &.{.{ .tool = .path, .x = 52, .z = 19 }} }));
    try t.expectError(error.InsufficientFunds, s.submit(.{ .relocate = .{ .id = 6, .x = 51, .z = 26 } }));
    try t.expectEqual(0, e.cash);
    try t.expectEqual(graph, s.input.graph_version);
    try t.expectEqual(next, s.buildings.next_id);
    try t.expect(!park.world.get().map.isPath(52, 19));
    try s.submit(.{ .borrow = 10000 });
    try t.expectError(error.BuildingSiteBlocked, s.submit(.{ .build = .{ .type = "hatchery", .x = 57, .z = 14 } }));
    try t.expectEqual(10000, e.cash);
    try s.submit(.{ .relocate = .{ .id = 6, .x = 51, .z = 26 } });
    try t.expectEqual(9350, e.cash);
    try s.submit(.{ .repay = 9300 });
    try t.expectEqual(700, e.debt);
    try t.expectEqual(50, e.cash);
}

test "one price schedule, refunds for interrupted incubation and a day boundary" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    defer park.world.shutdown();
    const bytes = try start(&c);
    defer t.allocator.free(bytes);
    var s = try sim.Simulation.init(try capture.parse(bytes), t.allocator);
    defer s.deinit();
    const e = &s.economy.?;
    try s.submit(.{ .price = .{ .key = "child", .value = 0.25 } });
    try s.submit(.{ .price = .{ .key = "entrance", .value = 360 } });
    try s.submit(.{ .price = .{ .key = "food_stand", .value = 17 } });
    try t.expectError(error.InvalidConcession, s.submit(.{ .price = .{ .key = "child", .value = 0.17 } }));
    try t.expectEqual(90, e.prices.ticket(.child));
    try t.expectEqual(270, e.prices.ticket(.senior));
    try command.load(&s, @import("content").file("examples/open.json"));
    for (0..494) |_| try s.step();
    try s.submit(.{ .edit = &.{.{ .tool = .remove_fence, .x = 50, .z = 30 }} });
    try s.step();
    try t.expectEqual(6000, e.today.get(.refunds));
    try t.expectEqual(6000, e.today.get(.incubation));
    try t.expectEqual(0, e.today.profit());
    try t.expectEqual(0, s.population.?.registry.count(.dinosaur));
    for (495..7200) |_| try s.step();
    try t.expectEqual(2, e.day);
    try t.expectEqual(1, e.history.len);
    try t.expectEqual(360, e.history.rows()[0].fee);
    try t.expect(e.today.empty());
    try t.expectEqual(-1820 - 500 - 150 + 240, e.lastProfit());
    try t.expectEqual(@as(i64, c.data().settings.start_money) + e.lifetime.net(), e.cash);
}

test "a pending purchase is charged at execution, never on save or restore" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    const bytes = blk: {
        defer park.world.shutdown();
        const source = try start(&c);
        defer t.allocator.free(source);
        var s = try sim.Simulation.init(try capture.parse(source), t.allocator);
        defer s.deinit();
        try s.submit(.{ .borrow = 10000 });
        try command.load(&s,
            \\[{"tick":1,"action":{"build":{"type":"hatchery","x":63,"z":7}}}]
        );
        try t.expectEqual(260000, s.economy.?.cash);
        break :blk try s.checkpoint(t.allocator);
    };
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    const input = try capture.parse(bytes);
    try t.expect(input.finance.len > 0 and input.buildings.len == 0);
    try sim.loadMap(input, t.allocator);
    var s = try sim.Simulation.init(input, t.allocator);
    defer s.deinit();
    try t.expectEqual(260000, s.economy.?.cash);
    try s.step();
    try t.expectEqual(250000, s.economy.?.cash);
    try s.step();
    try t.expectEqual(250000, s.economy.?.cash);
}

test "sandbox grants increase cash without changing operating income or adding interest" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    const data = c.data();
    const island = try start(&c);
    defer t.allocator.free(island);
    defer park.world.shutdown();
    var s = try sim.Simulation.init(try capture.parse(island), t.allocator);
    defer s.deinit();
    const ledger = &s.economy.?;
    for ([_]u32{ 10_000, 100_000, 1_000_000 }) |amount| try s.submit(.{ .grant = amount });
    try t.expectError(error.InvalidGrant, s.submit(.{ .grant = 25 }));
    try t.expectEqual(1_360_000, ledger.cash);
    try t.expectEqual(0, ledger.debt);
    try t.expectEqual(0, ledger.today.profit());
    try ledger.close(.{}, 0, &s.events, 7200);
    var out = std.Io.Writer.Allocating.init(t.allocator);
    defer out.deinit();
    try ledger.writeState(&out.writer);
    const restored = try Economy.restore(data, 7200, out.written());
    try t.expectEqual(1_110_000, restored.history.rows()[0].totals.get(.grants));
    try t.expectEqual(0, restored.lifetime.get(.interest));
    try t.expectEqual(ledger.cash, restored.cash);
}
