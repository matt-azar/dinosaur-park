//! Time long routes on a saved park's map (docs/perf/route-queue/README.md).
//! Usage: routes FILE [PAIRS] [WEIGHT] [REACH]. Pairs are at least a third
//! of the map apart, in the largest walkable region, or with REACH at most
//! that many cells apart (what animals ask for from tick to tick). `hash`
//! covers every route's cells and its count of expanded cells.
const std = @import("std");
const park = @import("park");
const sim = @import("game/simulation/simulation.zig");
const format = @import("saves/format.zig");
const route = park.route;
const map_zig = park.map;
const print = std.debug.print;

fn now(io: std.Io) u64 {
    return @intCast(std.Io.Timestamp.now(io, .awake).toNanoseconds());
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const a = init.gpa;
    const io = init.io;
    const bytes = try std.Io.Dir.cwd().readFileAlloc(io, args[1], a, .limited(format.max_bytes));
    const input = try format.Capture.parse(bytes);
    try sim.loadMap(input, a);
    const m = &park.world.get().map;
    m.settle();
    const n: usize = @intCast(m.n);
    const pairs: usize = if (args.len > 2) try std.fmt.parseInt(usize, args[2], 10) else 200;
    const weight: u32 = if (args.len > 3) try std.fmt.parseInt(u32, args[3], 10) else 12;
    const reach: usize = if (args.len > 4) try std.fmt.parseInt(usize, args[4], 10) else 0;
    // The largest region's walkable cells.
    var counts = std.AutoHashMap(i32, usize).init(a);
    for (0..n * n) |i| if ((m.flags[i] & map_zig.WALK) != 0) {
        const g = try counts.getOrPut(m.region[i]);
        if (!g.found_existing) g.value_ptr.* = 0;
        g.value_ptr.* += 1;
    };
    var best: i32 = -1;
    var most: usize = 0;
    var it = counts.iterator();
    while (it.next()) |e| if (e.value_ptr.* > most) {
        most = e.value_ptr.*;
        best = e.key_ptr.*;
    };
    var cells: std.ArrayList(u32) = .empty;
    for (0..n * n) |i| if ((m.flags[i] & map_zig.WALK) != 0 and m.region[i] == best) try cells.append(a, @intCast(i));
    print("MAP n={d} regions={d} largest={d} cells\n", .{ n, counts.count(), most });
    var prng = std.Random.DefaultPrng.init(884733);
    const r = prng.random();
    const from = try a.alloc(u32, pairs);
    const to = try a.alloc(u32, pairs);
    for (from, to) |*f, *t| {
        while (true) {
            f.* = cells.items[r.uintLessThan(usize, cells.items.len)];
            t.* = cells.items[r.uintLessThan(usize, cells.items.len)];
            const dx = @abs(@as(i64, @intCast(f.* % n)) - @as(i64, @intCast(t.* % n)));
            const dz = @abs(@as(i64, @intCast(f.* / n)) - @as(i64, @intCast(t.* / n)));
            if (if (reach > 0) @max(dx, dz) <= reach and f.* != t.* else @max(dx, dz) >= n / 3) break;
        }
    }
    var scratch: route.Scratch = .{};
    var out: map_zig.List(i32) = .{};
    const ns = try a.alloc(u64, pairs);
    const Case = struct { kind: route.Kind, wet: map_zig.Wet = .{}, name: []const u8 };
    inline for (.{
        Case{ .kind = .dinosaur, .name = "dinosaur" },
        Case{ .kind = .vehicle, .name = "vehicle" },
        Case{ .kind = .bus, .name = "bus" },
        Case{ .kind = .dinosaur, .wet = .{ .wade = 1.2, .region = -2 }, .name = "wader" },
        Case{ .kind = .dinosaur, .wet = .{ .swims = true, .float = 0.5, .region = -2 }, .name = "swimmer" },
    }) |case| {
        const kind = case.kind;
        var wet = case.wet;
        if (wet.region == -2) wet.region = best;
        var hash: u64 = 0xcbf29ce484222325;
        var expanded: u64 = 0;
        var worst_expanded: usize = 0;
        var cells_out: u64 = 0;
        var none: usize = 0;
        // Warm once (road distances, scratch).
        route.find(m, &scratch, kind, from[0], to[0], if (kind == .dinosaur) 1 else weight, wet, &out);
        for (from, to, ns) |f, t, *d| {
            const t0 = now(io);
            route.find(m, &scratch, kind, f, t, if (kind == .dinosaur) 1 else weight, wet, &out);
            d.* = now(io) - t0;
            expanded += scratch.expanded;
            worst_expanded = @max(worst_expanded, scratch.expanded);
            cells_out += out.len;
            if (out.len == 0) none += 1;
            hash = (hash ^ scratch.expanded) *% 0x100000001b3;
            for (out.items()) |c| hash = (hash ^ @as(u64, @intCast(c))) *% 0x100000001b3;
        }
        std.mem.sort(u64, ns, {}, std.sort.asc(u64));
        var total: u64 = 0;
        for (ns) |v| total += v;
        print("ROUTES {s} pairs={d} unreachable={d} mean_us={d:.1} p50_us={d} p95_us={d} worst_us={d} expanded_mean={d} expanded_worst={d} cells_mean={d} ns_per_expansion={d:.1} hash={x}\n", .{
            case.name,                                                                pairs,                                                                       none,
            @as(f64, @floatFromInt(total)) / @as(f64, @floatFromInt(pairs)) / 1000.0, ns[pairs / 2] / 1000,                                                        ns[pairs * 95 / 100] / 1000,
            ns[pairs - 1] / 1000,                                                     expanded / pairs,                                                            worst_expanded,
            cells_out / pairs,                                                        @as(f64, @floatFromInt(total)) / @as(f64, @floatFromInt(@max(1, expanded))), hash,
        });
    }
}
