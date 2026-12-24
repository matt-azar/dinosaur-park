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

const study = @import("../../game/economy/price_study.zig");

fn studyLabel(w: *const Sim, subject: u16, buf: []u8, idle: Text, wide: bool) !Text {
    const job = w.economy.?.studies.job(subject) orelse return idle;
    return print(buf, "{s}{d}%", .{ if (wide) @as(Text, "Studying the price, ") else "", 100 * job.done / study.effort(w.catalog.?.data()) });
}

/// Ask for the fair price, or watch the request.
fn studyButton(c: hud.Canvas, w: *const Sim, slot: clay.Rect, subject: u16, idle: Text) !void {
    var buf: [48]u8 = undefined;
    const label = try studyLabel(w, subject, &buf, idle, slot.w > 150);
    if (w.economy.?.studies.job(subject) != null) return @import("development.zig").line(c, slot.x, slot.y + slot.h / 2 - 6, slot.w, label, 10.5, dim);
    try c.control(slot, label, .{ .park_control = .{ .study = subject } }, false);
    if (c.area(slot.x, slot.y, slot.w, slot.h, .{ .park_control = .{ .study = subject } }))
        @import("development.zig").hint(c, "Ask a Guest Services Office what guests think is fair. One request per office at a time.");
}

/// The line under a price: how many it puts off, then the study.
fn studyLine(b: *Body, w: *const Sim, subject: u16, refused: u64) !void {
    var buf: [80]u8 = undefined;
    if (refused != 0) {
        if (b.visible(b.y, 20)) try b.c.?.text(b.x, b.y + 3, try print(&buf, "{d} put off by the price today", .{refused}), 10.5, ochre);
        b.y += 22;
    }
    try answerLine(b, w, subject);
}

/// The latest answer keeps its day until a new study replaces it.
fn answerLine(b: *Body, w: *const Sim, subject: u16) !void {
    defer b.y += 32;
    if (!b.visible(b.y, 26)) return;
    const c = b.c.?;
    const found = w.economy.?.studies.found(subject) orelse
        return studyButton(c, w, .{ .x = b.x, .y = b.y, .w = @min(b.w, 200), .h = 26 }, subject, "Study the fair price");
    var buf: [80]u8 = undefined;
    const text = if (subject == study.ticket) try print(&buf, "Fair on day {d}: about ${d}", .{ found.day, found.price }) else try print(&buf, "Fair as of day {d}", .{found.day});
    try @import("development.zig").line(c, b.x, b.y + 7, b.w - 96, text, 10.5, green);
    try studyButton(c, w, .{ .x = b.x + b.w - 90, .y = b.y, .w = 90, .h = 26 }, subject, "Ask again");
}

fn verdict(price: u32, studied: ?u32, plain: u32, good: u32, warn: u32, bad: u32) u32 {
    const fair = studied orelse return plain;
    return if (price * 100 > fair * 130) bad else if (price * 100 > fair * 105) warn else good;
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
    try answerLine(b, w, study.ticket);
    b.y += 2;
}

fn priceColumns(b: *Body) [3]clay.Rect {
    var cols: [3]clay.Rect = undefined;
    clay.row(.{ .x = b.x, .y = b.y, .w = b.w, .h = 32 }, 5, &.{ 0, @min(160, b.w * 0.39), 70 }, &cols);
    return cols;
}

fn row(b: *Body, w: *const Sim, choice: Choice, title: Text, fair: ?u32, present: bool) !void {
    defer b.y += 37;
    if (!b.visible(b.y, 32)) return;
    const c = b.c.?;
    const q = choice.quote(w.catalog.?.data(), &w.economy.?.prices);
    const color = verdict(q.price, fair, ink, green, ochre, red);
    const cols = priceColumns(b);
    const inset: f32 = if (choice.field == .item) 10 else 0;
    var buf: [56]u8 = undefined;
    // A service shows its fair price under its name, beside "Ask again".
    const below = choice.field != .item and fair != null;
    const line = @import("development.zig").line;
    try line(c, cols[0].x + inset, b.y + @as(f32, if (below) 3 else 10), cols[0].w - inset, title, 10.5, if (present) ink else dim);
    if (below) try line(c, cols[0].x, b.y + 18, cols[0].w, try print(&buf, "fair ${d} on day {d}", .{ fair.?, w.economy.?.studies.found(choice.kind).?.day }), 9, dim);
    try stepper(c, w, cols[1], choice, q, color);
    if (choice.field == .service) {
        try studyButton(c, w, .{ .x = cols[2].x, .y = b.y + 2, .w = cols[2].w, .h = 28 }, choice.kind, if (fair == null) "Study" else "Ask again");
    } else if (fair != null and choice.field == .item)
        try c.centered(cols[2].x, b.y + 10, cols[2].w, try print(&buf, "Fair ${d}", .{fair.?}), 10, dim);
}

fn liveLotRow(b: *Body, w: *const Sim, choice: Choice, title: Text, fair: ?u32, count: usize) !void {
    defer b.y += 34;
    if (!b.visible(b.y, 30)) return;
    const c = b.c.?;
    const def = &w.catalog.?.data().buildings[choice.kind];
    const q = choice.quote(w.catalog.?.data(), &w.economy.?.prices);
    const color = verdict(q.price, fair, kit.text, kit.good, kit.warn, kit.bad);
    try @import("development.zig").line(c, b.x, b.y + 20 - kit.body, 110, title, kit.body, kit.text);
    try kitStepper(c, w, b.x + 114, b.y, 58, choice, q, color);
    var buf: [160]u8 = undefined;
    if (fair) |value| {
        const fair_text = try print(&buf, "fair ${d}", .{value});
        const fw = c.bodyWidth(fair_text, kit.small);
        try c.text(b.x + b.w - fw, b.y + 19 - kit.small, fair_text, kit.small, kit.dim);
    }
    if (count > 1 and c.area(b.x + 230, b.y, @max(0, b.w - 230), 30, .block))
        @import("development.zig").hint(c, try print(&buf, "The price applies to all {d} of your {s} buildings.", .{ count, def.name }));
}

pub fn prices(b: *Body, w: *const Sim, kind: u16, count: usize, lot: ?u32) !void {
    const def = &w.catalog.?.data().buildings[kind];
    var buf: [400]u8 = undefined;
    const book = &w.economy.?.prices;
    const guests = w.economy.?.studies.guests(book, kind);
    const refused = if (lot) |id| (if (w.visits.receipts(id)) |v| v.today().refused else 0) else 0;
    const name = if (count == 0) def.name else try print(&buf, "{s}  ({d})", .{ def.name, count });
    if (def.items.len != 0) {
        if (lot != null) {
            const cols = [_]kit.Col{
                .{ .title = "Item" },
                .{ .title = "Price", .width = 100, .alignment = .center },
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
                const fair: ?u32 = if (guests) |g| g.fairItem(w.catalog.?.data(), kind, i) else null;
                const color = verdict(q.price, fair, kit.text, kit.good, kit.warn, kit.bad);
                var label: [144]u8 = undefined;
                const title = try @import("finance.zig").itemName(&label, w.catalog.?.data(), w.visits.market.mascot, item.*);
                const sold = w.visits.books.sold(lot.?, id, true);
                try kit.row(c, b.x, y, b.w, 34, i, false, null);
                var cell_buf: [32]u8 = undefined;
                if (fair) |value| {
                    try kit.cell(c, cells[0], y, 20, title, kit.body, kit.text, .left);
                    try kit.cell(c, cells[0], y + 16, 16, try print(&cell_buf, "fair ${d}", .{value}), kit.small, kit.dim, .left);
                } else try kit.cell(c, cells[0], y, 34, title, kit.body, kit.text, .left);
                try kitStepper(c, w, cells[1].x + (cells[1].w - 98) / 2, y + 2, 44, choice, q, color);
                try kit.cell(c, cells[2], y, 34, try print(&cell_buf, "{d}", .{sold}), kit.body, kit.text, .right);
            }
            b.y += 3;
            return studyLine(b, w, kind, refused);
        }
        b.y += 6;
        if (b.visible(b.y, 26)) try studyButton(b.c.?, w, .{ .x = b.x + b.w - 70, .y = b.y - 4, .w = 70, .h = 26 }, kind, if (guests == null) "Study" else "Ask again");
        var dated: [440]u8 = undefined;
        try b.text(if (w.economy.?.studies.found(kind)) |found| try print(&dated, "{s}    •    fair on day {d}", .{ name, found.day }) else name, if (count == 0) dim else teal);
        for (def.items, 0..) |*item, i| {
            const id: u16 = @intCast(i);
            var label: [144]u8 = undefined;
            const title = try @import("finance.zig").itemName(&label, w.catalog.?.data(), w.visits.market.mascot, item.*);
            try row(b, w, .{ .field = .item, .kind = kind, .item = id }, title, if (guests) |g| g.fairItem(w.catalog.?.data(), kind, i) else null, count > 0);
        }
    } else if (def.price != 0) {
        const heading: Text = if (lot == null) name else if (def.kind == .resort) "Price per night" else "Price";
        if (lot != null) {
            try liveLotRow(b, w, .{ .field = .service, .kind = kind }, heading, if (guests) |g| g.fair(w.catalog.?.data(), kind) else null, count);
        } else try row(b, w, .{ .field = .service, .kind = kind }, heading, if (guests) |g| g.fair(w.catalog.?.data(), kind) else null, count > 0);
    }
    if (def.meal_price != 0) {
        var meal: [430]u8 = undefined;
        const title: Text = if (lot == null) try print(&meal, "{s} meal", .{def.name}) else "Meal price";
        if (lot != null) {
            try liveLotRow(b, w, .{ .field = .meal, .kind = kind }, title, if (guests) |g| g.fairMeal(w.catalog.?.data(), kind) else null, count);
        } else try row(b, w, .{ .field = .meal, .kind = kind }, title, if (guests) |g| g.fairMeal(w.catalog.?.data(), kind) else null, count > 0);
    }
    if (lot != null) try studyLine(b, w, kind, refused);
}
