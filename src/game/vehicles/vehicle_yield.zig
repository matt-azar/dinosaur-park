//! Two crews that meet nose to nose on a one-lane way cannot pass. The
//! one with the shorter way back reverses to the nearest cell where the
//! other can get by, waits there until it has gone past, then plans its
//! route again. A bus or an owner-driven vehicle never backs up. The
//! reverse leg is saved with the crew, so a reload resumes it.
const std = @import("std");
const park = @import("park");
const records = @import("../staff/operation_records.zig");
const entities = @import("../simulation/entities.zig");
const motion = @import("vehicle_motion.zig");
const clock = @import("../../integration/clock.zig");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Actor = records.Actor;
const Handle = entities.Handle;
const Entity = entities.Entity;
const Role = entities.Role;
const Map = park.map.Map;
const Cell = park.map.Cell;
const pi: f64 = std.math.pi;

/// Most cells a crew backs up. 48 m on the standard grid.
pub const most = 24;
// Cells looked at for a way back. A one-lane way rarely branches much.
const budget = 1024;
const back_speed = 2.0;
const back_accel = 3.0;
const turn_rate = 1.5;
// Give up backing if held this long, and stop waiting after this long.
const stuck_limit = 8 * clock.HZ;
const wait_limit = 20 * clock.HZ;

pub const Stage = enum { none, backing, waiting };

pub const Yield = struct {
    stage: Stage = .none,
    other: ?Handle = null,
    // Cell centers to reverse through, in order. The last is the spot.
    cells: [most]i32 = @splat(-1),
    count: u8 = 0,
    at: u8 = 0,
    // The last tick with progress while backing, or the tick the
    // vehicle reached its spot.
    since: u64 = 0,
    // When this vehicle was first held. A reverse that fails hands the
    // original wait back, so the usual 12 s limit still ends the episode.
    held: u64 = 0,

    pub fn valid(self: *const Yield, s: *Simulation, a: *const Actor) bool {
        if (self.stage == .none) return std.meta.eql(self.*, Yield{});
        if (!backs(a.duty.post.role) or a.garage.stage != .none) return false;
        const other = self.other orelse return false;
        if (other.kind != .vehicle or other.eql(a.duty.person) or self.since > s.time.tick or self.held > self.since) return false;
        if (self.count == 0 or self.count > most or !a.duty.motor.oriented) return false;
        if (if (self.stage == .waiting) self.at != self.count else self.at >= self.count) return false;
        const m = &park.world.get().map;
        for (self.cells, 0..) |id, i| {
            if (i < self.count) {
                if (id < 0 or id >= m.n * m.n) return false;
                // Each cell is a side neighbor of the one before it.
                if (i > 0) {
                    const prev = self.cells[i - 1];
                    const dx = @abs(@mod(id, m.n) - @mod(prev, m.n));
                    const dz = @abs(@divTrunc(id, m.n) - @divTrunc(prev, m.n));
                    if (dx + dz != 1) return false;
                }
            } else if (id != -1) return false;
        }
        return true;
    }
};

fn backs(role: Role) bool {
    return switch (role) {
        .maintenance, .ranger, .medic, .security => true,
        else => false,
    };
}

const V = struct {
    x: f64,
    z: f64,
    fn of(e: *const Entity) V {
        return .{ .x = e.x, .z = e.z };
    }
    fn sub(a: V, b: V) V {
        return .{ .x = a.x - b.x, .z = a.z - b.z };
    }
    fn dot(a: V, b: V) f64 {
        return a.x * b.x + a.z * b.z;
    }
    fn len(a: V) f64 {
        return @sqrt(a.dot(a));
    }
    fn heading(yaw: f64) V {
        return .{ .x = @sin(yaw), .z = @cos(yaw) };
    }
};

fn middle(m: *const Map, id: i32) V {
    const c = Cell{ .x = @mod(id, m.n), .z = @divTrunc(id, m.n) };
    const p = m.cellCenter(c.x, c.z);
    return .{ .x = p.x, .z = p.z };
}

fn segment(p: V, a: V, b: V) f64 {
    const ab = b.sub(a);
    const l = ab.dot(ab);
    const t = if (l < 1e-12) 0 else std.math.clamp(p.sub(a).dot(ab) / l, 0, 1);
    return p.sub(.{ .x = a.x + ab.x * t, .z = a.z + ab.z * t }).len();
}

/// Someone is backing up so this vehicle can pass, and getting on with
/// it. A reverse held up for long does not stop the other from giving up.
pub fn awaited(s: *const Simulation, h: Handle) bool {
    for (s.ops.actors.items) |*a| {
        const y = &a.yield;
        if (y.stage == .backing and y.other != null and y.other.?.eql(h) and s.time.tick - y.since < 2 * clock.HZ) return true;
    }
    return false;
}

fn manual(s: *Simulation, h: Handle) bool {
    return @import("vehicle_manual.zig").active(s, h);
}

fn driving(a: *const Actor) bool {
    return switch (a.duty.phase) {
        .outbound, .returning, .delivering, .driving => true,
        else => false,
    };
}

// The crew stopped nose to nose with this one, if any.
fn opposite(s: *Simulation, a: *Actor, e: *const Entity) ?*Actor {
    const m = &park.world.get().map;
    const reg = &s.population.?.registry;
    const ours = V.heading(a.duty.motor.travelHeading(m, e, a.path.cells.items));
    var best: ?*Actor = null;
    var nearest = std.math.inf(f64);
    for (s.ops.actors.items) |*b| {
        if (b == a or b.duty.person.kind != .vehicle or b.garage.stage != .none or b.yield.stage != .none) continue;
        if (b.path.cells.items.len <= b.duty.motor.index or !driving(b)) continue;
        const o = reg.read(b.duty.person) orelse continue;
        if (!o.visible or o.vehicle != null or @abs(o.y - e.y) > 2.5 or o.vx * o.vx + o.vz * o.vz > 0.01) continue;
        const d = V.of(o).sub(V.of(e));
        const ahead = d.dot(ours);
        // Bumper to bumper. Anything farther apart is held by something else.
        const reach = (motion.bodyLength(e.role) + motion.bodyLength(o.role)) * 0.5 + 1.5;
        if (ahead <= 0 or ahead > reach or ahead >= nearest) continue;
        if (@abs(d.z * ours.x - d.x * ours.z) > motion.halfWidth(e.role) + motion.halfWidth(o.role) + 0.3) continue;
        const theirs = V.heading(b.duty.motor.travelHeading(m, o, b.path.cells.items));
        if (theirs.dot(ours) > -0.5 or !b.duty.motor.oriented) continue;
        if (between(reg, e, o, ours, ahead)) continue;
        nearest = ahead;
        best = b;
    }
    return best;
}

// A guest, worker or animal stands in the gap between the two bumpers. The crowd
// rule lets the drivers creep through it, so no one needs to back up.
fn between(reg: *const entities.Registry, e: *const Entity, o: *const Entity, dir: V, ahead: f64) bool {
    const wide = @max(motion.halfWidth(e.role), motion.halfWidth(o.role)) + 0.4;
    for ([_]entities.Kind{ .guest, .staff, .dinosaur }) |kind| {
        for (0..reg.slots(kind)) |i| {
            const p = reg.read(reg.handle(kind, i) orelse continue) orelse continue;
            if (!p.visible or p.vehicle != null or @abs(p.y - e.y) > 2.5) continue;
            const d = V.of(p).sub(V.of(e));
            const along = d.dot(dir);
            if (along > motion.bodyLength(e.role) * 0.5 and along < ahead - motion.bodyLength(o.role) * 0.5 and @abs(d.z * dir.x - d.x * dir.z) < wide) return true;
        }
    }
    return false;
}

// Another vehicle stands on this cell of the way back.
fn parked(reg: *const entities.Registry, us: Handle, o: *const Entity, at: V, role: Role) bool {
    for (0..reg.slots(.vehicle)) |i| {
        if (i == us.index) continue;
        const v = reg.read(reg.handle(.vehicle, i) orelse continue) orelse continue;
        if (v == o or !v.visible or v.role == .helicopter or v.vehicle != null) continue;
        if (at.sub(V.of(v)).len() < (motion.bodyLength(role) + motion.bodyLength(v.role)) * 0.5 + 0.3) return true;
    }
    return false;
}

const Back = struct { cells: [most]i32 = @splat(-1), count: u8 = 0 };

// Breadth first from the vehicle's cell, straight back for the first two
// cells, to the nearest cell whose center keeps the whole body clear of
// the other's remaining route. Null if there is none within reach.
fn wayBack(reg: *const entities.Registry, a: *const Actor, e: *const Entity, b: *const Actor, o: *const Entity) ?Back {
    const m = &park.world.get().map;
    const role = a.duty.post.role;
    const nose = V.heading(a.duty.motor.yaw);
    const route = b.path.cells.items[b.duty.motor.index..];
    const clear = motion.bodyLength(role) * 0.5 + motion.halfWidth(o.role) + 0.6;
    const apart = (motion.bodyLength(role) + motion.bodyLength(o.role)) * 0.5;
    const shape = motion.body(role);
    const mode = park.map.BODY_WALLS | park.map.BODY_GATES;
    const Node = struct { id: i32, parent: u16, depth: u8 };
    var queue: [budget]Node = undefined;
    const start = m.cellOf(e.x, e.z);
    if (!m.inBounds(start.x, start.z)) return null;
    // Every cell within reach of the start, most cells each way.
    const span = 2 * most + 1;
    var seen = std.StaticBitSet(span * span).empty;
    seen.set(most * span + most);
    queue[0] = .{ .id = @intCast(m.index(start.x, start.z)), .parent = 0, .depth = 0 };
    var n: usize = 1;
    var head: usize = 0;
    while (head < n) : (head += 1) {
        const node = queue[head];
        if (node.depth >= most) continue;
        const from = Cell{ .x = @mod(node.id, m.n), .z = @divTrunc(node.id, m.n) };
        const here = if (head == 0) V.of(e) else middle(m, node.id);
        for ([_][2]i64{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } }) |dir| {
            const to = Cell{ .x = from.x + dir[0], .z = from.z + dir[1] };
            if (!m.inBounds(to.x, to.z) or !motion.canStep(m, from, to, role)) continue;
            const id: i32 = @intCast(m.index(to.x, to.z));
            const slot: usize = @intCast((to.z - start.z + most) * span + (to.x - start.x + most));
            if (seen.isSet(slot)) continue;
            const at = middle(m, id);
            const move = at.sub(here);
            // Reverse in a straight line until the body has room to turn.
            if (node.depth < 2 and move.dot(nose) > -0.5 * move.len()) continue;
            if (at.sub(V.of(o)).len() < apart or parked(reg, a.duty.person, o, at, role)) continue;
            if (n == budget) return null;
            seen.set(slot);
            queue[n] = .{ .id = id, .parent = @intCast(head), .depth = node.depth + 1 };
            n += 1;
            // Facing the cell we backed out of, the body must fit here.
            const yaw = std.math.atan2(-move.x, -move.z);
            if (!m.bodyFits(at.x, at.z, yaw, &.{shape}, mode)) continue;
            var gap = at.sub(V.of(o)).len();
            var prev = V.of(o);
            for (route) |cell| {
                if (gap < clear) break;
                const next = middle(m, cell);
                gap = @min(gap, segment(at, prev, next));
                prev = next;
            }
            if (gap < clear) continue;
            var back = Back{ .count = node.depth + 1 };
            var i = n - 1;
            var k: usize = back.count;
            while (k > 0) : (k -= 1) {
                back.cells[k - 1] = queue[i].id;
                i = queue[i].parent;
            }
            return back;
        }
    }
    return null;
}

/// A crew held nose to nose. Decide which one backs up and start it.
/// True when either vehicle now backs up.
pub fn resolve(s: *Simulation, a: *Actor) bool {
    const reg = &s.population.?.registry;
    const e = reg.read(a.duty.person) orelse return false;
    if (a.duty.person.kind != .vehicle or a.garage.stage != .none or a.yield.stage != .none or !a.duty.motor.oriented) return false;
    const b = opposite(s, a, e) orelse return false;
    const o = reg.read(b.duty.person).?;
    const ours: ?Back = if (backs(a.duty.post.role) and !manual(s, a.duty.person)) wayBack(reg, a, e, b, o) else null;
    const theirs: ?Back = if (backs(b.duty.post.role) and !manual(s, b.duty.person)) wayBack(reg, b, o, a, e) else null;
    const mine = if (ours) |w| w.count else most + 1;
    const other = if (theirs) |w| w.count else most + 1;
    if (mine > most and other > most) return false;
    // The shorter way back reverses. On a tie, the lower vehicle number.
    const us = mine < other or (mine == other and a.duty.person.index < b.duty.person.index);
    const who = if (us) a else b;
    const way = (if (us) ours else theirs).?;
    const held = if (who.duty.blocked_since != 0) who.duty.blocked_since else s.time.tick;
    who.yield = .{ .stage = .backing, .other = (if (us) b else a).duty.person, .cells = way.cells, .count = way.count, .since = s.time.tick, .held = held };
    who.duty.motor.speed = 0;
    s.ops.stats.reroutes += 1;
    return true;
}

/// Reverse along the saved cells, then wait for the other to go past.
pub fn step(s: *Simulation, a: *Actor) motion.Outcome {
    const y = &a.yield;
    const d = &a.duty;
    const reg = &s.population.?.registry;
    const e = reg.get(d.person).?;
    const m = &park.world.get().map;
    if (!d.motor.oriented) {
        // Dispatch planned a new leg. It starts from here.
        a.yield = .{};
        return .waiting;
    }
    if (y.stage == .waiting) {
        if (gone(s, a, e)) return carryOn(s, a, 0);
        if (s.time.tick - y.since >= wait_limit) return carryOn(s, a, y.held);
        walk.halt(e);
        return .waiting;
    }
    if (s.time.tick - y.since >= stuck_limit) return carryOn(s, a, y.held);
    const dt = @import("../staff/staff_effort.zig").tick(s, d.person);
    var target = middle(m, y.cells[y.at]);
    var delta = target.sub(V.of(e));
    if (delta.len() < 0.02) {
        y.at += 1;
        if (y.at == y.count) {
            y.stage = .waiting;
            y.since = s.time.tick;
            d.motor.speed = 0;
            walk.halt(e);
            return .waiting;
        }
        target = middle(m, y.cells[y.at]);
        delta = target.sub(V.of(e));
    }
    const distance = delta.len();
    const dir = V{ .x = delta.x / distance, .z = delta.z / distance };
    var remain = distance;
    var prev = target;
    for (y.cells[y.at + 1 .. y.count]) |id| {
        const next = middle(m, id);
        remain += next.sub(prev).len();
        prev = next;
    }
    const want = std.math.atan2(-dir.x, -dir.z);
    const err = park.map.wrapPi(want - d.motor.yaw);
    const turn = std.math.clamp(err, -turn_rate * dt, turn_rate * dt);
    // Crawl while the nose swings round a corner.
    const top: f64 = if (@abs(err - turn) > 0.35) 0.6 else back_speed;
    const speed = @min(top, d.motor.speed + back_accel * dt, @sqrt(2 * back_accel * remain) + 0.15);
    const move = @min(distance, speed * dt);
    const to = V{ .x = e.x + dir.x * move, .z = e.z + dir.z * move };
    const yaw = park.map.wrapPi(d.motor.yaw + turn);
    const mode = park.map.BODY_WALLS | park.map.BODY_GATES;
    const fits = motion.canStep(m, m.cellOf(e.x, e.z), m.cellOf(to.x, to.z), d.post.role) and
        m.bodySweep(e.x, e.z, d.motor.yaw, to.x, to.z, yaw, &.{motion.body(d.post.role)}, mode) >= 1;
    @import("vehicle_travel.zig").requestRoom(s, e, d.motor.yaw, -speed);
    if (!fits or !motion.apronClear(reg, d.person, to.x, to.z, &d.motor)) {
        d.motor.speed = 0;
        walk.halt(e);
        return .waiting;
    }
    y.since = s.time.tick;
    d.distance += move;
    d.motor.speed = speed;
    d.motor.yaw = yaw;
    e.vx = (to.x - e.x) / dt;
    e.vz = (to.z - e.z) / dt;
    e.x = to.x;
    e.z = to.z;
    e.y = m.roadY(to.x, to.z);
    return .moving;
}

// The other vehicle is out of the way: it has left, or its body is
// clear of this one and this one is behind it.
fn gone(s: *Simulation, a: *const Actor, e: *const Entity) bool {
    const reg = &s.population.?.registry;
    const h = a.yield.other.?;
    const o = reg.read(h) orelse return true;
    const b = s.ops.find(h) orelse return true;
    if (!o.visible or o.vehicle != null or !driving(b) or b.path.cells.items.len <= b.duty.motor.index) return true;
    const d = V.of(o).sub(V.of(e));
    const room = (motion.bodyLength(e.role) + motion.bodyLength(o.role)) * 0.5 + 2;
    if (d.len() < room) return false;
    return d.dot(V.heading(b.duty.motor.yaw)) > 0;
}

fn carryOn(s: *Simulation, a: *Actor, held: u64) motion.Outcome {
    const d = &a.duty;
    const e = s.population.?.registry.get(d.person).?;
    a.yield = .{};
    d.motor = .{};
    walk.halt(e);
    const target = if (d.phase == .returning) d.base else d.job.cell;
    const pen = if (d.job.task == .care) @import("../staff/dispatch_ranger.zig").exhibit(target) else null;
    const planned = @import("vehicle_route.zig").planFrom(s, a, e, target, pen) catch false;
    if (!planned) return .blocked;
    s.ops.stats.reroutes += 1;
    // A failed reverse keeps the first wait, so the crew gives up soon
    // instead of meeting the other again and again.
    d.blocked_since = held;
    return .waiting;
}

const walk = @import("../staff/staff_walk.zig");
