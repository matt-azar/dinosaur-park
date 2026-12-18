//! Native CPU round trips through the same menu commands as the window.
//! Final game states are arranged at the objective boundaries. The game
//! evaluates the result, retry request and save policy itself.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const Session = @import("../presentation/platform/session.zig").Session;
const Scene = @import("../view.zig").Scene;
const hud = @import("../ui/hud/hud.zig");
const screens = @import("../ui/management/scenario.zig");
const files = @import("../ui/management/filing.zig");
const slots = @import("../saves/slots.zig");
const scenario = @import("../game/missions/scenario.zig");
const mission = @import("../game/missions/mission.zig");
const exercise = @import("../game/missions/exercise.zig");
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const HZ = @import("../integration/clock.zig").HZ;

fn window(game: *Session, profile: std.Io.Dir) Scene {
    return .{
        .active = true,
        .world = &game.world,
        .session = game,
        .window = null,
        .io = t.io,
        .profile = profile,
        .orbit = @import("../presentation/rendering/camera.zig").Orbit.home(&game.world, 256),
        .renderer = undefined,
        .width = 1280,
        .height = 720,
        .mesh = @import("../presentation/rendering/mesh.zig").Mesh.init(t.allocator),
    };
}

fn canvas(scene: *Scene) hud.Canvas {
    scene.mesh.clear();
    scene.ui.used = 0;
    return .{ .mesh = &scene.mesh, .width = 1280, .height = 720, .ui = &scene.ui };
}

fn click(scene: *Scene, action: hud.Action) !bool {
    const ui = &scene.ui;
    for (ui.hits[0..ui.used]) |area| {
        if (!std.meta.eql(area.action, action)) continue;
        const r = area.rect;
        try t.expect(r.x >= 0 and r.y >= 0 and r.x + r.w <= 1280 and r.y + r.h <= 720);
        const hit = ui.hit(r.x + r.w / 2, r.y + r.h / 2) orelse return error.MissingButton;
        try t.expect(std.meta.eql(hit.action, action));
        return scene.activate(hit.action);
    }
    return error.MissingButton;
}

fn challenge(scene: *Scene, action: screens.Action) !bool {
    try screens.dialog(canvas(scene), scene.world);
    return click(scene, .{ .challenge = action });
}

fn lose(s: *Sim) !void {
    const st = &s.scenario;
    if (st.mission()) {
        if (st.id == .rex) {
            const damage = @import("../game/dinosaurs/dino_damage.zig");
            try t.expect(damage.hurt(&s.population.?.herd, st.subject.?.index, 1e9, null));
        } else if (st.id == .pig) {
            @import("../game/wildlife/wildlife.zig").stockAt(s, st.stock).?.put(park.animals.SF.SF_DEAD, true);
        } else s.owner.dead = true;
        try mission.step(s);
        try t.expectEqual(@as(scenario.Reason, if (st.playingAnimal()) .animal_died else .owner_died), st.reason);
    } else {
        s.economy.?.day = st.definition().days + 1;
        try exercise.evaluate(s);
        try t.expectEqual(.time, st.reason);
    }
    try t.expectEqual(.lost, st.status);
}

fn win(s: *Sim) !void {
    const st = &s.scenario;
    const def = st.definition();
    switch (st.id) {
        .turnaround => {
            var totals = @import("../game/economy/finance.zig").Totals{};
            totals.record(.{ .category = .tickets, .amount = 5000 });
            s.economy.?.history.append(.{ .day = 1, .cash = 14_000, .debt = 0, .fee = def.fee, .peak = 25, .totals = totals });
            s.economy.?.day = 2;
        },
        .breakout => for (s.ops.fences.gaps.items) |edge| try t.expect(try @import("../game/staff/operation_fence.zig").mend(s, edge)),
        .transit => for (0..40) |i| st.rider(.{ .kind = .guest, .index = @intCast(i), .generation = 1 }),
        .five_star, .storm_season => {
            s.economy.?.day = 3;
            s.visits.stats.recent_rating = @as(f64, @floatFromInt(def.stars)) / 5;
            s.visits.stats.recent_count = def.reviews;
        },
        .apex => {
            try @import("win_retry_test.zig").displayTyrant(s);
        },
        .summit => {
            const flag = scenario.marker(s).?;
            try @import("../game/player/owner.zig").place(s, flag.x, flag.z, 0);
        },
        .stray => {
            try t.expect(@import("../game/wildlife/wildlife.zig").sedateFor(s, st.subject.?, 240));
            st.phase = .waiting;
            st.remaining = 1;
            st.radius = 0;
        },
        .cull => {
            const damage = @import("../game/dinosaurs/dino_damage.zig");
            while (mission.hunters(s).nearest) |h| try t.expect(damage.hurt(&s.population.?.herd, h.index, 1e9, null));
        },
        .rex => s.population.?.herd.ecology.traveler.caught = true,
        .pig => st.elapsed = st.survivalTicks(s),
        .none => unreachable,
    }
    if (st.mission()) try mission.step(s) else {
        for (0..@max(1, def.hold)) |_| {
            st.elapsed += HZ;
            try exercise.evaluate(s);
        }
    }
    try t.expectEqual(.won, st.status);
}

fn checkSignals(s: *Sim, won: bool) !void {
    var count: u8 = 0;
    while (s.events.pop()) |event| {
        if (event.kind != .scenario_won and event.kind != .scenario_lost) continue;
        try t.expectEqual(won, event.kind == .scenario_won);
        count += 1;
    }
    try t.expectEqual(1, count);
}

test "win-retry all eleven challenges fail once, retry from a fresh briefing and win without replacing the park" {
    const Catalog = @import("../integration/catalog.zig").Catalog;
    const Capture = @import("../saves/format.zig").Capture;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var catalog = try Catalog.defaults(t.allocator);
    defer catalog.deinit();
    const store = slots.Store{ .alloc = t.allocator, .io = t.io, .dir = tmp.dir };
    const original = blk: {
        const p = try @import("../game/missions/story_comparison_test.zig").opened();
        defer park.world.shutdown();
        var game = Session{ .world = p.sim, .source = p.bytes };
        defer game.deinit();
        var scene = window(&game, tmp.dir);
        defer scene.mesh.deinit();
        scene.ui.browser.park = store.newId();
        try files.save(&scene, .manual, null, "Return Park");
        const digest = try game.world.digest(t.allocator);
        // The in-park menu must lead to every authored briefing too.
        for ([_]screens.Page{ .exercises, .missions }) |page| {
            _ = try scene.activate(.menu);
            _ = try scene.activate(.{ .challenge = .{ .browse = page } });
            var found = std.StaticBitSet(scenario.list.len).empty;
            for (0..64) |scroll| {
                scene.ui.scroll = @intCast(scroll);
                try screens.browse(canvas(&scene));
                for (scene.ui.hits[0..scene.ui.used]) |area| {
                    if (area.action != .challenge or area.action.challenge != .launch) continue;
                    const id = area.action.challenge.launch.id;
                    found.set(@backingInt(id) - 1);
                }
            }
            try t.expectEqual(@as(usize, if (page == .exercises) 6 else 5), found.count());
            _ = try scene.activate(.close);
        }
        break :blk digest;
    };
    for (scenario.list) |def| {
        errdefer std.debug.print("While retrying {s}\n", .{def.title});
        var id = def.id;
        for ([_]bool{ false, true }) |retry| {
            defer park.world.shutdown();
            const island = try scenario.start(t.allocator, &catalog, id, false);
            var game = Session{ .source = island.bytes, .world = try Sim.init(try Capture.parse(island.bytes), t.allocator) };
            defer game.deinit();
            var scene = window(&game, tmp.dir);
            defer scene.mesh.deinit();
            const s = &game.world;
            try t.expectEqual(.ready, s.scenario.status);
            try t.expectEqual(def.id, s.scenario.id);
            try t.expectEqual(0, s.scenario.hold);
            try t.expectEqual(0, s.scenario.riders);
            try t.expectEqual(0, s.scenario.elapsed);
            try s.step();
            try t.expectEqual(0, s.time.tick);
            scene.walk.jumping = true;
            try t.expect(try challenge(&scene, .begin));
            try t.expect(!scene.walk.jumping);
            try t.expectEqual(0, s.scenario.input.ticks);
            if (def.id.mission()) {
                try t.expectError(error.MissionRestricted, s.submit(.{ .owner = .map }));
                try t.expectError(error.MissionRestricted, s.submit(.{ .edit = &.{.{ .tool = .path, .x = 64, .z = 12 }} }));
                try t.expectError(error.ScenarioSaveDisabled, files.save(&scene, .manual, null, "Mission"));
                try t.expectError(error.ScenarioSaveDisabled, files.save(&scene, .quick, null, ""));
                try files.save(&scene, .auto, null, "");
                try files.save(&scene, .exit, null, "");
            } else {
                try t.expectEqual(def.money, s.economy.?.cash);
                try t.expectEqual(1, s.economy.?.day);
                try t.expectEqual(0, s.ops.services.totals.lost);
            }
            try s.step();
            if (!retry) {
                scene.walk.jumping = true;
                try lose(s);
                try checkSignals(s, false);
                try t.expect(!try challenge(&scene, .retry));
                try t.expect(scene.returning);
                const request = scene.lobby.pending.?.challenge;
                try t.expect(!request.edit and !request.custom);
                id = request.id;
            } else {
                try win(s);
                try checkSignals(s, true);
                scene.ui.awards.survey(s, 20420);
                if (def.id.mission()) {
                    try t.expectEqual(s.scenario.elapsed, scene.ui.awards.record(id));
                    try screens.dialog(canvas(&scene), s);
                    try t.expect(!try click(&scene, .to_title));
                } else {
                    try t.expectEqual(20420, scene.ui.awards.earned(.exercise));
                    try t.expect(try challenge(&scene, .keep_playing));
                    try t.expect(scene.ui.challenge.dismissed);
                    _ = try scene.activate(.to_title);
                }
                try t.expect(scene.returning);
            }
        }
    }
    const rows = try store.list();
    defer t.allocator.free(rows);
    try t.expectEqual(1, rows.len);
    try t.expectEqualStrings("Return Park", rows[0].name());
    defer park.world.shutdown();
    var game = try Session.init(t.allocator, try store.read(rows[0]));
    defer game.deinit();
    try t.expectEqual(.none, game.world.scenario.id);
    try t.expectEqual(original, try game.world.digest(t.allocator));
}
