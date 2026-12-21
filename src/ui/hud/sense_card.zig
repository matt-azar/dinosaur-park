//! What a played animal knows of the animal, carcass or nest it inspected
//! (`game/player/played_sense.zig`), beside its own plate. The inspect key
//! opens it and closes it, and walking away closes it. Beside a female
//! ready to mate the key inspects first and then mates (Matt asked for both
//! on E, 2026-12-20 and 2026-12-21). Kept in the interface, never saved.
const std = @import("std");
const clay = @import("../clay.zig");
const field = @import("camp_hud.zig");
const Canvas = @import("hud.zig").Canvas;
const Simulation = @import("../../game/simulation/simulation.zig").Simulation;
const played = @import("../../game/player/played_animal.zig");
const sense = @import("../../game/player/played_sense.zig");
const Text = []const u8;

const gold = 0xf4c764;
const warm = 0xffffec;
const sage = 0xbdd7cc;
const alarm = 0xffb399;
const width: f32 = 290;

pub const State = struct {
    open: ?sense.Target = null,

    fn shows(self: *const State, t: sense.Target) bool {
        return self.open != null and std.meta.eql(self.open.?, t);
    }
};

/// What the inspect key does now.
pub const Press = union(enum) { inspect: sense.Target, mate: played.Partner, close, none };

pub fn press(st: *const State, s: *const Simulation) Press {
    if (sense.focus(s)) |t| if (!st.shows(t)) return .{ .inspect = t };
    if (played.partner(s)) |p| return .{ .mate = p };
    return if (st.open != null) .close else .none;
}

/// The prompt over the plate: only what the key opens or starts.
pub fn prompt(c: Canvas, s: *const Simulation, buf: []u8) ?Text {
    const key = c.ui.settings.label(.inspect);
    return switch (press(&c.ui.sense, s)) {
        .inspect => std.fmt.bufPrint(buf, "{s}: inspect", .{key}) catch null,
        .mate => |p| blk: {
            var name: [96]u8 = undefined;
            break :blk std.fmt.bufPrint(buf, "{s}: mate with {s}", .{ key, played.partnerName(s, p, &name) }) catch null;
        },
        .close, .none => null,
    };
}

/// `plate`: the played animal's own. The card stands beside it, or above
/// it (`clear` over the prompts) where the map leaves no room.
pub fn draw(c: Canvas, s: *const Simulation, plate: clay.Rect, clear: f32) !void {
    const st = &c.ui.sense;
    const t = st.open orelse return;
    if (!sense.near(s, t)) {
        st.open = null;
        return;
    }
    const card = sense.read(s, t) orelse {
        st.open = null;
        return;
    };
    const height = 52 + 17 * @as(f32, @floatFromInt(card.used)) + @as(f32, if (card.used == 0) 0 else 5);
    const beside = plate.x + plate.w + 8;
    const fits = beside + width <= field.rightEdge(c, s);
    const x = if (fits) beside else plate.x;
    const y = if (fits) plate.y + plate.h - height else plate.y - clear - height - 6;
    try field.plate(c, x, y, width, height);
    try c.line(x + 10, y + 9, width - 20, card.title, 14, switch (card.tone) {
        .plain => warm,
        .kin => gold,
        .danger => alarm,
    });
    try c.line(x + 10, y + 31, width - 20, card.kind(), 12, warm);
    for (card.notes(), 0..) |line, i|
        try c.line(x + 10, y + 54 + 17 * @as(f32, @floatFromInt(i)), width - 20, line, 12, sage);
}

test "inspect key: opens the card, closes it, and beside a ready female inspects before it mates" {
    const t = std.testing;
    const sdl = @import("sdl");
    const mission = @import("../../presentation/mission.zig");
    const Scene = @import("../../game/dinosaurs/life_test.zig").Scene;
    var p = try Scene.init(true);
    defer p.deinit();
    const s = &p.s;
    const b = &s.population.?.herd;
    const male = try p.founder("triceratops", 60, 60, true);
    const female = try p.founder("triceratops", 61, 60, false);
    try p.census();
    const k = b.kernel;
    const m = k.dinoRow(male.index);
    const f = k.dinoRow(female.index);
    f.x = m.x + 3;
    f.z = m.z;
    k.buildIndex();
    const hen = &b.plans[female.index].wild;
    hen.breed_days = 0;
    try s.submit(.{ .animal = .{ .take = .{ .dinosaur = male } } });
    played.inputOf(s).yaw = std.math.pi / 2.0;
    var ui = @import("hud.zig").Ui{};
    var keys = mission.Controls{};
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    const c = Canvas{ .ui = &ui, .mesh = &mesh, .width = 1280, .height = 720 };
    var buf: [128]u8 = undefined;
    try t.expectEqualStrings("E: inspect", prompt(c, s, &buf).?);
    try keys.key(s, &ui, sdl.SDLK_E);
    try t.expect(ui.sense.shows(.{ .dinosaur = female }));
    const plate = clay.Rect{ .x = 12, .y = 599, .w = 240, .h = 109 };
    try draw(c, s, plate, 18);
    try t.expect(mesh.vertices.items.len > 0 and ui.sense.open != null);
    try t.expect(prompt(c, s, &buf) == null);
    try keys.key(s, &ui, sdl.SDLK_E);
    try t.expect(ui.sense.open == null);

    hen.breed_days = hen.kind.profile().every * 0.6;
    hen.breeding = .ready;
    try keys.key(s, &ui, sdl.SDLK_E);
    try t.expect(ui.sense.shows(.{ .dinosaur = female }) and hen.breed_days < hen.kind.profile().every);
    try t.expectEqualStrings("E: mate with the female", prompt(c, s, &buf).?);
    try keys.key(s, &ui, sdl.SDLK_E);
    try t.expectEqual(hen.kind.profile().every, hen.breed_days);

    // Walking away closes it.
    f.x = m.x + 60;
    f.px = f.x;
    k.buildIndex();
    try draw(c, s, plate, 18);
    try t.expect(ui.sense.open == null);
}
