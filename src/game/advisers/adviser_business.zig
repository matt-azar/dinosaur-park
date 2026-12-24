//! Manager._prices and Manager._losing. Group price controls by type.
//! A loss belongs to a particular location, even for a chain of stores.
const std = @import("std");
const Sim = @import("../simulation/simulation.zig").Simulation;
const advice = @import("advisers.zig");
const catalog = @import("../../integration/catalog.zig");
const feedback = @import("../visitors/visitor_feedback.zig");
const books = @import("../visitors/visitor_books.zig");
const prices = @import("../economy/prices.zig");
const command = @import("../simulation/command.zig");
const Text = []const u8;
const print = std.fmt.bufPrint;
const Kind = struct {
    lot: u32 = 0,
    count: u32 = 0,
    customers: f64 = 0,
    refused: f64 = 0,

    fn refusedShare(self: Kind) f64 {
        return self.refused / @max(1, self.refused + self.customers);
    }

    fn manyRefused(self: Kind) bool {
        return self.refused >= 10 and self.refusedShare() >= 0.2;
    }
};

fn f(n: anytype) f64 {
    return @floatFromInt(n);
}

const Projection = struct { n: u32 = 0, dear: f64 = 0, value: f64 = 0 };

fn forecast(s: *const Sim, price_tag: u32) Projection {
    const mood = @import("../visitors/visitor_mood.zig");
    const history = &s.visits.feedback;
    const fair = s.catalog.?.data().settings.fee_anchor;
    var report = Projection{};
    for (0..@min(50, history.count)) |i| {
        const row = history.previous(i);
        if (row.parts.reasons & mood.flag(.death) != 0) continue;
        const excitement = std.math.clamp(row.parts.dinosaurs / 0.45, 0, 1);
        const ticket = mood.Ticket.value(fair, excitement, row.parts.reasons & mood.flag(.tour) != 0, f(price_tag));
        report.n += 1;
        report.dear += @floatFromInt(@intFromBool(ticket.penalty > 0));
        report.value += ticket.bonus - ticket.penalty;
    }
    report.dear /= f(@max(1, report.n));
    report.value /= f(@max(1, report.n));
    return report;
}

pub fn admission(s: *const Sim, list: *advice.List, stats: *const feedback.Summary, capacity: u32) void {
    if (!s.buildings.open or stats.count < 20 or s.catalog.?.data().settings.fee_anchor <= 0) return;
    const current = s.economy.?.prices.fee;
    const now = forecast(s, current);
    if (now.n < 20) return;
    const dear = f(stats.said(.expensive)) / f(stats.count);
    // Keep the same ID even when the estimate changes. Accepting a ticket
    // adjustment must silence further offers for a day and a half.
    if (dear >= 0.15 and now.dear >= 0.15) {
        var target = current;
        while (target >= 5) {
            target -= 5;
            if (target < current * 3 / 4) break;
            const next = forecast(s, target);
            if (next.dear > 0.08) continue;
            list.scored(.fee, 0, 2, dear * 10, .{}, .{ .price = .{ .value = target } }, 0, "{d:.0}% of guests found the ${d} ticket poor value. At ${d}, about {d:.0}% would. That would lift the average value score by {d:.1} stars.", .{ dear * 100, current, target, next.dear * 100, 5 * (next.value - now.value) });
            return;
        }
        return;
    }
    if (capacity <= 20 or dear >= 0.05 or now.dear > 0.05) return;
    var day_guests = s.visits.count();
    for (s.visits.parties.items) |party| if (party.lodging != 0) {
        day_guests -= party.size;
    };
    if (f(day_guests) < f(capacity) * 0.9) return;
    var best = current;
    var projected = now;
    const ceiling = @min(current * 5 / 4, prices.maxFee(s.catalog.?.data()));
    while (best + 5 <= ceiling) {
        const next = forecast(s, best + 5);
        if (next.dear > 0.08 or 5 * (now.value - next.value) > 0.15) break;
        best += 5;
        projected = next;
    }
    if (best > current) list.scored(.fee, 0, 1, 2, .{}, .{ .price = .{ .value = best } }, 0, "The park is full with {d} day visitors. Raise the ticket from ${d} to ${d} to ease crowding. About {d:.0}% would still find it poor value.", .{ day_guests, current, best, projected.dear * 100 });
}

fn complaints(stats: *const feedback.Summary, def: *const catalog.Building) f64 {
    if (stats.count < 10) return 0;
    const thought: @import("../visitors/visitor_mood.zig").Thought = switch (def.serves orelse return 0) {
        .hunger, .meal => .pricey_food,
        .thirst => .pricey_drink,
        .souvenir => .pricey_souvenir,
        .tour, .view => .pricey_tour,
        .museum => .pricey_museum,
        .room => .pricey_room,
        else => return 0,
    };
    return f(stats.said(thought)) / f(stats.count);
}

fn loss(e: @import("../buildings/building_records.zig").Entry, b: *const catalog.Building, v: *const books.Venue, l: *advice.List) void {
    var streak: usize = 0;
    var days: usize = 0;
    var sold: f64 = 0;
    var refused: f64 = 0;
    for (v.days) |maybe| {
        const row = maybe orelse break;
        if (streak == days and row.profit() < 0) streak += 1;
        days += 1;
        sold += f(row.total.customers);
        refused += f(row.total.refused);
    }
    if (streak < 3) return;
    const last = v.days[0].?;
    sold /= f(days);
    refused /= f(days);
    var buf: [196]u8 = undefined;
    const cause: Text = if (refused > @max(2, sold * 0.4))
        print(&buf, "Per day, about {d:.0} guests walk away because of the price and {d:.0} buy. Try {s}.", .{ refused, sold, if (b.items.len == 0) @as(Text, "a lower price") else "lowering the dearest items" }) catch return
    else if (e.broken)
        "The building is closed for repairs."
    else
        print(&buf, "Only about {d:.0} customers a day find it. Check the Guests map and consider moving it beside a busy path.", .{sold}) catch return;
    l.scored(.losing, e.id, 1, 2 + f(-last.profit()) / 500, .{ .kind = .building, .id = e.id }, .{ .panel = .finance }, 0, "This {s} has lost money {d} days running. Yesterday it took ${d} and cost ${d} to run. {s}", .{ b.name, streak, last.total.income, last.cost, cause });
}

const Offset = enum { dear, cheap, close };
fn offset(current: u32, fair: u32) Offset {
    const step: u32 = if (fair < 20) 1 else if (fair < 200) 5 else 10;
    if (f(current) > f(fair) * 1.05) return .dear;
    if (current + step <= fair) return .cheap;
    return .close;
}

fn price(s: *const Sim, l: *advice.List, stats: *const feedback.Summary, kind: u16, sites: Kind) void {
    const data = s.catalog.?.data();
    const book = &s.economy.?.prices;
    const def = &data.buildings[kind];
    const share = complaints(stats, def);
    const target = advice.Target{ .kind = .building, .id = sites.lot };
    // Dave knows the fair prices of the last study, not today's.
    const studied = s.economy.?.studies.guests(book, kind) orelse return putOff(l, def, kind, sites, share, target, "Try charging less, or have guest services study what is fair.");
    const day = s.economy.?.studies.found(kind).?.day;
    const action = advice.Recommendation{ .price = .{ .kind = kind, .value = studied.fair(data, kind) } };
    var dear = advice.Buffer(190){};
    var cheap = advice.Buffer(190){};
    var worst: f64 = 1;
    var item_gain: f64 = 0;
    if (def.items.len != 0) {
        for (def.items, 0..) |it, i| {
            const current = book.item(data, kind, i);
            const worth = studied.fairItem(data, kind, i);
            const list = switch (offset(current, worth)) {
                .dear => &dear,
                .cheap => &cheap,
                .close => continue,
            };
            if (current < worth) {
                for (s.buildings.rows.items) |lot| {
                    if (lot.kind != kind or lot.ready > s.time.tick) continue;
                    item_gain += f(worth - current) * f(s.visits.books.lastSold(lot.id, @intCast(i)));
                }
            }
            worst = @max(worst, f(current) / f(worth));
            if (list.len < 145) list.formatInto("{s}{s} ${d} (fair ${d})", .{ if (list.len == 0) @as(Text, "") else ", ", it.name, current, worth });
        }
    } else {
        const current = book.price(data, kind);
        const worth = studied.fair(data, kind);
        const list = switch (offset(current, worth)) {
            .dear => &dear,
            .cheap => &cheap,
            .close => return stale(s, l, def, kind, sites, share, target),
        };
        worst = f(current) / f(worth);
        list.formatInto("${d} against a fair ${d}", .{ current, worth });
    }
    // Guests who already refuse a price won't pay more, whatever an old
    // study says.
    const refusing = sites.manyRefused();
    if (dear.len == 0 and (cheap.len == 0 or refusing)) return stale(s, l, def, kind, sites, share, target);
    const name = def.name;
    if (dear.len != 0 and (share >= 0.05 or worst > 1.3 or refusing)) {
        var gripe: [90]u8 = undefined;
        const rate = if (share >= 0.05) print(&gripe, " {d:.0}% of guests complained about these prices.", .{share * 100}) catch "" else "";
        const restore: Text = if (cheap.len != 0) "This also resets items priced below fair." else if (def.items.len != 0) "Bring these items back to fair." else "Bring the price back to fair.";
        l.scored(.price, kind, if (share >= 0.15) 2 else 1, 1 + share * 10, target, action, 0, "High prices at the {s} can put guests off buying. {s} in the study of day {d}.{s} {s}", .{ name, dear.text(), day, rate, restore });
    } else if (dear.len == 0 and cheap.len != 0 and (s.visits.rating() orelse 0) * 5 >= 1.6 and share < 0.03) {
        const current = book.price(data, kind);
        const extra = if (def.items.len == 0 and def.serves != .room and def.meal_price == 0) sites.customers * f(studied.fair(data, kind) -| current) else item_gain;
        var gain: [95]u8 = undefined;
        const estimate = if (extra > 0) print(&gain, " That could add up to ${d:.0} per day, though fewer would buy.", .{extra}) catch "" else "";
        l.scored(.price, kind, if (extra >= 1500) 2 else 1, 1 + extra / 1000, target, action, 0, "The {s} charges less than guests called fair on day {d}. {s}. Consider raising prices to fair.{s}", .{ name, day, cheap.text(), estimate });
    }
}

/// What the counters see, for a price nobody has studied lately.
fn putOff(l: *advice.List, def: *const catalog.Building, kind: u16, sites: Kind, share: f64, target: advice.Target, comptime then: Text) void {
    if (!sites.manyRefused()) return;
    const part = sites.refusedShare();
    l.scored(.price, kind, if (share >= 0.15) 2 else 1, 1 + 10 * @max(share, part / 2), target, .{ .panel = .report }, 0, "The {s} put off {d:.0} guests with its prices yesterday. {d:.0} bought. " ++ then, .{ def.name, sites.refused, sites.customers });
}

/// Prices are no higher than the last study found fair, yet guests refuse
/// them. Yesterday's count says so only if both are older than that.
fn stale(s: *const Sim, l: *advice.List, def: *const catalog.Building, kind: u16, sites: Kind, share: f64, target: advice.Target) void {
    const book = &s.economy.?;
    const studied = book.studies.guests(&book.prices, kind).?;
    if (def.meal_price != 0 and offset(book.prices.meal(s.catalog.?.data(), kind), studied.fairMeal(s.catalog.?.data(), kind)) == .dear)
        return putOff(l, def, kind, sites, share, target, "Try cheaper meals.");
    const latest = @max(book.studies.found(kind).?.day, book.prices.changed(s.catalog.?.data(), kind) orelse 0);
    if (latest + 1 >= book.day) return;
    putOff(l, def, kind, sites, share, target, "Our fair price may be out of date. Have guest services study it again.");
}

pub fn survey(s: *const Sim, l: *advice.List) void {
    const data = s.catalog.?.data();
    var kinds: [512]Kind = @splat(.{});
    for (s.buildings.rows.items) |e| {
        const b = e.definition(data);
        if (e.ready > s.time.tick or (b.price == 0 and b.items.len == 0)) continue;
        const kind = &kinds[e.kind];
        if (kind.count == 0) kind.lot = e.id;
        kind.count += 1;
        if (s.visits.receipts(e.id)) |v| {
            if (v.days[0]) |last| {
                kind.customers += f(last.total.customers);
                kind.refused += f(last.total.refused);
            }
        }
    }
    const summary = s.visits.feedback.summary();
    for (kinds[0..data.buildings.len], 0..) |sites, i| {
        if (sites.count > 0) price(s, l, &summary, @intCast(i), sites);
    }
    for (s.buildings.rows.items) |e| {
        if (kinds[e.kind].count == 0) continue;
        if (s.visits.receipts(e.id)) |v| loss(e, e.definition(data), v, l);
    }
}

/// Each off-price item already has a price record. Preflight the whole
/// basket before applying it through the usual per-item price command.
pub fn resetShop(s: *Sim, kind: u16, id: u64) anyerror!void {
    const data = s.catalog.?.data();
    const shop = &data.buildings[kind];
    const book = &s.economy.?;
    const studied = book.studies.guests(&book.prices, kind) orelse return error.AdviceExpired;
    var check = book.prices;
    var restore = std.StaticBitSet(256).empty;
    var key: [129]u8 = undefined;
    for (shop.items, 0..) |item, i| {
        const worth = studied.fairItem(data, kind, i);
        if (offset(check.item(data, kind, i), worth) == .close) continue;
        try check.apply(data, .{ .key = try print(&key, "{s}/{s}", .{ shop.id, item.id }), .value = f(worth) }, book.day);
        restore.set(i);
    }
    if (restore.count() == 0) return error.AdviceExpired;
    for (shop.items, 0..) |item, i| {
        if (!restore.isSet(i)) continue;
        const change = prices.Set{ .key = try print(&key, "{s}/{s}", .{ shop.id, item.id }), .value = f(studied.fairItem(data, kind, i)) };
        try command.apply(s, .{ .id = id, .tick = s.time.tick, .action = .{ .price = change } });
    }
}
