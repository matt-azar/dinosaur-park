//! The fence section and exhibit breakdown in Hud._fill_fence, including
//! the two separate upgrade choices on a shared divider.
const std = @import("std");
const clay = @import("../clay.zig");
const park = @import("park");
const fences = @import("../../game/visitors/visitor_fence.zig");
const exhibits = @import("../../game/visitors/exhibits.zig");
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const hud = @import("../hud/hud.zig");
const Body = @import("counsel.zig").Body;
const chart = @import("guests_feedback.zig");
const inspector = @import("inspection.zig");
const live = inspector.live;
const dev = @import("development.zig");
const print = std.fmt.bufPrint;
const Text = []const u8;
const kit = @import("kit.zig");
const ink = kit.text;
const teal = kit.good;
const rust = kit.bad;
const dim = kit.dim;
const ochre = kit.warn;
pub const pick = fences.pick;

pub const Action = union(enum) {
    mend: u32,
    upgrade: fences.Quote,
};

fn apply(ui: *hud.Ui, s: *Sim, a: Action) !void {
    if (ui.inspected != null or ui.inspected_fence != switch (a) {
        .mend => |id| id,
        .upgrade => |q| q.edge,
    }) return error.NoFence;
    switch (a) {
        .mend => |id| {
            try s.submit(.{ .dispatch = .{ .task = .mend, .lot = id } });
            ui.message("Fence repair added to the workshop list.");
        },
        .upgrade => |quote| {
            try fences.upgrade(s, quote);
            var buf: [96]u8 = undefined;
            var dollars: [28]u8 = undefined;
            ui.message(try print(&buf, "Upgraded to high-security fence for {s}.", .{hud.dollars(&dollars, @intCast(quote.cost))}));
        },
    }
    ui.park_control.fence = .{};
}

pub fn click(ui: *hud.Ui, s: *Sim, a: Action) !?hud.Action {
    apply(ui, s, a) catch |err| switch (err) {
        error.OutOfMemory => return err,
        error.InsufficientFunds => ui.message("There isn't enough cash for this upgrade."),
        error.NoFence, error.NoChange, error.QuoteChanged, error.NoExhibit => ui.message("The fence changed. Check the new price and sections."),
        error.InvalidDispatch, error.AlreadyDispatched => ui.message("Repairs are already under way or complete."),
        error.DispatchLimit => ui.message("The workshop list is full. Try again after a repair."),
        error.DevelopmentRequired => ui.message("Develop high-security fencing in Engineering first."),
        error.InvalidEditCount => ui.message("This line is too long. Upgrade a smaller part first."),
        error.OccupiedByResident => ui.message("Wait for the animal or person in the gap to move clear."),
        error.FenceOnBridge, error.BlockedGate, error.FenceAcrossPath, error.FenceThroughBuilding, error.InvalidEntranceFront => ui.message("Clear the obstruction in the gap before rebuilding."),
        else => ui.message(@errorName(err)),
    };
    return null;
}

fn note(b: *Body, text: Text, color: u32) !void {
    if (live(b)) {
        const c = b.c.?;
        var rest = text;
        while (rest.len > 0) {
            const part = dev.wrap(c, &rest, b.w, kit.body);
            if (b.visible(b.y, 25)) try dev.line(c, b.x, kit.capTop(b.y, 15), b.w, part, kit.body, color);
            b.y += 25;
        }
        b.y += 1;
        return;
    }
    try b.paragraph(0, b.w, text, 10, 20, color);
    b.y += 3;
}

fn button(b: *Body, label: Text, action: hud.Action, enabled: bool) !void {
    if (b.visible(b.y, 30)) {
        const c = b.c.?;
        const width = b.w;
        if (enabled) try c.button(b.x, b.y, width, 30, label, action, false) else if (live(b)) {
            try dev.disabled(c, b.x, b.y, width, label, "There isn't enough cash for this upgrade.");
        } else {
            try c.box(b.x, b.y, b.w, 30, 4, 0xe5d6b4);
            try c.buttonLabel(b.x, b.y, b.w, 30, label, dim);
        }
    }
    b.y += if (live(b)) @as(f32, 34) else 35;
}

fn link(b: *Body, t: Text, color: u32, action: hud.Action, hint: Text) !void {
    const c = b.c.?;
    var rest = t;
    const size = if (live(b)) kit.body else 10;
    while (rest.len > 0) {
        const part = dev.wrap(c, &rest, b.w, size);
        if (b.visible(b.y, 25)) {
            const hot = c.area(b.x, b.y, b.w, 25, action);
            const ty = if (live(b)) kit.capTop(b.y, 15) else b.y + 5.5;
            try dev.line(c, b.x, ty, b.w, part, size, if (hot) kit.head else color);
            if (hot) dev.hint(c, hint);
        }
        b.y += 25;
    }
    if (live(b)) b.y += 1;
}

fn status(b: *Body, s: *const Sim, id: u32, part: fences.Section) !void {
    var buf: [120]u8 = undefined;
    if (part.hp > 0) {
        const fraction = part.hp / part.full;
        if (live(b)) {
            try meter(b, "Health", fraction, try print(&buf, "{d:.0} of {d:.0} health.", .{ part.hp, part.full }));
        } else try chart.bar(b, "Health", 79, fraction, try print(&buf, "{d:.0}%", .{100 * fraction}), chart.color(fraction));
        if (live(b)) {
            if (part.gate) try note(b, if (part.open) "Gate open" else "Gate closed", dim);
        } else try note(b, try print(&buf, "{d:.0} of {d:.0}   •   {s}", .{ part.hp, part.full, if (part.gate) @as(Text, if (part.open) "Gate open" else "Gate closed") else if (part.high) "High-security section" else "Ordinary section" }), dim);
    } else if (live(b)) {
        try note(b, "Destroyed. Waiting for a mechanic to rebuild it.", rust);
        try note(b, "While it is down, the area behind it is open.", rust);
    } else try note(b, "Destroyed. This gap is open until the section is rebuilt.", rust);
    if (@import("../../game/missions/plot_line.zig").boundary(s, @import("../../world/edit_fence.zig").Edge.decode(id)))
        try note(b, "This fence protects Moby’s side. Removing it breaks the peace.", rust);
    if (part.hp == part.full) return;
    if (part.hp > 0) try note(b, "Damaged. A mechanic can patch this section.", ochre);
    const cost = s.catalog.?.data().settings.repair_cost;
    const staffed = @import("../../game/economy/economy.zig").projected(s).filled.get(.maintenance) > 0;
    const order = for (s.ops.orders.items) |*o| {
        if (o.work.task == .mend and o.work.lot == id) break o;
    } else null;
    if (order) |o| {
        try note(b, try print(&buf, "{s}    •    Parts ${d}", .{ if (o.worker != null) @as(Text, "Mechanic assigned") else "On the repair list", cost }), teal);
    }
    if (!staffed) {
        const tip = "Staff a Maintenance Workshop for automatic repairs or drag the matching fence over this section.";
        if (live(b)) try link(b, tip, dim, .{ .key = 'j' }, "View staff.") else try note(b, tip, dim);
        if (s.buildings.count(s.catalog.?.data(), .maintenance, s.time.tick) == 0) {
            const tips = @import("../../game/advisers/advisers.zig").list(s, .dave);
            for (tips.items()) |*item| if (item.issue == .fence_repair) {
                try note(b, "Dave can arrange immediate repairs across the park.", teal);
                try button(b, try print(&buf, "Review all fence repairs    ${d}", .{item.cost}), .advice, true);
                break;
            };
        }
        if (!live(b)) try button(b, "View staff", .{ .key = 'j' }, true);
    } else if (order == null) {
        try button(b, try print(&buf, "Request a mechanic    ${d}", .{cost}), .{ .fence_control = .{ .mend = id } }, true);
    }
}

fn total(b: *Body, v: fences.Survey) !void {
    var buf: [145]u8 = undefined;
    try note(b, try print(&buf, "{d}{s} section{s}   •   {d} high-security   •   {d} ordinary", .{ v.sections, if (v.partial) @as(Text, "+") else "", if (v.sections == 1) @as(Text, "") else "s", v.high, v.ordinary() }), dim);
    if (v.damaged != 0 or v.destroyed != 0) try note(b, try print(&buf, "{d} damaged   •   {d} destroyed", .{ v.damaged, v.destroyed }), if (v.destroyed != 0) rust else ochre);
}

fn summary(b: *Body, v: fences.Survey, exhibit: bool) !void {
    var buf: [200]u8 = undefined;
    const head = try print(&buf, "{s} {d}{s} section{s}, ", .{ if (exhibit) @as(Text, "Fence:") else "This fence line:", v.sections, if (v.partial) @as(Text, "+") else "", if (v.sections == 1) @as(Text, "") else "s" });
    var n = head.len;
    n += if (!exhibit) (try print(buf[n..], "{d} high-security", .{v.high})).len else if (v.ordinary() == 0) (try print(buf[n..], "all high-security", .{})).len else (try print(buf[n..], "{d} high-security, {d} ordinary", .{ v.high, v.ordinary() })).len;
    if (v.damaged != 0) n += (try print(buf[n..], ", {d} damaged", .{v.damaged})).len;
    if (v.destroyed != 0) n += (try print(buf[n..], ", {d} destroyed", .{v.destroyed})).len;
    buf[n] = '.';
    try note(b, buf[0 .. n + 1], if (v.destroyed > 0) rust else if (v.damaged > 0) ochre else dim);
}

fn options(b: *Body, s: *const Sim, pic: *const fences.Snapshot, v: fences.Survey, region: i32) !void {
    if (v.ordinary() == 0) return;
    if (v.partial) return note(b, "Only the first 20,000 sections are shown. Upgrade a shorter run.", ochre);
    var buf: [192]u8 = undefined;
    const data = s.catalog.?.data();
    if (s.research) |*r| {
        if (r.required(data, "high_fence")) |project| {
            if (live(b)) return link(b, try print(&buf, "High-security fence needs the {s} project.", .{data.tech[project].name}), dim, .engineering, "Open Engineering.");
            try note(b, try print(&buf, "High-security fence requires the {s} project.", .{data.tech[project].name}), dim);
            return button(b, "Open Engineering", .engineering, true);
        }
    }
    const price = v.price(s);
    const quote: fences.Quote = .{ .edge = pic.edge.?, .region = region, .stamp = pic.stamp, .cost = price };
    var dollars: [28]u8 = undefined;
    const amount = hud.dollars(&dollars, @intCast(price));
    if (live(b)) {
        const afford = s.economy.?.cash >= price;
        const label = if (region == fences.one_section)
            try print(&buf, "Upgrade this section  {s}", .{amount})
        else
            try print(&buf, "{s}: {d} section{s}, {s}", .{ if (region == fences.whole_line) @as(Text, "Upgrade this fence line") else "Upgrade to high-security", v.ordinary(), if (v.ordinary() == 1) @as(Text, "") else "s", amount });
        try button(b, label, .{ .fence_control = .{ .upgrade = quote } }, afford);
        if (afford and b.visible(b.y - 35, 30)) {
            const c = b.c.?;
            const hit = c.ui.hits[c.ui.used - 1].rect;
            if (hit.contains(c.ui.mouse[0], c.ui.mouse[1])) dev.hint(c, try print(&buf, "High-security fencing costs ${d} per ordinary section. Sections already upgraded cost nothing.", .{price / v.ordinary()}));
        }
        return;
    }
    const title = if (region == fences.one_section)
        try print(&buf, "Upgrade this section    {s}", .{amount})
    else
        try print(&buf, "Upgrade {d} section{s}    {s}", .{ v.ordinary(), if (v.ordinary() == 1) @as(Text, "") else "s", amount });
    const afford = s.economy.?.cash >= price;
    if (region != fences.one_section) try note(b, try print(buf[96..], "High-security upgrade    ${d} per ordinary section", .{price / v.ordinary()}), ink);
    try button(b, title, .{ .fence_control = .{ .upgrade = quote } }, afford);
    if (!afford) try note(b, "There isn't enough cash for this upgrade.", rust);
}

const Herd = struct {
    count: usize = 0,
    label: exhibits.Name = .{},
    strong: bool = false,
    scorecard: ?exhibits.Card = null,

    fn census(s: *const Sim, r: i32) Herd {
        var out: Herd = .{};
        const data = s.catalog.?.data();
        const herd = if (s.population) |*p| &p.herd else return out;
        for (0..herd.slots) |i| {
            if (herd.kernel.d_live[i] == 0) continue;
            const d = herd.kernel.dinoRow(i);
            if (d.has(park.spatial.DEAD | park.spatial.CARRIED | park.spatial.GONE) or exhibits.regionOf(herd, i) != r) continue;
            out.count += 1;
            const k = @import("../../game/visitors/visitor_arrivals.zig").speciesIndex(data, herd.plans[i].growth) orelse continue;
            out.strong = out.strong or data.species[k].security > 0;
            out.label.include(k);
        }
        return out;
    }

    fn name(self: Herd, s: *const Sim, buf: []u8) Text {
        return if (self.count == 0) "Empty exhibit" else self.label.text(s, buf);
    }
};

fn meter(b: *Body, label: Text, value: f64, tip: Text) !void {
    defer b.y += 26;
    if (!b.visible(b.y, 26)) return;
    const c = b.c.?;
    const fraction: f32 = @floatCast(std.math.clamp(value, 0, 1));
    var cols: [2]clay.Rect = undefined;
    clay.row(.{ .x = b.x, .y = b.y, .w = b.w, .h = 26 }, 4, &.{ @min(96, b.w * 0.35), 0 }, &cols);
    try dev.line(c, cols[0].x, kit.capTop(b.y, 15), cols[0].w, label, kit.body, ink);
    try kit.miniBar(c, cols[1].x, b.y + 5, cols[1].w, 12, fraction, kit.needColor(fraction));
    if (c.area(b.x, b.y, b.w, 26, .block)) dev.hint(c, tip);
}

fn score(b: *Body, label: Text, value: f64) !void {
    var buf: [64]u8 = undefined;
    if (live(b)) return meter(b, label, value, try print(&buf, "{s}   {d:.0}%", .{ label, 100 * value }));
    try chart.bar(b, label, 95, value, try print(&buf, "{d:.0}%", .{100 * value}), chart.color(value));
}

fn card(b: *Body, c: *const exhibits.Card) !void {
    var buf: [140]u8 = undefined;
    if (!c.on_display) {
        if (live(b)) {
            try note(b, "A holding pen: out of the guests' sight", dim);
            try link(b, "Guests have no view from their paths or rides. The animals draw no guests while out of sight but still need food, water and company.", dim, .{ .map_control = .{ .choose = .viewing } }, "Check the viewing map.");
            return score(b, "Welfare", c.welfare);
        }
        try note(b, c.cause(), dim);
        try note(b, "A path along another side of the pen can keep the animals in view as they move.", ochre);
        try score(b, "Welfare", c.welfare);
        return button(b, "Check the viewing map", .{ .map_control = .{ .choose = .viewing } }, true);
    }
    const delta: i32 = @intFromFloat(@round((c.draw() - 1) * 100));
    const sign: Text = if (delta > 0) "+" else "";
    const status_text = if (live(b)) txt: {
        if (delta == 0) break :txt try print(&buf, "As an exhibit: {d:.1} / 10", .{c.mark});
        break :txt try print(&buf, "As an exhibit: {d:.1} / 10 (draws {s}{d}% guests)", .{ c.mark, sign, delta });
    } else if (delta == 0) try print(&buf, "Exhibit rating   {d:.1} / 10", .{c.mark}) else try print(&buf, "{d:.1} / 10   •   {s}{d}% guest draw", .{ c.mark, sign, delta });
    try note(b, status_text, if (c.mark >= 8.8) teal else if (c.mark < 6) ochre else ink);
    try score(b, "Welfare", c.welfare);
    try score(b, "Visibility", c.visibility);
    try score(b, "Show", c.showing);
    try score(b, "Access", c.access);
    if (!c.watched) try note(b, "Visibility is estimated from the paths until guests look in.", dim);
    const weak = switch (c.weakest()) {
        .welfare => c.welfare,
        .visibility => c.visibility,
        .showing => c.showing,
        .access => c.access,
    };
    if (live(b)) {
        if (weak < 0.75) {
            const field: Text = switch (c.weakest()) {
                .welfare => "Welfare",
                .visibility => "Visibility",
                .showing => "Show",
                .access => "Access",
            };
            const msg = try print(&buf, "{s}: {s}", .{ field, c.cause() });
            if (c.visibility < 0.75 or c.access < 0.75) try link(b, msg, dim, .{ .map_control = .{ .choose = .viewing } }, "Check the viewing map.") else try note(b, msg, dim);
        }
        return;
    }
    if (weak < 0.75) try note(b, c.cause(), ochre);
    if (c.visibility < 0.75 or c.access < 0.75) try button(b, "Check the viewing map", .{ .map_control = .{ .choose = .viewing } }, true);
}

fn report(b: *Body, s: *const Sim, pic: *const fences.Snapshot, area: fences.Exhibit, residents: Herd) !void {
    var buf: [280]u8 = undefined;
    if (live(b)) {
        var names: [220]u8 = undefined;
        const name = residents.name(s, &names);
        const start = b.y;
        const em16 = hud.Canvas.em(16);
        var rest: Text = try print(&buf, "{s}, {d} tiles", .{ name, area.tiles });
        while (rest.len > 0) {
            const part = dev.wrap(b.c.?, &rest, b.w, em16);
            if (b.visible(b.y, 26)) try dev.line(b.c.?, b.x, kit.capTop(b.y, 16), b.w, part, em16, ink);
            b.y += 27;
        }
        if (b.visible(start, b.y - start)) {
            const c = b.c.?;
            if (c.area(b.x, start, b.w, b.y - start, .block)) dev.hint(c, try print(&buf, "{d} animal{s} in the exhibit.", .{ residents.count, if (residents.count == 1) @as(Text, "") else "s" }));
        }
        b.x += 6;
        b.w -= 6;
        try summary(b, area.survey, true);
        b.x -= 6;
        b.w += 6;
    } else {
        const name = residents.name(s, &buf);
        if (@import("../font.zig").measure(name, 10, .sans) <= b.w - 15) try chart.heading(b, name) else {
            b.y += 5;
            try note(b, name, teal);
        }
        try note(b, try print(&buf, "{d} animal{s}    •    {d} tiles", .{ residents.count, if (residents.count == 1) @as(Text, "") else "s", area.tiles }), ink);
        try total(b, area.survey);
    }
    if (residents.scorecard) |*value| try card(b, value);
    if (residents.strong and area.survey.ordinary() != 0) try note(b, "Animals in this exhibit can break ordinary fence. Upgrade it to high-security.", rust);
    try options(b, s, pic, area.survey, area.id);
}

fn content(b: *Body, s: *const Sim, pic: *const fences.Snapshot, part: fences.Section, animals: [2]Herd) !void {
    try status(b, s, pic.edge.?, part);
    const first = pic.exhibits[0];
    if (part.hp > 0) {
        if (live(b)) {
            if (pic.exhibits[1] != null) try note(b, "Divides two exhibits: it is part of both fences.", teal) else if (first != null) try note(b, "Part of an exhibit's fence.", teal) else if (part.regions[0] < 0 or part.regions[1] < 0) try note(b, "Stands in water or against a building, where no animal can walk: it does not close off an exhibit by itself.", dim) else if (part.regions[0] == part.regions[1]) try note(b, "Incomplete: the ground is open on both sides, so animals can walk around it. Close the gap to make an exhibit.", ochre) else try note(b, "Separates two open areas: it does not close off an exhibit.", dim);
        } else if (pic.exhibits[1] != null) try note(b, "This divider belongs to both exhibits. Shared upgrades are paid for once.", teal) else if (first != null) try note(b, "Part of an exhibit's fence.", teal) else if (part.regions[0] < 0 or part.regions[1] < 0) try note(b, "Water or a building blocks one side. This section alone cannot enclose an exhibit.", dim) else if (part.regions[0] == part.regions[1]) try note(b, "Incomplete. Animals can walk around this fence. Close the gap to make an exhibit.", ochre) else try note(b, "Separates two open areas.", dim);
    }
    for (pic.exhibits, animals) |maybe, residents| if (maybe) |area| try report(b, s, pic, area, residents);
    if (live(b)) try summary(b, pic.run, false) else {
        try chart.heading(b, "Connected fence line");
        try total(b, pic.run);
    }
    if (first == null) try options(b, s, pic, pic.run, fences.whole_line);
    if (!part.high and pic.run.ordinary() > 1 and (s.research == null or s.research.?.required(s.catalog.?.data(), "high_fence") == null)) {
        try options(b, s, pic, .{ .sections = 1 }, fences.one_section);
    }
}

pub fn draw(c: hud.Canvas, s: *Sim) !void {
    const id = c.ui.inspected_fence orelse {
        c.ui.panel = .none;
        return;
    };
    const part = fences.section(s, id) orelse {
        c.ui.inspected_fence = null;
        c.ui.panel = .none;
        return;
    };
    const pic = &c.ui.park_control.fence;
    try pic.refresh(s, id);
    var preview = exhibits.Preview.read(s);
    defer preview.deinit();
    var animals: [2]Herd = @splat(.{});
    for (pic.exhibits, 0..) |maybe, i| if (maybe) |area| {
        animals[i] = Herd.census(s, area.id);
        if (preview.table().card(area.id)) |v| animals[i].scorecard = v.*;
    };
    if (c.window == null) {
        const width = @min(336, @max(180, c.width - 20 - c.inset));
        const x = c.width - width - 10 - c.inset;
        const overlay = @import("../hud/overlay.zig");
        const map = overlay.bounds(c, false);
        var max_scroll: f32 = @max(110, c.height - 200);
        if (c.ui.settings.minimap) max_scroll = @min(max_scroll, @max(110, map.top - 64 - 58));
        const maxHeight = 50 + max_scroll;
        var measure = Body{ .c = c, .w = width - 16 };
        try content(&measure, s, pic, part, animals);
        if (measure.y + 50 > maxHeight) {
            measure.w -= 16;
            measure.y = 0;
            try content(&measure, s, pic, part, animals);
        }
        const h = @min(maxHeight, measure.y + 50);
        try inspector.inspectorFrame(c, x, width, h, if (part.high) "High-security fence" else "Fence");
        var body = try Body.scroll(c, x + 8, 106, width - 16, h - 50, measure.y);
        return content(&body, s, pic, part, animals);
    }
    const width = @min(360, c.width - 32);
    const x = c.width - width - 10;
    var measure = Body{ .w = width - 32 };
    try content(&measure, s, pic, part, animals);
    const h = @min(@import("../hud/overlay.zig").inspectorHeight(c), measure.y + 54);
    try @import("guests.zig").frame(c, x, 64, width, h, if (part.high) "High-security fence" else "Fence");
    var body = try Body.scroll(c, x + 8, 108, width - 16, h - 52, measure.y);
    try content(&body, s, pic, part, animals);
}
