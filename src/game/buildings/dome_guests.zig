//! Guests standing in a viewing dome, as the animals outside the glass see
//! them. The dome hides its visitors from the guest rows, so the ordinary
//! crowd interest never finds them. Rebuilt from the parties every tick
//! before the animals decide, so it is never saved and a restored park
//! sees the same list on its first tick.
const std = @import("std");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const decks = @import("decks.zig");

/// One entry per occupied dome. More domes than this in one park only
/// lose the interest of the later ones.
pub const limit = 32;

pub const Spot = struct {
    x: f64,
    /// Eye height of a guest on the dome's floor.
    y: f64,
    z: f64,
    dome: u32,
};

pub const Watchers = struct {
    spots: [limit]Spot = undefined,
    len: usize = 0,

    pub fn items(w: *const Watchers) []const Spot {
        return w.spots[0..w.len];
    }

    fn has(w: *const Watchers, dome: u32) bool {
        for (w.items()) |s| if (s.dome == dome) return true;
        return false;
    }
};

/// Only guests on the floor count. A party still in the tunnel or on the
/// stairs cannot be seen from the exhibit.
pub fn refresh(s: *Simulation) void {
    s.dome_guests.len = 0;
    const data = if (s.catalog) |*c| c.data() else return;
    for (s.visits.parties.items) |*p| {
        if ((p.phase != .serving and p.phase != .riding) or p.goal.service != .view or p.goal.lot == 0) continue;
        const e = s.buildings.get(p.goal.lot) orelse continue;
        const deck = switch (e.definition(data).kind) {
            .dome => e,
            .dome_entrance => s.buildings.get(e.pair) orelse continue,
            else => continue,
        };
        if (deck.definition(data).kind != .dome or s.dome_guests.has(deck.id)) continue;
        if (s.dome_guests.len == limit) return;
        if (!decks.watching(s, p)) continue;
        const at = decks.Frame.init(s, deck).origin;
        s.dome_guests.spots[s.dome_guests.len] = .{ .x = at[0], .y = at[1] + decks.level(.dome).? + 1.6, .z = at[2], .dome = deck.id };
        s.dome_guests.len += 1;
    }
}

test "an empty park has no dome guests" {
    var w: Watchers = .{};
    try std.testing.expectEqual(@as(usize, 0), w.items().len);
    w.spots[0] = .{ .x = 1, .y = 2, .z = 3, .dome = 7 };
    w.len = 1;
    try std.testing.expect(w.has(7) and !w.has(8));
}
