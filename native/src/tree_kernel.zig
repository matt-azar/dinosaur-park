//! TreeKernel: a chunk's trees as one surface in the engine's own vertex
//! layout (scripts/world/park_visuals.gd, "Near trees merged by chunk").
//!
//! The script could build the arrays itself and hand them to
//! `ArrayMesh.add_surface_from_arrays`, but the engine then converts every
//! vertex on the main thread: 7 ms for a chunk of 106,000 vertices in the
//! cloud, against under 1 ms to hand it the finished bytes
//! (`RenderingServer.mesh_add_surface`). So the bytes are written here, on the
//! worker thread that makes the mesh, exactly as the engine would write them
//! (`--treetest` compares the two).
//!
//! The layout (Godot 4.7, a surface with points, normals, one UV, CUSTOM0 as
//! four floats and an index; the engine adds a tangent to any surface with
//! normals):
//!   vertex data     every point (3 x f32), then every normal and tangent
//!                   (2 x u16 octahedral each)
//!   attribute data  per vertex: UV (2 x f32), CUSTOM0 (4 x f32: the tree's
//!                   root in the mesh's space, then its texture's layer, size
//!                   and turn packed in one whole number, `pack`)
//! (Godot 4.7's Compatibility renderer hands a shader only bytes / 4 values
//! of a CUSTOM channel: of four half floats the first two, of four bytes the
//! first. So only float channels arrive whole.)
//!   index data      u16, or u32 above 65,535 vertices (the script passes the
//!                   width the engine names: `mesh_surface_get_format_index_stride`)
//!
//! Pure: arrays in, one byte array out, no world, no engine call but the
//! arrays' own. Safe on any thread.
const std = @import("std");
const gd = @import("gdext.zig");

const Floats = gd.PackedFloat32Array;
const Ints = gd.PackedInt32Array;
const Bytes = gd.PackedByteArray;

/// Floats a model vertex takes in `model_f`: point, normal, UV.
const VF = 8;
/// Ints a model slot takes in the header of `model_i`.
const SLOT = 7;
/// Bytes of attribute data a vertex: UV, CUSTOM0.
const ATTR = 24;
/// Floats a tree takes in `trees`: its model slot, the three rows of its
/// basis, its origin and its turn.
const TF = 14;

pub const TreeKernel = struct {
    pub const VERSION: i64 = 2;
    unused: u8 = 0, // never zero-sized: the binding allocates @sizeOf(Class)

    pub fn init(_: *TreeKernel) void {}
    pub fn deinit(_: *TreeKernel) void {}

    /// The surface of the trees in `trees` (TF floats each) from the models
    /// in `model_f` (VF floats a vertex) and `model_i`: a header of SLOT ints
    /// a slot (first vertex, vertices, first index, indices, first simple
    /// index, simple indices, texture layer; the index lists follow the
    /// header, in a model's own vertex numbers), with `levels` levels of
    /// detail: at level l a tree is drawn with its simple list where bit l of
    /// `simple_masks[slot]` is set. A tree's size is the length of its
    /// basis's first column.
    ///
    /// The answer: a header of (8 + levels) i32 (vertex count, index count,
    /// the box's corners as f32 bits, the index count of each level), then the
    /// vertex data, the attribute data, the index data and each level's.
    /// Empty if the input is malformed.
    pub fn build(_: *TreeKernel, model_f: *const Floats, model_i: *const Ints, simple_masks: *const Ints, trees: *const Floats, levels: i64, index_stride: i64) Bytes {
        var out = Bytes.init();
        const mf = model_f.items();
        const mi = model_i.items();
        const masks = simple_masks.items();
        const tf = trees.items();
        const n_levels: usize = @intCast(@max(0, @min(levels, 8)));
        const wide = index_stride == 4;
        if (tf.len % TF != 0) return out;
        const n_trees = tf.len / TF;
        const n_slots = masks.len;
        if (mi.len < n_slots * SLOT) return out;

        // Counts first, so every block is written in place.
        var vc: usize = 0;
        var ic: usize = 0;
        var lc: [8]usize = @splat(0);
        var t: usize = 0;
        while (t < n_trees) : (t += 1) {
            const s = slotOf(tf, t, n_slots) orelse return out;
            const h = mi[s * SLOT ..][0..SLOT];
            vc += @intCast(h[1]);
            ic += @intCast(h[3]);
            var l: usize = 0;
            while (l < n_levels) : (l += 1) {
                const simple = (masks[s] >> @intCast(l)) & 1 != 0;
                lc[l] += @intCast(if (simple) h[5] else h[3]);
            }
        }
        const head = (8 + n_levels) * 4;
        const vbytes = vc * 20;
        const abytes = vc * ATTR;
        const istride: usize = if (wide) 4 else 2;
        var total = head + vbytes + abytes + ic * istride;
        var l0: usize = 0;
        while (l0 < n_levels) : (l0 += 1) total += lc[l0] * istride;
        out.resize(total);
        const dst = out.itemsMut();
        @memset(dst[0..head], 0);

        const points: [*]align(1) f32 = @ptrCast(dst[head..].ptr);
        const nt: [*]align(1) u16 = @ptrCast(dst[head + vc * 12 ..].ptr);
        const attrs = dst[head + vbytes ..];
        var lo = [3]f32{ std.math.inf(f32), std.math.inf(f32), std.math.inf(f32) };
        var hi = [3]f32{ -std.math.inf(f32), -std.math.inf(f32), -std.math.inf(f32) };

        // Index blocks: the whole list, then each level's.
        var at_index: usize = head + vbytes + abytes;
        var at_level: [8]usize = @splat(0);
        var cursor = at_index + ic * istride;
        var l1: usize = 0;
        while (l1 < n_levels) : (l1 += 1) {
            at_level[l1] = cursor;
            cursor += lc[l1] * istride;
        }

        var base: usize = 0;
        t = 0;
        while (t < n_trees) : (t += 1) {
            const s = slotOf(tf, t, n_slots).?;
            const h = mi[s * SLOT ..][0..SLOT];
            const v0: usize = @intCast(h[0]);
            const nv: usize = @intCast(h[1]);
            const row = tf[t * TF ..][0..TF];
            const r0 = row[1..4];
            const r1 = row[4..7];
            const r2 = row[7..10];
            const turn = row[13];
            const c = @cos(turn);
            const sn = @sin(turn);
            const size = @sqrt(r0[0] * r0[0] + r1[0] * r1[0] + r2[0] * r2[0]);
            const custom = [4]f32{ row[10], row[11], row[12], pack(h[6], size, turn) };
            var k: usize = 0;
            while (k < nv) : (k += 1) {
                const src = mf[(v0 + k) * VF ..][0..VF];
                const i = base + k;
                // As Transform3D.xform: each row of the basis dotted with the point, plus the origin.
                const p = [3]f32{
                    r0[0] * src[0] + r0[1] * src[1] + r0[2] * src[2] + row[10],
                    r1[0] * src[0] + r1[1] * src[1] + r1[2] * src[2] + row[11],
                    r2[0] * src[0] + r2[1] * src[1] + r2[2] * src[2] + row[12],
                };
                points[i * 3 + 0] = p[0];
                points[i * 3 + 1] = p[1];
                points[i * 3 + 2] = p[2];
                inline for (0..3) |a| {
                    lo[a] = @min(lo[a], p[a]);
                    hi[a] = @max(hi[a], p[a]);
                }
                // The normal turned with the tree (a turn about the vertical alone).
                const n = [3]f32{
                    c * src[3] + sn * src[5],
                    src[4],
                    -sn * src[3] + c * src[5],
                };
                const ne = octahedron(n);
                nt[i * 4 + 0] = unorm16(ne[0]);
                nt[i * 4 + 1] = unorm16(ne[1]);
                // The engine's own tangent for a surface without one.
                const te = dummyTangent(n);
                nt[i * 4 + 2] = unorm16(te[0]);
                nt[i * 4 + 3] = unorm16(te[1]);
                const a = attrs[i * ATTR ..][0..ATTR];
                std.mem.writeInt(u32, a[0..4], @bitCast(src[6]), .little);
                std.mem.writeInt(u32, a[4..8], @bitCast(src[7]), .little);
                inline for (0..4) |q| std.mem.writeInt(u32, a[8 + q * 4 ..][0..4], @bitCast(custom[q]), .little);
            }
            const own = mi[@intCast(h[2])..][0..@intCast(h[3])];
            const simple = mi[@intCast(h[4])..][0..@intCast(h[5])];
            at_index = putIndex(dst, at_index, own, base, wide);
            var l: usize = 0;
            while (l < n_levels) : (l += 1) {
                const use_simple = (masks[s] >> @intCast(l)) & 1 != 0;
                at_level[l] = putIndex(dst, at_level[l], if (use_simple) simple else own, base, wide);
            }
            base += nv;
        }

        const hd: [*]align(1) i32 = @ptrCast(dst.ptr);
        hd[0] = @intCast(vc);
        hd[1] = @intCast(ic);
        if (vc == 0) {
            lo = .{ 0, 0, 0 };
            hi = .{ 0, 0, 0 };
        }
        inline for (0..3) |a| {
            hd[2 + a] = @bitCast(lo[a]);
            hd[5 + a] = @bitCast(hi[a]);
        }
        var l2: usize = 0;
        while (l2 < n_levels) : (l2 += 1) hd[8 + l2] = @intCast(lc[l2]);
        return out;
    }

    pub fn register() void {
        const n = "TreeKernel";
        gd.registerClass(TreeKernel, n);
        gd.registerMethod(TreeKernel, n, "build", build);
    }
};

fn slotOf(tf: []const f32, t: usize, n_slots: usize) ?usize {
    const f = tf[t * TF];
    if (!(f >= 0) or f >= @as(f32, @floatFromInt(n_slots))) return null;
    return @intFromFloat(f);
}

fn putIndex(dst: []u8, at: usize, list: []const i32, base: usize, wide: bool) usize {
    var p = at;
    for (list) |v| {
        const x: u32 = @intCast(@as(i64, v) + @as(i64, @intCast(base)));
        if (wide) {
            std.mem.writeInt(u32, dst[p..][0..4], x, .little);
            p += 4;
        } else {
            std.mem.writeInt(u16, dst[p..][0..2], @intCast(x), .little);
            p += 2;
        }
    }
    return p;
}

/// Vector3.octahedron_encode, in f32 as the engine does it.
fn octahedron(v: [3]f32) [2]f32 {
    const sum = @abs(v[0]) + @abs(v[1]) + @abs(v[2]);
    const n = [3]f32{ v[0] / sum, v[1] / sum, v[2] / sum };
    var o: [2]f32 = undefined;
    if (n[2] >= 0.0) {
        o = .{ n[0], n[1] };
    } else {
        o = .{
            (1.0 - @abs(n[1])) * (if (n[0] >= 0.0) @as(f32, 1.0) else -1.0),
            (1.0 - @abs(n[0])) * (if (n[1] >= 0.0) @as(f32, 1.0) else -1.0),
        };
    }
    return .{ o[0] * 0.5 + 0.5, o[1] * 0.5 + 0.5 };
}

/// The tangent the engine writes for a surface that has normals and no
/// tangents (Vector3(n.z, -n.x, n.y).cross(n).normalized(), encoded by
/// Vector3.octahedron_tangent_encode with a positive sign).
fn dummyTangent(n: [3]f32) [2]f32 {
    const a = [3]f32{ n[2], -n[0], n[1] };
    var t = [3]f32{
        a[1] * n[2] - a[2] * n[1],
        a[2] * n[0] - a[0] * n[2],
        a[0] * n[1] - a[1] * n[0],
    };
    const len = @sqrt(t[0] * t[0] + t[1] * t[1] + t[2] * t[2]);
    if (len == 0) {
        t = .{ 0, 0, 0 };
    } else {
        t = .{ t[0] / len, t[1] / len, t[2] / len };
    }
    var e = octahedron(t);
    const bias: f32 = 1.0 / 32767.0;
    e[1] = @max(e[1], bias);
    e[1] = e[1] * 0.5 + 0.5;
    return e;
}

/// A tree's texture layer (0-7), size (in 128ths, 1-255) and turn (in
/// 4096ths of a full turn) as one whole number below 2^23, which a float
/// holds exactly: layer * 2^20 + size * 2^12 + turn. foliage_merged.gdshader
/// takes it apart. Worked in f64 as the script's reference is (--treetest).
fn pack(layer: i32, size: f32, turn: f32) f32 {
    const l: u32 = @intCast(std.math.clamp(layer, 0, 7));
    const g_f = @round(@as(f64, size) * 128.0);
    const g: u32 = if (g_f >= 1.0 and g_f <= 255.0) @intFromFloat(g_f) else if (g_f > 255.0) 255 else 1;
    const t_f = @round(@as(f64, turn) / std.math.tau * 4096.0);
    const t: u32 = if (t_f >= 0.0 and t_f < 4096.0) @intFromFloat(t_f) else 0;
    return @floatFromInt((l << 20) | (g << 12) | t);
}

/// As the engine stores a value in 0..1: CLAMP(x * 65535, 0, 65535), truncated.
fn unorm16(x: f32) u16 {
    const v = x * 65535.0;
    if (!(v > 0)) return 0;
    if (v >= 65535.0) return 65535;
    return @intFromFloat(v);
}
