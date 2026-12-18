//! Exact breadth-first trees for repeated origins on a four-neighbor graph.
//! Node IDs are dense and one-based. A graph owns its rows and replaces them
//! on rebuild. No search allocation, hashing, or copying on a hit.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Cache = @This();

const budget = 4 * 1024 * 1024;
const recent: u16 = 1 << 15; // Spare bit above the 14-bit origin.
const missing = std.math.maxInt(u16);

storage: []u16 = &.{},
slots: []u16 = &.{}, // node -> row, or missing
origins: []u16 = &.{}, // row -> node, or zero
next: usize = 0,
active: []u16 = &.{},

pub fn init(a: Allocator, nodes: usize) Cache {
    // Each entry packs the original discovery direction and a 14-bit
    // distance. Even a single winding path has at most nodes - 2 steps
    // (node zero is reserved). Longer graphs use the regular walk.
    if (nodes < 64 or nodes > 1 << 14) return .{};
    const rows = @min(nodes - 1, (budget / @sizeOf(u16) - nodes) / (nodes + 1));
    const storage = a.alloc(u16, nodes + rows * (nodes + 1)) catch return .{};
    @memset(storage[0..nodes], missing);
    @memset(storage[nodes..][0..rows], 0);
    return .{ .storage = storage, .slots = storage[0..nodes], .origins = storage[nodes..][0..rows] };
}

pub fn deinit(self: *Cache, a: Allocator) void {
    a.free(self.storage);
    self.* = .{};
}

fn row(self: *const Cache, slot: usize) []u16 {
    const n = self.slots.len;
    return self.storage[n + self.origins.len + n * slot ..][0..n];
}

/// Zero bypasses the cache (e.g. staff use different edges). On a miss
/// reserve a row for the caller to fill during discovery.
pub fn select(self: *Cache, origin: usize) bool {
    if (origin == 0 or self.slots.len == 0) {
        self.active = &.{};
        return false;
    }
    const slot = self.slots[origin];
    if (slot != missing) {
        self.origins[slot] |= recent;
        self.active = self.row(slot);
        return true;
    }
    // Clock replacement. A second visitor to a door keeps its row
    // through one sweep, ahead of one-off starts along the path.
    const i = while (true) {
        const hand = self.next;
        self.next = if (hand + 1 == self.origins.len) 0 else hand + 1;
        if (self.origins[hand] & recent == 0) break hand;
        self.origins[hand] &= ~recent;
    };
    self.slots[self.origins[i]] = missing;
    self.origins[i] = @intCast(origin);
    self.slots[origin] = @intCast(i);
    self.active = self.row(i);
    @memset(self.active, missing);
    self.active[origin] = 0;
    return false;
}

pub fn discover(self: *const Cache, node: usize, steps: u32, direction: u2) void {
    if (self.active.len != 0) self.active[node] = (@as(u16, @intCast(steps)) << 2) | direction;
}

pub fn distance(self: *const Cache, node: usize) ?u32 {
    const entry = self.active[node];
    return if (entry == missing) null else entry >> 2;
}

/// Called only for reachable non-origin nodes. E W S N is the order
/// of discovery, so walk backwards by subtracting that exact step.
pub fn previous(self: *const Cache, node: usize, cell: i32, width: i32) i32 {
    const delta = [4]i32{ 1, -1, width, -width };
    return cell - delta[self.active[node] & 3];
}

test "bounded rows retain long paths, bypass staff and clear evicted entries" {
    const t = std.testing;
    var cache = Cache.init(t.allocator, 1 << 14);
    defer cache.deinit(t.allocator);
    try t.expect(cache.storage.len * @sizeOf(u16) <= budget);
    try t.expect(!cache.select(1));
    cache.discover(2, 16382, 3);
    try t.expect(!cache.select(0));
    try t.expectEqual(0, cache.active.len);
    try t.expect(cache.select(1));
    try t.expectEqual(16382, cache.distance(2).?);
    try t.expectEqual(504, cache.previous(2, 4, 500));
    for (2..cache.origins.len + 2) |i| try t.expect(!cache.select(i));
    try t.expectEqual(null, cache.distance(2));
    try t.expect(cache.select(1));
    try t.expectEqual(16382, cache.distance(2).?);
    try t.expect(!cache.select(2));
    try t.expectEqual(0, cache.distance(2).?);
    try t.expectEqual(null, cache.distance(1));
}

test "too many nodes or no spare memory falls back to the caller's search" {
    var arena = std.heap.FixedBufferAllocator.init(&.{});
    var large = Cache.init(std.testing.allocator, (1 << 14) + 1);
    defer large.deinit(std.testing.allocator);
    var empty = Cache.init(arena.allocator(), 100);
    try std.testing.expect(!large.select(1) and !empty.select(1));
    empty.discover(1, 100000, 2);
    try std.testing.expectEqual(0, empty.active.len);
}
