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

const Scene = struct {
    bytes: []u8,
    s: sim.Simulation,

    fn init(field: bool) !Scene {
        errdefer park.world.shutdown();
        var catalog = try Catalog.defaults(t.allocator);
        defer catalog.deinit();
        const land = try island.create(t.allocator, &catalog, 987, side);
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

    fn deinit(self: *Scene) void {
        self.s.deinit();
        t.allocator.free(self.bytes);
        park.world.shutdown();
    }

    fn reload(self: *Scene) !void {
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

    fn founder(self: *Scene, name: []const u8, x: u16, z: u16, male: ?bool) !Handle {
        return hatch.founder(&self.s.population.?, self.s.catalog.?.data(), .{ .species = name, .x = x, .z = z }, male);
    }

    fn census(self: *Scene) !void {
        self.s.time.tick += clock.HZ;
        park.world.get().tick = self.s.time.tick;
        wild.prepare(&self.s);
        self.s.population.?.herd.kernel.buildIndex();
        try breed.advance(&self.s);
    }

    fn fence(lo: i32, hi: i32) void {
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
    b.plans[mom.index].wild.breed_days = 5;
    for (0..clock.HZ) |_| try s.step();
    const nest = &b.ecology.nests.items[0];
    try expect(nest.days == 1.5 and nest.mother == 1 and nest.sire == 2);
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
    for ([_]Handle{ first, second }, [_]f64{ 0.4, 1 }) |h, factor| {
        const d = b.kernel.dinoRow(h.index);
        const plan = &b.plans[h.index];
        const build = plan.growth.build;
        var expected: f64 = 0;
        for (@import("content").rules.profiles) |profile| {
            if (!std.mem.eql(u8, profile.model, def.model)) continue;
            expected = std.math.lerp(profile.life[0], profile.life[1], (plan.wild.life_factor - 0.85) / 0.3);
        }
        try t.expectApproxEqAbs(expected * factor, d.life, 0.0001);
        try t.expectApproxEqAbs(@as(f64, def.run_speed) * plan.wild.pace, d.run, 0.0001);
        try t.expectApproxEqAbs(@as(f64, def.mass) * build * build * build, plan.mass_kg, 0.0001);
        try t.expectApproxEqAbs(@as(f64, def.food) * build * build, plan.food_kg, 0.0001);
        try expect(d.growth == 0 and d.hunger >= 0.1 and d.hunger <= 0.3);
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
