//! Reserve shelves share terrain brushes and map picking with the park.
//! Animals are grown founders. There is no shop or ticket economy here.
const std = @import("std");
const clay = @import("../clay.zig");
const hud = @import("../hud/hud.zig");
const dev = @import("development.zig");
const palette = @import("../palette.zig");
const livestock = @import("../../presentation/livestock.zig");
const reserve = @import("../../presentation/reserve.zig");
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const Tools = @import("build_tools.zig").Tools;
const Text = []const u8;
const print = std.fmt.bufPrint;
pub const Tool = enum { inspect, terrain, herbivores, carnivores, clear };
pub const State = struct {
    shelf: Tool = .inspect,
    selected: ?reserve.Creature = null,
    tracking: ?u32 = null,
    following: bool = false,

    pub fn selectShelf(self: *State, s: *const Sim, tool: Tool) void {
        self.shelf = tool;
        self.selected = null;
        if (tool != .herbivores and tool != .carnivores) return;
        for (s.catalog.?.data().species, 0..) |sp, i| {
            if ((sp.diet == .herbivore) != (tool == .herbivores)) continue;
            self.selected = .{ .dinosaur = @intCast(i) };
            break;
        }
    }

    pub fn update(self: *State, s: *const Sim, orbit: anytype) void {
        if (self.tracking) |number| {
            const target = livestock.position(s, number) orelse {
                self.tracking = null;
                self.following = false;
                return;
            };
            if (self.following) orbit.target = target;
        }
    }
};

const Data = @import("../../integration/catalog.zig").Data;
const Canvas = hud.Canvas;
const f = dev.f;
const tile_height = 86;

// The reserve uses the same museum illustrations and flyout geometry as
// construction, with no price line and no development locks.
const Entry = struct {
    name: Text,
    picture: Text,
    tip: Text,
    action: hud.Action,
    key: ?@import("../bindings.zig").Id = null,
    width: f32 = 0,

    fn icon(self: Entry, data: *const Data, buf: []u8) !Text {
        if (self.picture.len > 0) return self.picture;
        return print(buf, "dino_{s}", .{data.species[self.action.reserve.place.dinosaur].id});
    }

    fn caption(self: Entry, c: Canvas, buf: []u8) !Text {
        const key = self.key orelse return self.name;
        return print(buf, "{s} ({s})", .{ self.name, c.ui.settings.label(key) });
    }

    fn hint(self: Entry, s: *const Sim, buf: []u8) !Text {
        if (self.tip.len > 0) return self.tip;
        const item = self.action.reserve.place;
        if (item != .dinosaur) {
            const spatial = @import("park").spatial;
            const kind = s.population.?.herd.stock.kinds[if (item == .goat) spatial.GOAT else spatial.PIG];
            return print(buf, "Right-click on dry ground to release a grown {s}. They are released male and female in turn. They graze, drink, form herds and breed, and carnivores hunt them. Lives about {d:.0} days.", .{ if (item == .goat) @as(Text, "goat") else "pig", @floor((kind.life_min + kind.life_max) / 2) });
        }
        const sp = s.catalog.?.data().species[item.dinosaur];
        const herd = @import("../../game/dinosaurs/ecology.zig").SpeciesId.of(sp.id).profile().herd;
        const group: Text = if (sp.diet == .herbivore) "herd" else if (herd > 2) "pack" else "pair";
        for (@import("content").rules.profiles) |profile| {
            if (!std.mem.eql(u8, sp.model, profile.model)) continue;
            return print(buf, "Right-click on dry ground to release a grown {s}. They are released male and female in turn. Lives in a {s} of up to {d}, about {d:.0} days.", .{ sp.name, group, herd, @floor((profile.life[0] + profile.life[1]) / 2) });
        }
        return "Right-click on dry ground to release an adult. Males and females alternate.";
    }

    fn selected(self: Entry, st: *const State, choice: ?palette.Choice) bool {
        return switch (self.action) {
            .select => |pick| choice != null and std.meta.eql(choice.?, pick),
            .reserve => |pick| st.selected != null and std.meta.eql(st.selected.?, pick.place),
            else => false,
        };
    }
};

fn land(name: Text, icon: Text, hint: Text, pick: palette.Choice, key: ?@import("../bindings.zig").Id) Entry {
    return .{ .name = name, .picture = icon, .tip = hint, .key = key, .action = .{ .select = pick } };
}

fn items(rows: []Entry, shelf: Tool, data: *const Data) []Entry {
    if (shelf == .clear) {
        rows[0] = land("Bulldoze", "g_bulldoze", "Remove trees, rocks and feeders.", palette.extraChoice(.bulldoze), .tool_bulldoze);
        return rows[0..1];
    }
    if (shelf == .terrain) {
        const terrain = [_]Entry{
            land("Raise", "g_raise", "Hold the right button to raise the ground.", palette.findTool(.raise), .tool_raise),
            land("Lower", "g_lower", "Hold the right button to lower the ground. Dig below sea level to make a lake.", palette.findTool(.lower), .tool_lower),
            land("Flatten", "g_flatten", "Hold the right button to level the ground to where you first clicked.", palette.findTool(.level), .tool_flatten),
            land("Dig Pond", "g_pond", "Hold the right button to dig below the water line. Animals need water within reach.", palette.extraChoice(.pond), .tool_pond),
            land("Grass", "g_grass", "Lay fresh turf where animals have grazed or trampled the grass. The mouse wheel sets the size.", palette.extraChoice(.grass), null),
            land("Trees", "tree", "Cover for the animals and food for browsers. The mouse wheel sets how many are planted at once.", palette.findTool(.tree), .tool_tree),
            land("Giant Trees", "tree_giant", "Towering conifers whose leaves only a grown Brachiosaurus can reach.", palette.findTool(.giant_tree), null),
            land("Rocks", "rock", "Place rocks on land or in water. The mouse wheel sets the size.", palette.findTool(.rock), .tool_rock),
            land("Smooth", "g_flatten", "Soften sharp slopes.", palette.findTool(.smooth), null),
        };
        @memcpy(rows[0..terrain.len], &terrain);
        return rows[0..terrain.len];
    }
    const herbivores = shelf == .herbivores;
    var n: usize = 0;
    for (data.species, 0..) |sp, i| {
        if ((sp.diet == .herbivore) != herbivores) continue;
        rows[n] = .{ .name = sp.name, .picture = "", .tip = "", .action = .{ .reserve = .{ .place = .{ .dinosaur = @intCast(i) } } } };
        n += 1;
    }
    if (herbivores) {
        for ([_]reserve.Creature{ .goat, .pig }, [_]Text{ "Goat", "Pig" }, [_]Text{ "stock_goat", "stock_pig" }) |item, name, picture| {
            rows[n] = .{ .name = name, .picture = picture, .tip = "", .action = .{ .reserve = .{ .place = item } } };
            n += 1;
        }
    } else {
        const list = Tools.init(data);
        for (list.choices[0..list.count], 0..) |idx, k| {
            const b = data.buildings[idx];
            if (!std.mem.eql(u8, b.id, "carnivore_feeder")) continue;
            rows[n] = land(b.name, b.id, "Switched on, it lets out a live goat or pig four times a day. They form herds, graze, drink and breed, and carnivores hunt them. Switch it off when there are enough.", .{ .kind = .building, .index = k }, null);
            n += 1;
            break;
        }
    }
    return rows[0..n];
}

fn toolbar(c: Canvas, active: Tool) !void {
    const bar = clay.anchor(c.bounds().inset(10, 10), 464, 46, .center, .end);
    try c.plate(bar.x, bar.y, bar.w, bar.h);
    var slots: [5]clay.Rect = undefined;
    clay.row(bar.inset(8, 8), 5, &.{ 0, 0, -100, -100, 0 }, &slots);
    for ([_]Text{ "Inspect", "Terrain", "Herbivores", "Carnivores", "Bulldoze" }, slots, std.enums.values(Tool)) |label, slot, item| {
        try c.control(slot, label, .{ .wild_tool = item }, item == active);
    }
}

fn card(c: Canvas, s: *const Sim, entry: Entry, center: f32, above: f32) !void {
    const data = s.catalog.?.data();
    var buf: [384]u8 = undefined;
    const free = entry.action == .reserve or entry.action.select.kind == .building;
    const hint = try entry.hint(s, &buf);
    var rest = hint;
    const lead: f32 = if (free) 69 else 43;
    var h = lead + 6;
    while (rest.len > 0) {
        _ = dev.wrap(c, &rest, 300, 9.25);
        h += 19;
    }
    h = @max(128, h);
    const x = std.math.clamp(center - 220, 8, c.width - 448);
    const y = @max(8, above - h - 8);
    const used = c.ui.used;
    try c.plate(x, y, 440, h);
    // The hover card is transparent to pointer events.
    c.ui.used = used;
    var id: [136]u8 = undefined;
    try c.picture(x + 8, y + (h - 112) / 2, 112, try entry.icon(data, &id));
    try c.titleLine(x + 132, y + 13, 300, entry.name, 12, dev.teal);
    if (free) {
        try dev.chip(c, x + 132, y + 36, 44, "Free", dev.teal);
        if (entry.action == .select) {
            const b = data.buildingById(entry.picture).?;
            const dist = @import("preferences.zig").steppedDistance;
            var d1: [48]u8 = undefined;
            var d2: [48]u8 = undefined;
            const cell = data.settings.cell;
            const unit = c.ui.settings.dist_unit;
            const size = try print(&id, "{s} x {s}", .{ dist(&d1, cell * f(b.size[0]), unit, 1), dist(&d2, cell * f(b.size[1]), unit, 1) });
            try dev.chip(c, x + 182, y + 36, c.bodyWidth(size, 9) + 16, size, dev.ink);
        }
    }
    var top = y + lead;
    rest = hint;
    while (rest.len > 0) : (top += 19) {
        const line = dev.wrap(c, &rest, 300, 9.25);
        try dev.line(c, x + 132, top, 300, line, 9.25, dev.ink);
    }
}

pub fn draw(c: Canvas, info: hud.Info, s: *Sim, tools: ?*const Tools) !void {
    const st = &c.ui.range;
    try toolbar(c, st.shelf);
    if (st.shelf == .inspect) return;
    const data = s.catalog.?.data();
    const selection = palette.current(info.editing, tools);
    var storage: [258]Entry = undefined;
    const entries = items(&storage, st.shelf, data);
    if (entries.len == 0) return;

    const room = @max(364, c.width - 528);
    var caption: [160]u8 = undefined;
    var boxes: [storage.len]clay.Rect = undefined;
    var widths: [storage.len]f32 = undefined;
    var used: f32 = 0;
    for (entries, 0..) |*entry, i| {
        entry.width = if (st.shelf == .terrain) palette.terrainWidth(room, entries.len) else @min(room, @max(92, @ceil(c.bodyWidth(try entry.caption(c, &caption), 9.25)) + 18));
        widths[i] = entry.width;
        used += entry.width + 6;
    }
    const rows = clay.wrap(.{ .w = room, .h = 0 }, 6, tile_height, widths[0..entries.len], 0, 0, boxes[0..entries.len]);
    const limit: usize = if (st.shelf == .terrain) 3 else @intFromFloat(@max(2, @floor((c.height / 2 - 60) / (tile_height + 6))));
    const visible = @min(limit, rows);
    const w = (if (rows == 1) used - 6 else room) + 16 + @as(f32, if (rows > visible) 16 else 0);
    const h = 10 + f(visible) * (tile_height + 6);
    const tray = clay.anchor(.{ .w = c.width, .h = c.height - 62 }, w, h, .center, .end);
    const x = tray.x;
    const y = tray.y;
    try c.plate(x, y, w, h);
    const first = if (rows > visible) try c.scrollbar(x + w - 20, y + 8, h - 16, visible, rows) else 0;
    _ = clay.wrap(.{ .x = x + 8, .y = y + 8, .w = if (rows == 1) used - 6 else room, .h = h - 16 }, 6, tile_height, widths[0..entries.len], first, visible, boxes[0..entries.len]);
    var hover: ?Entry = null;
    var center: f32 = 0;
    for (entries, 0..) |entry, i| {
        if (boxes[i].w == 0) continue;
        const left = boxes[i].x;
        const top = boxes[i].y;
        const hot = c.area(left, top, entry.width, tile_height, entry.action);
        const active = entry.selected(st, selection);
        try c.box(left, top, entry.width, tile_height, 3, dev.teal);
        if (!active) try c.box(left + 1, top + 1, entry.width - 2, tile_height - 2, 2, if (hot) 0xe6d6b2 else dev.bone);
        var id: [136]u8 = undefined;
        try c.picture(left + (entry.width - 60) / 2, top + 4, 60, try entry.icon(data, &id));
        try c.centered(left, top + 70, entry.width, try entry.caption(c, &caption), 9.25, if (active) dev.bone else dev.teal);
        if (hot) {
            hover = entry;
            center = left + entry.width / 2;
        }
    }
    var buf: [230]u8 = undefined;
    const note: Text = if (st.selected) |item|
        try print(&buf, "Release {s}: right-click on dry ground. {d} on the island.", .{ switch (item) {
            .goat => "a goat",
            .pig => "a pig",
            .dinosaur => item.name(s),
        }, item.count(s) })
    else if (info.editing) |sel|
        if (sel.feedback == .rejected)
            @import("estimate.zig").rejected(sel.feedback.rejected, sel.removal != null)
        else if (sel.removal) |v|
            try v.hint(s, &buf)
        else if (tools != null)
            "Right-click to place the feeder."
        else if (sel.plants) |p|
            try print(&buf, "{d} {s} marked. Hold to plant. Wheel changes size.", .{ p.count, if (p.count == 1) @as(Text, "tree") else "trees" })
        else if (sel.round) |stencil|
            try print(&buf, "{s}   •   Radius {d:.1} tiles. Hold to apply. Wheel changes size.", .{ sel.brush.title, stencil.radius() })
        else if (sel.disc()) |d|
            try print(&buf, "{s}   •   Radius {d} tiles. Hold to apply. Wheel changes size.", .{ sel.brush.title, d.radius })
        else if (sel.brush.tool == .rock)
            "Right-click to place a rock. Wheel changes size."
        else
            try print(&buf, "{s}   •   {d} cells   •   Right-drag to apply. The mouse wheel sets the size.", .{ sel.brush.title, sel.settings.area })
    else
        "";
    const above = if (note.len > 0) y - 42 else y;
    if (note.len > 0) {
        const nw = @min(c.width - 32, @ceil(c.bodyWidth(note, 9.25)) + 16);
        try c.plate((c.width - nw) / 2, above, nw, 36);
        try c.centered((c.width - nw) / 2, above + 13, nw, note, 9.25, dev.ink);
    }
    if (hover) |entry| try card(c, s, entry, center, above);
}
