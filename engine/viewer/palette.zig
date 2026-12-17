//! Follow Hud._make_categories. One flyout can mix terrain and buildings.
const std = @import("std");
const print = std.fmt.bufPrint;
const font = @import("font.zig");
const edit = @import("edit.zig");
const brushes = edit.brushes;
const Rock = @import("../edit_scenery.zig").Rock;
const Tools = @import("build_tools.zig").Tools;
const Data = @import("../catalog.zig").Data;
const economy = @import("../economy.zig");
const records = @import("../building_records.zig");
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
        .pond => return .{ .name = "Dig pond", .icon = "g_pond", .hint = "Drag to dig below water level." },
        .grass => return .{ .name = "New grass", .icon = "g_grass", .hint = "Lay fresh turf on grazed patches." },
        .bulldoze => return .{ .name = "Bulldoze", .icon = "g_bulldoze", .hint = "Right-click to remove one lot. Drags protect buildings.", .remove = true },
        else => {},
    }
    return switch (brushes[i].tool) {
        .path => .{ .name = "Path", .icon = "g_path", .hint = "Connect entrances and attractions." },
        .remove_path => .{ .name = "Lift path", .icon = "g_path", .hint = "Remove a piece of path.", .remove = true },
        .road => .{ .name = "Road", .icon = "g_road", .hint = "Give vehicles room to drive." },
        .remove_road => .{ .name = "Lift road", .icon = "g_road", .hint = "Remove a road section.", .remove = true },
        .track => .{ .name = "Tour track", .icon = "g_track", .hint = "Lay a circuit for safari trucks." },
        .remove_track => .{ .name = "Lift track", .icon = "g_track", .hint = "Remove a section of tour track.", .remove = true },
        .bridge_foot => .{ .name = "Footbridge", .icon = "g_path", .hint = "Drag across water or over a road." },
        .bridge_road => .{ .name = "Road bridge", .icon = "g_road", .hint = "Span water between dry banks, 4 wide." },
        .bridge_track => .{ .name = "Tour bridge", .icon = "g_track", .hint = "Span water between dry banks, 2 wide." },
        .remove_bridge => .{ .name = "Lift bridge", .icon = "g_pond", .hint = "Pick one deck tile to lift the span.", .remove = true },
        .bollard => .{ .name = "Employees Only", .icon = "bollard", .hint = "Drag across a path to add or remove bollards." },
        .remove_bollard => .{ .name = "Lift bollard", .icon = "bollard", .hint = "Let guests use this path again.", .remove = true },
        .tree => .{ .name = "Tree", .icon = "tree", .hint = "Plant a tree on open ground." },
        .giant_tree => .{ .name = "Giant tree", .icon = "tree_giant", .hint = "Leave room for the canopy." },
        .rock => .{ .name = "Rock", .icon = "rock", .hint = "Place rocks on open ground or in water." },
        .clear => .{ .name = "Clear", .icon = "g_bulldoze", .hint = "Clear trees and rocks.", .remove = true },
        .raise => .{ .name = "Raise", .icon = "g_raise", .hint = "Lift the ground under the marker." },
        .lower => .{ .name = "Lower", .icon = "g_lower", .hint = "Dig down to reach water." },
        .level => .{ .name = "Flatten", .icon = "g_flatten", .hint = "Match the first cell’s ground height." },
        .smooth => .{ .name = "Smooth", .icon = "g_flatten", .hint = "Soften sharp slopes." },
        .fence => .{ .name = "Fence", .icon = "fence", .hint = "Enclose an exhibit edge by edge." },
        .high_fence => .{ .name = "High fence", .icon = "fence_high", .hint = "Use a taller barrier for security." },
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

// Keep a readable size for custom names. Never split a UTF-8 character.
fn fit(buf: *[136]u8, name: Text, room: f32, size: f32, face: font.Face) Text {
    if (font.measure(name, size, face) <= room) return name;
    var end = @min(name.len, buf.len - 3);
    while (end != 0 and font.measure(name[0..end], size, face) > room - font.measure("…", size, face)) {
        end -= 1;
        while (end != 0 and (name[end] & 0xc0) == 0x80) end -= 1;
    }
    return print(buf, "{s}…", .{name[0..end]}) catch unreachable;
}

fn tile(c: anytype, x: f32, y: f32, i: Choice, it: Item, cost: u64, active: bool) !bool {
    const hot = c.area(x, y, 84, 94, .{ .select = i });
    const line: u32 = if (hot) ochre else if (active) teal else sand;
    try c.box(x, y, 84, 94, 7, line);
    try c.box(x + 2, y + 2, 80, 90, 5, if (hot) 0xfff2d6 else 0xe9dcc0);
    var known = false;
    for (@import("atlas.zig").icons) |id| {
        if (std.mem.eql(u8, id, it.icon)) {
            known = true;
            break;
        }
    }
    try c.picture(x + 16, y + 2, 52, if (known) it.icon else "g_select");
    if (it.remove) {
        try c.box(x + 59, y + 6, 18, 18, 9, madder);
        try c.rect(x + 63, y + 14, 10, 2, paper);
    }
    if (active) try c.box(x + 2, y + 55, 80, 37, 4, teal);
    var buf: [136]u8 = undefined;
    const label = if (std.mem.eql(u8, it.icon, "park_hq")) "Park HQ" else it.name;
    try c.centered(x + 2, y + 59, 80, fit(&buf, label, 74, 7, .sans), 10, if (active) paper else ink);
    var money: [28]u8 = undefined;
    try c.centered(x + 2, y + 75, 80, if (cost == 0) "Free" else @import("hud.zig").dollars(&money, @intCast(cost), 74), 10, if (active) paper else teal);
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
        .fence => s.cost_fence,
        .high_fence => 3 * @as(u64, s.cost_fence),
        .rock => Rock.cost(sel.settings.size),
        .raise, .lower, .level => if (sel.settings.rectangular) s.cost_terrain else @import("../edit_sculpt.zig").cost(s.cost_terrain, sel.settings.radius),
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

fn card(c: anytype, x: f32, y: f32, world: anytype, tools: ?*const Tools, info: anytype, i: usize, hover: bool) !void {
    const data = if (world.catalog) |*cat| cat.data() else null;
    var id: [72]u8 = undefined;
    const it = try item(data, tools, i, &id);
    var name = it.name;
    var row: [120]u8 = undefined;
    var hint: [120]u8 = undefined;
    var price: Text = undefined;
    var detail: Text = undefined;
    if (tools) |t| {
        const d = data.?;
        if (t.mode == .hatch) {
            const s = d.species[i];
            price = try print(&row, "${d}   •   ${d} daily upkeep", .{ s.cost, d.settings.dino_upkeep });
            detail = try print(&hint, "{s}   •   Group of {d}–{d}", .{ if (s.diet == .herbivore) @as(Text, "Herbivore") else "Carnivore", s.social[0], s.social[1] });
        } else {
            const b = &d.buildings[t.choices[i]];
            const preview = info.building;
            if (!hover and preview != null and (t.selected != null or preview.?.mode == .door)) {
                name = preview.?.name;
                price = try print(&row, "{s} ${d}", .{ switch (preview.?.mode) {
                    .door => @as(Text, "Combined cost"),
                    .move => @as(Text, "Move cost"),
                    else => @as(Text, "Refund"),
                }, preview.?.cost });
                detail = try print(&hint, "{d} × {d} cells", .{ preview.?.size[0], preview.?.size[1] });
                if (preview.?.mode == .door and world.buildings.count(d, .dome, records.never) != 0) {
                    price = try print(&row, "Entrance ${d}   •   With dome ${d}", .{ preview.?.cost, economy.buildCost(d, &world.buildings, t.choices[i]) });
                    detail = "Choose a new site or an existing dome.";
                }
            } else {
                const cost = economy.buildCost(d, &world.buildings, t.choices[i]);
                var upkeep: u64 = b.upkeep;
                if (b.kind == .entrance and world.buildings.count(d, .entrance, records.never) > 0) upkeep = d.settings.second_entrance_upkeep;
                if (b.kind == .dome) {
                    if (d.buildingById("dome_entrance")) |door| upkeep += door.upkeep;
                }
                const dims = @import("../building_site.zig").dimensions(b, if (i == t.index) t.turn else 0);
                price = try print(&row, "${d}   •   {d} × {d} cells", .{ cost, dims[0], dims[1] });
                detail = try print(&hint, "Upkeep  ${d} per day{s}", .{ upkeep, if (b.unique) @as(Text, "   •   One per park") else "" });
            }
        }
    } else {
        price = try landRate(data, i, info.editing.?, &row);
        detail = terrain(i).hint;
    }
    var why: [180]u8 = undefined;
    const choice = Choice{ .kind = if (tools) |t| if (t.mode == .hatch) .egg else .building else .land, .index = i };
    const problem = if (tools != null and tools.?.selected != null) null else blocked(world, choice, tools, &why);
    if (problem) |text| detail = text;
    try c.box(x, y, 292, 94, 7, if (hover) ochre else sand);
    try c.box(x + 1, y + 1, 290, 92, 6, 0xfff2d6);
    var short: [136]u8 = undefined;
    try c.title(x + 13, y + 11, fit(&short, name, 264, 16, .serif), 16, teal);
    try c.rect(x + 13, y + 36, 265, 1, sand);
    try c.centered(x + 8, y + 45, 276, price, 13, ink);
    try c.centered(x + 8, y + 69, 276, detail, 11, if (problem != null) madder else teal);
}

fn blocked(world: anytype, choice: Choice, tools: ?*const Tools, buf: []u8) ?Text {
    const data = if (world.catalog) |*cat| cat.data() else return null;
    const kind = choice.index;
    if (choice.kind == .egg) {
        if (world.buildings.waiting[kind] > 0) return null;
        _ = @import("../construction.zig").incubator(world, data.species[kind].id) catch |err| return @import("development.zig").reason(err);
        return null;
    }
    const id = if (choice.kind == .land) (if (brushes[kind].tool == .bridge_track) @as(Text, "track") else @tagName(brushes[kind].tool)) else data.buildings[tools.?.choices[kind]].id;
    if (world.research) |*state| {
        if (state.required(data, id)) |tech| return print(buf, "Develop {s} in Engineering first.", .{data.tech[tech].name}) catch "Engineering required";
    }
    if (choice.kind == .building) {
        const build = @import("../construction.zig");
        const index = tools.?.choices[kind];
        build.available(world, index) catch |err| {
            if (err == error.InsufficientFunds and data.buildings[index].kind == .dome and world.buildings.count(data, .dome, records.never) != 0) {
                const door = records.typeIndex(data, "dome_entrance") catch return @import("development.zig").reason(err);
                build.available(world, door) catch |why| return @import("development.zig").reason(why);
                return null;
            }
            return @import("development.zig").reason(err);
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
            var n: usize = 0;
            for (reason) |ch| {
                if (n + 2 > buf.len) break;
                if (n > 0 and std.ascii.isUpper(ch)) {
                    buf[n] = ' ';
                    n += 1;
                }
                buf[n] = if (n == 0) ch else std.ascii.toLower(ch);
                n += 1;
            }
            return buf[0..n];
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
        .door => "Place the entrance first, beside a path.",
        .hatch => "Right-click clear ground in an exhibit.",
        .move => "Right-click the new site to move here.",
        .demolish => "Confirm removal of the marked building.",
        .build => if (p.existing != null) "Right-click this dome to add the entrance." else if (p.door != null) "Place the dome or click one within 30 tiles." else if (p.garden) "Right-click to build. Wheel changes garden size." else if (p.model_kind != null) "Right-click to build. Wheel changes style. Ctrl + wheel zooms." else "Right-click to build. The arrow marks the front.",
    };
    if (sel.plants) |*p| return print(buf, "{d} {s} marked. Hold to plant. Wheel changes size.", .{ p.count, if (p.count == 1) @as(Text, "tree") else "trees" });
    if (sel.round) |st| return if (st.mode == .level) try print(buf, "Hold to flatten to {d:.2} m. Wheel changes size.", .{st.target}) else "Hold right button to paint. Wheel changes size.";
    if (sel.route) |r| {
        const length = @max(r.x, r.to_x) - @min(r.x, r.to_x) + @max(r.z, r.to_z) - @min(r.z, r.to_z) + 1;
        return print(buf, "{s}   •   {d} long, {d} wide", .{ if (r.x != r.to_x and r.z != r.to_z) @as(Text, "Corner") else "Straight", length, r.width });
    }
    if (sel.brush.extra == .bulldoze and sel.removal == null) return if (sel.settings.area > 1 or sel.drag != null)
        "Clear the area and leave buildings intact."
    else
        "Right-click a fence or lot. Drag to clear around buildings.";
    if (sel.drag) |a| {
        if (sel.brush.edge) return print(buf, "Release to apply   •   {d} sections", .{a.length});
        return print(buf, "Release to apply   •   {d} × {d} cells", .{ a.width, a.depth });
    }
    switch (sel.brush.tool) {
        .rock => return "Right-drag to place rocks. Wheel changes size.",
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

fn stepper(c: anytype, x: f32, y: f32, w: f32, label: Text, variant: bool) !void {
    try c.button(x, y, 29, 32, "-", if (variant) .{ .variant = -1 } else .{ .brush_size = -1 }, false);
    try c.centered(x + 29, y + 10, w - 58, label, 12, teal);
    try c.button(x + w - 29, y, 29, 32, "+", if (variant) .{ .variant = 1 } else .{ .brush_size = 1 }, false);
}

fn controls(c: anytype, x: f32, y: f32, sel: edit.Selection) !void {
    const b = sel.brush;
    const a = sel.action();
    const rotate = (b.edge and b.tool != .gate) or b.bridge();
    const step_height = sel.round == null and (b.tool == .raise or b.tool == .lower);
    const width: f32 = if (step_height) 118 else if (rotate) 120 else 148;
    if (rotate) try c.button(x + 258, y, 64, 32, if (sel.vertical) "Axis Z" else "Axis X", .rotate, false);
    var buf: [48]u8 = undefined;
    if (b.grading()) {
        try c.button(x + width + 8, y, 90, 32, if (sel.round == null) "Rectangle" else "Round", .brush_shape, sel.round != null);
        if (sel.round) |st| {
            try stepper(c, x, y, width, try print(&buf, "Radius {d:.2}", .{st.radius()}), false);
            return;
        }
    }
    var distance: [24]u8 = undefined;
    const size: ?Text = switch (b.sizing()) {
        .fixed => null,
        .grove => if (sel.settings.paint == 0) "One tree" else try print(&buf, "Radius {d}", .{sel.settings.paint}),
        .width => try print(&buf, "Width {d}", .{sel.settings.width}),
        .area => if (step_height) try print(&buf, "{d} × {d}", .{ sel.settings.area, sel.settings.area }) else try print(&buf, "{d} × {d} cells", .{ sel.settings.area, sel.settings.area }),
        .length => try print(&buf, "Run {d}", .{a.length}),
        .span => try print(&buf, "Span {d}", .{if (sel.vertical) a.depth else a.width}),
        .rock => try print(&buf, "{d}/{d}   {s}", .{ a.size + 1, Rock.sizes, @import("preferences.zig").length(&distance, Rock.width(a.size), c.ui.settings.dist_unit) }),
    };
    if (size) |label| try stepper(c, x, y, width, label, false);
    const secondary: ?Text = switch (b.tool) {
        .rock => if (sel.settings.shape == Rock.mixed) "Mixed shapes" else Rock.names[a.shape],
        .raise, .lower => try print(&buf, "{d} m", .{a.amount}),
        .smooth => try print(&buf, "{d}%", .{sel.settings.strength * 25}),
        .bridge_foot => try print(&buf, "Width {d}", .{sel.settings.lanes}),
        else => null,
    };
    if (secondary) |label| {
        if (step_height) {
            try stepper(c, x + width + 106, y, 102, label, true);
        } else try stepper(c, x + width + 9, y, width, label, true);
    }
}

pub const Group = enum { inspect, terrain, paths, roads, amenities, attractions, operations, staff, bulldoze, hatch };
pub const Choice = struct {
    kind: enum { land, building, egg },
    index: usize,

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
    if (tools) |t| return if (t.mode == .hatch) .{ .kind = .egg, .index = t.species } else .{ .kind = .building, .index = t.index };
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
pub const List = struct {
    items: [brushes.len + 512]Choice = undefined,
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
        // Follow the ordering of the shipping flyouts, keeping explicit
        // crossing and removal variants alongside their corresponding tool.
        const order = [_]@TypeOf(brushes[0].tool){
            .raise,       .lower,       .level,        .tree,           .giant_tree,   .rock,          .smooth,
            .path,        .bollard,     .fence,        .high_fence,     .gate,         .bridge_foot,   .open_gate,
            .close_gate,  .road,        .bridge_road,  .track,          .bridge_track, .clear,         .remove_fence,
            .remove_path, .remove_road, .remove_track, .remove_bollard, .ungate,       .remove_bridge,
        };
        if (group != .attractions) self.land(&order, group);
        if (tools) |t| {
            for (0..t.count) |i| {
                const choice = Choice{ .kind = .building, .index = i };
                if (choice.group(data, t) == group) self.append(choice);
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
                break;
            }
        }
    }
};

fn tabs(c: anytype, active: Group, can_build: bool) !void {
    const names = [_]Text{ "Inspect", "Terrain", "Paths", "Roads", "Amenities", "Attractions", "Operations", "Staff", "Bulldoze" };
    const widths = [_]f32{ 66, 65, 55, 55, 85, 91, 91, 50, 75 };
    const scale = @min(1, (c.width - 364) / 666);
    const w = 666 * scale;
    const x = @floor((c.width - w) * 0.5);
    const y = c.height - 57;
    try c.plate(x, y, w, 47);
    var left = x + 9 * scale;
    for (names, widths, 0..) |name, width, i| {
        const category: Group = @fromBackingInt(@intCast(i));
        if (!can_build and (category == .amenities or category == .operations or category == .staff)) {
            try c.centered(left, y + 18, width * scale, name, 11, 0x978c77);
        } else try c.button(left, y + 8, width * scale, 31, name, .{ .category = category }, active == category);
        left += (width + 3) * scale;
    }
}

fn kitchens(c: anytype, left: f32, top: f32, active: @import("../venue_design.zig").Style) !void {
    const venue = @import("../venue_design.zig");
    try c.plate(left, top, 522, 42);
    try c.centered(left + 6, top + 15, 70, "Kitchen", 12, teal);
    for ([_]venue.Style{ .juniper, .tidewater, .orchard }, 0..) |style, i| {
        const x = left + 78 + 147 * @as(f32, @floatFromInt(i));
        try c.button(x, top + 6, 142, 30, style.name(), .{ .venue_style = style }, active == style);
        try c.box(x + 32, top + 31, 78, 2, 1, if (active == style) sand else style.accent());
    }
}

pub fn draw(c: anytype, info: anytype, world: anytype, tools: ?*const Tools) !void {
    const data = if (world.catalog) |*cat| cat.data() else null;
    const choice = current(info.editing, tools) orelse return tabs(c, .inspect, info.can_build);
    const sel = info.editing.?;
    const group = choice.group(data, tools);
    try tabs(c, group, info.can_build);
    const choices = if (data != null and tools == null and (group == .roads or group == .attractions)) Tools.init(data.?) else null;
    const catalog = if (tools) |t| t else if (choices) |*t| t else null;
    var list = List{};
    list.collect(data, catalog, group);
    if (list.len == 0) return;
    var selected: usize = 0;
    for (list.items[0..list.len], 0..) |entry, i| {
        if (std.meta.eql(entry, choice)) selected = i;
    }
    const room = c.width - (if (c.ui.settings.labels) @as(f32, 346) else 260);
    const count: usize = @min(10, @as(usize, @intFromFloat((room - 18) / 90)));
    const first = selected / count * count;
    const last = @min(first + count, list.len);
    const width = @max(556, 16 + 90 * @as(f32, @floatFromInt(last - first)));
    const x = @floor(@min((c.width - width) * 0.5, c.width - width - 177));
    const y = c.height - 219;
    try c.plate(x, y, width, 158);
    const start = x + (width - 90 * @as(f32, @floatFromInt(last - first))) * 0.5;
    var hovered: ?Choice = null;
    for (list.items[first..last], 0..) |entry, i| {
        var id: [72]u8 = undefined;
        var it = try item(data, if (entry.kind == .land) null else catalog, entry.index, &id);
        if (entry.kind == .building and data.?.buildings[catalog.?.choices[entry.index]].kind == .entrance) {
            it.name = if (world.buildings.count(data.?, .entrance, records.never) == 0) "Park entrance" else "Second entrance";
        }
        const left = start + 3 + @as(f32, @floatFromInt(i)) * 90;
        const cost = if (data) |d| switch (entry.kind) {
            .land => landCost(d, entry.index, sel),
            .building => economy.buildCost(d, &world.buildings, catalog.?.choices[entry.index]),
            .egg => if (world.buildings.waiting[entry.index] > 0) 0 else d.species[entry.index].cost,
        } else 0;
        if (try tile(c, left, y + 10, entry, it, cost, first + i == selected)) hovered = entry;
        var why: [180]u8 = undefined;
        if (blocked(world, entry, catalog, &why) != null) {
            try c.box(left + 4, y + 14, 16, 16, 8, madder);
            try c.centered(left + 4, y + 16, 16, "!", 12, paper);
        }
    }
    if (hovered) |entry| try card(c, x + (width - 292) / 2, y - 101, world, if (entry.kind == .land) null else catalog, info, entry.index, true);
    if (hovered == null and info.building != null and (info.building.?.mode == .demolish or info.building.?.mode == .move or info.building.?.mode == .door))
        try card(c, x + (width - 292) / 2, y - 137, world, tools, info, choice.index, false);
    const row = y + 114;
    if (list.len > count) {
        try c.button(x + 12, row, 32, 32, "<", .{ .select = list.items[if (first == 0) (list.len - 1) / count * count else first - count] }, false);
        try c.button(x + 49, row, 32, 32, ">", .{ .select = list.items[if (last == list.len) 0 else last] }, false);
    }
    const left = x + 12 + (if (list.len > count) @as(f32, 80) else 0);
    if (tools) |t| {
        if (t.mode != .hatch and t.mode != .demolish) try c.button(left, row, 80, 32, "Rotate", .rotate, false);
        if (t.mode != .hatch and world.buildings.at(data.?, sel.x, sel.z) != null) {
            try c.button(left + 88, row, 71, 32, "Move", .move, false);
            try c.button(left + 166, row, 73, 32, "Remove", .remove, false);
        }
        try c.button(left + 245, row, 69, 32, "Landing", .landing, false);
    } else try controls(c, left, row, sel);
    const text: Text = if (info.building) |p| switch (p.mode) {
        .build => if (p.existing != null) "Connect" else "Build",
        .door => "Set entrance",
        .hatch => if (p.cost == 0) "Release" else "Incubate",
        .move => "Move here",
        .demolish => "Demolish",
    } else if (sel.removal) |target| switch (target) {
        .building => "Demolish",
        .fence => "Lift fence",
    } else "Apply";
    try c.button(x + width - 133, row, 82, 32, text, .apply, true);
    try c.button(x + width - 45, row, 32, 32, "X", .close, false);
    if (hovered == null) {
        var buf: [128]u8 = undefined;
        const holding = tools != null and tools.?.selected != null;
        const why = if (holding) null else blocked(world, choice, tools, &buf);
        const preview = if (sel.feedback == .ready or sel.drag != null or sel.removal != null) info.estimate else null;
        const problem = if (preview) |q| q.reason else null;
        const removing = sel.removal != null or (info.building != null and info.building.?.mode == .demolish);
        var hint: Text = why orelse if (problem) |err| @import("estimate.zig").reason(err, removing) else try message(info, &buf);
        if (why == null and problem == null and sel.feedback != .rejected) {
            if (sel.removal) |target| hint = try target.hint(world, &buf);
        }
        if (problem == null and why == null and choice.kind == .egg and world.buildings.waiting[choice.index] > 0 and sel.feedback != .rejected) hint = "Release in an exhibit. This hatchling is already paid for.";
        const warn = why != null or problem != null or sel.feedback == .rejected;
        const pact = if (!warn and preview != null) @import("story_pact.zig").warning(world, info, tools) else null;
        if (pact) |warning| hint = warning;
        const left_edge = x + (width - 522) / 2;
        if (tools) |t| if (t.themed(data.?)) try kitchens(c, left_edge, y - 79, t.food_theme);
        try c.box(left_edge, y - 34, 522, 31, 6, if (warn or removing) madder else if (pact != null) 0x87521e else teal);
        var offset: f32 = 0;
        if (preview) |quote| {
            if (sel.feedback != .rejected and (quote.cost > 0 or (problem == null and why == null))) {
                var money: [80]u8 = undefined;
                offset = if (quote.repairs > 0) 170 else if (quote.refund) 115 else 80;
                try c.centered(left_edge + 4, y - 25, offset - 8, try quote.caption(&money), 13, 0xffde9d);
                try c.box(left_edge + offset, y - 27, 1, 17, 0, sand);
            }
        }
        try c.centered(left_edge + offset + 5, y - 25, 512 - offset, hint, 12, paper);
    }
}
