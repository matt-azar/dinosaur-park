const std = @import("std");
const t = std.testing;
const study = @import("price_study.zig");
const Economy = @import("economy.zig").Economy;
const fixture = @import("../staff/operation_test.zig");
const HZ = @import("../../integration/clock.zig").HZ;
const typeIndex = @import("../buildings/building_records.zig").typeIndex;

fn wait(s: anytype, seconds: usize) void {
    for (0..seconds) |_| {
        s.time.tick += HZ - s.time.tick % HZ;
        study.advance(s);
    }
}

test "price study: one request per office, paid in surveyor time, and saved half done" {
    var p = try fixture.Park.init();
    defer p.deinit();
    const s = &p.s;
    const data = s.catalog.?.data();
    const book = &s.economy.?;
    const food = try typeIndex(data, "food_stand");
    const state = &book.studies;
    try t.expect(state.found(food) == null and state.found(study.ticket) == null);
    try t.expectError(error.UnknownPrice, s.submit(.{ .price_study = "pine" }));
    try s.submit(.{ .price_study = "food_stand" });
    try t.expectError(error.StudyUnderWay, s.submit(.{ .price_study = "food_stand" }));
    try t.expectError(error.OfficesBusy, s.submit(.{ .price_study = "entrance" }));
    const job = state.job(food).?;

    // Nobody on duty, no progress.
    try s.submit(.{ .staff = .{ .role = .guest_services, .count = 0 } });
    wait(s, 5);
    try t.expectEqual(0, state.job(food).?.done);
    try s.submit(.{ .staff = .{ .role = .guest_services, .count = 1 } });
    wait(s, 5);
    try t.expectEqual(5 * HZ, state.job(food).?.done);

    var out = std.Io.Writer.Allocating.init(t.allocator);
    defer out.deinit();
    try book.writeState(&out.writer);
    var again = try Economy.restore(data, (book.day - 1) * 7200, out.written());
    try t.expectEqualDeep(state.jobs(), again.studies.jobs());
    try again.studies.validate(data, &s.buildings);
    again.studies.rows[0].lot = 9999;
    try again.studies.validate(data, &s.buildings);
    try t.expectEqual(0, again.studies.jobs().len);

    wait(s, study.effort(data) / HZ - 6);
    try t.expect(state.found(food) == null);
    wait(s, 1);
    try t.expectEqual(book.day, state.found(food).?.day);
    try t.expectEqual(0, state.jobs().len);

    // The answer stays as it was that day while the guests move on.
    const asked = book.prices.market;
    const then = book.prices.fair(data, food);
    book.day += 9;
    book.first += 9;
    study.follow(s);
    try t.expect(!std.meta.eql(asked, book.prices.market));
    try t.expect(book.prices.fair(data, food) != then);
    try t.expectEqual(then, state.guests(&book.prices, food).?.fair(data, food));
    try t.expectEqual(asked, state.guests(&book.prices, food).?);

    // Asking again brings today's figure and leaves one answer.
    try s.submit(.{ .price_study = "food_stand" });
    wait(s, study.effort(data) / HZ);
    try t.expectEqual(book.prices.fair(data, food), state.guests(&book.prices, food).?.fair(data, food));
    try t.expectEqual(1, state.answered);

    // The ticket too. A request is lost with its office.
    try s.submit(.{ .price_study = "entrance" });
    wait(s, study.effort(data) / HZ);
    try t.expect(state.found(study.ticket).?.price > 0 and state.found(study.ticket).?.day == book.day);
    out.clearRetainingCapacity();
    try book.writeState(&out.writer);
    again = try Economy.restore(data, (book.day - 1) * 7200, out.written());
    const ticket = again.studies.found(study.ticket).?;
    try t.expectEqual(state.found(study.ticket).?.price, ticket.price);
    again.prices.market = book.prices.market;
    try t.expectEqual(state.guests(&book.prices, food), again.studies.guests(&again.prices, food));
    try s.submit(.{ .price_study = "entrance" });
    try s.submit(.{ .demolish = job.lot });
    try t.expectEqual(0, state.jobs().len);
    try t.expectError(error.NoGuestOffice, s.submit(.{ .price_study = "drinks_stand" }));
}

test "price study: answers saved without a date still load" {
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    const data = catalog.data();
    const food = try typeIndex(data, "food_stand");
    var bytes: [64]u8 = undefined;
    var w = std.Io.Writer.fixed(&bytes);
    try w.writeAll("FPS1\x00");
    try w.writeInt(u16, 1, .little);
    try w.writeInt(u16, food, .little);
    try w.writeInt(u32, 310, .little);
    try w.writeInt(u64, 4, .little);
    var r = std.Io.Reader.fixed(w.buffered());
    const state = try study.State.read(&r, data, 6);
    try t.expectEqual(0, r.bufferedLen());
    try t.expectEqual(6, state.found(food).?.day);
    try t.expectEqual(study.Found{ .subject = study.ticket, .day = 4, .price = 310 }, state.found(study.ticket).?);
    // The prices it showed: this park's own, without season or reviews.
    const prices = @import("prices.zig");
    var book = prices.Prices.init(data);
    book.market = .{ .seed = 7, .rating = 5000, .season = 900, .day = 6 };
    try t.expectEqual((prices.Guests{ .seed = 7 }).fair(data, food), state.guests(&book, food).?.fair(data, food));
}
