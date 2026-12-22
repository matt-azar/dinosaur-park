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

// Match Minimap._paint_rows including its northwest light and palette.
// Paint both textures only on a landscape change. Zoom the cached atlas.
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

fn color(m: *const MapType, x: i64, z: i64, fences: bool) u32 {
    const i = m.index(x, z);
    const flags = m.flags[i];
    if (flags & cells.BUILT != 0) return paper;
    if (m.bridge[i] != 0) return 0x8f6e4e;
    if (flags & cells.ROAD != 0) return 0x5a6068;
    if (flags & cells.PATH != 0) return 0xd3c4a2;
    if (flags & cells.TRACK != 0) return 0x5b3f2b;
    if (flags & cells.WATER != 0) return blend(0x5f9e8f, 0x1e4a48, (m.levelAt(x, z) - m.cellHeight(x, z)) / 4, 1);
    // The bed a low lake leaves dry is sand, as its banks are.
    const h = m.cellHeight(x, z) - m.water_level;
    if (fences and (m.fence_h[i] != 0 or m.fence_v[i + @as(usize, @intCast(z))] != 0)) return ink;
    const shade = std.math.clamp(1 + (m.cornerHeight(x + 1, z + 1) - m.cornerHeight(x, z)) * 0.22, 0.6, 1.4);
    if (h < 0.5) return blend(0xd8c49a, 0, 0, @min(1.15, shade));
    if (m.tree[i] != 0) return blend(0x3e5d3a, 0, 0, shade);
    return blend(0x6d8f45, 0xa39a88, h / 14, shade);
}

pub fn paint(m: *const MapType, pixels: []u8) void {
    const n: usize = @intCast(m.n);
    paintRect(m, pixels, 0, 0, n, n);
}

/// Repaint cells x0 <= x < x1, z0 <= z < z1 only: each reads its own cell
/// and corners, so an edit repaints just the cells it changed.
pub fn paintRect(m: *const MapType, pixels: []u8, x0: usize, z0: usize, x1: usize, z1: usize) void {
    const n: usize = @intCast(m.n);
    for (z0..z1) |z| for (x0..x1) |x| {
        const rgb = color(m, @intCast(x), @intCast(z), true);
        const j = (n * n - 1 - z * n - x) * 4;
        pixels[j..][0..4].* = rgba(rgb);
    };
}

// Keep the native one-pixel-per-cell image for lake reflections. The
// atlas has room to ink roof edges, tree crowns and fence lines at the
// enlarged map's resolution, without changing the actual park grid.
pub fn textureSide(n: u32) u32 {
    std.debug.assert(n > 0 and n <= font.max_cells);
    return n * @min(font.max_cells / n, if (n <= 128) @as(u32, 4) else 3);
}

pub const Texture = struct {
    storage: []u8,
    shore: []u8,
    detail: []u8,
    side: u32,

    pub fn prepare(a: std.mem.Allocator, m: *const MapType) !Texture {
        const n: u32 = @intCast(m.n);
        const side = textureSide(n);
        const storage = try a.alloc(u8, 4 * (n * n + if (side != n) side * side else 0));
        const shore = storage[0 .. n * n * 4];
        paint(m, shore);
        const detail = if (side == n) shore else storage[shore.len..];
        if (side != n) paintDetail(m, shore, detail);
        return .{ .storage = storage, .shore = shore, .detail = detail, .side = side };
    }
};

fn rgba(rgb: u32) [4]u8 {
    return .{ @truncate(rgb >> 16), @truncate(rgb >> 8), @truncate(rgb), 255 };
}

// Resolve the strand at atlas resolution from the actual height field.
// Both axes run backwards on the chart. Permanent paths and facilities
// keep their square footprints all the way to the water.
const Bank = struct {
    nw: f64,
    ne: f64,
    sw: f64,
    se: f64,

    fn near(m: *const MapType, x: i64, z: i64) ?Bank {
        const level = m.levelAt(x, z);
        const nw = m.cornerHeight(x + 1, z + 1) - level;
        const ne = m.cornerHeight(x, z + 1) - level;
        const sw = m.cornerHeight(x + 1, z) - level;
        const se = m.cornerHeight(x, z) - level;
        if (@min(nw, ne, sw, se) >= 0.6 or @max(nw, ne, sw, se) < -0.5) return null;
        return .{ .nw = nw, .ne = ne, .sw = sw, .se = se };
    }

    fn pigment(self: Bank, u: usize, v: usize, scale: usize) u32 {
        const step = 1 / @as(f64, @floatFromInt(scale));
        const x = (@as(f64, @floatFromInt(u)) + 0.5) * step;
        const z = (@as(f64, @floatFromInt(v)) + 0.5) * step;
        const h = std.math.lerp(std.math.lerp(self.nw, self.ne, x), std.math.lerp(self.sw, self.se, x), z);
        if (h < 0) return blend(0x5f9e8f, 0x1e4a48, -h / 4, 1);
        const shade = std.math.clamp(1 + (self.nw - self.se) * 0.22, 0.6, 1.15);
        return blend(0xd8c49a, 0x6d8f45, (h - 0.3) / 0.3, shade);
    }
};

fn paintDetail(m: *const MapType, source: []const u8, pixels: []u8) void {
    const n: usize = @intCast(m.n);
    const side: usize = textureSide(@intCast(n));
    const scale = side / n;
    std.debug.assert(source.len == n * n * 4 and pixels.len == side * side * 4);
    for (0..n) |row| for (0..n) |col| {
        const src = (row * n + col) * 4;
        const rgb = (@as(u32, source[src]) << 16) | (@as(u32, source[src + 1]) << 8) | source[src + 2];
        const x: i64 = @intCast(n - 1 - col);
        const z: i64 = @intCast(n - 1 - row);
        const i = m.index(x, z);
        const flags = m.flags[i];
        const built = flags & cells.BUILT != 0;
        const natural = !built and m.bridge[i] == 0 and flags & (cells.ROAD | cells.TRACK | cells.PATH) == 0;
        const crown = natural and m.tree[i] != 0 and flags & cells.WATER == 0;
        const bank = if (natural and !crown) Bank.near(m, x, z) else null;
        const east = built and !m.isBuilt(x - 1, z);
        const south = built and !m.isBuilt(x, z - 1);
        const dx = edgeColor(m, x, z, x - 1, z);
        const dz = edgeColor(m, x, z, x, z - 1);
        const wx = edgeColor(m, x, z, x + 1, z);
        const wz = edgeColor(m, x, z, x, z + 1);
        const fill = if (rgb == ink) color(m, x, z, false) else rgb;
        for (0..scale) |v| {
            var offset = ((row * scale + v) * side + col * scale) * 4;
            for (0..scale) |u| {
                const r = u + 1 == scale;
                const b = v + 1 == scale;
                var pixel = if (bank) |shore| shore.pigment(u, v, scale) else fill;
                if ((east and r) or (south and b)) pixel = 0xb0893f;
                if (crown) {
                    if (b or r) pixel = 0x2f5036;
                    if (scale > 2 and (b or v == 0) and (r or u == 0)) pixel = 0x628047;
                    if (u == 1 and v == 0) pixel = 0x517544;
                }
                if (u == 0 and wx != 0) pixel = wx;
                if (v == 0 and wz != 0) pixel = wz;
                if (r and dx != 0) pixel = dx;
                if (b and dz != 0) pixel = dz;
                pixels[offset..][0..4].* = rgba(pixel);
                offset += 4;
            }
        }
    };
}

fn edgeColor(m: *const MapType, x: i64, z: i64, x2: i64, z2: i64) u32 {
    if (m.fenceBetween(x, z, x2, z2) == 0) return 0;
    return if (m.gateBetween(x, z, x2, z2)) 0xf9d95a else ink;
}

// The atlas sampler clamps at the edge of the atlas, not at the last map
// pixel. Clamp the edge strips separately instead of shrinking every crop
// by a texel, which used to shift a path away from its overlay at high zoom.
fn cropAxis(start: f32, span: f32, texture: f32, guard: f32) [4]f32 {
    return .{ 0, std.math.clamp(guard - start, 0, span), std.math.clamp(texture - guard - start, 0, span), span };
}

pub fn backdrop(c: anytype, x: f32, y: f32, side: f32, n: u32, origin: Point, span: f32) !void {
    const texture: f32 = @floatFromInt(textureSide(n));
    const view = origin * @as(Point, @splat(texture));
    const width = span * texture;
    const guard = std.math.clamp(width / side, 0.5, 2);
    const us = cropAxis(view[0], width, texture, guard);
    const vs = cropAxis(view[1], width, texture, guard);
    const scale = side / width;
    for (0..3) |j| for (0..3) |i| {
        const w = us[i + 1] - us[i];
        const h = vs[j + 1] - vs[j];
        if (w <= 0 or h <= 0) continue;
        const u = std.math.clamp(view[0] + us[i], guard, texture - guard);
        const v = std.math.clamp(view[1] + vs[j], guard, texture - guard);
        try font.quad(c.mesh, c.width, c.height, .{ x + c.inset + us[i] * scale, y + vs[j] * scale, w * scale, h * scale }, .{ u, font.map_y + v, if (i == 1) w else 0, if (j == 1) h else 0 }, 0xffffff);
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
        try backdrop(c, x, y, side, self.cells, self.origin, self.span);
        try c.rect(x - 1, y - 1, side + 2, 1, 0xc68a2e);
        try c.rect(x - 1, y + side, side + 2, 1, 0xc68a2e);
        try c.rect(x - 1, y, 1, side, 0xc68a2e);
        try c.rect(x + side, y, 1, side, 0xc68a2e);
        const sheet = if (park_mode) @import("overlay_shapes.zig").Sheet.init(c, x, y, side, orbit.extent) else {};
        if (park_mode) try c.ui.map.layers.draw(world, sheet);
        const scale = side / self.span;
        const base = (@as(Point, @splat(1)) - self.origin) * @as(Point, @splat(scale));
        const unit = scale / orbit.extent;
        const size = 192;
        const step = @max(2, side / size);
        const radius: f32 = if (side >= 320) 3 else 2;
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
                if (u < radius or u > side - radius or v < radius or v > side - radius) continue;
                const k = @as(usize, @intFromFloat(v / step)) * size + @as(usize, @intFromFloat(u / step));
                if (marked.isSet(k)) continue;
                marked.set(k);
                const left = x + u - radius;
                const top = y + v - radius;
                try c.rect(left, top, 2 * radius, 2 * radius, ink);
                try c.rect(left + 1, top + 1, 2 * radius - 2, 2 * radius - 2, if (animal.has(sp.CARNIVORE)) 0xef604b else 0xf9d95a);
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

pub const Ray = struct { eye: geo.Vec, dir: geo.Vec };

/// Use the same perspective for aircraft and the ground behind them.
pub fn pointerRay(orbit: Orbit, width: f32, height: f32, x: f32, y: f32) ?Ray {
    if (x < 0 or y < 0 or x >= width or y >= height) return null;
    const cam = orbit.camera(width / height);
    const a = cam.mvp;
    const right: geo.Vec = .{ a[0], a[4], a[8] };
    const up: geo.Vec = .{ a[1], a[5], a[9] };
    const forward: geo.Vec = .{ a[3], a[7], a[11] };
    const dx = geo.mul(right, (2 * x / width - 1) / geo.dot(right, right));
    const dy = geo.mul(up, (1 - 2 * y / height) / geo.dot(up, up));
    return .{ .eye = cam.eye, .dir = geo.unit(geo.add(forward, geo.add(dx, dy))) };
}

/// Stop the native terrain search at the water plane for a submerged cell.
pub fn pick(m: *const MapType, orbit: Orbit, width: f32, height: f32, x: f32, y: f32) ?geo.Vec {
    const ray = pointerRay(orbit, width, height, x, y) orelse return null;
    // A low lake lies under the sea's level: look again at the level found.
    const hit = pickAt(m, orbit, ray, @floatCast(m.water_level)) orelse return null;
    const level = m.waterY(hit[0], hit[2]);
    return if (level == m.water_level) hit else pickAt(m, orbit, ray, @floatCast(level));
}

fn pickAt(m: *const MapType, orbit: Orbit, ray: anytype, level: f32) ?geo.Vec {
    const dir = ray.dir;
    const eye = ray.eye;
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

test "map keeps shoreline cells intact and resolves a gate on the correct edge" {
    const park = @import("park");
    const t = std.testing;
    for (1..font.max_cells + 1) |n| {
        const side = textureSide(@intCast(n));
        try t.expect(side >= n and side <= font.max_cells and side % n == 0);
    }
    const m = &park.world.get().map;
    defer park.world.shutdown();
    const n = 32;
    var h = park.storage.host.PackedFloat32Array.init();
    defer h.deinit();
    h.resize((n + 1) * (n + 1));
    @memset(h.itemsMut(), 2);
    try t.expect(m.setHeights(&h, n, 2));
    const blank: [n * n]u8 = @splat(0);
    const deck: [n * n]f32 = @splat(0);
    try t.expect(m.setCells(n, &blank, &blank, &blank, &blank, &blank, &blank, &blank, &blank, &blank, &deck));
    try t.expect(m.setEdge(1, 8 * (n + 1) + 12, cells.FENCE_BASIC));
    try t.expect(m.setEdge(1, 9 * (n + 1) + 12, cells.FENCE_BASIC));
    m.setGates(&.{12 | (8 << 12) | (1 << 24)});
    const image = try Texture.prepare(t.allocator, m);
    defer t.allocator.free(image.storage);
    const x = n - 1 - 12;
    const y = n - 1 - 8;
    const native = (y * n + x) * 4;
    try t.expectEqual(rgba(ink), image.shore[native..][0..4].*);
    // In the enlarged image both adjacent cells contribute to a fine line.
    const edge = ((y * 4 + 1) * image.side + x * 4 + 3) * 4;
    try t.expectEqual(rgba(0xf9d95a), image.detail[edge..][0..4].*);
    try t.expectEqual(rgba(0xf9d95a), image.detail[edge + 4 ..][0..4].*);
    try t.expectEqual(rgba(ink), image.detail[edge - 16 * image.side ..][0..4].*);
    try t.expectEqual(rgba(color(m, 12, 8, false)), image.detail[edge - 4 ..][0..4].*);
}
