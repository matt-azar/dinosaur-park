//! Terrain, cells, fences and regions used by the simulation kernels.
//! Apply edits through setCell, setEdge and patchHeights. Restore complete
//! layers through setCells, setFences and setHeights. Edits invalidate the
//! region cache. The next region query or settle() rebuilds it.
//!
//! Threads: every function that takes `*const Map` only reads, and may be
//! called from any chunk of a job. The functions that take `*Map` may flood
//! the regions first. A kernel that asks them from a job calls `settle()`
//! once on the calling thread before `jobs.each`: after it they only read too.
const std = @import("std");
const gd = @import("storage.zig").host;
const HeightField = @import("height_field.zig").HeightField;

const alloc = gd.allocator;

// --- What the grids hold ------------------------------------------------------

/// `Map.flags`, a bit each: the script's byte arrays of the same names.
pub const WATER: u8 = 1;
pub const PATH: u8 = 2;
pub const ROAD: u8 = 4;
pub const TRACK: u8 = 8;
/// A building stands on the cell (`ParkMap.bld[i] != null`).
pub const BUILT: u8 = 16;
/// An "employees only" bollard (counts only on a path, as in the script).
pub const BOLLARD: u8 = 32;
pub const TRACK_MID: u8 = 64;
/// Kept by the map itself on every write: a dinosaur can stand here
/// (`ParkMap.is_walkable`).
pub const WALK: u8 = 128;

/// `Map.bridge`: the kind in the low two bits, then two flags (ParkMap.BRIDGE_*).
pub const BRIDGE_FOOT: u8 = 1;
pub const BRIDGE_ROAD: u8 = 2;
pub const BRIDGE_TRACK: u8 = 3;
pub const BRIDGE_ALONG_Z: u8 = 4;
pub const BRIDGE_OVER: u8 = 8;

/// `Map.tree` (ParkMap.TREE, TREE_GIANT).
pub const TREE: u8 = 1;
pub const TREE_GIANT: u8 = 2;

/// A fence edge (`Map.fence_h`, `fence_v`): none, or its kind + 1. Indexed as
/// the script's `fence_h` (z * n + x, the edge on the north side of cell
/// (x, z)) and `fence_v` (z * (n + 1) + x, the edge on its west side).
pub const FENCE_NONE: u8 = 0;
pub const FENCE_BASIC: u8 = 1;
pub const FENCE_HIGH: u8 = 2;

/// A body against the fences (`Map.bodyFence`, `bodySweep`): what counts as
/// a fence to it. Every fence, gates too (an animal, the bus); every fence
/// but a gate (the other vehicles, which wait for a gate to open); every
/// fence but a gate standing open now (the owner at the wheel).
pub const BODY_ALL: u64 = 0;
pub const BODY_GATES: u64 = 1;
pub const BODY_OPEN: u64 = 2;
/// The fence part of a mode (the two bits above).
pub const BODY_FENCES: u64 = 3;
/// Added to a mode: the outline of every building counts as a wall too, an
/// edge between a cell with a building (`BUILT`) and one without (Matt,
/// 2026-12-15: "Vehicles are still able to drive through people and
/// buildings"). Every vehicle's body. A box of cells may be left open
/// (`bodyWalls`): its own garage while it docks.
pub const BODY_WALLS: u64 = 4;
/// Half a wall's thickness, meters: the line of the footprint's edge.
pub const WALL_HALF: f64 = 0.02;

/// A mode with walls, the cells x0 <= x < x1, z0 <= z < z1 open (none when
/// x1 <= x0): bits 8 to 55 of the mode, twelve bits a number.
pub fn bodyWalls(fences: u64, x0: i64, z0: i64, x1: i64, z1: i64) u64 {
    const c = struct {
        fn of(v: i64) u64 {
            return @intCast(std.math.clamp(v, 0, 4095));
        }
    };
    return (fences & BODY_FENCES) | BODY_WALLS | c.of(x0) << 8 | c.of(z0) << 20 | c.of(x1) << 32 | c.of(z1) << 44;
}
/// Half a fence's thickness to each side of its line, meters: an ordinary
/// fence's posts are 0.26 m across, a high-security fence's 0.4
/// (ParkVisuals.FENCE_PART_SIZE).
pub const FENCE_HALF_BASIC: f64 = 0.13;
pub const FENCE_HALF_HIGH: f64 = 0.2;
/// Most fence sections one body check weighs (a 28 m square holds about 450
/// cell edges). More, and the body counts as blocked.
pub const BODY_SEGS: usize = 512;
/// The furthest any point of a body moves between two poses `bodySweep`
/// checks, meters: under the thinnest body (a tail's tip with the fence's
/// thickness is about 0.6 m across), so no fence slips through between them.
pub const BODY_STEP: f64 = 0.4;

/// One shape of a body, meters: a rectangle from `back` behind its joint to
/// `front` ahead of it and `half` to each side, grown by `round` all round
/// (a capsule when `half` is 0). Its joint is `pivot` ahead of the body's
/// middle (behind when below 0), and it is turned `angle` radians there
/// (toward the body's right, +x of its model, when above 0). A rigid shape
/// (`most` 0) always points along the body; one that bends (a neck, a tail)
/// turns at its joint up to `most` either way as `bodyStep` finds room, and
/// its angle is kept from step to step (a dinosaur's row), so it never
/// swings through a fence to the other side. A dinosaur has three (trunk
/// and legs, neck and head, tail: Dinosaur.body), a vehicle one.
pub const Shape = extern struct {
    front: f64,
    back: f64,
    half: f64,
    round: f64,
    pivot: f64,
    angle: f64,
    most: f64,

    /// The furthest any point of it lies from its joint.
    pub fn length(self: Shape) f64 {
        return @sqrt(@max(self.front * self.front, self.back * self.back) + self.half * self.half) + self.round;
    }

    /// The furthest any point of it lies from the body's middle.
    pub fn reach(self: Shape) f64 {
        return @abs(self.pivot) + self.length();
    }
};

/// The most a neck or tail turns at its joint in one step of `bodyStep`
/// when it needs room, radians (and twice that).
pub const BEND_STEP: f64 = 0.25;
/// How fast a bent neck or tail comes straight again as the body moves,
/// radians a meter its tip travels.
pub const BEND_EASE: f64 = 0.15;
/// PackedFloat64Array stride shared by the shape reader and writer.
pub const SHAPE_WIDTH = @sizeOf(Shape) / @sizeOf(f64);

/// The most shapes a body has.
pub const BODY_SHAPES: usize = 4;

/// A fence section in a body's frame (u ahead, v to the side), with its half
/// thickness: what `depthAmong` weighs each shape against.
const Seg = struct { au: f64, av: f64, bu: f64, bv: f64, th: f64 };

/// How far the deepest of `segs` reaches into shape `s` turned `a` radians
/// at its joint (below 0: clear of them all), each grown by `extra` (a
/// margin); with `sum`, how far all of them reach in, added up.
fn shapeDepth(segs: []const Seg, s: Shape, a: f64, extra: f64, sum: bool) f64 {
    const ca = @cos(a);
    const sa = @sin(a);
    var deepest: f64 = if (sum) 0.0 else -std.math.inf(f64);
    for (segs) |g| {
        // Into the shape's own frame: about its joint, by its angle.
        const pu = g.au - s.pivot;
        const qu = g.bu - s.pivot;
        var t = s;
        t.round += g.th + extra;
        const d = segDepth(pu * ca + g.av * sa, g.av * ca - pu * sa, qu * ca + g.bv * sa, g.bv * ca - qu * sa, t);
        if (sum) deepest += @max(0.0, d) else deepest = @max(deepest, d);
    }
    return deepest;
}

/// How far a fence segment from a to b (in a shape's frame: u ahead, v to
/// the side) reaches into the shape, meters: the shape's `round` less the
/// segment's distance from its rectangle when it is outside, more by how
/// deep it goes when it cuts the rectangle. Below 0 it is clear of it.
fn segDepth(au: f64, av: f64, bu: f64, bv: f64, s: Shape) f64 {
    const lo_u = -s.back;
    const hi_u = s.front;
    const lo_v = -s.half;
    const hi_v = s.half;
    const du = bu - au;
    const dv = bv - av;
    // Liang-Barsky: the part of the segment inside the rectangle, [t0, t1].
    var t0: f64 = 0.0;
    var t1: f64 = 1.0;
    var cuts = true;
    const ps = [4]f64{ -du, du, -dv, dv };
    const qs = [4]f64{ au - lo_u, hi_u - au, av - lo_v, hi_v - av };
    for (ps, qs) |p, q| {
        if (p == 0.0) {
            if (q < 0.0) cuts = false;
        } else {
            const r = q / p;
            if (p < 0.0) {
                if (r > t1) cuts = false else if (r > t0) t0 = r;
            } else {
                if (r < t0) cuts = false else if (r < t1) t1 = r;
            }
        }
        if (!cuts) break;
    }
    if (cuts and t0 <= t1) {
        // How deep inside: how far the shape would have to move across one
        // of its sides to leave the part of the segment inside it behind,
        // the least of the four (for a fence across a neck near the nose,
        // the nose's distance past it: backing off brings it down).
        const cs = [4]f64{ au - lo_u, hi_u - au, av - lo_v, hi_v - av };
        const ss = [4]f64{ du, -du, dv, -dv };
        var least: f64 = std.math.inf(f64);
        for (cs, ss) |c, sl| least = @min(least, @max(c + sl * t0, c + sl * t1));
        return s.round + least;
    }
    // Outside: the nearer of the ends to the rectangle, and of its corners to the segment.
    var d2 = @min(rectDist2(au, av, lo_u, hi_u, lo_v, hi_v), rectDist2(bu, bv, lo_u, hi_u, lo_v, hi_v));
    const len2 = du * du + dv * dv;
    if (len2 > 1.0e-12) {
        const corners = [4][2]f64{ .{ lo_u, lo_v }, .{ lo_u, hi_v }, .{ hi_u, lo_v }, .{ hi_u, hi_v } };
        for (corners) |k| {
            const t = std.math.clamp(((k[0] - au) * du + (k[1] - av) * dv) / len2, 0.0, 1.0);
            const ex = au + du * t - k[0];
            const ez = av + dv * t - k[1];
            d2 = @min(d2, ex * ex + ez * ez);
        }
    }
    return s.round - @sqrt(d2);
}

/// Signed turn in (-pi, pi]. Use the same direction for a half turn in
/// predicting, sweeping and taking a step.
pub inline fn wrapPi(v: f64) f64 {
    var a = @mod(v + std.math.pi, 2.0 * std.math.pi);
    if (a <= 0.0) a += 2.0 * std.math.pi;
    return a - std.math.pi;
}

inline fn rectDist2(pu: f64, pv: f64, lo_u: f64, hi_u: f64, lo_v: f64, hi_v: f64) f64 {
    const dx = @max(@max(lo_u - pu, pu - hi_u), 0.0);
    const dz = @max(@max(lo_v - pv, pv - hi_v), 0.0);
    return dx * dx + dz * dz;
}

/// The fence sections near a body (`Map.gatherFences`): each as
/// x | z << 12 | dir << 24 | high << 25 | wall << 26 (a building's outline,
/// `BODY_WALLS`).
pub const Fences = struct {
    edges: [BODY_SEGS]u32 = undefined,
    n: usize = 0,
    /// More sections stood there than it holds.
    full: bool = false,
};

/// Sight lines (ParkMap.SIGHT_TREE, SIGHT_TREE_TOP, SIGHT_MIN, GIANT_CROWN, GIANT_TOP).
pub const SIGHT_TREE: f64 = 0.78;
pub const SIGHT_TREE_TOP: f64 = 8.0;
pub const SIGHT_MIN: f64 = 0.06;
pub const GIANT_CROWN: f64 = 9.0;
pub const GIANT_TOP: f64 = 17.0;
/// Terrain.MAX_H: no ground is higher.
pub const MAX_H: f64 = 72.0;

/// A cell, or `NO_CELL`.
pub const Cell = struct {
    x: i64,
    z: i64,
    pub inline fn eql(a: Cell, b: Cell) bool {
        return a.x == b.x and a.z == b.z;
    }
};
pub const NO_CELL: Cell = .{ .x = -1, .z = -1 };

/// A point in the world, in doubles.
pub const Point = struct { x: f64, y: f64, z: f64 };

/// One region: the land its animals can roam, fenced or cut off by water.
pub const Region = struct {
    /// Its cells (indices), in the order the flood reached them.
    cells: []const i32,
    /// Its cells beside water, and those of them beside water that is not sea.
    shore: []const i32,
    fresh: []const i32,
    /// Guests can walk into it (a path in it joins the gates).
    public: bool,
    /// Part of its fence is basic fence with other ground beyond.
    weak: bool,
};

const Info = struct {
    cells_at: usize,
    cells_len: usize,
    shore_at: usize,
    shore_len: usize,
    fresh_at: usize = 0,
    fresh_len: usize = 0,
    public: bool,
    weak: bool = false,
};

/// One lake or pond of a reserve. `world/lakes.zig` moves its water, and what
/// animals do to it is in `game/dinosaurs/drinking.zig`.
pub const Lake = struct {
    /// Its lowest-numbered cell when full.
    first: u32,
    /// How far drinking has lowered it, meters, on top of `Map.lake_drop`,
    /// and the same in steps as the map shows it.
    taken: f64 = 0,
    steps: u8 = 0,
    /// Liters drunk from it lately. Whoever drinks also tramples the edge
    /// and leaves dung, about in proportion to its size.
    fouling: f64 = 0,
    /// How foul it is drawn, in eighths.
    murk: u8 = 0,
    /// Cells it covers when full.
    cells: u32 = 0,
    /// Under water now: square meters and cubic meters.
    area: f64 = 0,
    volume: f64 = 0,
    /// How well it would keep several large herds through the worst drought,
    /// 0 for a pond that dries up to nearly 1 for a big lake.
    lasting: f64 = 0,

    /// Meters in a step.
    pub const step = 0.05;
    /// Liters of `fouling` in a liter of water that make it as foul as it gets.
    const foulest = 1.0 / 7.0;

    pub fn extra(self: *const Lake) f64 {
        return step * @as(f64, @floatFromInt(self.steps));
    }
    /// 0 for clean water, 1 for mud and dung.
    pub fn foul(self: *const Lake) f64 {
        if (self.volume <= 0) return 0;
        return @min(1, self.fouling / (1000 * self.volume * foulest));
    }
};

/// A list that grows, on the engine's allocator.
pub fn List(comptime T: type) type {
    return struct {
        buf: []T = &.{},
        len: usize = 0,
        const Self = @This();

        pub fn clear(self: *Self) void {
            self.len = 0;
        }
        pub fn free(self: *Self) void {
            if (self.buf.len != 0) alloc.free(self.buf);
            self.* = .{};
        }
        pub fn push(self: *Self, v: T) void {
            if (self.len == self.buf.len) {
                const cap = if (self.buf.len == 0) 64 else self.buf.len * 2;
                const grown = alloc.alloc(T, cap) catch @trap();
                @memcpy(grown[0..self.len], self.buf[0..self.len]);
                if (self.buf.len != 0) alloc.free(self.buf);
                self.buf = grown;
            }
            self.buf[self.len] = v;
            self.len += 1;
        }
        pub inline fn items(self: *const Self) []const T {
            return self.buf[0..self.len];
        }
    };
}

fn grid(comptime T: type, len: usize, fill: T) []T {
    if (len == 0) return &.{};
    const g = alloc.alloc(T, len) catch @trap();
    @memset(g, fill);
    return g;
}

fn drop(g: anytype) void {
    if (g.*.len != 0) alloc.free(g.*);
    g.* = &.{};
}

inline fn lerp(a: f64, b: f64, t: f64) f64 {
    return a + (b - a) * t;
}

/// Truncate toward zero. What does not fit (a position that is
/// not a number) becomes the lowest integer, as on the machines the game
/// runs on, so it is off the map and never an index.
inline fn toInt(v: f64) i64 {
    if (!(v > -9.0e18 and v < 9.0e18)) return std.math.minInt(i64);
    return @intFromFloat(v);
}

/// The water an animal can cross: how deep it wades, whether it swims, how
/// low a swimmer rides, and the region whose dry ground its route may use.
/// The default is none: dry ground only, as before.
pub const Wet = struct {
    /// The deepest water it walks through, meters (0: none).
    wade: f64 = 0,
    /// It swims, so any depth will do.
    swims: bool = false,
    /// How far below the surface a swimmer's body rides, meters.
    float: f64 = 0,
    /// How far a swimmer lying on the bottom is below the bed's level.
    sag: f64 = 0,
    /// The only region whose dry cells a route may step on (-1: any). An
    /// animal that crosses water stays in its own exhibit: water joins no
    /// two regions.
    region: i32 = -1,
    /// The share of its run it keeps on dry land.
    ashore: f64 = 1,

    pub inline fn any(w: Wet) bool {
        return w.wade > 0 or w.swims;
    }
};

pub const Map = struct {
    // --- The ground ---
    heights: gd.PackedFloat32Array, // terrain height snapshot until either writes
    field: HeightField,
    /// Game.WATER_LEVEL: the sea, and a full lake.
    water_level: f64,
    /// Meters the lakes stand below that (world/lakes.zig). 0 in parks.
    lake_drop: f64,
    /// Which lake covers a cell when full, or lies within two cells of it,
    /// counted from 1. 0 for none. Empty where no lake has a level of its own
    /// (world/lakes.zig numbers them).
    lake: []u16 = &.{},
    lakes: []Lake = &.{},
    /// Whether `Lake.steps` is above 0 for any of them.
    lake_drunk: bool = false,
    /// Counts the times the lakes were numbered anew, and every change to
    /// how they look.
    lake_map: u32 = 0,
    lake_look: u32 = 0,

    // --- The cells: n * n of each, index z * n + x ---
    n: i64,
    upkeep: @import("upkeep.zig").Upkeep,
    flags: []u8,
    bridge: []u8,
    tree: []u8,
    /// Walking height at the middle of a bridge cell (ParkMap.deck).
    deck: []f32,
    /// 1 where a building opens the ground for stairs going down through it
    /// (`Building.opens_ground`: the script's `built` is 2 there). Only the
    /// ground's mesh asks (ground.zig, `SURFACE_HOLE`).
    hole: []u8,
    // --- The fence edges ---
    fence_h: []u8, // (n + 1) * n
    fence_v: []u8, // n * (n + 1)
    /// The gates the player built on fence edges (ParkMap.hand_gates), 1 a
    /// gate, indexed as `fence_h` and `fence_v`. Road and tour track that
    /// run through a fence make a gate there of themselves (`gateBetween`).
    gate_h: []u8,
    gate_v: []u8,
    /// 1 where a gate stands open now (Gates.is_open), indexed as `fence_h`
    /// and `fence_v`: the owner at the wheel passes only those (`BODY_OPEN`).
    open_h: []u8,
    open_v: []u8,
    /// What a ground vehicle can drive to (route.zig `zoneOf`): a number
    /// for each cell, the same for cells joined by a vehicle's steps, -1
    /// where none can be. Flooded when asked after any change (`zone_rev`).
    zone: []i32,
    zone_rev: i64,

    // --- Regions: flooded when asked for after a change ---
    region: []i32, // n * n: the region of each cell, -1 where nothing can stand
    sea: []u8, // n * n: 1 = water joined to the map's edge
    reach: []u8, // n * n: 1 = a path cell guests can walk to from the gates
    regions_dirty: bool,
    /// The next flood keeps `sea`: an edit that changed no water (world.zig).
    sea_known: bool = false,
    // One bit per 8x8 block. Only valid after the region flood, which
    // already depends on every change to BUILT or either fence layer.
    obstacles: [64]u64 = @splat(0),
    infos: List(Info),
    cells_flat: []i32, // every region's cells, end to end
    shore_flat: List(i32),
    fresh_flat: List(i32),
    weak_at: List(i32),
    stack: List(i32),
    largest: i32,
    /// The gates' cells (index, or -1) and the bus stops' pavement cells: what
    /// decides where guests can get to (ParkMap.entrance_cell, entrance2_cell, bus_links).
    gate: [2]i32,
    links: List(i32),

    // --- Change counters: a kernel that keeps something worked out from the
    // map remembers the counter and looks again when it has moved. ---
    /// Any change at all.
    rev: i64,
    /// The heights.
    ground_rev: i64,
    /// What lies on the cells (flags, bridge, deck).
    cells_rev: i64,
    /// Trees.
    tree_rev: i64,
    /// Fences put up or taken down.
    fence_rev: i64,
    /// A new flood of the regions.
    region_rev: i64,
    /// Road laid or taken up (what a vehicle's route search keeps its road distances by).
    road_rev: i64,
    /// `ground_rev`, `cells_rev`, `tree_rev` and `fence_rev` when the map was
    /// last built from its saved section (world.zig). While they still
    /// match, every layer taken from the section is as the section says,
    /// so an edit can patch the layers it changed and share the rest.
    baked: [4]i64 = @splat(-1),
    /// Grids an earlier map left behind for the next patched map to reuse
    /// (`releaseExcept`, `takeSpare`), so an edit maps no fresh memory.
    spare_u8: [4][]u8 = @splat(&.{}),
    spare_i32: [2][]i32 = @splat(&.{}),

    pub fn init(self: *Map) void {
        self.* = .{
            .heights = gd.PackedFloat32Array.init(),
            .field = .{},
            .water_level = 0.0,
            .lake_drop = 0.0,
            .n = 0,
            .upkeep = .init(),
            .flags = &.{},
            .bridge = &.{},
            .tree = &.{},
            .deck = &.{},
            .hole = &.{},
            .fence_h = &.{},
            .fence_v = &.{},
            .gate_h = &.{},
            .gate_v = &.{},
            .open_h = &.{},
            .open_v = &.{},
            .zone = &.{},
            .zone_rev = -1,
            .region = &.{},
            .sea = &.{},
            .reach = &.{},
            .regions_dirty = true,
            .infos = .{},
            .cells_flat = &.{},
            .shore_flat = .{},
            .fresh_flat = .{},
            .weak_at = .{},
            .stack = .{},
            .largest = -1,
            .gate = .{ -1, -1 },
            .links = .{},
            .rev = 0,
            .ground_rev = 0,
            .cells_rev = 0,
            .tree_rev = 0,
            .fence_rev = 0,
            .region_rev = 0,
            .road_rev = 0,
        };
    }

    pub fn markBaked(self: *Map) void {
        self.baked = .{ self.ground_rev, self.cells_rev, self.tree_rev, self.fence_rev };
    }
    pub fn isBaked(self: *const Map) bool {
        return std.mem.eql(i64, &self.baked, &.{ self.ground_rev, self.cells_rev, self.tree_rev, self.fence_rev });
    }

    /// Free what this map owns that `keep` does not share. A map patched
    /// from another (world.zig `patch`) shares the layers an edit left alone.
    pub fn releaseExcept(self: *Map, keep: *Map) void {
        if (self.upkeep.litter.values.ptr != keep.upkeep.litter.values.ptr) self.upkeep.litter.data.deinit();
        if (self.upkeep.cuts.values.ptr != keep.upkeep.cuts.values.ptr) self.upkeep.cuts.data.deinit();
        if (self.heights.items().ptr != keep.heights.items().ptr) self.heights.deinit();
        inline for (.{ "flags", "bridge", "tree", "deck", "hole", "fence_h", "fence_v", "gate_h", "gate_v", "open_h", "open_v", "zone", "region", "sea", "reach", "cells_flat", "lake", "lakes" }) |name| {
            const mine = @field(self, name);
            if (mine.len != 0 and mine.ptr != @field(keep, name).ptr) {
                if (!keep.giveSpare(mine)) alloc.free(mine);
            }
        }
        inline for (.{ "infos", "shore_flat", "fresh_flat", "weak_at", "stack", "links" }) |name| {
            if (@field(self, name).buf.ptr != @field(keep, name).buf.ptr) @field(self, name).free();
        }
        self.freeSpares();
        self.* = undefined;
    }

    fn giveSpare(self: *Map, grid_: anytype) bool {
        const bin = switch (@TypeOf(grid_)) {
            []u8 => &self.spare_u8,
            []i32 => &self.spare_i32,
            else => return false,
        };
        for (bin) |*slot| if (slot.len == 0) {
            slot.* = grid_;
            return true;
        };
        return false;
    }

    /// A grid of `len` left by an earlier map, or a new one. Its values are
    /// whatever they were: the caller fills it.
    pub fn takeSpare(self: *Map, comptime T: type, len: usize) []T {
        const bin = if (T == u8) &self.spare_u8 else &self.spare_i32;
        for (bin) |*slot| if (slot.len == len) {
            defer slot.* = &.{};
            return slot.*;
        };
        return alloc.alloc(T, len) catch @trap();
    }

    /// Hand the spare grids to another map.
    pub fn moveSpares(self: *Map, to: *Map) void {
        to.spare_u8 = self.spare_u8;
        to.spare_i32 = self.spare_i32;
        self.spare_u8 = @splat(&.{});
        self.spare_i32 = @splat(&.{});
    }

    fn freeSpares(self: *Map) void {
        for (&self.spare_u8) |*g| drop(g);
        for (&self.spare_i32) |*g| drop(g);
    }

    pub fn deinit(self: *Map) void {
        self.freeSpares();
        self.upkeep.deinit();
        self.heights.deinit();
        self.field = .{};
        self.freeCells();
        self.infos.free();
        self.shore_flat.free();
        self.fresh_flat.free();
        self.weak_at.free();
        self.stack.free();
        self.links.free();
    }
    fn freeCells(self: *Map) void {
        drop(&self.flags);
        drop(&self.bridge);
        drop(&self.tree);
        drop(&self.deck);
        drop(&self.hole);
        drop(&self.fence_h);
        drop(&self.fence_v);
        drop(&self.gate_h);
        drop(&self.gate_v);
        drop(&self.open_h);
        drop(&self.open_v);
        drop(&self.zone);
        self.zone_rev = -1;
        drop(&self.region);
        drop(&self.sea);
        drop(&self.reach);
        drop(&self.cells_flat);
        drop(&self.lake);
        drop(&self.lakes);
        self.n = 0;
    }

    // --- Writing: the script's side (map_kernel.zig) ---------------------------

    /// Terrain's corner heights: (n + 1) * (n + 1) values, `cell` meters
    /// apart. Heights of any other size are ignored (false).
    pub fn setHeights(self: *Map, heights: *const gd.PackedFloat32Array, n: i64, cell: f64) bool {
        if (n < 0 or heights.len() != @as(usize, @intCast((n + 1) * (n + 1)))) return false;
        self.heights.deinit();
        self.heights = heights.share();
        self.field = .{ .heights = self.heights.items(), .n = n, .cell = cell };
        self.rev += 1;
        self.ground_rev += 1;
        return true;
    }
    /// The script changed the corners (x0, z0)..(x1, z1) of the heights this
    /// map already has: only those are copied. Anything else (another size,
    /// no heights yet) is a whole handover.
    pub fn patchHeights(self: *Map, heights: *const gd.PackedFloat32Array, n: i64, cell: f64, x0: i64, z0: i64, x1: i64, z1: i64) bool {
        if (n != self.field.n or cell != self.field.cell or heights.len() != self.heights.len() or self.heights.len() == 0)
            return self.setHeights(heights, n, cell);
        const w: usize = @intCast(n + 1);
        const ax: usize = @intCast(@max(0, @min(n, x0)));
        const bx: usize = @intCast(@max(0, @min(n, x1)));
        const az: usize = @intCast(@max(0, @min(n, z0)));
        const bz: usize = @intCast(@max(0, @min(n, z1)));
        if (ax > bx or az > bz) return true;
        const src = heights.items();
        const dst = self.heights.itemsMut(); // ours alone: the script wrote its own, or the engine copies them now
        if (src.ptr != dst.ptr) {
            var z = az;
            while (z <= bz) : (z += 1) @memcpy(dst[z * w + ax .. z * w + bx + 1], src[z * w + ax .. z * w + bx + 1]);
        }
        self.field.heights = dst;
        self.rev += 1;
        self.ground_rev += 1;
        return true;
    }
    pub inline fn hasHeights(self: *const Map) bool {
        return self.field.heights.len != 0;
    }
    pub inline fn hasCells(self: *const Map) bool {
        return self.n > 0;
    }

    fn resize(self: *Map, n: i64) void {
        if (n == self.n) return;
        self.freeCells();
        if (n <= 0) return;
        const un: usize = @intCast(n);
        const nn = un * un;
        self.n = n;
        self.upkeep.resetLitter(nn);
        self.flags = grid(u8, nn, WALK);
        self.bridge = grid(u8, nn, 0);
        self.tree = grid(u8, nn, 0);
        self.deck = grid(f32, nn, 0.0);
        self.hole = grid(u8, nn, 0);
        self.fence_h = grid(u8, (un + 1) * un, FENCE_NONE);
        self.fence_v = grid(u8, un * (un + 1), FENCE_NONE);
        self.gate_h = grid(u8, (un + 1) * un, 0);
        self.gate_v = grid(u8, un * (un + 1), 0);
        self.open_h = grid(u8, (un + 1) * un, 0);
        self.open_v = grid(u8, un * (un + 1), 0);
        self.zone = &.{}; // allocated by its first flood (route.zig)
        self.zone_rev = -1;
        self.region = grid(i32, nn, -1);
        self.sea = grid(u8, nn, 0);
        self.reach = grid(u8, nn, 0);
        self.cells_flat = grid(i32, nn, 0);
        self.regions_dirty = true;
    }

    pub inline fn walkBit(bits: u8, b: u8) u8 {
        // ParkMap.is_walkable: stairs and decks are no ground (but the road
        // under a footbridge is, and a tour track bridge's deck), then dry
        // land with no building.
        if (b != 0 and (b & 3) != BRIDGE_TRACK and !((b & BRIDGE_OVER) != 0 and (bits & ROAD) != 0)) return 0;
        if (((bits & WATER) == 0 or (b & 3) == BRIDGE_TRACK) and (bits & BUILT) == 0) return WALK;
        return 0;
    }

    /// Every cell at once (after a load, or `ParkMap.rebuild_all`): the
    /// script's arrays, n * n each. False (and nothing taken) if a size is wrong.
    pub fn setCells(self: *Map, n: i64, water: []const u8, path: []const u8, road: []const u8, track: []const u8, track_mid: []const u8, bridge: []const u8, tree: []const u8, bollard: []const u8, built: []const u8, deck: []const f32) bool {
        if (n <= 0) return false;
        const nn: usize = @intCast(n * n);
        if (water.len != nn or path.len != nn or road.len != nn or track.len != nn or track_mid.len != nn or bridge.len != nn or tree.len != nn or bollard.len != nn or built.len != nn or deck.len != nn) return false;
        self.resize(n);
        for (0..nn) |i| {
            var bits: u8 = 0;
            if (water[i] != 0) bits |= WATER;
            if (path[i] != 0) bits |= PATH;
            if (road[i] != 0) bits |= ROAD;
            if (track[i] != 0) bits |= TRACK;
            if (built[i] != 0) bits |= BUILT;
            if (bollard[i] != 0) bits |= BOLLARD;
            if (track_mid[i] != 0) bits |= TRACK_MID;
            self.flags[i] = bits | walkBit(bits, bridge[i]);
            self.hole[i] = @intFromBool(built[i] == 2);
        }
        @memcpy(self.bridge, bridge);
        @memcpy(self.tree, tree);
        @memcpy(self.deck, deck);
        self.rev += 1;
        self.cells_rev += 1;
        self.tree_rev += 1;
        self.road_rev += 1;
        self.regions_dirty = true;
        return true;
    }
    /// Every fence edge at once: the script's health and kind arrays.
    pub fn setFences(self: *Map, hp_h: []const f32, hp_v: []const f32, kind_h: []const u8, kind_v: []const u8) bool {
        if (self.n <= 0) return false;
        if (hp_h.len != self.fence_h.len or kind_h.len != self.fence_h.len or hp_v.len != self.fence_v.len or kind_v.len != self.fence_v.len) return false;
        for (self.fence_h, hp_h, kind_h) |*f, hp, k| f.* = if (hp > 0.0) k +% 1 else FENCE_NONE;
        for (self.fence_v, hp_v, kind_v) |*f, hp, k| f.* = if (hp > 0.0) k +% 1 else FENCE_NONE;
        self.rev += 1;
        self.fence_rev += 1;
        self.regions_dirty = true;
        return true;
    }
    /// One cell as it now is: `bits` are WATER..TRACK_MID. True if the
    /// regions are stale by it (the script then marks its own, so the two
    /// are flooded again together and their ids agree).
    pub fn setCell(self: *Map, i: i64, bits: u8, bridge: u8, tree: u8, deck: f32, hole: bool) bool {
        if (i < 0 or i >= self.n * self.n) return false;
        const at: usize = @intCast(i);
        const now = (bits & ~WALK) | walkBit(bits, bridge);
        const was = self.flags[at];
        var stale = false;
        if (self.hole[at] != @intFromBool(hole)) {
            self.hole[at] = @intFromBool(hole);
            self.cells_rev += 1;
            self.rev += 1;
        }
        if (was != now or self.bridge[at] != bridge or self.deck[at] != deck) {
            // Regions follow where animals can stand (a road under a
            // footbridge is in that bit), where guests can, the water beside
            // them and the decks guests cross by. Road and track alone do not.
            if (((was ^ now) & (WALK | WATER | PATH | BUILT | BOLLARD)) != 0 or self.bridge[at] != bridge) {
                self.regions_dirty = true;
                stale = true;
            }
            if (((was ^ now) & ROAD) != 0) self.road_rev += 1;
            self.flags[at] = now;
            self.bridge[at] = bridge;
            self.deck[at] = deck;
            self.cells_rev += 1;
            self.rev += 1;
        }
        if (self.tree[at] != tree) {
            self.tree[at] = tree;
            self.tree_rev += 1;
            self.rev += 1;
        }
        return stale;
    }
    /// One fence edge: `dir` 0 an edge of `fence_h`, 1 of `fence_v`, `at` its
    /// index there, `state` FENCE_NONE or the kind + 1. True if the regions
    /// are stale by it.
    pub fn setEdge(self: *Map, dir: i64, at: i64, state: u8) bool {
        const edges = if (dir == 0) self.fence_h else self.fence_v;
        if (at < 0 or at >= @as(i64, @intCast(edges.len))) return false;
        const e = &edges[@intCast(at)];
        if (e.* == state) return false;
        e.* = state;
        self.fence_rev += 1;
        self.rev += 1;
        self.regions_dirty = true;
        return true;
    }
    /// Every gate the player built at once (ParkMap.hand_gates), each edge as
    /// x | z << 12 | dir << 24 (`fenceEdges`): the others are taken away.
    /// Gates are no fences to a vehicle, so only the vehicles' zones and
    /// routes change: an animal is kept in by a gate as by any fence.
    pub fn setGates(self: *Map, edges: []const i64) void {
        if (self.n <= 0) return;
        @memset(self.gate_h, 0);
        @memset(self.gate_v, 0);
        for (edges) |e| {
            const x = e & 0xfff;
            const z = (e >> 12) & 0xfff;
            const dir = (e >> 24) & 1;
            const at = if (dir == 0) z * self.n + x else z * (self.n + 1) + x;
            const g = if (dir == 0) self.gate_h else self.gate_v;
            if (at >= 0 and at < @as(i64, @intCast(g.len))) g[@intCast(at)] = 1;
        }
        self.rev += 1;
        self.fence_rev += 1;
    }
    /// All the trees again (the script wrote its `tree` array directly).
    pub fn setTrees(self: *Map, tree: []const u8) bool {
        if (tree.len != self.tree.len) return false;
        if (std.mem.eql(u8, self.tree, tree)) return true;
        @memcpy(self.tree, tree);
        self.tree_rev += 1;
        self.rev += 1;
        return true;
    }
    /// The regions must be flooded again, and where guests come in: the gates'
    /// cells (index, or -1) and the bus stops' pavement cells.
    pub fn regionsStale(self: *Map, gate: i64, gate2: i64, links: []const i32) void {
        self.gate = .{ self.cellIndexOr(gate), self.cellIndexOr(gate2) };
        self.links.clear();
        for (links) |l| self.links.push(l);
        self.regions_dirty = true;
        self.rev += 1;
    }
    inline fn cellIndexOr(self: *const Map, i: i64) i32 {
        return if (i >= 0 and i < self.n * self.n) @intCast(i) else -1;
    }

    // --- The ground --------------------------------------------------------------

    /// Terrain.height_at: the surface height at a world point, 0 with no heights.
    pub inline fn heightAt(self: *const Map, x: f64, z: f64) f64 {
        if (self.field.heights.len == 0) return 0.0;
        return self.field.heightAt(x, z);
    }
    /// Terrain.vh: the height of corner (x, z), clamped to the map.
    pub inline fn cornerHeight(self: *const Map, x: i64, z: i64) f64 {
        if (self.field.heights.len == 0) return 0.0;
        const hn = self.field.n;
        const cx: usize = @intCast(@max(0, @min(hn, x)));
        const cz: usize = @intCast(@max(0, @min(hn, z)));
        return self.field.heights[cz * @as(usize, @intCast(hn + 1)) + cx];
    }
    /// Terrain.cell_height: the mean of a cell's four corners.
    pub inline fn cellHeight(self: *const Map, cx: i64, cz: i64) f64 {
        return (self.cornerHeight(cx, cz) + self.cornerHeight(cx + 1, cz) + self.cornerHeight(cx, cz + 1) + self.cornerHeight(cx + 1, cz + 1)) * 0.25;
    }
    /// Terrain.cell_slope: highest corner less lowest.
    pub inline fn cellSlope(self: *const Map, cx: i64, cz: i64) f64 {
        const a = self.cornerHeight(cx, cz);
        const b = self.cornerHeight(cx + 1, cz);
        const d = self.cornerHeight(cx, cz + 1);
        const e = self.cornerHeight(cx + 1, cz + 1);
        return @max(@max(a, b), @max(d, e)) - @min(@min(a, b), @min(d, e));
    }
    /// The size of a cell in meters (Game.CELL).
    pub inline fn cellSize(self: *const Map) f64 {
        return self.field.cell;
    }

    /// ParkMap.world_to_cell: the cell a world point is in (may be off the map).
    pub inline fn cellOf(self: *const Map, x: f64, z: f64) Cell {
        return .{ .x = toInt(@floor(x / self.field.cell)), .z = toInt(@floor(z / self.field.cell)) };
    }
    pub inline fn inBounds(self: *const Map, cx: i64, cz: i64) bool {
        return cx >= 0 and cz >= 0 and cx < self.n and cz < self.n;
    }
    /// The index of an in-bounds cell (ParkMap.idx).
    pub inline fn index(self: *const Map, cx: i64, cz: i64) usize {
        return @intCast(cz * self.n + cx);
    }

    /// ParkMap.ground_y: the height of what people and vehicles stand on, a
    /// bridge deck or else the ground. Along a bridge the deck slopes from
    /// cell to cell and to the banks.
    pub fn groundY(self: *const Map, x: f64, z: f64) f64 {
        const cell = self.field.cell;
        const cx = toInt(@floor(x / cell));
        const cz = toInt(@floor(z / cell));
        if (!self.inBounds(cx, cz)) return self.heightAt(x, z);
        const i = self.index(cx, cz);
        const b = self.bridge[i];
        if (b == 0) return self.heightAt(x, z);
        // Offset from the middle of the cell along the bridge, -0.5..0.5 cells.
        const along_z = (b & BRIDGE_ALONG_Z) != 0;
        const f = if (along_z) z / cell - @as(f64, @floatFromInt(cz)) - 0.5 else x / cell - @as(f64, @floatFromInt(cx)) - 0.5;
        const way: i64 = if (f >= 0.0) 1 else -1;
        const sx: i64 = if (along_z) 0 else way;
        const sz: i64 = if (along_z) way else 0;
        const ox = cx + sx;
        const oz = cz + sz;
        const here: f64 = self.deck[i];
        if (self.inBounds(ox, oz)) {
            const o = self.index(ox, oz);
            if (self.bridge[o] != 0) {
                const there: f64 = self.deck[o];
                const road_here = (self.flags[i] & ROAD) != 0;
                if ((b & BRIDGE_OVER) != 0 and road_here != ((self.flags[o] & ROAD) != 0)) {
                    // Stairs meet the span at the span's height: the flight runs
                    // straight to the edge, and the span's end is a level landing.
                    return if (road_here) here else lerp(here, there, @abs(f) * 2.0);
                }
                // Halfway to the next cell's deck at the shared edge.
                return lerp(here, there, @abs(f));
            }
        }
        // The last cell meets the bank at the ground's height on the shared edge.
        var bx = x;
        var bz = z;
        if (sx != 0) {
            bx = (@as(f64, @floatFromInt(cx)) + 0.5 + 0.5 * @as(f64, @floatFromInt(sx))) * cell;
        } else {
            bz = (@as(f64, @floatFromInt(cz)) + 0.5 + 0.5 * @as(f64, @floatFromInt(sz))) * cell;
        }
        return lerp(here, @max(self.heightAt(bx, bz), self.water_level), @abs(f) * 2.0);
    }
    /// ParkMap.road_y: as `groundY`, but the road itself under a footbridge that crosses it.
    pub fn roadY(self: *const Map, x: f64, z: f64) f64 {
        const c = self.cellOf(x, z);
        if (self.inBounds(c.x, c.z) and (self.bridge[self.index(c.x, c.z)] & BRIDGE_OVER) != 0) return self.heightAt(x, z);
        return self.groundY(x, z);
    }
    /// ParkMap.cell_center: the middle of a cell, at the height of what stands there.
    pub fn cellCenter(self: *const Map, cx: i64, cz: i64) Point {
        const x = (@as(f64, @floatFromInt(cx)) + 0.5) * self.field.cell;
        const z = (@as(f64, @floatFromInt(cz)) + 0.5) * self.field.cell;
        return .{ .x = x, .y = self.groundY(x, z), .z = z };
    }

    /// Terrain.raycast: where a ray from `from` along `dir` (as the script's
    /// 32-bit vectors) meets the ground within `max_dist`, or null.
    pub fn raycast(self: *const Map, from: gd.Vector3, dir: gd.Vector3, max_dist: f64) ?gd.Vector3 {
        var t: f64 = 0.0;
        const fy: f64 = from.y;
        const dy: f64 = dir.y;
        if (dy < 0.0 and fy > MAX_H) t = (fy - MAX_H) / -dy;
        var prev = t;
        const step: f64 = 0.75;
        while (t < max_dist) {
            const p = along(from, dir, t);
            if (@as(f64, p.y) < self.heightAt(p.x, p.z)) {
                var lo = prev;
                var hi = t;
                for (0..12) |_| {
                    const mid = (lo + hi) * 0.5;
                    const q = along(from, dir, mid);
                    if (@as(f64, q.y) < self.heightAt(q.x, q.z)) {
                        hi = mid;
                    } else {
                        lo = mid;
                    }
                }
                return along(from, dir, hi);
            }
            if (dy >= 0.0 and @as(f64, p.y) > MAX_H) return null;
            prev = t;
            t += step;
        }
        return null;
    }
    /// `from + dir * t` as the script's Vector3 does it: in 32-bit floats.
    inline fn along(from: gd.Vector3, dir: gd.Vector3, t: f64) gd.Vector3 {
        const s: f32 = @floatCast(t);
        return .{ .x = from.x + dir.x * s, .y = from.y + dir.y * s, .z = from.z + dir.z * s };
    }

    // --- What lies on a cell -------------------------------------------------------

    /// The cell's bits (WATER, PATH, ROAD, TRACK, BUILT, BOLLARD, TRACK_MID,
    /// WALK), 0 off the map.
    pub inline fn flagsAt(self: *const Map, cx: i64, cz: i64) u8 {
        return if (self.inBounds(cx, cz)) self.flags[self.index(cx, cz)] else 0;
    }
    /// The cell's bridge code (kind and flags), 0 for none or off the map.
    pub inline fn bridgeAt(self: *const Map, cx: i64, cz: i64) u8 {
        return if (self.inBounds(cx, cz)) self.bridge[self.index(cx, cz)] else 0;
    }
    /// 0, TREE or TREE_GIANT.
    pub inline fn treeAt(self: *const Map, cx: i64, cz: i64) u8 {
        return if (self.inBounds(cx, cz)) self.tree[self.index(cx, cz)] else 0;
    }
    /// ParkMap.is_water.
    pub inline fn isWater(self: *const Map, cx: i64, cz: i64) bool {
        return (self.flagsAt(cx, cz) & WATER) != 0;
    }
    /// ParkMap.is_road.
    pub inline fn isRoad(self: *const Map, cx: i64, cz: i64) bool {
        return (self.flagsAt(cx, cz) & ROAD) != 0;
    }
    /// ParkMap.is_track.
    pub inline fn isTrack(self: *const Map, cx: i64, cz: i64) bool {
        return (self.flagsAt(cx, cz) & TRACK) != 0;
    }
    /// A path cell (the script's `path` array: bridges and bollards included).
    pub inline fn isPath(self: *const Map, cx: i64, cz: i64) bool {
        return (self.flagsAt(cx, cz) & PATH) != 0;
    }
    /// A building stands here (ParkMap.building_at is not null).
    pub inline fn isBuilt(self: *const Map, cx: i64, cz: i64) bool {
        return (self.flagsAt(cx, cz) & BUILT) != 0;
    }
    /// ParkMap.is_bridge.
    pub inline fn isBridge(self: *const Map, cx: i64, cz: i64) bool {
        return self.bridgeAt(cx, cz) != 0;
    }
    /// ParkMap.is_over: a cell of a footbridge over a road.
    pub inline fn isOver(self: *const Map, cx: i64, cz: i64) bool {
        return (self.bridgeAt(cx, cz) & BRIDGE_OVER) != 0;
    }
    /// ParkMap.has_bollard.
    pub inline fn hasBollard(self: *const Map, cx: i64, cz: i64) bool {
        return (self.flagsAt(cx, cz) & (BOLLARD | PATH)) == (BOLLARD | PATH);
    }
    /// ParkMap.is_giant.
    pub inline fn isGiant(self: *const Map, cx: i64, cz: i64) bool {
        return self.treeAt(cx, cz) == TREE_GIANT;
    }
    /// ParkMap.is_walkable: a dinosaur can stand here.
    pub inline fn isWalkable(self: *const Map, cx: i64, cz: i64) bool {
        return (self.flagsAt(cx, cz) & WALK) != 0;
    }
    /// ParkMap.is_staff_cell: a path cell staff on foot may use.
    pub inline fn isStaffCell(self: *const Map, cx: i64, cz: i64) bool {
        return self.inBounds(cx, cz) and self.staffAt(self.index(cx, cz));
    }
    /// ParkMap.is_visitor_cell: a path cell guests may use (no bollard).
    pub inline fn isVisitorCell(self: *const Map, cx: i64, cz: i64) bool {
        return self.inBounds(cx, cz) and self.visitorAt(self.index(cx, cz));
    }
    /// ParkMap.is_drivable: open land, or a road or track bridge.
    pub inline fn isDrivable(self: *const Map, cx: i64, cz: i64) bool {
        if (!self.inBounds(cx, cz)) return false;
        const i = self.index(cx, cz);
        return (self.flags[i] & WALK) != 0 or (self.bridge[i] & 3) >= BRIDGE_ROAD;
    }
    inline fn staffAt(self: *const Map, i: usize) bool {
        const f = self.flags[i];
        return (f & (PATH | BUILT)) == PATH and ((f & WATER) == 0 or (self.bridge[i] & 3) == BRIDGE_FOOT);
    }
    inline fn visitorAt(self: *const Map, i: usize) bool {
        return (self.flags[i] & BOLLARD) == 0 and self.staffAt(i);
    }

    /// ParkMap.nearest_walkable: the nearest cell a dinosaur (or a jeep) can
    /// stand on within `radius` rings of (cx, cz), or NO_CELL.
    pub fn nearestWalkable(self: *const Map, cx: i64, cz: i64, radius: i64) Cell {
        if (self.isWalkable(cx, cz)) return .{ .x = cx, .z = cz };
        var r: i64 = 1;
        while (r <= radius) : (r += 1) {
            var dz: i64 = -r;
            while (dz <= r) : (dz += 1) {
                var dx: i64 = -r;
                while (dx <= r) : (dx += 1) {
                    if (@max(@abs(dx), @abs(dz)) != r) continue;
                    if (self.isWalkable(cx + dx, cz + dz)) return .{ .x = cx + dx, .z = cz + dz };
                }
            }
        }
        return NO_CELL;
    }
    /// ParkMap.tree_fraction: the share of the land cells within `r` of (cx, cz) that hold a tree.
    pub fn treeFraction(self: *const Map, cx: i64, cz: i64, r: i64) f64 {
        var trees: i64 = 0;
        var land: i64 = 0;
        var z = @max(0, cz - r);
        while (z < @min(self.n, cz + r + 1)) : (z += 1) {
            var x = @max(0, cx - r);
            while (x < @min(self.n, cx + r + 1)) : (x += 1) {
                const i = self.index(x, z);
                if ((self.flags[i] & WATER) == 0) {
                    land += 1;
                    if (self.tree[i] != 0) trees += 1;
                }
            }
        }
        return @as(f64, @floatFromInt(trees)) / @max(1.0, @as(f64, @floatFromInt(land)));
    }
    /// The mean grade of the cell and eight others `step` cells around it,
    /// 1 for a slope of one in two or more.
    pub fn grade(self: *const Map, cx: i64, cz: i64, step: i64) f64 {
        var sum: f64 = 0;
        var count: f64 = 0;
        for ([_]i64{ -step, 0, step }) |dz| for ([_]i64{ -step, 0, step }) |dx| {
            if (!self.inBounds(cx + dx, cz + dz)) continue;
            sum += self.cellSlope(cx + dx, cz + dz);
            count += 1;
        };
        return @min(1, 2 * sum / (@max(1, count) * self.cellSize()));
    }
    /// ParkMap.giant_near: a giant tree stands within `r` cells of (cx, cz).
    pub fn giantNear(self: *const Map, cx: i64, cz: i64, r: i64) bool {
        var z = @max(0, cz - r);
        while (z < @min(self.n, cz + r + 1)) : (z += 1) {
            var x = @max(0, cx - r);
            while (x < @min(self.n, cx + r + 1)) : (x += 1) {
                if (self.tree[self.index(x, z)] == TREE_GIANT) return true;
            }
        }
        return false;
    }

    // --- Fences and steps ----------------------------------------------------------

    /// ParkMap.fence_between as a state: the fence on the edge two cells
    /// share, FENCE_NONE for none. As the script's, it reads the edge on the
    /// north or west side of the further cell whatever the two cells are, so
    /// ask it only about neighbors.
    pub inline fn fenceBetween(self: *const Map, ax: i64, az: i64, bx: i64, bz: i64) u8 {
        if (ax == bx) {
            const z = @max(az, bz);
            if (ax < 0 or ax >= self.n or z < 0 or z > self.n) return FENCE_NONE;
            return self.fence_h[@intCast(z * self.n + ax)];
        }
        const x = @max(ax, bx);
        if (az < 0 or az >= self.n or x < 0 or x > self.n) return FENCE_NONE;
        return self.fence_v[@intCast(az * (self.n + 1) + x)];
    }
    /// ParkMap.gate_between: a gate stands on the edge two neighboring cells
    /// share, a fence that vehicles (and the owner on foot) pass through and
    /// animals do not. One the player built, or where road or tour track runs
    /// on both sides of the fence (ParkMap.is_gate). False where no fence
    /// stands, so ask `fenceBetween` first.
    pub fn gateBetween(self: *const Map, ax: i64, az: i64, bx: i64, bz: i64) bool {
        if (!self.inBounds(ax, az) or !self.inBounds(bx, bz)) return false;
        if (ax == bx) {
            if (self.gate_h[@intCast(@max(az, bz) * self.n + ax)] != 0) return true;
        } else if (self.gate_v[@intCast(az * (self.n + 1) + @max(ax, bx))] != 0) return true;
        const both = self.flags[self.index(ax, az)] & self.flags[self.index(bx, bz)];
        return (both & (ROAD | TRACK)) != 0;
    }
    /// A vehicle may cross the edge between two neighboring cells: no fence
    /// stands on it, or a gate does (`gates`: a bus has none to use).
    pub inline fn vehicleOpen(self: *const Map, ax: i64, az: i64, bx: i64, bz: i64, gates: bool) bool {
        if (self.fenceBetween(ax, az, bx, bz) == FENCE_NONE) return true;
        return gates and self.gateBetween(ax, az, bx, bz);
    }
    /// `fenced` for a vehicle on the move (Drive): a straight step only
    /// through a gate (`gates`), a diagonal one past a corner whose four edges
    /// are all open to it, so across the middle of a run of gates, where no
    /// post stands, but never past a post. (A route keeps its diagonals clear
    /// of any fence: route.zig.)
    pub fn vehicleFenced(self: *const Map, ax: i64, az: i64, bx: i64, bz: i64, gates: bool) bool {
        const dx = @abs(bx - ax);
        const dz = @abs(bz - az);
        if (dx > 1 or dz > 1) return true;
        if (dx + dz == 1) return !self.vehicleOpen(ax, az, bx, bz, gates);
        return !(self.vehicleOpen(ax, az, bx, az, gates) and self.vehicleOpen(bx, az, bx, bz, gates) and self.vehicleOpen(ax, az, ax, bz, gates) and self.vehicleOpen(ax, bz, bx, bz, gates));
    }
    /// ParkMap.can_step_ortho.
    pub inline fn canStepOrtho(self: *const Map, ax: i64, az: i64, bx: i64, bz: i64) bool {
        return self.isWalkable(ax, az) and self.isWalkable(bx, bz) and self.fenceBetween(ax, az, bx, bz) == FENCE_NONE;
    }
    /// ParkMap.can_step: a dinosaur may step from a to the neighboring cell
    /// b. A diagonal needs both side routes open. Cells further apart are
    /// never one step.
    pub fn canStep(self: *const Map, ax: i64, az: i64, bx: i64, bz: i64) bool {
        if (@abs(ax - bx) > 1 or @abs(az - bz) > 1) return false;
        if (ax == bx or az == bz) return self.canStepOrtho(ax, az, bx, bz);
        return self.canStepOrtho(ax, az, bx, az) and self.canStepOrtho(bx, az, bx, bz) and self.canStepOrtho(ax, az, ax, bz) and self.canStepOrtho(ax, bz, bx, bz);
    }
    /// ParkMap.fenced: a fence stands between two cells, whatever the ground
    /// is. Always true for cells further apart than neighbors.
    pub fn fenced(self: *const Map, ax: i64, az: i64, bx: i64, bz: i64) bool {
        const dx = @abs(bx - ax);
        const dz = @abs(bz - az);
        if (dx > 1 or dz > 1) return true;
        if (dx + dz == 1) return self.fenceBetween(ax, az, bx, bz) != FENCE_NONE;
        return self.fenceBetween(ax, az, bx, az) != FENCE_NONE or self.fenceBetween(bx, az, bx, bz) != FENCE_NONE or self.fenceBetween(ax, az, ax, bz) != FENCE_NONE or self.fenceBetween(ax, bz, bx, bz) != FENCE_NONE;
    }
    /// Water an animal with reach `w` can be in (Matt, 2026-12-19: animals
    /// route through water they can wade, and swimmers through any): water
    /// with nothing built on it and no bridge over it, no deeper than it
    /// wades unless it swims. Depth is the water level less the cell's
    /// middle height, as the wading errand measures it.
    pub inline fn wetOpen(self: *const Map, w: Wet, i: usize) bool {
        if ((self.flags[i] & (WATER | BUILT | WALK)) != WATER or self.bridge[i] != 0) return false;
        if (w.swims) return true;
        const n: usize = @intCast(self.n);
        return self.levelAt(@intCast(i % n), @intCast(i / n)) - self.cellHeight(@intCast(i % n), @intCast(i / n)) <= w.wade;
    }
    /// A cell an animal with reach `w` can stand in: dry walkable ground
    /// (of its region `w.region` only, while it can cross water) or water it
    /// can wade or swim (`wetOpen`). Water joins no two regions.
    pub inline fn wetCell(self: *const Map, w: Wet, cx: i64, cz: i64) bool {
        if (!self.inBounds(cx, cz)) return false;
        const i = self.index(cx, cz);
        if ((self.flags[i] & WALK) != 0) return !w.any() or w.region < 0 or self.regions_dirty or self.region[i] == w.region;
        return w.any() and self.wetOpen(w, i);
    }
    /// `canStep` for an animal with reach `w`: the same rule, with the water
    /// it can enter counted as open. With no reach it is `canStep`.
    pub fn wetCanStep(self: *const Map, w: Wet, ax: i64, az: i64, bx: i64, bz: i64) bool {
        if (!w.any()) return self.canStep(ax, az, bx, bz);
        if (@abs(ax - bx) > 1 or @abs(az - bz) > 1) return false;
        if (ax == bx or az == bz) return self.wetCell(w, ax, az) and self.wetCell(w, bx, bz) and self.fenceBetween(ax, az, bx, bz) == FENCE_NONE;
        return self.wetCanStep(w, ax, az, bx, az) and self.wetCanStep(w, bx, az, bx, bz) and self.wetCanStep(w, ax, az, ax, bz) and self.wetCanStep(w, ax, bz, bx, bz);
    }
    /// `mayStep` for an animal with reach `w`. With no reach it is `mayStep`.
    pub fn wetStep(self: *const Map, w: Wet, ax: i64, az: i64, bx: i64, bz: i64) bool {
        if (!w.any()) return self.mayStep(ax, az, bx, bz);
        if (ax == bx and az == bz) return true;
        if (!self.inBounds(bx, bz)) return false;
        if (self.wetCell(w, ax, az)) return self.wetCanStep(w, ax, az, bx, bz);
        return !self.fenced(ax, az, bx, bz);
    }
    /// ParkMap.may_step: an animal on ground that has become unwalkable
    /// may leave it. A recovery step must stay on the map and clear fences.
    pub fn mayStep(self: *const Map, ax: i64, az: i64, bx: i64, bz: i64) bool {
        if (ax == bx and az == bz) return true;
        if (!self.inBounds(bx, bz)) return false;
        if (self.isWalkable(ax, az)) return self.canStep(ax, az, bx, bz);
        return !self.fenced(ax, az, bx, bz);
    }
    // --- Bodies against fences (collision) ------------------------------------------

    /// The gate on an edge stands open now (`Gates.is_open`): the script says
    /// so as it opens and as it shuts. `dir` 0 an edge of `fence_h`, 1 of `fence_v`.
    pub fn setGateOpen(self: *Map, dir: i64, at: i64, open: bool) void {
        const g = if (dir == 0) self.open_h else self.open_v;
        if (at < 0 or at >= @as(i64, @intCast(g.len))) return;
        g[@intCast(at)] = @intFromBool(open);
    }

    /// Whether the fence on an edge holds a body (`mode`, `BODY_...`).
    inline fn holds(self: *const Map, dir: u32, x: i64, z: i64, mode: u64) bool {
        const fm = mode & BODY_FENCES;
        if (fm == BODY_ALL) return true;
        if (fm == BODY_FENCES) return false; // both bits set checks only the building outlines
        const gate = if (dir == 0) self.gateBetween(x, z - 1, x, z) else self.gateBetween(x - 1, z, x, z);
        if (!gate) return true;
        if (fm == BODY_GATES) return false;
        const at: usize = @intCast(if (dir == 0) z * self.n + x else z * (self.n + 1) + x);
        return (if (dir == 0) self.open_h[at] else self.open_v[at]) == 0;
    }

    /// Whether cell (x, z) has a building that holds a body with walls
    /// (`mode` has `BODY_WALLS`): not off the map, not in the open box.
    inline fn walled(self: *const Map, x: i64, z: i64, mode: u64) bool {
        if (!self.inBounds(x, z) or (self.flags[self.index(x, z)] & BUILT) == 0) return false;
        const ox0: i64 = @intCast((mode >> 8) & 0xfff);
        const oz0: i64 = @intCast((mode >> 20) & 0xfff);
        const ox1: i64 = @intCast((mode >> 32) & 0xfff);
        const oz1: i64 = @intCast((mode >> 44) & 0xfff);
        return !(x >= ox0 and x < ox1 and z >= oz0 and z < oz1);
    }

    fn indexObstacles(self: *Map, n: usize) void {
        if (n > self.obstacles.len * 8) return;
        @memset(&self.obstacles, 0);
        for (0..n) |z| {
            const row = &self.obstacles[z / 8];
            for (0..n) |x| {
                const i = z * n + x;
                // Store north and west edges with their cell. Clamp the
                // two outermost lines to the final cell like gatherFences.
                if (self.flags[i] & BUILT != 0 or self.fence_h[i] != FENCE_NONE or self.fence_v[i + z] != FENCE_NONE or
                    (z == n - 1 and self.fence_h[i + n] != FENCE_NONE) or (x == n - 1 and self.fence_v[i + z + 1] != FENCE_NONE))
                    row.* |= @as(u64, 1) << @intCast(x / 8);
            }
        }
    }

    inline fn mayHit(self: *const Map, x0: i64, z0: i64, x1: i64, z1: i64) bool {
        // toInt maps unrepresentable coordinates to minInt. Let the
        // original scan handle any inverted range after clipping.
        if (self.regions_dirty or self.n > self.obstacles.len * 8 or x0 > x1 or z0 > z1) return true;
        const all = ~@as(u64, 0);
        const mask = (all << @intCast(x0 >> 3)) & (all >> @intCast(63 - (x1 >> 3)));
        for (self.obstacles[@intCast(z0 >> 3)..@intCast((z1 >> 3) + 1)]) |row| {
            if (row & mask != 0) return true;
        }
        return false;
    }

    /// Every fence section that could touch a body of `reach` (meters from
    /// its middle) anywhere between (x0, z0) and (x1, z1): the broad phase.
    /// With `BODY_WALLS` the outlines of the buildings there too.
    pub fn gatherFences(self: *const Map, x0: f64, z0: f64, x1: f64, z1: f64, reach: f64, mode: u64, out: *Fences) void {
        out.n = 0;
        out.full = false;
        if (self.n <= 0) return;
        const c = self.field.cell;
        const r = reach + FENCE_HALF_HIGH;
        const lx = @min(x0, x1) - r;
        const hx = @max(x0, x1) + r;
        const lz = @min(z0, z1) - r;
        const hz = @max(z0, z1) + r;
        if (!(lx < hx and lz < hz) or hx < 0.0 or hz < 0.0) return;
        const n = self.n;
        const cx0 = std.math.clamp(toInt(@floor(lx / c)), 0, n - 1);
        const cx1 = std.math.clamp(toInt(@floor(hx / c)), 0, n - 1);
        const cz0 = std.math.clamp(toInt(@floor(lz / c)), 0, n - 1);
        const cz1 = std.math.clamp(toInt(@floor(hz / c)), 0, n - 1);
        if (!self.mayHit(cx0, cz0, cx1, cz1)) return;
        // Lines of `fence_h` (z = k * c) across cells cx0..cx1, and of `fence_v`.
        const kz0 = std.math.clamp(toInt(@ceil(lz / c)), 0, n);
        const kz1 = std.math.clamp(toInt(@floor(hz / c)), 0, n);
        const kx0 = std.math.clamp(toInt(@ceil(lx / c)), 0, n);
        const kx1 = std.math.clamp(toInt(@floor(hx / c)), 0, n);
        var k = kz0;
        while (k <= kz1) : (k += 1) {
            var x = cx0;
            while (x <= cx1) : (x += 1) {
                const f = self.fence_h[@intCast(k * n + x)];
                if (f == FENCE_NONE or !self.holds(0, x, k, mode)) continue;
                if (out.n == BODY_SEGS) {
                    out.full = true;
                    return;
                }
                out.edges[out.n] = @intCast(x | k << 12 | @as(i64, @intFromBool(f == FENCE_HIGH)) << 25);
                out.n += 1;
            }
        }
        k = kx0;
        while (k <= kx1) : (k += 1) {
            var z = cz0;
            while (z <= cz1) : (z += 1) {
                const f = self.fence_v[@intCast(z * (n + 1) + k)];
                if (f == FENCE_NONE or !self.holds(1, k, z, mode)) continue;
                if (out.n == BODY_SEGS) {
                    out.full = true;
                    return;
                }
                out.edges[out.n] = @intCast(k | z << 12 | 1 << 24 | @as(i64, @intFromBool(f == FENCE_HIGH)) << 25);
                out.n += 1;
            }
        }
        if (mode & BODY_WALLS == 0) return;
        // Each side of a building's cell that has no building beyond it.
        var z = cz0;
        while (z <= cz1) : (z += 1) {
            var x = cx0;
            while (x <= cx1) : (x += 1) {
                if (!self.walled(x, z, mode)) continue;
                const sides = [4][3]i64{
                    .{ x, z, 0 }, // north: fence_h line z
                    .{ x, z + 1, 0 }, // south
                    .{ x, z, 1 }, // west: fence_v line x
                    .{ x + 1, z, 1 }, // east
                };
                const beyond = [4][2]i64{ .{ x, z - 1 }, .{ x, z + 1 }, .{ x - 1, z }, .{ x + 1, z } };
                for (sides, beyond) |e, b| {
                    if (self.walled(b[0], b[1], mode)) continue;
                    if (out.n == BODY_SEGS) {
                        out.full = true;
                        return;
                    }
                    out.edges[out.n] = @intCast(e[0] | e[1] << 12 | e[2] << 24 | 1 << 26);
                    out.n += 1;
                }
            }
        }
    }

    /// The narrow phase: how far the deepest of `fences` reaches into a body
    /// at (x, z) facing (fx, fz) (a unit vector) made of `shapes`, meters; 0
    /// or less when it is clear of them all. A fence is a line along its
    /// cell edge with its thickness (`FENCE_HALF_...`) added to each shape's round.
    pub fn depthAmong(self: *const Map, fences: *const Fences, x: f64, z: f64, fx: f64, fz: f64, shapes: []const Shape) f64 {
        return self.weigh(fences, x, z, fx, fz, shapes, 0.0, false);
    }

    /// The fence sections of `fences` near a body at (x, z) facing (fx, fz),
    /// in its frame, into `out`: those whose middle lies within `near` along
    /// both axes.
    fn segsNear(self: *const Map, fences: *const Fences, x: f64, z: f64, fx: f64, fz: f64, near: f64, out: []Seg) usize {
        const c = self.field.cell;
        var n: usize = 0;
        for (fences.edges[0..fences.n]) |e| {
            const ex: f64 = @floatFromInt(e & 0xfff);
            const ez: f64 = @floatFromInt((e >> 12) & 0xfff);
            const along_z = (e >> 24) & 1 != 0;
            const ax = ex * c;
            const az = ez * c;
            const bx = if (along_z) ax else ax + c;
            const bz = if (along_z) az + c else az;
            // Its middle further than any part of the body can reach: skip.
            const mx = (ax + bx) * 0.5 - x;
            const mz = (az + bz) * 0.5 - z;
            if (@abs(mx) > near or @abs(mz) > near) continue;
            out[n] = .{
                .au = (ax - x) * fx + (az - z) * fz,
                .av = (ax - x) * fz - (az - z) * fx,
                .bu = (bx - x) * fx + (bz - z) * fz,
                .bv = (bx - x) * fz - (bz - z) * fx,
                .th = if ((e >> 26) & 1 != 0) WALL_HALF else if ((e >> 25) & 1 != 0) FENCE_HALF_HIGH else FENCE_HALF_BASIC,
            };
            n += 1;
        }
        return n;
    }

    /// `depthAmong` (the deepest fence, `sum` false) or `contactAmong` (the
    /// fences within `margin` added up, `sum` true), each shape at its angle.
    fn weigh(self: *const Map, fences: *const Fences, x: f64, z: f64, fx: f64, fz: f64, shapes: []const Shape, margin: f64, sum: bool) f64 {
        if (fences.full) return if (sum) 0.0 else std.math.inf(f64);
        var reach: f64 = 0.0;
        for (shapes) |s| reach = @max(reach, s.reach());
        var buf: [BODY_SEGS]Seg = undefined;
        const n = self.segsNear(fences, x, z, fx, fz, reach + margin + FENCE_HALF_HIGH + self.field.cell, &buf);
        const segs = buf[0..n];
        var total: f64 = if (sum) 0.0 else -std.math.inf(f64);
        if (n == 0) return total;
        for (shapes) |s| {
            const d = shapeDepth(segs, s, s.angle, margin, sum);
            if (sum) total += d else total = @max(total, d);
        }
        return total;
    }

    /// The angle, radians, shape `which` of a body at (x, z) facing `heading`
    /// is drawn at (a neck, a tail): from its angle in `shapes` (clear of
    /// the fences, as `bodyStep` keeps it) as far toward `want` (where the
    /// drawing would put it) as stays clear all the way, in steps of a
    /// fifth of BEND_STEP.
    pub fn bodyBend(self: *const Map, x: f64, z: f64, heading: f64, shapes: []const Shape, which: usize, want: f64, mode: u64) f64 {
        if (which >= shapes.len) return want;
        const s = shapes[which];
        var fences: Fences = .{};
        self.gatherFences(x, z, x, z, s.reach(), mode, &fences);
        if (fences.n == 0) return want;
        if (fences.full) return s.angle;
        var buf: [BODY_SEGS]Seg = undefined;
        const n = self.segsNear(&fences, x, z, @sin(heading), @cos(heading), s.reach() + FENCE_HALF_HIGH + self.field.cell, &buf);
        const segs = buf[0..n];
        if (n == 0) return want;
        const step = BEND_STEP / 5.0;
        const span = want - s.angle;
        const steps: usize = @intFromFloat(@min(64.0, @ceil(@abs(span) / step)));
        var at = s.angle;
        var k: usize = 1;
        while (k <= steps) : (k += 1) {
            const a = s.angle + span * @as(f64, @floatFromInt(k)) / @as(f64, @floatFromInt(steps));
            if (shapeDepth(segs, s, a, 0.0, false) > 0.0) break;
            at = a;
        }
        return at;
    }

    /// Whether a body could stand at (x, z) facing `heading` clear of the
    /// fences, its rigid shapes as they are and each neck and tail at some
    /// angle within its `most`, in BEND_STEPs (where an animal can come out
    /// of the water: WaterHabitat._lands).
    pub fn bodyFits(self: *const Map, x: f64, z: f64, heading: f64, shapes: []const Shape, mode: u64) bool {
        var reach: f64 = 0.0;
        for (shapes) |s| reach = @max(reach, s.reach());
        var fences: Fences = .{};
        self.gatherFences(x, z, x, z, reach, mode, &fences);
        return self.fitAmong(&fences, x, z, heading, shapes, null);
    }

    /// As bodyFits, on a gathered set. A walker planning a turn also
    /// needs the joint angles that fit, preferably the smallest bends.
    pub fn fitAmong(self: *const Map, fences: *const Fences, x: f64, z: f64, heading: f64, shapes: []const Shape, angles: ?[]f64) bool {
        if (fences.full) return false;
        if (fences.n == 0 and angles == null) return true;
        var reach: f64 = 0;
        for (shapes) |s| reach = @max(reach, s.reach());
        var buf: [BODY_SEGS]Seg = undefined;
        const n = self.segsNear(fences, x, z, @sin(heading), @cos(heading), reach + FENCE_HALF_HIGH + self.field.cell, &buf);
        const segs = buf[0..n];
        for (shapes, 0..) |s, i| {
            if (angles) |out| out[i] = s.angle;
            if (shapeDepth(segs, s, s.angle, 0.0, false) <= 0.0) continue;
            if (s.most <= 0.0) return false;
            var best = std.math.inf(f64);
            var a: f64 = -s.most;
            while (a <= s.most + 1.0e-9) : (a += BEND_STEP) {
                if (@abs(a) < @abs(best) and shapeDepth(segs, s, a, 0.0, false) <= 0.0) {
                    best = a;
                    if (angles == null) break;
                }
            }
            if (!std.math.isFinite(best)) return false;
            if (angles) |out| out[i] = best;
        }
        return true;
    }

    /// How far the fences reach into a body standing at (x, z) facing
    /// `heading` (radians, 0 along +z), meters: 0 when it is clear of them.
    pub fn bodyFence(self: *const Map, x: f64, z: f64, heading: f64, shapes: []const Shape, mode: u64) f64 {
        var reach: f64 = 0.0;
        for (shapes) |s| reach = @max(reach, s.reach());
        var fences: Fences = .{};
        self.gatherFences(x, z, x, z, reach, mode, &fences);
        if (fences.n == 0 and !fences.full) return 0.0;
        return @max(0.0, self.depthAmong(&fences, x, z, @sin(heading), @cos(heading), shapes));
    }

    pub const Pose = struct { x: f64, z: f64, heading: f64 };
    pub const Placement = union(enum) {
        walk: i32, // Stay on walkable ground in this region.
        drive: []const gd.Vector2, // Positions cleared by Drive, in ring order.
    };

    /// The first clear pose on the nearest half-meter ring. A walker favors
    /// backing up, then turning. A driver favors its heading, then position.
    pub fn nearestPose(self: *Map, start: Pose, shapes: []const Shape, mode: u64, distance: f64, headings: []const f64, ground: Placement) ?Pose {
        var reach: f64 = 0.0;
        for (shapes) |s| reach = @max(reach, s.reach());
        var fences: Fences = .{};
        self.gatherFences(start.x - distance, start.z - distance, start.x + distance, start.z + distance, reach, mode, &fences);
        var index_in_drive: usize = 0;
        var radius: f64 = 0;
        while (radius <= distance) : (radius += 0.5) {
            const ways: usize = if (radius == 0) 1 else if (ground == .walk) 16 else 12;
            var best: ?Pose = null;
            var limit = headings.len;
            for (0..ways) |i| {
                var x: f64 = undefined;
                var z: f64 = undefined;
                switch (ground) {
                    .walk => |region| {
                        // Straight back, then alternately farther to either side.
                        const n: f64 = @floatFromInt((i + 1) / 2);
                        const off = if (i % 2 == 1) n else -n;
                        const angle = start.heading + std.math.pi + off * (std.math.pi / 8.0);
                        x = start.x + @sin(angle) * radius;
                        z = start.z + @cos(angle) * radius;
                        const c = self.cellOf(x, z);
                        if (!self.inBounds(c.x, c.z) or !self.isWalkable(c.x, c.z) or self.regionOf(c.x, c.z) != region) continue;
                    },
                    .drive => |points| {
                        if (index_in_drive >= points.len) return null;
                        const p = points[index_in_drive];
                        index_in_drive += 1;
                        if (!std.math.isFinite(p.x)) continue;
                        x = p.x;
                        z = p.y;
                    },
                }
                // A later point can only win with a more preferred heading.
                for (headings[0..limit], 0..) |h, j| {
                    const depth = if (ground == .drive and fences.full)
                        self.bodyFence(x, z, h, shapes, mode)
                    else
                        self.depthAmong(&fences, x, z, @sin(h), @cos(h), shapes);
                    if (depth > 0) continue;
                    best = .{ .x = x, .z = z, .heading = h };
                    if (ground == .walk or j == 0) return best;
                    limit = j;
                    break;
                }
            }
            if (best != null) return best;
        }
        return null;
    }

    /// A body moving from (x0, z0) facing h0 to (x1, z1) facing h1 in a
    /// straight line, turning evenly: the share of the way (0 to 1) it can
    /// go before a fence reaches further into it than one did where it set
    /// out (so a body caught over a fence, by an old save or a fence put up
    /// across it, may still back off). Every pose between is weighed, close
    /// enough that no point of the body moves `BODY_STEP` between two
    /// (swept, not only the ends: a turning nose or a bus's corner cannot
    /// pass a fence between them). 1: the whole way is clear.
    pub fn bodySweep(self: *const Map, x0: f64, z0: f64, h0: f64, x1: f64, z1: f64, h1: f64, shapes: []const Shape, mode: u64) f64 {
        var reach: f64 = 0.0;
        for (shapes) |s| reach = @max(reach, s.reach());
        var fences: Fences = .{};
        self.gatherFences(x0, z0, x1, z1, reach, mode, &fences);
        return self.sweepAmong(&fences, x0, z0, h0, x1, z1, h1, shapes, null);
    }
    /// `bodySweep` among fences already gathered for the whole move, each
    /// shape turning evenly at its joint from its angle to `to` (one an
    /// entry; null: they keep their angles).
    pub fn sweepAmong(self: *const Map, fences: *const Fences, x0: f64, z0: f64, h0: f64, x1: f64, z1: f64, h1: f64, shapes: []const Shape, to: ?[]const f64) f64 {
        // A truncated set cannot certify a sweep. Its depth is infinite,
        // so comparing it with the starting depth would admit every move.
        if (fences.full or shapes.len > BODY_SHAPES) return 0.0;
        if (fences.n == 0) return 1.0;
        var reach: f64 = 0.0;
        var swing: f64 = 0.0;
        for (shapes, 0..) |s, i| {
            reach = @max(reach, s.reach());
            if (to) |a| swing = @max(swing, @abs(a[i] - s.angle) * s.length());
        }
        const turn = wrapPi(h1 - h0);
        const limit = @max(0.0, self.depthAmong(fences, x0, z0, @sin(h0), @cos(h0), shapes)) + 1.0e-6;
        const dx = x1 - x0;
        const dz = z1 - z0;
        const move = @sqrt(dx * dx + dz * dz) + reach * @abs(turn) + swing;
        const steps: usize = @intFromFloat(@min(4096.0, @max(1.0, @ceil(move / BODY_STEP))));
        var at: [BODY_SHAPES]Shape = undefined;
        @memcpy(at[0..shapes.len], shapes);
        var ok: f64 = 0.0;
        var k: usize = 1;
        while (k <= steps) : (k += 1) {
            const t = @as(f64, @floatFromInt(k)) / @as(f64, @floatFromInt(steps));
            const h = h0 + turn * t;
            if (to) |a| {
                for (shapes, 0..) |s, i| at[i].angle = s.angle + (a[i] - s.angle) * t;
            }
            if (self.depthAmong(fences, x0 + dx * t, z0 + dz * t, @sin(h), @cos(h), at[0..shapes.len]) > limit) return ok;
            ok = t;
        }
        return 1.0;
    }

    /// A body's move from (x0, z0) facing h0 toward (x1, z1) facing h1,
    /// among `fences`: the share of it (0 to 1) its rigid shapes can make
    /// (`sweepAmong`), with each neck and tail turning at its joint as it
    /// goes to make room (by up to two BEND_STEPs, the way it already bends
    /// first, never past its `most`) or, with room, easing back toward
    /// straight (BEND_EASE). Each bending shape takes the first of those
    /// that lets it go as far as the rest, or else the one that goes
    /// furthest; the move is then as far as the least of them, and the
    /// angles in `shapes` are left where that share of the move puts them.
    pub fn bodyStep(self: *const Map, fences: *const Fences, x0: f64, z0: f64, h0: f64, x1: f64, z1: f64, h1: f64, shapes: []Shape) f64 {
        if (shapes.len > BODY_SHAPES) return 0.0;
        const dx = x1 - x0;
        const dz = z1 - z0;
        const turn = wrapPi(h1 - h0);
        const moved = @sqrt(dx * dx + dz * dz);
        const open = fences.n == 0 and !fences.full;
        var rigid: [BODY_SHAPES]Shape = undefined;
        var nr: usize = 0;
        for (shapes) |s| {
            if (s.most > 0.0) continue;
            rigid[nr] = s;
            nr += 1;
        }
        var f: f64 = if (open or nr == 0) 1.0 else self.sweepAmong(fences, x0, z0, h0, x1, z1, h1, rigid[0..nr], null);
        var change: [BODY_SHAPES]f64 = @splat(0.0);
        for (shapes, 0..) |s, i| {
            if (s.most <= 0.0) continue;
            const ease = @min(@abs(s.angle), BEND_EASE * (moved + @abs(turn) * s.reach()));
            const way: f64 = if (s.angle < 0.0) -1.0 else 1.0;
            const tries = [_]f64{ -way * ease, 0.0, way * BEND_STEP, -way * BEND_STEP, way * 2.0 * BEND_STEP, -way * 2.0 * BEND_STEP };
            var best: f64 = -1.0;
            var pick: f64 = 0.0;
            for (tries, 0..) |by, k| {
                if (k == 1 and ease == 0.0) continue; // the same as the first
                const a = std.math.clamp(s.angle + by, -s.most, s.most);
                if (k > 1 and a == s.angle) continue;
                const one = [1]f64{a};
                const g = if (open) 1.0 else self.sweepAmong(fences, x0, z0, h0, x1, z1, h1, shapes[i .. i + 1], &one);
                if (g > best + 1.0e-9) {
                    best = g;
                    pick = a - s.angle;
                }
                if (g >= f) break;
            }
            f = @min(f, best);
            change[i] = pick;
        }
        // Each part swept at its own sample times. If a joint shortens
        // the move, the new endpoint can fall between two samples of the
        // trunk (or the other joint). Check the combined shortened pose.
        if (f > 0.0 and f < 1.0 and shapes.len > 1 and nr < shapes.len) {
            var bends: [BODY_SHAPES]f64 = undefined;
            for (shapes, 0..) |s, i| bends[i] = s.angle + change[i] * f;
            f *= self.sweepAmong(fences, x0, z0, h0, x0 + dx * f, z0 + dz * f, h0 + turn * f, shapes, &bends);
        }
        for (shapes, 0..) |*s, i| s.angle += change[i] * f;
        return f;
    }

    /// ParkMap._deck_open: a step between cells i and j (along z or along x)
    /// as far as decks go. A bridge is entered and left only at its ends.
    inline fn deckOpen(self: *const Map, i: usize, j: usize, step_z: bool) bool {
        const bi = self.bridge[i];
        const bj = self.bridge[j];
        if (bi == 0 and bj == 0) return true;
        if (bi != 0 and ((bi & BRIDGE_ALONG_Z) != 0) != step_z) return false;
        return bj == 0 or ((bj & BRIDGE_ALONG_Z) != 0) == step_z;
    }

    // --- The path graphs ---------------------------------------------------------------

    /// ParkMap.rebuild_all's points, cell by cell in its order: a path cell
    /// is a point of the staff's graph and (with no bollard) of the guests'.
    /// Rows `from` to `to` (not `to` itself). `sink` makes the engine's calls
    /// (map_kernel.zig), or counts them (a test). Dinosaurs and vehicles have
    /// no graph: their routes are searched on the map itself (route.zig).
    pub fn graphPoints(self: *const Map, sink: anytype, from: usize, to: usize) void {
        const n: usize = @intCast(self.n);
        for (from..@min(to, n)) |z| {
            for (0..n) |x| {
                const i = z * n + x;
                if (self.visitorAt(i)) sink.visitorPoint(i, x, z);
                if (self.staffAt(i)) sink.staffPoint(i, x, z);
            }
        }
    }
    /// ParkMap.rebuild_all's links for the cells of rows `from` to `to` (not
    /// `to` itself), in its order: the steps of staff and of guests along
    /// paths, which enter and leave a bridge only at its ends.
    pub fn graphLinks(self: *const Map, sink: anytype, from: usize, to: usize) void {
        const n: usize = @intCast(self.n);
        const n1 = n + 1;
        for (from..@min(to, n)) |z| {
            for (0..n) |x| {
                const i = z * n + x;
                if (!self.staffAt(i)) continue;
                if (x < n - 1 and self.staffAt(i + 1) and self.fence_v[z * n1 + x + 1] == FENCE_NONE and self.deckOpen(i, i + 1, false)) {
                    sink.staffLink(i, i + 1);
                    if (self.visitorAt(i) and self.visitorAt(i + 1)) sink.visitorLink(i, i + 1);
                }
                if (z < n - 1 and self.staffAt(i + n) and self.fence_h[(z + 1) * n + x] == FENCE_NONE and self.deckOpen(i, i + n, true)) {
                    sink.staffLink(i, i + n);
                    if (self.visitorAt(i) and self.visitorAt(i + n)) sink.visitorLink(i, i + n);
                }
            }
        }
    }
    /// A dinosaur may step from cell (x, z) to the one east of it.
    pub inline fn openEast(self: *const Map, x: usize, z: usize) bool {
        const n: usize = @intCast(self.n);
        if (x + 1 >= n or z >= n) return false;
        const i = z * n + x;
        return (self.flags[i] & self.flags[i + 1] & WALK) != 0 and self.fence_v[z * (n + 1) + x + 1] == FENCE_NONE;
    }
    /// And to the one south of it.
    pub inline fn openSouth(self: *const Map, x: usize, z: usize) bool {
        const n: usize = @intCast(self.n);
        if (z + 1 >= n or x >= n) return false;
        const i = z * n + x;
        return (self.flags[i] & self.flags[i + n] & WALK) != 0 and self.fence_h[(z + 1) * n + x] == FENCE_NONE;
    }

    // --- Sight -------------------------------------------------------------------------

    /// ParkMap.sight: how well `target` can be seen from `eye` (world
    /// points, as the script's 32-bit vectors), 0..1. Every cell of trees the
    /// line passes under the treetops dims it, and ground higher than the line
    /// hides it. Walked every time: nothing is remembered, so it only reads.
    pub fn sight(self: *const Map, eye: gd.Vector3, target: gd.Vector3) f64 {
        if (self.n <= 0) return 1.0;
        const cell = self.field.cell;
        const top = self.n - 1;
        const ax: i64 = @max(0, @min(top, toInt(@as(f64, eye.x) / cell)));
        const az: i64 = @max(0, @min(top, toInt(@as(f64, eye.z) / cell)));
        const bx: i64 = @max(0, @min(top, toInt(@as(f64, target.x) / cell)));
        const bz: i64 = @max(0, @min(top, toInt(@as(f64, target.z) / cell)));
        const steps: i64 = @intCast(@max(@abs(bx - ax), @abs(bz - az)));
        if (steps < 2) return 1.0;
        var s: f64 = 1.0;
        const inv = 1.0 / @as(f64, @floatFromInt(steps));
        const ey: f64 = eye.y;
        const ty: f64 = target.y;
        const ddx: f64 = @floatFromInt(bx - ax);
        const ddz: f64 = @floatFromInt(bz - az);
        var i: i64 = 1;
        while (i < steps) : (i += 1) {
            const t = @as(f64, @floatFromInt(i)) * inv;
            const cx = ax + @as(i64, @intFromFloat(@round(ddx * t)));
            const cz = az + @as(i64, @intFromFloat(@round(ddz * t)));
            const line_y = lerp(ey, ty, t);
            const ground = self.cornerHeight(cx, cz);
            if (ground > line_y + 0.4) return 0.0;
            const tr = self.tree[self.index(cx, cz)];
            // A giant's trunk is bare: only its crown, high up, is in the way.
            if (tr != 0 and (if (tr == TREE) line_y < ground + SIGHT_TREE_TOP else (line_y > ground + GIANT_CROWN - 1.0 and line_y < ground + GIANT_TOP))) {
                s *= SIGHT_TREE;
                if (s < SIGHT_MIN) return 0.0;
            }
        }
        return s;
    }

    // --- Regions -----------------------------------------------------------------------

    /// Does what is pending (the regions' flood), so that what follows only
    /// reads: call once on the calling thread before a job that asks about regions.
    pub fn settle(self: *Map) void {
        if (self.regions_dirty) self.flood();
    }
    /// ParkMap.region_of: the region of a cell, -1 off the map or where nothing can stand.
    pub inline fn regionOf(self: *Map, cx: i64, cz: i64) i32 {
        if (!self.inBounds(cx, cz)) return -1;
        if (self.regions_dirty) self.flood();
        return self.region[self.index(cx, cz)];
    }
    /// `regionOf` after `settle()`: only reads.
    pub inline fn regionAt(self: *const Map, cx: i64, cz: i64) i32 {
        return if (self.inBounds(cx, cz)) self.region[self.index(cx, cz)] else -1;
    }
    /// How many regions there are (ids run from 0).
    pub inline fn regionCount(self: *Map) usize {
        self.settle();
        return self.infos.len;
    }
    /// Region `r`, or null if there is none.
    pub fn regionInfo(self: *Map, r: i64) ?Region {
        self.settle();
        if (r < 0 or r >= @as(i64, @intCast(self.infos.len))) return null;
        const f = self.infos.buf[@intCast(r)];
        return .{
            .cells = self.cells_flat[f.cells_at .. f.cells_at + f.cells_len],
            .shore = self.shore_flat.buf[f.shore_at .. f.shore_at + f.shore_len],
            .fresh = self.fresh_flat.buf[f.fresh_at .. f.fresh_at + f.fresh_len],
            .public = f.public,
            .weak = f.weak,
        };
    }
    /// ParkMap.region_largest: the open land outside the enclosures, -1 with no land.
    pub inline fn regionLargest(self: *Map) i32 {
        self.settle();
        return self.largest;
    }
    /// ParkMap.is_exhibit: fenced off from the open land, and guests cannot walk in.
    pub fn isExhibit(self: *Map, r: i64) bool {
        const info = self.regionInfo(r) orelse return false;
        return r != self.largest and !info.public;
    }
    /// ParkMap.is_sea: water joined to the map's edge.
    pub inline fn isSea(self: *Map, cx: i64, cz: i64) bool {
        if (!self.inBounds(cx, cz)) return false;
        self.settle();
        return self.sea[self.index(cx, cz)] != 0;
    }
    /// The level of the water in or nearest to a cell: the sea's at the sea
    /// and beside it, the lakes' elsewhere.
    pub inline fn levelAt(self: *const Map, cx: i64, cz: i64) f64 {
        if (!self.lowered()) return self.water_level;
        return if (self.bySea(cx, cz)) self.water_level else self.water_level - self.lake_drop - self.drunk(cx, cz);
    }
    /// Whether any lake stands below its full shore.
    pub inline fn lowered(self: *const Map) bool {
        return self.lake_drop != 0 or self.lake_drunk;
    }
    /// How far animals have drunk a cell's lake below the others, meters.
    fn drunk(self: *const Map, cx: i64, cz: i64) f64 {
        const l = self.lakeAt(cx, cz) orelse return 0;
        return l.extra();
    }
    /// The lake at a cell or beside it.
    pub inline fn lakeAt(self: *const Map, cx: i64, cz: i64) ?*Lake {
        if (self.lake.len == 0 or !self.inBounds(cx, cz)) return null;
        const id = self.lake[self.index(cx, cz)];
        return if (id == 0) null else &self.lakes[id - 1];
    }
    /// `levelAt` the cell a point is in.
    pub inline fn waterY(self: *const Map, x: f64, z: f64) f64 {
        if (!self.lowered()) return self.water_level;
        const c = self.cellOf(x, z);
        return self.levelAt(c.x, c.z);
    }
    /// Sea, or dry land beside it. A lake's bed can touch the sea's corner.
    fn bySea(self: *const Map, cx: i64, cz: i64) bool {
        if (!self.inBounds(cx, cz)) return true;
        if (self.sea[self.index(cx, cz)] != 0) return true;
        if (self.cellHeight(cx, cz) < self.water_level) return false;
        var z = @max(cz - 1, 0);
        while (z <= @min(cz + 1, self.n - 1)) : (z += 1) {
            var x = @max(cx - 1, 0);
            while (x <= @min(cx + 1, self.n - 1)) : (x += 1) if (self.sea[self.index(x, z)] != 0) return true;
        }
        return false;
    }
    /// Ground a full lake covers, wet or dry. Nothing that stays may stand
    /// here: the water comes back.
    pub fn isLakeBed(self: *const Map, cx: i64, cz: i64) bool {
        return self.lowered() and self.inBounds(cx, cz) and self.sea[self.index(cx, cz)] == 0 and
            self.cellHeight(cx, cz) < self.water_level;
    }
    /// ParkMap.is_fresh: water that is not sea.
    pub inline fn isFresh(self: *Map, cx: i64, cz: i64) bool {
        if (!self.inBounds(cx, cz)) return false;
        self.settle();
        const i = self.index(cx, cz);
        return (self.flags[i] & WATER) != 0 and self.sea[i] == 0;
    }

    /// ParkMap.ensure_regions: the connected areas dinosaurs can roam. A
    /// region is public if a path cell in it can be walked to from the gates.
    pub fn flood(self: *Map) void {
        self.regions_dirty = false;
        self.infos.clear();
        self.shore_flat.clear();
        self.fresh_flat.clear();
        self.weak_at.clear();
        self.largest = -1;
        self.region_rev += 1;
        if (self.n <= 0) return;
        const n: usize = @intCast(self.n);
        const nn = n * n;
        const n1 = n + 1;
        self.indexObstacles(n);
        self.markReach();
        @memset(self.region, -1);
        const queue = self.cells_flat;
        const flags = self.flags;
        const region = self.region;
        var largest_size: usize = 0;
        var base: usize = 0;
        for (0..nn) |start| {
            if (region[start] != -1 or (flags[start] & WALK) == 0) continue;
            const rid: i32 = @intCast(self.infos.len);
            const shore_at = self.shore_flat.len;
            var public = false;
            queue[base] = @intCast(start);
            region[start] = rid;
            var head = base;
            var tail = base + 1;
            while (head < tail) {
                const i: usize = @intCast(queue[head]);
                head += 1;
                const x = i % n;
                const z = i / n;
                // (Guests on a footbridge are up on its deck, not on the road under it.)
                if (self.reach[i] == 1 and (self.bridge[i] & BRIDGE_OVER) == 0) public = true;
                var near_water = false;
                // East, west, south, north: step if open, note unfenced water,
                // and note a basic fence in the way.
                if (x < n - 1) {
                    const f = self.fence_v[z * n1 + x + 1];
                    if (f == FENCE_NONE) {
                        if ((flags[i + 1] & WALK) != 0) {
                            if (region[i + 1] == -1) {
                                region[i + 1] = rid;
                                queue[tail] = @intCast(i + 1);
                                tail += 1;
                            }
                        } else if ((flags[i + 1] & WATER) != 0) near_water = true;
                    } else if (f == FENCE_BASIC) self.noteWeak(i, i + 1, rid);
                }
                if (x > 0) {
                    const f = self.fence_v[z * n1 + x];
                    if (f == FENCE_NONE) {
                        if ((flags[i - 1] & WALK) != 0) {
                            if (region[i - 1] == -1) {
                                region[i - 1] = rid;
                                queue[tail] = @intCast(i - 1);
                                tail += 1;
                            }
                        } else if ((flags[i - 1] & WATER) != 0) near_water = true;
                    } else if (f == FENCE_BASIC) self.noteWeak(i, i - 1, rid);
                }
                if (z < n - 1) {
                    const f = self.fence_h[(z + 1) * n + x];
                    if (f == FENCE_NONE) {
                        if ((flags[i + n] & WALK) != 0) {
                            if (region[i + n] == -1) {
                                region[i + n] = rid;
                                queue[tail] = @intCast(i + n);
                                tail += 1;
                            }
                        } else if ((flags[i + n] & WATER) != 0) near_water = true;
                    } else if (f == FENCE_BASIC) self.noteWeak(i, i + n, rid);
                }
                if (z > 0) {
                    const f = self.fence_h[z * n + x];
                    if (f == FENCE_NONE) {
                        if ((flags[i - n] & WALK) != 0) {
                            if (region[i - n] == -1) {
                                region[i - n] = rid;
                                queue[tail] = @intCast(i - n);
                                tail += 1;
                            }
                        } else if ((flags[i - n] & WATER) != 0) near_water = true;
                    } else if (f == FENCE_BASIC) self.noteWeak(i, i - n, rid);
                }
                if (near_water and (flags[i] & WATER) == 0) self.shore_flat.push(@intCast(i)); // not from up on a bridge deck
            }
            self.infos.push(.{ .cells_at = base, .cells_len = tail - base, .shore_at = shore_at, .shore_len = self.shore_flat.len - shore_at, .public = public });
            if (tail - base > largest_size) {
                largest_size = tail - base;
                self.largest = rid;
            }
            base = tail;
        }
        // Only fence on the exhibit's edge makes it weak, never a divider with
        // its ground on both sides.
        const weak = self.weak_at.items();
        var k: usize = 0;
        while (k + 2 < weak.len) : (k += 3) {
            if (region[@intCast(weak[k])] != region[@intCast(weak[k + 1])]) self.infos.buf[@intCast(weak[k + 2])].weak = true;
        }
        if (self.sea_known) self.sea_known = false else self.markSea();
        self.freshBanks();
    }
    inline fn noteWeak(self: *Map, i: usize, beyond: usize, rid: i32) void {
        self.weak_at.push(@intCast(i));
        self.weak_at.push(@intCast(beyond));
        self.weak_at.push(rid);
    }

    /// ParkMap._visitor_reachable from `open_gates`: the path cells guests can
    /// walk to from the main gate (the second gate lets guests in only once a
    /// path joins it to the first, so it adds nothing), riding the buses
    /// between any two stops once one stop is reached. The steps are those of
    /// the guests' path graph: neighbors with no fence between, a bridge
    /// entered only at its ends.
    fn markReach(self: *Map) void {
        @memset(self.reach, 0);
        const g = self.gate[0];
        if (g < 0 or !self.visitorAt(@intCast(g))) return;
        const n: usize = @intCast(self.n);
        const n1 = n + 1;
        const reach = self.reach;
        self.stack.clear();
        reach[@intCast(g)] = 1;
        self.stack.push(g);
        var rode = self.links.len == 0;
        while (self.stack.len > 0) {
            self.stack.len -= 1;
            const i: usize = @intCast(self.stack.buf[self.stack.len]);
            const x = i % n;
            const z = i / n;
            if (x < n - 1 and reach[i + 1] == 0 and self.visitorAt(i + 1) and self.fence_v[z * n1 + x + 1] == FENCE_NONE and self.deckOpen(i, i + 1, false)) {
                reach[i + 1] = 1;
                self.stack.push(@intCast(i + 1));
            }
            if (x > 0 and reach[i - 1] == 0 and self.visitorAt(i - 1) and self.fence_v[z * n1 + x] == FENCE_NONE and self.deckOpen(i, i - 1, false)) {
                reach[i - 1] = 1;
                self.stack.push(@intCast(i - 1));
            }
            if (z < n - 1 and reach[i + n] == 0 and self.visitorAt(i + n) and self.fence_h[(z + 1) * n + x] == FENCE_NONE and self.deckOpen(i, i + n, true)) {
                reach[i + n] = 1;
                self.stack.push(@intCast(i + n));
            }
            if (z > 0 and reach[i - n] == 0 and self.visitorAt(i - n) and self.fence_h[z * n + x] == FENCE_NONE and self.deckOpen(i, i - n, true)) {
                reach[i - n] = 1;
                self.stack.push(@intCast(i - n));
            }
            if (!rode) {
                for (self.links.items()) |l| {
                    if (l == @as(i32, @intCast(i))) {
                        rode = true;
                        break;
                    }
                }
                if (rode) {
                    for (self.links.items()) |l| {
                        if (l < 0 or l >= @as(i32, @intCast(n * n))) continue;
                        const j: usize = @intCast(l);
                        if (reach[j] == 0 and self.visitorAt(j)) {
                            reach[j] = 1;
                            self.stack.push(l);
                        }
                    }
                }
            }
        }
    }

    /// ParkMap._mark_sea: the sea is the water joined to the map's edge.
    fn markSea(self: *Map) void {
        const n: usize = @intCast(self.n);
        const nn = n * n;
        const sea = self.sea;
        const flags = self.flags;
        @memset(sea, 0);
        self.stack.clear();
        for (0..n) |k| {
            for ([_]usize{ k, (n - 1) * n + k, k * n, k * n + n - 1 }) |i| {
                if ((flags[i] & WATER) != 0 and sea[i] == 0) {
                    sea[i] = 1;
                    self.stack.push(@intCast(i));
                }
            }
        }
        while (self.stack.len > 0) {
            self.stack.len -= 1;
            const i: usize = @intCast(self.stack.buf[self.stack.len]);
            const x = i % n;
            if (x > 0 and (flags[i - 1] & WATER) != 0 and sea[i - 1] == 0) {
                sea[i - 1] = 1;
                self.stack.push(@intCast(i - 1));
            }
            if (x < n - 1 and (flags[i + 1] & WATER) != 0 and sea[i + 1] == 0) {
                sea[i + 1] = 1;
                self.stack.push(@intCast(i + 1));
            }
            if (i >= n and (flags[i - n] & WATER) != 0 and sea[i - n] == 0) {
                sea[i - n] = 1;
                self.stack.push(@intCast(i - n));
            }
            if (i < nn - n and (flags[i + n] & WATER) != 0 and sea[i + n] == 0) {
                sea[i + n] = 1;
                self.stack.push(@intCast(i + n));
            }
        }
    }

    /// ParkMap._fresh_banks: each region's banks beside water that is not sea.
    /// (As the script's, the cell "east" of a row's last cell is the next
    /// row's first: an island's edge is sea, so it never matters.)
    fn freshBanks(self: *Map) void {
        const n: i64 = self.n;
        const nn = n * n;
        for (self.infos.buf[0..self.infos.len]) |*info| {
            info.fresh_at = self.fresh_flat.len;
            for (self.shore_flat.buf[info.shore_at .. info.shore_at + info.shore_len]) |c| {
                const i: i64 = c;
                for ([_]i64{ i + 1, i - 1, i + n, i - n }) |j| {
                    if (j < 0 or j >= nn) continue;
                    const u: usize = @intCast(j);
                    if ((self.flags[u] & WATER) != 0 and self.sea[u] == 0) {
                        self.fresh_flat.push(c);
                        break;
                    }
                }
            }
            info.fresh_len = self.fresh_flat.len - info.fresh_at;
        }
    }

    // --- Checking the script's arrays against ours ------------------------------------

};

test "empty blocks can only skip a fence query when the exact scan is empty" {
    const t = std.testing;
    var m: Map = undefined;
    m.init();
    defer m.deinit();
    const n = 25;
    m.resize(n);
    m.settle();
    try t.expect(!m.mayHit(0, 0, n - 1, n - 1));
    var extreme: Fences = .{};
    m.gatherFences(1, 40, 1, 1e30, 0, BODY_ALL, &extreme);
    try t.expectEqual(0, extreme.n);
    m.gatherFences(40, 1, 1e30, 1, 0, BODY_ALL, &extreme);
    try t.expectEqual(0, extreme.n);
    // Both orientations on a block boundary and on the last grid line.
    for ([_]usize{ 0, 8, 16, 24, n }) |k| {
        try t.expect(m.setEdge(0, @intCast(k * n + 9), FENCE_BASIC));
        try t.expect(m.setEdge(1, @intCast(17 * (n + 1) + k), FENCE_HIGH));
    }
    try t.expect(m.setCell(3 * n + 21, BUILT, 0, 0, 0, false));
    try t.expect(m.mayHit(21, 3, 21, 3));
    m.settle();
    try t.expect(!m.mayHit(0, 0, 7, 7));
    try t.expect(m.mayHit(21, 3, 21, 3));
    for (0..n + 2) |ix| {
        for (0..n + 2) |iz| {
            const x = @as(f64, @floatFromInt(ix)) * 2;
            const z = @as(f64, @floatFromInt(iz)) * 2;
            for ([_]f64{ 0, 2.2, 8 }) |r| {
                var exact: Fences = .{};
                var fast: Fences = .{};
                m.gatherFences(x, z, x - 1, z + 1, r, BODY_WALLS, &fast);
                m.regions_dirty = true;
                m.gatherFences(x, z, x - 1, z + 1, r, BODY_WALLS, &exact);
                m.regions_dirty = false;
                try t.expectEqual(exact.full, fast.full);
                try t.expectEqualSlices(u32, exact.edges[0..exact.n], fast.edges[0..fast.n]);
            }
        }
    }
    // Replace both layers, including the last populated block.
    const cells: [n * n]u8 = @splat(0);
    const deck: [n * n]f32 = @splat(0);
    const hp: [n * (n + 1)]f32 = @splat(0);
    const kind: [n * (n + 1)]u8 = @splat(0);
    try t.expect(m.setCells(n, &cells, &cells, &cells, &cells, &cells, &cells, &cells, &cells, &cells, &deck));
    try t.expect(m.setFences(&hp, &hp, &kind, &kind));
    m.settle();
    try t.expect(!m.mayHit(0, 0, n - 1, n - 1));
}
