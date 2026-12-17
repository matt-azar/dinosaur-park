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
    const x = @round((c.width - 662) / 2);
    const y = @round((c.height - 474) / 2);
    try c.plate(x, y, 662, 474);
    try c.title(x + 9, y + 14, "Welcome to your island", 16, teal);
    const key = c.ui.settings.label(.advice);
    var money: [28]u8 = undefined;
    var buf: [480]u8 = undefined;
    try c.picture(x + 8, y + 46, 112, "dave");
    const text = x + 134;
    try c.text(text, y + 51, "Dave, park manager", 8.75, dim);
    const greeting = try std.fmt.bufPrint(&buf, "Morning, boss. I'm Dave. I'll run the park with you and tell you what I'd do next, from today until the place runs itself. The investors have already paid for the bare essentials: the Park Headquarters and the Park Entrance cost you nothing. The rest comes out of the {s} they have put in the bank.", .{hud.dollars(&money, w.economy.?.cash, 220)});
    var next = try lines(c, text, y + 75, greeting);
    const opening = try std.fmt.bufPrint(&buf, "They have one condition. The gates stay shut until there is something to see, so the entrance can't be built before we have an office and at least one dinosaur in an exhibit. Start with the Park Headquarters (Operations). I'll take you through it a step at a time, and you can ask me anything in the Manager window ({s}).", .{key});
    next = try lines(c, text, next + 25, opening);
    try c.picture(x + 8, next + 5, 112, "paula");
    try c.text(text, next + 10, "Paula, head paleontologist", 8.75, dim);
    const study = if (w.progress.mode == .sandbox)
        "I'm Paula. All species and buildings are available in this sandbox. Give me a Hatchery and a fenced exhibit with fresh water. We'll choose the first egg in Dinosaurs."
    else
        "And I'm Paula. The dinosaurs are my side of things: digs, studies and hatching. I've brought one complete genome with me, Edmontosaurus, so give me a Hatchery and an enclosure and I'll have your first animal ready. If you have a question for me, ask Dave. He knows where to find me.";
    _ = try lines(c, text, next + 34, study);
    try c.button(x + 526, y + 436, 128, 30, "Let's build a park", .{ .welcome = .park }, true);
}

fn lines(c: Canvas, x: f32, top: f32, text: Text) !f32 {
    var rest = text;
    var y = top;
    while (rest.len > 0) : (y += 25) {
        const row = @import("development.zig").wrap(c, &rest, 520, 9.8);
        try c.text(x, y, row, 9.8, 0x2b231d);
    }
    return y;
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
