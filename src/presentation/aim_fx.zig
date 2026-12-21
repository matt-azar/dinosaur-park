//! Reticle, recoil and terrain impact presentation for the owner's kit.
//! Input, shot flight and hits stay on simulation time. The owner sees one
//! kick on an accepted launch and one mark on each confirmed contact.
const std = @import("std");
const Aim = @import("../game/survival/survival_gear.zig").Aim;
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const Event = @import("../game/simulation/events.zig").Event;
const geo = @import("rendering/mesh.zig");
const Orbit = @import("rendering/camera.zig").Orbit;
const marker = @import("../ui/hud/hit_marker.zig");
const Vec = geo.Vec;
const pi: f32 = std.math.pi;
const same = std.mem.eql;

pub const State = struct {
    raised: f32 = 0,
    chasing: bool = false,
    view_fov: f32 = 70,
    recoil: f32 = 0,
    flash: f32 = 0,
    danger: f32 = 0,
    source: f64 = 0,
    contact: marker.Mark = .{},
    mounted: marker.Mark = .{},
    hits: u32 = 0,
    downs: u32 = 0,
    dust: f32 = 0,
    point: Vec = @splat(0),
    water: bool = false,
    small: bool = false,

    pub fn step(fx: *State, dt: f32, aiming: bool) void {
        fx.raised = std.math.clamp(fx.raised + dt * (if (aiming) @as(f32, 4.5) else -4.5), 0, 1);
        fx.recoil = @max(fx.recoil - dt * 0.12, 0);
        fx.flash = @max(fx.flash - dt, 0);
        fx.dust = @max(fx.dust - dt, 0);
        fx.danger = @max(fx.danger - dt, 0);
        fx.contact.step(dt);
        fx.mounted.step(dt);
    }

    pub fn trigger(fx: *const State) Aim {
        if (fx.chasing) return .chase;
        return Aim.lift(fx.raised);
    }

    pub fn sight(fx: *State, orbit: *Orbit) void {
        fx.chasing = orbit.distance >= 0.64;
        fx.view_fov = orbit.vertical_fov;
        if (fx.chasing) return;
        // walk.orient supplies the actual aim direction, including sway.
        orbit.vertical_fov = 70 + (70.0 / 1.35 - 70) * fx.raised * fx.raised;
        fx.view_fov = orbit.vertical_fov;
        orbit.pitch = @max(-1.57, orbit.pitch - fx.recoil);
    }

    pub fn helicopter(fx: *State, s: *const Sim) void {
        const g = &s.story.gun;
        if (fx.hits != g.hits and g.marked >= s.time.tick) fx.mounted.hit(fx.downs != g.downs and g.heavy_mark, false, true);
        fx.hits = g.hits;
        fx.downs = g.downs;
    }

    pub fn onEvent(fx: *State, s: *const Sim, e: Event) void {
        switch (e.kind) {
            .survival_death, .survival_respawn => fx.* = .{},
            .survival_hurt => {
                const h = e.subject orelse return;
                if (h.kind != .dinosaur or !s.population.?.registry.contains(h)) return;
                const d = s.population.?.herd.kernel.dinoRow(h.index);
                fx.source = std.math.atan2(d.x - s.owner.x, d.z - s.owner.z);
                fx.danger = 1.4;
            },
            .survival_action => {
                const id = e.detail;
                if (same(u8, id, "rifle")) {
                    fx.recoil = if (fx.raised > 0.85) 0.02 else 0.035;
                    fx.flash = 0.105;
                    return;
                }
                if (same(u8, id, "dart")) {
                    fx.recoil = 0.01;
                    return;
                }
                if (same(u8, id, "darted")) {
                    fx.contact.hit(false, false, false);
                    return;
                }
                const head = same(u8, id, "game_head");
                const kill = head or same(u8, id, "game_down");
                if (kill or same(u8, id, "game_hit")) {
                    fx.contact.hit(kill, head, false);
                } else if (!same(u8, id, "shot_ground")) return;

                // Spears also emit these contact events.
                // Only a round or dart has a world impact on this tick.
                const at = s.survival.gear.impact;
                if (at.tick == 0 or at.tick != e.tick) return;
                fx.dust = 0.33;
                fx.point = .{ @floatCast(at.x), @floatCast(at.y), @floatCast(at.z) };
                fx.water = at.water;
                fx.small = s.survival.gear.dart_mode;
            },
            else => {},
        }
    }

    pub fn draw(fx: *const State, mesh: *geo.Mesh) !void {
        if (!mesh.effects or fx.dust <= 0) return;
        const p = 1.0 - fx.dust / 0.33;
        const strength: f32 = if (fx.small) 0.15 else if (fx.water) 0.4 else 0.35;
        if (!fx.water) try @import("wild_splash.zig").puffDust(mesh, fx.point, fx.point[0] + fx.point[2], p * 1.1, strength, 1.1);
        // Short, spreading dirt plumes or a narrower splash. The event's
        // saved contact stays fixed even as the owner and quarry move.
        for (0..10) |i| {
            const angle = @as(f32, @floatFromInt(i)) * (2 * pi / 10);
            const speed = 1.15 + 0.23 * @as(f32, @floatFromInt(i % 3));
            const horizontal = strength * (0.14 + speed * p);
            const lift = strength * ((if (fx.water) @as(f32, 2.8) else 1.3) * speed * p - 1.6 * p * p);
            const offset = Vec{ @sin(angle) * horizontal, lift, @cos(angle) * horizontal };
            const radius = (1 - p) * strength * (if (fx.water) @as(f32, 0.105) else 0.18);
            const tip = geo.add(fx.point, offset);
            if (fx.water) {
                try mesh.tube(geo.add(fx.point, geo.mul(offset, 0.72)), tip, radius, radius * 0.32, 4, if (i % 2 == 0) 0xb6e4e7 else 0xe6ffff);
            } else {
                try mesh.ellipsoid(tip, .{ radius, radius * 1.5, radius }, angle, 5, 3, if (i % 2 == 0) 0xc7ae8b else 0xe2cba8);
            }
        }
    }
};

test "trigger follows the camera while raising sights and when a wall retracts the boom" {
    var fx: State = .{};
    var orbit: Orbit = .{ .target = @splat(0), .extent = 100, .distance = 4, .vertical_fov = 58 };
    fx.sight(&orbit);
    try std.testing.expectEqual(.chase, fx.trigger());
    orbit.distance = 0;
    fx.sight(&orbit);
    try std.testing.expectEqual(.eye, fx.trigger());
    fx.step(0.1, true);
    fx.sight(&orbit);
    try std.testing.expectEqual(0.45, fx.trigger().amount());
    try std.testing.expect(fx.view_fov < 70);
    fx.step(0.1, true);
    try std.testing.expectEqual(.sights, fx.trigger());
    fx.step(0.2, false);
    try std.testing.expectEqual(.eye, fx.trigger());
}
