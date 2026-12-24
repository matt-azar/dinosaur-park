//! A Deinonychus on the back of its prey (Matt, 2026-12-24: "Make
//! deinonychus mount its prey when the prey is larger than itself. It should
//! ride the prey for several seconds, at which point it jumps off if the
//! prey still has enough energy, stamina, and health to run"). One mechanism
//! for the AI's hunters and a played one, in every mode.
//!
//! It leaps from beside or behind, holds on with its claws and bites where
//! horns, hooves and tail can't reach it. The prey runs and bucks, which
//! tires it. Prey that can still run is let go after a few seconds. Prey
//! that is worn out or badly hurt is held until it dies or recovers.
//!
//! No new figures are saved. The move is `Manual.action == .ride`, the prey
//! is `Dino.skip` as in any hunt, and `Plan.timer` counts from the leap:
//! on the back, `dx` is the place along it (-1 rump, 1 shoulders), `dz` the
//! side and `remaining` when it means to jump. Jumping off (`run`), `dx, dz`
//! is the way it jumps and `remaining` how far.
const std = @import("std");
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const DS = an.DS;
const ai = @import("behavior.zig");
const eco = @import("ecology.zig");
const bite = @import("bite.zig");
const strike = @import("strike.zig");
const damage = @import("dino_damage.zig");
const hunting = @import("hunting.zig");
const rest = @import("rest.zig");
const lurker = @import("../wildlife/lurker.zig");
const Batch = @import("dinos.zig").DinoBatch;

/// Seconds in the air on the way up and down.
pub const leap_s = 0.45;
/// It stays on for this long at least, and at most this much longer.
const least_s = 4.0;
const more_s = 3.0;
/// Prey that is this far off in one step was moved, by an airlift say, and
/// did not run there. Its hunter stays behind.
const torn_m = 3.0;
/// Before it can leap or bite again.
pub const breath_s = 1.2;
/// How far past the reach of its jaws it leaps from, in meters.
const spring_m = 1.5;
/// The highest back it can get onto, in meters: a grown Edmontosaurus's,
/// not a grown Brachiosaurus's.
const highest_m = 4.5;
/// The weight prey carries on its back at most, over its own.
const load_most = 0.6;
/// A back this long has room for two, one behind the other.
const pair_m = 3.0;
/// Stamina a second that bucking costs the prey, and holding on against it
/// the hunter. Prey too worn out to run hardly bucks, so that is free.
const buck = 1.0 / 30.0;
const cling = 1.0 / 12.0;
/// The hunter needs this much stamina left to leap: enough for a ride.
const spring_least = 0.5;
/// Prey hurt below this health can't shake off a hunter by running.
const fit_health = 0.3;

/// Where the feet hold on: the height of the hide over the rump, the middle
/// and the shoulders, how far that is from the line of the spine, and how
/// far the hide leans out there. Model meters and radians, measured on the
/// standing models.
const Seat = struct { side: f64, y: [3]f64, lean: f64 };
fn seat(kind: eco.SpeciesId) Seat {
    return switch (kind) {
        .edmontosaurus => .{ .side = 0.15, .y = .{ 3.60, 3.68, 3.74 }, .lean = 0.15 },
        .thescelosaurus => .{ .side = 0.05, .y = .{ 1.70, 1.76, 1.77 }, .lean = 0.05 },
        .deinosuchus => .{ .side = 0.10, .y = .{ 2.25, 2.30, 2.26 }, .lean = 0 },
        // Beside the plates, on the flank.
        .stegosaurus => .{ .side = 0.60, .y = .{ 2.30, 2.40, 2.30 }, .lean = 0.8 },
        .allosaurus => .{ .side = 0.15, .y = .{ 3.14, 3.23, 3.31 }, .lean = 0.15 },
        .ankylosaurus => .{ .side = 0.15, .y = .{ 2.25, 2.43, 2.46 }, .lean = 0.10 },
        .triceratops => .{ .side = 0.15, .y = .{ 3.10, 3.28, 3.27 }, .lean = 0.15 },
        .quetzalcoatlus => .{ .side = 0.10, .y = .{ 2.45, 2.55, 2.70 }, .lean = 0.10 },
        .brachiosaurus => .{ .side = 0.20, .y = .{ 5.35, 5.80, 6.80 }, .lean = 0.15 },
        // Beside the sail.
        .spinosaurus => .{ .side = 0.75, .y = .{ 4.20, 4.21, 4.11 }, .lean = 0.5 },
        .tyrannosaurus => .{ .side = 0.15, .y = .{ 3.25, 3.40, 3.50 }, .lean = 0.15 },
        else => .{ .side = 0.05, .y = .{ 2.40, 2.55, 2.60 }, .lean = 0.05 },
    };
}

fn size(b: *const Batch, i: usize) f64 {
    const g = &b.plans[i].growth;
    return g.scale * g.build * (0.4 + 0.6 * b.kernel.dinoRow(i).growth);
}

const Place = struct { x: f64, y: f64, z: f64 };
/// The spot on the animal's back: `along` from -1 to 1, and which side.
fn perch(b: *const Batch, prey: usize, along: f64, side: f64) Place {
    const f = b.kernel.dinoRow(prey);
    const s = seat(b.plans[prey].wild.kind);
    const k = size(b, prey);
    const ahead = 0.5 * along * (if (along > 0) f.trunk_front else f.trunk_back);
    const out = side * s.side * k;
    const y = if (along > 0) std.math.lerp(s.y[1], s.y[2], along) else std.math.lerp(s.y[1], s.y[0], -along);
    const fx = @sin(f.heading);
    const fz = @cos(f.heading);
    return .{ .x = f.x + ahead * fx + out * fz, .y = f.y + y * k, .z = f.z + ahead * fz - out * fx };
}

/// The animal this one rides, null if it rides none or is jumping off.
pub fn mount(b: *const Batch, i: usize) ?usize {
    const m = &b.plans[i].wild.manual;
    if (m.action != .ride or m.run) return null;
    return carrier(b, i);
}
fn carrier(b: *const Batch, i: usize) ?usize {
    const skip = b.kernel.dinoRow(i).skip;
    if (skip < 0) return null;
    const prey: usize = @intFromFloat(skip);
    return if (prey != i and b.kernel.dinoAt(@intCast(prey)) != null) prey else null;
}
pub fn on(b: *const Batch, rider: usize, prey: usize) bool {
    return mount(b, rider) == prey;
}

/// How far it is up from the ground: 0 there, 1 on the back. And how the
/// back under it pitches and leans out, for the drawing.
pub const Stance = struct { up: f64, pitch: f64, lean: f64 };
pub fn stance(b: *const Batch, i: usize) ?Stance {
    const p = &b.plans[i];
    const m = &p.wild.manual;
    if (m.action != .ride) return null;
    const t = std.math.clamp(p.timer / leap_s, 0, 1);
    const prey = mount(b, i) orelse return .{ .up = 1 - t, .pitch = 0, .lean = 0 };
    const s = seat(b.plans[prey].wild.kind);
    const f = b.kernel.dinoRow(prey);
    const run = 0.5 * (if (m.dx > 0) f.trunk_front else f.trunk_back);
    const rise = (if (m.dx > 0) s.y[2] - s.y[1] else s.y[1] - s.y[0]) * size(b, prey);
    return .{ .up = t, .pitch = if (run > 0.1) std.math.atan(rise / run) else 0, .lean = m.dz * s.lean };
}

/// Marks riders and those that carry them, so walkers don't make room for
/// one overhead and prey knows it is ridden.
pub fn mark(b: *Batch) void {
    const mounts = b.kernel.dino_mount.items[0..b.kernel.d_live.len];
    @memset(mounts, .none);
    for (b.kernel.d_live, 0..) |live, i| {
        if (live == 0 or b.plans[i].wild.manual.action != .ride) continue;
        mounts[i] = .rider;
        if (mount(b, i)) |prey| mounts[prey] = .ridden;
    }
}

/// The hunter on its back, the one that has been there longest.
fn riderOf(b: *const Batch, prey: usize) ?usize {
    var best: ?usize = null;
    for (b.kernel.d_live, 0..) |live, i| {
        if (live == 0 or !on(b, i, prey)) continue;
        if (best == null or b.plans[i].timer > b.plans[best.?].timer) best = i;
    }
    return best;
}

/// Whether prey has the health, the rest and the stamina to run.
pub fn canRun(b: *const Batch, prey: usize) bool {
    const f = b.kernel.dinoRow(prey);
    return f.health >= fit_health and !rest.isWinded(f) and !rest.isBlown(f) and f.state != DS.DS_SLEEP;
}

/// Whether this hunter could ride that animal at all.
pub fn fits(b: *const Batch, i: usize, prey: usize) bool {
    const d = b.kernel.dinoRow(i);
    const f = b.kernel.dinoRow(prey);
    const p = &b.plans[i];
    const q = &b.plans[prey];
    if (!p.wild.kind.profile().rides or d.growth < 0.5 or p.wild.airborne or lurker.inWater(d)) return false;
    if (f.has(sp.DEAD | sp.CARRIED | sp.GONE) or q.wild.airborne or lurker.inWater(f) or
        q.wild.manual.action == .held or q.wild.manual.action == .ride) return false;
    if (damage.bodyMass(b, prey) <= damage.bodyMass(b, i)) return false;
    return seat(q.wild.kind).y[1] * size(b, prey) <= highest_m;
}

/// A free place on its back, the nearer one of two. Null if it is taken or
/// the prey would carry too much.
fn room(b: *const Batch, i: usize, prey: usize) ?f64 {
    const d = b.kernel.dinoRow(i);
    const f = b.kernel.dinoRow(prey);
    const places: []const f64 = if (f.trunk_front + f.trunk_back >= pair_m) &.{ -1, 1 } else &.{0};
    var load = damage.bodyMass(b, i);
    var taken: [2]bool = @splat(false);
    for (b.kernel.d_live, 0..) |live, o| {
        if (live == 0 or !on(b, o, prey)) continue;
        load += damage.bodyMass(b, o);
        for (places, 0..) |at, n| if (@abs(b.plans[o].wild.manual.dx - at) < 0.5) {
            taken[n] = true;
        };
    }
    if (load > load_most * damage.bodyMass(b, prey)) return null;
    var best: ?f64 = null;
    var gap = std.math.inf(f64);
    for (places, 0..) |at, n| {
        const p = perch(b, prey, at, 0);
        const far = an.hyp(p.x - d.x, p.z - d.z);
        if (taken[n] or far >= gap) continue;
        best = at;
        gap = far;
    }
    return best;
}

/// The AI's hunter leaps at the prey it has caught up with. False if it
/// can't, and it bites from the ground.
pub fn leap(b: *Batch, i: usize, prey: usize) !bool {
    const d = b.kernel.dinoRow(i);
    const p = &b.plans[i];
    if (!p.wild.kind.profile().rides or d.has(sp.STALKING)) return false;
    const at = bite.spot(b, d, p, prey, false);
    if (at.distance > bite.reach(d, p) + spring_m or !an.Ground.now().clear(d.x, d.z, at.x, at.z)) return false;
    const yaw = std.math.atan2(at.x - d.x, at.z - d.z);
    if (at.distance > 0.5 * bite.reach(d, p) and @abs(park.map.wrapPi(yaw - d.heading)) > 1.2) return false;
    return begin(b, i, prey);
}

/// The played one leaps at the animal it aims at.
pub fn pounce(b: *Batch, i: usize, dx: f64, dz: f64) !bool {
    if (!b.plans[i].wild.kind.profile().rides) return false;
    const d = b.kernel.dinoRow(i);
    b.kernel.buildIndex();
    const f = strike.aim(b, i, false, dx, dz, d.heading);
    const hit = strike.aimed(b, i, false, f[0], f[1], d.x, d.z) orelse return false;
    return hit.kind() == sp.DINO and try begin(b, i, hit.row());
}

fn begin(b: *Batch, i: usize, prey: usize) !bool {
    const p = &b.plans[i];
    const d = b.kernel.dinoRow(i);
    if (p.wild.manual.action != .none or p.wild.manual.remaining > 0 or !fits(b, i, prey)) return false;
    if (rest.stamina(p) < spring_least or rest.isWinded(d)) return false;
    const along = room(b, i, prey) orelse return false;
    const f = b.kernel.dinoRow(prey);
    const world = park.world.get();
    var rng = park.rng.at(world.seed, @intFromFloat(d.number), world.tick, 0x72696465);
    const side: f64 = if ((d.x - f.x) * @cos(f.heading) - (d.z - f.z) * @sin(f.heading) >= 0) 1 else -1;
    p.route.clear();
    p.timer = 0;
    p.wild.food = .none;
    p.wild.food_cell = -1;
    hunting.forget(d);
    d.skip = @floatFromInt(prey);
    d.state = DS.DS_HUNT;
    d.lease = 0;
    d.speed = 0;
    b.kernel.footwork.items[i] = .{};
    p.wild.manual = .{ .action = .ride, .remaining = leap_s + least_s + more_s * rng.float(), .dx = along, .dz = side };
    // It feels the claws, whatever it was at. Sedated it feels nothing.
    if (f.state != DS.DS_SLEEP) try strike.answer(b, prey, false, i, false, d.x, d.z);
    return true;
}

/// It lets go and jumps clear, to the side it sits on if there is room.
/// `breath`: seconds until it can attack again.
pub fn leave(b: *Batch, i: usize, breath: f64) void {
    const p = &b.plans[i];
    const m = &p.wild.manual;
    if (m.action != .ride or m.run) return;
    const d = b.kernel.dinoRow(i);
    const g = an.Ground.now();
    var next: eco.Manual = .{ .action = .ride, .run = true };
    if (carrier(b, i)) |prey| {
        const f = b.kernel.dinoRow(prey);
        const out = b.kernel.dino_flank.items[prey] + b.kernel.dino_flank.items[i] + 0.8;
        const side = [2]f64{ m.dz * @cos(f.heading), -m.dz * @sin(f.heading) };
        const back = [2]f64{ -@sin(f.heading), -@cos(f.heading) };
        const ways = [_][3]f64{
            .{ side[0], side[1], out },
            .{ -side[0], -side[1], out },
            .{ back[0], back[1], out + f.trunk_back },
        };
        for (ways) |way| {
            const x = d.x + way[0] * way[2];
            const z = d.z + way[1] * way[2];
            if (!stands(g, f.x, f.z, x, z)) continue;
            next.dx, next.dz = .{ way[0], way[1] };
            next.remaining = @min(8, way[2]);
            break;
        }
    }
    m.* = next;
    p.timer = 0;
    p.think = breath;
}

/// Something else demands its attention, like a blow or a charge: a rider
/// jumps off first. False if it rides nothing.
pub fn off(b: *Batch, i: usize) bool {
    if (b.plans[i].wild.manual.action != .ride) return false;
    leave(b, i, breath_s);
    return true;
}

/// Dry open ground it can walk on from there.
fn stands(g: an.Ground, x0: f64, z0: f64, x: f64, z: f64) bool {
    const c = g.m.cellOf(x, z);
    return g.m.inBounds(c.x, c.z) and g.m.isWalkable(c.x, c.z) and !g.m.isBuilt(c.x, c.z) and
        g.regionOf(x, z) == g.regionOf(x0, z0) and g.clear(x0, z0, x, z);
}

/// It is on the ground at once: dead or asleep.
pub fn fall(b: *Batch, i: usize) void {
    const p = &b.plans[i];
    if (p.wild.manual.action != .ride) return;
    p.wild.manual = .{};
    p.timer = 0;
    settle(b, i);
}
fn settle(b: *Batch, i: usize) void {
    const d = b.kernel.dinoRow(i);
    const g = an.Ground.now();
    const c = g.m.cellOf(d.x, d.z);
    if (!g.m.inBounds(c.x, c.z) or !g.m.isWalkable(c.x, c.z)) {
        if (shore(g.m, c.x, c.z)) |near| {
            const at = g.m.cellCenter(near[0], near[1]);
            d.x, d.z = .{ at.x, at.z };
        }
    }
    d.y = g.standY(d.x, d.z);
    d.speed = 0;
}

/// The nearest cell to walk on that no fence cuts off from this one.
fn shore(m: *const park.map.Map, cx: i64, cz: i64) ?[2]i64 {
    const reach = 24;
    const side = 2 * reach + 1;
    if (!m.inBounds(cx, cz)) return null;
    var seen: [side * side]bool = @splat(false);
    var queue: [side * side][2]i64 = undefined;
    queue[0] = .{ cx, cz };
    seen[reach * side + reach] = true;
    var head: usize = 0;
    var tail: usize = 1;
    while (head < tail) : (head += 1) {
        const x, const z = queue[head];
        if (m.isWalkable(x, z)) return .{ x, z };
        for ([_][2]i64{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } }) |way| {
            const nx = x + way[0];
            const nz = z + way[1];
            if (@abs(nx - cx) > reach or @abs(nz - cz) > reach or !m.inBounds(nx, nz) or m.fenced(x, z, nx, nz)) continue;
            const slot: usize = @intCast((nz - cz + reach) * side + nx - cx + reach);
            if (seen[slot]) continue;
            seen[slot] = true;
            queue[tail] = .{ nx, nz };
            tail += 1;
        }
    }
    return null;
}

/// A played animal that strikes with a hunter on its back throws it off.
pub fn shake(b: *Batch, prey: usize) bool {
    const i = riderOf(b, prey) orelse return false;
    leave(b, i, 1.5 * breath_s);
    return true;
}

/// What an animal does with a hunter on its back: it runs, or turns and
/// bucks where it can't. True when that settles its step.
pub fn struggle(r: *ai.Routine, thinking: bool) !bool {
    const b = r.turn.batch;
    if (b.kernel.dino_mount.items[r.id] != .ridden) return false;
    const d = r.d;
    switch (ai.state(d)) {
        .sleep => return false,
        .flee => if (!r.plan.route.empty()) return false,
        else => {},
    }
    if (thinking and r.region >= 0 and r.turn.searches > 0) {
        // Straight on, away from what clings to it behind.
        ai.pause(r.plan, d, .idle, 0);
        if (try @import("herd.zig").fleeFrom(r, d.x - 4 * @sin(d.heading), d.z - 4 * @cos(d.heading))) return true;
    }
    r.plan.route.clear();
    r.faceTo(d.heading + 1.2);
    return true;
}

/// One step for every rider, once all animals have moved.
pub fn step(b: *Batch, dt: f64) !void {
    for (b.kernel.d_live, 0..) |live, i| {
        if (live == 0 or b.plans[i].wild.manual.action != .ride) continue;
        const d = b.kernel.dinoRow(i);
        d.lease = 0;
        d.speed = 0;
        if (d.has(sp.CARRIED)) {
            b.plans[i].wild.manual = .{};
        } else if (d.state == DS.DS_SLEEP) {
            const slept = b.plans[i].timer;
            fall(b, i);
            b.plans[i].timer = slept;
        } else if (b.plans[i].wild.manual.run) land(b, i, dt) else ride(b, i, dt);
    }
}

fn ride(b: *Batch, i: usize, dt: f64) void {
    const d = b.kernel.dinoRow(i);
    const p = &b.plans[i];
    const m = p.wild.manual;
    const prey = mount(b, i) orelse return leave(b, i, breath_s);
    const f = b.kernel.dinoRow(prey);
    const q = &b.plans[prey];
    if (f.has(sp.DEAD | sp.CARRIED | sp.GONE) or q.wild.airborne or q.wild.manual.action == .held or lurker.inWater(f))
        return leave(b, i, breath_s);
    const before = p.timer;
    p.timer += dt;
    const at = perch(b, prey, m.dx, m.dz);
    const turn = park.map.wrapPi(f.heading - d.heading);
    const gap = an.hyp(at.x - d.x, at.z - d.z);
    if (gap > @as(f64, if (before < leap_s) 4 * torn_m else torn_m)) return fall(b, i);
    if (before < leap_s) {
        const part = @min(1, dt / @max(dt, leap_s - before));
        d.x += (at.x - d.x) * part;
        d.z += (at.z - d.z) * part;
        // It clears the flank before it comes down on the back.
        d.y += (at.y - d.y) * @min(1, 1.6 * part);
        d.heading = park.map.wrapPi(d.heading + turn * part);
        return;
    }
    d.x, d.y, d.z = .{ at.x, at.y, at.z };
    d.heading = park.map.wrapPi(d.heading + std.math.clamp(turn, -8 * dt, 8 * dt));
    // It bucks and runs under the weight.
    const lively = canRun(b, prey);
    if (lively) rest.exert(p, dt * cling);
    rest.exert(q, dt * (buck + damage.bodyMass(b, i) / damage.bodyMass(b, prey) / 12.0));
    if (bites(p.wild.kind, before, p.timer) and damage.bite(b, i, prey, bite.seconds(p.wild.kind)))
        return leave(b, i, breath_s);
    if (p.timer >= m.remaining and lively) leave(b, i, breath_s);
}

/// How far through its bite it is, 0 to 1, or past 1 between two.
pub fn snapAt(kind: eco.SpeciesId, timer: f64) f64 {
    return @mod(@max(0, timer - leap_s), bite.seconds(kind)) / eco.Bite.period(kind);
}
/// Whether the jaws closed between two times.
fn bites(kind: eco.SpeciesId, before: f64, after: f64) bool {
    const every = bite.seconds(kind);
    const lands = leap_s + strike.impact * eco.Bite.period(kind);
    return @floor((after - lands) / every) > @floor((before - lands) / every) and after >= lands;
}

fn land(b: *Batch, i: usize, dt: f64) void {
    const d = b.kernel.dinoRow(i);
    const p = &b.plans[i];
    const m = p.wild.manual;
    const g = an.Ground.now();
    const left = leap_s - p.timer;
    p.timer += dt;
    const x = d.x + m.dx * m.remaining * dt / leap_s;
    const z = d.z + m.dz * m.remaining * dt / leap_s;
    if (left > dt and g.clear(d.x, d.z, x, z)) {
        d.x, d.z = .{ x, z };
        d.y += (g.standY(x, z) - d.y) * dt / left;
        return;
    }
    settle(b, i);
    // Its body comes down clear of a fence.
    ai.orient(g, d, d.heading);
    p.timer = 0;
    p.wild.manual = .{ .remaining = std.math.clamp(p.think, 0, 8) };
    p.think = 0;
    if (!lurker.isPlayed(d) and d.hunt_rest <= 0) return;
    hunting.forget(d);
    d.state = DS.DS_IDLE;
}

test {
    _ = @import("riding_test.zig");
}
