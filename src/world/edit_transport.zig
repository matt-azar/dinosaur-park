//! Rectangles use the minimum cell coordinates and exact footprint. A
//! bridge rectangle describes the span. The dry banks or stairs beyond its
//! ends are checked and paved as part of the same edit. As with other edit
//! tools, the caller discards the working grid on failure.
const std = @import("std");
const map = @import("park").map;
const Grid = @import("world_grid.zig").Grid;
const fence = @import("edit_fence.zig");

// scripts/world/park_map.gd
pub const road_width = 4;
pub const track_width = 2;
pub const foot_width_max = 4;
const bridge_max = 60;
const stairs = 2;
const over_max = 9;
const over_clear = 3.8;
const over_camber = 0.2;
const deck_clearance = 1.3;
const deck_rise = 0.5;

pub const Tool = enum {
    path,
    road,
    track,
    bollard,
    remove_bollard,
    remove_path,
    remove_road,
    remove_track,
    bridge_foot,
    bridge_road,
    bridge_track,
    remove_bridge,
};

pub fn apply(grid: *Grid, tool: Tool, x: usize, z: usize, width: usize, depth: usize) !void {
    const n = grid.h.n;
    if (x >= n or z >= n or width == 0 or depth == 0 or width > n - x or depth > n - z)
        return error.InvalidEditBounds;
    switch (tool) {
        .road => if (@min(width, depth) != road_width) return error.InvalidRoadWidth,
        .track => if (@min(width, depth) != track_width) return error.InvalidTrackWidth,
        .remove_track, .remove_road => return removePieces(grid, tool, x, z, width, depth, false, null),
        .bridge_foot, .bridge_road, .bridge_track => {
            // Prefer the longer axis. For a short or square span, the banks
            // may establish the opposite direction.
            for ([_]bool{ depth > width, depth <= width }) |along_z| {
                const span: Span = .{
                    .first = z * n + x,
                    .along_z = along_z,
                    .step = if (along_z) n else 1,
                    .across = if (along_z) 1 else n,
                    .length = if (along_z) depth else width,
                    .lanes = if (along_z) width else depth,
                    .kind = switch (tool) {
                        .bridge_foot => map.BRIDGE_FOOT,
                        .bridge_road => map.BRIDGE_ROAD,
                        .bridge_track => map.BRIDGE_TRACK,
                        else => unreachable,
                    },
                    .over = tool == .bridge_foot and grid.road[z * n + x] != 0,
                };
                if (span.fits(grid)) return span.build(grid);
            }
            return error.InvalidBridgeSpan;
        },
        else => {},
    }

    var changed = false;
    for (z..z + depth) |cz| {
        for (x..x + width) |cx| {
            const i = cz * n + cx;
            if (tool == .remove_bridge) {
                if (grid.bridge[i] != 0) {
                    try removeBridge(grid, i);
                    changed = true;
                }
                continue;
            }
            if (grid.built[i] != 0 or grid.bridge[i] != 0) return error.InvalidTransportCell;
            switch (tool) {
                .path, .road, .track => {
                    if (!canPave(grid, i, tool)) return error.InvalidTransportCell;
                    // Each tour midline cell owns its 2×2 square, so
                    // the last row is only the end of the last piece.
                    const mid = if (depth > width)
                        cx == x and cz + 1 < z + depth
                    else
                        cz == z and cx + 1 < x + width;
                    changed = pave(grid, i, tool, mid) or changed;
                },
                .bollard => {
                    if (grid.path[i] == 0 or grid.water[i] != 0 or grid.road[i] != 0 or grid.track[i] != 0 or entrance(grid, i))
                        return error.InvalidTransportCell;
                    changed = changed or grid.bollard[i] == 0;
                    grid.bollard[i] = 1;
                },
                .remove_bollard => {
                    changed = changed or grid.bollard[i] != 0;
                    grid.bollard[i] = 0;
                },
                .remove_path => {
                    if (entrance(grid, i)) return error.InvalidTransportCell;
                    if (grid.path[i] != 0) {
                        grid.path[i] = 0;
                        grid.bollard[i] = 0;
                        grid.litter[i] = 0;
                        changed = true;
                    }
                },
                else => unreachable,
            }
        }
    }
    if (!changed) return error.MissingTransport;
    switch (tool) {
        .path, .road, .track => {
            for (z..z + depth) |cz| {
                for (x..x + width) |cx| try fence.checkCell(grid, cx, cz);
            }
        },
        else => {},
    }
}

fn entrance(grid: *const Grid, i: usize) bool {
    return i == grid.h.entrance or i == grid.h.entrance2;
}

pub fn canPave(grid: *const Grid, i: usize, way: Tool) bool {
    if (grid.water[i] != 0 or grid.built[i] != 0 or grid.bridge[i] != 0) return false;
    return switch (way) {
        .path => grid.track[i] == 0,
        .road => grid.track[i] == 0 and grid.bollard[i] == 0,
        .track => grid.path[i] == 0 and grid.road[i] == 0,
        else => unreachable,
    };
}

/// Unlike a normal crossing, tour track keeps its own right of way.
/// Preserve both midlines at a right-angle junction.
pub fn pave(grid: *Grid, i: usize, way: Tool, mid: bool) bool {
    const plane = switch (way) {
        .path => grid.path,
        .road => grid.road,
        .track => grid.track,
        else => unreachable,
    };
    const changed = plane[i] == 0 or (way == .track and mid and grid.mid[i] == 0);
    if (way == .path and plane[i] == 0) grid.bollard[i] = 0;
    plane[i] = 1;
    if (way == .track and mid) grid.mid[i] = 1;
    return changed;
}

/// Erasing a single lane should not strand a thinner road or a disconnected
/// track shoulder. Drop each whole piece touched by the brush but keep cells
/// shared with a surviving piece. Legacy narrow roads can still be erased.
pub fn removePieces(g: *Grid, tool: Tool, x: usize, z: usize, width: usize, depth: usize, area: bool, disc: ?@import("paint.zig").Disc) !void {
    const n = g.h.n;
    const track = tool == .remove_track;
    const span: usize = if (track) track_width else road_width;
    const plane = if (track) g.track else g.road;
    var hit = false;
    for (z..z + depth) |cz| {
        for (x..x + width) |cx| {
            const i = cz * n + cx;
            if (disc) |circle| if (!circle.contains(cx, cz)) continue;
            if (g.built[i] != 0 or g.bridge[i] != 0) {
                if (area) continue;
                return error.InvalidTransportCell;
            }
            hit = hit or plane[i] != 0;
        }
    }
    if (!hit) {
        if (area) return;
        return error.MissingTransport;
    }

    const x0 = x -| (span - 1);
    const z0 = z -| (span - 1);
    const x1 = @min(n, x + width + span - 1);
    const z1 = @min(n, z + depth + span - 1);
    const stride = x1 - x0;
    const a = g.arena.allocator();
    const marks = try a.alloc(u8, stride * (z1 - z0));
    defer a.free(marks);
    @memset(marks, 0);
    const drop: u8 = 1;
    const keep: u8 = 2;
    for (z0 -| (span - 1)..z1) |az| {
        anchor: for (x0 -| (span - 1)..x1) |ax| {
            const anchor_id = az * n + ax;
            if (track) {
                if (g.mid[anchor_id] == 0) continue;
            } else {
                if (ax + span > n or az + span > n) continue;
                for (az..az + span) |cz| {
                    const i = cz * n + ax;
                    if (std.mem.findScalar(u8, plane[i..][0..road_width], 0) != null) continue :anchor;
                }
            }
            const touched = ax < x + width and az < z + depth and ax + span > x and az + span > z and g.bridge[anchor_id] == 0 and
                (disc == null or disc.?.touches(ax, az, span, span));
            if (track and touched) g.mid[anchor_id] = 0;
            for (@max(z0, az)..@min(z1, az + span)) |cz| {
                for (@max(x0, ax)..@min(x1, ax + span)) |cx| {
                    marks[(cz - z0) * stride + cx - x0] |= if (touched) drop else keep;
                }
            }
        }
    }
    for (z0..z1) |cz| {
        for (x0..x1) |cx| {
            const i = cz * n + cx;
            const selected = cx >= x and cx < x + width and cz >= z and cz < z + depth and
                (disc == null or disc.?.contains(cx, cz));
            if (g.bridge[i] == 0 and (selected or marks[(cz - z0) * stride + cx - x0] == drop)) {
                plane[i] = 0;
                if (track) g.mid[i] = 0;
            }
        }
    }
}

pub const Span = struct {
    first: usize,
    along_z: bool,
    step: usize,
    across: usize,
    length: usize,
    lanes: usize,
    kind: u8,
    over: bool,

    fn way(self: Span) Tool {
        return switch (self.kind) {
            map.BRIDGE_FOOT => .path,
            map.BRIDGE_TRACK => .track,
            map.BRIDGE_ROAD => .road,
            else => unreachable,
        };
    }

    fn extra(self: Span) usize {
        return if (self.over) stairs else 1;
    }

    pub fn fits(self: Span, grid: *const Grid) bool {
        if (self.length > bridge_max or (self.over and self.length > over_max)) return false;
        switch (self.kind) {
            map.BRIDGE_FOOT => if (self.lanes > foot_width_max) return false,
            map.BRIDGE_ROAD => if (self.lanes != road_width) return false,
            map.BRIDGE_TRACK => if (self.lanes != track_width) return false,
            else => unreachable,
        }
        const n = grid.h.n;
        const start = if (self.along_z) self.first / n else self.first % n;
        if (start < self.extra() or start + self.length + self.extra() > n) return false;
        for (0..self.lanes) |lane| {
            const first = self.first + lane * self.across;
            for (0..self.extra()) |k| {
                for ([_]usize{ first - (k + 1) * self.step, first + (self.length + k) * self.step }) |i| {
                    if (!canPave(grid, i, self.way())) return false;
                    if (self.over and (grid.road[i] != 0 or entrance(grid, i) or grid.bollard[i] != 0)) return false;
                }
            }
        }
        // Dry corners on a ragged bank may be decked over. Every row
        // along the span must actually cross water (or the road below).
        for (0..self.length) |k| {
            var wet = false;
            for (0..self.lanes) |lane| {
                const i = self.first + k * self.step + lane * self.across;
                if (grid.bridge[i] != 0 or grid.built[i] != 0 or entrance(grid, i) or grid.bollard[i] != 0) return false;
                if (self.over) {
                    if (grid.water[i] != 0 or grid.road[i] == 0 or grid.track[i] != 0) return false;
                } else {
                    if ((self.kind != map.BRIDGE_FOOT and grid.path[i] != 0) or
                        (self.kind != map.BRIDGE_ROAD and grid.road[i] != 0) or
                        (self.kind != map.BRIDGE_TRACK and grid.track[i] != 0)) return false;
                    wet = wet or grid.water[i] != 0;
                }
            }
            if (!self.over and !wet) return false;
        }
        return true;
    }

    // Sample the shared edge at lane centers, matching ParkMap._bank_edge_y.
    fn edgeHeight(self: Span, grid: *const Grid, at: usize, end: bool) f64 {
        const stride = grid.h.n + 1;
        const increment: usize = if (self.along_z) 1 else stride;
        var i = at + at / grid.h.n;
        if (end) i += if (self.along_z) stride else 1;
        var sum: f64 = 0;
        for (0..self.lanes) |_| {
            sum += @max(grid.h.level, (@as(f64, grid.heights[i]) + grid.heights[i + increment]) / 2);
            i += increment;
        }
        return sum / real(self.lanes);
    }

    pub fn build(self: Span, grid: *Grid) !void {
        const start = self.first - self.extra() * self.step;
        const end = self.first + (self.length + self.extra() - 1) * self.step;
        if (!self.over) {
            const bank = @import("edit_bank.zig");
            try bank.level(grid, start, self.along_z, self.lanes, false);
            try bank.level(grid, end, self.along_z, self.lanes, true);
        }
        const ha = self.edgeHeight(grid, if (self.over) start else self.first, false);
        const hb = self.edgeHeight(grid, if (self.over) end else end - self.step, true);
        var decks: [bridge_max]f64 = undefined;
        var top: f64 = @max(ha, hb, grid.h.level + deck_clearance);
        if (self.over) {
            for (0..self.length) |k| {
                for (0..self.lanes) |lane| {
                    const i = self.first + k * self.step + lane * self.across;
                    top = @max(top, grid.height(i) + over_clear);
                }
            }
        }
        for (0..self.length) |k| {
            const u = real(k) + 0.5;
            const proportion = u / real(self.length);
            if (self.over) {
                const center = 2 * proportion - 1;
                decks[k] = top + over_camber * (1 - center * center);
            } else {
                const up = @min(top, ha + u * deck_rise, hb + (real(self.length) - u) * deck_rise);
                decks[k] = @max(up, ha + (hb - ha) * proportion);
                for (0..self.lanes) |lane| {
                    const i = self.first + k * self.step + lane * self.across;
                    if (grid.water[i] == 0) {
                        const v = i + i / grid.h.n;
                        const w = grid.h.n + 1;
                        const h = grid.heights;
                        decks[k] = @max(decks[k], @as(f64, @max(h[v], h[v + 1], h[v + w], h[v + w + 1])) + 0.05);
                    }
                }
            }
        }
        var flags: u8 = self.kind;
        if (self.along_z) flags |= map.BRIDGE_ALONG_Z;
        if (self.over) flags |= map.BRIDGE_OVER;
        const count = self.length + self.extra() * 2;
        for (0..count) |k| {
            for (0..self.lanes) |lane| {
                const i = start + k * self.step + lane * self.across;
                _ = pave(grid, i, self.way(), lane == 0);
                if (!self.over and (k == 0 or k + 1 == count)) continue;
                grid.bridge[i] = flags;
                grid.deck[i] = @floatCast(if (k < stairs and self.over)
                    ha + (decks[0] - ha) * (real(k) + 0.5) / stairs
                else if (k >= count - stairs and self.over)
                    hb + (decks[self.length - 1] - hb) * (real(count - 1 - k) + 0.5) / stairs
                else
                    decks[k - self.extra()]);
            }
        }
        for (0..count) |k| {
            for (0..self.lanes) |lane| {
                const i = start + k * self.step + lane * self.across;
                try fence.checkCell(grid, i % grid.h.n, i / grid.h.n);
            }
        }
    }
};

fn real(n: usize) f64 {
    return @floatFromInt(n);
}

/// Take the entire connected deck of the same kind and direction, including
/// stairs. A road underneath an overpass stays intact.
pub fn removeBridge(grid: *Grid, first: usize) !void {
    const n = grid.h.n;
    const code = grid.bridge[first];
    const a = grid.arena.allocator();
    var todo: std.ArrayList(usize) = .empty;
    defer todo.deinit(a);
    try todo.append(a, first);
    grid.bridge[first] = 0;
    while (todo.pop()) |i| {
        grid.deck[i] = 0;
        grid.path[i] = 0;
        grid.bollard[i] = 0;
        grid.litter[i] = 0;
        if (code & map.BRIDGE_OVER == 0) {
            grid.road[i] = 0;
            grid.track[i] = 0;
            grid.mid[i] = 0;
        }
        const x = i % n;
        for ([_]usize{ if (x > 0) i - 1 else i, if (x + 1 < n) i + 1 else i, if (i >= n) i - n else i, if (i + n < grid.bridge.len) i + n else i }) |j| {
            if (grid.bridge[j] == code) {
                try todo.append(a, j);
                grid.bridge[j] = 0;
            }
        }
    }
}

const t = std.testing;
const Search = @import("routes.zig").Search;
const size = 20;

fn testGrid() !Grid {
    const g = try Grid.init(t.allocator, size, 2, 0);
    @memset(g.heights, 1);
    return g;
}

fn testBake(g: *const Grid) !map.Map {
    var m: map.Map = undefined;
    m.init();
    errdefer m.deinit();
    t.allocator.free(try g.bake(t.allocator, &m));
    return m;
}

test "transport rejects malformed rectangles, partial widths and collisions" {
    var g = try testGrid();
    defer g.deinit();
    const max = std.math.maxInt(usize);
    inline for (std.meta.tags(Tool)) |tool| {
        try t.expectError(error.InvalidEditBounds, apply(&g, tool, 1, 2, max, 4));
        try t.expectError(error.InvalidEditBounds, apply(&g, tool, max, 2, 2, 4));
        try t.expectError(error.InvalidEditBounds, apply(&g, tool, 1, max, 2, 4));
        try t.expectError(error.InvalidEditBounds, apply(&g, tool, 0, 0, 2, 0));
    }
    try t.expectError(error.InvalidRoadWidth, apply(&g, .road, 0, 0, 3, 8));
    try t.expectError(error.InvalidTrackWidth, apply(&g, .track, 0, 0, 1, 9));
    try t.expectError(error.InvalidTransportCell, apply(&g, .bollard, 1, 1, 1, 1));
    g.built[0] = 1;
    try t.expectError(error.InvalidTransportCell, apply(&g, .path, 0, 0, 1, 1));
    g.water[1] = 1;
    try t.expectError(error.InvalidTransportCell, apply(&g, .road, 1, 0, 4, 4));
    g.h.entrance = 2;
    g.path[2] = 1;
    try t.expectError(error.InvalidTransportCell, apply(&g, .remove_path, 2, 0, 1, 1));
    try t.expectError(error.InvalidTransportCell, apply(&g, .bollard, 2, 0, 1, 1));
    try t.expectError(error.InvalidBridgeSpan, apply(&g, .bridge_foot, 0, 0, 1, 1));
    try t.expectError(error.InvalidBridgeSpan, apply(&g, .bridge_road, 0, 1, 4, 5));
    try t.expectError(error.MissingTransport, apply(&g, .remove_bridge, 0, 0, size, size));
    g.hp_h[size + 3] = 400;
    try apply(&g, .path, 3, 0, 1, 2);
    try t.expectEqual(400, g.hp_h[size + 3]);
    try t.expect(g.path[3] == 1 and g.path[size + 3] == 1);
}

test "road crossings retain both networks and bollards admit only staff" {
    var g = try testGrid();
    defer g.deinit();
    try apply(&g, .path, 3, 0, 1, size);
    try apply(&g, .road, 0, 6, size, 4);
    try apply(&g, .path, 5, 0, 1, size);
    try apply(&g, .bollard, 3, 10, 1, 1);
    try t.expectError(error.InvalidTransportCell, apply(&g, .bollard, 3, 6, 1, 1));
    try t.expectError(error.InvalidTransportCell, apply(&g, .road, 3, 10, 4, 4));
    var m = try testBake(&g);
    defer m.deinit();
    try t.expect(m.isRoad(3, 7) and m.isVisitorCell(3, 7) and m.isDrivable(3, 7));
    try t.expect(m.isRoad(5, 7) and m.isVisitorCell(5, 7));
    try t.expect(!m.isVisitorCell(3, 10) and m.isStaffCell(3, 10));
    try apply(&g, .remove_bollard, 3, 10, 1, 1);
    try apply(&g, .bollard, 3, 10, 1, 1);
    g.litter[size * 10 + 3] = 0.6;
    try apply(&g, .remove_path, 3, 0, 1, size);
    try t.expectEqual(0, g.bollard[size * 10 + 3]);
    try t.expectEqual(0, g.litter[size * 10 + 3]);
    try t.expectEqual(1, g.road[size * 6 + 3]);
    try apply(&g, .remove_road, 0, 6, size, 4);
    try t.expectEqual(1, g.path[size * 6 + 5]);
}

test "a two-cell tour track has one midline and creates automatic gates" {
    var g = try testGrid();
    defer g.deinit();
    for (0..size) |z| g.hp_v[z * (size + 1) + 10] = 400;
    try apply(&g, .track, 4, 8, 12, 2);
    try apply(&g, .track, 4, 1, 2, 9);
    try t.expectEqual(1, g.mid[size * 8 + 10]);
    try t.expectEqual(0, g.mid[size * 9 + 10]);
    try t.expectEqual(1, g.mid[size * 2 + 4]);
    try t.expectEqual(0, g.mid[size * 2 + 5]);
    try t.expectError(error.InvalidTransportCell, apply(&g, .road, 4, 1, 4, 4));
    try t.expectError(error.InvalidTransportCell, apply(&g, .path, 4, 1, 1, 1));
    var m = try testBake(&g);
    defer m.deinit();
    try t.expect(m.gateBetween(9, 8, 10, 8));
    var search: Search = .{};
    defer search.deinit();
    const start = size * 8 + 8;
    try t.expect((try search.find(&m, .vehicle, start, start + 4, 1)).len > 0);
    try t.expectEqual(0, (try search.find(&m, .bus, start, start + 4, 1)).len);
    try t.expectEqual(0, (try search.find(&m, .dinosaur, start, start + 4, 1)).len);
    try apply(&g, .remove_track, 4, 8, 12, 2);
    try t.expectEqual(0, g.mid[size * 8 + 10]);
    try t.expectEqual(0, g.track[size * 9 + 10]);
}

test "all three water bridges connect banks and have distinct movement rules" {
    for ([_]Tool{ .bridge_foot, .bridge_road, .bridge_track }, [_]usize{ 1, 4, 2 }, [_]u8{ 1, 2, 3 }) |tool, lanes, kind| {
        var g = try testGrid();
        defer g.deinit();
        for (0..size + 1) |z| @memset(g.heights[z * (size + 1) + 8 ..][0..4], -4);
        g.updateWater();
        try apply(&g, tool, 7, 4, 5, lanes);
        var m = try testBake(&g);
        defer m.deinit();
        try t.expectEqual(kind, m.bridgeAt(8, 4));
        try t.expect(m.groundY(19, 9) >= 1.29);
        try t.expectEqual(tool == .bridge_foot, m.isVisitorCell(9, 4));
        try t.expectEqual(tool != .bridge_foot, m.isDrivable(9, 4));
        try t.expectEqual(tool == .bridge_track, m.isWalkable(9, 4));
        const first = size * 4 + 6;
        var search: Search = .{};
        defer search.deinit();
        try t.expectEqual(tool == .bridge_track, (try search.find(&m, .dinosaur, first, first + 6, 1)).len > 0);
        try t.expectEqual(tool != .bridge_foot, (try search.find(&m, .vehicle, first, first + 6, 12)).len > 0);
        if (tool == .bridge_track) {
            try t.expectEqual(1, g.mid[first]);
            try t.expectEqual(0, g.mid[first + size]);
        }
        try t.expectError(error.InvalidTransportCell, apply(&g, .remove_path, 8, 4, 1, 1));
        try apply(&g, .remove_bridge, 8, 4, 1, 1);
        for (0..lanes) |lane| {
            for (7..12) |x| {
                const id = (4 + lane) * size + x;
                try t.expectEqual(0, g.path[id] | g.road[id] | g.track[id] | g.mid[id] | g.bridge[id]);
                try t.expectEqual(0, g.deck[id]);
            }
        }
    }
}

test "an overpass carries people above a road, with stairs and a clear road after removal" {
    var g = try testGrid();
    defer g.deinit();
    try apply(&g, .road, 0, 7, size, 4);
    try apply(&g, .bridge_foot, 8, 7, 2, 4);
    var m = try testBake(&g);
    defer m.deinit();
    try t.expectEqual(map.BRIDGE_FOOT | map.BRIDGE_ALONG_Z | map.BRIDGE_OVER, m.bridgeAt(8, 7));
    try t.expect(m.isVisitorCell(8, 7) and m.isDrivable(8, 7));
    try t.expect(!m.isDrivable(8, 5) and m.isVisitorCell(8, 5));
    try t.expect(m.groundY(17, 17) - m.roadY(17, 17) > 3.79);
    try t.expect(g.deck[size * 5 + 8] < g.deck[size * 6 + 8]);
    try t.expectError(error.InvalidTransportCell, apply(&g, .remove_road, 8, 7, 1, 1));
    try apply(&g, .remove_bridge, 8, 8, 1, 1);
    try t.expectEqual(1, g.road[size * 7 + 8]);
    try t.expectEqual(0, g.path[size * 7 + 8] | g.bridge[size * 5 + 8] | g.bridge[size * 12 + 9]);
}

test "removing part of a road or tour piece drops its width, but keeps the intersecting street" {
    var g = try testGrid();
    defer g.deinit();
    try apply(&g, .road, 0, 7, size, 4);
    try apply(&g, .road, 4, 0, 4, 11);
    try apply(&g, .remove_road, 3, 9, 1, 1);
    for (7..11) |z| {
        for (0..4) |x| try t.expectEqual(0, g.road[z * size + x]);
        for (4..size) |x| try t.expectEqual(1, g.road[z * size + x]);
    }
    try apply(&g, .track, 0, 13, 12, 2);
    try apply(&g, .remove_track, 5, 14, 1, 1);
    try t.expectEqual(0, g.mid[13 * size + 4]);
    for (13..15) |z| {
        try t.expectEqual(1, g.track[z * size + 4]);
        try t.expectEqual(0, g.track[z * size + 5]);
        try t.expectEqual(1, g.track[z * size + 6]);
    }
}
