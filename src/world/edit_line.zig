//! BuildTool.line_plan. Keep the center line separate from its swept cells.
//! Plan crossings first so an approach never paves over a stair or a deck.
const std = @import("std");
const map = @import("park").map;
const Grid = @import("world_grid.zig").Grid;
const road = @import("edit_transport.zig");
const fence = @import("edit_fence.zig");

const Gap = enum { dry, water, traffic };
const Step = struct { i: usize, skip: bool = false };

pub const Plan = struct {
    banks: u64 = 0,
    changed: bool = false,
    warning: ?anyerror = null,

    fn pave(plan: *Plan, g: *Grid, x: usize, z: usize, way: road.Tool, mid: bool) !void {
        if (road.pave(g, z * g.h.n + x, way, mid)) {
            try fence.checkCell(g, x, z);
            plan.changed = true;
        }
    }
};

pub const Line = struct {
    tool: enum { path, road, track },
    x: u16,
    z: u16,
    to_x: u16,
    to_z: u16,
    width: u16 = 1,

    fn lanes(self: Line) usize {
        return switch (self.tool) {
            .path => self.width,
            .road => road.road_width,
            .track => road.track_width,
        };
    }

    fn gap(self: Line, g: *const Grid, i: usize) Gap {
        if (g.bridge[i] != 0) return .dry;
        if (g.water[i] != 0) return .water;
        if (self.tool == .path and g.road[i] != 0 and g.path[i] == 0) return .traffic;
        return .dry;
    }

    /// Returns the number of new road bank cells included in the bridge
    /// price. Paths and tracks charge their dry approaches at ordinary rates.
    pub fn lay(self: Line, g: *Grid) !u64 {
        return (try self.plan(g, true)).banks;
    }

    // A bridge is a separate part of the purchase. Before Engineering,
    // keep the paths on land and use surface crossings over roads.
    pub fn plan(self: Line, g: *Grid, bridges: bool) !Plan {
        const n: usize = g.h.n;
        if (@max(self.x, self.to_x, self.z, self.to_z) >= n or self.lanes() == 0 or
            self.lanes() > road.foot_width_max) return error.InvalidEditBounds;
        const dx = @max(self.x, self.to_x) - @min(self.x, self.to_x);
        const dz = @max(self.z, self.to_z) - @min(self.z, self.to_z);
        const line = try g.arena.allocator().alloc(Step, dx + dz + 1);
        for (0..dx + 1) |k| line[k] = .{ .i = self.z * n + (if (self.to_x >= self.x) self.x + k else self.x - k) };
        for (1..dz + 1) |k| line[dx + k] = .{ .i = (if (self.to_z >= self.z) self.z + k else self.z - k) * n + self.to_x };

        var result: Plan = .{};
        var at: usize = 0;
        while (at < line.len) {
            const first = at;
            const kind = self.gap(g, line[first].i);
            at += 1;
            if (kind == .dry) continue;
            while (at < line.len and self.gap(g, line[at].i) == kind) at += 1;
            if (first != 0 and at < line.len) {
                if (self.crossing(g, line[first - 1].i, line[at].i, kind)) |span| {
                    if (!bridges) {
                        if (kind == .water) result.warning = error.DevelopmentRequired;
                    } else {
                        if (self.tool == .road) {
                            for (0..span.lanes) |lane| {
                                const i = span.first + lane * span.across;
                                if (g.road[i - span.step] == 0) result.banks += 1;
                                if (g.road[i + span.length * span.step] == 0) result.banks += 1;
                            }
                        }
                        try span.build(g);
                        result.changed = true;
                    }
                } else if (kind == .water) {
                    result.warning = if (line[first - 1].i % n != line[at].i % n and line[first - 1].i / n != line[at].i / n)
                        error.BridgeCorner
                    else
                        error.InvalidBridgeSpan;
                }
            } else if (kind == .water) result.warning = error.BridgeBankRequired;
            // An impossible road overpass falls back to a level crossing.
            // Leave unbridgeable water alone and still lay the dry portions.
            if (kind == .water) for (line[first..at]) |*cell| {
                cell.skip = true;
            };
        }
        for (line) |cell| {
            if (cell.skip or g.bridge[cell.i] != 0) continue;
            const x = cell.i % n;
            const z = cell.i / n;
            switch (self.tool) {
                .path => try pathPiece(&result, g, x, z, self.width),
                .road => try roadPiece(&result, g, x, z),
                .track => try trackPiece(&result, g, x, z),
            }
        }
        return result;
    }

    fn crossing(self: Line, g: *const Grid, a: usize, b: usize, kind: Gap) ?road.Span {
        const n: usize = g.h.n;
        const vertical = a % n == b % n;
        if (!vertical and a / n != b / n) return null;
        const step: usize = if (vertical) n else 1;
        const across: usize = if (vertical) 1 else n;
        const width = self.lanes();
        const lo = (width - 1) / 2;
        const center = if (vertical) a % n else a / n;
        if (center < lo or center - lo + width > n) return null;
        var start = @min(a, b) + step - lo * across;
        var end = @max(a, b) - step - lo * across;
        if (kind == .water) {
            // Allow the other lanes to reach a slightly more distant bank.
            // A second patch of water beyond an island is a separate gap.
            var left: usize = 0;
            var right: usize = 0;
            for (0..width) |lane| {
                const offset = lane * across;
                var wet = false;
                var ended = false;
                var i = start + offset;
                while (i <= end + offset) : (i += step) {
                    if (g.water[i] == 0) {
                        ended = wet;
                    } else {
                        if (ended) return null;
                        wet = true;
                    }
                }
                if (g.water[start + offset] != 0) {
                    var k: usize = 0;
                    while (g.water[start + offset - (k + 1) * step] != 0) {
                        k += 1;
                        if (k > road.road_width or k >= (if (vertical) start / n else start % n)) return null;
                    }
                    left = @max(left, k);
                }
                if (g.water[end + offset] != 0) {
                    var k: usize = 0;
                    while (g.water[end + offset + (k + 1) * step] != 0) {
                        k += 1;
                        if (k > road.road_width or k + 1 + (if (vertical) end / n else end % n) >= n) return null;
                    }
                    right = @max(right, k);
                }
            }
            start -= left * step;
            end += right * step;
        }
        const result = road.Span{
            .first = start,
            .along_z = vertical,
            .step = step,
            .across = across,
            .length = (end - start) / step + 1,
            .lanes = width,
            .kind = switch (self.tool) {
                .path => map.BRIDGE_FOOT,
                .road => map.BRIDGE_ROAD,
                .track => map.BRIDGE_TRACK,
            },
            .over = kind == .traffic,
        };
        return if (result.fits(g)) result else null;
    }
};

fn pathPiece(result: *Plan, g: *Grid, x: usize, z: usize, width: usize) !void {
    const n = g.h.n;
    const lo = (width - 1) / 2;
    for (z -| lo..@min(n, z + width - lo)) |cz| {
        for (x -| lo..@min(n, x + width - lo)) |cx| {
            const i = cz * n + cx;
            if (g.road[i] != 0 and g.road[z * n + x] == 0) continue;
            if (road.canPave(g, i, .path)) try result.pave(g, cx, cz, .path, false);
        }
    }
}

fn roadPiece(result: *Plan, g: *Grid, x: usize, z: usize) !void {
    const n = g.h.n;
    if (x < 1 or z < 1 or x + 2 >= n or z + 2 >= n) return;
    for (z - 1..z + 3) |cz| {
        for (x - 1..x + 3) |cx| {
            const i = cz * n + cx;
            if (g.road[i] == 0 and !road.canPave(g, i, .road)) return;
        }
    }
    for (z - 1..z + 3) |cz| {
        for (x - 1..x + 3) |cx| {
            try result.pave(g, cx, cz, .road, false);
        }
    }
}

// ParkMap.track_cells. A fence may clip the shoulder but never creates an
// extra midline on the far side. Keep the real center through every turn.
fn trackPiece(result: *Plan, g: *Grid, x: usize, z: usize) !void {
    const n = g.h.n;
    const i = z * n + x;
    if (!road.canPave(g, i, .track)) return;
    try result.pave(g, x, z, .track, true);
    const v = z * (n + 1) + x;
    const east = x + 1 < n and g.hp_v[v + 1] <= 0 and (g.track[i + 1] != 0 or road.canPave(g, i + 1, .track));
    const south = z + 1 < n and g.hp_h[i + n] <= 0 and (g.track[i + n] != 0 or road.canPave(g, i + n, .track));
    if (east) try result.pave(g, x + 1, z, .track, false);
    if (south) try result.pave(g, x, z + 1, .track, false);
    if (east and south and g.hp_h[i + n + 1] <= 0 and g.hp_v[v + n + 2] <= 0 and
        road.canPave(g, i + n + 1, .track))
        try result.pave(g, x + 1, z + 1, .track, false);
}

// The existing viewer supplies an exact swept rectangle. Restore its two
// center cells without shifting either end of the selection.
pub fn fromDrag(a: @import("edit.zig").Action) ?Line {
    const w = @min(a.width, a.depth);
    if (w == 0 or w > road.foot_width_max) return null;
    const offset = (w - 1) / 2;
    return .{
        .tool = switch (a.tool) {
            .path => .path,
            .road => .road,
            .track => .track,
            else => return null,
        },
        .x = a.x + offset,
        .z = a.z + offset,
        .to_x = a.x + a.width - w + offset,
        .to_z = a.z + a.depth - w + offset,
        .width = w,
    };
}

const t = std.testing;

test "line bridges widen to the longest shore and work from either bank" {
    for ([_]@FieldType(Line, "tool"){ .road, .track, .path }) |tool| {
        var g = try Grid.init(t.allocator, 24, 2, 0);
        defer g.deinit();
        @memset(g.heights, 1);
        for (0..24) |z| @memset(g.water[z * 24 + 9 ..][0..4], 1);
        g.water[8 * 24 + 8] = 1;
        g.water[8 * 24 + 13] = 1;
        const l: Line = .{ .tool = tool, .x = 19, .z = 7, .to_x = 3, .to_z = 7, .width = 2 };
        try t.expectEqual(if (tool == .road) @as(u64, 8) else 0, try l.lay(&g));
        try t.expectEqual(l.lanes() * 6, g.bridge.len - std.mem.countScalar(u8, g.bridge, 0));
        const plane = switch (tool) {
            .path => g.path,
            .road => g.road,
            .track => g.track,
        };
        for (3..20) |x| try t.expectEqual(1, plane[7 * 24 + x]);
        var reverse = l;
        std.mem.swap(u16, &reverse.x, &reverse.to_x);
        try t.expectEqual(0, try reverse.lay(&g));
    }
}

test "line stairs when clear, level crossing at a building, and no corner over water" {
    var g = try Grid.init(t.allocator, 24, 2, 0);
    defer g.deinit();
    @memset(g.heights, 1);
    try road.apply(&g, .road, 0, 9, 24, 4);
    var path = Line{ .tool = .path, .x = 5, .z = 17, .to_x = 5, .to_z = 4, .width = 2 };
    _ = try path.lay(&g);
    for (7..15) |z| for (5..7) |x| {
        try t.expectEqual(map.BRIDGE_FOOT | map.BRIDGE_OVER | map.BRIDGE_ALONG_Z, g.bridge[z * 24 + x]);
    };
    g.built[7 * 24 + 11] = 1;
    path.x = 11;
    path.to_x = 11;
    _ = try path.lay(&g);
    for (9..13) |z| {
        try t.expectEqual(0, g.bridge[z * 24 + 11]);
        try t.expectEqual(1, g.path[z * 24 + 11] & g.road[z * 24 + 11]);
    }
    g.water[3 * 24 + 16] = 1;
    const turn = Line{ .tool = .path, .x = 13, .z = 3, .to_x = 16, .to_z = 6 };
    try t.expectEqual(error.BridgeCorner, (try turn.plan(&g, true)).warning.?);
    path.x = 20;
    path.to_x = 20;
    const crossing = try path.plan(&g, false);
    try t.expect(crossing.changed and crossing.warning == null);
    for (9..13) |z| {
        try t.expectEqual(0, g.bridge[z * 24 + 20]);
        try t.expectEqual(1, g.path[z * 24 + 20] & g.road[z * 24 + 20]);
    }
    try t.expectEqual(0, g.path[3 * 24 + 16]);
    try t.expectEqual(1, g.path[3 * 24 + 15] & g.path[4 * 24 + 16]);
}

test "construct the eight horizontal first path turns agree with gardener.gd including their filled corners" {
    const expected = [_][3]usize{ .{ 11, 64749, 67416 }, .{ 24, 143061, 148395 }, .{ 39, 230292, 238293 }, .{ 56, 334698, 345366 } };
    var g = try Grid.init(t.allocator, 128, 2, 0);
    defer g.deinit();
    @memset(g.heights, 2);
    for (expected, 1..) |row, width| {
        var line = Line{ .tool = .path, .x = 52, .z = 45, .to_x = 59, .to_z = 48, .width = @intCast(width) };
        for (row[1..]) |checksum| {
            @memset(g.path, 0);
            try t.expect((try line.plan(&g, true)).changed);
            try t.expect(!(try line.plan(&g, true)).changed);
            var count: usize = 0;
            var sum: usize = 0;
            for (g.path, 0..) |v, i| {
                if (v == 0) continue;
                count += 1;
                sum += i;
                const x = i % 128;
                const z = i / 128;
                const lo = (width - 1) / 2;
                const hi = width - 1 - lo;
                try t.expect(x >= 52 - lo and x <= 59 + hi and z >= 45 - lo and z <= 48 + hi);
                try t.expect((x >= line.to_x - lo and x <= line.to_x + hi) or (z >= line.z - lo and z <= line.z + hi));
            }
            try t.expectEqual(row[0], count);
            try t.expectEqual(checksum, sum);
            std.mem.swap(u16, &line.x, &line.to_x);
            std.mem.swap(u16, &line.z, &line.to_z);
        }
    }
}
