//! Closing statistics for Park & Tickets and the building inspector. The
//! treasury and guest counters remain the sole records of actual payments.
const std = @import("std");
const Sim = @import("../simulation/simulation.zig").Simulation;
const records = @import("../buildings/building_records.zig");
const payroll = @import("../economy/economy_payroll.zig");
const Data = @import("../../integration/catalog.zig").Data;
const codec = @import("visitor_codec.zig");
const history_days = @import("../economy/finance.zig").history_days;
const Allocator = std.mem.Allocator;
const Sale = @import("visitor_sales.zig").Sale;

pub const Totals = struct {
    income: u64 = 0,
    customers: u64 = 0,
    refused: u64 = 0,
    looked: u64 = 0,

    fn covers(self: Totals, prior: Totals) bool {
        return self.income >= prior.income and self.customers >= prior.customers and self.refused >= prior.refused and self.looked >= prior.looked;
    }
    fn since(self: Totals, prior: Totals) Totals {
        return .{
            .income = self.income - prior.income,
            .customers = self.customers - prior.customers,
            .refused = self.refused - prior.refused,
            .looked = self.looked - prior.looked,
        };
    }
};

pub const Day = struct {
    total: Totals,
    cost: u64,

    pub fn profit(self: Day) i64 {
        return @as(i64, @intCast(self.total.income)) - @as(i64, @intCast(self.cost));
    }
};

pub const Venue = struct {
    id: u32,
    uses: u64 = 0,
    refused: u64 = 0,
    income: u64 = 0,
    queue_high: u32 = 0,
    sold: u64 = 0,
    // One use is one party (or a member of staff). Count the remaining
    // buyers separately so buying three souvenirs still counts as one guest.
    extra: u64 = 0,
    looked: u64 = 0,
    morning: Totals = .{},
    days: [7]?Day = @splat(null),

    pub fn all(v: *const Venue) Totals {
        return .{ .income = v.income, .customers = v.uses + v.extra, .refused = v.refused, .looked = v.looked };
    }
    pub fn today(v: *const Venue) Totals {
        return v.all().since(v.morning);
    }
    pub fn check(v: *const Venue, day: u64) !void {
        if (v.extra > @as(u128, v.uses) * 4 or v.extra > std.math.maxInt(u64) - v.uses or
            v.sold > @as(u128, v.uses) * 15 or v.income > std.math.maxInt(i64) or
            v.looked > std.math.maxInt(i64) or !v.all().covers(v.morning)) return error.InvalidVenueTotals;
        var remaining = v.morning;
        var gap = false;
        for (v.days, 0..) |row, i| {
            const ended = row orelse {
                gap = true;
                continue;
            };
            if (gap or i + 1 >= day or !remaining.covers(ended.total) or ended.cost > std.math.maxInt(i64)) return error.InvalidVenueTotals;
            remaining = remaining.since(ended.total);
        }
    }
    fn close(v: *Venue, cost: u64) void {
        std.mem.copyBackwards(?Day, v.days[1..], v.days[0 .. v.days.len - 1]);
        v.days[0] = .{ .total = v.today(), .cost = cost };
        v.morning = v.all();
    }
};

const OldItem = struct { lot: u32, item: u16, units: u64, start: u64 };
const Item = struct {
    lot: u32,
    item: u16,
    units: u64 = 0,
    start: u64 = 0,
    yesterday: u64 = 0,

    fn less(a: Item, b: Item) bool {
        return a.lot < b.lot or (a.lot == b.lot and a.item < b.item);
    }
};

pub const State = struct {
    // 0 means no reviews yet. Each slot names the same day as its
    // corresponding row in the existing 60-day treasury history.
    ratings: [history_days]u16 = @splat(0),
    rated_ticks: u64 = 0,
    rating_sum: f64 = 0,
    items: std.ArrayList(Item) = .empty,

    pub fn deinit(self: *State, a: Allocator) void {
        self.items.deinit(a);
        self.* = .{};
    }
    pub fn rating(self: *const State, day: u64) ?f64 {
        const n = self.ratings[@intCast(day % history_days)];
        return if (n == 0) null else @as(f64, @floatFromInt(n - 1)) / 10_000;
    }

    // Game.sim_tick samples the public rating before guests leave. All
    // ticks have the same duration, including at 2x and 4x speed.
    pub fn sample(self: *State, current: ?f64) void {
        self.rating_sum += current orelse return;
        self.rated_ticks += 1;
    }

    fn finishDay(self: *State, day: u64) void {
        self.ratings[@intCast(day % history_days)] = if (self.rated_ticks == 0) 0 else 1 + @as(u16, @intFromFloat(@round(self.rating_sum * 10_000 / @as(f64, @floatFromInt(self.rated_ticks)))));
        self.rating_sum = 0;
        self.rated_ticks = 0;
    }

    fn index(self: *const State, key: Item) usize {
        var lo: usize = 0;
        var hi = self.items.items.len;
        while (lo < hi) {
            const i = (lo + hi) / 2;
            if (self.items.items[i].less(key)) lo = i + 1 else hi = i;
        }
        return lo;
    }
    pub fn sold(self: *const State, lot: u32, item: u16, today: bool) u64 {
        const key = Item{ .lot = lot, .item = item };
        const i = self.index(key);
        if (i == self.items.items.len or key.less(self.items.items[i])) return 0;
        const row = self.items.items[i];
        return if (today) row.units - row.start else row.units;
    }
    pub fn lastSold(self: *const State, lot: u32, item: u16) u64 {
        const key = Item{ .lot = lot, .item = item };
        const i = self.index(key);
        if (i == self.items.items.len or key.less(self.items.items[i])) return 0;
        return self.items.items[i].yesterday;
    }
    pub fn erase(self: *State, lot: u32) void {
        const i = self.index(.{ .lot = lot, .item = 0 });
        var j = i;
        while (j < self.items.items.len and self.items.items[j].lot == lot) j += 1;
        self.items.replaceRangeAssumeCapacity(i, j - i, &.{});
    }

    pub fn record(self: *State, a: Allocator, v: *Venue, sale: *const Sale) !void {
        if (sale.browsed != 0) {
            try self.items.ensureUnusedCapacity(a, 15);
            for (sale.items, sale.extras) |first, more| {
                for ([_]?u16{first} ++ more) |maybe| {
                    const item = maybe orelse continue;
                    const key = Item{ .lot = v.id, .item = item };
                    const i = self.index(key);
                    if (i == self.items.items.len or key.less(self.items.items[i])) self.items.insertAssumeCapacity(i, key);
                    self.items.items[i].units += 1;
                    v.sold += 1;
                }
            }
            v.looked += @popCount(sale.browsed & ~(sale.served | sale.refused));
        }
        v.extra += @popCount(sale.served) -| 1;
    }

    pub fn write(self: *const State, w: *std.Io.Writer) !void {
        if (self.rated_ticks != 0) {
            try w.writeAll("AVG1");
            try codec.put(w, self.rated_ticks);
            try codec.put(w, self.rating_sum);
        }
        if (self.items.items.len == 0 and std.mem.allEqual(u16, &self.ratings, 0)) return;
        const detailed = for (self.items.items) |row| {
            if (row.yesterday != 0) break true;
        } else false;
        try w.writeAll(if (detailed) "DAY2" else "DAY1");
        try codec.put(w, self.ratings);
        try codec.put(w, @as(u32, @intCast(self.items.items.len)));
        for (self.items.items) |row| {
            if (detailed) try codec.put(w, row) else try codec.put(w, OldItem{ .lot = row.lot, .item = row.item, .units = row.units, .start = row.start });
        }
    }
    pub fn read(self: *State, a: Allocator, r: *std.Io.Reader, venues: []const Venue, table: *const records.Table, data: *const Data, now: u64) !void {
        if (r.bufferedLen() >= 4 and std.mem.eql(u8, try r.peek(4), "AVG1")) {
            r.toss(4);
            self.rated_ticks = try codec.take(u64, r);
            self.rating_sum = try codec.take(f64, r);
            const elapsed = now % @import("../economy/economy.zig").dayTicks(data);
            if (self.rated_ticks == 0 or self.rated_ticks > elapsed or self.rating_sum < 0 or
                self.rating_sum > @as(f64, @floatFromInt(self.rated_ticks))) return error.InvalidVenueTotals;
        }
        var count: u32 = 0;
        const detailed = r.bufferedLen() >= 4 and std.mem.eql(u8, try r.peek(4), "DAY2");
        if (detailed or (r.bufferedLen() >= 4 and std.mem.eql(u8, try r.peek(4), "DAY1"))) {
            r.toss(4);
            self.ratings = try codec.take(@TypeOf(self.ratings), r);
            for (self.ratings) |n| if (n > 10_001) return error.InvalidVenueTotals;
            count = try codec.take(u32, r);
            if (count > venues.len * 256) return error.InvalidVenueTotals;
        }
        var vi: usize = 0;
        var units: u128 = 0;
        for (0..count) |i| {
            const row = if (detailed) try codec.take(Item, r) else blk: {
                const old = try codec.take(OldItem, r);
                break :blk Item{ .lot = old.lot, .item = old.item, .units = old.units, .start = old.start };
            };
            if (row.units == 0 or row.yesterday > row.start or row.start > row.units or (i != 0 and !self.items.items[i - 1].less(row))) return error.InvalidVenueTotals;
            while (vi < venues.len and venues[vi].id < row.lot) : (vi += 1) {
                if (units != venues[vi].sold) return error.InvalidVenueTotals;
                units = 0;
            }
            if (vi == venues.len or venues[vi].id != row.lot or row.item >= table.get(row.lot).?.definition(data).items.len) return error.InvalidVenueTotals;
            units += row.units;
            try self.items.append(a, row);
        }
        for (venues[vi..]) |*v| {
            if (units != v.sold) return error.InvalidVenueTotals;
            units = 0;
        }
    }
};

/// Today's costs that scale with trade, in cents per lot: stock sold,
/// room nights booked and animals a feeder released. Charged with the
/// day's upkeep, so the treasury and each building's books agree. A lot
/// demolished during the day still pays for what it used.
pub const Supplies = struct {
    pub const Row = struct { lot: u32, cents: u64 };
    rows: std.ArrayList(Row) = .empty,

    pub fn deinit(self: *Supplies, a: Allocator) void {
        self.rows.deinit(a);
        self.* = .{};
    }
    fn index(self: *const Supplies, lot: u32) usize {
        var lo: usize = 0;
        var hi = self.rows.items.len;
        while (lo < hi) {
            const i = (lo + hi) / 2;
            if (self.rows.items[i].lot < lot) lo = i + 1 else hi = i;
        }
        return lo;
    }
    pub fn add(self: *Supplies, a: Allocator, lot: u32, cents: u64) !void {
        if (cents == 0) return;
        const i = self.index(lot);
        if (i == self.rows.items.len or self.rows.items[i].lot != lot) try self.rows.insert(a, i, .{ .lot = lot, .cents = 0 });
        self.rows.items[i].cents = @min(max_cents, self.rows.items[i].cents +| cents);
    }
    /// Whole dollars so far today for one lot.
    pub fn of(self: *const Supplies, lot: u32) u64 {
        const i = self.index(lot);
        if (i == self.rows.items.len or self.rows.items[i].lot != lot) return 0;
        return dollarsOf(self.rows.items[i].cents);
    }
    /// The sum of the lots' rounded dollars, so the books add up exactly.
    pub fn total(self: *const Supplies) u64 {
        var sum: u64 = 0;
        for (self.rows.items) |row| sum += dollarsOf(row.cents);
        return sum;
    }
    pub fn clear(self: *Supplies) void {
        self.rows.clearRetainingCapacity();
    }
    fn dollarsOf(cents: u64) u64 {
        return (cents + 50) / 100;
    }
    const max_cents: u64 = 1 << 50;

    pub fn write(self: *const Supplies, w: *std.Io.Writer) !void {
        if (self.rows.items.len == 0) return;
        try w.writeAll("SUP1");
        try codec.put(w, @as(u32, @intCast(self.rows.items.len)));
        for (self.rows.items) |row| {
            try codec.put(w, row.lot);
            try codec.put(w, row.cents);
        }
    }
    pub fn read(self: *Supplies, a: Allocator, r: *std.Io.Reader, next_id: u32) !void {
        if (r.bufferedLen() < 4 or !std.mem.eql(u8, try r.peek(4), "SUP1")) return;
        r.toss(4);
        const n = try codec.take(u32, r);
        if (n == 0 or n > records.limit) return error.InvalidSupplies;
        try self.rows.ensureTotalCapacity(a, n);
        var prev: u32 = 0;
        for (0..n) |_| {
            const row = Row{ .lot = try codec.take(u32, r), .cents = try codec.take(u64, r) };
            if (row.lot <= prev or row.lot >= next_id or row.cents == 0 or row.cents > max_cents) return error.InvalidSupplies;
            self.rows.appendAssumeCapacity(row);
            prev = row.lot;
        }
    }
};

pub fn toCents(dollars: f32) u64 {
    return @intFromFloat(@round(@as(f64, dollars) * 100));
}

/// What a served sale costs the venue, in cents, at the fair cost of
/// what was sold. Room nights count rooms, not party members.
pub fn saleCost(b: *const @import("../../integration/catalog.zig").Building, service: @import("../../integration/catalog.zig").Service, sale: *const Sale, rooms: u32) u64 {
    if (sale.served == 0) return 0;
    if (service == .souvenir) {
        var sum: u64 = 0;
        for (sale.items, sale.extras) |first, more| {
            for ([_]?u16{first} ++ more) |maybe| {
                const item = maybe orelse continue;
                sum += toCents(b.items[item].cost);
            }
        }
        return sum;
    }
    const people: u64 = @popCount(sale.served);
    if (service == .room) return @as(u64, sale.nights) * rooms * toCents(b.unit_cost);
    if (b.serves == service) return people * toCents(b.unit_cost);
    if (service == .meal) return people * toCents(b.meal_cost);
    return 0;
}

/// The trade cost on build cards and the inspector: "$12 a guest",
/// "$0.40 a guest", "$70 a room night", "$200 an animal", "stock".
pub fn tradeCost(b: *const @import("../../integration/catalog.zig").Building, buf: []u8) !?[]const u8 {
    if (b.items.len > 0) return "stock";
    if (b.unit_cost <= 0) return null;
    const unit: []const u8 = switch (b.kind) {
        .feeder => "an animal",
        .resort => "a room night",
        else => "a guest",
    };
    const c = toCents(b.unit_cost);
    return if (c % 100 == 0) try std.fmt.bufPrint(buf, "${d} {s}", .{ c / 100, unit }) else try std.fmt.bufPrint(buf, "${d}.{d:0>2} {s}", .{ c / 100, c % 100, unit });
}

pub fn upkeep(s: *const Sim, e: records.Entry) u32 {
    const data = s.catalog.?.data();
    const b = e.definition(data);
    if (b.kind == .entrance) for (s.buildings.rows.items) |row| {
        if (row.id >= e.id) break;
        if (row.ready <= s.time.tick and row.definition(data).kind == .entrance) return data.settings.second_entrance_upkeep;
    };
    return b.upkeep;
}

pub const Kitchen = struct {
    rebate: u64 = 0,
    share: u64 = 0,
};

/// Each goat or pig taken from the helicopter supplies $100 of meat,
/// capped at today's restaurant upkeep. Round cumulative shares so that
/// the individual books always add up to the exact treasury saving.
pub fn kitchen(s: *const Sim, lot: u32) Kitchen {
    const taken = s.story.gun.shot_today;
    if (taken == 0) return .{};
    const data = s.catalog.?.data();
    var total: u64 = 0;
    var before: u64 = 0;
    var amount: u64 = 0;
    for (s.buildings.rows.items) |e| {
        if (e.ready > s.time.tick or !std.mem.eql(u8, e.definition(data).id, "restaurant")) continue;
        const cost = upkeep(s, e);
        if (e.id == lot) {
            before = total;
            amount = cost;
        }
        total += cost;
    }
    if (total == 0) return .{};
    const rebate = @min(total, @as(u64, taken) * 100);
    const half = total / 2;
    const prior = (@as(u128, rebate) * before + half) / total;
    const after = (@as(u128, rebate) * (before + amount) + half) / total;
    return .{ .rebate = rebate, .share = @intCast(after - prior) };
}

pub fn dailyCost(s: *const Sim, e: records.Entry, bill: *const payroll.Bill) u64 {
    const data = s.catalog.?.data();
    const b = e.definition(data);
    const base: u64 = upkeep(s, e) - (if (std.mem.eql(u8, b.id, "restaurant")) kitchen(s, e.id).share else 0) + s.visits.supplies.of(e.id);
    const role = payroll.Role.fromKind(b.kind) orelse return base + b.salaries;
    const count = @max(1, s.buildings.count(data, b.kind, s.time.tick));
    const wages = @as(u64, bill.filled.get(role)) * role.wage(data);
    return base + (wages + count / 2) / count;
}

// Called immediately after the regular treasury has charged wages and upkeep.
// Even an empty shop has a cost and belongs in the seven-day chart.
pub fn close(s: *Sim) !void {
    const v = &s.visits;
    const day = s.economy.?.day - 1;
    v.books.finishDay(day);
    const bill = @import("../economy/economy.zig").projected(s);
    for (s.buildings.rows.items) |lot| {
        if (lot.ready > s.time.tick) continue;
        const b = lot.definition(s.catalog.?.data());
        if (b.price == 0 and b.meal_price == 0 and b.items.len == 0) continue;
        const venue = try v.venue(s.allocator, lot.id);
        venue.close(dailyCost(s, lot, &bill));
    }
    for (v.books.items.items) |*item| {
        item.yesterday = item.units - item.start;
        item.start = item.units;
    }
    const gun = &s.story.gun;
    gun.rebate = kitchen(s, 0).rebate;
    if (gun.shot_today > 0) s.events.emit(.{ .kind = .story, .tick = s.time.tick, .detail = "kitchen_rebate", .value = @intCast(gun.rebate) });
    gun.shot_today = 0;
    v.supplies.clear();
}

test "trade costs count each sale at its fair cost, round once per lot and survive a save" {
    const t = std.testing;
    const a = t.allocator;
    const Building = @import("../../integration/catalog.zig").Building;
    const items = [_]@import("content").building.Item{
        .{ .id = "postcards", .name = "Postcards", .price = 8, .cost = 2, .age = .{ 1, 1, 1 } },
        .{ .id = "fossil", .name = "Fossil", .price = 100, .cost = 55, .age = .{ 1, 1, 1 } },
    };
    const shop = Building{ .id = "shop", .name = "Shop", .desc = "", .kind = .shop, .size = .{ 1, 1 }, .color = .{ 0, 0, 0 }, .serves = .souvenir, .items = &items };
    const hotel = Building{ .id = "hotel", .name = "Hotel", .desc = "", .kind = .resort, .size = .{ 1, 1 }, .color = .{ 0, 0, 0 }, .serves = .room, .also = &.{.meal}, .price = 250, .meal_price = 60, .unit_cost = 70, .meal_cost = 39, .rooms = 4 };
    const loo = Building{ .id = "loo", .name = "Loo", .desc = "", .kind = .shop, .size = .{ 1, 1 }, .color = .{ 0, 0, 0 }, .serves = .bladder, .unit_cost = 0.4 };

    var basket = Sale{ .category = .souvenirs, .served = 0b11 };
    basket.items[0] = 0;
    basket.items[1] = 1;
    basket.extras[1][0] = 0;
    try t.expectEqual(5900, saleCost(&shop, .souvenir, &basket, 1));
    const stay = Sale{ .category = .resort, .served = 0b111, .nights = 3 };
    try t.expectEqual(3 * 7000, saleCost(&hotel, .room, &stay, 1));
    const lunch = Sale{ .category = .food, .served = 0b11 };
    try t.expectEqual(2 * 3900, saleCost(&hotel, .meal, &lunch, 1));
    const visit = Sale{ .category = .food, .served = 0b111 };
    try t.expectEqual(120, saleCost(&loo, .bladder, &visit, 1));
    try t.expectEqual(0, saleCost(&loo, .bladder, &.{ .category = .food }, 1));

    var per: [40]u8 = undefined;
    try t.expectEqualStrings("$0.40 a guest", (try tradeCost(&loo, &per)).?);
    try t.expectEqualStrings("$70 a room night", (try tradeCost(&hotel, &per)).?);
    try t.expectEqualStrings("stock", (try tradeCost(&shop, &per)).?);

    var supplies = Supplies{};
    defer supplies.deinit(a);
    try supplies.add(a, 7, 120);
    try supplies.add(a, 3, 5900);
    try supplies.add(a, 7, 120);
    try supplies.add(a, 9, 0);
    try t.expectEqual(2, supplies.rows.items.len);
    try t.expectEqual(59, supplies.of(3));
    try t.expectEqual(2, supplies.of(7));
    try t.expectEqual(0, supplies.of(9));
    try t.expectEqual(61, supplies.total());

    var out = std.Io.Writer.Allocating.init(a);
    defer out.deinit();
    try supplies.write(&out.writer);
    var back = Supplies{};
    defer back.deinit(a);
    var r = std.Io.Reader.fixed(out.written());
    try back.read(a, &r, 8);
    try t.expectEqualSlices(Supplies.Row, supplies.rows.items, back.rows.items);
    var stale = Supplies{};
    defer stale.deinit(a);
    var r2 = std.Io.Reader.fixed(out.written());
    try t.expectError(error.InvalidSupplies, stale.read(a, &r2, 7));

    supplies.clear();
    try t.expectEqual(0, supplies.total());
    var empty = std.Io.Writer.Allocating.init(a);
    defer empty.deinit();
    try supplies.write(&empty.writer);
    try t.expectEqual(0, empty.written().len);
}

test "park history weights each reviewed tick and leaves unrated days blank" {
    var state = State{};
    state.sample(null);
    for (0..3) |_| state.sample(0.2);
    state.sample(0.8);
    state.finishDay(1);
    try std.testing.expectEqual(@as(?f64, 0.35), state.rating(1));
    state.finishDay(2);
    try std.testing.expectEqual(null, state.rating(2));
    state.sample(0);
    state.finishDay(1 + history_days);
    try std.testing.expectEqual(@as(?f64, 0), state.rating(1 + history_days));
}
