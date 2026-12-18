//! Optional frame counters and one actionable hint after sustained slow play.
const std = @import("std");

pub const Stats = @import("../../presentation/rendering/types.zig").DrawStats;
const interval = 30 * std.time.ns_per_s;

pub const Watch = struct {
    advised: bool = false,
    frames: u64 = 0,
    elapsed: u64 = 0,
    sampling: bool = false,

    /// The interval belongs to the previous frame. Require both ends to
    /// be eligible to exclude time in a paused menu or another window.
    pub fn sample(self: *Watch, ns: u64, focused: bool, playing: bool, low: bool) ?u32 {
        if (self.advised) return null;
        const active = focused and playing and !low;
        defer self.sampling = active;
        if (!active or !self.sampling or ns == 0) return null;
        self.frames += 1;
        self.elapsed += ns;
        if (self.elapsed < interval) return null;
        const total = self.frames * std.time.ns_per_s;
        const duration = self.elapsed;
        self.frames = 0;
        self.elapsed = 0;
        if (total >= 40 * duration) return null;
        self.advised = true;
        return @intCast((total + duration / 2) / duration);
    }
};

test "slow play gives one suggestion after 30 focused seconds below 40 fps" {
    const t = std.testing;
    var watch = Watch{};
    const slow = std.time.ns_per_s / 25;
    for (0..900) |_| {
        try t.expectEqual(null, watch.sample(slow, true, false, false));
        try t.expectEqual(null, watch.sample(slow, false, true, false));
        try t.expectEqual(null, watch.sample(slow, true, true, true));
    }
    try t.expectEqual(null, watch.sample(interval * 2, true, true, false));
    for (0..1200) |_| try t.expectEqual(null, watch.sample(std.time.ns_per_s / 40, true, true, false));
    for (0..749) |_| try t.expectEqual(null, watch.sample(slow, true, true, false));
    try t.expectEqual(null, watch.sample(slow, false, true, false));
    try t.expectEqual(null, watch.sample(interval * 2, true, true, false));
    try t.expectEqual(25, watch.sample(slow, true, true, false).?);
    for (0..900) |_| try t.expectEqual(null, watch.sample(slow, true, true, false));
}

test "submitted draws count terrain runs, instance passes, post and HUD geometry" {
    const t = std.testing;
    var stats = Stats{};
    stats.add(0);
    stats.add(18);
    stats.add(12);
    stats.addModels(.{ .calls = 3, .submitted_triangles = 1250 });
    stats.add(3);
    stats.add(180);
    try t.expectEqual(7, stats.calls);
    try t.expectEqual(1321, stats.triangles);
}
