//! Scan current party identities in admission order. Size and paint only
//! the visible rows. A large park never allocates a second guest roster.
const std = @import("std");
const guest = @import("guests.zig");
const labels = @import("guests_labels.zig");
const feedback = @import("guests_feedback.zig");
const Body = @import("counsel.zig").Body;
const records = @import("../../game/visitors/visitor_records.zig");
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const hud = @import("../hud/hud.zig");
const Canvas = hud.Canvas;
const print = std.fmt.bufPrint;
const Text = []const u8;
const ink = 0x2b231d;
const teal = 0x1e4a48;
const dim = 0x635948;
const paper = 0xf3e7cb;
const sand = 0xe7d8b5;

fn f(n: anytype) f32 {
    return @floatFromInt(n);
}
fn match(s: *const Sim, p: *const records.Party, m: *const records.Person, filter: guest.Filter) bool {
    return switch (filter) {
        .all => true,
        .unhappy => @import("../../game/visitors/visitor_people.zig").opinion(s, p, m).rating < 0.4,
        .tourists => p.tourist or s.visits.feedback.note(m.handle.index).wealthy,
        .staying => p.lodging != 0,
        .leaving => p.exiting(),
    };
}
fn label(c: Canvas, x: f32, y: f32, w: f32, t: Text, color: u32) !void {
    const scale = @min(1, w / @max(1, c.bodyWidth(t, 10)));
    try c.text(x, y + 5 * (1 - scale), t, scale * 10, color);
}
fn item(b: *Body, s: *Sim, p: *const records.Party, m: *const records.Person, odd: bool) !void {
    const c = b.c.?;
    const x = b.x;
    const y = b.y;
    const w = b.w;
    const hot = c.area(x, y, w, 35, .{ .guests = .{ .select = .{ .party = p.id, .person = m.handle } } });
    if (hot or odd) {
        if (!hot and c.window == null) try c.shade(x, y, w, 35, 4, ink, 0.05) else try c.box(x, y, w, 35, 4, if (hot) teal else sand);
    }
    var who: [76]u8 = undefined;
    var state: [200]u8 = undefined;
    var buf: [88]u8 = undefined;
    const fg: u32 = if (hot) paper else ink;
    const sub: u32 = if (hot) paper else dim;
    const compact = w < 410;
    const name_w = w * (if (compact) @as(f32, 0.41) else 0.34);
    try label(c, x + 6, y + 4, name_w - 12, try labels.name(s, p, m).full(&who), fg);
    try label(c, x + 6, y + 20, name_w - 12, try print(&buf, "{s}, {s}", .{ labels.age(m), labels.taste(m.taste) }), sub);
    const arrived = x + name_w;
    const available = w - name_w - (if (compact) @as(f32, 56) else 136);
    try label(c, arrived, y + 4, available, try labels.state(s, p, &state), fg);
    try label(c, arrived, y + 20, available, try print(&buf, "{s}   •   Party {d}", .{ labels.party(p), p.id }), sub);
    if (!compact) {
        var dollars: [28]u8 = undefined;
        try label(c, x + w - 123, y + 12, 65, hud.dollars(&dollars, @as(i64, m.ticket) + m.spent, 65), fg);
    }
    // The party's last assessment can be minutes old. Use the same
    // read-only snapshot as the visitor card, even while paused.
    const opinion = @import("../../game/visitors/visitor_people.zig").opinion(s, p, m);
    const n = 5 * opinion.rating;
    const col = feedback.color(opinion.rating);
    try c.box(x + w - 49, y + 5, 43, 25, 7, if (hot) paper else col);
    try c.centered(x + w - 49, y + 11, 43, try print(&buf, "{d:.1}", .{n}), 11, if (hot) teal else paper);
}
fn filters(c: Canvas, x: f32, y: f32, w: f32) !void {
    const tabs = [_]Text{ "All", "Under 2 stars", "Tourists", "Resort", "Leaving" };
    const shares = [_]f32{ 0.13, 0.30, 0.20, 0.17, 0.20 };
    var left = x;
    for (std.enums.values(guest.Filter), tabs, shares) |filter, name, portion| {
        const space = portion * (w + 4);
        try c.button(left, y, space - 4, 30, name, .{ .guests = .{ .filter = filter } }, c.ui.guests.filter == filter);
        left += space;
    }
}
pub fn draw(c: Canvas, s: *Sim) !void {
    const w = @min(576, @max(310, c.width - 32));
    const h = @min(490, @max(252, c.height - 116));
    const x: f32 = 16;
    const top: f32 = 64;
    var buf: [128]u8 = undefined;
    const all = s.visits.count();
    var count: usize = 0;
    var staying: usize = 0;
    for (s.visits.parties.items) |*p| {
        if (p.lodging != 0) staying += p.size;
        for (p.members[0..p.size]) |*m| count += @intFromBool(match(s, p, m, c.ui.guests.filter));
    }
    try guest.frame(c, x, top, w, h, "Guests");
    if (c.window != null) try c.button(x + w - 189, top + 8, 143, 30, "Guest Feedback", .feedback, false);
    const demand = @import("../../game/visitors/visitor_people.zig").report(s);
    const daily = all - staying;
    const total = try print(&buf, "{d} in the park    •    {d} of {d} day guests    •    {d} staying", .{ all, daily, demand.cap, staying });
    try label(c, x + 10, top + 49, w - 20, total, teal);
    try filters(c, x + 10, top + 69, w - 20);
    const area = h - 160;
    const full = 36 * f(count);
    const row_w = w - 20 - if (full > area) @as(f32, 16) else 0;
    const flex = row_w < 410;
    const divider = if (flex) @as(f32, 0.41) else 0.34;
    const left = x + 10;
    try c.text(left + 6, top + 109, "Guest", 10, teal);
    try c.text(left + row_w * divider, top + 109, "Activity", 10, teal);
    if (!flex) try c.text(left + row_w - 123, top + 109, "Spent", 10, teal);
    try c.text(left + row_w - 44, top + 109, "Stars", 10, teal);
    var b = try Body.scroll(c, left, top + 129, w - 20, area, full);
    if (count == 0) {
        try b.text(if (all != 0) "No guests match this filter." else if (!s.buildings.open) "Open the park to welcome guests." else "No guests in the park yet.", dim);
    } else {
        var row: usize = 0;
        parties: for (s.visits.parties.items) |*p| {
            for (p.members[0..p.size]) |*m| {
                if (!match(s, p, m, c.ui.guests.filter)) continue;
                if (b.visible(b.y, 35)) try item(&b, s, p, m, row % 2 == 0);
                b.y += 36;
                row += 1;
                if (b.y >= b.hi) break :parties;
            }
        }
    }
    try label(c, x + 12, top + h - 22, w - 24, try print(&buf, "{d} of {d} guests   •   {d} parties   •   Select a guest to follow them.", .{ count, all, s.visits.parties.items.len }), dim);
}
