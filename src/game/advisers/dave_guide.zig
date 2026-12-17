//! Dave's help and asides. No voice line consumes a park random draw.
const std = @import("std");
const Sim = @import("../simulation/simulation.zig").Simulation;
const advice = @import("advisers.zig");
const pg = @import("../progression/progress.zig");
const Analysis = @import("questions.zig").Analysis;
const Exchange = advice.Exchange;
const Text = []const u8;

const jokes = [_]Text{
    "Why did the raptor cross the road? The ranger forgot to shut the gate.",
    "The fossils asked for a raise. I told them they had already been promoted to senior staff.",
    "The Stegosaurus sent back its dinner. It already had a full set of plates.",
    "A dinosaur walked into the gift shop. We're still waiting for a quote on the new door.",
};

pub fn quip(s: *const Sim, a: *const Analysis, e: *Exchange) bool {
    const q = e.question.text();
    if (a.any("named called")) return false;
    const last = if (s.advisers.replies[0]) |*old| old.quip else 0;
    if (a.any("joke jokes pun funny") or (last != 0 and a.any("another again more"))) {
        const i = if (last > 0) last % jokes.len else 0;
        e.quip = @intCast(i + 1);
        e.answer.add(jokes[i]);
    } else if (std.ascii.findIgnoreCase(q, "haiku") != null or a.any("poem poetry")) {
        e.add("Rain on the tin roof\nAn egg rocks in the warm dark\nOne more mouth to feed", .{});
    } else if (a.any("lottery jackpot")) {
        e.add("If I knew the winning numbers, we'd already have a second hatchery.", .{});
    } else if (a.any("million billion") and a.has("count")) {
        e.add("I'll stop at {d}. That's how many living dinosaurs I have to count before lunch.", .{pg.Report.collect(s).alive});
    } else if (a.has("time") and a.any("travel machine")) {
        e.add("A time machine? Paula gets the same effect with a shovel and a Fossil Lab.", .{});
    } else if (a.any("ai chatbot") and a.any("are you is")) {
        e.add("I'm Dave, the park manager. I use a small local model to recognize questions, then check this park's records. I can make mistakes.", .{});
    } else return false;
    e.intent = .other;
    return true;
}

fn objective(s: *const Sim, e: *Exchange) void {
    const data = s.catalog.?.data();
    if (s.progress.mode != .park) return e.add("Regular parks earn cash for objectives. This {s} has its own goals.", .{@tagName(s.progress.mode)});
    const i = s.progress.next(data) orelse return e.add("All the park objectives are complete.", .{});
    const goal = &data.objectives[i];
    const measure = pg.Report.collect(s).measure(s, std.meta.stringToEnum(pg.Goal, goal.id).?);
    e.add("You've completed {d} of {d} objectives. Next, {s} The reward is ${d}. Progress is {d:.1} of {d:.1} {s}.", .{ @popCount(s.progress.completed), data.objectives.len, goal.text, goal.reward, measure.value, measure.target, measure.unit });
    if (measure.raters_missing != 0) e.add(" We need {d} more reviews.", .{measure.raters_missing});
}

fn weather(s: *const Sim, e: *Exchange) void {
    const w = s.forecast orelse @import("../visitors/visitor_weather.zig").forecast(s);
    const data = s.catalog.?.data();
    e.add("{s}. Day {d} of the {s} season. ", .{ w.kind.label(), w.day, if (w.wet) @as(Text, "wet") else "dry" });
    if (w.warning) |kind| e.add("The forecast warns of a {s}. ", .{kind.label()});
    if (e.intent == .seasons) {
        e.add("The wet and dry seasons each last 12 days. The wet season favors grass and the dry season slows its growth. Today's growth rate is {d:.0}% of normal.", .{w.rate * 100});
        return;
    }
    if (w.stormy()) e.add("Arrivals are at {d:.0}% of normal. ", .{100 * w.arrivalFactor()});
    e.add("The park has {d} storm shelters. Put them along guest paths and check fences and animal welfare after strong winds.", .{s.buildings.count(data, .shelter, s.time.tick)});
}

fn missions(a: *const Analysis, e: *Exchange) void {
    if (a.any("drink thirsty water")) return e.add("As a pig or dinosaur, approach a freshwater pond to drink. Ocean water won't help.", .{});
    if (a.any("eat feed food hungry")) return e.add("In The Tables Turn you control a Tyrannosaurus. Catch prey and feed at the carcass. In A Day in the Reeds the pig can forage around trees.", .{});
    if (a.any("record records times fastest best")) return e.add("Mission records belong to the player profile. Check the mission list on the title screen for your best times.", .{});
    e.add("Choose Missions on the title screen. Each mission sets a goal and records your finishing time. The Tables Turn puts you in control of a Tyrannosaurus. A Day in the Reeds asks you to survive one day as a pig.", .{});
}

pub fn answer(s: *const Sim, a: *const Analysis, e: *Exchange) void {
    switch (e.intent) {
        .goals => objective(s, e),
        .weather, .seasons, .how_storms => weather(s, e),
        .how_sell => {
            e.panel = .dinosaurs;
            e.add("Choose a living animal or a waiting hatchling in Dinosaurs, then Sell. A sale returns {d:.0}% of the egg price.", .{100 * s.catalog.?.data().settings.sale_share});
            if (e.topic(.species)) |t| if (s.catalog.?.data().speciesById(t.key.text())) |sp| e.add(" A {s} brings ${d}.", .{ sp.name, @import("../economy/economy.zig").salePrice(s.catalog.?.data(), sp.cost) });
        },
        .how_controls => e.add("Open the menu and choose Controls to check or change keys. By default WASD moves, Q and E turn, Tab switches to walking, M opens the map, Space pauses and 1, 2, 3 set speed.", .{}),
        .how_save => e.add("Open the menu with Esc and choose Save or Load. The default quick save is F5 and quick load is F9. Check Controls for your current bindings.", .{}),
        .reserve => e.add("A nature reserve is a living island. Animals find food, form herds and breed without paying guests or park finances. Choose a reserve at setup and use the wildlife list to follow an animal.", .{}),
        .survival => {
            if (a.any("drink water thirst")) e.add("Look for a freshwater pond. Sea water won't quench thirst.", .{}) else if (a.any("food eating eat hunger")) e.add("Forage fruit from low branches or cook meat at a campfire. Eating raw meat risks illness.", .{}) else e.add("Find fresh water first. Forage at fruit trees, gather supplies and build a campfire and shelter on dry ground before nightfall.", .{});
        },
        .missions => missions(a, e),
        .help => e.add("Ask me about profit, ticket prices, guest complaints, staff or a building. Try \"Which dinosaurs are sick?\" or \"How do I hatch a Triceratops?\" I can follow a dinosaur by name or number.", .{}),
        .other => e.add("I'm not sure what you mean. Try the name of a building or dinosaur, or ask what needs attention first.", .{}),
        else => unreachable,
    }
}
