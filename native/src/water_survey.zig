//! WaterHabitat's survey of a land region. A pool's first shore and the
//! order of its flood determine both the swim home and random destinations.
const gd = @import("gdext.zig");
const map = @import("map.zig");
const List = @import("spatial.zig").List;
const dirs = [4][2]i64{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } };

/// Another bank must be a private island touching only this pool.
/// A bridged water cell still counts here, though it cannot be swum.
fn island(m: *map.Map, r: i32, seen: []const u8) bool {
    if (!m.isExhibit(r)) return false;
    for (m.regionInfo(r).?.shore) |id| {
        const x = @rem(id, m.n);
        const z = @divTrunc(id, m.n);
        for (dirs) |dir| {
            const nx = x + dir[0];
            const nz = z + dir[1];
            if (m.isWater(nx, nz) and m.fenceBetween(x, z, nx, nz) == map.FENCE_NONE and
                seen[m.index(nx, nz)] != 1) return false;
        }
    }
    return true;
}

/// Output doubles as the BFS queue of (water cell, predecessor) pairs.
/// Rejected components are rolled back but stay visited for this survey.
pub fn survey(m: *map.Map, region: i64, wild: bool, out: *List(i32)) void {
    out.clear();
    const info = m.regionInfo(region) orelse return;
    if (info.shore.len == 0 or (!wild and !m.isExhibit(region))) return;
    const seen = gd.allocator.alloc(u8, @intCast(m.n * m.n)) catch return;
    defer gd.allocator.free(seen);
    @memset(seen, 0); // 0 unvisited, 1 current component, 2 finished
    const touched = gd.allocator.alloc(bool, m.regionCount()) catch return;
    defer gd.allocator.free(touched);
    @memset(touched, false);
    var banks: List(i32) = .{};
    defer banks.deinit();

    for (info.shore) |shore| {
        const sx = @rem(shore, m.n);
        const sz = @divTrunc(shore, m.n);
        for (dirs) |side| {
            const fx = sx + side[0];
            const fz = sz + side[1];
            if (!m.isWater(fx, fz) or m.bridgeAt(fx, fz) != 0 or
                m.fenceBetween(sx, sz, fx, fz) != map.FENCE_NONE) continue;
            const first = m.index(fx, fz);
            if (seen[first] != 0 or (wild and m.isSea(fx, fz))) continue;

            const start = out.len;
            out.push(@intCast(first));
            out.push(shore);
            seen[first] = 1;
            banks.clear();
            var enclosed = true;
            var i = start;
            while (i < out.len) : (i += 2) {
                const cell = out.items[i];
                const x = @rem(cell, m.n);
                const z = @divTrunc(cell, m.n);
                for (dirs) |dir| {
                    const nx = x + dir[0];
                    const nz = z + dir[1];
                    // An outer fence closes the pool even at the map edge.
                    if (m.fenceBetween(x, z, nx, nz) != map.FENCE_NONE) continue;
                    if (!m.inBounds(nx, nz)) {
                        enclosed = false;
                        continue;
                    }
                    const next = m.index(nx, nz);
                    if (m.isWater(nx, nz) and m.bridgeAt(nx, nz) == 0) {
                        if (seen[next] != 0) continue;
                        seen[next] = 1;
                        out.push(@intCast(next));
                        out.push(cell);
                    } else if (m.isWalkable(nx, nz)) {
                        const other = m.regionAt(nx, nz);
                        if (other == region) continue;
                        if (other < 0) {
                            enclosed = false;
                        } else if (!touched[@intCast(other)]) {
                            touched[@intCast(other)] = true;
                            banks.push(other);
                        }
                    }
                }
            }
            for (banks.slice()) |other| {
                touched[@intCast(other)] = false;
                if (enclosed and !island(m, other, seen)) enclosed = false;
            }
            i = start;
            while (i < out.len) : (i += 2) seen[@intCast(out.items[i])] = 2;
            if (!enclosed) out.len = start;
        }
    }
}
