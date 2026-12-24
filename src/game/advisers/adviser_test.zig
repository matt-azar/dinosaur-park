//! Replay the shipping manager questions against a generated, paid park.
//! The model and park are the same ones used by the command line and viewer.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const advice = @import("advisers.zig");
const answer = @import("dave.zig").answer;
const Sim = @import("../simulation/simulation.zig").Simulation;
const HZ = @import("../../integration/clock.zig").HZ;
const Text = []const u8;
const buildings = @import("../buildings/building_records.zig");

const Park = struct {
    bytes: []u8,
    sim: Sim,

    fn init() !Park {
        var dir = try std.Io.Dir.cwd().openDir(t.io, "assets/dave", .{});
        defer dir.close(t.io);
        try advice.load(t.allocator, t.io, dir);
        errdefer advice.unload();
        var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
        defer catalog.deinit();
        errdefer park.world.shutdown();
        const bytes = (try @import("../../world/island.zig").createMode(t.allocator, &catalog, 12345, 128, .park)).bytes;
        errdefer t.allocator.free(bytes);
        return .{ .bytes = bytes, .sim = try Sim.init(try @import("../../saves/format.zig").Capture.parse(bytes), t.allocator) };
    }

    fn deinit(p: *Park) void {
        p.sim.deinit();
        t.allocator.free(p.bytes);
        park.world.shutdown();
        advice.unload();
    }

    fn place(p: *Park, id: Text, x: u16, z: u16) !u32 {
        const s = &p.sim;
        const data = s.catalog.?.data();
        const lot = try s.buildings.add(t.allocator, data, try buildings.typeIndex(data, id), .{ .x = x, .z = z }, 0);
        s.time.tick = @max(s.time.tick, s.buildings.get(lot).?.ready);
        return lot;
    }

    fn ask(p: *Park, q: Text) !*const advice.Exchange {
        try p.sim.submit(.{ .adviser = .{ .ask = .{ .text = q } } });
        return &p.sim.advisers.replies[0].?;
    }
};

fn contains(text: Text, want: Text) !void {
    errdefer std.debug.print("Expected {s} in {s}\n", .{ want, text });
    try t.expect(std.mem.find(u8, text, want) != null);
}

test "research-story Dave recognizes an entire arithmetic question and leaves park numbers alone" {
    var p = try Park.init();
    defer p.deinit();
    const initial = try p.sim.digest(t.allocator);
    for ([_][2]Text{
        .{ "What's 2+2?", "4. It's nice" },
        .{ "How much is 13 × 12?", "156. It's nice" },
        .{ "Dave, what’s 54 divided by 6?", "9. It's nice" },
        .{ "Calculate 3−7", "-4. It's nice" },
        .{ "Solve 999999 times 999999", "999998000001. It's nice" },
        .{ "1 / 0", "calculator" },
        .{ "8 ÷ 3", "fractions" },
    }) |pair| {
        const e = try answer(&p.sim, .{ .text = pair[0] });
        try contains(e.answer.text(), pair[1]);
        try t.expect(e.intent == .other and e.target.kind == .none and e.panel == null and e.animal == 0);
    }
    for ([_]Text{ "2+2+3", "1000000 / 2", "2 x 3 food stands", "dinosaur #12-4", "12.5 + 3" }) |q| {
        const e = try answer(&p.sim, .{ .text = q });
        try t.expect(std.mem.find(u8, e.answer.text(), "holds still") == null);
    }
    try t.expectEqual(initial, try p.sim.digest(t.allocator));
}

test "research-story Dave cycles seven jokes through reload and recognizes price complaints" {
    var p = try Park.init();
    defer p.deinit();
    const s = &p.sim;
    try contains((try p.ask("Tell me a joke about trikes")).answer.text(), "hole punch");
    try contains((try p.ask("Tell me a joke about T. rex")).answer.text(), "Put it in writing");
    const first = (try p.ask("Tell me a joke about raptors")).answer;
    try contains(first.text(), "Both sides");
    var saved = std.Io.Writer.Allocating.init(t.allocator);
    defer saved.deinit();
    try s.advisers.write(&saved.writer);
    s.advisers = try advice.State.restore(saved.written(), s.catalog.?.data(), s.time.tick);
    var heard: [7]bool = @splat(false);
    heard[0] = true;
    for (0..6) |_| {
        const e = try p.ask("Another one, please");
        try t.expect(e.quip >= 1 and e.quip <= heard.len and !heard[e.quip - 1]);
        heard[e.quip - 1] = true;
    }
    try t.expectEqualStrings(first.text(), (try p.ask("One more")).answer.text());
    const complaint = try p.ask("Are the ticket prices a joke?");
    try t.expect(complaint.quip == 0 and complaint.intent == .fee);
    try t.expectEqual(0, (try p.ask("One more")).quip);
}

test "research-story Dave knows which counters serve customers from the path" {
    var p = try Park.init();
    defer p.deinit();
    for ([_]Text{ "Does a food stand have an interior?", "Can I go inside a drinks stand?" }) |q| {
        const e = try p.ask(q);
        try contains(e.answer.text(), "path");
        try t.expect(e.intent == .interiors);
    }
    try contains((try p.ask("Can I enter a restaurant?")).answer.text(), "doorway");
}

test "research-story closed parks retain the established review interval" {
    var p = try Park.init();
    defer p.deinit();
    const s = &p.sim;
    s.time.tick = 4 * HZ;
    try advice.advance(s);
    try t.expectEqual(s.time.tick, s.advisers.reviewed);
    _ = try p.place("entrance", 32, 64);
    try t.expect(!s.buildings.open);
    const prior = s.time.tick;
    _ = try advice.apply(s, .review, 0);
    s.time.tick += 45 * HZ - 1;
    try advice.advance(s);
    try t.expectEqual(prior, s.advisers.reviewed);
    s.time.tick += 1;
    try advice.advance(s);
    try t.expectEqual(s.time.tick, s.advisers.reviewed);
}

test "research-story Paula recommends individual hatchlings after opening" {
    var p = try Park.init();
    defer p.deinit();
    const s = &p.sim;
    _ = try p.place("hatchery", 34, 44);
    _ = try p.place("entrance", 32, 64);
    s.buildings.open = true;
    s.buildings.waiting[0] = 2;
    const paula = advice.list(s, .paula);
    for (paula.items()) |*card| {
        if (std.mem.find(u8, card.line.text(), "Edmontosaurus hatchlings") != null) {
            try contains(card.line.text(), "2");
            try t.expectEqual(2, card.priority);
            return;
        }
    }
    return error.NoReleaseAdvice;
}

test "research-story adviser score breaks ties before seven items and actions expire" {
    const state = advice.State{};
    var cards = advice.List{ .role = .dave, .state = &state, .tick = 0 };
    for (0..8) |i| cards.scored(.price, @intCast(i), 2, @floatFromInt(i), .{}, .none, 0, "price", .{});
    cards.add(.close, 0, 3, .{}, .close, 0, "close", .{});
    try t.expectEqual(7, cards.len);
    try t.expect(cards.cards[0].issue == .close);
    try t.expectEqual(7, cards.cards[1].key);
    try t.expectEqual(2, cards.cards[6].key);

    const counsel = @import("../../ui/management/counsel.zig");
    var ui = counsel.Ui{};
    var p = try Park.init();
    defer p.deinit();
    const s = &p.sim;
    _ = try p.place("hatchery", 34, 44);
    _ = try p.place("entrance", 32, 64);
    s.buildings.open = true;
    const cash = s.economy.?.cash;
    const before = advice.list(s, .paula);
    const egg = for (before.items()) |*item| {
        if (item.action == .incubate) break item;
    } else return error.NoHatchAdvice;
    const buy = counsel.Action{ .accept = counsel.Offer.from(egg) };
    s.economy.?.cash = egg.cost + 9999;
    try t.expectError(error.AdviceExpired, counsel.click(&ui, s, buy));
    s.economy.?.cash = cash;
    _ = try counsel.click(&ui, s, buy);
    try t.expectEqual(cash - egg.cost, s.economy.?.cash);
    try t.expectError(error.AdviceExpired, counsel.click(&ui, s, buy));
    s.time.tick += buildings.incubation(s.catalog.?.data());
    try @import("../buildings/construction.zig").tick(s);
    const after = advice.list(s, .paula);
    const release = for (after.items()) |*item| {
        if (item.action == .release) break item;
    } else return error.NoReleaseAdvice;
    const place = counsel.Action{ .accept = counsel.Offer.from(release) };
    const effect = try counsel.click(&ui, s, place);
    try t.expect(effect == .release and effect.release == egg.action.incubate);
    try t.expectEqual(1, s.buildings.waiting[effect.release]);
    try t.expectEqual(cash - egg.cost, s.economy.?.cash);
    try s.submit(.{ .sell_hatchling = .{ .species = s.catalog.?.data().species[effect.release].id } });
    const after_sale = s.economy.?.cash;
    try t.expectError(error.AdviceExpired, counsel.click(&ui, s, place));
    try t.expectEqual(after_sale, s.economy.?.cash);
}

test "research-story guest walking distance and high security fencing keep their subjects" {
    var p = try Park.init();
    defer p.deinit();
    const guest = try p.ask("How far will a guest walk in a day?");
    try t.expect(guest.intent == .how_needs);
    try contains(guest.answer.text(), "90 m");
    const fence = try p.ask("Which dinosaurs need the high security fence?");
    try t.expect(fence.intent == .how_fences);
    for ([_]Text{ "Brachiosaurus", "Spinosaurus", "Tyrannosaurus", "$180" }) |word| try contains(fence.answer.text(), word);
    const guard = try p.ask("Do we need more security guards to stop theft?");
    try t.expect(guard.intent == .security or guard.intent == .staff);
}

test "research-story Dave gives the goal for each mission and distinguishes reserve water" {
    var p = try Park.init();
    defer p.deinit();
    for (&@import("../missions/scenarios/list.zig").all) |*def| {
        var q: [96]u8 = undefined;
        const e = try p.ask(try std.fmt.bufPrint(&q, "How do I play {s}?", .{def.title}));
        try contains(e.answer.text(), def.goal);
        try t.expect(e.intent == .missions);
    }
    try contains((try p.ask("Where can animals drink in a nature reserve?")).answer.text(), "too salty");
    try contains((try p.ask("Where do I find water in survival?")).answer.text(), "pond");
}

test "research-story Dave recovers abbreviated prices and totals mixed purchases without selecting a tool" {
    var p = try Park.init();
    defer p.deinit();
    const s = &p.sim;
    s.economy.?.cash = 28123;
    const short = try p.ask("How much does a vwng twr cost?");
    try contains(short.answer.text(), "Viewing Tower costs $9000");
    const towers = try p.ask("Can we afford two viewing towers and a hatchery?");
    try contains(towers.answer.text(), "$28000");
    try contains(towers.answer.text(), "$123 left");
    try t.expect(towers.target.kind == .none);
    const dinosaurs = try p.ask("How much for two trikes and three raptors?");
    try t.expectEqual(.paula, dinosaurs.role);
    try contains(dinosaurs.answer.text(), "$30000");
    try contains(dinosaurs.answer.text(), "$27000");
    try contains(dinosaurs.answer.text(), "$57000");
    try contains(dinosaurs.answer.text(), "$28877 short");
    try t.expect(dinosaurs.target.kind == .none);
    try t.expectEqual(28123, s.economy.?.cash);
    try contains((try p.ask("How much does it cost to move the maintenance workshop?")).answer.text(), "$1250");
    try contains((try p.ask("How much are giant trees?")).answer.text(), "$150");
    try contains((try p.ask("How do I put up bollards?")).answer.text(), "$150");
}

test "research-story Dave keeps the last three exchanges through a reload and resolves chained questions" {
    var p = try Park.init();
    defer p.deinit();
    const s = &p.sim;
    _ = try p.ask("Do we have a viewing tower?");
    var saved = std.Io.Writer.Allocating.init(t.allocator);
    defer saved.deinit();
    try s.advisers.write(&saved.writer);
    s.advisers = try advice.State.restore(saved.written(), s.catalog.?.data(), s.time.tick);
    try contains((try p.ask("What does it cost?")).answer.text(), "$9000");
    try contains((try p.ask("How do I unlock it?")).answer.text(), "Viewing Tower");
    const changed = try p.ask("And the fossil lab?");
    errdefer for (&s.advisers.replies) |*row| {
        if (row.*) |*item| std.debug.print("{s} [{s}] {s}\n", .{ item.question.text(), @tagName(item.intent), item.answer.text() });
    };
    try t.expect(changed.intent == .unlock and changed.role == .dave);
    try contains(changed.answer.text(), "Fossil Lab");
    try t.expectEqual(3, s.advisers.replies.len);
    try t.expectEqualStrings("What does it cost?", s.advisers.replies[2].?.question.text());
    _ = try p.ask("What is a spinosaurus?");
    try contains((try p.ask("What does it eat?")).answer.text(), "fish");
    try contains((try p.ask("And the trikes?")).answer.text(), "Herbivore Feeder");
    try contains((try p.ask("How many do we have?")).answer.text(), "Triceratops");
    _ = try p.ask("How much cash do we have?");
    const switched = try p.ask("What does it eat?");
    try t.expect(switched.topic(.species) == null);
}

test "research-story Dave distinguishes company, security, guest closure and emergencies" {
    var p = try Park.init();
    defer p.deinit();
    for ([_][2]Text{
        .{ "How much does it cost to spay a triceratops?", "$750" },
        .{ "How much food for 2 raptors?", "6 kg" },
        .{ "How much food is needed for 5 trikes?", "950 kg" },
        .{ "Can I keep trikes and raptors together?", "Keep them apart" },
        .{ "Will a stego get lonely on its own?", "alone" },
        .{ "What does the Viewing Tower do?", "viewing range" },
        .{ "How many security posts do we have?", "Security Post" },
        .{ "How do I get the security guards to do their jobs?", "Security Post" },
        .{ "How do you recruit more cleaners?", "Cleaning Hut" },
        .{ "How do I eat as an animal?", "carcass" },
        .{ "Does pasture grow slower at certain times of year?", "season" },
    }) |row| {
        errdefer std.debug.print("Prompt {s}\n", .{row[0]});
        const reply = try answer(&p.sim, .{ .text = row[0] });
        try contains(reply.answer.text(), row[1]);
    }
    try t.expect((try p.ask("Can you give me some advice?")).intent == .urgent);
    try t.expect((try p.ask("Do we have an emergency?")).intent == .urgent);
    try t.expect((try p.ask("Who's on the payroll?")).intent == .staff);
    try t.expect((try p.ask("Can you tell me which of my dinosaurs are loose?")).intent == .loose);
    const closing = try p.ask("How do I close the park to guests?");
    try t.expect(closing.panel == .report);
    try contains(closing.answer.text(), "Park & Tickets");
    p.sim.story.flags.rachel = true;
    p.sim.story.stage = 4;
    try contains((try p.ask("How do I reopen the park?")).answer.text(), "Moby");
}

test {
    _ = @import("adviser_survey_test.zig");
}

fn running() !Park {
    var dir = try std.Io.Dir.cwd().openDir(t.io, "assets/dave", .{});
    defer dir.close(t.io);
    try advice.load(t.allocator, t.io, dir);
    errdefer advice.unload();
    const p = try @import("../missions/story_comparison_test.zig").opened();
    return .{ .bytes = p.bytes, .sim = p.sim };
}

test "research-story Dave separates nicknames, animal numbers and bus numbers" {
    var p = try running();
    defer p.deinit();
    const herd = &p.sim.population.?.herd;
    const w = &herd.plans[0].wild;
    @memcpy(w.name[0..8], "Old Blue");
    w.name_len = 8;
    try t.expectEqual(1, herd.kernel.dinoRow(0).number);
    const reply = try p.ask("Show me Old Blue");
    try contains(reply.answer.text(), "health");
    try t.expectEqual(1, reply.animal);
    try t.expect(reply.target.kind == .animal and reply.target.id == 1);
    try contains((try p.ask("What does Old Blue eat?")).answer.text(), "kg a day");
    try contains((try p.ask("Show me dinosaur #1")).answer.text(), "Old Blue");
    try contains((try p.ask("How is #1's pen?")).answer.text(), "Cover is");
    w.from_nest = true;
    w.mother = 72;
    w.sire = 104;
    w.breeding = .hungry;
    const facts = (try p.ask("Why can't #1 breed?")).answer.text();
    try contains(facts, "Improve the food");
    try contains(facts, "mother is #72 and sire #104");
    try contains(facts, "No active nest");
    const second = &herd.plans[1].wild;
    @memcpy(second.name[0..8], w.label());
    second.name_len = 8;
    const both = try p.ask("Show me Old Blue");
    try t.expect(both.target.kind == .none and both.animal == 0);
    try contains(both.answer.text(), "Show me #1");
    try contains(both.answer.text(), "Show me #2");
    for ([_]Text{ "Show me bus #1", "Show me guest #1", "Show me 2 dinosaur eggs" }) |q| {
        try t.expectEqual(0, (try p.ask(q)).animal);
    }
    try contains((try p.ask("Show me Tyrannosaurus #1")).answer.text(), "Check the number");
}

test "research-story Dave reads reviews, live casualties, and the open clinic list" {
    var p = try running();
    defer p.deinit();
    const s = &p.sim;
    @import("adviser_survey_test.zig").reviews(s, .expensive, 8);
    try contains((try p.ask("Why is our rating only 3.4 stars?")).answer.text(), "2.50 stars");
    try contains((try p.ask("What do the visitors love most about the place?")).answer.text(), "42 praised dinosaurs");
    try contains((try p.ask("What are people moaning about?")).answer.text(), "8 mention the ticket price");
    try contains((try p.ask("How is our reputation?")).answer.text(), "Reputation is");
    try contains((try p.ask("Has anyone been killed?")).answer.text(), "No guest has been killed");
    var detail: [96]u8 = undefined;
    try contains((try p.ask("How many guests do we have?")).answer.text(), try std.fmt.bufPrint(&detail, "{d} guests are here now", .{s.visits.count()}));
    @import("adviser_survey_test.zig").reviews(s, .crowded, 10);
    for (s.visits.feedback.reviews[0..50]) |*entry| {
        entry.parts.crowding = -0.04;
        entry.parts.dinosaurs = 0.45;
        entry.parts.amenities = 0.2;
        entry.parts.value = 0.1;
    }
    const busy = try p.ask("Is it too crowded in here?");
    try contains(busy.answer.text(), "20% of recent guests");
    try contains(busy.answer.text(), "per path tile");
    try contains(busy.answer.text(), "32 m square");
    try t.expect(busy.target.kind == .cell and busy.advice != 0);
    try t.expectEqual(.paths, advice.find(s, busy.advice).?.action);
    const medical = @import("../staff/dispatch_medical.zig");
    const first = s.visits.parties.items[0].members[0].handle;
    const second = s.visits.parties.items[1].members[0].handle;
    try t.expect(try medical.emergency(s, first, .fall));
    try t.expect(try medical.fatality(s, second));
    const danger = (try p.ask("Has anyone been killed?")).answer.text();
    try contains(danger, "One guest has died");
    try contains(danger, "1 open case.");
}

test "research-story Dave shows three outstanding objectives and reports the actual weather" {
    var p = try Park.init();
    defer p.deinit();
    const s = &p.sim;
    const objectives = s.catalog.?.data().objectives;
    const reply = try p.ask("What are my objectives?");
    try contains(reply.answer.text(), "0 of 12 objectives");
    try t.expectEqual(.goals, reply.panel.?);
    for (objectives[0..3]) |row| try contains(reply.answer.text(), row.text);
    try t.expect(std.mem.find(u8, reply.answer.text(), objectives[3].text) == null);
    const storm = "Is there a storm on the way?";
    try contains((try p.ask(storm)).answer.text(), "No storms before day 2");
    const weather = @import("../../world/weather.zig");
    s.economy.?.day = 5;
    s.forecast = weather.at(12345, 2020 * HZ, 0, 480 * HZ);
    try contains((try p.ask(storm)).answer.text(), "forecast warns");
    s.forecast = weather.at(12345, 2040 * HZ, 0, 480 * HZ);
    try contains((try p.ask(storm)).answer.text(), "soaked");
    try contains((try p.ask(storm)).answer.text(), "55%");
}

test "research-story Paula reports departures, working labs, DNA and moving egg counts" {
    var p = try Park.init();
    defer p.deinit();
    const s = &p.sim;
    _ = try p.place("fossil_lab", 32, 38);
    _ = try p.place("hatchery", 48, 38);
    try s.submit(.{ .expedition = "ashfall" });
    try s.submit(.{ .study = "survey_kestrel" });
    const team = try p.ask("When is the dig team due back?");
    try t.expectEqual(.paula, team.role);
    try contains(team.answer.text(), "Ashfall Badlands");
    try contains(team.answer.text(), "1 of 2 dig teams are free");
    try contains(team.answer.text(), "Completed expeditions: 0. Fossils waiting: 0.");
    try contains((try p.ask("What are the labs working on at the moment?")).answer.text(), "Survey Kestrel Ridge");
    try s.submit(.{ .incubate = .{ .species = "edmontosaurus" } });
    const q = "How many Edmontosaurus eggs are waiting?";
    const egg = try p.ask(q);
    try t.expect(egg.role == .paula and egg.panel == .dinosaurs);
    try contains(egg.answer.text(), "1 egg incubating and 0 hatchlings waiting");
    s.time.tick += 450;
    try @import("../buildings/construction.zig").tick(s);
    try contains((try p.ask(q)).answer.text(), "0 eggs incubating and 1 hatchling waiting");
    s.research.?.r.species[4].genome = 0.5004;
    try contains((try p.ask("How far along is the Stegosaurus genome?")).answer.text(), "50%");
}

test "research-story Dave follows live receipts and the moved outlet, and quotes a second gate" {
    var p = try running();
    defer p.deinit();
    const s = &p.sim;
    const client = @import("../../tests/open_operate_test.zig");
    const index = s.visits.parties.items.len;
    const food = try client.lotOf(s, "food_stand");
    try client.admitFamily(s);
    const party = &s.visits.parties.items[index];
    for (party.people()) |member| member.row(&s.visitors)[park.guests.HUNGER] = 0.9;
    try client.purchase(s, index, food, .hunger);
    @import("../visitors/visitor_service.zig").finish(s, party);
    const amount = s.visits.receipts(food).?.today().income;
    try t.expect(amount > 0);
    var number: [64]u8 = undefined;
    const receipt = try std.fmt.bufPrint(&number, "sales totaled ${d}", .{amount});
    const takings = "How much did the food stand make today?";
    try contains((try p.ask(takings)).answer.text(), receipt);
    const where = advice.Ask{ .text = "Where is the nearest food stand?", .x = 101, .z = 54 };
    const before = try answer(s, where);
    try t.expect(before.target.kind == .building and before.target.id == food);
    const old = before.target.position(s).?;
    try s.submit(.{ .relocate = .{ .id = food, .x = 62, .z = 17, .rotation = 1 } });
    const after = try answer(s, where);
    try t.expectEqual(before.target, after.target);
    try t.expect(!std.meta.eql(old, after.target.position(s).?));
    try contains((try p.ask(takings)).answer.text(), receipt);
    try contains((try p.ask("How much does a second entrance cost?")).answer.text(), "$200000");
    const data = s.catalog.?.data();
    const def = data.buildings[try buildings.typeIndex(data, "souvenir_shop")];
    const check = "Is the gift shop overpriced?";
    // Dave can't tell a fair price before guest services has studied it.
    const vague = (try p.ask(check)).answer;
    try contains(vague.text(), "Postcards $8. ");
    try t.expect(std.mem.indexOf(u8, vague.text(), "fair $") == null);
    s.economy.?.prices.market = .{};
    s.economy.?.studies.learn(.{ .subject = try buildings.typeIndex(data, "souvenir_shop"), .day = 1 });
    try contains((try p.ask(check)).answer.text(), "Postcards $8 (fair)");
    var key: [128]u8 = undefined;
    const book = &s.economy.?;
    try book.prices.apply(data, .{ .key = try std.fmt.bufPrint(&key, "{s}/{s}", .{ def.id, def.items[0].id }), .value = 4 }, book.day);
    try contains((try p.ask(check)).answer.text(), "Postcards $4 (fair $8)");
}
