//! GuestKernel: where and how every guest is drawn. It keeps a row of numbers
//! a guest (guests.zig), steps one guest's drawn place when the script asks
//! (`present`, once a guest a frame) and fills the MultiMesh buffers for all
//! of them at once (`render`). The GDScript it stands in for is `GuestDraw`
//! (scripts/entities/guest_draw.gd), the reference and the fallback.
const gd = @import("gdext.zig");
const g = @import("guests.zig");
const HeightField = @import("height_field.zig").HeightField;

const MAX_VARIANTS = 64;

pub const GuestKernel = struct {
    pub const VERSION: i64 = 2;

    rows: gd.PackedFloat64Array, // g.ROW numbers a slot
    slots: usize,
    free_from: usize, // no free slot below this
    heights: gd.PackedFloat32Array,
    bridge: gd.PackedByteArray,
    ground: g.Ground,
    gait: g.Gait,
    buffers: [MAX_VARIANTS]gd.PackedFloat32Array,
    blobs: gd.PackedFloat32Array,

    pub fn init(self: *GuestKernel) void {
        self.rows = gd.PackedFloat64Array.init();
        self.slots = 0;
        self.free_from = 0;
        self.heights = gd.PackedFloat32Array.init();
        self.bridge = gd.PackedByteArray.init();
        self.ground = .{};
        self.gait = .{};
        for (&self.buffers) |*b| b.* = gd.PackedFloat32Array.init();
        self.blobs = gd.PackedFloat32Array.init();
    }
    pub fn deinit(self: *GuestKernel) void {
        self.rows.deinit();
        self.heights.deinit();
        self.bridge.deinit();
        for (&self.buffers) |*b| b.deinit();
        self.blobs.deinit();
    }

    fn row(self: *GuestKernel, id: i64) ?[]f64 {
        if (id < 0 or @as(usize, @intCast(id)) >= self.slots) return null;
        const o = @as(usize, @intCast(id)) * g.ROW;
        return self.rows.itemsMut()[o .. o + g.ROW];
    }

    /// Gait's constants: LEG, WALK_SWING, RUN_SWING, WALK_PACE, RUN_PACE.
    pub fn setGait(self: *GuestKernel, leg: f64, walk_swing: f64, run_swing: f64, walk_pace: f64, run_pace: f64) void {
        self.gait = .{ .leg = leg, .walk_swing = walk_swing, .run_swing = run_swing, .walk_pace = walk_pace, .run_pace = run_pace };
    }
    /// The terrain's corner heights and the map's bridge cells (shared, copy
    /// on write: hand them over again after either changes).
    pub fn setGround(self: *GuestKernel, heights: *const gd.PackedFloat32Array, bridge: *const gd.PackedByteArray, n: i64, cell: f64) void {
        if (n < 0 or heights.len() != @as(usize, @intCast((n + 1) * (n + 1)))) return;
        self.heights.deinit();
        self.heights = heights.share();
        self.bridge.deinit();
        self.bridge = bridge.share();
        self.ground = .{ .field = .{ .heights = self.heights.items(), .n = n, .cell = cell }, .bridge = self.bridge.items() };
    }

    /// A new guest's slot.
    pub fn add(self: *GuestKernel) i64 {
        var i = self.free_from;
        if (self.slots > 0) {
            const all = self.rows.items();
            while (i < self.slots and all[i * g.ROW + g.FLAGS] != 0.0) i += 1;
        }
        if (i >= self.slots) {
            i = self.slots;
            self.slots = if (self.slots == 0) 256 else self.slots * 2;
            self.rows.resize(self.slots * g.ROW);
            @memset(self.rows.itemsMut()[i * g.ROW ..], 0.0);
        }
        const r = self.rows.itemsMut()[i * g.ROW .. (i + 1) * g.ROW];
        @memset(r, 0.0);
        r[g.FLAGS] = g.USED;
        r[g.SCALE] = 1.0;
        r[g.FRAME] = 1.0;
        r[g.STRIDEK] = 1.0;
        self.free_from = i + 1;
        return @intCast(i);
    }
    pub fn remove(self: *GuestKernel, id: i64) void {
        const r = self.row(id) orelse return;
        r[g.FLAGS] = 0.0;
        if (@as(usize, @intCast(id)) < self.free_from) self.free_from = @intCast(id);
    }
    /// Slots in use.
    pub fn count(self: *GuestKernel) i64 {
        var n: i64 = 0;
        const all = self.rows.items();
        for (0..self.slots) |i| {
            if (all[i * g.ROW + g.FLAGS] != 0.0) n += 1;
        }
        return n;
    }

    /// One number of guest `id`'s row (`getF` and `setF`: not `get` and `set`,
    /// which every engine object has already).
    pub fn getF(self: *GuestKernel, id: i64, field: i64) f64 {
        const r = self.row(id) orelse return 0.0;
        if (field < 0 or field >= g.ROW) return 0.0;
        return r[@intCast(field)];
    }
    pub fn setF(self: *GuestKernel, id: i64, field: i64, value: f64) void {
        const r = self.row(id) orelse return;
        if (field < 0 or field >= g.ROW) return;
        r[@intCast(field)] = value;
    }
    /// Three fields from `field` on as a vector (draw_pos).
    pub fn get3(self: *GuestKernel, id: i64, field: i64) gd.Vector3 {
        const r = self.row(id) orelse return .{};
        if (field < 0 or field + 2 >= g.ROW) return .{};
        const o: usize = @intCast(field);
        return .{ .x = @floatCast(r[o]), .y = @floatCast(r[o + 1]), .z = @floatCast(r[o + 2]) };
    }
    pub fn set3(self: *GuestKernel, id: i64, field: i64, v: *const gd.Vector3) void {
        const r = self.row(id) orelse return;
        if (field < 0 or field + 2 >= g.ROW) return;
        const o: usize = @intCast(field);
        r[o] = v.x;
        r[o + 1] = v.y;
        r[o + 2] = v.z;
    }
    pub fn setFlag(self: *GuestKernel, id: i64, flag: i64, on: i64) void {
        const r = self.row(id) orelse return;
        var f: i64 = @intFromFloat(r[g.FLAGS]);
        f = if (on != 0) f | flag else f & ~flag;
        r[g.FLAGS] = @floatFromInt(f | g.USED);
    }

    /// GuestDraw.present for guest `id`. Answers g.STAND | g.GROUND | g.NEW | g.WALKED.
    pub fn present(self: *GuestKernel, id: i64, dt: f64, px: f64, py: f64, pz: f64, yaw: f64, rot_x: f64, place_x: f64, place_z: f64, firm: i64, push_to_x: f64, push_to_z: f64) i64 {
        const r = self.row(id) orelse return 0;
        return g.present(r, &self.gait, &self.ground, dt, px, py, pz, yaw, rot_x, place_x, place_z, firm != 0, push_to_x, push_to_z);
    }

    /// GuestDraw.follow for guest `id`, now at (x, z) facing `yaw`: the new
    /// place is left in SX, SY, SZ and SYAW. Answers g.MOVING | g.GROUND.
    pub fn follow(self: *GuestKernel, id: i64, dt: f64, x: f64, z: f64, yaw: f64, lead_x: f64, lead_z: f64, slot_x: f64, slot_z: f64, face: f64, top: f64, lead_yaw: f64) i64 {
        const r = self.row(id) orelse return 0;
        r[g.SX] = x;
        r[g.SZ] = z;
        r[g.SYAW] = yaw;
        return g.follow(r, &self.ground, dt, lead_x, lead_z, slot_x, slot_z, face, top, lead_yaw);
    }

    /// Guests in view that are not drawn yet: the script hands their
    /// simulated place over (`set3(id, SX, position)`, `SYAW`, `ROTX`) before `render`.
    pub fn undrawn(self: *GuestKernel) gd.PackedInt32Array {
        var out = gd.PackedInt32Array.init();
        const all = self.rows.items();
        var n: usize = 0;
        for (0..self.slots) |i| {
            const f: i64 = @intFromFloat(all[i * g.ROW + g.FLAGS]);
            if (f & g.IN_PARK != 0 and f & g.DRAWN == 0 and (f & g.HIDDEN == 0 or f & g.BUS_WALK != 0)) n += 1;
        }
        if (n == 0) return out;
        out.resize(n);
        const ids = out.itemsMut();
        n = 0;
        for (0..self.slots) |i| {
            const f: i64 = @intFromFloat(all[i * g.ROW + g.FLAGS]);
            if (f & g.IN_PARK != 0 and f & g.DRAWN == 0 and (f & g.HIDDEN == 0 or f & g.BUS_WALK != 0)) {
                ids[n] = @intCast(i);
                n += 1;
            }
        }
        return out;
    }

    /// Fills a buffer a body type and the blobs' for the guests in view
    /// (within `reach` of the camera and inside the planes by `margin`).
    /// Answers how many are shown.
    pub fn render(self: *GuestKernel, cam: *const gd.Vector3, reach2: f64, planes: *const gd.PackedFloat32Array, margin: f64, variants: i64) i64 {
        const nv: usize = @intCast(@max(0, @min(MAX_VARIANTS, variants)));
        const view = g.View{ .cam = .{ cam.x, cam.y, cam.z }, .reach2 = reach2, .planes = planes.items(), .margin = margin };
        const all = self.rows.items();
        var counts: [MAX_VARIANTS]usize = @splat(0);
        var total: usize = 0;
        var at: [3]f32 = undefined;
        for (0..self.slots) |i| {
            const r = all[i * g.ROW .. (i + 1) * g.ROW];
            if (!g.shown(r, &view, &at)) continue;
            const v: usize = @intFromFloat(@max(0.0, r[g.VARIANT]));
            if (v >= nv) continue;
            counts[v] += 1;
            total += 1;
        }
        var outs: [MAX_VARIANTS][]f32 = undefined;
        for (0..MAX_VARIANTS) |v| {
            const want = if (v < nv) counts[v] * g.INSTANCE else 0;
            if (self.buffers[v].len() != want) self.buffers[v].resize(want);
            outs[v] = self.buffers[v].itemsMut();
            counts[v] = 0;
        }
        if (self.blobs.len() != total * g.BLOB) self.blobs.resize(total * g.BLOB);
        const blob_out = self.blobs.itemsMut();
        var b: usize = 0;
        for (0..self.slots) |i| {
            const r = all[i * g.ROW .. (i + 1) * g.ROW];
            if (!g.shown(r, &view, &at)) continue;
            const v: usize = @intFromFloat(@max(0.0, r[g.VARIANT]));
            if (v >= nv) continue;
            g.instance(r, at, outs[v][counts[v] * g.INSTANCE ..]);
            counts[v] += 1;
            g.blob(r, at, blob_out[b * g.BLOB ..]);
            b += 1;
        }
        return @intCast(total);
    }
    /// The buffer `render` filled for body type `variant` (20 floats a guest).
    pub fn buffer(self: *GuestKernel, variant: i64) gd.PackedFloat32Array {
        if (variant < 0 or variant >= MAX_VARIANTS) return gd.PackedFloat32Array.init();
        return self.buffers[@intCast(variant)].share();
    }
    /// The blobs' buffer `render` filled (12 floats a guest).
    pub fn blobBuffer(self: *GuestKernel) gd.PackedFloat32Array {
        return self.blobs.share();
    }

    pub fn register() void {
        const n = "GuestKernel";
        gd.registerClass(GuestKernel, n);
        gd.registerMethod(GuestKernel, n, "set_gait", setGait);
        gd.registerMethod(GuestKernel, n, "set_ground", setGround);
        gd.registerMethod(GuestKernel, n, "add", add);
        gd.registerMethod(GuestKernel, n, "remove", remove);
        gd.registerMethod(GuestKernel, n, "count", count);
        gd.registerMethod(GuestKernel, n, "get_f", getF);
        gd.registerMethod(GuestKernel, n, "set_f", setF);
        gd.registerMethod(GuestKernel, n, "get3", get3);
        gd.registerMethod(GuestKernel, n, "set3", set3);
        gd.registerMethod(GuestKernel, n, "set_flag", setFlag);
        gd.registerMethod(GuestKernel, n, "present", present);
        gd.registerMethod(GuestKernel, n, "follow", follow);
        gd.registerMethod(GuestKernel, n, "undrawn", undrawn);
        gd.registerMethod(GuestKernel, n, "render", render);
        gd.registerMethod(GuestKernel, n, "buffer", buffer);
        gd.registerMethod(GuestKernel, n, "blob_buffer", blobBuffer);
    }
};
