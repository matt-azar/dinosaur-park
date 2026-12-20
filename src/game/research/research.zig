//! Park research follows scripts/research.gd. Work, fossils and unlocks
//! index the catalog saved with this park. The two hosts share no state.
const std = @import("std");
const tm = @import("park").timers;
const Data = @import("../../integration/catalog.zig").Data;
const Simulation = @import("../simulation/simulation.zig").Simulation;
const rules = @import("content").rules;
const dt = @import("../../integration/clock.zig").TICK;
const Id = []const u8;
const Allocator = std.mem.Allocator;
const Job = struct { index: u8, left: f64 };
const Species = struct { fossils: u32 = 0, genome: f64 = 0 };
pub const Action = enum { expedition, study, project };

fn index(rows: anytype, id: Id) !u8 {
    for (rows, 0..) |row, i| if (std.mem.eql(u8, row.id, id)) return @intCast(i);
    return error.UnknownResearch;
}

// Sim.seed_of("research") hashes the decimal run seed. Godot's
// RandomNumberGenerator uses its own PCG stream, separate from the native
// simulation streams. Only the state advances between expeditions.
const increment = 1442695040888963407 * 2 + 1;
fn initialSeed(seed: u64) u64 {
    var buf: [40]u8 = undefined;
    const key = std.fmt.bufPrint(&buf, "research {d}", .{@as(i64, @bitCast(seed))}) catch unreachable;
    var h: u32 = 5381;
    for (key) |c| h = h *% 33 +% c;
    var pcg = std.Random.Pcg{ .s = increment + @as(u64, h), .i = increment };
    _ = pcg.random().int(u32);
    return pcg.s;
}

fn finds(random: std.Random, limits: [2]u16) u32 {
    if (limits[0] == limits[1]) return limits[0];
    const span = @as(u32, limits[1]) - limits[0] + 1;
    const threshold = (0 -% span) % span;
    while (true) {
        const value = random.int(u32);
        if (value >= threshold) return limits[0] + value % span;
    }
}

fn maxTeams(data: *const Data) usize {
    var n: usize = rules.max_expeditions;
    for (data.paleo) |p| n += p.teams orelse 0;
    return n;
}

fn duration(data: *const Data, row: anytype) f64 {
    return row.days * data.settings.day_length;
}

fn prerequisites(rows: anytype, done: []const bool, i: usize) !void {
    for (rows[i].needs) |id| if (!done[try index(rows, id)]) return error.ResearchPrerequisite;
}

// Only the studies supplied by a custom exercise can omit their
// prerequisites. The save already carries the design and its own catalog.
const Opening = @import("../missions/scenarios/settings.zig").Opening;
const Grants = struct {
    unlock_all: bool = false,
    genome: [256]?f64 = @splat(null),

    fn read(a: Allocator, data: *const Data, opening: ?*const Opening) !Grants {
        const src = opening orelse return .{};
        var arena = std.heap.ArenaAllocator.init(a);
        defer arena.deinit();
        const fields = (try src.read(arena.allocator())).object;
        var grants = Grants{};
        if (fields.get("unlock")) |tech| {
            for (tech.array.items) |id| if (std.mem.eql(u8, id.string, "all")) {
                grants.unlock_all = true;
            };
        }
        if (fields.get("genome")) |values| {
            var it = values.object.iterator();
            while (it.next()) |row| {
                const i = try index(data.species, row.key_ptr.*);
                grants.genome[i] = try @import("../missions/scenarios/criteria.zig").number(row.value_ptr.*);
            }
        }
        return grants;
    }

    fn supplies(g: *const Grants, data: *const Data, i: usize) !bool {
        if (g.unlock_all) return true;
        const id = data.paleo[i].species orelse return false;
        return (g.genome[try index(data.species, id)] orelse 0) >= data.settings.hatch_genome;
    }
};

const Record = struct {
    stream: u64,
    completed: u64 = 0,
    species: []Species,
    studied: []bool,
    // Apex Exhibit supplies this one completed embryo study with its genome.
    // The supplied study does not unlock its prerequisites or other species.
    sponsored: ?u16 = null,
    unlocked: []bool,
    digs: []?Job,
    study: ?Job = null,
    projects: [2]?Job = .{ null, null },
    lab_progress: f64 = 0,

    pub fn teams(r: *const Record, data: *const Data) usize {
        var n: usize = rules.max_expeditions;
        for (data.paleo, r.studied) |p, done| {
            if (done) n += p.teams orelse 0;
        }
        return n;
    }

    pub fn siteOpen(r: *const Record, data: *const Data, site: Id) bool {
        for (data.paleo, r.studied) |p, done| {
            if (p.site) |id| if (std.mem.eql(u8, id, site)) return done;
        }
        return true;
    }

    fn studyNeeds(r: *const Record, data: *const Data, i: usize) !void {
        if (r.sponsored == null or r.sponsored.? != i) try prerequisites(data.paleo, r.studied, i);
        if (data.paleo[i].species) |id| {
            if (r.species[try index(data.species, id)].genome < data.settings.hatch_genome)
                return error.InsufficientGenome;
        }
    }

    fn eligible(r: *const Record, data: *const Data, i: usize) !void {
        if (r.species[i].genome < data.settings.hatch_genome) return error.InsufficientGenome;
        if (r.needsEmbryology(data, i)) return error.EmbryologyRequired;
    }

    fn needsEmbryology(r: *const Record, data: *const Data, i: usize) bool {
        for (data.paleo, r.studied) |p, done| {
            if (!done and std.mem.eql(u8, p.species orelse continue, data.species[i].id)) return true;
        }
        return false;
    }

    fn validateJob(job: Job, data: *const Data, rows: anytype) !void {
        if (job.index >= rows.len or !(job.left > 0 and job.left <= duration(data, rows[job.index])))
            return error.InvalidResearchJob;
    }

    fn validate(r: *const Record, data: *const Data, grants: *const Grants) !void {
        if (r.species.len != data.species.len or r.studied.len != data.paleo.len or
            r.unlocked.len != data.tech.len or r.digs.len != maxTeams(data) or
            !(r.lab_progress >= 0 and r.lab_progress < 1) or r.species[0].genome < (grants.genome[0] orelse 1))
            return error.InvalidResearch;
        for (r.species, 0..) |sp, i| if (!(sp.genome >= (grants.genome[i] orelse 0) and sp.genome <= 1)) return error.InvalidGenome;
        if (r.sponsored) |i| {
            if (i >= r.studied.len or !r.studied[i] or !std.mem.eql(u8, data.paleo[i].id, "embryo_tyrannosaurus") or !std.mem.eql(u8, data.paleo[i].species orelse "", "tyrannosaurus")) return error.InvalidSponsoredStudy;
        }
        for (r.studied, 0..) |done, i| if (done and !try grants.supplies(data, i)) try r.studyNeeds(data, i);
        for (r.unlocked, 0..) |done, i| if (done) try prerequisites(data.tech, r.unlocked, i);
        const capacity = r.teams(data);
        for (r.digs, 0..) |maybe, i| {
            const job = maybe orelse continue;
            try validateJob(job, data, data.dig_sites);
            if (i >= capacity or (i > 0 and r.digs[i - 1] == null) or !r.siteOpen(data, data.dig_sites[job.index].id))
                return error.InvalidExpedition;
        }
        if (r.study) |job| {
            try validateJob(job, data, data.paleo);
            if (r.studied[job.index]) return error.InvalidResearchJob;
            try r.studyNeeds(data, job.index);
        }
        for (r.projects, 0..) |maybe, i| {
            const job = maybe orelse continue;
            try validateJob(job, data, data.tech);
            if (r.unlocked[job.index] or (i == 1 and (r.projects[0] == null or r.projects[0].?.index == job.index)))
                return error.InvalidResearchJob;
            try prerequisites(data.tech, r.unlocked, job.index);
        }
    }

    pub fn nextFossil(r: *const Record, data: *const Data) ?usize {
        var best: ?usize = null;
        var gap: f64 = 3;
        for (r.species, 0..) |sp, i| {
            if (sp.fossils == 0) continue;
            const g = sp.genome;
            const milestone = data.settings.hatch_genome;
            const distance = if (g >= 1) 2 else (if (g < milestone) milestone else 1) - g;
            if (distance < gap) {
                gap = distance;
                best = i;
            }
        }
        return best;
    }
};

pub const State = struct {
    arena: std.heap.ArenaAllocator,
    r: Record,

    pub fn init(a: Allocator, data: *const Data, seed: u64, saved: []const u8) !State {
        return initWithGrants(a, data, seed, saved, null);
    }

    pub fn initWithGrants(a: Allocator, data: *const Data, seed: u64, saved: []const u8, opening: ?*const Opening) !State {
        var arena = std.heap.ArenaAllocator.init(a);
        errdefer arena.deinit();
        const alloc = arena.allocator();
        if (saved.len != 0) {
            if (saved.len > 4 * 1024 * 1024) return error.InvalidResearch;
            const r = try std.json.parseFromSliceLeaky(Record, alloc, saved, .{ .allocate = .alloc_always });
            const grants = try Grants.read(a, data, opening);
            try r.validate(data, &grants);
            return .{ .arena = arena, .r = r };
        }
        const r = Record{
            .stream = initialSeed(seed),
            .species = try alloc.alloc(Species, data.species.len),
            .studied = try alloc.alloc(bool, data.paleo.len),
            .unlocked = try alloc.alloc(bool, data.tech.len),
            .digs = try alloc.alloc(?Job, maxTeams(data)),
        };
        @memset(r.species, .{});
        r.species[0].genome = 1;
        @memset(r.studied, false);
        @memset(r.unlocked, false);
        @memset(r.digs, null);
        return .{ .arena = arena, .r = r };
    }

    pub fn deinit(self: *State) void {
        self.arena.deinit();
    }

    pub fn write(self: *const State, w: *std.Io.Writer) !void {
        try std.json.Stringify.value(self.r, .{}, w);
    }

    pub fn canHatch(self: *const State, data: *const Data, i: usize) !void {
        try self.r.eligible(data, i);
    }

    pub fn required(self: *const State, data: *const Data, key: Id) ?usize {
        for (data.tech, self.r.unlocked, 0..) |tech, done, i| {
            if (done) continue;
            for (tech.unlocks) |id| if (std.mem.eql(u8, key, id)) return i;
        }
        return null;
    }
    pub fn checkUnlock(self: *const State, data: *const Data, key: Id) !void {
        if (self.required(data, key) != null) return error.DevelopmentRequired;
    }
};

pub fn labs(s: *const Simulation) usize {
    return s.buildings.count(s.catalog.?.data(), .lab, s.time.tick);
}

pub fn studyRate(count: usize) f64 {
    if (count == 0) return 0;
    const extra: f64 = @floatFromInt(@min(count, rules.study_labs_max) - 1);
    return 1 + rules.study_lab_gain * extra;
}

test "studies pause without a lab and gain speed through the fifth lab" {
    for ([_]f64{ 0, 1, 1.25, 1.5, 1.75, 2, 2 }, 0..) |speed, n| try std.testing.expectEqual(speed, studyRate(n));
}

pub fn workshop(s: *const Simulation) bool {
    return s.buildings.count(s.catalog.?.data(), .rd, s.time.tick) != 0;
}

pub const Order = struct {
    index: u8,
    slot: usize,
    cost: u32,
    seconds: f64,
    id: Id,
};

/// The panel and the command dispatcher use identical prices, prerequisites,
/// capacity and budget checks. A quote never reserves a slot or debits cash.
pub fn quote(s: *const Simulation, action: Action, id: Id) !Order {
    const r = if (s.research) |*state| &state.r else return error.ResearchDisabled;
    const data = s.catalog.?.data();
    const i = switch (action) {
        .study => try index(data.paleo, id),
        .project => try index(data.tech, id),
        .expedition => try index(data.dig_sites, id),
    };
    const slot: usize = switch (action) {
        .expedition => blk: {
            if (!r.siteOpen(data, id)) return error.SurveyRequired;
            for (r.digs[0..r.teams(data)], 0..) |d, n| if (d == null) break :blk n;
            return error.NoDigTeamAvailable;
        },
        .study => blk: {
            if (r.studied[i]) return error.AlreadyStudied;
            if (r.study != null) return error.StudyInProgress;
            try r.studyNeeds(data, i);
            if (labs(s) == 0) return error.FossilLabRequired;
            break :blk 0;
        },
        .project => blk: {
            if (r.unlocked[i]) return error.AlreadyDeveloped;
            for (r.projects) |maybe| if (maybe) |job| {
                if (job.index == i) return error.ProjectInProgress;
            };
            try prerequisites(data.tech, r.unlocked, i);
            if (r.projects[0] == null) break :blk 0;
            if (r.projects[1] != null or !workshop(s)) return error.NoProjectSlot;
            break :blk 1;
        },
    };
    switch (action) {
        inline else => |kind| {
            const row = switch (kind) {
                .study => data.paleo[i],
                .project => data.tech[i],
                .expedition => data.dig_sites[i],
            };
            const line = @import("../economy/finance.zig").Line{ .category = .research, .amount = row.cost };
            const ledger = &s.economy.?;
            try ledger.check(line);
            return .{ .index = i, .slot = slot, .cost = row.cost, .seconds = duration(data, row), .id = row.id };
        },
    }
}

pub fn start(s: *Simulation, action: Action, id: Id, command: u64) !Id {
    const order = try quote(s, action, id);
    const r = &s.research.?.r;
    const slot = switch (action) {
        .expedition => &r.digs[order.slot],
        .study => &r.study,
        .project => &r.projects[order.slot],
    };
    slot.* = .{ .index = order.index, .left = order.seconds };
    s.economy.?.record(.{ .category = .research, .amount = order.cost }, &s.events, s.time.tick, command);
    return order.id;
}

fn sellDuplicates(s: *Simulation, amount: u64) !void {
    if (amount == 0) return;
    const line = @import("../economy/finance.zig").Line{ .category = .fossil_sales, .amount = amount };
    try s.economy.?.check(line);
    s.economy.?.record(line, &s.events, s.time.tick, 0);
}

fn duplicateValue(data: *const Data, i: usize) u64 {
    return @intFromFloat(1000 * data.species[i].rarity);
}

fn dig(s: *Simulation, r: *Record, data: *const Data, site: usize) !void {
    const row = data.dig_sites[site];
    var pcg = std.Random.Pcg{ .s = r.stream, .i = increment };
    const random = pcg.random();
    var total: u32 = 0;
    for (row.species) |sp| total += sp.weight;
    var found: [256]u32 = @splat(0);
    var sold: u64 = 0;
    const count = finds(random, row.finds);
    for (0..count) |_| {
        var roll = random.int(u32) % total;
        for (row.species) |sp| {
            if (roll < sp.weight) {
                const i = try index(data.species, sp.id);
                if (r.species[i].genome >= 1) sold += duplicateValue(data, i) else found[i] += 1;
                break;
            }
            roll -= sp.weight;
        }
    }
    for (r.species, 0..) |sp, i| if (found[i] > std.math.maxInt(u32) - sp.fossils) return error.FossilLimit;
    if (r.completed == std.math.maxInt(u64)) return error.ExpeditionLimit;
    try sellDuplicates(s, sold);
    r.stream = pcg.s;
    r.completed += 1;
    s.events.emit(.{ .tick = s.time.tick, .kind = .dig_returned, .value = count, .detail = row.id });
    var kept = false;
    for (r.species, 0..) |*sp, i| {
        if (found[i] == 0) continue;
        kept = true;
        sp.fossils += found[i];
        s.events.emit(.{ .tick = s.time.tick, .kind = .fossils_found, .value = found[i], .detail = data.species[i].id });
    }
    if (sold != 0) s.events.emit(.{ .tick = s.time.tick, .kind = .fossils_sold, .value = @intCast(sold), .detail = row.id });
    if (kept and labs(s) == 0) s.events.emit(.{ .tick = s.time.tick, .kind = .fossil_lab_needed });
}

// Research.advance resolves simultaneous returns from last to first.
// The lab receives all the finds before picking this tick's fossil.
pub fn returns(s: *Simulation) !void {
    const r = &s.research.?.r;
    var i: usize = 0;
    while (i < r.digs.len and r.digs[i] != null) i += 1;
    var end = i;
    while (i > 0) {
        i -= 1;
        const job = &r.digs[i].?;
        job.left = tm.sub(job.left, dt);
        if (job.left > 0) continue;
        try dig(s, r, s.catalog.?.data(), job.index);
        end -= 1;
        for (i..end) |j| r.digs[j] = r.digs[j + 1];
        r.digs[end] = null;
    }
}

fn advanceProject(s: *Simulation, r: *Record, slot: usize) void {
    const job = r.projects[slot] orelse return;
    const i = job.index;
    r.projects[slot].?.left = tm.sub(r.projects[slot].?.left, dt);
    if (r.projects[slot].?.left > 0) return;
    r.unlocked[i] = true;
    s.events.emit(.{ .tick = s.time.tick, .kind = .project_completed, .detail = s.catalog.?.data().tech[i].id });
    if (slot == 0) r.projects[0] = r.projects[1];
    r.projects[1] = null;
}

pub fn advance(s: *Simulation) !void {
    const r = &s.research.?.r;
    const data = s.catalog.?.data();
    if (r.projects[1] != null and workshop(s)) advanceProject(s, r, 1);
    advanceProject(s, r, 0);
    const fossil = r.nextFossil(data);
    if (fossil == null and r.study == null) {
        r.lab_progress = 0;
        return;
    }
    const n = labs(s);
    if (n == 0) {
        r.lab_progress = 0;
        return;
    }
    if (r.study) |*job| {
        job.left -= dt * studyRate(n);
        if (job.left <= 0) {
            r.studied[job.index] = true;
            const study = data.paleo[job.index];
            s.events.emit(.{ .tick = s.time.tick, .kind = .study_completed, .detail = study.id, .value = if (study.teams != null) @intCast(r.teams(data)) else 0 });
            r.study = null;
        }
    }
    const i = fossil orelse {
        r.lab_progress = 0;
        return;
    };
    const sp = &r.species[i];
    const row = data.species[i];
    r.lab_progress += dt * @as(f64, @floatFromInt(n)) / (data.settings.lab_time * row.rarity);
    if (r.lab_progress < 1) return;
    if (sp.genome >= 1) {
        try sellDuplicates(s, duplicateValue(data, i));
    } else {
        const before = sp.genome;
        // Preserve Research._process_fossil's rounding allowance.
        sp.genome = @min(1.0, before + 1.0 / @as(f64, @floatFromInt(row.fossils)) + 0.0001);
        s.events.emit(.{ .tick = s.time.tick, .kind = .fossil_decoded, .detail = row.id, .value = @intFromFloat(sp.genome * 100) });
        if (before < data.settings.hatch_genome and sp.genome >= data.settings.hatch_genome) {
            // Remember which step was unlocked at the time of the notice.
            const study = r.needsEmbryology(data, i);
            s.events.emit(.{ .tick = s.time.tick, .kind = .genome_ready, .detail = row.id, .value = @intFromBool(study) });
        } else if (sp.genome >= 1) s.events.emit(.{ .tick = s.time.tick, .kind = .genome_complete, .detail = row.id });
    }
    r.lab_progress = 0;
    sp.fossils -= 1;
}

pub fn inspect(s: *const Simulation, out: *std.Io.Writer) !void {
    const r = if (s.research) |*state| &state.r else return out.writeAll("RESEARCH disabled\n");
    const data = s.catalog.?.data();
    var away: usize = 0;
    for (r.digs) |job| away += @intFromBool(job != null);
    try out.print("RESEARCH tick={d} teams={d} away={d} completed={d} labs={d} lab_progress={d:.6} next={s} project_slots={d}\n", .{
        s.time.tick,                                                r.teams(data),                      away, r.completed, labs(s), r.lab_progress,
        if (r.nextFossil(data)) |i| data.species[i].id else "none", @as(u8, if (workshop(s)) 2 else 1),
    });
    for (r.digs) |maybe| {
        const job = maybe orelse break;
        try out.print("DIG site={s} left={d:.4}\n", .{ data.dig_sites[job.index].id, job.left });
    }
    for (data.dig_sites) |site| try out.print("SITE id={s} open={} cost={d} days={d}\n", .{ site.id, r.siteOpen(data, site.id), site.cost, site.days });
    for (r.species, data.species, 0..) |sp, row, i| {
        const reason = if (r.eligible(data, i)) |_| "ready" else |err| @errorName(err);
        try out.print("GENOME species={s} fossils={d} genome={d:.6} hatch={s} waiting={d}\n", .{ row.id, sp.fossils, sp.genome, reason, s.buildings.waiting[i] });
    }
    for (data.paleo, r.studied, 0..) |row, done, i| {
        const job = r.study;
        const left = if (job != null and job.?.index == i) job.?.left else 0;
        try out.print("STUDY id={s} done={} left={d:.4} cost={d} days={d}\n", .{ row.id, done, left, row.cost, row.days });
    }
    for (data.tech, r.unlocked, 0..) |row, done, i| {
        var left: f64 = 0;
        for (r.projects) |maybe| if (maybe) |job| {
            if (job.index == i) left = job.left;
        };
        try out.print("PROJECT id={s} done={} left={d:.4} cost={d} days={d}\n", .{ row.id, done, left, row.cost, row.days });
    }
}

test "Sim.seed_of research stream matches Godot 4.7" {
    var pcg = std.Random.Pcg{ .s = initialSeed(12345), .i = increment };
    try std.testing.expectEqual(3445613916, pcg.random().int(u32));
    try std.testing.expectEqual(1523464802, pcg.random().int(u32));
}
