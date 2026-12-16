//! Terrain and transport brushes for the optional viewer. The same Action goes to the
//! editor as in a CLI batch. Selection and camera changes are local to the host.
const std = @import("std");
const park = @import("park");
const geo = @import("mesh.zig");
const Orbit = @import("camera.zig").Orbit;
const Action = @import("../edit.zig").Action;
const Map = park.map.Map;

const Brush = struct {
    tool: @FieldType(Action, "tool"),
    title: []const u8,
    edge: bool = false,
    width: u16 = 1,
};

pub const brushes = [_]Brush{
    .{ .tool = .path, .title = "PATH" },
    .{ .tool = .remove_path, .title = "LIFT PATH" },
    .{ .tool = .road, .title = "ROAD 4X4", .width = 4 },
    .{ .tool = .remove_road, .title = "LIFT ROAD" },
    .{ .tool = .track, .title = "TRACK 2X2", .width = 2 },
    .{ .tool = .remove_track, .title = "LIFT TRACK" },
    .{ .tool = .tree, .title = "TREE" },
    .{ .tool = .giant_tree, .title = "GIANT TREE" },
    .{ .tool = .rock, .title = "ROCK" },
    .{ .tool = .clear, .title = "CLEAR" },
    .{ .tool = .raise, .title = "RAISE" },
    .{ .tool = .lower, .title = "LOWER" },
    .{ .tool = .smooth, .title = "SMOOTH" },
    .{ .tool = .fence, .title = "FENCE", .edge = true },
    .{ .tool = .high_fence, .title = "HIGH FENCE", .edge = true },
    .{ .tool = .remove_fence, .title = "LIFT FENCE", .edge = true },
};

pub const Feedback = union(enum) { ready, applied, rejected: []const u8 };

pub const Selection = struct {
    x: u16,
    z: u16,
    brush: Brush,
    vertical: bool,
    feedback: Feedback,

    pub fn action(self: Selection) Action {
        var result = Action{ .x = self.x, .z = self.z, .tool = self.brush.tool, .width = self.brush.width, .depth = self.brush.width };
        if (self.brush.edge and self.vertical) result.axis = .z;
        return result;
    }

    /// Outline the targeted footprint. Fence brushes mark the selected edge
    /// with two raised survey stakes and leave the other three edges clear.
    pub fn draw(self: Selection, mesh: *geo.Mesh, map: *const Map) !void {
        const cell: f32 = @floatCast(map.cellSize());
        const color: u32 = switch (self.feedback) {
            .ready => 0xf3e7cb,
            .applied => 0x3f7f6d,
            .rejected => 0xa8432f,
        };
        if (self.brush.width != 1) {
            return @import("build_tools.zig").outline(mesh, map, .{ .x = self.x, .z = self.z }, @splat(self.brush.width), color, .none);
        }
        const radius = cell * 0.034;
        var corners: [4]geo.Vec = undefined;
        for (&corners, 0..) |*point, i| {
            const x = self.x + @as(u16, @intFromBool(i == 1 or i == 2));
            const z = self.z + @as(u16, @intFromBool(i >= 2));
            const y = @max(map.water_level, map.cornerHeight(x, z));
            point.* = .{ @as(f32, @floatFromInt(x)) * cell, @as(f32, @floatCast(y)) + radius * 2, @as(f32, @floatFromInt(z)) * cell };
        }
        for (corners, 0..) |a, i| {
            if (self.brush.edge and i != @as(usize, if (self.vertical) 3 else 0)) continue;
            const b = corners[(i + 1) % 4];
            try mesh.tube(a, b, radius, radius, 6, color);
            if (self.brush.edge) {
                for ([_]geo.Vec{ a, b }) |end| {
                    try mesh.box(geo.add(end, .{ 0, cell * 0.2, 0 }), .{ radius * 2, cell * 0.4, radius * 2 }, 0, 0xc68a2e);
                }
            } else {
                try mesh.box(a, .{ radius * 3, radius * 3, radius * 3 }, 0, 0xc68a2e);
            }
        }
    }
};

pub const Editor = struct {
    active: bool = false,
    index: usize = 0,
    vertical: bool = false,
    feedback: Feedback = .ready,

    pub fn cycle(self: *Editor, backwards: bool) void {
        self.index = (self.index + if (backwards) brushes.len - 1 else @as(usize, 1)) % brushes.len;
        self.feedback = .ready;
    }

    pub fn rotate(self: *Editor) void {
        if (brushes[self.index].edge) {
            self.vertical = !self.vertical;
            self.feedback = .ready;
        }
    }

    pub fn selection(self: Editor, map: *const Map, target: geo.Vec) Selection {
        const cell = map.cellOf(target[0], target[2]);
        return .{
            .x = @intCast(std.math.clamp(cell.x, 0, map.n - 1)),
            .z = @intCast(std.math.clamp(cell.z, 0, map.n - 1)),
            .brush = brushes[self.index],
            .vertical = self.vertical,
            .feedback = self.feedback,
        };
    }

    /// While editing, keep the center of the image on the terrain surface.
    pub fn aim(self: *Editor, map: *const Map, orbit: *Orbit) void {
        orbit.follow = null;
        const target = &orbit.target;
        target[1] = @floatCast(@max(map.water_level, map.groundY(target[0], target[2])));
        self.feedback = .ready;
    }

    pub fn landing(self: *Editor, map: *const Map, orbit: *Orbit) void {
        const cell: f32 = @floatCast(map.cellSize());
        orbit.target[0] = (@as(f32, @floatFromInt(@divFloor(map.n, 2))) + 0.5) * cell;
        orbit.target[2] = (@as(f32, @floatFromInt(@min(7, map.n - 1))) + 0.5) * cell;
        orbit.pitch = 1.12;
        orbit.yaw = 0;
        orbit.distance = cell * 9;
        self.aim(map, orbit);
    }
};

test "brush selection clamps boundaries, rotates fences and wraps both ways" {
    const t = std.testing;
    var map: Map = undefined;
    map.init();
    defer map.deinit();
    // Selecting an edge or a brush only needs the cell count and meter scale.
    map.n = 128;
    map.field.cell = 2;
    var editor = Editor{};
    const target: geo.Vec = .{ -1, 0, 256 };
    const path = editor.selection(&map, target).action();
    try t.expectEqual(0, path.x);
    try t.expectEqual(127, path.z);
    try t.expectEqual(.path, path.tool);
    editor.cycle(true);
    editor.rotate();
    const fence = editor.selection(&map, target).action();
    try t.expectEqual(.remove_fence, fence.tool);
    try t.expectEqual(.z, fence.axis);
    editor.feedback = .{ .rejected = "OccupiedCell" };
    editor.cycle(false);
    try t.expectEqual(.x, editor.selection(&map, target).action().axis);
    try t.expect(editor.feedback == .ready);
    for (brushes) |brush| {
        const action = editor.selection(&map, .{ 129, 0, 15 }).action();
        try t.expectEqual(brush.tool, action.tool);
        try t.expectEqual(64, action.x);
        try t.expectEqual(7, action.z);
        editor.cycle(false);
    }
    try t.expectEqual(0, editor.index);
}

test "jump to the landing stops following and puts the cursor above the selected surface" {
    const t = std.testing;
    const n = 16;
    var map: Map = undefined;
    map.init();
    defer map.deinit();
    const zeros: [n * n]u8 = @splat(0);
    const deck: [n * n]f32 = @splat(0);
    var hs = park.storage.host.PackedFloat32Array.fromSlice(&@as([(n + 1) * (n + 1)]f32, @splat(2.5)));
    defer hs.deinit();
    try t.expect(map.setHeights(&hs, n, 2));
    try t.expect(map.setCells(n, &zeros, &zeros, &zeros, &zeros, &zeros, &zeros, &zeros, &zeros, &zeros, &deck));
    var orbit = Orbit{ .target = .{ 0, 0, 0 }, .distance = 50, .extent = 32, .follow = 123 };
    var editor = Editor{ .active = true };
    editor.landing(&map, &orbit);
    try t.expectEqual(null, orbit.follow);
    try t.expectEqual(geo.Vec{ 17, 2.5, 15 }, orbit.target);
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    for (brushes) |_| {
        const sel = editor.selection(&map, orbit.target);
        try t.expectEqual(8, sel.x);
        try t.expectEqual(7, sel.z);
        for (0..2) |_| {
            editor.rotate();
            mesh.clear();
            const current = editor.selection(&map, orbit.target);
            try current.draw(&mesh, &map);
            try t.expect(mesh.vertices.items.len > 0);
            for (mesh.vertices.items) |v| {
                try t.expect(v.pos[1] > 2.5);
                if (current.brush.edge) {
                    if (current.vertical) try t.expect(@abs(v.pos[0] - 16) < 0.1) else try t.expect(@abs(v.pos[2] - 14) < 0.1);
                }
            }
        }
        editor.cycle(false);
    }
}

test "road and track brushes publish complete pieces then lift them by a single lane" {
    const t = std.testing;
    var grid = try @import("../world_grid.zig").Grid.init(t.allocator, 16, 2, 0);
    defer grid.deinit();
    const transport = @import("../edit_transport.zig");
    for (brushes) |brush| {
        const tool: transport.Tool = switch (brush.tool) {
            .road => .road,
            .track => .track,
            .remove_road => .remove_road,
            .remove_track => .remove_track,
            else => continue,
        };
        const sel: Selection = .{ .x = 6, .z = 7, .brush = brush, .vertical = false, .feedback = .ready };
        const a = sel.action();
        try transport.apply(&grid, tool, a.x, a.z, a.width, a.depth);
        const expected: usize = switch (tool) {
            .road => 16,
            .track => 4,
            else => 0,
        };
        try t.expectEqual(expected, std.mem.countScalar(u8, grid.road, 1) + std.mem.countScalar(u8, grid.track, 1));
        try t.expectEqual(@as(usize, @intFromBool(tool == .track)), std.mem.countScalar(u8, grid.mid, 1));
    }
}
