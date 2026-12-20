//! The ground shader's value-noise lattice as a texture (item-174).
//!
//! `cloudNoise` in godot/shaders/zig_ground.gdshader blends four
//! `hashPoint` values at the corners of its integer cell with smoothstep
//! weights. That is bilinear filtering of a texture holding `hashPoint` at
//! each integer point, sampled at the smoothstep-shifted coordinate, so one
//! filtered fetch replaces four hashes. Compatibility draws the shadowed sun
//! as a second, additive pass that runs the ground's whole fragment again, so
//! the hashes were paid twice a frame on Medium and up.
//!
//! Texel (x, z) holds hashPoint(origin + x, origin + z) as a half float.
const std = @import("std");

/// The lattice covers integer points origin .. origin + side - 1 on both
/// axes. The ground's noise frequencies keep a 768-cell (1536 m) map
/// inside it (about -400 to 970 at its corners); the shader falls back to
/// the hashes outside. 1536 x 1536 half floats are 4.7 MB.
pub const origin: i32 = -512;
pub const side: u32 = 1536;

fn fract(x: f32) f32 {
    return x - @floor(x);
}

/// sky.glsl hashPoint, in the shader's f32 operation order.
pub fn hashPoint(px: f32, py: f32) f32 {
    var q = [3]f32{ fract(px * 0.1031), fract(py * 0.1030), fract(px * 0.0973) };
    const d = q[0] * (q[1] + 33.33) + q[1] * (q[2] + 33.33) + q[2] * (q[0] + 33.33);
    q[0] += d;
    q[1] += d;
    q[2] += d;
    return fract((q[0] + q[1]) * q[2]);
}

/// side x side little-endian half floats (Godot Image.FORMAT_RH).
pub fn fill(out: []u8) void {
    std.debug.assert(out.len == side * side * 2);
    for (0..side) |z| {
        for (0..side) |x| {
            const h: f16 = @floatCast(hashPoint(
                @floatFromInt(origin + @as(i32, @intCast(x))),
                @floatFromInt(origin + @as(i32, @intCast(z))),
            ));
            std.mem.writeInt(u16, out[(z * side + x) * 2 ..][0..2], @bitCast(h), .little);
        }
    }
}

test "lattice texels hold the hash at their integer point" {
    const t = std.testing;
    const bytes = try t.allocator.alloc(u8, side * side * 2);
    defer t.allocator.free(bytes);
    fill(bytes);
    for ([_][2]u32{ .{ 0, 0 }, .{ 256, 256 }, .{ 300, 701 }, .{ side - 1, side - 1 } }) |at| {
        const bits = std.mem.readInt(u16, bytes[(at[1] * side + at[0]) * 2 ..][0..2], .little);
        const h: f16 = @bitCast(bits);
        const want = hashPoint(@floatFromInt(origin + @as(i32, @intCast(at[0]))), @floatFromInt(origin + @as(i32, @intCast(at[1]))));
        try t.expect(want >= 0 and want < 1);
        try t.expectApproxEqAbs(want, @as(f32, h), 0.0005);
    }
}
