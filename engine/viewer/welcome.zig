//! First visit to a new island. The world waits while the player reads
//! the brief or decides what to release, just as it does for a mission.
const std = @import("std");
const hud = @import("hud.zig");
const Simulation = @import("../simulation.zig").Simulation;
const Canvas = hud.Canvas;
const Text = []const u8;
const teal = 0x1e4a48;
const dim = 0x6d5a42;

pub const Choice = enum { park, stock, empty, full };

pub fn accept(ui: *hud.Ui, w: *Simulation, choice: Choice) !void {
    if (!ui.welcome) return;
    if (w.isReserve() != (choice != .park)) return error.WrongIslandMode;
    switch (choice) {
        .park => if (w.progress.mode == .park) try w.submit(.{ .adviser = .review }),
        .stock, .full => try w.submit(.{ .wildlife = .{ .stock_island = if (choice == .full) @import("../data/rules.zig").ceiling else 0 } }),
        .empty => {},
    }
    ui.welcome = false;
    if (w.isReserve()) ui.panel = .reserve;
}

pub fn draw(c: Canvas, w: *const Simulation) !void {
    _ = c.area(0, 0, c.width, c.height, .block);
    if (w.isReserve()) return reserve(c);
    const x = @round((c.width - 660) / 2);
    const y = @round((c.height - 407) / 2);
    try c.plate(x, y, 660, 407);
    try c.title(x + 14, y + 12, "Welcome to your island", 22, teal);

    const text = x + 139;
    try c.picture(x + 14, y + 51, 110, "dave");
    try c.text(text, y + 51, "Dave, park manager", 12, dim);
    var money: [28]u8 = undefined;
    var buf: [400]u8 = undefined;
    const greeting = try std.fmt.bufPrint(&buf, "Morning, boss. I'm Dave. The investors have paid for Park Headquarters and the first Park Entrance. You've got {s} in the bank for the rest.", .{hud.dollars(&money, w.economy.?.cash, 220)});
    try c.paragraph(text, y + 74, 504, greeting, 4);
    const key = c.ui.settings.label(.advice);
    const opening = try std.fmt.bufPrint(&buf, "Start with Park Headquarters under Operations. The gates stay shut until we have an office and at least one dinosaur in an exhibit. Then we can build the entrance. Open Manager ({s}) to ask me a question or see my next suggestion.", .{key});
    try c.paragraph(text, y + 154, 504, opening, 4);

    try c.picture(x + 14, y + 247, 110, "paula");
    try c.text(text, y + 247, "Paula, head paleontologist", 12, dim);
    const study = if (w.progress.mode == .sandbox)
        "I'm Paula. All species and buildings are available in this sandbox. Give me a Hatchery and a fenced exhibit with fresh water. We'll choose the first egg in Dinosaurs."
    else
        "I'm Paula. I look after digs, studies and hatching. I've brought a complete Edmontosaurus genome. Build a Hatchery and fence an exhibit with fresh water. We'll choose the first egg in Dinosaurs. Dave can pass your questions along to me.";
    try c.paragraph(text, y + 270, 504, study, 4);
    try c.button(x + 504, y + 362, 142, 32, "Let's build a park", .{ .welcome = .park }, true);
}

fn reserve(c: Canvas) !void {
    const x = @round((c.width - 560) / 2);
    const y = @round((c.height - 267) / 2);
    try c.plate(x, y, 560, 267);
    try c.title(x + 14, y + 13, "A nature reserve", 22, teal);
    try c.paragraph(x + 14, y + 55, 532, "No guests or money here. This island belongs to the animals.", 2);
    try c.paragraph(x + 14, y + 92, 532, "Release dinosaurs from Herbivores and Carnivores. Watch them form herds and packs, feed, hunt, fight rivals and raise young. Use Terrain to shape their habitat and add goats and pigs with a Livestock Feeder.", 4);
    try c.paragraph(x + 14, y + 179, 532, "Open Reserve to see how each population changes.", 2);
    try c.button(x + 14, y + 219, 175, 34, "Stock the island for me", .{ .welcome = .stock }, true);
    try c.button(x + 197, y + 219, 200, 34, "Start with an empty island", .{ .welcome = .empty }, false);
    try c.button(x + 405, y + 219, 141, 34, "1,500 animals", .{ .welcome = .full }, false);
}
