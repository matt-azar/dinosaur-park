//! WaterHabitat. The walker takes the animal to dry ground at the edge.
//! The same swept body and saved waypoint list then serve in the water.
const std = @import("std");
const drinking = @import("../dinosaurs/drinking.zig");
const park = @import("park");
const tm = park.timers;
const Behavior = @import("../dinosaurs/behavior.zig");
const Routine = Behavior.Routine;
const state = Behavior.state;
const pause = Behavior.pause;
const safe = @import("../dinosaurs/safe_prey.zig");
const fish = @import("fishery.zig");
const hunting = @import("../dinosaurs/hunting.zig");
const select = @import("../dinosaurs/hunting_select.zig");
const an = park.animals;
const DS = an.DS;
const Batch = @import("../dinosaurs/dinos.zig").DinoBatch;
const Plan = @import("../dinosaurs/dinos.zig").Plan;
const lurker = @import("lurker.zig");
const chase = @import("../dinosaurs/chase.zig");

pub fn size(p: *const Plan, d: *const an.Dino) f64 {
    return p.growth.scale * p.growth.build * (0.4 + 0.6 * d.growth);
}
// Rest heights of the head joint in the twelve shipped models. The depth
// limit follows the animal's own growth and size variation.
const heads = blk: {
    var table = std.EnumArray(@FieldType(@FieldType(Plan, "wild"), "kind"), f64).initFill(2);
    for (@import("content").rules.profiles) |pr| table.set(@field(@FieldType(@FieldType(Plan, "wild"), "kind"), pr.species), pr.head);
    break :blk table;
};
pub fn head(p: *const Plan, d: *const an.Dino) f64 {
    return size(p, d) * heads.get(p.wild.kind);
}
/// The water animal `id` can cross on an ordinary route (Matt, 2026-12-19:
/// "all animals should be able to route themselves through water they can
/// wade through or swim through"): what it wades on an errand (four fifths
/// of its head's height), any depth if its species swims (`aquatic`), the
/// depth it swims at, and the region it set out from, kept while it is in
/// the water on its way. None for the dead, the carried, a flyer in the air
/// and a park with no species data. Its region is the one it stands in, or
/// in the water the region of its route's goal (saved, and read with the
/// region ids of now). An animal on a water errand (`moving`) or in the
/// water with no route keeps none: it heads back to its bank, as before.
pub fn crossing(b: *const Batch, id: usize) park.map.Wet {
    const p = &b.plans[id];
    const k = b.kernel;
    const d = k.dinoRow(id);
    if (b.ecology.species.len == 0 or p.wild.airborne or d.has(park.spatial.DEAD | park.spatial.CARRIED)) return .{};
    const def = &b.ecology.species[p.wild.species];
    return .{
        .wade = 0.8 * head(p, d),
        .swims = def.aquatic,
        .float = lurker.depth(b, id),
        .sag = lurker.sag(b, id),
        .ashore = lurker.ashore(b, id),
        .region = region: {
            const m = &park.world.get().map;
            const c = m.cellOf(d.x, d.z);
            const here = m.regionOf(c.x, c.z);
            if (here >= 0 or moving(d)) break :region here;
            // A played animal has no goal: in the water it keeps the
            // region the index last gave it, so it lands in its own exhibit.
            if (@as(u32, @intFromFloat(d.dflags)) & park.animals.DF.DF_CONTROLLED != 0 and id < k.dino_region.len) break :region k.dino_region.items[id];
            if (p.route.empty() or p.goal < 0) break :region here;
            break :region m.regionOf(@rem(p.goal, m.n), @divTrunc(p.goal, m.n));
        },
    };
}
fn distance(self: *Routine, cell: i32) f64 {
    const pt = self.center(cell);
    return an.hyp(self.d.x - pt.x, self.d.z - pt.z) / self.g.cell();
}
fn wants(self: *Routine) bool {
    return self.plan.wild.water.poor <= 0 and (self.d.hunger > 0.75 or (self.d.hunger > 0.5 and self.plan.wild.water.balance <= 0));
}
pub fn meal(self: *Routine) !bool {
    const b = self.turn.batch;
    if (b.ecology.species.len == 0 or !wants(self)) return false;
    const def = &b.ecology.species[self.plan.wild.species];
    if (def.aquatic) return swim(self);
    if (!def.fisher or self.d.growth < 0.3) return false;
    const m = self.g.m;
    const info = m.regionInfo(self.region) orelse return false;
    const shore = if (b.kernel.env.reserve) info.fresh else info.shore;
    const reach: f64 = if (def.flies and self.d.growth >= 0.5) 320 else 90;
    var best: f64 = 0.15;
    var landing: i32 = -1;
    var food: i32 = -1;
    const aware = @import("../dinosaurs/explore.zig").Aware.of(b, @import("../dinosaurs/memory.zig").dinosaur(b, self.id), self.d.x, self.d.z);
    for (0..@min(48, shore.len)) |j| {
        const c = shore[if (shore.len <= 48) j else @as(usize, @intCast(self.rng.below(shore.len)))];
        const far = distance(self, c);
        if (far > reach or self.refuses(c)) continue;
        // On foot it fishes only water it knows. From the air it sees them all.
        if (!def.flies and !aware.has(self.center(c).x, self.center(c).z)) continue;
        const x = @rem(c, m.n);
        const z = @divTrunc(c, m.n);
        for (fish.dirs) |dir| {
            const nx = x + dir[0];
            const nz = z + dir[1];
            if (!fish.open(m, x, z, nx, nz) or (b.kernel.env.reserve and m.isSea(nx, nz))) continue;
            const at: i32 = @intCast(m.index(nx, nz));
            var score = fish.prospect(b, at) - far / (reach * 3);
            if (score <= best) continue;
            if (safe.choosy(b, self.d, self.plan)) {
                // It lands where nothing waits for it.
                const pt = self.center(c);
                const cost = safe.around(b, self.id, pt.x, pt.z, null);
                if (!safe.accepts(self.d, cost)) continue;
                score -= 0.3 * @min(1, cost);
                if (score <= best) continue;
            }
            landing = c;
            food = at;
            best = score;
        }
    }
    if (landing < 0 or !try self.routeTo(landing, .to_food)) return false;
    self.plan.wild.food = .fish;
    self.plan.wild.food_cell = food;
    self.plan.wild.water.misses = 0;
    return true;
}

/// A Deinosuchus waiting to re-enter its pool can still rest or drink.
/// Without a pool (or once desperate) it hunts on land like other hunters.
pub fn lurk(self: *Routine) !?bool {
    const b = self.turn.batch;
    if (b.ecology.species.len == 0 or !b.ecology.species[self.plan.wild.species].ambush) return null;
    if (if (b.kernel.env.reserve) @import("../dinosaurs/herd.zig").critical(b, self.d) else self.d.hunger >= 0.75) return null;
    const pool = try fish.pool(b, self.region);
    if (pool.cells.items.len == 0) return null;
    if (self.plan.wild.water.cooldown > 0) return false;
    if (b.kernel.env.reserve and gapTo(self, pool.cells.items) > range(self)) return null;
    return try swim(self);
}

pub fn idle(self: *Routine) !bool {
    const b = self.turn.batch;
    if (b.ecology.species.len == 0 or self.plan.wild.water.cooldown > 0) return false;
    const def = &b.ecology.species[self.plan.wild.species];
    if (def.aquatic) {
        if (self.rng.float() >= @as(f64, if (def.ambush) 0.9 else 0.65)) return false;
        return swim(self);
    }
    if (b.kernel.env.reserve or self.d.growth <= 0.3) return false;
    const time = @mod(b.kernel.pasture.clock / b.kernel.tune.Game_DAY_LENGTH, 1);
    var chance: f64 = def.wade;
    if (time > 0.36 and time < 0.62) chance *= 1.6;
    if (self.d.thirst > 0.3) chance *= 1.5;
    return self.rng.float() < chance and try wade(self);
}

/// Cells to the nearest of these.
fn gapTo(self: *Routine, cells: []const i32) f64 {
    var gap = std.math.inf(f64);
    for (cells) |c| gap = @min(gap, distance(self, c));
    return gap;
}
/// How many cells off, in a straight line, it can walk to and arrive
/// thirsty but well. The way there is seldom straight.
fn range(self: *Routine) f64 {
    const d = self.d;
    const seconds = (0.8 - d.thirst) / @max(1e-6, d.thirst_rate);
    return @max(20, seconds * d.walk / (1.5 * self.g.cell()));
}

fn swim(self: *Routine) !bool {
    const b = self.turn.batch;
    const water = &self.plan.wild.water;
    if (water.cooldown > 0) return false;
    const pool = try fish.pool(b, self.region);
    const cells = pool.cells.items;
    if (cells.len == 0) return wade(self);
    var target = cells[@intCast(self.rng.below(cells.len))];
    if (b.kernel.env.reserve) {
        // It swims in the water it lives by. A hungry one looks for fish as
        // far as it can walk before it needs a drink.
        const reach = range(self);
        const gap = gapTo(self, cells);
        if (gap > reach) return false;
        const alloc = park.storage.host.allocator;
        var within: std.ArrayList(i32) = .empty;
        defer within.deinit(alloc);
        const most = if (wants(self)) reach else gap + 20;
        const explore = @import("../dinosaurs/explore.zig");
        const aware = explore.Aware.of(b, @import("../dinosaurs/memory.zig").dinosaur(b, self.id), self.d.x, self.d.z);
        for (cells) |c| {
            const at = self.center(c);
            if (distance(self, c) <= most and aware.has(at.x, at.z)) try within.append(alloc, c);
        }
        const near = within.items;
        // It knows of no pool (`explore.forWater` finds one once it is dry).
        if (near.len == 0) return false;
        target = if (wants(self)) fish.best(b, near, self.d.x, self.d.z, &self.rng).? else near[@intCast(self.rng.below(near.len))];
    } else if (wants(self)) target = fish.best(b, cells, self.d.x, self.d.z, &self.rng).?;
    const bank = pool.bank(target) orelse return false;
    if (!try self.routeTo(bank, .to_swim)) return false;
    water.wading = false;
    water.version = b.ecology.survey.revision orelse 0;
    water.bank = bank;
    water.target = target;
    return true;
}

// Shallow water reachable within nine steps. The queue is small enough to
// stay on the stack. Its predecessor chain also serves as the return trip.
const Wade = struct {
    cells: [260]i32 = undefined,
    previous: [260]usize = undefined,
    steps: [260]u8 = undefined,
    len: usize = 0,
    fn flood(a: *Wade, m: *park.map.Map, first: i32, limit: f64) void {
        a.cells[0] = first;
        a.previous[0] = 0;
        a.steps[0] = 0;
        a.len = 1;
        var i: usize = 0;
        while (i < a.len) : (i += 1) {
            if (a.steps[i] >= 9) continue;
            const x = @rem(a.cells[i], m.n);
            const z = @divTrunc(a.cells[i], m.n);
            for (fish.dirs) |dir| {
                const nx = x + dir[0];
                const nz = z + dir[1];
                if (!fish.open(m, x, z, nx, nz) or m.levelAt(nx, nz) - m.cellHeight(nx, nz) > limit) continue;
                const cell: i32 = @intCast(m.index(nx, nz));
                if (std.mem.findScalar(i32, a.cells[0..a.len], cell) != null) continue;
                a.cells[a.len] = cell;
                a.previous[a.len] = i;
                a.steps[a.len] = a.steps[i] + 1;
                a.len += 1;
                if (a.len == a.cells.len) return;
            }
        }
    }
};

fn wade(self: *Routine) !bool {
    const m = self.g.m;
    const b = self.turn.batch;
    if (b.kernel.env.reserve or !m.isExhibit(self.region)) return false;
    const info = m.regionInfo(self.region) orelse return false;
    const depth = 0.8 * head(self.plan, self.d);
    var bank: i32 = -1;
    var first: i32 = -1;
    var score: f64 = 900;
    for (info.shore) |c| {
        const far = distance(self, c);
        const cost = far * far * self.rng.range(0.6, 1.4);
        if (cost >= score or self.refuses(c)) continue;
        const x = @rem(c, m.n);
        const z = @divTrunc(c, m.n);
        for (fish.dirs) |dir| {
            const nx = x + dir[0];
            const nz = z + dir[1];
            if (!fish.open(m, x, z, nx, nz) or m.levelAt(nx, nz) - m.cellHeight(nx, nz) > depth) continue;
            first = @intCast(m.index(nx, nz));
            bank = c;
            score = cost;
            break;
        }
    }
    if (first < 0) return false;
    var patch: Wade = .{};
    patch.flood(m, first, depth);
    var company: usize = 0;
    const pos = self.center(bank);
    for (b.kernel.d_live, 0..) |present, i| {
        if (present == 0 or i == self.id or b.plans[i].wild.water.bank < 0) continue;
        const other = self.center(b.plans[i].wild.water.bank);
        if (an.hyp(other.x - pos.x, other.z - pos.z) < 12 * self.g.cell()) company += 1;
    }
    if (company > 0 and patch.len < 10 * (company + 1)) return false;
    var target = first;
    var far: f64 = 0;
    for (0..4) |_| {
        const c = patch.cells[@intCast(self.rng.below(patch.len))];
        const p = self.center(c);
        const dist = an.hyp(pos.x - p.x, pos.z - p.z);
        if (dist > far) {
            target = c;
            far = dist;
        }
    }
    if (!try self.routeTo(bank, .to_swim)) return false;
    const water = &self.plan.wild.water;
    water.wading = true;
    water.version = b.ecology.survey.revision orelse 0;
    water.bank = bank;
    water.first = first;
    water.target = target;
    return true;
}

fn push(self: *Routine, cell: i32) !void {
    const pt = self.center(cell);
    const pts = &self.plan.route.pts;
    const old = pts.len;
    pts.push(.{ .x = @floatCast(pt.x), .z = @floatCast(pt.z) });
    if (pts.len == old) return error.OutOfMemory;
}

// A drinking spot faces the water. A swimmer has to fit facing *out*,
// with space for the tail behind it. Keep a reverse exit for a narrow
// channel where the animal can back out but cannot turn round.
fn lands(self: *Routine, cell: i32, heading: f64, body: []const park.map.Shape) bool {
    if (body.len == 0) return true;
    const m = self.g.m;
    const at = self.center(cell);
    return m.bodyFits(at.x, at.z, heading, body, park.map.BODY_ALL);
}

const Swimmer = struct { x: f64, z: f64, space: f64 };

// WaterHabitat._find_exit. Search from this side of the fence, not from
// the first shore in the pool survey. Store only the resulting waypoints
// in the ordinary saved route, including when a crossing was interrupted.
pub fn findExit(self: *Routine, home: i32) !bool {
    // A group caught along one fence should fan out. Try nearby routes
    // clear of other swimmers first. Never let one close the only exit.
    const d = self.d;
    const k = self.turn.batch.kernel;
    var nearby: [8]Swimmer = undefined;
    var count: usize = 0;
    for (k.d_live, 0..) |present, i| {
        if (present == 0 or i == self.id) continue;
        const other = k.dinoRow(i);
        if (!moving(other) or an.hyp(other.x - d.x, other.z - d.z) > 10) continue;
        const space = @min(1.5 * self.g.cell(), d.girth + other.girth + 1);
        nearby[count] = .{ .x = other.x, .z = other.z, .space = space };
        count += 1;
        if (count == nearby.len) break;
    }
    if (count != 0 and try findBank(self, home, nearby[0..count])) return true;
    return findBank(self, home, &.{});
}

fn findBank(self: *Routine, home: i32, nearby: []const Swimmer) !bool {
    const p = self.plan;
    const d = self.d;
    const g = self.g;
    const m = g.m;
    const here = m.cellOf(d.x, d.z);
    const fresh = self.turn.batch.kernel.env.reserve and !m.isSea(here.x, here.z);
    // A non-swimmer caught in the water (a crossing cut short) wades out.
    const species = self.turn.batch.ecology.species;
    const swims = species.len == 0 or species[p.wild.species].aquatic;
    const wading = p.wild.water.wading or !swims;
    const limit = if (wading) 0.8 * head(p, d) else std.math.inf(f64);
    var shapes: [3]park.map.Shape = undefined;
    const body = Behavior.straightBody(d, &shapes);
    var current: [3]park.map.Shape = undefined;
    const pose = an.Animals.bodyOf(d, &current);
    const alloc = park.storage.host.allocator;
    var pool: std.array_hash_map.Auto(i32, usize) = .empty;
    defer pool.deinit(alloc);
    try pool.put(alloc, @intCast(m.index(here.x, here.z)), 0);
    const Exit = struct { bank: i32, from: usize };
    var best: ?Exit = null;
    var i: usize = 0;
    const budget: usize = if (nearby.len == 0) 20000 else 256;
    search: while (i < pool.count() and i < budget) : (i += 1) {
        const cell = pool.keys()[i];
        const x = @rem(cell, g.n());
        const z = @divTrunc(cell, g.n());
        step: for (fish.dirs) |dir| {
            const nx = x + dir[0];
            const nz = z + dir[1];
            if (!m.inBounds(nx, nz) or m.isBridge(nx, nz) or m.fenced(x, z, nx, nz)) continue;
            const next: i32 = @intCast(m.index(nx, nz));
            if (pool.contains(next)) continue;
            for (nearby) |other| {
                const dx = g.center(@intCast(nx)) - other.x;
                const dz = g.center(@intCast(nz)) - other.z;
                if (dx * dx + dz * dz < other.space * other.space) continue :step;
            }
            // The closest bank can be on the far side of a bend. Do not
            // start every alternate route by pushing the nose into a wall.
            if (i == 0 and pose.len != 0) {
                const at = self.center(next);
                if (m.bodySweep(d.x, d.z, d.heading, at.x, at.z, d.heading, pose, park.map.BODY_ALL) < 1) continue;
            }
            if (m.isWater(nx, nz)) {
                if (fresh and m.isSea(nx, nz)) continue;
                if (wading and m.levelAt(nx, nz) - m.cellHeight(nx, nz) > limit and
                    m.cellHeight(nx, nz) < m.cellHeight(x, z)) continue;
                try pool.put(alloc, next, i);
                continue;
            }
            if (m.regionAt(nx, nz) != home or self.refuses(next)) continue;
            const exit = Exit{ .bank = next, .from = i };
            const heading = std.math.atan2(@as(f64, @floatFromInt(dir[0])), @as(f64, @floatFromInt(dir[1])));
            if (lands(self, next, heading, body)) {
                best = exit;
                break :search;
            }
            if (best == null and lands(self, next, d.heading, body)) best = exit;
        }
    }
    const exit = best orelse return false;
    p.route.clear();
    try push(self, exit.bank);
    var cursor = exit.from;
    while (cursor != 0) : (cursor = pool.values()[cursor]) try push(self, pool.keys()[cursor]);
    std.mem.reverse(an.P2, p.route.pts.slice());
    p.goal = exit.bank;
    return true;
}

fn path(self: *Routine, back: bool) !bool {
    const p = self.plan;
    const w = &p.wild.water;
    const r = &p.route;
    r.clear();
    const g = self.g;
    const here = g.m.cellOf(self.d.x, self.d.z);
    const target = if (back) @as(i32, @intCast(g.m.index(here.x, here.z))) else w.target;
    if (w.wading) {
        if (w.first < 0) return false;
        var patch: Wade = .{};
        patch.flood(g.m, w.first, 0.8 * head(p, self.d));
        var i = std.mem.findScalar(i32, patch.cells[0..patch.len], target) orelse return false;
        r.pts.reserve(patch.len + 1);
        if (r.pts.items.len < patch.len + 1) return error.OutOfMemory;
        while (true) {
            try push(self, patch.cells[i]);
            if (i == 0) break;
            i = patch.previous[i];
        }
    } else {
        const region = g.regionAt(@rem(w.bank, g.n()), @divTrunc(w.bank, g.n()));
        const pool = try fish.pool(self.turn.batch, region);
        const bank = pool.bank(target) orelse return false;
        // It may have moved since it came in. It leaves by the bank the
        // way from here leads to.
        if (back and self.turn.batch.kernel.env.reserve) w.bank = bank else if (bank != w.bank) return false;
        var cursor = target;
        while (cursor != w.bank) {
            try push(self, cursor);
            cursor = pool.parent.get(cursor) orelse return false;
        }
    }
    if (back) {
        // Reject a cramped return before following the survey route into
        // a corner. The next decision looks for another bank from here.
        if (r.empty()) return false;
        const from = r.get(r.left() - 1);
        const at = self.center(w.bank);
        var shapes: [3]park.map.Shape = undefined;
        if (!lands(self, w.bank, std.math.atan2(at.x - from.x, at.z - from.z), Behavior.straightBody(self.d, &shapes))) return false;
        try push(self, w.bank);
    } else std.mem.reverse(an.P2, r.pts.slice());
    return !r.empty();
}

fn stop(self: *Routine) void {
    const p = self.plan;
    p.wild.water.cooldown = if (p.wild.water.wading) 45 else 16;
    self.d.speed = 0;
    pause(p, self.d, .idle, 0);
}
fn leave(self: *Routine) !void {
    self.d.state = DS.DS_RETURN_BANK;
    self.plan.timer = 0;
    if (!try path(self, true)) stop(self);
}
fn clock(self: *Routine, dt: f64, cell: i32) !bool {
    const b = self.turn.batch;
    const p = self.plan;
    const d = self.d;
    const w = &p.wild.water;
    p.timer = tm.sub(p.timer, dt);
    if (p.timer > 0) return true;
    p.timer = 2.2;
    drinking.dinosaur(b, self.id, 2.2);
    const daily = p.food_kg * (0.25 + 0.75 * d.growth);
    const got = try fish.take(b, cell, daily * 0.3, &self.rng);
    if (got > 0) {
        d.hunger = @max(0, d.hunger - got / (daily * d.meal));
        w.balance = @min(daily, w.balance + got);
        w.misses = 0;
        w.catch_tick = park.world.get().tick;
        w.catch_kg = got;
        self.turn.stats.meals += 1;
    } else {
        w.misses += 1;
        if (w.misses >= 4) {
            w.misses = 0;
            w.poor = 90;
            return false;
        }
    }
    return d.hunger > 0.25 and (w.balance < daily * 0.5 or d.hunger > 0.75);
}

pub fn moving(d: *const an.Dino) bool {
    return switch (state(d)) {
        .swim, .wade, .return_bank, .fish, .ambush => true,
        else => false,
    };
}

/// WaterHabitat uses Dinosaur.turn_toward before body_move. A wall may
/// stop the neck from swinging farther without blocking a step away from
/// it. Combining a full pivot and the stride made every exit fail there.
pub fn sweep(self: *Routine, x: f64, z: f64, step: f64, dt: f64) f64 {
    const d = self.d;
    const g = self.g;
    var shapes: [3]park.map.Shape = undefined;
    const body = an.Animals.bodyOf(d, &shapes);
    var fences: park.map.Fences = .{};
    an.Animals.fencesNear(g, d, body, step, &fences);
    const turn = park.map.wrapPi(std.math.atan2(x - d.x, z - d.z) - d.heading);
    _ = an.Animals.bodyTo(g, d, body, &fences, d.x, d.z, d.heading + std.math.clamp(turn, -1.6 * dt, 1.6 * dt));
    return an.Animals.bodyTo(g, d, body, &fences, x, z, d.heading);
}

// One short stride through an open edge. The body can veto the turn even
// where the map admits an animal's center, for instance a long tail at a bend.
pub fn stride(self: *Routine, x: f64, z: f64, speed: f64, dt: f64) enum { arrived, progress, blocked } {
    const d = self.d;
    const g = self.g;
    const p = self.plan;
    const m = g.m;
    const dx = x - d.x;
    const dz = z - d.z;
    const dist = an.hyp(dx, dz);
    if (dist < 0.001) return .arrived;
    const step = @min(dist, @min(dt * speed, 0.45 * g.cell()));
    const tx = d.x + dx * step / dist;
    const tz = d.z + dz * step / dist;
    const from = m.cellOf(d.x, d.z);
    const to = m.cellOf(tx, tz);
    const bank = if (p.wild.water.bank >= 0) p.wild.water.bank else p.home;
    if (!m.inBounds(to.x, to.z) or m.isBridge(to.x, to.z)) return .blocked;
    // fenced() tests shared edges. Within one cell there is no edge to
    // cross, even when its northern boundary is a wall.
    if ((from.x != to.x or from.z != to.z) and m.fenced(from.x, from.z, to.x, to.z)) return .blocked;
    if (!m.isWater(to.x, to.z)) {
        const region = m.regionOf(to.x, to.z);
        if (region < 0 or region != m.regionAt(@rem(bank, m.n), @divTrunc(bank, m.n))) return .blocked;
    }
    const made = sweep(self, tx, tz, step, dt);
    d.speed = step * made / @max(dt, 0.0001);
    const species = self.turn.batch.ecology.species;
    d.y = if (!p.wild.water.wading and species.len > 0)
        lurker.rest(self.turn.batch, self.id)
    else
        @max(g.roadY(d.x, d.z), m.waterY(d.x, d.z) - (if (p.wild.water.wading) 0.8 * head(p, d) else 0));
    if (made < 1) return .blocked;
    return if (step >= dist) .arrived else .progress;
}

/// Unlike a land bite, a lunge can cross water, including a narrow bank
/// where the snout fits but the animal cannot bring its whole body ashore.
pub fn clearStrike(d: *const an.Dino, x: f64, z: f64) bool {
    return clearBetween(d.x, d.z, x, z);
}

pub fn clearBetween(from_x: f64, from_z: f64, x: f64, z: f64) bool {
    const m = &park.world.get().map;
    const steps: usize = @intFromFloat(@ceil(an.hyp(x - from_x, z - from_z) * 2) + 1);
    var prev = m.cellOf(from_x, from_z);
    for (1..steps + 1) |i| {
        const t = @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(steps));
        const at = m.cellOf(from_x + (x - from_x) * t, from_z + (z - from_z) * t);
        if (at.x == prev.x and at.z == prev.z) continue;
        if (!m.inBounds(at.x, at.z) or m.fenced(prev.x, prev.z, at.x, at.z) or m.isBuilt(at.x, at.z) or m.isGiant(at.x, at.z) or m.isBridge(at.x, at.z)) return false;
        prev = at;
    }
    return true;
}

/// The surge at prey on the bank, one step at a time. Prey it can hold it
/// follows until its jaws reach (`lurker.seize`). It bites the rest.
pub fn lunge(self: *Routine, dt: f64) !void {
    const p = self.plan;
    const d = self.d;
    const b = self.turn.batch;
    const w = &p.wild.water;
    const g = self.g;
    const region = g.regionAt(@rem(w.bank, g.n()), @divTrunc(w.bank, g.n()));
    p.timer = tm.add(p.timer, dt);
    // A played one takes prey in the shallows too, where no region is.
    const role = lurker.isPlayed(d);
    if (p.timer <= 3.5) if (hunting.current(b, d, if (role) hunting.any else region)) |prey| {
        if (prey.living() and !lurker.taken(b, prey.row, prey.kind != .quarry)) {
            prey.rush(d, p);
            const speed = 1.6 * d.run * (0.6 + 0.4 * d.growth);
            const moved = stride(self, prey.x, prey.z, speed, dt);
            const landed = if (role) !lurker.inWater(d) else g.regionOf(d.x, d.z) == region;
            const grips = lurker.fits(b, self.id);
            if (grips) {
                const gap = prey.distance(d) - lurker.grasp(b, self.id);
                if (gap > 0.5 and moved != .blocked and p.timer < 3.3) return;
                if (gap < 2.5 and clearStrike(d, prey.x, prey.z) and lurker.seize(b, self.id, p.attack * (0.4 + 0.6 * d.growth) * 0.6)) {
                    if (landed) w.cooldown = 16;
                    return;
                }
            } else if (!landed and moved == .progress) return;
            const touch = prey.distance(d) < 3.4 * size(p, d) + 4 + 1.5 * prey.bulk and clearStrike(d, prey.x, prey.z);
            const killed = if (!touch) false else if (prey.kind == .quarry)
                @import("../dinosaurs/dino_damage.zig").hurt(b, prey.row, p.attack * (0.4 + 0.6 * d.growth) * 2.5 * @import("../dinosaurs/heft.zig").hide(b, self.id, prey.row), self.id)
            else
                prey.bite(b, d, p, 2.5);
            if (killed and prey.kind != .quarry) {
                b.ecology.kills += 1;
                p.wild.kills +|= 1;
            }
            if (landed) {
                d.state = if (killed) @backingInt(Behavior.State.to_food) else DS.DS_HUNT;
                p.timer = 0;
                w.cooldown = 16;
                w.bank = -1;
                w.target = -1;
                return;
            }
        }
    };
    miss(self);
}

pub fn miss(self: *Routine) void {
    const p = self.plan;
    const d = self.d;
    p.wild.water.rest = 25;
    hunting.forget(d);
    if (self.g.regionOf(d.x, d.z) >= 0) return stop(self);
    d.state = DS.DS_SWIM;
    d.speed = 0;
    p.timer = self.rng.range(6, 12);
}

pub fn abandon(self: *Routine) !void {
    const w = &self.plan.wild.water;
    w.rest = 60;
    if (self.region >= 0 or w.bank < 0) return stop(self);
    try leave(self);
}

pub fn live(self: *Routine, dt: f64) !bool {
    const b = self.turn.batch;
    if (b.ecology.species.len == 0) return false;
    const p = self.plan;
    const d = self.d;
    const w = &p.wild.water;
    w.poor = tm.down(w.poor, dt);
    w.rest = tm.down(w.rest, dt);
    w.cooldown = tm.down(w.cooldown, dt);
    const m = self.g.m;
    const here = m.cellOf(d.x, d.z);
    // Out of the ordinary round of decisions it still looks up twice a second.
    // A reserve steps it every third tick, so this asks if the moment has
    // passed since its last step.
    const pace = @import("../../integration/clock.zig");
    const since: f64 = @floatFromInt((park.world.get().tick +% self.id) % (pace.HZ / 2));
    const looks = since * pace.TICK < dt - pace.TICK / 2;
    if (p.wild.food == .fish and (state(d) == .to_food or state(d) == .fish)) {
        if (looks and try @import("../dinosaurs/herd.zig").startled(self)) return true;
        if (!p.route.empty()) return true;
        const at = p.wild.food_cell;
        const nx = @rem(at, m.n);
        const nz = @divTrunc(at, m.n);
        if (at < 0 or @abs(here.x - nx) + @abs(here.z - nz) != 1 or !fish.open(m, here.x, here.z, nx, nz)) {
            pause(p, d, .idle, 0);
            return true;
        }
        if (state(d) != .fish) {
            self.facePoint(self.center(at).x, self.center(at).z);
            d.state = @backingInt(Behavior.State.fish);
            d.speed = 0;
            p.timer = 2.2;
        }
        if (!try clock(self, dt, at)) pause(p, d, .idle, 0);
        return true;
    }
    if (w.bank < 0 or (!moving(d) and state(d) != .to_swim)) return false;
    if (w.version != b.ecology.survey.revision or !m.inBounds(here.x, here.z)) {
        stop(self);
        return true;
    }
    if (state(d) == .ambush) {
        try lunge(self, dt);
        return true;
    }
    if (state(d) == .to_swim) {
        if (!p.route.empty()) {
            if (looks and try @import("../dinosaurs/herd.zig").startled(self)) return true;
            // It sees to a need on the way as well.
            if (looks and try @import("../dinosaurs/needs.zig").passing(self)) {
                w.bank = -1;
                w.target = -1;
                return true;
            }
            // An older save can hold a walk across the island, and thirst
            // can outrun a slowed animal. It drops a swim it can't reach.
            if (b.kernel.env.reserve and distance(self, w.bank) > 1.25 * range(self)) stop(self);
            return true;
        }
        if (distance(self, w.bank) > 1 or !try path(self, false)) {
            stop(self);
            return true;
        }
        d.state = if (w.wading) @backingInt(Behavior.State.wade) else DS.DS_SWIM;
        p.timer = 0;
    }
    if (!p.route.empty()) {
        const pt = p.route.get(0);
        switch (stride(self, pt.x, pt.z, if (w.wading) d.walk * 0.75 else 2.4, dt)) {
            .arrived => p.route.pop(1),
            .progress => {},
            .blocked => stop(self),
        }
        return true;
    }
    d.speed = 0;
    // Waiting still, it sinks out of sight.
    if (m.isWater(here.x, here.z)) d.y = if (b.ecology.species.len > 0 and !w.wading)
        lurker.rest(b, self.id)
    else
        @max(self.g.roadY(d.x, d.z), m.waterY(d.x, d.z) - (if (w.wading) 0.8 * head(p, d) else 0));
    if (state(d) == .return_bank or !m.isWater(here.x, here.z)) {
        stop(self);
        return true;
    }
    if (state(d) == .fish) {
        // Prey it pulled under comes before any fish.
        if (hunting.current(b, d, hunting.any)) |carcass| {
            if (carcass.mealGap(b, d) != null and !carcass.eat(b, d, p, dt)) return true;
            hunting.forget(d);
            try leave(self);
            return true;
        }
        if (!try clock(self, dt, @intCast(m.index(here.x, here.z)))) try leave(self);
        return true;
    }
    const lurks = !w.wading and b.ecology.species[p.wild.species].ambush and d.growth > 0.3;
    // Drinkers come often. It lets them be until it has room for the kill.
    const keen = lurks and @import("../dinosaurs/needs.zig").felt(d.hunger) > 0.35;
    if (keen and w.rest <= 0) {
        p.think = tm.sub(p.think, dt);
        if (p.think <= 0) {
            p.think = 0.5;
            const region = m.regionAt(@rem(w.bank, m.n), @divTrunc(w.bank, m.n));
            if (select.ambush(b, d, p, region)) |prey| {
                prey.choose(d, p);
                d.state = DS.DS_AMBUSH;
                p.timer = 0;
                self.turn.stats.hunts += 1;
                return true;
            }
        }
    }
    if (!w.wading and wants(self)) {
        d.state = @backingInt(Behavior.State.fish);
        p.timer = 2.2;
        w.misses = 0;
    } else {
        if (p.timer <= 0) p.timer = if (w.wading) self.rng.range(5, 12) else if (lurks) self.rng.range(30, 70) else self.rng.range(8, 18);
        drinking.dinosaur(self.turn.batch, self.id, dt);
        p.timer = tm.sub(p.timer, dt);
        if (p.timer <= 0 and keen and d.hunger <= 0.8) p.timer = self.rng.range(20, 40);
        if (p.timer <= 0) try leave(self);
    }
    return true;
}

/// A swimming player is still a possible target. Use the same swept
/// body as a regular crossing, with the bank kept for the return trip. It
/// swims to where the target will be, `to` its motion (`chase.zig`).
pub fn pursue(self: *Routine, cell: i32, x: f64, z: f64, to: chase.Motion, near: bool, dt: f64) !bool {
    const m = self.g.m;
    const p = self.plan;
    const w = &p.wild.water;
    const d = self.d;
    const here = m.cellOf(d.x, d.z);
    const wet = m.isWater(here.x, here.z);
    const target_wet = m.isWater(@rem(cell, m.n), @divTrunc(cell, m.n));
    if (!wet and !target_wet) return false;
    if (!wet) {
        if (self.region < 0 or !self.g.byWater(@intCast(here.x), @intCast(here.z), false)) return false;
        const start: i32 = @intCast(m.index(here.x, here.z));
        // Walk further along the bank if the swimmer is across dry ground.
        const gap = an.hyp(x - d.x, z - d.z);
        if (gap > 0.2) {
            const next = m.cellOf(d.x + (x - d.x) * self.g.cell() / gap, d.z + (z - d.z) * self.g.cell() / gap);
            if (!m.inBounds(next.x, next.z) or !m.isWater(next.x, next.z)) return false;
        }
        w.bank = start;
    } else if (w.bank < 0) return false;
    if (!target_wet and m.regionAt(@rem(cell, m.n), @divTrunc(cell, m.n)) != m.regionAt(@rem(w.bank, m.n), @divTrunc(w.bank, m.n))) return false;
    hunting.forget(d);
    w.wading = false;
    w.target = cell;
    w.version = self.turn.batch.ecology.survey.revision orelse 0;
    p.wild.food = .none;
    p.wild.food_cell = -1;
    p.route.clear();
    p.timer = 1.5;
    d.state = DS.DS_SWIM;
    d.speed = 0;
    const sick: f64 = if (@as(u32, @intFromFloat(d.dflags)) & an.DF.DF_SICK != 0) 0.6 else 1;
    const pace = 0.75 * d.run * (0.6 + 0.4 * d.growth) * sick * self.turn.batch.kernel.vigorOf(d);
    if (near) {
        self.facePoint(x, z);
        return true;
    }
    const gap = an.hyp(x - d.x, z - d.z) - 3.4 * size(p, d);
    if (chase.aimAfloat(d, pace, x, z, gap, to)) |at| if (stride(self, at[0], at[1], pace, dt) != .blocked) return true;
    if (stride(self, x, z, pace, dt) == .blocked) {
        if (wet) try leave(self) else stop(self);
        return false;
    }
    return true;
}
