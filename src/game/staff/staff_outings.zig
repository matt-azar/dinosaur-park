//! Off duty, a worker can take a walk or pay the ordinary posted price at
//! a venue. Outings use the same commuter, paths and bus seats as shifts.
//! The stay timer is the receipt: reloading in a restaurant cannot result
//! in a second purchase.
const std = @import("std");
const park = @import("park");
const records = @import("operation_records.zig");
const roster = @import("staff_roster.zig");
const walk = @import("staff_walk.zig");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Actor = records.Actor;
const Entity = @import("../simulation/entities.zig").Entity;
const Building = @import("../../integration/catalog.zig").Building;
const HZ = @import("../../integration/clock.zig").HZ;

pub const Outing = struct {
    venue: u32 = 0,
    goal: i32 = -1,
    until: u64 = 0,

    pub fn active(self: Outing) bool {
        return self.goal >= 0;
    }

    pub fn valid(self: Outing, s: *Simulation, a: *const Actor) bool {
        if (!self.active()) return std.meta.eql(self, Outing{});
        const c = a.duty.change orelse return false;
        if (c.coming or self.goal != c.target or self.venue >= s.buildings.next_id or
            self.goal >= park.world.get().map.flags.len) return false;
        if (self.until != 0 and (self.until <= s.time.tick or self.until - s.time.tick > 52 * HZ or
            !a.commute.done() or s.population.?.registry.get(c.person).?.vehicle != null)) return false;
        // A building edit can remove the venue between steps. The worker
        // discovers this after alighting or on the next trip update.
        return true;
    }
};

fn eligible(b: *const Building) bool {
    if (b.scenery != null) return true;
    return switch (b.serves orelse return false) {
        .meal, .hunger, .thirst, .souvenir, .museum => true,
        else => false,
    };
}

// Shifts._send_out chooses one of the nearest five places within 90
// cells. Ties keep lot order. Walking destinations stay on the path graph.
fn choose(s: *Simulation, a: *const Actor, from: i32) ?Outing {
    if (from < 0) return null;
    var draw = park.world.get().random(a.duty.key(), 0x7374726f6c6c);
    const m = &park.world.get().map;
    const x = @mod(from, m.n);
    const z = @divTrunc(from, m.n);
    if (draw.float() < 0.8) {
        const Pick = struct { distance: i64, outing: Outing };
        var nearest: [5]Pick = undefined;
        var count: usize = 0;
        for (s.buildings.rows.items) |lot| {
            if (lot.ready > s.time.tick or lot.broken or !eligible(lot.definition(s.catalog.?.data()))) continue;
            const dx = lot.site.x - x;
            const dz = lot.site.z - z;
            const square = dx * dx + dz * dz;
            if (square > 90 * 90 or (count == nearest.len and square >= nearest[count - 1].distance)) continue;
            const door = @import("staff_paths.zig").door(s, lot.id);
            if (door < 0) continue;
            var i = @min(count, nearest.len - 1);
            while (i > 0 and nearest[i - 1].distance > square) : (i -= 1) nearest[i] = nearest[i - 1];
            nearest[i] = .{ .distance = square, .outing = .{ .goal = door, .venue = lot.id } };
            count = @min(count + 1, nearest.len);
        }
        if (count > 0) return nearest[@intCast(draw.below(count))].outing;
    }
    const dx: i64 = @intCast(draw.below(81));
    const dz: i64 = @intCast(draw.below(81));
    const tx = std.math.clamp(x + dx - 40, 0, m.n - 1);
    const tz = std.math.clamp(z + dz - 40, 0, m.n - 1);
    s.visits.graph.search(from, .staff);
    const aim: i32 = @intCast(m.index(tx, tz));
    const at = s.visits.graph.nearest(aim, 58) orelse return null;
    if (at == from) return null;
    return .{ .goal = at };
}

fn set(s: *Simulation, a: *Actor, trip: Outing) void {
    a.outing = trip;
    a.duty.change.?.target = trip.goal;
    s.ops.services.outings += 1;
    s.events.emit(.{ .kind = .staff_outing, .tick = s.time.tick, .subject = a.duty.change.?.person, .value = trip.venue, .detail = if (trip.venue == 0) "stroll" else "visit" });
}

pub fn afterWork(s: *Simulation, a: *Actor) void {
    var draw = park.world.get().random(a.duty.key(), 0x6c65617665);
    if (draw.float() >= 0.3) return;
    const worker = s.population.?.registry.get(a.duty.change.?.person).?;
    if (!worker.visible) return;
    const from = walk.cell(&park.world.get().map, worker);
    if (choose(s, a, from)) |trip| set(s, a, trip);
}

fn resting(a: *const Actor) bool {
    return a.duty.post.rotates() and a.duty.post.home != 0 and a.duty.change == null;
}

// Twice per game second, 0.15 trips per housed employee per half-day.
pub fn fromLodge(s: *Simulation) !void {
    const now = s.time.tick;
    if (now % HZ != 0 and now % HZ != (HZ + 1) / 2) return;
    var count: u32 = 0;
    for (s.ops.actors.items) |*a| count += @intFromBool(resting(a));
    if (count == 0) return;
    var draw = park.world.get().random(0, 0x6c6f646765);
    if (draw.float() * s.catalog.?.data().settings.day_length >= @as(f64, @floatFromInt(count)) * 0.15) return;
    var pick = draw.below(count);
    for (s.ops.actors.items) |*a| {
        if (!resting(a)) continue;
        if (pick != 0) {
            pick -= 1;
            continue;
        }
        const d = &a.duty;
        if (d.next_shift < now + 90 * HZ) return;
        const door = @import("staff_paths.zig").door(s, d.post.home);
        const trip = choose(s, a, door) orelse return;
        var e = Entity{ .role = .commuter, .number = roster.number(d.post, d.shift ^ 1) };
        walk.place(&e, walk.center(&park.world.get().map, door));
        const h = try s.population.?.registry.create(.staff, e);
        d.change = .{ .person = h, .coming = false, .started = now, .target = trip.goal };
        s.ops.stats.commuters += 1;
        set(s, a, trip);
        return;
    }
}

pub fn current(s: *const Simulation, a: *Actor) bool {
    if (a.outing.venue == 0) return true;
    const lot = s.buildings.get(a.outing.venue) orelse return false;
    if (lot.ready > s.time.tick) return false;
    if (a.duty.change.?.version == s.input.graph_version) return true;
    const next = @import("staff_paths.zig").door(s, lot.id);
    if (next < 0 or (a.outing.until != 0 and next != a.outing.goal)) return false;
    a.outing.goal = next;
    return true;
}

fn stay(b: *const Building) f64 {
    return switch (b.serves orelse return 16) {
        .meal => 40,
        .hunger => 18,
        .thirst => 12,
        .souvenir => 20,
        .museum => 35,
        else => 16,
    };
}

pub fn arrive(s: *Simulation, a: *Actor, e: *Entity) !void {
    const trip = &a.outing;
    const now = s.time.tick;
    var draw = park.world.get().random(a.duty.key(), 0x73746179);
    walk.halt(e);
    if (trip.venue == 0) {
        trip.until = now + 10 * HZ + draw.below(10 * HZ);
        return;
    }
    const index = s.buildings.index(trip.venue) orelse return error.InvalidCommute;
    const lot = &s.buildings.rows.items[index];
    if (lot.broken or s.ops.repairing(lot.id)) {
        trip.until = now + 2 * HZ;
        return;
    }
    const data = s.catalog.?.data();
    const b = lot.definition(data);
    trip.until = now + @as(u64, @intFromFloat(@round(stay(b) * HZ * (0.8 + 0.5 * draw.float()))));
    const service = b.serves orelse return;
    if (service == .meal or service == .museum or service == .souvenir) e.visible = false;
    const ledger = &s.economy.?;
    const price = ledger.prices.price(data, lot.kind);
    if (price == 0) return;
    const line = @import("../economy/economy.zig").Line{ .category = switch (service) {
        .souvenir => .souvenirs,
        .museum => .museum,
        .meal, .hunger, .thirst => .food,
        else => return,
    }, .amount = price };
    try ledger.check(line);
    const venue = try s.visits.venue(s.allocator, lot.id);
    try s.visits.supplies.add(s.allocator, lot.id, @import("../visitors/visitor_books.zig").toCents(b.unit_cost));
    ledger.record(line, &s.events, now, 0);
    s.visits.stats.spent += price;
    s.visits.stats.purchases += 1;
    s.visits.stats.services += 1;
    venue.income += price;
    venue.uses += 1;
    if (lot.canBreak(data)) lot.served(1);
    s.ops.services.outing_sales += price;
    s.events.emit(.{ .kind = .staff_outing, .tick = now, .subject = a.duty.change.?.person, .value = lot.id, .detail = @tagName(service) });
}
