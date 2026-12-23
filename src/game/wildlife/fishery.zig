//! Connected swimming pools and shared, replenishing stocks of fish.
//! Survey results depend only on the settled map and its enclosure rules.
//! Sparse fished patches remain in sorted map order across checkpoints.
const std = @import("std");
const park = @import("park");
const Batch = @import("../dinosaurs/dinos.zig").DinoBatch;
const alloc = park.storage.host.allocator;
pub const dirs = [_][2]i64{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } };

pub const Pool = struct {
    /// The cells of one pool after another.
    cells: std.ArrayList(i32) = .empty,
    /// Where each pool begins in `cells`.
    starts: std.ArrayList(usize) = .empty,
    parent: std.AutoHashMapUnmanaged(i32, i32) = .empty,
    fn deinit(self: *Pool) void {
        self.cells.deinit(alloc);
        self.starts.deinit(alloc);
        self.parent.deinit(alloc);
    }
    pub fn bank(self: *const Pool, target: i32) ?i32 {
        var cell = self.parent.get(target) orelse return null;
        while (self.parent.get(cell)) |next| cell = next;
        return cell;
    }
};

pub const Survey = struct {
    revision: ?u64 = null,
    reserve: bool = false,
    regions: std.AutoHashMapUnmanaged(i32, Pool) = .empty,
    seen: std.ArrayList(u8) = .empty,
    banks: std.ArrayList(i32) = .empty,
    fn clear(self: *Survey) void {
        var it = self.regions.valueIterator();
        while (it.next()) |r| r.deinit();
        self.regions.clearRetainingCapacity();
    }
    pub fn update(self: *Survey, revision: u64, reserve: bool) void {
        if (self.revision == revision and self.reserve == reserve) return;
        self.clear();
        self.revision = revision;
        self.reserve = reserve;
    }
    pub fn deinit(self: *Survey) void {
        self.clear();
        self.regions.deinit(alloc);
        self.seen.deinit(alloc);
        self.banks.deinit(alloc);
    }
};

// Only a private island touching this pool alone can be another landfall.
fn island(m: *park.map.Map, region: i32, seen: []const u8) bool {
    if (!m.isExhibit(region)) return false;
    for (m.regionInfo(region).?.shore) |id| {
        const x = @rem(id, m.n);
        const z = @divTrunc(id, m.n);
        for (dirs) |dir| {
            const nx = x + dir[0];
            const nz = z + dir[1];
            if (m.isWater(nx, nz) and m.fenceBetween(x, z, nx, nz) == park.map.FENCE_NONE and
                seen[m.index(nx, nz)] != 1) return false;
        }
    }
    return true;
}

pub fn open(m: *park.map.Map, x: i64, z: i64, nx: i64, nz: i64) bool {
    return m.isWater(nx, nz) and !m.isBridge(nx, nz) and m.fenceBetween(x, z, nx, nz) == park.map.FENCE_NONE;
}

// In the same order as WaterHabitat, a flood from the first shore supplies
// both a random-access list and the shortest path back to that particular bank.
fn flood(s: *Survey, region: i32, out: *Pool) !void {
    const m = &park.world.get().map;
    const info = m.regionInfo(region) orelse return;
    if (info.shore.len == 0 or (!s.reserve and !m.isExhibit(region))) return;
    try s.seen.resize(alloc, m.flags.len);
    const seen = s.seen.items;
    @memset(seen, 0);
    for (info.shore) |shore| {
        const sx = @rem(shore, m.n);
        const sz = @divTrunc(shore, m.n);
        for (dirs) |side| {
            const fx = sx + side[0];
            const fz = sz + side[1];
            if (!open(m, sx, sz, fx, fz)) continue;
            const first = m.index(fx, fz);
            if (seen[first] != 0 or (s.reserve and m.isSea(fx, fz))) continue;
            const start = out.cells.items.len;
            try out.cells.append(alloc, @intCast(first));
            try out.parent.put(alloc, @intCast(first), shore);
            seen[first] = 1;
            s.banks.clearRetainingCapacity();
            var enclosed = true;
            var i = start;
            while (i < out.cells.items.len) : (i += 1) {
                const cell = out.cells.items[i];
                const x = @rem(cell, m.n);
                const z = @divTrunc(cell, m.n);
                for (dirs) |dir| {
                    const nx = x + dir[0];
                    const nz = z + dir[1];
                    if (m.fenceBetween(x, z, nx, nz) != park.map.FENCE_NONE) continue;
                    if (!m.inBounds(nx, nz)) {
                        enclosed = false;
                        continue;
                    }
                    const next = m.index(nx, nz);
                    if (m.isWater(nx, nz) and !m.isBridge(nx, nz)) {
                        if (seen[next] != 0) continue;
                        seen[next] = 1;
                        try out.cells.append(alloc, @intCast(next));
                        try out.parent.put(alloc, @intCast(next), cell);
                    } else if (m.isWalkable(nx, nz)) {
                        const other = m.regionAt(nx, nz);
                        if (other == region) continue;
                        if (other < 0) {
                            enclosed = false;
                        } else if (std.mem.findScalar(i32, s.banks.items, other) == null) {
                            try s.banks.append(alloc, other);
                        }
                    }
                }
            }
            for (s.banks.items) |other| if (!island(m, other, seen)) {
                enclosed = false;
                break;
            };
            for (out.cells.items[start..]) |cell| {
                seen[@intCast(cell)] = 2;
                if (!enclosed) _ = out.parent.remove(cell);
            }
            if (enclosed) try out.starts.append(alloc, start) else out.cells.shrinkRetainingCapacity(start);
        }
    }
    if (s.reserve) try nearest(s, info.shore, out);
}

/// A lake in a reserve can be hundreds of meters long. Lead each cell to
/// the bank nearest to it instead of the one the flood began at, so that
/// an animal enters the water where it stands.
fn nearest(s: *Survey, shores: []const i32, out: *Pool) !void {
    const m = &park.world.get().map;
    var ways: std.AutoHashMapUnmanaged(i32, i32) = .empty;
    errdefer ways.deinit(alloc);
    const queue = &s.banks;
    queue.clearRetainingCapacity();
    for (shores) |shore| try spread(m, shore, &out.parent, &ways, queue);
    var i: usize = 0;
    while (i < queue.items.len) : (i += 1) try spread(m, queue.items[i], &out.parent, &ways, queue);
    out.parent.deinit(alloc);
    out.parent = ways;
}
fn spread(m: *park.map.Map, from: i32, pool_cells: *const std.AutoHashMapUnmanaged(i32, i32), ways: *std.AutoHashMapUnmanaged(i32, i32), queue: *std.ArrayList(i32)) !void {
    const x = @rem(from, m.n);
    const z = @divTrunc(from, m.n);
    for (dirs) |dir| {
        if (!open(m, x, z, x + dir[0], z + dir[1])) continue;
        const next: i32 = @intCast(m.index(x + dir[0], z + dir[1]));
        if (!pool_cells.contains(next) or ways.contains(next)) continue;
        try ways.put(alloc, next, from);
        try queue.append(alloc, next);
    }
}

pub fn pool(b: *Batch, region: i32) !*const Pool {
    const s = &b.ecology.survey;
    if (s.regions.getPtr(region)) |known| return known;
    var result: Pool = .{};
    errdefer result.deinit();
    try flood(s, region, &result);
    try s.regions.put(alloc, region, result);
    return s.regions.getPtr(region).?;
}

pub const Patch = struct {
    cell: i32,
    kg: f64,
    last: f64,
    pub fn valid(self: Patch, clock: f64) bool {
        const n = park.world.get().map.n;
        return self.cell >= 0 and self.cell < n * n and @rem(@rem(self.cell, n), 8) == 0 and @rem(@divTrunc(self.cell, n), 8) == 0 and
            self.kg >= 0 and self.kg <= 640 and self.last >= 0 and self.last <= clock;
    }
};
pub fn patchOf(cell: i32) i32 {
    const n: i32 = @intCast(park.world.get().map.n);
    return @divTrunc(cell, n * 8) * n * 8 + @divTrunc(@rem(cell, n), 8) * 8;
}

/// Fish a cell can feed for each meter of water over its bed, and the depth
/// past which more water adds none. Shallow ponds hold few fish, and fewer
/// still when a drought draws them down. The deepest lakes hold 10 kg a cell.
const kg_per_meter = 2.5;
const deepest = 4;

/// The fish a patch holds when nothing has been caught there.
pub fn capacity(patch: i32) f64 {
    const m = &park.world.get().map;
    const x0 = @rem(patch, m.n);
    const z0 = @divTrunc(patch, m.n);
    var kg: f64 = 0;
    var z = z0;
    while (z < @min(m.n, z0 + 8)) : (z += 1) {
        var x = x0;
        while (x < @min(m.n, x0 + 8)) : (x += 1) if (m.isWater(x, z)) {
            kg += kg_per_meter * std.math.clamp(m.levelAt(x, z) - m.cellHeight(x, z), 0, deepest);
        };
    }
    return kg;
}
fn position(rows: []const Patch, patch: i32) usize {
    var lo: usize = 0;
    var hi = rows.len;
    while (lo < hi) {
        const mid = (lo + hi) / 2;
        if (rows[mid].cell < patch) lo = mid + 1 else hi = mid;
    }
    return lo;
}
const seed = 0.04;
fn balance(b: *const Batch, row: Patch, cap: f64) f64 {
    if (cap <= 0) return 0;
    const base = std.math.clamp(row.kg, cap * seed, cap);
    const days = (b.kernel.pasture.clock - row.last) / b.kernel.tune.Game_DAY_LENGTH;
    return cap / (1 + (cap / base - 1) * @exp(-0.35 * days));
}

pub fn density(b: *const Batch, cell: i32) f64 {
    const patch = patchOf(cell);
    const rows = b.ecology.fish.items;
    const i = position(rows, patch);
    if (i == rows.len or rows[i].cell != patch) return 1;
    const cap = capacity(patch);
    return if (cap > 0) balance(b, rows[i], cap) / cap else 0;
}

/// Water that holds less than this many kg is hardly worth a trip.
pub const worthwhile = 16;

/// How good a place looks to a fisher: `density`, less where the water
/// is not `worthwhile`.
pub fn prospect(b: *const Batch, cell: i32) f64 {
    return density(b, cell) * @min(1, capacity(patchOf(cell)) / worthwhile);
}

pub fn take(b: *Batch, cell: i32, want: f64, rng: *park.rng.Rng) !f64 {
    const patch = patchOf(cell);
    const cap = capacity(patch);
    if (cap <= 0) return 0;
    const rows = &b.ecology.fish;
    const i = position(rows.items, patch);
    const known = i < rows.items.len and rows.items[i].cell == patch;
    const have = if (known) balance(b, rows.items[i], cap) else cap;
    if (rng.float() >= @min(1, have / cap * 1.6)) return 0;
    const kg = @min(want, have - cap * seed);
    if (kg <= 1e-12 * cap) return 0;
    const changed = Patch{ .cell = patch, .kg = have - kg, .last = b.kernel.pasture.clock };
    if (known) rows.items[i] = changed else try rows.insert(alloc, i, changed);
    b.ecology.caught += kg;
    return kg;
}

pub fn best(b: *const Batch, cells: []const i32, x: f64, z: f64, rng: *park.rng.Rng) ?i32 {
    const g = park.animals.Ground.now();
    var score: f64 = -std.math.inf(f64);
    var at: ?i32 = null;
    for (0..@min(24, cells.len)) |j| {
        const c = cells[if (cells.len <= 24) j else @as(usize, @intCast(rng.below(cells.len)))];
        const p = g.m.cellCenter(@rem(c, g.n()), @divTrunc(c, g.n()));
        const s = prospect(b, c) - park.animals.hyp(p.x - x, p.z - z) / (400 * g.cell());
        if (s > score) {
            score = s;
            at = c;
        }
    }
    return at;
}
