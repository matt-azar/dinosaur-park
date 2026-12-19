//! Short maneuvers for a dinosaur or a vehicle that cannot just steer at a
//! point. A cell may be reachable on foot but impossible nose first. Look
//! for a swept way into it, including a turn before the step if necessary.
//! Keep that choice until the step is done. In particular, steering must
//! not undo a turn along the rail on the next tick.
const std = @import("std");
const animals = @import("animals.zig");
const map = @import("map.zig");
const Dino = animals.Dino;
const Ground = animals.Ground;
const Shape = map.Shape;
const pi: f64 = std.math.pi;

/// A fence on the same line one cell either side of this edge.
/// A narrow break in a fence still needs turning room on both sides.
fn flanked(g: Ground, x: i32, z: i32, dx: i32, dz: i32) bool {
    for ([_]i32{ -1, 1 }) |side| {
        const u = x + side * dz;
        const v = z + side * dx;
        if (g.m.fenceBetween(u, v, u + dx, v + dz) != map.FENCE_NONE) return true;
    }
    return false;
}

const dirs = [_][2]i32{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } };

/// An open side of the cell has a fence post at either end. Here
/// even a small animal may have to start a turn before it steps.
pub fn byOpening(g: Ground, px: f64, pz: f64) bool {
    const x = g.cellOf(px);
    const z = g.cellOf(pz);
    for (dirs) |d| {
        if (g.m.fenceBetween(x, z, x + d[0], z + d[1]) == map.FENCE_NONE and flanked(g, x, z, d[0], d[1])) return true;
    }
    return false;
}

const Point = struct {
    x: f64,
    z: f64,

    fn distance(a: Point, b: Point) f64 {
        return animals.hyp(b.x - a.x, b.z - a.z);
    }

    /// Replanning a chase can scatter a path's intermediate points
    /// again in the very same cells. The turn still leads to those
    /// cells. A final point, by contrast, can be a specific target.
    fn same(a: Point, g: Ground, x: f64, z: f64, last: bool) bool {
        if (a.x == x and a.z == z) return true;
        return !last and g.cellOf(a.x) == g.cellOf(x) and g.cellOf(a.z) == g.cellOf(z);
    }

    fn toward(a: Point, b: Point) f64 {
        return std.math.atan2(b.x - a.x, b.z - a.z);
    }
};

const Pose = struct {
    p: Point,
    h: f64,
    neck: f64 = 0,
    tail: f64 = 0,

    fn now(d: *const Dino) Pose {
        return .{ .p = .{ .x = d.x, .z = d.z }, .h = d.heading, .neck = d.neck_bend, .tail = d.tail_bend };
    }

    fn sweep(a: Pose, b: Pose, g: Ground, fences: *const map.Fences, body: []const Shape) bool {
        const bends = [3]f64{ 0, b.neck, b.tail };
        return g.m.sweepAmong(fences, a.p.x, a.p.z, a.h, b.p.x, b.p.z, b.h, body, &bends) == 1;
    }
};

/// Speeds and limits for one slice of the walk. A sweep through a whole
/// maneuver and the shorter actual step may sample different points on a
/// curved path. Check both before committing, using the same step here and
/// in the walker so a rejected first step cannot be picked over and over.
pub const Motion = struct {
    dt: f64,
    speed: f64,
    pace: f64,
    agility: f64,
    gain: f64,
    brake: f64,
    /// Its turn rate now (signed, radians a second) and how fast that may
    /// change: a maneuver's turn gathers pace and never swaps sides at once.
    rate: f64 = 0,
    accel: f64 = std.math.inf(f64),

    /// How fast it may turn this step toward a heading `by` radians away.
    fn turnRate(self: Motion, by: f64) f64 {
        const along = std.math.clamp(if (by < 0) -self.rate else self.rate, -self.agility, self.agility);
        const gather = @min(self.agility, along + self.accel * self.dt);
        // Easing off as the heading comes round, never to a crawl.
        const ease = @sqrt(2.0 * self.accel * @abs(by)) + self.accel * self.dt;
        return @max(0.0, @min(gather, ease));
    }

    const Stride = struct { end: Pose, speed: f64, done: bool };

    fn toward(self: Motion, a: Pose, b: Pose, stop: bool) Stride {
        const dt = self.dt;
        const dist = a.p.distance(b.p);
        const turn_by = map.wrapPi(b.h - a.h);
        const face = if (dist > 1e-6) @cos(a.p.toward(b.p) - b.h) else 0;
        var want = self.pace * (0.5 + 0.5 * @max(0.0, face));
        if (stop) want = @min(want, @sqrt(2.0 * self.brake * dist));
        const speed = if (dist < 1e-6) 0 else animals.moveToward(self.speed, want, (if (want > self.speed) self.gain else self.brake) * dt);
        var t: f64 = 1.0;
        if (dist > 1e-6) t = @min(t, dt * speed / dist);
        const turn = @max(@abs(turn_by), @abs(b.neck - a.neck), @abs(b.tail - a.tail));
        if (turn > 1e-6) t = @min(t, dt * self.agility / turn);
        if (@abs(turn_by) > 1e-6) t = @min(t, dt * self.turnRate(turn_by) / @abs(turn_by));
        const end = Pose{
            .p = .{ .x = a.p.x + (b.p.x - a.p.x) * t, .z = a.p.z + (b.p.z - a.p.z) * t },
            .h = a.h + turn_by * t,
            .neck = a.neck + (b.neck - a.neck) * t,
            .tail = a.tail + (b.tail - a.tail) * t,
        };
        // A through waypoint can fall a fraction of a stride ahead.
        // Clipping the step there is not braking. Carry the velocity
        // into the next leg unless turning limits how fast we can go.
        const exit_speed = if (turn > 1e-6) @min(speed, dist * self.agility / turn) else speed;
        return .{ .end = end, .speed = exit_speed, .done = t == 1 };
    }
};

/// Per walker, like its waypoints. Make room if necessary, turn and step.
/// No search state on the map (several animals may be walking in parallel).
pub const Plan = struct {
    to: Pose = undefined,
    retreat: ?Pose = null,
    turn: ?Pose = null,
    expected: Point = undefined,
    waypoint: Point = undefined,
    next: Point = undefined,
    pops: u8 = 0,

    pub fn active(self: *const Plan) bool {
        return self.pops != 0;
    }

    pub fn matches(self: *const Plan, d: *const Dino, g: Ground) bool {
        if (!self.active() or d.wn < @as(f64, @floatFromInt(self.pops))) return false;
        if (!self.waypoint.same(g, d.w0x, d.w0z, d.route_n == 1)) return false;
        if (self.pops == 2 and !self.next.same(g, d.w1x, d.w1z, d.route_n == 2)) return false;
        // An outside move (a pickup, a shove or a new release) invalidates
        // the starting place even if the script kept the same waypoint.
        return self.expected.distance(.{ .x = d.x, .z = d.z }) < 0.01;
    }

    /// A route names a cell. Use the space in it. The walker's random
    /// scatter can put a waypoint inside the rail's clearance. Along a
    /// fence leave another half-width for legs and the swing of the
    /// drawn body, staying on the dry side of the far edge of the cell.
    fn foot(g: Ground, w: Point, width: f64, last: bool) Point {
        const x = g.cellOf(w.x);
        const z = g.cellOf(w.z);
        var p = if (last) w else Point{ .x = g.center(x), .z = g.center(z) };
        const half = g.cell() * 0.5;
        const room = std.math.clamp(2 * width + map.FENCE_HALF_HIGH - half, 0, half - map.FENCE_HALF_HIGH);
        const left = g.m.fenceBetween(x, z, x - 1, z) != map.FENCE_NONE;
        const right = g.m.fenceBetween(x, z, x + 1, z) != map.FENCE_NONE;
        const top = g.m.fenceBetween(x, z, x, z - 1) != map.FENCE_NONE;
        const bottom = g.m.fenceBetween(x, z, x, z + 1) != map.FENCE_NONE;
        if (left != right) p.x = g.center(x) + (if (left) room else -room);
        if (top != bottom) p.z = g.center(z) + (if (top) room else -room);
        return p;
    }

    /// Only commit to a turn if we can get to the waypoint after it.
    pub fn find(self: *Plan, d: *const Dino, g: Ground, body: []const Shape, motion: Motion) bool {
        const from = Pose.now(d);
        const w = Point{ .x = d.w0x, .z = d.w0z };
        const next = Point{ .x = d.w1x, .z = d.w1z };
        self.* = .{ .expected = from.p, .waypoint = w, .next = next };
        var search = Search{
            .g = g,
            .body = body,
            .from = from,
            .motion = motion,
            .finish = d.route_n == 1,
            .opening = byOpening(g, d.x, d.z),
        };
        const width = @max(body[0].half, body[1].half, body[2].half);
        const at = foot(g, w, width, d.route_n == 1);
        const after = foot(g, next, width, d.route_n == 2);
        const along = if (d.wn > 1) at.toward(after) else from.p.toward(at);
        if (search.path(at, along, self)) {
            self.pops = 1;
            return true;
        }
        // A point path can turn at the very tip of a fence. Bypass the
        // corner only with a checked path all the way to the next point.
        search.finish = d.route_n == 2;
        if (d.wn > 1 and search.path(after, from.p.toward(after), self)) {
            self.pops = 2;
            return true;
        }
        if (!search.opening and search.around(at, along, self)) {
            self.pops = 1;
            return true;
        }
        return false;
    }

    /// Replay the very same sweep in pieces at the animal's speed and
    /// turn rate. Check the actual stride too: ground and fences can change
    /// between ticks. A step sideways or back takes half pace.
    pub fn step(self: *Plan, d: *Dino, g: Ground, body: []const Shape, fences: *const map.Fences, motion: Motion) u8 {
        const a = Pose.now(d);
        const b = self.retreat orelse self.turn orelse self.to;
        const finish = d.route_n == @as(f64, @floatFromInt(self.pops));
        const stride = motion.toward(a, b, self.retreat != null or finish);
        const end = stride.end;
        if (!g.mayStep(g.cellOf(d.x), g.cellOf(d.z), g.cellOf(end.p.x), g.cellOf(end.p.z)) or !a.sweep(end, g, fences, body)) {
            self.* = .{};
            d.speed = 0;
            return 0;
        }
        self.expected = end.p;
        d.speed = stride.speed;
        d.x = end.p.x;
        d.z = end.p.z;
        d.turn = if (motion.dt > 0) map.wrapPi(end.h - a.h) / motion.dt else 0;
        d.heading = end.h;
        d.neck_bend = end.neck;
        d.tail_bend = end.tail;
        if (!stride.done) return 0;
        if (self.retreat != null) {
            self.retreat = null;
            return 0;
        }
        if (self.turn != null) {
            self.turn = null;
            return 0;
        }
        // A sideways or backward move cannot coast on in the direction
        // of the nose once the last waypoint comes off the route.
        if (finish) d.speed = 0;
        const done = self.pops;
        self.* = .{};
        return done;
    }
};

const Search = struct {
    g: Ground,
    body: []const Shape,
    from: Pose,
    motion: Motion,
    finish: bool,
    opening: bool,
    fences: map.Fences = .{},

    fn canStart(self: *const Search, b: Pose, stop: bool) bool {
        const a = self.from;
        if (!a.sweep(b, self.g, &self.fences, self.body)) return false;
        const stride = self.motion.toward(a, b, stop);
        const g = self.g;
        const p = stride.end.p;
        return g.mayStep(g.cellOf(a.p.x), g.cellOf(a.p.z), g.cellOf(p.x), g.cellOf(p.z)) and
            (stride.done or a.sweep(stride.end, g, &self.fences, self.body));
    }

    /// A turn in place must actually change the pose. Otherwise it
    /// can accept a zero-length step just before the same rejected
    /// forward stride on every new search.
    fn canTurn(self: *const Search, turn: Pose) bool {
        const a = self.from;
        return (@abs(map.wrapPi(turn.h - a.h)) > 1e-6 or @abs(a.neck) > 1e-6 or @abs(a.tail) > 1e-6) and
            self.canStart(turn, true);
    }

    fn path(self: *Search, dest: Point, along: f64, plan: *Plan) bool {
        const a = self.from;
        const g = self.g;
        if (!g.clear(a.p.x, a.p.z, dest.x, dest.z)) return self.opening and self.around(dest, along, plan);
        var reach: f64 = 0.0;
        for (self.body) |s| reach = @max(reach, s.reach());
        g.m.gatherFences(a.p.x, a.p.z, dest.x, dest.z, reach, map.BODY_ALL, &self.fences);
        const toward = a.p.toward(dest);
        // Fence sections follow the two grid axes. Travel in either
        // direction along either one, even backing out when a turn would
        // sweep a long tail through a rail.
        const headings = [_]f64{ toward, along, a.h, 0, pi / 2, pi, -pi / 2, toward + pi };
        var best = std.math.inf(f64);
        for (headings) |h| {
            const by = @abs(map.wrapPi(h - a.h));
            const cost = by + 2.0 * (1.0 - @cos(h - toward)) + (1.0 - @cos(h - along));
            if (cost >= best) continue;
            const end = Pose{ .p = dest, .h = h };
            if (self.connect(end, plan)) best = cost;
        }
        if (best < std.math.inf(f64)) return true;
        // At an opening, make room on either side before trying to
        // hook a bent neck or tail round the end post.
        if (self.opening and self.around(dest, along, plan)) return true;
        // Straightening a bent neck or tail may itself cross a rail.
        var held = a;
        held.p = dest;
        if (self.canStart(held, self.finish)) {
            plan.to = held;
            return true;
        }
        // In a corner it may only fit with a joint bent. Include oblique
        // approaches. Try each joint independently, never the product of
        // every neck and tail angle.
        for (0..16) |k| {
            const h = a.h + map.wrapPi(@as(f64, @floatFromInt(k)) * (pi / 8.0) - a.h);
            const cost = @abs(h - a.h) + 2.0 * (1.0 - @cos(h - toward)) + (1.0 - @cos(h - along));
            if (cost >= best) continue;
            const end = Pose{ .p = dest, .h = h };
            if (self.bent(end, plan)) best = cost;
        }
        return best < std.math.inf(f64);
    }

    /// Minimum distance to step out of the corner to turn any way.
    /// A shorter move may suffice for the heading that fits at the goal.
    fn pivot(self: *const Search, radius: f64) Point {
        const g = self.g;
        const p = self.from.p;
        var result = p;
        for (dirs) |dir| {
            var x = g.cellOf(p.x);
            var z = g.cellOf(p.z);
            var dist = g.cell() * 0.5;
            while (dist <= radius + g.cell()) : (dist += g.cell()) {
                const nx = x + dir[0];
                const nz = z + dir[1];
                if (g.m.fenceBetween(x, z, nx, nz) != map.FENCE_NONE or flanked(g, x, z, dir[0], dir[1])) {
                    const sign: f64 = @floatFromInt(dir[0] + dir[1]);
                    const wall = if (x != nx) g.center(x) else g.center(z);
                    const target = wall + (g.cell() * 0.5 - radius) * sign;
                    const coord = if (x != nx) &result.x else &result.z;
                    if ((coord.* - target) * sign > 0) coord.* = target;
                    break;
                }
                x = nx;
                z = nz;
            }
        }
        return result;
    }

    /// A corner can admit the body in one orientation but leave no
    /// turning room at all. Look for a place to turn, checking all three
    /// sweeps before taking even the first step away from the goal.
    fn around(self: *Search, dest: Point, along: f64, plan: *Plan) bool {
        const g = self.g;
        const a = self.from;
        var reach: f64 = 0;
        for (self.body) |s| reach = @max(reach, s.reach());
        const room = self.pivot(reach + map.FENCE_HALF_HIGH);
        const dist = a.p.distance(room);
        if (dist < 1e-6) return false;
        // The body can be longer than half the pen. Backing up all
        // the way would put the other end through the opposite wall.
        // Search the turning space at half-cell intervals, only as
        // far as a turn with the body's full reach would need.
        const steps: usize = @intFromFloat(@ceil(dist / (g.cell() * 0.5)));
        const f = &self.fences;
        g.m.gatherFences(@min(a.p.x, dest.x, room.x), @min(a.p.z, dest.z, room.z), @max(a.p.x, dest.x, room.x), @max(a.p.z, dest.z, room.z), reach, map.BODY_ALL, f);
        var straight = self.body[0..3].*;
        straight[1].angle = 0;
        straight[2].angle = 0;
        var best = std.math.inf(f64);
        for (0..16) |k| {
            // Go square through a gap or parallel to the rail.
            // An oblique move can leave the tail hooked on a post.
            if (self.opening and k % 4 != 0) continue;
            const h = @as(f64, @floatFromInt(k)) * (pi / 8.0);
            var bends: [3]f64 = undefined;
            if (!g.m.fitAmong(f, dest.x, dest.z, h, &straight, &bends)) continue;
            const end = Pose{ .p = dest, .h = h, .neck = bends[1], .tail = bends[2] };
            var turned = straight;
            turned[1].angle = end.neck;
            turned[2].angle = end.tail;
            for (1..steps + 1) |i| {
                const share = @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(steps));
                var back = a;
                back.p.x += (room.x - a.p.x) * share;
                back.p.z += (room.z - a.p.z) * share;
                var turn = end;
                turn.p = back.p;
                const cost = a.p.distance(back.p) + back.p.distance(dest) + @abs(map.wrapPi(h - a.h)) + 1 - @cos(h - along);
                if (cost >= best) break;
                if (!g.clear(a.p.x, a.p.z, back.p.x, back.p.z) or !g.clear(back.p.x, back.p.z, dest.x, dest.z)) continue;
                if (!self.canStart(back, true) or !back.sweep(turn, g, f, self.body) or !turn.sweep(end, g, f, &turned)) continue;
                if (plan.retreat == null) _ = animals.gait.retreats.fetchAdd(1, .monotonic);
                plan.retreat = back;
                plan.turn = turn;
                plan.to = end;
                best = cost;
                break;
            }
        }
        return best < std.math.inf(f64);
    }

    /// The least bend that clears the entire move, trying either side.
    fn joint(self: *const Search, a: Pose, b: Pose, part: []const Shape) ?f64 {
        const s = part[0];
        const count: usize = @intFromFloat(@round(s.most / map.BEND_STEP));
        for (0..2 * count + 1) |i| {
            const angle = @as(f64, @floatFromInt((i + 1) / 2)) * (if (i % 2 == 0) map.BEND_STEP else -map.BEND_STEP);
            if (self.g.m.sweepAmong(&self.fences, a.p.x, a.p.z, a.h, b.p.x, b.p.z, b.h, part, &.{angle}) == 1) return angle;
        }
        return null;
    }

    fn bent(self: *const Search, end: Pose, plan: *Plan) bool {
        const a = self.from;
        const g = self.g;
        const f = &self.fences;
        // The trunk has no joints. Reject the heading cheaply before
        // considering bends at either end.
        if (g.m.depthAmong(f, end.p.x, end.p.z, @sin(end.h), @cos(end.h), self.body[0..1]) > 0) return false;
        const turn = Pose{ .p = a.p, .h = end.h };
        for ([_]bool{ false, true }) |first| {
            var body: [3]Shape = self.body[0..3].*;
            if (first) {
                if (!self.canTurn(turn)) continue;
                body[1].angle = 0;
                body[2].angle = 0;
            }
            const start = if (first) turn else a;
            if (!start.sweep(end, g, f, body[0..1])) continue;
            var b = end;
            b.neck = self.joint(start, end, body[1..2]) orelse continue;
            b.tail = self.joint(start, end, body[2..3]) orelse continue;
            if (first and !start.sweep(b, g, f, &body)) continue;
            if (!first and !self.canStart(b, self.finish)) continue;
            plan.to = b;
            plan.turn = if (first) turn else null;
            return true;
        }
        return false;
    }

    fn connect(self: *const Search, end: Pose, plan: *Plan) bool {
        var straight: [3]Shape = self.body[0..3].*;
        straight[1].angle = 0;
        straight[2].angle = 0;
        const m = self.g.m;
        const fences = &self.fences;
        if (m.depthAmong(fences, end.p.x, end.p.z, @sin(end.h), @cos(end.h), &straight) > 0) return false;
        const a = self.from;
        const turn = Pose{ .p = a.p, .h = end.h };
        // Come round before walking when the goal is behind, or when
        // walking while turning would clip a fence.
        const behind = @abs(map.wrapPi(turn.h - a.h)) > 1e-6 and @cos(a.p.toward(end.p) - a.h) < 0;
        if (behind and self.canTurn(turn) and turn.sweep(end, self.g, fences, &straight)) {
            plan.turn = turn;
        } else if (self.canStart(end, self.finish)) {
            plan.turn = null;
        } else if (!behind and self.canTurn(turn) and turn.sweep(end, self.g, fences, &straight)) {
            plan.turn = turn;
        } else return false;
        plan.to = end;
        return true;
    }
};

/// A wheeled body cannot sidestep like a walker. Around a tight bend, look
/// for a short way back onto the cell route by rolling forward or backing
/// with the wheels straight or turned. Use the same poses, broad phase and
/// swept clearance as the walker. Every returned chord has a heading at
/// each end, including the ones driven in reverse.
pub const DriveWay = struct {
    pub const limit = 32;
    steps: [limit]map.Map.Pose = undefined,
    n: usize = 0,

    // Bound the time and storage even for a sealed corner. Each visit
    // considers three wheel angles in each direction.
    const visits = 384;
    const Node = struct {
        pose: Pose,
        parent: u16,
        depth: u8,
        reverse: bool,
        cost: f64,
        rank: f64,
    };
    const Pool = struct {
        nodes: [1 + 6 * visits]Node = undefined,
        count: u16 = 0,
        open: [1 + 6 * visits]u16 = undefined,
        n: u16 = 0,
        // Only closed poses are stored, to keep a cheaper approach open.
        seen: [1024]u64 = @splat(0),

        fn add(self: *Pool, node: Node) void {
            const id = self.count;
            self.nodes[id] = node;
            self.count += 1;
            var i = self.n;
            self.n += 1;
            while (i > 0) {
                const j = (i - 1) / 2;
                if (self.nodes[self.open[j]].rank <= node.rank) break;
                self.open[i] = self.open[j];
                i = j;
            }
            self.open[i] = id;
        }

        fn take(self: *Pool) u16 {
            const id = self.open[0];
            self.n -= 1;
            const last = self.open[self.n];
            var i: u16 = 0;
            while (i * 2 + 1 < self.n) {
                var j = i * 2 + 1;
                if (j + 1 < self.n and self.nodes[self.open[j + 1]].rank < self.nodes[self.open[j]].rank) j += 1;
                if (self.nodes[self.open[j]].rank >= self.nodes[last].rank) break;
                self.open[i] = self.open[j];
                i = j;
            }
            self.open[i] = last;
            return id;
        }

        // Merge nearby poses, keeping distinct headings in the same cell.
        fn close(self: *Pool, p: Pose) bool {
            const x: u64 = @intFromFloat(@max(0, @round(p.p.x * 3.0)));
            const z: u64 = @intFromFloat(@max(0, @round(p.p.z * 3.0)));
            const angle: u64 = @intFromFloat(@round((p.h + 2 * pi) * (12.0 / pi)));
            const key = 1 + (x | z << 20 | (angle % 24) << 40);
            var i: usize = @intCast((key *% 0x9e3779b97f4a7c15) >> 54);
            while (self.seen[i] != 0) : (i = (i + 1) % self.seen.len) {
                if (self.seen[i] == key) return false;
            }
            self.seen[i] = key;
            return true;
        }
    };

    /// With room to stop at the end, any heading within `stop` meters
    /// will do. Rejoining the cell route requires a compatible heading.
    pub fn find(self: *DriveWay, m: *map.Map, start: map.Map.Pose, goal: map.Map.Pose, body: []const Shape, mode: u64, radius: f64, stop: f64) void {
        self.n = 0;
        if (body.len != 1 or radius < 1 or m.n <= 0) return;
        const g = Ground{ .m = m };
        const dest = Point{ .x = goal.x, .z = goal.z };
        const origin = Pose{ .p = .{ .x = start.x, .z = start.z }, .h = map.wrapPi(start.heading) };
        const step = @min(radius * (pi / 8.0), m.cellSize() * 0.9);
        const turn = step / radius;
        var pool = Pool{};
        pool.add(.{ .pose = origin, .parent = 0, .depth = 0, .reverse = false, .cost = 0, .rank = 0 });
        var expanded: usize = 0;
        while (pool.n > 0 and expanded < visits) {
            var id = pool.take();
            const node = pool.nodes[id];
            const a = node.pose;
            if (!pool.close(a)) continue;
            expanded += 1;
            const meters = a.p.distance(dest);
            if (node.depth > 0 and (if (stop > 0) meters <= stop else meters <= 2 and @cos(a.h - goal.heading) > 0.55)) {
                self.n = node.depth;
                var i = self.n;
                while (i > 0) {
                    i -= 1;
                    const s = pool.nodes[id];
                    self.steps[i] = .{ .x = s.pose.p.x, .z = s.pose.p.z, .heading = s.pose.h };
                    id = s.parent;
                }
                return;
            }
            if (node.depth == limit) continue;
            var obstacles = map.Fences{};
            m.gatherFences(a.p.x, a.p.z, a.p.x, a.p.z, body[0].reach() + step, mode, &obstacles);
            const c = m.cellOf(a.p.x, a.p.z);
            for ([_]bool{ false, true }) |reverse| {
                const distance = if (reverse) -step else step;
                for ([_]f64{ 0, turn, -turn }) |delta| {
                    const mid = a.h + delta * 0.5;
                    const b = Pose{
                        .p = .{ .x = a.p.x + distance * @sin(mid), .z = a.p.z + distance * @cos(mid) },
                        .h = map.wrapPi(a.h + delta),
                    };
                    const next = m.cellOf(b.p.x, b.p.z);
                    if (!m.isDrivable(next.x, next.z)) continue;
                    if ((c.x != next.x or c.z != next.z) and m.vehicleFenced(c.x, c.z, next.x, next.z, (mode & map.BODY_FENCES) != map.BODY_ALL)) continue;
                    if (!a.sweep(b, g, &obstacles, body)) continue;
                    const left = b.p.distance(dest);
                    const switch_cost: f64 = if (node.depth > 0 and reverse != node.reverse) 2 else 0;
                    const cost = node.cost + step + switch_cost + (if (reverse) @as(f64, 0.5) else 0) + @abs(delta);
                    const angle = if (stop > 0) 0 else 2 * (1 - @cos(b.h - goal.heading));
                    pool.add(.{ .pose = b, .parent = id, .depth = node.depth + 1, .reverse = reverse, .cost = cost, .rank = cost + 1.7 * left + angle });
                }
            }
        }
    }
};
