//! Dave resolves the subject first, so a follow-up can use a stable animal
//! number or the same shopping list even when the denoted park has changed.
const std = @import("std");
const questions = @import("questions.zig");
const advice = @import("advisers.zig");
const economy = @import("../economy/economy.zig");
const Simulation = @import("../simulation/simulation.zig").Simulation;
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
    if (e.topics[0] == null and (a.has("cost") or a.has("much"))) {
        if (questions.priceAlias(e.question.text(), s.catalog.?.data())) |id| e.include(.building, id, 1);
    }
    if (s.advisers.replies[0]) |*previous| {
        const count = a.has("many") and a.has("have") and a.rest().len <= 6 and !a.any("guests visitors staff buildings dinosaurs animals");
        if (e.topics[0] == null and (a.any("she shes her he hes him his they their them it its those these that this") or count)) {
            e.topics = previous.topics;
            if (!count) e.animal = previous.animal;
            if (count and previous.topic(.species) != null) e.intent = .dinos;
        } else if (e.topics[0]) |topic| {
            if ((a.rest().len == 0 or (a.rest().len <= 3 and a.any("and about instead"))) and previous.topic(topic.kind) != null) e.intent = previous.intent;
        }
    }
}

fn brief(s: *const Simulation, e: *Exchange) void {
    const cards = advice.list(s, e.role);
    if (cards.len == 0) {
        e.add("Nothing urgent at the moment. We have {d} guests and {d} dinosaurs on display.", .{ s.visits.count(), @import("../visitors/visitor_people.zig").report(s).displayed });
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
    const guide = @import("dave_guide.zig");
    const animals = @import("dave_animals.zig");
    // A literal nickname still wins over a one-word request for a joke.
    if (std.ascii.eqlIgnoreCase(q.text, "joke") and animals.identify(s, &a, &e)) return e;
    if (guide.quip(s, &a, &e)) return e;
    subject(s, &a, &e);
    if (animals.identify(s, &a, &e)) return e;
    if (e.topic(.species) != null) {
        if (a.any("loose escaped") and !a.any("fences fence prevent stop")) {
            e.intent = .loose;
        } else if (a.any("sick ill thirsty hungry injured unhappy sleeping") or (a.has("enough") and a.any("food water eat"))) {
            e.intent = .dino_health;
        } else if (a.any("breed breeding nest nests laying")) {
            e.intent = .breeding;
        } else if (a.any("dig digs fossils site sites")) {
            e.intent = .digs;
        } else if (a.any("hatch incubate genome dna egg eggs afford unlock price cost costs") or (a.has("much") and !a.any("food space water room"))) {
            e.intent = .genome;
        } else if (a.any("compare lifespan") or (a.has("long") and a.any("live lives"))) {
            e.intent = .species_info;
        } else if (a.any("share together eat eats diet food feeds feed pen space lonely alone companions company social group habitat")) {
            e.intent = .how_care;
        } else if (e.intent == .other) e.intent = .dinos;
    }
    if (e.topic(.building) != null and e.topic(.species) == null) {
        if (a.any("interior inside enter indoors doorway leave exit") or (a.has("get") and a.has("out"))) {
            e.intent = .interiors;
        } else if (a.any("income receipts revenue takings sales earned profits profit losses losing") or (a.any("make made bring brought earn") and a.any("much money yesterday today"))) {
            e.intent = .income;
        } else if (a.any("charge charges charging prices pricing menu overpriced") and !a.any("build buy afford unlock")) {
            e.intent = .prices;
        } else if (a.any("afford costs cost price upkeep buy") and !a.any("ticket charge worth unlock")) {
            e.intent = .building_info;
        } else if (a.any("unlock research")) {
            e.intent = .unlock;
        } else if (a.has("what") and a.has("does") and a.has("do")) {
            e.intent = .building_info;
        } else if (a.any("nearest where have closest find built")) {
            e.intent = .buildings;
        } else if (a.any("patrol theft guarded protected")) {
            e.intent = .security;
        } else if (e.intent == .other) e.intent = .building_info;
    }
    if (animals.sterilization(&a)) e.intent = .breeding;
    if (a.any("loose escaped") and a.any("animals dinosaurs dinos") and !a.any("fences fence prevent stop")) e.intent = .loose;
    if (a.any("reopen close shut") and a.has("park") and !a.any("tickets money cost")) e.intent = .building_info;
    if (a.any("recruit hiring") and a.any("cleaners guards rangers mechanics staff")) e.intent = .how_staff;
    if (a.has("payroll") and a.any("who whos")) e.intent = .staff;
    if (a.has("security") and a.any("guards guard") and a.any("jobs work theft")) e.intent = .security;
    if (a.has("advice") and a.any("me give") or (a.has("emergency") and a.has("have"))) e.intent = .urgent;
    if (a.any("make earn") and a.any("million dollars money") and !a.any("today yesterday sales") and e.topics[0] == null) e.intent = .how_money;
    if (a.has("pasture") and a.any("seasons year grow")) e.intent = .seasons;
    if (a.any("campaign campaigns mascot billboards billboard publicity marketing headlines launch announcement")) e.intent = .marketing;
    if (a.any("guests visitors") and a.any("see hidden viewing") and a.any("animals dinosaurs dinos")) e.intent = .how_excite;
    if (a.has("reserve") and a.any("nature animals stocking pond census")) e.intent = .reserve;
    if (a.has("survival") or a.any("canteen campfire")) e.intent = .survival;
    if (a.any("mission missions") or guide.missionId(q.text, &a) != .none or (a.has("as") and (a.has("play") or (a.has("animal") and a.any("eat drink"))))) e.intent = .missions;
    if (a.any("fence fences fencing") and a.has("security") and a.any("high dinosaur dinosaurs species")) e.intent = .how_fences;
    if (a.any("sell selling sale") and e.topic(.building) == null) e.intent = .how_sell;

    const field = e.intent == .missions or e.intent == .survival;
    if (!field and (a.any("quicksave quickload autosave") or (a.any("save load saving loading") and a.any("how key keys button quick")) or (a.has("money") and a.has("free")))) {
        e.intent = .how_save;
    } else if (!field and (a.any("minimap key keys controls shortcut hotkey") or (a.any("how which what") and (a.has("pause") or (a.has("walk") and !a.any("guest guests visitor visitors dinosaur dinosaurs staff worker employee far distance")) or (a.has("map") and a.any("toggle open show")))))) {
        e.intent = .how_controls;
    }

    if (!field and ((a.has("giant") and a.any("tree trees")) or a.any("bollard bollards") or
        (e.topic(.building) != null and a.any("move relocate moving") and a.any("price cost much")))) e.intent = .how_controls;

    switch (e.intent) {
        .hello, .who => e.add("Hello, I'm Dave, your park manager. Ask about guests, money, animals or a building. Paula handles the science.", .{}),
        .thanks => e.add("You're welcome. I'll keep an eye on the park.", .{}),
        .urgent => brief(s, &e),
        .dinos, .species_info, .dino_health, .loose, .how_care, .breeding => animals.answer(s, &a, &e),
        .money, .costs, .income, .how_money, .fee, .prices, .buildings, .building_info, .broken, .security, .interiors, .fences, .gates, .how_fences, .buses, .staff, .how_staff, .lodges => @import("dave_park.zig").answer(s, q, &a, &e),
        .guests, .rating, .complaints, .praise, .needs, .how_needs, .how_rating, .how_excite, .scenery, .safety, .how_medical, .litter, .crowding, .marketing => @import("dave_guests.zig").answer(s, &a, &e),
        .genome, .research, .digs, .how_newdinos, .unlock => @import("paula.zig").answer(s, &a, &e),
        .goals, .weather, .seasons, .how_storms, .how_sell, .how_controls, .how_save, .reserve, .survival, .missions, .help, .other => guide.answer(s, q, &a, &e),
    }
    return e;
}
