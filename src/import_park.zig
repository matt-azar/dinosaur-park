//! Offline bridge. Only import_park.py supplies the bounded intermediate document.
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
    inline for (imported_layers) |field| try decode(std.mem.sliceAsBytes(@field(g, field)), @field(in, field));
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

fn terrain(s: *Simulation, in: Input) !void {
    var draft = try @import("world/edit.zig").Draft.init(s);
    defer draft.deinit();
    const g = &draft.grid;
    try planes(g, in);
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
        for (review.thoughts) |text| {
            const thought = std.meta.stringToEnum(mood.Thought, text) orelse continue;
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
        // A pre-study park can own a species whose prerequisite chain
        // was introduced later. Restore only the missing prerequisites.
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
pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const args = try init.minimal.args.toSlice(a);
    if (args.len != 3 and args.len != 4) return error.InvalidArguments;
    const dir = std.Io.Dir.cwd();
    const input = try dir.readFileAlloc(init.io, args[1], a, .limited(64 * 1024 * 1024));
    const in = try std.json.parseFromSliceLeaky(Input, a, input, .{});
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
    for (doc.object.get("buildings").?.array.items) |*b| {
        const id = b.object.get("id").?.string;
        if (!std.mem.endsWith(u8, id, "_small")) continue;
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
        try progress(&s, in);
        try populate(&s, in);
        break :blk try s.checkpoint(a);
    };
    park.world.shutdown();
    const capture = try Capture.parse(bytes);
    try @import("game/simulation/simulation.zig").loadMap(capture, a);
    var check = try Simulation.init(capture, a);
    defer check.deinit();
    if (check.economy.?.cash != in.money or check.buildings.rows.items.len != in.lots.len or check.population.?.registry.count(.dinosaur) != in.dinos.len) return error.IncompleteImport;
    // Publish the summary for the converted checkpoint itself. The
    // verification step can change the date or close the books.
    const slots = @import("saves/slots.zig");
    const summary = slots.Summary{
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
    if (args.len == 4) {
        var profile = try dir.openDir(init.io, args[2], .{ .iterate = true });
        defer profile.close(init.io);
        const store = slots.Store{ .io = init.io, .alloc = a, .dir = profile };
        const row = try store.put(store.newId(), 0, .manual, null, args[3], summary, bytes);
        const saved = try store.read(row);
        if (!std.mem.eql(u8, saved, bytes)) return error.IncompleteImport;
        return;
    }
    try dir.writeFile(init.io, .{ .sub_path = args[2], .data = bytes, .flags = .{ .exclusive = true } });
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
