//! Short walks with a purpose. Arrival, rather than choosing the goal,
//! starts the bath, bask or visit. Every walk goes through the same body
//! checks and route budget as feeding and drinking.
const std = @import("std");
const park = @import("park");
const ai = @import("behavior.zig");
const Routine = ai.Routine;
const Errand = @import("ecology.zig").Routine.Errand;
const habits = @import("habits.zig");
const sp = park.spatial;

pub fn choose(r: *Routine) !bool {
    const b = r.turn.batch;
    if (b.ecology.species.len == 0) return false;
    const d = r.d;
    const def = &b.ecology.species[r.plan.wild.species];
    if (!d.has(sp.CARNIVORE) and unwatched(r)) {
        ai.pause(r.plan, d, .watch, r.rng.range(8, 14));
        return true;
    }
    if (def.aquatic) {
        if (habits.localTime(r) < 0.3 and r.rng.float() < 0.35 and try bank(r, .bask)) return true;
    } else if (d.growth >= 0.3 and !b.ecology.storm and r.rng.float() < 0.06 and try bath(r)) return true;
    if (r.turn.guests != null and !b.kernel.env.reserve and !r.plan.wild.loose) {
        const chance: f64 = switch (r.plan.wild.temperament(d.number)) {
            .watchful => 0,
            .sociable, .curious => 0.24,
            .easygoing => 0.12,
        };
        if (chance > 0 and r.rng.float() < chance and try crowd(r)) return true;
        if (chance > 0 and r.turn.domes.len != 0 and r.rng.float() < chance * dome_share and try dome(r)) return true;
    }
    return false;
}

fn unwatched(r: *Routine) bool {
    const b = r.turn.batch;
    const d = r.d;
    var near = b.kernel.index.near(d.x, d.z, 25);
    var busy = false;
    while (near.next()) |e| {
        if (e.kind() != sp.DINO or e.row() == r.id or e.flags & (sp.DEAD | sp.CARRIED) != 0) continue;
        const w = &b.plans[e.row()].wild;
        if (w.species != r.plan.wild.species or w.airborne) continue;
        const other = b.kernel.dinoRow(e.row());
        if (park.animals.hyp(d.x - other.x, d.z - other.z) > 25 or r.g.regionOf(other.x, other.z) != r.region) continue;
        switch (ai.state(other)) {
            .watch => return false,
            .eat, .drink, .doze, .wallow => busy = true,
            else => {},
        }
    }
    return busy;
}

fn stop(r: *Routine, errand: Errand, at: i32) void {
    const p = r.plan;
    switch (errand) {
        .mud => ai.pause(p, r.d, .wallow, r.rng.range(10, 18)),
        .dust => ai.pause(p, r.d, .wallow, r.rng.range(6, 10)),
        .bask => ai.pause(p, r.d, .bask, r.rng.range(25, 45)),
        .crowd => {
            ai.pause(p, r.d, .watch, r.rng.range(7, 13));
        },
        else => unreachable,
    }
    p.routine.errand = errand;
    p.routine.focus = at;
}

// The forest is passable while walking, but folding the body around a
// trunk or throwing dust inside the trunk looks like a collision. Check
// the projected torso only when choosing a bath, leaving the route alone.
fn clearOfTrees(r: *Routine) bool {
    const d = r.d;
    const m = r.g.m;
    const c = m.cellOf(d.x, d.z);
    if (m.treeAt(c.x, c.z) != 0) return false;
    const sin = @sin(d.heading);
    const cos = @cos(d.heading);
    const side = @max(d.trunk_half, 0.85 * d.girth);
    const reach = @max(@max(d.trunk_front, d.trunk_back), side);
    const steps: i64 = @intFromFloat(@min(6, @ceil((reach + 1.8) / m.cellSize())));
    var dz = -steps;
    while (dz <= steps) : (dz += 1) {
        var dx = -steps;
        while (dx <= steps) : (dx += 1) {
            const tree = m.treeAt(c.x + dx, c.z + dz);
            if (tree == 0) continue;
            const x = (@as(f64, @floatFromInt(c.x + dx)) + 0.5) * m.cellSize() - d.x;
            const z = (@as(f64, @floatFromInt(c.z + dz)) + 0.5) * m.cellSize() - d.z;
            const radius: f64 = if (tree == park.map.TREE_GIANT) 1.8 else 0.9;
            if (@abs(x * cos - z * sin) >= side + radius) continue;
            const along = x * sin + z * cos;
            if (along > -d.trunk_back - radius and along < d.trunk_front + radius) return false;
        }
    }
    return true;
}

// An animal can reach water here without having room to lie down.
// Check the ground at the feet before folding the forelimbs. Dust baths
// need dry ground on both sides, while the mud bath can touch the water.
const bank_grade = 0.42;
fn footing(r: *Routine, dust: bool) bool {
    const d = r.d;
    const m = r.g.m;
    const c = m.cellOf(d.x, d.z);
    const grade = if (dust) @as(f64, 0.32) else bank_grade;
    if (!m.inBounds(c.x, c.z) or m.cellSlope(c.x, c.z) > grade * m.cellSize()) return false;
    const radius = std.math.clamp(d.girth, 0.5, 2.5);
    const y = m.roadY(d.x, d.z);
    for ([_][2]f64{ .{ -1, 0 }, .{ 1, 0 }, .{ 0, -1 }, .{ 0, 1 } }) |axis| {
        const x = d.x + axis[0] * radius;
        const z = d.z + axis[1] * radius;
        const cell = m.cellOf(x, z);
        if (!m.inBounds(cell.x, cell.z) or (dust and m.isWater(cell.x, cell.z)) or
            @abs(m.roadY(x, z) - y) > grade * radius) return false;
    }
    return (!dust or !m.isWater(c.x, c.z)) and clearOfTrees(r);
}

pub fn arrive(r: *Routine) bool {
    const activity = r.plan.routine.errand;
    switch (activity) {
        .mud, .bask => {
            const edge = r.drinkingEdge();
            if (edge < 0 or !footing(r, false)) return false;
            if (activity == .mud and !r.g.mudBank(r.d.x, r.d.z, edge)) return false;
            stop(r, activity, @intCast(edge));
        },
        .crowd => {
            if (r.plan.routine.focus < 0) return false;
            stop(r, activity, r.plan.routine.focus);
        },
        else => return false,
    }
    return true;
}

fn bank(r: *Routine, errand: Errand) !bool {
    const edge = r.drinkingEdge();
    if (edge >= 0 and footing(r, false) and (errand != .mud or r.g.mudBank(r.d.x, r.d.z, edge))) {
        r.plan.routine.errand = errand;
        return arrive(r);
    }
    var shapes: [3]park.map.Shape = undefined;
    var refused: [8]i64 = undefined;
    for (&refused, r.plan.refused) |*to, from| to.* = from;
    const goal = r.turn.batch.kernel.bank(.{
        .x = r.d.x,
        .z = r.d.z,
        .region = r.region,
        .body = ai.straightBody(r.d, &shapes),
        .refused = &refused,
        .rest_grade = bank_grade,
        .mud = errand == .mud,
        .reach = r.g.cell() * @as(f64, if (errand == .bask) 24 else 18),
    });
    if (goal < 0 or !try r.routeTo(@intCast(goal), .wander)) return false;
    r.plan.routine.errand = errand;
    return true;
}

fn bath(r: *Routine) !bool {
    const d = r.d;
    const bulk: f64 = r.turn.batch.ecology.species[r.plan.wild.species].bulk;
    if (!d.has(sp.CARNIVORE) and bulk >= 1 and bulk < 2 and try bank(r, .mud)) return true;
    const m = r.g.m;
    const here = m.cellOf(d.x, d.z);
    if (bulk * (0.4 + 0.6 * d.growth) >= 2 or m.isVisitorCell(here.x, here.z) or
        m.isTrack(here.x, here.z) or m.isRoad(here.x, here.z) or !footing(r, true)) return false;
    stop(r, .dust, -1);
    return true;
}

// Sample a different stable window per visit, like the viewer's glance,
// keeping even a packed midway bounded. Only approach on this side of the
// fence, leaving room for the body at the last usable stance.
fn crowd(r: *Routine) !bool {
    const d = r.d;
    if ((d.has(sp.CARNIVORE) and d.hunger < 0.3) or !r.g.isExhibit(r.region)) return false;
    const reg = r.turn.guests orelse return false;
    const total = reg.slots(.guest);
    if (total == 0) return false;
    const sample = @min(total, 128);
    const offset = @import("dinos.zig").firstDue(park.world.get().tick +% r.id, total);
    var closest: ?*const @import("../simulation/entities.zig").Entity = null;
    var best: f64 = 30 * 30;
    for (0..sample) |i| {
        const row = (offset + i * total / sample) % total;
        const e = reg.read(reg.handle(.guest, row) orelse continue).?;
        if (!e.visible or e.vehicle != null) continue;
        const dx = d.x - e.x;
        const dz = d.z - e.z;
        const dist = dx * dx + dz * dz;
        if (dist >= best) continue;
        best = dist;
        closest = e;
    }
    const guest = closest orelse return false;
    return approach(r, guest.x, guest.z, @sqrt(best), 1);
}

// Mild interest: half as likely as a walker at the fence, a stop well
// short of the glass, and only where the floor is in sight. The dome
// sits inside the exhibit, so the walk can end anywhere around it.
const dome_share = 0.5;
const dome_reach = 32;
const dome_standoff = 7;

fn dome(r: *Routine) !bool {
    const d = r.d;
    if ((d.has(sp.CARNIVORE) and d.hunger < 0.3) or !r.g.isExhibit(r.region)) return false;
    const map = &park.world.get().map;
    const eye = d.y + @import("../wildlife/wild_water.zig").head(r.plan, d);
    const point = @import("../visitors/visitor_viewing.zig").point;
    var closest: ?@import("../buildings/dome_guests.zig").Spot = null;
    var best: f64 = dome_reach;
    for (r.turn.domes) |spot| {
        const gap = park.animals.hyp(spot.x - d.x, spot.z - d.z);
        if (gap >= best or map.sight(point(d.x, eye, d.z), point(spot.x, spot.y, spot.z)) < 0.5) continue;
        best = gap;
        closest = spot;
    }
    const spot = closest orelse return false;
    if (best <= dome_standoff) {
        const m = r.g.m;
        const c = m.cellOf(spot.x, spot.z);
        if (!m.inBounds(c.x, c.z)) return false;
        stop(r, .crowd, @intCast(m.index(c.x, c.z)));
        return true;
    }
    return approach(r, spot.x, spot.z, best, (best - dome_standoff) / best);
}

/// Walk toward the point and watch it, covering `share` of the way or
/// stopping at the fence. Stay in the region and keep to cells the body
/// can stand on facing forward.
fn approach(r: *Routine, x: f64, z: f64, gap: f64, share: f64) !bool {
    const d = r.d;
    const m = r.g.m;
    const target = m.cellOf(x, z);
    if (!m.inBounds(target.x, target.z)) return false;
    const at: i32 = @intCast(m.index(target.x, target.z));
    const here = m.cellOf(d.x, d.z);
    var last = here;
    var dest = here;
    const steps: usize = @max(1, @as(usize, @intFromFloat(@ceil(gap * share * 1.5 / r.g.cell()))));
    for (1..steps + 1) |i| {
        const t = share * @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(steps));
        const c = m.cellOf(std.math.lerp(d.x, x, t), std.math.lerp(d.z, z, t));
        if (last.eql(c)) continue;
        if (m.regionOf(c.x, c.z) != r.region or !m.canStep(last.x, last.z, c.x, c.z)) break;
        last = c;
        const goal: i32 = @intCast(m.index(c.x, c.z));
        if (!r.refuses(goal) and r.stance(goal) == .forward) dest = c;
    }
    if (@abs(dest.x - here.x) <= 1 and @abs(dest.z - here.z) <= 1) {
        stop(r, .crowd, at);
    } else {
        if (!try r.routeTo(@intCast(m.index(dest.x, dest.z)), .wander)) return false;
        r.plan.routine.errand = .crowd;
        r.plan.routine.focus = at;
    }
    return true;
}

/// Once a ranger has the order, meet the jeep in the open. Never walk
/// across an exhibit boundary or into a pond just to make room. If a pen
/// is too small, treatment can still finish from inside the exhibit.
pub fn patient(r: *Routine, thinking: bool) !bool {
    const p = r.plan;
    const d = r.d;
    if (p.ranger_tick == 0 or p.ranger_tick != park.world.get().tick) {
        if (p.routine.errand == .ranger) ai.pause(p, d, .idle, 0);
        return false;
    }
    if (d.has(sp.CARNIVORE) or d.hunger >= 0.85 or d.thirst >= 0.85) return false;
    switch (ai.state(d)) {
        .idle, .watch, .wander, .patrol, .follow, .doze, .investigate, .to_rest => {},
        else => return false,
    }
    if (p.routine.errand == .ranger) {
        if (p.route.empty() and ai.state(d) != .watch) {
            ai.pause(p, d, .watch, 0);
            p.routine.errand = .ranger;
        }
        return true;
    }
    if (!thinking) return false;
    var fences: park.map.Fences = .{};
    const m = r.g.m;
    m.gatherFences(d.x, d.z, d.x, d.z, 8, park.map.BODY_ALL, &fences);
    var nearest: f64 = 8;
    var heading: f64 = 0;
    for (fences.edges[0..fences.n]) |edge| {
        const vertical = edge & (1 << 24) != 0;
        const x = r.g.cell() * (@as(f64, @floatFromInt(edge & 4095)) + @as(f64, if (vertical) 0 else 0.5));
        const z = r.g.cell() * (@as(f64, @floatFromInt((edge >> 12) & 4095)) + @as(f64, if (vertical) 0.5 else 0));
        const gap = park.animals.hyp(x - d.x, z - d.z);
        if (gap >= nearest) continue;
        nearest = gap;
        heading = std.math.atan2(d.x - x, d.z - z);
    }
    if (nearest < 8) {
        if (r.turn.searches == 0) return false;
        const here = m.cellOf(d.x, d.z);
        for ([_]f64{ 7, 4, 2 }) |dist| {
            for ([_]f64{ 0, 0.8, -0.8 }) |turn| {
                const x = here.x + @as(i64, @intFromFloat(@round(@sin(heading + turn) * dist)));
                const z = here.z + @as(i64, @intFromFloat(@round(@cos(heading + turn) * dist)));
                if (m.regionOf(x, z) != r.region) continue;
                const goal: i32 = @intCast(m.index(x, z));
                if (r.stance(goal) == .none or !try r.routeTo(goal, .wander)) continue;
                p.routine.errand = .ranger;
                return true;
            }
        }
    }
    ai.pause(p, d, .watch, 0);
    p.routine.errand = .ranger;
    return true;
}
