//! Shared terrain and stock selection for the helicopter gun, hand
//! equipment and darts. Single shots use the animal's posed skin.
const std = @import("std");
const park = @import("park");
const sp = park.spatial;
const Sim = @import("../simulation/simulation.zig").Simulation;
const Event = @import("../simulation/events.zig").Event;
const damage = @import("../dinosaurs/dino_damage.zig");
const memory = @import("../dinosaurs/memory.zig");
const Vec = @Vector(3, f64);

fn times(v: Vec, n: f64) Vec {
    return v * @as(Vec, @splat(n));
}
fn dot(a: Vec, b: Vec) f64 {
    return @reduce(.Add, a * b);
}
pub const Line = struct {
    origin: Vec,
    dir: Vec,

    pub fn from(p: *const @import("../player/owner.zig").State, x: f64, y: f64) Line {
        const yaw = p.yaw + x;
        const pitch = p.pitch + y;
        return .{
            .origin = p.eyeAt(.{ p.x, p.y, p.z }),
            .dir = .{ @sin(yaw) * @cos(pitch), @sin(pitch), @cos(yaw) * @cos(pitch) },
        };
    }
    pub fn at(l: Line, t: f64) Vec {
        return l.origin + times(l.dir, t);
    }
    pub fn surface(l: Line, reach: f64, step: f64, start: f64) f64 {
        const m = &park.world.get().map;
        var t = start;
        while (t < reach) : (t += step) {
            const pt = l.at(t);
            const cell = m.cellOf(pt[0], pt[2]);
            if (!m.inBounds(cell.x, cell.z)) return t;
            if (pt[1] <= @max(m.waterY(pt[0], pt[2]), m.heightAt(pt[0], pt[2]))) return t;
        }
        return reach;
    }
    fn ground(l: Line, reach: f64) f64 {
        return l.surface(reach, 0.3, 0);
    }
    pub fn livestock(l: Line, s: *Sim, reach: f64, slack: f64) ?Pick {
        const b = &s.population.?.herd;
        const id = b.kernel.stockPick(l.origin, l.dir, reach, slack, true);
        if (id < 0) return null;
        const i: usize = @intCast(id);
        if (@import("flyer_load.zig").aloft(b, true, i)) return null;
        const a = b.kernel.stockRow(i);
        const t = dot(Vec{ a.x, a.y, a.z } - l.origin, l.dir);
        return .{ .row = i, .zone = .stock, .distance = std.math.clamp(t, 0, reach) };
    }
};
fn floor(pt: Vec) f64 {
    const m = &park.world.get().map;
    const h = m.heightAt(pt[0], pt[2]);
    const c = m.cellOf(pt[0], pt[2]);
    return if (m.isWater(c.x, c.z)) @max(h, m.waterY(pt[0], pt[2])) else h;
}

pub const Tool = enum { rifle, jab, thrown, axe };
pub const Zone = enum { stock, body, chest, neck, head, tail, limb };
pub const Pick = struct {
    distance: f64,
    row: usize = 0,
    zone: ?Zone = null,
};

const Probe = struct {
    line: Line,
    limit: f64,
    blade: bool = false,

    fn near(probe: Probe, origin: Vec, radius: f64) bool {
        const relative = origin - probe.line.origin;
        const mid = std.math.clamp(dot(probe.line.dir, relative), 0, probe.limit);
        const offset = relative - times(probe.line.dir, mid);
        return dot(offset, offset) <= radius * radius;
    }
};

// One sample of the posed skin per candidate, even when sweeping a blade.
// All parts of a swing compete for one nearest contact.
fn nearest(s: *Sim, probes: []const Probe, spread: f64) Pick {
    const b = &s.population.?.herd;
    var pick: Pick = .{ .distance = std.math.inf(f64) };
    for (b.kernel.d_live, 0..) |v, i| {
        if (v == 0) continue;
        const d = b.kernel.dinoRow(i);
        if (d.has(sp.DEAD | sp.CARRIED | sp.GONE) or d.walk <= 0) continue;
        const origin = Vec{ d.x, d.y, d.z };
        const size = @max(d.girth, 0.12);
        const radius = 2 * @max(@max(d.head_front, d.tail_back), size * 3);
        for (probes) |probe| {
            if (probe.near(origin, radius)) break;
        } else continue;
        const model = @import("../../presentation/wild_pose.zig").sample(s, i) catch |err| {
            std.log.warn("Cannot sample dinosaur {d} for contact ({s})", .{ i, @errorName(err) });
            continue;
        };
        for (probes) |probe| {
            var hit: Pick = .{ .distance = @min(probe.limit, pick.distance) };
            model.mesh.cast(model.world, probe.line, i, &hit);
            if (hit.zone != null) pick = hit;
        }
    }
    for (probes) |probe| {
        const stock = probe.line.livestock(s, @min(probe.limit, pick.distance), spread) orelse continue;
        if (probe.blade) {
            // stockPick allows a glancing hit. Its projection can be on
            // our side of a fence even when the whole animal is beyond it.
            const a = b.kernel.stockRow(stock.row);
            const young = b.kernel.tune.Stock_YOUNG_SIZE;
            const size = young + (1 - young) * a.growth;
            const torso = Vec{ a.x, a.y + 0.4 * size, a.z };
            const span = torso - probe.line.origin;
            if (dot(span, span) > axe_reach * axe_reach or bladeBlock(s, probe.line.origin, torso) != null) continue;
        }
        pick = stock;
    }
    if (pick.zone == null) pick.distance = probes[0].limit;
    return pick;
}

pub fn trace(s: *Sim, line: Line, reach: f64) Pick {
    return nearest(s, &.{.{ .line = line, .limit = line.ground(reach) }}, 0.05);
}

pub fn strike(s: *Sim, line: Line, reach: f64, tool: Tool, e: *Event) ?f64 {
    const p = nearest(s, &.{.{ .line = line, .limit = reach }}, 0.12);
    if (p.zone == null) return null;
    apply(s, p, tool, .{ s.owner.x, s.owner.y, s.owner.z }, e);
    return p.distance;
}

const axe_reach: f64 = 2.4;

// Stop the blade at a trunk, closed fence, building or the ground. In particular,
// chopping a pen should never kill a goat behind the section being removed.
fn bladeBlock(s: *Sim, origin: Vec, end: Vec) ?f64 {
    const m = &park.world.get().map;
    var from = m.cellOf(origin[0], origin[2]);
    const span = end - origin;
    const length = @sqrt(dot(span, span));
    const trunk = s.footing.bladeTrunk(s, origin, span);
    var t: f64 = 0;
    while (true) : (t = @min(t + 0.05, length)) {
        if (trunk) |d| if (t >= d) return d;
        // Include the exact endpoint, even a fraction past the edge.
        const at = if (t >= length) end else origin + times(span, t / length);
        const c = m.cellOf(at[0], at[2]);
        if (!m.inBounds(c.x, c.z) or m.isBuilt(c.x, c.z) or at[1] <= floor(at)) return t;
        if (!c.eql(from) and m.fenced(from.x, from.z, c.x, c.z)) {
            if ((c.x != from.x and c.z != from.z) or !m.gateBetween(from.x, from.z, c.x, c.z) or
                s.gates.amount(@intCast(@max(c.x, from.x)), @intCast(@max(c.z, from.z)), c.x != from.x) < 0.92) return t;
        }
        if (t >= length) return null;
        from = c;
    }
}

fn bladeProbe(s: *Sim, line: Line) Probe {
    return .{ .line = line, .limit = bladeBlock(s, line.origin, line.at(axe_reach)) orelse axe_reach, .blade = true };
}

/// The axe sweeps from eye level past the shoulder and down. Keep the
/// reticle ray, then follow the head of the axe through a narrow arc so a
/// close pig, low dinosaur or leg in front of the player can take the blow.
pub fn swing(s: *Sim, e: *Event) !bool {
    const p = &s.owner;
    const eye = Line.from(p, 0, 0);
    var sweep: [10]Probe = undefined;
    sweep[0] = bladeProbe(s, eye);
    var count: usize = 1;
    for ([_]f64{ 0, -0.38, -0.76 }) |drop| {
        if (p.pitch + drop < -std.math.pi / 2.0) break;
        for ([_]f64{ 0, -0.12, 0.12 }) |side| {
            var line = Line.from(p, side, drop);
            line.origin[1] -= @min(0.27, p.eye() * 0.22);
            sweep[count] = bladeProbe(s, line);
            count += 1;
        }
    }
    const hit = nearest(s, sweep[0..count], 0.12);
    if (hit.zone == null) return false;
    apply(s, hit, .axe, .{ p.x, p.y, p.z }, e);
    return true;
}

// Survival.note_kill measures the two positions at the time of the kill,
// including livestock and hand tools. Delayed deaths add no new distance.
fn noteKill(s: *Sim, animal: anytype, kind: u16) void {
    s.survival.trophies.add(kind);
    const owner = &s.owner;
    const d = Vec{ animal.x, animal.y, animal.z } - Vec{ owner.x, owner.y, owner.z };
    s.survival.longest_shot = @max(s.survival.longest_shot, @sqrt(dot(d, d)));
}

pub fn apply(s: *Sim, p: Pick, tool: Tool, from: [3]f64, e: *Event) void {
    const zone = p.zone orelse return;
    const i = p.row;
    const b = &s.population.?.herd;
    const record = &s.survival.gear.current;
    if (zone == .stock) {
        const animal = b.kernel.stockRow(i);
        e.value = @intFromFloat(animal.kind);
        const reserve = @import("../survival/reserve.zig");
        noteKill(s, animal, if (animal.kind == sp.GOAT) reserve.goat else reserve.pig);
        memory.attackedStock(b, animal, true);
        @import("../dinosaurs/hunting.zig").perish(b, i, animal, false);
        record.stock +|= 1;
        e.detail = "game_down";
    } else {
        const strength: f64 = switch (tool) {
            .rifle => 1,
            .thrown => 0.6,
            .jab => 0.45,
            .axe => 0.4,
        };
        const factor: f64 = switch (zone) {
            .stock => unreachable,
            .body => 0.4,
            .chest => 1,
            .neck => 0.5,
            .head => 2.2,
            .tail => 0.15,
            .limb => 0.25,
        };
        // Rifle.one_shot uses the adult species weight for the cutoff.
        // A heavily built Deinonychus qualifies even above that weight.
        const kg = damage.bodyMass(b, i);
        const raptor = s.catalog.?.data().speciesById("deinonychus").?;
        const small = b.plans[i].wild.kind == .deinonychus or kg <= raptor.mass;
        const fatal = tool == .rifle and (zone == .head or (small and factor >= 0.4));
        const share = if (fatal) 2 else strength * factor / std.math.pow(f64, @max(1, kg / 100), 0.4);
        e.subject = s.population.?.registry.handle(.dinosaur, i);
        const dead = damage.wound(b, i, share);
        memory.attackedDino(b, i, dead);
        if (dead) {
            noteKill(s, b.kernel.dinoRow(i), b.plans[i].wild.species);
            record.quarry +|= 1;
            e.detail = if (tool == .rifle and zone == .head) "game_head" else "game_down";
            if (tool == .rifle and s.scenario.id == .stray and s.scenario.subject.?.eql(e.subject.?))
                @import("../missions/scenario.zig").finish(s, .stray_shot);
        } else {
            e.detail = "game_hit";
            @import("wild_impact.zig").hit(s, i, share, from, tool == .rifle and zone == .limb);
        }
    }
    if (zone != .stock) e.value = record.total();
}

pub const Flight = struct {
    x: f64 = 0,
    y: f64 = 0,
    z: f64 = 0,
    dx: f64 = 0,
    dy: f64 = 0,
    dz: f64 = 0,
    left: f64 = 0,

    pub fn start(l: Line) Flight {
        const aim = l.dir + Vec{ 0, 0.04, 0 };
        const v = times(aim, 21 / @sqrt(dot(aim, aim)));
        const hand = l.at(0.6) + Vec{ 0, 0.1, 0 };
        const at = bounded(hand);
        return .{ .x = at[0], .y = at[1], .z = at[2], .dx = v[0], .dy = v[1], .dz = v[2], .left = 60 };
    }

    // Keep a missed spear at the edge of the map recoverable and saveable.
    fn bounded(p: Vec) Vec {
        const m = &park.world.get().map;
        const end = @as(f64, @floatFromInt(m.n)) * m.cellSize() - 0.000001;
        return .{ std.math.clamp(p[0], 0, end), p[1], std.math.clamp(p[2], 0, end) };
    }
    pub fn valid(a: Flight, flying: bool) bool {
        const m = &park.world.get().map;
        if (@abs(a.x) > 8192 or @abs(a.z) > 8192 or @abs(a.y) > 1100 or @abs(a.dx) > 22 or @abs(a.dz) > 22 or @abs(a.dy) > 128) return false;
        const c = m.cellOf(a.x, a.z);
        return m.inBounds(c.x, c.z) and a.left >= 0 and a.left <= 60 and flying == (a.left > 0);
    }
    pub fn step(a: *Flight, s: *Sim, dt: f64, e: *Event) bool {
        var left = dt;
        while (left > 0) {
            const span = @min(0.02, left);
            if (a.segment(s, span, e)) return true;
            left -= span;
        }
        return false;
    }

    fn segment(a: *Flight, s: *Sim, dt: f64, e: *Event) bool {
        // Use mean vertical velocity over the segment. Sampling only its
        // final velocity shortens even a level throw by almost a meter.
        const v: Vec = .{ a.dx, a.dy - 4.9 * dt, a.dz };
        a.dy -= 9.8 * dt;
        const speed = @sqrt(dot(v, v));
        const length = @min(a.left, speed * dt);
        const l: Line = .{ .origin = .{ a.x, a.y, a.z }, .dir = times(v, 1 / @max(0.001, speed)) };
        const hit = strike(s, l, length, .thrown, e);
        const point = l.at(hit orelse length);
        const pt = bounded(point);
        a.left -= length;
        const end = @reduce(.Or, pt != point) or pt[1] <= floor(pt) or hit != null or a.left <= 0;
        a.x = pt[0];
        a.z = pt[2];
        a.y = if (end) floor(pt) + 0.085 else pt[1];
        if (end) a.left = 0;
        return end;
    }
};
