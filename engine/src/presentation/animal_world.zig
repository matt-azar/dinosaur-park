//! Visual consequences of the live wildlife records. A clutch is drawn at
//! the same terrain point that is used for picking and for relocation.
const std = @import("std");
const park = @import("park");
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const Nest = @import("../game/dinosaurs/ecology.zig").Nest;
const geo = @import("rendering/mesh.zig");
const Mesh = geo.Mesh;
const Vec = geo.Vec;
const tau = 2 * std.math.pi;
fn f(i: anytype) f32 {
    return @floatFromInt(i);
}

const Clutch = struct {
    base: Vec,
    size: f32,
    fn of(s: *const Sim, n: Nest) Clutch {
        const m = &park.world.get().map;
        const cell: i64 = n.cell;
        const at = m.cellCenter(@rem(cell, m.n), @divTrunc(cell, m.n));
        const bulk = s.catalog.?.data().species[n.species].bulk;
        return .{
            .base = .{ @floatCast(at.x), @floatCast(m.groundY(at.x, at.z)), @floatCast(at.z) },
            .size = std.math.clamp(bulk, 0.6, 1.8),
        };
    }
    fn atAngle(c: Clutch, a: f32, height: f32, radius: f32) Vec {
        const pos = geo.local(c.base, a, .{ 0, 0, c.size * radius });
        const y: f32 = @floatCast(park.world.get().map.groundY(pos[0], pos[2]));
        return .{ pos[0], y + c.size * height, pos[2] };
    }
    fn draw(c: Clutch, mesh: *Mesh, count: u8) !void {
        const spin = c.base[0] * 1.7;
        const size = c.size;
        const sectors = 9;
        const mid = geo.add(c.base, .{ 0, size * 0.085, 0 });
        var inner = c.atAngle(spin, 0.1, 0.55);
        var outer = c.atAngle(spin, 0.056, 1);
        var edge = c.atAngle(spin, -0.12, 1.04);
        for (1..sectors + 1) |i| {
            const a = spin + f(i) * tau / sectors;
            const a1 = c.atAngle(a, 0.1, 0.55);
            const a2 = c.atAngle(a, 0.056, 1);
            const a3 = c.atAngle(a, -0.12, 1.04);
            try mesh.tri(mid, inner, a1, 0x493620);
            try mesh.tri(inner, outer, a2, 0x60482b);
            try mesh.tri(inner, a2, a1, 0x5c442a);
            try mesh.tri(outer, edge, a3, 0x46321f);
            try mesh.tri(outer, a3, a2, 0x4c3824);
            const stick = c.atAngle(a - 0.12, 0.12, 0.68);
            try mesh.tube(c.atAngle(a - 0.82, 0.1, 0.85), stick, 0.039 * size, 0.024 * size, 4, if (i % 2 == 0) 0x947049 else 0x735333);
            inner = a1;
            outer = a2;
            edge = a3;
        }
        for (0..count) |i| {
            const a = spin + f(i) * tau / f(count);
            const pos = c.atAngle(a, 0.235, if (count == 1) 0 else 0.31);
            try mesh.ellipsoid(pos, geo.mul(.{ 0.34, 0.48, 0.34 }, size), a, 6, 4, if (i % 2 == 0) 0xe8e1c8 else 0xe2dbbb);
        }
    }
};

pub fn pick(s: *const Sim, x: f64, z: f64) ?u32 {
    var best: ?u32 = null;
    var distance = std.math.inf(f64);
    for (s.population.?.herd.ecology.nests.items) |n| {
        const c = Clutch.of(s, n);
        const d = park.animals.hyp(x - c.base[0], z - c.base[2]);
        if (d < distance and d < 1.1 * c.size) {
            best = n.id;
            distance = d;
        }
    }
    return best;
}

pub fn draw(mesh: *Mesh, s: *const Sim) !void {
    for (s.population.?.herd.ecology.nests.items) |n| try Clutch.of(s, n).draw(mesh, n.count);
}
