//! Marketing readouts shared by the window and Dave's answers.
const std = @import("std");
const market = @import("../economy/marketing.zig");
const Sim = @import("../simulation/simulation.zig").Simulation;
const Text = []const u8;

pub fn headline(s: *const Sim, item: market.News, buf: []u8) !Text {
    const name = if (item.item) |t| t.name(s.catalog.?.data()) else "Dinosaur";
    return switch (item.event) {
        .death => "Guest killed by a dinosaur at the island park",
        .mauled => "Visitor hurt in dinosaur attack",
        .loose_carnivore => try std.fmt.bufPrint(buf, "{s} breaks out of its enclosure", .{name}),
        .loose => try std.fmt.bufPrint(buf, "{s} wanders out among the visitors", .{name}),
        .giant => "Giant white tyrannosaur rampages through the park",
        .giant_down => "Park owner brings down the giant",
        .species => try std.fmt.bufPrint(buf, "First {s} goes on show", .{name}),
        .attraction => try std.fmt.bufPrint(buf, "New {s} opens at the dinosaur park", .{name}),
        .launch => try std.fmt.bufPrint(buf, "Crowds flock to the {s} launch", .{name}),
        .flop => try std.fmt.bufPrint(buf, "Big {s} launch a no-show", .{name}),
    };
}

pub const Mix = struct {
    visitors: u32 = 0,
    kids: u32 = 0,
    seniors: u32 = 0,
    wealthy: u32 = 0,
    pub fn share(m: Mix, n: u32) u32 {
        return (n * 100 + m.visitors / 2) / @max(1, m.visitors);
    }
};
pub fn mix(s: *const Sim) Mix {
    var m = Mix{};
    for (s.visits.parties.items) |*party| {
        if (party.lodging != 0) continue;
        for (party.members[0..party.size]) |member| {
            m.visitors += 1;
            m.kids += @intFromBool(member.age == .child);
            m.seniors += @intFromBool(member.age == .senior);
            m.wealthy += @intFromBool(s.visits.feedback.note(member.handle.index).wealthy);
        }
    }
    return m;
}

pub fn mostPopular(s: *const Sim) ?u16 {
    const m = &s.visits.market;
    var best: ?u16 = null;
    for (s.catalog.?.data().species, 0..) |_, i| {
        if (best != null and m.watching[i] <= m.watching[best.?]) continue;
        if (market.onShow(s, @intCast(i))) best = @intCast(i);
    }
    return best;
}

const List = @import("advisers.zig").List;

fn campaign(s: *const Sim, l: *List, audience: market.Audience, priority: u8, comptime reason: Text, args: anytype) void {
    const offer = market.audiences[@backingInt(audience)];
    const daily = market.price(offer, market.reach(s));
    const score: f64 = if (priority == 2) 3 else switch (audience) {
        .families => 0.5,
        .wealthy => 0.45,
        .thrill => 0.35,
        .seniors => 0.3,
        else => unreachable,
    };
    l.scored(.campaign, @backingInt(audience), priority, score, .{}, .{ .campaign = audience }, daily, reason ++ " Run a seven-day {s} campaign at ${d} a day, starting now.", args ++ .{ offer.name, daily });
}

fn announce(s: *const Sim, l: *List, i: u16) bool {
    const state = &s.visits.market;
    if (@import("../visitors/visitor_viewing.zig").has(state.shown, i)) return false;
    const target = market.Item{ .kind = .species, .index = i };
    market.checkOption(s, target) catch return false;
    l.scored(.launch, i, 1, 0.8, .{}, .{ .launch = i }, market.launch_cost, "The first {s} is on the way. Announce its launch for ${d}. Expect 50% more guests on day {d} if it's on display that morning. Missing the date costs ten reputation points.", .{ target.name(s.catalog.?.data()), market.launch_cost, s.economy.?.day + market.launch_lead });
    return true;
}

fn launch(s: *const Sim, l: *List) void {
    for (s.buildings.rows.items) |lot| {
        for (lot.eggs) |maybe| {
            const egg = maybe orelse continue;
            if (announce(s, l, egg.species)) return;
        }
    }
    for (s.buildings.waiting, 0..) |n, i| {
        if (n > 0 and announce(s, l, @intCast(i))) return;
    }
}

/// Manager._audience_fit distinguishes a single half-empty resort from
/// the park-wide vacancy rate used by the ordinary hotel promotion.
pub fn survey(s: *const Sim, l: *List) bool {
    const data = s.catalog.?.data();
    const book = &s.economy.?;
    const state = &s.visits.market;
    const now = s.time.tick;
    const guests = mix(s);
    const quiet = state.cost(now, 1) == 0;
    const low = state.reputation < 35 and quiet;
    const play = s.buildings.count(data, .play, now) > 0;
    var rooms: u32 = 0;
    var free: u32 = 0;
    var empty = false;
    var hunters: u32 = 0;
    if (low or guests.visitors >= 30) {
        for (s.buildings.rows.items, 0..) |lot, i| {
            if (lot.ready > now) continue;
            const beds = lot.definition(data).rooms;
            if (beds == 0) continue;
            var used: u32 = if (i < s.ops.reserved_rooms.len) s.ops.reserved_rooms[i] else 0;
            for (s.visits.parties.items) |*party| if (party.lodging == lot.id) {
                used += party.rooms();
            };
            const available = @as(u32, beds) -| used;
            rooms += beds;
            free += available;
            if (2 * available > beds) empty = true;
        }
        if (quiet) for (data.species, 0..) |def, i| {
            if (def.diet == .carnivore and market.onShow(s, @intCast(i))) hunters += 1;
        };
    }
    if (low) {
        const fit: market.Audience = if (empty) .wealthy else if (play or hunters == 0) .families else .thrill;
        var recent: ?market.News = null;
        for (state.press) |entry| {
            const news = entry orelse break;
            if (news.event.delta() < 0) recent = news;
        }
        var copy: [196]u8 = undefined;
        const loss = 100 * (1 - state.repFactor());
        if (recent) |news| {
            campaign(s, l, fit, 2, "Reputation fell to {d:.0} after “{s}”. That costs us {d:.0}% of our usual visitors.", .{ state.reputation, headline(s, news, &copy) catch "Bad press", loss });
        } else {
            campaign(s, l, fit, 2, "Reputation is down to {d:.0} and costing us {d:.0}% of our usual visitors. Advertising helps recover it.", .{ state.reputation, loss });
        }
    }
    if (guests.visitors >= 30) {
        if (play and !state.running(.families, now) and 100 * guests.kids < 22 * guests.visitors)
            campaign(s, l, .families, 0, "We have play areas but just {d}% of our {d} day guests are children.", .{ guests.share(guests.kids), guests.visitors });
        if (2 * free > rooms and !state.running(.wealthy, now))
            campaign(s, l, .wealthy, 0, "We have {d} empty hotel rooms out of {d}. Wealthier tourists are more likely to stay.", .{ free, rooms });
        if (quiet and hunters >= 2)
            campaign(s, l, .thrill, 0, "We have {d} carnivore species on show. Thrill-seekers come to see them.", .{hunters});
        if (book.prices.senior < 0.75 and !state.running(.seniors, now) and 10 * guests.seniors < guests.visitors)
            campaign(s, l, .seniors, 0, "Seniors pay {d:.0}% of the adult ticket but make up only {d}% of day guests.", .{ 100 * book.prices.senior, guests.share(guests.seniors) });
    }
    if (state.launch == null and book.cash >= market.launch_cost) launch(s, l);
    if (state.mascot == null and book.cash >= 2 * market.mascot_cost and @import("adviser_review.zig").building(s, "souvenir_shop") != null) {
        if (mostPopular(s)) |i| l.scored(.mascot, i, 0, 0.3, .{}, .{ .mascot = i }, market.mascot_cost, "{s} is our most watched species. Make it our mascot for ${d} to boost souvenir sales and word of mouth.", .{ data.species[i].name, market.mascot_cost });
    }
    for (l.items()) |*row| switch (row.issue) {
        .campaign, .mascot, .launch => return true,
        else => {},
    };
    return false;
}
