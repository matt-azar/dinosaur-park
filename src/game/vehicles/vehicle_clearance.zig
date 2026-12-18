//! Vehicle A* safety checks. All cached results belong to one solve, a
//! single vehicle profile and a fixed map. The driver still checks its
//! actual rounded trajectory against current obstacles each tick.
const std = @import("std");
const park = @import("park");
const entities = @import("../simulation/entities.zig");
const Map = park.map.Map;
const Point = park.map.Point;
const Shape = park.map.Shape;
const Fences = park.map.Fences;
const pi: f64 = std.math.pi;
const margin = park.map.FENCE_HALF_HIGH + 1.0e-6;

pub const start_dir = 8;
pub const headings = [8]f64{ pi / 2, -pi / 2, 0, pi, pi / 4, -pi / 4, pi * 3 / 4, -pi * 3 / 4 };
pub const prohibited = std.math.maxInt(u8);

/// Keep the old turn limits and penalties. The origin has no turn cost.
pub const turns = blk: {
    @setEvalBranchQuota(10000);
    var costs: [start_dir + 1][8]u8 = @splat(@splat(0));
    for (headings, 0..) |from, prev| {
        for (headings, 0..) |to, dir| {
            if (prev == dir) continue;
            const magnitude = @abs(park.map.wrapPi(from - to));
            costs[prev][dir] = if (magnitude > pi * 0.55) prohibited else if (magnitude > pi / 3) 22 else 10;
        }
    }
    break :blk costs;
};

// Packed by Map.gatherFences. Each segment is one cell long. Keep
// building walls, high fences and basic fences distinct in the cache.
const Segment = struct {
    x: f64,
    z: f64,
    end_x: f64,
    end_z: f64,

    fn decode(edge: u32, cell: f64) Segment {
        const x = @as(f64, @floatFromInt(edge & 0xfff)) * cell;
        const z = @as(f64, @floatFromInt((edge >> 12) & 0xfff)) * cell;
        const vertical = (edge >> 24) & 1 != 0;
        return .{ .x = x, .z = z, .end_x = if (vertical) x else x + cell, .end_z = if (vertical) z + cell else z };
    }

    fn distanceSquared(self: Segment, p: Point) f64 {
        const dx = std.math.clamp(p.x, self.x, self.end_x) - p.x;
        const dz = std.math.clamp(p.z, self.z, self.end_z) - p.z;
        return dx * dx + dz * dz;
    }
};

/// For a turn, the body rotates in place. On the standard two-meter grid
/// its center and every edge endpoint have exact integer coordinates.
/// Translating both together leaves every kernel depth sample unchanged.
/// Cache the 64 possible heading pairs per relative edge. Farther edges
/// and other grid sizes still use the same sweep without caching.
pub const Turns = struct {
    const Contact = struct { tested: u64 = 0, blocked: u64 = 0 };
    const radius = 4;
    const side = 2 * radius + 1;
    contacts: [3 * 2 * side * side]Contact = @splat(.{}),

    fn lookup(self: *Turns, edge: u32, cell: f64, seg: Segment, p: Point) ?*Contact {
        if (cell != 2) return null;
        const col = (seg.x - p.x + 1) * 0.5;
        const row = (seg.z - p.z + 1) * 0.5;
        if (@abs(col) > radius or @abs(row) > radius) return null;
        const kind: usize = if (edge & (1 << 26) != 0) 2 else if (edge & (1 << 25) != 0) 1 else 0;
        const direction: usize = (edge >> 24) & 1;
        const x: usize = @intFromFloat(col + radius);
        const z: usize = @intFromFloat(row + radius);
        return &self.contacts[((kind * 2 + direction) * side + z) * side + x];
    }

    fn allows(self: *Turns, m: *const Map, near: []const u32, p: Point, prev: u8, dir: u8, shape: Shape) bool {
        var turning = shape;
        turning.round = 0.8;
        const reach = turning.reach() + margin;
        const bit = @as(u64, 1) << @intCast(prev * 8 + dir);
        for (near) |edge| {
            const seg = Segment.decode(edge, m.cellSize());
            if (seg.distanceSquared(p) > reach * reach) continue;
            var temporary: Contact = .{};
            const contact = self.lookup(edge, m.cellSize(), seg, p) orelse &temporary;
            if (contact.tested & bit == 0) {
                // The old turn rejects any initial penetration. Therefore
                // every accepted turn starts at the same zero depth limit,
                // and checking each wall equals checking their maximum.
                var f = Fences{ .n = 1 };
                f.edges[0] = edge;
                contact.tested |= bit;
                if (m.depthAmong(&f, p.x, p.z, @sin(headings[prev]), @cos(headings[prev]), &.{turning}) > 0 or
                    m.sweepAmong(&f, p.x, p.z, headings[prev], p.x, p.z, headings[dir], &.{turning}, null) < 1)
                    contact.blocked |= bit;
            }
            if (contact.blocked & bit != 0) return false;
        }
        return true;
    }
};

/// A* can visit one tile from eight directions. The outgoing lane costs
/// and straight runs are independent of the arrival heading. Store the
/// nearby walls once in a shared list, indexed by offset across growth.
pub const Edges = struct {
    cost: [8]u8 = @splat(0),
    first: usize = 0,
    count: usize = 0,
    near_turn: bool = false,
    tested: u8 = 0,
    blocked: u8 = 0,

    pub fn gather(self: *Edges, a: std.mem.Allocator, m: *const Map, p: Point, role: entities.Role, shape: Shape, walls: *std.ArrayList(u32), origin: bool) !void {
        var f = Fences{};
        const obstacles = park.map.BODY_WALLS | if (role == .bus) park.map.BODY_ALL else park.map.BODY_GATES;
        const c = m.cellSize();
        m.gatherFences(p.x, p.z, p.x, p.z, shape.reach() + c * 2.2, obstacles, &f);
        if (f.full) {
            self.blocked = 0xff;
            return;
        }
        self.first = walls.items.len;
        var turning = shape;
        turning.round = 0.8;
        const turn = turning.reach() + margin;
        // A centered move travels at most one diagonal. The first
        // segment starts at the actual vehicle and may be longer.
        const run = c * @as(f64, if (origin) 2.2 else std.math.sqrt2);
        const reach = @max(turn, shape.reach() + margin + run);
        for (f.edges[0..f.n]) |edge| {
            const d2 = Segment.decode(edge, c).distanceSquared(p);
            if (d2 > reach * reach) continue;
            if (d2 <= turn * turn) self.near_turn = true;
            try walls.append(a, edge);
        }
        self.count = walls.items.len - self.first;
    }

    pub fn clear(self: *Edges, m: *const Map, memo: *Turns, walls: []const u32, p: Point, q: Point, prev: u8, dir: u8, shape: Shape) bool {
        const bit = @as(u8, 1) << @intCast(dir);
        if (self.blocked & bit != 0) return false;
        if (self.count == 0) return true;
        const near = walls[self.first..][0..self.count];
        if (prev != start_dir and prev != dir and self.near_turn and !memo.allows(m, near, p, prev, dir, shape)) return false;
        if (self.tested & bit == 0) {
            self.tested |= bit;
            if (!straight(m, near, p, q, prev == start_dir, headings[dir], shape)) {
                self.blocked |= bit;
                return false;
            }
        }
        return true;
    }
};

// Vehicle profiles use a rigid rectangle centered on the driver. Skip
// only walls strictly outside its entire translation, including thickness.
fn straight(m: *const Map, near: []const u32, p: Point, q: Point, initial: bool, yaw: f64, shape: Shape) bool {
    const fx = @sin(yaw);
    const fz = @cos(yaw);
    const extent = @max(shape.front, shape.back);
    const rx = @abs(fx) * extent + @abs(fz) * shape.half + margin;
    const rz = @abs(fz) * extent + @abs(fx) * shape.half + margin;
    var local = Fences{};
    for (near) |edge| {
        const seg = Segment.decode(edge, m.cellSize());
        if (seg.x > @max(p.x, q.x) + rx or seg.end_x < @min(p.x, q.x) - rx or seg.z > @max(p.z, q.z) + rz or seg.end_z < @min(p.z, q.z) - rz) continue;
        local.edges[local.n] = edge;
        local.n += 1;
    }
    if (local.n == 0) return true;
    if (initial and m.depthAmong(&local, p.x, p.z, fx, fz, &.{shape}) > 0) return false;
    return m.sweepAmong(&local, p.x, p.z, yaw, q.x, q.z, yaw, &.{shape}, null) >= 1;
}

// Evaluate the unsplit kernel search as an oracle. Keep separate from
// the cached tests so a rejected edge cannot hide a blocked turn.
fn fullSweep(m: *const Map, f: *const Fences, p: Point, q: Point, prev: u8, dir: u8, shape: Shape) bool {
    if (f.full) return false;
    if (f.n == 0) return true;
    const yaw = headings[dir];
    if (prev == start_dir) {
        if (m.depthAmong(f, p.x, p.z, @sin(yaw), @cos(yaw), &.{shape}) > 0) return false;
    } else if (prev != dir) {
        var turning = shape;
        turning.round = 0.8;
        if (m.depthAmong(f, p.x, p.z, @sin(headings[prev]), @cos(headings[prev]), &.{turning}) > 0 or
            m.sweepAmong(f, p.x, p.z, headings[prev], p.x, p.z, yaw, &.{turning}, null) < 1) return false;
    }
    return m.sweepAmong(f, p.x, p.z, yaw, q.x, q.z, yaw, &.{shape}, null) >= 1;
}

test "vehicle clearance matches the uncached turn and run at walls, gates and an off-center start" {
    const t = std.testing;
    const motion = @import("vehicle_motion.zig");
    const n = 20;
    defer park.world.shutdown();
    const m = &park.world.get().map;
    const blank: [n * n]u8 = @splat(0);
    const deck: [n * n]f32 = @splat(0);
    var built = blank;
    for (4..16) |z| {
        built[z * n + 6] = 1;
        if (z >= 8 and z <= 12) built[z * n + 14] = 1;
    }
    var heights = park.storage.host.PackedFloat32Array.fromSlice(&@as([(n + 1) * (n + 1)]f32, @splat(1)));
    defer heights.deinit();
    for ([_]f64{ 2, 1.75 }) |cell| {
        try t.expect(m.setHeights(&heights, n, cell));
        try t.expect(m.setCells(n, &blank, &blank, &blank, &blank, &blank, &blank, &blank, &blank, &built, &deck));
        for (7..14) |i| {
            _ = m.setEdge(0, @intCast(9 * n + i), park.map.FENCE_BASIC);
            _ = m.setEdge(1, @intCast(i * (n + 1) + 11), park.map.FENCE_HIGH);
        }
        m.setGates(&.{ 9 | (9 << 12), 11 | (11 << 12) | (1 << 24) });
        for ([_]entities.Role{ .maintenance, .bus, .medic, .ranger }) |role| {
            const shape = motion.body(role);
            try t.expect(shape.pivot == 0 and shape.round == 0 and shape.angle == 0);
            const obstacles = park.map.BODY_WALLS | if (role == .bus) park.map.BODY_ALL else park.map.BODY_GATES;
            var memo = Turns{};
            var walls: std.ArrayList(u32) = .empty;
            defer walls.deinit(t.allocator);
            var accepted: usize = 0;
            var denied: usize = 0;
            for (0..36) |point| {
                const x: i64 = @intCast(5 + point % 6 * 2);
                const z: i64 = @intCast(5 + point / 6 * 2);
                for ([_]bool{ false, true }) |origin| {
                    var p = m.cellCenter(x, z);
                    if (origin) {
                        p.x += cell * 0.49;
                        p.z -= cell * 0.49;
                    }
                    var near: Fences = .{};
                    m.gatherFences(p.x, p.z, p.x, p.z, shape.reach() + cell * 2.2, obstacles, &near);
                    var edges = Edges{};
                    try edges.gather(t.allocator, m, p, role, shape, &walls, origin);
                    for (0..start_dir + 1) |previous| {
                        if ((previous == start_dir) != origin) continue;
                        const prev: u8 = @intCast(previous);
                        for (0..8) |k| {
                            const dir: u8 = @intCast(k);
                            const angle = if (origin) 0 else @abs(park.map.wrapPi(headings[prev] - headings[dir]));
                            const cost: u8 = if (origin or prev == dir) 0 else if (angle > pi * 0.55) prohibited else if (angle > pi / 3) 22 else 10;
                            try t.expectEqual(cost, turns[prev][dir]);
                            if (cost == prohibited) continue;
                            const q = m.cellCenter(x + park.route.STEP_X[k], z + park.route.STEP_Z[k]);
                            const answer = fullSweep(m, &near, p, q, prev, dir, shape);
                            try t.expectEqual(answer, edges.clear(m, &memo, walls.items, p, q, prev, dir, shape));
                            if (answer) accepted += 1 else denied += 1;
                        }
                    }
                }
            }
            try t.expect(accepted > 0 and denied > 0);
        }
    }
}
