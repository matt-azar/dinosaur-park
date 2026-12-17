//! Targets are saved as positions and generation-checked handles. A
//! moving target may be sold or removed before the next decision tick.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const Edge = @import("../../world/edit_fence.zig").Edge;
const Handle = @import("../simulation/entities.zig").Handle;
const incident = @import("plot_incident.zig");
const Moby = @import("moby.zig").Moby;
const HZ = @import("../../integration/clock.zig").HZ;

pub const Goal = struct {
    x: f64 = 0,
    z: f64 = 0,
    kind: enum { open, home, prey, building, pen, fence, guests, hq } = .open,
    prey: ?Handle = null,
    lot: u32 = 0,
    pen: i32 = -1,
    pub fn distance(g: Goal, m: *const Moby) f64 {
        return sq(g.x - m.x, g.z - m.z);
    }
};
fn sq(dx: f64, dz: f64) f64 {
    return dx * dx + dz * dz;
}
pub fn rex(s: *const Sim, slot: usize) bool {
    const idx = s.population.?.herd.plans[slot].wild.species;
    return std.mem.eql(u8, s.catalog.?.data().species[idx].id, "tyrannosaurus");
}
fn place(s: *const Sim, e: @import("../buildings/building_records.zig").Entry) Goal {
    const size = e.size(s.catalog.?.data());
    const cell = park.world.get().map.cellSize();
    const x = cell * (@as(f64, @floatFromInt(e.site.x)) + @as(f64, @floatFromInt(size[0])) * 0.5);
    const z = cell * (@as(f64, @floatFromInt(e.site.z)) + @as(f64, @floatFromInt(size[1])) * 0.5);
    return .{ .kind = if (e.definition(s.catalog.?.data()).kind == .hq) .hq else .building, .x = x, .z = z, .lot = e.id };
}
pub fn headquarters(s: *const Sim) ?Goal {
    for (s.buildings.rows.items) |e| if (e.definition(s.catalog.?.data()).kind == .hq) return place(s, e);
    return null;
}

pub fn origin(s: *const Sim) ?Goal {
    const m = &park.world.get().map;
    const h = &s.population.?.herd;
    var rng = park.world.get().random(s.story.moby.visits, 0x6d6f626f);
    var best: f64 = -1;
    var choice: ?Goal = null;
    for (0..300) |_| {
        const x: i64 = @intCast(4 + rng.below(@intCast(m.n - 8)));
        const z: i64 = @intCast(4 + rng.below(@intCast(m.n - 8)));
        if (m.isWater(x, z) or m.isBuilt(x, z)) continue;
        const p = m.cellCenter(x, z);
        var near: f64 = std.math.inf(f64);
        if (@import("story.zig").pos(m.gate[0])) |gate| near = sq(gate[0] - p.x, gate[1] - p.z);
        for (s.buildings.rows.items) |e| {
            const b = place(s, e);
            near = @min(near, sq(b.x - p.x, b.z - p.z));
            if (near <= best) break;
        }
        if (near <= best) continue;
        for (h.kernel.d_live, 0..) |live, i| {
            if (live == 0) continue;
            const d = h.kernel.dinoRow(i);
            if (d.has(park.spatial.DEAD)) continue;
            near = @min(near, sq(d.x - p.x, d.z - p.z));
            if (near <= best) break;
        }
        if (near <= best) continue;
        best = near;
        choice = .{ .x = p.x, .z = p.z };
    }
    return choice;
}

fn randomPlace(s: *const Sim, rng: *park.rng.Rng, radius: f64) Goal {
    const map = &park.world.get().map;
    const limit = @as(f64, @floatFromInt(map.n)) * map.cellSize() - 4;
    var x: f64 = 0;
    var z: f64 = 0;
    var count: f64 = 0;
    for (s.buildings.rows.items) |e| {
        const p = place(s, e);
        x += p.x;
        z += p.z;
        count += 1;
    }
    if (count == 0) {
        x = limit * 0.5;
        z = limit * 0.5;
        count = 1;
    }
    return .{ .x = std.math.clamp(x / count + rng.range(-radius, radius), 4, limit), .z = std.math.clamp(z / count + rng.range(-radius, radius), 4, limit) };
}
fn animal(s: *const Sim, prey: Handle) ?Goal {
    const h = &s.population.?.herd;
    if (prey.kind != .dinosaur or !s.population.?.registry.contains(prey)) return null;
    const d = h.kernel.dinoRow(prey.index);
    if (d.has(park.spatial.DEAD | park.spatial.CARRIED)) return null;
    return .{ .kind = .prey, .x = d.x, .z = d.z, .prey = prey };
}
fn choose(s: *Sim, rng: *park.rng.Rng) Goal {
    const m = &s.story.moby;
    const h = &s.population.?.herd;
    var nearest: ?Goal = null;
    var pen: ?Goal = null;
    var tried: [16]i32 = undefined;
    var n: usize = 0;
    for (h.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const handle = s.population.?.registry.handle(.dinosaur, i) orelse continue;
        const entry = animal(s, handle) orelse continue;
        if (!rex(s, i)) {
            if (nearest == null or nearest.?.distance(m) > entry.distance(m)) nearest = entry;
            continue;
        }
        if (h.plans[i].wild.loose) continue;
        const r = @import("../visitors/exhibits.zig").regionOf(h, i);
        if (r < 0 or n == tried.len or std.mem.findScalar(i32, tried[0..n], r) != null or std.mem.findScalar(i32, m.opened[0..m.freed], r) != null) continue;
        tried[n] = r;
        n += 1;
        var border = incident.Border{ .region = r };
        while (border.next()) |edge| {
            const point = incident.point(edge);
            const goal = Goal{ .kind = .pen, .x = point[0], .z = point[1], .pen = r };
            if (pen == null or pen.?.distance(m) > goal.distance(m)) pen = goal;
        }
    }
    if (pen != null and m.freed < m.opened.len) return pen.?;
    var choices: [6]Goal = undefined;
    n = 0;
    if (m.dinosaurs < m.dino_cap and nearest != null) {
        choices[n] = nearest.?;
        choices[n + 1] = nearest.?;
        n += 2;
    }
    if (m.buildings < 5) {
        var selected: ?Goal = null;
        var k: u64 = 0;
        for (s.buildings.rows.items) |e| {
            if (e.broken or !e.canBreak(s.catalog.?.data()) or e.ready > s.time.tick) continue;
            k += 1;
            if (rng.below(k) == 0) selected = place(s, e);
        }
        if (selected) |target| {
            choices[n] = target;
            choices[n + 1] = target;
            n += 2;
        }
    }
    if (m.guests < 8 and s.visits.parties.items.len > 0) {
        const party = s.visits.parties.items[@intCast(rng.below(s.visits.parties.items.len))];
        const row = party.members[0].row(&s.visitors);
        choices[n] = .{ .kind = .guests, .x = row[park.guests.SX], .z = row[park.guests.SZ] };
        n += 1;
    }
    const index: usize = @intCast(rng.below(n + 1));
    if (index < n) return choices[index];
    var border = incident.Border{ .region = -1 };
    var target: ?Edge = null;
    var k: u64 = 0;
    while (border.next()) |e| {
        k += 1;
        if (rng.below(k) == 0) target = e;
    }
    if (target) |e| {
        const p = incident.point(e);
        return .{ .x = p[0], .z = p[1], .kind = .fence };
    }
    return randomPlace(s, rng, 30);
}

pub fn pick(s: *Sim) void {
    const m = &s.story.moby;
    var rng = park.world.get().random(m.visits, 0x72616765);
    m.goal = choose(s, &rng);
    if (m.goal.distance(m) < 9) m.goal = randomPlace(s, &rng, 40);
}
pub fn follow(s: *Sim) void {
    const m = &s.story.moby;
    if (m.goal.prey) |prey| m.goal = animal(s, prey) orelse {
        pick(s);
        return;
    };
    if (m.goal.lot != 0) {
        const lot = s.buildings.get(m.goal.lot) orelse return pick(s);
        if (lot.broken) return pick(s);
        m.goal = place(s, lot);
    }
}

pub fn move(m: *Moby) void {
    const grid = &park.world.get().map;
    const edge = @as(f64, @floatFromInt(grid.n)) * grid.cellSize() - 4;
    const dt = @as(f64, 1) / HZ;
    const want = std.math.atan2(m.goal.x - m.x, m.goal.z - m.z);
    const off = @mod(want - m.yaw + std.math.pi, 2 * std.math.pi) - std.math.pi;
    m.yaw += std.math.clamp(off, -1.1 * dt, 1.1 * dt);
    const speed: f64 = if (m.mode == .leaving and m.health > 0) 8.25 else 11;
    const top = speed * std.math.clamp(1.2 - @abs(off), 0.25, 1) * (if (m.limping) @as(f64, 0.8) else 1);
    m.speed += std.math.clamp(top - m.speed, -9 * dt, 9 * dt);
    m.x = std.math.clamp(m.x + @sin(m.yaw) * m.speed * dt, 4, edge);
    m.z = std.math.clamp(m.z + @cos(m.yaw) * m.speed * dt, 4, edge);
}
