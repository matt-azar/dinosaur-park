//! MapKernel: the script's side of the map (map.zig). `ParkMap` and `Terrain`
//! tell it of every write and ask it their questions one at a time or in
//! batches. Other kernels do not come through here: they ask `world.get().map`
//! in Zig (docs/perf/map.md has the list).
//!
//! A new kernel has a map of its own (a preview island, a test). After
//! `use_world()` it reads and writes the world's map, the running park's,
//! which every other kernel sees (world.zig). The GDScript each answer
//! follows is its reference in `--nativetest`.
const gd = @import("gdext.zig");
const world = @import("world.zig");
const map_zig = @import("map.zig");
const Map = map_zig.Map;
const view = map_zig.view;

const Bytes = gd.PackedByteArray;
const Floats = gd.PackedFloat32Array;
const Ints = gd.PackedInt32Array;

pub const MapKernel = struct {
    pub const VERSION: i64 = 3;

    own: Map,
    shared: bool,

    pub fn init(self: *MapKernel) void {
        self.shared = false;
        self.own.init();
    }
    pub fn deinit(self: *MapKernel) void {
        self.own.deinit();
    }
    inline fn map(self: *MapKernel) *Map {
        return if (self.shared) &world.get().map else &self.own;
    }

    /// From now on this kernel is the world's map: the park's terrain calls it.
    pub fn useWorld(self: *MapKernel) void {
        self.shared = true;
        self.own.deinit();
        self.own.init();
    }
    /// 1 if this kernel is the world's map.
    pub fn inWorld(self: *MapKernel) i64 {
        return @intFromBool(self.shared);
    }

    // --- Change counters (map.zig, `rev` and the rest) ---

    /// Goes up with every change to the map.
    pub fn rev(self: *MapKernel) i64 {
        return self.map().rev;
    }
    pub fn groundRev(self: *MapKernel) i64 {
        return self.map().ground_rev;
    }
    pub fn cellsRev(self: *MapKernel) i64 {
        return self.map().cells_rev;
    }
    pub fn treeRev(self: *MapKernel) i64 {
        return self.map().tree_rev;
    }
    pub fn fenceRev(self: *MapKernel) i64 {
        return self.map().fence_rev;
    }
    /// Floods the regions if they are stale, then how many floods there have been.
    pub fn regionRev(self: *MapKernel) i64 {
        const m = self.map();
        m.settle();
        return m.region_rev;
    }

    // --- Writing ---

    /// Terrain's corner heights: (n + 1) * (n + 1) values, `cell` meters apart.
    pub fn setHeights(self: *MapKernel, heights: *const Floats, n: i64, cell: f64) void {
        _ = self.map().setHeights(heights, n, cell);
    }
    /// The corners (x0, z0)..(x1, z1) of those heights changed.
    pub fn patchHeights(self: *MapKernel, heights: *const Floats, n: i64, cell: f64, x0: i64, z0: i64, x1: i64, z1: i64) void {
        _ = self.map().patchHeights(heights, n, cell, x0, z0, x1, z1);
    }
    /// Game.WATER_LEVEL.
    pub fn setWaterLevel(self: *MapKernel, level: f64) void {
        self.map().water_level = level;
    }
    /// Every cell at once: ParkMap's arrays, n * n each. 1 if taken.
    pub fn setCells(self: *MapKernel, n: i64, water: *const Bytes, path: *const Bytes, road: *const Bytes, track: *const Bytes, track_mid: *const Bytes, bridge: *const Bytes, tree: *const Bytes, bollard: *const Bytes, built: *const Bytes, deck: *const Floats) i64 {
        return @intFromBool(self.map().setCells(n, view(water), view(path), view(road), view(track), view(track_mid), view(bridge), view(tree), view(bollard), view(built), view(deck)));
    }
    /// Every fence edge at once: ParkMap's health and kind arrays. 1 if taken.
    pub fn setFences(self: *MapKernel, hp_h: *const Floats, hp_v: *const Floats, kind_h: *const Bytes, kind_v: *const Bytes) i64 {
        return @intFromBool(self.map().setFences(view(hp_h), view(hp_v), view(kind_h), view(kind_v)));
    }
    /// One cell as it now is. `cell` is the script's bytes for it, eight bits
    /// each from the lowest: water, path, road, track, built, bollard,
    /// track_mid (any but 0 counts as set, as in `set_cells`).
    pub fn setCell(self: *MapKernel, i: i64, cell: i64, bridge: i64, tree: i64, deck: f64) void {
        const v: u64 = @bitCast(cell);
        var bits: u8 = 0;
        inline for (.{ map_zig.WATER, map_zig.PATH, map_zig.ROAD, map_zig.TRACK, map_zig.BUILT, map_zig.BOLLARD, map_zig.TRACK_MID }, 0..) |bit, k| {
            if ((v >> (8 * k)) & 0xff != 0) bits |= bit;
        }
        self.map().setCell(i, bits, @truncate(@as(u64, @bitCast(bridge))), @truncate(@as(u64, @bitCast(tree))), @floatCast(deck));
    }
    /// One fence edge: `dir` 0 an edge of fence_h, 1 of fence_v, `at` its
    /// index there, `state` 0 for none or the kind + 1.
    pub fn setEdge(self: *MapKernel, dir: i64, at: i64, state: i64) void {
        self.map().setEdge(dir, at, @truncate(@as(u64, @bitCast(state))));
    }
    /// All the trees again. 1 if taken.
    pub fn setTrees(self: *MapKernel, tree: *const Bytes) i64 {
        return @intFromBool(self.map().setTrees(view(tree)));
    }
    /// The regions must be flooded again, and where guests come in: the two
    /// gates' cells (index, or -1) and the bus stops' pavement cells.
    pub fn regionsStale(self: *MapKernel, gate: i64, gate2: i64, links: *const Ints) void {
        self.map().regionsStale(gate, gate2, view(links));
    }

    // --- Checks: is the map what the script's arrays say? (map.zig, `cellsDrift`) ---

    pub fn cellsDrift(self: *MapKernel, water: *const Bytes, path: *const Bytes, road: *const Bytes, track: *const Bytes, track_mid: *const Bytes, bridge: *const Bytes, tree: *const Bytes, bollard: *const Bytes, built: *const Bytes, deck: *const Floats) i64 {
        return self.map().cellsDrift(view(water), view(path), view(road), view(track), view(track_mid), view(bridge), view(tree), view(bollard), view(built), view(deck));
    }
    pub fn fencesDrift(self: *MapKernel, hp_h: *const Floats, hp_v: *const Floats, kind_h: *const Bytes, kind_v: *const Bytes) i64 {
        return self.map().fencesDrift(view(hp_h), view(hp_v), view(kind_h), view(kind_v));
    }
    pub fn heightsDrift(self: *MapKernel, heights: *const Floats) i64 {
        return self.map().heightsDrift(view(heights));
    }

    // --- The ground ---

    /// Terrain.height_at.
    pub fn heightAt(self: *MapKernel, x: f64, z: f64) f64 {
        return self.map().heightAt(x, z);
    }
    /// Terrain.height_at for every point (x, z), as 32-bit floats.
    pub fn heightsAt(self: *MapKernel, points: *const gd.PackedVector2Array) Floats {
        var out = Floats.init();
        const m = self.map();
        if (!m.hasHeights()) return out;
        const src = view(points);
        out.resize(src.len);
        for (out.itemsMut(), src) |*o, p| o.* = @floatCast(m.field.heightAt(p.x, p.y));
        return out;
    }
    /// ParkMap.ground_y.
    pub fn groundY(self: *MapKernel, x: f64, z: f64) f64 {
        return self.map().groundY(x, z);
    }
    /// ParkMap.road_y.
    pub fn roadY(self: *MapKernel, x: f64, z: f64) f64 {
        return self.map().roadY(x, z);
    }
    /// ParkMap.cell_center.
    pub fn cellCenter(self: *MapKernel, cx: i64, cz: i64) gd.Vector3 {
        const p = self.map().cellCenter(cx, cz);
        return .{ .x = @floatCast(p.x), .y = @floatCast(p.y), .z = @floatCast(p.z) };
    }
    /// Terrain.raycast: the hit, or a point whose x is not a number for none.
    pub fn raycast(self: *MapKernel, from: *const gd.Vector3, dir: *const gd.Vector3, max_dist: f64) gd.Vector3 {
        return self.map().raycast(from.*, dir.*, max_dist) orelse .{ .x = @import("std").math.nan(f32), .y = 0, .z = 0 };
    }

    // --- Cells, fences, steps ---

    /// The cell's bits (map.zig: WATER 1, PATH 2, ROAD 4, TRACK 8, BUILT 16,
    /// BOLLARD 32, TRACK_MID 64, WALK 128), 0 off the map.
    pub fn flagsAt(self: *MapKernel, cx: i64, cz: i64) i64 {
        return self.map().flagsAt(cx, cz);
    }
    /// ParkMap.is_walkable, 1 or 0.
    pub fn walkable(self: *MapKernel, cx: i64, cz: i64) i64 {
        return @intFromBool(self.map().isWalkable(cx, cz));
    }
    /// ParkMap.can_step.
    pub fn canStep(self: *MapKernel, ax: i64, az: i64, bx: i64, bz: i64) i64 {
        return @intFromBool(self.map().canStep(ax, az, bx, bz));
    }
    /// ParkMap.fenced.
    pub fn fenced(self: *MapKernel, ax: i64, az: i64, bx: i64, bz: i64) i64 {
        return @intFromBool(self.map().fenced(ax, az, bx, bz));
    }
    /// Dinosaur._may_step.
    pub fn mayStep(self: *MapKernel, ax: i64, az: i64, bx: i64, bz: i64) i64 {
        return @intFromBool(self.map().mayStep(ax, az, bx, bz));
    }
    /// ParkMap.nearest_walkable: the cell's index, or -1.
    pub fn nearestWalkable(self: *MapKernel, cx: i64, cz: i64, radius: i64) i64 {
        const m = self.map();
        const c = m.nearestWalkable(cx, cz, radius);
        return if (c.x < 0) -1 else c.z * m.n + c.x;
    }
    /// ParkMap.tree_fraction.
    pub fn treeFraction(self: *MapKernel, cx: i64, cz: i64, r: i64) f64 {
        return self.map().treeFraction(cx, cz, r);
    }
    /// ParkMap.giant_near.
    pub fn giantNear(self: *MapKernel, cx: i64, cz: i64, r: i64) i64 {
        return @intFromBool(self.map().giantNear(cx, cz, r));
    }
    /// ParkMap.sight.
    pub fn sight(self: *MapKernel, eye: *const gd.Vector3, target: *const gd.Vector3) f64 {
        return self.map().sight(eye.*, target.*);
    }

    // --- Regions ---

    /// ParkMap.region_of.
    pub fn regionAt(self: *MapKernel, cx: i64, cz: i64) i64 {
        return self.map().regionOf(cx, cz);
    }
    /// The region of every cell (ParkMap.region), flooded first if stale.
    pub fn regionGrid(self: *MapKernel) Ints {
        const m = self.map();
        m.settle();
        var out = Ints.init();
        out.resize(m.region.len);
        if (m.region.len != 0) @memcpy(out.itemsMut(), m.region);
        return out;
    }
    /// The regions' lists in one array: how many, the largest, the three
    /// totals (cells, shore cells, fresh shore cells); then five numbers a
    /// region (public, weak, cells, shore cells, fresh shore cells); then
    /// every region's cells end to end, their shore cells, their fresh shore
    /// cells. ParkMap.ensure_regions cuts it up.
    pub fn regionInfo(self: *MapKernel) Ints {
        const m = self.map();
        m.settle();
        var out = Ints.init();
        const count = m.infos.len;
        var cells: usize = 0;
        for (m.infos.items()) |f| cells += f.cells_len;
        const head = 5 + count * 5;
        out.resize(head + cells + m.shore_flat.len + m.fresh_flat.len);
        const o = out.itemsMut();
        o[0] = @intCast(count);
        o[1] = m.largest;
        o[2] = @intCast(cells);
        o[3] = @intCast(m.shore_flat.len);
        o[4] = @intCast(m.fresh_flat.len);
        for (m.infos.items(), 0..) |f, r| {
            const at = 5 + r * 5;
            o[at] = @intFromBool(f.public);
            o[at + 1] = @intFromBool(f.weak);
            o[at + 2] = @intCast(f.cells_len);
            o[at + 3] = @intCast(f.shore_len);
            o[at + 4] = @intCast(f.fresh_len);
        }
        // The regions' queues lie end to end in the order of their ids.
        if (cells != 0) @memcpy(o[head .. head + cells], m.cells_flat[0..cells]);
        if (m.shore_flat.len != 0) @memcpy(o[head + cells .. head + cells + m.shore_flat.len], m.shore_flat.items());
        if (m.fresh_flat.len != 0) @memcpy(o[head + cells + m.shore_flat.len ..], m.fresh_flat.items());
        return out;
    }
    /// ParkMap.sea: 1 where water is joined to the map's edge.
    pub fn seaGrid(self: *MapKernel) Bytes {
        const m = self.map();
        m.settle();
        var out = Bytes.init();
        out.resize(m.sea.len);
        if (m.sea.len != 0) @memcpy(out.itemsMut(), m.sea);
        return out;
    }

    pub fn register() void {
        const n = "MapKernel";
        gd.registerClass(MapKernel, n);
        gd.registerMethod(MapKernel, n, "use_world", useWorld);
        gd.registerMethod(MapKernel, n, "in_world", inWorld);
        gd.registerMethod(MapKernel, n, "rev", rev);
        gd.registerMethod(MapKernel, n, "ground_rev", groundRev);
        gd.registerMethod(MapKernel, n, "cells_rev", cellsRev);
        gd.registerMethod(MapKernel, n, "tree_rev", treeRev);
        gd.registerMethod(MapKernel, n, "fence_rev", fenceRev);
        gd.registerMethod(MapKernel, n, "region_rev", regionRev);
        gd.registerMethod(MapKernel, n, "set_heights", setHeights);
        gd.registerMethod(MapKernel, n, "patch_heights", patchHeights);
        gd.registerMethod(MapKernel, n, "set_water_level", setWaterLevel);
        gd.registerMethod(MapKernel, n, "set_cells", setCells);
        gd.registerMethod(MapKernel, n, "set_fences", setFences);
        gd.registerMethod(MapKernel, n, "set_cell", setCell);
        gd.registerMethod(MapKernel, n, "set_edge", setEdge);
        gd.registerMethod(MapKernel, n, "set_trees", setTrees);
        gd.registerMethod(MapKernel, n, "regions_stale", regionsStale);
        gd.registerMethod(MapKernel, n, "cells_drift", cellsDrift);
        gd.registerMethod(MapKernel, n, "fences_drift", fencesDrift);
        gd.registerMethod(MapKernel, n, "heights_drift", heightsDrift);
        gd.registerMethod(MapKernel, n, "height_at", heightAt);
        gd.registerMethod(MapKernel, n, "heights_at", heightsAt);
        gd.registerMethod(MapKernel, n, "ground_y", groundY);
        gd.registerMethod(MapKernel, n, "road_y", roadY);
        gd.registerMethod(MapKernel, n, "cell_center", cellCenter);
        gd.registerMethod(MapKernel, n, "raycast", raycast);
        gd.registerMethod(MapKernel, n, "flags_at", flagsAt);
        gd.registerMethod(MapKernel, n, "walkable", walkable);
        gd.registerMethod(MapKernel, n, "can_step", canStep);
        gd.registerMethod(MapKernel, n, "fenced", fenced);
        gd.registerMethod(MapKernel, n, "may_step", mayStep);
        gd.registerMethod(MapKernel, n, "nearest_walkable", nearestWalkable);
        gd.registerMethod(MapKernel, n, "tree_fraction", treeFraction);
        gd.registerMethod(MapKernel, n, "giant_near", giantNear);
        gd.registerMethod(MapKernel, n, "sight", sight);
        gd.registerMethod(MapKernel, n, "region_at", regionAt);
        gd.registerMethod(MapKernel, n, "region_grid", regionGrid);
        gd.registerMethod(MapKernel, n, "region_info", regionInfo);
        gd.registerMethod(MapKernel, n, "sea_grid", seaGrid);
    }
};
