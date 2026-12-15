//! One live skeleton. The two calls surround the park's fence queries:
//! first predict the unconstrained nose and tail, then apply both bends
//! while sampling the clips and writing all bones in one pass.
const gd = @import("gdext.zig");
const pose = @import("pose.zig");
const Rig = @import("pose_rig.zig").Rig;
const holds = @import("check.zig").holds;
const Floats = gd.PackedFloat64Array;

const Result = extern struct {
    state: pose.State,
    neck_at: f64,
    tail_at: f64,
    running: f64,
    striding: f64,
};

pub const PoseKernel = struct {
    pub const VERSION: i64 = 1;
    rig: Rig = .{},
    spare: Floats,
    pending: ?pose.Pose = null,

    pub fn init(self: *PoseKernel) void {
        self.* = .{ .spare = Floats.init() };
        self.spare.resize(@sizeOf(Result) / @sizeOf(f64));
    }

    pub fn deinit(self: *PoseKernel) void {
        self.rig.deinit();
        self.spare.deinit();
    }

    fn configure(self: *PoseKernel, rig: *const Floats) void {
        self.rig.configure(rig);
    }

    fn advance(self: *PoseKernel, current: *const Floats, inputs: *const Floats) Floats {
        const row = current.items();
        const values = inputs.items();
        holds(row.len == @sizeOf(Result) / 8, "DinoModel result width");
        holds(values.len == @sizeOf(pose.Input) / 8, "DinoModel input width");
        holds(self.pending == null, "previous pose applied");
        const prev: *const Result = @ptrCast(row.ptr);
        const input: *const pose.Input = @ptrCast(values.ptr);
        var state = prev.state;
        const p = pose.animate(&state, input.*);
        self.pending = p;

        // Exchange the two rows. The caller replaces its handle with the
        // returned one, leaving the old row free for the next frame.
        var out = self.spare;
        self.spare = current.share();
        const result: *Result = @ptrCast(out.itemsMut().ptr);
        result.* = .{ .state = state, .neck_at = p.neck_at, .tail_at = p.tail_at, .running = p.running, .striding = p.striding };
        return out;
    }

    fn apply(self: *PoseKernel, skeleton: gd.Object, walk: gd.Object, run: gd.Object, neck: f64, tail: f64) void {
        holds(self.pending != null, "pose advanced before applying");
        self.rig.apply(skeleton, walk, run, &self.pending.?, neck, tail);
        self.pending = null;
    }

    pub fn register() void {
        const n = "PoseKernel";
        gd.registerClass(PoseKernel, n);
        gd.registerMethod(PoseKernel, n, "configure", configure);
        gd.registerMethod(PoseKernel, n, "advance", advance);
        gd.registerMethod(PoseKernel, n, "apply", apply);
    }
};
