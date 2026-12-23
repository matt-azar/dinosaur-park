//! Follow Hud._make_categories. One flyout can mix terrain and buildings.
const std = @import("std");
const bindings = @import("bindings.zig");
const clay = @import("clay.zig");
const print = std.fmt.bufPrint;
const edit = @import("../presentation/edit.zig");
const brushes = edit.brushes;
const Rock = @import("../world/edit_scenery.zig").Rock;
const Tools = @import("management/build_tools.zig").Tools;
const Data = @import("../integration/catalog.zig").Data;
const economy = @import("../game/economy/economy.zig");
const records = @import("../game/buildings/building_records.zig");
const Text = []const u8;

const teal = 0x1e4a48;
const jade = 0x3f7f6d;
const paper = 0xf3e7cb;
const sand = 0xd8c49a;
const ink = 0x2b231d;
const ochre = 0xc68a2e;
const madder = 0xa8432f;

const Brush = struct { name: Text, icon: Text, hint: Text, remove: bool = false };

fn terrain(i: usize) Brush {
    switch (brushes[i].extra) {
        .pond => return .{ .name = "Dig Pond", .icon = "g_pond", .hint = "Drag to dig below water level." },
        .grass => return .{ .name = "Grass", .icon = "g_grass", .hint = "Lay fresh turf on grazed patches." },
        .bulldoze => return .{ .name = "Bulldoze", .icon = "g_bulldoze", .hint = "Right-click to remove one lot. Drags protect buildings.", .remove = true },
        .log => return .{ .name = "Log", .icon = "log", .hint = "Place fallen trunks and dry branches." },
        else => {},
    }
    return switch (brushes[i].tool) {
        .path => .{ .name = "Path", .icon = "g_path", .hint = "Connect entrances and attractions." },
        .remove_path => .{ .name = "Lift path", .icon = "g_path", .hint = "Remove a piece of path.", .remove = true },
        .road => .{ .name = "Road", .icon = "g_road", .hint = "Give vehicles room to drive." },
        .remove_road => .{ .name = "Lift road", .icon = "g_road", .hint = "Remove a road section.", .remove = true },
        .track => .{ .name = "Tour Track", .icon = "g_track", .hint = "Lay a circuit for safari trucks." },
        .remove_track => .{ .name = "Lift track", .icon = "g_track", .hint = "Remove a section of tour track.", .remove = true },
        .bridge_foot => .{ .name = "Footbridge", .icon = "g_path", .hint = "Drag across water or over a road." },
        .bridge_road => .{ .name = "Road bridge", .icon = "g_road", .hint = "Span water between dry banks, 4 wide." },
        .bridge_track => .{ .name = "Tour bridge", .icon = "g_track", .hint = "Span water between dry banks, 2 wide." },
        .remove_bridge => .{ .name = "Lift bridge", .icon = "g_pond", .hint = "Pick one deck tile to lift the span.", .remove = true },
        .bollard => .{ .name = "Employees Only", .icon = "bollard", .hint = "Drag across a path to add or remove bollards." },
        .remove_bollard => .{ .name = "Lift bollard", .icon = "bollard", .hint = "Let guests use this path again.", .remove = true },
        .tree => .{ .name = "Trees", .icon = "tree", .hint = "Plant a tree on open ground." },
        .giant_tree => .{ .name = "Giant Trees", .icon = "tree_giant", .hint = "Leave room for the canopy." },
        .low_plant => .{ .name = "Low Plants", .icon = "low_plants", .hint = "Plant ferns and shrubs, also under trees." },
        .rock => .{ .name = "Rocks", .icon = "rock", .hint = "Place rocks on open ground or in water." },
        .clear => .{ .name = "Clear", .icon = "g_bulldoze", .hint = "Clear trees, plants and rocks.", .remove = true },
        .raise => .{ .name = "Raise", .icon = "g_raise", .hint = "Lift the ground under the marker." },
        .lower => .{ .name = "Lower", .icon = "g_lower", .hint = "Dig down to reach water." },
        .level => .{ .name = "Flatten", .icon = "g_flatten", .hint = "Match the first cell’s ground height." },
        .smooth => .{ .name = "Smooth", .icon = "g_flatten", .hint = "Soften sharp slopes." },
        .fence => .{ .name = "Fence", .icon = "fence", .hint = "Enclose an exhibit edge by edge." },
        .high_fence => .{ .name = "High-Security Fence", .icon = "fence_high", .hint = "Use a taller barrier for security." },
        .remove_fence => .{ .name = "Lift fence", .icon = "fence", .hint = "Open the marked edge.", .remove = true },
        .gate => .{ .name = "Gate", .icon = "gate", .hint = "Click a fence to add a gate, or a gate to lift it." },
        .open_gate => .{ .name = "Open gate", .icon = "gate", .hint = "Open the gate for people and vehicles." },
        .close_gate => .{ .name = "Close gate", .icon = "gate", .hint = "Close the gate. Animals stay inside either way." },
        .ungate => .{ .name = "Lift gate", .icon = "gate", .hint = "Return a manual gate to fence.", .remove = true },
    };
}

const Item = struct { name: Text, icon: Text, remove: bool = false };

fn item(data: ?*const Data, tools: ?*const Tools, i: usize, buf: *[72]u8) !Item {
    if (tools) |t| {
        if (t.mode == .hatch) {
            const sp = data.?.species[i];
            return .{ .name = sp.name, .icon = try print(buf, "dino_{s}", .{sp.id}) };
        }
        const b = data.?.buildings[t.choices[i]];
        return .{ .name = b.name, .icon = b.id };
    }
    const b = terrain(i);
    return .{ .name = b.name, .icon = b.icon, .remove = b.remove };
}

const tile_h = 104;

fn formatTileLabel(buf: []u8, name: Text, key: Text) Text {
    if (key.len == 0) return name;
    return print(buf, "{s} ({s})", .{ name, key }) catch name;
}

// 0.3.1's flyout Button (hud.gd _show_category): radius 3, em 14 label with
// its hotkey, 54 px icon (57 when no price line leaves 86 px total height).
fn tile(c: anytype, x: f32, y: f32, w: f32, h: f32, i: Choice, it: Item, label: Text, cost: u64, active: bool, locked: bool) !bool {
    const hud = @import("hud/hud.zig");
    const em14 = hud.Canvas.em(14);
    const hot = c.area(x, y, w, h, if (locked) .block else .{ .select = i });
    const fg: u32 = if (locked) 0x554b3f else if (active) paper else teal;
    const border: u32 = if (locked) 0xb9a77a else teal;
    const fill: u32 = if (locked) 0xe9dcc0 else if (active) teal else if (hot) 0xe6d6b2 else paper;
    try c.outlinedBox(x, y, w, h, 3, border, if (!active or locked) fill else null);
    const icon = for (@import("../viewer/atlas.zig").icons) |id| {
        if (std.mem.eql(u8, id, it.icon)) break id;
    } else "g_select";
    const side: f32 = if (cost == 0) (if (h <= 86) 57 else 60) else 54;
    try c.picture(x + (w - side) / 2, y + 4, side, icon);
    const name_base: f32 = if (cost == 0) (if (h <= 86) 78 else 88.5) else 75;
    try c.text(x + (w - c.bodyWidth(label, em14)) / 2, y + name_base - em14, label, em14, fg);
    if (cost != 0) {
        var money: [28]u8 = undefined;
        const price = hud.dollars(&money, @intCast(cost));
        try c.text(x + (w - c.bodyWidth(price, em14)) / 2, y + 96 - em14, price, em14, fg);
    }
    return hot;
}

fn landCost(data: *const Data, i: usize, sel: edit.Selection) u64 {
    const s = data.settings;
    if (brushes[i].extra == .grass) return s.cost_grass;
    return switch (brushes[i].tool) {
        .path => s.cost_path,
        .road => s.cost_road,
        .track => s.cost_track,
        .bridge_foot => s.cost_footbridge,
        .bridge_road => s.cost_road_bridge,
        .bridge_track => s.cost_track_bridge,
        .bollard => 150,
        .gate => 400,
        .tree => s.cost_tree,
        .giant_tree => s.cost_giant_tree,
        .low_plant => s.cost_low_plant,
        .fence => s.cost_fence,
        .high_fence => 3 * @as(u64, s.cost_fence),
        .rock => Rock.cost(sel.settings.size),
        .raise, .lower, .level => if (sel.settings.rectangular) s.cost_terrain else @import("../world/edit_sculpt.zig").cost(s.cost_terrain, sel.settings.radius),
        .smooth => s.cost_terrain,
        else => 0,
    };
}

fn landRate(data: ?*const Data, i: usize, sel: edit.Selection, buf: []u8) !Text {
    const d = data orelse return "Unpriced landscape edit";
    const rate = landCost(d, i, sel);
    const b = brushes[i];
    if (b.grading() and !sel.settings.rectangular) return print(buf, "${d} per brush step", .{rate});
    if (b.extra == .grass) return print(buf, "${d} per worn patch", .{rate});
    switch (b.tool) {
        .gate => return "$400   •   High fence $1200",
        .high_fence => return print(buf, "${d} new   •   ${d} to upgrade", .{ rate, 2 * @as(u64, d.settings.cost_fence) }),
        .raise, .smooth, .lower, .level => return print(buf, "${d} per changed corner", .{rate}),
        else => {},
    }
    if (rate == 0) return "No charge";
    if (b.bridge()) return print(buf, "${d} per deck cell", .{rate});
    if (b.edge) return print(buf, "${d} per section", .{rate});
    if (b.width == 1) return print(buf, "${d} per cell", .{rate});
    return print(buf, "${d} per cell   •   {d} × {d} cells", .{ rate, b.width, b.width });
}

fn card(c: anytype, x: f32, y: f32, world: anytype, tools: ?*const Tools, info: anytype, choice: Choice) !void {
    const data = if (world.catalog) |*cat| cat.data() else null;
    var id: [72]u8 = undefined;
    const it = try choice.itemFor(data, tools, &id);
    var row: [152]u8 = undefined;
    var hint: [192]u8 = undefined;
    var price: Text = undefined;
    var detail: Text = undefined;
    const i = choice.index;
    if (tools) |t| {
        const d = data.?;
        if (choice.kind == .egg) {
            const s = d.species[i];
            price = if (world.buildings.waiting[i] > 0) "Ready for release" else try print(&row, "${d}   •   ${d} daily upkeep", .{ s.cost, s.upkeep });
            detail = try print(&hint, "{s}   •   Group of {d}–{d}", .{ if (s.diet == .herbivore) @as(Text, "Herbivore") else "Carnivore", s.social[0], s.social[1] });
        } else {
            const b = &d.buildings[t.choices[i]];
            var upkeep: u64 = b.upkeep;
            if (choice.second) upkeep = d.settings.second_entrance_upkeep;
            if (b.kind == .dome) {
                if (d.buildingById("dome_entrance")) |door| upkeep += door.upkeep;
            }
            const cost = if (choice.isGate(t, d)) if (choice.second) d.settings.second_entrance_cost else 0 else economy.buildCost(d, &world.buildings, t.choices[i]);
            const dims = @import("../game/buildings/building_site.zig").dimensions(b, if (i == t.index) t.turn else 0);
            var per: [40]u8 = undefined;
            const trade = if (choice.second) null else try @import("../game/visitors/visitor_books.zig").tradeCost(b, &per);
            price = if (trade) |t2| (if (upkeep == 0)
                try print(&row, "${d}   •   {s}   •   {d} × {d} cells", .{ cost, t2, dims[0], dims[1] })
            else
                try print(&row, "${d}   •   ${d}/day + {s}   •   {d} × {d} cells", .{ cost, upkeep, t2, dims[0], dims[1] })) else try print(&row, "${d}   •   ${d}/day   •   {d} × {d} cells", .{ cost, upkeep, dims[0], dims[1] });
            detail = if (choice.second) "A second Welcome Center brings twice as many guests." else b.desc;
        }
    } else {
        price = try landRate(data, i, info.editing.?, &row);
        detail = terrain(i).hint;
    }
    var why: [180]u8 = undefined;
    const problem = blocked(world, choice, tools, &why);
    if (problem) |text| detail = text;
    // A hover never covers a different row of the flyout.
    const hud = @import("hud/hud.zig");
    const em14 = hud.Canvas.em(14);
    try c.plate(x, y, 336, 111);
    try c.picture(x + 6, y + 10, 90, it.icon);
    const key = shortcut(choice, &c.ui.settings.shortcuts);
    var legend: [120]u8 = undefined;
    const title = if (key.len == 0) it.name else try print(&legend, "{s}  ({s})", .{ it.name, key });
    try c.titleLine(x + 101, y + 10, 226, title, 18.0 * 34.0 / 48.0, teal);
    try c.centered(x + 97, y + 35, 236, price, em14, ink);
    var rest = detail;
    for (0..3) |line| {
        if (rest.len == 0) break;
        const shown = if (line == 2) rest else c.wrap(&rest, 221, em14);
        try c.line(x + 101, y + 53 + 17 * @as(f32, @floatFromInt(line)), 221, shown, em14, if (problem != null) madder else ink);
    }
}

fn blocked(world: anytype, choice: Choice, tools: ?*const Tools, buf: []u8) ?Text {
    const data = if (world.catalog) |*cat| cat.data() else return null;
    const kind = choice.index;
    if (choice.kind == .egg) {
        if (world.buildings.waiting[kind] > 0) return null;
        _ = @import("../game/buildings/construction.zig").incubator(world, data.species[kind].id) catch |err| return @import("management/development.zig").reason(err);
        return null;
    }
    const id = if (choice.kind == .land) (if (brushes[kind].tool == .bridge_track) @as(Text, "track") else @tagName(brushes[kind].tool)) else data.buildings[tools.?.choices[kind]].id;
    if (world.research) |*state| {
        if (state.required(data, id)) |tech| return print(buf, "Develop {s} in Engineering first.", .{data.tech[tech].name}) catch "Engineering required";
    }
    if (choice.kind == .building) {
        const build = @import("../game/buildings/construction.zig");
        const index = tools.?.choices[kind];
        if (data.buildings[index].kind == .entrance) {
            const gates = world.buildings.count(data, .entrance, records.never);
            if (choice.second and gates == 0) return "Build the main entrance first.";
            if (gates > @as(usize, @intFromBool(choice.second))) return "Move this entrance to a new site.";
        }
        build.available(world, index) catch |err| {
            if (err == error.InsufficientFunds and data.buildings[index].kind == .dome and world.buildings.count(data, .dome, records.never) != 0) {
                const door = records.typeIndex(data, "dome_entrance") catch return @import("management/development.zig").reason(err);
                build.available(world, door) catch |why| return @import("management/development.zig").reason(why);
                return null;
            }
            return @import("management/development.zig").reason(err);
        };
    }
    return null;
}

fn message(info: anytype, buf: []u8) !Text {
    const sel = info.editing.?;
    switch (sel.feedback) {
        .rejected => |reason| {
            if (sel.brush.extra == .bulldoze and std.mem.eql(u8, reason, "NoChange"))
                return "Nothing cleared. Dragging leaves buildings intact.";
            return @import("management/estimate.zig").rejected(reason, sel.removal != null or (info.building != null and info.building.?.mode == .demolish));
        },
        .applied => {
            if (info.building) |p| {
                if (p.due) |due| {
                    if (due > info.tick) return print(buf, "{s}   •   {d} s remaining", .{ if (p.mode == .hatch) @as(Text, "Incubating") else "Building", (due - info.tick + 14) / 15 });
                }
            }
            return "Applied";
        },
        .ready => {},
    }
    if (info.building) |p| return switch (p.mode) {
        .door => "Right-click beside a path to place the dome entrance first.",
        .hatch => "Right-click clear ground in an exhibit.",
        .move => "Right-click the new site to move here.",
        .demolish => "Confirm removal of the marked building.",
        .build => if (p.existing != null) "Right-click this dome to add the entrance." else if (p.door != null) "Place the dome or click one within 30 tiles." else if (p.garden) "Right-click to build. Wheel changes garden size." else if (p.themed) "Right-click to build. Wheel changes style. Ctrl + wheel zooms." else "Right-click to build. The arrow marks the front.",
    };
    if (sel.plants) |*p| return print(buf, "{d} {s} marked. {s}", .{ p.count, sel.brush.crop(p.count), if (p.limited) @as(Text, "Limited by cash.") else "Hold to plant. Wheel changes size." });
    if (sel.round) |st| return if (st.mode == .level) try print(buf, "Hold to flatten to {d:.2} m. Wheel changes size.", .{st.target}) else if (st.mode == .pond) "Hold right to dig until you see water. Wheel changes size." else "Hold right to paint. Wheel changes size.";
    if (sel.drag != null and sel.route != null) {
        const r = sel.route.?;
        const length = @max(r.x, r.to_x) - @min(r.x, r.to_x) + @max(r.z, r.to_z) - @min(r.z, r.to_z) + 1;
        return print(buf, "{s}   •   {d} long, {d} wide", .{ if (r.x != r.to_x and r.z != r.to_z) @as(Text, "Corner") else "Straight", length, r.width });
    }
    if (sel.brush.extra == .grass) return "Hold to lay fresh turf. Wheel changes size.";
    if (sel.brush.extra == .bulldoze and sel.removal == null) return if (sel.settings.paint > 0 or sel.drag != null)
        "Clear the area and leave buildings intact."
    else
        "Right-click a fence or lot. Drag to clear around buildings.";
    if (sel.drag) |a| {
        if (sel.brush.edge) return print(buf, "Release to apply   •   {d} sections", .{a.length});
        return print(buf, "Release to apply   •   {d} × {d} cells", .{ a.width, a.depth });
    }
    switch (sel.brush.tool) {
        .rock => return if (sel.brush.extra == .log) "Right-drag to place dead wood. Wheel changes size." else "Right-drag to place rocks. Wheel changes size.",
        .gate => return if (sel.lifting()) "Right-click to lift the gate and keep the fence." else "Right-click a fence to add a two-panel gate.",
        .bollard => return if (sel.lifting()) "Right-drag to lift bollards." else "Right-drag to restrict paths to staff.",
        .path, .road, .track => return "Right-drag to build. Routes run east–west first.",
        else => {},
    }
    if (sel.draggable()) return if (sel.brush.sizing() == .area)
        "Right-click to apply or right-drag a rectangle."
    else
        "Right-click to apply or right-drag a line.";
    return if (sel.brush.edge) "Switch axes to align. Right-click to apply." else "Right-click the ground to apply.";
}

pub const Group = enum { inspect, terrain, paths, roads, amenities, attractions, operations, staff, bulldoze, hatch };
pub const Choice = struct {
    kind: enum { land, building, egg },
    index: usize,
    second: bool = false,

    pub fn isGate(self: Choice, tools: *const Tools, data: *const Data) bool {
        return self.kind == .building and data.buildings[tools.choices[self.index]].kind == .entrance;
    }

    fn itemFor(self: Choice, data: ?*const Data, tools: ?*const Tools, buf: *[72]u8) !Item {
        var it = try item(data, if (self.kind == .land) null else tools, self.index, buf);
        if (self.kind == .building and self.isGate(tools.?, data.?))
            it.name = if (self.second) "Second Entrance" else "Park Entrance";
        return it;
    }

    pub fn locked(self: Choice, world: anytype, tools: ?*const Tools) bool {
        if (self.second and world.buildings.count(world.catalog.?.data(), .entrance, records.never) == 0) return true;
        if (world.research) |*state| {
            const data = world.catalog.?.data();
            const id = switch (self.kind) {
                .land => @tagName(brushes[self.index].tool),
                .building => data.buildings[tools.?.choices[self.index]].id,
                .egg => return false,
            };
            if (state.required(data, id) != null) return true;
        }
        return false;
    }

    pub fn group(self: Choice, data: ?*const Data, tools: ?*const Tools) Group {
        return switch (self.kind) {
            .egg => .hatch,
            .land => if (brushes[self.index].extra == .grass) .terrain else switch (brushes[self.index].tool) {
                .path, .bridge_foot, .bollard, .fence, .high_fence, .gate, .open_gate, .close_gate => .paths,
                .road, .bridge_road => .roads,
                .track, .bridge_track => .attractions,
                .remove_road, .remove_path, .remove_track, .clear, .remove_fence, .remove_bollard, .remove_bridge, .ungate => .bulldoze,
                else => .terrain,
            },
            .building => switch (data.?.buildings[tools.?.choices[self.index]].kind) {
                .shop, .rest, .play, .decor, .shelter, .resort => .amenities,
                .viewing, .tower, .dome, .attraction, .tour, .lookout => .attractions,
                .bus_stop, .bus_depot => .roads,
                .ranger, .cleaning, .maintenance, .landscaping, .guest_services, .security, .clinic, .helipad, .lodge => .staff,
                else => .operations,
            },
        };
    }
};

pub fn current(sel: ?edit.Selection, tools: ?*const Tools) ?Choice {
    const selection = sel orelse return null;
    if (tools) |t| return if (t.mode == .hatch) .{ .kind = .egg, .index = t.species } else .{ .kind = .building, .index = t.index, .second = t.second };
    for (brushes, 0..) |b, i| if (b.tool == selection.brush.tool and b.extra == selection.brush.extra) return .{ .kind = .land, .index = i };
    unreachable;
}

pub fn extraChoice(extra: edit.Extra) Choice {
    for (brushes, 0..) |b, i| if (b.extra == extra) return .{ .kind = .land, .index = i };
    unreachable;
}
pub fn findTool(tool: @TypeOf(brushes[0].tool)) Choice {
    for (brushes, 0..) |b, i| if (b.tool == tool and b.extra == .regular) return .{ .kind = .land, .index = i };
    unreachable;
}
// Shortcuts shown on the build cards and the commands that actually
// select the tools share one table. The viewer passes the canonical
// key after resolving the player's bindings for the current mode.
const ToolKey = struct { action: bindings.Id, choice: Choice };
const tool_keys = [_]ToolKey{
    .{ .action = .tool_path, .choice = findTool(.path) },
    .{ .action = .tool_road, .choice = findTool(.road) },
    .{ .action = .tool_fence, .choice = findTool(.fence) },
    .{ .action = .tool_high, .choice = findTool(.high_fence) },
    .{ .action = .tool_track, .choice = findTool(.track) },
    .{ .action = .tool_tree, .choice = findTool(.tree) },
    .{ .action = .tool_rock, .choice = findTool(.rock) },
    .{ .action = .tool_raise, .choice = findTool(.raise) },
    .{ .action = .tool_lower, .choice = findTool(.lower) },
    .{ .action = .tool_flatten, .choice = findTool(.level) },
    .{ .action = .tool_pond, .choice = extraChoice(.pond) },
    .{ .action = .tool_bulldoze, .choice = extraChoice(.bulldoze) },
};

pub fn byShortcut(code: u32) ?Choice {
    for (tool_keys) |row| if (bindings.catalog.get(row.action).defaults[0] == code) return row.choice;
    return null;
}

pub fn shortcut(choice: Choice, keys: *const bindings.Set) Text {
    for (tool_keys) |row| if (std.meta.eql(row.choice, choice)) return keys.label(row.action);
    return "";
}

pub const List = struct {
    items: [brushes.len + 513]Choice = undefined,
    len: usize = 0,

    fn append(self: *List, item_choice: Choice) void {
        self.items[self.len] = item_choice;
        self.len += 1;
    }

    pub fn collect(self: *List, data: ?*const Data, tools: ?*const Tools, group: Group) void {
        self.len = 0;
        if (group == .hatch) {
            for (0..data.?.species.len) |i| self.append(.{ .kind = .egg, .index = i });
            return;
        }
        const order = [_]@TypeOf(brushes[0].tool){ .raise, .lower, .level, .tree, .giant_tree, .low_plant, .rock, .path, .bollard, .fence, .high_fence, .gate, .road, .track };
        if (group != .attractions) self.land(&order, group);
        if (tools) |t| {
            // Startup shortcuts have their own order. The flyouts follow
            // the building catalog as in Hud._make_categories.
            var indices: [512]?u16 = @splat(null);
            for (t.choices[0..t.count], 0..) |kind, i| indices[kind] = @intCast(i);
            var has_entrance = false;
            for (indices[0..data.?.buildings.len]) |idx| {
                const i = idx orelse continue;
                const choice = Choice{ .kind = .building, .index = i };
                if (choice.group(data, t) != group) continue;
                self.append(choice);
                if (!has_entrance and choice.isGate(t, data.?)) {
                    self.append(.{ .kind = .building, .index = i, .second = true });
                    has_entrance = true;
                }
            }
        }
        if (group == .attractions) self.land(&order, group);
    }

    fn land(self: *List, order: []const @TypeOf(brushes[0].tool), group: Group) void {
        if (group == .bulldoze) self.append(extraChoice(.bulldoze));
        for (order) |tool| {
            for (brushes, 0..) |b, i| {
                if (b.extra != .regular or b.tool != tool) continue;
                if (group == .terrain and tool == .tree) {
                    self.append(extraChoice(.pond));
                    self.append(extraChoice(.grass));
                }
                const choice = Choice{ .kind = .land, .index = i };
                if (choice.group(null, null) == group) self.append(choice);
                if (group == .terrain and tool == .rock) {
                    self.append(extraChoice(.log));
                }
                break;
            }
        }
    }
};

// Prefer equal rows to leaving one brush alone below a full row.
// The smallest width fits the 60px illustration and two gutters.
pub fn terrainWidth(room: f32, count: usize) f32 {
    const capacity: usize = @intFromFloat(@max(1, @floor((room + 6) / 78)));
    const rows = std.math.divCeil(usize, count, capacity) catch unreachable;
    const columns = std.math.divCeil(usize, count, rows) catch unreachable;
    return @min(98, @floor((room + 6) / @as(f32, @floatFromInt(columns))) - 6);
}

test "Clay terrain brushes use one strip or balanced rows" {
    for ([_]f32{ 364, 380, 575, 640, 760, 1152 }) |room| {
        const widths: [8]f32 = @splat(terrainWidth(room, 8));
        var boxes: [8]clay.Rect = undefined;
        const n = clay.wrap(.{ .w = room, .h = 230 }, 6, tile_h, &widths, 0, 2, &boxes);
        try std.testing.expectEqual(@as(usize, if (room >= 618) 1 else 2), n);
        try std.testing.expectEqual(boxes[6].y, boxes[7].y);
        for (boxes) |r| try std.testing.expect(r.w >= 72 and r.x >= 0 and r.x + r.w <= room);
    }
}

const tab_names = [_]Text{ "Inspect", "Terrain", "Paths", "Roads", "Amenities", "Attractions", "Operations", "Staff", "Bulldoze" };

/// The categories' row. 0.3.1 centers it on the screen and shifts it
/// left only as far as the corner tools (158 px) require.
pub fn tabBar(c: anytype, widths: *[tab_names.len]f32) clay.Rect {
    var total: f32 = 16 + 4 * (tab_names.len - 1);
    for (tab_names, widths) |name, *w| {
        w.* = @import("hud/hud.zig").Canvas.labelWidth(name, @import("hud/hud.zig").Canvas.button_size) + 18;
        total += w.*;
    }
    const half = total / 2;
    const center = @min(c.width / 2, @max(c.width - 158 - 18 - half, half + 10));
    return .{ .x = center - half, .y = c.height - 10 - 46, .w = total, .h = 46 };
}

fn tabs(c: anytype, active: Group, can_build: bool) !void {
    var widths: [tab_names.len]f32 = undefined;
    const bar = tabBar(c, &widths);
    try c.plate(bar.x, bar.y, bar.w, bar.h);
    var cells: [tab_names.len]clay.Rect = undefined;
    clay.row(bar.inset(8, 8), 4, &widths, &cells);
    for (tab_names, cells, 0..) |name, slot, i| {
        const category: Group = @fromBackingInt(@intCast(i));
        if (!can_build and (category == .amenities or category == .operations or category == .staff)) {
            // 0.3.1's disabled button: cream plaster with a khaki edge.
            try c.outlinedBox(slot.x, slot.y, slot.w, slot.h, 3, 0xb9a77a, 0xe9dcc0);
            try c.buttonLabel(slot.x, slot.y, slot.w, slot.h, name, 0x554b3f);
        } else try c.control(slot, name, .{ .category = category }, active == category);
    }
}

test "construction tabs keep every caption between the screen edge and navigation" {
    const hud = @import("hud/hud.zig");
    const t = std.testing;
    var ui = hud.Ui{};
    var mesh = @import("../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    for ([_]f32{ 900, 1024, 1440 }) |width| {
        const c = hud.Canvas{ .ui = &ui, .mesh = &mesh, .width = width, .height = 580 };
        ui.used = 0;
        mesh.clear();
        try tabs(c, .inspect, true);
        var end: f32 = 0;
        for (tab_names, ui.hits[1..ui.used]) |name, hit| {
            const rect = hit.rect;
            try t.expect(rect.x >= end);
            try t.expect(c.bodyWidth(name, hud.Canvas.button_size) <= rect.w - 4);
            end = rect.x + rect.w;
        }
        try t.expect(end <= width - 174);
    }
}

pub fn draw(c: anytype, info: anytype, world: anytype, tools: ?*const Tools) !void {
    const data = if (world.catalog) |*cat| cat.data() else null;
    const choice = current(info.editing, tools) orelse return tabs(c, .inspect, info.can_build);
    const sel = info.editing.?;
    const holding = tools != null and tools.?.selected != null;
    const group = if (holding) .inspect else choice.group(data, tools);
    try tabs(c, group, info.can_build);
    const choices = if (data != null and tools == null and (group == .roads or group == .attractions)) Tools.init(data.?) else null;
    const catalog = if (tools) |t| t else if (choices) |*t| t else null;
    var list = List{};
    if (!holding and !(tools != null and tools.?.release_only)) list.collect(data, catalog, group);
    const hud = @import("hud/hud.zig");
    const em14 = hud.Canvas.em(14);
    const em15 = hud.Canvas.button_size;
    var top = c.height - 62;
    if (list.len != 0) {
        const margin = if (c.ui.settings.minimap) @max(260, @import("hud/overlay.zig").bounds(c, true).side + 56) else 260;
        const room = @max(364, c.width - 2 * margin);
        var widths: [brushes.len + 513]f32 = undefined;
        var costs: [brushes.len + 513]u64 = undefined;
        var row_of: [brushes.len + 513]usize = undefined;
        var x_of: [brushes.len + 513]f32 = undefined;
        var used: f32 = 0;
        var has_cost = false;
        for (list.items[0..list.len], 0..) |entry, i| {
            var id: [72]u8 = undefined;
            var label_buf: [104]u8 = undefined;
            const it = try entry.itemFor(data, catalog, &id);
            const key = shortcut(entry, &c.ui.settings.shortcuts);
            const label = formatTileLabel(&label_buf, it.name, key);
            const w = if (group == .terrain and room < 618) terrainWidth(room, list.len) else @min(room, @max(92, hud.Canvas.labelWidth(label, em14) + 18));
            widths[i] = w;
            used += w + 6;
            const cost = if (data) |d| switch (entry.kind) {
                .land => landCost(d, entry.index, sel),
                .building => if (entry.isGate(catalog.?, d)) if (entry.second) d.settings.second_entrance_cost else 0 else economy.buildCost(d, &world.buildings, catalog.?.choices[entry.index]),
                .egg => if (world.buildings.waiting[entry.index] > 0) 0 else d.species[entry.index].cost,
            } else 0;
            costs[i] = cost;
            if (cost != 0) has_cost = true;
        }
        const th: f32 = if (has_cost) tile_h else 86;
        // 0.3.1's HFlowContainer left-aligns each row inside `room` when wrapped.
        var count: usize = 0;
        var run: f32 = 0;
        for (widths[0..list.len], 0..) |w, i| {
            if (run > 0 and run + 6 + w > room) {
                count += 1;
                run = 0;
            }
            row_of[i] = count;
            x_of[i] = if (run == 0) 0 else run + 6;
            run = x_of[i] + w;
        }
        count += 1;
        const max_rows: usize = @max(@as(usize, if (group == .terrain) 2 else 1), @as(usize, @intFromFloat(@max(0, c.height / 2 - 125) / (th + 6))));
        const visible = @min(count, max_rows);
        const content = if (count > 1) room else @min(used - 6, room);
        const width = content + 16 + @as(f32, if (count > visible) 16 else 0);
        const height = 16 + @as(f32, @floatFromInt(visible)) * th + @as(f32, @floatFromInt(visible -| 1)) * 6;
        const sheet = clay.anchor(.{ .w = c.width, .h = top }, width, height, .center, .end);
        top = sheet.y;
        try c.plate(sheet.x, top, width, height);
        const first = if (count > visible) try c.scrollbar(sheet.x + width - 20, top + 8, height - 16, visible, count) else 0;
        var hover: ?usize = null;
        var middle: f32 = 0;
        for (list.items[0..list.len], 0..) |entry, i| {
            if (row_of[i] < first or row_of[i] >= first + visible) continue;
            const left = sheet.x + 8 + x_of[i];
            const y = top + 8 + @as(f32, @floatFromInt(row_of[i] - first)) * (th + 6);
            var id: [72]u8 = undefined;
            var label_buf: [104]u8 = undefined;
            const it = try entry.itemFor(data, catalog, &id);
            const key = shortcut(entry, &c.ui.settings.shortcuts);
            const label = formatTileLabel(&label_buf, it.name, key);
            const locked = entry.locked(world, catalog);
            if (try tile(c, left, y, widths[i], th, entry, it, label, costs[i], std.meta.eql(entry, choice), locked)) {
                hover = i;
                middle = left + widths[i] / 2;
            }
        }
        if (hover) |i| {
            const entry = list.items[i];
            try card(c, std.math.clamp(middle - 168, 10, c.width - 346), top - 117, world, if (entry.kind == .land) null else catalog, info, entry);
            return;
        }
    }
    if (info.building) |p| if (p.themed and p.mode == .build) {
        const sw = hud.Canvas.labelWidth(p.food_theme.name(), em15) + 44;
        const sx = @floor((c.width - sw) / 2);
        try @import("management/menu_frame.zig").selectBox(c, sx, top - 36, sw, p.food_theme.name(), .{ .venue_style = p.food_theme.cycle(true) }, false);
        top -= 36;
    };
    var buf: [196]u8 = undefined;
    const why = if (holding) null else blocked(world, choice, tools, &buf);
    const preview = if (sel.feedback == .ready or sel.drag != null or sel.removal != null) info.estimate else null;
    const problem = if (preview) |q| q.reason else null;
    const removing = sel.removal != null or (info.building != null and info.building.?.mode == .demolish);
    const issue = if (problem) |err| @errorName(err) else if (sel.feedback == .rejected) sel.feedback.rejected else null;
    const notice = if (issue) |reason| sel.transportHint(reason) else null;
    const partial = if (preview) |q| q.warning else null;
    const estimate = @import("management/estimate.zig");
    var hint: Text = why orelse notice orelse if (problem) |err| estimate.reason(err, removing) else if (partial) |gap| estimate.routeWarning(gap) else try message(info, &buf);
    const warn = why != null or partial != null or (issue != null and notice == null);
    if (!warn and notice == null) {
        if (sel.removal) |target| hint = try target.hint(world, &buf);
        if (choice.kind == .egg and world.buildings.waiting[choice.index] > 0) hint = "Right-click in a fenced exhibit to release this hatchling.";
        if (preview != null) if (@import("../presentation/story_pact.zig").warning(world, info, tools)) |warning| {
            hint = warning;
        };
    }
    // One narrow hint, above the flyout, leaves the aim point clear.
    var money: [80]u8 = undefined;
    const price: Text = if (preview) |q| if (q.cost > 0) try q.caption(&money) else "" else "";
    const name = if (info.building) |p| if (choice.isGate(tools.?, data.?) and !holding) (if (choice.second) @as(Text, "Second Entrance") else "Park Entrance") else p.name else "";
    var line: [512]u8 = undefined;
    const text = print(&line, "{s}{s}{s}{s}{s}", .{ name, if (name.len != 0) @as(Text, "  ") else "", price, if (price.len != 0) @as(Text, "  ") else "", hint }) catch hint;
    // Keep the action beside the current price. Give it a stable width
    // as the cursor crosses a boundary or switches between brush shapes.
    const grading = tools == null and sel.brush.grading() and sel.brush.extra == .regular;
    const rock = tools == null and sel.brush.tool == .rock;
    const rotate = if (info.building) |p| switch (p.mode) {
        .build, .move, .door => true,
        .hatch, .demolish => false,
    } else rock;
    var action_text: [72]u8 = undefined;
    const key = c.ui.settings.label(if (grading) .brush_shape else .rotate);
    const caption: Text = if (grading) (if (sel.settings.rectangular) "Rectangle" else "Round") else if (rock) "Shape" else "Rotate";
    const button = if (key.len == 0) caption else try print(&action_text, "{s}  ({s})", .{ caption, key });
    const btn = if (grading or rotate)
        hud.Canvas.labelWidth(button, em15) + (if (grading) @max(0, hud.Canvas.labelWidth("Rectangle", em15) - hud.Canvas.labelWidth(caption, em15)) else 0) + 18
    else
        0;
    const room = @max(300, c.width - 36);
    const gap: u16 = if (btn > 0) 5 else 0;
    const width = @min(room - btn - @as(f32, @floatFromInt(gap)), hud.Canvas.labelWidth(text, em14) + 16);
    const y = top - 43;
    if (btn > 0) {
        var boxes: [2]clay.Rect = undefined;
        clay.flow(.{ .w = c.width, .h = 37, .y = y }, false, .center, .center, gap, &.{ width, btn }, 37, &boxes);
        try c.plate(boxes[0].x, y, width, 37);
        try c.text(boxes[0].x + (width - c.bodyWidth(text, em14)) / 2, y + 23 - em14, text, em14, if (warn or removing) madder else ink);
        try c.button(boxes[1].x, y + 3, boxes[1].w, 30, button, if (grading) .brush_shape else .rotate, false);
    } else {
        const hx = @floor((c.width - width) / 2);
        try c.plate(hx, y, width, 37);
        try c.text(hx + (width - c.bodyWidth(text, em14)) / 2, y + 23 - em14, text, em14, if (warn or removing) madder else ink);
    }
    if (info.building) |p| if (p.mode == .demolish) {
        try c.button((c.width - 136) / 2, y - 36, 136, 30, "Demolish", .apply, true);
    };
}
