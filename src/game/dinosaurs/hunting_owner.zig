//! On foot the player is another animal in the shared world. Build the
//! transient view once per simulation tick. Do not store pointers to the
//! simulation in the herd, which can move on reload.
const std = @import("std");
const park = @import("park");
const tm = park.timers;
const Sim = @import("../simulation/simulation.zig").Simulation;
const clock = @import("../../integration/clock.zig");
const ai = @import("behavior.zig");
const water = @import("../wildlife/wild_water.zig");
const hunting = @import("hunting.zig");
const bite = @import("bite.zig");
const chase = @import("chase.zig");
const Plan = @import("dinos.zig").Plan;
const an = park.animals;
const sp = park.spatial;
const vector = @import("../visitors/visitor_viewing.zig").point;
const f = struct {
    fn asFloat(n: anytype) f64 {
        return @floatFromInt(n);
    }
}.asFloat;

pub const Wind = park.senses.Wind;
pub fn wind(s: *const Sim) Wind {
    // A mission can hold a steady wind (Ridge Lift): radians toward which
    // it blows, as the compass, and its strength.
    if (s.scenario.id != .none) if (s.scenario.definition().wind) |w| return .{ .x = @sin(w[0]), .z = @cos(w[0]), .strength = w[1] };
    const days = 1 + f(s.time.tick) / f(@import("../survival/reserve.zig").dayTicks(s));
    const t = days * std.math.tau / 0.9;
    const a = f(s.input.seed % 997) * 0.37;
    const angle = a + 1.3 * @sin(t * 0.31 + a) + 0.5 * @sin(t * 1.07 + 2 * a) + 0.25 * @sin(t * 2.9);
    const u = days * std.math.tau;
    const strength = std.math.clamp(0.68 + 0.22 * @sin(u * 0.83 + 1) + 0.12 * @sin(u * 3.1), 0.35, 1);
    return .{ .x = @sin(angle), .z = @cos(angle), .strength = strength };
}
pub const Traveler = struct {
    active: bool = false,
    cell: i32 = -1,
    region: i32 = -1,
    x: f64 = 0,
    eye: f64 = 0,
    z: f64 = 0,
    /// Under a tower: the middle of the open cell beside it. Animals stay
    /// out of its frame and bite in between the legs from there.
    beside: ?[2]f64 = null,
    swimming: bool = false,
    moving: bool = false,
    /// How it moves now, for a hunter that cuts the corner (`chase.zig`).
    motion: chase.Motion = .{},
    stock: ?usize = null,
    // In The Tables Turn the hidden player steers the rex. The nearby
    // runner is evaluated only when this row's jaws actually close.
    runner_for: ?usize = null,
    caught: bool = false,
    // The runner is another animal's prey too on a stocked island. A
    // hunter that reaches him ends The Tables Turn for the played rex.
    taken: bool = false,
    fire: ?struct { cell: i32, x: f64, z: f64 } = null,
    seen: f64 = 1,
    breeze: Wind = .{ .x = 0, .z = 0, .strength = 0 },
    rally: u32 = 0,
    lead_x: f64 = 0,
    lead_z: f64 = 0,
    nearest: f64 = 1e6,
    hunter: u32 = 0,
    // One tick only. Contact runs after the herd has finished moving.
    strikes: std.StaticBitSet(@import("dinos.zig").max_slots) = .empty,
    /// Hunters whose jaws closed this tick (`bite.land`).
    bites: std.StaticBitSet(@import("dinos.zig").max_slots) = .empty,
    /// Hunters running it down on land this tick (`bite.close`).
    chasers: std.StaticBitSet(@import("dinos.zig").max_slots) = .empty,

    fn gap(t: *const Traveler, d: *const an.Dino) f64 {
        return an.hyp(d.x - t.x, d.z - t.z);
    }
    fn notices(t: *const Traveler, d: *const an.Dino, p: *const Plan, reach: f64) bool {
        return t.noticesAt(d.x, d.y + water.head(p, d), d.z, reach);
    }
    /// Livestock share the owner's stance, cover and scent with dinosaurs.
    pub fn noticesAt(t: *const Traveler, x: f64, eye: f64, z: f64, reach: f64) bool {
        const r = an.hyp(x - t.x, z - t.z);
        if (r <= 0.1) return true;
        if (r <= park.senses.scentRange(t.breeze, x - t.x, z - t.z, r, reach)) return true;
        const range = reach * t.seen;
        if (r > range) return false;
        if (r <= range * 0.3 or t.breeze.strength == 0) return true;
        return r < range * park.world.get().map.sight(vector(x, eye, z), vector(t.x, t.eye, t.z));
    }
    fn closer(t: *Traveler, d: *const an.Dino) void {
        const r = t.gap(d);
        if (r >= t.nearest) return;
        t.nearest = r;
        t.hunter = @intFromFloat(d.number);
    }
};

// Player.stealth. The HUD and the animals share the same open-ground
// estimate. Cover and scent are resolved separately by Traveler.notices.
fn visibility(s: *const Sim) f64 {
    if (!s.isReserve()) return 1;
    const p = &s.owner;
    var factor: f64 = switch (p.stance) {
        .stand => 1,
        .crouch => 0.55,
        .prone => 0.3,
    };
    const running = p.running and p.stance == .stand;
    factor *= @as(f64, if (p.speed < 0.05) 0.85 else if (running) 1.4 else 1.1);
    if (s.population.?.herd.kernel.env.dark) factor *= @as(f64, if (s.survival.life.torch) 1.3 else 0.65);
    return factor;
}

pub fn seenFrom(s: *const Sim) f64 {
    return 45 * visibility(s);
}

/// How the player on foot moves, also sideways or backward.
fn stepOf(p: *const @import("../player/owner.zig").State) chase.Motion {
    const x = p.x - p.px;
    const z = p.z - p.pz;
    const step = an.hyp(x, z);
    if (step < 1e-6) return .{};
    return .{ .x = p.speed * x / step, .z = p.speed * z / step, .speed = p.speed };
}

/// The cell a hunter goes to for him. Under a tower that is the open ground
/// beside it, since no animal walks among its legs.
pub fn reachedFrom(p: *const @import("../player/owner.zig").State) park.map.Cell {
    const m = &park.world.get().map;
    if (p.mode == .deck) {
        if (@import("../player/owner.zig").startSpot(p.x, p.z, false)) |beside| return m.cellOf(beside[0], beside[2]);
    }
    return m.cellOf(p.x, p.z);
}

pub fn prepare(s: *Sim) void {
    if (s.population == null or s.catalog == null) return;
    const b = &s.population.?.herd;
    const t = &b.ecology.traveler;
    t.* = .{};
    const p = &s.owner;
    const m = &park.world.get().map;
    if (s.scenario.id == .rex) {
        const h = s.scenario.subject orelse return;
        const r = &s.scenario.runner;
        t.* = .{ .runner_for = h.index, .x = r.x, .z = r.z };
        // On a stocked island the other carnivores see, smell and hunt
        // him as they would the owner on foot. The played rex is excluded
        // as a controlled animal (`interested`).
        if (!s.scenario.options().stock or s.scenario.status != .running) return;
        const at = m.cellOf(r.x, r.z);
        if (!m.inBounds(at.x, at.z)) return;
        t.active = true;
        t.cell = @intCast(m.index(at.x, at.z));
        t.region = m.regionOf(at.x, at.z);
        t.moving = r.speed >= 0.05;
        t.motion = .{ .x = r.speed * @sin(r.yaw), .z = r.speed * @cos(r.yaw), .speed = r.speed };
        t.eye = m.groundY(r.x, r.z) + 1.6;
        t.breeze = wind(s);
        return;
    }
    // On land, normal livestock selection applies. In water only the
    // played stock can leave the land graph and be pursued by swimmers.
    if (s.scenario.id == .pig) {
        const control = @import("animal_control.zig");
        const i = control.stockRow(s, s.scenario.stock) orelse return;
        const a = b.kernel.stockRow(i);
        if (!a.has(an.SF.SF_CONTROLLED) or a.has(an.SF.SF_DEAD | an.SF.SF_GONE) or !control.swimming(a)) return;
        const cell = m.cellOf(a.x, a.z);
        t.* = .{ .active = true, .cell = @intCast(m.index(cell.x, cell.z)), .swimming = true, .stock = i, .x = a.x, .z = a.z, .eye = a.y + 0.7 };
        t.motion = .{ .x = a.speed * @sin(a.heading), .z = a.speed * @cos(a.heading), .speed = a.speed };
        return;
    }
    if (!p.exposed() or p.spared_until > s.time.tick) return;
    if (!s.isReserve() and @import("../staff/operations.zig").guardNear(s, p.x, p.z, 12)) return;
    const at = reachedFrom(p);
    if (!m.inBounds(at.x, at.z)) return;
    t.* = .{
        .active = true,
        .cell = @intCast(m.index(at.x, at.z)),
        .region = m.regionOf(at.x, at.z),
        .moving = p.speed >= 0.05,
        .motion = stepOf(p),
        .swimming = p.swimming or (m.isWater(at.x, at.z) and !m.isBridge(at.x, at.z)),
        .x = p.x,
        .z = p.z,
        .eye = p.y + p.eye(),
    };
    if (p.mode == .deck) {
        const c = m.cellCenter(at.x, at.z);
        t.beside = .{ c.x, c.z };
    }
    if (!s.isReserve()) return;
    const l = &s.survival.life;
    t.breeze = wind(s);
    const camp = @import("../survival/camp.zig");
    if (camp.nearFire(s, 9)) |i| {
        const cell = s.survival.sites.items[i].cell;
        const q = camp.point(cell);
        t.fire = .{ .cell = cell, .x = q.x, .z = q.z };
    }
    t.seen = visibility(s);
    if (l.hunter != 0 and b.kernel.env.dark) {
        for (b.kernel.d_live, 0..) |active, i| {
            if (active == 0) continue;
            const d = b.kernel.dinoRow(i);
            if (d.number != f(l.hunter) or d.has(sp.DEAD | sp.CARRIED)) continue;
            const w = &b.plans[i].wild;
            if (w.kind == .deinonychus) {
                t.rally = w.band;
                t.lead_x = d.x;
                t.lead_z = d.z;
            }
            break;
        }
    }
}

/// Whether its jaws reach the traveler. On land that is the bite of any
/// hunter (`bite.zig`), which has to turn to prey that slips past it. A
/// snap that closes holds a little farther out than one that starts.
fn inReach(d: *const an.Dino, p: *const Plan, t: *const Traveler, closed: bool) bool {
    if (!t.swimming and an.Ground.now().regionOf(d.x, d.z) >= 0) {
        const at = bite.person(d, p, t.x, t.z);
        if (t.beside) |q| {
            if (!an.Ground.now().clear(d.x, d.z, q[0], q[1])) return false;
            return if (closed) bite.holds(d, p, at) else bite.starts(d, p, at);
        }
        if (closed) return bite.holds(d, p, at) and an.Ground.now().clear(d.x, d.z, t.x, t.z);
        return bite.touches(d, p, at);
    }
    const r = t.gap(d);
    if (r >= 1.2 + 3.4 * p.growth.scale * p.growth.build * (0.4 + 0.6 * d.growth)) return false;
    const m = &park.world.get().map;
    const steps: usize = @intFromFloat(@ceil(r * 2) + 1);
    var prev = m.cellOf(d.x, d.z);
    for (1..steps + 1) |i| {
        const q = f(i) / f(steps);
        const at = m.cellOf(d.x + (t.x - d.x) * q, d.z + (t.z - d.z) * q);
        if (at.x == prev.x and at.z == prev.z) continue;
        if (m.fenced(prev.x, prev.z, at.x, at.z) or m.isBuilt(at.x, at.z) or m.isGiant(at.x, at.z)) return false;
        prev = at;
    }
    return true;
}

/// One that rests after a hunt still snaps at someone this near its jaws.
const elbow_m = 1.0;

fn interested(d: *const an.Dino, p: *const Plan, t: *const Traveler, dark: bool) bool {
    if (!t.active or !d.has(sp.CARNIVORE) or d.has(sp.DEAD | sp.CARRIED | sp.GONE) or p.wild.airborne or
        d.growth < 0.4 or (d.hunt_rest > 0 and (t.swimming or t.gap(d) > d.head_front + elbow_m)) or ai.state(d) == .sleep or d.thirst >= 0.85 or
        @as(u32, @intFromFloat(d.dflags)) & (an.DF.DF_CONTROLLED | an.DF.DF_WINDED) != 0) return false;
    if (t.swimming and p.wild.water.rest > 0) return false;
    const pack = dark and p.wild.kind == .deinonychus;
    if (t.fire != null and d.hunger < 0.9 and !pack) return false;
    if (p.impact.charge > 0 and ai.state(d) == .hunt and d.skip < 0 and d.target < 0 and t.gap(d) < 100) return true;
    // A hungry hunter can follow the report briefly beyond sight. Once
    // it reaches ordinary range the same contact and shelter rules apply.
    if (ai.state(d) == .hunt and d.skip < 0 and d.target < 0 and
        p.wild.called != 0 and park.world.get().tick -| p.wild.called < 6 * clock.HZ and
        t.gap(d) < 70 and d.hunger > 0.3) return true;
    if (pack and t.rally != 0 and p.wild.band == t.rally and an.hyp(d.x - t.lead_x, d.z - t.lead_z) < 60) return true;
    var reach: f64 = if (pack or d.hunger > 0.3) 45 else 22;
    if (ai.state(d) == .doze) reach *= 0.5;
    if (dark and p.wild.kind.profile().night) reach /= 0.65;
    return t.notices(d, p, reach);
}

/// Find a dry destination for a land animal tracking a swimmer, near where
/// it is swimming to.
fn bank(self: *ai.Routine, t: *const Traveler) ?i32 {
    const x = t.x + t.motion.x * chase.ahead_s;
    const z = t.z + t.motion.z * chase.ahead_s;
    const m = self.g.m;
    const data = m.regionInfo(self.region) orelse return null;
    var closest: f64 = 36;
    var best: ?i32 = null;
    for (data.shore) |cell| {
        const q = self.center(cell);
        const r = an.hyp(q.x - x, q.z - z);
        if (r < closest and !self.refuses(cell)) {
            best = cell;
            closest = r;
        }
    }
    return best;
}

pub fn circling(s: *const Sim, i: usize) bool {
    const b = &s.population.?.herd;
    const fire = b.ecology.traveler.fire orelse return false;
    const w = &b.plans[i].wild;
    return b.kernel.env.dark and w.kind == .deinonychus and w.pursuit == fire.cell and b.kernel.dinoRow(i).hunger < 0.9;
}

/// Dinosaur._circle. Follow a 13 m ring around the fire. Animals join
/// from their current bearing so their first route stays on their side
/// of the fire. Their numbers select the direction after a reload too.
fn circle(self: *ai.Routine, t: *Traveler, dt: f64, previous: i32) !bool {
    const fire = t.fire.?;
    const d = self.d;
    const p = self.plan;
    const m = self.g.m;
    const started = previous != fire.cell;
    if (started) {
        if (previous < 0) self.turn.stats.hunts += 1;
        p.wild.called = park.world.get().tick;
        ai.pause(p, d, .watch, 0);
    }
    p.wild.pursuit = fire.cell;
    t.closer(d);
    p.think = tm.sub(p.think, dt);
    if (!started and p.think > 0 and (ai.state(d) == .hunt or ai.state(d) == .watch)) {
        if (p.route.empty()) self.facePoint(fire.x, fire.z);
        return true;
    }
    const number: u32 = @intFromFloat(d.number);
    const sign: f64 = if (number % 2 == 0) 1 else -1;
    const bearing = std.math.atan2(d.x - fire.x, d.z - fire.z);
    const here = m.cellOf(d.x, d.z);
    p.think = 1.2;
    // Look at neighboring sectors if the nearest ring cell is blocked,
    // trying the forward side first. Never aim across the fire.
    for ([_]f64{ 0, 0.32, -0.32, 0.64, -0.64, 0.96 }) |offset| {
        if (self.turn.searches == 0) {
            p.think = 0;
            break;
        }
        const a = bearing + sign * (0.18 * p.think + offset);
        const wanted = m.cellOf(fire.x + 13 * @sin(a), fire.z + 13 * @cos(a));
        const at = m.nearestWalkable(wanted.x, wanted.z, 1);
        if (!m.inBounds(at.x, at.z) or m.regionOf(at.x, at.z) != self.region) continue;
        if (at.x == here.x and at.z == here.z) continue;
        const goal: i32 = @intCast(m.index(at.x, at.z));
        if (try self.routeTo(goal, .hunt)) {
            hunting.forget(d);
            return true;
        }
    }
    ai.pause(p, d, .watch, 0);
    self.facePoint(fire.x, fire.z);
    return true;
}

/// A stationary lurker surges onto its own bank. Ordinary swimming
/// pursuit takes over when the target enters the channel.
fn ambush(self: *ai.Routine, t: *Traveler, dt: f64) bool {
    const d = self.d;
    const p = self.plan;
    const w = &p.wild.water;
    if (p.wild.kind != .deinosuchus or w.bank < 0 or w.wading or w.rest > 0 or t.swimming) return false;
    const m = self.g.m;
    if (m.regionOf(@rem(w.bank, m.n), @divTrunc(w.bank, m.n)) != t.region) return false;
    if (ai.state(d) != .ambush) {
        if (ai.state(d) != .swim or !p.route.empty() or t.gap(d) >= @import("hunting_select.zig").ambush_reach) return false;
        d.state = an.DS.DS_AMBUSH;
        hunting.forget(d);
        p.timer = 0;
        self.turn.stats.hunts += 1;
        return true;
    }
    p.timer = tm.add(p.timer, dt);
    if (p.timer > 3.5) {
        water.miss(self);
        return true;
    }
    const move = water.stride(self, t.x, t.z, 1.6 * d.run * (0.6 + 0.4 * d.growth), dt);
    const landed = self.g.regionOf(d.x, d.z) == t.region;
    if (!landed and move == .progress) return true;
    const reach = 4 + 3.4 * p.growth.scale * p.growth.build * (0.4 + 0.6 * d.growth);
    if (t.gap(d) < reach and water.clearStrike(d, t.x, t.z)) t.strikes.set(self.id);
    if (landed) {
        w.cooldown = 16;
        w.bank = -1;
        w.target = -1;
        p.timer = 0;
        d.state = an.DS.DS_HUNT;
    } else water.miss(self);
    return true;
}

/// Whether it could go straight at the traveler. One on the bank after a
/// swimmer never can, so its patience does not depend on who is faster.
fn straight(self: *const ai.Routine, t: *const Traveler) bool {
    if (self.region < 0) return water.clearStrike(self.d, t.x, t.z);
    return !t.swimming and self.g.clear(self.d.x, self.d.z, t.x, t.z);
}

pub fn live(self: *ai.Routine, dt: f64) !bool {
    const b = self.turn.batch;
    const t = &b.ecology.traveler;
    const d = self.d;
    const p = self.plan;
    const w = &p.wild;
    const previous = w.pursuit;
    // A loose one's pursuit in a park is of a guest (`wild_incidents.loose`).
    const prior = previous >= 0 and !w.loose;
    if (prior) w.pursuit = -1;
    if (!t.active or w.airborne or d.has(sp.DEAD | sp.CARRIED)) return false;
    const dark = b.kernel.env.dark;
    if (!d.has(sp.CARNIVORE)) {
        if (b.kernel.env.reserve and self.region >= 0 and self.region == t.region and d.thirst < 0.85 and
            (ai.state(d) == .idle or ai.state(d) == .watch or ai.state(d) == .wander) and p.think <= dt and t.notices(d, p, 10))
            return @import("herd.zig").fleeFrom(self, t.x, t.z);
        return false;
    }
    if (!interested(d, p, t, dark)) {
        if (prior and ai.state(d) == .hunt and d.target < 0 and d.skip < 0) ai.pause(p, d, .idle, 0);
        return false;
    }
    if (ai.state(d) == .ambush and (d.target >= 0 or d.skip >= 0)) {
        // A played pig leaves the land graph mid-lunge. Continue after
        // that same animal in the channel instead of recording a miss.
        if (!t.swimming or t.stock == null or d.target != f(t.stock.?)) return false;
        hunting.forget(d);
        d.state = an.DS.DS_SWIM;
        p.timer = 0;
    }
    const swim = w.kind == .deinosuchus or w.kind == .spinosaurus;
    if (!t.swimming and self.region != t.region and self.region >= 0) return false;
    if (t.fire != null and d.hunger < 0.9) {
        if (self.region < 0 or t.swimming) return false;
        return circle(self, t, dt, previous);
    }
    const near = inReach(d, p, t, false);
    if (swim and self.region < 0 and ambush(self, t, dt)) {
        if (!w.loose) w.pursuit = t.cell;
        t.closer(d);
        return true;
    }
    // One clock for the whole chase, also when each decision chooses a new
    // shore. It runs faster for a chase it is losing. A bite restarts it.
    const running = ai.state(d) == .hunt and d.skip < 0 and d.target < 0;
    // A step that is blocked leaves it idle for a moment.
    const chasing = running or (prior and (ai.state(d) == .swim or ai.state(d) == .idle));
    const elapsed = if (chasing and !near) p.timer + dt * chase.wear(d, p, t.x, t.z, t.motion, straight(self, t)) else 0;
    if (elapsed > chase.patience_s) {
        d.hunt_rest = chase.recovery(p);
        if (t.swimming or self.region < 0) try water.abandon(self) else ai.pause(p, d, .watch, 3);
        return true;
    }
    if (swim and (t.swimming or self.region < 0)) {
        if (try water.pursue(self, t.cell, t.x, t.z, t.motion, near, dt)) {
            if (!w.loose) {
                p.timer = elapsed;
                w.pursuit = t.cell;
            }
            t.closer(d);
            return true;
        }
    }
    if (self.region < 0) return false;
    const goal = if (!t.swimming) t.cell else bank(self, t) orelse return false;
    if (!w.loose) w.pursuit = goal;
    if (b.kernel.env.reserve) {
        if (!prior and !near and t.gap(d) > 14) {
            w.called = park.world.get().tick;
            ai.pause(p, d, .watch, 1.5);
        }
        if (ai.state(d) == .watch and p.timer > 0) {
            p.timer = tm.down(p.timer, dt);
            self.facePoint(t.x, t.z);
            t.closer(d);
            return true;
        }
    }
    // Over open ground it runs it down as it does an animal (`bite.close`).
    // Where its body could not pass (`refuse` keeps the cell) it takes a route.
    const at = self.g.m.cellOf(d.x, d.z);
    const here: i32 = @intCast(self.g.m.index(at.x, at.z));
    // A way that was blocked is worth another try soon, with the player so near.
    for (&p.refused, &p.refuse_s) |*cell, *left| if ((cell.* == here or cell.* == goal) and left.* < 58) {
        cell.* = -1;
        left.* = 0;
    };
    if (!self.refuses(here) or bite.within(d, p, bite.person(d, p, t.x, t.z))) t.chasers.set(self.id);
    if (t.chasers.isSet(self.id) and bite.quarry(b, self.id) != null) {
        if (!running) {
            ai.pause(p, d, .hunt, 0);
            if (!prior) self.turn.stats.hunts += 1;
        }
        hunting.forget(d);
        p.goal = here;
        p.timer = elapsed;
        t.closer(d);
        return true;
    }
    t.chasers.unset(self.id);
    if (near) {
        ai.pause(p, d, .hunt, 0);
        self.facePoint(t.x, t.z);
        t.closer(d);
        return true;
    }
    if (chasing) p.timer = elapsed;
    p.think = tm.sub(p.think, dt);
    if (ai.state(d) == .hunt and d.skip < 0 and d.target < 0 and !p.route.empty() and (p.goal == goal or p.think > 0)) {
        t.closer(d);
        return true;
    }
    if (p.think > 0 and p.goal == goal) return false;
    p.think = 0.4;
    if (!try self.routeTo(goal, .hunt)) return false;
    p.timer = elapsed;
    hunting.forget(d);
    if (!prior) self.turn.stats.hunts += 1;
    t.closer(d);
    return true;
}

/// The most of full health one bite takes from the owner, or from the
/// animal the player steers in the water, so that the first from a big carnivore
/// still leaves a moment to get away.
const worst = 0.7;

/// Whether a carnivore's snap is at the traveler: it has no animal of its
/// own and is not defending itself. `pursuit` can be a loose one's guest, so
/// this reads what it is doing.
pub fn after(t: *const Traveler, d: *const an.Dino) bool {
    return t.active and d.has(sp.CARNIVORE) and d.target < 0 and d.skip < 0 and
        ai.state(d) != .defend and ai.state(d) != .fight;
}

pub fn contact(s: *Sim) void {
    const b = &s.population.?.herd;
    const t = &b.ecology.traveler;
    if (!t.active) return;
    if (s.isReserve() and t.stock == null and t.runner_for == null) {
        const l = &s.survival.life;
        if (t.hunter != 0) {
            l.hunter = t.hunter;
            l.hunted = s.time.tick;
        } else if (s.time.tick -| l.hunted > 2 * clock.HZ) l.hunter = 0;
    }
    for (b.kernel.d_live, 0..) |live_row, i| {
        if (live_row == 0) continue;
        const d = b.kernel.dinoRow(i);
        const p = &b.plans[i];
        const strike = t.strikes.isSet(i);
        if (strike) t.strikes.unset(i);
        const closed = t.bites.isSet(i);
        if (closed) t.bites.unset(i);
        if ((t.fire != null and d.hunger < 0.9) or !d.has(sp.CARNIVORE) or
            (!strike and (ai.state(d) == .ambush or t.gap(d) > 12 or !inReach(d, p, t, closed))) or
            !interested(d, p, t, b.kernel.env.dark)) continue;
        if (t.stock) |row| {
            const prey = b.kernel.stockRow(row);
            if (prey.has(an.SF.SF_DEAD | an.SF.SF_GONE)) return;
            if (p.wild.pursuit < 0) continue;
            if (!closed) {
                _ = bite.snap(b, i, t.x, t.z);
                continue;
            }
            const target = hunting.Target{ .kind = .alive, .row = row, .cell = t.cell, .x = t.x, .z = t.z, .fleeing = false };
            const hp = b.stock.kinds[@intFromFloat(prey.kind)].hp * (0.4 + 0.6 * prey.growth);
            const whole = bite.force(d, p);
            if (target.bite(b, d, p, bite.seconds(p.wild.kind) * @min(1, worst * hp / whole))) {
                b.ecology.kills += 1;
                p.wild.kills +|= 1;
                d.hunt_rest = 5;
                return;
            }
            continue;
        }
        if (t.runner_for != null) {
            t.taken = true;
            d.hunt_rest = 5;
            return;
        }
        if (!strike and !closed) {
            _ = bite.snap(b, i, t.x, t.z);
            continue;
        }
        const share = if (strike) p.attack * (0.4 + 0.6 * d.growth) * 2.5 / 60 else @min(worst, bite.force(d, p) / 60);
        @import("../survival/survival_health.zig").bite(s, i, share);
        if (s.owner.dead) {
            d.hunger = @max(0, d.hunger - 0.25);
            d.hunt_rest = 5;
            break;
        }
    }
}

test "field parity a 1.5 m/s approach measures the first sight or scent in every posture" {
    const check = std.testing;
    const field = @import("../survival/field_test.zig");
    const bytes = try field.island();
    defer check.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    const h = try @import("hatch.zig").founder(&s.population.?, s.catalog.?.data(), .{ .species = "allosaurus", .x = 64, .z = 11 }, true);
    const b = &s.population.?.herd;
    const d = b.kernel.dinoRow(h.index);
    const plan = &b.plans[h.index];
    const p = &s.owner;
    p.x = 129;
    p.z = 129;
    // Field.gd uses synthetic rays entirely above or below the terrain so
    // that the trial never depends on a particular hill or stand of trees.
    const approaches = [_][2]f64{ .{ -1, 0 }, .{ 0, 1 }, .{ 0.8, 0.6 }, .{ 1, 0 } };
    // Three stationary postures, then a sprint in sunlight, darkness
    // and torchlight. The same animal approaches from the same direction.
    const expected = [2][4][6]u32{
        .{
            .{ 118, 290, 386, 0, 91, 0 },
            .{ 118, 290, 386, 0, 91, 0 },
            .{ 118, 271, 271, 0, 91, 0 },
            .{ 118, 118, 118, 0, 91, 0 },
        },
        .{
            .{ 386, 437, 466, 311, 378, 255 },
            .{ 386, 437, 466, 311, 378, 255 },
            .{ 271, 271, 271, 271, 271, 255 },
            .{ 118, 118, 118, 118, 118, 118 },
        },
    };
    for ([_]f64{ 300, -300 }, expected) |level, first| {
        p.y = level;
        d.y = level;
        d.z = p.z;
        for (approaches, first) |direction, samples| {
            for ([_]@TypeOf(p.stance){ .stand, .crouch, .prone, .stand, .stand, .stand }, samples, 0..) |stance, tick, i| {
                p.stance = stance;
                p.running = i >= 3;
                p.speed = if (p.running) 6 else 0;
                b.kernel.env.dark = i >= 4;
                s.survival.life.torch = i == 5;
                prepare(&s);
                const traveler = &b.ecology.traveler;
                traveler.breeze = .{ .x = direction[0], .z = direction[1], .strength = 1 };
                try check.expect(traveler.active);
                const observed = for (0..501) |frame| {
                    // Feed the same coordinates as 0.3.1's Vector3, including
                    // its rounding at the 18.9 m sprint threshold.
                    d.x = @as(f32, @floatCast(179 - 0.1 * f(frame)));
                    if (traveler.notices(d, plan, 45)) break frame;
                } else return error.NoContact;
                errdefer std.debug.print("Level {d} direction {any} stance {s} first tick {d}\n", .{ level, direction, @tagName(stance), observed });
                try check.expectEqual(tick, observed);
            }
        }
    }
}

test {
    _ = @import("owner_chase_test.zig");
}
