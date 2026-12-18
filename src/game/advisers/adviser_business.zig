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
};

fn f(n: anytype) f64 {
    return @floatFromInt(n);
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
    const action = advice.Recommendation{ .price = .{ .kind = kind, .value = def.price } };
    var dear = advice.Buffer(190){};
    var cheap = advice.Buffer(190){};
    var worst: f64 = 1;
    if (def.items.len != 0) {
        for (def.items, 0..) |it, i| {
            const current = book.item(data, kind, i);
            const list = switch (offset(current, it.price)) {
                .dear => &dear,
                .cheap => &cheap,
                .close => continue,
            };
            worst = @max(worst, f(current) / f(it.price));
            if (list.len < 145) list.formatInto("{s}{s} ${d} (fair ${d})", .{ if (list.len == 0) @as(Text, "") else ", ", it.name, current, it.price });
        }
    } else {
        const current = book.price(data, kind);
        const list = switch (offset(current, def.price)) {
            .dear => &dear,
            .cheap => &cheap,
            .close => return,
        };
        worst = f(current) / f(def.price);
        list.formatInto("${d} against a fair ${d}", .{ current, def.price });
    }
    const name = def.name;
    if (dear.len != 0 and (share >= 0.05 or worst > 1.3)) {
        var gripe: [90]u8 = undefined;
        const rate = if (share >= 0.05) print(&gripe, " {d:.0}% of guests complained about these prices.", .{share * 100}) catch "" else "";
        const restore: Text = if (cheap.len != 0) "This also resets items priced below fair." else if (def.items.len != 0) "Bring these items back to fair." else "Bring the price back to fair.";
        l.scored(.price, kind, if (share >= 0.15) 2 else 1, 1 + share * 10, target, action, 0, "High prices at the {s} can put guests off buying. {s}.{s} {s}", .{ name, dear.text(), rate, restore });
    } else if (dear.len == 0 and cheap.len != 0 and (s.visits.rating() orelse 0) * 5 >= 1.6 and share < 0.03) {
        const current = book.price(data, kind);
        const extra = if (def.items.len == 0 and def.serves != .room and def.meal_price == 0) sites.customers * f(def.price -| current) else 0;
        var gain: [95]u8 = undefined;
        const estimate = if (extra > 0) print(&gain, " At yesterday's customer count that could add about ${d:.0} per day.", .{extra}) catch "" else "";
        l.scored(.price, kind, if (extra >= 1500) 2 else 1, 1 + extra / 1000, target, action, 0, "The {s} charges less than guests expect. {s}. Consider raising prices to fair.{s}", .{ name, cheap.text(), estimate });
    }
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
            if (v.days[0]) |last| kind.customers += f(last.total.customers);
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
    var check = book.prices;
    var restore = std.StaticBitSet(256).empty;
    var key: [129]u8 = undefined;
    for (shop.items, 0..) |item, i| {
        if (offset(check.item(data, kind, i), item.price) == .close) continue;
        try check.apply(data, .{ .key = try print(&key, "{s}/{s}", .{ shop.id, item.id }), .value = f(item.price) }, book.day);
        restore.set(i);
    }
    if (restore.count() == 0) return error.AdviceExpired;
    for (shop.items, 0..) |item, i| {
        if (!restore.isSet(i)) continue;
        const change = prices.Set{ .key = try print(&key, "{s}/{s}", .{ shop.id, item.id }), .value = f(item.price) };
        try command.apply(s, .{ .id = id, .tick = s.time.tick, .action = .{ .price = change } });
    }
}
