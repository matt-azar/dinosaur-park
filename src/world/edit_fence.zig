//! Fences run along cell edges. Horizontal and vertical planes have different
//! strides, but both use the same sorted gate IDs in MAP1.
const std = @import("std");
const map = @import("park").map;
const Grid = @import("world_grid.zig").Grid;
pub const Axis = enum { x, z };
pub const Tool = enum { fence, high_fence, gate, open_gate, close_gate, ungate, remove_fence };

// ParkMap.FENCE_TYPES and Gates.WIDE.
pub const health = [_]f32{ 400, 2400 };
pub const gate_width = 2;

pub const Edge = struct {
    axis: Axis,
    x: usize,
    z: usize,

    pub fn id(e: Edge) i64 {
        return @intCast(e.x | e.z << 12 | @as(usize, @intFromBool(e.axis == .z)) << 24);
    }

    pub fn decode(key: i64) Edge {
        return .{ .axis = if (key >> 24 == 0) .x else .z, .x = @intCast(key & 0xfff), .z = @intCast((key >> 12) & 0xfff) };
    }

    fn along(e: Edge, offset: usize) Edge {
        return if (e.axis == .x) .{ .x = e.x + offset, .z = e.z, .axis = .x } else .{ .x = e.x, .z = e.z + offset, .axis = .z };
    }

    pub fn index(e: Edge, n: usize) usize {
        return e.z * (n + @as(usize, @intFromBool(e.axis == .z))) + e.x;
    }

    pub fn hp(e: Edge, g: *const Grid) *f32 {
        return &(if (e.axis == .x) g.hp_h else g.hp_v)[e.index(g.h.n)];
    }

    pub fn kind(e: Edge, g: *const Grid) *u8 {
        return &(if (e.axis == .x) g.kind_h else g.kind_v)[e.index(g.h.n)];
    }

    // Omit the outside neighbor on the four map borders.
    pub fn cells(e: Edge, n: usize) [2]?usize {
        const line = if (e.axis == .x) e.z else e.x;
        const i = e.z * n + e.x;
        const stride = if (e.axis == .x) n else 1;
        return .{ if (line > 0) i - stride else null, if (line < n) i else null };
    }

    fn automatic(e: Edge, g: *const Grid) bool {
        const sides = e.cells(g.h.n);
        const a = sides[0] orelse return false;
        const b = sides[1] orelse return false;
        return g.road[a] & g.road[b] != 0 or g.track[a] & g.track[b] != 0;
    }

    fn gate(e: Edge, g: *const Grid) bool {
        return contains(g.hand, e.id()) or e.automatic(g);
    }

    fn check(e: Edge, g: anytype, manual: bool) !void {
        const sides = e.cells(g.h.n);
        var deck: u8 = 0;
        for (sides) |side| {
            if (side) |i| {
                if (manual and (g.built[i] != 0 or g.water[i] != 0 or g.bridge[i] != 0)) return error.BlockedGate;
                if (g.bridge[i] != 0) {
                    if (deck != 0) return error.FenceOnBridge;
                    deck = g.bridge[i];
                }
            } else if (manual) return error.BlockedGate;
        }
        if (deck != 0) {
            // An automatic gate may cross the end of a drivable bridge,
            // where the tour track or road runs on to its bank.
            const way = switch (deck & 3) {
                map.BRIDGE_ROAD => g.road,
                map.BRIDGE_TRACK => g.track,
                else => return error.FenceOnBridge,
            };
            if ((deck & map.BRIDGE_ALONG_Z != 0) != (e.axis == .x)) return error.FenceOnBridge;
            for (sides) |side| if (way[side orelse return error.FenceOnBridge] == 0) return error.FenceOnBridge;
        }
        const a = sides[0] orelse return;
        const b = sides[1] orelse return;
        if (g.built[a] != 0 and g.built[b] != 0) return error.FenceThroughBuilding;
        // ParkMap permits a fence across a paved path. Navigation uses
        // the standing edge to sever the link, leaving both path tiles intact.
    }
};

/// A quote for a collapsed edge uses the same constraints as rebuilding
/// it with the brush. Borrow the already validated MAP1 planes so opening
/// the Manager does not allocate an editable copy of the entire island.
pub const Site = struct {
    const Header = @import("world.zig").Header;
    h: Header,
    water: []const u8,
    path: []const u8,
    road: []const u8,
    track: []const u8,
    bridge: []const u8,
    built: []const u8,
    manual: []const u8,

    pub fn read(bytes: []const u8) Site {
        var r = std.Io.Reader.fixed(bytes);
        const h = r.takeStruct(Header, .little) catch unreachable;
        const n = h.n * h.n;
        return .{
            .h = h,
            .water = bytes[h.offset(.water)..][0..n],
            .path = bytes[h.offset(.path)..][0..n],
            .road = bytes[h.offset(.road)..][0..n],
            .track = bytes[h.offset(.track)..][0..n],
            .bridge = bytes[h.offset(.bridge)..][0..n],
            .built = bytes[h.offset(.built)..][0..n],
            .manual = bytes[h.offset(null)..][0 .. @sizeOf(i64) * h.hand],
        };
    }

    fn hand(self: *const Site, id: i64) bool {
        var lo: usize = 0;
        var hi: usize = self.h.hand;
        while (lo < hi) {
            const at = lo + (hi - lo) / 2;
            const key = std.mem.readInt(i64, self.manual[8 * at ..][0..8], .little);
            if (key == id) return true;
            if (key < id) lo = at + 1 else hi = at;
        }
        return false;
    }

    pub fn check(self: *const Site, edge: Edge) !void {
        try edge.check(self, self.hand(edge.id()));
    }

    pub fn repairable(self: *const Site, edge: Edge) bool {
        self.check(edge) catch return false;
        return true;
    }
};

fn compare(a: i64, b: i64) std.math.Order {
    return std.math.order(a, b);
}

fn contains(keys: []const i64, key: i64) bool {
    return std.sort.binarySearch(i64, keys, key, compare) != null;
}

/// Validate the four edges around an edited cell after laying pavement.
pub fn checkCell(grid: *const Grid, x: usize, z: usize) !void {
    if (x >= grid.h.n or z >= grid.h.n) return error.InvalidFenceBounds;
    const edges = [_]Edge{
        .{ .axis = .x, .x = x, .z = z },
        .{ .axis = .x, .x = x, .z = z + 1 },
        .{ .axis = .z, .x = x, .z = z },
        .{ .axis = .z, .x = x + 1, .z = z },
    };
    for (edges) |e| if (e.hp(grid).* > 0) try e.check(grid, contains(grid.hand, e.id()));
}

/// A road or track removal can take an automatic gate away. A hand gate
/// remains a gate with or without pavement.
pub fn pruneOpen(grid: *Grid) !void {
    var kept: ?[]i64 = null;
    var count: usize = 0;
    for (grid.opened) |key| {
        const edge = Edge.decode(key);
        if (edge.hp(grid).* > 0 and edge.gate(grid)) {
            if (kept) |keys| keys[count] = key;
            count += 1;
        } else if (kept == null) {
            kept = try grid.arena.allocator().alloc(i64, grid.opened.len - 1);
            @memcpy(kept.?[0..count], grid.opened[0..count]);
        }
    }
    if (kept) |keys| grid.opened = keys[0..count];
}

/// Erase all four borders of each cell. Filter gate lists once for the
/// whole brush, including broken sections and gates that were open.
pub fn eraseArea(g: *Grid, x: usize, z: usize, w: usize, d: usize, disc: ?@import("paint.zig").Disc) !void {
    const n = g.h.n;
    for (z..z + d) |row| {
        var lo = x;
        var hi = x + w;
        if (disc) |circle| {
            while (lo < hi and !circle.contains(lo, row)) lo += 1;
            while (hi > lo and !circle.contains(hi - 1, row)) hi -= 1;
            if (lo == hi) continue;
        }
        for (row..row + 2) |r| {
            @memset(g.hp_h[r * n + lo .. r * n + hi], 0);
            @memset(g.kind_h[r * n + lo .. r * n + hi], 0);
        }
        const start = row * (n + 1) + lo;
        @memset(g.hp_v[start..][0 .. hi - lo + 1], 0);
        @memset(g.kind_v[start..][0 .. hi - lo + 1], 0);
    }
    if (g.hand.len != 0) {
        const kept = try g.arena.allocator().alloc(i64, g.hand.len);
        var count: usize = 0;
        for (g.hand) |key| {
            const e = Edge.decode(key);
            if (e.x >= x and e.x < x + w + @as(usize, @intFromBool(e.axis == .z)) and
                e.z >= z and e.z < z + d + @as(usize, @intFromBool(e.axis == .x)) and e.hp(g).* == 0) continue;
            kept[count] = key;
            count += 1;
        }
        g.hand = kept[0..count];
    }
    // pruneOpen runs once when the draft is published.
}

// Merge a sorted run in one pass. A vertical run can have keys from other
// fences between any two of its sections, so its IDs need individual checks.
fn update(grid: *Grid, old: []const i64, first: Edge, length: usize, add: bool) ![]const i64 {
    var size = old.len + length;
    if (!add) {
        if (old.len == 0) return old;
        size = old.len;
        for (0..length) |i| size -= @intFromBool(contains(old, first.along(i).id()));
        if (size == old.len) return old;
        if (size == 0) return &.{};
    }
    const keys = try grid.arena.allocator().alloc(i64, size);
    var read: usize = 0;
    var written: usize = 0;
    for (0..length) |offset| {
        const key = first.along(offset).id();
        while (read < old.len and old[read] < key) : (read += 1) {
            keys[written] = old[read];
            written += 1;
        }
        if (read < old.len and old[read] == key) read += 1;
        if (add) {
            keys[written] = key;
            written += 1;
        }
    }
    @memcpy(keys[written..], old[read..]);
    return keys;
}

/// Apply a strip from (x,z) in the positive direction. Validate the whole
/// run and allocate any replacement lists before touching the source layers.
pub fn apply(grid: *Grid, tool: Tool, axis: Axis, x: usize, z: usize, length: usize) !void {
    return run(grid, tool, axis, x, z, length, gate_width);
}

/// Survival gates fit a single hand-built panel. Both changes are made
/// to the same unpublished terrain draft so a failed check costs no wood.
pub fn campGate(grid: *Grid, axis: Axis, x: usize, z: usize) !void {
    try apply(grid, .fence, axis, x, z, 1);
    try run(grid, .gate, axis, x, z, 1, 1);
}

fn run(grid: *Grid, tool: Tool, axis: Axis, x: usize, z: usize, length: usize, width: usize) !void {
    const n = grid.h.n;
    if (length == 0 or x > n or z > n or length > n - (if (axis == .x) x else z)) return error.InvalidFenceBounds;
    if (tool == .gate and length != width) return error.InvalidGateWidth;
    const first = Edge{ .x = x, .z = z, .axis = axis };
    for (0..length) |i| {
        const e = first.along(i);
        const standing = e.hp(grid).* > 0;
        switch (tool) {
            .fence, .high_fence => {
                if (standing) continue;
                try e.check(grid, contains(grid.hand, e.id()));
            },
            .remove_fence => if (e.hp(grid).* == 0) return error.NoFence,
            .gate => {
                if (!standing) return error.NoFence;
                if (e.gate(grid)) return error.GateAlreadyExists;
                if (e.kind(grid).* != first.kind(grid).*) return error.MixedFenceKinds;
                // A single reserve panel uses fence eligibility, including
                // along a bank. The wider park gate needs dry, open sides.
                try e.check(grid, width == gate_width);
            },
            .ungate => if (!contains(grid.hand, e.id())) return error.NoManualGate,
            .open_gate, .close_gate => {
                if (!standing or !e.gate(grid)) return error.NoGate;
                if (contains(grid.opened, e.id()) == (tool == .open_gate)) return error.GateUnchanged;
            },
        }
    }

    switch (tool) {
        .fence, .high_fence => {
            const kind: u8 = @intFromBool(tool == .high_fence);
            for (0..length) |i| {
                const e = first.along(i);
                // BuildTool._commit_fence repairs an existing section
                // without downgrading it when the basic tool passes over it.
                const level = if (e.hp(grid).* > 0) @max(kind, e.kind(grid).*) else kind;
                e.hp(grid).* = health[level];
                e.kind(grid).* = level;
            }
        },
        .gate => grid.hand = try update(grid, grid.hand, first, length, true),
        .open_gate, .close_gate => grid.opened = try update(grid, grid.opened, first, length, tool == .open_gate),
        .ungate, .remove_fence => {
            const hand = try update(grid, grid.hand, first, length, false);
            grid.opened = try update(grid, grid.opened, first, length, false);
            grid.hand = hand;
            if (tool == .remove_fence) {
                for (0..length) |i| {
                    const e = first.along(i);
                    e.hp(grid).* = 0;
                    e.kind(grid).* = 0;
                }
            }
        },
    }
}

const t = std.testing;

test "manual gate leaves retain the animal barrier and let authorized vehicles through" {
    var g = try Grid.init(t.allocator, 8, 2, 0);
    defer g.deinit();
    @memset(g.heights, 2);
    try apply(&g, .fence, .x, 0, 4, 8);
    try t.expectEqual(400, g.hp_h[32]);
    try apply(&g, .high_fence, .x, 2, 4, 2);
    try t.expectEqual(2400, g.hp_h[34]);
    try t.expectError(error.MixedFenceKinds, apply(&g, .gate, .x, 1, 4, 2));
    try apply(&g, .gate, .x, 2, 4, 2);
    try apply(&g, .open_gate, .x, 2, 4, 2);
    var m: map.Map = undefined;
    m.init();
    defer m.deinit();
    const bytes = try g.bake(t.allocator, &m);
    defer t.allocator.free(bytes);
    try t.expectEqual(map.FENCE_HIGH, m.fenceBetween(2, 3, 2, 4));
    try t.expectEqual(1, m.open_h[34]);
    try t.expect(m.gateBetween(2, 3, 2, 4));
    try t.expect(m.vehicleOpen(2, 3, 2, 4, true));
    try t.expect(!m.vehicleOpen(2, 3, 2, 4, false));
    try t.expect(!m.canStep(2, 3, 2, 4));
    try t.expect(m.regionAt(2, 3) != m.regionAt(2, 4));
    try apply(&g, .close_gate, .x, 2, 4, 2);
    try t.expectEqual(0, g.opened.len);
    try apply(&g, .ungate, .x, 2, 4, 2);
    try t.expectEqual(0, g.hand.len);
    try t.expectEqual(2400, g.hp_h[34]);
}

test "vertical gates interleave in wire order and fence removal clears only matching leaves" {
    var g = try Grid.init(t.allocator, 7, 2, 0);
    defer g.deinit();
    for ([_]usize{ 5, 2, 3 }) |x| {
        try apply(&g, .fence, .z, x, 1, 4);
        try apply(&g, .gate, .z, x, 1, 2);
        try apply(&g, .open_gate, .z, x, 1, 2);
    }
    try apply(&g, .fence, .x, 0, 5, 2);
    try apply(&g, .gate, .x, 0, 5, 2);
    try apply(&g, .open_gate, .x, 0, 5, 2);
    try apply(&g, .remove_fence, .z, 3, 1, 4);
    const a = 5 << 12;
    const b = 1 << 24 | 1 << 12;
    const c = 1 << 24 | 2 << 12;
    try t.expectEqualSlices(i64, &.{ a, a + 1, b + 2, b + 5, c + 2, c + 5 }, g.hand);
    try t.expectEqualSlices(i64, g.hand, g.opened);
    try t.expectEqual(0, g.hp_v[3 + 8 * 1]);
    var m: map.Map = undefined;
    m.init();
    defer m.deinit();
    const bytes = try g.bake(t.allocator, &m);
    defer t.allocator.free(bytes);
    try t.expect(m.gateBetween(4, 2, 5, 2));
    try t.expectEqual(1, m.open_v[5 + 8 * 2]);
    try t.expect(!m.gateBetween(2, 1, 3, 1));
    try t.expectEqual(map.FENCE_NONE, m.fenceBetween(2, 1, 3, 1));
}

test "road and tour crossings open while present and close when removed" {
    var g = try Grid.init(t.allocator, 6, 2, 0);
    defer g.deinit();
    try apply(&g, .fence, .x, 0, 2, 6);
    g.road[6] = 1;
    g.road[12] = 1;
    g.track[7] = 1;
    g.track[13] = 1;
    g.road[8] = 1;
    g.track[14] = 1;
    try t.expectError(error.GateAlreadyExists, apply(&g, .gate, .x, 0, 2, 2));
    try t.expectError(error.NoManualGate, apply(&g, .ungate, .x, 0, 2, 2));
    try t.expectError(error.NoGate, apply(&g, .open_gate, .x, 0, 2, 3));
    try t.expectEqual(0, g.opened.len);
    try apply(&g, .open_gate, .x, 0, 2, 2);
    try apply(&g, .gate, .x, 4, 2, 2);
    try apply(&g, .open_gate, .x, 4, 2, 2);
    g.road[6] = 0;
    try pruneOpen(&g);
    try t.expectEqualSlices(i64, &.{ 8193, 8196, 8197 }, g.opened);
    g.track[13] = 0;
    try pruneOpen(&g);
    try t.expectEqualSlices(i64, g.hand, g.opened);
    try apply(&g, .remove_fence, .x, 0, 2, 6);
    try t.expectEqual(0, g.opened.len);
    try t.expectEqual(0, g.hand.len);
}

test "strips check corner limits before indexing and gates need two dry standing sections" {
    var g = try Grid.init(t.allocator, 5, 2, 0);
    defer g.deinit();
    const max = std.math.maxInt(usize);
    for ([_]Axis{ .x, .z }) |axis| {
        try t.expectError(error.InvalidFenceBounds, apply(&g, .fence, axis, 1, 1, 0));
        try t.expectError(error.InvalidFenceBounds, apply(&g, .fence, axis, max, max, 1));
        try t.expectError(error.InvalidFenceBounds, apply(&g, .fence, axis, 1, 1, max));
        try t.expectError(error.InvalidFenceBounds, apply(&g, .fence, axis, 5, 5, 1));
        try t.expectError(error.InvalidGateWidth, apply(&g, .gate, axis, 1, 2, 1));
        try t.expectError(error.NoFence, apply(&g, .gate, axis, 1, 2, 2));
    }
    try apply(&g, .fence, .x, 0, 5, 5);
    try apply(&g, .fence, .z, 5, 0, 5);
    try t.expectEqual(400, g.hp_h[29]);
    try t.expectEqual(400, g.hp_v[29]);
    try t.expectError(error.BlockedGate, apply(&g, .gate, .x, 0, 5, 2));
    try t.expectError(error.BlockedGate, apply(&g, .gate, .z, 5, 0, 2));
    g.water[3] = 1;
    try apply(&g, .fence, .x, 0, 1, 5);
    try t.expectError(error.BlockedGate, apply(&g, .gate, .x, 2, 1, 2));
    g.built[4] = 1;
    try apply(&g, .fence, .z, 4, 0, 2);
    try t.expectError(error.BlockedGate, apply(&g, .gate, .z, 4, 0, 2));
}

test "only matching automatic crossings at bridge banks are allowed" {
    var g = try Grid.init(t.allocator, 5, 2, 0);
    defer g.deinit();
    g.bridge[5] = map.BRIDGE_TRACK | map.BRIDGE_ALONG_Z;
    g.track[5] = 1;
    g.track[0] = 1;
    try apply(&g, .fence, .x, 0, 1, 1);
    try checkCell(&g, 0, 1);
    try apply(&g, .open_gate, .x, 0, 1, 1);
    try t.expectError(error.FenceOnBridge, apply(&g, .fence, .z, 1, 1, 1));
    g.bridge[0] = map.BRIDGE_TRACK | map.BRIDGE_ALONG_Z;
    try t.expectError(error.FenceOnBridge, checkCell(&g, 0, 0));
    g.bridge[0] = 0;
    g.bridge[5] = map.BRIDGE_TRACK;
    try t.expectError(error.FenceOnBridge, checkCell(&g, 0, 1));
    g.bridge[5] = map.BRIDGE_ROAD | map.BRIDGE_ALONG_Z;
    try t.expectError(error.FenceOnBridge, checkCell(&g, 0, 1));
    g.bridge[5] = map.BRIDGE_FOOT | map.BRIDGE_ALONG_Z;
    try t.expectError(error.FenceOnBridge, checkCell(&g, 0, 1));
}

test "validate new fences and newly occupied cells from both directions" {
    var g = try Grid.init(t.allocator, 5, 2, 0);
    defer g.deinit();
    g.built[3] = 2;
    g.built[8] = 1;
    try t.expectError(error.FenceThroughBuilding, apply(&g, .fence, .x, 0, 1, 4));
    try t.expectEqual(0, g.hp_h[5]);
    g.built[8] = 0;
    g.path[2] = 1;
    g.path[7] = 1;
    try apply(&g, .fence, .x, 0, 1, 4);
    try t.expectEqual(400, g.hp_h[7]);
    try apply(&g, .gate, .x, 0, 1, 2);
    try checkCell(&g, 2, 1);
    g.built[8] = 1;
    try t.expectError(error.FenceThroughBuilding, checkCell(&g, 3, 1));
    g.water[0] = 1;
    try t.expectError(error.BlockedGate, checkCell(&g, 0, 0));
    try t.expectError(error.InvalidFenceBounds, checkCell(&g, 5, 0));
}

fn gateAllocations(a: std.mem.Allocator) !void {
    var grid = try Grid.init(a, 16, 2, 0);
    defer grid.deinit();
    try apply(&grid, .high_fence, .z, 5, 0, 16);
    for (0..8) |i| try apply(&grid, .gate, .z, 5, i * 2, 2);
    try apply(&grid, .open_gate, .z, 5, 0, 16);
    try apply(&grid, .remove_fence, .z, 5, 6, 4);
    try t.expectEqual(12, grid.hand.len);
    try t.expectEqualSlices(i64, grid.hand, grid.opened);
}

test "temporary lists release with the grid after allocation failure" {
    try t.checkAllAllocationFailures(t.allocator, gateAllocations, .{});
}
