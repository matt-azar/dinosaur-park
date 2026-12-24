//! Commit service and payment together at the front of the line. A
//! checkpoint in the middle of a meal retains exactly who paid. Relief
//! is applied once when they finish, including after a restart.
const std = @import("std");
const park = @import("park");
const g = park.guests;
const Simulation = @import("../simulation/simulation.zig").Simulation;
const records = @import("visitor_records.zig");
const people = @import("visitor_people.zig");
const decisions = @import("visitor_decisions.zig");
const viewing = @import("visitor_viewing.zig");
const sales = @import("visitor_sales.zig");
const economy = @import("../economy/economy.zig");
const catalog = @import("../../integration/catalog.zig");
const Party = records.Party;
const Entry = @import("../buildings/building_records.zig").Entry;
const HZ = @import("../../integration/clock.zig").HZ;
const decks = @import("../buildings/decks.zig");
const flights = @import("attractions.zig");

fn bit(i: usize) u8 {
    return @as(u8, 1) << @intCast(i);
}

pub fn idle(s: *Simulation, p: *Party, delay: u32) void {
    p.phase = .choosing;
    p.goal = .{};
    p.due = s.time.tick + delay;
    p.served = 0;
    people.mode(s, p, g.S_PAUSE, @as(f64, @floatFromInt(delay)) / HZ, false);
}

pub fn watch(s: *Simulation, p: *Party, at: i32, lot: u32, seconds: u8) !void {
    try viewing.watchParty(s, p, at, lot, seconds);
}

pub fn arrived(s: *Simulation, p: *Party) !void {
    if (p.goal.lot == 0) {
        const view = decisions.sight(s, p, p.goal.cell, 0);
        const delay: u32 = @import("visitor_shows.zig").begin(s, p) orelse if (view) |glance| glance.duration else 2 * HZ;
        p.phase = .serving;
        p.due = s.time.tick + delay;
        people.mode(s, p, g.S_PAUSE, @as(f64, @floatFromInt(delay)) / HZ, false);
        return;
    }
    const i = s.buildings.index(p.goal.lot) orelse return idle(s, p, 0);
    const load = &s.visits.loads.items[i];
    if (load.door != p.goal.cell) return idle(s, p, 0);
    const counter = try s.visits.venue(s.allocator, p.goal.lot);
    load.waiting += p.size;
    counter.queue_high = @max(counter.queue_high, load.waiting);
    p.phase = .queuing;
    p.queued = s.time.tick;
    const balloon = s.buildings.rows.items[i].definition(s.catalog.?.data()).balloon != null;
    // A line for shelter stands within the shelter's cover, and refuge()
    // would only send a party that gave up back to the same door.
    const wait: u32 = if (p.goal.service == .tour) 80 else if (balloon) 90 else if (p.goal.service == .shelter) 300 else 30;
    p.due = s.time.tick + wait * HZ;
    s.visits.stats.queued += 1;
    people.mode(s, p, g.S_QUEUE, @floatFromInt(wait), false);
    s.events.emit(.{ .kind = .queue_entered, .tick = s.time.tick, .subject = p.leader(), .value = p.goal.lot, .detail = @tagName(p.goal.service) });
}

pub fn waited(s: *Simulation, p: *Party) void {
    p.longest_wait = @max(p.longest_wait, @as(u32, @intCast(@min(std.math.maxInt(u32), s.time.tick - p.queued))));
}

fn postpone(s: *Simulation, p: *Party) void {
    p.last_lot = p.goal.lot;
    p.avoid_until = s.time.tick + 45 * HZ;
    idle(s, p, HZ);
}

/// A party's own view of prices, the same all visit.
pub fn thrift(p: *const Party) u64 {
    return park.world.get().seed +% @as(u64, p.id) *% 0x9e3779b97f4a7c15;
}

/// The party reads the price from the path and walks on. The venue counts
/// it like a refusal at the counter, once for each party.
pub fn turnAway(s: *Simulation, p: *Party, e: Entry, service: catalog.Service) !void {
    if (p.members[0].mood.balked(service)) return;
    const counter = try s.visits.venue(s.allocator, e.id);
    const sale = sales.Sale{ .category = sales.category(service), .refused = 1, .reason = .too_expensive };
    try s.visits.books.record(s.allocator, counter, &sale);
    p.members[0].mood.refuse(service);
    s.visits.stats.refusals += 1;
    counter.refused += 1;
    s.events.emit(.{ .kind = .declined, .tick = s.time.tick, .subject = p.leader(), .value = e.id, .detail = @tagName(sale.reason) });
}

fn quote(s: *Simulation, p: *Party, e: Entry) sales.Sale {
    if (p.goal.service == .room and p.lodging == e.id) {
        return .{ .category = .resort, .served = bit(p.size) - 1, .reason = .accepted };
    }
    var buyers: [records.max_party]sales.Buyer = undefined;
    const data = s.catalog.?.data();
    var tour = false;
    for (s.buildings.rows.items, s.visits.loads.items) |row, load| {
        if (load.door >= 0 and row.definition(data).kind == .tour) {
            tour = true;
            break;
        }
    }
    const herd = &s.population.?.herd;
    var wanted: [4]u64 = @splat(0);
    var unseen: u16 = 0;
    if (p.goal.service == .room) for (0..herd.slots) |i| {
        if (!@import("exhibits.zig").onDisplay(s, i)) continue;
        const species = @import("visitor_arrivals.zig").speciesIndex(data, herd.plans[i].growth) orelse continue;
        if (!p.hasSeen(species)) unseen += @intFromBool(viewing.mark(&wanted, species));
    };
    for (p.people(), 0..) |m, i| {
        const r = m.row(&s.visitors);
        buyers[i] = .{
            .age = m.age,
            .wealthy = s.visits.feedback.note(m.handle.index).wealthy,
            .taste = m.taste,
            .hunger = r[g.HUNGER],
            .thirst = r[g.THIRST],
            .bladder = r[g.BLADDER],
            .happiness = m.rating,
            .excitement = m.mood.excitement,
            .bought_souvenir = m.bought_souvenir,
            .mascot_pull = if (p.goal.service == .souvenir) s.visits.market.mascotPull() else 0,
            .unseen = unseen,
            .wanted = wanted,
            .thrift = thrift(p),
            .tour_left = tour and !m.mood.used(.tour),
        };
    }
    var rng = park.world.get().random(p.id, 0x73686f70);
    return sales.quote(data, &s.economy.?.prices, e.kind, p.goal.service, buyers[0..p.size], p.tourist, p.purse, rng.next());
}

fn capacity(b: *const catalog.Building) u32 {
    return switch (b.kind) {
        .tour => 6,
        // One guest for each bench seat and standing spot of the shelter's room.
        .shelter => 14,
        .resort, .attraction => 24,
        .viewing => 6,
        .tower, .dome_entrance, .play => 15,
        else => @max(5, 2 * @as(u32, b.size[0]) * b.size[1]),
    };
}

fn visitDuration(b: *const catalog.Building, service: catalog.Service) f64 {
    return switch (service) {
        .meal, .rest, .shelter => 10,
        .museum, .first_aid => 15,
        .play => 14,
        .room => 25,
        .view => if (b.view) |v| v.time else 10,
        .tour => 45,
        else => 4,
    };
}

fn ready(s: *Simulation, p: *Party, load: *records.Load, e: Entry) bool {
    const b = e.definition(s.catalog.?.data());
    if (p.goal.service == .room and p.lodging == 0 and load.rooms >= b.rooms) return false;
    if (b.kind == .tour) return @import("../vehicles/vehicle_travel.zig").canBoard(s, e.id, p.size);
    if (b.balloon) |balloon| return load.parties < balloon.parties and flights.canBoard(s, e.id);
    return load.busy + p.size <= capacity(b);
}

pub fn serve(s: *Simulation, p: *Party, index: usize) !void {
    const now = s.time.tick;
    const v = &s.visits;
    const i = s.buildings.index(p.goal.lot) orelse return idle(s, p, 0);
    const load = &v.loads.items[i];
    const e = s.buildings.rows.items[i];
    const data = s.catalog.?.data();
    const b = e.definition(data);
    if (load.door != p.goal.cell) return idle(s, p, 0);
    if (now >= p.due) {
        waited(s, p);
        v.stats.timed_out += 1;
        const reason = @import("visitor_mood.zig").flag(if (b.balloon != null) .balloon_queue else .queue);
        for (p.people()) |m| v.feedback.note(m.handle.index).complaints |= reason;
        s.events.emit(.{ .kind = .queue_left, .tick = now, .subject = p.leader(), .value = e.id, .detail = "patience" });
        return postpone(s, p);
    }
    if (load.first != index or !ready(s, p, load, e)) return;
    waited(s, p);
    const sale = quote(s, p, e);
    const ledger = &s.economy.?;
    // The sea-view reward increases the hotel's earnings. The party
    // still pays exactly the price it was quoted at the counter.
    const bonus = if (sale.nights > 0) @import("../missions/story.zig").roomBonus(s, e.id, sale.amount) else 0;
    const line = economy.Line{ .category = sale.category, .amount = @as(u64, sale.amount) + bonus };
    if (sale.amount > 0) try ledger.check(line);
    if (p.goal.service == .tour and sale.amount > 0) try s.ops.tickets.ensureUnusedCapacity(s.allocator, 1);
    const counter = try v.venue(s.allocator, e.id);
    if (sale.amount != 0 or sale.booking != null) try v.purchases.grow(s.allocator, s.visitors.slots);
    try v.books.record(s.allocator, counter, &sale);
    // One family room a party, so a booking costs its nights.
    if (!s.isReserve()) try v.supplies.add(s.allocator, e.id, @import("visitor_books.zig").saleCost(b, p.goal.service, &sale, 1));
    for (p.people(), 0..) |*m, j| {
        if (sale.browsed & bit(j) != 0) m.bought_souvenir = true;
        if ((sale.refused | sale.overpriced) & bit(j) != 0) m.mood.refuse(p.goal.service);
        if (sale.spent[j] != 0) v.purchases.rows.items[m.handle.index].charge(sale.category, sale.spent[j]);
        if (sale.booking) |room| v.purchases.rows.items[m.handle.index].booking = room;
        m.spent += sale.spent[j];
    }
    v.stats.refusals += @popCount(sale.refused);
    counter.refused += @popCount(sale.refused);
    if (sale.served == 0) {
        s.events.emit(.{ .kind = .declined, .tick = now, .subject = p.leader(), .value = e.id, .detail = @tagName(sale.reason) });
        return postpone(s, p);
    }
    if (sale.amount != 0) {
        ledger.record(line, &s.events, now, 0);
        v.stats.spent += line.amount;
        v.stats.purchases += 1;
        p.purse -= sale.amount;
        counter.income += line.amount;
    }
    if (sale.nights > 0) {
        p.lodging = e.id;
        p.through += economy.dayTicks(data) * sale.nights;
        // Holiday money: each night brings another day of meals, drinks
        // and outings, so lodgers keep spending in the park (economy
        // tuning, 2026-12-21; before, the rooms used up a single day's purse).
        const extra = lodgerAllowance(p.budget, sale.nights);
        p.budget += extra;
        p.purse += extra;
        v.stats.stays += 1;
        load.rooms += p.rooms();
    }
    if (e.canBreak(data) and p.goal.service != .shelter and (p.goal.service != .room or sale.nights != 0))
        s.buildings.rows.items[i].served(@popCount(sale.served));
    p.served = sale.served;
    counter.uses += 1;
    v.stats.services += 1;
    const duration = visitDuration(b, p.goal.service);
    const ride = p.goal.service == .tour or b.balloon != null;
    if (p.goal.service == .tour) v.stats.tours += 1;
    p.phase = if (ride) .riding else .serving;
    p.due = if (b.balloon != null)
        flights.board(s, e.id)
    else if (p.goal.service == .view)
        now + decks.visitTicks(s, e.id, duration, p.size)
    else
        now + @as(u64, @intFromFloat(@ceil(HZ * duration)));
    const indoors = switch (b.kind) {
        .shop => p.goal.service == .meal or p.goal.service == .bladder or p.goal.service == .souvenir,
        .resort, .clinic, .shelter, .viewing, .dome_entrance, .tower, .attraction, .tour => true,
        else => false,
    };
    people.mode(s, p, if (ride) g.S_RIDE else g.S_USE, @as(f64, @floatFromInt(p.due - now)) / HZ, indoors);
    if (p.goal.service == .tour) {
        if (sale.amount != 0) {
            std.debug.assert(sale.spent[0] * p.size == sale.amount);
            s.ops.tickets.appendAssumeCapacity(.{ .party = p.id, .fare = sale.spent[0] });
        }
        @import("../vehicles/vehicle_travel.zig").board(s, p);
    }
    s.events.emit(.{ .kind = .service, .tick = now, .subject = p.leader(), .value = e.id, .detail = @tagName(p.goal.service) });
}

pub fn finish(s: *Simulation, p: *Party) void {
    finishAt(s, p, &s.buildings);
}

/// The old table still knows which playground the children just used
/// even when a successful demolition has removed its lot.
pub fn finishAt(s: *Simulation, p: *Party, table: *const @import("../buildings/building_records.zig").Table) void {
    if (p.goal.lot != 0) {
        for (p.people(), 0..) |*m, i| {
            if (p.served & bit(i) == 0) continue;
            const r = m.row(&s.visitors);
            const service = p.goal.service;
            const studied = m.mood.used(.museum);
            if (service == .view and table.get(p.goal.lot).?.definition(s.catalog.?.data()).balloon != null) {
                m.mood.flight();
                s.visits.feedback.note(m.handle.index).balloon = true;
            } else m.mood.service(service);
            if (service == .museum and !studied and m.taste == .learner) m.mood.excitement = @min(1.2, m.mood.excitement + 0.15);
            switch (service) {
                .hunger, .thirst => {
                    r[if (service == .hunger) g.HUNGER else g.THIRST] = 0;
                    var rng = park.world.get().random(p.id, 0x64726f70 + i);
                    r[g.LITTER] = rng.range(8, 40);
                },
                .meal => {
                    r[g.HUNGER] = 0;
                    r[g.THIRST] = 0;
                    r[g.ENERGY] = @min(1, r[g.ENERGY] + 0.35);
                },
                .bladder => r[g.BLADDER] = 0,
                .play => {
                    const b = table.get(p.goal.lot).?.definition(s.catalog.?.data());
                    if (b.play) |which| s.visits.feedback.note(m.handle.index).play |= @as(u8, 1) << @backingInt(which);
                },
                .souvenir => s.visits.market.soldSouvenir(),
                .rest => r[g.ENERGY] = @min(1, r[g.ENERGY] + 0.5),
                .shelter => r[g.ENERGY] = @min(1, r[g.ENERGY] + 0.15),
                .room => r[g.ENERGY] = 1,
                .tour => r[g.ENERGY] = @min(1, r[g.ENERGY] + 0.2),
                else => {},
            }
        }
        p.last_lot = p.goal.lot;
        p.avoid_until = s.time.tick + 25 * HZ;
    }
    idle(s, p, 1);
}

/// Spending money a lodging party adds for its extra days: half its
/// arrival purse a night, as the rooms are already paid.
pub fn lodgerAllowance(budget: u32, nights: u8) u32 {
    const total = @as(u64, budget / 2) * nights;
    return @intCast(@min(total, 1_000_000 -| @as(u64, budget)));
}

test "lodgers bring spending money for each night" {
    try std.testing.expectEqual(@as(u32, 1500), lodgerAllowance(1000, 3));
    try std.testing.expectEqual(@as(u32, 0), lodgerAllowance(1_000_000, 2));
}
