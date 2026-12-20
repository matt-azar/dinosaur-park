//! The top-right building inspector shares price controls with Park & Tickets.
//! Live readings never create sales records, reserve spaces or dispatch work.
const std = @import("std");
const clay = @import("../clay.zig");
const print = std.fmt.bufPrint;
const hud = @import("../hud/hud.zig");
const Canvas = hud.Canvas;
const Body = @import("counsel.zig").Body;
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const Entry = @import("../../game/buildings/building_records.zig").Entry;
const books = @import("../../game/visitors/visitor_books.zig");
const payroll = @import("../../game/economy/economy_payroll.zig");
const money = @import("../../game/economy/economy.zig");
const HZ = @import("../../integration/clock.zig").HZ;
const fees = @import("report_prices.zig");
const details = @import("inspection_detail.zig");
const dev = @import("development.zig");
const kit = @import("kit.zig");
const construction = @import("../../game/buildings/construction.zig");
const ink = 0x2b231d;
const teal = 0x1e4a48;
const rust = 0xa8432f;
const dim = 0x63584a;
const ochre = 0xa06417;
const sand = 0xe5d6b4;
const Text = []const u8;

fn f(n: anytype) f32 {
    return @floatFromInt(n);
}

pub fn chips(b: *Body, count: usize) [4]clay.Rect {
    var slots: [4]clay.Rect = undefined;
    clay.row(.{ .x = b.x, .y = b.y, .w = b.w, .h = 42 }, 4, (&[_]f32{ 0, 0, 0, 0 })[0..count], slots[0..count]);
    return slots;
}

pub fn chipAt(c: Canvas, slot: clay.Rect, label: Text, value: Text, color: u32) !void {
    if (c.window == null) return dev.statColor(c, slot.x, slot.y, slot.w, label, value, color);
    try c.box(slot.x, slot.y, slot.w, slot.h, 4, sand);
    try c.centered(slot.x, slot.y + 6, slot.w, label, 9.5, teal);
    try c.centered(slot.x, slot.y + 23, slot.w, value, 11.5, color);
}

fn stats(b: *Body, s: *const Sim, e: Entry, v: *const books.Venue, bill: *const payroll.Bill, priced: bool) !void {
    const data = s.catalog.?.data();
    const def = e.definition(data);
    var buf: [136]u8 = undefined;
    if (b.visible(b.y, 44)) {
        const c = b.c.?;
        const today = v.today();

        var cash: [28]u8 = undefined;
        const daily = books.dailyCost(s, e, bill);
        const staff_role = payroll.Role.fromKind(def.kind);
        const n: usize = if (priced) (if (v.days[0] != null) @as(usize, 4) else 3) else if (staff_role != null) @as(usize, 2) else 1;
        const slots = chips(b, n);
        if (priced) {
            try chipAt(c, slots[0], "Sold today", try print(&buf, "{d}", .{today.customers}), kit.text);
            try chipAt(c, slots[1], "Taken today", hud.dollars(&cash, @intCast(today.income)), kit.text);
            try chipAt(c, slots[2], "Cost a day", hud.dollars(&cash, @intCast(daily)), kit.text);
            if (v.days[0]) |d| {
                const profit = d.profit();
                const value = hud.dollars(&cash, profit);
                try chipAt(c, slots[3], "Yesterday", if (live(b) and profit > 0) try print(&buf, "+{s}", .{value}) else value, if (profit < 0) kit.bad else kit.good);
            }
        } else if (staff_role) |role| {
            try chipAt(c, slots[0], "Upkeep a day", hud.dollars(&cash, books.upkeep(s, e)), kit.text);
            try chipAt(c, slots[1], if (live(b)) "Staff" else "Staff employed", try print(&buf, "{d} of {d}", .{ bill.filled.get(role), bill.capacity.get(role) }), kit.text);
        } else try chipAt(c, slots[0], "Upkeep a day", hud.dollars(&cash, @intCast(daily)), kit.text);
        if (live(b)) {
            if (priced) {
                if (c.area(slots[0].x, b.y, slots[0].w, 42, .block)) dev.hint(c, if (def.items.len > 0) try print(&buf, "{d} looked around without buying. {d} were put off by the prices.", .{ today.looked, today.refused }) else try print(&buf, "{d} turned away by the price today.", .{today.refused}));
                if (c.area(slots[1].x, b.y, slots[1].w, 42, .block)) dev.hint(c, "Takings since the morning.");
                if (c.area(slots[2].x, b.y, slots[2].w, 42, .block)) dev.hint(c, try print(&buf, "Upkeep ${d} a day, ${d} in stock today, ${d} in wages.", .{ books.upkeep(s, e), s.visits.supplies.of(e.id), daily -| books.upkeep(s, e) -| s.visits.supplies.of(e.id) }));
                if (n == 4 and c.area(slots[3].x, b.y, slots[3].w, 42, .block)) dev.hint(c, "Income less running cost, yesterday.");
            } else if (staff_role) |role| {
                if (c.area(slots[1].x, b.y, slots[1].w, 42, .{ .key = 'j' })) dev.hint(c, try print(&buf, "{s} cost ${d} each a day. Click to manage staff.", .{ @import("roster.zig").title(role), role.wage(data) }));
            }
        }
    }
    b.y += if (live(b)) @as(f32, 46) else 50;
    if (std.mem.eql(u8, def.id, "restaurant")) {
        const credit = books.kitchen(s, e.id).share;
        if (credit > 0) try b.paragraph(0, b.w, try print(&buf, "Today’s kitchen rebate saves this restaurant ${d} on upkeep.", .{credit}), 11, 20, teal);
    }
}

fn repair(b: *Body, s: *const Sim, e: Entry, bill: *const payroll.Bill) !void {
    const data = s.catalog.?.data();
    const rates = &data.settings;
    if (!e.canBreak(data)) return;
    var buf: [148]u8 = undefined;
    if (e.broken) try b.text("Broken down. Guests cannot use this building.", rust);
    if (s.ops.repairing(e.id)) {
        const assigned = for (s.ops.orders.items) |*order| {
            if (order.work.task == .repair and order.work.lot == e.id) break order.worker != null;
        } else false;
        if (bill.filled.get(.maintenance) == 0) try b.text("A repair is waiting. Hire a mechanic at the workshop.", rust) else try b.text(try print(&buf, "{s}    •    Parts ${d}", .{ if (assigned) @as(Text, "Mechanic assigned") else "On the repair list", rates.fix_cost }), teal);
        return;
    }
    if (!e.broken and e.wear == 0) return;
    const mechanics = bill.filled.get(.maintenance) > 0;
    const busy = !e.broken and (s.visits.activeAt(e.id) or s.ops.held(e.id));
    const money_for_contractor = s.economy.?.cash >= rates.contractor_cost;
    if (!e.broken) {
        try b.text(try print(&buf, "Wear since last repair    {d}%", .{e.wear}), if (e.wear >= 80) ochre else dim);
        if (busy) return b.text("Wait until this building is free to request service.", dim);
        if (!mechanics) return b.text("A staffed Maintenance Workshop can service this building.", dim);
    }
    if (mechanics) try control(b, try print(&buf, "Request a mechanic   ${d}", .{rates.fix_cost}), .{ .park_control = .{ .repair = e.id } }, true);
    if (e.broken) try control(b, try print(&buf, "Call a contractor   ${d}", .{rates.contractor_cost}), .{ .park_control = .{ .contract = e.id } }, money_for_contractor);
    if (e.broken and !money_for_contractor) try b.text("There isn't enough cash for the shaded repair.", rust);
}

fn control(b: *Body, label: Text, a: hud.Action, enabled: bool) !void {
    if (b.visible(b.y, 30)) {
        const c = b.c.?;
        const width = b.w;
        if (enabled) try c.button(b.x, b.y, width, 30, label, a, false) else {
            try c.box(b.x, b.y, width, 30, 4, sand);
            try c.buttonLabel(b.x, b.y, width, 30, label, dim);
        }
    }
    b.y += 35;
}

fn chart(b: *Body, s: *const Sim, e: Entry, v: *const books.Venue) !void {
    if (!b.visible(b.y, 102)) return;
    const c = b.c.?;
    const changed = s.economy.?.prices.changed(s.catalog.?.data(), e.kind);
    var count: usize = 0;
    var high: u64 = 1;
    for (v.days) |maybe| {
        const row = maybe orelse break;
        count += 1;
        high = @max(high, row.total.income, row.cost);
    }
    try c.box(b.x, b.y, b.w, 102, 4, 0xe3d6b6);
    if (count == 0) {
        try c.centered(b.x, b.y + 43, b.w, "Income and costs appear at the end of the day.", 10, dim);
        return;
    }
    const span = (b.w - 16) / 7;
    const base = b.y + 67;
    const m = c.ui.mouse;
    const rel = m[0] - c.inset - b.x - 8;
    const selected = if (m[1] >= b.y and m[1] < b.y + 102 and rel >= 0 and rel < span * f(count)) count - 1 - @as(usize, @intFromFloat(@floor(rel / span))) else 0;
    for (0..count) |i| {
        const row = v.days[i].?;
        const x = b.x + 8 + f(count - 1 - i) * span;
        if (i == selected) try c.rect(x, b.y + 5, span, 63, 0xcabb99);
        const cost = 54 * f(row.cost) / f(high);
        const value = 54 * f(row.total.income) / f(high);
        try c.rect(x + 4, base - @max(2, value), span - 8, @max(2, value), if (row.profit() >= 0) 0x357565 else 0xb26149);
        try c.rect(x + 3, base - cost, span - 6, 2, 0xfffbef);
        if (changed == s.economy.?.day - 1 - i) try c.rect(x + 1, b.y + 4, 3, 66, 0xc88b28);
    }
    const row = v.days[selected].?;
    var buf: [175]u8 = undefined;
    try c.centered(b.x, b.y + 77, b.w, try print(&buf, "Day {d}   •   Income ${d}   •   Cost ${d}   •   Sold {d}", .{ s.economy.?.day - 1 - selected, row.total.income, row.cost, row.total.customers }), 9, ink);
}

// BooksChart labels completed days from oldest to newest. A wheel step
// must leave the entire chart visible even above the expanded minimap.
fn booksChart(b: *Body, s: *const Sim, e: Entry, v: *const books.Venue, count: usize) !void {
    const height = @min(74, @max(58, b.hi - b.lo - 26));
    defer b.y += 78;
    if (!b.visible(b.y, height)) return;
    const c = b.c.?;
    const bars = height - 19;
    try c.shade(b.x, b.y + 2, b.w, bars + 4, 0, kit.text, 0.05);
    if (count == 0) return c.text(b.x + 6, b.y + bars / 2, "Its days appear here after the first.", Canvas.em(11), kit.text);
    const changed = s.economy.?.prices.changed(s.catalog.?.data(), e.kind);
    var high: u64 = 1;
    for (v.days[0..count]) |row| high = @max(high, row.?.total.income, row.?.cost);
    const slot = b.w / f(v.days.len);
    const bar = @min(30, slot * 0.62);
    var buf: [250]u8 = undefined;
    for (0..count) |i| {
        const row = v.days[i].?;
        const x = b.x + f(count - 1 - i) * slot;
        const day = s.economy.?.day - 1 - i;
        const hover = c.area(x, b.y, slot, height, .block);
        const amount = @max(2, bars * f(row.total.income) / f(high));
        const base = b.y + 4 + bars;
        const left = x + (slot - bar) / 2;
        const color: u32 = if (row.profit() >= 0) (if (hover) @as(u32, 0x629988) else kit.jade) else (if (hover) @as(u32, 0xc5715b) else kit.madder);
        try c.rect(left, base - amount, bar, amount, color);
        try c.rect(left - 3, base - bars * f(row.cost) / f(high) - 1, bar + 6, 2, 0xfffbef);
        if (changed == day) try c.rect(x + 1, b.y + 2, 2, bars + 4, 0xc88b28);
        try c.centered(x, base + 4, slot, try print(&buf, "{d}", .{day}), Canvas.em(11), kit.text);
        if (hover) {
            var cash: [3][28]u8 = undefined;
            dev.hint(c, try print(&buf, "Day {d}   Sold {d}   Turned away {d}{s}\nIncome {s}   Cost {s}   Profit {s}", .{
                day,                                               row.total.customers,                       row.total.refused,                   if (changed == day) @as(Text, "   Price changed") else "",
                hud.dollars(&cash[0], @intCast(row.total.income)), hud.dollars(&cash[1], @intCast(row.cost)), hud.dollars(&cash[2], row.profit()),
            }));
        }
    }
}

fn prices(b: *Body, s: *Sim, e: Entry, v: *const books.Venue, expanded: bool) !void {
    const data = s.catalog.?.data();
    var buf: [256]u8 = undefined;
    var count: usize = 0;
    for (s.buildings.rows.items) |*lot| if (lot.kind == e.kind) {
        count += 1;
    };
    try fees.prices(b, s, e.kind, count, e.id);
    const today = v.today();
    if (live(b)) {
        const c = b.c.?;
        if (e.definition(data).items.len > 0) {
            if (b.visible(b.y, 19)) try dev.info(c, b.x + b.w - 13, b.y, try print(&buf, "Each guest likes some items more than others: children the plush toys, seniors the postcards and field guides. Below fair price an item tempts more, above it less, and a guest short of money buys less. Prices apply to every {s}.", .{e.definition(data).name}));
            b.w -= 18;
            try dev.bodyText(b, "Guests look around. Many buy something, some more than one thing, and some buy nothing. Excited guests buy more often.", kit.tiny, 19, kit.dim);
            b.w += 18;
            b.y += 3;
        }
        var days: usize = 0;
        for (v.days) |day| {
            if (day == null) break;
            days += 1;
        }
        if (b.visible(b.y, 22)) {
            const hot = c.area(b.x, b.y, b.w - 20, 22, .{ .park_control = .{ .books = e.id } });
            const text: Text = if (days == 0) "Its days" else try print(&buf, "Last {d} {s}", .{ days, if (days == 1) @as(Text, "day") else "days" });
            try c.text(b.x, kit.capTop(b.y, 12), text, kit.tiny, kit.head);
            if (hot) dev.hint(c, if (expanded) "Hide all-time sales." else "Click to see all-time sales and changes in price.");
            try dev.info(c, b.x + b.w - 13, b.y, "Bars are a day's income: green made money, red lost it. The white tick is the day's running cost. A yellow line marks the day the price changed.");
        }
        b.y += 22;
        try booksChart(b, s, e, v, days);
        if (!expanded) return;
    } else {
        if (e.definition(data).items.len != 0) {
            try b.paragraph(0, b.w, try print(&buf, "Browsed without buying    {d}    •    Put off by prices    {d}", .{ today.looked, today.refused }), 9, 18, dim);
        } else if (today.refused > 0) try b.paragraph(0, b.w, try print(&buf, "{d} turned away by the price today.", .{today.refused}), 10, 20, ochre);
        if (count > 1) try b.paragraph(0, b.w, try print(&buf, "Prices apply to all {d} buildings of this type.", .{count}), 9, 18, dim);
        b.y += 4;
        try b.text("Last seven days", teal);
        try chart(b, s, e, v);
        b.y += 108;
        if (b.visible(b.y, 30)) try b.c.?.button(b.x, b.y, b.w, 30, if (expanded) "Hide full sales figures" else "Show full sales figures", .{ .park_control = .{ .books = e.id } }, expanded);
        b.y += 34;
        if (!expanded) return;
    }
    const all = v.all();
    try b.paragraph(0, b.w, "A white mark shows daily cost. Green means profit, red means loss. Gold marks the last price change.", 9, 18, dim);
    try b.text(try print(&buf, "All time    {d} customers    •    {d} refused    •    ${d} taken", .{ all.customers, all.refused, all.income }), ink);
    for (e.definition(data).items, 0..) |item, i| {
        var label: [144]u8 = undefined;
        const title = try @import("finance.zig").itemName(&label, data, s.visits.market.mascot, item);
        try b.paragraph(0, b.w, try print(&buf, "{s}    {d} sold", .{ title, s.visits.books.sold(e.id, @intCast(i), false) }), 10, 20, ink);
    }
    if (s.economy.?.prices.changed(data, e.kind)) |day| try b.text(try print(&buf, "Last price change on day {d}", .{day}), dim);
    try b.paragraph(0, b.w, "Most guests turn away above about 130% of fair price. Tourists and happy guests often spend more.", 9, 18, dim);
}

fn removal(b: *Body, s: *const Sim, e: Entry, footer: ?*Body) !void {
    const data = s.catalog.?.data();
    const def = e.definition(data);
    const reserve = s.isReserve();
    if (reserve and def.diet != .carnivore) {
        if (s.isSurvival() and (def.kind == .hut or def.kind == .lookout)) try b.text("Use the camp controls to remove this building.", dim);
        return;
    }
    const moving = construction.restriction(s, e, false);
    const removing = construction.restriction(s, e, true);
    if (moving != null and removing != null) return b.text("This building is in use. Wait until it is free to move or remove it.", dim);
    if (moving == .owner) try b.text("Step outside before moving this building.", dim);
    if (removing == .eggs) try b.text("Wait for the eggs to hatch before removing the hatchery.", dim);
    if (removing == .bookings) try b.text("Wait for guests to check out before removing the hotel.", dim);
    const entrance = def.kind == .entrance;
    const required = def.kind == .hq and s.buildings.count(data, .entrance, std.math.maxInt(u64)) != 0;
    const cost = if (reserve) 0 else money.moveCost(data, e.kind);
    const affordable = cost == 0 or s.economy.?.cash >= cost;
    const can_move = moving == null and affordable;
    const remove = !entrance and !required and removing == null;
    var buf: [100]u8 = undefined;
    if (!affordable) try b.text(try print(&buf, "Moving this building costs ${d}. There isn't enough cash.", .{cost}), rust);
    if (required) try b.text("An entrance requires Headquarters.", dim);
    if (live(b)) {
        const target = footer orelse b;
        defer target.y += 30;
        if (!target.visible(target.y, 30)) return;
        const c = target.c.?;
        const verb: Text = if (entrance) "Move entrance" else "Move";
        const moveLabel = if (reserve) verb else try print(&buf, "{s}  ${d}", .{ verb, cost });
        const bw = @min(target.w, Canvas.labelWidth(moveLabel, kit.body) + 18);
        const slot = clay.Rect{ .x = target.x, .y = target.y, .w = bw, .h = 30 };
        if (can_move) try c.control(slot, moveLabel, .move, false) else try dev.disabled(c, slot.x, slot.y, slot.w, moveLabel, if (moving != null) "Step outside before moving this building." else "Not enough money to move this building.");
        return;
    }
    if (b.visible(b.y, 30)) {
        const half = if (!remove or !can_move) b.w else (b.w - 6) / 2;
        const c = b.c.?;
        const text: Text = if (reserve) "Move" else try print(&buf, "{s}   ${d}", .{ if (entrance) @as(Text, "Move entrance") else "Move", cost });
        if (can_move) try c.button(b.x, b.y, half, 30, text, .move, false);
        if (remove) {
            const refund = money.refund(data, &s.buildings, e.id);
            const label: Text = if (reserve or refund == 0) "Demolish..." else try print(&buf, "Demolish   +${d}...", .{refund});
            try c.button(if (can_move) b.x + half + 6 else b.x, b.y, half, 30, label, .remove, false);
        }
    }
    b.y += 34;
}

fn content(b: *Body, s: *Sim, e: Entry, v: *const books.Venue, bill: *const payroll.Bill, expanded: bool, footer: ?*Body) !void {
    const data = s.catalog.?.data();
    const def = e.definition(data);
    if (!live(b) and @import("../../game/buildings/venue_design.zig").themed(def.id)) {
        var menu: [96]u8 = undefined;
        try b.paragraph(0, b.w, try print(&menu, "{s}   •   {s}", .{ e.food_theme.menu(), e.food_theme.special() }), 11, 21, e.food_theme.accent());
    }
    const priced = def.price != 0 or def.meal_price != 0 or def.items.len != 0;
    const desc = if (std.mem.find(u8, def.desc, ". ")) |at| def.desc[0 .. at + 1] else def.desc;
    if (live(b)) {
        const more = desc.len != def.desc.len;
        if (more and b.visible(b.y, 22)) try dev.info(b.c.?, b.x + b.w - 13, b.y, def.desc);
        var rest: Text = desc;
        const wrap_w = b.w - @as(f32, if (more) 18 else 0);
        while (rest.len > 0) {
            const part = dev.wrap(b.c.?, &rest, wrap_w, kit.small);
            if (b.visible(b.y, 20)) try dev.line(b.c.?, b.x, kit.capTop(b.y, 13), wrap_w, part, kit.small, kit.dim);
            b.y += if (rest.len > 0) @as(f32, 23) else 24;
        }
    } else {
        try b.paragraph(0, b.w, desc, 10, 20, dim);
        b.y += 6;
    }
    if (e.ready > s.time.tick) {
        var buf: [90]u8 = undefined;
        try b.text(try print(&buf, "Under construction    •    {d}s remaining", .{(e.ready - s.time.tick + HZ - 1) / HZ}), teal);
        try removal(b, s, e, footer);
        return;
    }
    if (!s.isReserve()) {
        try stats(b, s, e, v, bill, priced);
        try repair(b, s, e, bill);
        if (priced) try prices(b, s, e, v, expanded);
    }
    try details.show(b, s, e, v, bill);
    if (!live(b)) b.y += 4;
    try removal(b, s, e, footer);
}

pub fn draw(c: Canvas, s: *Sim) !void {
    const id = c.ui.inspected orelse return fences.draw(c, s);
    const e = s.buildings.get(id) orelse {
        c.ui.panel = .none;
        return;
    };
    const width = @min(360, c.width - 32);
    const x = c.width - width - 10;
    const empty = books.Venue{ .id = id };
    const v = s.visits.receipts(id) orelse &empty;
    const bill = if (s.isReserve()) payroll.Bill{} else money.projected(s);
    const expanded = c.ui.park_control.books == id;
    if (c.window == null) return liveBuilding(c, s, e, v, &bill, expanded);
    var measure = Body{ .w = width - 32 };
    try content(&measure, s, e, v, &bill, expanded, null);
    const h = @min(@import("../hud/overlay.zig").inspectorHeight(c), measure.y + 54);
    var buf: [160]u8 = undefined;
    const title = try e.displayName(s.catalog.?.data(), &buf);
    try @import("guests.zig").frame(c, x, 64, width, h, title);
    var body = try Body.scroll(c, x + 8, 108, width - 16, h - 52, measure.y);
    try content(&body, s, e, v, &bill, expanded, null);
}

const fences = @import("inspection_fence.zig");
pub const FenceAction = fences.Action;
pub const pickFence = fences.pick;
pub const fenceClick = fences.click;

pub fn live(b: *const Body) bool {
    return b.c != null and b.c.?.window == null;
}

pub fn inspectorFrame(c: Canvas, x: f32, width: f32, h: f32, title: Text) !void {
    try c.plate(x, 64, width, h);
    var head: [2]clay.Rect = undefined;
    clay.row(.{ .x = x + 8, .y = 72, .w = width - 16, .h = 30 }, 4, &.{ 0, 34 }, &head);
    const font = @import("../font.zig");
    const size: f32 = if (c.window != null) 15 else 18.0 * 34.0 / 48.0;
    const ty: f32 = if (c.window != null) head[0].y + (head[0].h - size) / 2 else 93.0 - size;
    try c.titleLine(head[0].x, ty, head[0].w, title, size, kit.head);
    try c.control(head[1], "", .close, false);
    const hot = c.ui.hits[c.ui.used - 1].rect.contains(c.ui.mouse[0], c.ui.mouse[1]);
    const pressed = hot and c.ui.pressed != null and c.ui.pressed.? == .close;
    const glyph = clay.anchor(head[1], 18, 18, .center, .center);
    try font.symbol(c.mesh, c.width, c.height, c.inset + glyph.x, glyph.y, glyph.w, "ui_close", if (pressed) kit.paper else if (hot) kit.head else kit.text);
    if (hot) dev.hint(c, "Close (Esc)");
}

/// 0.3.1's MeterBar (meter_bar.gd): 25 px tall with em(13) label and figure
/// centered above a 5 px LIMESTONE track.
pub fn meter(c: Canvas, x: f32, y: f32, width: f32, label: Text, shown: Text, share: f64) !void {
    const value: f32 = @floatCast(std.math.clamp(share, 0, 1));
    try c.rect(x, y + 20, width, 5, kit.track);
    if (value > 0) try c.rect(x, y + 20, width * value, 5, kit.needColor(value));
    const fw = c.bodyWidth(shown, kit.small);
    const ty = y + 15 - kit.small;
    try dev.line(c, x + 6, ty, @max(0, width - fw - 14), label, kit.small, kit.text);
    try c.text(x + width - 6 - fw, ty, shown, kit.small, kit.text);
}

fn buildingLayout(w: f32, h: f32, inset: f32, mapTop: ?f32) clay.Rect {
    const width = @min(336, @max(180, w - 20 - inset));
    var max_scroll: f32 = @max(110, h - 200);
    if (mapTop) |top| max_scroll = @min(max_scroll, @max(110, top - 64 - 58));
    return .{
        .x = w - width - 10 - inset,
        .y = 64,
        .w = width,
        .h = 50 + max_scroll,
    };
}

test "top-right building inspector matches 0.3.1 336-wide placement above the minimap" {
    const t = std.testing;
    const wide = buildingLayout(1600, 900, 0, 616);
    try t.expectEqual(@as(f32, 1254), wide.x);
    try t.expectEqual(@as(f32, 336), wide.w);
    try t.expectEqual(@as(f32, 544), wide.h);
    const tall = buildingLayout(1600, 1080, 0, 796);
    try t.expectEqual(@as(f32, 1254), tall.x);
    try t.expectEqual(@as(f32, 724), tall.h);
    const short = buildingLayout(960, 600, 0, 316);
    try t.expectEqual(@as(f32, 614), short.x);
    try t.expectEqual(@as(f32, 244), short.h);
    const hidden = buildingLayout(1280, 720, 0, null);
    try t.expectEqual(@as(f32, 934), hidden.x);
    try t.expectEqual(@as(f32, 570), hidden.h);
}

fn liveBuilding(c: Canvas, s: *Sim, e: Entry, v: *const books.Venue, bill: *const payroll.Bill, expanded: bool) !void {
    const overlay = @import("../hud/overlay.zig");
    const map = overlay.bounds(c, false);
    const layout = buildingLayout(c.width, c.height, c.inset, if (c.ui.settings.minimap) map.top else null);
    const width = layout.w;
    const x = layout.x;
    const maxHeight = layout.h;
    var contents = Body{ .c = c, .w = width - 16 };
    try content(&contents, s, e, v, bill, expanded, null);
    if (contents.y + 50 > maxHeight) {
        contents.w -= 16;
        contents.y = 0;
        try content(&contents, s, e, v, bill, expanded, null);
    }
    const h = @min(maxHeight, contents.y + 50);
    var buf: [160]u8 = undefined;
    try inspectorFrame(c, x, width, h, try e.displayName(s.catalog.?.data(), &buf));
    var body = try Body.scroll(c, x + 8, 106, width - 16, h - 50, contents.y);
    try content(&body, s, e, v, bill, expanded, null);
}
