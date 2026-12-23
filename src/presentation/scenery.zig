//! SCN1 static placements from tools/engine-experiment/park_scenery.gd.
//! The viewer needs no Godot meshes or scene nodes to place these landmarks.
const std = @import("std");
const Allocator = std.mem.Allocator;

pub const max_rows = 131072;
pub const Kind = enum(u8) {
    conifer,
    cycad,
    broadleaf,
    giant,
    rock,
    building,
    gate,
    tower,
    dome,
    garden,
    platform,
    pad,
    low_plant, // saves store the number, so new kinds go last

    /// Trees and low plants come and go by themselves.
    pub fn grows(self: Kind) bool {
        return switch (self) {
            .conifer, .cycad, .broadleaf, .giant, .low_plant => true,
            else => false,
        };
    }
};

/// Bottom center in world meters, full dimensions in local meters.
/// Positive yaw turns local +Z toward world +X.
pub const Row = extern struct {
    kind: Kind,
    variant: u8, // silhouette within a tree family, low plant, rock shape, or building style
    reserved: u16 = 0,
    rgb: u32, // 0xRRGGBB, sRGB
    x: f32,
    y: f32,
    z: f32,
    width: f32,
    height: f32,
    depth: f32,
    yaw: f32,

    fn valid(self: Row) bool {
        if (self.reserved != 0 or self.rgb > 0xffffff) return false;
        if (!(self.x >= 0 and self.x <= 4096 and self.z >= 0 and self.z <= 4096 and
            @abs(self.y) <= 256 and self.yaw >= 0 and self.yaw <= 2 * std.math.pi)) return false;
        for ([_]f32{ self.width, self.height, self.depth }) |size|
            if (!(size > 0 and size <= 256)) return false;
        return switch (self.kind) {
            .conifer, .broadleaf, .giant => self.variant < 3,
            .cycad => self.variant < 2,
            .rock => self.variant < 19,
            .low_plant => self.variant < 6,
            else => true,
        };
    }
};

comptime {
    std.debug.assert(@sizeOf(Row) == 36);
}

/// Unscaled meters of the broadleaf silhouettes: fig, the removed weeping
/// willow, magnolia (`forest.families`).
pub const broadleaf_sizes = [_][3]f32{ .{ 6.43, 6.3, 5.37 }, .{ 4.8, 5.8, 4.6 }, .{ 3.88, 5.7, 4.49 } };
const willow: u8 = 1;

/// Matt (2026-12-20) removed the weeping willow. A row that still carries it,
/// from an older save or stored ground, becomes a fig or a magnolia (half
/// each, by position) grown as much as the willow was.
pub fn withoutWillow(row: Row) Row {
    if (row.kind != .broadleaf or row.variant != willow) return row;
    const spot = [2]f32{ row.x, row.z };
    const pick: u8 = if (std.hash.Wyhash.hash(0x77696c6c6f77, std.mem.asBytes(&spot)) & 1 == 0) 0 else 2;
    const grow = row.height / broadleaf_sizes[willow][1];
    const size = broadleaf_sizes[pick];
    var out = row;
    out.variant = pick;
    out.width = size[0] * grow;
    out.height = size[1] * grow;
    out.depth = size[2] * grow;
    return out;
}

pub const Scenery = struct {
    allocator: Allocator,
    rows: []const Row,

    pub fn init(allocator: Allocator, section: []const u8) !Scenery {
        if (section.len < 4) return error.InvalidSceneryLength;
        var in = std.Io.Reader.fixed(section);
        const count = try in.takeInt(u32, .little);
        if (count > max_rows or in.bufferedLen() != count * @sizeOf(Row)) return error.InvalidSceneryLength;
        const rows = try allocator.alloc(Row, count);
        errdefer allocator.free(rows);
        for (rows) |*row| {
            // Validate the tag before the bytes become an exhaustive enum.
            if (std.enums.fromInt(Kind, try in.peekByte()) == null) return error.InvalidSceneryRow;
            row.* = try in.takeStruct(Row, .little);
            if (!row.valid()) return error.InvalidSceneryRow;
            row.* = withoutWillow(row.*);
        }
        return .{ .allocator = allocator, .rows = rows };
    }

    pub fn encode(allocator: Allocator, rows: []const Row) ![]u8 {
        if (rows.len > max_rows) return error.InvalidSceneryLength;
        const bytes = try allocator.alloc(u8, 4 + rows.len * @sizeOf(Row));
        errdefer allocator.free(bytes);
        var out = std.Io.Writer.fixed(bytes);
        try out.writeInt(u32, @intCast(rows.len), .little);
        for (rows) |row| {
            if (!row.valid()) return error.InvalidSceneryRow;
            try out.writeStruct(row, .little);
        }
        return bytes;
    }

    pub fn deinit(self: *Scenery) void {
        self.allocator.free(self.rows);
        self.* = undefined;
    }
};

// Write the scalar fields separately, like the GDScript capture.
fn placement() ![40]u8 {
    var bytes: [40]u8 = undefined;
    var out = std.Io.Writer.fixed(&bytes);
    try out.writeInt(u32, 1, .little);
    try out.writeAll(&.{ 3, 2, 0, 0, 0x48, 0x4a, 0x1e, 0 });
    for ([_]f32{ 38.5, -0.1, 160, 11, 26, 14, 1.25 }) |v|
        try out.writeInt(u32, @bitCast(v), .little);
    return bytes;
}

test "an unaligned placement retains its color, orientation and dimensions after release of the input" {
    var bytes: [41]u8 align(4) = undefined;
    bytes[1..].* = try placement();
    var s = try Scenery.init(std.testing.allocator, bytes[1..]);
    defer s.deinit();
    @memset(&bytes, 0);
    try std.testing.expectEqual(1, s.rows.len);
    try std.testing.expectEqual(Row{
        .kind = .giant,
        .variant = 2,
        .rgb = 0x1e4a48,
        .x = 38.5,
        .y = -0.1,
        .z = 160,
        .width = 11,
        .height = 26,
        .depth = 14,
        .yaw = 1.25,
    }, s.rows[0]);
}

test "a stored weeping willow loads as a fig or magnolia of the same growth" {
    const t = std.testing;
    var seen = [_]usize{ 0, 0, 0 };
    var rows: [64]Row = undefined;
    for (&rows, 0..) |*row, i| row.* = .{ .kind = .broadleaf, .variant = 1, .rgb = 0x3f7f6d, .x = 10 + @as(f32, @floatFromInt(i)) * 2.1, .y = 1, .z = 30, .width = 4.8 * 1.2, .height = 5.8 * 1.2, .depth = 4.6 * 1.2, .yaw = 0.5 };
    const bytes = try Scenery.encode(t.allocator, &rows);
    defer t.allocator.free(bytes);
    var s = try Scenery.init(t.allocator, bytes);
    defer s.deinit();
    for (s.rows, rows) |row, old| {
        seen[row.variant] += 1;
        try t.expectEqual(old.x, row.x);
        try t.expectApproxEqAbs(broadleaf_sizes[row.variant][1] * 1.2, row.height, 1e-4);
    }
    try t.expectEqual(0, seen[1]);
    try t.expect(seen[0] > 16 and seen[2] > 16);
}

test "reject wrong counts, trailing data and malformed placements" {
    const t = std.testing;
    const base = try placement();
    for (0..base.len) |size|
        try t.expectError(error.InvalidSceneryLength, Scenery.init(t.allocator, base[0..size]));
    try t.expectError(error.InvalidSceneryLength, Scenery.init(t.allocator, &.{ 255, 255, 255, 255 }));
    try t.expectError(error.InvalidSceneryLength, Scenery.init(t.allocator, &.{ 0, 0, 0, 0, 0 }));
    for ([_]usize{ 4, 5, 6, 11 }) |offset| {
        var bytes = base;
        bytes[offset] = 255;
        try t.expectError(error.InvalidSceneryRow, Scenery.init(t.allocator, &bytes));
    }
    // Each float must reject both non-finite and out-of-bounds values.
    for ([_]f32{ -1, -257, 4097, 0, -0.01, 257, 6.3 }, 0..) |outside, field| {
        const offset = 12 + field * 4;
        for ([_]f32{ std.math.nan(f32), std.math.inf(f32), outside }) |bad| {
            var bytes = base;
            std.mem.writeInt(u32, bytes[offset..][0..4], @bitCast(bad), .little);
            try t.expectError(error.InvalidSceneryRow, Scenery.init(t.allocator, &bytes));
        }
    }
    var empty = try Scenery.init(t.allocator, &.{ 0, 0, 0, 0 });
    defer empty.deinit();
    try t.expectEqual(0, empty.rows.len);
}

test "the scenery writer restores exact placement bytes and rejects invalid dimensions" {
    const t = std.testing;
    const bytes = try placement();
    var s = try Scenery.init(t.allocator, &bytes);
    defer s.deinit();
    const copy = try Scenery.encode(t.allocator, s.rows);
    defer t.allocator.free(copy);
    try t.expectEqualSlices(u8, &bytes, copy);
    var bad = s.rows[0];
    bad.height = 0;
    try t.expectError(error.InvalidSceneryRow, Scenery.encode(t.allocator, &.{bad}));
}
