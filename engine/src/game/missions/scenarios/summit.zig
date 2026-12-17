//! Matt's authored Summit Run. SUM1 stores its side in cells, then the
//! little-endian f32 corner heights and one tree code per cell. The roster
//! is a game data asset. It doesn't require a player save or legacy reader.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../../simulation/simulation.zig").Simulation;
const Handle = @import("../../simulation/entities.zig").Handle;
const Draft = @import("../../../world/edit.zig").Draft;
const habitat = @import("../../wildlife/stock_birth.zig");
const hatch = @import("../../dinosaurs/hatch.zig");
const DraftAnimal = struct {
    number: u32,
    species: []const u8,
    male: bool,
    x: f64,
    z: f64,
    heading: f64,
    home: [2]u16,
    age: f64,
    build: f64,
    pace: f64,
    life_factor: f64,
    hunger: f64,
    thirst: f64,
    comfort: f64,
    band: u32,
    breed_t: f64,
    wins: u32,
    kills: u32,
};
const Stock = struct {
    kind: enum { goat, pig },
    x: f64,
    z: f64,
    heading: f64,
    male: bool,
    born: bool,
    age: f64,
    breed_t: f64,
    number: u32,
    anchor_x: f64,
    anchor_z: f64,
    hunger: f64,
    thirst: f64,
    band: u32,
    life: f64,
    wins: u32,
};
const Roster = struct { dinosaurs: []const DraftAnimal, livestock: []const Stock, counter: u32 };

pub fn ground(s: *Simulation) !void {
    const bytes = @embedFile("../../../../scenarios/summit.land");
    var draft = try Draft.init(s);
    defer draft.deinit();
    const g = &draft.grid;
    if (!std.mem.eql(u8, bytes[0..4], "SUM1") or std.mem.readInt(u32, bytes[4..8], .little) != g.h.n or
        bytes.len != 8 + g.heights.len * 4 + g.tree.len) return error.BadSummitMap;
    for (g.heights, 0..) |*h, i| {
        h.* = @bitCast(std.mem.readInt(u32, bytes[8 + 4 * i ..][0..4], .little));
    }
    @memcpy(g.tree, bytes[8 + 4 * g.heights.len ..]);
    for (g.tree, draft.changed) |tree, *change| change.* = .{ .op = if (tree == 0) .clear else .plant };
    g.updateWater();
    draft.publish(s) catch |err| switch (err) {
        error.NoChange => {},
        else => return err,
    };
}

fn place(row: anytype, src: anytype) void {
    const m = &park.world.get().map;
    row.x = src.x;
    row.y = m.groundY(src.x, src.z);
    row.z = src.z;
    row.px = row.x;
    row.py = row.y;
    row.pz = row.z;
    row.heading = src.heading;
    row.pheading = row.heading;
    row.number = @floatFromInt(src.number);
    row.age = src.age;
    row.hunger = src.hunger;
    row.thirst = src.thirst;
}

// A founder is constructed on dry, unoccupied land using the same checks
// as wildlife releases. The authored positions include animals mid-swim
// and between trees. Restore those positions after allocating each row.
fn founder(s: *Simulation, src: DraftAnimal) !Handle {
    const m = &park.world.get().map;
    const catalog = s.catalog.?.data();
    const cx: i32 = src.home[0];
    const cz: i32 = src.home[1];
    var ring: i32 = 0;
    while (ring <= 20) : (ring += 1) {
        var dz = -ring;
        while (dz <= ring) : (dz += 1) {
            var dx = -ring;
            while (dx <= ring) : (dx += 1) {
                if (@max(@abs(dx), @abs(dz)) != ring or !m.inBounds(cx + dx, cz + dz)) continue;
                const row = hatch.founder(&s.population.?, catalog, .{ .species = src.species, .x = @intCast(cx + dx), .z = @intCast(cz + dz) }, src.male) catch |err| switch (err) {
                    error.HatchSiteBlocked, error.HatchSiteOccupied => continue,
                    else => return err,
                };
                return row;
            }
        }
    }
    return error.NoSummitHome;
}

fn resident(s: *Simulation, src: DraftAnimal) !void {
    const h = try founder(s, src);
    const pop = &s.population.?;
    const k = pop.herd.kernel;
    const row = k.dinoRow(h.index);
    const plan = &pop.herd.plans[h.index];
    const bio = &plan.wild;
    const species = &s.catalog.?.data().species[bio.species];
    pop.registry.get(h).?.number = src.number;
    place(row, src);
    row.run = row.run / bio.pace * src.pace;
    for (@import("../../../../data/rules.zig").profiles) |profile| {
        if (!std.mem.eql(u8, profile.model, species.model)) continue;
        row.life = profile.life[0] + (profile.life[1] - profile.life[0]) * std.math.clamp((src.life_factor - 0.85) / 0.3, 0, 1);
        break;
    }
    plan.home = @intCast(park.world.get().map.index(src.home[0], src.home[1]));
    plan.food_kg = species.food * src.build * src.build;
    plan.mass_kg = species.mass * src.build * src.build * src.build;
    plan.growth.build = src.build;
    plan.growth.resize(row);
    bio.pace = src.pace;
    bio.life_factor = src.life_factor;
    bio.comfort = src.comfort;
    bio.band = src.band;
    bio.breed_days = src.breed_t;
    bio.wins = src.wins;
    bio.kills = src.kills;
}

fn livestock(s: *Simulation, src: Stock) !void {
    const m = &park.world.get().map;
    const b = &s.population.?.herd;
    const c = m.cellOf(src.x, src.z);
    const i = b.stock.slots;
    const kind: usize = if (src.kind == .goat) park.spatial.GOAT else park.spatial.PIG;
    const home = m.cellOf(src.anchor_x, src.anchor_z);
    const start = if (m.isWalkable(c.x, c.z) and !m.isWater(c.x, c.z)) c else home;
    _ = try habitat.grown(b, kind, @intCast(start.x), @intCast(start.z));
    const row = b.kernel.stockRow(i);
    place(row, src);
    row.life = src.life;
    row.band = @floatFromInt(src.band);
    row.put(park.animals.SF.SF_MALE, src.male);
    row.put(park.animals.SF.SF_ANCHOR, src.anchor_x >= 0);
    row.anchor_x = src.anchor_x;
    row.anchor_z = src.anchor_z;
    b.stock.counter = src.number;
    b.stock.social[i] = .{ .breed_days = src.breed_t, .born = src.born, .wins = src.wins };
}

pub fn install(s: *Simulation) !void {
    try ground(s);
    const parsed = try std.json.parseFromSlice(Roster, s.allocator, @embedFile("../../../../scenarios/summit.json"), .{});
    defer parsed.deinit();
    for (parsed.value.dinosaurs) |row| try resident(s, row);
    for (parsed.value.livestock) |row| try livestock(s, row);
    s.population.?.herd.stock.counter = parsed.value.counter;
    try s.population.?.sync(&s.visitors);
}
