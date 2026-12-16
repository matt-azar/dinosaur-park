//! Two advisers share the current park's records. Suggestions prepare the
//! ordinary tools. Only the player's placement commits a construction cost.
const std = @import("std");
const park = @import("park");
const Action = @import("hud.zig").Action;
const Tools = @import("build_tools.zig").Tools;
const Event = @import("../events.zig").Event;
const Data = @import("../catalog.zig").Data;
const HZ = @import("../clock.zig").HZ;
const print = std.fmt.bufPrint;
const Text = []const u8;
const teal = 0x1e4a48;
const ink = 0x2b231d;
const sand = 0xd8c49a;
const madder = 0xa8432f;

const Tip = struct { message: Text, label: Text, action: Action };

fn tip(message: Text, label: Text, action: Action) Tip {
    return .{ .message = message, .label = label, .action = action };
}

fn suggest(data: *const Data, id: Text, message: Text) Tip {
    const tools = Tools.init(data);
    for (tools.choices[0..tools.count], 0..) |idx, i| {
        const b = &data.buildings[idx];
        if (std.mem.eql(u8, b.id, id)) return tip(message, b.name, .{ .advice_action = i });
    }
    return tip("Check the building list for this island.", "Buildings", .build);
}

pub const Survey = struct {
    hq: bool = false,
    hq_ready: bool = false,
    gate: bool = false,
    gate_ready: bool = false,
    hatchery: bool = false,
    lab_ready: bool = false,
    feeder: bool = false,
    viewing: bool = false,
    ranger: bool = false,
    egg: ?u64 = null,
    exhibited: usize = 0,
    hungry: usize = 0,
    thirsty: usize = 0,
    sick: usize = 0,

    pub fn read(world: anytype, data: *const Data) Survey {
        var s: Survey = .{};
        for (world.buildings.rows.items) |row| {
            const b = row.definition(data);
            const ready = row.ready <= world.time.tick;
            if (row.eggs[0]) |egg| s.egg = @min(s.egg orelse egg.due, egg.due);
            if (b.supports(.view)) s.viewing = true;
            switch (b.kind) {
                .hq => {
                    s.hq = true;
                    s.hq_ready = s.hq_ready or ready;
                },
                .entrance => {
                    s.gate = true;
                    s.gate_ready = s.gate_ready or ready;
                },
                .hatchery => {
                    s.hatchery = true;
                    s.lab_ready = s.lab_ready or ready;
                },
                .ranger => s.ranger = true,
                .feeder => if (b.diet == .herbivore) {
                    s.feeder = true;
                },
                else => {},
            }
        }
        if (world.population) |*p| {
            const k = p.herd.kernel;
            for (k.d_live, 0..) |live, i| {
                if (live == 0) continue;
                const d = k.dinoRow(i);
                if (d.has(park.spatial.DEAD)) continue;
                s.exhibited += @intFromBool(@import("../construction.zig").exhibited(world, i));
                s.hungry += @intFromBool(d.hunger >= 0.8);
                s.thirsty += @intFromBool(d.thirst >= 0.8);
                s.sick += @intFromBool(d.health < 0.6);
            }
        }
        return s;
    }
};

pub fn dave(world: anytype, s: Survey, topic: u8, buf: []u8) !Tip {
    const books = if (world.economy) |*e| e else return tip("This is a snapshot. Start a new island to build and manage a park.", "Park journal", .journal);
    const data = world.catalog.?.data();
    if (topic == 1) return tip(try print(buf, "We have ${d} in cash and ${d} in debt. Check wages before we expand.", .{ books.cash, books.debt }), "Finances", .{ .key = 'f' });
    if (topic == 2 and world.visits.count() != 0)
        return tip(try print(buf, "We have {d} guests. Follow a party to see what they need next.", .{world.visits.count()}), "Meet guests", .{ .key = 'g' });
    if (books.cash < 0) return tip("We're overdrawn. Check our costs and credit before we build.", "Finances", .{ .key = 'f' });
    if (!s.hq) return suggest(data, "park_hq", "Let's put my office near the landing. Our first headquarters is free.");
    if (!s.hq_ready) return tip("My office is going up. Let's lay out a path to the first exhibit.", "Lay paths", .terrain);
    if (s.exhibited == 0) return tip("We need a dinosaur on exhibit. Fence a pen and keep public paths outside.", "Shape a pen", .terrain);
    if (!s.gate) return suggest(data, "entrance", "We're ready for guests. Face the entrance toward a path to the exhibit.");
    if (!s.gate_ready) return tip("While the entrance goes up, check that the path reaches our exhibit.", "Check paths", .terrain);
    if (!world.buildings.open) return tip("Our gates are closed. Open them when you're ready to welcome guests.", "Open gates", .gate);
    if (!s.viewing) return suggest(data, "viewing_platform", "Give guests a better look. Put a platform by the fence with a clear view.");
    if (world.visits.count() == 0) return tip("The park is open. Check our ticket price while we wait for visitors.", "Ticket prices", .{ .key = 'f' });
    return tip("Follow a family to find long lines and see where a new stand could help.", "Meet guests", .{ .key = 'g' });
}

pub fn paula(world: anytype, s: Survey, topic: u8, buf: []u8) !Tip {
    const data = if (world.catalog) |*catalog| catalog.data() else return tip("Follow an animal and watch its hunger and thirst change as it moves.", "Find animals", .animals);
    if (topic == 2) return tip(try print(buf, "Dinosaurs on exhibit: {d}. Leave gaps in the trees so guests can see in.", .{s.exhibited}), "Edit terrain", .terrain);
    if (s.sick != 0 and !s.ranger) return suggest(data, "ranger_station", "An animal is in poor health. We need a ranger crew and a route into the pen.");
    if (s.sick != 0) return tip("An animal is in poor health. Check our ranger shifts and vehicle access.", "Check staff", .{ .key = 'j' });
    if (s.thirsty != 0) return tip("I see signs of thirst. Check for an open bank the herd can reach.", "Find animals", .animals);
    if (s.hungry != 0) return tip("An animal is hungry. Check its diet and leave room to reach the feeder.", "Find animals", .animals);
    if (topic == 1 and s.exhibited != 0) return tip("Check the herd after feeding. A crowded pen can block a route to water.", "Find animals", .animals);
    if (!s.hatchery) return suggest(data, "hatchery", "We'll need a hatchery for eggs. Save room nearby for a fenced pen.");
    if (!s.lab_ready) return tip("While we build, fence a pen with open ground and water for the hatchling.", "Build a pen", .terrain);
    if (s.egg) |due| return tip(try print(buf, "Our next egg is due in {d} game seconds. Keep the release site clear.", .{(due -| world.time.tick + HZ - 1) / HZ}), "Park journal", .journal);
    if (!s.feeder and s.exhibited == 0) return suggest(data, "herbivore_feeder", "For a plant eater, place a feeder with one side open inside the pen.");
    const map = &park.world.get().map;
    for (0..map.regionCount()) |i| {
        if (map.isExhibit(@intCast(i))) return tip("Choose a species and mark a clear patch inside a fenced exhibit for release.", "Choose egg", .hatch);
    }
    return tip("Enclose a patch of land with fences. Keep guest paths outside the pen.", "Build a pen", .terrain);
}

fn card(c: anytype, y: f32, id: Text, name: Text, t: Tip) !void {
    try c.picture(32, y, 62, id);
    try c.title(104, y + 2, name, 14, teal);
    try c.paragraph(104, y + 26, 247, t.message, 4);
    try c.button(104, y + 109, 246, 27, t.label, t.action, true);
}

fn note(event: Event, data: ?*const Data, buf: []u8) !Text {
    var clean: [112]u8 = undefined;
    var n: usize = 0;
    for (event.detail) |ch| {
        if (n + 2 > clean.len) break;
        if (n != 0 and std.ascii.isUpper(ch)) {
            clean[n] = ' ';
            n += 1;
        }
        clean[n] = if (ch == '_') ' ' else if (n == 0) std.ascii.toUpper(ch) else std.ascii.toLower(ch);
        n += 1;
    }
    var detail: Text = clean[0..n];
    if (data) |catalog| {
        if (catalog.buildingById(event.detail)) |b| detail = b.name;
        if (catalog.speciesById(event.detail)) |animal| detail = animal.name;
    }
    return switch (event.kind) {
        .day => try print(buf, "Day {d} begins", .{event.value}),
        .building_started => try print(buf, "Building {s}", .{detail}),
        .completed => try print(buf, "{s} ready", .{detail}),
        .incubating => try print(buf, "Incubating {s}", .{detail}),
        .hatched => try print(buf, "{s} hatched", .{detail}),
        .hatch_failed => try print(buf, "Hatch failed • {s}", .{detail}),
        .rejected => try print(buf, "Declined • {s}", .{detail}),
        .park_opened => "Park opened",
        .park_closed => "Park closed",
        .demolished => try print(buf, "Building {d} removed", .{event.value}),
        .relocated => try print(buf, "Building {d} moved", .{event.value}),
        .sold => try print(buf, "Animal sold for ${d}", .{event.value}),
        .borrowed => try print(buf, "Borrowed ${d}", .{event.value}),
        .repaid => try print(buf, "Repaid ${d}", .{event.value}),
        .overdrawn => try print(buf, "Overdrawn by ${d}", .{@abs(event.value)}),
        .urgent => try print(buf, "Urgent • {s}", .{detail}),
        .work_done => try print(buf, "Job finished • {s}", .{detail}),
        .staff_changed => try print(buf, "{s} staff set to {d}", .{ detail, event.value }),
        .death => try print(buf, "Animal deaths recorded: {d}", .{event.value}),
        .trip_blocked => "Vehicle route blocked",
        else => try print(buf, "{s}", .{@tagName(event.kind)}),
    };
}

fn journal(c: anytype, world: anytype) !void {
    const u = c.ui;
    const total = @min(u.entries, u.journal.len);
    const start = @min(u.scroll, total -| 7);
    const end = @min(total, start + 7);
    const data = if (world.catalog) |*catalog| catalog.data() else null;
    const ticks = if (data) |d| @import("../economy.zig").dayTicks(d) else 480 * HZ;
    if (total == 0) try c.paragraph(36, 160, 306, "Your journal starts here. Construction, hatchlings and park news will appear as they happen.", 4);
    for (start..end, 0..) |offset, i| {
        const event = u.journal[(u.entries - 1 - offset) % u.journal.len];
        const color: u32 = switch (event.kind) {
            .urgent, .trip_blocked, .death, .hatch_failed, .rejected, .overdrawn => madder,
            else => teal,
        };
        const y = 147 + @as(f32, @floatFromInt(i)) * 38;
        var buf: [256]u8 = undefined;
        const text = try note(event, data, &buf);
        const width = @import("font.zig").measure(text, 12, .sans);
        try c.text(35, y + 8, text, 12 * @min(1, 241 / @max(1, width)), if (color == madder) madder else ink);
        try c.centered(282, y + 9, 69, try print(&buf, "Day {d}", .{1 + event.tick / ticks}), 10, color);
        try c.rect(35, y + 31, 316, 1, sand);
    }
    if (start != 0) try c.button(34, 425, 91, 29, "Newer", .{ .scroll = -7 }, false);
    if (end < total) try c.button(259, 425, 91, 29, "Older", .{ .scroll = 7 }, false);
    if (world.catalog != null) try c.button(136, 425, 111, 29, "Advisers", .advice, true);
}

pub fn draw(c: anytype, world: anytype) !void {
    const news = c.ui.panel == .journal or c.ui.panel == .notices;
    try c.plate(16, 90, 354, 384);
    try c.title(34, 109, switch (c.ui.panel) {
        .journal => "Park journal",
        .notices => "Notifications",
        .paleo => "Paleontology",
        else => "Manager",
    }, 19, teal);
    try c.button(288, 103, 65, 29, "Close", .close, false);
    try c.rect(34, 140, 317, 1, sand);
    if (news) return journal(c, world);
    const topic = c.ui.topic;
    for ([_]Text{ "Next steps", "Money & care", "Visitors" }, 0..) |name, i| {
        const index: u8 = @intCast(i);
        try c.button(34 + @as(f32, @floatFromInt(i)) * 107, 150, 102, 26, name, .{ .topic = index }, topic == index);
    }
    const survey = if (world.catalog) |*cat| Survey.read(world, cat.data()) else Survey{};
    var buf: [200]u8 = undefined;
    const paleo = c.ui.panel == .paleo;
    for ([_]f32{ 184, 331 }, [_]bool{ paleo, !paleo }) |y, show_paula| {
        if (show_paula) {
            try card(c, y, "paula", "Paula • Paleontologist", try paula(world, survey, topic, &buf));
        } else try card(c, y, "dave", "Dave • Manager", try dave(world, survey, topic, &buf));
    }
    try c.rect(34, 325, 317, 1, sand);
}
