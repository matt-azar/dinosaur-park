//! Draw-one Klondike for the owner's PC. A session owns its deck and undo
//! history. Neither the park clock nor the simulation's RNG is involved.
const std = @import("std");
const eql = std.meta.eql;

pub const Card = struct {
    id: u8,

    pub fn suit(c: Card) u8 {
        return c.id / 13; // spades, hearts, clubs, diamonds
    }

    pub fn rank(c: Card) u8 {
        return c.id % 13 + 1;
    }

    pub fn red(c: Card) bool {
        return c.suit() % 2 == 1;
    }
};

pub const Selection = union(enum) {
    waste,
    home: u8,
    tableau: struct { col: u8, row: u8 },

    pub fn at(col: usize, row: usize) Selection {
        return .{ .tableau = .{ .col = @intCast(col), .row = @intCast(row) } };
    }

    pub fn pile(self: Selection) ?Place {
        return switch (self) {
            .tableau => |p| .{ .column = p.col },
            .home => |i| .{ .home = i },
            .waste => null,
        };
    }
};

pub const Place = union(enum) { home: u8, column: u8 };
pub const Move = struct { from: Selection, to: Place };
pub const Action = union(enum) {
    deal,
    restart,
    confirm,
    undo,
    hint,
    help,
    dismiss,
    minimize,
    draw,
    finish,
    pick: Selection,
    home: u8,
    column: u8,

    pub fn target(a: Action) ?Place {
        return switch (a) {
            .home => |i| .{ .home = i },
            .column => |i| .{ .column = i },
            .pick => |from| from.pile(),
            else => null,
        };
    }
};

const Column = struct {
    // At most six face down and a descending run from king to ace.
    cards: [6 + 13]Card = undefined,
    hidden: u8 = 0,
    len: u8 = 0,

    pub fn top(c: *const Column) ?Card {
        return if (c.len == 0) null else c.cards[c.len - 1];
    }
};

pub const Board = struct {
    columns: [7]Column = @splat(.{}),
    // The used part of the stock is the waste, in draw order. Recycling
    // simply rewinds the cursor, preserving the order of unplayed cards.
    stock: [24]Card = undefined,
    drawn: u8 = 0,
    len: u8 = 24,
    homes: [4]u8 = @splat(0),
    moves: usize = 0,

    pub fn deal(seed: u64) Board {
        var rng = std.Random.DefaultPrng.init(seed);
        var deck: [52]Card = undefined;
        for (&deck, 0..) |*c, i| c.id = @intCast(i);
        rng.random().shuffleWithIndex(Card, &deck, u8);
        var b = Board{};
        var index: usize = 0;
        for (0..7) |row| {
            for (b.columns[row..]) |*col| {
                col.cards[row] = deck[index];
                col.hidden = @intCast(row);
                col.len = @intCast(row + 1);
                index += 1;
            }
        }
        b.stock = deck[28..].*;
        return b;
    }

    pub fn completed(b: *const Board) u8 {
        var total: u8 = 0;
        for (b.homes) |n| total += n;
        return total;
    }

    pub fn canFinish(b: *const Board) bool {
        if (b.len != 0 or b.completed() == 52) return false;
        for (&b.columns) |*col| if (col.hidden != 0) return false;
        return true;
    }

    pub fn card(b: *const Board, from: Selection) ?Card {
        return switch (from) {
            .waste => if (b.drawn > 0) b.stock[b.drawn - 1] else null,
            .home => |i| if (i < 4 and b.homes[i] > 0) .{ .id = i * 13 + b.homes[i] - 1 } else null,
            .tableau => |p| if (p.col < 7 and p.row >= b.columns[p.col].hidden and p.row < b.columns[p.col].len)
                b.columns[p.col].cards[p.row]
            else
                null,
        };
    }

    pub fn count(b: *const Board, from: Selection) u8 {
        return if (from == .tableau) b.columns[from.tableau.col].len - from.tableau.row else 1;
    }

    pub fn legal(b: *const Board, m: Move) bool {
        const c = b.card(m.from) orelse return false;
        if (m.from.pile()) |src| if (eql(src, m.to)) return false;
        switch (m.to) {
            .home => |i| return c.suit() == i and b.homes[i] + 1 == c.rank() and b.count(m.from) == 1,
            .column => |i| {
                if (i >= 7) return false;
                const top = b.columns[i].top() orelse return c.rank() == 13;
                return top.red() != c.red() and top.rank() == c.rank() + 1;
            },
        }
    }

    fn apply(b: *Board, m: Move) void {
        std.debug.assert(b.legal(m));
        const c = b.card(m.from).?;
        const n = b.count(m.from);
        switch (m.to) {
            .column => |i| {
                const dst = &b.columns[i];
                const dest = dst.cards[dst.len..][0..n];
                if (m.from == .tableau) {
                    const p = m.from.tableau;
                    @memcpy(dest, b.columns[p.col].cards[p.row..][0..n]);
                } else dest[0] = c;
                dst.len += n;
            },
            .home => |i| b.homes[i] += 1,
        }
        switch (m.from) {
            .waste => {
                std.mem.copyForwards(Card, b.stock[b.drawn - 1 .. b.len - 1], b.stock[b.drawn..b.len]);
                b.drawn -= 1;
                b.len -= 1;
            },
            .home => |i| b.homes[i] -= 1,
            .tableau => |p| {
                const src = &b.columns[p.col];
                src.len = p.row;
                if (src.len == src.hidden) src.hidden -|= 1;
            },
        }
        b.moves += 1;
    }

    fn toHome(b: *const Board, from: Selection) ?Move {
        const c = b.card(from) orelse return null;
        const m = Move{ .from = from, .to = .{ .home = c.suit() } };
        return if (b.legal(m)) m else null;
    }

    fn nextHome(b: *const Board) ?Move {
        if (b.toHome(.waste)) |m| return m;
        for (&b.columns, 0..) |*col, i| {
            if (col.len > 0) if (b.toHome(.at(i, col.len - 1))) |m| return m;
        }
        return null;
    }

    fn toColumn(b: *const Board, from: Selection) ?Move {
        for (&b.columns, 0..) |*dst, i| {
            // Moving a whole column to another empty space achieves nothing.
            if (dst.len == 0 and from == .tableau and from.tableau.row == 0) continue;
            const m = Move{ .from = from, .to = .{ .column = @intCast(i) } };
            if (b.legal(m)) return m;
        }
        return null;
    }

    pub fn hint(b: *const Board) ?Move {
        for (&b.columns, 0..) |*col, i| {
            if (col.hidden != 0) if (b.toColumn(.at(i, col.hidden))) |m| return m;
        }
        if (b.nextHome()) |m| return m;
        if (b.drawn > 0) if (b.toColumn(.waste)) |m| return m;
        for (&b.columns, 0..) |*col, i| {
            for (col.hidden..col.len) |row| {
                // Never suggest shuttling a run between two equivalent
                // stacks. Free a column or expose a card ready for home.
                if (row > 0) {
                    const under = col.cards[row - 1];
                    if (under.rank() != b.homes[under.suit()] + 1) continue;
                }
                if (b.toColumn(.at(i, row))) |m| return m;
            }
        }
        return null;
    }
};

pub const Dialog = enum { none, deal, restart, help, won };
pub const Game = struct {
    board: Board = .{},
    seed: ?u64 = null,
    dialog: Dialog = .none,
    selected: ?Selection = null,
    dragging: ?Selection = null,
    grab: [2]f32 = .{ 0.5, 0.5 },
    suggest: ?Move = null,
    message: ?[]const u8 = null,
    minimized: bool = false,

    // Small bounded snapshots also restore automatically exposed cards
    // and stock order. Keep the history independent of park save files.
    history: [128]Board = undefined,
    next: u7 = 0,
    available: u8 = 0,

    pub fn start(g: *Game, seed: u64) void {
        g.* = .{ .board = Board.deal(seed), .seed = seed };
    }

    pub fn hide(g: *Game) void {
        g.minimized = true;
        g.dialog = .none;
        g.clear();
    }

    pub fn clear(g: *Game) void {
        g.selected = null;
        g.dragging = null;
        g.suggest = null;
        g.message = null;
    }

    fn remember(g: *Game) void {
        g.history[g.next] = g.board;
        g.next +%= 1;
        g.available = @min(g.available + 1, g.history.len);
        g.clear();
    }

    pub fn move(g: *Game, m: Move) bool {
        if (!g.board.legal(m)) return false;
        g.remember();
        g.board.apply(m);
        if (g.board.completed() == 52) g.dialog = .won;
        return true;
    }

    pub fn drop(g: *Game, from: Selection, target: ?Place) void {
        g.clear();
        const dest = target orelse return;
        if (!g.move(.{ .from = from, .to = dest })) {
            g.message = switch (dest) {
                .home => "Build each suit from ace to king, one card at a time.",
                .column => |col| if (g.board.columns[col].len == 0) "Only a king can start an empty column." else "Stack one rank lower, alternating red and black.",
            };
        }
    }

    fn pick(g: *Game, from: Selection) void {
        if (g.board.card(from) == null) return;
        if (g.selected) |first| {
            if (eql(first, from)) {
                if (g.board.toHome(from)) |m| _ = g.move(m);
                g.selected = null;
                return;
            }
            if (from.pile()) |dest| {
                if (g.move(.{ .from = first, .to = dest })) return;
            }
        }
        g.selected = from;
    }

    pub fn act(g: *Game, a: Action, seed: u64) void {
        g.suggest = null;
        g.message = null;
        g.dragging = null;
        if (a != .pick and a != .home and a != .column) g.selected = null;
        switch (a) {
            .minimize => g.hide(),
            .help => g.dialog = .help,
            .dismiss => g.dialog = .none,
            .deal => if (g.board.moves == 0 or g.board.completed() == 52) {
                g.start(seed);
            } else {
                g.dialog = .deal;
            },
            .restart => g.dialog = .restart,
            .confirm => switch (g.dialog) {
                .restart => g.start(g.seed.?),
                .deal, .won => g.start(seed),
                else => g.dialog = .none,
            },
            .draw => {
                if (g.board.len == 0) return;
                g.remember();
                g.board.drawn = if (g.board.drawn == g.board.len) 0 else g.board.drawn + 1;
                g.board.moves += 1;
            },
            .undo => {
                if (g.available == 0) return;
                g.next -%= 1;
                g.board = g.history[g.next];
                g.available -= 1;
                g.dialog = .none;
            },
            .hint => {
                g.suggest = g.board.hint();
                g.message = if (g.suggest != null)
                    "Move the yellow card to the blue pile."
                else if (g.board.len == 0)
                    "Try moving a card back from the top row, or undo."
                else if (g.board.drawn == g.board.len)
                    "Click the empty deck to turn it over."
                else
                    "Turn over the next card from the deck.";
            },
            .finish => {
                if (!g.board.canFinish()) return;
                g.remember();
                while (g.board.nextHome()) |m| g.board.apply(m);
                if (g.board.completed() == 52) g.dialog = .won;
            },
            .pick => |from| g.pick(from),
            .home, .column => if (g.selected) |from| g.drop(from, a.target()),
        }
    }
};

test "one pack, seven columns, draw one, recycle in order and undo" {
    const t = std.testing;
    var game = Game{};
    game.start(47);
    const b = &game.board;
    var seen: std.StaticBitSet(52) = .empty;
    for (&b.columns, 0..) |*col, i| {
        try t.expectEqual(i, col.hidden);
        try t.expectEqual(i + 1, col.len);
        for (col.cards[0..col.len]) |c| seen.set(c.id);
    }
    for (b.stock) |c| seen.set(c.id);
    try t.expectEqual(52, seen.count());
    for (b.stock) |c| {
        game.act(.draw, 0);
        try t.expectEqual(c, b.card(.waste).?);
    }
    game.act(.draw, 0);
    try t.expectEqual(null, b.card(.waste));
    game.act(.undo, 0);
    try t.expectEqual(b.stock[23], b.card(.waste).?);
    game.act(.restart, 0);
    game.act(.confirm, 0);
    try t.expectEqual(0, b.moves);
    game.act(.draw, 0);
    try t.expectEqual(Board.deal(47).stock[0], b.card(.waste).?);
}

test "click or drag a run, turn its hidden card, undo and finish" {
    const t = std.testing;
    var g = Game{};
    const b = &g.board;
    const src = &b.columns[0];
    const dst = &b.columns[1];
    src.cards[0..3].* = .{ .{ .id = 5 }, .{ .id = 24 }, .{ .id = 10 } };
    src.len = 3;
    src.hidden = 1;
    dst.cards[0] = .{ .id = 12 };
    dst.len = 1;
    try t.expect(!b.legal(.{ .from = .at(0, 0), .to = .{ .column = 1 } }));
    try t.expect(!b.legal(.{ .from = .at(0, 2), .to = .{ .column = 1 } }));
    g.drop(.at(0, 2), .{ .column = 1 });
    try t.expectEqual(3, src.len);
    try t.expectEqual(1, dst.len);
    try t.expectEqual(0, g.available);
    g.act(.hint, 0);
    try t.expect(b.legal(g.suggest.?));
    g.act(.{ .pick = .at(0, 1) }, 0);
    g.act(.{ .pick = .at(1, 0) }, 0);
    try t.expectEqual(0, src.hidden);
    try t.expectEqual(3, dst.len);
    g.act(.undo, 0);
    try t.expectEqual(1, src.hidden);
    g.drop(.at(0, 1), .{ .column = 1 });
    try t.expectEqual(3, dst.len);

    g.board = .{ .len = 0, .homes = .{ 12, 13, 13, 13 } };
    src.cards[0] = .{ .id = 12 };
    src.len = 1;
    g.act(.finish, 0);
    try t.expectEqual(.won, g.dialog);
    try t.expectEqual(52, b.completed());
    g.act(.undo, 0);
    try t.expectEqual(51, b.completed());
    g.act(.{ .pick = .at(0, 0) }, 0);
    g.act(.{ .pick = .at(0, 0) }, 0);
    try t.expectEqual(.won, g.dialog);
}
