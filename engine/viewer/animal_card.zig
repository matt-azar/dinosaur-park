//! Shipping animal inspector. A small card at top right keeps the animal
//! in view. The same space can show relatives and exhibit advice.
const std = @import("std");
const park = @import("park");
const animal = @import("animal.zig");
const dev = @import("development.zig");
const hud = @import("hud.zig");
const font = @import("font.zig");
const Canvas = hud.Canvas;
const Sim = @import("../simulation.zig").Simulation;
const Handle = @import("../entities.zig").Handle;
const wildlife = @import("../wildlife.zig");
const ecology = @import("../ecology.zig");
const breeding = @import("../breeding.zig");
const economy = @import("../economy.zig");
const ranger = @import("../dispatch_ranger.zig");
const print = std.fmt.bufPrint;
const sp = park.spatial;
const an = park.animals;
const Text = []const u8;
const ink = dev.ink;
const teal = dev.teal;
const red = dev.red;
const dim = 0x68523c;
const f = dev.f;
const width = 338;
const inner = width - 20;

fn line(c: Canvas, x: f32, y: f32, w: f32, text: Text, color: u32) !void {
    const scale = @min(1, w / @max(1, font.measure(text, 12, .sans)));
    try c.text(x, y + 6 * (1 - scale), text, 12 * scale, color);
}
fn header(c: Canvas, s: *const Sim, h: Handle, number: u32, x: f32, y: f32) !void {
    const a = &c.ui.animal;
    const w = &s.population.?.herd.plans[h.index].wild;
    const kind = s.catalog.?.data().species[w.species];
    var buf: [208]u8 = undefined;
    if (a.typing) {
        const entered = a.buffer[0..a.used];
        const n = std.unicode.utf8CountCodepoints(entered) catch 0;
        try c.box(x, y, 202, 28, 5, if (n > 24) red else teal);
        try c.box(x + 1, y + 1, 200, 26, 4, dev.paper);
        try line(c, x + 6, y + 8, 190, try print(&buf, "{s}|", .{entered}), ink);
        try c.button(x + 206, y, 51, 28, "Save", .{ .animal_action = .confirm_name }, true);
        try c.button(x + 261, y, 57, 28, "Cancel", .{ .animal_action = .cancel }, false);
        try line(c, x, y + 36, inner, try print(&buf, "{d} / 24 characters    •    Clear to restore the species name.", .{n}), if (n > 24) red else dim);
        return;
    }
    const species = try print(&buf, "{s} #{d}", .{ kind.name, number });
    const title = if (w.name_len > 0) w.label() else species;
    const size = @min(18, 206 * 18 / @max(1, font.measure(title, 18, .serif)));
    try c.title(x, y + 4 + (18 - size) / 2, title, size, teal);
    try c.button(x + 214, y, 68, 28, "Rename", .{ .animal_action = .{ .rename = h } }, false);
    try c.button(x + 286, y, 32, 28, "", .close, false);
    try font.symbol(c.mesh, c.width, c.height, c.inset + x + 293, y + 5, 18, "ui_close", if (c.ui.hits[c.ui.used - 1].rect.contains(c.ui.mouse[0], c.ui.mouse[1])) dev.bone else teal);
    const about: Text = if (w.name_len > 0) species else if (kind.flies) "Flying carnivore" else if (kind.ambush) "Aquatic ambush hunter" else if (kind.fisher) "Fish-eating carnivore" else if (kind.diet == .carnivore) (if (kind.social[0] > 1) "Pack hunter" else "Carnivore") else if (kind.social[0] > 1) "Sociable herbivore" else "Herbivore";
    try line(c, x, y + 36, 234, about, dim);
    try c.button(x + 243, y + 31, 75, 22, if (a.detailed) "Overview" else "Details", .{ .animal_action = .details }, a.detailed);
}

fn meters(c: Canvas, x: f32, y: f32, d: *const an.Dino, w: *const ecology.Bio, compact: bool) !void {
    var buf: [32]u8 = undefined;
    for ([_]Text{ "Health", "Fed", "Watered", "Comfort" }, [_]f64{ d.health, 1 - d.hunger, 1 - d.thirst, w.comfort }, 0..) |label, value, i| {
        if (compact) {
            const px = x + 81 * f(i);
            const v = std.math.clamp(value, 0, 1);
            const short = if (i == 2) "Water" else label;
            try c.centered(px, y, 75, try print(&buf, "{s} {d:.0}%", .{ short, v * 100 }), 9.5, ink);
            try dev.progress(c, px, y + 14, 75, 5, v, if (v < 0.25) red else dev.jade);
            continue;
        }
        const left = x + f(i % 2) * 168;
        const yy = y + f(i / 2) * 28;
        const v = std.math.clamp(value, 0, 1);
        try c.text(left + 3, yy, label, 11, ink);
        try c.centered(left + 108, yy, 43, try print(&buf, "{d:.0}%", .{v * 100}), 11, if (v < 0.25) red else ink);
        try dev.progress(c, left, yy + 16, 150, 5, v, if (v < 0.25) red else dev.jade);
    }
}

fn sick(d: *const an.Dino) bool {
    return @as(u32, @intFromFloat(d.dflags)) & an.DF.DF_SICK != 0;
}

fn status(c: Canvas, s: *const Sim, h: Handle, x: f32, y: f32, compact: bool) !void {
    const b = &s.population.?.herd;
    const d = b.kernel.dinoRow(h.index);
    const p = &b.plans[h.index];
    const w = &p.wild;
    const mass = @import("../dino_damage.zig").bodyMass(b, h.index);
    var buf: [148]u8 = undefined;
    try dev.stat(c, x, y, 77, "AGE", try print(&buf, "{d:.0} / {d:.0} d", .{ @floor(d.age), d.life }));
    try dev.stat(c, x + 81, y, 76, "SEX", if (d.has(sp.MALE)) "Male" else "Female");
    const weight = if (mass >= 1000) try print(&buf, "{d:.1} t", .{mass / 1000}) else try print(&buf, "{d:.0} kg", .{mass});
    try dev.stat(c, x + 161, y, 77, "WEIGHT", weight);
    if (s.isReserve()) {
        try dev.stat(c, x + 242, y, 76, "KILLS", try print(&buf, "{d}", .{w.kills}));
    } else {
        try dev.stat(c, x + 242, y, 76, "EATS", try print(&buf, "{d:.0} kg", .{p.food_kg * (0.25 + 0.75 * d.growth)}));
    }
    const asleep = d.state == an.DS.DS_SLEEP;
    const activity: Text = if (asleep) try print(&buf, "Sleeping    {d:.0} s", .{p.timer}) else if (w.airborne) "Flying" else if (w.food == .fish) "Fishing" else @import("hatchery.zig").activity(d);
    try line(c, x, y + 47, 127, activity, ink);
    const alert: Text = if (wildlife.escaped(s, h)) "LOOSE IN THE PARK" else if (sick(d)) "Sick. Send a ranger." else if (d.health < 0.25) "In poor health" else if (d.thirst >= 0.75) "Needs water" else if (d.hunger >= 0.75) "Hungry" else if (d.age > d.life * 0.9) "Old age" else "";
    if (alert.len > 0) {
        try c.centered(x + 129, y + 47, 189, alert, 11, red);
    } else if (d.growth < 1) {
        try c.centered(x + 129, y + 47, 189, try print(&buf, "Juvenile    {d:.0}% grown", .{d.growth * 100}), 11, dim);
    }
    try meters(c, x, y + 70, d, w, compact);
}

fn breedingNote(buf: []u8, d: *const an.Dino, w: *const ecology.Bio) !Text {
    const male = d.has(sp.MALE);
    if (w.spay_wanted) return if (male) "Neutering requested." else "Spaying requested.";
    if (w.sterile) return if (male) "Neutered. Cannot breed." else "Spayed. Cannot breed.";
    if (d.growth < 1) return "Still too young to breed.";
    if (male) {
        if (d.beaten > 0) return "Recently beaten by a rival.";
        if (w.wins > 0) return print(buf, "{d} contests won.", .{w.wins});
        return "Adult male.";
    }
    return switch (w.breeding) {
        .ready => if (w.kind.profile().every - w.breed_days < 1.5) "Lays her next eggs in about a day." else try print(buf, "Lays her next eggs in about {d:.0} days.", .{w.kind.profile().every - w.breed_days}),
        .old => "Too old to breed.",
        .outside => "Lays only in an exhibit.",
        .hungry => "Too hungry or thirsty to breed.",
        .injured => "Too hurt to breed.",
        .comfort => "Too uncomfortable to breed.",
        .subordinate => "Only the leading female of her pack lays.",
        .unmated => "No mature, fertile mate nearby.",
        .prey => "Too little prey for more young.",
        .capacity => "No room left on the island.",
        .crowded => "The exhibit needs more room for young.",
        .asleep => "Waiting to settle on open ground.",
        .male, .immature, .sterile => "Adult female.",
    };
}

fn group(buf: []u8, s: *const Sim, h: Handle) !Text {
    const b = &s.population.?.herd;
    const w = &b.plans[h.index].wild;
    const word: Text = if (!b.kernel.dinoRow(h.index).has(sp.CARNIVORE)) "Herd" else if (w.kind.profile().herd > 2) "Pack" else "Pair";
    if (breeding.bandFor(b, h.index)) |v| {
        if (v.size == 1) return "Traveling alone.";
        return print(buf, "{s} of {d}    •    {d} adult males, {d} adult females", .{ word, v.size, v.males, v.adults - v.males });
    }
    return print(buf, "{s} of {d}", .{ word, w.group_size });
}

fn overview(c: Canvas, s: *const Sim, h: Handle, nest: ?ecology.Nest, x: f32, top: f32, compact: bool) !void {
    const b = &s.population.?.herd;
    const w = &b.plans[h.index].wild;
    const d = b.kernel.dinoRow(h.index);
    var buf: [160]u8 = undefined;
    try status(c, s, h, x, top, compact);
    const y = if (compact) top - 32 else top;
    if (s.isReserve()) {
        try line(c, x, y + 128, inner, try group(&buf, s, h), dim);
    } else if (@import("../exhibits.zig").previewAnimal(s, h.index)) |card| {
        const delta = @round((card.draw() - 1) * 100);
        const label = if (!card.on_display) @as(Text, "Out of sight for now") else if (delta == 0) try print(&buf, "Exhibit {d:.1} / 10", .{card.mark}) else try print(&buf, "Exhibit {d:.1} / 10, draws {s}{d:.0}% guests", .{ card.mark, if (delta > 0) @as(Text, "+") else "", delta });
        try line(c, x, y + 128, inner, label, if (!card.on_display) dim else if (card.mark < 6) red else ink);
    } else {
        try line(c, x, y + 128, inner, try group(&buf, s, h), dim);
    }
    if (nest) |n| {
        const eggs: Text = if (n.count == 1) "egg" else "eggs";
        const text = if (n.days < 1) try print(&buf, "Nest of {d} {s} hatches in under a day.", .{ n.count, eggs }) else try print(&buf, "Nest of {d} {s} hatches in {d:.1} days.", .{ n.count, eggs, n.days });
        try line(c, x, y + 153, inner, text, dev.jade);
    } else {
        try line(c, x, y + 153, inner, try breedingNote(&buf, d, w), if (w.breeding == .ready) dev.jade else dim);
    }
}

fn relative(c: Canvas, s: *const Sim, x: f32, y: f32, label: Text, id: u32) !void {
    var buf: [140]u8 = undefined;
    const h = animal.find(s, id) orelse {
        const text = if (id == 0) try print(&buf, "{s} unknown", .{label}) else try print(&buf, "{s} #{d}", .{ label, id });
        try c.centered(x, y + 7, 156, text, 11, dim);
        return;
    };
    const w = &s.population.?.herd.plans[h.index].wild;
    const text = if (w.name_len > 0) try print(&buf, "{s}   {s}", .{ label, w.label() }) else try print(&buf, "{s} #{d}", .{ label, id });
    try c.button(x, y, 156, 26, text, .{ .animal_action = .{ .follow = h } }, false);
}

fn advice(s: *const Sim, h: Handle, buf: []u8) !Text {
    const b = &s.population.?.herd;
    const d = b.kernel.dinoRow(h.index);
    const w = &b.plans[h.index].wild;
    const def = &s.catalog.?.data().species[w.species];
    if (sick(d)) return "Needs a ranger to treat the illness.";
    if (w.water.poor > 0 and def.fisher) return "Fish are scarce nearby.";
    if (breeding.currentPen(b, h.index)) |p| {
        if (def.security == 1 and p.weak) return "Needs high-security fences.";
        if (!p.water and !def.aquatic) return "No water in the exhibit.";
        if (def.aquatic and p.pool < 120) return "Needs a larger pool.";
        if (p.predators > 0 and !d.has(sp.CARNIVORE)) return "Shares an exhibit with a predator.";
        if (p.cells + (if (def.aquatic) p.pool else 0) < @as(usize, p.count) * def.space) return "The exhibit is too small.";
        if (w.group_size > def.social[1]) return "Too many of this species in one pen.";
    }
    if (w.group_size < def.social[0]) return print(buf, "Needs company. Prefers a group of at least {d}.", .{def.social[0]});
    if (def.fisher and w.water.target >= 0) return print(buf, "Fish stock near the fishing spot    {d:.0}%", .{@import("../fishery.zig").density(b, w.water.target) * 100});
    if (def.security == 1 and !s.isReserve()) return "Needs high-security fences.";
    if (b.ecology.storm) return "The storm is upsetting the animals.";
    return print(buf, "Prefers {d:.0}% tree cover and a group of {d}–{d}.", .{ def.forest * 100, def.social[0], def.social[1] });
}

fn details(c: Canvas, s: *const Sim, h: Handle, x: f32, y: f32) !void {
    const b = &s.population.?.herd;
    const p = &b.plans[h.index];
    const d = b.kernel.dinoRow(h.index);
    const w = &p.wild;
    const def = &s.catalog.?.data().species[w.species];
    var buf: [176]u8 = undefined;
    const growth: Text = if (d.growth >= 1) "Adult" else "Juvenile";
    try line(c, x, y + 2, inner, try print(&buf, "{s}    •    Genome {d:.0}%    •    Build {d:.0}%    •    Pace {d:.0}%", .{ growth, w.genome * 100, p.growth.build * 100, w.pace * 100 }), teal);
    const food: Text = if (def.fisher) "fish and meat" else if (def.diet == .carnivore) "meat" else "plants";
    try line(c, x, y + 23, inner, try print(&buf, "Eats {d:.0} kg of {s} a day.    {d} kills", .{ p.food_kg * (0.25 + 0.75 * d.growth), food, w.kills }), ink);
    try line(c, x, y + 44, inner, try group(&buf, s, h), ink);
    try line(c, x, y + 65, inner, try breedingNote(&buf, d, w), teal);
    if (w.mother != 0 or w.sire != 0) {
        try relative(c, s, x, y + 83, "Mother", w.mother);
        try relative(c, s, x + 162, y + 83, "Father", w.sire);
    } else {
        try line(c, x, y + 90, inner, if (s.isReserve()) "Released on the island." else "Raised at the hatchery.", dim);
    }
    try line(c, x, y + 117, inner, try advice(s, h, &buf), if (w.comfort < 0.6) red else dim);
    if (!s.isReserve()) {
        if (@import("../exhibits.zig").previewAnimal(s, h.index)) |card| {
            try c.paragraph(x, y + 137, inner, card.cause(), 2);
            return;
        }
    }
    const end = std.mem.indexOfScalar(u8, def.desc, '.') orelse def.desc.len - 1;
    try c.paragraph(x, y + 137, inner, def.desc[0 .. end + 1], 2);
}

fn orders(c: Canvas, s: *const Sim, h: Handle, nest: ?ecology.Nest, x: f32, y: f32) !void {
    var buf: [90]u8 = undefined;
    const b = &s.population.?.herd;
    const w = &b.plans[h.index].wild;
    const d = b.kernel.dinoRow(h.index);
    const data = s.catalog.?.data();
    if (s.isReserve()) {
        try c.button(x, y, 103, 28, "Follow next", .animals, false);
        try c.button(x + 108, y, 100, 28, if (nest != null) "View nest" else "Nests", .{ .animal_action = .{ .open_nests = if (nest) |n| n.id else 0 } }, false);
        try c.button(x + 213, y, 105, 28, "Island census", .census, false);
        return;
    }
    try c.button(x, y, 79, 28, "Follow next", .animals, false);
    if (ranger.reserved(s, h)) {
        try c.centered(x + 84, y + 8, 126, "Ranger assigned", 12, teal);
    } else if (d.state == an.DS.DS_SLEEP) {
        try c.button(x + 84, y, 126, 28, try dev.costLabel(&buf, "Move", data.settings.move_cost), .{ .animal_action = .{ .move = .{ .move = h } } }, true);
    } else if (w.airborne) {
        try c.centered(x + 84, y + 8, 126, "In flight", 12, dim);
    } else if (wildlife.escaped(s, h)) {
        try c.button(x + 84, y, 126, 28, "Call a ranger", .{ .animal_action = .{ .ranger = .{ .subject = h, .task = .rescue } } }, true);
    } else if (sick(d)) {
        try c.button(x + 84, y, 126, 28, try dev.costLabel(&buf, "Treat", data.settings.treat_cost), .{ .animal_action = .{ .ranger = .{ .subject = h, .task = .care } } }, true);
    } else {
        try c.button(x + 84, y, 126, 28, try dev.costLabel(&buf, "Tranquilize", data.settings.tranq_cost), .{ .animal_action = .{ .ranger = .{ .subject = h, .task = .settle } } }, false);
    }
    if (w.sterile or w.spay_wanted) {
        try c.centered(x + 215, y + 8, 103, if (w.sterile) "Sterile" else "Requested", 12, teal);
    } else {
        try c.button(x + 215, y, 103, 28, try dev.costLabel(&buf, if (d.has(sp.MALE)) "Neuter" else "Spay", wildlife.spayCost(s, h)), .{ .animal_action = .{ .spay = h } }, false);
    }
    const who = animal.Sale{ .animal = h };
    const sure = c.ui.animal.confirming(who);
    if (economy.sale(s, h)) |price| {
        try c.button(x, y + 33, 128, 28, try dev.costLabel(&buf, if (sure) "Confirm sale" else "Sell", price), .{ .animal_action = .{ .sell = who } }, sure);
    } else |_| try c.centered(x, y + 41, 128, "Off exhibit", 12, dim);
    if (sure) {
        try c.button(x + 133, y + 33, 86, 28, "Cancel", .{ .animal_action = .cancel }, false);
    } else {
        try c.button(x + 133, y + 33, 86, 28, if (nest != null) "View nest" else "Nests", .{ .animal_action = .{ .open_nests = if (nest) |n| n.id else 0 } }, false);
    }
    try c.button(x + 224, y + 33, 94, 28, "Dinosaurs", .dinosaurs, false);
}

pub fn draw(c: Canvas, s: *const Sim, h: Handle, number: u32) !void {
    const overlay = @import("overlay.zig");
    const available = overlay.inspectorHeight(c);
    const full: f32 = if (s.isReserve()) 287 else 320;
    const short = available < full and !c.ui.animal.detailed;
    const height = full - @as(f32, if (short) 32 else 0);
    const beside = c.ui.settings.minimap and available < height;
    const edge = if (beside) overlay.bounds(c, false).left else c.width;
    const right = edge - c.inset - width - 10;
    const dock: f32 = if (c.ui.settings.labels) 167 else 66;
    const left = if (beside and right + c.inset < c.width / 2 + 95) dock - c.inset else right;
    const x = left + 10;
    const y: f32 = 73;
    const nest = for (s.population.?.herd.ecology.nests.items) |n| {
        if (n.mother == number or n.sire == number) break n;
    } else null;
    try c.plate(left, 64, width, height);
    try header(c, s, h, number, x, y);
    if (c.ui.animal.detailed) {
        try details(c, s, h, x, y + 59);
    } else {
        try overview(c, s, h, nest, x, y + 59, short);
    }
    try orders(c, s, h, nest, x, if (short) y + 208 else y + 240);
}
