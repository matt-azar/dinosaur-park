//! What a played animal can tell about another animal, a carcass or a nest
//! in its reach (Matt, 2026-12-21: "The information should be what the
//! dinosaur would actually "know", such as the other dinosaur's relation to
//! itself (e.g., mother)"). Kinship it grew up with, its herd, and what it
//! can see or smell. Never a figure, a name the park gave or a price.
//! Reads the simulation and changes nothing. One mechanic for parks,
//! reserves and missions, and for dinosaurs, goats and pigs alike.
const std = @import("std");
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const SF = an.SF;
const ST = an.ST;
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Batch = @import("../dinosaurs/dinos.zig").DinoBatch;
const eco = @import("../dinosaurs/ecology.zig");
const breeding = @import("../dinosaurs/breeding.zig");
const damage = @import("../dinosaurs/dino_damage.zig");
const carrion = @import("../dinosaurs/animal_carrion.zig");
const hunting = @import("../dinosaurs/hunting_select.zig");
const nest_site = @import("../dinosaurs/nest_site.zig");
const strike = @import("../dinosaurs/strike.zig");
const ai = @import("../dinosaurs/behavior.zig");
const control = @import("../dinosaurs/animal_control.zig");
const stock_birth = @import("../wildlife/stock_birth.zig");
const played = @import("played_animal.zig");
const Text = []const u8;

/// A living animal, a carcass or (`egg`) a nest by its id.
pub const Target = played.Target;

pub const Tone = enum { plain, kin, danger };

pub const Card = struct {
    /// What it is to the animal: "Your mother".
    title: Text = "",
    tone: Tone = .plain,
    buf: [96]u8 = undefined,
    len: usize = 0,
    lines: [4]Text = undefined,
    used: usize = 0,

    /// "Adult female Triceratops".
    pub fn kind(self: *const Card) Text {
        return self.buf[0..self.len];
    }
    pub fn notes(self: *const Card) []const Text {
        return self.lines[0..self.used];
    }
    fn describe(self: *Card, comptime fmt: Text, args: anytype) void {
        const text = std.fmt.bufPrint(&self.buf, fmt, args) catch return;
        self.len = text.len;
    }
    /// The first four notes are kept, so the ones that matter go first.
    fn note(self: *Card, line: Text) void {
        if (self.used == self.lines.len) return;
        self.lines[self.used] = line;
        self.used += 1;
    }
};

/// The played animal as a row, on the ground and able to look around.
const Me = struct { b: *const Batch, row: usize, stock: bool, x: f64, z: f64 };

fn looker(s: *const Simulation) ?Me {
    const t = played.target(s) orelse return null;
    if (t == .egg or played.flying(s) or s.population == null) return null;
    const b = &s.population.?.herd;
    const stock = t == .stock;
    const row = if (stock) control.stockRow(s, t.stock) orelse return null else blk: {
        if (!s.population.?.registry.contains(t.dinosaur)) return null;
        break :blk @as(usize, t.dinosaur.index);
    };
    const k = b.kernel;
    if (stock) return .{ .b = b, .row = row, .stock = true, .x = k.stockRow(row).x, .z = k.stockRow(row).z };
    return .{ .b = b, .row = row, .stock = false, .x = k.dinoRow(row).x, .z = k.dinoRow(row).z };
}

/// The animal its attack would hit now (`strike.marked`).
pub fn prey(s: *const Simulation) ?Target {
    const me = looker(s) orelse return null;
    const manual = if (me.stock) me.b.stock.social[me.row].manual else me.b.plans[me.row].wild.manual;
    return named(s, strike.marked(me.b, me.row, me.stock, manual, played.input(s).yaw) orelse return null);
}

/// What E inspects: the living animal ahead, else a carcass or a nest
/// ahead, else the animal beside or behind that a tail would hit.
pub fn focus(s: *const Simulation) ?Target {
    const me = looker(s) orelse return null;
    const yaw = played.input(s).yaw;
    if (strike.faced(me.b, me.row, me.stock, yaw, false)) |entry| return named(s, entry);
    if (strike.faced(me.b, me.row, me.stock, yaw, true)) |entry| return named(s, entry);
    return nestAhead(me, yaw) orelse prey(s);
}

fn named(s: *const Simulation, entry: sp.Entry) ?Target {
    const p = &s.population.?;
    if (entry.kind() == sp.DINO) return .{ .dinosaur = p.registry.handle(.dinosaur, entry.row()) orelse return null };
    return .{ .stock = @intFromFloat(p.herd.kernel.stockRow(entry.row()).number) };
}

fn nestRadius(b: *const Batch, n: *const eco.Nest) f64 {
    return 1.05 * @as(f64, nest_site.size(b.ecology.species[n.species].bulk));
}

fn center(cell: u32) struct { x: f64, z: f64 } {
    const m = &park.world.get().map;
    const at = m.cellCenter(@rem(@as(i64, cell), m.n), @divTrunc(@as(i64, cell), m.n));
    return .{ .x = at.x, .z = at.z };
}

fn nestAhead(me: Me, yaw: f64) ?Target {
    const g = an.Ground.now();
    const length = strike.vicinity(me.b, me.row, me.stock);
    var best: ?Target = null;
    var nearest = std.math.inf(f64);
    for (me.b.ecology.nests.items) |*n| {
        const at = center(n.cell);
        const dx = at.x - me.x;
        const dz = at.z - me.z;
        const gap = an.hyp(dx, dz);
        const radius = nestRadius(me.b, n);
        // Standing over the eggs counts, whichever way it looks.
        if (gap >= length + radius or gap >= nearest) continue;
        if (gap > radius + 0.5 and (dx * @sin(yaw) + dz * @cos(yaw)) / gap < strike.arc) continue;
        if (!g.clear(me.x, me.z, at.x, at.z)) continue;
        nearest = gap;
        best = .{ .egg = n.id };
    }
    return best;
}

/// Where a target is drawn and how wide its ring is.
pub const Place = struct { x: f64, y: f64, z: f64, radius: f64 };

pub fn place(s: *const Simulation, t: Target) ?Place {
    const p = &(s.population orelse return null);
    const b = &p.herd;
    const a = s.time.alpha();
    switch (t) {
        .dinosaur => |h| {
            if (!p.registry.contains(h)) return null;
            const d = b.kernel.dinoRow(h.index);
            if (d.has(sp.CARRIED | sp.GONE)) return null;
            return .{ .x = d.px + (d.x - d.px) * a, .y = d.py + (d.y - d.py) * a, .z = d.pz + (d.z - d.pz) * a, .radius = strike.bodyRadius(b, false, d, h.index) * 0.75 };
        },
        .stock => |n| {
            const o = control.stockAt(s, n) orelse return null;
            if (o.has(SF.SF_GONE)) return null;
            return .{ .x = o.px + (o.x - o.px) * a, .y = o.py + (o.y - o.py) * a, .z = o.pz + (o.z - o.pz) * a, .radius = 0.9 };
        },
        .egg => |id| {
            const n = &b.ecology.nests.items[b.ecology.index(id) orelse return null];
            const at = center(n.cell);
            return .{ .x = at.x, .y = park.world.get().map.groundY(at.x, at.z), .z = at.z, .radius = nestRadius(b, n) * 1.25 };
        },
    }
}

/// Whether an inspected target is still close enough to sense: a little
/// past the reach E needs, so a step back does not close the card.
pub fn near(s: *const Simulation, t: Target) bool {
    const me = looker(s) orelse return false;
    const at = place(s, t) orelse return false;
    return an.hyp(at.x - me.x, at.z - me.z) < strike.vicinity(me.b, me.row, me.stock) * 1.5 + at.radius / 0.75 + 1;
}

pub fn read(s: *const Simulation, t: Target) ?Card {
    const me = looker(s) orelse return null;
    if (place(s, t) == null) return null;
    var c = Card{};
    switch (t) {
        .dinosaur => |h| if (me.stock) dinosaurToStock(s, me, h.index, &c) else dinosaur(s, me, h.index, &c),
        .stock => |n| livestock(me, control.stockRow(s, n) orelse return null, &c),
        .egg => |id| nest(s, me, &me.b.ecology.nests.items[me.b.ecology.index(id) orelse return null], &c),
    }
    return c;
}

fn speciesName(s: *const Simulation, species: u8) Text {
    const data = (s.catalog orelse return "dinosaur").data();
    return if (species < data.species.len) data.species[species].name else "dinosaur";
}

fn stage(growth: f64, age: f64, life: f64) Text {
    if (growth < 0.25) return "Newborn";
    if (growth < 0.6) return "Young";
    if (growth < 1) return "Nearly grown";
    return if (age > life * 0.9) "Old" else "Adult";
}

fn sex(male: bool) Text {
    return if (male) "male" else "female";
}

fn number(d: *const an.Dino) u32 {
    return @intFromFloat(d.number);
}

const Kin = enum { mother, father, daughter, son, sister, brother, mate };

/// Family by hatch number. A mother is known for life. A father and his
/// young, and a mate, know each other while they share a herd.
fn kin(b: *const Batch, m: usize, i: usize) ?Kin {
    const mine = &b.plans[m].wild;
    const theirs = &b.plans[i].wild;
    if (mine.species != theirs.species) return null;
    const d = b.kernel.dinoRow(i);
    const own = number(b.kernel.dinoRow(m));
    const other = number(d);
    const male = d.has(sp.MALE);
    const together = breeding.together(b, m, i);
    if (mine.mother != 0 and mine.mother == other) return .mother;
    if (theirs.mother != 0 and theirs.mother == own) return if (male) .son else .daughter;
    if (mine.mother != 0 and mine.mother == theirs.mother) return if (male) .brother else .sister;
    if (!together) return null;
    if (mine.sire != 0 and mine.sire == other) return .father;
    if (theirs.sire != 0 and theirs.sire == own) return if (male) .son else .daughter;
    // Eggs or living young of both.
    for (b.ecology.nests.items) |*n| if (n.species == mine.species and pair(n.mother, n.sire, own, other)) return .mate;
    for (b.kernel.d_live, 0..) |live, j| {
        if (live == 0 or b.kernel.dinoRow(j).has(sp.DEAD)) continue;
        const w = &b.plans[j].wild;
        if (w.species == mine.species and pair(w.mother, w.sire, own, other)) return .mate;
    }
    return null;
}

fn pair(mother: u32, sire: u32, a: u32, b: u32) bool {
    if (mother == 0 or sire == 0) return false;
    return (mother == a and sire == b) or (mother == b and sire == a);
}

fn kinTitle(k: Kin) Text {
    return switch (k) {
        .mother => "Your mother",
        .father => "Your father",
        .daughter => "Your daughter",
        .son => "Your son",
        .sister => "Your sister",
        .brother => "Your brother",
        .mate => "Your mate",
    };
}

fn dinosaur(s: *const Simulation, me: Me, i: usize, c: *Card) void {
    const b = me.b;
    const k = b.kernel;
    const m = k.dinoRow(me.row);
    const d = k.dinoRow(i);
    const mine = &b.plans[me.row].wild;
    const w = &b.plans[i].wild;
    const dead = d.has(sp.DEAD);
    const hunter = m.has(sp.CARNIVORE);
    const same = mine.species == w.species;
    const family = kin(b, me.row, i);
    const together = same and breeding.together(b, me.row, i);
    const old = stage(d.growth, d.age, d.life);
    if (dead) c.describe("Dead {s} {s}", .{ sex(d.has(sp.MALE)), speciesName(s, w.species) }) else c.describe("{s} {s} {s}", .{ old, sex(d.has(sp.MALE)), speciesName(s, w.species) });
    if (family) |f| {
        c.title = kinTitle(f);
        c.tone = .kin;
    } else if (dead) {
        c.title = if (together) (if (hunter) "One of your pack" else "One of your herd") else "A carcass";
    } else if (together) {
        c.tone = .kin;
        c.title = if (w.leader == number(d)) (if (hunter) "The leader of your pack" else "The leader of your herd") else if (hunter) "A pack mate" else "A herd mate";
    } else if (same) {
        c.title = if (m.has(sp.MALE) and d.has(sp.MALE) and @min(m.growth, d.growth) >= 1) "A rival male" else "A stranger of your kind";
    } else if (d.has(sp.CARNIVORE)) {
        const ratio = damage.bodyMass(b, i) / damage.bodyMass(b, me.row);
        const small = ratio < 0.25;
        c.title = if (hunter) (if (small) "A smaller hunter" else if (ratio > 1.5) "A bigger hunter. Keep away" else "A rival hunter") else if (small) "A hunter too small to fear" else "A hunter. Keep away";
        if (!small) c.tone = .danger;
    } else {
        c.title = if (!hunter) "Another plant eater" else if (hunting.manages(b, me.row, i)) "Prey" else "Prey, too strong to take alone";
    }
    if (dead) return meat(c, hunter, b.plans[i].meat_kg, b.plans[i].mass_kg, b.plans[i].dead_s / carrion.dinosaurLife(b, i));

    const state = ai.state(d);
    const at_me = d.skip == @as(f64, @floatFromInt(me.row));
    switch (state) {
        .hunt, .ambush => if (at_me and !d.has(sp.AFTER_STOCK)) alarm(c, "Hunting you") else c.note("On the hunt"),
        .fight, .defend => if (at_me) alarm(c, "Ready to fight you"),
        .flee => c.note("Frightened"),
        .rampage => alarm(c, "In a rage"),
        .greet => if (at_me) c.note("Glad to see you"),
        else => {},
    }
    if (same and breeding.canSire(b, me.row) and breeding.receptive(b, i)) c.note("Ready to mate");
    for (b.ecology.nests.items) |*n| {
        if (n.species != w.species or (n.mother != number(d) and !(d.has(sp.MALE) and d.has(sp.CARNIVORE) and n.sire == number(d)))) continue;
        const at = center(n.cell);
        if (an.hyp(at.x - d.x, at.z - d.z) > 24) continue;
        c.note(if (d.has(sp.MALE)) "Guarding his eggs" else "Guarding her eggs");
        break;
    }
    body(c, d.health, d.hunger, d.thirst, @as(u32, @intFromFloat(d.dflags)) & an.DF.DF_SICK != 0);
    if (together and family != null and w.leader == number(d)) c.note(if (hunter) "Leads your pack" else "Leads your herd");
    if (together and w.leader == number(m) and w.leader != number(d)) c.note("Follows you");
    switch (state) {
        .sleep => c.note("Asleep"),
        .doze, .bask => c.note("Resting"),
        .eat => c.note("Eating"),
        .drink => c.note("Drinking"),
        .play => c.note("Playing"),
        else => {},
    }
    if (together) {
        c.note(switch (w.temperament(d.number)) {
            .sociable => "Likes company",
            .watchful => "Always on watch",
            .curious => "Curious about everything",
            .easygoing => "Hard to upset",
        });
    } else if (same and d.growth >= 1 and m.growth >= 1) {
        const size = damage.bodyMass(b, i) / damage.bodyMass(b, me.row);
        if (size > 1.05) c.note("Bigger than you") else if (size < 0.95) c.note("Smaller than you");
    }
}

fn alarm(c: *Card, line: Text) void {
    c.tone = .danger;
    c.note(line);
}

/// Wounds show, and hunger, thirst and sickness smell. No figures.
fn body(c: *Card, health: f64, hunger: f64, thirst: f64, sick: bool) void {
    if (health < 0.35) c.note("Badly hurt") else if (health < 0.75) c.note("Hurt");
    if (sick) c.note("Smells sick");
    if (hunger > 0.6) c.note("Hungry");
    if (thirst > 0.6) c.note("Thirsty");
}

/// `aged`: the share of its time before it spoils that has passed.
fn meat(c: *Card, hunter: bool, left: f64, full: f64, aged: f64) void {
    if (!hunter) return;
    c.note(if (left <= 1) "Nothing left to eat" else if (left < full * 0.1) "Little meat left" else if (aged > 0.7) "Meat, soon spoiled" else "Meat for the taking");
}

fn stockName(a: *const an.Stock) Text {
    const pig = a.kind == @as(f64, @floatFromInt(sp.PIG));
    if (a.growth < 1) return if (pig) "piglet" else "kid";
    if (a.has(SF.SF_MALE)) return if (pig) "boar" else "billy goat";
    return if (pig) "sow" else "nanny goat";
}

fn livestock(me: Me, i: usize, c: *Card) void {
    const b = me.b;
    const k = b.kernel;
    const a = k.stockRow(i);
    const dead = a.has(SF.SF_DEAD);
    const old = if (dead) "Dead" else if (a.growth < 1) (if (a.has(SF.SF_MALE)) "Male" else "Female") else if (a.age > a.life * 0.9) "Old" else "Grown";
    c.describe("{s} {s}", .{ old, stockName(a) });
    if (!me.stock) {
        const hunter = k.dinoRow(me.row).has(sp.CARNIVORE);
        c.title = if (dead) "A carcass" else if (hunter) "Prey" else "Small and harmless";
        if (dead) return meat(c, hunter, b.stock.extra[i].meat_kg, @import("../dinosaurs/dino_damage.zig").stockMeat(b, a), b.stock.extra[i].dead_s / carrion.livestockLife(b));
    } else {
        const m = k.stockRow(me.row);
        const male = a.has(SF.SF_MALE);
        const together = a.kind == m.kind and a.region == m.region and a.band != 0 and a.band == m.band;
        c.tone = .kin;
        // The link to a mother lasts until the young one is grown.
        if (m.mother == @as(f64, @floatFromInt(i))) {
            c.title = "Your mother";
        } else if (a.mother == @as(f64, @floatFromInt(me.row))) {
            c.title = if (male) "Your son" else "Your daughter";
        } else if (a.mother >= 0 and a.mother == m.mother) {
            c.title = if (male) "Your brother" else "Your sister";
        } else if (together) {
            c.title = "A herd mate";
        } else {
            c.tone = .plain;
            c.title = if (dead) "A carcass" else if (a.kind == m.kind) "A stranger of your kind" else "Small and harmless";
        }
        if (dead) return;
        if (a.kind == m.kind and stock_birth.canSire(b, me.row) and stock_birth.receptive(b, i)) c.note("Ready to mate");
    }
    body(c, a.health, a.hunger, a.thirst, b.stock.illness[i].left > 0);
    if (a.state == ST.ST_FLEE) c.note("Frightened");
    if (a.state == ST.ST_REST) c.note("Resting");
    if (a.state == ST.ST_GRAZE) c.note("Grazing");
}

fn dinosaurToStock(s: *const Simulation, me: Me, i: usize, c: *Card) void {
    const d = me.b.kernel.dinoRow(i);
    const w = &me.b.plans[i].wild;
    const dead = d.has(sp.DEAD);
    const hunter = d.has(sp.CARNIVORE);
    c.describe("{s} {s} {s}", .{ if (dead) "Dead" else stage(d.growth, d.age, d.life), sex(d.has(sp.MALE)), speciesName(s, w.species) });
    c.title = if (dead) "A carcass" else if (hunter) "A hunter. Keep away" else "Huge, but no hunter";
    if (dead) return;
    if (hunter) c.tone = .danger;
    if (hunter and ai.state(d) == .hunt and d.has(sp.AFTER_STOCK) and d.target == @as(f64, @floatFromInt(me.row))) alarm(c, "Hunting you");
    body(c, d.health, d.hunger, d.thirst, @as(u32, @intFromFloat(d.dflags)) & an.DF.DF_SICK != 0);
    if (ai.state(d) == .sleep) c.note("Asleep");
}

fn nest(s: *const Simulation, me: Me, n: *const eco.Nest, c: *Card) void {
    c.describe("{d} {s} egg{s}", .{ n.count, speciesName(s, n.species), if (n.count == 1) "" else "s" });
    c.title = "Another animal's nest";
    const b = me.b;
    if (me.stock) {
        if (b.kernel.stockRow(me.row).kind == sp.PIG) c.note("Good to eat");
        return;
    }
    const d = b.kernel.dinoRow(me.row);
    const mine = &b.plans[me.row].wild;
    if (n.species != mine.species) {
        if (@import("../dinosaurs/herd.zig").eatsEggs(b, me.row)) c.note("Good to eat");
        return;
    }
    c.tone = .kin;
    const own = n.mother == number(d) or n.sire == number(d);
    const herd_nest = if (b.kernel.env.reserve) n.band != 0 and n.band == mine.band else true;
    if (own) c.title = "Your eggs" else if (mine.mother != 0 and n.mother == mine.mother) c.title = "Your mother's eggs" else if (herd_nest) c.title = if (d.has(sp.CARNIVORE)) "Your pack's eggs" else "Your herd's eggs" else {
        c.tone = .plain;
        c.title = "A stranger's eggs";
    }
    // A parent feels them stir.
    if (own) c.note(if (n.days < 1) "They will hatch soon" else "Not ready to hatch");
}

test {
    _ = @import("played_sense_test.zig");
}
