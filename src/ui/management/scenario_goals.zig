//! A private exercise may mix any of the shipping checks. Present the
//! actual measured values, even if the author retained a template brief.
const std = @import("std");
const clay = @import("../clay.zig");
const hud = @import("../hud/hud.zig");
const exercise = @import("../../game/missions/exercise.zig");
const details = @import("designs_ui.zig");
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const Condition = @import("../../game/missions/scenarios/criteria.zig").Condition;
const hz = @import("../../integration/clock.zig").HZ;
const Text = []const u8;
const print = std.fmt.bufPrint;
const per_page = 6;
const teal = 0x164c4a;
const ink = 0x392f23;
const green = 0x3d735d;
const danger = 0xa23721;

fn line(w: *const Sim, p: *const exercise.Progress, goal: Condition, buf: []u8) !Text {
    const st = &w.scenario;
    var a: [28]u8 = undefined;
    var b: [28]u8 = undefined;
    const sp = if (goal.species == .other) null else w.catalog.?.data().speciesById(@tagName(goal.species));
    const name: Text = if (sp) |v| v.name else "Dinosaur";
    return switch (goal.kind) {
        .money => print(buf, "Cash    {s} of {s}", .{ hud.dollars(&a, p.cash), hud.dollars(&b, goal.amount) }),
        .profit => if (p.day == 1) print(buf, "A day's operating profit of {s}    •    First result at closing", .{hud.dollars(&a, goal.amount)}) else print(buf, "Yesterday's operating profit    {s} of {s}", .{ hud.dollars(&a, p.profit), hud.dollars(&b, goal.amount) }),
        .rating => print(buf, "{d:.1} of {d:.1} stars    •    {d} reviews, minimum {d}", .{ p.stars, goal.stars, p.reviews, goal.amount }),
        .day => print(buf, "Reach day {d}    •    Now day {d}", .{ goal.amount, p.day }),
        .contained => print(buf, "Contain all animals    •    {d} loose and {d} in transit", .{ p.loose, p.carried }),
        .fences_whole => print(buf, "All fences intact    •    {d} gaps", .{p.gaps}),
        .bus_riders => print(buf, "Distinct bus riders    {d} of {d}", .{ st.riders, goal.amount }),
        .secure => print(buf, "Secure {s} with water    •    {s}", .{ name, switch (p.by_kind[@backingInt(goal.species)]) {
            .absent => @as(Text, "none on show"),
            .loose => "outside or in transit",
            .weak => "upgrade all fence sections",
            .dry => "add water",
            .secure => "secure",
        } }),
        .species_loose => print(buf, "{s} escapes", .{name}),
        .deaths => print(buf, "{d} guest deaths    •    {d} so far", .{ goal.amount, p.deaths }),
        .debt => print(buf, "Cash falls below {s}    •    Now {s}", .{ hud.dollars(&a, -@as(i64, goal.amount)), hud.dollars(&b, p.cash) }),
        .loose_time => print(buf, "A dinosaur stays loose over {d} s    •    {d} s so far", .{ goal.amount, st.loose / hz }),
    };
}

pub fn draw(c: hud.Canvas, w: *const Sim, x: f32, y: f32, width: f32) !void {
    const st = &w.scenario;
    const win = st.criteria(false);
    const loss = st.criteria(true);
    const hold = st.definition().hold;
    const p = exercise.progress(w);
    const count = win.count + loss.count;
    const pages = (count + per_page - 1) / per_page;
    const index = @min(c.ui.challenge.conditions, pages - 1);
    const start = index * per_page;
    var buf: [180]u8 = undefined;
    try c.rect(x, y, width, 1, 0xd1b47d);
    const heading = if (hold == 0) "Meet every goal" else try print(&buf, "Hold all goals together    {d} of {d} s", .{ st.hold / hz, hold });
    try c.text(x, y + 10, heading, 13, teal);
    if (pages > 1) {
        var nav: [4]clay.Rect = undefined;
        clay.row(.{ .x = x, .y = y + 5, .w = width, .h = 24 }, 6, &.{ 0, 52, 75, 62 }, &nav);
        try c.centered(nav[1].x, y + 11, nav[1].w, try print(&buf, "{d} / {d}", .{ index + 1, pages }), 11, ink);
        if (index > 0) try c.control(nav[2], "Previous", .{ .challenge = .{ .conditions = index - 1 } }, false);
        if (index + 1 < pages) try c.control(nav[3], "Next", .{ .challenge = .{ .conditions = index + 1 } }, false);
    }
    var rows: [per_page]clay.Rect = undefined;
    const heights: [per_page]f32 = @splat(18);
    clay.column(.{ .x = x, .y = y + 35, .w = width, .h = 18 * per_page }, 0, &heights, &rows);
    for (start..@min(start + per_page, count)) |i| {
        const fail = i >= win.count;
        const goal = if (fail) loss.items()[i - win.count] else win.items()[i];
        const met = p.meets(st, goal);
        const top = rows[i - start].y;
        const color: u32 = if (fail) danger else if (met) green else ink;
        try c.text(x, top, if (fail) "Lose if" else if (met) "Met" else "Goal", 11, color);
        try details.fit(c, x + 59, top, width - 59, try line(w, &p, goal, &buf), 12, color, .sans);
    }
}
