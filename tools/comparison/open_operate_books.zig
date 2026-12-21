//! Read the selected inspector's business history from a real checkpoint.
const std = @import("std");
const park = @import("park");
const simulation = @import("src/game/simulation/simulation.zig");
const format = @import("src/saves/format.zig");
const books = @import("src/game/visitors/visitor_books.zig");

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 3) return error.ExpectedParkAndLot;
    const id = try std.fmt.parseInt(u32, args[2], 10);
    const bytes = try std.Io.Dir.cwd().readFileAlloc(init.io, args[1], init.gpa, .limited(format.max_bytes));
    defer init.gpa.free(bytes);
    defer park.world.shutdown();
    const capture = try format.Capture.parse(bytes);
    try simulation.loadMap(capture, init.gpa);
    try park.jobs.start(init.io, 1);
    var s = try simulation.Simulation.init(capture, init.gpa);
    defer s.deinit();
    const book = &s.economy.?;
    const data = s.catalog.?.data();
    const lot = s.buildings.get(id) orelse return error.LotNotFound;
    const venue = s.visits.receipts(id) orelse return error.NoReceipts;
    try venue.check(book.day);
    const all = venue.all();
    const bill = @import("src/game/economy/economy.zig").projected(&s);
    const cost = books.dailyCost(&s, lot, &bill);
    const running = books.upkeep(&s, lot);
    std.debug.print("BUSINESS {d} {s} tile {d},{d} price {d} changed {?d} customers {d} refused {d} taken {d} cost {d} upkeep {d}\n", .{ id, lot.definition(data).id, lot.site.x, lot.site.z, book.prices.price(data, lot.kind), book.prices.changed(data, lot.kind), all.customers, all.refused, all.income, cost, running });
    const today = venue.today();
    var totals = today;
    std.debug.print("TODAY day {d} customers {d} refused {d} taken {d}\n", .{ book.day, today.customers, today.refused, today.income });
    for (venue.days, 1..) |row, i| {
        const day = row orelse break;
        totals.customers += day.total.customers;
        totals.refused += day.total.refused;
        totals.income += day.total.income;
        std.debug.print("DAY {d} customers {d} refused {d} taken {d} cost {d} profit {d}\n", .{ book.day - i, day.total.customers, day.total.refused, day.total.income, day.cost, day.profit() });
    }
    if (totals.customers > all.customers or totals.refused > all.refused or totals.income > all.income) return error.BusinessHistoryMismatch;
    std.debug.print("BOOKS PASS\n", .{});
}
