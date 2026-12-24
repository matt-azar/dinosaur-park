//! Short-lived messages from Advisor._finish and Hud._on_action_message.
//! A card is a snapshot of a review. Commands look up its ID again at click
//! time, so a stale quote can never spend money.
const std = @import("std");
const clay = @import("../clay.zig");
const hud = @import("hud.zig");
const advice = @import("../../game/advisers/advisers.zig");
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const Text = []const u8;
const amounts = @import("../management/counsel.zig").amounts;
const Rect = clay.Rect;
const Card = advice.Card;
const teal = 0x1e4a48;
const ink = 0x30291e;
const red = 0x96361e;
const gap = 6;

fn headline(issue: advice.Issue) Text {
    return switch (issue) {
        .welcome => "Welcome to the park",
        .headquarters => "Build park headquarters",
        .gate => "Build a park entrance",
        .hatchery => "Build a hatchery",
        .dinosaur => "Release your hatchlings",
        .viewing => "Give guests a better view",
        .open => "Ready to open the park",
        .empty => "Attract more visitors",
        .losing => "The park is losing money",
        .fee => "Review admission",
        .price => "Adjust prices",
        .needs => "What guests need",
        .crowd => "Ease the crowds",
        .repairs => "Repairs needed",
        .staffing => "A position is open",
        .safety => "Keep guests safe",
        .cleaners => "Help the cleaning crew",
        .grounds => "Care for the grounds",
        .staff_housing => "House staff in the park",
        .demand => "Meet visitor demand",
        .exhibit => "Improve an exhibit",
        .hidden => "Open up the view",
        .launch => "Announce a new arrival",
        .illness => "An animal needs care",
        .hunger => "A hungry dinosaur",
        .thirst => "A dinosaur needs water",
        .escape => "A dinosaur is loose",
        .comfort => "Check animal comfort",
        .cover => "Adjust tree cover",
        .group => "Check the herd size",
        .feeder => "Review the feeders",
        .study => "Start a study",
        .lab => "A lab for fossils",
        .expedition => "Send a dig team",
        .project => "Develop a new project",
        .hatch => "Incubate an egg",
        .release => "Release a hatchling",
        .genome => "Work on a genome",
        .nests => "Check the nests",
        .breeding => "Encourage breeding",
        .fence => "Check the enclosure",
        .contracts => "Call in contractors",
        .preservation => "Protect the collection",
        .close => "Close the park for safety",
        .fence_repair => "Repair the fence",
        .campaign => "Advertise the park",
        .mascot => "Choose a mascot",
    };
}

const Message = struct {
    card: Card,
    life: f32 = 30,
};
const Stamp = struct { id: u64 = 0, until: u64 = 0 };

pub const Inbox = struct {
    messages: [3]Message = undefined,
    count: usize = 0,
    hovered: u64 = 0,
    prior: u64 = 0,
    posted: [64]Stamp = @splat(.{}),
    reviewed: ?u64 = null,
    changes: u64 = 0,
    care_tick: ?u64 = null,
    care_graph: ?u64 = null,

    fn remove(self: *Inbox, i: usize) void {
        if (self.hovered == self.messages[i].card.id()) self.hovered = 0;
        self.count -= 1;
        std.mem.copyForwards(Message, self.messages[i..self.count], self.messages[i + 1 .. self.count + 1]);
    }
    pub fn close(self: *Inbox, id: u64) void {
        for (self.messages[0..self.count], 0..) |*note, i| if (note.card.id() == id) return self.remove(i);
    }
    pub fn advance(self: *Inbox, seconds: f32) void {
        var i: usize = 0;
        while (i < self.count) {
            const note = &self.messages[i];
            if (note.card.id() != self.hovered) note.life -= seconds;
            if (note.life <= 0) self.remove(i) else i += 1;
        }
        self.prior = self.hovered;
        self.hovered = 0;
    }

    fn post(self: *Inbox, card: Card, now: u64, repeat: u64) bool {
        var oldest: usize = 0;
        for (&self.posted, 0..) |*stamp, i| {
            if (stamp.id == card.id() and now < stamp.until) return false;
            if (stamp.until < self.posted[oldest].until) oldest = i;
        }
        self.posted[oldest] = .{ .id = card.id(), .until = now + repeat };
        self.close(card.id());
        if (self.count == self.messages.len) {
            var least: usize = 0;
            for (&self.messages, 0..) |*m, i| if (m.card.priority < self.messages[least].card.priority) {
                least = i;
            };
            if (card.priority < self.messages[least].card.priority) return false;
            self.remove(least);
        }
        self.messages[self.count] = .{ .card = card };
        self.count += 1;
        return true;
    }

    fn refresh(self: *Inbox, s: *const Sim) void {
        const state = &s.advisers;
        // An order can be placed while paused, or while the player is
        // hovering over the quote. Check before laying out its buttons.
        if (s.catalog != null and self.count != 0) {
            const graph_changed = self.care_graph != s.input.graph_version;
            const check_care = graph_changed or self.care_tick != s.time.tick;
            self.care_tick = s.time.tick;
            self.care_graph = s.input.graph_version;
            var i = self.count;
            while (i > 0) {
                i -= 1;
                const card = &self.messages[i].card;
                if (!@import("../../game/advisers/adviser_safety.zig").repairCurrent(s, card, graph_changed)) {
                    self.remove(i);
                    continue;
                }
                if (card.action == .release and s.buildings.waiting[card.action.release] == 0) {
                    self.remove(i);
                    continue;
                }
                if (!check_care or card.issue != .illness) continue;
                if (card.target.kind == .animal) {
                    const pop = &s.population.?;
                    for (pop.herd.kernel.d_live, 0..) |live, index| {
                        if (live == 0) continue;
                        const d = pop.herd.kernel.dinoRow(index);
                        if (d.number != @as(f64, @floatFromInt(card.target.id))) continue;
                        const h = pop.registry.handle(.dinosaur, index) orelse continue;
                        if (@import("../../game/staff/dispatch_ranger.zig").recommendCare(s, h, d)) break;
                    } else self.remove(i);
                } else if (graph_changed and advice.find(s, card.id()) == null) self.remove(i);
            }
        }
        const changes = @as(u64, state.accepted) + state.dismissed;
        if (self.reviewed == state.reviewed and self.changes == changes) return;
        if (self.reviewed != null and self.reviewed.? > state.reviewed) self.* = .{};
        self.reviewed = state.reviewed;
        self.changes = changes;
        if (state.reviewed == 0 or s.catalog == null) return;
        const half_day = @import("../../game/economy/economy.zig").dayTicks(s.catalog.?.data()) / 2;
        for (std.enums.values(advice.Role)) |role| {
            const review = advice.list(s, role);
            var i: usize = 0;
            while (i < self.count) {
                const note = &self.messages[i];
                if (note.card.role == role) {
                    for (review.items()) |*item| {
                        if (item.id() == note.card.id()) {
                            note.card = item.*;
                            break;
                        }
                    } else {
                        self.remove(i);
                        continue;
                    }
                }
                i += 1;
            }
            var sent: usize = 0;
            for (review.items()) |*item| {
                if (item.priority == 0 or (sent >= 2 and item.priority < 3)) continue;
                // Keep the full list in the manager. Present one example
                // per topic unless each incident needs immediate attention.
                if (item.priority < 3) {
                    for (self.messages[0..self.count]) |*m| {
                        if (m.card.issue == item.issue) break;
                    } else {
                        if (self.post(item.*, s.time.tick, half_day)) sent += 1;
                    }
                } else if (self.post(item.*, s.time.tick, half_day)) sent += 1;
            }
        }
    }
};

fn contains(c: hud.Canvas, box: Rect) bool {
    return box.contains(c.ui.mouse[0], c.ui.mouse[1]);
}

fn paint(c: hud.Canvas, item: *const Card, box: Rect, open: bool) !void {
    try c.plate(box.x, box.y, box.w, box.h);
    const dave = item.role == .dave;
    const tone: u32 = if (item.priority >= 3) red else teal;
    var head: [2]Rect = undefined;
    clay.row(.{ .x = box.x + 8, .y = box.y + 7, .w = box.w - 16, .h = 38 }, 9, &.{ 38, 0 }, &head);
    try c.picture(head[0].x, head[0].y, 38, if (dave) "dave" else "paula");
    const text = head[1];
    _ = c.area(box.x, box.y, box.w, 52, if (dave) .advice else .paleo);
    const who: Text = if (dave) "Dave  •  Park manager" else "Paula  •  Head paleontologist";
    const title = headline(item.issue);
    if (!open and c.bodyWidth(title, 13) > text.w - 2) {
        // Beside an open window the card is narrow, so its headline takes two lines.
        var two = @import("../management/counsel.zig").Body{ .c = c, .x = text.x, .y = text.y + 4, .w = text.w, .hi = box.y + box.h };
        return two.paragraph(0, two.w, title, 12, 15, tone);
    }
    try c.line(text.x, text.y + @as(f32, if (open) 19 else 12.5), text.w - 2, title, 13, tone);
    if (!open) return;
    try c.text(text.x, text.y + 1, who, 10, 0x5d5548);
    var b = @import("../management/counsel.zig").Body{ .c = c, .x = box.x + 13, .y = box.y + 54, .w = box.w - 26, .hi = box.y + box.h };
    var message: [604]u8 = undefined;
    try b.paragraph(0, b.w, amounts(item.line.text(), &message), 12, 18, ink);
    var buttons: [3]Rect = undefined;
    const act = item.action != .none;
    const show = item.target.kind != .none;
    const n: usize = 1 + @as(usize, @intFromBool(act)) + @intFromBool(show);
    const widths = [_]f32{ 0, 78, 73 };
    clay.row(.{ .x = b.x, .y = box.y + box.h - 42, .w = b.w, .h = 31 }, 5, if (n == 2) &.{ 0, 73 } else widths[0..n], buttons[0..n]);
    for (buttons[0..n], 0..) |r, i| {
        if (act and i == 0) {
            var buf: [80]u8 = undefined;
            var price: [28]u8 = undefined;
            const label = if (item.cost > 0 and item.action != .build) try std.fmt.bufPrint(&buf, "{s}  {s}", .{ item.action.label(), hud.dollars(&price, item.cost) }) else item.action.label();
            try c.button(r.x, r.y, r.w, r.h, label, .{ .counsel = .{ .accept = @import("../management/counsel.zig").Offer.from(item) } }, true);
        } else if (i + 1 == n) {
            try c.button(r.x, r.y, r.w, r.h, "Dismiss", .{ .counsel = .{ .dismiss = item.id() } }, false);
        } else try c.button(r.x, r.y, r.w, r.h, "Show me", .{ .counsel = .{ .show = item.target } }, false);
    }
}

pub fn draw(c: hud.Canvas, s: *const Sim) !void {
    const box = &c.ui.counsel.inbox;
    box.refresh(s);
    if (box.count == 0) return;
    var bottom = c.height - 12;
    var roof: f32 = 62;
    var max_width: f32 = 372;
    var dock: f32 = 0;
    for (c.ui.hits[0..c.ui.used]) |hit| {
        if (hit.action != .block) continue;
        const r = hit.rect;
        if (r.x <= 16 and r.y > 55 and r.w <= 178) {
            roof = @max(roof, r.y + r.h + gap);
            dock = @max(dock, r.x + r.w + gap);
        } else if (r.y + r.h > bottom - 80 and r.x <= 390 and r.w > 200) {
            if (r.x < 235) bottom = @min(bottom, r.y - gap) else max_width = @min(max_width, r.x - 20);
        }
    }
    // Keep the card under the pointer while it grows upward. On short
    // displays the expanded sheet extends to the right of the dock.
    var i = box.count;
    while (i > 0) {
        i -= 1;
        const item = &box.messages[i].card;
        const width = @min(max_width, @ceil(c.bodyWidth(headline(item.issue), 13)) + 82);
        const beside = bottom - 52 < roof;
        if (beside and i + 1 < box.count) break;
        const closed = Rect{ .x = if (beside) @max(12, dock) else 12, .y = bottom - 52, .w = width, .h = 52 };
        if (closed.y < 62) break;
        const full_w: f32 = 372;
        var b = @import("../management/counsel.zig").Body{ .w = full_w - 26 };
        var message: [604]u8 = undefined;
        try b.paragraph(0, b.w, amounts(item.line.text(), &message), 12, 18, ink);
        const height = 104 + b.y;
        const foot = if (max_width >= full_w) bottom else @min(bottom, c.height - 65);
        const r = Rect{ .x = if (foot - height < roof) @max(12, dock) else 12, .y = foot - height, .w = full_w, .h = height };
        const was_open = box.prior == item.id() or box.hovered == item.id();
        const bridge = Rect{ .x = closed.x, .y = @min(closed.y, foot - 12), .w = @max(closed.w, r.x + 12 - closed.x), .h = bottom - @min(closed.y, foot - 12) };
        if (contains(c, closed) or (was_open and (contains(c, r) or contains(c, bridge)))) {
            box.hovered = item.id();
            if (!contains(c, r)) try paint(c, item, closed, false);
            try paint(c, item, r, true);
            return;
        }
        try paint(c, item, closed, false);
        bottom = closed.y - gap;
    }
}

test "adviser card headlines have no numbers" {
    for (std.enums.values(advice.Issue)) |issue| {
        for (headline(issue)) |ch| try std.testing.expect(ch != '#' and !std.ascii.isDigit(ch));
    }
}

test "adviser inbox keeps urgent headlines, pauses on hover and limits repeat messages" {
    const t = std.testing;
    var q = Inbox{};
    const urgent = Card{ .role = .dave, .issue = .escape, .priority = 3 };
    try t.expect(q.post(urgent, 1, 500));
    try t.expect(!q.post(urgent, 2, 500));
    for (0..3) |i| try t.expect(q.post(.{ .role = .paula, .issue = .study, .priority = 1, .key = @intCast(i) }, 2, 500));
    try t.expectEqual(3, q.count);
    try t.expectEqual(urgent.id(), q.messages[0].card.id());
    q.hovered = urgent.id();
    q.advance(31);
    try t.expectEqual(1, q.count);
    q.advance(31);
    try t.expectEqual(0, q.count);
    try t.expect(!q.post(urgent, 499, 500));
    try t.expect(q.post(urgent, 501, 500));
}

test "Dave retracts a hovered contractor offer when a mechanic takes over between reviews" {
    const t = std.testing;
    const park = @import("park");
    const counsel = @import("../management/counsel.zig");
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    defer park.world.shutdown();
    const bytes = (try @import("../../world/island.zig").create(t.allocator, &catalog, 12345, 128)).bytes;
    defer t.allocator.free(bytes);
    var s = try Sim.init(try @import("../../saves/format.zig").Capture.parse(bytes), t.allocator);
    defer s.deinit();
    try @import("../../game/simulation/command.zig").load(&s, @import("content").file("examples/operations.json"));
    while (s.time.tick < 1100) try s.step();
    try s.submit(.{ .staff = .{ .role = .maintenance, .count = 0 } });
    s.buildings.rows.items[s.buildings.index(6).?].broken = true;
    const cards = advice.list(&s, .dave);
    const card = for (cards.items()) |item| {
        if (item.action == .repair and item.action.repair == 6) break item;
    } else return error.NoRepairOffer;
    var ui = counsel.Ui{};
    const box = &ui.inbox;
    box.refresh(&s);
    const before = box.count;
    box.hovered = card.id();
    box.refresh(&s);
    try t.expect(before > 0 and before == box.count);
    const balance = s.economy.?.cash;
    try s.submit(.{ .staff = .{ .role = .maintenance, .count = 1 } });
    try s.submit(.{ .dispatch = .{ .task = .repair, .lot = 6 } });
    try t.expect(s.ops.repairing(6));
    box.refresh(&s);
    try t.expectEqual(before - 1, box.count);
    try t.expectEqual(0, box.hovered);
    try t.expectError(error.AdviceExpired, counsel.click(&ui, &s, .{ .accept = counsel.Offer.from(&card) }));
    try t.expectEqual(balance, s.economy.?.cash);
    try t.expectEqual(0, s.ops.contracted);
    while (s.time.tick < 2400 and s.ops.repairing(6)) try s.step();
    try t.expect(!s.buildings.get(6).?.broken);
    box.refresh(&s);
    for (box.messages[0..box.count]) |note| try t.expect(note.card.id() != card.id());
    try t.expectEqual(0, s.ops.contracted);
}

test "moving into a raised adviser card keeps its actions live over the park toolbar" {
    const t = std.testing;
    var ui = hud.Ui{};
    const s = Sim{ .allocator = t.allocator, .input = undefined, .time = undefined, .visitors = undefined, .population = null, .scenery = undefined };
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    const c = hud.Canvas{ .ui = &ui, .mesh = &mesh, .width = 900, .height = 580 };
    const inbox = &ui.counsel.inbox;
    var note = Card{ .role = .dave, .issue = .repairs, .priority = 2, .action = .{ .repair = 8 }, .target = .{ .kind = .building, .id = 8 } };
    note.line.formatInto("The viewing tower is closed for repairs.", .{});
    try t.expect(inbox.post(note, 50, 500));
    ui.mouse = .{ 175, 498 };
    for (0..2) |frame| {
        ui.used = 0;
        mesh.clear();
        inbox.advance(0.1);
        _ = c.area(10, 76, 145, 404, .block);
        _ = c.area(130, 524, 640, 46, .block);
        try draw(c, &s);
        try t.expectEqual(note.id(), inbox.hovered);
        var found: usize = 0;
        for (ui.hits[0..ui.used]) |hit| {
            if (hit.action != .counsel) continue;
            const r = hit.rect;
            try t.expect(r.y + r.h < 524);
            const mx = r.x + r.w / 2;
            const my = r.y + r.h / 2;
            try t.expectEqualDeep(hit.action, ui.hit(mx, my).?.action);
            if (hit.action.counsel == .dismiss and frame == 0) ui.mouse = .{ mx, my };
            found += 1;
        }
        try t.expectEqual(3, found);
    }
}

test "research-story Paula retracts a hovered release offer on selling the last hatchling" {
    const t = std.testing;
    var p = try @import("../../game/research/program_test.zig").Park.init();
    defer p.deinit();
    const s = &p.sim;
    try p.place("hatchery");
    try p.place("entrance");
    s.buildings.open = true;
    s.buildings.waiting[0] = 2;
    const cards = advice.list(s, .paula);
    const card = for (cards.items()) |item| {
        if (item.action == .release and item.action.release == 0) break item;
    } else return error.MissingRelease;
    var box = Inbox{};
    try t.expect(box.post(card, s.time.tick, 7200));
    box.hovered = card.id();
    const sell = @import("../../game/simulation/command.zig").Action{ .sell_hatchling = .{ .species = "edmontosaurus" } };
    try s.submit(sell);
    box.refresh(s);
    try t.expectEqual(1, box.count);
    try t.expectEqual(card.id(), box.hovered);
    try s.submit(sell);
    box.refresh(s);
    try t.expectEqual(0, box.count);
    try t.expectEqual(0, box.hovered);
    try t.expectEqual(0, s.buildings.waiting[0]);
}
