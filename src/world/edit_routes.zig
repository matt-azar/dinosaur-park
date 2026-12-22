//! Refresh navigation between ticks after swapping in a settled map of
//! the same size. Keep horizontal positions and timers unchanged.
const std = @import("std");
const park = @import("park");
const g = park.guests;
const an = park.animals;
const sp = park.spatial;
const State = @import("../game/dinosaurs/behavior.zig").State;
const GuestBatch = @import("../game/visitors/guests.zig").GuestBatch;
const Population = @import("../game/simulation/population.zig").Population;
const Plan = @import("../game/dinosaurs/dinos.zig").Plan;

const Map = park.map.Map;

/// The height of a body at (x, z) once the ground or the water has moved.
pub fn surface(old: *const Map, next: *const Map, x: f64, y: f64, z: f64) f64 {
    const c = next.cellOf(x, z);
    const wet = next.isWater(c.x, c.z) and !next.isBridge(c.x, c.z);
    const was_wet = old.isWater(c.x, c.z) and !old.isBridge(c.x, c.z);
    const bed = next.roadY(x, z);
    const level = next.levelAt(c.x, c.z);
    const rise = level - old.levelAt(c.x, c.z);
    // The lakes' surface moves under whatever flies or falls above it.
    if (old.lake_drop != next.lake_drop and y > @max(old.roadY(x, z), if (was_wet) level - rise else bed) + 0.05) return y;
    if (wet == was_wet and bed == old.roadY(x, z) and (!wet or rise == 0)) return y;
    if (!wet) return bed;
    // A body on the bed stays there. One afloat moves with the surface.
    if (was_wet and rise != 0) return if (y <= old.roadY(x, z)) bed else @max(bed, @min(y + rise, level));
    // A new pond starts a swim at the surface. Existing swimmers keep
    // their depth until a rising bed reaches them.
    return @max(bed, if (was_wet) @min(y, level) else level);
}

fn walkingSurface(old: *const Map, next: *const Map, x: f64, y: f64, z: f64) f64 {
    const bed = next.groundY(x, z);
    return if (bed == old.groundY(x, z)) y else bed;
}

/// Commit both interpolation samples and the saved position together,
/// including while paused. A carried animal follows its vehicle instead.
pub fn reground(population: *Population, visitors: *GuestBatch, old: *const Map, next: *const Map) void {
    const reg = &population.registry;
    inline for (.{ .staff, .guest }) |kind| {
        for (0..reg.slots(kind)) |i| {
            const h = reg.handle(kind, i) orelse continue;
            const e = reg.get(h).?;
            if (!e.visible or e.vehicle != null) continue;
            if (kind == .guest) {
                const r = visitors.kernel.d[i * g.ROW ..][0..g.ROW];
                if (g.int(r[g.FLAGS]) & (g.HIDDEN | g.BUS_WALK) != 0) continue;
                r[g.PY] = walkingSurface(old, next, r[g.PX], r[g.PY], r[g.PZ]);
                r[g.SY] = walkingSurface(old, next, r[g.SX], r[g.SY], r[g.SZ]);
                e.y = r[g.SY];
            } else e.y = walkingSurface(old, next, e.x, e.y, e.z);
        }
    }
    const k = population.herd.kernel;
    for (k.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const a = k.stockRow(i);
        a.py = surface(old, next, a.px, a.py, a.pz);
        a.y = surface(old, next, a.x, a.y, a.z);
    }
    for (k.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = k.dinoRow(i);
        if (d.has(sp.CARRIED)) continue;
        d.py = surface(old, next, d.px, d.py, d.pz);
        d.y = surface(old, next, d.x, d.y, d.z);
        const h = population.registry.handle(.dinosaur, i).?;
        population.registry.get(h).?.y = d.y;
    }
}

/// Cells a step of the lakes wet or dried, and the version before it.
pub const Shoreline = struct {
    moved: []const u8,
    version: u64,

    fn at(self: Shoreline, x: f64, z: f64) bool {
        const m = &park.world.get().map;
        const c = m.cellOf(x, z);
        return m.inBounds(c.x, c.z) and self.moved[m.index(c.x, c.z)] != 0;
    }
    fn holds(self: Shoreline, cell: i32) bool {
        return cell >= 0 and self.moved[@intCast(cell)] != 0;
    }
    /// Whether the shore moved under the rest of this walk.
    fn crosses(self: Shoreline, x: f64, z: f64, way: *const an.Route) bool {
        if (self.at(x, z)) return true;
        const half = 0.5 * park.world.get().map.cellSize();
        var from: [2]f64 = .{ x, z };
        for (0..way.left()) |i| {
            const p = way.get(i);
            const to: [2]f64 = .{ p.x, p.z };
            const pieces = @max(1, @ceil(an.hyp(to[0] - from[0], to[1] - from[1]) / half));
            for (1..@as(usize, @intFromFloat(pieces)) + 1) |j| {
                const share = @as(f64, @floatFromInt(j)) / pieces;
                if (self.at(std.math.lerp(from[0], to[0], share), std.math.lerp(from[1], to[1], share))) return true;
            }
            from = to;
        }
        return false;
    }
};

/// The host has already validated the new version and all resident cells.
/// With a `shore`, only the animals whose way it moved across plan again.
pub fn refresh(population: *Population, visitors: *GuestBatch, new_version: u64, shore: ?Shoreline) void {
    const map = &park.world.get().map;
    std.debug.assert(!map.regions_dirty and new_version <= 1 << 53);
    visitors.version = @floatFromInt(new_version);
    const guests = &visitors.kernel;
    for (guests.live, 0..) |live, id| {
        if (live == 0) continue;
        // A walker with no remaining points requests a new walk on the
        // next step. Pauses, passengers and followers keep their own state.
        guests.clearRoute(@intCast(id));
        guests.setF(@intCast(id), g.ROUTE_VER, visitors.version);
    }
    guests.index(map.n, map.cellSize(), visitors.space, visitors.most);
    guests.setTraffic(&visitors.traffic);

    const herd = &population.herd;
    // Search keeps distances to roads keyed by map address and revision.
    herd.search.deinit();
    herd.search = .{};
    const k = herd.kernel;
    for (k.d_live, 0..) |live, id| {
        if (live == 0) continue;
        const d = k.dinoRow(id);
        const p = &herd.plans[id];
        if (shore) |moved| if (!d.has(sp.DEAD | sp.CARRIED) and undisturbed(k, d, p, moved, new_version)) continue;
        p.route.clear();
        p.refused = @splat(-1);
        p.refuse_s = @splat(0);
        p.refuse_x = @splat(0);
        p.refuse_z = @splat(0);

        // Reserve animals can still have two ticks left on the native
        // walker. Clear both waypoints and the swept turn it was following.
        herd.stand(id);
        k.footwork.items[id] = .{};
        d.lease = 0;
        d.free_t = 0;
        d.fence_seen = 0;
        d.held = 0;
        d.best = 0;
        d.ox = d.x;
        d.oz = d.z;
        d.shy_t = 0;
        d.shy_x = 0;
        d.shy_z = 0;
        if (d.has(sp.DEAD | sp.CARRIED)) {
            p.goal = -1;
            p.feeder = -1;
            continue;
        }
        d.speed = 0;
        const here = map.cellOf(d.x, d.z);
        if (map.isWater(here.x, here.z) and !map.isBridge(here.x, here.z))
            p.home = bankHome(k, d, p.home);
        const state: State = @fromBackingInt(@intFromFloat(d.state));
        // The controller revalidates ongoing meals, drinks and hunts at
        // each decision. Keep the elapsed chase time across replanning.
        if (state == .eat and !d.has(sp.CARNIVORE) and p.feeder >= 0 and
            p.feeder < herd.feeders.len and herd.feeders[@intCast(p.feeder)].access == p.goal) continue;
        p.goal = -1;
        p.feeder = -1;
        switch (state) {
            .sleep, .doze, .watch, .investigate, .bask, .drink => {},
            .hunt, .eat, .to_food => if (!d.has(sp.CARNIVORE)) restart(d, p),
            .return_bank => p.timer = 0,
            else => restart(d, p),
        }
    }
    for (k.s_live, 0..) |live, id| {
        if (live == 0) continue;
        const a = k.stockRow(id);
        if (shore != null and herd.stock.social[id].manual.action != .held) ashore(a);
        if (shore) |moved| if (!moved.crosses(a.x, a.z, &k.routes.items[id]) and !(a.has(an.SF.SF_GOAL) and moved.at(a.goal_x, a.goal_z))) {
            a.region = @floatFromInt(an.Ground.now().regionOf(a.x, a.z));
            continue;
        };
        // Keep 'think'. The stock kernel uses it to recover the elapsed
        // time of the next needs update. Zeroing it would age an animal.
        k.giveUp(id, a);
        a.put(an.SF.SF_PLANNED | an.SF.SF_TROT | an.SF.SF_CENTER | an.SF.SF_ANCHOR, false);
        a.goal_x = a.x;
        a.goal_z = a.z;
        a.region = @floatFromInt(an.Ground.now().regionOf(a.x, a.z));
        if (a.state != an.ST.ST_FLEE) a.speed = 0;
    }
    k.buildIndex();
}

/// Goats and pigs keep out of water. One the shore rises under steps up
/// onto the nearest dry ground. A played one swims.
fn ashore(a: *an.Stock) void {
    const m = &park.world.get().map;
    const at = m.cellOf(a.x, a.z);
    if (a.has(an.SF.SF_CONTROLLED | an.SF.SF_DEAD | an.SF.SF_GONE) or !m.isWater(at.x, at.z) or m.isBridge(at.x, at.z)) return;
    const dry = m.nearestWalkable(at.x, at.z, 4);
    if (!m.inBounds(dry.x, dry.z)) return;
    const c = m.cellCenter(dry.x, dry.z);
    // Just over the cell's edge.
    const reach = 0.4 * m.cellSize();
    a.x = std.math.clamp(a.x, c.x - reach, c.x + reach);
    a.z = std.math.clamp(a.z, c.z - reach, c.z + reach);
    a.y = m.groundY(a.x, a.z);
}

/// An animal the moving shore leaves alone keeps its errand. One in the
/// water leaves it by a bank that is still dry.
fn undisturbed(k: *an.Animals, d: *const an.Dino, p: *Plan, shore: Shoreline, new_version: u64) bool {
    const map = &park.world.get().map;
    const w = &p.wild.water;
    if (shore.crosses(d.x, d.z, &p.route) or shore.holds(p.goal)) return false;
    const here = map.cellOf(d.x, d.z);
    const wet = map.isWater(here.x, here.z) and !map.isBridge(here.x, here.z);
    if (w.bank >= 0) {
        if (shore.holds(w.target) or shore.holds(w.first)) return false;
        if (shore.holds(w.bank)) {
            if (!wet) return false;
            const bank = bankHome(k, d, w.bank);
            if (bank < 0) return false;
            w.bank = bank;
        }
        if (w.version == shore.version) w.version = new_version;
    }
    if (wet) p.home = bankHome(k, d, p.home);
    return true;
}

fn restart(d: *an.Dino, p: *Plan) void {
    @import("../game/dinosaurs/hunting.zig").forget(d);
    d.state = an.DS.DS_IDLE;
    p.timer = 0;
    p.think = 0;
}

/// A swimmer usually returns to its own exhibit. If that dry cell has
/// disappeared or the entire region lost its shore, look for the nearest
/// eligible bank. The normal return-to-bank controller still checks
/// obstacles for each stroke. With no bank, wait for the next map edit.
fn bankHome(k: *an.Animals, d: *const an.Dino, home: i32) i32 {
    const m = &park.world.get().map;
    var shapes: [3]park.map.Shape = undefined;
    const body = an.Animals.bodyOf(d, &shapes);
    for (body) |*shape| shape.angle = 0;
    var ask = an.Animals.BankAsk{ .x = d.x, .z = d.z, .region = -1, .body = body };
    if (home >= 0 and home < m.region.len) ask.region = m.region[@intCast(home)];
    if (ask.region >= 0 and k.bank(ask) >= 0) return home;
    var best: i32 = -1;
    for (0..m.regionCount()) |region| {
        ask.region = @intCast(region);
        const cell = k.bank(ask);
        if (cell < 0) continue;
        const center = m.cellCenter(@rem(cell, m.n), @divTrunc(cell, m.n));
        ask.reach = an.hyp(d.x - center.x, d.z - center.z);
        best = @intCast(cell);
    }
    return best;
}

const t = std.testing;
const dt = @import("../integration/clock.zig").TICK;

fn guestStep(batch: *GuestBatch) usize {
    var events = batch.tickEvents(dt);
    defer events.deinit();
    return @import("../game/visitors/guest_routes.zig").continueWalks(batch, events.steps.items());
}

test "a blocked guest waits, then resumes walking over new paths after another edit" {
    defer park.world.shutdown();
    try @import("../game/dinosaurs/dino_test.zig").plainMap();
    const m = &park.world.get().map;
    for (1..5) |i| _ = m.setCell(@intCast(16 + i), park.map.PATH, 0, 0, 0, false);
    m.settle();
    var batch = try GuestBatch.empty(1);
    defer batch.deinit();
    var p = try Population.empty(t.allocator);
    defer p.deinit();
    const leader = try p.admit(&batch, .{ .x = 3, .z = 3 });
    const id = leader.index;
    const guests = &batch.kernel;
    try t.expectEqual(1, guestStep(&batch));
    try t.expectEqual(3, guests.routes[id].left());
    _ = m.setCell(18, park.map.PATH | park.map.BOLLARD, 0, 0, 0, false);
    m.settle();
    refresh(&p, &batch, 2, null);
    try t.expectEqual(0, guests.routes[id].left());
    try t.expectEqual(0, guests.getF(id, g.ROUTE_N));
    try t.expectEqual(2, guests.getF(id, g.ROUTE_VER));
    try t.expectEqual(1, guests.cellCount(17));
    try t.expectEqual(0, guestStep(&batch));
    try t.expectEqual(g.S_PAUSE, g.int(guests.getF(id, g.STATE)));
    try t.expectEqual(3, guests.getF(id, g.SX));
    try p.validate(&batch);
    _ = m.setCell(33, park.map.PATH, 0, 0, 0, false);
    m.settle();
    refresh(&p, &batch, 3, null);
    var walks: usize = 0;
    for (0..35) |_| walks += guestStep(&batch);
    try t.expectEqual(1, walks);
    try t.expectEqual(3, guests.getF(id, g.SX));
    try t.expect(guests.getF(id, g.SZ) > 3);
    try p.sync(&batch);
    try p.validate(&batch);
}

test "map replacement cancels leased steps, obsolete turns, refusals and livestock plans, then saves" {
    defer park.world.shutdown();
    const test_park = @import("../game/dinosaurs/behavior_test.zig");
    const m = try test_park.exhibit();
    var visitors = try GuestBatch.empty(2);
    defer visitors.deinit();
    var p = try Population.empty(t.allocator);
    defer p.deinit();
    const herd = &p.herd;
    const k = herd.kernel;
    const n = test_park.side;
    var d = test_park.at(6, 8);
    d.thirst = 0.9;
    _ = try p.hatch(d, .{ .mass_kg = 1234 });
    try t.expectEqual(1, (try test_park.run(herd, 1)).routes);
    try p.sync(&visitors);
    const plan = &herd.plans[0];
    const row = k.dinoRow(0);
    const old_goal = plan.goal;
    try t.expect(old_goal >= 0 and !plan.route.empty());
    row.lease = 2;
    row.fence_seen = 5;
    row.held = 1;
    k.footwork.items[0].pops = 1;
    plan.refused[0] = 13;
    plan.refuse_s[0] = 4;
    const x = row.x;
    const z = row.z;
    var a = an.defaultStock();
    a.x = 29;
    a.z = 23;
    a.life = 35;
    a.think = 0.25;
    a.thirst = 0.8;
    a.region = 0;
    const goat_id = try herd.stock.add(a, .{});
    const goat = k.stockRow(goat_id);
    try t.expectEqual(1, k.headFor(goat_id, goat, 9, 23, true));
    try t.expect(k.setRoute(goat_id, goat, &.{ 11 * n + 14, 11 * n + 13, 11 * n + 4 }));
    try t.expect(!k.routes.items[goat_id].empty());
    for (0..n) |iz| _ = m.setEdge(1, @intCast(iz * (n + 1) + 10), park.map.FENCE_HIGH);
    m.settle();
    refresh(&p, &visitors, 3, null);
    try t.expect(!k.walking and k.index.count == 2);
    try t.expect(k.dino_region.items[0] != @as(i32, @intFromFloat(goat.region)));
    try t.expectEqual(m.regionAt(14, 11), @as(i32, @intFromFloat(goat.region)));
    try t.expectEqual(0.25, goat.think);
    try t.expect(!goat.has(an.SF.SF_GOAL | an.SF.SF_PLANNED));
    try t.expect(k.routes.items[goat_id].empty());
    try t.expect(plan.route.empty() and k.footwork.items[0].pops == 0);
    try t.expectEqual(-1, plan.refused[0]);
    try t.expectEqual(0, plan.refuse_s[0]);
    try t.expectEqual(1234, plan.mass_kg);
    try t.expectEqual(0, row.route_n);
    try t.expectEqual(0, row.wn);
    try t.expectEqual(0, row.lease);
    try t.expectEqual(0, row.fence_seen);
    try t.expectEqual(0, row.held);
    try t.expectEqual(0, herd.search.expanded());
    try t.expectEqual(x, row.x);
    try t.expectEqual(z, row.z);
    try p.validate(&visitors);
    var bytes = std.Io.Writer.Allocating.init(t.allocator);
    defer bytes.deinit();
    try herd.writeState(&bytes.writer);
    try t.expectEqual(0, (try test_park.run(herd, 90)).drinks);
    try t.expect(row.x < 20 and goat.x >= 20);
    try t.expect(goat.x != a.x or goat.z != a.z);
    for (0..n) |iz| _ = m.setEdge(1, @intCast(iz * (n + 1) + 10), park.map.FENCE_NONE);
    m.settle();
    refresh(&p, &visitors, 4, null);
    try t.expect((try test_park.run(herd, 400)).drinks >= 1);
}

test "a swimmer can find a new bank after losing its home, or wait while none exists" {
    defer park.world.shutdown();
    try @import("../game/dinosaurs/dino_test.zig").plainMap();
    const m = &park.world.get().map;
    var visitors = try GuestBatch.empty(1);
    defer visitors.deinit();
    var p = try Population.empty(t.allocator);
    defer p.deinit();
    const swimmer = @import("../game/dinosaurs/behavior_test.zig").at(8, 8);
    _ = try p.hatch(swimmer, .{ .home = 8 * 16 + 7 });
    for (0..16 * 16) |i| _ = m.setCell(@intCast(i), park.map.WATER, 0, 0, 0, false);
    m.settle();
    refresh(&p, &visitors, 2, null);
    try t.expectEqual(-1, p.herd.plans[0].home);
    _ = try @import("../game/dinosaurs/behavior_test.zig").run(&p.herd, 10);
    try t.expectEqual(swimmer.x, p.herd.kernel.dinoRow(0).x);
    const shore = 8 * 16 + 10;
    _ = m.setCell(shore, 0, 0, 0, 0, false);
    _ = m.setCell(8 * 16 + 4, 0, 0, 0, 0, false);
    m.settle();
    refresh(&p, &visitors, 3, null);
    try t.expectEqual(shore, p.herd.plans[0].home);
    _ = try @import("../game/dinosaurs/behavior_test.zig").run(&p.herd, 50);
    try t.expect(p.herd.kernel.dinoRow(0).x >= 20);
}

test "first save after editing restores guest and animal decisions and time budgets" {
    defer park.world.shutdown();
    const Capture = @import("../saves/format.zig").Capture;
    const save = @import("../saves/save.zig");
    const world = park.world.get();
    var grid = try @import("world_grid.zig").Grid.init(t.allocator, 16, 2, 0);
    defer grid.deinit();
    @memset(grid.heights, 1);
    @memset(grid.path[17..22], 1);
    grid.water[8 * 16 + 10] = 1;
    const map = try grid.bake(t.allocator, &world.map);
    defer t.allocator.free(map);
    const input = Capture{
        .kind = .save,
        .seed = 876,
        .tick = 0,
        .time = .{},
        .graph_version = 33,
        .map = map,
        .scenery = "\x00\x00\x00\x00",
        .routes = &.{},
        .guests = &.{},
    };
    world.seed = input.seed;
    var checkpoint: []u8 = undefined;
    var expected: []u8 = undefined;
    {
        var visitors = try GuestBatch.empty(32);
        defer visitors.deinit();
        var p = try Population.empty(t.allocator);
        defer p.deinit();
        const guest = try p.admit(&visitors, .{ .x = 3, .y = 1, .z = 3 });
        visitors.kernel.setF(guest.index, g.STATE, g.S_WALK);
        var d = @import("../game/dinosaurs/behavior_test.zig").at(6, 8);
        d.thirst = 0.87;
        _ = try p.hatch(d, .{});
        var a = an.defaultStock();
        a.x = 7;
        a.z = 11;
        a.life = 35;
        a.think = 0.21;
        _ = try p.herd.stock.add(a, .{});
        refresh(&p, &visitors, input.graph_version, null);
        try p.validate(&visitors);
        checkpoint = try save.encode(t.allocator, input, input.time, &p.registry, &visitors, &p.herd);
        errdefer t.allocator.free(checkpoint);
        expected = try continueAfterEdit(input, &p, &visitors);
    }
    defer t.allocator.free(checkpoint);
    defer t.allocator.free(expected);
    const loaded = try Capture.parse(checkpoint);
    var visitors = try GuestBatch.restore(loaded.guests);
    defer visitors.deinit();
    var p = try Population.init(loaded, &visitors, t.allocator);
    defer p.deinit();
    try t.expectEqual(33, visitors.version);
    const actual = try continueAfterEdit(loaded, &p, &visitors);
    defer t.allocator.free(actual);
    try t.expectEqualSlices(u8, expected, actual);
}

fn continueAfterEdit(input: @import("../saves/format.zig").Capture, p: *Population, visitors: *GuestBatch) ![]u8 {
    const world = park.world.get();
    var time = input.time;
    for (0..60) |_| {
        world.tick = try time.step();
        _ = guestStep(visitors);
        _ = try @import("../game/dinosaurs/behavior.zig").step(&p.herd, world.tick, dt);
        try p.sync(visitors);
    }
    try p.validate(visitors);
    return @import("../saves/save.zig").encode(t.allocator, input, time, &p.registry, visitors, &p.herd);
}
