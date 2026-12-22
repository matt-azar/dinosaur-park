//! Build the native map of an edited MAP1 section from the map of the section
//! it was edited from. Layers the edit left alone are shared with the old map
//! and the rest are copied and changed only where the bytes differ, so a tree
//! or fence edit costs about the size of what changed, not of the island. The
//! result is the map `world.finish` builds from the same bytes (`same`).
const std = @import("std");
const park = @import("park");
const world = @import("world.zig");
const Map = park.map.Map;
const Header = world.Header;
const Probe = world.Probe;
const Reader = std.Io.Reader;
const map_alloc = park.storage.host.allocator;
const Floats = park.storage.host.PackedFloat32Array;

/// Elements [lo, hi) of a layer that differ between two sections.
const Span = struct {
    lo: usize = 0,
    hi: usize = 0,

    fn empty(self: Span) bool {
        return self.lo >= self.hi;
    }
    fn join(a: Span, b: Span) Span {
        if (a.empty()) return b;
        if (b.empty()) return a;
        return .{ .lo = @min(a.lo, b.lo), .hi = @max(a.hi, b.hi) };
    }
};

const Lane = @Vector(32, u8);

fn firstDiff(a: []const u8, b: []const u8) ?usize {
    var i: usize = 0;
    while (i + 32 <= a.len) : (i += 32) {
        const x: Lane = a[i..][0..32].*;
        const y: Lane = b[i..][0..32].*;
        if (@reduce(.Or, x != y)) break;
    }
    while (i < a.len) : (i += 1) if (a[i] != b[i]) return i;
    return null;
}

fn lastDiff(a: []const u8, b: []const u8) usize {
    var end = a.len;
    while (end >= 32) : (end -= 32) {
        const x: Lane = a[end - 32 ..][0..32].*;
        const y: Lane = b[end - 32 ..][0..32].*;
        if (@reduce(.Or, x != y)) break;
    }
    while (end > 0) : (end -= 1) if (a[end - 1] != b[end - 1]) return end - 1;
    unreachable; // only called after firstDiff found one
}

fn diff(a: []const u8, b: []const u8, size: usize) Span {
    const first = firstDiff(a, b) orelse return .{};
    return .{ .lo = first / size, .hi = lastDiff(a, b) / size + 1 };
}

const LayerId = std.meta.FieldEnum(@TypeOf(world.layers));
const Spans = std.enums.EnumFieldStruct(LayerId, Span, .{});
const Bytes = std.enums.EnumFieldStruct(LayerId, []const u8, null);

inline fn float(bytes: []const u8, i: usize) f32 {
    return @bitCast(std.mem.readInt(u32, bytes[i * 4 ..][0..4], .little));
}

fn dupe(comptime T: type, values: []const T) []T {
    return map_alloc.dupe(T, values) catch @trap();
}

/// Set (or clear) the gate edges of a MAP1 gate list, as `Map.setGates`.
fn markGates(m: *Map, list: []const u8, value: u8) void {
    for (std.mem.bytesAsSlice(i64, list)) |bits| {
        const e = std.mem.littleToNative(i64, bits);
        const x = e & 0xfff;
        const z = (e >> 12) & 0xfff;
        const dir = (e >> 24) & 1;
        const at = if (dir == 0) z * m.n + x else z * (m.n + 1) + x;
        const g = if (dir == 0) m.gate_h else m.gate_v;
        if (at >= 0 and at < @as(i64, @intCast(g.len))) g[@intCast(at)] = value;
    }
}

const Tail = struct { hand: []const u8, opened: []const u8, links: []const u8, probes: [128]Probe, count: u32 };

/// Validate and split the variable lists and probes after the layers.
fn tail(in: *Reader, h: Header) !Tail {
    var out: Tail = undefined;
    out.hand = try world.gates(in, h.hand, h.n);
    out.opened = try world.gates(in, h.opened, h.n);
    out.links = try in.take(h.links * 4);
    const cells = h.n * h.n;
    for (std.mem.bytesAsSlice(u32, out.links)) |bits| {
        if (std.mem.littleToNative(u32, bits) >= cells) return error.InvalidBusLink;
    }
    out.count = h.probes;
    for (out.probes[0..h.probes]) |*p| {
        p.* = try in.takeStruct(Probe, .little);
        if (p.at >= cells or p.region < -1 or p.region >= cells or !std.math.isFinite(p.ground) or !std.math.isFinite(p.road))
            return error.InvalidMapProbe;
    }
    return out;
}

fn sameShape(a: Header, b: Header) bool {
    return a.n == b.n and a.cell == b.cell and a.level == b.level and a.probes == b.probes and a.block_size == b.block_size and
        a.grow_days == b.grow_days and a.untidy_from == b.untidy_from and a.untidy_full == b.untidy_full;
}

/// `world.finish` for `bytes`, an edit of `old_bytes`, which `old` was built
/// from and still matches (`Map.isBaked`). The caller owns an initialized
/// empty `next` and frees it with `next.releaseExcept(old)` while `old`
/// lives. Anything unusual (another size, a map changed by hand) takes the
/// whole rebuild. True when the sections differ in more than their probes,
/// null when that was not worked out (the whole rebuild).
pub fn patch(next: *Map, old: *Map, old_bytes: []const u8, bytes: []u8, alloc: std.mem.Allocator) !?bool {
    if (next.hasCells() or next.hasHeights()) return error.MapNotEmpty;
    if (bytes.len < @sizeOf(Header) or old_bytes.len < @sizeOf(Header)) {
        try world.finish(next, bytes, alloc);
        return null;
    }
    var in = Reader.fixed(bytes);
    const h = try in.takeStruct(Header, .little);
    try h.check(bytes.len);
    var old_in = Reader.fixed(old_bytes);
    const h0 = try old_in.takeStruct(Header, .little);
    if (!sameShape(h, h0) or std.meta.isError(h0.check(old_bytes.len)) or !old.isBaked() or old.regions_dirty or old.n != h.n or
        old.field.n != h.n or old.field.cell != h.cell or old.upkeep.litter_version != 1 or old.upkeep.blocks != h.blocks())
    {
        try world.finish(next, bytes, alloc);
        return null;
    }

    // The layers sit at the same offsets in both. Validate just what changed:
    // the rest is what `old` was built from.
    var spans: Spans = .{};
    var raw: Bytes = undefined;
    inline for (world.layer_names) |name| {
        const layer = @field(world.layers, name);
        const size = @sizeOf(layer.Element());
        const len = size * layer.count(h);
        const now = try in.take(len);
        const was = try old_in.take(len);
        @field(raw, name) = now;
        const span = diff(was, now, size);
        @field(spans, name) = span;
        if (!span.empty()) {
            var check = Reader.fixed(now[span.lo * size .. span.hi * size]);
            if (layer.max_byte) |max|
                _ = try world.byteGrid(&check, span.hi - span.lo, max)
            else
                _ = try world.floatGrid(&check, span.hi - span.lo);
            if (comptime std.mem.eql(u8, name, "bridge")) {
                for (now[span.lo..span.hi]) |b| switch (b) {
                    0, 1, 2, 3, 5, 6, 7, 9, 13 => {},
                    else => return error.InvalidBridge,
                };
            }
        }
    }
    const t = try tail(&in, h);
    const t0 = try tail(&old_in, h0);
    var changed = !std.mem.eql(u8, bytes[0..@sizeOf(Header)], old_bytes[0..@sizeOf(Header)]) or
        !std.mem.eql(u8, t.hand, t0.hand) or !std.mem.eql(u8, t.opened, t0.opened) or !std.mem.eql(u8, t.links, t0.links);
    inline for (world.layer_names) |name| changed = changed or !@field(spans, name).empty();

    next.* = old.*;
    next.spare_u8 = @splat(&.{});
    next.spare_i32 = @splat(&.{});
    old.moveSpares(next);
    errdefer {
        next.releaseExcept(old);
        next.init();
    }
    // Scratch and lists rebuilt below are never shared.
    next.stack = .{};
    next.links = .{};
    next.zone = &.{};
    next.zone_rev = -1;
    const n: usize = h.n;
    const nn = n * n;

    const ground = spans.heights;
    if (!ground.empty()) {
        next.heights = Floats.fromSlice(old.heights.items());
        const values = next.heights.itemsMut();
        for (ground.lo..ground.hi) |i| values[i] = float(raw.heights, i);
        next.field = .{ .heights = values, .n = h.n, .cell = h.cell };
    }

    const bits_span = spans.water.join(spans.path).join(spans.road).join(spans.track).join(spans.mid)
        .join(spans.bridge).join(spans.built).join(spans.bollard);
    var regions_changed = false;
    var water_changed = false;
    var sea_changed = false;
    if (!bits_span.empty()) {
        next.flags = dupe(u8, old.flags);
        for (bits_span.lo..bits_span.hi) |i| {
            var bits: u8 = 0;
            if (raw.water[i] != 0) bits |= park.map.WATER;
            if (raw.path[i] != 0) bits |= park.map.PATH;
            if (raw.road[i] != 0) bits |= park.map.ROAD;
            if (raw.track[i] != 0) bits |= park.map.TRACK;
            if (raw.built[i] != 0) bits |= park.map.BUILT;
            if (raw.bollard[i] != 0) bits |= park.map.BOLLARD;
            if (raw.mid[i] != 0) bits |= park.map.TRACK_MID;
            next.flags[i] = bits | Map.walkBit(bits, raw.bridge[i]);
        }
        for (old.flags[bits_span.lo..bits_span.hi], next.flags[bits_span.lo..bits_span.hi]) |was, now| {
            if (was != now) regions_changed = true;
            if ((was ^ now) & park.map.WATER != 0) water_changed = true;
        }
        if (water_changed) sea_changed = movesSea(old, next.flags, bits_span);
    }
    if (!spans.built.empty()) {
        next.hole = dupe(u8, old.hole);
        for (spans.built.lo..spans.built.hi) |i| next.hole[i] = @intFromBool(raw.built[i] == 2);
    }
    inline for (.{ "bridge", "tree" }) |name| {
        const span = @field(spans, name);
        if (!span.empty()) {
            @field(next, name) = dupe(u8, @field(old, name));
            @memcpy(@field(next, name)[span.lo..span.hi], @field(raw, name)[span.lo..span.hi]);
        }
    }
    if (!spans.bridge.empty()) regions_changed = true;
    if (!spans.deck.empty()) {
        next.deck = dupe(f32, old.deck);
        for (spans.deck.lo..spans.deck.hi) |i| next.deck[i] = float(raw.deck, i);
    }

    inline for (.{ .{ "litter", "litter" }, .{ "cuts", "cuts" } }) |pair| {
        const span = @field(spans, pair[0]);
        if (!span.empty()) {
            const grid = &@field(next.upkeep, pair[1]);
            grid.data = Floats.fromSlice(@field(old.upkeep, pair[1]).values);
            const values = grid.data.itemsMut();
            for (span.lo..span.hi) |i| values[i] = float(@field(raw, pair[0]), i);
            grid.values = values;
        }
    }

    inline for (.{ .{ "fence_h", "hp_h", "kind_h" }, .{ "fence_v", "hp_v", "kind_v" } }) |names| {
        const span = @field(spans, names[1]).join(@field(spans, names[2]));
        if (!span.empty()) {
            const edges = dupe(u8, @field(old, names[0]));
            const kinds = @field(raw, names[2]);
            for (span.lo..span.hi) |i| edges[i] = if (float(@field(raw, names[1]), i) > 0.0) kinds[i] +% 1 else park.map.FENCE_NONE;
            @field(next, names[0]) = edges;
            if (!std.mem.eql(u8, @field(old, names[0])[span.lo..span.hi], edges[span.lo..span.hi])) regions_changed = true;
        }
    }

    // Gates are no fences to an animal, so they leave the regions alone.
    if (!std.mem.eql(u8, t.hand, t0.hand)) {
        next.gate_h = dupe(u8, old.gate_h);
        next.gate_v = dupe(u8, old.gate_v);
        markGates(next, t0.hand, 0);
        markGates(next, t.hand, 1);
    }
    // The live map's open gates follow play (park_gates.zig). A new map
    // starts from the saved list, as `world.finish` does.
    next.open_h = next.takeSpare(u8, (n + 1) * n);
    next.open_v = next.takeSpare(u8, n * (n + 1));
    @memset(next.open_h, 0);
    @memset(next.open_v, 0);
    for (std.mem.bytesAsSlice(i64, t.opened)) |bits| {
        const e = std.mem.littleToNative(i64, bits);
        const dir = e >> 24;
        const at = ((e >> 12) & 0xfff) * (dir + h.n) + (e & 0xfff);
        next.setGateOpen(dir, at, true);
    }

    for (std.mem.bytesAsSlice(u32, t.links)) |bits| next.links.push(@bitCast(std.mem.littleToNative(u32, bits)));
    const gate = [2]i32{ cellOr(h.entrance, nn), cellOr(h.entrance2, nn) };
    if (!std.mem.eql(i32, &gate, &old.gate) or !std.mem.eql(i32, next.links.items(), old.links.items())) regions_changed = true;
    next.gate = gate;

    if (regions_changed) {
        // The flood writes every cell of these before reading any.
        next.region = next.takeSpare(i32, nn);
        next.reach = next.takeSpare(u8, nn);
        next.cells_flat = next.takeSpare(i32, nn);
        if (sea_changed) next.sea = next.takeSpare(u8, nn) else next.sea_known = true;
        next.infos = .{};
        next.shore_flat = .{};
        next.fresh_flat = .{};
        next.weak_at = .{};
        next.regions_dirty = true;
        next.settle();
    }
    try world.sample(next, h, t.probes[0..t.count], bytes, true);
    next.markBaked();
    return changed;
}

/// Whether a changed water cell was sea, touches it or lies on the map's
/// edge. A pond or lake that wets or dries elsewhere leaves the sea alone.
fn movesSea(old: *const Map, flags: []const u8, span: Span) bool {
    const n: usize = @intCast(old.n);
    for (span.lo..span.hi) |i| {
        if ((old.flags[i] ^ flags[i]) & park.map.WATER == 0) continue;
        const x = i % n;
        const z = i / n;
        if (x == 0 or z == 0 or x + 1 == n or z + 1 == n) return true;
        for ([_]usize{ i, i - 1, i + 1, i - n, i + n }) |j| if (old.sea[j] != 0) return true;
    }
    return false;
}

fn cellOr(i: i32, cells: usize) i32 {
    return if (i >= 0 and i < cells) i else -1;
}

/// The name of the first part of two settled maps that differs, or null when
/// they are the same map. Change counters and an unflooded zone are left out.
pub fn same(a: *Map, b: *Map) ?[]const u8 {
    a.settle();
    b.settle();
    if (a.n != b.n) return "n";
    if (a.water_level != b.water_level) return "water_level";
    if (!std.mem.eql(f32, a.heights.items(), b.heights.items())) return "heights";
    if (!std.mem.eql(f32, a.field.heights, b.field.heights) or a.field.n != b.field.n or a.field.cell != b.field.cell) return "field";
    if (!std.mem.eql(f32, a.upkeep.litter.values, b.upkeep.litter.values)) return "litter";
    if (!std.mem.eql(f32, a.upkeep.cuts.values, b.upkeep.cuts.values)) return "cuts";
    if (a.upkeep.litter_version != b.upkeep.litter_version or a.upkeep.blocks != b.upkeep.blocks or a.upkeep.block_size != b.upkeep.block_size or
        a.upkeep.grow_days != b.upkeep.grow_days or a.upkeep.untidy_from != b.upkeep.untidy_from or a.upkeep.untidy_full != b.upkeep.untidy_full)
        return "upkeep";
    inline for (.{ "flags", "bridge", "tree", "deck", "hole", "fence_h", "fence_v", "gate_h", "gate_v", "open_h", "open_v", "region", "sea", "reach" }) |name| {
        const T = @typeInfo(@TypeOf(@field(a, name))).pointer.child;
        if (!std.mem.eql(T, @field(a, name), @field(b, name))) return name;
    }
    if (a.zone_rev != -1 or b.zone_rev != -1) {
        if (!std.mem.eql(i32, a.zone, b.zone)) return "zone";
    }
    if (a.regions_dirty != b.regions_dirty) return "regions_dirty";
    if (!std.mem.eql(u64, &a.obstacles, &b.obstacles)) return "obstacles";
    if (a.largest != b.largest) return "largest";
    if (!std.mem.eql(i32, &a.gate, &b.gate)) return "gate";
    if (!std.mem.eql(i32, a.links.items(), b.links.items())) return "links";
    if (a.infos.len != b.infos.len) return "infos";
    var cells: usize = 0;
    for (a.infos.items(), b.infos.items()) |x, y| {
        if (!std.meta.eql(x, y)) return "infos";
        cells = @max(cells, x.cells_at + x.cells_len);
    }
    if (!std.mem.eql(i32, a.cells_flat[0..cells], b.cells_flat[0..cells])) return "cells_flat";
    inline for (.{ "shore_flat", "fresh_flat", "weak_at" }) |name| {
        if (!std.mem.eql(i32, @field(a, name).items(), @field(b, name).items())) return name;
    }
    return null;
}
