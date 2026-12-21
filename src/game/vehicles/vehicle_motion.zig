//! Travel one routed leg on the simulation clock. The host owns the route,
//! visible registry record and job. Only the progress and steering live here.
//! The curve samples, body probes and traffic checks allocate no tick storage.
const std = @import("std");
const park = @import("park");
const entities = @import("../simulation/entities.zig");
const Registry = entities.Registry;
const Handle = entities.Handle;
const Entity = entities.Entity;
const Role = entities.Role;
const Map = park.map.Map;
const Point = park.map.Point;
const Cell = park.map.Cell;
const pi = std.math.pi;

pub const Outcome = enum { moving, waiting, arrived, blocked };

const Profile = struct {
    length: f64 = 4.2,
    width: f64 = 2.1,
    accel: f64 = 5,
    brake: f64 = 10,
    top: f64 = 11,

    fn of(kind: Role) Profile {
        // Vehicle._ready, Vehicle._accel_rate and Medic.setup.
        return switch (kind) {
            .bus => .{ .length = 8, .width = 2.8, .accel = 3.2, .brake = 7, .top = 10.5 },
            .maintenance => .{ .length = 4.9, .width = 2.2, .accel = 4, .brake = 8.5 },
            .tour => .{ .length = 5.6, .width = 2.3, .accel = 2.6, .top = 4.5 },
            .old_truck => .{ .length = 4.4 },
            .medic, .security => .{ .length = 3, .width = 1.5, .accel = 6, .brake = 14, .top = 10 },
            else => .{},
        };
    }

    fn shape(p: Profile) park.map.Shape {
        const radius = p.length * 0.5 + 0.2;
        return .{ .front = radius, .back = radius, .half = @min(0.75, p.width * 0.5), .pivot = 0, .round = 0, .most = 0, .angle = 0 };
    }
};

/// A parked truck is hidden until it leaves its garage. Give traffic
/// already on the road enough time to pass before entering the same lane.
pub fn canPullOut(reg: *Registry, h: Handle) bool {
    const e = reg.get(h) orelse return false;
    if (e.visible or (e.role != .maintenance and e.role != .ranger)) return true;
    return clearanceAt(reg, h, e);
}

/// Time to get from the apron to the other side of a four-cell road.
/// A visible vehicle inside its bay must check the lane it will enter.
pub fn clearanceAt(reg: *Registry, h: Handle, e: *const Entity) bool {
    const us = Profile.of(e.role);
    // Time from rest to clear the width of a four-cell road plus the rear
    // of the truck. A bus can accelerate on the approach to the workshop.
    const seconds = @sqrt(2 * (4 * park.world.get().map.cellSize() + us.length) / us.accel);
    for (0..reg.slots(.vehicle)) |i| {
        if (i == h.index) continue;
        const other = reg.get(reg.handle(.vehicle, i) orelse continue) orelse continue;
        if (!other.visible or other.role == .helicopter or other.role == .tour or @abs(other.y - e.y) > 2.5) continue;
        const them = Profile.of(other.role);
        const dx = e.x - other.x;
        const dz = e.z - other.z;
        const gap = (us.length + them.length) * 0.5 + 0.5;
        // Leave a bus room to turn out of a nearby stop as well as
        // passing on the straight. Its rear swings across the adjacent lane.
        const clearance = if (other.role == .bus) gap + them.length else gap;
        if (dx * dx + dz * dz < clearance * clearance) return false;
        const speed = @sqrt(other.vx * other.vx + other.vz * other.vz);
        if (speed < 0.01) continue;
        const ahead = (dx * other.vx + dz * other.vz) / speed;
        if (ahead <= 0 or ahead > gap + them.top * seconds) continue;
        const side = @abs(dx * other.vz - dz * other.vx) / speed;
        if (side < (us.width + them.width) * 0.5 + 0.1) return false;
    }
    return true;
}

/// The route planner and the driver use the same bumper and flank limits.
pub fn body(kind: Role) park.map.Shape {
    return Profile.of(kind).shape();
}

pub fn halfWidth(kind: Role) f64 {
    return Profile.of(kind).width * 0.5;
}

pub fn fullBody(kind: Role) park.map.Shape {
    var shape = body(kind);
    shape.half = halfWidth(kind) + 0.15;
    return shape;
}

pub fn bodyLength(kind: Role) f64 {
    return Profile.of(kind).length;
}

fn cellAt(m: *const Map, id: i32) ?Cell {
    if (id < 0 or id >= m.n * m.n) return null;
    return .{ .x = @mod(id, m.n), .z = @divTrunc(id, m.n) };
}

/// The same centerline as ParkMap.track_point. A two-cell track uses the
/// shared corner. On whole bends project it onto the terrain's center arc.
pub fn trackPoint(m: *const Map, cell: i32) ?Point {
    const c = cellAt(m, cell) orelse return null;
    if (!m.isTrack(c.x, c.z)) return null;
    var p = m.cellCenter(c.x, c.z);
    const w = m.cellSize();
    if (m.isTrack(c.x + 1, c.z) and m.isTrack(c.x, c.z + 1) and m.isTrack(c.x + 1, c.z + 1)) {
        p.x += w * 0.5;
        p.z += w * 0.5;
    }
    const code = park.ground.bendCode(m, c.x, c.z);
    if (code >= 401 and code < 465) {
        const b = code - 401;
        const sx: i64 = if (b & 16 == 0) 1 else -1;
        const sz: i64 = if (b & 32 == 0) 1 else -1;
        const gx = c.x - @divTrunc(@mod(b, 16), 4) * sx + @as(i64, @intFromBool(sx < 0));
        const gz = c.z - @mod(b, 4) * sz + @as(i64, @intFromBool(sz < 0));
        const x = @as(f64, @floatFromInt(gx)) * w;
        const z = @as(f64, @floatFromInt(gz)) * w;
        const dx = p.x - x;
        const dz = p.z - z;
        const d = @sqrt(dx * dx + dz * dz);
        if (d > 0.001) {
            p.x = x + dx * (2 * w / d);
            p.z = z + dz * (2 * w / d);
        }
    }
    p.y = m.groundY(p.x, p.z);
    return p;
}

fn cart(kind: Role) bool {
    return kind == .medic or kind == .security;
}

fn pedestrian(m: *const Map, c: Cell) bool {
    return m.isPath(c.x, c.z) and !m.isRoad(c.x, c.z);
}

fn pathSpan(m: *const Map, a: Cell, dx: i64, dz: i64) usize {
    var span: usize = 1;
    for ([_]i64{ -1, 1 }) |sign| {
        var at = a;
        while (span <= 5) {
            at.x += sign * dx;
            at.z += sign * dz;
            if (!pedestrian(m, at)) break;
            span += 1;
        }
    }
    return span;
}

// Fence and animal calls can require crossing a widened footpath. Cross
// its short dimension, never along its length or diagonally through it.
pub fn pathStep(m: *const Map, a: Cell, b: Cell, kind: Role) bool {
    if (kind == .bus or kind == .tour or !pedestrian(m, b)) return true;
    if (cart(kind)) return false;
    if (!pedestrian(m, a)) return true;
    const dx = b.x - a.x;
    const dz = b.z - a.z;
    if (dx != 0 and dz != 0) return false;
    const span = pathSpan(m, a, dx, dz);
    return span <= 5 and span <= pathSpan(m, a, dz, dx);
}

fn drivable(m: *const Map, c: Cell, kind: Role) bool {
    if (m.isBuilt(c.x, c.z)) return false;
    if (cart(kind) and m.isBridge(c.x, c.z) and !m.isRoad(c.x, c.z)) return false;
    return m.isDrivable(c.x, c.z);
}

fn edge(m: *const Map, a: Cell, b: Cell, kind: Role) bool {
    if (!drivable(m, b, kind)) return false;
    if (a.eql(b)) return true;
    if (!pathStep(m, a, b, kind)) return false;
    if (m.vehicleFenced(a.x, a.z, b.x, b.z, kind != .bus)) return false;
    if (a.x != b.x and a.z != b.z) {
        // Require both shoulders and all four edges. No diagonal approach
        // to a gate is allowed, even at the end of a whole run of gates.
        if (!drivable(m, .{ .x = a.x, .z = b.z }, kind) or !drivable(m, .{ .x = b.x, .z = a.z }, kind)) return false;
        if (m.fenced(a.x, a.z, b.x, b.z)) return false;
    }
    return true;
}

/// One cell step a vehicle of this kind may take, as the driver checks it.
pub fn canStep(m: *const Map, a: Cell, b: Cell, kind: Role) bool {
    return edge(m, a, b, kind);
}

const Vec = struct {
    x: f64,
    z: f64,

    fn here(e: *const Entity) Vec {
        return .{ .x = e.x, .z = e.z };
    }
    fn delta(a: Vec, b: Vec) Vec {
        return .{ .x = a.x - b.x, .z = a.z - b.z };
    }
    fn add(a: Vec, b: Vec) Vec {
        return .{ .x = a.x + b.x, .z = a.z + b.z };
    }
    fn scale(a: Vec, v: f64) Vec {
        return .{ .x = a.x * v, .z = a.z * v };
    }
    fn len(a: Vec) f64 {
        return @sqrt(a.x * a.x + a.z * a.z);
    }
    fn dot(a: Vec, b: Vec) f64 {
        return a.x * b.x + a.z * b.z;
    }
};

fn center(m: *const Map, id: i32, kind: Role) ?Vec {
    const c = cellAt(m, id) orelse return null;
    if (!drivable(m, c, kind)) return null;
    if (kind == .tour) {
        var p = trackPoint(m, id) orelse return null;
        // At a platform the double track can narrow to a single lane.
        // Hold that line until the rear bumper clears the building before
        // returning to the center of the two-cell track.
        const at = m.cellCenter(c.x, c.z);
        if (p.x != at.x or p.z != at.z) {
            const reach: i64 = @intFromFloat(@ceil(body(.tour).back / m.cellSize()) + 1);
            var k = -reach;
            while (k <= reach) : (k += 1) {
                if (m.isTrack(c.x, c.z + k) and m.isBuilt(c.x + 1, c.z + k)) p.x = at.x;
                if (m.isTrack(c.x + k, c.z) and m.isBuilt(c.x + k, c.z + 1)) p.z = at.z;
            }
        }
        return .{ .x = p.x, .z = p.z };
    }
    const w = m.cellSize();
    return .{ .x = (@as(f64, @floatFromInt(c.x)) + 0.5) * w, .z = (@as(f64, @floatFromInt(c.z)) + 0.5) * w };
}

// Drive._lane_cell: `n`, the next cell across the road from `prev`, is part
// of this road's width. A cross street, a stub past a fence or a shoulder
// a fence closes off is not, so a lane is never put against that fence.
fn laneCell(m: *const Map, prev: Cell, n: Cell, fx: i64, fz: i64, ox: i64, oz: i64, goes_on: bool) bool {
    if (!m.isRoad(n.x, n.z) or m.fenceBetween(prev.x, prev.z, n.x, n.z) != 0) return false;
    if (m.fenceBetween(n.x, n.z, n.x + ox, n.z + oz) != 0) return false;
    return !goes_on or (m.isRoad(n.x + fx, n.z + fz) and m.isRoad(n.x + 2 * fx, n.z + 2 * fz));
}

fn sideCount(m: *const Map, c: Cell, fx: i64, fz: i64, ox: i64, oz: i64, goes_on: bool) i64 {
    var k: i64 = 0;
    while (k < 3) : (k += 1) {
        const at = Cell{ .x = c.x + ox * k, .z = c.z + oz * k };
        if (!laneCell(m, at, .{ .x = at.x + ox, .z = at.z + oz }, fx, fz, ox, oz, goes_on)) break;
    }
    return k;
}

/// Drive._lane_for: meters right of the cell center where the middle of
/// the lane runs, for travel along (fx, fz). The Road tool lays four cells,
/// two a lane, so the middle of a lane is the line between two cells,
/// whichever of them the route uses. Routes keep right. 0 off the road,
/// on a single width and in the left half. null where the width across
/// is unclear: a junction or a paved area wider than a road.
fn laneOffset(m: *const Map, c: Cell, fx: i64, fz: i64, half_width: f64) ?f64 {
    if (!m.isRoad(c.x, c.z)) return 0;
    const rx = -fz;
    const rz = fx;
    const goes_on = m.isRoad(c.x + fx, c.z + fz) and m.isRoad(c.x + 2 * fx, c.z + 2 * fz);
    const r = sideCount(m, c, fx, fz, rx, rz, goes_on);
    const l = sideCount(m, c, fx, fz, -rx, -rz, goes_on);
    if (r + l == 0) return 0;
    if (r + l + 1 > road_width) return null;
    const w = m.cellSize();
    const middle = @as(f64, @floatFromInt(r - l)) * w * 0.5;
    const half = @as(f64, @floatFromInt(r + l + 1)) * w * 0.5;
    // A cell in the left half was chosen on purpose: a stop, a bay or a
    // way round something on that side. Keep the planner's line there.
    if (r > l) return 0;
    // Kept inside the tarmac. A fence along the edge is not tarmac the
    // body may hang over.
    const edge_cell = Cell{ .x = c.x + rx * r, .z = c.z + rz * r };
    const fenced = m.fenceBetween(edge_cell.x, edge_cell.z, edge_cell.x + rx, edge_cell.z + rz) != 0;
    const margin: f64 = if (fenced) 1.05 else 0.35;
    var want = @max(half * 0.5, half_width + 0.2);
    const room = half - half_width - margin;
    if (room > 0.2) {
        want = @min(want, room);
    } else if (fenced) want = @min(want, @max(room, 0));
    return middle + want;
}

pub const road_width = 4;

// On a road with room for two lanes across, at the body's own cell. Only
// there is the other lane for oncoming traffic, so only there is a stopped
// vehicle in our lane one to go round. On a shared path or a single lane
// it may face us, waiting for us to get past it.
fn twoWay(m: *const Map, e: *const Entity, dir: Vec) bool {
    const c = m.cellOf(e.x, e.z);
    if (!m.isRoad(c.x, c.z)) return false;
    const fx: i64 = if (@abs(dir.x) >= @abs(dir.z)) (if (dir.x > 0) 1 else -1) else 0;
    const fz: i64 = if (fx == 0) (if (dir.z > 0) 1 else -1) else 0;
    const goes_on = m.isRoad(c.x + fx, c.z + fz) and m.isRoad(c.x + 2 * fx, c.z + 2 * fz);
    const across = sideCount(m, c, fx, fz, -fz, fx, goes_on) + sideCount(m, c, fx, fz, fz, -fx, goes_on) + 1;
    return across >= 3 and across <= road_width + 1;
}

// A cardinal step between neighboring cells, or null for a diagonal.
fn stepOf(m: *const Map, a: i32, b: i32) ?[2]i64 {
    const p = cellAt(m, a) orelse return null;
    const q = cellAt(m, b) orelse return null;
    const dx = q.x - p.x;
    const dz = q.z - p.z;
    if (@abs(dx) + @abs(dz) != 1) return null;
    return .{ dx, dz };
}

fn rightOf(d: [2]i64) Vec {
    return .{ .x = @floatFromInt(-d[1]), .z = @floatFromInt(d[0]) };
}

fn same(a: ?[2]i64, b: ?[2]i64) bool {
    const x = a orelse return false;
    const y = b orelse return false;
    return x[0] == y[0] and x[1] == y[1];
}

// Inside a junction the width across is the cross street. Keep the line
// of the straight run before or after it on this same row of cells.
fn laneAlong(m: *const Map, cells: []const i32, i: usize, d: [2]i64, half_width: f64) f64 {
    const c = cellAt(m, cells[i]) orelse return 0;
    if (laneOffset(m, c, d[0], d[1], half_width)) |v| return v;
    var j = i;
    var k: usize = 0;
    while (j > 0 and k < 6) : (k += 1) {
        if (!same(stepOf(m, cells[j - 1], cells[j]), d)) break;
        j -= 1;
        if (laneOffset(m, cellAt(m, cells[j]).?, d[0], d[1], half_width)) |v| return v;
    }
    j = i;
    k = 0;
    while (j + 1 < cells.len and k < 6) : (k += 1) {
        if (!same(stepOf(m, cells[j], cells[j + 1]), d)) break;
        j += 1;
        if (laneOffset(m, cellAt(m, cells[j]).?, d[0], d[1], half_width)) |v| return v;
    }
    return 0;
}

/// ParkMap.bend_center: the middle of the circle a curved road corner
/// follows. Its centerline is BEND_MID cells out, the lanes one cell
/// either side of that.
fn bendCenter(m: *const Map, c: Cell) ?Vec {
    if (!m.isRoad(c.x, c.z)) return null;
    const code = park.ground.bendCode(m, c.x, c.z);
    if (code < 1 or code >= 201) return null;
    const b = code - 1;
    const sx: i64 = if (@divTrunc(b, 36) & 1 != 0) -1 else 1;
    const sz: i64 = if (@divTrunc(b, 36) & 2 != 0) -1 else 1;
    const gx = c.x - @divTrunc(@mod(b, 36), 6) * sx + @as(i64, @intFromBool(sx < 0));
    const gz = c.z - @mod(b, 6) * sz + @as(i64, @intFromBool(sz < 0));
    const w = m.cellSize();
    return .{ .x = @as(f64, @floatFromInt(gx)) * w, .z = @as(f64, @floatFromInt(gz)) * w };
}

const bend_mid = 3.0;

/// Where the driver aims for route cell `i`: the middle of its lane on a
/// road, the cell center elsewhere. A pure function of the route and the
/// leg's starting point, so the same cell gives the same point as the next
/// sample, the bend's corner and the last stop. A leg starts where the
/// vehicle stands and moves into its lane over the first cells. Next to a
/// driveway, a gate, open ground or a building fronting the road the
/// planner chose the cell for its clearance, so the lane eases back to the
/// cell centers there.
fn lanePoint(m: *const Map, cells: []const i32, i: usize, start: Vec, kind: Role) ?Vec {
    const p = center(m, cells[i], kind) orelse return null;
    if (kind == .tour) return p;
    const first: ?i32 = blk: {
        const c = m.cellOf(start.x, start.z);
        if (!m.inBounds(c.x, c.z)) break :blk null;
        break :blk @as(i32, @intCast(m.index(c.x, c.z)));
    };
    // Straight again before the nose or tail reaches what the line is kept for.
    const hold: usize = 2 + @as(usize, @intFromFloat(@ceil(bodyLength(kind) * 0.5 / m.cellSize())));
    var near: usize = lane_ease + hold;
    for (0..lane_ease + hold) |k| {
        const back = if (k <= i) fixedLine(m, cells[i - k]) else k == i + 1 and (if (first) |f| fixedLine(m, f) else true);
        if (back or (i + k < cells.len and fixedLine(m, cells[i + k]))) {
            near = k;
            break;
        }
    }
    // A leg ends where the driver chose to stop: the middle of a cell, at a
    // bus stop, a curb or a bay. Ease out of the lane gently before it and
    // arrive straight along the last step.
    const left = cells.len - 1 - i;
    const ease = @min(smooth(near, hold, lane_ease), smooth(left, 1, lane_end));
    if (ease <= 0) return p;
    var shift = laneShift(m, cells, i, start, kind, p);
    const begin = smooth(i, 0, lane_ease);
    if (begin < 1) {
        var own = Vec{ .x = 0, .z = 0 };
        const f = first orelse cells[0];
        const d = stepOf(m, f, cells[0]);
        if (same(d, stepOf(m, if (i > 0) cells[i - 1] else f, cells[i]))) {
            const r = rightOf(d.?);
            own = r.scale(r.dot(start.delta(center(m, f, kind) orelse start)));
        }
        shift = shift.scale(begin).add(own.scale(1 - begin));
    }
    return p.add(shift.scale(ease));
}

const lane_ease = 4;
const lane_end = 6;

// 0 up to `from` cells, 1 from `from + over`, an S curve between so the
// wheels are straight again at both ends of the move.
fn smooth(n: usize, from: usize, over: usize) f64 {
    const x = std.math.clamp((@as(f64, @floatFromInt(n)) - @as(f64, @floatFromInt(from))) / @as(f64, @floatFromInt(over)), 0, 1);
    return x * x * (3 - 2 * x);
}

// Off the road, or along a building that fronts it (a bus stop, a depot):
// the planner chose these cells for their clearance. The lane line lies on
// the edge of the next cell, so a building beyond that one counts too: on
// the inner cell of a lane, a bus turning onto the line would clip its corner.
fn fixedLine(m: *const Map, id: i32) bool {
    const c = cellAt(m, id) orelse return true;
    if (!m.isRoad(c.x, c.z)) return true;
    for ([_]i64{ 1, 2 }) |r|
        if (m.isBuilt(c.x - r, c.z) or m.isBuilt(c.x + r, c.z) or m.isBuilt(c.x, c.z - r) or m.isBuilt(c.x, c.z + r)) return true;
    return false;
}

// At a turn the incoming and outgoing lane lines meet. Round a curved
// corner the lane is a circle about the bend's middle.
fn laneShift(m: *const Map, cells: []const i32, i: usize, start: Vec, kind: Role, p: Vec) Vec {
    const none = Vec{ .x = 0, .z = 0 };
    const c = cellAt(m, cells[i]).?;
    if (!m.isRoad(c.x, c.z)) return none;
    const half_width = halfWidth(kind);
    const before = if (i > 0) cells[i - 1] else blk: {
        const s = m.cellOf(start.x, start.z);
        if (!m.inBounds(s.x, s.z)) break :blk cells[i];
        break :blk @as(i32, @intCast(m.index(s.x, s.z)));
    };
    const after: ?i32 = if (i + 1 < cells.len) cells[i + 1] else null;
    if (bendCenter(m, c)) |mid| {
        const from = center(m, before, kind) orelse p;
        const to = if (after) |n| center(m, n, kind) orelse p else p;
        var dir = to.delta(from);
        if (dir.len() < tiny) dir = p.delta(from);
        const out = p.delta(mid);
        const d = out.len();
        if (d < tiny or dir.len() < tiny) return none;
        const tang = Vec{ .x = -out.z / d, .z = out.x / d };
        const side: f64 = if (tang.dot(dir) < 0) 1 else -1;
        const lane = @max(@as(f64, road_width) * m.cellSize() * 0.25, half_width + 0.2);
        return mid.add(out.scale((bend_mid * m.cellSize() + side * lane) / d)).delta(p);
    }
    var in = stepOf(m, before, cells[i]);
    var out = if (after) |n| stepOf(m, cells[i], n) else null;
    // A diagonal step changes cells within the lane. Use the other one.
    if (in == null) in = out;
    if (out == null) out = in;
    var shift = none;
    if (in) |d| shift = shift.add(rightOf(d).scale(laneKeep(m, cells, i, d, half_width)));
    if (out) |d| {
        const parallel = if (in) |e| d[0] * e[0] + d[1] * e[1] != 0 else false;
        if (!parallel) shift = shift.add(rightOf(d).scale(laneKeep(m, cells, i, d, half_width)));
    }
    return shift;
}

// Across the road, where the lane of route cell `j` runs. null off the road.
fn laneLine(m: *const Map, cells: []const i32, j: usize, d: [2]i64, half_width: f64) ?f64 {
    const c = cellAt(m, cells[j]) orelse return null;
    if (!m.isRoad(c.x, c.z)) return null;
    const w = m.cellSize();
    const at = Vec{ .x = (@as(f64, @floatFromInt(c.x)) + 0.5) * w, .z = (@as(f64, @floatFromInt(c.z)) + 0.5) * w };
    return rightOf(d).dot(at) + laneAlong(m, cells, j, d, half_width);
}

// A cell where the route moves from one lane to the other keeps its
// center, so a lane change is spread over the cells it crosses instead
// of jumping a whole lane in one step.
fn laneKeep(m: *const Map, cells: []const i32, i: usize, d: [2]i64, half_width: f64) f64 {
    const shift = laneAlong(m, cells, i, d, half_width);
    if (shift == 0) return 0;
    const here = laneLine(m, cells, i, d, half_width) orelse return 0;
    const c = cellAt(m, cells[i]).?;
    for ([_]isize{ -1, 1 }) |k| {
        const j = @as(isize, @intCast(i)) + k;
        if (j < 0 or j >= cells.len) continue;
        const n = cellAt(m, cells[@intCast(j)]) orelse continue;
        // Only a step forward or back along d. A turn moves across it.
        if ((n.x - c.x) * d[0] + (n.z - c.z) * d[1] == 0) continue;
        const there = laneLine(m, cells, @intCast(j), d, half_width) orelse continue;
        if (@abs(there - here) > 0.5) return 0;
    }
    return shift;
}

const Aim = struct {
    at: Vec,
    axis: ?Vec = null,
    // Finish the cell here, or continue around the corner to another sample.
    last: bool = true,
};

const steps = 4;
const tiny = 1e-7;

// Incoming and outgoing lines meet at the tile center. Four small chords
// round off a bend inside that tile. Never cut a corner across a fence.
fn curve(m: *const Map, prev: Vec, mid: Vec, next: Vec, stage: u8) Aim {
    const a = prev.delta(mid);
    const b = next.delta(mid);
    const length = @min(a.len(), b.len());
    if (length < tiny or @abs(a.dot(b)) >= 0.9999 * a.len() * b.len()) return .{ .at = mid };
    const radius = @min(length * 0.45, m.cellSize() * 0.46);
    const fraction = @as(f64, @floatFromInt(stage)) / steps;
    const off = a.scale(radius * (1 - fraction) * (1 - fraction) / a.len()).add(b.scale(radius * fraction * fraction / b.len()));
    return .{ .at = mid.add(off), .last = stage == steps };
}

// The next velocity can use only the room left after this step. With
// distance (v + next) * dt / 2 and stopping distance next² / (2 * brake),
// solving for next avoids braking a whole tick too late.
fn approach(room: f64, v: f64, brake: f64, dt: f64) f64 {
    const half = 0.5 * brake * dt;
    return @max(0, @sqrt(@max(0, half * half + 2 * brake * room - 2 * half * v)) - half);
}

// The route is a centerline. Drive._scan pulls over on a single lane
// when there is oncoming traffic. Measure the current offset from the
// segment itself, so even a stopped pair can resume after a reload.
const Passing = struct {
    offset: f64 = 0,
    want: f64 = 0,
    hold: bool = false,
    left: f64 = -std.math.inf(f64),
    right: f64 = std.math.inf(f64),

    // Small enough for a pair of maintenance trucks to clear the
    // mirrors on two adjacent paths while staying inside their cells.
    const nudge = 0.18;
    const crawl = 1.5;
    const off_line = 0.01;

    fn consider(self: *Passing, ahead: f64, side: f64, clearance: f64, width: f64, follow: f64, speed: f64, other: Role, half: f64, bus: bool) void {
        // Hold the lane until both tails have cleared. Keep a neighbor
        // already abreast of us out of the swept strip when merging.
        if (@abs(ahead) < clearance) {
            if (side > 0) self.right = @min(self.right, self.offset + @max(0, side - width));
            if (side < 0) self.left = @max(self.left, self.offset + @min(0, side + width));
        }
        if (ahead < -clearance or follow > 0.1 or (speed > crawl and follow > -0.4 * speed)) return;
        const across = self.offset + side;
        if (@abs(across) > width + 0.3) return;
        // Buses can ease over within a wide road. They still queue
        // behind a vehicle on their own line.
        if (bus and @abs(across) <= 1) return;

        // Both drivers keep right on a shared centerline. Adjacent
        // routes may be only two meters apart, so move away from the
        // other lane. Give a bus or a stopped driver extra room.
        const sign: f64 = if (across > 0.5) -1 else 1;
        const needed = @max(0, width + 0.25 + sign * across);
        const stalled = speed < 0.1 and ahead <= clearance + 0.3;
        const share = if (other == .bus or stalled) needed else @min(half + 0.3, needed);
        const shift = @max(self.offset * sign, share);
        if (shift > @abs(self.want)) {
            self.want = sign * shift;
            self.hold = !bus and other == .bus and ahead < clearance + 0.2;
        }
    }

    // Reserve room to merge before reaching the next fence or wall.
    // The shoulder can end, even if it is wide enough here.
    fn clear(self: Passing, m: *const Map, e: *const Entity, right: Vec, lane: f64, pull_over: bool) bool {
        const at = Vec.here(e).add(right.scale(lane - self.offset));
        const dir = Vec{ .x = right.z, .z = -right.x };
        const c = m.cellOf(at.x, at.z);
        if (e.role == .bus) {
            const outside = at.add(right.scale(std.math.copysign(halfWidth(.bus), lane)));
            const road = m.cellOf(outside.x, outside.z);
            if (!m.isRoad(road.x, road.z)) return false;
        }
        if (e.role != .bus and e.role != .tour and pedestrian(m, c)) return false;
        if (m.isBridge(c.x, c.z) or !edge(m, m.cellOf(e.x, e.z), c, e.role)) return false;
        const yaw = std.math.atan2(dir.x, dir.z);
        const mode = park.map.BODY_ALL | park.map.BODY_WALLS;
        if (pull_over) return m.bodyFits(at.x, at.z, yaw, &.{fullBody(e.role)}, mode);
        const end = at.add(dir.scale(3 * m.cellSize()));
        for (1..4) |i| {
            const q = at.add(dir.scale(@as(f64, @floatFromInt(i)) * m.cellSize()));
            const tile_at = m.cellOf(q.x, q.z);
            if (e.role != .bus and e.role != .tour and pedestrian(m, tile_at)) return false;
            if (!drivable(m, tile_at, e.role) or m.isBridge(tile_at.x, tile_at.z)) return false;
        }
        const shape = if (@abs(lane) <= nudge) body(e.role) else fullBody(e.role);
        var fences = park.map.Fences{};
        m.gatherFences(at.x, at.z, end.x, end.z, shape.reach(), mode, &fences);
        return m.fitAmong(&fences, at.x, at.z, yaw, &.{shape}, null) and m.sweepAmong(&fences, at.x, at.z, yaw, end.x, end.z, yaw, &.{shape}, null) >= 1;
    }

    fn choose(self: *Passing, m: *const Map, e: *const Entity, right: Vec) bool {
        const lane = std.math.clamp(self.want, self.left, self.right);
        if (@abs(lane) < tiny or self.clear(m, e, right, lane, false)) return true;
        // Hold off the road for a bus turning past our nose, even when
        // a building ahead prevents driving on along that shoulder.
        if (self.hold and self.clear(m, e, right, lane, true)) return false;
        self.want = std.math.clamp(lane, -nudge, nudge);
        if (!self.clear(m, e, right, self.want, false)) self.want = 0;
        return true;
    }

    fn steering(self: Passing) bool {
        // Straighten the wheels for small corrections and when merging
        // back near a wall, where a swinging tail can strike the corner.
        return @abs(self.want) > nudge and @abs(self.offset) < @abs(self.want);
    }

    fn move(self: Passing, step: f64, time: f64) f64 {
        const lane = std.math.clamp(self.want, self.left, self.right);
        if (@abs(lane - self.offset) < tiny) return 0;
        const cap = @min(2 * time, @max(time, step * 0.36));
        return std.math.clamp(lane - self.offset, -cap, cap);
    }
};

// Project each visible body into this lane. A vehicle moving the same way
// retains its own speed in the following limit. A stopped one never grants
// permission to creep through it. Pedestrians have a brief grace period,
// then the driver inches through the crossing until the crowd clears.
const Traffic = struct {
    speed: f64,
    gap: f64 = std.math.inf(f64),
    crowd: bool = false,
    passing: Passing = .{},

    const Parked = struct { ahead: f64, across: f64, lateral: f64, width: f64, length: f64, index: usize, role: Role };

    fn scan(e: *const Entity, registry: *Registry, h: Handle, dir: Vec, p: Profile, limit: f64, wait: f64, goal: Vec, speed: f64, time: f64, offset: ?f64, lanes: bool) Traffic {
        var result: Traffic = .{ .speed = limit, .passing = .{ .offset = offset orelse 0 } };
        const half = if (e.half_width > 0) e.half_width else p.width * 0.5;
        const nose = p.length * 0.5;
        const far = nose + 5 + p.top * p.top / (2 * p.brake) + 2;
        var parked: ?Parked = null;
        for ([_]entities.Kind{ .vehicle, .guest, .staff, .dinosaur }) |kind| {
            for (0..registry.slots(kind)) |i| {
                if (kind == .vehicle and i == h.index) continue;
                const other = registry.get(registry.handle(kind, i) orelse continue).?;
                if (!other.visible or other.role == .helicopter or other.vehicle != null or @abs(other.x - e.x) > far or @abs(other.z - e.z) > far or @abs(other.y - e.y) > 2.5) continue;
                const d = Vec.here(other).delta(Vec.here(e));
                const ahead = d.dot(dir);
                if (ahead <= tiny and (kind != .vehicle or offset == null)) continue;
                const lateral = d.z * dir.x - d.x * dir.z;
                const side = @abs(lateral);
                if (kind == .vehicle) {
                    const op = Profile.of(other.role);
                    const width = if (other.half_width > 0) other.half_width else op.width * 0.5;
                    const velocity = Vec{ .x = other.vx, .z = other.vz };
                    const v = velocity.len();
                    const follow = velocity.dot(dir);
                    // At a crawl a vehicle taking up lateral clearance
                    // can have little forward speed. Keep its full length
                    // in the bumper test until the wheels are rolling.
                    const forward = if (v > Passing.crawl) @min(1, @abs(follow) / v) else 1;
                    const across = @sqrt(1 - forward * forward);
                    const radius = op.length * 0.5;
                    if (offset != null) {
                        const across_us = result.passing.offset + lateral;
                        if (lanes and v < 0.1 and ahead > tiny and @abs(across_us) < half + width and (parked == null or ahead < parked.?.ahead)) {
                            // Stopped in our way. Go round it if it is parked,
                            // after the passing loop has seen the other lane.
                            parked = .{ .ahead = ahead, .across = across_us, .lateral = lateral, .width = width, .length = op.length, .index = i, .role = other.role };
                        } else result.passing.consider(ahead, lateral, nose + radius + 0.5, half + width + 0.1, follow, v, other.role, half, e.role == .bus);
                    }
                    if (ahead <= tiny or side > half + width * forward + radius * across + 0.1) continue;
                    const clearance = ahead - nose - radius * forward - width * across - 0.5;
                    result.gap = @min(result.gap, @max(0, clearance));
                    const leader = @max(0, follow);
                    const room = @max(0, clearance - 0.25 * leader);
                    result.speed = @min(result.speed, approach(room + leader * leader / (2 * p.brake), speed, p.brake, time));
                } else {
                    if (side > half + 0.4 or ahead < nose - 0.5) continue;
                    if (e.role == .bus and kind != .dinosaur and goal.delta(Vec.here(e)).len() < 14 and goal.delta(Vec.here(other)).len() < 6) continue;
                    const room = @max(0, ahead - nose - 0.7);
                    if (room < 1.0) result.crowd = true;
                    if (wait >= 4 and room < 1.0) {
                        result.speed = @min(result.speed, 1.2);
                    } else {
                        result.speed = @min(result.speed, approach(room, speed, p.brake, time));
                        result.gap = @min(result.gap, room);
                    }
                }
            }
        }
        // Go round it after the loop has seen the other lane.
        if (parked) |stopped| result.overtake(e, registry, h, dir, p, half, goal, stopped);
        return result;
    }

    // Drive.gd's `_pass`, with a look at the other lane first. A vehicle
    // stopped with nothing in front of it is parked (a bus at its stop, a
    // truck at a job, a breakdown): pull out to the left round it, as a
    // driver keeps right, once nothing is coming the other way for as long
    // as the pass takes. One held up by traffic, people or a gate is a
    // queue: wait behind it. So does a driver whose leg ends just past it.
    fn overtake(self: *Traffic, e: *const Entity, registry: *Registry, h: Handle, dir: Vec, p: Profile, half: f64, goal: Vec, stopped: Parked) void {
        const reach = stopped.ahead + (stopped.length + p.length) * 0.5 + 2;
        if (goal.delta(Vec.here(e)).len() < reach + 4) return self.queue(e, half, p.length * 0.5, stopped);
        const other = registry.get(registry.handle(.vehicle, stopped.index) orelse return).?;
        if (queued(registry, other, dir, stopped)) return self.queue(e, half, p.length * 0.5, stopped);
        const shift = stopped.across - (half + stopped.width + 0.35);
        // Time to get past at the passing speed, and how far anything
        // coming the other way covers meanwhile.
        const pass_time = (reach + @abs(shift)) / 5.0 + 1;
        for (0..registry.slots(.vehicle)) |i| {
            if (i == h.index or i == stopped.index) continue;
            const o = registry.get(registry.handle(.vehicle, i) orelse continue).?;
            if (!o.visible or o.role == .helicopter or o.vehicle != null or @abs(o.y - e.y) > 2.5) continue;
            const d = Vec.here(o).delta(Vec.here(e));
            const ahead = d.dot(dir);
            const lateral = d.z * dir.x - d.x * dir.z;
            const op = Profile.of(o.role);
            const coming = @max(0, -(Vec{ .x = o.vx, .z = o.vz }).dot(dir));
            if (ahead < -op.length or ahead > reach + coming * pass_time + op.length) continue;
            // Anything in the strip we pull into, moving or not.
            if (lateral > shift - half - op.width * 0.5 - 0.3 and lateral < self.passing.offset - 0.3) return self.queue(e, half, p.length * 0.5, stopped);
        }
        if (shift < self.passing.want) {
            self.passing.want = shift;
            self.passing.hold = false;
        }
    }

    // Wait behind it, easing over within the road as before.
    fn queue(self: *Traffic, e: *const Entity, half: f64, nose: f64, stopped: Parked) void {
        self.passing.consider(stopped.ahead, stopped.lateral, nose + stopped.length * 0.5 + 0.5, half + stopped.width + 0.1, 0, 0, stopped.role, half, e.role == .bus);
    }

    // Something stands just in front of the stopped vehicle: it is waiting.
    fn queued(registry: *Registry, other: *const Entity, dir: Vec, stopped: Parked) bool {
        const front = stopped.length * 0.5;
        for ([_]entities.Kind{ .vehicle, .guest, .staff, .dinosaur }) |kind| {
            for (0..registry.slots(kind)) |i| {
                const o = registry.get(registry.handle(kind, i) orelse continue).?;
                if (o == other or !o.visible or o.role == .helicopter or o.vehicle != null or @abs(o.y - other.y) > 2.5) continue;
                const d = Vec.here(o).delta(Vec.here(other));
                const ahead = d.dot(dir);
                if (ahead <= front - 0.5 or ahead > front + 4) continue;
                if (@abs(d.z * dir.x - d.x * dir.z) < stopped.width + 1) return true;
            }
        }
        return false;
    }
};

// Backing out and the final garage turn use the road driver's traffic
// scan as well. Pass the actual direction of travel, not the bonnet yaw.
pub fn apronClear(reg: *Registry, h: Handle, x: f64, z: f64, driver: *Motor) bool {
    const e = reg.get(h) orelse return false;
    const goal = Vec{ .x = x, .z = z };
    const travel = goal.delta(Vec.here(e));
    const distance = travel.len();
    if (distance < tiny) return true;
    const dt = @import("../../integration/clock.zig").TICK;
    const scan = Traffic.scan(e, reg, h, travel.scale(1 / distance), Profile.of(e.role), 3, driver.crowd_wait, goal, driver.speed, dt, null, false);
    driver.crowd_wait = if (scan.crowd) @min(4, driver.crowd_wait + dt) else 0;
    return scan.gap >= distance;
}

pub const Motor = struct {
    index: u32 = 0,
    stage: u8 = 0,
    speed: f64 = 0,
    yaw: f64 = 0,
    crowd_wait: f64 = 0,
    oriented: bool = false,
    start: Vec = .{ .x = 0, .z = 0 },

    pub fn valid(self: Motor, count: usize) bool {
        return count <= std.math.maxInt(u32) - 8 and self.index <= count and self.stage <= steps and (self.index < count or self.stage == 0) and
            self.speed >= 0 and self.speed <= 11 and @abs(self.yaw) <= pi + 1e-6 and self.crowd_wait >= 0 and self.crowd_wait <= 4 and
            @abs(self.start.x) <= 1e9 and @abs(self.start.z) <= 1e9;
    }

    fn aim(self: *const Motor, m: *const Map, cells: []const i32, kind: Role) ?Aim {
        const i = self.index;
        const goal = cellAt(m, cells[i]) orelse return null;
        const mid = lanePoint(m, cells, i, self.start, kind) orelse return null;
        var prev = self.start;
        if (i != 0) {
            const last = cellAt(m, cells[i - 1]) orelse return null;
            if (!edge(m, last, goal, kind)) return null;
            prev = lanePoint(m, cells, i - 1, self.start, kind) orelse return null;
        } else if (kind != .tour) {
            const last = m.cellOf(prev.x, prev.z);
            if (!m.inBounds(last.x, last.z) or !edge(m, last, goal, kind)) return null;
        } else if (mid.delta(prev).len() > m.cellSize() * 3) return null;
        if (i + 1 < cells.len) {
            const next = lanePoint(m, cells, i + 1, self.start, kind) orelse return null;
            var point = curve(m, prev, mid, next, self.stage);
            if (kind == .maintenance or kind == .ranger or cart(kind) or (kind == .bus and point.last and self.stage == 0)) {
                const from = if (self.stage == 0) prev else curve(m, prev, mid, next, self.stage - 1).at;
                const travel = point.at.delta(from);
                const distance = travel.len();
                if (distance > tiny) point.axis = travel.scale(1 / distance);
            }
            return point;
        }
        return .{ .at = mid };
    }

    /// The nose can still face the previous segment when a driver
    /// stops on a bend. Pedestrians need the intended line of travel.
    pub fn travelHeading(self: *const Motor, m: *const Map, e: *const Entity, cells: []const i32) f64 {
        if (self.index >= cells.len) return self.yaw;
        const point = self.aim(m, cells, e.role) orelse return self.yaw;
        const dir = point.axis orelse point.at.delta(Vec.here(e));
        if (dir.dot(dir) < tiny * tiny) return self.yaw;
        return std.math.atan2(dir.x, dir.z);
    }

    // Enough cells to anticipate the stopping distance of the bus, the
    // heaviest vehicle. Reduce the target speed before entering a bend.
    fn limit(self: *const Motor, m: *const Map, e: *const Entity, cells: []const i32, p: Profile, kind: Role, time: f64) ?f64 {
        const c = m.cellOf(e.x, e.z);
        // A cart can enter a one-cell passage between buildings. Slow
        // before the first chord and hold through the bend so its nose
        // turns with the route at the three-radian/second steering limit.
        const cart_turn = 1.7;
        var speed = if (cart(kind) and self.stage != 0) @min(p.top, cart_turn) else p.top;
        if (kind != .tour and !m.isRoad(c.x, c.z)) speed *= if (cart(kind)) @as(f64, 0.65) else 0.6;
        var prev = Vec.here(e);
        var d: f64 = 0;
        var dir: Vec = .{ .x = 0, .z = 0 };
        for (self.index..cells.len) |i| {
            const at = lanePoint(m, cells, i, self.start, kind) orelse return null;
            const diff = at.delta(prev);
            const length = diff.len();
            if (length > tiny) {
                const incoming = diff.scale(1 / length);
                if (i > self.index and dir.dot(incoming) < 0.85) {
                    const corner: f64 = if (cart(kind)) cart_turn else 2.5;
                    const room = if (cart(kind)) @max(0, d - 0.45 * m.cellSize()) else d;
                    speed = @min(speed, @sqrt(corner * corner + 2 * p.brake * room));
                }
                dir = incoming;
                d += length;
            }
            if (i == cells.len - 1) {
                const remain = if (i == self.index) at.delta(Vec.here(e)).len() else d;
                return @min(speed, approach(remain, self.speed, p.brake, time));
            }
            if (d > 12 or i >= self.index + 8) break;
            prev = at;
        }
        return speed;
    }

    /// When turning away from a platform a bus's tail swings toward it.
    /// Try easing off the steering for this step, keeping every candidate
    /// subject to the same full body sweep and turn-rate limit.
    fn steer(self: Motor, m: *const Map, e: *const Entity, pos: Vec, facing: f64, turn: f64, shape: park.map.Shape, mode: u64) ?f64 {
        const change = std.math.clamp(park.map.wrapPi(facing - self.yaw), -turn, turn);
        for ([_]f64{ 1, 0.5, 0 }) |fraction| {
            const yaw = park.map.wrapPi(self.yaw + fraction * change);
            if (fraction != 1 and (@abs(change) < tiny or @abs(park.map.wrapPi(facing - yaw)) > pi / 3.0)) break;
            if (m.bodySweep(e.x, e.z, self.yaw, pos.x, pos.z, yaw, &.{shape}, mode) >= 1) return yaw;
        }
        return null;
    }

    fn stopped(self: *Motor, e: *Entity, outcome: Outcome) Outcome {
        self.speed = 0;
        e.vx = 0;
        e.vz = 0;
        return outcome;
    }

    /// A bus bumper can reach the garage from three route samples away.
    /// A returning jeep may stop within a metre of its station, like
    /// Vehicle._tour. A fence on the approach still blocks the journey.
    fn curb(self: *Motor, m: *const Map, e: *Entity, cells: []const i32, kind: Role, shape: park.map.Shape) bool {
        if (self.index + @as(u32, if (kind == .bus) 3 else 2) < cells.len) return false;
        const goal = lanePoint(m, cells, cells.len - 1, self.start, kind) orelse return false;
        const reach = if (kind == .tour) 1.0 else shape.front + 0.1;
        if (goal.delta(Vec.here(e)).len() > reach) return false;
        const mode: u64 = if (kind == .bus) park.map.BODY_ALL else park.map.BODY_GATES;
        if (m.bodySweep(e.x, e.z, self.yaw, goal.x, goal.z, self.yaw, &.{shape}, mode) < 1) return false;
        var prev = m.cellOf(e.x, e.z);
        for (cells[self.index..]) |id| {
            const next = cellAt(m, id) orelse return false;
            if (!edge(m, prev, next, kind) or (!prev.eql(next) and m.fenced(prev.x, prev.z, next.x, next.z))) return false;
            prev = next;
        }
        self.index = @intCast(cells.len);
        self.stage = 0;
        return true;
    }

    /// Cells exclude the starting tile and include the destination. Pass
    /// the entire same leg until .arrived or .blocked. Replace the motor
    /// with .{} when replacing that leg. Waiting preserves progress.
    pub fn advance(self: *Motor, m: *const Map, registry: *Registry, handle: Handle, cells: []const i32, kind: Role, dt: f64) Outcome {
        return self.advancePath(m, registry, handle, cells, kind, dt, false);
    }

    /// A safari jeep leaves the track only while taking the shortest
    /// viable route back from where the owner parked it. Keep its own
    /// body, turning envelope and speed profile throughout.
    pub fn advancePath(self: *Motor, m: *const Map, registry: *Registry, handle: Handle, cells: []const i32, kind: Role, dt: f64, rejoining: bool) Outcome {
        const route_kind: Role = if (rejoining and kind == .tour) .ranger else kind;
        if (handle.kind != .vehicle) return .blocked;
        const e = registry.get(handle) orelse return .blocked;
        if (!self.valid(cells.len) or !std.math.isFinite(dt) or dt < 0 or dt > 1 or !m.hasCells() or !(m.cellSize() > 0) or
            !std.math.isFinite(e.x) or !std.math.isFinite(e.z) or !m.inBounds(m.cellOf(e.x, e.z).x, m.cellOf(e.x, e.z).z)) return self.stopped(e, .blocked);
        if (self.index == cells.len) return self.stopped(e, .arrived);
        if (dt == 0) return .waiting;
        if (!self.oriented) self.start = Vec.here(e);
        const goal = lanePoint(m, cells, cells.len - 1, self.start, route_kind) orelse return self.stopped(e, .blocked);
        const p = Profile.of(kind);
        const shape = p.shape();
        const mode: u64 = park.map.BODY_WALLS | if (kind == .bus) park.map.BODY_ALL else park.map.BODY_GATES;
        const start = Vec.here(e);
        if (!self.oriented) self.start = start;
        var left = dt;
        while (left > tiny) {
            if (self.index == cells.len) break;
            const target = self.aim(m, cells, route_kind) orelse return self.stopped(e, .blocked);
            const delta = target.at.delta(Vec.here(e));
            const basis = if (kind == .tour) null else target.axis;
            const length = if (basis) |axis| delta.dot(axis) else delta.len();
            var reached = length < tiny;
            if (!reached) {
                const dir = basis orelse delta.scale(1 / length);
                const right = Vec{ .x = -dir.z, .z = dir.x };
                const offset = if (basis != null) -delta.dot(right) else null;
                var facing = std.math.atan2(dir.x, dir.z);
                if (!self.oriented) {
                    self.yaw = facing;
                    self.oriented = true;
                }
                const time = @min(left, 1.0 / 15.0);
                const limit_speed = self.limit(m, e, cells, p, route_kind, time) orelse return self.stopped(e, .blocked);
                var traffic = Traffic.scan(e, registry, handle, dir, p, limit_speed, self.crowd_wait, goal, self.speed, time, offset, offset != null and twoWay(m, e, dir));
                if (offset != null and !traffic.passing.choose(m, e, right)) traffic.gap = 0;
                // Slow while out of the lane. Rounding on a lane line
                // between cells is not a lane change.
                if (@abs(traffic.passing.want) > Passing.off_line or @abs(traffic.passing.offset) > Passing.off_line)
                    traffic.speed = @min(traffic.speed, 5);
                const speed = std.math.clamp(traffic.speed, @max(0, self.speed - p.brake * time), self.speed + p.accel * time);
                const distance = @min(length, traffic.gap, (self.speed + speed) * time * 0.5);
                // Carry the unused part of a tick into the next chord. The
                // energy equation gives speed at the intermediate point.
                const acceleration = (speed - self.speed) / time;
                const end = @sqrt(@max(0, self.speed * self.speed + 2 * acceleration * distance));
                const spent = if (distance == length and self.speed + end > tiny) @min(time, 2 * distance / (self.speed + end)) else time;
                self.crowd_wait = if (traffic.crowd) @min(4, self.crowd_wait + spent) else 0;
                const shift = if (offset != null) traffic.passing.move(distance, spent) else 0;
                if (distance == 0 and shift == 0) return self.stopped(e, .waiting);
                const step = dir.scale(distance).add(right.scale(shift));
                if (@abs(shift) > tiny and distance > @abs(shift) * 2 and traffic.passing.steering())
                    facing = std.math.atan2(step.x, step.z);
                const pos = Vec.here(e).add(step);
                const turn = 3.0 * spent;
                const from = m.cellOf(e.x, e.z);
                const dest = m.cellOf(pos.x, pos.z);
                if (!edge(m, from, dest, kind)) return self.stopped(e, .blocked);
                const yaw = self.steer(m, e, pos, facing, turn, shape, mode) orelse {
                    if (self.curb(m, e, cells, kind, shape)) return self.stopped(e, .arrived);
                    return self.stopped(e, .blocked);
                };
                self.yaw = yaw;
                self.speed = if (distance < tiny) 0 else std.math.clamp(speed, @max(0, self.speed - p.brake * spent), self.speed + p.accel * spent);
                e.x = pos.x;
                e.z = pos.z;
                e.y = m.roadY(e.x, e.z);
                left -= spent;
                reached = distance == length;
            }
            if (reached) {
                if (target.last) {
                    self.stage = 0;
                    self.index += 1;
                } else self.stage += 1;
            }
        }
        if (self.index == cells.len) return self.stopped(e, .arrived);
        e.vx = (e.x - start.x) / dt;
        e.vz = (e.z - start.z) / dt;
        return .moving;
    }
};

const t = std.testing;
const size = 32;
const tick = 1.0 / 15.0;

fn fixture() !*Map {
    const m = &park.world.get().map;
    const empty: [size * size]u8 = @splat(0);
    const deck: [size * size]f32 = @splat(0);
    var heights = park.storage.host.PackedFloat32Array.fromSlice(&@as([(size + 1) * (size + 1)]f32, @splat(1)));
    defer heights.deinit();
    try t.expect(m.setHeights(&heights, size, 2));
    try t.expect(m.setCells(size, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
    return m;
}
fn tile(x: i32, z: i32) i32 {
    return z * size + x;
}
fn spawn(r: *Registry, m: *const Map, id: i32, kind: Role) !Handle {
    const p = center(m, id, kind).?;
    return r.create(.vehicle, .{ .x = p.x, .y = m.roadY(p.x, p.z), .z = p.z, .role = kind, .half_width = halfWidth(kind) });
}

test "a rider reaches the end of a road, braking smoothly and ignoring repeated points" {
    defer park.world.shutdown();
    const m = try fixture();
    var registry = Registry.init(t.allocator);
    defer registry.deinit();
    const h = try spawn(&registry, m, tile(2, 10), .bus);
    const e = registry.get(h).?;
    var motor = Motor{};
    var cells: [26]i32 = undefined;
    for (&cells, 0..) |*id, i| {
        id.* = tile(@intCast(i + 2), 10);
        _ = m.setCell(id.*, park.map.ROAD, 0, 0, 0, false);
    }
    var high: f64 = 0;
    var decel = false;
    for (0..180) |_| {
        const x = e.x;
        const speed = motor.speed;
        const outcome = motor.advance(m, &registry, h, &cells, .bus, tick);
        try t.expect(motor.valid(cells.len));
        try t.expect(e.x >= x and e.x - x <= 10.5 * tick + tiny);
        if (outcome == .arrived) break;
        try t.expectEqual(.moving, outcome);
        if (motor.speed < speed - tiny) decel = true;
        high = @max(high, motor.speed);
        try t.expect(motor.speed <= speed + 3.2 * tick + tiny);
        try t.expect(motor.speed >= speed - 7.0 * tick - tiny);
    }
    try t.expect(high > 10 and decel);
    try t.expectEqual(cells.len, motor.index);
    try t.expectApproxEqAbs(55, e.x, tiny);
    try t.expectEqual(0, e.vx);
    try t.expectEqual(.arrived, motor.advance(m, &registry, h, &cells, .bus, tick));
}

fn finish(m: *const Map, reg: *Registry, h: Handle, cells: []const i32, motor: *Motor) !Outcome {
    const e = reg.get(h).?;
    for (0..1600) |_| {
        const yaw = motor.yaw;
        const moving = motor.oriented;
        const at = Vec.here(e);
        const outcome = motor.advance(m, reg, h, cells, e.role, tick);
        try t.expect(motor.valid(cells.len));
        try t.expect(Vec.here(e).delta(at).len() <= Profile.of(e.role).top * tick + tiny);
        if (moving) try t.expect(@abs(park.map.wrapPi(motor.yaw - yaw)) <= 3 * tick + tiny);
        if (outcome == .arrived or outcome == .blocked) return outcome;
    }
    return error.Stalled;
}

test "the safari follows a curved two-cell loop in both directions and resumes in mid-turn" {
    defer park.world.shutdown();
    const m = try fixture();
    // The 66-cell circuit from attractions.json translated to a small map.
    var loop: [66]i32 = undefined;
    for (0..25) |i| {
        const k: i32 = @intCast(i);
        loop[i] = tile(15, 3 + k);
        loop[33 + i] = tile(7, 28 - k);
    }
    for (0..8) |i| {
        const k: i32 = @intCast(i);
        loop[25 + i] = tile(15 - k, 28);
        loop[58 + i] = tile(7 + k, 3);
    }
    for (loop) |id| {
        for ([_]i32{ 0, 1, size, size + 1 }) |off| {
            _ = m.setCell(id + off, park.map.TRACK, 0, 0, 0, false);
        }
    }
    for (loop) |id| _ = m.setCell(id, park.map.TRACK | park.map.TRACK_MID, 0, 0, 0, false);
    for ([_]i32{ 0, 1, size, size + 1 }) |off| _ = m.setCell(tile(15, 1) + off, park.map.BUILT, 0, 0, 0, false);
    for (8..30) |z| _ = m.setEdge(1, @intCast(z * (size + 1) + 17), park.map.FENCE_BASIC);
    const straight = trackPoint(m, tile(15, 12)).?;
    try t.expectEqual(32, straight.x);
    try t.expectEqual(26, straight.z);
    const first = trackPoint(m, loop[0]).?;
    try t.expect(first.x < 32 and first.z > 8);
    for (0..2) |_| {
        var reg = Registry.init(t.allocator);
        defer reg.deinit();
        const h = try spawn(&reg, m, loop[0], .tour);
        const e = reg.get(h).?;
        std.mem.reverse(i32, loop[1..]);
        var route = loop;
        std.mem.rotate(i32, &route, 1);
        var motor = Motor{};
        for (0..240) |_| {
            try t.expectEqual(.moving, motor.advance(m, &reg, h, &route, .tour, tick));
            if (motor.stage != 0) break;
        }
        try t.expect(motor.stage != 0);
        const codec = @import("../visitors/visitor_codec.zig");
        var out = std.Io.Writer.Allocating.init(t.allocator);
        defer out.deinit();
        try codec.put(&out.writer, motor);
        var r = std.Io.Reader.fixed(out.written());
        var second = try codec.take(Motor, &r);
        const at = e.*;
        try t.expectEqual(.arrived, try finish(m, &reg, h, &route, &motor));
        try t.expectApproxEqAbs(first.x, e.x, tiny);
        try t.expectApproxEqAbs(first.z, e.z, tiny);
        const last = e.*;
        e.* = at;
        try t.expectEqual(.arrived, try finish(m, &reg, h, &route, &second));
        try t.expectEqualDeep(last, e.*);
        try t.expectEqualDeep(motor, second);
    }
}

test "whole bodies stop for fences or buildings, crews use gates and buses stay outside" {
    defer park.world.shutdown();
    const m = try fixture();
    var path: [12]i32 = undefined;
    for (&path, 0..) |*id, i| id.* = tile(@intCast(i + 4), 5);
    const cross = 5 * (size + 1) + 9;
    _ = m.setEdge(1, cross, park.map.FENCE_BASIC);
    for ([_]Role{ .ranger, .bus }) |role| {
        for ([_]bool{ false, true }) |gate| {
            if (gate) m.setGates(&.{9 | (5 << 12) | (1 << 24)}) else m.setGates(&.{});
            var reg = Registry.init(t.allocator);
            defer reg.deinit();
            const h = try spawn(&reg, m, tile(3, 5), role);
            var motor = Motor{};
            const expected: Outcome = if (role == .ranger and gate) .arrived else .blocked;
            try t.expectEqual(expected, try finish(m, &reg, h, &path, &motor));
            if (expected == .blocked) try t.expect(reg.get(h).?.x + Profile.of(role).shape().front < 18);
        }
    }
    _ = m.setEdge(1, cross, park.map.FENCE_NONE);
    _ = m.setCell(tile(10, 5), park.map.BUILT, 0, 0, 0, false);
    var reg = Registry.init(t.allocator);
    defer reg.deinit();
    const h = try spawn(&reg, m, tile(3, 5), .maintenance);
    var motor = Motor{};
    try t.expectEqual(.blocked, try finish(m, &reg, h, &path, &motor));
    try t.expect(reg.get(h).?.x + Profile.of(.maintenance).shape().front < 20);
    reg.get(h).?.x = 7;
    motor = .{};
    try t.expectEqual(.arrived, try finish(m, &reg, h, path[0..6], &motor));
    try t.expect(reg.get(h).?.x + Profile.of(.maintenance).shape().front < 20);
}

test "waiting behind stopped traffic keeps a bumper gap and resumes when the lane clears" {
    defer park.world.shutdown();
    const m = try fixture();
    var reg = Registry.init(t.allocator);
    defer reg.deinit();
    const h = try spawn(&reg, m, tile(2, 9), .bus);
    const other = try spawn(&reg, m, tile(13, 9), .maintenance);
    _ = try spawn(&reg, m, tile(13, 11), .bus);
    const e = reg.get(h).?;
    var path: [22]i32 = undefined;
    for (&path, 0..) |*id, i| {
        id.* = tile(@intCast(i + 3), 9);
        _ = m.setCell(id.*, park.map.ROAD, 0, 0, 0, false);
    }
    var motor = Motor{};
    var stopped: u32 = 0;
    for (0..200) |_| {
        const outcome = motor.advance(m, &reg, h, &path, .bus, tick);
        try t.expect(e.x + 4.0 + 2.45 + 0.49 < reg.get(other).?.x);
        if (outcome == .waiting) stopped += 1;
    }
    try t.expect(stopped > 60);
    try t.expectEqual(0, e.vx);
    reg.get(other).?.visible = false;
    try t.expectEqual(.arrived, try finish(m, &reg, h, &path, &motor));
    try t.expectApproxEqAbs(49, e.x, tiny);
}

test "crossing traffic waits for a pedestrian, creeps after four seconds and skips a passenger" {
    defer park.world.shutdown();
    const m = try fixture();
    var reg = Registry.init(t.allocator);
    defer reg.deinit();
    const h = try spawn(&reg, m, tile(2, 9), .ranger);
    const e = reg.get(h).?;
    const person = try reg.create(.guest, .{ .x = e.x + 2.5, .z = e.z, .y = 1 });
    _ = try reg.create(.staff, .{ .x = e.x + 4.0, .z = e.z, .y = 1, .vehicle = h });
    const path = [_]i32{ tile(3, 9), tile(4, 9), tile(5, 9), tile(6, 9) };
    var motor = Motor{};
    for (0..60) |_| try t.expectEqual(.waiting, motor.advance(m, &reg, h, &path, .ranger, tick));
    try t.expectEqual(5, e.x);
    try t.expectEqual(.moving, motor.advance(m, &reg, h, &path, .ranger, tick));
    try t.expect(motor.speed <= 1.2);
    reg.get(person).?.y += 4;
    for (0..30) |_| {
        const outcome = motor.advance(m, &reg, h, &path, .ranger, tick);
        if (outcome == .arrived) break;
        try t.expectEqual(.moving, outcome);
    }
    try t.expectEqual(.arrived, try finish(m, &reg, h, &path, &motor));
}

test "buses and service carts stay under footbridges and use road decks" {
    defer park.world.shutdown();
    const m = try fixture();
    var reg = Registry.init(t.allocator);
    defer reg.deinit();
    const foot = park.map.BRIDGE_FOOT | park.map.BRIDGE_OVER;
    const path = [_]i32{ tile(3, 9), tile(4, 9), tile(5, 9), tile(6, 9) };
    for (path) |id| _ = m.setCell(id, park.map.ROAD | park.map.PATH, foot, 0, 7, false);
    const bus = try spawn(&reg, m, tile(2, 9), .bus);
    var motor = Motor{};
    try t.expectEqual(.arrived, try finish(m, &reg, bus, &path, &motor));
    try t.expectEqual(1, reg.get(bus).?.y);
    reg.get(bus).?.visible = false;
    const medic = try spawn(&reg, m, tile(2, 9), .medic);
    motor = .{};
    try t.expectEqual(.arrived, try finish(m, &reg, medic, &path, &motor));
    try t.expectApproxEqAbs(1, reg.get(medic).?.y, tiny);
    reg.get(medic).?.visible = false;
    const road = [_]i32{ tile(7, 9), tile(8, 9), tile(9, 9) };
    for (road) |id| _ = m.setCell(id, park.map.WATER | park.map.ROAD, park.map.BRIDGE_ROAD, 0, 5, false);
    motor = .{};
    try t.expectEqual(.arrived, try finish(m, &reg, bus, &road, &motor));
    try t.expectApproxEqAbs(5, reg.get(bus).?.y, tiny);
    motor = .{};
    try t.expectEqual(.arrived, try finish(m, &reg, medic, &road, &motor));
    try t.expectApproxEqAbs(5, reg.get(medic).?.y, tiny);
    motor = .{};
    const crossing = tile(10, 9);
    _ = m.setCell(crossing, park.map.WATER | park.map.PATH, park.map.BRIDGE_FOOT, 0, 7, false);
    try t.expectEqual(.blocked, try finish(m, &reg, medic, &.{crossing}, &motor));
}

test "field vehicles can cross a broad footpath but cannot follow it" {
    defer park.world.shutdown();
    const m = try fixture();
    for (3..22) |z| {
        for (8..11) |x| _ = m.setCell(tile(@intCast(x), @intCast(z)), park.map.PATH, 0, 0, 0, false);
    }
    const stripe = Cell{ .x = 8, .z = 9 };
    for ([_]Role{ .maintenance, .ranger }) |role| {
        try t.expect(edge(m, stripe, .{ .x = 9, .z = 9 }, role));
        try t.expect(!edge(m, stripe, .{ .x = 8, .z = 10 }, role));
        try t.expect(!edge(m, stripe, .{ .x = 9, .z = 10 }, role));
    }
    for ([_]Role{ .medic, .security }) |role| {
        try t.expect(!edge(m, .{ .x = 7, .z = 9 }, stripe, role));
    }
}

test "zero time, empty and stale routes, invalid progress and removed handles are bounded" {
    defer park.world.shutdown();
    const m = try fixture();
    var reg = Registry.init(t.allocator);
    defer reg.deinit();
    const h = try spawn(&reg, m, tile(2, 9), .security);
    const path = [_]i32{ tile(3, 9), tile(4, 9), tile(5, 9) };
    var motor = Motor{};
    try t.expectEqual(.arrived, motor.advance(m, &reg, h, &.{}, .security, tick));
    try t.expectEqual(.waiting, motor.advance(m, &reg, h, &path, .security, 0));
    try t.expectEqualDeep(Motor{}, motor);
    try t.expectEqual(.blocked, motor.advance(m, &reg, h, &path, .security, std.math.nan(f64)));
    try t.expectEqual(.blocked, motor.advance(m, &reg, h, &.{-1}, .security, tick));
    try t.expectEqual(.blocked, motor.advance(m, &reg, h, &.{ path[0], path[1], -1, path[2] }, .security, tick));
    try t.expectEqual(.blocked, motor.advance(m, &reg, h, &.{size * size}, .security, tick));
    try t.expectEqual(.blocked, motor.advance(m, &reg, h, &.{tile(10, 5)}, .security, tick));
    try t.expectEqual(.moving, motor.advance(m, &reg, h, &path, .security, tick));
    _ = m.setCell(path[0], park.map.WATER, 0, 0, 0, false);
    try t.expectEqual(.blocked, motor.advance(m, &reg, h, &path, .security, tick));
    try t.expect(!(Motor{ .stage = 7 }).valid(2));
    try t.expect(!(Motor{ .index = 9 }).valid(2));
    try t.expect(!(Motor{ .speed = std.math.nan(f64) }).valid(2));
    try t.expect(!(Motor{ .yaw = 7 }).valid(2));
    try t.expect(reg.remove(h));
    try t.expectEqual(.blocked, motor.advance(m, &reg, h, &path, .security, tick));
}

test "drivers keep to the middle of their lane on a four-cell road, not the curb cells" {
    defer park.world.shutdown();
    const m = try fixture();
    for (2..30) |z| for (5..9) |x| {
        _ = m.setCell(tile(@intCast(x), @intCast(z)), park.map.ROAD, 0, 0, 0, false);
    };
    // The route runs down the curb cells. The lane's middle is the line
    // between the two cells of each half: 12 m going +z, 16 m going -z.
    for ([_]struct { kind: Role, x: i32, line: f64, dz: i32 }{
        .{ .kind = .maintenance, .x = 5, .line = 12, .dz = 1 },
        .{ .kind = .bus, .x = 8, .line = 16, .dz = -1 },
    }) |case| {
        var reg = Registry.init(t.allocator);
        defer reg.deinit();
        var cells: [24]i32 = undefined;
        const z0: i32 = if (case.dz > 0) 3 else 28;
        for (&cells, 0..) |*id, i| id.* = tile(case.x, z0 + case.dz * @as(i32, @intCast(i + 1)));
        const h = try spawn(&reg, m, tile(case.x, z0), case.kind);
        const e = reg.get(h).?;
        var motor = Motor{};
        var checked: usize = 0;
        for (0..600) |_| {
            const result = motor.advance(m, &reg, h, &cells, case.kind, tick);
            if (result == .arrived) break;
            try t.expectEqual(.moving, result);
            // Away from both ends of the leg, the whole body is on the line.
            if (motor.index >= 8 and motor.index + 8 < cells.len) {
                try t.expectApproxEqAbs(case.line, e.x, 0.02);
                checked += 1;
            }
        } else return error.Stalled;
        try t.expect(checked > 10);
        // It still stops where the leg ends, at the cell's middle.
        try t.expectApproxEqAbs(@as(f64, @floatFromInt(case.x)) * 2 + 1, e.x, 1e-6);
    }
}

// The showcase's park bus stalled where its route stepped from the left
// half's inner cell to the right half's inner cell beside a building past
// the curb cell: turning onto the lane line, its nose clipped the corner.
test "a bus turning onto its lane line keeps clear of a building past the curb cell" {
    defer park.world.shutdown();
    const m = try fixture();
    // A four-cell road down x = 5..8 and one joining it from the west.
    for (2..30) |z| for (5..9) |x| {
        _ = m.setCell(tile(@intCast(x), @intCast(z)), park.map.ROAD, 0, 0, 0, false);
    };
    for (21..24) |z| for (0..5) |x| {
        _ = m.setCell(tile(@intCast(x), @intCast(z)), park.map.ROAD, 0, 0, 0, false);
    };
    for ([_][2]i32{ .{ 9, 16 }, .{ 10, 16 }, .{ 11, 16 }, .{ 10, 15 }, .{ 11, 15 }, .{ 9, 19 }, .{ 9, 20 } }) |b|
        _ = m.setCell(tile(b[0], b[1]), park.map.BUILT, 0, 0, 0, false);
    var reg = Registry.init(t.allocator);
    defer reg.deinit();
    // The showcase route: along the side road, then diagonally across to the
    // inner cell of the right half, and over to the curb cell further on.
    const route = [_][2]i32{ .{ 1, 22 }, .{ 2, 22 }, .{ 3, 22 }, .{ 4, 22 }, .{ 5, 21 }, .{ 6, 20 }, .{ 6, 19 }, .{ 7, 18 }, .{ 7, 17 }, .{ 7, 16 }, .{ 7, 15 }, .{ 8, 14 }, .{ 8, 13 }, .{ 8, 12 }, .{ 8, 11 }, .{ 8, 10 }, .{ 8, 9 }, .{ 8, 8 }, .{ 8, 7 }, .{ 8, 6 }, .{ 8, 5 }, .{ 8, 4 } };
    var cells: [route.len]i32 = undefined;
    for (route, &cells) |r, *id| id.* = tile(r[0], r[1]);
    const h = try spawn(&reg, m, tile(0, 22), .bus);
    var motor = Motor{};
    for (0..900) |_| {
        const result = motor.advance(m, &reg, h, &cells, .bus, tick);
        if (result == .arrived) break;
        try t.expect(result != .blocked);
    } else return error.Stalled;
}

// Matt: "Vehicles need smarter methods for going around parked vehicles
// in their way." A truck parked in the lane is passed on the left once the
// other lane is clear, and a bus coming the other way is let by first.
test "drivers pass a vehicle parked in their lane once the other lane is clear" {
    defer park.world.shutdown();
    const m = try fixture();
    for (2..30) |z| for (5..9) |x| {
        _ = m.setCell(tile(@intCast(x), @intCast(z)), park.map.ROAD, 0, 0, 0, false);
    };
    for ([_]bool{ false, true }) |oncoming| {
        var reg = Registry.init(t.allocator);
        defer reg.deinit();
        const stopped = reg.get(try spawn(&reg, m, tile(5, 15), .maintenance)).?;
        stopped.x = 12;
        const a = try spawn(&reg, m, tile(5, 3), .maintenance);
        const b = try spawn(&reg, m, tile(8, 28), .bus);
        if (!oncoming) reg.get(b).?.visible = false;
        var ours: [24]i32 = undefined;
        var theirs: [24]i32 = undefined;
        for (&ours, &theirs, 0..) |*x, *y, i| {
            x.* = tile(5, 4 + @as(i32, @intCast(i)));
            y.* = tile(8, 27 - @as(i32, @intCast(i)));
        }
        var left = Motor{};
        var right = Motor{};
        const us = reg.get(a).?;
        const bus = reg.get(b).?;
        var pulled_out = false;
        var bus_passed_first = !oncoming;
        for (0..900) |_| {
            const one = left.advance(m, &reg, a, &ours, .maintenance, tick);
            try t.expect(one != .blocked);
            if (oncoming) _ = right.advance(m, &reg, b, &theirs, .bus, tick);
            if (us.x > 13.5) {
                pulled_out = true;
                // Never out in the other lane beside the oncoming bus.
                if (oncoming) try t.expect(bus.z < us.z - 2 or bus_passed_first);
            }
            if (oncoming and bus.z + bodyLength(.bus) * 0.5 < us.z - bodyLength(.maintenance) * 0.5) bus_passed_first = true;
            const pair = [_]*const Entity{ stopped, bus };
            for (pair, [_]Role{ .maintenance, .bus }) |o, role| {
                if (!o.visible) continue;
                const clear_x = @abs(o.x - us.x) >= halfWidth(role) + halfWidth(.maintenance);
                const clear_z = @abs(o.z - us.z) >= (bodyLength(role) + bodyLength(.maintenance)) * 0.5;
                try t.expect(clear_x or clear_z);
            }
            if (one == .arrived) break;
        } else return error.Stalled;
        try t.expect(pulled_out);
        try t.expect(bus_passed_first);
        try t.expectApproxEqAbs(@as(f64, 11), us.x, 1e-6);
    }
}

test "lane change near a platform eases steering to keep the tail clear" {
    defer park.world.shutdown();
    const m = try fixture();
    var reg = Registry.init(t.allocator);
    defer reg.deinit();
    for (2..16) |z| {
        _ = m.setCell(tile(4, @intCast(z)), park.map.BUILT, 0, 0, 0, false);
        for (5..9) |x| _ = m.setCell(tile(@intCast(x), @intCast(z)), park.map.ROAD, 0, 0, 0, false);
    }
    const h = try spawn(&reg, m, tile(5, 4), .bus);
    const e = reg.get(h).?;
    var motor = Motor{};
    const path = [_]i32{ tile(5, 5), tile(5, 6), tile(5, 7), tile(6, 8), tile(7, 9), tile(7, 10), tile(7, 11), tile(7, 12), tile(7, 13) };
    const shape = Profile.of(.bus).shape();
    for (0..250) |_| {
        const result = motor.advance(m, &reg, h, &path, .bus, tick);
        try t.expect(m.bodyFits(e.x, e.z, motor.yaw, &.{shape}, park.map.BODY_ALL | park.map.BODY_WALLS));
        if (result == .arrived) return;
        try t.expectEqual(.moving, result);
    }
    return error.Stalled;
}

test "a jeep cruises at tour speed along a wide straight between curves" {
    defer park.world.shutdown();
    const m = try fixture();
    var reg = Registry.init(t.allocator);
    defer reg.deinit();
    var route: [24]i32 = undefined;
    for (&route, 0..) |*id, i| {
        id.* = tile(12, @intCast(i + 3));
        _ = m.setCell(id.*, park.map.TRACK | park.map.TRACK_MID, 0, 0, 0, false);
        _ = m.setCell(id.* + 1, park.map.TRACK, 0, 0, 0, false);
    }
    const h = try spawn(&reg, m, route[0], .tour);
    var motor = Motor{};
    for (0..100) |tick_id| {
        try t.expectEqual(.moving, motor.advance(m, &reg, h, route[1..], .tour, tick));
        if (tick_id > 55) {
            try t.expectApproxEqAbs(4.5, motor.speed, tiny);
            try t.expectApproxEqAbs(26, reg.get(h).?.x, tiny);
        }
    }
}

test "a departing service truck waits for an approaching bus in its lane" {
    defer park.world.shutdown();
    const m = try fixture();
    var reg = Registry.init(t.allocator);
    defer reg.deinit();
    const truck = try spawn(&reg, m, tile(8, 6), .maintenance);
    reg.get(truck).?.visible = false;
    const bus = reg.get(try spawn(&reg, m, tile(8, 18), .bus)).?;
    bus.vz = -3;
    try t.expect(!canPullOut(&reg, truck));
    bus.vz = 3;
    try t.expect(canPullOut(&reg, truck));
    bus.vz = -3;
    bus.x += 6;
    try t.expect(canPullOut(&reg, truck));
}

// Two maintenance vehicles from the same workshop can meet on the same
// path, or one cell apart on a wider one. The latter is still 20 cm too
// close at full body width. Check both bumpers every tick of the pass.
test "maintenance drivers pass on a shared path and rejoin their routes" {
    defer park.world.shutdown();
    const m = try fixture();
    const Case = struct { start: i32 = 3, row: i32 = 12, role: Role = .maintenance };
    for ([_]Case{ .{}, .{ .row = 11 }, .{ .start = 14 }, .{ .role = .ranger }, .{ .role = .medic }, .{ .role = .bus, .row = 11 }, .{ .role = .bus } }) |case| {
        const end = 31 - case.start;
        var reg = Registry.init(t.allocator);
        defer reg.deinit();
        const a = try spawn(&reg, m, tile(case.start, 12), .maintenance);
        const b = try spawn(&reg, m, tile(end, case.row), case.role);
        const east = reg.get(a).?;
        const west = reg.get(b).?;
        var outbound: [25]i32 = undefined;
        var home: [25]i32 = undefined;
        const n: usize = @intCast(28 - case.start);
        for (outbound[0..n], home[0..n], 0..) |*x, *z, i| {
            x.* = tile(case.start + 1 + @as(i32, @intCast(i)), 12);
            z.* = tile(end - 1 - @as(i32, @intCast(i)), case.row);
        }
        var left = Motor{};
        var right = Motor{};
        const bumper = (bodyLength(.maintenance) + bodyLength(case.role)) * 0.5;
        var side_by_side = false;
        for (0..300) |_| {
            const one = left.advance(m, &reg, a, outbound[0..n], .maintenance, tick);
            const two = right.advance(m, &reg, b, home[0..n], case.role, tick);
            try t.expect(one != .blocked and two != .blocked);
            if (@abs(east.x - west.x) < bumper) {
                side_by_side = true;
                const half = halfWidth(.maintenance) + halfWidth(case.role);
                try t.expect(east.z - west.z > half);
            }
            if (one == .arrived and two == .arrived) break;
        } else return error.Stalled;
        try t.expect(side_by_side);
        try t.expectApproxEqAbs(57, east.x, tiny);
        try t.expectApproxEqAbs(7, west.x, tiny);
        try t.expectApproxEqAbs(25, east.z, tiny);
        try t.expectApproxEqAbs(@as(f64, @floatFromInt(case.row * 2 + 1)), west.z, tiny);
    }
}

// A narrow bridge has no verge. A truck already waiting at a bumper
// must stay on the deck until the obstruction clears or it can reroute.
test "a shared path with no safe shoulder keeps a real obstruction" {
    defer park.world.shutdown();
    const m = try fixture();
    var reg = Registry.init(t.allocator);
    defer reg.deinit();
    var cells: [16]i32 = undefined;
    for (&cells, 0..) |*id, i| {
        id.* = tile(@intCast(i + 6), 12);
        _ = m.setCell(id.*, park.map.ROAD | park.map.WATER, park.map.BRIDGE_ROAD, 0, 1, false);
        for ([_]i32{ -size, size }) |off| _ = m.setCell(id.* + off, park.map.WATER, 0, 0, 0, false);
    }
    const a = try spawn(&reg, m, cells[0], .maintenance);
    const b = try spawn(&reg, m, cells[6], .maintenance);
    var motor = Motor{};
    for (0..200) |_| {
        _ = motor.advance(m, &reg, a, cells[1..], .maintenance, tick);
        try t.expectEqual(25, reg.get(a).?.z);
        try t.expect(reg.get(a).?.x + bodyLength(.maintenance) < reg.get(b).?.x);
    }
    try t.expectEqual(0, motor.speed);
    try t.expectApproxEqAbs(pi / 2.0, motor.travelHeading(m, reg.get(a).?, cells[1..]), tiny);
    reg.get(b).?.visible = false;
    try t.expectEqual(.arrived, try finish(m, &reg, a, cells[1..], &motor));
}
