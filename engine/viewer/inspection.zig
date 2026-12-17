//! The top-right building inspector shares price controls with Park & Tickets.
//! Live readings never create sales records, reserve spaces or dispatch work.
const std = @import("std");
const print = std.fmt.bufPrint;
const hud = @import("hud.zig");
const Canvas = hud.Canvas;
const Body = @import("counsel.zig").Body;
const Sim = @import("../simulation.zig").Simulation;
const Entry = @import("../building_records.zig").Entry;
const books = @import("../visitor_books.zig");
const payroll = @import("../economy_payroll.zig");
const money = @import("../economy.zig");
const HZ = @import("../clock.zig").HZ;
const fees = @import("report_prices.zig");
const details = @import("inspection_detail.zig");
const tunnel = @import("../dome.zig");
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

fn chip(b: *Body, n: usize, of: usize, label: Text, value: Text, color: u32) !void {
    if (!b.visible(b.y, 44)) return;
    const c = b.c.?;
    const span = (b.w + 4) / f(of);
    const x = b.x + span * f(n);
    try c.box(x, b.y, span - 4, 44, 4, sand);
    try c.centered(x, b.y + 5, span - 4, label, 9, dim);
    try c.centered(x, b.y + 23, span - 4, value, 12, color);
}

fn stats(b: *Body, s: *const Sim, e: Entry, v: *const books.Venue, bill: *const payroll.Bill, priced: bool) !void {
    const data = s.catalog.?.data();
    const def = e.definition(data);
    const today = v.today();
    var buf: [100]u8 = undefined;
    var cash: [28]u8 = undefined;
    const daily = books.dailyCost(s, e, bill);
    if (priced) {
        const n: usize = if (v.days[0] != null) 4 else 3;
        const width = b.w / f(n) - 10;
        try chip(b, 0, n, "Sold today", try print(&buf, "{d}", .{today.customers}), ink);
        try chip(b, 1, n, "Taken today", hud.dollars(&cash, @intCast(today.income), width), ink);
        try chip(b, 2, n, "Cost a day", hud.dollars(&cash, @intCast(daily), width), ink);
        if (v.days[0]) |d| {
            const profit = d.profit();
            try chip(b, 3, n, "Yesterday", hud.dollars(&cash, profit, width), if (profit < 0) rust else teal);
        }
    } else if (payroll.Role.fromKind(def.kind)) |role| {
        try chip(b, 0, 2, "Upkeep a day", hud.dollars(&cash, books.upkeep(s, e), b.w / 2 - 10), ink);
        try chip(b, 1, 2, "Staff employed", try print(&buf, "{d} of {d}", .{ bill.filled.get(role), bill.capacity.get(role) }), ink);
    } else try chip(b, 0, 1, "Upkeep a day", hud.dollars(&cash, @intCast(daily), b.w - 12), ink);
    b.y += 50;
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
        const width = @min(246, b.w);
        if (enabled) try c.button(b.x, b.y, width, 30, label, a, false) else {
            try c.box(b.x, b.y, width, 30, 4, sand);
            try c.centered(b.x, b.y + 8, width, label, 10, dim);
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

fn prices(b: *Body, s: *Sim, e: Entry, v: *const books.Venue, expanded: bool) !void {
    const data = s.catalog.?.data();
    var buf: [256]u8 = undefined;
    var count: usize = 0;
    for (s.buildings.rows.items) |*lot| if (lot.kind == e.kind) {
        count += 1;
    };
    try fees.prices(b, s, e.kind, count, e.id);
    const today = v.today();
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
    const all = v.all();
    try b.paragraph(0, b.w, "A white mark shows daily cost. Green means profit, red means loss. Gold marks the last price change.", 9, 18, dim);
    try b.text(try print(&buf, "All time    {d} customers    •    {d} refused    •    ${d} taken", .{ all.customers, all.refused, all.income }), ink);
    for (e.definition(data).items, 0..) |item, i| try b.paragraph(0, b.w, try print(&buf, "{s}    {d} sold", .{ item.name, s.visits.books.sold(e.id, @intCast(i), false) }), 10, 20, ink);
    if (s.economy.?.prices.changed(data, e.kind)) |day| try b.text(try print(&buf, "Last price change on day {d}", .{day}), dim);
    try b.paragraph(0, b.w, "Most guests turn away above about 130% of fair price. Tourists and happy guests often spend more.", 9, 18, dim);
}

fn removal(b: *Body, s: *const Sim, e: Entry) !void {
    const data = s.catalog.?.data();
    const def = e.definition(data);
    const reserve = s.isReserve();
    if (reserve and def.diet != .carnivore) {
        if (s.isSurvival() and (def.kind == .hut or def.kind == .lookout)) try b.text("Use the camp controls to remove this building.", dim);
        return;
    }
    if (e.eggs[0] != null) return b.text("Wait for the eggs to hatch before moving or removing the hatchery.", dim);
    if (tunnel.ownerInside(s, e)) return b.text("Leave the building before moving or removing it.", dim);
    if (e.flight != null or s.ops.held(e.id) or tunnel.guestsInside(s, e)) return b.text("This building is in use. Wait until it is free to move or remove it.", dim);
    const entrance = def.kind == .entrance;
    const required = def.kind == .hq and s.buildings.count(data, .entrance, std.math.maxInt(u64)) != 0;
    const cost = if (reserve) 0 else money.moveCost(data, e.kind);
    const affordable = cost == 0 or s.economy.?.cash >= cost;
    var buf: [100]u8 = undefined;
    if (!affordable) try b.text(try print(&buf, "Moving this building costs ${d}. There isn't enough cash.", .{cost}), rust);
    if (required) try b.text("An entrance requires Headquarters.", dim);
    if (b.visible(b.y, 30)) {
        const half = if (entrance or required) b.w else (b.w - 6) / 2;
        const c = b.c.?;
        const text: Text = if (reserve) "Move" else try print(&buf, "{s}   ${d}", .{ if (entrance) @as(Text, "Move entrance") else "Move", cost });
        if (affordable) try c.button(b.x, b.y, half, 30, text, .move, false);
        if (!entrance and !required) {
            const refund = money.refund(data, &s.buildings, e.id);
            const label: Text = if (reserve or refund == 0) "Demolish..." else try print(&buf, "Demolish   +${d}...", .{refund});
            try c.button(if (affordable) b.x + half + 6 else b.x, b.y, half, 30, label, .remove, false);
        }
    }
    b.y += 34;
}

fn content(b: *Body, s: *Sim, e: Entry, v: *const books.Venue, bill: *const payroll.Bill, expanded: bool) !void {
    const data = s.catalog.?.data();
    const def = e.definition(data);
    if (@import("../venue_design.zig").themed(def.id)) {
        var menu: [96]u8 = undefined;
        try b.paragraph(0, b.w, try print(&menu, "{s}   •   {s}", .{ e.food_theme.menu(), e.food_theme.special() }), 11, 21, e.food_theme.accent());
    }
    const priced = def.price != 0 or def.meal_price != 0 or def.items.len != 0;
    const desc = if (std.mem.find(u8, def.desc, ". ")) |at| def.desc[0 .. at + 1] else def.desc;
    try b.paragraph(0, b.w, desc, 10, 20, dim);
    b.y += 6;
    if (e.ready > s.time.tick) {
        var buf: [90]u8 = undefined;
        try b.text(try print(&buf, "Under construction    •    {d}s remaining", .{(e.ready - s.time.tick + HZ - 1) / HZ}), teal);
        try removal(b, s, e);
        return;
    }
    if (!s.isReserve()) {
        try stats(b, s, e, v, bill, priced);
        try repair(b, s, e, bill);
        if (priced) try prices(b, s, e, v, expanded);
    }
    try details.show(b, s, e, v, bill);
    b.y += 4;
    try removal(b, s, e);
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
    var measure = Body{ .w = width - 32 };
    try content(&measure, s, e, v, &bill, expanded);
    const h = @min(@import("overlay.zig").inspectorHeight(c), measure.y + 54);
    const def = e.definition(s.catalog.?.data());
    var buf: [160]u8 = undefined;
    const title = if (@import("../venue_design.zig").themed(def.id)) try print(&buf, "{s} ({s})", .{ e.food_theme.name(), def.name }) else def.name;
    try @import("guests.zig").frame(c, x, 64, width, h, title);
    var body = try Body.scroll(c, x + 8, 108, width - 16, h - 52, measure.y);
    try content(&body, s, e, v, &bill, expanded);
}

const fences = @import("inspection_fence.zig");
pub const FenceAction = fences.Action;
pub const pickFence = fences.pick;
pub const fenceClick = fences.click;
