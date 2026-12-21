//! Campaigns, reputation and launch days. See scripts/marketing.gd.
//! The clock is the simulation's integer tick and all charges go to the
//! park's operating ledger. The viewer can use quote() before a purchase.
const std = @import("std");
const construction = @import("../buildings/construction.zig");
const economy = @import("economy.zig");
const arrivals = @import("../visitors/visitor_arrivals.zig");
const records = @import("../buildings/building_records.zig");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Data = @import("../../integration/catalog.zig").Data;
const HZ = @import("../../integration/clock.zig").HZ;
const Text = []const u8;

pub const Audience = enum { families, thrill, nature, learners, seniors, wealthy };
pub const AudienceInfo = struct { id: Audience, name: Text, cost: u32, draw: f64 };
pub const audiences = [_]AudienceInfo{
    .{ .id = .families, .name = "Families", .cost = 1500, .draw = 0.18 },
    .{ .id = .thrill, .name = "Thrill-seekers", .cost = 1500, .draw = 0.18 },
    .{ .id = .nature, .name = "Nature lovers", .cost = 1000, .draw = 0.12 },
    .{ .id = .learners, .name = "Learners", .cost = 1000, .draw = 0.12 },
    .{ .id = .seniors, .name = "Seniors", .cost = 1000, .draw = 0.12 },
    .{ .id = .wealthy, .name = "The wealthy", .cost = 2500, .draw = 0.12 },
};
comptime {
    if (audiences.len != std.enums.values(Audience).len) @compileError("Every audience needs one campaign offer");
    for (audiences, 0..) |offer, i| {
        if (@backingInt(offer.id) != i) @compileError("Wrong campaign index for " ++ @tagName(offer.id));
    }
}

/// A day of a campaign at a given reach.
pub fn price(a: AudienceInfo, scale: f64) u32 {
    return @intFromFloat(@round(@as(f64, @floatFromInt(a.cost)) * @max(1, scale)));
}

/// Campaigns cost more as the park's audience grows: the listed price up to
/// $20,000 of ticket sales a day, then in proportion to yesterday's sales.
/// A campaign adds a share of the crowd, so a large park pays for a larger
/// one (economy tuning, 2026-12-21).
pub fn reach(s: *const Simulation) f64 {
    const e = s.economy orelse return 1;
    const days = e.history.rows();
    if (days.len == 0) return 1;
    const sold: f64 = @floatFromInt(days[days.len - 1].totals.get(.tickets));
    return @max(1, sold / 20_000);
}

pub const durations = [_]u8{ 3, 7, 14 };
pub const launch_cost = 6000;
pub const launch_lead = 3;
pub const mascot_cost = 7500;
pub const Target = enum { species, building };
pub const Campaign = struct { audience: Audience, days: u8 };
pub const Announcement = struct { kind: Target, key: Text };

pub const Request = union(enum) {
    campaign: Campaign,
    stop: Audience,
    launch: Announcement,
    mascot: Text,

    pub fn validate(self: Request) !void {
        switch (self) {
            .campaign => |c| if (std.mem.findScalar(u8, &durations, c.days) == null) return error.InvalidCampaignDuration,
            .launch => |l| if (!@import("content").research.validId(l.key)) return error.InvalidLaunch,
            .mascot => |key| if (!@import("content").research.validId(key)) return error.UnknownSpecies,
            .stop => {},
        }
    }
};

const Run = struct {
    start: u64,
    end: u64,

    pub fn strength(run: Run, tick: u64, day: u64) f64 {
        const days = @as(f64, @floatFromInt(day));
        const elapsed: f64 = @floatFromInt(tick -| run.start);
        const fade: f64 = @floatFromInt(tick -| run.end);
        // Paid days carry the effect. It fades within a day of the end
        // (three days until 2026-12-21, which made short runs free).
        return @min(1.0, 2 * elapsed / days) * @max(0.0, 1 - fade / days);
    }
};

pub const LaunchResult = enum { announced, on, flop };
pub const Item = struct {
    kind: Target,
    index: u16,

    pub fn id(self: Item, data: *const Data) Text {
        return switch (self.kind) {
            .species => data.species[self.index].id,
            .building => data.buildings[self.index].id,
        };
    }
    pub fn name(self: Item, data: *const Data) Text {
        return switch (self.kind) {
            .species => data.species[self.index].name,
            .building => data.buildings[self.index].name,
        };
    }
    fn valid(self: Item, data: *const Data) bool {
        return switch (self.kind) {
            .species => self.index < data.species.len,
            .building => self.index < data.buildings.len and launchable(data, self.index),
        };
    }
    pub fn ready(self: Item, s: *const Simulation) bool {
        switch (self.kind) {
            .species => return onShow(s, self.index),
            .building => {
                for (s.buildings.rows.items) |lot| if (lot.kind == self.index and lot.ready <= s.time.tick and !lot.broken) return true;
                return false;
            },
        }
    }
};
pub const Launch = struct { item: Item, day: u64, result: LaunchResult = .announced };

pub fn launchable(data: *const Data, index: u16) bool {
    const b = &data.buildings[index];
    if (b.hidden) return false;
    return switch (b.kind) {
        .viewing, .tower, .dome, .attraction, .tour, .play, .resort => true,
        else => false,
    };
}

pub fn onShow(s: *const Simulation, species: u16) bool {
    const herd = &s.population.?.herd;
    const data = s.catalog.?.data();
    for (herd.kernel.d_live, 0..) |live, i| {
        if (live != 0 and arrivals.speciesIndex(data, herd.plans[i].growth) == species and @import("../visitors/exhibits.zig").onDisplay(s, i)) return true;
    }
    return false;
}

/// The attraction type must be unlocked and new to the park. A species
/// can be announced as soon as the lab can supply its egg.
pub fn checkOption(s: *const Simulation, target: Item) !void {
    const data = try construction.definitions(s);
    if (!target.valid(data)) return error.InvalidLaunch;
    switch (target.kind) {
        .species => {
            if (s.research) |*state| try state.canHatch(data, target.index);
            if (onShow(s, target.index)) return error.AlreadyOnShow;
        },
        .building => {
            if (s.research) |*state| try state.checkUnlock(data, target.id(data));
            for (s.buildings.rows.items) |lot| if (lot.kind == target.index) return error.AlreadyBuilt;
        },
    }
}

pub const Headline = enum {
    death,
    mauled,
    loose_carnivore,
    loose,
    giant,
    giant_down,
    species,
    attraction,
    launch,
    flop,
    pub fn delta(self: Headline) i8 {
        return switch (self) {
            .death => -15,
            .mauled => -5,
            .loose_carnivore => -6,
            .loose => -2,
            .giant => -4,
            .giant_down, .launch => 10,
            .species => 8,
            .attraction => 3,
            .flop => -10,
        };
    }
};
pub const News = struct { day: u64, event: Headline, item: ?Item = null };

pub const State = struct {
    known: bool = false,
    queued: ?u8 = null,
    target: f64 = 50,
    watching: [256]f64 = @splat(0),
    displayed: [4]u64 = @splat(0),
    reputation: f64 = 50,
    campaigns: [audiences.len]?Run = @splat(null),
    mascot: ?u16 = null,
    mascot_rep: f64 = 0,
    launch: ?Launch = null,
    shown: [4]u64 = @splat(0),
    opened: [8]u64 = @splat(0),
    press: [30]?News = @splat(null),

    pub fn running(self: *const State, a: Audience, tick: u64) bool {
        const c = self.campaigns[@backingInt(a)] orelse return false;
        return tick < c.end;
    }
    pub fn strength(self: *const State, a: Audience, tick: u64, day: u64) f64 {
        const c = self.campaigns[@backingInt(a)] orelse return 0;
        return c.strength(tick, day);
    }
    /// Today's campaign bill at the park's `reach`.
    pub fn cost(self: *const State, tick: u64, scale: f64) u32 {
        var total: u32 = 0;
        for (audiences) |a| if (self.running(a.id, tick)) {
            total += price(a, scale);
        };
        return total;
    }
    pub fn daysLeft(self: *const State, a: Audience, tick: u64, day: u64) u64 {
        const c = self.campaigns[@backingInt(a)] orelse return 0;
        return (c.end -| tick + day - 1) / day;
    }
    pub fn flopped(self: *const State) bool {
        return self.launch != null and self.launch.?.result == .flop;
    }
    pub fn ratingWord(self: *const State) Text {
        if (self.reputation < 25) return "Poor";
        if (self.reputation < 42) return "Mixed";
        if (self.reputation < 60) return "Fair";
        if (self.reputation < 78) return "Good";
        return "Excellent";
    }
    pub fn repFactor(self: *const State) f64 {
        return 0.8 + self.reputation * 0.004;
    }
    pub fn launchFactor(self: *const State) f64 {
        const l = self.launch orelse return 1;
        return switch (l.result) {
            .announced => 1,
            .on => 1.5,
            .flop => 1,
        };
    }
    pub fn campaignDraw(self: *const State, tick: u64, day: u64) f64 {
        var added: f64 = 0;
        for (audiences) |a| added += a.draw * self.strength(a.id, tick, day);
        return added;
    }
    pub fn mascotPull(self: *const State) f64 {
        const selected = self.mascot orelse return 0;
        if (!@import("../visitors/visitor_viewing.zig").has(self.displayed, selected)) return 0;
        var peak: f64 = 0;
        for (self.watching, 0..) |weight, i| if (@import("../visitors/visitor_viewing.zig").has(self.displayed, @intCast(i))) {
            peak = @max(peak, weight);
        };
        return if (peak > 0) self.watching[selected] / peak else 0.5;
    }

    pub fn soldSouvenir(self: *State) void {
        if (self.mascot == null) return;
        const add = @min(2 - self.mascot_rep, 0.05 * self.mascotPull());
        self.mascot_rep += add;
        self.reputation = @min(100, self.reputation + add);
    }

    pub fn validate(self: *const State, data: *const Data, tick: u64) !void {
        if (self.queued) |idx| if (idx >= arrivals.kinds.len) return error.InvalidPartyKind;
        if (!(self.target >= 10 and self.target <= 90)) return error.InvalidReputation;
        for (self.watching, 0..) |n, i| if (n < 0 or n > 1e12 or (i >= data.species.len and n != 0)) return error.InvalidExhibitWatch;
        const days = economy.dayTicks(data);
        const today = tick / days + 1;
        if (!(self.reputation >= 0 and self.reputation <= 100 and self.mascot_rep >= 0 and self.mascot_rep <= 2)) return error.InvalidReputation;
        if (self.mascot) |m| if (m >= data.species.len) return error.UnknownSpecies;
        if (self.launch) |l| {
            if (!l.item.valid(data) or l.day < today or l.day > today + launch_lead or (l.day == today) == (l.result == .announced)) return error.InvalidLaunch;
        }
        for (self.campaigns) |maybe| if (maybe) |c| {
            if (c.start > tick or c.end < c.start or c.end - c.start > 14 * days or tick -| c.end > 4 * days) return error.InvalidCampaign;
        };
        var previous: u64 = 0;
        for (self.press) |maybe| {
            const n = maybe orelse {
                previous = std.math.maxInt(u64);
                continue;
            };
            if (n.day < previous or n.day == 0 or n.day > today) return error.InvalidHeadline;
            if (n.item) |item| if (!item.valid(data)) return error.InvalidHeadline;
            previous = n.day;
        }
    }
};

pub fn billboardDraw(n: usize) f64 {
    return 0.12 * (1 - @exp(-@as(f64, @floatFromInt(n)) / 3));
}

pub fn drawFactor(s: *const Simulation) f64 {
    if (s.isReserve()) return 1;
    const data = s.catalog.?.data();
    const m = &s.visits.market;
    const billboards = billboardDraw(s.buildings.count(data, .billboard, s.time.tick));
    return (1 + m.campaignDraw(s.time.tick, economy.dayTicks(data)) + billboards) * m.repFactor() * m.launchFactor();
}

pub const Quote = struct { cost: u32, id: Text, item: ?Item = null };
pub fn quote(s: *const Simulation, r: Request) !Quote {
    try r.validate();
    if (s.isReserve()) return error.MarketingUnavailable;
    const data = try construction.definitions(s);
    const m = &s.visits.market;
    const now = s.time.tick;
    const offer: Quote = switch (r) {
        .campaign => |c| blk: {
            if (m.running(c.audience, now)) return error.CampaignRunning;
            if (!s.buildings.open) return error.ParkClosed;
            break :blk .{ .cost = price(audiences[@backingInt(c.audience)], reach(s)), .id = @tagName(c.audience) };
        },
        .stop => |a| blk: {
            if (!m.running(a, now)) return error.NoCampaign;
            break :blk .{ .cost = 0, .id = @tagName(a) };
        },
        .launch => |l| blk: {
            if (m.launch != null) return error.LaunchPending;
            if (!s.buildings.open) return error.ParkClosed;
            const item = Item{ .kind = l.kind, .index = switch (l.kind) {
                .species => @intCast(try @import("../dinosaurs/hatch.zig").speciesIndex(data, l.key)),
                .building => try records.typeIndex(data, l.key),
            } };
            try checkOption(s, item);
            break :blk .{ .cost = launch_cost, .id = item.id(data), .item = item };
        },
        .mascot => |id| blk: {
            const i: u16 = @intCast(try @import("../dinosaurs/hatch.zig").speciesIndex(data, id));
            if (m.mascot == i) return error.AlreadyMascot;
            if (!onShow(s, i)) return error.NotOnShow;
            break :blk .{ .cost = mascot_cost, .id = data.species[i].id, .item = .{ .kind = .species, .index = i } };
        },
    };
    if (offer.cost != 0 and s.economy.?.cash < offer.cost) return error.InsufficientFunds;
    try s.economy.?.check(.{ .category = .marketing, .amount = offer.cost });
    return offer;
}

pub fn apply(s: *Simulation, r: Request, command: u64) !Text {
    const offer = try quote(s, r);
    const m = &s.visits.market;
    const tick = s.time.tick;
    m.known = true;
    switch (r) {
        .campaign => |c| m.campaigns[@backingInt(c.audience)] = .{ .start = tick, .end = tick + economy.dayTicks(s.catalog.?.data()) * c.days },
        .stop => |a| m.campaigns[@backingInt(a)].?.end = tick,
        .launch => m.launch = .{ .item = offer.item.?, .day = s.economy.?.day + launch_lead },
        .mascot => m.mascot = offer.item.?.index,
    }
    s.economy.?.record(.{ .category = .marketing, .amount = offer.cost }, &s.events, tick, command);
    return offer.id;
}

pub fn headline(s: *Simulation, event: Headline, item: ?Item) void {
    const m = &s.visits.market;
    m.known = true;
    m.reputation = std.math.clamp(m.reputation + @as(f64, @floatFromInt(event.delta())), 0, 100);
    const last = m.press.len - 1;
    var at: usize = 0;
    while (at <= last and m.press[at] != null) at += 1;
    if (at > last) {
        std.mem.copyForwards(?News, m.press[0..last], m.press[1..]);
        at = last;
    }
    m.press[at] = .{ .day = s.economy.?.day, .event = event, .item = item };
    s.events.emit(.{ .tick = s.time.tick, .kind = .headline, .detail = @tagName(event), .value = event.delta() });
}

fn morning(s: *Simulation, days: u64, unpaid: *[audiences.len]u32) !void {
    const m = &s.visits.market;
    const now = s.time.tick;
    m.mascot_rep = 0;
    const scale = reach(s);
    for (&m.campaigns, audiences) |*maybe, a| {
        const c = maybe.* orelse continue;
        if (now >= c.end) {
            if (now - c.end >= 3 * days) maybe.* = null;
            continue;
        }
        if (now == c.start) continue;
        const bill = price(a, scale);
        const line = economy.Line{ .category = .marketing, .amount = bill };
        if (s.economy.?.cash < bill) {
            maybe.*.?.end = now;
            unpaid[@backingInt(a.id)] = bill;
            continue;
        }
        try s.economy.?.check(line);
        s.economy.?.record(line, &s.events, now, 0);
    }
    if (m.launch) |*l| {
        if (s.economy.?.day > l.day) {
            m.launch = null;
        } else if (s.economy.?.day == l.day) {
            const ready = l.item.ready(s);
            l.result = if (ready) .on else .flop;
            headline(s, if (ready) .launch else .flop, l.item);
        }
    }
}

fn watch(s: *Simulation) void {
    const m = &s.visits.market;
    const data = s.catalog.?.data();
    const herd = &s.population.?.herd;
    // Rebuild mascot popularity from the same weighted looks as display cards.
    m.watching = @splat(0);
    var n: usize = 0;
    m.displayed = @splat(0);
    for (herd.kernel.d_live, 0..) |live, i| {
        if (live == 0 or !@import("../visitors/exhibits.zig").onDisplay(s, i)) continue;
        const species = arrivals.speciesIndex(data, herd.plans[i].growth) orelse continue;
        _ = @import("../visitors/visitor_viewing.zig").mark(&m.displayed, species);
        if (s.visits.exhibits.watch(i, @intFromFloat(herd.kernel.dinoRow(i).number))) |obs| m.watching[species] += obs.total[0];
        if (@import("../visitors/visitor_viewing.zig").mark(&m.shown, species)) headline(s, .species, .{ .kind = .species, .index = species });
    }
    for (m.displayed) |word| n += @popCount(word);
    var boards: usize = 0;
    for (s.buildings.rows.items) |lot| {
        if (lot.ready > s.time.tick) continue;
        if (lot.definition(data).kind == .billboard) boards += 1;
        if (!launchable(data, lot.kind)) continue;
        const mask = @as(u64, 1) << @intCast(lot.kind % 64);
        const word = &m.opened[lot.kind / 64];
        if (word.* & mask != 0) continue;
        word.* |= mask;
        headline(s, .attraction, .{ .kind = .building, .index = lot.kind });
    }
    // Guest opinions enter as the same normalized 0..1 quantity as demand.
    const reviews = if (s.visits.stats.recent_count > 0) 6 * (5 * s.visits.stats.recent_rating - 3) else 0;
    m.target = std.math.clamp(50 + reviews + 1.5 * @as(f64, @floatFromInt(@min(10, n))) + @as(f64, @floatFromInt(@min(5, boards))), 10, 90);
    m.known = true;
}

pub fn advance(s: *Simulation) !void {
    if (s.isReserve()) return;
    const now = s.time.tick;
    const days = economy.dayTicks(s.catalog.?.data());
    const market = &s.visits.market;
    @import("../visitors/visitor_viewing.zig").witness(s);
    var unpaid: [audiences.len]u32 = @splat(0);
    if (now % days == 0) {
        try @import("../visitors/visitor_books.zig").close(s);
        try morning(s, days, &unpaid);
    }
    if (now % HZ == 0 and (market.known or s.buildings.open or s.population.?.herd.slots > 0 or s.buildings.rows.items.len > 0)) watch(s);
    const dt = 1 / @as(f64, @floatFromInt(days));
    market.reputation += (market.target - market.reputation) * @import("park").timers.easeSmall(0.2 * dt);
    for (market.campaigns, audiences) |maybe, a| if (maybe) |c| {
        market.reputation = @min(100, market.reputation + 3 * dt * c.strength(now, days));
        if (c.end == now) s.events.emit(.{ .tick = now, .kind = .campaign_ended, .detail = @tagName(a.id), .value = unpaid[@backingInt(a.id)] });
    };
}

pub fn inspect(s: *const Simulation, d: arrivals.Demand, out: *std.Io.Writer) !void {
    const data = s.catalog.?.data();
    const m = &s.visits.market;
    const now = s.time.tick;
    const day = economy.dayTicks(data);
    try out.print("DEMAND attraction={d:.3} plain={d:.2} ease={d:.4} price={d:.4} fair={d:.0} reviews={d:.4} marketing={d:.4} weather={d:.4}\n", .{
        d.attraction, d.plain, d.ease, d.price_factor, d.fair_fee, d.review_factor, d.market_factor, d.storm_factor,
    });
    try out.print("MARKETING reputation={d:.2} target={d:.2} rating={s} daily={d} campaigns={d:.3} billboards={d:.3} launch={d:.3} mascot={s} pull={d:.3}\n", .{
        m.reputation,                                             m.target,       m.ratingWord(), m.cost(now, reach(s)), m.campaignDraw(now, day), billboardDraw(s.buildings.count(data, .billboard, now)), m.launchFactor(),
        if (m.mascot) |index| data.species[index].id else "none", m.mascotPull(),
    });
    for (m.campaigns, audiences) |maybe, a| if (maybe) |c| {
        try out.print("CAMPAIGN audience={s} running={} left={d} strength={d:.4} cost={d} start={d} end={d}\n", .{
            @tagName(a.id), now < c.end, m.daysLeft(a.id, now, day), c.strength(now, day), price(a, reach(s)), c.start, c.end,
        });
    };
    if (m.launch) |l| try out.print("LAUNCH day={d} kind={s} key={s} status={s} ready={}\n", .{
        l.day, @tagName(l.item.kind), l.item.id(data), @tagName(l.result), l.item.ready(s),
    });
    for (m.press) |maybe| if (maybe) |n| {
        try out.print("PRESS day={d} story={s} change={d} key={s}\n", .{
            n.day, @tagName(n.event), n.event.delta(), if (n.item) |i| i.id(data) else "none",
        });
    };
}
