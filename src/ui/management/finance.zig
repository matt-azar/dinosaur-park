//! The panel holds only view state and input feedback. Each new quote comes
//! from the running simulation, including changes from scheduled commands.
const std = @import("std");
const Data = @import("../../integration/catalog.zig").Data;
const prices = @import("../../game/economy/prices.zig");
const Feedback = @import("../../presentation/edit.zig").Feedback;
const Text = []const u8;

pub const installment: u32 = 10_000;
pub const Input = enum { increase, decrease, borrow, repay };

pub const Action = enum {
    overview,
    ledger,
    history,
    today,
    yesterday,
    lifetime,
    cash_profit,
    attendance_fee,
    income_expenses,
};

const View = struct {
    tab: Action = .overview,
    period: Action = .today,
    pair: Action = .cash_profit,
};

// The mascot changes the display name, never the item's price or sales key.
pub fn itemName(buf: []u8, data: *const Data, mascot: ?u16, item: @import("content").building.Item) !Text {
    const index = mascot orelse return item.name;
    if (!std.mem.eql(u8, item.id, "plush")) return item.name;
    return std.fmt.bufPrint(buf, "Plush {s}", .{data.species[index].name});
}

pub const Quote = struct {
    name: Text,
    price: u32,
    share: ?f64 = null,
    meal: bool = false,
};

pub const Report = struct {
    view: View = .{},
    day: u64,
    cash: i64,
    debt: u32,
    income: i64,
    expenses: i64,
    profit: i64,
    last_profit: i64,
    quote: Quote,
    feedback: Feedback,
    last_action: ?Input = null,
};

pub const Choice = struct {
    field: enum { entrance, child, senior, service, meal, item } = .entrance,
    kind: u16 = 0,
    item: u16 = 0,

    pub fn count(data: *const Data) usize {
        var n: usize = 3;
        for (data.buildings) |*b| n += b.items.len + @as(usize, @intFromBool(b.price != 0)) + @intFromBool(b.meal_price != 0);
        return n;
    }

    // Compute the next address only on a change of selection. Each shop
    // contributes one block regardless of how many items it sells.
    pub fn at(data: *const Data, index: usize) Choice {
        if (index == 0) return .{};
        if (index == 1) return .{ .field = .child };
        if (index == 2) return .{ .field = .senior };
        var i = index - 3;
        for (data.buildings, 0..) |*b, kind| {
            if (b.price != 0) {
                if (i == 0) return .{ .field = .service, .kind = @intCast(kind) };
                i -= 1;
            }
            if (b.meal_price != 0) {
                if (i == 0) return .{ .field = .meal, .kind = @intCast(kind) };
                i -= 1;
            }
            if (i < b.items.len) return .{ .field = .item, .kind = @intCast(kind), .item = @intCast(i) };
            i -= b.items.len;
        }
        unreachable;
    }

    pub fn quote(self: Choice, data: *const Data, book: *const prices.Prices) Quote {
        const b = &data.buildings[self.kind];
        return switch (self.field) {
            .entrance => .{ .name = "Adult ticket", .price = book.ticket(.adult) },
            .child => .{ .name = "Child ticket", .price = book.ticket(.child), .share = book.concession(.child) },
            .senior => .{ .name = "Senior ticket", .price = book.ticket(.senior), .share = book.concession(.senior) },
            .service => .{ .name = b.name, .price = book.price(data, self.kind) },
            .meal => .{ .name = b.name, .price = book.meal(data, self.kind), .meal = true },
            .item => .{ .name = b.items[self.item].name, .price = book.item(data, self.kind, self.item) },
        };
    }

    pub fn change(self: Choice, data: *const Data, book: *const prices.Prices, raise: bool, buffer: []u8) !prices.Set {
        const b = &data.buildings[self.kind];
        const key = switch (self.field) {
            .entrance, .senior, .child => @tagName(self.field),
            .service => b.id,
            .meal => try std.fmt.bufPrint(buffer, "{s}/meal", .{b.id}),
            .item => try std.fmt.bufPrint(buffer, "{s}/{s}", .{ b.id, b.items[self.item].id }),
        };
        const current = self.quote(data, book);
        if (current.share) |share| {
            const options = data.settings.concession_shares;
            for (0..options.len) |i| {
                const value = options[if (raise) i else options.len - 1 - i];
                if (if (raise) value > share else value < share) return .{ .key = key, .value = value };
            }
            return error.PriceLimit;
        }
        const fair: u32 = switch (self.field) {
            .entrance => 0,
            .item => b.items[self.item].price,
            .meal => b.meal_price,
            .service => b.price,
            else => unreachable,
        };
        const step: u32 = if (self.field == .entrance) prices.fee_step else if (fair < 20) 1 else if (fair < 200) 5 else 10;
        const maximum = if (self.field == .entrance) prices.maxFee(data) else fair * 4;
        const value = if (!raise) current.price -| step else @min(maximum, current.price + step);
        if (value == current.price) return error.PriceLimit;
        return .{ .key = key, .value = @floatFromInt(value) };
    }
};

pub const Panel = struct {
    view: View = .{},
    index: usize = 0,
    selected: Choice = .{},
    feedback: Feedback = .ready,
    last_action: ?Input = null,

    pub fn act(self: *Panel, action: Action) void {
        switch (action) {
            .overview, .ledger, .history => self.view.tab = action,
            .today, .yesterday, .lifetime => self.view.period = action,
            .cash_profit, .attendance_fee, .income_expenses => self.view.pair = action,
        }
        self.feedback = .ready;
    }

    pub fn cycle(self: *Panel, data: *const Data, backwards: bool) void {
        self.view.tab = .overview;
        const n = Choice.count(data);
        self.index = (self.index + if (backwards) n - 1 else 1) % n;
        self.selected = Choice.at(data, self.index);
        self.feedback = .ready;
    }

    pub fn report(self: *const Panel, data: *const Data, book: anytype) Report {
        return .{
            .view = self.view,
            .day = book.day,
            .cash = book.cash,
            .debt = book.debt,
            .income = book.today.income(),
            .expenses = book.today.expenses(),
            .profit = book.today.profit(),
            .last_profit = book.lastProfit(),
            .quote = self.selected.quote(data, &book.prices),
            .feedback = self.feedback,
            .last_action = self.last_action,
        };
    }

    pub fn submit(self: *Panel, world: anytype, input: Input) !void {
        self.view.tab = .overview;
        // Scheduled updates for this tick precede the player's relative
        // change. A delayed command must not be overwritten by an old quote.
        try world.flush();
        const book = &world.economy.?;
        switch (input) {
            .borrow => try world.submit(.{ .borrow = installment }),
            .repay => {
                if (book.debt == 0) return error.NoDebt;
                try world.submit(.{ .repay = @min(installment, book.debt) });
            },
            .increase, .decrease => {
                var key: [129]u8 = undefined;
                const req = try self.selected.change(world.catalog.?.data(), &book.prices, input == .increase, &key);
                try world.submit(.{ .price = req });
            },
        }
        self.last_action = input;
        self.feedback = .applied;
    }
};

test "finance panel visits all paid services, ticket shares, inventory and meal controls both ways" {
    const t = std.testing;
    var cat = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer cat.deinit();
    const data = cat.data();
    var book = prices.Prices.init(data);
    var panel = Panel{};
    var saw_plush = false;
    var saw_meal = false;
    for (0..Choice.count(data)) |_| {
        const before = panel.selected.quote(data, &book);
        var buf: [129]u8 = undefined;
        const change = try panel.selected.change(data, &book, true, &buf);
        if (panel.selected.field == .item) {
            const item = data.buildings[panel.selected.kind].items[panel.selected.item];
            var name: [144]u8 = undefined;
            try t.expectEqualStrings(item.name, try itemName(&name, data, null, item));
            const label = try itemName(&name, data, 0, item);
            if (std.mem.eql(u8, change.key, "souvenir_shop/plush")) {
                saw_plush = true;
                try t.expect(std.mem.startsWith(u8, label, "Plush "));
                try t.expectEqualStrings(data.species[0].name, label[6..]);
            } else try t.expectEqualStrings(item.name, label);
        }
        if (std.mem.eql(u8, change.key, "resort/meal")) saw_meal = true;
        try book.apply(data, change, 1);
        const higher = panel.selected.quote(data, &book);
        try t.expect(higher.price > before.price);
        try book.apply(data, try panel.selected.change(data, &book, false, &buf), 1);
        try t.expectEqualDeep(before, panel.selected.quote(data, &book));
        panel.cycle(data, false);
    }
    try t.expect(saw_plush and saw_meal);
    try t.expectEqual(0, panel.index);
    panel.cycle(data, true);
    try t.expectEqual(Choice.count(data) - 1, panel.index);
    panel.cycle(data, false);
    panel.cycle(data, false);
    try book.apply(data, .{ .key = "child", .value = 1 }, 1);
    var key: [129]u8 = undefined;
    try t.expectError(error.PriceLimit, panel.selected.change(data, &book, true, &key));
}

test "finance controls adjust a scheduled ticket and repay exactly the remaining debt" {
    const t = std.testing;
    const sim = @import("../../game/simulation/simulation.zig");
    const park = @import("park");
    var cat = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer cat.deinit();
    const bytes = (try @import("../../world/island.zig").create(t.allocator, &cat, 12345, 128)).bytes;
    defer t.allocator.free(bytes);
    park.world.shutdown();
    defer park.world.shutdown();
    const input = try @import("../../saves/format.zig").Capture.parse(bytes);
    try sim.loadMap(input, t.allocator);
    var world = try sim.Simulation.init(input, t.allocator);
    defer world.deinit();
    const data = world.catalog.?.data();
    const book = &world.economy.?;
    const opening = book.cash;
    var panel = Panel{};
    try world.commands.schedule(t.allocator, 0, &.{.{ .tick = 0, .action = .{ .price = .{ .key = "entrance", .value = 390 } } }});
    try panel.submit(&world, .increase);
    try t.expectEqual(395, panel.report(data, book).quote.price);
    panel.cycle(data, false);
    try panel.submit(&world, .decrease);
    try t.expectEqual(0.25, panel.report(data, book).quote.share.?);
    try t.expectEqual(99, panel.report(data, book).quote.price);
    try panel.submit(&world, .borrow);
    try world.submit(.{ .repay = 745 });
    try t.expectEqual(installment - 745, panel.report(data, book).debt);
    try panel.submit(&world, .repay);
    try t.expectEqual(0, book.debt);
    try t.expectEqual(opening, book.cash);
    try t.expectError(error.NoDebt, panel.submit(&world, .repay));
    try t.expectEqual(0, world.time.tick);
    try t.expectEqual(0, panel.report(data, book).profit);
}
