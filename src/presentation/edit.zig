//! Terrain and transport brushes for the optional viewer. The same Action goes to the
//! editor as in a CLI batch. Selection and camera changes are local to the host.
const std = @import("std");
const park = @import("park");
const geo = @import("rendering/mesh.zig");
const marks = @import("rendering/marks.zig");
const Orbit = @import("rendering/camera.zig").Orbit;
const Action = @import("../world/edit.zig").Action;
const Route = @import("../world/edit.zig").Line;
const sculpt = @import("../world/edit_sculpt.zig");
const Map = park.map.Map;
const Rock = @import("../world/edit_scenery.zig").Rock;
const tree_brush = @import("tree_brush.zig");

pub const Extra = enum { regular, pond, grass, bulldoze, log };
const Brush = struct {
    extra: Extra = .regular,
    tool: @FieldType(Action, "tool"),
    title: []const u8,
    edge: bool = false,
    width: u16 = 1,

    pub fn planting(b: Brush) bool {
        return b.tool == .tree or b.tool == .giant_tree or b.tool == .low_plant;
    }

    /// What `count` marked sites will hold.
    pub fn crop(b: Brush, count: usize) []const u8 {
        if (b.tool == .low_plant) return if (count == 1) "plant" else "plants";
        return if (count == 1) "tree" else "trees";
    }

    /// The shapes a rock brush steps through: rocks, or dead wood.
    pub fn shapes(b: Brush) []const u8 {
        return if (b.extra == .log) &Rock.logs else &Rock.menu;
    }

    pub fn grading(b: Brush) bool {
        return b.tool == .raise or b.tool == .lower or b.tool == .level;
    }

    pub fn bridge(b: Brush) bool {
        return switch (b.tool) {
            .bridge_foot, .bridge_road, .bridge_track => true,
            else => false,
        };
    }

    pub fn sizing(b: Brush) enum { fixed, area, width, length, span, rock, grove } {
        if (b.extra == .grass or b.extra == .bulldoze) return .grove;
        return switch (b.tool) {
            .path, .remove_path, .remove_bollard => .width,
            .tree, .giant_tree, .low_plant => .grove,
            .clear, .raise, .lower, .smooth, .level => .area,
            .fence, .high_fence, .remove_fence, .open_gate, .close_gate, .ungate => .length,
            .bridge_foot, .bridge_road, .bridge_track => .span,
            .rock => .rock,
            else => .fixed,
        };
    }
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
    .{ .tool = .bridge_foot, .title = "FOOTBRIDGE" },
    .{ .tool = .bridge_road, .title = "ROAD BRIDGE", .width = 4 },
    .{ .tool = .bridge_track, .title = "TRACK BRIDGE", .width = 2 },
    .{ .tool = .remove_bridge, .title = "LIFT BRIDGE" },
    .{ .tool = .bollard, .title = "BOLLARD" },
    .{ .tool = .remove_bollard, .title = "LIFT BOLLARD" },
    .{ .tool = .level, .title = "LEVEL" },
    .{ .tool = .smooth, .title = "SMOOTH" },
    .{ .tool = .gate, .title = "GATE", .edge = true },
    .{ .tool = .open_gate, .title = "OPEN GATE", .edge = true },
    .{ .tool = .close_gate, .title = "CLOSE GATE", .edge = true },
    .{ .tool = .ungate, .title = "LIFT GATE", .edge = true },
    .{ .tool = .fence, .title = "FENCE", .edge = true },
    .{ .tool = .high_fence, .title = "HIGH FENCE", .edge = true },
    .{ .tool = .remove_fence, .title = "LIFT FENCE", .edge = true },
    .{ .tool = .level, .extra = .pond, .title = "DIG POND" },
    .{ .tool = .clear, .extra = .grass, .title = "NEW GRASS" },
    .{ .tool = .clear, .extra = .bulldoze, .title = "BULLDOZE" },
    .{ .tool = .rock, .extra = .log, .title = "LOG" },
    .{ .tool = .low_plant, .title = "LOW PLANTS" },
};

pub const Feedback = union(enum) { ready, applied, rejected: []const u8 };

// Settings survive switching tools. Paired operations share their dimensions.
const Settings = struct {
    width: u8 = 1,
    area: u8 = 1,
    rectangular: bool = false,
    radius: u8 = 2,
    paint: u8 = 0,
    stroke: u32 = 0,
    length: u8 = 1,
    leaves: u8 = 2,
    span: u8 = 1,
    lanes: u8 = 1,
    size: u8 = 3,
    shape: u8 = Rock.mixed,
    log: u8 = Rock.mixed,
    quarters: u8 = 4,
    strength: u8 = 4,
};

const gate_width = @import("../world/edit_fence.zig").gate_width;
const max_span = 60;

pub const Selection = struct {
    x: u16,
    z: u16,
    brush: Brush,
    vertical: bool,
    feedback: Feedback,

    settings: Settings = .{},
    extent: u16 = 1024,
    right: bool = false,
    bottom: bool = false,
    level: f64 = 0,
    drag: ?Action = null,
    route: ?Route = null,
    round: ?sculpt.Stroke = null,
    plants: ?tree_brush.Plan = null,
    fences: ?@import("../world/edit.zig").FenceDrag = null,
    contact: geo.Vec = .{ 0, 0, 0 },
    removal: ?@import("../ui/management/bulldozer.zig").Target = null,
    direct: ?Action = null,

    /// Choose once for the press. A bollard drag keeps adding or lifting
    /// even if it crosses already clear or already blocked paths.
    pub fn point(self: *Selection, s: *const @import("../game/simulation/simulation.zig").Simulation, first: ?*const Selection) void {
        switch (self.brush.tool) {
            // The original line tool also handles a click. A wide path
            // beside the shore can still add its clear, unpaved cells.
            .path, .road, .track => self.route = @import("../world/edit_line.zig").fromDrag(self.action()),
            .gate => self.direct = @import("../ui/management/gate_picker.zig").pick(s, self.contact),
            .bollard => {
                const lift = if (first) |start| start.lifting() else park.world.get().map.hasBollard(self.x, self.z);
                self.direct = .{ .tool = if (lift) .remove_bollard else .bollard, .x = self.x, .z = self.z };
            },
            else => {},
        }
    }

    pub fn lifting(self: Selection) bool {
        const op = self.direct orelse return false;
        return op.tool == .remove_bollard or op.tool == .ungate;
    }

    pub fn disc(self: Selection) ?@import("../world/paint.zig").Disc {
        if (self.brush.extra != .grass and (self.brush.extra != .bulldoze or self.settings.paint == 0)) return null;
        return .{ .x = self.x, .z = self.z, .radius = self.settings.paint };
    }

    pub fn paintable(self: Selection) bool {
        return self.disc() != null or self.round != null or self.brush.planting() or self.brush.tool == .rock or self.brush.tool == .bollard;
    }

    // The closest parallel edge may be the outside of the last cell.
    // Keep x,z on the cell for the building cursor and the drag endpoints.
    fn line(self: Selection, vertical: bool) u16 {
        return if (vertical) self.x + @as(u16, @intFromBool(self.right)) else self.z + @as(u16, @intFromBool(self.bottom));
    }

    pub fn action(self: Selection) Action {
        if (self.direct) |a| return a;
        if (self.drag) |a| return a;
        const b = self.brush;
        const s = self.settings;
        var a = Action{ .x = self.x, .z = self.z, .tool = b.tool };
        if (self.disc()) |brush_area| {
            a.x -|= brush_area.radius;
            a.z -|= brush_area.radius;
            a.width = @min(self.extent, self.x + brush_area.radius + 1) - a.x;
            a.depth = @min(self.extent, self.z + brush_area.radius + 1) - a.z;
            return a;
        }
        if (b.edge) {
            a.axis = if (self.vertical) .z else .x;
            a.length = switch (b.tool) {
                .gate => gate_width,
                .open_gate, .close_gate, .ungate => s.leaves,
                else => s.length,
            };
            a.length = @min(a.length, self.extent);
            a.x = if (self.vertical) self.line(true) else @min(a.x, self.extent - a.length);
            a.z = if (self.vertical) @min(a.z, self.extent - a.length) else self.line(false);
            return a;
        }
        const side = switch (b.sizing()) {
            .width => s.width,
            .area => s.area,
            else => b.width,
        };
        a.width = side;
        a.depth = side;
        if (b.bridge()) {
            const lanes = if (b.tool == .bridge_foot) s.lanes else b.width;
            a.width = if (self.vertical) lanes else s.span;
            a.depth = if (self.vertical) s.span else lanes;
        }
        a.width = @min(a.width, self.extent);
        a.depth = @min(a.depth, self.extent);
        switch (b.tool) {
            .path, .road, .track => {
                a.x -|= (a.width - 1) / 2;
                a.z -|= (a.depth - 1) / 2;
            },
            else => {},
        }
        a.x = @min(a.x, self.extent - a.width);
        a.z = @min(a.z, self.extent - a.depth);
        switch (b.tool) {
            .rock => {
                a.size = s.size;
                a.shape = Rock.shapeAt(b.shapes(), if (b.extra == .log) s.log else s.shape, a.x, a.z);
            },
            .raise, .lower => a.amount = @as(f64, @floatFromInt(s.quarters)) / 4,
            .smooth => a.amount = @as(f64, @floatFromInt(s.strength)) / 4,
            .level => a.amount = self.level,
            else => {},
        }
        return a;
    }

    pub fn draggable(self: Selection) bool {
        if (self.disc() != null) return false;
        return switch (self.brush.tool) {
            .giant_tree, .rock, .tree, .low_plant, .bollard, .gate, .remove_bridge => false,
            else => true,
        };
    }

    /// BuildTool._line_cells visits x before z. Retain direction even
    /// when the second end is northwest of the press. Only the footprint
    /// of the first leg fits a single rectangular edit.
    pub fn withDrag(self: Selection, anchor: Selection) Selection {
        if (!self.draggable() or self.brush.tool != anchor.brush.tool or self.brush.extra != anchor.brush.extra) return self;
        if (self.round != null and anchor.round != null) {
            var moved = self;
            moved.round.?.target = anchor.round.?.target;
            moved.feedback = .ready;
            return moved;
        }
        // Fence endpoints are vertices. Using the two cells as inclusive
        // endpoints adds an extra panel to every corner-to-corner drag.
        if (anchor.brush.tool == .fence or anchor.brush.tool == .high_fence) {
            const ax = anchor.line(true);
            const az = anchor.line(false);
            const bx = self.line(true);
            const bz = self.line(false);
            const span_x = @max(ax, bx) - @min(ax, bx);
            const span_z = @max(az, bz) - @min(az, bz);
            if (span_x == 0 and span_z == 0) return anchor;
            var snapped = self;
            snapped.vertical = span_z > span_x;
            snapped.drag = .{
                .tool = anchor.brush.tool,
                .x = if (snapped.vertical) ax else @min(ax, bx),
                .z = if (snapped.vertical) @min(az, bz) else az,
                .axis = if (snapped.vertical) .z else .x,
                .length = @max(span_x, span_z),
            };
            snapped.feedback = .ready;
            return snapped;
        }
        const dx = @max(self.x, anchor.x) - @min(self.x, anchor.x);
        const dz = @max(self.z, anchor.z) - @min(self.z, anchor.z);
        if (dx == 0 and dz == 0) return anchor;
        var out = anchor;
        out.x = self.x;
        out.z = self.z;
        const b = anchor.brush;
        const vertical = dz > dx or (dx == dz and (b.edge or b.bridge()) and anchor.vertical);
        var a = anchor.action();
        if (@import("../world/edit_line.zig").fromDrag(a)) |first| {
            var finish = self;
            finish.settings = anchor.settings;
            const last = finish.action();
            var route = first;
            route.to_x = last.x + (a.width - 1) / 2;
            route.to_z = last.z + (a.depth - 1) / 2;
            out.route = route;
            a.width += @max(a.x, last.x) - @min(a.x, last.x);
            a.x = @min(a.x, last.x);
        } else if (b.edge or b.bridge()) {
            out.vertical = vertical;
            const start = if (vertical) anchor.z else anchor.x;
            const end = if (vertical) self.z else self.x;
            const distance = if (vertical) dz else dx;
            const length = if (b.edge) distance + 1 else @min(distance + 1, max_span);
            const first = if (end < start) start + 1 - length else start;
            if (b.edge) {
                a.axis = if (vertical) .z else .x;
                a.length = length;
                a.x = if (vertical) anchor.line(true) else first;
                a.z = if (vertical) first else anchor.line(false);
            } else {
                const lanes = if (anchor.vertical) a.width else a.depth;
                a.width = if (vertical) lanes else length;
                a.depth = if (vertical) length else lanes;
                a.x = if (vertical) @min(anchor.x, anchor.extent - lanes) else first;
                a.z = if (vertical) first else @min(anchor.z, anchor.extent - lanes);
            }
        } else {
            // A radius-zero bulldozer still clears a rectangular drag. Its
            // wheel adjusts a circle, but a drag must reach both corners.
            const area = b.sizing() == .area or b.extra == .bulldoze;
            const x = if (area or !vertical) @min(self.x, anchor.extent - a.width) else a.x;
            const z = if (area or vertical) @min(self.z, anchor.extent - a.depth) else a.z;
            a.width += @max(x, a.x) - @min(x, a.x);
            a.depth += @max(z, a.z) - @min(z, a.z);
            a.x = @min(x, a.x);
            a.z = @min(z, a.z);
        }
        out.drag = a;
        out.feedback = .ready;
        return out;
    }

    // A drag widens the first leg in action(). The remaining cells turn
    // north or south at the far end, excluding the shared corner.
    fn lastLeg(self: *const Selection, a: Action) ?Action {
        const r = self.route orelse return null;
        if (r.z == r.to_z) return null;
        var leg = a;
        leg.width = r.width;
        leg.depth = @max(r.z, r.to_z) - @min(r.z, r.to_z);
        const offset = (r.width - 1) / 2;
        leg.x = r.to_x - offset;
        leg.z = if (r.to_z < r.z) r.to_z - offset else a.z + r.width;
        return leg;
    }

    /// Allow a drag to start on an existing path. Only a completely
    /// covered footprint is redundant. Track can still add a midline.
    pub fn alreadyPaved(self: *const Selection, map: *const Map) bool {
        const a = self.action();
        const flag: u8 = switch (a.tool) {
            .path => park.map.PATH,
            .road => park.map.ROAD,
            else => return false,
        };
        for ([_]?Action{ a, self.lastLeg(a) }) |maybe| {
            const piece = maybe orelse break;
            for (piece.z..piece.z + piece.depth) |z| {
                const start = map.index(piece.x, @intCast(z));
                for (map.flags[start..][0..piece.width]) |bits| if (bits & flag == 0) return false;
            }
        }
        return true;
    }

    /// A duplicate click and an empty lift are harmless. Show the same
    /// explanation in the preview and after the command is checked.
    pub fn transportHint(self: *const Selection, reason: []const u8) ?[]const u8 {
        if (!std.mem.eql(u8, reason, "AlreadyPaved") and !std.mem.eql(u8, reason, "MissingTransport")) return null;
        return switch (self.action().tool) {
            .path => "Path already here. Drag from here to extend it.",
            .road => "Road already here. Drag from here to extend it.",
            .track => "Track already here. Drag from here to extend it.",
            .bollard => "There is already a bollard here.",
            .remove_path => "No path here to lift.",
            .remove_road => "No road here to lift.",
            .remove_track => "No track here to lift.",
            .remove_bollard => "No bollard here to lift.",
            .remove_bridge => "No bridge here to lift.",
            else => null,
        };
    }

    /// Trace the submitted rectangle or every selected edge, including
    /// intermediate terrain corners on uneven slopes.
    pub fn draw(self: Selection, mesh: *geo.Mesh, map: *const Map) !void {
        if (self.removal) |target| return target.draw(mesh, map);
        const a = self.action();
        const color: u32 = switch (self.feedback) {
            .ready => marks.ready,
            .applied => marks.applied,
            .rejected => |reason| if (self.transportHint(reason) != null) marks.hint else marks.rejected,
        };
        if (self.plants) |*p| {
            const body = @import("../ui/management/build_tools.zig");
            const x = @as(f64, @floatFromInt(a.x)) + 0.5;
            const z = @as(f64, @floatFromInt(a.z)) + 0.5;
            try ring(mesh, map, x, z, tree_brush.outlineRadius(self.settings.paint), if (p.count == 0) marks.rejected else marks.gold);
            for (p.trees[0..p.count]) |c| try body.outline(mesh, map, .{ .x = c.x, .z = c.z }, .{ 1, 1 }, color, .plant);
            return;
        }
        if (self.round) |st| return ring(mesh, map, st.x, st.z, st.radius(), color);
        if (self.disc()) |d| return ring(mesh, map, @as(f64, @floatFromInt(d.x)) + 0.5, @as(f64, @floatFromInt(d.z)) + 0.5, @as(f64, @floatFromInt(d.radius)) + 0.5, color);
        if (a.tool == .remove_bridge and map.bridge[map.index(a.x, a.z)] != 0) {
            return deckOutline(mesh, map, a.x, a.z, color);
        }
        if (self.lastLeg(a)) |leg| {
            const body = @import("../ui/management/build_tools.zig");
            if (self.route.?.x == self.route.?.to_x)
                return body.outline(mesh, map, .{ .x = a.x, .z = @min(leg.z, a.z) }, .{ a.width, leg.depth + a.depth }, color, .none);
            try body.outline(mesh, map, .{ .x = leg.x, .z = leg.z }, .{ leg.width, leg.depth }, color, .none);
        }
        if (!self.brush.edge) {
            return @import("../ui/management/build_tools.zig").outline(mesh, map, .{ .x = a.x, .z = a.z }, .{ a.width, a.depth }, color, .none);
        }
        const cell: f32 = @floatCast(map.cellSize());
        const radius = cell * 0.034;
        var previous: geo.Vec = undefined;
        for (0..a.length + 1) |i| {
            const x = a.x + @as(u16, if (a.axis == .x) @intCast(i) else 0);
            const z = a.z + @as(u16, if (a.axis == .z) @intCast(i) else 0);
            const y = @max(map.levelAt(x, z), map.cornerHeight(x, z));
            const p: geo.Vec = .{ @as(f32, @floatFromInt(x)) * cell, @as(f32, @floatCast(y)) + radius * 2, @as(f32, @floatFromInt(z)) * cell };
            if (i != 0) {
                const blocked = self.fences != null and self.fences.?.gaps.isSet(i - 1);
                try mesh.mark(previous, p, radius, if (blocked) marks.rejected else color);
            }
            if (i == 0 or i == a.length) try mesh.mark(p, geo.add(p, .{ 0, cell * 0.4, 0 }), radius * 1.5, marks.gold);
            previous = p;
        }
    }
};

// Short chords follow steep banks and the waterline, even for the
// widest grove. Clamp at the island perimeter just like the brush.
fn ring(mesh: *geo.Mesh, map: *const Map, cx: f64, cz: f64, radius: f64, color: u32) !void {
    const cell = map.cellSize();
    const edge = @as(f64, @floatFromInt(map.n)) * cell;
    const steps: usize = @intFromFloat(std.math.clamp(@ceil(radius * 28), 48, 216));
    const stroke: f32 = @floatCast(cell * 0.036);
    var last: geo.Vec = undefined;
    for (0..steps + 1) |i| {
        const angle = @as(f64, @floatFromInt(i)) * (std.math.tau / @as(f64, @floatFromInt(steps)));
        const x = std.math.clamp((cx + @cos(angle) * radius) * cell, 0, edge);
        const z = std.math.clamp((cz + @sin(angle) * radius) * cell, 0, edge);
        const y = @max(map.groundY(x, z), map.waterY(x, z));
        const at: geo.Vec = .{ @floatCast(x), @as(f32, @floatCast(y)) + stroke * 2, @floatCast(z) };
        if (i != 0 and !std.meta.eql(at, last)) try mesh.mark(last, at, stroke, color);
        last = at;
    }
}

/// A single lift removes the connected deck of this exact kind and
/// direction. Trace just its outside edges, including stairs and junctions.
fn deckOutline(mesh: *geo.Mesh, map: *const Map, x: u16, z: u16, color: u32) !void {
    const code = map.bridge[map.index(x, z)];
    const cell: f32 = @floatCast(map.cellSize());
    const radius = cell * 0.05;
    var deck: std.array_hash_map.Auto([2]i64, void) = .empty;
    defer deck.deinit(mesh.allocator);
    try deck.put(mesh.allocator, .{ x, z }, {});
    var next: usize = 0;
    while (next < deck.count()) : (next += 1) {
        const cx, const cz = deck.keys()[next];
        const mx = @as(f32, @floatFromInt(cx)) + 0.5;
        const mz = @as(f32, @floatFromInt(cz)) + 0.5;
        for ([_][2]i64{ .{ 1, 0 }, .{ 0, 1 }, .{ -1, 0 }, .{ 0, -1 } }) |dir| {
            const dx, const dz = dir;
            const nx = cx + dx;
            const nz = cz + dz;
            if (map.inBounds(nx, nz) and map.bridge[map.index(nx, nz)] == code) {
                try deck.put(mesh.allocator, .{ nx, nz }, {});
                continue;
            }
            // Sample just inside this deck cell to avoid the terrain below.
            var edge: [2]geo.Vec = undefined;
            for (&edge, [_]i64{ -1, 1 }) |*p, side| {
                const px = (mx + 0.499 * @as(f32, @floatFromInt(dx + dz * side))) * cell;
                const pz = (mz + 0.499 * @as(f32, @floatFromInt(dz + dx * side))) * cell;
                p.* = .{ px, @as(f32, @floatCast(map.groundY(px, pz))) + 3 * radius, pz };
            }
            try mesh.mark(edge[0], edge[1], radius, color);
        }
    }
}

fn adjustStep(value: *u8, by: i8, min: u8, max: u8) void {
    value.* = @intCast(std.math.clamp(@as(i16, value.*) + by, min, max));
}

pub const Editor = struct {
    active: bool = false,
    index: usize = 0,
    settings: Settings = .{},
    vertical: bool = false,
    feedback: Feedback = .ready,

    pub fn cycle(self: *Editor, backwards: bool) void {
        self.index = (self.index + if (backwards) brushes.len - 1 else @as(usize, 1)) % brushes.len;
        self.feedback = .ready;
    }

    pub fn rotate(self: *Editor) void {
        const b = brushes[self.index];
        if (b.tool == .rock) return self.variant(1);
        if (b.edge or b.bridge()) {
            self.vertical = !self.vertical;
            self.feedback = .ready;
        }
    }

    pub fn adjust(self: *Editor, by: i8) void {
        const b = brushes[self.index];
        const s = &self.settings;
        switch (b.sizing()) {
            .grove => adjustStep(&s.paint, by, 0, tree_brush.max_radius),
            .area => if (b.grading() and !s.rectangular) adjustStep(&s.radius, by, 0, sculpt.max_size) else adjustStep(&s.area, by, 1, 16),
            .width => adjustStep(&s.width, by, 1, 4),
            .length => switch (b.tool) {
                .open_gate, .close_gate, .ungate => adjustStep(&s.leaves, by, 1, 4),
                else => adjustStep(&s.length, by, 1, 64),
            },
            .span => adjustStep(&s.span, by, 1, max_span),
            .rock => adjustStep(&s.size, by, 0, Rock.sizes - 1),
            .fixed => return,
        }
        self.feedback = .ready;
    }

    pub fn variant(self: *Editor, by: i8) void {
        const s = &self.settings;
        const b = brushes[self.index];
        if (b.extra != .regular and b.extra != .log) return;
        switch (b.tool) {
            .rock => {
                const shape = if (b.extra == .log) &s.log else &s.shape;
                shape.* = Rock.cycle(b.shapes(), shape.*, by);
            },
            .bridge_foot => adjustStep(&s.lanes, by, 1, 4),
            .raise, .lower => adjustStep(&s.quarters, by, 1, 16),
            .smooth => adjustStep(&s.strength, by, 1, 4),
            else => return,
        }
        self.feedback = .ready;
    }

    pub fn selection(self: Editor, map: *const Map, target: geo.Vec) Selection {
        const cell = map.cellOf(target[0], target[2]);
        const x: u16 = @intCast(std.math.clamp(cell.x, 0, map.n - 1));
        const z: u16 = @intCast(std.math.clamp(cell.z, 0, map.n - 1));
        const b = brushes[self.index];
        const n: f64 = @floatFromInt(map.n);
        const cx = std.math.clamp(@as(f64, target[0]) / map.cellSize(), 0, n);
        const cz = std.math.clamp(@as(f64, target[2]) / map.cellSize(), 0, n);
        return .{
            .contact = target,
            .round = if (b.grading() and !self.settings.rectangular) .{
                .mode = switch (b.tool) {
                    .raise => .raise,
                    .lower => .lower,
                    else => if (b.extra == .pond) .pond else .level,
                },
                .size = self.settings.radius,
                .x = cx,
                .z = cz,
                .target = if (b.tool == .level and b.extra != .pond) map.cornerHeight(@intFromFloat(@round(cx)), @intFromFloat(@round(cz))) else 0,
            } else null,
            .x = x,
            .z = z,
            .settings = self.settings,
            .extent = @intCast(map.n),
            .right = if (b.tool == .fence or b.tool == .high_fence) @round(cx) > @as(f64, @floatFromInt(x)) else target[0] > (@as(f64, @floatFromInt(x)) + 0.5) * map.cellSize(),
            .bottom = if (b.tool == .fence or b.tool == .high_fence) @round(cz) > @as(f64, @floatFromInt(z)) else target[2] > (@as(f64, @floatFromInt(z)) + 0.5) * map.cellSize(),
            .level = if (brushes[self.index].extra == .pond) map.water_level - 1.6 else if (brushes[self.index].tool == .level) map.cellHeight(x, z) else 0,
            .brush = brushes[self.index],
            .vertical = self.vertical,
            .feedback = self.feedback,
        };
    }

    /// While editing, keep the center of the image on the terrain surface.
    pub fn aim(self: *Editor, map: *const Map, orbit: *Orbit) void {
        orbit.follow = null;
        const target = &orbit.target;
        target[1] = @floatCast(@max(map.waterY(target[0], target[2]), map.groundY(target[0], target[2])));
        self.feedback = .ready;
    }

    pub fn landing(self: *Editor, map: *Map, orbit: *Orbit) void {
        const cell: f32 = @floatCast(map.cellSize());
        const n: u32 = @intCast(map.n);
        map.settle();
        const at = if (n > 7) @import("../world/island.zig").landing(map) else (n -| 1) * n + n / 2;
        orbit.target[0] = (@as(f32, @floatFromInt(at % n)) + 0.5) * cell;
        orbit.target[2] = (@as(f32, @floatFromInt(at / n)) + 0.5) * cell;
        orbit.pitch = 1.12;
        // The landing is on the south shore. Face inland, as on the minimap.
        orbit.yaw = std.math.pi;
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
    try t.expectEqual(brushes.len - 1, editor.index);
    editor.cycle(false);
    try t.expectEqual(0, editor.index);
    // Fence removal is followed by the pond, grass and bulldozer tools.
    for (brushes, 0..) |brush, i| {
        if (brush.tool == .remove_fence) editor.index = i;
    }
    editor.rotate();
    const fence = editor.selection(&map, target).action();
    try t.expectEqual(.remove_fence, fence.tool);
    try t.expectEqual(.z, fence.axis);
    const outside = editor.selection(&map, .{ 255.9, 0, 11 });
    try t.expectEqual(127, outside.x);
    try t.expectEqual(128, outside.action().x);
    editor.feedback = .{ .rejected = "OccupiedCell" };
    editor.cycle(false);
    try t.expectEqual(.x, editor.selection(&map, target).action().axis);
    try t.expect(editor.feedback == .ready);
    editor.index = 0;
    for (brushes) |brush| {
        const selected = editor.selection(&map, .{ 129, 0, 15 });
        try t.expectEqual(64, selected.x);
        try t.expectEqual(7, selected.z);
        const action = selected.action();
        try t.expectEqual(brush.tool, action.tool);
        // Four-cell roads start one tile before the cursor on each axis.
        const snap = brush.tool == .fence or brush.tool == .high_fence;
        try t.expectEqual(if (brush.tool == .road) @as(u16, 63) else if (snap and selected.vertical) @as(u16, 65) else 64, action.x);
        try t.expectEqual(if (brush.tool == .road) @as(u16, 6) else if (snap and !selected.vertical) @as(u16, 8) else 7, action.z);
        editor.cycle(false);
    }
    try t.expectEqual(0, editor.index);
}

fn flatIsland(map: *Map) !void {
    const t = std.testing;
    const n = 16;
    const zeros: [n * n]u8 = @splat(0);
    const deck: [n * n]f32 = @splat(0);
    var hs = park.storage.host.PackedFloat32Array.fromSlice(&@as([(n + 1) * (n + 1)]f32, @splat(2.5)));
    defer hs.deinit();
    try t.expect(map.setHeights(&hs, n, 2));
    try t.expect(map.setCells(n, &zeros, &zeros, &zeros, &zeros, &zeros, &zeros, &zeros, &zeros, &zeros, &deck));
}

test "a tree brush surrounds the selected squares and keeps the ring on an empty stroke" {
    const t = std.testing;
    var map: Map = undefined;
    map.init();
    defer map.deinit();
    try flatIsland(&map);
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    for (brushes) |brush| {
        if (!brush.planting()) continue;
        var sel: Selection = .{ .x = 7, .z = 7, .brush = brush, .feedback = .ready, .vertical = false, .plants = .{}, .settings = .{ .paint = 1 } };
        mesh.clear();
        try sel.draw(&mesh, &map);
        const circle = mesh.marks.items.len;
        try t.expect(circle > 0);
        for (mesh.marks.items) |line| {
            const dx = line.a[0] - 15;
            const dz = line.a[2] - 15;
            try t.expect(@sqrt(dx * dx + dz * dz) > @sqrt(18.0));
            try t.expect(line.a[1] > 2.5);
        }
        sel.plants.?.trees[0] = .{ .x = 8, .z = 8 };
        sel.plants.?.count = 1;
        mesh.clear();
        try sel.draw(&mesh, &map);
        try t.expect(mesh.marks.items.len > circle);
    }
}

test "duplicate paving checks both legs of wide drags and still allows extensions" {
    const t = std.testing;
    var map: Map = undefined;
    map.init();
    defer map.deinit();
    try flatIsland(&map);
    var editor = Editor{};
    var click = editor.selection(&map, .{ 21, 0, 21 });
    try t.expect(!click.alreadyPaved(&map));
    map.flags[map.index(10, 10)] = park.map.PATH;
    try t.expect(click.alreadyPaved(&map));
    try t.expect(std.mem.startsWith(u8, click.transportHint("MissingTransport").?, "Path already"));
    try t.expect(click.transportHint("InvalidTransportCell") == null);
    editor.settings.width = 3;
    click = editor.selection(&map, .{ 21, 0, 21 });
    try t.expect(!click.alreadyPaved(&map));
    const drag = editor.selection(&map, .{ 9, 0, 9 }).withDrag(click);
    for (9..12) |z| @memset(map.flags[z * 16 + 3 ..][0..9], park.map.PATH);
    try t.expect(!drag.alreadyPaved(&map));
    for (3..9) |z| @memset(map.flags[z * 16 + 3 ..][0..3], park.map.PATH);
    try t.expect(drag.alreadyPaved(&map));
    map.flags[map.index(3, 3)] = park.map.ROAD;
    try t.expect(!drag.alreadyPaved(&map));
    editor.cycle(false);
    const lift = editor.selection(&map, .{ 1, 0, 1 });
    try t.expectEqualStrings("No path here to lift.", lift.transportHint("MissingTransport").?);
}

test "jump to the landing stops following and puts the cursor above the selected surface" {
    const t = std.testing;
    var map: Map = undefined;
    map.init();
    defer map.deinit();
    try flatIsland(&map);
    var orbit = Orbit{ .target = .{ 0, 0, 0 }, .distance = 50, .extent = 32, .follow = 123 };
    var editor = Editor{ .active = true };
    editor.landing(&map, &orbit);
    try t.expectEqual(null, orbit.follow);
    try t.expectEqual(geo.Vec{ 17, 2.5, 15 }, orbit.target);
    try t.expectEqual(@as(f32, std.math.pi), orbit.yaw);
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
            try t.expect(mesh.marks.items.len > 0);
            for (mesh.marks.items) |mark| for ([_]geo.Vec{ mark.a, mark.b }) |at| {
                try t.expect(at[1] > 2.5);
                if (current.brush.edge) {
                    // BuildTool rounds half cells toward the next vertex for
                    // new panels. Gate and removal tools use the near edge.
                    const snapped = current.brush.tool == .fence or current.brush.tool == .high_fence;
                    const along: usize = if (current.vertical) 2 else 0;
                    const across: usize = if (current.vertical) 0 else 2;
                    const line = orbit.target[across] + @as(f32, if (snapped) 1 else -1);
                    const start = orbit.target[along] - 1;
                    const end = start + 2 * @as(f32, @floatFromInt(current.action().length));
                    try t.expect(@abs(at[across] - line) < 0.1);
                    try t.expect(at[along] > start - 0.1 and at[along] < end + 0.1);
                }
            };
        }
        editor.cycle(false);
    }

    // Lifting a deck highlights all connected tiles but leaves the
    // differently oriented crossing next to them alone.
    const first = map.index(8, 7);
    @memset(map.bridge[first..][0..3], park.map.BRIDGE_FOOT);
    @memset(map.deck[first..][0..3], 4);
    map.bridge[first + 3] = park.map.BRIDGE_FOOT | park.map.BRIDGE_ALONG_Z;
    for (brushes, 0..) |b, i| {
        if (b.tool == .remove_bridge) editor.index = i;
    }
    mesh.clear();
    try editor.selection(&map, orbit.target).draw(&mesh, &map);
    var farthest: f32 = 0;
    for (mesh.marks.items) |line| farthest = @max(farthest, line.a[0], line.b[0]);
    try t.expectApproxEqAbs(@as(f32, 22), farthest, 0.2);
}

test "road and track brushes publish complete pieces then lift them by a single lane" {
    const t = std.testing;
    var grid = try @import("../world/world_grid.zig").Grid.init(t.allocator, 16, 2, 0);
    defer grid.deinit();
    const transport = @import("../world/edit_transport.zig");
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

test "every landscape action is reachable and drags use the press, width and map limits" {
    const t = std.testing;
    var map: Map = undefined;
    map.init();
    defer map.deinit();
    map.n = 128;
    map.field.cell = 2;
    var seen: std.EnumSet(@FieldType(Action, "tool")) = .empty;
    for (brushes, 0..) |b, index| {
        if (b.extra == .regular) {
            try t.expect(!seen.contains(b.tool));
            seen.insert(b.tool);
        }
        var editor = Editor{ .index = index };
        if (b.grading()) {
            const round = editor.selection(&map, .{ 12.5, 0, 30.25 }).round.?;
            try t.expectEqual(6.25, round.x);
            try t.expectEqual(if (b.extra == .pond) @as(f64, 3) else 2.5, round.radius());
            editor.settings.rectangular = true;
        }
        editor.adjust(100);
        editor.variant(-1);
        const near: geo.Vec = .{ 3, 0, 13 };
        const far: geo.Vec = .{ 255, 0, 19 };
        var anchor = editor.selection(&map, far);
        const click = anchor.action();
        try t.expect(click.x + click.width <= map.n and click.z + click.depth <= map.n);
        if (b.edge) try t.expect(click.x + click.length <= map.n);
        anchor.level = 8.5;
        const drag = editor.selection(&map, near).withDrag(anchor);
        const a = drag.action();
        if (drag.route) |r| {
            try t.expect(r.x > r.to_x and r.z > r.to_z);
            try t.expectEqual(9, r.z);
            try t.expectEqual(6, r.to_z);
        }
        try t.expect(a.x + a.width <= map.n and a.z + a.depth <= map.n);
        switch (b.tool) {
            .road, .track => try t.expect(a.width == (if (b.width == 4) @as(u16, 128) else 127) and a.depth == b.width and drag.route != null),
            .bridge_road, .bridge_track, .bridge_foot => try t.expect(a.x == 68 and a.width == 60 and a.depth == b.width),
            .fence, .high_fence => try t.expect(a.length == 126 and a.axis == .x and a.x == 2 and a.z == 10),
            .remove_fence => try t.expect(a.length == 127 and a.axis == .x and a.x == 1 and a.z == 9),
            .gate => try t.expect(!anchor.draggable() and click.x == 126 and click.length == 2),
            .level => try t.expect(a.width == 127 and a.depth == 19 and a.amount == 8.5),
            .rock => try t.expect(a.size == 7 and a.shape == b.shapes()[b.shapes().len - 1]),
            .raise, .lower => try t.expect(a.amount == 0.75),
            else => {},
        }
        if (!b.edge and !b.bridge()) continue;
        editor.rotate();
        const vertical = editor.selection(&map, .{ 249, 0, 43 }).withDrag(editor.selection(&map, far)).action();
        if (b.bridge()) try t.expect(vertical.x + vertical.width == map.n and vertical.depth == 13);
        if (b.edge) try t.expect(vertical.axis == .z and vertical.length == (if (b.tool == .gate) @as(u16, 2) else if (b.tool == .fence or b.tool == .high_fence) @as(u16, 12) else 13));
    }
    try t.expectEqual(@TypeOf(seen).len, seen.count());
}

test "construction feedback keeps placement advice after a rejected click" {
    const t = std.testing;
    const hints = @import("../ui/management/estimate.zig");
    try t.expectEqualStrings("Leave open ground on both sides of the gate.", hints.reason(error.BlockedGate, false));
    try t.expectEqualStrings(hints.reason(error.GiantTooClose, false), hints.rejected("GiantTooClose", false));
    try t.expectEqualStrings("Not enough cash. Check Finances.", hints.rejected("InsufficientFunds", false));
    try t.expectEqualStrings("A park with an entrance needs its headquarters.", hints.rejected("HeadquartersRequired", true));
    try t.expectEqualStrings("Dry sections only. Develop bridges in Engineering.", hints.routeWarning(error.DevelopmentRequired));
    try t.expectEqualStrings("Drag to dry ground on the far side for a bridge.", hints.routeWarning(error.BridgeBankRequired));
}

test "fence drags use the nearest two vertices and the horizontal axis on ties" {
    const t = std.testing;
    var map: Map = undefined;
    map.init();
    defer map.deinit();
    map.n = 128;
    map.field.cell = 2;
    var editor = Editor{ .vertical = true };
    for (brushes, 0..) |b, index| {
        if (b.tool != .fence and b.tool != .high_fence) continue;
        editor.index = index;
        const at = editor.selection(&map, .{ 4.2, 0, 6.2 });
        const diag = editor.selection(&map, .{ 14, 0, 16 }).withDrag(at).action();
        try t.expect(diag.axis == .x and diag.x == 2 and diag.z == 3 and diag.length == 5);
        const one = editor.selection(&map, .{ 5.8, 0, 6.2 }).withDrag(at).action();
        try t.expect(one.axis == .x and one.length == 1);
        const edge = editor.selection(&map, .{ 256, 0, 256 });
        const reverse = editor.selection(&map, .{ 255.8, 0, 252 }).withDrag(edge).action();
        try t.expect(reverse.x == 128 and reverse.z == 126 and reverse.axis == .z and reverse.length == 2);
    }
}

test "paint radius follows the pointer along a clipped shoreline" {
    const t = std.testing;
    var map: Map = undefined;
    map.init();
    defer map.deinit();
    map.n = 128;
    map.field.cell = 2;
    for (brushes, 0..) |b, index| {
        if (b.extra != .grass and b.extra != .bulldoze) continue;
        var editor = Editor{ .index = index };
        if (b.extra == .bulldoze) {
            const a = editor.selection(&map, .{ 98.5, 0, 60.5 });
            const z = editor.selection(&map, .{ 156.5, 0, 102.5 });
            const cleared = z.withDrag(a).action();
            try t.expect(cleared.x == 49 and cleared.z == 30 and cleared.width == 30 and cleared.depth == 22);
            try t.expectEqualDeep(cleared, a.withDrag(z).action());
        }
        editor.adjust(4);
        const selected = editor.selection(&map, .{ 0.5, 0, 255 });
        const a = selected.action();
        try t.expect(selected.paintable() and !selected.draggable());
        try t.expect(a.x == 0 and a.z == 123 and a.width == 5 and a.depth == 5);
        try t.expect(selected.disc().?.contains(0, 123));
        try t.expect(!selected.disc().?.contains(4, 123));
    }
}
