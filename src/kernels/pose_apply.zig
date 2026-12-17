//! The limb tracks and rest transforms of one dinosaur model. The game and
//! the standalone viewer share the blend and every bone write. Each host
//! supplies its own clip sampling, quaternion math and skeleton storage.
const Pose = @import("pose.zig").Pose;
pub const V3 = @import("storage.zig").host.Vector3;
pub const Quat = [4]f32; // x, y, z, w
pub const Property = enum { rotation, position, scale };
const identity: Quat = .{ 0, 0, 0, 1 };

pub fn vec(v: []const f64) V3 {
    return .{ .x = @floatCast(v[0]), .y = @floatCast(v[1]), .z = @floatCast(v[2]) };
}

fn scale(k: f32) V3 {
    return .{ .x = k, .y = k, .z = k };
}

fn lerp(a: V3, b: V3, weight: f32) V3 {
    return .{
        .x = a.x + (b.x - a.x) * weight,
        .y = a.y + (b.y - a.y) * weight,
        .z = a.z + (b.z - a.z) * weight,
    };
}

pub const Rig = struct {
    lengths: [2]f64 = undefined,
    body_rest: V3 = undefined,
    bones: [9]i64 = undefined, // body, neck1, neck2, head, jaw, tail1..4
    kids: []const [1]f64 = &.{},
    arms: []const [2]f64 = &.{},
    legs: []const [5]f64 = &.{},
    slides: []const [6]f64 = &.{},
    rest: []const [8]f64 = &.{},

    /// A turn in model space, applied relative to the local rest rotation.
    fn turn(self: *const Rig, comptime Host: type, sk: anytype, bone: i64, q: Quat) void {
        if (bone < 0) return;
        const r = self.rest[@intCast(bone)];
        const local: Quat = .{ @floatCast(r[0]), @floatCast(r[1]), @floatCast(r[2]), @floatCast(r[3]) };
        const g: Quat = .{ @floatCast(r[4]), @floatCast(r[5]), @floatCast(r[6]), @floatCast(r[7]) };
        const inverse: Quat = .{ -g[0], -g[1], -g[2], g[3] };
        Host.write(sk, .rotation, bone, Host.mul(local, Host.mul(Host.mul(inverse, q), g)));
    }

    pub fn apply(self: *const Rig, comptime Host: type, sk: anytype, walk: anytype, run: @TypeOf(walk), p: *const Pose, neck: f64, tail: f64) void {
        const walk_s = p.cycle * self.lengths[0];
        const run_s = p.cycle * self.lengths[1];
        const unlean = Host.pitch(-p.body_pitch);
        // Remove the body's lean at the thigh to keep a runner's leading
        // foot above ground. Swimming overrides the entire leg rotation.
        for (self.legs) |leg| {
            var q: Quat = undefined;
            if (p.swim) {
                q = Host.pitch(leg[3] * 0.22 + @sin(p.time * 2.2 + leg[0]) * 0.09);
            } else {
                q = Host.sample(Quat, walk, leg[1], walk_s);
                if (p.running > 0) q = Host.slerp(q, Host.sample(Quat, run, leg[2], run_s), p.running);
                if (leg[4] != 0) q = Host.mul(unlean, q);
                q = Host.slerp(Host.slerp(identity, q, p.striding), Host.pitch(leg[3]), p.crouch);
            }
            Host.write(sk, .rotation, @intFromFloat(leg[0]), q);
        }
        for (self.slides) |leg| {
            var at = Host.sample(V3, walk, leg[1], walk_s);
            if (p.running > 0 and leg[2] >= 0) at = lerp(at, Host.sample(V3, run, leg[2], run_s), @floatCast(p.running));
            const pos = lerp(vec(leg[3..]), at, @floatCast(p.striding * (1.0 - p.crouch)));
            Host.write(sk, .position, @intFromFloat(leg[0]), pos);
        }

        const b = self.bones;
        const breathe: f32 = @floatCast(p.breathe);
        Host.write(sk, .scale, b[0], scale(breathe));
        for (self.kids) |kid| Host.write(sk, .scale, @intFromFloat(kid[0]), scale(1.0 / breathe));
        var body = self.body_rest;
        body.x += @floatCast(p.sway);
        body.y += @floatCast(p.body_y);
        Host.write(sk, .position, b[0], body);
        self.turn(Host, sk, b[0], Host.euler(p.body, 0));
        self.turn(Host, sk, b[1], Host.euler(p.neck1, neck));
        self.turn(Host, sk, b[2], Host.euler(p.neck2, 0));
        self.turn(Host, sk, b[3], Host.euler(p.head, 0));
        self.turn(Host, sk, b[4], Host.pitch(p.jaw_open));
        for (p.tail, 0..) |angles, k| self.turn(Host, sk, b[5 + k], Host.euler(angles, if (k == 0) tail else 0));
        for (self.arms, 0..) |arm, k| self.turn(Host, sk, @intFromFloat(arm[0]), Host.pitch(p.arm(k, arm[1])));
    }
};
