//! Offline bridge. Only import_park.py supplies the bounded intermediate document.
const std = @import("std");
const park = @import("park");
const layout = @import("showcase_layout.zig");
const animals = @import("showcase_animals.zig");
const station = @import("survival_outpost.zig");
const Simulation = @import("simulation.zig").Simulation;
const Capture = @import("format.zig").Capture;
const Text = []const u8;
const Job = struct { id: Text, left: f64 };
const Input = struct {
    visits: u32,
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
    prices: []@import("prices.zig").Set,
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
fn terrain(s: *Simulation, in: Input) !void {
    var draft = try @import("edit.zig").Draft.init(s);
    defer draft.deinit();
    const g = &draft.grid;
    inline for (.{ "path", "road", "track", "mid", "tree", "bollard", "bridge", "deck", "litter", "heights", "hp_h", "hp_v", "kind_h", "kind_v" }) |field| try decode(std.mem.sliceAsBytes(@field(g, field)), @field(in, field));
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
                const door = @import("building_site.zig").front(in.n, lot.definition(s.catalog.?.data()), lot.site);
                if (door < 0) return error.InvalidOutpostCrate;
                site.crate = @intCast(door);
            }
            if (site.kind == .garage) site.story = station.garage_note;
            if (site.kind == .relay) site.story = station.relay_note;
            if (site.kind.searchable() and next < station.garage_note) {
                site.story = next;
                next += 1;
            }
        }
        try @import("survival_truck.zig").install(s);
    }
}
fn progress(s: *Simulation, in: Input) !void {
    const data = s.catalog.?.data();
    const book = &s.economy.?;
    const delta = try std.math.sub(i64, in.money, book.cash);
    if (delta != 0) {
        const line = @import("economy.zig").Line{ .category = if (delta > 0) .grants else .construction, .amount = @abs(delta) };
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
        const goal = std.meta.stringToEnum(@import("progress.zig").Goal, id) orelse return error.UnknownGoal;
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
    const r = &s.research.?.r;
    if (in.digs.len > r.digs.len or in.projects.len > 2) return error.InvalidResearchJob;
    for (in.digs, 0..) |j, i| r.digs[i] = .{ .index = @intCast(try find(data.dig_sites, j.id)), .left = j.left };
    for (in.projects, 0..) |j, i| r.projects[i] = .{ .index = @intCast(try find(data.tech, j.id)), .left = j.left };
    if (in.study) |j| r.study = .{ .index = @intCast(try find(data.paleo, j.id)), .left = j.left };
    for (in.ready) |id| s.buildings.waiting[try find(data.species, id)] += 1;
    for (in.eggs) |j| {
        if (!(j.left > 0 and j.left <= 30)) return error.InvalidEgg;
        const ticks: u64 = @intFromFloat(@ceil(j.left * @import("clock.zig").HZ));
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
}
fn populate(s: *Simulation, in: Input) !void {
    for (in.dinos) |d| {
        errdefer std.log.err("Cannot place {s} at {any}", .{ d.animal.species, d.animal.home });
        try animals.restore(s, d.animal, d.genome, d.name, 0);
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
                    _ = @import("stock_birth.zig").grown(&s.population.?.herd, if (v.pig) park.spatial.PIG else park.spatial.GOAT, @intCast(x), @intCast(z)) catch |err| switch (err) {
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
    const cat = @import("catalog.zig");
    // Keep the original small footprint. A park carries its own catalog,
    // so only this imported save needs to permit a retired building.
    const doc = try std.json.parseFromSliceLeaky(std.json.Value, a, cat.source, .{});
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
    const land = try @import("island.zig").createAt(a, &catalog, in.seed, in.n, if (in.reserve) .reserve else .park, in.tick);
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
    try @import("simulation.zig").loadMap(capture, a);
    var check = try Simulation.init(capture, a);
    defer check.deinit();
    if (check.economy.?.cash != in.money or check.buildings.rows.items.len != in.lots.len or check.population.?.registry.count(.dinosaur) != in.dinos.len) return error.IncompleteImport;
    try check.step();
    if (args.len == 4) {
        const slots = @import("slots.zig");
        var profile = try dir.openDir(init.io, args[2], .{ .iterate = true });
        defer profile.close(init.io);
        const store = slots.Store{ .io = init.io, .alloc = a, .dir = profile };
        const row = try store.put(store.newId(), 0, .manual, null, args[3], .{ .cells = in.n, .guests = 0, .animals = @intCast(in.dinos.len) }, bytes);
        const saved = try store.read(row);
        if (!std.mem.eql(u8, saved, bytes)) return error.IncompleteImport;
        return;
    }
    try dir.writeFile(init.io, .{ .sub_path = args[2], .data = bytes, .flags = .{ .exclusive = true } });
}
