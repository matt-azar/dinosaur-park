//! Two triangles per mark. The surface shader draws the print in local
//! coordinates, which keeps small tracks smooth on camera turns.
const std = @import("std");
const park = @import("park");
const tracks = @import("../game/dinosaurs/animal_tracks.zig");
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const geo = @import("rendering/mesh.zig");
const hud = @import("../ui/hud/hud.zig");

pub fn draw(mesh: *geo.Mesh, s: *const Sim) !void {
    if (!s.owner.exposed() or s.population == null) return;
    const sheet = s.population.?.herd.ecology.tracks orelse return;
    const map = &park.world.get().map;
    for (0..sheet.len) |i| {
        const mark = sheet.at(i);
        const dx = s.owner.x - mark.x;
        const dz = s.owner.z - mark.z;
        if (dx * dx + dz * dz > tracks.shown * tracks.shown) continue;
        const center: geo.Vec = .{ mark.x, 0, mark.z };
        const shape: f32 = @floatFromInt(@backingInt(mark.shape));
        const opacity = mark.strength(s.time.tick);
        const vertices = try mesh.vertices.addManyAsArray(mesh.allocator, 6);
        const uv = [_][2]f32{ .{ 0, 0 }, .{ 0, 1 }, .{ 1, 1 }, .{ 1, 0 } };
        for (uv, [_]usize{ 0, 1, 2, 5 }) |p, j| {
            var pos = geo.local(center, mark.yaw, .{ (p[0] - 0.5) * mark.size, 0, (p[1] - 0.5) * mark.size });
            pos[1] = @floatCast(map.groundY(pos[0], pos[2]) + 0.057);
            vertices[j] = .{ .pos = pos, .normal = .{ p[0], p[1], shape }, .color = .{ opacity, 0, 0, -10 } };
        }
        vertices[3] = vertices[0];
        vertices[4] = vertices[2];
    }
}

pub fn hint(c: hud.Canvas, s: *const Sim, y: f32) !void {
    if (c.ui.panel != .none or s.story.talk != null or s.survival.life.asleep or s.survival.outpost.card != null or s.owner.swimming) return;
    var buf: [192]u8 = undefined;
    const label = tracks.read(s, &buf) orelse return;
    const width = @min(c.width - 42, @import("../ui/font.zig").measure(label, 11, .sans) + 23);
    const x = (c.width - width) * 0.5;
    try c.box(x, y, width, 23, 5, 0x313b33);
    try c.centered(x + 4, y + 6, width - 8, label, 11, 0xf6edd7);
}
