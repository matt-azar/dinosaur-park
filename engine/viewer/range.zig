//! Reserve shelves share terrain brushes and map picking with the park.
//! Animals are grown founders. There is no shop or ticket economy here.
const std = @import("std");
const park = @import("park");
const hud = @import("hud.zig");
const dev = @import("development.zig");
const palette = @import("palette.zig");
const wild = @import("../wildlife.zig");
const reserve = @import("reserve.zig");
const Sim = @import("../simulation.zig").Simulation;
const Tools = @import("build_tools.zig").Tools;
const Text = []const u8;
const print = std.fmt.bufPrint;
pub const Tool = enum { inspect, terrain, herbivores, carnivores, clear };
pub const State = struct {
    shelf: Tool = .inspect,
    selected: ?reserve.Creature = null,
    tracking: ?u32 = null,

    pub fn update(self: *State, s: *const Sim, orbit: anytype) void {
        if (self.tracking) |number| {
            if (!wild.stockControllable(s, number)) {
                self.tracking = null;
                return;
            }
            const a = wild.stockAt(s, number).?;
            orbit.target = .{ @floatCast(a.x), @floatCast(a.y + 0.6), @floatCast(a.z) };
        }
    }
};

fn cell(c: hud.Canvas, left: f32, y: f32, label: Text, action: hud.Action, active: bool) !void {
    try c.button(left, y, 115, 30, label, action, active);
}

pub fn draw(c: hud.Canvas, info: hud.Info, s: *Sim, tools: ?*const Tools) !void {
    const st = &c.ui.range;
    const y = c.height - 57;
    const x = @floor(c.width / 2) - 269;
    const selection = palette.current(info.editing, tools);
    const active = st.shelf;
    const data = s.catalog.?.data();
    try c.plate(x, y, 538, 47);
    for ([_]Text{ "Inspect", "Terrain", "Herbivores", "Carnivores", "Bulldoze" }, std.enums.values(Tool), 0..) |label, item, i| {
        try c.button(x + 8 + 105 * dev.f(i), y + 8, 101, 31, label, .{ .wild_tool = item }, item == active);
    }
    var buf: [160]u8 = undefined;
    if (st.tracking) |n| if (wild.stockAt(s, n)) |a| {
        const panel = c.besideDock();
        try panel.plate(16, 67, 310, 141);
        try panel.title(29, 83, try print(&buf, "{s} #{d}", .{ if (a.kind == park.spatial.GOAT) @as(Text, "Goat") else "Pig", n }), 18, dev.teal);
        try panel.button(275, 77, 40, 28, "X", .close, false);
        try panel.text(29, 123, try print(&buf, "Hunger {d:.0}%    Water {d:.0}%", .{ a.hunger * 100, (1 - a.thirst) * 100 }), 13, dev.ink);
        try panel.button(30, 154, 277, 32, "Return to the reserve", .census, false);
    };
    if (active == .inspect) return;
    const left = x - 33;
    const top = y - 132;
    try c.plate(left, top, 605, 125);
    const start = left + 9;
    var note: Text = "Right-click on dry ground to release an adult.";
    if (active == .terrain or active == .clear) {
        const choices = [_]palette.Choice{ palette.findTool(.raise), palette.findTool(.lower), palette.findTool(.level), palette.extraChoice(.pond), palette.extraChoice(.grass), palette.findTool(.tree), palette.findTool(.giant_tree), palette.findTool(.rock), palette.findTool(.smooth), palette.extraChoice(.bulldoze) };
        for (choices, [_]Text{ "Raise", "Lower", "Flatten", "Pond", "New grass", "Trees", "Giant tree", "Rock", "Smooth", "Bulldoze" }, 0..) |choice, label, i| try cell(c, start + 118 * dev.f(i % 5), top + 8 + 34 * dev.f(i / 5), label, .{ .select = choice }, selection != null and std.meta.eql(selection.?, choice));
        if (info.editing) |sel| {
            const hint: Text = if (sel.feedback == .rejected) sel.feedback.rejected else "Right-drag across the ground.";
            note = try print(&buf, "{s}   •   {d} cells   •   {s}", .{ sel.brush.title, sel.settings.area, hint });
            try c.button(start + 510, top + 79, 33, 30, "-", .{ .brush_size = -1 }, false);
            try c.button(start + 549, top + 79, 33, 30, "+", .{ .brush_size = 1 }, false);
        }
    } else {
        const herb = active == .herbivores;
        var i: usize = 0;
        for (data.species, 0..) |sp, index| {
            if ((sp.diet == .herbivore) != herb or i >= 10) continue;
            const item = reserve.Creature{ .dinosaur = @intCast(index) };
            try cell(c, start + 118 * dev.f(i % 5), top + 8 + 34 * dev.f(i / 5), sp.name, .{ .reserve = .{ .place = item } }, st.selected != null and std.meta.eql(item, st.selected.?));
            i += 1;
        }
        if (herb) {
            for ([_]reserve.Creature{ .goat, .pig }) |item| {
                if (i >= 10) break;
                try cell(c, start + 118 * dev.f(i % 5), top + 8 + 34 * dev.f(i / 5), item.name(s), .{ .reserve = .{ .place = item } }, st.selected != null and std.meta.eql(item, st.selected.?));
                i += 1;
            }
        } else if (i < 10) {
            const list = Tools.init(data);
            for (list.choices[0..list.count], 0..) |idx, k| {
                if (!std.mem.eql(u8, data.buildings[idx].id, "carnivore_feeder")) continue;
                try cell(c, start + 118 * dev.f(i % 5), top + 8 + 34 * dev.f(i / 5), "Livestock feeder", .{ .select = .{ .kind = .building, .index = k } }, tools != null);
            }
        }
        if (st.selected) |a| note = try print(&buf, "{s}    •    Right-click dry ground to release. Esc to finish.", .{a.name(s)});
        if (tools != null) note = if (info.editing != null and info.editing.?.feedback == .rejected) info.editing.?.feedback.rejected else "Right-click to place the feeder.";
    }
    try c.centered(start, top + 88, if (active == .terrain or active == .clear) 500 else 586, note, 13, dev.teal);
}
