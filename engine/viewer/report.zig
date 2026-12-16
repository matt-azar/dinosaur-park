//! Calendar and opening requirements for a generated park. The advisers
//! supply the same next action as their overview cards.
const std = @import("std");
const print = std.fmt.bufPrint;
const hud = @import("hud.zig");
const advice = @import("advice.zig");
const Simulation = @import("../simulation.zig").Simulation;
const weather = @import("../weather.zig");
const teal = 0x1e4a48;
const ink = 0x2b231d;
const sand = 0xd8c49a;
const rust = 0xa8432f;
const paper = 0xf3e7cb;
const Text = []const u8;

const Calendar = struct {
    sky: weather.State,
    minutes: u64,

    fn read(w: *Simulation) Calendar {
        const day = @import("../economy.zig").dayTicks(w.catalog.?.data());
        return .{
            .sky = weather.at(w.input.seed, w.time.tick, w.time.alpha(), day),
            .minutes = 360 + 960 * (w.time.tick % day) / day,
        };
    }
};

pub fn clock(c: hud.Canvas, w: *Simulation, x: f32, y: f32, width: f32) !void {
    const now = Calendar.read(w);
    const sky = now.sky;
    var buf: [120]u8 = undefined;
    try c.centered(x, y + 6, width, try print(&buf, "Day {d}, {s} season  {d:0>2}:{d:0>2}  {s}{s}", .{
        w.economy.?.day,                       if (sky.wet) @as(Text, "wet") else "dry",
        now.minutes / 60,                      now.minutes % 60,
        (sky.warning orelse sky.kind).label(), if (sky.warning != null) " soon" else "",
    }), 12, if (sky.warning != null or sky.kind == .severe) rust else ink);
}

fn row(c: hud.Canvas, x: f32, y: f32, title: Text, value: Text, good: bool) !void {
    try c.text(x, y, title, 13, ink);
    try c.box(x + 172, y - 4, 116, 24, 5, if (good) 0xd2debd else 0xf2cf9f);
    try c.centered(x + 172, y + 1, 116, value, 12, if (good) teal else rust);
}

pub fn draw(c: hud.Canvas, w: *Simulation) !void {
    const book = if (w.economy) |*b| b else return;
    const date = Calendar.read(w);
    const s = advice.Survey.read(w, w.catalog.?.data());
    const x = @floor((c.width - 698) * 0.5) + 23;
    const y = @max(86, @floor((c.height - 374) * 0.5));
    var buf: [120]u8 = undefined;
    try c.plate(x - 23, y, 698, 374);
    try c.title(x, y + 20, "Park report", 22, teal);
    try c.centered(x + 177, y + 26, 392, try print(&buf, "Day {d}    {d:0>2}:{d:0>2}    {s} season {d}/12    {s}{s}", .{
        book.day,                                        date.minutes / 60,                             date.minutes % 60, date.sky.season(), date.sky.day,
        (date.sky.warning orelse date.sky.kind).label(), if (date.sky.warning != null) " soon" else "",
    }), 13, ink);
    try c.button(x + 582, y + 15, 70, 33, "Close", .close, false);
    try c.rect(x, y + 61, 652, 1, sand);
    try c.title(x, y + 78, if (w.buildings.open) "Open to guests" else "Opening checklist", 17, teal);
    try row(c, x, y + 117, "Headquarters", if (s.hq_ready) "Ready" else if (s.hq) "Building" else "Needed", s.hq_ready);
    try row(c, x, y + 150, "On exhibit", if (s.exhibited > 0) try print(&buf, "{d}", .{s.exhibited}) else if (s.egg != null) "Incubating" else "Needed", s.exhibited > 0);
    try row(c, x, y + 183, "Entrance", if (s.gate_ready) "Ready" else if (s.gate) "Building" else "Needed", s.gate_ready);
    try c.rect(x + 323, y + 76, 1, 137, sand);
    const right = x + 360;
    try c.title(right, y + 78, "Attendance", 17, teal);
    try row(c, right, y + 117, "Now / peak today", try print(&buf, "{d} / {d}", .{ w.visits.count(), @max(w.visits.count(), book.peak) }), true);
    try row(c, right, y + 150, "Admissions", try print(&buf, "{d}", .{w.visits.stats.admissions}), true);
    const rating = w.visits.rating();
    try row(c, right, y + 183, if (w.visits.count() == 0) "Recent rating" else "Guest rating", if (rating) |v| try print(&buf, "{d:.2} / 5", .{v * 5}) else "No ratings", true);
    try c.rect(x, y + 222, 652, 1, sand);
    const care = s.hq_ready and !s.gate and s.exhibited == 0;
    const next = if (care) try advice.paula(w, s, 0, &buf) else try advice.dave(w, s, 0, &buf);
    try c.picture(x, y + 234, 56, if (care) "paula" else "dave");
    try c.paragraph(x + 71, y + 242, 390, next.message, 3);
    try c.button(x + 484, y + 242, 168, 38, next.label, next.action, true);
    try c.button(x, y + 313, 150, 38, "Finances", .{ .key = 'f' }, false);
    try c.button(x + 166, y + 313, 150, 38, "Guests", .{ .key = 'g' }, false);
    try c.button(x + 332, y + 313, 150, 38, "Advice", .advice, false);
    try c.button(x + 498, y + 313, 154, 38, if (w.buildings.open) "Close park" else "Open park", .gate, false);
}

pub fn feedback(c: hud.Canvas, w: *Simulation) !void {
    const x = (c.width - 480) / 2;
    const y = (c.height - 386) / 2;
    var buf: [96]u8 = undefined;
    try c.plate(x, y, 480, 386);
    try c.title(x + 23, y + 20, "Guest feedback", 20, teal);
    try c.button(x + 382, y + 16, 78, 32, "Close", .close, false);
    const total = w.visits.count();
    const rating = w.visits.rating();
    try c.text(x + 25, y + 73, if (rating) |r| try print(&buf, "{s}    {d:.2} / 5", .{ if (total == 0) @as(Text, "Recent guests") else "Current guests", r * 5 }) else "Waiting for the first rating", 15, teal);
    var histogram: [6]u32 = @splat(0);
    for (w.visits.parties.items) |p| {
        for (p.members[0..p.size]) |m| histogram[@intFromFloat(@round(5 * m.rating))] += 1;
    }
    for (0..6) |i| {
        const count = histogram[5 - i];
        const top = y + 118 + @as(f32, @floatFromInt(i)) * 32;
        try c.text(x + 25, top, try print(&buf, "{d} / 5", .{5 - i}), 12, ink);
        try c.box(x + 89, top, 289, 14, 5, sand);
        if (count > 0) try c.rect(x + 89, top, 289 * @as(f32, @floatFromInt(count)) / @as(f32, @floatFromInt(total)), 14, if (i >= 4) rust else teal);
        try c.centered(x + 382, top, 72, try print(&buf, "{d}", .{count}), 12, ink);
    }
    try c.text(x + 25, y + 339, try print(&buf, "{d} guests in the park", .{total}), 13, ink);
    try c.button(x + 285, y + 327, 173, 37, "Meet guests", .{ .key = 'g' }, true);
}

pub fn dinosaurs(c: hud.Canvas, w: *Simulation) !void {
    const pop = &w.population.?;
    const reg = &pop.registry;
    const x = @floor((c.width - 566) / 2);
    const y = @floor((c.height - 408) / 2);
    try c.plate(x, y, 566, 408);
    try c.title(x + 23, y + 20, "Dinosaurs", 20, teal);
    try c.button(x + 291, y + 15, 156, 33, "Hatch an egg", .hatch, true);
    try c.button(x + 457, y + 15, 88, 33, "Close", .close, false);
    try c.text(x + 23, y + 69, "Animal", 12, ink);
    for ([_]Text{ "Health", "Food", "Water" }, 0..) |s, i| try c.centered(x + 241 + @as(f32, @floatFromInt(i)) * 73, y + 69, 69, s, 11, teal);
    var n: usize = 0;
    var buf: [120]u8 = undefined;
    for (0..reg.slots(.dinosaur)) |i| {
        const h = reg.handle(.dinosaur, i) orelse continue;
        const entity = reg.get(h) orelse continue;
        if (!entity.visible or entity.vehicle != null) continue;
        n += 1;
        if (n <= c.ui.scroll or n > c.ui.scroll + 7) continue;
        const d = pop.herd.kernel.dinoRow(i);
        const model = @import("../hatch.zig").modelOf(pop.herd.plans[i].growth);
        var name: Text = "Dinosaur";
        for (w.catalog.?.data().species) |sp| {
            if (std.mem.eql(u8, sp.model, model orelse "")) {
                name = sp.name;
                break;
            }
        }
        const yy = y + 91 + @as(f32, @floatFromInt(n - c.ui.scroll - 1)) * 37;
        if (n % 2 == 1) try c.box(x + 17, yy, 532, 34, 4, 0xfff7e1);
        try c.centered(x + 19, yy + 10, 213, try print(&buf, "{s}  #{d:.0}", .{ name, d.number }), 12, ink);
        for ([_]f64{ d.health, 1 - d.hunger, 1 - d.thirst }, 0..) |fraction, j| {
            const xx = x + 245 + @as(f32, @floatFromInt(j)) * 73;
            try c.box(xx, yy + 11, 60, 12, 4, sand);
            const fill: f32 = @floatCast(std.math.clamp(fraction, 0, 1));
            if (fill > 0) try c.box(xx, yy + 11, 60 * fill, 12, @min(4, 30 * fill), if (fill < 0.25) rust else teal);
        }
        try c.button(x + 468, yy + 2, 76, 29, "Follow", .{ .animal = i }, false);
    }
    if (n == 0) try c.centered(x, y + 176, 566, "Build a hatchery and fence an exhibit to get started.", 13, teal);
    c.ui.animal_count = n;
    c.ui.scroll = @min(c.ui.scroll, n -| 7);
    if (c.ui.scroll > 0) try c.button(x + 20, y + 360, 100, 30, "Previous", .{ .scroll = -7 }, false);
    if (c.ui.scroll + 7 < n) try c.button(x + 445, y + 360, 100, 30, "Next", .{ .scroll = 7 }, false);
    try c.centered(x + 125, y + 370, 316, try print(&buf, "{d} visible animals", .{n}), 12, ink);
}
