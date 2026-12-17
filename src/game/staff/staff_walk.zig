//! Paths are held by the traveler. A graph search may be reused or
//! replaced on the next decision. Save the unrounded current position in
//! the entity and the remaining ordered cell IDs here.
const std = @import("std");
const park = @import("park");
const Graph = @import("../visitors/visitor_path.zig").Graph;
const Entity = @import("../simulation/entities.zig").Entity;
const Map = park.map.Map;
const Allocator = std.mem.Allocator;
const dt = @import("../../integration/clock.zig").TICK;

pub fn cell(m: *const Map, e: *const Entity) i32 {
    if (m.n <= 0) return -1;
    const pos = m.cellOf(e.x, e.z);
    return if (m.inBounds(pos.x, pos.z)) @intCast(m.index(pos.x, pos.z)) else -1;
}

pub fn center(m: *const Map, tile: i32) park.map.Point {
    return m.cellCenter(@mod(tile, m.n), @divTrunc(tile, m.n));
}

pub fn halt(e: *Entity) void {
    e.vx = 0;
    e.vz = 0;
}

pub fn place(e: *Entity, at: park.map.Point) void {
    e.x = at.x;
    e.y = at.y;
    e.z = at.z;
    halt(e);
}

/// Select a nearby path by actual squared distance. Used only for an
/// entrance to an off-path building. Never use this to cross a gap in a walk.
pub fn access(m: *const Map, tile: i32, radius: u16) i32 {
    return nearby(m, tile, radius, null);
}

pub fn nearby(m: *const Map, tile: i32, radius: u16, region: ?i32) i32 {
    if (tile < 0 or tile >= m.n * m.n) return -1;
    const x = @mod(tile, m.n);
    const z = @divTrunc(tile, m.n);
    var best: i32 = -1;
    var threshold: i64 = @as(i64, radius) * radius;
    var cz = @max(0, z - radius);
    while (cz <= @min(m.n - 1, z + radius)) : (cz += 1) {
        var cx = @max(0, x - radius);
        while (cx <= @min(m.n - 1, x + radius)) : (cx += 1) {
            const d = (cx - x) * (cx - x) + (cz - z) * (cz - z);
            if (d > threshold or (best >= 0 and d == threshold) or !m.isStaffCell(cx, cz)) continue;
            if (region) |r| if (m.regionAt(cx, cz) != r) continue;
            threshold = d;
            best = @intCast(m.index(cx, cz));
        }
    }
    return best;
}

pub const Path = struct {
    cells: std.ArrayList(i32) = .empty,
    cursor: u32 = 0,

    pub fn deinit(self: *Path, a: Allocator) void {
        self.cells.deinit(a);
        self.* = .{};
    }
    pub fn finish(self: *Path) void {
        self.cells.clearRetainingCapacity();
        self.cursor = 0;
    }
    pub fn done(self: *const Path) bool {
        return self.cursor == self.cells.items.len;
    }
    pub fn set(self: *Path, a: Allocator, tiles: []const i32) !void {
        try self.cells.ensureTotalCapacity(a, tiles.len);
        self.finish();
        self.cells.appendSliceAssumeCapacity(tiles);
    }
    pub fn plan(self: *Path, a: Allocator, graph: *Graph, origin: i32, to: i32) !bool {
        graph.search(origin, .staff);
        const path = graph.path(to) orelse return false;
        try self.set(a, path);
        return true;
    }

    /// Consume speed * tick along the polyline. A turn never causes a
    /// diagonal shortcut through a wall or a speed boost.
    pub fn advance(self: *Path, m: *const Map, e: *Entity, speed: f64) bool {
        const x = e.x;
        const z = e.z;
        var left = speed * dt;
        while (!self.done() and left > 0) {
            const at = center(m, self.cells.items[self.cursor]);
            const dx = at.x - e.x;
            const dz = at.z - e.z;
            const distance = @sqrt(dx * dx + dz * dz);
            if (distance <= left) {
                e.x = at.x;
                e.y = at.y;
                e.z = at.z;
                left -= distance;
                self.cursor += 1;
            } else {
                e.x += dx * (left / distance);
                e.z += dz * (left / distance);
                e.y = m.groundY(e.x, e.z);
                left = 0;
            }
        }
        e.vx = (e.x - x) / dt;
        e.vz = (e.z - z) / dt;
        return self.done();
    }

    pub fn write(self: *const Path, w: *std.Io.Writer) !void {
        try w.writeInt(u32, @intCast(self.cells.items.len), .little);
        try w.writeInt(u32, self.cursor, .little);
        for (self.cells.items) |tile| try w.writeInt(i32, tile, .little);
    }

    pub fn read(a: Allocator, r: *std.Io.Reader, m: *const Map) !Path {
        const len = try r.takeInt(u32, .little);
        const at = try r.takeInt(u32, .little);
        const total = m.n * m.n;
        if (len > total * 4 or len > r.bufferedLen() / 4 or at > len) return error.InvalidStaffPath;
        var p: Path = .{ .cursor = at };
        errdefer p.deinit(a);
        try p.cells.resize(a, len);
        var last: i32 = -1;
        for (p.cells.items) |*tile| {
            tile.* = try r.takeInt(i32, .little);
            if (tile.* < 0 or tile.* >= total) return error.InvalidStaffPath;
            if (last >= 0 and (@abs(@mod(tile.*, m.n) - @mod(last, m.n)) > 1 or
                @abs(@divTrunc(tile.*, m.n) - @divTrunc(last, m.n)) > 1)) return error.InvalidStaffPath;
            last = tile.*;
        }
        return p;
    }
};

test "worker follows connected pavement through a turn at fixed speed and resumes mid-step" {
    const t = std.testing;
    defer park.world.shutdown();
    const m = &park.world.get().map;
    const n = 8;
    const blank: [n * n]u8 = @splat(0);
    const deck: [n * n]f32 = @splat(0);
    var h = park.storage.host.PackedFloat32Array.fromSlice(&@as([(n + 1) * (n + 1)]f32, @splat(1)));
    defer h.deinit();
    try t.expect(m.setHeights(&h, n, 2));
    try t.expect(m.setCells(n, &blank, &blank, &blank, &blank, &blank, &blank, &blank, &blank, &blank, &deck));
    for ([_]i64{ 9, 10, 11, 19, 27, 28, 42 }) |i| _ = m.setCell(i, park.map.PATH, 0, 0, 0, false);
    try t.expectEqual(9, access(m, 8, 1));
    try t.expectEqual(-1, access(m, 63, 1));
    var graph: Graph = .{};
    defer graph.deinit(t.allocator);
    try graph.ensure(t.allocator, m, 1);
    var p: Path = .{};
    defer p.deinit(t.allocator);
    try t.expect(!try p.plan(t.allocator, &graph, 9, 42));
    try t.expect(try p.plan(t.allocator, &graph, 9, 28));
    var actor: Entity = .{ .role = .cleaner };
    place(&actor, center(m, 9));
    for (0..21) |_| try t.expect(!p.advance(m, &actor, 1.7));
    try t.expectEqual(1, p.cursor);
    var storage: [128]u8 = undefined;
    var out = std.Io.Writer.fixed(&storage);
    try p.write(&out);
    var in = std.Io.Reader.fixed(out.buffered());
    var after = try Path.read(t.allocator, &in, m);
    defer after.deinit(t.allocator);
    var copy = actor;
    for (0..90) |_| {
        try t.expectEqual(p.advance(m, &actor, 1.7), after.advance(m, &copy, 1.7));
        try t.expectEqualDeep(actor, copy);
        try t.expect(actor.vx * actor.vx + actor.vz * actor.vz <= 1.7 * 1.7 + 1e-10);
    }
    try t.expectEqual(28, cell(m, &actor));
    try t.expect(p.done());
    std.mem.writeInt(i32, storage[12..16], 42, .little);
    in = std.Io.Reader.fixed(out.buffered());
    try t.expectError(error.InvalidStaffPath, Path.read(t.allocator, &in, m));
}
