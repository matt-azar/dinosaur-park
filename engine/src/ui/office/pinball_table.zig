//! The table, backglass and mechanical controls all sit on the HQ CRT.
//! Rails, rubber and moving bats share the simulation's contact points.
const std = @import("std");
const rules = @import("pinball.zig");
const sdl = @import("../../presentation/rendering/gpu.zig").sdl;
const hud = @import("../hud/hud.zig");
const font = @import("../font.zig");
const office = @import("office.zig");
const Canvas = hud.Canvas;
const Game = rules.Game;
const Action = rules.Action;
const Vec = rules.Vec;
const Text = []const u8;
const print = std.fmt.bufPrint;

const paper = 0xfffef8;
const ink = 0x172849;
const deep = 0x050a18;
const lamp = 0xffac38;
const turquoise = 0x65f1ff;
const backdrop = 0x192941;
const console_x = 455;
const origin: Vec = .{ 36, 69 };

pub fn key(code: u32, g: *const Game) ?Action {
    return switch (code) {
        sdl.SDLK_Z, sdl.SDLK_LEFT, sdl.SDLK_LSHIFT => .left,
        '/', sdl.SDLK_RIGHT, sdl.SDLK_RSHIFT => .right,
        sdl.SDLK_SPACE, sdl.SDLK_DOWN => .launch,
        sdl.SDLK_UP, sdl.SDLK_X => .nudge,
        sdl.SDLK_P, sdl.SDLK_F3 => .pause,
        sdl.SDLK_F1 => .help,
        sdl.SDLK_F2 => .restart,
        sdl.SDLK_RETURN, sdl.SDLK_KP_ENTER => if (g.confirm) .restart else if (g.help) .cancel else .launch,
        sdl.SDLK_ESCAPE => if (g.help or g.confirm or g.paused) .cancel else null,
        else => null,
    };
}
fn down(code: u32) bool {
    const scan = sdl.SDL_GetScancodeFromKey(code, null);
    return scan != sdl.SDL_SCANCODE_UNKNOWN and sdl.SDL_GetKeyboardState(null)[@intCast(scan)];
}
pub fn held(ui: *const hud.Ui) rules.Input {
    const press = if (ui.pressed) |act| if (act == .pin) act.pin else null else null;
    return .{
        .left = press == .left or down(sdl.SDLK_LEFT) or down(sdl.SDLK_Z) or down(sdl.SDLK_LSHIFT),
        .right = press == .right or down(sdl.SDLK_RIGHT) or down('/') or down(sdl.SDLK_RSHIFT),
        .launch = press == .launch or down(sdl.SDLK_SPACE) or down(sdl.SDLK_DOWN),
    };
}

fn f(x: anytype) f32 {
    return @floatFromInt(x);
}
fn art(c: Canvas, box: [4]f32, src: [4]f32, rgb: u32) !void {
    try font.quad(c.mesh, c.width, c.height, .{ box[0] + c.inset, box[1], box[2], box[3] }, .{ font.office_x + src[0], font.pinball_y + src[1], src[2], src[3] }, rgb);
}
pub fn icon(c: Canvas, x: f32, y: f32, size: f32) !void {
    try art(c, .{ x, y, size, size }, .{ 938, 184, 80, 80 }, paper);
}
fn screw(c: Canvas, x: f32, y: f32) !void {
    try art(c, .{ x - 6, y - 6, 12, 12 }, .{ 636, 288, 56, 56 }, paper);
}
fn halo(c: Canvas, p: Vec, size: f32, rgb: u32) !void {
    try art(c, .{ p[0] - size / 2, p[1] - size / 2, size, size }, .{ 552, 288, 80, 80 }, rgb);
}
fn circle(c: Canvas, at: Vec, r: f32, rgb: u32) !void {
    try c.box(at[0] - r, at[1] - r, 2 * r, 2 * r, r, rgb);
}
fn led(c: Canvas, at: Vec, r: f32, rgb: u32, active: bool) !void {
    try circle(c, at, r + 1.5, 0x040919);
    try circle(c, at, r, if (active) rgb else 0x34405a);
    if (active) {
        try halo(c, at, r * 4.2, rgb);
        try circle(c, at - Vec{ r / 6, r / 6 }, r / 2.3, 0xfffed1);
    } else try circle(c, at - Vec{ r / 4, r / 4 }, r / 3, 0x627396);
}
fn line(c: Canvas, a: Vec, b: Vec, r: f32, rgb: u32) !void {
    const d = b - a;
    const scale: Vec = @splat(r / @sqrt(@reduce(.Add, d * d)));
    const n = Vec{ -d[1], d[0] } * scale;
    try c.quad(a + n, a - n, b - n, b + n, rgb);
}
fn bar(c: Canvas, a: Vec, b: Vec, r: f32, rgb: u32) !void {
    try line(c, a, b, r, rgb);
    try circle(c, a, r, rgb);
    try circle(c, b, r, rgb);
}

fn playfield(c: Canvas, g: *const Game) !void {
    const x = origin[0];
    const y = origin[1];
    try art(c, .{ x, y, rules.width, rules.height }, .{ 0, 0, 544, 714 }, paper);
    // Rail highlights run through joins, with a dark contact shadow beneath.
    for ([_]struct { radius: f32, dy: f32, color: u32 }{
        .{ .radius = 4.9, .dy = 2.4, .color = 0x06091b },
        .{ .radius = 3.9, .dy = 0, .color = 0x405576 },
        .{ .radius = 2.85, .dy = 0, .color = 0xa2b8ce },
        .{ .radius = 1.15, .dy = -0.9, .color = 0xedfcff },
    }) |layer| {
        const ofs = origin + Vec{ 0, layer.dy };
        for (rules.rails) |r| {
            const a = r.a + ofs;
            const b = r.b + ofs;
            try line(c, a, b, layer.radius, layer.color);
            // Round caps are only necessary at exposed ends and sharp turns.
            if (r.kind != .wall) try circle(c, a, layer.radius, layer.color);
        }
    }
    for (rules.rails) |r| {
        const a = r.a + origin;
        const b = r.b + origin;
        switch (r.kind) {
            .sling => {
                const hot = g.kicked[r.index] > 0;
                try bar(c, a, b, 3.5, if (hot) 0xffe865 else 0xc91a51);
                try line(c, a, b, 1.2, if (hot) paper else 0xff8192);
                if (hot) try halo(c, (a + b) * @as(Vec, @splat(0.5)), 52, 0xffb42a);
            },
            .target => {
                const on = g.bank & rules.bit(r.index) != 0;
                const ofs = (b - a) * @as(Vec, @splat(0.11));
                try line(c, a + ofs, b - ofs, 4.8, deep);
                try line(c, a + ofs, b - ofs, 3.7, if (g.struck[r.index] > 0) paper else if (on) lamp else 0xd22b47);
                try led(c, (a + b) * @as(Vec, @splat(0.5)) + Vec{ if (r.index < 3) 12 else -12, 0 }, 3.1, lamp, on);
            },
            else => {},
        }
    }
    for (rules.posts) |pt| {
        const p = origin + pt;
        try circle(c, p, 6.5, 0x090f26);
        try art(c, .{ p[0] - 6, p[1] - 6, 12, 12 }, .{ 698, 288, 48, 48 }, paper);
    }
    for (rules.lanes, 0..) |lane, i| {
        const on = g.rolled & rules.bit(i) != 0;
        const blink = g.skill == i and (g.phase == .ready or g.save_time > 3.2) and @mod(g.time, 0.48) < 0.3;
        const at = Vec{ x + lane, y + 74 };
        try circle(c, at, 12, if (blink) lamp else 0x478ac5);
        try circle(c, at, 10.5, 0x0e1b38);
        if (blink or on) try halo(c, at, 27, if (on) 0x1be2da else 0xe67013);
        try c.centered(at[0] - 10, at[1] - 6, 20, ("REX")[i .. i + 1], 12, if (blink or on) paper else 0x9cd1ff);
    }
    for (rules.bumpers, 0..) |pt, i| {
        const p = origin + pt;
        const which: f32 = if (g.pop[i] > 0.02) 2 else if (g.lit & rules.bit(i) != 0) 1 else 0;
        const r = 23.5 + 13 * g.pop[i];
        if (which > 0) try halo(c, p, 4 * r, if (which == 2) 0xffd01c else 0xd64225);
        try art(c, .{ p[0] - r, p[1] - r, r * 2, r * 2 }, .{ 552 + 100 * which, 184, 96, 96 }, paper);
    }
    for (g.bats, 0..) |bat, i| {
        const a = origin + rules.pivot[i];
        const b = origin + bat.tip(i);
        try bar(c, a + Vec{ 0, 3 }, b + Vec{ 0, 3 }, 8.5, 0x030918);
        try bar(c, a, b, 7.8, 0x8e1330);
        try bar(c, a - Vec{ 0, 1 }, b - Vec{ 0, 1 }, 6, 0xff5035);
        try bar(c, a - Vec{ 0, 1.7 }, b - Vec{ 0, 1.7 }, 4.1, 0xffde96);
        try line(c, a - Vec{ 0, 3 }, b - Vec{ 0, 3 }, 1.2, 0xfffdee);
        try screw(c, a[0], a[1]);
    }
    for ([_]f32{ 102, 256 }) |sx| {
        for (0..3) |j| try led(c, .{ x + sx, y + 352 + f(j) * 15 }, 3, if (sx == 102) turquoise else lamp, @mod(g.time * 4 + f(j), 3) < 1.1);
    }
    const saved = g.phase == .live and g.save_time > 0;
    try c.centered(x + 149, y + 429, 60, if (saved) "SAVE" else if (g.tilted) "TILT" else "REX", 11, if (saved) lamp else turquoise);
    const spring = x + rules.spring_x;
    const top = y + rules.spring_y + rules.radius + 32 * g.charge;
    try c.rect(spring - 8, top, 16, y + 507 - top, 0x030817);
    for (0..10) |i| {
        const yy = top + 6 + (y + 500 - top) * f(i) / 10;
        try line(c, .{ spring - 6, yy + 2 }, .{ spring + 6, yy }, 1.2, 0xb6d9e8);
    }
    try c.box(spring - 9, top, 18, 6, 2, 0xf14925);
    try c.rect(spring - 8, top, 16, 1, 0xffd577);
    for (0..8) |i| {
        const on = if (g.phase == .ready) g.charge * 8 > f(i) else @mod(g.time * 10 - f(i), 8) < 2;
        try c.rect(spring - 5, y + 397 - f(i) * 13, 10, 6, if (on) (if (i < 5) @as(u32, 0x6beb69) else lamp) else 0x2c4860);
    }
    if (g.phase == .ready) try silver(c, .{ spring, top - rules.radius });
    for (g.balls) |b| if (b.live) try silver(c, b.p + origin);
    if (g.playing()) {
        _ = c.area(x, y, 179, 520, .{ .pin = .left });
        _ = c.area(x + 179, y, 168, 520, .{ .pin = .right });
        _ = c.area(x + 347, y, 49, 520, .{ .pin = .launch });
    }
}
fn silver(c: Canvas, p: Vec) !void {
    try circle(c, p + Vec{ 2, 3 }, 8.5, 0x020612);
    try art(c, .{ p[0] - 9, p[1] - 9, 18, 18 }, .{ 856, 184, 76, 76 }, paper);
}

fn digits(c: Canvas, x: f32, y: f32, score: u64) !void {
    const mask = [_]u8{ 0x3f, 6, 0x5b, 0x4f, 0x66, 0x6d, 0x7d, 7, 0x7f, 0x6f };
    const parts = [7][4]f32{
        .{ 4, 0, 14, 4 },  .{ 18, 3, 4, 13 }, .{ 18, 19, 4, 13 },  .{ 4, 31, 14, 4 },
        .{ 0, 19, 4, 13 }, .{ 0, 3, 4, 13 },  .{ 4, 15.5, 14, 4 },
    };
    var rem = @min(score, 99999999);
    for (0..8) |i| {
        const digit = mask[rem % 10];
        const px = x + 31 * f(7 - i);
        for (parts, 0..) |rect, j| {
            const bright = digit & rules.bit(j) != 0;
            try c.rect(px + rect[0], y + rect[1], rect[2], rect[3], if (bright) (if (rem != 0 or i == 0) @as(u32, 0xffb53c) else 0xa45218) else 0x3a1e16);
        }
        rem /= 10;
    }
}
fn message(g: *const Game) Text {
    if (g.phase == .over) return if (g.score == g.high and g.score > 0) "HIGH SCORE!" else "GAME OVER";
    if (g.tilted) return "TILT";
    if (g.phase == .ready) return if (g.charge > 0) "Release to launch" else "Hold SPACE to launch";
    return switch (g.status) {
        .launch => "Liftoff!",
        .skill => "Skill shot!",
        .bumper => "Beacon hit",
        .lane => "Upper lane",
        .bonus => "Lane bonus!",
        .target => "Target hit",
        .multiball => "MULTIBALL!",
        .lost => "Ball lost",
        .saved => "Ball saved!",
        .tilt => "TILT",
        .nudge => "Careful!",
        else => if (g.count() > 1) "MULTIBALL" else if (g.lit != 7) "Light the three bumpers" else if (!g.bankDone()) "Clear one target bank" else "Light all three REX lanes",
    };
}
fn keycap(c: Canvas, x: f32, w: f32, name: Text, action: Action, active: bool) !void {
    const hot = c.area(x, 538, w, 38, .{ .pin = action });
    const offset: f32 = if (active) 2 else 0;
    try c.box(x, 538, w, 38, 5, 0x020615);
    try c.box(x + 1, 539 + offset, w - 2, 35 - offset, 4, if (active or hot) lamp else 0x6c829f);
    try c.box(x + 3, 541 + offset, w - 6, 30, 3, if (active) 0x9f3b1a else if (hot) 0x446493 else 0x263c60);
    try c.centered(x + 1, 550 + offset, w - 2, name, 13, paper);
}
fn meter(c: Canvas, g: *const Game) !void {
    const x = console_x;
    var buf: [56]u8 = undefined;
    try c.box(x, 78, 306, 122, 7, 0x5c789d);
    try c.rect(x + 2, 80, 302, 118, deep);
    try art(c, .{ x + 5, 83, 296, 112 }, .{ 552, 0, 464, 176 }, paper);
    try c.box(x, 209, 306, 144, 5, 0x506486);
    try c.box(x + 2, 211, 302, 140, 4, 0x020716);
    try c.rect(x + 5, 214, 296, 134, 0x1e0c0c);
    try c.text(x + 17, 224, "SCORE", 13, lamp);
    const best = if (g.save_failed) "Record not saved" else try print(&buf, "BEST  {d:0>8}", .{g.high});
    try c.text(x + 289 - font.measure(best, 13, .sans), 224, best, 13, 0xffbd65);
    try digits(c, x + 33, 246, g.score);
    try c.rect(x + 13, 291, 280, 1, 0x7c3a1c);
    try c.text(x + 17, 302, try print(&buf, "BALL  {d} / 3", .{g.number}), 13, 0xffbf74);
    try c.text(x + 226, 302, try print(&buf, "{d} ×", .{g.multiplier}), 13, 0xffbf74);
    for (0..3) |i| {
        if (i < 4 - g.number) try art(c, .{ x + 119 + f(i) * 23, 297, 19, 19 }, .{ 856, 184, 76, 76 }, paper);
    }
    try c.centered(x + 9, 323, 288, message(g), 15, 0xffe18a);
    try c.box(x, 362, 306, 128, 6, 0x526689);
    try c.box(x + 2, 364, 302, 124, 4, 0x0b152c);
    try c.text(x + 16, 374, "MULTIBALL", 14, turquoise);
    const flights = try print(&buf, "Orbits  {d:0>2}", .{g.circuits});
    try c.text(x + 289 - font.measure(flights, 13, .sans), 374, flights, 13, 0xbacbe5);
    try c.rect(x + 14, 396, 278, 1, 0x3d5471);
    const bits = [_]u8{ g.lit, g.rolled, if (@popCount(g.bank & 7) >= @popCount(g.bank >> 3)) g.bank & 7 else g.bank >> 3 };
    const colors = [_]u32{ 0xff6d42, turquoise, lamp };
    for ([_]Text{ "Bumpers", "R E X  lanes", "One target bank" }, 0..) |name, i| {
        const y = 408 + f(i) * 26;
        try c.text(x + 17, y, name, 14, if (bits[i] == 7) colors[i] else 0xe4edff);
        for (0..3) |j| try led(c, .{ x + 205 + f(j) * 36, y + 7 }, 6.3, colors[i], bits[i] & rules.bit(j) != 0);
    }
    try c.centered(x, 504, 306, if (g.phase == .over) "Space to play again" else "Z and / flip    •    X nudges", 14, 0xc4d5ee);
    try keycap(c, x, 89, "Left", .left, g.prior.left);
    try keycap(c, x + 94, 118, if (g.phase == .over) "Play again" else "Launch", .launch, g.prior.launch);
    try keycap(c, x + 217, 89, "Right", .right, g.prior.right);
}
fn menu(c: Canvas, x: f32, w: f32, name: Text, action: Action) !void {
    const hot = c.area(x, 39, w, 26, .{ .pin = action });
    if (hot) try c.rect(x, 39, w, 26, 0x145ec7);
    try c.centered(x, 46, w, name, 12, if (hot) paper else ink);
}
fn chrome(c: Canvas, g: *const Game) !void {
    try c.box(10, 5, 780, 590, 7, 0x06389b);
    try office.bar(c, 10, 5, 780, 33);
    try icon(c, 16, 7, 30);
    try office.caption(c, 51, 14, "Orbit Rex Pinball", 16);
    const mini = c.area(725, 7, 30, 30, .{ .pin = .minimize });
    try c.box(727, 9, 26, 25, 4, paper);
    try c.box(729, 11, 22, 21, 3, if (mini) 0x559af2 else 0x2061db);
    try c.rect(732, 26, 12, 3, paper);
    const close = c.area(755, 7, 32, 30, .close);
    try c.box(757, 9, 26, 25, 4, paper);
    try c.box(759, 11, 22, 21, 3, if (close) 0xff683e else 0xd74124);
    try font.symbol(c.mesh, c.width, c.height, 761, 12, 18, "ui_close", paper);
    try c.rect(14, 38, 772, 28, 0xeeeade);
    try menu(c, 16, 137, "New Game   F2", .restart);
    try menu(c, 154, 110, if (g.paused) "Resume   P" else "Pause   P", .pause);
    try menu(c, 266, 132, "How to Play   F1", .help);
    try c.text(674, 46, "Park paused", 12, 0x35475c);
    try c.rect(14, 66, 772, 525, deep);
    for (0..2) |i| for (0..2) |j| {
        try art(c, .{ 16 + 384 * f(i), 68 + 260 * f(j), 384, 260 }, .{ 556, 420, 416, 288 }, paper);
    };
    try c.rect(32, 67, 404, 524, 0x0a0e21);
    for ([_]f32{ 24, 444, 773 }) |x| {
        try c.rect(x - 1, 88, 2, 483, 0x34455b);
        for ([_]f32{ 81, 328, 578 }) |y| try screw(c, x, y);
    }
}
fn prompt(c: Canvas, g: *const Game) !void {
    _ = c.area(14, 38, 772, 554, .block);
    const h: f32 = if (g.help) 336 else 154;
    const y = 313 - h / 2;
    try office.frame(c, 152, y, 496, h);
    try icon(c, 167, y + 6, 29);
    try c.text(209, y + 13, if (g.help) "How to play Orbit Rex" else if (g.confirm) "Start a new game?" else "Game paused", 16, ink);
    if (g.help) {
        const tips = [_]Text{
            "Hold Space to pull the spring and release to launch.",
            "Flip with Z and /, the arrow keys or the two Shift keys.",
            "Press X to nudge. Three quick nudges tilt the table.",
            "Light all three bumpers and one bank of side targets.",
            "Roll through the REX lanes. Flippers shift their lights.",
            "Complete all three rows to release two more balls.",
            "The flashing lane awards a skill shot on launch.",
            "Each ball gets one early save. P pauses the game.",
        };
        for (tips, 0..) |text, i| try c.centered(162, y + 55 + f(i) * 28, 476, text, 13, ink);
    } else try c.centered(160, y + 59, 480, if (g.confirm) "This ends your current round." else "Press P to return to the table.", 15, ink);
    if (g.confirm) {
        const hot = c.area(281, y + h - 49, 114, 33, .{ .pin = .restart });
        try office.button(c, 281, y + h - 49, 114, 33, "New game", true, hot, false);
    }
    const x: f32 = if (g.confirm) 405 else 343;
    const hot = c.area(x, y + h - 49, 114, 33, .{ .pin = .cancel });
    try office.button(c, x, y + h - 49, 114, 33, if (g.confirm) "Cancel" else if (g.help) "OK" else "Resume", !g.confirm, hot, false);
}
pub fn draw(c: Canvas) !void {
    const g = &c.ui.pinball;
    try chrome(c, g);
    try playfield(c, g);
    try meter(c, g);
    if (!g.playing()) try prompt(c, g);
}
