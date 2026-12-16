//! A page of six field-guide illustrations. Hover changes only the
//! identification card. Applying always uses the selected tool.
const std = @import("std");
const print = std.fmt.bufPrint;
const font = @import("font.zig");
const edit = @import("edit.zig");
const brushes = edit.brushes;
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
const page_size = 6;

const Brush = struct { name: Text, icon: Text, hint: Text, remove: bool = false };

fn terrain(i: usize) Brush {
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
        .bollard => .{ .name = "Bollard", .icon = "bollard", .hint = "Restrict a path to staff." },
        .remove_bollard => .{ .name = "Lift bollard", .icon = "bollard", .hint = "Let guests use this path again.", .remove = true },
        .tree => .{ .name = "Tree", .icon = "tree", .hint = "Plant a tree on open ground." },
        .giant_tree => .{ .name = "Giant tree", .icon = "tree_giant", .hint = "Leave room for the canopy." },
        .rock => .{ .name = "Rock", .icon = "rock", .hint = "Place a rock on open ground." },
        .clear => .{ .name = "Clear", .icon = "g_bulldoze", .hint = "Clear trees and rocks.", .remove = true },
        .raise => .{ .name = "Raise", .icon = "g_raise", .hint = "Lift the ground under the marker." },
        .lower => .{ .name = "Lower", .icon = "g_lower", .hint = "Dig down to reach water." },
        .level => .{ .name = "Level", .icon = "g_flatten", .hint = "Match the first cell’s ground height." },
        .smooth => .{ .name = "Smooth", .icon = "g_flatten", .hint = "Soften sharp slopes." },
        .fence => .{ .name = "Fence", .icon = "fence", .hint = "Enclose an exhibit edge by edge." },
        .high_fence => .{ .name = "High fence", .icon = "fence_high", .hint = "Use a taller barrier for security." },
        .remove_fence => .{ .name = "Lift fence", .icon = "fence", .hint = "Open the marked edge.", .remove = true },
        .gate => .{ .name = "Gate", .icon = "gate", .hint = "Turn two matching fence sections into a gate." },
        .open_gate => .{ .name = "Open gate", .icon = "gate", .hint = "Let animals through the gate." },
        .close_gate => .{ .name = "Close gate", .icon = "gate", .hint = "Restore the animal barrier." },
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

fn tile(c: anytype, x: f32, y: f32, i: usize, it: Item, active: bool) !bool {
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
    try c.picture(x + 10, y + 4, 64, if (known) it.icon else "g_select");
    if (it.remove) {
        try c.box(x + 59, y + 6, 18, 18, 9, madder);
        try c.rect(x + 63, y + 14, 10, 2, paper);
    }
    if (active) try c.box(x + 2, y + 68, 80, 24, 4, teal);
    var buf: [136]u8 = undefined;
    try c.centered(x + 2, y + 74, 80, fit(&buf, it.name, 74, 9, .sans), 11, if (active) paper else ink);
    return hot;
}

fn landRate(data: ?*const Data, i: usize, sel: edit.Selection, buf: []u8) !Text {
    const s = if (data) |d| d.settings else return "Unpriced landscape edit";
    const b = brushes[i];
    const rate: u64 = switch (b.tool) {
        .path => s.cost_path,
        .road => s.cost_road,
        .track => s.cost_track,
        .bridge_foot => s.cost_footbridge,
        .bridge_road => s.cost_road_bridge,
        .bridge_track => s.cost_track_bridge,
        .bollard => 150,
        .gate => return "$400   •   High fence $1200",
        .tree => s.cost_tree,
        .giant_tree => s.cost_giant_tree,
        .fence => s.cost_fence,
        .high_fence => return print(buf, "${d} new   •   ${d} to upgrade", .{ 3 * @as(u64, s.cost_fence), 2 * @as(u64, s.cost_fence) }),
        .rock => 20 * (@as(u64, sel.settings.size) + 1),
        .raise, .smooth, .lower, .level => return print(buf, "${d} per changed corner", .{s.cost_terrain}),
        else => 0,
    };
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
            const preview = info.building.?;
            if (!hover and (t.selected != null or preview.mode == .door)) {
                name = preview.name;
                price = try print(&row, "{s} ${d}", .{ switch (preview.mode) {
                    .door => @as(Text, "Combined cost"),
                    .move => @as(Text, "Move cost"),
                    else => @as(Text, "Refund"),
                }, preview.cost });
                detail = try print(&hint, "{d} × {d} cells", .{ preview.size[0], preview.size[1] });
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
    try c.box(x, y, 292, 94, 7, if (hover) ochre else sand);
    try c.box(x + 1, y + 1, 290, 92, 6, 0xfff2d6);
    var short: [136]u8 = undefined;
    try c.title(x + 13, y + 11, fit(&short, name, 264, 16, .serif), 16, teal);
    try c.rect(x + 13, y + 36, 265, 1, sand);
    try c.centered(x + 8, y + 45, 276, price, 13, ink);
    try c.centered(x + 8, y + 69, 276, detail, 11, teal);
}

fn message(info: anytype, buf: []u8) !Text {
    const sel = info.editing.?;
    switch (sel.feedback) {
        .rejected => |reason| {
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
        .build => if (p.door != null) "Now place the viewing dome." else "Right-click to build. The arrow marks the front.",
    };
    if (sel.drag) |a| {
        if (sel.brush.edge) return print(buf, "Release to apply   •   {d} sections", .{a.length});
        return print(buf, "Release to apply   •   {d} × {d} cells", .{ a.width, a.depth });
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
    const rotate = b.edge or b.bridge();
    const width: f32 = if (rotate) 120 else 148;
    if (rotate) try c.button(x + 258, y, 64, 32, if (sel.vertical) "Axis Z" else "Axis X", .rotate, false);
    var buf: [48]u8 = undefined;
    const size: ?Text = switch (b.sizing()) {
        .fixed => null,
        .width => try print(&buf, "Width {d}", .{sel.settings.width}),
        .area => try print(&buf, "{d} × {d} cells", .{ sel.settings.area, sel.settings.area }),
        .length => try print(&buf, "Run {d}", .{a.length}),
        .span => try print(&buf, "Span {d}", .{if (sel.vertical) a.depth else a.width}),
        .rock => try print(&buf, "Size {d} / 8", .{a.size + 1}),
    };
    if (size) |label| try stepper(c, x, y, width, label, false);
    const secondary: ?Text = switch (b.tool) {
        .rock => ([_]Text{ "Boulder", "Slab", "Spire", "Outcrop", "Crag" })[a.shape],
        .raise, .lower => try print(&buf, "{d} m", .{a.amount}),
        .smooth => try print(&buf, "{d}%", .{sel.settings.strength * 25}),
        .bridge_foot => try print(&buf, "Width {d}", .{sel.settings.lanes}),
        else => null,
    };
    if (secondary) |label| try stepper(c, x + width + 9, y, width, label, true);
    if (b.tool == .level) try c.centered(x + width + 9, y + 10, width, try print(&buf, "Level {d:.2} m", .{a.amount}), 12, teal);
}

pub fn draw(c: anytype, info: anytype, world: anytype, tools: ?*const Tools) !void {
    const sel = info.editing.?;
    const data = if (world.catalog) |*cat| cat.data() else null;
    const hatch = if (tools) |t| t.mode == .hatch else false;
    const n = if (tools) |t| if (hatch) data.?.species.len else t.count else brushes.len;
    var selected: usize = 0;
    if (tools) |t| {
        selected = if (hatch) t.species else t.index;
    } else {
        for (brushes, 0..) |b, j| {
            if (b.tool == sel.brush.tool) selected = j;
        }
    }
    const x = @round((c.width - 868) / 2);
    const y = c.height - 216;
    try c.plate(x, y, 868, 200);
    try c.button(x + 16, y + 12, 112, 32, "Landscape", .terrain, tools == null);
    if (data != null) {
        if (tools == null or tools.?.count != 0) try c.button(x + 135, y + 12, 102, 32, "Buildings", .build, tools != null and !hatch);
        try c.button(x + 244, y + 12, 102, 32, "Hatchery", .hatch, hatch);
    }
    try c.button(x + 353, y + 12, 85, 32, "Landing", .landing, false);
    if (tools) |t| {
        if (!hatch and t.mode != .demolish) try c.button(x + 482, y + 12, 84, 32, "Rotate", .rotate, false);
    } else try controls(c, x + 446, y + 12, sel);
    if (tools != null and !hatch and world.buildings.at(data.?, sel.x, sel.z) != null) {
        try c.button(x + 573, y + 12, 76, 32, "Move", .move, false);
        try c.button(x + 656, y + 12, 94, 32, "Remove", .remove, false);
    }
    try c.button(x + 777, y + 12, 75, 32, "Exit", .close, false);

    const first = selected / page_size * page_size;
    var hover: ?usize = null;
    for (first..@min(first + page_size, n)) |i| {
        var id: [72]u8 = undefined;
        const it = try item(data, tools, i, &id);
        const left = x + 16 + @as(f32, @floatFromInt(i - first)) * 90;
        if (try tile(c, left, y + 53, i, it, i == selected and (tools == null or tools.?.selected == null))) hover = i;
    }
    if (n == 0) return;
    try card(c, x + 560, y + 53, world, tools, info, hover orelse selected, hover != null);
    var buf: [128]u8 = undefined;
    try c.button(x + 16, y + 155, 38, 32, "<<", .{ .select = if (first == 0) (n - 1) / page_size * page_size else first - page_size }, false);
    try c.button(x + 59, y + 155, 32, 32, "<", .previous, false);
    try c.centered(x + 93, y + 165, 78, try print(&buf, "{d} / {d}", .{ selected + 1, n }), 11, teal);
    try c.button(x + 173, y + 155, 32, 32, ">", .next, false);
    try c.button(x + 210, y + 155, 38, 32, ">>", .{ .select = if (first + page_size >= n) 0 else first + page_size }, false);
    try c.centered(x + 254, y + 164, 448, try message(info, &buf), 12, if (sel.feedback == .rejected) madder else jade);
    const action: Text = if (info.building) |p| switch (p.mode) {
        .build => "Build",
        .door => "Set entrance",
        .hatch => "Incubate",
        .move => "Move here",
        .demolish => "Demolish",
    } else "Apply";
    try c.button(x + 710, y + 155, 142, 32, action, .apply, true);
}
