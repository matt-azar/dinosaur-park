//! Only generated parks have a treasury. The book and player prices
//! survive a save without retaining any references to live commands.
const std = @import("std");
const park = @import("park");
const Data = @import("../../integration/catalog.zig").Data;
const Table = @import("../buildings/building_records.zig").Table;
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Stream = @import("../simulation/events.zig").Stream;
const Prices = @import("prices.zig").Prices;
const book = @import("finance.zig");
const payroll = @import("economy_payroll.zig");
const arrivals = @import("../visitors/visitor_arrivals.zig");
const Writer = std.Io.Writer;
pub const Line = book.Line;
pub const Category = book.Category;
pub const credit_limit = book.credit_limit;

pub fn dayTicks(data: *const Data) u64 {
    return @intFromFloat(data.settings.day_length * @import("../../integration/clock.zig").HZ);
}

pub const Economy = struct {
    cash: i64,
    debt: u32 = 0,
    day: u64,
    first: u64,
    peak: u32 = 0,
    prices: Prices,
    studies: @import("price_study.zig").State = .{},
    today: book.Totals = .{},
    lifetime: book.Totals = .{},
    history: book.History = .{},

    pub fn init(data: *const Data, tick: u64) Economy {
        const day = 1 + tick / dayTicks(data);
        return .{ .cash = data.settings.start_money, .day = day, .first = day, .prices = Prices.init(data) };
    }

    pub fn modified(self: *const Economy) bool {
        return self.peak != 0 or self.history.len != 0 or self.prices.modified() or self.studies.changed() or !self.lifetime.empty();
    }

    pub fn lastProfit(self: *const Economy) i64 {
        const days = self.history.rows();
        return if (days.len != 0) days[days.len - 1].totals.profit() else 0;
    }

    /// All checks precede the world mutation. A mandatory daily expense
    /// may put a park in the red. Free actions still work in that case.
    pub fn check(self: *const Economy, line: Line) !void {
        try self.lifetime.check(line);
        const amount = line.amount;
        switch (line.category) {
            .borrowed => if (amount == 0 or amount > credit_limit - self.debt) return error.CreditLimit,
            .repaid => if (amount == 0 or amount > self.debt) return error.InvalidRepayment,
            else => {},
        }
        switch (line.category) {
            .construction, .incubation, .research, .repaid, .staff_work => if (amount != 0 and self.cash < amount) return error.InsufficientFunds,
            else => {},
        }
    }

    /// The caller has reserved capacity with check and has not changed
    /// this book in between. No allocator or fallible writer runs here.
    pub fn record(self: *Economy, line: Line, events: *Stream, tick: u64, command: u64) void {
        if (line.amount == 0) return;
        self.cash += line.delta();
        self.today.record(line);
        self.lifetime.record(line);
        switch (line.category) {
            .borrowed => self.debt += @intCast(line.amount),
            .repaid => self.debt -= @intCast(line.amount),
            else => {},
        }
        events.emit(.{ .tick = tick, .kind = .transaction, .id = command, .value = line.delta(), .detail = @tagName(line.category) });
    }

    pub fn close(self: *Economy, bill: payroll.Bill, guests: u32, events: *Stream, tick: u64) !void {
        const lines = [_]Line{
            .{ .category = .upkeep, .amount = bill.upkeep },
            .{ .category = .staff_rent, .amount = bill.rent },
            .{ .category = .salaries, .amount = bill.salaries },
            .{ .category = .staff_transport, .amount = bill.transport },
            .{ .category = .interest, .amount = book.interest(self.debt) },
        };
        for (lines) |line| try self.check(line);
        for (lines) |line| self.record(line, events, tick, 0);
        self.history.append(.{ .day = self.day, .cash = self.cash, .debt = self.debt, .fee = self.prices.fee, .peak = @max(guests, self.peak), .totals = self.today });
        events.emit(.{ .tick = tick, .kind = .statement, .value = self.today.profit() });
        if (self.cash < 0) events.emit(.{ .tick = tick, .kind = .overdrawn, .value = self.cash });
        self.day += 1;
        self.today = .{};
        self.peak = guests;
    }

    pub fn writeState(self: *const Economy, w: *Writer) !void {
        try w.writeInt(i64, self.cash, .little);
        try w.writeInt(u32, self.debt, .little);
        try w.writeInt(u64, self.day, .little);
        try w.writeInt(u64, self.first, .little);
        try w.writeInt(u32, self.peak, .little);
        try self.today.write(w);
        try self.lifetime.write(w);
        try self.history.write(w);
        try self.prices.writeState(w);
        try self.studies.write(w);
    }

    pub fn restore(data: *const Data, tick: u64, bytes: []const u8) !Economy {
        if (bytes.len == 0) return init(data, tick);
        var r = std.Io.Reader.fixed(bytes);
        const cash = try r.takeInt(i64, .little);
        const debt = try r.takeInt(u32, .little);
        const day = try r.takeInt(u64, .little);
        const first = try r.takeInt(u64, .little);
        const peak = try r.takeInt(u32, .little);
        if (debt > credit_limit or day != 1 + tick / dayTicks(data)) return error.InvalidParkBooks;
        const today = try book.Totals.read(&r);
        const lifetime = try book.Totals.read(&r);
        const history = try book.History.read(&r);
        const prices = try Prices.readState(&r, data, day);
        const studies = try @import("price_study.zig").State.read(&r, data, day);
        if (r.bufferedLen() != 0 or cash != @as(i64, data.settings.start_money) + lifetime.net() or debt != lifetime.principal())
            return error.UnbalancedLedger;
        try history.validate(data.settings.start_money, first, day, &today, &lifetime);
        try prices.validate(data, day);
        return .{ .cash = cash, .debt = debt, .day = day, .first = first, .peak = peak, .prices = prices, .studies = studies, .today = today, .lifetime = lifetime, .history = history };
    }
};

pub fn buildCost(data: *const Data, table: *const Table, kind: u16) u64 {
    const b = &data.buildings[kind];
    if (b.kind == .entrance) return if (table.count(data, .entrance, @import("../buildings/building_records.zig").never) != 0) data.settings.second_entrance_cost else 0;
    if (b.kind == .dome) {
        const door = data.buildingById("dome_entrance") orelse return b.cost;
        return @as(u64, b.cost) + door.cost;
    }
    return b.cost;
}

pub fn moveCost(data: *const Data, kind: u16) u64 {
    const b = &data.buildings[kind];
    if (b.kind == .entrance) return data.settings.entrance_move_cost;
    const amount = @as(f64, @floatFromInt(b.cost)) * data.settings.building_move_share;
    return @max(data.settings.building_move_least, @as(u64, @intFromFloat(@round(amount / 50))) * 50);
}

pub fn refund(data: *const Data, table: *const Table, id: u32) u64 {
    const e = table.get(id) orelse return 0;
    // A viewing dome and each of its entrances are separate lots.
    return e.definition(data).cost / 2;
}

pub fn sale(s: *const Simulation, h: @import("../simulation/entities.zig").Handle) !u64 {
    if (h.kind != .dinosaur or !s.population.?.registry.contains(h)) return error.StaleHandle;
    if (!@import("../buildings/construction.zig").exhibited(s, h.index)) return error.UnsaleableDinosaur;
    const growth = s.population.?.herd.plans[h.index].growth;
    _ = @import("../dinosaurs/hatch.zig").modelOf(growth) orelse return error.UnknownDinoModel;
    const data = s.catalog.?.data();
    const index = arrivals.speciesIndex(data, growth) orelse return error.UnknownSpecies;
    return salePrice(data, data.species[index].cost);
}

pub fn salePrice(data: *const Data, cost: u32) u64 {
    const price: f64 = @floatFromInt(cost);
    return @intFromFloat(@round(price * data.settings.sale_share));
}

pub fn projected(s: *const Simulation) payroll.Bill {
    const data = s.catalog.?.data();
    const herd = &s.population.?.herd;
    const k = herd.kernel;
    var keep: u64 = 0;
    for (k.d_live, 0..) |active, i| {
        if (active == 0 or k.dinoRow(i).has(park.spatial.DEAD)) continue;
        const species = arrivals.speciesIndex(data, herd.plans[i].growth) orelse continue;
        keep += data.species[species].upkeep;
    }
    var bill = payroll.estimateWith(data, s.buildings.rows.items, s.time.tick, keep, s.visits.rooms(), s.ops.vacancies);
    bill.upkeep -= @import("../visitors/visitor_books.zig").kitchen(s, 0).rebate;
    // Today's stock, room nights and livestock so far.
    bill.upkeep += s.visits.supplies.total();
    return bill;
}

/// A livestock feeder costs only the animals it releases (Matt,
/// 2026-12-20): switched off or paused, it costs nothing.
pub fn payFeeders(s: *Simulation) !void {
    const feeders = s.population.?.herd.stock.feeders;
    const data = s.catalog.?.data();
    for (feeders) |*f| {
        if (f.released == 0) continue;
        defer f.released = 0;
        if (s.isReserve()) continue;
        const e = s.buildings.get(f.lot) orelse continue;
        const each = @import("../visitors/visitor_books.zig").toCents(e.definition(data).unit_cost);
        try s.visits.supplies.add(s.allocator, f.lot, each * f.released);
    }
}

pub fn advance(s: *Simulation) !void {
    const e = if (s.economy) |*e| e else return;
    const guests: u32 = @intCast(s.population.?.registry.count(.guest));
    e.peak = @max(e.peak, guests);
    if (!s.isReserve()) @import("price_study.zig").advance(s);
    if (s.time.tick % dayTicks(s.catalog.?.data()) == 0) try e.close(if (s.isReserve()) .{} else projected(s), guests, &s.events, s.time.tick);
}

pub fn inspect(s: *const Simulation, w: *Writer) !void {
    const e = if (s.economy) |*e| e else return error.GeneratedParkRequired;
    const bill = projected(s);
    try w.print("FINANCE day={d} cash={d} debt={d} available={d} fee={d} last_profit={d}\n", .{ e.day, e.cash, e.debt, credit_limit - e.debt, e.prices.fee, e.lastProfit() });
    try w.print("PROJECTED upkeep={d} salaries={d} employees={d} lodged={d} hotel={d} commuters={d} transport={d} rent={d} interest={d}\n", .{
        bill.upkeep, bill.salaries, bill.employees, bill.lodged, bill.hotel, bill.commuters, bill.transport, bill.rent, book.interest(e.debt),
    });
    try w.writeAll("TODAY");
    try e.today.inspect(w);
    try w.writeAll("LIFETIME");
    try e.lifetime.inspect(w);
    for (e.history.rows()) |*row| try row.inspect(w, s.visits.books.rating(row.day));
}

test {
    _ = @import("economy_test.zig");
    _ = @import("price_study.zig");
}
