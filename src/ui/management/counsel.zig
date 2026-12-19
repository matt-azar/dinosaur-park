//! Shared adviser cards, question history, and the two manager windows.
//! Camera/UI effects stay local. Advice, orders and money pass through
//! the ordinary command stream and can be replayed without the renderer.
const std = @import("std");
const clay = @import("../clay.zig");
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const advice = @import("../../game/advisers/advisers.zig");
const market = @import("../../game/economy/marketing.zig");
const hud = @import("../hud/hud.zig");
const font = @import("../font.zig");
const Text = []const u8;
const Canvas = hud.Canvas;
const print = std.fmt.bufPrint;
const paper = 0xf3e7cb;
const ink = 0x2b231d;
const dim = 0x534b40;
const teal = 0x1e4a48;
const jade = 0x347568;
const adviser_green = 0x27685d;
const office_blue = 0x114cb5;
const violet = 0x6c5082;
const ochre = 0xb58031;
const red = 0x993f2c;
const sand = 0xd8c49a;

pub const Ui = struct {
    inbox: @import("../hud/adviser_cards.zig").Inbox = .{},
    typing: bool = false,
    buffer: [256]u8 = @splat(0),
    used: usize = 0,
};
// The persistent ID identifies the topic across reviews. Prices, affected
// targets and proposed actions can change while a card is on screen.
pub const Offer = struct {
    id: u64,
    cost: u32,
    action: advice.Recommendation,
    target: advice.Target,

    pub fn from(card: *const advice.Card) Offer {
        return .{ .id = card.id(), .cost = card.cost, .action = card.action, .target = card.target };
    }
};

pub const Action = union(enum) {
    field,
    question,
    review,
    accept: Offer,
    dismiss: u64,
    show: advice.Target,
    panel: advice.Panel,
    build: u16,
    campaign: market.Campaign,
    stop: market.Audience,
    launch: market.Item,
    mascot: u16,
};
pub const Effect = union(enum) { none, focus, ask, paths, go: [2]f64, panel: advice.Panel, build: u16, release: u16 };

const bindings = @import("../bindings.zig");
pub fn ask(ui: *Ui, s: *Sim, text: Text, x: f64, z: f64, keys: *const bindings.Set) !void {
    const query = std.mem.trim(u8, text, " \t\r\n");
    if (query.len == 0) return;
    var labels: advice.Labels = undefined;
    inline for (@typeInfo(advice.Labels).@"struct".field_names) |name| {
        @field(labels, name) = keys.label(@field(bindings.Id, name));
    }
    try s.submit(.{ .adviser = .{ .ask = .{ .text = query, .x = x, .z = z, .labels = &labels } } });
    ui.used = 0;
    ui.typing = true;
}

pub fn reason(err: anyerror) Text {
    return switch (err) {
        error.AdviceExpired, error.QuoteChanged => "The park changed. Check Dave's latest recommendation.",
        error.OccupiedByResident => "Someone is crossing the gap. Try again when it is clear.",
        error.InvalidEntranceFront => "Keep the entrance path clear before repairing the fence.",
        error.AlreadyDispatched => "A crew has already taken this job.",
        error.NoRangers => "Staff a Ranger Station first.",
        error.ParkClosed => "Open the park before starting a campaign or launch.",
        error.ClosedForInvestigation => "Check the story objectives before reopening.",
        error.CampaignRunning => "That campaign is already running.",
        error.LaunchPending => "Wait for the scheduled launch first.",
        else => @import("development.zig").reason(err),
    };
}

pub fn click(ui: *Ui, s: *Sim, action: Action) !Effect {
    const data = s.catalog.?.data();
    switch (action) {
        .accept => |offer| ui.inbox.close(offer.id),
        .dismiss => |id| ui.inbox.close(id),
        .show => |target| for (ui.inbox.messages[0..ui.inbox.count]) |*note| {
            if (std.meta.eql(note.card.target, target)) {
                ui.inbox.close(note.card.id());
                break;
            }
        },
        else => {},
    }
    switch (action) {
        .field => return .focus,
        .question => return if (ui.used == 0) .focus else .ask,
        .review => try s.submit(.{ .adviser = .review }),
        .dismiss => |key| try s.submit(.{ .adviser = .{ .dismiss = key } }),
        .accept => |offer| {
            try s.flush();
            const key = offer.id;
            const item = advice.find(s, key) orelse return error.AdviceExpired;
            if (!std.meta.eql(Offer.from(&item), offer)) return error.QuoteChanged;
            switch (item.action) {
                .panel => |p| return .{ .panel = p },
                .build => |idx| return .{ .build = idx },
                .paths => return .paths,
                .release => |i| return .{ .release = i },
                else => try s.submit(.{ .adviser = .{ .accept = key } }),
            }
        },
        .show => |target| {
            if (target.position(s)) |p| return .{ .go = p };
            if (target.kind == .animal) return .{ .panel = .dinosaurs };
            return error.AdviceExpired;
        },
        .panel => |p| return .{ .panel = p },
        .build => |idx| return .{ .build = idx },
        .campaign => |request| try s.submit(.{ .marketing = .{ .campaign = request } }),
        .stop => |a| try s.submit(.{ .marketing = .{ .stop = a } }),
        .launch => |item| try s.submit(.{ .marketing = .{ .launch = .{ .kind = item.kind, .key = item.id(data) } } }),
        .mascot => |idx| try s.submit(.{ .marketing = .{ .mascot = data.species[idx].id } }),
    }
    return .none;
}

fn f(n: anytype) f32 {
    return @floatFromInt(n);
}

// Measure first, then paint only complete controls. Long words split at
// UTF-8 boundaries, including pasted questions with no spaces.
fn line(rest: *Text, w: f32, size: f32) Text {
    const bytes = rest.*;
    var n: usize = 0;
    var stop: usize = 0;
    while (n < bytes.len) {
        if (bytes[n] == '\n') break;
        if (bytes[n] == ' ') stop = n;
        var end = n + 1;
        while (end < bytes.len and bytes[end] & 0xc0 == 0x80) end += 1;
        if (end == bytes.len or bytes[end] == '\n' or bytes[end] == ' ' or stop == 0) {
            if (@max(font.measure(bytes[0..end], size, .sans), font.measure(bytes[0..end], size, .body)) > w) {
                if (stop > 0) n = stop else if (n == 0) {
                    n = end;
                }
                break;
            }
        }
        n = end;
    }
    rest.* = std.mem.trimStart(u8, bytes[n..], " \n");
    return bytes[0..n];
}

pub const Body = struct {
    c: ?Canvas = null,
    x: f32 = 24,
    y: f32 = 0,
    w: f32 = 560,
    lo: f32 = 0,
    hi: f32 = 0,

    pub fn visible(b: Body, y: f32, h: f32) bool {
        return b.c != null and y >= b.lo and y + h <= b.hi;
    }
    pub fn label(b: Body, x: f32, y: f32, t: Text, size: f32, color: u32) !void {
        if (b.visible(y, size + 3)) try b.c.?.text(b.x + x, y + 16 - size, t, size, color);
    }
    pub fn paragraph(b: *Body, left: f32, width: f32, t: Text, size: f32, space: f32, color: u32) !void {
        var rest = t;
        while (rest.len > 0) {
            const chunk = line(&rest, width, size);
            try b.label(left, b.y, chunk, size, color);
            b.y += space;
        }
    }
    pub fn text(b: *Body, t: Text, color: u32) !void {
        try b.paragraph(0, b.w, t, Canvas.button_size, 25, color);
    }
    fn button(b: Body, left: f32, y: f32, width: f32, t: Text, a: Action, on: bool) !void {
        if (b.visible(y, 30)) try b.c.?.button(b.x + left, y, width, 30, t, .{ .counsel = a }, on);
    }
    fn disabled(b: Body, left: f32, y: f32, width: f32, t: Text) !void {
        if (!b.visible(y, 30)) return;
        const c = b.c.?;
        try c.box(b.x + left, y, width, 30, 3, 0xb9a77a);
        try c.box(b.x + left + 1, y + 1, width - 2, 28, 2, 0xe9dcc0);
        try c.buttonLabel(b.x + left, y, width, 30, t, 0x554b3f);
    }
    fn picture(b: Body, y: f32, side: f32, name: Text) !void {
        if (b.visible(y, side)) try b.c.?.picture(b.x, y, side, name);
    }
    pub fn scroll(c: Canvas, x: f32, y: f32, w: f32, h: f32, full: f32) !Body {
        const extra = @max(0, full - h);
        const steps: usize = @intFromFloat(@ceil(extra / 26));
        c.ui.max_scroll = steps;
        c.ui.scroll = @min(steps, c.ui.scroll);
        const off = @min(f(c.ui.scroll) * 26, extra);
        var columns: [2]clay.Rect = undefined;
        clay.row(.{ .x = x, .y = y, .w = w, .h = h }, 4, &.{ 0, 12 }, &columns);
        if (steps != 0) {
            const rows: usize = @intFromFloat(@ceil(h / 26));
            const track = columns[1];
            _ = try c.scrollbar(track.x, track.y, track.h, rows, rows + steps);
        }
        return .{ .c = c, .x = x, .y = y - off, .lo = y, .hi = y + h, .w = if (steps == 0) w else columns[0].w };
    }
};

const Mode = @import("../hud/overlay.zig").Mode;
const Intent = @import("../../game/advisers/questions.zig").Intent;

// Dave's replies can have several destinations, e.g. the restaurant,
// its accounts and the takings map. They remain local UI choices.
fn layer(intent: Intent, item: ?*const advice.Card) ?Mode {
    switch (intent) {
        .guests, .buses, .crowding, .litter => return .guests,
        .needs, .how_needs, .complaints => return .needs,
        .how_excite => return .viewing,
        .money, .income, .how_money, .prices => return .takings,
        .staff, .how_staff, .safety, .security, .scenery, .how_medical => return .staff,
        else => {},
    }
    return switch ((item orelse return null).issue) {
        .needs => .needs,
        .crowd, .cleaners => .guests,
        .price, .losing => .takings,
        .viewing, .hidden, .exhibit => .viewing,
        .safety, .staffing, .grounds => .staff,
        else => null,
    };
}

const Row = struct {
    b: *Body,
    x: f32 = 10,
    end: f32,

    fn choice(r: *Row, label: Text, action: hud.Action, primary: bool) !void {
        if (label.len == 0) return;
        const b = r.b;
        const width = @min(r.end - 10, font.measure(label, 11, .sans) + 22);
        if (r.x + width > r.end) {
            b.y += 36;
            r.x = 10;
        }
        if (b.visible(b.y, 30)) try b.c.?.button(b.x + r.x, b.y, width, 30, label, action, primary);
        r.x += width + 5;
    }
};

// Reformat amounts at display time, including plain-dollar quotations saved
// by older versions. The same text must be measured and drawn on hover.
pub fn amounts(text: Text, buf: []u8) Text {
    if (std.mem.findScalar(u8, text, '$') == null) return text;
    var written: usize = 0;
    var cursor: usize = 0;
    while (cursor < text.len) {
        if (written >= buf.len) return text;
        const next = text[cursor];
        cursor += 1;
        buf[written] = next;
        written += 1;
        if (next != '$') continue;
        if (cursor < text.len and text[cursor] == '-') {
            if (written >= buf.len) return text;
            buf[written] = '-';
            written += 1;
            cursor += 1;
        }
        var end = cursor;
        while (end < text.len and std.ascii.isDigit(text[end])) end += 1;
        const start = cursor;
        while (cursor < end) : (cursor += 1) {
            if (written + 1 >= buf.len) return text;
            if (cursor > start and (end - cursor) % 3 == 0) {
                buf[written] = ',';
                written += 1;
            }
            buf[written] = text[cursor];
            written += 1;
        }
    }
    return buf[0..written];
}

test "research-story adviser amounts keep every dollar on cards, saved replies and active buttons" {
    var buf: [128]u8 = undefined;
    const text = "Spend $1000000 or $1500. Profit $-12800. We need $10,000 in reserve.";
    try std.testing.expectEqualStrings("Spend $1,000,000 or $1,500. Profit $-12,800. We need $10,000 in reserve.", amounts(text, &buf));
    try std.testing.expectEqualStrings(text, amounts(text, buf[0..8]));
}

fn actions(b: *Body, intent: Intent, target: advice.Target, panel: ?advice.Panel, item: ?*const advice.Card, dismiss: bool) !void {
    var r = Row{ .b = b, .end = b.w - if (dismiss) @as(f32, 91) else 10 };
    if (item) |card| {
        var buf: [80]u8 = undefined;
        var price: [28]u8 = undefined;
        const label = switch (card.action) {
            .repair, .upgrade, .fence_repair, .campaign, .mascot, .launch, .incubate => try print(&buf, "{s}    {s}{s}", .{ card.action.label(), hud.dollars(&price, card.cost), if (card.action == .campaign) @as(Text, "/day") else "" }),
            else => card.action.label(),
        };
        try r.choice(label, .{ .counsel = .{ .accept = Offer.from(card) } }, true);
        if (card.issue == .campaign or card.issue == .launch or card.issue == .mascot)
            try r.choice("Marketing", .marketing, false);
        if (card.issue == .fence_repair or card.issue == .contracts)
            try r.choice("Staff", .{ .key = 'j' }, false);
    } else if (panel) |p| {
        try r.choice((advice.Recommendation{ .panel = p }).label(), .{ .counsel = .{ .panel = p } }, true);
    }
    if (target.kind != .none) try r.choice("Show me", .{ .counsel = .{ .show = target } }, false);
    if (intent == .fee or intent == .prices or intent == .gates or (item != null and (item.?.issue == .fee or item.?.issue == .price or item.?.issue == .open or item.?.issue == .close))) {
        try r.choice("Park & Tickets", .report, false);
    }
    if (layer(intent, item)) |mode| {
        var buf: [28]u8 = undefined;
        try r.choice(try print(&buf, "{s} map", .{mode.label()}), .{ .map_control = .{ .choose = mode } }, false);
    }
    if (item) |offer| {
        if (offer.issue == .losing and offer.target.kind == .building)
            try r.choice("Guests map", .{ .map_control = .{ .choose = .guests } }, false);
    }
    if (dismiss) try b.button(b.w - 86, b.y, 76, "Dismiss", .{ .dismiss = item.?.id() }, false);
    if (dismiss or r.x > 10) b.y += 36;
}

fn tips(b: *Body, survey: *const advice.List) !void {
    const em15 = Canvas.button_size;
    if (survey.len == 0) return b.text(if (survey.role == .dave) "Nothing needs your attention at the moment." else "Nothing to suggest at the moment.", 0x205644);
    for (survey.items()) |*item| {
        const priority = ([_]Text{ "Suggestion", "Worth doing", "Important", "Urgent" })[item.priority];
        const color = ([_]u32{ 0x554b3f, violet, 0x986419, red })[item.priority];
        const here = b.y;
        b.y += 6;
        try b.label(10, b.y, priority, Canvas.em(13), color);
        b.y += 22;
        var message: [604]u8 = undefined;
        try b.paragraph(10, b.w - 20, amounts(item.line.text(), &message), em15, 22, ink);
        b.y += 5;
        try actions(b, .other, item.target, null, item, true);
        if (b.c) |c| {
            const top = @max(b.lo, here);
            const bottom = @min(b.hi, b.y);
            if (bottom > top) try c.rect(b.x, top, 3, bottom - top, color);
            if (b.visible(b.y, 1)) try c.rect(b.x, b.y, b.w, 1, sand);
        }
        b.y += 8;
    }
}

fn answer(b: *Body, e: *const advice.Exchange, color: u32) !void {
    const em15 = Canvas.button_size;
    const speaker: Text = if (e.role == .dave) "Dave: " else "Paula: ";
    const left = font.measure(speaker, em15, .body);
    var message: [2048]u8 = undefined;
    var rest = amounts(e.answer.text(), &message);
    if (b.c) |c| try b.label(0, b.y, speaker, em15, if (c.window != null) office_blue else adviser_green);
    try b.label(left, b.y, line(&rest, b.w - left, em15), em15, color);
    b.y += 22;
    try b.paragraph(0, b.w, rest, em15, 22, color);
}

fn history(b: *Body, s: *const Sim, survey: *const advice.List) !void {
    const em15 = Canvas.button_size;
    const em13 = Canvas.em(13);
    try b.picture(b.y, 72, "dave");
    const start = b.y;
    try b.paragraph(82, b.w - 188, "Dave, park manager and chief adviser. He reviews the park every hour and a half and re-checks one-click changes before making them. Research questions go through him to Paula, the head paleontologist.", em15, 25, 0x554b3f);
    try b.button(b.w - 95, start + 33, 95, "Review now", .review, false);
    b.y = @max(b.y, start + 72) + 27;
    if (s.advisers.replies[0] == null) {
        try b.paragraph(0, b.w, "Type a question above: \"How much did we make yesterday?\", \"Are any dinosaurs sick?\", \"How do I unlock the viewing dome?\"", em13, 23, 0x554b3f);
        b.y += 27;
    }
    for (&s.advisers.replies, 0..) |*maybe, i| {
        const e = if (maybe.*) |*reply| reply else break;
        try b.paragraph(0, b.w, e.question.text(), em15, 22, teal);
        try answer(b, e, if (i == 0) ink else 0x554b3f);
        if (i == 0) {
            var related: ?*const advice.Card = null;
            var extra: advice.List = undefined;
            if (e.advice != 0) {
                const list = if (e.role == .dave) survey else blk: {
                    extra = advice.list(s, .paula);
                    break :blk &extra;
                };
                for (list.items()) |*item| if (item.id() == e.advice) {
                    related = item;
                    break;
                };
            }
            try actions(b, e.intent, e.target, e.panel, related, false);
        }
        b.y += 16;
    }
    try tips(b, survey);
}

fn paleo(b: *Body, survey: *const advice.List) !void {
    try b.picture(b.y, 56, "paula");
    try b.label(66, b.y + 18, "Paula, head paleontologist", Canvas.button_size, teal);
    try b.button(b.w - 95, b.y + 13, 95, "Review now", .review, false);
    b.y += 62;
    try tips(b, survey);
}

pub fn paula(c: Canvas, s: *const Sim, x: f32, y: f32, w: f32, h: f32) !void {
    const survey = advice.list(s, .paula);
    var measure = Body{ .w = w - 16 };
    try paleo(&measure, &survey);
    var b = try Body.scroll(c, x, y, w, h, measure.y);
    try paleo(&b, &survey);
}

fn input(c: Canvas, w: f32) !void {
    const ui = &c.ui.counsel;
    const em15 = Canvas.button_size;
    const ask_w = Canvas.labelWidth("Ask", em15) + 18;
    var parts: [2]clay.Rect = undefined;
    clay.row(.{ .x = 24, .y = 106, .w = w, .h = 30 }, 4, &.{ 0, ask_w }, &parts);
    const width = parts[0].w;
    try c.box(24, 106, width, 30, 3, if (ui.typing) ochre else teal);
    try c.box(25, 107, width - 2, 28, 2, 0xf6ead2);
    _ = c.area(24, 106, width, 30, .{ .counsel = .field });
    if (ui.used == 0 and !ui.typing) {
        const hint = "Ask Dave about the park... (Dave is an AI chatbot and can make mistakes)";
        try c.line(31, 126 - em15, width - 14, hint, em15, 0x554b3f);
    } else {
        const shown = c.editTail(ui.buffer[0..ui.used], width - 16, em15);
        try c.text(31, 126 - em15, shown, em15, ink);
        if (ui.typing) try c.rect(32 + c.bodyWidth(shown, em15), 112, 1, 17, teal);
    }
    try c.control(parts[1], "Ask", .{ .counsel = .question }, true);
}

pub fn draw(c: Canvas, s: *const Sim) !void {
    if (s.catalog == null) return;
    const marketing = c.ui.panel == .marketing;
    const w = @min(576, @max(360, c.width - c.inset - 32));
    const y: f32 = if (marketing) 106 else 140;
    const survey = if (marketing) undefined else advice.list(s, .dave);
    var measure = Body{ .w = w - 32 };
    if (marketing) try promotion(&measure, s) else try history(&measure, s, &survey);
    const max_h = @min(490, @max(120, c.height - 130));
    const need_scroll = measure.y > max_h + 64 - y - 8;
    if (!need_scroll) {
        measure = Body{ .w = w - 16 };
        if (marketing) try promotion(&measure, s) else try history(&measure, s, &survey);
    }
    const h = @min(max_h, @max(60, measure.y) + y - 64 + 8);
    try @import("development.zig").frame(c, if (marketing) "Marketing" else "Park Manager", w, h);
    if (!marketing) try input(c, w - 16);
    var b = try Body.scroll(c, 24, y, w - 16, h + 64 - y - 8, measure.y);
    if (marketing) try promotion(&b, s) else try history(&b, s, &survey);
}

const info = @import("../../game/advisers/adviser_market.zig");

fn campaigns(b: *Body, s: *const Sim) !void {
    const em15 = Canvas.button_size;
    const m = &s.visits.market;
    const now = s.time.tick;
    const day = @import("../../game/economy/economy.zig").dayTicks(s.catalog.?.data());
    var buf: [240]u8 = undefined;
    var money: [28]u8 = undefined;
    try b.text("Campaigns", teal);
    if (!s.buildings.open) try b.text("Open the park first.", 0x554b3f);
    for (market.audiences) |a| {
        const narrow = b.w < 437;
        const power = m.strength(a.id, now, day);
        const running = m.running(a.id, now);
        try b.label(0, b.y + 4, a.name, em15, ink);
        try b.label(114, b.y + 4, try print(&buf, "{s} a day", .{hud.dollars(&money, a.cost)}), em15, ink);
        if (narrow) b.y += 27;
        const offset: f32 = if (narrow) 0 else 218;
        if (running) {
            const left = m.daysLeft(a.id, now, day);
            try b.label(offset, b.y + 4, try print(&buf, "{d} day{s} left, {d:.0}%", .{ left, if (left == 1) @as(Text, "") else "s", 100 * power }), em15, ink);
            try b.button(offset + 152, b.y, 55, "Stop", .{ .stop = a.id }, false);
        } else {
            const fade = power > 0 and b.w > offset + 295;
            if (fade) try b.label(offset, b.y + 4, try print(&buf, "fading, {d:.0}%", .{power * 100}), Canvas.em(13), 0x554b3f);
            var x = offset + if (fade) @as(f32, 94) else 0;
            for (market.durations) |days| {
                const label = try print(&buf, "{d} days", .{days});
                const width = Canvas.labelWidth(label, em15) + 18;
                const request = market.Campaign{ .audience = a.id, .days = days };
                if (market.quote(s, .{ .campaign = request })) |_| {
                    try b.button(x, b.y, width, label, .{ .campaign = request }, false);
                } else |_| try b.disabled(x, b.y, width, label);
                x += width + 4;
            }
        }
        b.y += 34;
    }
    try b.text(try print(&buf, "Running now for {s} a day.", .{hud.dollars(&money, m.cost(now))}), 0x554b3f);
    const mix = info.mix(s);
    if (mix.visitors > 0) try b.text(try print(&buf, "Among today's guests, {d}% are children, {d}% seniors and {d}% wealthy.", .{ mix.share(mix.kids), mix.share(mix.seniors), mix.share(mix.wealthy) }), 0x554b3f);
}

fn flow(b: *Body, x: *f32, label: Text, action: Action, available: bool) !void {
    const width = @min(b.w, Canvas.labelWidth(label, Canvas.button_size) + 18);
    if (x.* + width > b.w) {
        b.y += 34;
        x.* = 0;
    }
    if (available) try b.button(x.*, b.y, width, label, action, false) else try b.disabled(x.*, b.y, width, label);
    x.* += width + 4;
}

fn launch(b: *Body, s: *const Sim) !void {
    const data = s.catalog.?.data();
    const m = &s.visits.market;
    try b.text("Launch", teal);
    var buf: [512]u8 = undefined;
    if (m.launch) |l| {
        const name = l.item.name(data);
        const ready = l.item.ready(s);
        switch (l.result) {
            .announced => try b.text(try print(&buf, "The {s} launch is on day {d}. {s}", .{ name, l.day, if (ready) @as(Text, "It's ready.") else "Have it ready by that morning." }), if (ready) 0x205644 else 0x913523),
            .on => try b.text(try print(&buf, "Crowds have come for the {s} launch.", .{name}), 0x205644),
            .flop => try b.text(try print(&buf, "The {s} launch fell through. The guests noticed.", .{name}), 0x913523),
        }
        return;
    }
    try b.text("Announce a new species or a new kind of attraction 3 days ahead for $6,000. On the day, 50% more guests come. If it isn't ready by that morning, the crowd goes home let down and the papers say so.", 0x554b3f);
    var x: f32 = 0;
    for (std.enums.values(market.Target)) |kind| {
        for (0..if (kind == .building) data.buildings.len else data.species.len) |i| {
            const item = market.Item{ .index = @intCast(i), .kind = kind };
            market.checkOption(s, item) catch continue;
            try flow(b, &x, item.name(data), .{ .launch = item }, s.buildings.open and s.economy.?.cash >= market.launch_cost);
        }
    }
    if (x > 0) b.y += 34 else try b.text("Nothing to launch now. Research a new species or unlock an attraction.", 0x554b3f);
}

fn mascot(b: *Body, s: *const Sim) !void {
    const data = s.catalog.?.data();
    const m = &s.visits.market;
    var buf: [320]u8 = undefined;
    var money: [28]u8 = undefined;
    try b.text("Billboards and the mascot", teal);
    const n = s.buildings.count(data, .billboard, s.time.tick);
    try b.text(try print(&buf, "{d} billboard{s} bring {d:.0}% more guests. Each one adds less. Build them from Operations.", .{ n, if (n == 1) @as(Text, "") else "s", market.billboardDraw(n) * 100 }), 0x554b3f);
    if (@import("../../game/buildings/building_records.zig").typeIndex(data, "billboard")) |kind| {
        const cost = @import("../../game/economy/economy.zig").buildCost(data, &s.buildings, kind);
        try b.button(0, b.y, 200, try print(&buf, "Build a billboard ({s})", .{hud.dollars(&money, @intCast(cost))}), .{ .build = kind }, false);
        b.y += 36;
    } else |_| {}
    if (m.mascot) |sp| {
        try b.text(try print(&buf, "{s} is the mascot. Its pull is {d:.0}% of the most watched species. Guests buy more souvenirs and spread the word.", .{ data.species[sp].name, m.mascotPull() * 100 }), ink);
    } else try b.text("No mascot. Souvenirs of one species sell best when it is the one guests watch most.", 0x554b3f);
    if (@import("../../game/advisers/adviser_review.zig").building(s, "souvenir_shop") == null) try b.text("A mascot needs a Souvenir Shop to sell it.", 0x554b3f);
    const top = info.mostPopular(s);
    var x: f32 = 0;
    for (data.species, 0..) |sp, i| {
        if (m.mascot == @as(u16, @intCast(i)) or !market.onShow(s, @intCast(i))) continue;
        if (x == 0) try b.text("Choose a mascot for $7,500.", teal);
        const label = if (top == @as(u16, @intCast(i))) try print(&buf, "{s} (most watched)", .{sp.name}) else sp.name;
        try flow(b, &x, label, .{ .mascot = @intCast(i) }, s.economy.?.cash >= market.mascot_cost);
    }
    if (x > 0) b.y += 34;
}

fn promotion(b: *Body, s: *const Sim) !void {
    const em15 = Canvas.button_size;
    const m = &s.visits.market;
    const factor = market.drawFactor(s);
    var buf: [520]u8 = undefined;
    try b.label(0, b.y, "Reputation", em15, ink);
    if (b.c) |c| {
        var num: [16]u8 = undefined;
        const txt = try print(&num, "{d:.0}", .{m.reputation});
        if (b.visible(b.y, 18)) try c.right(b.x + b.w - 32, b.y + 16 - em15, 32, txt, em15, ink);
    }
    if (b.visible(b.y, 18)) {
        const w = b.w - 148;
        const len = w * @as(f32, @floatCast(m.reputation / 100));
        try b.c.?.box(b.x + 100, b.y + 5, w, 12, 3, 0xd3c4a2);
        if (len > 0) try b.c.?.box(b.x + 100, b.y + 5, len, 12, @min(3, len / 2), 0xc68a2e);
    }
    b.y += 26;
    try b.text(try print(&buf, "{s}. Marketing brings {d:.0}% {s} guests than none would.", .{ m.ratingWord(), @abs(factor - 1) * 100, if (factor >= 1) @as(Text, "more") else "fewer" }), 0x554b3f);
    try b.text(try print(&buf, "It drifts toward {d:.0}, from the rating, the species on show and billboards. Bad news pulls it down at once. Campaigns win it back.", .{m.target}), 0x554b3f);
    b.y += 27;
    try b.text("In the papers", teal);
    var printed: usize = 0;
    var i: usize = m.press.len;
    while (i > 0 and printed < 6) {
        i -= 1;
        const news = m.press[i] orelse continue;
        const delta = news.event.delta();
        var headline: [320]u8 = undefined;
        try b.paragraph(0, b.w, try print(&buf, "Day {d}  \"{s}\"  {s}{d}", .{ news.day, try info.headline(s, news, &headline), if (delta > 0) @as(Text, "+") else "", delta }), em15, 26, if (delta > 0) 0x205644 else 0x6b5139);
        printed += 1;
    }
    if (printed == 0) try b.text("Nothing yet.", 0x554b3f);
    b.y += 27;
    try campaigns(b, s);
    b.y += 24;
    try launch(b, s);
    b.y += 24;
    try mascot(b, s);
}

test "research-story Manager and desk capture the current bindings when the question is asked" {
    const t = std.testing;
    var dir = try std.Io.Dir.cwd().openDir(t.io, "assets/dave", .{});
    defer dir.close(t.io);
    try advice.load(t.allocator, t.io, dir);
    defer advice.unload();
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    defer @import("park").world.shutdown();
    const bytes = (try @import("../../world/island.zig").createMode(t.allocator, &catalog, 12345, 128, .park)).bytes;
    defer t.allocator.free(bytes);
    var sim = try Sim.init(try @import("../../saves/format.zig").Capture.parse(bytes), t.allocator);
    defer sim.deinit();
    var ui = Ui{};
    var keys = bindings.Set{};
    try keys.bind(.walk_mode, 'j');
    try keys.bind(.map, 'k');
    try keys.bind(.use, 'g');
    try keys.bind(.pause, 'p');
    try keys.bind(.sip, 'n');
    try keys.bind(.quick_save, 'u');
    try keys.bind(.quick_load, 'i');
    for ([_][2]Text{
        .{ "How do I walk the park?", "Press J to walk" },
        .{ "How do I open the map?", "K to toggle" },
        .{ "What key pauses the game?", "P pauses." },
        .{ "How do I drink in survival mode?", "Press N for a sip" },
        .{ "How do I drink as a pig?", "Press G or N to drink" },
        .{ "How do I quick save?", "U saves a quick save and I loads it." },
    }) |pair| {
        ui.used = pair[0].len;
        try ask(&ui, &sim, pair[0], 0, 0, &keys);
        try t.expect(ui.typing and ui.used == 0);
        const reply_text = sim.advisers.replies[0].?.answer.text();
        errdefer std.debug.print("{s} gave {s}\n", .{ pair[0], reply_text });
        try t.expect(std.mem.find(u8, reply_text, pair[1]) != null);
    }
    keys.reset(.quick_save);
    try t.expect(std.mem.find(u8, sim.advisers.replies[0].?.answer.text(), "U saves") != null);
}
