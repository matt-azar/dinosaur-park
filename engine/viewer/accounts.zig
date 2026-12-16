//! Read the live books. Only the period, chart selection and price cursor
//! persist in the viewer. Nothing here posts or simulates a transaction.
const std = @import("std");
const print = std.fmt.bufPrint;
const hud = @import("hud.zig");
const font = @import("font.zig");
const finance = @import("finance.zig");
const book = @import("../finance.zig");
const economy = @import("../economy.zig");
const Bill = @import("../economy_payroll.zig").Bill;
const Simulation = @import("../simulation.zig").Simulation;
const Text = []const u8;
const Action = finance.Action;
const teal = 0x1e4a48;
const ink = 0x2b231d;
const sand = 0xd8c49a;
const gold = 0xc68a2e;
const rust = 0xa8432f;
const sheet = 0xfff7e1;

fn tab(c: hud.Canvas, x: f32, y: f32, w: f32, title: Text, action: Action, selected: Action) !void {
    try c.button(x, y, w, 32, title, .{ .account = action }, action == selected);
}

pub fn draw(c: anytype, report: finance.Report, world: ?*Simulation) !void {
    const x = @floor((c.width - 844) / 2) + 22;
    // Leave the FPS badge and transient notice above the tab buttons.
    const y = @max(110, @floor((c.height - 460) / 2));
    var buf: [32]u8 = undefined;
    try c.plate(x - 22, y, 844, 460);
    try c.title(x, y + 19, "Park finances", 20, teal);
    try c.centered(x + 178, y + 23, 189, try print(&buf, "Day {d}", .{report.day}), 13, ink);
    const page = report.view.tab;
    try tab(c, x + 380, y + 13, 104, "Overview", .overview, page);
    try tab(c, x + 492, y + 13, 98, "Ledger", .ledger, page);
    try tab(c, x + 598, y + 13, 98, "History", .history, page);
    try c.button(x + 724, y + 13, 76, 32, "Done", .close, false);
    try c.rect(x, y + 53, 800, 1, gold);
    const accounts = if (world) |w| &w.economy.? else null;
    const days: []const book.Day = if (accounts) |a| a.history.rows() else &.{};
    switch (page) {
        .overview => try overview(c, x, y, report, if (world) |w| economy.projected(w) else .{}, days.len > 0),
        .ledger => try ledger(c, x, y, report.view.period, accounts, days),
        .history => try history(c, x, y, report.view.pair, days),
        else => unreachable,
    }
}

fn card(c: hud.Canvas, x: f32, y: f32, label: Text, value: i64, primary: bool) !void {
    var buf: [28]u8 = undefined;
    const color: u32 = if (value < 0) rust else teal;
    try c.box(x, y, 191, 68, 7, if (primary) color else sheet);
    try c.text(x + 13, y + 11, label, 12, if (primary) sheet else ink);
    try c.centered(x + 7, y + 33, 177, hud.dollars(&buf, value, 170), 21, if (primary) sheet else color);
}

fn row(c: hud.Canvas, x: f32, y: f32, w: f32, name: Text, value: i64) !void {
    var buf: [28]u8 = undefined;
    const room = w - font.measure(name, 12, .sans) - 8;
    const amount = hud.dollars(&buf, value, room);
    const size = @min(12, 12 * room / font.measure(amount, 12, .sans));
    try c.text(x, y, name, 12, ink);
    try c.text(x + w - font.measure(amount, size, .sans), y, amount, size, if (value < 0) rust else teal);
}

fn overview(c: hud.Canvas, x: f32, y: f32, r: finance.Report, bill: Bill, has_previous: bool) !void {
    const interest = book.interest(r.debt);
    const closing = r.cash -| @as(i64, @intCast(bill.upkeep + bill.salaries + bill.transport)) -| interest +| @as(i64, @intCast(bill.rent));
    try card(c, x, y + 64, "Cash on hand", r.cash, true);
    try card(c, x + 203, y + 64, "Profit today", r.profit, false);
    try card(c, x + 406, y + 64, "Loan balance", r.debt, false);
    try card(c, x + 609, y + 64, "Cash after bills", closing, true);

    try c.title(x, y + 150, "Today so far", 16, teal);
    try row(c, x, y + 178, 376, "Income", r.income);
    try row(c, x, y + 202, 376, "Running costs", -r.expenses);
    if (has_previous) {
        try row(c, x, y + 226, 376, "Yesterday’s profit", r.last_profit);
    } else try c.text(x, y + 226, "First day on the books", 12, teal);
    try c.rect(x, y + 251, 376, 1, sand);
    try c.title(x, y + 263, "Expected at close", 16, teal);
    try row(c, x, y + 292, 376, "Upkeep", -@as(i64, @intCast(bill.upkeep)));
    try row(c, x, y + 316, 376, "Salaries", -@as(i64, @intCast(bill.salaries)));
    try row(c, x, y + 340, 376, "Staff transport", -@as(i64, @intCast(bill.transport)));
    try row(c, x, y + 364, 376, "Staff rent", @intCast(bill.rent));
    try row(c, x, y + 388, 376, "Loan interest  •  1% daily", -@as(i64, interest));
    try c.centered(x, y + 424, 376, if (closing < 0) "Shortfall before any further sales." else "Estimate assumes no further sales or changes.", 12, if (closing < 0) rust else ink);
    try c.rect(x + 400, y + 152, 1, 289, sand);
    try controls(c, x + 424, y, r);
}

fn rejection(reason: Text) Text {
    if (std.mem.eql(u8, reason, "NoDebt")) return "The loan is already paid off.";
    if (std.mem.eql(u8, reason, "CreditLimit")) return "The bank won’t lend above the limit.";
    if (std.mem.eql(u8, reason, "InsufficientFunds")) return "You need more cash to repay the loan.";
    if (std.mem.eql(u8, reason, "PriceLimit") or std.mem.eql(u8, reason, "InvalidPrice")) return "The price has reached its limit.";
    if (std.mem.eql(u8, reason, "AccountLimit")) return "The ledger has reached its limit.";
    return reason;
}

fn controls(c: hud.Canvas, x: f32, y: f32, r: finance.Report) !void {
    var amount: [28]u8 = undefined;
    var buf: [96]u8 = undefined;
    const q = r.quote;
    try c.title(x, y + 150, if (q.meal) "Meal prices" else "Prices", 16, teal);
    try c.button(x + 202, y + 142, 91, 30, "Previous", .previous, false);
    try c.button(x + 301, y + 142, 75, 30, "Next", .next, false);
    try c.box(x, y + 182, 376, 47, 6, teal);
    try c.centered(x + 5, y + 198, 230, q.name, 15, sheet);
    try c.rect(x + 240, y + 192, 1, 27, sand);
    const price = hud.dollars(&amount, q.price, 120);
    const current = if (q.share) |share|
        try print(&buf, "{d}%  •  {s}", .{ @as(u8, @intFromFloat(@round(share * 100))), price })
    else
        price;
    try c.centered(x + 245, y + 198, 126, current, 15, sheet);
    try c.button(x, y + 238, 182, 34, "−   Decrease", .{ .key = '-' }, false);
    try c.button(x + 194, y + 238, 182, 34, "+   Increase", .{ .key = '=' }, false);

    try c.rect(x, y + 289, 376, 1, sand);
    try c.title(x, y + 303, "Bank", 16, teal);
    try row(c, x, y + 331, 376, "Available credit", book.credit_limit -| r.debt);
    const loan = try print(&buf, "Borrow {s}", .{hud.dollars(&amount, finance.installment, 130)});
    try c.button(x, y + 357, 182, 36, loan, .{ .key = 'l' }, false);
    const repay = if (r.debt == 0) "Repay loan" else try print(&buf, "Repay {s}", .{hud.dollars(&amount, @min(r.debt, finance.installment), 130)});
    try c.button(x + 194, y + 357, 182, 36, repay, .{ .key = 'p' }, false);
    const message = switch (r.feedback) {
        .ready => if (q.share != null) "Percentage of the adult ticket price." else "Price changes take effect immediately.",
        .applied => if (r.last_action) |input| switch (input) {
            .borrow => "Loan added to your cash balance.",
            .repay => if (r.debt == 0) "Loan paid in full." else "Payment applied to your loan.",
            .increase, .decrease => if (q.share != null) "Ticket percentage updated." else "New price in effect.",
        } else "Change applied.",
        .rejected => |why| rejection(why),
    };
    try c.box(x, y + 412, 376, 36, 6, if (r.feedback == .rejected) 0xf5d9be else sheet);
    try c.centered(x, y + 424, 376, message, 12, if (r.feedback == .rejected) rust else teal);
}

fn empty(c: hud.Canvas, x: f32, y: f32, hint: Text) !void {
    try c.box(x, y + 114, 800, 327, 9, sheet);
    try c.picture(x + 348, y + 144, 104, "gate");
    try c.centered(x, y + 269, 800, "No completed days yet", 20, teal);
    try c.centered(x, y + 312, 800, hint, 14, ink);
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

fn ledger(c: hud.Canvas, x: f32, y: f32, period: Action, accounts: ?*const economy.Economy, days: []const book.Day) !void {
    try tab(c, x, y + 64, 102, "Today", .today, period);
    try tab(c, x + 110, y + 64, 117, "Yesterday", .yesterday, period);
    try tab(c, x + 235, y + 64, 105, "Lifetime", .lifetime, period);
    if (accounts == null or (period == .yesterday and days.len == 0))
        return empty(c, x, y, "Select Today for the latest transactions.");
    const totals = switch (period) {
        .today => &accounts.?.today,
        .yesterday => &days[days.len - 1].totals,
        .lifetime => &accounts.?.lifetime,
        else => unreachable,
    };
    try c.centered(x + 360, y + 74, 440, "Negative amounts show cash spent.", 12, ink);
    const Group = struct { name: Text, fields: []const book.Category };
    const groups = [_]Group{
        .{ .name = "Income", .fields = &.{ .tickets, .food, .souvenirs, .tours, .museum, .resort, .staff_rent } },
        .{ .name = "Running costs", .fields = &.{ .upkeep, .salaries, .staff_work, .staff_transport, .compensation, .marketing } },
        .{ .name = "Other activity", .fields = &.{ .construction, .incubation, .refunds, .sales, .interest, .borrowed, .repaid, .grants, .theft, .rewards } },
    };
    for (groups, 0..) |g, i| {
        const left = x + @as(f32, @floatFromInt(i)) * 270;
        try c.box(left, y + 111, 260, 255, 7, sheet);
        try c.title(left + 13, y + 126, g.name, 15, teal);
        var total: i64 = 0;
        // Follow the shipping ledger's single net Research line.
        const science = @as(i64, @intCast(totals.get(.fossil_sales))) - @as(i64, @intCast(totals.get(.research)));
        const show_science = i == 2 and science != 0;
        const spacing: f32 = if (show_science) 15 else if (g.fields.len > 7) 16 else 24;
        for (g.fields, 0..) |field, j| {
            const line = book.Line{ .category = field, .amount = totals.get(field) };
            total += line.delta();
            try row(c, left + 13, y + 158 + @as(f32, @floatFromInt(j)) * spacing, 234, categoryName(field), line.delta());
        }
        if (show_science) {
            total += science;
            try row(c, left + 13, y + 158 + @as(f32, @floatFromInt(g.fields.len)) * spacing, 234, categoryName(.research), science);
        }
        try c.rect(left + 13, y + 327, 234, 1, sand);
        try row(c, left + 13, y + 339, 234, "Total", total);
    }
    try card(c, x, y + 379, "Operating profit", totals.profit(), true);
    try card(c, x + 203, y + 379, "Change in cash", totals.net(), true);
    try c.centered(x + 408, y + 393, 392, "Profit is income less running costs.", 12, ink);
    try c.centered(x + 408, y + 420, 392, "Cash changes include all three columns.", 12, ink);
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

    fn formatValue(self: Metric, buf: *[28]u8, n: i64, room: f32) Text {
        return if (self == .guests) print(buf, "{d}", .{n}) catch unreachable else hud.dollars(buf, n, room);
    }
};

const span = 594;
const height = 78;
const Point = @Vector(2, f32);

fn step(days: []const book.Day) f32 {
    return span / @as(f32, @floatFromInt(@max(1, days.len - 1)));
}

fn offset(days: []const book.Day, i: usize) f32 {
    return if (days.len == 1) span / 2 else step(days) * @as(f32, @floatFromInt(i));
}

// Use the same horizontal cursor but separate plots. Two flat series (and
// even two identical days) remain visible without distorting either scale.
fn series(c: hud.Canvas, x: f32, y: f32, days: []const book.Day, metric: Metric, color: u32, selected: usize) !void {
    var low = metric.value(&days[0]);
    var high = low;
    for (days[1..]) |*d| {
        low = @min(low, metric.value(d));
        high = @max(high, metric.value(d));
    }
    var buf: [28]u8 = undefined;
    try c.centered(x - 178, y, 160, metric.name(), 12, ink);
    try c.centered(x - 178, y + 20, 160, metric.formatValue(&buf, metric.value(&days[selected]), 154), 18, color);
    try c.centered(x - 175, y + 48, 58, "High", 10, ink);
    try c.centered(x - 117, y + 48, 99, metric.formatValue(&buf, high, 117), 10, ink);
    try c.centered(x - 175, y + 65, 58, "Low", 10, ink);
    try c.centered(x - 117, y + 65, 99, metric.formatValue(&buf, low, 117), 10, ink);
    for ([_]f32{ 0, height / 2, height }) |dy| try c.rect(x, y + dy, span, 1, 0xe5d9ba);
    var prev: Point = undefined;
    for (days, 0..) |*day, i| {
        const ratio = if (high == low) 0.5 else @as(f64, @floatFromInt(@as(i128, high) - metric.value(day))) / @as(f64, @floatFromInt(@as(i128, high) - low));
        const p: Point = .{ x + offset(days, i), y + height * @as(f32, @floatCast(ratio)) };
        if (i != 0) {
            const dx = p[0] - prev[0];
            const dy = p[1] - prev[1];
            const weight = 1.4 / @sqrt(dx * dx + dy * dy);
            const n: Point = .{ -dy * weight, dx * weight };
            try c.quad(prev + n, p + n, p - n, prev - n, color);
        }
        if (i == selected) {
            try c.box(p[0] - 6, p[1] - 6, 12, 12, 6, sheet);
            try c.box(p[0] - 4, p[1] - 4, 8, 8, 4, color);
        } else if (days.len <= 18) try c.box(p[0] - 2, p[1] - 2, 4, 4, 2, color);
        prev = p;
    }
}

fn history(c: hud.Canvas, x: f32, y: f32, pair: Action, days: []const book.Day) !void {
    try tab(c, x, y + 64, 150, "Cash & profit", .cash_profit, pair);
    try tab(c, x + 158, y + 64, 172, "Guests & ticket", .attendance_fee, pair);
    try tab(c, x + 338, y + 64, 166, "Income & costs", .income_expenses, pair);
    if (days.len == 0) return empty(c, x, y, "The last 60 days will appear here as each day closes.");
    try c.centered(x + 512, y + 74, 288, if (days.len == 1) "First completed day" else "Point to a day to inspect it", 12, teal);
    const metrics: [2]Metric = switch (pair) {
        .cash_profit => .{ .cash, .profit },
        .attendance_fee => .{ .guests, .fee },
        .income_expenses => .{ .income, .costs },
        else => unreachable,
    };
    const left = x + 188;
    const mouse = c.ui.mouse;
    var selected = days.len - 1;
    if (mouse[0] >= left - 8 and mouse[0] <= left + span + 8 and mouse[1] >= y + 111 and mouse[1] <= y + 365) {
        selected = @intFromFloat(@round(std.math.clamp(mouse[0] - left, 0, span) / step(days)));
        selected = @min(selected, days.len - 1);
    }
    try c.box(x, y + 111, 800, 255, 7, sheet);
    try c.rect(left + offset(days, selected) - 1, y + 120, 2, 208, sand);
    try series(c, left, y + 129, days, metrics[0], teal, selected);
    try series(c, left, y + 236, days, metrics[1], rust, selected);
    try c.rect(x + 12, y + 221, 155, 1, sand);
    for (days[1..], 1..) |*day, i| {
        if (day.fee != days[i - 1].fee) try c.rect(left + offset(days, i) - 2, y + 324, 4, 11, gold);
    }
    try c.rect(x + 21, y + 340, 4, 13, gold);
    try c.text(x + 34, y + 341, "Ticket changed", 11, ink);
    var buf: [64]u8 = undefined;
    if (days.len > 1) {
        try c.centered(left, y + 341, 130, try print(&buf, "Day {d}", .{days[0].day}), 11, ink);
        try c.centered(left + span - 130, y + 341, 130, try print(&buf, "Day {d}", .{days[days.len - 1].day}), 11, ink);
    }
    const day = &days[selected];
    try c.box(x, y + 379, 800, 68, 7, teal);
    try c.centered(x + 9, y + 403, 180, try print(&buf, "Day {d}", .{day.day}), 18, sheet);
    try rowOnDark(c, x + 204, y + 379, "Loan balance", day.debt);
    try rowOnDark(c, x + 405, y + 379, if (pair == .attendance_fee) "Closing cash" else "Adult ticket", if (pair == .attendance_fee) day.cash else day.fee);
    try rowOnDark(c, x + 606, y + 379, if (pair == .cash_profit) "Income" else "Operating profit", if (pair == .cash_profit) day.totals.income() else day.totals.profit());
}

fn rowOnDark(c: hud.Canvas, x: f32, y: f32, label: Text, value: i64) !void {
    var buf: [28]u8 = undefined;
    try c.rect(x - 6, y + 12, 1, 44, 0x648e79);
    try c.centered(x, y + 12, 188, label, 11, sand);
    try c.centered(x, y + 34, 188, hud.dollars(&buf, value, 180), 17, sheet);
}

test "accounts chart handles empty, single-day, flat and full history at minimum size" {
    const t = std.testing;
    var mesh = @import("mesh.zig").Mesh.init(t.allocator);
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
            try history(c, 50, 110, pair, records.rows());
            for (mesh.vertices.items) |v| try t.expect(@abs(v.pos[0]) <= 1 and @abs(v.pos[1]) <= 1);
        }
    }
}
