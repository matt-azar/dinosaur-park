//! An arrival is a whole party. Its composition is stable while it waits for
//! room, and its needs, spending money and looks are rolled at admission.
//! No generator state or half-admitted party has to go into a save.
const std = @import("std");
const rules = @import("content").rules;
const park = @import("park");
const g = park.guests;
const Rng = park.rng.Rng;
const catalog = @import("../../integration/catalog.zig");
const Data = catalog.Data;
const Prices = @import("../economy/prices.zig").Prices;
const GuestBatch = @import("guests.zig").GuestBatch;
const dinos = @import("../dinosaurs/dinos.zig");
const hatch = @import("../dinosaurs/hatch.zig");
const clock = @import("../../integration/clock.zig");

pub const Age = @import("../economy/prices.zig").Age;
pub const Taste = enum { nature, thrill, family, learner };
pub const Kind = enum { couple, family, alone, single_parent, seniors, grandparents, friends };

pub const Member = struct {
    age: Age = .adult,
    taste: Taste = .nature,
    wealthy: bool = false,
    ticket: u32 = 0,
    cash: u32 = 0,
    male: bool = false,
    variant: u8 = 0,
    za: u16 = 0,
    wa: u8 = 0,
    height: f64 = 1,
    frame: f64 = 1,
    stride: f64 = 1,
    hunger: f64 = 0,
    thirst: f64 = 0,
    bladder: f64 = 0,
    energy: f64 = 1,
    think: f64 = 0,
    wait: f64 = 0,
};

pub const Party = struct {
    kind: Kind,
    tourist: bool,
    size: u8,
    members: [5]Member = @splat(.{}),
    purse: u32 = 0, // pooled spending money after tickets
    tickets: u32 = 0,
    duration: u32, // the leader's visit, in ticks
};

const Composition = struct {
    weight: u16,
    kind: Kind,
    ages: []const Age,

    fn paired(self: Composition) bool {
        return switch (self.kind) {
            .couple, .family, .seniors, .grandparents => true,
            else => false,
        };
    }
};

// Party.KINDS. The individual slots, not the party weights, determine
// Prices.mean(). Keep the two in step (tested below).
pub const kinds = [_]Composition{
    .{ .weight = 226, .kind = .couple, .ages = &.{ .adult, .adult } },
    .{ .weight = 149, .kind = .family, .ages = &.{ .adult, .adult, .child, .child } },
    .{ .weight = 166, .kind = .family, .ages = &.{ .adult, .adult, .child } },
    .{ .weight = 128, .kind = .alone, .ages = &.{.adult} },
    .{ .weight = 46, .kind = .single_parent, .ages = &.{ .adult, .child } },
    .{ .weight = 38, .kind = .single_parent, .ages = &.{ .adult, .child, .child } },
    .{ .weight = 67, .kind = .seniors, .ages = &.{ .senior, .senior } },
    .{ .weight = 27, .kind = .family, .ages = &.{ .adult, .adult, .child, .child, .child } },
    .{ .weight = 29, .kind = .grandparents, .ages = &.{ .senior, .senior, .child } },
    .{ .weight = 34, .kind = .friends, .ages = &.{ .adult, .adult } },
    .{ .weight = 22, .kind = .friends, .ages = &.{ .senior, .senior } },
    .{ .weight = 12, .kind = .friends, .ages = &.{ .adult, .adult, .adult } },
    .{ .weight = 12, .kind = .friends, .ages = &.{ .adult, .adult, .adult, .adult } },
    .{ .weight = 43, .kind = .alone, .ages = &.{.senior} },
};

const total_weight = blk: {
    var sum: u16 = 0;
    for (kinds) |c| sum += c.weight;
    break :blk sum;
};

// Keep each composition's original interval within the single RNG draw.
const ticket_kinds = blk: {
    var table: [total_weight]u8 = undefined;
    var first: usize = 0;
    for (kinds, 0..) |c, i| {
        @memset(table[first..][0..c.weight], @intCast(i));
        first += c.weight;
    }
    break :blk table;
};

const marketing = @import("../economy/marketing.zig");
pub const Mix = struct {
    families: f64 = 0,
    thrill: f64 = 0,
    nature: f64 = 0,
    learners: f64 = 0,
    seniors: f64 = 0,
    wealthy: f64 = 0,

    pub fn at(m: *const marketing.State, now: u64, day: u64) Mix {
        var mix: Mix = .{};
        inline for (marketing.audiences) |a| @field(mix, @tagName(a.id)) = m.strength(a.id, now, day);
        return mix;
    }
};

pub fn select(sequence: u32, mix: Mix) u8 {
    if (mix.families == 0 and mix.seniors == 0 and mix.thrill == 0) return plainIndex(sequence);
    var weights: [kinds.len]f64 = undefined;
    var sum: f64 = 0;
    for (kinds, &weights) |c, *weight| {
        const child = std.mem.findScalar(Age, c.ages, .child) != null;
        const senior = c.ages[0] == .senior;
        var factor: f64 = 1;
        if (child) factor += 2 * mix.families;
        if (senior) factor += 3 * mix.seniors;
        if (!child and !senior) factor += 1.5 * mix.thrill;
        weight.* = factor * @as(f64, @floatFromInt(c.weight));
        sum += weight.*;
    }
    var rng = park.rng.at(park.world.get().seed, sequence, 0, 0x7061727479);
    var ticket = rng.float() * sum;
    for (weights, 0..) |weight, i| {
        if (ticket < weight) return @intCast(i);
        ticket -= weight;
    }
    return kinds.len - 1;
}

fn composition(sequence: u32) Composition {
    return kinds[plainIndex(sequence)];
}

fn plainIndex(sequence: u32) u8 {
    var rng = park.rng.at(park.world.get().seed, sequence, 0, 0x7061727479);
    return ticket_kinds[@intCast(rng.below(total_weight))];
}

test "every arrival ticket selects the same party as the weighted walk" {
    for (ticket_kinds, 0..) |actual, draw| {
        var ticket = draw;
        for (kinds, 0..) |c, i| {
            if (ticket < c.weight) {
                try std.testing.expectEqual(i, actual);
                break;
            }
            ticket -= c.weight;
        } else return error.InvalidTicket;
    }
}

pub fn sizeFor(sequence: u32) u8 {
    return @intCast(composition(sequence).ages.len);
}

// Account for the paired slots before assigning the remaining guests.
const male_share = blk: {
    var share: [3]f64 = undefined;
    for ([_]f64{ 32567.0 / 63753.0, 67154.0 / 137244.0, 10332.0 / 25549.0 }, 0..) |target, i| {
        var all: f64 = 0;
        var paired: f64 = 0;
        for (kinds) |c| {
            for (c.ages, 0..) |age, j| {
                if (@backingInt(age) != i) continue;
                all += @floatFromInt(c.weight);
                if (j < 2 and c.paired()) paired += @floatFromInt(c.weight);
            }
        }
        share[i] = (all * target - paired * 0.5) / (all - paired);
    }
    break :blk share;
};

fn preference(rng: *Rng, age: Age, kids: bool, mix: Mix) Taste {
    // Taste.WEIGHTS in script order, before Taste.roll applies TASTE_PUSH.
    const weights: [4]u8 = switch (age) {
        .child => .{ 35, 15, 40, 10 },
        .adult => if (kids) .{ 15, 20, 50, 15 } else .{ 40, 30, 5, 25 },
        .senior => if (kids) .{ 5, 30, 40, 25 } else .{ 10, 45, 5, 40 },
    };
    if (mix.thrill + mix.nature + mix.families + mix.learners > 0) {
        const push = [4]f64{ mix.thrill * @as(f64, if (age == .adult) 1 else 0.5), mix.nature, 0.5 * mix.families, mix.learners };
        var draw = rng.float() * (1 + push[0] + push[1] + push[2] + push[3]);
        for (weights, push, [_]Taste{ .thrill, .nature, .family, .learner }) |weight, extra, taste| {
            draw -= @as(f64, @floatFromInt(weight)) / 100 + extra;
            if (draw < 0) return taste;
        }
        return .learner;
    }
    var draw = rng.below(100);
    for (weights, [_]Taste{ .thrill, .nature, .family, .learner }) |weight, taste| {
        if (draw < weight) return taste;
        draw -= weight;
    }
    unreachable;
}

/// A visit has one budget that includes a ticket at the anchor price. A
/// dearer ticket leaves less to spend inside, a cheaper one more, so the
/// gate and the stands compete for the same money (2026-12-21).
fn afterTicket(data: *const Data, age: Age, cash: u32, ticket: u32) u32 {
    const s = &data.settings;
    const share: f64 = switch (age) {
        .adult => 1,
        .child => s.child_ticket,
        .senior => s.senior_ticket,
    };
    const planned: u32 = @intFromFloat(@round(s.fee_anchor * share));
    return (cash + planned) -| ticket;
}

fn spending(rng: *Rng, age: Age, tourist: bool) u32 {
    if (age == .child) return @intCast(30 + rng.below(91));
    const cash = if (tourist) 500 + rng.below(2301) else 120 + rng.below(381);
    return @intCast(if (age == .senior) cash * 6 / 5 else cash);
}

fn appearance(rng: *Rng, m: *Member) void {
    const child = m.age == .child;
    const senior = m.age == .senior;
    m.variant = switch (m.age) {
        .adult => @as(u8, if (m.male) 0 else 4) + @as(u8, @intCast(rng.below(4))),
        .child => if (m.male) 8 else 9,
        .senior => if (m.male) 10 else 11,
    };
    const spread: f64 = if (child) 0.18 else 0.07;
    m.height = 1 + rng.range(-spread, spread);
    m.frame = rng.range(0.92, 1.08);
    m.stride = rng.range(0.9, 1.1);
    if (senior) m.stride *= 0.86;
    const gray = (senior and rng.float() < 0.82) or (m.age == .adult and rng.float() < 0.08);
    const hair = if (gray) 6 + rng.below(2) else rng.below(6);
    var gait = 1 + rng.below(7);
    if (child and rng.below(2) == 0) gait |= 8;
    m.za = @intCast(rng.below(14) | (rng.below(8) << 4) | (gait << 7));
    m.wa = @intCast(rng.below(6) | (hair << 3));
}

pub fn roll(data: *const Data, prices: *const Prices, sequence: u32) Party {
    return rollSelected(data, prices, sequence, plainIndex(sequence), .{});
}

pub fn rollSelected(data: *const Data, prices: *const Prices, sequence: u32, index: u8, mix: Mix) Party {
    const c = kinds[index];
    var rng = park.world.get().random(sequence, 0x617272697665);
    const visit: f64 = if (c.ages[0] == .senior) 0.85 else 1;
    var party = Party{
        .kind = c.kind,
        .tourist = rng.float() < 0.45,
        .size = @intCast(c.ages.len),
        .duration = @intFromFloat(@ceil(rng.range(0.5, 1.1) * data.settings.day_length * visit * clock.HZ)),
    };
    const kids = std.mem.findScalar(Age, c.ages, .child) != null;
    for (c.ages, 0..) |age, i| {
        const male = if (i < 2 and c.paired())
            (if (i == 0) rng.below(2) == 0 else !party.members[0].male)
        else
            rng.float() < male_share[@backingInt(age)];
        const m = &party.members[i];
        m.* = .{
            .age = age,
            .male = male,
            .taste = preference(&rng, age, kids, mix),
            .ticket = prices.ticket(age),
            .cash = afterTicket(data, age, spending(&rng, age, party.tourist), prices.ticket(age)),
            .hunger = rng.range(0, 0.35),
            .thirst = rng.range(0, 0.3),
            .bladder = rng.range(0, 0.3),
            .energy = rng.range(0.85, 1),
            .think = rng.range(0, 0.5),
            .wait = rng.range(0.2, 1),
        };
        appearance(&rng, m);
        if (age != .child and mix.wealthy > 0) {
            var money = park.rng.at(park.world.get().seed, sequence, i, 0x6d61726b6574);
            if (money.float() < 0.5 * mix.wealthy) {
                m.wealthy = true;
                m.cash = @max(500, m.cash) * 2;
            }
        }
        party.tickets += m.ticket;
        party.purse += m.cash;
    }
    return party;
}

const slots = [_][2]f64{ .{ 0.55, -0.55 }, .{ -0.55, -0.55 }, .{ 0, -1.1 }, .{ 0.55, -1.6 } };

/// Population.admit has set the gate position and graph version. A follower
/// references the leader's kernel slot, never an offset from its own slot.
pub fn install(batch: *GuestBatch, id: usize, leader: usize, party: *const Party, index: usize) void {
    std.debug.assert(index < party.size and (id == leader) == (index == 0));
    const m = &party.members[index];
    const row = batch.kernel.d[id * g.ROW ..][0..g.ROW];
    row[g.FLAGS] = if (party.size > 1) g.USED | g.IN_PARK | g.GROUP else g.USED | g.IN_PARK;
    row[g.STATE] = g.S_PAUSE;
    row[g.LEADER] = if (index == 0) -1 else @floatFromInt(leader);
    row[g.STANDBY] = -1;
    if (index != 0) {
        const slot: [2]f64 = if (party.size == 2) .{ 0.62, -0.08 } else slots[index - 1];
        row[g.SLOTX] = slot[0];
        row[g.SLOTZ] = slot[1];
    }
    row[g.VARIANT] = @floatFromInt(m.variant);
    row[g.FRAME] = m.frame;
    row[g.SCALE] = m.height * switch (m.age) {
        .child => @as(f64, 0.72),
        .adult => 1,
        .senior => 0.97,
    };
    row[g.STRIDEK] = m.stride;
    row[g.ZA] = @floatFromInt(m.za);
    row[g.WA] = @floatFromInt(m.wa);
    row[g.SPEED] = switch (m.age) {
        .child => 1.5,
        .adult => 1.4,
        .senior => 1,
    };
    row[g.TIRE] = switch (m.age) {
        .child => 1.0 / 420.0,
        .adult => 1.0 / 320.0,
        .senior => 1.0 / 230.0,
    };
    row[g.HUNGER] = m.hunger;
    row[g.THIRST] = m.thirst;
    row[g.BLADDER] = m.bladder;
    row[g.ENERGY] = m.energy;
    row[g.THINK] = m.think;
    row[g.WAIT] = m.wait;
}

/// DIN1 retains the unscaled model measurements and catalog scale. Two
/// species using the same rig can still have different adult sizes. Compare
/// in catalog precision since imported scales may be stored as doubles.
/// An animal saved before its species was rescaled keeps the old scale, so
/// fall back to the one species that uses its rig.
pub fn speciesIndex(data: *const Data, growth: dinos.Growth) ?u16 {
    const model = hatch.modelOf(growth) orelse return null;
    var only: ?u16 = null;
    var count: usize = 0;
    for (data.species, 0..) |*species, i| {
        if (!std.mem.eql(u8, species.model, model)) continue;
        if (species.scale == @as(f32, @floatCast(growth.scale))) return @intCast(i);
        only = @intCast(i);
        count += 1;
    }
    return if (count == 1) only else null;
}

pub fn wow(species: *const catalog.Species, d: *const park.animals.Dino) f64 {
    return wowWithBuzz(species, d, 1);
}

pub fn wowWithBuzz(species: *const catalog.Species, d: *const park.animals.Dino, buzz: f64) f64 {
    if (d.has(park.spatial.DEAD)) return 0;
    var factor = 0.6 + 0.4 * d.growth;
    // A full-grown imported animal with no recorded age is not a hatchling.
    if (d.age < 2 and d.growth < 1) factor = @max(factor, 1.0 + 0.5 * buzz * (1 - d.age / 2));
    if (g.int(d.dflags) & park.animals.DF.DF_SICK != 0 or d.state == park.animals.DS.DS_SLEEP) factor *= 0.5;
    return @as(f64, species.wow) * factor;
}

pub const Demand = struct {
    cap: u32 = 0,
    rate: f64 = 0, // individuals per game second
    displayed: u32 = 0,
    species: u16 = 0,
    attraction: f64 = 0,
    price_factor: f64 = 1,
    fair_fee: f64 = 0,
    market_factor: f64 = 1,
    review_factor: f64 = 0.8,
    plain: f64 = 0,
    ease: f64 = 1,
    storm_factor: f64 = 1,

    /// Day guests at a fair ticket. The windows show this one, so that
    /// stepping the price doesn't reveal what guests think is fair.
    pub fn draw(self: *const Demand) u32 {
        return @intFromFloat(@round(@as(f64, @floatFromInt(self.cap)) / self.price_factor));
    }
};

const Animal = struct {
    id: u16,
    species: u16,
    region: i32,
    value: f64,

    fn older(herd: *const dinos.DinoBatch, a: Animal, b: Animal) bool {
        const an = herd.kernel.dinoRow(a.id).number;
        const bn = herd.kernel.dinoRow(b.id).number;
        return if (an == bn) a.id < b.id else an < bn;
    }

    fn byGroup(herd: *const dinos.DinoBatch, a: Animal, b: Animal) bool {
        if (a.species != b.species) return a.species < b.species;
        if (a.region != b.region) return a.region < b.region;
        return if (a.value == b.value) older(herd, a, b) else a.value > b.value;
    }
};

const extra_draw = rules.extra_draw;

/// The guest forecast can request the strongest contributions from
/// the actual demand calculation, including zeroes for off-show animals.
/// The simulation itself never sorts or stores a separate leaderboard.
pub const Contribution = struct {
    slot: u16,
    species: u16,
    region: i32,
    share: f64,
    points: f64,
    mark: ?f64 = null,
};
pub const Highlights = struct {
    entrances: u8 = 0,
    base: f64 = 0,
    variety: f64 = 1,
    total: usize = 0,
    top: [12]Contribution = undefined,

    pub fn items(self: *const Highlights) []const Contribution {
        return self.top[0..@min(self.total, self.top.len)];
    }

    fn record(self: *Highlights, a: Animal, share: f64) void {
        const points = a.value * share;
        var i = @min(self.total, self.top.len);
        self.total += 1;
        while (i != 0 and self.top[i - 1].points < points) : (i -= 1) {
            if (i < self.top.len) self.top[i] = self.top[i - 1];
        }
        if (i < self.top.len) self.top[i] = .{ .slot = a.id, .species = a.species, .region = a.region, .share = share, .points = points };
    }
};

pub fn countExhibits(data: *const Data, herd: *const dinos.DinoBatch, cards: ?*const @import("exhibits.zig").State, result: *Demand) void {
    countWithDetails(data, herd, cards, result, null);
}

pub fn countWithDetails(data: *const Data, herd: *const dinos.DinoBatch, cards: ?*const @import("exhibits.zig").State, result: *Demand, details: ?*Highlights) void {
    if (herd.slots == 0) return;
    const map = &park.world.get().map;
    map.settle();
    var rows: [dinos.max_slots]Animal = undefined;
    var n: usize = 0;
    for (herd.kernel.d_live, 0..) |live, id| {
        if (live == 0) continue;
        const d = herd.kernel.dinoRow(id);
        if (d.has(park.spatial.DEAD)) continue;
        const plan = &herd.plans[id];
        const species = speciesIndex(data, plan.growth) orelse continue;
        const region = @import("exhibits.zig").regionOf(herd, id);
        const quality = if (cards) |table| (if (table.card(region)) |c| c.draw() else @as(f64, 0)) else 1;
        rows[n] = .{ .id = @intCast(id), .species = species, .region = if (quality > 0) region else -1, .value = quality };
        n += 1;
    }

    // DIN1 has no stored hatch bonus. Reconstruct the discount from living
    // residents in release order, including any currently off display. A
    // reused kernel slot need not belong to the oldest dinosaur.
    std.mem.sortUnstable(Animal, rows[0..n], herd, Animal.older);
    var buzz: [256]f64 = @splat(1);
    for (rows[0..n]) |a| {
        if (a.region >= 0) {
            var entry = a;
            entry.value *= wowWithBuzz(&data.species[a.species], herd.kernel.dinoRow(a.id), buzz[a.species]);
            rows[result.displayed] = entry;
            result.displayed += 1;
        } else if (details) |info| info.record(a, 0);
        buzz[a.species] *= extra_draw;
    }

    // Count the strongest animals first up to the species' preferred group
    // in each region. Each additional animal earns 70% of the prior share.
    const show = rows[0..result.displayed];
    std.mem.sortUnstable(Animal, show, herd, Animal.byGroup);
    var base: f64 = 0;
    var first: usize = 0;
    var share: f64 = 1;
    for (show, 0..) |a, i| {
        const new_species = i == 0 or a.species != show[i - 1].species;
        if (new_species) result.species += 1;
        if (new_species or a.region != show[i - 1].region) {
            first = i;
            share = 1;
        }
        if (i - first >= data.species[a.species].social[1]) share *= extra_draw;
        base += a.value * share;
        if (details) |info| info.record(a, share);
    }
    const variety = 1 + rules.variety_bonus * @as(f64, @floatFromInt(result.species -| 1));
    result.attraction = base * variety;
    if (details) |info| {
        info.base = base;
        info.variety = variety;
    }
}

/// Base draw before marketing and weather. Reviews change the rate, prices
/// the rate and the capacity.
pub fn demand(data: *const Data, prices: *const Prices, herd: *const dinos.DinoBatch, gates: u8, rating: ?f64) Demand {
    var result: Demand = .{};
    countExhibits(data, herd, null, &result);
    return scale(data, prices, gates, rating, 1, result);
}

/// The adult ticket guests expect to pay. It starts from the anchor price
/// and rises with what the park offers (its draw) and its reviews, so the
/// best price grows as the park does. A new park with a few animals is
/// worth about $250, a large park with a dozen species about $400.
pub fn fairFee(data: *const Data, attraction: f64, rating: ?f64) f64 {
    const offer = 0.85 + 0.25 * std.math.log2(1 + @max(0, attraction) / 40);
    const reviews = 0.6 + 0.5 * std.math.clamp(rating orelse 0.8, 0, 1);
    return data.settings.fee_anchor * std.math.clamp(offer * reviews, 0.6, 2);
}

/// Demand from the mean ticket against the fair one at the default child
/// and senior shares, on the curve every price follows (prices.demand).
/// Discounts lower the mean and bring more guests.
pub fn priceFactor(data: *const Data, prices: *const Prices, fair_fee: f64) f64 {
    const s = &data.settings;
    const share = (696 * s.child_ticket + 1500 + 279 * s.senior_ticket) / 2475;
    const ratio = prices.mean() / @max(1, fair_fee * share);
    return @max(0.02, @import("../economy/prices.zig").demand(ratio));
}

/// Guest limit from the public rating: 0.9 at a poor 0.5, 1 at 0.75 and
/// 1.1 at a perfect score. A park without reviews keeps its limit.
pub fn standing(rating: ?f64) f64 {
    const score = rating orelse return 1;
    return 0.7 + 0.4 * std.math.clamp(score, 0, 1);
}

/// ParkSim.report applies marketing once before the same soft cap for both
/// capacity and arrival rate. An extra entrance multiplies the eased result.
pub fn scale(data: *const Data, prices: *const Prices, gates: u8, rating: ?f64, market: f64, base: Demand) Demand {
    var result = base;
    const plain = (rules.base_cap + result.attraction * rules.cap_per_wow) * market;
    const eased = if (plain <= rules.ease_from) plain else rules.ease_from + rules.ease_span * @log(1 + (plain - rules.ease_from) / rules.ease_span);
    const entrances: f64 = @floatFromInt(gates);
    const reviews = if (rating) |score| 0.4 + std.math.clamp(score, 0, 1) else 0.8;
    result.fair_fee = fairFee(data, result.attraction, rating);
    result.price_factor = priceFactor(data, prices, result.fair_fee);
    result.plain = plain * entrances;
    result.ease = eased / plain;
    result.market_factor = market;
    result.review_factor = reviews;
    // The ticket turns guests away at a full park too, so a park at its
    // limit cannot raise the price for free, and good reviews let a full
    // park hold more guests, so amenities, scenery and care pay there too
    // (economy tuning, 2026-12-21).
    result.cap = @intFromFloat(eased * entrances * result.price_factor * standing(rating));
    result.rate = (rules.base_rate + result.attraction * rules.rate_per_wow) * market * result.ease * entrances * reviews * result.price_factor;
    return result;
}

const t = std.testing;
const fixture = @import("../dinosaurs/behavior_test.zig");
const Population = @import("../simulation/population.zig").Population;

test "party mix matches concessions and queued sizes survive a change of tick" {
    defer park.world.shutdown();
    var book = try catalog.Catalog.defaults(t.allocator);
    defer book.deinit();
    const data = book.data();
    var prices = Prices.init(data);
    prices.fee = 157;
    prices.child = 0.35;
    prices.senior = 0.65;
    var people: u32 = 0;
    var sales: u32 = 0;
    for (kinds) |c| {
        for (c.ages) |age| {
            people += c.weight;
            sales += c.weight * prices.ticket(age);
        }
    }
    try t.expectEqual(2475, people);
    try t.expectEqual(@as(f64, @floatFromInt(sales)) / @as(f64, @floatFromInt(people)), prices.mean());
    const world = park.world.get();
    world.seed = 567;
    var seen: [7]bool = @splat(false);
    var tastes: [4]bool = @splat(false);
    for (0..512) |n| {
        const sequence: u32 = @intCast(n);
        const size = sizeFor(sequence);
        world.tick += 17;
        const party = roll(data, &prices, sequence);
        try t.expectEqualDeep(party, roll(data, &prices, sequence));
        try t.expectEqual(size, party.size);
        seen[@backingInt(party.kind)] = true;
        if (composition(sequence).paired()) try t.expect(party.members[0].male != party.members[1].male);
        const visit: f64 = if (party.members[0].age == .senior) 0.85 else 1;
        const full = data.settings.day_length * clock.HZ * visit;
        const duration: f64 = @floatFromInt(party.duration);
        try t.expect(duration >= 0.5 * full and duration <= @ceil(1.1 * full));
        var cash: u32 = 0;
        var tickets: u32 = 0;
        for (party.members[0..size]) |member| {
            tastes[@backingInt(member.taste)] = true;
            try t.expectEqual(prices.ticket(member.age), member.ticket);
            const range: [2]u32 = switch (member.age) {
                .child => .{ 30, 120 },
                .adult => if (party.tourist) .{ 500, 2800 } else .{ 120, 500 },
                .senior => if (party.tourist) .{ 600, 3360 } else .{ 144, 600 },
            };
            try t.expect(member.cash >= afterTicket(data, member.age, range[0], member.ticket) and member.cash <= afterTicket(data, member.age, range[1], member.ticket));
            cash += member.cash;
            tickets += member.ticket;
        }
        try t.expectEqual(cash, party.purse);
        try t.expectEqual(tickets, party.tickets);
    }
    try t.expect(std.mem.allEqual(bool, &seen, true) and std.mem.allEqual(bool, &tastes, true));
}

test "arrival installs real follower links and needs in checkpointed kernel rows" {
    defer park.world.shutdown();
    _ = try fixture.exhibit();
    var book = try catalog.Catalog.defaults(t.allocator);
    defer book.deinit();
    const data = book.data();
    const prices = Prices.init(data);
    var p = try Population.empty(t.allocator);
    defer p.deinit();
    var batch = try GuestBatch.empty(11);
    defer batch.deinit();
    var number: u32 = 0;
    for (1..6) |size| {
        var seq: u32 = 0;
        while (sizeFor(seq) != size) seq += 1;
        const party = roll(data, &prices, seq);
        var leader: @import("../simulation/entities.zig").Handle = undefined;
        for (party.members[0..size], 0..) |member, index| {
            number += 1;
            const handle = try p.admit(&batch, .{ .x = 7, .y = 0, .z = 21, .number = number });
            if (index == 0) leader = handle else p.registry.get(handle).?.leader = leader;
            install(&batch, handle.index, leader.index, &party, index);
            const row = batch.kernel.d[handle.index * g.ROW ..][0..g.ROW];
            try t.expectEqual(index > 0, row[g.LEADER] >= 0);
            try t.expectEqual(size > 1, g.int(row[g.FLAGS]) & g.GROUP != 0);
            try t.expectEqual(member.energy, row[g.ENERGY]);
            try t.expect(row[g.WAIT] >= 0.2 and row[g.WAIT] <= 1);
            try t.expect(row[g.THINK] >= 0 and row[g.THINK] <= 0.5);
            try t.expectEqual(11, row[g.ROUTE_VER]);
            if (index != 0) try t.expectEqual(if (size == 2) @as(f64, -0.08) else slots[index - 1][1], row[g.SLOTZ]);
        }
    }
    try p.validate(&batch);
    var out = std.Io.Writer.Allocating.init(t.allocator);
    defer out.deinit();
    try batch.writeState(&out.writer);
    var loaded = try GuestBatch.restore(out.written());
    defer loaded.deinit();
    try p.validate(&loaded);
    var events = loaded.kernel.needs(clock.TICK, loaded.every, loaded.budget);
    defer events.deinit();
    for (0..number) |id| {
        const before = batch.kernel.d[id * g.ROW ..][0..g.ROW];
        const after = loaded.kernel.d[id * g.ROW ..][0..g.ROW];
        try t.expect(after[g.ENERGY] < before[g.ENERGY] and after[g.HUNGER] > before[g.HUNGER]);
    }
}

fn fencedExhibit() !*park.map.Map {
    const map = try fixture.exhibit();
    for (3..14) |i| {
        for ([_]usize{ 3, 14 }) |edge| {
            try t.expect(map.setEdge(0, @intCast(edge * fixture.side + i), park.map.FENCE_HIGH));
            try t.expect(map.setEdge(1, @intCast(i * (fixture.side + 1) + edge), park.map.FENCE_HIGH));
        }
    }
    return map;
}

test "exhibit demand counts visible residents, variety, newborns, prices, reviews and gates" {
    defer park.world.shutdown();
    const map = try fencedExhibit();
    var book = try catalog.Catalog.defaults(t.allocator);
    defer book.deinit();
    const data = book.data();
    var prices = Prices.init(data);
    var p = try Population.empty(t.allocator);
    defer p.deinit();
    const herd = &p.herd;
    const single = try hatch.spawn(&p, data, .{ .species = "edmontosaurus", .x = 6, .z = 6 });
    const baby = demand(data, &prices, herd, 1, null);
    try t.expectEqual(1, baby.displayed);
    try t.expectEqual(1.5, baby.attraction);
    const d = herd.kernel.dinoRow(single.index);
    d.age = 2;
    d.growth = 0.5;
    try t.expectEqual(0.8, demand(data, &prices, herd, 1, null).attraction);
    d.dflags = park.animals.DF.DF_SICK;
    try t.expectEqual(0.4, demand(data, &prices, herd, 1, null).attraction);
    d.dflags = 0;
    d.growth = 1;
    _ = try hatch.spawn(&p, data, .{ .species = "deinonychus", .x = 10, .z = 10 });
    const both = demand(data, &prices, herd, 1, null);
    try t.expectEqual(2, both.species);
    try t.expectApproxEqAbs((1.0 + 1.5 * 1.5) * (1 + rules.variety_bonus), both.attraction, 1e-10);
    try t.expectEqual(0, demand(data, &prices, herd, 0, 1).cap);
    try t.expectEqual(0, demand(data, &prices, herd, 0, 1).rate);
    try t.expectEqual(2 * both.rate, demand(data, &prices, herd, 2, null).rate);
    // Poor reviews halve the rate and also lower the fair ticket.
    const panned = demand(data, &prices, herd, 1, 0);
    try t.expect(panned.fair_fee < both.fair_fee);
    try t.expectApproxEqRel(both.rate * 0.5 * panned.price_factor / both.price_factor, panned.rate, 1e-12);
    prices.fee *= 3;
    const expensive = demand(data, &prices, herd, 1, null);
    try t.expect(expensive.cap < both.cap);
    try t.expect(expensive.rate < both.rate);
    try t.expect(map.setEdge(0, 3 * fixture.side + 6, park.map.FENCE_NONE));
    try t.expectEqual(0, demand(data, &prices, herd, 1, null).displayed);
}

test "newborn discount uses release order and the strongest exhibit members count first" {
    defer park.world.shutdown();
    _ = try fencedExhibit();
    var book = try catalog.Catalog.defaults(t.allocator);
    defer book.deinit();
    var data = book.data().*;
    var species = data.species[try hatch.speciesIndex(&data, "edmontosaurus")];
    species.wow = 100;
    species.social = .{ 1, 1 };
    data.species = &.{species};
    const prices = Prices.init(&data);
    var p = try Population.empty(t.allocator);
    defer p.deinit();
    var batch = try GuestBatch.empty(11);
    defer batch.deinit();
    const first: hatch.Request = .{ .species = species.id, .x = 6, .z = 6 };
    const removed = try hatch.spawn(&p, &data, first);
    const older = try hatch.spawn(&p, &data, .{ .species = species.id, .x = 10, .z = 10 });
    try t.expect(try p.remove(&batch, removed));
    const younger = try hatch.spawn(&p, &data, first);
    try t.expect(younger.index < older.index);
    const herd = &p.herd;
    const d = herd.kernel.dinoRow(younger.index);
    // The younger animal occupies the earlier slot. Half the draw while
    // asleep, even if it is also sick. It gets both 70% discounts.
    d.state = park.animals.DS.DS_SLEEP;
    d.dflags = park.animals.DF.DF_SICK;
    const draw = demand(&data, &prices, herd, 1, null);
    try t.expectApproxEqAbs(150 + 135 * 0.5 * 0.7, draw.attraction, 1e-10);
    const plain = (rules.base_cap + draw.attraction * rules.cap_per_wow) * draw.price_factor;
    try t.expect(draw.cap > 200 and @as(f64, @floatFromInt(draw.cap)) < @floor(plain));
    try t.expect(draw.rate < (rules.base_rate + draw.attraction * rules.rate_per_wow) * 0.8 * draw.price_factor);
    d.flags = @floatFromInt(g.int(d.flags) | park.spatial.CARRIED);
    try t.expectEqual(150, demand(&data, &prices, herd, 1, null).attraction);
    d.flags = park.spatial.DEAD;
    try t.expectEqual(1, demand(&data, &prices, herd, 1, null).displayed);
}
