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
    if (s.scenario.id != .none) {
        var buf: [256]u8 = undefined;
        const st = &s.scenario;
        const def = st.definition();
        return e.add("{s}. {s} {s}", .{ def.title, def.goal, @import("../missions/scenario.zig").line(s, &buf) });
    }
    if (s.progress.mode != .park) return e.add("Regular parks earn cash for objectives. This {s} has its own goals.", .{@tagName(s.progress.mode)});
    e.panel = .goals;
    const i = s.progress.next(data) orelse return e.add("All the park objectives are complete.", .{});
    const goal = &data.objectives[i];
    const measure = pg.Report.collect(s).measure(s, std.meta.stringToEnum(pg.Goal, goal.id).?);
    e.add("You've completed {d} of {d} objectives. Next, {s} The reward is ${d}. Progress is {d:.1} of {d:.1} {s}.", .{ @popCount(s.progress.completed), data.objectives.len, goal.text, goal.reward, measure.value, measure.target, measure.unit });
    if (measure.raters_missing != 0) e.add(" We need {d} more reviews.", .{measure.raters_missing});
    var extra: u8 = 0;
    for (data.objectives[i + 1 ..]) |row| {
        const key = std.meta.stringToEnum(pg.Goal, row.id) orelse continue;
        if (s.progress.done(key)) continue;
        e.add(" {s} Reward ${d}.", .{ row.text, row.reward });
        extra += 1;
        if (extra == 2) break;
    }
}

fn weather(s: *const Sim, e: *Exchange) void {
    const w = s.forecast orelse @import("../visitors/visitor_weather.zig").forecast(s);
    const data = s.catalog.?.data();
    e.add("{s}. Day {d} of the {s} season. ", .{ w.kind.label(), w.day, if (w.wet) @as(Text, "wet") else "dry" });
    if (w.warning) |kind| e.add("The forecast warns of a {s}. ", .{kind.label()});
    if (e.intent == .seasons) {
        e.add("The wet and dry seasons each last 12 days. Eaten grass grows back only in the wet season. {s}", .{@as([]const u8, if (w.wet) "It is growing now." else "It waits for the rains.")});
        e.add(" Dinosaurs lay most of their eggs around the start of the rains.", .{});
        return;
    }
    if (w.stormy()) {
        e.add("Guests in the open get soaked. Arrivals are at {d:.0}% of normal. ", .{100 * w.arrivalFactor()});
    } else if (w.warning == null and s.scenario.id == .none and s.economy.?.day < @import("content").rules.first_storm_day) {
        e.add("No storms before day {d}. ", .{@import("content").rules.first_storm_day});
    } else if (w.kind == .cloudy and w.warning == null) {
        e.add("Cloud can turn to rain. Watch for a storm warning. ", .{});
    }
    e.add("The park has {d} storm shelters. Put them along guest paths and check fences and animal welfare after strong winds.", .{s.buildings.count(data, .shelter, s.time.tick)});
}

const scenarios = @import("../missions/scenarios/list.zig");

/// Match an explicit title before the aliases. A ranger on patrol or the
/// needs of a pig in a park should not turn into the mission guide.
pub fn missionId(q: Text, a: *const Analysis) scenarios.Id {
    for (&scenarios.all) |*def| {
        if (std.ascii.findIgnoreCase(q, def.title) != null) return def.id;
    }
    if (a.any("summit mountaintop") or (a.has("flag") and a.any("mountain mission"))) return .summit;
    if (a.any("jessica") or (a.has("stray") and a.any("find mission dart collar"))) return .stray;
    if (a.any("patrol cull") and a.any("mission carnivores")) return .cull;
    if (a.has("reeds") or (a.any("pig hog boar") and a.any("as play playing mission"))) return .pig;
    if ((a.has("turn") and a.has("tables")) or (a.any("rex tyrannosaurus") and a.any("as play playing mission"))) return .rex;
    return .none;
}

fn missions(s: *const Sim, q: advice.Ask, a: *const Analysis, e: *Exchange) void {
    const key = missionId(q.text, a);
    if (a.any("record records times fastest best")) return e.add("Your best times are under Missions on the title screen.", .{});
    if (a.any("save saving retry restart replay pause")) return e.add("Pausing stops the mission clock. To start over, choose Restart mission under Esc or Try again after the result.", .{});
    if (a.any("park island") and a.any("same affect change own")) return e.add("Each mission has its own island. Your park stays as you left it.", .{});
    if (key != .none) {
        const def = if (s.scenario.id == key) s.scenario.definition() else key.definition().*;
        e.add("{s}. {s}", .{ def.title, def.goal });
        if ((key == .pig or key == .rex) and a.any("drink thirsty water thirst")) {
            e.add(" Stand still beside a freshwater pond.", .{});
            if (q.labels) |k| e.add(" Press {s} to drink.", .{k.sip});
            return;
        }
        if ((key == .pig or key == .rex) and a.any("eat feed food hungry forage")) {
            if (key == .pig) e.add(" On land, stand by a fruit tree, grass or a carcass.", .{}) else e.add(" Stand still by a carcass.", .{});
            if (q.labels) |k| e.add(" Press {s} to eat.", .{k.eat});
            return;
        }
        if (key == .pig or key == .rex) {
            if (q.labels) |k| e.add(" Use {s} to switch views, {s} to walk or run and {s} to call.", .{ k.view, k.run, k.use });
        } else e.add(" {s}", .{def.brief});
        return;
    }
    if (a.has("animal") and a.any("eat drink")) {
        if (a.has("drink")) {
            e.add("Stand still beside a freshwater pond.", .{});
            if (q.labels) |k| e.add(" Press {s} to drink.", .{k.sip});
        } else {
            e.add("Stand still by a carcass. A hog can also root in grass or eat from a fruit tree.", .{});
            if (q.labels) |k| e.add(" Press {s} to eat.", .{k.eat});
        }
        return;
    }
    e.add("Under Missions on the title screen, choose ", .{});
    var first = true;
    for (&scenarios.all) |*def| {
        if (!first) e.add(", ", .{});
        e.add("{s}", .{def.title});
        first = false;
    }
    e.add(". You play a Tyrannosaurus in The Tables Turn and a feral hog in A Day in the Reeds. Watch health, food and water in both.", .{});
}

fn survival(q: advice.Ask, a: *const Analysis, e: *Exchange) void {
    const supplies = @import("../survival/camp_supplies.zig");
    if (a.any("drink drinking water thirst thirsty refill canteen")) {
        e.add("Stand beside a freshwater pond. Seawater won't quench thirst.", .{});
        if (q.labels) |k| e.add(" Press {s} to drink and refill your canteen. It holds {d} sips. Press {s} for a sip.", .{ k.use, supplies.water_max, k.sip });
    } else if (a.any("sleep shelter cot cabin locker rest")) {
        e.add("Build a cabin on clear, level ground for a safe place to sleep and store supplies.", .{});
        if (q.labels) |k| e.add(" Open your inventory with {s}. Press {s} to enter, use the locker or sleep on the cot.", .{ k.inventory, k.use });
    } else if (a.any("fire campfire cold wet warmth warm")) {
        e.add("Build a campfire on dry ground. Stay close for warmth.", .{});
        if (q.labels) |k| e.add(" Open your inventory with {s}. Press {s} at the fire to cook meat or add wood.", .{ k.inventory, k.use });
    } else if (a.any("food eating eat hunger hungry meat cook fruit forage")) {
        e.add("Forage fruit from low branches or cook meat at a campfire. Eating raw meat risks illness.", .{});
        if (q.labels) |k| e.add(" Press {s} to forage, take meat from a carcass or cook it at a fire. Press {s} to eat.", .{ k.use, k.eat });
    } else {
        e.add("Find fresh water first. Gather fruit and supplies, then build a campfire and cabin on dry ground before nightfall.", .{});
        if (q.labels) |k| e.add(" Use {s} to go on foot and {s} to open your inventory.", .{ k.walk_mode, k.inventory });
    }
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
        .how_controls => {
            const data = s.catalog.?.data();
            if (a.has("giant") and a.any("tree trees")) return e.add("Choose Giant Trees under Terrain and right-click to plant one for ${d}.", .{data.settings.cost_giant_tree});
            if (a.any("bollard bollards")) return e.add("Choose Employees Only under Paths and right-drag along a path. Bollards cost $150 per tile.", .{});
            if (a.any("move moving relocate")) if (e.topic(.building)) |entry| {
                const i = @import("../buildings/building_records.zig").typeIndex(data, entry.key.text()) catch return controls(a, e, q.labels);
                const cost = @import("../economy/economy.zig").moveCost(data, i);
                return e.add("Moving the {s} costs ${d}. Select it and choose Move, then choose a clear site.", .{ data.buildings[i].name, cost });
            };
            controls(a, e, q.labels);
        },
        .how_save => {
            if (a.any("sandbox free cheats")) return e.add("Press Esc and open Sandbox for grants or to unlock park development. The game keeps your original park separate.", .{});
            e.add("Esc opens the menu. The Game tab saves and loads parks.", .{});
            if (q.labels) |k| e.add(" {s} saves a quick save and {s} loads it.", .{ k.quick_save, k.quick_load });
        },
        .reserve => {
            if (a.any("water pond lake drink thirsty")) return e.add("Reserve animals need fresh water. Dig a pond inland. Even a narrow connection to the sea makes the water too salty.", .{});
            if (a.any("track chart graph deaths births ecosystem population")) return e.add("Open Animals for births, deaths and herds. Ecosystem compares species over time.", .{});
            if (a.any("stock spawn place release species buy unlock") or e.topic(.species) != null) return e.add("In a reserve every species is free from the start. Pick one under Herbivores or Carnivores and right-click dry ground to release an adult.", .{});
            e.add("Choose Nature Reserve at setup. Animals find food, form herds and breed without paying guests or park finances. Use the wildlife list to follow an animal.", .{});
        },
        .survival => survival(q, a, e),
        .missions => missions(s, q, a, e),
        .help => e.add("Ask me about profit, ticket prices, guest complaints, staff or a building. Try \"Which dinosaurs are sick?\" or \"How do I hatch a Triceratops?\" I can follow a dinosaur by name or number.", .{}),
        .other => e.add("I'm not sure what you mean. Try the name of a building or dinosaur, or ask what needs attention first.", .{}),
        else => unreachable,
    }
}
