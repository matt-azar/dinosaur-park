//! Scan current party identities in admission order. Size and paint only
//! the visible rows. A large park never allocates a second guest roster.
const std = @import("std");
const clay = @import("../clay.zig");
const guest = @import("guests.zig");
const labels = @import("guests_labels.zig");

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
const row_height = 46;

fn label(c: Canvas, x: f32, y: f32, w: f32, t: Text, size: f32, color: u32) !void {
    try @import("development.zig").line(c, x, y, w, t, size, color);
}

// Compute the column boundaries once, using the actual scrolled width.
// The name and activity stay aligned with the headings at all scroll offsets.
fn columns(x: f32, w: f32) [4]clay.Rect {
    const compact = w < 440;
    var cells: [4]clay.Rect = undefined;
    const area = clay.Rect{ .x = x + 7, .w = w - 14, .h = row_height - 2 };
    if (compact) {
        var small: [3]clay.Rect = undefined;
        clay.row(area, 8, &.{ w * 0.37, 0, 44 }, &small);
        return .{ small[0], small[1], .{ .w = 0, .h = 0 }, small[2] };
    }
    clay.row(area, 8, &.{ w * 0.3, 0, 68, 48 }, &cells);
    return cells;
}

fn item(b: *Body, s: *Sim, p: *const records.Party, m: *const records.Person, odd: bool, cells: [4]clay.Rect) !void {
    const c = b.c.?;
    const y = b.y;
    const hot = c.area(b.x, y, b.w, row_height - 2, .{ .guests = .{ .select = .{ .party = p.id, .person = m.handle } } });
    if (hot or odd) {
        if (!hot and c.window == null) try c.shade(b.x, y, b.w, row_height - 2, 4, ink, 0.05) else try c.box(b.x, y, b.w, row_height - 2, 4, if (hot) teal else sand);
    }
    var who: [76]u8 = undefined;
    var state: [200]u8 = undefined;
    var buf: [88]u8 = undefined;
    const fg: u32 = if (hot) paper else ink;
    const sub: u32 = if (hot) paper else dim;
    const name, const activity, const spent, const rating = cells;
    try label(c, name.x, y + 6, name.w, try labels.name(s, p, m).full(&who), 11, fg);
    try label(c, name.x, y + 25, name.w, try print(&buf, "{s}, {s}", .{ labels.age(m), labels.taste(m.taste) }), 9.5, sub);
    try label(c, activity.x, y + 6, activity.w, try labels.state(s, p, &state), 10.75, fg);
    try label(c, activity.x, y + 25, activity.w, try print(&buf, "{s}   •   Party {d}", .{ labels.party(p), p.id }), 9.5, sub);
    if (spent.w > 0) {
        var dollars: [28]u8 = undefined;
        const amount = hud.dollars(&dollars, @as(i64, m.ticket) + m.spent);
        try label(c, spent.x + @max(0, spent.w - c.bodyWidth(amount, 11)), y + 16, spent.w, amount, 11, fg);
    }
    const opinion = @import("../../game/visitors/visitor_people.zig").opinion(s, p, m);
    const score = opinion.rating;
    const color: u32 = if (score >= 0.7) teal else if (score >= 0.4) 0x895514 else 0x983c2a;
    try c.box(rating.x, y + 8, rating.w, 28, 6, if (hot) paper else color);
    try c.centered(rating.x, y + 16, rating.w, try print(&buf, "{d:.1}", .{5 * score}), 11, if (hot) teal else paper);
}

fn filters(c: Canvas, area: clay.Rect) !void {
    const tabs = [_]Text{ "All", "Under 2 stars", "Tourists", "Resort", "Leaving" };
    var slots: [tabs.len]clay.Rect = undefined;
    if (area.w < 340)
        clay.row(area, 3, &.{ 30, 54, 63, 52, 0 }, &slots)
    else
        clay.row(area, 5, &.{ area.w * 0.12, area.w * 0.28, 0, 0, 0 }, &slots);
    for (std.enums.values(guest.Filter), tabs, slots) |filter, name, slot|
        try c.control(slot, name, .{ .guests = .{ .filter = filter } }, c.ui.guests.filter == filter);
}

pub fn draw(c: Canvas, s: *Sim) !void {
    const w = @min(576, @max(310, c.width - c.inset - 32));
    const h = @min(620, @max(252, c.height - 136));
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
    try c.button(x + w - 192, top + 8, 143, 30, "Guest Feedback", .feedback, false);
    var rows: [5]clay.Rect = undefined;
    clay.column(.{ .x = x + 10, .y = top + 44, .w = w - 20, .h = h - 52 }, 5, &.{ 22, 34, 23, 0, 20 }, &rows);
    const demand = @import("../../game/visitors/visitor_people.zig").report(s);
    const daily = all - staying;
    const total = try print(&buf, "{d} in the park    •    {d} of {d} day guests    •    {d} staying", .{ all, daily, demand.cap, staying });
    try label(c, rows[0].x, rows[0].y + 4, rows[0].w, total, 10.5, teal);
    try filters(c, rows[1]);
    const list = rows[3];
    var b = try Body.scroll(c, list.x, list.y, list.w, list.h, row_height * f(count));
    const fields = columns(b.x, b.w);
    const labels_y = rows[2].y + 7;
    try c.text(fields[0].x, labels_y, "Guest", 10, teal);
    try c.text(fields[1].x, labels_y, "Activity", 10, teal);
    if (fields[2].w > 0) try c.text(fields[2].x + fields[2].w - c.bodyWidth("Spent", 10), labels_y, "Spent", 10, teal);
    try c.centered(fields[3].x, labels_y, fields[3].w, "Stars", 10, teal);
    if (count == 0) {
        try b.text(if (all != 0) "No guests match this filter." else if (!s.buildings.open) "Open the park to welcome guests." else "No guests in the park yet.", dim);
    } else {
        var row: usize = 0;
        parties: for (s.visits.parties.items) |*p| {
            for (p.members[0..p.size]) |*m| {
                if (!match(s, p, m, c.ui.guests.filter)) continue;
                if (b.visible(b.y, row_height - 2)) try item(&b, s, p, m, row % 2 == 0, fields);
                b.y += row_height;
                row += 1;
                if (b.y >= b.hi) break :parties;
            }
        }
    }
    try label(c, rows[4].x + 2, rows[4].y + 4, rows[4].w - 4, try print(&buf, "{d} of {d} guests   •   {d} parties   •   Select a guest to follow them.", .{ count, all, s.visits.parties.items.len }), 10, dim);
}

test "guest list columns and filters stay aligned across compact and expanded layouts" {
    const t = std.testing;
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    var ui = hud.Ui{};
    const c = Canvas{ .ui = &ui, .mesh = &mesh, .width = 900, .height = 580, .inset = 152 };
    for ([_]f32{ 274, 439, 440, 540, 556 }) |w| {
        var left: f32 = 26;
        for (columns(left, w)) |col| {
            if (col.w == 0) continue;
            try t.expect(col.x >= left and col.x + col.w <= 26 + w);
            left = col.x + col.w;
        }
        mesh.clear();
        ui.used = 0;
        try filters(c, .{ .x = 26, .y = 126, .w = w, .h = 34 });
        try t.expectEqual(std.enums.values(guest.Filter).len, ui.used);
        left = 26 + c.inset;
        for (ui.hits[0..ui.used], std.enums.values(guest.Filter)) |hit, key| {
            try t.expectEqual(key, hit.action.guests.filter);
            const r = hit.rect;
            try t.expect(r.x >= left - 0.01 and r.w >= 30 and r.h >= 30);
            left = r.x + r.w;
        }
        try t.expectApproxEqAbs(c.inset + 26 + w, left, 0.01);
    }
}
