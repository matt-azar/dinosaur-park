//! A party shares a purse. Quote once at the counter and keep that result
//! through service, even if the player changes the price during the visit.
const std = @import("std");
const catalog = @import("../../integration/catalog.zig");
const price_list = @import("../economy/prices.zig");
const Category = @import("../economy/finance.zig").Category;
const rng = @import("park").rng;
const Data = catalog.Data;
const Prices = price_list.Prices;
const Service = catalog.Service;
const Item = @import("content").building.Item;

pub const Buyer = struct {
    age: price_list.Age = .adult,
    wealthy: bool = false,
    taste: @import("visitor_arrivals.zig").Taste = .nature,
    hunger: f64 = 0,
    thirst: f64 = 0,
    bladder: f64 = 0,
    happiness: f64 = 0.6,
    excitement: f64 = 0.7,
    bought_souvenir: bool = false,
    mascot_pull: f64 = 0,
    unseen: u16 = 0,
    wanted: [4]u64 = @splat(0),
    tour_left: bool = false,
    /// Fixed for a whole visit, so a party that finds a stand too dear
    /// doesn't change its mind by asking again.
    thrift: u64 = 0,

    /// The price against what this buyer would call fair. Tourists, happy
    /// guests and hungry ones pay more. A child has no tourist bonus.
    fn ratio(self: Buyer, price: u32, fair: u32, service: Service, tourist: bool) f64 {
        const need = switch (service) {
            .hunger => self.hunger,
            .meal => @max(self.hunger, self.thirst),
            .thirst => self.thirst,
            else => 0,
        };
        const wealth: f64 = if ((self.wealthy or tourist) and self.age != .child) 1.3 else 1;
        const urgency: f64 = if (service == .souvenir) 1 + 0.2 * self.mascot_pull else 1 + 0.4 * std.math.clamp((need - 0.65) / 0.3, 0, 1);
        return dollars(price) / @max(1, dollars(fair) * wealth * (1 + 0.4 * (self.happiness - 0.5)) * urgency);
    }

    /// Does this party pay the posted price? Everyone does at a fair one,
    /// fewer with every step above it.
    pub fn accepts(self: Buyer, price: u32, fair: u32, kind: u16, service: Service, tourist: bool) bool {
        if (price == 0) return true;
        var random = rng.at(self.thrift, 0, kind, 0x64656172);
        return random.float() < price_list.demand(self.ratio(price, fair, service, tourist));
    }

    fn wants(self: Buyer, service: Service) bool {
        return switch (service) {
            .hunger => self.hunger > 0.3,
            .thirst => self.thirst > 0.3,
            .bladder => self.bladder > 0.3,
            .first_aid => false,
            .meal => self.hunger > 0.3 or self.thirst > 0.3,
            .souvenir => !self.bought_souvenir and self.excitement > 0.3,
            else => true,
        };
    }

    fn appeal(self: Buyer, it: Item, tourist: bool) f64 {
        const age = switch (self.age) {
            .child => @as(usize, 0),
            .adult => 1,
            .senior => 2,
        };
        const taste = switch (self.taste) {
            inline else => |tag| @field(it.taste, @tagName(tag)),
        };
        return @as(f64, it.age[age]) + taste + (if (tourist) it.tourist else 0);
    }

    fn mood(self: Buyer, tourist: bool) f64 {
        const pull = std.math.clamp((self.excitement - 0.3) / 0.8, 0, 1);
        const extra: f64 = if (self.age == .child or tourist) 0.1 else 0;
        return @min(0.95, 0.45 + 0.45 * pull + extra);
    }
};

pub const Reason = enum { no_interest, unsupported, too_expensive, insufficient_cash, accepted };

pub const Sale = struct {
    category: Category,
    amount: u32 = 0,
    // Bit zero is the leader. Someone may pay a high price and still
    // complain. A party out of money has no price complaint.
    served: u8 = 0,
    refused: u8 = 0,
    overpriced: u8 = 0,
    // Mark every shopper as having visited, including those who leave
    // empty-handed. Lookers are browsed & ~(served | refused).
    browsed: u8 = 0,
    spent: [5]u32 = @splat(0),
    items: [5]?u16 = @splat(null),
    extras: [5][2]?u16 = @splat(.{ null, null }),
    nights: u8 = 0,
    booking: ?@import("visitor_receipts.zig").Booking = null,
    reason: Reason = .no_interest,

    fn pay(self: *Sale, i: usize, price: u32, fair: u32) void {
        self.reason = .accepted;
        self.served |= bit(i);
        self.amount += price;
        self.spent[i] += price;
        if (dollars(price) > 1.3 * dollars(fair)) self.overpriced |= bit(i);
    }

    fn reject(self: *Sale, i: usize, reason: Reason) void {
        if (reason == .too_expensive) self.refused |= bit(i);
        if (self.served == 0 and (self.refused == 0 or reason == .too_expensive)) self.reason = reason;
    }
};

fn dollars(n: u32) f64 {
    return @floatFromInt(n);
}
fn bit(i: usize) u8 {
    return @as(u8, 1) << @intCast(i);
}
fn mask(n: usize) u8 {
    return bit(n) - 1;
}

pub fn category(service: Service) Category {
    return switch (service) {
        .souvenir => .souvenirs,
        .tour, .view => .tours,
        .museum => .museum,
        .room => .resort,
        else => .food,
    };
}

// ShopItems.basket. At most three different items, priced individually.
// The catalog limits a shop to 256 items. The party's next buyer sees
// only the cash left after this basket.
fn browse(s: *Sale, data: *const Data, prices: *const Prices, kind: u16, buyer: Buyer, member: usize, tourist: bool, purse: u32, seed: u64) void {
    const items = data.buildings[kind].items;
    var random = rng.at(seed, member, kind, 0x73686f70);
    const mood = buyer.mood(tourist);
    var picked = std.StaticBitSet(256).empty;
    var weights: [256]f64 = undefined;
    for (0..3) |order| {
        const left = purse - s.amount;
        var liked: f64 = 0;
        var tempted: f64 = 0;
        var priced_out = false;
        var last: ?usize = null;
        var offered: f64 = 0;
        for (items, 0..) |it, j| {
            weights[j] = 0;
            const a = buyer.appeal(it, tourist);
            if (a <= 0 or picked.isSet(j)) continue;
            liked += a;
            const price = prices.item(data, kind, j);
            const fit = price_list.demand(buyer.ratio(price, prices.fairItem(data, kind, j), .souvenir, tourist));
            if (fit < 0.75) priced_out = true;
            // Beyond about twice the fair price nobody considers it.
            if (fit < 0.12 or price > left) continue;
            const reach = std.math.clamp(dollars(left) / @max(1, 5 * dollars(price)), 0.25, 1);
            weights[j] = a * fit * reach;
            tempted += weights[j];
            offered += a * fit;
            last = j;
        }
        if (last == null) {
            if (order == 0 and liked > 0) s.reject(member, if (priced_out) .too_expensive else .insufficient_cash);
            return;
        }
        const odds = @min(0.97, mood * tempted / liked);
        if (order == 0 and random.float() >= odds) {
            // Exclude disinterest from the shop's price-refusal count.
            if (priced_out and odds < mood and random.float() * (1 - odds) < mood - odds) s.reject(member, .too_expensive);
            return;
        }
        var roll = random.float() * tempted;
        var choice = last.?;
        for (weights[0..items.len], 0..) |w, j| {
            if (w == 0) continue;
            roll -= w;
            if (roll <= 0) {
                choice = j;
                break;
            }
        }
        picked.set(choice);
        if (order == 0) s.items[member] = @intCast(choice) else s.extras[member][order - 1] = @intCast(choice);
        s.pay(member, prices.item(data, kind, choice), prices.fairItem(data, kind, choice));
        // A cheap shop sells second and third items too.
        if (random.float() >= 0.35 * mood * offered / liked) return;
    }
}

// Visitor.resort_plan books one room for the entire party and takes
// payment for every night up front, leaving 10% of the purse for outings.
fn room(s: *Sale, leader: Buyer, count: usize, tourist: bool, price: u32, fair: u32, purse: u32, seed: u64) void {
    if (leader.age == .child) return;
    const ratio = dollars(price) / @max(1, dollars(fair));
    const travel: f64 = if (tourist) 1.3 else 0.35;
    const chance = std.math.clamp((leader.happiness - 0.45) * 2, 0, 1) * travel * price_list.demand(ratio);
    var random = rng.at(seed, 0, 0, 0x726f6f6d);
    if (price != 0 and random.float() >= chance) {
        if (ratio > 1.15 and leader.happiness > 0.6) s.reject(0, .too_expensive);
        return;
    }
    const budget = @as(u64, purse) * 9 / 10;
    if (price > budget) return s.reject(0, .insufficient_cash);
    const booking = @import("visitor_receipts.zig").Booking{
        .tourist = tourist,
        .happiness = leader.happiness,
        .unseen = leader.unseen,
        .wanted = leader.wanted,
        .tour_left = leader.tour_left,
        .price = price,
        .fair = fair,
        .purse = purse,
    };
    const nights = booking.reasons().nights;
    if (nights == 0) return s.reject(0, .insufficient_cash);
    s.booking = booking;
    s.nights = nights;
    s.pay(0, price * nights, fair * nights);
    s.served = mask(count);
}

/// Pure quote at a venue door. The host debits the leader once, then
/// applies service to the selected members. No pointers escape the call.
pub fn quote(data: *const Data, prices: *const Prices, kind: u16, service: Service, buyers: []const Buyer, tourist: bool, purse: u32, seed: u64) Sale {
    var s = Sale{ .category = category(service) };
    if (buyers.len == 0) return s;
    if (buyers.len > 5 or kind >= data.buildings.len) return .{ .category = s.category, .reason = .unsupported };
    const b = &data.buildings[kind];
    const platform = service == .view and (b.kind == .viewing or b.kind == .dome);
    if (!platform and !b.supports(service)) return .{ .category = s.category, .reason = .unsupported };
    const leader = buyers[0];
    if (service == .souvenir) {
        for (buyers, 0..) |buyer, i| {
            if (buyer.bought_souvenir or (i != 0 and !buyer.wants(service))) continue;
            s.browsed |= bit(i);
            browse(&s, data, prices, kind, buyer, i, tourist or buyer.wealthy, purse, seed);
        }
        return s;
    }
    const main = b.serves == service;
    const price = if (main) prices.price(data, kind) else if (service == .meal) prices.meal(data, kind) else 0;
    const fair = if (main) prices.fair(data, kind) else if (service == .meal) prices.fairMeal(data, kind) else 0;
    if (service == .room) {
        room(&s, leader, buyers.len, tourist or leader.wealthy, price, fair, purse, seed);
        return s;
    }
    // The leader decides what the party will pay. Tours and attractions
    // need seats for everyone. Followers still opt in at free counters.
    if (!leader.accepts(price, fair, kind, service, tourist)) {
        s.reject(0, .too_expensive);
        return s;
    }
    const group = service == .view or service == .tour or service == .museum or service == .play;
    if (price > purse or (group and price * buyers.len > purse)) {
        s.reject(0, .insufficient_cash);
        return s;
    }
    for (buyers, 0..) |buyer, i| {
        if (i != 0 and !buyer.wants(service)) continue;
        if (price > purse - s.amount) break;
        s.pay(i, price, fair);
    }
    return s;
}

const t = std.testing;
const typeIndex = @import("../buildings/building_records.zig").typeIndex;

test "only interested diners share the purse, extra services have their own prices" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    const d = c.data();
    var p = Prices.init(d);
    const diners = [_]Buyer{ .{ .hunger = 0.9 }, .{}, .{ .thirst = 0.6 }, .{ .hunger = 0.7 } };
    const restaurant = try typeIndex(d, "restaurant");
    const resort = try typeIndex(d, "resort");
    const lunch = quote(d, &p, restaurant, .meal, &diners, false, 125, 0);
    try t.expectEqual(0b0101, lunch.served);
    try t.expectEqual(120, lunch.amount);
    try t.expectEqual([5]u32{ 60, 0, 60, 0, 0 }, lunch.spent);
    try t.expectEqual(.food, lunch.category);
    const toilet = quote(d, &p, restaurant, .bladder, &diners, false, 0, 0);
    try t.expectEqual(0b0001, toilet.served);
    try t.expectEqual(0, toilet.amount);
    const group = [_]Buyer{ .{}, .{ .bladder = 0.3 }, .{ .bladder = 0.31 } };
    try t.expectEqual(0b101, quote(d, &p, restaurant, .bladder, &group, false, 0, 0).served);
    const clinic = try typeIndex(d, "first_aid");
    try t.expectEqual(0b001, quote(d, &p, clinic, .first_aid, &group, false, 0, 0).served);
    try t.expectEqual(.unsupported, quote(d, &p, restaurant, .souvenir, &diners, false, 400, 0).reason);
    try p.apply(d, .{ .key = "resort/meal", .value = 30 }, 2);
    const meal = quote(d, &p, resort, .meal, &diners, false, 100, 0);
    try t.expectEqual(90, meal.amount);
    try t.expectEqual(.food, meal.category);
    try t.expectEqual(0b1101, meal.served);
    try t.expectEqual(0, meal.nights);
}

test "distinguish high prices from low cash, urgency and tourist wealth" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    const d = c.data();
    var p = Prices.init(d);
    const drinks = try typeIndex(d, "drinks_stand");
    try p.apply(d, .{ .key = "drinks_stand", .value = 17 }, 1);
    const ordinary = quote(d, &p, drinks, .thirst, &.{.{}}, false, 50, 0);
    try t.expectEqual(.too_expensive, ordinary.reason);
    try t.expectEqual(1, ordinary.refused);
    try t.expectEqual(0, ordinary.amount);
    const tourist = quote(d, &p, drinks, .thirst, &.{.{}}, true, 50, 0);
    try t.expectEqual(.accepted, tourist.reason);
    try t.expectEqual(1, tourist.overpriced);
    const child = quote(d, &p, drinks, .thirst, &.{.{ .age = .child }}, true, 50, 0);
    try t.expectEqual(.too_expensive, child.reason);
    const urgent = quote(d, &p, drinks, .thirst, &.{.{ .thirst = 0.9 }}, false, 50, 0);
    try t.expectEqual(17, urgent.amount);
    const poor = quote(d, &p, drinks, .thirst, &.{.{ .thirst = 0.9 }}, false, 16, 0);
    try t.expectEqual(.insufficient_cash, poor.reason);
    try t.expectEqual(0, poor.refused);
    try p.apply(d, .{ .key = "drinks_stand", .value = 0 }, 2);
    // A free drink still has to appeal to each follower.
    try t.expectEqual(0b101, quote(d, &p, drinks, .thirst, &.{ .{}, .{ .thirst = 0.3 }, .{ .thirst = 0.31 } }, false, 0, 0).served);
}

test "whole parties must fit the museum, safari and balloon fare" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    const d = c.data();
    const p = Prices.init(d);
    const guests: [5]Buyer = @splat(.{});
    for ([_][]const u8{ "tour_station", "balloon_field", "fossil_museum" }, [_]Service{ .tour, .view, .museum }, [_]Category{ .tours, .tours, .museum }) |name, service, account| {
        const kind = try typeIndex(d, name);
        const fare = p.price(d, kind) * @as(u32, guests.len);
        const low = quote(d, &p, kind, service, &guests, false, fare - 1, 0);
        try t.expectEqual(.insufficient_cash, low.reason);
        try t.expectEqual(0, low.served);
        try t.expectEqual(0, low.amount);
        const paid = quote(d, &p, kind, service, &guests, false, fare, 0);
        try t.expectEqual(account, paid.category);
        try t.expectEqual(fare, paid.amount);
        try t.expectEqual(31, paid.served);
    }
    for ([_][]const u8{ "viewing_tower", "viewing_platform", "dome_entrance", "viewing_dome" }) |name| {
        const free = quote(d, &p, try typeIndex(d, name), .view, &guests, false, 0, 0);
        try t.expectEqual(31, free.served);
        try t.expectEqual(0, free.amount);
    }
}

test "one resort room covers the whole party and leaves a spending allowance" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    const d = c.data();
    var p = Prices.init(d);
    const resort = try typeIndex(d, "resort");
    const guests = [_]Buyer{ .{ .happiness = 1, .unseen = 3 }, .{ .age = .child } };
    const stay = quote(d, &p, resort, .room, &guests, true, 3000, 0);
    try t.expectEqual(.resort, stay.category);
    try t.expectEqual(5, stay.nights);
    try t.expectEqual(3, stay.served);
    try t.expectEqual(1250, stay.amount);
    try t.expectEqual(0, stay.spent[1]);
    const short = quote(d, &p, resort, .room, &guests, true, 800, 0);
    try t.expectEqual(2, short.nights);
    try t.expectEqual(500, short.amount);
    try t.expectEqual(.insufficient_cash, quote(d, &p, resort, .room, &guests, true, 250, 0).reason);
    try t.expectEqual(.no_interest, quote(d, &p, resort, .room, guests[1..], true, 3000, 0).reason);
    try p.apply(d, .{ .key = "resort", .value = 1000 }, 2);
    try t.expectEqual(.too_expensive, quote(d, &p, resort, .room, &guests, true, 3000, 0).reason);
    try p.apply(d, .{ .key = "resort", .value = 0 }, 2);
    const free = quote(d, &p, resort, .room, &guests, false, 0, 0);
    try t.expectEqual(1, free.nights);
    try t.expectEqual(0, free.amount);
}

test "a basket contains distinct articles charged at their posted prices, never above the shared purse" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    const d = c.data();
    var p = Prices.init(d);
    const kind = try typeIndex(d, "souvenir_shop");
    const guests = [_]Buyer{ .{ .taste = .learner }, .{ .age = .child, .taste = .family }, .{ .age = .senior }, .{ .taste = .thrill }, .{ .bought_souvenir = true } };
    try p.apply(d, .{ .key = "souvenir_shop/plush", .value = 21 }, 1);
    var most: usize = 0;
    for (0..1024) |seed| {
        const purse: u32 = @intCast(seed % 256);
        const s = quote(d, &p, kind, .souvenir, &guests, true, purse, seed);
        try t.expectEqualDeep(s, quote(d, &p, kind, .souvenir, &guests, true, purse, seed));
        try t.expect(s.amount <= purse and s.served & s.refused == 0);
        try t.expectEqual(.souvenirs, s.category);
        try t.expectEqual(0b1111, s.browsed);
        try t.expectEqual(null, s.items[4]);
        var total: u32 = 0;
        for (guests, 0..) |_, i| {
            var seen = std.StaticBitSet(256).empty;
            var spent: u32 = 0;
            for ([_]?u16{s.items[i]} ++ s.extras[i]) |maybe| {
                const j = maybe orelse continue;
                try t.expect(!seen.isSet(j));
                seen.set(j);
                spent += p.item(d, kind, j);
            }
            most = @max(most, seen.count());
            try t.expectEqual(s.spent[i], spent);
            try t.expectEqual(spent > 0, s.served & bit(i) != 0);
            total += spent;
        }
        try t.expectEqual(total, s.amount);
    }
    try t.expectEqual(3, most);
}

// Same comparisons as scripts/shop_test.gd. Keep the seeds fixed and
// compare trends so a different RNG stream can still satisfy the contract.
test "age, taste, excitement, travel and item pricing change what shoppers buy" {
    const Sample = struct {
        customers: u32 = 0,
        refused: u32 = 0,
        revenue: u32 = 0,
        units: u32 = 0,
        sold: [256]u32 = @splat(0),

        fn indexOf(items: []const Item, id: []const u8) !usize {
            for (items, 0..) |it, i| if (std.mem.eql(u8, it.id, id)) return i;
            return error.MissingItem;
        }

        fn run(d: *const Data, p: *const Prices, k: u16, buyer: Buyer, tourist: bool) @This() {
            var stats = @This(){};
            for (0..4000) |seed| {
                const s = quote(d, p, k, .souvenir, &.{buyer}, tourist, 600, seed);
                stats.customers += s.served;
                stats.refused += s.refused;
                stats.revenue += s.amount;
                for ([_]?u16{s.items[0]} ++ s.extras[0]) |maybe| {
                    const j = maybe orelse continue;
                    stats.sold[j] += 1;
                    stats.units += 1;
                }
            }
            return stats;
        }
    };
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    const d = c.data();
    var p = Prices.init(d);
    const k = try typeIndex(d, "souvenir_shop");
    const items = d.buildings[k].items;
    const guide = try Sample.indexOf(items, "guide");
    const plush = try Sample.indexOf(items, "plush");
    const postcards = try Sample.indexOf(items, "postcards");
    const adult = Sample.run(d, &p, k, .{}, false);
    const child = Sample.run(d, &p, k, .{ .age = .child, .taste = .family }, false);
    const senior = Sample.run(d, &p, k, .{ .age = .senior }, false);
    const learner = Sample.run(d, &p, k, .{ .taste = .learner }, false);
    const tourist = Sample.run(d, &p, k, .{}, true);
    const calm = Sample.run(d, &p, k, .{ .excitement = 0.32 }, false);
    const thrilled = Sample.run(d, &p, k, .{ .excitement = 1.1 }, false);
    try t.expect(adult.customers > 1400 and adult.customers < 3600);
    try t.expectEqual(std.mem.max(u32, &child.sold), child.sold[plush]);
    try t.expect(senior.sold[guide] + senior.sold[postcards] > senior.units / 2);
    try t.expect(learner.sold[guide] > adult.sold[guide]);
    try t.expect(tourist.revenue > adult.revenue);
    try t.expect(thrilled.customers > calm.customers + 800);
    for ([_]f64{ 2, 0.5 }) |factor| {
        for (items) |it| {
            var buf: [128]u8 = undefined;
            const key = try std.fmt.bufPrint(&buf, "souvenir_shop/{s}", .{it.id});
            try p.apply(d, .{ .key = key, .value = @round(factor * dollars(it.price)) }, 1);
        }
        const result = Sample.run(d, &p, k, .{}, false);
        try t.expect(result.revenue < adult.revenue);
        if (factor < 1) {
            try t.expect(result.customers > adult.customers);
        } else {
            try t.expect(result.customers < adult.customers / 3);
            try t.expect(result.refused > 1500);
        }
    }
}
