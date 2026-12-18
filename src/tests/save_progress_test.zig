//! Save-return rules that need a running game mode, player or profile.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const fixture = @import("save_comparison_test.zig");
const island = @import("../world/island.zig");
const scenario = @import("../game/missions/scenario.zig");
const Catalog = @import("../integration/catalog.zig").Catalog;
const Simulation = @import("../game/simulation/simulation.zig").Simulation;
const Capture = @import("../saves/format.zig").Capture;
const Session = @import("../presentation/platform/session.zig").Session;
const Scene = @import("../view.zig").Scene;
const files = @import("../ui/management/filing.zig");
const keys = @import("../presentation/rendering/gpu.zig").sdl;
const slots = @import("../saves/slots.zig");
const economy = @import("../game/economy/economy.zig");
const reserve = @import("../game/survival/reserve.zig");
const awards = @import("../game/progression/achievements.zig");

fn begin(initial: island.Island) !Session {
    errdefer t.allocator.free(initial.bytes);
    return .{
        .source = initial.bytes,
        .world = try Simulation.init(try Capture.parse(initial.bytes), t.allocator),
    };
}

fn verifyKinds(store: slots.Store, expected: []const slots.Kind) !void {
    const rows = try store.browse(.current, null);
    defer t.allocator.free(rows);
    try t.expectEqual(expected.len, rows.len);
    for (expected) |kind| {
        var found = false;
        for (rows) |row| {
            if (row.kind != kind) continue;
            try t.expect(!found);
            found = true;
            const bytes = try store.read(row);
            defer t.allocator.free(bytes);
        }
        try t.expect(found);
    }
}

fn cross(scene: *Scene) !void {
    scene.world.time.speed = 4;
    scene.world.time.paused = false;
    scene.ui.menu = null;
    scene.just_loaded = false;
    const tick = scene.world.time.tick;
    _ = try scene.advance(1.0 / 30.0, 33_333_334, .interactive, 0);
    try t.expectEqual(tick + 2, scene.world.time.tick);
}

fn reload(scene: *Scene, expected: [32]u8) !void {
    const b = &scene.ui.browser;
    try t.expect(try scene.keyboard(keys.SDLK_F9));
    try t.expect(b.mode == .open and b.armed.? == .load);
    try t.expect(try scene.keyboard(keys.SDLK_F9));
    try t.expectEqual(.closed, b.mode);
    try t.expectEqual(expected, try scene.world.digest(t.allocator));
}

test "save parity a reserve keeps the same day through the night and autosaves only at dawn" {
    var catalog = try Catalog.defaults(t.allocator);
    defer catalog.deinit();
    const daylight = economy.dayTicks(catalog.data());
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const store = fixture.parkStore(&tmp);
    defer park.world.shutdown();
    var session = try begin(try island.start(t.allocator, &catalog, 973, 128, .reserve, .empty));
    defer session.deinit();
    const scene = try fixture.open(store, &session, null);
    defer fixture.close(scene);
    const s = scene.world;
    scene.ui.settings.autosave = true;
    for ([_]u64{ daylight, daylight + 3600, 2 * (daylight + 3600) }, [_]u64{ 1, 2, 3 }) |edge, expected_day| {
        while (s.time.tick < edge - 1) {
            try s.step();
            while (s.events.pop() != null) {}
        }
        try cross(scene);
        try t.expectEqual(expected_day, reserve.day(s));
        try t.expectEqual(expected_day, session.summary().details.?.day);
        try t.expect(session.summary().details.?.reserve and s.research == null);
        try t.expectEqual(0, s.visits.count());
        const saved = try store.browse(.current, null);
        defer t.allocator.free(saved);
        try t.expectEqual(if (expected_day == 1) @as(usize, 0) else 4, saved.len);
        if (saved.len != 0) {
            try t.expectEqual(.auto, saved[0].kind);
            try t.expectEqual(expected_day, saved[0].details().?.day);
        }
        try files.act(scene, .save);
        try t.expect(try scene.keyboard(keys.SDLK_F5));
        try files.save(scene, .exit, null, "");
        const expected = try s.digest(t.allocator);
        try s.step();
        try reload(scene, expected);
        try t.expect(s.isReserve());
        try verifyKinds(store, if (expected_day == 1) &.{ .manual, .quick, .exit } else &.{ .manual, .quick, .auto, .exit });
    }
}

test "save parity autosave off leaves a named or unnamed park untouched at the day boundary" {
    for ([_]bool{ false, true }) |named| {
        var tmp = t.tmpDir(.{ .iterate = true });
        defer tmp.cleanup();
        const store = fixture.parkStore(&tmp);
        defer park.world.shutdown();
        var session = try fixture.sessionAt(1345, true);
        defer session.deinit();
        const scene = try fixture.open(store, &session, null);
        defer fixture.close(scene);
        if (named) try files.act(scene, .save);
        scene.ui.settings.autosave = false;
        try cross(scene);
        try t.expectEqual(2, session.summary().details.?.day);
        try verifyKinds(store, if (named) &.{.manual} else &.{});
    }
}

test "save parity exercises keep manual and quick progress while active missions and editors preserve prior parks" {
    var catalog = try Catalog.defaults(t.allocator);
    defer catalog.deinit();
    for ([_]scenario.Id{ .turnaround, .cull }) |id| {
        for ([_]bool{ false, true }) |edit| {
            var tmp = t.tmpDir(.{ .iterate = true });
            defer tmp.cleanup();
            const store = fixture.parkStore(&tmp);
            const protected = blk: {
                defer park.world.shutdown();
                var original = try fixture.sessionAt(778, false);
                defer original.deinit();
                break :blk try store.put(store.newId(), 0, .manual, null, "Existing park", original.summary(), original.source);
            };
            defer park.world.shutdown();
            var session = try begin(try scenario.start(t.allocator, &catalog, id, edit));
            defer session.deinit();
            const scene = try fixture.open(store, &session, null);
            defer fixture.close(scene);
            const s = scene.world;
            scene.syncChallenge();
            if (!edit) try t.expect(try scene.activate(.{ .challenge = .begin }));
            scene.just_loaded = false;
            if (id.mission() or edit) {
                try t.expectError(error.ScenarioSaveDisabled, files.act(scene, .save));
                try t.expect(try scene.keyboard(keys.SDLK_F5));
                try t.expect(try scene.keyboard(keys.SDLK_F9));
                try t.expectEqual(.closed, scene.ui.browser.mode);
                try files.save(scene, .auto, null, "");
                try files.save(scene, .exit, null, "");
                try verifyKinds(store, &.{.manual});
            } else {
                scene.ui.settings.autosave = true;
                const day = economy.dayTicks(s.catalog.?.data());
                while (s.time.tick < day - 1) {
                    try s.step();
                    while (s.events.pop() != null) {}
                }
                try cross(scene);
                try t.expectEqual(2, session.summary().details.?.day);
                try files.act(scene, .save);
                try t.expect(try scene.keyboard(keys.SDLK_F5));
                const expected = try s.digest(t.allocator);
                try s.step();
                try reload(scene, expected);
                try t.expectEqual(id, s.scenario.id);
                try t.expectEqual(.running, s.scenario.status);
                try files.save(scene, .exit, null, "");
                const rows = try store.browse(.current, null);
                defer t.allocator.free(rows);
                try t.expectEqual(5, rows.len);
                for (rows) |row| if (row.park != protected.park) {
                    const bytes = try store.read(row);
                    defer t.allocator.free(bytes);
                    try t.expectEqual(session.world.time.tick, row.tick);
                };
            }
            const bytes = try store.read(protected);
            defer t.allocator.free(bytes);
            try t.expectEqual(778, (try Capture.parse(bytes)).seed);
        }
    }
}
