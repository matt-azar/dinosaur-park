//! Standalone access to the same A* search that backs MapKernel.
const std = @import("std");
const builtin = @import("builtin");
const park = @import("park");
const route = park.route;
const Map = park.map.Map;

/// One search per worker per park. Deinit before replacing that park, even
/// with another of the same size. The road distance cache uses address and
/// revision, which a new map in the same memory can repeat.
pub const Search = struct {
    scratch: route.Scratch = .{},
    path: park.map.List(i32) = .{},

    pub fn deinit(self: *Search) void {
        self.scratch.free();
        self.path.free();
    }

    /// Both ends included, empty when unreachable. IDs are z * n + x.
    /// Copy before the next search or deinit to keep the result.
    pub fn find(self: *Search, m: *Map, kind: route.Kind, from: i64, to: i64, off_road: u32) ![]const i32 {
        return self.findWet(m, kind, from, to, off_road, .{});
    }

    /// `find` for a dinosaur that can cross water (`park.map.Wet`): through
    /// the water it can wade or swim, over dry ground of `wet.region` only.
    pub fn findWet(self: *Search, m: *Map, kind: route.Kind, from: i64, to: i64, off_road: u32, wet: park.map.Wet) ![]const i32 {
        if (m.n <= 0 or m.n > std.math.sqrt(route.CELLS_MOST)) return error.InvalidRouteMap;
        if (from < 0 or to < 0 or from >= m.n * m.n or to >= m.n * m.n) return error.InvalidEndpoint;
        if (off_road < 1 or off_road > route.OFF_ROAD_MAX or (kind == .dinosaur and off_road != 1))
            return error.InvalidWeight;

        // Like MapKernel.dinoPath, flood stale regions before the search.
        // When searching in parallel settle the map before dispatch.
        if (kind == .dinosaur) m.settle();
        switch (kind) {
            inline else => |k| route.find(m, &self.scratch, k, from, to, off_road, wet, &self.path),
        }
        return self.path.items();
    }

    pub fn expanded(self: *const Search) usize {
        return self.scratch.expanded;
    }
};

// The capture writes a count and this header followed by i32 cell IDs for
// each query. Only the input endpoints and weight go to the search.
const Record = extern struct {
    kind: u32,
    from: u32,
    to: u32,
    off_road: u32,
    expanded: u32,
    length: u32,
    cost: f64,
};

pub fn verify(m: *Map, bytes: []const u8, alloc: std.mem.Allocator) !void {
    if (bytes.len < @sizeOf(u32)) return error.InvalidRouteCount;
    var in = std.Io.Reader.fixed(bytes);
    const count = try in.takeInt(u32, .little);
    if (count == 0 or count > 256 or count > in.bufferedLen() / @sizeOf(Record)) return error.InvalidRouteCount;
    var search: Search = .{};
    defer search.deinit();
    var cells: std.ArrayList(i64) = .empty;
    defer cells.deinit(alloc);

    for (0..count) |i| {
        const r = try in.takeStruct(Record, .little);
        const kind: route.Kind = switch (r.kind) {
            0 => .dinosaur,
            1 => .vehicle,
            2 => .bus,
            else => return error.InvalidRouteKind,
        };
        if (r.length > route.CELLS_MOST or r.length > in.bufferedLen() / @sizeOf(i32))
            return error.InvalidRouteLength;
        if (!std.math.isFinite(r.cost) or r.cost < 0) return error.InvalidRouteCost;

        const path = try search.find(m, kind, r.from, r.to, r.off_road);
        if (path.len != r.length or search.expanded() != r.expanded) {
            if (!builtin.is_test) std.debug.print("Route {d} {s} {d}->{d} weight={d} expected length={d} expanded={d}, got {d} and {d}\n", .{
                i, @tagName(kind), r.from, r.to, r.off_road, r.length, r.expanded, path.len, search.expanded(),
            });
            return error.RouteMismatch;
        }
        try cells.resize(alloc, path.len);
        for (path, 0..) |cell, step| {
            const want = try in.takeInt(i32, .little);
            if (cell != want) {
                if (!builtin.is_test) std.debug.print("Route {d} step {d} expected cell {d}, got {d}\n", .{ i, step, want, cell });
                return error.RouteMismatch;
            }
            cells.items[step] = cell;
        }
        const cost = switch (kind) {
            inline else => |k| route.cost(m, k, cells.items, r.off_road),
        };
        if (cost != r.cost) {
            if (!builtin.is_test) std.debug.print("Route {d} expected cost {d}, got {d}\n", .{ i, r.cost, cost });
            return error.RouteMismatch;
        }
    }
    if (in.bufferedLen() != 0) return error.TrailingRouteData;
}

test {
    _ = @import("route_test.zig");
}
