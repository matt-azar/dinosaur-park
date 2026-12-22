//! Fast forward from the Reserve window: the same days as played ones, one
//! picture at a time, with Stop.
const std = @import("std");
const t = std.testing;
const expect = t.expect;
const equal = t.expectEqual;
const park = @import("park");
const viewer = @import("animal_parity_test.zig");
const fixture = @import("../../tests/save_comparison_test.zig");
const labels = @import("../../tests/hud_text.zig");
const Session = @import("../../presentation/platform/session.zig").Session;
const Scene = @import("../../view.zig").Scene;
const window = @import("../../presentation/reserve.zig");
const fast_forward = @import("../../presentation/fast_forward.zig");
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const reserve = @import("../../game/survival/reserve.zig");
const island = @import("../../world/island.zig");

fn stocked() ![]u8 {
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    defer park.world.shutdown();
    const land = try island.start(t.allocator, &catalog, 987, 128, .reserve, .normal);
    return land.bytes;
}

fn open(bytes: []const u8) !Session {
    const own = try t.allocator.dupe(u8, bytes);
    errdefer t.allocator.free(own);
    const input = try @import("../../saves/format.zig").Capture.parse(own);
    try @import("../../game/simulation/simulation.zig").loadMap(input, t.allocator);
    return .{ .source = own, .world = try Sim.init(input, t.allocator) };
}

fn press(scene: *Scene, action: window.Action) !void {
    for (scene.ui.hits[0..scene.ui.used]) |hit| {
        if (hit.action == .reserve and std.meta.eql(hit.action.reserve, action)) return viewer.press(scene, hit);
    }
    return error.MissingReserveControl;
}

fn show(scene: *Scene) !void {
    if (scene.ui.panel != .reserve) try expect(try scene.activate(.census));
    try window.draw(viewer.canvas(scene), scene.world);
}

/// Twenty seconds before the first day ends, so a short run crosses it.
fn eve(s: *Sim) void {
    s.time.tick = reserve.dayTicks(s) - 300;
    park.world.get().tick = s.time.tick;
    @import("../../game/wildlife/wildlife.zig").prepare(s);
}

test "fast forward: skipped time leaves the same reserve as played time, with one autosave and one summary" {
    const bytes = try stocked();
    defer t.allocator.free(bytes);
    const played = blk: {
        defer park.world.shutdown();
        var session = try open(bytes);
        defer session.deinit();
        const s = &session.world;
        eve(s);
        s.time.paused = false;
        for (0..200) |_| try s.playerFrame(200 * std.time.ns_per_ms);
        // The rifle's sway follows real seconds, not the park's clock.
        s.survival.sight_phase = null;
        break :blk try s.checkpoint(t.allocator);
    };
    defer t.allocator.free(played);

    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    defer park.world.shutdown();
    var session = try open(bytes);
    defer session.deinit();
    const s = &session.world;
    eve(s);
    s.time.paused = false;
    const scene = try viewer.open(&tmp, &session);
    defer fixture.close(scene);
    try show(scene);
    try press(scene, .fast_forward);
    const run = &(scene.skip orelse return error.FastForwardIdle);
    try equal(s.time.tick + reserve.dayTicks(s), run.last);
    run.last = s.time.tick + 600;
    while (scene.skip != null) try expect(try scene.advance(1.0 / 60.0, 16_666_667, .interactive, 0));
    try equal(1, s.population.?.herd.ecology.records.history.items.len);
    const skipped = try s.checkpoint(t.allocator);
    defer t.allocator.free(skipped);
    try t.expectEqualSlices(u8, played, skipped);
    try expect(std.mem.indexOf(u8, scene.ui.notice[0..scene.ui.notice_len], "passed.") != null);
    const records = &s.population.?.herd.ecology.records;
    var expected: [96]u8 = undefined;
    const row = &records.history.items[0].flow;
    try expect(std.mem.endsWith(u8, scene.ui.notice[0..scene.ui.notice_len], try std.fmt.bufPrint(&expected, "{d} born, {d} died.", .{
        row.born + records.today.born, row.died() + records.today.died(),
    })));
}

test "fast forward: the days stay in range, Stop keeps what has passed and a walk or a survival game refuses" {
    const bytes = try stocked();
    defer t.allocator.free(bytes);
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    defer park.world.shutdown();
    var session = try open(bytes);
    defer session.deinit();
    const s = &session.world;
    const scene = try viewer.open(&tmp, &session);
    defer fixture.close(scene);
    scene.ui.settings.autosave = false;
    try show(scene);
    try labels.expectText(&scene.mesh, "1 day");
    for ([_]struct { by: i8, days: u8 }{
        .{ .by = -1, .days = 1 },  .{ .by = 10, .days = 11 }, .{ .by = 1, .days = 12 },
        .{ .by = -10, .days = 2 }, .{ .by = -10, .days = 1 },
    }) |case| {
        try press(scene, .{ .days = case.by });
        try equal(case.days, scene.ui.reserve.days);
        try show(scene);
    }
    for (0..12) |_| {
        try press(scene, .{ .days = 10 });
        try show(scene);
    }
    try labels.expectText(&scene.mesh, "100 days");
    try press(scene, .fast_forward);
    _ = try scene.advance(1.0 / 60.0, 16_666_667, .interactive, 0);
    try expect(s.time.tick > 0 and scene.skip != null);
    try fast_forward.interface(scene);
    try labels.expectText(&scene.mesh, "Day 1 of 100.");
    try labels.expectText(&scene.mesh, "Stop here");
    const at = s.time.tick;
    var stopped = false;
    for (scene.ui.hits[0..scene.ui.used]) |hit| {
        try expect(hit.action == .reserve and hit.action.reserve == .stop);
        try expect(try scene.activate(hit.action));
        stopped = true;
    }
    try expect(stopped and scene.skip == null);
    try equal(at, s.time.tick);

    s.progress.mode = .survival;
    try show(scene);
    try t.expectError(error.MissingReserveControl, press(scene, .fast_forward));
    try t.expectError(error.ReserveRequired, fast_forward.Run.begin(s, 1));
    s.progress.mode = .reserve;
    s.owner.mode = .foot;
    try show(scene);
    try t.expectError(error.MissingReserveControl, press(scene, .fast_forward));
}
