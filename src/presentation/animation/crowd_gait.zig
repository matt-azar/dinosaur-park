//! A human walk for the crowd's rigged meshes (item-195, tools/people/crowd.py).
//!
//! Each rigged crowd mesh is bound in the pose the crowd stands in, so with
//! no movement its skin is the identity and the person looks exactly as the
//! shader crowd draws them. Walking plays motion-captured strides
//! (`crowd_walks.bin`, made from the CMU Graphics Lab Motion Capture Database
//! by tools/people/walks.py) on the crowd's own phase and stride
//! (`people.Motion`), so the steps keep the crowd's cadence and a person who
//! changes model mid-step keeps their feet. Each person has a walker: one
//! actor's takes from slow to brisk and a run, picked by age, build and the
//! person's gait seed, blended by stride length.
//! Units are meters and radians, +Y up and +Z ahead.
const std = @import("std");
const data = @import("../../core/assets/model_data.zig");
const Vec = data.Vec;
const Mat4 = data.Mat4;

/// A rotation and translation: `p' = r * p + t`, `r` by rows.
const Affine = struct {
    r: [3]Vec = .{ .{ 1, 0, 0 }, .{ 0, 1, 0 }, .{ 0, 0, 1 } },
    t: Vec = .{ 0, 0, 0 },

    fn apply(a: Affine, p: Vec) Vec {
        var out: Vec = undefined;
        for (0..3) |i| out[i] = a.r[i][0] * p[0] + a.r[i][1] * p[1] + a.r[i][2] * p[2] + a.t[i];
        return out;
    }

    fn then(a: Affine, b: Affine) Affine {
        // a after b: a.r * b.r, a.r * b.t + a.t.
        var out: Affine = .{};
        for (0..3) |i| {
            for (0..3) |j| out.r[i][j] = a.r[i][0] * b.r[0][j] + a.r[i][1] * b.r[1][j] + a.r[i][2] * b.r[2][j];
        }
        out.t = a.apply(b.t);
        return out;
    }

    /// The turn `r` (by rows) about the point `at`.
    fn about(at: Vec, r: [3]Vec) Affine {
        var turn: Affine = .{ .r = r };
        const moved = turn.apply(at);
        turn.t = .{ at[0] - moved[0], at[1] - moved[1], at[2] - moved[2] };
        return turn;
    }

    fn mat4(a: Affine) Mat4 {
        return .{
            a.r[0][0], a.r[1][0], a.r[2][0], 0,
            a.r[0][1], a.r[1][1], a.r[2][1], 0,
            a.r[0][2], a.r[1][2], a.r[2][2], 0,
            a.t[0],    a.t[1],    a.t[2],    1,
        };
    }
};

const Quat = @Vector(4, f32);

/// The walks as tools/people/walks.py writes them (layout in its docstring).
const Walks = struct {
    bytes: []const u8,
    takes: u16,
    keys: u16,
    joints: u16,
    names: [max_driven][]const u8 = undefined,
    /// Where the first take starts, and each take's size in bytes.
    first: usize,
    take_size: usize,
    walker_at: [max_walkers]usize = undefined,
    walker_count: usize = 0,

    const max_driven = 32;
    const max_walkers = 32;

    fn parse(comptime bytes: []const u8) Walks {
        @setEvalBranchQuota(100_000);
        if (!std.mem.eql(u8, bytes[0..4], "CWK1")) @compileError("crowd_walks.bin: not CWK1");
        var w = Walks{
            .bytes = bytes,
            .takes = std.mem.readInt(u16, bytes[4..6], .little),
            .keys = std.mem.readInt(u16, bytes[6..8], .little),
            .joints = std.mem.readInt(u16, bytes[8..10], .little),
            .first = 0,
            .take_size = 0,
        };
        const walkers = std.mem.readInt(u16, bytes[10..12], .little);
        if (w.joints > max_driven or walkers > max_walkers) @compileError("crowd_walks.bin: too many joints or walkers");
        var at: usize = 12;
        for (0..w.joints) |j| {
            const len = bytes[at];
            w.names[j] = bytes[at + 1 .. at + 1 + len];
            at += 1 + len;
        }
        w.first = at;
        w.take_size = 4 + @as(usize, w.keys) * w.joints * 8 + @as(usize, w.keys) * 6;
        at += w.take_size * w.takes;
        for (0..walkers) |k| {
            w.walker_at[k] = at;
            at += 2 + bytes[at + 1];
        }
        w.walker_count = walkers;
        if (at != bytes.len) @compileError("crowd_walks.bin: wrong length");
        return w;
    }

    fn take(self: *const Walks, t: usize) []const u8 {
        return self.bytes[self.first + t * self.take_size ..][0..self.take_size];
    }

    /// The stride angle (`people.Motion.stride`) whose step length the take has.
    fn stride(self: *const Walks, t: usize) f32 {
        return @bitCast(std.mem.readInt(u32, self.take(t)[0..4], .little));
    }

    fn quat(self: *const Walks, t: usize, key: usize, joint: usize) Quat {
        const at = 4 + (key * self.joints + joint) * 8;
        const b = self.take(t)[at..][0..8];
        var q: Quat = undefined;
        inline for (0..4) |i| q[i] = @as(f32, @floatFromInt(std.mem.readInt(i16, b[2 * i ..][0..2], .little))) / 32767.0;
        return q;
    }

    fn pelvis(self: *const Walks, t: usize, key: usize) Vec {
        const at = 4 + @as(usize, self.keys) * self.joints * 8 + key * 6;
        const b = self.take(t)[at..][0..6];
        var v: Vec = undefined;
        inline for (0..3) |i| v[i] = @as(f32, @floatFromInt(std.mem.readInt(i16, b[2 * i ..][0..2], .little))) / 8192.0;
        return v;
    }

    fn walker(self: *const Walks, k: usize) struct { kind: Kind, takes: []const u8 } {
        const at = self.walker_at[k];
        return .{ .kind = @fromBackingInt(@intCast(self.bytes[at])), .takes = self.bytes[at + 2 ..][0..self.bytes[at + 1]] };
    }
};

const walks = Walks.parse(@embedFile("crowd_walks.bin"));

/// Who walks which way (the walker groups of tools/people/walks.py).
pub const Kind = enum(u8) { adult, senior, child, heavy };

fn nlerp(a: Quat, b_in: Quat, w: f32) Quat {
    const b = if (@reduce(.Add, a * b_in) < 0) -b_in else b_in;
    const m = a * @as(Quat, @splat(1 - w)) + b * @as(Quat, @splat(w));
    return m / @as(Quat, @splat(@sqrt(@reduce(.Add, m * m))));
}

/// `q` turned `k` times as far (k = 0 is no turn).
fn power(q_in: Quat, k: f32) Quat {
    const q = if (q_in[3] < 0) -q_in else q_in;
    const s = @sqrt(q[0] * q[0] + q[1] * q[1] + q[2] * q[2]);
    if (s < 1e-7) return .{ 0, 0, 0, 1 };
    const half = std.math.atan2(s, q[3]) * k;
    const f = @sin(half) / s;
    return .{ q[0] * f, q[1] * f, q[2] * f, @cos(half) };
}

/// Rows of the rotation matrix of a unit quaternion (x, y, z, w).
fn rows(q: Quat) [3]Vec {
    const x = q[0];
    const y = q[1];
    const z = q[2];
    const w = q[3];
    return .{
        .{ 1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w) },
        .{ 2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w) },
        .{ 2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y) },
    };
}

/// The stride where a person starts to break from a walk into the run.
const run_from = 0.48;

pub const Body = struct {
    count: usize,
    parent: [data.max_bones]?u16 = @splat(null),
    /// Where each joint is in the bind pose (the crowd's standing pose).
    at: [data.max_bones]Vec = undefined,
    /// The skeleton joint each recorded joint drives.
    driven: [Walks.max_driven]u16 = undefined,
    pelvis: u16,
    /// The hip joint's height: pelvis offsets are recorded in hip heights.
    hip: f32,

    pub fn init(bones: []const data.Bone) !Body {
        if (bones.len > data.max_bones) return error.InvalidCrowdSkeleton;
        const find = struct {
            fn f(list: []const data.Bone, name: []const u8) !u16 {
                for (list, 0..) |b, i| if (std.mem.eql(u8, b.name, name)) return @intCast(i);
                return error.InvalidCrowdSkeleton;
            }
        }.f;
        var body = Body{ .count = bones.len, .pelvis = try find(bones, "pelvis"), .hip = 0 };
        for (walks.names[0..walks.joints], 0..) |name, j| body.driven[j] = try find(bones, name);
        for (bones, 0..) |b, i| {
            // Parents come first, so one pass composes the chain.
            if (b.parent) |p| if (p >= i) return error.InvalidCrowdSkeleton;
            body.parent[i] = b.parent;
            // The bind pose is the inverse of the inverse bind matrix:
            // its position is -Rᵀ t (column-major storage).
            const m = b.inverse_bind;
            for (0..3) |c| {
                var sum: f32 = 0;
                for (0..3) |row| sum += m[4 * c + row] * m[12 + row];
                body.at[i][c] = -sum;
            }
        }
        body.hip = @max(0.2, body.at[try find(bones, "thigh_l")][1]);
        return body;
    }

    /// The walker for a person: their age group and build pick the group,
    /// the gait seed (`look.x` bits 7-10) the actor within it.
    pub fn walker(kind: Kind, seed: u32) usize {
        var count: u32 = 0;
        for (0..walks.walker_count) |k| count += @intFromBool(walks.walker(k).kind == kind);
        if (count == 0) return 0;
        var pick = seed % count;
        for (0..walks.walker_count) |k| {
            if (walks.walker(k).kind != kind) continue;
            if (pick == 0) return k;
            pick -= 1;
        }
        unreachable;
    }

    /// The skin palette for a person at the crowd's leg `phase` (radians,
    /// `people.Motion.phase`) and thigh swing `stride`, walking as `walker`.
    pub fn pose(self: *const Body, walker_id: usize, phase: f64, stride_in: f64, out: []Mat4) void {
        std.debug.assert(out.len >= self.count);
        var turn: [data.max_bones]Affine = @splat(.{});
        const stride: f32 = @floatCast(@max(stride_in, 0));
        if (stride > 0) {
            const set = walks.walker(@min(walker_id, walks.walker_count - 1)).takes;
            // Two takes either side of this stride length, or the nearest
            // one played shorter or (a little) longer.
            var a: usize = 0;
            var b: usize = 0;
            var w: f32 = 0;
            var k: f32 = 1;
            const last = set.len - 1;
            if (stride <= walks.stride(set[0])) {
                k = stride / walks.stride(set[0]);
            } else if (stride >= walks.stride(set[last])) {
                a = last;
                b = last;
                k = @min(stride / walks.stride(set[last]), 1.25);
            } else if (stride >= walks.stride(set[last - 1])) {
                // Past the briskest walk: lengthen it, and only break into
                // the run near the crowd's own run (`posePerson`: 0.46 to 0.6).
                a = last - 1;
                b = last;
                const run = walks.stride(set[last]);
                w = std.math.clamp((stride - run_from) / (run - run_from), 0, 1);
                k = @min(stride / walks.stride(set[a]), 1.25) * (1 - w) + w;
            } else {
                b = 1;
                while (walks.stride(set[b]) < stride) b += 1;
                a = b - 1;
                w = (stride - walks.stride(set[a])) / (walks.stride(set[b]) - walks.stride(set[a]));
            }
            // The takes start where the crowd's right thigh (at negative X)
            // swings furthest forward: the crowd's phase π/2.
            const u = @mod((phase - std.math.pi / 2.0) / std.math.tau, 1.0);
            const x: f32 = @floatCast(u * @as(f64, @floatFromInt(walks.keys)));
            const k0: usize = @min(@as(usize, @intFromFloat(@floor(x))), walks.keys - 1);
            const k1 = (k0 + 1) % walks.keys;
            const f = x - @floor(x);
            const ta = set[a];
            const tb = set[b];
            for (0..walks.joints) |j| {
                const qa = nlerp(walks.quat(ta, k0, j), walks.quat(ta, k1, j), f);
                const qb = nlerp(walks.quat(tb, k0, j), walks.quat(tb, k1, j), f);
                const q = power(nlerp(qa, qb, w), k);
                const i = self.driven[j];
                turn[i] = Affine.about(self.at[i], rows(q));
            }
            // The pelvis sways, surges and sinks to keep the feet on the ground.
            const pa = [2]Vec{ walks.pelvis(ta, k0), walks.pelvis(ta, k1) };
            const pb = [2]Vec{ walks.pelvis(tb, k0), walks.pelvis(tb, k1) };
            for (0..3) |c| {
                const from_a = pa[0][c] + (pa[1][c] - pa[0][c]) * f;
                const from_b = pb[0][c] + (pb[1][c] - pb[0][c]) * f;
                turn[self.pelvis].t[c] += (from_a + (from_b - from_a) * w) * k * self.hip;
            }
        }

        var chain: [data.max_bones]Affine = undefined;
        for (0..self.count) |i| {
            chain[i] = if (self.parent[i]) |p| chain[p].then(turn[i]) else turn[i];
            out[i] = chain[i].mat4();
        }
    }
};

test "the walks file holds strides that grow along each walker, ending in a run" {
    try std.testing.expect(walks.walker_count >= 4);
    for (0..walks.walker_count) |k| {
        const set = walks.walker(k).takes;
        try std.testing.expect(set.len >= 2);
        for (set[1..], set[0 .. set.len - 1]) |next, prev| try std.testing.expect(walks.stride(next) > walks.stride(prev));
        // A walk is 0.3 to 0.5 rad of thigh swing, a run more.
        try std.testing.expect(walks.stride(set[set.len - 1]) > 0.5);
        for (set) |t| try std.testing.expect(t < walks.takes);
    }
    inline for (.{ Kind.adult, Kind.senior, Kind.child, Kind.heavy }) |kind| {
        try std.testing.expectEqual(kind, walks.walker(Body.walker(kind, 7)).kind);
    }
}

test "a crowd body needs the driven joints" {
    var bones: [3]data.Bone = .{
        .{ .name = "pelvis" },
        .{ .name = "thigh_l", .parent = 0, .inverse_bind = .{ 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, -0.1, -0.9, 0, 1 } },
        .{ .name = "thigh_r", .parent = 0 },
    };
    try std.testing.expectError(error.InvalidCrowdSkeleton, Body.init(&bones));
}

test "inverse bind positions and a zero stride give identity skins, walking keeps the root" {
    var bones: [data.max_bones]data.Bone = undefined;
    var count: usize = 0;
    // A chain of every driven joint under a root, each 5 cm above the last.
    bones[0] = .{ .name = "root", .inverse_bind = data.identity };
    count = 1;
    for (walks.names[0..walks.joints]) |name| {
        const y: f32 = 0.05 * @as(f32, @floatFromInt(count));
        bones[count] = .{ .name = name, .parent = @intCast(count - 1), .inverse_bind = .{ 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, -y, 0, 1 } };
        count += 1;
    }
    var has_thigh = false;
    for (bones[0..count]) |b| has_thigh = has_thigh or std.mem.eql(u8, b.name, "thigh_l");
    try std.testing.expect(has_thigh);
    const body = try Body.init(bones[0..count]);
    try std.testing.expectApproxEqAbs(@as(f32, 0.1), body.at[2][1], 1e-6);
    var out: [data.max_bones]Mat4 = undefined;
    body.pose(0, 1.0, 0, out[0..count]);
    for (out[0..count]) |m| {
        for (m, data.identity) |a, b| try std.testing.expectApproxEqAbs(b, a, 1e-5);
    }
    // Walking moves the joints but never the root.
    for (0..walks.walker_count) |k| {
        body.pose(k, 2.0, 0.42, out[0..count]);
        for (out[0], data.identity) |a, b| try std.testing.expectApproxEqAbs(b, a, 1e-6);
        var moved = false;
        for (out[1..count]) |m| {
            for (m, data.identity) |a, b| moved = moved or @abs(a - b) > 1e-3;
        }
        try std.testing.expect(moved);
    }
}

test "the pose is continuous across the loop and between takes" {
    var bones: [data.max_bones]data.Bone = undefined;
    bones[0] = .{ .name = "root", .inverse_bind = data.identity };
    var count: usize = 1;
    for (walks.names[0..walks.joints]) |name| {
        const y: f32 = 0.05 * @as(f32, @floatFromInt(count));
        bones[count] = .{ .name = name, .parent = 0, .inverse_bind = .{ 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, -y, 0, 1 } };
        count += 1;
    }
    const body = try Body.init(bones[0..count]);
    var a: [data.max_bones]Mat4 = undefined;
    var b: [data.max_bones]Mat4 = undefined;
    for (0..walks.walker_count) |k| {
        var phase: f64 = 0;
        var stride: f64 = 0.14;
        body.pose(k, phase, stride, a[0..count]);
        for (0..2000) |_| {
            phase += 0.01;
            stride = @min(stride + 0.0003, 0.7);
            body.pose(k, phase, stride, b[0..count]);
            for (a[0..count], b[0..count]) |x, y| {
                for (x, y) |p, q| try std.testing.expect(@abs(p - q) < 0.08);
            }
            a = b;
        }
    }
}
