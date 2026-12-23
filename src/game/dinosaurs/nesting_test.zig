//! Clutches gather around the start of the rains, and none are lost to it.
const std = @import("std");
const t = std.testing;
const rules = @import("content").rules;
const nesting = @import("nesting.zig");
const Calendar = nesting.Calendar;
const eco = @import("ecology.zig");
const condition = @import("condition.zig");
const Scene = @import("life_test.zig").Scene;
const Hz = @import("../../integration/clock.zig").HZ;

test "nesting: the pace peaks as the rains begin and averages one" {
    var sum: f64 = 0;
    const steps = 2400;
    for (0..steps) |n| {
        const p = nesting.pace(rules.days * @as(f64, @floatFromInt(n)) / steps);
        try t.expect(p >= 0.0999 and p <= 2.5001);
        sum += p;
    }
    try t.expectApproxEqAbs(1, sum / steps, 1e-9);
    try t.expect(nesting.pace(0) > 2 and nesting.pace(rules.days - 2) > 1.4);
    try t.expect(nesting.pace(12) < 0.2 and nesting.pace(16) < 0.2);
    try t.expectApproxEqAbs(nesting.pace(3), nesting.pace(3 + rules.days), 1e-9);
}

test "nesting: most clutches come in the season, as many as without one" {
    // Females of every species with their rests out of step, over ten years
    // of a park and of a reserve.
    const years = 10;
    const females = 24;
    for (std.enums.values(eco.SpeciesId)) |species| for ([_]f64{ 1, 1.5 }) |rest| {
        const every = species.profile().every;
        var laid: usize = 0;
        var season: usize = 0;
        for (0..females) |f| {
            var rested = every * @as(f64, @floatFromInt(f)) / females;
            var since: f64 = 100;
            const step = 0.02;
            var day: f64 = 0;
            while (day < years * rules.days) : (day += step) {
                rested += step * rest * nesting.pace(day);
                since += step * rest;
                if (rested < every) continue;
                // Her last eggs have hatched.
                try t.expect(since > eco.incubation[1]);
                rested = 0;
                since = 0;
                laid += 1;
                // Half the year: from four days before the rains to day 8.
                season += @intFromBool(@mod(day + 4, rules.days) < 12);
            }
        }
        const without = females * years * rules.days * rest / every;
        try t.expectApproxEqRel(without, @as(f64, @floatFromInt(laid)), 0.05);
        try t.expect(season * 10 > laid * 8);
    };
}

test "nesting: the census follows the season and the forecast is right" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const i = (try p.founder("edmontosaurus", 40, 60, false)).index;
    _ = try p.founder("edmontosaurus", 43, 60, true);
    const light = b.kernel.tune.Game_DAY_LENGTH;
    const day = light + 240;
    var gained: [2]f64 = undefined;
    for ([_]f64{ 2, 14 }, &gained) |date, *g| {
        p.s.time.tick = @intFromFloat(date * day * Hz);
        b.plans[i].wild.breed_days = 1;
        try p.census();
        try t.expectEqual(.ready, b.plans[i].wild.breeding);
        g.* = b.plans[i].wild.breed_days - 1;
    }
    try t.expectApproxEqRel(25, gained[0] / gained[1], 1e-3);

    // From the dry months, count the days until she is rested.
    const start: f64 = 15;
    const tick: u64 = @intFromFloat(start * day * Hz);
    b.plans[i].wild.breed_days = 4;
    var left = b.plans[i].wild.kind.profile().every - 4;
    var waited: f64 = 0;
    while (left > 0) : (waited += 1 / day) left -= nesting.pace(start + waited) / light;
    try t.expect(waited > 3 and waited < 12);
    try t.expectApproxEqAbs(waited, condition.layDays(b, &b.plans[i], tick), 0.05);

    // The card names the rains only when she waits for them.
    try t.expect(Calendar.of(b, tick).untilRains(6));
    try t.expect(!Calendar.of(b, tick).untilRains(2));
    try t.expect(!(Calendar{ .date = 9, .rest = 1.5 }).untilRains(20));

    // A park's day has no night, so the same tick is later in its year.
    b.kernel.env.reserve = false;
    const park_days = Calendar.of(b, tick);
    try t.expectEqual(1, park_days.rest);
    try t.expectApproxEqAbs(start * day / light, park_days.date, 1e-9);
    try t.expectApproxEqAbs(rules.days, park_days.wait(rules.days, 1), 0.05);
}
