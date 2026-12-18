//! Admission spends the rate budget for the entire next party. A family
//! waiting at a full entrance keeps its place. It cannot turn into a solo
//! visitor simply because there is only one vacancy.
const std = @import("std");
const park = @import("park");
const g = park.guests;
const arrival = @import("visitor_arrivals.zig");
const records = @import("visitor_records.zig");
const exhibits = @import("exhibits.zig");
const Party = records.Party;
const feedback = @import("visitor_feedback.zig");
const mood = @import("visitor_mood.zig");
const services = @import("services.zig");
const Handle = records.Handle;
const Simulation = @import("../simulation/simulation.zig").Simulation;
const HZ = @import("../../integration/clock.zig").HZ;

pub fn report(s: *const Simulation) arrival.Demand {
    return forecast(s, null);
}

pub fn forecast(s: *const Simulation, highlights: ?*arrival.Highlights) arrival.Demand {
    var preview = exhibits.Preview.read(s);
    defer preview.deinit();
    return withCards(s, preview.table(), highlights);
}

pub fn withCards(s: *const Simulation, cards: *const exhibits.State, highlights: ?*arrival.Highlights) arrival.Demand {
    var gates: u8 = 0;
    if (s.buildings.open) {
        for (park.world.get().map.gate) |gate| {
            if (gate >= 0) gates += 1;
        }
    }
    const data = s.catalog.?.data();
    var d: arrival.Demand = .{};
    if (highlights) |sample| sample.* = .{ .entrances = gates };
    arrival.countWithDetails(data, &s.population.?.herd, cards, &d, highlights);
    if (highlights) |sample| {
        for (sample.top[0..@min(sample.total, sample.top.len)]) |*entry| {
            if (cards.card(entry.region)) |c| entry.mark = c.mark;
        }
    }
    d = arrival.scale(data, &s.economy.?.prices, gates, s.visits.rating(), @import("../economy/marketing.zig").drawFactor(s), d);
    d.storm_factor = (s.forecast orelse @import("visitor_weather.zig").forecast(s)).arrivalFactor();
    d.rate *= d.storm_factor;
    return d;
}

pub fn admit(s: *Simulation, group: *const arrival.Party, sequence: u32) !void {
    const now = s.time.tick;
    const w = park.world.get();
    var rng = w.random(sequence, 0x76697369745f696e);
    const gate = w.map.gate[if (w.map.gate[1] >= 0) @as(usize, @intCast(rng.below(2))) else 0];
    if (gate < 0) return error.MissingEntrance;
    const pos = w.map.cellCenter(@mod(gate, w.map.n), @divTrunc(gate, w.map.n));
    const visitors = &s.visits;
    const totals = &visitors.stats;
    const entry = @import("../economy/finance.zig").Line{ .category = .tickets, .amount = group.tickets };
    try s.economy.?.check(entry);
    try visitors.parties.ensureUnusedCapacity(s.allocator, 1);
    try visitors.feedback.grow(s.allocator, s.visitors.slots + group.size);
    var party = Party{
        .id = sequence,
        .kind = group.kind,
        .tourist = group.tourist,
        .size = group.size,
        .joined = now,
        .through = now + group.duration,
        .entrance = gate,
        .purse = group.purse,
        .budget = group.purse,
        .revision = s.input.graph_version,
        .due = now + @as(u32, @intFromFloat(@ceil(group.members[0].wait * HZ))),
    };
    const population = &s.population.?;
    var allocated: usize = 0;
    errdefer for (party.members[0..allocated]) |mem| {
        _ = population.remove(&s.visitors, mem.handle) catch unreachable;
    };
    for (group.members[0..group.size], 0..) |m, i| {
        const h = try population.admit(&s.visitors, .{
            .number = totals.admissions + @as(u32, @intCast(i)) + 1,
            .x = pos.x,
            .y = pos.y,
            .z = pos.z,
        });
        party.members[i] = .{ .handle = h, .age = m.age, .taste = m.taste, .ticket = m.ticket };
        allocated += 1;
        arrival.install(&s.visitors, h.index, party.leader().index, group, i);
        if (i != 0) population.registry.get(h).?.leader = party.leader();
    }
    for (party.people(), 0..) |m, i| visitors.feedback.note(m.handle.index).* = .{
        .wealthy = group.members[i].wealthy,
        .flop = visitors.market.flopped(),
    };
    visitors.parties.appendAssumeCapacity(party);
    totals.parties += 1;
    totals.admissions += group.size;
    totals.tickets += group.tickets;
    totals.peak = @max(totals.peak, visitors.count());
    s.events.emit(.{ .tick = now, .kind = .admitted, .subject = party.leader(), .value = group.size, .detail = @tagName(group.kind) });
    s.economy.?.record(entry, &s.events, now, 0);
}

pub fn arrivals(s: *Simulation) !void {
    var day_guests = s.visits.count();
    for (s.visits.parties.items) |p| {
        if (p.lodging != 0) day_guests -= p.size;
    }
    return arrive(s, day_guests);
}

/// Match ParkSim._arrivals: keep the park survey for a second, accrue
/// its rate every tick, and wait for the entire queued party to fit.
pub fn arrive(s: *Simulation, current: u32) !void {
    if (!s.buildings.open or park.world.get().map.gate[0] < 0) {
        s.visits.forecast = null;
        return;
    }
    const now = s.time.tick;
    if (s.visits.forecast == null or now -| s.visits.forecast.?.tick >= HZ) {
        const sample = withCards(s, &s.visits.exhibits, null);
        s.visits.forecast = .{ .tick = now, .rate = @min(10000, sample.rate), .cap = @min(records.max_guests, sample.cap) };
    }
    const draw = s.visits.forecast.?;
    if (draw.cap == 0) return;
    const stats = &s.visits.stats;
    stats.credit = @min(10000, stats.credit + draw.rate * @import("../../integration/clock.zig").TICK);
    var day_guests = current;
    var rerolls: u8 = 0;
    const data = s.catalog.?.data();
    const market = &s.visits.market;
    if (market.queued) |idx| {
        const seats = arrival.kinds[idx].ages.len;
        if (stats.credit < @as(f64, @floatFromInt(seats))) return;
        if (seats <= draw.cap and day_guests + seats > draw.cap) {
            stats.credit = @floatFromInt(seats);
            return;
        }
    }
    const mix = arrival.Mix.at(market, s.time.tick, @import("../economy/economy.zig").dayTicks(data));
    while (stats.sequence < std.math.maxInt(u32)) {
        const seq = stats.sequence + 1;
        if (market.queued == null) market.queued = arrival.select(seq, mix);
        const idx = market.queued.?;
        const size: u8 = @intCast(arrival.kinds[idx].ages.len);
        const cost: f64 = @floatFromInt(size);
        if (stats.credit < cost) break;
        if (size > draw.cap) {
            stats.sequence = seq;
            market.queued = null;
            rerolls += 1;
            if (rerolls >= 5) break;
            continue;
        }
        if (day_guests + size > draw.cap or stats.admissions > std.math.maxInt(u32) - @as(u32, size) or
            s.visits.count() + size > records.max_guests)
        {
            stats.credit = cost;
            break;
        }
        const group = arrival.rollSelected(data, &s.economy.?.prices, seq, idx, mix);
        try admit(s, &group, seq);
        market.queued = null;
        stats.sequence = seq;
        stats.credit -= cost;
        day_guests += size;
    }
}

pub fn cell(s: *Simulation, p: *const Party) i32 {
    const m = &park.world.get().map;
    const row = p.members[0].row(&s.visitors);
    const c = g.pathCell(row, m);
    return if (m.inBounds(c.x, c.z)) @intCast(m.index(c.x, c.z)) else -1;
}

/// A shared phase never changes the leader slot. Keep follower movement,
/// visibility and the registry consistent even on a save between commands.
pub fn mode(s: *Simulation, p: *Party, state: i64, seconds: f64, hidden: bool) void {
    const reg = &s.population.?.registry;
    for (p.people(), 0..) |person, i| {
        // Only the guests who ordered enter the venue. Companions wait
        // outside during the same service, still visible from the path.
        const inside = hidden and (state != g.S_USE or p.phase != .serving or p.servedAt(i));
        const row = person.row(&s.visitors);
        const flags = g.int(row[g.FLAGS]) & ~(g.HIDDEN | g.NO_NEEDS | g.FIRM | g.STAYING | g.BUS_WALK);
        var set = flags;
        if (inside) set |= g.HIDDEN;
        if (p.exiting()) set |= g.NO_NEEDS;
        if (p.lodging != 0) set |= g.STAYING;
        if (state == g.S_QUEUE) set |= g.FIRM;
        row[g.FLAGS] = @floatFromInt(set);
        row[g.STATE] = @floatFromInt(state);
        row[g.WAIT] = seconds;
        reg.get(person.handle).?.visible = !inside;
        if (state != g.S_WALK and state != g.S_LEAVE and state != g.S_FLEE) s.visitors.kernel.clearRoute(person.handle.index);
    }
}

pub fn incident(s: *Simulation, h: Handle, what: feedback.Incident) void {
    if (h.kind != .guest or !s.population.?.registry.contains(h)) return;
    const n = s.visits.feedback.note(h.index);
    if (n.saw(what)) return;
    n.record(what);
    switch (what) {
        .mauled => @import("../economy/marketing.zig").headline(s, .mauled, null),
        .death => @import("../economy/marketing.zig").headline(s, .death, null),
        else => {},
    }
}

pub fn rate(s: *Simulation, p: *Party) void {
    assess(s, p, null);
}

/// Both departure reviews and the selected guest's live readout use
/// the same evidence. A preview works on copies, so opening a window
/// can never add a complaint or change the eventual rating.
pub const Opinion = struct { rating: f64, parts: mood.Parts, primary: mood.Thought };

pub fn opinion(s: *const Simulation, p: *const Party, person: *const records.Person) Opinion {
    var current = person.mood;
    var n = s.visits.feedback.note(person.handle.index).*;
    var parts = mood.Parts{};
    const rating = current.rate(inputs(s, p, person, &n, &parts));
    return .{ .rating = rating, .parts = parts, .primary = @fromBackingInt(current.feedback) };
}

fn assess(s: *Simulation, p: *Party, details: ?*[records.max_party]mood.Parts) void {
    for (p.people(), 0..) |*person, i| {
        const n = s.visits.feedback.note(person.handle.index);
        const prior = n.complaints;
        person.rating = person.mood.rate(inputs(s, p, person, n, if (details) |d| &d[i] else null));
        // Only the first actual complaint at this location goes on the
        // needs layer. An inspector preview never writes to the map.
        const added = n.complaints & ~prior;
        if (added != 0) {
            const row = person.row(&s.visitors);
            for (missing, away, std.enums.values(@import("visitor_outings.zig").Need)) |lack, far, need| {
                if (added & (mood.flag(lack) | mood.flag(far)) != 0) s.visits.outings.marks.add(s.time.tick, row[g.SX], row[g.SZ], need);
            }
        }
    }
}

const missing = [_]mood.Thought{ .no_food, .no_drink, .no_restroom, .no_seat };
const away = [_]mood.Thought{ .far_food, .far_drink, .far_restroom, .far_seat };

fn inputs(s: *const Simulation, p: *const Party, person: *const records.Person, n: *feedback.Memory, parts: ?*mood.Parts) mood.Input {
    const elapsed: f64 = @floatFromInt(s.time.tick - p.joined);
    const wait = if (p.phase == .queuing) s.time.tick - p.queued else 0;
    const path_count: f64 = @floatFromInt(@max(8, s.visits.reachable.items.len));
    const crowding = @as(f64, @floatFromInt(s.visits.count())) / path_count;
    const row = s.visitors.kernel.d[person.handle.index * g.ROW ..][0..g.ROW];
    const reasons = &s.visits.outings;
    const use = p.goal.service;
    const seeking = [_]bool{ use == .meal or use == .hunger, use == .meal or use == .thirst, use == .bladder, use == .rest or use == .room };
    const needs = [_]f64{ row[g.HUNGER], row[g.THIRST], row[g.BLADDER], 1 - row[g.ENERGY] };
    for (needs, 0..) |value, j| {
        const mask = @as(u8, 1) << @intCast(j);
        const exists = reasons.available & mask != 0;
        const limit: f64 = if (exists)
            (if (j == 3) @as(f64, 0.92) else if (seeking[j]) @as(f64, 0.99) else 0.9)
        else if (j == 3) 0.8 else 0.78;
        if (value <= limit) continue;
        n.complaints |= mood.flag(if (exists) away[j] else missing[j]);
        if (!exists and reasons.broken & mask != 0) n.complaints |= mood.flag(.broken);
    }
    return .{
        .memory = n.*,
        .taste = person.taste,
        .parts = parts,
        .hunger = row[g.HUNGER],
        .thirst = row[g.THIRST],
        .bladder = row[g.BLADDER],
        .energy = row[g.ENERGY],
        .paid = person.ticket,
        .fair = s.catalog.?.data().settings.fee_anchor,
        .elapsed_s = elapsed / HZ,
        .litter = n.dirt,
        .crowding = crowding,
        .wait_s = @as(f64, @floatFromInt(@max(p.longest_wait, wait))) / HZ,
        .closed = p.sent_home,
        .soaked = s.visits.exposure.soaked(person.handle.index),
        .child = person.age == .child,
    };
}

fn review(s: *Simulation, p: *const Party, m: *const records.Person, parts: mood.Parts) void {
    s.visits.purchases.clear(m.handle.index);
    const rating = m.rating;
    const stats = &s.visits.stats;
    stats.departures += 1;
    stats.departed_rating += rating;
    stats.recent_rating = s.visits.feedback.leave(&s.visits.glances, s.catalog.?.data(), p, m, parts);
    stats.recent_count = s.visits.feedback.count;
}

pub fn depart(s: *Simulation, p: *Party, escorted: bool) !void {
    var details: [records.max_party]mood.Parts = undefined;
    assess(s, p, &details);
    const stats = &s.visits.stats;
    for (p.people(), 0..) |member, i| {
        if (!try s.population.?.remove(&s.visitors, member.handle)) return error.MissingGuest;
        s.visits.exposure.clear(member.handle.index);
        review(s, p, &member, details[i]);
    }
    if (escorted) stats.escorted += p.size;
    s.events.emit(.{ .tick = s.time.tick, .kind = if (escorted) .escorted else .departed, .subject = p.leader(), .value = p.size, .detail = p.members[0].mood.primary() });
    s.visits.passing.forget(s.allocator, p.id);
    s.visits.glances.forget(s.allocator, p.id);
    p.size = 0;
}

/// The generic remove command has already released the kernel slot and
/// registry handle. Preserve the purse and promote a surviving follower.
pub fn detached(s: *Simulation, h: Handle) void {
    if (h.kind != .guest or s.catalog == null) return;
    s.visits.exposure.clear(h.index);
    for (s.visits.parties.items, 0..) |*p, j| {
        const i = p.idAt(h) orelse continue;
        const lost = s.visits.feedback.note(h.index).saw(.death);
        if (lost) {
            p.members[i].rating = 0;
            p.members[i].mood.feedback = @backingInt(mood.Thought.death);
        }
        review(s, p, &p.members[i], if (lost) .{ .safety = -0.4 } else .{});
        if (p.size == 1) {
            s.visits.passing.forget(s.allocator, p.id);
            s.visits.glances.forget(s.allocator, p.id);
            _ = s.visits.parties.orderedRemove(j);
            return;
        }
        s.visits.glances.detached(s.allocator, p, i);
        std.mem.copyForwards(records.Person, p.members[i .. p.size - 1], p.members[i + 1 .. p.size]);
        p.size -= 1;
        p.members[p.size] = .{};
        const shift: u3 = @intCast(i);
        const keep = (@as(u8, 1) << shift) - 1;
        p.served = (p.served & keep) | ((p.served >> 1) & ~keep);
        for (p.people(), 0..) |member, m| {
            const row = member.row(&s.visitors);
            s.population.?.registry.get(member.handle).?.leader = if (m == 0) null else p.leader();
            row[g.LEADER] = if (m == 0) -1 else @floatFromInt(p.leader().index);
            if (p.size == 1) row[g.FLAGS] = @floatFromInt(g.int(row[g.FLAGS]) & ~g.GROUP);
        }
        if (i == 0 and (p.phase == .walking or p.phase == .leaving or p.phase == .queuing)) {
            p.revision = 0;
        }
        return;
    }
}

pub fn litterPressure(s: *const Simulation) f64 {
    const capacity: f64 = @floatFromInt(30 + 80 * services.cleaners(s));
    return std.math.clamp((@as(f64, @floatFromInt(s.visits.count())) - capacity) / (0.5 * capacity), 0, 1);
}

fn spill(s: *Simulation, tile: i32, amount: u16) !void {
    for (s.visits.litter.items) |*item| {
        if (item.cell != tile) continue;
        item.amount = @min(300, item.amount + amount);
        return;
    }
    if (s.visits.litter.items.len == records.max_litter) return;
    try s.visits.litter.append(s.allocator, .{ .cell = tile, .tick = s.time.tick, .amount = amount });
    s.visits.stats.littered += 1;
    s.events.emit(.{ .tick = s.time.tick, .kind = .litter, .value = tile });
}

pub fn litter(s: *Simulation, needs: []const i32) !void {
    if (s.visits.count() <= 30) return;
    const m = &park.world.get().map;
    const pressure = litterPressure(s);
    if (pressure == 0) return;
    // One whole second per party, staggered as in visitor_outings.notice.
    // Incidental drops are independent of the wrapper from a food stall.
    for (s.visits.parties.items) |*p| {
        if ((s.time.tick + p.id) % HZ != 0 or p.exiting() or p.phase == .assisted or p.phase == .transit) continue;
        for (p.people()) |*member| {
            var rng = park.world.get().random(member.handle.index, 0x7363726170);
            if (rng.float() >= 0.012 * pressure) continue;
            const row = member.row(&s.visitors);
            if (g.int(row[g.FLAGS]) & g.HIDDEN != 0 or row[g.STATE] == g.S_RIDE) continue;
            const c = m.cellOf(row[g.SX], row[g.SZ]);
            if (m.isVisitorCell(c.x, c.z)) try spill(s, @intCast(m.index(c.x, c.z)), 15);
        }
    }
    var i: usize = 0;
    while (i + 1 < needs.len) : (i += 2) {
        if (needs[i] < 0 or needs[i + 1] & g.LITTERED == 0) continue;
        const id: usize = @intCast(needs[i]);
        if (!s.visitors.kernel.table.isLive(id)) continue;
        var chance = park.world.get().random(id, 0x6c6974746572);
        if (chance.float() >= pressure) continue;
        const row = s.visitors.kernel.d[id * g.ROW ..][0..g.ROW];
        const c = m.cellOf(row[g.SX], row[g.SZ]);
        if (!m.isVisitorCell(c.x, c.z)) continue;
        const tile: i32 = @intCast(m.index(c.x, c.z));
        try spill(s, tile, 30);
    }
}
