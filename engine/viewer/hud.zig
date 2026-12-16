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
const bar_height = 64;

const prefs = @import("preferences.zig");
const minimap = @import("minimap.zig");
const Simulation = @import("../simulation.zig").Simulation;
const events = @import("../events.zig");
const Orbit = @import("camera.zig").Orbit;
const Tools = @import("build_tools.zig").Tools;
const brushes = @import("edit.zig").brushes;
const Text = []const u8;
const print = std.fmt.bufPrint;

pub const Page = enum { game, graphics, settings, controls };
pub const Panel = enum { none, journal, advice, inspection };
pub const TitleAction = enum { new, starter, showcase, resume_park, settings, credits, next, previous };
pub const Action = union(enum) {
    title: TitleAction,
    island: @import("islands.zig").Action,
    credit: @import("credits.zig").Action,
    to_title,
    file: @import("browser.zig").Action,
    block,
    menu,
    close,
    quit,
    reset,
    minimap,
    labels,
    quality: u8,
    model_detail: u8,
    render_scale: u8,
    msaa: u8,
    glow,
    shadow: u8,
    clutter: u8,
    view_range: u8,
    surface: u8,
    night: u8,
    stats,
    autosave,
    quicksave,
    home,
    map,
    jump,
    inspect,
    terrain,
    build,
    hatch,
    animals,
    advice,
    journal,
    gate,
    move,
    remove,
    previous,
    next,
    member,
    rotate,
    apply,
    landing,
    key: u32,
    speed: u8,
    select: usize,
    scale: f32,
    page: Page,
    rebind: usize,
    scroll: i32,
    advice_action: usize,
    topic: u8,
};

pub const Rect = struct {
    x: f32,
    y: f32,
    w: f32,
    h: f32,
    pub fn contains(r: Rect, x: f32, y: f32) bool {
        return x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h;
    }
};

pub const Hit = struct { action: Action, rect: Rect };
pub const Ui = struct {
    at_title: bool = false,
    seed: ?u64 = null,
    browser: @import("browser.zig").Browser = .{},
    settings: prefs.Preferences = .{},
    fps: u32 = 0,
    scale: f32 = 1,
    mouse: Point = .{ -1, -1 },
    pressed: ?Action = null,
    panel: Panel = .none,
    topic: u8 = 0,
    menu: ?Page = null,
    rebinding: ?usize = null,
    scroll: usize = 0,
    inspected: ?u32 = null,
    has_cursor: bool = false,
    hits: [96]Hit = undefined,
    used: usize = 0,
    map: minimap.Map = .{},
    journal: [48]events.Event = undefined,
    entries: usize = 0,
    unread: usize = 0,
    notice: [128]u8 = undefined,
    notice_len: usize = 0,
    remaining: f32 = 0,

    pub fn message(self: *Ui, text: Text) void {
        const n = @min(self.notice.len, text.len);
        @memcpy(self.notice[0..n], text[0..n]);
        self.notice_len = n;
        self.remaining = 3;
    }
    pub fn record(self: *Ui, event: events.Event) void {
        switch (event.kind) {
            .rejected, .day, .completed, .hatched, .hatch_failed, .park_opened, .park_closed, .demolished, .urgent, .death, .overdrawn, .borrowed, .repaid, .staff_changed, .incubating, .relocated, .sold, .building_started, .work_done, .trip_blocked => {},
            else => return,
        }
        self.journal[self.entries % self.journal.len] = event;
        self.entries += 1;
        if (self.panel != .journal) self.unread = @min(99, self.unread + 1);
    }
    pub fn hit(self: *const Ui, x: f32, y: f32) ?Hit {
        var i = self.used;
        while (i > 0) {
            i -= 1;
            const h = self.hits[i];
            if (h.rect.contains(x, y)) return h;
        }
        return null;
    }
    pub fn scrollBy(self: *Ui, delta: i32) void {
        const rows = if (self.menu == .controls) prefs.actions.len else @min(self.entries, self.journal.len);
        const visible: usize = if (self.menu == .controls) 8 else 7;
        self.scroll = @intCast(std.math.clamp(@as(i64, @intCast(self.scroll)) + delta, 0, @as(i64, @intCast(rows -| visible))));
    }
};

fn f(n: anytype) f32 {
    return @floatFromInt(n);
}

pub const Canvas = struct {
    ui: *Ui,
    mesh: *geo.Mesh,
    width: f32,
    height: f32,

    pub fn tri(c: Canvas, a: Point, b: Point, d: Point, rgb: u32) !void {
        var rgba = geo.color(rgb);
        rgba[3] = -1;
        const verts = try c.mesh.vertices.addManyAsArray(c.mesh.allocator, 3);
        for (verts, [3]Point{ a, b, d }) |*v, pt| v.* = .{
            .pos = .{ 2 * pt[0] / c.width - 1, 1 - 2 * pt[1] / c.height, 0 },
            .normal = .{ 0, 0, 0 },
            .color = rgba,
        };
    }

    pub fn quad(c: Canvas, a: Point, b: Point, d: Point, e: Point, rgb: u32) !void {
        try c.tri(a, b, d, rgb);
        try c.tri(a, d, e, rgb);
    }

    pub fn rect(c: Canvas, x: f32, y: f32, w: f32, h: f32, rgb: u32) !void {
        try c.quad(.{ x, y }, .{ x + w, y }, .{ x + w, y + h }, .{ x, y + h }, rgb);
    }

    pub fn box(c: Canvas, x: f32, y: f32, w: f32, h: f32, r: f32, rgb: u32) !void {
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

    pub fn plate(c: Canvas, x: f32, y: f32, w: f32, h: f32) !void {
        _ = c.area(x, y, w, h, .block);
        try c.box(x + 1, y + 3, w, h, 12, 0x473d32);
        try c.box(x, y, w, h, 12, ochre);
        try c.box(x + 2, y + 2, w - 4, h - 4, 10, paper);
        try c.box(x + 4, y + 4, w - 8, h - 8, 8, sand);
        try c.box(x + 5, y + 5, w - 10, h - 10, 7, paper);
    }

    pub fn label(c: Canvas, x: f32, y: f32, s: []const u8, rgb: u32) !void {
        try font.draw(c.mesh, c.width, c.height, x, y, s, rgb, 14, .sans);
    }

    pub fn area(c: Canvas, x: f32, y: f32, w: f32, h: f32, action: Action) bool {
        const r = Rect{ .x = x, .y = y, .w = w, .h = h };
        const u = c.ui;
        u.hits[u.used] = .{ .rect = r, .action = action };
        u.used += 1;
        return r.contains(u.mouse[0], u.mouse[1]);
    }

    pub fn text(c: Canvas, x: f32, y: f32, s: Text, size: f32, rgb: u32) !void {
        try font.draw(c.mesh, c.width, c.height, x, y, s, rgb, size, .sans);
    }
    pub fn title(c: Canvas, x: f32, y: f32, s: Text, size: f32, rgb: u32) !void {
        try font.draw(c.mesh, c.width, c.height, x, y, s, rgb, size, .serif);
    }
    pub fn picture(c: Canvas, x: f32, y: f32, side: f32, id: Text) !void {
        try font.picture(c.mesh, c.width, c.height, x, y, side, id);
    }
    pub fn centered(c: Canvas, x: f32, y: f32, w: f32, s: Text, size: f32, rgb: u32) !void {
        const pixels = font.measure(s, size, .sans);
        const scale = @min(1, (w - 6) / @max(1, pixels));
        try c.text(x + (w - pixels * scale) / 2, y + size * (1 - scale) / 2, s, size * scale, rgb);
    }
    pub fn button(c: Canvas, x: f32, y: f32, w: f32, h: f32, s: Text, action: Action, on: bool) !void {
        const hot = c.area(x, y, w, h, action);
        const down = hot and c.ui.pressed != null and std.meta.eql(c.ui.pressed.?, action);
        const fg: u32 = if (on or hot) paper else teal;
        try c.box(x, y, w, h, 6, if (hot) ochre else teal);
        try c.box(x + 1, y + 1, w - 2, h - 2, 5, if (down) ink else if (hot) jade else if (on) teal else paper);
        try c.centered(x, y + (h - 12) / 2, w, s, 12, fg);
    }

    pub fn paragraph(c: Canvas, x: f32, y: f32, w: f32, s: Text, max_lines: usize) !void {
        var rest = s;
        for (0..max_lines) |i| {
            if (rest.len == 0) break;
            var n: usize = 0;
            var it = std.mem.tokenizeScalar(u8, rest, ' ');
            while (it.next()) |word| {
                const end = @intFromPtr(word.ptr) - @intFromPtr(rest.ptr) + word.len;
                if (font.measure(rest[0..end], 12, .sans) > w) break;
                n = end;
            }
            if (n == 0) break;
            try c.text(x, y + f(i) * 21, rest[0..n], 12, ink);
            rest = std.mem.trimStart(u8, rest[n..], " ");
        }
    }
};
fn meter(c: Canvas, x: f32, y: f32, name: []const u8, value: f32, need: bool) !void {
    const level = @min(@max(value, 0), 1);
    const risk = if (need) level else 1 - level;
    const fill: u32 = if (risk >= 0.8) madder else if (risk >= 0.55) ochre else jade;
    try c.label(x, y, name, ink);
    try c.rect(x + 98, y + 3, 100, 8, sand);
    const amount = @round(level * 100);
    if (amount > 0) try c.rect(x + 98, y + 3, amount, 8, fill);
    var buf: [4]u8 = undefined;
    const percent = try std.fmt.bufPrint(&buf, "{d}%", .{@as(u8, @intFromFloat(amount))});
    try c.label(x + 254 - font.width(percent), y, percent, ink);
}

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
    try c.title(left, y + 13, "Park finances", 17, teal);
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
    const loan = try std.fmt.bufPrint(&buf, "BORROW {s}", .{dollars(&money, finance.installment, 160)});
    try c.label(left, y + 192, loan, teal);
    const repay = try std.fmt.bufPrint(&buf, "REPAY {s}", .{dollars(&money, @min(report.debt, finance.installment), 160)});
    try c.label(right - font.width(repay), y + 192, repay, if (report.debt == 0) ink else teal);

    try controls(c, &.{
        .{ "Previous", .previous },     .{ "Next price", .next },      .{ "Decrease", .{ .key = '-' } }, .{ "Increase", .{ .key = '=' } },
        .{ "Borrow", .{ .key = 'l' } }, .{ "Repay", .{ .key = 'p' } }, .{ "Done", .close },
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

    _ = paused;
    try controls(c, &.{ .{ "Previous party", .previous }, .{ "Next party", .next }, .{ "Next guest", .member }, .{ "Finances", .{ .key = 'f' } }, .{ "Done", .close } });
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
    try c.title(left, y + 13, "Staff", 17, teal);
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
        .ready => if (report.capacity == 0) "NO COMPLETED POSTS" else if (report.fixed()) "FIXED STAFFING" else "ADJUST STAFF BELOW",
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
            try c.label(right, y + 49, "HIRE TO FILL A VACANCY", ink);
        }
    }
    try c.rect(right, y + 151, 282, 1, ochre);
    try c.label(right, y + 163, "PARK OPERATIONS", teal);
    try total(c, right, y + 188, "OPEN ORDERS", report.orders);
    try total(c, right, y + 210, "BUS LINES", report.lines);
    try total(c, right, y + 232, "ABOARD NOW", report.aboard);
    try total(c, right, y + 254, "BUS BOARDINGS", report.boardings);
    try total(c, right, y + 276, "SAFARIS", report.tours);
    _ = paused;
    try controls(c, &.{ .{ "Previous", .previous }, .{ "Next role", .next }, .{ "Next worker", .member }, .{ "Dismiss", .{ .key = '-' } }, .{ "Hire", .{ .key = '=' } }, .{ "Done", .close } });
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
                try t.expect(v.normal[2] == 0 or v.normal[2] == 1);
            }
        }
    }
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
const Control = struct { Text, Action };
fn controls(c: Canvas, items: []const Control) !void {
    const width = f(items.len) * 116 + 16;
    const x = (c.width - width) * 0.5;
    const y = c.height - 72;
    try c.plate(x, y, width, 56);
    for (items, 0..) |item, i| try c.button(x + 10 + f(i) * 116, y + 10, 112, 36, item[0], item[1], i + 1 == items.len);
}

fn topBar(c: Canvas, info: Info, world: ?*Simulation) !void {
    var buf: [80]u8 = undefined;
    const day_ticks = if (world) |w| if (w.catalog) |*cat| @import("../economy.zig").dayTicks(cat.data()) else 7200 else 7200;
    const day = info.tick / @max(1, day_ticks) + 1;
    const x = margin;
    try c.plate(x, margin, 460, 58);
    try c.button(x + 9, margin + 9, 75, 40, "Menu", .menu, true);
    const day_text = try print(&buf, "Day {d}", .{day});
    try c.centered(x + 90, margin + 13, 94, day_text, 14, teal);
    try c.box(x + 101, margin + 38, 72, 5, 2, sand);
    try c.rect(x + 101, margin + 38, 72 * f(info.tick % @max(1, day_ticks)) / f(@max(1, day_ticks)), 5, ochre);
    const values = [_]u64{ info.dinos, info.guests };
    for (values, 0..) |number, i| {
        const xx = x + 191 + f(i) * 78;
        try c.rect(xx, margin + 12, 1, 34, sand);
        try c.centered(xx, margin + 11, 78, try print(&buf, "{d}", .{number}), 14, teal);
        try c.centered(xx, margin + 33, 78, if (i == 0) "Animals" else "Guests", 10, ink);
        if (i == 0 or info.can_build) _ = c.area(xx, margin, 78, 58, if (i == 0) .animals else .{ .key = 'g' });
    }
    try c.rect(x + 347, margin + 12, 1, 34, sand);
    if (info.cash) |cash| {
        var money: [28]u8 = undefined;
        try c.centered(x + 348, margin + 11, 104, dollars(&money, cash, 104), 14, if (cash < 0) madder else teal);
        try c.centered(x + 348, margin + 33, 104, "Cash", 10, ink);
        _ = c.area(x + 348, margin, 104, 58, .{ .key = 'f' });
    } else try c.centered(x + 348, margin + 22, 104, "Field study", 12, teal);

    const right = c.width - margin - 239;
    try c.plate(right, margin, 239, 58);
    for ([_]u8{ 0, 1, 2, 4 }, 0..) |speed, i| {
        const xx = right + 9 + f(i) * 55;
        const active = if (speed == 0) info.paused else !info.paused and info.speed == speed;
        const hot = c.area(xx, margin + 9, 53, 40, .{ .speed = speed });
        const fg: u32 = if (active or hot) paper else teal;
        try c.box(xx, margin + 9, 53, 40, 6, if (hot) jade else if (active) teal else 0xe9daba);
        if (speed == 0) {
            try c.rect(xx + 20, margin + 21, 5, 16, fg);
            try c.rect(xx + 29, margin + 21, 5, 16, fg);
        } else {
            for (0..i) |j| {
                const left = xx + 27 + 9 * f(j) - 4.5 * f(i);
                try c.tri(.{ left, margin + 21 }, .{ left + 9, margin + 29 }, .{ left, margin + 37 }, fg);
            }
        }
        if (hot) {
            const tip = if (speed == 0) if (info.paused) @as(Text, "Resume") else "Pause" else try print(&buf, "{d}x speed", .{speed});
            try c.box(xx - 20, margin + 60, 92, 27, 6, teal);
            try c.centered(xx - 20, margin + 67, 92, tip, 11, paper);
        }
    }
    if (world) |w| if (info.can_build) {
        const xx = right - 142;
        try c.plate(xx, margin, 130, 58);
        try c.button(xx + 9, margin + 9, 112, 40, if (w.buildings.open) "Park open" else "Park closed", .gate, w.buildings.open);
    };
}

fn dock(c: Canvas, info: Info) !void {
    const Item = struct { name: Text, id: Text, action: Action, needs_park: bool = false };
    const items = [_]Item{
        .{ .name = "Inspect", .id = "g_select", .action = .inspect },
        .{ .name = "Terrain", .id = "tree", .action = .terrain },
        .{ .name = "Build", .id = "park_hq", .action = .build, .needs_park = true },
        .{ .name = "Hatch", .id = "hatchery", .action = .hatch, .needs_park = true },
        .{ .name = "Animals", .id = "dino_triceratops", .action = .animals },
        .{ .name = "Guests", .id = "tour_station", .action = .{ .key = 'g' }, .needs_park = true },
        .{ .name = "Staff", .id = "ranger_station", .action = .{ .key = 'j' }, .needs_park = true },
        .{ .name = "Finances", .id = "souvenir_shop", .action = .{ .key = 'f' }, .needs_park = true },
        .{ .name = "Advice", .id = "dave", .action = .advice, .needs_park = true },
        .{ .name = "Journal", .id = "fossil_display", .action = .journal },
    };
    const labels = c.ui.settings.labels;
    const h: f32 = if (labels) 86 else 66;
    const y = c.height - margin - h;
    const room = c.width - (if (c.ui.settings.minimap) @as(f32, 213) else 32);
    const slot = @min(83, @floor((room - 16) / 10));
    const w = slot * (if (info.can_build) @as(f32, 10) else 4) + 16;
    const x = margin + @floor((room - w) / 2);
    try c.plate(x, y, w, h);
    var xx = x + 8;
    for (items) |item| {
        if (item.needs_park and !info.can_build) continue;
        const hot = c.area(xx, y + 7, slot, h - 14, item.action);
        const active = switch (item.action) {
            .journal => c.ui.panel == .journal,
            .advice => c.ui.panel == .advice,
            .animals => info.following != null,
            .inspect => c.ui.panel == .inspection,
            else => false,
        };
        if (active or hot) try c.box(xx + 1, y + 8, slot - 2, h - 16, 7, if (active) teal else 0xe1c894);
        try c.picture(xx + (slot - 46) * 0.5, y + 10, 46, item.id);
        if (labels) try c.centered(xx, y + 59, slot, item.name, 11, if (active) paper else ink);
        if (hot and !labels) {
            try c.box(xx - 4, y - 32, slot + 8, 29, 6, teal);
            try c.centered(xx - 4, y - 24, slot + 8, item.name, 12, paper);
        }
        if (item.action == .journal and c.ui.unread != 0) {
            var b: [3]u8 = undefined;
            try c.box(xx + slot - 23, y + 7, 21, 21, 10, madder);
            try c.centered(xx + slot - 23, y + 12, 21, try print(&b, "{d}", .{c.ui.unread}), 10, paper);
        }
        xx += slot;
    }
}

fn navigation(c: Canvas, w: *Simulation, orbit: Orbit) !void {
    const x = c.width - 184;
    const y = c.height - 231;
    try c.plate(x, y, 168, 215);
    try c.ui.map.draw(c, x + 10, y + 10, 148, orbit, w);
    _ = c.area(x + 10, y + 10, 148, 148, .jump);
    try c.box(x + 131, y + 14, 22, 22, 11, teal);
    try c.centered(x + 131, y + 19, 22, "N", 11, paper);
    try c.button(x + 10, y + 166, 72, 38, "Map", .map, false);
    try c.button(x + 86, y + 166, 72, 38, "Home", .home, false);
}

fn inspection(c: Canvas, w: *Simulation) !void {
    const id = c.ui.inspected orelse return;
    const b = w.buildings.get(id) orelse {
        c.ui.panel = .none;
        return;
    };
    const data = w.catalog.?.data();
    const def = b.definition(data);
    var buf: [144]u8 = undefined;
    try c.plate(16, 90, 354, 335);
    try c.picture(32, 108, 74, def.id);
    try c.title(118, 119, "Building", 18, teal);
    try c.text(118, 150, if (b.ready > w.time.tick) "Under construction" else "Complete", 12, ink);
    try c.button(312, 105, 42, 32, "X", .close, false);
    try c.centered(29, 199, 328, def.name, 17, teal);
    try c.paragraph(36, 233, 312, def.desc, 4);
    try c.text(36, 325, try print(&buf, "Daily upkeep   ${d}", .{def.upkeep}), 12, ink);
    try c.text(36, 350, try print(&buf, "Lot #{d}   •   {d} x {d} cells", .{ id, def.size[0], def.size[1] }), 11, teal);
    try c.button(32, 378, 151, 32, "Move", .move, true);
    try c.button(193, 378, 161, 32, "Demolish...", .remove, false);
}

fn animalCard(c: Canvas, info: Info, id: u32, world: ?*Simulation, orbit: Orbit) !void {
    var buf: [80]u8 = undefined;
    var name: Text = "Dinosaur";
    var art: Text = "dino_triceratops";
    var id_buf: [128]u8 = undefined;
    if (world) |w| if (orbit.follow) |slot| {
        const model = @import("../hatch.zig").modelOf(w.population.?.herd.plans[slot].growth);
        if (w.catalog) |*cat| {
            for (cat.data().species) |s| if (std.mem.eql(u8, s.model, model orelse "")) {
                name = s.name;
                art = print(&id_buf, "dino_{s}", .{s.id}) catch "";
                break;
            };
        } else if (model) |kind| {
            name = kind;
            art = "";
        }
    };
    try c.plate(16, 90, 306, 242);
    try c.picture(30, 101, 66, art);
    try c.centered(93, 119, 165, name, 15, teal);
    try c.centered(93, 145, 165, try print(&buf, "Animal #{d}", .{id}), 11, ink);
    try c.button(266, 104, 40, 32, "X", .close, false);
    try meter(c, 42, 185, "Health", info.health, false);
    try meter(c, 42, 214, "Hunger", info.hunger, true);
    try meter(c, 42, 243, "Thirst", info.thirst, true);
    try c.button(32, 278, 274, 38, "Follow next animal", .animals, true);
}

pub fn render(ui: *Ui, mesh: *geo.Mesh, width: u32, height: u32, info: Info, world: ?*Simulation, orbit: Orbit, tools: ?*const Tools) !void {
    ui.used = 0;
    if (width < 160 or height < 90) return;
    ui.scale = @min(ui.settings.scale, f(width) / 900, f(height) / 580);
    const c = Canvas{ .mesh = mesh, .width = f(width) / ui.scale, .height = f(height) / ui.scale, .ui = ui };
    if (ui.menu != null) {
        _ = c.area(0, 0, c.width, c.height, .block);
        try @import("menu.zig").draw(c);
    } else {
        try topBar(c, info, world);
        if (ui.settings.stats and ui.fps != 0) {
            const x = c.width - 121;
            var buf: [32]u8 = undefined;
            try c.box(x, 79, 105, 28, 7, teal);
            try c.centered(x, 87, 105, try print(&buf, "{d} FPS", .{ui.fps}), 12, paper);
        }
        if (info.finances) |r| {
            try accounts(c, r);
        } else if (info.visitors) |v| {
            try visitorCards(c, v, info.paused);
        } else if (info.roster) |r| {
            try staffCards(c, r, info.paused);
        } else if (info.editing) |sel| {
            if (!ui.has_cursor) _ = try reticle(c, sel.feedback);
            if (world) |w| try @import("palette.zig").draw(c, info, w, tools);
        } else {
            try dock(c, info);
            if (world) |w| {
                if (ui.settings.minimap) try navigation(c, w, orbit);
                switch (ui.panel) {
                    .none => {},
                    .inspection => try inspection(c, w),
                    .journal, .advice => try @import("advice.zig").draw(c, w),
                }
            }
            if (info.following) |id| if (ui.panel == .none) try animalCard(c, info, id, world, orbit);
        }
    }
    if (ui.remaining > 0) {
        const y = if (ui.menu != null) c.height - 39 else @as(f32, 85);
        const x = (c.width - 400) * 0.5;
        try c.box(x, y, 400, 34, 8, teal);
        try c.centered(x, y + 10, 400, ui.notice[0..ui.notice_len], 13, paper);
    }
}

fn add(mesh: *geo.Mesh, width: u32, height: u32, info: Info) !void {
    var ui = Ui{};
    try render(&ui, mesh, width, height, info, null, .{ .target = @splat(0), .distance = 20, .extent = 256 }, null);
}

test "overlapping panels own pointer events, preserving press identity" {
    var ui = Ui{};
    const c = Canvas{ .mesh = undefined, .width = 900, .height = 580, .ui = &ui };
    _ = c.area(0, 0, 90, 65, .menu);
    _ = c.area(25, 25, 30, 30, .block);
    try std.testing.expect(ui.hit(10, 10).?.action == .menu);
    try std.testing.expect(ui.hit(25, 25).?.action == .block);
    try std.testing.expect(ui.hit(90, 10) == null);
}
