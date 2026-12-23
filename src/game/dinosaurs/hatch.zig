//! Release a hatchling into an exhibit. Both the incubation preview and
//! release use the current map, including changes made while an egg grew.
const std = @import("std");
const rules = @import("content").rules;
const park = @import("park");
const catalog = @import("../../integration/catalog.zig");
const dinos = @import("dinos.zig");
const Population = @import("../simulation/population.zig").Population;
const entities = @import("../simulation/entities.zig");
const Data = catalog.Data;
const eco = @import("ecology.zig");
const Dino = park.animals.Dino;
const sp = park.spatial;

pub const Request = struct { species: []const u8, x: u16, z: u16 };

pub fn speciesIndex(data: *const Data, id: []const u8) !usize {
    for (data.species, 0..) |s, i| if (std.mem.eql(u8, s.id, id)) return i;
    return error.UnknownSpecies;
}

// DIN1 saves the model measurements in Growth. Keep the same unscaled
// values as park_dinos.gd so a new animal can be read exactly like an
// imported one. Hip is the rest Y of thigh_L or thigh_hind_L in the GLB.
// Life in days from Wildlife.ECO, body in meters from DinoModel.BODY.
const Profile = rules.Profile;
const profiles = rules.profiles;

pub fn modelOf(growth: dinos.Growth) ?[]const u8 {
    for (&profiles) |*pr| if (std.mem.eql(f64, &pr.body, &growth.body)) return pr.model;
    return null;
}

/// Give an animal from an older save the measurements of its species'
/// present model, so its jaws and tail end where they are drawn.
pub fn refit(growth: *dinos.Growth, d: *Dino) void {
    for (&profiles) |*pr| {
        const older = if (pr.former) |*former| std.mem.eql(f64, former, &growth.body) else false;
        if (!older and !std.mem.eql(f64, &pr.body, &growth.body)) continue;
        if (!older and growth.girth == girth(pr)) return;
        growth.body = pr.body;
        growth.girth = girth(pr);
        return growth.resize(d);
    }
}

test "animals from older saves take their species' present measurements once" {
    for (&profiles) |*pr| {
        var growth = dinos.Growth{ .scale = 1.1, .build = 0.95, .girth = 1, .body = pr.former orelse pr.body };
        var d = park.animals.defaultDino();
        d.growth = 0.5;
        growth.resize(&d);
        refit(&growth, &d);
        try t.expectEqualStrings(pr.model, modelOf(growth).?);
        var fresh = d;
        growth.resize(&fresh);
        try t.expectEqualDeep(fresh, d);
        try t.expectApproxEqAbs(girth(pr) * 1.1 * 0.95 * 0.7, d.girth, 1e-9);
        refit(&growth, &d);
        try t.expectEqualDeep(fresh, d);
    }
}

fn girth(pr: *const Profile) f64 {
    return std.math.clamp(@as(f64, pr.hip) * 0.55, 0.45, 2.6);
}

fn profile(model: []const u8) !*const Profile {
    for (&profiles) |*pr| if (std.mem.eql(u8, pr.model, model)) return pr;
    return error.UnknownDinoModel;
}

// Dinosaur.trait_of and sex_of hash the same ASCII identifier each time.
// Catalog identifiers are at most 64 bytes, animal numbers at most 10 digits.
fn trait(id: []const u8, number: u32, comptime name: []const u8) u32 {
    var buf: [64 + 10 + 2 + name.len]u8 = undefined;
    const key = std.fmt.bufPrint(&buf, "{s}/{d}/" ++ name, .{ id, number }) catch unreachable;
    var h: u32 = 5381;
    for (key) |c| h = h *% 33 +% c;
    return h;
}

fn fraction(hash: u32) f64 {
    return @as(f64, @floatFromInt(hash % 1000)) / 999;
}

// A generated park starts at one. Every release adds one resident and
// every removal trades that count for one completed generation. Both
// counts already survive a save, including holes left by the last animal.
fn nextNumber(reg: *const entities.Registry) !u32 {
    var n: u64 = reg.count(.dinosaur) + 1;
    for (reg.pools[@backingInt(entities.Kind.dinosaur)].rows.items) |slot| n += slot.generation - 1;
    return std.math.cast(u32, n) orelse error.AnimalLimit;
}

// Each animal's own luck on top of its inherited life factor (Matt,
// 2026-12-19): animals released together must not all die together.
// Triangular, up to `life_luck` either way, from a stream of its own so
// no other trait of the animal changes. Not inherited.
pub const life_luck = 0.25;

pub fn fate(number: u32) f64 {
    var rng = park.world.get().random(number, 0x66617465);
    return 1 + life_luck * (rng.float() + rng.float() - 1);
}

const Baby = struct { row: Dino, plan: dinos.Plan };

const Origin = union(enum) { incubator, nest: eco.Nest, founder: ?bool };

fn deviation(rng: *park.rng.Rng) f64 {
    // A normal mutation with sigma 0.03 (Wildlife.inherit).
    return 0.03 * @sqrt(-2 * @log(@max(1e-12, rng.float()))) * @cos(std.math.tau * rng.float());
}

fn prepare(p: *Population, data: *const Data, req: Request, origin: Origin) !Baby {
    const index = try speciesIndex(data, req.species);
    const s = &data.species[index];
    const kind = eco.SpeciesId.of(s.id);
    const profile_eco = kind.profile();
    const pr = try profile(s.model);
    const world = park.world.get();
    const m = &world.map;
    const k = p.herd.kernel;
    const x = req.x;
    const z = req.z;
    if (!m.isWalkable(x, z) or m.isWater(x, z) or m.isBridge(x, z) or m.treeAt(x, z) != 0 or
        m.isPath(x, z) or m.isRoad(x, z) or m.isTrack(x, z)) return error.HatchSiteBlocked;
    if (!k.env.reserve and !m.isExhibit(m.regionOf(x, z))) return error.ExhibitRequired;
    const at = m.cellCenter(x, z);
    if (at.y < m.waterY(at.x, at.z)) return error.HatchSiteBlocked;
    // More than one egg can be released on a tick. Include the new rows
    // immediately, even before the next ordinary movement update.
    k.buildIndex();
    const kinds = (1 << sp.KINDS) - 1;
    // Wildlife.CEILING counts living animals. Carcasses occupy space but
    // no longer take up a place, even while a hunter is feeding on one.
    const limit = rules.ceiling;
    const eggs = p.herd.ecology.eggCount();
    if (k.index.count + eggs >= limit) {
        const reach = @as(f64, @floatFromInt(m.n)) * m.cellSize() * 2;
        if (k.countNear(at.x, at.z, reach, kinds, 0, sp.DEAD) + eggs >= limit) return error.AnimalLimit;
    }
    if (origin != .nest and k.countNear(at.x, at.z, 1.5, kinds, 0, sp.CARRIED) != 0) return error.HatchSiteOccupied;
    for ([_]entities.Kind{ .guest, .staff, .vehicle }) |occupant| {
        for (0..p.registry.slots(occupant)) |i| {
            const e = p.registry.get(p.registry.handle(occupant, i) orelse continue).?;
            if (e.visible and @abs(e.x - at.x) <= m.cellSize() / 2 and @abs(e.z - at.z) <= m.cellSize() / 2)
                return error.HatchSiteOccupied;
        }
    }

    const number = try nextNumber(&p.registry);
    var build = 0.92 + 0.16 * fraction(trait(s.id, number, "build"));
    var pace = 0.94 + 0.12 * fraction(trait(s.id, number, "pace"));
    var male = trait(s.id, number, "sex") % 2 == 0;
    var rng = world.random(number, 0x6861746368);
    var d = dinos.defaultRow();
    d.number = @floatFromInt(number);
    d.x = at.x;
    d.y = at.y;
    d.z = at.z;
    d.px = d.x;
    d.py = d.y;
    d.pz = d.z;
    d.growth = 0;
    d.shown = 0;
    var life_factor = rng.range(0.85, 1.15);
    var wild: eco.Bio = .{ .species = @intCast(index), .kind = kind, .birth_tick = world.tick };
    switch (origin) {
        .incubator => {},
        .founder => |requested| {
            if (requested) |sex| {
                male = sex;
            } else {
                var balance: i32 = 0;
                for (k.d_live, 0..) |live, i| {
                    if (live == 0 or p.herd.plans[i].wild.kind != kind) continue;
                    const grown = k.dinoRow(i);
                    if (grown.growth < 1 or grown.has(sp.DEAD)) continue;
                    balance += if (grown.has(sp.MALE)) @as(i32, 1) else -1;
                }
                male = if (balance == 0) rng.float() < 0.5 else balance < 0;
            }
            d.growth = 1;
            d.shown = 1;
            wild.breed_days = rng.range(0, profile_eco.every * 0.7);
        },
        .nest => |n| {
            wild.mother = n.mother;
            wild.sire = n.sire;
            wild.band = n.band;
            wild.from_nest = true;
            male = rng.float() < 0.5;
            const a = n.genes[0];
            const b = n.genes[1];
            build = std.math.clamp(0.5 * (a.build + b.build) + deviation(&rng), 0.8, 1.25);
            pace = std.math.clamp(0.5 * (a.pace + b.pace) + deviation(&rng), 0.8, 1.25);
            life_factor = std.math.clamp(0.5 * (a.life_factor + b.life_factor) + deviation(&rng), 0.85, 1.15);
            // The shell already fit. Keep siblings close but off the same point.
            const dx = rng.range(-0.8, 0.8);
            const dz = rng.range(-0.8, 0.8);
            if (@abs(dx) < 0.5 * m.cellSize() and @abs(dz) < 0.5 * m.cellSize()) {
                d.x += dx;
                d.z += dz;
                d.y = m.roadY(d.x, d.z);
                d.px = d.x;
                d.py = d.y;
                d.pz = d.z;
            }
        },
    }
    wild.pace = pace;
    wild.life_factor = life_factor;
    d.life = (pr.life[0] + (pr.life[1] - pr.life[0]) * std.math.clamp((life_factor - 0.85) / 0.3, 0, 1)) * fate(number);
    d.grow = if (k.env.reserve) profile_eco.grow else data.settings.grow_days;
    if (origin == .founder) d.age = rng.range(d.grow, @max(d.grow + 1, d.life * 0.25));
    d.walk = s.walk_speed;
    d.run = (if (k.env.reserve and profile_eco.run > 0) profile_eco.run else @as(f64, s.run_speed)) * pace;
    d.hunger = switch (origin) {
        .nest => 0.3,
        .founder => rng.range(0, 0.1),
        .incubator => rng.range(0.1, 0.3),
    };
    d.thirst = rng.range(0.1, 0.3);
    d.meal = s.meal;
    d.thirst_rate = @as(f64, s.thirst_rate) * @as(f64, if (k.env.reserve) 0.4 else 1.0);
    const hunter = s.diet == .carnivore;
    d.starve = if (hunter and s.mass >= 1000) 720 else 300;
    d.armed = if (s.defense >= 18) 1 else 0;
    var flags: u32 = if (hunter) sp.CARNIVORE else 0;
    if (male) flags |= sp.MALE;
    d.flags = @floatFromInt(flags);
    const plan: dinos.Plan = .{
        .wild = wild,
        .home = @intCast(m.index(x, z)),
        .think = rng.float(),
        .food_kg = s.food * build * build,
        .mass_kg = s.mass * build * build * build,
        .attack = s.attack,
        .growth = .{
            .scale = s.scale,
            .build = build,
            .girth = girth(pr),
            .body = pr.body,
        },
    };
    try plan.check(p.herd.feeders);
    plan.growth.resize(&d);
    // A straight neck and tail must both fit on the very first frame.
    var shapes: [3]park.map.Shape = undefined;
    const body = park.animals.Animals.bodyOf(&d, &shapes);
    const start = rng.range(0, std.math.tau);
    for (0..16) |turn| {
        const heading = @mod(start + @as(f64, @floatFromInt(turn)) * (std.math.tau / 16.0), std.math.tau);
        if (m.bodyFence(d.x, d.z, heading, body, park.map.BODY_WALLS) > 0) continue;
        d.heading = heading;
        d.pheading = heading;
        return .{ .row = d, .plan = plan };
    }
    return error.NoRoomForHatchling;
}

pub fn check(p: *Population, data: *const Data, req: Request) !void {
    _ = try prepare(p, data, req, .incubator);
}

pub fn spawn(p: *Population, data: *const Data, req: Request) !entities.Handle {
    return spawnWithGenome(p, data, req, 1);
}

// Wildlife.genome_life samples the species at release. Later DNA
// extraction must not change the lifetime of an existing dinosaur.
pub fn spawnWithGenome(p: *Population, data: *const Data, req: Request, genome: f64) !entities.Handle {
    var baby = try prepare(p, data, req, .incubator);
    return born(p, data, &baby, genome);
}

pub fn founder(p: *Population, data: *const Data, req: Request, male: ?bool) !entities.Handle {
    if (!p.herd.kernel.env.reserve) return error.ReserveRequired;
    var baby = try prepare(p, data, req, .{ .founder = male });
    return born(p, data, &baby, 1);
}

pub fn hatchNest(p: *Population, data: *const Data, req: Request, nest: eco.Nest, genome: f64) !entities.Handle {
    var baby = try prepare(p, data, req, .{ .nest = nest });
    return born(p, data, &baby, genome);
}

fn born(p: *Population, data: *const Data, baby: *Baby, genome: f64) !entities.Handle {
    baby.plan.wild.genome = genome;
    if (genome < 1) {
        const threshold = data.settings.hatch_genome;
        if (genome < threshold) return error.InsufficientGenome;
        const fraction_ready = (genome - threshold) / (1 - threshold);
        baby.row.life *= rules.genome_life_low + (1 - rules.genome_life_low) * fraction_ready;
    }
    const handle = try p.hatch(baby.row, baby.plan);
    if (baby.plan.wild.mother != 0) @import("lessons.zig").inherit(&p.herd, @intFromFloat(p.herd.kernel.dinoRow(handle.index).number), baby.plan.wild.mother);
    return handle;
}

const fixture = @import("behavior_test.zig");
const guests = @import("../visitors/guests.zig");
const t = std.testing;
const ed: Request = .{ .x = 6, .z = 6, .species = "edmontosaurus" };

fn pen(lo: usize, hi: usize) !void {
    const m = &park.world.get().map;
    for (lo..hi) |i| {
        for ([_]usize{ lo, hi }) |edge| {
            try t.expect(m.setEdge(0, @intCast(edge * fixture.side + i), park.map.FENCE_HIGH));
            try t.expect(m.setEdge(1, @intCast(i * (fixture.side + 1) + edge), park.map.FENCE_HIGH));
        }
    }
}

test "the hatchery validates a site again before release, including same-tick occupants" {
    defer park.world.shutdown();
    const m = try fixture.exhibit();
    var book = try catalog.Catalog.defaults(t.allocator);
    defer book.deinit();
    const data = book.data();
    var p = try Population.empty(t.allocator);
    defer p.deinit();
    try t.expectError(error.UnknownSpecies, check(&p, data, .{ .species = "none", .x = ed.x, .z = ed.z }));
    try t.expectError(error.ExhibitRequired, check(&p, data, ed));
    try pen(3, 14);
    try check(&p, data, ed);
    try t.expectEqual(0, p.registry.count(.dinosaur));
    for ([_][2]u16{ .{ 4, 8 }, .{ 13, 8 }, .{ 500, 7 } }) |cell| {
        try t.expectError(error.HatchSiteBlocked, spawn(&p, data, .{ .species = ed.species, .x = cell[0], .z = cell[1] }));
    }
    try pen(10, 11);
    try t.expectError(error.NoRoomForHatchling, spawn(&p, data, .{ .species = "brachiosaurus", .x = 10, .z = 10 }));
    try t.expect(m.setEdge(0, 3 * fixture.side + 6, park.map.FENCE_NONE));
    try t.expectError(error.ExhibitRequired, spawn(&p, data, ed));
    try t.expect(m.setEdge(0, 3 * fixture.side + 6, park.map.FENCE_HIGH));
    const at = m.cellCenter(ed.x, ed.z);
    const worker = try p.registry.create(.staff, .{ .x = at.x, .z = at.z, .role = .cleaner });
    try t.expectError(error.HatchSiteOccupied, spawn(&p, data, ed));
    try t.expect(p.registry.remove(worker));
    const first = try spawn(&p, data, ed);
    try t.expectError(error.HatchSiteOccupied, spawn(&p, data, ed));
    try t.expectEqual(1, p.registry.count(.dinosaur));
    var batch = try guests.GuestBatch.empty(1);
    defer batch.deinit();
    try t.expect(try p.remove(&batch, first));
    const second = try spawn(&p, data, ed);
    try t.expectEqual(first.index, second.index);
    try t.expect(!p.registry.contains(first));
    try t.expectEqual(2, p.registry.get(second).?.number);
    try p.validate(&batch);
}

test "incubation rejects an unsupported model or an unrepresentable adult shape" {
    defer park.world.shutdown();
    _ = try fixture.exhibit();
    try pen(3, 14);
    var book = try catalog.Catalog.defaults(t.allocator);
    defer book.deinit();
    var data = book.data().*;
    var list = [_]catalog.Species{data.speciesById(ed.species).?.*};
    data.species = &list;
    var p = try Population.empty(t.allocator);
    defer p.deinit();
    list[0].scale = 11;
    try t.expectError(error.InvalidGrowth, check(&p, &data, ed));
    list[0].model = "unmeasured";
    try t.expectError(error.UnknownDinoModel, check(&p, &data, ed));
    try t.expectEqual(0, p.registry.slots(.dinosaur));
}

test "all twelve models get their own body, feeding and movement traits" {
    defer park.world.shutdown();
    _ = try fixture.exhibit();
    try pen(3, 14);
    var book = try catalog.Catalog.defaults(t.allocator);
    defer book.deinit();
    const data = book.data();
    var p = try Population.empty(t.allocator);
    defer p.deinit();
    var batch = try guests.GuestBatch.empty(1);
    defer batch.deinit();
    try t.expectEqual(profiles.len, data.species.len);
    for (data.species, 0..) |s, index| {
        const h = try spawn(&p, data, .{ .species = s.id, .x = 8, .z = 8 });
        const d = p.herd.kernel.dinoRow(h.index);
        const plan = &p.herd.plans[h.index];
        try t.expectEqual(index + 1, p.registry.get(h).?.number);
        try t.expectEqualStrings(s.model, modelOf(plan.growth).?);
        try t.expectEqual(s.diet == .carnivore, d.has(sp.CARNIVORE));
        try t.expectEqual(s.defense >= 18, d.armed > 0);
        try t.expectEqual(0, d.growth);
        try t.expectEqual(0, d.age);
        try t.expectEqual(d.x, d.px);
        try t.expectEqual(d.heading, d.pheading);
        try t.expectEqual(@as(f64, s.walk_speed), d.walk);
        try t.expectEqual(@as(f64, s.attack), plan.attack);
        try t.expect(plan.mass_kg > s.mass * 0.7 and plan.food_kg > s.food * 0.8);
        try t.expect(d.head_front > 0 and d.tail_back > 0 and d.girth > 0);
        try t.expect(try p.remove(&batch, h));
    }
}

test "animals released together do not share a lifespan" {
    defer park.world.shutdown();
    _ = try fixture.exhibit();
    try pen(3, 14);
    var book = try catalog.Catalog.defaults(t.allocator);
    defer book.deinit();
    const data = book.data();
    var p = try Population.empty(t.allocator);
    defer p.deinit();
    const pr = try profile(data.species[0].model);
    var low: f64 = std.math.inf(f64);
    var high: f64 = 0;
    for (0..8) |i| {
        const h = try spawn(&p, data, .{ .species = data.species[0].id, .x = @intCast(5 + i), .z = 8 });
        const life = p.herd.kernel.dinoRow(h.index).life;
        try t.expect(life >= pr.life[0] * (1 - life_luck) and life <= pr.life[1] * (1 + life_luck));
        low = @min(low, life);
        high = @max(high, life);
    }
    // Eight lives within a day of each other would die together.
    try t.expect(high - low > 0.2 * pr.life[0]);
}

test "a newborn herbivore and carnivore grow and resume in the same native rows" {
    defer park.world.shutdown();
    _ = try fixture.exhibit();
    try pen(3, 14);
    var book = try catalog.Catalog.defaults(t.allocator);
    defer book.deinit();
    var state = std.Io.Writer.Allocating.init(t.allocator);
    defer state.deinit();
    var end = std.Io.Writer.Allocating.init(t.allocator);
    defer end.deinit();
    {
        var p = try Population.empty(t.allocator);
        defer p.deinit();
        _ = try spawn(&p, book.data(), ed);
        _ = try spawn(&p, book.data(), .{ .species = "deinonychus", .x = 10, .z = 10 });
        const nose = p.herd.kernel.dinoRow(0).head_front;
        const stats = try fixture.run(&p.herd, 120);
        try t.expect(stats.decisions > 0);
        try t.expect(p.herd.kernel.dinoRow(0).head_front > nose);
        try t.expect(p.herd.kernel.dinoRow(1).age > 0);
        try p.herd.writeState(&state.writer);
        _ = try fixture.run(&p.herd, 480);
        try p.herd.writeState(&end.writer);
    }
    park.world.get().tick = 120;
    var resumed = try dinos.DinoBatch.restore(state.written());
    defer resumed.deinit();
    try t.expectEqualStrings("hadrosaur", modelOf(resumed.plans[0].growth).?);
    try t.expectEqualStrings("raptor", modelOf(resumed.plans[1].growth).?);
    _ = try fixture.run(&resumed, 480);
    var actual = std.Io.Writer.Allocating.init(t.allocator);
    defer actual.deinit();
    try resumed.writeState(&actual.writer);
    try t.expectEqualSlices(u8, end.written(), actual.written());
}
