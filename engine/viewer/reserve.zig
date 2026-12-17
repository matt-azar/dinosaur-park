//! Reserve window and the familiar two-tab animal census. The map tools
//! receive an ordinary release request only after the player picks a site.
const std = @import("std");
const park = @import("park");
const hud = @import("hud.zig");
const dev = @import("development.zig");
const wildlife = @import("../wildlife.zig");
const Simulation = @import("../simulation.zig").Simulation;
const Text = []const u8;
pub const Creature = union(enum) {
    dinosaur: u8,
    goat,
    pig,

    pub fn name(self: Creature, s: *const Simulation) Text {
        return switch (self) {
            .dinosaur => |index| s.catalog.?.data().species[index].name,
            .goat => "Goat",
            .pig => "Pig",
        };
    }
    pub fn release(self: Creature, s: *const Simulation, x: u16, z: u16) wildlife.Action {
        return switch (self) {
            .dinosaur => |index| .{ .release = .{ .species = s.catalog.?.data().species[index].id, .x = x, .z = z } },
            .goat, .pig => .{ .livestock = .{ .kind = if (self == .goat) .goat else .pig, .x = x, .z = z } },
        };
    }
    fn indexOf(self: Creature) usize {
        return switch (self) {
            .dinosaur => |i| i,
            .goat => 256,
            .pig => 257,
        };
    }
    fn sameStock(self: Creature, a: *const park.animals.Stock) bool {
        return !a.has(park.animals.SF.SF_DEAD | park.animals.SF.SF_GONE) and a.kind == @as(f64, if (self == .goat) park.spatial.GOAT else park.spatial.PIG);
    }
};

pub const Tab = enum { animals, ecosystem };
pub const Ui = struct {
    tab: Tab = .animals,
    shown: [262]bool = [_]bool{ true, true } ++ @as([260]bool, @splat(false)),
    cursor: [258]u32 = @splat(0),
    offset: usize = 0,
};
pub const Action = union(enum) {
    tab: Tab,
    toggle: u16,
    next: Creature,
    follow: u32,
    place: Creature,
    stock,
    back,
    more,
};
pub const Effect = union(enum) { none, follow: usize, stock: u32, place: Creature, command: wildlife.Action };

pub fn click(ui: *Ui, s: *const Simulation, action: Action) !Effect {
    if (!s.isReserve() or s.catalog == null or s.population == null) return error.ReserveRequired;
    const b = &s.population.?.herd;
    switch (action) {
        .tab => |tab| {
            ui.tab = tab;
            ui.offset = 0;
        },
        .toggle => |idx| {
            if (idx >= ui.shown.len) return error.UnknownSpecies;
            ui.shown[idx] = !ui.shown[idx];
        },
        .back => ui.offset -|= 1,
        .more => ui.offset +|= 1,
        .stock => return .{ .command = .{ .stock_island = 0 } },
        .place => |creature| {
            if (creature == .dinosaur and creature.dinosaur >= s.catalog.?.data().species.len) return error.UnknownSpecies;
            return .{ .place = creature };
        },
        .follow => |number| {
            for (b.kernel.d_live, 0..) |live, i| {
                if (live == 0) continue;
                const d = b.kernel.dinoRow(i);
                if (!d.has(park.spatial.DEAD | park.spatial.GONE) and d.number == @as(f64, @floatFromInt(number))) return .{ .follow = i };
            }
            return error.AnimalUnavailable;
        },
        .next => |kind| {
            const cursor = &ui.cursor[kind.indexOf()];
            const list = if (kind == .dinosaur) b.kernel.d_live else b.kernel.s_live;
            var selected: ?usize = null;
            var lowest: u32 = std.math.maxInt(u32);
            for (list, 0..) |live, i| {
                if (live == 0) continue;
                const n: u32 = if (kind == .dinosaur) blk: {
                    const d = b.kernel.dinoRow(i);
                    if (d.has(park.spatial.DEAD | park.spatial.GONE) or b.plans[i].wild.species != kind.dinosaur) continue;
                    break :blk @intFromFloat(d.number);
                } else blk: {
                    const a = b.kernel.stockRow(i);
                    if (!kind.sameStock(a)) continue;
                    break :blk @intFromFloat(a.number);
                };
                const rank = n -% (cursor.* +% 1);
                if (selected == null or rank < lowest) {
                    selected = i;
                    lowest = rank;
                }
            }
            const index = selected orelse return error.AnimalUnavailable;
            if (kind == .dinosaur) {
                cursor.* = @intFromFloat(b.kernel.dinoRow(index).number);
                return .{ .follow = index };
            }
            cursor.* = @intFromFloat(b.kernel.stockRow(index).number);
            return .{ .stock = cursor.* };
        },
    }
    return .none;
}

const reserve = @import("../reserve.zig");
const font = @import("font.zig");
const Canvas = hud.Canvas;
const f = dev.f;
const print = std.fmt.bufPrint;
const dim = 0x574f42;
const green = 0x275f46;
const animals_width = 576;
const chart_width = 736;
const last_pair = reserve.kinds + 2;

fn fit(c: Canvas, x: f32, y: f32, width: f32, text: Text, size: f32, color: u32) !void {
    const pixels = font.measure(text, size, .sans);
    const adjusted = @min(size, width * size / @max(pixels, 1));
    try c.text(x, y + (size - adjusted) * 0.5, text, adjusted, color);
}
fn right(c: Canvas, x: f32, y: f32, text: Text, color: u32) !void {
    try c.text(x - font.measure(text, 10.5, .sans), y, text, 10.5, color);
}
fn link(c: Canvas, x: f32, y: f32, width: f32, text: Text, action: ?Action) !void {
    const hot = if (action) |act| c.area(x, y, width, 30, .{ .reserve = act }) else false;
    if (hot) try c.box(x, y, width, 30, 5, dev.teal);
    const color: u32 = if (hot) dev.paper else if (action != null) dev.teal else dim;
    try fit(c, x + 8, y + 7, width - 13, text, 10.5, color);
}

pub fn draw(c: hud.Canvas, s: *const Simulation) !void {
    if (!s.isReserve() or s.population == null or s.catalog == null) return;
    const animal = c.ui.reserve.tab == .animals;
    const width = @min(@as(f32, if (animal) animals_width else chart_width), @max(396, c.width - c.inset - 26));
    const height = @min(@as(f32, if (animal) 490 else 578), @max(302, c.height - 125));
    try dev.frame(c, "Nature Reserve", width, height);
    try c.button(26, 106, 69, 30, "Animals", .{ .reserve = .{ .tab = .animals } }, animal);
    try c.button(99, 106, 85, 30, "Ecosystem", .{ .reserve = .{ .tab = .ecosystem } }, !animal);
    if (animal) try animals(c, s, width, height) else try chart(c, s, width, height);
}

fn animals(c: Canvas, s: *const Simulation, w: f32, h: f32) !void {
    const data = s.catalog.?.data();
    const b = &s.population.?.herd;
    const ledger = &b.ecology.records;
    const today = &ledger.today;
    const summary = reserve.census(s);
    const room = summary.room();
    const end = w - 12;
    var buf: [300]u8 = undefined;
    if (room > 0) try c.button(end - 120, 106, 120, 30, "Stock the island", .{ .reserve = .stock }, false) else try right(c, end, 114, "Island full", dev.red);
    try fit(c, 26, 144, end - 26, try print(&buf, "{d} herbivores, {d} carnivores, {d} goats and pigs", .{ summary.herbivores, summary.carnivores, summary.livestock }), 10.5, dev.teal);
    try fit(c, 26, 170, end - 26, try print(&buf, "Today  {d} born, {d} died.  {d} eggs in {d} nests.", .{ today.born, today.died(), summary.eggs, b.ecology.nests.items.len }), 10.5, dim);
    var y: f32 = 196;
    {
        const season = reserve.season(s);
        try fit(c, 26, y, end - 26, try print(&buf, "{s} season, day {d} of 12. Grass and leaves regrow at {d:.0}% of the usual rate.", .{ season.season(), season.day, @round(season.rate * 100) }), 10.5, if (season.wet) green else dev.red);
        y += 26;
    }
    if (!summary.fresh) {
        try fit(c, 26, y, end - 26, "No fresh water. Dig a pond so the animals can drink.", 10.5, dev.red);
        y += 24;
    }
    if (room == 0) {
        try fit(c, 26, y, end - 26, "At capacity. Births and releases resume when the population falls.", 10.5, dev.red);
        y += 24;
    }
    const columns = [_]f32{ w * 0.385, w * 0.515, w * 0.61, w * 0.715 };
    const heading_y = y;

    y += 24;
    const notes = reserve.notables(s);
    const web = ledger.week();
    var honors: usize = 0;
    var predators: usize = 0;
    var causes: usize = 0;
    for (notes) |note| honors += @intFromBool(note != null);
    for (data.species, 0..) |_, i| predators += @intFromBool(web.kills[i] > 0);
    for (today.causes) |n| causes += @intFromBool(n > 0);
    const entries = data.species.len + 2;
    const total = entries + (if (causes > 0) 1 + causes else 0) + (if (predators > 0) 2 + predators else 0) + (if (honors > 0) 1 + honors else 0);
    const visible: usize = @intFromFloat(@max(1, @floor((h + 59 - y) / 34)));
    c.ui.max_scroll = total -| visible;
    c.ui.scroll = @min(c.ui.scroll, c.ui.max_scroll.?);
    const start = c.ui.scroll;
    const stop = @min(total, start + visible);
    if (start < entries) {
        try c.text(26, heading_y, "Species", 10.5, dim);
        for (columns, [_]Text{ "Males", "Females", "Eggs", "Herds" }) |x, heading| try right(c, x, heading_y, heading, dim);
    } else try c.text(26, heading_y, if (start < entries + causes + @intFromBool(causes > 0)) "Deaths today" else if (start <= entries + causes + @intFromBool(causes > 0) + predators + 1) "Food web over the past week" else "Notable animals", 10.5, dim);
    for (start..stop) |row| {
        const yy = y + f(row - start) * 34;
        if (row < entries) {
            const i = reserve.index(data.species.len, row);
            const creature: Creature = if (i == reserve.pig) .pig else if (i == reserve.goat) .goat else .{ .dinosaur = @intCast(i) };
            const counts = summary.animals[i];
            try link(c, 26, yy, columns[0] - 66, reserve.name(s, i), if (counts.living() > 0) .{ .next = creature } else null);
            const numbers = [_]u16{ counts.males, counts.females, counts.eggs, counts.herds };
            for (columns, numbers, 0..) |x, n, col| {
                const dash = (counts.living() + counts.eggs == 0) or (col == 2 and i >= reserve.goat);
                try right(c, x, yy + 7, if (dash) "-" else try print(&buf, "{d}", .{n}), if (dash) dim else dev.ink);
            }
            if (room > 0) try c.button(end - 83, yy + 1, 82, 27, "Release", .{ .reserve = .{ .place = creature } }, false);
        } else {
            var line = row - entries;
            if (causes > 0) {
                if (line == 0) {
                    try c.text(26, yy + 7, "Deaths today", 10.5, dev.teal);
                    continue;
                }
                if (line <= causes) {
                    for (std.enums.values(reserve.Cause), today.causes) |cause, n| {
                        if (n == 0) continue;
                        line -= 1;
                        if (line != 0) continue;
                        const text: Text = switch (cause) {
                            .old_age => "Old age",
                            .thirst => "Dehydration",
                            .starved => "Starvation",
                            .killed => "Killed",
                            .other => "Other causes",
                        };
                        try c.text(34, yy + 7, text, 10.5, dev.ink);
                        try right(c, columns[1], yy + 7, try print(&buf, "{d}", .{n}), dev.ink);
                        break;
                    }
                    continue;
                }
                line -= 1 + causes;
            }
            if (predators > 0) {
                if (line == 0) {
                    try c.text(26, yy + 7, "Food web over the past week", 10.5, dev.teal);
                    continue;
                }
                if (line <= predators) {
                    for (data.species, 0..) |def, i| {
                        if (web.kills[i] == 0) continue;
                        line -= 1;
                        if (line != 0) continue;
                        try fit(c, 34, yy + 7, columns[0] - 42, def.name, 10.5, dev.ink);
                        try c.text(columns[0], yy + 7, try print(&buf, "{d} {s}", .{ web.kills[i], if (web.kills[i] == 1) @as(Text, "kill") else "kills" }), 10.5, dim);
                        break;
                    }
                    continue;
                }
                if (line == predators + 1) {
                    var list: [768]u8 = undefined;
                    var writer = std.Io.Writer.fixed(&list);
                    writer.writeAll("Taken") catch unreachable;
                    for (0..entries) |n| {
                        const i = reserve.index(data.species.len, n);
                        if (web.lost[i] != 0) writer.print("   {d} {s}", .{ web.lost[i], reserve.name(s, i) }) catch break;
                    }
                    try fit(c, 26, yy + 7, end - 26, writer.buffered(), 10.5, dim);
                    continue;
                }
                line -= 2 + predators;
            }
            if (line == 0) {
                try c.text(26, yy + 7, "Notable animals", 10.5, dev.teal);
                continue;
            }
            for (notes) |note| if (note) |who| {
                line -= 1;
                if (line != 0) continue;
                const title: Text = switch (who.honor) {
                    .oldest => "Oldest",
                    .heaviest => "Heaviest",
                    .hunter => "Deadliest carnivore",
                    .family => "Largest family",
                };
                const a = &b.plans[who.slot].wild;
                var label: [300]u8 = undefined;
                const text = if (a.label().len > 0) a.label() else try print(&label, "{s} #{d}", .{ reserve.name(s, a.species), who.number });
                try fit(c, 26, yy + 7, columns[0] - 30, title, 10.5, dim);
                try link(c, columns[0], yy, columns[3] - columns[0], text, .{ .follow = who.number });
                const unit: Text = switch (who.honor) {
                    .oldest => "days old",
                    .heaviest => "kg",
                    .hunter => "kills",
                    .family => "descendants",
                };
                try fit(c, columns[3] + 6, yy + 7, end - columns[3] - 6, try print(&buf, "{d:.0} {s}", .{ who.value, unit }), 10.5, dev.ink);
                break;
            };
        }
    }
    if (total > visible) {
        const rail = h - 54;
        const thumb = @max(20, rail * f(visible) / f(total));
        const top = (rail - thumb) * f(start) / f(total - visible);
        const x = w - 2;
        try c.box(x, 108, 10, rail, 4, dev.tan);
        try c.box(x, 108 + top, 10, thumb, 4, dev.jade);
        if (top > 0) _ = c.area(x, 108, 11, top, .{ .scroll = -@as(i32, @intCast(visible)) });
        const below = rail - thumb - top;
        if (below > 0) _ = c.area(x, 108 + top + thumb, 11, below, .{ .scroll = @intCast(visible) });
    }
}

const colors = [_]u32{ 0x8c572d, 0x592e80, 0x337e38, 0x803043, 0x2f6880, 0x74782b, 0x6a337e, 0x367a61, 0x804330, 0x4b4980, 0x477b30, 0x802a5f, 0x467372, 0x7a5b3c };
fn colorOf(i: usize) u32 {
    return switch (i) {
        0 => dev.jade,
        1 => dev.red,
        last_pair => 0x996b20,
        last_pair + 1 => 0x765887,
        else => colors[(i - 2) % colors.len],
    };
}
fn series(s: *const Simulation, i: usize) Text {
    return switch (i) {
        0 => "Herbivores",
        1 => "Carnivores",
        last_pair => "Born in the day",
        last_pair + 1 => "Died in the day",
        else => reserve.name(s, i - 2),
    };
}
fn seriesKey(n: usize, defs: usize) usize {
    if (n < 2) return n;
    if (n >= defs + 4) return last_pair + (n - defs - 4);
    return 2 + reserve.index(defs, n - 2);
}
fn segment(c: Canvas, x1: f32, y1: f32, x2: f32, y2: f32, weight: f32, rgb: u32) !void {
    const dx = x2 - x1;
    const dy = y2 - y1;
    const len = @sqrt(dx * dx + dy * dy);
    if (len <= 0.001) return;
    const nx = -dy / len * weight * 0.5;
    const ny = dx / len * weight * 0.5;
    try c.quad(.{ x1 + nx, y1 + ny }, .{ x1 - nx, y1 - ny }, .{ x2 - nx, y2 - ny }, .{ x2 + nx, y2 + ny }, rgb);
}
fn chart(c: Canvas, s: *const Simulation, w: f32, h: f32) !void {
    const data = s.catalog.?.data();
    const history = s.population.?.herd.ecology.records.history.items;
    const ui = &c.ui.reserve;
    const count = data.species.len + 6;
    const width = w - 20;
    const per_page: usize = @intFromFloat(@max(2, @floor((h - 262) / 34)));
    var x: f32 = 26;
    var rows: usize = 1;
    var nline: usize = 0;
    var enabled: [262]usize = undefined;
    for (0..count) |n| {
        const i = seriesKey(n, data.species.len);
        const item = series(s, i);
        const ww = @min(width, font.measure(item, 10.25, .sans) + 20);
        if (x > 26 and x + ww > 26 + width) {
            x = 26;
            rows += 1;
        }
        x += ww + 6;
        if (!ui.shown[i]) continue;
        enabled[nline] = i;
        nline += 1;
    }
    const limit = rows -| per_page;
    ui.offset = @min(ui.offset, limit);
    if (limit > 0) {
        if (ui.offset > 0) try c.button(w - 170, 106, 80, 29, "Previous", .{ .reserve = .back }, false);
        if (ui.offset < limit) try c.button(w - 85, 106, 80, 29, "More", .{ .reserve = .more }, false);
    }
    try c.text(26, 144, "Show", 10.5, dim);
    x = 26;
    var group: usize = 0;
    for (0..count) |n| {
        const i = seriesKey(n, data.species.len);
        const item = series(s, i);
        const ww = @min(width, font.measure(item, 10.25, .sans) + 20);
        if (x > 26 and x + ww > 26 + width) {
            x = 26;
            group += 1;
        }
        if (group >= ui.offset and group < ui.offset + per_page) {
            const y = 166 + f(group - ui.offset) * 34;
            try c.button(x, y, ww, 30, "", .{ .reserve = .{ .toggle = @intCast(i) } }, ui.shown[i]);
            const hot = c.ui.hits[c.ui.used - 1].rect.contains(c.ui.mouse[0], c.ui.mouse[1]);
            try c.centered(x + 6, y + 8, ww - 8, item, 10.25, if (ui.shown[i] or hot) dev.paper else dev.teal);
            try c.rect(x + 3, y + 4, 4, 22, colorOf(i));
        }
        x += ww + 6;
    }
    const top = 166 + f(@min(rows, per_page)) * 34 + 18;
    const bottom = h + 16;
    const height = bottom - top;
    try c.box(26, top, width, height, 4, dev.tan);
    if (history.len == 0 or nline == 0) {
        try c.text(36, top + height / 2 - 6, if (history.len == 0) "The first figures appear at the end of day one." else "Pick a line above to show it on the chart.", 10.5, dev.ink);
        if (history.len == 0) try c.text(26, bottom + 19, "The chart fills in as the days end.", 10.5, dim);
        return;
    }
    const chosen = enabled[0..nline];
    var highest: u32 = 0;
    for (history) |*row| for (chosen) |i| {
        highest = @max(highest, row.count(i));
    };
    var stride: u32 = 1;
    while (stride * 10 < highest) stride *= 10;
    if (highest <= stride * 2 and stride > 1) stride = @divTrunc(stride, 2);
    const step = @max(stride, ((highest + stride * 4 - 1) / (stride * 4)) * stride);
    const scale = step * 4;
    const left: f32 = 70;
    const end = w - 10;
    const graph_h = height - 44;
    const y0 = top + 17;
    const gap = (end - left) / f(@max(1, history.len - 1));
    var buf: [128]u8 = undefined;
    for (0..5) |j| {
        const y = y0 + graph_h * (1.0 - f(j) / 4);
        try right(c, left - 7, y - 7, try print(&buf, "{d}", .{j * step}), dim);
        try c.rect(left, y, end - left, 1, dev.sand);
    }
    const label_count = @min(7, history.len);
    for (0..label_count) |j| {
        const k = j * (history.len - 1) / @max(1, label_count - 1);
        const text = try print(&buf, "Day {d}", .{history[k].day});
        const x0 = std.math.clamp(left + gap * f(k) - 29, 26, end - 48);
        try c.centered(x0, bottom - 20, 60, text, 12, dim);
    }
    for (chosen) |i| {
        const color = colorOf(i);
        var prev_y: f32 = 0;
        for (history, 0..) |*row, n| {
            const y = y0 + graph_h * (1.0 - f(row.count(i)) / f(scale));
            const px = left + gap * f(n);
            if (n != 0) try segment(c, px - gap, prev_y, px, y, 2.1, color);
            if (history.len < 30 or n == history.len - 1) try c.box(px - 2.5, y - 2.5, 5, 5, 2.5, color);
            prev_y = y;
        }
    }
    // Point to a finished day to read its exact numbers on the same scale.
    const mx = c.ui.mouse[0] - c.inset;
    const my = c.ui.mouse[1];
    const hover = mx >= left and mx <= end and my >= y0 and my <= y0 + graph_h;
    const pos = if (hover) @min(history.len - 1, @as(usize, @intFromFloat(@round((mx - left) / gap)))) else history.len - 1;
    const sample = &history[pos];
    if (hover) try c.rect(left + gap * f(pos), y0, 1, graph_h, dim);
    const baseline = bottom + 16;
    try c.text(26, baseline, try print(&buf, "Day {d}", .{sample.day}), 10.5, dim);
    var tx: f32 = 100;
    for (chosen, 0..) |i, n| {
        const text = try print(&buf, "{s} {d}", .{ series(s, i), sample.count(i) });
        const len = font.measure(text, 10.5, .sans);
        if (tx + len > end - 30) {
            try c.text(tx, baseline, try print(&buf, "+{d}", .{chosen.len - n}), 10.5, dim);
            break;
        }
        try c.text(tx, baseline, text, 10.5, colorOf(i));
        tx += len + 16;
    }
}
