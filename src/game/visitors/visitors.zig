//! Guest lifecycle for a park with a catalog. Imported captures have no
//! usable building definitions and retain the local route controller.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Events = @import("guests.zig").Events;
const people = @import("visitor_people.zig");
const records = @import("visitor_records.zig");
const HZ = @import("../../integration/clock.zig").HZ;

const decisions = @import("visitor_decisions.zig");
const service = @import("visitor_service.zig");
const g = park.guests;
const Party = records.Party;

test {
    _ = @import("visitor_test.zig");
}

fn walk(s: *Simulation, p: *Party, plan: records.Plan, leaving: bool) !bool {
    if (try @import("../vehicles/bus_service.zig").takeGuest(s, p, plan, leaving)) return true;
    return walkDirect(s, p, plan, leaving);
}

pub fn walkDirect(s: *Simulation, p: *Party, plan: records.Plan, leaving: bool) bool {
    p.phase = if (leaving) .leaving else .walking;
    p.goal = plan;
    p.revision = s.input.graph_version;
    people.mode(s, p, g.S_WALK, 0, false);
    if (!s.visits.graph.walk(&s.visitors, p.leader().index, plan.cell)) {
        service.idle(s, p, HZ);
        return false;
    }
    if (leaving) people.mode(s, p, g.S_LEAVE, 0, false);
    return true;
}

fn leave(s: *Simulation, p: *Party) !bool {
    const now = s.time.tick;
    p.interrupted = null;
    if (!s.buildings.open and p.through -| now > (p.through - p.joined) / 10 * 3) p.sent_home = true;
    if (decisions.gate(s, p)) |plan| {
        if (s.visits.feedback.note(p.leader().index).fear > 0) {
            if (walkDirect(s, p, plan, true)) {
                people.mode(s, p, g.S_FLEE, 0, false);
                return true;
            }
        } else if (try walk(s, p, plan, true)) return true;
    }
    // 0.3.1 checks every exit and releases the whole party immediately
    // when no route remains. Finish their reviews and free any hotel room.
    try people.depart(s, p, true);
    return false;
}

fn tickParty(s: *Simulation, p: *Party, i: usize, code: u16) !bool {
    const now = s.time.tick;
    const watching = (now + p.id) % HZ == 0;
    if (watching) s.visits.exposure.think(s, p);
    if (p.phase == .assisted) return false;
    if (p.phase == .transit) {
        if (watching) {
            try service.watch(s, p, people.cell(s, p), 0, 1);
            people.rate(s, p);
        }
        return false;
    }
    const changed = p.revision != s.input.graph_version;
    if (watching) {
        if (@import("visitor_outings.zig").notice(s, p)) return leave(s, p);
        @import("visitor_shows.zig").extend(s, p);
        if (@import("visitor_shows.zig").diversion(s, p)) |plan| return walk(s, p, plan, false);
        switch (p.phase) {
            .walking, .queuing, .choosing => try service.watch(s, p, people.cell(s, p), 0, 1),
            .serving, .riding => if (p.goal.service == .view or p.goal.service == .tour) try service.watch(s, p, if (p.goal.service == .tour) people.cell(s, p) else p.goal.cell, p.goal.lot, 1),
            else => {},
        }
        people.rate(s, p);
    }
    // A paid service completes once. A gate closure cannot interrupt it
    // or turn an overnight booking into an early departure.
    if (p.phase == .serving or p.phase == .riding) {
        if (now < p.due) return false;
        service.finish(s, p);
    }
    if (p.phase == .leaving) {
        if (changed or code == g.REROUTE) return leave(s, p);
        if (code == g.ARRIVED) try people.depart(s, p, false);
        return false;
    }
    // Older saves could leave a family waiting for a severed path.
    if (p.phase == .stranded) return leave(s, p);
    if (now >= p.through or (!s.buildings.open and p.lodging == 0)) return leave(s, p);

    switch (p.phase) {
        .walking, .queuing => {
            if (changed or code == g.REROUTE) {
                s.visits.graph.search(people.cell(s, p), .guest);
                const same = decisions.refresh(s, p.goal) orelse {
                    service.idle(s, p, 1);
                    return false;
                };
                if (p.phase == .walking or p.goal.cell != same.cell or people.cell(s, p) != same.cell) return walk(s, p, same, false);
                p.revision = s.input.graph_version;
            }
            if (p.phase == .walking and code == g.ARRIVED) {
                try service.arrived(s, p);
                return false;
            }
            if (p.phase == .walking or p.goal.service == .tour) {
                if (try decisions.detour(s, p)) |plan| {
                    if (p.phase == .queuing) service.waited(s, p);
                    p.interrupted = p.goal;
                    s.visits.stats.interrupted += 1;
                    return walk(s, p, plan, false);
                }
            }
            if (p.phase == .queuing) try service.serve(s, p, i);
        },
        .choosing => {
            if (now < p.due) return false;
            if (decisions.choose(s, p)) |plan| return walk(s, p, plan, false);
            // A one-tile park may have no other reachable destination.
            if (decisions.gate(s, p) == null) return leave(s, p);
            service.idle(s, p, 2 * HZ);
        },
        else => unreachable,
    }
    return false;
}

pub fn step(s: *Simulation, events: *Events) !usize {
    if (!s.isReserve()) s.visits.books.sample(s.visits.rating());
    try s.visits.exhibits.update(s);
    try people.litter(s, events.needs.items());
    const v = &s.visits;
    var routes: usize = 0;
    var day_guests: u32 = 0;
    if (v.parties.items.len != 0) {
        s.population.?.herd.kernel.buildIndex();
        try v.exposure.prepare(s, s.forecast.?);
        try decisions.prepare(s);
        var codes: [records.max_guests]u16 = undefined;
        @memset(codes[0..s.visitors.slots], 0);
        const steps = events.steps.items();
        var i: usize = 0;
        while (i + 1 < steps.len) : (i += 2) {
            if (steps[i] >= 0 and steps[i] < s.visitors.slots) codes[@intCast(steps[i])] = @intCast(steps[i + 1]);
        }
        for (v.parties.items, 0..) |*p, index| {
            routes += @intFromBool(try tickParty(s, p, index, codes[p.leader().index]));
        }
        // Preserve the stable ID order used for first-come-first-served
        // queues and only reuse slots after all parties finish this tick.
        var dst: usize = 0;
        for (v.parties.items, 0..) |*p, j| {
            if (p.size == 0) continue;
            if (p.lodging == 0) day_guests += p.size;
            if (dst != j) v.parties.items[dst] = p.*;
            dst += 1;
        }
        v.parties.shrinkRetainingCapacity(dst);
    }
    try people.arrive(s, day_guests);
    if (s.time.tick % HZ == 0) @import("visitor_feedback.zig").survey(s);
    return routes;
}

pub fn inspect(s: *const Simulation, out: *std.Io.Writer) !void {
    if (s.catalog == null) return error.CatalogRequired;
    const v = &s.visits;
    const d = people.report(s);
    try out.print("VISITORS tick={d} open={} guests={d} parties={d} rooms={d} litter={d} rating={d:.4} cap={d} rate={d:.4} exhibited={d} species={d} storm_factor={d:.2}\n", .{
        s.time.tick, s.buildings.open, v.count(), v.parties.items.len, v.rooms(), v.litter.items.len, v.rating() orelse 0, d.cap, d.rate, d.displayed, d.species, d.storm_factor,
    });
    try out.writeAll("TOTAL");
    inline for (@typeInfo(records.Summary).@"struct".field_names) |field| {
        const val = @field(v.stats, field);
        switch (@typeInfo(@TypeOf(val))) {
            .float => try out.print(" " ++ field ++ "={d:.4}", .{val}),
            else => try out.print(" " ++ field ++ "={d}", .{val}),
        }
    }
    try out.writeByte('\n');
    const data = s.catalog.?.data();
    try @import("../economy/marketing.zig").inspect(s, d, out);
    try @import("visitor_feedback.zig").inspect(s, out);
    // Chronological order lets a command replay identify the reviews
    // produced by the last party to leave, including each member's spend.
    for (0..v.feedback.count) |index| {
        const review = v.feedback.previous(v.feedback.count - 1 - index);
        try out.print("REVIEW age={s} taste={s} tourist={} rating={d:.4} primary={s} ticket={d} spent={d} reach={d:.1} satisfied={} safety_weight={}", .{
            @tagName(review.age), @tagName(review.taste), review.tourist, review.rating, @tagName(review.primary),
            review.ticket,        review.spent,           review.reach,   review.met,    review.safety_weight,
        });
        inline for (@typeInfo(@TypeOf(review.parts)).@"struct".field_names) |field| {
            const value = @field(review.parts, field);
            if (comptime std.mem.eql(u8, field, "reasons")) {
                try out.print(" reasons={x}", .{value});
            } else try out.print(" " ++ field ++ "={d:.4}", .{value});
        }
        try out.writeByte('\n');
    }
    try v.exhibits.inspect(out);
    for (v.venues.items) |lot| {
        const e = s.buildings.get(lot.id) orelse return error.NoSuchBuilding;
        try out.print("VENUE id={d} type={s} uses={d} refused={d} income={d} queues={d} items={d}\n", .{
            lot.id, e.definition(data).id, lot.uses, lot.refused, lot.income, lot.queue_high, lot.sold,
        });
    }
    for (v.parties.items) |*p| {
        try out.print("PARTY id={d} kind={s} tourist={} size={d} phase={s} lot={d} service={s} cell={d} purse={d} budget={d} arrived={d} through={d} lodging={d} seen={d}\n", .{
            p.id, @tagName(p.kind), p.tourist, p.size, @tagName(p.phase), p.goal.lot, @tagName(p.goal.service), p.goal.cell, p.purse, p.budget, p.joined, p.through, p.lodging, p.observed(),
        });
        for (p.members[0..p.size], 0..) |*m, member| {
            const n = v.feedback.note(m.handle.index);
            const row = s.visitors.kernel.d[m.handle.index * g.ROW ..][0..g.ROW];
            try out.print("GUEST slot={d} generation={d} age={s} taste={s} ticket={d} spent={d} rating={d:.4} excitement={d:.4} feedback={s} soaked={d:.2} wealthy={} satisfied={} reach={d:.1} shows={d} fear={d:.2} party={d} hunger={d:.3} thirst={d:.3} bladder={d:.3} energy={d:.3} complaints={x} incidents={x} scenery={x} served={x} refused={x} seen={d} favorite={s}\n", .{
                m.handle.index, m.handle.generation, @tagName(m.age), @tagName(m.taste), m.ticket,      m.spent,      m.rating,    m.mood.excitement, m.mood.primary(), v.exposure.soaked(m.handle.index), n.wealthy,                  n.satisfied(&v.glances, data, p, m),                                n.reach, @popCount(n.shows), n.fear,
                p.id,           row[g.HUNGER],       row[g.THIRST],   row[g.BLADDER],    row[g.ENERGY], n.complaints, n.incidents, n.scenery,         m.mood.served,    m.mood.refused,                    v.glances.count(p, member), if (v.glances.favorite(p, member)) |i| data.species[i].id else "-",
            });
        }
    }
}
