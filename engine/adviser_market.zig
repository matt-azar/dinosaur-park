//! Marketing readouts shared by the window and Dave's answers.
const std = @import("std");
const market = @import("marketing.zig");
const Sim = @import("simulation.zig").Simulation;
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
        if (m.watching[i] <= 0 or (best != null and m.watching[i] <= m.watching[best.?])) continue;
        if (market.onShow(s, @intCast(i))) best = @intCast(i);
    }
    return best;
}
