//! The HQ computer opens the same live windows as the park dock. Keeping
//! the actions here also means nested links follow the ordinary park rules.
const std = @import("std");
const hud = @import("hud.zig");
const Simulation = @import("../simulation.zig").Simulation;
const medals = @import("../achievements.zig");
const Text = []const u8;
const print = std.fmt.bufPrint;
const teal = 0x1e4a48;
const ink = 0x2b231d;

pub const windows = [_]struct { Text, hud.Action }{
    .{ "Park & Tickets", .report },
    .{ "Park Manager", .advice },
    .{ "Finances", .{ .key = 'f' } },
    .{ "Staff", .{ .key = 'j' } },
    .{ "Marketing", .marketing },
    .{ "Guest Feedback", .feedback },
    .{ "Dinosaurs", .dinosaurs },
    .{ "Paleontology", .paleo },
    .{ "Engineering", .engineering },
    .{ "Objectives", .goals },
    .{ "Journal", .journal },
    .{ "Achievements", .{ .challenge = .{ .browse = .achievements } } },
    .{ "Notifications", .notices },
};

pub fn draw(c: hud.Canvas, s: *const Simulation) !void {
    const width = 552;
    const height = 448;
    const x = @floor((c.width - width) / 2);
    const y = @floor((c.height - height) / 2);
    _ = c.area(x, y, width, height, .block);
    try c.plate(x, y, width, height);
    try c.title(x + 22, y + 18, "Office Computer", 21, teal);
    try c.button(x + width - 88, y + 13, 68, 29, "Close", .close, false);

    const book = &s.economy.?;
    var cash: [28]u8 = undefined;
    var profit: [28]u8 = undefined;
    var stars: [28]u8 = undefined;
    var line: [160]u8 = undefined;
    const summary = try print(&line, "Day {d}    •    Cash {s}    •    Yesterday’s operating profit {s}", .{
        book.day, hud.dollars(&cash, book.cash, 112), hud.dollars(&profit, book.lastProfit(), 112),
    });
    const size = 13 * @min(1, (width - 44) / @import("font.zig").measure(summary, 13, .sans));
    try c.text(x + 22, y + 55, summary, size, ink);
    const rating = if (s.visits.rating()) |r| try print(&stars, "{d:.1}", .{5 * r}) else "not known yet";
    try c.text(x + 22, y + 78, try print(&line, "{d} guests in the park{s}    •    Rating {s}", .{
        s.visits.count(), if (s.buildings.open) @as(Text, "") else ", closed to new arrivals", rating,
    }), 13, ink);
    try c.text(x + 22, y + 101, try print(&line, "{d} of {d} achievements earned", .{ c.ui.awards.count(), medals.catalog.len }), 13, ink);

    for (windows, 0..) |entry, i| {
        const col: f32 = @floatFromInt(i % 2);
        const row: f32 = @floatFromInt(i / 2);
        try c.button(x + 22 + col * 258, y + 130 + row * 40, 250, 34, entry[0], entry[1], false);
    }
    try c.centered(x, y + height - 27, width, "Walk away or close this window to get up.", 12, teal);
}
