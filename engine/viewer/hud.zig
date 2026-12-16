//! Museum plates for the standalone viewer. Append after all world geometry.
//! The vertex shader treats alpha -1 as unlit clip space at the near plane.
const std = @import("std");
const geo = @import("mesh.zig");
const font = @import("font.zig");
const Selection = @import("edit.zig").Selection;
const Feedback = @import("edit.zig").Feedback;
const Preview = @import("build_tools.zig").Preview;
const finance = @import("finance.zig");
const visits = @import("visits.zig");
const staff = @import("staff.zig");

pub const Info = struct {
    guests: usize,
    dinos: usize,
    tick: u64,
    paused: bool,
    speed: u8,
    following: ?u32,
    health: f32 = 0,
    hunger: f32 = 0,
    thirst: f32 = 0,
    editing: ?Selection = null,
    can_build: bool = false,
    building: ?Preview = null,
    cash: ?i64 = null,
    finances: ?finance.Report = null,
    visitors: ?visits.Report = null,
    roster: ?staff.Report = null,
};

const paper = 0xf3e7cb;
const teal = 0x1e4a48;
const ink = 0x2b231d;
const ochre = 0xc68a2e;
const sand = 0xd8c49a;
const jade = 0x3f7f6d;
const madder = 0xa8432f;
const Point = @Vector(2, f32);
const margin = 16;
const bar_height = 46;

const Canvas = struct {
    mesh: *geo.Mesh,
    width: f32,
    height: f32,

    fn tri(c: Canvas, a: Point, b: Point, d: Point, rgb: u32) !void {
        var rgba = geo.color(rgb);
        rgba[3] = -1;
        const verts = try c.mesh.vertices.addManyAsArray(c.mesh.allocator, 3);
        for (verts, [3]Point{ a, b, d }) |*v, pt| v.* = .{
            .pos = .{ 2 * pt[0] / c.width - 1, 1 - 2 * pt[1] / c.height, 0 },
            .normal = .{ 0, 0, 0 },
            .color = rgba,
        };
    }

    fn quad(c: Canvas, a: Point, b: Point, d: Point, e: Point, rgb: u32) !void {
        try c.tri(a, b, d, rgb);
        try c.tri(a, d, e, rgb);
    }

    fn rect(c: Canvas, x: f32, y: f32, w: f32, h: f32, rgb: u32) !void {
        try c.quad(.{ x, y }, .{ x + w, y }, .{ x + w, y + h }, .{ x, y + h }, rgb);
    }

    fn box(c: Canvas, x: f32, y: f32, w: f32, h: f32, r: f32, rgb: u32) !void {
        // Horizontal strips across the top and bottom quarter-circles.
        const arc = [_]f32{ 0, 0.38268343, 0.70710678, 0.92387953, 1 };
        for (1..arc.len) |i| {
            const dx0 = r * (1 - arc[i - 1]);
            const dx1 = r * (1 - arc[i]);
            const dy0 = r * (1 - arc[arc.len - i]);
            const dy1 = r * (1 - arc[arc.len - 1 - i]);
            for ([_]bool{ true, false }) |top| {
                const a = if (top) y + dy0 else y + h - dy0;
                const b = if (top) y + dy1 else y + h - dy1;
                try c.quad(.{ x + dx0, a }, .{ x + w - dx0, a }, .{ x + w - dx1, b }, .{ x + dx1, b }, rgb);
            }
        }
        if (h > r * 2) try c.rect(x, y + r, w, h - 2 * r, rgb);
    }

    fn plate(c: Canvas, x: f32, y: f32, w: f32, h: f32) !void {
        try c.box(x, y, w, h, 12, ochre);
        try c.box(x + 2, y + 2, w - 4, h - 4, 10, paper);
        try c.box(x + 4, y + 4, w - 8, h - 8, 8, sand);
        try c.box(x + 5, y + 5, w - 10, h - 10, 7, paper);
    }

    fn label(c: Canvas, x: f32, y: f32, s: []const u8, rgb: u32) !void {
        var pen = x + 1;
        for (s) |ch| {
            var last: ?Point = null;
            for (font.glyph(ch)) |pt| {
                if (pt[0] == font.lift[0]) {
                    last = null;
                    continue;
                }
                const b: Point = .{ pen + @as(f32, @floatFromInt(pt[0])), y + 1 + @as(f32, @floatFromInt(pt[1])) };
                if (last) |a| {
                    // Square caps meet at the joints, including diagonal strokes.
                    const delta = b - a;
                    const axis = delta / @as(Point, @splat(@sqrt(@reduce(.Add, delta * delta))));
                    const n: Point = .{ -axis[1], axis[0] };
                    try c.quad(a - axis + n, a - axis - n, b + axis - n, b + axis + n, rgb);
                }
                last = b;
            }
            pen += font.advance(ch);
        }
    }
};

fn counts(c: Canvas, animals: []const u8, guests: []const u8, w: f32) !void {
    try c.plate(margin, margin, w, bar_height);
    // A three-toed track on an enamel badge.
    const x = margin + 25;
    const y = margin + bar_height / 2;
    try c.box(x - 15, y - 14, 30, 28, 13, teal);
    try c.tri(.{ x - 4, y + 6 }, .{ x, y - 11 }, .{ x + 4, y + 6 }, paper);
    try c.tri(.{ x - 10, y - 5 }, .{ x + 2, y + 2 }, .{ x - 3, y + 7 }, paper);
    try c.tri(.{ x + 10, y - 5 }, .{ x + 3, y + 7 }, .{ x - 2, y + 2 }, paper);
    const split = margin + 50 + font.width(animals) + 16;
    try c.label(margin + 50, margin + 16, animals, teal);
    try c.rect(split, margin + 12, 1, 22, ochre);
    try c.label(split + 17, margin + 16, guests, ink);
}

fn playback(c: Canvas, info: Info, tick: []const u8, w: f32) !void {
    const x = c.width - margin - w;
    const y = margin + 16;
    try c.plate(x, margin, w, bar_height);
    if (tick.len > 0) try c.label(x + 18, y, tick, ink);
    const badge = c.width - margin - 124;
    try c.box(badge, margin + 9, 114, 28, 6, if (info.paused) ochre else teal);
    if (info.paused) {
        try c.rect(badge + 10, y, 4, 14, ink);
        try c.rect(badge + 17, y, 4, 14, ink);
        try c.label(badge + 29, y, "PAUSED", ink);
    } else {
        const arrows: u8 = if (info.speed >= 4) 3 else if (info.speed >= 2) 2 else 1;
        for (0..arrows) |i| {
            const left = badge + 50 - 11 * @as(f32, @floatFromInt(arrows - i));
            try c.tri(.{ left, y }, .{ left + 10, y + 7 }, .{ left, y + 14 }, paper);
        }
        var buf: [4]u8 = undefined;
        try c.label(badge + 60, y, try std.fmt.bufPrint(&buf, "{d}X", .{info.speed}), paper);
    }
}

fn meter(c: Canvas, x: f32, y: f32, name: []const u8, value: f32, need: bool) !void {
    const level = @min(@max(value, 0), 1);
    const risk = if (need) level else 1 - level;
    const fill: u32 = if (risk >= 0.8) madder else if (risk >= 0.55) ochre else jade;
    try c.label(x, y, name, ink);
    try c.rect(x + 89, y + 3, 100, 8, sand);
    const amount = @round(level * 100);
    if (amount > 0) try c.rect(x + 89, y + 3, amount, 8, fill);
    var buf: [4]u8 = undefined;
    const percent = try std.fmt.bufPrint(&buf, "{d}%", .{@as(u8, @intFromFloat(amount))});
    try c.label(x + 254 - font.width(percent), y, percent, ink);
}

fn follow(c: Canvas, info: Info, animal: u32) !void {
    const y = margin + bar_height + 10;
    var buf: [24]u8 = undefined;
    const title = try std.fmt.bufPrint(&buf, "FOLLOWING #{d}", .{animal});
    try c.plate(margin, y, 290, 136);
    try c.label(margin + 18, y + 16, title, teal);
    try c.rect(margin + 18, y + 40, 254, 1, ochre);
    try meter(c, margin + 18, y + 52, "HEALTH", info.health, false);
    try meter(c, margin + 18, y + 79, "HUNGER", info.hunger, true);
    try meter(c, margin + 18, y + 106, "THIRST", info.thirst, true);
}

const Hint = struct {
    key: []const u8,
    action: []const u8,
    visible: bool = true,

    fn width(h: Hint) f32 {
        return font.width(h.key) + 24 + font.width(h.action);
    }
};

fn reason(buffer: []u8, name: []const u8) []const u8 {
    var len: usize = 0;
    for (name) |ch| {
        if (len + 2 > buffer.len) break;
        if (len > 0 and std.ascii.isUpper(ch)) {
            buffer[len] = ' ';
            len += 1;
        }
        buffer[len] = if (std.ascii.isAlphanumeric(ch)) std.ascii.toUpper(ch) else ' ';
        len += 1;
    }
    return buffer[0..len];
}

fn reticle(c: Canvas, feedback: Feedback) !u32 {
    const accent: u32 = switch (feedback) {
        .ready => teal,
        .applied => jade,
        .rejected => madder,
    };
    // The ground outline can be hidden by canopy. Leave a small fixed sight
    // at the orbit target as well, with its center clear to show the edit.
    const cx = @floor(c.width / 2);
    const cy = @floor(c.height / 2);
    for ([_]f32{ -11, 4 }) |offset| {
        try c.rect(cx + offset - 1, cy - 2, 9, 4, accent);
        try c.rect(cx + offset, cy - 1, 7, 2, paper);
        try c.rect(cx - 2, cy + offset - 1, 4, 9, accent);
        try c.rect(cx - 1, cy + offset, 2, 7, paper);
    }

    return accent;
}

fn editPlate(c: Canvas, sel: Selection) !void {
    const accent = try reticle(c, sel.feedback);
    var label_buf: [40]u8 = undefined;
    const axis: []const u8 = if (!sel.brush.edge) "" else if (sel.vertical) " Z" else " X";
    const label = try std.fmt.bufPrint(&label_buf, "{s}{s}", .{ sel.brush.title, axis });
    var pos_buf: [24]u8 = undefined;
    const pos = try std.fmt.bufPrint(&pos_buf, "X{d} Z{d}", .{ sel.x, sel.z });
    var why: [42]u8 = undefined;
    const detail = switch (sel.feedback) {
        .ready => "",
        .applied => "APPLIED",
        .rejected => |err| reason(&why, err),
    };
    const base = 52 + font.width(label) + font.width(pos);
    const full = base + 16 + font.width(detail);
    const more = if (full <= c.width - 2 * margin) detail else if (sel.feedback == .rejected and base + 104 <= c.width - 2 * margin) "BLOCKED" else "";
    const w = base + if (more.len != 0) 16 + font.width(more) else @as(f32, 0);
    const x = @floor((c.width - w) / 2);
    const y = c.height - margin - bar_height - 50;
    try c.plate(x, y, w, 42);
    try c.box(x + 10, y + 8, font.width(label) + 18, 26, 5, accent);
    try c.label(x + 19, y + 14, label, paper);
    try c.label(x + font.width(label) + 38, y + 14, pos, ink);
    if (more.len != 0) try c.label(x + base + 2, y + 14, more, accent);
}

// The catalog can include punctuation and UTF-8. Only feed characters
// supported by the single-stroke overlay font to the glyph builder.
fn caption(buf: []u8, name: []const u8, room: f32) []const u8 {
    var n: usize = 0;
    var w: f32 = 0;
    for (name) |byte| {
        const ch = if (std.ascii.isAlphanumeric(byte)) std.ascii.toUpper(byte) else ' ';
        if (ch == ' ' and (n == 0 or buf[n - 1] == ' ')) continue;
        w += font.advance(ch);
        if (w > room or n >= buf.len) break;
        buf[n] = ch;
        n += 1;
    }
    return buf[0..n];
}

// Whole dollars. A signed 64-bit balance takes at most 27 characters
// including separators. Abbreviate only if the full amount won't fit.
fn dollars(buf: *[28]u8, value: i64, room: f32) []const u8 {
    var n = @abs(value);
    var pos = buf.len;
    var digits: usize = 0;
    while (true) {
        if (digits != 0 and digits % 3 == 0) {
            pos -= 1;
            buf[pos] = ',';
        }
        pos -= 1;
        buf[pos] = '0' + @as(u8, @intCast(n % 10));
        digits += 1;
        n /= 10;
        if (n == 0) break;
    }
    pos -= 1;
    buf[pos] = '$';
    if (value < 0) {
        pos -= 1;
        buf[pos] = '-';
    }
    if (font.width(buf[pos..]) <= room) return buf[pos..];
    var divisor: i64 = 1000;
    for ("KMBT") |unit| {
        const short = std.fmt.bufPrint(buf, "{s}${d}{c}", .{ if (value < 0) "-" else "", @abs(@divTrunc(value, divisor)), unit }) catch unreachable;
        if (unit == 'T' or @abs(value) < @as(u64, @intCast(divisor * 1000)) or font.width(short) <= room) return short;
        divisor *= 1000;
    }
    unreachable;
}

fn balance(c: Canvas, x: f32, w: f32, value: []const u8, negative: bool) !void {
    try c.plate(x, margin, w, bar_height);
    try c.box(x + 12, margin + 10, 28, 26, 5, teal);
    try c.label(x + 21, margin + 16, "F", paper);
    try c.label(x + 50, margin + 16, value, if (negative) madder else teal);
}

fn figure(c: Canvas, x: f32, y: f32, w: f32, label: []const u8, value: i64) !void {
    var buf: [28]u8 = undefined;
    const amount = dollars(&buf, value, w - font.width(label) - 10);
    try c.label(x, y, label, ink);
    try c.label(x + w - font.width(amount), y, amount, if (value < 0) madder else teal);
}

fn accounts(c: Canvas, report: finance.Report) !void {
    const w = @min(676, c.width - margin * 2);
    const x = @floor((c.width - w) / 2);
    const y = @floor((c.height - 224) / 2);
    const left = x + 20;
    const right = x + w - 20;
    const column = @floor((w - 74) / 2);
    var buf: [64]u8 = undefined;
    try c.plate(x, y, w, 224);
    try c.label(left, y + 15, "PARK FINANCES", teal);
    const day = try std.fmt.bufPrint(&buf, "DAY {d}", .{report.day});
    try c.label(right - font.width(day), y + 15, day, ink);
    try c.rect(left, y + 39, w - 40, 1, ochre);
    try figure(c, left, y + 50, column, "CASH", report.cash);
    try figure(c, right - column, y + 50, column, "DEBT", report.debt);
    try figure(c, left, y + 75, column, "INCOME", report.income);
    try figure(c, right - column, y + 75, column, "EXPENSES", report.expenses);
    try figure(c, left, y + 100, column, "PROFIT", report.profit);
    try figure(c, right - column, y + 100, column, "YESTERDAY", report.last_profit);
    try c.rect(x + w / 2, y + 47, 1, 70, sand);

    const q = report.quote;
    var money: [28]u8 = undefined;
    const amount = dollars(&money, q.price, 172);
    const current = if (q.share) |share|
        try std.fmt.bufPrint(&buf, "{d}%  {s}", .{ @as(u8, @intFromFloat(@round(share * 100))), amount })
    else
        amount;
    var name: [128]u8 = undefined;
    const suffix: []const u8 = if (q.meal) " MEAL" else "";
    const label = caption(&name, q.name, w - 92 - font.width(current) - font.width(suffix));
    try c.box(x + 12, y + 125, w - 24, 32, 6, teal);
    try c.label(left + 6, y + 134, label, paper);
    if (q.meal) try c.label(left + 6 + font.width(label), y + 134, suffix, paper);
    try c.label(right - font.width(current) - 6, y + 134, current, paper);

    const status = switch (report.feedback) {
        .rejected => |why| reason(buf[0..42], why),
        .ready, .applied => try std.fmt.bufPrint(&buf, "1% DAILY INTEREST  {s}", .{dollars(&money, @import("../finance.zig").interest(report.debt), 160)}),
    };
    try c.label(left, y + 166, status, if (report.feedback == .rejected) madder else ink);
    const loan = try std.fmt.bufPrint(&buf, "L  BORROW {s}", .{dollars(&money, finance.installment, 160)});
    try c.label(left, y + 192, loan, teal);
    const repay = try std.fmt.bufPrint(&buf, "P  REPAY {s}", .{dollars(&money, @min(report.debt, finance.installment), 160)});
    try c.label(right - font.width(repay), y + 192, repay, if (report.debt == 0) ink else teal);

    return shortcuts(c, [_]Hint{
        .{ .key = "TAB", .action = "NEXT" },
        .{ .key = "+ -", .action = "PRICE" },
        .{ .key = "BKSP", .action = "PREV" },
        .{ .key = "F", .action = "DONE" },
    });
}

fn buildPlate(c: Canvas, info: Info, p: Preview, feedback: Feedback) !void {
    const accent = try reticle(c, feedback);
    const mode: []const u8 = switch (p.mode) {
        .build => if (p.door == null) "BUILD" else "DOME 2",
        .door => "DOOR 1",
        .hatch => "HATCH",
        .move => "MOVE",
        .demolish => "REMOVE",
    };
    var label_buf: [128]u8 = undefined;
    const available = c.width - margin * 2;
    const title = caption(&label_buf, p.name, available - font.width(mode) - 64);
    var pos_buf: [40]u8 = undefined;
    const pos = try std.fmt.bufPrint(&pos_buf, "X{d} Z{d}", .{ p.site.x, p.site.z });
    var value_buf: [48]u8 = undefined;
    var amount_buf: [28]u8 = undefined;
    const amount = dollars(&amount_buf, @intCast(p.cost), 165);
    const value = if (p.id != 0)
        try std.fmt.bufPrint(&value_buf, "#{d}  {s} {s}", .{ p.id, if (p.mode == .demolish) "REFUND" else "COST", amount })
    else
        try std.fmt.bufPrint(&value_buf, "COST {s}", .{amount});
    const short = feedback == .ready and p.due == null and p.mode != .demolish and
        p.cost != 0 and info.cash != null and info.cash.? < p.cost;
    var why: [48]u8 = undefined;
    const detail: []const u8 = switch (feedback) {
        .rejected => |err| reason(&why, err),
        else => if (p.due) |due|
            if (due > info.tick)
                try std.fmt.bufPrint(&why, "{d}S LEFT", .{std.math.divCeil(u64, due - info.tick, @import("../clock.zig").HZ) catch unreachable})
            else
                "READY"
        else if (feedback == .applied) "APPLIED" else value,
    };
    const message = if (font.width(detail) + 34 <= available) detail else "BLOCKED";
    const coords = 54 + font.width(pos) + font.width(message) <= available;
    const row = if (coords) 54 + font.width(pos) + font.width(message) else 34 + font.width(message);
    const w = @max(60 + font.width(mode) + font.width(title), row);
    const x = @floor((c.width - w) / 2);
    const y = c.height - margin - bar_height - 76;
    try c.plate(x, y, w, 68);
    try c.box(x + 10, y + 8, font.width(mode) + 18, 26, 5, if (p.mode == .demolish) madder else accent);
    try c.label(x + 19, y + 14, mode, paper);
    try c.label(x + font.width(mode) + 38, y + 14, title, ink);
    if (coords) try c.label(x + 17, y + 40, pos, ink);
    try c.label(x + w - font.width(message) - 17, y + 40, message, if (short) madder else accent);

    return shortcuts(c, [_]Hint{
        .{ .key = "ENTER", .action = if (p.mode == .demolish) "REMOVE" else "APPLY" },
        .{ .key = "TAB", .action = "NEXT" },
        .{ .key = "R", .action = "TURN", .visible = p.mode != .hatch and p.mode != .demolish },
        .{ .key = "I", .action = if (p.mode == .hatch) "BUILD" else "HATCH" },
        .{ .key = "V", .action = "MOVE" },
        .{ .key = "X", .action = "REMOVE" },
        .{ .key = "O", .action = if (p.open) "CLOSE" else "OPEN" },
        .{ .key = "L", .action = "LANDING" },
        .{ .key = "SPACE", .action = if (info.paused) "PLAY" else "PAUSE" },
        .{ .key = "C", .action = "DONE" },
    });
}

fn total(c: Canvas, x: f32, y: f32, name: []const u8, count: u64) !void {
    var buf: [32]u8 = undefined;
    var number = try std.fmt.bufPrint(&buf, "{d}", .{count});
    if (font.width(number) + font.width(name) + 8 > 282) {
        var n = count;
        for ("KMBT") |unit| {
            n /= 1000;
            number = try std.fmt.bufPrint(&buf, "{d}{c}", .{ n, unit });
            if (font.width(number) + font.width(name) + 8 <= 282) break;
        }
    }
    try c.label(x, y, name, ink);
    try c.label(x + 282 - font.width(number), y, number, teal);
}

fn guestDetails(c: Canvas, g: visits.Guest, y: f32) !void {
    const x = c.width - margin - 290;
    try c.plate(x, y, 290, 274);
    var buf: [128]u8 = undefined;
    const left = x + 18;
    try c.label(left, y + 16, caption(&buf, g.age, 100), teal);
    const taste = caption(&buf, g.taste, 130);
    try c.label(left + 254 - font.width(taste), y + 16, taste, ink);
    try c.rect(left, y + 39, 254, 1, ochre);
    try meter(c, left, y + 51, "MOOD", g.rating, false);
    try c.box(x + 12, y + 73, 266, 28, 5, teal);
    try c.label(left + 5, y + 80, caption(&buf, g.thought, 244), paper);
    try meter(c, left, y + 112, "HUNGER", g.hunger, true);
    try meter(c, left, y + 136, "THIRST", g.thirst, true);
    try meter(c, left, y + 160, "BLADDER", g.bladder, true);
    try meter(c, left, y + 184, "ENERGY", g.energy, false);
    try c.rect(left, y + 209, 254, 1, sand);
    try figure(c, left, y + 221, 254, "TICKET", g.ticket);
    try figure(c, left, y + 245, 254, "SPENT", g.spent);
}

fn visitorCards(c: Canvas, report: visits.Report, paused: bool) !void {
    const y: f32 = margin + bar_height + 10;
    const x: f32 = if (report.guest != null) margin else @floor((c.width - 318) / 2);
    const left = x + 18;
    const right = left + 282;
    const rows: f32 = if (report.guest != null) 172 else 49;
    try c.plate(x, y, 318, rows + 128);
    if (report.guest) |g| {
        var buf: [128]u8 = undefined;
        const id = try std.fmt.bufPrint(&buf, "PARTY #{d}", .{g.party});
        try c.label(left, y + 15, id, teal);
        const index = try std.fmt.bufPrint(&buf, "{d} OF {d}", .{ g.member + 1, g.size });
        try c.label(right - font.width(index), y + 15, index, ink);
        const home: []const u8 = if (g.tourist) "TOURIST" else "LOCAL";
        try c.label(left, y + 40, caption(&buf, g.group, 175), ink);
        try c.label(right - font.width(home), y + 40, home, ink);

        try c.box(x + 12, y + 64, 294, 56, 6, if (g.phase == .stranded) madder else teal);
        const phase = caption(&buf, switch (g.phase) {
            .transit => "BUS TRANSIT",
            .assisted => "MEDICAL",
            else => @tagName(g.phase),
        }, 138);
        try c.label(left + 5, y + 73, phase, paper);
        const clock: []const u8 = switch (g.phase) {
            .queuing => "WAIT",
            .riding, .serving => "LEFT",
            else => "VISIT",
        };
        const timer = try std.fmt.bufPrint(&buf, "{s} {d}S", .{ clock, g.seconds });
        if (font.width(timer) <= 138) try c.label(right - 5 - font.width(timer), y + 73, timer, paper);
        try c.label(left + 5, y + 97, caption(&buf, g.destination, 272), paper);
        try figure(c, left, y + 131, 282, "PARTY CASH", g.purse);
        try total(c, left, y + 155, "SPECIES SEEN", g.species);
        try guestDetails(c, g, y);
    } else {
        try c.label(left, y + 17, if (report.open) "WAITING FOR GUESTS" else "PARK CLOSED", teal);
    }
    const at = y + rows;
    try c.rect(left, at + 7, 282, 1, ochre);
    try c.label(left, at + 16, "PARK TOTALS", teal);
    try total(c, left, at + 39, "ADMITTED", report.stats.admissions);
    try total(c, left, at + 60, "PURCHASES", report.stats.purchases);
    try total(c, left, at + 81, "QUEUE JOINS", report.stats.queued);
    try total(c, left, at + 102, "TOURS", report.stats.tours);

    return shortcuts(c, [_]Hint{
        .{ .key = "TAB", .action = "PARTY", .visible = report.guest != null },
        .{ .key = "N", .action = "MEMBER", .visible = report.guest != null },
        .{ .key = "SPACE", .action = if (paused) "PLAY" else "PAUSE" },
        .{ .key = "RMB", .action = "ORBIT", .visible = report.guest != null },
        .{ .key = "F", .action = "FINANCES" },
        .{ .key = "G", .action = "DONE" },
    });
}

fn workerDetails(c: Canvas, x: f32, y: f32, worker: staff.Worker) !void {
    const left = x + 18;
    const right = left + 282;
    var buf: [48]u8 = undefined;
    const number = try std.fmt.bufPrint(&buf, "#{d}", .{worker.number});
    try c.label(right - font.width(number), y + 15, number, ink);
    const room = 272 - font.width(number);
    try c.label(left, y + 15, caption(&buf, @tagName(worker.role), room), teal);
    try c.box(x + 12, y + 39, 294, 29, 6, if (worker.blocked) madder else teal);
    const mode = if (worker.blocked) "BLOCKED" else @tagName(worker.phase);
    try c.label(left + 5, y + 46, caption(&buf, mode, 133), paper);
    const task = switch (worker.phase) {
        .outbound, .working, .returning => caption(&buf, @tagName(worker.task), 128),
        .boarding, .driving, .calling, .touring => try std.fmt.bufPrint(&buf, "{d} RIDERS", .{worker.seats}),
        .idle => if (worker.position == null) "NO ACCESS" else if (worker.parked) "AT BASE" else "ON CALL",
    };
    try c.label(right - 5 - font.width(task), y + 46, task, paper);
    try total(c, left, y + 78, "POST", worker.lot);
    if (worker.shift) |shift| {
        const change = try std.fmt.bufPrint(&buf, "{d}S", .{worker.seconds});
        try c.label(left, y + 102, if (shift == 0) "EARLY SHIFT" else "LATE SHIFT", ink);
        const status: []const u8 = if (worker.handover) "HANDOVER" else if (font.width(change) <= 136) change else "ON DUTY";
        try c.label(right - font.width(status), y + 102, status, teal);
    } else {
        try c.label(left, y + 102, "FIXED SHIFT", ink);
    }
    if (worker.role == .bus or worker.role == .tour) {
        try total(c, left, y + 126, "TRIPS", worker.trips);
    } else {
        try total(c, left, y + 126, "JOBS DONE", worker.finished);
    }
}

fn staffCards(c: Canvas, report: staff.Report, paused: bool) !void {
    const y: f32 = margin + bar_height + 10;
    const left = margin + 18;
    var buf: [64]u8 = undefined;
    try c.plate(margin, y, 318, 300);
    try c.label(left, y + 15, "STAFF", teal);
    const status: []const u8 = if (report.fixed()) "FIXED" else "PER DAY";
    try c.label(left + 282 - font.width(status), y + 15, status, ink);
    try c.box(margin + 12, y + 39, 294, 29, 6, teal);
    var money: [28]u8 = undefined;
    const cost = if (report.role != null) dollars(&money, report.wage, 86) else "SALARY";
    try c.label(left + 5, y + 46, caption(&buf, if (report.role) |role| @tagName(role) else "MEDICAL", 260 - font.width(cost)), paper);
    try c.label(left + 277 - font.width(cost), y + 46, cost, paper);
    try total(c, left, y + 78, "EMPLOYED", report.filled);
    try total(c, left, y + 102, "VACANCIES", report.capacity -| report.filled);
    const feedback: []const u8 = switch (report.feedback) {
        .rejected => |why| reason(buf[0..21], why),
        .applied => "ROSTER UPDATED",
        .ready => if (report.capacity == 0) "NO COMPLETED POSTS" else if (report.fixed()) "FIXED STAFFING" else "+ HIRE   - DISMISS",
    };
    try c.label(left, y + 126, feedback, if (report.feedback == .rejected) madder else teal);
    try c.rect(left, y + 151, 282, 1, ochre);
    try c.label(left, y + 163, "STAFF HOUSING", teal);
    const bill = &report.bill;
    const beds = try std.fmt.bufPrint(&buf, "{d} OF {d}", .{ bill.lodged, bill.beds });
    try c.label(left, y + 188, "BEDS", ink);
    try c.label(left + 282 - font.width(beds), y + 188, beds, teal);
    try total(c, left, y + 210, "IN HOTELS", bill.hotel);
    try total(c, left, y + 232, "COMMUTERS", bill.commuters);
    try figure(c, left, y + 254, 282, "TRAVEL PER DAY", @intCast(bill.transport));
    try figure(c, left, y + 276, 282, "WAGES PER DAY", @intCast(bill.crew_wages));

    const x = c.width - margin - 318;
    const right = x + 18;
    try c.plate(x, y, 318, 300);
    if (report.worker) |worker| {
        try workerDetails(c, x, y, worker);
    } else {
        try c.label(right, y + 15, "NO STAFF ON DUTY", teal);
        if (report.capacity == 0) {
            try c.label(right, y + 49, "COMPLETE A BUILDING", ink);
            try c.label(right, y + 73, "FOR THIS DEPARTMENT", ink);
        } else {
            try c.label(right, y + 49, "+ TO FILL A VACANCY", ink);
        }
    }
    try c.rect(right, y + 151, 282, 1, ochre);
    try c.label(right, y + 163, "PARK OPERATIONS", teal);
    try total(c, right, y + 188, "OPEN ORDERS", report.orders);
    try total(c, right, y + 210, "BUS LINES", report.lines);
    try total(c, right, y + 232, "ABOARD NOW", report.aboard);
    try total(c, right, y + 254, "BUS BOARDINGS", report.boardings);
    try total(c, right, y + 276, "SAFARIS", report.tours);
    return shortcuts(c, [_]Hint{
        .{ .key = "TAB", .action = "ROLE" },
        .{ .key = "N", .action = "NEXT", .visible = report.filled > 1 },
        .{ .key = "BKSP", .action = "PREV" },
        .{ .key = "SPACE", .action = if (paused) "PLAY" else "PAUSE" },
        .{ .key = "J", .action = "DONE" },
    });
}

fn hints(c: Canvas, info: Info) !void {
    if (info.editing) |brush| {
        if (info.building) |p| return buildPlate(c, info, p, brush.feedback);
        try editPlate(c, brush);
        return shortcuts(c, [_]Hint{
            .{ .key = "TAB", .action = "TOOL" },
            .{ .key = "ENTER", .action = "APPLY" },
            .{ .key = "R", .action = "TURN", .visible = brush.brush.edge },
            .{ .key = "L", .action = "LANDING" },
            .{ .key = "WASD", .action = "PAN" },
            .{ .key = "SPACE", .action = if (info.paused) "PLAY" else "PAUSE" },
            .{ .key = "B", .action = "DONE" },
        });
    }
    return shortcuts(c, [_]Hint{
        .{ .key = "B", .action = "EDIT" },
        .{ .key = "C", .action = "BUILD", .visible = info.can_build },
        .{ .key = "F", .action = "FINANCES", .visible = info.cash != null },
        .{ .key = "G", .action = "GUESTS", .visible = info.can_build },
        .{ .key = "J", .action = "STAFF", .visible = info.can_build },
        .{ .key = "SPACE", .action = if (info.paused) "PLAY" else "PAUSE" },
        .{ .key = ".", .action = "STEP", .visible = info.paused },
        .{ .key = "TAB", .action = if (info.following == null) "FOLLOW" else "NEXT" },
        .{ .key = "M", .action = "MAP" },
        .{ .key = "WASD", .action = "PAN" },
        .{ .key = "RMB", .action = "ORBIT" },
        .{ .key = "WHEEL", .action = "ZOOM" },
        .{ .key = "1 2 4", .action = "SPEED" },
        .{ .key = "HOME", .action = "RESET" },
        .{ .key = "H", .action = "HIDE" },
    });
}

// Keep the last shortcut visible even on the smallest windows.
fn shortcuts(c: Canvas, items: anytype) !void {
    const last = items[items.len - 1];
    var w = 30 + last.width();
    var visible: [items.len]Hint = undefined;
    var shown: usize = 0;
    for (items[0 .. items.len - 1]) |h| {
        if (!h.visible) continue;
        if (w + 20 + h.width() > c.width - margin * 2) break;
        w += 20 + h.width();
        visible[shown] = h;
        shown += 1;
    }
    visible[shown] = last;
    const y = c.height - margin - bar_height;
    var x = @floor((c.width - w) / 2);
    try c.plate(x, y, w, bar_height);
    x += 15;
    for (visible[0 .. shown + 1]) |h| {
        const key_w = font.width(h.key) + 16;
        try c.box(x, y + 10, key_w, 26, 5, teal);
        try c.label(x + 8, y + 16, h.key, paper);
        try c.label(x + key_w + 8, y + 16, h.action, ink);
        x += h.width() + 20;
    }
}

pub fn add(mesh: *geo.Mesh, width: u32, height: u32, info: Info) !void {
    if (width < 160 or height < 90) return;
    const w: f32 = @floatFromInt(width);
    const h: f32 = @floatFromInt(height);
    var scale = if (info.editing != null and (width < 230 or height < 120)) @as(f32, 0.375) else if (width < 720 or height < 400) 0.5 else @max(1, @round(@min(w / 640, h / 360)) / 2);
    if (info.finances != null) scale = @min(scale, w / 640, h / 360);
    if (info.visitors != null or info.roster != null) scale = @min(scale, w / 800, h / 450);
    const c: Canvas = .{ .mesh = mesh, .width = w / scale, .height = h / scale };
    var a: [28]u8 = undefined;
    var g: [28]u8 = undefined;
    var t: [25]u8 = undefined;
    const animals = try std.fmt.bufPrint(&a, "{d} DINOS", .{info.dinos});
    const guests = try std.fmt.bufPrint(&g, "{d} GUESTS", .{info.guests});
    const tick = try std.fmt.bufPrint(&t, "TICK {d}", .{info.tick});
    const left = 101 + font.width(animals) + font.width(guests);
    const right = 158 + font.width(tick);
    var cash: [28]u8 = undefined;
    const amount = if (info.cash) |v| dollars(&cash, v, @min(220, c.width - 250)) else "";
    const funds = if (info.cash != null) 67 + font.width(amount) + margin else 0;
    const show_tick = left + funds + right + 3 * margin <= c.width;
    const clock_w = if (show_tick) right else 134;
    const show_counts = left + funds + clock_w + 3 * margin <= c.width;
    if (show_counts) try counts(c, animals, guests, left);
    if (info.cash) |v| {
        if (funds + clock_w + 2 * margin <= c.width)
            try balance(c, if (show_counts) left + 2 * margin else margin, funds - margin, amount, v < 0);
    }
    try playback(c, info, if (show_tick) tick else "", clock_w);
    if (info.finances) |report| return accounts(c, report);
    if (info.visitors) |report| return visitorCards(c, report, info.paused);
    if (info.roster) |report| return staffCards(c, report, info.paused);
    if (info.following) |id| {
        if (c.height >= 286) try follow(c, info, id);
    }
    try hints(c, info);
}

test "plates append unlit clip-space triangles and leave the world untouched" {
    const t = std.testing;
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    const defaults: Info = .{ .guests = 213, .dinos = 17, .tick = 6840, .speed = 1, .paused = false, .following = null };
    try mesh.tri(.{ 0, 0, 1 }, .{ 1, 0, 1 }, .{ 0, 1, 1 }, paper);
    const world = mesh.vertices.items[0..3].*;
    try add(&mesh, 0, 720, defaults);
    try t.expectEqual(3, mesh.vertices.items.len);
    try add(&mesh, 1280, 720, defaults);
    try t.expectEqualDeep(world, mesh.vertices.items[0..3].*);
    const ordinary = mesh.vertices.items.len;
    try t.expect(ordinary > 3);
    var detail = defaults;
    detail.following = 12;
    detail.health = 0.91;
    detail.thirst = 0.67;
    detail.hunger = 0.89;
    detail.speed = 4;
    mesh.clear();
    try add(&mesh, 1280, 720, detail);
    try t.expect(mesh.vertices.items.len > ordinary);

    detail.guests = std.math.maxInt(usize);
    detail.dinos = detail.guests;
    detail.tick = std.math.maxInt(u64);
    detail.following = std.math.maxInt(u32);
    detail.health = 1.2;
    detail.thirst = -0.01;
    detail.paused = true;
    const sizes = [_][2]u32{ .{ 160, 90 }, .{ 320, 240 }, .{ 799, 423 }, .{ 1280, 720 }, .{ 1920, 1080 }, .{ 3840, 2160 } };
    for ([_]Info{ defaults, detail }) |info| {
        for (sizes) |size| {
            mesh.clear();
            try add(&mesh, size[0], size[1], info);
            try t.expect(mesh.vertices.items.len > 0 and mesh.vertices.items.len % 3 == 0);
            for (mesh.vertices.items) |v| {
                try t.expectEqual(@as(f32, -1), v.color[3]);
                try t.expectEqual(@as(f32, 0), v.pos[2]);
                try t.expect(@abs(v.pos[0]) <= 1 and @abs(v.pos[1]) <= 1);
                try t.expectEqual(geo.Vec{ 0, 0, 0 }, v.normal);
            }
        }
    }
}

test "lettering has no zero-length strokes and keeps numerals tabular" {
    const t = std.testing;
    for ("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.#%$+-,") |ch| {
        var prev = font.lift;
        for (font.glyph(ch)) |pt| {
            try t.expect(!std.meta.eql(pt, prev));
            if (pt[0] != font.lift[0]) try t.expect(pt[0] <= 8 and pt[1] <= 12);
            prev = pt;
        }
        try t.expect(prev[0] != font.lift[0]);
    }
    try t.expectEqual(font.width("1111"), font.width("8888"));
}

test "editing coordinates and error labels stay on the screen" {
    const t = std.testing;
    var bytes: [40]u8 = undefined;
    try t.expectEqualStrings("OCCUPIED BY RESIDENT", reason(&bytes, "OccupiedByResident"));
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    var info = Info{
        .guests = 0,
        .dinos = 0,
        .tick = 0,
        .speed = 1,
        .paused = false,
        .following = null,
        .editing = .{
            .x = 1023,
            .z = 1023,
            .brush = .{ .tool = .high_fence, .title = "HIGH FENCE", .edge = true },
            .vertical = true,
            .feedback = .ready,
        },
    };
    const sizes = [_][2]u32{ .{ 160, 90 }, .{ 320, 240 }, .{ 800, 450 }, .{ 1280, 720 } };
    for ([_]Feedback{ .ready, .applied, .{ .rejected = "OccupiedByResident" }, .{ .rejected = "Unsupported_Values!123" } }) |status| {
        info.editing.?.feedback = status;
        for (sizes) |size| {
            mesh.clear();
            try add(&mesh, size[0], size[1], info);
            try t.expect(mesh.vertices.items.len > 0 and mesh.vertices.items.len % 3 == 0);
            for (mesh.vertices.items) |v| {
                try t.expect(@abs(v.pos[0]) <= 1 and @abs(v.pos[1]) <= 1);
            }
        }
    }
}

test "construction labels fit small screens, long names and unsupported catalog punctuation" {
    const t = std.testing;
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    var info = Info{
        .guests = 0,
        .dinos = 0,
        .tick = 12,
        .speed = 1,
        .paused = false,
        .following = null,
        .editing = .{ .x = 1023, .z = 1023, .brush = .{ .tool = .path, .title = "PATH" }, .vertical = false, .feedback = .ready },
        .building = .{ .site = .{ .x = 1023, .z = 1023 }, .name = "R&D Workshop – Museum Annex With A Long Custom Name And Unusual Punctuation", .size = .{ 1, 1 }, .mode = .build, .cost = 200_000_000, .open = true },
    };
    const sizes = [_][2]u32{ .{ 160, 90 }, .{ 230, 120 }, .{ 320, 240 }, .{ 800, 450 }, .{ 1280, 720 } };
    for ([_]Feedback{ .ready, .applied, .{ .rejected = "BuildingSiteBlockedByResidentsOnPath" } }) |status| {
        info.editing.?.feedback = status;
        if (status == .applied) info.building.?.due = 332;
        for (sizes) |size| {
            mesh.clear();
            try add(&mesh, size[0], size[1], info);
            try t.expect(mesh.vertices.items.len > 0);
            for (mesh.vertices.items) |v| try t.expect(@abs(v.pos[0]) <= 1 and @abs(v.pos[1]) <= 1);
        }
    }
}

test "finance panel and cash badge handle negative and large balances on narrow windows" {
    const t = std.testing;
    var buf: [28]u8 = undefined;
    try t.expectEqualStrings("$0", dollars(&buf, 0, 250));
    try t.expectEqualStrings("-$1,200", dollars(&buf, -1200, 250));
    try t.expectEqualStrings("-$9,223,372,036,854,775,808", dollars(&buf, std.math.minInt(i64), 640));
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    var info = Info{
        .guests = 128,
        .dinos = 12,
        .tick = 42,
        .speed = 1,
        .paused = false,
        .following = null,
        .cash = std.math.minInt(i64),
        .finances = .{
            .day = std.math.maxInt(u64),
            .cash = std.math.minInt(i64),
            .debt = 250000,
            .income = 0,
            .expenses = std.math.maxInt(i64),
            .profit = std.math.minInt(i64),
            .last_profit = std.math.maxInt(i64),
            .quote = .{ .name = "Resort & Grill With A Very Long Title", .price = 4_000_000, .meal = true },
            .feedback = .ready,
        },
    };
    const sizes = [_][2]u32{ .{ 160, 90 }, .{ 230, 120 }, .{ 320, 240 }, .{ 800, 450 }, .{ 1280, 720 } };
    for ([_]Feedback{ .ready, .{ .rejected = "NotEnoughCash" } }) |status| {
        info.finances.?.feedback = status;
        if (status == .rejected) info.finances.?.quote = .{ .name = "Child ticket", .price = 150, .share = 0.5 };
        for (sizes) |size| {
            mesh.clear();
            try add(&mesh, size[0], size[1], info);
            try t.expect(mesh.vertices.items.len > 0);
            for (mesh.vertices.items) |v| try t.expect(@abs(v.pos[0]) <= 1 and @abs(v.pos[1]) <= 1);
        }
    }
}

test "guest inspector cards and totals stay visible at small sizes with zero or many visitors" {
    const t = std.testing;
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    var info = Info{
        .guests = 0,
        .dinos = 3,
        .tick = 0,
        .speed = 2,
        .paused = false,
        .following = null,
        .cash = 2_000,
        .visitors = .{ .stats = .{ .admissions = std.math.maxInt(u32), .queued = std.math.maxInt(u64), .purchases = std.math.maxInt(u64) }, .open = false },
    };
    const sizes = [_][2]u32{ .{ 160, 90 }, .{ 230, 120 }, .{ 320, 240 }, .{ 800, 450 }, .{ 1280, 720 }, .{ 3840, 2160 } };
    for (0..5) |i| {
        info.visitors.?.open = i != 0;
        if (i == 2) info.visitors.?.guest = .{
            .party = std.math.maxInt(u32),
            .member = 4,
            .size = 5,
            .group = "single_parent",
            .tourist = true,
            .age = "senior",
            .taste = "learner",
            .purse = std.math.maxInt(u32),
            .ticket = 1_000_000,
            .spent = 4_000_000,
            .phase = .stranded,
            .destination = "An unusually long guest destination – near the visitor center",
            .seconds = std.math.maxInt(u64),
            .species = 255,
            .hunger = 0.75,
            .thirst = 0.01,
            .energy = 1,
            .bladder = 0.99,
            .rating = 0.23,
            .thought = "no_restroom",
            .visible = true,
            .position = .{ 1, 2, 3 },
        };
        if (i == 3) info.visitors.?.guest.?.phase = .transit;
        if (i == 4) info.visitors.?.guest.?.phase = .assisted;
        for (sizes) |size| {
            mesh.clear();
            try add(&mesh, size[0], size[1], info);
            try t.expect(mesh.vertices.items.len > 0);
            for (mesh.vertices.items) |v| try t.expect(@abs(v.pos[0]) <= 1 and @abs(v.pos[1]) <= 1);
        }
    }
}

test "staff panel fits narrow windows with no jobs, a full bus and fixed staffing" {
    const t = std.testing;
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    var info = Info{
        .guests = 23,
        .dinos = 3,
        .tick = 370,
        .speed = 1,
        .paused = true,
        .following = null,
        .cash = -1_000,
        .roster = .{
            .role = .guest_services,
            .wage = 100,
            .capacity = 0,
            .filled = 0,
            .bill = .{ .beds = 32, .lodged = 32, .commuters = 9, .transport = 1350, .crew_wages = 4930 },
            .orders = 1024,
            .lines = 12,
            .aboard = 200,
            .boardings = std.math.maxInt(u64),
            .tours = 100,
            .feedback = .ready,
        },
    };
    for (0..3) |page| {
        const report = &info.roster.?;
        if (page == 1) {
            report.role = .bus_depot;
            report.capacity = 10;
            report.filled = 9;
            report.feedback = .{ .rejected = "CannotDismissOccupiedVehicle" };
            report.worker = .{
                .role = .bus,
                .number = 9,
                .lot = 200,
                .phase = .driving,
                .task = .patrol,
                .shift = 0,
                .seconds = 18,
                .handover = true,
                .blocked = false,
                .seats = 24,
                .trips = 500,
                .finished = 0,
                .vehicle = true,
                .position = .{ 1, 2, 3 },
            };
        }
        if (page == 2) {
            report.role = null;
            report.feedback = .ready;
            report.worker.?.role = .medic;
            report.worker.?.shift = null;
            report.worker.?.phase = .outbound;
            report.worker.?.task = .medical;
        }
        for ([_][2]u32{ .{ 160, 90 }, .{ 230, 120 }, .{ 800, 450 }, .{ 3840, 2160 } }) |size| {
            mesh.clear();
            try add(&mesh, size[0], size[1], info);
            try t.expect(mesh.vertices.items.len > 0);
            for (mesh.vertices.items) |v| try t.expect(@abs(v.pos[0]) <= 1 and @abs(v.pos[1]) <= 1);
        }
    }
}
