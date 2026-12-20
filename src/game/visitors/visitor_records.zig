//! A party owns a shared plan and purse. Each member owns their opinion
//! and spending record. The native guest rows still own movement and needs.
const std = @import("std");
const park = @import("park");
const g = park.guests;
const arrival = @import("visitor_arrivals.zig");
const codec = @import("visitor_codec.zig");
const entities = @import("../simulation/entities.zig");
const Graph = @import("visitor_path.zig").Graph;
const Mood = @import("visitor_mood.zig").Mood;
const Service = @import("../../integration/catalog.zig").Service;
const Data = @import("../../integration/catalog.zig").Data;
const Economy = @import("../economy/economy.zig").Economy;
const Table = @import("../buildings/building_records.zig").Table;
const GuestBatch = @import("guests.zig").GuestBatch;
const Allocator = std.mem.Allocator;
pub const Handle = entities.Handle;
pub const max_guests = 32768;
pub const max_party = 5;
pub const max_litter = 1024;

pub const Person = struct {
    handle: Handle = .{ .kind = .guest, .index = 0, .generation = 0 },
    age: arrival.Age = .adult,
    taste: arrival.Taste = .nature,
    ticket: u32 = 0,
    spent: u32 = 0,
    rating: f64 = 0.5,
    mood: Mood = .{},
    bought_souvenir: bool = false,

    pub fn row(self: Person, batch: *GuestBatch) *[g.ROW]f64 {
        return batch.kernel.d[self.handle.index * g.ROW ..][0..g.ROW];
    }
};

pub const Phase = enum { choosing, walking, queuing, serving, riding, leaving, stranded, transit, assisted };
pub const Plan = struct {
    cell: i32 = -1,
    lot: u32 = 0, // zero for free walks, looking from a path or returning to a gate
    service: Service = .view,

    fn check(self: Plan, n: usize, table: *const Table, data: *const Data) !void {
        if (self.cell < -1 or self.cell >= n * n or
            (self.lot != 0 and (self.lot >= table.next_id or self.cell < 0))) return error.InvalidVisitPlan;
        if (self.lot == 0) {
            if (self.service != .view) return error.InvalidVisitPlan;
        } else if (table.get(self.lot)) |e| {
            const b = e.definition(data);
            if (!b.supports(self.service) and !(b.kind == .viewing and self.service == .view)) return error.InvalidVisitPlan;
        }
    }
};

pub const Party = struct {
    id: u32,
    kind: arrival.Kind,
    tourist: bool,
    joined: u64,
    through: u64,
    entrance: i32,
    purse: u32,
    budget: u32,
    size: u8,
    members: [max_party]Person = @splat(.{}),
    phase: Phase = .choosing,
    goal: Plan = .{},
    interrupted: ?Plan = null,
    due: u64 = 0, // end of a timed stay, next attempt or queue patience
    queued: u64 = 0,
    longest_wait: u32 = 0,
    revision: u64 = 0,
    last_lot: u32 = 0,
    avoid_until: u64 = 0,
    next_detour: u64 = 0,
    next_impulse: u64 = 0,
    passed: [4]u8 = @splat(0),
    last_passed: [4]u32 = @splat(0),
    choice: u32 = 0,
    seen: [4]u64 = @splat(0),
    served: u8 = 0,
    lodging: u32 = 0,
    sent_home: bool = false,

    pub fn people(p: *Party) []Person {
        return p.members[0..p.size];
    }
    pub fn leader(p: *const Party) Handle {
        return p.members[0].handle;
    }
    pub fn idAt(p: *const Party, person: Handle) ?usize {
        for (p.members[0..p.size], 0..) |member, i| if (member.handle.eql(person)) return i;
        return null;
    }
    pub fn servedAt(p: *const Party, member: usize) bool {
        comptime std.debug.assert(max_party < @bitSizeOf(@FieldType(Party, "served")));
        std.debug.assert(member < p.size);
        return p.served & (@as(u8, 1) << @intCast(member)) != 0;
    }
    pub fn observed(p: *const Party) u16 {
        var count: u16 = 0;
        for (p.seen) |v| count += @popCount(v);
        return count;
    }
    pub fn hasSeen(p: *const Party, species: u16) bool {
        return p.seen[species / 64] & (@as(u64, 1) << @intCast(species % 64)) != 0;
    }
    pub fn rooms(p: *const Party) u16 {
        return @intFromBool(p.lodging != 0); // one family room, paid per night
    }
    pub fn exiting(p: *const Party) bool {
        return p.phase == .leaving or p.phase == .stranded;
    }

    fn validate(p: *const Party, reg: *entities.Registry, batch: *const GuestBatch, table: *const Table, data: *const Data, now: u64, revision: u64, used: []bool) !void {
        const n: usize = @intCast(park.world.get().map.n);
        if (p.size == 0 or p.size > max_party or p.entrance < 0 or p.entrance >= n * n or
            p.joined > now or p.through <= p.joined or p.through > std.math.maxInt(i64) or p.queued > now or
            p.revision > revision or p.purse > p.budget or p.served >> @intCast(p.size) != 0 or
            p.last_lot >= table.next_id or p.due > std.math.maxInt(i64) or
            (p.lodging != 0 and table.get(p.lodging) == null)) return error.InvalidVisit;
        try p.goal.check(n, table, data);
        if (p.interrupted) |plan| try plan.check(n, table, data);
        if (p.lodging != 0) {
            const lodging = table.get(p.lodging) orelse return error.InvalidLodging;
            if (lodging.ready > now or lodging.definition(data).kind != .resort) return error.InvalidLodging;
        }
        if (p.phase == .riding and p.goal.service != .tour and p.goal.service != .view) return error.InvalidVisitPlan;
        if (p.phase == .serving and p.goal.cell < 0) return error.InvalidVisitPlan;
        if ((p.phase == .walking or p.phase == .leaving or p.phase == .queuing or p.phase == .riding) and p.goal.cell < 0) return error.InvalidVisitPlan;
        if ((p.phase == .queuing or p.phase == .riding) and p.goal.lot == 0) return error.InvalidVisitPlan;
        if ((p.phase == .riding or p.phase == .serving) and p.goal.lot != 0 and table.get(p.goal.lot) == null) return error.InvalidVisitPlan;
        var spend: u64 = 0;
        for (p.members[0..p.size], 0..) |person, i| {
            const h = person.handle;
            if (h.kind != .guest or h.index >= used.len or used[h.index]) return error.InvalidPartyMember;
            used[h.index] = true;
            const entity = reg.get(h) orelse return error.InvalidPartyMember;
            if (i == 0) {
                if (entity.leader != null) return error.InvalidPartyLeader;
            } else if (entity.leader == null or !entity.leader.?.eql(p.leader())) return error.InvalidPartyLeader;
            const row = batch.kernel.d[h.index * g.ROW ..][0..g.ROW];
            for ([_]usize{ g.HUNGER, g.THIRST, g.BLADDER, g.ENERGY }) |field| {
                if (!(row[field] >= 0 and row[field] <= 1)) return error.InvalidGuestNeed;
            }
            if (!(person.rating >= 0 and person.rating <= 1) or person.ticket > 1_000_000) return error.InvalidGuestMood;
            try person.mood.validate();
            spend += person.spent;
        }
        // Removing a person while the remaining party is in the park
        // keeps their contribution and the amount they already spent.
        if (spend > p.budget - p.purse) return error.InvalidPartyBudget;
    }
};

pub const Summary = struct {
    sequence: u32 = 0,
    admissions: u32 = 0,
    departures: u32 = 0,
    parties: u32 = 0,
    peak: u32 = 0,
    tickets: u64 = 0,
    spent: u64 = 0,
    purchases: u64 = 0,
    services: u64 = 0,
    views: u64 = 0,
    tours: u64 = 0,
    stays: u64 = 0,
    refusals: u64 = 0,
    queued: u64 = 0,
    timed_out: u64 = 0,
    escorted: u64 = 0,
    interrupted: u64 = 0,
    resumed: u64 = 0,
    littered: u64 = 0,
    credit: f64 = 0,
    departed_rating: f64 = 0,
    recent_rating: f64 = 0,
    recent_count: u16 = 0,
};

const Scrap = struct { cell: i32, tick: u64 };

/// Hundredths of a unit. A wrapper adds 0.30, a small drop 0.15 and
/// a cleaner sweeps 0.04 per tick. Keep one job per tile.
pub const Litter = struct {
    cell: i32,
    tick: u64,
    amount: u16 = 30,

    pub fn pieces(self: Litter) usize {
        return if (self.amount < 15) 0 else @min(9, (@as(usize, self.amount) * 7 + 199) / 200);
    }

    pub fn distance(self: Litter, n: i64, at: i32) u64 {
        return @abs(@mod(self.cell, n) - @mod(at, n)) + @abs(@divTrunc(self.cell, n) - @divTrunc(at, n));
    }
};

fn writeLitter(w: *std.Io.Writer, items: []const Litter) !void {
    try codec.put(w, @as(u16, @intCast(items.len)));
    var extended = false;
    for (items) |item| {
        try codec.put(w, Scrap{ .cell = item.cell, .tick = item.tick });
        extended = extended or item.amount != 30;
    }
    // Original VIS1 records kept only the first wrapper. Leave their
    // representation unchanged unless a tile has a different quantity.
    if (extended) {
        try w.writeAll("LIT1");
        for (items) |item| try codec.put(w, item.amount);
    }
}

fn readLitter(r: *std.Io.Reader, items: []Litter, n: i64, now: u64) !void {
    for (items) |*item| {
        const saved = try codec.take(Scrap, r);
        if (saved.tick > now or saved.cell < 0 or saved.cell >= n * n) return error.InvalidLitter;
        item.* = .{ .cell = saved.cell, .tick = saved.tick };
    }
    if (r.bufferedLen() >= 4 and std.mem.eql(u8, try r.peek(4), "LIT1")) {
        r.toss(4);
        for (items) |*item| {
            item.amount = try codec.take(u16, r);
            if (item.amount == 0 or item.amount > 300) return error.InvalidLitter;
        }
    }
}

const books = @import("visitor_books.zig");
pub const Venue = books.Venue;

/// Transient counts. Rebuilt from the parties in admission order each tick.
pub const Load = struct {
    busy: u32 = 0,
    rooms: u32 = 0,
    waiting: u32 = 0,
    first: ?usize = null,
    door: i32 = -1,
    parties: u32 = 0,
};

/// Time and terms of the most recent one-second forecast. The credit
/// itself accrues every simulation step, including on a checkpoint tick.
pub const Admission = struct { tick: u64, cap: u32, rate: f64 };

pub const Visits = struct {
    forecast: ?Admission = null,
    purchases: @import("visitor_receipts.zig").Ledger = .{},
    transit: @import("visitor_transit.zig").History = .{},
    stats: Summary = .{},
    market: @import("../economy/marketing.zig").State = .{},
    feedback: @import("visitor_feedback.zig").Feedback = .{},
    outings: @import("visitor_outings.zig").State = .{},
    exhibits: @import("exhibits.zig").State = .{},
    passing: @import("visitor_passing.zig").History = .{},
    glances: @import("visitor_glances.zig").History = .{},
    exposure: @import("visitor_weather.zig").Exposure = .{},
    parties: std.ArrayList(Party) = .empty,
    litter: std.ArrayList(Litter) = .empty,
    venues: std.ArrayList(Venue) = .empty,
    books: books.State = .{},
    supplies: books.Supplies = .{},
    graph: Graph = .{},
    loads: std.ArrayList(Load) = .empty,
    reachable: std.ArrayList(i32) = .empty,
    revision: u64 = 0,

    pub fn deinit(self: *Visits, a: Allocator) void {
        self.outings.deinit(a);
        self.exhibits.deinit(a);
        self.passing.deinit(a);
        self.glances.deinit(a);
        self.exposure.deinit(a);
        self.feedback.deinit(a);
        self.purchases.deinit(a);
        self.transit.deinit(a);
        self.graph.deinit(a);
        self.parties.deinit(a);
        self.litter.deinit(a);
        self.venues.deinit(a);
        self.books.deinit(a);
        self.supplies.deinit(a);
        self.loads.deinit(a);
        self.reachable.deinit(a);
        self.* = .{};
    }
    pub fn modified(self: *const Visits) bool {
        return self.transit.samples.items.len != 0 or self.transit.last.items.len != 0 or self.forecast != null or self.exhibits.rows.items.len != 0 or self.market.known or self.stats.sequence != 0 or self.stats.credit != 0 or self.venues.items.len != 0 or self.supplies.rows.items.len != 0;
    }
    pub fn party(self: *const Visits, id: u32) ?*Party {
        var lo: usize = 0;
        var hi = self.parties.items.len;
        while (lo < hi) {
            const i = (lo + hi) / 2;
            if (self.parties.items[i].id == id) return &self.parties.items[i];
            if (self.parties.items[i].id < id) lo = i + 1 else hi = i;
        }
        return null;
    }
    pub fn count(self: *const Visits) u32 {
        return self.stats.admissions - self.stats.departures;
    }
    pub fn rooms(self: *const Visits) usize {
        var result: usize = 0;
        for (self.parties.items) |*p| result += p.rooms();
        return result;
    }
    pub fn rating(self: *const Visits) ?f64 {
        // The public rating is based on the last fifty guests as they leave.
        return if (self.stats.recent_count > 0) self.stats.recent_rating else null;
    }
    pub fn activeAt(self: *const Visits, lot: u32) bool {
        for (self.parties.items) |*p| {
            if (p.lodging == lot or ((p.phase == .serving or p.phase == .riding) and p.goal.lot == lot)) return true;
        }
        return false;
    }
    fn venueIndex(self: *const Visits, id: u32) usize {
        var lo: usize = 0;
        var hi = self.venues.items.len;
        while (lo < hi) {
            const i = (lo + hi) / 2;
            if (self.venues.items[i].id < id) lo = i + 1 else hi = i;
        }
        return lo;
    }
    pub fn receipts(self: *const Visits, id: u32) ?*const Venue {
        const i = self.venueIndex(id);
        return if (i < self.venues.items.len and self.venues.items[i].id == id) &self.venues.items[i] else null;
    }
    pub fn venue(self: *Visits, a: Allocator, id: u32) !*Venue {
        const index = self.venueIndex(id);
        if (index == self.venues.items.len or self.venues.items[index].id != id) {
            if (self.venues.items.len >= @import("../buildings/building_records.zig").limit) return error.BuildingLimit;
            try self.venues.insert(a, index, .{ .id = id });
        }
        return &self.venues.items[index];
    }
    pub fn eraseLot(self: *Visits, id: u32) void {
        self.books.erase(id);
        self.passing.eraseLot(self.parties.items, id);
        for (self.venues.items, 0..) |v, i| {
            if (v.id == id) {
                _ = self.venues.orderedRemove(i);
                break;
            }
        }
    }

    pub fn writeState(self: *const Visits, w: *std.Io.Writer) !void {
        try codec.put(w, self.stats);
        try codec.put(w, @as(u32, @intCast(self.parties.items.len)));
        for (self.parties.items) |p| try codec.put(w, p);
        try codec.put(w, @as(u16, @intCast(self.venues.items.len)));
        for (self.venues.items) |v| try codec.put(w, v);
        try writeLitter(w, self.litter.items);
        if (self.market.known) {
            try w.writeAll("MKT1");
            try codec.put(w, self.market);
        }
        if (self.forecast) |sample| {
            try w.writeAll("ARR1");
            try codec.put(w, sample);
        }
        try self.feedback.write(w);
        try self.exhibits.write(w);
        try self.books.write(w);
        try self.purchases.write(w);
        try self.transit.write(w);
        try self.passing.write(w, self.parties.items);
        try self.glances.write(w, self.parties.items);
        try self.supplies.write(w);
        try self.exposure.write(w);
    }

    pub fn restore(a: Allocator, bytes: []const u8, reg: *entities.Registry, batch: *GuestBatch, table: *const Table, ledger: *const Economy, data: *const Data, now: u64, revision: u64) !Visits {
        var result = Visits{};
        errdefer result.deinit(a);
        const active = reg.count(.guest);
        if (bytes.len == 0) {
            if (active != 0 or ledger.lifetime.income() != ledger.lifetime.get(.staff_rent)) return error.MissingGuestDecisions;
            return result;
        }
        var r = std.Io.Reader.fixed(bytes);
        const s = try codec.take(Summary, &r);
        if (s.admissions < s.departures or s.admissions - s.departures != active or active > max_guests or s.peak < active or s.peak > max_guests or s.peak > s.admissions or s.escorted > s.departures or
            s.parties > s.sequence or s.parties > s.admissions or !(s.credit >= 0 and s.credit <= 10000) or
            !(s.recent_rating >= 0 and s.recent_rating <= 1) or s.recent_count > 100 or !(s.departed_rating >= 0 and s.departed_rating <= @as(f64, @floatFromInt(s.departures))) or
            s.tickets != ledger.lifetime.get(.tickets) or s.spent +| s.tickets != ledger.lifetime.income() - @as(i64, @intCast(ledger.lifetime.get(.staff_rent)))) return error.InconsistentVisitTotals;
        result.stats = s;
        const party_count = try r.takeInt(u32, .little);
        if (party_count > active) return error.InvalidPartyCount;
        const used = try a.alloc(bool, batch.slots);
        defer a.free(used);
        @memset(used, false);
        try result.parties.ensureTotalCapacity(a, party_count);
        var occupied: [@import("../buildings/building_records.zig").limit]u16 = @splat(0);
        var total: usize = 0;
        var prev: u32 = 0;
        for (0..party_count) |_| {
            const p = try codec.take(Party, &r);
            if (p.id <= prev or p.id > s.sequence) return error.InvalidPartyOrder;
            try p.validate(reg, batch, table, data, now, revision, used);
            if (p.lodging != 0) {
                const i = table.index(p.lodging).?;
                occupied[i] += p.rooms();
                if (occupied[i] > table.rows.items[i].definition(data).rooms) return error.InvalidLodging;
            }
            result.parties.appendAssumeCapacity(p);
            prev = p.id;
            total += p.size;
        }
        if (total != active) return error.InvalidPartyCount;
        const venues = try r.takeInt(u16, .little);
        if (venues > table.rows.items.len) return error.InvalidVenueTotals;
        prev = 0;
        for (0..venues) |_| {
            const v = try codec.take(Venue, &r);
            if (v.id <= prev or table.get(v.id) == null or v.income > s.spent or v.uses > s.services) return error.InvalidVenueTotals;
            try v.check(ledger.day);
            try result.venues.append(a, v);
            prev = v.id;
        }
        const litter = try r.takeInt(u16, .little);
        if (litter > max_litter) return error.InvalidLitterCount;
        const n = park.world.get().map.n;
        try result.litter.resize(a, litter);
        try readLitter(&r, result.litter.items, n, now);
        if (r.bufferedLen() >= 4 and std.mem.eql(u8, try r.peek(4), "MKT1")) {
            r.toss(4);
            result.market = try codec.take(@import("../economy/marketing.zig").State, &r);
            if (!result.market.known) return error.InvalidMarketing;
            try result.market.validate(data, now);
        }
        if (r.bufferedLen() >= 4 and std.mem.eql(u8, try r.peek(4), "ARR1")) {
            r.toss(4);
            const sample = try codec.take(Admission, &r);
            if (sample.tick > now or sample.cap > max_guests or sample.rate < 0 or sample.rate > 10000) return error.InvalidArrivalForecast;
            result.forecast = sample;
        }
        try result.feedback.read(a, &r, used, now, s.departures);
        if (result.feedback.rating()) |recent| {
            if (result.stats.recent_count != result.feedback.count or result.stats.recent_rating != recent) return error.InvalidFeedback;
        }
        try result.exhibits.read(a, &r, now, revision);
        try result.books.read(a, &r, result.venues.items, table, data, now);
        if (result.books.rated_ticks != 0 and result.rating() == null) return error.InvalidFeedback;
        try result.purchases.read(a, &r, used, result.parties.items, data.species.len);
        try result.transit.read(a, &r, now, table.next_id);
        try result.passing.read(a, &r, result.parties.items, table, now);
        try result.glances.read(a, &r, result.parties.items, data.species.len);
        try result.supplies.read(a, &r, table.next_id);
        try result.exposure.read(a, &r, used);
        // Earlier checkpoints hid the whole party, including companions
        // waiting outside. Only repair an active sale after validating all
        // records. Vehicles and assisted clinic visits use their own rules.
        for (result.parties.items) |*p| {
            if (p.phase != .serving or p.goal.lot == 0 or p.served == 0) continue;
            for (p.people(), 0..) |person, i| {
                if (p.servedAt(i)) continue;
                const row = person.row(batch);
                const flags = g.int(row[g.FLAGS]);
                if (g.int(row[g.STATE]) != g.S_USE or flags & (g.IN_PARK | g.HIDDEN | g.DEAD) != g.IN_PARK | g.HIDDEN) continue;
                row[g.FLAGS] = @floatFromInt(flags & ~g.HIDDEN);
                reg.get(person.handle).?.visible = true;
            }
        }
        return result;
    }
};

test "litter saves keep single wrappers compatible, preserve partial sweeping and reject corrupt amounts" {
    const t = std.testing;
    var buf: [128]u8 = undefined;
    var w = std.Io.Writer.fixed(&buf);
    const item = Litter{ .cell = 280, .tick = 12 };
    try writeLitter(&w, &.{item});
    try t.expectEqual(14, w.buffered().len);
    try w.writeAll("MKT1");
    var r = std.Io.Reader.fixed(w.buffered());
    var result: [1]Litter = undefined;
    try t.expectEqual(1, try r.takeInt(u16, .little));
    try readLitter(&r, &result, 128, 12);
    try t.expectEqualDeep(item, result[0]);
    try t.expectEqualStrings("MKT1", try r.peek(4));

    w = std.Io.Writer.fixed(&buf);
    const pile = Litter{ .cell = 390, .tick = 19, .amount = 126 };
    try writeLitter(&w, &.{ item, pile });
    try w.writeAll("ARR1");
    r = std.Io.Reader.fixed(w.buffered());
    var restored: [2]Litter = undefined;
    try t.expectEqual(2, try r.takeInt(u16, .little));
    try readLitter(&r, &restored, 128, 20);
    try t.expectEqualDeep(pile, restored[1]);
    try t.expectEqualStrings("ARR1", try r.peek(4));
    buf[w.buffered().len - 5] = 0xff;
    r = std.Io.Reader.fixed(w.buffered()[2..]);
    try t.expectError(error.InvalidLitter, readLitter(&r, &restored, 128, 20));
}
