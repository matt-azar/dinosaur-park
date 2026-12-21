//! Start on the welcome prompt, open the report and make selections by
//! tapping the actual control rectangles in a disposable reserve.
const std = @import("std");
const t = std.testing;
const expect = t.expect;
const equal = t.expectEqual;
const park = @import("park");
const viewer = @import("animal_parity_test.zig");
const fixture = @import("../../tests/save_comparison_test.zig");
const labels = @import("../../tests/hud_text.zig");
const Scene = @import("../../view.zig").Scene;
const Session = @import("../../presentation/platform/session.zig").Session;
const ui = @import("../../presentation/reserve.zig");
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const island = @import("../../world/island.zig");
const reserve = @import("../../game/survival/reserve.zig");
const records = @import("../../game/survival/reserve_records.zig");
const welcome = @import("welcome.zig");

fn initial() !Session {
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    const land = try island.start(t.allocator, &catalog, 987, 192, .reserve, .empty);
    errdefer t.allocator.free(land.bytes);
    const data = try @import("../../saves/format.zig").Capture.parse(land.bytes);
    return .{ .source = land.bytes, .world = try Sim.init(data, t.allocator) };
}

fn choose(scene: *Scene, which: welcome.Choice) !void {
    const s = scene.world;
    s.time.paused = false;
    scene.ui.welcome = true;
    const before = s.time.tick;
    for (0..5) |_| _ = try scene.advance(1.0 / 15.0, 66_666_667, .interactive, 0);
    try equal(before, s.time.tick);
    try equal(0, reserve.census(s).used());
    try welcome.draw(viewer.canvas(scene), s);
    try labels.expectText(&scene.mesh, "Stock the island for me");
    try labels.expectText(&scene.mesh, "Start with an empty island");
    for (scene.ui.hits[0..scene.ui.used]) |hit| {
        if (hit.action != .welcome or hit.action.welcome != which) continue;
        try viewer.press(scene, hit);
        try expect(!scene.ui.welcome);
        try equal(before, s.time.tick);
        return;
    }
    return error.MissingReserveChoice;
}

fn report(scene: *Scene) !void {
    if (scene.ui.panel != .reserve) try expect(try scene.activate(.census));
    try ui.draw(viewer.canvas(scene), scene.world);
}

fn press(scene: *Scene, action: ui.Action) !void {
    for (scene.ui.hits[0..scene.ui.used]) |hit| {
        if (hit.action != .reserve or !std.meta.eql(hit.action.reserve, action)) continue;
        return viewer.press(scene, hit);
    }
    return error.MissingReserveControl;
}

fn bottom(scene: *Scene) !void {
    try report(scene);
    scene.ui.scrollBy(2048);
    try report(scene);
}

test "herd reserve: the prompt holds the clock for both choices and the report stocks an empty island or tops up to 1500" {
    for ([_]welcome.Choice{ .empty, .stock }) |choice| {
        var tmp = t.tmpDir(.{ .iterate = true });
        defer tmp.cleanup();
        defer park.world.shutdown();
        var session = try initial();
        defer session.deinit();
        const s = &session.world;
        const scene = try viewer.open(&tmp, &session);
        defer fixture.close(scene);
        try choose(scene, choice);
        if (choice == .empty) {
            try equal(0, reserve.census(s).used());
            try bottom(scene);
            try press(scene, .stock);
        }
        const census = reserve.census(s);
        try equal(75, census.herbivores);
        try equal(19, census.carnivores);
        try equal(36, census.livestock);
        const original = [_][2]u8{ .{ 8, 14 }, .{ 2, 3 }, .{ 8, 14 }, .{ 1, 2 }, .{ 2, 4 }, .{ 1, 2 }, .{ 2, 3 }, .{ 5, 9 }, .{ 2, 2 }, .{ 2, 4 }, .{ 1, 1 }, .{ 1, 1 }, .{ 10, 10 }, .{ 8, 8 } };
        for (original, 0..) |pair, i| {
            const counts = census.animals[reserve.index(12, i)];
            try equal(pair[0], counts.males);
            try equal(pair[1], counts.females);
        }
        if (choice == .empty) continue;
        try report(scene);
        try labels.expectText(&scene.mesh, "75 herbivores, 19 carnivores, 36 goats and pigs");
        try press(scene, .{ .next = .{ .dinosaur = 0 } });
        const first = scene.orbit.follow.?;
        try report(scene);
        try press(scene, .{ .next = .{ .dinosaur = 0 } });
        try expect(scene.orbit.follow.? != first);
        try bottom(scene);
        try press(scene, .{ .next = .goat });
        try expect(scene.ui.range.following and scene.ui.range.tracking != null);
        try bottom(scene);
        try expect(try scene.activate(.{ .reserve = .full }));
        try equal(1500, reserve.census(s).used());
        scene.ui.scrollBy(-2048);
        try report(scene);
        try labels.expectText(&scene.mesh, "The island is full");
        try bottom(scene);
        try t.expectError(error.MissingReserveControl, press(scene, .stock));
    }
}

test "herd reserve: living family highlights, weekly losses, census chart toggles and a dusk save" {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    defer park.world.shutdown();
    var session = try initial();
    defer session.deinit();
    const s = &session.world;
    const scene = try viewer.open(&tmp, &session);
    defer fixture.close(scene);
    try choose(scene, .stock);
    try report(scene);
    try press(scene, .{ .tab = .ecosystem });
    try report(scene);
    try labels.expectText(&scene.mesh, "The first figures appear");
    try press(scene, .{ .tab = .animals });

    const b = &s.population.?.herd;
    const k = b.kernel;
    const ledger = &b.ecology.records;
    // Stage distinct daily totals through the real ledger. The long probe
    // separately records births, natural deaths and attacks in free play.
    const hunter = for (k.d_live, 0..) |live, i| {
        if (live != 0 and k.dinoRow(i).has(park.spatial.CARNIVORE)) break i;
    } else return error.MissingHunter;
    const hunter_kind = b.plans[hunter].wild.species;
    b.plans[hunter].wild.kills = 8;
    b.plans[2].wild.mother = @intFromFloat(k.dinoRow(1).number);
    b.plans[3].wild.mother = @intFromFloat(k.dinoRow(1).number);
    b.plans[4].wild.mother = @intFromFloat(k.dinoRow(2).number);
    const cycle = reserve.dayTicks(s);
    for (1..9) |day| {
        records.birth(b, day);
        records.prey(b, hunter_kind, reserve.goat);
        records.death(b, .old_age);
        s.time.tick = day * cycle;
        try reserve.advance(s);
        try equal(day, ledger.history.items.len);
        try equal(0, ledger.today.died());
        try equal(day, ledger.history.items[day - 1].flow.born);
    }
    try equal(7, ledger.week().kills[hunter_kind]);
    s.time.tick += @import("../../game/economy/economy.zig").dayTicks(s.catalog.?.data()) * 9 / 10;
    park.world.get().tick = s.time.tick;
    @import("../../game/wildlife/wildlife.zig").prepare(s);
    const dusk = s.time.tick;
    try viewer.checkpoint(scene);
    try equal(dusk, s.time.tick);
    try equal(8, ledger.history.items.len);
    const notables = reserve.notables(s);
    try equal(3, notables[3].?.value);
    try equal(8, notables[2].?.value);
    for (notables) |entry| {
        const who = entry.?;
        try bottom(scene);
        try labels.expectText(&scene.mesh, "Kills in the last 8 days");
        try labels.expectText(&scene.mesh, "By: Deinonychus 7");
        try labels.expectText(&scene.mesh, "Taken: Goats 7");
        var weight: [72]u8 = undefined;
        try labels.expectText(&scene.mesh, try std.fmt.bufPrint(&weight, "{d:.1} t", .{notables[1].?.value / 1000}));
        try labels.expectText(&scene.mesh, "Deadliest carnivore");
        try labels.expectText(&scene.mesh, "Largest family");
        try labels.expectText(&scene.mesh, "3 living descendants");
        try press(scene, .{ .follow = who.number });
        try equal(who.slot, scene.orbit.follow.?);
    }
    try report(scene);
    try press(scene, .{ .tab = .ecosystem });
    try report(scene);
    try press(scene, .{ .toggle = 0 });
    try report(scene);
    try press(scene, .{ .toggle = 1 });
    try report(scene);
    try labels.expectText(&scene.mesh, "Pick a line above");
    try press(scene, .{ .toggle = 2 });
    try bottom(scene);
    try labels.expectText(&scene.mesh, "Day 8");
    try labels.expectText(&scene.mesh, "Edmontosaurus 22");
}
