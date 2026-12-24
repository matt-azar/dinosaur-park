//! Choose a route using distances on this tick's walkable graph. An
//! interruption remembers a service as well as its venue. A restaurant
//! might be the destination for lunch or only for the restrooms.
const std = @import("std");
const park = @import("park");
const g = park.guests;
const Simulation = @import("../simulation/simulation.zig").Simulation;
const records = @import("visitor_records.zig");
const people = @import("visitor_people.zig");
const viewing = @import("visitor_viewing.zig");
const Party = records.Party;
const Plan = records.Plan;
const Entry = @import("../buildings/building_records.zig").Entry;
const Service = @import("../../integration/catalog.zig").Service;
const shows = @import("visitor_shows.zig");
const HZ = @import("../../integration/clock.zig").HZ;

pub fn vantage(s: *const Simulation, lot: u32) ?Entry {
    const e = s.buildings.get(lot) orelse return null;
    if (e.definition(s.catalog.?.data()).kind == .dome_entrance) return s.buildings.get(e.pair);
    return e;
}

pub fn sight(s: *const Simulation, p: *const Party, at: i32, lot: u32) ?viewing.Sight {
    return viewing.preview(s, at, vantage(s, lot), p.seen, p.members[0].taste);
}

pub fn prepare(s: *Simulation) !void {
    const v = &s.visits;
    const m = &park.world.get().map;
    const data = s.catalog.?.data();
    try v.graph.ensure(s.allocator, m, s.input.graph_version);
    if (v.revision != s.input.graph_version or v.reachable.items.len == 0) {
        v.reachable.clearRetainingCapacity();
        for (m.reach, 0..) |reach, i| {
            if (reach != 0 and v.graph.accepts(@intCast(i), .guest)) try v.reachable.append(s.allocator, @intCast(i));
        }
        v.revision = s.input.graph_version;
    }
    try v.loads.resize(s.allocator, s.buildings.rows.items.len);
    for (v.loads.items, s.buildings.rows.items) |*load, e| {
        load.* = .{};
        const b = e.definition(data);
        if (b.serves == null and b.also.len == 0 and b.kind != .viewing and b.kind != .shelter) continue;
        if (e.broken or s.ops.repairing(e.id)) continue;
        if (b.kind == .tour and s.ops.station(e.id) == null) continue;
        if (b.kind == .dome_entrance and (s.buildings.get(e.pair) orelse continue).ready > s.time.tick) continue;
        load.door = @import("../buildings/construction.zig").door(e, data, s.time.tick);
        if (load.door < 0 and e.ready <= s.time.tick) {
            const door = @import("../buildings/building_site.zig").access(m, b, e.site);
            if (s.network.access(door)) load.door = door;
        }
    }
    try v.outings.prepare(s);
    if (s.ops.reserved_rooms.len == v.loads.items.len) {
        for (v.loads.items, s.ops.reserved_rooms) |*load, reserved| load.rooms = reserved;
    }
    // Equal-time joins are resolved in party ID order, independent of the
    // native slots reused since the last guest departure.
    for (v.parties.items, 0..) |*p, i| {
        if (p.lodging != 0) v.loads.items[s.buildings.index(p.lodging).?].rooms += p.rooms();
        const at = s.buildings.index(p.goal.lot) orelse continue;
        const load = &v.loads.items[at];
        switch (p.phase) {
            .queuing => {
                load.waiting += p.size;
                // Balloon._board leaves a party short of the current fare
                // in line, and offers the basket to the next paying group.
                if (p.goal.service == .view) {
                    const entry = s.buildings.rows.items[at];
                    if (entry.definition(data).balloon != null and
                        @as(u64, s.economy.?.prices.price(data, entry.kind)) * p.size > p.purse) continue;
                }
                if (load.first == null or p.queued < v.parties.items[load.first.?].queued) load.first = i;
            },
            .serving, .riding => {
                load.busy += p.size;
                load.parties += 1;
            },
            else => {},
        }
    }
}

pub fn distanceTo(s: *Simulation, at: i32) ?u32 {
    const graph = &s.visits.graph;
    const direct = graph.distance(at);
    if (direct) |steps| if (steps < 60 or s.network.lines.len == 0) return steps;
    if (s.network.lines.len == 0 or !s.network.reachable(graph, graph.origin, at)) return direct;
    const trip = s.network.plan(graph, at, 1.4) orelse return direct;
    const steps: u32 = @intFromFloat(@min(1e8, trip.cost * 1.4 / park.world.get().map.cellSize()));
    return @min(direct orelse steps, steps);
}

pub fn refresh(s: *Simulation, plan: Plan) ?Plan {
    var r = plan;
    if (plan.lot != 0) {
        const i = s.buildings.index(plan.lot) orelse return null;
        r.cell = s.visits.loads.items[i].door;
    }
    return if (r.cell >= 0 and distanceTo(s, r.cell) != null) r else null;
}

pub fn gate(s: *Simulation, p: *const Party) ?Plan {
    const graph = &s.visits.graph;
    graph.search(people.cell(s, p), .guest);
    var best: ?Plan = null;
    var steps: u32 = std.math.maxInt(u32);
    for (park.world.get().map.gate) |door| {
        const n = distanceTo(s, door) orelse continue;
        if (n < steps or (n == steps and door == p.entrance)) {
            steps = n;
            best = .{ .cell = door };
        }
    }
    return best;
}

const Needs = struct {
    hunger: f64 = 0,
    thirst: f64 = 0,
    bladder: f64 = 0,
    tired: f64 = 0,
    child: bool = false,
    fn collect(s: *Simulation, p: *Party) Needs {
        var n = Needs{};
        for (p.people()) |m| {
            const r = m.row(&s.visitors);
            n.hunger = @max(n.hunger, r[g.HUNGER]);
            n.thirst = @max(n.thirst, r[g.THIRST]);
            n.bladder = @max(n.bladder, r[g.BLADDER]);
            n.tired = @max(n.tired, 1 - r[g.ENERGY]);
            n.child = n.child or m.age == .child;
        }
        s.visits.passing.trim(p, s.time.tick, .{ n.hunger, n.thirst, n.bladder });
        return n;
    }

    /// `pull` is how well the price draws: guests go for cheap food and
    /// drinks earlier, so they eat more often.
    fn need(self: Needs, service: Service, passing: bool, pull: f64) f64 {
        return switch (service) {
            .bladder => if (self.bladder > 0.62) 5 + self.bladder else 0,
            .hunger => if (self.hunger * pull > 0.65) 3 + self.hunger else 0,
            .thirst => if (self.thirst * pull > 0.62) 4 + self.thirst else 0,
            .meal => @max(self.need(.hunger, passing, pull), self.need(.thirst, passing, pull)) + @as(f64, if (self.hunger > 0.5 and self.thirst > 0.5 and (self.hunger > 0.65 or self.thirst > 0.62)) 0.5 else 0),
            .rest => if (self.tired > @as(f64, if (passing) 0.75 else 0.7)) 2 + self.tired else 0,
            else => 0,
        };
    }
};

fn covers(plan: Service, stop: Service) bool {
    if (plan == stop) return true;
    return switch (plan) {
        .meal => stop == .hunger or stop == .thirst or stop == .rest,
        .room => stop == .rest,
        .hunger, .thirst => stop == .meal,
        else => false,
    };
}

fn attraction(s: *Simulation, p: *Party, n: Needs, plan: Plan, i: usize) f64 {
    const leader = p.members[0];
    const m = leader.mood;
    const b = s.buildings.rows.items[i].definition(s.catalog.?.data());
    switch (plan.service) {
        .view => {
            const seen = sight(s, p, plan.cell, plan.lot) orelse return 0;
            const novelty: f64 = if (!p.hasSeen(seen.species)) 4.0 else if (b.price == 0) 0.55 else 0;
            if (novelty == 0 or (p.last_lot == plan.lot and m.excitement >= 0.4)) return 0;
            return novelty + 2 * seen.reward + @as(f64, if (leader.taste == .nature) 0.6 else 0);
        },
        .tour => return if (!m.used(.tour)) (if (leader.taste == .thrill) @as(f64, 6) else 3.5) else 0,
        .museum => return if (!m.used(.museum)) (if (leader.taste == .learner) @as(f64, 5.5) else 2.2) else 0,
        .play => {
            const which = b.play orelse return 0;
            const tried = s.visits.feedback.note(p.leader().index).play;
            if (!n.child or tried & (@as(u8, 1) << @backingInt(which)) != 0) return 0;
            return if (leader.taste == .family) 5 else 2.5;
        },
        .souvenir => return if (!leader.bought_souvenir and m.excitement > 0.3) (1.4 + m.excitement) * (1 + 0.6 * s.visits.market.mascotPull()) else 0,
        .room => {
            if (p.lodging == plan.lot) return if (n.tired > 0.68) 7 else 0;
            // Parties weigh a room over the last 240 seconds of their day
            // (0.3.1: 160), so more happy guests find the hotel before
            // leaving (economy tuning, 2026-12-21).
            if (p.lodging != 0 or s.visits.loads.items[i].rooms >= b.rooms or leader.rating <= 0.52 or
                p.through -| s.time.tick > 240 * HZ or m.used(.room)) return 0;
            return if (s.visits.feedback.note(p.leader().index).tourist(p)) 4 else 2;
        },
        else => return 0,
    }
}

fn impulse(p: *const Party, n: Needs, service: Service) f64 {
    const m = p.members[0];
    return switch (service) {
        .hunger => if (n.hunger >= 0.15) 0.05 + 0.3 * n.hunger else 0,
        .thirst => if (n.thirst >= 0.15) 0.05 + 0.3 * n.thirst else 0,
        .meal => if (n.hunger >= 0.25) 0.03 + 0.2 * n.hunger else 0,
        .souvenir => if (!m.bought_souvenir and m.mood.excitement >= 0.3) 0.06 + 0.15 * @min(1, m.mood.excitement) else 0,
        else => 0,
    };
}

// Roll once for the party, so a second shop changes the choice of
// destination without generating a second urge to go shopping.
const Interest = struct {
    // For paid outings, the price pull that would tempt this party today.
    souvenir: f64,
    play: bool,
    tour: f64,
    museum: f64,
    view: f64,

    fn roll(s: *const Simulation, p: *const Party, rng: *park.rng.Rng) Interest {
        const family = shows.lean(p, .family);
        const thrill = shows.lean(p, .thrill);
        const learner = shows.lean(p, .learner);
        const nature = shows.lean(p, .nature);
        const m = p.members[0].mood;
        const museum: f64 = if (m.excitement < 0.6) 0.45 else 0.2;
        const cap = 1.2 * (0.55 + 0.15 * @as(f64, @floatFromInt(@min(3, s.visits.glances.count(p, 0) -| 1))));
        return .{
            .souvenir = if (m.excitement > 0.45) rng.float() / (0.5 * (1 + 0.6 * s.visits.market.mascotPull()) * (1 + 0.4 * family)) else std.math.inf(f64),
            .play = rng.float() < 0.5 + 0.2 * family,
            .museum = rng.float() / (museum * (1 + 0.8 * learner - 0.3 * thrill)),
            .tour = rng.float() / (0.35 + 0.1 * thrill + 0.1 * learner),
            .view = if (!m.used(.view) and m.excitement < 0.8 * cap) rng.float() / (0.35 + 0.15 * thrill + 0.05 * nature) else std.math.inf(f64),
        };
    }

    fn allows(self: Interest, service: Service, pull: f64) bool {
        return switch (service) {
            .tour => self.tour < pull,
            .play => self.play,
            .museum => self.museum < pull,
            .souvenir => self.souvenir < pull,
            .view => self.view < pull,
            else => true,
        };
    }
};

/// Passing shops may interrupt a walk. Purely optional stops leave a
/// reserve for every member. Pressing needs take precedence over leisure.
fn venue(s: *Simulation, p: *Party, passing: bool, needs_only: bool) ?Plan {
    const now = s.time.tick;
    const n = Needs.collect(s, p);
    const data = s.catalog.?.data();
    var rng = park.world.get().random(p.id, 0x63686f696365 + @as(u64, p.choice));
    const intent = Interest.roll(s, p, &rng);
    var best: ?Plan = null;
    var score: f64 = -std.math.inf(f64);
    for (s.buildings.rows.items, s.visits.loads.items, 0..) |e, load, i| {
        if (load.door < 0 or (e.id == p.last_lot and p.avoid_until > now) or (passing and e.id == p.goal.lot)) continue;
        const distance: f64 = @floatFromInt(distanceTo(s, load.door) orelse continue);
        const b = e.definition(data);
        // The Grand Garden offers rest without a primary counter.
        const main: ?Service = b.serves orelse if (b.kind == .viewing) .view else null;
        for (0..b.also.len + 1) |k| {
            const service = if (k == 0) main orelse continue else b.also[k - 1];
            if (passing and covers(p.goal.service, service)) continue;
            const plan: Plan = .{ .lot = e.id, .cell = load.door, .service = service };
            const offer = Offer.at(s, e.kind, service);
            // Someone the price put off doesn't go back until they would pay.
            // A room is only considered once.
            const home = service == .room and p.lodging == e.id;
            if (!home and p.members[0].mood.balked(service) and (service == .room or !offer.accepted(s, p, e.kind, service))) continue;
            const pull = offer.pulls();
            var weight = n.need(service, passing, pull) * 10;
            if (weight == 0) {
                if (needs_only) continue;
                if (!intent.allows(service, pull)) continue;
                weight = attraction(s, p, n, plan, i) * pull;
            }
            if (weight <= 0) continue;
            const delay: f64 = @floatFromInt(load.waiting + load.busy);
            // A need means the closest working service. Crowds and
            // remaining time weigh on outings, never on urgent relief.
            const metres = distance * park.world.get().map.cellSize();
            const total = if (weight >= 20)
                10000 + 1000 * weight - metres + 80 * (pull - 1)
            else
                weight * rng.range(0.94, 1.06) - metres * shows.distanceCost(s, p) - s.visits.outings.cost(plan.cell) - 0.08 * delay;
            if (total <= score) continue;
            score = total;
            best = plan;
        }
    }
    return best;
}

const passing_history = @import("visitor_passing.zig");
const prices = @import("../economy/prices.zig");

/// The posted price of one service here and what guests think it is worth.
const Offer = struct {
    price: u32 = 0,
    fair: u32 = 0,
    browse: bool = false, // looking costs nothing

    fn at(s: *const Simulation, kind: u16, service: Service) Offer {
        const data = s.catalog.?.data();
        const book = &s.economy.?.prices;
        const b = &data.buildings[kind];
        if (service != .souvenir and b.serves == service) return .{ .price = book.price(data, kind), .fair = book.fair(data, kind) };
        // A shop window is judged by the whole range.
        if (service == .souvenir) {
            var shelf = Offer{ .browse = true };
            for (0..b.items.len) |i| {
                shelf.price += book.item(data, kind, i);
                shelf.fair += book.fairItem(data, kind, i);
            }
            return shelf;
        }
        if (service == .meal and b.meal_price != 0) return .{ .price = book.meal(data, kind), .fair = book.fairMeal(data, kind) };
        return .{};
    }

    fn pulls(self: Offer) f64 {
        return prices.pull(self.price, self.fair);
    }

    fn accepted(self: Offer, s: *Simulation, p: *const Party, kind: u16, service: Service) bool {
        if (self.browse) return true;
        const m = p.members[0];
        const memory = s.visits.feedback.note(m.handle.index);
        const row = m.row(&s.visitors);
        const buyer = @import("visitor_sales.zig").Buyer{
            .age = m.age,
            .happiness = m.rating,
            .wealthy = memory.wealthy,
            .hunger = row[g.HUNGER],
            .thirst = row[g.THIRST],
            .mascot_pull = s.visits.market.mascotPull(),
            .thrift = @import("visitor_service.zig").thrift(p),
        };
        return buyer.accepts(self.price, self.fair, kind, service, memory.tourist(p));
    }
};

fn nearbyAt(s: *const Simulation, e: Entry, x: f64, z: f64) bool {
    const w, const d = e.size(s.catalog.?.data());
    const cell = park.world.get().map.cellSize();
    const dx = (@as(f64, @floatFromInt(e.site.x)) + @as(f64, @floatFromInt(w)) * 0.5) * cell - x;
    const dz = (@as(f64, @floatFromInt(e.site.z)) + @as(f64, @floatFromInt(d)) * 0.5) * cell - z;
    return dx * dx + dz * dz <= 12 * 12;
}

const Verdict = enum { buy, short, dear };

fn affordable(s: *Simulation, p: *const Party, e: Entry, offer: Service, whim: bool) Verdict {
    const deal = Offer.at(s, e.kind, offer);
    if (deal.price == 0 or deal.browse) return .buy;
    const heads: u32 = if (whim and offer == .meal) p.size else 1;
    const reserve: u32 = if (whim) 50 * @as(u32, p.size) else 0;
    if (@as(u64, deal.price) * heads + reserve > p.purse) return .short;
    return if (deal.accepted(s, p, e.kind, offer)) .buy else .dear;
}

// Estimate the next affordable break along the route already stored by the
// walker. The last point includes time spent looking around the destination.
fn nextChance(s: *Simulation, p: *const Party, skip: u32, need: Service) f64 {
    const route = s.visitors.kernel.routes[p.leader().index];
    const row = p.members[0].row(&s.visitors);
    var x = row[g.SX];
    var z = row[g.SZ];
    const speed = @max(0.1, row[g.SPEED]);
    var metres: f64 = 0;
    for (route.at..route.n) |k| {
        const dx = route.pts[2 * k] - x;
        const dz = route.pts[2 * k + 1] - z;
        metres += @sqrt(dx * dx + dz * dz);
        x = route.pts[2 * k];
        z = route.pts[2 * k + 1];
        if ((k - route.at) % 3 != 2 and k + 1 != route.n) continue;
        for (s.buildings.rows.items, s.visits.loads.items) |e, load| {
            if (e.id == skip or load.door < 0 or !nearbyAt(s, e, x, z)) continue;
            const offer = e.definition(s.catalog.?.data()).serves orelse continue;
            if (covers(offer, need) and affordable(s, p, e, offer, false) == .buy) return metres / speed;
        }
    }
    return metres / speed + 45;
}

fn accepts(s: *Simulation, p: *Party, mark: *passing_history.Visit, which: usize, value: f64, trip: bool) bool {
    const on_trip = [_]f64{ 0.55, 0.5, 0.5 };
    const usual = [_]f64{ 0.45, 0.4, 0.3 };
    const urgent = [_]f64{ 0.65, 0.62, 0.62 };
    const seconds = [_]f64{ 220, 200, 200 };
    const needs = [_]Service{ .hunger, .thirst, .bladder };
    if (trip) return value > on_trip[which];
    if (value <= passing_history.floor[which]) return false;
    if (value > usual[which] - 0.04 * @as(f64, @floatFromInt(@min(4, p.passed[which])))) return true;
    if (nextChance(s, p, mark.lot, needs[which]) > (urgent[which] - value) * seconds[which]) return true;
    mark.skip(p, which);
    return false;
}

fn stopOnWay(s: *Simulation, p: *Party, n: Needs) !?Plan {
    if (p.phase != .walking or s.visits.exposure.rain > 0) return null;
    const now = s.time.tick;
    const trip = switch (p.goal.service) {
        .hunger, .thirst, .meal, .bladder, .rest, .room, .first_aid => true,
        else => false,
    };
    const row = p.members[0].row(&s.visitors);
    const levels = [_]f64{ n.hunger, n.thirst, n.bladder, n.tired };
    const services = [_]Service{ .hunger, .thirst, .bladder, .rest };
    for (s.buildings.rows.items, s.visits.loads.items) |e, load| {
        if (load.door < 0 or e.id == p.goal.lot or !nearbyAt(s, e, row[g.SX], row[g.SZ])) continue;
        const offer = e.definition(s.catalog.?.data()).serves orelse continue;
        switch (offer) {
            .hunger, .thirst, .meal, .rest, .bladder, .souvenir => {},
            else => continue,
        }
        const distance = s.visits.graph.distance(load.door) orelse continue;
        if (distance > 12) continue;
        const mark = try s.visits.passing.at(s.allocator, p.id, e.id);
        const plan = Plan{ .lot = e.id, .cell = load.door, .service = offer };
        const pull = Offer.at(s, e.kind, offer).pulls();
        if (mark.look(now)) {
            const tired = n.tired > @as(f64, if (trip) 0.7 else 0.6);
            mark.offered = switch (offer) {
                .hunger => if (accepts(s, p, mark, 0, n.hunger * pull, trip)) 1 else 0,
                .thirst => if (accepts(s, p, mark, 1, n.thirst * pull, trip)) 2 else 0,
                .bladder => if (accepts(s, p, mark, 2, n.bladder, trip)) 3 else 0,
                .rest => if (tired) 4 else 0,
                .meal => if (accepts(s, p, mark, 0, n.hunger * pull, trip)) 1 else if (accepts(s, p, mark, 1, n.thirst * pull, trip)) 2 else if (tired and n.hunger > passing_history.floor[0]) 4 else 0,
                else => 0,
            };
            if (mark.offered != 0) {
                if (!covers(p.goal.service, services[mark.offered - 1])) switch (affordable(s, p, e, offer, false)) {
                    .buy => return plan,
                    .short => {},
                    .dear => try @import("visitor_service.zig").turnAway(s, p, e, offer),
                };
                continue;
            }
        } else if (mark.offered != 0) {
            const i = mark.offered - 1;
            if (i < 3 and levels[i] > passing_history.floor[i]) continue;
        }
        if (trip or p.next_impulse > now or offer == .bladder or offer == .rest or !mark.roll(now)) continue;
        const odds = impulse(p, n, offer) * pull;
        if (odds <= 0) continue;
        const verdict = affordable(s, p, e, offer, true);
        if (verdict == .short) continue;
        var rng = park.world.get().random(p.id, 0x70617373 + @as(u64, e.id));
        const family = 1.0 + 0.5 * shows.lean(p, .family);
        const time: f64 = if (p.through -| now < 48 * HZ) 0.5 else 1;
        if (rng.float() >= odds * family * time) continue;
        p.next_impulse = now + 60 * HZ;
        if (verdict == .buy) return plan;
        try @import("visitor_service.zig").turnAway(s, p, e, offer);
    }
    return null;
}

pub fn detour(s: *Simulation, p: *Party) !?Plan {
    if (p.interrupted != null or p.next_detour > s.time.tick or p.through <= s.time.tick) return null;
    const n = Needs.collect(s, p);
    const urgent = n.bladder > 0.62 or n.thirst > 0.62 or n.hunger > 0.65 or n.tired > 0.75;
    p.next_detour = s.time.tick + @as(u64, if (urgent) 8 else 3) * HZ;
    s.visits.graph.search(people.cell(s, p), .guest);
    if (urgent) {
        if (venue(s, p, true, true)) |plan| return plan;
    }
    return stopOnWay(s, p, n);
}

// Compare actual walking distances and never send a party to an isolated door.
fn refuge(s: *Simulation, p: *Party) ?Plan {
    var best: ?Plan = null;
    var rank: u8 = 3;
    var steps: u32 = std.math.maxInt(u32);
    for (s.buildings.rows.items, s.visits.loads.items) |e, load| {
        if (load.door < 0) continue;
        const kind = e.definition(s.catalog.?.data()).kind;
        const priority: u8 = if (e.id == p.lodging) 0 else switch (kind) {
            .shelter => 1,
            .resort => 2,
            else => continue,
        };
        if (priority > rank) continue;
        const distance = distanceTo(s, load.door) orelse continue;
        if (priority == rank and distance >= steps) continue;
        rank = priority;
        steps = distance;
        best = .{ .cell = load.door, .lot = e.id, .service = if (priority == 0) .room else .shelter };
    }
    return best;
}

pub fn choose(s: *Simulation, p: *Party) ?Plan {
    const v = &s.visits;
    const start = people.cell(s, p);
    v.graph.search(start, .guest);
    p.choice +%= 1;
    if (v.exposure.rain > 0 and !v.exposure.covered(p.members[0].row(&s.visitors))) {
        p.interrupted = null;
        if (venue(s, p, false, true)) |need| return need;
        if (refuge(s, p)) |dry| return dry;
    }
    if (p.interrupted) |prior| {
        p.interrupted = null;
        if (refresh(s, prior)) |valid| {
            v.stats.resumed += 1;
            return valid;
        }
    }
    if (venue(s, p, false, false)) |best| return best;
    // A walk favors an actual view, including a path without a platform.
    // Sample boundedly even when the map contains thousands of paths.
    const cells = v.reachable.items;
    if (cells.len == 0) return null;
    var rng = park.world.get().random(p.id, 0x726f616d + @as(u64, p.choice));
    if (shows.destination(s, p, &rng)) |spot| return spot;
    var best: ?Plan = null;
    var high: f64 = -std.math.inf(f64);
    for (0..@min(cells.len, 16)) |_| {
        const at = cells[@intCast(rng.below(cells.len))];
        if (at == start) continue;
        const distance = distanceTo(s, at) orelse continue;
        const metres = @as(f64, @floatFromInt(distance)) * park.world.get().map.cellSize();
        var value = rng.float() * 0.5 - metres * shows.distanceCost(s, p) - s.visits.outings.cost(at);
        if (sight(s, p, at, 0)) |seen| {
            if (!p.hasSeen(seen.species)) value += 5;
            value += seen.reward;
        }
        if (value > high) {
            best = .{ .cell = at };
            high = value;
        }
    }
    return best;
}

test "party needs respect urgent thresholds and plans that already serve them" {
    const t = std.testing;
    const n = Needs{ .hunger = 0.65, .bladder = 0.62, .thirst = 0.62, .tired = 0.74 };
    try t.expectEqual(0, n.need(.meal, false, 1));
    try t.expectEqual(0, n.need(.bladder, false, 1));
    try t.expect(n.need(.rest, false, 1) > 0 and n.need(.rest, true, 1) == 0);
    const thirsty = Needs{ .thirst = 0.63 };
    try t.expect(thirsty.need(.meal, false, 1) > 0);
    // Cheap drinks tempt guests sooner.
    const mild = Needs{ .thirst = 0.45 };
    try t.expect(mild.need(.thirst, false, 1) == 0 and mild.need(.thirst, false, 1.6) > 0);
    try t.expect(covers(.meal, .hunger) and covers(.meal, .thirst) and covers(.room, .rest));
    try t.expect(!covers(.room, .bladder) and !covers(.view, .rest));
}
