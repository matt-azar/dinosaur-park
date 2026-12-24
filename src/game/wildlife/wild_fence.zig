//! An unhappy resident may test its nearest fence. Species requiring
//! high fencing also test basic panels when otherwise comfortable.
const std = @import("std");
const park = @import("park");
const tm = park.timers;
const behavior = @import("../dinosaurs/behavior.zig");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Edge = @import("../../world/edit_fence.zig").Edge;
const DS = park.animals.DS;

fn kind(m: *park.map.Map, e: Edge) u8 {
    const n: usize = @intCast(m.n);
    const i = e.index(n);
    if (e.axis == .x) return if (e.x < n and e.z <= n) m.fence_h[i] else 0;
    return if (e.x <= n and e.z < n) m.fence_v[i] else 0;
}

pub fn testFence(self: *behavior.Routine) !bool {
    const b = self.turn.batch;
    const d = self.d;
    const w = &self.plan.wild;
    if (b.ecology.species.len == 0 or b.kernel.env.reserve or d.growth <= 0.6 or w.loose or w.foray >= 0 or self.region < 0) return false;
    const m = self.g.m;
    const def = &b.ecology.species[w.species];
    const unhappy = w.comfort < 0.3 and self.rng.float() < @as(f64, def.aggression) * 0.25 + 0.04;
    if (!unhappy) {
        if (def.security == 0 or self.rng.float() >= 1.0 / 340.0 or !(m.regionInfo(self.region) orelse return false).weak) return false;
    }
    const reach: i64 = if (unhappy) 10 else 24;
    const here = m.cellOf(d.x, d.z);
    var which: i64 = -1;
    var goal: i32 = -1;
    var best: i64 = std.math.maxInt(i64);
    var dz: i64 = -reach;
    while (dz <= reach) : (dz += 1) {
        const z = here.z + dz;
        var dx: i64 = -reach;
        while (dx <= reach) : (dx += 1) {
            const x = here.x + dx;
            const dist = dx * dx + dz * dz;
            if (dist >= best or m.regionOf(x, z) != self.region) continue;
            const cell: i32 = @intCast(m.index(x, z));
            if (self.refuses(cell)) continue;
            const cx: usize = @intCast(x);
            const cz: usize = @intCast(z);
            for ([_]Edge{
                .{ .axis = .x, .x = cx, .z = cz }, .{ .axis = .x, .x = cx, .z = cz + 1 },
                .{ .axis = .z, .x = cx, .z = cz }, .{ .axis = .z, .x = cx + 1, .z = cz },
            }) |e| {
                const k = kind(m, e);
                if (k == park.map.FENCE_NONE or (!unhappy and k != park.map.FENCE_BASIC)) continue;
                best = dist;
                which = e.id();
                goal = cell;
                break;
            }
        }
    }
    if (goal < 0 or !try self.routeTo(goal, .rampage)) return false;
    w.edge = which;
    self.plan.timer = 40;
    return true;
}

/// The middle of the fence it means to break.
fn middle(m: *const park.map.Map, e: Edge) [2]f64 {
    return .{
        (@as(f64, @floatFromInt(e.x)) + @as(f64, if (e.axis == .x) 0.5 else 0)) * m.cellSize(),
        (@as(f64, @floatFromInt(e.z)) + @as(f64, if (e.axis == .z) 0.5 else 0)) * m.cellSize(),
    };
}

/// It turns to the fence before it goes at it.
pub fn faceEdge(self: *behavior.Routine) void {
    if (self.plan.wild.edge < 0) return;
    const at = middle(self.g.m, Edge.decode(self.plan.wild.edge));
    self.facePoint(at[0], at[1]);
}

// Map replacement invalidates routes. Apply the accumulated contact here,
// after the last walker for this tick has handed back its route.
pub fn advance(s: *Simulation, i: usize) !void {
    const b = &s.population.?.herd;
    const d = b.kernel.dinoRow(i);
    const p = &b.plans[i];
    const w = &p.wild;
    if (d.state != DS.DS_RAMPAGE or w.airborne) return;
    if (p.timer <= 0 or w.edge < 0) return behavior.pause(p, d, .idle, 0);
    const e = Edge.decode(w.edge);
    const m = &park.world.get().map;
    const k = kind(m, e);
    if (k == park.map.FENCE_NONE) return behavior.pause(p, d, .idle, 0);
    const dt = @import("../../integration/clock.zig").TICK;
    p.timer = tm.sub(p.timer, dt);
    if (!p.route.empty()) return;
    const x, const z = middle(m, e);
    if (park.animals.hyp(x - d.x, z - d.z) > 1.5 * m.cellSize() + d.girth) return behavior.pause(p, d, .idle, 0);
    const heading = std.math.atan2(x - d.x, z - d.z);
    if (!behavior.facing(d.heading, heading) and !behavior.jammed(park.animals.Ground.now(), d, heading)) return;
    const def = &b.ecology.species[w.species];
    const rate: f64 = if (d.has(park.spatial.CARNIVORE)) 30 else 15;
    const factor: f64 = if (def.security > 0 and k == park.map.FENCE_BASIC) 4 else 1;
    const damage = rate * @as(f64, def.bulk) * (0.4 + 0.6 * d.growth) * factor * dt;
    try @import("../../world/edit.zig").damageFence(s, e, @floatCast(damage));
    if (kind(m, e) == park.map.FENCE_NONE) {
        w.comfort = @min(1, w.comfort + 0.2);
        behavior.pause(p, d, .idle, 0);
    }
}
