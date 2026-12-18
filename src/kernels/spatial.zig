//! The spatial index: who is near. One grid over every animal (dinosaurs,
//! goats, pigs, the dead among them), rebuilt each tick from the rows
//! (animals.zig), so that nothing looks at every animal to find the few
//! beside it. Part of the one `World` (inside its `Animals`).
//!
//! An entry is a place, the row it came from and what it is in a few bits
//! (`flags`), so most questions are answered without touching a row. Ask with
//! `near(x, z, r)`: it walks the entries of the squares the circle touches,
//! and the caller checks the distance and the bits it cares about (`wanted`).
//! Guests and staff (workstreams C and G) ask the same way; the grid can take
//! other kinds of entries when theirs are rows too.
const gd = @import("storage.zig").host;

/// A list that grows, with memory from the engine (no libc, no std
/// containers: this builds for the browser too).
pub fn List(comptime T: type) type {
    return struct {
        items: []T = &.{},
        len: usize = 0,
        const Self = @This();

        pub fn deinit(self: *Self) void {
            if (self.items.len > 0) gd.allocator.free(self.items);
            self.* = .{};
        }
        pub inline fn clear(self: *Self) void {
            self.len = 0;
        }
        pub fn reserve(self: *Self, need: usize) void {
            if (need <= self.items.len) return;
            var cap: usize = if (self.items.len == 0) 16 else self.items.len * 2;
            while (cap < need) cap *= 2;
            const next = gd.allocator.alloc(T, cap) catch return;
            @memcpy(next[0..self.len], self.items[0..self.len]);
            if (self.items.len > 0) gd.allocator.free(self.items);
            self.items = next;
        }
        pub inline fn push(self: *Self, v: T) void {
            if (self.len == self.items.len) {
                self.reserve(self.len + 1);
                if (self.len == self.items.len) return; // out of memory: dropped
            }
            self.items[self.len] = v;
            self.len += 1;
        }
        pub inline fn slice(self: *const Self) []T {
            return self.items[0..self.len];
        }
        /// At least `n` long: what is added is `fill`.
        pub fn grow(self: *Self, n: usize, fill: T) void {
            self.reserve(n);
            if (self.items.len < n) return; // out of memory
            while (self.len < n) : (self.len += 1) self.items[self.len] = fill;
        }
    };
}

/// What an entry is: the table its row is in.
pub const DINO: u32 = 0;
pub const GOAT: u32 = 1;
pub const PIG: u32 = 2;
pub const KINDS: u32 = 3;

/// An entry's bits. The first few mean the same for every kind.
pub const DEAD: u32 = 1; // a carcass
pub const CARRIED: u32 = 2; // riding in a jeep or under a helicopter: not on the ground
pub const CARNIVORE: u32 = 4;
pub const IN_WATER: u32 = 8; // standing or swimming in open water
pub const ASLEEP: u32 = 16; // tranquilized
pub const DOZING: u32 = 32;
pub const HUNTING: u32 = 64; // after prey, at a run or a stalk
pub const STALKING: u32 = 128;
pub const GUARD: u32 = 256; // a grown armed plant-eater
pub const FLEEING: u32 = 512;
pub const GONE: u32 = 1024; // queued for deletion: counts for nothing
pub const MALE: u32 = 2048;
pub const GROWN: u32 = 4096; // dinosaurs: growth of a half or more. Livestock: adult
pub const AFTER_STOCK: u32 = 8192; // a hunter whose prey is a goat or a pig
pub const BASKING: u32 = 16384;
pub const MOVING: u32 = 32768; // livestock: has somewhere to go
pub const WILD: u32 = 65536; // livestock: alive outside any exhibit

/// The bits by name, for the script (`Animals.E_...`).
pub const Bits = struct {
    pub const E_DEAD = DEAD;
    pub const E_CARRIED = CARRIED;
    pub const E_CARNIVORE = CARNIVORE;
    pub const E_IN_WATER = IN_WATER;
    pub const E_ASLEEP = ASLEEP;
    pub const E_DOZING = DOZING;
    pub const E_HUNTING = HUNTING;
    pub const E_STALKING = STALKING;
    pub const E_GUARD = GUARD;
    pub const E_FLEEING = FLEEING;
    pub const E_GONE = GONE;
    pub const E_MALE = MALE;
    pub const E_GROWN = GROWN;
    pub const E_AFTER_STOCK = AFTER_STOCK;
    pub const E_BASKING = BASKING;
    pub const E_MOVING = MOVING;
    pub const E_WILD = WILD;
};

pub const Entry = extern struct {
    x: f32,
    z: f32,
    /// The row in its table, and the kind in the top four bits.
    id: u32,
    flags: u32,

    pub inline fn row(self: Entry) usize {
        return self.id & 0x0FFFFFFF;
    }
    pub inline fn kind(self: Entry) u32 {
        return self.id >> 28;
    }
};

pub const SpatialIndex = struct {
    /// Meters a square. Wider than most questions' reach, so a look takes in
    /// four to nine squares.
    square: f32 = 16.0,
    /// Squares a side: the map and a margin (a flyer or a swimmer past the
    /// edge is kept in the outermost square).
    side: usize = 0,
    starts: []u32 = &.{}, // side * side + 1: where each square's entries begin
    sorted: []Entry = &.{},
    staged: List(Entry) = .{},
    counts: []u32 = &.{},
    /// Entries in the grid, as of the last `build`.
    count: usize = 0,
    /// Goes up with every `build`.
    rev: u64 = 0,

    pub fn init(self: *SpatialIndex) void {
        self.* = .{};
    }
    pub fn deinit(self: *SpatialIndex) void {
        if (self.starts.len > 0) gd.allocator.free(self.starts);
        if (self.sorted.len > 0) gd.allocator.free(self.sorted);
        if (self.counts.len > 0) gd.allocator.free(self.counts);
        self.staged.deinit();
        self.* = .{};
    }

    /// The ground the grid covers: `extent` meters a side from the origin.
    pub fn resize(self: *SpatialIndex, extent: f64) void {
        const want: usize = @intFromFloat(@max(1.0, @ceil(extent / @as(f64, self.square))));
        if (want == self.side) return;
        if (self.starts.len > 0) gd.allocator.free(self.starts);
        if (self.counts.len > 0) gd.allocator.free(self.counts);
        self.starts = gd.allocator.alloc(u32, want * want + 1) catch &.{};
        self.counts = gd.allocator.alloc(u32, want * want) catch &.{};
        self.side = if (self.starts.len > 0 and self.counts.len > 0) want else 0;
        if (self.side > 0) @memset(self.starts, 0);
        self.count = 0;
    }

    inline fn squareOf(self: *const SpatialIndex, v: f32) usize {
        const top: f32 = @floatFromInt(self.side - 1);
        const s = @floor(v / self.square);
        // Not a number, or off the grid: the nearest edge.
        if (!(s > 0.0)) return 0;
        return @intFromFloat(@min(top, s));
    }

    /// A new picture: forget the last one, `add` every animal, then `build`.
    pub fn begin(self: *SpatialIndex) void {
        self.staged.clear();
    }
    pub inline fn add(self: *SpatialIndex, x: f64, z: f64, kind: u32, row: usize, flags: u32) void {
        self.staged.push(.{ .x = @floatCast(x), .z = @floatCast(z), .id = @as(u32, @intCast(row)) | (kind << 28), .flags = flags });
    }
    pub fn build(self: *SpatialIndex) void {
        self.rev += 1;
        self.count = 0;
        if (self.side == 0) return;
        const n = self.staged.len;
        if (self.sorted.len < n) {
            if (self.sorted.len > 0) gd.allocator.free(self.sorted);
            self.sorted = gd.allocator.alloc(Entry, @max(n * 2, 256)) catch &.{};
            if (self.sorted.len < n) return;
        }
        @memset(self.counts, 0);
        const staged = self.staged.slice();
        for (staged) |e| self.counts[self.squareOf(e.z) * self.side + self.squareOf(e.x)] += 1;
        var at: u32 = 0;
        for (self.counts, 0..) |c, i| {
            self.starts[i] = at;
            at += c;
        }
        self.starts[self.counts.len] = at;
        // In the order they were added within a square: rows in order, so the
        // same rows give the same answers.
        @memset(self.counts, 0);
        for (staged) |e| {
            const s = self.squareOf(e.z) * self.side + self.squareOf(e.x);
            self.sorted[self.starts[s] + self.counts[s]] = e;
            self.counts[s] += 1;
        }
        self.count = n;
    }

    /// The entries of the squares a circle of `r` meters round (x, z)
    /// touches: check the distance (`Near.dist2`) and the bits yourself.
    pub fn near(self: *const SpatialIndex, x: f64, z: f64, r: f64) Near {
        var it: Near = .{ .index = self, .x = @floatCast(x), .z = @floatCast(z) };
        if (self.side == 0 or self.count == 0) {
            it.sz = 1;
            it.sz_end = 0;
            return it;
        }
        const rf: f32 = @floatCast(r);
        it.sx0 = self.squareOf(it.x - rf);
        it.sx1 = self.squareOf(it.x + rf);
        it.sz = self.squareOf(it.z - rf);
        it.sz_end = self.squareOf(it.z + rf);
        it.startRow();
        return it;
    }

    /// Every entry, in square order.
    pub inline fn all(self: *const SpatialIndex) []const Entry {
        return self.sorted[0..self.count];
    }
};

/// A walk over the entries near a point (`SpatialIndex.near`).
pub const Near = struct {
    index: *const SpatialIndex,
    x: f32,
    z: f32,
    sx0: usize = 0,
    sx1: usize = 0,
    sz: usize = 0,
    sz_end: usize = 0,
    at: u32 = 0,
    end: u32 = 0,

    // Adjacent squares occupy consecutive slices, including empty
    // squares. Read the whole horizontal span in insertion order.
    inline fn startRow(self: *Near) void {
        const base = self.sz * self.index.side;
        self.at = self.index.starts[base + self.sx0];
        self.end = self.index.starts[base + self.sx1 + 1];
    }

    pub fn next(self: *Near) ?Entry {
        while (true) {
            if (self.at < self.end) {
                const e = self.index.sorted[self.at];
                self.at += 1;
                return e;
            }
            if (self.sz >= self.sz_end) return null;
            self.sz += 1;
            self.startRow();
        }
    }
    /// The squared distance on the ground from the point asked about.
    pub inline fn dist2(self: *const Near, e: Entry) f32 {
        const dx = e.x - self.x;
        const dz = e.z - self.z;
        return dx * dx + dz * dz;
    }
};

/// Whether an entry is of one of `kinds` (bits `1 << kind`), has every bit of
/// `need` and none of `skip`.
pub inline fn wanted(e: Entry, kinds: u32, need: u32, skip: u32) bool {
    return (kinds >> @intCast(e.kind())) & 1 != 0 and e.flags & need == need and e.flags & skip == 0;
}

test "near spans preserve row and square order across holes and clipped edges" {
    const t = @import("std").testing;
    var index: SpatialIndex = .{};
    defer index.deinit();
    index.resize(80);
    index.begin();
    for ([_][2]f64{ .{ 49, 63 }, .{ 17, 16 }, .{ 79, 16 }, .{ 19, 19 }, .{ 32, 16 }, .{ 1, 32 }, .{ 100, 100 } }, 0..) |pt, i|
        index.add(pt[0], pt[1], 0, i, 0);
    index.build();
    var it = index.near(40, 40, 24);
    for ([_]usize{ 1, 3, 4, 2, 0, 6 }) |i| try t.expectEqual(i, it.next().?.row());
    try t.expect(it.next() == null);
    var inside = index.near(40, 40, 23);
    for ([_]usize{ 1, 3, 4, 0 }) |i| try t.expectEqual(i, inside.next().?.row());
    try t.expect(inside.next() == null);
    var corner = index.near(200, 200, 0);
    try t.expectEqual(6, corner.next().?.row());
    try t.expect(corner.next() == null);
    index.begin();
    index.build();
    var empty = index.near(0, 0, 100);
    try t.expect(empty.next() == null);
}
