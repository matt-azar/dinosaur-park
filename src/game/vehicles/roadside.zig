//! The driving search reaches road cells with a known heading. A crew
//! parks off the road on the verge beside it, parallel to the road, and
//! walks to the job. Only where no verge is near does it stop along an
//! edge of the road itself (Matt, 2026-12-19: "make them park off the
//! road instead of blocking the road").
const std = @import("std");
const park = @import("park");
const motion = @import("vehicle_motion.zig");
const walk = @import("../staff/staff_walk.zig");
const walk_crew = @import("../staff/crew_walk.zig");
const Actor = @import("../staff/operation_records.zig").Actor;
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Map = park.map.Map;
const Cell = park.map.Cell;

fn square(a: Cell, b: Cell) i64 {
    const x = a.x - b.x;
    const z = a.z - b.z;
    return x * x + z * z;
}

// A garage apron can be just behind the pavement. Don't let the driver
// take a shortcut over land to connect two otherwise separate streets.
pub fn allows(m: *const Map, from: Cell, to: Cell, apron: Cell, home: bool) bool {
    if (m.isRoad(from.x, from.z) and m.isRoad(to.x, to.z)) {
        // Keep the wheels on the road around bends.
        return from.x == to.x or from.z == to.z or (m.isRoad(from.x, to.z) and m.isRoad(to.x, from.z));
    }

    // The same short driveway must work in both directions. The only
    // transition is from the apron onto a road, or its reverse on return.
    if ((from.x != to.x and from.z != to.z) or m.isRoad(apron.x, apron.z)) return false;
    const near = if (home) to else from;
    if (m.isRoad(near.x, near.z)) return false;
    for ([_]Cell{ from, to }) |c| {
        if (m.isRoad(c.x, c.z)) continue;
        if (square(apron, c) > 9 or m.isPath(c.x, c.z) or m.isTrack(c.x, c.z) or m.isBridge(c.x, c.z)) return false;
    }
    return true;
}

// Open ground a parked truck may stand on: no road, path, track, bridge,
// building, tree or water.
fn ground(m: *const Map, c: Cell) bool {
    if (!m.inBounds(c.x, c.z) or m.isRoad(c.x, c.z) or m.isPath(c.x, c.z) or m.isTrack(c.x, c.z) or m.isBridge(c.x, c.z) or m.isBuilt(c.x, c.z)) return false;
    return m.isWalkable(c.x, c.z) and m.isDrivable(c.x, c.z) and !m.isWater(c.x, c.z) and m.treeAt(c.x, c.z) == 0;
}

// Open ground with the road next to it.
fn beside(m: *const Map, c: Cell) bool {
    if (!ground(m, c)) return false;
    return m.isRoad(c.x - 1, c.z) or m.isRoad(c.x + 1, c.z) or m.isRoad(c.x, c.z - 1) or m.isRoad(c.x, c.z + 1);
}

/// A parking spot on the verge: open ground beside a straight run of
/// road, with room along it for the truck. It faces along the road, so
/// the last step onto it runs that way too.
pub fn verge(m: *const Map, c: Cell, dir: ?u8) bool {
    if (!ground(m, c)) return false;
    for ([_][2]i64{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } }) |side| {
        const r = Cell{ .x = c.x + side[0], .z = c.z + side[1] };
        if (!m.isRoad(r.x, r.z) or m.fenceBetween(c.x, c.z, r.x, r.z) != 0) continue;
        const ax = side[1];
        const az = side[0];
        if (!m.isRoad(r.x + ax, r.z + az) or !m.isRoad(r.x - ax, r.z - az)) continue;
        if (!ground(m, .{ .x = c.x + ax, .z = c.z + az }) or !ground(m, .{ .x = c.x - ax, .z = c.z - az })) continue;
        const step = dir orelse return true;
        if (step < 4 and park.route.STEP_X[step] * ax + park.route.STEP_Z[step] * az != 0) return true;
    }
    return false;
}

/// Where a crew may have parked: the verge, or the curb where there was none.
pub fn parked(m: *const Map, c: Cell) bool {
    return verge(m, c, null) or curb(m, c, null);
}

/// Off the road onto the verge to park, along it to the spot, and off it
/// again from where the truck stood. Nowhere else does a crew cross the
/// grass beside a road.
pub fn allowsVerge(m: *const Map, from: Cell, to: Cell, origin: Cell, parking: bool) bool {
    const along = from.x == to.x or from.z == to.z;
    const leaving = from.eql(origin) and beside(m, from);
    if (!parking and !leaving) return false;
    if (m.isRoad(from.x, from.z)) return parking and beside(m, to);
    if (!beside(m, from)) return false;
    return (m.isRoad(to.x, to.z) and leaving) or (along and beside(m, to));
}

pub fn curb(m: *const Map, c: Cell, dir: ?u8) bool {
    if (!m.isRoad(c.x, c.z) or m.isPath(c.x, c.z) or m.isBridge(c.x, c.z) or !m.isWalkable(c.x, c.z)) return false;
    // Park parallel to the road. The starting pose may already be parked.
    const west = m.isRoad(c.x - 1, c.z);
    const east = m.isRoad(c.x + 1, c.z);
    const north = m.isRoad(c.x, c.z - 1);
    const south = m.isRoad(c.x, c.z + 1);
    const along_x = (west or east) and !(north and south);
    const along_z = (north or south) and !(west and east);
    const step = dir orelse return along_x or along_z;
    return (park.route.STEP_Z[step] == 0 and along_x) or (park.route.STEP_X[step] == 0 and along_z);
}

// A stop in the road counts as this many cells farther than one on the
// verge: a short walk more is worth leaving the road clear.
const in_road = 15;

fn score(distance: i64, on_road: bool) i64 {
    if (!on_road) return distance;
    const d = std.math.sqrt(@as(u64, @intCast(distance)));
    const far: i64 = @intCast(d + in_road);
    return far * far;
}

// A geometric lower bound lets the common case stop as soon as its
// closest possible stop is reached. A disconnected road is only a hint.
// Beyond the local window, rely on the normal driving search budget.
fn lowerBound(m: *const Map, goal: Cell) i64 {
    const radius = 40;
    var best: i64 = std.math.maxInt(i64);
    var z = @max(0, goal.z - radius);
    while (z <= @min(m.n - 1, goal.z + radius)) : (z += 1) {
        var x = @max(0, goal.x - radius);
        while (x <= @min(m.n - 1, goal.x + radius)) : (x += 1) {
            const c = Cell{ .x = x, .z = z };
            const distance = square(c, goal);
            if (distance > radius * radius or distance >= best) continue;
            if (verge(m, c, null)) {
                best = distance;
            } else if (curb(m, c, null)) best = @min(best, score(distance, true));
        }
    }
    return if (best == std.math.maxInt(i64)) -1 else best;
}

const Stop = struct {
    id: i32,
    dir: u8,
    distance: i64,
    cost: u32,
    on_road: bool = false,

    fn before(a: Stop, b: Stop) bool {
        if (a.distance != b.distance) return a.distance < b.distance;
        if (a.cost != b.cost) return a.cost < b.cost;
        return a.id < b.id;
    }
};

pub const Search = struct {
    sim: *Simulation,
    actor: *Actor,
    goal: Cell,
    // A blocked street must not start a walking search for every
    // heading the driver considered. Keep the closest distinct stops.
    ranked: [16]Stop = undefined,
    count: usize = 0,
    minimum: i64 = -1,

    pub fn init(s: *Simulation, a: *Actor, m: *const Map, goal: Cell) Search {
        return .{ .sim = s, .actor = a, .goal = goal, .minimum = lowerBound(m, goal) };
    }

    pub fn offer(self: *Search, m: *const Map, c: Cell, dir: u8, cost: u32, heading: f64) bool {
        const step: ?u8 = if (dir < park.route.STEP_X.len) dir else null;
        const on_road = !verge(m, c, step);
        if (on_road and !curb(m, c, step)) return false;
        const candidate = Stop{ .id = @intCast(m.index(c.x, c.z)), .dir = dir, .distance = score(square(c, self.goal), on_road), .cost = cost, .on_road = on_road };
        if (self.count == self.ranked.len and !candidate.before(self.ranked[self.count - 1])) return false;
        var at: usize = 0;
        for (self.ranked[0..self.count]) |other| {
            if (other.id == candidate.id) return false;
            if (other.before(candidate)) at += 1;
        }
        const p = m.cellCenter(c.x, c.z);
        if (!m.bodyFits(p.x, p.z, heading, &.{motion.fullBody(self.actor.duty.post.role)}, park.map.BODY_ALL | park.map.BODY_WALLS)) return false;
        self.count = @min(self.ranked.len, self.count + 1);
        std.mem.copyBackwards(Stop, self.ranked[at + 1 .. self.count], self.ranked[at .. self.count - 1]);
        self.ranked[at] = candidate;
        return candidate.distance == self.minimum;
    }

    /// The crew walks from where it parks. Of the ranked stops, take the
    /// shortest walk, counting a stop in the road as `in_road` cells more.
    pub fn best(self: *const Search, m: *const Map, to: i32, skip: ?i32, clear: anytype) !?Stop {
        var pick: ?Stop = null;
        var shortest: usize = std.math.maxInt(usize);
        for (self.ranked[0..self.count]) |stop| {
            if (skip == stop.id or !clear.ok(m, stop.id)) continue;
            if (!self.free(m, stop.id)) continue;
            const cells = try walk_crew.walkLength(self.sim, stop.id, to) orelse continue;
            const length = cells + if (stop.on_road) @as(usize, in_road) else 0;
            if (length < shortest) {
                shortest = length;
                pick = stop;
            }
        }
        return pick;
    }

    // No other vehicle is parked there or on its way to park there.
    fn free(self: *const Search, m: *const Map, id: i32) bool {
        const p = walk.center(m, id);
        const d = &self.actor.duty;
        const reg = &self.sim.population.?.registry;
        for (self.sim.ops.actors.items) |*other| {
            const o = &other.duty;
            if (o.person.kind != .vehicle or o.person.eql(d.person) or o.post.role == .helicopter) continue;
            const e = reg.read(o.person) orelse continue;
            if (!e.visible or (e.vx * e.vx + e.vz * e.vz > 0.25 and other.crew.stage != .driving)) continue;
            const spot = if (other.crew.stage == .driving and other.crew.parking >= 0)
                walk.center(m, other.crew.parking)
            else
                park.map.Point{ .x = e.x, .y = e.y, .z = e.z };
            const dx = spot.x - p.x;
            const dz = spot.z - p.z;
            const gap = (motion.bodyLength(o.post.role) + motion.bodyLength(d.post.role)) * 0.5 + 0.5;
            if (@abs(spot.y - p.y) < 2.5 and dx * dx + dz * dz < gap * gap) return false;
        }
        return true;
    }

    pub fn available(self: *const Search, m: *const Map, id: i32, to: i32) !bool {
        return self.free(m, id) and try walk_crew.reachable(self.sim, id, to);
    }
};
