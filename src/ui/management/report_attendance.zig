//! The figures behind the Guests button and the attendance section of
//! Park & Tickets. Both use the same forecast as the next admission.
const std = @import("std");
const clay = @import("../clay.zig");
const park = @import("park");
const rules = @import("content").rules;
const pricing = @import("../../game/visitors/visitor_arrivals.zig");
const people = @import("../../game/visitors/visitor_people.zig");
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const hud = @import("../hud/hud.zig");
const Canvas = hud.Canvas;
const Body = @import("counsel.zig").Body;
const Text = []const u8;
const print = std.fmt.bufPrint;
const teal = 0x1e4a48;
const ink = 0x2b231d;
const dim = 0x63584a;
const ochre = 0x915418;
const paper = 0xfff8de;

pub const Forecast = struct {
    rows: pricing.Highlights = .{},
    demand: pricing.Demand = .{},
    day: u32 = 0,
    staying: u32 = 0,
    arrivals: f64 = 0,

    pub fn read(s: *const Sim) Forecast {
        var out: Forecast = .{};
        out.demand = people.forecast(s, &out.rows);
        out.arrivals = out.demand.rate * s.catalog.?.data().settings.day_length;
        for (s.visits.parties.items) |*p| {
            if (p.lodging != 0) out.staying += p.size else out.day += p.size;
        }
        return out;
    }
};

fn note(b: *Body, text: Text, color: u32) !void {
    try b.paragraph(0, b.w, text, 10, 21, color);
    b.y += 3;
}

fn reason(s: *const Sim, row: pricing.Contribution, why: []u8) !Text {
    const herd = &s.population.?.herd;
    const d = herd.kernel.dinoRow(row.slot);
    const wild = &herd.plans[row.slot].wild;
    const species = &s.catalog.?.data().species[row.species];
    return if (row.share == 0)
        @as(Text, if (wild.loose) "Loose" else if (d.has(park.spatial.CARRIED)) "In transit" else "Out of sight")
    else if (row.share < 0.995)
        try print(why, "{d:.0}% after group of {d}", .{ 100 * row.share, species.social[1] })
    else if (park.guests.int(d.dflags) & park.animals.DF.DF_SICK != 0)
        "Sick"
    else if (d.state == park.animals.DS.DS_SLEEP)
        "Asleep"
    else if (d.age < 2 and d.growth < 1)
        "Newly hatched"
    else if (d.growth < 1)
        "Juvenile"
    else if (row.mark) |mark|
        try print(why, "Exhibit {d:.1} / 10", .{mark})
    else
        "On show";
}

fn animal(b: *Body, s: *const Sim, row: pricing.Contribution) !void {
    const pop = &s.population.?;
    const herd = &pop.herd;
    const d = herd.kernel.dinoRow(row.slot);
    const wild = &herd.plans[row.slot].wild;
    const species = &s.catalog.?.data().species[row.species];
    const number: u32 = @intFromFloat(d.number);
    const y = b.y;
    defer b.y += 35;
    if (!b.visible(y, 31)) return;
    const c = b.c.?;
    var label: [240]u8 = undefined;
    const name = if (wild.name_len > 0) wild.label() else try print(&label, "{s} #{d}", .{ species.name, number });
    var why: [160]u8 = undefined;
    var value: [28]u8 = undefined;
    const detail = try reason(s, row, &why);
    var cells: [3]clay.Rect = undefined;
    clay.row(.{ .x = b.x, .y = y, .w = b.w, .h = 30 }, 6, &.{ @min(b.w * 0.47, 232), 58, 0 }, &cells);
    if (pop.registry.handle(.dinosaur, row.slot)) |h| {
        try c.control(cells[0], name, .{ .animal_action = .{ .follow = h } }, false);
    } else try c.centered(cells[0].x, y + 9, cells[0].w, name, 10, ink);
    try c.centered(cells[1].x, y + 9, cells[1].w, try print(&value, "+{d:.1}", .{row.points}), 11, if (row.points > 0) teal else dim);
    try c.centered(cells[2].x, y + 9, cells[2].w, detail, 10, if (row.points > 0) dim else ochre);
}

pub fn show(b: *Body, s: *const Sim, forecast: *const Forecast) !void {
    const ledger = &s.economy.?;
    const prices = &ledger.prices;
    const count = s.visits.count();
    const data = s.catalog.?.data();
    const r = &forecast.rows;
    const d = forecast.demand;
    var buf: [320]u8 = undefined;
    try note(b, "Attendance", teal);
    try note(b, try print(&buf, "Here now {d}    •    Peak today {d}    •    All admissions {d}", .{ count, @max(count, ledger.peak), s.visits.stats.admissions }), ink);
    try note(b, try print(&buf, "{d} on day tickets and {d} at a resort. The park draws about {d} day guests at once.", .{ forecast.day, forecast.staying, d.cap }), dim);
    if (r.entrances == 0) {
        try note(b, if (s.buildings.count(data, .entrance, s.time.tick) == 0) "No guests can arrive until an entrance is ready." else "The park is closed. Nobody is arriving.", ochre);
    } else {
        try note(b, try print(&buf, "About {d:.0} arrivals per day at ${d} per adult, ${d} per child and ${d} per senior.", .{ forecast.arrivals, prices.fee, prices.ticket(.child), prices.ticket(.senior) }), ink);
    }
    b.y += 6;
    try note(b, try print(&buf, "Attraction {d:.1}   =   dinosaur wow {d:.1}   ×   variety {d:.2} ({d} species)", .{ d.attraction, r.base, r.variety, d.species }), teal);
    if (r.total == 0) {
        try note(b, "Guests come to see dinosaurs. Hatch a dinosaur and give the guests a view of it.", dim);
    } else {
        try note(b, "Choose a dinosaur to follow it.", dim);
        for (r.items()) |entry| try animal(b, s, entry);
        if (r.total > r.items().len) try note(b, try print(&buf, "And {d} more animals.", .{r.total - r.items().len}), dim);
    }
    if (r.entrances > 0) {
        try note(b, try print(&buf, "Each entrance draws {d:.1} day guests plus {d:.1} per point of attraction. Resort guests come on top.", .{ rules.base_cap, rules.cap_per_wow }), dim);
        if (d.ease < 0.995) try note(b, try print(&buf, "Above {d:.0} day guests per entrance the draw slows. This park attracts {d:.0} of the {d:.0} guests the full sum would give.", .{ rules.ease_from, d.plain * d.ease, d.plain }), dim);
        if (r.entrances == 1 and s.buildings.count(data, .entrance, @import("../../game/buildings/building_records.zig").never) == 1) {
            var cost: [28]u8 = undefined;
            var upkeep: [28]u8 = undefined;
            const rate = &data.settings;
            try note(b, try print(&buf, "A second entrance doubles the arrival stream. It costs {s} to build and {s} per day.", .{ hud.dollars(&cost, rate.second_entrance_cost), hud.dollars(&upkeep, rate.second_entrance_upkeep) }), dim);
            if (b.visible(b.y, 30)) {
                const idx = try @import("../../game/buildings/building_records.zig").typeIndex(data, "entrance");
                if (std.math.cast(u8, idx)) |id| try b.c.?.button(b.x, b.y, 195, 30, "Entrance in Operations", .{ .dev = .{ .show = id } }, false);
            }
            b.y += 36;
        }
    }
    try note(b, "What affects arrivals", teal);
    try note(b, try print(&buf, "Reviews ×{d:.2}{s}    •    Ticket ×{d:.2}    •    Weather ×{d:.2}", .{ d.review_factor, if (s.visits.rating() == null) @as(Text, " (no rating yet)") else "", d.price_factor, d.storm_factor }), ink);
    try note(b, try print(&buf, "Marketing multiplies both the number of guests drawn and the arrival rate by {d:.2}. Good reviews and a fair ticket also raise the guest limit.", .{d.market_factor}), dim);
    if (b.visible(b.y, 30)) {
        const width = (b.w - 18) / 4;
        const c = b.c.?;
        for ([_]Text{ "Guest list", "Feedback", "Finances", "Marketing" }, [_]hud.Action{ .{ .key = 'g' }, .feedback, .{ .key = 'f' }, .marketing }, 0..) |label, act, i| {
            try c.button(b.x + (width + 6) * @as(f32, @floatFromInt(i)), b.y, width, 30, label, act, false);
        }
    }
    b.y += 34;
}

pub fn tip(c: Canvas, s: *const Sim) !void {
    const forecast = Forecast.read(s);
    const d = forecast.demand;
    const w = @min(440, c.width - 20);
    const x = @min(@as(f32, 198), c.width - w - 10);
    const y: f32 = 64;
    const full = forecast.rows.items();
    const room: usize = @intFromFloat(@max(0, c.height - y - 262) / 18);
    const n = @min(full.len, room);
    const prices = &s.economy.?.prices;
    var buf: [200]u8 = undefined;
    const height: f32 = if (!s.buildings.open) 90 else 167 + 18 * @as(f32, @floatFromInt(n));
    try c.box(x, y, w, height, 7, teal);
    const left = x + 12;
    const inner = w - 24;
    try c.line(left, y + 12, inner, try print(&buf, "{d} on day tickets    •    {d} staying at a resort", .{ forecast.day, forecast.staying }), 11, paper);
    if (!s.buildings.open) {
        try c.line(left, y + 35, inner, if (s.buildings.count(s.catalog.?.data(), .entrance, s.time.tick) == 0) "Build an entrance before opening." else "Closed to new arrivals.", 10, paper);
        try c.line(left, y + 62, inner, "Click for tickets and the full forecast.", 10, paper);
        return;
    }
    try c.line(left, y + 35, inner, try print(&buf, "About {d} day guests at once and {d:.0} arrivals per day.", .{ d.cap, forecast.arrivals }), 10, paper);
    try c.line(left, y + 55, inner, try print(&buf, "Tickets   Adult ${d}     Child ${d}     Senior ${d}", .{ prices.fee, prices.ticket(.child), prices.ticket(.senior) }), 10, paper);
    try c.line(left, y + 75, inner, try print(&buf, "Ticket ×{d:.2}    •    Reviews ×{d:.2}{s}", .{ d.price_factor, d.review_factor, if (s.visits.rating() == null) @as(Text, " (no rating yet)") else "" }), 10, paper);
    try c.line(left, y + 95, inner, try print(&buf, "Weather ×{d:.2}    •    Marketing ×{d:.2}    •    {d} open {s}", .{ d.storm_factor, d.market_factor, forecast.rows.entrances, if (forecast.rows.entrances == 1) @as(Text, "entrance") else "entrances" }), 10, paper);
    try c.line(left, y + 115, inner, try print(&buf, "Attraction {d:.1}    •    Wow {d:.1} × variety {d:.2}    •    {d} species", .{ d.attraction, forecast.rows.base, forecast.rows.variety, d.species }), 10, paper);
    for (full[0..n], 0..) |entry, i| {
        const herd = &s.population.?.herd;
        const wild = &herd.plans[entry.slot].wild;
        const species = &s.catalog.?.data().species[entry.species];
        const name = if (wild.name_len > 0) wild.label() else species.name;
        const line = y + 138 + 18 * @as(f32, @floatFromInt(i));
        var why: [128]u8 = undefined;
        const right = left + inner * 0.45;
        try c.line(left, line, right - left - 6, name, 10, paper);
        try c.line(right, line, inner * 0.55, try print(&buf, "+{d:.1}    {s}", .{ entry.points, try reason(s, entry, &why) }), 9.5, paper);
    }
    try c.line(left, y + height - 22, inner, if (forecast.rows.total > n) try print(&buf, "{d} more animals. Click for tickets and the full forecast.", .{forecast.rows.total - n}) else "Click for tickets and the full forecast.", 10, paper);
}
