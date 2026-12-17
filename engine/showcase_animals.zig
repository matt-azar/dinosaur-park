//! Use real hatch records to assign the animals' appearance and behaviour.
//! A swimming resident still needs a legal dry release site in its exhibit.
const std = @import("std");
const park = @import("park");
const Simulation = @import("simulation.zig").Simulation;
const hatch = @import("hatch.zig");
const Handle = @import("entities.zig").Handle;
const Text = []const u8;

const Animal = struct {
    species: Text,
    male: bool,
    x: f64,
    z: f64,
    heading: f64,
    home: [2]u16,
    age: f64,
    life: f64,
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

fn restore(s: *Simulation, src: Animal, genome: f64, name: Text) !void {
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
    d.age = src.age;
    d.life = src.life;
    d.growth = 1;
    d.shown = 1;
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
        var event: @import("events.zig").Event = undefined;
        try @import("wildlife.zig").apply(s, .{ .rename = .{ .subject = h, .name = name } }, 0, &event);
    }
}

pub fn install(s: *Simulation) !void {
    const data = s.catalog.?.data();
    const research = &s.research.?.r;
    @memset(research.unlocked, true);
    @memset(research.studied, true);
    research.completed = research.unlocked.len;
    for (species) |row| research.species[try hatch.speciesIndex(data, row[0])].genome = row[1];
    const doc = try std.json.parseFromSlice([]const Animal, s.allocator, @embedFile("examples/showcase/residents.json"), .{});
    defer doc.deinit();
    var seen: [species.len]bool = @splat(false);
    for (doc.value) |src| {
        errdefer std.log.err("Showcase {s} at {d},{d}", .{ src.species, src.home[0], src.home[1] });
        for (species, 0..) |row, i| {
            if (!std.mem.eql(u8, src.species, row[0])) continue;
            try restore(s, src, row[1], if (seen[i]) "" else row[2]);
            seen[i] = true;
            break;
        } else return error.UnknownSpecies;
    }
    if (std.mem.findScalar(bool, &seen, false) != null) return error.MissingShowcaseSpecies;
    try s.population.?.sync(&s.visitors);
    try s.ops.fences.refresh(s);
}
