//! The driving search reaches road cells with a known heading. Only let
//! a crew out along an edge of the road, with a separate walk to the job.
const std = @import("std");
const park = @import("park");
const motion = @import("vehicle_motion.zig");
const walk = @import("../staff/staff_walk.zig");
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

// A geometric lower bound lets the common case stop as soon as its
// closest possible curb is reached. A disconnected road is only a hint.
// Beyond the local window, rely on the normal driving search budget.
fn lowerBound(m: *const Map, goal: Cell) i64 {
    const radius = 40;
    var best: i64 = radius * radius + 1;
    var z = @max(0, goal.z - radius);
    while (z <= @min(m.n - 1, goal.z + radius)) : (z += 1) {
        var x = @max(0, goal.x - radius);
        while (x <= @min(m.n - 1, goal.x + radius)) : (x += 1) {
            const c = Cell{ .x = x, .z = z };
            const distance = square(c, goal);
            if (distance < best and curb(m, c, null)) best = distance;
        }
    }
    return if (best <= radius * radius) best else -1;
}

const Stop = struct {
    id: i32,
    dir: u8,
    distance: i64,
    cost: u32,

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
        const candidate = Stop{ .id = @intCast(m.index(c.x, c.z)), .dir = dir, .distance = square(c, self.goal), .cost = cost };
        if (self.count == self.ranked.len and !candidate.before(self.ranked[self.count - 1])) return false;
        if (!curb(m, c, if (dir < park.route.STEP_X.len) dir else null)) return false;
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

    pub fn available(self: *const Search, m: *const Map, id: i32, to: i32) !bool {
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
        return @import("../staff/crew_walk.zig").reachable(self.sim, id, to);
    }
};
