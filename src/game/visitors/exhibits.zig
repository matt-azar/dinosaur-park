//! The display card comes from animals in one fenced region. Actual looks
//! replace a path estimate after three weighted seconds. Keep the eased
//! mark and the last measurements through a checkpoint between samples.
const std = @import("std");
const park = @import("park");
const m = park.map;
const sp = park.spatial;
const dinos = @import("../dinosaurs/dinos.zig");
const codec = @import("visitor_codec.zig");
const viewing = @import("visitor_viewing.zig");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Fps = @import("../../integration/clock.zig").HZ;
const days = @import("../economy/economy.zig").dayTicks;
const Allocator = std.mem.Allocator;
const Vector3 = park.storage.host.Vector3;

pub const Score = enum { welfare, visibility, showing, access };
const weights = [_]f64{ 0.3, 0.35, 0.15, 0.2 };
const front_reach = 14;
const any_sight = 0.05;
const observed = 3;

/// Short public label shared by fence inspection and adviser cards.
/// Collect species during the caller's existing survey of the residents.
pub const Name = struct {
    names: [2]?u16 = @splat(null),
    mixed: bool = false,

    pub fn include(self: *Name, species: u16) void {
        if (self.names[0] == species or self.names[1] == species) return;
        if (self.names[0] == null) self.names[0] = species else if (self.names[1] == null) self.names[1] = species else self.mixed = true;
    }

    pub fn text(self: Name, s: *const Simulation, buf: []u8) []const u8 {
        const fallback = "Dinosaur exhibit";
        if (self.mixed) return "Mixed exhibit";
        const first = self.names[0] orelse return fallback;
        const species = s.catalog.?.data().species;
        if (self.names[1]) |second| return std.fmt.bufPrint(buf, "{s} and {s} exhibit", .{ species[first].name, species[second].name }) catch fallback;
        return std.fmt.bufPrint(buf, "{s} exhibit", .{species[first].name}) catch fallback;
    }
};

pub const Card = struct {
    region: i32,
    residents: u16 = 0,
    welfare: f64 = 0,
    visibility: f64 = 0,
    showing: f64 = 0.5,
    access: f64 = 0,
    mark: f64 = 0,
    front: u32 = 0,
    ride_front: f64 = 0,
    viewing: u16 = 0,
    watched: bool = false,
    on_display: bool = false,

    /// Guest draw of the exhibit's animals: half at mark 0, 0.84 at 7,
    /// about the same as before at 8.5 and half again at 10. The curve
    /// steepens near the top, so the last improvements to a good exhibit
    /// pay most (economy tuning, 2026-12-21; 0.3.1 used 0.7 to 1.25).
    pub fn draw(self: *const Card) f64 {
        if (!self.on_display) return 0;
        const share = std.math.clamp(self.mark / 10, 0, 1);
        return 0.5 + share * share * share;
    }

    pub fn weakest(self: *const Card) Score {
        var worst: Score = .welfare;
        var lost: f64 = -1;
        inline for (std.enums.values(Score), weights) |score, weight| {
            const penalty = (1 - @field(self, @tagName(score))) * weight;
            if (penalty > lost) {
                lost = penalty;
                worst = score;
            }
        }
        return worst;
    }

    pub fn cause(self: *const Card) []const u8 {
        if (!self.on_display) return "Holding pen for now. Guests have no view of the animals from their paths or rides. The animals draw no guests while out of sight but still need food, water and company.";
        if (self.mark >= 9.99) return "The animals are thriving and visitors get a good view.";
        return switch (self.weakest()) {
            .welfare => "Check how much space, cover, water and company the animals have.",
            .visibility => if (self.front == 0 and self.viewing == 0) "Run a path past the animals." else "Keep cover at the back of the exhibit or add a viewing tower.",
            .showing => "Place food and water where guests can watch the animals.",
            .access => "Add a path along the fence or a viewing platform.",
        };
    }

    fn validate(self: *const Card, cells: i64, previous: i32) !void {
        if (self.region <= previous or self.region >= cells or self.residents == 0 or self.residents > dinos.max_slots or
            self.mark < 0 or self.mark > 10 or self.front > cells or self.ride_front < 0 or self.ride_front > @as(f64, @floatFromInt(cells))) return error.InvalidExhibit;
        inline for (std.enums.values(Score)) |score| {
            const v = @field(self, @tagName(score));
            if (v < 0 or v > 1) return error.InvalidExhibit;
        }
    }
};

pub const Show = enum(u8) { hunt, swim, giant, newborn };

/// Region of the animal, including its home bank in water and the
/// enclosure a pterosaur flies home to.
pub fn regionOf(herd: *const dinos.DinoBatch, slot: usize) i32 {
    const map = &park.world.get().map;
    const d = herd.kernel.dinoRow(slot);
    if (d.has(sp.CARRIED | sp.GONE)) return -1;
    const c = map.cellOf(d.x, d.z);
    const plan = &herd.plans[slot];
    const home = plan.home;
    const region = if (map.isWater(c.x, c.z) or plan.wild.airborne or plan.wild.foray >= 0)
        (if (home >= 0 and home < map.n * map.n) map.region[@intCast(home)] else -1)
    else
        map.regionAt(c.x, c.z);
    return if (map.isExhibit(region)) @intCast(region) else -1;
}

pub fn onDisplay(s: *const Simulation, slot: usize) bool {
    const herd = &s.population.?.herd;
    if (slot >= herd.slots or herd.kernel.d_live[slot] == 0) return false;
    const d = herd.kernel.dinoRow(slot);
    if (d.has(sp.DEAD | sp.CARRIED | sp.GONE)) return false;
    const card = s.visits.exhibits.card(regionOf(herd, slot)) orelse return false;
    return card.on_display;
}

pub fn browsingGiant(herd: *const dinos.DinoBatch, slot: usize) bool {
    const animal = &herd.plans[slot].wild;
    if (animal.food != .tree or animal.food_cell < 0 or herd.kernel.dinoRow(slot).state != park.animals.DS.DS_EAT) return false;
    const map = &park.world.get().map;
    return map.treeAt(@rem(animal.food_cell, map.n), @divTrunc(animal.food_cell, map.n)) == park.map.TREE_GIANT;
}

pub fn spectacle(herd: *const dinos.DinoBatch, slot: usize) ?Show {
    const d = herd.kernel.dinoRow(slot);
    if (d.has(sp.DEAD | sp.CARRIED | sp.GONE)) return null;
    const plan = &herd.plans[slot];
    const ds = park.animals.DS;
    if (plan.wild.air.carry != 0) return .hunt;
    switch (@as(u8, @intFromFloat(d.state))) {
        ds.DS_HUNT, ds.DS_AMBUSH => return .hunt,
        ds.DS_EAT => {
            if (d.has(sp.CARNIVORE)) return .hunt;
            if (browsingGiant(herd, slot)) return .giant;
        },
        ds.DS_SWIM, 20 => return .swim,
        ds.DS_SLEEP, ds.DS_DOZE => return null,
        else => {},
    }
    return if (d.age < 2 and d.growth < 1) .newborn else null;
}

const Target = struct {
    slot: u16,
    region: i32,
    point: Vector3,
    ground: f64,
    x: i64,
    z: i64,

    fn earlier(_: void, a: Target, b: Target) bool {
        return if (a.region == b.region) a.slot < b.slot else a.region < b.region;
    }
};

fn number(n: anytype) f64 {
    return @floatFromInt(n);
}

fn inFront(s: *const Simulation, targets: []const Target, result: *Card) void {
    const map = &park.world.get().map;
    const data = s.catalog.?.data();
    const step = map.cellSize();
    const reach = front_reach * step;
    const radius: i64 = @intFromFloat(@ceil(40 / step));
    var x0 = map.n;
    var z0 = map.n;
    var x1: i64 = -1;
    var z1: i64 = -1;
    for (targets) |t| {
        x0 = @min(x0, t.x);
        x1 = @max(x1, t.x);
        z0 = @min(z0, t.z);
        z1 = @max(z1, t.z);
    }
    var tours = false;
    for (s.buildings.rows.items) |b| {
        if (b.ready > s.time.tick or b.broken) continue;
        const def = b.definition(data);
        if (def.kind == .tour) tours = true;
        if ((def.view == null and def.kind != .viewing) or def.kind == .attraction) continue;
        const w, const h = b.size(data);
        const x = step * (number(b.site.x) + 0.5 * number(w));
        const z = step * (number(b.site.z) + 0.5 * number(h));
        for (targets) |t| {
            if (@abs(x - t.point.x) < reach and @abs(z - t.point.z) < reach) {
                result.viewing += 1;
                break;
            }
        }
    }
    result.on_display = result.viewing > 0;
    const buses = s.network.lines.len != 0;
    var visible: f64 = 0;
    var paths: usize = 0;
    // Only search the wider ring if none of the near paths can see in.
    for ([_]i64{ front_reach, radius }, 0..) |padding, pass| {
        const far = pass == 1;
        if (far and (result.on_display or radius <= front_reach)) break;
        var z = @max(0, z0 - padding);
        rows: while (z <= @min(map.n - 1, z1 + padding)) : (z += 1) {
            var x = @max(0, x0 - padding);
            while (x <= @min(map.n - 1, x1 + padding)) : (x += 1) {
                const flags = map.flags[map.index(x, z)];
                const ride: f64 = if (flags & m.PATH != 0) 0 else if (buses and flags & m.ROAD != 0) 0.25 else if (tours and flags & m.TRACK_MID != 0) 0.6 else continue;
                const wx = step * (number(x) + 0.5);
                const wz = step * (number(z) + 0.5);
                var eye: Vector3 = undefined;
                var best: f64 = -1;
                // _seen_from_afar checks the whole expanded rectangle.
                // A path inside the herd's bounds may be 30 m from the
                // nearest animal, beyond the close scan around each one.
                const floor = if (far) map.groundY(wx, wz) else 0;
                for (targets) |t| {
                    const dx = wx - t.point.x;
                    const dz = wz - t.point.z;
                    if (far) {
                        if (@abs(dx) <= reach and @abs(dz) <= reach) continue;
                        const dy = t.ground - floor;
                        if (dx * dx + dy * dy + dz * dz > 40 * 40) continue;
                    } else if (@abs(dx) > reach or @abs(dz) > reach) continue;
                    if (best < 0) eye = viewing.point(wx, (if (far) floor else map.groundY(wx, wz)) + 1.6, wz);
                    best = @max(best, map.sight(eye, t.point));
                    if (best >= 0.99) break;
                }
                if (best < 0) continue;
                if (best >= any_sight) result.on_display = true;
                if (far) {
                    if (result.on_display) break :rows;
                    continue;
                }
                if (ride > 0) {
                    result.ride_front += ride * best;
                } else {
                    paths += 1;
                    visible += best;
                    result.front += @intFromBool(best >= 0.5);
                }
            }
        }
    }
    result.access = @min(1, (number(result.front) + result.ride_front + number(result.viewing) * 8) / 40);
    if (!result.watched and paths > 0) result.visibility = visible / number(paths);
}

/// Watch data is owned by the animal's permanent number, never by the
/// reusable row index. The native kernel remembers up to eight places
/// where guests had trouble seeing the animal.
pub const Observation = struct {
    number: u32 = 0,
    region: i32 = -1,
    show: ?Show = null,
    watch: park.animals.Watch = .{},

    pub fn seenShare(self: *const Observation) ?f64 {
        const total = self.watch.total;
        return if (total[0] < observed) null else total[1] / total[0];
    }

    fn write(self: *const Observation, w: *std.Io.Writer) !void {
        try codec.put(w, self.number);
        try codec.put(w, self.region);
        try codec.put(w, self.show);
        try codec.put(w, self.watch.total);
        try codec.put(w, @as(u8, @intCast(self.watch.used)));
        for (self.watch.cells[0..self.watch.used]) |cell| {
            try codec.put(w, @as(i32, @intCast(cell.x)));
            try codec.put(w, @as(i32, @intCast(cell.z)));
        }
    }

    fn read(r: *std.Io.Reader, map: *const m.Map) !Observation {
        var row = Observation{
            .number = try codec.take(u32, r),
            .region = try codec.take(i32, r),
            .show = try codec.take(?Show, r),
        };
        if (row.region < -1 or row.region >= map.n * map.n or (row.region < 0 and row.show != null)) return error.InvalidExhibit;
        row.watch.total = try codec.take([3]f64, r);
        const t = row.watch.total;
        if (t[0] < 0 or t[0] > 1e12 or t[1] < 0 or t[1] > t[0] or t[2] < 0 or t[2] > 2 * t[1]) return error.InvalidExhibitWatch;
        row.watch.used = try codec.take(u8, r);
        if (row.watch.used > row.watch.cells.len) return error.InvalidExhibitWatch;
        for (row.watch.cells[0..row.watch.used]) |*cell| {
            cell.* = .{ .x = try codec.take(i32, r), .z = try codec.take(i32, r) };
            if (!map.inBounds(cell.x, cell.z)) return error.InvalidExhibitWatch;
        }
        return row;
    }
};

pub const State = struct {
    cards: std.ArrayList(Card) = .empty,
    rows: std.ArrayList(Observation) = .empty,
    shows: std.ArrayList(u16) = .empty,
    measured_at: u64 = 0,
    revision: u64 = 0,
    // Scratch space for the next measurement.
    targets: std.ArrayList(Target) = .empty,
    staged: std.ArrayList(Card) = .empty,

    pub fn deinit(self: *State, a: Allocator) void {
        self.rows.deinit(a);
        self.cards.deinit(a);
        self.shows.deinit(a);
        self.targets.deinit(a);
        self.staged.deinit(a);
        self.* = .{};
    }

    pub fn card(self: *const State, region: i32) ?*const Card {
        var start: usize = 0;
        var end = self.cards.items.len;
        while (start < end) {
            const mid = (start + end) / 2;
            const c = &self.cards.items[mid];
            if (c.region == region) return c;
            if (c.region < region) start = mid + 1 else end = mid;
        }
        return null;
    }

    pub fn animal(self: *const State, slot: usize) ?*const Card {
        if (slot >= self.rows.items.len) return null;
        return self.card(self.rows.items[slot].region);
    }

    pub fn watch(self: *State, slot: usize, serial: u32) ?*park.animals.Watch {
        if (slot >= self.rows.items.len) return null;
        const row = &self.rows.items[slot];
        return if (row.number == serial) &row.watch else null;
    }

    fn measure(self: *const State, s: *const Simulation, targets: []const Target) Card {
        var c = Card{ .region = targets[0].region, .residents = @intCast(targets.len) };
        var total: [3]f64 = @splat(0);
        for (targets) |t| {
            c.welfare += s.population.?.herd.plans[t.slot].wild.comfort;
            // A paused release may reuse a sold animal's slot.
            if (t.slot >= self.rows.items.len or s.population.?.herd.kernel.dinoRow(t.slot).number != number(self.rows.items[t.slot].number)) continue;
            for (&total, self.rows.items[t.slot].watch.total) |*dst, src| dst.* += src;
        }
        c.welfare = @min(1, c.welfare / number(c.residents));
        c.watched = total[0] >= observed;
        if (c.watched) {
            c.visibility = std.math.clamp(total[1] / total[0], 0, 1);
            c.showing = if (total[1] > 0.05) std.math.clamp((total[2] / total[1] - 0.65) / 0.55, 0, 1) else 0;
        }
        inFront(s, targets, &c);
        var rating: f64 = 0;
        inline for (std.enums.values(Score), weights) |score, weight| rating += @field(c, @tagName(score)) * weight;
        c.mark = @min(10, 10 * rating);
        if (self.card(c.region)) |last| c.mark = last.mark + 0.35 * (c.mark - last.mark);
        return c;
    }

    /// Build a separate set of cards using the last published marks as
    /// the smoothing baseline. A read between ticks can see a new release,
    /// demolition or fence split before the next sample is published.
    fn project(self: *const State, s: *const Simulation, work: *std.ArrayList(Target), out: *std.ArrayList(Card), preview: bool) !void {
        const a = s.allocator;
        const map = &park.world.get().map;
        const data = s.catalog.?.data();
        const herd = &s.population.?.herd;
        map.settle();
        work.clearRetainingCapacity();
        try work.ensureTotalCapacity(a, herd.slots);
        for (0..herd.slots) |i| {
            if (herd.kernel.d_live[i] == 0) continue;
            const d = herd.kernel.dinoRow(i);
            if (d.has(sp.DEAD) or d.number > std.math.maxInt(u32)) continue;
            const region = if (preview) regionOf(herd, i) else self.rows.items[i].region;
            if (region < 0) continue;
            const cell = map.cellOf(d.x, d.z);
            const head = viewing.headPoint(data, herd, i) orelse continue;
            work.appendAssumeCapacity(.{ .slot = @intCast(i), .region = region, .point = head, .ground = d.y, .x = cell.x, .z = cell.z });
        }
        const targets = work.items;
        std.mem.sortUnstable(Target, targets, {}, Target.earlier);
        out.clearRetainingCapacity();
        var start: usize = 0;
        while (start < targets.len) {
            var end = start + 1;
            while (end < targets.len and targets[start].region == targets[end].region) end += 1;
            try out.append(a, self.measure(s, targets[start..end]));
            start = end;
        }
    }

    fn refresh(self: *State, s: *Simulation) !void {
        try self.project(s, &self.targets, &self.staged, false);
        std.mem.swap(std.ArrayList(Card), &self.staged, &self.cards);
        self.measured_at = s.time.tick;
        self.revision = s.input.graph_version;
    }

    /// A second is the cadence of ParkSim.list_shows. Re-evaluate access
    /// promptly on changing the map or moving an animal between regions.
    pub fn update(self: *State, s: *Simulation) !void {
        const herd = &s.population.?.herd;
        if (s.isReserve() or (herd.slots == 0 and self.rows.items.len == 0)) return;
        const now = s.time.tick;
        const second = now % Fps == 0;
        var stale = self.rows.items.len != herd.slots or self.revision != s.input.graph_version;
        if (!second and !stale) return;
        const a = s.allocator;
        const data = s.catalog.?.data();
        const original = self.rows.items.len;
        try self.rows.resize(a, herd.slots);
        if (original < herd.slots) @memset(self.rows.items[original..], .{});
        park.world.get().map.settle();
        const fade = @exp2(-2 * number(Fps) / number(days(data)));
        for (self.rows.items, 0..) |*row, i| {
            const d = herd.kernel.dinoRow(i);
            if (herd.kernel.d_live[i] == 0 or d.has(sp.DEAD) or d.number > std.math.maxInt(u32)) {
                if (row.region >= 0) stale = true;
                row.* = .{};
                continue;
            }
            const serial: u32 = @intFromFloat(d.number);
            const region = regionOf(herd, i);
            if (row.number != serial or row.region != region) stale = true;
            if (row.number != serial) row.* = .{ .number = serial };
            row.region = region;
            if (second) for (&row.watch.total) |*value| {
                value.* *= fade;
            };
        }
        if (stale or now - self.measured_at >= 4 * Fps) try self.refresh(s);
        self.shows.clearRetainingCapacity();
        for (self.rows.items, 0..) |*row, i| {
            row.show = null;
            const c = self.card(row.region) orelse continue;
            if (c.on_display) {
                row.show = spectacle(herd, i);
                if (row.show != null) try self.shows.append(a, @intCast(i));
            }
        }
    }

    pub fn write(self: *const State, w: *std.Io.Writer) !void {
        if (self.rows.items.len == 0) return;
        try w.writeAll("EXH1");
        try codec.put(w, self.measured_at);
        try codec.put(w, self.revision);
        try codec.put(w, @as(u16, @intCast(self.rows.items.len)));
        for (self.rows.items) |*row| try row.write(w);
        try codec.put(w, @as(u16, @intCast(self.cards.items.len)));
        for (self.cards.items) |c| try codec.put(w, c);
    }

    pub fn read(self: *State, a: Allocator, r: *std.Io.Reader, now: u64, revision: u64) !void {
        if (r.bufferedLen() < 4 or !std.mem.eql(u8, try r.peek(4), "EXH1")) return;
        r.toss(4);
        const map = &park.world.get().map;
        self.measured_at = try codec.take(u64, r);
        self.revision = try codec.take(u64, r);
        if (self.measured_at > now or self.revision > revision) return error.InvalidExhibit;
        const n = try codec.take(u16, r);
        if (n == 0 or n > dinos.max_slots) return error.InvalidExhibit;
        try self.rows.resize(a, n);
        for (self.rows.items, 0..) |*row, i| {
            row.* = try Observation.read(r, map);
            if (row.show != null) try self.shows.append(a, @intCast(i));
        }
        const count = try codec.take(u16, r);
        if (count > n) return error.InvalidExhibit;
        try self.cards.resize(a, count);
        var previous: i32 = -1;
        for (self.cards.items) |*c| {
            c.* = try codec.take(Card, r);
            try c.validate(map.n * map.n, previous);
            previous = c.region;
        }
        for (self.shows.items) |slot| {
            const c = self.animal(slot) orelse return error.InvalidExhibit;
            if (!c.on_display) return error.InvalidExhibit;
        }
    }

    pub fn inspect(self: *const State, out: *std.Io.Writer) !void {
        for (self.cards.items) |*c| {
            try out.print("EXHIBIT region={d} animals={d} on_display={} mark={d:.2} welfare={d:.3} visibility={d:.3} show={d:.3} access={d:.3} watched={} paths={d} rides={d:.2} buildings={d} draw={d:.3} weakest={s} advice=\"{s}\"\n", .{
                c.region, c.residents, c.on_display, c.mark, c.welfare, c.visibility, c.showing, c.access, c.watched, c.front, c.ride_front, c.viewing, c.draw(), @tagName(c.weakest()), c.cause(),
            });
        }
        for (self.rows.items, 0..) |*row, i| {
            const c = self.animal(i) orelse continue;
            try out.print("DISPLAY number={d} region={d} visible={} show={s} looked={d:.3} seen={d:.3}\n", .{
                row.number, row.region, c.on_display, if (row.show) |show| @tagName(show) else "none", row.watch.total[0], row.seenShare() orelse -1,
            });
        }
    }
};

/// A forecast or inspector can run while paused. Borrow valid published
/// cards and otherwise measure once into a private view. Only State.update
/// may publish scores, decay observations or change the list of shows.
pub const Preview = struct {
    saved: *const State,
    local: ?State = null,
    allocator: Allocator,

    fn stale(s: *const Simulation, old: *const State) bool {
        if (s.isReserve() or s.population == null) return false;
        const herd = &s.population.?.herd;
        if (herd.slots == 0 and old.rows.items.len == 0) return false;
        if (old.revision != s.input.graph_version or old.rows.items.len != herd.slots or s.time.tick -| old.measured_at >= 4 * Fps) return true;
        for (old.rows.items, 0..) |row, i| {
            const d = herd.kernel.dinoRow(i);
            if (herd.kernel.d_live[i] == 0 or d.has(sp.DEAD) or d.number > std.math.maxInt(u32)) {
                if (row.region >= 0) return true;
            } else if (d.number != number(row.number) or regionOf(herd, i) != row.region) return true;
        }
        return false;
    }

    pub fn read(s: *const Simulation) Preview {
        const saved = &s.visits.exhibits;
        var result = Preview{ .saved = saved, .allocator = s.allocator };
        if (!stale(s, saved)) return result;
        var local = State{};
        saved.project(s, &local.targets, &local.cards, true) catch {
            local.deinit(s.allocator);
            return result;
        };
        result.local = local;
        return result;
    }

    pub fn table(self: *const Preview) *const State {
        return if (self.local) |*local| local else self.saved;
    }

    pub fn deinit(self: *Preview) void {
        if (self.local) |*local| local.deinit(self.allocator);
    }
};

pub fn previewAnimal(s: *const Simulation, slot: usize) ?Card {
    const herd = &s.population.?.herd;
    if (slot >= herd.slots or herd.kernel.d_live[slot] == 0 or herd.kernel.dinoRow(slot).has(sp.DEAD)) return null;
    var preview = Preview.read(s);
    defer preview.deinit();
    const c = preview.table().card(regionOf(herd, slot)) orelse return null;
    return c.*;
}
