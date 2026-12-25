//! Small, transient pieces of camp scenery. The permanent walls, gate,
//! cabin and lookout are already in the normal park mesh and model pass.
const std = @import("std");
const park = @import("park");
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const geo = @import("rendering/mesh.zig");
const marks = @import("rendering/marks.zig");
const hud = @import("../ui/hud/hud.zig");
const camp = @import("../game/survival/camp.zig");
const wildlife = @import("../game/wildlife/wildlife.zig");
const bounds = @import("rendering/bounds.zig");
const Library = @import("models.zig").Library;
const Mesh = geo.Mesh;
const Vec = geo.Vec;
const pi = std.math.pi;

fn f(n: anytype) f32 {
    return @floatFromInt(n);
}
fn vec(p: park.map.Point) Vec {
    return .{ @floatCast(p.x), @floatCast(p.y), @floatCast(p.z) };
}
fn floor(x: f64, z: f64) Vec {
    const m = &park.world.get().map;
    return .{ @floatCast(x), @floatCast(@max(m.groundY(x, z), m.waterY(x, z))), @floatCast(z) };
}
fn flame(mesh: *Mesh, at: Vec, seconds: f32, strength: f32) !void {
    for (0..11) |i| {
        const y = seconds * (3 + f(i % 3)) + f(i) * 1.21;
        const height = (0.16 + 0.15 * @sin(y) + 0.36 * strength) * (if (i % 2 == 0) @as(f32, 1) else 0.7);
        const base = geo.local(at, f(i) * 2.42, .{ 0, 0.07, 0.04 * f(i % 5) });
        const tip = geo.add(base, .{ 0.07 * @sin(y), height, 0.05 * @cos(y) });
        try mesh.tube(base, tip, 0.116, 0.012, 5, if (i % 3 == 0) 0xffcf5b else if (i % 3 == 1) 0xff7927 else 0xf4471c);
    }
    for (0..7) |i| {
        const y = @mod(seconds * 1.1 + f(i) * 0.74, 1.2);
        const spark = geo.local(at, 2.39 * f(i) - y, .{ 0, y + 0.14, 0.12 + 0.08 * y });
        try mesh.box(spark, .{ 0.017, 0.043, 0.017 }, 0, 0xffdc71);
    }
}
fn campfire(mesh: *Mesh, models: ?*Library, at: Vec, seconds: f32, remaining: f64) !void {
    const ashes = remaining <= 0;
    // The stone ring, logs and bed are a Blender model (tools/blender/props).
    // The flames and sparks stay here because they move.
    if (models) |lib| if (try lib.furnishing(if (ashes) "camp/campfire_ashes" else "camp/campfire", bounds.world(at, 0, @splat(1)))) {
        if (!ashes) try flame(mesh, at, seconds, std.math.clamp(@as(f32, @floatCast(remaining)) / 60, 0.35, 1));
        return;
    };
    try mesh.ellipsoid(geo.add(at, .{ 0, 0.025, 0 }), .{ 0.94, 0.08, 0.94 }, 0, 10, 3, if (ashes) 0x544943 else 0x893d22);
    for (0..10) |i| {
        const a = f(i) * pi / 5;
        const pos = geo.local(at, a, .{ 0, 0.068, 0.47 });
        try mesh.ellipsoid(pos, .{ 0.3, 0.19 + 0.026 * @cos(a * 3), 0.23 }, a, 6, 3, geo.tint(0x867966, 0.87 + 0.09 * f(i % 4)));
    }
    for (0..4) |i| {
        const a = f(i) * pi / 4;
        const low = geo.local(at, a, .{ 0, 0.09, -0.35 });
        const top = geo.local(at, a, .{ 0, 0.17, 0.35 });
        try mesh.tube(low, top, 0.047, 0.056, 6, if (ashes) 0x332925 else 0x65351f);
    }
    if (!ashes) try flame(mesh, at, seconds, std.math.clamp(@as(f32, @floatCast(remaining)) / 60, 0.35, 1));
}
fn pack(mesh: *Mesh, models: ?*Library, at: Vec, full: bool) !void {
    if (models) |lib| if (try lib.furnishing("camp/camp_pack", bounds.world(at, 0.22, @splat(1)))) return;
    const color: u32 = if (full) 0xa7653d else 0x655739;
    try mesh.box(geo.add(at, .{ 0, 0.144, 0 }), .{ 0.44, 0.27, 0.41 }, 0.22, color);
    try mesh.ellipsoid(geo.add(at, .{ 0, 0.262, 0 }), .{ 0.515, 0.118, 0.43 }, 0.22, 8, 4, 0xc5844d);
    for ([_]f32{ -0.11, 0.11 }) |dx| try mesh.box(geo.local(at, 0.22, .{ dx, 0.155, 0 }), .{ 0.05, 0.327, 0.419 }, 0.22, 0x56372e);
    try mesh.tube(geo.local(at, 0.22, .{ -0.33, 0.14, -0.31 }), geo.local(at, 0.22, .{ 0.33, 0.14, -0.31 }), 0.121, 0.121, 8, 0x749682);
}

fn fruit(mesh: *Mesh, models: ?*Library, s: *const Sim) !void {
    const m = &park.world.get().map;
    const at = m.cellOf(s.owner.x, s.owner.z);
    var z = @max(0, at.z - 14);
    while (z <= @min(m.n - 1, at.z + 14)) : (z += 1) {
        var x = @max(0, at.x - 14);
        while (x <= @min(m.n - 1, at.x + 14)) : (x += 1) {
            if (m.treeAt(x, z) != 1) continue;
            const id: i32 = @intCast(m.index(x, z));
            const number: usize = @intFromFloat(@floor(wildlife.forageLeft(s, id) * 5 + 0.005));
            if (number == 0) continue;
            const base = vec(m.cellCenter(x, z));
            for (0..number) |i| {
                const angle = f(@mod(id, 7)) + 2.413 * f(i);
                const pt = geo.local(base, angle, .{ 0, 1.72 + 0.48 * @cos(angle), 0.27 + 0.046 * f(i) });
                if (models) |lib| if (try lib.furnishing(if (i % 2 == 0) "camp/forage_fruit_a" else "camp/forage_fruit_b", bounds.world(pt, angle, @splat(1)))) continue;
                try mesh.ellipsoid(pt, .{ 0.18, 0.198, 0.17 }, angle, 6, 4, if (i % 2 == 0) 0xe45c2f else 0xf6a72e);
                try mesh.ellipsoid(geo.add(pt, .{ 0, 0.1, 0 }), .{ 0.07, 0.06, 0.144 }, angle, 5, 3, 0x79a73b);
            }
        }
    }
}

fn preview(mesh: *Mesh, ui: *const hud.Ui, s: *const Sim) !void {
    const kind = ui.survival.build;
    const site = camp.preview(s, kind) orelse return;
    const color: u32 = if (camp.check(s, kind, site)) |_| marks.gold else |_| marks.rejected;
    const scale = park.world.get().map.cellSize();
    const x = @as(f64, @floatFromInt(site.x)) * scale;
    const z = @as(f64, @floatFromInt(site.z)) * scale;
    const x1 = x + @as(f64, @floatFromInt(site.width)) * scale;
    const z1 = z + @as(f64, @floatFromInt(site.depth)) * scale;
    const fence = kind == .fence or kind == .gate;
    if (!fence) try marks.rect(mesh, &park.world.get().map, .{ .x = @intCast(site.x), .z = @intCast(site.z), .w = @intCast(site.width), .d = @intCast(site.depth) }, .{ .rgb = color, .radius = 0.041 });
    const corners = [_]Vec{ floor(x, z), floor(x1, z), floor(x1, z1), floor(x, z1) };
    for (corners, 0..) |a, i| {
        if (fence and i != (if (site.axis == .z) @as(usize, 3) else 0)) continue;
        const b = corners[(i + 1) % 4];
        const h: f32 = if (fence) 1.05 else if (kind == .tower) 1.9 else if (kind == .cabin) 1.3 else 0.23;
        const low: Vec = .{ 0, 0.082, 0 };
        const high: Vec = .{ 0, h, 0 };
        if (fence) try mesh.mark(geo.add(a, low), geo.add(b, low), 0.041, color);
        try mesh.mark(a, geo.add(a, high), 0.033, color);
        if (fence) try mesh.mark(b, geo.add(b, high), 0.033, color);
        if (h > 0.5) try mesh.mark(geo.add(a, high), geo.add(b, high), 0.028, color);
    }
}

pub fn draw(mesh: *Mesh, models: ?*Library, ui: *const hud.Ui, s: *const Sim) !void {
    const seconds = (f(s.time.tick % 10800) + @as(f32, @floatCast(s.time.alpha()))) / 15;
    const st = &s.survival;
    const p = &s.owner;
    for (st.sites.items) |site| {
        const pos = camp.point(site.cell);
        if (p.active() and park.animals.hyp(pos.x - p.x, pos.z - p.z) > 160) continue;
        const at = vec(pos);
        switch (site.kind) {
            .fire => try campfire(mesh, models, at, seconds, site.remaining),
            .snare => {
                if (models) |lib| if (try lib.furnishing("camp/camp_snare", bounds.world(at, 0, @splat(1)))) {
                    if (site.full()) try pack(mesh, models, at, true);
                    continue;
                };
                try mesh.ellipsoid(geo.add(at, .{ 0, 0.05, 0 }), .{ 0.76, 0.089, 0.65 }, 0, 8, 3, 0x91754d);
                if (site.full()) try pack(mesh, models, at, true) else try mesh.box(geo.add(at, .{ 0, 0.104, 0 }), .{ 0.36, 0.08, 0.34 }, 0.2, 0xb29459);
            },
        }
    }
    if (st.drop) |d| try pack(mesh, models, floor(d.x, d.z), true);
    if (!p.exposed()) return;
    try fruit(mesh, models, s);
    if (!st.life.asleep and ui.panel == .none and ui.survival.held == .build) try preview(mesh, ui, s);
}
