//! The trained pack's network, run inside the simulation: what one hunter
//! senses goes in, a direction and a pace come out. Every hunter of the pack
//! uses the same weights. tools/training/brain.py has the same layers for
//! learning. Change both together.
const std = @import("std");
const pilot = @import("pilot.zig");

pub const hidden = 128;
pub const outputs = pilot.directions + pilot.paces;
/// Weights then biases of each layer, rows by output.
pub const Weights = extern struct {
    first: [hidden][pilot.senses]f32,
    first_bias: [hidden]f32,
    second: [hidden][hidden]f32,
    second_bias: [hidden]f32,
    out: [outputs][hidden]f32,
    out_bias: [outputs]f32,
};
pub const count = @sizeOf(Weights) / @sizeOf(f32);

fn dot(comptime n: usize, a: *const [n]f32, b: *const [n]f32) f32 {
    const wide = 8;
    var sum: @Vector(wide, f32) = @splat(0);
    var i: usize = 0;
    while (i + wide <= n) : (i += wide) {
        const x: @Vector(wide, f32) = a[i..][0..wide].*;
        const y: @Vector(wide, f32) = b[i..][0..wide].*;
        sum += x * y;
    }
    var total = @reduce(.Add, sum);
    while (i < n) : (i += 1) total += a[i] * b[i];
    return total;
}

pub fn scores(w: *const Weights, seen: *const [pilot.senses]f32) [outputs]f32 {
    var a: [hidden]f32 = undefined;
    for (&a, &w.first, w.first_bias) |*to, *row, bias| to.* = @max(0, dot(pilot.senses, row, seen) + bias);
    var b: [hidden]f32 = undefined;
    for (&b, &w.second, w.second_bias) |*to, *row, bias| to.* = @max(0, dot(hidden, row, &a) + bias);
    var out: [outputs]f32 = undefined;
    for (&out, &w.out, w.out_bias) |*to, *row, bias| to.* = dot(hidden, row, &b) + bias;
    return out;
}

/// The best choice, or with `random` one drawn by the softmax of the scores.
fn choose(values: []const f32, random: ?std.Random) u8 {
    const top = std.mem.findMax(f32, values);
    const rng = random orelse return @intCast(top);
    var sum: f32 = 0;
    for (values) |v| sum += @exp(v - values[top]);
    var left = rng.float(f32) * sum;
    for (values, 0..) |v, i| {
        left -= @exp(v - values[top]);
        if (left <= 0) return @intCast(i);
    }
    return @intCast(top);
}

pub fn decide(w: *const Weights, seen: *const [pilot.senses]f32, random: ?std.Random) pilot.Order {
    const out = scores(w, seen);
    return .{
        .direction = choose(out[0..pilot.directions], random),
        .pace = @fromBackingInt(@as(u8, @intCast(choose(out[pilot.directions..], random)))),
    };
}
