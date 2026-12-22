//! The player states of the key comparison with Godot 0.3.1
//! (tools/inputdiff/README.md): how each is set up in the engine and what is
//! read from it. Shared by the headless test (input_diff_test.zig) and the
//! Godot host's `--inputdiff` gate (src/godot/inputdiff.zig), so both stage
//! every state the same way and their tables match line for line (G2a).
const std = @import("std");
const park = @import("park");
const sdl = @import("sdl");
const view = @import("../view.zig");
const Scene = view.Scene;
const Session = @import("../presentation/platform/session.zig").Session;
const sim = @import("../game/simulation/simulation.zig");
const entities = @import("../game/simulation/entities.zig");
const owner = @import("../game/player/owner.zig");
const palette = @import("../ui/palette.zig");
const edit = @import("../presentation/edit.zig");
const Tools = @import("../ui/management/build_tools.zig").Tools;
const Orbit = @import("../presentation/rendering/camera.zig").Orbit;
const Mesh = @import("../presentation/rendering/mesh.zig").Mesh;
const Capture = @import("../saves/format.zig").Capture;
const Catalog = @import("catalog.zig").Catalog;
const Text = []const u8;

/// Which 0.3.1 run a state belongs to (RUNS in tools/inputdiff/godot.py).
pub const Run = enum { park, reserve, survival, summit, rex };

/// The states of tools/inputdiff/record.gd, run by run, each in its order.
pub const park_states = [_]Text{
    "overview",           "overview.walk_tool", "overview.path_tool",    "overview.fence_tool",
    "overview.place",     "overview.menu",      "overview.manager",      "overview.finances",
    "overview.dinosaurs", "overview.staff",     "overview.paleontology", "walk.third",
    "walk.first",         "walk.crouch",        "swim",                  "drive.ranger",
    "drive.maintenance",  "drive.medic",        "fly.air",               "fly.ground",
    "room",               "drive.moving",       "ride.tour",             "desk",
    "deck",
};
pub const reserve_states = [_]Text{
    "reserve.overview",   "reserve.overview.window", "reserve.overview.menu",
    "reserve.walk.third", "reserve.walk.first",      "reserve.walk.crouch",
    "reserve.walk.prone", "reserve.pack",            "reserve.swim",
};
pub const survival_states = [_]Text{
    "survival.walk.third", "survival.walk.first", "survival.walk.crouch", "survival.walk.prone",
    "survival.pack",       "survival.room",       "survival.menu",
};
pub const summit_states = [_]Text{
    "mission.summit.walk.third", "mission.summit.walk.first", "mission.summit.walk.crouch",
    "mission.summit.walk.prone", "mission.summit.pack",       "mission.summit.menu",
};
pub const rex_states = [_]Text{ "mission.rex.third", "mission.rex.first", "mission.rex.menu" };
/// Every state, in the order both tables list them.
pub const states = park_states ++ reserve_states ++ survival_states ++ summit_states ++ rex_states;

pub fn runOf(state: Text) Run {
    const starts = std.mem.startsWith;
    if (starts(u8, state, "reserve.")) return .reserve;
    if (starts(u8, state, "survival.")) return .survival;
    if (starts(u8, state, "mission.summit.")) return .summit;
    if (starts(u8, state, "mission.rex.")) return .rex;
    return .park;
}

pub const fields = [_]Text{ "view", "person", "window", "tool", "speed", "map", "ui", "stats", "stance" };
pub const Snap = [fields.len]Text;

/// One fixed frame of the desktop loop without drawing: input, then the
/// world, then the events the HUD reads.
pub fn frame(scene: *Scene) !void {
    const dt: f32 = 1.0 / 60.0;
    _ = try scene.events(&sdl.window, dt);
    _ = try scene.advance(dt, std.time.ns_per_s / 60, .interactive, 0);
    scene.observe();
}

pub fn frames(scene: *Scene, n: usize) !void {
    for (0..n) |_| try frame(scene);
}

pub fn snap(scene: *Scene) Snap {
    const w = scene.world;
    const ui = &scene.ui;
    const p = &w.owner;
    // Playing the animal, 0.3.1's rig followed the animal: view `animal`.
    const animal = w.scenario.playingAnimal();
    const active = p.mode != .map or animal;
    // Asleep, 0.3.1's player was busy "camp": the rest view.
    const v: Text = if (animal) "animal" else if (w.survival.life.asleep) "rest" else switch (p.mode) {
        .map => "overview",
        .foot => if (p.swimming) "swim" else "foot",
        .room => "room",
        .deck => "deck",
        .ride, .balloon => "ride",
        .drive => "drive",
        .fly => "fly",
        .sitting => "sit",
    };
    const window: Text = if (ui.menu != null) "menu" else if (scene.finances != null) "finances" else if (scene.roster != null) "staff" else if (scene.inspector != null) "guests" else if (ui.show_awards) "awards" else switch (ui.panel) {
        .none => if (ui.at_desk) "desk" else "none",
        .office, .solitaire, .pinball => "desk",
        .paleo => "paleontology",
        .report => "park",
        else => @tagName(ui.panel),
    };
    const first = if (animal) w.scenario.first else p.first;
    return .{
        v,
        if (!active) "-" else if (first) "first" else "third",
        window,
        if (active) "-" else toolName(scene),
        // The Esc menu holds the world still, as 0.3.1's pause did.
        // Asleep the reserve runs at 4x without changing the chosen speed
        // (Simulation.playerFrame), as 0.3.1's SLEEP_SPEED.
        switch (if (w.time.paused or ui.menu != null) 0 else if (w.isReserve() and w.survival.life.asleep) 4 else w.time.speed) {
            0 => "0",
            1 => "1",
            2 => "2",
            4 => "4",
            else => "?",
        },
        if (ui.settings.minimap) "on" else "off",
        if (scene.overlay) "on" else "off",
        if (ui.settings.stats) "on" else "off",
        if (!active or animal) "-" else @tagName(p.stance),
    };
}

fn toolName(scene: *Scene) Text {
    const ui = &scene.ui;
    if (scene.tools) |*tools| {
        if (tools.mode == .hatch) return "hatch";
        const data = scene.world.catalog.?.data();
        return data.buildings[tools.choices[tools.index]].id;
    }
    if (scene.editor.active) {
        const b = edit.brushes[scene.editor.index];
        return switch (b.extra) {
            .pond => "pond",
            .bulldoze => "bulldoze",
            .grass => "grass",
            .log => "log",
            .regular => switch (b.tool) {
                .level => "flatten",
                .high_fence => "high",
                else => @tagName(b.tool),
            },
        };
    }
    if (ui.measuring) return "measure";
    if (ui.placing_owner) return "walk";
    return "select";
}

/// Changed fields as `field=value` with spaces between, like record.gd.
pub fn line(buf: []u8, now: Snap, before: ?Snap, spent: i64) ![]const u8 {
    var out = std.Io.Writer.fixed(buf);
    var any = false;
    for (fields, 0..) |f, i| {
        if (before) |b| if (std.mem.eql(u8, b[i], now[i])) continue;
        if (any) try out.writeByte(' ');
        try out.print("{s}={s}", .{ f, now[i] });
        any = true;
    }
    if (spent != 0) {
        if (any) try out.writeByte(' ');
        try out.print("spent={d}", .{spent});
        any = true;
    }
    if (!any) try out.writeByte('-');
    return out.buffered();
}

/// What the key put in front of the player: the notice, new lines in the
/// message feed and the walking tips, as 0.3.1's posts were gathered.
pub fn said(arena: std.mem.Allocator, scene: *const Scene) ![]const u8 {
    const ui = &scene.ui;
    var out: std.Io.Writer.Allocating = .init(arena);
    const notice = ui.notice[0..ui.notice_len];
    if (ui.walk_tips > 0) try out.writer.writeAll("Walking. (tips)");
    for (ui.news.lines) |entry| {
        const text = entry.bytes[0..entry.len];
        if (entry.len == 0 or std.mem.eql(u8, text, notice)) continue;
        if (out.written().len != 0) try out.writer.writeAll(" | ");
        try out.writer.writeAll(text);
    }
    if (notice.len != 0) {
        if (out.written().len != 0) try out.writer.writeAll(" | ");
        try out.writer.writeAll(notice);
    }
    return out.written();
}

fn resumePark(s: *sim.Simulation, input: Capture, a: std.mem.Allocator) !void {
    s.deinit();
    park.world.reset();
    try sim.loadMap(input, a);
    s.* = try sim.Simulation.init(input, a);
}

fn helipad(s: *sim.Simulation) !u32 {
    const id = s.buildings.next_id;
    try s.submit(.{ .grant = 100000 });
    try s.submit(.{ .build = .{ .type = "helipad", .x = 45, .z = 6 } });
    while (s.time.tick < 1550 and s.ops.at(id, 0) == null) try s.step();
    const assigned = s.ops.at(id, 0) orelse return error.HelipadUnstaffed;
    if (assigned.duty.post.role != .helicopter) return error.UnexpectedHelipadRole;
    return id;
}

fn put(e: *entities.Entity, x: f64, z: f64) void {
    e.x = x;
    e.z = z;
    e.y = park.world.get().map.roadY(x, z);
}

fn lot(s: *sim.Simulation, kind: Text) ?u32 {
    const data = s.catalog.?.data();
    for (s.buildings.rows.items) |row| if (std.mem.eql(u8, data.buildings[row.kind].id, kind)) return row.id;
    return null;
}

/// One run's world, saved once and restored for every case.
pub const World = struct {
    alloc: std.mem.Allocator,
    run: Run,
    session: Session,
    start: []u8,
    /// `start`, read and checked once. Its digest took most of the time of
    /// every case in a Debug build.
    opened: Capture,
    spot: [3]f32 = .{ 0, 0, 0 },
    swim: ?[2]f64 = null,

    pub fn init(alloc: std.mem.Allocator, run: Run) !World {
        var data = try Catalog.defaults(alloc);
        defer data.deinit();
        const island = switch (run) {
            .park => try @import("../world/island.zig").create(alloc, &data, 12345, 128),
            // 0.3.1's --reserve, recorded without --stock (README).
            .reserve => try @import("../world/island.zig").startAt(alloc, &data, 12345, 128, .reserve, .empty, 0),
            .survival => try @import("../world/island.zig").startAt(alloc, &data, 12345, 128, .survival, .normal, 0),
            .summit, .rex => try @import("../game/missions/scenario.zig").start(alloc, &data, if (run == .summit) .summit else .rex, false),
        };
        // The generator leaves its map loaded, as the title does.
        var self = World{ .alloc = alloc, .run = run, .session = .{ .source = island.bytes, .world = try sim.Simulation.init(try Capture.parse(island.bytes), alloc) }, .start = undefined, .opened = undefined };
        errdefer park.world.shutdown();
        errdefer self.session.deinit();
        const s = &self.session.world;
        switch (run) {
            .park => {
                try @import("../game/simulation/command.zig").load(s, @import("content").file("examples/operations.json"));
                while (s.time.tick < 1100) try s.step();
                _ = try helipad(s);
                try s.step();
                self.findPlaces(null);
            },
            .reserve => {
                try s.step();
                self.findPlaces(@import("../world/island.zig").landing(&park.world.get().map));
            },
            .survival => {
                try s.step();
                self.findPlaces(@import("../world/island.zig").landing(&park.world.get().map));
                try self.camp();
            },
            .summit, .rex => {
                try s.submit(.{ .scenario = .begin });
                try s.step();
                self.findPlaces(null);
            },
        }
        self.start = try s.checkpoint(alloc);
        errdefer alloc.free(self.start);
        self.opened = try Capture.parse(self.start);
        return self;
    }

    pub fn deinit(self: *World) void {
        self.alloc.free(self.start);
        self.session.deinit();
        park.world.shutdown();
    }

    /// Every case starts from the same checkpoint.
    pub fn restore(self: *World) !void {
        try resumePark(&self.session.world, self.opened, self.alloc);
    }

    /// The camp 0.3.1's `--camp` puts up beside the landing (main.gd
    /// `_camp_look`): a cabin and a fire, then the pack it leaves the owner
    /// with. 0.3.1 started from 60 wood, past this pack's 40 (`wood_max`),
    /// which a reload refuses (`OverloadedPack`), so the pack starts full.
    fn camp(self: *World) !void {
        const s = &self.session.world;
        const camps = @import("../game/survival/camp.zig");
        const m = &park.world.get().map;
        // As `_camp_look`, rings out from 12 cells inland of the spot to
        // the first ground with room for the cabin.
        const from = [2]f64{ self.spot[0], self.spot[2] + 12 };
        s.survival.life.pack = .{ .wood = @import("../game/survival/camp_supplies.zig").wood_max };
        const found = search: {
            for (0..60) |r| for (0..16) |k| {
                const a = @as(f64, @floatFromInt(k)) * std.math.tau / 16;
                const radius: f64 = @floatFromInt(r);
                const x = from[0] + @round(@cos(a) * radius);
                const z = from[1] + @round(@sin(a) * radius);
                const edge: f64 = @floatFromInt(m.n - 2);
                if (x < 2 or z < 2 or x > edge or z > edge) continue;
                owner.place(s, x, z, 0) catch continue;
                const site = camps.preview(s, .cabin) orelse continue;
                camps.check(s, .cabin, site) catch continue;
                break :search [2]f64{ x, z };
            };
            return error.NoCampSite;
        };
        self.spot = .{ @floatCast(found[0]), 0, @floatCast(found[1]) };
        try s.submit(.{ .survival = .{ .build = .cabin } });
        try s.step();
        s.owner.yaw = -std.math.pi * 0.5;
        s.survival.life.pack.wood = @max(s.survival.life.pack.wood, 3);
        try s.submit(.{ .survival = .{ .build = .fire } });
        try s.step();
        // Beside the fire, with the pack and the needs 0.3.1 left him.
        const sites = s.survival.sites.items;
        if (sites.len == 0 or !sites[sites.len - 1].lit()) return error.NoCampFire;
        const fire = camps.point(sites[sites.len - 1].cell);
        for ([_][2]f64{ .{ 1.2, 0 }, .{ -1.2, 0 }, .{ 0, 1.2 }, .{ 0, -1.2 } }) |d| {
            owner.place(s, fire.x + d[0], fire.z + d[1], std.math.atan2(-d[0], -d[1])) catch continue;
            if (camps.nearFire(s, 2.6) != null) break;
        } else return error.NoCampFire;
        s.survival.life.pack = .{ .wood = 14, .raw = 3, .cooked = 2 };
        s.owner.hunger = 0.38;
        s.owner.thirst = 0.22;
        s.owner.health = 0.92;
        s.owner.energy = 0.64;
        try s.step();
    }

    /// The spot every walk starts from: beside the park's headquarters, or
    /// a few cells inland from a reserve's landing. Then the nearest water
    /// deep enough to swim in.
    fn findPlaces(self: *World, landing: ?u32) void {
        const m = &park.world.get().map;
        const terrain = @import("../game/player/owner_terrain.zig");
        const s = &self.session.world;
        const n: f64 = @floatFromInt(m.n);
        var cx: f64 = n / 2;
        var cz: f64 = n / 2;
        if (landing) |cell| {
            const size: u32 = @intCast(m.n);
            cx = @floatFromInt(cell % size);
            cz = @floatFromInt(cell / size + 6);
            self.spot = .{ @floatCast(cx + 0.5), 0, @floatCast(cz + 0.5) };
        } else if (self.run == .summit or self.run == .rex) {
            self.spot = .{ @floatCast(s.owner.x), 0, @floatCast(s.owner.z) };
            cx = s.owner.x;
            cz = s.owner.z;
        } else {
            if (lot(s, "park_hq")) |hq| if (s.buildings.index(hq)) |i| {
                cx = @floatFromInt(s.buildings.rows.items[i].site.x);
                cz = @floatFromInt(s.buildings.rows.items[i].site.z);
            };
            self.spot = .{ @floatCast(cx + 6), 0, @floatCast(cz + 6) };
        }
        var best: f64 = std.math.inf(f64);
        var z: f64 = 1;
        while (z < n - 1) : (z += 1) {
            var x: f64 = 1;
            while (x < n - 1) : (x += 1) {
                if (terrain.depth(m, .{ .x = x + 0.5, .z = z + 0.5 }) < terrain.swim_depth + 0.5) continue;
                const d = (x - cx) * (x - cx) + (z - cz) * (z - cz);
                if (d < best) {
                    best = d;
                    self.swim = .{ x + 0.5, z + 0.5 };
                }
            }
        }
    }
};

pub fn newScene(world: *World, io: std.Io, alloc: std.mem.Allocator) Scene {
    return .{
        .world = &world.session.world,
        .session = &world.session,
        .window = null,
        .io = io,
        .active = true,
        .orbit = Orbit.home(&world.session.world, @floatFromInt(park.world.get().map.n)),
        .renderer = undefined,
        .width = 1280,
        .height = 720,
        .mesh = Mesh.init(alloc),
    };
}

fn walkTo(scene: *Scene, at: [3]f32, first: bool) !bool {
    // A camp or a mission starts with the owner already on foot.
    if (!scene.world.owner.active()) {
        scene.orbit.target = at;
        _ = try scene.activate(.walk);
        _ = try scene.activate(.walk);
        try frames(scene, 2);
    }
    if (scene.world.owner.mode != .foot) return false;
    if (scene.world.owner.first != first) _ = try scene.activate(.walk_view);
    try frames(scene, 2);
    return scene.world.owner.first == first;
}

fn stance(scene: *Scene, world: *World, pose: owner.Stance) !bool {
    if (!try walkTo(scene, world.spot, false)) return false;
    scene.walk.press(&scene.world.owner, if (pose == .crouch) .crouch else .prone);
    try frames(scene, 3);
    return scene.world.owner.stance == pose;
}

fn take(scene: *Scene, world: *World, kind: Text) !bool {
    const s = scene.world;
    const id = lot(s, kind) orelse return false;
    const handle = (s.ops.at(id, 0) orelse return false).duty.person;
    if (!try walkTo(scene, world.spot, false)) return false;
    s.submit(.{ .owner = .{ .take = handle } }) catch return false;
    try frames(scene, 3);
    return s.owner.mode == .drive or s.owner.mode == .fly;
}

/// Inside a building through its door, as 0.3.1's `pl.enter(b)`.
fn inside(scene: *Scene, world: *World, kind: Text) !bool {
    const s = scene.world;
    const id = lot(s, kind) orelse return false;
    if (!try walkTo(scene, world.spot, false)) return false;
    @import("../game/buildings/rooms.zig").enter(s, id) catch return false;
    try frames(scene, 3);
    return s.owner.mode == .room;
}

/// The same state as record.gd's `_enter`, reached the way a player would
/// where the viewer has a semantic action for it.
pub fn enter(scene: *Scene, world: *World, state: Text) !bool {
    const s = scene.world;
    const eq = std.mem.eql;
    // Reserves, camps and missions share their states past the prefix.
    const local: Text = switch (world.run) {
        .park => state,
        .reserve => state["reserve.".len..],
        .survival => state["survival.".len..],
        .summit => state["mission.summit.".len..],
        .rex => state["mission.rex.".len..],
    };
    // 0.3.1's camp had the axe in hand (`_camp_look`).
    if (world.run == .survival) scene.ui.survival.held = .timber;
    if (world.run == .rex) {
        if (eq(u8, local, "menu")) {
            _ = try scene.activate(.menu);
            return scene.ui.menu != null;
        }
        const first = eq(u8, local, "first");
        if (s.scenario.first != first) try s.submit(.{ .scenario = .view });
        try frames(scene, 3);
        return s.scenario.playingAnimal() and s.scenario.first == first;
    }
    if (world.run != .park) {
        if (eq(u8, local, "overview")) return !s.owner.active();
        if (eq(u8, local, "overview.window")) {
            _ = try scene.activate(.census);
            return scene.ui.panel == .reserve;
        }
        if (eq(u8, local, "overview.menu")) {
            _ = try scene.activate(.menu);
            return scene.ui.menu != null;
        }
        if (eq(u8, local, "walk.third")) return walkTo(scene, world.spot, false);
        if (eq(u8, local, "walk.first")) return walkTo(scene, world.spot, true);
        if (eq(u8, local, "walk.crouch")) return stance(scene, world, .crouch);
        if (eq(u8, local, "walk.prone")) return stance(scene, world, .prone);
        if (eq(u8, local, "pack")) {
            if (!try walkTo(scene, world.spot, false)) return false;
            _ = try scene.activate(.{ .survival = .inventory });
            try frames(scene, 2);
            return scene.ui.panel == .inventory;
        }
        if (eq(u8, local, "menu")) {
            if (!try walkTo(scene, world.spot, false)) return false;
            _ = try scene.activate(.menu);
            return scene.ui.menu != null;
        }
        if (eq(u8, local, "room")) return inside(scene, world, "camp_cabin");
        if (!eq(u8, local, "swim")) return false;
    }
    if (eq(u8, local, "overview")) return true;
    if (eq(u8, local, "overview.walk_tool")) {
        _ = try scene.activate(.walk);
        return scene.ui.placing_owner;
    }
    if (eq(u8, local, "overview.path_tool") or eq(u8, local, "overview.fence_tool")) {
        _ = try scene.activate(.{ .select = palette.findTool(if (eq(u8, local, "overview.path_tool")) .path else .fence) });
        return scene.editor.active;
    }
    if (eq(u8, local, "overview.place")) {
        const data = s.catalog.?.data();
        const tools = Tools.init(data);
        for (tools.choices[0..tools.count], 0..) |c, i| if (eq(u8, data.buildings[c].id, "food_stand")) {
            _ = try scene.activate(.{ .select = .{ .kind = .building, .index = i } });
            return scene.tools != null;
        };
        return false;
    }
    if (eq(u8, local, "overview.menu")) {
        _ = try scene.activate(.menu);
        return scene.ui.menu != null;
    }
    if (eq(u8, local, "overview.manager")) {
        _ = try scene.activate(.advice);
        return scene.ui.panel == .advice;
    }
    if (eq(u8, local, "overview.finances")) {
        _ = try scene.activate(.{ .key = sdl.SDLK_F });
        return scene.finances != null;
    }
    if (eq(u8, local, "overview.dinosaurs")) {
        _ = try scene.activate(.dinosaurs);
        return scene.ui.panel == .dinosaurs;
    }
    if (eq(u8, local, "overview.staff")) {
        _ = try scene.activate(.{ .key = sdl.SDLK_J });
        return scene.roster != null;
    }
    if (eq(u8, local, "overview.paleontology")) {
        _ = try scene.activate(.paleo);
        return scene.ui.panel == .paleo;
    }
    if (eq(u8, local, "walk.third")) return walkTo(scene, world.spot, false);
    if (eq(u8, local, "walk.first")) return walkTo(scene, world.spot, true);
    if (eq(u8, local, "walk.crouch")) return stance(scene, world, .crouch);
    if (eq(u8, local, "swim")) {
        const at = world.swim orelse return false;
        if (!try walkTo(scene, world.spot, false)) return false;
        s.owner.x = at[0];
        s.owner.z = at[1];
        try owner.steer(s, .{ .yaw = s.owner.yaw, .pitch = s.owner.pitch, .ticks = 1 });
        try frames(scene, 3);
        return s.owner.swimming;
    }
    if (eq(u8, local, "drive.ranger")) return take(scene, world, "ranger_station");
    if (eq(u8, local, "drive.maintenance")) return take(scene, world, "maintenance");
    if (eq(u8, local, "drive.medic")) return take(scene, world, "first_aid");
    if (eq(u8, local, "fly.ground")) return take(scene, world, "helipad");
    if (eq(u8, local, "fly.air")) {
        if (!try take(scene, world, "helipad")) return false;
        try owner.steer(s, .{ .lift = 1, .yaw = s.owner.yaw, .pitch = s.owner.pitch, .ticks = 900 });
        for (0..120) |_| try s.step();
        try owner.steer(s, .{ .yaw = s.owner.yaw, .pitch = s.owner.pitch, .ticks = 1 });
        try frames(scene, 2);
        return s.owner.mode == .fly and s.owner.y > park.world.get().map.groundY(s.owner.x, s.owner.z) + 5;
    }
    if (eq(u8, local, "drive.moving")) {
        // As "tab returns to the park view from a moving jeep" in
        // ride_test.zig: the jeep set down on the road, then driven.
        const id = lot(s, "ranger_station") orelse return false;
        const h = (s.ops.at(id, 0) orelse return false).duty.person;
        put(s.population.?.registry.get(h) orelse return false, 164, 120);
        const motor = &(s.ops.find(h) orelse return false).duty.motor;
        motor.yaw = 0;
        motor.oriented = true;
        if (!try walkTo(scene, world.spot, false)) return false;
        s.submit(.{ .owner = .{ .take = h } }) catch return false;
        try frames(scene, 3);
        try s.submit(.{ .owner = .{ .move = .{ .forward = 1, .ticks = 45, .yaw = s.owner.yaw } } });
        for (0..20) |_| try s.step();
        return s.owner.mode == .drive and @abs(s.owner.velocity) > 0.6;
    }
    if (eq(u8, local, "ride.tour")) {
        // As the safari test in ride_test.zig: in at the station door.
        // A restored park lists its stations on its first tick.
        if (!try walkTo(scene, world.spot, false)) return false;
        if (s.ops.stations.items.len == 0) try s.step();
        if (s.ops.stations.items.len == 0) return false;
        const station = s.ops.stations.items[0].lot;
        const door = @import("../game/buildings/construction.zig").door(s.buildings.get(station).?, s.catalog.?.data(), s.time.tick);
        const from = @import("../game/staff/staff_walk.zig").center(&park.world.get().map, door);
        const to = @import("../game/staff/dispatch_air.zig").pad(s, station);
        try owner.place(s, from.x, from.z, std.math.atan2(to.x - from.x, to.z - from.z));
        const jeep = (s.ops.at(station, 0) orelse return false).duty.person;
        s.submit(.{ .owner = .use }) catch return false;
        // 0.3.1's case rides a jeep already out on the track.
        for (0..300) |_| {
            if ((s.ops.find(jeep) orelse return false).duty.phase == .touring) break;
            try s.step();
        }
        try frames(scene, 3);
        return s.owner.mode == .ride and s.ops.find(jeep).?.duty.phase == .touring;
    }
    if (eq(u8, local, "room")) {
        const id = lot(s, "restaurant") orelse return false;
        const i = s.buildings.index(id).?;
        try @import("../game/visitors/visitor_decisions.zig").prepare(s);
        const door = s.visits.loads.items[i].door;
        const at = @import("../game/staff/staff_walk.zig").center(&park.world.get().map, door);
        if (!try walkTo(scene, world.spot, false)) return false;
        try owner.place(s, at.x, at.z, s.owner.yaw);
        s.submit(.{ .owner = .use }) catch return false;
        try frames(scene, 3);
        return s.owner.mode == .room;
    }
    if (eq(u8, local, "desk")) {
        // 0.3.1's `pl.enter(hq)` then `pl.use_desk()`: in the office and
        // seated at the computer, as the host's enterRoom(sit_office).
        if (!try inside(scene, world, "park_hq")) return false;
        const rooms = @import("../game/buildings/rooms.zig");
        const rf = rooms.current(s) orelse return false;
        const p = &s.owner;
        for (rf.layout.uses) |seat| if (eq(u8, seat.action, "computer")) {
            p.x = rf.origin[0] + seat.x;
            p.z = rf.origin[2] + seat.z;
            p.yaw = 1.5 * std.math.pi;
            p.pitch = if (p.first) -0.5 else -0.18;
            p.sync();
            p.stop();
            break;
        };
        scene.ui.desktop = .{};
        scene.ui.desktop.start = false;
        scene.ui.at_desk = true;
        scene.ui.panel = .office;
        scene.ui.scroll = 0;
        scene.overlay = true;
        try frames(scene, 3);
        return s.owner.mode == .room and scene.ui.at_desk;
    }
    if (eq(u8, local, "deck")) {
        // 0.3.1's `pl.walk_deck(vp)`: up the stairs and on the deck itself.
        const id = lot(s, "viewing_platform") orelse return false;
        if (!try walkTo(scene, world.spot, false)) return false;
        const way = @import("../game/buildings/decks.zig").route(s, id) orelse return false;
        const pt = way.points[0];
        try owner.place(s, pt[0], pt[2], s.owner.yaw);
        owner.enterDeck(s, id) catch return false;
        s.owner.deck_dist = way.total;
        const pose = way.sample(way.total, false);
        s.owner.x = pose.pos[0];
        s.owner.y = pose.pos[1];
        s.owner.z = pose.pos[2];
        try frames(scene, 3);
        return s.owner.mode == .deck;
    }
    return false;
}
