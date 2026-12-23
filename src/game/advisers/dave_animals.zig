//! Direct animal questions bind to a dinosaur number. A saved answer can
//! point to a renamed animal without confusing a reused kernel slot.
const std = @import("std");
const park = @import("park");
const sp = park.spatial;
const wildlife = @import("../wildlife/wildlife.zig");
const exhibits = @import("../visitors/exhibits.zig");
const eco = @import("../dinosaurs/ecology.zig");
const advice = @import("advisers.zig");
const rules = @import("content").rules;
const Sim = @import("../simulation/simulation.zig").Simulation;
const Species = @import("../../integration/catalog.zig").Species;
const Dino = park.animals.Dino;
const Analysis = @import("questions.zig").Analysis;
const Exchange = advice.Exchange;
const Text = []const u8;
const eq = std.mem.eql;
const Focus = enum { all, sick, hungry, thirsty, injured, unhappy, loose, sleeping, dry, old, unwell, dead, male, female };

fn focus(a: *const Analysis, fallback: Focus) Focus {
    if (a.any("loose escaped escapes")) return .loose;
    if (a.any("sick ill disease")) return .sick;
    if (a.any("thirsty dehydrated")) return .thirsty;
    if (a.any("hungry starving underfed")) return .hungry;
    if (a.any("unhappy uncomfortable")) return .unhappy;
    if (a.any("injured hurt wounds")) return .injured;
    if (a.has("water") and a.any("without no lack")) return .dry;
    if (a.any("asleep sleeping")) return .sleeping;
    if (a.any("dead died carcasses")) return .dead;
    if (a.any("female females")) return .female;
    if (a.any("male males")) return .male;
    if (a.any("elderly")) return .old;
    return fallback;
}

fn sick(d: *const Dino) bool {
    return @as(u32, @intFromFloat(d.dflags)) & park.animals.DF.DF_SICK != 0;
}

fn serial(d: *const Dino) u32 {
    return @intFromFloat(d.number);
}

fn nicknameAt(q: Text, key: Text) ?usize {
    var rest = q;
    while (std.ascii.findIgnoreCase(rest, key)) |i| {
        const after = i + key.len;
        if ((i == 0 or !std.ascii.isAlphanumeric(rest[i - 1])) and (after == rest.len or !std.ascii.isAlphanumeric(rest[after]))) return q.len - rest.len + i;
        rest = rest[after..];
    }
    return null;
}

// Dave._animal_query distinguishes a serial from a quantity or a route
// number. Keep the digits in "#7's pen" separate from the possessive.
fn numbered(a: *const Analysis, text: Text) ?u32 {
    const animal = a.any("dino dinosaur animal");
    if (std.mem.findScalar(u8, text, '#')) |index| {
        if (std.mem.findScalar(u8, text[index + 1 ..], '#') != null) return null;
        var before = Analysis{};
        before.split(text[0..index]);
        if (before.count != 0) {
            const last = before.all()[before.count - 1];
            for ([_]Text{ "bus", "line", "route", "guest", "visitor", "gate", "exhibit", "mission", "room", "slot", "pen" }) |other| {
                if (eq(u8, last, other)) return null;
            }
        }
        if (!animal) for (a.names()) |name| {
            if (name.kind != .species) return null;
        };
        const body = std.mem.trimStart(u8, text[index + 1 ..], " ");
        var len: usize = 0;
        while (len < body.len and std.ascii.isDigit(body[len])) len += 1;
        if (len == 0 or len > 9 or (len < body.len and std.ascii.isAlphanumeric(body[len]))) return null;
        return std.fmt.parseInt(u32, body[0..len], 10) catch null;
    }
    if (!animal or std.mem.findScalar(u8, text, '%') != null) return null;
    var found: ?u32 = null;
    for (a.all(), 0..) |word, i| {
        if (word.len > 9 or word.len == 0 or !std.ascii.isDigit(word[0])) continue;
        const n = std.fmt.parseInt(u32, word, 10) catch continue;
        if (i == 0 or found != null) return null;
        const prev = a.all()[i - 1];
        if (!eq(u8, prev, "dinosaur") and !eq(u8, prev, "dino") and !eq(u8, prev, "animal") and !eq(u8, prev, "number")) return null;
        found = n;
    }
    return found;
}

pub fn identify(s: *const Sim, a: *const Analysis, e: *Exchange) bool {
    const named = a.any("named called");
    const text = e.question.text();
    if (numbered(a, text)) |n| {
        e.animal = n;
        e.topics = @splat(null);
        return individual(s, a, e);
    }
    const herd = &s.population.?.herd;
    if (named or e.topics[0] == null) {
        var match: ?u32 = null;
        var second: ?u32 = null;
        var offset: usize = 0;
        var longest: usize = 0;
        for (herd.kernel.d_live, 0..) |live, i| {
            if (live == 0) continue;
            const d = herd.kernel.dinoRow(i);
            const label = herd.plans[i].wild.label();
            if (label.len == 0 or label.len < longest or d.has(sp.DEAD | sp.GONE)) continue;
            const at = nicknameAt(text, label) orelse continue;
            if (label.len == longest) {
                if (second == null) second = serial(d);
                continue;
            }
            match = serial(d);
            second = null;
            offset = at;
            longest = label.len;
        }
        if (second) |other| {
            e.add("More than one dinosaur has that name. Ask by number, like “Show me #{d}” or “Show me #{d}”.", .{ match.?, other });
            e.panel = .dinosaurs;
            return true;
        }
        if (match) |n| {
            e.animal = n;
            e.topics = @splat(null);
            // “Old Blue” by itself is not an age question.
            var line = e.question;
            @memset(line.bytes[offset..][0..longest], ' ');
            var request = Analysis{};
            request.read(line.text());
            return individual(s, &request, e);
        }
        if (named and a.any("dino dinosaur animal")) {
            e.add("I couldn't find a dinosaur by that name. Try the number in Dinosaurs.", .{});
            e.panel = .dinosaurs;
            return true;
        }
    }
    if (e.animal != 0) return individual(s, a, e);
    return false;
}

fn animalLabel(e: *Exchange, species: *const Species, d: *const Dino, w: *const eco.Bio) void {
    if (w.name_len > 0) e.add("{s}, ", .{w.label()});
    e.add("{s} #{d}", .{ species.name, serial(d) });
}

fn point(e: *Exchange, d: *const Dino) void {
    e.target = .{ .kind = .animal, .id = serial(d) };
}

fn recommendation(s: *const Sim, e: *Exchange) void {
    if (e.target.kind != .animal) return;
    const items = advice.list(s, .dave);
    for (items.items()) |*item| {
        if (item.target.kind != .animal or item.target.id != e.target.id) continue;
        if (item.issue != .escape and item.issue != .close and item.issue != .fence and item.issue != .illness and item.issue != .thirst and item.issue != .hunger) continue;
        e.advice = item.id();
        e.add(" {s}", .{item.line.text()});
        return;
    }
}

fn daily(plan: *const @import("../dinosaurs/dinos.zig").Plan, d: *const Dino) f64 {
    return plan.food_kg * (0.25 + 0.75 * d.growth);
}

fn breeding(s: *const Sim, e: *Exchange, d: *const Dino, p: *const @import("../dinosaurs/dinos.zig").Plan) void {
    const w = &p.wild;
    e.add(" is {s} and {d:.0}% grown.", .{ if (d.has(sp.MALE)) @as(Text, "male") else "female", d.growth * 100 });
    if (w.sterile) e.add(" It has been sterilized.", .{}) else {
        const reason: Text = switch (w.breeding) {
            .ready => "It can lay eggs when the breeding interval passes.",
            .sterile => "It cannot breed.",
            .immature => "It must reach maturity first.",
            .outside => "Release it inside a fenced pen.",
            .old => "It is past breeding age.",
            .hungry => "Improve the food supply and access to water.",
            .thin => "It has fed poorly for days. It needs several days of good food first.",
            .injured => "It needs to regain its health first.",
            .comfort => "Improve its comfort above 35% first.",
            .subordinate => "The oldest female in this group has breeding priority.",
            .unmated => "There is no mature male in her group.",
            .neutered => "All mature males in her group have been neutered.",
            .mate_far => "Her mate is too far away to breed.",
            .contested => "A rival of her kind is on her ground. One of them has to leave first.",
            .capacity => "The island is at its animal limit.",
            .crowded => "The enclosure needs more room for young.",
            .asleep => "It must be awake on dry land.",
            .scouting => "She is ready and looking for high, steep ground to nest on.",
            .male => "Males can sire young. Check the female to see what's holding up a nest.",
        };
        e.add(" {s}", .{reason});
        if (w.breeding == .ready) e.add(" About {d:.1} days remain if conditions hold.", .{@import("../dinosaurs/condition.zig").layDays(&s.population.?.herd, p, s.time.tick)});
    }
    var found = false;
    for (s.population.?.herd.ecology.nests.items) |nest| {
        if (nest.mother != serial(d) and nest.sire != serial(d)) continue;
        if (!found) e.target = .{ .kind = .cell, .id = nest.cell };
        found = true;
        e.add(" Nest #{d} has {d} eggs and about {d:.1} days to go.", .{ nest.id, nest.count, nest.days });
    }
    if (!found) e.add(" No active nest.", .{});
}

fn pen(s: *const Sim, e: *Exchange, i: usize, species: *const Species) void {
    const nursery = @import("../dinosaurs/breeding.zig");
    const herd = &s.population.?.herd;
    const map = &park.world.get().map;
    const wild = s.isReserve();
    if (!wild and !map.isExhibit(exhibits.regionOf(herd, i))) return e.add(" is outside a fenced exhibit.", .{});
    const area = if (wild) null else nursery.currentPen(herd, i);
    const needs = nursery.welfare(herd, i, if (area) |*r| r else null);
    if (area) |r| {
        e.add(" has {d} usable tiles. At this group size it needs {d} tiles for {d} animal{s}.", .{ needs.available, needs.needed, r.count, if (r.count == 1) @as(Text, "") else "s" });
        if (needs.available < needs.needed) e.add(" Expand the enclosure or move some animals.", .{});
    } else if (wild) e.add(" lives in the reserve.", .{}) else e.add(" is in an exhibit. I need a moment to check the enclosure.", .{});
    e.add(" Its group has {d}, ideally {d} to {d}. Cover is {d:.0}% against a target of {d:.0}%.", .{ herd.plans[i].wild.group_size, species.social[0], species.social[1], 100 * needs.cover, 100 * species.forest });
    if (needs.need_cover) e.add(" Add trees near its usual resting place.", .{});
    if (area) |r| {
        if (species.aquatic) {
            e.add(" There are {d} m² of enclosed swimming water.", .{4 * r.pool});
            if (needs.pool_target > 0) e.add(" {s} {d} m².", .{ if (needs.pool_target == 48) @as(Text, "Increase this to at least") else "Aim for", 4 * needs.pool_target });
        } else if (needs.dry) e.add(" Provide a reachable pond.", .{}) else e.add(" Water is accessible.", .{});
        if (needs.predators) e.add(" Move the predators to a separate enclosure.", .{});
        if (needs.weak) e.add(" Upgrade the weak sections to high-security fencing.", .{}) else e.add(" The fence meets its security needs.", .{});
    }
}

fn individual(s: *const Sim, a: *const Analysis, e: *Exchange) bool {
    const herd = &s.population.?.herd;
    const data = s.catalog.?.data();
    e.panel = .dinosaurs;
    for (herd.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = herd.kernel.dinoRow(i);
        if (serial(d) != e.animal) continue;
        const p = &herd.plans[i];
        const w = &p.wild;
        const species = &data.species[w.species];
        for (a.names()) |topic| {
            if (topic.kind != .species or eq(u8, topic.key, species.id)) continue;
            e.add("Dinosaur #{d} is a {s}. Check the number in Dinosaurs.", .{ e.animal, species.name });
            e.animal = 0;
            return true;
        }
        e.include(.species, species.id, 1);
        point(e, d);
        animalLabel(e, species, d, w);
        if (d.has(sp.DEAD)) {
            e.add(" has died.", .{});
        } else if (sterilization(a)) {
            e.intent = .breeding;
            if (w.sterile) {
                e.add(" has already been sterilized and cannot breed.", .{});
            } else if (w.spay_wanted) {
                e.add(" is already waiting for a ranger.", .{});
            } else {
                e.add(" can be sterilized permanently. Choose {s} in Dinosaurs. Ranger treatment costs ${d}.", .{ if (d.has(sp.MALE)) @as(Text, "Neuter") else "Spay", wildlife.spayPrice(data, w.species) });
            }
        } else if (a.any("pen enclosure space fencing fence cover habitat")) {
            e.intent = .how_care;
            pen(s, e, i, species);
        } else if (a.any("breed breeding babies mate nest eggs laying mother father parents")) {
            e.intent = .breeding;
            breeding(s, e, d, p);
            if (w.from_nest) e.add(" Its mother is #{d} and sire #{d}.", .{ w.mother, w.sire });
        } else if (a.any("food feeder eat feed diet eats feeding feeders")) {
            e.intent = .how_care;
            e.add(" is a {s} and needs {d:.1} kg a day at this size.", .{ @tagName(species.diet), daily(p, d) });
            if (species.diet == .herbivore) e.add(" Feeders cover {d:.0}% of the enclosure's herbivore demand. Provide grass to graze too.", .{100 * w.feeder_coverage}) else e.add(" Provide livestock from a carnivore feeder with a clear side inside the pen.", .{});
        } else if (a.any("age old lifespan life live growth grown")) {
            e.add(" is {d:.1} days old and {d:.0}% grown, with a natural lifespan of about {d:.1} days at {d:.0}% DNA.", .{ d.age, d.growth * 100, d.life, w.genome * 100 });
        } else if (a.any("sell worth sale")) {
            e.intent = .how_sell;
            if (s.isReserve()) {
                e.add(" cannot be sold in a reserve.", .{});
            } else if (s.population.?.registry.handle(.dinosaur, i)) |h| {
                if (@import("../economy/economy.zig").sale(s, h)) |price| {
                    e.add(" would bring ${d} at sale. Use the Dinosaurs window.", .{price});
                } else |_| e.add(" must be back in an exhibit before you can sell it.", .{});
            }
        } else if (a.any("move relocate return transport")) {
            if (s.isReserve()) {
                e.add(" cannot be airlifted in a reserve.", .{});
            } else if (d.has(sp.CARRIED)) {
                e.add(" is already being transported.", .{});
            } else {
                if (d.state == park.animals.DS.DS_SLEEP) e.add(" is asleep.", .{}) else e.add(" must be asleep. A ranger can tranquilize it for ${d}.", .{data.settings.tranq_cost});
                if (s.buildings.count(data, .helipad, s.time.tick) == 0) e.add(" Build a helipad for the airlift.", .{});
                e.add(" Choose Move and right-click a clear spot in the new exhibit. The airlift costs ${d}.", .{data.settings.move_cost});
            }
        } else {
            e.intent = .dino_health;
            e.add(" has {d:.0}% health, {d:.0}% hunger, {d:.0}% thirst and {d:.0}% comfort. Age {d:.1} days, food {d:.1} kg a day.", .{ 100 * d.health, 100 * park.animals.felt(d.hunger), 100 * park.animals.felt(d.thirst), 100 * w.comfort, d.age, daily(p, d) });
            if (sick(d)) e.add(" It is sick.", .{});
            if (@import("../dinosaurs/condition.zig").word(p) != null) e.add(" It is thin from days of poor feeding.", .{});
            if (w.loose) e.add(" It is loose.", .{});
            recommendation(s, e);
        }
        return true;
    }
    e.add("I can't find dinosaur #{d} in this park. Check the Dinosaurs list for its current residents.", .{e.animal});
    return true;
}

fn matches(s: *const Sim, i: usize, f: Focus) bool {
    const herd = &s.population.?.herd;
    const d = herd.kernel.dinoRow(i);
    if (d.has(sp.DEAD)) return f == .dead;
    const w = &herd.plans[i].wild;
    return switch (f) {
        .all => true,
        .sick => sick(d),
        .thirsty => park.animals.felt(d.thirst) > 0.75,
        .hungry => park.animals.felt(d.hunger) > 0.75,
        .injured => d.health < 0.4,
        .unhappy => w.comfort < 0.35,
        .sleeping => d.state == park.animals.DS.DS_SLEEP,
        .loose => wildlife.escaped(s, s.population.?.registry.handle(.dinosaur, i) orelse return false),
        .dry => blk: {
            if (s.isReserve() or d.has(sp.CARRIED)) return false;
            const m = &park.world.get().map;
            const r = exhibits.regionOf(herd, i);
            const info = m.regionInfo(r) orelse break :blk true;
            break :blk info.shore.len == 0;
        },
        .old => d.age > d.life * 0.9,
        .male => d.has(sp.MALE),
        .female => !d.has(sp.MALE),
        .unwell => sick(d) or d.health < 0.4 or park.animals.felt(d.thirst) > 0.75 or park.animals.felt(d.hunger) > 0.75 or w.comfort < 0.35,
        .dead => false,
    };
}

fn count(s: *const Sim, e: *Exchange, index: ?usize, f: Focus, name: Text) void {
    const data = s.catalog.?.data();
    const herd = &s.population.?.herd;
    var total: u32 = 0;
    var found: u32 = 0;
    var first: [3]usize = undefined;
    for (herd.kernel.d_live, 0..) |live, i| {
        if (live == 0 or (index != null and herd.plans[i].wild.species != index)) continue;
        const d = herd.kernel.dinoRow(i);
        if (!d.has(sp.DEAD)) total += 1;
        if (!matches(s, i, f)) continue;
        if (found < first.len) first[found] = i;
        if (e.target.kind == .none) point(e, d);
        found += 1;
    }
    if (e.answer.len > 0) e.add(" ", .{});
    if (f == .all) e.add("We have {d} living {s}.", .{ found, name }) else if (f == .dead) e.add("There are {d} {s} carcasses.", .{ found, name }) else e.add("{d} of {d} {s} are {s}.", .{ found, total, name, if (f == .dry) @as(Text, "without water") else @tagName(f) });
    for (first[0..@min(found, first.len)], 0..) |i, j| {
        const w = &herd.plans[i].wild;
        e.add("{s}", .{if (j > 0) @as(Text, ", ") else " "});
        animalLabel(e, &data.species[w.species], herd.kernel.dinoRow(i), w);
    }
    if (found > first.len) e.add(" and {d} more", .{found - first.len});
    if (found != 0) e.add(".", .{});
}

fn habitat(e: *Exchange, species: *const Species, qty: u32) void {
    const n = @max(qty, species.social[0]);
    e.add("{s} needs a group of {d} to {d}, about {d} tiles for {d}, {d:.0}% tree cover and drinking water. ", .{ species.name, species.social[0], species.social[1], @as(u64, n) * species.space, n, 100 * species.forest });
    if (species.aquatic) e.add("Include a connected pool of at least 48 water tiles. ", .{});
    if (species.security == 1) e.add("Use a high-security fence. ", .{});
}

fn compare(s: *const Sim, a: *const Analysis, e: *Exchange) void {
    const data = s.catalog.?.data();
    var room: u64 = 0;
    var carnivore = false;
    const together = a.any("share together mix mixed coexist compatible");
    for (&e.topics) |*maybe| {
        const topic = if (maybe.*) |*v| v else continue;
        if (topic.kind != .species) continue;
        const idx = @import("../dinosaurs/hatch.zig").speciesIndex(data, topic.key.text()) catch continue;
        const animal = &data.species[idx];
        var residents: u32 = 0;
        const herd = &s.population.?.herd;
        for (herd.kernel.d_live, 0..) |live, i| {
            if (live != 0 and herd.plans[i].wild.species == idx and !herd.kernel.dinoRow(i).has(sp.DEAD)) residents += 1;
        }
        if (a.any("alone lonely solitary itself themselves companions company social")) {
            const min = animal.social[0];
            if (min == 1) {
                e.add("{s} can live alone. ", .{animal.name});
            } else e.add("A lone {s} needs company. ", .{animal.name});
            e.add("Keep {d} to {d} of its kind together. We have {d} in the park. ", .{ min, animal.social[1], residents });
        } else if (together or a.any("space pen enclosure fences habitat group fencing")) {
            room += @as(u64, animal.space) * @max(topic.qty, animal.social[0]);
            carnivore = carnivore or animal.diet == .carnivore;
            habitat(e, animal, topic.qty);
        } else if (e.intent == .how_care or a.any("eat eats diet feed feeders food feeding kg")) {
            if (!a.any("eat eats diet feed feeders food feeding kg")) habitat(e, animal, topic.qty);
            const kg = @as(f64, animal.food) * @as(f64, @floatFromInt(topic.qty));
            e.add("An adult {s} needs about {d:.0} kg a day. ", .{ animal.name, animal.food });
            if (topic.qty > 1) e.add("{d} need {d:.0} kg a day. ", .{ topic.qty, kg });
            if (animal.diet == .herbivore) e.add("Grass and browse help. One Herbivore Feeder covers 400 kg daily. Aim for {d:.0} for the full ration. ", .{@ceil(kg / 400)}) else e.add("A Livestock Feeder supplies live prey. Allow open ground beside it. ", .{});
            if (animal.aquatic or animal.fisher) e.add("It can also catch fish {s}. Crowded ponds can run low. ", .{if (animal.fisher) @as(Text, "from the bank") else "in its pool"});
        } else if (a.any("live lifespan long age old")) {
            for (rules.profiles) |p| {
                if (!eq(u8, animal.model, p.model)) continue;
                const g = if (s.research) |*r| r.r.species[idx].genome else 1;
                const threshold = data.settings.hatch_genome;
                e.add("{s} lives about {d:.0} to {d:.0} days at full DNA. ", .{ animal.name, p.life[0], p.life[1] });
                if (g < threshold) e.add("Reach {d:.0}% DNA before its first egg. ", .{100 * threshold}) else {
                    const scale = if (g >= 1) @as(f64, 1) else rules.genome_life_low + (1 - rules.genome_life_low) * (g - threshold) / (1 - threshold);
                    e.add("At {d:.0}% DNA, a new hatchling gets {d:.0}% of that. ", .{ 100 * g, scale * 100 });
                }
                break;
            }
        } else {
            e.add("{s} is a {s}. Each egg costs ${d}. Appeal {d:.1}, adult food {d:.0} kg a day, {d} living here. ", .{ animal.name, @tagName(animal.diet), animal.cost, animal.wow, animal.food, residents });
            if (e.topics[1] == null) e.add("{s}", .{animal.desc});
        }
    }
    if (together) e.add("{s}", .{if (carnivore) @as(Text, "Keep them apart. Predators may hunt other species.") else "These herbivores can share a pen."});
    if (together and !carnivore) e.add(" Allow at least {d} tiles altogether.", .{room});
}

pub fn sterilization(a: *const Analysis) bool {
    return a.any("spay spayed spaying neuter neutered neutering sterile sterilize sterilization");
}

fn brood(s: *const Sim, a: *const Analysis, e: *Exchange) void {
    const herd = &s.population.?.herd;
    const data = s.catalog.?.data();
    const key = if (e.topic(.species)) |t| t.key.text() else null;
    if (sterilization(a)) {
        e.add("In Dinosaurs, choose Spay for a female or Neuter for a male. A ranger performs the procedure and it is permanent.", .{});
        if (key) |name| {
            const i = @import("../dinosaurs/hatch.zig").speciesIndex(data, name) catch return;
            e.add(" For {s} it costs ${d}.", .{ data.species[i].name, wildlife.spayPrice(data, i) });
        }
        return;
    }
    var females: u32 = 0;
    var males: u32 = 0;
    var first: ?usize = null;
    for (herd.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = herd.kernel.dinoRow(i);
        const w = &herd.plans[i].wild;
        if (d.has(sp.DEAD) or (key != null and !eq(u8, data.species[w.species].id, key.?))) continue;
        if (d.has(sp.MALE)) males += 1 else {
            females += 1;
            if (first == null) first = i;
        }
    }
    if (a.any("nest nests eggs")) {
        var n: u32 = 0;
        var eggs: u32 = 0;
        for (herd.ecology.nests.items) |nest| {
            if (key != null and !eq(u8, key.?, data.species[nest.species].id)) continue;
            n += 1;
            eggs += nest.count;
            if (n == 1) e.target = .{ .kind = .cell, .id = nest.cell };
        }
        e.add("There are {d} active nests with {d} eggs. ", .{ n, eggs });
        if (n > 0 and !a.any("breed laying why")) return;
    }
    e.add("There are {d} females and {d} males. ", .{ females, males });
    if (first) |i| {
        const w = &herd.plans[i].wild;
        const d = herd.kernel.dinoRow(i);
        animalLabel(e, &data.species[w.species], d, w);
        point(e, d);
        breeding(s, e, d, &herd.plans[i]);
    } else e.add("A mature female needs an adult male of the same species nearby, food, water and room for the young.", .{});
}

pub fn answer(s: *const Sim, a: *const Analysis, e: *Exchange) void {
    const data = s.catalog.?.data();
    e.panel = .dinosaurs;
    if (e.intent == .breeding) return brood(s, a, e);
    const f = focus(a, switch (e.intent) {
        .loose => .loose,
        .dino_health => .unwell,
        else => .all,
    });
    if (f == .all and e.topic(.species) != null and (e.intent == .species_info or e.intent == .how_care or a.any("compare share together diet eat feed food live lifespan habitat pen group"))) compare(s, a, e) else if (f == .all and e.intent == .how_care) {
        e.add("Give each species room for its group, reachable water and tree cover. Herbivores graze and use a feeder. Predators need live prey. Rangers treat illness.", .{});
    } else if (f == .all and e.intent == .species_info and e.topic(.species) == null) {
        var best: usize = 0;
        var cheap: usize = 0;
        for (data.species, 0..) |animal, i| {
            if (animal.cost < data.species[cheap].cost) cheap = i;
            if (animal.wow > data.species[best].wow) best = i;
        }
        e.add("We know {d} species. The cheapest egg is {s} at ${d}. {s} draws the most interest. Ask me to compare two species.", .{ data.species.len, data.species[cheap].name, data.species[cheap].cost, data.species[best].name });
    } else {
        if (e.topic(.species) != null) {
            for (&e.topics) |*maybe| {
                const t = if (maybe.*) |*v| v else continue;
                if (t.kind != .species) continue;
                const i = @import("../dinosaurs/hatch.zig").speciesIndex(data, t.key.text()) catch continue;
                count(s, e, i, f, data.species[i].name);
            }
        } else count(s, e, null, f, "dinosaurs");
        if (f != .all) recommendation(s, e);
    }
    if (e.answer.len == 0) e.add("I can't find that animal in this park's species list.", .{});
}
