//! Routes over the map's cells: the shortest way for a dinosaur (or anyone
//! who walks where one can) and for a vehicle, found on the map itself. There
//! is no graph to build or keep in step with the map: a search asks `Map`
//! what is open as it goes, so it is right after any edit, and it only reads,
//! so it can run inside a job on any thread with scratch space of its own.
//!
//! The rules are the engine graphs' that the game used before (AStar2D for
//! dinosaurs, AStarGrid2D for vehicles), so a route costs what theirs did:
//!   - a dinosaur steps to any of its eight neighbors `Map.canStep` allows (a
//!     diagonal needs both side routes open), a straight step 1, a diagonal
//!     the square root of 2;
//!   - a vehicle steps onto any neighbor that is drivable, diagonally only
//!     when both cells beside the step are too, and a step onto a cell costs
//!     its length times the cell's weight: 1 on a road, `off_road` elsewhere,
//!     `BESIDE_BUILT` times that off the road next to a building and
//!     `BETWEEN_BUILT` times it in a gap one cell wide between buildings
//!     (Matt, 2026-12-15: vehicles drove through buildings; a way a cell
//!     clear of them leaves room for the body where there is room, and no
//!     vehicle fits a two-meter gap: the Grand Garden's footpaths are such
//!     gaps).
//!     It crosses a fence only through a gate, straight on (Matt,
//!     2026-12-13: "No vehicles driving through fences anymore"): a straight
//!     step needs the edge between the two cells clear or a gate
//!     (`Map.gateBetween`), a diagonal all four edges round the corner it
//!     passes clear of any fence (as `Map.fenced`);
//!   - a bus is a vehicle that never crosses a fence, gates included (Matt,
//!     2026-12-13: a bus full of guests stays out of the exhibits).
//!
//! A* with the octile distance, which never overestimates and is tighter
//! than the straight line the engine used. A vehicle's search also knows how
//! far every cell is from the nearest road (`Scratch.far`): a way that uses
//! a road at all must first drive to one and at the end drive from one, off
//! the road, and that is counted before the search has to find it out. It
//! cuts the cells a vehicle's search looks at several times over. The Pell key
//! orders costs exactly. Equal costs use the same tie rules everywhere:
//! nearest the goal first, then nearest the straight
//! line from start to goal (routes over open ground run straight), then the
//! lower cell.
const std = @import("std");
const gd = @import("storage.zig").host;
const map_zig = @import("map.zig");
const trace = @import("trace.zig");
const Map = map_zig.Map;
const List = map_zig.List;

const SQRT2: f64 = 1.4142135623730951;

pub const SearchCache = @import("route_cache.zig");

pub const Kind = enum { dinosaur, vehicle, bus };

/// The eight steps: east, west, south, north, then the diagonals.
pub const STEP_X = [8]i64{ 1, -1, 0, 0, 1, -1, 1, -1 };
pub const STEP_Z = [8]i64{ 0, 0, 1, -1, 1, 1, -1, -1 };
pub const EAST: u8 = 1;
pub const WEST: u8 = 2;
pub const SOUTH: u8 = 4;
pub const NORTH: u8 = 8;
pub const SOUTH_EAST: u8 = 16;
pub const SOUTH_WEST: u8 = 32;
pub const NORTH_EAST: u8 = 64;
pub const NORTH_WEST: u8 = 128;

pub const OFF_ROAD_MAX: u32 = 1000;

const CLOSED: u8 = 0x80;
/// "No road anywhere": further than any cell is from another (and room to add 1).
const FAR_NONE: u16 = 30000;

/// High half: exact priority key. Low half: remaining distance in
/// sixteenths, distance off the line, then cell number.
const Entry = u128;
/// No entry: above any real one, whose key stays below the u64 limit.
const EMPTY: Entry = std.math.maxInt(Entry);
const CELL_BITS = 20;
/// The most cells a map may have for a search (1,024 a side).
pub const CELLS_MOST: usize = 1 << CELL_BITS;

// Encode a + b√2 as aQ + bP. Since P² − 2Q² = 1, the order is exact
// for diagonal coefficient differences below Q. At most CELLS_MOST
// steps weigh up to twice OFF_ROAD_MAX (1,000), plus an octile estimate
// of at most 1,023 steps at OFF_ROAD_MAX. The tie uses 16 times that
// estimate. Recheck docs/perf/route-keys/Proof.md if any rule changes.
const P: u64 = 4_478_554_083;
const Q: u64 = 3_166_815_962;
const NEAR_SCALE = 16;
comptime {
    const step_max = @as(u128, OFF_ROAD_MAX) * @max(BESIDE_BUILT, BETWEEN_BUILT, 1);
    const estimate_max = ((1 << (CELL_BITS / 2)) - 1) * @as(u128, OFF_ROAD_MAX);
    const priority_max = CELLS_MOST * step_max + estimate_max;
    const bound = @max(priority_max, NEAR_SCALE * estimate_max);
    if (CELL_BITS != 20) @compileError("recheck route heap packing and octile bound");
    if (@as(u128, P) * P != 2 * @as(u128, Q) * Q + 1 or bound >= Q)
        @compileError("Pell key no longer guarantees exact route ordering");
    if (bound * P > std.math.maxInt(u64) or step_max > std.math.maxInt(u32))
        @compileError("route cost may overflow");
}

/// `i / n` as `(i * ceil(2^ROW_SHIFT / n)) >> ROW_SHIFT`. With i = q * n + r
/// the product is off by i * e / (n * 2^ROW_SHIFT) for some e < n, which
/// cannot carry r / n to 1 while i * e < 2^ROW_SHIFT.
const ROW_SHIFT = 40;
comptime {
    const side_most = 1 << (CELL_BITS / 2);
    const cells: u128 = CELLS_MOST;
    if (cells * side_most > (1 << ROW_SHIFT) or cells * ((1 << ROW_SHIFT) + side_most) > std.math.maxInt(u64))
        @compileError("a search's row of a cell may be wrong");
}

inline fn entry(f: u64, least: u64, off_line: u64, cell: usize) Entry {
    const near: u64 = @min((least * NEAR_SCALE) / Q, 0xFFFFFF);
    const off: u64 = @min(off_line, 0xFFFFF);
    const tie: u64 = (near << 40) | (off << CELL_BITS) | @as(u64, cell);
    return (@as(u128, f) << 64) | tie;
}
inline fn cellOf(e: Entry) usize {
    return @intCast(e & (CELLS_MOST - 1));
}

/// A heap with four children a cell: half the levels of a binary one.
/// `e`, just added as the last of `h`, up to where its parent is not above it.
inline fn rise(comptime T: type, h: []T, e: T) void {
    var at = h.len - 1;
    while (at > 0) {
        const up = (at - 1) / 4;
        if (e >= h[up]) break;
        h[at] = h[up];
        at = up;
    }
    h[at] = e;
}
/// `e` down from `start` to where no child is below it.
inline fn sink(comptime T: type, h: []T, start: usize, e: T) void {
    var at = start;
    while (true) {
        const first = at * 4 + 1;
        if (first >= h.len) break;
        var kid = first;
        if (first + 3 < h.len) {
            // Compare independent pairs first. Equal entries keep the leftmost child.
            const left = first + @as(usize, @intFromBool(h[first + 1] < h[first]));
            const right = first + 2 + @as(usize, @intFromBool(h[first + 3] < h[first + 2]));
            kid = if (h[left] <= h[right]) left else right;
        } else {
            var k = first + 1;
            while (k < h.len) : (k += 1) {
                if (h[k] < h[kid]) kid = k;
            }
        }
        if (h[kid] >= e) break;
        h[at] = h[kid];
        at = kid;
    }
    h[at] = e;
}

/// The open entries of a dinosaur's search, least first. No two entries are
/// equal (a cell is pushed again only with a lower key), so the order they
/// leave in is the same whatever holds them, and so are the route and
/// `expanded`.
///
/// Entries of one key (the high half, the cost) wait together in a list.
/// Only the least key's are kept as a heap, and of their low halves alone: a search
/// has a few costs open at a time and thousands of cells, so the heap that
/// is sifted stays small and its entries are one word. An estimate that
/// never overestimates a step (`find`) pushes no key below the one being
/// served, but nothing here depends on it: a lower key takes over at the
/// next `top`.
const Queue = struct {
    const NIL: u32 = std.math.maxInt(u32);
    const Link = extern struct { tail: u64, next: u32, unused: u32 = 0 };
    const Group = extern struct { key: u64, head: u32, waiting: u32 };
    /// `stamp == round`: this search has the key, in `groups[group]`.
    const Slot = extern struct { key: u64, group: u32, stamp: u32 };

    /// The group being served: a heap of tails (`rise`, `sink`).
    served: List(u64) = .{},
    served_key: u64 = 0,
    links: List(Link) = .{},
    groups: List(Group) = .{},
    /// The keys of the groups that hold entries and are not served, a binary heap.
    waiting: List(u64) = .{},
    table: []Slot = &.{},
    round: u32 = 0,
    /// The group last looked up: a cell's neighbors share a few keys.
    last_key: u64 = 0,
    last_group: u32 = NIL,
    len: usize = 0,

    fn free(self: *Queue) void {
        self.served.free();
        self.links.free();
        self.groups.free();
        self.waiting.free();
        if (self.table.len != 0) gd.allocator.free(self.table);
        self.* = .{};
    }
    fn clear(self: *Queue) void {
        self.served.clear();
        self.links.clear();
        self.groups.clear();
        self.waiting.clear();
        self.last_group = NIL;
        self.len = 0;
        self.round +%= 1;
        if (self.round == 0 or self.table.len == 0) {
            if (self.table.len == 0) self.table = gd.allocator.alloc(Slot, 256) catch @trap();
            @memset(self.table, std.mem.zeroes(Slot));
            self.round = 1;
        }
    }
    inline fn slotOf(self: *const Queue, key: u64) usize {
        return @intCast((key *% 0x9E3779B97F4A7C15) >> @intCast(64 - @as(u32, @ctz(self.table.len))));
    }
    /// The group of `key`, made if this search has none.
    fn group(self: *Queue, key: u64) u32 {
        if (self.last_group != NIL and self.last_key == key) return self.last_group;
        if ((self.groups.len + 1) * 2 > self.table.len) self.grow();
        const mask = self.table.len - 1;
        var at = self.slotOf(key);
        while (true) : (at = (at + 1) & mask) {
            const slot = &self.table[at];
            if (slot.stamp != self.round) {
                slot.* = .{ .key = key, .group = @intCast(self.groups.len), .stamp = self.round };
                self.groups.push(.{ .key = key, .head = NIL, .waiting = 0 });
            } else if (slot.key != key) continue;
            self.last_key = key;
            self.last_group = slot.group;
            return slot.group;
        }
    }
    fn grow(self: *Queue) void {
        gd.allocator.free(self.table);
        self.table = gd.allocator.alloc(Slot, self.table.len * 2) catch @trap();
        @memset(self.table, std.mem.zeroes(Slot));
        const mask = self.table.len - 1;
        for (self.groups.items(), 0..) |g, i| {
            var at = self.slotOf(g.key);
            while (self.table[at].stamp == self.round) at = (at + 1) & mask;
            self.table[at] = .{ .key = g.key, .group = @intCast(i), .stamp = self.round };
        }
    }
    /// An entry to a group that is not served.
    fn wait(self: *Queue, key: u64, tail: u64) void {
        const g = &self.groups.buf[self.group(key)];
        self.links.push(.{ .tail = tail, .next = g.head });
        g.head = @intCast(self.links.len - 1);
        if (g.waiting != 0) return;
        g.waiting = 1;
        self.waiting.push(key);
        const h = self.waiting.buf;
        var at = self.waiting.len - 1;
        while (at > 0) {
            const up = (at - 1) / 2;
            if (key >= h[up]) break;
            h[at] = h[up];
            at = up;
        }
        h[at] = key;
    }
    inline fn push(self: *Queue, e: Entry) void {
        const key: u64 = @intCast(e >> 64);
        const tail: u64 = @truncate(e);
        self.len += 1;
        if (self.served.len == 0 or key != self.served_key) return self.wait(key, tail);
        self.served.push(tail);
        rise(u64, self.served.buf[0..self.served.len], tail);
    }
    /// The least waiting group becomes the one served.
    fn serve(self: *Queue) void {
        // Entries are left only when a lower key has arrived: they wait again.
        for (self.served.items()) |tail| self.wait(self.served_key, tail);
        self.served.clear();
        const keys = self.waiting.buf;
        const key = keys[0];
        self.waiting.len -= 1;
        const left = self.waiting.len;
        if (left > 0) {
            const last = keys[left];
            var at: usize = 0;
            while (true) {
                var kid = at * 2 + 1;
                if (kid >= left) break;
                if (kid + 1 < left and keys[kid + 1] < keys[kid]) kid += 1;
                if (keys[kid] >= last) break;
                keys[at] = keys[kid];
                at = kid;
            }
            keys[at] = last;
        }
        const g = &self.groups.buf[self.group(key)];
        var link = g.head;
        while (link != NIL) : (link = self.links.buf[link].next) self.served.push(self.links.buf[link].tail);
        g.head = NIL;
        g.waiting = 0;
        self.served_key = key;
        // Into heap order: every parent sifted down, the last first.
        const h = self.served.buf[0..self.served.len];
        if (h.len > 1) {
            var parent = (h.len - 2) / 4 + 1;
            while (parent > 0) {
                parent -= 1;
                sink(u64, h, parent, h[parent]);
            }
        }
    }
    /// The least entry, still held. Only with `len > 0`.
    inline fn top(self: *Queue) Entry {
        if (self.served.len == 0 or (self.waiting.len > 0 and self.waiting.buf[0] < self.served_key)) self.serve();
        return (@as(Entry, self.served_key) << 64) | self.served.buf[0];
    }
    /// Lets go of the entry `top` just gave.
    inline fn drop(self: *Queue) void {
        self.served.len -= 1;
        self.len -= 1;
        const left = self.served.len;
        if (left > 0) sink(u64, self.served.buf[0..left], 0, self.served.buf[left]);
    }
};

/// What a search knows of a cell, side by side so that a cell and its
/// neighbors in the row are one fetch.
const Node = extern struct {
    key: u64, // exact order of the cost so far, straight * Q + diagonal * P
    mark: u32, // == `round`: this search has reached the cell
    via: u8, // the step it was reached by, and CLOSED
    unused: u8,
    /// For vehicles: how many steps the cell is from the nearest road cell
    /// (0 on a road, FAR_NONE with no road on the map). Not a search's own:
    /// kept until a road changes.
    far: u16,
};

/// How many open entries send a dinosaur's search from the heap to the
/// grouped queue. A search of a few dozen cells, most of them in play,
/// stays on the heap.
const GROUP_FROM = 64;

/// What one search needs to remember, kept between searches so nothing is
/// allocated or cleared for a route. One a thread: never shared by two
/// searches at once.
pub const Scratch = struct {
    nodes: []Node = &.{},
    round: u32 = 0,
    /// A dinosaur's open entries once there are `GROUP_FROM` of them
    /// (`grouping`). Its steps cost one of a few amounts, so many entries
    /// share a key.
    queue: Queue = .{},
    /// Every other search's, one heap. A vehicle's or a bus's: off the road
    /// nearly every entry has a key of its own, and a group an entry was
    /// measured slower. A dinosaur's short search, the usual one from tick
    /// to tick: a few entries are sifted faster than they are looked up
    /// (docs/perf/route-queue/README.md).
    heap: List(Entry) = .{},
    grouping: bool = false,
    /// The least entry pushed since the last one taken, kept out of both
    /// (`push`).
    front: Entry = EMPTY,
    /// The map and its `road_rev` the nodes' `far` was worked out from.
    far_of: ?*const Map = null,
    far_rev: i64 = -1,
    /// Cells the last search took off the queue, for measuring.
    expanded: usize = 0,

    pub fn free(self: *Scratch) void {
        if (self.nodes.len != 0) gd.allocator.free(self.nodes);
        self.queue.free();
        self.heap.free();
        self.* = .{};
    }
    fn fit(self: *Scratch, cells: usize) void {
        if (self.nodes.len == cells) return;
        const queue = self.queue;
        const heap = self.heap;
        self.queue = .{};
        self.heap = .{};
        self.free();
        self.queue = queue;
        self.heap = heap;
        if (cells == 0) return;
        self.nodes = gd.allocator.alloc(Node, cells) catch @trap();
        @memset(self.nodes, std.mem.zeroes(Node));
        self.round = 0;
        self.far_of = null;
    }
    /// The road distances, worked out again if a road changed: two sweeps
    /// over the map (about 0.2 ms on 256 cells).
    fn roads(self: *Scratch, m: *const Map) void {
        if (self.far_of == m and self.far_rev == m.road_rev) return;
        self.far_of = m;
        self.far_rev = m.road_rev;
        const n: usize = @intCast(m.n);
        const nodes = self.nodes;
        for (nodes, m.flags) |*node, bits| node.far = if ((bits & map_zig.ROAD) != 0) 0 else FAR_NONE;
        // Down the map: from the west, and the three cells to the north.
        for (0..n) |z| {
            for (0..n) |x| {
                const i = z * n + x;
                var v = nodes[i].far;
                if (v == 0) continue;
                if (x > 0) v = @min(v, nodes[i - 1].far + 1);
                if (z > 0) {
                    v = @min(v, nodes[i - n].far + 1);
                    if (x > 0) v = @min(v, nodes[i - n - 1].far + 1);
                    if (x + 1 < n) v = @min(v, nodes[i - n + 1].far + 1);
                }
                nodes[i].far = v;
            }
        }
        // And back up: from the east, and the three to the south.
        var z = n;
        while (z > 0) {
            z -= 1;
            var x = n;
            while (x > 0) {
                x -= 1;
                const i = z * n + x;
                var v = nodes[i].far;
                if (v == 0) continue;
                if (x + 1 < n) v = @min(v, nodes[i + 1].far + 1);
                if (z + 1 < n) {
                    v = @min(v, nodes[i + n].far + 1);
                    if (x + 1 < n) v = @min(v, nodes[i + n + 1].far + 1);
                    if (x > 0) v = @min(v, nodes[i + n - 1].far + 1);
                }
                nodes[i].far = v;
            }
        }
    }
    fn begin(self: *Scratch, cells: usize) void {
        self.fit(cells);
        self.round +%= 1;
        if (self.round == 0) {
            for (self.nodes) |*node| node.mark = 0;
            self.round = 1;
        }
        self.grouping = false;
        self.heap.clear();
        self.front = EMPTY;
        self.expanded = 0;
    }
    inline fn open(self: *const Scratch) bool {
        return self.front != EMPTY or self.heap.len > 0 or (self.grouping and self.queue.len > 0);
    }
    /// The heap's entries move to the grouped queue. The order entries
    /// leave in does not depend on which of the two holds them.
    fn group(self: *Scratch) void {
        self.queue.clear();
        for (self.heap.items()) |e| self.queue.push(e);
        self.heap.clear();
        self.grouping = true;
    }
    /// Over open ground the best step from a cell is the next cell taken:
    /// held here, it never goes into the queue or comes out of it.
    /// `grouped`: a dinosaur's search, which moves to `queue` when it grows.
    inline fn push(self: *Scratch, comptime grouped: bool, new: Entry) void {
        var e = new;
        if (e < self.front) {
            e = self.front;
            self.front = new;
            if (e == EMPTY) return;
        }
        if (grouped) {
            if (!self.grouping and self.heap.len >= GROUP_FROM) self.group();
            if (self.grouping) return self.queue.push(e);
        }
        self.heap.push(e);
        rise(Entry, self.heap.buf[0..self.heap.len], e);
    }
    /// The least entry, taken. Only when `open`.
    inline fn pop(self: *Scratch, comptime grouped: bool) Entry {
        if (grouped and self.grouping) {
            if (self.queue.len > 0) {
                const top = self.queue.top();
                if (top < self.front) {
                    self.queue.drop();
                    return top;
                }
            }
        } else if (self.heap.len > 0 and self.heap.buf[0] < self.front) {
            const h = self.heap.buf;
            const top = h[0];
            self.heap.len -= 1;
            const left = self.heap.len;
            if (left > 0) sink(Entry, h[0..left], 0, h[left]);
            return top;
        }
        const e = self.front;
        self.front = EMPTY;
        return e;
    }
};

inline fn value(straight: u64, diagonal: u64) f64 {
    return @as(f64, @floatFromInt(straight)) + @as(f64, @floatFromInt(diagonal)) * SQRT2;
}

/// How many times dearer a cell off the road is to drive onto when a building
/// stands on an orthogonal neighbor, and when buildings stand on both sides
/// of it, east and west or north and south (`weight`). A diagonal touch is
/// not enough: that was sending buses the long way round a corner.
pub const BESIDE_BUILT: u32 = 2;
/// Same factor as `BESIDE_BUILT`. Eight made one gap cell cost as much as 96
/// road cells, and a bus then crept and reversed along a long road, so a
/// commuter gave up and a guest was still out when the storm broke a fence.
pub const BETWEEN_BUILT: u32 = 2;

/// What a step onto cell `j` weighs for a vehicle: 1 on a road, `heavy`
/// off it, `heavy * BESIDE_BUILT` off it beside a building and
/// `heavy * BETWEEN_BUILT` between two. ParkMap.wheel_weight is the same.
inline fn weight(m: *const Map, j: usize, heavy: u32) u32 {
    const n: usize = @intCast(m.n);
    return weightAt(m, j, j % n, j / n, heavy);
}

/// `weight` for a search, which knows the cell's column and row (`x`, `z`):
/// a division here would run for every step it weighs.
inline fn weightAt(m: *const Map, j: usize, x: usize, z: usize, heavy: u32) u32 {
    const flags = m.flags;
    if ((flags[j] & map_zig.ROAD) != 0) return 1;
    const n: usize = @intCast(m.n);
    const w = x > 0 and (flags[j - 1] & map_zig.BUILT) != 0;
    const e = x + 1 < n and (flags[j + 1] & map_zig.BUILT) != 0;
    const nn = z > 0 and (flags[j - n] & map_zig.BUILT) != 0;
    const s = z + 1 < n and (flags[j + n] & map_zig.BUILT) != 0;
    if ((w and e) or (nn and s)) return heavy * BETWEEN_BUILT;
    if (w or e or nn or s) return heavy * BESIDE_BUILT;
    return heavy;
}

inline fn drivable(m: *const Map, i: usize) bool {
    return (m.flags[i] & map_zig.WALK) != 0 or (m.bridge[i] & 3) >= map_zig.BRIDGE_ROAD;
}

/// The steps a dinosaur may take from cell (x, z), a bit a step (EAST ...
/// NORTH_WEST, in the order of STEP_X and STEP_Z): `Map.canStep` to each
/// neighbor, read straight off the grids.
pub fn dinosaurSteps(m: *const Map, x: usize, z: usize) u8 {
    const n: usize = @intCast(m.n);
    if (x >= n or z >= n) return 0;
    const e = m.openEast(x, z);
    const w = x > 0 and m.openEast(x - 1, z);
    const s = m.openSouth(x, z);
    const nn = z > 0 and m.openSouth(x, z - 1);
    var steps: u8 = 0;
    if (e) steps |= EAST;
    if (w) steps |= WEST;
    if (s) steps |= SOUTH;
    if (nn) steps |= NORTH;
    if (e and s and m.openSouth(x + 1, z) and m.openEast(x, z + 1)) steps |= SOUTH_EAST;
    if (w and s and m.openSouth(x - 1, z) and m.openEast(x - 1, z + 1)) steps |= SOUTH_WEST;
    if (e and nn and m.openSouth(x + 1, z - 1) and m.openEast(x, z - 1)) steps |= NORTH_EAST;
    if (w and nn and m.openSouth(x - 1, z - 1) and m.openEast(x - 1, z - 1)) steps |= NORTH_WEST;
    return steps;
}

/// How many times dearer a step into water is than one on dry ground, for
/// an animal that wades but does not swim: it walks round a pond where that
/// is not much further, and through it where it is (a strip of land beside
/// a pond, a long way round). A swimmer's water costs what land does.
pub const WADE_COST: u32 = 2;

/// Whether a dinosaur with reach `wet` may stand in cell `i` on a route:
/// dry ground of its own region (`Wet.region`) or water it can enter
/// (`Map.wetOpen`).
inline fn wetOpen(m: *const Map, wet: map_zig.Wet, i: usize) bool {
    if ((m.flags[i] & map_zig.WALK) != 0) return wet.region < 0 or m.regions_dirty or m.region[i] == wet.region;
    return m.wetOpen(wet, i);
}

/// `dinosaurSteps` for a dinosaur that can cross water (`wet`): the same
/// rule, with the water it can enter open and dry ground only in its region.
pub fn wetSteps(m: *const Map, wet: map_zig.Wet, x: usize, z: usize) u8 {
    const n: usize = @intCast(m.n);
    if (x >= n or z >= n) return 0;
    const i = z * n + x;
    if (!wetOpen(m, wet, i)) return 0;
    const n1 = n + 1;
    // Open cells beside this one, and the edges to them clear of fences.
    const ce = x + 1 < n and wetOpen(m, wet, i + 1);
    const cw = x > 0 and wetOpen(m, wet, i - 1);
    const cs = z + 1 < n and wetOpen(m, wet, i + n);
    const cn = z > 0 and wetOpen(m, wet, i - n);
    const e = ce and m.fence_v[z * n1 + x + 1] == map_zig.FENCE_NONE;
    const w = cw and m.fence_v[z * n1 + x] == map_zig.FENCE_NONE;
    const s = cs and m.fence_h[(z + 1) * n + x] == map_zig.FENCE_NONE;
    const nn = cn and m.fence_h[z * n + x] == map_zig.FENCE_NONE;
    var steps: u8 = 0;
    if (e) steps |= EAST;
    if (w) steps |= WEST;
    if (s) steps |= SOUTH;
    if (nn) steps |= NORTH;
    // A diagonal: the cell it enters open, and the two edges of that cell
    // facing the two side cells clear (as `dinosaurSteps`).
    if (e and s and wetOpen(m, wet, i + n + 1) and m.fence_h[(z + 1) * n + x + 1] == map_zig.FENCE_NONE and m.fence_v[(z + 1) * n1 + x + 1] == map_zig.FENCE_NONE) steps |= SOUTH_EAST;
    if (w and s and wetOpen(m, wet, i + n - 1) and m.fence_h[(z + 1) * n + x - 1] == map_zig.FENCE_NONE and m.fence_v[(z + 1) * n1 + x] == map_zig.FENCE_NONE) steps |= SOUTH_WEST;
    if (e and nn and wetOpen(m, wet, i - n + 1) and m.fence_h[z * n + x + 1] == map_zig.FENCE_NONE and m.fence_v[(z - 1) * n1 + x + 1] == map_zig.FENCE_NONE) steps |= NORTH_EAST;
    if (w and nn and wetOpen(m, wet, i - n - 1) and m.fence_h[z * n + x - 1] == map_zig.FENCE_NONE and m.fence_v[(z - 1) * n1 + x] == map_zig.FENCE_NONE) steps |= NORTH_WEST;
    return steps;
}

/// What a step onto cell `j` weighs for a dinosaur with reach `wet`: 1 on
/// dry ground (and on a track bridge's deck), `WADE_COST` in water for one
/// that does not swim, 1 for one that does.
inline fn wetWeight(m: *const Map, wet: map_zig.Wet, j: usize) u32 {
    if (wet.swims or (m.flags[j] & map_zig.WALK) != 0) return 1;
    return WADE_COST;
}

/// The steps a vehicle may take from cell (x, z): onto a drivable neighbor,
/// diagonally only past two drivable cells (the vehicles' grid had the
/// engine's "only if no obstacles" rule), across a fence only through a gate.
pub fn vehicleSteps(m: *const Map, x: usize, z: usize) u8 {
    return fencedSteps(m, x, z, wheelSteps(m, x, z), true);
}

/// The steps a bus may take from cell (x, z): a vehicle's, but none across
/// a fence, not even at a gate.
pub fn busSteps(m: *const Map, x: usize, z: usize) u8 {
    return fencedSteps(m, x, z, wheelSteps(m, x, z), false);
}

/// The steps onto drivable cells from (x, z), whatever fences stand.
fn wheelSteps(m: *const Map, x: usize, z: usize) u8 {
    const n: usize = @intCast(m.n);
    if (x >= n or z >= n) return 0;
    const i = z * n + x;
    const e = x + 1 < n and drivable(m, i + 1);
    const w = x > 0 and drivable(m, i - 1);
    const s = z + 1 < n and drivable(m, i + n);
    const nn = z > 0 and drivable(m, i - n);
    var steps: u8 = 0;
    if (e) steps |= EAST;
    if (w) steps |= WEST;
    if (s) steps |= SOUTH;
    if (nn) steps |= NORTH;
    if (e and s and drivable(m, i + n + 1)) steps |= SOUTH_EAST;
    if (w and s and drivable(m, i + n - 1)) steps |= SOUTH_WEST;
    if (e and nn and drivable(m, i - n + 1)) steps |= NORTH_EAST;
    if (w and nn and drivable(m, i - n - 1)) steps |= NORTH_WEST;
    return steps;
}

/// `steps` less those across a fence: a straight one only through a gate
/// (`gates`), a diagonal one only with the four edges round its corner clear.
fn fencedSteps(m: *const Map, x: usize, z: usize, wheels: u8, gates: bool) u8 {
    var steps = wheels;
    if (steps == 0) return 0;
    const ix: i64 = @intCast(x);
    const iz: i64 = @intCast(z);
    // The edges to the east, west, south and north of the cell.
    const e = m.fenceBetween(ix, iz, ix + 1, iz) == map_zig.FENCE_NONE;
    const w = m.fenceBetween(ix, iz, ix - 1, iz) == map_zig.FENCE_NONE;
    const s = m.fenceBetween(ix, iz, ix, iz + 1) == map_zig.FENCE_NONE;
    const nn = m.fenceBetween(ix, iz, ix, iz - 1) == map_zig.FENCE_NONE;
    if (!e and !(gates and m.gateBetween(ix, iz, ix + 1, iz))) steps &= ~EAST;
    if (!w and !(gates and m.gateBetween(ix, iz, ix - 1, iz))) steps &= ~WEST;
    if (!s and !(gates and m.gateBetween(ix, iz, ix, iz + 1))) steps &= ~SOUTH;
    if (!nn and !(gates and m.gateBetween(ix, iz, ix, iz - 1))) steps &= ~NORTH;
    // A diagonal: the two edges of this cell it leaves by and the two of the
    // cell it enters that face them.
    if ((steps & SOUTH_EAST) != 0 and !(e and s and m.fenceBetween(ix + 1, iz, ix + 1, iz + 1) == map_zig.FENCE_NONE and m.fenceBetween(ix, iz + 1, ix + 1, iz + 1) == map_zig.FENCE_NONE)) steps &= ~SOUTH_EAST;
    if ((steps & SOUTH_WEST) != 0 and !(w and s and m.fenceBetween(ix - 1, iz, ix - 1, iz + 1) == map_zig.FENCE_NONE and m.fenceBetween(ix, iz + 1, ix - 1, iz + 1) == map_zig.FENCE_NONE)) steps &= ~SOUTH_WEST;
    if ((steps & NORTH_EAST) != 0 and !(e and nn and m.fenceBetween(ix + 1, iz, ix + 1, iz - 1) == map_zig.FENCE_NONE and m.fenceBetween(ix, iz - 1, ix + 1, iz - 1) == map_zig.FENCE_NONE)) steps &= ~NORTH_EAST;
    if ((steps & NORTH_WEST) != 0 and !(w and nn and m.fenceBetween(ix - 1, iz, ix - 1, iz - 1) == map_zig.FENCE_NONE and m.fenceBetween(ix, iz - 1, ix - 1, iz - 1) == map_zig.FENCE_NONE)) steps &= ~NORTH_WEST;
    return steps;
}

/// The zone of cell `i` for a ground vehicle (`Map.zone`): cells with the
/// same number are joined by its steps (`vehicleSteps`, so through gates and
/// never over a fence), -1 where no vehicle can be. Flooded again when the
/// map has changed since (`Map.rev`). For the rangers' jobs: a jeep is only
/// sent where it can drive (Matt, 2026-12-13: "If an exhibit has no gate
/// then rangers can't access them via ground vehicle").
pub fn zoneOf(m: *Map, i: i64) i32 {
    if (m.n <= 0 or i < 0 or i >= m.n * m.n) return -1;
    if (m.zone_rev != m.rev) floodZones(m);
    return m.zone[@intCast(i)];
}

fn floodZones(m: *Map) void {
    const n: usize = @intCast(m.n);
    if (m.zone.len != n * n) {
        if (m.zone.len != 0) gd.allocator.free(m.zone);
        m.zone = gd.allocator.alloc(i32, n * n) catch @trap();
    }
    @memset(m.zone, -1);
    var stack: List(i32) = .{};
    defer stack.free();
    var next: i32 = 0;
    const in: i64 = @intCast(n);
    const offset = [8]i64{ 1, -1, in, -in, in + 1, in - 1, 1 - in, -in - 1 };
    for (0..n * n) |start| {
        if (m.zone[start] >= 0 or !drivable(m, start)) continue;
        m.zone[start] = next;
        stack.clear();
        stack.push(@intCast(start));
        while (stack.len > 0) {
            stack.len -= 1;
            const i: usize = @intCast(stack.buf[stack.len]);
            const steps = vehicleSteps(m, i % n, i / n);
            inline for (0..8) |d| {
                if ((steps & (@as(u8, 1) << d)) != 0) {
                    const j: usize = @intCast(@as(i64, @intCast(i)) + offset[d]);
                    if (m.zone[j] < 0) {
                        m.zone[j] = next;
                        stack.push(@intCast(j));
                    }
                }
            }
        }
        next += 1;
    }
    m.zone_rev = m.rev;
}

/// The cheapest route from cell `from` to cell `to` (indices, z * n + x) for
/// `kind`, into `out` cell by cell with both ends, or nothing if there is no
/// way (or a cell is off the map). `from == to` is a route of one cell.
/// `off_road` is the weight of a cell that is not road, for a vehicle or a
/// bus (clamped to 1..OFF_ROAD_MAX; a road weighs 1); a dinosaur's steps all weigh 1.
///
/// For a dinosaur, when the regions are flooded (`Map.settle()`, which the
/// caller does before a job), two cells in different regions are answered at
/// once: a region is exactly what a dinosaur can reach.
///
/// `wet` lets a dinosaur cross the water it can wade or swim (`Map.Wet`):
/// its route may go through such water and over dry ground of its own
/// region only, so water never joins two regions. With no reach (`.{}`) a
/// route is exactly as it always was.
pub fn find(m: *const Map, s: *Scratch, comptime kind: Kind, from: i64, to: i64, off_road: u32, wet: map_zig.Wet, out: *List(i32)) void {
    out.clear();
    s.expanded = 0;
    // One search, with the cells it expanded as the zone's value.
    const zone = trace.zone(@src(), "Route search");
    defer {
        zone.value(s.expanded);
        zone.end();
    }
    if (m.n <= 0) return;
    const n: usize = @intCast(m.n);
    const cells = n * n;
    if (cells > CELLS_MOST) return;
    if (from < 0 or to < 0 or from >= @as(i64, @intCast(cells)) or to >= @as(i64, @intCast(cells))) return;
    const start: usize = @intCast(from);
    const goal: usize = @intCast(to);
    if (start == goal) {
        out.push(@intCast(start));
        return;
    }
    switch (kind) {
        .dinosaur => if (wet.any()) {
            if (!wetOpen(m, wet, start) or !wetOpen(m, wet, goal)) return;
        } else {
            if ((m.flags[start] & m.flags[goal] & map_zig.WALK) == 0) return;
            if (!m.regions_dirty and m.region[start] != m.region[goal]) return;
        },
        .vehicle, .bus => if (!drivable(m, goal)) return,
    }
    const wheels = kind != .dinosaur;
    const wetting = kind == .dinosaur and wet.any();
    const heavy: u32 = if (wheels) std.math.clamp(off_road, 1, OFF_ROAD_MAX) else 1;
    const sx: i64 = @intCast(start % n);
    const sz: i64 = @intCast(start / n);
    const gx: i64 = @intCast(goal % n);
    const gz: i64 = @intCast(goal / n);
    const in: i64 = @intCast(n);
    const offset = [8]i64{ 1, -1, in, -in, in + 1, in - 1, 1 - in, -in - 1 };
    // A cell's row without dividing for every cell taken: exact below
    // CELLS_MOST (the comptime check beside ROW_SHIFT).
    const rows: u64 = ((@as(u64, 1) << ROW_SHIFT) + n - 1) / n;

    s.begin(cells);
    // A vehicle's way that touches a road has at least this many steps off
    // it at the goal's end (see the head of the file).
    var goal_far: u64 = 0;
    if (wheels) {
        s.roads(m);
        goal_far = s.nodes[goal].far;
    }
    const nodes = s.nodes;
    const round = s.round;
    nodes[start].mark = round;
    nodes[start].key = 0;
    nodes[start].via = 0;
    const grouped = kind == .dinosaur;
    s.push(grouped, entry(0, 0, 0, start));
    var found = false;
    while (s.open()) {
        const i = cellOf(s.pop(grouped));
        if ((nodes[i].via & CLOSED) != 0) continue;
        nodes[i].via |= CLOSED;
        s.expanded += 1;
        if (i == goal) {
            found = true;
            break;
        }
        const z: usize = @intCast((@as(u64, i) * rows) >> ROW_SHIFT);
        const x = i - z * n;
        const steps = switch (kind) {
            .dinosaur => if (wetting) wetSteps(m, wet, x, z) else dinosaurSteps(m, x, z),
            .vehicle => vehicleSteps(m, x, z),
            .bus => busSteps(m, x, z),
        };
        if (steps == 0) continue;
        const here = nodes[i].key;
        inline for (0..8) |d| {
            if ((steps & (@as(u8, 1) << d)) != 0) step: {
                const j: usize = @intCast(@as(i64, @intCast(i)) + offset[d]);
                const jx: i64 = @as(i64, @intCast(x)) + STEP_X[d];
                const jz: i64 = @as(i64, @intCast(z)) + STEP_Z[d];
                const w: u32 = if (wheels) weightAt(m, j, @intCast(jx), @intCast(jz), heavy) else if (wetting) wetWeight(m, wet, j) else 1;
                const candidate = here + w * (if (d < 4) Q else P);
                const node = &nodes[j];
                if (node.mark == round) {
                    // Octile distance is consistent. Keep the vehicle search
                    // able to reopen a cell if its road estimate ever changes.
                    if (kind == .dinosaur and (node.via & CLOSED) != 0) break :step;
                    if (candidate >= node.key) break :step;
                }
                node.mark = round;
                node.key = candidate;
                node.via = d;
                // The least still to go: diagonal steps while both axes are off, then straight ones.
                const ax: u64 = @abs(jx - gx);
                const az: u64 = @abs(jz - gz);
                const lo = @min(ax, az);
                const hi = @max(ax, az);
                // Octile lower bound in the same units as the accumulated key.
                var least = (hi - lo) * Q + lo * P;
                if (wheels and heavy > 1) {
                    // Off the road all the way (every step heavy), or off it
                    // to a road and off it again at the goal: the lesser.
                    const here_far: u64 = node.far;
                    const off_steps = (if (here_far > 0) here_far - 1 else 0) + goal_far;
                    least += (heavy - 1) * @min(least, off_steps * Q);
                }
                const off_line: u64 = @abs((jx - gx) * (sz - gz) - (sx - gx) * (jz - gz));
                s.push(grouped, entry(candidate + least, least, off_line, j));
            }
        }
    }
    if (!found) return;
    // Back from the goal by the steps taken, then turned round.
    var at = goal;
    while (true) {
        out.push(@intCast(at));
        if (at == start) break;
        const d: usize = nodes[at].via & 7;
        at = @intCast(@as(i64, @intCast(at)) - offset[d]);
    }
    std.mem.reverse(i32, out.buf[0..out.len]);
}

/// What a route costs by the rules above, for a test: the sum of its steps
/// (a step onto a cell costs its length times the cell's weight, `weight`,
/// for a vehicle or a bus). -1 if two cells in a row are not neighbors.
pub fn cost(m: *const Map, comptime kind: Kind, route: []const i64, off_road: u32) f64 {
    const n: i64 = m.n;
    var straight: u64 = 0;
    var diagonal: u64 = 0;
    var k: usize = 1;
    while (k < route.len) : (k += 1) {
        const a = route[k - 1];
        const b = route[k];
        if (a < 0 or b < 0 or a >= n * n or b >= n * n) return -1.0;
        const dx = @abs(@mod(b, n) - @mod(a, n));
        const dz = @abs(@divFloor(b, n) - @divFloor(a, n));
        if (dx > 1 or dz > 1 or dx + dz == 0) return -1.0;
        const w: u64 = if (kind != .dinosaur) weight(m, @intCast(b), @max(1, off_road)) else 1;
        if (dx + dz == 2) diagonal += w else straight += w;
    }
    return value(straight, diagonal);
}

test "the grouped queue and the front slot give entries back in order, whatever order they come in" {
    // A search never pushes a key below the one being served. This does, to
    // check that a served group steps aside and comes back whole.
    var prng = std.Random.DefaultPrng.init(884733);
    const r = prng.random();
    var s: Scratch = .{};
    defer s.free();
    var want: std.ArrayList(Entry) = .empty;
    defer want.deinit(std.testing.allocator);
    for ([_]u64{ 1, 3, 40, 5000 }) |keys| {
        s.begin(0);
        want.clearRetainingCapacity();
        var cell: usize = 0;
        for (0..6000) |turn| {
            // Mostly pushes at first, then mostly pops, as a search that fills and drains.
            const pushes = if (turn < 3000) r.uintLessThan(usize, 4) else r.uintLessThan(usize, 2);
            for (0..pushes) |_| {
                const e = entry(r.uintLessThan(u64, keys) * Q, r.uintLessThan(u64, 50) * Q, r.uintLessThan(u64, 9), cell);
                cell += 1;
                s.push(true, e);
                try want.append(std.testing.allocator, e);
            }
            if (!s.open()) continue;
            const got = s.pop(true);
            var least: usize = 0;
            for (want.items, 0..) |e, at| {
                if (e < want.items[least]) least = at;
            }
            try std.testing.expectEqual(want.swapRemove(least), got);
        }
        while (s.open()) {
            const got = s.pop(true);
            var least: usize = 0;
            for (want.items, 0..) |e, at| {
                if (e < want.items[least]) least = at;
            }
            try std.testing.expectEqual(want.swapRemove(least), got);
        }
        try std.testing.expectEqual(0, want.items.len);
        // The search outgrew the heap on the way.
        try std.testing.expect(s.grouping);
        try std.testing.expectEqual(0, s.queue.len);
    }
}
