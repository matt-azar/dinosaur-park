//! The park sheet and the selected lot share the same price controls.
//! Choice stores only catalogue indices. Re-read the ledger at click time.
const std = @import("std");
const clay = @import("../clay.zig");
const hud = @import("../hud/hud.zig");
const font = @import("../font.zig");
const Body = @import("counsel.zig").Body;
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const Choice = @import("finance.zig").Choice;
const Quote = @import("finance.zig").Quote;
const Text = []const u8;
const print = std.fmt.bufPrint;
const ink = 0x2b231d;
const teal = 0x1e4a48;
const green = 0x287064;
const dim = 0x63584a;
const ochre = 0x935018;
const red = 0x993f2c;

fn shareWord(share: f64, buf: []u8) !Text {
    if (share <= 0) return "Free";
    if (share >= 1) return "Full price";
    if (share == 0.25) return "Quarter";
    if (share == 0.5) return "Half";
    if (share == 0.75) return "Three quarters";
    return print(buf, "{d:.0}%", .{100 * share});
}

fn button(c: hud.Canvas, slot: clay.Rect, choice: Choice, raise: bool, w: *const Sim) !void {
    const label: Text = if (raise) "+" else "-";
    var key: [129]u8 = undefined;
    _ = choice.change(w.catalog.?.data(), &w.economy.?.prices, raise, &key) catch {
        try c.box(slot.x, slot.y, slot.w, slot.h, 5, 0xe7dcbd);
        try c.buttonLabel(slot.x, slot.y, slot.w, slot.h, label, dim);
        return;
    };
    try c.control(slot, label, .{ .park_control = .{ .price = .{ .choice = choice, .raise = raise } } }, false);
}

fn stepper(c: hud.Canvas, w: *const Sim, slot: clay.Rect, choice: Choice, quote: Quote, color: u32) !void {
    var buf: [80]u8 = undefined;
    var part: [20]u8 = undefined;
    const value = if (quote.share) |share| try print(&buf, "{s} (${d})", .{ try shareWord(share, &part), quote.price }) else try print(&buf, "${d}", .{quote.price});
    const side = @min(32, slot.w * 0.29);
    var cols: [3]clay.Rect = undefined;
    clay.row(slot, 2, &.{ side, 0, side }, &cols);
    try button(c, cols[0], choice, false, w);
    try c.centered(cols[1].x, cols[1].y + 10, cols[1].w, value, 11.5, color);
    try button(c, cols[2], choice, true, w);
}

pub fn tickets(b: *Body, w: *const Sim) !void {
    const data = w.catalog.?.data();
    const book = &w.economy.?.prices;
    for ([_]Text{ "Adult ticket", "Children pay", "Seniors pay" }, 0..) |label, i| {
        defer b.y += 38;
        if (!b.visible(b.y, 32)) continue;
        const c = b.c.?;
        var slots: [2]clay.Rect = undefined;
        clay.row(.{ .x = b.x, .y = b.y, .w = b.w, .h = 32 }, 8, &.{ 0, @min(244, b.w * 0.64) }, &slots);
        const choice = Choice.at(data, i);
        try @import("development.zig").line(c, slots[0].x, b.y + 10, slots[0].w, label, 11, ink);
        try stepper(c, w, slots[1], choice, choice.quote(data, book), ink);
    }
}

fn priceColumns(b: *Body, sold: bool) [4]clay.Rect {
    const frame = clay.Rect{ .x = b.x, .y = b.y, .w = b.w, .h = 32 };
    var cols: [4]clay.Rect = undefined;
    if (sold) {
        clay.row(frame, 4, &.{ 0, @min(124, b.w * 0.35), 40, 46 }, &cols);
    } else {
        clay.row(frame, 5, &.{ 0, @min(160, b.w * 0.39), 70 }, cols[0..3]);
    }
    return cols;
}

fn row(b: *Body, w: *const Sim, choice: Choice, title: Text, fair: u32, present: bool, sold: ?u64) !void {
    defer b.y += 37;
    if (!b.visible(b.y, 32)) return;
    const c = b.c.?;
    const q = choice.quote(w.catalog.?.data(), &w.economy.?.prices);
    const color = if (q.price * 100 > fair * 130) @as(u32, red) else if (q.price * 100 > fair * 105) @as(u32, ochre) else green;
    const cols = priceColumns(b, sold != null);
    const inset: f32 = if (choice.field == .item and sold == null) 10 else 0;
    try @import("development.zig").line(c, cols[0].x + inset, b.y + 10, cols[0].w - inset, title, 10.5, if (present) ink else dim);
    try stepper(c, w, cols[1], choice, q, color);
    var buf: [56]u8 = undefined;
    if (sold) |n| {
        try c.centered(cols[2].x, b.y + 10, cols[2].w, try print(&buf, "${d}", .{fair}), 10, dim);
        try c.centered(cols[3].x, b.y + 10, cols[3].w, try print(&buf, "{d}", .{n}), 10, ink);
    } else try c.centered(cols[2].x, b.y + 10, cols[2].w, try print(&buf, "Fair ${d}", .{fair}), 10, dim);
}

pub fn prices(b: *Body, w: *const Sim, kind: u16, count: usize, lot: ?u32) !void {
    const def = &w.catalog.?.data().buildings[kind];
    var buf: [400]u8 = undefined;
    const name = if (count == 0) def.name else try print(&buf, "{s}  ({d})", .{ def.name, count });
    if (def.items.len != 0) {
        if (lot == null) {
            b.y += 6;
            try b.text(name, if (count == 0) dim else teal);
        } else {
            if (b.visible(b.y, 20)) {
                const c = b.c.?;
                const cols = priceColumns(b, true);
                try c.text(cols[0].x, b.y + 2, "Item", 10, teal);
                for (cols[1..], [_]Text{ "Price", "Fair", "Today" }) |cell, label| try c.centered(cell.x, b.y + 2, cell.w, label, 10, teal);
            }
            b.y += 21;
        }
        for (def.items, 0..) |*item, i| {
            const id: u16 = @intCast(i);
            var label: [144]u8 = undefined;
            const title = try @import("finance.zig").itemName(&label, w.catalog.?.data(), w.visits.market.mascot, item.*);
            try row(b, w, .{ .field = .item, .kind = kind, .item = id }, title, item.price, count > 0, if (lot) |target| w.visits.books.sold(target, id, true) else null);
        }
    } else if (def.price != 0) {
        const heading: Text = if (lot == null) name else if (def.kind == .resort) "Price per night" else "Price";
        try row(b, w, .{ .field = .service, .kind = kind }, heading, def.price, count > 0, null);
    }
    if (def.meal_price != 0) {
        var meal: [430]u8 = undefined;
        const title: Text = if (lot == null) try print(&meal, "{s} meal", .{def.name}) else "Meal price";
        try row(b, w, .{ .field = .meal, .kind = kind }, title, def.meal_price, count > 0, null);
    }
}
