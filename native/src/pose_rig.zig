//! Main-thread half of dinosaur posing. Sample the imported clips and write
//! the complete skeleton in one pass, before close-range foot placement.
const gd = @import("gdext.zig");
const c = gd.c;
const Pose = @import("pose.zig").Pose;
const V3 = gd.Vector3;
const Quat = [4]f32; // Godot order: x, y, z, w
const identity: Quat = .{ 0, 0, 0, 1 };

/// Same ptrcall cache as the animal mirror. Keep Godot's quaternion math
/// (including the small-angle branch of slerp) for exact clip blending.
const Engine = struct {
    var call: c.GDExtensionInterfaceObjectMethodBindPtrcall = null;
    var sample_rotation: c.GDExtensionMethodBindPtr = null;
    var sample_position: c.GDExtensionMethodBindPtr = null;
    var set_rotation: c.GDExtensionMethodBindPtr = null;
    var set_position: c.GDExtensionMethodBindPtr = null;
    var set_scale: c.GDExtensionMethodBindPtr = null;
    var from_euler: c.GDExtensionPtrBuiltInMethod = null;
    var blend: c.GDExtensionPtrBuiltInMethod = null;
    var axis_angle: c.GDExtensionPtrConstructor = null;
    var product: c.GDExtensionPtrOperatorEvaluator = null;

    fn load() void {
        if (call != null) return;
        call = gd.proc(c.GDExtensionInterfaceObjectMethodBindPtrcall, "object_method_bind_ptrcall");
        sample_rotation = gd.methodBind("Animation", "rotation_track_interpolate", 2915876792);
        sample_position = gd.methodBind("Animation", "position_track_interpolate", 3530011197);
        set_rotation = gd.methodBind("Skeleton3D", "set_bone_pose_rotation", 2823819782);
        set_position = gd.methodBind("Skeleton3D", "set_bone_pose_position", 1530502735);
        set_scale = gd.methodBind("Skeleton3D", "set_bone_pose_scale", 1530502735);
        const q = c.GDEXTENSION_VARIANT_TYPE_QUATERNION;
        const method = gd.proc(c.GDExtensionInterfaceVariantGetPtrBuiltinMethod, "variant_get_ptr_builtin_method");
        from_euler = method.?(q, &gd.name("from_euler"), 4053467903);
        blend = method.?(q, &gd.name("slerp"), 1773590316);
        axis_angle = gd.proc(c.GDExtensionInterfaceVariantGetPtrConstructor, "variant_get_ptr_constructor").?(q, 3);
        product = gd.proc(c.GDExtensionInterfaceVariantGetPtrOperatorEvaluator, "variant_get_ptr_operator_evaluator").?(c.GDEXTENSION_VARIANT_OP_MULTIPLY, q, q);
    }

    fn sample(comptime T: type, clip: gd.Object, index: f64, seconds: f64) T {
        const track: i64 = @intFromFloat(index);
        const backward: u8 = 0;
        const args = [_]c.GDExtensionConstTypePtr{ &track, &seconds, &backward };
        var result: T = undefined;
        call.?(if (T == Quat) sample_rotation else sample_position, clip.ptr, &args, &result);
        return result;
    }

    fn write(sk: gd.Object, method: c.GDExtensionMethodBindPtr, bone: i64, value: anytype) void {
        const args = [_]c.GDExtensionConstTypePtr{ &bone, &value };
        call.?(method, sk.ptr, &args, null);
    }
};

fn vec(v: []const f64) V3 {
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

fn pitch(angle: f64) Quat {
    const right: V3 = .{ .x = 1 };
    var q: Quat = undefined;
    Engine.axis_angle.?(&q, &[_]c.GDExtensionConstTypePtr{ &right, &angle });
    return q;
}

fn euler(angles: [3]f64, bend: f64) Quat {
    const v = vec(&.{ angles[0], angles[1] + bend, angles[2] });
    var q: Quat = undefined;
    Engine.from_euler.?(null, &[_]c.GDExtensionConstTypePtr{&v}, &q, 1);
    return q;
}

fn mul(a: Quat, b: Quat) Quat {
    var q: Quat = undefined;
    Engine.product.?(&a, &b, &q);
    return q;
}

fn slerp(a: Quat, b: Quat, weight: f64) Quat {
    var q: Quat = undefined;
    Engine.blend.?(@constCast(&a), &[_]c.GDExtensionConstTypePtr{ &b, &weight }, &q, 2);
    return q;
}

/// Length-prefixed groups in DinoModel's immutable rig description.
const Reader = struct {
    data: []const f64,

    fn group(self: *Reader, comptime width: usize) []const [width]f64 {
        if (self.data.len == 0) @panic("missing pose track count");
        const count = self.data[0];
        self.data = self.data[1..];
        const capacity: f64 = @floatFromInt(self.data.len / width);
        if (!(count >= 0 and count <= capacity and @floor(count) == count)) @panic("invalid pose track count");
        const n: usize = @intFromFloat(count);
        const rows = self.data[0 .. n * width];
        self.data = self.data[rows.len..];
        return @ptrCast(rows);
    }
};

pub const Rig = struct {
    // A handle keeps all the slices alive. The data is shared by every
    // dinosaur of this model, without storing scene pointers across frames.
    data: ?gd.PackedFloat64Array = null,
    lengths: [2]f64 = undefined,
    body_rest: V3 = undefined,
    bones: [9]i64 = undefined, // body, neck1, neck2, head, jaw, tail1..4
    kids: []const [1]f64 = &.{},
    arms: []const [2]f64 = &.{},
    legs: []const [5]f64 = &.{},
    slides: []const [6]f64 = &.{},
    rest: []const [8]f64 = &.{},

    pub fn deinit(self: *Rig) void {
        if (self.data) |*data| data.deinit();
        self.* = .{};
    }

    pub fn configure(self: *Rig, data: *const gd.PackedFloat64Array) void {
        Engine.load();
        self.deinit();
        self.data = data.share();
        const a = self.data.?.items();
        if (a.len < 14) @panic("short pose rig header");
        self.lengths = a[0..2].*;
        self.body_rest = vec(a[2..5]);
        for (&self.bones, a[5..14]) |*bone, value| bone.* = @intFromFloat(value);
        var reader = Reader{ .data = a[14..] };
        self.kids = reader.group(1);
        self.arms = reader.group(2);
        self.legs = reader.group(5);
        self.slides = reader.group(6);
        self.rest = reader.group(8);
        if (reader.data.len != 0) @panic("extra pose rig fields");
        // turn() indexes the rest table directly. Check every index once.
        for (self.bones) |bone| {
            if (bone >= self.rest.len) @panic("missing pose bone");
        }
        for (self.arms) |arm| {
            if (arm[0] >= @as(f64, @floatFromInt(self.rest.len))) @panic("missing arm bone");
        }
    }

    /// A turn in model space, applied relative to the local rest rotation.
    fn turn(self: *const Rig, sk: gd.Object, bone: i64, q: Quat) void {
        if (bone < 0) return;
        const r = self.rest[@intCast(bone)];
        const local: Quat = .{ @floatCast(r[0]), @floatCast(r[1]), @floatCast(r[2]), @floatCast(r[3]) };
        const g: Quat = .{ @floatCast(r[4]), @floatCast(r[5]), @floatCast(r[6]), @floatCast(r[7]) };
        const inverse: Quat = .{ -g[0], -g[1], -g[2], g[3] };
        Engine.write(sk, Engine.set_rotation, bone, mul(local, mul(mul(inverse, q), g)));
    }

    pub fn apply(self: *const Rig, sk: gd.Object, walk: gd.Object, run: gd.Object, p: *const Pose, neck: f64, tail: f64) void {
        const walk_s = p.cycle * self.lengths[0];
        const run_s = p.cycle * self.lengths[1];
        const unlean = pitch(-p.body_pitch);
        // Remove the body's lean at the thigh to keep a runner's leading
        // foot above ground. Swimming overrides the entire leg rotation.
        for (self.legs) |leg| {
            var q: Quat = undefined;
            if (p.swim) {
                q = pitch(leg[3] * 0.22 + @sin(p.time * 2.2 + leg[0]) * 0.09);
            } else {
                q = Engine.sample(Quat, walk, leg[1], walk_s);
                if (p.running > 0) q = slerp(q, Engine.sample(Quat, run, leg[2], run_s), p.running);
                if (leg[4] != 0) q = mul(unlean, q);
                q = slerp(slerp(identity, q, p.striding), pitch(leg[3]), p.crouch);
            }
            Engine.write(sk, Engine.set_rotation, @intFromFloat(leg[0]), q);
        }
        for (self.slides) |leg| {
            var at = Engine.sample(V3, walk, leg[1], walk_s);
            if (p.running > 0 and leg[2] >= 0) at = lerp(at, Engine.sample(V3, run, leg[2], run_s), @floatCast(p.running));
            const pos = lerp(vec(leg[3..]), at, @floatCast(p.striding * (1.0 - p.crouch)));
            Engine.write(sk, Engine.set_position, @intFromFloat(leg[0]), pos);
        }

        const b = self.bones;
        const breathe: f32 = @floatCast(p.breathe);
        Engine.write(sk, Engine.set_scale, b[0], scale(breathe));
        for (self.kids) |kid| Engine.write(sk, Engine.set_scale, @intFromFloat(kid[0]), scale(1.0 / breathe));
        var body = self.body_rest;
        body.x += @floatCast(p.sway);
        body.y += @floatCast(p.body_y);
        Engine.write(sk, Engine.set_position, b[0], body);
        self.turn(sk, b[0], euler(p.body, 0));
        self.turn(sk, b[1], euler(p.neck1, neck));
        self.turn(sk, b[2], euler(p.neck2, 0));
        self.turn(sk, b[3], euler(p.head, 0));
        self.turn(sk, b[4], pitch(p.jaw_open));
        for (p.tail, 0..) |angles, k| self.turn(sk, b[5 + k], euler(angles, if (k == 0) tail else 0));
        for (self.arms, 0..) |arm, k| self.turn(sk, @intFromFloat(arm[0]), pitch(p.arm(k, arm[1])));
    }
};
