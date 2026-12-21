//! Derive a safari trip from the settled track after a map edit. A station
//! may touch either half of the track. Only the midline carries a jeep.
const std = @import("std");
const park = @import("park");
const map = park.map;
const Map = map.Map;
const Allocator = std.mem.Allocator;
const steps = park.route;

/// A simple circuit through the boarding tile, or an empty slice if the
/// station is on an open line or spur. The caller owns the returned cells.
/// The last step back to the first tile is implicit in both public APIs.
pub fn circuit(a: Allocator, m: *const Map, access: i32) ![]i32 {
    return find(a, m, access, .loop);
}

/// Prefer a circuit, otherwise retrace a reachable line. As for Vehicle's
/// tour_open, a useful trip has at least six points counting the return to
/// the station. An empty slice means the station cannot board anyone.
pub fn route(a: Allocator, m: *const Map, access: i32) ![]i32 {
    return find(a, m, access, .tour);
}

fn track(m: *const Map, x: i64, z: i64) bool {
    if (!m.isTrack(x, z) or !m.isDrivable(x, z) or m.isBuilt(x, z)) return false;
    const bridge = m.bridgeAt(x, z);
    if (bridge == 0) return !m.isWater(x, z);
    return bridge & 3 == map.BRIDGE_TRACK;
}

fn boarding(m: *const Map, access: i32) ?usize {
    if (!m.hasCells() or m.n > 1024 or access < 0 or access >= m.n * m.n) return null;
    const x = @mod(access, m.n);
    const z = @divTrunc(access, m.n);
    if (!track(m, x, z)) return null;
    if (m.flagsAt(x, z) & map.TRACK_MID != 0) return m.index(x, z);
    // TRACK_HALF widens each point to the east, south and southeast.
    const legal = steps.vehicleSteps(m, @intCast(x), @intCast(z));
    for ([_]u3{ 1, 3, 7 }) |d| {
        if (legal & (@as(u8, 1) << d) == 0) continue;
        const cx = x + steps.STEP_X[d];
        const cz = z + steps.STEP_Z[d];
        if (m.flagsAt(cx, cz) & map.TRACK_MID != 0 and track(m, cx, cz)) return m.index(cx, cz);
    }
    return null;
}

fn aligned(bridge: u8, dx: i64, dz: i64) bool {
    if (bridge == 0) return true;
    return if (bridge & map.BRIDGE_ALONG_Z != 0) dx == 0 else dz == 0;
}

/// Keep the native gate and vehicle corner rules for the entire trip,
/// including its closing leg. Bridge decks run straight to their banks.
fn links(m: *const Map, at: usize) u8 {
    const n: usize = @intCast(m.n);
    const x: i64 = @intCast(at % n);
    const z: i64 = @intCast(at / n);
    var mask = steps.vehicleSteps(m, at % n, at / n);
    for (steps.STEP_X, steps.STEP_Z, 0..) |dx, dz, d| {
        const bit = @as(u8, 1) << @intCast(d);
        if (mask & bit == 0) continue;
        const cx = x + dx;
        const cz = z + dz;
        // Preserve every tile at a right angle, even when its other end
        // would make a tempting diagonal shortcut back to the station.
        const cut = dx != 0 and dz != 0 and
            ((m.flagsAt(cx, z) | m.flagsAt(x, cz)) & map.TRACK_MID != 0);
        if (cut or m.flagsAt(cx, cz) & map.TRACK_MID == 0 or !track(m, cx, cz) or
            !aligned(m.bridge[at], dx, dz) or !aligned(m.bridgeAt(cx, cz), dx, dz))
            mask &= ~bit;
    }
    return mask;
}

const Trip = struct {
    end: usize,
    count: usize,
    backtrack: bool,
};

fn find(a: Allocator, m: *const Map, access: i32, purpose: enum { loop, tour }) ![]i32 {
    const start = boarding(m, access) orelse return &.{};
    var delta: [8]i64 = undefined;
    for (&delta, steps.STEP_X, steps.STEP_Z) |*v, dx, dz| v.* = dz * m.n + dx;

    // A direction byte doubles as the visited mark and the way back up
    // the search tree. Each tile is pushed and popped at most once. This
    // lets a jeep ignore dead-end branches even on a very long circuit.
    const unseen = 255;
    const root = 8;
    const came = try a.alloc(u8, m.flags.len);
    defer a.free(came);
    @memset(came, unseen);
    came[start] = root;
    var at = start;
    var count: usize = 1;
    var best: ?Trip = null;
    while (true) {
        const mask = links(m, at);
        const from = came[at];
        var available: u8 = 0;
        var closes = false;
        for (delta, 0..) |offset, d| {
            const bit = @as(u8, 1) << @intCast(d);
            if (mask & bit == 0) continue;
            const next: usize = @intCast(@as(i64, @intCast(at)) + offset);
            if (next == start) closes = true;
            if (came[next] == unseen) available |= bit;
        }
        if (available != 0) {
            // Travel straight if possible, otherwise use E W S N then
            // the diagonals, the same tie order as ParkMap.tour_route.
            const d: u8 = if (from != root and available & (@as(u8, 1) << @intCast(from)) != 0)
                from
            else
                @ctz(available);
            at = @intCast(@as(i64, @intCast(at)) + delta[d]);
            came[at] = d;
            count += 1;
            continue;
        }
        if (closes and count >= 4 and (purpose == .loop or count >= 5)) {
            best = .{ .end = at, .count = count, .backtrack = false };
            break;
        }
        if (!closes and purpose == .tour and count >= 4 and (best == null or count > best.?.count))
            best = .{ .end = at, .count = count, .backtrack = true };
        if (from == root) break;
        at = @intCast(@as(i64, @intCast(at)) - delta[from]);
        count -= 1;
    }
    const trip = best orelse return &.{};
    const len = if (trip.backtrack) 2 * (trip.count - 1) else trip.count;
    const out = try a.alloc(i32, len);
    at = trip.end;
    var i = trip.count;
    while (i > 0) {
        i -= 1;
        out[i] = @intCast(at);
        if (i > 0) at = @intCast(@as(i64, @intCast(at)) - delta[came[at]]);
    }
    std.debug.assert(at == start);
    for (trip.count..len) |j| out[j] = out[len - j];
    return out;
}

const t = std.testing;
const side = 12;
const mid = map.TRACK | map.TRACK_MID;

fn fixture() !*Map {
    const m = &park.world.get().map;
    const clear: [side * side]u8 = @splat(0);
    const deck: [side * side]f32 = @splat(0);
    try t.expect(m.setCells(side, &clear, &clear, &clear, &clear, &clear, &clear, &clear, &clear, &clear, &deck));
    return m;
}
fn set(m: *Map, x: i64, z: i64, bits: u8, bridge: u8) void {
    _ = m.setCell(z * m.n + x, bits, bridge, 0, 0, false);
}
fn line(m: *Map, x0: i64, z0: i64, dx: i64, dz: i64, len: usize) void {
    for (0..len) |k| {
        const offset: i64 = @intCast(k);
        set(m, x0 + dx * offset, z0 + dz * offset, mid, 0);
    }
}
fn rectangle(m: *Map) void {
    line(m, 2, 2, 1, 0, 6);
    line(m, 2, 6, 1, 0, 6);
    line(m, 2, 2, 0, 1, 5);
    line(m, 7, 2, 0, 1, 5);
}

test "tour station on the shoulder follows a full circuit, including each corner, past a dead end" {
    defer park.world.shutdown();
    const m = try fixture();
    rectangle(m);
    line(m, 8, 2, 1, 0, 4);
    set(m, 3, 3, map.TRACK, 0);
    // The shoulder sees two midlines. West is preferred to north.
    const loop = try circuit(t.allocator, m, 3 * side + 3);
    defer t.allocator.free(loop);
    try t.expectEqual(18, loop.len);
    try t.expectEqual(3 * side + 2, loop[0]);
    try t.expectEqual(4 * side + 2, loop[1]);
    var seen: [side * side]bool = @splat(false);
    for (loop, 0..) |at, i| {
        try t.expect(!seen[@intCast(at)]);
        seen[@intCast(at)] = true;
        const next = loop[(i + 1) % loop.len];
        try t.expect(@abs(next - at) == 1 or @abs(next - at) == side);
    }
    for ([_]i32{ 2 * side + 2, 2 * side + 7, 6 * side + 2, 6 * side + 7 }) |corner| try t.expect(seen[@intCast(corner)]);
    const next = try route(t.allocator, m, 3 * side + 3);
    defer t.allocator.free(next);
    try t.expectEqualSlices(i32, loop, next);
    const dead_end = try circuit(t.allocator, m, 2 * side + 10);
    defer t.allocator.free(dead_end);
    try t.expectEqual(0, dead_end.len);
}

test "tour station out and back needs four distinct points and no closing duplicate" {
    defer park.world.shutdown();
    const m = try fixture();
    const start = 2 * side + 2;
    for (0..4) |i| {
        set(m, 2 + @as(i64, @intCast(i)), 2, mid, 0);
        const path = try route(t.allocator, m, start);
        defer t.allocator.free(path);
        if (i < 3) try t.expectEqual(0, path.len) else try t.expectEqualSlices(i32, &.{ start, start + 1, start + 2, start + 3, start + 2, start + 1 }, path);
    }
    for ([_]i32{ -1, side * side, start, start + 4 }) |id| {
        const result = try circuit(t.allocator, m, id);
        defer t.allocator.free(result);
        try t.expectEqual(0, result.len);
    }
    // A disconnected loop cannot supply a return to this station.
    line(m, 5, 7, 1, 0, 4);
    line(m, 5, 9, 1, 0, 4);
    line(m, 5, 7, 0, 1, 3);
    line(m, 8, 7, 0, 1, 3);
    set(m, 3, 2, map.TRACK_MID, 0);
    const gone = try route(t.allocator, m, start);
    defer t.allocator.free(gone);
    try t.expectEqual(0, gone.len);
}

test "tour station at the attractions park boards its 66-cell midline after construction" {
    defer park.world.shutdown();
    var data = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    const island = try @import("../../world/island.zig").create(t.allocator, &data, 12345, 128);
    defer t.allocator.free(island.bytes);
    const input = try @import("../../saves/format.zig").Capture.parse(island.bytes);
    var s = try @import("../simulation/simulation.zig").Simulation.init(input, t.allocator);
    defer s.deinit();
    try @import("../simulation/command.zig").load(&s, @import("content").file("examples/attractions.json"));
    while (s.time.tick < 615) try s.step();
    const station = s.buildings.get(15).?;
    try t.expectEqual(.tour, station.definition(data.data()).kind);
    try t.expect(station.ready <= s.time.tick);
    const m = &park.world.get().map;
    const access = @import("../buildings/building_site.zig").trackAccess(m, station.definition(data.data()), station.site);
    try t.expectEqual(25 * 128 + 48, access); // The station touches the outer half first.
    const cells = try route(t.allocator, m, access);
    defer t.allocator.free(cells);
    const loop = try circuit(t.allocator, m, access);
    defer t.allocator.free(loop);
    try t.expectEqualSlices(i32, loop, cells);
    try t.expectEqual(66, cells.len);
    try t.expectEqual(25 * 128 + 47, cells[0]);
    var seen: [128 * 128]bool = @splat(false);
    for (cells, 0..) |cell, i| {
        const at: usize = @intCast(cell);
        try t.expect(!seen[at]);
        seen[at] = true;
        try t.expect(m.flags[at] & mid == mid);
        const next = cells[(i + 1) % cells.len];
        try t.expect(@abs(cell - next) == 128 or @abs(cell - next) == 1);
    }
    for (m.flags, 0..) |flags, i| try t.expectEqual(flags & map.TRACK_MID != 0, seen[i]);
}

fn expectLoop(m: *const Map, start: i32, expected: usize) !void {
    const result = try circuit(t.allocator, m, start);
    defer t.allocator.free(result);
    try t.expectEqual(expected, result.len);
}

test "tour station uses automatic fence gates and only crosses a track bridge along its axis" {
    defer park.world.shutdown();
    const m = try fixture();
    rectangle(m);
    const start = 2 * side + 2;
    try t.expect(m.setEdge(1, 2 * (side + 1) + 4, 1));
    try t.expect(m.gateBetween(3, 2, 4, 2));
    try expectLoop(m, start, 18);
    set(m, 5, 2, mid | map.WATER, 0);
    try expectLoop(m, start, 0);
    set(m, 5, 2, mid | map.WATER, map.BRIDGE_ROAD);
    try expectLoop(m, start, 0);
    set(m, 5, 2, mid | map.WATER, map.BRIDGE_TRACK | map.BRIDGE_ALONG_Z);
    try expectLoop(m, start, 0);
    set(m, 5, 2, mid | map.WATER, map.BRIDGE_TRACK);
    try expectLoop(m, start, 18);
    set(m, 7, 2, mid | map.WATER, map.BRIDGE_TRACK);
    try expectLoop(m, start, 0);
}

test "tour station follows diagonal track without jumping a fence post or cutting through a building" {
    defer park.world.shutdown();
    const m = try fixture();
    line(m, 2, 5, 1, -1, 4);
    line(m, 5, 2, 1, 1, 4);
    line(m, 8, 5, -1, 1, 4);
    line(m, 5, 8, -1, -1, 4);
    const start = 5 * side + 2;
    try expectLoop(m, start, 12);
    try t.expect(m.setEdge(1, 5 * (side + 1) + 3, 1));
    try expectLoop(m, start, 0);
    try t.expect(m.setEdge(1, 5 * (side + 1) + 3, map.FENCE_NONE));
    set(m, 3, 5, map.BUILT, 0);
    try expectLoop(m, start, 0);
    set(m, 3, 5, 0, 0);
    try expectLoop(m, start, 12);
}

test "tour station never wraps at a map edge and will not sell a four-tile circuit" {
    defer park.world.shutdown();
    const m = try fixture();
    line(m, side - 2, 0, 1, 0, 2);
    line(m, 0, 1, 1, 0, 2);
    const across = try route(t.allocator, m, side - 2);
    defer t.allocator.free(across);
    try t.expectEqual(0, across.len);
    line(m, 0, 0, 1, 0, 2);
    try expectLoop(m, 0, 4);
    const tiny = try route(t.allocator, m, 0);
    defer t.allocator.free(tiny);
    try t.expectEqual(0, tiny.len);
}

fn junction(a: Allocator, m: *const Map) !void {
    const at = 6 * side + 7;
    const result = try route(a, m, at);
    defer a.free(result);
    try t.expectEqual(14, result.len);
    try t.expectEqual(at, result[0]);
    try t.expectEqual(at + 1, result[1]);
    try t.expectEqual(at + side, result[result.len - 1]);
}

test "tour station between two loops picks east first, even after allocation failure" {
    defer park.world.shutdown();
    const m = try fixture();
    rectangle(m);
    line(m, 7, 6, 1, 0, 4);
    line(m, 7, 10, 1, 0, 4);
    line(m, 7, 6, 0, 1, 5);
    line(m, 10, 6, 0, 1, 5);
    try t.checkAllAllocationFailures(t.allocator, junction, .{m});
    try junction(t.allocator, m);
}
