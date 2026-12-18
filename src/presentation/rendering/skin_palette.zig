//! Only the first three rows of each weighted joint contribute to position
//! and normal. Store them as three aligned vec4s, keeping every input bit.
//! The WebGL texture ABI continues to take the original four columns.
const std = @import("std");
const Mat4 = @import("../../core/assets/model_data.zig").Mat4;
const web = @import("builtin").cpu.arch.isWasm();
pub const Joint = if (web) Mat4 else [3][4]f32;

pub fn pack(m: Mat4) Joint {
    if (web) return m;
    return .{
        .{ m[0], m[4], m[8], m[12] },
        .{ m[1], m[5], m[9], m[13] },
        .{ m[2], m[6], m[10], m[14] },
    };
}

pub fn append(bones: *std.ArrayList(Joint), a: std.mem.Allocator, skin: []const Mat4) !void {
    if (web) return bones.appendSlice(a, skin);
    const dest = try bones.addManyAsSlice(a, skin.len);
    for (dest, skin) |*out, m| out.* = pack(m);
}

test "packed skin palette keeps all three rows including translation at a 48 byte stride" {
    if (web) return;
    const t = std.testing;
    var bones: std.ArrayList(Joint) = .empty;
    defer bones.deinit(t.allocator);
    const m = Mat4{ 1, -2, 3, 0, 4, 5, -6, 0, 7, 8, 9, 0, -10, 11, 12, 1 };
    try append(&bones, t.allocator, &.{ @import("../../core/assets/model_data.zig").identity, m });
    try t.expectEqual(96, std.mem.sliceAsBytes(bones.items).len);
    for (bones.items[1], 0..) |row, i| {
        for (row, 0..) |value, col| try t.expectEqual(m[4 * col + i], value);
    }
}
