//! Litter per cell and the last cut on the grass growth clock per block.
//! Jobs read the slices directly. Only the main thread changes a grid.
const gd = @import("storage.zig").host;
const map = @import("map.zig");
const Floats = gd.PackedFloat32Array;

// The extension shares packed storage with the renderer and saves.
// Refresh the read slice on every write in case Godot detached the handle.
const Grid = struct {
    data: Floats,
    values: []const f32 = &.{},

    fn replace(self: *Grid, source: *const Floats) void {
        self.data.deinit();
        self.data = source.share();
        self.values = self.data.items();
    }

    fn write(self: *Grid) []f32 {
        const dst = self.data.itemsMut();
        self.values = dst;
        return dst;
    }
};

const cross = [_][2]i64{ .{ 0, 0 }, .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } };

pub const Upkeep = struct {
    litter: Grid,
    litter_version: i64 = 0,
    cuts: Grid,
    blocks: i64 = 0,
    block_size: i64 = 0,
    grow_days: f64 = 0,
    untidy_from: f64 = 0,
    untidy_full: f64 = 0,

    pub fn init() Upkeep {
        return .{ .litter = .{ .data = Floats.init() }, .cuts = .{ .data = Floats.init() } };
    }

    pub fn deinit(self: *Upkeep) void {
        self.litter.data.deinit();
        self.cuts.data.deinit();
    }

    pub fn resetLitter(self: *Upkeep, count: usize) void {
        self.litter.data.resize(count);
        @memset(self.litter.write(), 0);
        self.litter_version = 0;
    }

    pub fn setLitter(self: *Upkeep, values: *const Floats) bool {
        if (values.len() != self.litter.values.len) return false;
        self.litter.replace(values);
        self.litter_version += 1;
        return true;
    }

    pub fn addLitter(self: *Upkeep, i: usize, amount: f64) void {
        const values = self.litter.write();
        values[i] = @floatCast(@min(3.0, @as(f64, values[i]) + amount));
        self.litter_version += 1;
    }

    pub fn clearLitter(self: *Upkeep, i: usize) void {
        self.litter.write()[i] = 0;
        self.litter_version += 1;
    }

    pub fn litterNear(self: *const Upkeep, m: *const map.Map, x: i64, z: i64) f64 {
        if (!m.inBounds(x, z)) return 0;
        var total: f64 = self.litter.values[m.index(x, z)];
        for (cross[1..]) |d| {
            const a = x + d[0];
            const b = z + d[1];
            if (m.inBounds(a, b)) total += @as(f64, self.litter.values[m.index(a, b)]) * 0.5;
        }
        return total / 3.0;
    }

    pub fn sweep(self: *Upkeep, m: *const map.Map, x: i64, z: i64, amount: f64) f64 {
        // A sweep just outside the map can still reach its neighbor.
        if (x < -1 or x > m.n or z < -1 or z > m.n) return 0;
        const values = self.litter.write();
        var got: f64 = 0;
        for (cross, 0..) |d, j| {
            const a = x + d[0];
            const b = z + d[1];
            if (!m.inBounds(a, b)) continue;
            const i = m.index(a, b);
            const here: f64 = values[i];
            const take = @min(here, if (j == 0) amount else amount * 0.5);
            values[i] = @floatCast(here - take);
            got += take;
        }
        if (got > 0) self.litter_version += 1;
        return got;
    }

    pub fn litterStats(self: *const Upkeep, flags: []const u8) gd.Vector2 {
        var total: f64 = 0;
        var tiles: usize = 0;
        var dirty: usize = 0;
        for (flags, self.litter.values) |bits, value| {
            if (bits & map.PATH == 0) continue;
            tiles += 1;
            total += value;
            if (@as(f64, value) > 0.6) dirty += 1;
        }
        const count: f64 = @floatFromInt(@max(1, tiles));
        return .{ .x = @floatCast(total / count), .y = @floatCast(@as(f64, @floatFromInt(dirty)) / count) };
    }

    pub fn setCuts(self: *Upkeep, cuts: *const Floats, blocks: i64, size: i64, days: f64, from: f64, full: f64) bool {
        if (blocks <= 0 or @as(i128, blocks) * blocks != cuts.len() or size <= 0 or days <= 0 or full <= from) return false;
        self.cuts.replace(cuts);
        self.blocks = blocks;
        self.block_size = size;
        self.grow_days = days;
        self.untidy_from = from;
        self.untidy_full = full;
        return true;
    }

    pub fn cut(self: *Upkeep, block: i64, clock: f64) void {
        if (block >= 0 and block < self.cuts.values.len) self.cuts.write()[@intCast(block)] = @floatCast(clock);
    }

    pub fn length(self: *const Upkeep, block: i64, clock: f64) f64 {
        if (block < 0 or block >= self.cuts.values.len) return 0;
        return @min(1, @max(0, (clock - self.cuts.values[@intCast(block)]) / self.grow_days));
    }

    pub fn untidyAt(self: *const Upkeep, x: i64, z: i64, clock: f64) f64 {
        if (self.blocks == 0) return 0;
        const bx = @min(self.blocks - 1, @divTrunc(@max(0, x), self.block_size));
        const bz = @min(self.blocks - 1, @divTrunc(@max(0, z), self.block_size));
        const grass = self.length(bz * self.blocks + bx, clock);
        return @min(1, @max(0, (grass - self.untidy_from) / (self.untidy_full - self.untidy_from)));
    }
};
