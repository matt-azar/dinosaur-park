//! Calendar and opening requirements for a generated park. The advisers
//! supply the same next action as their overview cards.
const std = @import("std");
const clay = @import("../clay.zig");
const print = std.fmt.bufPrint;
const hud = @import("../hud/hud.zig");
const advice = @import("advice.zig");
const Simulation = @import("../../game/simulation/simulation.zig").Simulation;
const weather = @import("../../world/weather.zig");
const teal = 0x1e4a48;
const ink = 0x2b231d;
const sand = 0xd8c49a;
const rust = 0xa8432f;
const paper = 0xf3e7cb;
const Text = []const u8;

pub const Calendar = struct {
    sky: weather.State,
    minutes: u64,

    pub fn read(w: *Simulation) Calendar {
        if (w.isReserve()) {
            const reserve = @import("../../game/survival/reserve.zig");
            return .{ .sky = reserve.season(w), .minutes = reserve.clockMinutes(w) };
        }
        const day = @import("../../game/economy/economy.zig").dayTicks(w.catalog.?.data());
        return .{
            .sky = @import("../../game/missions/scenario.zig").forecast(w, w.time.tick, w.time.alpha()),
            .minutes = 360 + 960 * (w.time.tick % day) / day,
        };
    }
};

/// Events.weather_name in 0.3.1: Godot's capitalize() of the storm name.
fn weatherName(kind: weather.Kind) Text {
    return switch (kind) {
        .clear => "Clear",
        .cloudy => "Cloudy",
        .shower => "Rain Shower",
        .storm => "Storm",
        .severe => "Severe Storm",
    };
}

/// 0.3.1's status clock (hud.gd): day, season, time and weather on one line.
pub fn clockLine(buf: []u8, w: *Simulation) Text {
    const now = Calendar.read(w);
    const sky = now.sky;
    const day = if (w.isReserve()) @import("../../game/survival/reserve.zig").day(w) else w.economy.?.day;
    const line = print(buf, "Day {d}, {s} season  {d:0>2}:{d:0>2}  {s}", .{ day, if (sky.wet) "wet" else "dry", now.minutes / 60, now.minutes % 60, weatherName(sky.kind) }) catch return "";
    const warning = sky.warning orelse return line;
    const rest = print(buf[line.len..], "  {s} soon", .{weatherName(warning)}) catch return line;
    return buf[0 .. line.len + rest.len];
}

/// 0.3.1 colors the clock WARN while a storm blows or is coming.
pub fn clockColor(w: *Simulation) u32 {
    const sky = Calendar.read(w).sky;
    return if (sky.warning != null or sky.kind == .severe or sky.kind == .storm) 0x6b5139 else ink;
}

pub fn clock(c: hud.Canvas, w: *Simulation, x: f32, y: f32, width: f32) !void {
    var buf: [120]u8 = undefined;
    try c.centered(x, y, width, clockLine(&buf, w), hud.Canvas.button_size, clockColor(w));
}

pub fn feedback(c: hud.Canvas, w: *Simulation) !void {
    try @import("guests_feedback.zig").draw(c.besideDock(), w);
}

pub const Choice = @import("finance.zig").Choice;
pub const Ui = struct {
    books: ?u32 = null,
    fence: @import("../../game/visitors/visitor_fence.zig").Snapshot = .{},
};
pub const Action = union(enum) {
    price: struct { choice: Choice, raise: bool },
    repair: u32,
    contract: u32,
    feeder: struct { id: u32, on: bool },
    books: u32,
};

fn change(ui: *hud.Ui, w: *Simulation, a: Action) !void {
    switch (a) {
        .price => |p| {
            var buf: [129]u8 = undefined;
            const set = try p.choice.change(w.catalog.?.data(), &w.economy.?.prices, p.raise, &buf);
            try w.submit(.{ .price = set });
        },
        .repair => |id| {
            try w.submit(.{ .dispatch = .{ .task = .repair, .lot = id } });
            ui.message("A repair request is on the workshop list.");
        },
        .contract => |id| {
            try w.submit(.{ .contract = id });
            ui.message("The contractor has finished the repairs.");
        },
        .feeder => |feeder| {
            try w.submit(.{ .feeder = .{ .id = feeder.id, .on = feeder.on } });
        },
        .books => |id| {
            const state = &ui.park_control;
            state.books = if (state.books == id) null else id;
        },
    }
}

pub fn click(ui: *hud.Ui, w: *Simulation, a: Action) !?hud.Action {
    change(ui, w, a) catch |err| switch (err) {
        error.OutOfMemory => return err,
        error.InsufficientFunds => ui.message("There isn't enough cash for an outside repair."),
        error.PriceLimit, error.InvalidPrice, error.NoChange => ui.message("That price is already at its limit."),
        error.BuildingInUse => ui.message("Wait until the last guest leaves to request service."),
        error.NoSuchBuilding => ui.message("That building was removed."),
        error.BuildingNotReady => ui.message("Wait for construction to finish."),
        error.AlreadyDispatched, error.NoBrokenBuildings => ui.message("Repairs are already under way or complete."),
        error.InaccessibleBuilding => ui.message("Give the crew access with a path or road beside the building."),
        error.DispatchLimit => ui.message("The workshop list is full. Try again after a repair."),
        else => ui.message(@errorName(err)),
    };
    return null;
}

const Body = @import("counsel.zig").Body;
const dev = @import("development.zig");
const Canvas = hud.Canvas;
const font = @import("../font.zig");
const jade = 0x287064;
const dim = 0x63584a;
const ochre = 0xa06417;
const Point = @Vector(2, f32);
const Sales = @import("report_prices.zig");
const attendance = @import("report_attendance.zig");
const labels = @import("guests_labels.zig");
const review = @import("guests_feedback.zig");

fn f(n: anytype) f32 {
    return @floatFromInt(n);
}

fn gate(b: *Body, w: *Simulation, guide: advice.Survey) !void {
    const em15 = Canvas.button_size;
    const open = w.buildings.open;
    const closed = @import("../../game/missions/story.zig").shut(w);
    const ready = !closed and guide.hq_ready and guide.gate_ready and guide.exhibited != 0;
    if (b.visible(b.y, 30)) {
        const c = b.c.?;
        const btn_label: Text = if (open) "Close the park" else "Open the park";
        const btn_w = Canvas.labelWidth(btn_label, em15) + 18;
        const btn_x = b.x + @min(194, @max(124, b.w - btn_w));
        try dev.line(c, b.x, b.y + 20 - em15, btn_x - b.x - 8, if (open) "The park is open" else "The park is closed", em15, if (open) 0x205644 else 0x913523);
        if (open or ready) try c.button(btn_x, b.y, btn_w, 30, btn_label, .gate, false) else {
            try dev.disabled(c, btn_x, b.y, btn_w, btn_label, "Finish setup before opening.");
        }
    }
    b.y += 40;
    if (!open and !ready) {
        const msg: Text = if (closed) "The investigation must end before we can reopen." else if (!guide.hq_ready)
            (if (guide.hq) "Headquarters is still under construction." else "Build Headquarters first.")
        else if (guide.exhibited == 0)
            (if (guide.egg != null) "Release the hatchling in an enclosed exhibit to attract visitors." else "Put a dinosaur on exhibit before opening.")
        else if (!guide.gate_ready and guide.gate) "The entrance is still under construction." else "Place an entrance beside a guest path.";
        try b.paragraph(0, b.w, msg, em15, 25, 0x554b3f);
        if (!closed) {
            var buf: [192]u8 = undefined;
            const tip = if (guide.hq_ready and guide.exhibited == 0) try advice.paula(w, guide, 0, &buf) else try advice.dave(w, guide, 0, &buf);
            if (b.visible(b.y, 30)) try b.c.?.button(b.x, b.y, @min(190, b.w), 30, tip.label, tip.action, true);
            b.y += 34;
        }
    }
    b.y += 20;
}

fn segment(c: Canvas, from: Point, to: Point, color: u32) !void {
    const d = to - from;
    const n = 1.2 / @sqrt(@reduce(.Add, d * d));
    const normal = Point{ -d[1] * n, d[0] * n };
    try c.quad(from + normal, to + normal, to - normal, from - normal, color);
}
fn history(c: Canvas, x: f32, y: f32, width: f32, w: *const Simulation, room: f32) !void {
    const days = w.economy.?.history.rows();
    const live = c.window == null;
    const visitors: u32 = if (live) 0x1f6e69 else 0x226f62;
    const stars: u32 = if (live) 0xa8681c else 0xaa6f1d;
    if (live) {
        try c.rect(x + 6, y + 7, 10, 10, visitors);
        try c.text(x + 20, y + 7, "Most guests at once", Canvas.em(12), ink);
        try c.rect(x + 144, y + 7, 10, 10, stars);
        try c.text(x + 158, y + 7, "Rating", Canvas.em(12), ink);
        try c.shade(x, y + 19, width, @min(126, @max(0, room - 19)), 0, ink, 0.05);
        if (days.len == 0) {
            if (room >= 84) try c.text(x + 10, y + 72, "Nothing yet: the first day's figures appear when it ends.", Canvas.em(12), ink);
            return;
        }
        if (room < 101) return;
    } else {
        try c.rect(x + 6, y + 3, 10, 10, visitors);
        try c.text(x + 21, y, "Most guests at once", 9, ink);
        try c.rect(x + 148, y + 3, 10, 10, stars);
        try c.text(x + 163, y, "Rating", 9, ink);
        try c.box(x, y + 16, width, 104, 4, 0xe6d9bc);
        if (days.len == 0) {
            try c.centered(x + 3, y + 63, width - 6, "The first day's figures will appear when it ends.", 10, ink);
            return;
        }
    }
    var buf: [138]u8 = undefined;
    var ceiling: u32 = 20;
    for (days) |*row| ceiling = @max(ceiling, row.peak);
    const left = x + 46;
    const top = y + @as(f32, if (live) 29 else 22);
    const span = width - 76;
    const bottom = top + 64;
    const mouse = c.ui.mouse;
    const mx = mouse[0] - c.inset;
    const selected: usize = if (mouse[1] >= y and mouse[1] <= y + 120 and mx >= x and mx < x + width)
        @intFromFloat(@round(std.math.clamp((mx - left) / span, 0, 1) * f(days.len - 1)))
    else
        days.len - 1;
    for (0..3) |i| {
        const py = top + 32 * f(i);
        try c.rect(left - 4, py, span + 8, 1, 0xc7b694);
        try c.centered(x, py - 4, 40, try print(&buf, "{d}", .{ceiling * (2 - i) / 2}), 8, visitors);
        try c.centered(left + span + 5, py - 4, 24, ([_]Text{ "5", "2.5", "0" })[i], 8, stars);
    }
    var last_peak: ?Point = null;
    var last_rating: ?Point = null;
    for (days, 0..) |*row, i| {
        const pos = left + span * (if (days.len == 1) @as(f32, 0.5) else f(i) / f(days.len - 1));
        if (i == selected) try c.rect(pos - 1, top, 2, 64, 0xb5a384);
        if (i > 0 and row.fee != days[i - 1].fee) try c.rect(pos - 1, bottom, 3, 6, ochre);
        const peak = Point{ pos, bottom - 64 * f(row.peak) / f(ceiling) };
        if (last_peak) |prev| try segment(c, prev, peak, visitors);
        last_peak = peak;
        if (i == selected or days.len <= 15) try c.box(pos - 3, peak[1] - 3, 6, 6, 3, visitors);
        if (w.visits.books.rating(row.day)) |rating| {
            const next = Point{ pos, bottom - 64 * @as(f32, @floatCast(rating)) };
            if (last_rating) |prev| try segment(c, prev, next, stars);
            last_rating = next;
            if (i == selected or days.len <= 15) try c.box(pos - 3, next[1] - 3, 6, 6, 3, stars);
        } else last_rating = null;
    }
    if (live and room < 125) return;
    const d = &days[selected];
    var rating_buf: [24]u8 = undefined;
    const opinion: Text = if (w.visits.books.rating(d.day)) |r| try print(&rating_buf, "{d:.1} stars", .{r * 5}) else "No ratings";
    try c.centered(x, y + @as(f32, if (live) 110 else 99), width, try print(&buf, "Day {d}   •   {d} guests   •   {s}   •   Ticket ${d}", .{ d.day, d.peak, opinion, d.fee }), 10, ink);
}

fn tastes(b: *Body, w: *const Simulation) !void {
    const Taste = @import("../../game/visitors/visitor_arrivals.zig").Taste;
    const audience = @import("../../game/visitors/visitor_feedback.zig").liveAudience(w);
    if (audience.total == 0) return;
    b.y += 12;
    try b.text("What guests come for", teal);
    for (std.enums.values(Taste)) |kind| {
        var buf: [24]u8 = undefined;
        const share = audience.share(kind);
        try review.bar(b, labels.many(kind), @min(130, b.w * 0.43), share, try print(&buf, "{d:.0}%", .{share * 100}), jade);
    }
    if (b.c != null and b.c.?.window == null) {
        try dev.bodyText(b, "Each guest comes for one thing. Who comes depends on age, children in the party and marketing campaigns. See how each kind rates the park in Guest Feedback.", Canvas.button_size, 25, 0x554b3f);
    } else try b.text("Age, children in the party and marketing influence who comes. Guest Feedback shows how each group rates the park.", dim);
}

fn sheet(b: *Body, w: *Simulation, guide: advice.Survey, forecast: *const attendance.Forecast) !void {
    const data = w.catalog.?.data();
    const em15 = Canvas.button_size;
    var buf: [440]u8 = undefined;
    try gate(b, w, guide);
    try Sales.tickets(b, w);
    if (b.c != null and b.c.?.window == null) {
        try b.paragraph(0, b.w, try print(&buf, "Guests think about ${d:.0} is fair for this park today. That rises with your dinosaurs and reviews. A higher ticket brings fewer guests. It nicks the rating only when the price is well above what the visit gave them. Guests deciding whether to come count the cheaper tickets, so a discount brings more families and seniors.", .{forecast.demand.fair_fee}), em15, 25, 0x554b3f);
        b.y += 26;
        try b.label(0, b.y, "Guests and rating, day by day", em15, teal);
        b.y += 26;
        if (b.visible(b.y, 24)) try history(b.c.?, b.x, b.y, b.w, w, b.hi - b.y);
        b.y += 154;
        try b.paragraph(0, b.w, "The left scale is guests, the right is stars. A tick along the bottom marks a day the ticket price changed. Point at a day for its figures.", em15, 25, 0x554b3f);
        try tastes(b, w);
        b.y += 26;
        try b.paragraph(0, b.w, "Prices apply to every building of that type, including new ones.", em15, 25, 0x554b3f);
    } else {
        try b.paragraph(0, b.w, try print(&buf, "Guests think about ${d:.0} is fair for this park today. That rises with your dinosaurs and reviews. A higher ticket brings fewer guests. The rating drops only if the price is well above what a guest got out of the visit. Discounts bring more families and seniors.", .{forecast.demand.fair_fee}), 10, 25, dim);
        b.y += 26;
        try b.text("Guests and rating, day by day", teal);
        if (b.visible(b.y, 121)) try history(b.c.?, b.x, b.y, b.w, w, 121);
        b.y += 127;
        try b.text("The left scale shows guests, the right shows stars. A tick marks a ticket price change. Point to a day to see its figures.", dim);
        try tastes(b, w);
        try @import("../hud/overlay.zig").links(b, &.{ .guests, .needs, .viewing, .takings, .staff });
        b.y += 16;
        try b.text("Prices apply to every building of that type, including ones you build later.", dim);
    }
    var counts: [512]u16 = @splat(0);
    for (w.buildings.rows.items) |e| counts[e.kind] += 1;
    for (data.buildings, 0..) |*def, i| {
        if (def.price == 0 and def.items.len == 0 and def.meal_price == 0) continue;
        try Sales.prices(b, w, @intCast(i), counts[i], null);
    }
    b.y += 14;
    try attendance.show(b, w, forecast);
}

pub fn draw(full: Canvas, w: *Simulation) !void {
    if (w.economy == null or w.catalog == null) return;
    const c = full.besideDock();
    const width = @min(576, @max(326, c.width - c.inset - 32));
    const guide = advice.Survey.read(w, w.catalog.?.data());
    var measure = Body{ .c = if (c.window == null) c else null, .w = width - 32 };
    const forecast = attendance.Forecast.read(w);
    try sheet(&measure, w, guide, &forecast);
    const height = @min(490, @max(172, c.height - 132), measure.y + 50);
    try @import("guests.zig").frame(c, 16, 64, width, height, "Park & Tickets");
    const top: f32 = if (c.window == null) 106 else 108;
    var body = try Body.scroll(c, 24, top, width - 16, height + 56 - top, measure.y);
    try sheet(&body, w, guide, &forecast);
}

pub fn seasonTip(c: Canvas, w: *Simulation) !void {
    const sky = Calendar.read(w).sky;
    const half: u32 = @intFromFloat(@import("content").rules.days / 2);
    var buf: [155]u8 = undefined;
    try c.box(161, 64, 406, 79, 7, teal);
    try c.text(173, 76, try print(&buf, "{s} season    •    Day {d} of {d}", .{ if (sky.wet) @as(Text, "Wet") else "Dry", sky.day, half }), 12, paper);
    try c.text(173, 98, if (sky.wet) "Eaten grass is growing back." else "Eaten grass will not grow back until the rains.", 10, paper);
    try c.text(173, 119, if (sky.wet) "Storms are more frequent." else "Grass turns brown. Storms are rare and never severe.", 10, paper);
}
