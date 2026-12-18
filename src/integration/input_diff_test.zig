//! Keys against Godot 0.3.1. Each case puts the player in a state, presses one
//! key through the viewer's own input path and records what changed: the
//! view, first or third person, the open window, the tool, the speed, the map,
//! the interface, the stats, the stance, money spent and the message shown.
//! tools/inputdiff/godot.py recorded the same cases from 0.3.1 into
//! tests/fixtures/inputdiff/godot-0.3.1.tsv. Every difference fails unless
//! accepted.tsv names it (an approved change in docs/engine-changes.md) or
//! known.tsv lists it as a bug still to fix. A known line that no longer
//! differs fails too, so the list only shrinks. See tools/inputdiff/README.md.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const sdl = @import("sdl");
const view = @import("../view.zig");
const Scene = view.Scene;
const Session = @import("../presentation/platform/session.zig").Session;
const sim = @import("../game/simulation/simulation.zig");
const owner = @import("../game/player/owner.zig");
const palette = @import("../ui/palette.zig");
const edit = @import("../presentation/edit.zig");
const Tools = @import("../ui/management/build_tools.zig").Tools;
const Orbit = @import("../presentation/rendering/camera.zig").Orbit;
const Mesh = @import("../presentation/rendering/mesh.zig").Mesh;
const Capture = @import("../saves/format.zig").Capture;
const Text = []const u8;

const reference = @embedFile("inputdiff_godot");
const accepted = @embedFile("inputdiff_accepted");
const known = @embedFile("inputdiff_known");

const Key = struct { name: Text, code: u32 };
/// The same keys, by the same names, as KEYS in tools/inputdiff/record.gd.
const keys = [_]Key{
    .{ .name = "Escape", .code = sdl.SDLK_ESCAPE },       .{ .name = "Tab", .code = sdl.SDLK_TAB },
    .{ .name = "Space", .code = sdl.SDLK_SPACE },         .{ .name = "Enter", .code = sdl.SDLK_RETURN },
    .{ .name = "Backspace", .code = sdl.SDLK_BACKSPACE }, .{ .name = "1", .code = sdl.SDLK_1 },
    .{ .name = "2", .code = sdl.SDLK_2 },                 .{ .name = "3", .code = sdl.SDLK_3 },
    .{ .name = "4", .code = sdl.SDLK_4 },                 .{ .name = "5", .code = sdl.SDLK_5 },
    .{ .name = "0", .code = sdl.SDLK_0 },                 .{ .name = "F1", .code = sdl.SDLK_F1 },
    .{ .name = "F2", .code = sdl.SDLK_F2 },               .{ .name = "F3", .code = sdl.SDLK_F3 },
    .{ .name = "F4", .code = sdl.SDLK_F4 },               .{ .name = "F5", .code = sdl.SDLK_F5 },
    .{ .name = "F6", .code = sdl.SDLK_F6 },               .{ .name = "F7", .code = sdl.SDLK_F7 },
    .{ .name = "F8", .code = sdl.SDLK_F8 },               .{ .name = "M", .code = sdl.SDLK_M },
    .{ .name = "N", .code = sdl.SDLK_N },                 .{ .name = "V", .code = sdl.SDLK_V },
    .{ .name = "Home", .code = sdl.SDLK_HOME },           .{ .name = "Q", .code = sdl.SDLK_Q },
    .{ .name = "E", .code = sdl.SDLK_E },                 .{ .name = "R", .code = sdl.SDLK_R },
    .{ .name = "F", .code = sdl.SDLK_F },                 .{ .name = "G", .code = sdl.SDLK_G },
    .{ .name = "H", .code = sdl.SDLK_H },                 .{ .name = "I", .code = sdl.SDLK_I },
    .{ .name = "P", .code = sdl.SDLK_P },                 .{ .name = "K", .code = sdl.SDLK_K },
    .{ .name = "T", .code = sdl.SDLK_T },                 .{ .name = "U", .code = sdl.SDLK_U },
    .{ .name = "J", .code = sdl.SDLK_J },                 .{ .name = "L", .code = sdl.SDLK_L },
    .{ .name = "O", .code = sdl.SDLK_O },                 .{ .name = "X", .code = sdl.SDLK_X },
    .{ .name = "Delete", .code = sdl.SDLK_DELETE },       .{ .name = "B", .code = sdl.SDLK_B },
    .{ .name = "C", .code = sdl.SDLK_C },                 .{ .name = "Z", .code = sdl.SDLK_Z },
    .{ .name = "Y", .code = sdl.SDLK_Y },                 .{ .name = "PageUp", .code = sdl.SDLK_PAGEUP },
    .{ .name = "PageDown", .code = sdl.SDLK_PAGEDOWN },   .{ .name = "Equal", .code = sdl.SDLK_EQUALS },
    .{ .name = "Minus", .code = sdl.SDLK_MINUS },         .{ .name = "W", .code = sdl.SDLK_W },
    .{ .name = "A", .code = sdl.SDLK_A },                 .{ .name = "S", .code = sdl.SDLK_S },
    .{ .name = "D", .code = sdl.SDLK_D },                 .{ .name = "Up", .code = sdl.SDLK_UP },
    .{ .name = "Down", .code = sdl.SDLK_DOWN },           .{ .name = "Left", .code = sdl.SDLK_LEFT },
    .{ .name = "Right", .code = sdl.SDLK_RIGHT },         .{ .name = "Ctrl", .code = sdl.SDLK_LCTRL },
    .{ .name = "CapsLock", .code = sdl.SDLK_CAPSLOCK },   .{ .name = "Shift", .code = sdl.SDLK_LSHIFT },
    .{ .name = "Alt", .code = sdl.SDLK_LALT },
};

/// The park states of tools/inputdiff/record.gd, in its order.
const park_states = [_]Text{
    "overview",           "overview.walk_tool", "overview.path_tool",    "overview.fence_tool",
    "overview.place",     "overview.menu",      "overview.manager",      "overview.finances",
    "overview.dinosaurs", "overview.staff",     "overview.paleontology", "walk.third",
    "walk.first",         "walk.crouch",        "swim",                  "drive.ranger",
    "drive.maintenance",  "drive.medic",        "fly.air",               "fly.ground",
    "room",               "drive.moving",       "ride.tour",
};

const fields = [_]Text{ "view", "person", "window", "tool", "speed", "map", "ui", "stats", "stance" };
const Snap = [fields.len]Text;

/// One fixed frame of the desktop loop without drawing: input, then the
/// world, then the events the HUD reads.
fn frame(scene: *Scene) !void {
    const dt: f32 = 1.0 / 60.0;
    _ = try scene.events(&sdl.window, dt);
    _ = try scene.advance(dt, std.time.ns_per_s / 60, .interactive, 0);
    scene.observe();
}

fn frames(scene: *Scene, n: usize) !void {
    for (0..n) |_| try frame(scene);
}

fn snap(scene: *Scene) Snap {
    const w = scene.world;
    const ui = &scene.ui;
    const p = &w.owner;
    const active = p.mode != .map;
    const v: Text = switch (p.mode) {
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
    return .{
        v,
        if (!active) "-" else if (p.first) "first" else "third",
        window,
        if (active) "-" else toolName(scene),
        // The Esc menu holds the world still, as 0.3.1's pause did.
        switch (if (w.time.paused or ui.menu != null) 0 else w.time.speed) {
            0 => "0",
            1 => "1",
            2 => "2",
            4 => "4",
            else => "?",
        },
        if (ui.settings.minimap) "on" else "off",
        if (scene.overlay) "on" else "off",
        if (ui.settings.stats) "on" else "off",
        if (!active) "-" else @tagName(p.stance),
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
fn line(buf: []u8, now: Snap, before: ?Snap, spent: i64) ![]const u8 {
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

const World = struct {
    session: Session,
    start: []u8,
    spot: [3]f32 = .{ 0, 0, 0 },
    swim: ?[2]f64 = null,

    fn init() !World {
        var data = try @import("../integration/catalog.zig").Catalog.defaults(t.allocator);
        defer data.deinit();
        const island = try @import("../world/island.zig").create(t.allocator, &data, 12345, 128);
        // The generator leaves its map loaded, as the title does.
        var session = Session{ .source = island.bytes, .world = try sim.Simulation.init(try Capture.parse(island.bytes), t.allocator) };
        errdefer session.deinit();
        const s = &session.world;
        try @import("../game/simulation/command.zig").load(s, @import("content").file("examples/operations.json"));
        while (s.time.tick < 1100) try s.step();
        _ = try @import("../game/staff/operation_test.zig").helipad(s);
        try s.step();
        var self = World{ .session = session, .start = undefined };
        self.findPlaces();
        self.start = try s.checkpoint(t.allocator);
        return self;
    }

    fn deinit(self: *World) void {
        t.allocator.free(self.start);
        self.session.deinit();
        park.world.shutdown();
    }

    /// Every case starts from the same checkpoint.
    fn restore(self: *World) !void {
        try @import("../game/staff/operation_test.zig").resumePark(&self.session.world, self.start);
    }

    fn findPlaces(self: *World) void {
        const m = &park.world.get().map;
        const terrain = @import("../game/player/owner_terrain.zig");
        const s = &self.session.world;
        const hq = self.lot(s, "park_hq") orelse 0;
        const center = if (s.buildings.index(hq)) |i| s.buildings.rows.items[i].site else @import("../game/buildings/building_records.zig").Site{ .x = 64, .z = 64 };
        const cx: f64 = @floatFromInt(center.x);
        const cz: f64 = @floatFromInt(center.z);
        self.spot = .{ @floatCast(cx + 6), 0, @floatCast(cz + 6) };
        var best: f64 = std.math.inf(f64);
        var z: f64 = 1;
        while (z < 127) : (z += 1) {
            var x: f64 = 1;
            while (x < 127) : (x += 1) {
                if (terrain.depth(m, .{ .x = x + 0.5, .z = z + 0.5 }) < terrain.swim_depth + 0.5) continue;
                const d = (x - cx) * (x - cx) + (z - cz) * (z - cz);
                if (d < best) {
                    best = d;
                    self.swim = .{ x + 0.5, z + 0.5 };
                }
            }
        }
    }

    fn lot(_: *World, s: *sim.Simulation, kind: Text) ?u32 {
        const data = s.catalog.?.data();
        for (s.buildings.rows.items) |row| if (std.mem.eql(u8, data.buildings[row.kind].id, kind)) return row.id;
        return null;
    }
};

fn newScene(world: *World) Scene {
    return .{
        .world = &world.session.world,
        .session = &world.session,
        .window = null,
        .io = t.io,
        .active = true,
        .orbit = Orbit.home(&world.session.world, 128),
        .renderer = undefined,
        .width = 1280,
        .height = 720,
        .mesh = Mesh.init(t.allocator),
    };
}

fn walkTo(scene: *Scene, at: [3]f32, first: bool) !bool {
    scene.orbit.target = at;
    _ = try scene.activate(.walk);
    _ = try scene.activate(.walk);
    try frames(scene, 2);
    if (scene.world.owner.mode != .foot) return false;
    if (scene.world.owner.first != first) _ = try scene.activate(.walk_view);
    try frames(scene, 2);
    return scene.world.owner.first == first;
}

fn take(scene: *Scene, world: *World, kind: Text) !bool {
    const s = scene.world;
    const id = world.lot(s, kind) orelse return false;
    const handle = (s.ops.at(id, 0) orelse return false).duty.person;
    if (!try walkTo(scene, world.spot, false)) return false;
    s.submit(.{ .owner = .{ .take = handle } }) catch return false;
    try frames(scene, 3);
    return s.owner.mode == .drive or s.owner.mode == .fly;
}

/// The same state as record.gd's `_enter`, reached the way a player would
/// where the viewer has a semantic action for it.
fn enter(scene: *Scene, world: *World, state: Text) !bool {
    const s = scene.world;
    const eq = std.mem.eql;
    if (eq(u8, state, "overview")) return true;
    if (eq(u8, state, "overview.walk_tool")) {
        _ = try scene.activate(.walk);
        return scene.ui.placing_owner;
    }
    if (eq(u8, state, "overview.path_tool") or eq(u8, state, "overview.fence_tool")) {
        _ = try scene.activate(.{ .select = palette.findTool(if (eq(u8, state, "overview.path_tool")) .path else .fence) });
        return scene.editor.active;
    }
    if (eq(u8, state, "overview.place")) {
        const data = s.catalog.?.data();
        const tools = Tools.init(data);
        for (tools.choices[0..tools.count], 0..) |c, i| if (eq(u8, data.buildings[c].id, "food_stand")) {
            _ = try scene.activate(.{ .select = .{ .kind = .building, .index = i } });
            return scene.tools != null;
        };
        return false;
    }
    if (eq(u8, state, "overview.menu")) {
        _ = try scene.activate(.menu);
        return scene.ui.menu != null;
    }
    if (eq(u8, state, "overview.manager")) {
        _ = try scene.activate(.advice);
        return scene.ui.panel == .advice;
    }
    if (eq(u8, state, "overview.finances")) {
        _ = try scene.activate(.{ .key = sdl.SDLK_F });
        return scene.finances != null;
    }
    if (eq(u8, state, "overview.dinosaurs")) {
        _ = try scene.activate(.dinosaurs);
        return scene.ui.panel == .dinosaurs;
    }
    if (eq(u8, state, "overview.staff")) {
        _ = try scene.activate(.{ .key = sdl.SDLK_J });
        return scene.roster != null;
    }
    if (eq(u8, state, "overview.paleontology")) {
        _ = try scene.activate(.paleo);
        return scene.ui.panel == .paleo;
    }
    if (eq(u8, state, "walk.third")) return walkTo(scene, world.spot, false);
    if (eq(u8, state, "walk.first")) return walkTo(scene, world.spot, true);
    if (eq(u8, state, "walk.crouch")) {
        if (!try walkTo(scene, world.spot, false)) return false;
        scene.walk.press(&s.owner, .crouch);
        try frames(scene, 3);
        return s.owner.stance == .crouch;
    }
    if (eq(u8, state, "swim")) {
        const at = world.swim orelse return false;
        if (!try walkTo(scene, world.spot, false)) return false;
        s.owner.x = at[0];
        s.owner.z = at[1];
        try owner.steer(s, .{ .yaw = s.owner.yaw, .pitch = s.owner.pitch, .ticks = 1 });
        try frames(scene, 3);
        return s.owner.swimming;
    }
    if (eq(u8, state, "drive.ranger")) return take(scene, world, "ranger_station");
    if (eq(u8, state, "drive.maintenance")) return take(scene, world, "maintenance");
    if (eq(u8, state, "drive.medic")) return take(scene, world, "first_aid");
    if (eq(u8, state, "fly.ground")) return take(scene, world, "helipad");
    if (eq(u8, state, "fly.air")) {
        if (!try take(scene, world, "helipad")) return false;
        try owner.steer(s, .{ .lift = 1, .yaw = s.owner.yaw, .pitch = s.owner.pitch, .ticks = 900 });
        for (0..120) |_| try s.step();
        try owner.steer(s, .{ .yaw = s.owner.yaw, .pitch = s.owner.pitch, .ticks = 1 });
        try frames(scene, 2);
        return s.owner.mode == .fly and s.owner.y > park.world.get().map.groundY(s.owner.x, s.owner.z) + 5;
    }
    if (eq(u8, state, "drive.moving")) {
        // As "tab returns to the park view from a moving jeep" in
        // ride_test.zig: the jeep set down on the road, then driven.
        const id = world.lot(s, "ranger_station") orelse return false;
        const h = (s.ops.at(id, 0) orelse return false).duty.person;
        @import("../game/player/drive_test.zig").put(s.population.?.registry.get(h) orelse return false, 164, 120);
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
    if (eq(u8, state, "ride.tour")) {
        // As the safari test in ride_test.zig: in at the station door.
        // A restored park lists its stations on its first tick.
        if (!try walkTo(scene, world.spot, false)) return false;
        if (s.ops.stations.items.len == 0) try s.step();
        if (s.ops.stations.items.len == 0) return false;
        const lot = s.ops.stations.items[0].lot;
        const door = @import("../game/buildings/construction.zig").door(s.buildings.get(lot).?, s.catalog.?.data(), s.time.tick);
        const from = @import("../game/staff/staff_walk.zig").center(&park.world.get().map, door);
        const to = @import("../game/staff/dispatch_air.zig").pad(s, lot);
        try owner.place(s, from.x, from.z, std.math.atan2(to.x - from.x, to.z - from.z));
        const jeep = (s.ops.at(lot, 0) orelse return false).duty.person;
        s.submit(.{ .owner = .use }) catch return false;
        // 0.3.1's case rides a jeep already out on the track.
        for (0..300) |_| {
            if ((s.ops.find(jeep) orelse return false).duty.phase == .touring) break;
            try s.step();
        }
        try frames(scene, 3);
        return s.owner.mode == .ride and s.ops.find(jeep).?.duty.phase == .touring;
    }
    if (eq(u8, state, "room")) {
        const id = world.lot(s, "restaurant") orelse return false;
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
    return false;
}

const Row = struct { state: Text, key: Text, change: Text, msg: Text };

fn parse(alloc: std.mem.Allocator, text: Text) !std.ArrayList(Row) {
    var rows: std.ArrayList(Row) = .empty;
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |raw| {
        if (raw.len == 0 or raw[0] == '#') continue;
        var cols = std.mem.splitScalar(u8, raw, '\t');
        const row = Row{ .state = cols.next() orelse continue, .key = cols.next() orelse continue, .change = cols.next() orelse "", .msg = cols.next() orelse "" };
        try rows.append(alloc, row);
    }
    return rows;
}

/// A state name matches `pattern` exactly or, when the pattern ends in `*`, by prefix.
fn matches(pattern: Text, value: Text) bool {
    if (pattern.len != 0 and pattern[pattern.len - 1] == '*') return std.mem.startsWith(u8, value, pattern[0 .. pattern.len - 1]);
    return std.mem.eql(u8, pattern, value);
}

fn listed(list: []const Row, state: Text, key: Text) ?usize {
    for (list, 0..) |r, i| if (matches(r.state, state) and matches(r.key, key)) return i;
    return null;
}

/// Same fields changed to the same values. A message is compared by whether
/// there is one: the wording is reported, not failed.
fn same(a: Row, b: Row) bool {
    var x = std.mem.tokenizeScalar(u8, a.change, ' ');
    var n: usize = 0;
    while (x.next()) |tok| : (n += 1) if (std.mem.indexOf(u8, b.change, tok) == null) return false;
    var y = std.mem.tokenizeScalar(u8, b.change, ' ');
    var m: usize = 0;
    while (y.next()) |_| m += 1;
    return n == m and (a.msg.len == 0) == (b.msg.len == 0);
}

/// What the key put in front of the player: the notice, new lines in the
/// message feed and the walking tips, as 0.3.1's posts were gathered.
fn said(arena: std.mem.Allocator, scene: *const view.Scene) ![]const u8 {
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

test "input diff: every key in every park state does what it did in 0.3.1" {
    const alloc = t.allocator;
    var arena_state = std.heap.ArenaAllocator.init(alloc);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const godot = try parse(arena, reference);
    const ok = try parse(arena, accepted);
    const pending = try parse(arena, known);
    var used = try arena.alloc(bool, pending.items.len);
    @memset(used, false);

    var world = try World.init();
    defer world.deinit();
    var ours: std.ArrayList(Row) = .empty;
    var buf: [512]u8 = undefined;
    for (park_states) |state| {
        var setup = true;
        for (keys) |k| {
            try world.restore();
            var scene = newScene(&world);
            defer scene.mesh.deinit();
            defer scene.ui.map.deinit();
            try frames(&scene, 2);
            const ready = try enter(&scene, &world, state);
            try frames(&scene, 2);
            const before = snap(&scene);
            if (setup) {
                setup = false;
                try ours.append(arena, .{ .state = state, .key = "SETUP", .change = if (ready) try arena.dupe(u8, try line(&buf, before, null, 0)) else "FAILED", .msg = "" });
            }
            if (!ready) break;
            scene.ui.notice_len = 0;
            scene.ui.news = .{};
            scene.ui.walk_tips = 0;
            const cash = if (scene.world.economy) |*e| e.cash else 0;
            if (!try scene.keyboard(k.code)) {
                try ours.append(arena, .{ .state = state, .key = k.name, .change = "quit", .msg = "" });
                continue;
            }
            try frames(&scene, 12);
            const after = snap(&scene);
            const now = if (scene.world.economy) |*e| e.cash else 0;
            const spent: i64 = @max(0, cash - now);
            const msg = try said(arena, &scene);
            try ours.append(arena, .{
                .state = state,
                .key = k.name,
                .change = try arena.dupe(u8, try line(&buf, after, before, spent)),
                .msg = try std.mem.replaceOwned(u8, arena, msg, "\t", " "),
            });
        }
    }

    // The table, for tools/inputdiff/diff.py and anyone reading a failure.
    var table: std.Io.Writer.Allocating = .init(arena);
    for (ours.items) |r| try table.writer.print("{s}\t{s}\t{s}\t{s}\n", .{ r.state, r.key, r.change, r.msg });
    std.Io.Dir.cwd().createDirPath(t.io, ".zig-cache/inputdiff") catch {};
    std.Io.Dir.cwd().writeFile(t.io, .{ .sub_path = ".zig-cache/inputdiff/zig.tsv", .data = table.written() }) catch {};

    var report: std.Io.Writer.Allocating = .init(arena);
    var failures: usize = 0;
    var wording: usize = 0;
    for (godot.items) |g| {
        // A case 0.3.1 itself could not set up, or one that changed between
        // two recordings (someone happened to walk past), says nothing here.
        if (std.mem.eql(u8, g.change, "FAILED") or std.mem.eql(u8, g.change, "UNSTABLE")) continue;
        var found: ?Row = null;
        for (ours.items) |z| if (std.mem.eql(u8, z.state, g.state) and std.mem.eql(u8, z.key, g.key)) {
            found = z;
            break;
        };
        const z = found orelse continue;
        const differs = if (std.mem.eql(u8, g.key, "SETUP")) !std.mem.eql(u8, g.change, z.change) else !same(g, z);
        if (!differs) {
            if (g.msg.len != 0 and !std.mem.eql(u8, g.msg, z.msg)) wording += 1;
            if (listed(pending.items, g.state, g.key)) |i| if (!used[i] and std.mem.indexOfScalar(u8, pending.items[i].state, '*') == null) {
                try report.writer.print("FIXED (remove from known.tsv)\t{s}\t{s}\n", .{ g.state, g.key });
                failures += 1;
                used[i] = true;
            };
            continue;
        }
        // Known bugs first, so a narrow known line inside a broad accepted
        // pattern is still reported when it is fixed.
        if (listed(pending.items, g.state, g.key)) |i| {
            used[i] = true;
            continue;
        }
        if (listed(ok.items, g.state, g.key) != null) continue;
        failures += 1;
        try report.writer.print("DIFF\t{s}\t{s}\t0.3.1: {s} \"{s}\"\tnow: {s} \"{s}\"\n", .{ g.state, g.key, g.change, g.msg, z.change, z.msg });
    }
    for (pending.items, used) |p, u| if (!u and std.mem.indexOfScalar(u8, p.state, '*') == null and std.mem.indexOfScalar(u8, p.key, '*') == null) {
        try report.writer.print("STALE (no longer recorded)\t{s}\t{s}\n", .{ p.state, p.key });
        failures += 1;
    };
    std.debug.print("INPUTDIFF {d} cases, {d} unexplained differences, {d} wording differences (.zig-cache/inputdiff/zig.tsv)\n", .{ ours.items.len, failures, wording });
    if (failures != 0) {
        std.debug.print("{s}", .{report.written()});
        return error.InputDiff;
    }
}
