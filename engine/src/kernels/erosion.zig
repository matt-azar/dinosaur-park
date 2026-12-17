//! Rain on a new island: `Erosion.run` (scripts/world/erosion.gd), step for
//! step, so the island is the script's to the bit. Drops of water run
//! downhill over the height field, pick up soil where they speed up and drop
//! it where they slow down. The method and its figures are the script's
//! (`Erosion.run_gd` is the reference, held to this in `--terraintest`): a
//! change is made in both.
//!
//! Pure: numbers in, numbers out, no map, no engine call but the allocator.
//! Safe on any thread (the loading screen raises a new island on a worker).
//!
//! As GDScript computes: every figure is a double, and a height is rounded
//! to 32 bits each time it is written back into the field.
const std = @import("std");

const INERTIA: f64 = 0.06; // how much a drop keeps its way rather than turn downhill
const CAPACITY: f64 = 4.0; // soil a drop can carry, by speed, water and fall
const MIN_CAPACITY: f64 = 0.01;
const ERODE: f64 = 0.25; // share of the shortfall taken up a step
const DEPOSIT: f64 = 0.3; // share of the surplus dropped a step
const EVAPORATE: f64 = 0.02;
const GRAVITY: f64 = 4.0;
const STEPS: usize = 48;
const SCALE: f64 = 20.0; // meters to the drop's own units

/// The 3 x 3 brush a drop wears the ground with, and its sum.
const BRUSH = [9]f64{ 0.5, 1.0, 0.5, 1.0, 2.0, 1.0, 0.5, 1.0, 0.5 };
const BRUSH_SUM: f64 = 8.0;

inline fn wide(v: f32) f64 {
    return @as(f64, v);
}
inline fn narrow(v: f64) f32 {
    return @floatCast(v);
}
/// GDScript's maxf and minf (the engine's MAX and MIN).
inline fn maxf(a: f64, b: f64) f64 {
    return if (a > b) a else b;
}
inline fn minf(a: f64, b: f64) f64 {
    return if (a < b) a else b;
}
inline fn clampf(v: f64, lo: f64, hi: f64) f64 {
    return if (v < lo) lo else if (v > hi) hi else v;
}

/// Wears `heights` ((n + 1) squared corners, meters) in place. `weight`
/// (same size) says how much each corner may change (0: never). One drop for
/// each entry of `picks`: the script's `rng.randi()` for the corner it starts
/// on (among those with weight, at least `start_above` meters up), and two
/// of `jitter` (`rng.randf()`) for where on it. A drop that runs into water
/// deeper than half a meter under `water_level` is gone. `h` and `starts`
/// are scratch of `heights.len` each. False if the sizes do not fit.
pub fn run(heights: []f32, n: usize, weight: []const f32, picks: []const i32, jitter: []const f32, start_above: f64, water_level: f64, h: []f32, starts: []u32) bool {
    const w = n + 1;
    if (n < 3 or heights.len != w * w or weight.len != heights.len or jitter.len < picks.len * 2) return false;
    if (h.len < heights.len or starts.len < heights.len) return false;
    // Work in the drop's units on a copy, then put back only the weighted change.
    var count: usize = 0;
    for (heights, 0..) |v, i| {
        h[i] = narrow(wide(v) / SCALE);
        if (weight[i] > 0.0 and wide(v) > start_above) {
            starts[count] = @intCast(i);
            count += 1;
        }
    }
    if (count == 0) return true;
    const top = @as(f64, @floatFromInt(n)) - 1.001;
    const sea = water_level - 0.5;
    const keep = 1.0 - INERTIA;
    const dry = 1.0 - EVAPORATE;
    const hi: i64 = @as(i64, @intCast(n)) - 1;
    for (picks, 0..) |pick, d| {
        const si: usize = starts[@as(usize, @as(u32, @bitCast(pick))) % count];
        var px = @as(f64, @floatFromInt(si % w)) + wide(jitter[d * 2]) - 0.5;
        var pz = @as(f64, @floatFromInt(si / w)) + wide(jitter[d * 2 + 1]) - 0.5;
        px = clampf(px, 1.0, top);
        pz = clampf(pz, 1.0, top);
        if (px != px or pz != pz) continue; // not a number: the script would have stopped with an error
        var dx: f64 = 0.0;
        var dz: f64 = 0.0;
        var speed: f64 = 1.0;
        var water: f64 = 1.0;
        var soil: f64 = 0.0;
        for (0..STEPS) |_| {
            const ix: usize = @intFromFloat(px);
            const iz: usize = @intFromFloat(pz);
            const fx = px - @as(f64, @floatFromInt(ix));
            const fz = pz - @as(f64, @floatFromInt(iz));
            const at = iz * w + ix;
            const h00 = wide(h[at]);
            const h10 = wide(h[at + 1]);
            const h01 = wide(h[at + w]);
            const h11 = wide(h[at + w + 1]);
            const gx = (h10 - h00) * (1.0 - fz) + (h11 - h01) * fz;
            const gz = (h01 - h00) * (1.0 - fx) + (h11 - h10) * fx;
            const here = h00 * (1.0 - fx) * (1.0 - fz) + h10 * fx * (1.0 - fz) + h01 * (1.0 - fx) * fz + h11 * fx * fz;
            dx = dx * INERTIA - gx * keep;
            dz = dz * INERTIA - gz * keep;
            const dl = @sqrt(dx * dx + dz * dz);
            if (dl < 0.000001) break;
            dx /= dl;
            dz /= dl;
            const nx = px + dx;
            const nz = pz + dz;
            if (!(nx >= 1.0 and nz >= 1.0 and nx <= top and nz <= top)) break; // off the field (or not a number)
            const jx: usize = @intFromFloat(nx);
            const jz: usize = @intFromFloat(nz);
            const ex = nx - @as(f64, @floatFromInt(jx));
            const ez = nz - @as(f64, @floatFromInt(jz));
            const j = jz * w + jx;
            const there = wide(h[j]) * (1.0 - ex) * (1.0 - ez) + wide(h[j + 1]) * ex * (1.0 - ez) + wide(h[j + w]) * (1.0 - ex) * ez + wide(h[j + w + 1]) * ex * ez;
            const fall = there - here;
            // Into the sea: what it carries settles on the bed and it is gone.
            if (there * SCALE < sea) break;
            const cap = maxf(-fall * speed * water * CAPACITY, MIN_CAPACITY);
            if (soil > cap or fall > 0.0) {
                // Uphill, it fills the hollow it stands in; slowing, it drops some.
                const put = if (fall > 0.0) minf(fall, soil) else (soil - cap) * DEPOSIT;
                soil -= put;
                h[at] = narrow(wide(h[at]) + put * (1.0 - fx) * (1.0 - fz) * wide(weight[at]));
                h[at + 1] = narrow(wide(h[at + 1]) + put * fx * (1.0 - fz) * wide(weight[at + 1]));
                h[at + w] = narrow(wide(h[at + w]) + put * (1.0 - fx) * fz * wide(weight[at + w]));
                h[at + w + 1] = narrow(wide(h[at + w + 1]) + put * fx * fz * wide(weight[at + w + 1]));
            } else {
                const take = minf((cap - soil) * ERODE, -fall);
                const cx: usize = @intCast(std.math.clamp(@as(i64, @intFromFloat(@round(px))), 1, hi));
                const cz: usize = @intCast(std.math.clamp(@as(i64, @intFromFloat(@round(pz))), 1, hi));
                var got: f64 = 0.0;
                var k: usize = 0;
                for (0..3) |oz| {
                    for (0..3) |ox| {
                        const ci = (cz + oz - 1) * w + cx + ox - 1;
                        const cut = take * BRUSH[k] / BRUSH_SUM * wide(weight[ci]);
                        h[ci] = narrow(wide(h[ci]) - cut);
                        got += cut;
                        k += 1;
                    }
                }
                soil += got;
            }
            speed = @sqrt(maxf(0.0, speed * speed - fall * GRAVITY));
            water *= dry;
            px = nx;
            pz = nz;
        }
    }
    for (heights, 0..) |*v, i| {
        if (weight[i] > 0.0) v.* = narrow(wide(h[i]) * SCALE);
    }
    return true;
}
