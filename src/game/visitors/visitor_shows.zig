//! Exhibit walks and short diversions for shows. The decision uses the
//! same display cards and sight lines as attendance and the exit survey.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const records = @import("visitor_records.zig");
const arrivals = @import("visitor_arrivals.zig");
const decisions = @import("visitor_decisions.zig");
const exhibits = @import("exhibits.zig");
const viewing = @import("visitor_viewing.zig");
const people = @import("visitor_people.zig");
const g = park.guests;
const Party = records.Party;
const HZ = @import("../../integration/clock.zig").HZ;

pub const Visit = struct {
    slot: u16,
    number: u32,
    cell: i32,
    chosen: u64,
    until: u64 = 0,

    pub fn validate(self: Visit, now: u64) !void {
        const n = park.world.get().map.n;
        if (self.slot >= @import("../dinosaurs/dinos.zig").max_slots or self.cell < 0 or self.cell >= n * n or
            self.chosen > now or self.until > now + 30 * HZ) return error.InvalidShow;
    }

    fn live(self: Visit, s: *const Simulation) bool {
        const herd = &s.population.?.herd;
        return exhibits.onDisplay(s, self.slot) and herd.kernel.dinoRow(self.slot).number == @as(f64, @floatFromInt(self.number)) and exhibits.spectacle(herd, self.slot) != null;
    }
};

pub fn lean(p: *const Party, taste: arrivals.Taste) f64 {
    var n: u8 = 0;
    for (p.members[0..p.size]) |m| n += @intFromBool(m.taste == taste);
    return @as(f64, @floatFromInt(n)) / @as(f64, @floatFromInt(p.size));
}

pub fn distanceCost(s: *const Simulation, p: *const Party) f64 {
    const day = @import("../economy/economy.zig").dayTicks(s.catalog.?.data());
    return if ((p.through -| s.time.tick) < day / 5) 0.008 else 0.004;
}

fn spot(s: *Simulation, slot: usize, rng: *park.rng.Rng) ?i32 {
    const map = &park.world.get().map;
    const herd = &s.population.?.herd;
    const d = herd.kernel.dinoRow(slot);
    const head = viewing.headPoint(s.catalog.?.data(), herd, slot) orelse return null;
    const tile = map.cellOf(d.x, d.z);
    var best: ?i32 = null;
    var high: f64 = -std.math.inf(f64);
    // A platform is attractive if there is one. Also sample paths on
    // different sides, preferring a clear look over the nearest trees.
    const loads = s.visits.loads.items;
    for (0..loads.len + 3) |i| {
        const platform = i < loads.len;
        const at = if (platform) blk: {
            if (loads[i].door < 0 or s.buildings.rows.items[i].definition(s.catalog.?.data()).kind != .viewing) continue;
            break :blk loads[i].door;
        } else blk: {
            const x = std.math.clamp(tile.x + @as(i64, @intCast(rng.below(11))) - 5, 0, map.n - 1);
            const z = std.math.clamp(tile.z + @as(i64, @intCast(rng.below(11))) - 5, 0, map.n - 1);
            const mid: i32 = @intCast(map.index(x, z));
            break :blk s.visits.graph.nearest(mid, 20) orelse continue;
        };
        const pos = map.cellCenter(@mod(at, map.n), @divTrunc(at, map.n));
        const dx = pos.x - d.x;
        const dz = pos.z - d.z;
        const r: f64 = if (platform) 40 else 32;
        if (dx * dx + dz * dz > r * r or decisions.distanceTo(s, at) == null) continue;
        const sight = map.sight(viewing.point(pos.x, pos.y + 1.6, pos.z), head);
        const score = sight + (if (platform) @as(f64, 0.35) else 0) + rng.float() * 0.15 - s.visits.outings.cost(at);
        if (score > high) {
            high = score;
            best = at;
        }
    }
    return best;
}

fn pressing(s: *Simulation, p: *const Party) bool {
    for (p.members[0..p.size]) |m| {
        const row = m.row(&s.visitors);
        if (row[g.HUNGER] > 0.65 or row[g.THIRST] > 0.62 or row[g.BLADDER] > 0.62 or row[g.ENERGY] < 0.25) return true;
    }
    return false;
}

pub fn diversion(s: *Simulation, p: *Party) ?records.Plan {
    if (s.visits.exhibits.shows.items.len == 0 or s.visits.exposure.rain > 0 or s.time.tick >= p.through or p.interrupted != null or
        !s.buildings.open or (s.time.tick + p.id) % (2 * HZ) != 0) return null;
    const free = if (p.phase == .walking) switch (p.goal.service) {
        .view, .souvenir, .museum, .tour, .play => true,
        else => false,
    } else p.phase == .serving and p.goal.lot == 0;
    if (!free or pressing(s, p)) return null;
    const herd = &s.population.?.herd;
    const n = s.visits.feedback.note(p.leader().index);
    if (n.show) |previous| {
        if (previous.cell == p.goal.cell and (previous.until == 0 or previous.until > s.time.tick)) return null;
    }
    const r = p.members[0].row(&s.visitors);
    var closest: f64 = 60 * 60;
    var target: ?u16 = null;
    for (s.visits.exhibits.shows.items) |slot| {
        if (!exhibits.onDisplay(s, slot) or exhibits.spectacle(herd, slot) == null) continue;
        const d = herd.kernel.dinoRow(slot);
        const dx = d.x - r[g.SX];
        const dz = d.z - r[g.SZ];
        const dist = dx * dx + dz * dz;
        if (dist >= closest) continue;
        const id: u32 = @intFromFloat(d.number);
        if (n.recent(id, s.time.tick)) continue;
        if (n.show) |prev| if (prev.number == id and s.time.tick - prev.chosen < 90 * HZ) continue;
        closest = dist;
        target = slot;
    }
    const slot = target orelse return null;
    const cell = people.cell(s, p);
    s.visits.graph.search(cell, .guest);
    var rng = park.world.get().random(p.id, 0x73686f77);
    const at = spot(s, slot, &rng) orelse return null;
    if (s.visits.outings.cost(at) > 0.6) return null;
    n.show = .{ .slot = slot, .number = @intFromFloat(herd.kernel.dinoRow(slot).number), .cell = at, .chosen = s.time.tick };
    return .{ .cell = at };
}

pub fn begin(s: *Simulation, p: *Party) ?u32 {
    const n = s.visits.feedback.note(p.leader().index);
    const show = if (n.show) |*v| v else return null;
    if (show.cell != p.goal.cell or show.until != 0 or !show.live(s)) return null;
    show.until = s.time.tick + 30 * HZ;
    var rng = park.world.get().random(p.id, 0x7761746368);
    return @intFromFloat(@ceil(rng.range(10, 16) * HZ));
}

pub fn extend(s: *Simulation, p: *Party) void {
    if (p.phase != .serving or p.goal.lot != 0 or p.due > s.time.tick + 2 * HZ) return;
    const n = s.visits.feedback.note(p.leader().index);
    const show = n.show orelse return;
    if (show.cell == p.goal.cell and show.until > p.due and show.live(s) and !pressing(s, p) and s.visits.exposure.rain == 0) {
        p.due = @min(show.until, p.due + 3 * HZ);
        for (p.people()) |m| m.row(&s.visitors)[g.WAIT] = @as(f64, @floatFromInt(p.due - s.time.tick)) / HZ;
    }
}

/// Five animals plus at most two putting on a show. Individual tastes
/// contribute in proportion to the party, including the children.
pub fn destination(s: *Simulation, p: *Party, rng: *park.rng.Rng) ?records.Plan {
    const herd = &s.population.?.herd;
    if (herd.slots == 0) return null;
    const thrill = lean(p, .thrill);
    const nature = lean(p, .nature);
    if (rng.float() >= 0.8 - 0.15 * nature + 0.05 * thrill) return null;
    const shows = s.visits.exhibits.shows.items;
    const picks = @min(5, herd.slots);
    var high: f64 = -std.math.inf(f64);
    var best: ?i32 = null;
    const data = s.catalog.?.data();
    for (0..picks + @min(2, shows.len)) |i| {
        const slot: usize = if (i < picks) @intCast(rng.below(herd.slots)) else shows[@intCast(rng.below(shows.len))];
        if (!exhibits.onDisplay(s, slot)) continue;
        const species = arrivals.speciesIndex(data, herd.plans[slot].growth) orelse continue;
        const d = herd.kernel.dinoRow(slot);
        const at = spot(s, slot, rng) orelse continue;
        const steps = decisions.distanceTo(s, at) orelse continue;
        const metres = @as(f64, @floatFromInt(steps)) * park.world.get().map.cellSize();
        var score = 0.3 * arrivals.wow(&data.species[species], d) + rng.float() * 0.4;
        score -= metres * distanceCost(s, p) + s.visits.outings.cost(at);
        if (!p.hasSeen(species)) score += 1.5 + 0.5 * lean(p, .learner);
        score += 0.2 * (if (d.has(park.spatial.CARNIVORE)) thrill else nature);
        if (d.age < 2 and d.growth < 1) score += 0.25 * lean(p, .family);
        score += 0.6 * (viewing.appearance(herd, slot) - 1);
        if (exhibits.spectacle(herd, slot) != null) score += 0.6;
        if (score > high) {
            best = at;
            high = score;
        }
    }
    return if (best) |at| .{ .cell = at } else null;
}
