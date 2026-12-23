//! How each hunter closes on its prey: from downwind, behind hills and
//! trees, frozen while the prey looks its way, or by its species' own
//! variation on that (`Style`). The rush, the chase and the kill stay in
//! hunting.zig.
const std = @import("std");
const park = @import("park");
const behavior = @import("behavior.zig");
const Routine = behavior.Routine;
const hunting = @import("hunting.zig");
const SpeciesId = @import("ecology.zig").SpeciesId;
const Batch = @import("dinos.zig").DinoBatch;
const Plan = @import("dinos.zig").Plan;
const herd = @import("herd.zig");
const water = @import("../wildlife/wild_water.zig");
const land = @import("../../world/land.zig");
const an = park.animals;
const sp = park.spatial;
const senses = park.senses;
const rest = @import("rest.zig");
const lurker = @import("../wildlife/lurker.zig");
const chase = @import("chase.zig");
const lessons = @import("lessons.zig");

/// How one species gets close to its prey. Every hunter runs the same
/// stalk with figures of its own. The defaults are a hunter with no way of
/// its own: it walks up and runs in when it is seen.
pub const Style = struct {
    /// It picks its way from post to post, and lets prey go that spots it
    /// from too far off.
    posts: bool = true,
    /// Seconds it stalks before it rushes from wherever it is.
    patience_s: f64 = 45,
    /// It runs in from this near, and its own reach.
    rush_m: f64 = 10,
    /// Inside this distance it goes straight for the prey.
    straight_m: f64 = 19,
    /// Watched from nearer than this it charges.
    charge_m: f64 = 20,
    /// Watched from nearer than this it freezes, or drifts aside.
    freeze_m: f64 = 45,
    /// Spotted farther off than this it lets the prey go.
    lost_m: f64 = 30,
    /// The share of an ordinary creeping hunter that shows.
    seen: f64 = 1,
    /// How low it carries itself (0 upright, 1 right down).
    low: f64 = 0.35,
    /// What trees are worth on the way, less than 0 to keep out of them.
    cover: f64 = 0.4,
    /// What being near water is worth on the way.
    shore: f64 = 0,
    /// It never freezes. Watched, it strolls past instead of coming on.
    strolls: bool = false,
    /// It smells prey and carrion upwind from this far, and trails prey it
    /// has wounded.
    nose_m: f64 = 0,
    /// Each of a pack comes from a side of its own and waits for the rest.
    pack: bool = false,
};

pub fn of(kind: SpeciesId) Style {
    return switch (kind) {
        // An ambusher: low, slow and patient, among trees.
        .allosaurus => .{ .patience_s = 100, .seen = 0.8, .low = 1 },
        // Too big to hide for long. It finds prey by its nose, comes from
        // downwind behind trees and covers the last stretch at a sprint.
        .tyrannosaurus => .{ .patience_s = 120, .rush_m = 18, .straight_m = 24, .charge_m = 30, .freeze_m = 60, .lost_m = 34, .low = 0.5, .cover = 0.9, .nose_m = 140 },
        // Small and quick. The pack spreads round the prey first.
        .deinonychus => .{ .patience_s = 80, .rush_m = 9, .straight_m = 10, .charge_m = 15, .freeze_m = 30, .lost_m = 40, .seen = 0.6, .low = 0.8, .pack = true },
        // Along the water's edge, with little to hide it on land.
        .spinosaurus => .{ .patience_s = 90, .rush_m = 14, .charge_m = 26, .lost_m = 30, .seen = 0.9, .low = 0.6, .cover = 0.2, .shore = 0.9 },
        // Walks the open upright like a stork, and picks up what is small.
        .quetzalcoatlus => .{ .patience_s = 70, .rush_m = 9, .straight_m = 14, .charge_m = 14, .freeze_m = 32, .lost_m = 26, .seen = 0.65, .low = 0, .cover = -0.6, .strolls = true },
        else => .{ .posts = false },
    };
}

/// Whether a played animal stalks now: its player told it to, its kind does,
/// and it is on its feet with nothing else to do (Matt, 2026-12-22). A
/// sprint ends the stalk (`played_animal.steer`).
pub fn prowls(b: *const Batch, i: usize) bool {
    const d = b.kernel.dinoRow(i);
    const w = &b.plans[i].wild;
    const flags: u32 = @intFromFloat(d.dflags);
    if (flags & an.DF.DF_CONTROLLED == 0 or flags & an.DF.DF_SPRINT != 0) return false;
    return b.ecology.crouched and of(w.kind).posts and w.manual.action == .none and !w.airborne and !lurker.swims(d);
}

/// Seconds before a hunter that let its prey go looks for prey again.
pub const regroup_s = 15.0;
/// Below this health, whoever wounded it, prey is trailed by its blood
/// while the wound is fresh.
const bleeding = 0.75;
/// Seconds it walks on the trail before it tries another rush.
const breather_s = 20.0;

/// Prey it does not give up on.
pub fn scented(prey: hunting.Target, p: *const Plan) bool {
    return of(p.wild.kind).nose_m > 0 and prey.living() and prey.bleeds and prey.health < bleeding;
}

/// It follows this prey at a walk instead of running after it: wounded,
/// and too far ahead to catch now, or the hunter is still out of breath.
pub fn trails(prey: hunting.Target, d: *const an.Dino, p: *const Plan) bool {
    return scented(prey, p) and (prey.distance(d) > of(p.wild.kind).lost_m or d.hunt_rest > 0);
}

/// Whether it is still out of breath from its last run at this prey.
pub fn spent(prey: hunting.Target, d: *const an.Dino, p: *const Plan) bool {
    return d.hunt_rest > 0 and scented(prey, p);
}

/// Back to following it, after a chase that did not catch it.
pub fn trail(d: *an.Dino, p: *Plan) void {
    d.flags = @floatFromInt(@as(u32, @intFromFloat(d.flags)) | sp.STALKING);
    d.hunt_rest = breather_s;
    p.timer = 0;
}

/// Meters from which a shore hunter takes prey on, and cells from the
/// water that prey can be.
const shore_reach_m = 45.0;
const shore_cells = 12;

/// Whether this prey is where a hunter of its kind hunts. A shore hunter
/// leaves animals far from the water alone until it is starving.
pub fn fromHere(d: *const an.Dino, way: Style, prey: hunting.Target, gap: f64) bool {
    if (way.shore == 0 or d.hunger >= 0.75) return true;
    return gap <= shore_reach_m and byShore(prey);
}

/// Whether prey is near enough to water for a shore hunter.
pub fn byShore(prey: hunting.Target) bool {
    const m = an.Ground.now().m;
    const at = m.cellOf(prey.x, prey.z);
    return land.waterWithin(m, at.x, at.z, shore_cells, true) < shore_cells;
}

/// A shore hunter with nothing in reach stands at a drinking place that
/// others use, still enough that they do not take fright, and lets them
/// come. True when it does.
pub fn keepWatch(self: *Routine) !bool {
    const d = self.d;
    const b = self.turn.batch;
    if (of(self.plan.wild.kind).shore == 0 or !b.kernel.env.reserve or d.growth < 0.5 or d.hunger >= 0.75 or
        d.hunt_rest > 0 or behavior.state(d) != .idle or self.rng.float() < 0.4) return false;
    const m = self.g.m;
    const here = m.cellOf(d.x, d.z);
    if (self.g.byWater(@intCast(here.x), @intCast(here.z), true) and company(self, d.x, d.z) > 0) {
        behavior.pause(self.plan, d, .watch, self.rng.range(12, 25));
        return true;
    }
    const info = m.regionInfo(self.region) orelse return false;
    if (info.fresh.len == 0) return false;
    var best: ?i32 = null;
    var top: f64 = 0;
    for (0..12) |_| {
        const cell = info.fresh[@intCast(self.rng.below(info.fresh.len))];
        const c = self.center(cell);
        const far = an.hyp(c.x - d.x, c.z - d.z);
        if (far > 120 or self.refuses(cell)) continue;
        const score = company(self, c.x, c.z) - far / 40;
        if (score <= top) continue;
        top = score;
        best = cell;
    }
    return try self.routeTo(best orelse return false, .patrol);
}

/// How many plant eaters are near a place.
fn company(self: *const Routine, x: f64, z: f64) f64 {
    var count: f64 = 0;
    var near = self.turn.batch.kernel.index.near(x, z, shore_reach_m);
    while (near.next()) |e| {
        if (e.flags & (sp.DEAD | sp.CARRIED | sp.GONE) != 0 or (e.kind() == sp.DINO and e.flags & sp.CARNIVORE != 0)) continue;
        if (an.hyp(e.x - x, e.z - z) < shore_reach_m) count += 1;
    }
    return count;
}

/// This stalk is over too far from the prey for a rush to be worth it.
pub fn hopeless(self: *const Routine, prey: hunting.Target, dt: f64) bool {
    const way = of(self.plan.wild.kind);
    if (!self.d.has(sp.STALKING) or !way.posts or prey.distance(self.d) <= way.lost_m) return false;
    if (waits(self.turn.batch, self.d, prey)) return false;
    return self.plan.timer + dt >= way.patience_s or (prey.fleeing and !trails(prey, self.d, self.plan));
}

/// Whether the wind brings the smell of an animal at (x, z) to a hunter
/// `gap` m away.
pub fn smells(b: *const Batch, d: *const an.Dino, p: *const Plan, x: f64, z: f64, gap: f64) bool {
    const nose = of(p.wild.kind).nose_m;
    return nose > gap and senses.scentRange(b.kernel.env.wind, d.x - x, d.z - z, @max(0.1, gap), nose) >= gap;
}

/// A stalker that stands still shows at this share of its creeping distance.
const still_seen = 0.6;

/// The share of the sight radius at which a hunter's bearing shows: all of
/// it running, less creeping, and less again low, still or among trees.
pub fn shows(b: *const Batch, i: usize) f64 {
    const d = b.kernel.dinoRow(i);
    if (!d.has(sp.STALKING)) return 1;
    var seen: f64 = b.kernel.tune.Dinosaur_STALK_SEEN * of(b.plans[i].wild.kind).seen;
    if (d.speed < 0.05) seen *= still_seen;
    const m = an.Ground.now().m;
    const c = m.cellOf(d.x, d.z);
    if (m.treeFraction(c.x, c.z, 1) > 0.3) seen *= 0.75;
    return seen;
}

const Prey = struct { heading: f64, eye: f64, watching: bool };

/// A lifted head turned its way, with nothing between.
fn seenBy(self: *const Routine, x: f64, z: f64, eye: Prey) bool {
    const d = self.d;
    return eye.watching and senses.facing(eye.heading, d.x - x, d.z - z) == 1 and
        self.g.m.sight(senses.point(x, eye.eye, z), senses.point(d.x, d.y + d.girth, d.z)) > 0.3;
}

/// The prey or one of its herd is looking this way.
fn watched(self: *const Routine, prey: hunting.Target, eye: Prey) bool {
    const far = of(self.plan.wild.kind).freeze_m;
    if (prey.distance(self.d) < far and seenBy(self, prey.x, prey.z, eye)) return true;
    if (prey.kind != .quarry) return false;
    const b = self.turn.batch;
    const species = b.plans[prey.row].wild.species;
    var near = b.kernel.index.near(self.d.x, self.d.z, far);
    while (near.next()) |entry| {
        if (entry.kind() != sp.DINO or entry.row() == prey.row or entry.flags & (sp.DEAD | sp.CARRIED | sp.CARNIVORE) != 0) continue;
        if (b.plans[entry.row()].wild.species != species) continue;
        const q = b.kernel.dinoRow(entry.row());
        if (q.state != an.DS.DS_WATCH or an.hyp(q.x - self.d.x, q.z - self.d.z) >= far) continue;
        if (seenBy(self, q.x, q.z, .{ .heading = herd.eyes(b, entry.row()), .eye = q.y + water.head(&b.plans[entry.row()], q), .watching = true })) return true;
    }
    return false;
}

fn look(self: *const Routine, prey: hunting.Target) Prey {
    const b = self.turn.batch;
    if (prey.kind == .quarry) {
        const q = b.kernel.dinoRow(prey.row);
        return .{ .heading = herd.eyes(b, prey.row), .eye = q.y + water.head(&b.plans[prey.row], q), .watching = q.state == an.DS.DS_WATCH };
    }
    const a = b.kernel.stockRow(prey.row);
    return .{ .heading = a.heading, .eye = a.y + 0.8, .watching = a.state == an.ST.ST_WATCH };
}

/// One step of the approach. False leaves the ordinary route to the prey.
pub fn approach(self: *Routine, prey: hunting.Target, thinking: bool) !bool {
    const d = self.d;
    const p = self.plan;
    const way = of(p.wild.kind);
    if (!way.posts) return false;
    const gap = prey.distance(d);
    // The others drive the prey this way.
    if (way.pack and waits(self.turn.batch, d, prey)) return stand(p);
    // On the trail of wounded prey it walks after it.
    if (prey.fleeing) return false;
    const eye = look(self, prey);
    const found = watched(self, prey, eye);
    if (found) {
        if (spent(prey, d, p)) return stand(p);
        // Found out this near, it goes at once.
        if (gap < way.charge_m) {
            prey.spring(self.turn.batch, d, p);
            return false;
        }
    }
    const pack = if (way.pack) mates(self, prey) else null;
    var round: f64 = 0;
    var aside: Aside = if (found) .past else .no;
    if (pack) |part| if (part.of_crew) {
        // The prey may well watch the driver. That keeps its eyes off the
        // others, who go round to where it will run.
        round = part.turn;
        if (part.lies) {
            if (found or gap < net_m) {
                if (@abs(round) < pack_slack) return stand(p);
                aside = .round;
            }
        } else if (part.placed and gap < net_m) {
            prey.spring(self.turn.batch, d, p);
            return false;
        }
    };
    if (found and !way.strolls and aside != .round) return stand(p);
    if (pack) |part| if (!part.lies) {
        round = part.turn;
        if (gap < pack_m) {
            if (part.placed) {
                prey.spring(self.turn.batch, d, p);
                return false;
            }
            if (@abs(round) < pack_slack) return stand(p);
            aside = .round;
        }
    };
    if (gap < way.straight_m and aside == .no) return false;
    if (!p.route.empty()) {
        if (!thinking) return true;
        // Keep to a chosen post while it still leads closer, or round.
        if (p.goal >= 0) {
            const at = self.center(p.goal);
            const left = an.hyp(at.x - prey.x, at.z - prey.z);
            if (p.goal != prey.cell and left > 8 and (if (aside == .no) left < gap else left > gap - aside_m)) return true;
        }
    }
    if (self.turn.searches == 0) return true;
    const goal = post(self, prey, eye, gap, round, aside, if (pack != null and pack.?.lies) lair_m else 14) orelse return aside != .no and stand(p);
    const elapsed = p.timer;
    if (!try self.routeTo(goal, .hunt)) return false;
    p.timer = elapsed;
    return true;
}

/// It keeps its distance: past prey that watches it, or round to its own
/// side of the prey.
const Aside = enum { no, past, round };
/// Meters nearer that a post on the way past can be.
const aside_m = 1.5;

fn stand(p: *Plan) bool {
    p.route.clear();
    p.goal = -1;
    return true;
}

/// A pack holds this near its prey until the rest are in place.
const pack_m = 25.0;
/// Radians between neighbors as a pack spreads round its prey.
const pack_spread = 1.2;
/// This near its own place is near enough.
const pack_slack = 0.6;
/// It waits this long at most.
const pack_wait_s = 30.0;

const Pack = struct {
    /// Everyone still on the way is close enough, or has taken too long.
    placed: bool,
    /// How far round this one goes from the side it is on.
    turn: f64,
    /// It lies in wait while others start the prey.
    lies: bool = false,
    /// Three or more share out the work.
    of_crew: bool = false,
};

/// This many hunters share out the work: the first of them drives the prey,
/// or the first two of a big pack, and the rest lie in wait where it will
/// run. Two only come from both sides.
const crew = 3;
const big_crew = 5;
const most = 16;
/// Radians between those that lie in wait.
const net_spread = 0.7;
/// They come no nearer than this before the drive, and it starts from here.
const net_m = 34.0;
const lair_m = 28.0;
/// The way round to the far side is long, so they wait longer for each other.
const crew_wait_s = 60.0;
/// They stay down until the prey is this near, or this many seconds away.
const pounce_m = 11.0;
const pounce_s = 1.5;
/// Prey that will pass farther off than this is not coming to them.
const wide_m = 16.0;
/// Prey that stands its ground they rush once a driver is this near it, and
/// prey that is cornered once a driver has its teeth in it.
const faced_m = 9.0;

/// Whether `d`, on the stalk, lies low because its pack is driving the prey
/// toward it. This follows from where they all are, so a pack that loses one
/// of them just goes on with those that are left.
pub fn waits(b: *const Batch, d: *const an.Dino, prey: hunting.Target) bool {
    if (!d.has(sp.STALKING) or !prey.living()) return false;
    var count: usize = 0;
    var here = false;
    var driver: ?usize = null;
    var nearest = std.math.inf(f64);
    var near = b.kernel.index.near(prey.x, prey.z, 60);
    while (near.next()) |e| {
        if (e.kind() != sp.DINO) continue;
        const o = b.kernel.dinoRow(e.row());
        if (o.has(sp.DEAD | sp.CARRIED | sp.GONE) or o.state != an.DS.DS_HUNT or o.target != d.target or o.skip != d.skip) continue;
        if (o == d) {
            if (!of(b.plans[e.row()].wild.kind).pack) return false;
            here = true;
        }
        count += 1;
        if (o.has(sp.STALKING) or prey.distance(o) >= nearest) continue;
        nearest = prey.distance(o);
        driver = e.row();
    }
    const lead = b.kernel.dinoRow(driver orelse return false);
    const gap = prey.distance(d);
    if (!here or count < crew or gap < pounce_m) return false;
    const to = chase.motion(b, prey);
    const bolting = if (prey.kind == .quarry) b.kernel.dinoRow(prey.row).state == an.DS.DS_FLEE else prey.fleeing;
    // It has not got going yet. Those on the far side of it from the driver stay.
    if (to.speed < setting_off) {
        const past = park.map.wrapPi(std.math.atan2(d.x - prey.x, d.z - prey.z) - std.math.atan2(prey.x - lead.x, prey.z - lead.z));
        return @abs(past) < 1.6 and (bolting or nearest > faced_m) and
            !@import("bite.zig").inReach(b, lead, &b.plans[driver.?], prey.row, prey.kind == .alive);
    }
    const dx = d.x - prey.x;
    const dz = d.z - prey.z;
    const time = (dx * to.x + dz * to.z) / (to.speed * to.speed);
    return time > pounce_s and an.hyp(dx - to.x * time, dz - to.z * time) < wide_m;
}
/// Slower than this, prey is still turning to run, in m/s.
const setting_off = 2.5;

/// Everyone's part in a pack of three or more, the same whoever works it out.
fn parts(self: *const Routine, prey: hunting.Target) ?Pack {
    const b = self.turn.batch;
    var rows: [most]usize = undefined;
    rows[0] = self.id;
    var n: usize = 1;
    var near = b.kernel.index.near(prey.x, prey.z, 60);
    while (near.next()) |e| {
        if (n == most) break;
        if (e.kind() != sp.DINO or e.row() == self.id or !stalksWith(self, e.row()) or prey.distance(b.kernel.dinoRow(e.row())) > 60) continue;
        rows[n] = e.row();
        n += 1;
    }
    if (n < crew) return null;
    std.mem.sort(usize, rows[0..n], b, struct {
        fn older(batch: *const Batch, i: usize, j: usize) bool {
            return batch.kernel.dinoRow(i).number < batch.kernel.dinoRow(j).number;
        }
    }.older);
    const drivers: usize = if (n >= big_crew) 2 else 1;
    const lead = b.kernel.dinoRow(rows[0]);
    const from = std.math.atan2(lead.x - prey.x, lead.z - prey.z);
    const out = if (prey.kind == .quarry) herd.bolts(self.turn, prey.row, self.region, lead.x, lead.z) else from + std.math.pi;
    var pack = Pack{ .placed = true, .turn = 0, .of_crew = true };
    for (rows[0..n], 0..) |row, i| {
        const d = b.kernel.dinoRow(row);
        const lies = i >= drivers;
        const part: f64 = if (lies)
            out + (@as(f64, @floatFromInt(i - drivers)) - @as(f64, @floatFromInt(n - drivers - 1)) / 2) * net_spread
        else if (i == 0) from else from + pack_slack;
        const turn = park.map.wrapPi(part - std.math.atan2(d.x - prey.x, d.z - prey.z));
        if (prey.distance(d) > net_m or @abs(turn) >= pack_slack) pack.placed = false;
        if (row != self.id) continue;
        pack.turn = std.math.clamp(turn, -1.4, 1.4);
        pack.lies = lies;
    }
    if (self.plan.timer > crew_wait_s) pack.placed = true;
    return pack;
}

/// Fed this well, a pack mate does not come along. An exhibit has a feeder,
/// so there it takes the hunger at which it would look for food itself.
const pack_appetite = 0.15;
const exhibit_appetite = 0.5;

/// One of a pack has picked its prey. Its band comes along.
pub fn muster(self: *Routine, prey: hunting.Target) !void {
    const w = &self.plan.wild;
    if (!of(w.kind).pack) return;
    const b = self.turn.batch;
    const k = b.kernel;
    const appetite: f64 = if (k.env.reserve) pack_appetite else exhibit_appetite;
    const brood = @import("brood.zig");
    var near = k.index.near(self.d.x, self.d.z, 60);
    while (near.next()) |e| {
        if (self.turn.searches == 0) return;
        const i = e.row();
        if (e.kind() != sp.DINO or i == self.id or e.flags & (sp.DEAD | sp.CARRIED | sp.GONE | sp.ASLEEP) != 0) continue;
        const other = &b.plans[i];
        const d = k.dinoRow(i);
        if (other.wild.species != w.species or other.wild.band != w.band or d.growth < 0.5 or d.hunger < appetite or
            d.thirst > 0.75 or d.health < 0.5 or (prey.kind == .quarry and lessons.shuns(b, d, prey.row)) or d.hunt_rest > regroup_s or
            other.wild.airborne or other.wild.manual.action != .none or other.impact.fall != .none or k.dino_region.items[i] != self.region or
            @as(u32, @intFromFloat(d.dflags)) & an.DF.DF_CONTROLLED != 0 or rest.isWinded(d)) continue;
        switch (behavior.state(d)) {
            .idle, .wander, .patrol, .watch, .investigate, .follow, .to_rest => {},
            else => continue,
        }
        var mate = Routine.init(self.turn, i, self.region, park.world.get().tick);
        // A parent sees to an unguarded nest first, or stays at it.
        if (try brood.tend(&mate) or brood.needed(&mate)) continue;
        if (!try mate.routeTo(prey.cell, .hunt)) continue;
        prey.choose(d, other);
        // A rush already under way is joined at a run.
        if (!self.d.has(sp.STALKING)) prey.spring(b, d, other);
        d.lease = 0;
        d.hunt_rest = 0;
        self.turn.stats.hunts += 1;
    }
}

/// The others stalking the same prey, if any.
fn mates(self: *const Routine, prey: hunting.Target) ?Pack {
    if (parts(self, prey)) |pack| return pack;
    const d = self.d;
    const b = self.turn.batch;
    var pack = Pack{ .placed = true, .turn = 0 };
    var count: usize = 0;
    var near = b.kernel.index.near(prey.x, prey.z, 60);
    while (near.next()) |e| {
        if (e.kind() != sp.DINO or e.row() == self.id or !stalksWith(self, e.row())) continue;
        const other = b.kernel.dinoRow(e.row());
        const gap = prey.distance(other);
        if (gap > 60) continue;
        count += 1;
        if (gap > pack_m + 3) pack.placed = false;
        // Away from each neighbor on the ring, less from one farther round.
        const off = park.map.wrapPi(std.math.atan2(d.x - prey.x, d.z - prey.z) - std.math.atan2(other.x - prey.x, other.z - prey.z));
        const side: f64 = if (@abs(off) > 0.05) std.math.sign(off) else if (d.number > other.number) 1 else -1;
        pack.turn += side * @max(0, pack_spread - @abs(off));
    }
    if (count == 0) return null;
    if (@abs(pack.turn) >= pack_slack) pack.placed = false;
    if (self.plan.timer > pack_wait_s) pack.placed = true;
    pack.turn = std.math.clamp(pack.turn, -1.4, 1.4);
    return pack;
}

/// The whole pack goes for the nearer animal, so it still goes in together.
/// True when one of them is already near enough to run in.
fn turnPack(self: *Routine, prey: hunting.Target, other: hunting.Target) bool {
    const b = self.turn.batch;
    var off = false;
    var near = b.kernel.index.near(prey.x, prey.z, 60);
    while (near.next()) |e| {
        if (e.kind() != sp.DINO or e.row() == self.id) continue;
        if (!stalksWith(self, e.row())) continue;
        const d = b.kernel.dinoRow(e.row());
        const p = &b.plans[e.row()];
        other.choose(d, p);
        if (d.has(sp.STALKING)) continue;
        other.spring(b, d, p);
        off = true;
    }
    return off;
}

/// The hungriest picks for the whole pack, so it does not switch to and fro.
fn leads(self: *const Routine, prey: hunting.Target) bool {
    const b = self.turn.batch;
    var near = b.kernel.index.near(prey.x, prey.z, 60);
    while (near.next()) |e| {
        if (e.kind() != sp.DINO or e.row() == self.id or !stalksWith(self, e.row())) continue;
        const o = b.kernel.dinoRow(e.row());
        if (o.hunger > self.d.hunger or (o.hunger == self.d.hunger and o.number < self.d.number)) return false;
    }
    return true;
}

/// Whether hunter `i` is one of its kind on the same stalk.
fn stalksWith(self: *const Routine, i: usize) bool {
    const b = self.turn.batch;
    const d = b.kernel.dinoRow(i);
    return !d.has(sp.DEAD | sp.CARRIED | sp.GONE) and d.state == an.DS.DS_HUNT and d.has(sp.STALKING) and
        d.target == self.d.target and d.skip == self.d.skip and b.plans[i].wild.species == self.plan.wild.species;
}

/// Another member of the herd can stand closer than the one it picked, and
/// would see it first. It goes for that one instead, at once if it already
/// is within reach of a rush.
pub fn nearer(self: *Routine, prey: hunting.Target) hunting.Target {
    const d = self.d;
    const p = self.plan;
    if (!d.has(sp.STALKING) or !of(p.wild.kind).posts or waits(self.turn.batch, d, prey)) return prey;
    const other = hunting.nearest(self.turn.batch, d, p, self.region) orelse return prey;
    if (!other.living() or other.fleeing or (other.kind == prey.kind and other.row == prey.row) or
        other.distance(d) > prey.distance(d) - 4 or scented(prey, p)) return prey;
    var off = false;
    if (of(p.wild.kind).pack) {
        if (!leads(self, prey)) return prey;
        off = turnPack(self, prey, other);
    }
    other.choose(d, p);
    if (off or !d.has(sp.STALKING)) other.spring(self.turn.batch, d, p);
    return other;
}

/// Cells from the water that count as the shore.
const bank_cells = 8;

/// The best place to creep to next, closer to the prey than now: near on
/// foot, out of its scent and sight, and on the ground its kind hunts from.
/// `round` radians from the side it is on, and no nearer the prey than `least`.
fn post(self: *Routine, prey: hunting.Target, eye: Prey, gap: f64, round: f64, aside: Aside, least: f64) ?i32 {
    const d = self.d;
    const m = self.g.m;
    const wind = self.turn.batch.kernel.env.wind;
    const way = of(self.plan.wild.kind);
    const bearing = std.math.atan2(d.x - prey.x, d.z - prey.z) + round;
    const nose = 40.0;
    var best: ?i32 = null;
    var low = std.math.inf(f64);
    for (@as([2]f64, if (aside != .no) .{ 1, 1.1 } else .{ 0.75, 0.5 })) |share| {
        const ring = @max(least, gap * share);
        for ([_]f64{ 0, 0.35, -0.35, 0.7, -0.7, 1.1, -1.1 }) |turn| {
            if (aside == .past and @abs(turn) < 0.3) continue;
            // Most of the way back again is no way round.
            if (aside == .round and @abs(turn) > 0.7 * @abs(round)) continue;
            const x = prey.x + ring * @sin(bearing + turn);
            const z = prey.z + ring * @cos(bearing + turn);
            const at = m.cellOf(x, z);
            if (m.regionOf(at.x, at.z) != self.region) continue;
            const cell: i32 = @intCast(m.index(at.x, at.z));
            if (self.refuses(cell)) continue;
            const c = self.center(cell);
            const dx = prey.x - c.x;
            const dz = prey.z - c.z;
            const left = @max(1, an.hyp(dx, dz));
            const y = m.groundY(c.x, c.z) + d.girth;
            var cost = (an.hyp(c.x - d.x, c.z - d.z) + left) / gap;
            cost += 1.5 * @min(1, senses.scentRange(wind, dx, dz, left, nose) / left);
            cost += m.sight(senses.point(prey.x, eye.eye, prey.z), senses.point(c.x, y, c.z)) * senses.facing(eye.heading, -dx, -dz);
            cost -= way.cover * @min(1, m.treeFraction(at.x, at.z, 1) * 3);
            if (way.shore != 0) cost += way.shore * land.waterWithin(m, at.x, at.z, bank_cells, true) / bank_cells;
            if (round != 0) cost += 0.6 * @abs(turn);
            if (cost < low) {
                low = cost;
                best = cell;
            }
        }
    }
    return best;
}
