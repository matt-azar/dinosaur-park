//! Research, progression and mode definitions from Game. Validation runs at
//! catalog load. References are scoped to their own tables, like the game.
const std = @import("std");
const Id = []const u8;
const limit = 256;
const building_limit = 512;
const Set = std.StaticBitSet(limit);

pub const Site = struct {
    id: Id,
    name: []const u8,
    cost: u32,
    days: f64,
    finds: [2]u16,
    species: []const Find,

    pub const Find = struct { id: Id, weight: u16 };
};

pub const Paleo = struct {
    id: Id,
    name: []const u8,
    desc: []const u8,
    cost: u32,
    days: f64,
    needs: []const Id = &.{},
    site: ?Id = null,
    species: ?Id = null,
    teams: ?u8 = null,
};

pub const Tech = struct {
    id: Id,
    name: []const u8,
    desc: []const u8,
    cost: u32,
    days: f64,
    needs: []const Id = &.{},
    unlocks: []const Id,
};

pub const Objective = struct { id: Id, text: []const u8, reward: u32 };
pub const Rule = struct { id: Id, modes: u8 };

pub fn validId(id: Id) bool {
    if (id.len == 0 or id.len > 64 or !std.ascii.isLower(id[0])) return false;
    for (id[1..]) |c| if (!std.ascii.isLower(c) and !std.ascii.isDigit(c) and c != '_') return false;
    return true;
}

fn index(rows: anytype, id: Id) ?usize {
    for (rows, 0..) |row, i| {
        const candidate = if (@TypeOf(row) == Id) row else row.id;
        if (std.mem.eql(u8, candidate, id)) return i;
    }
    return null;
}

fn checkKeys(rows: anytype) !void {
    if (rows.len == 0 or rows.len > limit) return error.InvalidResearchCount;
    for (rows, 0..) |row, i| {
        if (!validId(row.id)) return error.InvalidResearchId;
        if (index(rows[0..i], row.id) != null) return error.DuplicateResearchId;
    }
}

fn validText(text: []const u8) bool {
    return text.len <= 4096 and std.mem.trim(u8, text, " \t\n\r").len != 0 and std.mem.findScalar(u8, text, 0) == null;
}

fn checkCost(row: anytype) !void {
    if (!validText(row.name) or row.cost == 0 or row.cost > std.math.maxInt(i32) or
        !std.math.isFinite(row.days) or row.days <= 0 or row.days > 10000) return error.InvalidResearchTerms;
}

// A study needs every listed prerequisite and, for a new embryo, access
// to at least one source of its fossils. Resolve these together because a
// survey can depend on a study whose fossils occur only at the locked site.
const Gate = struct {
    needs: Set = .empty,
    sources: Set = .empty,
};

fn prerequisites(rows: anytype, gates: []Gate) !void {
    for (rows, gates) |row, *gate| {
        try checkCost(row);
        if (!validText(row.desc) or row.needs.len > rows.len) return error.InvalidResearchProject;
        gate.* = .{};
        for (row.needs) |need| {
            const i = index(rows, need) orelse return error.UnknownPrerequisite;
            if (gate.needs.isSet(i)) return error.DuplicatePrerequisite;
            gate.needs.set(i);
        }
    }
}

fn checkReachable(gates: []const Gate) !void {
    var done: Set = .empty;
    while (done.count() < gates.len) {
        const before = done.count();
        for (gates, 0..) |gate, i| {
            if (done.isSet(i) or !gate.needs.subsetOf(done)) continue;
            if (gate.sources.count() > 0 and gate.sources.intersectWith(done).count() == 0) continue;
            done.set(i);
        }
        if (done.count() == before) return error.ResearchCycle;
    }
}

fn checkPaleo(sites: []const Site, studies: []const Paleo, species: []const Id, gates: []Gate) !void {
    try prerequisites(studies, gates);
    var survey: [limit]?usize = @splat(null);
    var embryo: [limit]?usize = @splat(null);
    for (studies, 0..) |study, i| {
        if (study.site) |id| {
            if (study.teams != null or study.species != null) return error.InvalidStudy;
            const site = index(sites, id) orelse return error.UnknownSite;
            if (site == 0 or survey[site] != null) return error.InvalidSurvey;
            survey[site] = i;
        } else if (study.species) |id| {
            if (study.teams != null) return error.InvalidStudy;
            const sp = index(species, id) orelse return error.UnknownSpecies;
            if (sp == 0 or embryo[sp] != null) return error.InvalidEmbryo;
            embryo[sp] = i;
        } else if (study.teams == null or study.teams.? == 0) return error.InvalidStudy;
    }

    // The first site and species start open. The others all need a survey
    // or an embryo study, with embryology ordered by the species table.
    var found: Set = .empty;
    var initial: Set = .empty;
    for (sites, 0..) |site, i| {
        try checkCost(site);
        if (i != 0 and survey[i] == null) return error.MissingSurvey;
        if (site.finds[0] == 0 or site.finds[0] > site.finds[1]) return error.InvalidFindRange;
        try checkKeys(site.species);
        for (site.species) |find| {
            const sp = index(species, find.id) orelse return error.UnknownSpecies;
            if (find.weight == 0) return error.InvalidFindWeight;
            found.set(sp);
            if (i == 0) {
                initial.set(sp);
            } else if (!initial.isSet(sp) and embryo[sp] != null) {
                gates[embryo[sp].?].sources.set(survey[i].?);
            }
        }
    }
    if (found.count() != species.len) return error.MissingFossils;
    for (1..species.len) |i| {
        const project = embryo[i] orelse return error.MissingEmbryo;
        if (i > 1 and !gates[project].needs.isSet(embryo[i - 1].?)) return error.BrokenEmbryoChain;
    }
    try checkReachable(gates);
}

/// Building IDs are catalog-specific. These fixed IDs also name edit tools.
pub const ToolUnlock = enum { track, road, bridge_foot, bridge_road, high_fence };

fn checkTech(projects: []const Tech, buildings: []const Id, gates: []Gate) !void {
    try prerequisites(projects, gates);
    const tools = std.enums.values(ToolUnlock);
    var unlocked: std.StaticBitSet(building_limit + tools.len) = .empty;
    for (projects) |project| {
        if (project.unlocks.len == 0 or project.unlocks.len > buildings.len + tools.len) return error.InvalidUnlockCount;
        for (project.unlocks) |id| {
            const slot = index(buildings, id) orelse blk: {
                const tool = std.meta.stringToEnum(ToolUnlock, id) orelse return error.UnknownUnlock;
                break :blk buildings.len + @as(usize, @backingInt(tool));
            };
            if (unlocked.isSet(slot)) return error.DuplicateUnlock;
            unlocked.set(slot);
        }
    }
    try checkReachable(gates);
}

/// Species and building IDs have already passed the catalog's key checks.
/// Guard their lengths here as well before using positions as bit indices.
pub fn validate(
    sites: []const Site,
    paleo: []const Paleo,
    tech: []const Tech,
    objectives: []const Objective,
    rules: []const Rule,
    species: []const Id,
    buildings: []const Id,
) !void {
    if (species.len == 0 or species.len > limit or buildings.len == 0 or buildings.len > building_limit) return error.InvalidResearchCount;
    inline for (.{ sites, paleo, tech, objectives, rules }) |rows| try checkKeys(rows);
    var gates: [limit]Gate = undefined;
    try checkPaleo(sites, paleo, species, gates[0..paleo.len]);
    try checkTech(tech, buildings, gates[0..tech.len]);
    for (objectives) |goal| {
        if (!validText(goal.text) or goal.reward > std.math.maxInt(i32)) return error.InvalidObjective;
    }
    // PARK, RESERVE and MISSION are bits 0, 2 and 3. Bit 1 was the
    // exercises mode, removed on 2026-12-20. Catalogs embedded in older
    // saves still carry it, so it is accepted and never read.
    for (rules) |rule| {
        if (rule.modes == 0 or rule.modes & ~@as(u8, 15) != 0) return error.InvalidRuleModes;
    }
}

const testing = std.testing;
const Example = struct {
    sites: [2]Site = .{
        .{ .id = "a", .name = "A", .days = 1, .cost = 10, .finds = .{ 1, 1 }, .species = &.{.{ .id = "first", .weight = 3 }} },
        .{ .id = "b", .name = "B", .days = 1, .cost = 20, .finds = .{ 1, 2 }, .species = &.{ .{ .id = "next", .weight = 2 }, .{ .id = "last", .weight = 1 } } },
    },
    paleo: [3]Paleo = .{
        .{ .id = "two", .species = "last", .needs = &.{"one"}, .name = "Two", .desc = "Two", .cost = 3, .days = 2 },
        .{ .id = "one", .species = "next", .name = "One", .desc = "One", .cost = 2, .days = 1 },
        .{ .id = "survey", .site = "b", .name = "Survey", .desc = "Dig", .cost = 1, .days = 1 },
    },
    tech: [2]Tech = .{
        .{ .id = "roads", .name = "Roads", .desc = "Access", .cost = 2, .days = 1, .unlocks = &.{ "road", "bridge_foot", "bridge_road", "track", "high_fence" } },
        .{ .id = "tours", .name = "Tours", .desc = "Access", .cost = 3, .days = 2, .needs = &.{"roads"}, .unlocks = &.{"station"} },
    },
    goal: Objective = .{ .id = "open", .text = "Open", .reward = 0 },
    rule: Rule = .{ .id = "money", .modes = 1 },

    fn check(self: *const Example) !void {
        return validate(&self.sites, &self.paleo, &self.tech, &.{self.goal}, &.{self.rule}, &.{ "first", "next", "last" }, &.{"station"});
    }
};

test "forward references and fossil sources participate in the study graph" {
    var ex: Example = .{};
    try ex.check();
    ex.paleo[2].needs = &.{"one"};
    try testing.expectError(error.ResearchCycle, ex.check());
    // A second source of the same fossil makes this route possible.
    ex.sites[0].species = &.{ .{ .id = "first", .weight = 1 }, .{ .id = "next", .weight = 1 } };
    try ex.check();
    ex.paleo[0].needs = &.{};
    try testing.expectError(error.BrokenEmbryoChain, ex.check());
    ex.paleo[0].species = "next";
    try testing.expectError(error.InvalidEmbryo, ex.check());
    ex.paleo[0].species = "unknown";
    try testing.expectError(error.UnknownSpecies, ex.check());
}

test "site definitions and studies agree on fossil availability" {
    var ex: Example = .{};
    ex.sites[0].finds = .{ 2, 1 };
    try testing.expectError(error.InvalidFindRange, ex.check());
    ex.sites[0].finds = .{ 1, 2 };
    ex.sites[0].species = &.{.{ .id = "first", .weight = 0 }};
    try testing.expectError(error.InvalidFindWeight, ex.check());
    ex.sites[0].species = &.{.{ .id = "next", .weight = 1 }};
    try testing.expectError(error.MissingFossils, ex.check());
    ex.paleo[2].site = "missing";
    try testing.expectError(error.UnknownSite, ex.check());
    ex.paleo[2].site = null;
    ex.paleo[2].teams = 1;
    try testing.expectError(error.MissingSurvey, ex.check());
}

test "development projects have unambiguous prerequisites and unlocks" {
    var ex: Example = .{};
    ex.tech[0].needs = &.{"tours"};
    try testing.expectError(error.ResearchCycle, ex.check());
    ex.tech[0].needs = &.{"survey"};
    try testing.expectError(error.UnknownPrerequisite, ex.check());
    ex.tech[0].needs = &.{};
    ex.tech[1].needs = &.{ "roads", "roads" };
    try testing.expectError(error.DuplicatePrerequisite, ex.check());
    ex.tech[1].needs = &.{"roads"};
    ex.tech[1].unlocks = &.{"high_fence"};
    try testing.expectError(error.DuplicateUnlock, ex.check());
    ex.tech[1].unlocks = &.{"bridge_track"};
    try testing.expectError(error.UnknownUnlock, ex.check());
    ex.tech[0].unlocks = &.{"road"};
    ex.tech[1].unlocks = &.{ "station", "bridge_road" };
    try ex.check();
    ex.tech[1].unlocks = &.{"unlisted"};
    try testing.expectError(error.UnknownUnlock, ex.check());
}

test "reject invalid identifiers, table bounds, costs, objective text and mode masks" {
    var ex: Example = .{};
    try testing.expect(validId("r_and_d3"));
    for ([_]Id{ "", "Bad", "1", "_id", "a/b", "a\x00", &@as([65]u8, @splat('a')) }) |id| try testing.expect(!validId(id));
    const many: [limit + 1]Rule = @splat(ex.rule);
    try testing.expectError(error.InvalidResearchCount, checkKeys(&many));
    ex.tech[1].id = ex.tech[0].id;
    try testing.expectError(error.DuplicateResearchId, ex.check());
    ex = .{};
    ex.paleo[0].days = std.math.inf(f64);
    try testing.expectError(error.InvalidResearchTerms, ex.check());
    ex.paleo[0].days = 1;
    ex.goal.text = "  ";
    try testing.expectError(error.InvalidObjective, ex.check());
    ex.goal.text = "Open";
    ex.rule.modes = 16;
    try testing.expectError(error.InvalidRuleModes, ex.check());
}

test "the exported game has a complete and reachable research graph" {
    const Key = struct { id: Id };
    const Tables = struct {
        species: []const Key,
        buildings: []const Key,
        dig_sites: []const Site,
        paleo: []const Paleo,
        tech: []const Tech,
        objectives: []const Objective,
        rules: []const Rule,
    };
    const parsed = try std.json.parseFromSlice(Tables, testing.allocator, @embedFile("game.json"), .{ .ignore_unknown_fields = true });
    defer parsed.deinit();
    const data = parsed.value;
    var species: [limit]Id = undefined;
    var buildings: [building_limit]Id = undefined;
    try testing.expect(data.species.len <= species.len and data.buildings.len <= buildings.len);
    for (data.species, 0..) |row, i| species[i] = row.id;
    for (data.buildings, 0..) |row, i| buildings[i] = row.id;
    try validate(data.dig_sites, data.paleo, data.tech, data.objectives, data.rules, species[0..data.species.len], buildings[0..data.buildings.len]);
}
