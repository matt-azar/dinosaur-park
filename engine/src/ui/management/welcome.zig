//! First visit to a new island. The world waits while the player reads
//! the brief or decides what to release, just as it does for a mission.
const std = @import("std");
const hud = @import("../hud/hud.zig");
const Simulation = @import("../../game/simulation/simulation.zig").Simulation;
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
        .stock, .full => try w.submit(.{ .wildlife = .{ .stock_island = if (choice == .full) @import("../../../data/rules.zig").ceiling else 0 } }),
        .empty => {},
    }
    ui.welcome = false;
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
    const x = @round((c.width - 536) / 2);
    const y = @round((c.height - 266) / 2);
    try c.plate(x, y, 536, 266);
    try c.title(x + 8, y + 14, "A nature reserve", 15, teal);
    try c.text(x + 8, y + 52, "No park, no guests and no money. The island belongs to the animals.", 9.8, 0x2b231d);
    const text = "Release dinosaurs from the Herbivores and Carnivores tabs. They form herds and packs, graze, hunt, fight their rivals, breed, grow old and die. The Livestock Feeder adds goats and pigs. Terrain shapes the ground, the water and the forest.";
    _ = try lines(c, x + 8, y + 102, text);
    try c.text(x + 8, y + 202, "The Reserve window shows how the numbers go.", 9.8, 0x2b231d);
    try c.button(x + 172, y + 228, 163, 30, "Stock the island for me", .{ .welcome = .stock }, false);
    try c.button(x + 343, y + 228, 185, 30, "Start with an empty island", .{ .welcome = .empty }, false);
}
