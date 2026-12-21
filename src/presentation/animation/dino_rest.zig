//! How each dinosaur lies: how far its body sinks until the belly is on
//! the ground, and how its tail and neck bend to lie along it. Worked out
//! once from the mesh, so a new model needs no figures of its own.
const std = @import("std");
const data = @import("../../core/assets/model_data.zig");
const math = @import("dino_math.zig");
const Vec = data.Vec;

pub const Lie = struct {
    /// Meters the body sinks, at the model's own size.
    drop: f64 = 0,
    /// Pitches for neck1, neck2 and head, and for the four tail joints.
    neck: [3]f64 = @splat(0),
    tail: [4]f64 = @splat(0),
    /// Pitches for a biped's upper arms and forearms, right and left alike.
    arm: [2]f64 = @splat(0),

    /// The hips stay at least this share of their height up, room for the
    /// folded legs.
    const fold = 0.24;

    pub fn init(bones: [9]i64, arms: []const [2]f64, joints: []const math.Joint, hip: f32, vertices: []const data.Vertex) Lie {
        var belly = hip;
        // The roots of the neck and tail belong to the trunk.
        for (vertices) |v| {
            const bone = owner(v);
            const root = (bone == bones[1] or bone == bones[5]) and
                @abs(v.position[2] - joints[@intCast(bone)].position[2]) < 0.15 * hip;
            if (bone == bones[0] or root) belly = @min(belly, v.position[1]);
        }
        const drop = std.math.clamp(belly, 0.3 * hip, (1 - fold) * hip);
        var out: Lie = .{ .drop = drop };
        // The neck comes down in one piece until the jaw touches. The tail
        // settles joint by joint and lies along the ground.
        bend(&out.neck, bones[1..5], true, &.{ .{ -0.2, 0.75 }, .{ -0.2, 0.5 }, .{ -0.4, 0.3 } }, joints, drop, 0.02 * hip, vertices);
        // It holds its head nearly level at the end of a lowered neck.
        out.neck[2] = @min(out.neck[2], @max(-0.8, -0.6 * (out.neck[0] + out.neck[1])));
        bend(&out.tail, bones[5..9], false, &.{ .{ -0.45, 0.05 }, .{ -0.45, 0.35 }, .{ -0.45, 0.35 }, .{ -0.45, 0.35 } }, joints, drop, 0.01 * hip, vertices);
        // Elbows drawn back a little, then the forearms lifted ahead of the
        // chest until the hands clear the ground.
        if (arms.len == 4) {
            out.arm[0] = 0.2;
            for (arms) |fore| {
                const id: i64 = @intFromFloat(fore[0]);
                const upper = for (arms) |a| {
                    if (a[0] < fore[0] and a[1] == fore[1]) break joints[@intFromFloat(a[0])].position;
                } else continue;
                const elbow = joints[@intCast(id)].position;
                const at = placed(elbow, upper, .{ upper[0], upper[1] - drop, upper[2] }, out.arm[0]);
                while (out.arm[1] > -1.2 and lowest(vertices, &.{id}, elbow, null, at, out.arm[0] + out.arm[1]) < 0.02 * hip) out.arm[1] -= 0.05;
            }
        }
        return out;
    }

    /// Bend each joint of a chain in turn until its own part of the mesh
    /// (or with `whole` all that hangs from it) comes to rest on the
    /// ground, or as far as the joint goes.
    fn bend(out: []f64, chain: []const i64, whole: bool, limits: []const [2]f64, joints: []const math.Joint, drop: f32, gap: f32, vertices: []const data.Vertex) void {
        var at = joints[@intCast(chain[0])].position;
        at[1] -= drop;
        var angle: f64 = 0;
        // Turning down lowers a part ahead of the body and lifts the tail.
        const down: f64 = if (at[2] >= joints[0].position[2]) 1 else -1;
        for (out, chain[0..out.len], 0..) |*turn, id, k| {
            const part = if (whole) chain[k..] else chain[k..][0..1];
            const origin = joints[@intCast(id)].position;
            const reach = if (k + 1 == chain.len) null else joints[@intCast(chain[k + 1])].position;
            var up = if (down > 0) limits[k][0] else limits[k][1];
            var low = if (down > 0) limits[k][1] else limits[k][0];
            if (lowest(vertices, part, origin, reach, at, angle + low) > gap) {
                up = low;
            } else for (0..12) |_| {
                const mid = (up + low) / 2;
                if (lowest(vertices, part, origin, reach, at, angle + mid) > gap) up = mid else low = mid;
            }
            turn.* = up;
            angle += up;
            if (reach) |next| at = placed(next, origin, at, angle);
        }
    }

    fn lowest(vertices: []const data.Vertex, part: []const i64, origin: Vec, reach: ?Vec, at: Vec, angle: f64) f32 {
        var y: f32 = if (reach) |next| placed(next, origin, at, angle)[1] else at[1];
        for (vertices) |v| {
            if (std.mem.findScalar(i64, part, owner(v)) != null) y = @min(y, placed(v.position, origin, at, angle)[1]);
        }
        return y;
    }
    /// How far to slide a folded leg's foot so its knee or elbow stays off
    /// the ground and its bones have room to fold: ahead for a hind foot,
    /// back for a front one (`way`). `lengths` are its two bones, and
    /// `grade` is how the ground rises that way.
    pub fn slide(from: Vec, foot: Vec, lengths: [2]f32, way: f32, grade: f32, clear: f32) f32 {
        if (fits(from, foot, lengths, way, 0, 0, clear)) return 0;
        var near: f32 = 0;
        var far = lengths[0] + lengths[1];
        for (0..12) |_| {
            const mid = (near + far) / 2;
            if (fits(from, foot, lengths, way, mid, mid * grade, clear)) far = mid else near = mid;
        }
        return far;
    }
    fn fits(from: Vec, foot: Vec, lengths: [2]f32, way: f32, shift: f32, climb: f32, clear: f32) bool {
        const y = foot[1] + climb - from[1];
        const z = (foot[2] - from[2]) * way + shift;
        const reach = @sqrt(y * y + z * z);
        // As `math.reachLimb` limits it.
        const least = @abs(lengths[0] - lengths[1]) + 0.01 * @min(lengths[0], lengths[1]);
        if (reach < @max(0.05, least)) return false;
        const d = @min(reach, lengths[0] + lengths[1]);
        const along = (lengths[0] * lengths[0] - lengths[1] * lengths[1] + d * d) / (2 * d);
        const out = @sqrt(@max(0, lengths[0] * lengths[0] - along * along));
        return from[1] + (y * along + z * out) / reach >= clear + climb;
    }
    fn placed(v: Vec, origin: Vec, at: Vec, angle: f64) Vec {
        const c: f32 = @floatCast(@cos(angle));
        const s: f32 = @floatCast(@sin(angle));
        const y = v[1] - origin[1];
        const z = v[2] - origin[2];
        return .{ at[0] + v[0] - origin[0], at[1] + y * c - z * s, at[2] + y * s + z * c };
    }
    fn owner(v: data.Vertex) i64 {
        var best: usize = 0;
        for (v.weights, 0..) |w, i| if (w > v.weights[best]) {
            best = i;
        };
        return v.joints[best];
    }
};
