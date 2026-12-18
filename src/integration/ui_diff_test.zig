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
};

pub const World = struct {
    session: Session,
    start: []u8,

    pub fn init() !World {
        var data = try @import("catalog.zig").Catalog.defaults(t.allocator);
        defer data.deinit();
        const island = try @import("../world/island.zig").showcase(t.allocator, &data, 3, 192, .park);
        var session = Session{ .source = island.bytes, .world = try sim.Simulation.init(try Capture.parse(island.bytes), t.allocator) };
        errdefer session.deinit();
        try @import("../game/openings/showcase.zig").furnish(&session.world);
        return .{ .session = session, .start = try session.world.checkpoint(t.allocator) };
    }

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
    const info = scene.hudInfo();
    try hud.render(&scene.ui, &scene.mesh, scene.width, scene.height, info, scene.world, scene.orbit, if (scene.tools) |*tools| tools else null);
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
            var i: usize = 0;
            while (i < 4096) : (i += 1) if (reg.handle(.dinosaur, i) != null) break;
            if (i == 4096) return false;
            try act(scene, .{ .animal = i });
            return scene.orbit.follow != null;
        }
        if (eq(u8, what, "building")) {
            const data = w.catalog.?.data();
            for (w.buildings.rows.items) |row| if (eq(u8, data.buildings[row.kind].id, "restaurant")) {
                ui.inspected = row.id;
                ui.inspected_fence = null;
                ui.scroll = 0;
                ui.panel = .inspection;
                try frames(scene, 2);
                return true;
            };
            return false;
        }
        if (eq(u8, what, "guest")) {
            _ = try scene.keyboard(sdl.SDLK_G);
            if (scene.inspector) |*panel| {
                panel.nextGuest(w.visits.parties.items);
                ui.guests.page = .guest;
            }
            try frames(scene, 2);
            return scene.inspector != null;
        }
        return false;
    }
    return false;
}

test "interface diff: every element of every view against 0.3.1" {
    const alloc = t.allocator;
    var arena_state = std.heap.ArenaAllocator.init(alloc);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    var world = try World.init();
    defer world.deinit();
    var out: std.Io.Writer.Allocating = .init(arena);
    var rec = Recorder{ .arena = arena };
    var failed: usize = 0;
    for (views) |name| {
        try world.restore();
        var scene = newScene(&world);
        defer scene.mesh.deinit();
        defer scene.ui.map.deinit();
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
        try drawInterface(&scene);
        rec.start();
        defer rec.stop();
        try drawInterface(&scene);
        rec.stop();
        try rec.write(&out.writer, name, scene.ui.scale);
    }
    std.Io.Dir.cwd().createDirPath(t.io, ".zig-cache/uidiff") catch {};
    try std.Io.Dir.cwd().writeFile(t.io, .{ .sub_path = ".zig-cache/uidiff/zig.jsonl", .data = out.written() });
    std.debug.print("UIDIFF {d} views, {d} could not be opened (.zig-cache/uidiff/zig.jsonl)\n", .{ views.len, failed });
}
