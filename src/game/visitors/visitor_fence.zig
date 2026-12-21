//! A fence section, the joined line and the exhibits that use it. These
//! queries are previews. Only an accepted edit command changes the park.
const std = @import("std");
const park = @import("park");
const fence = @import("../../world/edit_fence.zig");
const ops = @import("../staff/operation_fence.zig");
const edit = @import("../../world/edit.zig");
const Sim = @import("../simulation/simulation.zig").Simulation;
const Edge = fence.Edge;
const Planes = ops.Planes;
const Allocator = std.mem.Allocator;
const HZ = @import("../../integration/clock.zig").HZ;
const line_limit = 20_000; // ParkMap.fence_run
pub const whole_line = -1;
pub const one_section = -2;

fn around(x: usize, z: usize) [4]Edge {
    return .{
        .{ .axis = .x, .x = x, .z = z },
        .{ .axis = .x, .x = x, .z = z + 1 },
        .{ .axis = .z, .x = x, .z = z },
        .{ .axis = .z, .x = x + 1, .z = z },
    };
}

fn neighbors(edge: Edge, n: usize) [8]?Edge {
    var out: [8]?Edge = @splat(null);
    for (0..2) |side| {
        const x = edge.x + if (edge.axis == .x) side else 0;
        const z = edge.z + if (edge.axis == .z) side else 0;
        const i = 4 * side;
        if (x > 0) out[i] = .{ .axis = .x, .x = x - 1, .z = z };
        if (x < n) out[i + 1] = .{ .axis = .x, .x = x, .z = z };
        if (z > 0) out[i + 2] = .{ .axis = .z, .x = x, .z = z - 1 };
        if (z < n) out[i + 3] = .{ .axis = .z, .x = x, .z = z };
    }
    return out;
}

fn index(p: Planes, e: Edge) usize {
    return e.index(p.n) + if (e.axis == .x) @as(usize, 0) else p.len;
}

pub fn pick(s: *const Sim, x: f64, z: f64) ?u32 {
    if (s.isReserve() or s.input.map.len == 0 or s.economy == null) return null;
    const edge = near(s, x, z, 0.38 * park.world.get().map.cellSize(), .inspect) orelse return null;
    return @intCast(edge.id());
}

/// A breach still has an inspector and a repair action. The bulldozer
/// selects only intact fence panels, as in ParkMap.fence_edge_near.
pub fn near(s: *const Sim, x: f64, z: f64, tolerance: f64, mode: enum { inspect, bulldoze }) ?Edge {
    if (s.input.map.len == 0) return null;
    const map = &park.world.get().map;
    const u = x / map.cellSize();
    const v = z / map.cellSize();
    const n: f64 = @floatFromInt(map.n);
    if (!(u >= 0 and v >= 0 and u <= n and v <= n) or n == 0) return null;
    const p = Planes.read(s.input.map);
    const col = @min(n - 1, @floor(u));
    const row = @min(n - 1, @floor(v));
    var found: ?Edge = null;
    var nearest = tolerance / map.cellSize();
    for (around(@intFromFloat(col), @intFromFloat(row)), [_]f64{ v - row, row + 1 - v, u - col, col + 1 - u }) |e, distance| {
        if (distance >= nearest) continue;
        const hp = p.health(index(p, e));
        if (hp == 0 or (mode == .bulldoze and hp < 0)) continue;
        found = e;
        nearest = distance;
    }
    return found;
}

fn sides(e: Edge) [2]i32 {
    const map = &park.world.get().map;
    const cells = e.cells(@intCast(map.n));
    return .{ if (cells[0]) |i| map.region[i] else -1, if (cells[1]) |i| map.region[i] else -1 };
}

/// The native flood admits some bridge cells. Fence continuations follow
/// the ground under them, as in ParkMap._roams.
fn blocked(e: Edge) u8 {
    const map = &park.world.get().map;
    var count: u8 = 0;
    for (e.cells(@intCast(map.n))) |cell| {
        if (cell == null or map.flags[cell.?] & (park.map.WATER | park.map.BUILT) != 0) count += 1;
    }
    return count;
}

pub const Section = struct {
    high: bool,
    hp: f32,
    full: f32,
    gate: bool,
    open: bool,
    regions: [2]i32,
};

pub fn section(s: *const Sim, id: u32) ?Section {
    if (s.isReserve() or s.input.map.len == 0 or s.economy == null) return null;
    const p = Planes.read(s.input.map);
    _ = ops.cell(id, p.n) orelse return null;
    const e = Edge.decode(id);
    const i = index(p, e);
    const hp = p.health(i);
    if (hp == 0) return null;
    const map = &park.world.get().map;
    map.settle();
    const local = e.index(p.n);
    return .{
        .high = p.kinds[i] == 1,
        .hp = @max(0, hp),
        .full = fence.health[p.kinds[i]],
        .gate = (if (e.axis == .x) map.gate_h else map.gate_v)[local] != 0,
        .open = (if (e.axis == .x) map.open_h else map.open_v)[local] != 0,
        .regions = sides(e),
    };
}

pub const Survey = struct {
    sections: u32 = 0,
    high: u32 = 0,
    damaged: u32 = 0,
    destroyed: u32 = 0,
    partial: bool = false,

    pub fn ordinary(self: Survey) u32 {
        return self.sections - self.high;
    }

    pub fn price(self: Survey, s: *const Sim) u64 {
        return self.ordinary() * @import("../economy/economy_land.zig").upgradeCost(s.catalog.?.data().settings.cost_fence);
    }
};

// Hash membership and stable traversal order. All scratch storage comes
// from the same short-lived arena and never enters a save or a UI record.
const Set = struct {
    seen: std.AutoHashMapUnmanaged(u32, void) = .empty,
    ids: std.ArrayList(u32) = .empty,
    partial: bool = false,

    fn add(self: *Set, a: Allocator, e: Edge) !void {
        const id: u32 = @intCast(e.id());
        if (!(try self.seen.getOrPut(a, id)).found_existing) try self.ids.append(a, id);
    }

    fn survey(self: Set, p: Planes) Survey {
        var result: Survey = .{ .sections = @intCast(self.ids.items.len), .partial = self.partial };
        for (self.ids.items) |id| {
            const i = index(p, Edge.decode(id));
            const hp = p.health(i);
            if (hp < 0) result.destroyed += 1 else if (hp < fence.health[p.kinds[i]]) result.damaged += 1;
            result.high += p.kinds[i];
        }
        return result;
    }
};

fn line(a: Allocator, p: Planes, e: Edge) !Set {
    var set: Set = .{};
    try set.add(a, e);
    var pos: usize = 0;
    while (pos < set.ids.items.len) : (pos += 1) {
        for (neighbors(Edge.decode(set.ids.items[pos]), p.n)) |candidate| {
            const next = candidate orelse continue;
            if (p.health(index(p, next)) == 0) continue;
            if (set.ids.items.len == line_limit and !set.seen.contains(@intCast(next.id()))) {
                set.partial = true;
                return set;
            }
            try set.add(a, next);
        }
    }
    return set;
}

/// Start with the perimeter of the flood. Follow a straight line past a
/// building or along a bank. Only turn corners if both sides are blocked.
fn perimeter(a: Allocator, p: Planes, r: i32) !Set {
    const map = &park.world.get().map;
    const info = map.regionInfo(r) orelse return error.NoExhibit;
    var set: Set = .{};
    for (info.cells) |cell| {
        const i: usize = @intCast(cell);
        for (around(i % p.n, i / p.n)) |e| {
            if (p.health(index(p, e)) <= 0) continue;
            const pair = sides(e);
            if (pair[0] != pair[1]) try set.add(a, e);
        }
    }
    var pos: usize = 0;
    while (pos < set.ids.items.len) : (pos += 1) {
        const current = Edge.decode(set.ids.items[pos]);
        for (neighbors(current, p.n)) |candidate| {
            const next = candidate orelse continue;
            if (set.seen.contains(@intCast(next.id())) or p.health(index(p, next)) <= 0) continue;
            const wet = blocked(next);
            if (wet == 2 or (wet == 1 and next.axis == current.axis)) try set.add(a, next);
        }
    }
    return set;
}

/// Follow the same continuation rule in reverse from the section being
/// inspected. A shared divider can lead to an exhibit on each side,
/// including on opposite banks of a pond.
fn enclosed(a: Allocator, p: Planes, e: Edge) ![2]?i32 {
    var result: [2]?i32 = @splat(null);
    if (p.health(index(p, e)) <= 0) return result;
    const map = &park.world.get().map;
    var set: Set = .{};
    try set.add(a, e);
    var pos: usize = 0;
    while (pos < set.ids.items.len) : (pos += 1) {
        const current = Edge.decode(set.ids.items[pos]);
        const pair = sides(current);
        if (pair[0] != pair[1]) for (pair) |r| {
            if (result[0] == r or !map.isExhibit(r)) continue;
            if (result[0] == null) result[0] = r else {
                result[1] = r;
                return result;
            }
        };
        const wet = blocked(current);
        if (wet == 0) continue;
        for (neighbors(current, p.n)) |candidate| {
            const next = candidate orelse continue;
            if (wet == 1 and next.axis != current.axis) continue;
            if (p.health(index(p, next)) > 0) try set.add(a, next);
        }
    }
    return result;
}

pub const Exhibit = struct {
    id: i32,
    tiles: usize,
    survey: Survey,
};

pub const Snapshot = struct {
    edge: ?u32 = null,
    seed: u64 = 0,
    stamp: u64 = 0,
    tick: u64 = 0,
    run: Survey = .{},
    exhibits: [2]?Exhibit = @splat(null),

    /// The selected section's health is read every frame. Recount
    /// damage on neighboring sections at most once a game second.
    pub fn refresh(self: *Snapshot, s: *const Sim, id: u32) !void {
        if (self.edge == id and self.seed == s.input.seed and self.stamp == s.input.graph_version and
            s.time.tick >= self.tick and s.time.tick - self.tick < HZ) return;
        _ = section(s, id) orelse return error.NoFence;
        var arena = std.heap.ArenaAllocator.init(s.allocator);
        defer arena.deinit();
        const a = arena.allocator();
        const p = Planes.read(s.input.map);
        const e = Edge.decode(id);
        var next: Snapshot = .{ .edge = id, .seed = s.input.seed, .stamp = s.input.graph_version, .tick = s.time.tick, .run = (try line(a, p, e)).survey(p) };
        for (try enclosed(a, p, e), 0..) |region, i| {
            const r = region orelse continue;
            next.exhibits[i] = .{ .id = r, .tiles = park.world.get().map.regionInfo(r).?.cells.len, .survey = (try perimeter(a, p, r)).survey(p) };
        }
        self.* = next;
    }
};

pub const Quote = struct {
    edge: u32,
    region: i32,
    stamp: u64,
    cost: u64,
};

fn order(_: void, lhs: u32, rhs: u32) bool {
    const x = Edge.decode(lhs);
    const y = Edge.decode(rhs);
    if (x.axis != y.axis) return x.axis == .x;
    if (x.axis == .x) return lhs < rhs;
    return if (x.x == y.x) x.z < y.z else x.x < y.x;
}

/// Dave and the inspector must agree on the parts of a divider that
/// belong to an exhibit, including continuations across a pond.
pub fn exhibitOffer(s: *const Sim, region: i32) !?Quote {
    var arena = std.heap.ArenaAllocator.init(s.allocator);
    defer arena.deinit();
    const p = Planes.read(s.input.map);
    const set = try perimeter(arena.allocator(), p, region);
    const total = set.survey(p);
    if (total.ordinary() == 0) return null;
    return .{ .edge = set.ids.items[0], .region = region, .stamp = s.input.graph_version, .cost = total.price(s) };
}

pub fn upgrade(s: *Sim, q: Quote) !void {
    // Finish commands already on this tick before checking the quote.
    try s.flush();
    var arena = std.heap.ArenaAllocator.init(s.allocator);
    defer arena.deinit();
    try s.submit(.{ .edit = try upgradePlan(s, q, arena.allocator()) });
}

/// The caller owns the scratch arena and submits one transaction. An
/// adviser is already executing a command, so must never flush the queue.
pub fn upgradePlan(s: *const Sim, q: Quote, a: Allocator) ![]const edit.Action {
    if (s.input.graph_version != q.stamp) return error.QuoteChanged;
    _ = section(s, q.edge) orelse return error.NoFence;
    const e = Edge.decode(q.edge);
    const p = Planes.read(s.input.map);
    var set: Set = .{};
    switch (q.region) {
        one_section => try set.add(a, e),
        whole_line => set = try line(a, p, e),
        else => {
            const regions = try enclosed(a, p, e);
            if (regions[0] != q.region and regions[1] != q.region) return error.QuoteChanged;
            set = try perimeter(a, p, q.region);
        },
    }
    const total = set.survey(p);
    if (total.partial) return error.InvalidEditCount;
    if (total.ordinary() == 0 or total.price(s) != q.cost) return error.QuoteChanged;

    // Coalesce adjacent sections to keep large exhibit changes within
    // the edit command limit. Existing high fences are never patched or
    // billed by upgrading the exhibit next door.
    var actions: std.ArrayList(edit.Action) = .empty;
    std.mem.sortUnstable(u32, set.ids.items, {}, order);
    for (set.ids.items) |id| {
        const part = Edge.decode(id);
        if (p.kinds[index(p, part)] != 0) continue;
        if (actions.getLastOrNull()) |last| {
            if (last.axis == part.axis and (if (last.axis == .x)
                last.z == part.z and last.x + last.length == part.x
            else
                last.x == part.x and last.z + last.length == part.z))
            {
                actions.items[actions.items.len - 1].length += 1;
                continue;
            }
        }
        if (actions.items.len == edit.max_actions) return error.InvalidEditCount;
        try actions.append(a, .{ .tool = .high_fence, .axis = part.axis, .x = @intCast(part.x), .z = @intCast(part.z) });
    }
    return actions.items;
}
