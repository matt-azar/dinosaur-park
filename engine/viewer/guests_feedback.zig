//! Structured guest reviews. A fresh departure changes the rating and
//! histogram immediately. Only a staffed survey updates the analysis.
const std = @import("std");
const hud = @import("hud.zig");
const Canvas = hud.Canvas;
const Body = @import("counsel.zig").Body;
const Sim = @import("../simulation.zig").Simulation;
const report = @import("../visitor_feedback.zig");
const mood = @import("../visitor_mood.zig");
const labels = @import("guests_labels.zig");
const Taste = @import("../visitor_arrivals.zig").Taste;
const dev = @import("development.zig");
const Text = []const u8;
const print = std.fmt.bufPrint;
const ink = 0x2b231d;
const dim = 0x635948;
const teal = 0x1e4a48;
const jade = 0x347568;
const warn = 0x844f1d;
const ochre = 0xb58031;
const red = 0x993f2c;
const sand = 0xd8c49a;

fn f(n: anytype) f32 {
    return @floatFromInt(n);
}
fn ratio(n: anytype, d: anytype) f64 {
    return @as(f64, @floatFromInt(n)) / @as(f64, @floatFromInt(@max(1, d)));
}
pub fn color(share: f64) u32 {
    return if (share >= 0.7) jade else if (share >= 0.4) ochre else red;
}
fn live(b: *const Body) bool {
    return b.c != null and b.c.?.window == null;
}

pub fn heading(b: *Body, msg: Text) !void {
    if (live(b)) {
        b.y += 7;
        if (b.visible(b.y, 22)) {
            var buf: [256]u8 = undefined;
            try dev.line(b.c.?, b.x, b.y + 5, b.w, std.ascii.upperString(&buf, msg), 8, teal);
        }
        b.y += 22;
        return;
    }
    b.y += 7;
    if (b.visible(b.y, 26)) {
        const c = b.c.?;
        try c.box(b.x, b.y, b.w, 25, 4, 0xe7d8b5);
        try c.text(b.x + 6, b.y + 7, msg, 10, teal);
    }
    b.y += 30;
}
fn star(c: Canvas, x: f32, y: f32, rgb: u32) !void {
    const pi = std.math.pi;
    for (0..10) |i| {
        const a = pi * 0.2 * f(i);
        const b = pi * 0.2 * f(i + 1);
        const r: f32 = if (i % 2 == 0) 8.5 else 4.25;
        const q: f32 = if (i % 2 == 0) 4.25 else 8.5;
        try c.tri(.{ x, y }, .{ x + r * @sin(a), y - r * @cos(a) }, .{ x + q * @sin(b), y - q * @cos(b) }, rgb);
    }
}
pub fn bar(b: *Body, msg: Text, split: f32, value: f64, caption: Text, rgb: u32) !void {
    const y = b.y;
    if (live(b)) {
        const c = b.c.?;
        const h: f32 = if (c.bodyWidth(msg, 10) > split - 7) 42 else 24;
        if (b.visible(y, h)) {
            var words = msg;
            const first = dev.wrap(c, &words, split - 7, 10);
            try dev.line(c, b.x, y + 6, split - 7, first, 10, ink);
            if (words.len > 0) try dev.line(c, b.x, y + 25, split - 7, words, 10, ink);
            const w = b.w - split - 48;
            try c.rect(b.x + split, y + (h - 12) / 2, w, 12, 0xd3c5a3);
            if (value > 0) try c.rect(b.x + split, y + (h - 12) / 2, w * @as(f32, @floatCast(@min(1, value))), 12, rgb);
            try dev.line(c, b.x + b.w - @min(45, c.bodyWidth(caption, 9)), y + (h - 9) / 2, 45, caption, 9, if (rgb == red) red else dev.dim);
        }
        b.y += h;
        return;
    }
    try b.paragraph(0, split - 7, msg, 10, 20, ink);
    const mid = y + (b.y - y) / 2;
    if (b.visible(mid - 8, 16)) {
        const c = b.c.?;
        const w = b.w - split - 55;
        try dev.progress(c, b.x + split, mid - 5, w, 10, value, rgb);
        const size: f32 = 10;
        const text_width = @import("font.zig").measure(caption, size, .sans);
        try c.text(b.x + b.w - text_width, mid - 6, caption, size, if (rgb == red) red else if (rgb == ochre) warn else teal);
    }
    b.y += 3;
}
pub fn parts(b: *Body, p: mood.Parts) !void {
    const fields = [_]Text{ "Just being here", "Dinosaurs", "Amenities", "Value", "Safety", "Weather", "Crowding", "Cleanliness", "Scenery" };
    const values = [_]f64{ 0.4, p.dinosaurs, p.amenities, p.value, p.safety, p.weather, p.crowding, p.cleanliness, p.scenery };
    var scale: f64 = 0;
    for (values) |v| scale = @max(scale, @abs(v));
    for (fields, values) |field, v| {
        var buf: [32]u8 = undefined;
        const shown: Text = if (@abs(v * 5) < 0.005) "0.00" else try print(&buf, "{s}{d:.2}", .{ if (v > 0) @as(Text, "+") else "", v * 5 });
        try bar(b, field, @min(150, b.w * 0.43), @abs(v) / scale, shown, if (v < 0) red else jade);
    }
}
fn hist(b: *Body, summary: *const report.Summary, rating: f64) !void {
    var buf: [192]u8 = undefined;
    const stars = rating * 5;
    if (live(b)) {
        if (b.visible(b.y, 45)) {
            const c = b.c.?;
            try c.text(b.x, b.y + 10, try print(&buf, "{d:.1}", .{stars}), 20, teal);
            for (0..5) |i| try star(c, b.x + 58 + f(i) * 19, b.y + 9, if (f(i) < @round(stars)) ochre else sand);
            try dev.line(c, b.x + 49, b.y + 25, b.w - 49, try print(&buf, "Park rating: the stars the last {d} guests to leave would give.", .{@min(50, summary.count)}), 9, dev.dim);
        }
        b.y += 45;
        const max = std.mem.max(u32, &summary.stars);
        for (0..5) |i| {
            const count = summary.stars[4 - i];
            var num: [12]u8 = undefined;
            try bar(b, try print(&buf, "{d} star{s}", .{ 5 - i, if (i == 4) @as(Text, "") else "s" }), 70, ratio(count, max), try print(&num, "{d}", .{count}), needColor(ratio(4 - i, 4)));
        }
        return;
    }
    if (b.visible(b.y, 36)) {
        const c = b.c.?;
        try c.title(b.x, b.y + 5, try print(&buf, "{d:.1}", .{stars}), 22, teal);
        for (0..5) |i| try star(c, b.x + 72 + f(i) * 19, b.y + 9, if (f(i) < @round(stars)) ochre else sand);
    }
    b.y += 17;
    try b.paragraph(63, b.w - 63, try print(&buf, "Park rating from the last {d} guests to leave.", .{@min(50, summary.count)}), 9, 18, dim);
    b.y += 8;
    const max = std.mem.max(u32, &summary.stars);
    for (0..5) |i| {
        const n = summary.stars[4 - i];
        var num: [12]u8 = undefined;
        try bar(b, try print(&buf, "{d} star{s}", .{ 5 - i, if (i == 4) @as(Text, "") else "s" }), 70, ratio(n, max), try print(&num, "{d}", .{n}), color(ratio(4 - i, 4)));
    }
}

fn advice(b: *Body, rep: *const report.Report) !void {
    const list = rep.advice();
    try heading(b, if (rep.staff >= 2) "Where stars are lost" else "The biggest reasons stars are lost");
    if (list.len == 0) {
        try b.text("Guests have nothing to complain about.", jade);
        return;
    }
    const count = if (rep.staff >= 2) list.len else @min(list.len, 2);
    const maximum = list.rows[0].stars;
    for (list.rows[0..count]) |item| {
        var buf: [32]u8 = undefined;
        try bar(b, item.problem.remedy(), b.w - @min(145, b.w * 0.36), item.stars / maximum, try print(&buf, "-{d:.1}", .{item.stars}), if (item.stars >= 0.4) red else ochre);
    }
}

fn reasons(b: *Body, summary: *const report.Summary) !void {
    try heading(b, "What guests are saying, by share of guests");
    const Entry = struct {
        thought: mood.Thought,
        n: u32,
        fn more(_: void, l: @This(), r: @This()) bool {
            return l.n > r.n;
        }
    };
    var rows: [std.enums.values(mood.Thought).len]Entry = undefined;
    var n: usize = 0;
    for (summary.thoughts, std.enums.values(mood.Thought)) |count, t| {
        if (count == 0) continue;
        rows[n] = .{ .thought = t, .n = count };
        n += 1;
    }
    std.mem.sort(Entry, rows[0..n], {}, Entry.more);
    for (rows[0..n]) |r| {
        var buf: [28]u8 = undefined;
        const msg = labels.remark(r.thought);
        const share = ratio(r.n, summary.count);
        try bar(b, msg.text, @min(318, b.w * 0.64), share, try print(&buf, "{d:.0}%", .{share * 100}), if (msg.good) jade else red);
    }
}

fn office(b: *Body, s: *const Sim, on_duty: bool) !void {
    const data = s.catalog.?.data();
    if (live(b)) {
        b.y += 24;
        if (on_duty) return dev.bodyText(b, "Guest Services is preparing its first report.", 10, 25, dev.dim);
        const existing = s.buildings.count(data, .guest_services, s.time.tick) > 0;
        if (!existing and s.buildings.count(data, .guest_services, std.math.maxInt(u64)) > 0) return dev.bodyText(b, "The Guest Services Office is still under construction.", 10, 25, dev.dim);
        const start = b.y;
        try dev.bodyText(b, if (existing) "Nobody works at your Guest Services Office: employ someone in the Staff window to find out why guests rate the park as they do." else "Build a Guest Services Office (Staff category) to see why guests rate the park as they do. Its staff survey guests and write a report here.", 10, 25, warn);
        if (b.visible(start, b.y - start)) {
            if (existing) {
                _ = b.c.?.area(b.x, start, b.w, b.y - start, .{ .key = 'j' });
            } else if (dev.nameOf(data.buildings, "guest_office")) |id| {
                _ = b.c.?.area(b.x, start, b.w, b.y - start, .{ .dev = .{ .show = id } });
            }
        }
        return;
    }
    b.y += 8;
    if (on_duty) return b.text("Guest Services is preparing its first report.", dim);
    if (s.buildings.count(data, .guest_services, s.time.tick) == 0) {
        if (s.buildings.count(data, .guest_services, std.math.maxInt(u64)) > 0)
            return b.text("The Guest Services Office is still under construction.", dim);
        try b.text("Guest Services staff survey guests and explain their ratings here.", warn);
        const kind = @import("../building_records.zig").typeIndex(data, "guest_office") catch return;
        const id = std.math.cast(u8, kind) orelse return;
        var buf: [56]u8 = undefined;
        if (b.visible(b.y, 30)) try b.c.?.button(b.x, b.y, @min(255, b.w), 30, try print(&buf, "Guest Services Office    ${d}", .{data.buildings[id].cost}), .{ .dev = .{ .show = id } }, false);
    } else {
        try b.text("No one is surveying guests right now. Check the Guest Services staffing and shifts.", warn);
        if (b.visible(b.y, 30)) try b.c.?.button(b.x, b.y, 150, 30, "Staff and shifts", .{ .key = 'j' }, false);
    }
    b.y += 36;
}

fn analysis(b: *Body, s: *const Sim, summary: *const report.Summary, rating: f64) !void {
    try hist(b, summary, rating);
    const surveys = @import("../services.zig").surveyors(s);
    const data = s.catalog.?.data();
    const latest = s.visits.feedback.report;
    if (!live(b)) try @import("overlay.zig").links(b, &.{ .needs, .guests, .viewing });
    if (surveys == 0 or latest == null) return office(b, s, surveys != 0);
    const rep = &latest.?;
    const stats = &rep.summary;
    if (stats.count == 0) {
        b.y += 8;
        try b.text("The next Guest Services report will include these guests.", dim);
        return;
    }
    try advice(b, rep);
    var buf: [196]u8 = undefined;
    if (stats.persons() > 0) {
        try heading(b, "Stars by what guests came for");
        for (stats.tastes, std.enums.values(Taste)) |t, kind| {
            if (t.count == 0) continue;
            var value: [30]u8 = undefined;
            const stars = t.stars();
            try bar(b, try print(&buf, "{s} ({d:.0}%)", .{ labels.many(kind), 100 * ratio(t.count, stats.persons()) }), @min(190, b.w * 0.5), stars / 5, try print(&value, "{d:.1}", .{stars}), color((stars - 1) / 4));
        }
    }
    try heading(b, "What makes up the average guest's stars");
    try parts(b, stats.parts);
    if (rep.staff >= 2) try reasons(b, stats);
    b.y += 8;
    const day = @import("../economy.zig").dayTicks(data);
    const minutes = 360 + rep.tick % day * 960 / day;
    if (live(b)) {
        try dev.bodyText(b, try print(&buf, "Report from Day {d}, {d:0>2}:{d:0>2}, by {d} member{s} of guest services staff (a new one about every {d:.0} hours).", .{ 1 + rep.tick / day, minutes / 60, minutes % 60, rep.staff, if (rep.staff == 1) @as(Text, "") else "s", 16 * ratio(rep.due - rep.tick, day) }), 9, 23, dev.dim);
        if (rep.staff < 2) try dev.bodyText(b, "A second employee adds every comment and complaint.", 9, 23, dev.dim);
        return;
    }
    try b.text(try print(&buf, "Report from Day {d}, {d:0>2}:{d:0>2}, by {d} guest services staff. Updated about every {d:.1} park hours.", .{ 1 + rep.tick / day, minutes / 60, minutes % 60, rep.staff, 16 * ratio(rep.due - rep.tick, day) }), dim);
    if (rep.staff < 2) try b.text("A second employee adds every comment and complaint.", dim);
}
pub fn draw(c: Canvas, s: *const Sim) !void {
    const reviews = &s.visits.feedback;
    const width = @min(576, @max(340, c.width - c.inset - 32));
    const frame = @import("guests.zig").frame;
    const rating = reviews.rating() orelse {
        try frame(c, 16, 64, width, 110, "Guest Feedback");
        try c.text(24, 111, "No guests have left yet. Their opinions will appear here.", 10, dim);
        if (c.window != null and s.visits.count() > 0) {
            try c.button(24, 136, 106, 30, "Guest list", .{ .key = 'g' }, false);
            try c.button(136, 136, 148, 30, "Unmet needs map", .{ .map_control = .{ .choose = .needs } }, false);
        }
        return;
    };
    const summary = reviews.summary();
    var size = Body{ .c = if (c.window == null) c else null, .w = width - 32 };
    try analysis(&size, s, &summary, rating);
    const height = @min(490, @max(166, c.height - 132), size.y + 54);
    try frame(c, 16, 64, width, height, "Guest Feedback");
    const top: f32 = if (c.window == null) 106 else 108;
    var b = try Body.scroll(c, 24, top, width - 16, height + 56 - top, size.y);
    try analysis(&b, s, &summary, rating);
}

pub fn needColor(v: f64) u32 {
    if (v < 0.25) return 0xa8432f;
    const a: u32 = if (v < 0.6) 0x704b30 else 0x1e4a48;
    const b: u32 = if (v < 0.6) 0xc68a2e else 0x3f7f6d;
    const t = if (v < 0.6) (v - 0.25) / 0.35 else (@min(1, v) - 0.6) / 0.4;
    var colorCode: u32 = 0;
    inline for (.{ 0, 8, 16 }) |shift| {
        const x: f64 = @floatFromInt((a >> shift) & 255);
        const y: f64 = @floatFromInt((b >> shift) & 255);
        colorCode |= @as(u32, @intFromFloat(@round(x + t * (y - x)))) << shift;
    }
    return colorCode;
}
