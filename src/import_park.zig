//! Converts a Godot 0.3 park or reserve save (JSON, versions 2 to 10) into a
//! native checkpoint. Used by the Load park window and the `importer` tool.
const std = @import("std");
const park = @import("park");
const layout = @import("game/openings/showcase_layout.zig");
const animals = @import("game/openings/showcase_animals.zig");
const station = @import("game/survival/survival_outpost.zig");
const Simulation = @import("game/simulation/simulation.zig").Simulation;
const Capture = @import("saves/format.zig").Capture;
const Text = []const u8;
const Job = struct { id: Text, left: f64 };
const Input = struct {
    before_tech: bool,
    before_studies: bool,
    visits: u32,
    reviews: []struct { rating: f64, taste: @import("game/visitors/visitor_arrivals.zig").Taste, thoughts: []Text, parts: @import("game/visitors/visitor_mood.zig").Parts },
    nests: []struct { species: Text, cell: u32, days: f64, count: u8, mother: u32, sire: u32, band: u32, genes: [2]@import("game/dinosaurs/ecology.zig").Gene },
    garage_read: bool,
    mascot: Text,
    reputation: f64,
    mascot_rep: f64,
    known: bool,
    opened: []Text,
    ready: []Text,
    eggs: []Job,
    digs: []Job,
    study: ?Job,
    projects: []Job,
    seed: u64,
    n: u32,
    tick: u64,
    reserve: bool,
    open: bool,
    path: Text,
    road: Text,
    track: Text,
    mid: Text,
    tree: Text,
    bollard: Text,
    bridge: Text,
    deck: Text,
    litter: Text,
    heights: Text,
    hp_h: Text,
    hp_v: Text,
    kind_h: Text,
    kind_v: Text,
    rock: Text,
    hand: []i64,
    lots: []layout.Lot,
    sites: []station.Site,
    pad: u32,
    money: i64,
    fee: u32,
    child: f64,
    senior: f64,
    prices: []@import("game/economy/prices.zig").Set,
    completed: u64,
    goals: []Text,
    studied: []Text,
    unlocked: []Text,
    lab_progress: f64,
    species: []struct { id: Text, genome: f64, fossils: u32 },
    dinos: []struct { animal: animals.Animal, name: Text, genome: f64 },
    stock: []struct { pig: bool, x: u16, z: u16 },
};
fn decode(target: []u8, src: Text) !void {
    const decoder = std.base64.standard.Decoder;
    if (try decoder.calcSizeForSlice(src) != target.len) return error.InvalidPlane;
    try decoder.decode(target, src);
}
fn find(rows: anytype, id: Text) !usize {
    for (rows, 0..) |r, i| if (std.mem.eql(u8, r.id, id)) return i;
    return error.UnknownIdentifier;
}
const Grid = @import("world/world_grid.zig").Grid;
const imported_layers = [_]Text{
    "path", "road",   "track",   "mid",  "tree", "bollard", "bridge",
    "deck", "litter", "heights", "hp_h", "hp_v", "kind_h",  "kind_v",
};
comptime {
    const world = @import("world/world.zig");
    // Recompute water from heights, project buildings and start fresh grass.
    const derived = [_]Text{ "water", "built", "cuts" };
    var seen: [world.layer_names.len]bool = @splat(false);
    for (imported_layers ++ derived) |name| {
        const i = std.meta.fieldIndex(@TypeOf(world.layers), name) orelse @compileError("Unknown MAP1 layer: " ++ name);
        if (seen[i]) @compileError("Duplicate MAP1 layer: " ++ name);
        seen[i] = true;
    }
    for (seen, world.layer_names) |classified, name| {
        if (!classified) @compileError("Missing MAP1 importer policy for " ++ name);
    }
}

fn planes(g: *Grid, in: Input) !void {
    inline for (imported_layers) |name| try decode(std.mem.sliceAsBytes(@field(g, name)), @field(in, name));
    g.updateWater();
}

// Grow away from the front, nearest to the old center first, as in
// BuildTool.grown_origins. Keep roads, planted scenery and animals intact.
fn grow(a: std.mem.Allocator, in: Input, data: *const @import("integration/catalog.zig").Data) !void {
    const site = @import("game/buildings/building_site.zig");
    const n: usize = in.n;
    var g = try Grid.init(a, in.n, data.settings.cell, data.settings.water_level);
    defer g.deinit();
    try planes(&g, in);
    try decode(g.built, in.rock);
    for (in.stock) |v| if (v.x < n and v.z < n) {
        g.built[v.z * n + v.x] = 1;
    };
    for (in.dinos) |v| {
        const x: usize = @intFromFloat(v.animal.x / 2);
        const z: usize = @intFromFloat(v.animal.z / 2);
        if (x < n and z < n) g.built[z * n + x] = 1;
    }
    for (in.lots) |lot| {
        const b = &data.buildings[try find(data.buildings, lot.kind)];
        if (lot.turn > 3 or lot.x >= n or lot.z >= n) return error.InvalidBuildingSite;
        const w, const h = site.dimensions(b, lot.turn);
        if (lot.x + w > n or lot.z + h > n) return error.InvalidBuildingSite;
        for (lot.z..lot.z + h) |z| @memset(g.built[z * n + lot.x ..][0..w], 1);
    }
    for (in.lots) |*lot| {
        if (!std.mem.endsWith(u8, lot.kind, "_small")) continue;
        const old = &data.buildings[try find(data.buildings, lot.kind)];
        const full = &data.buildings[try find(data.buildings, lot.kind[0 .. lot.kind.len - 6])];
        const w, const h = site.dimensions(old, lot.turn);
        const width, const height = site.dimensions(full, lot.turn);
        const spare = full.size[0] - old.size[0];
        choices: for (0..spare + 1) |k| {
            if (full.kind == .entrance and k != 0) break;
            const shift = if (k % 2 == 0) spare / 2 - k / 2 else spare / 2 + (k + 1) / 2;
            const spread = if (lot.turn >= 2) spare - shift else shift;
            const dx = if (lot.turn % 2 == 0) spread else if (lot.turn == 1) width - w else 0;
            const dz = if (lot.turn % 2 == 1) spare - spread else if (lot.turn == 0) height - h else 0;
            if (dx > lot.x or dz > lot.z) continue;
            const x0 = lot.x - dx;
            const z0 = lot.z - dz;
            if (x0 + width > n or z0 + height > n) continue;
            var low: f64 = std.math.inf(f64);
            var high: f64 = -std.math.inf(f64);
            for (z0..z0 + height) |z| for (x0..x0 + width) |x| {
                const i = z * n + x;
                const inside = x >= lot.x and x < lot.x + w and z >= lot.z and z < lot.z + h;
                if (!inside and g.built[i] | g.water[i] | g.path[i] | g.road[i] | g.track[i] | g.bridge[i] | g.tree[i] != 0) continue :choices;
                if ((x > x0 and g.hp_v[z * (n + 1) + x] > 0) or (z > z0 and g.hp_h[i] > 0)) continue :choices;
                low = @min(low, g.height(i));
                high = @max(high, g.height(i));
            };
            if (high - low >= 2.5) continue;
            for (z0..z0 + height) |z| @memset(g.built[z * n + x0 ..][0..width], 1);
            std.log.info("Upgraded {s} at {d},{d}", .{ lot.kind, lot.x, lot.z });
            lot.kind = full.id;
            lot.x = @intCast(x0);
            lot.z = @intCast(z0);
            break;
        }
        if (std.mem.endsWith(u8, lot.kind, "_small")) std.log.info("Kept {s} at {d},{d}", .{ lot.kind, lot.x, lot.z });
    }
}

/// 0.3 let a viewing tower or dome entrance stand across an exhibit fence.
/// The building itself closes the line there, so drop the fence edges inside
/// its footprint. An edge between two open cells of the footprint stays,
/// and the park is refused, as a fence there still matters.
fn clearFootprints(g: *Grid, lots: []const layout.Lot, data: *const @import("integration/catalog.zig").Data) !void {
    const site = @import("game/buildings/building_site.zig");
    const n: usize = g.h.n;
    for (lots) |lot| {
        const b = &data.buildings[find(data.buildings, lot.kind) catch continue];
        const w, const h = site.dimensions(b, lot.turn);
        if (lot.turn > 3 or lot.x + w > n or lot.z + h > n) continue;
        for (0..h) |dz| for (0..w) |dx| {
            const i = (lot.z + dz) * n + lot.x + dx;
            const here = site.builtCode(b, lot.turn, dx, dz) != 0;
            if (dx != 0 and (here or site.builtCode(b, lot.turn, dx - 1, dz) != 0)) {
                const v = i + lot.z + dz;
                g.hp_v[v] = 0;
                g.kind_v[v] = 0;
            }
            if (dz != 0 and (here or site.builtCode(b, lot.turn, dx, dz - 1) != 0)) {
                g.hp_h[i] = 0;
                g.kind_h[i] = 0;
            }
        };
    }
}

fn terrain(s: *Simulation, in: Input) !void {
    var draft = try @import("world/edit.zig").Draft.init(s);
    defer draft.deinit();
    const g = &draft.grid;
    try planes(g, in);
    try clearFootprints(g, in.lots, s.catalog.?.data());
    g.hand = in.hand;
    const rocks = try g.arena.allocator().alloc(u8, g.tree.len);
    try decode(rocks, in.rock);
    for (draft.changed, g.tree, rocks) |*change, tree, r| {
        change.* = if (r != 0) .{ .op = .rock, .shape = (r - 1) & 7, .size = (r - 1) >> 3 } else if (tree != 0) .{ .op = .plant } else .{ .op = .clear };
    }
    try layout.buildings(s, &draft, in.lots, in.open);
    if (in.sites.len > 0) {
        const st = &s.survival.outpost;
        if (in.sites.len > station.limit) return error.InvalidOutpost;
        st.count = @intCast(in.sites.len);
        st.pad = in.pad;
        @memcpy(st.sites[0..in.sites.len], in.sites);
        var next: u8 = 0;
        for (st.sites[0..st.count]) |*site| {
            if (site.lot == 0 or site.lot > in.lots.len) return error.InvalidOutpostLot;
            if (site.crate != null) {
                const lot = s.buildings.get(site.lot) orelse return error.InvalidOutpostLot;
                const door = @import("game/buildings/building_site.zig").front(in.n, lot.definition(s.catalog.?.data()), lot.site);
                if (door < 0) return error.InvalidOutpostCrate;
                site.crate = @intCast(door);
            }
            if (site.kind == .garage) site.story = station.garage_note;
            if (site.kind == .relay) site.story = station.relay_note;
            if (site.kind.searchable() and next < station.ordinary_notes.len) {
                site.story = station.ordinary_notes[next];
                next += 1;
            }
        }
        if (in.garage_read) {
            st.read[0] = station.garage_note;
            st.written = 1;
        }
        try @import("game/survival/survival_truck.zig").install(s);
    }
}
fn progress(s: *Simulation, in: Input) !void {
    const data = s.catalog.?.data();
    const book = &s.economy.?;
    const delta = try std.math.sub(i64, in.money, book.cash);
    if (delta != 0) {
        const line = @import("game/economy/economy.zig").Line{ .category = if (delta > 0) .grants else .construction, .amount = @abs(delta) };
        try book.check(line);
        book.record(line, &s.events, s.time.tick, 0);
    }
    book.prices.fee = in.fee;
    book.prices.fee_day = book.day;
    book.prices.child = in.child;
    book.prices.child_day = book.day;
    book.prices.senior = in.senior;
    book.prices.senior_day = book.day;
    for (in.prices) |change| book.prices.apply(data, change, book.day) catch |err| switch (err) {
        error.NoChange => {},
        else => return err,
    };
    if (in.reserve) return;
    for (in.goals) |id| {
        const goal = std.meta.stringToEnum(@import("game/progression/progress.zig").Goal, id) orelse return error.UnknownGoal;
        s.progress.completed |= @as(u16, 1) << @intCast(@backingInt(goal));
    }
    const market = &s.visits.market;
    market.reputation = in.reputation;
    market.mascot_rep = in.mascot_rep;
    market.known = in.known;
    if (in.mascot.len > 0) market.mascot = @intCast(try find(data.species, in.mascot));
    for (in.opened) |id| {
        if (std.mem.eql(u8, id, "billboard")) continue; // removed, see dropRetired
        const i = try find(data.buildings, id);
        market.opened[i / 64] |= @as(u64, 1) << @intCast(i % 64);
    }
    s.visits.stats.admissions = in.visits;
    s.visits.stats.departures = in.visits;
    s.visits.stats.sequence = in.visits;
    const mood = @import("game/visitors/visitor_mood.zig");
    const fb = &s.visits.feedback;
    if (in.reviews.len > fb.reviews.len) return error.InvalidFeedback;
    for (in.reviews) |review| {
        var parts = review.parts;
        var primary: mood.Thought = .welcome;
        for (review.thoughts) |said| {
            const thought = std.meta.stringToEnum(mood.Thought, said) orelse continue;
            primary = thought;
            parts.reasons |= mood.flag(thought);
        }
        parts.reasons |= mood.flag(primary);
        // The old reviews lack spending, distance and individual age.
        fb.reviews[fb.count] = .{ .rating = review.rating, .taste = review.taste, .age = .adult, .tourist = false, .reach = 0, .met = false, .primary = primary, .parts = parts, .ticket = 0, .spent = 0 };
        fb.count += 1;
        fb.next = fb.count % 100;
    }
    s.visits.stats.recent_count = fb.count;
    s.visits.stats.recent_rating = fb.rating() orelse 0;
    const r = &s.research.?.r;
    if (in.digs.len > r.digs.len or in.projects.len > 2) return error.InvalidResearchJob;
    for (in.digs, 0..) |j, i| r.digs[i] = .{ .index = @intCast(try find(data.dig_sites, j.id)), .left = j.left };
    for (in.projects, 0..) |j, i| r.projects[i] = .{ .index = @intCast(try find(data.tech, j.id)), .left = j.left };
    if (in.study) |j| r.study = .{ .index = @intCast(try find(data.paleo, j.id)), .left = j.left };
    for (in.ready) |id| s.buildings.waiting[try find(data.species, id)] += 1;
    for (in.eggs) |j| {
        if (!(j.left > 0 and j.left <= 30)) return error.InvalidEgg;
        const ticks: u64 = @intFromFloat(@ceil(j.left * @import("integration/clock.zig").HZ));
        incubator: for (s.buildings.rows.items) |*entry| {
            if (entry.definition(data).kind != .hatchery) continue;
            for (&entry.eggs) |*slot| if (slot.* == null) {
                slot.* = .{ .species = @intCast(try find(data.species, j.id)), .target = null, .due = s.time.tick + ticks };
                break :incubator;
            };
        } else return error.InvalidEgg;
    }
    s.buildings.reschedule(s.time.tick);
    r.completed = in.completed;
    r.lab_progress = in.lab_progress;
    for (in.studied) |id| r.studied[try find(data.paleo, id)] = true;
    for (in.unlocked) |id| r.unlocked[try find(data.tech, id)] = true;
    for (in.species) |sp| r.species[try find(data.species, sp.id)] = .{ .genome = sp.genome, .fossils = sp.fossils };
    // Research.load_dict grants pre-program parks the old unlocks.
    if (in.before_tech) @memset(r.unlocked, true);
    if (in.before_studies) {
        for (in.dinos) |d| {
            const index = try find(data.species, d.animal.species);
            r.species[index].genome = @max(r.species[index].genome, data.settings.hatch_genome);
        }
        for (data.paleo, 0..) |study, i| r.studied[i] = if (study.species) |id| r.species[try find(data.species, id)].genome >= data.settings.hatch_genome else true;
    }
    // A park can own a species, or a study, whose prerequisite chain was
    // introduced later. Restore only the missing prerequisites.
    var changed = true;
    while (changed) {
        changed = false;
        for (data.paleo, 0..) |study, i| {
            if (!r.studied[i]) continue;
            for (study.needs) |id| {
                const j = try find(data.paleo, id);
                if (r.studied[j]) continue;
                if (data.paleo[j].species) |name| {
                    const sp = &r.species[try find(data.species, name)];
                    sp.genome = @max(sp.genome, data.settings.hatch_genome);
                }
                r.studied[j] = true;
                changed = true;
            }
        }
    }
}
fn populate(s: *Simulation, in: Input) !void {
    for (in.dinos) |d| {
        errdefer std.log.err("Cannot place {s} at {any}", .{ d.animal.species, d.animal.home });
        try animals.restore(s, d.animal, d.genome, d.name, 0);
    }
    const eco = &s.population.?.herd.ecology;
    for (in.nests) |nest| {
        try eco.nests.append(park.storage.host.allocator, .{
            .id = eco.next_nest,
            .cell = nest.cell,
            .species = @intCast(try find(s.catalog.?.data().species, nest.species)),
            .count = nest.count,
            .days = nest.days,
            .band = nest.band,
            .mother = nest.mother,
            .sire = nest.sire,
            .genes = nest.genes,
        });
        eco.next_nest += 1;
    }
    for (in.stock) |v| {
        const m = &park.world.get().map;
        var radius: i32 = 0;
        search: while (radius <= 12) : (radius += 1) {
            var dz = -radius;
            while (dz <= radius) : (dz += 1) {
                var dx = -radius;
                while (dx <= radius) : (dx += 1) {
                    const x = v.x + dx;
                    const z = v.z + dz;
                    if (!m.inBounds(x, z)) continue;
                    _ = @import("game/wildlife/stock_birth.zig").grown(&s.population.?.herd, if (v.pig) park.spatial.PIG else park.spatial.GOAT, @intCast(x), @intCast(z)) catch |err| switch (err) {
                        error.HatchSiteBlocked => continue,
                        else => return err,
                    };
                    break :search;
                }
            }
        } else return error.StockBlocked;
    }
    try s.population.?.sync(&s.visitors);
    try s.ops.fences.refresh(s);
    try s.visits.exhibits.update(s);
}
// Reading the Godot 0.3 JSON. This is the only copy of these rules: the game's
// Load window and the `importer` command line both convert through `convert`.
const Value = std.json.Value;
const Map = std.json.ObjectMap;
const Array = std.json.Array;

fn require(ok: bool, comptime what: anytype) !void {
    if (!ok) return what;
}
fn object(v: Value) !Map {
    return switch (v) {
        .object => |o| o,
        else => error.InvalidSave,
    };
}
fn items(v: Value) ![]Value {
    return switch (v) {
        .array => |l| l.items,
        else => error.InvalidSave,
    };
}
fn field(o: Map, key: Text) !Value {
    return o.get(key) orelse error.InvalidSave;
}
/// Python's `dict.get(key, default)`: a key present with null stays null.
fn either(o: Map, key: Text, default: Value) Value {
    return o.get(key) orelse default;
}
fn number(v: Value) !f64 {
    return switch (v) {
        .integer => |i| @floatFromInt(i),
        .float => |f| f,
        .number_string => |s| std.fmt.parseFloat(f64, s) catch error.InvalidSave,
        else => error.InvalidSave,
    };
}
fn text(v: Value) !Text {
    return switch (v) {
        .string => |s| s,
        else => error.InvalidSave,
    };
}
fn truthy(v: ?Value) bool {
    return switch (v orelse return false) {
        .null => false,
        .bool => |b| b,
        .integer => |i| i != 0,
        .float => |f| f != 0,
        .number_string, .string => |s| s.len > 0,
        .array => |l| l.items.len > 0,
        .object => |o| o.count() > 0,
    };
}
/// A whole number as an integer and anything else as it is, as Python
/// writes `int` and `float` values into the intermediate document.
fn num(x: f64) Value {
    if (@round(x) == x and @abs(x) < 9e15) return .{ .integer = @intFromFloat(x) };
    return .{ .float = x };
}
/// Python's `round`: halves go to the even neighbor.
fn roundEven(x: f64) f64 {
    const r = @round(x);
    if (@abs(x - @trunc(x)) == 0.5 and @mod(r, 2) != 0) return r - std.math.sign(x);
    return r;
}
fn map(a: std.mem.Allocator, pairs: anytype) !Value {
    var o = Map.empty;
    inline for (@typeInfo(@TypeOf(pairs)).@"struct".field_names) |key| {
        const x = @field(pairs, key);
        try o.put(a, key, switch (@TypeOf(x)) {
            Value => x,
            bool => .{ .bool = x },
            f64, comptime_float => num(x),
            else => switch (@typeInfo(@TypeOf(x))) {
                .int, .comptime_int => .{ .integer = @intCast(x) },
                else => .{ .string = x },
            },
        });
    }
    return .{ .object = o };
}
fn list(a: std.mem.Allocator) Array {
    return Array.init(a);
}

/// The bounded intermediate document for a Godot save (versions 2 to 10).
pub fn normalize(a: std.mem.Allocator, source: Value) !Value {
    const src = try object(source);
    const version = try field(src, "version");
    const n_value = try field(src, "cells");
    try require(version == .integer and 2 <= version.integer and version.integer <= 10, error.UnsupportedSaveVersion);
    try require(n_value == .integer and 16 <= n_value.integer and n_value.integer <= 1024, error.InvalidIslandSize);
    const v = version.integer;
    const n: i64 = n_value.integer;
    const nu: usize = @intCast(n);
    const game = try object(try field(src, "game"));
    const layers = try object(try field(src, "map"));
    const research = try object(try field(src, "research"));
    try require(!truthy(src.get("exercise")) and !truthy(src.get("mission")), error.ScenarioSaveDisabled);
    const day = try number(try field(game, "day"));
    const day_time = try number(try field(game, "day_time"));
    try require(1 <= day and day <= 1000000 and 0 <= day_time and day_time <= 1, error.InvalidSave);
    const money = try field(game, "money");
    try require(@abs(try number(money)) < 1e14, error.InvalidSave);
    // The original stores daylight as a fraction and holds it just below
    // one during the reserve's separate four-minute night.
    const reserve = either(game, "reserve", .{ .bool = false });
    const hz = 15;
    const daylight = 7200;
    const night: f64 = if (truthy(reserve)) 240 * hz else 0;
    const left = try number(either(game, "night_left", .{ .integer = 0 }));
    try require(0 <= left and left <= 240, error.InvalidSave);
    var elapsed = @min(daylight - 1, roundEven(daylight * day_time));
    if (night != 0 and left > 0) elapsed = daylight + @min(night - 1, roundEven((240 - left) * hz));
    const tick = (day - 1) * (daylight + night) + elapsed;
    try require(@round(tick) == tick and tick >= 0, error.InvalidSave);
    var fee = try number(either(game, "entrance_fee", .{ .integer = if (v <= 3) 100 else if (v <= 7) 200 else 300 }));
    if (v <= 3) fee *= 2;
    if (v <= 7) fee = @floor((3 * fee + 1) / 2);
    var prices = list(a);
    if (game.get("prices")) |p| {
        var it = (try object(p)).iterator();
        while (it.next()) |e| try prices.append(try map(a, .{ .key = e.key_ptr.*, .value = (try number(e.value_ptr.*)) * @as(f64, if (v <= 3) 2 else 1) }));
    }
    const seed = either(game, "seed", .{ .integer = -1 });
    const seed_bits: u64 = switch (seed) {
        .integer => |i| @bitCast(i),
        .number_string => |s| std.fmt.parseInt(u64, s, 10) catch return error.InvalidSave,
        else => return error.InvalidSave,
    };
    const events = try object(try field(src, "events"));
    var out = try object(try map(a, .{
        .n = n,
        .seed = Value{ .number_string = try std.fmt.allocPrint(a, "{d}", .{seed_bits}) },
        .tick = tick,
        .reserve = reserve,
        .open = !truthy(game.get("closed")),
        .money = money,
        .fee = fee,
        .prices = Value{ .array = prices },
        .child = either(game, "child_ticket", .{ .float = 0.5 }),
        .senior = either(game, "senior_ticket", .{ .float = 0.75 }),
        .goals = either(events, "completed", .{ .array = list(a) }),
        .completed = either(research, "completed", .{ .integer = 0 }),
        .before_studies = research.get("studied") == null,
        .before_tech = research.get("unlocked") == null,
        .studied = either(research, "studied", .{ .array = list(a) }),
        .unlocked = either(research, "unlocked", .{ .array = list(a) }),
        .lab_progress = either(research, "lab_progress", .{ .integer = 0 }),
        .pad = 0,
    }));
    // Species: the union of genome and fossil records, sorted by name.
    var genomes = Map.empty;
    try genomes.put(a, "edmontosaurus", .{ .integer = 1 });
    if (research.get("genome")) |g| {
        var it = (try object(g)).iterator();
        while (it.next()) |e| try genomes.put(a, e.key_ptr.*, e.value_ptr.*);
    }
    const fossils = try object(either(research, "fossils", .{ .object = Map.empty }));
    var ids: std.ArrayList(Text) = .empty;
    for (genomes.keys()) |k| try ids.append(a, k);
    for (fossils.keys()) |k| if (genomes.get(k) == null) try ids.append(a, k);
    std.mem.sort(Text, ids.items, {}, struct {
        fn less(_: void, x: Text, y: Text) bool {
            return std.mem.order(u8, x, y) == .lt;
        }
    }.less);
    var species = list(a);
    for (ids.items) |k| try species.append(try map(a, .{ .id = k, .genome = genomes.get(k) orelse Value{ .integer = 0 }, .fossils = fossils.get(k) orelse Value{ .integer = 0 } }));
    try out.put(a, "species", .{ .array = species });
    const market = try object(either(src, "marketing", .{ .object = Map.empty }));
    const Jobs = struct {
        fn one(al: std.mem.Allocator, row: Value, key: Text) !Value {
            const o = try object(row);
            return map(al, .{ .id = try field(o, key), .left = try field(o, "left") });
        }
        fn less(_: void, x: Value, y: Value) bool {
            const l = number((object(x) catch return false).get("left") orelse return false) catch return false;
            const r = number((object(y) catch return false).get("left") orelse return false) catch return false;
            return l < r;
        }
    };
    const egg_rows = try a.dupe(Value, try items(either(research, "eggs", .{ .array = list(a) })));
    for (egg_rows) |row| _ = try number(try field(try object(row), "left"));
    std.mem.sort(Value, egg_rows, {}, Jobs.less);
    var eggs = list(a);
    for (egg_rows) |row| try eggs.append(try Jobs.one(a, row, "species"));
    var digs = list(a);
    for (try items(either(research, "expeditions", .{ .array = list(a) }))) |row| try digs.append(try Jobs.one(a, row, "site"));
    var projects = list(a);
    for ([_]Text{ "project", "project2" }) |k| if (truthy(research.get(k))) try projects.append(try Jobs.one(a, research.get(k).?, "id"));
    try out.put(a, "visits", either(game, "visitors_total", .{ .integer = 0 }));
    try out.put(a, "mascot", either(market, "mascot", .{ .string = "" }));
    try out.put(a, "known", either(market, "known", .{ .bool = false }));
    try out.put(a, "reputation", either(market, "reputation", .{ .integer = 50 }));
    try out.put(a, "mascot_rep", either(market, "mascot_rep", .{ .integer = 0 }));
    try out.put(a, "opened", either(market, "opened", .{ .array = list(a) }));
    try out.put(a, "ready", either(research, "ready", .{ .array = list(a) }));
    try out.put(a, "eggs", .{ .array = eggs });
    try out.put(a, "digs", .{ .array = digs });
    try out.put(a, "study", if (truthy(research.get("study"))) try Jobs.one(a, research.get("study").?, "id") else .null);
    try out.put(a, "projects", .{ .array = projects });

    try require(!truthy(layers.get("broken")), error.BrokenFences);
    const keys = [_]Text{ "path", "road", "track", "track_mid", "tree", "bollard", "bridge", "rock", "deck", "litter", "fence_h", "fence_v", "fence_kind_h", "fence_kind_v", "terrain" };
    const decoder = std.base64.standard.Decoder;
    for (keys) |key| {
        const terrain_key = std.mem.eql(u8, key, "terrain");
        const fence = std.mem.startsWith(u8, key, "fence");
        const count = if (terrain_key) (nu + 1) * (nu + 1) else nu * (nu + @intFromBool(fence));
        const floats = terrain_key or for ([_]Text{ "litter", "deck", "fence_h", "fence_v" }) |f| {
            if (std.mem.eql(u8, key, f)) break true;
        } else false;
        const size = count * @as(usize, if (floats) 4 else 1);
        const given = if (terrain_key) try field(src, "terrain") else layers.get(key) orelse Value.null;
        const data: Text = if (given == .null) blk: {
            const required = for ([_]Text{ "path", "tree", "terrain", "fence_h", "fence_v" }) |r| {
                if (std.mem.eql(u8, key, r)) break true;
            } else false;
            if (required) return error.MissingLayer;
            const zeros = try a.alloc(u8, size);
            @memset(zeros, 0);
            const encoded = try a.alloc(u8, std.base64.standard.Encoder.calcSize(size));
            break :blk std.base64.standard.Encoder.encode(encoded, zeros);
        } else try text(given);
        const raw_len = decoder.calcSizeForSlice(data) catch return error.InvalidPlane;
        try require(raw_len == size, error.InvalidPlane);
        const raw = try a.alloc(u8, size);
        decoder.decode(raw, data) catch return error.InvalidPlane;
        if (floats) {
            var i: usize = 0;
            while (i < raw.len) : (i += 4) {
                const f: f32 = @bitCast(std.mem.readInt(u32, raw[i..][0..4], .little));
                try require(-100000 <= f and f <= 100000, error.InvalidPlane);
            }
        } else if (std.mem.eql(u8, key, "rock")) {
            for (raw) |x| try require(x == 0 or (x <= 61 and (x - 1) % 8 < 5), error.InvalidPlane);
        } else {
            const most: u8 = if (std.mem.eql(u8, key, "tree")) 2 else if (std.mem.eql(u8, key, "bridge")) 255 else 1;
            try require(std.mem.max(u8, raw) <= most, error.InvalidPlane);
        }
        const name: Text = if (std.mem.eql(u8, key, "track_mid")) "mid" else if (terrain_key) "heights" else if (std.mem.eql(u8, key, "fence_h")) "hp_h" else if (std.mem.eql(u8, key, "fence_v")) "hp_v" else if (std.mem.startsWith(u8, key, "fence_")) key[6..] else key;
        try out.put(a, name, .{ .string = data });
    }
    var hand: std.ArrayList(i64) = .empty;
    for (try items(either(layers, "gates", .{ .array = list(a) }))) |gate| {
        const g = try items(gate);
        try require(g.len == 3, error.InvalidGate);
        const x = try number(g[0]);
        const z = try number(g[1]);
        const axis = try number(g[2]);
        try require(@round(x) == x and @round(z) == z and 0 <= x and x < @as(f64, @floatFromInt(n)) and 0 <= z and z < @as(f64, @floatFromInt(n)) and (axis == 0 or axis == 1), error.InvalidGate);
        try hand.append(a, @as(i64, @intFromFloat(x)) | @as(i64, @intFromFloat(z)) << 12 | @as(i64, @intFromFloat(axis)) << 24);
    }
    std.mem.sort(i64, hand.items, {}, std.sort.asc(i64));
    var hand_values = list(a);
    for (hand.items) |h| try hand_values.append(.{ .integer = h });
    try out.put(a, "hand", .{ .array = hand_values });

    const buildings = try items(try field(src, "buildings"));
    const dinosaurs = try items(try field(src, "dinosaurs"));
    try require(buildings.len <= 4096 and dinosaurs.len <= 4096, error.TooManyRecords);
    const wildlife = try object(either(src, "wildlife", .{ .object = Map.empty }));
    const ruins = try object(either(wildlife, "outpost", .{ .object = Map.empty }));
    const ruin_sites = try items(either(ruins, "sites", .{ .array = list(a) }));
    var lots = list(a);
    var sites = list(a);
    for (buildings, 1..) |row, lot| {
        const b = try object(row);
        var kind = try text(try field(b, "type"));
        const x = try field(b, "x");
        const z = try field(b, "z");
        // 0.3.1 loads the survival hut as the cabin that replaced it.
        if (std.mem.eql(u8, kind, "camp_hut")) kind = "camp_cabin";
        if ((v <= 4 and std.mem.eql(u8, kind, "entrance")) or (v <= 8 and (std.mem.eql(u8, kind, "maintenance") or std.mem.eql(u8, kind, "ranger_station"))))
            kind = try std.mem.concat(a, u8, &.{ kind, "_small" });
        const wear = @max(0, @min(100, try number(either(b, "customers", .{ .integer = 0 })) - try number(either(b, "at_fix", .{ .integer = 0 }))));
        try lots.append(try map(a, .{ .kind = kind, .x = x, .z = z, .turn = either(b, "rot", .{ .integer = 0 }), .broken = either(b, "broken", .{ .bool = false }), .wear = wear }));
        if (!std.mem.startsWith(u8, kind, "ruin_")) continue;
        // The last record for a place wins, as in a Python dict.
        var site: ?[]Value = null;
        for (ruin_sites) |s| {
            const parts = try items(s);
            try require(parts.len >= 3, error.InvalidOutpost);
            if (std.mem.eql(u8, try text(parts[0]), kind) and try number(parts[1]) == try number(x) and try number(parts[2]) == try number(z)) site = parts;
        }
        const s = site orelse return error.InvalidOutpost;
        try require(s.len >= 8, error.InvalidOutpost);
        const pad = try items(try field(ruins, "pad"));
        try require(pad.len == 2, error.InvalidOutpost);
        try out.put(a, "pad", num(try number(pad[1]) * @as(f64, @floatFromInt(n)) + try number(pad[0])));
        const part_name = try text(s[7]);
        const part: Value = if (part_name.len == 0) .null else .{ .string = try std.mem.replaceOwned(u8, a, part_name, " ", "_") };
        const crate: Value = if (try number(s[4]) >= 0) num(try number(s[5]) * @as(f64, @floatFromInt(n)) + try number(s[4])) else .null;
        try sites.append(try map(a, .{ .lot = lot, .kind = kind[5..], .part = part, .crate = crate }));
    }
    try out.put(a, "lots", .{ .array = lots });
    try out.put(a, "sites", .{ .array = sites });
    const read = try items(either(ruins, "read", .{ .array = list(a) }));
    try out.put(a, "garage_read", .{ .bool = for (read) |r| {
        if (r == .string and std.mem.eql(u8, r.string, "garage_1")) break true;
    } else false });
    var reviews = list(a);
    const feedback = try items(either(game, "feedback", .{ .array = list(a) }));
    for (feedback[feedback.len -| 100..]) |row| {
        if (row != .object or row.object.get("t") == null) continue;
        const r = row.object;
        var parts = Map.empty;
        var it = (try object(either(r, "parts", .{ .object = Map.empty }))).iterator();
        while (it.next()) |e| try parts.put(a, try std.ascii.allocLowerString(a, e.key_ptr.*), e.value_ptr.*);
        try reviews.append(try map(a, .{ .rating = try field(r, "h"), .taste = r.get("t").?, .thoughts = either(r, "thoughts", .{ .array = list(a) }), .parts = Value{ .object = parts } }));
    }
    try out.put(a, "reviews", .{ .array = reviews });

    // Zig assigns consecutive resident numbers. Remap parents after removing carcasses.
    var live: std.ArrayList(Map) = .empty;
    for (dinosaurs) |row| {
        const d = try object(row);
        if (!truthy(d.get("dead"))) try live.append(a, d);
    }
    var numbers: std.AutoHashMapUnmanaged(i64, u32) = .empty;
    for (live.items, 1..) |d, i| {
        const id = try number(try field(d, "number"));
        try require(@round(id) == id and @abs(id) < 9e15, error.InvalidDinosaur);
        const key: i64 = @intFromFloat(id);
        const slot = try numbers.getOrPut(a, key);
        try require(!slot.found_existing, error.DuplicateDinosaur);
        slot.value_ptr.* = @intCast(i);
    }
    const Family = struct {
        fn parent(table: std.AutoHashMapUnmanaged(i64, u32), row: Map, key: Text) u32 {
            const value = row.get(key) orelse return 0;
            const f = number(value) catch return 0;
            if (@round(f) != f or @abs(f) > 9e15) return 0;
            return table.get(@intFromFloat(f)) orelse 0;
        }
        fn put(al: std.mem.Allocator, o: *Map, table: std.AutoHashMapUnmanaged(i64, u32), row: Map) !void {
            try o.put(al, "mother", .{ .integer = parent(table, row, "mother") });
            try o.put(al, "sire", .{ .integer = parent(table, row, "sire") });
            try o.put(al, "band", num(@max(0, try number(either(row, "band", .{ .integer = 0 })))));
        }
    };
    const n2: f64 = @floatFromInt(n * 2);
    var nests = list(a);
    var nest_eggs: f64 = 0;
    for (try items(either(wildlife, "nests", .{ .array = list(a) }))) |row| {
        const nest = try object(row);
        const genes = try items(try field(nest, "genes"));
        const x = try number(try field(nest, "x"));
        const z = try number(try field(nest, "z"));
        try require(0 <= x and x < n2 and 0 <= z and z < n2, error.InvalidNest);
        try require(genes.len >= 6, error.InvalidNest);
        var pair = list(a);
        // A 0.3 clutch could carry genes and sizes the native nest refuses.
        for ([_]usize{ 0, 3 }) |i| try pair.append(try map(a, .{
            .build = std.math.clamp(try number(genes[i]), 0.5, 1.5),
            .pace = std.math.clamp(try number(genes[i + 1]), 0.5, 1.5),
            .life_factor = std.math.clamp(try number(genes[i + 2]), 0.8, 1.2),
        }));
        const count = @min(5, try number(try field(nest, "eggs")));
        if (count < 1) continue;
        nest_eggs += count;
        const days = std.math.clamp(try number(try field(nest, "left")), 0, 2);
        var o = try object(try map(a, .{ .species = try field(nest, "species"), .count = count, .days = days, .cell = @floor(z / 2) * @as(f64, @floatFromInt(n)) + @floor(x / 2), .genes = Value{ .array = pair } }));
        try Family.put(a, &o, numbers, nest);
        try nests.append(.{ .object = o });
    }
    try out.put(a, "nests", .{ .array = nests });
    var dinos = list(a);
    for (live.items) |d| {
        const x = try number(try field(d, "x"));
        const z = try number(try field(d, "z"));
        try require(0 <= x and x < n2 and 0 <= z and z < n2, error.InvalidDinosaur);
        var animal = Map.empty;
        for ([_]Text{ "species", "x", "z", "male", "heading", "age", "hatched", "build", "pace", "hunger", "thirst", "health", "sterile", "sick", "growth" }) |k|
            if (d.get(k)) |value| try animal.put(a, k, value);
        const growth = try number(either(d, "growth", .{ .integer = 1 }));
        const defaults = [_]struct { Text, Value }{
            .{ "heading", .{ .integer = 0 } }, .{ "age", .{ .integer = 0 } },           .{ "hunger", .{ .float = 0.2 } },
            .{ "thirst", .{ .float = 0.2 } },  .{ "male", .{ .bool = false } },         .{ "build", .{ .integer = 1 } },
            .{ "pace", .{ .integer = 1 } },    .{ "hatched", .{ .bool = growth < 1 } },
        };
        for (defaults) |pair| if (animal.get(pair[0]) == null) try animal.put(a, pair[0], pair[1]);
        try Family.put(a, &animal, numbers, d);
        const routine = try object(either(d, "routine", .{ .object = Map.empty }));
        try animal.put(a, "fatigue", either(routine, "fatigue", .{ .integer = 0 }));
        try animal.put(a, "life_factor", either(d, "life_factor", .{ .integer = 1 }));
        var home = either(d, "home", .null);
        const inside = if (home == .null) false else for (try items(home)) |c| {
            const f = try number(c);
            if (!(0 <= f and f < @as(f64, @floatFromInt(n)))) break false;
        } else true;
        if (!inside) {
            var cell = list(a);
            try cell.append(num(@floor(x / 2)));
            try cell.append(num(@floor(z / 2)));
            home = .{ .array = cell };
        }
        try animal.put(a, "home", home);
        for (animal.values()) |value| switch (value) {
            .integer, .float, .number_string => try require(@abs(try number(value)) < 1e6, error.InvalidDinosaur),
            else => {},
        };
        const genome = either(d, "genome", .{ .integer = 1 });
        const g = try number(genome);
        try require(0 <= try number(animal.get("age").?) and 0.5 <= g and g <= 1, error.InvalidDinosaur);
        try dinos.append(try map(a, .{ .name = either(d, "name", .{ .string = "" }), .genome = genome, .animal = Value{ .object = animal } }));
    }
    try out.put(a, "dinos", .{ .array = dinos });
    var stock = list(a);
    const livestock = try object(either(src, "livestock", .{ .object = Map.empty }));
    for (try items(either(livestock, "animals", .{ .array = list(a) }))) |row| {
        const r = try items(row);
        try require(r.len >= 3, error.InvalidLivestock);
        const kind = try text(r[0]);
        const x = try number(r[1]);
        const z = try number(r[2]);
        try require((std.mem.eql(u8, kind, "pig") or std.mem.eql(u8, kind, "goat")) and 0 <= x and x < n2 and 0 <= z and z < n2, error.InvalidLivestock);
        try stock.append(try map(a, .{ .pig = std.mem.eql(u8, kind, "pig"), .x = @floor(x / 2), .z = @floor(z / 2) }));
    }
    try require(@as(f64, @floatFromInt(live.items.len + stock.items.len)) + nest_eggs <= 1500, error.AnimalLimit);
    try out.put(a, "stock", .{ .array = stock });
    return .{ .object = out };
}

/// The display name a Godot save gave itself, or "" when it has none.
pub fn savedName(source: Value) Text {
    const src = object(source) catch return "";
    const head = object(src.get("head") orelse return "") catch return "";
    return text(head.get("name") orelse return "") catch "";
}

/// `name` is the name 0.3 showed for the save, "" if it had none.
pub const Converted = struct { bytes: []u8, name: []u8, summary: @import("saves/slots.zig").Summary };

/// Convert a Godot 0.3 save (its JSON text) into a verified native checkpoint.
/// It builds and checks the park in the native world, so call it only while
/// no park is open (the title screen or the command line). The world is left
/// shut down. The bytes belong to `gpa`.
pub fn convert(gpa: std.mem.Allocator, json: []const u8) !Converted {
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const source = std.json.parseFromSliceLeaky(Value, a, json, .{}) catch return error.InvalidSave;
    const doc = try normalize(a, source);
    const name = try gpa.dupe(u8, savedName(source));
    errdefer gpa.free(name);
    var in = std.json.parseFromValueLeaky(Input, a, doc, .{}) catch |err| {
        std.log.warn("0.3 import: {s}", .{@errorName(err)});
        return error.InvalidSave;
    };
    try dropRetired(a, &in);
    const built = try build(gpa, a, in);
    return .{ .bytes = built.bytes, .name = name, .summary = built.summary };
}

/// Matt removed billboards on 2026-12-21. A 0.3 park's billboards are
/// left out quietly, and the outpost sites keep pointing at their lots.
fn dropRetired(a: std.mem.Allocator, in: *Input) !void {
    var kept: std.ArrayList(layout.Lot) = .empty;
    const ids = try a.alloc(u32, in.lots.len + 1);
    ids[0] = 0;
    for (in.lots, 1..) |lot, id| {
        if (std.mem.eql(u8, lot.kind, "billboard")) {
            ids[id] = 0;
            continue;
        }
        try kept.append(a, lot);
        ids[id] = @intCast(kept.items.len);
    }
    if (kept.items.len == in.lots.len) return;
    for (in.sites) |*site| {
        if (site.lot == 0) continue;
        if (site.lot > in.lots.len or ids[site.lot] == 0) return error.InvalidOutpostLot;
        site.lot = ids[site.lot];
    }
    in.lots = kept.items;
}

const Built = struct { bytes: []u8, summary: @import("saves/slots.zig").Summary };
fn build(gpa: std.mem.Allocator, a: std.mem.Allocator, in: Input) !Built {
    const cat = @import("integration/catalog.zig");
    const original = try cat.Catalog.defaults(a);
    for (in.lots) |lot| if (std.mem.endsWith(u8, lot.kind, "_small")) {
        try grow(a, in, original.data());
        break;
    };
    // Keep the original small footprint. A park carries its own catalog,
    // so only this imported save needs to permit a retired building.
    const doc = try std.json.parseFromSliceLeaky(std.json.Value, a, cat.source, .{});
    // Older parks used 96 cells. Only extend the catalog embedded in this save.
    if (in.n == 96) {
        const sizes = &doc.object.get("settings").?.object.getPtr("map_sizes").?.array;
        if (sizes.items[0].integer > 96) try sizes.insert(0, .{ .integer = 96 });
    }
    // The same for any other retired building, such as the egg sculpture.
    for (doc.object.get("buildings").?.array.items) |*b| {
        const id = b.object.get("id").?.string;
        const hidden = b.object.get("hidden") orelse continue;
        if (hidden != .bool or !hidden.bool) continue;
        // Cabins, lookouts and ruins are placed hidden and stay out of menus.
        const kind = b.object.get("kind") orelse continue;
        if (kind == .string and (std.mem.eql(u8, kind.string, "hut") or std.mem.eql(u8, kind.string, "lookout") or std.mem.eql(u8, kind.string, "ruin"))) continue;
        for (in.lots) |lot| if (std.mem.eql(u8, id, lot.kind)) {
            b.object.getPtr("hidden").?.* = .{ .bool = false };
            break;
        };
    }
    var catalog = try cat.Catalog.parse(a, try std.json.Stringify.valueAlloc(a, doc, .{}));
    defer park.world.shutdown();
    const land = try @import("world/island.zig").createAt(a, &catalog, in.seed, in.n, if (in.reserve) .reserve else .park, in.tick);
    const bytes = blk: {
        var s = try Simulation.init(try Capture.parse(land.bytes), a);
        defer s.deinit();
        try terrain(&s, in);
        // The climate belongs to the generated ground this just replaced.
        s.input.climate = "";
        try progress(&s, in);
        try populate(&s, in);
        break :blk try s.checkpoint(gpa);
    };
    errdefer gpa.free(bytes);
    park.world.shutdown();
    const capture = try Capture.parse(bytes);
    try @import("game/simulation/simulation.zig").loadMap(capture, a);
    var check = try Simulation.init(capture, a);
    defer check.deinit();
    if (check.economy.?.cash != in.money or check.buildings.rows.items.len != in.lots.len or check.population.?.registry.count(.dinosaur) != in.dinos.len) return error.IncompleteImport;
    // Publish the summary for the converted checkpoint itself. The
    // verification step can change the date or close the books.
    const summary = @import("saves/slots.zig").Summary{
        .cells = in.n,
        .guests = 0,
        .animals = @intCast(in.dinos.len),
        .details = .{
            .day = if (in.reserve) @import("game/survival/reserve.zig").day(&check) else check.economy.?.day,
            .cash = in.money,
            .reserve = in.reserve,
        },
    };
    try check.step();
    return .{ .bytes = bytes, .summary = summary };
}

/// 0.3 kept its saves in `saves/` of the "Dinosaur Park" user data folder,
/// the folder 0.5.0's Godot frontend keeps its profile in. Null if absent.
pub fn oldSaves(io: std.Io, path: []const u8) ?std.Io.Dir {
    if (path.len == 0) return null;
    return std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true }) catch null;
}

/// Saves 0.3's own tests wrote (SaveSystem.HIDDEN). 0.3 never listed them.
const test_saves = [_]Text{ "test", "mtest", "extest", "migrated", "entrancetest", "slottest", "autotest", "oldpark" };

/// A save file in 0.3's folder that the Load window can offer.
pub fn offered(file: Text) bool {
    if (!std.mem.endsWith(u8, file, ".json")) return false;
    const stem = file[0 .. file.len - 5];
    for (test_saves) |t| if (std.mem.eql(u8, stem, t)) return false;
    return stem.len > 0;
}

/// `import-park SAVE.json OUT.save` or `import-park SAVE.json PROFILE NAME`.
pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const args = try init.minimal.args.toSlice(a);
    if (args.len != 3 and args.len != 4) return error.InvalidArguments;
    const dir = std.Io.Dir.cwd();
    const input = try dir.readFileAlloc(init.io, args[1], a, .limited(64 * 1024 * 1024));
    const result = try convert(a, input);
    const bytes = result.bytes;
    const slots = @import("saves/slots.zig");
    if (args.len == 4) {
        var profile = try dir.openDir(init.io, args[2], .{ .iterate = true });
        defer profile.close(init.io);
        const store = slots.Store{ .io = init.io, .alloc = a, .dir = profile };
        const row = try store.put(store.newId(), 0, .manual, null, args[3], result.summary, bytes);
        const saved = try store.read(row);
        if (!std.mem.eql(u8, saved, bytes)) return error.IncompleteImport;
    } else try dir.writeFile(init.io, .{ .sub_path = args[2], .data = bytes, .flags = .{ .exclusive = true } });
    const d = result.summary.details.?;
    std.log.info("Imported day {d}, ${d}, {d} dinosaurs. New guest, staff and financial history.", .{ d.day, d.cash, result.summary.animals });
}

test "offline planes require every array at its decoded size before a lot grows" {
    const t = std.testing;
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var catalog = try @import("integration/catalog.zig").Catalog.defaults(a);
    defer catalog.deinit();
    const data = catalog.data();
    var lots = [_]layout.Lot{.{ .kind = "maintenance_small", .x = 3, .z = 3, .turn = 0 }};
    var input = std.mem.zeroInit(Input, .{ .n = 8, .lots = &lots });
    var grid = try Grid.init(a, input.n, data.settings.cell, data.settings.water_level);
    defer grid.deinit();
    const encoder = std.base64.standard.Encoder;
    inline for (imported_layers) |name| {
        const raw = std.mem.sliceAsBytes(@field(grid, name));
        @field(input, name) = encoder.encode(try a.alloc(u8, encoder.calcSize(raw.len)), raw);
    }
    input.rock = input.path;
    const heights = input.heights;
    input.heights = "";
    try t.expectError(error.InvalidPlane, grow(a, input, data));
    input.heights = input.path;
    try t.expectError(error.InvalidPlane, grow(a, input, data));
    input.heights = heights;
    try grow(a, input, data);
    try t.expectEqualStrings("maintenance", lots[0].kind);
    try t.expectEqual(2, lots[0].x);
    try t.expectEqual(2, lots[0].z);
}
