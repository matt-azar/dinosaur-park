//! DrawKernel: small helpers for the scripts that merge many models into one
//! mesh (scripts/world/building_draw.gd). The engine already moves whole
//! arrays of points, normals and colors at once. What it has no call for is
//! the index list of a copy appended after others: every index plus the
//! number of vertices before it. A loop over 100,000 indices is 6 ms in
//! GDScript and nothing here.
//!
//! Pure: arrays in, arrays out, no world, no engine call but the arrays' own.
const gd = @import("gdext.zig");

const Ints = gd.PackedInt32Array;

pub const DrawKernel = struct {
    pub const VERSION: i64 = 1;

    pub fn init(_: *DrawKernel) void {}
    pub fn deinit(_: *DrawKernel) void {}

    /// `index` with `base` added to every entry.
    pub fn offset(_: *DrawKernel, index: *const Ints, base: i64) Ints {
        var out = Ints.init();
        const src = index.items();
        out.resize(src.len);
        const add: i32 = @intCast(base);
        for (out.itemsMut(), src) |*o, v| o.* = v + add;
        return out;
    }

    /// The 16-bit index list the engine stores with a surface's level of
    /// detail (two bytes an entry, low byte first) as 32-bit numbers.
    pub fn widen(_: *DrawKernel, bytes: *const gd.PackedByteArray) Ints {
        var out = Ints.init();
        const src = bytes.items();
        out.resize(src.len / 2);
        for (out.itemsMut(), 0..) |*o, i| o.* = @as(i32, src[i * 2]) | (@as(i32, src[i * 2 + 1]) << 8);
        return out;
    }

    pub fn register() void {
        const n = "DrawKernel";
        gd.registerClass(DrawKernel, n);
        gd.registerMethod(DrawKernel, n, "offset", offset);
        gd.registerMethod(DrawKernel, n, "widen", widen);
    }
};
