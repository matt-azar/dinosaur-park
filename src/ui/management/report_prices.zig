//! The park sheet and the selected lot share the same price controls.
//! Choice stores only catalogue indices. Re-read the ledger at click time.
const std = @import("std");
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

fn button(c: hud.Canvas, x: f32, y: f32, choice: Choice, raise: bool, w: *const Sim) !void {
    const label: Text = if (raise) "+" else "-";
    var key: [129]u8 = undefined;
    _ = choice.change(w.catalog.?.data(), &w.economy.?.prices, raise, &key) catch {
        try c.box(x, y, 25, 30, 5, 0xd8c49a);
        try c.centered(x, y + 7, 25, label, 12, dim);
        return;
    };
    try c.button(x, y, 25, 30, label, .{ .park_control = .{ .price = .{ .choice = choice, .raise = raise } } }, false);
}

fn stepper(c: hud.Canvas, w: *const Sim, x: f32, y: f32, width: f32, choice: Choice, quote: Quote, color: u32) !void {
    var buf: [80]u8 = undefined;
    var part: [20]u8 = undefined;
    const value = if (quote.share) |share| try print(&buf, "{s} (${d})", .{ try shareWord(share, &part), quote.price }) else try print(&buf, "${d}", .{quote.price});
    try button(c, x, y, choice, false, w);
    const size: f32 = if (choice.field == .entrance) 12 else 10;
    try c.centered(x + 25, y + @as(f32, if (c.window == null) (30 - size) / 2 else 8), width - 50, value, size, color);
    try button(c, x + width - 25, y, choice, true, w);
}

pub fn tickets(b: *Body, w: *const Sim) !void {
    const data = w.catalog.?.data();
    const book = &w.economy.?.prices;
    const x = b.x + @min(124, b.w * 0.38);
    for ([_]Text{ "Ticket price", "Children pay", "Seniors pay" }, 0..) |label, i| {
        if (b.visible(b.y, 30)) {
            const c = b.c.?;
            const choice = Choice.at(data, i);
            try c.text(b.x, b.y + @as(f32, if (c.window == null) 10 else 8), label, 10, ink);
            const width = @min(if (i == 0) @as(f32, 122) else 207, b.x + b.w - x);
            try stepper(c, w, x, b.y, width, choice, choice.quote(data, book), ink);
        }
        b.y += 34;
    }
}

fn rowLabel(c: hud.Canvas, x: f32, y: f32, width: f32, value: Text, color: u32) !void {
    const size: f32 = 10;
    const t = c.bodyWidth(value, size);
    const scale = @min(1, width / @max(1, t));
    try c.text(x, y + 8 + 5 * (1 - scale), value, size * scale, color);
}
fn row(b: *Body, w: *const Sim, choice: Choice, title: Text, fair: u32, present: bool, sold: ?u64) !void {
    defer b.y += 34;
    if (!b.visible(b.y, 30)) return;
    const c = b.c.?;
    const q = choice.quote(w.catalog.?.data(), &w.economy.?.prices);
    const color = if (q.price * 100 > fair * 130) @as(u32, red) else if (q.price * 100 > fair * 105) @as(u32, ochre) else green;
    const split = @min(234, b.w - if (sold != null) @as(f32, 200) else 187);
    const inset: f32 = if (choice.field == .item and sold == null) 10 else 0;
    try rowLabel(c, b.x + inset, b.y, split - inset - 4, title, if (present) ink else dim);
    const x = b.x + split;
    const width: f32 = if (sold != null) 104 else 118;
    try stepper(c, w, x, b.y, width, choice, q, color);
    var buf: [56]u8 = undefined;
    if (sold) |n| {
        try c.centered(x + width + 2, b.y + 8, 44, try print(&buf, "${d}", .{fair}), 10, dim);
        try c.centered(x + width + 48, b.y + 8, 46, try print(&buf, "{d}", .{n}), 10, ink);
    } else try c.centered(x + width + 2, b.y + 8, 67, try print(&buf, "fair ${d}", .{fair}), 10, dim);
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
                const x = b.x + @min(234, b.w - 200);
                try c.text(b.x, b.y + 2, "Item", 10, teal);
                try c.centered(x, b.y + 2, 104, "Price", 10, teal);
                try c.centered(x + 106, b.y + 2, 44, "Fair", 10, teal);
                try c.centered(x + 152, b.y + 2, 46, "Today", 10, teal);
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
