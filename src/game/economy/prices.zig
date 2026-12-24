//! One price per type or inventory item, including future buildings.
//! A short sorted table stores just the keys the player changed. Catalog
//! indices make price lookups independent of command and JSON lifetimes.
const std = @import("std");
const catalog = @import("../../integration/catalog.zig");
const Data = catalog.Data;
const validId = @import("content").research.validId;
const Text = []const u8;
const Writer = std.Io.Writer;
const capacity = 1024;
pub const Age = enum { child, adult, senior };
pub const fee_step: u32 = 5;

pub fn maxFee(data: *const Data) u32 {
    // Preserve a custom starting ticket above the normal HUD ceiling.
    return @max(1000, data.settings.start_fee);
}

pub const Set = struct {
    key: Text,
    value: f64,

    pub fn validate(self: Set) !void {
        if (self.key.len > 129 or !std.math.isFinite(self.value)) return error.InvalidPrice;
        var parts = std.mem.splitScalar(u8, self.key, '/');
        if (!validId(parts.first())) return error.InvalidPriceKey;
        if (parts.next()) |id| if (!validId(id) or parts.next() != null) return error.InvalidPriceKey;
    }
};

/// Guests who still buy at a price, against the number at the fair price.
/// Ten percent off brings 13% more, half price 63% more, free 92% more.
/// Ten percent over loses 13%, a quarter over 31%, half over 56%. Takings
/// peak a little below fair, so a cheap park earns by volume and what else
/// its guests buy, a dear one by margin. Tickets, food, rides, rooms and
/// souvenirs all follow this one curve.
pub fn demand(ratio: f64) f64 {
    return @exp(0.65 * (1 - ratio * ratio));
}

/// How strongly a posted price draws guests over. A high price doesn't keep
/// them away from the counter. They refuse it there.
pub fn pull(price_tag: u32, fair_price: u32) f64 {
    if (fair_price == 0) return 1;
    return @max(1, demand(@as(f64, @floatFromInt(price_tag)) / @as(f64, @floatFromInt(fair_price))));
}

fn same(x: Text, y: Text) bool {
    return std.mem.eql(u8, x, y);
}

fn dollars(value: f64, limit: u32) !u32 {
    if (!(value >= 0 and value <= @as(f64, @floatFromInt(limit))) or @trunc(value) != value)
        return error.InvalidPrice;
    return @intFromFloat(value);
}

// Slot 0 is the building's primary service and slot 1 an extra meal.
// Item slots follow the saved inventory order. The validated catalog
// admits at most 512 types and 256 items per shop.
const Key = struct {
    kind: u16,
    slot: u16 = 0,

    fn parse(data: *const Data, text: Text) !Key {
        var parts = std.mem.splitScalar(u8, text, '/');
        const id = parts.first();
        const extra = parts.next();
        for (data.buildings, 0..) |b, i| {
            if (!same(b.id, id)) continue;
            const kind: u16 = @intCast(i);
            const name = extra orelse return .{ .kind = kind };
            if (b.meal_price != 0 and same(name, "meal")) return .{ .kind = kind, .slot = 1 };
            for (b.items, 0..) |row, j| {
                if (same(row.id, name)) return .{ .kind = kind, .slot = @intCast(j + 2) };
            }
            break;
        }
        return error.UnknownPrice;
    }

    fn less(a: Key, b: Key) bool {
        return a.kind < b.kind or (a.kind == b.kind and a.slot < b.slot);
    }

    // A free service has no price control. This also checks indices read
    // from a checkpoint before any direct table lookup.
    fn usual(k: Key, data: *const Data) !u32 {
        if (k.kind >= data.buildings.len) return error.UnknownPrice;
        const b = &data.buildings[k.kind];
        const amount = switch (k.slot) {
            0 => b.price,
            1 => b.meal_price,
            else => if (k.slot - 2 < b.items.len) b.items[k.slot - 2].price else return error.UnknownPrice,
        };
        if (amount == 0) return error.UnknownPrice;
        return amount;
    }
};

const Row = struct {
    key: Key,
    value: u32,
    day: u64,
};

/// What guests of one park on one day think things are worth. Each park's
/// guests value things differently, so the catalog's usual price is only a
/// starting point. It then follows the season, the reviews of the last few
/// days and a slow change of taste. It moves once a day (price_study.follow).
pub const Guests = struct {
    /// The park's seed. Zero, as in a bare price list, keeps the usual
    /// prices fair.
    seed: u64 = 0,
    /// Mean rating of the last three rated days, in ten-thousandths.
    rating: u16 = usual_rating,
    /// The height of the rains at 1000, of the dry season at -1000.
    season: i16 = 0,
    /// Zero for no change of taste.
    day: u32 = 0,

    pub const usual_rating = 8000;
    const fashion_days = 8;

    /// People drink more in the dry season and look for a roof or a warm
    /// meal in the rains. Rides, tours and rooms sell best in dry weather.
    fn weather(self: Guests, service: ?catalog.Service) f64 {
        const swing: f64 = switch (service orelse return 1) {
            .thirst => -0.18,
            .meal, .museum => 0.12,
            .view, .tour, .room => -0.1,
            else => 0,
        };
        return 1 + swing * @as(f64, @floatFromInt(self.season)) / 1000;
    }

    /// Taste wanders by up to 12% either way, over a week or two.
    fn fashion(self: Guests, key: Key) f64 {
        if (self.day == 0) return 1;
        const at = @import("park").rng.at;
        var random = at(self.seed, key.kind, key.slot, 0x666173686e);
        const x = random.float() + @as(f64, @floatFromInt(self.day)) / fashion_days;
        const whole = @floor(x);
        const part = x - whole;
        var ends: [2]f64 = undefined;
        for (&ends, 0..) |*end, i| {
            var step = at(self.seed, key.kind, key.slot, 0x7761766500000000 + @as(u64, @intFromFloat(whole)) + i);
            end.* = step.range(-0.12, 0.12);
        }
        return 1 + ends[0] + (ends[1] - ends[0]) * part * part * (3 - 2 * part);
    }

    fn worth(self: Guests, key: Key, usual: u32, service: ?catalog.Service) u32 {
        if (usual == 0 or self.seed == 0) return usual;
        var random = @import("park").rng.at(self.seed, key.kind, key.slot, 0x66616972);
        const park_taste = @exp(random.range(@log(0.75), @log(1.35)));
        const reviews = std.math.clamp(1 + 0.5 * @as(f64, @floatFromInt(@as(i32, self.rating) - usual_rating)) / 10_000, 0.75, 1.1);
        const factor = park_taste * reviews * self.weather(service) * self.fashion(key);
        return @max(1, @as(u32, @intFromFloat(@round(@as(f64, @floatFromInt(usual)) * factor))));
    }

    /// The main service of a building type.
    pub fn fair(self: Guests, data: *const Data, kind: u16) u32 {
        return self.worth(.{ .kind = kind }, data.buildings[kind].price, data.buildings[kind].serves);
    }

    pub fn fairMeal(self: Guests, data: *const Data, kind: u16) u32 {
        return self.worth(.{ .kind = kind, .slot = 1 }, data.buildings[kind].meal_price, .meal);
    }

    pub fn fairItem(self: Guests, data: *const Data, kind: u16, index: usize) u32 {
        return self.worth(.{ .kind = kind, .slot = @intCast(index + 2) }, data.buildings[kind].items[index].price, .souvenir);
    }
};

pub const Prices = struct {
    fee: u32,
    child: f64,
    senior: f64,
    fee_day: u64 = 0,
    child_day: u64 = 0,
    senior_day: u64 = 0,
    len: u16 = 0,
    rows: [capacity]Row = undefined,
    /// Today's guests. Worked out from the park, never saved.
    market: Guests = .{},

    pub fn init(data: *const Data) Prices {
        const s = &data.settings;
        return .{ .fee = s.start_fee, .child = s.child_ticket, .senior = s.senior_ticket };
    }

    pub fn modified(self: *const Prices) bool {
        return self.len > 0 or self.fee_day != 0 or self.child_day != 0 or self.senior_day != 0;
    }

    pub fn concession(self: *const Prices, age: Age) f64 {
        return switch (age) {
            .child => self.child,
            .adult => 1,
            .senior => self.senior,
        };
    }

    pub fn ticket(self: *const Prices, age: Age) u32 {
        return @intFromFloat(@round(@as(f64, @floatFromInt(self.fee)) * self.concession(age)));
    }

    pub fn mean(self: *const Prices) f64 {
        // Count each person in Party.KINDS, including single guests.
        const child: f64 = @floatFromInt(self.ticket(.child));
        const adult: f64 = @floatFromInt(self.ticket(.adult));
        const senior: f64 = @floatFromInt(self.ticket(.senior));
        return (696 * child + 1500 * adult + 279 * senior) / 2475;
    }

    fn lower(self: *const Prices, key: Key) usize {
        var lo: usize = 0;
        var hi: usize = self.len;
        while (lo < hi) {
            const mid = (lo + hi) / 2;
            if (self.rows[mid].key.less(key)) lo = mid + 1 else hi = mid;
        }
        return lo;
    }

    fn lookup(self: *const Prices, key: Key) ?Row {
        const i = self.lower(key);
        return if (i < self.len and std.meta.eql(self.rows[i].key, key)) self.rows[i] else null;
    }

    pub fn price(self: *const Prices, data: *const Data, kind: u16) u32 {
        return if (self.lookup(.{ .kind = kind })) |r| r.value else data.buildings[kind].price;
    }

    pub fn meal(self: *const Prices, data: *const Data, kind: u16) u32 {
        return if (self.lookup(.{ .kind = kind, .slot = 1 })) |r| r.value else data.buildings[kind].meal_price;
    }

    pub fn item(self: *const Prices, data: *const Data, kind: u16, index: usize) u32 {
        const k = Key{ .kind = kind, .slot = @intCast(index + 2) };
        return if (self.lookup(k)) |r| r.value else data.buildings[kind].items[index].price;
    }

    /// What guests think is worth paying today. The player only learns it
    /// from a price study (price_study.zig).
    pub fn fair(self: *const Prices, data: *const Data, kind: u16) u32 {
        return self.market.fair(data, kind);
    }

    pub fn fairMeal(self: *const Prices, data: *const Data, kind: u16) u32 {
        return self.market.fairMeal(data, kind);
    }

    pub fn fairItem(self: *const Prices, data: *const Data, kind: u16, index: usize) u32 {
        return self.market.fairItem(data, kind, index);
    }

    pub fn changed(self: *const Prices, data: *const Data, kind: u16) ?u64 {
        if (kind >= data.buildings.len) return null;
        var latest: u64 = 0;
        for (self.rows[self.lower(.{ .kind = kind })..self.len]) |row| {
            if (row.key.kind != kind) break;
            latest = @max(latest, row.day);
        }
        return if (latest == 0) null else latest;
    }

    fn listed(data: *const Data, share: f64) bool {
        return std.mem.findScalar(f64, data.settings.concession_shares, share) != null;
    }

    pub fn apply(self: *Prices, data: *const Data, change: Set, day: u64) !void {
        try change.validate();
        if (day == 0) return error.InvalidPriceDay;
        if (same(change.key, "entrance")) {
            const amount = try dollars(change.value, maxFee(data));
            if (amount == self.fee) return error.NoChange;
            if (day < self.fee_day) return error.InvalidPriceDay;
            self.fee = amount;
            self.fee_day = day;
            return;
        }
        if (same(change.key, "child") or same(change.key, "senior")) {
            const is_child = same(change.key, "child");
            const value = if (is_child) &self.child else &self.senior;
            const updated = if (is_child) &self.child_day else &self.senior_day;
            if (!listed(data, change.value)) return error.InvalidConcession;
            if (change.value == value.*) return error.NoChange;
            if (day < updated.*) return error.InvalidPriceDay;
            // Store positive zero in a save even if the input was -0.0.
            value.* = @abs(change.value);
            updated.* = day;
            return;
        }
        const key = try Key.parse(data, change.key);
        const usual = try key.usual(data);
        const amount = try dollars(change.value, usual * 4);
        const i = self.lower(key);
        if (i < self.len and std.meta.eql(self.rows[i].key, key)) {
            if (amount == self.rows[i].value) return error.NoChange;
            if (day < self.rows[i].day) return error.InvalidPriceDay;
        } else {
            if (amount == usual) return error.NoChange;
            if (self.len == capacity) return error.PriceLimit;
            std.mem.copyBackwards(Row, self.rows[i + 1 .. self.len + 1], self.rows[i..self.len]);
            self.len += 1;
        }
        // Keep a record at the usual price too. The books need its change date.
        self.rows[i] = .{ .key = key, .value = amount, .day = day };
    }

    pub fn validate(self: *const Prices, data: *const Data, day: u64) !void {
        const s = &data.settings;
        if (self.len > capacity or day == 0 or @max(self.fee_day, self.child_day, self.senior_day) > day or
            self.fee > maxFee(data) or (self.fee_day == 0 and self.fee != s.start_fee)) return error.InvalidPrices;
        inline for (.{ self.child, self.senior }, .{ self.child_day, self.senior_day }, .{ s.child_ticket, s.senior_ticket }) |share, date, original| {
            if (if (date == 0) share != original else !listed(data, share)) return error.InvalidPrices;
        }
        for (self.rows[0..self.len], 0..) |row, i| {
            const usual = row.key.usual(data) catch return error.InvalidPrices;
            if (row.day == 0 or row.day > day or row.value > usual * 4 or
                (i != 0 and !self.rows[i - 1].key.less(row.key))) return error.InvalidPrices;
        }
    }

    pub fn writeState(self: *const Prices, out: *Writer) !void {
        try out.writeInt(u32, self.fee, .little);
        try out.writeInt(u64, @bitCast(self.child), .little);
        try out.writeInt(u64, @bitCast(self.senior), .little);
        try out.writeInt(u64, self.fee_day, .little);
        try out.writeInt(u64, self.child_day, .little);
        try out.writeInt(u64, self.senior_day, .little);
        try out.writeInt(u16, self.len, .little);
        for (self.rows[0..self.len]) |r| {
            try out.writeInt(u16, r.key.kind, .little);
            try out.writeInt(u16, r.key.slot, .little);
            try out.writeInt(u32, r.value, .little);
            try out.writeInt(u64, r.day, .little);
        }
    }

    pub fn readState(in: *std.Io.Reader, data: *const Data, day: u64) !Prices {
        var result = Prices{
            .fee = try in.takeInt(u32, .little),
            .child = @bitCast(try in.takeInt(u64, .little)),
            .senior = @bitCast(try in.takeInt(u64, .little)),
            .fee_day = try in.takeInt(u64, .little),
            .child_day = try in.takeInt(u64, .little),
            .senior_day = try in.takeInt(u64, .little),
            .len = try in.takeInt(u16, .little),
        };
        if (result.len > capacity) return error.InvalidPrices;
        for (result.rows[0..result.len]) |*r| {
            r.* = .{
                .key = .{ .kind = try in.takeInt(u16, .little), .slot = try in.takeInt(u16, .little) },
                .value = try in.takeInt(u32, .little),
                .day = try in.takeInt(u64, .little),
            };
        }
        try result.validate(data, day);
        return result;
    }

    pub fn inspect(self: *const Prices, data: *const Data, out: *Writer) !void {
        try out.print("TICKETS fee={d} child={d} senior={d} child_share={d} senior_share={d} mean={d:.2}\n", .{ self.fee, self.ticket(.child), self.ticket(.senior), self.child, self.senior, self.mean() });
        for (data.buildings, 0..) |b, i| {
            const kind: u16 = @intCast(i);
            if (b.price != 0) try self.line(out, .{ .kind = kind }, b.id, "", b.price, self.fair(data, kind));
            if (b.meal_price != 0) try self.line(out, .{ .kind = kind, .slot = 1 }, b.id, "meal", b.meal_price, self.fairMeal(data, kind));
            for (b.items, 0..) |it, j| try self.line(out, .{ .kind = kind, .slot = @intCast(j + 2) }, b.id, it.id, it.price, self.fairItem(data, kind, j));
        }
    }

    fn line(self: *const Prices, out: *Writer, key: Key, id: Text, extra: Text, usual: u32, now: u32) !void {
        const r = self.lookup(key) orelse Row{ .key = key, .value = usual, .day = 0 };
        try out.print("PRICE key={s}{s}{s} value={d} usual={d} fair={d} changed={d}\n", .{ id, if (extra.len != 0) "/" else "", extra, r.value, usual, now, r.day });
    }
};

const t = std.testing;

test "demand falls with the price and each park has its own fair prices" {
    try t.expectEqual(1, demand(1));
    try t.expect(demand(0.5) > 1.6 and demand(0) < 2);
    try t.expect(demand(1.5) < 0.45 and demand(2) < 0.15);
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    const data = c.data();
    const food = indexOf(data, "food_stand");
    var p = Prices.init(data);
    try t.expectEqual(24, p.fair(data, food));
    var low: u32 = 1000;
    var high: u32 = 0;
    for (1..200) |seed| {
        p.market = .{ .seed = seed };
        low = @min(low, p.fair(data, food));
        high = @max(high, p.fair(data, food));
        try t.expectEqual(24, p.price(data, food));
    }
    try t.expect(low >= 18 and low < 20 and high > 30 and high <= 32);
}

test "prices: what is fair follows the season, the reviews and slowly the taste" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    const data = c.data();
    const drinks = indexOf(data, "drinks_stand");
    const museum = indexOf(data, "fossil_museum");
    const shop = indexOf(data, "souvenir_shop");
    const calm = Guests{ .seed = 7 };
    const dry = Guests{ .seed = 7, .season = -1000 };
    const wet = Guests{ .seed = 7, .season = 1000 };
    try t.expect(dry.fair(data, drinks) > calm.fair(data, drinks) and wet.fair(data, drinks) < calm.fair(data, drinks));
    try t.expect(dry.fair(data, museum) < calm.fair(data, museum) and wet.fair(data, museum) > calm.fair(data, museum));
    try t.expectEqual(dry.fairItem(data, shop, 5), wet.fairItem(data, shop, 5));
    const loved = Guests{ .seed = 7, .rating = 9800 };
    const panned = Guests{ .seed = 7, .rating = 4000 };
    try t.expect(panned.fairItem(data, shop, 5) < calm.fairItem(data, shop, 5) and calm.fairItem(data, shop, 5) < loved.fairItem(data, shop, 5));
    // A few percent from one day to the next, more over two weeks.
    var widest: f64 = 0;
    for (1..200) |day| {
        const now: f64 = @floatFromInt((Guests{ .seed = 7, .day = @intCast(day) }).fairItem(data, shop, 5));
        const next: f64 = @floatFromInt((Guests{ .seed = 7, .day = @intCast(day + 1) }).fairItem(data, shop, 5));
        const later: f64 = @floatFromInt((Guests{ .seed = 7, .day = @intCast(day + 14) }).fairItem(data, shop, 5));
        try t.expect(@abs(next / now - 1) < 0.07);
        widest = @max(widest, @abs(later / now - 1));
    }
    try t.expect(widest > 0.05);
    try t.expectEqual(24, (Guests{ .rating = 9000, .season = 500, .day = 9 }).fair(data, indexOf(data, "food_stand")));
}

fn indexOf(data: *const Data, name: Text) u16 {
    for (data.buildings, 0..) |b, i| if (same(b.id, name)) return @intCast(i);
    unreachable;
}

test "tickets round before the weighted mean and respect the catalog concessions" {
    var catalog_data = try catalog.Catalog.defaults(t.allocator);
    defer catalog_data.deinit();
    const data = catalog_data.data();
    var p = Prices.init(data);
    try t.expect(!p.modified());
    try t.expectEqual(300, p.ticket(.adult));
    try t.expectEqual(150, p.ticket(.child));
    try t.expectEqual(225, p.ticket(.senior));
    try t.expectApproxEqAbs(@as(f64, (696 * 150.0 + 1500 * 300.0 + 279 * 225.0) / 2475.0), p.mean(), 1e-9);
    try p.apply(data, .{ .key = "entrance", .value = 305 }, 1);
    try t.expectEqual(153, p.ticket(.child));
    try t.expectEqual(229, p.ticket(.senior));
    try p.apply(data, .{ .key = "child", .value = 0 }, 1);
    try p.apply(data, .{ .key = "senior", .value = 1 }, 2);
    try t.expectEqual(0, p.ticket(.child));
    try t.expectEqual(305, p.ticket(.senior));
    try t.expectError(error.InvalidConcession, p.apply(data, .{ .key = "senior", .value = 0.3 }, 2));
    try t.expectError(error.InvalidPrice, p.apply(data, .{ .key = "entrance", .value = 1001 }, 2));
    try t.expectError(error.InvalidPrice, p.apply(data, .{ .key = "entrance", .value = 4.5 }, 2));
    try t.expectError(error.InvalidPrice, p.apply(data, .{ .key = "entrance", .value = -1 }, 2));
    try t.expectError(error.InvalidPrice, p.apply(data, .{ .key = "entrance", .value = std.math.nan(f64) }, 2));
    try t.expectError(error.InvalidPriceDay, p.apply(data, .{ .key = "senior", .value = 0.25 }, 1));
    try t.expect(p.modified());
    try t.expectEqual(305, p.ticket(.adult));
    try t.expectEqual(305, p.ticket(.senior));
    try t.expectEqual(0, p.ticket(.child));
    try p.validate(data, 2);
}

test "price keys distinguish items, room nights and meals with shared per-type dates" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    const data = c.data();
    const shop = indexOf(data, "souvenir_shop");
    const resort = indexOf(data, "resort");
    const food = indexOf(data, "food_stand");
    var p = Prices.init(data);
    try t.expectEqual(0, p.price(data, shop));
    try t.expectEqual(8, p.item(data, shop, 0));
    try t.expectEqual(50, p.item(data, shop, 3));
    try t.expectEqual(null, p.changed(data, food));
    try p.apply(data, .{ .key = "resort/meal", .value = 90 }, 1);
    try p.apply(data, .{ .key = "resort", .value = 0 }, 2);
    try p.apply(data, .{ .key = "food_stand", .value = 96 }, 2);
    try p.apply(data, .{ .key = "souvenir_shop/plush", .value = 41 }, 3);
    try p.apply(data, .{ .key = "souvenir_shop/postcards", .value = 0 }, 4);
    try t.expectEqual(4, p.changed(data, shop).?);
    try t.expectEqual(2, p.changed(data, resort).?);
    try t.expectEqual(2, p.changed(data, food).?);
    try t.expectEqual(41, p.item(data, shop, 3));
    try t.expectEqual(0, p.item(data, shop, 0));
    try t.expectEqual(0, p.price(data, resort));
    try t.expectEqual(90, p.meal(data, resort));
    try t.expectEqual(96, p.price(data, food));
    try t.expectError(error.InvalidPrice, p.apply(data, .{ .key = "food_stand", .value = 97 }, 5));
    try t.expectError(error.NoChange, p.apply(data, .{ .key = "food_stand", .value = 96 }, 5));
    try t.expectEqual(2, p.changed(data, food).?);
    try p.apply(data, .{ .key = "food_stand", .value = 24 }, 5);
    try t.expectEqual(5, p.changed(data, food).?);
    try t.expectEqual(5, p.len);
    for ([_]Text{ "souvenir_shop", "souvenir_shop/bag", "missing", "park_hq", "tour_station/meal" }) |key|
        try t.expectError(error.UnknownPrice, p.apply(data, .{ .key = key, .value = 10 }, 5));
    for ([_]Text{ "", "/", "food_stand/", "A", "a/b/c", "food stand", &@as([65]u8, @splat('a')) }) |key|
        try t.expectError(error.InvalidPriceKey, p.apply(data, .{ .key = key, .value = 0 }, 5));
    try p.validate(data, 5);
    var out = Writer.Allocating.init(t.allocator);
    defer out.deinit();
    try p.inspect(data, &out.writer);
    try t.expect(std.mem.find(u8, out.written(), "PRICE key=resort/meal value=90 usual=60 fair=60 changed=1\n") != null);
    try t.expect(std.mem.find(u8, out.written(), "PRICE key=souvenir_shop/plush value=41 usual=50 fair=50 changed=3\n") != null);
    try t.expect(std.mem.find(u8, out.written(), "PRICE key=food_stand value=24 usual=24 fair=24 changed=5\n") != null);
}

fn load(bytes: Text, data: *const Data, day: u64) !Prices {
    var in = std.Io.Reader.fixed(bytes);
    const result = try Prices.readState(&in, data, day);
    try t.expectEqual(0, in.bufferedLen());
    return result;
}

test "stable order, truncation, invalid prices and duplicate keys on restore" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    const data = c.data();
    var p = Prices.init(data);
    const cmds = [_]Set{
        .{ .key = "souvenir_shop/plush", .value = 90 },
        .{ .key = "entrance", .value = 100 },
        .{ .key = "food_stand", .value = 20 },
        .{ .key = "senior", .value = 0.5 },
        .{ .key = "child", .value = 0.25 },
    };
    for (cmds) |change| try p.apply(data, change, 9);
    var bytes: [46 + 2 * 16]u8 = undefined;
    var out = Writer.fixed(&bytes);
    try p.writeState(&out);
    const r = try load(&bytes, data, 9);
    try t.expectEqual(25, r.ticket(.child));
    try t.expectEqual(50, r.ticket(.senior));
    try t.expectEqualSlices(Row, p.rows[0..p.len], r.rows[0..r.len]);
    var q = Prices.init(data);
    for (0..cmds.len) |i| try q.apply(data, cmds[cmds.len - 1 - i], 9);
    var later: [bytes.len]u8 = undefined;
    var out2 = Writer.fixed(&later);
    try q.writeState(&out2);
    try t.expectEqualSlices(u8, &bytes, &later);
    try t.expectError(error.InvalidPrices, load(&bytes, data, 8));
    for (0..bytes.len) |i| try t.expectError(error.EndOfStream, load(bytes[0..i], data, 9));
    for ([_]usize{ 1, 11, 19, 20, 28, 36, 45, 47, 49, 51, 57, 77 }) |i| {
        var bad = bytes;
        bad[i] = 255;
        try t.expectError(error.InvalidPrices, load(&bad, data, 9));
    }
    @memcpy(bytes[62..66], bytes[46..50]);
    try t.expectError(error.InvalidPrices, load(&bytes, data, 9));
}

test "custom catalog defaults and full override table keep old prices editable" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    var data = c.data().*;
    data.settings.start_fee = 1250;
    data.settings.child_ticket = 0.3;
    const shop = data.buildingById("souvenir_shop").?.*;
    var sellers: [capacity / 6 + 1]catalog.Building = @splat(shop);
    var names: [sellers.len][12]u8 = undefined;
    for (&sellers, &names, 0..) |*b, *name, i| b.id = try std.fmt.bufPrint(name, "stall{d}", .{i});
    data.buildings = &sellers;
    var p = Prices.init(&data);
    try p.validate(&data, 1);
    try t.expectEqual(375, p.ticket(.child));
    var buf: [129]u8 = undefined;
    for (0..capacity) |n| {
        const b = sellers[n / shop.items.len];
        const it = b.items[n % shop.items.len];
        const key = try std.fmt.bufPrint(&buf, "{s}/{s}", .{ b.id, it.id });
        try p.apply(&data, .{ .key = key, .value = 0 }, 1);
    }
    try t.expectEqual(capacity, p.len);
    try t.expectError(error.PriceLimit, p.apply(&data, .{ .key = "stall170/guide", .value = 0 }, 2));
    try t.expectEqual(40, p.item(&data, 170, 4));
    try p.apply(&data, .{ .key = "stall0/plush", .value = 22 }, 2);
    try t.expectEqual(22, p.item(&data, 0, 3));
    try p.validate(&data, 2);
}
