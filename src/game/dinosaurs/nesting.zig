//! The nesting season (Matt, 2026-12-23). Reptiles and birds of the seasonal
//! tropics time their eggs so that the young hatch into the new growth, and
//! take the rains as their cue. Here a female gets ready for her next clutch
//! fastest as the rains begin and hardly at all in the middle of the dry
//! months.
//!
//! The pace averages 1 over the year, so the season moves clutches and does
//! not take any away. There is no closed window to miss: a slow breeder that
//! isn't ready in time lays late, as she would in life.
const std = @import("std");
const rules = @import("content").rules;
const Batch = @import("dinos.zig").DinoBatch;
const reserve = @import("../survival/reserve.zig");
const Hz = @import("../../integration/clock.zig").HZ;

/// The day of the 24-day year when females get ready fastest. The rains
/// begin on day 0. Eggs take about two days, so most young hatch in the
/// first week of them.
const peak_day = 2.0;
/// The pace at the quietest time of the year, half a year from the peak.
const least = 0.1;

/// How long before the rains the first nests of the season appear.
const early = 4.0;

/// How fast she gets ready for her next clutch, beside the year's average:
/// 2.5 at the peak. At that pace even the quickest breeder's clutch has
/// hatched before she lays again.
pub fn pace(date: f64) f64 {
    const a = (date - peak_day) * std.math.tau / rules.days;
    // cos(a / 2) to the fourth power, scaled to an average of 1.
    return 1 + (1 - least) * (4 * @cos(a) + @cos(2 * a)) / 3;
}

/// The calendar a herd lives by. A reserve's day has a night, a park's not.
pub const Calendar = struct {
    /// Days since the start of the year in which the game began.
    date: f64,
    /// Days of a female's rest in one calendar day.
    rest: f64,

    pub fn of(b: *const Batch, tick: u64) Calendar {
        const light = b.kernel.tune.Game_DAY_LENGTH;
        const day = if (b.kernel.env.reserve) reserve.cycle_s(light) else light;
        return .{ .date = @as(f64, @floatFromInt(tick)) / (day * Hz), .rest = day / light };
    }

    pub fn now(self: Calendar) f64 {
        return pace(self.date);
    }

    /// Whether it is dry now and `days` from now reaches the season that
    /// opens shortly before the rains.
    pub fn untilRains(self: Calendar, days: f64) bool {
        const today = @mod(self.date, rules.days);
        const opens = rules.days - early;
        return today >= rules.days / 2 and today < opens and today + days >= opens;
    }

    /// Calendar days until she has rested for `days` more, at `vigor`.
    pub fn wait(self: Calendar, days: f64, vigor: f64) f64 {
        const step: f64 = 0.25;
        const each = step * self.rest * vigor;
        // The pace averages 1, so nothing waits longer than this.
        const most = days / (self.rest * vigor) + rules.days;
        var left = days;
        var waited: f64 = 0;
        while (left > 0 and waited < most) : (waited += step) {
            const gain = each * pace(self.date + waited + step / 2);
            if (gain >= left) return waited + step * left / gain;
            left -= gain;
        }
        return waited;
    }
};

test {
    _ = @import("nesting_test.zig");
}
