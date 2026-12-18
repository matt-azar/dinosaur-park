//! Dave's help and asides. No voice line consumes a park random draw.
const std = @import("std");
const Sim = @import("../simulation/simulation.zig").Simulation;
const advice = @import("advisers.zig");
const pg = @import("../progression/progress.zig");
const Analysis = @import("questions.zig").Analysis;
const Exchange = advice.Exchange;
const Text = []const u8;

pub const quip = @import("dave_asides.zig").quip;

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

fn controls(a: *const Analysis, e: *Exchange, labels: ?*const advice.Labels) void {
    const k = labels orelse return e.add("Open Controls under Esc for the keys that move the camera, switch to walking, show the map and change game speed.", .{});
    if (a.any("walk walking explore foot person drive")) return e.add("Press {s} to walk the park yourself, and {s} again to come back. {s} switches between third and first person. {s} {s} {s} {s} to move, {s} to walk or run, {s} to talk or use what you're facing, {s} beside a vehicle to drive it.", .{ k.walk_mode, k.walk_mode, k.view, k.forward, k.left, k.back, k.right, k.run, k.use, k.drive });
    if (a.any("minimap map")) return e.add("Press {s} to toggle the minimap. Click a spot on it to move the camera.", .{k.map});
    if (a.any("camera zoom pan tilt")) return e.add("Drag with the left button to move the view. Hold Ctrl or Alt and drag, or drag with the middle button, to turn it. The wheel zooms. {s} {s} {s} {s} also move it, {s} and {s} turn it. Click the minimap ({s}) to jump.", .{ k.forward, k.left, k.back, k.right, k.turn_left, k.turn_right, k.map });
    if (a.any("pause pauses speed fast slow time")) return e.add("{s} pauses. {s}, {s} and {s} set normal, double and four times speed. The buttons are top right.", .{ k.pause, k.speed_1, k.speed_2, k.speed_3 });
    if (a.any("delete remove demolish bulldoze")) return e.add("Pick Bulldoze ({s}) and right-click what you want gone. The wheel sets the brush size.", .{k.tool_bulldoze});
    if (a.any("pond ponds lake water")) return e.add("Pick Dig Pond ({s}) and right-click inside the enclosure. The wheel sets its size.", .{k.tool_pond});
    if (a.any("raise lower flatten level terrain ground land hills")) return e.add("{s} raises ground, {s} lowers it and {s} levels it. Right-click to use the tool and turn the wheel for the brush size.", .{ k.tool_raise, k.tool_lower, k.tool_flatten });
    if (a.any("rotate spin turn")) return e.add("While placing a building, {s} turns it a quarter turn.", .{k.rotate});
    e.add("Open Controls under Esc to check or change keys. {s} {s} {s} {s} move, {s} and {s} turn, {s} switches to walking, {s} opens the map, {s} opens Park Manager, {s} pauses and {s}, {s}, {s} set speed.", .{ k.forward, k.left, k.back, k.right, k.turn_left, k.turn_right, k.walk_mode, k.map, k.advice, k.pause, k.speed_1, k.speed_2, k.speed_3 });
}

pub fn answer(s: *const Sim, q: advice.Ask, a: *const Analysis, e: *Exchange) void {
    switch (e.intent) {
        .goals => objective(s, e),
        .weather, .seasons, .how_storms => weather(s, e),
        .how_sell => {
            e.panel = .dinosaurs;
            e.add("Choose a living animal or a waiting hatchling in Dinosaurs, then Sell. A sale returns {d:.0}% of the egg price.", .{100 * s.catalog.?.data().settings.sale_share});
            if (e.topic(.species)) |t| if (s.catalog.?.data().speciesById(t.key.text())) |sp| e.add(" A {s} brings ${d}.", .{ sp.name, @import("../economy/economy.zig").salePrice(s.catalog.?.data(), sp.cost) });
        },
        .how_controls => controls(a, e, q.labels),
        .how_save => {
            if (a.any("sandbox free cheats")) return e.add("Press Esc and open Sandbox for grants or to unlock park development. The game keeps your original park separate.", .{});
            e.add("Esc opens the menu. The Game tab saves and loads parks.", .{});
            if (q.labels) |k| e.add(" {s} saves a quick save and {s} loads it.", .{ k.quick_save, k.quick_load });
        },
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
