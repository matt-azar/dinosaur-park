//! Use real hatch records to assign the animals' appearance and behaviour.
//! A swimming resident still needs a legal dry release site in its exhibit.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const hatch = @import("../dinosaurs/hatch.zig");
const Handle = @import("../simulation/entities.zig").Handle;
const Text = []const u8;

pub const Animal = struct {
    species: Text,
    male: bool,
    x: f64,
    z: f64,
    heading: f64,
    home: [2]u16,
    age: f64,
    hatched: bool,
    life: f64 = 0,
    life_factor: ?f64 = null,
    health: f64 = 1,
    mother: u32 = 0,
    sire: u32 = 0,
    band: u32 = 0,
    fatigue: f64 = 0,
    sterile: bool = false,
    sick: bool = false,
    growth: f64 = 1,
    build: f64,
    pace: f64,
    hunger: f64,
    thirst: f64,
};

// ShowcaseBuilder.GENOME. A complete study does not fill a genome.
const species = [_]struct { Text, f64, Text }{
    .{ "edmontosaurus", 1, "" },
    .{ "thescelosaurus", 0.95, "" },
    .{ "deinonychus", 0.90, "" },
    .{ "deinosuchus", 0.90, "" },
    .{ "stegosaurus", 0.85, "" },
    .{ "allosaurus", 0.80, "" },
    .{ "ankylosaurus", 0.80, "" },
    .{ "triceratops", 0.75, "Bramble" },
    .{ "quetzalcoatlus", 0.70, "" },
    .{ "brachiosaurus", 0.70, "Willow" },
    .{ "spinosaurus", 0.65, "Driftwood" },
    .{ "tyrannosaurus", 0.60, "Ember" },
};

const species_index = blk: {
    @setEvalBranchQuota(5000);
    var entries: [species.len]struct { Text, u8 } = undefined;
    for (species, 0..) |row, i| {
        for (species[0..i]) |prior| {
            if (std.mem.eql(u8, row[0], prior[0])) @compileError("duplicate Showcase species " ++ row[0]);
        }
        entries[i] = .{ row[0], @intCast(i) };
    }
    break :blk std.StaticStringMap(u8).initComptime(entries);
};

test "Showcase genome and names follow resident species" {
    for (species, 0..) |row, i| try std.testing.expectEqual(i, species_index.get(row[0]).?);
    try std.testing.expect(species_index.get("unknown") == null);
}

fn release(s: *Simulation, src: Animal, genome: f64) !Handle {
    const m = &park.world.get().map;
    const data = s.catalog.?.data();
    const x: i32 = src.home[0];
    const z: i32 = src.home[1];
    if (!m.inBounds(x, z)) return error.BadShowcaseHome;
    var radius: i32 = 0;
    while (radius <= 12) : (radius += 1) {
        var dz = -radius;
        while (dz <= radius) : (dz += 1) {
            var dx = -radius;
            while (dx <= radius) : (dx += 1) {
                if (@max(@abs(dx), @abs(dz)) != radius or !m.inBounds(x + dx, z + dz)) continue;
                const req = hatch.Request{ .species = src.species, .x = @intCast(x + dx), .z = @intCast(z + dz) };
                return hatch.spawnWithGenome(&s.population.?, data, req, genome) catch |err| switch (err) {
                    error.HatchSiteOccupied, error.HatchSiteBlocked, error.ExhibitRequired, error.NoRoomForHatchling => continue,
                    else => return err,
                };
            }
        }
    }
    return error.NoShowcaseHome;
}

pub fn restore(s: *Simulation, src: Animal, genome: f64, name: Text, morning: u64) !void {
    const h = try release(s, src, genome);
    const herd = &s.population.?.herd;
    const d = herd.kernel.dinoRow(h.index);
    const plan = &herd.plans[h.index];
    const kind = &s.catalog.?.data().species[plan.wild.species];
    const m = &park.world.get().map;
    const home = m.index(src.home[0], src.home[1]);
    if (m.isExhibit(m.region[home])) plan.home = @intCast(home);
    d.x = src.x;
    d.y = m.groundY(src.x, src.z);
    d.z = src.z;
    d.px = d.x;
    d.py = d.y;
    d.pz = d.z;
    d.heading = src.heading;
    d.pheading = src.heading;
    // Age is measured at the time the player takes over. Run this
    // morning once. Adult founders predate the first hatchery release.
    const data = s.catalog.?.data();
    const day: f64 = @floatFromInt(@import("../economy/economy.zig").dayTicks(data));
    const age: u64 = @intFromFloat(@round(src.age * day));
    if (age < morning or (src.life_factor == null and age - morning > s.time.tick)) return error.BadShowcaseAge;
    d.age = @as(f64, @floatFromInt(age - morning)) / day;
    plan.wild.birth_tick = if (src.hatched) @max(1, s.time.tick -| (age - morning)) else 0;
    d.life = src.life;
    // Offspring inherit their parents' unscaled lifespan factors. Undo
    // the sampled genome adjustment used by hatch.born.
    const rules = @import("content").rules;
    const threshold = data.settings.hatch_genome;
    const factor = rules.genome_life_low + (1 - rules.genome_life_low) * (genome - threshold) / (1 - threshold);
    if (@import("content").model_index.get(kind.model)) |i| {
        const pr = rules.profiles[i];
        const range = pr.life[1] - pr.life[0];
        if (src.life_factor) |life| {
            plan.wild.life_factor = life;
            d.life = (pr.life[0] + range * std.math.clamp((life - 0.85) / 0.3, 0, 1)) * factor;
        } else if (range > 0) plan.wild.life_factor = 0.85 + 0.3 * std.math.clamp((src.life / factor - pr.life[0]) / range, 0, 1);
    }
    d.growth = src.growth;
    d.shown = src.growth;
    d.health = src.health;
    plan.wild.sterile = src.sterile;
    plan.wild.mother = src.mother;
    plan.wild.sire = src.sire;
    plan.wild.band = src.band;
    herd.ecology.next_band = @max(herd.ecology.next_band, try std.math.add(u32, src.band, 1));
    plan.fatigue = src.fatigue;
    if (src.sick) d.dflags = @floatFromInt(@as(u32, @intFromFloat(d.dflags)) | park.animals.DF.DF_SICK);
    d.hunger = src.hunger;
    d.thirst = src.thirst;
    if (src.male != d.has(park.spatial.MALE)) d.flags = @floatFromInt(@as(u32, @intFromFloat(d.flags)) ^ park.spatial.MALE);
    d.run = d.run / plan.wild.pace * src.pace;
    plan.wild.pace = src.pace;
    plan.food_kg = kind.food * src.build * src.build;
    plan.mass_kg = kind.mass * src.build * src.build * src.build;
    plan.growth.build = src.build;
    plan.growth.resize(d);
    if (name.len != 0) {
        var event: @import("../simulation/events.zig").Event = undefined;
        try @import("../wildlife/wildlife.zig").apply(s, .{ .rename = .{ .subject = h, .name = name } }, 0, &event);
    }
}

pub fn install(s: *Simulation, morning: u64) !void {
    const data = s.catalog.?.data();
    const research = &s.research.?.r;
    @memset(research.unlocked, true);
    @memset(research.studied, true);
    research.completed = research.unlocked.len;
    for (species) |row| research.species[try hatch.speciesIndex(data, row[0])].genome = row[1];
    const doc = try std.json.parseFromSlice([]const Animal, s.allocator, @import("content").file("examples/showcase/residents.json"), .{});
    defer doc.deinit();
    var seen: [species.len]bool = @splat(false);
    for (doc.value) |src| {
        errdefer std.log.err("Showcase {s} at {d},{d}", .{ src.species, src.home[0], src.home[1] });
        const i = species_index.get(src.species) orelse return error.UnknownSpecies;
        const row = species[i];
        try restore(s, src, row[1], if (seen[i]) "" else row[2], morning);
        seen[i] = true;
    }
    if (std.mem.findScalar(bool, &seen, false) != null) return error.MissingShowcaseSpecies;
    try s.population.?.sync(&s.visitors);
    try s.ops.fences.refresh(s);
}
