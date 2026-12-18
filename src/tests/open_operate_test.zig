//! Comparative visitor and finance scenarios from the 0.3.1 test parks.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const content = @import("content");
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const visits = @import("../game/visitors/visitor_records.zig");
const books = @import("../game/visitors/visitor_books.zig");
const feedback = @import("../game/visitors/visitor_feedback.zig");
const mood = @import("../game/visitors/visitor_mood.zig");
const opened = @import("../game/missions/story_comparison_test.zig").opened;
const Park = @import("../game/research/program_test.zig").Park;

test "open-operate old and detailed daily sales and guest surveys round-trip independently" {
    var p = try Park.init();
    defer p.deinit();
    try p.place("souvenir_shop");
    const s = &p.sim;
    const data = s.catalog.?.data();
    const lot = s.buildings.rows.items[0].id;
    const venue = try s.visits.venue(t.allocator, lot);
    venue.sold = 8;
    var accounts = books.State{};
    defer accounts.deinit(t.allocator);
    try accounts.items.append(t.allocator, .{ .lot = lot, .item = 1, .units = 8, .start = 7 });
    for ([_]u64{ 0, 5, 8 }) |yesterday| {
        accounts.items.items[0].yesterday = yesterday;
        var bytes = std.Io.Writer.Allocating.init(t.allocator);
        defer bytes.deinit();
        try accounts.write(&bytes.writer);
        try t.expectEqualStrings(if (yesterday == 0) "DAY1" else "DAY2", bytes.written()[0..4]);
        var reader = std.Io.Reader.fixed(bytes.written());
        var decoded = books.State{};
        defer decoded.deinit(t.allocator);
        const attempt = decoded.read(t.allocator, &reader, &.{venue.*}, &s.buildings, data, s.time.tick);
        if (yesterday == 8) {
            try t.expectError(error.InvalidVenueTotals, attempt);
            continue;
        }
        try attempt;
        try t.expectEqual(yesterday, decoded.lastSold(lot, 1));
        try t.expectEqual(1, decoded.sold(lot, 1, true));
        try t.expectEqual(8, decoded.sold(lot, 1, false));
        try t.expectEqual(0, reader.bufferedLen());
    }
    for ([_]mood.Thought{ .pricey_room, .bus_slow }) |reason| {
        var reviews = feedback.Feedback{};
        reviews.reviews[0] = .{ .rating = 0.5, .taste = .nature, .age = .adult, .tourist = false, .reach = 4, .met = false, .primary = reason, .parts = .{ .reasons = mood.flag(reason) }, .ticket = 300, .spent = 0 };
        reviews.count = 1;
        reviews.next = 1;
        reviews.report = .{ .tick = 0, .due = 1, .staff = 2, .summary = reviews.summary() };
        var bytes = std.Io.Writer.Allocating.init(t.allocator);
        defer bytes.deinit();
        try reviews.write(&bytes.writer);
        try t.expectEqualStrings(if (reason == .bus_slow) "REV2" else "REV1", bytes.written()[0..4]);
        var reader = std.Io.Reader.fixed(bytes.written());
        var decoded = feedback.Feedback{};
        defer decoded.deinit(t.allocator);
        try decoded.read(t.allocator, &reader, &.{}, s.time.tick, 1);
        try t.expectEqualDeep(reviews.report, decoded.report);
        try t.expectEqual(1, decoded.report.?.summary.said(reason));
        try t.expectEqual(0, reader.bufferedLen());
    }
}
