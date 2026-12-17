//! Reserve equipment only affects wildlife. Use the same scaled body
//! dimensions as fences and the same injury, carcass and record paths
//! as natural encounters. Never depend on a viewer or model being loaded.
const std = @import("std");
const park = @import("park");
const sp = park.spatial;
const SF = park.animals.SF;
const Sim = @import("simulation.zig").Simulation;
const Event = @import("events.zig").Event;
const damage = @import("dino_damage.zig");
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

    pub fn from(p: *const @import("owner.zig").State, x: f64, y: f64) Line {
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
    fn ground(l: Line, reach: f64) f64 {
        const m = &park.world.get().map;
        var pos: f64 = 0;
        while (pos < reach) {
            const last = pos;
            pos = @min(reach, pos + 0.3);
            const pt = l.at(pos);
            const c = m.cellOf(pt[0], pt[2]);
            if (!m.inBounds(c.x, c.z)) return last;
            const y = floor(pt);
            if (pt[1] <= y or (m.isBuilt(c.x, c.z) and pt[1] < y + 3.5)) return last;
        }
        return reach;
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

    fn shape(p: *Pick, l: Line, i: usize, zone: Zone, center: Vec, radii: Vec) void {
        const a = (l.origin - center) / radii;
        const v = l.dir / radii;
        const vv = dot(v, v);
        const middle = -dot(a, v) / vv;
        const gap = a + times(v, middle);
        const h = 1 - dot(gap, gap);
        if (h < 0) return;
        const radius = @sqrt(h / vv);
        if (middle + radius < 0) return;
        const t = @max(0, middle - radius);
        if (t >= p.distance) return;
        p.* = .{ .row = i, .zone = zone, .distance = t };
    }
};

fn nearest(s: *const Sim, line: Line, max: f64) Pick {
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
        const side = Vec{ @cos(d.heading), 0, -@sin(d.heading) };
        const along = Vec{ @sin(d.heading), 0, @cos(d.heading) };
        const local: Line = .{
            .origin = .{ -dot(relative, side), -relative[1], -dot(relative, along) },
            .dir = .{ dot(line.dir, side), line.dir[1], dot(line.dir, along) },
        };
        const y = size * 1.8;
        const width = @max(0.1, d.trunk_half);
        const front = @max(size, d.trunk_front);
        const back = @max(size, d.trunk_back);
        pick.shape(local, i, .body, .{ 0, y, (front - back) * 0.3 }, .{ width, size, (front + back) * 0.47 });
        pick.shape(local, i, .chest, .{ 0, y, front * 0.72 }, .{ width, size * 0.9, front * 0.42 });
        pick.shape(local, i, .limb, .{ 0, y * 0.45, 0 }, .{ width * 0.82, y * 0.6, back * 0.66 });
        if (d.head_front > front) {
            const r = std.math.clamp(d.head_half, size * 0.32, size);
            pick.shape(local, i, .head, .{ 0, y + size * 0.32, (front + d.head_front) * 0.5 }, .{ r, r, (d.head_front - front) * 0.65 });
        }
        if (d.tail_back > back) {
            const r = std.math.clamp(d.tail_half, size * 0.25, size * 0.65);
            pick.shape(local, i, .tail, .{ 0, y * 0.9, -(back + d.tail_back) * 0.5 }, .{ r, r, (d.tail_back - back) * 0.55 });
        }
    }
    for (b.kernel.s_live, 0..) |v, i| {
        if (v == 0) continue;
        const a = b.kernel.stockRow(i);
        if (a.has(SF.SF_DEAD | SF.SF_GONE) or @import("wild_flight.zig").aloft(b, i)) continue;
        const k = 0.5 + 0.5 * a.growth;
        pick.shape(line, i, .stock, .{ a.x, a.y + 0.55 * k, a.z }, times(.{ 0.67, 0.55, 0.67 }, k));
    }
    return pick;
}

pub fn trace(s: *const Sim, line: Line, reach: f64) Pick {
    return nearest(s, line, line.ground(reach));
}

pub fn strike(s: *Sim, line: Line, reach: f64, tool: Tool, e: *Event) ?f64 {
    const p = nearest(s, line, if (tool == .thrown) reach else line.ground(reach));
    if (p.zone == null) return null;
    apply(s, p, tool, .{ s.owner.x, s.owner.y, s.owner.z }, e);
    return p.distance;
}

pub fn apply(s: *Sim, p: Pick, tool: Tool, from: [3]f64, e: *Event) void {
    const zone = p.zone orelse return;
    const i = p.row;
    const b = &s.population.?.herd;
    const record = &s.survival.gear.current;
    if (zone == .stock) {
        e.value = @intFromFloat(b.kernel.stockRow(i).kind);
        @import("hunting.zig").perish(b, i, b.kernel.stockRow(i), false);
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
            record.quarry +|= 1;
            e.detail = if (tool == .rifle and zone == .head) "game_head" else "game_down";
            if (tool == .rifle and s.scenario.id == .stray and s.scenario.subject.?.eql(e.subject.?))
                @import("scenario.zig").finish(s, .stray_shot);
        } else {
            e.detail = "game_hit";
            if (tool == .rifle) @import("wild_impact.zig").hit(s, i, share, from, zone == .limb);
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
