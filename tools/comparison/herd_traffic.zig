//! Measure the animal sidestep query, including construction of the
//! vehicle index. The reference scan tests the same 14 m approach and
//! lane width for a fleet heading east. This is not a frame benchmark.
const std = @import("std");
const park = @import("park");
const Traffic = park.animals.Traffic;

fn direct(t: *const Traffic, x: f64, z: f64) bool {
    for (t.lanes.slice()) |v| {
        const dx = x - v.x;
        const dz = z - v.z;
        const d2 = dx * dx + dz * dz;
        if (d2 <= 196 and d2 >= 0.05 * 0.05 and dx >= -2 and @abs(dz) <= v.half + 4) return true;
    }
    return false;
}

fn run(io: std.Io, count: usize, indexed: bool) usize {
    const t = &park.world.get().animals.vehicles;
    const samples = 300;
    var contacts: usize = 0;
    const start = std.Io.Timestamp.now(io, .awake);
    for (0..samples) |j| {
        t.clear();
        for (0..count) |i| {
            const x: f64 = @floatFromInt((i * 11 + j / 6) % 384);
            const z: f64 = @floatFromInt((i * 139) % 383);
            t.add(x, z, 3, 0, 1);
        }
        if (indexed) t.build();
        for (0..1500) |i| {
            const x: f64 = @floatFromInt((i * 157 + j % 5) % 384);
            const z: f64 = @floatFromInt((i * 83) % 383);
            const hit = if (indexed) t.aside(x, z, 14) != null else direct(t, x, z);
            contacts += @intFromBool(hit);
        }
    }
    const ns = start.durationTo(std.Io.Timestamp.now(io, .awake)).toNanoseconds();
    std.debug.print("vehicles={d} index={} contacts={d} ns_per_1500={d}\n", .{
        count, indexed, contacts, @divTrunc(ns, samples),
    });
    return contacts;
}

pub fn main(init: std.process.Init) !void {
    defer park.world.shutdown();
    const m = &park.world.get().map;
    m.n = 192;
    m.field.cell = 2;
    for ([_]usize{ 4, 16, 24, 32, 64, 512 }) |n| {
        const expected = run(init.io, n, false);
        if (run(init.io, n, true) != expected) return error.MissingAnimal;
    }
}
