//! Steers one hunter for the trained pack, with the body, stamina and bite
//! the game's own hunters have (`behavior.pilot`). The network chooses where
//! to go and how fast. The jaws snap by themselves once prey is in reach, as
//! `Routine.hunt` does.
const std = @import("std");
const park = @import("park");
const ai = @import("../game/dinosaurs/behavior.zig");
const bite = @import("../game/dinosaurs/bite.zig");
const herd = @import("../game/dinosaurs/herd.zig");
const hunting = @import("../game/dinosaurs/hunting.zig");
const rest = @import("../game/dinosaurs/rest.zig");
const damage = @import("../game/dinosaurs/dino_damage.zig");
const Batch = @import("../game/dinosaurs/dinos.zig").DinoBatch;
const an = park.animals;
const sp = park.spatial;

/// Where a hunter can turn, in degrees from its nose.
const turns = [_]f64{ 0, 20, -20, 50, -50, 100, -100, 180 };
pub const directions = turns.len;
pub const Pace = enum(u8) { stand, stalk, walk, run, sprint };
pub const paces = std.enums.values(Pace).len;
pub const Order = extern struct { direction: u8 = 0, pace: Pace = .stand };

/// The most packmates and prey one hunter keeps track of. More prey than
/// this are beyond the ones nearest the middle of the pack.
pub const mates_most = 5;
pub const prey_most = 4;
const rays = 8;
const self_senses = 11;
const mate_senses = 9;
const prey_senses = 12;
const ray_senses = 3;
pub const senses = self_senses + mates_most * mate_senses + prey_most * prey_senses + rays * ray_senses;

pub const pack_most = mates_most + 1;
pub const herd_most = 16;

/// One arena's hunters and prey by row, and what each hunter was told.
pub const Cast = struct {
    hunters: [pack_most]usize = undefined,
    pack: usize = 0,
    prey: [herd_most]usize = undefined,
    herd: usize = 0,
    /// The world heading and pace each hunter keeps until its next decision.
    heading: [pack_most]f64 = @splat(0),
    pace: [pack_most]Pace = @splat(.stand),

    fn slot(c: *const Cast, row: usize) ?usize {
        return std.mem.findScalar(usize, c.hunters[0..c.pack], row);
    }

    pub fn order(c: *Cast, b: *const Batch, i: usize, o: Order) void {
        const turn = std.math.degreesToRadians(turns[o.direction]);
        c.heading[i] = park.map.wrapPi(b.kernel.dinoRow(c.hunters[i]).heading + turn);
        c.pace[i] = o.pace;
    }
};

/// The cast `steer` serves. One world a process, as `park.world`.
pub var cast: Cast = .{};

pub fn alive(b: *const Batch, row: usize) bool {
    return !b.kernel.dinoRow(row).has(sp.DEAD | sp.CARRIED | sp.GONE);
}

/// `behavior.pilot`.
pub fn steer(turn: *ai.Turn, row: usize, dt: f64) error{OutOfMemory}!bool {
    const i = cast.slot(row) orelse return false;
    const b = turn.batch;
    const d = b.kernel.dinoRow(row);
    const p = &b.plans[row];
    if (d.state == an.DS.DS_SLEEP) return false;
    rest.tire(d, p, dt, b.kernel.tune.Game_DAY_LENGTH);
    d.state = an.DS.DS_HUNT;
    hunting.forget(d);
    p.timer = 0;
    p.route.clear();
    // Out past its last waypoint all the time, it never counts as held up.
    d.held = 0;
    d.best = 0;
    const pace = cast.pace[i];
    if (pace == .stalk or pace == .stand) d.flags = @floatFromInt(@as(u32, @intFromFloat(d.flags)) | sp.STALKING);
    if (quarry(b, row)) |prey| {
        d.skip = @floatFromInt(prey);
        if (bite.inReach(b, d, p, prey, false) and bite.snap(b, row, b.kernel.dinoRow(prey).x, b.kernel.dinoRow(prey).z))
            herd.sidestep(turn, row, prey) catch return error.OutOfMemory;
    }
    if (pace == .stand) {
        // It can still turn on the spot.
        _ = ai.turnTo(an.Ground.now(), d, cast.heading[i], dt);
        b.stand(row);
        return true;
    }
    if (ahead(d, cast.heading[i])) |at| {
        p.route.pts.push(at);
        if (p.route.empty()) return error.OutOfMemory;
    } else _ = ai.turnTo(an.Ground.now(), d, cast.heading[i], dt);
    b.go(row, switch (pace) {
        .stand => unreachable,
        .stalk => an.GO.GO_STALK,
        .walk => 0,
        .run => an.GO.GO_RUN,
        .sprint => an.GO.GO_RUN | an.GO.GO_SPRINT,
    });
    return true;
}

/// The prey nearest its jaws.
fn quarry(b: *const Batch, row: usize) ?usize {
    const d = b.kernel.dinoRow(row);
    var best: ?usize = null;
    var gap = std.math.inf(f64);
    for (cast.prey[0..cast.herd]) |prey| {
        if (!alive(b, prey)) continue;
        const at = bite.spot(b, d, &b.plans[row], prey, false);
        if (at.distance >= gap) continue;
        gap = at.distance;
        best = prey;
    }
    return best;
}

/// The farthest open point on its heading, so braking never slows it. Beside
/// water or a crag it takes the nearest open way to either side.
fn ahead(d: *const an.Dino, heading: f64) ?an.P2 {
    const g = an.Ground.now();
    for ([_]f64{ 0, 0.35, -0.35, 0.8, -0.8, 1.4, -1.4 }) |aside| {
        const dx = @sin(heading + aside);
        const dz = @cos(heading + aside);
        for ([_]f64{ 24, 12, 6, 3 }) |far| {
            const x = d.x + dx * far;
            const z = d.z + dz * far;
            if (g.clear(d.x, d.z, x, z)) return .{ .x = @floatCast(x), .z = @floatCast(z) };
        }
    }
    return null;
}

/// Writes numbers of about -1 to 1 from one hunter's point of view.
const Writer = struct {
    out: []f32,
    at: usize = 0,
    x: f64,
    z: f64,
    ahead: [2]f64,

    fn put(w: *Writer, values: anytype) void {
        inline for (values) |v| {
            w.out[w.at] = @floatCast(@as(f64, v));
            w.at += 1;
        }
    }
    /// How far a direction points ahead and to the side.
    fn turned(w: *const Writer, dx: f64, dz: f64) [2]f64 {
        return .{ dx * w.ahead[0] + dz * w.ahead[1], dx * w.ahead[1] - dz * w.ahead[0] };
    }
    fn bearing(w: *Writer, x: f64, z: f64) void {
        const dx = x - w.x;
        const dz = z - w.z;
        const gap = @max(0.01, an.hyp(dx, dz));
        const to = w.turned(dx / gap, dz / gap);
        // Near distances matter most: a second figure for the last few meters.
        w.put(.{ to[0], to[1], @min(2, gap / 60), @exp(-gap / 6) });
    }
    fn facing(w: *Writer, heading: f64) void {
        const to = w.turned(@sin(heading), @cos(heading));
        w.put(.{ to[0], to[1] });
    }
};

fn bit(on: bool) f64 {
    return if (on) 1 else 0;
}

/// What hunter `i` of the cast senses. It knows where its pack and the herd
/// are, as the game's hunters do by nose and call up to 150 m off.
pub fn sense(b: *const Batch, i: usize, out: *[senses]f32) void {
    const m = an.Ground.now().m;
    const g = an.Ground.now();
    const row = cast.hunters[i];
    const d = b.kernel.dinoRow(row);
    const p = &b.plans[row];
    @memset(out, 0);
    var w = Writer{ .out = out, .x = d.x, .z = d.z, .ahead = .{ @sin(d.heading), @cos(d.heading) } };
    const wind = b.kernel.env.wind;
    const blown = w.turned(wind.x, wind.z);
    const here = m.cellOf(d.x, d.z);
    w.put(.{
        1,                                                                 d.speed / 10,
        rest.stamina(p),                                                   bit(rest.isBlown(d)),
        d.health,                                                          d.lame,
        bit(p.wild.manual.action != .none or p.wild.manual.remaining > 0), m.treeFraction(here.x, here.z, 1),
        blown[0] * wind.strength,                                          blown[1] * wind.strength,
        std.math.clamp(d.turn / 4, -1, 1),
    });

    // Its packmates, nearest first.
    var order: [pack_most]usize = undefined;
    var known: usize = 0;
    var middle = [2]f64{ 0, 0 };
    var up: f64 = 0;
    for (cast.hunters[0..cast.pack], 0..) |other, n| {
        if (!alive(b, other)) continue;
        const o = b.kernel.dinoRow(other);
        middle[0] += o.x;
        middle[1] += o.z;
        up += 1;
        if (n == i) continue;
        order[known] = other;
        known += 1;
    }
    middle[0] /= @max(1, up);
    middle[1] /= @max(1, up);
    std.mem.sort(usize, order[0..known], Near{ .b = b, .x = d.x, .z = d.z }, Near.less);
    for (order[0..known]) |other| {
        const o = b.kernel.dinoRow(other);
        w.put(.{1});
        w.bearing(o.x, o.z);
        w.facing(o.heading);
        w.put(.{ o.speed / 10, o.health });
    }

    // The herd, from the middle of the pack out, so that every hunter has
    // the same animal in the same place.
    w.at = self_senses + mates_most * mate_senses;
    var animals: [herd_most]usize = undefined;
    var left: usize = 0;
    for (cast.prey[0..cast.herd]) |prey| {
        if (!alive(b, prey)) continue;
        animals[left] = prey;
        left += 1;
    }
    std.mem.sort(usize, animals[0..left], Near{ .b = b, .x = middle[0], .z = middle[1] }, Near.less);
    for (animals[0..@min(left, prey_most)]) |prey| {
        const o = b.kernel.dinoRow(prey);
        w.put(.{1});
        w.bearing(o.x, o.z);
        w.facing(o.heading);
        w.put(.{
            o.speed / 10,                   o.health,                                                         bit(o.state == an.DS.DS_FLEE),
            bit(o.state == an.DS.DS_WATCH), @min(2, damage.bodyMass(b, prey) / 10 / damage.bodyMass(b, row)),
        });
    }

    // The ground around it.
    w.at = self_senses + mates_most * mate_senses + prey_most * prey_senses;
    for (0..rays) |n| {
        const yaw = d.heading + @as(f64, @floatFromInt(n)) * std.math.tau / rays;
        const dx = @sin(yaw);
        const dz = @cos(yaw);
        var free: f64 = 0;
        for ([_]f64{ 24, 12, 6, 3 }) |far| if (g.clear(d.x, d.z, d.x + dx * far, d.z + dz * far)) {
            free = far;
            break;
        };
        const x = d.x + dx * 12;
        const z = d.z + dz * 12;
        const cell = m.cellOf(x, z);
        w.put(.{ free / 24, m.treeFraction(cell.x, cell.z, 1), std.math.clamp((m.heightAt(x, z) - d.y) / 6, -1, 1) });
    }
    std.debug.assert(w.at == senses);
}

const Near = struct {
    b: *const Batch,
    x: f64,
    z: f64,
    fn gap(n: Near, row: usize) f64 {
        const d = n.b.kernel.dinoRow(row);
        return an.hyp(d.x - n.x, d.z - n.z);
    }
    fn less(n: Near, a: usize, c: usize) bool {
        return n.gap(a) < n.gap(c);
    }
};
