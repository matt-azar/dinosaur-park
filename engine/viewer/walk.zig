//! The strategy camera keeps its previous orbit. The owner's camera uses
//! the same controls, surfaces, north and interpolation as the world.
const std = @import("std");
const park = @import("park");
const rooms = @import("../rooms.zig");
const interaction = @import("../interaction.zig");
const owner = @import("../owner.zig");
const Simulation = @import("../simulation.zig").Simulation;
const Orbit = @import("camera.zig").Orbit;
const geo = @import("mesh.zig");
const hud = @import("hud.zig");
const Library = @import("models.zig").Library;
const Vec = geo.Vec;
const pi = std.math.pi;
const ink = 0x244643;
const paper = 0xf6edd7;
const red = 0xb44830;

pub const Controls = struct {
    from: ?Orbit = null,
    width: f32 = 4.6,
    jumping: bool = false,
    run: bool = true,
    stance: owner.Stance = .stand,
    free: bool = false,

    pub fn look(_: *Controls, p: *owner.State, dx: f32, dy: f32) void {
        p.yaw = @mod(p.yaw - dx * 0.0031, 2 * pi);
        p.pitch = std.math.clamp(p.pitch - dy * 0.0027, -1.47, 1.47);
    }

    pub fn zoom(ctrl: *Controls, y: f32) void {
        ctrl.width = std.math.clamp(ctrl.width * @exp(-y * 0.12), 2, 11);
    }

    pub fn orient(ctrl: *Controls, s: *Simulation, orbit: *Orbit) void {
        const p = &s.owner;
        if (!p.active()) {
            if (ctrl.from) |saved| {
                orbit.* = saved;
                orbit.target = .{ @floatCast(p.x), @floatCast(p.y), @floatCast(p.z) };
                orbit.follow = null;
                orbit.distance = std.math.clamp(orbit.distance, 24, 90);
                ctrl.* = .{};
            }
            return;
        }
        if (ctrl.from == null) {
            ctrl.from = orbit.*;
            ctrl.stance = p.stance;
            ctrl.run = p.running;
        }
        const base = point(p.position(s.time.alpha()));
        var eye = geo.add(base, .{ 0, @floatCast(p.eye()), 0 });
        const yaw: f32 = @floatCast(p.yaw + pi);
        const pitch: f32 = @floatCast(-p.pitch);
        orbit.* = .{ .extent = orbit.extent, .distance = 0, .target = eye, .yaw = yaw, .pitch = pitch, .vertical_fov = 70 };
        if (p.first) return;
        eye[1] -= if (p.swimming) @as(f32, 0.12) else 0.22;
        orbit.target = eye;
        orbit.pitch = std.math.clamp(pitch + 0.22, -1.32, 1.47);
        orbit.vertical_fov = 58;
        // Shorten the boom against the ground, walls and slopes. Never
        // show the inside of the head when backed into a corner.
        const ray = geo.local(.{ 0, 0, 0 }, yaw, .{ 0, @sin(orbit.pitch), @cos(orbit.pitch) });
        const m = &park.world.get().map;
        const start = m.cellOf(eye[0], eye[2]);
        const inside = rooms.current(s);
        var d: f32 = 0.2;
        while (d <= ctrl.width + 0.125) : (d += 0.125) {
            const at = geo.add(eye, geo.mul(ray, d));
            if (inside) |room| {
                if (!room.contains(at[0], at[2], 0.24) or at[1] < room.origin[1] + 0.2 or at[1] > room.origin[1] + room.layout.height - 0.23) break;
                if (at[1] - room.origin[1] < 1.05 and !room.passable(at[0], at[2])) break;
                continue;
            }
            const cell = m.cellOf(at[0], at[2]);
            if (m.inBounds(cell.x, cell.z)) {
                if (@max(m.groundY(at[0], at[2]), m.water_level) + 0.16 > at[1]) break;
                if (p.mode == .foot and (cell.x != start.x or cell.z != start.z) and m.isBuilt(cell.x, cell.z) and !m.isVisitorCell(cell.x, cell.z)) break;
            }
        }
        orbit.distance = @min(d - 0.2, ctrl.width);
        if (orbit.distance < 0.64) {
            orbit.target = geo.add(base, .{ 0, @floatCast(p.eye()), 0 });
            orbit.distance = 0;
            orbit.pitch = pitch;
        }
    }
};

fn point(v: [3]f64) Vec {
    return .{ @floatCast(v[0]), @floatCast(v[1]), @floatCast(v[2]) };
}

pub fn facing(o: Orbit) f64 {
    return @as(f64, o.yaw) + pi;
}

pub fn marker(ui: *hud.Ui, mesh: *geo.Mesh, models: ?*Library, w: *const Simulation, orbit: Orbit, where: ?Vec) !void {
    ui.walk_valid = false;
    const pos = where orelse return;
    const chosen = owner.startSpot(pos[0], pos[2], false);
    const at = if (chosen) |v| point(v) else pos;
    const axis: f32 = @floatCast(facing(orbit));
    const center = geo.add(at, .{ 0, 0.14, 0 });
    const tint: u32 = if (chosen != null) 0xffca57 else 0xea5740;
    const k = std.math.clamp(orbit.distance * 0.026, 0.95, 4);
    var prev = geo.local(center, 0, .{ 0, 0, k });
    for (1..33) |i| {
        const next = geo.local(center, @as(f32, @floatFromInt(i)) * pi / 16, .{ 0, 0, k });
        try mesh.tube(prev, next, 0.05 * k, 0.05 * k, 5, tint);
        prev = next;
    }
    const tip = geo.local(center, axis, .{ 0, 0, k * 2.05 });
    const mid = geo.local(center, axis, .{ 0, 0, k });
    try mesh.tube(mid, tip, 0.07 * k, 0.07 * k, 5, tint);
    for ([_]f32{ -1, 1 }) |side| try mesh.tube(geo.local(center, axis, .{ k * 0.36 * side, 0, k * 1.6 }), tip, 0.06 * k, 0.06 * k, 5, tint);
    if (chosen != null) {
        ui.walk_valid = true;
        try figure(mesh, models, w, at, axis, &.{});
    }
}

pub fn figure(mesh: *geo.Mesh, models: ?*Library, w: *const Simulation, at: Vec, yaw: f32, p: *const owner.State) !void {
    if (models) |lib| if (try lib.owner(at, yaw, p, w.isReserve())) return;
    const hip = geo.local(at, yaw, .{ 0, 0.91, 0 });
    const neck = geo.local(at, yaw, .{ 0, 1.48, 0 });
    try mesh.tube(hip, neck, 0.19, 0.225, 8, 0xb87534);
    try mesh.ellipsoid(geo.local(at, yaw, .{ 0, 1.63, 0 }), .{ 0.28, 0.35, 0.30 }, yaw, 10, 6, 0xc28e65);
    try mesh.ellipsoid(geo.local(at, yaw, .{ 0, 1.75, 0 }), .{ 0.287, 0.16, 0.32 }, yaw, 9, 5, 0x493427);
    for ([_]f32{ -1, 1 }) |side| {
        const dz: f32 = @floatCast(@sin(p.stride) * side * @min(p.speed * 0.14, 0.4));
        try mesh.tube(geo.local(hip, yaw, .{ 0.10 * side, 0, 0 }), geo.local(at, yaw, .{ 0.12 * side, 0.08, dz }), 0.104, 0.069, 7, 0x395157);
        try mesh.tube(geo.local(neck, yaw, .{ 0.198 * side, -0.1, 0 }), geo.local(at, yaw, .{ 0.26 * side, 0.83, -dz }), 0.085, 0.055, 7, 0xc28e65);
    }
}

pub fn interior(mesh: *geo.Mesh, models: ?*Library, w: *const Simulation, f: rooms.Frame) !void {
    const origin = point(f.origin);
    if (models) |lib| if (try lib.room(w, f.layout, origin)) return;
    // Diagnostic rendering without the full art pack. Walls, props and
    // staff come from exactly the same layout as in normal play.
    const a: f32 = @floatCast(f.layout.width);
    const b: f32 = @floatCast(f.layout.depth);
    const h: f32 = @floatCast(f.layout.height);
    try mesh.box(geo.add(origin, .{ 0, -0.05, 0 }), .{ a, 0.1, b }, 0, 0xa68359);
    try mesh.box(geo.add(origin, .{ 0, h + 0.05, 0 }), .{ a, 0.1, b }, 0, 0xe6d6b8);
    for ([_]f32{ -1, 1 }) |k| {
        try mesh.box(geo.add(origin, .{ k * a * 0.5, h * 0.5, 0 }), .{ 0.1, h, b }, 0, 0xe6d6b8);
        try mesh.box(geo.add(origin, .{ 0, h * 0.5, k * b * 0.5 }), .{ a, h, 0.1 }, 0, 0xe1c5a6);
    }
    try mesh.box(geo.add(origin, .{ 0, 1.08, b * 0.5 - 0.06 }), .{ 1.25, 2.16, 0.05 }, 0, 0x4a7567);
    for (f.layout.blocks) |r| {
        try mesh.box(geo.add(origin, .{ @floatCast((r[0] + r[2]) * 0.5), 0.46, @floatCast((r[1] + r[3]) * 0.5) }), .{ @floatCast(@max(0.14, r[2] - r[0] - 0.46)), 0.92, @floatCast(@max(0.14, r[3] - r[1] - 0.46)) }, 0, 0x785035);
    }
    for (f.layout.posts) |post| try figure(mesh, models, w, geo.add(origin, .{ @floatCast(post.x), 0, @floatCast(post.z) }), @floatCast(post.yaw), &.{});
}

pub fn draw(mesh: *geo.Mesh, models: ?*Library, w: *const Simulation, orbit: Orbit) !void {
    const p = &w.owner;
    if (p.active() and !p.first and orbit.distance >= 0.64) try figure(mesh, models, w, point(p.position(w.time.alpha())), @floatCast(p.yaw), p);
}

pub fn hint(c: hud.Canvas) !void {
    const width: f32 = 486;
    const x = (c.width - width) * 0.5;
    try c.plate(x, c.height - 107, width, 39);
    try c.centered(x, c.height - 95, width, if (c.ui.walk_valid) "Click to start here    •    Tab for the nearest path    •    Esc to cancel" else "Choose open ground or press Tab to start near a path", 13, if (c.ui.walk_valid) ink else red);
}

pub fn panel(c: hud.Canvas, w: *Simulation) !void {
    const p = &w.owner;
    try c.plate(10, 10, 342, 48);
    try c.button(18, 18, 66, 32, "Menu", .menu, false);
    try @import("report.zig").clock(c, w, 86, 21, 256);
    try c.plate(c.width - 174, 10, 164, 48);
    try c.button(c.width - 166, 18, 76, 32, if (p.first) "First" else "Third", .walk_view, p.first);
    try c.button(c.width - 86, 18, 68, 32, "Map", .walk, false);
    if (rooms.current(w)) |_| {
        const e = w.buildings.get(p.lot).?;
        try c.plate(c.width * 0.5 - 155, 10, 310, 42);
        try c.centered(c.width * 0.5 - 155, 24, 310, e.definition(w.catalog.?.data()).name, 15, ink);
    }
    if (c.ui.panel == .none and w.story.talk == null and !w.survival.life.asleep) {
        var hint_buf: [140]u8 = undefined;
        const text: ?[]const u8 = if (p.until_morning != 0) "Sleeping until morning    •    F to wake" else if (p.mode == .deck) "W to climb    •    S to descend    •    F to leave" else if (p.mode == .balloon) "Balloon ride    •    Returning after the circuit" else if (interaction.target(w)) |action| action.prompt(&hint_buf) else null;
        if (text) |label| {
            const y = c.height - if (w.isReserve()) @as(f32, 188) else 98;
            try c.plate(c.width * 0.5 - 221, y, 442, 38);
            try c.centered(c.width * 0.5 - 221, y + 12, 442, label, 14, ink);
        }
    }
    if (w.isReserve() and !w.scenario.mission()) return @import("survival.zig").draw(c, w);
    var b: [124]u8 = undefined;
    const movement: []const u8 = if (p.mode == .room) "Inside" else if (p.mode == .balloon) "In flight" else if (p.swimming) "Swimming" else if (p.mode == .deck) "Viewing deck" else if (p.stance == .prone) "Prone" else if (p.stance == .crouch) "Crouching" else if (p.running) "Running" else "Walking";
    try c.plate(10, c.height - 66, 196, 56);
    try c.centered(19, c.height - 54, 178, try std.fmt.bufPrint(&b, "{s}   •   {d:.0}% health", .{ movement, 100 * p.health }), 13, ink);
    try c.box(21, c.height - 31, 174, 9, 4, 0xc3b58f);
    if (p.health > 0) try c.box(21, c.height - 31, 174 * @as(f32, @floatCast(p.health)), 9, 4, if (p.health < 0.33) red else ink);
    const width: f32 = 468;
    const x = (c.width - width) * 0.5;
    try c.box(x, c.height - 48, width, 38, 9, ink);
    try c.centered(x, c.height - 36, width, "WASD move   •   V view   •   F interact   •   Tab map   •   Hold Alt for pointer", 12, paper);
    if (p.first) {
        try c.box(c.width * 0.5 - 2, c.height * 0.5 - 2, 4, 4, 2, paper);
    }
}
