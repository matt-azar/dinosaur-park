//! Visitors, services and guest observations across complete party changes.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const g = park.guests;
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const visitors = @import("../game/visitors/visitor_records.zig");
const reference = @import("open_operate_test.zig");
const people = @import("../game/visitors/visitor_people.zig");
const decisions = @import("../game/visitors/visitor_decisions.zig");
const outings = @import("../game/visitors/visitor_outings.zig");
const service = @import("../game/visitors/visitor_service.zig");
const HZ = @import("../integration/clock.zig").HZ;

fn move(s: *Sim, p: *visitors.Party, at: i32) !void {
    const map = &park.world.get().map;
    const point = map.cellCenter(@mod(at, map.n), @divTrunc(at, map.n));
    for (p.people()) |member| {
        const row = member.row(&s.visitors);
        row[g.SX] = point.x;
        row[g.SY] = point.y;
        row[g.SZ] = point.z;
    }
    try s.population.?.sync(&s.visitors);
}

test "open-operate panic takes two delayed hops under twelve metres and respects patrols" {
    var p = try reference.operations();
    defer p.deinit();
    const s = &p.sim;
    const start = s.visits.parties.items.len;
    for (0..5) |_| try reference.admitFamily(s);
    try decisions.prepare(s);
    const groups = s.visits.parties.items[start..];
    const guard = s.population.?.registry.get(s.ops.at(26, 0).?.duty.person).?;
    const x = guard.x + 300;
    const z = guard.z;
    try t.expect(outings.spread(s, &groups[0], x, z, true));
    const direct = s.visits.feedback.note(groups[0].leader().index);
    try t.expect(direct.fear == 1 and direct.alarm.?.hops == 0);
    s.time.tick += 12;
    try s.visits.outings.prepare(s);
    try t.expect(!outings.spread(s, &groups[1], x + 11.9, z, false));
    s.time.tick += 1;
    try t.expect(!outings.spread(s, &groups[1], x + 12, z, false));
    try t.expect(outings.spread(s, &groups[1], x + 11.9, z, false));
    try t.expectEqual(1, s.visits.feedback.note(groups[1].leader().index).alarm.?.hops);
    s.time.tick += 13;
    try s.visits.outings.prepare(s);
    try t.expect(outings.spread(s, &groups[2], x + 23.8, z, false));
    for (groups[2].people()) |member| {
        const note = s.visits.feedback.note(member.handle.index);
        try t.expect(note.fear == 0.5 and note.alarm.?.hops == 2);
    }
    s.time.tick += 13;
    try s.visits.outings.prepare(s);
    try t.expect(!outings.spread(s, &groups[3], x + 35.7, z, false));
    try t.expect(outings.spread(s, &groups[3], guard.x, guard.z, true));
    const witness = s.visits.feedback.note(groups[3].leader().index);
    try t.expect(witness.saw(.saw_guard) and witness.fear == 0.5);
    s.time.tick += 13;
    try s.visits.outings.prepare(s);
    try t.expect(!outings.spread(s, &groups[4], guard.x + 5, guard.z, false));
    s.time.tick += 5 * HZ;
    try s.visits.outings.prepare(s);
    try t.expectEqual(0, s.visits.outings.alarms.items.len);
}

test "open-operate one remaining room cannot be sold twice and a blocked door replans in the rain" {
    var p = try reference.operations();
    defer p.deinit();
    const s = &p.sim;
    const at = s.visits.parties.items.len;
    try reference.admitFamily(s);
    try reference.admitFamily(s);
    const lodger = &s.visits.parties.items[at];
    const second = &s.visits.parties.items[at + 1];
    const resort = try reference.lotOf(s, "resort");
    const hotel = s.buildings.get(resort).?;
    const capacity = hotel.definition(s.catalog.?.data()).rooms;
    const index = s.buildings.index(resort).?;
    const map = &park.world.get().map;
    lodger.members[0].rating = 1;
    second.members[0].rating = 1;
    try decisions.prepare(s);
    const load = &s.visits.loads.items[index];
    for ([_]*visitors.Party{ lodger, second }) |group| {
        try move(s, group, load.door);
        group.goal = .{ .cell = load.door, .lot = resort, .service = .room };
        try service.arrived(s, group);
    }
    try decisions.prepare(s);
    load.rooms = capacity - 1;
    try service.serve(s, lodger, at);
    try t.expectEqual(resort, lodger.lodging);
    try t.expectEqual(capacity, load.rooms);
    load.first = at + 1;
    const cash = s.economy.?.cash;
    try service.serve(s, second, at + 1);
    try t.expectEqual(0, second.lodging);
    try t.expectEqual(cash, s.economy.?.cash);
    service.finish(s, lodger);
    service.idle(s, second, 0);
    var state = @import("../world/weather.zig").at(12345, 2040 * HZ, 0, 480 * HZ);
    state.rain = 1;
    try s.visits.exposure.prepare(s, state);
    const remote: i32 = @intCast(map.index(36, 52));
    for ([_]*visitors.Party{ lodger, second }) |group| {
        try move(s, group, remote);
        for (group.people()) |m| {
            const r = m.row(&s.visitors);
            r[g.HUNGER] = 0;
            r[g.THIRST] = 0;
            r[g.BLADDER] = 0;
            r[g.ENERGY] = 1;
        }
    }
    try decisions.prepare(s);
    const dry = decisions.choose(s, lodger) orelse return error.NoRoomInRain;
    try t.expectEqual(.room, dry.service);
    try t.expectEqual(resort, dry.lot);
    const lobby = decisions.choose(s, second) orelse return error.NoLobby;
    try t.expectEqual(.shelter, lobby.service);
    try t.expectEqual(resort, lobby.lot);
    const rain = &s.visits.exposure;
    for (0..30) |_| rain.think(s, second);
    try t.expectEqual(15, rain.soaked(second.leader().index));
    try move(s, second, lobby.cell);
    try t.expect(rain.covered(second.members[0].row(&s.visitors)));
    rain.clear(second.leader().index);
    rain.think(s, second);
    try t.expectEqual(0, rain.soaked(second.leader().index));
    try move(s, second, remote);
    s.buildings.rows.items[index].broken = true;
    try decisions.prepare(s);
    const other = decisions.choose(s, second);
    if (other) |plan| try t.expect(plan.lot != resort);
}

test "open-operate a busy path accumulates wrappers after bins overflow and recovers when cleaned" {
    var p = try reference.operations();
    defer p.deinit();
    const s = &p.sim;
    const at = s.visits.parties.items.len;
    for (0..13) |_| try reference.admitFamily(s);
    const group = &s.visits.parties.items[at];
    const at_path: i32 = @intCast(park.world.get().map.index(53, 28));
    try move(s, group, at_path);
    const leader = group.leader().index;
    const needs = [_]i32{ @intCast(leader), g.LITTERED };
    try t.expectEqual(0, people.litterPressure(s));
    try people.litter(s, &needs);
    try t.expectEqual(0, s.visits.litter.items.len);
    try s.submit(.{ .staff = .{ .role = .cleaning, .count = 0 } });
    try decisions.prepare(s);
    try t.expectEqual(1, people.litterPressure(s));
    try people.litter(s, &needs);
    try people.litter(s, &needs);
    try t.expectEqual(1, s.visits.litter.items.len);
    try t.expectEqual(60, s.visits.litter.items[0].amount);
    try t.expectEqual(3, s.visits.litter.items[0].pieces());
    for (0..12) |_| try people.litter(s, &needs);
    try t.expectEqual(300, s.visits.litter.items[0].amount);
    try t.expectEqual(9, s.visits.litter.items[0].pieces());
    const thought = @import("../game/visitors/visitor_mood.zig").flag(.dirty);
    for (0..8) |_| _ = outings.notice(s, group);
    const early = people.opinion(s, group, &group.members[0]);
    try t.expect(early.parts.cleanliness < 0 and early.parts.reasons & thought == 0);
    try t.expectEqual(8, s.visits.feedback.note(leader).dirty_seconds);
    _ = outings.notice(s, group);
    try t.expect(people.opinion(s, group, &group.members[0]).parts.reasons & thought != 0);
    for (9..30) |_| _ = outings.notice(s, group);
    const note = s.visits.feedback.note(leader);
    const dirty = note.dirt;
    const opinion = people.opinion(s, group, &group.members[0]);
    try t.expect(dirty > 0.75);
    try t.expect(opinion.parts.cleanliness < 0);
    s.visits.litter.clearRetainingCapacity();
    try s.submit(.{ .staff = .{ .role = .cleaning, .count = 2 } });
    for (0..45) |_| _ = outings.notice(s, group);
    try t.expect(note.dirt < 0.03);
    try t.expect(people.opinion(s, group, &group.members[0]).parts.reasons & thought == 0);
    try t.expect(people.opinion(s, group, &group.members[0]).rating > opinion.rating);
    try t.expectEqual(0, people.litterPressure(s));
}

const viewing = @import("../game/visitors/visitor_viewing.zig");
const guests = @import("../ui/management/guests.zig");

test "open-operate companions around a corner remember their own sightings and meet their own goals" {
    var p = try reference.operations();
    defer p.deinit();
    const s = &p.sim;
    try reference.admitFamily(s);
    try decisions.prepare(s);
    const group = &s.visits.parties.items[s.visits.parties.items.len - 1];
    const history = &s.visits.glances;
    s.population.?.herd.kernel.buildIndex();
    const map = &park.world.get().map;
    const at = for (s.visits.reachable.items) |cell| {
        if (viewing.preview(s, cell, null, @splat(0), .nature) != null) break cell;
    } else return error.NoClearSight;
    const far = for (s.visits.reachable.items) |cell| {
        if (viewing.preview(s, cell, null, @splat(0), .nature) == null) break cell;
    } else return error.NoBlindSpot;
    try move(s, group, far);
    const next = map.cellCenter(@mod(at, map.n), @divTrunc(at, map.n));
    const visible = group.members[1].row(&s.visitors);
    visible[g.SX] = next.x;
    visible[g.SY] = next.y;
    visible[g.SZ] = next.z;
    for (group.people()) |*member| member.taste = .learner;
    const before = s.visits.stats.views;
    for (0..5) |_| try service.watch(s, group, far, 0, 1);
    try t.expectEqual(0, group.observed());
    try service.watch(s, group, far, 0, 1);
    try t.expect(group.observed() > 0);
    try t.expectEqual(before + group.observed(), s.visits.stats.views);
    const best = history.favorite(group, 1).?;
    const data = s.catalog.?.data();
    try t.expectEqualStrings(data.species[best].name, guests.favorite(s, group, 1).?);
    for (group.people(), 0..) |_, member| {
        try t.expectEqual(member == 1, history.seen(group, member, best));
        if (member != 1) try t.expectEqual(null, guests.favorite(s, group, member));
    }
    try move(s, group, at);
    try service.watch(s, group, at, 0, 6);
    try t.expectEqual(before + group.observed(), s.visits.stats.views);
    for (group.people(), 0..) |_, member| try t.expect(history.seen(group, member, best));
    const count = history.count(group, 0);
    try t.expect(count < 3);
    for (0..data.species.len) |i| {
        if (history.count(group, 1) == 4) break;
        _ = try history.credit(s.allocator, group, @intCast(i), 6, 2);
    }
    try t.expectEqual(4, history.count(group, 1));
    for (0..100) |_| try service.watch(s, group, at, 0, 1);
    try t.expect(group.members[0].mood.excitement <= 1.2 * (0.55 + 0.15 * @as(f64, @floatFromInt(count - 1))));
    try t.expect(group.members[1].mood.excitement > group.members[0].mood.excitement);
    try t.expect(group.members[1].mood.excitement <= 1.2);
    const reviews = &s.visits.feedback;
    const size = group.size;
    try people.depart(s, group, false);
    for (0..size) |member| try t.expectEqual(member == 1, reviews.previous(size - 1 - member).met);
}

test "open-operate the viewing deck credits the whole family only during the stay" {
    var p = try reference.operations();
    defer p.deinit();
    const s = &p.sim;
    try reference.admitFamily(s);
    try decisions.prepare(s);
    const group = &s.visits.parties.items[s.visits.parties.items.len - 1];
    const deck = @import("../game/buildings/decks.zig");
    s.population.?.herd.kernel.buildIndex();
    const lot = for (s.buildings.rows.items, 0..) |row, i| {
        if (row.definition(s.catalog.?.data()).kind != .viewing or deck.route(s, row.id) == null) continue;
        const at = s.visits.loads.items[i].door;
        if (viewing.preview(s, at, row, @splat(0), .learner) == null) continue;
        group.goal = .{ .cell = at, .lot = row.id, .service = .view };
        break row.id;
    } else return error.NoClearDeck;
    const at = group.goal.cell;
    group.phase = .serving;
    group.due = s.time.tick + deck.visitTicks(s, lot, 10, group.size);
    try service.watch(s, group, at, lot, 10);
    try t.expectEqual(0, group.observed());
    while (group.due > s.time.tick and !deck.watching(s, group)) s.time.tick += 1;
    try t.expect(deck.watching(s, group));
    try service.watch(s, group, at, lot, 6);
    const favorite = guests.favorite(s, group, 0).?;
    const seen = group.observed();
    const views = s.visits.stats.views;
    try service.watch(s, group, at, lot, 4);
    for (group.people(), 0..) |_, member| {
        try t.expectEqualStrings(favorite, guests.favorite(s, group, member).?);
        try t.expectEqual(seen, s.visits.glances.count(group, member));
    }
    try t.expectEqual(views, s.visits.stats.views);
}
