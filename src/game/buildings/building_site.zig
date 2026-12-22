//! Placement in an edit draft and access on the settled native map.
//! Building.front_cell and BuildTool.site_problem use the minimum footprint
//! corner, with quarter turns from +Z toward +X.
const std = @import("std");
const park = @import("park");
const Grid = @import("../../world/world_grid.zig").Grid;
const Building = @import("content").building.Building;
const terrain = @import("../../world/edit_ground.zig");
const fence = @import("../../world/edit_fence.zig");
const Map = park.map.Map;

pub const Site = @import("building_records.zig").Site;

pub fn dimensions(b: *const Building, rotation: u8) [2]u16 {
    return if (rotation & 1 == 0) b.size else .{ b.size[1], b.size[0] };
}

const Rect = struct {
    x: usize,
    z: usize,
    w: usize,
    d: usize,
    turn: u8,

    fn init(n: usize, b: *const Building, s: Site) ?Rect {
        const w, const d = dimensions(b, s.rotation);
        if (s.rotation > 3 or w == 0 or d == 0 or s.x >= n or s.z >= n or w > n - s.x or d > n - s.z) return null;
        return .{ .x = s.x, .z = s.z, .w = w, .d = d, .turn = s.rotation };
    }

    fn length(r: Rect, side: u8) usize {
        return if (side & 1 == 0) r.w else r.d;
    }

    /// No diagonal neighbors. The first offset is the door, biased toward
    /// the positive axis when the footprint has an even number of cells.
    fn outside(r: Rect, n: usize, side: u8, k: usize) ?usize {
        const mid = r.length(side) / 2;
        const offset = if (k & 1 == 0) mid + k / 2 else mid - (k + 1) / 2;
        return switch (side) {
            0 => if (r.z + r.d < n) (r.z + r.d) * n + r.x + offset else null,
            1 => if (r.x + r.w < n) (r.z + offset) * n + r.x + r.w else null,
            2 => if (r.z != 0) (r.z - 1) * n + r.x + offset else null,
            3 => if (r.x != 0) (r.z + offset) * n + r.x - 1 else null,
            else => unreachable,
        };
    }
};

pub fn front(n: usize, b: *const Building, site: Site) i32 {
    const r = Rect.init(n, b, site) orelse return -1;
    return @intCast(r.outside(n, site.rotation, 0) orelse return -1);
}

/// MAP1 codes. The Grand Garden keeps four public arms and a ring of real
/// paths. The Viewing Dome and its entrance open the ground for their stairs.
pub fn builtCode(b: *const Building, rotation: u8, dx: usize, dz: usize) u8 {
    if (b.walks) {
        if (dx >= 2 and dx <= 6 and dz >= 2 and dz <= 6) {
            if (dx == 2 or dx == 6 or dz == 2 or dz == 6) return 0;
        } else if (dx == 4 or dz == 4) return 0;
    }
    if (b.kind == .dome_entrance) return 2;
    if (b.kind == .dome) {
        if (dx == 1 and dz == 1) return 2;
        const back = switch (rotation) {
            0 => dx == 1 and dz == 0,
            1 => dx == 0 and dz == 1,
            2 => dx == 1 and dz == 2,
            else => dx == 2 and dz == 1,
        };
        if (back) return 2;
    }
    return 1;
}

fn needsPath(b: *const Building) bool {
    if (b.walks) return false;
    return switch (b.kind) {
        .shop, .viewing, .shelter, .tour, .rest, .play, .decor, .attraction, .resort, .cleaning, .tower, .dome_entrance, .guest_services, .clinic, .security, .bus_stop => true,
        else => false,
    };
}

const Way = enum { path, road, track, ground, path_site };

fn fenced(source: anytype, i: usize, side: u8, n: usize) bool {
    // i lies outside the footprint. A barrier on its near edge blocks the door.
    const horizontal = side & 1 == 0;
    const edge = if (horizontal) i + @as(usize, if (side == 2) n else 0) else i + i / n + @as(usize, @intFromBool(side == 3));
    if (@TypeOf(source) == *const Grid)
        return (if (horizontal) source.hp_h else source.hp_v)[edge] > 0;
    return (if (horizontal) source.fence_h else source.fence_v)[edge] != park.map.FENCE_NONE;
}

fn usable(source: anytype, i: usize, comptime way: Way) bool {
    if (@TypeOf(source) == *const Grid) {
        return switch (way) {
            .path => source.path[i] != 0 and source.built[i] == 0 and
                (source.water[i] == 0 or source.bridge[i] & 3 == park.map.BRIDGE_FOOT),
            .road => source.road[i] != 0 and source.built[i] == 0,
            else => unreachable,
        };
    }
    const n: usize = @intCast(source.n);
    const x: i64 = @intCast(i % n);
    const z: i64 = @intCast(i / n);
    return switch (way) {
        .path => source.isVisitorCell(x, z),
        .path_site => source.isStaffCell(x, z),
        .road => source.isRoad(x, z) and source.isDrivable(x, z),
        .track => source.isTrack(x, z) and source.isDrivable(x, z),
        .ground => source.isWalkable(x, z),
    };
}

fn find(source: anytype, r: Rect, comptime way: Way, front_only: bool) i32 {
    const n: usize = if (@TypeOf(source) == *const Grid) source.h.n else @intCast(source.n);
    var fallback: i32 = -1;
    for ([_]u8{ 0, 1, 3, 2 }) |offset| {
        if (front_only and offset != 0) break;
        const side = (r.turn + offset) % 4;
        for (0..r.length(side)) |k| {
            const i = r.outside(n, side, k) orelse break;
            if (!usable(source, i, way) or fenced(source, i, side, n)) continue;
            // Prefer a connected door. An isolated path is still useful to
            // the inspector when the park has no entrance yet.
            if (@TypeOf(source) == *const Map and way == .path and source.reach[i] == 0) {
                if (fallback == -1) fallback = @intCast(i);
                continue;
            }
            return @intCast(i);
        }
    }
    return fallback;
}

/// The crew walks from the curb. A staff path through bollards or dry
/// ground beside the building also works if the usual door is cut off.
pub fn workAccess(map: *const Map, b: *const Building, site: Site) i32 {
    const r = Rect.init(@intCast(map.n), b, site) orelse return -1;
    const door = access(map, b, site);
    if (door >= 0) return door;
    inline for (.{ Way.path_site, Way.ground }) |way| {
        const i = find(map, r, way, false);
        if (i >= 0) return i;
    }
    return -1;
}

pub fn roadAccess(map: *const Map, b: *const Building, site: Site) i32 {
    const r = Rect.init(@intCast(map.n), b, site) orelse return -1;
    return find(map, r, .road, true);
}

pub fn trackAccess(map: *const Map, b: *const Building, site: Site) i32 {
    const r = Rect.init(@intCast(map.n), b, site) orelse return -1;
    return find(map, r, .track, false);
}

/// Access can disappear after terrain and transport edits. Return a guest
/// door for services, the vehicle side for a depot, or dry ground otherwise.
pub fn access(map: *const Map, b: *const Building, site: Site) i32 {
    const n: usize = @intCast(map.n);
    const r = Rect.init(n, b, site) orelse return -1;
    switch (b.kind) {
        .entrance => {
            const i = r.outside(n, r.turn, 0) orelse return -1;
            return if (usable(map, i, .path) and !fenced(map, i, r.turn, n)) @intCast(i) else -1;
        },
        .bus_stop => if (roadAccess(map, b, site) == -1) return -1,
        .bus_depot => return roadAccess(map, b, site),
        else => {},
    }
    if (b.walks) {
        // The garden's arms all lead to this side of the fountain.
        const i = (r.z + 6) * n + r.x + 4;
        return if (usable(map, i, .path)) @intCast(i) else -1;
    }
    if (needsPath(b)) return find(map, r, .path, !b.any_side and b.kind != .bus_stop);
    return find(map, r, .ground, false);
}

fn checkAccess(g: *const Grid, b: *const Building, r: Rect) !?usize {
    const n: usize = g.h.n;
    if (b.kind == .entrance) {
        const i = r.outside(n, r.turn, 0) orelse return error.InvalidEntranceFront;
        if (g.water[i] | g.track[i] | g.bridge[i] | g.built[i] | g.bollard[i] != 0 or
            fenced(g, i, r.turn, n)) return error.InvalidEntranceFront;
        return i;
    }
    if (needsPath(b) and find(g, r, .path, !b.any_side and b.kind != .bus_stop) == -1)
        return error.BuildingNeedsPath;
    if ((b.kind == .bus_stop or b.kind == .bus_depot) and find(g, r, .road, true) == -1)
        return error.BuildingNeedsRoad;
    return null;
}

fn mark(g: *Grid, b: *const Building, r: Rect, present: bool) void {
    for (0..r.d) |dz| {
        for (0..r.w) |dx| {
            const i = (r.z + dz) * g.h.n + r.x + dx;
            const code = builtCode(b, r.turn, dx, dz);
            g.built[i] = if (present) code else 0;
            g.path[i] = @intFromBool(present and code == 0);
        }
    }
}

/// Probe just the cells under the cursor on the live map, or compute
/// the exact foundation mean in a construction draft. Ignore the old
/// footprint only while dragging that building to another site.
fn floor(source: anytype, r: Rect, moving: ?Rect) !f64 {
    const draft = @TypeOf(source) == *const Grid;
    const n: usize = if (draft) source.h.n else @intCast(source.n);
    var lo = std.math.inf(f64);
    var hi = -std.math.inf(f64);
    var sum: f64 = 0;
    for (r.z..r.z + r.d) |z| {
        for (r.x..r.x + r.w) |x| {
            const i = z * n + x;
            if (draft) {
                if (source.built[i] | source.path[i] | source.road[i] | source.track[i] | source.bridge[i] | source.water[i] != 0)
                    return error.BuildingSiteBlocked;
                // The lake comes back over a bed it left dry.
                if (park.world.get().map.lake_drop != 0 and source.height(i) < source.h.level) return error.BuildingSiteBlocked;
            } else {
                const old = if (moving) |o| x >= o.x and x < o.x + o.w and z >= o.z and z < o.z + o.d else false;
                if (!old and (source.flags[i] & (park.map.BUILT | park.map.PATH | park.map.ROAD | park.map.TRACK | park.map.WATER) != 0 or source.bridge[i] != 0))
                    return error.BuildingSiteBlocked;
                // The lake comes back over a bed it left dry.
                if (!old and source.isLakeBed(@intCast(x), @intCast(z))) return error.BuildingSiteBlocked;
            }
            if ((x > r.x and fenced(source, i, 1, n)) or (z > r.z and fenced(source, i, 0, n))) return error.FenceThroughBuilding;
            const h = if (draft) source.height(i) else source.cellHeight(@intCast(x), @intCast(z));
            lo = @min(lo, h);
            hi = @max(hi, h);
            sum += h;
        }
    }
    if (hi - lo >= 2.5) return error.BuildingSiteTooSteep;
    return sum / @as(f64, @floatFromInt(r.w * r.d));
}

/// BuildTool.held_origin puts the cursor on the first of the middle
/// two cells when a side has even length.
pub fn held(b: *const Building, x: u16, z: u16, turn: u8) Site {
    const w, const d = dimensions(b, turn);
    return .{ .x = x -| (w - 1) / 2, .z = z -| (d - 1) / 2, .rotation = turn };
}

/// From the player's chosen turn, look clockwise for a legal front.
/// Keep the chosen turn for open sites, symmetric buildings and bad sites.
pub fn fitTurn(m: *const Map, b: *const Building, x: u16, z: u16, turn: u8, old: ?Site) u8 {
    const road = b.kind == .bus_stop or b.kind == .bus_depot;
    if (!road and (!needsPath(b) or b.any_side)) return turn;
    const n: usize = @intCast(m.n);
    const moving = if (old) |v| Rect.init(n, b, v) else null;
    for (0..4) |delta| {
        const next = (turn + @as(u8, @intCast(delta))) % 4;
        const r = Rect.init(n, b, held(b, x, z, next)) orelse continue;
        if (road and find(m, r, .road, true) < 0) continue;
        if (needsPath(b) and find(m, r, .path_site, !road) < 0) continue;
        _ = floor(m, r, moving) catch continue;
        return next;
    }
    return turn;
}

pub fn place(grid: *Grid, b: *const Building, site: Site) !void {
    const n: usize = grid.h.n;
    const r = Rect.init(n, b, site) orelse return error.InvalidBuildingSite;
    const mean = try floor(@as(*const Grid, grid), r, null);
    const gate = try checkAccess(grid, b, r);
    const was_path = if (gate) |i| grid.path[i] else 0;
    errdefer if (gate) |i| {
        grid.path[i] = was_path;
    };
    if (gate) |i| {
        grid.path[i] = 1;
        try fence.checkCell(grid, i % n, i / n);
    }
    // Check both sides of the perimeter against existing gates and paths.
    // Remove the draft mask before leveling so it does not lock itself.
    {
        mark(grid, b, r, true);
        defer mark(grid, b, r, false);
        for (r.z..r.z + r.d) |z| {
            for (r.x..r.x + r.w) |x| try fence.checkCell(grid, x, z);
        }
    }
    try terrain.apply(grid, .level, r.x, r.z, r.w, r.d, mean);
    mark(grid, b, r, true);
    if (gate) |i| grid.tree[i] = 0;
    for (r.z..r.z + r.d) |z| {
        for (r.x..r.x + r.w) |x| grid.tree[z * n + x] = 0;
    }
}

/// A former entrance's public path stays. Garden paths go with the garden.
pub fn erase(grid: *Grid, b: *const Building, site: Site) void {
    const r = Rect.init(grid.h.n, b, site).?;
    mark(grid, b, r, false);
    if (b.walks) {
        for (r.z..r.z + r.d) |z| {
            for (r.x..r.x + r.w) |x| {
                const i = z * grid.h.n + x;
                grid.bollard[i] = 0;
                grid.litter[i] = 0;
            }
        }
    }
}

const t = std.testing;
const Catalog = @import("../../integration/catalog.zig").Catalog;
const size = 16;

fn flat() !Grid {
    const g = try Grid.init(t.allocator, size, 2, 0);
    @memset(g.heights, 3);
    return g;
}

fn settle(g: *Grid) !Map {
    var m: Map = undefined;
    m.init();
    errdefer m.deinit();
    const bytes = try g.bake(t.allocator, &m);
    t.allocator.free(bytes);
    return m;
}

test "door cells and rectangular footprints rotate about the minimum corner" {
    var data = try Catalog.defaults(t.allocator);
    defer data.deinit();
    const b = data.data().buildingById("restaurant").?;
    const sites = [_]usize{ 7 * size + 6, 6 * size + 7, 4 * size + 6, 6 * size + 4 };
    for (sites, 0..) |door, turn| {
        var g = try flat();
        defer g.deinit();
        const s = Site{ .x = 5, .z = 5, .rotation = @intCast(turn) };
        try t.expectEqual(@as(i32, @intCast(door)), front(size, b, s));
        try t.expectError(error.BuildingNeedsPath, place(&g, b, s));
        g.path[door] = 1;
        try place(&g, b, s);
        try t.expectEqual(6, std.mem.countScalar(u8, g.built, 1));
        var m = try settle(&g);
        defer m.deinit();
        try t.expectEqual(@as(i32, @intCast(door)), access(&m, b, s));
        erase(&g, b, s);
        try t.expectEqual(0, std.mem.countScalar(u8, g.built, 1));
        try t.expectEqual(1, g.path[door]);
    }
    try t.expectEqual(-1, front(size, b, .{ .x = 0, .z = 0, .rotation = 3 }));
    try t.expectEqual(-1, front(size, b, .{ .x = 65535, .z = 0 }));
}

test "an unobstructed front is required unless any side is allowed" {
    var data = try Catalog.defaults(t.allocator);
    defer data.deinit();
    const shop = data.data().buildingById("food_stand").?;
    const gazebo = data.data().buildingById("gazebo").?;
    const s = Site{ .x = 4, .z = 4 };
    var g = try flat();
    defer g.deinit();
    g.path[4 * size + 3] = 1;
    try t.expectError(error.BuildingNeedsPath, place(&g, shop, s));
    try place(&g, gazebo, s);
    var garden = try settle(&g);
    defer garden.deinit();
    try t.expectEqual(4 * size + 3, access(&garden, gazebo, s));
    erase(&g, gazebo, s);
    g.path[6 * size + 4] = 1;
    g.hp_h[6 * size + 4] = 400;
    try t.expectError(error.BuildingNeedsPath, place(&g, shop, s));
    g.hp_h[6 * size + 4] = 0;
    try place(&g, shop, s);
    g.bollard[6 * size + 4] = 1;
    var m = try settle(&g);
    defer m.deinit();
    try t.expectEqual(-1, access(&m, shop, s));
}

test "bus stops need both a road in front and pedestrian access, tracks do not count" {
    var data = try Catalog.defaults(t.allocator);
    defer data.deinit();
    const b = data.data().buildingById("bus_stop").?;
    const s = Site{ .x = 3, .z = 2, .rotation = 1 };
    var g = try flat();
    defer g.deinit();
    const road = 3 * size + 4;
    const path = 2 * size + 2;
    g.track[3 * size + 2] = 1;
    try t.expectError(error.BuildingNeedsPath, place(&g, b, s));
    g.path[path] = 1;
    g.road[4 * size + 3] = 1;
    try t.expectError(error.BuildingNeedsRoad, place(&g, b, s));
    g.road[road] = 1;
    try place(&g, b, s);
    var m = try settle(&g);
    defer m.deinit();
    try t.expectEqual(path, access(&m, b, s));
    try t.expectEqual(road, roadAccess(&m, b, s));
    try t.expectEqual(3 * size + 2, trackAccess(&m, b, s));
}

test "headquarters level the corners and clear trees but respect other foundations" {
    var data = try Catalog.defaults(t.allocator);
    defer data.deinit();
    const b = data.data().buildingById("park_hq").?;
    const s = Site{ .x = 4, .z = 3 };
    var g = try flat();
    defer g.deinit();
    const i = 3 * size + 4;
    try t.expectError(error.InvalidBuildingSite, place(&g, b, .{ .x = 1, .z = 1, .rotation = 4 }));
    try t.expectError(error.InvalidBuildingSite, place(&g, b, .{ .x = 65535, .z = 0 }));
    for ([_][]u8{ g.built, g.path, g.road, g.track, g.bridge, g.water }) |plane| {
        plane[i] = 1;
        try t.expectError(error.BuildingSiteBlocked, place(&g, b, s));
        plane[i] = 0;
    }
    g.hp_h[i + size] = 400;
    try t.expectError(error.FenceThroughBuilding, place(&g, b, s));
    g.hp_h[i + size] = 0;
    g.hp_v[i + 3 + 1] = 400;
    try t.expectError(error.FenceThroughBuilding, place(&g, b, s));
    g.hp_v[i + 3 + 1] = 0;
    g.hp_v[i + 3] = 400;
    g.tree[i] = 1;
    const corner = 4 * (size + 1) + 5;
    g.heights[corner] = 13;
    try t.expectError(error.BuildingSiteTooSteep, place(&g, b, s));
    g.heights[corner] = 4;
    g.built[i - size] = 1;
    try t.expectError(error.TerrainLocked, place(&g, b, s));
    try t.expectEqual(0, g.built[i]);
    try t.expectEqual(1, g.tree[i]);
    g.built[i - size] = 0;
    try place(&g, b, s);
    try t.expectEqual(0, g.tree[i]);
    try t.expectApproxEqAbs(@as(f64, 3 + 1.0 / 9.0), g.height(i), 1e-6);
    for (3..7) |z| {
        for (4..8) |x| try t.expectEqual(g.heights[corner], g.heights[z * (size + 1) + x]);
    }
    try t.expectError(error.BuildingSiteBlocked, place(&g, b, s));
}

test "the welcome center lays a public path only after all site checks pass" {
    var data = try Catalog.defaults(t.allocator);
    defer data.deinit();
    const b = data.data().buildingById("entrance").?;
    const s = Site{ .x = 3, .z = 3 };
    var g = try flat();
    defer g.deinit();
    const door: usize = @intCast(front(size, b, s));
    g.hp_h[door] = 100;
    try t.expectError(error.InvalidEntranceFront, place(&g, b, s));
    g.hp_h[door] = 0;
    g.built[door] = 1;
    try t.expectError(error.InvalidEntranceFront, place(&g, b, s));
    g.built[door] = 0;
    g.path[door + 1] = 1;
    g.hp_v[door + door / size + 1] = 100;
    // A fence along the side does not obstruct the actual door.
    try place(&g, b, s);
    try t.expectEqual(100, g.hp_v[door + door / size + 1]);
    try t.expectEqual(1, g.path[door]);
    var m = try settle(&g);
    defer m.deinit();
    try t.expectEqual(@as(i32, @intCast(door)), access(&m, b, s));
    erase(&g, b, s);
    try t.expectEqual(1, g.path[door]);
}

test "the Grand Garden owns its paths, and the rotated dome opens only its stairwell" {
    var data = try Catalog.defaults(t.allocator);
    defer data.deinit();
    const b = data.data().buildingById("grand_garden").?;
    const dome = data.data().buildingById("viewing_dome").?;
    const s = Site{ .x = 2, .z = 2, .rotation = 1 };
    var g = try flat();
    defer g.deinit();
    try place(&g, b, s);
    try t.expectEqual(24, std.mem.countScalar(u8, g.path, 1));
    try t.expectEqual(57, std.mem.countScalar(u8, g.built, 1));
    var m = try settle(&g);
    defer m.deinit();
    try t.expectEqual(8 * size + 6, access(&m, b, s));
    erase(&g, b, s);
    try t.expectEqual(0, std.mem.countScalar(u8, g.path, 1));
    try place(&g, dome, s);
    try t.expectEqual(2, std.mem.countScalar(u8, g.built, 2));
    try t.expectEqual(2, g.built[3 * size + 2]);
    try t.expectEqual(2, g.built[3 * size + 3]);
}
