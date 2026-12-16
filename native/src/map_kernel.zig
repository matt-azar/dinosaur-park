//! MapKernel: the script's side of the map (map.zig). `ParkMap` and `Terrain`
//! tell it of every write and ask it their questions one at a time or in
//! batches. Other kernels do not come through here: they ask `world.get().map`
//! in Zig (docs/perf/map.md has the list).
//!
//! A new kernel has a map of its own (a preview island, a test). After
//! `use_world()` it reads and writes the world's map, the running park's,
//! which every other kernel sees (world.zig). The GDScript each answer
//! follows is its reference in `--nativetest`.
const std = @import("std");
const gd = @import("gdext.zig");
const world = @import("world.zig");
const map_zig = @import("map.zig");
const erosion = @import("erosion.zig");
const route = @import("route.zig");
const DriveWay = @import("body_route.zig").DriveWay;
const ground = @import("ground.zig");
const Map = map_zig.Map;

const Bytes = gd.PackedByteArray;
const Floats = gd.PackedFloat32Array;
const Ints = gd.PackedInt32Array;
const Longs = gd.PackedInt64Array;

/// Makes the engine's calls for the map's two path graphs (`Map.graphPoints`,
/// `graphLinks`): `AStar2D.add_point` and `connect_points`, looked up once
/// by their hashes in the engine's extension_api.json (4.7).
const GraphSink = struct {
    visitor: gd.Object,
    staff: gd.Object,

    var add_point: gd.c.GDExtensionMethodBindPtr = null;
    var connect_points: gd.c.GDExtensionMethodBindPtr = null;

    fn load() void {
        if (connect_points != null) return;
        add_point = gd.methodBind("AStar2D", "add_point", 4074201818);
        connect_points = gd.methodBind("AStar2D", "connect_points", 3710494224);
    }

    fn point(graph: gd.Object, i: usize, x: usize, z: usize) void {
        const id: i64 = @intCast(i);
        const at = gd.Vector2{ .x = @floatFromInt(x), .y = @floatFromInt(z) };
        const weight: f64 = 1.0;
        const args = [_]gd.c.GDExtensionConstTypePtr{ &id, &at, &weight };
        gd.callBind(add_point, graph, &args, null);
    }
    fn link(graph: gd.Object, a: usize, b: usize) void {
        const from: i64 = @intCast(a);
        const to: i64 = @intCast(b);
        const both: u8 = 1;
        const args = [_]gd.c.GDExtensionConstTypePtr{ &from, &to, &both };
        gd.callBind(connect_points, graph, &args, null);
    }
    pub fn visitorPoint(self: *GraphSink, i: usize, x: usize, z: usize) void {
        point(self.visitor, i, x, z);
    }
    pub fn staffPoint(self: *GraphSink, i: usize, x: usize, z: usize) void {
        point(self.staff, i, x, z);
    }
    pub fn staffLink(self: *GraphSink, a: usize, b: usize) void {
        link(self.staff, a, b);
    }
    pub fn visitorLink(self: *GraphSink, a: usize, b: usize) void {
        link(self.visitor, a, b);
    }
};

pub const MapKernel = struct {
    pub const VERSION: i64 = 16;

    own: Map,
    shared: bool,
    /// What a route search remembers between searches (route.zig), and the
    /// route it found. This kernel's own: the script asks on the main thread.
    search: route.Scratch,
    way: map_zig.List(i32),
    /// The ground's last chunk (`ground_chunk`), handed out by `ground_verts`
    /// and the rest, and the mesher's working space.
    mesh_verts: gd.PackedVector3Array,
    mesh_normals: gd.PackedVector3Array,
    mesh_colors: gd.PackedColorArray,
    mesh_uv: gd.PackedVector2Array,
    mesh_uv2: gd.PackedVector2Array,
    mesh_scratch: ?*ground.Scratch,

    pub fn init(self: *MapKernel) void {
        self.shared = false;
        self.own.init();
        self.search = .{};
        self.way = .{};
        self.mesh_verts = gd.PackedVector3Array.init();
        self.mesh_normals = gd.PackedVector3Array.init();
        self.mesh_colors = gd.PackedColorArray.init();
        self.mesh_uv = gd.PackedVector2Array.init();
        self.mesh_uv2 = gd.PackedVector2Array.init();
        self.mesh_scratch = null;
    }
    pub fn deinit(self: *MapKernel) void {
        self.own.deinit();
        self.search.free();
        self.way.free();
        self.mesh_verts.deinit();
        self.mesh_normals.deinit();
        self.mesh_colors.deinit();
        self.mesh_uv.deinit();
        self.mesh_uv2.deinit();
        if (self.mesh_scratch) |sc| gd.allocator.destroy(sc);
        self.mesh_scratch = null;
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

    // Upkeep changes have their own counter. They never invalidate a route.
    pub fn litter(self: *MapKernel) Floats {
        return self.map().upkeep.litter.data.share();
    }
    pub fn litterVersion(self: *MapKernel) i64 {
        return self.map().upkeep.litter_version;
    }
    pub fn setLitter(self: *MapKernel, values: *const Floats) i64 {
        return @intFromBool(self.map().upkeep.setLitter(values));
    }
    pub fn addLitter(self: *MapKernel, x: i64, z: i64, amount: f64) void {
        const m = self.map();
        if (m.isPath(x, z)) m.upkeep.addLitter(m.index(x, z), amount);
    }
    pub fn clearLitter(self: *MapKernel, x: i64, z: i64) void {
        const m = self.map();
        if (m.inBounds(x, z)) m.upkeep.clearLitter(m.index(x, z));
    }
    pub fn litterNear(self: *MapKernel, x: i64, z: i64) f64 {
        const m = self.map();
        return m.upkeep.litterNear(m, x, z);
    }
    pub fn sweep(self: *MapKernel, x: i64, z: i64, amount: f64) f64 {
        const m = self.map();
        return m.upkeep.sweep(m, x, z, amount);
    }
    pub fn litterStats(self: *MapKernel) gd.Vector2 {
        const m = self.map();
        return m.upkeep.litterStats(m.flags);
    }
    pub fn littered(self: *MapKernel, paths: *const Longs, threshold: f64) Longs {
        const values = self.map().upkeep.litter.values;
        // Preserve graph order for ties between equally good targets.
        var out = Longs.init();
        const ids = paths.items();
        out.resize(ids.len);
        const dst = out.itemsMut();
        var count: usize = 0;
        for (ids) |id| {
            if (id >= 0 and id < values.len and values[@intCast(id)] >= threshold) {
                dst[count] = id;
                count += 1;
            }
        }
        out.resize(count);
        return out;
    }
    pub fn cuts(self: *MapKernel) Floats {
        return self.map().upkeep.cuts.data.share();
    }
    pub fn setCuts(self: *MapKernel, values: *const Floats, blocks: i64, size: i64, days: f64, from: f64, full: f64) i64 {
        return @intFromBool(self.map().upkeep.setCuts(values, blocks, size, days, from, full));
    }
    pub fn cut(self: *MapKernel, block: i64, clock: f64) void {
        self.map().upkeep.cut(block, clock);
    }
    pub fn grassLength(self: *MapKernel, block: i64, clock: f64) f64 {
        return self.map().upkeep.length(block, clock);
    }
    pub fn untidyAt(self: *MapKernel, x: i64, z: i64, clock: f64) f64 {
        return self.map().upkeep.untidyAt(x, z, clock);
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
    /// Goes up when what lies on a cell or a fence edge changes (not the
    /// ground, nor the trees): what `ParkMap.access_cells` keeps its answers by.
    pub fn layoutRev(self: *MapKernel) i64 {
        const m = self.map();
        return m.cells_rev + m.fence_rev;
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
        return @intFromBool(self.map().setCells(n, water.items(), path.items(), road.items(), track.items(), track_mid.items(), bridge.items(), tree.items(), bollard.items(), built.items(), deck.items()));
    }
    /// Every fence edge at once: ParkMap's health and kind arrays. 1 if taken.
    pub fn setFences(self: *MapKernel, hp_h: *const Floats, hp_v: *const Floats, kind_h: *const Bytes, kind_v: *const Bytes) i64 {
        return @intFromBool(self.map().setFences(hp_h.items(), hp_v.items(), kind_h.items(), kind_v.items()));
    }
    /// One cell as it now is. `cell` is the script's bytes for it, eight bits
    /// each from the lowest: water, path, road, track, built, bollard,
    /// track_mid (any but 0 counts as set, as in `set_cells`; built 2 is a
    /// building that opens the ground there, `Map.hole`).
    /// 1 if the regions are stale by it: the script then marks its own.
    pub fn setCell(self: *MapKernel, i: i64, cell: i64, bridge: i64, tree: i64, deck: f64) i64 {
        const v: u64 = @bitCast(cell);
        var bits: u8 = 0;
        inline for (.{ map_zig.WATER, map_zig.PATH, map_zig.ROAD, map_zig.TRACK, map_zig.BUILT, map_zig.BOLLARD, map_zig.TRACK_MID }, 0..) |bit, k| {
            if ((v >> (8 * k)) & 0xff != 0) bits |= bit;
        }
        return @intFromBool(self.map().setCell(i, bits, @truncate(@as(u64, @bitCast(bridge))), @truncate(@as(u64, @bitCast(tree))), @floatCast(deck), ((v >> 32) & 0xff) == 2));
    }
    /// One fence edge: `dir` 0 an edge of fence_h, 1 of fence_v, `at` its
    /// index there, `state` 0 for none or the kind + 1. 1 if the regions are
    /// stale by it.
    pub fn setEdge(self: *MapKernel, dir: i64, at: i64, state: i64) i64 {
        return @intFromBool(self.map().setEdge(dir, at, @truncate(@as(u64, @bitCast(state)))));
    }
    /// Every gate the player built (ParkMap.hand_gates), each edge as
    /// x | z << 12 | dir << 24; the ones not listed are taken away.
    pub fn setGates(self: *MapKernel, edges: *const Longs) void {
        self.map().setGates(edges.items());
    }
    /// All the trees again. 1 if taken.
    pub fn setTrees(self: *MapKernel, tree: *const Bytes) i64 {
        return @intFromBool(self.map().setTrees(tree.items()));
    }
    /// The regions must be flooded again, and where guests come in: the two
    /// gates' cells (index, or -1) and the bus stops' pavement cells.
    pub fn regionsStale(self: *MapKernel, gate: i64, gate2: i64, links: *const Ints) void {
        self.map().regionsStale(gate, gate2, links.items());
    }

    // --- Checks: is the map what the script's arrays say? (map.zig, `cellsDrift`) ---

    pub fn cellsDrift(self: *MapKernel, water: *const Bytes, path: *const Bytes, road: *const Bytes, track: *const Bytes, track_mid: *const Bytes, bridge: *const Bytes, tree: *const Bytes, bollard: *const Bytes, built: *const Bytes, deck: *const Floats) i64 {
        return self.map().cellsDrift(water.items(), path.items(), road.items(), track.items(), track_mid.items(), bridge.items(), tree.items(), bollard.items(), built.items(), deck.items());
    }
    pub fn fencesDrift(self: *MapKernel, hp_h: *const Floats, hp_v: *const Floats, kind_h: *const Bytes, kind_v: *const Bytes) i64 {
        return self.map().fencesDrift(hp_h.items(), hp_v.items(), kind_h.items(), kind_v.items());
    }
    pub fn heightsDrift(self: *MapKernel, heights: *const Floats) i64 {
        return self.map().heightsDrift(heights.items());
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
        const src = points.items();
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
    /// ParkMap.is_visitor_cell, 1 or 0.
    pub fn visitorCell(self: *MapKernel, cx: i64, cz: i64) i64 {
        return @intFromBool(self.map().isVisitorCell(cx, cz));
    }
    /// ParkMap.is_staff_cell, 1 or 0.
    pub fn staffCell(self: *MapKernel, cx: i64, cz: i64) i64 {
        return @intFromBool(self.map().isStaffCell(cx, cz));
    }
    /// ParkMap.is_drivable, 1 or 0.
    pub fn drivable(self: *MapKernel, cx: i64, cz: i64) i64 {
        return @intFromBool(self.map().isDrivable(cx, cz));
    }
    /// ParkMap.can_step_ortho.
    pub fn canStepOrtho(self: *MapKernel, ax: i64, az: i64, bx: i64, bz: i64) i64 {
        return @intFromBool(self.map().canStepOrtho(ax, az, bx, bz));
    }
    /// ParkMap.can_step.
    pub fn canStep(self: *MapKernel, ax: i64, az: i64, bx: i64, bz: i64) i64 {
        return @intFromBool(self.map().canStep(ax, az, bx, bz));
    }
    /// ParkMap.fenced.
    pub fn fenced(self: *MapKernel, ax: i64, az: i64, bx: i64, bz: i64) i64 {
        return @intFromBool(self.map().fenced(ax, az, bx, bz));
    }
    /// ParkMap.vehicle_fenced: a vehicle may not go from one cell to the
    /// other (`gates` 1: through a gate it may, as all but the bus).
    pub fn vehicleFenced(self: *MapKernel, ax: i64, az: i64, bx: i64, bz: i64, gates: i64) i64 {
        return @intFromBool(self.map().vehicleFenced(ax, az, bx, bz, gates != 0));
    }
    /// ParkMap.gate_between: a gate stands between two neighboring cells.
    pub fn gateBetween(self: *MapKernel, ax: i64, az: i64, bx: i64, bz: i64) i64 {
        return @intFromBool(self.map().fenceBetween(ax, az, bx, bz) != map_zig.FENCE_NONE and self.map().gateBetween(ax, az, bx, bz));
    }
    /// Gates.is_open for the edge `dir` (0 of `fence_h`, 1 of `fence_v`) at
    /// index `at`: the owner at the wheel passes only an open gate (`BODY_OPEN`).
    pub fn setGateOpen(self: *MapKernel, dir: i64, at: i64, open: i64) void {
        self.map().setGateOpen(dir, at, open != 0);
    }
    /// ParkMap.body_fence: how far the fences reach into a body standing at
    /// (x, z) facing `heading`, meters (0: clear). `shapes` are seven numbers
    /// a shape (`map.zig` `Shape`: front, back, half, round, pivot, angle, most);
    /// `mode` what counts as a fence (`BODY_...`).
    pub fn bodyFence(self: *MapKernel, x: f64, z: f64, heading: f64, shapes: *const gd.PackedFloat64Array, mode: i64) f64 {
        return self.map().bodyFence(x, z, heading, asShapes(shapes), @intCast(mode));
    }
    /// ParkMap.body_walls: a body mode (`BODY_...`) with the buildings'
    /// outlines as walls, the cells x0 <= x < x1, z0 <= z < z1 left open
    /// (map.zig `bodyWalls`).
    pub fn bodyWalls(_: *MapKernel, fences: i64, x0: i64, z0: i64, x1: i64, z1: i64) i64 {
        return @intCast(map_zig.bodyWalls(@intCast(fences), x0, z0, x1, z1));
    }
    /// ParkMap.body_sweep: the share of a straight move, turning evenly, that
    /// a body can make before a fence reaches further into it than where it
    /// set out (map.zig `bodySweep`). 1: the whole way is clear.
    pub fn bodySweep(self: *MapKernel, x0: f64, z0: f64, h0: f64, x1: f64, z1: f64, h1: f64, shapes: *const gd.PackedFloat64Array, mode: i64) f64 {
        return self.map().bodySweep(x0, z0, h0, x1, z1, h1, asShapes(shapes), @intCast(mode));
    }
    /// ParkMap.body_bend: the angle shape `which` (a neck, a tail) is drawn
    /// at, from its angle as far toward `want` as is clear (map.zig `bodyBend`).
    pub fn bodyBend(self: *MapKernel, x: f64, z: f64, heading: f64, shapes: *const gd.PackedFloat64Array, which: i64, want: f64, mode: i64) f64 {
        if (which < 0) return want;
        return self.map().bodyBend(x, z, heading, asShapes(shapes), @intCast(which), want, @intCast(mode));
    }
    /// ParkMap.body_fits: whether a body could stand there clear of the
    /// fences, its neck and tail bent as need be (map.zig `bodyFits`).
    pub fn bodyFits(self: *MapKernel, x: f64, z: f64, heading: f64, shapes: *const gd.PackedFloat64Array, mode: i64) i64 {
        return @intFromBool(self.map().bodyFits(x, z, heading, asShapes(shapes), @intCast(mode)));
    }
    /// A short driven way through a corner, packed as x, heading, z.
    pub fn driveWay(self: *MapKernel, x: f64, z: f64, heading: f64, tx: f64, tz: f64, face: f64, shapes: *const gd.PackedFloat64Array, mode: i64, radius: f64, stop: f64) gd.PackedVector3Array {
        var plan = DriveWay{};
        plan.find(self.map(), .{ .x = x, .z = z, .heading = heading }, .{ .x = tx, .z = tz, .heading = face }, asShapes(shapes), @intCast(mode), radius, stop);
        var out = gd.PackedVector3Array.init();
        out.resize(plan.n);
        if (plan.n > 0) {
            for (out.itemsMut(), plan.steps[0..plan.n]) |*p, q| p.* = .{ .x = @floatCast(q.x), .y = @floatCast(q.heading), .z = @floatCast(q.z) };
        }
        return out;
    }
    /// Drive supplies the origin and twelve samples per half-meter ring.
    pub fn nearestPose(self: *MapKernel, points: *const gd.PackedVector2Array, headings: *const gd.PackedFloat64Array, shapes: *const gd.PackedFloat64Array, mode: i64) gd.PackedFloat64Array {
        var result = gd.PackedFloat64Array.init();
        const p = points.items();
        const h = headings.items();
        if (p.len == 0 or (p.len - 1) % 12 != 0 or h.len == 0) return result;
        const start = Map.Pose{ .x = p[0].x, .z = p[0].y, .heading = h[0] };
        const distance = @as(f64, @floatFromInt((p.len - 1) / 12)) * 0.5;
        const pose = self.map().nearestPose(start, asShapes(shapes), @intCast(mode), distance, h, .{ .drive = p }) orelse return result;
        result.resize(3);
        @memcpy(result.itemsMut(), &[_]f64{ pose.x, pose.z, pose.heading });
        return result;
    }
    fn asShapes(shapes: *const gd.PackedFloat64Array) []const map_zig.Shape {
        const v = shapes.items();
        const n = v.len / map_zig.SHAPE_WIDTH;
        if (n == 0) return &.{};
        return @as([*]const map_zig.Shape, @ptrCast(@alignCast(v.ptr)))[0..n];
    }
    /// ParkMap.vehicle_zone: the zone a ground vehicle at cell `i` can drive
    /// about in (route.zig `zoneOf`), -1 where none can be.
    pub fn vehicleZone(self: *MapKernel, i: i64) i64 {
        return route.zoneOf(self.map(), i);
    }
    /// ParkMap.may_step.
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

    // --- The whole map at once (ParkMap.rebuild_all) ---

    /// Which cells are under water: a cell is when the mean of its four
    /// corners is under the water, as the script sums them (`level4` is four
    /// times the water's level). `heights` are the script's own, (n + 1)
    /// squared. An empty array if the size is wrong.
    pub fn waterFromHeights(_: *MapKernel, heights: *const Floats, n: i64, level4: f64) Bytes {
        var out = Bytes.init();
        const hs = heights.items();
        if (n <= 0 or hs.len != @as(usize, @intCast((n + 1) * (n + 1)))) return out;
        const un: usize = @intCast(n);
        const n1 = un + 1;
        out.resize(un * un);
        const w = out.itemsMut();
        for (0..un) |z| {
            for (0..un) |x| {
                const v = z * n1 + x;
                const sum = @as(f64, hs[v]) + @as(f64, hs[v + 1]) + @as(f64, hs[v + n1]) + @as(f64, hs[v + n1 + 1]);
                w[z * un + x] = @intFromBool(sum < level4);
            }
        }
        return out;
    }
    /// Erosion.run (scripts/world/erosion.gd): rain on a new island. `heights`
    /// ((n + 1) squared corners) worn by one drop for each of `picks` (the
    /// script's `rng.randi()` a drop, with two of `jitter`, its `rng.randf()`),
    /// where `weight` allows, as erosion.zig says. The worn heights come
    /// back, or an empty array if the sizes do not fit. It reads and writes
    /// nothing of this kernel's map: safe on a worker thread.
    pub fn erode(_: *MapKernel, heights: *const Floats, n: i64, weight: *const Floats, picks: *const Ints, jitter: *const Floats, start_above: f64, water_level: f64) Floats {
        var out = Floats.init();
        const src = heights.items();
        if (n < 3 or n > 8192 or src.len != @as(usize, @intCast((n + 1) * (n + 1)))) return out;
        const h = gd.allocator.alloc(f32, src.len) catch return out;
        defer gd.allocator.free(h);
        const starts = gd.allocator.alloc(u32, src.len) catch return out;
        defer gd.allocator.free(starts);
        out.resize(src.len);
        const worn = out.itemsMut();
        @memcpy(worn, src);
        if (!erosion.run(worn, @intCast(n), weight.items(), picks.items(), jitter.items(), start_above, water_level, h, starts)) out.resize(0);
        return out;
    }
    /// The points of the two path graphs for the cells of rows `from` to
    /// `to` (not `to` itself), from the cells as they stand (the graphs
    /// cleared first by the script): what ParkMap.rebuild_all's first loop
    /// made. Main thread only.
    pub fn graphPoints(self: *MapKernel, visitor: gd.Object, staff: gd.Object, from: i64, to: i64) void {
        var sink = GraphSink{ .visitor = visitor, .staff = staff };
        GraphSink.load();
        if (from < 0 or to <= from) return;
        self.map().graphPoints(&sink, @intCast(from), @intCast(to));
    }
    /// The links of the two path graphs for the cells of rows `from` to `to`
    /// (not `to` itself), in the order the script made them: its second loop.
    pub fn graphLinks(self: *MapKernel, visitor: gd.Object, staff: gd.Object, from: i64, to: i64) void {
        var sink = GraphSink{ .visitor = visitor, .staff = staff };
        GraphSink.load();
        if (from < 0 or to <= from) return;
        self.map().graphLinks(&sink, @intCast(from), @intCast(to));
    }
    /// ParkMap.all_fence_edges: every edge a fence stands on, each as
    /// x | z << 12 | dir << 24, in the script's order.
    pub fn fenceEdges(self: *MapKernel) Ints {
        var list: map_zig.List(i32) = .{};
        defer list.free();
        self.map().fenceEdges(&list);
        var out = Ints.init();
        out.resize(list.len);
        if (list.len != 0) @memcpy(out.itemsMut(), list.items());
        return out;
    }

    /// ParkMap.gate_edges: every edge a gate stands on, as `fenceEdges`.
    pub fn gateEdges(self: *MapKernel) Ints {
        var list: map_zig.List(i32) = .{};
        defer list.free();
        self.map().gateEdges(&list);
        var out = Ints.init();
        out.resize(list.len);
        if (list.len != 0) @memcpy(out.itemsMut(), list.items());
        return out;
    }

    // --- Routes (route.zig) ---

    fn wayOut(self: *MapKernel) Longs {
        var out = Longs.init();
        out.resize(self.way.len);
        for (out.itemsMut(), self.way.items()) |*o, c| o.* = c;
        return out;
    }
    /// ParkMap.dino_path: the shortest way for a dinosaur from cell `from`
    /// to cell `to` (indices), cell by cell with both ends, as the engine's
    /// `AStar2D.get_id_path` on the dinosaurs' graph gave it: empty if there
    /// is none. The regions are flooded first if stale, so "no way" is
    /// answered without a search.
    pub fn dinoPath(self: *MapKernel, from: i64, to: i64) Longs {
        const m = self.map();
        m.settle();
        route.find(m, &self.search, .dinosaur, from, to, 1, &self.way);
        return self.wayOut();
    }
    /// ParkMap.vehicle_route's cells: the cheapest way for a vehicle, a road
    /// cell weighing 1 and any other `off_road` (as `AStarGrid2D.get_id_path`
    /// on the vehicles' grid gave it).
    pub fn vehiclePath(self: *MapKernel, from: i64, to: i64, off_road: i64) Longs {
        route.find(self.map(), &self.search, .vehicle, from, to, @intCast(std.math.clamp(off_road, 1, route.OFF_ROAD_MAX)), &self.way);
        return self.wayOut();
    }
    /// ParkMap.vehicle_route's cells for a bus (`fences` true): the same, but
    /// never across a fence.
    pub fn busPath(self: *MapKernel, from: i64, to: i64, off_road: i64) Longs {
        route.find(self.map(), &self.search, .bus, from, to, @intCast(std.math.clamp(off_road, 1, route.OFF_ROAD_MAX)), &self.way);
        return self.wayOut();
    }
    /// The steps open to a dinosaur from a cell, a bit a neighbor (1 east,
    /// 2 west, 4 south, 8 north, 16 southeast, 32 southwest, 64 northeast,
    /// 128 northwest): what the dinosaurs' graph had as links.
    pub fn dinoSteps(self: *MapKernel, cx: i64, cz: i64) i64 {
        if (cx < 0 or cz < 0) return 0;
        return route.dinosaurSteps(self.map(), @intCast(cx), @intCast(cz));
    }
    /// And to a vehicle.
    pub fn vehicleSteps(self: *MapKernel, cx: i64, cz: i64) i64 {
        if (cx < 0 or cz < 0) return 0;
        return route.vehicleSteps(self.map(), @intCast(cx), @intCast(cz));
    }
    /// And to a bus: a vehicle's, none across a fence.
    pub fn busSteps(self: *MapKernel, cx: i64, cz: i64) i64 {
        if (cx < 0 or cz < 0) return 0;
        return route.busSteps(self.map(), @intCast(cx), @intCast(cz));
    }
    /// What a route of cells costs by the search's rules (`vehicle` 0: a
    /// dinosaur's), -1 if it is not a run of neighbors. For tests.
    pub fn routeCost(self: *MapKernel, cells: *const Longs, vehicle: i64, off_road: i64) f64 {
        const w: u32 = @intCast(std.math.clamp(off_road, 1, route.OFF_ROAD_MAX));
        return if (vehicle != 0) route.cost(self.map(), .vehicle, cells.items(), w) else route.cost(self.map(), .dinosaur, cells.items(), 1);
    }
    /// Cells the last search looked at, for measuring.
    pub fn routeExpanded(self: *MapKernel) i64 {
        return @intCast(self.search.expanded);
    }

    // --- The ground's mesh (ground.zig) ---

    /// ParkMap._cell_surface: what lies on a cell (a Terrain.SURFACE_* value).
    pub fn surfaceAt(self: *MapKernel, cx: i64, cz: i64) i64 {
        return ground.surface(self.map(), cx, cz);
    }
    /// ParkMap.bend_code: the bend of a road or a tour track a cell is part of, 0 for none.
    pub fn bendCode(self: *MapKernel, cx: i64, cz: i64) i64 {
        return ground.bendCode(self.map(), cx, cz);
    }
    /// Terrain._build_chunk: the mesh of cells (x0, z0) to (x0 + w, z0 + d)
    /// of a terrain `n` cells a side (`cell` meters), from this map's heights
    /// and cells. `tint`: the tint noise at every corner ((n + 1) squared),
    /// `options`: 1 the map says what lies on cells, 2 roads bend. The
    /// vertices made, 0 if the sizes do not fit; then `ground_verts`,
    /// `ground_normals`, `ground_colors`, `ground_uv` and `ground_uv2` hand
    /// the five arrays over (the last chunk's, until the next).
    pub fn groundChunk(self: *MapKernel, n: i64, cell: f64, x0: i64, z0: i64, w: i64, d: i64, tint: *const Floats, water_level: f64, options: i64) i64 {
        if (self.mesh_scratch == null) self.mesh_scratch = gd.allocator.create(ground.Scratch) catch return 0;
        const total: usize = if (w > 0 and d > 0 and w <= ground.CHUNK and d <= ground.CHUNK) @intCast(w * d * 6) else 0;
        if (total == 0) return 0;
        // Fresh arrays each time: those handed out last time are the script's now.
        self.mesh_verts.deinit();
        self.mesh_normals.deinit();
        self.mesh_colors.deinit();
        self.mesh_uv.deinit();
        self.mesh_uv2.deinit();
        self.mesh_verts = gd.PackedVector3Array.init();
        self.mesh_normals = gd.PackedVector3Array.init();
        self.mesh_colors = gd.PackedColorArray.init();
        self.mesh_uv = gd.PackedVector2Array.init();
        self.mesh_uv2 = gd.PackedVector2Array.init();
        self.mesh_verts.resize(total);
        self.mesh_normals.resize(total);
        self.mesh_colors.resize(total);
        self.mesh_uv.resize(total);
        self.mesh_uv2.resize(total);
        const out = ground.Out{
            .verts = self.mesh_verts.itemsMut(),
            .normals = self.mesh_normals.itemsMut(),
            .colors = self.mesh_colors.itemsMut(),
            .uv = self.mesh_uv.itemsMut(),
            .uv2 = self.mesh_uv2.itemsMut(),
        };
        if (!ground.build(self.map(), self.mesh_scratch.?, n, cell, x0, z0, w, d, tint.items(), water_level, options, out)) {
            self.mesh_verts.resize(0);
            self.mesh_normals.resize(0);
            self.mesh_colors.resize(0);
            self.mesh_uv.resize(0);
            self.mesh_uv2.resize(0);
            return 0;
        }
        return @intCast(total);
    }
    pub fn groundVerts(self: *MapKernel) gd.PackedVector3Array {
        return self.mesh_verts.share();
    }
    pub fn groundNormals(self: *MapKernel) gd.PackedVector3Array {
        return self.mesh_normals.share();
    }
    pub fn groundColors(self: *MapKernel) gd.PackedColorArray {
        return self.mesh_colors.share();
    }
    pub fn groundUv(self: *MapKernel) gd.PackedVector2Array {
        return self.mesh_uv.share();
    }
    pub fn groundUv2(self: *MapKernel) gd.PackedVector2Array {
        return self.mesh_uv2.share();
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
        gd.registerMethod(MapKernel, n, "layout_rev", layoutRev);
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
        gd.registerMethod(MapKernel, n, "visitor_cell", visitorCell);
        gd.registerMethod(MapKernel, n, "staff_cell", staffCell);
        gd.registerMethod(MapKernel, n, "drivable", drivable);
        gd.registerMethod(MapKernel, n, "can_step_ortho", canStepOrtho);
        gd.registerMethod(MapKernel, n, "can_step", canStep);
        gd.registerMethod(MapKernel, n, "fenced", fenced);
        gd.registerMethod(MapKernel, n, "may_step", mayStep);
        gd.registerMethod(MapKernel, n, "vehicle_fenced", vehicleFenced);
        gd.registerMethod(MapKernel, n, "gate_between", gateBetween);
        gd.registerMethod(MapKernel, n, "vehicle_zone", vehicleZone);
        gd.registerMethod(MapKernel, n, "set_gate_open", setGateOpen);
        gd.registerMethod(MapKernel, n, "body_fence", bodyFence);
        gd.registerMethod(MapKernel, n, "nearest_pose", nearestPose);
        gd.registerMethod(MapKernel, n, "body_sweep", bodySweep);
        gd.registerMethod(MapKernel, n, "body_walls", bodyWalls);
        gd.registerMethod(MapKernel, n, "drive_way", driveWay);
        gd.registerMethod(MapKernel, n, "body_bend", bodyBend);
        gd.registerMethod(MapKernel, n, "body_fits", bodyFits);
        gd.registerMethod(MapKernel, n, "set_gates", setGates);
        gd.registerMethod(MapKernel, n, "nearest_walkable", nearestWalkable);
        gd.registerMethod(MapKernel, n, "tree_fraction", treeFraction);
        gd.registerMethod(MapKernel, n, "giant_near", giantNear);
        gd.registerMethod(MapKernel, n, "litter", litter);
        gd.registerMethod(MapKernel, n, "litter_version", litterVersion);
        gd.registerMethod(MapKernel, n, "set_litter", setLitter);
        gd.registerMethod(MapKernel, n, "add_litter", addLitter);
        gd.registerMethod(MapKernel, n, "clear_litter", clearLitter);
        gd.registerMethod(MapKernel, n, "litter_near", litterNear);
        gd.registerMethod(MapKernel, n, "sweep", sweep);
        gd.registerMethod(MapKernel, n, "litter_stats", litterStats);
        gd.registerMethod(MapKernel, n, "littered", littered);
        gd.registerMethod(MapKernel, n, "cuts", cuts);
        gd.registerMethod(MapKernel, n, "set_cuts", setCuts);
        gd.registerMethod(MapKernel, n, "cut", cut);
        gd.registerMethod(MapKernel, n, "grass_length", grassLength);
        gd.registerMethod(MapKernel, n, "untidy_at", untidyAt);
        gd.registerMethod(MapKernel, n, "sight", sight);
        gd.registerMethod(MapKernel, n, "region_at", regionAt);
        gd.registerMethod(MapKernel, n, "region_grid", regionGrid);
        gd.registerMethod(MapKernel, n, "region_info", regionInfo);
        gd.registerMethod(MapKernel, n, "sea_grid", seaGrid);
        gd.registerMethod(MapKernel, n, "water_from_heights", waterFromHeights);
        gd.registerMethod(MapKernel, n, "erode", erode);
        gd.registerMethod(MapKernel, n, "graph_points", graphPoints);
        gd.registerMethod(MapKernel, n, "graph_links", graphLinks);
        gd.registerMethod(MapKernel, n, "fence_edges", fenceEdges);
        gd.registerMethod(MapKernel, n, "gate_edges", gateEdges);
        gd.registerMethod(MapKernel, n, "dino_path", dinoPath);
        gd.registerMethod(MapKernel, n, "vehicle_path", vehiclePath);
        gd.registerMethod(MapKernel, n, "bus_path", busPath);
        gd.registerMethod(MapKernel, n, "dino_steps", dinoSteps);
        gd.registerMethod(MapKernel, n, "vehicle_steps", vehicleSteps);
        gd.registerMethod(MapKernel, n, "bus_steps", busSteps);
        gd.registerMethod(MapKernel, n, "route_cost", routeCost);
        gd.registerMethod(MapKernel, n, "route_expanded", routeExpanded);
        gd.registerMethod(MapKernel, n, "surface_at", surfaceAt);
        gd.registerMethod(MapKernel, n, "bend_code", bendCode);
        gd.registerMethod(MapKernel, n, "ground_chunk", groundChunk);
        gd.registerMethod(MapKernel, n, "ground_verts", groundVerts);
        gd.registerMethod(MapKernel, n, "ground_normals", groundNormals);
        gd.registerMethod(MapKernel, n, "ground_colors", groundColors);
        gd.registerMethod(MapKernel, n, "ground_uv", groundUv);
        gd.registerMethod(MapKernel, n, "ground_uv2", groundUv2);
    }
};
