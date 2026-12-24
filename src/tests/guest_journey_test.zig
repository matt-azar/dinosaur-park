//! Visitors, services and guest observations across complete party changes.
const rules = @import("content").rules;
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
    var orbit = @import("../presentation/rendering/camera.zig").Orbit.home(s, 256);
    var inspector = @import("../presentation/visits.zig").Inspector.init(&orbit);
    inspector.party_id = group.id;
    inspector.handle = group.leader();
    try t.expectEqual(0, inspector.report(s).guest.?.species);
    inspector.nextGuest(s.visits.parties.items);
    try t.expectEqual(group.observed(), inspector.report(s).guest.?.species);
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

const openPark = @import("../game/missions/story_comparison_test.zig").opened;
const build = @import("../game/buildings/construction.zig");

test "open-operate a loose hatchling cannot open a bare island and an exhibit earns the first ticket" {
    var p = try @import("../game/research/program_test.zig").Park.init();
    defer p.deinit();
    const s = &p.sim;
    const map = &park.world.get().map;
    const gate = build.Build{ .type = "entrance", .x = 62, .z = 6 };
    try t.expectError(error.HeadquartersRequired, s.submit(.{ .build = gate }));
    try t.expectError(error.EntranceRequired, s.submit(.{ .open = true }));
    @memset(s.research.?.r.unlocked, true);
    s.research.?.r.species[1].genome = 1;
    s.research.?.r.species[2].genome = 1;
    s.research.?.r.studied[3] = true;
    s.research.?.r.studied[4] = true;
    try @import("../game/simulation/command.zig").load(s, @import("content").file("examples/open.json"));
    while (s.time.tick < 45) try s.step();
    try t.expectError(error.ExhibitDinosaurRequired, s.submit(.{ .build = gate }));
    const extra = try @import("../game/dinosaurs/hatch.zig").spawn(&s.population.?, s.catalog.?.data(), .{ .species = "edmontosaurus", .x = 61, .z = 34 });
    const d = s.population.?.herd.kernel.dinoRow(extra.index);
    const saved = d.*;
    const loose = map.cellCenter(63, 22);
    d.x = loose.x;
    d.y = loose.y;
    d.z = loose.z;
    try t.expect(!build.exhibited(s, extra.index));
    try t.expectError(error.ExhibitDinosaurRequired, s.submit(.{ .build = gate }));
    d.* = saved;
    try t.expect(build.exhibited(s, extra.index));
    _ = try build.planBuild(s, gate, false);
    while (s.time.tick < 614) try s.step();
    try t.expectEqual(0, s.visits.count());
    try t.expect(!s.buildings.open and map.gate[0] < 0);
    try s.step();
    try t.expect(s.buildings.open and map.gate[0] >= 0);
    s.visits.stats.credit = 100;
    while (s.visits.count() == 0 and s.time.tick < 920) try s.step();
    try t.expect(s.visits.count() != 0 and s.economy.?.today.get(.tickets) > 0);
    try t.expectEqual(map.gate[0], s.visits.parties.items[0].entrance);
}

test "open-operate a paid second gate doubles draw and moving it reroutes live departing families" {
    var p = try openPark();
    defer p.deinit();
    const s = &p.sim;
    const map = &park.world.get().map;
    const payroll = @import("../game/economy/economy_payroll.zig");
    const data = s.catalog.?.data();
    const old = map.gate[0];
    const initial = payroll.estimate(data, s.buildings.rows.items, s.time.tick, 2, 0);
    const book = &s.economy.?;
    book.record(.{ .category = .rewards, .amount = 250000 }, &s.events, s.time.tick, 0);
    try s.submit(.{ .edit = &.{
        .{ .tool = .level, .x = 84, .z = 5, .width = 26, .depth = 10, .amount = 2 },
        .{ .tool = .path, .x = 65, .z = 12, .width = 40 },
    } });
    const id = s.buildings.next_id;
    const cash = book.cash;
    try t.expectError(error.EntrancesTooClose, s.submit(.{ .build = .{ .type = "entrance", .x = 70, .z = 6 } }));
    try t.expectEqual(cash, book.cash);
    try s.submit(.{ .build = .{ .type = "entrance", .x = 94, .z = 6 } });
    try t.expectEqual(200000, cash - book.cash);
    try t.expectEqual(-1, map.gate[1]);
    const when = s.buildings.get(id).?.ready;
    while (s.time.tick < when) try s.step();
    const other = map.gate[1];
    try t.expect(other >= 0 and old != other);
    const final = payroll.estimate(data, s.buildings.rows.items, s.time.tick, 2, 0);
    try t.expectEqual(2000, final.upkeep - initial.upkeep);
    const two = people.report(s);
    map.gate[1] = -1;
    const one = people.report(s);
    map.gate[1] = other;
    try t.expect(one.cap > 0);
    try t.expectApproxEqAbs(one.rate * 2, two.rate, 1e-6);
    try t.expect(two.cap == one.cap * 2 or two.cap == one.cap * 2 + 1);
    try t.expectError(error.EntranceLimit, s.submit(.{ .build = .{ .type = "entrance", .x = 102, .z = 6 } }));
    const start = s.visits.parties.items.len;
    var entered = [_]u32{ 0, 0 };
    for (0..10) |_| {
        try reference.admitFamily(s);
        const group = &s.visits.parties.items[s.visits.parties.items.len - 1];
        try t.expect(group.entrance == old or group.entrance == other);
        entered[@intFromBool(group.entrance == other)] += 1;
        try t.expectEqual(group.entrance, people.cell(s, group));
        try move(s, group, @intCast(map.index(64, 25)));
    }
    try t.expect(entered[0] > 0 and entered[1] > 0);
    try s.submit(.{ .open = false });
    for (0..4) |_| try s.step();
    for (s.visits.parties.items[start..]) |*group| try t.expect(group.exiting());
    const before = book.cash;
    try s.submit(.{ .relocate = .{ .id = id, .x = 102, .z = 6 } });
    try t.expectEqual(data.settings.entrance_move_cost, before - book.cash);
    try t.expect(map.gate[1] != other);
    try s.step();
    for (s.visits.parties.items) |*group| if (group.exiting()) {
        try t.expect(group.goal.cell != other);
    };
    try p.restart();
    const until = s.time.tick + 1200;
    while (s.visits.count() != 0 and s.time.tick < until) try s.step();
    try t.expectEqual(0, s.visits.count());
    try t.expectEqual(0, s.visits.stats.escorted);
    try t.expect(s.visits.feedback.count >= 40);
}

test "open-operate closing at mealtime finishes the paid meal and keeps a resort family through the night" {
    var p = try reference.operations();
    defer p.deinit();
    const s = &p.sim;
    const food = try reference.lotOf(s, "food_stand");
    const resort = try reference.lotOf(s, "resort");
    const start = s.visits.parties.items.len;
    try reference.admitFamily(s);
    try reference.admitFamily(s);
    const meal = &s.visits.parties.items[start];
    const resident = &s.visits.parties.items[start + 1];
    const diner = meal.id;
    const tourist = resident.id;
    for (meal.people()) |member| member.row(&s.visitors)[g.HUNGER] = 0.95;
    for (resident.people()) |*member| member.rating = 1;
    try reference.purchase(s, start, food, .hunger);
    try reference.purchase(s, start + 1, resort, .room);
    const paid = meal.purse;
    const until = meal.due;
    const admissions = s.visits.stats.admissions;
    try t.expect(resident.lodging == resort and resident.through > s.time.tick + 7200);
    try s.submit(.{ .open = false });
    try p.restart();
    while (s.time.tick + 1 < until) try s.step();
    try t.expectEqual(.serving, s.visits.party(diner).?.phase);
    try t.expectEqual(paid, s.visits.party(diner).?.purse);
    try s.step();
    const exiting = s.visits.party(diner).?;
    try t.expect(exiting.sent_home and exiting.exiting());
    for (exiting.people()) |*member| {
        try t.expect(member.mood.used(.hunger));
        try t.expect(member.row(&s.visitors)[g.HUNGER] < 0.01);
    }
    const day = s.economy.?.day;
    const deadline = s.time.tick + 7300;
    while (s.economy.?.day == day and s.time.tick < deadline) try s.step();
    try t.expect(s.economy.?.day > day);
    try t.expect(s.visits.party(diner) == null);
    const still = s.visits.party(tourist).?;
    try t.expect(!still.sent_home and !still.exiting() and still.lodging == resort);
    try t.expect(s.visits.feedback.summary().said(.sent_home) >= 4);
    try t.expectEqual(admissions, s.visits.stats.admissions);
}

const exhibits = @import("../game/visitors/exhibits.zig");
const breeding = @import("../game/dinosaurs/breeding.zig");
const advisers = @import("../game/advisers/advisers.zig");

// The rectangles, sightlines and group sizes here are shared with
// tools/comparison/open_operate_exhibits.gd in the 0.3.1 project.
fn placeAdult(s: *Sim, species: []const u8, x: u16, z: u16) !usize {
    const h = try @import("../game/dinosaurs/hatch.zig").spawn(&s.population.?, s.catalog.?.data(), .{ .species = species, .x = x, .z = z });
    const herd = &s.population.?.herd;
    const d = herd.kernel.dinoRow(h.index);
    d.age = 5;
    d.growth = 1;
    d.shown = 1;
    herd.plans[h.index].wild.comfort = 0.8;
    herd.kernel.buildIndex();
    return h.index;
}

fn measurePen(s: *Sim, fresh: bool) !exhibits.Card {
    const table = &s.visits.exhibits;
    if (fresh) table.cards.clearRetainingCapacity();
    table.revision = s.input.graph_version + 1;
    try table.update(s);
    const c = table.animal(0) orelse return error.NoExhibit;
    return c.*;
}

fn checkPen(c: exhibits.Card, front: u32, tower: u16, visibility: f64, access: f64, mark: f64, weakest: exhibits.Score) !void {
    try t.expectEqual(front, c.front);
    try t.expectEqual(tower, c.viewing);
    try t.expectEqual(front != 0 or tower != 0, c.on_display);
    try t.expectApproxEqAbs(0.8, c.welfare, 0.0001);
    try t.expectApproxEqAbs(visibility, c.visibility, 0.0001);
    try t.expectApproxEqAbs(0.5, c.showing, 0.0001);
    try t.expectApproxEqAbs(access, c.access, 0.0001);
    try t.expectApproxEqAbs(mark, c.mark, 0.0001);
    try t.expectEqual(weakest, c.weakest());
}

fn penPark() !@import("../game/research/program_test.zig").Park {
    var p = try @import("../game/research/program_test.zig").Park.init();
    errdefer p.deinit();
    const s = &p.sim;
    @memset(s.research.?.r.unlocked, true);
    try s.submit(.{ .edit = &.{
        .{ .tool = .level, .x = 30, .z = 29, .width = 60, .depth = 40, .amount = 2 },
        .{ .tool = .clear, .x = 30, .z = 29, .width = 60, .depth = 40 },
        .{ .tool = .fence, .x = 42, .z = 42, .axis = .x, .length = 36 },
        .{ .tool = .fence, .x = 42, .z = 60, .axis = .x, .length = 36 },
        .{ .tool = .fence, .x = 42, .z = 42, .axis = .z, .length = 18 },
        .{ .tool = .fence, .x = 78, .z = 42, .axis = .z, .length = 18 },
    } });
    _ = try placeAdult(s, "edmontosaurus", 50, 48);
    return p;
}

fn penTower(s: *Sim) !void {
    try s.submit(.{ .build = .{ .type = "viewing_tower", .x = 47, .z = 37 } });
    s.time.tick = s.buildings.rows.items[0].ready;
}

test "open-operate holding pen visibility access and eased marks follow a guest at the rail" {
    var p = try penPark();
    defer p.deinit();
    const s = &p.sim;
    const map = &park.world.get().map;
    try checkPen(try measurePen(s, true), 0, 0, 0, 0, 3.15, .visibility);
    try t.expectEqual(0, people.report(s).attraction);
    try s.submit(.{ .edit = &.{.{ .tool = .path, .x = 48, .z = 40, .width = 5 }} });
    try checkPen(try measurePen(s, true), 5, 0, 1, 0.125, 6.9, .access);
    try s.submit(.{ .edit = &.{
        .{ .tool = .path, .x = 42, .z = 40, .width = 6 },
        .{ .tool = .path, .x = 53, .z = 40, .width = 25 },
    } });
    try checkPen(try measurePen(s, true), 23, 0, 1, 0.575, 7.8, .access);
    try s.submit(.{ .edit = &.{.{ .tool = .tree, .x = 42, .z = 43, .width = 36, .depth = 2 }} });
    try checkPen(try measurePen(s, true), 18, 0, 0.5793026, 0.45, 6.077559, .visibility);
    try penTower(s);
    try checkPen(try measurePen(s, true), 18, 1, 0.5793026, 0.65, 6.477559, .visibility);
    try s.submit(.{ .edit = &.{.{ .tool = .clear, .x = 42, .z = 43, .width = 36, .depth = 2 }} });
    // Re-measure without a second boundary, isolating contributions from decay.
    s.time.tick += 1;
    s.visits.exhibits.rows.items[0].watch.total = .{ 100, 10, 10 };
    const poor = try measurePen(s, true);
    try t.expectApproxEqAbs(5.25454545, poor.mark, 0.0001);
    const at = 40 * 128 + 50;
    map.gate[0] = at;
    const adult = @import("../game/visitors/visitor_arrivals.zig").rollSelected(s.catalog.?.data(), &s.economy.?.prices, 1, 3, .{});
    try people.admit(s, &adult, 1);
    try s.population.?.sync(&s.visitors);
    try decisions.prepare(s);
    const party = &s.visits.parties.items[0];
    try move(s, party, at);
    for (0..20) |_| try service.watch(s, party, at, 0, 1);
    try t.expectEqualStrings("Edmontosaurus", guests.favorite(s, party, 0).?);
    const eased = try measurePen(s, false);
    const fresh = try measurePen(s, true);
    try t.expectApproxEqAbs(0.19642857, fresh.visibility, 0.0001);
    try t.expectApproxEqAbs(5.59204545, fresh.mark, 0.0001);
    try t.expectApproxEqAbs(5.37267045, eased.mark, 0.0001);
    try t.expectApproxEqAbs(poor.mark + 0.35 * (fresh.mark - poor.mark), eased.mark, 0.001);
}

fn checkWelfare(s: *Sim, value: f64, count: usize) !void {
    const herd = &s.population.?.herd;
    herd.plans[0].wild.comfort = value;
    herd.plans[1].wild.comfort = value;
    const advice = advisers.list(s, .paula);
    var cards: usize = 0;
    for (advice.items()) |card| if (card.issue == .comfort) {
        try t.expectEqual(1, card.priority);
        try t.expectEqual(3, card.score);
        cards += 1;
    };
    try t.expectEqual(count, cards);
}

test "open-operate company splits and variety change comfort advice and marginal draw" {
    var p = try penPark();
    defer p.deinit();
    const s = &p.sim;
    const herd = &s.population.?.herd;
    try s.submit(.{ .edit = &.{.{ .tool = .path, .x = 42, .z = 40, .width = 36 }} });
    try penTower(s);
    try breeding.advance(s);
    try t.expectApproxEqAbs(0.45, herd.plans[0].wild.comfort, 0.001);
    _ = try placeAdult(s, "edmontosaurus", 68, 48);
    try breeding.advance(s);
    try t.expectApproxEqAbs(0.6, herd.plans[0].wild.comfort, 0.001);
    try checkWelfare(s, 0.35, 0);
    try checkWelfare(s, 0.25, 1);
    try checkWelfare(s, 0.8, 0);
    try s.submit(.{ .edit = &.{.{ .tool = .fence, .x = 60, .z = 42, .axis = .z, .length = 18 }} });
    try breeding.advance(s);
    try t.expectApproxEqAbs(0.45, herd.plans[0].wild.comfort, 0.001);
    const other = herd.kernel.dinoRow(1);
    const center = park.world.get().map.cellCenter(55, 48);
    const saved = other.x;
    other.x = center.x;
    try breeding.advance(s);
    try t.expectApproxEqAbs(0.6, herd.plans[0].wild.comfort, 0.001);
    other.x = saved;
    try s.submit(.{ .edit = &.{.{ .tool = .remove_fence, .x = 60, .z = 42, .axis = .z, .length = 18 }} });
    try checkWelfare(s, 0.8, 0);
    for ([_][2]u16{ .{ 47, 48 }, .{ 53, 48 }, .{ 48, 51 }, .{ 52, 52 }, .{ 67, 48 }, .{ 73, 48 }, .{ 69, 51 }, .{ 72, 52 } }) |cell| _ = try placeAdult(s, "edmontosaurus", cell[0], cell[1]);
    try checkPen(try measurePen(s, true), 36, 1, 1, 1, 8.65, .showing);
    try t.expectApproxEqAbs(10.5429024037, people.report(s).attraction, 0.0001);
    try s.submit(.{ .edit = &.{.{ .tool = .fence, .x = 60, .z = 42, .axis = .z, .length = 18 }} });
    try checkPen(try measurePen(s, true), 26, 1, 1, 0.85, 8.35, .showing);
    try t.expectApproxEqAbs(10.376109375, people.report(s).attraction, 0.0001);
    try checkWelfare(s, 0.25, 2);
    try checkWelfare(s, 0.8, 0);
    const animal = try placeAdult(s, "stegosaurus", 56, 49);
    try checkPen(try measurePen(s, true), 29, 1, 1, 0.925, 8.5, .showing);
    try t.expectApproxEqAbs(12.3184200266 * (1 + rules.variety_bonus), people.report(s).attraction, 0.0001);
    const d = herd.kernel.dinoRow(animal);
    d.growth = 0.1;
    _ = try measurePen(s, true);
    try t.expectApproxEqAbs(11.6766840170 * (1 + rules.variety_bonus), people.report(s).attraction, 0.0001);
    d.growth = 1;
    d.dflags = @floatFromInt(park.animals.DF.DF_SICK);
    _ = try measurePen(s, true);
    try t.expectApproxEqAbs(11.4271200133 * (1 + rules.variety_bonus), people.report(s).attraction, 0.0001);
}

test "open-operate all visitor compositions keep their family names speech appearance and leader after reload" {
    const names = @import("../game/simulation/people_names.zig");
    const speech = @import("../game/advisers/speech.zig");
    const labels = @import("../ui/management/guests_labels.zig");
    const looks = @import("../presentation/people.zig");
    const arrival = @import("../game/visitors/visitor_arrivals.zig");
    const Member = struct {
        identity: names.Name,
        style: looks.Style,
        handle: @import("../game/simulation/entities.zig").Handle,
        tourist: bool,
    };
    var p = try reference.operations();
    defer p.deinit();
    const s = &p.sim;
    var original: [arrival.kinds.len][5]Member = undefined;
    var ids: [arrival.kinds.len]u32 = undefined;
    for (arrival.kinds, 0..) |composition, i| {
        const id = s.visits.stats.sequence + 1;
        ids[i] = id;
        const roll = arrival.rollSelected(s.catalog.?.data(), &s.economy.?.prices, id, @intCast(i), .{});
        try people.admit(s, &roll, id);
        s.visits.stats.sequence = id;
        const party = s.visits.party(id).?;
        try t.expectEqual(composition.kind, party.kind);
        try t.expectEqual(composition.ages.len, party.size);
        for (party.people(), 0..) |*person, j| {
            const name = names.guest(s, party, person);
            const style = looks.guest(s, person.handle.index);
            original[i][j] = .{ .identity = name, .style = style, .handle = person.handle, .tourist = party.tourist };
            try t.expectEqual(composition.ages[j], person.age);
            try t.expectEqual(roll.members[j].variant, style.type_id);
            const male = style.type_id < 4 or style.type_id == 8 or style.type_id == 10;
            try t.expectEqual(roll.members[j].male, male);
            try t.expect(name.first.len > 0 and name.last.len > 0);
            try t.expectEqualDeep(name, speech.speakerName(s, person.handle).?);
            try t.expectEqualDeep(name, labels.name(s, party, person));
            if (j > 0 and party.kind != .friends) {
                try t.expectEqualStrings(original[i][0].identity.last, name.last);
                if (person.age != .child) try t.expect(male != roll.members[0].male);
            } else if (party.kind == .friends) {
                for (original[i][0..j]) |other| try t.expect(!std.mem.eql(u8, other.identity.last, name.last));
            }
        }
    }
    try s.population.?.sync(&s.visitors);
    for (0..2) |pass| {
        if (pass == 1) {
            for (ids, 0..) |id, i| {
                const party = s.visits.party(id).?;
                if (party.size > 1 and party.members[1].age != .child) try s.submit(.{ .remove = original[i][0].handle });
            }
        }
        try p.restart();
        for (ids, 0..) |id, i| {
            const party = s.visits.party(id).?;
            const first: usize = @intFromBool(pass == 1 and arrival.kinds[i].ages.len > 1 and arrival.kinds[i].ages[1] != .child);
            try t.expectEqual(original[i][first].handle, party.leader());
            for (party.people(), 0..) |*person, j| {
                const was = original[i][j + first];
                try t.expectEqual(was.handle, person.handle);
                try t.expectEqual(was.tourist, party.tourist);
                try t.expectEqualDeep(was.identity, speech.speakerName(s, person.handle).?);
                try t.expectEqualDeep(was.identity, labels.name(s, party, person));
                try t.expectEqualDeep(was.style, looks.guest(s, person.handle.index));
            }
        }
    }
}

test {
    _ = @import("../ui/management/roster_routes.zig");
}

fn verifyCrowds(s: *Sim, minimum: usize) !void {
    const m = &park.world.get().map;
    const k = &s.visitors.kernel;
    const side = outings.blocksPerSide();
    k.index(m.n, m.cellSize(), 0.5, 0.12);
    var total: usize = 0;
    for (k.keys[0..k.keys_len]) |cell| {
        var ids = k.cellIds(cell);
        defer ids.deinit();
        try t.expectEqual(k.cellCount(cell), @as(i64, @intCast(ids.items().len)));
        for (ids.items()) |i| {
            const row = k.d[@as(usize, @intCast(i)) * g.ROW ..][0..g.ROW];
            const at = m.cellOf(row[g.SX], row[g.SZ]);
            try t.expectEqual(@as(usize, @intCast(cell)), m.index(at.x, at.z));
            total += 1;
        }
    }
    try t.expect(total >= minimum);
    var expected = k.blocks(@intCast(side), m.cellSize() * outings.block_side);
    defer expected.deinit();
    const grid = try t.allocator.alloc(u16, side * side);
    defer t.allocator.free(grid);
    outings.countBlocks(s, side, grid);
    var occupied: usize = 0;
    for (grid, expected.items()) |a, b| {
        try t.expectEqual(a, b);
        if (a != 0) occupied += 1;
    }
    const hud = @import("../ui/hud/hud.zig");
    const overlay = @import("../ui/hud/overlay_data.zig");
    const Sheet = @import("../ui/hud/overlay_shapes.zig").Sheet;
    var panel = hud.Ui{};
    panel.map.cells = @intCast(m.n);
    var mesh = @import("../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    const sheet = Sheet.viewport(.{ .ui = &panel, .mesh = &mesh, .width = 960, .height = 600 }, 24, 24, 512, @floatFromInt(m.n * 2), .{ 0, 0 }, 1);
    try t.expectEqual(occupied, try overlay.crowds(s, sheet));
}

fn watchedShows(s: *Sim, p: *visitors.Party) void {
    // A passing spectacle can legitimately replace a destination. Start
    // from the ordinary 90 second cool-down after watching the animals.
    const herd = &s.population.?.herd;
    const memory = s.visits.feedback.note(p.leader().index);
    for (0..herd.slots) |slot| {
        if (herd.kernel.d_live[slot] != 0) memory.remember(@intFromFloat(herd.kernel.dinoRow(slot).number), s.time.tick);
    }
}

test "open-operate removing a path and bus stop reroutes a walking family and three more at the curb" {
    var park_fixture = try reference.operations();
    defer park_fixture.deinit();
    const s = &park_fixture.sim;
    const ops = @import("../game/staff/operation_test.zig");
    const start = s.visits.parties.items.len;
    for (0..4) |_| try reference.admitFamily(s);
    var ids: [4]u32 = undefined;
    const from = 28 * 128 + 57;
    const cut = 28 * 128 + 60;
    const to = 28 * 128 + 72;
    const passing = &s.visits.parties.items[start];
    ids[0] = passing.id;
    try move(s, passing, from);
    try decisions.prepare(s);
    s.visits.graph.search(from, .guest);
    try t.expect(@import("../game/visitors/visitors.zig").walkDirect(s, passing, .{ .cell = to }, false));
    for (ids[1..], 1..) |*id, i| id.* = try ops.waitingGroup(s, start + i, 32, 33);
    for (ids) |id| watchedShows(s, s.visits.party(id).?);
    const platform = s.network.stop(32).?.walk;
    const target = s.network.stop(33).?.walk;
    try s.population.?.sync(&s.visitors);
    try verifyCrowds(s, 16);
    try t.expectEqual(12, s.visitors.kernel.cellCount(platform));
    const old_route = s.visitors.kernel.routes[passing.leader().index].left();
    try s.submit(.{ .demolish = 32 });
    try s.submit(.{ .edit = &.{.{ .tool = .remove_path, .x = 60, .z = 28 }} });
    try park_fixture.restart();
    for (0..3) |_| try s.step();
    try t.expect(!park.world.get().map.isPath(60, 28));
    try t.expect(s.network.stop(32) == null);
    const routed = s.visits.party(ids[0]).?;
    try t.expectEqual(to, routed.goal.cell);
    try t.expect(s.visitors.kernel.routes[routed.leader().index].left() > old_route);
    for (ids[1..]) |id| {
        const p = s.visits.party(id).?;
        try t.expect(s.ops.inTransit(id) == null);
        try t.expectEqual(.walking, p.phase);
        try t.expectEqual(target, p.goal.cell);
        try t.expect(s.visitors.kernel.routes[p.leader().index].left() > 0);
    }
    try verifyCrowds(s, 16);
    const replacement = s.buildings.next_id;
    try s.submit(.{ .edit = &.{.{ .tool = .path, .x = 60, .z = 28 }} });
    try s.submit(.{ .build = .{ .type = "bus_stop", .x = 79, .z = 10, .rotation = 1 } });
    try park_fixture.restart();
    for (0..5) |_| try s.step();
    const walker = s.visits.party(ids[0]).?;
    try t.expectEqual(to, walker.goal.cell);
    try t.expect(s.visitors.kernel.routes[walker.leader().index].left() <= old_route);
    try t.expect(s.visits.graph.accepts(cut, .guest));
    try verifyCrowds(s, 16);
    const due = s.buildings.get(replacement).?.ready;
    while (s.time.tick <= due + 15) try s.step();
    try t.expectEqual(platform, s.network.stop(replacement).?.walk);
    for (ids[1..]) |id| {
        const p = s.visits.party(id).?;
        try t.expectEqual(target, p.goal.cell);
        const ride = s.ops.inTransit(id) orelse return error.NoTransferAfterRebuild;
        try t.expect(ride.board == replacement and ride.final == 33);
    }
}

fn setNeeds(p: *visitors.Party, s: *Sim, hunger: f64, thirst: f64) void {
    for (p.people()) |m| {
        const r = m.row(&s.visitors);
        r[g.HUNGER] = hunger;
        r[g.THIRST] = thirst;
        r[g.BLADDER] = 0;
        r[g.ENERGY] = 1;
    }
}

test "open-operate an impulse stop is more likely for families and pays only for the guest who wants it" {
    var f = try reference.operations();
    defer f.deinit();
    const s = &f.sim;
    const index = s.visits.parties.items.len;
    try reference.admitFamily(s);
    const p = &s.visits.parties.items[index];
    s.economy.?.prices.market = .{}; // the usual price is the fair one
    try decisions.prepare(s);
    const food = try reference.lotOf(s, "food_stand");
    const door = s.visits.loads.items[s.buildings.index(food).?].door;
    const price = s.economy.?.prices.price(s.catalog.?.data(), s.buildings.get(food).?.kind);
    try move(s, p, door);
    setNeeds(p, s, 0.3, 0);
    s.visits.graph.search(door, .guest);
    const target = visitors.Plan{ .cell = 28 * 128 + 70 };
    try t.expect(@import("../game/visitors/visitors.zig").walkDirect(s, p, target, false));
    const seed = park.world.get().seed;
    defer park.world.get().seed = seed;
    const trial_count = 1024;
    var stops: [4]usize = @splat(0);
    var chosen: ?visitors.Plan = null;
    for (0..4) |case| {
        for (p.people()) |*m| m.taste = if (case == 0) .nature else .family;
        p.through = s.time.tick + if (case == 2) @as(u64, 47 * HZ) else @as(u64, 120 * HZ);
        p.purse = if (case == 3) 50 * @as(u32, p.size) + price - 1 else p.budget;
        for (0..trial_count) |i| {
            park.world.get().seed = 30000 + i;
            p.next_impulse = 0;
            p.next_detour = 0;
            s.visits.passing.forget(s.allocator, p.id);
            if (try decisions.detour(s, p)) |offer| {
                try t.expectEqual(food, offer.lot);
                try t.expectEqual(s.time.tick + 60 * HZ, p.next_impulse);
                try t.expectEqual(s.time.tick + 3 * HZ, p.next_detour);
                try t.expectEqual(null, try decisions.detour(s, p));
                stops[case] += 1;
                chosen = offer;
            }
        }
    }
    for (stops, [_]f64{ 0.14, 0.21, 0.105, 0 }) |n, rate| try t.expectApproxEqAbs(rate, @as(f64, @floatFromInt(n)) / trial_count, 0.035);
    try t.expectEqual(0, stops[3]);
    try t.expect(stops[1] > stops[0] and stops[0] > stops[2]);
    park.world.get().seed = seed;
    p.purse = p.budget;
    p.interrupted = p.goal;
    p.goal = chosen.?;
    try service.arrived(s, p);
    try decisions.prepare(s);
    try service.serve(s, p, index);
    try t.expectEqual(.serving, p.phase);
    try t.expectEqual(1, p.served);
    try t.expectEqual(p.budget - price, p.purse);
    const id = p.id;
    const due = p.due;
    try f.restart();
    while (s.time.tick <= due + 1) try s.step();
    const back = s.visits.party(id).?;
    try t.expectEqualDeep(target, back.goal);
    try t.expectEqual(.walking, back.phase);
    try t.expectEqual(back.budget - price, back.purse);
}

test "open-operate impatient safari riders give up their place for a restroom and later pay once" {
    var f = try reference.operations();
    defer f.deinit();
    const s = &f.sim;
    const index = s.visits.parties.items.len;
    try reference.admitFamily(s);
    try reference.admitFamily(s);
    try decisions.prepare(s);
    const station = try reference.lotOf(s, "tour_station");
    const door = s.visits.loads.items[s.buildings.index(station).?].door;
    const price = s.economy.?.prices.price(s.catalog.?.data(), s.buildings.get(station).?.kind);
    const first = s.visits.parties.items[index].id;
    const second = first + 1;
    for ([_]u32{ first, second }) |id| {
        const p = s.visits.party(id).?;
        p.through = s.time.tick + 300 * HZ;
        try move(s, p, door);
        setNeeds(p, s, 0, 0);
        p.goal = .{ .cell = door, .service = .tour, .lot = station };
        try service.arrived(s, p);
    }
    // Keep the comparison to the queue and the restroom. The operations
    // fixture otherwise hatches a new animal beside this path mid-return.
    while (s.commands.front() != null) s.commands.discard(s.allocator);
    s.visits.party(first).?.next_impulse = s.visits.party(first).?.through;
    watchedShows(s, s.visits.party(first).?);
    s.visits.party(first).?.members[3].row(&s.visitors)[g.BLADDER] = 0.96;
    try s.step();
    const break_time = s.visits.party(first).?;
    try t.expectEqual(.walking, break_time.phase);
    try t.expectEqual(.bladder, break_time.goal.service);
    try t.expectEqual(station, break_time.interrupted.?.lot);
    try t.expectEqual(break_time.budget, break_time.purse);
    try t.expectEqual(s.time.tick + 8 * HZ, break_time.next_detour);
    try s.step();
    try t.expectEqual(.riding, s.visits.party(second).?.phase);
    try f.restart();
    var resumed = false;
    var waited = false;
    const limit = s.time.tick + 180 * HZ;
    while (s.time.tick < limit) {
        const p = s.visits.party(first).?;
        if (p.goal.lot == station and p.interrupted == null) {
            if (p.phase == .walking) resumed = true;
            if (p.phase == .queuing) waited = true;
            if (p.phase == .riding) break;
        }
        try s.step();
    }
    const back = s.visits.party(first).?;
    try t.expect(resumed and waited);
    try t.expectEqual(.riding, back.phase);
    try t.expectEqual(back.budget - price * back.size, back.purse);
    try t.expect(back.members[3].row(&s.visitors)[g.BLADDER] < 0.4);
}

test "open-operate a crowded near rail loses a long choice and each visitor keeps a different maximum reach" {
    var f = try reference.operations();
    defer f.deinit();
    const s = &f.sim;
    const index = s.visits.parties.items.len;
    try reference.admitFamily(s);
    try decisions.prepare(s);
    const walk = 28 * 128 + 52;
    const near = 28 * 128 + 55;
    const far = 28 * 128 + 74;
    const id = s.visits.parties.items[index].id;
    try move(s, s.visits.party(id).?, walk);
    setNeeds(s.visits.party(id).?, s, 0, 0);
    const limit = s.time.tick + 200 * HZ;
    s.visits.party(id).?.through = limit;
    // Hold sixteen destination samples and proposals fixed. Suppress indoor
    // services so the only tradeoff is between the two stretches of rail.
    const old = s.visits.reachable;
    s.visits.reachable = .empty;
    defer {
        s.visits.reachable.deinit(s.allocator);
        s.visits.reachable = old;
    }
    for (0..8) |_| try s.visits.reachable.appendSlice(s.allocator, &.{ near, far });
    @memset(s.visits.loads.items, .{});
    s.visits.exhibits.cards.clearRetainingCapacity();
    var quiet: usize = 0;
    for (0..64) |_| {
        const first = decisions.choose(s, s.visits.party(id).?).?;
        if (first.cell == near) quiet += 1;
    }
    try t.expect(quiet >= 52);
    const before = people.opinion(s, s.visits.party(id).?, &s.visits.party(id).?.members[0]);
    try t.expectEqual(0, before.parts.crowding);
    // Twelve more groups use the same short reach. The penalty for
    // congestion and the penalty for a busy destination are independent.
    for (0..12) |_| try reference.admitFamily(s);
    for (s.visits.parties.items[index + 1 ..]) |*group| {
        try move(s, group, near);
        setNeeds(group, s, 0, 0);
        service.idle(s, group, 180 * HZ);
    }
    try decisions.prepare(s);
    @memset(s.visits.loads.items, .{});
    const p = s.visits.party(id).?;
    const after = people.opinion(s, p, &p.members[0]);
    try t.expectApproxEqAbs(-0.045, after.parts.crowding, 1e-8);
    try t.expectApproxEqAbs(before.rating - 0.045, after.rating, 1e-8);
    try t.expect(after.parts.reasons & @import("../game/visitors/visitor_mood.zig").flag(.crowded) != 0);
    try t.expectApproxEqAbs(1.2, s.visits.outings.cost(near), 1e-8);
    try t.expectEqual(0, s.visits.outings.cost(far));
    p.choice = 0;
    for (0..64) |_| try t.expectEqual(far, decisions.choose(s, p).?.cell);
    try t.expect(@import("../game/visitors/visitors.zig").walkDirect(s, p, .{ .cell = far }, false));
    p.next_detour = limit;
    const map = &park.world.get().map;
    const entry = map.cellCenter(@mod(p.entrance, 128), @divTrunc(p.entrance, 128));
    var greatest: [4]f64 = @splat(0);
    for (0..700) |_| {
        for (p.people(), 0..) |m, i| {
            _ = s.visitors.kernel.stepOne(m.handle.index, @import("../integration/clock.zig").TICK, @floatFromInt(s.input.graph_version));
            const row = m.row(&s.visitors);
            greatest[i] = @max(greatest[i], @sqrt((row[g.SX] - entry.x) * (row[g.SX] - entry.x) + (row[g.SZ] - entry.z) * (row[g.SZ] - entry.z)));
        }
        _ = outings.notice(s, p);
        if (people.cell(s, p) == far) break;
    }
    try t.expectEqual(far, people.cell(s, p));
    try t.expect(@abs(greatest[1] - greatest[2]) > 0.1);
    try move(s, p, p.entrance);
    _ = outings.notice(s, p);
    for (p.people(), 0..) |m, i| try t.expectApproxEqAbs(greatest[i], s.visits.feedback.note(m.handle.index).reach, 1e-6);
    try people.depart(s, p, false);
    for (greatest, 0..) |distance, i| try t.expectApproxEqAbs(distance, s.visits.feedback.previous(3 - i).reach, 1e-6);
}

fn settleApart(s: *Sim, p: *visitors.Party) !void {
    const first = p.members[0].row(&s.visitors);
    for (p.people()[1..]) |m| {
        const slot = m.row(&s.visitors);
        const dx = slot[g.SX] - first[g.SX];
        const dz = slot[g.SZ] - first[g.SZ];
        const c = @cos(first[g.HEAD]);
        const sn = @sin(first[g.HEAD]);
        try t.expectApproxEqAbs(slot[g.SLOTX], dx * c - dz * sn, 0.07);
        try t.expectApproxEqAbs(slot[g.SLOTZ], dx * sn + dz * c, 0.07);
        if (p.size == 2) try t.expectApproxEqAbs(0.62, slot[g.SLOTX], 0.001);
        if (m.age == .child) try t.expect(slot[g.SLOTZ] <= -0.55);
    }
}

test "open-operate a rail walk passes the opposite family, turns and rejoins companions in line" {
    var f = try reference.operations();
    defer f.deinit();
    const s = &f.sim;
    const start = s.visits.parties.items.len;
    const arrivals = @import("../game/visitors/visitor_arrivals.zig");
    const seq = s.visits.stats.sequence + 1;
    const couple = arrivals.rollSelected(s.catalog.?.data(), &s.economy.?.prices, seq, 0, .{});
    try people.admit(s, &couple, seq);
    s.visits.stats.sequence = seq;
    try reference.admitFamily(s);
    const m = &park.world.get().map;
    const dt = @import("../integration/clock.zig").TICK;
    const k = &s.visitors.kernel;
    const groups = s.visits.parties.items[start..];
    try t.expect(groups[0].size == 2 and groups[1].size == 4);
    try decisions.prepare(s);
    for (groups, [_]i32{ 28 * 128 + 50, 28 * 128 + 75 }, [_]i32{ 18 * 128 + 77, 18 * 128 + 49 }) |*group, at, target| {
        try move(s, group, at);
        s.visits.graph.search(at, .guest);
        try t.expect(@import("../game/visitors/visitors.zig").walkDirect(s, group, .{ .cell = target }, false));
        // Staying on z=28 until the corner is intentional for this route.
        try t.expect(k.routes[group.leader().index].left() >= 30);
    }
    var near = false;
    var pushed = false;
    var arrived: [2]bool = @splat(false);
    var moved: [2]bool = @splat(false);
    var visual_steps: usize = 0;
    var resting: usize = 0;
    for (0..1500) |i| {
        for (groups, 0..) |*group, j| {
            for (group.people(), 0..) |person, l| {
                const event = k.stepOne(person.handle.index, dt, @floatFromInt(s.input.graph_version));
                const row = person.row(&s.visitors);
                try t.expectApproxEqAbs(m.groundY(row[g.SX], row[g.SZ]), row[g.SY], 0.001);
                if (l == 0 and event == g.ARRIVED and !arrived[j]) {
                    arrived[j] = true;
                    people.mode(s, group, if (j == 0) g.S_QUEUE else g.S_PAUSE, 30, false);
                }
                if (l > 0 and row[g.SZ] < 27 * m.cellSize()) moved[j] = true;
            }
        }
        k.index(m.n, m.cellSize(), 0.52, 0.24);
        const one = groups[0].members[0].row(&s.visitors);
        const two = groups[1].members[0].row(&s.visitors);
        if (@abs(one[g.SX] - two[g.SX]) < 0.6 and @abs(one[g.SZ] - two[g.SZ]) < 0.6) near = true;
        for (groups) |*group| {
            for (group.people()) |person| {
                const row = person.row(&s.visitors);
                const visual = @import("../presentation/residents.zig").guestPosition(row, 1).?;
                if (i > 30 and (@abs(row[g.PTX]) > 0.001 or @abs(row[g.PTZ]) > 0.001)) pushed = true;
                try t.expect(@abs(visual[0] - row[g.SX]) <= 0.361 and @abs(visual[2] - row[g.SZ]) <= 0.361);
                visual_steps += 1;
            }
        }
        if (arrived[0] and arrived[1]) resting += 1;
        if (resting >= 60) break;
    }
    try t.expect(near and pushed and moved[0] and moved[1] and resting == 60 and visual_steps > 600);
    try settleApart(s, &groups[0]);
    try settleApart(s, &groups[1]);
}

test "open-operate a guest returning twice to the same room finds only diners, museum visitors or private hotel guests" {
    const rooms = @import("../game/buildings/rooms.zig");
    const owner = @import("../game/player/owner.zig");
    const guest = @import("../presentation/room_guests.zig");
    const residents = @import("../presentation/residents.zig");
    const Service = @import("../integration/catalog.zig").Service;
    const Case = struct { venue: []const u8, service: Service, served: u8 };
    for ([_]Case{
        .{ .venue = "restaurant", .service = .meal, .served = 0b0101 },
        .{ .venue = "resort", .service = .meal, .served = 0b0101 },
        .{ .venue = "resort", .service = .room, .served = 0b1111 },
        .{ .venue = "fossil_museum", .service = .museum, .served = 0b1111 },
    }) |case| {
        var f = try reference.operations();
        defer f.deinit();
        const s = &f.sim;
        const id = try reference.lotOf(s, case.venue);
        const index = s.visits.parties.items.len;
        try reference.admitFamily(s);
        const p = &s.visits.parties.items[index];
        setNeeds(p, s, 0, 0);
        for (p.people(), 0..) |*m, i| {
            m.rating = 1;
            if (i == 0 or i == 2) m.row(&s.visitors)[g.HUNGER] = 0.9;
        }
        try decisions.prepare(s);
        const map = &park.world.get().map;
        const door = s.visits.loads.items[s.buildings.index(id).?].door;
        const pos = map.cellCenter(@mod(door, map.n), @divTrunc(door, map.n));
        try owner.place(s, pos.x, pos.z, 0);
        try rooms.enter(s, id);
        const layout = rooms.current(s).?.layout;
        var state = guest.State{};
        s.time.paused = false;
        try t.expectEqual(0, state.frame(s, layout, 0).len);
        const before = s.economy.?.cash;
        try reference.purchase(s, index, id, case.service);
        try t.expectEqual(case.served, p.served);
        const staying = case.service == .room;
        const price = s.economy.?.cash - before;
        const purse = p.purse;
        const cash = s.economy.?.cash;
        try t.expect(price > 0);
        try t.expectEqual(p.budget - purse, price);
        const paid = s.visits.purchases.at(p.leader().index);
        const arriving = state.frame(s, layout, 0.25);
        try t.expect(arriving.len > 0 and arriving[0].gait[1] > 0);
        if (staying) try t.expect(layout.lift != null);
        for (0..3) |visit| {
            if (visit != 0) try rooms.enter(s, id);
            if (visit == 1) {
                // Emulate an older checkpoint that hid the whole family.
                for (p.people()) |person| {
                    const row = person.row(&s.visitors);
                    row[g.FLAGS] = @floatFromInt(g.int(row[g.FLAGS]) | g.HIDDEN);
                    s.population.?.registry.get(person.handle).?.visible = false;
                }
                try f.restart();
                const migrated = try s.checkpoint(t.allocator);
                defer t.allocator.free(migrated);
                try f.restart();
                const stable = try s.checkpoint(t.allocator);
                defer t.allocator.free(stable);
                try t.expectEqualSlices(u8, migrated, stable);
                state = .{};
            }
            const back = &s.visits.parties.items[index];
            const figures = state.frame(s, rooms.current(s).?.layout, if (visit == 0) 20 else 0);
            try t.expectEqual(@popCount(case.served), state.len);
            try t.expectEqual(if (staying) 0 else state.len, figures.len);
            var mask: u8 = 0;
            for (state.bodies[0..state.len], 0..) |body, seat| {
                try t.expectEqual(case.service, body.service);
                try t.expectEqual(.staying, body.stage);
                for (back.people(), 0..) |member, i| {
                    if (member.handle.eql(body.guest)) mask |= @as(u8, 1) << @intCast(i);
                }
                if (staying) {
                    try t.expectEqual(null, body.slot);
                    try t.expectEqual(state.grid.lift, body.stop);
                } else {
                    for (state.bodies[0..seat]) |previous| try t.expect(previous.slot != body.slot);
                    try t.expectEqual(case.service == .meal, figures[seat].style.look[1] >= 8 * 64);
                    try t.expectEqual(case.service, layout.places[body.slot.?].service);
                }
            }
            try t.expectEqual(case.served, mask);
            for (back.people(), 0..) |member, i| {
                const indoors = case.served & (@as(u8, 1) << @intCast(i)) != 0;
                try t.expectEqual(indoors, residents.guestPosition(member.row(&s.visitors), 1) == null);
                try t.expectEqual(!indoors, s.population.?.registry.get(member.handle).?.visible);
            }
            owner.leaveLot(s);
            try t.expectEqual(0, state.frame(s, layout, 0).len);
            try t.expectEqual(.foot, s.owner.mode);
            try t.expectEqual(purse, back.purse);
            try t.expectEqual(cash, s.economy.?.cash);
            try t.expectEqualDeep(paid, s.visits.purchases.at(back.leader().index));
        }
        const back = &s.visits.parties.items[index];
        service.finish(s, back);
        if (staying) try reference.purchase(s, index, id, .room);
        try t.expectEqual(cash, s.economy.?.cash);
        try t.expectEqual(purse, back.purse);
        try t.expectEqualDeep(paid, s.visits.purchases.at(back.leader().index));
    }
}

// Match tools/comparison/open_operate_family.gd. Pin the arrivals at the
// same ticks so a different route or an impulse purchase can't skew the bill.
test "open-operate a guest family takes the same scheduled meal, rail visit and museum tour as the reference" {
    const arrivals = @import("../game/visitors/visitor_arrivals.zig");
    var f = try penPark();
    defer f.deinit();
    const s = &f.sim;
    const map = &park.world.get().map;
    const at = 40 * 128 + 50;
    try s.submit(.{ .edit = &.{.{ .tool = .path, .x = 42, .z = 40, .width = 36 }} });
    try s.submit(.{ .build = .{ .type = "restaurant", .x = 45, .z = 38 } });
    try s.submit(.{ .build = .{ .type = "fossil_museum", .x = 53, .z = 37 } });
    const diner = try reference.lotOf(s, "restaurant");
    const museum = try reference.lotOf(s, "fossil_museum");
    const now = @max(s.buildings.get(diner).?.ready, s.buildings.get(museum).?.ready);
    s.time.tick = now;
    _ = try measurePen(s, true);
    map.gate[0] = at;
    map.regions_dirty = true;
    map.settle();
    const data = s.catalog.?.data();
    const prices = &s.economy.?.prices;
    prices.market = .{}; // the usual price is the fair one
    try t.expectEqual(300, prices.fee);
    var family = arrivals.rollSelected(data, prices, 1, 2, .{});
    family.purse = 2109;
    const tastes = [_]arrivals.Taste{ .nature, .learner, .family };
    for (family.members[0..family.size], tastes, 0..) |*member, taste, i| {
        member.taste = taste;
        member.hunger = if (i == 1) 0.1 else 0.9;
        member.thirst = 0.2;
        member.bladder = 0.1;
        member.energy = 0.55;
    }
    const gate_cash = s.economy.?.cash;
    try people.admit(s, &family, 1);
    try s.population.?.sync(&s.visitors);
    s.visits.stats.sequence = 1;
    const group = &s.visits.parties.items[0];
    try t.expectEqual(750, s.economy.?.cash - gate_cash);
    try t.expectEqual(2109, group.purse);
    s.time.tick = now + 15;
    try reference.purchase(s, 0, diner, .meal);
    try t.expectEqual(0b101, group.served);
    try t.expectEqual(now + 165, group.due);
    try prices.apply(data, .{ .key = "restaurant", .value = 67 }, 1);
    s.time.tick = group.due;
    service.finish(s, group);
    try t.expectEqual(1989, group.purse);
    for (group.people(), 0..) |member, i| {
        const row = member.row(&s.visitors);
        try t.expectEqual(@as(u32, if (i == 1) 0 else 60), member.spent);
        try t.expectEqual(i != 1, member.mood.used(.meal));
        try t.expectApproxEqAbs(@as(f64, if (i == 1) 0.1 else 0), row[g.HUNGER], 1e-6);
        try t.expectApproxEqAbs(@as(f64, if (i == 1) 0.2 else 0), row[g.THIRST], 1e-6);
        try t.expectApproxEqAbs(@as(f64, if (i == 1) 0.55 else 0.9), row[g.ENERGY], 1e-6);
        try t.expectApproxEqAbs(0.1, row[g.BLADDER], 1e-6);
    }
    try move(s, group, at);
    for (0..7) |step| {
        s.time.tick = now + 180 + step * HZ;
        if (step > 0) try service.watch(s, group, at, 0, 1);
        for (0..3) |i| {
            try t.expectEqual(@intFromBool(step == 6), s.visits.glances.count(group, i));
            if (step == 6) try t.expectEqualStrings("Edmontosaurus", guests.favorite(s, group, i).?);
        }
    }
    s.time.tick = now + 300;
    try reference.purchase(s, 0, museum, .museum);
    try t.expectEqual(0b111, group.served);
    try t.expectEqual(now + 525, group.due);
    try prices.apply(data, .{ .key = "fossil_museum", .value = 37 }, 1);
    s.time.tick = group.due;
    service.finish(s, group);
    try t.expectEqual(1899, group.purse);
    try t.expectEqual(960, s.economy.?.cash - gate_cash);
    for (group.people()) |member| try t.expect(member.mood.used(.museum));
    s.time.tick = now + 540;
    try people.depart(s, group, false);
    try t.expectEqual(3, s.visits.feedback.count);
    for (tastes, [_]u32{ 390, 330, 240 }, 0..) |taste, total, i| {
        const review = s.visits.feedback.previous(2 - i);
        try t.expectEqual(taste, review.taste);
        try t.expectEqual(total, review.ticket + review.spent);
    }
}
