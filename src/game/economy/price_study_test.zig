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
    try t.expect(!state.knows(food) and !state.knows(study.ticket));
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
    try t.expectError(error.InvalidPriceStudy, again.studies.validate(data, &s.buildings));

    wait(s, study.effort(data) / HZ - 6);
    try t.expect(!state.knows(food));
    wait(s, 1);
    try t.expect(state.knows(food) and state.jobs().len == 0);
    try t.expectError(error.NoChange, s.submit(.{ .price_study = "food_stand" }));

    // The ticket can be asked again. A request is lost with its office.
    try s.submit(.{ .price_study = "entrance" });
    wait(s, study.effort(data) / HZ);
    try t.expect(state.admission.?.price > 0 and state.admission.?.day == book.day);
    out.clearRetainingCapacity();
    try book.writeState(&out.writer);
    again = try Economy.restore(data, (book.day - 1) * 7200, out.written());
    try t.expect(again.studies.knows(food));
    try t.expectEqual(state.admission, again.studies.admission);
    try s.submit(.{ .price_study = "entrance" });
    try s.submit(.{ .demolish = job.lot });
    wait(s, 1);
    try t.expectEqual(0, state.jobs().len);
    try t.expectError(error.NoGuestOffice, s.submit(.{ .price_study = "drinks_stand" }));
}
