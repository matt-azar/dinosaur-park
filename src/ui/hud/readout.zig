//! UiKit need colors shared by the walking and animal meters.
const std = @import("std");

pub fn needColor(v: f32) u32 {
    if (v < 0.25) return 0xa8432f;
    const a: u32 = if (v < 0.6) 0x6b5139 else 0x1e4a48;
    const b: u32 = if (v < 0.6) 0xc68a2e else 0x3f7f6d;
    const amount = if (v < 0.6) (v - 0.25) / 0.35 else (v - 0.6) / 0.4;
    var color: u32 = 0;
    inline for ([_]u5{ 0, 8, 16 }) |shift| {
        const from: f32 = @floatFromInt((a >> shift) & 255);
        const to: f32 = @floatFromInt((b >> shift) & 255);
        color |= @as(u32, @intFromFloat(@round(std.math.lerp(from, to, amount)))) << shift;
    }
    return color;
}
