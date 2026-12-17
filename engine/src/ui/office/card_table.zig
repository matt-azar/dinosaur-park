//! Solitaire runs inside the 800 × 640 desktop. The cards and their hit
//! targets use the very same layout, including tall compressed columns.
const std = @import("std");
const hud = @import("../hud/hud.zig");
const Canvas = hud.Canvas;
const font = @import("../font.zig");
const office = @import("office.zig");
const rules = @import("solitaire.zig");
const Selection = rules.Selection;
const Place = rules.Place;
const Action = rules.Action;
const Text = []const u8;
const eq = std.meta.eql;
const print = std.fmt.bufPrint;

const paper = 0xfffef8;
const green = 0x076b43;
const edge = 0x09412e;
const ink = 0x182039;
const yellow = 0xffdf54;
const sky = 0x62d3ff;
const width = 82;
const height = 112;
const top = 89;
const first = 220;

pub fn key(code: u32, popup: bool) ?Action {
    const sdl = @import("../../presentation/rendering/gpu.zig").sdl;
    if (code == sdl.SDLK_ESCAPE) return .dismiss;
    if (popup) return if (code == sdl.SDLK_RETURN or code == sdl.SDLK_KP_ENTER) .confirm else null;
    return switch (code) {
        sdl.SDLK_SPACE => .draw,
        sdl.SDLK_F1 => .help,
        sdl.SDLK_F2 => .deal,
        sdl.SDLK_H => .hint,
        sdl.SDLK_U => .undo,
        sdl.SDLK_Z => if (sdl.SDL_GetModState() & sdl.SDL_KMOD_CTRL != 0) .undo else null,
        else => null,
    };
}

fn f(i: anytype) f32 {
    return @floatFromInt(i);
}

fn colX(i: usize) f32 {
    return 41 + 106 * f(i);
}

fn picture(c: Canvas, i: usize, x: f32, y: f32, w: f32, h: f32) !void {
    const r: [4]f32 = switch (i) {
        4 => .{ 19, 3, 90, 122 },
        5, 6, 7 => .{ 26, 5, 76, 118 },
        else => .{ 7, 7, 114, 114 },
    };
    try font.quad(c.mesh, c.width, c.height, .{ x, y, w, h }, .{ font.office_x + 128 * f(i) + r[0], font.cards_y + r[1], r[2], r[3] }, 0xffffff);
}

// The number cards use one upright orientation for every pip.
// Negative sizes turn the far index and the second court portrait.
fn pip(c: Canvas, card: rules.Card, x: f32, y: f32, h: f32) !void {
    const ratio = [_]f32{ 0.83, 0.86, 1, 0.85 };
    const w = ratio[card.suit()] * h;
    try picture(c, card.suit(), x - w / 2, y - h / 2, w, h);
}

fn symbols(c: Canvas, card: rules.Card, mid: f32, y: f32) !void {
    const n = card.rank();
    if (n >= 11) {
        // The two portraits meet in the middle of the print. Give each
        // end its own small emblem in the white corner of the frame.
        try picture(c, n - 6, mid - 25, y + 17, 50, 78);
        try pip(c, card, mid - 18.5, y + 26, 9);
        try pip(c, card, mid + 18.5, y + 86, -9);
        return;
    }
    if (n == 1) return pip(c, card, mid, y + 56, if (card.suit() == 0) 40 else 18);

    // The outside rows are in register across the entire deck.
    const cy = y + 56;
    const radius = 30;
    const side = 16.5;
    if (n <= 3) {
        try pip(c, card, mid, cy - radius, side);
        if (n == 3) try pip(c, card, mid, cy, side);
        try pip(c, card, mid, cy + radius, side);
        return;
    }
    for ([_]f32{ mid - 16.5, mid + 16.5 }) |x| {
        try pip(c, card, x, cy - radius, side);
        try pip(c, card, x, cy + radius, side);
        if (n >= 9) {
            try pip(c, card, x, cy - 10, side);
            try pip(c, card, x, cy + 10, side);
        } else if (n >= 6) try pip(c, card, x, cy, side);
    }
    if (n == 5 or n == 9) try pip(c, card, mid, cy, side);
    if (n == 7 or n == 8) try pip(c, card, mid, cy - 15, side);
    if (n == 8) try pip(c, card, mid, cy + 15, side);
    if (n == 10) {
        try pip(c, card, mid, cy - 20, side);
        try pip(c, card, mid, cy + 20, side);
    }
}

fn corner(c: Canvas, card: rules.Card, x: f32, y: f32, dir: f32) !void {
    const tint: u32 = if (card.red()) 0xde0b1c else 0x0c0e14;
    const rank = f(card.rank() - 1);
    try font.quad(c.mesh, c.width, c.height, .{ x + 2 * dir, y + 4 * dir, 16 * dir, 16 * dir }, .{ font.office_x + 64 * rank, font.ranks_y, 64, 64 }, tint);
    if (card.rank() == 1 or card.rank() >= 11)
        try pip(c, card, x + 10 * dir, y + 24 * dir, 9 * dir);
}

fn face(c: Canvas, card: rules.Card, x: f32, y: f32, mark: ?u32) !void {
    try c.box(x + 1, y + 2, width, height, 5, edge);
    if (mark) |tint| try c.box(x - 3, y - 3, width + 6, height + 6, 7, tint);
    try c.box(x, y, width, height, 5, 0x121317);
    try c.box(x + 1, y + 1, width - 2, height - 2, 4, 0xffffff);
    try corner(c, card, x, y, 1);
    try corner(c, card, x + width, y + height, -1);
    try symbols(c, card, x + width / 2, y);
}

fn back(c: Canvas, x: f32, y: f32) !void {
    try c.box(x + 1, y + 2, width, height, 6, edge);
    try picture(c, 4, x, y, width, height);
}

fn slot(c: Canvas, x: f32, y: f32, mark: ?u32) !void {
    try c.box(x, y + 1, width, height + 1, 6, 0x469569);
    try c.box(x, y, width, height, 6, mark orelse edge);
    try c.box(x + 3, y + 3, width - 6, height - 6, 4, 0x08623e);
}

fn highlight(g: *const rules.Game, from: Selection, to: ?Place) ?u32 {
    if (g.suggest) |m| {
        if (eq(m.from, from)) return yellow;
        if (to != null and eq(m.to, to.?)) return sky;
    }
    const selected = g.dragging orelse g.selected orelse return null;
    if (eq(selected, from)) return yellow;
    if (to) |dest| if (g.board.legal(.{ .from = selected, .to = dest })) return sky;
    return null;
}

fn deck(c: Canvas, g: *const rules.Game) !void {
    const b = &g.board;
    const x = colX(0);
    if (b.len > 0) _ = c.area(x - 3, top - 4, width + 9, height + 8, .{ .cards = .draw });
    if (b.drawn == b.len) {
        try slot(c, x, top, null);
        if (b.len != 0) {
            try c.centered(x, top + 49, width, "Recycle", 13, paper);
        }
    } else {
        if (b.len - b.drawn >= 3) try back(c, x + 4, top - 4);
        if (b.len - b.drawn >= 2) try back(c, x + 2, top - 2);
        try back(c, x, top);
    }

    const hidden = g.dragging != null and g.dragging.? == .waste;
    const n = b.drawn - @as(u8, @intFromBool(hidden));
    if (n > 0) {
        const left = colX(1);
        const begin = n -| 3;
        for (begin..n) |i| {
            const pos = left + f(i - begin) * 23;
            const active = !hidden and i == n - 1;
            if (active) _ = c.area(pos, top, width, height, .{ .cards = .{ .pick = .waste } });
            try face(c, b.stock[i], pos, top, if (active) highlight(g, .waste, null) else null);
        }
    }

    for (b.homes, 0..) |count, i| {
        const left = colX(i + 3);
        const from = Selection{ .home = @intCast(i) };
        const moving = g.dragging != null and eq(g.dragging.?, from);
        const visible = count - @as(u8, @intFromBool(moving));
        const mark = highlight(g, from, from.pile());
        const a: Action = if (count == 0) .{ .home = @intCast(i) } else .{ .pick = from };
        _ = c.area(left, top, width, height, .{ .cards = a });
        if (visible == 0) {
            try slot(c, left, top, mark);
            try picture(c, i, left + 23, top + 38, 36, 36);
        } else {
            try face(c, .{ .id = @intCast(i * 13 + visible - 1) }, left, top, mark);
        }
    }
}

fn columns(c: Canvas, g: *const rules.Game) !void {
    for (&g.board.columns, 0..) |*col, i| {
        const x = colX(i);
        const pile = Place{ .column = @intCast(i) };
        _ = c.area(x - 10, first - 9, width + 20, 346, .{ .cards = .{ .column = @intCast(i) } });
        const steps = f((col.len - col.hidden) -| 1);
        const down = f(col.hidden);
        const spread = @min(27, (220 - down * 6) / @max(1, steps));
        const closed = @min(15, (220 - spread * steps) / @max(1, down));
        const empty = col.len == 0 or (g.dragging != null and eq(g.dragging.?, Selection.at(i, 0)));
        if (empty) {
            try slot(c, x, first, highlight(g, .at(i, 0), pile));
            continue;
        }
        for (0..col.hidden) |j| try back(c, x, first + f(j) * closed);
        for (col.hidden..col.len) |j| {
            const from = Selection.at(i, j);
            if (g.dragging != null and eq(g.dragging.?, from)) break;
            const y = first + down * closed + f(j - col.hidden) * spread;
            _ = c.area(x, y, width, height, .{ .cards = .{ .pick = from } });
            try face(c, col.cards[j], x, y, highlight(g, from, if (j == col.len - 1) pile else null));
        }
    }
}

fn floating(c: Canvas, g: *const rules.Game, from: Selection) !void {
    const card = g.board.card(from) orelse return;
    const n = g.board.count(from);
    const x = std.math.clamp(c.ui.mouse[0] - width * g.grab[0], 6, 794 - width);
    const y = std.math.clamp(c.ui.mouse[1] - height * g.grab[1], 6, 594 - height - 24 * f(n - 1));
    for (0..n) |i| {
        const next = if (from == .tableau) g.board.columns[from.tableau.col].cards[from.tableau.row + i] else card;
        try face(c, next, x, y + f(i) * 24, if (i == 0) yellow else null);
    }
}

fn control(c: Canvas, x: f32, w: f32, name: Text, a: Action, enabled: bool) !void {
    if (!enabled) return c.centered(x, 53, w, name, 13, 0x797a76);
    const hot = c.area(x, 43, w, 32, .{ .cards = a });
    if (hot) try c.rect(x, 43, w, 32, 0x145ec7);
    try c.centered(x, 53, w, name, 13, if (hot) paper else ink);
}

fn chrome(c: Canvas, g: *const rules.Game) !void {
    try c.box(10, 7, 780, 587, 7, 0x06389b);
    try c.rect(12, 38, 776, 554, 0x1867d5);
    try office.bar(c, 10, 7, 780, 35);
    try office.icon(c, 15, 17, 9, 30);
    try office.caption(c, 54, 17, "Solitaire", 16);
    const mini = c.area(725, 9, 30, 31, .{ .cards = .minimize });
    try c.box(727, 12, 26, 25, 4, paper);
    try c.box(729, 14, 22, 21, 3, if (mini) 0x559af2 else 0x2061db);
    try c.rect(732, 29, 12, 3, paper);
    const close = c.area(755, 9, 32, 31, .close);
    try c.box(757, 12, 26, 25, 4, paper);
    try c.box(759, 14, 22, 21, 3, if (close) 0xff683e else 0xd74124);
    try font.symbol(c.mesh, c.width, c.height, 761, 15, 18, "ui_close", paper);

    try c.rect(14, 42, 772, 548, 0xeeeade);
    try control(c, 17, 90, "New Deal", .deal, true);
    try control(c, 107, 84, "Restart", .restart, g.board.moves > 0);
    try c.rect(193, 47, 1, 24, 0xbebdb7);
    try control(c, 196, 68, "Undo", .undo, g.available != 0);
    try control(c, 264, 61, "Hint", .hint, g.board.completed() != 52);
    try control(c, 325, 109, "How to Play", .help, true);
    if (g.board.canFinish()) try control(c, 434, 88, "Finish", .finish, true);
    try c.rect(662, 52, 4, 13, 0x465c76);
    try c.rect(669, 52, 4, 13, 0x465c76);
    try c.text(681, 53, "Park paused", 12, 0x35475c);
    try c.rect(14, 76, 772, 486, edge);
    try c.rect(15, 78, 770, 483, green);

    var count_buf: [56]u8 = undefined;
    const b = &g.board;
    const status = g.message orelse if (b.completed() == 52) @as(Text, "All four suits complete!") else if (g.selected != null)
        @as(Text, "Click a blue pile or click again to send it up.")
    else if (b.canFinish())
        @as(Text, "Choose Finish to send the remaining cards up.")
    else
        @as(Text, "Drag or click to move. Right-click to send a card up.");
    try c.centered(15, 570, 458, status, 12, ink);
    try c.rect(476, 564, 1, 23, 0xbebdb7);
    try c.centered(480, 570, 302, try print(&count_buf, "Deck {d}      Moves {d}      Home {d} / 52", .{ b.len - b.drawn, b.moves, b.completed() }), 12, ink);
}

fn dialog(c: Canvas, g: *const rules.Game) !void {
    const help = g.dialog == .help;
    const title: Text = switch (g.dialog) {
        .none => return,
        .won => "You won!",
        .help => "How to Play Solitaire",
        .restart => "Restart this deal?",
        .deal => "Start a new deal?",
    };
    const h: f32 = if (help) 344 else 177;
    const y = 300 - h / 2;
    _ = c.area(0, 0, 800, 600, .block);
    try c.box(143, y + 4, 520, h, 7, edge);
    try c.box(140, y, 520, h, 7, 0x0b56c4);
    try office.bar(c, 140, y, 520, 39);
    try office.icon(c, if (g.dialog == .won) 11 else 15, 147, y + 3, 33);
    try office.caption(c, 188, y + 11, title, 16);
    try c.rect(143, y + 39, 514, h - 42, 0xefece1);
    if (help) {
        const lines = [_]Text{
            "Build the four suits from ace to king in the top row.",
            "Stack one rank lower. Alternate red and black.",
            "Only kings and runs led by a king can fill a gap.",
            "Click the deck to draw one card or turn it over.",
            "Drag a card or a run, or click it and then a pile.",
            "Right-click a card to send it to the top row.",
            "Space draws. U undoes. H hints. F2 deals again.",
        };
        for (lines, 0..) |line, i| try c.text(160, y + 62 + f(i) * 31, line, 13, ink);
        try c.button(340, y + h - 52, 120, 35, "OK", .{ .cards = .dismiss }, false);
    } else {
        var buf: [80]u8 = undefined;
        const message: Text = if (g.dialog == .won)
            try print(&buf, "All 52 cards home in {d} moves. Play again?", .{g.board.moves})
        else if (g.dialog == .restart)
            "Go back to the first move with the same cards?"
        else
            "Leave this hand and shuffle the deck?";
        try c.centered(150, y + 70, 500, message, 16, ink);
        try c.button(249, y + h - 60, 144, 36, if (g.dialog == .restart) "Restart" else "New Deal", .{ .cards = .confirm }, true);
        try c.button(407, y + h - 60, 144, 36, if (g.dialog == .won) "View table" else "Cancel", .{ .cards = .dismiss }, false);
    }
}

pub fn draw(c: Canvas) !void {
    const game = &c.ui.cards;
    try chrome(c, game);
    try deck(c, game);
    try columns(c, game);
    if (game.dragging) |from| try floating(c, game, from);
    if (game.dialog != .none) try dialog(c, game);
}
