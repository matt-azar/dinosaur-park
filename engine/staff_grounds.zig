//! Gardening is an open-ground job. The shed itself needs no paved door.
//! Score maintenance by neglect and distance. Only after the paths and
//! gardens are tidy can a crew spend time cutting neighboring verges.
const std = @import("std");
const park = @import("park");
const Simulation = @import("simulation.zig").Simulation;
const services = @import("services.zig");
const records = @import("operation_records.zig");
const walk = @import("staff_walk.zig");
const site = @import("building_site.zig");
const radius = 40;
const Allocator = std.mem.Allocator;

const Block = enum(u8) { remote, verge, path };
pub const Cache = struct {
    version: ?u64 = null,
    blocks: []Block = &.{},
    route: @import("routes.zig").Search = .{},

    pub fn deinit(self: *Cache, a: Allocator) void {
        a.free(self.blocks);
        self.route.deinit();
    }

    fn ensure(self: *Cache, s: *Simulation) !void {
        if (self.version == s.input.graph_version) return;
        const m = &park.world.get().map;
        const side = m.upkeep.blocks;
        self.blocks = try s.allocator.realloc(self.blocks, @intCast(side * side));
        @memset(self.blocks, .remote);
        for (m.flags, 0..) |bits, i| {
            if (bits & park.map.PATH == 0) continue;
            self.blocks[@intCast(services.blockOf(@intCast(i)))] = .path;
        }
        for (self.blocks, 0..) |kind, i| {
            if (kind != .path) continue;
            const x = @mod(@as(i64, @intCast(i)), side);
            const z = @divTrunc(@as(i64, @intCast(i)), side);
            var bz = @max(0, z - 1);
            while (bz <= @min(side - 1, z + 1)) : (bz += 1) {
                var bx = @max(0, x - 1);
                while (bx <= @min(side - 1, x + 1)) : (bx += 1) {
                    const v = &self.blocks[@intCast(bz * side + bx)];
                    if (v.* == .remote) v.* = .verge;
                }
            }
        }
        self.version = s.input.graph_version;
    }
};

/// The native open-ground path follows continuous dry land, including
/// fences and the corner checks on a diagonal. This also lets a relief
/// worker find a gardener who is already out on the grass.
pub fn plan(s: *Simulation, path: *walk.Path, from: i32, to: i32) !bool {
    if (from < 0 or to < 0) return false;
    const m = &park.world.get().map;
    const route = &s.ops.services.grounds.route;
    const cells = try route.find(m, .dinosaur, from, to, 1);
    if (cells.len == 0) return false;
    try path.set(s.allocator, cells);
    return true;
}

fn safe(s: *const Simulation, region: i32) bool {
    if (region < 0) return false;
    const m = &park.world.get().map;
    if (!m.isExhibit(region)) return true;
    const herd = &s.population.?.herd;
    for (herd.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = herd.kernel.dinoRow(i);
        if (d.has(park.spatial.DEAD | park.spatial.GONE | park.spatial.CARRIED)) continue;
        const c = m.cellOf(d.x, d.z);
        const home = herd.plans[i].home;
        const r = if (m.isWater(c.x, c.z) and home >= 0) m.region[@intCast(home)] else m.regionAt(c.x, c.z);
        if (region == r) return false;
    }
    return true;
}

fn distance(dx: i64, dz: i64) f64 {
    return @sqrt(@as(f64, @floatFromInt(dx * dx + dz * dz)));
}

// Prefer open grass near the center of this block. A public path is
// the fallback when a dense row of shops leaves too little open space.
fn mowCell(m: *const park.map.Map, x0: i64, z0: i64, region: i32) ?i32 {
    const span = m.upkeep.block_size;
    const half = @divTrunc(span, 2);
    var best: ?i32 = null;
    var score: i64 = std.math.maxInt(i64);
    var z = z0;
    while (z < @min(z0 + span, m.n)) : (z += 1) {
        var x = x0;
        while (x < @min(x0 + span, m.n)) : (x += 1) {
            const at = m.index(x, z);
            if (m.region[at] != region or !m.isWalkable(x, z)) continue;
            const path = m.flags[at] & park.map.PATH != 0;
            if (path) {
                if (!m.isVisitorCell(x, z)) continue;
            } else if (m.flags[at] & (park.map.WATER | park.map.ROAD | park.map.TRACK) != 0 or m.bridge[at] != 0) continue;
            const dx = x - x0 - half;
            const dz = z - z0 - half;
            const d = dx * dx + dz * dz + if (path) span * span else 0;
            if (d >= score) continue;
            score = d;
            best = @intCast(at);
        }
    }
    return best;
}

fn pending(s: *const Simulation, task: records.Task, id: i64) bool {
    for (s.ops.actors.items) |*a| {
        const job = a.duty.job;
        if (job.task != task) continue;
        if (task == .mow) {
            if (services.blockOf(job.cell) == id) return true;
        } else if (job.lot == id) return true;
    }
    return false;
}

pub fn choose(s: *Simulation, a: *records.Actor, from: i32) !?records.Assignment {
    if (from < 0) return null;
    const m = &park.world.get().map;
    m.settle();
    const region = m.region[@intCast(from)];
    if (!safe(s, region)) return null;
    const post = s.buildings.get(a.duty.post.lot) orelse return null;
    const cache = &s.ops.services.grounds;
    try cache.ensure(s);
    const x = @mod(from, m.n);
    const z = @divTrunc(from, m.n);
    const data = s.catalog.?.data();
    var best: ?records.Assignment = null;
    var best_score: f64 = 0;
    for (s.buildings.rows.items) |lot| {
        const b = lot.definition(data);
        if (!b.tend or lot.ready > s.time.tick or
            distance(@as(i64, lot.site.x) - post.site.x, @as(i64, lot.site.z) - post.site.z) > radius) continue;
        const care = services.gardenCare(s, lot.id);
        if (care >= 0.7 or pending(s, .tend, lot.id)) continue;
        const door = site.access(m, b, lot.site);
        if (door < 0 or m.region[@intCast(door)] != region) continue;
        const score = 1.4 - care - distance(@mod(door, m.n) - x, @divTrunc(door, m.n) - z) * 0.004;
        if (score <= best_score) continue;
        best_score = score;
        best = .{ .task = .tend, .cell = door, .lot = lot.id };
    }
    const clock = services.growingClock(s);
    const span = m.upkeep.block_size;
    const half = @divTrunc(span, 2);
    const side = m.upkeep.blocks;
    const shed_x = @divTrunc(@as(i64, post.site.x), span);
    const shed_z = @divTrunc(@as(i64, post.site.z), span);
    const reach = @divTrunc(radius, span);
    for ([_]Block{ .path, .verge }) |kind| {
        if (kind == .verge and best != null) break;
        const min_length: f64 = if (kind == .path) 0.35 else 0.5;
        var bz = @max(0, shed_z - reach);
        while (bz <= @min(side - 1, shed_z + reach)) : (bz += 1) {
            var bx = @max(0, shed_x - reach);
            while (bx <= @min(side - 1, shed_x + reach)) : (bx += 1) {
                const block = bz * side + bx;
                if (cache.blocks[@intCast(block)] != kind) continue;
                const len = m.upkeep.length(block, clock);
                if (len < min_length) continue;
                const score = len - distance(bx * span + half - x, bz * span + half - z) * 0.004;
                if (score <= best_score or pending(s, .mow, block)) continue;
                const cell = mowCell(m, bx * span, bz * span, region) orelse continue;
                best = .{ .task = .mow, .cell = cell };
                best_score = score;
            }
        }
    }
    const job = best orelse return null;
    if (!try plan(s, &a.path, from, job.cell)) return null;
    return job;
}

pub fn finish(s: *Simulation, d: *records.Duty) !bool {
    const m = &park.world.get().map;
    m.settle();
    if (!safe(s, m.region[@intCast(d.job.cell)])) return false;
    if (d.job.task == .mow) {
        try services.mow(s, d.job.cell);
    } else {
        const lot = s.buildings.get(d.job.lot) orelse return false;
        if (!lot.definition(s.catalog.?.data()).tend or lot.ready > s.time.tick) return false;
        (try s.ops.services.record(s.allocator, lot.id)).tended = s.time.tick;
        s.ops.stats.tended += 1;
    }
    s.events.emit(.{ .kind = .grounds, .tick = s.time.tick, .subject = d.person, .value = if (d.job.task == .mow) services.blockOf(d.job.cell) else d.job.lot, .detail = @tagName(d.job.task) });
    return true;
}
