//! What a party can actually see from the path, a ride or a viewing deck.
//! Queries are read-only. Settle the live map and build the animal index
//! once before the visitor phase, after the last release or movement.
const std = @import("std");
const park = @import("park");
const catalog = @import("../../integration/catalog.zig");
const buildings = @import("../buildings/building_records.zig");
const dinos = @import("../dinosaurs/dinos.zig");
const arrivals = @import("visitor_arrivals.zig");
const Taste = arrivals.Taste;
const Vector3 = park.storage.host.Vector3;
const HZ = @import("../../integration/clock.zig").HZ;
const sp = park.spatial;
const Simulation = @import("../simulation/simulation.zig").Simulation;
const exhibits = @import("exhibits.zig");

pub const Sight = struct {
    species: u16, // catalog index
    number: u32, // animal number, independent of slot reuse
    wow: f64,
    distance: f64,
    visibility: f64,
    gain: f64, // undamped excitement per second, including the venue
    duration: u32, // ticks
    reward: f64, // excitement from zero for one full stop
    learner: bool,
};

pub fn has(seen: [4]u64, species: u16) bool {
    return species < 256 and seen[species / 64] & (@as(u64, 1) << @intCast(species % 64)) != 0;
}

/// True only on the first sighting.
pub fn mark(seen: *[4]u64, species: u16) bool {
    if (species >= 256 or has(seen.*, species)) return false;
    seen[species / 64] |= @as(u64, 1) << @intCast(species % 64);
    return true;
}

/// Pass the mask from before this observation, then mark the species.
/// Watching a single species saturates earlier than seeing four or more.
/// Leave any extra excitement from the museum or a tour intact.
pub fn excite(current: f64, seen: [4]u64, sight: Sight, seconds: f64) f64 {
    if (seconds <= 0) return current;
    var after = seen;
    const first = mark(&after, sight.species);
    var count: u16 = 0;
    for (after) |word| count += @popCount(word);
    const cap = 1.2 * (0.55 + 0.15 * @as(f64, @floatFromInt(@min(3, count -| 1))));
    if (current >= cap) return current;
    const start = if (first and sight.learner) @min(cap, current + 0.05) else current;
    return @min(cap, start + sight.gain * seconds * (1.0 - start / cap));
}

const Vantage = struct {
    origin: Vector3,
    range: f64 = 40,
    bonus: f64 = 1,
    seconds: f64 = 6, // mean of a three to nine second path stop
};

pub fn point(x: f64, y: f64, z: f64) Vector3 {
    return .{ .x = @floatCast(x), .y = @floatCast(y), .z = @floatCast(z) };
}

fn vantage(m: *const park.map.Map, data: *const catalog.Data, cell: i32, venue: ?buildings.Entry, world: ?*const Simulation) ?Vantage {
    if (cell < 0 or cell >= m.n * m.n) return null;
    const at = m.cellCenter(@mod(cell, m.n), @divTrunc(cell, m.n));
    const walker: Vantage = .{ .origin = point(at.x, at.y, at.z) };
    const e = venue orelse return walker;
    if (e.kind >= data.buildings.len) return null;
    const b = e.definition(data);
    // A platform enhances its adjoining path. A tour's viewpoint travels
    // with the party. A dome's view terms belong to its ticket entrance.
    const v = switch (b.kind) {
        .viewing => {
            var platform = Vantage{ .origin = walker.origin, .bonus = 2, .seconds = 10 };
            if (world) |s| {
                const center = @import("../buildings/decks.zig").Frame.init(s, e).origin;
                const site: i32 = @intCast(m.index(e.site.x, e.site.z));
                platform.origin = point(center[0], center[1] + (s.deckHeight(site) orelse 0), center[2]);
            }
            return platform;
        },
        .tour => return .{ .origin = walker.origin, .bonus = 2 },
        .tower, .attraction => b.view orelse return null,
        .dome => (data.buildingById("dome_entrance") orelse return null).view orelse return null,
        else => return null,
    };
    const w, const d = e.size(data);
    if (@as(i64, e.site.x) + w > m.n or @as(i64, e.site.z) + d > m.n) return null;
    const x = m.cellSize() * (@as(f64, @floatFromInt(e.site.x)) + 0.5 * @as(f64, @floatFromInt(w)));
    const z = m.cellSize() * (@as(f64, @floatFromInt(e.site.z)) + 0.5 * @as(f64, @floatFromInt(d)));
    const height = if (b.balloon) |ride| ride.altitude else if (world) |s| s.deckHeight(@intCast(m.index(e.site.x, e.site.z))) orelse v.height else v.height;
    return .{ .origin = point(x, m.heightAt(x, z) + height, z), .range = v.range, .bonus = v.bonus, .seconds = v.time };
}

// The rest Y of the head joint in each GLB, before Growth.resize.
// As in Dinosaur.sight_height the guest looks four fifths of the way up.
const heads = std.StaticStringMap(f64).initComptime(.{
    .{ "ankylosaur", 1.5624765 },
    .{ "ceratopsian", 2.2470644 },
    .{ "crocodilian", 1.5707508 },
    .{ "hadrosaur", 2.7215036 },
    .{ "pterosaur", 4.4419405 },
    .{ "raptor", 3.1793426 },
    .{ "sauropod", 9.5153465 },
    .{ "spinosaur", 3.5548766 },
    .{ "stegosaur", 1.8966897 },
    .{ "theropod", 3.5245377 },
    .{ "thescelosaur", 1.8566835 },
    .{ "tyrannosaur", 4.315084 },
});

pub fn headPoint(data: *const catalog.Data, herd: *const dinos.DinoBatch, slot: usize) ?Vector3 {
    const d = herd.kernel.dinoRow(slot);
    const p = &herd.plans[slot];
    const index = arrivals.speciesIndex(data, p.growth) orelse return null;
    const head = heads.get(data.species[index].model) orelse return null;
    var target = point(d.x, d.y, d.z);
    target.y += @floatCast(0.8 * head * p.growth.scale * p.growth.build * (0.4 + 0.6 * d.growth));
    return target;
}

pub fn appearance(herd: *const dinos.DinoBatch, slot: usize) f64 {
    const animal = &herd.plans[slot].wild;
    var factor: f64 = if (exhibits.browsingGiant(herd, slot)) 1.45 else showing(herd.kernel.dinoRow(slot));
    if (animal.comfort < 0.35) factor *= 0.7;
    return factor;
}

// Dinosaur.SHOW, including states recorded in imported DIN1 rows.
fn showing(d: *const park.animals.Dino) f64 {
    const DS = park.animals.DS;
    return switch (@as(u8, @intFromFloat(d.state))) {
        DS.DS_HUNT, DS.DS_AMBUSH => 1.6,
        DS.DS_EAT => if (d.has(sp.CARNIVORE)) 1.5 else 1.25,
        DS.DS_DEFEND, 20 => 1.5, // fishing
        27 => 1.45, // sparring
        DS.DS_SWIM => 1.4,
        DS.DS_PLAY => 1.35,
        22, 29 => 1.25, // wading, wallowing
        DS.DS_RETURN_BANK, DS.DS_GREET, DS.DS_FLEE => 1.2,
        5, 14, 18, 26 => 1.1, // drinking, following, heading to water, yielding
        16 => 1.05, // patrolling
        DS.DS_BASK => 0.9,
        DS.DS_DOZE => 0.6,
        else => 1,
    };
}

/// Pass the working tower, balloon or linked dome itself. A null venue
/// views from the supplied cell. A platform or tour doubles its gain.
/// Prefer a new species, then the strongest view for this party's taste.
pub fn observe(data: *const catalog.Data, herd: *const dinos.DinoBatch, cell: i32, venue: ?buildings.Entry, seen: [4]u64, taste: Taste) ?Sight {
    return bestSight(null, data, herd, cell, venue, seen, taste);
}

pub fn preview(s: *const Simulation, cell: i32, venue: ?buildings.Entry, seen: [4]u64, taste: Taste) ?Sight {
    return bestSight(s, s.catalog.?.data(), &s.population.?.herd, cell, venue, seen, taste);
}

fn bestSight(world: ?*const Simulation, data: *const catalog.Data, herd: *const dinos.DinoBatch, cell: i32, venue: ?buildings.Entry, seen: [4]u64, taste: Taste) ?Sight {
    const m = &park.world.get().map;
    if (m.regions_dirty) return null;
    const v = vantage(m, data, cell, venue, world) orelse return null;
    const diet = dietWeights(taste);
    var eye = v.origin;
    eye.y += 1.6;
    const k = herd.kernel;
    var near = k.index.near(eye.x, eye.z, v.range);
    var best: ?Sight = null;
    var best_new = false;
    var best_gain: f64 = 0;
    while (near.next()) |entry| {
        if (entry.kind() != sp.DINO) continue;
        const id = entry.row();
        if (id >= herd.plans.len or k.d_live[id] == 0) continue;
        const d = k.dinoRow(id);
        if (d.has(sp.DEAD | sp.CARRIED | sp.GONE) or d.number > std.math.maxInt(u32)) continue;
        const pos = point(d.x, d.y, d.z);
        const x = pos.x - v.origin.x;
        const y = pos.y - v.origin.y;
        const z = pos.z - v.origin.z;
        const dist: f64 = @as(f32, @sqrt(x * x + y * y + z * z));
        if (dist >= v.range) continue;
        const p = &herd.plans[id];
        const region = exhibits.regionOf(herd, id);
        if (region < 0) continue;
        if (world) |s| {
            const card = s.visits.exhibits.card(region) orelse continue;
            if (!card.on_display) continue;
        }
        const species = arrivals.speciesIndex(data, p.growth) orelse continue;
        const fresh = !has(seen, species);
        if (best_new and !fresh) continue;
        const s = &data.species[species];
        const wow = arrivals.wow(s, d);
        const show = appearance(herd, id);
        // Even an unobstructed ray must reach the native seen threshold
        // and be able to improve on the current choice.
        const potential = wow * (1 - dist / v.range) * show;
        const weight = if (d.has(sp.CARNIVORE)) diet[0] else diet[1];
        if (potential <= 0.25 or (fresh == best_new and potential * weight < best_gain)) continue;
        const head = heads.get(s.model) orelse continue;
        const height = 0.8 * head * p.growth.scale * p.growth.build * (0.4 + 0.6 * d.growth);
        var view: park.guests.ExhibitView = .{
            .origin = v.origin,
            .eye = eye,
            .range = v.range,
            .seconds = 1,
            .carn = diet[0],
            .herb = diet[1],
            .ignore = 0,
            .hidden_sight = 0.35,
            .kill_sight = 0.5,
            .obscured = 0,
            .clear = 0,
        };
        var watch: park.animals.Watch = .{};
        const code = view.look(m, id, d, &watch, pos, &.{ 0, wow, show, height, 0 });
        if (code & 4 == 0) continue; // ExhibitView.seen
        const number: u32 = @intFromFloat(d.number);
        if (best) |previous| {
            if (fresh == best_new and (view.gain < best_gain or (view.gain == best_gain and number >= previous.number))) continue;
        }
        best_gain = view.gain;
        best_new = fresh;
        best = .{
            .species = species,
            .number = number,
            .wow = wow,
            .distance = dist,
            .visibility = watch.total[1] / watch.total[0],
            .gain = 0.012 * v.bonus * view.gain,
            .duration = @intFromFloat(@ceil(v.seconds * HZ)),
            .reward = 0,
            .learner = taste == .learner,
        };
    }
    if (best) |*result| result.reward = excite(0, seen, result.*, v.seconds);
    return best;
}

const records = @import("visitor_records.zig");
const Party = records.Party;
const Person = records.Person;
const Memory = @import("visitor_feedback.zig").Memory;
const g = park.guests;

/// Choosing a destination uses its expected view. While actually watching,
/// use the gondola, deck, jeep, bus or walker's current position.
fn location(s: *Simulation, p: *const Party, at: i32, lot: u32) ?Vantage {
    const data = s.catalog.?.data();
    const venue = @import("visitor_decisions.zig").vantage(s, lot);
    const row = p.members[0].row(&s.visitors);
    if (lot != 0 and p.goal.service == .view and !@import("../buildings/decks.zig").watching(s, p)) return null;
    var v = vantage(&park.world.get().map, data, at, venue, s) orelse return null;
    if (venue) |b| {
        const def = b.definition(data);
        if (def.balloon != null) {
            const pos = @import("attractions.zig").balloonPosition(s, lot) orelse return null;
            v.origin = point(pos[0], pos[1], pos[2]);
            return v;
        }
        if (def.kind != .tour) return v;
    }
    v.origin = point(row[g.SX], row[g.SY], row[g.SZ]);
    if (row[g.STATE] == g.S_RIDE) v.bonus = 2;
    return v;
}

fn ceiling(observed: u16, n: *const Memory) f64 {
    const extra: f64 = @floatFromInt(@min(3, observed -| 1));
    return 1.2 * (0.55 + 0.15 * extra) * (if (n.upset) @as(f64, 0.8) else 1);
}

fn reward(observed: u16, person: *Person, n: *const Memory, gain: f64) void {
    // Visitor.AGE_TRAITS scales both steady viewing and show highlights.
    const thrill: f64 = switch (person.age) {
        .child => 1.25,
        .adult => 1,
        .senior => 0.9,
    };
    person.mood.excitement = @max(person.mood.excitement, @min(ceiling(observed, n), person.mood.excitement + gain * thrill));
}

fn moment(observed: u16, person: *Person, n: *Memory, serial: u32, kind: exhibits.Show, tick: u64) void {
    if (n.recent(serial, tick)) return;
    n.remember(serial, tick);
    const i = @backingInt(kind);
    const base = [_]f64{ 0.14, 0.09, 0.08, 0.08 };
    const interest: [4]f64 = switch (person.taste) {
        .thrill => .{ 1.6, 1, 0.8, 0.7 },
        .nature => .{ 0.6, 1.3, 1.5, 1.3 },
        .family => .{ 0.6, 1.2, 1.2, 1.6 },
        .learner => @splat(1.1),
    };
    const bit = @as(u8, 1) << @intCast(i);
    const repeat: f64 = if (n.shows & bit != 0) 0.35 else 1;
    n.shows |= bit;
    reward(observed, person, n, base[i] * interest[i] * repeat);
}

fn memberBit(index: usize) u8 {
    return @as(u8, 1) << @intCast(index);
}

const Viewers = struct {
    v: Vantage,
    members: u8,
    cell: i32,
};

/// A deck or ride supplies one common vantage. Walkers on different
/// path tiles can be on opposite sides of a corner or a row of trees.
/// Reuse the ray when companions still occupy the same tile.
fn observers(s: *Simulation, p: *Party, at: i32, lot: u32, out: *[records.max_party]Viewers) []const Viewers {
    const v = location(s, p, at, lot) orelse return &.{};
    if (lot != 0 or p.members[0].row(&s.visitors)[g.STATE] == g.S_RIDE) {
        out[0] = .{ .v = v, .members = memberBit(p.size) - 1, .cell = at };
        return out[0..1];
    }
    const map = &park.world.get().map;
    var len: usize = 0;
    for (p.people(), 0..) |person, index| {
        const row = person.row(&s.visitors);
        if (g.int(row[g.FLAGS]) & (g.HIDDEN | g.DEAD) != 0) continue;
        const cell = map.cellOf(row[g.SX], row[g.SZ]);
        if (!map.inBounds(cell.x, cell.z)) continue;
        const id: i32 = @intCast(map.index(cell.x, cell.z));
        for (out[0..len]) |*group| {
            if (group.cell != id) continue;
            group.members |= memberBit(index);
            break;
        } else {
            out[len] = .{ .v = v, .members = memberBit(index), .cell = id };
            out[len].v.origin = point(row[g.SX], row[g.SY], row[g.SZ]);
            len += 1;
        }
    }
    return out[0..len];
}

pub fn watchParty(s: *Simulation, p: *Party, at: i32, lot: u32, elapsed: u8) !void {
    var groups: [records.max_party]Viewers = undefined;
    for (observers(s, p, at, lot, &groups)) |group| try watchFrom(s, p, group, elapsed);
}

fn watchFrom(s: *Simulation, p: *Party, group: Viewers, elapsed: u8) !void {
    const seconds: f64 = @floatFromInt(elapsed);
    const v = group.v;
    const map = &park.world.get().map;
    const herd = &s.population.?.herd;
    const data = s.catalog.?.data();
    const size: f64 = @floatFromInt(@popCount(group.members));
    var eye = v.origin;
    eye.y += 1.6;
    var view = park.guests.ExhibitView{
        .origin = v.origin,
        .eye = eye,
        .range = v.range,
        .seconds = seconds * size,
        .carn = 1,
        .herb = 1,
        .ignore = 0,
        .hidden_sight = 0.35,
        .kill_sight = 0.5,
        .obscured = 0,
        .clear = 0,
    };
    var meat: f64 = 0;
    var near = herd.kernel.index.near(eye.x, eye.z, v.range);
    while (near.next()) |entry| {
        if (entry.kind() != sp.DINO) continue;
        const id = entry.row();
        if (id >= herd.slots or herd.kernel.d_live[id] == 0) continue;
        const d = herd.kernel.dinoRow(id);
        const c = s.visits.exhibits.card(exhibits.regionOf(herd, id)) orelse continue;
        if (!c.on_display or d.number > std.math.maxInt(u32)) continue;
        const serial: u32 = @intFromFloat(d.number);
        const plan = &herd.plans[id];
        const species = arrivals.speciesIndex(data, plan.growth) orelse continue;
        const def = &data.species[species];
        const head = heads.get(def.model) orelse continue;
        const height = 0.8 * head * plan.growth.scale * plan.growth.build * (0.4 + 0.6 * d.growth);
        const show = exhibits.spectacle(herd, id);
        var flags: u32 = if (plan.wild.comfort < 0.35) 8 else 0;
        if (show) |what| flags |= (@as(u32, @backingInt(what)) + 1) << 4;
        const args = [5]f64{ 0, arrivals.wow(def, d), appearance(herd, id), height, @floatFromInt(flags) };
        var scratch = park.animals.Watch{};
        const observation = s.visits.exhibits.watch(id, serial) orelse &scratch;
        const before = view.gain;
        const code = view.look(map, id, d, observation, point(d.x, d.y, d.z), &args);
        if (d.has(sp.CARNIVORE)) meat += view.gain - before;
        if (code == 0) continue;
        const known = p.hasSeen(species);
        const first = if (code & 4 != 0) try s.visits.glances.credit(s.allocator, p, species, elapsed, group.members) else 0;
        if (!known and first != 0) {
            s.visits.stats.views += 1;
            s.events.emit(.{ .kind = .sighting, .tick = s.time.tick, .subject = p.leader(), .value = serial, .detail = def.id });
        }
        for (p.people(), 0..) |*person, index| {
            if (group.members & memberBit(index) == 0) continue;
            const observed = s.visits.glances.count(p, index);
            const n = s.visits.feedback.note(person.handle.index);
            if (code & 1 != 0) n.record(.dead_dino);
            if (code & 2 != 0) n.record(.sick_dino);
            if (code & 8 != 0) n.record(.unhappy_dino);
            if (first & memberBit(index) != 0 and person.taste == .learner) reward(observed, person, n, 0.05);
            if (code & 0x70 != 0) moment(observed, person, n, serial, show.?, s.time.tick);
        }
    }
    for (p.people(), 0..) |*person, index| {
        if (group.members & memberBit(index) == 0) continue;
        const observed = s.visits.glances.count(p, index);
        const n = s.visits.feedback.note(person.handle.index);
        n.obscured += view.obscured / size;
        n.clear += view.clear / size;
        const prefs = dietWeights(person.taste);
        const gain = prefs[0] * meat + prefs[1] * (view.gain - meat);
        const room = @max(0, 1 - person.mood.excitement / ceiling(observed, n));
        reward(observed, person, n, 0.012 * gain * v.bonus * seconds * room);
    }
}

/// A kill is an instant, unlike a hunt. The guests have already moved and
/// the wildlife phase has published this tick's kill positions.
pub fn witness(s: *Simulation) void {
    if (s.visits.parties.items.len == 0) return;
    const herd = &s.population.?.herd;
    const map = &park.world.get().map;
    for (herd.kernel.d_live, 0..) |live, id| {
        if (live == 0) continue;
        const w = &herd.plans[id].wild;
        if (w.killed_tick != s.time.tick or w.killed_tick == 0 or !exhibits.onDisplay(s, id)) continue;
        const d = herd.kernel.dinoRow(id);
        const target = point(w.kill_x, map.heightAt(w.kill_x, w.kill_z) + 1, w.kill_z);
        for (s.visits.parties.items) |*p| {
            if (p.phase == .assisted or p.exiting()) continue;
            const post = (p.phase == .serving or p.phase == .riding) and (p.goal.service == .view or p.goal.service == .tour);
            var groups: [records.max_party]Viewers = undefined;
            const at = @import("visitor_people.zig").cell(s, p);
            for (observers(s, p, at, if (post) p.goal.lot else 0, &groups)) |group| {
                const v = group.v;
                const dx = target.x - v.origin.x;
                const dy = target.y - v.origin.y;
                const dz = target.z - v.origin.z;
                if (dx * dx + dy * dy + dz * dz > v.range * v.range) continue;
                var eye = v.origin;
                eye.y += 1.6;
                if (map.sight(eye, target) < 0.5) continue;
                for (p.people(), 0..) |*person, index| {
                    if (group.members & memberBit(index) == 0) continue;
                    const observed = s.visits.glances.count(p, index);
                    const n = s.visits.feedback.note(person.handle.index);
                    switch (person.taste) {
                        .thrill => {
                            n.saw_kill = true;
                            reward(observed, person, n, 0.2);
                        },
                        .nature, .family => {
                            n.upset = true;
                            person.mood.excitement = @max(0, person.mood.excitement - 0.25);
                        },
                        .learner => moment(observed, person, n, @intFromFloat(d.number), .hunt, s.time.tick),
                    }
                }
            }
        }
    }
}

fn dietWeights(taste: Taste) [2]f64 {
    return switch (taste) {
        .nature => .{ 0.85, 1.25 },
        .thrill => .{ 1.35, 0.85 },
        .family => .{ 0.95, 1.05 },
        .learner => .{ 1, 1 },
    };
}

const t = std.testing;
const hatch = @import("../dinosaurs/hatch.zig");
const Population = @import("../simulation/population.zig").Population;
const side = 64;
const path = 38 * side + 30;
const none: [4]u64 = @splat(0);

fn exhibit(data: *const catalog.Data) !Population {
    var grid = try @import("../../world/world_grid.zig").Grid.init(t.allocator, side, 2, 0);
    defer grid.deinit();
    @memset(grid.heights, 2);
    // A rise between the tower and the fence blocks the low path view.
    grid.heights[38 * (side + 1) + 27] = 6;
    for (32..52) |i| {
        for ([_]usize{ 32, 52 }) |edge| {
            grid.hp_h[edge * side + i] = 100;
            grid.hp_v[i * (side + 1) + edge] = 100;
        }
    }
    for (0..32) |i| grid.path[38 * side + i] = 1;
    const bytes = try grid.bake(t.allocator, &park.world.get().map);
    defer t.allocator.free(bytes);
    var p = try Population.empty(t.allocator);
    errdefer p.deinit();
    _ = try hatch.spawn(&p, data, .{ .species = "edmontosaurus", .x = 38, .z = 38 });
    p.herd.kernel.buildIndex();
    return p;
}

fn venueAt(data: *const catalog.Data, id: []const u8, x: u16, z: u16) !buildings.Entry {
    return .{ .id = 1, .kind = try buildings.typeIndex(data, id), .site = .{ .x = x, .z = z }, .started = 0, .ready = 0 };
}

test "a view from a path, ride or platform needs range and a line of sight" {
    defer park.world.shutdown();
    var book = try catalog.Catalog.defaults(t.allocator);
    defer book.deinit();
    const data = book.data();
    var p = try exhibit(data);
    defer p.deinit();
    const m = &park.world.get().map;
    try t.expect(observe(data, &p.herd, -1, null, none, .nature) == null);
    try t.expect(observe(data, &p.herd, path - 12, null, none, .nature) == null);
    const clear = observe(data, &p.herd, path, null, none, .nature).?;
    try t.expectEqual(16, clear.distance);
    try t.expectEqual(1, clear.visibility);
    try t.expectEqual(6 * HZ, clear.duration);
    try t.expectEqual(1, clear.number);
    try t.expectEqualStrings("edmontosaurus", data.species[clear.species].id);
    const stop = observe(data, &p.herd, path, try venueAt(data, "viewing_platform", 30, 37), none, .nature).?;
    const tour = observe(data, &p.herd, path, try venueAt(data, "tour_station", 2, 2), none, .nature).?;
    try t.expectEqual(2 * clear.gain, stop.gain);
    try t.expectEqual(2 * clear.gain, tour.gain);
    try t.expectEqual(10 * HZ, stop.duration);
    try t.expect(stop.reward > clear.reward);

    _ = m.setCell(path + 2, 0, 0, park.map.TREE, 0, false);
    m.settle();
    const dim = observe(data, &p.herd, path, null, none, .nature).?;
    try t.expectApproxEqAbs(park.map.SIGHT_TREE, dim.visibility, 1e-8);
    try t.expect(dim.gain < clear.gain);
    for (3..8) |i| _ = m.setCell(path + @as(i64, @intCast(i)), 0, 0, park.map.TREE, 0, false);
    m.settle();
    try t.expect(observe(data, &p.herd, path, null, none, .nature) == null);
}

test "tower, balloon and underground tunnel view from their own site" {
    defer park.world.shutdown();
    var book = try catalog.Catalog.defaults(t.allocator);
    defer book.deinit();
    const data = book.data();
    var p = try exhibit(data);
    defer p.deinit();
    const gate = path - 30;
    try t.expect(observe(data, &p.herd, gate, null, none, .learner) == null);
    // A walker 28 m away cannot see over the rise, even within range.
    try t.expect(observe(data, &p.herd, path - 6, null, none, .learner) == null);
    try t.expect(observe(data, &p.herd, path - 2, null, none, .learner) != null);
    const tower = observe(data, &p.herd, gate, try venueAt(data, "viewing_tower", 17, 37), none, .learner).?;
    try t.expect(tower.distance > 40 and tower.distance < 42);
    try t.expectEqual(15 * HZ, tower.duration);
    const dome = observe(data, &p.herd, gate, try venueAt(data, "viewing_dome", 34, 37), none, .learner).?;
    try t.expect(dome.distance > 6 and dome.distance < 7);
    try t.expectEqual(20 * HZ, dome.duration);
    try t.expect(dome.gain > tower.gain);
    try t.expect(observe(data, &p.herd, path, try venueAt(data, "dome_entrance", 30, 37), none, .learner) == null);
    const flight = observe(data, &p.herd, gate, try venueAt(data, "balloon_field", 8, 36), none, .learner).?;
    try t.expect(flight.distance > 60 and flight.distance < 65);
    try t.expectEqual(60 * HZ, flight.duration);
}

test "taste chooses between familiar animals, but a new species takes priority" {
    defer park.world.shutdown();
    var book = try catalog.Catalog.defaults(t.allocator);
    defer book.deinit();
    const data = book.data();
    var p = try exhibit(data);
    defer p.deinit();
    _ = try hatch.spawn(&p, data, .{ .species = "deinonychus", .x = 42, .z = 38 });
    p.herd.kernel.buildIndex();
    const herb = observe(data, &p.herd, path, null, none, .nature).?;
    const carn = observe(data, &p.herd, path, null, none, .thrill).?;
    try t.expectEqualStrings("edmontosaurus", data.species[herb.species].id);
    try t.expectEqualStrings("deinonychus", data.species[carn.species].id);
    var seen = none;
    try t.expect(mark(&seen, herb.species));
    try t.expectEqual(carn.number, observe(data, &p.herd, path, null, seen, .nature).?.number);
    try t.expect(mark(&seen, carn.species));
    try t.expectEqual(herb.number, observe(data, &p.herd, path, null, seen, .nature).?.number);
    const d = p.herd.kernel.dinoRow(1);
    d.state = park.animals.DS.DS_HUNT;
    try t.expectApproxEqAbs(carn.gain * 1.6, observe(data, &p.herd, path, null, seen, .thrill).?.gain, 1e-8);
}

test "only live exhibited animals with a recognized model can be watched" {
    defer park.world.shutdown();
    var book = try catalog.Catalog.defaults(t.allocator);
    defer book.deinit();
    const data = book.data();
    for (data.species) |s| try t.expect(heads.get(s.model) != null);
    var p = try exhibit(data);
    defer p.deinit();
    const d = p.herd.kernel.dinoRow(0);
    const flags = d.flags;
    for ([_]u32{ sp.CARRIED, sp.DEAD, sp.GONE }) |skip| {
        d.flags = @floatFromInt(skip);
        try t.expect(observe(data, &p.herd, path, null, none, .nature) == null);
    }
    d.flags = flags;
    const growth = &p.herd.plans[0].growth;
    const original = growth.*;
    growth.body[1] = 0;
    try t.expect(observe(data, &p.herd, path, null, none, .nature) == null);
    growth.* = original;
    try t.expect(observe(data, &p.herd, path, null, none, .nature) != null);
    const m = &park.world.get().map;
    _ = m.setCell(38 * side + 38, park.map.WATER, 0, 0, 0, false);
    m.settle();
    p.herd.plans[0].home = -1;
    try t.expect(observe(data, &p.herd, path, null, none, .nature) == null);
    p.herd.plans[0].home = 38 * side + 37;
    try t.expect(observe(data, &p.herd, path, null, none, .nature) != null);
    try t.expect(m.setEdge(1, 38 * (side + 1) + 32, park.map.FENCE_NONE));
    m.settle();
    try t.expect(observe(data, &p.herd, path, null, none, .nature) == null);
}

test "species memory spans all four words and raises the excitement ceiling" {
    var seen = none;
    const sight: Sight = .{ .species = 255, .number = 7, .wow = 1, .visibility = 1, .distance = 0, .duration = 6 * HZ, .gain = 0.012, .reward = 0, .learner = true };
    const first = excite(0, seen, sight, 1);
    try t.expectApproxEqAbs(0.66, excite(0, seen, sight, 120), 1e-8);
    try t.expect(mark(&seen, 255));
    try t.expect(first > excite(0, seen, sight, 1));
    try t.expectEqual(1.1, excite(1.1, seen, sight, 1));
    for ([_]u16{ 0, 63, 64, 127, 128, 191, 192, 254 }) |i| {
        try t.expect(!has(seen, i));
        try t.expect(mark(&seen, i));
        try t.expect(has(seen, i));
        try t.expect(!mark(&seen, i));
    }
    try t.expect(!mark(&seen, 256));
    try t.expectApproxEqAbs(1.2, excite(0, seen, sight, 120), 1e-8);
}

test "show excitement reflects age, taste and the ninety second memory of each animal" {
    var p = Party{ .id = 1, .kind = .family, .size = 3, .tourist = false, .joined = 0, .through = 100 * HZ, .entrance = 0, .purse = 100, .budget = 100 };
    for (p.people(), [_]arrivals.Age{ .child, .adult, .senior }, [_]f64{ 1.25, 1, 0.9 }) |*m, age, factor| {
        m.age = age;
        m.taste = .family;
        var note = Memory{};
        const first = 0.08 * 1.6 * factor;
        moment(p.observed(), m, &note, 1, .newborn, 1);
        try t.expectApproxEqAbs(first, m.mood.excitement, 1e-12);
        moment(p.observed(), m, &note, 1, .newborn, 90 * HZ);
        try t.expectApproxEqAbs(first, m.mood.excitement, 1e-12);
        moment(p.observed(), m, &note, 1, .newborn, 90 * HZ + 1);
        try t.expectApproxEqAbs(first * 1.35, m.mood.excitement, 1e-12);
    }
}
