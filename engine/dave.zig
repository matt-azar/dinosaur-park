//! Dave resolves the subject first, so a follow-up can use a stable animal
//! number or the same shopping list even when the denoted park has changed.
const std = @import("std");
const questions = @import("questions.zig");
const advice = @import("advisers.zig");
const economy = @import("economy.zig");
const Simulation = @import("simulation.zig").Simulation;
const Analysis = questions.Analysis;
const Intent = questions.Intent;
const Exchange = advice.Exchange;
const Text = []const u8;

fn quantity(words: []const Text) u32 {
    var n = words.len;
    while (n > 0) {
        n -= 1;
        const word = words[n];
        if (std.mem.eql(u8, word, "more") or std.mem.eql(u8, word, "new")) continue;
        for ([_]Text{ "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve" }, 1..) |item, i| {
            if (std.mem.eql(u8, word, item)) return @intCast(i);
        }
        if (word.len <= 6) return std.fmt.parseInt(u32, word, 10) catch 1;
        break;
    }
    return 1;
}

fn rules(a: *const Analysis) Intent {
    if (a.any("hello hi hey")) return .hello;
    if (a.any("thanks thank")) return .thanks;
    if (a.any("yesterday profit money balance debt cash")) return .money;
    if (a.any("complaints worst unhappy")) return .complaints;
    if (a.any("guests visitors")) return .guests;
    if (a.any("ratings stars rating")) return .rating;
    if (a.any("marketing mascot campaign campaigns")) return .marketing;
    if (a.any("loose escaped")) return .loose;
    if (a.any("sick hungry thirsty injured")) return .dino_health;
    if (a.any("hatch genome dna")) return .genome;
    if (a.any("excavate dig fossil fossils")) return .digs;
    if (a.any("lab research unlock")) return .research;
    if (a.any("trikes raptors dinosaur dinosaurs dinos")) return .dinos;
    if (a.any("employee staff hire")) return .staff;
    if (a.any("urgent priority first next help")) return .urgent;
    if (a.any("gate fee admission ticket")) return .fee;
    if (a.any("price cost prices costs buy afford")) return .costs;
    if (a.any("buildings nearby nearest where")) return .buildings;
    return .other;
}

fn subject(s: *const Simulation, a: *const Analysis, e: *Exchange) void {
    var offset: usize = 0;
    for (a.names()) |n| {
        e.include(n.kind, n.key, quantity(a.rest()[offset..n.at]));
        offset = n.at;
    }
    if (!questions.loaded()) {
        const data = s.catalog.?.data();
        for (a.all(), 0..) |word, i| {
            const qty = quantity(a.all()[0..i]);
            for (data.species) |sp| if (std.ascii.eqlIgnoreCase(word, sp.name)) {
                e.include(.species, sp.id, qty);
            };
            if (std.mem.eql(u8, word, "trikes")) e.include(.species, "triceratops", qty);
            if (std.mem.eql(u8, word, "raptors")) e.include(.species, "deinonychus", qty);
        }
        for (data.buildings) |b| if (std.ascii.findIgnoreCase(e.question.text(), b.name) != null) {
            e.include(.building, b.id, 1);
        };
    }
    if (s.advisers.replies[0]) |*previous| {
        if (e.topics[0] == null and a.any("she shes her he hes him his they their them it its those these that this")) {
            e.topics = previous.topics;
            e.animal = previous.animal;
        } else if (e.topics[0]) |topic| {
            if ((a.rest().len == 0 or (a.rest().len <= 3 and a.any("and about instead"))) and previous.topic(topic.kind) != null) e.intent = previous.intent;
        }
    }
}

fn brief(s: *const Simulation, e: *Exchange) void {
    const cards = advice.list(s, e.role);
    if (cards.len == 0) {
        e.add("Nothing urgent at the moment. We have {d} guests and {d} dinosaurs on display.", .{ s.visits.count(), @import("visitor_people.zig").report(s).displayed });
        return;
    }
    const item = &cards.cards[0];
    e.target = item.target;
    e.advice = item.id();
    e.answer.add(item.line.text());
}

pub fn answer(s: *const Simulation, q: advice.Ask) !Exchange {
    try (advice.Request{ .ask = q }).validate();
    if (s.catalog == null or s.economy == null or s.population == null) return error.GeneratedParkRequired;
    var a = Analysis{};
    a.read(q.text);
    var e = Exchange{ .tick = s.time.tick, .intent = if (!questions.loaded()) rules(&a) else if (a.confidence < a.threshold or a.known == 0) .other else a.intent, .confidence = a.confidence };
    e.question.set(q.text);
    subject(s, &a, &e);
    const animals = @import("dave_animals.zig");
    if (animals.identify(s, &a, &e)) return e;
    if (e.topic(.species) != null) {
        if (a.any("sick ill thirsty hungry injured loose unhappy sleeping")) e.intent = .dino_health else if (a.any("breed breeding nest nests laying")) e.intent = .breeding else if (a.any("dig digs fossils site sites")) e.intent = .digs else if (a.any("hatch incubate genome dna egg eggs afford unlock")) e.intent = .genome else if (a.any("compare share together eat diet food feeds feed lifespan group pen fencing") or (a.any("long live") and a.has("how"))) e.intent = .species_info else if (e.intent == .other) e.intent = .dinos;
    }
    const ledger = &s.economy.?;
    switch (e.intent) {
        .hello, .who => e.add("Hello, I'm Dave, your park manager. Ask about guests, money, animals or a building. Paula handles the science.", .{}),
        .thanks => e.add("You're welcome. I'll keep an eye on the park.", .{}),
        .urgent => brief(s, &e),
        .dinos, .species_info, .dino_health, .loose, .how_care, .breeding => animals.answer(s, &a, &e),
        .money, .costs, .income => {
            e.panel = .finance;
            const rows = ledger.history.rows();
            const yesterday = a.any("yesterday last");
            if (yesterday and rows.len == 0) e.add("The first day has not closed. We have ${d} in cash.", .{ledger.cash}) else {
                const totals = if (yesterday) &rows[rows.len - 1].totals else if (a.any("lifetime ever total")) &ledger.lifetime else &ledger.today;
                e.add("{s} income was ${d} and operating profit was ${d}. Cash changed by ${d}. We have ${d} now and owe ${d}.", .{ if (yesterday) @as(Text, "Yesterday's") else if (totals == &ledger.today) @as(Text, "Today's") else "Total", totals.income(), totals.profit(), totals.net(), ledger.cash, ledger.debt });
            }
        },
        .guests, .fee => {
            const d = @import("visitor_people.zig").report(s);
            e.panel = .feedback;
            e.add("The gate is {s}. We have {d} guests, room for about {d} and {d} animals on display. Adult admission is ${d}.", .{ if (s.buildings.open) @as(Text, "open") else "closed", s.visits.count(), d.cap, d.displayed, ledger.prices.fee });
        },
        .staff, .lodges => {
            const bill = economy.projected(s);
            e.panel = .staff;
            e.add("We employ {d} people at ${d} a day. {d} live on the island and {d} commute for ${d} a day.", .{ bill.employees, bill.salaries, bill.lodged, bill.commuters, bill.transport });
        },
        .genome, .research, .digs, .how_newdinos, .unlock => @import("paula.zig").answer(s, &a, &e),
        else => e.add("Try asking what we earned yesterday, how many guests are here or what needs attention first.", .{}),
    }
    return e;
}
