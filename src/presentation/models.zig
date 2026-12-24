//! Viewer-owned model cache. A failed asset is remembered like a good one,
//! so a missing tree or an unreadable material warns once across all frames.
const std = @import("std");
const park = @import("park");
const resources = @import("../integration/resources.zig");
const Entities = @import("../game/simulation/entities.zig");
const Simulation = @import("../game/simulation/simulation.zig").Simulation;
const bounds = @import("rendering/bounds.zig");
const dino = @import("animation/dino_rig.zig");
const player = @import("animation/owner_rig.zig");
const crowd_gait = @import("animation/crowd_gait.zig");
const Owner = @import("../game/player/owner.zig").State;
const people = @import("people.zig");
const places = @import("places.zig");
const trees = @import("distant_trees.zig");
const TreeBake = struct {
    near: @import("near_trees.zig").Bake,
    reduced: data.Model,
    cluster: ?trees.Cluster = null,
};
const wheels = @import("vehicle_wheels.zig");
const scenery = @import("scenery.zig");
const distant_scenery = @import("distant_scenery.zig");
const landmarks = @import("landmarks.zig");
const geo = @import("rendering/mesh.zig");
const gpu = @import("rendering/gpu.zig");
const draw = @import("rendering/model_gpu.zig");
const data = @import("../core/assets/model_data.zig");
const png = @import("../core/assets/png.zig");
const glb = @import("../core/assets/glb.zig");
const Allocator = std.mem.Allocator;
const Text = []const u8;
const Vec = data.Vec;
const Role = Entities.Role;
/// Meters from the camera within which a utility truck's cab is furnished.
const cab_reach: f32 = 40;
const Mat = data.Mat4;
const g = park.guests;
const dinosaur_dir = "assets/models/";

test {
    _ = wheels;
    _ = distant_scenery;
}

// DinoModel's per-animal value steps are linear multipliers. Convert once
// for the same SDR space as the shader.
fn hideTint(number: u32) data.Vec4 {
    const variants = [_]Vec{ @splat(1), .{ 0.84, 0.82, 0.80 }, .{ 1.10, 1.08, 1.04 } };
    var result: data.Vec4 = @splat(1);
    for (variants[number % variants.len], 0..) |v, i| result[i] = @sqrt(v);
    return result;
}

test {
    _ = crowd_gait;
}

test "rigged people go to the nearest candidates" {
    var near = [_]f32{ 49, 4, 400, 1, 100, 9 };
    try std.testing.expectEqual(std.math.inf(f32), Library.riggedCut(near[0..], 6));
    try std.testing.expectEqual(@as(f32, 9), Library.riggedCut(near[0..], 3));
}

test "herd painting follows animal number independently of the camera" {
    const t = std.testing;
    const plain = hideTint(0);
    try t.expectEqual(@as(data.Vec4, @splat(1)), plain);
    try t.expectEqual(hideTint(1), hideTint(4));
    try t.expect(hideTint(1)[0] < plain[0] and hideTint(2)[0] > plain[0]);
}

// A patch of trees shares a broad temperature shift, with individual
// variation from the trunk position. Keep roots, height and authored
// yaw fixed across placement rebuilds and all three levels of detail.
fn treeInstance(row: scenery.Row, p: places.Placement, tree: bounds.Foliage) draw.Instance {
    const key = std.hash.int(@as(u32, @bitCast(row.x))) ^ @as(u32, @bitCast(row.z));
    const seed = std.hash.int(key);
    const span = @as(f32, @floatFromInt(seed & 255)) / 127.5 - 1;
    const tone = @as(f32, @floatFromInt((seed >> 8) & 255)) / 127.5 - 1;
    const lean = @as(f32, @floatFromInt(seed >> 16)) * (std.math.tau / 65536.0);
    const warmth = 0.075 * @sin(0.13 * row.x + 0.16 * row.z) + 0.065 * @cos(0.23 * row.x - 0.11 * row.z);
    const value = 1 + tone * 0.087;
    var scale = p.scale;
    scale[0] *= 1 + span * 0.109;
    scale[2] *= 1 - span * 0.085;
    return .{
        .world = bounds.world(p.position, p.yaw, scale),
        .kind = .tree,
        .tint = .{ value + warmth, value + warmth * 0.32, value - warmth * 0.86, 1 },
        // A fresh placement is live until the pasture reports damage.
        .look = .{ 0, 0, 1 / tree.height, 0 },
        .gait = .{ @sin(lean), @cos(lean), tree.stagger - 1, if (row.kind == .giant) 0.24 else 1 },
    };
}

test "canopy variations keep roots and heights fixed and start alive before pasture sampling" {
    const t = std.testing;
    const p = places.Placement{ .position = .{ 12, 3, 24 }, .yaw = 0.6 };
    var row = scenery.Row{ .x = 12, .y = 3, .z = 24, .height = 9, .width = 6, .depth = 5, .yaw = p.yaw, .rgb = 0, .kind = .conifer, .variant = 0 };
    const first = treeInstance(row, p, bounds.Foliage.from(row).?);
    try t.expectEqual(first, treeInstance(row, p, bounds.Foliage.from(row).?));
    try t.expectEqual(@as(f32, 0), first.look[1]);
    try t.expectEqual(p.position, bounds.point(first.world, @splat(0)));
    try t.expectEqual(@as(f32, 12), bounds.point(first.world, .{ 0, 9, 0 })[1]);
    row.x += 2;
    const next = treeInstance(row, p, bounds.Foliage.from(row).?);
    try t.expect(first.tint[0] != next.tint[0] and first.gait[0] != next.gait[0] and first.world[0] != next.world[0]);
}

const Asset = struct {
    extent: data.Bounds,
    group: *draw.Group,
    chassis: ?wheels.Fit = null,
    close_tree: ?*draw.Group = null,
    distant_tree: ?*draw.Group = null,
    cluster: ?*draw.Group = null,
    /// A generated tree's lighter levels (`<key>_mid.glb` and `<key>_low.glb`
    /// from tools/trees: fewer, larger leaf cards). Generated trees have no
    /// `distant_tree` bake; past `policy.treeLodDist` they are impostors.
    mid_tree: ?*draw.Group = null,
    low_tree: ?*draw.Group = null,
    scenery_error_m: f32 = 0,
    far_error_m: f32 = 0,
    /// Each level's simplifier error, 0 for the full mesh and missing levels.
    level_error_m: [draw.level_count]f32 = @splat(0),
    rig: ?*const dino.Rig = null,
    owner_rig: ?*const player.Rig = null,
    crowd_body: ?*const crowd_gait.Body = null,
    person: people.Rig = .{},
};

const Fixed = struct {
    asset: *const Asset,
    distant: bool = false,
    close: bool = false,
    clustered: bool = false,
    smallest: bool = false,
    far_error_m: f32 = 0,
    flat: bool = false,
    mid: bool = false,
    instance: draw.Instance,
    sphere: bounds.Sphere,
    foliage: ?bounds.Foliage,
    /// Set on what grows, trees and low plants, for `Library.replant`.
    root: ?Library.Root = null,

    fn group(self: *Fixed, view: *const bounds.View) *draw.Group {
        if (self.foliage) |tree| {
            if (self.asset.distant_tree) |far| {
                self.distant = tree.distant(view, self.sphere.center, self.distant);
                if (self.asset.cluster) |cluster| {
                    self.clustered = self.distant and tree.clustered(view, self.sphere.center, self.clustered);
                    self.flat = self.clustered and tree.flat(view, self.sphere.center, self.flat);
                    if (self.clustered) return cluster;
                }
                if (self.distant) return far;
                if (self.asset.close_tree) |near| {
                    const range: f32 = (if (view.quality >= 3) @as(f32, 29) else 20) * tree.stagger;
                    const limit = range * if (self.close) @as(f32, 1.12) else 1;
                    self.close = view.quality >= 2 and view.distance2(self.sphere.center) < limit * limit;
                    if (self.close) return near;
                }
            } else if (self.asset.mid_tree) |mid| {
                if (self.asset.low_tree) |low| {
                    self.distant = tree.distant(view, self.sphere.center, self.distant);
                    if (self.distant) return low;
                }
                self.mid = tree.middle(view, self.sphere.center, self.mid);
                if (self.mid) return mid;
            }
        }
        return self.asset.group;
    }
};

const Person = struct {
    generation: u32,
    base: Vec,
    motion: people.Motion = .{},
    distant: bool = false,
    /// Drawn with a skeleton this frame or last (`rigged_types`).
    rigged: bool = false,
};

/// Crowd types with a rigged model (`people/rigged_<type>`, tools/people/crowd.py):
/// every guest and staff type (item-195). Type 17, the old reserve owner's
/// outfit, is worn by nobody since the owner has his own model.
const rigged_types = [_]u8{ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 };

/// The nearest people of a rigged type are skinned with a human walk
/// (`crowd_gait`), the rest keep the crowd's shader animation. Radius and count per preset:
/// Low, Medium, High, Ultra.
const rigged_radius = [_]f32{ 14, 20, 28, 36 };
const rigged_cap = [_]usize{ 24, 48, 96, 128 };
// The original engine refreshed distant skeletons every third frame.
// Limit tiny silhouettes by elapsed simulation time and stagger by animal.
// Translation and yaw are still evaluated every frame. Large silhouettes,
// contacts, action changes and saved gameplay poses always sample live.
const FarPose = struct {
    skin: []Mat = &.{},
    action: ?f64 = null,

    fn reset(self: *FarPose, alloc: Allocator) void {
        alloc.free(self.skin);
        self.* = .{};
    }

    fn due(self: *FarPose, alloc: Allocator, row: *const park.animals.Dino, count: usize, quality: f32, diameter: f32, last: f64, now: f64) !bool {
        const limit: f32 = if (quality >= 3) 0.04 else if (quality >= 2) 0.05 else 0.07;
        if (diameter >= limit or row.has(park.spatial.DEAD | park.spatial.CARRIED)) {
            self.action = null;
            return true;
        }
        const hz: f64 = if (quality >= 2) 30 else 20;
        const offset = @mod(row.number, 17) / 17;
        if (self.skin.len != count) {
            self.reset(alloc);
            self.skin = try alloc.alloc(Mat, count);
        }
        if (self.action == row.state and now >= last and @floor(now * hz + offset) == @floor(last * hz + offset)) return false;
        self.action = row.state;
        return true;
    }
};

test "distant poses stagger updates and resume full cadence at a change of action or scale" {
    const t = std.testing;
    var cache = FarPose{};
    defer cache.reset(t.allocator);
    var d = park.animals.defaultDino();
    d.number = 4;
    var last: f64 = 0;
    var count: usize = 0;
    for (0..120) |i| {
        const now = @as(f64, @floatFromInt(i)) / 60;
        if (try cache.due(t.allocator, &d, 16, 3, 0.022, last, now)) {
            last = now;
            count += 1;
        }
    }
    try t.expectEqual(60, count);
    try t.expect(!try cache.due(t.allocator, &d, 16, 3, 0.022, last, last));
    d.state = park.animals.DS.DS_HUNT;
    try t.expect(try cache.due(t.allocator, &d, 16, 3, 0.022, last, last));
    try t.expect(try cache.due(t.allocator, &d, 24, 3, 0.022, last, last));
    try t.expect(try cache.due(t.allocator, &d, 24, 3, 0.20, last, last));
    try t.expect(try cache.due(t.allocator, &d, 24, 3, 0.022, last, last));
    d.flags = park.spatial.DEAD;
    try t.expect(try cache.due(t.allocator, &d, 24, 3, 0.022, last, last));
}

test "distant poses release palettes on camera or park reset" {
    const t = std.testing;
    var lib: Library = undefined;
    lib.a = t.allocator;
    lib.herd = .empty;
    defer lib.herd.deinit(lib.a);
    const d = park.animals.defaultDino();
    for (0..40) |i| {
        const a = try lib.herd.getOrPut(lib.a, @intCast(i));
        a.value_ptr.* = .{ .generation = 0, .last = 0 };
        try t.expect(try a.value_ptr.far.due(lib.a, &d, 16, 3, 0.022, 0, 0));
    }
    lib.clearHerd();
    try t.expectEqual(0, lib.herd.count());
}

const Animal = struct {
    generation: u32,
    state: dino.State = .{},
    far: FarPose = .{},
    skin_level: u2 = 0,
    last: f64,
};
/// How far a goat or pig swims, limps and is wasted, in one number for
/// `poseLivestock`: the fraction is the swimming, the whole part the limp
/// in fifteenths and sixteen times the wasting in fifteenths.
fn stockBuild(swim: f32, lame: f64, gaunt: f64) f32 {
    const fifteenths = @round(15 * std.math.clamp(lame, 0, 1)) + 16 * @round(15 * std.math.clamp(gaunt, 0, 1));
    return @as(f32, @floatCast(fifteenths)) + 0.99 * std.math.clamp(swim, 0, 1);
}

test "a goat's limp, wasting and swimming share one number, as the livestock shaders read it" {
    for ([_][3]f64{ .{ 0, 0, 0 }, .{ 1, 0.6, 0 }, .{ 0.5, 0, 1 }, .{ 1, 0.9, 1 } }) |v| {
        const packed_build = stockBuild(@floatCast(v[0]), v[1], v[2]);
        const whole = @floor(packed_build);
        try std.testing.expectApproxEqAbs(v[0], (packed_build - whole) / 0.99, 1e-3);
        try std.testing.expectApproxEqAbs(v[1], @mod(whole, 16) / 15, 0.04);
        try std.testing.expectApproxEqAbs(v[2], @floor(whole / 16) / 15, 0.04);
    }
}

// stockPose already interpolates position. Rewind the phase by the
// undrawn part of the same step so hooves move between simulation ticks.
// Manual stock use full-length steps even on a young animal.
fn stockPhase(row: *const park.animals.Stock, young: f64, alpha: f64) f64 {
    if (row.speed <= 0 or row.has(park.animals.SF.SF_DEAD)) return row.phase;
    const distance = std.math.hypot(row.x - row.px, row.z - row.pz);
    const step: f64 = if (row.speed > 2) 0.9 else 0.55;
    const size = if (row.has(park.animals.SF.SF_CONTROLLED)) 1 else std.math.lerp(young, 1.0, row.growth);
    if (distance > 1.5 * step * size or size <= 0) return row.phase; // relocated
    return row.phase - (1 - alpha) * distance / (step * size);
}

test "livestock hooves interpolate with the body across a gait wrap" {
    var row = std.mem.zeroes(park.animals.Stock);
    row.speed = 1;
    row.phase = 2.1;
    row.x = 0.055;
    try std.testing.expectApproxEqAbs(1.9, stockPhase(&row, 0.5, 0), 1e-6);
    try std.testing.expectApproxEqAbs(2.0, stockPhase(&row, 0.5, 0.5), 1e-6);
    try std.testing.expectEqual(row.phase, stockPhase(&row, 0.5, 1));
    row.flags = park.animals.SF.SF_CONTROLLED;
    try std.testing.expectApproxEqAbs(2.0, stockPhase(&row, 0.5, 0), 1e-6);
    row.x = 9;
    try std.testing.expectEqual(row.phase, stockPhase(&row, 0.5, 0));
}

const Stock = struct {
    id: f64,
    head: f64,
    lie: f64,
    last: f64,
    stride: ?f32 = null,
    fall: f64 = 0,

    fn start(row: *const park.animals.Stock, now: f64) Stock {
        return .{
            .id = row.number,
            .head = row.head,
            .lie = row.lie,
            .last = now,
            // A carcass first seen after loading has already settled.
            .fall = if (row.has(park.animals.SF.SF_DEAD)) 1 else 0,
        };
    }

    fn advance(self: *Stock, target: f32, dead: bool, now: f64) void {
        const dt = @max(0, now - self.last);
        self.last = now;
        const stride = self.stride orelse target;
        self.stride = std.math.lerp(stride, target, @as(f32, @floatCast(1 - @exp(-14 * dt))));
        if (dead) self.fall = @min(1, self.fall + dt / 0.82);
    }

    // Preserve the yaw and bone lengths while seating the hoof plane
    // against the bank. This also keeps the flank down after a fall.
    fn alignToBank(transform: *Mat, scale: f32, dx: f32, dz: f32) void {
        const up = geo.unit(.{ -dx, 1, -dz });
        const right = geo.unit(geo.cross(up, transform[8..11].*));
        transform[0..3].* = geo.mul(right, scale);
        transform[4..7].* = geo.mul(up, scale);
        transform[8..11].* = geo.mul(geo.cross(right, up), scale);
    }
};

test "livestock hoof plane follows a cross-slope at any yaw without stretching" {
    const origin = Vec{ 2, 4, 6 };
    for ([_]f32{ 0, 1.1, -2.7 }) |yaw| {
        var matrix = bounds.world(origin, yaw, @splat(0.45));
        Stock.alignToBank(&matrix, 0.45, -0.2, 0.34);
        const toe = Vec{ -0.1, 0, 0.3 };
        const delta = geo.sub(bounds.point(matrix, toe), origin);
        try std.testing.expectApproxEqAbs(-0.2 * delta[0] + 0.34 * delta[2], delta[1], 1e-6);
        try std.testing.expectApproxEqAbs(0.45 * 0.45 * geo.dot(toe, toe), geo.dot(delta, delta), 1e-6);
    }
}

test "livestock finish the current step into a fall, hold still on pause and load settled" {
    const t = std.testing;
    var row = park.animals.defaultStock();
    var motion = Stock.start(&row, 12);
    motion.advance(1, false, 12);
    motion.advance(0, true, 12.12);
    try t.expect(motion.stride.? > 0 and motion.stride.? < 1);
    try t.expect(motion.fall > 0 and motion.fall < 1);
    const paused = motion;
    motion.advance(0, true, 12.12);
    try t.expectEqual(paused, motion);
    motion.advance(0, true, 13);
    try t.expectEqual(1, motion.fall);
    row.put(park.animals.SF.SF_DEAD, true);
    try t.expectEqual(1, Stock.start(&row, 13).fall);
}

pub const Library = struct {
    a: Allocator,
    arena: std.heap.ArenaAllocator,
    store: resources.Store,
    interiors: ?resources.Store = null,
    wildlife: ?resources.Store = null,
    outpost: ?resources.Store = null,
    camp_pack: ?resources.Store = null,
    scenery_levels: ?resources.Store = null,
    batch: draw.Batch,
    shoals: @import("shoals.zig").Shoals = .{},
    index: places.Index = .{},
    cache: std.StringHashMapUnmanaged(?*Asset) = .empty,
    textures: std.StringHashMapUnmanaged(*draw.Texture) = .empty,
    fixed: std.ArrayList(Fixed) = .empty,
    /// The bounding sphere of every `fixed` row again, eight to a block in
    /// the same order, for the scan in `begin`.
    spheres: std.ArrayList(bounds.Spheres) = .empty,
    snag: ?*draw.Group = null,
    dead_tree: ?*draw.Group = null,
    bridges: @import("terrain.zig").BridgeShadows = .{},
    /// Whether every bridge part model loaded (`bridgeModels`).
    bridge_models: bool = false,
    beam: ?*draw.Group = null,
    foot_shadow: ?*draw.Group = null,
    sliding: std.ArrayList(Leaf) = .empty,
    cabins: std.AutoHashMapUnmanaged(u32, @import("occupants.zig").Cabin) = .empty,
    axles: std.AutoHashMapUnmanaged(u32, wheels.State) = .empty,
    tires: [2]?*draw.Group = @splat(null),
    crowd: std.AutoHashMapUnmanaged(u32, Person) = .empty,
    herd: std.AutoHashMapUnmanaged(u32, Animal) = .empty,
    titan: Animal = .{ .generation = 0, .last = 0 },
    stock: std.AutoHashMapUnmanaged(usize, Stock) = .empty,
    view: bounds.View = undefined,
    in_cab: bool = false,
    seconds: f64 = 0,
    /// What the played animal inspects, set each frame by the view.
    sniff: @import("animal_sniff.zig").State = .{},
    owner_motion: player.State = .{},
    owner_palette: [data.max_bones]Mat = undefined,
    owner_frame: ?struct { asset: *Asset, transform: Mat, equipment: player.Equipment } = null,
    room_staff: @import("room_staff.zig").State = .{},
    room_guests: @import("room_guests.zig").State = .{},
    room_dt: f32 = 0,
    failures: usize = 0,
    actor_start: u64 = 0,
    scenery_models: usize = 0,
    residents: [5]usize = @splat(0),
    /// People drawn with a skeleton this frame (`rigged_cap`).
    rigged: usize = 0,
    /// Squared eye distances of last frame's people who could be rigged, and
    /// the cut that keeps the skeletons for the nearest `rigged_cap` of them.
    rigged_near: std.ArrayList(f32) = .empty,
    rigged_cut2: f32 = std.math.inf(f32),

    const Leaf = struct { asset: *Asset, x: u16, z: u16, vertical: bool, shut: Mat, raised: Mat };

    pub fn open(a: Allocator, io: std.Io, path: Text, renderer: *gpu.Renderer) !*Library {
        return openWithProgress(a, io, path, renderer, null);
    }

    pub fn openWithProgress(a: Allocator, io: std.Io, path: Text, renderer: *gpu.Renderer, progress: anytype) !*Library {
        var store = try resources.Store.openWithProgress(a, io, path, progress);
        errdefer store.deinit();
        const lib = try a.create(Library);
        errdefer a.destroy(lib);
        lib.* = .{
            .a = a,
            .arena = std.heap.ArenaAllocator.init(a),
            .store = store,
            .batch = try draw.Batch.init(a, renderer.device, renderer.color_format, renderer.depth_format),
        };
        lib.index = lib.readIndex() catch |err| blk: {
            std.log.warn("buildings/index.json ({s}), using building stand-ins", .{@errorName(err)});
            lib.failures += 1;
            break :blk .{};
        };
        renderer.models = &lib.batch;
        return lib;
    }

    pub fn deinit(self: *Library) void {
        const a = self.a;
        self.batch.deinit();
        self.stock.deinit(a);
        self.clearHerd();
        self.herd.deinit(a);
        self.crowd.deinit(a);
        self.rigged_near.deinit(a);
        self.cabins.deinit(a);
        self.axles.deinit(a);
        self.bridges.shapes.deinit(a);
        self.fixed.deinit(a);
        self.spheres.deinit(a);
        self.sliding.deinit(a);
        self.cache.deinit(a);
        self.textures.deinit(a);
        self.arena.deinit();
        if (self.interiors) |*store| store.deinit();
        if (self.wildlife) |*store| store.deinit();
        if (self.outpost) |*store| store.deinit();
        if (self.camp_pack) |*store| store.deinit();
        if (self.scenery_levels) |*store| store.deinit();
        self.store.deinit();
        a.destroy(self);
    }

    fn readIndex(self: *Library) !places.Index {
        return places.Index.parse(self.arena.allocator(), try self.store.get("buildings/index.json", .data));
    }

    // Neutral asset packs are inflated and verified on first use. Their
    // relative paths participate in the ordinary model and texture caches.
    fn embedded(self: *Library, slot: *?resources.Store, bytes: Text) !*const resources.Store {
        if (slot.* == null) {
            const size = std.mem.readInt(u32, bytes[0..4], .little);
            var stream = std.Io.Reader.fixed(bytes[4..]);
            var window: [std.compress.flate.max_window_len]u8 = undefined;
            var deflate = std.compress.flate.Decompress.init(&stream, .zlib, &window);
            const plain = try self.a.alloc(u8, size);
            deflate.reader.readSliceAll(plain) catch {
                self.a.free(plain);
                return error.CorruptModelPack;
            };
            slot.* = try resources.Store.initOwned(self.a, plain);
        }
        return &slot.*.?;
    }

    fn files(self: *Library, path: Text) !*const resources.Store {
        if (std.mem.startsWith(u8, path, "art/")) return self.embedded(&self.interiors, @import("content").file("rooms.dpz"));
        if (std.mem.startsWith(u8, path, "camp/")) return self.embedded(&self.camp_pack, @import("content").file("camp.dpz"));
        if (std.mem.startsWith(u8, path, "outpost/")) return self.embedded(&self.outpost, @import("content").file("outpost.dpz"));
        if (std.mem.startsWith(u8, path, "wildlife/")) return self.embedded(&self.wildlife, @import("content").file("wildlife.dpz"));
        return &self.store;
    }

    fn image(self: *Library, name: Text, tree: ?*TreeBake) !*draw.Texture {
        if (self.textures.get(name)) |tex| return tex;
        const entry = try (try self.files(name)).lookup(name);
        if (entry.kind != .image) return error.InvalidTexture;
        // The first title dinosaur may need several large PNGs before the
        // next frame. Leave queued input for the normal event loop.
        if (@hasDecl(gpu.sdl, "SDL_PumpEvents")) gpu.sdl.SDL_PumpEvents();
        // Preserve the authored hide painting on desktop. Keep the browser
        // and the two auxiliary maps within the original upload budget.
        const hide = std.mem.startsWith(u8, name, dinosaur_dir) and std.mem.endsWith(u8, name, "_albedo.png");
        const limit: u32 = if (!@import("builtin").cpu.arch.isWasm() and hide) 1536 else 1024;
        var raw = try @import("../integration/quick_codec.zig").picture(self.a, entry.data, limit);
        defer raw.deinit(self.a);
        if (tree) |b| {
            try b.near.build(raw);
            if (!@import("rendering/host.zig").page) b.cluster = try trees.cluster(b.near.arena, b.reduced, raw);
        }
        const tex = try self.batch.texture(raw.width, raw.height, raw.pixels);
        try self.textures.put(self.a, entry.name, tex);
        return tex;
    }

    fn sibling(self: *Library, key: Text, uri: ?Text, tree: ?*TreeBake) !?*draw.Texture {
        const path = uri orelse return null;
        const dir = std.fs.path.dirname(key) orelse return error.InvalidModelName;
        var temp: [resources.max_name]u8 = undefined;
        return try self.image(try std.fmt.bufPrint(&temp, "{s}/{s}", .{ dir, path }), tree);
    }

    fn sceneryLevel(self: *Library, arena: Allocator, key: Text, blob: Text, model: *const data.Model) !?distant_scenery.Level {
        if (!std.mem.startsWith(u8, key, "buildings/") and !std.mem.startsWith(u8, key, "environment/") and
            !std.mem.startsWith(u8, key, "people/") and !std.mem.startsWith(u8, key, dinosaur_dir) and !std.mem.startsWith(u8, key, "far/") and
            !std.mem.startsWith(u8, key, "far2/") and !std.mem.startsWith(u8, key, "far3/")) return null;
        const levels = try self.embedded(&self.scenery_levels, @import("content").file("scenery.dpz"));
        const payload = levels.get(key, .binary) catch |err| switch (err) {
            error.AssetNotFound => return null,
            else => return err,
        };
        return distant_scenery.decode(arena, blob, model, payload);
    }

    /// A generated tree's lighter level `<key><suffix>.glb`, if the pack has one.
    fn treeLevel(self: *Library, arena: Allocator, upload: Allocator, key: Text, suffix: Text, maps: []const draw.Material) !?*draw.Group {
        var buf: [resources.max_name]u8 = undefined;
        const path = try std.fmt.bufPrint(&buf, "{s}{s}.glb", .{ key, suffix });
        const blob = (try self.files(path)).get(path, .model) catch |err| switch (err) {
            error.AssetNotFound => return null,
            else => return err,
        };
        var model = try glb.parseForUpload(arena, upload, blob);
        if (model.surfaces.len != maps.len) return error.InvalidModel;
        return try self.batch.model(&model, maps);
    }

    fn load(self: *Library, key: Text) !*Asset {
        var buf: [resources.max_name]u8 = undefined;
        const path = try std.fmt.bufPrint(&buf, "{s}.glb", .{key});
        const blob = try (try self.files(path)).get(path, .model);
        const arena = self.arena.allocator();
        var upload = std.heap.ArenaAllocator.init(self.a);
        defer upload.deinit();
        var model = try glb.parseForUpload(arena, upload.allocator(), blob);
        try @import("room_displays.zig").prepare(upload.allocator(), key, &model);
        if (std.mem.startsWith(u8, key, "wildlife/")) try @import("wild_wings.zig").fit(upload.allocator(), &model);
        if (std.mem.eql(u8, key, "environment/helicopter")) try model.bindRigid(upload.allocator(), &.{ 0, 1, 2 });
        if (std.mem.eql(u8, key, "environment/bus")) try model.bindRigid(upload.allocator(), &.{ 0, 0, 0, 1, 1, 2, 2 });
        const chassis = try wheels.prepare(upload.allocator(), key, &model);
        const is_person = std.mem.startsWith(u8, key, "people/");
        const rig = if (std.mem.startsWith(u8, key, dinosaur_dir)) blk: {
            const r = try arena.create(dino.Rig);
            r.* = try dino.Rig.init(arena, &model, key[dinosaur_dir.len..]);
            try r.fitSkin(upload.allocator(), &model);
            break :blk r;
        } else null;
        const rigged_person = is_person and std.mem.startsWith(u8, key, "people/rigged_");
        const crowd_body: ?*const crowd_gait.Body = if (rigged_person) blk: {
            // The crowd's own mesh bound as it stands (tools/people/crowd.py).
            const b = try arena.create(crowd_gait.Body);
            b.* = try crowd_gait.Body.init(model.bones);
            break :blk b;
        } else null;
        const owner_rig = if (std.mem.startsWith(u8, key, "assets/people/owner")) blk: {
            const r = try arena.create(player.Rig);
            r.* = try player.Rig.init(&model);
            break :blk r;
        } else null;
        const skin = if (is_person) try self.image(try std.fmt.bufPrint(&buf, "{s}_mask.png", .{key}), null) else null;
        // The low plants' cards are cut to their leaves, not painted sheets.
        const far = if (std.mem.startsWith(u8, key, "environment/") and !std.mem.startsWith(u8, key, "environment/plant_"))
            try trees.prepare(upload.allocator(), &model)
        else
            null;
        var bake: ?TreeBake = if (far) |low| .{
            .near = .{ .arena = upload.allocator(), .name = key, .source = model },
            .reduced = low,
        } else null;
        const maps = try self.a.alloc(draw.Material, model.surfaces.len);
        defer self.a.free(maps);
        for (maps, model.surfaces) |*mat, s| {
            if ((rig != null or owner_rig != null or is_person) and s.albedo == null) return error.MissingAlbedo;
            if ((rig != null or owner_rig != null) and (s.normal == null or s.orm == null)) return error.MissingDetail;
            mat.* = .{
                .albedo = try self.sibling(key, s.albedo, if (bake) |*b| b else null),
                .normal = try self.sibling(key, s.normal, null),
                .orm = try self.sibling(key, s.orm, null),
                .skin = skin,
            };
        }
        // A giant tree's modeled trunk wears its own bark (near_trees.zig).
        var barked: [2]draw.Material = undefined;
        const giant = if (bake) |*b| b.near.body else null;
        if (giant != null) {
            barked[0] = maps[0];
            barked[1] = .{
                .albedo = try self.image(try std.fmt.bufPrint(&buf, "{s}_bark.png", .{key}), null),
                .normal = try self.image(try std.fmt.bufPrint(&buf, "{s}_bark_normal.png", .{key}), null),
            };
        }
        const near_maps: []const draw.Material = if (giant != null) &barked else maps;
        const level = if (giant == null) try self.sceneryLevel(upload.allocator(), key, blob, &model) else null;
        const rigid_far = giant == null and !@import("rendering/host.zig").page and
            (std.mem.startsWith(u8, key, "buildings/") or std.mem.startsWith(u8, key, "environment/"));
        const smallest = if (rigid_far or (rig != null and level != null))
            try self.sceneryLevel(upload.allocator(), try std.fmt.bufPrint(&buf, "far/{s}", .{key}), blob, &model)
        else
            null;
        // Dinosaurs keep two more levels for distance, as 0.3.1's imported
        // meshes did, and fence posts and panels one (`far2/`). Only the
        // Godot host picks them, by projected error.
        var distance: [draw.level_count - 3]?distant_scenery.Level = @splat(null);
        if (@import("rendering/host.zig").godot and (rig != null and smallest != null or rigid_far)) for (&distance, 2..) |*low, k| {
            low.* = try self.sceneryLevel(upload.allocator(), try std.fmt.bufPrint(&buf, "far{d}/{s}", .{ k, key }), blob, &model);
        };
        const chain = [draw.level_count - 1]?distant_scenery.Level{ if (rig != null and smallest == null) null else level, smallest, distance[0], distance[1] };
        var level_error_m: [draw.level_count]f32 = @splat(0);
        for (chain, 1..) |maybe, k| level_error_m[k] = if (maybe) |low| low.error_m else 0;
        // A dinosaur without its far list draws the runtime reduction as level
        // 1, still chosen by the baked list's error.
        if (level) |low| level_error_m[1] = low.error_m;
        const asset = try arena.create(Asset);
        asset.* = .{
            .group = if (giant) |*body| try self.batch.model(body, near_maps) else try self.batch.modelWithChain(&model, maps, &chain),
            .far_error_m = if (smallest) |low| low.error_m else 0,
            .scenery_error_m = if (level) |low| low.error_m else 0,
            .level_error_m = level_error_m,
            .extent = .{ .min = model.min, .max = model.max },
            .chassis = chassis,
            .rig = rig,
            .owner_rig = owner_rig,
            .crowd_body = crowd_body,
            .person = if (is_person) people.Rig.init(&model) else .{},
        };
        if (bake == null and std.mem.startsWith(u8, key, "environment/")) {
            asset.mid_tree = try self.treeLevel(arena, upload.allocator(), key, "_mid", maps);
            asset.low_tree = try self.treeLevel(arena, upload.allocator(), key, "_low", maps);
        }
        if (bake) |*b| {
            const reduced = try self.batch.model(&b.reduced, maps);
            asset.distant_tree = reduced;
            if (b.near.close) |*near| asset.close_tree = try self.batch.model(near, near_maps);
            if (b.cluster) |*cluster| {
                const image_data = cluster.image;
                const albedo = try self.batch.texture(image_data.width, image_data.height, image_data.pixels);
                const group = try self.batch.modelWithLevel(&cluster.mesh, &.{.{ .albedo = albedo }}, .{
                    .error_m = 0,
                    .counts = &.{@intCast(cluster.quads.len)},
                    .indices = cluster.quads,
                });
                group.canopy = true;
                reduced.canopy = true;
                asset.cluster = group;
            }
        }
        return asset;
    }

    /// A crowd type's rigged model (tools/people/crowd.py).
    fn riggedModel(self: *Library, type_id: u8) !?*Asset {
        var name: [32]u8 = undefined;
        return self.get(try std.fmt.bufPrint(&name, "people/rigged_{d}", .{type_id}));
    }

    /// Bounds at rest of a model already drawn, for a click on it (`world_pick`).
    pub fn extentOf(self: *const Library, key: Text) ?data.Bounds {
        const asset = (self.cache.get(key) orelse return null) orelse return null;
        return asset.extent;
    }

    /// The pose state of a dinosaur as last drawn.
    pub fn dinosaurState(self: *const Library, h: Entities.Handle) ?dino.State {
        const a = self.herd.get(h.index) orelse return null;
        return if (a.generation == h.generation) a.state else null;
    }

    fn get(self: *Library, key: Text) !?*Asset {
        if (self.cache.get(key)) |hit| return hit;
        const name = try self.arena.allocator().dupe(u8, key);
        const found = self.load(name) catch |err| blk: {
            if (err == error.OutOfMemory) return error.OutOfMemory;
            self.failures += 1;
            std.log.warn("{s}.glb ({s}), using stand-in", .{ name, @errorName(err) });
            break :blk null;
        };
        try self.cache.put(self.a, name, found);
        return found;
    }

    /// Small things that otherwise load in the middle of play, several at
    /// once, when they first come into view: at the cut to an exhibit, on
    /// the first step on foot, on climbing into a truck. They load with the
    /// park instead. Only the first park of a session waits for them.
    const seen_suddenly = [_]Text{
        "camp/litter_napkin", "camp/litter_can",     "camp/litter_bottle",  "camp/litter_cup", "camp/litter_wrapper",
        "camp/litter_box",    "camp/fishery_fish",   "camp/gull_body",      "camp/gull_arm",   "camp/gull_hand",
        "camp/tire",          "camp/forage_fruit_a", "camp/forage_fruit_b", "camp/rifle_iron", "camp/cab_dash",
        "camp/cab_wheel",     "camp/gauge_needle",
    };

    pub fn loadProps(self: *Library) !void {
        for (seen_suddenly) |key| _ = try self.get(key);
    }

    fn permanent(self: *Library, asset: *Asset, instance: draw.Instance, foliage: ?bounds.Foliage) !void {
        const sphere = bounds.Sphere.transformed(asset.extent, instance.world);
        const lane = self.fixed.items.len % bounds.lanes;
        try self.fixed.ensureUnusedCapacity(self.a, 1);
        if (lane == 0) try self.spheres.append(self.a, .{});
        self.spheres.items[self.spheres.items.len - 1].set(lane, sphere);
        self.fixed.appendAssumeCapacity(.{
            .asset = asset,
            .instance = instance,
            .sphere = sphere,
            .far_error_m = if (asset.far_error_m > 0) asset.far_error_m * distant_scenery.stretch(instance.world) else 0,
            .foliage = foliage,
        });
    }

    pub fn slidingGate(self: *Library, key: Text, x: u16, z: u16, vertical: bool, shut: Mat, raised: Mat) !void {
        try self.sliding.append(self.a, .{ .asset = (try self.get(key)) orelse return error.MissingFence, .x = x, .z = z, .vertical = vertical, .shut = shut, .raised = raised });
    }

    pub fn gates(self: *Library, sim: *const Simulation) !void {
        for (self.sliding.items) |leaf| {
            var matrix = leaf.shut;
            const fraction = sim.gates.amount(leaf.x, leaf.z, leaf.vertical);
            for (12..15) |i| matrix[i] += fraction * (leaf.raised[i] - leaf.shut[i]);
            const sphere = bounds.Sphere.transformed(leaf.asset.extent, matrix);
            if (self.view.sees(sphere)) try self.batch.place(leaf.asset.group, .{ .world = matrix }, sphere, false);
        }
    }

    pub fn fence(self: *Library, key: Text, transform: Mat) !void {
        const asset = (try self.get(key)) orelse return error.MissingFence;
        try self.permanent(asset, .{ .world = transform }, null);
    }

    /// A fixed model that the caller draws in code when it is missing
    /// (fence piers, places.zig).
    pub fn placeFixed(self: *Library, key: Text, transform: Mat) !bool {
        const asset = (try self.get(key)) orelse return false;
        try self.permanent(asset, .{ .world = transform }, null);
        return true;
    }

    /// A model's render group, for a system that places its own instances
    /// (the fishery's fish). Null when the model is missing.
    pub fn groupOf(self: *Library, key: Text) !?*draw.Group {
        return if (try self.get(key)) |asset| asset.group else null;
    }

    /// The Blender bridge parts (terrain.BridgePart), all or none: false
    /// leaves the terrain drawing them in code.
    fn bridgeModels(self: *Library, m: anytype) !bool {
        const terrain = @import("terrain.zig");
        for (std.enums.values(terrain.BridgePart)) |part| {
            if (try self.get(part.key()) == null) return false;
        }
        var parts: std.ArrayList(terrain.BridgePlaced) = .empty;
        defer parts.deinit(self.a);
        try terrain.bridgeParts(self.a, m, &parts);
        for (parts.items) |p| _ = try self.placeFixed(p.part.key(), p.world);
        return true;
    }

    pub fn previewLot(self: *Library, row: scenery.Row) !void {
        const key = places.key(&self.index, row) orelse return;
        const asset = try self.get(key) orelse return;
        const p = places.place(row, asset.extent);
        const transform = bounds.world(p.position, p.yaw, p.scale);
        const sphere = bounds.Sphere.transformed(asset.extent, transform);
        if (self.view.sees(sphere)) try self.batch.place(asset.group, .{ .world = transform }, sphere, false);
    }

    fn landmark(self: *Library, row: scenery.Row, live: bool) !bool {
        if (row.kind == .pad and row.variant == landmarks.construction) {
            // The Blender frame is modeled on a unit lot (tools/blender/props).
            const frame = (try self.get("camp/construction_frame")) orelse return false;
            try self.permanent(frame, .{ .world = bounds.world(.{ row.x, row.y, row.z }, row.yaw, .{ row.width, row.height, row.depth }) }, null);
            return true;
        }
        const key = places.key(&self.index, row) orelse return false;
        const asset = (try self.get(key)) orelse return false;
        const p = places.place(row, asset.extent);
        const foliage = bounds.Foliage.from(row);
        const instance: draw.Instance = if (foliage) |tree|
            treeInstance(row, p, tree)
        else if (row.kind == .low_plant)
            treeInstance(row, p, .sized(row))
        else
            .{ .world = bounds.world(p.position, p.yaw, p.scale) };
        try self.permanent(asset, instance, foliage);
        self.fixed.items[self.fixed.items.len - 1].root = rootOf(row);
        if (live and (std.mem.eql(u8, key, "buildings/helipad") or std.mem.eql(u8, key, "buildings/balloon_field"))) return true;
        if (places.docked(row, key)) |dock| {
            if (try self.get(dock.name)) |craft| {
                const dp = dock.placement;
                try self.permanent(craft, .{ .world = bounds.world(dp.position, dp.yaw, dp.scale) }, null);
            }
        }
        return true;
    }

    pub fn roomTime(self: *Library, inside: bool, seconds: f32) void {
        // Forget the old cast when leaving, even if no simulation tick
        // elapses between walking out and going back through the same door.
        if (!inside and self.room_staff.lot != null) {
            self.room_staff = .{};
            self.room_guests.clear();
        }
        self.room_dt = if (inside) seconds else 0;
    }

    /// Entity handles can repeat when a new park takes over the same renderer.
    /// Retain the uploaded models and discard all park-specific state.
    pub fn resetPark(self: *Library) void {
        self.bridges.ready = false;
        self.fixed.clearRetainingCapacity();
        self.spheres.clearRetainingCapacity();
        self.sliding.clearRetainingCapacity();
        self.cabins.clearRetainingCapacity();
        self.scenery_models = 0;
        self.resetView();
    }

    fn clearHerd(self: *Library) void {
        if (self.herd.count() == 0) return;
        var animals = self.herd.valueIterator();
        while (animals.next()) |a| a.far.reset(self.a);
        self.herd.clearRetainingCapacity();
    }

    /// A camera survey starts each still from the same pose and LOD history
    /// as a fresh visit, retaining static objects and uploaded art.
    pub fn resetView(self: *Library) void {
        self.roomTime(false, 0);
        self.owner_motion = .{};
        for (self.fixed.items) |*obj| {
            obj.distant = false;
            obj.close = false;
            obj.clustered = false;
            obj.smallest = false;
            obj.flat = false;
        }
        self.titan = .{ .generation = 0, .last = 0 };
        self.clearHerd();
        if (self.crowd.count() != 0) self.crowd.clearRetainingCapacity();
        if (self.stock.count() != 0) self.stock.clearRetainingCapacity();
        self.axles.clearRetainingCapacity();
    }

    /// Rebuild only placements when the world changes. Return true when the
    /// terrain mesh needs to provide fallback fence sections and gates.
    pub fn rebuild(self: *Library, mesh: *geo.Mesh, sim: *const Simulation) !bool {
        if (!@import("rendering/host.zig").page) {
            self.batch.terrain.pending = false;
            mesh.terrain_cache = &self.batch.terrain;
        }
        self.bridges.ready = false;
        self.fixed.clearRetainingCapacity();
        self.spheres.clearRetainingCapacity();
        self.sliding.clearRetainingCapacity();
        self.scenery_models = 0;
        for (sim.scenery.rows) |row| {
            if (try self.landmark(row, sim.catalog != null)) {
                self.scenery_models += 1;
            } else if (sim.catalog != null) {
                try landmarks.addPark(mesh, &.{row});
            } else try landmarks.add(mesh, &.{row});
        }
        // Load the rigged people with the park, not as the first one walks up.
        if (@import("rendering/host.zig").godot) {
            for (rigged_types) |type_id| _ = try self.riggedModel(type_id);
        }
        self.bridge_models = try self.bridgeModels(&park.world.get().map);
        mesh.bridge_models = self.bridge_models;
        for (places.fence_keys) |key| {
            if (try self.get(key) == null) return true;
        }
        try places.fences(&park.world.get().map, self, mesh);
        return false;
    }

    /// Bring the drawn trees and low plants in line with the park's, when nothing else that
    /// `rebuild` places has changed. Those that stay keep their level of
    /// detail. False when one has no model and `rebuild` must draw it.
    pub fn replant(self: *Library, sim: *const Simulation) !bool {
        const zone = park.trace.zone(@src(), "Replant");
        defer zone.end();
        var wanted: std.AutoHashMapUnmanaged(Root, u32) = .empty;
        defer wanted.deinit(self.a);
        try wanted.ensureTotalCapacity(self.a, @intCast(sim.scenery.rows.len));
        for (sim.scenery.rows, 0..) |row, i| {
            const root = rootOf(row) orelse continue;
            const key = places.key(&self.index, row) orelse return false;
            if (try self.get(key) == null) return false;
            wanted.putAssumeCapacity(root, @intCast(i));
        }
        var i: usize = 0;
        while (i < self.fixed.items.len) {
            const root = self.fixed.items[i].root orelse {
                i += 1;
                continue;
            };
            if (wanted.remove(root)) i += 1 else {
                self.uproot(i);
                self.scenery_models -= 1;
            }
        }
        if (wanted.count() == 0) return true;
        // In the order of the rows, so the picture never depends on a hash.
        for (sim.scenery.rows, 0..) |row, at| {
            const root = rootOf(row) orelse continue;
            if (wanted.get(root) != @as(u32, @intCast(at))) continue;
            if (try self.landmark(row, sim.catalog != null)) self.scenery_models += 1;
        }
        self.browse(sim);
        return true;
    }

    const Root = [4]u32;
    fn rootOf(row: scenery.Row) ?Root {
        return if (row.kind.grows()) .{ @bitCast(row.x), @bitCast(row.y), @bitCast(row.z), @bitCast(row.height) } else null;
    }

    /// Take a fixed model out. The last one moves into its place.
    fn uproot(self: *Library, i: usize) void {
        const last = self.fixed.items.len - 1;
        const moved = self.spheres.items[last / bounds.lanes].get(last % bounds.lanes);
        self.spheres.items[i / bounds.lanes].set(i % bounds.lanes, moved);
        _ = self.fixed.swapRemove(i);
        if (last % bounds.lanes == 0) _ = self.spheres.pop();
    }

    /// The next color and shadow passes will share the same leaf cover.
    /// Update only instance fields on the pasture clock, leaving uploaded
    /// geometry and every other placement intact.
    pub fn browse(self: *Library, sim: *const Simulation) void {
        const pop = if (sim.population) |*p| p else return;
        const m = &park.world.get().map;
        for (self.fixed.items) |*obj| {
            const tree = obj.foliage orelse continue;
            const c = m.cellOf(tree.base[0], tree.base[2]);
            if (!m.inBounds(c.x, c.z)) continue;
            const state = @import("../game/wildlife/wild_plants.zig").damage(&pop.herd, @intCast(m.index(c.x, c.z)));
            obj.instance.look = .{ state[0], state[1], 1 / tree.height, 0 };
        }
    }

    pub fn begin(self: *Library, cam: gpu.Camera, focus: Vec, distance: f32, seconds: f64, tracking: bool) !void {
        self.in_cab = distance == 0;
        const quality = cam.details[1];
        const direction = cam.sunlight[0..3].*;
        self.batch.light = @import("sun.zig").Light.directed(cam.eye, focus, distance, direction, cam.graphics[0]);
        if (cam.sunlight[3] == 0) self.batch.light.bias = 0;
        self.seconds = seconds;
        self.owner_frame = null;
        self.view = bounds.View.from(cam);
        self.residents = @splat(0);
        self.rigged = 0;
        self.rigged_cut2 = riggedCut(self.rigged_near.items, rigged_cap[@intFromFloat(std.math.clamp(cam.details[1], 0, 3))]);
        self.rigged_near.clearRetainingCapacity();
        self.batch.reset(@floatCast(seconds));
        if (focus[1] < -60) return;
        if (cam.fog_start < cam.fog_end) try self.castBridges(); // Exclude the title stage.
        // Eight rows' spheres a step (`sees8` and the rest answer as the
        // one-sphere tests do), then only the rows that are drawn or cast.
        for (self.spheres.items, 0..) |block, at| {
            const first = at * bounds.lanes;
            const rows = self.fixed.items[first..@min(first + bounds.lanes, self.fixed.items.len)];
            const seen = self.view.sees8(block);
            // A crown just behind the camera can still shade the path
            // ahead. Bound the reach toward the ground by the sun angle.
            var cast = ~seen & self.batch.light.covers8(block);
            if (cast != 0) cast &= self.view.sees8(@import("sun.zig").shade8(direction, block));
            var drawn = seen;
            if (quality < 1) drawn &= ~@as(u8, @bitCast(@as(bounds.Lane, self.view.coverage8(block)) < bounds.each(0.002)));
            var left = (drawn | cast) & @as(u8, 0xff) >> @intCast(bounds.lanes - rows.len);
            while (left != 0) : (left &= left - 1) {
                const lane: u3 = @intCast(@ctz(left));
                const obj = &rows[lane];
                const visible = seen >> lane & 1 != 0;
                var instance = obj.instance;
                const group = if (obj.foliage != null and instance.look[1] == 1) blk: {
                    const size = geo.sub(obj.asset.extent.max, obj.asset.extent.min);
                    for (size, 0..) |scale, axis| {
                        for (0..3) |k| instance.world[axis * 4 + k] *= scale;
                    }
                    instance.look = @splat(0);
                    // The Blender snag (tools/blender/props) is in the same
                    // unit space as the code one, which stays the fallback.
                    if (self.dead_tree == null) self.dead_tree = if (try self.get("camp/dead_snag")) |dead| dead.group else null;
                    if (self.dead_tree) |dead| break :blk dead;
                    if (self.snag == null) self.snag = try @import("wild_cover.zig").snag(&self.batch);
                    break :blk self.snag.?;
                } else obj.group(&self.view);
                if (!visible) {
                    try group.offscreen.append(self.a, instance);
                    continue;
                }
                if (obj.foliage) |fo| {
                    instance.look[3] = fo.fadeTo(cam.eye, focus, distance, tracking);
                    const radius = std.math.clamp(fo.height * 0.105, 0.28, 1.2);
                    try self.groundContact(fo.base, radius, 0.48 * (1 - instance.look[3]));
                }
                const error_m = obj.asset.scenery_error_m;
                if (error_m > 0) obj.distant = distant_scenery.distant(&self.view, obj.sphere, error_m, obj.distant);
                const coarse = if (group == obj.asset.cluster) obj.flat else error_m > 0 and obj.distant;
                if (obj.far_error_m > 0) obj.smallest = distant_scenery.smallest(&self.view, obj.sphere, obj.far_error_m, obj.smallest);
                try self.batch.placeLevel(group, instance, obj.sphere, if (obj.smallest) 2 else @intFromBool(coarse));
            }
        }
        self.actor_start = self.batch.triangles;
    }

    pub fn counts(self: *const Library) void {
        std.debug.print("MODELS loaded={d} textures={d} failed={d} scenery={d} fixed={d} guests={d} staff={d} dinos={d} stock={d} vehicles={d} visible={d} triangles={d} draws={d} shadow_only={d} shadow_size={d}\n", .{
            self.batch.groups.items.len,                           self.textures.count(), self.failures,     self.scenery_models,    self.fixed.items.len,
            self.residents[0],                                     self.residents[1],     self.residents[2], self.residents[3],      self.residents[4],
            self.batch.visible.items.len - self.batch.shadow_only, self.batch.triangles,  self.batch.calls,  self.batch.shadow_only, self.batch.shadow_size,
        });
    }

    // Key motion by the slot, reset on a new lifetime and bound the cache by
    // pool capacity. A park with many years of admissions never retains old
    // visitors. The margin at the frame edge warms gait before drawing.
    pub fn passenger(self: *Library, h: Entities.Handle, style: people.Style, base: Vec, yaw: f32) !bool {
        return self.drawPerson(h, style, base, yaw, 0, true);
    }
    pub fn person(self: *Library, h: Entities.Handle, style: people.Style, base: Vec, yaw: f32, speed: f32) !bool {
        return self.drawPerson(h, style, base, yaw, speed, false);
    }
    fn drawPerson(self: *Library, h: Entities.Handle, style: people.Style, base: Vec, yaw: f32, speed: f32, fixed: bool) !bool {
        var name: [32]u8 = undefined;
        const asset = (try self.get(try std.fmt.bufPrint(&name, "people/{d}", .{style.type_id}))) orelse return false;
        const staff = h.kind == .staff;
        self.residents[@intFromBool(staff)] += 1;
        const key = h.index * 2 + @as(u32, @intFromBool(staff));
        const entry = try self.crowd.getOrPut(self.a, key);
        const p = entry.value_ptr;
        if (!entry.found_existing or p.generation != h.generation) p.* = .{ .generation = h.generation, .base = base };
        const moved = std.math.hypot(base[0] - p.base[0], base[2] - p.base[2]);
        if (fixed or self.seconds - p.motion.last_s > 0.5) p.motion = .{};
        const gait = p.motion.gait(asset.person, style, speed, if (fixed) 0 else moved, @floatCast(self.seconds));
        p.base = base;
        if (try self.riggedPerson(p, style, base, yaw, fixed)) return true;
        try self.placePerson(asset, style, base, bounds.world(base, yaw, style.scale), gait, &p.distant);
        return true;
    }

    /// Draw a person near the camera with a skeleton when their type
    /// has a rigged model. Standing gestures, sitting and lying down stay with
    /// the crowd's shader poses, as do passengers. Only the Godot host's
    /// shader paints a skinned person, so the SDL viewer and browser keep the crowd.
    fn riggedPerson(self: *Library, p: *Person, style: people.Style, base: Vec, yaw: f32, fixed: bool) !bool {
        p.rigged = p.rigged and !fixed;
        if (!@import("rendering/host.zig").godot or fixed) return false;
        if (std.mem.indexOfScalar(u8, &rigged_types, style.type_id) == null) return false;
        const level: usize = @intFromFloat(std.math.clamp(self.view.quality, 0, 3));
        const pace = p.motion.pace;
        const pose = (@as(u32, @intFromFloat(@max(0, style.look[1]))) >> 6) & 15;
        const gesture = pose != 0 and pace < 0.3;
        const eye = self.view.eye;
        const keep: f32 = if (p.rigged) 1.1 else 1;
        const reach = rigged_radius[level] * keep;
        const d2 = (eye[0] - base[0]) * (eye[0] - base[0]) + (eye[1] - base[1]) * (eye[1] - base[1]) + (eye[2] - base[2]) * (eye[2] - base[2]);
        const candidate = !gesture and d2 < reach * reach;
        if (!candidate) {
            p.rigged = false;
            return false;
        }
        // People out of view or under the camera are left to the crowd's
        // own culling (and its off-screen shadows): they neither use a
        // skeleton nor count toward the nearest.
        const near: f32 = if (style.look[1] >= @import("occupants.zig").beside_camera) 0.36 else 0.85;
        const dx = eye[0] - base[0];
        const dz = eye[2] - base[2];
        const sphere = bounds.Sphere{ .center = base, .radius = 3 };
        if ((dx * dx + dz * dz < near * near and eye[1] >= base[1] - 0.15 and eye[1] < base[1] + 2.15 * style.scale[1]) or !self.view.sees(sphere)) return false;
        try self.rigged_near.append(self.a, d2);
        // People are drawn in entity order, so the cap alone would go to
        // whoever comes first. Last frame's distances give the nearest.
        p.rigged = d2 <= self.rigged_cut2 * keep * keep and self.rigged < rigged_cap[level];
        if (!p.rigged) return false;
        const asset = (try self.riggedModel(style.type_id)) orelse {
            p.rigged = false;
            return false;
        };
        const body = asset.crowd_body orelse return false;
        // A motion-captured walk on the crowd's own phase and stride, so the
        // steps match the crowd's and the feet carry on through the switch.
        // Children and seniors walk as their age, wide builds as heavier
        // people, and the gait seed picks the actor.
        const kind: crowd_gait.Kind = switch (style.type_id) {
            8, 9 => .child,
            10, 11 => .senior,
            else => if (style.scale[0] > 1.12 * style.scale[1]) .heavy else .adult,
        };
        const seed = (@as(u32, @intFromFloat(@max(0, style.look[0]))) >> 7) & 15;
        var palette: [data.max_bones]Mat = undefined;
        const skin = palette[0..body.count];
        body.pose(crowd_gait.Body.walker(kind, seed), p.motion.phase, p.motion.stride, skin);
        self.rigged += 1;
        try self.batch.poseAs(.rigged_person, asset.group, .{
            .world = bounds.world(base, yaw, style.scale),
            .look = style.look,
        }, skin, sphere, 0);
        return true;
    }

    /// The squared distance of the `cap`-th nearest candidate, or infinity
    /// when all of them fit. Reorders `near`.
    fn riggedCut(near: []f32, cap: usize) f32 {
        if (near.len <= cap) return std.math.inf(f32);
        std.mem.sortUnstable(f32, near, {}, std.sort.asc(f32));
        return near[cap - 1];
    }

    fn placePerson(self: *Library, asset: *const Asset, style: people.Style, base: Vec, transform: Mat, gait: data.Vec4, distant: ?*bool) !void {
        // A guest can step right into a ground-level camera. Exclude
        // the whole body at that range, including the hands and hat.
        const eye = self.view.eye;
        const dx = eye[0] - base[0];
        const dz = eye[2] - base[2];
        const near: f32 = if (style.look[1] >= @import("occupants.zig").beside_camera) 0.36 else 0.85;
        if (dx * dx + dz * dz < near * near and eye[1] >= base[1] - 0.15 and eye[1] < base[1] + 2.15 * style.scale[1]) return;
        const sphere = bounds.Sphere{ .center = base, .radius = 3 };
        if (self.view.sees(sphere)) {
            // Indoor visitors have no distance cache and keep full detail.
            // Scale the rest-pose error for the visitor's height and build.
            if (distant) |far| {
                const scale = @max(style.scale[0], style.scale[1], style.scale[2]);
                far.* = asset.scenery_error_m > 0 and distant_scenery.distant(&self.view, sphere, asset.scenery_error_m * scale, far.*);
            }
            try self.batch.place(asset.group, .{
                .world = transform,
                .kind = .person,
                .gait = gait,
                .look = style.look,
            }, sphere, if (distant) |far| far.* else false);
        }
    }

    // The reserve draws equipment before the player. Sample once and hand
    // exactly the same pose to the tool attachments and the shadow pass.
    pub fn prepareOwner(self: *Library, base: Vec, yaw: f32, p: *const Owner, reserve: bool, task: player.Action) !?player.Equipment {
        if (self.owner_frame) |frame| return frame.equipment;
        const asset = try self.get(if (reserve) "assets/people/owner" else "assets/people/owner_park") orelse return null;
        const rig = asset.owner_rig orelse return null;
        const terrain = if (p.mode == .foot and !p.swimming and !p.under_deck) &park.world.get().map else null;
        var preview = player.State{};
        const state = if (p.active()) &self.owner_motion else &preview;
        const skin = self.owner_palette[0..rig.bones.len];
        const gear = rig.sample(state, p, base, yaw, self.seconds, task, terrain, skin);
        self.owner_frame = .{
            .asset = asset,
            .transform = bounds.world(base, state.heading, @splat(1)),
            .equipment = gear,
        };
        return gear;
    }

    pub fn owner(self: *Library, base: Vec, yaw: f32, p: *const Owner, reserve: bool, mud: f32) !bool {
        defer self.owner_frame = null;
        const sphere = bounds.Sphere{ .center = base, .radius = 3 };
        // Load the owner's model before the view test, so turning toward him
        // or stepping into walk mode does not load it inside a frame.
        _ = try self.get(if (reserve) "assets/people/owner" else "assets/people/owner_park");
        if (!self.view.sees(sphere)) return true;
        _ = try self.prepareOwner(base, yaw, p, reserve, .{}) orelse return false;
        const frame = self.owner_frame.?;
        const skin = self.owner_palette[0..frame.asset.owner_rig.?.bones.len];
        try self.batch.pose(frame.asset.group, .{ .world = frame.transform, .look = .{ 0, mud, 0, 0 } }, skin, sphere, false);
        return true;
    }

    pub fn furnishing(self: *Library, key: Text, transform: Mat) !bool {
        return self.tinted(key, transform, @splat(1));
    }

    /// A furnishing whose paint is multiplied by `tint` (litter colors).
    pub fn tinted(self: *Library, key: Text, transform: Mat, tint: @FieldType(draw.Instance, "tint")) !bool {
        const asset = try self.get(key) orelse return false;
        const sphere = bounds.Sphere.transformed(asset.extent, transform);
        if (self.view.sees(sphere)) try self.batch.place(asset.group, .{ .world = transform, .tint = tint }, sphere, false);
        return true;
    }

    pub fn room(self: *Library, sim: *const Simulation, layout: *const @import("../game/buildings/rooms.zig").Layout, origin: Vec) !bool {
        var name: [resources.max_name]u8 = undefined;
        // A venue's theme changes its room art. Doors, seating, fixtures
        // and routes use the same floor plan in all three designs.
        const suffix: Text = switch (sim.buildings.get(sim.owner.lot).?.food_theme) {
            .juniper => "",
            .tidewater => "_tidewater",
            .orchard => "_orchard",
        };
        if (!try self.furnishing(try std.fmt.bufPrint(&name, "art/room_{s}{s}", .{ layout.key, suffix }), bounds.world(origin, 0, @splat(1)))) return false;
        for (layout.fixtures) |fixture| {
            const t = fixture.xf;
            const transform: Mat = .{
                t[0],             t[1],              t[2],              0,
                t[3],             t[4],              t[5],              0,
                t[6],             t[7],              t[8],              0,
                t[9] + origin[0], t[10] + origin[1], t[11] + origin[2], 1,
            };
            _ = try self.furnishing(try std.fmt.bufPrint(&name, "art/{s}", .{fixture.key}), transform);
        }
        // Each block includes the 22 cm walking margin on all four sides.
        // Restore the soft floor contacts of the shipping room renderer.
        for (layout.blocks) |block| {
            const center = geo.add(origin, .{ @floatCast((block[0] + block[2]) * 0.5), 0.026, @floatCast((block[1] + block[3]) * 0.5) });
            const x: f32 = @floatCast(@max(0, block[2] - block[0] - 0.44) * 0.42 + 0.24);
            const z: f32 = @floatCast(@max(0, block[3] - block[1] - 0.44) * 0.42 + 0.24);
            try self.shade(bounds.world(center, 0, .{ x, 1, z }), @sqrt(x * x + z * z), 0.45, .{ x, z, 0, 0 });
        }
        for (layout.posts) |post| try self.contact(geo.add(origin, .{ @floatCast(post.x), 0, @floatCast(post.z) }), 1);
        try self.room_staff.draw(self, sim, layout, origin, self.room_dt);
        for (self.room_guests.frame(sim, layout, self.room_dt)) |guy| {
            const style = guy.style;
            const asset = (try self.get(try std.fmt.bufPrint(&name, "people/{d}", .{style.type_id}))) orelse continue;
            self.residents[0] += 1;
            const base = geo.add(origin, guy.at);
            if (guy.recline == 0 and @abs(guy.at[1]) < 0.1) try self.contact(base, style.scale[1]);
            const transform = guy.transform(base);
            try self.placePerson(asset, style, base, transform, .{ guy.gait[0], guy.gait[1], asset.person.mid_z, asset.person.arm_x }, null);
        }
        return true;
    }

    pub fn crate(self: *Library, base: Vec, yaw: f32) !bool {
        if (self.view.distance2(base) > 160 * 160) return true;
        return self.furnishing("outpost/supply_crate", bounds.world(base, yaw, @splat(1)));
    }

    pub fn balloon(self: *Library, base: Vec) !bool {
        const asset = (try self.get("environment/balloon")) orelse return false;
        const transform = bounds.world(base, 0, .{ 1, 1, 1 });
        const sphere = bounds.Sphere.transformed(asset.extent, transform);
        if (self.view.sees(sphere)) try self.batch.place(asset.group, .{ .world = transform }, sphere, false);
        self.residents[4] += 1;
        return true;
    }

    pub fn guestAt(self: *Library, sim: *const Simulation, i: usize, base: Vec, yaw: f32, speed: f32) !bool {
        const h = sim.population.?.registry.handle(.guest, i) orelse return false;
        return self.person(h, people.guest(sim, i), base, yaw, speed);
    }

    // Contact is independent of direct sunlight, including on Low. One
    // instanced translucent quad serves feet, tree roots and furniture.
    fn shade(self: *Library, matrix: Mat, radius: f32, opacity: f32, box: data.Vec4) !void {
        const sphere = bounds.Sphere{ .center = matrix[12..15].*, .radius = radius };
        if (!self.view.sees(sphere) or opacity < 0.01) return;
        if (self.foot_shadow == null) self.foot_shadow = try contactMesh(&self.batch);
        try self.batch.place(self.foot_shadow.?, .{
            .world = matrix,
            .kind = .contact,
            .tint = .{ 1, 1, 1, opacity },
            .look = box,
        }, sphere, false);
    }

    fn contact(self: *Library, base: Vec, scale: f32) !void {
        const radius = 0.45 * scale;
        const center = geo.add(base, .{ 0, 0.035, 0 });
        try self.shade(bounds.world(center, 0, .{ radius, 1, radius }), radius, 0.38, @splat(0));
    }

    // Match the ground tangent under each contact. Bound height queries
    // to nearby objects and taper out before the far pose takes over.
    fn groundContact(self: *Library, base: Vec, radius: f32, strength: f32) !void {
        const distance2 = self.view.distance2(base);
        if (distance2 >= 60 * 60 or strength < 0.01) return;
        const fade = std.math.clamp((60 * 60 - distance2) / (60 * 60 - 40 * 40), 0, 1);
        const m = &park.world.get().map;
        const x = base[0];
        const z = base[2];
        const y: f32 = @floatCast(m.roadY(x, z));
        const lift = std.math.clamp(1 - (base[1] - y - 0.03) / radius, 0, 1);
        if (lift == 0) return;
        var matrix = bounds.world(.{ x, y + 0.026, z }, 0, .{ radius, 1, radius });
        matrix[1] = @floatCast((m.roadY(x + radius, z) - m.roadY(x - radius, z)) * 0.5);
        matrix[9] = @floatCast((m.roadY(x, z + radius) - m.roadY(x, z - radius)) * 0.5);
        try self.shade(matrix, radius * 1.5, strength * lift * fade, @splat(0));
    }

    // A map edit invalidates the whole static deck. Build the small
    // caster list only on demand, including when enabling shadows while
    // paused. Low, indoor views and night skip all geometry and GPU work.
    fn castBridges(self: *Library) !void {
        if (self.batch.light.bias == 0) return;
        if (!self.bridges.ready) try self.bridges.rebuild(self.a, &park.world.get().map, self.bridge_models);
        for (self.bridges.shapes.items) |shape| {
            if (!self.batch.light.covers(shape.sphere)) continue;
            if (self.beam == null) self.beam = try beamMesh(&self.batch);
            try self.beam.?.offscreen.append(self.a, .{ .world = shape.world });
        }
    }

    fn beamMesh(batch: *draw.Batch) !*draw.Group {
        var verts: [8]data.Vertex = undefined;
        for (&verts, 0..) |*v, i| {
            const p = Vec{ if (i & 1 == 0) -0.5 else 0.5, if (i & 2 == 0) -0.5 else 0.5, if (i & 4 == 0) -0.5 else 0.5 };
            v.* = .{ .position = p, .normal = geo.unit(p) };
        }
        // The sun is above the deck. With two-sided depth writes the
        // sides and underside cover its silhouette. Leave out the top
        // to keep the filtered shadow map off the walking surface.
        const indices = [_]u32{
            0, 1, 5, 0, 5, 4,
            0, 2, 3, 0, 3, 1,
            4, 5, 7, 4, 7, 6,
            0, 4, 6, 0, 6, 2,
            1, 3, 7, 1, 7, 5,
        };
        return batch.model(&.{
            .vertices = &verts,
            .indices = &indices,
            .surfaces = &.{.{ .first = 0, .count = indices.len }},
            .min = @splat(-0.5),
            .max = @splat(0.5),
        }, &.{.{}});
    }

    fn contactMesh(batch: *draw.Batch) !*draw.Group {
        var verts: [4]data.Vertex = undefined;
        for (&verts, 0..) |*v, i| {
            const x: f32 = if (i & 1 == 0) -1 else 1;
            const z: f32 = if (i & 2 == 0) -1 else 1;
            v.* = .{ .position = .{ x, 0, z }, .normal = .{ 0, 1, 0 }, .uv = .{ x, z } };
        }
        const indices = [_]u32{ 0, 2, 1, 1, 2, 3 };
        return batch.model(&.{
            .vertices = &verts,
            .indices = &indices,
            .surfaces = &.{.{ .first = 0, .count = indices.len, .alpha_mode = .BLEND }},
            .min = .{ -1, 0, -1 },
            .max = .{ 1, 0, 1 },
        }, &.{.{}});
    }

    pub fn guest(self: *Library, sim: *const Simulation, i: usize, base: Vec, row: []const f64) !bool {
        // Warm the gait just outside the existing three-metre draw bound.
        // Distant visitors need no style, model, animation or contact work.
        if (!self.view.sees(.{ .center = base, .radius = 6 })) {
            self.residents[0] += 1;
            return true;
        }
        const h = sim.population.?.registry.handle(.guest, i) orelse return false;
        const speed = std.math.hypot(row[g.SX] - row[g.PX], row[g.SZ] - row[g.PZ]) * 15;
        const style = people.guest(sim, i);
        if (!try self.person(h, style, base, @floatCast(row[g.SYAW]), if (speed > 12) 0 else @floatCast(speed))) return false;
        try self.contact(base, style.scale[1]);
        return true;
    }

    pub fn worker(self: *Library, h: Entities.Handle, e: *const Entities.Entity, base: Vec, yaw: f32, moving: bool) !bool {
        const style = people.worker(e.role, if (e.number == 0) h.index else e.number);
        if (moving) {
            if (!try self.person(h, style, base, yaw, @floatCast(std.math.hypot(e.vx, e.vz)))) return false;
        } else if (!try self.passenger(h, style, base, yaw)) return false;
        try self.contact(base, style.scale[0]);
        return true;
    }

    /// The story giant is outside the ordinary population. Keep a separate
    /// pose clock per visit so it cannot inherit a living tyrannosaur's stride.
    pub fn moby(self: *Library, m: *const @import("../game/missions/moby.zig").Moby, base: Vec) !bool {
        const asset = (try self.get(dinosaur_dir ++ "tyrannosaur")) orelse return false;
        const rig = asset.rig orelse return false;
        const size = 10.2 / @max(0.1, rig.head_height);
        const transform = bounds.world(base, @floatCast(m.yaw), @splat(@floatCast(size)));
        var sphere = bounds.Sphere.transformed(asset.extent, transform);
        sphere.radius *= 1.6;
        self.residents[2] += 1;
        if (!self.view.sees(sphere)) return true;

        const a = &self.titan;
        if (a.generation != m.visits or self.seconds < a.last or self.seconds - a.last > 1) {
            a.* = .{ .generation = m.visits, .last = self.seconds };
            if (m.mode == .dying) a.state.fall = @min(1, @as(f64, @floatFromInt(m.age)) / 15 * 1.2);
        }
        var palette: [data.max_bones]Mat = undefined;
        const skin = palette[0..rig.bones.len];
        rig.sample(&a.state, .{
            .dt = self.seconds - a.last,
            .position = base,
            .heading = m.yaw,
            .size = size,
            .walk = 4.5,
            .speed = m.speed,
            .action = if (m.mode == .dying) .dead else .idle,
            .map = &park.world.get().map,
            .near = self.view.distance2(base) < 150 * 150,
        }, skin);
        a.last = self.seconds;
        try self.batch.pose(asset.group, .{ .world = transform, .tint = .{ 2.3, 2.5, 3, 1 } }, skin, sphere, false);
        return true;
    }

    pub fn flight(self: *Library, bird: @import("wild_wings.zig").Flight) !bool {
        if (bird.kind == .quetzalcoatlus) return self.flyer(bird);
        const key: Text = "wildlife/vulture";
        const transform = bird.transform();
        const radius: f32 = if (bird.kind == .vulture) 1.6 else 6.2;
        const sphere = bounds.Sphere{ .center = bird.position, .radius = radius * bird.scale };
        if (bird.kind == .quetzalcoatlus) self.residents[2] += 1;
        // Load the model while the bird is still out of view: a first load
        // inside a frame stalls it (about 155 ms in the cloud, 2026-12-20).
        const asset = (try self.get(key)) orelse return false;
        if (!self.view.sees(sphere)) return true;
        const palette = bird.joints();
        try self.batch.pose(asset.group, .{ .world = transform }, &palette, sphere, false);
        return true;
    }

    /// A Quetzalcoatlus in the air: the same rigged model that walks, its
    /// wings opened by the rig's gliding pose (Matt, 2026-12-20).
    fn flyer(self: *Library, bird: @import("wild_wings.zig").Flight) !bool {
        // Loaded while out of view, as the walking animals are.
        const asset = (try self.get(dinosaur_dir ++ "pterosaur")) orelse return false;
        const rig = asset.rig orelse return false;
        if (rig.glide == null) return false;
        self.residents[2] += 1;
        const transform = bird.transform();
        const sphere = bounds.Sphere{ .center = bird.position, .radius = 6.2 * bird.scale };
        if (!self.view.sees(sphere)) return true;
        var palette: [data.max_bones]Mat = undefined;
        const skin = palette[0..rig.bones.len];
        rig.fly(bird.stroke, bird.open, skin);
        const level = self.view.skinLevel(self.view.coverage(sphere), 0, 1, asset.group.triangles[2] != 0);
        const diagonal = geo.sub(asset.extent.max, asset.extent.min);
        try self.batch.poseLevel(asset.group, .{
            .world = rig.flightWorld(transform, @TypeOf(bird).lead),
            .tint = hideTint(bird.number),
            .look = .{ std.math.clamp(28 * diagonal[2], 110, 500), 0, 0, 0 },
        }, skin, sphere, level);
        return true;
    }

    pub fn dinosaur(self: *Library, mesh: *geo.Mesh, sim: *const Simulation, i: usize, form: Text, base: Vec, yaw: f32, alpha: f64) !bool {
        var name: [64]u8 = undefined;
        const key = try std.fmt.bufPrint(&name, dinosaur_dir ++ "{s}", .{form});
        const asset = (try self.get(key)) orelse return false;
        const rig = asset.rig.?;
        const population = &sim.population.?;
        const h = population.registry.handle(.dinosaur, i) orelse return false;
        const d = population.herd.kernel.dinoRow(i);
        const growth = population.herd.plans[i].growth;
        const size = dino.sizeOf(d, growth);
        if (!(size > 0 and growth.scale > 0 and d.walk > 0)) return false;
        self.residents[2] += 1;
        const transform = bounds.world(base, yaw, @splat(@floatCast(size)));
        var sphere = bounds.Sphere.transformed(asset.extent, transform);
        // Use rest-pose length for detail selection so turning the same
        // animal through its widest world-space box cannot switch levels.
        const diagonal = geo.sub(asset.extent.max, asset.extent.min);
        const radius = 0.5 * @sqrt(geo.dot(diagonal, diagonal)) * @as(f32, @floatCast(size));
        const diameter = self.view.coverage(.{ .center = sphere.center, .radius = radius });
        sphere.radius *= 1.6;
        if (!self.view.sees(sphere)) return true;
        const entry = try self.herd.getOrPut(self.a, h.index);
        const a = entry.value_ptr;
        if (!entry.found_existing or a.generation != h.generation or self.seconds < a.last or self.seconds - a.last > 1) {
            if (entry.found_existing) a.far.reset(self.a);
            a.* = .{ .generation = h.generation, .last = self.seconds };
        }
        // The color and shadow passes share the same mesh and animated pose.
        a.skin_level = self.view.skinLevel(diameter, a.skin_level, population.registry.count(.dinosaur), asset.group.triangles[2] != 0);
        // Use the fixed-step clock where a changing pose affects a shot.
        // Only this frame's interpolation lives on the rendering side.
        const shared = sim.survival.poses.start(@intFromFloat(d.number));
        if (shared) |initial| a.state = initial;
        const elapsed = if (shared != null) alpha * @import("../integration/clock.zig").TICK else @max(0, self.seconds - a.last);
        const range2 = self.view.distance2(base);
        const near = shared != null or (range2 < 70 * 70 and !(self.view.quality < 1 and diameter < 0.1));
        var input = @import("wild_pose.zig").inputs(sim, i, base, yaw, elapsed, near);
        input.swim_seconds = self.seconds;
        input.alpha = alpha;
        self.sniff.pose(i, &input);
        input.distant = !near and range2 > 160 * 160;
        var palette: [data.max_bones]Mat = undefined;
        const due = if (input.distant and population.herd.plans[i].impact.flinch == 0)
            try a.far.due(self.a, d, rig.bones.len, self.view.quality, diameter, a.last, self.seconds)
        else blk: {
            a.far.action = null;
            break :blk true;
        };
        const skin = if (a.far.action == null) palette[0..rig.bones.len] else a.far.skin;
        if (due) {
            rig.sample(&a.state, input, skin);
            a.last = self.seconds;
        }
        if (input.near and sim.catalog != null) try @import("wild_splash.zig").animal(mesh, sim, i, base, yaw, a.state.jaw, self.seconds);
        if (input.near and !input.afloat and a.state.fall > 0.45) {
            // The flank and shoulders take over from the feet. Follow
            // the posed body so the contact slides with the collapse.
            const flank_radius: f32 = @floatCast(size * rig.hip * 0.74);
            for ([_]f32{ 0, 0.75 * rig.neck[0] }) |along| {
                const spine = geo.add(rig.local[0].position, .{ 0, 0, along });
                var at = bounds.point(transform, bounds.point(skin[0], spine));
                at[1] -= @floatCast(size * rig.fallen.local[0].position[1]);
                try self.groundContact(at, flank_radius, @floatCast(0.91 * (a.state.fall - 0.45)));
            }
        } else if (input.near and !input.afloat and a.state.planted > 0) {
            const scale: f32 = @floatCast(size);
            const pad_radius = std.math.clamp(@as(f32, @floatCast(rig.hip)) * scale * 0.23, 0.13, 0.75);
            for (rig.legs) |leg| {
                var pad = bounds.point(transform, bounds.point(skin[leg.foot], leg.rest));
                pad[1] -= scale * leg.sole;
                try self.groundContact(pad, pad_radius, @floatCast(0.56 * a.state.planted));
            }
        }
        try self.batch.poseLevel(asset.group, .{
            .world = transform,
            .tint = hideTint(@intFromFloat(d.number)),
            // Identify a hide independently of the general skinned path
            // used by the ranger, vehicles and birds.
            .look = .{ std.math.clamp(28 * diagonal[2], 110, 500), 0, 0, 0 },
        }, skin, sphere, a.skin_level);
        return true;
    }

    pub fn livestock(self: *Library, sim: *const Simulation, i: usize, row: *const park.animals.Stock, alpha: f64) !bool {
        // stockPose uses linear interpolation, even across a relocation.
        const at = Vec{ @floatCast(std.math.lerp(row.px, row.x, alpha)), @floatCast(std.math.lerp(row.py, row.y, alpha)), @floatCast(std.math.lerp(row.pz, row.z, alpha)) };
        const goat = row.kind == park.spatial.GOAT;
        // Loaded before the view test, so the first goat or pig to come into
        // view does not stall that frame.
        const asset = (try self.get(if (goat) "environment/goat" else "environment/pig")) orelse return false;
        if (!self.view.sees(.{ .center = at, .radius = 4 })) {
            self.residents[3] += 1;
            return true;
        }
        self.residents[3] += 1;
        const entry = try self.stock.getOrPut(self.a, i);
        const prev = entry.value_ptr;
        if (!entry.found_existing or prev.id != row.number or self.seconds < prev.last)
            prev.* = Stock.start(row, self.seconds);
        var copy = row.*;
        const dead = row.has(park.animals.SF.SF_DEAD);
        // A strike, the played animal's or the AI's: a pig's tusks, a
        // goat rearing to strike with its front hooves.
        const action = sim.population.?.herd.stock.social[i].manual;
        const body = &sim.population.?.herd.stock.bodies[i];
        const tick = @import("../integration/clock.zig").TICK;
        const striking = !dead and action.action == .strike;
        const gore: ?f64 = if (striking and !goat) @import("../game/dinosaurs/animal_control.zig").goreHead(action.remaining + (1 - alpha) * tick) else null;
        if (dead or !copy.has(park.animals.SF.SF_CONTROLLED)) {
            copy.head = prev.head;
        } else if (gore orelse self.sniff.stockHead(i, row.speed)) |head| copy.head = head;
        copy.lie = prev.lie;
        copy.phase = stockPhase(row, sim.population.?.herd.kernel.tune.Stock_YOUNG_SIZE, alpha);
        // Keep the upright basis and ground height. The vertex shader
        // folds each leg and rolls around the rib cage in both passes.
        if (dead) copy.put(park.animals.SF.SF_DEAD, false);
        var o: [park.animals.Animals.INSTANCE]f32 = undefined;
        sim.population.?.herd.kernel.stockPose(&copy, alpha, if (dead) 0 else self.seconds - prev.last, &o);
        prev.head = copy.head;
        prev.lie = copy.lie;
        if (gore orelse self.sniff.stockHead(i, row.speed)) |head| o[18] = @floatCast(head);
        // It lifts its muzzle to bleat or grunt.
        if (!striking and !dead) if (@import("../game/dinosaurs/calls.zig").stockVoice(sim, row, alpha)) |since| {
            o[18] -= @floatCast(0.5 * @sin(std.math.pi * since) + 0.04 * @sin(since * 50) * @sin(std.math.pi * since));
        };
        if (striking and goat) {
            const period = @import("../game/dinosaurs/ecology.zig").StockWeapon.goat_period;
            park.animals.Animals.stockRear(&o, 1 - (action.remaining + (1 - alpha) * tick) / period);
        }
        prev.advance(if (dead) 0 else o[17], dead, self.seconds);
        o[17] = prev.stride.?;
        const sphere = bounds.Sphere{ .center = .{ o[3], o[7], o[11] }, .radius = 2 };
        if (!self.view.sees(sphere)) return true;
        const scale = std.math.hypot(o[0], o[2]);
        // Caught by a Deinosuchus it hangs on its side in the jaws and kicks.
        const held = !dead and action.action == .held;
        const kick: f32 = @floatCast(@sin(self.seconds * 9 + row.number));
        const fall: f32 = if (held) 0.62 + 0.1 * kick else @floatCast(prev.fall);
        if (held) o[16] = @floatCast(@mod(self.seconds * 1.7, 1));
        if (held) o[17] = @max(o[17], 0.7);
        const swim = @import("residents.zig").stockSwim(row, sphere.center, held);
        if (scale > 0 and swim < 1) try self.groundContact(sphere.center, (0.5 + 0.16 * fall) * scale, (0.39 + 0.25 * fall) * (1 - swim));
        // Convert Godot's row-major Transform3D to a column-major mat4.
        var transform: Mat = .{ o[0], o[4], o[8], 0, o[1], o[5], o[9], 0, o[2], o[6], o[10], 0, o[3], o[7], o[11], 1 };
        const distance2 = self.view.distance2(sphere.center);
        if (scale > 0 and swim < 1 and (dead or distance2 < 60 * 60)) {
            const m = &park.world.get().map;
            const x, const y, const z = sphere.center;
            // A captured animal can be in flight or swimming.
            if (@abs(m.roadY(x, z) - y) < 0.12) {
                const r = scale * 0.36;
                // A settled carcass must stay put as the camera retreats.
                const fade: f32 = if (dead) 1 else std.math.clamp((60 * 60 - distance2) / (60 * 60 - 40 * 40), 0, 1);
                const adjust = 0.5 * fade * (1 - swim) / r;
                const dx = (m.roadY(x + r, z) - m.roadY(x - r, z)) * adjust;
                const dz = (m.roadY(x, z + r) - m.roadY(x, z - r)) * adjust;
                Stock.alignToBank(&transform, scale, @floatCast(std.math.clamp(dx, -0.65, 0.65)), @floatCast(std.math.clamp(dz, -0.65, 0.65)));
            }
        }
        try self.batch.place(asset.group, .{
            .world = transform,
            .kind = .livestock,
            .gait = o[16..20].*,
            .look = if (goat) .{ 0.3501, 0.5952, 0.2473, fall } else .{ 0.4088, 0.6132, 0.3637, fall },
            .spare = .{ @intFromFloat(row.number), @bitCast(stockBuild(swim, body.lame, @import("../game/dinosaurs/condition.zig").gaunt(body))) },
        }, sphere, distance2 > 25 * 25);
        return true;
    }

    /// The utility trucks have glass windows (tools/environment/glass_cut.py,
    /// Matt, 2026-12-20) and the carts, ranger jeep and tour truck are open.
    /// Near the camera the driver's cab is furnished as it is for the owner
    /// at the wheel (cockpit.cab).
    pub fn furnishedCab(self: *const Library, role: Role, base: Vec) bool {
        if (@import("cockpit.zig").cab(role) == null) return false;
        return self.view.distance2(base) < cab_reach * cab_reach;
    }

    pub fn vehicle(self: *Library, e: *const Entities.Entity, base: Vec, yaw: f32) !bool {
        return self.vehicleAt(e, base, yaw, .{});
    }

    fn wheelSet(self: *Library, fit: wheels.Fit, chassis: Mat, yaw: f32, handle: ?Entities.Handle, steering: ?f64) !void {
        const base = chassis[12..15].*;
        const far = self.view.coverage(.{ .center = base, .radius = fit.radius }) < 0.012;
        const tire = &self.tires[@intFromBool(far)];
        // Near tires are the Blender tire (tools/blender/props, a unit tire
        // about X like wheels.mesh); far ones and a missing pack keep the
        // lathed code tire.
        if (!far and tire.* == null) {
            if (try self.get("camp/tire")) |asset| tire.* = asset.group;
        }
        if (tire.* == null) {
            var upload = std.heap.ArenaAllocator.init(self.a);
            defer upload.deinit();
            const model = try wheels.mesh(upload.allocator(), far);
            tire.* = try self.batch.model(&model, &.{.{}});
        }
        var pose = wheels.State{ .generation = 0, .previous = base, .heading = yaw };
        if (!far) {
            if (handle) |h| {
                const entry = try self.axles.getOrPut(self.a, h.index);
                if (entry.found_existing and entry.value_ptr.generation == h.generation) pose = entry.value_ptr.*;
                pose.generation = h.generation;
                pose.advance(fit, base, yaw, steering);
                entry.value_ptr.* = pose;
            }
        }
        for (0..4) |i| {
            var matrix = pose.matrix(fit, chassis, i);
            if (!far) {
                // The body leans under acceleration. Allow a short stroke
                // against the road without following a bank into the lake.
                const m = &park.world.get().map;
                var foot = geo.sub(matrix[12..15].*, geo.mul(chassis[4..7].*, fit.radius));
                const c = m.cellOf(foot[0], foot[2]);
                if (m.inBounds(c.x, c.z) and (!m.isWater(c.x, c.z) or m.isDrivable(c.x, c.z))) {
                    const road: f32 = @floatCast(m.roadY(foot[0], foot[2]));
                    const travel = std.math.clamp(road - foot[1], -0.33 * fit.radius, 0.33 * fit.radius);
                    matrix[13] += travel;
                    foot[1] += travel;
                    try self.groundContact(foot, fit.radius * 0.91, 0.64);
                }
            }
            try self.batch.place(tire.*.?, .{ .world = matrix }, .{ .center = matrix[12..15].*, .radius = 1.1 * fit.radius }, false);
        }
    }

    pub fn vehicleAt(self: *Library, e: *const Entities.Entity, base: Vec, yaw: f32, motion: struct {
        spin: f64 = 0,
        doors: f64 = 0,
        cab: bool = false,
        handle: ?Entities.Handle = null,
        steering: ?f64 = null,
        pitch: f32 = 0,
        roll: f32 = 0,
    }) !bool {
        const key = places.vehicleKey(e.role) orelse return false;
        const asset = (try self.get(key)) orelse return false;
        self.residents[4] += 1;
        const p = places.vehicle(base, yaw);
        const transform = wheels.body(p.position, p.yaw, motion.pitch, motion.roll);
        const sphere = bounds.Sphere.transformed(asset.extent, transform);
        if (!self.view.sees(sphere)) return true;
        if (asset.chassis) |fit| try self.wheelSet(fit, transform, p.yaw, motion.handle, motion.steering);
        const palette: ?[3]data.Mat4 = switch (e.role) {
            .helicopter => if (motion.spin > 0) @import("survival_rotor.zig").joints(motion.spin) else null,
            .bus => if (motion.doors > 0) @import("shuttle_doors.zig").joints(motion.doors) else null,
            else => null,
        };
        if (palette) |*skin| {
            try self.batch.pose(asset.group, .{ .world = transform }, skin, sphere, false);
        } else if (motion.cab and (e.role == .maintenance or e.role == .old_truck)) {
            try self.batch.place(asset.group, .{
                .kind = .cab,
                .world = transform,
                .look = @import("cockpit.zig").windows(e.role),
            }, sphere, false);
        } else try self.batch.place(asset.group, .{ .world = transform }, sphere, false);
        return true;
    }
};

/// One live rig on a turntable. Its clock and feet never enter the park's
/// actor cache, and turning the table does not steer the animal's pose.
pub const Exhibit = struct {
    const Species = struct { name: Text, key: Text };
    const species = [_]Species{
        .{ .name = "Tyrannosaurus", .key = dinosaur_dir ++ "tyrannosaur" },
        .{ .name = "Triceratops", .key = dinosaur_dir ++ "ceratopsian" },
        .{ .name = "Spinosaurus", .key = dinosaur_dir ++ "spinosaur" },
        .{ .name = "Stegosaurus", .key = dinosaur_dir ++ "stegosaur" },
        .{ .name = "Brachiosaurus", .key = dinosaur_dir ++ "sauropod" },
        .{ .name = "Ankylosaurus", .key = dinosaur_dir ++ "ankylosaur" },
    };

    pub const count = species.len;
    index: usize = 0,
    yaw: f32 = -1.05,
    spin: f32 = 0,
    state: dino.State = .{},
    last: ?f32 = null,

    pub fn label(self: *const Exhibit) Text {
        return species[self.index].name;
    }

    pub fn cycle(self: *Exhibit, forward: bool) void {
        const step: usize = if (forward) 1 else species.len - 1;
        self.* = .{ .index = (self.index + step) % species.len };
    }

    pub fn draw(self: *Exhibit, lib: *Library, aspect: f32, seconds: f32, shadow: u8) !?gpu.Camera {
        lib.resetPark();
        const asset = (try lib.get(species[self.index].key)) orelse {
            lib.batch.reset(seconds);
            return null;
        };
        const extent = asset.extent;
        const size = geo.sub(extent.max, extent.min);
        const scale = 11 / size[2];
        const height = scale * size[1];
        const focus: Vec = .{ 0, height * 0.5, 0 };
        // Use the title scene's rotating, off-centre eye. Keep the distance
        // fixed through a turn so the model doesn't change size as it spins.
        const reach = @max(1.15 * height, 0.7 * size[2] * scale);
        const yaw = 0.12 * @sin(seconds * 0.16);
        const right: Vec = .{ @cos(yaw), 0, -@sin(yaw) };
        const offset = reach * 0.55 * std.math.clamp(aspect / 1.78, 0.4, 1.2);
        const orbit = @import("rendering/camera.zig").Orbit{
            .target = geo.sub(focus, geo.mul(right, offset)),
            .distance = reach * 2.1 * @max(1, 1.6 / @max(0.5, aspect)),
            .extent = 40,
            .yaw = yaw,
            .pitch = 0.07,
            .vertical_fov = 38,
        };
        var cam = orbit.camera(aspect);
        cam.sky = .{ 0.06, 0.14, 0.13 };
        cam.fog_start = cam.fog_end; // The studio stage has no outdoor haze.
        cam.details = .{ seconds, 3, 2, 0.22 };
        cam.graphics[0] = @floatFromInt(shadow);
        cam.sunlight = .{ -0.48, 0.64, 0.60, 1 };
        // The stage only needs shadows within a few meters of the animal.
        try lib.begin(cam, focus, 5, seconds, false);
        const rig = asset.rig orelse return null;
        var palette: [data.max_bones]Mat = undefined;
        const skin = palette[0..rig.bones.len];
        const dt = std.math.clamp(seconds - (self.last orelse seconds), 0, 0.1);
        self.last = seconds;
        rig.sample(&self.state, .{ .dt = dt, .near = true }, skin);

        const mid = geo.mul(geo.add(extent.min, extent.max), 0.5);
        var world = bounds.world(@splat(0), self.yaw, @splat(scale));
        world[12..15].* = geo.sub(focus, bounds.point(world, mid));
        const sphere = bounds.Sphere.transformed(extent, world);
        try lib.batch.pose(asset.group, .{ .world = world }, skin, sphere, false);
        lib.residents[2] = 1;
        return cam;
    }
};

test "a rearing goat's strike phase packs beside its mud, as the livestock shaders read it" {
    const t = std.testing;
    var o: [park.animals.Animals.INSTANCE]f32 = @splat(0);
    o[19] = 4 + 0.25; // mud 4/15, a quarter lying down
    var calm = o;
    park.animals.Animals.stockRear(&calm, 0);
    try t.expectEqual(o, calm);
    park.animals.Animals.stockRear(&o, 0.34);
    // poseLivestock: coded = abs(w), mud = floor(coded), rear = fract(coded).
    try t.expect(o[19] < 0);
    const w = @abs(o[19]);
    try t.expectEqual(@as(f32, 4), @floor(w + 0.001));
    try t.expectApproxEqAbs(@as(f32, 0.34), w - @floor(w), 1e-5);
    var late: [park.animals.Animals.INSTANCE]f32 = @splat(0);
    late[19] = 15;
    park.animals.Animals.stockRear(&late, 1);
    try t.expectEqual(@as(f32, 15), @floor(@abs(late[19]) + 0.001));
    try t.expect(@abs(late[19]) - 15 < 1);
}
