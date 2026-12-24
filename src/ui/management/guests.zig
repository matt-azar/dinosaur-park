//! Guest inspection uses live generation-checked party members. Survey
//! windows use the Guest Services Office's last published report.
const std = @import("std");
const clay = @import("../clay.zig");
const park = @import("park");
const hud = @import("../hud/hud.zig");
const visits = @import("../../presentation/visits.zig");
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const Handle = @import("../../game/simulation/entities.zig").Handle;
const records = @import("../../game/visitors/visitor_records.zig");
const Body = @import("counsel.zig").Body;
const Canvas = hud.Canvas;
const Text = []const u8;
const print = std.fmt.bufPrint;
const paper = 0xf3e7cb;
const ink = 0x2b231d;
const dim = 0x635948;
const teal = 0x1e4a48;
const jade = 0x347568;
const alert = 0x993f2c;
const faint = 0xe8d9b9;
pub const Ui = struct {
    page: enum { guest, list, thoughts } = .guest,
    filter: Filter = .all,
};
pub const Filter = enum { all, unhappy, tourists, staying, leaving };
pub const Action = union(enum) {
    list,
    guest,
    thoughts,
    filter: Filter,
    select: struct { party: u32, person: Handle },
};
pub fn click(ui: *hud.Ui, s: *const Sim, inspector: *visits.Inspector, a: Action) void {
    switch (a) {
        .guest => ui.guests.page = .guest,
        .list => ui.guests.page = .list,
        .thoughts => ui.guests.page = .thoughts,
        .filter => |pick| ui.guests.filter = pick,
        .select => |target| {
            for (s.visits.parties.items) |*p| {
                if (p.id != target.party) continue;
                if (p.idAt(target.person) == null) return;
                if (ui.guests.page == .list) inspector.in_place = false;
                inspector.following = false;
                inspector.party_id = p.id;
                inspector.handle = target.person;
                ui.guests.page = .guest;
                break;
            }
        },
    }
    ui.scroll = 0;
}

fn f(n: anytype) f32 {
    return @floatFromInt(n);
}
pub fn frame(c: Canvas, x: f32, y: f32, w: f32, h: f32, name: Text) !void {
    try c.plate(x, y, w, h);
    var head: [2]clay.Rect = undefined;
    clay.row(.{ .x = x + 8, .y = y + 8, .w = w - 16, .h = 30 }, 8, &.{ 0, 34 }, &head);
    const font = @import("../font.zig");
    // 0.3.1's PlateTitle: Fraunces Italic at 21 px.
    const size: f32 = if (c.window != null) 16 else 21.0 * 34.0 / 48.0;
    try c.titleLine(head[0].x, head[0].y + (head[0].h - size) / 2, head[0].w, name, size, teal);
    try c.control(head[1], "", .close, false);
    const hot = c.ui.hits[c.ui.used - 1].rect.contains(c.ui.mouse[0], c.ui.mouse[1]);
    const pressed = hot and c.ui.pressed != null and c.ui.pressed.? == .close;
    const glyph = clay.anchor(head[1], 18, 18, .center, .center);
    try font.symbol(c.mesh, c.width, c.height, c.inset + glyph.x, glyph.y, glyph.w, "ui_close", if (pressed) paper else if (hot) teal else ink);
}

const labels = @import("guests_labels.zig");
const review = @import("guests_feedback.zig");
const mood = @import("../../game/visitors/visitor_mood.zig");
const people = @import("../../game/visitors/visitor_people.zig");
const dev = @import("development.zig");
const inspection = @import("inspection.zig");
const HZ = @import("../../integration/clock.zig").HZ;
const Selection = struct {
    party: *const records.Party,
    person: *const records.Person,
    opinion: people.Opinion,
    readout: visits.Guest,
    fn capture(s: *Sim, guest: visits.Guest) ?Selection {
        if (guest.party_index >= s.visits.parties.items.len) return null;
        const party = &s.visits.parties.items[guest.party_index];
        if (party.id != guest.party or guest.member >= party.size) return null;
        const person = &party.members[guest.member];
        if (guest.handle) |handle| if (!handle.eql(person.handle)) return null;
        return .{ .party = party, .person = person, .readout = guest, .opinion = people.opinion(s, party, person) };
    }
};
const receipts = @import("../../game/visitors/visitor_receipts.zig");

pub fn spending(s: *const Sim, m: *const records.Person, buf: []u8) !Text {
    const row = s.visits.purchases.at(m.handle.index);
    const unknown = m.spent -| row.total();
    var w = std.Io.Writer.fixed(buf);
    var money: [28]u8 = undefined;
    const names = [_]Text{ "Ticket", "Food", "Souvenirs", "Tours", "Museum", "Resort", "Earlier purchases" };
    const totals = [_]u64{ m.ticket, row.food, row.souvenirs, row.tours, row.museum, row.resort, unknown };
    for (names, totals) |name, value| {
        if (value == 0) continue;
        if (w.end > 0) try w.writeAll("  •  ");
        try w.print("{s} {s}", .{ name, hud.dollars(&money, @intCast(value)) });
    }
    return if (w.end == 0) "Nothing spent yet." else w.buffered();
}

pub fn stayReasons(s: *const Sim, booking: receipts.Booking, buf: []u8) !Text {
    const why = booking.reasons();
    var w = std.Io.Writer.fixed(buf);
    try w.writeAll("One night to start.");
    if (why.enjoyed > 0) try w.print(" +{d} for enjoying the park ({d:.0}% happiness).", .{ why.enjoyed, 100 * booking.happiness });
    if (why.novelty > 0) {
        try w.print(" +{d} to see ", .{why.novelty});
        var named: u16 = 0;
        for (s.catalog.?.data().species, 0..) |sp, i| {
            if (!@import("../../game/visitors/visitor_viewing.zig").has(booking.wanted, @intCast(i))) continue;
            if (named == 3 or sp.name.len > 60) break;
            if (named != 0) try w.writeAll(", ");
            try w.writeAll(sp.name);
            named += 1;
        }
        if (named < booking.unseen) {
            if (named != 0) try w.writeAll(" and ");
            try w.print("{d} more species", .{booking.unseen - named});
        }
        try w.writeByte('.');
    }
    if (why.safari) try w.writeAll(" +1 for the safari they haven't taken.");
    if (booking.tourist) try w.writeAll(" +1 for traveling a long way.");
    if (why.bargain) try w.writeAll(" +1 for a bargain room.");
    if (why.penalty != 0) {
        var cost: [28]u8 = undefined;
        var fair: [28]u8 = undefined;
        try w.print(" -{d} for a room priced at {s} against a fair {s}.", .{ why.penalty, hud.dollars(&cost, booking.price), hud.dollars(&fair, booking.fair) });
    }
    if (why.nearby) try w.writeAll(" Lives nearby, so stays only one night.");
    if (why.capped) try w.writeAll(" Five nights maximum.");
    if (why.limited) {
        var cash: [28]u8 = undefined;
        try w.print(" The {s} budget covers {d} night{s} with 10% set aside.", .{ hud.dollars(&cash, booking.purse), why.nights, if (why.nights == 1) @as(Text, "") else "s" });
    }
    return w.buffered();
}

fn stayLine(s: *const Sim, m: *const records.Person, name: Text, buf: []u8) !Text {
    const plan = s.visits.purchases.at(m.handle.index).booking orelse return print(buf, "Staying at the {s}.", .{name});
    const n = plan.reasons().nights;
    return print(buf, "Staying at the {s}  •  {d} night{s} booked", .{ name, n, if (n == 1) @as(Text, "") else "s" });
}

fn hoverStay(c: Canvas, s: *const Sim, m: *const records.Person) !void {
    const plan = s.visits.purchases.at(m.handle.index).booking orelse return dev.hint(c, "Booked at the resort.");
    var buf: [768]u8 = undefined;
    dev.hint(c, try stayReasons(s, plan, &buf));
}

fn duration(s: *const Sim, p: *const records.Party, buf: []u8) !Text {
    if (p.exiting()) return "Now";
    const day = @import("../../game/economy/economy.zig").dayTicks(s.catalog.?.data());
    const time = p.through -| s.time.tick;
    if (p.lodging != 0 and p.through / day > s.time.tick / day) {
        const nights = p.through / day - s.time.tick / day;
        return print(buf, "{d} night{s}", .{ nights, if (nights == 1) @as(Text, "") else "s" });
    }
    const hours = 16 * @as(f64, @floatFromInt(time)) / @as(f64, @floatFromInt(day));
    if (hours < 1) return print(buf, "{d:.0} min", .{5 * @max(1, @round(hours * 12))});
    if (hours >= 16) return print(buf, "{d:.1} days", .{hours / 16});
    return print(buf, "{d:.0} h", .{hours});
}
fn stat(c: Canvas, x: f32, y: f32, w: f32, caption: Text, value: Text, col: u32) !void {
    try c.box(x, y, w, 43, 4, faint);
    try c.centered(x, y + 6, w, caption, 9, dim);
    try c.centered(x, y + 23, w, value, 12, col);
}
fn stats(b: *Body, s: *const Sim, o: Selection) !void {
    if (b.visible(b.y, 43)) {
        const c = b.c.?;
        const step = (b.w + 3) / 4;
        const w = step - 3;
        var buf: [40]u8 = undefined;
        var money: [28]u8 = undefined;
        try stat(c, b.x, b.y, w, "Stars", try print(&buf, "{d:.1}", .{o.opinion.rating * 5}), review.color(o.opinion.rating));
        try stat(c, b.x + step, b.y, w, "Cash", hud.dollars(&money, o.party.purse), ink);
        try stat(c, b.x + 2 * step, b.y, w, "Spent", hud.dollars(&money, @as(i64, o.person.ticket) + o.person.spent), ink);
        try stat(c, b.x + 3 * step, b.y, w, "Leaves in", try duration(s, o.party, &buf), ink);
        var details: [256]u8 = undefined;
        if (c.area(b.x + 2 * step, b.y, w, 43, .block)) dev.hint(c, try spending(s, o.person, &details));
        if (o.party.lodging != 0 and c.area(b.x + 3 * step, b.y, w, 43, .block)) try hoverStay(c, s, o.person);
    }
    b.y += 50;
}
fn needs(b: *Body, o: Selection) !void {
    const g = o.readout;
    const tags = [_]Text{ "Happiness", "Excitement", "Fed", "Hydrated", "Energy", "Comfort" };
    const values = [_]f64{ o.opinion.rating, @min(1, o.person.mood.excitement), 1 - g.hunger, 1 - g.thirst, g.energy, 1 - g.bladder };
    for (tags, values) |tag, v| {
        if (b.visible(b.y, 19)) {
            const c = b.c.?;
            const value = std.math.clamp(v, 0, 1);
            var buf: [16]u8 = undefined;
            try b.label(0, b.y, tag, 10, ink);
            try dev.progress(c, b.x + 95, b.y + 4, b.w - 143, 9, value, review.color(value));
            try c.centered(b.x + b.w - 41, b.y + 3, 41, try print(&buf, "{d:.0}%", .{value * 100}), 10, teal);
        }
        b.y += 21;
    }
}
fn partyLine(p: *const records.Party, lead: bool, buf: []u8) !Text {
    const role: Text = if (lead) ", leading the way" else "";
    return switch (p.kind) {
        .couple => print(buf, "Couple{s}", .{role}),
        .family => print(buf, "Family of {d}{s}", .{ p.size, role }),
        else => print(buf, "{s} ({d}){s}", .{ labels.party(p), p.size, role }),
    };
}

fn companions(b: *Body, s: *Sim, o: Selection) !void {
    const p = o.party;
    if (p.size <= 1) return;
    var buf: [92]u8 = undefined;
    try b.paragraph(0, b.w, try partyLine(p, p.leader().eql(o.person.handle), &buf), 10, 21, dim);
    const step = @min(100, (b.w + 4) / f(p.size - 1));
    var x = b.x;
    for (p.members[0..p.size]) |*m| {
        if (m.handle.eql(o.person.handle)) continue;
        if (b.visible(b.y, 29)) try b.c.?.button(x, b.y, step - 4, 29, labels.name(s, p, m).first, .{ .guests = .{ .select = .{ .party = p.id, .person = m.handle } } }, false);
        x += step;
    }
    b.y += 35;
}
fn impressions(b: *Body, o: Selection) !void {
    try review.heading(b, "Thinking");
    const main = labels.remark(o.opinion.primary);
    try b.paragraph(0, b.w, main.text, 10, 21, if (main.good) jade else alert);
    for (std.enums.values(mood.Thought)) |tag| {
        if (tag == o.opinion.primary or o.opinion.parts.reasons & mood.flag(tag) == 0) continue;
        const r = labels.remark(tag);
        try b.paragraph(0, b.w, r.text, 10, 21, if (r.good) jade else alert);
    }
}
pub fn favorite(s: *const Sim, p: *const records.Party, member: usize) ?Text {
    if (member >= p.size) return null;
    const id = s.visits.glances.favorite(p, member) orelse return null;
    return s.catalog.?.data().species[id].name;
}

fn favoriteHint(b: *Body, s: *const Sim, o: Selection, top: f32) !void {
    const c = b.c orelse return;
    const name = favorite(s, o.party, o.readout.member) orelse return;
    const y = @max(b.lo, top);
    const h = @min(b.hi, b.y) - y;
    if (h <= 0 or !c.area(b.x, y, b.w, h, .block)) return;
    var buf: [144]u8 = undefined;
    dev.hint(c, try print(&buf, "Favorite dinosaur: {s}.", .{name}));
}

fn observation(b: *Body, s: *const Sim, o: Selection) !void {
    const p = o.party;
    if (p.lodging != 0) if (s.buildings.get(p.lodging)) |lot| {
        var buf: [184]u8 = undefined;
        try b.paragraph(0, b.w, try stayLine(s, o.person, lot.definition(s.catalog.?.data()).name, &buf), 10, 21, jade);
    };
    const start = b.y;
    if (s.visits.glances.count(p, o.readout.member) == 0) {
        try b.paragraph(0, b.w, "No dinosaurs seen yet.", 10, 21, dim);
    } else {
        var buf: [512]u8 = undefined;
        var out = std.Io.Writer.fixed(&buf);
        try out.writeAll("Seen ");
        var n: usize = 0;
        for (s.catalog.?.data().species, 0..) |sp, i| {
            if (!s.visits.glances.seen(p, o.readout.member, @intCast(i))) continue;
            if (out.buffered().len + sp.name.len + 4 > buf.len) {
                try b.paragraph(0, b.w, out.buffered(), 10, 21, dim);
                out = std.Io.Writer.fixed(&buf);
                n = 0;
            }
            if (n > 0) try out.writeAll(", ");
            try out.writeAll(sp.name);
            n += 1;
        }
        try b.paragraph(0, b.w, out.buffered(), 10, 21, dim);
    }
    try favoriteHint(b, s, o, start);
}
const Cause = @import("../../game/staff/dispatch_medical.zig").Cause;
const responder = @import("../../game/simulation/people_names.zig");
const Response = union(enum) { waiting, walking, road: ?responder.Name, air, reached };

fn caseSummary(buf: []u8, name: Text, cause: Cause, status: Response, ticks: u64) !Text {
    const event: Text = switch (cause) {
        .dispatch => "needs medical transport",
        .faint => "fainted in the heat",
        .fall => "took a bad fall",
        .allergy => "had a severe allergic reaction",
        .asthma => "had an asthma attack",
        .heart => "collapsed with chest pains",
        .panic => "collapsed in panic after a dinosaur scare",
        .fright_fall => "fell running from a dinosaur",
        .mauled => "was badly hurt by a dinosaur",
    };
    const severity: Text = if (cause.critical()) " (critical)" else "";
    var on_way: [128]u8 = undefined;
    const help: Text = switch (status) {
        .reached => return print(buf, "{s} {s}{s}. Help has arrived.", .{ name, event, severity }),
        .walking => "The party is walking to the clinic.",
        .road => |medic| if (medic) |who| try print(&on_way, "Paramedic {s} {s} is on the way.", .{ who.first, who.last }) else "A paramedic is on the way.",
        .air => "The air ambulance is on the way.",
        .waiting => "No crew is on the way. Check nearby clinics and helipads.",
    };
    const seconds = ticks / HZ + @as(u64, @intFromBool(ticks % HZ != 0));
    return print(buf, "{s} {s}{s}. {d} s to get help. {s}", .{ name, event, severity, seconds, help });
}

const MedicalText = struct { summary: Text, helped: bool };

fn medicalText(s: *Sim, o: Selection, buf: []u8) !?MedicalText {
    for (s.ops.orders.items) |order| {
        if (order.work.task != .medical) continue;
        const handle = order.work.subject orelse continue;
        if (!handle.eql(o.person.handle)) continue;
        const case = s.ops.cases.get(order.id) orelse continue;
        const worker = if (order.worker) |h| s.ops.find(h) else null;
        const status: Response = if (order.helped) .reached else if (case.visit.clinic != 0) .walking else if (worker) |a|
            (if (a.duty.post.role == .helicopter) .air else .{ .road = responder.staff(s, a.duty.person) })
        else
            .waiting;
        return .{ .summary = try caseSummary(buf, labels.name(s, o.party, o.person).first, case.visit.cause, status, order.deadline -| s.time.tick), .helped = order.helped };
    }
    return null;
}

fn activeCase(b: *Body, s: *Sim, o: Selection) !void {
    var buf: [256]u8 = undefined;
    if (try medicalText(s, o, &buf)) |msg| try b.paragraph(0, b.w, msg.summary, 10, 21, if (msg.helped) jade else alert);
}

test "patient inspection counts up partial seconds and stops at arrival" {
    const t = std.testing;
    var buf: [256]u8 = undefined;
    try t.expectEqualStrings("Sam collapsed with chest pains (critical). 1 s to get help. The air ambulance is on the way.", try caseSummary(&buf, "Sam", .heart, .air, 1));
    try t.expectEqualStrings("Lee took a bad fall. 2 s to get help. The party is walking to the clinic.", try caseSummary(&buf, "Lee", .fall, .walking, 2 * HZ));
    try t.expectEqualStrings("Sam collapsed with chest pains (critical). Help has arrived.", try caseSummary(&buf, "Sam", .heart, .reached, 0));
}

fn body(b: *Body, s: *Sim, o: Selection, thoughts: bool) !void {
    const p = o.party;
    const m = o.person;
    const mem = s.visits.feedback.note(m.handle.index);
    var buf: [256]u8 = undefined;
    if (thoughts) {
        try b.paragraph(0, b.w, labels.aim(m.taste), 10, 21, dim);
        try review.heading(b, try print(&buf, "Where the {d:.1} stars come from", .{o.opinion.rating * 5}));
        try review.parts(b, o.opinion.parts);
        try impressions(b, o);
        try review.heading(b, "Visit");
        try b.paragraph(0, b.w, try spending(s, m, &buf), 10, 21, ink);
        var left: [28]u8 = undefined;
        var budget: [28]u8 = undefined;
        try b.paragraph(0, b.w, try print(&buf, "The party has {s} of its {s} budget left.", .{ hud.dollars(&left, p.purse), hud.dollars(&budget, p.budget) }), 10, 21, ink);
        if (p.lodging != 0) if (s.visits.purchases.at(m.handle.index).booking) |plan| {
            var details: [768]u8 = undefined;
            try b.paragraph(0, b.w, try stayReasons(s, plan, &details), 10, 21, dim);
        };
        const joined = 1 + p.joined / @import("../../game/economy/economy.zig").dayTicks(s.catalog.?.data());
        var distance: [32]u8 = undefined;
        try b.paragraph(0, b.w, try print(&buf, "Arrived on Day {d}. Farthest walk from the gate was {s}.", .{ joined, @import("preferences.zig").length(&distance, mem.reach, if (b.c) |c| c.ui.settings.dist_unit else @as(@import("preferences.zig").Distance, .meters)) }), 10, 21, dim);
        return;
    }
    const origin: Text = if (s.visits.feedback.note(m.handle.index).tourist(p)) "tourist" else "local";
    try b.paragraph(0, b.w, try print(&buf, "{s}, {s}, {s}", .{ labels.age(m), origin, labels.taste(m.taste) }), 10, 22, dim);
    try stats(b, s, o);
    try b.paragraph(0, b.w, try labels.state(s, p, &buf), 11, 23, teal);
    try activeCase(b, s, o);
    if (mem.saw(.met_owner)) try b.paragraph(0, b.w, "Has met you, the park owner.", 10, 21, jade);
    try needs(b, o);
    b.y += 4;
    try companions(b, s, o);
    try observation(b, s, o);
    try impressions(b, o);
}
pub fn draw(c: Canvas, s: *Sim, r: visits.Report) !void {
    if (c.ui.guests.page == .list or r.guest == null) return @import("guests_list.zig").draw(c.besideDock(), s);
    const o = Selection.capture(s, r.guest.?) orelse return @import("guests_list.zig").draw(c.besideDock(), s);
    if (c.window == null) return inspectGuest(c, s, o);
    const thoughts = c.ui.guests.page == .thoughts;
    const w = @min(368, c.width - 24);
    const x = c.width - w - 10;
    const y: f32 = 64;
    var measure = Body{ .w = w - 36 };
    try body(&measure, s, o, thoughts);
    const h = @min(534, @max(225, c.height - 106), measure.y + 127);
    var name: [112]u8 = undefined;
    try frame(c, x, y, w, h, try labels.name(s, o.party, o.person).full(&name));
    var rows: [3]clay.Rect = undefined;
    clay.column(.{ .x = x + 10, .y = y + 42, .w = w - 20, .h = h - 51 }, 8, &.{ 30, 0, 30 }, &rows);
    var slots: [3]clay.Rect = undefined;
    clay.row(rows[0], 4, &.{ 0, 0, 0 }, &slots);
    try c.control(slots[0], "Guest", .{ .guests = .guest }, !thoughts);
    try c.control(slots[1], "Star rating", .{ .guests = .thoughts }, thoughts);
    try c.control(slots[2], "All guests", .{ .guests = .list }, false);
    var b = try Body.scroll(c, rows[1].x, rows[1].y, rows[1].w, rows[1].h, measure.y);
    try body(&b, s, o, thoughts);
    clay.row(rows[2], 4, &.{ 0, 0, 0 }, &slots);
    try c.control(slots[0], "Previous party", .previous, false);
    try c.control(slots[1], "Next party", .next, false);
    try c.control(slots[2], "Next guest", .member, false);
}

fn inspectGuest(c: Canvas, s: *Sim, o: Selection) !void {
    const thoughts = c.ui.guests.page == .thoughts;
    const w = @min(336, @max(180, c.width - 20 - c.inset));
    const overlay = @import("../hud/overlay.zig");
    const map = overlay.bounds(c, false);
    var max_scroll: f32 = @max(110, c.height - 200);
    if (c.ui.settings.minimap) max_scroll = @min(max_scroll, @max(110, map.top - 64 - 58));
    var measure = Body{ .c = c, .w = w - 16 };
    try inspectorBody(&measure, s, o, thoughts);
    // Use the space beside the map when the needs and medical response
    // would otherwise scroll off the first page on short displays.
    const above = overlay.inspectorHeight(c);
    const left: f32 = if (c.ui.settings.labels) 167 else 66;
    const beside = c.ui.settings.minimap and above < @min(420, measure.y + 50) and map.left >= w + 10 + @max(c.inset, left);
    const x = (if (beside) map.left else c.width) - w - 10 - c.inset;
    const maxH = if (beside) @min(570, c.height - 134) else 50 + max_scroll;
    if (measure.y + 50 > maxH) {
        measure.y = 0;
        measure.w -= 16;
        try inspectorBody(&measure, s, o, thoughts);
    }
    const h = @min(maxH, measure.y + 50);
    var buf: [112]u8 = undefined;
    const name = try labels.name(s, o.party, o.person).full(&buf);
    try inspection.inspectorFrame(c, x, w, h, name);
    const back = c.area(x + 8, 72, w - 56, 30, .{ .guests = if (thoughts) .guest else .list });
    if (back) dev.hint(c, if (thoughts) "Return to this guest." else "Return to the guest list.");
    var b = try Body.scroll(c, x + 8, 106, w - 16, h - 50, measure.y);
    try inspectorBody(&b, s, o, thoughts);
}

fn inspectorBody(b: *Body, s: *Sim, o: Selection, thoughts: bool) !void {
    const c = b.c.?;
    const kit = @import("kit.zig");
    if (thoughts) {
        if (b.visible(b.y, 26)) {
            const hot = c.area(b.x, b.y, b.w, 26, .{ .guests = .guest });
            try c.text(b.x, kit.capTop(b.y, 15), "Return to guest", kit.body, if (hot) kit.text else kit.head);
        }
        b.y += 26;
        return body(b, s, o, true);
    }
    const p = o.party;
    const m = o.person;
    var buf: [700]u8 = undefined;
    if (b.visible(b.y, 26)) {
        const origin: Text = if (s.visits.feedback.note(m.handle.index).tourist(p)) "tourist" else "local";
        try dev.line(c, b.x, kit.capTop(b.y, 15), b.w - 18, try print(&buf, "{s}, {s}, {s}", .{ labels.age(m), origin, labels.taste(m.taste) }), kit.body, kit.dim);
        try dev.info(c, b.x + b.w - 13, b.y, labels.aim(m.taste));
    }
    b.y += 26;
    if (b.visible(b.y, 44)) {
        const slots = inspection.chips(b, 4);
        var amount: [28]u8 = undefined;
        const stars = o.opinion.rating * 5;
        const star_color: u32 = if (stars >= 3.5) kit.good else if (stars >= 2.0) kit.warn else kit.bad;
        const active = c.area(slots[0].x, b.y, slots[0].w, 42, .{ .guests = .thoughts });
        if (active) dev.hint(c, "See how this guest rated the park.");
        try inspection.chipAt(c, slots[0], "Stars", try print(&buf, "{d:.1}", .{stars}), star_color);
        if (active) try c.shade(slots[0].x, b.y, slots[0].w, 42, 4, kit.head, 0.09);
        try inspection.chipAt(c, slots[1], "Cash", hud.dollars(&amount, p.purse), kit.text);
        if (c.area(slots[1].x, b.y, slots[1].w, 42, .block)) dev.hint(c, try print(&buf, "${d} left of ${d} to spend.", .{ p.purse, p.budget }));
        try inspection.chipAt(c, slots[2], "Spent", hud.dollars(&amount, @as(i64, m.ticket) + m.spent), kit.text);
        if (c.area(slots[2].x, b.y, slots[2].w, 42, .block)) dev.hint(c, try spending(s, m, &buf));
        try inspection.chipAt(c, slots[3], "Leaves in", try duration(s, p, &buf), kit.text);
        if (c.area(slots[3].x, b.y, slots[3].w, 42, .block)) {
            if (p.lodging != 0) try hoverStay(c, s, m) else dev.hint(c, "When this guest plans to head home.");
        }
    }
    b.y += 46;
    if (b.visible(b.y, 26)) {
        try dev.line(c, b.x, kit.capTop(b.y, 15), b.w, try labels.state(s, p, &buf), kit.body, kit.text);
    }
    b.y += 26;
    try activeCase(b, s, o);
    if (s.visits.feedback.note(m.handle.index).saw(.met_owner)) try dev.bodyText(b, "Has met you, the park owner.", kit.body, 26, kit.good);
    const g = o.readout;
    const tags = [_]Text{ "Happiness", "Excitement", "Fed", "Hydrated", "Energy", "Comfort" };
    const levels = [_]f64{ o.opinion.rating, m.mood.excitement, 1 - g.hunger, 1 - g.thirst, g.energy, 1 - g.bladder };
    var cols: [2]clay.Rect = undefined;
    clay.row(.{ .x = b.x, .y = b.y, .w = b.w, .h = 25 }, 4, &.{ 0, 0 }, &cols);
    for (tags, levels, 0..) |tag, v, i| {
        const y = b.y + f(i / 2) * 29;
        if (!b.visible(y, 25)) continue;
        const col = cols[i % 2];
        const value = std.math.clamp(v, 0, 1);
        const amount = try print(&buf, "{d:.0}%", .{@round(value * 100)});
        try inspection.meter(c, col.x, y, col.w, tag, amount, value);
    }
    b.y += 87;
    if (p.size > 1) {
        try dev.bodyText(b, try partyLine(p, p.leader().eql(m.handle), &buf), kit.small, 24, kit.dim);
        var x = b.x;
        for (p.members[0..p.size]) |*member| {
            if (member.handle.eql(m.handle)) continue;
            const name = labels.name(s, p, member).first;
            const bw = Canvas.labelWidth(name, kit.body) + 18;
            if (x + bw > b.x + b.w) {
                x = b.x;
                b.y += 34;
            }
            if (b.visible(b.y, 30)) try c.button(x, b.y, bw, 30, name, .{ .guests = .{ .select = .{ .party = p.id, .person = member.handle } } }, false);
            x += bw + 4;
        }
        b.y += 34;
    }
    if (p.lodging != 0) if (s.buildings.get(p.lodging)) |lot| {
        const top = b.y;
        try dev.bodyText(b, try stayLine(s, m, lot.definition(s.catalog.?.data()).name, &buf), kit.small, 24, kit.good);
        if (b.visible(top, b.y - top) and c.area(b.x, top, b.w, b.y - top, .block)) try hoverStay(c, s, m);
    };
    const seen_top = b.y;
    var seen = std.Io.Writer.fixed(&buf);
    try seen.writeAll("Seen: ");
    for (s.catalog.?.data().species, 0..) |sp, i| {
        if (!s.visits.glances.seen(p, o.readout.member, @intCast(i))) continue;
        if (seen.end + sp.name.len + 2 > buf.len) {
            var part: Text = seen.buffered();
            while (part.len > 0) {
                const one = dev.wrap(c, &part, b.w, kit.small);
                if (b.visible(b.y, 20)) try dev.line(c, b.x, kit.capTop(b.y, 13), b.w, one, kit.small, kit.dim);
                b.y += 24;
            }
            seen = std.Io.Writer.fixed(&buf);
        }
        if (seen.end > "Seen: ".len) try seen.writeAll(", ");
        try seen.writeAll(sp.name);
    }
    if (s.visits.glances.count(p, o.readout.member) == 0) try seen.writeAll("no dinosaurs yet");
    {
        var part: Text = seen.buffered();
        while (part.len > 0) {
            const one = dev.wrap(c, &part, b.w, kit.small);
            if (b.visible(b.y, 20)) try dev.line(c, b.x, kit.capTop(b.y, 13), b.w, one, kit.small, kit.dim);
            b.y += 24;
        }
    }
    try favoriteHint(b, s, o, seen_top);
    var first = true;
    var thought_count: usize = 0;
    // The strongest thought, then complaints before praise, three in all. The
    // star rating page and Guest Feedback have the rest.
    for ([_]enum { main, bad, good }{ .main, .bad, .good }) |pass| for (std.enums.values(mood.Thought)) |key| {
        if (key == .welcome or thought_count == 3) continue;
        const main = key == o.opinion.primary;
        if (main != (pass == .main)) continue;
        if (!main and (o.opinion.parts.reasons & mood.flag(key) == 0 or labels.remark(key).good != (pass == .good))) continue;
        thought_count += 1;
        if (first) {
            if (b.visible(b.y, 26)) _ = try kit.section(c, b.x, b.y, b.w, "Thinking", false, kit.head);
            b.y += 30;
            first = false;
        }
        const msg = labels.remark(key);
        var rest: Text = try print(&buf, "\"{s}\"", .{msg.text});
        while (rest.len > 0) {
            const one = dev.wrap(c, &rest, b.w, kit.small);
            if (b.visible(b.y, 20)) try dev.line(c, b.x, kit.capTop(b.y, 13), b.w, one, kit.small, if (msg.good) kit.good else kit.bad);
            b.y += 24;
        }
    };
    if (thought_count > 0) b.y -= 4;
}

test "open-operate group captions name the leader without counting a couple twice" {
    var p = std.mem.zeroes(records.Party);
    p.kind = .couple;
    p.size = 2;
    var buf: [92]u8 = undefined;
    try std.testing.expectEqualStrings("Couple, leading the way", try partyLine(&p, true, &buf));
    try std.testing.expectEqualStrings("Couple", try partyLine(&p, false, &buf));
    p.kind = .family;
    p.size = 4;
    try std.testing.expectEqualStrings("Family of 4", try partyLine(&p, false, &buf));
}

test "open-operate a child keeps a personal countdown and live rating during treatment" {
    const t = std.testing;
    const reference = @import("../../tests/open_operate_test.zig");
    var p = try reference.operations();
    defer p.deinit();
    const s = &p.sim;
    try reference.admitFamily(s);
    const party = &s.visits.parties.items[s.visits.parties.items.len - 1];
    const h = party.members[2].handle;
    var orbit = @import("../../presentation/rendering/camera.zig").Orbit.home(s, 256);
    var inspection_owner = visits.Inspector.init(&orbit);
    inspection_owner.party_id = party.id;
    inspection_owner.handle = h;
    const child = labels.name(s, party, &party.members[2]);
    var buffer: [256]u8 = undefined;
    const medical = @import("../../game/staff/dispatch_medical.zig");
    try t.expect(try medical.emergency(s, h, .fall));
    const started = Selection.capture(s, inspection_owner.report(s).guest.?).?;
    const initial = (try medicalText(s, started, &buffer)).?;
    try t.expect(!initial.helped);
    try t.expect(std.mem.startsWith(u8, initial.summary, child.first));
    try t.expect(std.mem.find(u8, initial.summary, "150 s to get help") != null);
    inspection_owner.nextGuest(s.visits.parties.items);
    const sibling = Selection.capture(s, inspection_owner.report(s).guest.?).?;
    try t.expect(try medicalText(s, sibling, &buffer) == null);
    inspection_owner.handle = h;
    const until = s.time.tick + HZ;
    while (s.time.tick < until) try s.step();
    const here = Selection.capture(s, inspection_owner.report(s).guest.?).?;
    const following = (try medicalText(s, here, &buffer)).?;
    try t.expect(std.mem.find(u8, following.summary, "149 s to get help") != null);
    try p.restart();
    const readout = inspection_owner.report(s).guest.?;
    try t.expectEqual(h, readout.handle.?);
    const after = Selection.capture(s, readout).?;
    try t.expectEqualDeep(child, labels.name(s, after.party, after.person));
    try t.expectApproxEqAbs(here.opinion.rating, after.opinion.rating, 0.0001);
    const reloaded = (try medicalText(s, after, &buffer)).?;
    try t.expect(std.mem.find(u8, reloaded.summary, "149 s to get help") != null);
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    var panel = hud.Ui{};
    panel.guests.page = .guest;
    const canvas = hud.Canvas{ .ui = &panel, .mesh = &mesh, .width = 960, .height = 600 };
    try draw(canvas, s, inspection_owner.report(s));
    const glyph = @import("../../tests/hud_text.zig");
    try glyph.expectText(&mesh, child.first);
    try glyph.expectText(&mesh, "149 s");
    try glyph.expectText(&mesh, "Happiness");
    try glyph.expectText(&mesh, "Energy");
    panel.guests.page = .thoughts;
    panel.used = 0;
    mesh.clear();
    try draw(canvas, s, inspection_owner.report(s));
    try glyph.expectText(&mesh, "WHERE THE");
    try glyph.expectText(&mesh, "STARS COME FROM");
    // The full-height guest and employee cards can share the short screen
    // with the enlarged map. Their hits must not enter its interactive area.
    panel.settings.labels = true;
    panel.settings.minimap = true;
    panel.large_map = true;
    panel.guests.page = .guest;
    const bounds = @import("../hud/overlay.zig").bounds(canvas, false);
    for (0..2) |which| {
        panel.used = 0;
        mesh.clear();
        if (which == 0) {
            try draw(canvas, s, inspection_owner.report(s));
            try glyph.expectText(&mesh, "149 s");
            try glyph.expectText(&mesh, "Happiness");
        } else {
            const names = @import("../../game/simulation/people_names.zig");
            const h_staff = for (s.ops.actors.items) |actor| {
                if (names.staff(s, actor.duty.person) != null) break actor.duty.person;
            } else return error.NoEmployee;
            var roster = try @import("../../presentation/staff.zig").Panel.inspect(&orbit, s, h_staff);
            try @import("roster_people.zig").onMap(canvas, s, roster.report(s));
            try glyph.expectText(&mesh, names.staff(s, h_staff).?.first);
        }
        try t.expect(panel.used > 0);
        for (panel.hits[0..panel.used]) |hit| {
            const rect = hit.rect;
            try t.expect(rect.x >= 167 and rect.x + rect.w <= bounds.left);
        }
    }
    const treated = s.ops.stats.treated;
    const limit = s.time.tick + 150 * HZ;
    while (s.ops.stats.treated == treated and s.time.tick < limit) try s.step();
    try t.expect(s.ops.stats.treated > treated);
    try t.expect(s.ops.cases.rows.items.len == 0);
}

test {
    _ = @import("staff_parity_test.zig");
}
