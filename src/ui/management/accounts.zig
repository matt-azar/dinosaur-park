//! Read the live books. Only the period, chart selection and price cursor
//! persist in the viewer. Nothing here posts or simulates a transaction.
const std = @import("std");
const clay = @import("../clay.zig");
const print = std.fmt.bufPrint;
const hud = @import("../hud/hud.zig");
const finance = @import("finance.zig");
const book = @import("../../game/economy/finance.zig");
const economy = @import("../../game/economy/economy.zig");
const Bill = @import("../../game/economy/economy_payroll.zig").Bill;
const Simulation = @import("../../game/simulation/simulation.zig").Simulation;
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
    if (c.window == null and world != null and world.?.economy != null and world.?.catalog != null) {
        const page = if (report.feedback != .ready and (report.last_action == .borrow or report.last_action == .repay or report.feedback == .rejected)) Action.ledger else report.view.tab;
        if (page == .overview) return summary(c.besideDock(), world.?, report);
        return details(c.besideDock(), world.?, report, page);
    }
    const window = clay.anchor(.{ .w = c.width, .h = c.height }, 844, 460, .center, .center);
    const x = window.x + 22;
    const y = @max(110, window.y);
    var buf: [32]u8 = undefined;
    try c.plate(window.x, y, window.w, window.h);
    var head: [6]clay.Rect = undefined;
    clay.row(.{ .x = x, .y = y + 13, .w = 800, .h = 32 }, 8, &.{ 180, 0, 104, 98, 98, 76 }, &head);
    try c.title(head[0].x, y + 19, "Park finances", 20, teal);
    try c.centered(head[1].x, y + 23, head[1].w, try print(&buf, "Day {d}", .{report.day}), 13, ink);
    const page = report.view.tab;
    for (head[2..5], [_]Text{ "Overview", "Ledger", "History" }, [_]Action{ .overview, .ledger, .history }) |slot, label, id| try c.control(slot, label, .{ .account = id }, page == id);
    try c.control(head[5], "Done", .close, false);
    try c.rect(x, y + 53, 800, 1, gold);
    const accounts = if (world) |w| &w.economy.? else null;
    const days: []const book.Day = if (accounts) |a| a.history.rows() else &.{};
    switch (page) {
        .overview => try overview(c, x, y, report, if (world) |w| economy.projected(w) else .{}, days.len > 0, world == null or world.?.scenario.canBorrow()),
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
    try c.centered(x + 7, y + 33, 177, hud.dollars(&buf, value), 21, if (primary) sheet else color);
}

fn row(c: hud.Canvas, x: f32, y: f32, w: f32, name: Text, value: i64) !void {
    var buf: [28]u8 = undefined;
    const amount = hud.dollars(&buf, value);
    const room = @min(w * 0.6, c.bodyWidth(amount, 12) + 1);
    try c.line(x, y, w - room - 8, name, 12, ink);
    try c.right(x + w - room, y, room, amount, 12, if (value < 0) rust else teal);
}

fn overview(c: hud.Canvas, x: f32, y: f32, r: finance.Report, bill: Bill, has_previous: bool, credit: bool) !void {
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
    try controls(c, x + 424, y, r, credit);
}

const fixed_budget = "Loans are unavailable in scored exercises.";

fn rejection(reason: Text) Text {
    if (std.mem.eql(u8, reason, "FixedExerciseBudget")) return fixed_budget;
    if (std.mem.eql(u8, reason, "NoDebt")) return "The loan is already paid off.";
    if (std.mem.eql(u8, reason, "CreditLimit")) return "The bank won’t lend above the limit.";
    if (std.mem.eql(u8, reason, "InsufficientFunds")) return "You need more cash to repay the loan.";
    if (std.mem.eql(u8, reason, "PriceLimit") or std.mem.eql(u8, reason, "InvalidPrice")) return "The price has reached its limit.";
    if (std.mem.eql(u8, reason, "AccountLimit")) return "The ledger has reached its limit.";
    return reason;
}

fn controls(c: hud.Canvas, x: f32, y: f32, r: finance.Report, credit: bool) !void {
    var amount: [28]u8 = undefined;
    var buf: [96]u8 = undefined;
    const q = r.quote;
    try c.title(x, y + 150, if (q.meal) "Meal prices" else "Prices", 16, teal);
    try c.button(x + 202, y + 142, 91, 30, "Previous", .previous, false);
    try c.button(x + 301, y + 142, 75, 30, "Next", .next, false);
    try c.box(x, y + 182, 376, 47, 6, teal);
    const price = hud.dollars(&amount, q.price);
    const current = if (q.share) |share|
        try print(&buf, "{d}%  •  {s}", .{ @as(u8, @intFromFloat(@round(share * 100))), price })
    else
        price;
    // Keep the exact price and ticket share visible, including custom fees.
    const divider = @min(240, 376 - 16 - c.bodyWidth(current, 15));
    try c.centered(x + 5, y + 198, divider - 10, q.name, 15, sheet);
    try c.rect(x + divider, y + 192, 1, 27, sand);
    try c.centered(x + divider + 5, y + 198, 366 - divider, current, 15, sheet);
    try c.button(x, y + 238, 182, 34, "−   Decrease", .{ .key = '-' }, false);
    try c.button(x + 194, y + 238, 182, 34, "+   Increase", .{ .key = '=' }, false);

    try c.rect(x, y + 289, 376, 1, sand);
    try c.title(x, y + 303, "Bank", 16, teal);
    if (credit) try row(c, x, y + 331, 376, "Available credit", book.credit_limit -| r.debt) else try c.text(x, y + 331, fixed_budget, 11, dim);
    const loan = try print(&buf, "Borrow {s}", .{hud.dollars(&amount, finance.installment)});
    if (credit) try c.button(x, y + 357, 182, 36, loan, .{ .key = 'l' }, false);
    const repay = if (r.debt == 0) "Repay loan" else try print(&buf, "Repay {s}", .{hud.dollars(&amount, @min(r.debt, finance.installment))});
    if (credit or r.debt > 0) try c.button(x + 194, y + 357, 182, 36, repay, .{ .key = 'p' }, false);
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

    fn formatValue(self: Metric, buf: *[28]u8, n: i64) Text {
        return if (self == .guests) print(buf, "{d}", .{n}) catch unreachable else hud.dollars(buf, n);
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
    try c.centered(x - 178, y + 20, 160, metric.formatValue(&buf, metric.value(&days[selected])), 18, color);
    try c.centered(x - 175, y + 48, 58, "High", 10, ink);
    try c.centered(x - 117, y + 48, 99, metric.formatValue(&buf, high), 10, ink);
    try c.centered(x - 175, y + 65, 58, "Low", 10, ink);
    try c.centered(x - 117, y + 65, 99, metric.formatValue(&buf, low), 10, ink);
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
    try c.centered(x, y + 34, 188, hud.dollars(&buf, value), 17, sheet);
}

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
            try history(c, 50, 110, pair, records.rows());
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

    fn greater(_: void, a: Posting, b: Posting) bool {
        return a.today + a.yesterday > b.today + b.yesterday;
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

fn right(c: Canvas, x: f32, y: f32, w: f32, text: Text, size: f32, color: u32) !void {
    try c.right(x - w, y, w, text, size, color);
}

fn signed(c: Canvas, x: f32, y: f32, w: f32, n: i64) !void {
    var buf: [28]u8 = undefined;
    var sign: [32]u8 = undefined;
    const amount = hud.dollars(&buf, n);
    const text = if (n > 0) try print(&sign, "+{s}", .{amount}) else if (n < 0) amount else "-";
    try right(c, x, y, w, text, 10, if (n > 0) good else if (n < 0) rust else dim);
}

fn categoryColumns(y: f32, w: f32) [3]clay.Rect {
    var cols: [3]clay.Rect = undefined;
    clay.row(.{ .x = 52, .y = y, .w = w - 36, .h = 28 }, 8, &.{ 0, 132, 132 }, &cols);
    return cols;
}

fn categoryRow(c: Canvas, y: f32, w: f32, idx: usize, field: ?book.Category, today: i64, yesterday: i64) !void {
    const cols = categoryColumns(y, w);
    const hot = c.area(24, y, w, 28, .{ .account = .ledger });
    if (hot or idx % 2 == 0 or field == null) try c.shade(24, y, w, 28, 4, teal, if (hot or field == null) 0.12 else 0.05);
    if (field) |key| try c.box(34, y + 9, 10, 10, 5, categoryColor(key));
    const name: Text = if (field) |key| (if (key == .food) "Food & drink" else categoryName(key)) else "Change in cash";
    try dev.line(c, cols[0].x, y + 8, cols[0].w, name, 10.5, if (hot or field == null) teal else ink);
    try signed(c, cols[1].x + cols[1].w, y + 8, cols[1].w, today);
    try signed(c, cols[2].x + cols[2].w, y + 8, cols[2].w, yesterday);
}

fn operatingBar(c: Canvas, y: f32, w: f32, totals: *const book.Totals, categories: []const book.Category, label: Text, sum: i64, largest: i64) !void {
    var buf: [28]u8 = undefined;
    var x: f32 = 142;
    var hover: ?book.Category = null;
    for (categories) |field| {
        const value = totals.get(field);
        if (value == 0) continue;
        const part = (w - 216) * f(value) / f(largest);
        try c.rect(x, y + 5, part, 16, categoryColor(field));
        if (c.area(x, y + 4, part, 18, .{ .account = .ledger })) hover = field;
        x += part;
    }
    try dev.line(c, 24, y + 8, 110, if (hover) |key| categoryName(key) else label, 10, ink);
    const amount = if (hover) |key| @as(i64, @intCast(totals.get(key))) else sum;
    try right(c, 24 + w, y + 8, 90, hud.dollars(&buf, amount), 10, dim);
}

fn operating(c: Canvas, b: *dev.Sheet, t: *const book.Totals) !void {
    var buf: [28]u8 = undefined;
    if (b.take(23)) |y| try c.text(24, y + 5, "Yesterday’s operating profit", 11, teal);
    if (b.take(34)) |y| try c.text(24, y + 6, hud.dollars(&buf, t.profit()), 16, if (t.profit() < 0) rust else good);
    const most = @max(t.income(), t.expenses());
    if (b.take(26)) |y| try operatingBar(c, y, b.w, t, &.{ .tickets, .food, .souvenirs, .tours, .museum, .resort, .staff_rent }, "Income", t.income(), most);
    if (b.take(26)) |y| try operatingBar(c, y, b.w, t, &.{ .upkeep, .salaries, .staff_work, .staff_transport, .compensation, .marketing }, "Running costs", t.expenses(), most);
    var text: Text = "Income minus running costs: building and research are left out. Upkeep and salaries are charged at the end of each day. Point at a bar for its parts.";
    const first = dev.wrap(c, &text, b.w, 9);
    if (b.take(24)) |y| try c.text(24, y + 6, first, 9, dim);
    if (b.take(26)) |y| try dev.line(c, 24, y + 6, b.w, text, 9, dim);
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
    try c.centered(axis, y - 4, 53, m.formatValue(&buf, high), 8, color);
    try c.centered(axis, y + 66, 53, m.formatValue(&buf, low), 8, color);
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
        else => unreachable,
    };
    var x: f32 = 30;
    for (metrics, [_]u32{ line_a, line_b }) |m, color| {
        const name = if (m == .cash) @as(Text, "Money at the day's end") else m.name();
        try c.rect(x, y + 5, 10, 10, color);
        try c.text(x + 14, y + 5, name, 9, ink);
        x += c.bodyWidth(name, 9) + 31;
    }
    const top = y + 17;
    try c.shade(24, top, w, 118, 0, ink, 0.05);
    if (days.len == 0) return c.text(34, top + 54, "Nothing yet: the first day's figures appear when it ends.", 9, ink);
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
    try c.centered(24, top + 98, w, try print(&buf, "Day {d}    {s} {s}    {s} {s}", .{ d.day, metrics[0].name(), metrics[0].formatValue(&a, metrics[0].value(d)), metrics[1].name(), metrics[1].formatValue(&b, metrics[1].value(d)) }), 9, ink);
}

fn siteTable(c: Canvas, b: *dev.Sheet, sites: []const Site) !void {
    b.y += 20;
    if (b.take(26)) |y| try c.text(24, y + 6, "Buildings, yesterday", 10, teal);
    if (sites.len == 0) {
        if (b.take(23)) |y| try dev.line(c, 24, y + 6, b.w, "Each building's income, cost and profit appear here after its first full day.", 10, dim);
        return;
    }
    const end = 24 + b.w;
    if (b.take(24)) |y| {
        for ([_]Text{ "Income", "Cost", "Profit", "7-day income", "Sold", "Refused" }, [_]f32{ 349, 281, 213, 112, 66, 4 }) |label, dx| try right(c, end - dx, y + 6, 96, label, 9, dim);
    }
    var buf: [42]u8 = undefined;
    var money: [28]u8 = undefined;
    for (sites, 0..) |site, i| {
        const y = b.take(30) orelse continue;
        const venue = site.venue;
        const d = venue.days[0].?;
        const hot = c.area(24, y, b.w, 29, .{ .counsel = .{ .show = .{ .kind = .building, .id = venue.id } } });
        if (hot or i % 2 == 0) try c.shade(24, y, b.w, 29, 4, ink, if (hot) 0.11 else 0.05);
        try dev.line(c, 32, y + 10, b.w - 424, site.name, 10, if (hot) good else teal);
        try signed(c, end - 349, y + 10, 63, @intCast(d.total.income));
        try signed(c, end - 281, y + 10, 62, -@as(i64, @intCast(d.cost)));
        try signed(c, end - 213, y + 10, 62, d.profit());
        var sum: u64 = 0;
        var n: u64 = 0;
        for (venue.days) |maybe| {
            const value = maybe orelse break;
            sum += value.total.income;
            n += 1;
        }
        try right(c, end - 112, y + 10, 95, hud.dollars(&money, @intCast((sum + n / 2) / n)), 10, dim);
        try right(c, end - 66, y + 10, 41, try print(&buf, "{d}", .{d.total.customers}), 10, ink);
        const refused = d.total.refused;
        try right(c, end - 4, y + 10, 56, if (refused == 0) "-" else try print(&buf, "{d}", .{refused}), 10, if (refused > 2 and refused > d.total.customers / 3) 0x986419 else dim);
    }
    var text: Text = "Worst first. Cost is upkeep plus the wages of those who work there. The map's Takings view shows where the money is made.";
    const first = dev.wrap(c, &text, b.w, 10);
    if (b.take(24)) |y| try c.text(24, y + 5, first, 10, dim);
    if (b.take(24)) |y| try dev.line(c, 24, y + 5, b.w, text, 10, dim);
}

fn tabs(c: Canvas, area: clay.Rect, labels: [3]Text, ids: [3]Action, selected: Action) !void {
    var slots: [3]clay.Rect = undefined;
    clay.row(area, 5, &.{ 0, 0, 0 }, &slots);
    for (slots, labels, ids) |slot, label, id| try c.control(slot, label, .{ .account = id }, selected == id);
}

// The bank and history remain one click away even in a new park with
// no sales, or when the next section is below the scroll boundary.
fn financeSheet(c: Canvas, page: Action, total: f32) !dev.Sheet {
    const result = try dev.Sheet.init(c, "Finances", 576, 108, total);
    var slots: [3]clay.Rect = undefined;
    clay.row(.{ .x = 164, .y = 72, .w = 378, .h = 30 }, 6, &.{ 0, 142, 0 }, &slots);
    for (slots, [_]Text{ "Summary", "Ledger & bank", "History" }, [_]Action{ .overview, .ledger, .history }) |slot, label, id| try c.control(slot, label, .{ .account = id }, page == id);
    return result;
}

fn balances(c: Canvas, b: *dev.Sheet, r: finance.Report) !void {
    const y = b.take(64) orelse return;
    var cells: [3]clay.Rect = undefined;
    clay.row(.{ .x = 24, .y = y + 3, .w = b.w, .h = 54 }, 6, &.{ 0, 0, 0 }, &cells);
    for (cells, [_]Text{ "Cash on hand", "Profit today", "Loan balance" }, [_]i64{ r.cash, r.profit, r.debt }, 0..) |slot, name, value, i| {
        const accent: u32 = if (value < 0) rust else teal;
        if (i == 0) try c.box(slot.x, slot.y, slot.w, slot.h, 5, accent) else try c.shade(slot.x, slot.y, slot.w, slot.h, 5, accent, 0.07);
        try c.centered(slot.x, slot.y + 7, slot.w, name, 10, if (i == 0) sheet else dim);
        var cash: [28]u8 = undefined;
        try c.centered(slot.x + 5, slot.y + 27, slot.w - 10, hud.dollars(&cash, value), 14, if (i == 0) sheet else accent);
    }
}

fn summary(c: Canvas, s: *const Simulation, r: finance.Report) !void {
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
        if (t == 0 and p == 0) continue;
        fields[count] = .{ .category = key, .today = t, .yesterday = p };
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
    const price = !std.mem.eql(u8, r.quote.name, "Adult ticket") or (r.feedback != .ready and (r.last_action == .increase or r.last_action == .decrease));
    var total: f32 = 64 + 26 + 29 * f(count + 1) + 10 + 24 + 135 + 20 + 26;
    if (showProfit) total += 159;
    if (price) total += 26;
    if (sells) total += if (sites.items.len == 0) @as(f32, 69) else 118 + 30 * f(sites.items.len);
    var b = try financeSheet(c, .overview, total);
    try balances(c, &b, r);
    if (price) {
        if (b.take(26)) |y| {
            _ = c.area(24, y, b.w, 26, .report);
            try row(c, 24, y + 6, b.w, r.quote.name, r.quote.price);
        }
    }
    if (showProfit) try operating(c, &b, previous);
    if (b.take(26)) |y| {
        const cols = categoryColumns(y, b.w);
        try c.text(cols[0].x, y + 8, "Category", 10.5, teal);
        try right(c, cols[1].x + cols[1].w, y + 8, cols[1].w, "Today", 10.5, teal);
        try right(c, cols[2].x + cols[2].w, y + 8, cols[2].w, "Yesterday", 10.5, teal);
    }
    for (fields[0..count], 0..) |p, i| {
        if (b.take(29)) |y| try categoryRow(c, y, b.w, i, p.category, p.today, p.yesterday);
    }
    if (b.take(29)) |y| try categoryRow(c, y, b.w, count, null, today.net(), previous.net());
    b.y += 10;
    if (b.take(24)) |y| {
        const hot = c.area(24, y, b.w, 24, .{ .account = .history });
        try c.text(24, y + 5, "Daily profit and cash balance", 11, teal);
        if (hot) try right(c, 24 + b.w, y + 5, 210, "Compare other figures", 9, teal);
    }
    if (b.take(135)) |y| {
        _ = c.area(24, y, b.w, 135, .{ .account = .history });
        try chart(c, y, b.w, days, .cash_profit);
    }
    b.y += 20;
    if (b.take(26)) |y| try dev.line(c, 24, y + 6, b.w, "The left scale is the day's operating profit, the right is money in hand. Point at a day for its figures.", 9, dim);
    if (sells) try siteTable(c, &b, sites.items);
}

fn detailCash(c: Canvas, b: *dev.Sheet, name: Text, amount: i64) !void {
    const y = b.take(24) orelse return;
    var buf: [28]u8 = undefined;
    try c.text(24, y + 6, name, 10, dim);
    try right(c, 24 + b.w, y + 6, 200, hud.dollars(&buf, amount), 10, if (amount < 0) rust else teal);
}

// The report itself stays a single scroll. Select a category for the bank,
// lifetime figures and upcoming bills, or the graph for the other series.
fn details(c: Canvas, s: *const Simulation, r: finance.Report, page: Action) !void {
    const accounts = &s.economy.?;
    const days = accounts.history.rows();
    const zero = book.Totals{};
    const totals = switch (r.view.period) {
        .today => &accounts.today,
        .yesterday => if (days.len == 0) &zero else &days[days.len - 1].totals,
        .lifetime => &accounts.lifetime,
        else => unreachable,
    };
    var count: usize = 0;
    for (std.enums.values(book.Category)) |field| {
        if (field != .fossil_sales and Posting.amount(totals, field) != 0) count += 1;
    }
    var b = try financeSheet(c, page, if (page == .history) 208 else 388 + 24 * f(count));
    if (page == .history) {
        try tabs(c, .{ .x = 24, .y = b.top + 3, .w = b.w, .h = 32 }, .{ "Cash & profit", "Guests & ticket", "Income & costs" }, .{ .cash_profit, .attendance_fee, .income_expenses }, r.view.pair);
        try chart(c, b.top + 42, b.w, days, r.view.pair);
        try c.text(24, b.top + 185, "Point at a day to see its figures.", 10, dim);
        return;
    }
    var buf: [144]u8 = undefined;
    var money: [28]u8 = undefined;
    const credit = s.scenario.canBorrow();
    if (b.take(24)) |y| try c.text(24, y + 6, "Bank", 11, teal);
    if (b.take(34)) |y| {
        var slots: [3]clay.Rect = undefined;
        clay.row(.{ .x = 24, .y = y, .w = b.w, .h = 31 }, 6, &.{ 0, 150, 150 }, &slots);
        try dev.line(c, slots[0].x, y + 10, slots[0].w, try print(&buf, "Loan balance   {s}", .{hud.dollars(&money, r.debt)}), 11, ink);
        if (credit) try c.control(slots[1], try print(&buf, "Borrow {s}", .{hud.dollars(&money, finance.installment)}), .{ .key = 'l' }, false);
        const repay = if (r.debt == 0) "Repay loan" else try print(&buf, "Repay {s}", .{hud.dollars(&money, @min(r.debt, finance.installment))});
        if (credit or r.debt > 0) try c.control(slots[2], repay, .{ .key = 'p' }, false);
    }
    if (b.take(26)) |y| {
        if (r.feedback == .rejected) try c.text(24, y + 5, rejection(r.feedback.rejected), 9, rust) else if (!credit) try c.text(24, y + 5, fixed_budget, 10, dim) else try c.text(24, y + 5, try print(&buf, "Available credit {s}. The bank charges 1% interest daily.", .{hud.dollars(&money, book.credit_limit -| r.debt)}), 9, dim);
    }
    const bill = economy.projected(s);
    const interest = book.interest(r.debt);
    const close = r.cash -| @as(i64, @intCast(bill.upkeep + bill.salaries + bill.transport)) -| interest +| @as(i64, @intCast(bill.rent));
    if (b.take(24)) |y| try c.text(24, y + 6, "Expected at close", 11, teal);
    try detailCash(c, &b, "Cash on hand", r.cash);
    try detailCash(c, &b, "Upkeep", -@as(i64, @intCast(bill.upkeep)));
    try detailCash(c, &b, "Salaries", -@as(i64, @intCast(bill.salaries)));
    try detailCash(c, &b, "Staff transport", -@as(i64, @intCast(bill.transport)));
    try detailCash(c, &b, "Staff rent", @intCast(bill.rent));
    try detailCash(c, &b, "Loan interest", -@as(i64, interest));
    try detailCash(c, &b, "Cash after bills", close);
    if (b.take(40)) |y| try tabs(c, .{ .x = 24, .y = y + 4, .w = b.w, .h = 32 }, .{ "Today", "Yesterday", "Lifetime" }, .{ .today, .yesterday, .lifetime }, r.view.period);
    for (std.enums.values(book.Category)) |field| {
        const n = Posting.amount(totals, field);
        if (field != .fossil_sales and n != 0) try detailCash(c, &b, categoryName(field), n);
    }
    try detailCash(c, &b, "Operating profit", totals.profit());
    try detailCash(c, &b, "Change in cash", totals.net());
    if (b.take(24)) |y| {
        const hot = c.area(24, y, b.w, 24, .report);
        try c.text(24, y + 6, "Manage prices in Park & Tickets", 9, if (hot) good else teal);
    }
}

test "finance navigation remains visible above both empty and scrolling accounts" {
    const t = std.testing;
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    var ui = hud.Ui{};
    ui.settings.labels = true;
    const c = (Canvas{ .ui = &ui, .mesh = &mesh, .width = 900, .height = 580 }).besideDock();
    for ([_]f32{ 240, 2400 }) |size| {
        ui.used = 0;
        ui.scroll = 90;
        mesh.clear();
        const page = try financeSheet(c, .overview, size);
        const actions = [_]Action{ .overview, .ledger, .history };
        var count: usize = 0;
        var edge = c.inset;
        for (ui.hits[0..ui.used]) |hit| {
            if (hit.action != .account) continue;
            try t.expectEqual(actions[count], hit.action.account);
            const r = hit.rect;
            try t.expect(r.x >= edge and r.y + r.h <= page.top and r.x + r.w < c.inset + 550);
            edge = r.x + r.w;
            count += 1;
        }
        try t.expectEqual(actions.len, count);
    }
}

test "office prices keep the complete ticket percentage and dollar amount" {
    const t = std.testing;
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    var ui = hud.Ui{ .mouse = .{ 340, 202 } };
    const c = Canvas{ .ui = &ui, .mesh = &mesh, .width = 900, .height = 640 };
    for ([_]bool{ false, true }) |desk| {
        ui.at_desk = desk;
        for ([_]u32{ 1000, 4_000_000, std.math.maxInt(u32) }) |price| {
            mesh.clear();
            ui.used = 0;
            try controls(c, 0, 0, .{
                .day = 1,
                .cash = 0,
                .debt = 0,
                .income = 0,
                .expenses = 0,
                .profit = 0,
                .last_profit = 0,
                .quote = .{ .name = "Child ticket", .share = 1, .price = price },
                .feedback = .ready,
            }, true);
            // Hovering an elided quote would expose the full value as a tip.
            try t.expectEqual(0, ui.tip_len);
        }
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
