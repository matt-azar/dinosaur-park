//! The interface against Godot 0.3.1. Each view (the HUD, a window and tab,
//! the Esc menu's tabs, a build flyout, an inspector) is opened in Showcase
//! Park at 1600 x 900 with the clock paused and the pointer off the
//! interface, and every element the interface draws is recorded through
//! `src/ui/record.zig`. tools/uidiff/godot.py recorded the same views from
//! 0.3.1 into tests/fixtures/uidiff/godot-0.3.1.jsonl. See tools/uidiff/README.md.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const sdl = @import("sdl");
const view = @import("../view.zig");
const Scene = view.Scene;
const Session = @import("../presentation/platform/session.zig").Session;
const sim = @import("../game/simulation/simulation.zig");
const hud = @import("../ui/hud/hud.zig");
const Orbit = @import("../presentation/rendering/camera.zig").Orbit;
const Mesh = @import("../presentation/rendering/mesh.zig").Mesh;
const Capture = @import("../saves/format.zig").Capture;
const Recorder = @import("ui_record.zig").Recorder;
const Text = []const u8;

pub const width = 1600;
pub const height = 900;

/// The views, by the names tools/uidiff/record.gd gives them, in its order.
pub const views = [_]Text{
    "hud",
    "window.park",
    "window.dinosaurs",
    "window.paleontology.species",
    "window.paleontology.studies",
    "window.paleontology.digs",
    "window.paleontology.advice",
    "window.engineering",
    "window.finances",
    "window.feedback",
    "window.goals.objectives",
    "window.goals.story",
    "window.journal",
    "window.notices",
    "window.staff",
    "window.manager",
    "window.marketing",
    "window.awards",
    "menu.game",
    "menu.graphics",
    "menu.interface",
    "menu.sound",
    "menu.controls",
    "menu.sandbox",
    "menu.achievements",
    "build.terrain",
    "build.paths",
    "build.roads",
    "build.amenities",
    "build.attractions",
    "build.operations",
    "build.staff",
    "build.bulldoze",
    "inspect.dinosaur",
    "inspect.guest",
    "inspect.building",
    "inspect.fence",
    "inspect.stock",
    "inspect.dinosaur_dead",
    "inspect.stock_dead",
    "loading",
    "title",
    "title.new",
    "title.load",
    "title.exercises",
    "title.missions",
    "title.settings",
    "title.credits",
};

pub const World = struct {
    session: Session,
    start: []u8,

    /// The park every view starts from, read from `stored`, so a change to
    /// how the park plays (the half day `showcase.furnish` simulates) does not
    /// move notices, books or advice here. Only interface changes do.
    /// Remake it with the `.zig-cache/uidiff/refresh-showcase` marker when
    /// the save format changes or the showcase is meant to change.
    pub fn init() !World {
        const cwd = std.Io.Dir.cwd();
        const refresh = if (cwd.access(t.io, refresh_marker, .{})) |_| true else |_| false;
        if (!refresh) {
            if (cwd.readFileAlloc(t.io, stored, t.allocator, .limited(256 * 1024 * 1024))) |bytes| {
                const start = try t.allocator.dupe(u8, bytes);
                errdefer t.allocator.free(start);
                const session = Session.init(t.allocator, bytes) catch |err| {
                    t.allocator.free(bytes);
                    std.debug.print("UIDIFF cannot read {s} ({s}). Remake it: touch {s} && zig build test-uidiff\n", .{ stored, @errorName(err), refresh_marker });
                    return err;
                };
                return .{ .session = session, .start = start };
            } else |err| {
                std.debug.print("UIDIFF cannot open {s} ({s}). Make it: touch {s} && zig build test-uidiff\n", .{ stored, @errorName(err), refresh_marker });
                return err;
            }
        }
        var data = try @import("catalog.zig").Catalog.defaults(t.allocator);
        defer data.deinit();
        const island = try @import("../world/island.zig").showcase(t.allocator, &data, 12, 256, .park);
        var session = Session{ .source = island.bytes, .world = try sim.Simulation.init(try Capture.parse(island.bytes), t.allocator) };
        errdefer session.deinit();
        try @import("../game/openings/showcase.zig").furnish(&session.world);
        const start = try session.world.checkpoint(t.allocator);
        errdefer t.allocator.free(start);
        try cwd.writeFile(t.io, .{ .sub_path = stored, .data = start });
        cwd.deleteFile(t.io, refresh_marker) catch {};
        std.debug.print("UIDIFF wrote {s}\n", .{stored});
        return .{ .session = session, .start = start };
    }

    pub const stored = "tests/fixtures/uidiff/showcase.checkpoint";
    pub const refresh_marker = ".zig-cache/uidiff/refresh-showcase";

    pub fn deinit(self: *World) void {
        t.allocator.free(self.start);
        self.session.deinit();
        park.world.shutdown();
    }

    pub fn restore(self: *World) !void {
        try @import("../game/staff/operation_test.zig").resumePark(&self.session.world, self.start);
    }
};

fn newScene(world: *World) Scene {
    return .{
        .world = &world.session.world,
        .session = &world.session,
        .window = null,
        .io = t.io,
        .active = true,
        .orbit = Orbit.home(&world.session.world, 192),
        .renderer = undefined,
        .width = width,
        .height = height,
        .mesh = Mesh.init(t.allocator),
    };
}

/// A throwaway profile folder, so title views take the same path as a player
/// whose saves folder opened (Load lists it instead of reporting an error).
const TempProfile = struct {
    name: [64]u8 = undefined,
    len: usize = 0,

    fn attach(self: *TempProfile, scene: *Scene) !void {
        const unique = try std.fmt.bufPrint(&self.name, ".uidiff-profile-{x}", .{std.Io.Timestamp.now(t.io, .real).toNanoseconds()});
        self.len = unique.len;
        const cwd = std.Io.Dir.cwd();
        try cwd.createDir(t.io, unique, .default_dir);
        scene.profile = try cwd.openDir(t.io, unique, .{ .iterate = true });
    }

    fn detach(self: *TempProfile, scene: *Scene) void {
        if (scene.profile) |*dir| dir.close(t.io);
        scene.profile = null;
        if (self.len > 0) std.Io.Dir.cwd().deleteTree(t.io, self.name[0..self.len]) catch {};
    }
};

fn frame(scene: *Scene) !void {
    const dt: f32 = 1.0 / 60.0;
    _ = try scene.events(&sdl.window, dt);
    _ = try scene.advance(dt, std.time.ns_per_s / 60, .interactive, 0);
    scene.observe();
}

fn frames(scene: *Scene, n: usize) !void {
    for (0..n) |_| try frame(scene);
}

/// The HUD part of `Scene.draw`, without the world or a renderer.
pub fn drawInterface(scene: *Scene) !void {
    scene.observe();
    scene.updateAwards();
    if (scene.ui.modal(scene.world)) scene.overlay = true;
    scene.mesh.clear();
    scene.ui.range.update(scene.world, &scene.orbit);
    const info = scene.hudInfo();
    try hud.render(&scene.ui, &scene.mesh, scene.width, scene.height, info, scene.world, scene.orbit, if (scene.tools) |*tools| tools else null);
}

fn isTitleView(name: Text) bool {
    return eq(u8, name, "title") or std.mem.startsWith(u8, name, "title.");
}

fn drawView(scene: *Scene, name: Text) !void {
    const title_mod = @import("../ui/management/title.zig");
    if (eq(u8, name, "loading")) {
        if (comptime @hasDecl(title_mod, "loadingInterface")) {
            try title_mod.loadingInterface(scene, 1 * std.time.ns_per_s, 0.5, "Rebuilding the park");
        }
        return;
    }
    if (isTitleView(name)) {
        if (comptime @hasDecl(@TypeOf(scene.lobby), "drawOverlay")) {
            scene.mesh.clear();
            scene.ui.used = 0;
            scene.ui.tip_len = 0;
            try scene.lobby.drawOverlay(scene, 0, true);
        }
        return;
    }
    try drawInterface(scene);
}

fn act(scene: *Scene, a: hud.Action) !void {
    _ = try scene.activate(a);
    try frames(scene, 2);
}

const eq = std.mem.eql;

/// Open `name` the way a player would, through the actions the buttons send.
pub fn enter(scene: *Scene, name: Text) !bool {
    const ui = &scene.ui;
    const w = scene.world;
    if (eq(u8, name, "hud")) return true;
    if (eq(u8, name, "loading")) {
        const title_mod = @import("../ui/management/title.zig");
        if (comptime !@hasDecl(title_mod, "loadingInterface")) return false;
        scene.lobby.clock.reset(0, 0);
        return true;
    }
    if (isTitleView(name)) {
        if (comptime @hasDecl(@TypeOf(scene.lobby), "drawOverlay")) {
            ui.at_title = true;
            scene.lobby.showcase = "showcase.save";
            scene.lobby.notices_path = "assets/licenses/credits.txt";
            if (eq(u8, name, "title")) return true;
            var tparts = std.mem.splitScalar(u8, name, '.');
            _ = tparts.next();
            const sub = tparts.next() orelse return false;
            if (eq(u8, sub, "new")) {
                try act(scene, .{ .title = .new });
                scene.lobby.picker.seed = 4242;
                return scene.lobby.page == .islands;
            }
            if (eq(u8, sub, "load")) {
                try act(scene, .{ .file = .open });
                return ui.browser.mode == .open;
            }
            if (eq(u8, sub, "exercises")) {
                try act(scene, .{ .challenge = .{ .browse = .exercises } });
                return scene.lobby.page == .challenge;
            }
            if (eq(u8, sub, "missions")) {
                try act(scene, .{ .challenge = .{ .browse = .missions } });
                return scene.lobby.page == .challenge;
            }
            if (eq(u8, sub, "settings")) {
                try act(scene, .{ .title = .settings });
                return ui.menu == .graphics;
            }
            if (eq(u8, sub, "credits")) {
                try act(scene, .{ .title = .credits });
                return scene.lobby.page == .credits;
            }
            return false;
        } else return false;
    }
    var parts = std.mem.splitScalar(u8, name, '.');
    const group = parts.next().?;
    const what = parts.next() orelse return false;
    const tab = parts.next();
    if (eq(u8, group, "window")) {
        const map = .{
            .{ "park", hud.Action.report },             .{ "dinosaurs", hud.Action.dinosaurs }, .{ "paleontology", hud.Action.paleo },
            .{ "engineering", hud.Action.engineering }, .{ "feedback", hud.Action.feedback },   .{ "goals", hud.Action.goals },
            .{ "journal", hud.Action.journal },         .{ "notices", hud.Action.notices },     .{ "manager", hud.Action.advice },
            .{ "marketing", hud.Action.marketing },
        };
        inline for (map) |pair| if (eq(u8, what, pair[0])) try act(scene, pair[1]);
        if (eq(u8, what, "finances")) try act(scene, .{ .key = 'f' });
        if (eq(u8, what, "staff")) try act(scene, .{ .key = 'j' });
        if (eq(u8, what, "awards")) try act(scene, .{ .challenge = .{ .browse = .achievements } });
        if (tab) |page| {
            const dev = @import("../ui/management/development.zig");
            if (eq(u8, what, "paleontology")) {
                const tabs = .{ .{ "species", dev.Tab.species }, .{ "studies", dev.Tab.studies }, .{ "digs", dev.Tab.sites }, .{ "advice", dev.Tab.advice } };
                inline for (tabs) |pair| if (eq(u8, page, pair[0])) try act(scene, .{ .dev = .{ .tab = pair[1] } });
            }
            if (eq(u8, what, "goals") and eq(u8, page, "story")) try act(scene, .{ .story_ui = .{ .tab = true } });
        }
        return ui.panel != .none or scene.finances != null or scene.roster != null or ui.show_awards;
    }
    if (eq(u8, group, "menu")) {
        try act(scene, .menu);
        const pages = .{
            .{ "game", hud.Page.game },   .{ "graphics", hud.Page.graphics }, .{ "interface", hud.Page.settings },
            .{ "sound", hud.Page.sound }, .{ "controls", hud.Page.controls }, .{ "sandbox", hud.Page.sandbox },
        };
        inline for (pages) |pair| if (eq(u8, what, pair[0])) try act(scene, .{ .page = pair[1] });
        if (eq(u8, what, "achievements")) try act(scene, .{ .challenge = .{ .browse = .achievements } });
        return ui.menu != null;
    }
    if (eq(u8, group, "build")) {
        const palette = @import("../ui/palette.zig");
        const g = std.meta.stringToEnum(palette.Group, what) orelse return false;
        try act(scene, .{ .category = g });
        return scene.editor.active or scene.tools != null or g == .inspect;
    }
    if (eq(u8, group, "inspect")) {
        if (eq(u8, what, "dinosaur")) {
            const reg = &w.population.?.registry;
            const k = w.population.?.herd.kernel;
            var best_slot: ?usize = null;
            var best_num: u32 = std.math.maxInt(u32);
            for (0..reg.slots(.dinosaur)) |i| {
                if (reg.handle(.dinosaur, i) == null) continue;
                const d = k.dinoRow(i);
                if (d.has(park.spatial.DEAD | park.spatial.GONE)) continue;
                const num: u32 = @intFromFloat(d.number);
                if (num < best_num) {
                    best_num = num;
                    best_slot = i;
                }
            }
            const slot = best_slot orelse return false;
            try act(scene, .{ .animal = slot });
            return scene.orbit.follow != null;
        }
        if (eq(u8, what, "building")) {
            const data = w.catalog.?.data();
            var best_id: ?u32 = null;
            var best_key: u32 = std.math.maxInt(u32);
            for (w.buildings.rows.items) |row| {
                if (!eq(u8, data.buildings[row.kind].id, "restaurant") or row.broken) continue;
                const key: u32 = @as(u32, row.site.z) * 10000 + row.site.x;
                if (key < best_key) {
                    best_key = key;
                    best_id = row.id;
                }
            }
            const id = best_id orelse return false;
            ui.inspected = id;
            ui.inspected_fence = null;
            ui.scroll = 0;
            ui.panel = .inspection;
            try frames(scene, 2);
            return true;
        }
        if (eq(u8, what, "guest")) {
            const reg = &w.population.?.registry;
            var best_party: u32 = std.math.maxInt(u32);
            var best_handle: ?@import("../game/simulation/entities.zig").Handle = null;
            for (w.visits.parties.items) |party| {
                if (party.id >= best_party) continue;
                for (party.members[0..party.size]) |member| {
                    const e = reg.get(member.handle) orelse continue;
                    if (!e.visible or e.vehicle != null) continue;
                    best_party = party.id;
                    best_handle = member.handle;
                    break;
                }
            }
            const h = best_handle orelse return false;
            scene.inspector = @import("../presentation/visits.zig").Inspector.init(&scene.orbit);
            ui.guests.page = .guest;
            ui.scroll = 0;
            scene.inspector.?.in_place = true;
            scene.inspector.?.party_id = best_party;
            scene.inspector.?.handle = h;
            try frames(scene, 2);
            return scene.inspector != null;
        }
        if (eq(u8, what, "fence")) {
            const planes = @import("../game/staff/operation_fence.zig").Planes.read(w.input.map);
            for (0..planes.len) |idx| {
                if (planes.health(idx) <= 0) continue;
                const edge = @import("../world/edit_fence.zig").Edge{
                    .axis = .x,
                    .x = idx % planes.n,
                    .z = idx / planes.n,
                };
                ui.inspected = null;
                ui.inspected_fence = @intCast(edge.id());
                ui.panel = .inspection;
                ui.scroll = 0;
                try frames(scene, 2);
                return ui.inspected_fence != null;
            }
            return false;
        }
        if (eq(u8, what, "stock")) {
            const k = w.population.?.herd.kernel;
            var best_goat: ?u32 = null;
            var best_goat_num: u32 = std.math.maxInt(u32);
            var best_any: ?u32 = null;
            var best_any_num: u32 = std.math.maxInt(u32);
            for (k.s_live, 0..) |live, i| {
                if (live == 0) continue;
                const a = k.stockRow(i);
                if (a.has(park.animals.SF.SF_DEAD | park.animals.SF.SF_GONE) or a.number <= 0) continue;
                const num: u32 = @intFromFloat(a.number);
                if (a.kind == park.spatial.GOAT and num < best_goat_num) {
                    best_goat_num = num;
                    best_goat = num;
                }
                if (num < best_any_num) {
                    best_any_num = num;
                    best_any = num;
                }
            }
            const chosen = best_goat orelse best_any orelse return false;
            scene.orbit.follow = null;
            ui.range.tracking = chosen;
            try frames(scene, 2);
            return ui.range.tracking != null;
        }
        if (eq(u8, what, "dinosaur_dead")) {
            if (comptime @hasDecl(@TypeOf(scene.lobby), "drawOverlay")) {
                const reg = &w.population.?.registry;
                const b = &w.population.?.herd;
                const k = b.kernel;
                var best_slot: ?usize = null;
                var best_num: u32 = std.math.maxInt(u32);
                for (0..reg.slots(.dinosaur)) |i| {
                    if (reg.handle(.dinosaur, i) == null) continue;
                    const d = k.dinoRow(i);
                    if (d.has(park.spatial.DEAD | park.spatial.GONE)) continue;
                    const num: u32 = @intFromFloat(d.number);
                    if (num < best_num) {
                        best_num = num;
                        best_slot = i;
                    }
                }
                const slot = best_slot orelse return false;
                const d = k.dinoRow(slot);
                d.flags = @floatFromInt(@as(u32, @intFromFloat(d.flags)) | park.spatial.DEAD);
                d.age = d.life + 1;
                d.health = 1;
                d.hunger = 0;
                d.thirst = 0;
                const size = 0.4 + 0.6 * d.growth;
                b.plans[slot].meat_kg = @max(0.01, 0.5 * b.plans[slot].mass_kg * size * size * size);
                try act(scene, .{ .animal = slot });
                return scene.orbit.follow != null;
            } else return false;
        }
        if (eq(u8, what, "stock_dead")) {
            if (comptime @hasDecl(@TypeOf(scene.lobby), "drawOverlay")) {
                const b = &w.population.?.herd;
                const k = b.kernel;
                var best_goat: ?u32 = null;
                var best_goat_idx: ?usize = null;
                var best_goat_num: u32 = std.math.maxInt(u32);
                var best_any: ?u32 = null;
                var best_any_idx: ?usize = null;
                var best_any_num: u32 = std.math.maxInt(u32);
                for (k.s_live, 0..) |live, i| {
                    if (live == 0) continue;
                    const a = k.stockRow(i);
                    if (a.has(park.animals.SF.SF_DEAD | park.animals.SF.SF_GONE) or a.number <= 0) continue;
                    const num: u32 = @intFromFloat(a.number);
                    if (a.kind == park.spatial.GOAT and num < best_goat_num) {
                        best_goat_num = num;
                        best_goat = num;
                        best_goat_idx = i;
                    }
                    if (num < best_any_num) {
                        best_any_num = num;
                        best_any = num;
                        best_any_idx = i;
                    }
                }
                const chosen = best_goat orelse best_any orelse return false;
                const idx = best_goat_idx orelse best_any_idx orelse return false;
                const a = k.stockRow(idx);
                a.put(park.animals.SF.SF_DEAD, true);
                b.stock.extra[idx].meat_kg = b.stock.kinds[@intFromFloat(a.kind)].meat_kg;
                scene.orbit.follow = null;
                ui.range.tracking = chosen;
                try frames(scene, 2);
                return ui.range.tracking != null;
            } else return false;
        }
        return false;
    }
    return false;
}

test "interface diff: every element of every view against 0.3.1" {
    _ = @import("uidiff/match.zig");
    const match = @import("uidiff/match.zig");
    const raster = @import("uidiff/raster.zig");
    const alloc = t.allocator;
    var arena_state = std.heap.ArenaAllocator.init(alloc);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const cwd = std.Io.Dir.cwd();
    const shots_dir: ?[]const u8 = if (cwd.readFileAlloc(t.io, ".zig-cache/uidiff/want-shots", arena, .limited(4096))) |raw| blk: {
        const s = std.mem.trim(u8, raw, " \r\n\t");
        break :blk if (s.len > 0) s else ".zig-cache/uidiff/zig-shots";
    } else |_| null;

    var world = try World.init();
    defer world.deinit();

    var atlas: ?raster.Atlas = null;
    defer if (atlas) |*at| at.deinit(alloc);
    if (shots_dir != null) {
        atlas = try raster.Atlas.init(alloc);
        try atlas.?.uploadMap(alloc, &park.world.get().map);
    }

    var out: std.Io.Writer.Allocating = .init(arena);
    var rec = Recorder{ .arena = arena };
    var failed: usize = 0;
    for (views) |name| {
        try world.restore();
        var scene = newScene(&world);
        defer scene.mesh.deinit();
        defer scene.ui.map.deinit();
        defer if (comptime @hasDecl(@TypeOf(scene.lobby), "deinit")) scene.lobby.deinit(t.allocator);
        defer if (comptime @hasDecl(@import("../ui/management/filing.zig"), "close")) @import("../ui/management/filing.zig").close(&scene);
        var temp_profile: TempProfile = .{};
        try temp_profile.attach(&scene);
        defer temp_profile.detach(&scene);
        try frames(&scene, 2);
        const ok = try enter(&scene, name);
        scene.world.time.paused = true;
        scene.ui.mouse = .{ -50, -50 };
        try frames(&scene, 3);
        if (!ok) {
            failed += 1;
            try out.writer.print("{{\"view\":\"{s}\",\"kind\":\"FAILED\"}}\n", .{name});
            continue;
        }
        // Once for hover and scroll limits, once to record.
        try drawView(&scene, name);
        if (comptime @hasDecl(@TypeOf(scene.lobby), "drawOverlay")) {
            if (eq(u8, name, "title.new")) {
                if (scene.lobby.picker.worker) |thread| {
                    thread.join();
                    scene.lobby.picker.worker = null;
                }
            }
        }
        rec.start();
        defer rec.stop();
        try drawView(&scene, name);
        rec.stop();
        try rec.write(&out.writer, name, scene.ui.scale);
        if (shots_dir) |dir| {
            try raster.writeShot(alloc, t.io, dir, name, &atlas.?, scene.mesh.vertices.items, width, height);
        }
    }
    cwd.createDirPath(t.io, ".zig-cache/uidiff") catch {};
    try cwd.writeFile(t.io, .{ .sub_path = ".zig-cache/uidiff/zig.jsonl", .data = out.written() });

    const ref_bytes = cwd.readFileAlloc(t.io, "tests/fixtures/uidiff/godot-0.3.1.jsonl", arena, .limited(32 * 1024 * 1024)) catch {
        std.debug.print("UIDIFF {d} views, {d} could not be opened (.zig-cache/uidiff/zig.jsonl); no godot-0.3.1.jsonl yet\n", .{ views.len, failed });
        return error.MissingReferenceFixture;
    };
    const known_bytes = cwd.readFileAlloc(t.io, "tests/fixtures/uidiff/known.tsv", arena, .limited(8 * 1024 * 1024)) catch "";
    const accepted_bytes = cwd.readFileAlloc(t.io, "tests/fixtures/uidiff/accepted.tsv", arena, .limited(8 * 1024 * 1024)) catch "";
    const unstable_bytes = cwd.readFileAlloc(t.io, "tests/fixtures/uidiff/unstable.tsv", arena, .limited(8 * 1024 * 1024)) catch "";

    const ref_by_view = try match.parseJsonl(arena, ref_bytes);
    const zig_by_view = try match.parseJsonl(arena, out.written());
    const known = try match.loadTsvList(arena, known_bytes);
    const accepted = try match.loadTsvList(arena, accepted_bytes);
    const unstable = try match.loadTsvList(arena, unstable_bytes);

    var recorded_views = std.StringHashMap(void).init(arena);
    var all_findings: std.ArrayList(match.Finding) = .empty;
    for (views) |name| {
        const rv = if (ref_by_view.get(name)) |l| l.items else &.{};
        const zv = if (zig_by_view.get(name)) |l| l.items else &.{};
        if (rv.len > 0 or zv.len > 0) try recorded_views.put(name, {});
        const view_findings = try match.diffView(arena, name, rv, zv);
        try all_findings.appendSlice(arena, view_findings);
    }
    const applied = try match.applyLists(arena, &recorded_views, all_findings.items, known.items, accepted.items, unstable.items);
    var rep_out: std.Io.Writer.Allocating = .init(arena);
    try match.writeReportJsonl(&rep_out.writer, applied.findings);
    try cwd.writeFile(t.io, .{ .sub_path = ".zig-cache/uidiff/report.jsonl", .data = rep_out.written() });

    std.debug.print("UIDIFF {d} views ({d} unopened): diff={d} known={d} accepted={d} fixed={d} stale={d} unstable={d}\n", .{
        views.len, failed, applied.diff_count, applied.known_count, applied.accepted_count, applied.fixed_count, applied.stale_count, applied.unstable_count,
    });
    var shown: usize = 0;
    for (applied.findings) |f| {
        if (f.status == .diff or f.status == .fixed or f.status == .stale) {
            if (shown < 40) {
                std.debug.print("  {s} {s} {s} {s}: ref={s} zig={s}\n", .{ @tagName(f.status), f.view, f.element, f.field, f.ref_val, f.zig_val });
                shown += 1;
            }
        }
    }
    try t.expectEqual(@as(usize, 0), failed);
    try t.expectEqual(@as(usize, 0), applied.diff_count + applied.fixed_count + applied.stale_count);
}

test "title menu tab switching clears sibling title modals" {
    if (comptime @hasDecl(@TypeOf(@as(Scene, undefined).lobby), "drawOverlay")) {
        var world = try World.init();
        defer world.deinit();
        var scene = newScene(&world);
        defer scene.mesh.deinit();
        defer scene.ui.map.deinit();
        defer scene.lobby.deinit(t.allocator);
        defer @import("../ui/management/filing.zig").close(&scene);
        var temp_profile: TempProfile = .{};
        try temp_profile.attach(&scene);
        defer temp_profile.detach(&scene);
        scene.ui.at_title = true;
        scene.lobby.showcase = "showcase.save";
        scene.lobby.notices_path = "assets/licenses/credits.txt";

        _ = try scene.activate(.{ .file = .open });
        try t.expectEqual(.open, scene.ui.browser.mode);
        try t.expectEqual(@as(?hud.Page, null), scene.ui.menu);
        try t.expectEqual(.home, scene.lobby.page);

        _ = try scene.activate(.{ .challenge = .{ .browse = .exercises } });
        try t.expectEqual(.closed, scene.ui.browser.mode);
        try t.expectEqual(@as(?hud.Page, null), scene.ui.menu);
        try t.expectEqual(.challenge, scene.lobby.page);

        _ = try scene.activate(.{ .challenge = .{ .browse = .missions } });
        try t.expectEqual(.closed, scene.ui.browser.mode);
        try t.expectEqual(@as(?hud.Page, null), scene.ui.menu);
        try t.expectEqual(.challenge, scene.lobby.page);

        _ = try scene.activate(.{ .page = .graphics });
        try t.expectEqual(.closed, scene.ui.browser.mode);
        try t.expectEqual(@as(?hud.Page, .graphics), scene.ui.menu);
        try t.expectEqual(.home, scene.lobby.page);

        _ = try scene.activate(.{ .title = .credits });
        try t.expectEqual(.closed, scene.ui.browser.mode);
        try t.expectEqual(@as(?hud.Page, null), scene.ui.menu);
        try t.expectEqual(.credits, scene.lobby.page);

        _ = try scene.activate(.{ .file = .open });
        try t.expectEqual(.open, scene.ui.browser.mode);
        try t.expectEqual(@as(?hud.Page, null), scene.ui.menu);
        try t.expectEqual(.home, scene.lobby.page);

        _ = try scene.activate(.close);
        try t.expectEqual(.closed, scene.ui.browser.mode);
        try t.expectEqual(@as(?hud.Page, null), scene.ui.menu);
        try t.expectEqual(.home, scene.lobby.page);
    }
}
