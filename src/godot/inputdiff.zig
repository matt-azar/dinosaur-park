//! Runtime mirror of src/integration/input_diff_test.zig for the Godot host's
//! `--inputdiff` gate (G2a). Uses std.heap.smp_allocator and runtime std.Io
//! so it compiles inside `zig build godot` without std.testing.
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
const Text = []const u8;
const alloc = std.heap.smp_allocator;

/// The park states of tools/inputdiff/record.gd, in its order.
pub const park_states = [_]Text{
    "overview",           "overview.walk_tool", "overview.path_tool",    "overview.fence_tool",
    "overview.place",     "overview.menu",      "overview.manager",      "overview.finances",
    "overview.dinosaurs", "overview.staff",     "overview.paleontology", "walk.third",
    "walk.first",         "walk.crouch",        "swim",                  "drive.ranger",
    "drive.maintenance",  "drive.medic",        "fly.air",               "fly.ground",
    "room",               "drive.moving",       "ride.tour",
};

const fields = [_]Text{ "view", "person", "window", "tool", "speed", "map", "ui", "stats", "stance" };
const Snap = [fields.len]Text;

fn resumePark(s: *sim.Simulation, saved: []const u8, a: std.mem.Allocator) !void {
    const input = try Capture.parse(saved);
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
        var data = try @import("../integration/catalog.zig").Catalog.defaults(alloc);
        defer data.deinit();
        const island = try @import("../world/island.zig").create(alloc, &data, 12345, 128);
        // The generator leaves its map loaded, as the title does.
        var session = Session{ .source = island.bytes, .world = try sim.Simulation.init(try Capture.parse(island.bytes), alloc) };
        errdefer session.deinit();
        const s = &session.world;
        try @import("../game/simulation/command.zig").load(s, @import("content").file("examples/operations.json"));
        while (s.time.tick < 1100) try s.step();
        _ = try helipad(s);
        try s.step();
        var self = World{ .session = session, .start = undefined };
        self.findPlaces();
        self.start = try s.checkpoint(alloc);
        return self;
    }

    fn deinit(self: *World) void {
        alloc.free(self.start);
        self.session.deinit();
        park.world.shutdown();
    }

    /// Every case starts from the same checkpoint.
    fn restore(self: *World) !void {
        try resumePark(&self.session.world, self.start, alloc);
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

fn newScene(world: *World, io: std.Io) Scene {
    return .{
        .world = &world.session.world,
        .session = &world.session,
        .window = null,
        .io = io,
        .active = true,
        .orbit = Orbit.home(&world.session.world, 128),
        .renderer = undefined,
        .width = 1280,
        .height = 720,
        .mesh = Mesh.init(alloc),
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

var active_world: ?World = null;
var active_scene: ?Scene = null;
var case_before: Snap = undefined;
var case_cash: i64 = 0;
var case_ready = false;
var line_buf: [512]u8 = undefined;
var output_buf: std.ArrayList(u8) = .empty;

fn clearSdlState() void {
    sdl.event(sdl.SDL_EVENT_WINDOW_FOCUS_LOST, 0, 0, 0, 0, 0, 0, false, "");
    var ev: sdl.SDL_Event = undefined;
    while (sdl.SDL_PollEvent(&ev)) {}
}

fn deinitCase() void {
    if (active_scene) |*s| {
        s.mesh.deinit();
        s.ui.map.deinit();
        active_scene = null;
    }
    case_ready = false;
}

pub fn begin(io: std.Io) !void {
    _ = io;
    end();
    park.world.shutdown();
    clearSdlState();
    sdl.window = .{ .width = 1280, .height = 720 };
    active_world = try World.init();
}

pub fn prepare(io: std.Io, state: []const u8, emit_setup: bool) ![]const u8 {
    deinitCase();
    output_buf.clearRetainingCapacity();
    const w = if (active_world) |*ws| ws else return error.InputDiffNotStarted;
    sdl.window = .{ .width = 1280, .height = 720 };
    clearSdlState();
    try w.restore();
    active_scene = newScene(w, io);
    const s = &active_scene.?;
    try frames(s, 2);
    const ready = try enter(s, w, state);
    try frames(s, 2);
    // Clear any held keys/modifiers/queued events from setup while keeping
    // the scene's relative mouse mode untouched.
    clearSdlState();
    case_before = snap(s);
    case_cash = if (s.world.economy) |*e| e.cash else 0;
    case_ready = ready;
    if (emit_setup) {
        var writer: std.Io.Writer.Allocating = .init(alloc);
        defer writer.deinit();
        const setup_text = if (ready) try line(&line_buf, case_before, null, 0) else "FAILED";
        try writer.writer.print("{s}\tSETUP\t{s}\t\n", .{ state, setup_text });
        try output_buf.appendSlice(alloc, writer.written());
    }
    if (!ready) {
        deinitCase();
        if (!emit_setup) try output_buf.appendSlice(alloc, "FAILED");
        return output_buf.items;
    }
    s.ui.notice_len = 0;
    s.ui.news = .{};
    s.ui.walk_tips = 0;
    return output_buf.items;
}

pub fn finish(state: []const u8, key_name: []const u8) ![]const u8 {
    output_buf.clearRetainingCapacity();
    if (!case_ready or active_scene == null) return "";
    defer deinitCase();
    const s = &active_scene.?;

    var key_code: ?u32 = null;
    var ev: sdl.SDL_Event = undefined;
    while (sdl.SDL_PollEvent(&ev)) {
        if (ev.type == sdl.SDL_EVENT_KEY_DOWN and key_code == null) {
            key_code = ev.key.key;
        }
    }
    const code = key_code orelse return error.NoKeyEvent;

    var arena_state = std.heap.ArenaAllocator.init(alloc);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    if (!try s.keyboard(code)) {
        const out = try std.fmt.allocPrint(arena, "{s}\t{s}\tquit\t\n", .{ state, key_name });
        try output_buf.appendSlice(alloc, out);
        return output_buf.items;
    }
    try frames(s, 12);
    const after = snap(s);
    const now = if (s.world.economy) |*e| e.cash else 0;
    const spent: i64 = @max(0, case_cash - now);
    const msg = try said(arena, s);
    const clean_msg = try std.mem.replaceOwned(u8, arena, msg, "\t", " ");
    const change = try line(&line_buf, after, case_before, spent);
    const out = try std.fmt.allocPrint(arena, "{s}\t{s}\t{s}\t{s}\n", .{ state, key_name, change, clean_msg });
    try output_buf.appendSlice(alloc, out);
    return output_buf.items;
}

pub fn end() void {
    deinitCase();
    if (active_world) |*w| {
        w.deinit();
        active_world = null;
    }
    output_buf.deinit(alloc);
    output_buf = .empty;
    clearSdlState();
}
