//! Read the live books. Only the period, chart selection and price cursor
//! persist in the viewer. Nothing here posts or simulates a transaction.
const std = @import("std");
const clay = @import("../clay.zig");
const print = std.fmt.bufPrint;
const hud = @import("../hud/hud.zig");
const finance = @import("finance.zig");
const book = @import("../../game/economy/finance.zig");
const economy = @import("../../game/economy/economy.zig");
const Simulation = @import("../../game/simulation/simulation.zig").Simulation;
const Text = []const u8;
const Action = finance.Action;
const teal = 0x1e4a48;
const ink = 0x2b231d;

pub fn draw(c: Canvas, report: finance.Report, world: ?*Simulation) !void {
    const w = world orelse return;
    if (w.economy == null or w.catalog == null) return;
    return summary(c.besideDock(), w, report);
}

const fixed_budget = "Loans are unavailable in missions.";

fn rejection(reason: Text) Text {
    if (std.mem.eql(u8, reason, "NoDebt")) return "The loan is already paid off.";
    if (std.mem.eql(u8, reason, "CreditLimit")) return "The bank won’t lend above the limit.";
    if (std.mem.eql(u8, reason, "InsufficientFunds")) return "You need more cash to repay the loan.";
    if (std.mem.eql(u8, reason, "AccountLimit")) return "The ledger has reached its limit.";
    return reason;
}

fn categoryName(category: book.Category) Text {
    return switch (category) {
        .tickets => "Tickets",
        .food => "Food",
        .souvenirs => "Souvenirs",
        .tours => "Tours",
        .museum => "Museum",
        .resort => "Resort",
        .staff_rent => "Staff rent",
        .upkeep => "Upkeep",
        .salaries => "Salaries",
        .staff_work => "Staff work",
        .staff_transport => "Staff transport",
        .compensation => "Compensation",
        .marketing => "Marketing",
        .construction => "Construction",
        .incubation => "Incubation",
        .refunds => "Refunds",
        .sales => "Dino sales",
        .interest => "Interest",
        .borrowed => "Borrowed",
        .repaid => "Repaid",
        .grants => "Grants",
        .rewards => "Rewards",
        .theft => "Theft",
        .research => "Research",
        .fossil_sales => "Fossil sales",
    };
}

const Metric = enum {
    cash,
    profit,
    guests,
    fee,
    income,
    costs,

    fn name(self: Metric) Text {
        return switch (self) {
            .cash => "Closing cash",
            .profit => "Operating profit",
            .guests => "Peak guests",
            .fee => "Adult ticket",
            .income => "Income",
            .costs => "Running costs",
        };
    }

    fn value(self: Metric, day: *const book.Day) i64 {
        return switch (self) {
            .cash => day.cash,
            .profit => day.totals.profit(),
            .guests => day.peak,
            .fee => day.fee,
            .income => day.totals.income(),
            .costs => day.totals.expenses(),
        };
    }

    fn formatValue(self: Metric, buf: *[28]u8, n: i64) Text {
        return if (self == .guests) print(buf, "{d}", .{n}) catch unreachable else hud.dollars(buf, n);
    }
};

const Point = @Vector(2, f32);

test "accounts chart handles empty, single-day, flat and full history at minimum size" {
    const t = std.testing;
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    var ui = hud.Ui{};
    const c = hud.Canvas{ .mesh = &mesh, .ui = &ui, .width = 900, .height = 580 };
    var records = book.History{};
    for ([_]usize{ 0, 1, 2, book.history_days }) |count| {
        while (records.len < count) records.append(.{
            .day = records.len + 1,
            .cash = if (records.len % 2 == 0) std.math.minInt(i64) else std.math.maxInt(i64),
            .debt = 0,
            .peak = 0,
            .fee = if (records.len < 2) 300 else 305,
            .totals = .{},
        });
        for ([_]Action{ .cash_profit, .attendance_fee, .income_expenses }) |pair| {
            mesh.clear();
            ui.used = 0;
            ui.mouse = .{ 839, 355 };
            try chart(c.besideDock(), 208, 560, records.rows(), pair);
            for (mesh.vertices.items) |v| try t.expect(@abs(v.pos[0]) <= 1 and @abs(v.pos[1]) <= 1);
        }
    }
}

const dev = @import("development.zig");
const Canvas = hud.Canvas;
const dim = dev.dim;
const good = 0x1d5946;
const f = dev.f;
const line_a = 0x1f6e69;
const line_b = 0xa8681c;
const Venue = @import("../../game/visitors/visitor_books.zig").Venue;

const Posting = struct {
    category: book.Category,
    today: i64,
    yesterday: i64,
    lifetime: i64,

    fn greater(_: void, a: Posting, b: Posting) bool {
        const x = a.today + a.yesterday;
        const y = b.today + b.yesterday;
        return if (x == y) a.lifetime > b.lifetime else x > y;
    }
    fn amount(t: *const book.Totals, field: book.Category) i64 {
        const n = (book.Line{ .category = field, .amount = t.get(field) }).delta();
        return if (field == .research) n + @as(i64, @intCast(t.get(.fossil_sales))) else n;
    }
};

const Site = struct {
    venue: *const Venue,
    name: Text,
    fn less(_: void, a: Site, b: Site) bool {
        return a.venue.days[0].?.profit() < b.venue.days[0].?.profit();
    }
};

fn categoryColor(field: book.Category) u32 {
    return switch (field) {
        .tickets => 0x3f7f6d,
        .resort => 0x317572,
        .food => 0xc68a2e,
        .souvenirs => 0x6a6590,
        .tours => 0x5c9896,
        .museum => 0x8f6e4e,
        .staff_rent => 0xb9a77a,
        .upkeep => 0xa8432f,
        .salaries => 0xad6a26,
        .staff_work => 0x725582,
        .staff_transport => 0xb67a6e,
        .compensation => 0x684c37,
        .marketing => 0x4f6a86,
        else => 0x999999,
    };
}

const kit = @import("kit.zig");

fn right(c: Canvas, x: f32, y: f32, w: f32, text: Text, size: f32, color: u32) !void {
    try c.right(x - w, y, w, text, size, color);
}

fn signed(c: Canvas, x: f32, y: f32, w: f32, n: i64) !void {
    var buf: [28]u8 = undefined;
    var sign: [32]u8 = undefined;
    const amount = hud.dollars(&buf, n);
    const text = if (n > 0) try print(&sign, "+{s}", .{amount}) else if (n < 0) amount else "-";
    try right(c, x, y, w, text, kit.body, if (n > 0) kit.good else if (n < 0) kit.bad else kit.dim);
}

const cat_cols = [_]kit.Col{
    .{ .title = "", .width = 16 },
    .{ .title = "Category" },
    .{ .title = "Today", .width = 120, .alignment = .right },
    .{ .title = "Yesterday", .width = 120, .alignment = .right },
    .{ .title = "All time", .width = 120, .alignment = .right },
};

fn categoryRow(c: Canvas, y: f32, w: f32, idx: usize, field: ?book.Category, amounts: [3]i64) !void {
    var cols: [cat_cols.len]clay.Rect = undefined;
    kit.rowCells(24, w, &cat_cols, &cols);
    try kit.row(c, 24, y, w, 26, idx, false, null);
    if (field) |key| try c.box(cols[0].x + 3, y + 8, 10, 10, 5, categoryColor(key));
    const name: Text = if (field) |key| (if (key == .food) "Food & drink" else categoryName(key)) else "Total";
    const text_y = y + 18 - kit.body;
    try dev.line(c, cols[1].x, text_y, cols[1].w, name, kit.body, if (field == null) teal else kit.text);
    for (cols[2..], amounts) |col, n| try signed(c, col.x + col.w, text_y, col.w, n);
}

fn operatingBar(c: Canvas, y: f32, w: f32, totals: *const book.Totals, categories: []const book.Category, label: Text, sum: i64, largest: i64) !void {
    var buf: [28]u8 = undefined;
    const bar_x: f32 = 24 + 118;
    const bar_max = @max(10, w - 118 - 98);
    var x = bar_x;
    var hover: ?book.Category = null;
    if (largest > 0) for (categories) |field| {
        const value = totals.get(field);
        if (value == 0) continue;
        const part = bar_max * f(value) / f(largest);
        try c.rect(x, y, part, 22, categoryColor(field));
        if (c.area(x, y, part, 22, .block)) hover = field;
        x += part;
    };
    const text_y = y + 16 - kit.body;
    try dev.line(c, 24, text_y, 110, if (hover) |key| categoryName(key) else label, kit.body, kit.text);
    const amount = if (hover) |key| @as(i64, @intCast(totals.get(key))) else sum;
    try right(c, 24 + w, text_y, 90, hud.dollars(&buf, amount), kit.body, kit.dim);
}

fn operating(c: Canvas, b: *dev.Sheet, t: *const book.Totals) !void {
    var buf: [28]u8 = undefined;
    const profit = t.profit();
    if (b.take(18)) |y| _ = try kit.section(c, 24, y, b.w, "Yesterday's operating profit", true, teal);
    if (b.take(36)) |y| try c.text(24, y + 29 - Canvas.em(24), hud.dollars(&buf, profit), Canvas.em(24), if (profit < 0) kit.bad else kit.good);
    const most = @max(t.income(), t.expenses());
    if (b.take(26)) |y| try operatingBar(c, y, b.w, t, &.{ .tickets, .food, .souvenirs, .tours, .museum, .resort, .staff_rent }, "Income", t.income(), most);
    if (b.take(26)) |y| try operatingBar(c, y, b.w, t, &.{ .upkeep, .salaries, .staff_work, .staff_transport, .compensation, .marketing }, "Running costs", t.expenses(), most);
}

fn trend(c: Canvas, x: f32, y: f32, w: f32, days: []const book.Day, m: Metric, color: u32, selected: usize, second: bool) !void {
    var high: i64 = 0;
    var low: i64 = 0;
    for (days) |*day| {
        high = @max(high, m.value(day));
        low = @min(low, m.value(day));
    }
    if (high == low) high += 1;
    var buf: [28]u8 = undefined;
    const axis = if (second) x + w + 4 else x - 57;
    try c.centered(axis, y - 4, 53, m.formatValue(&buf, high), Canvas.em(11), color);
    try c.centered(axis, y + 66, 53, m.formatValue(&buf, low), Canvas.em(11), color);
    var prev: Point = undefined;
    for (days, 0..) |*day, i| {
        const t = if (days.len == 1) @as(f32, 0.5) else f(i) / f(days.len - 1);
        const v = f(@as(i128, high) - m.value(day)) / f(@as(i128, high) - low);
        const p = Point{ x + w * t, y + 70 * v };
        if (i > 0) {
            const d = p - prev;
            const n = Point{ -d[1], d[0] } * @as(Point, @splat(1.05 / @sqrt(@reduce(.Add, d * d))));
            try c.quad(prev + n, p + n, p - n, prev - n, color);
        }
        if (i == selected) try c.box(p[0] - 3, p[1] - 3, 6, 6, 3, color) else if (days.len <= 18) try c.box(p[0] - 1.5, p[1] - 1.5, 3, 3, 1.5, color);
        prev = p;
    }
}

fn chart(c: Canvas, y: f32, w: f32, days: []const book.Day, pair: Action) !void {
    const metrics: [2]Metric = switch (pair) {
        .cash_profit => .{ .profit, .cash },
        .income_expenses => .{ .income, .costs },
        .attendance_fee => .{ .guests, .fee },
    };
    var x: f32 = 30;
    for (metrics, [_]u32{ line_a, line_b }) |m, color| {
        const name = if (m == .cash) @as(Text, "Money at the day's end") else m.name();
        try c.rect(x, y + 5, 10, 10, color);
        try c.text(x + 14, y + 5, name, Canvas.em(12), ink);
        x += c.bodyWidth(name, Canvas.em(12)) + 31;
    }
    const top = y + 17;
    try c.shade(24, top, w, 118, 0, ink, 0.05);
    if (days.len == 0) return c.text(34, top + 54, "Figures appear when the first day ends.", Canvas.em(12), ink);
    const left: f32 = 84;
    const plot = w - 120;
    const mx = c.ui.mouse[0] - c.inset;
    const hover = mx >= 24 and mx <= 24 + w and c.ui.mouse[1] >= top and c.ui.mouse[1] <= top + 118;
    const selected: usize = if (hover) @intFromFloat(@round(std.math.clamp((mx - left) / plot, 0, 1) * f(days.len - 1))) else days.len - 1;
    for (0..3) |i| try c.shade(left, top + 12 + 35 * f(i), plot, 1, 0, ink, 0.15);
    const sx = left + plot * (if (days.len == 1) @as(f32, 0.5) else f(selected) / f(days.len - 1));
    try c.shade(sx, top + 12, 1, 70, 0, ink, 0.25);
    try trend(c, left, top + 12, plot, days, metrics[0], line_a, selected, false);
    try trend(c, left, top + 12, plot, days, metrics[1], line_b, selected, true);
    const d = &days[selected];
    var buf: [170]u8 = undefined;
    var a: [28]u8 = undefined;
    var b: [28]u8 = undefined;
    try c.centered(24, top + 98, w, try print(&buf, "Day {d}    {s} {s}    {s} {s}", .{ d.day, metrics[0].name(), metrics[0].formatValue(&a, metrics[0].value(d)), metrics[1].name(), metrics[1].formatValue(&b, metrics[1].value(d)) }), Canvas.em(12), ink);
}

fn siteTable(c: Canvas, b: *dev.Sheet, sites: []const Site) !void {
    if (b.take(26)) |y| _ = try kit.section(c, 24, y, b.w, "Buildings, yesterday", false, teal);
    if (sites.len == 0) {
        if (b.take(23)) |y| try dev.line(c, 24, kit.capTop(y, 13), b.w, "Figures appear after the first full day.", kit.small, kit.dim);
        return;
    }
    const end = 24 + b.w;
    if (b.take(22)) |y| {
        for ([_]Text{ "Income", "Cost", "Profit", "7-day income", "Sold", "Refused" }, [_]f32{ 349, 281, 213, 112, 66, 4 }) |label, dx| try right(c, end - dx, y + 4, 96, label, kit.small, kit.dim);
    }
    var buf: [42]u8 = undefined;
    var money: [28]u8 = undefined;
    for (sites, 0..) |site, i| {
        const y = b.take(27) orelse continue;
        const venue = site.venue;
        const d = venue.days[0].?;
        const hot = c.area(24, y, b.w, 26, .{ .counsel = .{ .show = .{ .kind = .building, .id = venue.id } } });
        try kit.row(c, 24, y, b.w, 26, i, hot, null);
        const text_y = y + 18 - kit.body;
        try dev.line(c, 32, text_y, b.w - 424, site.name, kit.body, if (hot) kit.good else teal);
        try signed(c, end - 349, text_y, 63, @intCast(d.total.income));
        try signed(c, end - 281, text_y, 62, -@as(i64, @intCast(d.cost)));
        try signed(c, end - 213, text_y, 62, d.profit());
        var sum: u64 = 0;
        var n: u64 = 0;
        for (venue.days) |maybe| {
            const value = maybe orelse break;
            sum += value.total.income;
            n += 1;
        }
        try right(c, end - 112, text_y, 95, hud.dollars(&money, @intCast((sum + n / 2) / n)), kit.body, kit.dim);
        try right(c, end - 66, text_y, 41, try print(&buf, "{d}", .{d.total.customers}), kit.body, kit.text);
        const refused = d.total.refused;
        try right(c, end - 4, text_y, 56, if (refused == 0) "-" else try print(&buf, "{d}", .{refused}), kit.body, if (refused > 2 and refused > d.total.customers / 3) kit.warn else kit.dim);
    }
}

/// The money left if the day ended now, with the bills behind it on hover.
fn closing(c: Canvas, b: *dev.Sheet, s: *Simulation, r: finance.Report) !void {
    const y = b.take(26) orelse return;
    const bill = economy.projected(s);
    const interest = book.interest(r.debt);
    const left = r.cash -| @as(i64, @intCast(bill.upkeep + bill.salaries + bill.transport)) -| interest +| @as(i64, @intCast(bill.rent));
    var buf: [240]u8 = undefined;
    var money: [5][28]u8 = undefined;
    const text_y = y + 18 - kit.body;
    try dev.line(c, 24, text_y, b.w - 180, "Money after tonight's bills", kit.body, kit.text);
    try right(c, 18 + b.w, text_y, 170, hud.dollars(&money[0], left), kit.body, if (left < 0) kit.bad else kit.good);
    if (c.area(24, y, b.w, 26, .block)) dev.hint(c, try print(&buf, "Upkeep {s}\nSalaries {s}\nStaff transport {s}\nLoan interest {s}\nStaff rent received {s}", .{
        hud.dollars(&money[0], @intCast(bill.upkeep)), hud.dollars(&money[1], @intCast(bill.salaries)), hud.dollars(&money[2], @intCast(bill.transport)),
        hud.dollars(&money[3], interest),              hud.dollars(&money[4], @intCast(bill.rent)),
    }));
}

fn bankSection(c: Canvas, b: *dev.Sheet, s: *Simulation, r: finance.Report) !void {
    var buf: [144]u8 = undefined;
    var money: [28]u8 = undefined;
    const credit = s.scenario.id == .none;
    if (b.take(26)) |y| _ = try kit.section(c, 24, y, b.w, "Loans", false, teal);
    if (b.take(34)) |y| {
        var slots: [3]clay.Rect = undefined;
        clay.row(.{ .x = 24, .y = y, .w = b.w, .h = 30 }, 6, &.{ 0, 150, 150 }, &slots);
        try dev.line(c, slots[0].x, y + 20 - kit.body, slots[0].w, try print(&buf, "Loan balance   {s}", .{hud.dollars(&money, r.debt)}), kit.body, kit.text);
        if (credit) try c.control(slots[1], try print(&buf, "Borrow {s}", .{hud.dollars(&money, finance.installment)}), .{ .key = 'l' }, false);
        const repay = if (r.debt == 0) "Repay loan" else try print(&buf, "Repay {s}", .{hud.dollars(&money, @min(r.debt, finance.installment))});
        if (credit or r.debt > 0) try c.control(slots[2], repay, .{ .key = 'p' }, false);
    }
    if (b.take(22)) |y| {
        if (r.feedback == .rejected) try c.text(24, kit.capTop(y, 13), rejection(r.feedback.rejected), kit.small, kit.bad) else if (!credit) try c.text(24, kit.capTop(y, 13), fixed_budget, kit.small, kit.dim) else try c.text(24, kit.capTop(y, 13), try print(&buf, "Available credit {s}. The bank charges 1% interest daily.", .{hud.dollars(&money, book.credit_limit -| r.debt)}), kit.small, kit.dim);
    }
}

fn summary(c: Canvas, s: *Simulation, r: finance.Report) !void {
    const accounts = &s.economy.?;
    const days = accounts.history.rows();
    const today = &accounts.today;
    const zero = book.Totals{};
    const previous = if (days.len == 0) &zero else &days[days.len - 1].totals;
    const showProfit = previous.income() != 0 or previous.expenses() != 0;
    var fields: [std.enums.values(book.Category).len]Posting = undefined;
    var count: usize = 0;
    for (std.enums.values(book.Category)) |key| {
        if (key == .fossil_sales) continue;
        const t = Posting.amount(today, key);
        const p = Posting.amount(previous, key);
        const all = Posting.amount(&accounts.lifetime, key);
        if (t == 0 and p == 0 and all == 0) continue;
        fields[count] = .{ .category = key, .today = t, .yesterday = p, .lifetime = all };
        count += 1;
    }
    std.mem.sort(Posting, fields[0..count], {}, Posting.greater);
    var sites: std.ArrayList(Site) = .empty;
    defer sites.deinit(s.allocator);
    var sells = false;
    for (s.buildings.rows.items) |*e| {
        const def = e.definition(s.catalog.?.data());
        if (def.price == 0 and def.meal_price == 0 and def.items.len == 0) continue;
        sells = true;
        const v = s.visits.receipts(e.id) orelse continue;
        if (v.days[0] != null) try sites.append(s.allocator, .{ .name = def.name, .venue = v });
    }
    std.mem.sort(Site, sites.items, {}, Site.less);
    var total: f32 = 26 + 19 + 27 * f(count + 1) + 26 + 36 + 135 + 108;
    if (showProfit) total += 18 + 36 + 26 + 26;
    if (sells) total += if (sites.items.len == 0) @as(f32, 49) else 48 + 27 * f(sites.items.len);
    var b = try dev.Sheet.init(c, "Finances", 715, 106, total);
    if (showProfit) try operating(c, &b, previous);
    if (b.take(26)) |y| _ = try kit.section(c, 24, y, b.w, "By category", !showProfit, teal);
    if (b.take(19)) |y| _ = try kit.header(c, 24, y, b.w, &cat_cols);
    for (fields[0..count], 0..) |p, i| {
        if (b.take(27)) |y| try categoryRow(c, y, b.w, i, p.category, .{ p.today, p.yesterday, p.lifetime });
    }
    if (b.take(27)) |y| try categoryRow(c, y, b.w, count, null, .{ today.profit(), previous.profit(), accounts.lifetime.profit() });
    if (b.take(26)) |y| _ = try kit.section(c, 24, y, b.w, "By day", false, teal);
    if (b.take(36)) |y| {
        var slots: [3]clay.Rect = undefined;
        clay.row(.{ .x = 24, .y = y + 2, .w = b.w, .h = 30 }, 5, &.{ 0, 0, 0 }, &slots);
        for (slots, [_]Text{ "Profit and money", "Income and costs", "Guests and ticket" }, [_]Action{ .cash_profit, .income_expenses, .attendance_fee }) |slot, label, id|
            try c.control(slot, label, .{ .account = id }, r.pair == id);
    }
    if (b.take(135)) |y| try chart(c, y, b.w, days, r.pair);
    if (sells) try siteTable(c, &b, sites.items);
    try closing(c, &b, s, r);
    try bankSection(c, &b, s, r);
}

test "finance single-scroll view renders categories and loan controls inside frame" {
    const t = std.testing;
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    var ui = hud.Ui{};
    const c = (Canvas{ .ui = &ui, .mesh = &mesh, .width = 1600, .height = 900 }).besideDock();
    for ([_]f32{ 240, 2400 }) |size| {
        ui.used = 0;
        ui.scroll = 0;
        mesh.clear();
        const b = try dev.Sheet.init(c, "Finances", 715, 106, size);
        try t.expectEqual(715, b.w + 16 + @as(f32, if (size > b.bottom - b.top + 0.1) 12 else 0));
        try t.expect(b.bottom - 64 + 8 <= 490);
    }
}

test "research-story duplicate fossils reduce Research spending on the statement only" {
    const t = std.testing;
    var totals = book.Totals{};
    totals.record(.{ .category = .research, .amount = 12500 });
    totals.record(.{ .category = .fossil_sales, .amount = 3500 });
    try t.expectEqualStrings("Research", categoryName(.research));
    try t.expectEqual(-9000, Posting.amount(&totals, .research));
    try t.expectEqual(-9000, totals.net());
    try t.expectEqual(0, totals.profit());
    totals.record(.{ .category = .fossil_sales, .amount = 11000 });
    try t.expectEqual(2000, Posting.amount(&totals, .research));
    try t.expectEqual(2000, totals.net());
    try t.expectEqual(0, totals.profit());
}
