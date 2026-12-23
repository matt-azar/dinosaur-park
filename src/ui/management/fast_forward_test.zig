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
const keys = @import("../../presentation/rendering/gpu.zig").sdl;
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
    try press(scene, .{ .tab = .fast_forward });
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

test "fast forward: typed days stay in range, every species is listed, Stop keeps what has passed and a walk or a survival game refuses" {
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
    try press(scene, .{ .tab = .fast_forward });
    try show(scene);
    const days = &scene.ui.reserve.days;
    // Opening the tab selects the number, so typing replaces it.
    try expect(days.typing and days.all_selected);
    days.insert("a4x2");
    try equal(42, days.value().?);
    _ = try scene.keyboard(keys.SDLK_BACKSPACE);
    _ = try scene.keyboard(keys.SDLK_UP);
    try equal(5, days.value().?);
    days.insert("37");
    try equal(37, days.value().?);
    try show(scene);
    try press(scene, .{ .days = 1 });
    try equal(38, days.value().?);
    for ([_][]const u8{ "", "0", "101", "999" }) |wrong| {
        days.used = 0;
        days.all_selected = false;
        days.insert(wrong);
        try equal(null, days.value());
        try show(scene);
        try t.expectError(error.MissingReserveControl, press(scene, .fast_forward));
        _ = try scene.keyboard(keys.SDLK_RETURN);
        try expect(scene.skip == null);
    }
    try press(scene, .{ .days = 1 });
    try equal(fast_forward.most_days, days.value().?);
    _ = try scene.keyboard(keys.SDLK_ESCAPE);
    try expect(!days.typing and scene.ui.panel == .reserve);
    try show(scene);
    try press(scene, .days_field);
    try expect(days.typing);
    _ = try scene.keyboard(keys.SDLK_RETURN);
    _ = try scene.advance(1.0 / 60.0, 16_666_667, .interactive, 0);
    try expect(s.time.tick > 0 and scene.skip != null and !days.typing);
    // Every species is listed, with the change since the run began.
    scene.skip.?.start.animals[0].males += 3;
    scene.skip.?.start.animals[1].males = 0;
    scene.skip.?.start.animals[1].females = 0;
    try fast_forward.interface(scene);
    try labels.expectText(&scene.mesh, "Day 1 of 100");
    for (0..s.catalog.?.data().species.len + 2) |row| {
        try labels.expectText(&scene.mesh, reserve.name(s, reserve.index(s.catalog.?.data().species.len, row)));
    }
    const now = reserve.census(s);
    var gained: [8]u8 = undefined;
    try labels.expectText(&scene.mesh, try std.fmt.bufPrint(&gained, "+{d}", .{now.animals[1].living()}));
    try labels.expectText(&scene.mesh, "-3");
    try labels.expectText(&scene.mesh, "Stop here");
    const at = s.time.tick;
    // Any species, and the totals, can go on the graph while the days run.
    // The choice is the Reserve window's own.
    try labels.expectText(&scene.mesh, "The first figures appear");
    const lines = s.catalog.?.data().species.len + 6;
    try equal(lines + 1, scene.ui.used);
    const ledger = &s.population.?.herd.ecology.records;
    for (1..4) |day| try ledger.finish(day, &now);
    try fast_forward.interface(scene);
    try labels.expectText(&scene.mesh, "Day 3");
    try expect(scene.ui.reserve.shown[0] and !scene.ui.reserve.shown[2]);
    for ([_]u16{ 0, 1, 2 }) |line| {
        try press(scene, .{ .toggle = line });
        try expect(scene.skip != null);
        try fast_forward.interface(scene);
        if (line == 1) try labels.expectText(&scene.mesh, "Click a species to show it on the graph.");
    }
    var figure: [48]u8 = undefined;
    try labels.expectText(&scene.mesh, try std.fmt.bufPrint(&figure, "{s} {d}", .{ reserve.name(s, 0), now.animals[0].living() }));
    try press(scene, .stop);
    try expect(scene.skip == null and scene.ui.reserve.shown[2]);
    try equal(at, s.time.tick);

    s.progress.mode = .survival;
    try show(scene);
    try t.expectError(error.MissingReserveControl, press(scene, .{ .tab = .fast_forward }));
    try t.expectError(error.MissingReserveControl, press(scene, .fast_forward));
    try t.expectError(error.ReserveRequired, fast_forward.Run.begin(s, 1));
    s.progress.mode = .reserve;
    s.owner.mode = .foot;
    try show(scene);
    try t.expectError(error.MissingReserveControl, press(scene, .fast_forward));
}
