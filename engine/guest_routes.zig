//! Choose a new local walk after a guest reaches the end of a path or
//! finishes a pause. The shared GuestKernel still steps the route, samples
//! the ground, yields to traffic and moves followers and the crowd.
const std = @import("std");
const park = @import("park");
const g = park.guests;
const GuestBatch = @import("guests.zig").GuestBatch;
const Cells = park.storage.host.PackedInt64Array;

// Look up to sixteen steps away. Map.graphLinks emits the game's cardinal
// edges, including bollards, fence edges and the direction of bridge decks.
const radius = 16;
const side = 2 * radius + 1;
const area = side * side;
const unseen = std.math.maxInt(u16);
const Window = struct {
    n: usize,
    x: usize,
    z: usize,
    edges: [area]u8 = @splat(0),

    fn local(w: *const Window, cell: usize) ?u16 {
        const x = cell % w.n;
        const z = cell / w.n;
        if (x < w.x or x >= w.x + side or z < w.z or z >= w.z + side) return null;
        return @intCast((z - w.z) * side + x - w.x);
    }

    fn global(w: *const Window, index: u16) i64 {
        return @intCast((w.z + index / side) * w.n + w.x + index % side);
    }

    pub fn staffLink(_: *Window, _: usize, _: usize) void {}

    pub fn visitorLink(w: *Window, a: usize, b: usize) void {
        const u = w.local(a) orelse return;
        const v = w.local(b) orelse return;
        const east = b == a + 1;
        w.edges[u] |= if (east) @as(u8, 1) else 4;
        w.edges[v] |= if (east) @as(u8, 2) else 8;
    }
};

// A breadth-first search gives a continuous shortest route to every candidate.
// Pick from the farthest ring reached, preferring less crowded cells. A road
// crossing can be on the way but should never be where a guest stops.
fn plan(batch: *GuestBatch, id: usize, row: []f64, cells: *Cells) bool {
    const world = park.world.get();
    const m = &world.map;
    const c = m.cellOf(row[g.SX], row[g.SZ]);
    if (!m.isVisitorCell(c.x, c.z)) return false;
    var w = Window{
        .n = @intCast(m.n),
        .x = @as(usize, @intCast(c.x)) -| radius,
        .z = @as(usize, @intCast(c.z)) -| radius,
    };
    m.graphLinks(&w, w.z, w.z + side);
    const start = w.local(m.index(c.x, c.z)).?;
    var previous: [area]u16 = @splat(unseen);
    var queue: [area]u16 = undefined;
    previous[start] = start;
    queue[0] = start;
    var head: usize = 0;
    var tail: usize = 1;
    var goal = start;
    var length: usize = 0;
    var rng = world.random(id, 0x67756573745f676f); // guest_go
    const depth: usize = @intCast(rng.below(9) + 8);
    for (1..depth + 1) |distance| {
        const end = tail;
        var fewest: i64 = std.math.maxInt(i64);
        var ties: usize = 0;
        for (queue[head..end]) |here| {
            for ([_]i32{ 1, -1, side, -side }, 0..) |offset, bit| {
                if (w.edges[here] & (@as(u8, 1) << @intCast(bit)) == 0) continue;
                const next: u16 = @intCast(@as(i32, here) + offset);
                if (previous[next] != unseen) continue;
                previous[next] = here;
                queue[tail] = next;
                tail += 1;
                const cell = w.global(next);
                const x = @mod(cell, m.n);
                const z = @divTrunc(cell, m.n);
                if (m.isRoad(x, z) and !m.isOver(x, z)) continue;
                const count = batch.kernel.cellCount(cell);
                if (count > fewest) continue;
                ties = if (count == fewest) ties + 1 else 1;
                fewest = count;
                if (rng.below(ties) == 0) {
                    goal = next;
                    length = distance;
                }
            }
        }
        if (end == tail) break;
        head = end;
    }
    if (goal == start) return false;
    cells.resize(length);
    const path = cells.itemsMut();
    var i = length;
    while (i > 0) {
        i -= 1;
        path[i] = w.global(goal);
        goal = previous[goal];
    }

    // Stay on the same part of the path's width, as Visitor._walk_route
    // does. The first waypoint is across one edge from the current cell.
    const size = m.cellSize();
    const margin = size * 0.3;
    const dx = row[g.SX] - (@as(f64, @floatFromInt(c.x)) + 0.5) * size;
    const dz = row[g.SZ] - (@as(f64, @floatFromInt(c.z)) + 0.5) * size;
    batch.kernel.setRouteCells(@intCast(id), cells, m.n, size, std.math.clamp(dx, -margin, margin), std.math.clamp(dz, -margin, margin));
    return true;
}

/// Called after tickEvents, once the cell counts for this tick are ready.
/// All state that survives the call lives in the existing guest checkpoint.
pub fn continueWalks(batch: *GuestBatch, steps: []const i32) usize {
    if (!park.world.get().map.hasCells()) return 0;
    var cells = Cells.init();
    defer cells.deinit();
    var started: usize = 0;
    const k = &batch.kernel;
    var i: usize = 0;
    while (i + 1 < steps.len) : (i += 2) {
        if (steps[i] < 0) continue;
        const id: usize = @intCast(steps[i]);
        if (!k.table.isLive(id)) continue;
        const row = k.d[id * g.ROW ..][0..g.ROW];
        const flags = g.int(row[g.FLAGS]);
        if (flags & (g.IN_PARK | g.HIDDEN | g.BUS_WALK | g.DEAD | g.DOWN | g.FROZEN | g.NO_NEEDS) != g.IN_PARK or
            row[g.LEADER] >= 0 or row[g.STANDBY] >= 0 or row[g.SPEED] <= 0) continue;
        switch (steps[i + 1]) {
            g.ARRIVED => if (row[g.STATE] != g.S_WALK or k.routes[id].left() != 0) continue,
            g.WAITED => if (row[g.STATE] != g.S_PAUSE or row[g.WAIT] > 0) continue,
            g.REROUTE => if (row[g.STATE] != g.S_WALK or row[g.ROUTE_VER] == batch.version) continue,
            else => continue,
        }
        if (plan(batch, id, row, &cells)) {
            k.setOpening(steps[i], 0);
            row[g.STATE] = g.S_WALK;
            row[g.WAIT] = 0;
            row[g.ROUTE_VER] = batch.version;
            started += 1;
        } else {
            // An isolated guest waits for a usable path instead of jumping
            // across the obstruction or searching again on every tick.
            k.clearRoute(steps[i]);
            row[g.STATE] = g.S_PAUSE;
            row[g.WAIT] = 2;
        }
    }
    return started;
}

test {
    _ = @import("guest_route_test.zig");
}
