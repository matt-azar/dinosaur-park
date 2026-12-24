//! Shipping animal inspector. A small card at top right keeps the animal
//! in view. The same space can show relatives and exhibit advice.
const std = @import("std");
const clay = @import("../clay.zig");
const Rect = clay.Rect;
const park = @import("park");
const felt = park.animals.felt;
const animal = @import("../../presentation/animal.zig");
const dev = @import("development.zig");
const hud = @import("../hud/hud.zig");
const font = @import("../font.zig");
const Canvas = hud.Canvas;
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const Handle = @import("../../game/simulation/entities.zig").Handle;
const wildlife = @import("../../game/wildlife/wildlife.zig");
const ecology = @import("../../game/dinosaurs/ecology.zig");
const condition = @import("../../game/dinosaurs/condition.zig");
const Plan = @import("../../game/dinosaurs/dinos.zig").Plan;
const breeding = @import("../../game/dinosaurs/breeding.zig");
const economy = @import("../../game/economy/economy.zig");
const ranger = @import("../../game/staff/dispatch_ranger.zig");
const print = std.fmt.bufPrint;
const sp = park.spatial;
const an = park.animals;
const Text = []const u8;
const ink = dev.ink;
const teal = dev.teal;
const exhibits = @import("../../game/visitors/exhibits.zig");
/// Why its health stays down, and for how long. Goats and pigs use it too.
pub fn wounded(lame: f64, wound: @import("../../game/dinosaurs/wounds.zig").Wound, buf: []u8) !Text {
    const limps = lame >= 0.1;
    if (wound.depth < 0.03) return if (limps) "It limps." else "";
    const state: Text = if (limps) "Wounded, limping" else "Wounded";
    const days = wound.days();
    if (days < 1) return print(buf, "{s}. Heals within a day if fed.", .{state});
    return print(buf, "{s}. Heals in about {d:.0} day{s} if fed.", .{ state, days, if (@round(days) == 1) @as(Text, "") else "s" });
}

const warn = 0x6b5139;
const good = 0x205644;
const bad = 0x913523;
const dim = 0x554b3f;
const f = dev.f;
const kit = @import("kit.zig");
const inspection = @import("inspection.zig");
const width = 336;
const inner = width - 16;
const header_height = 30;
const row = 26;

fn trait(buf: []u8, v: f64, low: Text, high: Text) !Text {
    const pct = @round((v - 1) * 100);
    if (pct == 0) return "average";
    return print(buf, "{s} ({s}{d:.0}%)", .{ if (pct > 0) high else low, if (pct > 0) @as(Text, "+") else "", pct });
}
fn sick(d: *const an.Dino) bool {
    return @as(u32, @intFromFloat(d.dflags)) & an.DF.DF_SICK != 0;
}
const Calendar = @import("../../game/dinosaurs/nesting.zig").Calendar;
fn breedingNote(buf: []u8, b: *const @import("../../game/dinosaurs/dinos.zig").DinoBatch, i: usize, tick: u64) !Text {
    const d = b.kernel.dinoRow(i);
    const plan = &b.plans[i];
    const w = &plan.wild;
    const male = d.has(sp.MALE);
    if (w.spay_wanted) return if (male) "Neutering requested." else "Spaying requested.";
    if (w.sterile) return if (male) "Neutered. Cannot breed." else "Spayed. Cannot breed.";
    if (d.growth < 1) return "Still too young to breed.";
    if (male) {
        if (d.beaten > 0) return "Recently beaten by a rival.";
        if (w.wins == 1) return "1 contest won.";
        if (w.wins > 0) return print(buf, "{d} contests won.", .{w.wins});
        return "Adult male.";
    }
    return switch (w.breeding) {
        .ready => {
            const wait = condition.layDays(b, plan, tick);
            if (wait < 1.5) return "Lays her next eggs in about a day.";
            const slow = Calendar.of(b, tick).untilRains(wait);
            return if (slow) try print(buf, "Waits for the rains. Lays in about {d:.0} days.", .{wait}) else try print(buf, "Lays her next eggs in about {d:.0} days.", .{wait});
        },
        .old => "Too old to breed.",
        .outside => "Lays only in an exhibit.",
        .hungry => "Too hungry or thirsty to breed.",
        .thin => "Too thin to breed.",
        .injured => "Too hurt to breed.",
        .comfort => "Too uncomfortable to breed.",
        .subordinate => "Only the leading female of her pack lays.",
        .unmated => "No mature male in her group.",
        .neutered => "All mature males in her group are neutered.",
        .mate_far => "Her mate is too far away.",
        .contested => "A rival is on her ground.",
        .capacity => "No room left on the island.",
        .crowded => "The exhibit needs more room for young.",
        .asleep => "Waiting to settle on open ground.",
        .scouting => "Looking for a safe place to nest.",
        .male, .immature, .sterile => "Adult female.",
    };
}
fn group(buf: []u8, s: *const Sim, h: Handle) !Text {
    const b = &s.population.?.herd;
    const w = &b.plans[h.index].wild;
    const word: Text = if (!b.kernel.dinoRow(h.index).has(sp.CARNIVORE)) "Herd" else if (w.kind.profile().herd > 2) "Pack" else "Pair";
    if (breeding.bandFor(b, h.index)) |v| {
        if (v.size == 1) return "Traveling alone.";
        const females = v.adults - v.males;
        return print(buf, "{s} of {d}    •    {d} adult male{s}, {d} adult female{s}", .{
            word, v.size, v.males, if (v.males == 1) @as(Text, "") else "s", females, if (females == 1) @as(Text, "") else "s",
        });
    }
    return print(buf, "{s} of {d}", .{ word, w.group_size });
}

/// Names agree with Dinosaur.state_name, including the partner in a
/// greeting or contest. Permanent numbers outlive the herd's row slots.
fn activity(buf: []u8, s: *const Sim, h: Handle) !Text {
    const b = &s.population.?.herd;
    const d = b.kernel.dinoRow(h.index);
    const p = &b.plans[h.index];
    const w = &p.wild;
    const state = @import("../../game/dinosaurs/behavior.zig").state(d);
    if (w.airborne) {
        const load = @import("../../game/wildlife/flyer_load.zig");
        if (load.carried(b, h.index)) |l| return if (load.living(b, l.stock, l.row)) "Carrying off its prey" else "Carrying a carcass";
        if (w.air.stray == .played) return "Flying";
        if (w.air.stray == .stoop) return "Swooping on prey";
        if (w.foray >= 0) return if (w.air.goal == w.foray) "Flying home" else "Flying out to hunt";
        return "Flying";
    }
    if (state == .hunt and w.foray >= 0) return if (d.has(sp.STALKING)) "Stalking prey outside its exhibit" else "Hunting outside its exhibit";
    if (state == .greet or state == .spar or state == .fight or state == .defend) {
        const partner = if (state == .greet)
            if (animal.find(s, p.familiar)) |other| @as(usize, other.index) else null
        else if (d.skip >= 0 and d.skip < @as(f64, @floatFromInt(b.kernel.d_live.len))) @as(usize, @intFromFloat(d.skip)) else null;
        if (partner) |i| {
            if (b.kernel.dinoAt(@intCast(i))) |other| {
                const peer = &b.plans[i].wild;
                if (state == .defend and peer.food == .eggs) return "Guarding its nest";
                const verb: Text = switch (state) {
                    .greet => "Exchanging calls with",
                    .spar => "Sparring with",
                    .fight => "Fighting",
                    else => "Facing down",
                };
                if (peer.name_len > 0) return print(buf, "{s} {s}", .{ verb, peer.label() });
                return print(buf, "{s} {s} #{d:.0}", .{ verb, s.catalog.?.data().species[peer.species].name, other.number });
            }
        }
    }
    if (state == .wander or state == .watch) switch (p.routine.errand) {
        .ranger => return if (state == .watch) "Waiting for a ranger" else "Making room for a ranger",
        .crowd => return if (state == .watch) "Watching visitors" else "Approaching visitors",
        .bask => return "Going to bask",
        .mud => return "Going for a mud bath",
        else => {},
    };
    return switch (state) {
        .wander => "Exploring",
        .wallow => if (p.routine.errand == .dust) "Taking a dust bath" else "Wallowing in the mud",
        .play => if (d.target >= 0) "Practicing hunting" else "Playing",
        .yield => "Waiting its turn at a kill",
        .to_food => if (w.food == .eggs) "Going for a nest's eggs" else "Going to eat",
        .eat => switch (w.food) {
            .eggs => "Raiding a nest",
            .tree => "Browsing foliage",
            .grass => "Grazing",
            else => "Eating",
        },
        .to_water => "Going to drink",
        .hunt => if (d.has(sp.STALKING)) "Stalking its prey" else "Hunting",
        .rampage => "Attacking a fence",
        .sleep => try print(buf, "Tranquilized    {d:.0} s", .{p.timer}),
        .to_rest => "Returning to its resting spot",
        .doze => if (@import("../../game/dinosaurs/rest.zig").isWinded(d)) "Sleeping off exhaustion" else if (b.kernel.env.dark and !w.kind.profile().night) "Asleep for the night" else "Dozing",
        .watch => "Keeping watch",
        .follow => "Following",
        .greet => "Exchanging calls",
        .patrol => "Patrolling",
        .investigate => "Investigating the ground",
        .to_swim => if (w.water.wading) "Going for a wade" else "Heading to the water",
        .fish => "Catching fish",
        .return_bank => if (w.water.wading) "Wading to the bank" else "Swimming to shore",
        .wade => "Wading",
        .fight => "Fighting a rival",
        .ambush => "Lunging from the water",
        .defend => "Defending its herd",
        .spar => "Sparring",
        .bask => "Basking in the sun",
        else => @import("hatchery.zig").activity(d),
    };
}

/// Fishery.near_text counts every patch within reach, even when the
/// animal isn't currently fishing. Measure only once per inspector.
pub fn nearbyFish(buf: []u8, s: *const Sim, h: Handle) !Text {
    const fishery = @import("../../game/wildlife/fishery.zig");
    const b = &s.population.?.herd;
    const d = b.kernel.dinoRow(h.index);
    const m = &park.world.get().map;
    const cell = m.cellOf(d.x, d.z);
    const reach: i64 = if (s.isReserve()) 60 else 40;
    const side = 8;
    var stock: f64 = 0;
    var most: f64 = 0;
    var z = @divFloor(@max(0, cell.z - reach), side) * side;
    while (z <= cell.z + reach and z < m.n) : (z += side) {
        var x = @divFloor(@max(0, cell.x - reach), side) * side;
        while (x <= cell.x + reach and x < m.n) : (x += side) {
            const patch: i32 = @intCast(m.index(x, z));
            const cap = fishery.capacity(patch);
            if (cap == 0) continue;
            most += cap;
            stock += cap * fishery.density(b, patch);
        }
    }
    if (stock < 1) return "No fish in the water nearby.";
    const how: Text = if (stock > 0.75 * most) "plentiful" else if (stock > 0.4 * most) "thinning" else "fished out";
    return print(buf, "Fish nearby, about {d:.0} kg, {s}.", .{ stock, how });
}

/// Keep the selected dinosaur and the title still while the readout scrolls.
/// The first pass measures the live rows before assigning the scroll range.
const Inspector = struct {
    c: Canvas,
    x: f32,
    sheet: dev.Sheet,
    fish: Text = "",
    needs_care: bool = false,
    tip: [768]u8 = undefined,
    tip_len: usize = 0,

    fn hover(self: *Inspector, x: f32, y: f32, w: f32, h: f32, text: Text) void {
        if (text.len == 0) return;
        const m = self.c.ui.mouse;
        const left = self.c.inset + x;
        if (m[0] < left or m[0] >= left + w or m[1] < y or m[1] >= y + h) return;
        self.tip_len = @min(text.len, self.tip.len);
        while (self.tip_len < text.len and self.tip_len > 0 and text[self.tip_len] & 0xc0 == 0x80) self.tip_len -= 1;
        @memcpy(self.tip[0..self.tip_len], text[0..self.tip_len]);
    }

    fn tooltip(self: *Inspector) !void {
        if (self.tip_len == 0) return;
        const c = self.c;
        var text: Text = self.tip[0..self.tip_len];
        const em14 = Canvas.em(14);
        const w = @min(340, c.bodyWidth(text, em14) + 16);
        var measured = text;
        var height: f32 = 16;
        while (measured.len != 0) {
            _ = dev.wrap(c, &measured, w - 16, em14);
            height += 20;
        }
        const x = std.math.clamp(c.ui.mouse[0] + 12, 8, c.width - 8 - w);
        const top = if (c.ui.mouse[1] + 24 + height < c.height - 8) c.ui.mouse[1] + 24 else @max(8, c.ui.mouse[1] - 10 - height);
        try c.box(x, top, w, height, 8, 0xc68a2e);
        try c.box(x + 1, top + 1, w - 2, height - 2, 7, dev.sand);
        try c.box(x + 2, top + 2, w - 4, height - 4, 6, dev.bone);
        var y = top + 8 + 15 - em14;
        while (text.len != 0) : (y += 20) {
            try dev.line(c, x + 8, y, w - 16, dev.wrap(c, &text, w - 16, em14), em14, ink);
        }
    }

    fn header(self: *Inspector, strip: Rect, h: Handle, w: *const ecology.Bio, usual: Text, dead: bool) !void {
        const c = self.c;
        const a = &c.ui.animal;
        var boxes: [3]Rect = undefined;
        const rename_w = Canvas.labelWidth("Rename", kit.body) + 18;
        if (dead or a.typing) {
            clay.row(strip, 4, &.{ 0, 34 }, boxes[1..]);
        } else clay.row(strip, 4, &.{ 0, rename_w, 34 }, &boxes);
        const x = strip.x;
        const y = strip.y;
        if (!dead and a.typing) {
            const entered = a.buffer[0..a.used];
            const box = boxes[1].w;
            try c.outlinedBox(x, y, box, 28, 3, teal, dev.paper);
            const title = if (entered.len == 0) usual else c.editTail(entered, box - 14, kit.body);
            const text_w = @min(box - 14, c.bodyWidth(title, kit.body));
            if (a.all_selected) try c.box(x + 5, y + 4, text_w + 2, 20, 1, teal);
            try dev.line(c, x + 6, y + 19 - kit.body, box - 14, title, kit.body, if (a.all_selected) dev.bone else if (entered.len == 0) dim else ink);
            if (!a.all_selected) try c.rect(x + 6 + if (entered.len != 0) text_w else 0, y + 5, 1, 18, ink);
            _ = c.area(x, y, box, 28, .{ .animal_action = .name_field });
            self.hover(x, y, box, 28, "Enter to save. Esc to cancel. Clear the name to restore the species name.");
        } else {
            const title = if (w.name_len > 0) w.label() else usual;
            const size: f32 = 18.0 * 34.0 / 48.0;
            const title_w = if (dead) boxes[1].w else boxes[0].w;
            try c.titleLine(x, 93.0 - size, title_w, title, size, kit.head);
            if (!dead) {
                try c.control(boxes[1], "Rename", .{ .animal_action = .{ .rename = h } }, false);
                self.hover(boxes[1].x, y, boxes[1].w, boxes[1].h, "Give this dinosaur a name. Leave it empty to restore the species name.");
            }
        }
        const close = boxes[2];
        try c.control(close, "", .close, false);
        const hot = c.ui.hits[c.ui.used - 1].rect.contains(c.ui.mouse[0], c.ui.mouse[1]);
        const down = hot and c.ui.pressed != null and c.ui.pressed.? == .close;
        try font.symbol(c.mesh, c.width, c.height, c.inset + close.x + (close.w - 18) / 2, y + (close.h - 18) / 2, 18, "ui_close", if (down) kit.paper else if (hot) kit.head else kit.text);
        self.hover(close.x, y, close.w, close.h, "Close (Esc)");
    }

    fn line(self: *Inspector, text: Text, color: u32, note: Text) !void {
        const c = self.c;
        const w = self.sheet.w;
        const room = w - if (note.len != 0) @as(f32, 18) else 0;
        var first = true;
        var remaining = text;
        while (remaining.len != 0) : (first = false) {
            const part = dev.wrap(c, &remaining, room, kit.body);
            const y = self.sheet.take(row) orelse continue;
            try dev.line(c, self.x, kit.capTop(y, 15), room, part, kit.body, color);
            if (first and note.len != 0) {
                try c.box(self.x + w - 13, y, 11, 11, 5.5, dim);
                try c.centered(self.x + w - 13, y + 2, 11, "i", 7, dev.bone);
            }
            self.hover(self.x, y, w, row, note);
        }
    }

    fn field(self: *Inspector, r: Rect, caption: Text, value: Text, color: u32, tip: Text) !void {
        try dev.statColor(self.c, r.x, r.y, r.w, caption, value, color);
        self.hover(r.x, r.y, r.w, r.h, tip);
    }

    fn stats(self: *Inspector, s: *const Sim, h: Handle) !void {
        const y = self.sheet.take(46) orelse return;
        var fields: [4]Rect = undefined;
        clay.row(.{ .x = self.x, .y = y, .w = self.sheet.w, .h = 42 }, 4, &.{ 0, 0, 0, 0 }, &fields);
        const b = &s.population.?.herd;
        const d = b.kernel.dinoRow(h.index);
        const plan = &b.plans[h.index];
        const w = &plan.wild;
        const kind = &s.catalog.?.data().species[w.species];
        const wild = s.isReserve();
        var buf: [112]u8 = undefined;
        var tip: [264]u8 = undefined;
        var extra: [2][72]u8 = undefined;
        const stage = if (d.growth >= 1) @as(Text, "Adult") else try print(&extra[0], "{s}, {d:.0}% grown", .{ if (wild) @as(Text, "Young") else "Juvenile", @floor(100 * d.growth) });
        const age = try print(&buf, "{d:.0} / {d:.0} d", .{ @floor(d.age), d.life });
        const age_note = try print(&tip, "{s}, {d:.0} days old. Lives about {d:.0} days. Genome {d:.0}% complete at hatching.", .{ stage, @floor(d.age), d.life, @floor(100 * w.genome) });
        try self.field(fields[@intFromBool(wild)], "AGE", age, if (d.age > d.life * 0.9) warn else ink, age_note);
        try self.field(fields[@intFromBool(!wild)], "SEX", if (d.has(sp.MALE)) "Male" else "Female", ink, "");
        const mass = @import("../../game/dinosaurs/dino_damage.zig").bodyMass(b, h.index);
        const weight = if (mass >= 1000) try print(&buf, "{d:.1} t", .{mass / 1000}) else try print(&buf, "{d:.0} kg", .{mass});
        const traits = try print(&tip, "Build {s}. Pace {s}. Genome {d:.0}% complete.", .{ try trait(&extra[0], plan.growth.build, "small", "large"), try trait(&extra[1], w.pace, "slow", "quick"), @floor(100 * w.genome) });
        try self.field(fields[2], "WEIGHT", weight, ink, traits);
        const food = plan.food_kg * (0.25 + 0.75 * d.growth);
        const diet: Text = if (kind.fisher) "fish and meat" else if (kind.diet == .carnivore) "meat" else "plants";
        const food_tip = if (wild) try print(&tip, "{d:.0} kg of {s} a day.", .{ food, diet }) else try print(&tip, "{d:.0} kg of {s} a day. {d} kill{s}. {s}", .{ food, diet, w.kills, if (w.kills == 1) @as(Text, "") else "s", try group(&extra[0], s, h) });
        const value = if (wild) try print(&buf, "{d}", .{w.kills}) else try print(&buf, "{d:.0} kg", .{food});
        try self.field(fields[3], if (wild) "KILLS" else "EATS", value, ink, food_tip);
    }

    fn meters(self: *Inspector, d: *const an.Dino, plan: *const Plan) !void {
        const names = [_]Text{ "Health", "Comfort", "Fed", "Watered", "Rested" };
        const values = [_]f64{ d.health, plan.wild.comfort, 1 - felt(d.hunger), 1 - felt(d.thirst), 1 - plan.fatigue };
        var note: [96]u8 = undefined;
        // Two wide bars, then the three needs.
        for ([_]usize{ 0, 2 }, [_]usize{ 2, 3 }) |at, count| {
            const y = self.sheet.take(29) orelse continue;
            var space: [3]Rect = undefined;
            const bars = space[0..count];
            clay.row(.{ .x = self.x, .y = y, .w = self.sheet.w, .h = 25 }, 4, ([_]f32{ 0, 0, 0 })[0..count], bars);
            for (bars, 0..) |bar, j| {
                const v = std.math.clamp(values[at + j], 0, 1);
                var buf: [20]u8 = undefined;
                const pct = try print(&buf, "{d:.0}%", .{@round(v * 100)});
                try inspection.meter(self.c, bar.x, y, bar.w, names[at + j], pct, v);
                if (at + j == 0) self.hover(bar.x, y, bar.w, 25, try wounded(d.lame, plan.wound, &note));
            }
        }
    }

    fn control(self: *Inspector, r: Rect, label: Text, action: ?hud.Action, tip: Text, on: bool) !void {
        if (action) |click| {
            try self.c.control(r, label, click, on);
        } else {
            try self.c.outlinedBox(r.x, r.y, r.w, r.h, 3, 0xb9a77a, 0xe9dcc0);
            try self.c.buttonLabel(r.x, r.y, r.w, r.h, label, dim);
        }
        self.hover(r.x, r.y, r.w, r.h, tip);
    }

    fn fit(label: Text) f32 {
        return Canvas.labelWidth(label, kit.body) + 18;
    }

    fn orders(self: *Inspector, s: *const Sim, h: Handle, footer: Rect) !void {
        const b = &s.population.?.herd;
        const w = &b.plans[h.index].wild;
        const d = b.kernel.dinoRow(h.index);
        const data = s.catalog.?.data();
        var buf: [136]u8 = undefined;
        var spay_buf: [64]u8 = undefined;
        var lines: [2]Rect = undefined;
        const reserve = s.isReserve();
        const spay = !w.sterile and !w.spay_wanted;
        if (reserve) lines[0] = footer else clay.column(footer, 4, &.{ 30, 30 }, &lines);
        const follow_w = fit("Follow");
        try self.control(.{ .x = lines[0].x, .y = lines[0].y, .w = follow_w, .h = 30 }, "Follow", .{ .animal_action = .{ .follow = h } }, "Keep the camera on this dinosaur. Y follows the next one.", false);
        {
            // Reserve: beside Follow. Park: at the end of the sale row.
            const play_w = fit("Play");
            const spot = if (reserve) lines[0] else lines[1];
            const px = if (reserve) spot.x + follow_w + 4 else spot.x + spot.w - play_w;
            var tip_buf: [96]u8 = undefined;
            const tip = print(&tip_buf, "Play as this dinosaur ({0s}). {0s} hands it back.", .{self.c.ui.settings.label(.walk_mode)}) catch "Play as this dinosaur.";
            const asleep = d.state == an.DS.DS_SLEEP or w.airborne;
            const r: Rect = .{ .x = px, .y = spot.y, .w = play_w, .h = 30 };
            if (asleep) {
                try self.control(r, "Play", null, "Wait until it is awake and on the ground.", false);
            } else {
                try self.c.featured(r, "Play", .{ .animal_action = .{ .play = h } });
                self.hover(r.x, r.y, r.w, r.h, tip);
            }
        }
        if (reserve) return;
        const helicopter = s.buildings.count(data, .helipad, s.time.tick) > 0;
        var second_label: Text = "Tranquilize";
        var second_action: ?hud.Action = null;
        var second_tip: Text = "";
        if (ranger.reserved(s, h)) {
            second_label = "Ranger assigned";
            second_tip = "A ranger is on the way.";
        } else if (d.state == an.DS.DS_SLEEP) {
            second_label = try dev.costLabel(&buf, "Move ", data.settings.move_cost);
            second_action = if (helicopter) .{ .animal_action = .{ .move = .{ .move = h } } } else null;
            second_tip = if (helicopter) "Airlift this sleeping dinosaur to a spot you right-click." else "Build a helipad to move a sleeping dinosaur.";
        } else if (w.airborne) {
            second_label = "In flight";
            second_tip = "Wait for the dinosaur to land.";
        } else if (wildlife.escaped(s, h)) {
            second_label = "Call a ranger";
            second_action = .{ .animal_action = .{ .ranger = .{ .subject = h, .task = .rescue } } };
            second_tip = "Send a ranger to recover this escaped dinosaur.";
        } else if (sick(d)) {
            second_label = try dev.costLabel(&buf, "Treat ", data.settings.treat_cost);
            second_action = .{ .animal_action = .{ .ranger = .{ .subject = h, .task = .care } } };
            second_tip = "Send a ranger to treat this sick dinosaur.";
        } else {
            second_action = .{ .animal_action = .{ .ranger = .{ .subject = h, .task = .settle } } };
            second_tip = try print(&buf, "Send a ranger to put it to sleep for ${d}, so it can be moved.", .{data.settings.tranq_cost});
        }
        var x = lines[0].x + follow_w + 4;
        const second_w = @min(lines[0].x + lines[0].w - x, fit(second_label));
        try self.control(.{ .x = x, .y = lines[0].y, .w = second_w, .h = 30 }, second_label, second_action, second_tip, false);
        x += second_w + 4;
        if (spay) {
            const label = try dev.costLabel(&spay_buf, if (d.has(sp.MALE)) "Neuter " else "Spay ", wildlife.spayCost(s, h));
            const spay_w = @min(lines[0].x + lines[0].w - x, fit(label));
            try self.control(.{ .x = x, .y = lines[0].y, .w = spay_w, .h = 30 }, label, .{ .animal_action = .{ .spay = h } }, "Send a ranger to prevent breeding permanently. This cannot be undone.", false);
        }
        const who = animal.Sale{ .animal = h };
        const sure = self.c.ui.animal.confirming(who);
        const price = economy.sale(s, h) catch {
            const label = try dev.costLabel(&buf, "Sell ", economy.salePrice(data, data.species[w.species].cost));
            try self.control(.{ .x = lines[1].x, .y = lines[1].y, .w = fit(label), .h = 30 }, label, null, "Only a dinosaur in an exhibit can be sold.", false);
            return;
        };
        const label = try dev.costLabel(&buf, if (sure) "Confirm sale " else "Sell ", price);
        const sell_w = @min(lines[1].w, fit(label));
        try self.control(.{ .x = lines[1].x, .y = lines[1].y, .w = sell_w, .h = 30 }, label, .{ .animal_action = .{ .sell = who } }, "Sell this dinosaur for a tenth of its egg's price. It leaves the park for good.", sure);
        if (sure) {
            const cancel_w = fit("Cancel");
            try self.control(.{ .x = lines[1].x + sell_w + 4, .y = lines[1].y, .w = cancel_w, .h = 30 }, "Cancel", .{ .animal_action = .cancel }, "Keep this dinosaur.", false);
        }
    }

    fn comfort(self: *Inspector, s: *const Sim, h: Handle) !void {
        const b = &s.population.?.herd;
        const w = &b.plans[h.index].wild;
        const def = &s.catalog.?.data().species[w.species];
        const pen = if (s.isReserve()) null else breeding.currentPen(b, h.index);
        const needs = breeding.welfare(b, h.index, if (pen) |*r| r else null);
        var buf: [128]u8 = undefined;
        if (needs.weak) try self.line("- Needs high-security fences", warn, "Ordinary fences will not hold it.");
        if (needs.available < needs.needed) try self.line("- Enclosure too small or crowded", warn, "");
        if (needs.overfull) try self.line("- Too many of its own kind", warn, "");
        if (needs.lonely) try self.line(try print(&buf, "- Wants a group of {d} or more", .{def.social[0]}), warn, "");
        if (needs.need_cover) try self.line("- Wants more trees nearby", warn, "");
        if (needs.predators) try self.line("- Predators in its enclosure", warn, "");
        if (needs.pool_target > 0) {
            const verb: Text = if (needs.pool_target == 48) "Needs" else "Would like";
            try self.line(try print(&buf, "- {s} more swimming water ({d} / {d} m²)", .{ verb, pen.?.pool * 4, needs.pool_target * 4 }), warn, "");
        }
        if (needs.dry) try self.line("- No water to drink in its enclosure", warn, "");
        if (needs.hungry) try self.line("- Hungry or thirsty", warn, "");
        if (needs.beaten) try self.line("- Beaten by a rival", warn, "");
        if (needs.storm) try self.line("- Frightened by the storm", warn, "");
    }

    fn family(self: *Inspector, s: *const Sim, h: Handle, number: u32) !void {
        const b = &s.population.?.herd;
        const w = &b.plans[h.index].wild;
        const d = b.kernel.dinoRow(h.index);
        var buf: [192]u8 = undefined;
        if (w.mother != 0 or w.sire != 0) {
            if (self.sheet.take(row)) |y| {
                var parents: [2]Rect = undefined;
                clay.row(.{ .x = self.x, .y = y, .w = self.sheet.w, .h = row }, 4, &.{ 0, 0 }, &parents);
                for ([_]u32{ w.mother, w.sire }, parents, 0..) |id, r, i| {
                    const x = r.x;
                    const span = r.w;
                    const label: Text = if (i == 0) "Mother" else "Father";
                    if (animal.find(s, id)) |parent| {
                        const name = b.plans[parent.index].wild.label();
                        const title = if (name.len == 0) try print(&buf, "{s} #{d}", .{ label, id }) else try print(&buf, "{s} {s}", .{ label, name });
                        const hot = self.c.area(x, y, span, row, .{ .animal_action = .{ .follow = parent } });
                        try dev.line(self.c, x, kit.capTop(y, 15), span, title, kit.body, if (hot) ink else teal);
                        self.hover(x, y, span, row, "Hatched here. Click to follow this parent.");
                    } else {
                        try dev.line(self.c, x, kit.capTop(y, 15), span, try print(&buf, "{s} {s}", .{ label, if (id == 0) @as(Text, "unknown") else "dead" }), kit.body, dim);
                    }
                }
            }
        }
        const contests = s.isReserve() and d.has(sp.CARNIVORE) and (w.wins > 0 or d.beaten > 0);
        if (w.sterile or w.spay_wanted or d.growth < 1 or !d.has(sp.MALE) or contests) {
            try self.line(try breedingNote(&buf, b, h.index, s.time.tick), if (w.breeding == .ready) good else dim, "");
        }
        for (b.ecology.nests.items) |n| {
            if (n.mother != number and n.sire != number) continue;
            const y = self.sheet.take(row) orelse break;
            const eggs: Text = if (n.count == 1) "egg" else "eggs";
            var when: [40]u8 = undefined;
            const text = try print(&buf, "{d} {s} in the nest. {s}.", .{ n.count, eggs, animal.hatching(&when, n.days) });
            const hot = self.c.area(self.x, y, self.sheet.w, row, .{ .animal_action = .{ .open_nests = n.id } });
            try dev.line(self.c, self.x, kit.capTop(y, 15), self.sheet.w, text, kit.body, if (hot) ink else good);
            self.hover(self.x, y, self.sheet.w, row, "Click to inspect this nest.");
            break;
        }
    }

    fn causeOfDeath(buf: []u8, s: *const Sim, d: *const an.Dino) !Text {
        const b = &s.population.?.herd;
        const data = s.catalog.?.data();
        for (b.kernel.d_live, 0..) |live, i| {
            if (live == 0) continue;
            const w = &b.plans[i].wild;
            if (w.killed_tick != 0 and w.kill_x == d.x and w.kill_z == d.z) {
                if (w.name_len != 0) return print(buf, "Dead: killed by {s}", .{w.label()});
                const kr = b.kernel.dinoRow(i);
                return print(buf, "Dead: killed by {s} #{d:.0}", .{ data.species[w.species].name, kr.number });
            }
        }
        if (d.age > d.life) return "Dead: old age";
        if (d.hunger >= 1.0) return "Dead: starvation";
        if (d.thirst >= 1.0) return "Dead: dehydration";
        return "Dead: its injuries";
    }

    fn body(self: *Inspector, s: *const Sim, h: Handle, number: u32, usual: Text, exhibit: ?exhibits.Card) !void {
        const b = &s.population.?.herd;
        const p = &b.plans[h.index];
        const d = b.kernel.dinoRow(h.index);
        const w = &p.wild;
        const kind = &s.catalog.?.data().species[w.species];
        var buf: [264]u8 = undefined;
        const subtitle = try print(&buf, "{s} {s}{s}{s}", .{ w.temperament(d.number).label(), @tagName(kind.diet), if (w.name_len != 0) @as(Text, ", ") else "", if (w.name_len != 0) usual else "" });
        try self.line(subtitle, dim, kind.desc);
        if (d.has(sp.DEAD)) {
            var cause_buf: [160]u8 = undefined;
            try self.line(try causeOfDeath(&cause_buf, s, d), bad, "");
            if (p.meat_kg > 0.05) {
                const size = 0.4 + 0.6 * d.growth;
                const full_meat = @max(0.01, 0.5 * p.mass_kg * size * size * size);
                const share: f32 = @floatCast(std.math.clamp(p.meat_kg / full_meat, 0, 1));
                if (self.sheet.take(row)) |y| {
                    var cols: [2]Rect = undefined;
                    clay.row(.{ .x = self.x, .y = y, .w = self.sheet.w, .h = row }, 4, &.{ @min(96, self.sheet.w * 0.35), 0 }, &cols);
                    try dev.line(self.c, cols[0].x, kit.capTop(y, 15), cols[0].w, "Meat left", kit.body, ink);
                    try kit.miniBar(self.c, cols[1].x, y + 5, cols[1].w, 12, share, kit.needColor(share));
                }
                try self.line(try print(&buf, "About {d:.0} kg of meat left.", .{@round(p.meat_kg)}), dim, "");
            }
            return;
        }
        try self.stats(s, h);
        const doing = try activity(&buf, s, h);
        var friend_tip: [192]u8 = undefined;
        var friend: Text = "";
        if (!s.isReserve() and p.familiar != 0 and d.state != an.DS.DS_GREET) {
            const name = if (animal.find(s, p.familiar)) |other| b.plans[other.index].wild.label() else "";
            friend = if (name.len != 0) try print(&friend_tip, "Recognizes {s}.", .{name}) else try print(&friend_tip, "Recognizes {s} #{d}.", .{ kind.name, p.familiar });
        }
        try self.line(doing, ink, friend);
        if (!s.isReserve() and wildlife.escaped(s, h)) try self.line("LOOSE IN THE PARK", bad, "");
        if (sick(d)) try self.line(if (self.needs_care) "Sick, needs a ranger" else "Sick", if (self.needs_care) warn else dim, "");
        try self.meters(d, p);
        if (condition.word(p)) |thin| try self.line(thin, if (p.flesh < 0.5) bad else warn, "Fed poorly for days. Thin animals lay fewer eggs and fall ill more easily. Several days of good food bring it back.");
        try self.comfort(s, h);
        if (s.isReserve()) {
            try self.line(try group(&buf, s, h), dim, "");
        } else if (exhibit) |card| {
            const delta = @round((card.draw() - 1) * 100);
            const label = if (!card.on_display) @as(Text, "In a holding pen") else if (delta == 0) try print(&buf, "Exhibit {d:.1} / 10", .{card.mark}) else try print(&buf, "Exhibit {d:.1} / 10, draws {s}{d:.0}% guests", .{ card.mark, if (delta > 0) @as(Text, "+") else "", delta });
            try self.line(label, if (!card.on_display) dim else if (card.mark >= 8.8) good else if (card.mark < 6) warn else ink, card.cause());
        }
        if (self.fish.len != 0) try self.line(self.fish, if (w.water.poor > 0) warn else dim, "");
        try self.family(s, h, number);
    }
};

pub fn draw(c: Canvas, s: *const Sim, h: Handle, number: u32) !void {
    const overlay = @import("../hud/overlay.zig");
    const map = overlay.bounds(c, false);
    const right = c.width - c.inset - 10;
    var max_scroll: f32 = @max(110, c.height - 200);
    if (c.ui.settings.minimap) max_scroll = @min(max_scroll, @max(110, map.top - 64 - 58));
    const dead = s.population.?.herd.kernel.dinoRow(h.index).has(sp.DEAD);
    const footer: f32 = if (dead) 0 else if (s.isReserve()) 30 else 64;
    const frame = 50 + footer;
    const limit = @max(0, max_scroll - footer);
    const area = Rect{ .y = 64, .w = right, .h = 50 + max_scroll };
    var panel = Inspector{
        .c = c,
        .x = right - width + 8,
        .sheet = .{ .y = 0, .top = 0, .bottom = -1, .w = inner },
        .needs_care = !dead and !s.isReserve() and ranger.needsAttention(s, h),
    };
    const w = &s.population.?.herd.plans[h.index].wild;
    var buf: [140]u8 = undefined;
    const usual = try print(&buf, "{s} #{d}", .{ s.catalog.?.data().species[w.species].name, number });
    var fish_buf: [96]u8 = undefined;
    if (!dead and s.catalog.?.data().species[w.species].fisher) panel.fish = try nearbyFish(&fish_buf, s, h);
    const exhibit = if (dead or s.isReserve()) null else exhibits.previewAnimal(s, h.index);
    try panel.body(s, h, number, usual, exhibit);
    if (panel.sheet.y > limit) {
        panel.sheet.y = 0;
        panel.sheet.w -= 16;
        try panel.body(s, h, number, usual, exhibit);
    }
    const content = panel.sheet.y;
    const visible = @min(content, limit);
    const card = clay.anchor(area, width, frame + visible, .end, .start);
    try c.plate(card.x, card.y, card.w, card.h);
    const head_rect = Rect{ .x = card.x + 8, .y = card.y + 8, .w = inner, .h = header_height };
    try panel.header(head_rect, h, w, usual, dead);
    const body_y = card.y + 42;
    const page: usize = @intFromFloat(@ceil(visible / row));
    const extra: usize = @intFromFloat(@ceil((content - visible) / row));
    const offset = try c.scrollbar(panel.x + inner - 12, body_y, visible, page, page + extra);
    panel.sheet.top = body_y;
    panel.sheet.y = body_y - @min(content - visible, f(offset) * row);
    panel.sheet.bottom = body_y + visible;
    try panel.body(s, h, number, usual, exhibit);
    if (!dead) try panel.orders(s, h, .{ .x = card.x + 8, .y = body_y + visible, .w = inner, .h = footer });
    try panel.tooltip();
}

test "Clay keeps the animal close button fixed when renaming" {
    const t = std.testing;
    var ui = hud.Ui{};
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    const c = Canvas{ .ui = &ui, .mesh = &mesh, .width = 716, .height = 660 };
    var panel = Inspector{ .c = c, .x = 350, .sheet = undefined };
    const strip = Rect{ .x = panel.x, .y = 72, .w = inner, .h = header_height };
    var close: ?Rect = null;
    for ([_]bool{ false, true }) |typing| {
        ui.animal.typing = typing;
        mesh.clear();
        ui.used = 0;
        try panel.header(strip, .{ .kind = .dinosaur, .index = 1, .generation = 1 }, &.{}, "Pachycephalosaurus #12345", false);
        const hits = ui.hits[0..ui.used];
        try t.expectEqual(2, hits.len);
        try t.expect(hits[1].action == .close);
        try t.expect(hits[0].rect.x + hits[0].rect.w < hits[1].rect.x);
        if (close) |prev| try t.expectEqualDeep(prev, hits[1].rect);
        close = hits[1].rect;
    }
}

test {
    _ = @import("animal_parity_test.zig");
}
