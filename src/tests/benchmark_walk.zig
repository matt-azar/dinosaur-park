//! Pick a straight walk through the busy part of a saved island. Score the
//! starting population once so renderer speed cannot change the route.
const std = @import("std");
const park = @import("park");
const owner = @import("../game/player/owner.zig");
const Simulation = @import("../game/simulation/simulation.zig").Simulation;

pub fn begin(s: *Simulation, ticks: u64) !void {
    if (s.catalog == null or s.population == null) return error.WalkNeedsIsland;
    if (s.owner.active()) return error.StartInMapView;
    const m = &park.world.get().map;
    const n = m.n;
    const score = try s.allocator.alloc(i32, @intCast(n * n));
    defer s.allocator.free(score);
    @memset(score, 0);
    const reg = &s.population.?.registry;
    const kind: @import("../game/simulation/entities.zig").Kind = if (s.isReserve()) .dinosaur else .guest;
    for (0..reg.slots(kind)) |i| {
        const e = reg.get(reg.handle(kind, i) orelse continue).?;
        if (!e.visible) continue;
        const c = m.cellOf(e.x, e.z);
        // Include guests on parallel paths and herds either side of the walk.
        // Prefer a corridor clear of predators. A real attack can end a pass.
        const danger = kind == .dinosaur and s.population.?.herd.kernel.dinoRow(i).has(park.spatial.CARNIVORE);
        const spread: usize = if (danger) 43 else 13;
        const r: i64 = @intCast(spread / 2);
        for (0..spread) |j| for (0..spread) |k| {
            const x = c.x + @as(i64, @intCast(j)) - r;
            const z = c.z + @as(i64, @intCast(k)) - r;
            if (m.inBounds(x, z)) score[m.index(x, z)] += if (danger) @as(i32, -100) else 1;
        };
    }

    const seconds = @as(f64, @floatFromInt(ticks)) / @import("../integration/clock.zig").HZ;
    const required: i64 = @intFromFloat(2 + @ceil(1.6 * seconds / m.cellSize()));
    var best: ?owner.Place = null;
    var highest: i64 = 0;
    var longest: i64 = 0;
    for ([_]bool{ true, false }) |east| {
        var row: i64 = 1;
        while (row < n - 1) : (row += 1) {
            var run: i64 = 0;
            var sum: i64 = 0;
            var col: i64 = 1;
            while (col < n - 1) : (col += 1) {
                const x = if (east) col else row;
                const z = if (east) row else col;
                if (m.isWater(x, z) or m.isBridge(x, z) or m.treeAt(x, z) != 0 or
                    !(if (s.isReserve()) m.isWalkable(x, z) else m.isVisitorCell(x, z)) or
                    (run != 0 and m.fenceBetween(x, z, x - @as(i64, @intFromBool(east)), z - @as(i64, @intFromBool(!east))) != 0))
                {
                    run = 0;
                    sum = 0;
                    continue;
                }
                run += 1;
                longest = @max(longest, run);
                sum += score[m.index(x, z)];
                if (run < required) continue;
                const sx = if (east) col - required + 1 else x;
                const sz = if (east) z else col - required + 1;
                if (run > required) sum -= score[m.index(if (east) sx - 1 else sx, if (east) sz else sz - 1)];
                if (best != null and sum <= highest) continue;
                const pos = m.cellCenter(sx, sz);
                best = .{ .x = pos.x, .z = pos.z, .yaw = if (east) std.math.pi / 2.0 else 0 };
                highest = sum;
            }
        }
    }
    const spot = best orelse {
        std.debug.print("No clear walk of {d} cells, longest was {d}. Reduce --seconds.\n", .{ required, longest });
        return error.NoWalkRoute;
    };
    try s.submit(.{ .owner = .{ .place = spot } });
    if (!s.owner.first) try s.submit(.{ .owner = .view });
    std.debug.print("WALK x={d:.2} z={d:.2} yaw={d:.3} cells={d} score={d}\n", .{ spot.x, spot.z, spot.yaw, required, highest });
}

pub fn step(s: *Simulation, moving: bool) !void {
    if (s.owner.dead or !s.owner.first or s.owner.mode != .foot) {
        std.debug.print("Walk interrupted at tick {d} ({s}, health {d:.2})\n", .{ s.time.tick, @tagName(s.owner.mode), s.owner.health });
        return error.WalkInterrupted;
    }
    try owner.steer(s, .{ .forward = if (moving) 1 else 0, .running = false, .ticks = 8, .yaw = s.owner.yaw, .pitch = -0.06 });
}

pub fn finish(s: *const Simulation, start: f64, ticks: u64) !void {
    const walked = s.owner.walked - start;
    std.debug.print("WALK_END x={d:.2} z={d:.2} walked_m={d:.2}\n", .{ s.owner.x, s.owner.z, walked });
    if (s.owner.dead or s.owner.mode != .foot or walked < @as(f64, @floatFromInt(ticks)) / @import("../integration/clock.zig").HZ) return error.WalkInterrupted;
}
