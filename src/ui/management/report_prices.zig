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
const kit = @import("kit.zig");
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
        try c.outlinedBox(slot.x, slot.y, slot.w, slot.h, 3, 0xb9a77a, 0xe9dcc0);
        try c.buttonLabel(slot.x, slot.y, slot.w, slot.h, label, 0x554b3f);
        return;
    };
    try c.control(slot, label, .{ .park_control = .{ .price = .{ .choice = choice, .raise = raise } } }, false);
}

fn stepper(c: hud.Canvas, w: *const Sim, slot: clay.Rect, choice: Choice, quote: Quote, color: u32) !void {
    var buf: [80]u8 = undefined;
    var part: [20]u8 = undefined;
    const value = if (quote.share) |share| try print(&buf, "{s} (${d})", .{ try shareWord(share, &part), quote.price }) else try print(&buf, "${d}", .{quote.price});
    const size = if (quote.share == null and slot.w <= 130) hud.Canvas.em(18) else hud.Canvas.button_size;
    var cols: [3]clay.Rect = undefined;
    clay.row(slot, 4, &.{ 23, 0, 26 }, &cols);
    try button(c, cols[0], choice, false, w);
    try c.centered(cols[1].x, cols[1].y + 20 - size, cols[1].w, value, size, color);
    try button(c, cols[2], choice, true, w);
}

fn kitStepper(c: hud.Canvas, w: *const Sim, x: f32, y: f32, value_w: f32, choice: Choice, quote: Quote, color: u32) !void {
    var buf: [40]u8 = undefined;
    const value = try print(&buf, "${d}", .{quote.price});
    var cols: [3]clay.Rect = undefined;
    clay.row(.{ .x = x, .y = y, .w = 24 + 2 + value_w + 2 + 26, .h = 30 }, 2, &.{ 24, value_w, 26 }, &cols);
    try button(c, cols[0], choice, false, w);
    try c.centered(cols[1].x, cols[1].y + 20 - kit.body, cols[1].w, value, kit.body, color);
    try button(c, cols[2], choice, true, w);
}

pub fn tickets(b: *Body, w: *const Sim) !void {
    const data = w.catalog.?.data();
    const book = &w.economy.?.prices;
    const em15 = hud.Canvas.button_size;
    for ([_]Text{ "Ticket price", "Children pay", "Seniors pay" }, 0..) |label, i| {
        defer b.y += 34;
        if (!b.visible(b.y, 30)) continue;
        const c = b.c.?;
        const choice = Choice.at(data, i);
        const quote = choice.quote(data, book);
        const ctrl_x = b.x + @min(124, b.w * 0.3);
        const ctrl_w: f32 = if (i == 0) 121 else 207;
        _ = try kit.pair(c, b.x - 4, b.y - 2, b.w + 8, 34, i, null, false);
        try @import("development.zig").line(c, b.x, b.y + 20 - em15, ctrl_x - b.x - 6, label, em15, ink);
        try stepper(c, w, .{ .x = ctrl_x, .y = b.y, .w = @min(ctrl_w, b.x + b.w - ctrl_x), .h = 30 }, choice, quote, ink);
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

fn liveLotRow(b: *Body, w: *const Sim, choice: Choice, title: Text, fair: u32, count: usize) !void {
    defer b.y += 34;
    if (!b.visible(b.y, 30)) return;
    const c = b.c.?;
    const def = &w.catalog.?.data().buildings[choice.kind];
    const q = choice.quote(w.catalog.?.data(), &w.economy.?.prices);
    const color = if (q.price * 100 > fair * 130) kit.bad else if (q.price * 100 > fair * 105) kit.warn else kit.good;
    try @import("development.zig").line(c, b.x, b.y + 20 - kit.body, 110, title, kit.body, kit.text);
    try kitStepper(c, w, b.x + 114, b.y, 58, choice, q, color);
    var buf: [240]u8 = undefined;
    const fair_text = try print(&buf, "fair ${d}", .{fair});
    const fw = c.bodyWidth(fair_text, kit.small);
    try c.text(b.x + b.w - fw, b.y + 19 - kit.small, fair_text, kit.small, kit.dim);
    if (c.area(b.x + 230, b.y, @max(0, b.w - 230), 30, .block)) {
        var tip: [280]u8 = undefined;
        var extra: [100]u8 = undefined;
        const suffix = if (count > 1) try print(&extra, " The price applies to all {d} of your {s} buildings.", .{ count, def.name }) else "";
        @import("development.zig").hint(c, try print(&tip, "Guests think about ${d} is fair. Above that, every step up turns more of them away. Tourists and happy guests pay more. Far above fair most refuse, and that nicks the rating a little.{s}", .{ fair, suffix }));
    }
}

pub fn prices(b: *Body, w: *const Sim, kind: u16, count: usize, lot: ?u32) !void {
    const def = &w.catalog.?.data().buildings[kind];
    const live_lot = lot != null and b.c != null and b.c.?.window == null;
    var buf: [400]u8 = undefined;
    const name = if (count == 0) def.name else try print(&buf, "{s}  ({d})", .{ def.name, count });
    if (def.items.len != 0) {
        if (live_lot) {
            const cols = [_]kit.Col{
                .{ .title = "Item" },
                .{ .title = "Price", .width = 100, .alignment = .center },
                .{ .title = "Fair", .width = 40, .alignment = .right },
                .{ .title = "Today", .width = 44, .alignment = .right },
            };
            if (b.visible(b.y, 19)) _ = try kit.header(b.c.?, b.x, b.y, b.w, &cols);
            b.y += 19;
            var cells: [cols.len]clay.Rect = undefined;
            kit.rowCells(b.x, b.w, &cols, &cells);
            for (def.items, 0..) |*item, i| {
                const y = b.y;
                b.y += 35;
                if (!b.visible(y, 34)) continue;
                const c = b.c.?;
                const id: u16 = @intCast(i);
                const choice = Choice{ .field = .item, .kind = kind, .item = id };
                const q = choice.quote(w.catalog.?.data(), &w.economy.?.prices);
                const color = if (q.price * 100 > item.price * 130) kit.bad else if (q.price * 100 > item.price * 105) kit.warn else kit.good;
                var label: [144]u8 = undefined;
                const title = try @import("finance.zig").itemName(&label, w.catalog.?.data(), w.visits.market.mascot, item.*);
                const sold = w.visits.books.sold(lot.?, id, true);
                try kit.row(c, b.x, y, b.w, 34, i, false, null);
                try kit.cell(c, cells[0], y, 34, title, kit.body, kit.text, .left);
                try kitStepper(c, w, cells[1].x + (cells[1].w - 98) / 2, y + 2, 44, choice, q, color);
                var cell_buf: [32]u8 = undefined;
                try kit.cell(c, cells[2], y, 34, try print(&cell_buf, "${d}", .{item.price}), kit.body, kit.dim, .right);
                try kit.cell(c, cells[3], y, 34, try print(&cell_buf, "{d}", .{sold}), kit.body, kit.text, .right);
            }
            b.y += 3;
            return;
        }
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
        if (live_lot) {
            try liveLotRow(b, w, .{ .field = .service, .kind = kind }, heading, def.price, count);
        } else try row(b, w, .{ .field = .service, .kind = kind }, heading, def.price, count > 0, null);
    }
    if (def.meal_price != 0) {
        var meal: [430]u8 = undefined;
        const title: Text = if (lot == null) try print(&meal, "{s} meal", .{def.name}) else "Meal price";
        if (live_lot) {
            try liveLotRow(b, w, .{ .field = .meal, .kind = kind }, title, def.meal_price, count);
        } else try row(b, w, .{ .field = .meal, .kind = kind }, title, def.meal_price, count > 0, null);
    }
}
