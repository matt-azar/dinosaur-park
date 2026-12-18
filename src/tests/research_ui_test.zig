//! Native CPU interactions. The main Scene's command dispatcher references
//! the SDL audio bridge, even with no renderer or window open.
const std = @import("std");
const park = @import("park");
const dev = @import("../ui/management/development.zig");

test "research-story release, cancellation and confirmation use the same live hatchling" {
    const t = std.testing;
    const p = try @import("../game/missions/story_comparison_test.zig").opened();
    defer park.world.shutdown();
    var session = @import("../presentation/platform/session.zig").Session{ .source = p.bytes, .world = p.sim };
    defer session.deinit();
    const s = &session.world;
    var scene = @import("../view.zig").Scene{
        .active = true,
        .world = s,
        .session = &session,
        .window = null,
        .io = t.io,
        .orbit = @import("../presentation/rendering/camera.zig").Orbit.home(s, 256),
        .renderer = undefined,
        .width = 900,
        .height = 580,
        .mesh = @import("../presentation/rendering/mesh.zig").Mesh.init(t.allocator),
    };
    defer scene.mesh.deinit();
    const cash = s.economy.?.cash;
    const total = s.economy.?.today.get(.sales);
    const i: u8 = @intCast(try @import("../game/dinosaurs/hatch.zig").speciesIndex(s.catalog.?.data(), "stegosaurus"));
    s.research.?.r.species[i].genome = 0.5004;
    s.buildings.waiting[i] = 2;
    const place: dev.Action = .{ .place = i };
    _ = try scene.activate(.{ .dev = place });
    try t.expect(scene.tools.?.release_only and scene.tools.?.species == i);
    _ = try scene.activate(.close);
    try t.expect(scene.tools == null);
    try t.expectEqual(2, s.buildings.waiting[i]);
    _ = try scene.activate(.{ .dev = place });
    const tools = &scene.tools.?;
    try t.expectError(error.HatchSiteBlocked, tools.apply(s, 0, 0));
    try t.expectEqual(2, s.buildings.waiting[i]);
    s.events.clear();
    try t.expect(try tools.apply(s, 66, 38));
    try t.expectEqual(1, s.buildings.waiting[i]);
    const h = while (s.events.pop()) |e| {
        if (e.kind == .hatchling_released) break e.subject.?;
    } else return error.MissingRelease;
    const herd = &s.population.?.herd;
    try t.expectEqual(i, herd.plans[h.index].wild.species);
    try t.expectEqual(0.5004, herd.plans[h.index].wild.genome);
    try t.expectEqual(cash, s.economy.?.cash);

    const sell: dev.Action = .{ .sell = .{ .baby = i } };
    try dev.activate(&scene, sell);
    try t.expect(scene.ui.dev.sale != null);
    try dev.activate(&scene, .cancel);
    try t.expect(scene.ui.dev.sale == null);
    try t.expectEqual(cash, s.economy.?.cash);
    try dev.activate(&scene, sell);
    try dev.activate(&scene, sell);
    try t.expectEqual(cash + 1100, s.economy.?.cash);
    try t.expectEqual(0, s.buildings.waiting[i]);
    try t.expectError(error.NoHatchlingReady, tools.apply(s, 66, 40));

    const live: dev.Action = .{ .sell = .{ .animal = h } };
    const d = herd.kernel.dinoRow(h.index);
    const initial = d.flags;
    for ([_]u32{ park.spatial.DEAD, park.spatial.CARRIED }) |mask| {
        try dev.activate(&scene, live);
        d.flags = @floatFromInt(mask);
        try t.expectError(error.UnsaleableDinosaur, dev.activate(&scene, live));
        d.flags = initial;
    }
    const pos = park.world.get().map.cellCenter(47, 35);
    const prior = .{ d.x, d.z };
    try dev.activate(&scene, live);
    d.x = pos.x;
    d.z = pos.z;
    try t.expectError(error.UnsaleableDinosaur, dev.activate(&scene, live));
    d.x, d.z = prior;
    try dev.activate(&scene, live);
    try dev.activate(&scene, .cancel);
    try t.expect(s.population.?.registry.contains(h));
    try dev.activate(&scene, live);
    try dev.activate(&scene, live);
    try t.expect(!s.population.?.registry.contains(h));
    try t.expectEqual(cash + 2200, s.economy.?.cash);
    try t.expectEqual(total + 2200, s.economy.?.today.get(.sales));
}

test "research-story a seated owner opens every desktop, minimizes the overview and stands" {
    const t = std.testing;
    const p = try @import("../game/missions/story_comparison_test.zig").opened();
    defer park.world.shutdown();
    var session = @import("../presentation/platform/session.zig").Session{ .source = p.bytes, .world = p.sim };
    defer session.deinit();
    const s = &session.world;
    const rooms = @import("../game/buildings/rooms.zig");
    const office = @import("../ui/office/office.zig");
    const workstation = @import("../ui/office/workstation.zig");
    const hud = @import("../ui/hud/hud.zig");
    const info = hud.Info{ .guests = s.visits.count(), .dinos = s.population.?.registry.count(.dinosaur), .tick = s.time.tick, .paused = false, .speed = 1, .following = null, .cash = s.economy.?.cash };
    const hq = for (s.buildings.rows.items) |lot| {
        if (lot.definition(s.catalog.?.data()).kind == .hq) break lot.id;
    } else return error.MissingOffice;
    try rooms.enter(s, hq);
    var scene = @import("../view.zig").Scene{
        .active = true,
        .world = s,
        .session = &session,
        .window = null,
        .io = t.io,
        .orbit = @import("../presentation/rendering/camera.zig").Orbit.home(s, 256),
        .renderer = undefined,
        .width = 1280,
        .height = 720,
        .mesh = @import("../presentation/rendering/mesh.zig").Mesh.init(t.allocator),
    };
    defer scene.mesh.deinit();
    const ui = &scene.ui;
    ui.at_desk = true;
    _ = try scene.activate(.office);
    try t.expectEqual(.office, ui.panel);
    const c = hud.Canvas{ .mesh = &scene.mesh, .width = 1280, .height = 720, .ui = ui };
    workstation.focus(&scene.orbit, s, c.width / c.height);
    try workstation.draw(c, s, info, scene.orbit);
    const size = scene.mesh.vertices.items.len;
    try t.expect(size > 1000);
    for (office.windows) |window| {
        const hit = for (ui.hits[0..ui.used]) |area| {
            if (std.meta.eql(area.action, window[1])) break area;
        } else return error.MissingShortcut;
        const r = hit.rect;
        try t.expect(r.x > 0 and r.y > 0 and r.x + r.w < c.width and r.y + r.h < c.height);
        try t.expect(std.meta.eql(window[1], ui.hit(r.x + r.w * 0.5, r.y + r.h * 0.5).?.action));
    }
    _ = try scene.activate(.{ .desktop = .overview });
    try t.expect(ui.desktop.minimized);
    scene.mesh.clear();
    ui.used = 0;
    try workstation.draw(c, s, info, scene.orbit);
    try t.expect(scene.mesh.vertices.items.len < size);
    _ = try scene.activate(.{ .desktop = .overview });
    try t.expect(!ui.desktop.minimized);
    var profile = t.tmpDir(.{});
    defer profile.cleanup();
    scene.profile = profile.dir;
    for (office.windows) |window| {
        errdefer std.debug.print("While opening {s}\n", .{window[0]});
        _ = try scene.activate(window[1]);
        try t.expect(ui.at_desk and (ui.panel != .office or ui.show_awards));
        scene.mesh.clear();
        ui.used = 0;
        try workstation.draw(c, s, info, scene.orbit);
        try t.expect(ui.used > 1 and scene.mesh.vertices.items.len > 300);
        if (ui.panel == .solitaire or ui.panel == .pinball) {
            const before = s.time.tick;
            for (ui.hits[0..ui.used]) |area| {
                if (area.action != .cards and area.action != .pin) continue;
                const r = area.rect;
                try t.expect(r.x > 0 and r.y > 0 and r.x + r.w < c.width and r.y + r.h < c.height);
            }
            if (ui.panel == .solitaire) {
                const seed = ui.cards.seed.?;
                _ = try scene.activate(.{ .cards = .draw });
                _ = try scene.activate(.{ .cards = .hint });
                try t.expect(ui.cards.message != null);
                _ = try scene.advance(0.1, 100_000_000, .window_test, 3);
                _ = try scene.activate(.{ .cards = .minimize });
                try t.expect(ui.cards.minimized and ui.panel == .office);
                _ = try scene.activate(.solitaire);
                try t.expectEqual(seed, ui.cards.seed.?);
                try t.expectEqual(1, ui.cards.board.moves);
                _ = try scene.activate(.{ .cards = .undo });
                try t.expectEqual(0, ui.cards.board.moves);
            } else {
                _ = try scene.activate(.{ .pin = .launch });
                _ = try scene.advance(0.1, 100_000_000, .window_test, 3);
                try t.expectEqual(.live, ui.pinball.phase);
                ui.pinball.high = 50300;
                _ = try scene.activate(.{ .pin = .minimize });
                try t.expect(ui.pinball.minimized and ui.pinball.paused and ui.panel == .office);
                try t.expectEqual(50300, ui.pinball.saved);
                _ = try scene.activate(.pinball);
                try t.expectEqual(.live, ui.pinball.phase);
                try t.expect(ui.pinball.paused);
                _ = try scene.activate(.close);
                ui.pinball = .{}; // Fresh desktop session in the same profile.
                _ = try scene.activate(.pinball);
                try t.expectEqual(50300, ui.pinball.high);
                try t.expectEqual(.ready, ui.pinball.phase);
                try t.expectEqual(0, ui.pinball.score);
            }
            try t.expectEqual(before, s.time.tick);
        }
        _ = try scene.activate(.close);
        try t.expect(ui.at_desk and ui.panel == .office and !ui.show_awards);
    }
    _ = try scene.activate(.{ .desktop = .stand });
    try t.expect(!ui.at_desk and ui.panel == .none and s.owner.mode == .room);
}

test "research-story dismissing Dave and Paula's welcome leaves placement inactive and the first recommendations ready" {
    const t = std.testing;
    const p = try @import("../game/research/program_test.zig").Park.init();
    defer park.world.shutdown();
    var session = @import("../presentation/platform/session.zig").Session{ .source = p.bytes, .world = p.sim };
    defer session.deinit();
    const s = &session.world;
    var scene = @import("../view.zig").Scene{
        .active = true,
        .world = s,
        .session = &session,
        .window = null,
        .io = t.io,
        .orbit = @import("../presentation/rendering/camera.zig").Orbit.home(s, 256),
        .renderer = undefined,
        .width = 1280,
        .height = 720,
        .mesh = @import("../presentation/rendering/mesh.zig").Mesh.init(t.allocator),
    };
    defer scene.mesh.deinit();
    scene.ui.welcome = true;
    _ = try scene.activate(.{ .welcome = .park });
    try t.expect(!scene.ui.welcome and scene.tools == null);
    const advice = @import("../game/advisers/advisers.zig");
    try t.expectEqual(.headquarters, advice.list(s, .dave).cards[0].issue);
    try t.expectEqual(.lab, advice.list(s, .paula).cards[0].issue);
    try t.expectEqual(0, s.buildings.rows.items.len);
    try t.expectEqual(250000, s.economy.?.cash);
}

test "research-story the secret appears in the menu and office, announces once and survives a different park" {
    const t = std.testing;
    const records = @import("../game/progression/achievements.zig");
    const hud = @import("../ui/hud/hud.zig");
    const lists = @import("../ui/management/scenario.zig");
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var day: u32 = 0;
    for (0..3) |i| {
        const p = try @import("../game/research/program_test.zig").Park.init();
        defer park.world.shutdown();
        var session = @import("../presentation/platform/session.zig").Session{ .source = p.bytes, .world = p.sim };
        defer session.deinit();
        const s = &session.world;
        var scene = @import("../view.zig").Scene{
            .active = true,
            .world = s,
            .session = &session,
            .window = null,
            .io = t.io,
            .orbit = @import("../presentation/rendering/camera.zig").Orbit.home(s, 256),
            .renderer = undefined,
            .width = 1280,
            .height = 720,
            .profile = tmp.dir,
            .records_active = true,
            .mesh = @import("../presentation/rendering/mesh.zig").Mesh.init(t.allocator),
        };
        defer scene.mesh.deinit();
        const ui = &scene.ui;
        ui.awards = try records.State.load(t.allocator, t.io, tmp.dir);
        try t.expectEqual(day, ui.awards.earned(.moby));
        const c = hud.Canvas{ .mesh = &scene.mesh, .width = 1280, .height = 720, .ui = ui };
        ui.challenge.page = .achievements;
        ui.scroll = records.catalog.len - 8;
        for (0..5) |_| ui.challenge.shift(true);
        if (i == 0) {
            ui.browser.park = 111;
            try @import("../ui/management/filing.zig").sandboxCopy(&scene);
            try t.expectEqual(.sandbox, s.progress.mode);
        }
        for ([_]bool{ false, true }) |desk| {
            ui.at_desk = desk;
            ui.used = 0;
            scene.mesh.clear();
            try lists.browse(c);
            try t.expect(scene.mesh.vertices.items.len > 300);
        }
        if (i == 0 or i == 1) s.story.flags.beaten = true;
        scene.updateAwards();
        if (i == 1) {
            try t.expectEqualStrings("The White Whale", ui.news.medal.?);
            try t.expectEqual(4, ui.news.medal_time);
            day = ui.awards.earned(.moby);
            try t.expect(day > 0);
            ui.news.advance(4);
        }
        const count: usize = if (i == 0) 0 else 1;
        try t.expectEqual(count, ui.awards.count());
        try t.expectEqual(0, ui.news.medal_time);
        try t.expectEqual(day, ui.awards.earned(.moby));
        s.time.tick += 15;
        scene.updateAwards();
        try t.expectEqual(0, ui.news.medal_time);
        try t.expectEqual(count, ui.awards.count());
        try t.expectEqual(day, ui.awards.earned(.moby));
    }
}

test "research-story Show me and panel choices work in the office and Park Manager" {
    const t = std.testing;
    const advice = @import("../game/advisers/advisers.zig");
    var dir = try std.Io.Dir.cwd().openDir(t.io, "assets/dave", .{});
    defer dir.close(t.io);
    try advice.load(t.allocator, t.io, dir);
    defer advice.unload();
    const p = try @import("../game/missions/story_comparison_test.zig").opened();
    defer park.world.shutdown();
    var session = @import("../presentation/platform/session.zig").Session{ .source = p.bytes, .world = p.sim };
    defer session.deinit();
    const s = &session.world;
    const rooms = @import("../game/buildings/rooms.zig");
    const workstation = @import("../ui/office/workstation.zig");
    const hud = @import("../ui/hud/hud.zig");
    const geo = @import("../presentation/rendering/mesh.zig");
    const counsel = @import("../ui/management/counsel.zig");
    const info = hud.Info{ .guests = s.visits.count(), .dinos = s.population.?.registry.count(.dinosaur), .tick = s.time.tick, .paused = false, .speed = 1, .following = null, .cash = s.economy.?.cash };
    var scene = @import("../view.zig").Scene{
        .active = true,
        .world = s,
        .session = &session,
        .window = null,
        .io = t.io,
        .orbit = @import("../presentation/rendering/camera.zig").Orbit.home(s, 256),
        .renderer = undefined,
        .width = 1280,
        .height = 720,
        .mesh = geo.Mesh.init(t.allocator),
    };
    defer scene.mesh.deinit();
    const ui = &scene.ui;
    const c = hud.Canvas{ .mesh = &scene.mesh, .width = 1280, .height = 720, .ui = ui };
    try counsel.ask(&ui.counsel, s, "How far along is the Stegosaurus genome?", 0, 0, &ui.settings.shortcuts);
    try t.expectEqual(.paula, s.advisers.replies[0].?.role);
    try counsel.ask(&ui.counsel, s, "Where is the nearest food stand?", 0, 0, &ui.settings.shortcuts);
    const e = s.advisers.replies[0].?;
    try t.expect(e.target.kind == .building and e.role == .dave);
    const location = e.target.position(s).?;
    for ([_]bool{ false, true }) |at_desk| {
        if (at_desk) {
            const hq = try @import("open_operate_test.zig").lotOf(s, "park_hq");
            try rooms.enter(s, hq);
            ui.at_desk = true;
            _ = try scene.activate(.office);
            workstation.focus(&scene.orbit, s, c.width / c.height);
        }
        _ = try scene.activate(.advice);
        scene.mesh.clear();
        ui.used = 0;
        if (at_desk) try workstation.draw(c, s, info, scene.orbit) else try counsel.draw(c, s);
        const tint = geo.color(if (at_desk) 0x114cb5 else 0x27685d);
        var letters: usize = 0;
        for (scene.mesh.vertices.items) |v| {
            if (std.mem.eql(f32, v.color[0..3], tint[0..3])) letters += 1;
        }
        try t.expect(letters >= 6 * 4);
        const locate = hud.Action{ .counsel = .{ .show = e.target } };
        const r = for (ui.hits[0..ui.used]) |area| {
            if (std.meta.eql(area.action, locate)) break area.rect;
        } else return error.MissingShowMe;
        const hit = ui.hit(r.x + r.w / 2, r.y + r.h / 2).?;
        try t.expect(std.meta.eql(hit.action, locate));
        _ = try scene.activate(hit.action);
        try t.expect(ui.panel == .none and !ui.at_desk and !s.owner.active());
        try t.expectEqual(34, scene.orbit.distance);
        try t.expectApproxEqAbs(location[0], scene.orbit.target[0], 0.0001);
        try t.expectApproxEqAbs(location[1], scene.orbit.target[2], 0.0001);
    }
    for (std.enums.values(advice.Panel)) |choice| {
        _ = try scene.activate(.{ .counsel = .{ .panel = choice } });
        switch (choice) {
            .finance => try t.expect(scene.finances != null),
            .staff => try t.expect(scene.roster != null),
            .manager => try t.expectEqual(.advice, ui.panel),
            .research => try t.expectEqual(.engineering, ui.panel),
            else => try t.expectEqualStrings(@tagName(choice), @tagName(ui.panel)),
        }
        _ = try scene.activate(.close);
    }
    @import("../game/advisers/adviser_survey_test.zig").reviews(s, .crowded, 10);
    for (s.visits.feedback.reviews[0..50]) |*entry| entry.parts.crowding = -0.06;
    const cards = advice.list(s, .dave);
    const card = for (cards.items()) |*item| {
        if (item.issue == .crowd) break item;
    } else return error.MissingCrowd;
    const cash = s.economy.?.cash;
    _ = try scene.activate(.{ .counsel = .{ .accept = counsel.Offer.from(card) } });
    try t.expect(scene.editor.active and scene.tools == null);
    try t.expectEqual(cash, s.economy.?.cash);
}
