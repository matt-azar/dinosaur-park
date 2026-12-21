//! First visit to a new island. The world waits while the player reads
//! the brief or decides what to release, just as it does for a mission.
const std = @import("std");
const clay = @import("../clay.zig");
const Rect = clay.Rect;
const hud = @import("../hud/hud.zig");
const Simulation = @import("../../game/simulation/simulation.zig").Simulation;
const Canvas = hud.Canvas;
const Text = []const u8;
const teal = 0x1e4a48;

pub const Choice = enum { park, stock, empty, full };

pub fn accept(ui: *hud.Ui, w: *Simulation, choice: Choice) !void {
    if (!ui.welcome) return;
    if (w.isReserve() != (choice != .park)) return error.WrongIslandMode;
    switch (choice) {
        .park => if (w.progress.mode == .park) try w.submit(.{ .adviser = .review }),
        .stock, .full => try w.submit(.{ .wildlife = .{ .stock_island = if (choice == .full) @import("content").rules.ceiling else 0 } }),
        .empty => {},
    }
    ui.welcome = false;
}

pub fn draw(c: Canvas, w: *const Simulation) !void {
    _ = c.area(0, 0, c.width, c.height, .block);
    if (w.isReserve()) return reserve(c);
    const key = c.ui.settings.label(.advice);
    var money: [28]u8 = undefined;
    var intro: [480]u8 = undefined;
    var buf: [480]u8 = undefined;
    const greeting = try std.fmt.bufPrint(&intro, "Morning, boss. I'm Dave. I'll run the park with you and tell you what I'd do next, from today until the place runs itself. The investors have already paid for the bare essentials: the Park Headquarters and the Park Entrance cost you nothing. The rest comes out of the {s} they have put in the bank.", .{hud.dollars(&money, w.economy.?.cash)});
    const opening = try std.fmt.bufPrint(&buf, "They have one condition. The gates stay shut until there is something to see, so the entrance can't be built before we have an office and at least one dinosaur in an exhibit. Start with the Park Headquarters (Operations). I'll take you through it a step at a time, and you can ask me anything in the Manager window ({s}).", .{key});
    const study = if (w.progress.mode == .sandbox)
        "I'm Paula. All species and buildings are available in this sandbox. Give me a Hatchery and a fenced exhibit with fresh water. We'll choose the first egg in Dinosaurs."
    else
        "And I'm Paula. The dinosaurs are my side of things: digs, studies and hatching. I've brought one complete genome with me, Edmontosaurus, so give me a Hatchery and an enclosure and I'll have your first animal ready. If you have a question for me, ask Dave. He knows where to find me.";
    const width = @min(784, c.bounds().w - 28);
    const side: f32 = if (width < 698) 96 else 112;
    const measure = width - 36 - side - 16;
    const size: f32 = if (width < 698) 12 else 13;
    const one = height(c, greeting, measure, size);
    const two = height(c, opening, measure, size);
    const dave = @max(side, 23 + one + 10 + two);
    const paula = @max(side, 23 + height(c, study, measure, size));
    const paper = clay.anchor(c.bounds(), width, 36 + 3 * 15 + 30 + dave + paula + 36, .center, .center);
    try c.plate(paper.x, paper.y, paper.w, paper.h);
    var rows: [4]Rect = undefined;
    clay.column(paper.inset(18, 18), 15, &.{ 30, dave, paula, 36 }, &rows);
    try c.title(rows[0].x, rows[0].y + 3, "Welcome to your island", 22, teal);
    const manager = try speaker(c, rows[1], side, "dave", "Dave, park manager");
    try lines(c, manager.x, manager.y, measure, greeting, size);
    try lines(c, manager.x, manager.y + one + 10, measure, opening, size);
    const paleo = try speaker(c, rows[2], side, "paula", "Paula, head paleontologist");
    try lines(c, paleo.x, paleo.y, measure, study, size);
    try c.control(clay.anchor(rows[3], 170, 36, .end, .center), "Let's build a park", .{ .welcome = .park }, true);
}

fn speaker(c: Canvas, area: Rect, side: f32, portrait: Text, name: Text) !Rect {
    var pair: [2]Rect = undefined;
    clay.row(area, 16, &.{ side, 0 }, &pair);
    try c.picture(pair[0].x, pair[0].y, side, portrait);
    var block: [2]Rect = undefined;
    clay.column(pair[1], 5, &.{ 18, 0 }, &block);
    try c.text(block[0].x, block[0].y, name, 14, teal);
    return block[1];
}

fn height(c: Canvas, text: Text, w: f32, size: f32) f32 {
    var rest = text;
    var h: f32 = 0;
    while (rest.len != 0) : (h += size + 6) _ = @import("development.zig").wrap(c, &rest, w, size);
    return h;
}

fn lines(c: Canvas, x: f32, top: f32, w: f32, text: Text, size: f32) !void {
    var rest = text;
    var y = top;
    while (rest.len != 0) : (y += size + 6) {
        const row = @import("development.zig").wrap(c, &rest, w, size);
        try c.text(x, y, row, size, 0x2b231d);
    }
}

fn reserve(c: Canvas) !void {
    const intro = "No park, no guests and no money. The island belongs to the animals.";
    const text = "Release dinosaurs from the Herbivores and Carnivores tabs. They form herds and packs, graze, hunt, fight their rivals, breed, grow old and die. The Livestock Feeder adds goats and pigs. Terrain shapes the ground, the water and the forest.";
    const end = "The Reserve window shows how the numbers go.";
    const measure = @min(560, c.bounds().w - 64);
    const heights = [_]f32{ 30, height(c, intro, measure, 13), height(c, text, measure, 13), height(c, end, measure, 13), 36 };
    var total: f32 = 14 * (heights.len - 1) + 36;
    for (heights) |h| total += h;
    const paper = clay.anchor(c.bounds(), measure + 36, total, .center, .center);
    try c.plate(paper.x, paper.y, paper.w, paper.h);
    var rows: [heights.len]Rect = undefined;
    clay.column(paper.inset(18, 18), 14, &heights, &rows);
    try c.title(rows[0].x, rows[0].y + 3, "A nature reserve", 22, teal);
    for ([_]Text{ intro, text, end }, rows[1..4]) |words, r| try lines(c, r.x, r.y, r.w, words, 13);
    var actions: [2]Rect = undefined;
    clay.row(rows[4], 10, &.{ 0, 0 }, &actions);
    try c.control(actions[0], "Stock the island for me", .{ .welcome = .stock }, true);
    try c.control(actions[1], "Start with an empty island", .{ .welcome = .empty }, false);
}

test "Clay welcome keeps park and reserve choices on the smallest menu canvas" {
    const t = std.testing;
    var ui = hud.Ui{};
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    const c = Canvas{ .ui = &ui, .mesh = &mesh, .width = 716, .height = 660 };
    var sim: Simulation = undefined;
    sim.economy = .{ .cash = 1750000, .day = 1, .first = 1, .prices = undefined };
    for ([_]bool{ false, true }) |wild| {
        sim.progress = .{ .mode = if (wild) .reserve else .park };
        mesh.clear();
        ui.used = 0;
        try draw(c, &sim);
        var choices: usize = 0;
        for (ui.hits[0..ui.used]) |h| {
            const r = h.rect;
            try t.expect(r.x >= 0 and r.y >= 0 and r.x + r.w <= c.width and r.y + r.h <= c.height);
            if (h.action != .welcome) continue;
            try t.expectEqualDeep(h.action, ui.hit(r.x + r.w / 2, r.y + r.h / 2).?.action);
            choices += 1;
        }
        try t.expectEqual(if (wild) @as(usize, 2) else 1, choices);
    }
}
