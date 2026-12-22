//! Family, breeding and care checks. Use generated terrain for save/load
//! and a known open field for distances, island splits and pen capacity.
const std = @import("std");
const t = std.testing;
const expect = t.expect;
const equal = t.expectEqual;
const park = @import("park");
const sp = park.spatial;
const sim = @import("../simulation/simulation.zig");
const Capture = @import("../../saves/format.zig").Capture;
const Catalog = @import("../../integration/catalog.zig").Catalog;
const Handle = @import("../simulation/entities.zig").Handle;
const island = @import("../../world/island.zig");
const clock = @import("../../integration/clock.zig");
const hatch = @import("hatch.zig");
const breed = @import("breeding.zig");
const eco = @import("ecology.zig");
const wild = @import("../wildlife/wildlife.zig");
const fixture = @import("behavior_test.zig");
const stock = @import("../wildlife/stock_birth.zig");
const economy = @import("../economy/economy.zig");
const side = 128;

pub const Scene = struct {
    bytes: []u8,
    s: sim.Simulation,

    pub fn init(field: bool) !Scene {
        errdefer park.world.shutdown();
        var catalog = try Catalog.defaults(t.allocator);
        defer catalog.deinit();
        // Scenes are laid out from the landing: level it.
        const land = try island.leveled(t.allocator, &catalog, 987, side, .sandbox);
        errdefer t.allocator.free(land.bytes);
        var s = try sim.Simulation.init(try Capture.parse(land.bytes), t.allocator);
        errdefer s.deinit();
        if (field) {
            const m = try fixture.habitat(side);
            m.water_level = -1;
            for (0..side) |z| _ = m.setCell(@intCast(z * side + 6), park.map.WATER, 0, 0, 0, false);
        }
        s.progress.mode = .reserve;
        wild.prepare(&s);
        return .{ .bytes = land.bytes, .s = s };
    }

    pub fn deinit(self: *Scene) void {
        self.s.deinit();
        t.allocator.free(self.bytes);
        park.world.shutdown();
    }

    pub fn reload(self: *Scene) !void {
        const bytes = try self.s.checkpoint(t.allocator);
        self.s.deinit();
        t.allocator.free(self.bytes);
        self.bytes = bytes;
        park.world.reset();
        const input = try Capture.parse(bytes);
        try sim.loadMap(input, t.allocator);
        self.s = try sim.Simulation.init(input, t.allocator);
        wild.prepare(&self.s);
    }

    pub fn founder(self: *Scene, name: []const u8, x: u16, z: u16, male: ?bool) !Handle {
        return hatch.founder(&self.s.population.?, self.s.catalog.?.data(), .{ .species = name, .x = x, .z = z }, male);
    }

    pub fn census(self: *Scene) !void {
        self.s.time.tick += clock.HZ;
        park.world.get().tick = self.s.time.tick;
        wild.prepare(&self.s);
        self.s.population.?.herd.kernel.buildIndex();
        try breed.advance(&self.s);
    }

    pub fn fence(lo: i32, hi: i32) void {
        const m = &park.world.get().map;
        var i = lo;
        while (i < hi) : (i += 1) {
            for ([_]i32{ lo, hi }) |edge| {
                _ = m.setEdge(0, edge * side + i, park.map.FENCE_HIGH);
                _ = m.setEdge(1, i * (side + 1) + edge, park.map.FENCE_HIGH);
            }
        }
    }
};

test "herd life: all founder kinds balance the sexes, start fed beside water and respect room held for eggs" {
    var parkland = try Scene.init(true);
    defer parkland.deinit();
    const s = &parkland.s;
    const b = &s.population.?.herd;
    const m = &park.world.get().map;
    try t.expectError(error.HatchSiteBlocked, parkland.founder("edmontosaurus", 6, 12, null));
    for (s.catalog.?.data().species, 0..) |species, i| {
        var males: usize = 0;
        for (0..4) |slot| {
            const h = try parkland.founder(species.id, 7, @intCast(5 + 9 * i + slot * 2), null);
            const d = b.kernel.dinoRow(h.index);
            males += @intFromBool(d.has(sp.MALE));
            try expect(d.growth == 1 and d.age >= d.grow and d.age <= @max(d.grow + 1, d.life * 0.25));
            try expect(d.hunger <= 0.1 and d.thirst >= 0.1 and d.thirst <= 0.3);
            const cell = m.cellOf(d.x, d.z);
            try expect(m.isWalkable(cell.x, cell.z) and !m.isWater(cell.x, cell.z) and m.isWater(cell.x - 1, cell.z));
        }
        try equal(2, males);
    }
    for ([_]usize{ sp.GOAT, sp.PIG }) |kind| {
        for (0..4) |slot| {
            _ = try stock.grown(b, kind, 9, @intCast(12 + 25 * kind + 5 * slot));
            const a = b.kernel.stockRow(b.kernel.stock.used - 1);
            try equal(slot % 2 == 1, a.has(park.animals.SF.SF_MALE));
            try expect(a.age == b.kernel.kinds[kind].mature and a.age < a.life);
        }
    }
    try equal(48, stock.census(b).dinosaurs);
    try equal(8, stock.census(b).stock);
    var room = stock.census(b).room();
    while (room > 0) {
        const count: u8 = @intCast(@min(room, 4));
        try b.ecology.nests.append(park.storage.host.allocator, .{
            .id = b.ecology.next_nest,
            .species = 0,
            .mother = 1,
            .sire = 2,
            .cell = 11 * side + 10,
            .count = count,
            .days = 1,
            .genes = @splat(.{}),
            .band = 1,
        });
        room -= count;
        b.ecology.next_nest += 1;
    }
    try equal(0, stock.census(b).room());
    try t.expectError(error.AnimalLimit, parkland.founder("edmontosaurus", 12, 14, null));
    try t.expectError(error.AnimalLimit, stock.grown(b, sp.PIG, 13, 14));
}

test "herd life: a family survives renaming, a birth, a death and a checkpoint with distinct identities" {
    var p = try Scene.init(false);
    defer p.deinit();
    const mom = try p.founder("edmontosaurus", 64, 7, false);
    const dad = try p.founder("edmontosaurus", 64, 9, true);
    const s = &p.s;
    const b = &s.population.?.herd;
    var event = @import("../simulation/events.zig").Event{ .tick = 0, .kind = undefined };
    try wild.apply(s, .{ .rename = .{ .subject = mom, .name = "Hazel" } }, 1, &event);
    try wild.apply(s, .{ .rename = .{ .subject = dad, .name = "Oak" } }, 2, &event);
    const before = b.kernel.dinoRow(dad.index).*;
    const weight = @import("dino_damage.zig").bodyMass(b, dad.index);
    const trait = b.plans[dad.index].wild.temperament(before.number);
    b.plans[mom.index].wild.breed_days = b.plans[mom.index].wild.kind.profile().every;
    for (0..clock.HZ) |_| try s.step();
    const nest = &b.ecology.nests.items[0];
    try expect(nest.days >= 2 and nest.days <= 3 and nest.mother == 1 and nest.sire == 2);
    nest.days = 1 / s.catalog.?.data().settings.day_length;
    try p.reload();
    try expect(s.population.?.registry.contains(mom) and s.population.?.registry.contains(dad));
    try t.expectEqualStrings("Hazel", b.plans[mom.index].wild.label());
    try t.expectEqualStrings("Oak", b.plans[dad.index].wild.label());
    const father = b.kernel.dinoRow(dad.index);
    try expect(father.has(sp.MALE) and father.age > before.age and father.health == before.health);
    try equal(weight, @import("dino_damage.zig").bodyMass(b, dad.index));
    try equal(trait, b.plans[dad.index].wild.temperament(father.number));
    for (0..clock.HZ) |_| try s.step();
    try expect(b.plans[2].wild.mother == 1 and b.plans[2].wild.sire == 2);
    const doomed = b.kernel.dinoRow(dad.index);
    doomed.age = doomed.life;
    try s.step();
    try expect(doomed.has(sp.DEAD));
    try p.reload();
    try expect(b.kernel.dinoRow(dad.index).has(sp.DEAD));
    try expect(b.plans[2].wild.mother == 1 and b.plans[2].wild.sire == 2);
    try t.expectEqualStrings("Hazel", b.plans[mom.index].wild.label());
    try equal(1, b.ecology.records.today.causes[@backingInt(@import("../survival/reserve_records.zig").Cause.old_age)]);
}

test "herd life: low genome shortens life but does not change a hatchling's inherited build" {
    var p = try Scene.init(true);
    defer p.deinit();
    const s = &p.s;
    const b = &s.population.?.herd;
    const data = s.catalog.?.data();
    const def = data.species[0];
    const low = data.settings.hatch_genome;
    const first = try hatch.spawnWithGenome(&s.population.?, data, .{ .species = def.id, .x = 12, .z = 14 }, low);
    const second = try hatch.spawnWithGenome(&s.population.?, data, .{ .species = def.id, .x = 13, .z = 14 }, 1);
    const third = try hatch.spawnWithGenome(&s.population.?, data, .{ .species = def.id, .x = 14, .z = 14 }, (1 + low) / 2);
    for ([_]Handle{ first, third, second }, [_]f64{ 0.4, 0.7, 1 }) |h, factor| {
        const d = b.kernel.dinoRow(h.index);
        const plan = &b.plans[h.index];
        const build = plan.growth.build;
        var expected: f64 = 0;
        for (@import("content").rules.profiles) |profile| {
            if (!std.mem.eql(u8, profile.model, def.model)) continue;
            expected = std.math.lerp(profile.life[0], profile.life[1], (plan.wild.life_factor - 0.85) / 0.3);
        }
        try t.expectApproxEqAbs(expected * factor * hatch.fate(@intFromFloat(d.number)), d.life, 0.0001);
        try t.expectApproxEqAbs(@as(f64, def.run_speed) * plan.wild.pace, d.run, 0.0001);
        try t.expectApproxEqAbs(@as(f64, def.mass) * build * build * build, plan.mass_kg, 0.0001);
        try t.expectApproxEqAbs(@as(f64, def.food) * build * build, plan.food_kg, 0.0001);
        try expect(d.growth == 0 and d.hunger >= 0.1 and d.hunger <= 0.3);
        var adult = d.*;
        adult.growth = 1;
        adult.age = adult.life * 0.5;
        try equal(1, b.kernel.vigorOf(&adult));
        adult.age = adult.life * 0.95;
        try t.expectApproxEqAbs(@as(f64, 0.7375), b.kernel.vigorOf(&adult), 1e-9);
    }
    const nest = eco.Nest{ .id = 1, .cell = 14 * side + 16, .species = 0, .count = 1, .days = 1, .band = 1, .mother = 1, .sire = 2, .genes = .{ .{ .build = 1.2, .pace = 1.1 }, .{ .build = 1.16, .pace = 1.05 } } };
    const child = try hatch.hatchNest(&s.population.?, data, .{ .species = def.id, .x = 16, .z = 14 }, nest, 1);
    const traits = &b.plans[child.index];
    try expect(traits.growth.build >= 1.08 and traits.growth.build <= 1.25);
    try expect(traits.wild.pace > 0.97 and traits.wild.pace < 1.18);
}

test "herd life: overgrown families split along their longest axis, keep the young with their mother and cannot join across a new channel" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    b.ecology.next_band = 2;
    for (0..16) |slot| {
        const h = try p.founder("edmontosaurus", @intCast(25 + slot), 50, slot % 2 == 1);
        b.plans[h.index].wild.band = 1;
    }
    const calf = try p.founder("edmontosaurus", 25, 51, false);
    b.plans[calf.index].wild.band = 1;
    b.plans[calf.index].wild.mother = 1;
    b.kernel.dinoRow(calf.index).growth = 0.4;
    try p.census();
    try equal(9, b.plans[0].wild.group_size);
    try equal(8, b.plans[15].wild.group_size);
    try equal(b.plans[0].wild.band, b.plans[calf.index].wild.band);
    try expect(b.plans[15].wild.band != b.plans[calf.index].wild.band);
    const first = try p.founder("stegosaurus", 49, 70, true);
    const other = try p.founder("stegosaurus", 55, 70, false);
    b.plans[first.index].wild.band = 41;
    b.plans[other.index].wild.band = 42;
    b.ecology.next_band = 43;
    try p.census();
    try equal(b.plans[first.index].wild.band, b.plans[other.index].wild.band);
    const m = &park.world.get().map;
    for (0..side) |z| _ = m.setCell(@intCast(z * side + 53), park.map.WATER, 0, 0, 0, false);
    try p.census();
    try expect(b.plans[first.index].wild.band != b.plans[other.index].wild.band);
    try equal(1, b.plans[other.index].wild.group_size);
    try equal(.unmated, b.plans[other.index].wild.breeding);
}

test "herd life: an established male and the older females keep a pack as offspring mature" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    for (0..4) |slot| {
        const h = try p.founder("allosaurus", @intCast(29 + slot * 3), 25, slot == 3);
        b.plans[h.index].wild.band = 1;
        b.kernel.dinoRow(h.index).age = @floatFromInt(7 + slot);
    }
    b.ecology.next_band = 2;
    try p.census();
    try equal(3, b.plans[3].wild.group_size);
    try equal(1, b.plans[3].wild.band);
    try expect(b.plans[0].wild.band != b.plans[3].wild.band);
    try equal(.ready, b.plans[1].wild.breeding);
    const newcomer = try p.founder("allosaurus", 46, 25, true);
    b.plans[newcomer.index].wild.band = 1;
    b.kernel.dinoRow(newcomer.index).age = 6;
    try p.census();
    try expect(b.plans[newcomer.index].wild.band != b.plans[3].wild.band);
    try equal(3, b.plans[3].wild.group_size);
    try equal(1, breed.bandFor(b, 3).?.males);
}

fn checkBlock(p: *Scene, idx: usize, reason: eco.Block) !void {
    try p.census();
    try equal(reason, p.s.population.?.herd.plans[idx].wild.breeding);
    try @import("../../ui/management/animal_parity_test.zig").breedingCard(&p.s, idx, reason);
}

test "herd life: a breeding decision distinguishes no mate, neutered, out of reach, asleep, pen room, age, health, hunger, sterility and island room" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const mother = try p.founder("edmontosaurus", 41, 42, false);
    const i = mother.index;
    try checkBlock(&p, i, .unmated);
    const father = try p.founder("edmontosaurus", 46, 45, true);
    const d = b.kernel.dinoRow(i);
    const w = &b.plans[i].wild;
    const mate = b.kernel.dinoRow(father.index);
    try checkBlock(&p, i, .ready);
    try equal(.male, b.plans[father.index].wild.breeding);
    try @import("../../ui/management/animal_parity_test.zig").breedingCard(&p.s, father.index, .male);
    b.plans[father.index].wild.sterile = true;
    try checkBlock(&p, i, .neutered);
    b.plans[father.index].wild.sterile = false;
    const previous = mate.*;
    // A mate across the upper terrace is beyond the original 45 m
    // spherical search, even when a plan view puts him in range.
    mate.x = d.x + 44;
    mate.z = d.z;
    mate.y = d.y + 10;
    try checkBlock(&p, i, .mate_far);
    mate.y = d.y;
    try checkBlock(&p, i, .ready);
    mate.x = d.x + 45;
    try checkBlock(&p, i, .mate_far);
    mate.x = previous.x;
    mate.y = previous.y;
    mate.z = previous.z;
    w.sterile = true;
    try checkBlock(&p, i, .sterile);
    w.sterile = false;
    d.growth = 0.93;
    try checkBlock(&p, i, .immature);
    d.growth = 1;
    const old = d.age;
    d.age = d.life * 0.92;
    try checkBlock(&p, i, .old);
    d.age = old;
    d.hunger = 0.71;
    try checkBlock(&p, i, .hungry);
    d.hunger = 0.31;
    d.thirst = 0.71;
    try checkBlock(&p, i, .hungry);
    d.thirst = 0.32;
    d.health = 0.49;
    try checkBlock(&p, i, .injured);
    d.health = 1;
    p.s.progress.mode = .park;
    try checkBlock(&p, i, .outside);
    Scene.fence(39, 49);
    try checkBlock(&p, i, .crowded);
    for (0..5) |n| {
        _ = try hatch.spawnWithGenome(&p.s.population.?, p.s.catalog.?.data(), .{ .species = "edmontosaurus", .x = @intCast(40 + n), .z = 47 }, 1);
    }
    try checkBlock(&p, i, .comfort);
    p.s.progress.mode = .reserve;
    b.plans[i].wild.breed_days = b.plans[i].wild.kind.profile().every;
    try expect(wild.sedate(&p.s, mother));
    try checkBlock(&p, i, .asleep);
    b.kernel.dinoRow(i).state = park.animals.DS.DS_IDLE;
    var room = stock.census(b).room();
    while (room != 0) {
        const count: u8 = @intCast(@min(4, room));
        try b.ecology.nests.append(park.storage.host.allocator, .{
            .id = b.ecology.next_nest,
            .species = 0,
            .count = count,
            .mother = 1,
            .sire = 2,
            .cell = 42 * side + 43,
            .days = 1,
            .genes = @splat(.{}),
            .band = 1,
        });
        room -= count;
        b.ecology.next_nest += 1;
    }
    try checkBlock(&p, i, .capacity);
    _ = b.ecology.nests.pop();
    try checkBlock(&p, i, .ready);
    try expect(stock.census(b).eggs <= 1500 - 7);
}

test "herd life: only the oldest Quetzalcoatlus female of a band lays" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    for (0..4) |n| {
        const h = try p.founder("quetzalcoatlus", @intCast(30 + n), 36, n == 1);
        b.plans[h.index].wild.band = 1;
        b.kernel.dinoRow(h.index).age = @floatFromInt(15 - n);
        b.kernel.dinoRow(h.index).life = 45;
    }
    b.ecology.next_band = 2;
    try checkBlock(&p, 0, .ready);
    try equal(.subordinate, b.plans[2].wild.breeding);
    try @import("../../ui/management/animal_parity_test.zig").breedingCard(&p.s, 2, .subordinate);
}

test "herd life: every clutch holds its species' eggs, hatches in two to three days and survives a save" {
    const Case = struct { name: []const u8, eggs: [2]u8 };
    for ([_]Case{ .{ .name = "deinonychus", .eggs = .{ 2, 3 } }, .{ .name = "thescelosaurus", .eggs = .{ 2, 4 } } }) |case| {
        var p = try Scene.init(true);
        defer p.deinit();
        const b = &p.s.population.?.herd;
        _ = try p.founder(case.name, 41, 42, false);
        _ = try p.founder(case.name, 43, 42, true);
        const nests = &b.ecology.nests;
        var least: u8 = 255;
        var most: u8 = 0;
        var soonest: f64 = 9;
        var latest: f64 = 0;
        for (0..40) |_| {
            nests.clearRetainingCapacity();
            b.plans[0].wild.breed_days = b.plans[0].wild.kind.profile().every;
            try p.census();
            try equal(1, nests.items.len);
            const nest = nests.items[0];
            least = @min(least, nest.count);
            most = @max(most, nest.count);
            soonest = @min(soonest, nest.days);
            latest = @max(latest, nest.days);
        }
        try equal(case.eggs, [2]u8{ least, most });
        try expect(soonest >= 2 and soonest < 2.3 and latest > 2.7 and latest <= 3);
        nests.items[0].days = 3;
        try p.reload();
        try equal(3, p.s.population.?.herd.ecology.nests.items[0].days);
    }
}

test "herd life: every Deinonychus female of a pack breeds and prey scarcity spares a species with no young" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    for (0..6) |n| {
        const h = try p.founder("deinonychus", @intCast(30 + n), 36, n == 1);
        b.plans[h.index].wild.band = 1;
        b.kernel.dinoRow(h.index).age = @floatFromInt(15 - n);
        b.kernel.dinoRow(h.index).life = 45;
        if (n != 4) continue;
        // Four females and a male, too few for prey to matter: all four lay.
        const mothers = [_]usize{ 0, 2, 3, 4 };
        for (mothers) |i| b.plans[i].wild.breed_days = b.plans[i].wild.kind.profile().every;
        try p.census();
        try equal(mothers.len, b.ecology.nests.items.len);
        for (b.ecology.nests.items, mothers) |nest, i| try equal(@as(u32, @intFromFloat(b.kernel.dinoRow(i).number)), nest.mother);
        b.ecology.nests.clearRetainingCapacity();
    }
    b.ecology.next_band = 2;
    try checkBlock(&p, 0, .ready);
    for (2..6) |i| try equal(.ready, b.plans[i].wild.breeding);
    b.kernel.dinoRow(5).growth = 0.5;
    try checkBlock(&p, 0, .prey);
    b.kernel.dinoRow(5).growth = 1;
    try checkBlock(&p, 0, .ready);
}

test "herd life: move a nest without a helicopter, sell its sibling clutch exactly once and hatch only the moved clutch" {
    var p = try Scene.init(true);
    defer p.deinit();
    const s = &p.s;
    const b = &s.population.?.herd;
    _ = try p.founder("edmontosaurus", 41, 42, false);
    _ = try p.founder("edmontosaurus", 46, 45, true);
    _ = try p.founder("edmontosaurus", 44, 44, false);
    s.progress.mode = .park;
    Scene.fence(29, 66);
    b.plans[0].wild.breed_days = b.plans[0].wild.kind.profile().every;
    b.plans[2].wild.breed_days = b.plans[2].wild.kind.profile().every;
    try p.census();
    const nests = &b.ecology.nests;
    try equal(2, nests.items.len);
    const first = nests.items[0];
    const last = nests.items[1];
    const cash = s.economy.?.cash;
    try t.expectError(error.HatchSiteBlocked, s.submit(.{ .wildlife = .{ .move_nest = .{ .id = first.id, .x = 6, .z = 9 } } }));
    try equal(cash, s.economy.?.cash);
    try equal(first.cell, nests.items[0].cell);
    try s.submit(.{ .wildlife = .{ .move_nest = .{ .id = first.id, .x = 55, .z = 54 } } });
    try equal(cash - 500, s.economy.?.cash);
    try equal(54 * side + 55, nests.items[0].cell);
    try s.submit(.{ .wildlife = .{ .sell_nest = last.id } });
    try t.expectError(error.MissingNest, s.submit(.{ .wildlife = .{ .sell_nest = last.id } }));
    try equal(cash - 500 + 600 * @as(i64, last.count), s.economy.?.cash);
    try equal(1, nests.items.len);
    nests.items[0].days = 0;
    try p.census();
    try equal(0, nests.items.len);
    try equal(3 + first.count, stock.census(b).dinosaurs);
    for (3..3 + first.count) |i| {
        const w = &b.plans[i].wild;
        try equal(first.mother, w.mother);
        try equal(first.sire, w.sire);
        const d = b.kernel.dinoRow(i);
        const c = park.world.get().map.cellOf(d.x, d.z);
        try expect(c.x >= 52 and c.z >= 51);
    }
}

test "herd life: a Moby visit scatters awake neighbors inside 45 m but not a sleeper or another rex" {
    var p = try Scene.init(true);
    defer p.deinit();
    const s = &p.s;
    const b = &s.population.?.herd;
    const awake = try p.founder("edmontosaurus", 52, 50, false);
    const sleeper = try p.founder("triceratops", 52, 54, false);
    const rex = try p.founder("tyrannosaurus", 46, 48, true);
    const distant = try p.founder("edmontosaurus", 65, 50, true);
    s.progress.mode = .park;
    try expect(wild.sedate(s, sleeper));
    try p.census();
    const m = &s.story.moby;
    const point = park.world.get().map.cellCenter(40, 50);
    m.x = point.x;
    m.z = point.z;
    for (0..90) |_| {
        s.time.tick += 1;
        park.world.get().tick = s.time.tick;
        try @import("../missions/moby_damage.zig").trample(s, false);
    }
    const ai = @import("behavior.zig");
    try equal(.flee, ai.state(b.kernel.dinoRow(awake.index)));
    try expect(!b.plans[awake.index].route.empty());
    const goal = b.plans[awake.index].goal;
    try expect(@rem(goal, side) > 52);
    try equal(.sleep, ai.state(b.kernel.dinoRow(sleeper.index)));
    try expect(ai.state(b.kernel.dinoRow(rex.index)) != .flee and ai.state(b.kernel.dinoRow(distant.index)) != .flee);
    try equal(0, m.dinosaurs);
}

test "herd life: an airlift requires sleep, a helipad and clear ground, forgets old beds and charges exactly once" {
    var data = try Catalog.defaults(t.allocator);
    defer data.deinit();
    defer park.world.shutdown();
    const land = try island.create(t.allocator, &data, 12345, side);
    defer t.allocator.free(land.bytes);
    var scene = try sim.Simulation.init(try Capture.parse(land.bytes), t.allocator);
    defer scene.deinit();
    const s = &scene;
    try @import("../simulation/command.zig").load(s, @import("content").file("examples/operations.json"));
    while (s.time.tick < 1100) try s.step();
    const h = s.population.?.registry.handle(.dinosaur, 0).?;
    const b = &s.population.?.herd;
    const request = wild.Action{ .move = .{ .subject = h, .x = 65, .z = 49 } };
    const cash = s.economy.?.cash;
    try t.expectError(error.SleepRequired, s.submit(.{ .wildlife = request }));
    try expect(wild.sedate(s, h));
    try t.expectError(error.HelipadRequired, s.submit(.{ .wildlife = request }));
    try equal(cash, s.economy.?.cash);
    const id = s.buildings.next_id;
    try s.submit(.{ .grant = 100000 });
    try s.submit(.{ .build = .{ .type = "helipad", .x = 45, .z = 6 } });
    while (s.time.tick < 1550 and s.ops.at(id, 0) == null) try s.step();
    try expect(s.ops.at(id, 0) != null);
    const money = s.economy.?.cash;
    const plan = &b.plans[h.index];
    const old = plan.home;
    plan.bed = old;
    plan.patrol_post = old;
    plan.wild.water.first = old;
    try t.expectError(error.HatchSiteBlocked, s.submit(.{ .wildlife = .{ .move = .{ .subject = h, .x = 70, .z = 44 } } }));
    try equal(money, s.economy.?.cash);
    try equal(old, plan.home);
    try s.submit(.{ .wildlife = request });
    try equal(money - 500, s.economy.?.cash);
    try equal(49 * side + 65, plan.home);
    try expect(plan.bed == -1 and plan.patrol_post == -1 and plan.wild.water.first == -1 and plan.route.empty());
    try expect(!wild.escaped(s, h));
    try equal(park.animals.DS.DS_SLEEP, b.kernel.dinoRow(h.index).state);
    plan.timer = clock.TICK;
    for (0..4) |_| try s.step();
    try expect(b.kernel.dinoRow(h.index).state != park.animals.DS.DS_SLEEP);
}

test "herd life: a sold parent leaves permanent ancestry but no stale target, escapees cannot sell, hatchlings bring ten percent" {
    var p = try Scene.init(true);
    defer p.deinit();
    const s = &p.s;
    const b = &s.population.?.herd;
    const matriarch = try p.founder("edmontosaurus", 41, 42, false);
    _ = try p.founder("edmontosaurus", 45, 42, true);
    const loose = try p.founder("edmontosaurus", 67, 70, true);
    s.progress.mode = .park;
    Scene.fence(30, 60);
    b.plans[0].wild.breed_days = b.plans[0].wild.kind.profile().every;
    try p.census();
    b.ecology.nests.items[0].days = 0;
    try p.census();
    const hatchling = s.population.?.registry.handle(.dinosaur, 3).?;
    const child = b.kernel.dinoRow(hatchling.index);
    child.skip = @floatFromInt(matriarch.index);
    const cash = s.economy.?.cash;
    try t.expectError(error.UnsaleableDinosaur, s.submit(.{ .sell = loose }));
    try equal(cash, s.economy.?.cash);
    try equal(600, try economy.sale(s, matriarch));
    try equal(cash, s.economy.?.cash);
    try s.submit(.{ .sell = matriarch });
    try equal(-1, child.skip);
    try equal(1, b.plans[hatchling.index].wild.mother);
    try t.expectError(error.StaleHandle, s.submit(.{ .sell = matriarch }));
    try equal(cash + 600, s.economy.?.cash);
    const next = try hatch.spawnWithGenome(&s.population.?, s.catalog.?.data(), .{ .species = "edmontosaurus", .x = 44, .z = 53 }, 1);
    try equal(matriarch.index, next.index);
    try expect(next.generation != matriarch.generation and b.kernel.dinoRow(next.index).number != 1);
    try equal(1, b.plans[hatchling.index].wild.mother);
    try s.submit(.{ .sell = hatchling });
    try equal(cash + 1200, s.economy.?.cash);
    const species = try hatch.speciesIndex(s.catalog.?.data(), "triceratops");
    s.buildings.waiting[species] = 1;
    try s.submit(.{ .sell_hatchling = .{ .species = "triceratops" } });
    try equal(cash + 1200 + 1500, s.economy.?.cash);
    try equal(0, s.buildings.waiting[species]);
}

test "herd life: a flooded nest finds a dry cell, loses unreachable eggs and an opened exhibit sends its clutch to the hatchery" {
    var p = try Scene.init(true);
    defer p.deinit();
    const s = &p.s;
    const b = &s.population.?.herd;
    _ = try p.founder("edmontosaurus", 41, 42, false);
    _ = try p.founder("edmontosaurus", 45, 42, true);
    s.progress.mode = .park;
    Scene.fence(30, 86);
    b.plans[0].wild.breed_days = b.plans[0].wild.kind.profile().every;
    try p.census();
    const m = &park.world.get().map;
    const nests = &b.ecology.nests;
    var near = nests.items[0];
    near.cell = 48 * side + 52;
    near.days = 0;
    nests.items[0] = near;
    _ = m.setCell(near.cell, park.map.WATER, 0, 0, 0, false);
    var lost = near;
    lost.id = 2;
    lost.cell = 67 * side + 66;
    for (54..81) |z| for (53..80) |x| {
        _ = m.setCell(@intCast(z * side + x), park.map.WATER, 0, 0, 0, false);
    };
    try nests.append(park.storage.host.allocator, lost);
    var outside = near;
    outside.id = 3;
    outside.cell = 95 * side + 94;
    try nests.append(park.storage.host.allocator, outside);
    b.ecology.next_nest = 4;
    try p.census();
    try equal(0, nests.items.len);
    try equal(2 + near.count, stock.census(b).dinosaurs);
    try equal(outside.count, s.buildings.waiting[near.species]);
    for (2..2 + near.count) |i| {
        const d = b.kernel.dinoRow(i);
        const c = m.cellOf(d.x, d.z);
        try expect(!m.isWater(c.x, c.z) and m.isExhibit(m.regionOf(c.x, c.z)));
    }
    var failed = false;
    while (s.events.pop()) |e| if (e.kind == .hatch_failed) {
        failed = e.value == lost.count;
    };
    try expect(failed);
}

test "herd life: comfort responds separately to forest, company, predators, security, pool size and enclosure area" {
    var p = try Scene.init(true);
    defer p.deinit();
    const s = &p.s;
    const b = &s.population.?.herd;
    const m = &park.world.get().map;
    const grazer = try p.founder("edmontosaurus", 43, 45, false);
    const predator = try p.founder("tyrannosaurus", 85, 87, true);
    const fisher = try p.founder("deinosuchus", 21, 22, true);
    Scene.fence(33, 58);
    Scene.fence(11, 32);
    Scene.fence(80, 105);
    s.progress.mode = .park;
    try p.census();
    const alone = b.plans[grazer.index].wild.comfort;
    const dry = b.plans[fisher.index].wild.comfort;
    const secure = b.plans[predator.index].wild.comfort;
    const checkCard = @import("../../ui/management/animal_parity_test.zig").welfareCard;
    try checkCard(s, grazer, &.{ "Wants a group of 2", "Wants more trees", "No water to drink" }, &.{"Predators in its enclosure"}, "Add trees");
    try checkCard(s, fisher, &.{ "Needs more swimming water", "0 / 192 m²" }, &.{}, "at least 192 m²");
    try checkCard(s, predator, &.{}, &.{"Needs high-security fences"}, "fence meets");
    for (37..49) |z| for (37..45) |x| {
        if (z != 45) _ = m.setCell(@intCast(z * side + x), 0, 0, 1, 0, false);
    };
    for (13..24) |z| for (13..24) |x| {
        if (z != 22) _ = m.setCell(@intCast(z * side + x), park.map.WATER, 0, 0, 0, false);
    };
    _ = m.setEdge(0, 80 * side + 88, park.map.FENCE_BASIC);
    s.input.graph_version += 1;
    try p.census();
    const forest = b.plans[grazer.index].wild.comfort;
    try checkCard(s, grazer, &.{"Wants a group of 2"}, &.{"Wants more trees"}, "Its group has 1");
    try checkCard(s, fisher, &.{"Would like more swimming water"}, &.{"Needs more swimming water"}, "Aim for 480 m²");
    try checkCard(s, predator, &.{"Needs high-security fences"}, &.{}, "Upgrade the weak sections");
    try expect(forest > alone and b.plans[fisher.index].wild.comfort > dry);
    try t.expectApproxEqAbs(secure - 0.15, b.plans[predator.index].wild.comfort, 0.001);
    _ = try hatch.spawnWithGenome(&s.population.?, s.catalog.?.data(), .{ .species = "edmontosaurus", .x = 48, .z = 44 }, 1);
    try p.census();
    const company = b.plans[grazer.index].wild.comfort;
    try expect(company > forest);
    try checkCard(s, grazer, &.{}, &.{ "Wants a group of 2", "Predators in its enclosure" }, "Its group has 2");
    const rex = b.kernel.dinoRow(predator.index);
    const at = m.cellCenter(51, 47);
    rex.x = at.x;
    rex.z = at.z;
    try p.census();
    const mixed = b.plans[grazer.index].wild.comfort;
    try checkCard(s, grazer, &.{"Predators in its enclosure"}, &.{"Enclosure too small"}, "Move the predators");
    try t.expectApproxEqAbs(company - 0.35, mixed, 0.001);
    Scene.fence(41, 53);
    try p.census();
    const cramped = b.plans[grazer.index].wild.comfort;
    try expect(cramped < mixed);
    try checkCard(s, grazer, &.{ "Predators in its enclosure", "Enclosure too small" }, &.{}, "Expand the enclosure");
    s.progress.mode = .reserve;
    try p.census();
    try expect(b.plans[grazer.index].wild.comfort > mixed);
    try checkCard(s, grazer, &.{}, &.{ "Predators in its enclosure", "Enclosure too small", "No water to drink" }, "");
    rex.beaten = 30;
    try p.census();
    try checkCard(s, predator, &.{"Beaten by a rival"}, &.{"Needs high-security fences"}, "");
}

test {
    _ = @import("habitat_test.zig");
    _ = @import("ambush_test.zig");
}
