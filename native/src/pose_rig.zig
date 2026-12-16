//! Godot adapter for the shared pose blend. Cache method binds, share the
//! imported rig data and keep every skeleton call on the main thread.
const gd = @import("gdext.zig");
const c = gd.c;
const Pose = @import("pose.zig").Pose;
const V3 = gd.Vector3;
const shared = @import("pose_apply.zig");
const Quat = shared.Quat;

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

    pub fn sample(comptime T: type, clip: gd.Object, index: f64, seconds: f64) T {
        const track: i64 = @intFromFloat(index);
        const backward: u8 = 0;
        const args = [_]c.GDExtensionConstTypePtr{ &track, &seconds, &backward };
        var result: T = undefined;
        call.?(if (T == Quat) sample_rotation else sample_position, clip.ptr, &args, &result);
        return result;
    }

    pub fn write(sk: gd.Object, comptime property: shared.Property, bone: i64, value: anytype) void {
        const method = switch (property) {
            .rotation => set_rotation,
            .position => set_position,
            .scale => set_scale,
        };
        const args = [_]c.GDExtensionConstTypePtr{ &bone, &value };
        call.?(method, sk.ptr, &args, null);
    }

    pub fn pitch(angle: f64) Quat {
        const right: V3 = .{ .x = 1 };
        var q: Quat = undefined;
        Engine.axis_angle.?(&q, &[_]c.GDExtensionConstTypePtr{ &right, &angle });
        return q;
    }

    pub fn euler(angles: [3]f64, bend: f64) Quat {
        const v = shared.vec(&.{ angles[0], angles[1] + bend, angles[2] });
        var q: Quat = undefined;
        Engine.from_euler.?(null, &[_]c.GDExtensionConstTypePtr{&v}, &q, 1);
        return q;
    }

    pub fn mul(a: Quat, b: Quat) Quat {
        var q: Quat = undefined;
        Engine.product.?(&a, &b, &q);
        return q;
    }

    pub fn slerp(a: Quat, b: Quat, weight: f64) Quat {
        var q: Quat = undefined;
        Engine.blend.?(@constCast(&a), &[_]c.GDExtensionConstTypePtr{ &b, &weight }, &q, 2);
        return q;
    }
};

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
    tracks: shared.Rig = .{},

    pub fn deinit(self: *Rig) void {
        if (self.data) |*data| data.deinit();
        self.* = .{};
    }

    pub fn configure(self: *Rig, data: *const gd.PackedFloat64Array) void {
        Engine.load();
        self.deinit();
        self.data = data.share();
        const a = self.data.?.items();
        const tracks = &self.tracks;
        if (a.len < 14) @panic("short pose rig header");
        tracks.lengths = a[0..2].*;
        tracks.body_rest = shared.vec(a[2..5]);
        for (&tracks.bones, a[5..14]) |*bone, value| bone.* = @intFromFloat(value);
        var reader = Reader{ .data = a[14..] };
        tracks.kids = reader.group(1);
        tracks.arms = reader.group(2);
        tracks.legs = reader.group(5);
        tracks.slides = reader.group(6);
        tracks.rest = reader.group(8);
        if (reader.data.len != 0) @panic("extra pose rig fields");
        // turn() indexes the rest table directly. Check every index once.
        for (tracks.bones) |bone| {
            if (bone >= tracks.rest.len) @panic("missing pose bone");
        }
        for (tracks.arms) |arm| {
            if (arm[0] >= @as(f64, @floatFromInt(tracks.rest.len))) @panic("missing arm bone");
        }
    }

    pub fn apply(self: *const Rig, sk: gd.Object, walk: gd.Object, run: gd.Object, p: *const Pose, neck: f64, tail: f64) void {
        self.tracks.apply(Engine, sk, walk, run, p, neck, tail);
    }
};
