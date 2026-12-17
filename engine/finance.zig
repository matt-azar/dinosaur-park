//! Whole-dollar park accounts. The sign of a posting follows its category.
//! Operating profit, net cash flow and net borrowing answer different questions.
const std = @import("std");
const Writer = std.Io.Writer;
const Reader = std.Io.Reader;

pub const credit_limit = 250_000;
pub const history_days = 60; // Game.HISTORY_DAYS
pub const max_amount = 1 << 55; // leaves room for sums of all categories

// Stored in this order in FIN1.
pub const Category = enum {
    tickets,
    food,
    souvenirs,
    tours,
    museum,
    resort,
    staff_rent,
    upkeep,
    salaries,
    staff_work,
    staff_transport,
    compensation,
    marketing,
    construction,
    incubation,
    refunds,
    sales,
    interest,
    borrowed,
    repaid,
    grants,
    research,
    fossil_sales,
    rewards,
    theft,

    pub fn direction(c: Category) i64 {
        return switch (c) {
            .tickets, .food, .souvenirs, .tours, .museum, .resort, .staff_rent, .refunds, .sales, .borrowed, .grants, .fossil_sales, .rewards => 1,
            else => -1,
        };
    }
};

const categories = std.enums.values(Category);
const income_fields = [_]Category{ .tickets, .food, .souvenirs, .tours, .museum, .resort, .staff_rent };
const operating_fields = [_]Category{ .upkeep, .salaries, .staff_work, .staff_transport, .compensation, .marketing };

pub const Line = struct {
    category: Category,
    amount: u64,

    pub fn delta(line: Line) i64 {
        return line.category.direction() * @as(i64, @intCast(line.amount));
    }
};

pub const Totals = struct {
    values: [categories.len]u64 = @splat(0),

    pub fn get(self: *const Totals, c: Category) u64 {
        return self.values[@backingInt(c)];
    }

    pub fn check(self: *const Totals, line: Line) !void {
        if (line.amount > max_amount - self.get(line.category)) return error.AccountLimit;
    }

    /// Call check on the cumulative book before accepting a player action.
    pub fn record(self: *Totals, line: Line) void {
        std.debug.assert(line.amount <= max_amount - self.get(line.category));
        self.values[@backingInt(line.category)] += line.amount;
    }

    fn sum(self: *const Totals, fields: []const Category) i64 {
        var value: i64 = 0;
        for (fields) |c| value += @intCast(self.get(c));
        return value;
    }

    pub fn income(self: *const Totals) i64 {
        return self.sum(&income_fields);
    }
    pub fn expenses(self: *const Totals) i64 {
        return self.sum(&operating_fields);
    }
    pub fn profit(self: *const Totals) i64 {
        return self.income() - self.expenses();
    }
    pub fn net(self: *const Totals) i64 {
        var value: i64 = 0;
        for (categories) |c| value += c.direction() * @as(i64, @intCast(self.get(c)));
        return value;
    }
    pub fn principal(self: *const Totals) i64 {
        return @as(i64, @intCast(self.get(.borrowed))) - @as(i64, @intCast(self.get(.repaid)));
    }
    pub fn empty(self: *const Totals) bool {
        for (self.values) |v| if (v != 0) return false;
        return true;
    }

    fn deduct(self: *Totals, other: *const Totals) !void {
        for (&self.values, other.values) |*v, taken| {
            if (taken > v.*) return error.UnbalancedLedger;
            v.* -= taken;
        }
    }

    // Old FIN1 totals start with ticket income, bounded by max_amount.
    // The high byte of this tag is nonzero, so no valid amount can alias it.
    // Only extend days with activity in the optional categories.
    const incident_tag = "INCIDENT";
    const research_tag = "SCIENCE1";
    const grant_tag = "GRANTS01";
    const legacy_len = @backingInt(Category.grants);

    pub fn write(self: *const Totals, w: *Writer) !void {
        if (self.get(.rewards) != 0 or self.get(.theft) != 0) {
            try w.writeAll(incident_tag);
            try w.writeInt(u64, self.get(.rewards), .little);
            try w.writeInt(u64, self.get(.theft), .little);
        }
        if (self.get(.research) != 0 or self.get(.fossil_sales) != 0) {
            try w.writeAll(research_tag);
            try w.writeInt(u64, self.get(.research), .little);
            try w.writeInt(u64, self.get(.fossil_sales), .little);
        }
        if (self.get(.grants) != 0) {
            try w.writeAll(grant_tag);
            try w.writeInt(u64, self.get(.grants), .little);
        }
        for (self.values[0..legacy_len]) |v| try w.writeInt(u64, v, .little);
    }
    pub fn read(r: *Reader) !Totals {
        var result: Totals = .{};
        if (std.mem.eql(u8, try r.peek(incident_tag.len), incident_tag)) {
            r.toss(incident_tag.len);
            const rewards = try r.takeInt(u64, .little);
            const theft = try r.takeInt(u64, .little);
            if ((rewards == 0 and theft == 0) or rewards > max_amount or theft > max_amount) return error.AccountLimit;
            result.values[@backingInt(Category.rewards)] = rewards;
            result.values[@backingInt(Category.theft)] = theft;
        }
        if (std.mem.eql(u8, try r.peek(research_tag.len), research_tag)) {
            r.toss(research_tag.len);
            const spending = try r.takeInt(u64, .little);
            const sales = try r.takeInt(u64, .little);
            if ((spending == 0 and sales == 0) or spending > max_amount or sales > max_amount) return error.AccountLimit;
            result.values[@backingInt(Category.research)] = spending;
            result.values[@backingInt(Category.fossil_sales)] = sales;
        }
        if (std.mem.eql(u8, try r.peek(grant_tag.len), grant_tag)) {
            r.toss(grant_tag.len);
            const amount = try r.takeInt(u64, .little);
            if (amount == 0 or amount > max_amount) return error.AccountLimit;
            result.values[@backingInt(Category.grants)] = amount;
        }
        for (result.values[0..legacy_len]) |*v| {
            v.* = try r.takeInt(u64, .little);
            if (v.* > max_amount) return error.AccountLimit;
        }
        return result;
    }
    pub fn inspect(self: *const Totals, w: *Writer) !void {
        try w.print(" income={d} expenses={d} profit={d} net={d}", .{ self.income(), self.expenses(), self.profit(), self.net() });
        for (categories) |c| {
            const line = Line{ .category = c, .amount = self.get(c) };
            if (line.amount != 0) try w.print(" {s}={d}", .{ @tagName(c), line.delta() });
        }
        try w.writeByte('\n');
    }
};

pub const Day = struct {
    day: u64,
    cash: i64,
    debt: u32,
    fee: u32,
    peak: u32,
    totals: Totals,

    pub fn inspect(self: *const Day, w: *Writer, rating: ?f64) !void {
        try w.print("DAY day={d} cash={d} debt={d} fee={d} peak={d}", .{ self.day, self.cash, self.debt, self.fee, self.peak });
        if (rating) |r| try w.print(" stars={d:.4}", .{5 * r});
        try self.totals.inspect(w);
    }
};

pub fn interest(debt: u32) u32 {
    // Optional standalone bank. Round a fractional dollar up once at close.
    return (debt + 99) / 100;
}

pub const History = struct {
    len: usize = 0,
    entries: [history_days]Day = undefined,

    pub fn append(self: *History, row: Day) void {
        if (self.len == history_days) {
            std.mem.copyForwards(Day, self.entries[0 .. history_days - 1], self.entries[1..]);
            self.len -= 1;
        }
        self.entries[self.len] = row;
        self.len += 1;
    }
    pub fn rows(self: *const History) []const Day {
        return self.entries[0..self.len];
    }
    pub fn write(self: *const History, w: *Writer) !void {
        try w.writeByte(@intCast(self.len));
        for (self.rows()) |*row| {
            try w.writeInt(u64, row.day, .little);
            try w.writeInt(i64, row.cash, .little);
            try w.writeInt(u32, row.debt, .little);
            try w.writeInt(u32, row.fee, .little);
            try w.writeInt(u32, row.peak, .little);
            try row.totals.write(w);
        }
    }
    pub fn read(r: *Reader) !History {
        var result: History = .{};
        const len = try r.takeByte();
        if (len > history_days) return error.InvalidHistory;
        for (0..len) |_| result.append(.{
            .day = try r.takeInt(u64, .little),
            .cash = try r.takeInt(i64, .little),
            .debt = try r.takeInt(u32, .little),
            .fee = try r.takeInt(u32, .little),
            .peak = try r.takeInt(u32, .little),
            .totals = try Totals.read(r),
        });
        return result;
    }

    /// Reconstruct closing balances backwards, including debt. Once the
    /// 60-day window rolls, the remainder is all activity before the window.
    pub fn validate(self: *const History, start: u32, first: u64, day: u64, today: *const Totals, cumulative: *const Totals) !void {
        if (first == 0 or first > day or self.len != @min(history_days, day - first) or today.get(.interest) != 0) return error.InvalidHistory;
        var prior = cumulative.*;
        try prior.deduct(today);
        var i = self.len;
        while (i != 0) {
            i -= 1;
            const row = &self.entries[i];
            if (row.day != day - (self.len - i) or row.fee > 1_000_000 or row.debt > credit_limit or
                row.cash != @as(i64, start) + prior.net() or row.debt != prior.principal() or
                row.totals.get(.interest) != interest(row.debt)) return error.UnbalancedLedger;
            try prior.deduct(&row.totals);
        }
        if (prior.principal() < 0 or prior.principal() > credit_limit or
            (day - first == self.len and !prior.empty())) return error.UnbalancedLedger;
    }
};

test "operating income excludes construction, borrowing, sales and refunds" {
    const t = std.testing;
    var totals: Totals = .{};
    for ([_]Category{ .construction, .incubation, .tickets, .food, .staff_rent, .upkeep, .staff_transport, .borrowed, .repaid, .sales, .refunds, .interest }, [_]u64{ 200, 50, 500, 20, 15, 75, 15, 100, 10, 10, 15, 1 }) |category, amount| {
        const line = Line{ .category = category, .amount = amount };
        try totals.check(line);
        totals.record(line);
    }
    try t.expectEqual(535, totals.income());
    try t.expectEqual(90, totals.expenses());
    try t.expectEqual(445, totals.profit());
    try t.expectEqual(309, totals.net());
    try t.expectEqual(90, totals.principal());
    try t.expectError(error.AccountLimit, totals.check(.{ .category = .food, .amount = std.math.maxInt(u64) }));
    try t.expectEqual(0, interest(0));
    try t.expectEqual(1, interest(1));
    try t.expectEqual(2, interest(101));
}

test "a rolling history reconciles all 60 days with the current and lifetime books" {
    const t = std.testing;
    var hist: History = .{};
    var all: Totals = .{};
    const start = 500;
    for (1..67) |i| {
        const line = Line{ .category = .food, .amount = i };
        var today: Totals = .{};
        all.record(line);
        today.record(line);
        try hist.validate(start, 1, i, &today, &all);
        hist.append(.{ .day = i, .cash = start + all.net(), .debt = 0, .fee = 300, .peak = 5, .totals = today });
    }
    try t.expectEqual(7, hist.entries[0].day);
    var buf = Writer.Allocating.init(t.allocator);
    defer buf.deinit();
    try hist.write(&buf.writer);
    var r = Reader.fixed(buf.written());
    var loaded = try History.read(&r);
    try loaded.validate(start, 1, 67, &.{}, &all);
    try t.expectEqualSlices(Day, hist.rows(), loaded.rows());
    loaded.entries[12].cash -= 1;
    try t.expectError(error.UnbalancedLedger, loaded.validate(start, 1, 67, &.{}, &all));
    var short = Reader.fixed(buf.written()[0 .. buf.written().len - 1]);
    try t.expectError(error.EndOfStream, History.read(&short));
}
