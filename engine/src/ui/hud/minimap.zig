//! North is +Z, east is -X. Cache the landscape between edits, then draw
//! the selected park layer, live animals and camera in that order.
const std = @import("std");
const cells = @import("park").map;
const MapType = cells.Map;
const Orbit = @import("../../presentation/rendering/camera.zig").Orbit;
const geo = @import("../../presentation/rendering/mesh.zig");
const Point = @Vector(2, f32);
const font = @import("../font.zig");
const paper = 0xf3e7cb;
const ink = 0x2b231d;

// Match Minimap._paint_rows including its northwest light and its palette.
// The native map invalidates this on edits. Stream one texel per cell with
// the static meshes, then pan or enlarge using only four texture coordinates.
fn blend(a: u32, b: u32, amount: f64, shade: f64) u32 {
    var result: u32 = 0;
    inline for ([_]u5{ 16, 8, 0 }) |shift| {
        const lo: f64 = @floatFromInt((a >> shift) & 255);
        const hi: f64 = @floatFromInt((b >> shift) & 255);
        const v = std.math.lerp(lo, hi, std.math.clamp(amount, 0, 1)) * shade;
        result |= @as(u32, @intFromFloat(@round(@min(255, v)))) << shift;
    }
    return result;
}

fn color(m: *const MapType, x: i64, z: i64) u32 {
    const i = m.index(x, z);
    const flags = m.flags[i];
    if (flags & cells.BUILT != 0) return paper;
    if (m.bridge[i] != 0) return 0x8f6e4e;
    if (flags & cells.ROAD != 0) return 0x5a6068;
    if (flags & cells.PATH != 0) return 0xd3c4a2;
    if (flags & cells.TRACK != 0) return 0x5b3f2b;
    const h = m.cellHeight(x, z) - m.water_level;
    if (flags & cells.WATER != 0) return blend(0x5f9e8f, 0x1e4a48, -h / 4, 1);
    if (m.fence_h[i] != 0 or m.fence_v[i + @as(usize, @intCast(z))] != 0) return ink;
    const shade = std.math.clamp(1 + (m.cornerHeight(x + 1, z + 1) - m.cornerHeight(x, z)) * 0.22, 0.6, 1.4);
    if (h < 0.5) return blend(0xd8c49a, 0, 0, @min(1.15, shade));
    if (m.tree[i] != 0) return blend(0x3e5d3a, 0, 0, shade);
    return blend(0x6d8f45, 0xa39a88, h / 14, shade);
}

pub fn paint(m: *const MapType, pixels: []u8) void {
    const n: usize = @intCast(m.n);
    for (0..n) |z| for (0..n) |x| {
        const rgb = color(m, @intCast(x), @intCast(z));
        const j = (n * n - 1 - z * n - x) * 4;
        pixels[j..][0..4].* = .{ @truncate(rgb >> 16), @truncate(rgb >> 8), @truncate(rgb), 255 };
    };
}

pub const Map = struct {
    cells: u16 = 0,
    layers: @import("overlay.zig").State = .{},
    origin: Point = @splat(0),
    span: f32 = 1,

    pub fn deinit(self: *Map) void {
        self.layers.deinit();
        self.* = .{};
    }

    pub fn at(self: *const Map, x: f32, y: f32) Point {
        return self.origin + Point{ x, y } * @as(Point, @splat(self.span));
    }

    pub fn zoom(self: *Map, x: f32, y: f32, by: f32) void {
        const fixed = self.at(x, y);
        self.span = std.math.clamp(self.span * std.math.pow(f32, 0.80, by), 0.08, 1);
        self.origin = @min(@as(Point, @splat(1 - self.span)), @max(@as(Point, @splat(0)), fixed - Point{ x, y } * @as(Point, @splat(self.span))));
    }

    pub fn draw(self: *const Map, c: anytype, x: f32, y: f32, side: f32, orbit: Orbit, world: anytype) !void {
        return self.picture(c, x, y, side, orbit, world, false);
    }

    pub fn parkView(self: *const Map, c: @import("hud.zig").Canvas, x: f32, y: f32, side: f32, orbit: Orbit, s: *const @import("../../game/simulation/simulation.zig").Simulation) !void {
        return self.picture(c, x, y, side, orbit, s, true);
    }

    fn picture(self: *const Map, c: anytype, x: f32, y: f32, side: f32, orbit: Orbit, world: anytype, comptime park_mode: bool) !void {
        if (self.cells == 0) return;
        const n: f32 = @floatFromInt(self.cells);
        const margin = @max(0.5, self.span * n / side * 0.5);
        const extent = self.span * n - 2 * margin;
        try font.quad(c.mesh, c.width, c.height, .{ x + c.inset, y, side, side }, .{ self.origin[0] * n + margin, font.map_y + self.origin[1] * n + margin, extent, extent }, 0xffffff);
        const sheet = if (park_mode) @import("overlay_shapes.zig").Sheet.init(c, x, y, side, orbit.extent) else {};
        if (park_mode) try c.ui.map.layers.draw(world, sheet);
        const scale = side / self.span;
        const base = (@as(Point, @splat(1)) - self.origin) * @as(Point, @splat(scale));
        const unit = scale / orbit.extent;
        const size = 64;
        const step = side / size;
        if (world.population) |*pop| {
            const reg = &pop.registry;
            var marked = std.StaticBitSet(size * size).empty;
            for (0..reg.slots(.dinosaur)) |i| {
                const d = reg.read(reg.handle(.dinosaur, i) orelse continue).?;
                if (!d.visible or d.vehicle != null or i >= pop.herd.slots or pop.herd.kernel.d_live[i] == 0) continue;
                const animal = pop.herd.kernel.dinoRow(i);
                const sp = @import("park").spatial;
                if (animal.has(sp.DEAD | sp.GONE)) continue;
                const u = base[0] - @as(f32, @floatCast(d.x)) * unit;
                const v = base[1] - @as(f32, @floatCast(d.z)) * unit;
                if (u < 2 or u > side - 2 or v < 2 or v > side - 2) continue;
                const k = @as(usize, @intFromFloat(v / step)) * size + @as(usize, @intFromFloat(u / step));
                if (marked.isSet(k)) continue;
                marked.set(k);
                try c.rect(x + u - 2, y + v - 2, 4, 4, ink);
                try c.rect(x + u - 1, y + v - 1, 2, 2, if (animal.has(sp.CARNIVORE)) 0xef604b else 0xf9d95a);
            }
        }
        if (park_mode) return sheet.camera(orbit);
        const cx = x + std.math.clamp(base[0] - orbit.target[0] * unit, 9, side - 9);
        const cy = y + std.math.clamp(base[1] - orbit.target[2] * unit, 9, side - 9);
        const center: Point = .{ cx, cy };
        const forward: Point = .{ @sin(orbit.yaw), @cos(orbit.yaw) };
        const right: Point = .{ -forward[1], forward[0] };
        for ([_]f32{ 9, 6 }, [_]u32{ ink, paper }) |r, rgb| {
            const tip = center + forward * @as(Point, @splat(r));
            const tail = center - forward * @as(Point, @splat(r * 0.65));
            const wing = right * @as(Point, @splat(r * 0.65));
            try c.tri(tip, tail + wing, tail - wing, rgb);
        }
    }
};

/// Undo the camera's perspective scale using its orthogonal matrix rows.
/// Stop the native terrain search at the water plane for a submerged cell.
pub fn pick(m: *const MapType, orbit: Orbit, width: f32, height: f32, x: f32, y: f32) ?geo.Vec {
    if (x < 0 or y < 0 or x >= width or y >= height) return null;
    const cam = orbit.camera(width / height);
    const a = cam.mvp;
    const right: geo.Vec = .{ a[0], a[4], a[8] };
    const up: geo.Vec = .{ a[1], a[5], a[9] };
    const forward: geo.Vec = .{ a[3], a[7], a[11] };
    const dx = geo.mul(right, (2 * x / width - 1) / geo.dot(right, right));
    const dy = geo.mul(up, (1 - 2 * y / height) / geo.dot(up, up));
    const dir = geo.unit(geo.add(forward, geo.add(dx, dy)));
    const eye = cam.eye;
    const level: f32 = @floatCast(m.water_level);
    const water = if (dir[1] < 0) (level - eye[1]) / dir[1] else std.math.inf(f32);
    const limit = orbit.distance + 2 * orbit.extent + 50;
    // Let the final raycast step straddle the waterline, then keep the nearer hit.
    const land = m.raycast(.{ .x = eye[0], .y = eye[1], .z = eye[2] }, .{ .x = dir[0], .y = dir[1], .z = dir[2] }, @min(water + 1, limit));
    const hit: geo.Vec = if (land != null and land.?.y >= level)
        .{ land.?.x, land.?.y, land.?.z }
    else if (water >= 0 and water <= limit)
        geo.add(eye, geo.mul(dir, water))
    else
        return null;
    if (hit[0] < 0 or hit[2] < 0 or hit[0] >= orbit.extent or hit[2] >= orbit.extent) return null;
    return hit;
}

test "cursor follows rotated terrain, stops at water and rejects the sky" {
    const park = @import("park");
    const t = std.testing;
    const m = &park.world.get().map;
    defer park.world.shutdown();
    const n = 32;
    var h = park.storage.host.PackedFloat32Array.init();
    defer h.deinit();
    h.resize((n + 1) * (n + 1));
    @memset(h.itemsMut(), 2);
    try t.expect(m.setHeights(&h, n, 2));
    var orbit: Orbit = .{ .target = .{ 22, 2, 30 }, .extent = 64, .distance = 16 };
    for (0..8) |_| {
        orbit.turn(std.math.pi / 4.0, 0);
        const p = pick(m, orbit, 800, 450, 400, 225).?;
        for (p, orbit.target) |v, goal| try t.expectApproxEqAbs(goal, v, 0.001);
    }
    m.water_level = 4;
    const wet = pick(m, orbit, 800, 450, 400, 225).?;
    try t.expectApproxEqAbs(@as(f32, 4), wet[1], 0.001);
    orbit.pitch = 0.15;
    try t.expect(pick(m, orbit, 800, 450, 400, 0) == null);
}

test "wheel keeps the map point fixed for a jump and zooming out restores the island" {
    var map = Map{};
    const p = map.at(0.25, 0.75);
    map.zoom(0.25, 0.75, 2);
    try std.testing.expect(map.span < 1);
    try std.testing.expectEqual(p, map.at(0.25, 0.75));
    map.zoom(0.25, 0.75, -5);
    try std.testing.expectEqual(@as(f32, 1), map.span);
    try std.testing.expectEqual(Point{ 0, 0 }, map.origin);
}
