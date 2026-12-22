//! Dispatch routes for the ranger jeep and maintenance truck. An arrival
//! heading can be the difference between a safe turn and a bumper in a wall.
//! Keep that heading in the search, then pass ordinary cell IDs to the driver.
const std = @import("std");
const park = @import("park");
const entities = @import("../simulation/entities.zig");
const motion = @import("vehicle_motion.zig");
const roadside = @import("roadside.zig");
const walk = @import("../staff/staff_walk.zig");
const Map = park.map.Map;
const Point = park.map.Point;
const Cell = park.map.Cell;
const Actor = @import("../staff/operation_records.zig").Actor;
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Allocator = std.mem.Allocator;
const clearance = @import("vehicle_clearance.zig");

// A disconnected garage or animal must not turn a single dispatch into an
// exhaustive search of every heading on a large island. Failed calls leave
// the actor untouched. The dispatcher backs off and can try a different crew.
const max_expansions = 4096;
// Once the guide has measured the way (see `Guide`), a long detour gets
// this many expansions for each of its steps on top of those already
// spent. A guided search follows the guide closely, so this is generous.
// Never more than `guided_most` in all: a way the guide found that the body
// cannot fit through must still fail in bounded time.
const guided_expansions = 6;
const guided_most = 4 * max_expansions;
const start_dir = clearance.start_dir;
const headings = clearance.headings;

fn key(id: i32, dir: u8) u32 {
    return (@as(u32, @intCast(id)) << 4) | dir;
}
fn tile(k: u32) i32 {
    return @intCast(k >> 4);
}
fn cell(m: *const Map, id: i32) Cell {
    return .{ .x = @mod(id, m.n), .z = @divTrunc(id, m.n) };
}

// Route clearance is entirely in the XZ plane. Sampling the terrain or
// bridge deck height for every arrival is unnecessary.
fn center(m: *const Map, c: Cell) Point {
    return .{ .x = (@as(f64, @floatFromInt(c.x)) + 0.5) * m.cellSize(), .y = 0, .z = (@as(f64, @floatFromInt(c.z)) + 0.5) * m.cellSize() };
}

const Entry = struct {
    id: u32,
    cost: u32,
    estimate: u32,

    fn order(_: void, a: Entry, b: Entry) std.math.Order {
        if (a.estimate != b.estimate) return std.math.order(a.estimate, b.estimate);
        if (a.cost != b.cost) return std.math.order(b.cost, a.cost);
        return std.math.order(a.id, b.id);
    }
};
const Seen = struct {
    parent: u32,
    cost: u32,
    closed: bool = false,
};
// Integer keys include the low heading bits. Mix these directly
// instead of hashing a byte slice at every neighbor and queue pop.
const TileKey = struct {
    pub fn hash(_: TileKey, value: u32) u64 {
        return std.hash.int(@as(u64, value));
    }
    pub fn eql(_: TileKey, a: u32, b: u32) bool {
        return a == b;
    }
};
const Visited = std.HashMapUnmanaged(u32, Seen, TileKey, 80);

// Weighted octile distance. Roads have an advantage even when they take
// a few extra steps. A nearby open service point beats a parking detour.
fn estimate(a: Cell, b: Cell) u32 {
    const x = @abs(b.x - a.x);
    const z = @abs(b.z - a.z);
    return @intCast(18 * @max(x, z) + 7 * @min(x, z));
}

/// Whether a crew parked on tile `at` can work on tile `goal`, by the
/// planner's own rule.
pub fn serves(m: *const Map, at: i32, goal: i32) bool {
    return atJob(m, cell(m, at), cell(m, goal));
}

// A crew may work from a nearby clear spot. Check each edge of the short
// walk to the actual job. A closed pen stays inaccessible from the outside,
// even when its fence is closer to the target than the jeep's service range.
fn atJob(m: *const Map, at: Cell, goal: Cell) bool {
    const x = goal.x - at.x;
    const z = goal.z - at.z;
    if (@as(f64, @floatFromInt(x * x + z * z)) * m.cellSize() * m.cellSize() > 81.0) return false;
    const count: i64 = @intCast(@max(@abs(x), @abs(z)));
    var prev = at;
    var i: i64 = 1;
    while (i <= count) : (i += 1) {
        const p = Cell{
            .x = at.x + @divFloor(i * x + @divTrunc(count, 2), count),
            .z = at.z + @divFloor(i * z + @divTrunc(count, 2), count),
        };
        if (m.fenced(prev.x, prev.z, p.x, p.z)) return false;
        if (i != count and !m.isDrivable(p.x, p.z)) return false;
        if (prev.x != p.x and prev.z != p.z and (m.isBuilt(prev.x, p.z) or m.isBuilt(p.x, prev.z))) return false;
        prev = p;
    }
    return true;
}

fn rebuild(a: Allocator, seen: *const Visited, first: u32, last: u32, path: *walk.Path) !void {
    var count: usize = 0;
    var at = last;
    while (at != first) : (at = seen.get(at).?.parent) count += 1;
    try path.cells.resize(a, count);
    path.cursor = 0;
    at = last;
    while (count > 0) {
        count -= 1;
        path.cells.items[count] = tile(at);
        at = seen.get(at).?.parent;
    }
}

// Drive._lane_for counts up to three adjoining cells. A cross street
// or a lane cut off by a fence must not pull the truck across the road.
fn sideWidth(m: *const Map, start: Cell, dx: i64, dz: i64, sign: i64, continues: bool) u32 {
    const sx = -dz * sign;
    const sz = dx * sign;
    var at = start;
    for (0..3) |i| {
        const x = at.x + sx;
        const z = at.z + sz;
        if (!m.isRoad(x, z) or m.fenceBetween(at.x, at.z, x, z) != 0 or
            m.fenceBetween(x, z, x + sx, z + sz) != 0 or
            (continues and (!m.isRoad(x + dx, z + dz) or !m.isRoad(x + 2 * dx, z + 2 * dz)))) return @intCast(i);
        at = .{ .x = x, .z = z };
    }
    return 3;
}

/// Prefer the right half, while retaining a way to reach a garage on
/// the left. Straight runs use the same right-hand rule as bus routes.
fn laneCost(m: *const Map, at: Cell, k: usize) u32 {
    if (k >= 4) return 0;
    const dx = park.route.STEP_X[k];
    const dz = park.route.STEP_Z[k];
    const continues = m.isRoad(at.x + dx, at.z + dz) and m.isRoad(at.x + 2 * dx, at.z + 2 * dz);
    const right = sideWidth(m, at, dx, dz, 1, continues);
    if (right == 0) return 0;
    const left = sideWidth(m, at, dx, dz, -1, continues);
    return if (right > left) 12 else 1;
}

// A ranger can drive through a breach but must stand clear while
// watching the escapee. Otherwise the mechanic cannot close the gap,
// and the jeep waits for that very repair before bringing it home.
fn clearOfGaps(m: *const Map, p: Point, radius: f64, gaps: []const u32) bool {
    for (gaps) |id| {
        const e = @import("../../world/edit_fence.zig").Edge.decode(id);
        const dx = p.x - @as(f64, @floatFromInt(e.x)) * m.cellSize();
        const dz = p.z - @as(f64, @floatFromInt(e.z)) * m.cellSize();
        const x = if (e.axis == .x) dx - std.math.clamp(dx, 0, m.cellSize()) else dx;
        const z = if (e.axis == .z) dz - std.math.clamp(dz, 0, m.cellSize()) else dz;
        if (x * x + z * z < radius * radius) return false;
    }
    return true;
}

// An enclosure's only gate can be on the far side, with the direct
// approach leading into a dead end. After a long search, count cardinal
// steps back through gates to guide the remaining headings. Prefer a
// cell of clearance beside buildings so a narrow alley does not dominate
// the estimate. This is a hint only. The body sweep still decides every
// step and can use a narrow passage or an unvisited cell.
const Guide = struct {
    storage: []u32 = &.{},
    const unknown = std.math.maxInt(u32);
    // What a cell the guide never reached adds to its priority, in steps:
    // more than any way across the largest map (`park.route.CELLS_MOST`).
    const limit = 1 << 20;
    // Favor progress even if the next cell costs a diagonal off-road
    // step (21) and the other option is a cheap, dead-end road.
    const weight = 28;

    fn build(a: Allocator, m: *const Map, from: i32, to: i32) !Guide {
        const n: usize = @intCast(m.n);
        const count = n * n;
        // Vehicle zones (`park.route.zoneOf`) already flooded for this map
        // can say there is no way at all. Then the flood below would only
        // cover all the island to find nothing.
        // A goal off the drivable ground has no zone but can still be left
        // by a step, so only a start with none, or another zone, rules it out.
        // Either way the flood could not reach the start: the answer is the
        // same whether or not the zones are flooded yet.
        if (m.zone_rev == m.rev and m.zone.len == count) {
            const zone = m.zone[@intCast(from)];
            const there = m.zone[@intCast(to)];
            if (zone < 0 or (there >= 0 and there != zone)) return .{};
        }
        // The queue holds every cell, so a long detour across a Huge
        // island is measured as well as a short one.
        const storage = try a.alloc(u32, count * 2);
        const dist = storage[0..count];
        @memset(dist, unknown);
        const queue = storage[count..];
        var head: usize = 0;
        var tail: usize = 1;
        queue[0] = @intCast(to);
        dist[@intCast(to)] = 0;
        const goal: usize = @intCast(from);
        while (head < tail) : (head += 1) {
            const at: usize = queue[head];
            const z = at / n;
            const x = at - z * n;
            const steps = park.route.vehicleSteps(m, x, z);
            inline for (0..4) |k| {
                if (steps & (1 << k) != 0) step: {
                    // The four cardinal steps stay on the map (vehicleSteps).
                    const jx: usize = @intCast(@as(i64, @intCast(x)) + park.route.STEP_X[k]);
                    const jz: usize = @intCast(@as(i64, @intCast(z)) + park.route.STEP_Z[k]);
                    const j = jz * n + jx;
                    if (dist[j] != unknown) break :step;
                    if (j != goal and builtBeside(m, n, j, jx, jz)) break :step;
                    dist[j] = dist[at] + 1;
                    if (j == goal) return .{ .storage = storage };
                    queue[tail] = @intCast(j);
                    tail += 1;
                }
            }
        }
        a.free(storage);
        return .{};
    }

    // `Map.isBuilt` on the four sides of cell j at (x, z), without its
    // division back to coordinates.
    inline fn builtBeside(m: *const Map, n: usize, j: usize, x: usize, z: usize) bool {
        const f = m.flags;
        const built = park.map.BUILT;
        return (x > 0 and f[j - 1] & built != 0) or (x + 1 < n and f[j + 1] & built != 0) or
            (z > 0 and f[j - n] & built != 0) or (z + 1 < n and f[j + n] & built != 0);
    }

    fn priority(self: Guide, id: i32, next: Cell, goal: Cell) u32 {
        if (self.storage.len == 0) return estimate(next, goal);
        const steps = self.storage[@intCast(id)];
        return if (steps == unknown) limit * weight + estimate(next, goal) else steps * weight;
    }
};

fn solve(a: Allocator, m: *const Map, e: *const entities.Entity, to: i32, home: bool, path: *walk.Path, budget: usize, gaps: []const u32) !bool {
    return solveAround(a, m, e, to, path, .{ .home = home, .budget = budget, .gaps = gaps });
}

/// When a narrow stretch has no shoulder, one driver can take another
/// street. Try once per standstill. A stagger allows the first driver to clear.
pub fn detour(s: *Simulation, actor: *Actor) bool {
    const duty = &actor.duty;
    switch (duty.post.role) {
        .maintenance, .ranger, .medic, .security => {},
        else => return false,
    }
    const reg = &s.population.?.registry;
    const e = reg.read(duty.person) orelse return false;
    const m = &park.world.get().map;
    const yaw = duty.motor.travelHeading(m, e, actor.path.cells.items);
    const ux = @sin(yaw);
    const uz = @cos(yaw);
    var nearest: f64 = 9;
    var obstruction: ?*const entities.Entity = null;
    for (0..reg.slots(.vehicle)) |i| {
        if (i == duty.person.index) continue;
        const other = reg.read(reg.handle(.vehicle, i) orelse continue) orelse continue;
        if (!other.visible or other.role == .helicopter or @abs(e.y - other.y) > 2.5 or
            other.vx * other.vx + other.vz * other.vz > 0.25) continue;
        const dx = other.x - e.x;
        const dz = other.z - e.z;
        const ahead = ux * dx + uz * dz;
        if (ahead <= 0 or ahead >= nearest or
            @abs(uz * dx - ux * dz) > motion.halfWidth(e.role) + motion.halfWidth(other.role) + 0.25) continue;
        nearest = ahead;
        obstruction = other;
    }
    const obstacle = obstruction orelse return false;
    const home = duty.phase == .returning;
    const goal = if (home) duty.base else duty.job.cell;
    const pen = if (duty.job.task == .care) @import("../staff/dispatch_ranger.zig").exhibit(goal) else null;
    if (!(planLeg(s, actor, e, goal, home, pen, obstacle) catch return false)) return false;
    duty.motor = .{};
    duty.blocked_since = 0;
    s.ops.stats.reroutes += 1;
    return true;
}

const Leg = struct {
    home: bool = false,
    outside: bool = false,
    budget: usize = max_expansions,
    gaps: []const u32,
    obstacle: ?*const entities.Entity = null,
    pen: ?i32 = null,
    roads: bool = false,
    parking: ?*roadside.Search = null,
};

fn solveAround(a: Allocator, m: *const Map, e: *const entities.Entity, to: i32, path: *walk.Path, leg: Leg) !bool {
    const from = walk.cell(m, e);
    if (from < 0 or to < 0 or to >= m.n * m.n or !m.hasCells()) return false;
    const goal = cell(m, to);
    const apron = if (leg.home) goal else cell(m, from);
    const target = walk.center(m, to);
    const shape = motion.body(e.role);
    const reach: f64 = switch (e.role) {
        .medic => 4,
        .security => 7,
        else => 9,
    };
    const origin = key(from, start_dir);
    var frontier = std.PriorityQueue(Entry, void, Entry.order).empty;
    defer frontier.deinit(a);
    var seen = Visited.empty;
    defer seen.deinit(a);
    try seen.ensureTotalCapacity(a, @intCast(@min(leg.budget, @max(24, estimate(cell(m, from), goal) / 5))));
    try frontier.push(a, .{ .id = origin, .cost = 0, .estimate = 0 });
    try seen.put(a, origin, .{ .parent = origin, .cost = 0 });
    var memo = clearance.Turns{};
    var edges = std.HashMapUnmanaged(u32, clearance.Edges, TileKey, 80).empty;
    defer edges.deinit(a);
    var walls: std.ArrayList(u32) = .empty;
    defer walls.deinit(a);
    var expanded: usize = 0;
    var budget = leg.budget;
    var rejected: ?i32 = null;
    var turnout: ?u32 = null;
    var guide = Guide{};
    defer a.free(guide.storage);
    while (frontier.pop()) |here| {
        const entry = seen.getPtr(here.id).?;
        if (entry.closed or entry.cost != here.cost) continue;
        if (expanded >= budget) break;
        expanded += 1;
        entry.closed = true;
        // Leave the first half to the body-aware search. On tight
        // clinic approaches its legal turns can hug a building closer
        // than the coarse clearance guide permits.
        if (!leg.roads and expanded == max_expansions / 2 and expanded < leg.budget) {
            guide = try Guide.build(a, m, from, to);
            if (guide.storage.len != 0) {
                // The guide knows how far the way is: let a long one finish.
                budget = @max(budget, @min(guided_most, expanded + guided_expansions * @as(usize, guide.storage[@intCast(from)])));
                // Reorder in place. A push can only sift toward an earlier
                // slot and the queue already has room for all these entries.
                const pending = frontier.items;
                frontier.clearRetainingCapacity();
                for (pending) |item| {
                    const pos = tile(item.id);
                    try frontier.push(a, .{ .id = item.id, .cost = item.cost, .estimate = item.cost + guide.priority(pos, cell(m, pos), goal) });
                }
            }
        }
        const id = tile(here.id);
        const c = cell(m, id);
        const prev: u8 = @truncate(here.id & 15);
        const p = if (here.id == origin) Point{ .x = e.x, .y = e.y, .z = e.z } else center(m, c);
        if (leg.parking) |stops| {
            const yaw = if (prev == start_dir) stops.actor.duty.motor.yaw else headings[prev];
            if (stops.offer(m, c, prev, here.cost, yaw) and rejected == null) {
                if (clearOfGaps(m, p, shape.reach() + 0.25, leg.gaps) and try stops.available(m, id, to)) {
                    try rebuild(a, &seen, origin, here.id, path);
                    stops.actor.crew.parking = id;
                    return true;
                }
                // This curb is too close to another vehicle, a breach or
                // a barrier. Finish ranking the alternatives before probing.
                rejected = id;
            }
        } else {
            const dx = target.x - p.x;
            const dz = target.z - p.z;
            // Some legacy stations park outside. Their access tile can be
            // reached from one side only. Remember an adjacent clear stop
            // for the empty vehicle, while still seeking the exact tile.
            if (leg.outside and turnout == null and id != to and @abs(c.x - goal.x) + @abs(c.z - goal.z) == 1 and
                atJob(m, c, goal) and clearOfGaps(m, p, shape.reach() + 0.25, leg.gaps)) turnout = here.id;
            const at_site = if (leg.pen) |region| m.regionAt(c.x, c.z) == region else dx * dx + dz * dz <= reach * reach and atJob(m, c, goal);
            if (if (leg.home) id == to else at_site and clearOfGaps(m, p, shape.reach() + 0.25, leg.gaps)) {
                try rebuild(a, &seen, origin, here.id, path);
                return true;
            }
        }

        // The first position may be off center. A route that later
        // revisits this same tile must sweep from the cell center.
        const cache = try edges.getOrPut(a, if (here.id == origin) std.math.maxInt(u32) else @intCast(id));
        const exits = cache.value_ptr;
        if (!cache.found_existing) {
            exits.* = .{};
            const flags = park.route.vehicleSteps(m, @intCast(c.x), @intCast(c.z));
            for (0..8) |k| {
                if (flags & (@as(u8, 1) << @intCast(k)) == 0) continue;
                const next = Cell{ .x = c.x + park.route.STEP_X[k], .z = c.z + park.route.STEP_Z[k] };
                if (leg.roads) {
                    if (!roadside.allows(m, c, next, apron, leg.home) and
                        !roadside.allowsVerge(m, c, next, cell(m, from), leg.parking != null)) continue;
                } else if (!motion.pathStep(m, c, next, e.role)) continue;
                const road = m.isRoad(next.x, next.z);
                var cost: u32 = if (road) 10 else 15;
                if (road) cost += laneCost(m, next, k);
                if (k >= 4) cost += if (road) @as(u32, 4) else 6;
                exits.cost[k] = @intCast(cost);
            }
            try exits.gather(a, m, p, e.role, shape, &walls, here.id == origin);
        }
        for (exits.cost, 0..) |base, k| {
            if (base == 0) continue;
            const dir: u8 = @intCast(k);
            const penalty = clearance.turns[prev][dir];
            if (penalty == clearance.prohibited) continue;
            const next = Cell{ .x = c.x + park.route.STEP_X[k], .z = c.z + park.route.STEP_Z[k] };
            const dest: i32 = @intCast(m.index(next.x, next.z));
            const arrival = key(dest, dir);
            const cost = here.cost + @as(u32, base) + penalty;
            const existing = seen.getPtr(arrival);
            if (existing) |prior| {
                if (prior.closed or prior.cost <= cost) continue;
            }
            const q = center(m, next);
            if (leg.obstacle) |other| {
                const gap = 0.5 * (motion.bodyLength(e.role) + motion.bodyLength(other.role)) + 0.5;
                const ox = q.x - other.x;
                const oz = q.z - other.z;
                if (ox * ox + oz * oz < gap * gap) continue;
            }
            if (!exits.clear(m, &memo, walls.items, p, q, prev, dir, shape)) continue;
            const visit = Seen{ .parent = here.id, .cost = cost };
            if (existing) |prior| prior.* = visit else try seen.putNoClobber(a, arrival, visit);
            try frontier.push(a, .{ .id = arrival, .cost = cost, .estimate = cost + guide.priority(dest, next, goal) });
        }
    }
    if (turnout) |stop| {
        try rebuild(a, &seen, origin, stop, path);
        return true;
    }
    if (leg.parking) |stops| {
        const Clear = struct {
            gaps: []const u32,
            reach: f64,
            pub fn ok(self: @This(), map: *const Map, id: i32) bool {
                return clearOfGaps(map, walk.center(map, id), self.reach, self.gaps);
            }
        };
        if (try stops.best(m, to, rejected, Clear{ .gaps = leg.gaps, .reach = shape.reach() + 0.25 })) |stop| {
            try rebuild(a, &seen, origin, key(stop.id, stop.dir), path);
            stops.actor.crew.parking = stop.id;
            return true;
        }
    }
    return false;
}

pub const Access = struct {
    graph: u64,
    revision: i64,
    to: i32,
    x: f64,
    z: f64,
    allowed: bool,
};

/// Only needed for a long-unclaimed treatment order. Connectivity does
/// not guarantee enough clearance to turn the jeep through a gateway.
/// Use a private route so checking an alert cannot change a driver's trip.
pub fn careAccess(s: *const Simulation, actor: *Actor, to: i32) bool {
    const d = &actor.duty;
    var start = (s.population.?.registry.read(d.person) orelse return false).*;
    if (@import("vehicle_garage.zig").forPost(s, d.post)) |bay| {
        if (bay.parked(&start)) walk.place(&start, bay.apron);
    }
    const m = &park.world.get().map;
    for (&actor.care_routes) |*entry| {
        if (entry.*) |r| {
            if (r.graph == s.input.graph_version and r.revision == m.rev and r.to == to and
                r.x == start.x and r.z == start.z) return r.allowed;
        }
    }
    var scratch = walk.Path{};
    defer scratch.deinit(s.allocator);
    const pen = @import("../staff/dispatch_ranger.zig").exhibit(to);
    var fresh = @import("../staff/operation_fence.zig").Cache{};
    defer fresh.deinit(s.allocator);
    const cache = &s.ops.fences;
    const gaps = if (cache.graph == s.input.graph_version) cache.gaps.items else blk: {
        fresh.refresh(s) catch return true;
        break :blk fresh.gaps.items;
    };
    const allowed = solveAround(s.allocator, m, &start, to, &scratch, .{ .gaps = gaps, .pen = pen }) catch return true;
    const routes = &actor.care_routes;
    std.mem.copyBackwards(?Access, routes[1..], routes[0 .. routes.len - 1]);
    routes[0] = .{ .graph = s.input.graph_version, .revision = m.rev, .to = to, .x = start.x, .z = start.z, .allowed = allowed };
    return allowed;
}

pub fn plan(s: *Simulation, a: *Actor, to: i32) !bool {
    const e = s.population.?.registry.get(a.duty.person) orelse return false;
    return planFrom(s, a, e, to, null);
}

// A vehicle backing out must have a viable route from the end of its
// maneuver before the dispatcher reserves a case.
pub fn planFrom(s: *Simulation, a: *Actor, e: *const entities.Entity, to: i32, pen: ?i32) !bool {
    const d = &a.duty;
    if (d.post.role != .ranger and d.post.role != .maintenance and d.post.role != .medic and d.post.role != .security) return false;
    return planLeg(s, a, e, to, to == d.base and a.crew.stage != .driving, pen, null);
}

fn planLeg(s: *Simulation, a: *Actor, e: *const entities.Entity, to: i32, home: bool, pen: ?i32, obstacle: ?*const entities.Entity) !bool {
    const m = &park.world.get().map;
    if (to < 0 or to >= m.n * m.n) return false;
    // Derived fence data is empty after a checkpoint restart.
    try s.ops.fences.refresh(s);
    var stops: roadside.Search = undefined;
    const parking = a.crew.stage == .driving;
    if (parking) stops = .init(s, a, m, cell(m, to));
    return solveAround(s.allocator, m, e, to, &a.path, .{
        .home = home,
        .outside = home and a.duty.phase != .idle and a.duty.job.order == 0 and a.duty.seats == 0 and
            (a.duty.post.role == .maintenance or a.duty.post.role == .ranger) and
            @import("vehicle_garage.zig").forPost(s, a.duty.post) == null,
        .gaps = s.ops.fences.gaps.items,
        .obstacle = obstacle,
        .pen = pen,
        .roads = parking or a.crew.stage == .home,
        .parking = if (parking) &stops else null,
    });
}

const t = std.testing;

fn drive(s: *Simulation, a: *Actor, to: i32) !void {
    const m = &park.world.get().map;
    const reg = &s.population.?.registry;
    const h = a.duty.person;
    const e = reg.get(h).?;
    try t.expect(try plan(s, a, to));
    var motor = motion.Motor{};
    const cells = a.path.cells.items;
    for (0..1800) |_| {
        const outcome = motor.advance(m, reg, h, cells, e.role, @import("../../integration/clock.zig").TICK);
        if (outcome == .arrived) return;
        if (outcome == .blocked) {
            std.debug.print("blocked to {d}, at {d:.2} {d:.2} yaw {d:.3} index {d} route {any}\n", .{ to, e.x, e.z, motor.yaw, motor.index, cells });
            return error.Blocked;
        }
    }
    return error.Stalled;
}

test "repair, inspection and care crews drive both ways in the operations example" {
    defer park.world.shutdown();
    var book = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer book.deinit();
    const island = try @import("../../world/island.zig").create(t.allocator, &book, 12345, 128);
    defer t.allocator.free(island.bytes);
    const input = try @import("../../saves/format.zig").Capture.parse(island.bytes);
    var s = try Simulation.init(input, t.allocator);
    defer s.deinit();
    try @import("../simulation/command.zig").load(&s, @import("content").file("examples/operations.json"));
    while (s.time.tick < 1521) try s.step();
    const m = &park.world.get().map;
    const reg = &s.population.?.registry;
    for (0..reg.slots(.vehicle)) |i| reg.get(reg.handle(.vehicle, i) orelse continue).?.visible = false;
    for ([_]u32{ 6, 26, 0 }) |lot| {
        const a = s.ops.at(if (lot == 0) 29 else 30, 0).?;
        const e = reg.get(a.duty.person).?;
        const home = a.duty.base;
        try t.expect(home >= 0);
        // This exercises the road planner. The garage controller covers
        // the reverse and final alignment inside the building itself.
        walk.place(e, walk.center(m, home));
        const to = if (lot == 0)
            walk.cell(m, reg.get(reg.handle(.dinosaur, 0).?).?)
        else blk: {
            const b = s.buildings.get(lot).?;
            break :blk @import("../buildings/building_site.zig").access(m, b.definition(book.data()), b.site);
        };
        a.crew = if (lot == 0) .{} else .{ .stage = .driving };
        try drive(&s, a, to);
        if (lot == 0) {
            try t.expect(atJob(m, cell(m, walk.cell(m, e)), cell(m, to)));
        } else {
            const stop = cell(m, a.crew.parking);
            try t.expectEqual(a.crew.parking, walk.cell(m, e));
            try t.expect(roadside.parked(m, stop) and !m.isPath(stop.x, stop.z));
            try t.expect(try @import("../staff/crew_walk.zig").reachable(&s, a.crew.parking, to));
            a.crew.stage = .home;
        }
        try drive(&s, a, home);
        try t.expectEqual(home, walk.cell(m, e));
    }
}

const side = 20;
fn emptyMap(comptime n: usize) !*Map {
    const m = &park.world.get().map;
    const blank: [n * n]u8 = @splat(0);
    const deck: [n * n]f32 = @splat(0);
    var h = park.storage.host.PackedFloat32Array.fromSlice(&@as([(n + 1) * (n + 1)]f32, @splat(1)));
    defer h.deinit();
    try t.expect(m.setHeights(&h, n, 2));
    try t.expect(m.setCells(n, &blank, &blank, &blank, &blank, &blank, &blank, &blank, &blank, &blank, &deck));
    return m;
}

fn driver(m: *const Map, from: i32) entities.Entity {
    const p = walk.center(m, from);
    return .{ .role = .ranger, .x = p.x, .y = p.y, .z = p.z, .half_width = motion.halfWidth(.ranger) };
}

test "a distant gate guides the jeep around a long fence in both directions" {
    defer park.world.shutdown();
    const n = 80;
    const m = try emptyMap(n);
    const x = n / 2;
    const z = n - 8;
    for (0..n) |row| _ = m.setEdge(1, @intCast(row * (n + 1) + x), park.map.FENCE_BASIC);
    m.setGates(&.{x | (z << 12) | (1 << 24)});
    const base = 8 * n + x - 5;
    const patient = 8 * n + x + 5;
    var path = walk.Path{};
    defer path.deinit(t.allocator);
    const e = driver(m, base);
    try t.expect(try solve(t.allocator, m, &e, patient, false, &path, max_expansions, &.{}));
    const gate = std.mem.findScalar(i32, path.cells.items, z * n + x) orelse return error.MissingGate;
    try t.expect(gate > 0);
    try t.expectEqual(z * n + x - 1, path.cells.items[gate - 1]);
    const end = path.cells.items[path.cells.items.len - 1];
    try t.expect(atJob(m, cell(m, end), cell(m, patient)));
    const returning = driver(m, end);
    try t.expect(try solve(t.allocator, m, &returning, base, true, &path, max_expansions, &.{}));
    try t.expectEqual(base, path.cells.items[path.cells.items.len - 1]);
    m.setGates(&.{});
    try t.expect(!try solve(t.allocator, m, &e, patient, false, &path, max_expansions, &.{}));
}

test "a nearby job behind a fence needs a real gate and a straight crossing" {
    defer park.world.shutdown();
    const m = try emptyMap(side);
    for (0..side) |z| _ = m.setEdge(1, @intCast(z * (side + 1) + 10), park.map.FENCE_BASIC);
    const from = 4 * side + 8;
    const goal = 4 * side + 11;
    const e = driver(m, from);
    var path = walk.Path{};
    defer path.deinit(t.allocator);
    try t.expect(!atJob(m, cell(m, from), cell(m, goal)));
    try t.expect(!try solve(t.allocator, m, &e, goal, false, &path, max_expansions, &.{}));
    // Install a one-section gate well away from the direct route.
    m.setGates(&.{10 | (13 << 12) | (1 << 24)});
    try t.expect(try solve(t.allocator, m, &e, goal, false, &path, max_expansions, &.{}));
    const gate = std.mem.findScalar(i32, path.cells.items, 13 * side + 10) orelse return error.MissingGate;
    try t.expect(gate > 0);
    try t.expectEqual(13 * side + 9, path.cells.items[gate - 1]);
    try t.expect(atJob(m, cell(m, path.cells.items[path.cells.items.len - 1]), cell(m, goal)));
    var reg = entities.Registry.init(t.allocator);
    defer reg.deinit();
    const h = try reg.create(.vehicle, e);
    var motor = motion.Motor{};
    for (0..600) |_| {
        const outcome = motor.advance(m, &reg, h, path.cells.items, .ranger, @import("../../integration/clock.zig").TICK);
        if (outcome == .arrived) break;
        try t.expectEqual(.moving, outcome);
    } else return error.Stalled;
    try t.expect(@mod(walk.cell(m, reg.get(h).?), side) >= 10);
    m.setGates(&.{});
    try t.expect(!try solve(t.allocator, m, reg.get(h).?, from, true, &path, max_expansions, &.{}));
}

test "an exhausted budget, a stale target and an impassable building leave the old leg alone" {
    defer park.world.shutdown();
    const m = try emptyMap(side);
    const e = driver(m, 4 * side + 8);
    var path = walk.Path{};
    defer path.deinit(t.allocator);
    try path.set(t.allocator, &.{ 85, 86 });
    path.cursor = 1;
    try t.expect(!try solve(t.allocator, m, &e, 4 * side + 17, false, &path, 1, &.{}));
    try t.expect(!try solve(t.allocator, m, &e, -1, false, &path, max_expansions, &.{}));
    try t.expect(!try solve(t.allocator, m, &e, side * side, false, &path, max_expansions, &.{}));
    for (0..side) |z| _ = m.setCell(@intCast(z * side + 10), park.map.BUILT, 0, 0, 0, false);
    try t.expect(!try solve(t.allocator, m, &e, 4 * side + 11, false, &path, max_expansions, &.{}));
    try t.expectEqualSlices(i32, &.{ 85, 86 }, path.cells.items);
    try t.expectEqual(1, path.cursor);
}

fn allocate(a: Allocator, m: *const Map) !void {
    const e = driver(m, 4 * side + 5);
    var path = walk.Path{};
    defer path.deinit(a);
    try t.expect(try solve(a, m, &e, 11 * side + 15, true, &path, max_expansions, &.{}));
    try t.expectEqual(11 * side + 15, path.cells.items[path.cells.items.len - 1]);
}

test "planning and path publication release all storage on allocation failure" {
    defer park.world.shutdown();
    try t.checkAllAllocationFailures(t.allocator, allocate, .{try emptyMap(side)});
}

/// The owner can leave the road or the safari track. Only this short
/// approach to the nearest service lane uses a free-driving route.
pub fn reconnect(s: *Simulation, a: *Actor, to: i32) !bool {
    const e = s.population.?.registry.read(a.duty.person) orelse return false;
    return solve(s.allocator, &park.world.get().map, e, to, true, &a.path, max_expansions, &.{});
}

test "service crews park on the verge nearest the job and stay on roads in both directions" {
    defer park.world.shutdown();
    const m = try emptyMap(side);
    // A disconnected street is geometrically closer to the destination.
    // There is also a footpath from the garage to the job, and a crossing.
    for (2..18) |z| {
        for (3..7) |x| _ = m.setCell(@intCast(z * side + x), park.map.ROAD, 0, 0, 0, false);
        _ = m.setCell(@intCast(z * side + 15), park.map.ROAD, 0, 0, 0, false);
    }
    for (3..14) |x| _ = m.setCell(@intCast(9 * side + x), park.map.PATH | @as(u8, if (x < 7) park.map.ROAD else 0), 0, 0, 0, false);
    for (10..15) |z| _ = m.setCell(@intCast(z * side + 13), park.map.PATH, 0, 0, 0, false);
    m.settle();
    var s = Simulation{
        .allocator = t.allocator,
        .input = undefined,
        .time = undefined,
        .visitors = undefined,
        .population = .{ .registry = entities.Registry.init(t.allocator), .herd = undefined },
        .scenery = undefined,
    };
    const reg = &s.population.?.registry;
    defer reg.deinit();
    defer s.visits.deinit(t.allocator);
    defer s.ops.deinit(t.allocator);
    s.input.graph_version = 1;
    s.ops.fences.graph = 1;
    try s.visits.graph.ensure(t.allocator, m, 1);

    const base = 4 * side + 4;
    const to = 14 * side + 13;
    // Off the road on the grass beside the nearest connected street.
    const verge = 14 * side + 7;
    for ([_]entities.Role{ .maintenance, .medic, .security }) |role| {
        var e = driver(m, base);
        e.role = role;
        const h = try reg.create(.vehicle, e);
        defer _ = reg.remove(h);
        var a = Actor{
            .duty = .{
                .post = .{ .role = role, .lot = 1, .slot = 0, .job = null },
                .person = h,
                .next_shift = 0,
                .base = base,
            },
            .crew = .{ .stage = .driving },
        };
        defer a.deinit(t.allocator);
        try drive(&s, &a, to);
        const spot = a.crew.parking;
        try t.expectEqual(spot, walk.cell(m, reg.read(h).?));
        try t.expect(roadside.verge(m, cell(m, spot), null));
        try t.expect(@abs(spot - verge) <= 2 * side);
        for (a.path.cells.items) |id| try t.expect(m.isRoad(@mod(id, side), @divTrunc(id, side)) or @mod(id, side) == 7);
        a.crew.stage = .home;
        try drive(&s, &a, base);
        try t.expectEqual(base, walk.cell(m, reg.read(h).?));
        for (a.path.cells.items) |id| try t.expect(m.isRoad(@mod(id, side), @divTrunc(id, side)) or @mod(id, side) == 7);

        // A second truck must leave room for a colleague en route to
        // this same curb, even before the first truck has arrived.
        const other = try reg.create(.vehicle, e);
        defer _ = reg.remove(other);
        var duty = a.duty;
        duty.person = other;
        try s.ops.actors.append(t.allocator, .{ .duty = duty, .crew = .{ .stage = .driving, .parking = spot } });
        defer _ = s.ops.actors.pop();
        a.crew.stage = .driving;
        try t.expect(try plan(&s, &a, to));
        const near = walk.center(m, a.crew.parking);
        const first = walk.center(m, spot);
        const space = @sqrt((near.x - first.x) * (near.x - first.x) + (near.z - first.z) * (near.z - first.z));
        try t.expect(roadside.verge(m, cell(m, a.crew.parking), null));
        try t.expect(space >= motion.bodyLength(role) + 0.5);

        // A post on a footpath with no road access must use its walker.
        const on_path = driver(m, 12 * side + 13);
        const old = a.crew.parking;
        try t.expect(!try planFrom(&s, &a, &on_path, to, null));
        try t.expectEqual(old, a.crew.parking);
    }

    // A short, clear garage driveway is usable on the return too.
    const apron = Cell{ .x = 1, .z = 4 };
    const drive_cell = Cell{ .x = 2, .z = 4 };
    const road = Cell{ .x = 3, .z = 4 };
    try t.expect(roadside.allows(m, apron, drive_cell, apron, false));
    try t.expect(roadside.allows(m, drive_cell, road, apron, false));
    try t.expect(roadside.allows(m, road, drive_cell, apron, true));
    try t.expect(roadside.allows(m, drive_cell, apron, apron, true));
    try t.expect(!roadside.allows(m, road, drive_cell, apron, false));
}

test "empty crews returning to outside parking keep an adjacent stop only when the exact tile fails" {
    defer park.world.shutdown();
    const m = try emptyMap(side);
    const base = 7 * side + 10;
    const e = driver(m, base - 2);
    var path = walk.Path{};
    defer path.deinit(t.allocator);
    var leg = Leg{ .home = true, .gaps = &.{}, .budget = 2 };
    // Exhaust the search after reaching the tile beside the post.
    try t.expect(!try solveAround(t.allocator, m, &e, base, &path, leg));
    leg.outside = true;
    try t.expect(try solveAround(t.allocator, m, &e, base, &path, leg));
    try t.expectEqualSlices(i32, &.{base - 1}, path.cells.items);
    // With a clear approach and time to reach it, still finish on the
    // original parking cell. A fence across the approach invalidates both.
    leg.budget = max_expansions;
    try t.expect(try solveAround(t.allocator, m, &e, base, &path, leg));
    try t.expectEqualSlices(i32, &.{ base - 1, base }, path.cells.items);
    for (0..side) |z| _ = m.setEdge(1, @intCast(z * (side + 1) + 10), park.map.FENCE_HIGH);
    try t.expect(!try solveAround(t.allocator, m, &e, base, &path, leg));
}
