const std = @import("std");
const m = @import("map.zig");
const r = @import("route.zig");
extern "c" fn clock() c_long;
var seed: u64 = 884733;
fn rand() usize {
    seed = seed *% 6364136223846793005 +% 1;
    return seed >> 32;
}
pub fn main() void {
    const n = 192;
    var map = std.mem.zeroes(m.Map);
    map.n = n;
    map.regions_dirty = true;
    var flags: [n * n]u8 = undefined;
    var zeros = std.mem.zeroes([n * (n + 1)]u8);
    var fences = zeros;
    for (&flags, 0..) |*v, i| {
        v.* = if (i % n % 23 == 0 or i / n % 29 == 0) m.WALK | m.ROAD else if (rand() % 10 == 0) 0 else m.WALK;
        if (rand() % 60 == 0) fences[i] = 1;
    }
    map.flags = &flags;
    map.bridge = &zeros;
    map.fence_h = &fences;
    map.fence_v = &fences;
    map.gate_h = &zeros;
    map.gate_v = &zeros;
    var masks: [3][n * n]u8 = undefined;
    const pre = clock();
    for (0..n * n) |i| {
        masks[0][i] = r.dinosaurSteps(&map, i % n, i / n);
        masks[1][i] = r.vehicleSteps(&map, i % n, i / n);
        masks[2][i] = r.busSteps(&map, i % n, i / n);
    }
    map.masks = .{ &masks[0], &masks[1], &masks[2] };
    std.debug.print("prep {}\n", .{clock() - pre});
    var s: r.Scratch = .{};
    var out: m.List(i32) = .{};
    inline for (.{ r.Kind.dinosaur, r.Kind.vehicle, r.Kind.bus }) |kind| {
        seed = 884733;
        var hash: u64 = 0;
        var expanded: usize = 0;
        const t = clock();
        for (0..600) |_| {
            const a = rand() % (n * n);
            const b = rand() % (n * n);
            r.find(&map, &s, kind, @intCast(a), @intCast(b), 12, &out);
            expanded += s.expanded;
            hash = hash *% 31 +% s.expanded;
            hash = hash *% 31 +% out.len;
            for (out.items()) |i| hash = hash *% 31 +% @as(u64, @intCast(i));
        }
        std.debug.print("{s} {} {} {}\n", .{ @tagName(kind), hash, expanded, clock() - t });
    }
}
