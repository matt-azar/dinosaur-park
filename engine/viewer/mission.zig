//! A mission lives in the same world as the park. Only the two animal roles
//! replace the walk camera. Their controls act on real, persistent bodies.
const std = @import("std");
const sdl = @import("sdl");
const park = @import("park");
const scenario = @import("../scenario.zig");
const owner = @import("../owner.zig");
const Handle = @import("../entities.zig").Handle;
const Simulation = @import("../simulation.zig").Simulation;
const Orbit = @import("camera.zig").Orbit;
const geo = @import("mesh.zig");
const Library = @import("models.zig").Library;
const pi = std.math.pi;
const gold = 0xf4c764;
pub const draw = @import("mission_hud.zig").draw;
pub fn key(s: *Simulation, code: u32) !void {
    const st = &s.scenario;
    if (!st.mission() or st.status != .running) return;
    if (st.playingAnimal()) {
        const action: scenario.Action = switch (code) {
            sdl.SDLK_G => .interact,
            sdl.SDLK_X => .feed,
            sdl.SDLK_F => .drink,
            else => return,
        };
        return s.submit(.{ .scenario = action });
    }
    switch (code) {
        sdl.SDLK_G => return s.submit(.{ .scenario = .interact }),
        sdl.SDLK_R => return s.submit(.{ .scenario = .relocate }),
        sdl.SDLK_4 => if (st.id == .stray) return s.submit(.{ .scenario = .rescue }),
        sdl.SDLK_F => return s.submit(.{ .survival = .use }),
        sdl.SDLK_X => return s.submit(.{ .survival = .eat }),
        sdl.SDLK_T => return s.submit(.{ .survival = .sip }),
        sdl.SDLK_H => return s.submit(.{ .survival = .bandage }),
        sdl.SDLK_L => return s.submit(.{ .survival = .light }),
        else => {},
    }
}

pub fn hidden(s: *const Simulation, h: Handle) bool {
    const st = &s.scenario;
    return st.subject != null and st.subject.?.eql(h) and ((st.id == .rex and st.playingAnimal() and st.first) or (st.id == .stray and st.status == .won));
}
pub fn hiddenStock(s: *const Simulation, number: u32) bool {
    const st = &s.scenario;
    return st.id == .pig and st.playingAnimal() and st.first and st.stock == number;
}
fn as32(x: f64) f32 {
    return @floatCast(x);
}
fn f(n: anytype) f32 {
    return @floatFromInt(n);
}
pub fn camera(orbit: *Orbit, s: *Simulation) void {
    const st = &s.scenario;
    if (!st.playingAnimal()) return;
    const d = scenario.body(s) orelse return;
    const base = geo.between(.{ d.px, d.py, d.pz }, .{ d.x, d.y, d.z }, s.time.alpha());
    const yaw = as32(st.input.yaw + pi);
    const pitch = as32(-st.input.pitch);
    const actor = @import("animal_play.zig").current(s) orelse return;
    const m = &park.world.get().map;
    var eye = actor.eye(base, st.input.yaw, st.first, s.time.alpha());
    eye[1] = @max(eye[1], as32(m.water_level) + 0.23);
    orbit.* = .{ .target = eye, .distance = 0, .extent = orbit.extent, .yaw = yaw, .pitch = pitch, .vertical_fov = 70 };
    if (st.first) return;
    orbit.vertical_fov = 58;
    orbit.pitch = std.math.clamp(pitch + 0.22, -1.3, 1.47);
    const ray = geo.local(.{ 0, 0, 0 }, yaw, .{ 0, @sin(orbit.pitch), @cos(orbit.pitch) });
    const width = @max(3.5, as32(actor.length * 1.35));
    var dist: f32 = 0.2;
    while (dist <= width + 0.125) : (dist += 0.125) {
        const at = geo.add(eye, geo.mul(ray, dist));
        if (@max(m.groundY(at[0], at[2]), m.water_level) + 0.16 > at[1]) break;
    }
    orbit.distance = @min(dist - 0.2, width);
}

fn pole(mesh: *geo.Mesh, at: geo.Vec, t: f32) !void {
    // A small cairn and a bright double-sided flag mark the actual finish.
    for (0..7) |i| {
        const a = f(i) * 2 * pi / 7;
        try mesh.ellipsoid(geo.local(at, a, .{ 0, 0.12, 0.44 }), .{ 0.45, 0.4, 0.54 }, a, 7, 4, if (i % 2 == 0) 0x827e6b else 0xafa58f);
    }
    try mesh.tube(at, geo.add(at, .{ 0, 5.2, 0 }), 0.082, 0.055, 8, 0xe6d9b5);
    try mesh.ellipsoid(geo.add(at, .{ 0, 5.23, 0 }), .{ 0.25, 0.26, 0.25 }, 0, 8, 4, gold);
    var lower = geo.add(at, .{ 0, 3.64, 0 });
    var upper = geo.add(at, .{ 0, 5.07, 0 });
    for (1..11) |i| {
        const x = f(i) * 0.253;
        const z = @sin(3 * t - x * 2.7) * 0.13 * x;
        const drop = 0.055 * x * (@sin(t * 2.3 - x * 1.2) - 1);
        const a = geo.add(at, .{ x, 3.64 + drop, z });
        const b = geo.add(at, .{ x, 5.07 + drop, z });
        const color: u32 = if (i == 1) 0xffebcf else 0xe83a2c;
        try mesh.quad(lower, a, b, upper, color);
        try mesh.quad(upper, b, a, lower, color);
        lower = a;
        upper = b;
    }
}

pub fn world(mesh: *geo.Mesh, s: *const Simulation, models: ?*Library) !void {
    const st = &s.scenario;
    if (st.id == .pig and !st.first and st.status == .running) {
        const a = @import("../animal_control.zig").stockAt(s, st.stock) orelse return;
        return @import("wild_splash.zig").swimmer(mesh, s, a);
    }
    if (st.id != .rex and st.id != .summit) return;
    const target = scenario.marker(s) orelse return;
    const at = geo.Vec{ as32(target.x), as32(target.y), as32(target.z) };
    const t = (@as(f64, @floatFromInt(st.elapsed)) + s.time.alpha()) / @import("../clock.zig").HZ;
    if (st.id == .summit) return pole(mesh, at, as32(t));
    if (st.runner.caught) return;
    const r = &st.runner;
    const person = owner.State{ .mode = .foot, .stance = if (r.speed > 0) .stand else .crouch, .x = r.x, .y = target.y, .z = r.z, .yaw = r.yaw, .stride = t * 11, .speed = r.speed };
    try @import("walk.zig").figure(mesh, models, s, at, as32(r.yaw), &person);
}
