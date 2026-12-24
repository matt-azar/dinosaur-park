//! The standalone park's wildlife office. Commands address animals by
//! generation-checked handles and nests by unchanging, increasing IDs.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Handle = @import("../simulation/entities.zig").Handle;
const events = @import("../simulation/events.zig");
const economy = @import("../economy/economy.zig");
const eco = @import("../dinosaurs/ecology.zig");
const hatch = @import("../dinosaurs/hatch.zig");
const hunting = @import("../dinosaurs/hunting.zig");
const clock = @import("../../integration/clock.zig");
const an = park.animals;
const sp = park.spatial;
const DS = an.DS;

const control = @import("../dinosaurs/animal_control.zig");
pub const controllable = control.controllable;
pub const steer = control.steer;
pub const strike = control.strike;
pub const feed = control.feed;
pub const drink = control.drink;
pub const releaseControl = control.releaseControl;
pub const stockAt = control.stockAt;
pub const stockControllable = control.stockControllable;
pub const steerStock = control.steerStock;
pub const strikeStock = control.strikeStock;
pub const feedStock = control.feedStock;
pub const drinkStock = control.drinkStock;
pub const releaseStock = control.releaseStock;
pub const forageLeft = @import("wild_plants.zig").forageLeft;
pub const takeForage = @import("wild_plants.zig").takeForage;
pub const Stocking = @import("wild_seed.zig").Stocking;
pub const stockIsland = @import("wild_seed.zig").stockIsland;
pub const fillIsland = @import("wild_seed.zig").fillIsland;

pub const catchJob = @import("stock_rescue.zig").catchJob;
pub const catchCell = @import("stock_rescue.zig").catchCell;
pub const deliver = @import("stock_rescue.zig").deliver;

pub fn ecosystem(s: *const Simulation) bool {
    return s.isReserve();
}

pub fn dark(s: *const Simulation) bool {
    if (!ecosystem(s)) return false;
    const day = economy.dayTicks(s.catalog.?.data());
    // The sun stands at the horizon for eight in-game hours (Game.NIGHT_LENGTH).
    return s.time.tick % (day + 240 * clock.HZ) >= day;
}

pub fn prepare(s: *Simulation) void {
    if (s.catalog == null or s.population == null) return;
    const b = &s.population.?.herd;
    b.kernel.env.reserve = ecosystem(s);
    b.kernel.env.dark = dark(s);
    b.kernel.env.wind = @import("../dinosaurs/hunting_owner.zig").wind(s);
    const day = economy.dayTicks(s.catalog.?.data());
    const cycle = if (b.kernel.env.reserve) day + 240 * clock.HZ else day;
    b.ecology.day = 1 + s.time.tick / cycle;
    for (s.ops.orders.items) |order| {
        if (order.worker == null or order.helped or (order.work.task != .care and order.work.task != .spay)) continue;
        const h = order.work.subject orelse continue;
        if (h.kind == .dinosaur and s.population.?.registry.contains(h)) b.plans[h.index].ranger_tick = s.time.tick;
    }
    b.ecology.day_fraction = @as(f64, @floatFromInt(@min(s.time.tick % cycle, day))) / @as(f64, @floatFromInt(day));
    b.ecology.species = s.catalog.?.data().species;
    b.ecology.survey.update(s.input.graph_version, b.kernel.env.reserve);
    b.ecology.storm = if (s.forecast) |f| f.stormy() else false;
    b.ecology.severe = if (s.forecast) |f| f.severe and f.stormy() else false;
    const played = @import("../player/played_animal.zig");
    b.ecology.crouched = if (played.target(s)) |who| who == .dinosaur and played.input(s).stance == .crouch else false;
    const low: f64 = if (played.creeping(s)) 1 else 0;
    const now = b.ecology.stoop[1];
    const step = clock.TICK * @as(f64, if (low > now) 2.2 else 6);
    b.ecology.stoop = .{ now, now + (low - now) * step };
    @import("../survival/survival.zig").prepare(s);
}

pub fn validate(s: *const Simulation) !void {
    if (s.catalog == null or s.population == null) return;
    const b = &s.population.?.herd;
    const species = s.catalog.?.data().species;
    if (b.ecology.records.active()) try b.ecology.records.validate(species, @import("../survival/reserve.zig").day(s) - 1);
    for (b.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const w = &b.plans[i].wild;
        if (w.species >= species.len or w.birth_tick > s.time.tick or w.killed_tick > s.time.tick or w.water.catch_tick > s.time.tick or
            (w.kind != .other and eco.SpeciesId.of(species[w.species].id) != w.kind)) return error.InvalidAnimalRecord;
    }
    for (b.ecology.nests.items) |nest| {
        if (nest.species >= species.len) return error.InvalidNest;
    }
}

fn available(s: *const Simulation, h: Handle) ?*an.Dino {
    const p = if (s.population) |*p| p else return null;
    if (h.kind != .dinosaur or !p.registry.contains(h)) return null;
    const d = p.herd.kernel.dinoRow(h.index);
    return if (d.has(sp.DEAD | sp.GONE)) null else d;
}

fn living(s: *const Simulation, h: Handle) ?*an.Dino {
    const d = available(s, h) orelse return null;
    return if (d.has(sp.CARRIED)) null else d;
}

pub fn escaped(s: *const Simulation, h: Handle) bool {
    if (ecosystem(s)) return false;
    const d = living(s, h) orelse return false;
    const p = &s.population.?.herd.plans[h.index];
    if (p.wild.airborne or p.wild.foray >= 0) return false;
    // In a flyer's beak it crosses fences too. Where it comes down counts.
    if (@import("flyer_load.zig").aloft(&s.population.?.herd, false, h.index)) return false;
    const m = &park.world.get().map;
    const c = m.cellOf(d.x, d.z);
    var region = m.regionOf(c.x, c.z);
    if (region < 0 and m.isWater(c.x, c.z) and p.home >= 0) {
        region = m.regionOf(@rem(p.home, m.n), @divTrunc(p.home, m.n));
    }
    return (m.regionInfo(region) orelse return false).public;
}

/// Visitors flee loose, awake carnivores. Guards also attend other
/// escapees, but a rampage inside an intact exhibit is not a guest scare.
pub fn frightens(s: *const Simulation, h: Handle) bool {
    const d = living(s, h) orelse return false;
    return d.state != DS.DS_SLEEP and d.has(sp.CARNIVORE) and escaped(s, h);
}

pub fn canSpay(s: *const Simulation, h: Handle) bool {
    if (ecosystem(s) or living(s, h) == null) return false;
    const w = &s.population.?.herd.plans[h.index].wild;
    return w.spay_wanted and !w.sterile and !w.airborne;
}

pub fn spayCost(s: *const Simulation, h: Handle) u32 {
    if (living(s, h) == null or s.catalog == null) return 0;
    const data = s.catalog.?.data();
    const sp_index = s.population.?.herd.plans[h.index].wild.species;
    return spayPrice(data, sp_index);
}

// The adviser can quote a species before the owner has a live animal.
pub fn spayPrice(data: *const @import("../../integration/catalog.zig").Data, sp_index: usize) u32 {
    const price: f64 = @floatFromInt(data.species[sp_index].cost);
    return @max(data.settings.treat_cost, 50 * @as(u32, @intFromFloat(@round(price * data.settings.spay_share / 50))));
}

pub fn sterilize(s: *Simulation, h: Handle) void {
    if (!canSpay(s, h)) return;
    const w = &s.population.?.herd.plans[h.index].wild;
    w.sterile = true;
    w.spay_wanted = false;
    w.breed_days = 0;
    s.events.emit(.{ .tick = s.time.tick, .kind = .sterilized, .subject = h, .value = spayCost(s, h) });
}

fn halt(s: *Simulation, h: Handle) void {
    const b = &s.population.?.herd;
    const plan = &b.plans[h.index];
    const d = b.kernel.dinoRow(h.index);
    hunting.forget(d);
    plan.route.clear();
    plan.feeder = -1;
    plan.wild.water.target = -1;
    plan.wild.water.bank = -1;
    if (plan.impact.fall == .none) {
        plan.wild.airborne = false;
        plan.wild.air = .{};
    }
    plan.impact.charge = 0;
    plan.wild.foray = -1;
    plan.wild.food = .none;
    plan.wild.food_cell = -1;
    plan.goal = -1;
    plan.think = 0;
    b.kernel.footwork.items[h.index] = .{};
    d.speed = 0;
    d.lease = 0;
}

pub fn sedate(s: *Simulation, h: Handle) bool {
    return sedateFor(s, h, 90);
}

pub fn sedateFor(s: *Simulation, h: Handle, sleep: f64) bool {
    const d = living(s, h) orelse return false;
    const plan = &s.population.?.herd.plans[h.index];
    @import("wild_flight.zig").comeDown(d, plan, true);
    halt(s, h);
    plan.timer = if (d.state == DS.DS_SLEEP) @max(sleep, plan.timer) else sleep;
    plan.wild.foray = -1;
    d.state = DS.DS_SLEEP;
    return true;
}

fn dry(x: i64, z: i64) bool {
    const m = &park.world.get().map;
    return m.isWalkable(x, z) and !m.isWater(x, z) and !m.isBridge(x, z) and m.treeAt(x, z) == 0;
}

const Landing = struct { cell: i32, heading: f64 };

fn landing(d: *const an.Dino, x: i64, z: i64) ?Landing {
    return clearLanding(d, x, z, &.{});
}

fn clearLanding(d: *const an.Dino, x: i64, z: i64, repairs: []const u32) ?Landing {
    if (!dry(x, z)) return null;
    const m = &park.world.get().map;
    const point = m.cellCenter(x, z);
    if (point.y < m.waterY(point.x, point.z)) return null;
    var shapes: [3]park.map.Shape = undefined;
    const body = an.Animals.bodyOf(d, &shapes);
    headings: for (0..16) |i| {
        const heading = @mod(d.heading + @as(f64, @floatFromInt(i)) * std.math.tau / 16, std.math.tau);
        // Test the whole body against future fence sections too. Allow
        // room for a high fence even if the original was a low one.
        var pending: park.map.Fences = .{};
        var rest = repairs;
        while (rest.len != 0) {
            pending.n = @min(rest.len, pending.edges.len);
            for (rest[0..pending.n], 0..) |id, j| pending.edges[j] = id | (1 << 25);
            if (m.depthAmong(&pending, point.x, point.z, @sin(heading), @cos(heading), body) > 0) continue :headings;
            rest = rest[pending.n..];
        }
        if (m.bodyFence(point.x, point.z, heading, body, park.map.BODY_WALLS) == 0)
            return .{ .cell = @intCast(m.index(x, z)), .heading = heading };
    }
    return null;
}

fn besideGap(tile: usize, gaps: []const u32) bool {
    const n = park.world.get().map.n;
    for (gaps) |id| {
        const sides = @import("../../world/edit_fence.zig").Edge.decode(id).cells(@intCast(n));
        if (tile == sides[0] or tile == sides[1]) return true;
    }
    return false;
}

/// A sedated animal cannot walk off the site itself. Let its guard
/// move it a few steps over open ground, preferring the home side.
pub fn clearBreach(s: *Simulation, h: Handle, gaps: []const u32) void {
    if (gaps.len == 0) return;
    const d = living(s, h) orelse return;
    const m = &park.world.get().map;
    const at = m.cellOf(d.x, d.z);
    if (d.state != DS.DS_SLEEP or !m.inBounds(at.x, at.z) or !besideGap(m.index(at.x, at.z), gaps)) return;
    const home = s.population.?.herd.plans[h.index].home;
    var best: ?Landing = null;
    var score: i64 = std.math.maxInt(i64);
    for ([_][2]i64{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } }) |dir| {
        var x = at.x;
        var z = at.z;
        for (1..4) |_| {
            if (!m.mayStep(x, z, x + dir[0], z + dir[1])) break;
            x += dir[0];
            z += dir[1];
            if (!dry(x, z)) break;
            if (besideGap(m.index(x, z), gaps)) continue;
            const spot = clearLanding(d, x, z, gaps) orelse continue;
            const dx = x - @rem(home, m.n);
            const dz = z - @divTrunc(home, m.n);
            if (dx * dx + dz * dz < score) {
                score = dx * dx + dz * dz;
                best = spot;
            }
            break;
        }
    }
    if (best) |spot| place(s, h, spot);
}

fn recovery(s: *const Simulation, h: Handle) ?Landing {
    const d = available(s, h) orelse return null;
    if (d.state != DS.DS_SLEEP or (!d.has(sp.CARRIED) and !escaped(s, h))) return null;
    const home = s.population.?.herd.plans[h.index].home;
    if (home < 0) return null;
    const m = &park.world.get().map;
    const x = @rem(home, m.n);
    const z = @divTrunc(home, m.n);
    const r = m.regionOf(x, z);
    if (!m.isExhibit(r)) return null; // Wait for the fence to be closed again.
    if (landing(d, x, z)) |spot| return spot;
    for (m.regionInfo(r).?.cells) |cell| {
        if (landing(d, @rem(cell, m.n), @divTrunc(cell, m.n))) |spot| return spot;
    }
    return null;
}

pub fn homeCell(s: *const Simulation, h: Handle) ?i32 {
    return (recovery(s, h) orelse return null).cell;
}

pub fn canReturnHome(s: *const Simulation, h: Handle) bool {
    return recovery(s, h) != null;
}

fn place(s: *Simulation, h: Handle, spot: Landing) void {
    const p = &s.population.?;
    const d = p.herd.kernel.dinoRow(h.index);
    const m = &park.world.get().map;
    const pt = m.cellCenter(@rem(spot.cell, m.n), @divTrunc(spot.cell, m.n));
    const plan = &p.herd.plans[h.index];
    halt(s, h);
    // These destinations were learnt in the previous enclosure. Do not
    // spend a night trying to return through a fence after an airlift.
    plan.bed = -1;
    plan.patrol_post = -1;
    plan.routine.errand = .none;
    plan.routine.focus = -1;
    plan.wild.water = .{};
    plan.wild.pursuit = -1;
    plan.refused = @splat(-1);
    plan.refuse_s = @splat(0);
    plan.wild.airborne = false;
    plan.wild.foray = -1;
    d.flags = @floatFromInt(@as(u32, @intFromFloat(d.flags)) & ~sp.CARRIED);
    d.x = pt.x;
    d.y = pt.y;
    d.z = pt.z;
    d.heading = spot.heading;
    d.px = d.x;
    d.py = d.y;
    d.pz = d.z;
    d.pheading = d.heading;
    const e = p.registry.get(h).?;
    e.x = d.x;
    e.y = d.y;
    e.z = d.z;
    e.vx = 0;
    e.vz = 0;
    if (!escaped(s, h)) plan.home = spot.cell;
    p.herd.kernel.buildIndex();
}

pub fn load(s: *Simulation, h: Handle) bool {
    const d = living(s, h) orelse return false;
    if (d.state != DS.DS_SLEEP or s.population.?.herd.plans[h.index].wild.airborne) return false;
    halt(s, h);
    d.flags = @floatFromInt(@as(u32, @intFromFloat(d.flags)) | sp.CARRIED);
    return true;
}

pub fn convey(s: *Simulation, h: Handle, at: park.map.Point) void {
    const d = available(s, h) orelse return;
    if (!d.has(sp.CARRIED)) return;
    d.x = at.x;
    d.y = at.y;
    d.z = at.z;
    const e = s.population.?.registry.get(h).?;
    e.x = at.x;
    e.y = at.y;
    e.z = at.z;
}

pub fn unload(s: *Simulation, h: Handle, cell: i32) bool {
    const d = available(s, h) orelse return false;
    const m = &park.world.get().map;
    if (!d.has(sp.CARRIED) or cell < 0 or cell >= m.n * m.n) return false;
    return settle(s, h, d, cell);
}

/// A story rescue can bring a flier to the nearest dry clearing.
/// The normal carrier still completes a trip before it can be recalled.
pub fn ground(s: *Simulation, h: Handle) bool {
    const d = living(s, h) orelse return false;
    const wild = &s.population.?.herd.plans[h.index].wild;
    if (@import("flyer_load.zig").taken(&s.population.?.herd, false, h.index)) return false;
    if (!wild.airborne) return true;
    if (@import("flyer_load.zig").of(&s.population.?.herd, h.index) != null) return false;
    const m = &park.world.get().map;
    const at = m.cellOf(d.x, d.z);
    if (!m.inBounds(at.x, at.z)) return false;
    return settle(s, h, d, @intCast(m.index(at.x, at.z)));
}

fn settle(s: *Simulation, h: Handle, d: *an.Dino, cell: i32) bool {
    const m = &park.world.get().map;
    const x = @rem(cell, m.n);
    const z = @divTrunc(cell, m.n);
    if (landing(d, x, z)) |spot| {
        place(s, h, spot);
        return true;
    }
    // An interrupted trip may end over water or beside a fence.
    for (1..13) |radius| {
        const r: i64 = @intCast(radius);
        var offset: i64 = -r;
        while (offset <= r) : (offset += 1) {
            for ([_]i64{ -r, r }) |edge| {
                const spot = landing(d, x + edge, z + offset) orelse landing(d, x + offset, z + edge) orelse continue;
                place(s, h, spot);
                return true;
            }
        }
    }
    return false;
}

pub fn returnHome(s: *Simulation, h: Handle) bool {
    const spot = recovery(s, h) orelse return false;
    place(s, h, spot);
    s.events.emit(.{ .kind = .wildlife_moved, .tick = s.time.tick, .subject = h, .value = spot.cell });
    return true;
}

pub const Livestock = struct {
    kind: enum { goat, pig },
    x: u16,
    z: u16,
};

pub const Action = union(enum) {
    rename: struct { subject: Handle, name: []const u8 },
    spay: Handle,
    move: struct { subject: Handle, x: u16, z: u16 },
    sell_nest: u32,
    move_nest: struct { id: u32, x: u16, z: u16 },
    release: hatch.Request,
    livestock: Livestock,
    stock_island: u16,

    pub fn validate(self: Action) !void {
        switch (self) {
            .rename => |r| {
                try animal(r.subject);
                if (!eco.validName(r.name)) return error.InvalidAnimalName;
            },
            .spay => |h| try animal(h),
            .move => |r| try animal(r.subject),
            .sell_nest => |id| if (id == 0) return error.InvalidNest,
            .move_nest => |r| if (r.id == 0) return error.InvalidNest,
            .release => |r| if (!@import("content").research.validId(r.species)) return error.UnknownSpecies,
            .livestock => {},
            .stock_island => |count| if (count > @import("content").rules.ceiling) return error.AnimalLimit,
        }
    }
    fn animal(h: Handle) !void {
        if (h.kind != .dinosaur or h.generation == 0) return error.InvalidHandle;
    }
};

fn transfer(s: *Simulation, command: u64) !void {
    const cost = s.catalog.?.data().settings.move_cost;
    const line = economy.Line{ .category = .staff_work, .amount = cost };
    try s.economy.?.check(line);
    s.economy.?.record(line, &s.events, s.time.tick, command);
    @import("../staff/operations.zig").transferCost(s, cost);
}

pub fn apply(s: *Simulation, req: Action, command: u64, event: *events.Event) !void {
    try req.validate();
    if (s.catalog == null or s.population == null) return error.CatalogRequired;
    prepare(s);
    const data = s.catalog.?.data();
    const p = &s.population.?;
    const wild = &p.herd.ecology;
    switch (req) {
        .rename => |r| {
            if (living(s, r.subject) == null) return error.MissingDinosaur;
            const w = &p.herd.plans[r.subject.index].wild;
            w.name = @splat(0);
            @memcpy(w.name[0..r.name.len], r.name);
            w.name_len = @intCast(r.name.len);
            event.kind = .named;
            event.subject = r.subject;
        },
        .spay => |h| {
            if (ecosystem(s)) return error.ParkRequired;
            if (living(s, h) == null) return error.MissingDinosaur;
            const w = &p.herd.plans[h.index].wild;
            if (w.sterile or w.spay_wanted) return error.AlreadySpayed;
            try @import("../staff/dispatch_ranger.zig").requireCrew(s);
            w.spay_wanted = true;
            event.kind = .spay_requested;
            event.subject = h;
            event.value = spayCost(s, h);
        },
        .move => |r| {
            if (ecosystem(s)) return error.ParkRequired;
            const d = living(s, r.subject) orelse return error.MissingDinosaur;
            if (d.state != DS.DS_SLEEP) return error.SleepRequired;
            if (s.buildings.count(data, .helipad, s.time.tick) == 0) return error.HelipadRequired;
            const spot = landing(d, r.x, r.z) orelse return error.HatchSiteBlocked;
            try transfer(s, command);
            place(s, r.subject, spot);
            event.kind = .wildlife_moved;
            event.subject = r.subject;
            event.value = spot.cell;
        },
        .sell_nest => |id| {
            if (ecosystem(s)) return error.ParkRequired;
            const i = wild.index(id) orelse return error.MissingNest;
            const nest = wild.nests.items[i];
            const def = &data.species[nest.species];
            const line = economy.Line{ .category = .sales, .amount = economy.salePrice(data, def.cost) * nest.count };
            try s.economy.?.check(line);
            s.economy.?.record(line, &s.events, s.time.tick, command);
            _ = wild.nests.orderedRemove(i);
            event.kind = .sold;
            event.detail = def.id;
            event.value = @intCast(line.amount);
        },
        .move_nest => |r| {
            if (ecosystem(s)) return error.ParkRequired;
            const i = wild.index(r.id) orelse return error.MissingNest;
            const nest = &wild.nests.items[i];
            if (!@import("../dinosaurs/nest_site.zig").usable(&s.population.?.herd, nest.species, nest.id, r.x, r.z)) return error.HatchSiteBlocked;
            try transfer(s, command);
            nest.cell = @intCast(park.world.get().map.index(r.x, r.z));
            event.kind = .nest_moved;
            event.value = nest.id;
            event.detail = data.species[nest.species].id;
        },
        .release => |r| {
            if (!ecosystem(s)) return error.ReserveRequired;
            const h = try hatch.founder(p, data, r, null);
            event.kind = .wildlife_released;
            event.subject = h;
            event.detail = data.species[p.herd.plans[h.index].wild.species].id;
        },
        .stock_island => |count| {
            const added = if (count == 0) try stockIsland(s, .{}) else try fillIsland(s, count);
            if (added == 0) return error.AnimalLimit;
            event.kind = .wildlife_released;
            event.value = added;
            event.detail = "island";
        },
        .livestock => |r| {
            if (!ecosystem(s)) return error.ReserveRequired;
            if (!dry(r.x, r.z)) return error.HatchSiteBlocked;
            const kind: usize = if (r.kind == .goat) sp.GOAT else sp.PIG;
            const number = try @import("stock_birth.zig").grown(&p.herd, kind, r.x, r.z);
            event.kind = .wildlife_released;
            event.value = number;
            event.detail = @tagName(r.kind);
        },
    }
}

/// Record the incident once. Both the manager and the live alert use the
/// dispatcher's coverage rule, including the bank of a swimming animal.
pub fn startIllness(s: *Simulation, h: Handle) void {
    const d = available(s, h) orelse return;
    const bits: u32 = @intFromFloat(d.dflags);
    if (bits & an.DF.DF_SICK != 0) return;
    d.dflags = @floatFromInt(bits | an.DF.DF_SICK);
    const b = &s.population.?.herd;
    s.events.emit(.{
        .kind = .animal_sick,
        .history_only = @import("../staff/dispatch_ranger.zig").careCovered(s, h),
        .tick = s.time.tick,
        .subject = h,
        .detail = b.ecology.species[b.plans[h.index].wild.species].id,
    });
}

fn illness(s: *Simulation) void {
    if (ecosystem(s) or s.time.tick % (clock.HZ * 10) != 0) return;
    const p = &s.population.?;
    const b = &p.herd;
    const rate = 0.06 * 10 / b.kernel.tune.Game_DAY_LENGTH * @as(f64, if (b.ecology.storm) 1.5 else 1);
    for (b.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = b.kernel.dinoRow(i);
        const bits: u32 = @intFromFloat(d.dflags);
        // Transport prevents a ranger visit until landing. The shipping
        // illness roll still applies while a living animal is in transit.
        if (d.has(sp.DEAD | sp.GONE) or bits & an.DF.DF_SICK != 0) continue;
        const w = &b.plans[i].wild;
        var rng = park.rng.at(park.world.get().seed, @intFromFloat(d.number), s.time.tick, 0x7369636b);
        if (rng.float() >= rate * (2 - w.genome) * (1.6 - w.comfort) * @import("../dinosaurs/condition.zig").frailty(&b.plans[i])) continue;
        startIllness(s, p.registry.handle(.dinosaur, i) orelse continue);
    }
}

pub fn advance(s: *Simulation) !void {
    if (s.catalog == null or s.population == null) return;
    @import("../dinosaurs/animal_control.zig").moveStock(s, clock.TICK);
    @import("wild_plants.zig").tend(s);
    try @import("wild_trees.zig").advance(s);
    try @import("stock_birth.zig").advance(s);
    try @import("../dinosaurs/breeding.zig").advance(s);
    illness(s);
    @import("contagion.zig").advance(s);
    try @import("wild_incidents.zig").alarm(s);
    try @import("../dinosaurs/calls.zig").advance(s);
    {
        const p = &s.population.?;
        for (p.herd.kernel.d_live, 0..) |live, i| {
            if (live == 0) continue;
            const d = p.herd.kernel.dinoRow(i);
            if (d.has(sp.DEAD | sp.CARRIED)) continue;
            const w = &p.herd.plans[i].wild;
            const h = p.registry.handle(.dinosaur, i).?;
            if (w.water.catch_tick == s.time.tick and w.water.catch_tick != 0) s.events.emit(.{ .tick = s.time.tick, .kind = .fish_caught, .subject = h, .value = @intFromFloat(@round(w.water.catch_kg * 1000)), .detail = "grams" });
            if (w.called == s.time.tick and w.called != 0) s.events.emit(.{ .tick = s.time.tick, .kind = .animal_call, .subject = h });
            if (w.challenged == s.time.tick and w.challenged != 0) s.events.emit(.{ .tick = s.time.tick, .kind = .challenge, .subject = h });
            if (ecosystem(s)) continue;
            try @import("wild_fence.zig").advance(s, i);
            const now = escaped(s, h);
            if (now and !w.loose) {
                const def = &p.herd.ecology.species[w.species];
                s.events.emit(.{ .kind = .animal_fled, .tick = s.time.tick, .subject = h, .detail = def.id });
                @import("../economy/marketing.zig").headline(s, if (d.has(sp.CARNIVORE) or def.security == 1) .loose_carnivore else .loose, .{ .kind = .species, .index = w.species });
            }
            const was = w.loose;
            w.loose = now;
            // `pursuit` of one that is not loose belongs to `hunting_owner`.
            if (now or was) try @import("wild_incidents.zig").loose(s, i);
        }
    }
    try @import("../survival/survival.zig").advance(s);
    try @import("../dinosaurs/animal_tracks.zig").advance(s);
    if (s.isReserve()) try @import("../survival/reserve.zig").advance(s);
}

pub fn inspect(s: *const Simulation, out: *std.Io.Writer) !void {
    if (s.catalog == null or s.population == null) return error.CatalogRequired;
    const species = s.catalog.?.data().species;
    const p = &s.population.?;
    const b = &p.herd;
    const k = b.kernel;
    const census = @import("stock_birth.zig").census(b);
    try out.print("wildlife dinosaurs {d} livestock {d} eggs {d} nests {d} cap {d} dark {}\n", .{ census.dinosaurs, census.stock, census.eggs, b.ecology.nests.items.len, @import("content").rules.ceiling, dark(s) });
    if (b.ecology.plants.items.len != 0 or b.ecology.lost_trees != 0) {
        var snags: usize = 0;
        var seeds: usize = 0;
        for (b.ecology.plants.items) |plant| {
            snags += @intFromBool(plant.stage == .snag);
            seeds += @intFromBool(plant.seed());
        }
        try out.print("trees tracked {d} snags {d} fallen {d} losses {d}\n", .{ b.ecology.plants.items.len, snags, seeds, b.ecology.lost_trees });
    }
    if (b.ecology.fish.items.len != 0) try out.print("fish fished_patches {d} caught_kg {d:.2}\n", .{ b.ecology.fish.items.len, b.ecology.caught });
    for (k.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = k.dinoRow(i);
        const w = &b.plans[i].wild;
        const h = p.registry.handle(.dinosaur, i).?;
        try out.print("dinosaur {d}:{d} {s} #{d:.0} {s} age {d:.2}/{d:.2} health {d:.3} comfort {d:.3} genome {d:.2} parents {d}/{d} band {d} group {d} state {s} fatigue {d:.3} breeding {s} sterile {} requested {} sick {} escaped {} hunger {d:.2} flesh {d:.2} name {s}\n", .{ i, h.generation, species[w.species].id, d.number, if (d.has(sp.MALE)) @as([]const u8, "male") else "female", d.age, d.life, d.health, w.comfort, w.genome, w.mother, w.sire, w.band, w.group_size, std.enums.tagName(@import("../dinosaurs/behavior.zig").State, @import("../dinosaurs/behavior.zig").state(d)) orelse "other", b.plans[i].fatigue, @tagName(w.breeding), w.sterile, w.spay_wanted, @as(u32, @intFromFloat(d.dflags)) & an.DF.DF_SICK != 0, escaped(s, h), d.hunger, b.plans[i].flesh, w.label() });
    }
    for (k.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const a = k.stockRow(i);
        const body = &b.stock.bodies[i];
        if (a.has(an.SF.SF_DEAD | an.SF.SF_GONE)) continue;
        try out.print("livestock {s} #{d:.0} age {d:.2}/{d:.2} health {d:.3} hunger {d:.2} thirst {d:.2} flesh {d:.2} wound {d:.2} lame {d:.2} sick {}\n", .{ if (a.kind == sp.GOAT) @as([]const u8, "goat") else "pig", a.number, a.age, a.life, a.health, a.hunger, a.thirst, body.flesh, body.wound.depth, body.lame, b.stock.illness[i].left > 0 });
    }
    const side: u32 = @intCast(park.world.get().map.n);
    for (b.ecology.nests.items) |nest| {
        try out.print("nest {d} {s} x {d} z {d} eggs {d} days {d:.3} parents {d}/{d}\n", .{ nest.id, species[nest.species].id, nest.cell % side, nest.cell / side, nest.count, nest.days, nest.mother, nest.sire });
    }
}

const t = std.testing;
fn testIsland() ![]u8 {
    var data = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    defer park.world.shutdown();
    return (try @import("../../world/island.zig").leveled(t.allocator, &data, 987, 128, .sandbox)).bytes;
}

fn testOpen(bytes: []const u8) !Simulation {
    const input = try @import("../../saves/format.zig").Capture.parse(bytes);
    try @import("../simulation/simulation.zig").loadMap(input, t.allocator);
    var s = try Simulation.init(input, t.allocator);
    s.progress.mode = .reserve;
    prepare(&s);
    return s;
}

test "wildlife office validates orders, protects handles and keeps names and animal care" {
    const bytes = try testIsland();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try testOpen(bytes);
    defer s.deinit();
    var event: events.Event = .{ .tick = 0, .kind = undefined };
    try apply(&s, .{ .release = .{ .species = "edmontosaurus", .x = 64, .z = 7 } }, 1, &event);
    const h = event.subject.?;
    try apply(&s, .{ .rename = .{ .subject = h, .name = "Hazel 🦕" } }, 2, &event);
    try t.expectError(error.InvalidAnimalName, apply(&s, .{ .rename = .{ .subject = h, .name = "bad\nname" } }, 3, &event));
    try t.expectError(error.ParkRequired, apply(&s, .{ .spay = h }, 4, &event));
    try t.expect(!frightens(&s, h));
    try t.expect(!canReturnHome(&s, h) and !returnHome(&s, h) and homeCell(&s, h) == null);
    try t.expect(sedate(&s, h));
    try t.expect(load(&s, h));
    convey(&s, h, .{ .x = 100, .y = 6, .z = 100 });
    try t.expect(unload(&s, h, 7 * 128 + 64));
    const w = &s.population.?.herd.plans[h.index].wild;
    try t.expectEqualStrings("Hazel 🦕", w.label());
    try t.expectEqual(300, spayCost(&s, h));
    s.progress.mode = .park;
    w.spay_wanted = true;
    try t.expect(canSpay(&s, h));
    sterilize(&s, h);
    try t.expect(w.sterile and !w.spay_wanted);
    try advance(&s);
    try validate(&s);
    var writer: std.Io.Writer.Allocating = .init(t.allocator);
    defer writer.deinit();
    try inspect(&s, &writer.writer);
    try t.expect(std.mem.indexOf(u8, writer.written(), "Hazel 🦕") != null);
}
test "wildlife founder herds use shoreline, live and egg limits and a shared stock census" {
    const bytes = try testIsland();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try testOpen(bytes);
    defer s.deinit();
    var expected: usize = 36;
    for ([_]u16{ 12, 8, 6, 6, 10, 6, 5, 12, 10, 5, 4, 3, 2, 2, 3 }) |n| expected += n;
    try t.expectEqual(expected, try stockIsland(&s, .{ .avoid = &.{7 * 128 + 64} }));
    const b = &s.population.?.herd;
    const first = @import("stock_birth.zig").census(b);
    try t.expectEqual(36, first.stock);
    try t.expectEqual(expected - 36, first.dinosaurs);
    try t.expectEqual(1500 - expected, try fillIsland(&s, 1500));
    try t.expectEqual(0, try fillIsland(&s, 1500));
    try t.expectError(error.AnimalLimit, tryMore(&s));
    try validate(&s);
}
fn tryMore(s: *Simulation) !void {
    var ev: events.Event = .{ .kind = undefined, .tick = 0 };
    try apply(s, .{ .livestock = .{ .kind = .goat, .x = 64, .z = 7 } }, 2, &ev);
}

test "wildlife clutch inherits traits and survives a checkpoint before hatching" {
    const start = try testIsland();
    defer t.allocator.free(start);
    const eggs = blk: {
        defer park.world.shutdown();
        var s = try testOpen(start);
        defer s.deinit();
        const p = &s.population.?;
        const data = s.catalog.?.data();
        const mother = try hatch.founder(p, data, .{ .species = "edmontosaurus", .x = 64, .z = 7 }, false);
        _ = try hatch.founder(p, data, .{ .species = "edmontosaurus", .x = 64, .z = 9 }, true);
        p.herd.plans[mother.index].wild.breed_days = p.herd.plans[mother.index].wild.kind.profile().every;
        for (0..clock.HZ) |_| try s.step();
        const nests = p.herd.ecology.nests.items;
        try t.expectEqual(1, nests.len);
        try t.expectEqual(1, nests[0].mother);
        try t.expectEqual(2, nests[0].sire);
        try t.expect(nests[0].count >= 2 and nests[0].count <= 4);
        nests[0].days = 1 / data.settings.day_length;
        break :blk try s.checkpoint(t.allocator);
    };
    defer t.allocator.free(eggs);
    defer park.world.shutdown();
    var s = try testOpen(eggs);
    defer s.deinit();
    const p = &s.population.?;
    const count: usize = p.herd.ecology.nests.items[0].count;
    for (0..clock.HZ) |_| try s.step();
    try t.expectEqual(0, p.herd.ecology.eggCount());
    try t.expectEqual(count + 2, p.registry.count(.dinosaur));
    for (2..count + 2) |i| {
        const w = &p.herd.plans[i].wild;
        try t.expect(w.from_nest and w.mother == 1 and w.sire == 2 and w.band != 0 and w.birth_tick == 2 * clock.HZ);
        try t.expect(w.gene(p.herd.plans[i].growth.build).valid());
    }
}

test "wildlife stock courtship survives saving and young follow a living mother" {
    const start = try testIsland();
    defer t.allocator.free(start);
    const ready = blk: {
        defer park.world.shutdown();
        var s = try testOpen(start);
        defer s.deinit();
        const b = &s.population.?.herd;
        _ = try @import("stock_birth.zig").grown(b, sp.GOAT, 64, 7);
        _ = try @import("stock_birth.zig").grown(b, sp.GOAT, 64, 9);
        for (0..clock.HZ) |_| try s.step();
        const k = b.kernel;
        try t.expect(k.stockRow(0).band > 0 and k.stockRow(0).band == k.stockRow(1).band);
        b.stock.social[0].breed_days = @import("stock_birth.zig").litter_days - 1e-5;
        break :blk try s.checkpoint(t.allocator);
    };
    defer t.allocator.free(ready);
    defer park.world.shutdown();
    var s = try testOpen(ready);
    defer s.deinit();
    const b = &s.population.?.herd;
    for (0..2 * clock.HZ) |_| try s.step();
    try t.expect(b.kernel.stock.used >= 3 and b.kernel.stock.used <= 5);
    const young = b.kernel.stockRow(2);
    try t.expect(b.stock.social[2].born and young.mother == 0 and young.growth < 1);
    try t.expect(young.hunger == 0 and young.thirst == 0);
    try t.expect(catchJob(&s, 0) == null and catchCell(&s, 1, 0) == null and !deliver(&s, 1, 0));
}

test "wildlife control walks a dinosaur and a pig through the ordinary kernel and returns both to AI" {
    const start = try testIsland();
    defer t.allocator.free(start);
    defer park.world.shutdown();
    var s = try testOpen(start);
    defer s.deinit();
    const p = &s.population.?;
    const h = try hatch.founder(p, s.catalog.?.data(), .{ .species = "edmontosaurus", .x = 64, .z = 7 }, false);
    const pig = try @import("stock_birth.zig").grown(&p.herd, sp.PIG, 64, 11);
    try t.expect(controllable(&s, h) and stockControllable(&s, pig));
    const a = stockAt(&s, pig).?;
    const d = p.herd.kernel.dinoRow(h.index);
    d.hunger = 0.6;
    a.hunger = 0.6;
    const z = d.z;
    const pig_z = a.z;
    // A grazer kicks too (every animal has an attack).
    try t.expect(try strike(&s, h, 0, 1));
    try t.expect(try strikeStock(&s, pig, 0, 1));
    for (0..2 * clock.HZ) |_| {
        try steer(&s, h, 0, 1, false, false);
        try steerStock(&s, pig, 0, 1, true, false);
        try s.step();
    }
    try t.expect(d.z > z and a.z > pig_z);
    try steer(&s, h, 0, 0, false, false);
    try steerStock(&s, pig, 0, 0, false, false);
    try t.expect(!try drink(&s, h) and !try drinkStock(&s, pig));
    try t.expect(try feed(&s, h));
    try t.expect(try feedStock(&s, pig));
    for (0..2 * clock.HZ) |_| try s.step();
    try t.expect(d.hunger < 0.6 and a.hunger < 0.6);
    releaseStock(&s, pig);
    releaseControl(&s, h);
    try t.expect(!a.has(an.SF.SF_CONTROLLED) and d.dflags == 0);
    try t.expectEqual(0, try takeForage(&s, -1, 1));
}

test "wildlife hunters take the last of a species like any other prey and a kill records the actual location" {
    const start = try testIsland();
    defer t.allocator.free(start);
    defer park.world.shutdown();
    var s = try testOpen(start);
    defer s.deinit();
    const p = &s.population.?;
    const data = s.catalog.?.data();
    const h = try hatch.founder(p, data, .{ .species = "tyrannosaurus", .x = 64, .z = 7 }, true);
    const victim = try hatch.founder(p, data, .{ .species = "thescelosaurus", .x = 64, .z = 8 }, true);
    const b = &p.herd;
    const k = b.kernel;
    const hunter = k.dinoRow(h.index);
    const prey = k.dinoRow(victim.index);
    hunter.hunger = 0.65;
    const plan = &b.plans[h.index];
    k.buildIndex();
    const region = an.Ground.now().regionOf(hunter.x, hunter.z);
    for ([_]f64{ 0.65, 0.92 }) |hunger| {
        hunter.hunger = hunger;
        try t.expectEqual(victim.index, hunting.nearest(b, hunter, plan, region).?.row);
    }
    prey.health = 0.001;
    // Facing its prey, or the prey is gone before it has turned round.
    hunter.heading = std.math.atan2(prey.x - hunter.x, prey.z - hunter.z);
    plan.think = 0;
    for (0..45) |_| if (!prey.has(sp.DEAD)) try s.step();
    try t.expect(prey.has(sp.DEAD));
    try t.expect(plan.wild.killed_tick != 0 and plan.wild.kill_x == prey.x and plan.wild.kill_z == prey.z);
    try t.expectEqual(1, s.dinosaur_stats.deaths);
    try t.expectEqual(1, s.dinosaur_stats.kills);
}

test "wildlife swimmers use connected water and share a recovering fish stock" {
    const bytes = try testIsland();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try testOpen(bytes);
    defer s.deinit();
    const m = &park.world.get().map;
    const b = &s.population.?.herd;
    const fish = @import("fishery.zig");
    const pool = try fish.pool(b, m.regionLargest());
    try t.expect(pool.cells.items.len > 0);
    const cell = pool.cells.items[0];
    const bank = pool.bank(cell).?;
    var rng = park.rng.at(10, 20, 30, 40);
    const cap = fish.capacity(fish.patchOf(cell));
    try t.expect(cap >= 10);
    try t.expectApproxEqAbs(0.96 * cap, try fish.take(b, cell, cap, &rng), 1e-6);
    try t.expectApproxEqAbs(0.04, fish.density(b, cell), 1e-6);
    b.kernel.pasture.clock += b.kernel.tune.Game_DAY_LENGTH;
    try t.expect(fish.density(b, cell) > 0.04);
    var chosen: ?Handle = null;
    for (m.regionInfo(m.regionLargest()).?.cells) |c| {
        if (@abs(@rem(c, m.n) - @rem(bank, m.n)) + @abs(@divTrunc(c, m.n) - @divTrunc(bank, m.n)) > 6) continue;
        chosen = hatch.founder(&s.population.?, s.catalog.?.data(), .{ .species = "spinosaurus", .x = @intCast(@rem(c, m.n)), .z = @intCast(@divTrunc(c, m.n)) }, true) catch continue;
        break;
    }
    const h = chosen orelse return error.NoLand;
    b.kernel.dinoRow(h.index).hunger = 0.85;
    const p = &b.plans[h.index];
    var swam = false;
    for (0..1800) |_| {
        try s.step();
        if (b.kernel.dinoRow(h.index).state == DS.DS_SWIM) swam = true;
        if (p.wild.water.catch_tick != 0) break;
    }
    try t.expect(swam);
    try t.expect(p.wild.water.catch_tick > 0 and p.wild.water.balance > 0);
    const save = try s.checkpoint(t.allocator);
    defer t.allocator.free(save);
    try validate(&s);
}

test "wildlife flyer resumes in the air and fishes from the bank" {
    const start = try testIsland();
    defer t.allocator.free(start);
    const midair = blk: {
        defer park.world.shutdown();
        var s = try testOpen(start);
        defer s.deinit();
        const p = &s.population.?;
        const h = try hatch.founder(p, s.catalog.?.data(), .{ .species = "quetzalcoatlus", .x = 64, .z = 7 }, false);
        const d = p.herd.kernel.dinoRow(h.index);
        const w = &p.herd.plans[h.index].wild;
        d.hunger = 0.8;
        for (0..120) |_| {
            try s.step();
            if (w.airborne and w.air.elapsed > 3) break;
        }
        try t.expect(w.airborne and w.food == .fish);
        try t.expect(d.y > w.air.y + 2);
        try t.expect(!controllable(&s, h));
        break :blk try s.checkpoint(t.allocator);
    };
    defer t.allocator.free(midair);
    defer park.world.shutdown();
    var s = try testOpen(midair);
    defer s.deinit();
    const b = &s.population.?.herd;
    const w = &b.plans[0].wild;
    try t.expect(w.airborne);
    for (0..600) |_| {
        try s.step();
        if (w.water.catch_tick > 0) break;
    }
    try t.expect(!w.airborne and w.water.catch_tick > 0 and b.ecology.caught > 0);
    const d = b.kernel.dinoRow(0);
    const c = park.world.get().map.cellOf(d.x, d.z);
    try t.expect(!park.world.get().map.isWater(c.x, c.z));
    try t.expect(d.hunger < 0.8);
}

test "wildlife applies persistent pressure to the occupied fence edge" {
    const start = try testIsland();
    defer t.allocator.free(start);
    defer park.world.shutdown();
    var s = try testOpen(start);
    defer s.deinit();
    const p = &s.population.?;
    const h = try hatch.founder(p, s.catalog.?.data(), .{ .species = "tyrannosaurus", .x = 64, .z = 7 }, true);
    s.progress.mode = .park;
    prepare(&s);
    try @import("../../world/edit.zig").apply(&s, &.{.{ .tool = .fence, .x = 64, .z = 9 }});
    const e = @import("../../world/edit_fence.zig").Edge{ .axis = .x, .x = 64, .z = 9 };
    const m = &park.world.get().map;
    const d = p.herd.kernel.dinoRow(h.index);
    const plan = &p.herd.plans[h.index];
    // Parallel to the panel, close enough for its snout to cross if
    // the attack simply snaps the whole animal to the edge midpoint.
    d.heading = std.math.pi * 0.5;
    var shapes: [3]park.map.Shape = undefined;
    try t.expectEqual(0, m.bodyFence(d.x, d.z, d.heading, park.animals.Animals.bodyOf(d, &shapes), park.map.BODY_ALL));
    plan.wild.edge = e.id();
    d.state = DS.DS_RAMPAGE;
    plan.timer = 40;
    try t.expectEqual(escaped(&s, h), frightens(&s, h));
    const revision = s.input.graph_version;
    try @import("wild_fence.zig").advance(&s, h.index);
    try t.expectEqual(revision, s.input.graph_version);
    try t.expectEqual(0, m.bodyFence(d.x, d.z, d.heading, park.animals.Animals.bodyOf(d, &shapes), park.map.BODY_ALL));
    for (0..600) |_| {
        // It comes round to the panel as its routine would (`faceEdge`).
        _ = @import("../dinosaurs/behavior.zig").turnTo(park.animals.Ground.now(), d, std.math.atan2(129 - d.x, 18 - d.z), clock.TICK);
        try @import("wild_fence.zig").advance(&s, h.index);
        if (d.state != DS.DS_RAMPAGE) break;
    }
    try t.expectEqual(park.map.FENCE_NONE, m.fence_h[e.index(128)]);
    try t.expectEqual(revision + 1, s.input.graph_version);
}

test "wildlife reserve action and records agree with a stocked island" {
    const start = try testIsland();
    defer t.allocator.free(start);
    defer park.world.shutdown();
    var s = try testOpen(start);
    defer s.deinit();
    var event: events.Event = .{ .tick = 0, .kind = undefined };
    try apply(&s, .{ .stock_island = 0 }, 1, &event);
    try t.expectEqual(130, event.value);
    for (0..clock.HZ) |_| try s.step();
    const r = @import("../survival/reserve.zig");
    const c = r.census(&s);
    try t.expectEqual(130, c.used());
    try t.expectEqual(20, c.animals[r.goat].living());
    try t.expectEqual(16, c.animals[r.pig].living());
    var writer: std.Io.Writer.Allocating = .init(t.allocator);
    defer writer.deinit();
    try r.inspect(&s, &writer.writer);
    try t.expect(std.mem.indexOf(u8, writer.written(), "species goat males 10 females 10") != null);
}

fn testBlow(s: *Simulation, recover: bool) !events.Event {
    const controls = @import("../survival/control_time.zig");
    while (s.events.pop() != null) {}
    try s.submit(.{ .survival = .harvest });
    try controls.advance(s, 420_000_000 * controls.per_ns);
    if (recover) try controls.advance(s, 300_000_000 * controls.per_ns);
    while (s.events.pop()) |e| {
        if (e.kind == .survival_action and !std.mem.eql(u8, e.detail, "harvest")) return e;
    }
    return error.MissingContact;
}

test "survival camp keeps material costs, completed work, perishable food and the last life through reload" {
    const owner = @import("../player/owner.zig");
    const camp = @import("../survival/camp.zig");
    const surv = @import("../survival/survival.zig");
    const start = try testIsland();
    defer t.allocator.free(start);
    const camped = blk: {
        defer park.world.shutdown();
        var s = try testOpen(start);
        defer s.deinit();
        const m = &park.world.get().map;
        const where = m.cellCenter(64, 7);
        try s.submit(.{ .owner = .{ .place = .{ .x = where.x, .z = where.z } } });
        const st = &s.survival;
        try t.expectError(error.MoreWoodRequired, s.submit(.{ .survival = .{ .build = .fire } }));
        try s.submit(.{ .edit = &.{ .{ .tool = .clear, .x = 62, .z = 6, .width = 5, .depth = 6 }, .{ .tool = .tree, .x = 64, .z = 8 } } });
        for (0..4) |_| _ = try testBlow(&s, true);
        try t.expectEqual(4, st.life.pack.wood);
        try t.expectEqual(2, st.life.pack.fiber);
        try t.expectEqual(0, m.treeAt(64, 8));
        try s.submit(.{ .survival = .make_bandage });
        try t.expectEqual(3, st.life.pack.bandage);
        try s.submit(.{ .survival = .{ .build = .fire } });
        try t.expectEqual(1, st.life.pack.wood);
        try t.expectEqual(360, st.sites.items[0].remaining);
        st.life.pack.add(.raw, 2, 452);
        try s.submit(.{ .survival = .use });
        try t.expectEqual(2, st.life.pack.cooked);
        try t.expectEqual(0, st.life.pack.raw);
        try s.submit(.{ .survival = .eat });
        try s.submit(.{ .survival = .sip });
        try t.expectEqual(3, st.life.water);
        try owner.place(&s, where.x, where.z, std.math.pi * 0.5);
        st.life.pack.wood = 2;
        try s.submit(.{ .survival = .{ .build = .fence } });
        try t.expectEqual(0, st.life.pack.wood);
        try t.expect(!m.gateBetween(64, 7, 65, 7));
        st.life.pack.wood = 40;
        try t.expectError(error.FenceAlreadyHere, s.submit(.{ .survival = .{ .build = .fence } }));
        try s.submit(.{ .survival = .{ .build = .gate } });
        try t.expect(m.gateBetween(64, 7, 65, 7));
        try t.expectError(error.GateAlreadyExists, s.submit(.{ .survival = .{ .build = .gate } }));
        try t.expectEqual(37, st.life.pack.wood);
        _ = try testBlow(&s, true);
        try t.expectEqual(1, camp.workLeft(&s));
        _ = try testBlow(&s, true);
        try t.expectEqual(38, st.life.pack.wood);
        const origin = m.cellCenter(64, 9);
        try owner.place(&s, origin.x, origin.z, 0);
        try s.submit(.{ .survival = .{ .build = .cabin } });
        const id = st.life.home;
        try t.expect(camp.cabin(&s, id));
        try t.expectEqual(8, st.life.pack.wood);
        s.owner.mode = .room;
        s.owner.lot = id;
        s.owner.energy = 0.3;
        try s.submit(.{ .survival = .{ .stash = .{ .item = .cooked } } });
        try s.submit(.{ .survival = .rest });
        for (0..30) |_| try s.step();
        try t.expect(s.owner.energy > 0.3 and st.life.asleep);
        try t.expectApproxEqAbs(2, camp.contents(&s, id).cooked_age, 0.001);
        try t.expectApproxEqAbs(358, st.sites.items[0].remaining, 0.001);
        try s.submit(.{ .survival = .wake });
        try owner.place(&s, origin.x, origin.z, 0);
        s.owner.thirst = 1;
        s.owner.health = 0.0001;
        try s.step();
        try t.expect(s.owner.dead);
        try t.expectEqual(surv.Cause.thirst, st.records.last_cause);
        try t.expectEqual(8, st.drop.?.bag.wood);
        try t.expectEqual(0, st.life.pack.wood);
        try surv.validate(&s);
        break :blk try s.checkpoint(t.allocator);
    };
    defer t.allocator.free(camped);
    defer park.world.shutdown();
    var s = try testOpen(camped);
    defer s.deinit();
    const st = &s.survival;
    try t.expect(s.owner.dead and st.drop != null);
    try s.submit(.{ .survival = .respawn });
    try t.expect(!s.owner.dead and s.owner.exposed());
    try t.expectEqual(1, s.owner.health);
    try t.expectEqual(1, st.records.deaths);
    try t.expectEqual(4, st.life.water);
    try s.submit(.{ .survival = .use });
    try t.expectEqual(8, st.life.pack.wood);
    try t.expect(st.drop == null);
    try t.expectEqual(1, st.records.rescued_packs);
    try t.expectEqual(1, camp.contents(&s, st.life.home).cooked);
    try surv.validate(&s);
}

test "survival axe strikes the posed dinosaur once, reacts and saves its wound and recovery" {
    const start = try testIsland();
    defer t.allocator.free(start);
    const surv = @import("../survival/survival.zig");
    const bytes = blk: {
        defer park.world.shutdown();
        var s = try testOpen(start);
        defer s.deinit();
        const m = &park.world.get().map;
        const at = m.cellCenter(64, 7);
        const h = try hatch.founder(&s.population.?, s.catalog.?.data(), .{ .species = "allosaurus", .x = 64, .z = 8 }, true);
        try s.submit(.{ .owner = .{ .place = .{ .x = at.x, .z = at.z } } });
        const b = &s.population.?.herd;
        const d = b.kernel.dinoRow(h.index);
        d.heading = std.math.pi * 0.5;
        const hp = d.health;
        const e = try testBlow(&s, false);
        try t.expectEqualStrings("game_hit", e.detail);
        try t.expect(e.subject.?.eql(h));
        try t.expect(d.health < hp and d.health > 0);
        try t.expect(b.plans[h.index].impact.flinch > 0);
        try t.expectEqual(surv.gear.axe_ticks - 6, s.survival.gear.axe);
        const wounded = d.health;
        try t.expectError(error.GearBusy, s.submit(.{ .survival = .harvest }));
        try t.expectEqual(wounded, d.health);
        try t.expectEqual(0, s.survival.gear.current.shots);
        break :blk try s.checkpoint(t.allocator);
    };
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try testOpen(bytes);
    defer s.deinit();
    try t.expect(s.population.?.herd.kernel.dinoRow(0).health < 1);
    try t.expectEqual(surv.gear.axe_ticks - 6, s.survival.gear.axe);
}

test "survival axe swings through empty air and reaches low livestock without spending rifle rounds" {
    const start = try testIsland();
    defer t.allocator.free(start);
    defer park.world.shutdown();
    var s = try testOpen(start);
    defer s.deinit();
    const surv = @import("../survival/survival.zig");
    const m = &park.world.get().map;
    const at = m.cellCenter(64, 8);
    try tryMore(&s);
    try s.submit(.{ .owner = .{ .place = .{ .x = at.x, .z = at.z } } });
    const b = &s.population.?.herd;
    const goat = b.kernel.stockRow(0);
    const g = &s.survival.gear;
    var e = try testBlow(&s, false);
    try t.expectEqualStrings("axe_miss", e.detail);
    try t.expectEqual(surv.gear.axe_ticks - 6, g.axe);
    try t.expect(!goat.has(an.SF.SF_DEAD));
    try @import("../survival/control_time.zig").advance(&s, 300_000_000 * @import("../survival/control_time.zig").per_ns);
    s.owner.yaw = std.math.atan2(goat.x - s.owner.x, goat.z - s.owner.z);
    s.owner.pitch = 0;
    const rounds = g.loaded;
    // The blade must stop at the fence. Once removed, the same swing
    // contacts the goat below the line of sight.
    const edge = @as(i64, 8) * m.n + 64;
    _ = m.setEdge(0, edge, park.map.FENCE_BASIC);
    try t.expect(!try @import("wild_target.zig").swing(&s, &e));
    try t.expect(!goat.has(an.SF.SF_DEAD));
    _ = m.setEdge(0, edge, park.map.FENCE_NONE);
    e = try testBlow(&s, false);
    try t.expectEqualStrings("game_down", e.detail);
    try t.expect(goat.has(an.SF.SF_DEAD));
    try t.expectEqual(1, g.current.stock);
    try t.expectEqual(rounds, g.loaded);
    try t.expectEqual(0, g.current.shots);
    try s.submit(.{ .survival = .use });
    try t.expect(s.survival.life.pack.raw > 0);
}

test "survival axe cannot graze livestock just behind a fence" {
    const target = @import("wild_target.zig");
    const start = try testIsland();
    defer t.allocator.free(start);
    defer park.world.shutdown();
    var s = try testOpen(start);
    defer s.deinit();
    const m = &park.world.get().map;
    try tryMore(&s);
    const goat = s.population.?.herd.kernel.stockRow(0);
    const boundary = 8 * m.cellSize();
    try @import("../player/owner.zig").place(&s, goat.x, boundary + 1.55, std.math.pi);
    s.owner.pitch = 0;
    goat.y = s.owner.y;
    const edge = @as(i64, 8) * m.n + 64;
    _ = m.setEdge(0, edge, park.map.FENCE_BASIC);

    // The downward ray passes close enough to the torso on this side
    // of the fence for the shared ranged picker to accept the goat.
    var ray = target.Line.from(&s.owner, 0, -0.76);
    ray.origin[1] -= 0.27;
    var e: events.Event = .{ .tick = 0, .kind = undefined };
    for ([_]f64{ 0.001, 0.30 }) |gap| {
        goat.z = boundary - gap;
        try t.expect(ray.livestock(&s, 2.15, 0.12) != null);
        try t.expect(!try target.swing(&s, &e));
        try t.expect(!goat.has(an.SF.SF_DEAD));
        try t.expectEqual(0, s.survival.gear.current.stock);
    }
    _ = m.setEdge(0, edge, park.map.FENCE_NONE);
    try t.expect(try target.swing(&s, &e));
    try t.expect(goat.has(an.SF.SF_DEAD));
}

test "survival nearby carnivores notice an exposed owner and leave a treatable wound" {
    const start = try testIsland();
    defer t.allocator.free(start);
    defer park.world.shutdown();
    var s = try testOpen(start);
    defer s.deinit();
    const where = park.world.get().map.cellCenter(64, 7);
    _ = try hatch.founder(&s.population.?, s.catalog.?.data(), .{ .species = "tyrannosaurus", .x = 64, .z = 8 }, true);
    try s.submit(.{ .owner = .{ .place = .{ .x = where.x, .z = where.z } } });
    // It has to turn to them first, and the jaws take a moment to close.
    var ticks: usize = 0;
    while (s.owner.health == 1 and ticks < 60) : (ticks += 1) try s.step();
    try t.expect(s.owner.health < 1 and s.owner.maulings == 1 and s.survival.life.bleed > 0);
    try s.submit(.{ .survival = .bandage });
    try t.expectEqual(0, s.survival.life.bleed);
    try t.expectEqual(1, s.survival.life.pack.bandage);
    s.owner.spared_until = s.time.tick + 60;
    const hp = s.owner.health;
    for (0..30) |_| try s.step();
    try t.expectEqual(hp, s.owner.health);
}

test "wildlife a carnivore bites an exposed owner in a park as in a reserve" {
    const start = try testIsland();
    defer t.allocator.free(start);
    defer park.world.shutdown();
    var s = try testOpen(start);
    defer s.deinit();
    const where = park.world.get().map.cellCenter(64, 7);
    _ = try hatch.founder(&s.population.?, s.catalog.?.data(), .{ .species = "tyrannosaurus", .x = 64, .z = 8 }, true);
    s.progress.mode = .sandbox;
    prepare(&s);
    try t.expect(!s.population.?.herd.kernel.env.reserve);
    try s.submit(.{ .owner = .{ .place = .{ .x = where.x, .z = where.z } } });
    for (0..30) |_| if (s.owner.health == 1) try s.step();
    try t.expect(s.owner.health < 1);
}

test "wildlife a played goat turning to strike or bolting comes round the same after a reload" {
    const birth = @import("stock_birth.zig");
    const start = try testIsland();
    defer t.allocator.free(start);
    defer park.world.shutdown();
    for ([_]bool{ true, false }) |strikes| {
        var mid: []u8 = &.{};
        defer t.allocator.free(mid);
        var number: u32 = 0;
        park.world.shutdown();
        const want = blk: {
            var s = try testOpen(start);
            defer s.deinit();
            const b = &s.population.?.herd;
            number = try birth.grown(b, sp.GOAT, 64, 11);
            const a = stockAt(&s, number).?;
            a.heading, a.pheading = .{ 0, 0 };
            if (strikes) {
                try t.expect(try strikeStock(&s, number, 0.1, -1));
            } else {
                a.state = an.ST.ST_FLEE;
                a.scare_t = 20;
                a.threat_x, a.threat_z = .{ a.x - 0.5, a.z + 20 };
                a.put(an.SF.SF_THREAT, true);
            }
            for (0..3) |_| try s.step();
            try t.expect(b.kernel.stock_turn.items[0] > 0.5);
            mid = try s.checkpoint(t.allocator);
            for (0..6) |_| try s.step();
            break :blk [_]f64{ a.heading, a.x, a.z };
        };
        park.world.shutdown();
        var s = try testOpen(mid);
        defer s.deinit();
        for (0..6) |_| try s.step();
        const a = stockAt(&s, number).?;
        try t.expectEqual(want, [_]f64{ a.heading, a.x, a.z });
    }
}

test "wildlife played pig swims after reload and an island Deinosuchus can follow" {
    const scene = @import("../missions/scenario.zig");
    const Capture = @import("../../saves/format.zig").Capture;
    var data = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    defer park.world.shutdown();
    const island = try scene.start(t.allocator, &data, .pig, false);
    defer t.allocator.free(island.bytes);
    const mid = blk: {
        var s = try Simulation.init(try Capture.parse(island.bytes), t.allocator);
        defer s.deinit();
        try s.submit(.{ .scenario = .begin });
        try s.step();
        // Like the shipping mission check, put the player in a lake just
        // outside ambush range. Leave all 32 hunters at their start sites.
        const m = &park.world.get().map;
        const pt = m.cellCenter(40, 32);
        const pig = stockAt(&s, s.scenario.stock).?;
        pig.x, pig.y, pig.z = .{ pt.x, pt.y, pt.z };
        // Facing the way it will swim, since it turns in a curve.
        pig.heading, pig.pheading = .{ std.math.pi / 2.0, std.math.pi / 2.0 };
        pig.hunger = 0.45;
        try t.expect(control.swimming(pig) and !m.isSea(40, 32));
        try t.expect(!try feedStock(&s, s.scenario.stock));
        try s.submit(.{ .scenario = .{ .input = .{ .yaw = std.math.pi / 2.0, .forward = 1, .running = true, .ticks = 6 } } });
        for (0..4) |_| try s.step();
        try t.expect(pig.x > pt.x and pig.speed <= 2.001 and control.swimming(pig));
        break :blk try s.checkpoint(t.allocator);
    };
    defer t.allocator.free(mid);
    var s = try Simulation.init(try Capture.parse(mid), t.allocator);
    defer s.deinit();
    const b = &s.population.?.herd;
    const pig = stockAt(&s, s.scenario.stock).?;
    var pursued = false;
    for (0..125) |_| {
        try s.step();
        if (s.scenario.status == .lost) break;
        for (b.kernel.d_live, 0..) |live, i| {
            if (live == 0 or b.plans[i].wild.kind != .deinosuchus or b.plans[i].wild.pursuit < 0) continue;
            const d = b.kernel.dinoRow(i);
            if (d.state == DS.DS_SWIM and an.hyp(d.x - pig.x, d.z - pig.z) < 8) pursued = true;
        }
    }
    try t.expect(pursued and control.swimming(pig) and pig.health < 1);
    try t.expectEqual(.lost, s.scenario.status);
}

test "wildlife played pig takes seasonal fruit then eats goat carrion instead of grass" {
    const start = try testIsland();
    defer t.allocator.free(start);
    defer park.world.shutdown();
    var s = try testOpen(start);
    defer s.deinit();
    const b = &s.population.?.herd;
    const m = &park.world.get().map;
    const n = try @import("stock_birth.zig").grown(b, sp.PIG, 64, 9);
    _ = try @import("stock_birth.zig").grown(b, sp.GOAT, 64, 7);
    const pig = stockAt(&s, n).?;
    const old = pig.*;
    const cell = for (0..m.flags.len) |j| {
        const c: i32 = @intCast(j);
        if (forageLeft(&s, c) < 0.2) continue;
        const pt = m.cellCenter(@rem(c, m.n), @divTrunc(c, m.n));
        pig.x, pig.y, pig.z = .{ pt.x, pt.y, pt.z };
        break c;
    } else return error.MissingFruit;
    pig.hunger = 0.7;
    try t.expect(try feedStock(&s, n));
    try t.expectEqual(an.ST.ST_FORAGE, pig.state);
    try t.expectApproxEqAbs(1 - 0.07 * 12.0 / 35.0, forageLeft(&s, cell), 1e-6);
    try t.expect(pig.hunger < 0.69);
    releaseStock(&s, n);
    pig.* = old;
    pig.hunger = 0.65;
    const goat = b.kernel.stockRow(1);
    goat.x, goat.z = .{ pig.x, pig.z + 1 };
    @import("../dinosaurs/hunting.zig").perish(b, 1, goat, false);
    const meat = b.stock.extra[1].meat_kg;
    try t.expect(try feedStock(&s, n));
    try t.expectEqual(an.ST.ST_SCAVENGE, pig.state);
    for (0..clock.HZ) |_| try s.step();
    try t.expect(b.stock.extra[1].meat_kg < meat and pig.hunger < 0.65);
}

test "survival reserve searches, saves a radio call, retries a missed pickup and retains the journal" {
    const station = @import("../survival/survival_outpost.zig");
    const owner = @import("../player/owner.zig");
    const entry = @import("../buildings/building_site.zig");
    const data = @import("../../integration/catalog.zig");
    const archive = blk: {
        var catalog = try data.Catalog.defaults(t.allocator);
        defer catalog.deinit();
        defer park.world.shutdown();
        break :blk (try @import("../../world/island.zig").startLeveled(t.allocator, &catalog, 1002, 128, .reserve, .empty)).bytes;
    };
    defer t.allocator.free(archive);
    const called = blk: {
        defer park.world.shutdown();
        var s = try testOpen(archive);
        defer s.deinit();
        const m = &park.world.get().map;
        const st = &s.survival.outpost;
        try t.expect(st.truck != null and st.count > 5);
        try t.expectError(error.HiddenBuilding, @import("../buildings/construction.zig").demolish(&s, st.sites[0].lot));
        // All radio sites connect to the same landing, even after the
        // other lots have been installed and the region graph rebuilt.
        var relay: park.map.Point = undefined;
        for (st.list()) |site| {
            const lot = s.buildings.get(site.lot).?;
            const front = entry.front(128, lot.definition(s.catalog.?.data()), lot.site);
            const where = station.point(@intCast(front));
            const cell = m.cellOf(where.x, where.z);
            try t.expectEqual(m.regionAt(64, 7), m.regionAt(cell.x, cell.z));
            if (site.kind == .relay) relay = where;
            if (!site.kind.searchable()) continue;
            try owner.place(&s, where.x, where.z, 0);
            if (site.crate != null) {
                // Pickups that no longer fit cannot block the radio.
                const carried = s.survival.life.pack;
                s.survival.gear.spare = 40;
                s.survival.life.pack = .{ .fiber = @import("../survival/camp_supplies.zig").fiber_max, .bandage = std.math.maxInt(u16), .wood = @import("../survival/camp_supplies.zig").wood_max };
                s.survival.drop = .{ .x = where.x, .z = where.z, .bag = .{ .wood = 1 } };
                try t.expect(@import("forage.zig").target(&s).outpost.act == .search);
                s.survival.life.pack = carried;
                s.survival.drop = null;
                s.survival.gear.spare = 39;
                try s.submit(.{ .survival = .use });
                try t.expectEqual(40, s.survival.gear.spare);
                try t.expect(station.target(&s).?.act == .search);
            }
            try s.submit(.{ .survival = .use });
            try t.expect(station.target(&s) == null);
        }
        try t.expectEqual(station.parts.len, st.found());
        try owner.place(&s, relay.x, relay.z, 0);
        try s.submit(.{ .survival = .use });
        try s.step();
        try t.expectEqual(station.Evacuation.called, st.flight);
        try t.expectEqual(station.radio_wait - 1, st.timer);
        try t.expectEqual(st.written, s.story.written);
        try t.expectEqual(station.relay_note, st.card.?.index);
        break :blk try s.checkpoint(t.allocator);
    };
    defer t.allocator.free(called);
    defer park.world.shutdown();
    var s = try testOpen(called);
    defer s.deinit();
    const st = &s.survival.outpost;
    const read = st.written;
    const original = s.owner;
    for (st.list(), 0..) |site, i| {
        if (site.crate == null) continue;
        const left = s.survival.gear.left[i];
        try t.expect(left >= 3 and left <= 8 and !site.opened);
        const lot = s.buildings.get(site.lot).?;
        const where = station.point(@intCast(entry.front(128, lot.definition(s.catalog.?.data()), lot.site)));
        try owner.place(&s, where.x, where.z, 0);
        s.survival.gear.spare = 0;
        try s.submit(.{ .survival = .use });
        try t.expectEqual(left, s.survival.gear.spare);
        try t.expect(st.list()[i].opened);
        try owner.place(&s, original.x, original.z, original.yaw);
        break;
    }
    try s.submit(.{ .survival = .notes });
    try t.expect(st.card == null);
    try s.submit(.{ .survival = .notes });
    try t.expectEqual(st.read[0], st.card.?.index);
    // Exercise each exact phase boundary without playing the clock out.
    for ([_]station.Evacuation{ .approaching, .landed, .leaving, .idle }) |next| {
        st.timer = 1;
        try s.step();
        try t.expectEqual(next, st.flight);
    }
    try t.expect(st.missed);
    try s.submit(.{ .survival = .use });
    for (0..2) |_| {
        st.timer = 1;
        try s.step();
    }
    try t.expectEqual(station.stay, st.timer);
    const pad = station.point(st.pad);
    try owner.place(&s, pad.x, pad.z, 0);
    try s.submit(.{ .survival = .use });
    try t.expect(!s.owner.active() and st.rescues == 1 and st.best == s.time.tick and st.found() == 0);
    for (st.list()) |site| try t.expect(!site.searched and !site.opened);
    try t.expectEqual(read, s.story.written);
    try @import("../survival/survival.zig").validate(&s);
    st.read[0] = 255;
    try t.expectError(error.InvalidOutpostNote, @import("../survival/survival.zig").validate(&s));
}

test "wildlife tree falls, allows use of its cell and regrows after a saved grazing recovery" {
    const trees = @import("wild_trees.zig");
    const plants = @import("wild_plants.zig");
    const archive = try testIsland();
    defer t.allocator.free(archive);
    const open = blk: {
        defer park.world.shutdown();
        var s = try testOpen(archive);
        defer s.deinit();
        // A park's trees return to their own spots. A reserve's spread.
        s.progress.mode = .sandbox;
        try s.submit(.{ .edit = &.{
            .{ .tool = .clear, .x = 60, .z = 5, .width = 9, .depth = 6 },
            .{ .tool = .tree, .x = 62, .z = 8 },
            .{ .tool = .giant_tree, .x = 64, .z = 8 },
            .{ .tool = .tree, .x = 66, .z = 8 },
        } });
        const m = &park.world.get().map;
        const b = &s.population.?.herd;
        const k = b.kernel;
        const grass = k.grass();
        const day = k.tune.Game_DAY_LENGTH;
        for ([_]i32{ 62, 64, 66 }) |x| {
            try b.ecology.plants.append(park.storage.host.allocator, .{ .cell = 8 * 128 + x, .leaves = 0.02, .strain = 0.99 });
        }
        grass.clock = 0.5 * day;
        plants.tend(&s);
        try t.expectEqual(3, b.ecology.lost_trees);
        try t.expect(plants.snag(b, 8 * 128 + 64));
        try s.submit(.{ .edit = &.{.{ .tool = .clear, .x = 62, .z = 8 }} });
        try t.expectEqual(2, b.ecology.plants.items.len);
        const before = s.input.graph_version;
        grass.clock += 3 * day;
        try trees.advance(&s);
        try t.expectEqual(before, s.input.graph_version);
        grass.clock += day;
        try trees.advance(&s);
        try t.expectEqual(before + 1, s.input.graph_version);
        try t.expectEqual(0, m.treeAt(64, 8));
        try t.expectEqual(0, m.treeAt(66, 8));
        try t.expect(b.ecology.plants.items[0].stage == .giant_seed);
        try s.submit(.{ .edit = &.{.{ .tool = .tree, .x = 66, .z = 8 }} });
        try t.expectEqual(1, b.ecology.plants.items.len);
        break :blk try s.checkpoint(t.allocator);
    };
    defer t.allocator.free(open);
    defer park.world.shutdown();
    var s = try testOpen(open);
    defer s.deinit();
    const m = &park.world.get().map;
    const b = &s.population.?.herd;
    const k = b.kernel;
    const grass = k.grass();
    const day = k.tune.Game_DAY_LENGTH;
    const before = s.input.graph_version;
    grass.clock += 11 * day;
    plants.tend(&s);
    try trees.advance(&s);
    try t.expectEqual(before, s.input.graph_version);
    grass.clock += day;
    _ = grass.graze(park.animals.Ground.now(), 64, 8, 0.8);
    try trees.advance(&s);
    try t.expectEqual(before, s.input.graph_version);
    grass.clock += grass.regrow;
    grass.rain += grass.regrow;
    const at = m.cellCenter(64, 8);
    try @import("../player/owner.zig").place(&s, at.x, at.z, 0);
    try trees.advance(&s);
    try t.expectEqual(0, m.treeAt(64, 8));
    s.owner.mode = .map;
    try trees.advance(&s);
    try t.expectEqual(park.map.TREE_GIANT, m.treeAt(64, 8));
    try t.expectEqual(0, m.treeAt(62, 8));
    try t.expectEqual(park.map.TREE, m.treeAt(66, 8));
    try t.expectEqual(0.3, b.ecology.plants.items[0].leaves);
    try t.expectEqual(3, b.ecology.lost_trees);
    grass.clock += 8 * day;
    plants.tend(&s);
    try t.expectEqual(0, b.ecology.plants.items.len);
}

test "survival night pack circles a lit camp and leaves tracks that expire" {
    const tracks = @import("../dinosaurs/animal_tracks.zig");
    const start = try testIsland();
    defer t.allocator.free(start);
    defer park.world.shutdown();
    var s = try testOpen(start);
    defer s.deinit();
    const m = &park.world.get().map;
    const where = m.cellCenter(64, 7);
    try s.submit(.{ .owner = .{ .place = .{ .x = where.x, .z = where.z } } });
    s.survival.life.pack.wood = 3;
    try s.submit(.{ .survival = .{ .build = .fire } });
    const h = try hatch.founder(&s.population.?, s.catalog.?.data(), .{ .species = "deinonychus", .x = 64, .z = 9 }, true);
    const b = &s.population.?.herd;
    const d = b.kernel.dinoRow(h.index);
    d.hunger = 0.1;
    d.thirst = 0.1;
    s.time.tick = economy.dayTicks(s.catalog.?.data());
    for (0..90) |_| try s.step();
    try t.expect(@import("../dinosaurs/hunting_owner.zig").circling(&s, h.index));
    try t.expectEqual(1, s.owner.health);
    const st = b.ecology.tracks.?;
    try t.expect(st.len > 0);
    const mark = st.at(0).*;
    const before = s.owner;
    s.owner.x = mark.x;
    s.owner.z = mark.z;
    var buf: [96]u8 = undefined;
    const text = tracks.read(&s, &buf).?;
    try t.expect(std.mem.startsWith(u8, text, "Deinonychus tracks, fresh, heading "));
    s.owner = before;
    s.survival.sites.items[0].remaining = 0;
    for (0..30) |_| try s.step();
    try t.expect(!@import("../dinosaurs/hunting_owner.zig").circling(&s, h.index));
    try t.expectEqual(@as(i32, @intCast(m.index(64, 7))), b.plans[h.index].wild.pursuit);
    s.owner.mode = .map;
    s.time.tick += tracks.lifetime + 5;
    try tracks.advance(&s);
    try t.expectEqual(0, st.len);
}

test "reserve equipment keeps one spear, a partial reload and a landed pickup through saves" {
    const start = try testIsland();
    defer t.allocator.free(start);
    const flying = blk: {
        defer park.world.shutdown();
        var s = try testOpen(start);
        defer s.deinit();
        const where = park.world.get().map.cellCenter(64, 7);
        try s.submit(.{ .owner = .{ .place = .{ .x = where.x, .z = where.z } } });
        const l = &s.survival.life;
        try t.expectError(error.MoreWoodRequired, s.submit(.{ .survival = .make_spear }));
        l.pack.wood = 2;
        l.pack.fiber = 1;
        try s.submit(.{ .survival = .make_spear });
        try t.expect(l.pack.wood == 0 and l.pack.fiber == 0);
        try s.submit(.{ .survival = .{ .fire = .eye } });
        try t.expectError(error.GearBusy, s.submit(.{ .survival = .{ .fire = .eye } }));
        for (0..18) |_| try s.step();
        try s.submit(.{ .survival = .reload });
        try s.submit(.{ .survival = .{ .steady = true } });
        s.owner.pitch = -0.5;
        try s.submit(.{ .survival = .throw_spear });
        try t.expectError(error.SpearAlreadyMade, s.submit(.{ .survival = .make_spear }));
        try s.step();
        try t.expect(s.survival.gear.spear == .flying);
        break :blk try s.checkpoint(t.allocator);
    };
    defer t.allocator.free(flying);
    defer park.world.shutdown();
    var s = try testOpen(flying);
    defer s.deinit();
    const g = &s.survival.gear;
    try t.expect(g.spear == .flying and g.loaded == 4 and g.reload == 44);
    try t.expect(g.steady and g.lungs == 222);
    try s.submit(.{ .survival = .{ .steady = false } });
    for (0..44) |_| try s.step();
    try t.expect(g.spear == .down and g.loaded == 5 and g.spare == 9);
    try @import("../player/owner.zig").place(&s, g.shaft.x, g.shaft.z, 0);
    try s.submit(.{ .survival = .use });
    try t.expect(g.spear == .carried);
    try tryMore(&s);
    const b = &s.population.?.herd;
    const a = b.kernel.stockRow(0);
    const where = park.world.get().map.cellCenter(64, 8);
    try @import("../player/owner.zig").place(&s, where.x, where.z, std.math.atan2(a.x - where.x, a.z - where.z));
    s.owner.pitch = std.math.atan2(a.y + 0.5 - s.owner.y - s.owner.eye(), park.animals.hyp(a.x - s.owner.x, a.z - s.owner.z));
    try s.submit(.{ .survival = .{ .fire = .sights } });
    try t.expect(g.current.shots == 2 and g.current.hits == 0);
    try s.step();
    try t.expect(g.current.hits == 1 and g.current.stock == 1);
    try t.expect(s.survival.longest_shot > 0);
    try t.expect(b.stock.extra[0].meat_kg > 0);
    try g.validate(&s);
}
