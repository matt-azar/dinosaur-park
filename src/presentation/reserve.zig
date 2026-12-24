//! Reserve window and the familiar two-tab animal census. The map tools
//! receive an ordinary release request only after the player picks a site.
const std = @import("std");
const clay = @import("../ui/clay.zig");
const Rect = clay.Rect;
const park = @import("park");
const hud = @import("../ui/hud/hud.zig");
const dev = @import("../ui/management/development.zig");
const prefs = @import("../ui/management/preferences.zig");
const wildlife = @import("../game/wildlife/wildlife.zig");
const fast_forward = @import("fast_forward.zig");
const Simulation = @import("../game/simulation/simulation.zig").Simulation;
const Text = []const u8;
pub const Creature = union(enum) {
    dinosaur: u8,
    goat,
    pig,

    pub fn name(self: Creature, s: *const Simulation) Text {
        return switch (self) {
            .dinosaur => |index| s.catalog.?.data().species[index].name,
            .goat => "Goat",
            .pig => "Feral hog",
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
    fn numberAt(self: Creature, s: *const Simulation, i: usize) ?u32 {
        const b = &s.population.?.herd;
        if (self == .dinosaur) {
            const d = b.kernel.dinoRow(i);
            if (d.has(park.spatial.DEAD | park.spatial.GONE) or b.plans[i].wild.species != self.dinosaur) return null;
            return @intFromFloat(d.number);
        }
        const a = b.kernel.stockRow(i);
        if (a.has(park.animals.SF.SF_DEAD | park.animals.SF.SF_GONE) or a.kind != @as(f64, if (self == .goat) park.spatial.GOAT else park.spatial.PIG)) return null;
        return @intFromFloat(a.number);
    }
    pub fn count(self: Creature, s: *const Simulation) usize {
        const k = s.population.?.herd.kernel;
        const list = if (self == .dinosaur) k.d_live else k.s_live;
        var total: usize = 0;
        for (list, 0..) |live, i| {
            if (live != 0 and self.numberAt(s, i) != null) total += 1;
        }
        return total;
    }
};

pub const Tab = enum { animals, ecosystem, fast_forward };
pub const Ui = struct {
    tab: Tab = .animals,
    shown: [262]bool = [_]bool{ true, true } ++ @as([260]bool, @splat(false)),
    cursor: [258]u32 = @splat(0),
    reset_scroll: bool = false,
    /// How many days Fast forward runs.
    days: fast_forward.Field = .{},
};
pub const Action = union(enum) {
    tab: Tab,
    toggle: u16,
    next: Creature,
    follow: u32,
    place: Creature,
    stock,
    full,
    /// Add to or take from the days to fast forward.
    days: i8,
    days_field,
    fast_forward,
    stop,
};
pub const Effect = union(enum) { none, follow: usize, stock: u32, place: Creature, command: wildlife.Action, fast_forward: u8, stop };

pub fn click(ui: *Ui, s: *const Simulation, action: Action) !Effect {
    if (!s.isReserve() or s.catalog == null or s.population == null) return error.ReserveRequired;
    const b = &s.population.?.herd;
    switch (action) {
        .tab => |tab| {
            ui.tab = tab;
            ui.reset_scroll = true;
            // The number is the only thing to fill in, so it takes the keys.
            if (tab == .fast_forward and fast_forward.blocked(s) == null) ui.days.focus();
        },
        .toggle => |idx| {
            if (idx >= ui.shown.len) return error.UnknownSpecies;
            ui.shown[idx] = !ui.shown[idx];
        },
        .days => |by| ui.days.add(by),
        .days_field => if (ui.days.typing) {
            ui.days.all_selected = false;
        } else ui.days.focus(),
        .fast_forward => return .{ .fast_forward = ui.days.value() orelse return error.DayCount },
        .stop => return .stop,
        .full => return .{ .command = .{ .stock_island = @import("content").rules.ceiling } },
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
                const n = kind.numberAt(s, i) orelse continue;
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

const reserve = @import("../game/survival/reserve.zig");
const Body = @import("../ui/management/counsel.zig").Body;
const Canvas = hud.Canvas;
const f = dev.f;
const print = std.fmt.bufPrint;
const dim = dev.dim;
const green = 0x275f46;
pub const last_pair = reserve.kinds + 2;

fn right(c: Canvas, x: f32, y: f32, text: Text, size: f32, color: u32) !void {
    try c.text(x - c.bodyWidth(text, size), y, text, size, color);
}
fn link(c: Canvas, x: f32, y: f32, width: f32, text: Text, action: ?Action) !void {
    const hot = if (action) |act| c.area(x, y, width, 30, .{ .reserve = act }) else false;
    if (hot) {
        try c.box(x, y, width, 30, 3, 0xe6d6b2);
        dev.hint(c, if (action.? == .next) "Click to follow one. Click again for the next." else "Click to follow it.");
    }
    try dev.line(c, x + 8, y + 9, width - 16, text, 12, if (action != null) dev.teal else dim);
}

pub fn draw(c: Canvas, s: *const Simulation) !void {
    if (!s.isReserve() or s.population == null or s.catalog == null) return;
    if (c.ui.reserve.reset_scroll) {
        c.ui.scroll = 0;
        c.ui.reserve.reset_scroll = false;
    }
    const skips = s.progress.mode == .reserve;
    const tab: Tab = if (c.ui.reserve.tab == .fast_forward and !skips) .animals else c.ui.reserve.tab;
    const animal = tab == .animals;
    const width = @min(@as(f32, if (tab == .ecosystem) 736 else 632), @max(350, c.width - c.inset - 26));
    const max_height = switch (tab) {
        .animals => 492,
        .ecosystem => std.math.clamp(c.height - 280, 440, 560),
        .fast_forward => 156,
    };
    const height = @min(max_height, @max(120, c.height - 180));
    try dev.frame(c, "Nature Reserve", width, height + 50);

    // Measure once with the same wrap width as the visible sheet. The title
    // stays put while the tabs, census and history scroll as a single body.
    const summary = if (animal) reserve.census(s) else undefined;
    const notes = if (animal) reserve.notables(s) else undefined;
    var body = Body{ .c = c, .w = width - 32 };
    for (0..2) |pass| {
        if (pass == 1) body = try Body.scroll(c, 24, 106, width - 16, height, body.y);
        if (body.visible(body.y, 34)) {
            var tabs: [3]Rect = undefined;
            clay.row(.{ .x = body.x, .y = body.y, .w = body.w, .h = 34 }, 6, &.{ 90, 100, 110 }, &tabs);
            try c.control(tabs[0], "Animals", .{ .reserve = .{ .tab = .animals } }, animal);
            try c.control(tabs[1], "Ecosystem", .{ .reserve = .{ .tab = .ecosystem } }, tab == .ecosystem);
            if (skips) try c.control(tabs[2], "Fast forward", .{ .reserve = .{ .tab = .fast_forward } }, tab == .fast_forward);
        }
        body.y += 42;
        switch (tab) {
            .animals => try animals(&body, s, &summary, notes),
            .ecosystem => try chart(&body, s),
            .fast_forward => try skipTab(&body, s),
        }
    }
}

/// The days to run undrawn, typed or stepped, and the button that runs them.
fn skipTab(body: *Body, s: *const Simulation) !void {
    try dev.bodyText(body, "Run the island ahead without drawing it. You can stop at any time.", 12, 25, dev.ink);
    body.y += 9;
    if (body.visible(body.y, 34)) try skipRow(body.*, s);
    body.y += 43;
    try dev.bodyText(body, fast_forward.blocked(s) orelse fast_forward.range_text ++ " The park autosaves first if autosave is on.", 12, 25, dim);
}

fn skipRow(body: Body, s: *const Simulation) !void {
    const c = body.c.?;
    const field = &c.ui.reserve.days;
    var cols: [5]Rect = undefined;
    clay.row(.{ .x = body.x, .y = body.y, .w = body.w, .h = 30 }, 6, &.{ 64, 38, 34, 34, 124 }, &cols);
    const box = cols[0];
    const size = Canvas.button_size;
    const shown = field.text();
    const text_w = c.bodyWidth(shown, size);
    const selected = field.typing and field.all_selected and shown.len != 0;
    try c.outlinedBox(box.x, box.y, box.w, box.h, 3, dev.teal, dev.paper);
    if (selected) try c.box(box.x + 6, box.y + 5, text_w + 4, 20, 1, dev.teal);
    try c.text(box.x + 8, box.y + 20 - size, shown, size, if (selected) dev.bone else dev.ink);
    if (field.typing and !selected) try c.rect(box.x + 9 + text_w, box.y + 6, 1, 18, dev.ink);
    _ = c.area(box.x, box.y, box.w, box.h, .{ .reserve = .days_field });
    try c.text(cols[1].x, box.y + 20 - size, if (field.number() == 1) "day" else "days", size, dev.ink);
    try c.control(cols[2], "-", .{ .reserve = .{ .days = -1 } }, false);
    try c.control(cols[3], "+", .{ .reserve = .{ .days = 1 } }, false);
    const go = cols[4];
    if (fast_forward.blocked(s) orelse if (field.value() == null) @as(?Text, fast_forward.range_text) else null) |why|
        return dev.disabled(c, go.x, go.y, go.w, "Fast forward", why);
    try c.control(go, "Fast forward", .{ .reserve = .fast_forward }, true);
}

fn animals(body: *Body, s: *const Simulation, summary: *const reserve.Census, notes: reserve.Notables) !void {
    const c = body.c.?;
    const data = s.catalog.?.data();
    const b = &s.population.?.herd;
    const ledger = &b.ecology.records;
    const today = &ledger.today;
    const room = summary.room();
    var buf: [352]u8 = undefined;
    try dev.bodyText(body, try print(&buf, "{d} herbivores, {d} carnivores, {d} goats and hogs", .{ summary.herbivores, summary.carnivores, summary.livestock }), 12, 25, dev.teal);
    var out = std.Io.Writer.fixed(&buf);
    try out.print("Today: {d} born, {d} died", .{ today.born, today.died() });
    var first = true;
    for (std.enums.values(reserve.Cause), today.causes) |cause, n| {
        if (n == 0) continue;
        const label: Text = switch (cause) {
            .old_age => "old age",
            .thirst => "thirst",
            .starved => "starved",
            .killed => "killed",
            .other => "illness or other causes",
        };
        try out.writeAll(if (first) " (" else ", ");
        first = false;
        try out.print("{d} {s}", .{ n, label });
    }
    if (!first) try out.writeByte(')');
    try out.print(". {d} eggs in {d} nests.", .{ summary.eggs, b.ecology.nests.items.len });
    try dev.bodyText(body, out.buffered(), 12, 25, dim);
    const season = reserve.season(s);
    try dev.bodyText(body, try print(&buf, "{s} season, day {d} of 12. {s} Leaves regrow at {d:.0}% of the usual rate.", .{ season.season(), season.day, @as([]const u8, if (season.wet) "Grass is growing back." else "Grass waits for the rains."), @round(season.rate * 100) }), 12, 25, if (season.wet) green else dev.red);
    const low = park.world.get().map.lake_drop;
    if (low > 0) {
        var depth: [32]u8 = undefined;
        try dev.bodyText(body, try print(&buf, "Lakes and ponds stand {s} below their full shores.", .{prefs.length(&depth, low, c.ui.settings.height_unit)}), 12, 25, dim);
    }
    const muddy = @import("../world/lakes.zig").tally(&park.world.get().map).foul;
    if (muddy > 0) try dev.bodyText(body, if (muddy == 1) "Crowds have fouled a pond. Animals that drink there can fall ill." else try print(&buf, "Crowds have fouled {d} ponds. Animals that drink there can fall ill.", .{muddy}), 12, 25, dev.red);
    if (room == 0) try dev.bodyText(body, try print(&buf, "The island is full: {d} dinosaurs, eggs, goats and hogs. No more eggs are laid or young born until numbers fall.", .{@import("content").rules.ceiling}), 12, 25, dev.red);
    if (!summary.fresh) try dev.bodyText(body, "No fresh water on the island. Animals cannot drink from the sea. Dig a pond.", 12, 25, dev.red);

    const headings = [_]Text{ "Males", "Females", "Eggs", "Herds" };
    var columns: [headings.len + 1]Rect = undefined;
    clay.row(.{ .x = body.x, .y = body.y, .w = body.w, .h = 28 }, 4, &.{ @min(212, body.w * 0.34), 0, 0, 0, 0 }, &columns);
    if (body.visible(body.y, 28)) {
        try c.text(columns[0].x + 8, body.y + 7, "Species", 12, dim);
        for (headings, columns[1..]) |title, r| try c.centered(r.x, r.y + 7, r.w, title, 12, dim);
    }
    body.y += 28;
    const entries = data.species.len + 2;
    for (0..entries) |row| {
        defer body.y += 34;
        if (!body.visible(body.y, 30)) continue;
        const i = reserve.index(data.species.len, row);
        const creature: Creature = if (i == reserve.pig) .pig else if (i == reserve.goat) .goat else .{ .dinosaur = @intCast(i) };
        const counts = summary.animals[i];
        if (row % 2 == 0) try c.box(body.x, body.y, body.w, 30, 4, dev.tan);
        try link(c, columns[0].x, body.y, columns[0].w, reserve.name(s, i), if (counts.living() > 0) .{ .next = creature } else null);
        const numbers = [_]u16{ counts.males, counts.females, counts.eggs, counts.herds };
        for (columns[1..], numbers, 0..) |r, n, col| {
            const dash = (counts.living() + counts.eggs == 0) or (col == 2 and i >= reserve.goat);
            try c.centered(r.x, body.y + 9, r.w, if (dash) "–" else try print(&buf, "{d}", .{n}), 12, dev.ink);
        }
    }
    const web = ledger.week();
    for (&web.kills) |kills| if (kills > 0) {
        body.y += 25;
        try dev.bodyText(body, try print(&buf, "Kills in the last {d} days", .{@min(8, ledger.history.items.len + 1)}), 12, 25, dev.teal);
        try foodWeb(body, s, "By", &web.kills);
        try foodWeb(body, s, "Taken", &web.lost);
        break;
    };
    first = true;
    for (notes) |note| if (note) |who| {
        if (first) {
            first = false;
            body.y += 25;
            try dev.bodyText(body, "Notable animals", 10, 25, dev.teal);
        }
        defer body.y += 34;
        if (!body.visible(body.y, 30)) continue;
        const title: Text = switch (who.honor) {
            .oldest => "Oldest",
            .heaviest => "Heaviest",
            .hunter => "Deadliest carnivore",
            .family => "Largest family",
        };
        const a = &b.plans[who.slot].wild;
        const text = if (a.label().len > 0) a.label() else try print(&buf, "{s} #{d}", .{ reserve.name(s, a.species), who.number });
        var honor: [3]Rect = undefined;
        clay.row(.{ .x = body.x, .y = body.y, .w = body.w, .h = 30 }, 4, &.{ @min(168, body.w * 0.31), 0, @min(184, body.w * 0.32) }, &honor);
        try dev.line(c, honor[0].x, honor[0].y + 9, honor[0].w, title, 12, dev.ink);
        try link(c, honor[1].x, honor[1].y, honor[1].w, text, .{ .follow = who.number });
        const unit: Text = switch (who.honor) {
            .oldest => "days old",
            .heaviest => "kg",
            .hunter => if (who.value == 1) "kill" else "kills",
            .family => if (who.value == 1) "living descendant" else "living descendants",
        };
        const detail = if (who.honor == .heaviest and who.value >= 1000)
            try print(&buf, "{d:.1} t", .{who.value / 1000})
        else
            try print(&buf, "{d:.0} {s}", .{ who.value, unit });
        try dev.line(c, honor[2].x, honor[2].y + 9, honor[2].w, detail, 12, dev.ink);
    };
    body.y += 25;
    if (body.visible(body.y, 30)) {
        if (room > 0) {
            try c.button(body.x, body.y, 146, 30, "Stock the island", .{ .reserve = .stock }, false);
            if (c.ui.hits[c.ui.used - 1].rect.contains(c.ui.mouse[0], c.ui.mouse[1])) dev.hint(c, "Release herds across the island. Shift-click to fill all 1,500 places.");
        } else try dev.disabled(c, body.x, body.y, 146, "Stock the island", "The island is full.");
    }
    body.y += 30;
}

fn foodWeb(body: *Body, s: *const Simulation, title: Text, counts: *const [reserve.kinds]u16) !void {
    const species = s.catalog.?.data().species.len;
    var order: [reserve.kinds]usize = undefined;
    var len: usize = 0;
    for (0..species + 2) |row| {
        const key = reserve.index(species, row);
        if (counts[key] == 0) continue;
        var pos = len;
        while (pos > 0 and counts[order[pos - 1]] < counts[key]) : (pos -= 1) order[pos] = order[pos - 1];
        order[pos] = key;
        len += 1;
    }
    var buf: [2048]u8 = undefined;
    var out = std.Io.Writer.fixed(&buf);
    try out.print("{s}: ", .{title});
    for (order[0..len], 0..) |key, i| {
        const name = reserve.name(s, key);
        if (out.buffered().len + name.len + 10 > buf.len) {
            try dev.bodyText(body, out.buffered(), 12, 25, dim);
            out = std.Io.Writer.fixed(&buf);
        }
        if (i > 0 and out.buffered().len != 0) try out.writeAll(", ");
        try out.print("{s} {d}", .{ name, counts[key] });
    }
    try dev.bodyText(body, out.buffered(), 12, 25, dim);
}

const colors = [_]u32{ 0x8c572d, 0x592e80, 0x337e38, 0x803043, 0x2f6880, 0x74782b, 0x6a337e, 0x367a61, 0x804330, 0x4b4980, 0x477b30, 0x802a5f, 0x467372, 0x7a5b3c };
pub fn colorOf(i: usize) u32 {
    return switch (i) {
        0 => dev.jade,
        1 => dev.red,
        last_pair => 0x996b20,
        last_pair + 1 => 0x765887,
        else => colors[(i - 2) % colors.len],
    };
}
pub fn series(s: *const Simulation, i: usize) Text {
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
fn chart(body: *Body, s: *const Simulation) !void {
    const c = body.c.?;
    const data = s.catalog.?.data();
    const ui = &c.ui.reserve;
    const count = data.species.len + 6;
    try dev.bodyText(body, "Population history", 12, 25, dim);
    var nline: usize = 0;
    var enabled: [262]usize = undefined;
    var start: usize = 0;
    while (start < count) {
        var widths: [16]f32 = undefined;
        var slots: [widths.len]Rect = undefined;
        var used: usize = 0;
        var remaining = body.w;
        while (start + used < count and used < widths.len) {
            const item = series(s, seriesKey(start + used, data.species.len));
            const w = @min(body.w, @ceil(c.bodyWidth(item, 12)) + 28);
            if (w > remaining) break;
            widths[used] = w;
            remaining -= w + 6;
            used += 1;
        }
        const shown = body.visible(body.y, 32);
        if (shown) clay.row(.{ .x = body.x, .y = body.y, .w = body.w, .h = 32 }, 6, widths[0..used], slots[0..used]);
        for (start..start + used, 0..) |n, k| {
            const i = seriesKey(n, data.species.len);
            if (shown) {
                const r = slots[k];
                try c.control(r, series(s, i), .{ .reserve = .{ .toggle = @intCast(i) } }, ui.shown[i]);
                try c.rect(r.x + 4, r.y + 5, 4, r.h - 10, colorOf(i));
            }
            if (!ui.shown[i]) continue;
            enabled[nline] = i;
            nline += 1;
        }
        body.y += 38;
        start += used;
    }
    const top = body.y;
    body.y = top + 340 + 26;
    try graph(body.*, top, 340, s, enabled[0..nline], .{});
}

/// How the population graph is drawn. The Reserve window's paper is the
/// default. The fast forward screen draws it larger on a dark ground.
pub const Look = struct {
    size: f32 = 10,
    ground: ?u32 = dev.tan,
    ink: u32 = dev.ink,
    dim: u32 = dim,
    grid: u32 = dev.sand,
    /// The same hues at full strength, for a ground the paper colors sink into.
    bright: bool = false,
    pick: Text = "Pick a line above to show it on the chart.",

    pub fn color(look: Look, i: usize) u32 {
        const rgb = colorOf(i);
        if (!look.bright) return rgb;
        const parts = [3]u32{ rgb >> 16, rgb >> 8 & 255, rgb & 255 };
        const most = @max(parts[0], parts[1], parts[2]);
        var out: u32 = 0;
        for (parts) |part| out = out << 8 | (part * 235 / most);
        return out;
    }
};

/// The chosen lines over the days on record, with the figures of the last
/// day or of the one under the pointer below them.
pub fn graph(body: Body, top: f32, height: f32, s: *const Simulation, chosen: []const usize, look: Look) !void {
    const c = body.c.?;
    const history = s.population.?.herd.ecology.records.history.items;
    const size = look.size;
    const k = size / 10;
    const bottom = top + height;
    if (bottom <= body.lo or top >= body.hi) return;
    const visible_bottom = @min(body.hi, bottom);
    const visible_top = @max(body.lo, top);
    if (look.ground) |ground| try c.box(body.x, visible_top, body.w, visible_bottom - visible_top, 4, ground);
    if (history.len == 0 or chosen.len == 0) {
        const middle = top + height * 0.5 - 6;
        if (body.visible(middle, 18)) try dev.line(c, body.x + 10, middle, body.w - 20, if (history.len == 0) "The first figures appear at the end of day one." else look.pick, size, look.ink);
        if (history.len == 0 and body.visible(bottom + 8, 16 * k)) try c.text(body.x, bottom + 8, "The chart fills in as the days end.", size, look.dim);
        return;
    }
    var highest: u32 = 0;
    for (history) |*row| for (chosen) |i| {
        highest = @max(highest, row.count(i));
    };
    var stride: u32 = 1;
    while (stride * 10 < highest) stride *= 10;
    if (highest <= stride * 2 and stride > 1) stride = @divTrunc(stride, 2);
    const step = @max(stride, ((highest + stride * 4 - 1) / (stride * 4)) * stride);
    const scale = step * 4;
    const left = body.x + 46 * k;
    const end = body.x + body.w - 30 * k;
    const graph_h = bottom - top - 44 * k;
    const y0 = top + 17 * k;
    const gap = (end - left) / f(@max(1, history.len - 1));
    var buf: [128]u8 = undefined;
    for (0..5) |j| {
        const y = y0 + graph_h * (1.0 - f(j) / 4);
        if (body.visible(y - 5 * k, 14 * k)) try right(c, left - 7 * k, y - 5 * k, try print(&buf, "{d}", .{j * step}), size, look.dim);
        if (body.visible(y, 1)) try c.rect(left, y, end - left, 1, look.grid);
    }
    if (body.visible(bottom - 18 * k, 14 * k)) {
        const label_count = @min(@max(2, @as(usize, @intFromFloat((end - left) / (70 * k)))), history.len);
        for (0..label_count) |j| {
            const at = j * (history.len - 1) / @max(1, label_count - 1);
            const text = try print(&buf, "Day {d}", .{history[at].day});
            try c.centered(left + gap * f(at) - 30 * k, bottom - 18 * k, 60 * k, text, size, look.dim);
        }
    }
    for (chosen) |i| {
        const color = look.color(i);
        var prev_y: f32 = 0;
        for (history, 0..) |*row, n| {
            const y = y0 + graph_h * (1.0 - f(row.count(i)) / f(scale));
            const px = left + gap * f(n);
            if (n != 0 and @min(prev_y, y) < visible_bottom and @max(prev_y, y) > visible_top) {
                const a = std.math.clamp(prev_y, visible_top, visible_bottom);
                const b = std.math.clamp(y, visible_top, visible_bottom);
                const slope = if (y == prev_y) 0 else gap / (y - prev_y);
                try segment(c, px - gap + (a - prev_y) * slope, a, px + (b - y) * slope, b, 2.1 * k, color);
            }
            if ((history.len < 30 or n == history.len - 1) and body.visible(y - 2.5, 5)) try c.box(px - 2.5, y - 2.5, 5, 5, 2.5, color);
            prev_y = y;
        }
    }
    const mx = c.ui.mouse[0] - c.inset;
    const my = c.ui.mouse[1];
    const y_min = @max(visible_top, y0);
    const y_max = @min(visible_bottom, y0 + graph_h);
    const hover = mx >= left and mx <= end and my >= y_min and my <= y_max;
    const pos = if (hover) @min(history.len - 1, @as(usize, @intFromFloat(@round((mx - left) / gap)))) else history.len - 1;
    const sample = &history[pos];
    if (hover) try c.rect(left + gap * f(pos), y_min, 1, y_max - y_min, look.dim);
    const baseline = bottom + 8;
    if (!body.visible(baseline, 16 * k)) return;
    try c.text(body.x, baseline, try print(&buf, "Day {d}", .{sample.day}), size, look.dim);
    var tx: f32 = body.x + 76 * k;
    for (chosen, 0..) |i, n| {
        const text = try print(&buf, "{s} {d}", .{ series(s, i), sample.count(i) });
        const len = c.bodyWidth(text, size);
        if (tx + len > end) {
            try c.text(tx, baseline, try print(&buf, "+{d}", .{chosen.len - n}), size, look.dim);
            break;
        }
        try c.text(tx, baseline, text, size, look.color(i));
        tx += len + 16 * k;
    }
}

test {
    _ = @import("../ui/management/reserve_parity_test.zig");
    _ = @import("../ui/management/fast_forward_test.zig");
}
