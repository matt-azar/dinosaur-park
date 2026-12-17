//! StaffWalker._path_way. Join the staff paths from the same side of
//! the fences, follow them, then walk the final open metres to the door.
//! Commuters without a path or bus can still get to work over dry land.
//! A gardener can take the direct route when the path detour is excessive.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const walk = @import("staff_walk.zig");
const Step = enum { commute, gardening };
pub const Mode = enum { paved, ground, blocked };
pub const speed = 1.8;
pub const empty: i32 = -2;
const reach = 16;

fn square(m: *const park.map.Map, a: i32, b: i32) i64 {
    const x = @mod(a, m.n) - @mod(b, m.n);
    const z = @divTrunc(a, m.n) - @divTrunc(b, m.n);
    return x * x + z * z;
}

pub fn anchor(s: *const Sim, tile: i32) i32 {
    const g = &s.visits.graph;
    if (g.accepts(tile, .staff)) return tile;
    if (g.nodes.len <= 1 or tile < 0 or tile >= g.refs.len) return -1;
    const m = &park.world.get().map;
    const region = m.regionOf(@mod(tile, m.n), @divTrunc(tile, m.n));
    var radius: u16 = 4;
    while (radius <= 2 * m.n) : (radius *= 2) {
        const near = walk.access(m, tile, radius);
        if (near < 0) continue;
        if (region < 0 or m.region[@intCast(near)] == region) return near;
        return walk.nearby(m, tile, reach, region);
    }
    return -1;
}

fn outside(s: *const Sim, entry: @import("../buildings/building_records.zig").Entry, paths_only: bool) i32 {
    const m = &park.world.get().map;
    const width, const depth = entry.size(s.catalog.?.data());
    const x: i64 = entry.site.x;
    const z: i64 = entry.site.z;
    var best: i32 = -1;
    var best_score: f64 = std.math.inf(f64);
    // As in Shifts.door, any adjacent staff path wins, bollards included.
    // Otherwise prefer open ground on the side nearest the paths.
    for ([_]bool{ true, false }) |paved| {
        if (!paved and paths_only) break;
        for ([_]u8{ 0, 1, 3, 2 }) |offset| {
            const side = (entry.site.rotation + offset) % 4;
            const length: i64 = if (side & 1 == 0) width else depth;
            const dx: i64 = if (side == 1) 1 else if (side == 3) -1 else 0;
            const dz: i64 = if (side == 0) 1 else if (side == 2) -1 else 0;
            var k: i64 = 0;
            while (k < length) : (k += 1) {
                const along = @divTrunc(length, 2) + if (k & 1 == 0) @divTrunc(k, 2) else -@divTrunc(k + 1, 2);
                const cx = x + if (dx == 0) along else if (dx > 0) @as(i64, width) else -1;
                const cz = z + if (dz == 0) along else if (dz > 0) @as(i64, depth) else -1;
                if (!m.inBounds(cx, cz) or m.fenceBetween(cx, cz, cx - dx, cz - dz) != park.map.FENCE_NONE) continue;
                const tile: i32 = @intCast(m.index(cx, cz));
                if (paved) {
                    if (m.isStaffCell(cx, cz)) return tile;
                    continue;
                }
                if (!m.isWalkable(cx, cz)) continue;
                const near = anchor(s, tile);
                const gap: f64 = if (near < 0) 1000 else @sqrt(@as(f64, @floatFromInt(square(m, near, tile))));
                const score = gap + if (m.isRoad(cx, cz)) @as(f64, 3) else 0;
                if (score >= best_score) continue;
                best_score = score;
                best = tile;
            }
        }
    }
    return best;
}

/// StaffWalker.home_cell for a walker who may not cross open ground.
pub fn entrance(s: *const Sim, entry: @import("../buildings/building_records.zig").Entry) i32 {
    return outside(s, entry, true);
}

/// The roster's derived cache is discarded along with the old map graph.
pub fn door(s: *const Sim, lot: u32) i32 {
    if (lot == 0) return park.world.get().map.gate[0];
    const i = s.buildings.index(lot) orelse return -1;
    const doors = s.ops.services.doors;
    const current = s.ops.built_for == s.input.graph_version and i < doors.len;
    if (current and doors[i] != empty) return doors[i];
    const value = outside(s, s.buildings.rows.items[i], false);
    if (current) doors[i] = value;
    return value;
}

fn over(s: *Sim, from: i32, to: i32) ![]const i32 {
    const m = &park.world.get().map;
    return s.ops.services.grounds.route.find(m, .dinosaur, from, to, 1);
}

fn via(s: *Sim, path: *walk.Path, from: i32, to: i32) !bool {
    const start = anchor(s, from);
    const end = anchor(s, to);
    if (start < 0 or end < 0) return false;
    const graph = &s.visits.graph;
    graph.search(start, .staff);
    const paved = graph.path(end) orelse return false;
    if (start != from) {
        const first = try over(s, from, start);
        if (first.len == 0) return false;
        try path.cells.appendSlice(s.allocator, first[1..]);
    }
    try path.cells.appendSlice(s.allocator, paved);
    if (end != to) {
        const last = try over(s, end, to);
        if (last.len == 0) return false;
        try path.cells.appendSlice(s.allocator, last[1..]);
    }
    return true;
}

pub fn plan(s: *Sim, path: *walk.Path, from: i32, to: i32, use: Step) !Mode {
    path.finish();
    const m = &park.world.get().map;
    if (from < 0 or to < 0 or from >= m.n * m.n or to >= m.n * m.n) return .blocked;
    if (from == to) return .paved;
    const linked = try via(s, path, from, to);
    if (linked and use == .commute) return .paved;
    const direct = try over(s, from, to);
    // The shipping comparison includes the starting point in both paths.
    if (linked and (direct.len == 0 or (path.cells.items.len + 1) * 2 <= direct.len * 3 + 16)) return .paved;
    if (direct.len == 0) {
        path.finish();
        return .blocked;
    }
    try path.set(s.allocator, direct[1..]);
    return .ground;
}
