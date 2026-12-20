//! Restore a native Map from the section written by park_map.gd. The capture
//! stores the game's inputs. Rebuild walkability, regions and reach in Map.
const std = @import("std");
const park = @import("park");
const Map = park.map.Map;
const Floats = park.storage.host.PackedFloat32Array;
const Reader = std.Io.Reader;

// MAP1 wire order. Each layer is either finite little-endian f32 values or
// bytes with an inclusive maximum. Variable-length gate and link lists follow.
const Layer = struct {
    shape: enum { corners, cells, blocks, edges },
    max_byte: ?u8 = null,

    pub fn Element(comptime self: Layer) type {
        return if (self.max_byte == null) f32 else u8;
    }

    pub fn count(comptime self: Layer, h: Header) usize {
        return switch (self.shape) {
            .corners => (h.n + 1) * (h.n + 1),
            .cells => h.n * h.n,
            .blocks => h.blocks() * h.blocks(),
            .edges => h.n * (h.n + 1),
        };
    }
};
const flag = Layer{ .shape = .cells, .max_byte = 1 };
pub const layers = .{
    .heights = Layer{ .shape = .corners },
    .water = flag,
    .path = flag,
    .road = flag,
    .track = flag,
    .mid = flag,
    .bridge = Layer{ .shape = .cells, .max_byte = 15 },
    .tree = Layer{ .shape = .cells, .max_byte = park.map.TREE_GIANT },
    .bollard = flag,
    .built = Layer{ .shape = .cells, .max_byte = 2 },
    .deck = Layer{ .shape = .cells },
    .litter = Layer{ .shape = .cells },
    .cuts = Layer{ .shape = .blocks },
    .hp_h = Layer{ .shape = .edges },
    .hp_v = Layer{ .shape = .edges },
    .kind_h = Layer{ .shape = .edges, .max_byte = 1 },
    .kind_v = Layer{ .shape = .edges, .max_byte = 1 },
};
pub const layer_names = std.meta.fieldNames(@TypeOf(layers));
const LayerId = std.meta.FieldEnum(@TypeOf(layers));
const Encoded = std.enums.EnumFieldStruct(LayerId, []const u8, null);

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

    /// First byte of a named MAP1 layer. Null marks the start of the gate lists.
    pub fn offset(h: Header, comptime stop: ?LayerId) usize {
        var bytes: usize = @sizeOf(Header);
        inline for (layer_names) |name| {
            if (comptime stop == @field(LayerId, name)) break;
            const layer = @field(layers, name);
            bytes += @sizeOf(layer.Element()) * layer.count(h);
        }
        return bytes;
    }

    /// For validated dimensions and counts.
    pub fn byteLength(h: Header) usize {
        return h.offset(null) + 8 * (h.hand + h.opened) + 4 * h.links + @sizeOf(Probe) * h.probes;
    }
};

pub const Probe = extern struct { at: u32, region: i32, ground: f64, road: f64 };

comptime {
    std.debug.assert(@sizeOf(Header) == 72 and @sizeOf(Probe) == 24);
}

// Inputs can be unaligned, even on a little-endian host. Inspect each value
// before allocating the aligned arrays the map's bulk setters expect.
pub fn floatGrid(in: *Reader, count: usize) ![]const u8 {
    const bytes = try in.take(count * 4);
    for (std.mem.bytesAsSlice(u32, bytes)) |bits| {
        const value: f32 = @bitCast(std.mem.littleToNative(u32, bits));
        if (!std.math.isFinite(value)) return error.InvalidMapFloat;
    }
    return bytes;
}

pub fn byteGrid(in: *Reader, count: usize, max: u8) ![]const u8 {
    const bytes = try in.take(count);
    for (bytes) |value| if (value > max) return error.InvalidMapFlag;
    return bytes;
}

// The two directions have different strides. Reject duplicate, out-of-order
// and out-of-bounds gates before turning a packed edge into an array index.
pub fn gates(in: *Reader, count: usize, n: i64) ![]const u8 {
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
    var raw: Encoded = undefined;
    inline for (layer_names) |name| {
        const layer = @field(layers, name);
        const count = layer.count(h);
        @field(raw, name) = if (layer.max_byte) |max|
            try byteGrid(&in, count, max)
        else
            try floatGrid(&in, count);
        if (comptime std.mem.eql(u8, name, "bridge")) {
            for (raw.bridge) |b| switch (b) {
                0, 1, 2, 3, 5, 6, 7, 9, 13 => {},
                else => return error.InvalidBridge,
            };
        }
    }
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
    var corners = try packedGrid(raw.heights);
    defer corners.deinit();
    m.water_level = h.level;
    if (!m.setHeights(&corners, h.n, h.cell)) return error.InvalidMapDimensions;
    if (!m.setCells(h.n, raw.water, raw.path, raw.road, raw.track, raw.mid, raw.bridge, raw.tree, raw.bollard, raw.built, try aligned(f32, a, raw.deck)))
        return error.InvalidMapDimensions;
    var trash = try packedGrid(raw.litter);
    defer trash.deinit();
    var grass = try packedGrid(raw.cuts);
    defer grass.deinit();
    if (!m.upkeep.setLitter(&trash) or !m.upkeep.setCuts(&grass, h.blocks(), h.block_size, h.grow_days, h.untidy_from, h.untidy_full))
        return error.InvalidMapUpkeep;
    if (!m.setFences(try aligned(f32, a, raw.hp_h), try aligned(f32, a, raw.hp_v), raw.kind_h, raw.kind_v)) return error.InvalidMapDimensions;
    m.setGates(try aligned(i64, a, hand));
    for (std.mem.bytesAsSlice(i64, opened)) |bits| {
        const e = std.mem.littleToNative(i64, bits);
        const dir = e >> 24;
        const at = ((e >> 12) & 0xfff) * (dir + h.n) + (e & 0xfff);
        m.setGateOpen(dir, at, true);
    }
    m.regionsStale(h.entrance, h.entrance2, try aligned(i32, a, links));
    m.settle();
    try sample(m, h, probes[0..h.probes], bytes, author);
    m.markBaked();
}

/// Record (`author`) or check the probes of a settled map.
pub fn sample(m: *const Map, h: Header, probes: []const Probe, bytes: anytype, comptime author: bool) !void {
    var output = if (author) std.Io.Writer.fixed(bytes[bytes.len - h.probes * @sizeOf(Probe) ..]) else {};
    for (probes) |p| {
        const cx = p.at % h.n;
        const cz = p.at / h.n;
        const x = (@as(f64, @floatFromInt(cx)) + 0.25) * h.cell;
        const z = (@as(f64, @floatFromInt(cz)) + 0.75) * h.cell;
        const got = Probe{ .at = p.at, .region = @intCast(m.regionAt(cx, cz)), .ground = m.groundY(x, z), .road = m.roadY(x, z) };
        if (author) {
            try output.writeStruct(got, .little);
        } else if (!std.meta.eql(p, got)) return error.MapProbeMismatch;
    }
}

pub const patch = @import("world_patch.zig").patch;
pub const same = @import("world_patch.zig").same;

test {
    _ = @import("world_test.zig");
    _ = @import("world_patch.zig");
}
