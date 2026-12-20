//! Rebuild the hand-designed grounds from the editable survey. Publish the
//! real park layers together so access, regions, gates and feeders agree.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Draft = @import("../../world/edit.zig").Draft;
const fence = @import("../../world/edit_fence.zig");
const site = @import("../buildings/building_site.zig");
const records = @import("../buildings/building_records.zig");
const construction = @import("../buildings/construction.zig");
const Text = []const u8;
const n = 256;
const Structure = struct {
    fences: []const struct { axis: fence.Axis, x: u16, z: u16, length: u16, high: bool },
    gates: []const fence.Edge,
    bridges: []const struct { x: u16, z: u16, code: u8, deck: f32 },
    rocks: []const struct { x: u16, z: u16, shape: u8, size: u8 },
    stops: []const [2]u16,
};
pub const Lot = struct { kind: Text, x: u16, z: u16, turn: u8, broken: bool = false, wear: u8 = 0 };

fn index(x: usize, z: usize) !usize {
    if (x >= n or z >= n) return error.BadShowcaseCell;
    return z * n + x;
}

fn terrain(draft: *Draft) !void {
    const g = &draft.grid;
    if (g.h.n != n) return error.BadShowcaseSize;
    var heights = std.mem.tokenizeAny(u8, @import("content").file("examples/showcase/grades.csv"), "\n\r");
    for (0..n + 1) |z| {
        var cells = std.mem.splitScalar(u8, heights.next() orelse return error.BadShowcaseGrades, ',');
        for (0..n + 1) |x| {
            const val = try std.fmt.parseFloat(f32, cells.next() orelse return error.BadShowcaseGrades);
            if (!std.math.isFinite(val)) return error.BadShowcaseGrades;
            g.heights[z * (n + 1) + x] = val;
        }
        if (cells.next() != null) return error.BadShowcaseGrades;
    }
    if (heights.next() != null) return error.BadShowcaseGrades;
    g.updateWater();
    var lines = std.mem.tokenizeAny(u8, @import("content").file("examples/showcase/layout.txt"), "\n\r");
    for (0..n) |z| {
        const line = lines.next() orelse return error.BadShowcasePlan;
        if (line.len != n) return error.BadShowcasePlan;
        for (line, z * n..) |cell, i| {
            // Wild ground the park left alone keeps the island's own trees,
            // rocks and heights from its stored ground.
            if (cell == ',') continue;
            g.tree[i] = 0;
            switch (cell) {
                '.' => {},
                't' => g.tree[i] = park.map.TREE,
                'T' => g.tree[i] = park.map.TREE_GIANT,
                '#', '!' => {
                    g.path[i] = 1;
                    g.bollard[i] = @intFromBool(cell == '!');
                },
                '=', 'X' => {
                    g.road[i] = 1;
                    g.path[i] = @intFromBool(cell == 'X');
                },
                '+', '*' => {
                    g.track[i] = 1;
                    g.mid[i] = @intFromBool(cell == '*');
                },
                else => return error.BadShowcasePlan,
            }
            draft.changed[i] = .{ .op = if (g.tree[i] == 0) .clear else .plant };
        }
    }
    if (lines.next() != null) return error.BadShowcasePlan;
}

fn structures(draft: *Draft, src: Structure) !void {
    const g = &draft.grid;
    for (src.bridges) |b| {
        const i = try index(b.x, b.z);
        g.bridge[i] = b.code;
        g.deck[i] = b.deck;
    }
    for (src.rocks) |r| {
        const i = try index(r.x, r.z);
        draft.changed[i] = .{ .op = .rock, .shape = r.shape, .size = r.size };
    }
    for (src.fences) |f| {
        errdefer std.log.err("Fence {s} {d},{d}", .{ @tagName(f.axis), f.x, f.z });
        try fence.apply(g, if (f.high) .high_fence else .fence, f.axis, f.x, f.z, f.length);
    }
    // A manual gate occupies two consecutive edges. Track gates are derived
    // by the normal map bake, and must never be recorded as manual openings.
    if (src.gates.len % fence.gate_width != 0) return error.BadShowcaseGate;
    var at: usize = 0;
    while (at < src.gates.len) : (at += fence.gate_width) {
        const a = src.gates[at];
        const b = src.gates[at + 1];
        if (a.axis != b.axis or b.x != a.x + @as(usize, @intFromBool(a.axis == .x)) or
            b.z != a.z + @as(usize, @intFromBool(a.axis == .z))) return error.BadShowcaseGate;
        try fence.apply(g, .gate, a.axis, a.x, a.z, fence.gate_width);
    }
    const links = try g.arena.allocator().alloc(i32, src.stops.len);
    for (src.stops, links) |stop, *link| {
        const i = try index(stop[0], stop[1]);
        if (g.path[i] == 0) return error.BadShowcaseStop;
        link.* = @intCast(i);
    }
    g.links = links;
}

// The surveyed terrain has a few neighboring lots set at different
// elevations. Zig requires a level plane at all four corners of every
// foundation cell. Touching foundations therefore need a common level,
// including at a single shared corner. Only those corners may be changed.
const Foundations = struct {
    const Group = struct { parent: usize, sum: f64 = 0, count: usize = 0 };
    const Corner = struct { owner: ?usize = null, shared: bool = false };
    stride: usize,
    groups: []Group,
    corners: []Corner,

    fn init(a: std.mem.Allocator, count: usize, stride: usize) !Foundations {
        const groups = try a.alloc(Group, count);
        for (groups, 0..) |*g, i| g.* = .{ .parent = i };
        const corners = try a.alloc(Corner, stride * stride);
        @memset(corners, .{});
        return .{ .stride = stride, .groups = groups, .corners = corners };
    }

    fn group(self: Foundations, owner: usize) *Group {
        var i = owner;
        while (self.groups[i].parent != i) i = self.groups[i].parent;
        return &self.groups[i];
    }

    fn claim(self: Foundations, lot: usize, x: usize, z: usize) void {
        const c = &self.corners[z * self.stride + x];
        if (c.owner) |previous| {
            self.group(previous).parent = lot;
            c.shared = true;
        }
        c.owner = lot;
    }

    fn settle(self: Foundations, heights: []f32) !void {
        // Ignore narrow joins when choosing the common grade. Count each
        // unshared surface point once, even when adjacent lots differ in size.
        for (self.corners, heights) |c, h| {
            if (c.shared) continue;
            const g = self.group(c.owner orelse continue);
            g.sum += h;
            g.count += 1;
        }
        for (self.corners, heights) |c, *h| {
            const g = self.group(c.owner orelse continue);
            if (g.count == 0) return error.BadShowcaseFoundation;
            h.* = @floatCast(g.sum / @as(f64, @floatFromInt(g.count)));
        }
    }
};

pub fn buildings(s: *Simulation, draft: *Draft, rows: []const Lot, open: bool) !void {
    const size: usize = draft.grid.h.n;
    const data = s.catalog.?.data();
    var lots = records.Table{ .open = open };
    defer lots.deinit(s.allocator);
    const foundations = try Foundations.init(draft.grid.arena.allocator(), rows.len, size + 1);
    for (rows, 0..) |src, lot| {
        errdefer std.log.err("Showcase {s} at {d},{d}", .{ src.kind, src.x, src.z });
        if (src.turn > 3 or src.x >= size or src.z >= size) return error.InvalidBuildingSite;
        const kind = try records.typeIndex(data, src.kind);
        const b = &data.buildings[kind];
        const loc = records.Site{ .x = src.x, .z = src.z, .rotation = src.turn };
        if (b.kind == .ruin and s.isReserve()) {
            if (lot >= records.limit) return error.BuildingLimit;
            try lots.rows.append(s.allocator, .{ .id = lots.next_id, .kind = kind, .site = loc, .started = 0, .ready = 0 });
            lots.next_id += 1;
        } else _ = try lots.add(s.allocator, data, kind, loc, 0);
        const w, const d = site.dimensions(b, src.turn);
        if (lots.rows.items[lot].canBreak(data)) {
            lots.rows.items[lot].broken = src.broken;
            lots.rows.items[lot].wear = src.wear;
        }
        if (src.x + w > size or src.z + d > size) return error.InvalidBuildingSite;
        for (0..d + 1) |dz| for (0..w + 1) |dx| {
            foundations.claim(lot, src.x + dx, src.z + dz);
        };
        for (0..d) |dz| for (0..w) |dx| {
            const i = (src.z + dz) * size + src.x + dx;
            if (draft.grid.built[i] != 0) return error.OverlappingLots;
            draft.grid.built[i] = site.builtCode(b, src.turn, dx, dz);
        };
    }
    if (lots.count(data, .entrance, s.time.tick) == 0) lots.open = false;
    try foundations.settle(draft.grid.heights);
    draft.grid.updateWater();
    @import("../buildings/dome.zig").reconnect(&lots, data);
    try construction.commit(s, draft, &lots);
    construction.refreshStock(s);
}

pub fn publish(s: *Simulation) !void {
    var draft = try Draft.init(s);
    defer draft.deinit();
    const a = draft.grid.arena.allocator();
    const assets = try std.json.parseFromSliceLeaky(Structure, a, @import("content").file("examples/showcase/structures.json"), .{});
    const lots = try std.json.parseFromSliceLeaky([]const Lot, a, @import("content").file("examples/showcase/buildings.json"), .{});
    try terrain(&draft);
    try structures(&draft, assets);
    try buildings(s, &draft, lots, true);
}
