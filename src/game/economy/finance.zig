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

    // An old FIN1 record begins with ticket income. Optional tags must
    // never be mistaken for an amount in that fixed prefix.
    const legacy = [_]Category{
        .tickets,    .food,     .souvenirs,  .tours,           .museum,       .resort,    .staff_rent,
        .upkeep,     .salaries, .staff_work, .staff_transport, .compensation, .marketing, .construction,
        .incubation, .refunds,  .sales,      .interest,        .borrowed,     .repaid,
    };
    const Group = struct { tag: *const [8]u8, fields: []const Category };
    const groups = [_]Group{
        .{ .tag = "INCIDENT", .fields = &.{ .rewards, .theft } },
        .{ .tag = "SCIENCE1", .fields = &.{ .research, .fossil_sales } },
        .{ .tag = "GRANTS01", .fields = &.{.grants} },
    };

    comptime {
        var seen: [categories.len]bool = @splat(false);
        for (legacy, 0..) |c, i| {
            if (@backingInt(c) != i) @compileError("Changed FIN1 legacy category order");
            seen[i] = true;
        }
        for (groups, 0..) |group, i| {
            if (std.mem.readInt(u64, group.tag, .little) <= max_amount) @compileError("FIN1 tag overlaps an amount");
            for (groups[0..i]) |prev| {
                if (std.mem.eql(u8, prev.tag, group.tag)) @compileError("Duplicate FIN1 tag");
            }
            if (group.fields.len == 0) @compileError("Empty FIN1 group");
            for (group.fields) |c| {
                if (seen[@backingInt(c)]) @compileError("Duplicate FIN1 category: " ++ @tagName(c));
                seen[@backingInt(c)] = true;
            }
        }
        for (seen) |included| if (!included) @compileError("Missing FIN1 category");
    }

    pub fn write(self: *const Totals, w: *Writer) !void {
        inline for (groups) |group| {
            var active = false;
            inline for (group.fields) |c| active = active or self.get(c) != 0;
            if (active) {
                try w.writeAll(group.tag);
                inline for (group.fields) |c| try w.writeInt(u64, self.get(c), .little);
            }
        }
        for (self.values[0..legacy.len]) |v| try w.writeInt(u64, v, .little);
    }

    pub fn read(r: *Reader) !Totals {
        var result: Totals = .{};
        inline for (groups) |group| {
            if (std.mem.eql(u8, try r.peek(group.tag.len), group.tag)) {
                r.toss(group.tag.len);
                var active = false;
                var excessive = false;
                // Consume the whole group first so truncation takes precedence.
                inline for (group.fields) |c| {
                    const value = try r.takeInt(u64, .little);
                    result.values[@backingInt(c)] = value;
                    active = active or value != 0;
                    excessive = excessive or value > max_amount;
                }
                if (!active or excessive) return error.AccountLimit;
            }
        }
        for (result.values[0..legacy.len]) |*v| {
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

/// Daily interest on the credit line: 1% a day (Matt, 2026-12-24), so a
/// loan is for a project that soon pays. Round a fractional dollar up once
/// at close.
pub fn interest(debt: u32) u32 {
    return (debt + 99) / 100;
}

/// Days closed before 2026-12-24 paid 0.1%. Their parks still open.
fn oldInterest(debt: u32) u32 {
    return (debt + 999) / 1000;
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
                (row.totals.get(.interest) != interest(row.debt) and row.totals.get(.interest) != oldInterest(row.debt))) return error.UnbalancedLedger;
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
    try t.expectEqual(1, interest(100));
    try t.expectEqual(2, interest(101));
}

test "days closed at the old loan rate still balance beside new ones" {
    var hist: History = .{};
    var all: Totals = .{};
    for ([_]u64{ 10, 100 }, 1..) |rate, day| {
        var totals: Totals = .{};
        if (day == 1) totals.record(.{ .category = .borrowed, .amount = 10_000 });
        totals.record(.{ .category = .interest, .amount = rate });
        inline for (.{.borrowed}) |c| if (totals.get(c) != 0) all.record(.{ .category = c, .amount = totals.get(c) });
        all.record(.{ .category = .interest, .amount = rate });
        hist.append(.{ .day = day, .cash = 500 + all.net(), .debt = 10_000, .fee = 300, .peak = 0, .totals = totals });
    }
    const today: Totals = .{};
    try hist.validate(500, 1, 3, &today, &all);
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

test "FIN1 preserves the old prefix with every subset of optional groups" {
    const t = std.testing;
    for (0..8) |mask| {
        var totals: Totals = .{};
        for (totals.values[0..20], 1..) |*v, amount| v.* = amount;
        var expected: [224]u8 = undefined;
        var old = Writer.fixed(&expected);
        if (mask & 1 != 0) {
            totals.record(.{ .category = .rewards, .amount = 21 });
            totals.record(.{ .category = .theft, .amount = 22 });
            try old.writeAll("INCIDENT");
            try old.writeInt(u64, 21, .little);
            try old.writeInt(u64, 22, .little);
        }
        if (mask & 2 != 0) {
            totals.record(.{ .category = .fossil_sales, .amount = 23 });
            try old.writeAll("SCIENCE1");
            try old.writeInt(u64, 0, .little);
            try old.writeInt(u64, 23, .little);
        }
        if (mask & 4 != 0) {
            totals.record(.{ .category = .grants, .amount = max_amount });
            try old.writeAll("GRANTS01");
            try old.writeInt(u64, max_amount, .little);
        }
        for (1..21) |v| try old.writeInt(u64, v, .little);
        var actual: [224]u8 = undefined;
        var out = Writer.fixed(&actual);
        try totals.write(&out);
        try t.expectEqualSlices(u8, old.buffered(), out.buffered());
        var in = Reader.fixed(old.buffered());
        try t.expectEqualDeep(totals, try Totals.read(&in));
        try t.expectEqual(0, in.bufferedLen());
    }
    for ([_][]const u8{ "INCIDENT", "SCIENCE1", "GRANTS01", "" }) |tag| {
        var bytes: [160]u8 = @splat(0);
        @memcpy(bytes[0..tag.len], tag);
        var in = Reader.fixed(&bytes);
        if (tag.len != 0) try t.expectError(error.AccountLimit, Totals.read(&in));
        std.mem.writeInt(u64, bytes[tag.len..][0..8], max_amount + 1, .little);
        in = Reader.fixed(&bytes);
        try t.expectError(error.AccountLimit, Totals.read(&in));
        in = Reader.fixed(bytes[0..16]);
        if (std.mem.eql(u8, tag, "INCIDENT")) try t.expectError(error.EndOfStream, Totals.read(&in));
    }
}
