//! Shared terrain and stock selection for the helicopter gun, hand
//! equipment and darts. Single shots use the animal's posed skin.
const std = @import("std");
const park = @import("park");
const sp = park.spatial;
const Sim = @import("../simulation/simulation.zig").Simulation;
const Event = @import("../simulation/events.zig").Event;
const damage = @import("../dinosaurs/dino_damage.zig");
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
            .origin = .{ p.x, p.y + p.eye(), p.z },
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
            if (pt[1] <= @max(m.water_level, m.heightAt(pt[0], pt[2]))) return t;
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
        if (@import("wild_flight.zig").aloft(b, i)) return null;
        const a = b.kernel.stockRow(i);
        const t = dot(Vec{ a.x, a.y, a.z } - l.origin, l.dir);
        return .{ .row = i, .zone = .stock, .distance = std.math.clamp(t, 0, reach) };
    }
};
fn floor(pt: Vec) f64 {
    const m = &park.world.get().map;
    const h = m.heightAt(pt[0], pt[2]);
    const c = m.cellOf(pt[0], pt[2]);
    return if (m.isWater(c.x, c.z)) @max(h, m.water_level) else h;
}

pub const Tool = enum { rifle, jab, thrown, axe };
pub const Zone = enum { stock, body, chest, neck, head, tail, limb };
pub const Pick = struct {
    distance: f64,
    row: usize = 0,
    zone: ?Zone = null,
};

fn nearest(s: *Sim, line: Line, max: f64, spread: f64) Pick {
    const b = &s.population.?.herd;
    var pick: Pick = .{ .distance = max };
    for (b.kernel.d_live, 0..) |v, i| {
        if (v == 0) continue;
        const d = b.kernel.dinoRow(i);
        if (d.has(sp.DEAD | sp.CARRIED | sp.GONE)) continue;
        const origin = Vec{ d.x, d.y, d.z };
        const size = @max(d.girth, 0.12);
        const reach = @max(@max(d.head_front, d.tail_back), size * 3);
        const relative = origin - line.origin;
        const mid = std.math.clamp(dot(line.dir, relative), 0, pick.distance);
        const offset = relative - times(line.dir, mid);
        if (dot(offset, offset) > 4 * reach * reach) continue;
        if (d.walk <= 0) continue;
        // The coarse test rejects only distant rows. Resolve contact with
        // the actual posed mesh, so the space under a neck or wing is air.
        const model = @import("../../presentation/wild_pose.zig").sample(s, i) catch |err| {
            std.log.warn("Cannot sample dinosaur {d} for contact ({s})", .{ i, @errorName(err) });
            continue;
        };
        model.mesh.cast(model.world, line, i, &pick);
    }
    return line.livestock(s, pick.distance, spread) orelse pick;
}

pub fn trace(s: *Sim, line: Line, reach: f64) Pick {
    return nearest(s, line, line.ground(reach), 0.05);
}

pub fn strike(s: *Sim, line: Line, reach: f64, tool: Tool, e: *Event) ?f64 {
    const p = nearest(s, line, reach, 0.12);
    if (p.zone == null) return null;
    apply(s, p, tool, .{ s.owner.x, s.owner.y, s.owner.z }, e);
    return p.distance;
}

// Survival.note_kill measures the two positions at the time of the kill,
// including livestock and hand tools. Delayed deaths add no new distance.
fn noteKill(s: *Sim, animal: anytype) void {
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
        noteKill(s, animal);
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
        if (damage.wound(b, i, share)) {
            noteKill(s, b.kernel.dinoRow(i));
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
        const v = times(l.dir, 21);
        return .{ .x = l.origin[0], .y = l.origin[1], .z = l.origin[2], .dx = v[0], .dy = v[1], .dz = v[2], .left = 60 };
    }
    pub fn valid(a: Flight, flying: bool) bool {
        const m = &park.world.get().map;
        if (@abs(a.x) > 8192 or @abs(a.z) > 8192 or @abs(a.y) > 1100 or @abs(a.dx) > 22 or @abs(a.dz) > 22 or @abs(a.dy) > 128) return false;
        const c = m.cellOf(a.x, a.z);
        return m.inBounds(c.x, c.z) and a.left >= 0 and a.left <= 60 and flying == (a.left > 0);
    }
    pub fn step(a: *Flight, s: *Sim, dt: f64, e: *Event) bool {
        a.dy -= 9.8 * dt;
        const v: Vec = .{ a.dx, a.dy, a.dz };
        const speed = @sqrt(dot(v, v));
        const length = @min(a.left, speed * dt);
        const l: Line = .{ .origin = .{ a.x, a.y, a.z }, .dir = times(v, 1 / @max(0.001, speed)) };
        const limit = l.ground(length);
        const hit = strike(s, l, limit, .thrown, e);
        const pt = l.at(hit orelse limit);
        a.left -= length;
        const end = limit < length or hit != null or a.left <= 0;
        a.x = pt[0];
        a.z = pt[2];
        a.y = if (end) floor(pt) + 0.085 else pt[1];
        if (end) a.left = 0;
        return end;
    }
};
