//! Restore a native Map from the section written by park_map.gd. The capture
//! stores the game's inputs. Rebuild walkability, regions and reach in Map.
const std = @import("std");
const park = @import("park");
const Map = park.map.Map;
const Floats = park.storage.host.PackedFloat32Array;
const Reader = std.Io.Reader;

pub const Header = extern struct {
    n: u32,
    entrance: i32,
    entrance2: i32,
    links: u32,
    hand: u32,
    opened: u32,
    cell: f64,
    level: f64,
    probes: u32,
    block_size: u32,
    grow_days: f64,
    untidy_from: f64,
    untidy_full: f64,

    pub fn blocks(h: Header) u32 {
        return (h.n + h.block_size - 1) / h.block_size;
    }

    pub fn check(h: Header, length: usize) !void {
        if (h.n == 0 or h.n > 1024 or h.block_size == 0 or h.block_size > 1024)
            return error.InvalidMapDimensions;
        const cells = h.n * h.n;
        const edges = h.n * (h.n + 1);
        if (h.entrance < -1 or h.entrance >= cells or h.entrance2 < -1 or h.entrance2 >= cells or
            h.links > cells or h.hand > 2 * edges or h.opened > 2 * edges or h.probes == 0 or h.probes > 128)
            return error.InvalidMapHeader;
        // Traffic sizes its spatial index in meters, independently of cell count.
        const extent = h.cell * @as(f64, @floatFromInt(h.n));
        if (!std.math.isFinite(h.cell) or h.cell < 0.01 or h.cell > 32 or extent > 4096)
            return error.InvalidCellSize;
        if (!std.math.isFinite(h.level) or !std.math.isFinite(h.grow_days) or h.grow_days <= 0 or !std.math.isFinite(h.untidy_from) or
            !std.math.isFinite(h.untidy_full) or h.untidy_from >= h.untidy_full)
            return error.InvalidMapHeader;
        if (length != h.byteLength()) return error.WrongMapLength;
    }

    /// First byte of the horizontal and vertical fence health arrays.
    pub fn fenceOffset(h: Header) usize {
        return @sizeOf(Header) + 4 * (h.n + 1) * (h.n + 1) + 17 * h.n * h.n + 4 * h.blocks() * h.blocks();
    }

    /// For validated dimensions and counts.
    pub fn byteLength(h: Header) usize {
        const edges = h.n * (h.n + 1);
        return h.fenceOffset() + 10 * edges + 8 * (h.hand + h.opened) + 4 * h.links + @sizeOf(Probe) * h.probes;
    }
};

pub const Probe = extern struct { at: u32, region: i32, ground: f64, road: f64 };

comptime {
    std.debug.assert(@sizeOf(Header) == 72 and @sizeOf(Probe) == 24);
}

// Inputs can be unaligned, even on a little-endian host. Inspect each value
// before allocating the aligned arrays the map's bulk setters expect.
fn floatGrid(in: *Reader, count: usize) ![]const u8 {
    const bytes = try in.take(count * 4);
    for (std.mem.bytesAsSlice(u32, bytes)) |bits| {
        const value: f32 = @bitCast(std.mem.littleToNative(u32, bits));
        if (!std.math.isFinite(value)) return error.InvalidMapFloat;
    }
    return bytes;
}

fn byteGrid(in: *Reader, count: usize, max: u8) ![]const u8 {
    const bytes = try in.take(count);
    for (bytes) |value| if (value > max) return error.InvalidMapFlag;
    return bytes;
}

// The two directions have different strides. Reject duplicate, out-of-order
// and out-of-bounds gates before turning a packed edge into an array index.
fn gates(in: *Reader, count: usize, n: i64) ![]const u8 {
    const bytes = try in.take(count * 8);
    var previous: i64 = -1;
    for (std.mem.bytesAsSlice(i64, bytes)) |bits| {
        const e = std.mem.littleToNative(i64, bits);
        const x = e & 0xfff;
        const z = (e >> 12) & 0xfff;
        const dir = e >> 24;
        if (e <= previous or dir > 1 or x >= n + dir or z >= n + 1 - dir) return error.InvalidGate;
        previous = e;
    }
    return bytes;
}

fn aligned(comptime T: type, alloc: std.mem.Allocator, bytes: []const u8) ![]T {
    var in = Reader.fixed(bytes);
    return in.readSliceEndianAlloc(alloc, T, bytes.len / @sizeOf(T), .little);
}

fn packedGrid(bytes: []const u8) !Floats {
    var values = Floats.init();
    errdefer values.deinit();
    values.resize(bytes.len / 4);
    var in = Reader.fixed(bytes);
    try in.readSliceEndian(f32, values.itemsMut(), .little);
    return values;
}

/// The caller owns an initialized empty map. No loaded data borrows the
/// capture or the temporary allocator. A failed probe leaves the map empty.
pub fn load(m: *Map, bytes: []const u8, alloc: std.mem.Allocator) !void {
    return read(m, bytes, alloc, false);
}

/// Only for newly authored sections. Compute and record probes from a fresh
/// native map after the same validation and rebuild used for saved worlds.
pub fn finish(m: *Map, bytes: []u8, alloc: std.mem.Allocator) !void {
    return read(m, bytes, alloc, true);
}

fn read(m: *Map, bytes: anytype, alloc: std.mem.Allocator, comptime author: bool) !void {
    if (m.hasCells() or m.hasHeights()) return error.MapNotEmpty;
    if (bytes.len < @sizeOf(Header)) return error.WrongMapLength;
    var in = Reader.fixed(bytes);
    const h = try in.takeStruct(Header, .little);
    try h.check(bytes.len);
    const cells = h.n * h.n;
    const edges = h.n * (h.n + 1);
    const heights = try floatGrid(&in, (h.n + 1) * (h.n + 1));
    const water = try byteGrid(&in, cells, 1);
    const path = try byteGrid(&in, cells, 1);
    const road = try byteGrid(&in, cells, 1);
    const track = try byteGrid(&in, cells, 1);
    const mid = try byteGrid(&in, cells, 1);
    const bridge = try byteGrid(&in, cells, 15);
    for (bridge) |b| switch (b) {
        0, 1, 2, 3, 5, 6, 7, 9, 13 => {},
        else => return error.InvalidBridge,
    };
    const tree = try byteGrid(&in, cells, park.map.TREE_GIANT);
    const bollard = try byteGrid(&in, cells, 1);
    const built = try byteGrid(&in, cells, 2);
    const deck = try floatGrid(&in, cells);
    const litter = try floatGrid(&in, cells);
    const cuts = try floatGrid(&in, h.blocks() * h.blocks());
    const hp_h = try floatGrid(&in, edges);
    const hp_v = try floatGrid(&in, edges);
    const kind_h = try byteGrid(&in, edges, 1);
    const kind_v = try byteGrid(&in, edges, 1);
    const hand = try gates(&in, h.hand, h.n);
    const opened = try gates(&in, h.opened, h.n);
    const links = try in.take(h.links * 4);
    for (std.mem.bytesAsSlice(u32, links)) |bits| {
        if (std.mem.littleToNative(u32, bits) >= cells) return error.InvalidBusLink;
    }
    var probes: [128]Probe = undefined;
    for (probes[0..h.probes]) |*p| {
        p.* = try in.takeStruct(Probe, .little);
        if (p.at >= cells or p.region < -1 or p.region >= cells or !std.math.isFinite(p.ground) or !std.math.isFinite(p.road))
            return error.InvalidMapProbe;
    }

    errdefer {
        m.deinit();
        m.init();
    }
    var scratch = std.heap.ArenaAllocator.init(alloc);
    defer scratch.deinit();
    const a = scratch.allocator();
    var corners = try packedGrid(heights);
    defer corners.deinit();
    m.water_level = h.level;
    if (!m.setHeights(&corners, h.n, h.cell)) return error.InvalidMapDimensions;
    if (!m.setCells(h.n, water, path, road, track, mid, bridge, tree, bollard, built, try aligned(f32, a, deck)))
        return error.InvalidMapDimensions;
    var trash = try packedGrid(litter);
    defer trash.deinit();
    var grass = try packedGrid(cuts);
    defer grass.deinit();
    if (!m.upkeep.setLitter(&trash) or !m.upkeep.setCuts(&grass, h.blocks(), h.block_size, h.grow_days, h.untidy_from, h.untidy_full))
        return error.InvalidMapUpkeep;
    if (!m.setFences(try aligned(f32, a, hp_h), try aligned(f32, a, hp_v), kind_h, kind_v)) return error.InvalidMapDimensions;
    m.setGates(try aligned(i64, a, hand));
    for (std.mem.bytesAsSlice(i64, opened)) |bits| {
        const e = std.mem.littleToNative(i64, bits);
        const dir = e >> 24;
        const at = ((e >> 12) & 0xfff) * (dir + h.n) + (e & 0xfff);
        m.setGateOpen(dir, at, true);
    }
    m.regionsStale(h.entrance, h.entrance2, try aligned(i32, a, links));
    m.settle();

    var output = if (author) std.Io.Writer.fixed(bytes[bytes.len - h.probes * @sizeOf(Probe) ..]) else {};
    for (probes[0..h.probes]) |p| {
        const cx = p.at % h.n;
        const cz = p.at / h.n;
        const x = (@as(f64, @floatFromInt(cx)) + 0.25) * h.cell;
        const z = (@as(f64, @floatFromInt(cz)) + 0.75) * h.cell;
        const sample = Probe{ .at = p.at, .region = @intCast(m.regionAt(cx, cz)), .ground = m.groundY(x, z), .road = m.roadY(x, z) };
        if (author) {
            try output.writeStruct(sample, .little);
        } else if (!std.meta.eql(p, sample)) return error.MapProbeMismatch;
    }
}

test {
    _ = @import("world_test.zig");
}
