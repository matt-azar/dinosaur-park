//! Derived transit data. Standalone buses stay on connected road cells,
//! including road bridges, and never cross a fence or gate. Depots on
//! different road components cannot share a line or exchange passengers.
const std = @import("std");
const park = @import("park");
const catalog = @import("../../integration/catalog.zig");
const records = @import("../buildings/building_records.zig");
const site = @import("../buildings/building_site.zig");
const Graph = @import("../visitors/visitor_path.zig").Graph;
const Allocator = std.mem.Allocator;
const Map = park.map.Map;

const group_range = 24;
const bus_speed = 10.5; // meters/second
const dwell = 9.0; // estimated time per stop, including braking
const change = 8.0;
const stop_walk = 40;
const ride_weight = 0.5;
const History = @import("../visitors/visitor_transit.zig").History;
const Simulation = @import("../simulation/simulation.zig").Simulation;

pub const Stop = struct {
    id: u32,
    walk: i32,
    road: i32,
    owner: usize = 0, // index of the stop's own line (other lines can also call)

    fn less(_: void, a: Stop, b: Stop) bool {
        return if (a.walk == b.walk) a.id < b.id else a.walk < b.walk;
    }
};

pub const Line = struct {
    id: u32,
    stops: []const u32,
    depots: []const u32,
    buses: u32,
    times: []const f64, // cumulative seconds to the departure at each stop
    lap: f64,
    parent: ?usize,
    hub: u32, // shared stop on the parent line
    depth: usize,

    pub fn gap(l: Line) f64 {
        return l.lap / @as(f64, @floatFromInt(l.buses));
    }

    pub fn index(l: Line, lot: u32) ?usize {
        return std.mem.findScalar(u32, l.stops, lot);
    }

    pub fn next(l: Line, lot: u32) ?u32 {
        const i = l.index(lot) orelse return null;
        return l.stops[(i + 1) % l.stops.len];
    }
};

pub const Trip = struct {
    line: u32 = 0, // first leg's line and stop IDs
    board: u32 = 0,
    alight: u32 = 0,
    final: u32 = 0, // last stop after any changes
    seconds: f64 = 0, // elapsed time, including both walks for plan()
    cost: f64 = 0, // same, with seated time discounted
    walk_to: f64 = 0,
    wait: f64 = 0, // first wait

    fn append(trip: *Trip, l: Line, from: u32, to: u32, prepend: bool, history: ?*const History) void {
        if (from == to) return;
        const i = l.index(from).?;
        const j = l.index(to).?;
        const ride = if (history) |h| h.duration(l, i, j) else l.times[j] - l.times[i] + (if (i > j) l.lap else 0);
        const pause = if (history) |h| h.gap(l) * 0.5 else l.gap() * 0.5;
        const transfer_time: f64 = if (trip.line == 0) 0 else change;
        if (trip.line == 0 or prepend) {
            trip.line = l.id;
            trip.board = from;
            trip.alight = to;
            trip.wait = pause;
        }
        trip.seconds += pause + transfer_time + ride;
        trip.cost += pause + transfer_time + ride * ride_weight;
    }
};

// Component labels are cell index + 1. Zero means no surface here.
const Layer = struct {
    labels: []u32 = &.{},

    fn init(a: Allocator, count: usize) !Layer {
        const labels = try a.alloc(u32, count);
        @memset(labels, 0);
        return .{ .labels = labels };
    }
    fn add(l: Layer, i: usize) void {
        l.labels[i] = @intCast(i + 1);
    }
    fn root(l: Layer, i: usize) u32 {
        var id = l.labels[i];
        while (id != 0 and l.labels[id - 1] != id) {
            l.labels[id - 1] = l.labels[l.labels[id - 1] - 1];
            id = l.labels[id - 1];
        }
        return id;
    }
    fn join(l: Layer, i: usize, j: usize) void {
        const x = l.root(i);
        const y = l.root(j);
        if (x != 0 and y != 0) l.labels[@max(x, y) - 1] = @min(x, y);
    }
    fn settle(l: Layer) void {
        for (l.labels, 0..) |*v, i| v.* = l.root(i);
    }
    fn label(l: Layer, cell: i32) u32 {
        return if (cell < 0 or cell >= l.labels.len) 0 else l.labels[@intCast(cell)];
    }
    fn linked(l: Layer, x: i32, y: i32) bool {
        const a = l.label(x);
        return a != 0 and a == l.label(y);
    }
};

const Paths = struct {
    guest: Layer = .{},
    staff: Layer = .{},

    pub fn visitorPoint(p: *Paths, i: usize, _: usize, _: usize) void {
        p.guest.add(i);
    }
    pub fn staffPoint(p: *Paths, i: usize, _: usize, _: usize) void {
        p.staff.add(i);
    }
    pub fn visitorLink(p: *Paths, i: usize, j: usize) void {
        p.guest.join(i, j);
    }
    pub fn staffLink(p: *Paths, i: usize, j: usize) void {
        p.staff.join(i, j);
    }
};

fn squared(n: i32, p: i32, q: i32) u32 {
    const x = @mod(p, n) - @mod(q, n);
    const z = @divTrunc(p, n) - @divTrunc(q, n);
    return @intCast(x * x + z * z);
}

fn distance(n: i32, p: i32, q: i32) f64 {
    return @sqrt(@as(f64, @floatFromInt(squared(n, p, q))));
}

const Roads = struct {
    n: i32 = 0,
    area: Layer = .{},
    links: []u8 = &.{},

    const Probe = struct { yaw: f64, mask: u8 };
    const probes = blk: {
        const xs = park.route.STEP_X;
        const zs = park.route.STEP_Z;
        std.debug.assert(xs.len == 8 and zs.len == xs.len);
        var seen: u8 = 0;
        var result: [xs.len / 2]Probe = undefined;
        var count: usize = 0;
        for (xs, zs, 0..) |x, z, k| {
            if (seen & bit(k) != 0) continue;
            var mask = bit(k);
            for (xs, zs, 0..) |dx, dz, reverse| {
                if (x == -dx and z == -dz) mask |= bit(reverse);
            }
            if (@popCount(mask) != 2 or mask & seen != 0) @compileError("each bus direction needs one reverse");
            result[count] = .{ .yaw = std.math.atan2(@as(f64, @floatFromInt(x)), @as(f64, @floatFromInt(z))), .mask = mask };
            count += 1;
            seen |= mask;
        }
        std.debug.assert(count == result.len);
        break :blk result;
    };

    fn init(a: Allocator, m: *const Map) !Roads {
        const n: usize = @intCast(m.n);
        const r = Roads{ .n = @intCast(n), .area = try Layer.init(a, n * n), .links = try a.alloc(u8, n * n) };
        @memset(r.links, 0);
        for (m.flags, 0..) |bits, i| {
            if (bits & park.map.ROAD != 0 and m.isDrivable(@intCast(i % n), @intCast(i / n))) r.area.add(i);
        }
        // The bus is symmetric, so four probes cover eight headings. Check
        // both ends of each edge. The motor sweeps the rounded bends.
        const fit = try a.alloc(u8, n * n);
        @memset(fit, 0);
        const bus = park.map.Shape{ .front = 4.2, .back = 4.2, .half = 0.75, .pivot = 0, .round = 0, .most = 0, .angle = 0 };
        for (r.area.labels, 0..) |label, i| {
            if (label == 0) continue;
            const center = m.cellCenter(@intCast(i % n), @intCast(i / n));
            for (probes) |probe| {
                if (m.bodyFence(center.x, center.z, probe.yaw, &.{bus}, park.map.BODY_ALL | park.map.BODY_WALLS) == 0)
                    fit[i] |= probe.mask;
            }
        }
        for (r.area.labels, 0..) |label, i| {
            if (label == 0) continue;
            const moves = park.route.busSteps(m, i % n, i / n);
            const at: i32 = @intCast(i);
            for (0..8) |k| {
                const mask = bit(k);
                if (moves & mask == 0) continue;
                const dx: i32 = @intCast(park.route.STEP_X[k]);
                const dz: i32 = @intCast(park.route.STEP_Z[k]);
                const to = at + dx + dz * r.n;
                if (r.area.label(to) == 0) continue;
                if (k >= 4 and (r.area.label(at + dx) == 0 or r.area.label(at + dz * r.n) == 0)) continue;
                if ((fit[i] & fit[@intCast(to)] & mask) == 0) continue;
                r.links[i] |= mask;
                if (k == 0 or k == 2 or k == 4 or k == 5) r.area.join(i, @intCast(to));
            }
        }
        r.area.settle();
        return r;
    }

    fn bit(i: usize) u8 {
        return @as(u8, 1) << @intCast(i);
    }

    const Hop = struct {
        cost: u32,
        tile: i32,
        fn order(_: void, a: Hop, b: Hop) std.math.Order {
            if (a.cost == b.cost) return std.math.order(a.tile, b.tile);
            return std.math.order(a.cost, b.cost);
        }
    };

    // For +X travel the right shoulder is +Z. Prefer the outside lane
    // when another lane can carry traffic in the other direction. Leave
    // a short straight approach when possible for the front and rear.
    fn weight(r: Roads, source: i32, target: i32, cell: i32, k: usize) u32 {
        const x = @abs(@mod(source, r.n) - @mod(target, r.n));
        const z = @abs(@divTrunc(source, r.n) - @divTrunc(target, r.n));
        const straight = if (x > z) k < 2 else k == 2 or k == 3;
        if (!straight and (squared(r.n, source, cell) <= 16 or squared(r.n, target, cell) <= 25)) return 75;
        if (k >= 4) return 15;
        const right = ([_]usize{ 2, 3, 1, 0 })[k];
        const mask = r.links[@intCast(cell)];
        if (mask & bit(right) == 0) return 10;
        return if (mask & bit(right ^ 1) == 0) 14 else 12;
    }

    // Dijkstra over paved cells only. Positive integer costs and cell
    // tie-breaking make the chosen lane independent of allocation order.
    fn route(r: Roads, a: Allocator, from: i32, to: i32) ![]i32 {
        if (!r.area.linked(from, to)) return &.{};
        if (from == to) return a.dupe(i32, &.{from});
        const best = try a.alloc(Hop, r.links.len);
        defer a.free(best);
        @memset(best, .{ .cost = std.math.maxInt(u32), .tile = -1 });
        var frontier = std.PriorityQueue(Hop, void, Hop.order).empty;
        defer frontier.deinit(a);
        try frontier.push(a, .{ .cost = 0, .tile = from });
        best[@intCast(from)].cost = 0;
        while (frontier.pop()) |here| {
            const i: usize = @intCast(here.tile);
            if (here.cost != best[i].cost) continue;
            if (here.tile == to) break;
            for (0..8) |k| {
                if (r.links[i] & bit(k) == 0) continue;
                const dest: i32 = here.tile + @as(i32, @intCast(park.route.STEP_X[k] + park.route.STEP_Z[k] * r.n));
                const prev = &best[@intCast(dest)];
                const cost = here.cost + r.weight(from, to, dest, k);
                if (cost >= prev.cost) continue;
                prev.* = .{ .cost = cost, .tile = here.tile };
                try frontier.push(a, .{ .cost = cost, .tile = dest });
            }
        }
        var count: usize = 1;
        var cursor = to;
        while (cursor != from) {
            cursor = best[@intCast(cursor)].tile;
            if (cursor < 0) return &.{};
            count += 1;
        }
        const result = try a.alloc(i32, count);
        cursor = to;
        while (count > 0) {
            count -= 1;
            result[count] = cursor;
            cursor = best[@intCast(cursor)].tile;
        }
        return result;
    }
};

// Scratch for one rebuild. Depots share a line if their lots are within
// 24 cells and their exits belong to the same road component.
const Depot = struct {
    id: u32,
    at: i32,
    road: i32,
    buses: u32,
    fn less(_: void, x: Depot, y: Depot) bool {
        return if (x.at == y.at) x.id < y.id else x.at < y.at;
    }
};

const Draft = struct {
    base: Depot,
    depots: std.ArrayList(u32) = .empty,
    stops: std.ArrayList(usize) = .empty, // indices in the sorted stop list
    buses: u32 = 0,
    parent: ?usize = null,
    nearest: u32 = std.math.maxInt(u32),
    own: usize = 0,
    other: usize = 0,
    depth: usize = 0,
    joined: bool = false,

    fn sort(d: *Draft, n: i32, stops: []const Stop) void {
        const ids = d.stops.items;
        var at = d.base.at;
        for (0..ids.len) |i| {
            var next = i;
            for (i + 1..ids.len) |j| {
                if (squared(n, at, stops[ids[j]].walk) < squared(n, at, stops[ids[next]].walk)) next = j;
            }
            std.mem.swap(usize, &ids[i], &ids[next]);
            at = stops[ids[i]].walk;
        }
        if (ids.len < 4) return;
        // Fixed first stop. Avoid crossing legs by reversing the interval.
        for (0..50) |_| {
            var improved = false;
            for (1..ids.len - 1) |i| {
                for (i + 1..ids.len) |j| {
                    const x = stops[ids[i - 1]].walk;
                    const y = stops[ids[i]].walk;
                    const z = stops[ids[j]].walk;
                    const w = stops[ids[(j + 1) % ids.len]].walk;
                    if (distance(n, x, z) + distance(n, y, w) < distance(n, x, y) + distance(n, z, w) - 0.01) {
                        std.mem.reverse(usize, ids[i .. j + 1]);
                        improved = true;
                    }
                }
            }
            if (!improved) break;
        }
    }

    fn publish(d: Draft, a: Allocator, stops: []const Stop, n: i32, cell: f64) !Line {
        const ids = try a.alloc(u32, d.stops.items.len);
        const times = try a.alloc(f64, ids.len);
        var lap: f64 = 0;
        for (d.stops.items, 0..) |s, i| {
            ids[i] = stops[s].id;
            times[i] = lap;
            const next = d.stops.items[(i + 1) % ids.len];
            lap += dwell + 1.35 * cell * distance(n, stops[s].road, stops[next].road) / bus_speed;
        }
        return .{ .id = d.base.id, .stops = ids, .times = times, .depots = try a.dupe(u32, d.depots.items), .buses = d.buses, .lap = lap, .parent = d.parent, .hub = if (d.parent != null) stops[d.other].id else 0, .depth = d.depth };
    }
};

fn mergeSingles(a: Allocator, roads: Roads, groups: *std.ArrayList(Draft), stops: []const Stop) !void {
    var i = groups.items.len;
    while (i > 0) {
        i -= 1;
        const d = groups.items[i];
        if (d.stops.items.len >= 2) continue;
        var closest: u32 = std.math.maxInt(u32);
        var use: ?usize = null;
        for (groups.items, 0..) |other, j| {
            if (i == j or !roads.area.linked(d.base.road, other.base.road)) continue;
            for (other.stops.items) |s| {
                const dd = squared(roads.n, d.base.at, stops[s].walk);
                if (dd < closest) {
                    closest = dd;
                    use = j;
                }
            }
        }
        if (use) |j| {
            const into = &groups.items[j];
            into.buses += d.buses;
            try into.depots.appendSlice(a, d.depots.items);
            try into.stops.appendSlice(a, d.stops.items);
        }
        _ = groups.orderedRemove(i);
    }
}

// Prim's tree within each road component. Each edge adds a shared stop.
// Compute all edges on the original clusters so a shared stop cannot
// create a hidden shortcut between two unrelated lines.
fn joinLines(a: Allocator, roads: Roads, groups: []Draft, stops: []Stop) !void {
    for (groups, 0..) |d, i| {
        for (d.stops.items) |s| stops[s].owner = i;
    }
    for (0..groups.len) |_| {
        var next: ?usize = null;
        for (groups, 0..) |d, j| {
            if (d.joined) continue;
            if (next == null or d.nearest < groups[next.?].nearest) next = j;
        }
        const i = next.?;
        const here = &groups[i];
        here.joined = true;
        if (here.parent) |up| here.depth = groups[up].depth + 1;
        for (groups) |*d| {
            if (d.joined or !roads.area.linked(here.base.road, d.base.road)) continue;
            for (here.stops.items) |s| for (d.stops.items) |to| {
                const dd = squared(roads.n, stops[s].walk, stops[to].walk);
                if (dd < d.nearest) {
                    d.nearest = dd;
                    d.parent = i;
                    d.own = to;
                    d.other = s;
                }
            };
        }
    }
    for (groups) |*d| {
        const parent = &groups[d.parent orelse continue];
        if (d.stops.items.len <= parent.stops.items.len) {
            try d.stops.append(a, d.other);
        } else {
            try parent.stops.append(a, d.own);
            d.other = d.own; // hub used by both lines
        }
    }
}

fn groupLines(a: Allocator, roads: Roads, depots: []Depot, stops: []Stop) ![]Draft {
    std.mem.sort(Depot, depots, {}, Depot.less);
    std.mem.sort(Stop, stops, {}, Stop.less);
    const nearby = try Layer.init(a, depots.len);
    var groups: std.ArrayList(Draft) = .empty;
    const group = try a.alloc(usize, depots.len);
    for (depots, 0..) |d, i| {
        nearby.add(i);
        for (depots[0..i], 0..) |other, j| {
            if (roads.area.linked(d.road, other.road) and squared(roads.n, d.at, other.at) <= group_range * group_range)
                nearby.join(i, j);
        }
    }
    for (depots, 0..) |d, i| {
        const root = nearby.root(i) - 1;
        if (i == root) {
            group[i] = groups.items.len;
            try groups.append(a, .{ .base = d });
        } else group[i] = group[root];
        const g = &groups.items[group[i]];
        g.buses += d.buses;
        try g.depots.append(a, d.id);
    }
    for (stops, 0..) |*s, i| {
        var closest: u32 = std.math.maxInt(u32);
        var use: ?usize = null;
        for (depots, 0..) |d, j| {
            if (!roads.area.linked(s.road, d.road)) continue;
            const dd = squared(roads.n, d.at, s.walk);
            if (dd < closest) {
                closest = dd;
                use = group[j];
            }
        }
        s.owner = std.math.maxInt(usize);
        if (use) |j| try groups.items[j].stops.append(a, i);
    }
    try mergeSingles(a, roads, &groups, stops);
    try joinLines(a, roads, groups.items, stops);
    for (groups.items) |*d| d.sort(roads.n, stops);
    return groups.items;
}

pub const Network = struct {
    arena: ?std.heap.ArenaAllocator = null,
    lines: []const Line = &.{},
    stops: []const Stop = &.{},
    arrivals: []Arrival = &.{},
    guest_reach: []const u8 = &.{},
    paths: Paths = .{},
    roads: Roads = .{},
    cell: f64 = 0,

    /// Supply one depot ID per staffed driver. Rebuild when staffing,
    /// operating lots or the map revision change. No borrowed inputs.
    pub fn init(a: Allocator, m: *const Map, data: *const catalog.Data, rows: []const records.Entry, tick: u64, depots: []const u32) !Network {
        if (depots.len == 0) return .{};
        if (m.n <= 0 or m.n > 1024 or !m.hasCells()) return error.InvalidRouteMap;
        if (rows.len > records.limit or depots.len > 2 * records.limit) return error.BuildingLimit;
        var scratch = std.heap.ArenaAllocator.init(a);
        defer scratch.deinit();
        const tmp = scratch.allocator();
        var bases: std.ArrayList(Depot) = .empty;
        var candidates: std.ArrayList(Stop) = .empty;
        for (rows) |e| {
            if (e.ready > tick) continue;
            const b = e.definition(data);
            if (b.kind != .bus_depot and b.kind != .bus_stop) continue;
            const road = site.roadAccess(m, b, e.site);
            if (road < 0) continue;
            if (b.kind == .bus_depot) {
                var count: u32 = 0;
                for (depots) |id| {
                    if (id == e.id) count += 1;
                }
                if (count > 0) try bases.append(tmp, .{ .id = e.id, .at = @intCast(m.index(e.site.x, e.site.z)), .road = road, .buses = count });
            } else {
                const walk = site.access(m, b, e.site);
                if (walk >= 0) try candidates.append(tmp, .{ .id = e.id, .walk = walk, .road = road });
            }
        }
        if (bases.items.len == 0 or candidates.items.len < 2) return .{};
        var arena = std.heap.ArenaAllocator.init(a);
        errdefer arena.deinit();
        const memory = arena.allocator();
        const roads = try Roads.init(memory, m);
        const groups = try groupLines(tmp, roads, bases.items, candidates.items);
        if (groups.len == 0) {
            arena.deinit();
            return .{};
        }
        const n: usize = @intCast(m.n);
        var foot = Paths{ .guest = try Layer.init(memory, n * n), .staff = try Layer.init(memory, n * n) };
        m.graphPoints(&foot, 0, n);
        m.graphLinks(&foot, 0, n);
        const routes = try memory.alloc(Line, groups.len);
        for (groups, routes) |d, *l| {
            l.* = try d.publish(memory, candidates.items, roads.n, m.cellSize());
            const first: usize = @intCast(candidates.items[d.stops.items[0]].walk);
            for (d.stops.items[1..]) |i| {
                const walk: usize = @intCast(candidates.items[i].walk);
                foot.guest.join(first, walk);
                foot.staff.join(first, walk);
            }
        }
        foot.guest.settle();
        foot.staff.settle();
        const reach = try memory.alloc(u8, n * n);
        const primary = foot.guest.label(m.gate[0]);
        const second = foot.guest.label(m.gate[1]);
        for (reach, foot.guest.labels) |*v, id| v.* = @intFromBool(id != 0 and (id == primary or id == second));
        var served: usize = 0;
        for (candidates.items) |s| {
            if (s.owner == std.math.maxInt(usize)) continue;
            candidates.items[served] = s;
            served += 1;
        }
        const points = try memory.dupe(Stop, candidates.items[0..served]);
        const arrivals = try memory.alloc(Arrival, 257);
        @memset(arrivals, .{});
        return .{ .arena = arena, .lines = routes, .stops = points, .arrivals = arrivals, .guest_reach = reach, .roads = roads, .paths = foot, .cell = m.cellSize() };
    }

    pub fn deinit(self: *Network, _: Allocator) void {
        if (self.arena) |*arena| arena.deinit();
        self.* = .{};
    }

    pub fn line(self: *const Network, depot: u32) ?*const Line {
        for (self.lines) |*l| if (std.mem.findScalar(u32, l.depots, depot) != null) return l;
        return null;
    }

    pub fn stop(self: *const Network, lot: u32) ?Stop {
        for (self.stops) |s| if (s.id == lot) return s;
        return null;
    }

    /// Find the closest paved cell on this component, only on manual
    /// hand-back. A disconnected road cannot substitute for this line.
    pub fn reconnect(self: *const Network, start: i32, to: i32) ?i32 {
        const m = &park.world.get().map;
        if (start < 0 or to < 0 or m.isRoad(@mod(start, m.n), @divTrunc(start, m.n))) return null;
        var best: ?i32 = null;
        var minimum: i64 = std.math.maxInt(i64);
        for (0..self.roads.links.len) |i| {
            const id: i32 = @intCast(i);
            if (!self.roads.area.linked(to, id)) continue;
            const gap = squared(@intCast(m.n), start, id);
            if (gap >= minimum) continue;
            minimum = gap;
            best = id;
        }
        return best;
    }

    /// Both endpoints included. Caller frees the result with a.free(),
    /// including the empty slice on invalid or disconnected endpoints.
    pub fn route(self: *const Network, a: Allocator, from: i32, to: i32) ![]i32 {
        return self.roads.route(a, from, to);
    }

    /// Access from a park gate with operating lines. With no running lines,
    /// use the native map's existing pedestrian reach mask.
    pub fn access(self: *const Network, cell: i32) bool {
        return cell >= 0 and cell < self.guest_reach.len and self.guest_reach[@intCast(cell)] != 0;
    }

    pub fn reachable(self: *const Network, graph: *Graph, from: i32, to: i32) bool {
        if (self.lines.len != 0) {
            const layer = if (graph.mode == .guest) self.paths.guest else self.paths.staff;
            return layer.linked(from, to);
        }
        if (graph.origin == from) return graph.distance(to) != null;
        const origin = graph.origin;
        graph.search(from, graph.mode);
        defer graph.search(origin, graph.mode);
        return graph.distance(to) != null;
    }

    /// Lines meet in a tree within each connected road network. Climb
    /// from both ends to their common line, omitting zero-length changes.
    /// After alighting, call transfer(alight, final) for the next leg.
    pub fn transfer(self: *const Network, board: u32, final: u32) ?Trip {
        return self.estimate(board, final, null);
    }

    fn estimate(self: *const Network, board: u32, final: u32, history: ?*const History) ?Trip {
        if (board == final) return null;
        const first = self.stop(board) orelse return null;
        const last = self.stop(final) orelse return null;
        if (!self.roads.area.linked(first.road, last.road)) return null;
        var x = first.owner;
        var y = last.owner;
        var from = board;
        var to = final;
        var outward = Trip{};
        var onward = Trip{};
        while (x != y) {
            const l = self.lines[x];
            const r = self.lines[y];
            if (l.depth >= r.depth) {
                outward.append(l, from, l.hub, false, history);
                from = l.hub;
                x = l.parent orelse return null;
            } else {
                onward.append(r, r.hub, to, true, history);
                to = r.hub;
                y = r.parent orelse return null;
            }
        }
        outward.append(self.lines[x], from, to, false, history);
        if (outward.line == 0) {
            outward = onward;
        } else if (onward.line != 0) {
            outward.seconds += change + onward.seconds;
            outward.cost += change + onward.cost;
        }
        if (outward.line == 0) return null;
        outward.final = final;
        return outward;
    }

    const Near = struct { id: u32 = 0, steps: u32 = std.math.maxInt(u32) };
    fn near(self: *const Network, graph: *const Graph, limit: u32) [3]Near {
        var result: [3]Near = @splat(.{});
        for (self.stops) |s| {
            const steps = graph.distance(s.walk) orelse continue;
            if (steps > limit) continue;
            var candidate = Near{ .id = s.id, .steps = steps };
            for (&result) |*n| {
                if (candidate.steps < n.steps) std.mem.swap(Near, n, &candidate);
            }
        }
        return result;
    }

    // Many parties compare the same doors. Remember the three nearest stops
    // per destination, independent of origin, speed and fare. A new network
    // owns fresh scratch, and a path edit invalidates old search distances.
    // A collision only costs another search. No cache state enters saves.
    const Arrival = struct {
        destination: i32 = -1,
        mode: @import("../visitors/visitor_path.zig").Mode = .guest,
        version: u64 = 0,
        cells_rev: i64 = 0,
        fence_rev: i64 = 0,
        stops: [3]Near = @splat(.{}),
    };

    fn alighting(self: *Network, graph: *Graph, destination: i32) [3]Near {
        const mode = graph.mode;
        const slot = &self.arrivals[@as(usize, @intCast(destination)) % self.arrivals.len];
        if (slot.destination == destination and slot.mode == mode and slot.version == graph.version and
            slot.cells_rev == graph.cells_rev and slot.fence_rev == graph.fence_rev) return slot.stops;
        const origin = graph.origin;
        graph.search(destination, mode);
        defer graph.search(origin, mode);
        slot.* = .{
            .destination = destination,
            .mode = mode,
            .version = graph.version,
            .cells_rev = graph.cells_rev,
            .fence_rev = graph.fence_rev,
            .stops = self.near(graph, std.math.maxInt(u32)),
        };
        return slot.stops;
    }

    /// Start from graph.origin. Preserve that search so the caller can
    /// immediately request a path to the boarding stop (or walk directly).
    pub fn plan(self: *Network, graph: *Graph, destination: i32, speed: f64) ?Trip {
        return self.planFor(graph, destination, speed, null, 1, 1.05);
    }

    /// Timetables use geometric estimates until a real bus completes the
    /// leg. Count the party and everyone in front of it on this line.
    pub fn planFor(self: *Network, graph: *Graph, destination: i32, speed: f64, s: ?*const Simulation, group: u8, slack: f64) ?Trip {
        const origin = graph.origin;
        if (self.lines.len == 0 or origin < 0 or destination < 0 or destination == origin or !std.math.isFinite(speed) or speed <= 0) return null;
        const direct = graph.distance(destination);
        const per_cell = self.cell / speed;
        // Staff trips count both end cells in the 40-cell walk, even when
        // the lodging paths and workplace paths are separate islands.
        const limit: u32 = if (graph.mode == .staff) stop_walk - 1 else if (direct != null) stop_walk else std.math.maxInt(u32);
        const starts = self.near(graph, limit);
        if (starts[0].id == 0) return null;
        const ends = self.alighting(graph, destination);
        var best: ?Trip = null;
        var score = if (direct) |walk| @as(f64, @floatFromInt(walk)) * per_cell * slack else std.math.inf(f64);
        for (starts) |start| {
            if (start.id == 0) break;
            for (ends) |end| {
                // near() is sorted, so each origin can apply its own walk limit.
                if (end.id == 0 or end.steps > limit) break;
                var trip = self.estimate(start.id, end.id, if (s) |state| &state.visits.transit else null) orelse continue;
                if (s) |state| {
                    const line_ptr = self.line(trip.line) orelse continue;
                    var ahead: usize = group;
                    for (state.ops.rides.items) |ride| {
                        if (ride.phase != .waiting or ride.board != trip.board or ride.line != trip.line or ride.commuter != null) continue;
                        if (state.visits.party(ride.party)) |party| ahead += party.size;
                    }
                    const wait = state.visits.transit.wait(line_ptr.*, trip.board, ahead);
                    const extra = wait - trip.wait;
                    trip.cost += extra;
                    trip.seconds += extra;
                    trip.wait = wait;
                }
                const walk = @as(f64, @floatFromInt(start.steps + end.steps)) * per_cell;
                trip.cost += walk;
                if (trip.cost >= score) continue;
                trip.seconds += walk;
                trip.walk_to = @as(f64, @floatFromInt(start.steps)) * per_cell;
                score = trip.cost;
                best = trip;
            }
        }
        return best;
    }
};

// A four-cell road and separate islands of footpath behind the stops.
const t = std.testing;
const width = 128;
const z_road = 14;
const z_path = z_road - 2;
fn tile(x: usize, z: usize) i32 {
    return @intCast(z * width + x);
}
fn fixture() !*Map {
    const m = &park.world.get().map;
    const empty: [width * width]u8 = @splat(0);
    const deck: [width * width]f32 = @splat(0);
    const top: [(width + 1) * (width + 1)]f32 = @splat(1);
    var heights = park.storage.host.PackedFloat32Array.fromSlice(&top);
    defer heights.deinit();
    try t.expect(m.setHeights(&heights, width, 2));
    try t.expect(m.setCells(width, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
    for (z_road..z_road + 4) |z| {
        for (1..width - 1) |x| _ = m.setCell(tile(x, z), park.map.ROAD, 0, 0, 0, false);
    }
    m.gate = .{ tile(12, z_path), -1 };
    return m;
}

fn testLot(m: *Map, data: *const catalog.Data, id: u32, x: u16, is_depot: bool) !records.Entry {
    const kind = try records.typeIndex(data, if (is_depot) "bus_depot" else "bus_stop");
    const b = data.buildings[kind];
    const depth = b.size[1];
    const start = z_road - depth;
    for (start..z_road) |z| {
        for (x..x + b.size[0]) |i| _ = m.setCell(tile(i, z), park.map.BUILT, 0, 0, 0, false);
    }
    if (!is_depot) for (x - 1..x + 4) |i| {
        _ = m.setCell(tile(i, z_path), park.map.PATH, 0, 0, 0, false);
    };
    return .{ .id = id, .kind = kind, .site = .{ .x = x, .z = start }, .started = 0, .ready = 1 };
}

test "the first staffed bus connects two isolated pavements without changing the walker's search" {
    defer park.world.shutdown();
    var book = try catalog.Catalog.defaults(t.allocator);
    defer book.deinit();
    const data = book.data();
    const m = try fixture();
    const rows = [_]records.Entry{ try testLot(m, data, 1, 4, true), try testLot(m, data, 2, 12, false), try testLot(m, data, 3, 91, false) };
    var net = try Network.init(t.allocator, m, data, &rows, 1, &.{1});
    defer net.deinit(t.allocator);
    var graph = Graph{};
    defer graph.deinit(t.allocator);
    try graph.ensure(t.allocator, m, 1);
    const start = m.gate[0];
    const end = tile(94, z_path);
    const l = net.line(1).?;
    try t.expectEqual(1, l.buses);
    try t.expectEqualSlices(u32, &.{ 2, 3 }, l.stops);
    try t.expectEqual(3, l.next(2).?);
    try t.expectEqual(2, l.next(3).?);
    try t.expectEqual(null, l.next(7));
    try t.expect(net.access(end));
    try t.expect(!net.access(-1));
    try t.expect(!net.access(tile(45, z_path)));
    try t.expectEqual(0, m.reach[@intCast(end)]);
    for ([_]@import("../visitors/visitor_path.zig").Mode{ .guest, .staff }) |mode| {
        graph.search(start, mode);
        try t.expect(graph.distance(end) == null);
        try t.expect(net.reachable(&graph, start, end));
        const trip = net.plan(&graph, end, 1.4).?;
        const serial = graph.serial;
        try t.expectEqualDeep(trip, net.plan(&graph, end, 1.4).?);
        try t.expectEqual(serial, graph.serial);
        try t.expectEqual(1, trip.line);
        try t.expectEqual(2, trip.board);
        try t.expectEqual(3, trip.alight);
        try t.expectEqual(3, trip.final);
        try t.expect(trip.seconds > trip.cost and trip.cost > trip.wait);
        try t.expectEqual(mode, graph.mode);
        try t.expectEqual(start, graph.origin);
        try t.expectEqual(1, graph.distance(net.stop(2).?.walk).?);
        try t.expectEqual(null, net.plan(&graph, tile(13, z_path), 1.4));
        try t.expectEqual(null, net.plan(&graph, -1, 1.4));
    }
    var empty = try Network.init(t.allocator, m, data, &rows, 0, &.{1});
    defer empty.deinit(t.allocator);
    try t.expectEqual(0, empty.lines.len);
    try t.expect(!empty.reachable(&graph, end, start));
    try t.expectEqual(start, graph.origin);
    try t.expectEqual(null, empty.plan(&graph, end, 1.4));
    const route = try net.route(t.allocator, net.stop(2).?.road, net.stop(3).?.road);
    defer t.allocator.free(route);
    try t.expectEqual(tile(13, z_road), route[0]);
    try t.expectEqual(tile(92, z_road), route[route.len - 1]);
    try t.expect(std.mem.findScalar(i32, route, tile(55, z_road + 3)) != null);
}

test "both directions between real bus stops and the depot are drivable with the full bus body" {
    const vehicle = @import("vehicle_motion.zig");
    defer park.world.shutdown();
    var book = try catalog.Catalog.defaults(t.allocator);
    defer book.deinit();
    const island = try @import("../../world/island.zig").create(t.allocator, &book, 12345, 128);
    defer t.allocator.free(island.bytes);
    const input = try @import("../../saves/format.zig").Capture.parse(island.bytes);
    var s = try @import("../simulation/simulation.zig").Simulation.init(input, t.allocator);
    defer s.deinit();
    try @import("../simulation/command.zig").load(&s, @import("content").file("examples/operations.json"));
    while (s.time.tick < 1200) try s.step();
    const m = &park.world.get().map;
    const data = book.data();
    const depot = for (s.buildings.rows.items) |e| {
        if (e.definition(data).kind == .bus_depot) break e;
    } else return error.NoDepot;
    const exit = site.roadAccess(m, depot.definition(data), depot.site);
    var net = try Network.init(t.allocator, m, data, s.buildings.rows.items, s.time.tick, &.{ depot.id, depot.id });
    defer net.deinit(t.allocator);
    try t.expectEqual(2, net.stops.len);
    const first = net.stops[0];
    const second = net.stops[1];
    var graph = Graph{};
    defer graph.deinit(t.allocator);
    try graph.ensure(t.allocator, m, 1);
    graph.search(m.gate[0], .guest);
    try t.expectEqual(second.id, net.plan(&graph, second.walk, 1.4).?.final);
    const cells = [_]i32{ exit, first.road, second.road };
    for (cells) |from| for (cells) |to| {
        if (from == to) continue;
        const road = try net.route(t.allocator, from, to);
        defer t.allocator.free(road);
        try t.expect(road.len > 1);
        const pos = m.cellCenter(@mod(from, m.n), @divTrunc(from, m.n));
        var registry = @import("../simulation/entities.zig").Registry.init(t.allocator);
        defer registry.deinit();
        const handle = try registry.create(.vehicle, .{ .role = .bus, .x = pos.x, .y = pos.y, .z = pos.z, .half_width = vehicle.halfWidth(.bus) });
        var motor = vehicle.Motor{};
        for (0..1800) |_| {
            const result = motor.advance(m, &registry, handle, road[1..], .bus, @import("../../integration/clock.zig").TICK);
            if (result == .arrived) break;
            try t.expectEqual(.moving, result);
        } else return error.Stalled;
        const goal = m.cellCenter(@mod(to, m.n), @divTrunc(to, m.n));
        try t.expectApproxEqAbs(goal.x, registry.get(handle).?.x, 1e-5);
        try t.expectApproxEqAbs(goal.z, registry.get(handle).?.z, 1e-5);
    };
}

test "nearby depots share drivers and three lines hand a rider off at two real stops in both directions" {
    defer park.world.shutdown();
    var book = try catalog.Catalog.defaults(t.allocator);
    defer book.deinit();
    const data = book.data();
    const m = try fixture();
    var rows = [_]records.Entry{
        try testLot(m, data, 1, 4, true),    try testLot(m, data, 2, 16, true),
        try testLot(m, data, 3, 53, true),   try testLot(m, data, 4, 108, true),
        try testLot(m, data, 5, 12, false),  try testLot(m, data, 6, 24, false),
        try testLot(m, data, 7, 46, false),  try testLot(m, data, 8, 60, false),
        try testLot(m, data, 9, 100, false), try testLot(m, data, 10, 118, false),
    };
    for (0..2) |_| {
        std.mem.reverse(records.Entry, &rows);
        var net = try Network.init(t.allocator, m, data, &rows, 10, &.{ 3, 2, 1, 4, 1 });
        defer net.deinit(t.allocator);
        try t.expectEqual(3, net.lines.len);
        try t.expectEqual(3, net.line(2).?.buses);
        try t.expectEqual(1, net.line(2).?.id);
        try t.expectEqualSlices(u32, &.{ 5, 6 }, net.line(1).?.stops);
        try t.expectEqual(null, net.transfer(5, 5));
        try t.expectEqual(null, net.transfer(5, 999));
        for ([_][4]u32{ .{ 5, 6, 8, 10 }, .{ 10, 8, 6, 5 } }) |trip| {
            var last_seconds = std.math.inf(f64);
            for (trip[0..3], trip[1..]) |from, to| {
                const leg = net.transfer(from, trip[3]).?;
                const l = net.line(leg.line).?;
                try t.expectEqual(from, leg.board);
                try t.expectEqual(to, leg.alight);
                try t.expectEqual(trip[3], leg.final);
                try t.expect(l.index(from) != null and l.index(to) != null);
                try t.expect(leg.seconds < last_seconds);
                last_seconds = leg.seconds;
            }
        }
    }
}

test "a continuous fence through the road, even with a gate, separates bus lines and reach" {
    defer park.world.shutdown();
    var book = try catalog.Catalog.defaults(t.allocator);
    defer book.deinit();
    const data = book.data();
    const m = try fixture();
    const rows = [_]records.Entry{
        try testLot(m, data, 1, 4, true),   try testLot(m, data, 2, 110, true),
        try testLot(m, data, 3, 12, false), try testLot(m, data, 4, 31, false),
        try testLot(m, data, 5, 87, false), try testLot(m, data, 6, 104, false),
    };
    for (z_road..z_road + 4) |z| try t.expect(m.setEdge(1, @intCast(z * (width + 1) + 64), park.map.FENCE_BASIC));
    m.setGates(&.{64 | (z_road << 12) | (1 << 24)});
    try t.expect(m.gateBetween(63, z_road, 64, z_road));
    var net = try Network.init(t.allocator, m, data, &rows, 1, &.{ 1, 2 });
    defer net.deinit(t.allocator);
    try t.expectEqual(2, net.lines.len);
    try t.expect(net.access(net.stop(4).?.walk));
    try t.expect(!net.access(net.stop(5).?.walk));
    try t.expect(net.transfer(3, 4) != null);
    try t.expect(net.transfer(5, 6) != null);
    try t.expect(net.transfer(3, 6) == null);
    const begin = net.stop(3).?.road;
    for ([_]i32{ net.stop(6).?.road, -1, width * width, tile(13, z_path) }) |end| {
        const path = try net.route(t.allocator, begin, end);
        defer t.allocator.free(path);
        try t.expectEqual(0, path.len);
    }
    const already = try net.route(t.allocator, begin, begin);
    defer t.allocator.free(already);
    try t.expectEqualSlices(i32, &.{begin}, already);
    var limited = try Network.init(t.allocator, m, data, &rows, 1, &.{1});
    defer limited.deinit(t.allocator);
    try t.expectEqual(null, limited.stop(5));
    try t.expectEqual(2, limited.stops.len);
    var idle = try Network.init(t.allocator, m, data, &rows, 1, &.{});
    defer idle.deinit(t.allocator);
    try t.expectEqual(0, idle.lines.len);
}

fn allocation(a: Allocator, m: *Map, data: *const catalog.Data, rows: []const records.Entry) !void {
    var net = try Network.init(a, m, data, rows, 1, &.{1});
    defer net.deinit(a);
    const path = try net.route(a, net.stop(2).?.road, net.stop(3).?.road);
    defer a.free(path);
    try t.expect(path.len > 1);
}

test "staff may walk through a bollard after their ride and partial network allocations are released" {
    defer park.world.shutdown();
    var book = try catalog.Catalog.defaults(t.allocator);
    defer book.deinit();
    const data = book.data();
    const m = try fixture();
    const rows = [_]records.Entry{ try testLot(m, data, 1, 4, true), try testLot(m, data, 2, 12, false), try testLot(m, data, 3, 91, false) };
    try t.expect(m.setCell(tile(93, z_path), park.map.PATH | park.map.BOLLARD, 0, 0, 0, false));
    var net = try Network.init(t.allocator, m, data, &rows, 1, &.{1});
    defer net.deinit(t.allocator);
    var graph = Graph{};
    defer graph.deinit(t.allocator);
    try graph.ensure(t.allocator, m, 1);
    const start = m.gate[0];
    const end = tile(94, z_path);
    graph.search(start, .guest);
    try t.expect(!net.access(end));
    try t.expect(!net.reachable(&graph, start, end));
    try t.expect(net.plan(&graph, end, 1.4) == null);
    graph.search(start, .staff);
    try t.expect(net.reachable(&graph, start, end));
    try t.expectEqual(3, net.plan(&graph, end, 1.6).?.alight);
    try t.checkAllAllocationFailures(t.allocator, allocation, .{ m, data, &rows });

    // Returning to guest mode must not reuse staff-only access. Removing
    // the bollard then invalidates that guest's cached failed approach.
    graph.search(start, .guest);
    try t.expect(net.plan(&graph, end, 1.4) == null);
    try t.expect(m.setCell(tile(93, z_path), park.map.PATH, 0, 0, 0, false));
    try graph.ensure(t.allocator, m, 1);
    graph.search(start, .guest);
    try t.expectEqual(3, net.plan(&graph, end, 1.4).?.alight);
}

test "symmetric bus probes retain road direction order, masks and yaw" {
    for (Roads.probes, [_]usize{ 0, 2, 4, 5 }, [_]usize{ 1, 3, 7, 6 }) |probe, k, reverse| {
        try std.testing.expectEqual(Roads.bit(k) | Roads.bit(reverse), probe.mask);
        const yaw = std.math.atan2(@as(f64, @floatFromInt(park.route.STEP_X[k])), @as(f64, @floatFromInt(park.route.STEP_Z[k])));
        try std.testing.expectEqual(yaw, probe.yaw);
    }
}
