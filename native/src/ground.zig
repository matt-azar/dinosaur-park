//! The ground's mesh: `Terrain._build_chunk` in the library (2026-12-13).
//! A chunk of up to `CHUNK` x `CHUNK` cells comes out as the five arrays the
//! script hands to `ArrayMesh.add_surface_from_arrays`: two triangles a cell,
//! six vertices each (not shared, as the script made them), with a smooth
//! normal, a tint, the ground textures' weights in UV and UV2.x, and in
//! UV2.y the code that tells the terrain shader what way (path, road, track,
//! crossing, verge) is laid on the cell and how it joins its neighbors.
//!
//! What lies on each cell is read off the map (`surface`, `ParkMap._cell_surface`),
//! and so are the bends of roads and tour track (`bendCode`, `ParkMap.bend_code`). The tint's
//! noise is the engine's (`FastNoiseLite`, seed 5): the script fills a grid of
//! it once a corner and passes it in.
//!
//! Every value is the script's to the bit: each step follows the GDScript
//! (`MapRef.ground_chunk`, scripts/map_ref.gd), in doubles where GDScript
//! computes in doubles and in 32-bit floats where it is a `Vector3`, `Vector2`
//! or `Color`. `--nativetest` compares every chunk of a map byte for byte.
//!
//! Threads: `build` only reads the map and writes its own output, so it may
//! run on any thread, as long as nothing writes the map meanwhile.
const std = @import("std");
const gd = @import("storage.zig").host;
const map_zig = @import("map.zig");
const Map = map_zig.Map;

/// Terrain.CHUNK: cells a side of a chunk.
pub const CHUNK: i64 = 32;

// Terrain.SURFACE_*: what lies on a cell.
pub const SURFACE_NONE: u8 = 0;
pub const SURFACE_PATH: u8 = 1;
pub const SURFACE_TRACK: u8 = 2;
pub const SURFACE_TREES: u8 = 3;
pub const SURFACE_WORN: u8 = 4;
pub const SURFACE_ROAD: u8 = 5;
pub const SURFACE_CROSSING: u8 = 6;
pub const SURFACE_BRIDGE: u8 = 7;
pub const SURFACE_HOLE: u8 = 8;

// Terrain.WAY_*: the kind of way in a cell's UV2.y code.
const WAY_PATH: i64 = 1;
const WAY_ROAD: i64 = 2;
const WAY_TRACK: i64 = 3;
const WAY_CROSSING: i64 = 4;
const WAY_VERGE: i64 = 6;

/// `build`'s options: what the script's Callables would have said.
pub const USE_SURFACE: i64 = 1; // `cell_surface` is set: the map says what lies on cells
pub const USE_BENDS: i64 = 2; // `cell_bend` is set: roads bend

/// ParkMap._cell_surface: what lies on cell (cx, cz), a SURFACE_* value.
/// Off the map: nothing.
pub fn surface(m: *const Map, cx: i64, cz: i64) u8 {
    if (!m.inBounds(cx, cz)) return SURFACE_NONE;
    const i = m.index(cx, cz);
    const b = m.bridge[i];
    const f = m.flags[i];
    if ((b & map_zig.BRIDGE_OVER) != 0) {
        // A footbridge over land: the road runs on under it, bare ground under its stairs.
        return if ((f & map_zig.ROAD) != 0) SURFACE_ROAD else SURFACE_NONE;
    }
    if (b != 0) return SURFACE_BRIDGE;
    if ((f & map_zig.ROAD) != 0) return if ((f & map_zig.PATH) != 0) SURFACE_CROSSING else SURFACE_ROAD;
    if ((f & map_zig.PATH) != 0) return SURFACE_PATH;
    if ((f & map_zig.TRACK) != 0) return SURFACE_TRACK;
    if ((f & map_zig.BUILT) != 0) return if (m.hole[i] != 0) SURFACE_HOLE else SURFACE_WORN;
    if (m.tree[i] != 0 and (f & map_zig.WATER) == 0) return SURFACE_TREES;
    return SURFACE_NONE;
}

// --- Bends (ParkMap.bend_code and what it calls) ------------------------------
// One curve for roads and tour track. A road bend is a 6x6 block (notch, four
// cells of road, a bare shoulder) and a track bend is the same block at span 4
// (notch, two cells of track, a bare shoulder). Codes:
//   road whole  1 + q*36 + iu*6 + iv, fillet 201 + the same (unchanged)
//   track whole 401 + q*16 + iu*4 + iv, fillet 601 + the same
// A road answer is never replaced by a track answer. MapRef.find_bend is the
// same rule in GDScript.

/// ParkMap._bend_kind: 1 plain road, 0 ground a curve may be drawn on, 2 anything else.
fn bendKind(m: *const Map, x: i64, z: i64) i64 {
    if (!m.inBounds(x, z)) return 2;
    const i = m.index(x, z);
    if (m.bridge[i] != 0) return 2;
    const f = m.flags[i];
    if ((f & map_zig.ROAD) != 0) return if ((f & map_zig.PATH) != 0) 2 else 1;
    return if ((f & (map_zig.PATH | map_zig.TRACK)) != 0) 2 else 0;
}

/// 1 plain track, 0 ground a track curve may be drawn on, 2 anything else
/// (a road, a path, a bridge, off the map). A road cell is never a track bend.
fn trackKind(m: *const Map, x: i64, z: i64) i64 {
    if (!m.inBounds(x, z)) return 2;
    const i = m.index(x, z);
    if (m.bridge[i] != 0) return 2;
    const f = m.flags[i];
    if ((f & (map_zig.ROAD | map_zig.PATH)) != 0) return 2;
    return if ((f & map_zig.TRACK) != 0) 1 else 0;
}

fn kindOf(m: *const Map, x: i64, z: i64, track: bool) i64 {
    return if (track) trackKind(m, x, z) else bendKind(m, x, z);
}

/// A whole road bend is a 6x6 block: notch at (0, 0), road on 1..4, shoulder on 5.
const BEND_N: i64 = 6;
const BEND_Q: i64 = 36; // BEND_N * BEND_N
const BEND_FILLET: i64 = 201;
/// A whole track bend is a 4x4 block: notch, track on 1..2, shoulder on 3.
const TRACK_N: i64 = 4;
const TRACK_Q: i64 = 16;
const TRACK_WHOLE: i64 = 401;
const TRACK_FILLET: i64 = 601;

fn shoulderBlocked(m: *const Map, x: i64, z: i64, k: i64, track: bool) bool {
    const top = m.n - 1;
    const bridged = m.bridge[m.index(std.math.clamp(x, 0, top), std.math.clamp(z, 0, top))] != 0;
    if (track) return k == 1 or bridged or m.isTrack(x, z);
    return k == 1 or bridged or m.isRoad(x, z);
}

fn isBendSpan(m: *const Map, gx: i64, gz: i64, sx: i64, sz: i64, span: i64, track: bool) bool {
    if (kindOf(m, gx, gz, track) != 0) return false;
    var iu: i64 = 0;
    while (iu < span) : (iu += 1) {
        var iv: i64 = 0;
        while (iv < span) : (iv += 1) {
            if (iu + iv == 0) continue;
            const x = gx + iu * sx;
            const z = gz + iv * sz;
            const k = kindOf(m, x, z, track);
            if (iu == span - 1 or iv == span - 1) {
                if (shoulderBlocked(m, x, z, k, track)) return false;
            } else if (k != 1) return false;
        }
    }
    return true;
}

fn trackMidAt(m: *const Map, x: i64, z: i64) bool {
    if (!m.inBounds(x, z)) return false;
    return (m.flags[m.index(x, z)] & map_zig.TRACK_MID) != 0;
}

/// 3 when the mid's line runs southwest-northeast (x - z), 12 northwest-southeast
/// (x + z), 0 when the mid is not a straight diagonal (an orthogonal neighbor,
/// both diagonals, or none).
fn diagonalAxis(m: *const Map, mx: i64, mz: i64) i64 {
    const orth = [_][2]i64{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } };
    for (orth) |d| {
        if (trackMidAt(m, mx + d[0], mz + d[1])) return 0;
    }
    const sw = trackMidAt(m, mx + 1, mz + 1) or trackMidAt(m, mx - 1, mz - 1);
    const nw = trackMidAt(m, mx + 1, mz - 1) or trackMidAt(m, mx - 1, mz + 1);
    if (sw == nw) return 0;
    return if (sw) 3 else 12;
}

fn pureDiagonalCell(m: *const Map, x: i64, z: i64) bool {
    var mx = x;
    var mz = z;
    if (!trackMidAt(m, x, z)) {
        if (trackMidAt(m, x - 1, z)) {
            mx = x - 1;
        } else if (trackMidAt(m, x, z - 1)) {
            mz = z - 1;
        } else if (trackMidAt(m, x - 1, z - 1)) {
            mx = x - 1;
            mz = z - 1;
        } else return false;
    }
    return diagonalAxis(m, mx, mz) != 0;
}

/// The three track cells of a fillet are steps of a straight diagonal, so the
/// radius-1 fillet would wave. The ribbon draws that run instead.
fn diagonalStair(m: *const Map, gx: i64, gz: i64, sx: i64, sz: i64) bool {
    return pureDiagonalCell(m, gx + sx, gz) and pureDiagonalCell(m, gx, gz + sz) and pureDiagonalCell(m, gx + sx, gz + sz);
}

const Ribbon = struct { other: i64 = 0, c: f64 = 0 };

/// The diagonal ribbon this cell belongs to, if its center is close to a
/// straight diagonal track line. `other` is 3 or 12 (the way code's nibble)
/// and `c` is the world-space line constant the shader subtracts.
fn ribbonOf(m: *const Map, x: i64, z: i64, cell: f64) Ribbon {
    var best = Ribbon{};
    var best_abs: f64 = 99.0;
    const px = (@as(f64, @floatFromInt(x)) + 0.5) * cell;
    const pz = (@as(f64, @floatFromInt(z)) + 0.5) * cell;
    var ox: i64 = -1;
    while (ox <= 2) : (ox += 1) {
        var oz: i64 = -1;
        while (oz <= 2) : (oz += 1) {
            const mx = x - ox;
            const mz = z - oz;
            if (!trackMidAt(m, mx, mz)) continue;
            const axis = diagonalAxis(m, mx, mz);
            if (axis == 0) continue;
            var line: f64 = 0;
            var sep: f64 = 0;
            if (axis == 3) {
                line = @as(f64, @floatFromInt(mx - mz)) * cell;
                sep = px - pz;
            } else {
                const wide = m.isTrack(mx + 1, mz) and m.isTrack(mx, mz + 1) and m.isTrack(mx + 1, mz + 1);
                const add: i64 = if (wide) 2 else 1;
                line = @as(f64, @floatFromInt(mx + mz + add)) * cell;
                sep = px + pz;
            }
            const perp = @abs(sep - line) / 1.41421356237 / cell;
            if (perp < best_abs) {
                best_abs = perp;
                best = .{ .other = axis, .c = line };
            }
        }
    }
    if (best_abs > 1.75) return .{};
    return best;
}

fn withOther(way: f64, other: i64) f64 {
    const bits: i64 = @intFromFloat(way);
    const joined = @mod(bits, 16);
    const id = @divTrunc(bits, 256);
    return @floatFromInt(id * 256 + other * 16 + joined);
}

fn findBend(m: *const Map, x: i64, z: i64, mine: i64, span: i64, whole_base: i64, fillet_base: i64, track: bool) i64 {
    const shoulder = span - 1;
    const inner = span - 2;
    const qn = span * span;
    var q: i64 = 0;
    while (q < 4) : (q += 1) {
        const sx: i64 = if ((q & 1) != 0) -1 else 1;
        const sz: i64 = if ((q & 2) != 0) -1 else 1;
        var iu: i64 = 0;
        while (iu < span) : (iu += 1) {
            var iv: i64 = 0;
            while (iv < span) : (iv += 1) {
                const outside = iu == shoulder or iv == shoulder;
                if ((iu == shoulder and iv == shoulder) or ((mine == 1) == (outside or iu + iv == 0))) continue;
                const gx = x - iu * sx;
                const gz = z - iv * sz;
                if (kindOf(m, gx + inner * sx, gz + inner * sz, track) != 1) continue;
                if (kindOf(m, gx + shoulder * sx, gz + inner * sz, track) == 1) continue;
                if (kindOf(m, gx + inner * sx, gz + shoulder * sz, track) == 1) continue;
                if (isBendSpan(m, gx, gz, sx, sz, span, track)) return whole_base + q * qn + iu * span + iv;
            }
        }
    }
    q = 0;
    while (q < 4) : (q += 1) {
        const sx: i64 = if ((q & 1) != 0) -1 else 1;
        const sz: i64 = if ((q & 2) != 0) -1 else 1;
        var k: i64 = 0;
        while (k < 3) : (k += 1) {
            const iu: i64 = if (k == 1) 1 else 0;
            const iv: i64 = if (k == 2) 1 else 0;
            if ((mine == 1) == (k == 0)) continue;
            const gx = x - iu * sx;
            const gz = z - iv * sz;
            if (kindOf(m, gx, gz, track) == 0 and kindOf(m, gx + sx, gz, track) == 1 and kindOf(m, gx, gz + sz, track) == 1 and kindOf(m, gx + sx, gz + sz, track) == 1) {
                if (track and diagonalStair(m, gx, gz, sx, sz)) continue;
                return fillet_base + q * qn + iu * span + iv;
            }
        }
    }
    return 0;
}

/// ParkMap.bend_code. 0 off the map, on a bridge, or where no bend matches.
/// Road codes are unchanged. Track is tried only when the cell is not a road bend.
pub fn bendCode(m: *const Map, x: i64, z: i64) i64 {
    if (!m.inBounds(x, z)) return 0;
    const mine = bendKind(m, x, z);
    if (mine != 2) {
        const road = findBend(m, x, z, mine, BEND_N, 1, BEND_FILLET, false);
        if (road != 0 or mine == 1) return road;
    }
    const track_mine = trackKind(m, x, z);
    if (track_mine == 2) return 0;
    return findBend(m, x, z, track_mine, TRACK_N, TRACK_WHOLE, TRACK_FILLET, true);
}

// --- The codes (Terrain._way_code, _lane_marks, _verge_code) --------------------

inline fn roadish(k: u8) bool {
    return k == SURFACE_ROAD or k == SURFACE_CROSSING;
}

/// Terrain._way_code: the UV2.y code of a path, road, crossing or track cell
/// from what lies on its four neighbors (west, east, north, south).
fn wayCode(kind: u8, w: u8, e: u8, nn: u8, s: u8) f64 {
    var way: i64 = WAY_PATH;
    switch (kind) {
        SURFACE_ROAD => way = WAY_ROAD,
        SURFACE_CROSSING => way = WAY_CROSSING,
        SURFACE_TRACK => way = WAY_TRACK,
        else => {},
    }
    var joined: i64 = 0;
    var other: i64 = 0;
    var bit: i64 = 1;
    const ks = [4]u8{ w, e, nn, s };
    if (way == WAY_CROSSING) {
        const rx = @as(i64, @intFromBool(w == SURFACE_ROAD)) + @intFromBool(e == SURFACE_ROAD);
        const rz = @as(i64, @intFromBool(nn == SURFACE_ROAD)) + @intFromBool(s == SURFACE_ROAD);
        const px = @as(i64, @intFromBool(w == SURFACE_PATH)) + @intFromBool(e == SURFACE_PATH);
        const pz = @as(i64, @intFromBool(nn == SURFACE_PATH)) + @intFromBool(s == SURFACE_PATH);
        const along_z = rz > rx or (rz == rx and px > pz);
        for (ks, 0..) |k, i| {
            if (k == SURFACE_ROAD and (i >= 2) == along_z) {
                joined |= bit;
            } else if (k == SURFACE_ROAD or k == SURFACE_PATH or k == SURFACE_CROSSING or k == SURFACE_BRIDGE) {
                other |= bit;
            }
            bit <<= 1;
        }
        return @floatFromInt((way + @as(i64, @intFromBool(along_z))) * 256 + other * 16 + joined);
    }
    for (ks) |k| {
        if (k == SURFACE_BRIDGE or k == SURFACE_CROSSING) {
            joined |= bit;
        } else if (way == WAY_PATH and k == SURFACE_PATH) {
            joined |= bit;
        } else if ((way == WAY_ROAD or way == WAY_CROSSING) and k == SURFACE_ROAD) {
            joined |= bit;
        } else if (way == WAY_TRACK and k == SURFACE_TRACK) {
            joined |= bit;
        } else if (way == WAY_CROSSING and k == SURFACE_PATH) {
            other |= bit;
        }
        bit <<= 1;
    }
    if (way == WAY_TRACK) {
        switch (joined) {
            7 => other = 4,
            11 => other = 8,
            13 => other = 1,
            14 => other = 2,
            else => {},
        }
    }
    return @floatFromInt(way * 256 + other * 16 + joined);
}

/// Terrain._verge_code: UV2.y for a grass, forest or worn cell.
fn vergeCode(w: u8, e: u8, nn: u8, s: u8) f64 {
    var joined: i64 = 0;
    var bit: i64 = 1;
    for ([4]u8{ w, e, nn, s }) |k| {
        if (k == SURFACE_ROAD or k == SURFACE_CROSSING) joined |= bit;
        bit <<= 1;
    }
    if (joined == 0) return 0.0;
    return @floatFromInt(WAY_VERGE * 256 + joined);
}

const Chunk = struct {
    m: *const Map,
    n: i64, // the terrain's cells a side
    surfaces: bool,

    /// Terrain._road_at: road (or a crossing) on a cell that may lie outside the chunk.
    fn roadAt(self: *const Chunk, cx: i64, cz: i64) bool {
        if (cx < 0 or cz < 0 or cx >= self.n or cz >= self.n or !self.surfaces) return false;
        return roadish(surface(self.m, cx, cz));
    }

    /// How many road cells in a row along (dx, dz), and this cell's index from
    /// the negative end. The walk stops at eight so a cross street is not the
    /// whole width of the road.
    fn roadSpan(self: *const Chunk, cx: i64, cz: i64, dx: i64, dz: i64) struct { n: i64, index: i64 } {
        var neg: i64 = 0;
        while (neg < 8 and self.roadAt(cx - (neg + 1) * dx, cz - (neg + 1) * dz)) neg += 1;
        var pos: i64 = 0;
        while (pos < 8 and self.roadAt(cx + (pos + 1) * dx, cz + (pos + 1) * dz)) pos += 1;
        return .{ .n = neg + pos + 1, .index = neg };
    }

    /// Terrain._lane_marks: markings for a cell of a road two or more cells wide.
    /// The line sits on the center of an odd span and on the shared edge of an
    /// even span. 3 or 12: through the middle (along z or along x). One bit
    /// (1 west, 2 east, 4 north, 8 south): the line on that edge. 15: no line.
    fn laneMarks(self: *const Chunk, kinds: []const u8, ki: usize, kw: usize, cx: i64, cz: i64) i64 {
        const w = roadish(kinds[ki - 1]);
        const e = roadish(kinds[ki + 1]);
        const nn = roadish(kinds[ki - kw]);
        const s = roadish(kinds[ki + kw]);
        const nw = roadish(kinds[ki - kw - 1]);
        const ne = roadish(kinds[ki - kw + 1]);
        const sw = roadish(kinds[ki + kw - 1]);
        const se = roadish(kinds[ki + kw + 1]);
        const count = @as(i64, @intFromBool(w)) + @intFromBool(e) + @intFromBool(nn) + @intFromBool(s);
        // An inside corner (a fillet, the crook of a bend): no straight dash.
        if (count == 2 and ((w and nn and nw) or (w and s and sw) or (e and nn and ne) or (e and s and se))) return 15;
        const zx = self.roadSpan(cx, cz, 0, 1);
        const xx = self.roadSpan(cx, cz, 1, 0);
        // Both ways wide and about the same: a junction, no line of its own.
        if (zx.n >= 3 and xx.n >= 3 and @abs(zx.n - xx.n) <= 1) return 0;
        const across_z = zx.n <= xx.n;
        const n = if (across_z) zx.n else xx.n;
        const index = if (across_z) zx.index else xx.index;
        if (n <= 1) return 0;
        const mid = if (across_z) @as(i64, 12) else 3;
        const pos_bit: i64 = if (across_z) 8 else 2;
        const neg_bit: i64 = if (across_z) 4 else 1;
        if (@mod(n, 2) == 1) return if (index == @divTrunc(n, 2)) mid else 15;
        if (index == @divTrunc(n, 2) - 1) return pos_bit;
        if (index == @divTrunc(n, 2)) return neg_bit;
        return 15;
    }
};

// --- Godot's math, as the script gets it -----------------------------------------

/// Math::is_equal_approx for doubles.
fn equalApprox(a: f64, b: f64) bool {
    if (a == b) return true;
    var tolerance = 0.00001 * @abs(a);
    if (tolerance < 0.00001) tolerance = 0.00001;
    return @abs(a - b) < tolerance;
}
/// CLAMP(v, lo, hi), as the engine's macro: NaN passes through as it does there.
inline fn clamp(v: f64, lo: f64, hi: f64) f64 {
    return if (v < lo) lo else if (v > hi) hi else v;
}
/// Math::smoothstep (GDScript's `smoothstep`).
fn smoothstep(from: f64, to: f64, s: f64) f64 {
    if (equalApprox(from, to)) {
        if (from <= to) return if (s <= from) 0.0 else 1.0;
        return if (s <= to) 1.0 else 0.0;
    }
    const t = clamp((s - from) / (to - from), 0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
}
/// Vector3::normalized, in 32-bit floats.
fn normalized(x: f32, y: f32, z: f32) gd.Vector3 {
    const l2 = x * x + y * y + z * z;
    if (l2 == 0) return .{};
    const l = @sqrt(l2);
    return .{ .x = x / l, .y = y / l, .z = z / l };
}
/// Terrain._hash01: every corner a little different.
fn hash01(x: i64, z: i64) f64 {
    var h: i64 = (x *% 73856093) ^ (z *% 19349663);
    h = (h ^ (h >> 13)) *% 1274126177;
    return @as(f64, @floatFromInt(h & 0xffff)) / 65535.0;
}
inline fn f32of(v: f64) f32 {
    return @floatCast(v);
}

/// Preserve MapRef's vertex encoding. Red minus blue carries dryness
/// (0..0.16), green carries the corner noise plus 0.05 times dryness.
/// The terrain shader reads those weights and gets the colors from Palette.
const tint_offset = [3]f32{ 0.43, 0.5, 0.43 };
const tint_span = [3]f32{ @as(f32, 0.62) - tint_offset[0], @as(f32, 0.55) - tint_offset[1], @as(f32, 0.46) - tint_offset[2] };

/// Where `build` puts the mesh: `w * d * 6` of each.
pub const Out = struct {
    verts: []gd.Vector3,
    normals: []gd.Vector3,
    colors: []gd.Color,
    uv: []gd.Vector2,
    uv2: []gd.Vector2,
};

/// Space for one chunk's working arrays (corners and the cells round it),
/// kept by the caller between chunks.
pub const Scratch = struct {
    kinds: [(CHUNK + 2) * (CHUNK + 2)]u8 = undefined,
    pos: [(CHUNK + 1) * (CHUNK + 1)]gd.Vector3 = undefined,
    nrm: [(CHUNK + 1) * (CHUNK + 1)]gd.Vector3 = undefined,
    col: [(CHUNK + 1) * (CHUNK + 1)][3]f32 = undefined,
    uv: [(CHUNK + 1) * (CHUNK + 1)]gd.Vector2 = undefined,
    rock: [(CHUNK + 1) * (CHUNK + 1)]f32 = undefined,
};

/// Terrain._build_chunk's arrays for the cells (x0, z0) to (x0 + w, z0 + d)
/// of a terrain `n` cells a side, `cell` meters each. `tint` is the engine
/// noise at every corner of the terrain ((n + 1) squared, index z * (n + 1) + x),
/// `water_level` Game.WATER_LEVEL, `options` USE_SURFACE and USE_BENDS. The
/// heights are the map's. False (and nothing written) if the sizes do not fit.
pub fn build(m: *const Map, sc: *Scratch, n: i64, cell: f64, x0: i64, z0: i64, w: i64, d: i64, tint: []const f32, water_level: f64, options: i64, out: Out) bool {
    if (w <= 0 or d <= 0 or w > CHUNK or d > CHUNK or x0 < 0 or z0 < 0 or x0 + w > n or z0 + d > n) return false;
    if (m.field.n != n or tint.len != @as(usize, @intCast((n + 1) * (n + 1)))) return false;
    const total: usize = @intCast(w * d * 6);
    if (out.verts.len != total or out.normals.len != total or out.colors.len != total or out.uv.len != total or out.uv2.len != total) return false;
    const ch = Chunk{ .m = m, .n = n, .surfaces = (options & USE_SURFACE) != 0 and m.n == n };
    const bends = (options & USE_BENDS) != 0 and ch.surfaces;
    const uw: usize = @intCast(w);
    const ud: usize = @intCast(d);
    // What covers each cell, with a one-cell border so corners can look around.
    const kw = uw + 2;
    const kinds = sc.kinds[0 .. kw * (ud + 2)];
    @memset(kinds, SURFACE_NONE);
    if (ch.surfaces) {
        for (0..ud + 2) |z| {
            for (0..kw) |x| {
                const cx = x0 + @as(i64, @intCast(x)) - 1;
                const cz = z0 + @as(i64, @intCast(z)) - 1;
                if (cx >= 0 and cz >= 0 and cx < n and cz < n) kinds[z * kw + x] = surface(m, cx, cz);
            }
        }
    }
    // Per corner: position, smooth normal, tint and how much dirt, sand and rock shows.
    const cw = uw + 1;
    const tw: usize = @intCast(n + 1);
    for (0..ud + 1) |z| {
        for (0..cw) |x| {
            const gx = x0 + @as(i64, @intCast(x));
            const gz = z0 + @as(i64, @intCast(z));
            const h = m.cornerHeight(gx, gz);
            const dx = m.cornerHeight(gx + 1, gz) - m.cornerHeight(gx - 1, gz);
            const dz = m.cornerHeight(gx, gz + 1) - m.cornerHeight(gx, gz - 1);
            const i = z * cw + x;
            sc.pos[i] = .{ .x = f32of(@as(f64, @floatFromInt(gx)) * cell), .y = f32of(h), .z = f32of(@as(f64, @floatFromInt(gz)) * cell) };
            sc.nrm[i] = normalized(f32of(-dx), f32of(2.0 * cell), f32of(-dz));
            const steep = @sqrt(dx * dx + dz * dz) / (2.0 * cell);
            const high = h - 24.0;
            sc.rock[i] = f32of(smoothstep(0.7, 1.15, steep + (if (0.0 > high) 0.0 else high) * 0.035));
            var trees: i64 = 0;
            for (0..4) |k| {
                if (kinds[(z + (k >> 1)) * kw + x + (k & 1)] == SURFACE_TREES) trees += 1;
            }
            const sand = 1.0 - smoothstep(water_level + 0.15, water_level + 0.75, h);
            sc.uv[i] = .{ .x = f32of(@as(f64, @floatFromInt(trees)) * 0.22), .y = f32of(sand) };
            const noise: f64 = tint[@as(usize, @intCast(gz)) * tw + @as(usize, @intCast(gx))];
            const dry = clamp((if (h < 30.0) h else 30.0) / 18.0 + noise * 0.45, 0.0, 1.0);
            const rnd = (hash01(gx, gz) - 0.5) * 0.1;
            const wt = f32of(dry);
            for (0..3) |k| {
                const t = tint_offset[k] + tint_span[k] * wt;
                sc.col[i][k] = f32of(@as(f64, t) + rnd);
            }
        }
    }
    const order = [6]usize{ 0, 1, cw + 1, 0, cw + 1, cw };
    var o: usize = 0;
    for (0..ud) |z| {
        for (0..uw) |x| {
            const ki = (z + 1) * kw + x + 1;
            const kind = kinds[ki];
            const base = z * cw + x;
            const cx = x0 + @as(i64, @intCast(x));
            const cz = z0 + @as(i64, @intCast(z));
            var way: f64 = 0.0;
            var bend: i64 = 0;
            var ribbon = Ribbon{};
            if (kind == SURFACE_PATH or kind == SURFACE_ROAD or kind == SURFACE_CROSSING or kind == SURFACE_TRACK) {
                way = wayCode(kind, kinds[ki - 1], kinds[ki + 1], kinds[ki - kw], kinds[ki + kw]);
                if (kind == SURFACE_ROAD) {
                    way += 16.0 * @as(f64, @floatFromInt(ch.laneMarks(kinds, ki, kw, cx, cz)));
                    if (bends) bend = bendCode(m, cx, cz);
                } else if (kind == SURFACE_TRACK and bends) {
                    bend = bendCode(m, cx, cz);
                    ribbon = ribbonOf(m, cx, cz, cell);
                    if (ribbon.other != 0) way = withOther(way, ribbon.other);
                }
            } else if (kind == SURFACE_NONE or kind == SURFACE_TREES or kind == SURFACE_WORN) {
                way = vergeCode(kinds[ki - 1], kinds[ki + 1], kinds[ki - kw], kinds[ki + kw]);
                if (bends and way > 0.0) {
                    bend = bendCode(m, cx, cz);
                } else if (bends and kind == SURFACE_NONE and way == 0.0) {
                    // A stair of a diagonal track leaves bare cells inside the
                    // band. The ribbon fills them; the shader keeps the grass
                    // outside the band.
                    ribbon = ribbonOf(m, cx, cz, cell);
                    if (ribbon.other != 0) way = @floatFromInt(ribbon.other * 16);
                }
            }
            way += 4096.0 * @as(f64, @floatFromInt(bend));
            // Road whole bends are 1..144. Fillets start at 201. Track whole
            // bends are 401..464 (fillets from 601). A code over 100 and under
            // 401 is still a road fillet (the old fillet base was 101).
            const curved = (bend > 0 and bend < BEND_FILLET and kind == SURFACE_ROAD) or (bend >= TRACK_WHOLE and bend < TRACK_FILLET and kind == SURFACE_TRACK) or ribbon.other != 0;
            const paved = kind == SURFACE_ROAD or kind == SURFACE_PATH or kind == SURFACE_CROSSING or kind == SURFACE_TRACK;
            for (0..6) |k| {
                // No ground where stairs go down through it (a building stands over the gap).
                const i = base + (if (kind == SURFACE_HOLE) 0 else order[k]);
                out.verts[o] = sc.pos[i];
                out.normals[o] = sc.nrm[i];
                var cu = sc.uv[i];
                var col = sc.col[i];
                var rock = sc.rock[i];
                if (paved) {
                    if (!curved) {
                        for (0..3) |c| col[c] = f32of(0.5 + (@as(f64, col[c]) - 0.5) * 0.25);
                    }
                    cu = .{ .x = 0, .y = 0 };
                    rock = 0.0;
                } else if (kind == SURFACE_WORN) {
                    const cux: f64 = cu.x;
                    cu.x = f32of(if (cux > 0.7) cux else 0.7);
                }
                if (ribbon.other != 0) cu = .{ .x = f32of(ribbon.c), .y = 0 };
                out.colors[o] = .{ .r = col[0], .g = col[1], .b = col[2], .a = 1.0 };
                out.uv[o] = cu;
                out.uv2[o] = .{ .x = rock, .y = f32of(way) };
                o += 1;
            }
        }
    }
    return true;
}
