//! Standalone storage for the simulation. Each array owns its elements.
//! A snapshot copies the live prefix immediately, so either side can change
//! or release its data without invalidating the other.
const std = @import("std");
const builtin = @import("builtin");

pub const allocator = if (builtin.is_test)
    std.testing.allocator
else if (builtin.single_threaded)
    std.heap.page_allocator
else
    std.heap.smp_allocator;

pub const Vector2 = extern struct { x: f32 = 0, y: f32 = 0 };
pub const Vector3 = extern struct { x: f32 = 0, y: f32 = 0, z: f32 = 0 };
pub const Color = extern struct { r: f32, g: f32, b: f32, a: f32 };

pub const PackedByteArray = Array(u8);
pub const PackedFloat32Array = Array(f32);
pub const PackedFloat64Array = Array(f64);
pub const PackedInt32Array = Array(i32);
pub const PackedInt64Array = Array(i64);
pub const PackedVector2Array = Array(Vector2);
pub const PackedVector3Array = Array(Vector3);
pub const PackedColorArray = Array(Color);

pub fn bytes(text: []const u8) PackedByteArray {
    return .fromSlice(text);
}

fn Array(comptime T: type) type {
    return struct {
        const Self = @This();
        buffer: std.ArrayList(T) = .empty,

        pub fn init() Self {
            return .{};
        }

        pub fn fromSlice(src: []const T) Self {
            const copy = allocator.dupe(T, src) catch @panic("out of memory copying a simulation array");
            return .{ .buffer = .fromOwnedSlice(copy) };
        }

        pub fn share(self: *const Self) Self {
            return .fromSlice(self.items());
        }

        pub fn deinit(self: *Self) void {
            self.buffer.deinit(allocator);
            self.* = .{};
        }

        pub fn len(self: *const Self) usize {
            return self.buffer.items.len;
        }

        /// A smaller view can reuse its space next frame. Always clear
        /// newly exposed slots, even on a regrowth within the same buffer.
        pub fn resize(self: *Self, n: usize) void {
            const old = self.len();
            self.buffer.resize(allocator, n) catch @panic("out of memory growing a simulation array");
            if (n > old) @memset(self.buffer.items[old..], std.mem.zeroes(T));
        }

        pub fn items(self: *const Self) []const T {
            return self.buffer.items;
        }

        pub fn itemsMut(self: *Self) []T {
            return self.buffer.items;
        }
    };
}

test "owned rows preserve the prefix and clear every newly visible slot" {
    var a = PackedFloat64Array.init();
    defer a.deinit();
    a.resize(3);
    try std.testing.expectEqualSlices(f64, &.{ 0, 0, 0 }, a.items());
    a.itemsMut()[0] = 42;
    a.itemsMut()[2] = 70;
    a.resize(1);
    a.resize(3);
    try std.testing.expectEqualSlices(f64, &.{ 42, 0, 0 }, a.items());
    a.resize(1000);
    try std.testing.expectEqual(42, a.items()[0]);
    for (a.items()[1..]) |v| try std.testing.expectEqual(0, v);
    a.resize(0);
    a.resize(1);
    try std.testing.expectEqual(0, a.items()[0]);
}

test "a snapshot keeps its values after either owner writes and the source is released" {
    var b: PackedByteArray = undefined;
    {
        var a = bytes("park");
        defer a.deinit();
        b = a.share();
        errdefer b.deinit();
        a.itemsMut()[0] = 'b';
        b.itemsMut()[3] = 't';
        try std.testing.expectEqualStrings("bark", a.items());
    }
    defer b.deinit();
    try std.testing.expectEqualStrings("part", b.items());
}

test "map owns its terrain, patches just the selected corners and releases all grids" {
    const m = @import("map.zig");
    var map: m.Map = undefined;
    map.init();
    defer map.deinit();
    {
        var src = PackedFloat32Array.init();
        defer src.deinit();
        src.resize(9);
        try std.testing.expect(map.setHeights(&src, 2, 2));
        @memset(src.itemsMut(), 7);
        try std.testing.expect(map.patchHeights(&src, 2, 2, 1, 1, 1, 1));
    }
    try std.testing.expectEqualSlices(f32, &.{ 0, 0, 0, 0, 7, 0, 0, 0, 0 }, map.field.heights);
    const zero: [4]u8 = @splat(0);
    const bridge = [_]u8{ m.BRIDGE_FOOT, 0, 0, 0 };
    try std.testing.expect(map.setCells(2, &zero, &zero, &zero, &zero, &zero, &bridge, &zero, &zero, &zero, &.{ 3, 0, 0, 0 }));
    try std.testing.expectEqual(3, map.groundY(1, 1));
    try std.testing.expectEqual(7, map.groundY(2, 2));
    map.upkeep.addLitter(0, 1.5);
    var previous = map.upkeep.litter.data.share();
    defer previous.deinit();
    map.upkeep.clearLitter(0);
    try std.testing.expectEqual(1.5, previous.items()[0]);
    try std.testing.expectEqual(0, map.upkeep.litter.values[0]);
}
