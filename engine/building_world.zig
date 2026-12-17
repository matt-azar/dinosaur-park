//! Building records, collision cells, navigation gates, and visual rows
//! describe the same lots. Check them together on load and before edits.
const std = @import("std");
const park = @import("park");
const records = @import("building_records.zig");
const site = @import("building_site.zig");
const visual = @import("building_visual.zig");
const Table = records.Table;
const Entry = records.Entry;
const Data = @import("catalog.zig").Data;
const Grid = @import("world_grid.zig").Grid;
const Row = @import("viewer/scenery.zig").Row;
const Map = park.map.Map;

pub fn isLot(row: Row) bool {
    return switch (row.kind) {
        .conifer, .cycad, .broadleaf, .giant, .rock => false,
        else => true,
    };
}

fn checkPair(table: *const Table, data: *const Data, e: Entry) !void {
    const kind = e.definition(data).kind;
    if (kind != .dome and kind != .dome_entrance) {
        if (e.pair != 0) return error.InvalidDomePair;
        return;
    }
    const other = table.get(e.pair) orelse return error.InvalidDomePair;
    const match = other.definition(data).kind;
    if (other.pair != e.id or
        (if (kind == .dome) match != .dome_entrance else match != .dome)) return error.InvalidDomePair;
    const w, const d = e.size(data);
    const ow, const od = other.size(data);
    // Twice the center separation. The tunnel must be shorter than 30 tiles.
    const dx = (@as(i32, e.site.x) - other.site.x) * 2 + w - ow;
    const dz = (@as(i32, e.site.z) - other.site.z) * 2 + d - od;
    if (dx * dx + dz * dz >= 60 * 60) return error.DomeTooFar;
}

/// Reserve both gates while their frames are up. Guests only enter once
/// construction finishes. The pavement belongs to the public after a move.
fn gates(grid: *const Grid, table: *const Table, data: *const Data, tick: u64) ![2]i32 {
    var result: [2]i32 = .{ -1, -1 };
    var prev: ?i32 = null;
    var count: usize = 0;
    const n: i32 = @intCast(grid.h.n);
    for (table.rows.items) |e| {
        const b = e.definition(data);
        if (b.kind != .entrance) continue;
        if (count == 2) return error.EntranceLimit;
        const front = site.front(grid.h.n, b, e.site);
        if (front < 0) return error.InvalidEntranceFront;
        const i: usize = @intCast(front);
        if (grid.path[i] != 1 or grid.bollard[i] | grid.built[i] | grid.water[i] | grid.track[i] | grid.bridge[i] != 0)
            return error.InvalidEntranceFront;
        if (prev) |p| {
            const dx = @mod(p, n) - @mod(front, n);
            const dz = @divTrunc(p, n) - @divTrunc(front, n);
            const gap: i32 = data.settings.entrance_gap;
            if (dx * dx + dz * dz < gap * gap) return error.EntrancesTooClose;
        }
        if (e.ready <= tick) result[count] = front;
        prev = front;
        count += 1;
    }
    return result;
}

pub fn checkDoors(m: *const Map, table: *const Table, data: *const Data) !void {
    for (table.rows.items) |e| {
        const b = e.definition(data);
        if (b.kind == .entrance and site.access(m, b, e.site) < 0) return error.InvalidEntranceFront;
    }
}

/// The draft's arena also owns the short-lived scene projection and mask.
pub fn project(grid: *Grid, table: *const Table, data: *const Data, tick: u64) ![]const Row {
    const a = grid.arena.allocator();
    const n: usize = grid.h.n;
    const rows = try a.alloc(Row, table.rows.items.len);
    const taken = try a.alloc(bool, n * n);
    @memset(taken, false);
    const g = try gates(grid, table, data, tick);
    grid.h.entrance = g[0];
    grid.h.entrance2 = g[1];
    for (table.rows.items, rows) |e, *row| {
        try checkPair(table, data, e);
        const b = e.definition(data);
        const w, const d = e.size(data);
        const x: usize = e.site.x;
        const z: usize = e.site.z;
        if (x + w > n or z + d > n) return error.InvalidBuildingSite;
        const h = grid.heights[z * (n + 1) + x];
        for (0..d) |dz| {
            for (0..w) |dx| {
                const i = (z + dz) * n + x + dx;
                const v = i + z + dz;
                const expected = site.builtCode(b, e.site.rotation, dx, dz);
                if (taken[i] or grid.built[i] != expected or grid.path[i] != @intFromBool(expected == 0) or
                    grid.water[i] | grid.road[i] | grid.track[i] | grid.bridge[i] | grid.bollard[i] | grid.tree[i] != 0)
                    return error.BuildingFootprintMismatch;
                if ((dx != 0 and grid.hp_v[v] > 0) or (dz != 0 and grid.hp_h[i] > 0)) return error.FenceThroughBuilding;
                if (grid.heights[v] != h or grid.heights[v + 1] != h or grid.heights[v + n + 1] != h or grid.heights[v + n + 2] != h)
                    return error.UnevenFoundation;
                taken[i] = true;
            }
        }
        row.* = visual.styled(b, e.site.x, e.site.z, e.site.rotation, grid.h.cell, h, e.ready <= tick, e.food_theme);
    }
    for (grid.built, taken) |built, claimed| if (built != 0 and !claimed) return error.UnclaimedBuilding;
    return rows;
}

pub fn validate(a: std.mem.Allocator, bytes: []const u8, m: *const Map, scenery: []const Row, table: *const Table, data: *const Data, tick: u64) !void {
    if (table.rows.items.len == 0) {
        if (m.gate[0] != -1 or m.gate[1] != -1) return error.InvalidEntranceFront;
        for (m.flags) |flags| if (flags & park.map.BUILT != 0) return error.UnclaimedBuilding;
        for (scenery) |row| if (isLot(row)) return error.UnclaimedBuilding;
        return;
    }
    if (scenery.len < table.rows.items.len) return error.MissingBuildingScenery;
    var grid = try Grid.restore(a, bytes);
    defer grid.deinit();
    const rows = try project(&grid, table, data, tick);
    if (grid.h.entrance != m.gate[0] or grid.h.entrance2 != m.gate[1]) return error.InvalidEntranceFront;
    try checkDoors(m, table, data);
    const start = scenery.len - rows.len;
    for (scenery[0..start]) |row| if (isLot(row)) return error.UnclaimedBuilding;
    for (scenery[start..], rows) |actual, expected| {
        if (!std.meta.eql(actual, expected)) return error.BuildingSceneryMismatch;
    }
}

test "gate paving, dome links and public gardens remain part of the same transaction" {
    const t = std.testing;
    var c = try @import("catalog.zig").Catalog.defaults(t.allocator);
    defer c.deinit();
    const data = c.data();
    var grid = try Grid.init(t.allocator, 64, data.settings.cell, data.settings.water_level);
    defer grid.deinit();
    var table = Table{};
    defer table.deinit(t.allocator);
    @memset(grid.heights, 2);
    for ([_][]const u8{ "entrance", "entrance", "grand_garden", "dome_entrance", "viewing_dome" }, [_]records.Site{ .{ .x = 1, .z = 4 }, .{ .x = 40, .z = 4 }, .{ .x = 18, .z = 18 }, .{ .x = 21, .z = 8 }, .{ .x = 33, .z = 17 } }) |id, s| {
        const kind = try records.typeIndex(data, id);
        if (data.buildings[kind].kind == .dome_entrance) grid.path[10 * 64 + 21] = 1;
        _ = try table.add(t.allocator, data, kind, s, 0);
        try site.place(&grid, &data.buildings[kind], s);
    }
    try t.expectError(error.InvalidDomePair, project(&grid, &table, data, 0));
    table.rows.items[3].pair = 5;
    table.rows.items[4].pair = 4;
    const frames = try project(&grid, &table, data, 0);
    try t.expectEqual(-1, grid.h.entrance);
    try t.expectEqual(.pad, frames[0].kind);
    const done = try project(&grid, &table, data, 200);
    try t.expectEqual(.gate, done[1].kind);
    try t.expectEqual(10 * 64 + 3, grid.h.entrance);
    try t.expectEqual(10 * 64 + 42, grid.h.entrance2);
    grid.path[18 * 64 + 22] = 0;
    try t.expectError(error.BuildingFootprintMismatch, project(&grid, &table, data, 200));
    grid.path[18 * 64 + 22] = 1;
    grid.hp_h[20 * 64 + 22] = 1;
    try t.expectError(error.FenceThroughBuilding, project(&grid, &table, data, 200));
    grid.hp_h[20 * 64 + 22] = 0;
    grid.heights[20 * 65 + 22] = 3;
    try t.expectError(error.UnevenFoundation, project(&grid, &table, data, 200));
    grid.heights[20 * 65 + 22] = 2;
    grid.path[10 * 64 + 3] = 0;
    try t.expectError(error.InvalidEntranceFront, project(&grid, &table, data, 200));
}
