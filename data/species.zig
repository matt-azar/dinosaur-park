const std = @import("std");
const Diet = @import("building.zig").Diet;
const validId = @import("research.zig").validId;
const Text = []const u8;

pub const Species = struct {
    id: Text,
    name: Text,
    desc: Text,
    diet: Diet,
    model: Text,
    cost: u32,
    /// Keep a day for one living animal: food, care and handling. Saves
    /// from before per-species keep paid the flat 240 of 0.3.1.
    upkeep: u32 = 240,
    wow: f32,
    scale: f32,
    bulk: f32,
    rarity: f64,
    fossils: u16,
    color: [3]f32,
    color2: [3]f32,
    walk_speed: f32,
    run_speed: f32,
    mass: f32,
    food: f32,
    meal: f32,
    thirst_rate: f32,
    health: f32,
    attack: f32,
    defense: f32,
    space: u32,
    social: [2]u16,
    forest: f32,
    aggression: f32,
    wade: f32 = 0.07,
    shore: bool = false,
    aquatic: bool = false,
    ambush: bool = false,
    fisher: bool = false,
    flies: bool = false,
    float: f32 = 1.5,
    security: u8 = 0,

    pub fn validate(s: *const Species) !void {
        if (!validId(s.model) or s.name.len == 0 or s.name.len > 128 or s.desc.len == 0 or s.cost > 100_000_000 or s.upkeep > 100_000_000 or
            s.fossils == 0 or s.social[0] == 0 or s.social[0] > s.social[1] or s.security > 1 or
            s.space == 0 or s.space > 1_000_000 or s.run_speed < s.walk_speed or
            s.run_speed > 100 or s.scale > 100 or s.bulk > 100) return error.InvalidSpecies;
        for ([_]f64{ s.wow, s.scale, s.bulk, s.rarity, s.walk_speed, s.run_speed, s.mass, s.food, s.meal, s.thirst_rate, s.health, s.float }) |v| {
            if (!(v > 0 and v <= 1e6)) return error.InvalidSpecies;
        }
        for ([_]f32{ s.attack, s.defense }) |v| if (!(v >= 0 and v <= 1e6)) return error.InvalidSpecies;
        for (s.color ++ s.color2 ++ [_]f32{ s.forest, s.aggression, s.wade }) |v| {
            if (!(v >= 0 and v <= 1)) return error.InvalidSpecies;
        }
    }
};
