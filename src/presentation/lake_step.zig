//! Draw a step of the lakes, and the trees that come and go with it
//! (game/wildlife/woodland.zig), without holding a frame. The surface moves 5 cm
//! at most every 15 seconds, but the banks it moves along run all over an
//! island, and building them again took about 100 ms on a Huge one. A
//! thread does it from a copy of the map while the game goes on, and the
//! new water goes on screen when it is ready. Anything else that changes
//! the park is drawn by `Scene.load` at once, which waits for the thread.
const std = @import("std");
const park = @import("park");
const terrain = @import("terrain.zig");
const gpu = @import("rendering/gpu.zig");
const Mesh = @import("rendering/mesh.zig").Mesh;
const Climate = @import("../world/generation/climate.zig").Climate;
const Map = park.map.Map;

/// Only a renderer that sorts chunks beside the ones on screen can take
/// part, and a browser has no threads.
const able = !@import("builtin").cpu.arch.isWasm() and @hasDecl(gpu.Renderer, "sortSegments");

/// The layers of the map that the ground, the meadow and the minimap read.
const layers = .{ "flags", "tree", "hole", "bridge", "deck", "sea", "fence_h", "fence_v", "gate_h", "gate_v", "open_h", "open_v", "lake", "lakes" };

pub const Job = struct {
    arena: std.heap.ArenaAllocator,
    map: Map,
    seed: u64,
    climate: Climate,
    rails: bool,
    /// The edit was the island's own, not the player's.
    natural: bool,
    tiles: *terrain.Cache,
    renderer: *gpu.Renderer,
    land: Mesh,
    lakes: Mesh,
    thread: std.Thread = undefined,
    done: std.atomic.Value(bool) = .init(false),
    failed: bool = false,
    cover_start: u32 = 0,
    water_start: u32 = 0,
    sorted: if (able) ?gpu.Renderer.Sorted else void = if (able) null else {},
    painted: if (able) ?gpu.Renderer.Painted else void = if (able) null else {},

    fn run(self: *Job) void {
        self.work() catch {
            self.failed = true;
        };
        self.done.store(true, .release);
    }

    fn work(self: *Job) !void {
        const zone = park.trace.zone(@src(), "Lake step");
        defer zone.end();
        const m = &self.map;
        const land = &self.land;
        try self.tiles.compare(m, self.seed ^ land.climate.id());
        self.tiles.woods = self.natural;
        _ = try terrain.addLayers(land, &self.lakes, m, self.rails);
        try terrain.addSurroundings(land, m);
        self.cover_start = try terrain.addMeadow(land, m, self.seed);
        self.water_start = @intCast(land.vertices.items.len);
        try land.vertices.appendSlice(land.allocator, self.lakes.vertices.items);
        self.tiles.describe(self.renderer);
        self.sorted = try self.renderer.sortSegments(land.vertices.items, self.cover_start, self.water_start, try self.tiles.segments());
        self.painted = try self.renderer.paintMap(m);
    }
};

/// Tells whether `Library.rebuild` would place the same things again, but
/// for the trees and low plants, which `Library.replant` can change by themselves.
pub fn sceneryKey(s: anytype) u64 {
    return if (able) placedKey(s.scenery.rows, &park.world.get().map) else 0;
}

/// Scenery without its trees, low plants, bridges, bollards and fences. A fence over a
/// lake stands on its surface, so the key changes as that moves.
fn placedKey(rows: []const @import("scenery.zig").Row, m: *const Map) u64 {
    var h = std.hash.Wyhash.init(0);
    for (rows) |*row| if (!row.kind.grows()) h.update(std.mem.asBytes(row));
    inline for (.{ "bridge", "deck", "fence_h", "fence_v", "gate_h", "gate_v" }) |name| h.update(std.mem.sliceAsBytes(@field(m, name)));
    for (m.flags, 0..) |flags, i| if (flags & park.map.BOLLARD != 0) h.update(std.mem.asBytes(&i));
    const n: usize = @intCast(m.n);
    inline for (.{ "fence_h", "fence_v" }, .{ n, n + 1 }) |name, stride| {
        const along = name[6] == 'h';
        for (@field(m, name), 0..) |kind, i| if (kind != park.map.FENCE_NONE) {
            const x = i % stride;
            const z = i / stride;
            for ([_][2]usize{ .{ x, z }, if (along) .{ x + 1, z } else .{ x, z + 1 } }) |c| {
                const y = m.waterY(@as(f64, @floatFromInt(c[0])) * m.cellSize(), @as(f64, @floatFromInt(c[1])) * m.cellSize());
                h.update(std.mem.asBytes(&@max(y, m.cornerHeight(@intCast(c[0]), @intCast(c[1])))));
            }
        };
    }
    return h.final();
}

/// Whether the island's own edit may wait for a thread: a step of the lakes,
/// or trees that came and went by themselves.
pub fn natural(s: anytype) bool {
    return if (s.landscape) |l| l.natural else false;
}

/// Begin to work out the park as it stands, when only the lakes and trees
/// changed since the last build. False when `Scene.load` must do it.
pub fn start(scene: anytype) bool {
    if (!able or scene.lake_job != null) return false;
    const lib = scene.models orelse return false;
    const tiles = &lib.batch.terrain;
    if (scene.ui.at_title or !tiles.settled() or sceneryKey(scene.world) != scene.scenery_seen) return false;
    // Before the thread takes the cache. Without a model for some tree the
    // whole park is built, which draws it in code.
    if (!(lib.replant(scene.world) catch return false)) return false;
    const job = begin(scene, tiles) catch return false;
    scene.lake_job = job;
    scene.graph_version = scene.world.input.graph_version;
    scene.lake_look = job.map.lake_look;
    scene.lake_drop = job.map.lake_drop;
    return true;
}

fn begin(scene: anytype, tiles: *terrain.Cache) !*Job {
    const a = scene.mesh.allocator;
    const m = &park.world.get().map;
    const job = try a.create(Job);
    errdefer a.destroy(job);
    job.* = .{
        .arena = .init(a),
        .map = undefined,
        .seed = scene.world.input.seed,
        .climate = scene.world.climate(),
        .rails = scene.rails,
        .natural = natural(scene.world),
        .tiles = tiles,
        .renderer = scene.renderer,
        .land = undefined,
        .lakes = undefined,
    };
    errdefer job.arena.deinit();
    const copy = job.arena.allocator();
    // The simulation goes on changing its own map. A layer that is not
    // copied stays empty here, so in a Debug build a new reader of one fails
    // at once.
    job.map.init();
    job.map.n = m.n;
    job.map.water_level = m.water_level;
    job.map.lake_drop = m.lake_drop;
    inline for (.{ "lake_drunk", "lake_map", "lake_look" }) |name| @field(job.map, name) = @field(m, name);
    job.map.field = m.field;
    job.map.field.heights = try copy.dupe(f32, m.field.heights);
    inline for (layers) |name| @field(job.map, name) = try copy.dupe(@typeInfo(@TypeOf(@field(m, name))).pointer.child, @field(m, name));
    job.land = tiles.borrow(0);
    errdefer tiles.keep(0, &job.land);
    job.lakes = tiles.borrow(1);
    errdefer tiles.keep(1, &job.lakes);
    job.land.terrain_cache = tiles;
    job.land.climate = job.climate;
    job.land.bridge_models = tiles.bridge_models;
    // What `Library.rebuild` drew itself last time.
    try job.land.vertices.appendSlice(job.land.allocator, tiles.placed());
    job.thread = try std.Thread.spawn(.{}, Job.run, .{job});
    return job;
}

/// Put a finished step on screen.
pub fn take(scene: anytype) !void {
    if (!able) return;
    const job = scene.lake_job orelse return;
    if (job.done.load(.acquire)) finish(scene);
}

/// The same, waiting for it. After a failure the next frame builds the
/// whole park again.
pub fn finish(scene: anytype) void {
    if (!able) return;
    const job = scene.lake_job orelse return;
    scene.lake_job = null;
    job.thread.join();
    const a = scene.mesh.allocator;
    if (job.failed) {
        if (job.sorted) |*s| s.deinit();
        if (job.painted) |p| p.deinit();
        job.renderer.last_build = 0;
        scene.graph_version = null;
    } else {
        if (job.sorted) |s| job.renderer.takeSegments(s);
        if (job.painted) |p| job.renderer.takeMap(p) else job.renderer.pasture.invalidate();
        job.tiles.finish();
        if (gpu.Renderer.verifying()) verify(job) catch |err| std.debug.print("LAKE_VERIFY FAIL {t}\n", .{err});
    }
    job.tiles.keep(0, &job.land);
    job.tiles.keep(1, &job.lakes);
    job.arena.deinit();
    a.destroy(job);
}

/// Test only (`--verify_chunks`): the step must be what building this park
/// from nothing gives.
fn verify(job: *Job) !void {
    const tiles = job.tiles;
    try gpu.Renderer.verifyChunks(job.land.vertices.items, job.cover_start, job.water_start, try tiles.segments());
    var cold = terrain.Cache{ .allocator = tiles.allocator, .segmented = true };
    defer cold.deinit();
    var land = Mesh.init(tiles.allocator);
    defer land.deinit();
    var lakes = Mesh.init(tiles.allocator);
    defer lakes.deinit();
    land.terrain_cache = &cold;
    land.climate = job.climate;
    land.bridge_models = tiles.bridge_models;
    // The live map, not the copy: it still is the one the step was for.
    const m = &park.world.get().map;
    _ = try terrain.addLayers(&land, &lakes, m, job.rails);
    _ = try terrain.addMeadow(&land, m, job.seed);
    var wrong: usize = 0;
    // Dry ground carries its height above the lakes, for its paint. Away
    // from them that is not kept up to date, here or in `Scene.load`: tell
    // how much of it is low enough to look wet.
    var damp: usize = 0;
    const was = try tiles.segments();
    const now = try cold.segments();
    for (was, now) |a, b| {
        var same = a.id == b.id and a.vertices.len == b.vertices.len;
        if (same) for (a.vertices, b.vertices) |x, y| {
            var like = x;
            if (a.layer == 0 and x.color[2] > 0 and y.color[2] > 0) {
                damp += @intFromBool(x.color[2] != y.color[2] and @min(x.color[2], y.color[2]) < 0.5);
                like.color[2] = y.color[2];
            }
            same = same and std.meta.eql(like, y);
        };
        wrong += @intFromBool(!same);
    }
    std.debug.print("LAKE_VERIFY {s} pieces={d} wrong={d} damp={d}\n", .{ if (wrong == 0 and was.len == now.len) "PASS" else "FAIL", was.len, wrong, damp });
}

test "trees and low plants that come and go leave the rest placed" {
    const m = try std.testing.allocator.create(Map);
    defer std.testing.allocator.destroy(m);
    m.init();
    defer m.deinit();
    const bare = placedKey(&.{}, m);
    var row = std.mem.zeroes(@import("scenery.zig").Row);
    for ([_]@TypeOf(row.kind){ .conifer, .giant, .low_plant, .rock }) |kind| {
        row.kind = kind;
        try std.testing.expectEqual(kind != .rock, placedKey(&.{row}, m) == bare);
    }
}

test "a fence in a lake is placed again at each step, one on land is not" {
    const t = std.testing;
    const n = 16;
    const m = try t.allocator.create(Map);
    defer t.allocator.destroy(m);
    m.init();
    defer m.deinit();
    var heights: [(n + 1) * (n + 1)]f32 = undefined;
    for (&heights, 0..) |*h, i| h.* = if (i % (n + 1) < 8) -3 else 3;
    var bed = park.storage.host.PackedFloat32Array.fromSlice(&heights);
    defer bed.deinit();
    try t.expect(m.setHeights(&bed, n, 2));
    const empty: [n * n]u8 = @splat(0);
    const deck: [n * n]f32 = @splat(0);
    try t.expect(m.setCells(n, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
    m.water_level = 0;
    @memset(m.sea, 0);
    for (m.flags, 0..) |*f, i| f.* = if (i % n < 7) park.map.WATER else 0;
    for ([_]usize{ 12, 3 }) |x| {
        const bare = placedKey(&.{}, m);
        m.fence_h[5 * n + x] = park.map.FENCE_NONE + 1;
        m.lake_drop = 0;
        const full = placedKey(&.{}, m);
        try t.expect(full != bare);
        m.lake_drop = 0.05;
        try t.expectEqual(x == 3, placedKey(&.{}, m) != full);
    }
}
