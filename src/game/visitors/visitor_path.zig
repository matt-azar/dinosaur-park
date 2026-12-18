//! A single breadth-first walk gives a party the distance to every usable
//! door and the shortest path to whichever one it picks. Rebuild on edits.
//! Only the route handed to the native walker survives a checkpoint.
const std = @import("std");
const park = @import("park");
const g = park.guests;
const Map = park.map.Map;
const GuestBatch = @import("guests.zig").GuestBatch;
const Allocator = std.mem.Allocator;

pub const Mode = enum { guest, staff };

// One lookup per map cell. Only paved cells need search state. Index zero
// means no path. A path with no links can still be a valid starting point.
const Ref = packed struct(u32) { index: u31 = 0, guest: bool = false };
const Node = struct {
    seen: u32 = 0,
    previous: i32 = -1,
    steps: u32 = 0,
    links: u8 = 0, // low four guest, high four staff, in E W S N order
};

pub const Graph = struct {
    map: ?*const Map = null,
    version: u64 = 0,
    cells_rev: i64 = 0,
    fence_rev: i64 = 0,
    n: i32 = 0,
    refs: []Ref = &.{},
    nodes: []Node = &.{},
    queue: []i32 = &.{}, // also path scratch once the search finishes
    cells: park.storage.host.PackedInt64Array = .init(),
    cache: park.route.SearchCache = .{},
    serial: u32 = 0,
    origin: i32 = -1,
    mode: Mode = .guest,

    pub fn deinit(self: *Graph, a: Allocator) void {
        self.cache.deinit(a);
        a.free(self.refs);
        a.free(self.nodes);
        a.free(self.queue);
        self.cells.buffer.deinit(a);
        self.* = .{};
    }

    fn current(self: *const Graph, m: *const Map, version: u64) bool {
        return self.map == m and self.version == version and self.n == m.n and
            self.cells_rev == m.cells_rev and self.fence_rev == m.fence_rev;
    }

    /// An allocation failure leaves the existing graph intact. The map
    /// supplies both point types and both edge sets, including deck rules.
    pub fn ensure(self: *Graph, a: Allocator, m: *const Map, version: u64) !void {
        if (self.current(m, version)) return;
        if (m.n <= 0 or m.n > 1024) return error.InvalidMapDimensions;
        if (version > 1 << 53) return error.InvalidGraphVersion;
        const n: usize = @intCast(m.n);
        var next = Graph{
            .map = m,
            .version = version,
            .n = @intCast(n),
            .cells_rev = m.cells_rev,
            .fence_rev = m.fence_rev,
            .refs = try a.alloc(Ref, n * n),
        };
        errdefer next.deinit(a);
        @memset(next.refs, .{});
        var points = Points{ .refs = next.refs };
        m.graphPoints(&points, 0, n);
        next.nodes = try a.alloc(Node, points.count + 1);
        @memset(next.nodes, .{});
        next.queue = try a.alloc(i32, points.count);
        // The kernel reads the packed array and copies the points into
        // its own resident route. Keep this conversion buffer on the graph.
        try next.cells.buffer.ensureTotalCapacityPrecise(a, points.count);
        m.graphLinks(&next, 0, n);
        next.cache = .init(a, next.nodes.len);
        self.deinit(a);
        self.* = next;
    }

    const Points = struct {
        refs: []Ref,
        count: usize = 0,

        pub fn staffPoint(p: *Points, i: usize, _: usize, _: usize) void {
            p.count += 1;
            p.refs[i].index = @intCast(p.count);
        }

        pub fn visitorPoint(p: *Points, i: usize, _: usize, _: usize) void {
            p.refs[i].guest = true;
        }
    };

    fn edge(self: *Graph, a: usize, b: usize, first: u8) void {
        const east = b == a + 1;
        const bit = if (east) first else first << 2;
        self.nodes[self.refs[a].index].links |= bit;
        self.nodes[self.refs[b].index].links |= bit << 1;
    }

    pub fn staffLink(self: *Graph, a: usize, b: usize) void {
        self.edge(a, b, 0x10);
    }

    pub fn visitorLink(self: *Graph, a: usize, b: usize) void {
        self.edge(a, b, 1);
    }

    pub fn accepts(self: *const Graph, cell: i32, mode: Mode) bool {
        if (cell < 0 or cell >= self.refs.len) return false;
        const ref = self.refs[@intCast(cell)];
        return if (mode == .guest) ref.guest else ref.index != 0;
    }

    /// O(1) on a hit, otherwise O(size of the connected component + row). No per-search grid clear or
    /// allocation. Deterministic tie order also applies after a save/load.
    pub fn search(self: *Graph, start: i32, mode: Mode) void {
        if (self.origin == start and self.mode == mode) return;
        self.origin = -1;
        if (!self.accepts(start, mode)) return;
        self.origin = start;
        self.mode = mode;
        if (self.cache.select(if (mode == .guest) self.refs[@intCast(start)].index else 0)) return;
        self.serial +%= 1;
        if (self.serial == 0) {
            for (self.nodes) |*v| v.seen = 0;
            self.serial = 1;
        }
        const first = &self.nodes[self.refs[@intCast(start)].index];
        first.seen = self.serial;
        first.steps = 0;
        first.previous = -1;
        self.queue[0] = start;
        var head: usize = 0;
        var tail: usize = 1;
        const shift: u3 = if (mode == .guest) 0 else 4;
        while (head < tail) : (head += 1) {
            const cell = self.queue[head];
            const here = self.nodes[self.refs[@intCast(cell)].index];
            const edges = here.links >> shift;
            inline for ([_]i32{ 1, -1, self.n, -self.n }, 0..) |delta, i| {
                if (edges & (1 << i) != 0) {
                    const to = cell + delta;
                    const index = self.refs[@intCast(to)].index;
                    const v = &self.nodes[index];
                    if (v.seen != self.serial) {
                        v.seen = self.serial;
                        v.previous = cell;
                        v.steps = here.steps + 1;
                        self.cache.discover(index, v.steps, i);
                        self.queue[tail] = to;
                        tail += 1;
                    }
                }
            }
        }
    }

    pub fn distance(self: *const Graph, target: i32) ?u32 {
        if (self.origin < 0 or target < 0 or target >= self.refs.len) return null;
        const index = self.refs[@intCast(target)].index;
        if (self.cache.active.len != 0) return self.cache.distance(index);
        const v = self.nodes[index];
        return if (v.seen == self.serial) v.steps else null;
    }

    /// Find a reachable approach to a door or job off the path network.
    /// Prefer the nearest spot, then the shorter walk, then map order.
    pub fn nearest(self: *const Graph, target: i32, radius: u16) ?i32 {
        if (self.origin < 0 or target < 0 or target >= self.refs.len) return null;
        const n: usize = @intCast(self.n);
        const x = @as(usize, @intCast(target)) % n;
        const z = @as(usize, @intCast(target)) / n;
        var best: ?i32 = null;
        var range: u32 = @as(u32, radius) * radius;
        var steps: u32 = std.math.maxInt(u32);
        for (z -| radius..@min(n, z + radius + 1)) |row| {
            for (x -| radius..@min(n, x + radius + 1)) |col| {
                const cell: i32 = @intCast(row * n + col);
                const d = self.distance(cell) orelse continue;
                const dx: u32 = @intCast(@max(x, col) - @min(x, col));
                const dz: u32 = @intCast(@max(z, row) - @min(z, row));
                const sq = dx * dx + dz * dz;
                if (sq > range or (sq == range and d >= steps)) continue;
                range = sq;
                steps = d;
                best = cell;
            }
        }
        return best;
    }

    /// In travel order excluding the start. Borrowed until next path,
    /// walk, search or graph rebuild. Empty is a successful same-cell trip.
    pub fn path(self: *Graph, target: i32) ?[]const i32 {
        const count = self.distance(target) orelse return null;
        var i = count;
        var at = target;
        while (i > 0) {
            i -= 1;
            self.queue[i] = at;
            const index = self.refs[@intCast(at)].index;
            at = if (self.cache.active.len != 0) self.cache.previous(index, at, self.n) else self.nodes[index].previous;
        }
        return self.queue[0..count];
    }

    /// Replace a leader's route only when the last guest search applies to
    /// the current map and position. Preserve the guest's lateral offset.
    /// The kernel reports ARRIVED on its next step for an empty route.
    pub fn walk(self: *Graph, batch: *GuestBatch, id: usize, target: i32) bool {
        const m = &park.world.get().map;
        const k = &batch.kernel;
        if (self.mode != .guest or self.origin < 0 or !self.current(m, self.version) or
            batch.version != @as(f64, @floatFromInt(self.version)) or !k.table.isLive(id)) return false;
        const r = k.d[id * g.ROW ..][0..g.ROW];
        const forbidden = g.DEAD | g.DOWN | g.FROZEN | g.BUS_WALK | g.HIDDEN;
        if (g.int(r[g.FLAGS]) & (g.IN_PARK | forbidden) != g.IN_PARK or
            r[g.LEADER] >= 0 or r[g.STANDBY] >= 0 or r[g.SPEED] <= 0) return false;
        const c = g.pathCell(r, m);
        if (!m.inBounds(c.x, c.z) or m.index(c.x, c.z) != self.origin) return false;
        const route = self.path(target) orelse return false;
        self.cells.buffer.items.len = route.len;
        for (self.cells.itemsMut(), route) |*dst, v| dst.* = v;
        const cell = m.cellSize();
        const dx = r[g.SX] - (@as(f64, @floatFromInt(c.x)) + 0.5) * cell;
        const dz = r[g.SZ] - (@as(f64, @floatFromInt(c.z)) + 0.5) * cell;
        const margin = cell * 0.3;
        const guest: i64 = @intCast(id);
        k.setRouteCells(guest, &self.cells, m.n, cell, std.math.clamp(dx, -margin, margin), std.math.clamp(dz, -margin, margin));
        k.setOpening(guest, 0);
        r[g.STATE] = g.S_WALK;
        r[g.WAIT] = 0;
        r[g.ROUTE_VER] = batch.version;
        return true;
    }
};

const t = std.testing;
const width = 70;
const dt = @import("../../integration/clock.zig").TICK;

fn fixture() !*Map {
    const m = &park.world.get().map;
    const empty: [width * width]u8 = @splat(0);
    const deck: [width * width]f32 = @splat(0);
    var heights = park.storage.host.PackedFloat32Array.fromSlice(&@as([(width + 1) * (width + 1)]f32, @splat(1)));
    defer heights.deinit();
    try t.expect(m.setHeights(&heights, width, 2));
    try t.expect(m.setCells(width, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
    return m;
}

fn pave(m: *Map, cell: usize) void {
    _ = m.setCell(@intCast(cell), park.map.PATH, 0, 0, 0, false);
}

test "multi-target search follows a winding path beyond the former local window" {
    defer park.world.shutdown();
    const m = try fixture();
    var graph: Graph = .{};
    defer graph.deinit(t.allocator);
    try graph.ensure(t.allocator, m, 1);
    try t.expect(!graph.accepts(0, .guest));
    const half = width / 2;
    for (0..half) |z| {
        for (0..width) |x| pave(m, z * 2 * width + x);
        if (z + 1 < half) pave(m, (2 * z + 1) * width + if (z % 2 == 0) @as(usize, width - 1) else 0);
    }
    const end = (width - 1) * width - 1;
    try graph.ensure(t.allocator, m, 2);
    graph.search(0, .guest);
    try t.expectEqual(half * width + half - 2, graph.distance(end).?);
    try t.expectEqual(0, graph.path(0).?.len);
    try t.expectEqualSlices(i32, &.{ 1, 2, 3 }, graph.path(3).?);
    const cells = graph.path(end).?;
    try t.expectEqual(half * width + half - 2, cells.len);
    try t.expectEqual(end, cells[cells.len - 1]);
    for (cells[1..], cells[0 .. cells.len - 1]) |here, prev| {
        const delta = @abs(here - prev);
        try t.expect(delta == 1 or delta == width);
        if (delta == 1) try t.expectEqual(@divTrunc(prev, width), @divTrunc(here, width));
    }
    try t.expectEqual(null, graph.distance(-1));
    try t.expectEqual(null, graph.distance(width * width));
    try t.expectEqual(null, graph.distance(width));
    try t.expectEqual(null, graph.nearest(width, 0));
    try t.expectEqual(0, graph.nearest(width, 1).?);
    try t.expectEqual(end, graph.nearest(width * width - 1, 1).?);
    // Repeat from the same origin after the queue was used as path scratch.
    graph.search(0, .guest);
    try t.expectEqualSlices(i32, &.{ 1, 2, 3 }, graph.path(3).?);
    graph.search(end, .staff);
    try t.expectEqual(half * width + half - 2, graph.distance(0).?);
    graph.search(-1, .staff);
    try t.expectEqual(null, graph.path(end));
}

test "guest cache reproduces every path and tie across staff searches and edits" {
    defer park.world.shutdown();
    const m = try fixture();
    for (0..12) |z| for (0..12) |x| {
        if (x != 6) pave(m, z * width + x);
    };
    var cached: Graph = .{};
    defer cached.deinit(t.allocator);
    var reference: Graph = .{};
    defer reference.deinit(t.allocator);
    try cached.ensure(t.allocator, m, 7);
    try reference.ensure(t.allocator, m, 7);
    reference.cache.deinit(t.allocator);
    const start = 4 * width + 3;
    cached.search(start, .guest);
    cached.search(0, .guest);
    cached.search(start, .staff);
    const serial = cached.serial;
    cached.search(start, .guest);
    try t.expectEqual(serial, cached.serial);
    reference.search(start, .guest);
    for (0..12 * width) |cell| {
        const at: i32 = @intCast(cell);
        try t.expectEqual(reference.distance(at), cached.distance(at));
        try t.expectEqual(reference.nearest(at, 3), cached.nearest(at, 3));
        if (reference.path(at)) |expected| {
            try t.expectEqualSlices(i32, expected, cached.path(at).?);
        } else try t.expectEqual(null, cached.path(at));
    }
    try t.expectEqual(null, cached.distance(start + 4));
    pave(m, start + 3);
    try cached.ensure(t.allocator, m, 7);
    cached.search(start, .guest);
    try t.expectEqual(4, cached.distance(start + 4).?);
    try t.expect(m.setEdge(1, 4 * (width + 1) + 6, park.map.FENCE_BASIC));
    try cached.ensure(t.allocator, m, 7);
    cached.search(start, .guest);
    try t.expectEqual(null, cached.distance(start + 4));
}

test "bollards separate guest and staff reach while both respect barriers and bridge ends" {
    defer park.world.shutdown();
    const m = try fixture();
    var graph: Graph = .{};
    defer graph.deinit(t.allocator);
    const row = 2 * width;
    for (0..6) |x| pave(m, row + x);
    _ = m.setCell(row + 1, park.map.PATH | park.map.BOLLARD, 0, 0, 0, false);
    _ = m.setCell(row + 3, park.map.PATH | park.map.WATER, park.map.BRIDGE_FOOT, 0, 3, false);
    pave(m, width + 3);
    try t.expect(m.setEdge(1, 2 * (width + 1) + 5, park.map.FENCE_BASIC));
    try graph.ensure(t.allocator, m, 9);
    graph.search(row, .guest);
    try t.expectEqual(null, graph.distance(row + 1));
    try t.expectEqual(null, graph.distance(row + 3));
    graph.search(row, .staff);
    try t.expectEqual(4, graph.distance(row + 4).?);
    try t.expectEqual(null, graph.distance(row + 5));
    try t.expectEqual(null, graph.distance(width + 3));
    graph.search(row + 1, .guest);
    try t.expectEqual(null, graph.distance(row + 1));
    graph.search(width + 3, .guest);
    try t.expectEqual(0, graph.distance(width + 3).?);
    try t.expectEqual(null, graph.distance(row + 3));
    pave(m, row + 1);
    try graph.ensure(t.allocator, m, 9);
    try t.expectEqual(null, graph.distance(width + 3));
    graph.search(row, .guest);
    try t.expectEqual(4, graph.distance(row + 4).?);
    try t.expect(m.setEdge(1, 2 * (width + 1) + 5, park.map.FENCE_NONE));
    try graph.ensure(t.allocator, m, 10);
    graph.search(row, .guest);
    try t.expectEqual(5, graph.distance(row + 5).?);
    graph.serial = std.math.maxInt(u32);
    graph.search(row + 5, .staff);
    try t.expectEqual(5, graph.distance(row).?);
    try t.expectEqual(null, graph.distance(width + 3));
}

test "native walker preserves offsets and an interrupted or same-cell visit arrives once stepped" {
    defer park.world.shutdown();
    const m = try fixture();
    var graph: Graph = .{};
    defer graph.deinit(t.allocator);
    for (0..width) |x| pave(m, x);
    try graph.ensure(t.allocator, m, 4);
    var batch = try GuestBatch.empty(4);
    defer batch.deinit();
    const k = &batch.kernel;
    const id = k.add();
    k.setFlag(id, g.IN_PARK, 1);
    k.setOpening(id, 1);
    k.setF(id, g.WAIT, 17);
    k.place(id, &.{ .x = 1.25, .y = 1, .z = 1.25 });
    graph.search(0, .staff);
    try t.expect(!graph.walk(&batch, 0, 4));
    graph.search(0, .guest);
    try t.expect(graph.walk(&batch, 0, width - 1));
    try t.expect(!k.crowd[0].opening);
    try t.expectEqual(width - 1, k.routes[0].left());
    try t.expectEqual(0, k.getF(id, g.WAIT));
    try t.expectEqualSlices(f32, &.{ 3.25, 1.25, 5.25, 1.25 }, k.routes[0].pts[0..4]);
    for (0..24) |_| try t.expectEqual(0, k.stepOne(id, dt, batch.version));
    const x = k.getF(id, g.SX);
    try t.expect(x > 3.25 and x < 4);
    try t.expect(!graph.walk(&batch, 0, 3)); // stale origin
    graph.search(1, .guest);
    try t.expect(graph.walk(&batch, 0, 4));
    try t.expectEqual(x, k.getF(id, g.SX));
    try t.expectEqual(3, k.routes[0].left());
    try t.expect(!graph.walk(&batch, 0, width + 2));
    try t.expectEqual(3, k.routes[0].left());
    try t.expect(graph.walk(&batch, 0, 1));
    try t.expectEqual(0, k.routes[0].left());
    try t.expectEqual(g.ARRIVED, k.stepOne(id, dt, batch.version));
    try t.expect(graph.walk(&batch, 0, 5));
    batch.version += 1;
    try t.expectEqual(g.REROUTE, k.stepOne(id, dt, batch.version));
    try t.expect(!graph.walk(&batch, 0, 5));
    try graph.ensure(t.allocator, m, 5);
    graph.search(1, .guest);
    try t.expect(graph.walk(&batch, 0, 5));
    _ = m.setCell(3, park.map.PATH | park.map.BOLLARD, 0, 0, 0, false);
    try t.expect(!graph.walk(&batch, 0, 5));
    try graph.ensure(t.allocator, m, 6);
    graph.search(1, .guest);
    batch.version = 6;
    try t.expect(!graph.walk(&batch, 0, 5));
    k.remove(id);
    try t.expect(!graph.walk(&batch, 0, 1));
}

fn allocateGraph(a: Allocator, m: *Map) !void {
    var graph: Graph = .{};
    defer graph.deinit(a);
    try graph.ensure(a, m, 1);
    graph.search(0, .guest);
    graph.ensure(a, m, 2) catch |err| {
        try t.expectEqual(1, graph.version);
        try t.expectEqual(1, graph.distance(1).?);
        return err;
    };
    try t.expectEqual(2, graph.version);
    try t.expectEqual(null, graph.distance(1));
}

test "a failed graph rebuild preserves the previous search and releases all scratch" {
    defer park.world.shutdown();
    const m = try fixture();
    pave(m, 0);
    pave(m, 1);
    try t.checkAllAllocationFailures(t.allocator, allocateGraph, .{m});
}

test "a saved walk crosses the entire park and arrives without the search graph" {
    defer park.world.shutdown();
    const m = try fixture();
    for (0..width) |x| pave(m, x);
    for (1..width) |z| pave(m, (z + 1) * width - 1);
    var batch = try GuestBatch.empty(12);
    defer batch.deinit();
    const id = batch.kernel.add();
    batch.kernel.setFlag(id, g.IN_PARK, 1);
    batch.kernel.place(id, &.{ .x = 1, .y = 1, .z = 1 });
    {
        var graph: Graph = .{};
        defer graph.deinit(t.allocator);
        try graph.ensure(t.allocator, m, 12);
        graph.search(0, .guest);
        try t.expect(graph.walk(&batch, 0, width * width - 1));
        try t.expectEqual(2 * (width - 1), batch.kernel.routes[0].left());
    }
    for (0..200) |_| batch.step(dt);
    var state = std.Io.Writer.Allocating.init(t.allocator);
    defer state.deinit();
    try batch.writeState(&state.writer);
    var resumed = try GuestBatch.restore(state.written());
    defer resumed.deinit();
    for (0..4000) |_| {
        const code = batch.kernel.stepOne(id, dt, batch.version);
        try t.expectEqual(code, resumed.kernel.stepOne(id, dt, resumed.version));
        try t.expectEqual(batch.kernel.getF(id, g.SX), resumed.kernel.getF(id, g.SX));
        try t.expectEqual(batch.kernel.getF(id, g.SZ), resumed.kernel.getF(id, g.SZ));
        if (code == g.ARRIVED) break;
    } else return error.MissedArrival;
    try t.expectEqual(2 * width - 1, resumed.kernel.getF(id, g.SX));
    try t.expectEqual(2 * width - 1, resumed.kernel.getF(id, g.SZ));
}
