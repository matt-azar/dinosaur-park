//! North is +Z, east is -X. Cache the landscape between edits. Only the dinosaur
//! markers and the camera needle follow the simulation on each frame.
const std = @import("std");
const cells = @import("park").map;
const MapType = cells.Map;
const Orbit = @import("camera.zig").Orbit;
const geo = @import("mesh.zig");
const Point = @Vector(2, f32);
const size = 52;
const paper = 0xf3e7cb;
const ink = 0x2b231d;

fn pixel(i: usize, step: f32) f32 {
    return @round(@as(f32, @floatFromInt(i)) * step);
}

fn color(m: *const MapType, n: usize, col: usize, row: usize) u32 {
    const x0 = col * n / size;
    const z0 = row * n / size;
    const x1 = @max(x0 + 1, (col + 1) * n / size);
    const z1 = @max(z0 + 1, (row + 1) * n / size);
    var flags: u8 = 0;
    var fence = false;
    var trees: usize = 0;
    // Keep narrow paths and fences visible even at one pixel per block.
    for (z0..z1) |z| {
        for (x0..x1) |x| {
            const i = z * n + x;
            flags |= m.flags[i];
            trees += @intFromBool(m.tree[i] != 0);
            fence = fence or m.fence_h[i] != 0 or m.fence_v[i + z] != 0;
        }
    }
    if (flags & cells.BUILT != 0) return 0xb66545;
    if (flags & cells.ROAD != 0) return 0x5a6068;
    if (flags & cells.PATH != 0) return paper;
    if (flags & cells.TRACK != 0) return 0xb0893f;
    if (fence) return 0x5b3f2b;
    const h = m.cellHeight(@intCast((x0 + x1) / 2), @intCast((z0 + z1) / 2)) - m.water_level;
    if (h < -3) return 0x295d62;
    if (h < 0) return 0x5f9e8f;
    if (h < 0.8) return 0xd8c49a;
    const area = (x1 - x0) * (z1 - z0);
    if (trees * 5 >= area) return 0x3e5d3a;
    if (trees * 16 >= area) return 0x547848;
    if (h > 25) return 0xa39a88;
    if (h > 13) return 0xa99a5b;
    return 0x839957;
}

pub const Map = struct {
    pixels: [size][size]u32 = @splat(@splat(0x295d62)),

    pub fn refresh(self: *Map, m: *const MapType) void {
        const n: usize = @intCast(m.n);
        for (&self.pixels, 0..) |*row, z| {
            for (row, 0..) |*p, x| p.* = color(m, n, size - 1 - x, size - 1 - z);
        }
    }

    pub fn draw(self: *const Map, c: anytype, x: f32, y: f32, side: f32, orbit: Orbit, world: anytype) !void {
        const step = side / size;
        for (&self.pixels, 0..) |*row, z| {
            const top = pixel(z, step);
            var start: usize = 0;
            while (start < size) {
                var end = start + 1;
                while (end < size and row[end] == row[start]) end += 1;
                const left = pixel(start, step);
                try c.rect(x + left, y + top, pixel(end, step) - left, pixel(z + 1, step) - top, row[start]);
                start = end;
            }
        }

        const scale = side / orbit.extent;
        if (world.population) |*pop| {
            const reg = &pop.registry;
            var marked = std.StaticBitSet(size * size).empty;
            for (0..reg.slots(.dinosaur)) |i| {
                const d = reg.get(reg.handle(.dinosaur, i) orelse continue).?;
                if (!d.visible or d.vehicle != null) continue;
                const u = std.math.clamp(side - @as(f32, @floatCast(d.x)) * scale, 2, side - 2);
                const v = std.math.clamp(side - @as(f32, @floatCast(d.z)) * scale, 2, side - 2);
                const k = @as(usize, @intFromFloat(v / step)) * size + @as(usize, @intFromFloat(u / step));
                if (marked.isSet(k)) continue;
                marked.set(k);
                try c.rect(x + u - 2, y + v - 2, 4, 4, ink);
                try c.rect(x + u - 1, y + v - 1, 2, 2, 0xffc256);
            }
        }
        const cx = x + std.math.clamp(side - orbit.target[0] * scale, 9, side - 9);
        const cy = y + std.math.clamp(side - orbit.target[2] * scale, 9, side - 9);
        const center: Point = .{ cx, cy };
        const forward: Point = .{ @sin(orbit.yaw), @cos(orbit.yaw) };
        const right: Point = .{ -forward[1], forward[0] };
        for ([_]f32{ 9, 6 }, [_]u32{ ink, paper }) |r, rgb| {
            const tip = center + forward * @as(Point, @splat(r));
            const base = center - forward * @as(Point, @splat(r * 0.65));
            const wing = right * @as(Point, @splat(r * 0.65));
            try c.tri(tip, base + wing, base - wing, rgb);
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

test "a single path in the southwest survives downsampling and empty rows merge" {
    const park = @import("park");
    const t = std.testing;
    const m = &park.world.get().map;
    defer park.world.shutdown();
    const n = size * 2;
    const empty: [n * n]u8 = @splat(0);
    const deck: [n * n]f32 = @splat(0);
    var path = empty;
    path[n - 1] = 1;
    try t.expect(m.setCells(n, &empty, &path, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
    var map: Map = .{};
    map.refresh(m);
    try t.expectEqual(paper, map.pixels[size - 1][0]);
    const Canvas = struct {
        rects: usize = 0,

        pub fn rect(self: *@This(), _: f32, _: f32, _: f32, _: f32, _: u32) !void {
            self.rects += 1;
        }

        pub fn tri(_: *@This(), _: Point, _: Point, _: Point, _: u32) !void {}
    };
    var canvas: Canvas = .{};
    const Registry = @import("../entities.zig").Registry;
    var world: struct { population: ?struct { registry: Registry } } = .{ .population = .{ .registry = Registry.init(t.allocator) } };
    defer world.population.?.registry.deinit();
    const orbit: Orbit = .{ .target = .{ 36, 0, 54 }, .extent = 2 * n, .distance = 30 };
    try map.draw(&canvas, 0, 0, 160, orbit, &world);
    try t.expectEqual(size + 1, canvas.rects);
}
