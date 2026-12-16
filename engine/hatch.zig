//! Release a hatchling into an exhibit. Both the incubation preview and
//! release use the current map, including changes made while an egg grew.
const std = @import("std");
const park = @import("park");
const catalog = @import("catalog.zig");
const dinos = @import("dinos.zig");
const Population = @import("population.zig").Population;
const entities = @import("entities.zig");
const Data = catalog.Data;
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
const Profile = struct { model: []const u8, life: [2]f64, hip: f32, body: [9]f64 };
const profiles = [_]Profile{
    .{ .model = "hadrosaur", .life = .{ 30, 40 }, .hip = 2.5121572, .body = .{ 3.6, 1.75, 1.15, 4.65, 0.6, 6.65, 0.9, 1.97, 1.75 } },
    .{ .model = "raptor", .life = .{ 24, 32 }, .hip = 2.2117426, .body = .{ 2.1, 1.35, 1.5, 3.5, 3.85, 7.6, 0.95, 1.36, 1.67 } },
    .{ .model = "thescelosaur", .life = .{ 16, 22 }, .hip = 1.2853963, .body = .{ 1.15, 0.75, 0.55, 1.9, 0.35, 2.35, 0.35, 0.68, 0.64 } },
    .{ .model = "crocodilian", .life = .{ 40, 52 }, .hip = 1.5707508, .body = .{ 3.8, 1.55, 1.6, 5.35, 0.8, 7.05, 1.25, 2.54, 0.6 } },
    .{ .model = "stegosaur", .life = .{ 30, 40 }, .hip = 1.9710697, .body = .{ 2.85, 1.35, 1, 4, 0.6, 5, 1.4, 1.63, 1.11 } },
    .{ .model = "theropod", .life = .{ 30, 40 }, .hip = 2.089693, .body = .{ 2.1, 1.45, 0.9, 4.25, 0.65, 6.4, 1.4, 1.33, 1.94 } },
    .{ .model = "ankylosaur", .life = .{ 32, 44 }, .hip = 1.6368802, .body = .{ 3.05, 1.25, 1.25, 3.8, 0.75, 3.95, 0.8, 1.87, 1.05 } },
    .{ .model = "ceratopsian", .life = .{ 32, 44 }, .hip = 2.323236, .body = .{ 3.4, 1.7, 1.3, 5.4, 1.8, 3.85, 0.65, 1.57, 1.22 } },
    .{ .model = "pterosaur", .life = .{ 30, 40 }, .hip = 1.8139862, .body = .{ 2.9, 1.2, 1.2, 4.5, 0.65, 1.05, 0.7, 1.46, 0.31 } },
    .{ .model = "sauropod", .life = .{ 50, 64 }, .hip = 2.8232346, .body = .{ 5.75, 2.25, 1.4, 11.3, 1.2, 7.85, 1.1, 3.16, 1.93 } },
    .{ .model = "spinosaur", .life = .{ 30, 40 }, .hip = 2.0580864, .body = .{ 3.1, 1.2, 1.25, 6.85, 0.75, 8.05, 1.1, 2.34, 1.79 } },
    .{ .model = "tyrannosaur", .life = .{ 32, 42 }, .hip = 3.4832606, .body = .{ 3.45, 2.15, 1.85, 6.45, 0.9, 5.4, 0.95, 2.16, 1.82 } },
};

pub fn modelOf(growth: dinos.Growth) ?[]const u8 {
    for (&profiles) |*pr| if (std.mem.eql(f64, &pr.body, &growth.body)) return pr.model;
    return null;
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

const Baby = struct { row: Dino, plan: dinos.Plan };

fn prepare(p: *Population, data: *const Data, req: Request) !Baby {
    const s = &data.species[try speciesIndex(data, req.species)];
    const pr = try profile(s.model);
    const world = park.world.get();
    const m = &world.map;
    const k = p.herd.kernel;
    const x = req.x;
    const z = req.z;
    if (!m.isWalkable(x, z) or m.isWater(x, z) or m.isBridge(x, z) or m.treeAt(x, z) != 0 or
        m.isPath(x, z) or m.isRoad(x, z) or m.isTrack(x, z)) return error.HatchSiteBlocked;
    if (!m.isExhibit(m.regionOf(x, z))) return error.ExhibitRequired;
    const at = m.cellCenter(x, z);
    if (at.y < m.water_level) return error.HatchSiteBlocked;
    // More than one egg can be released on a tick. Include the new rows
    // immediately, even before the next ordinary movement update.
    k.buildIndex();
    const kinds = (1 << sp.KINDS) - 1;
    // Wildlife.CEILING counts living animals. Carcasses occupy space but
    // no longer take up a place, even while a hunter is feeding on one.
    const limit = 1500;
    if (k.index.count >= limit) {
        const reach = @as(f64, @floatFromInt(m.n)) * m.cellSize() * 2;
        if (k.countNear(at.x, at.z, reach, kinds, 0, sp.DEAD) >= limit) return error.AnimalLimit;
    }
    if (k.countNear(at.x, at.z, 1.5, kinds, 0, sp.CARRIED) != 0) return error.HatchSiteOccupied;
    for ([_]entities.Kind{ .guest, .staff, .vehicle }) |kind| {
        for (0..p.registry.slots(kind)) |i| {
            const e = p.registry.get(p.registry.handle(kind, i) orelse continue).?;
            if (e.visible and @abs(e.x - at.x) <= m.cellSize() / 2 and @abs(e.z - at.z) <= m.cellSize() / 2)
                return error.HatchSiteOccupied;
        }
    }

    const number = try nextNumber(&p.registry);
    const build = 0.92 + 0.16 * fraction(trait(s.id, number, "build"));
    const pace = 0.94 + 0.12 * fraction(trait(s.id, number, "pace"));
    const male = trait(s.id, number, "sex") % 2 == 0;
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
    d.life = rng.range(pr.life[0], pr.life[1]);
    d.grow = data.settings.grow_days;
    d.walk = s.walk_speed;
    d.run = s.run_speed * pace;
    d.hunger = rng.range(0.1, 0.3);
    d.thirst = rng.range(0.1, 0.3);
    d.meal = s.meal;
    d.thirst_rate = s.thirst_rate;
    const hunter = s.diet == .carnivore;
    d.starve = if (hunter and s.mass >= 1000) 720 else 300;
    d.armed = if (s.defense >= 18) 1 else 0;
    var flags: u32 = if (hunter) sp.CARNIVORE else 0;
    if (male) flags |= sp.MALE;
    d.flags = @floatFromInt(flags);
    const plan: dinos.Plan = .{
        .home = @intCast(m.index(x, z)),
        .think = rng.float(),
        .food_kg = s.food * build * build,
        .mass_kg = s.mass * build * build * build,
        .attack = s.attack,
        .growth = .{
            .scale = s.scale,
            .build = build,
            .girth = std.math.clamp(@as(f64, pr.hip) * 0.55, 0.45, 2.6),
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
    _ = try prepare(p, data, req);
}

pub fn spawn(p: *Population, data: *const Data, req: Request) !entities.Handle {
    const baby = try prepare(p, data, req);
    return p.hatch(baby.row, baby.plan);
}

const fixture = @import("behavior_test.zig");
const guests = @import("guests.zig");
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
