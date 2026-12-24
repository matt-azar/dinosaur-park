//! Livestock in the same animal kernel as the dinosaurs. Stock owns the
//! script-side fields. The kernel owns the physical rows, paths and grass.
const std = @import("std");
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const Crop = @import("cropping.zig").Crop;
const Illness = @import("contagion.zig").Illness;
const Body = @import("stock_body.zig").Body;
const allocator = park.storage.host.allocator;
const max_slots = 8192;
const max_feeders = 32768;
const max_points = 4 * 1024 * 1024;

pub const Extra = extern struct {
    meat_kg: f64 = 0,
    dead_s: f64 = 0,
};

pub const Social = struct {
    manual: @import("../dinosaurs/ecology.zig").Manual = .{},
    breed_days: f64 = 0,
    born: bool = false,
    dead: bool = false,
    wins: u32 = 0,
    rest: f64 = 0,
    tussle_cool: f64 = 0,
    /// Time until another wallow for pigs or a curious visit for goats.
    pastime_cool: f64 = 0,
    lonely: bool = false,
    vulture: f64 = 0,
    carrier: i32 = -1,
    /// Pigs defend against a dinosaur row. Goats challenge another
    /// stock row. This keeps the saved pig defender slot in place.
    opponent: i32 = -1,
    /// Permanent building ID of the feeder that released this animal.
    /// Wild founders and offspring have no feeder of origin.
    source_lot: u32 = 0,
    pub fn check(self: Social) !void {
        if (self.vulture < 0 or self.vulture > 1e12 or !self.manual.valid() or switch (self.manual.action) {
            .lunge, .grip, .fish, .ride => true,
            else => false,
        } or !(self.breed_days >= 0 and self.breed_days <= @import("stock_birth.zig").litter_days + 0.001 and self.rest >= 0 and self.rest < 1e6 and
            self.tussle_cool >= 0 and self.tussle_cool < 1e6 and self.pastime_cool >= 0 and self.pastime_cool < 1e6 and
            self.carrier >= -1 and self.carrier < max_slots and self.opponent >= -1 and self.opponent < max_slots)) return error.InvalidStockField;
    }
};
pub const Kind = extern struct {
    meat_kg: f64 = 1,
    hp: f64 = 1,
    life_min: f64 = 1,
    life_max: f64 = 1,

    fn check(kind: Kind, native: an.StockKind) !void {
        for ([_]f64{ kind.meat_kg, kind.hp, kind.life_min, kind.life_max, native.walk, native.run, native.mature, native.eat }) |v|
            if (!(v >= 1e-6 and v <= 1e6)) return error.InvalidStockKind;
        if (kind.life_min > kind.life_max or native.walk > 128 or native.run > 128 or
            !(native.alarm >= 0 and native.alarm <= 8192) or !(native.tusks == 0 or native.tusks == 1))
            return error.InvalidStockKind;
    }
};

pub const Feeder = struct {
    lot: u32 = 0, // derived from the building table
    cell: i32 = -1, // no release cell when walled in
    low: u32 = 0,
    high: u32 = 0,
    on: bool = true,
    paused: bool = false,
    left_s: f64 = 0,
    /// Animals released since the treasury last paid for them, always
    /// within the same tick, so never saved.
    released: u32 = 0,

    fn check(f: Feeder) !void {
        const n = park.world.get().map.n;
        if (f.cell < -1 or f.cell >= n * n or f.low > f.high or f.high > 1e6 or
            (f.cell == -1 and f.high != 0) or !(f.left_s >= 0 and f.left_s <= 1e6))
            return error.InvalidStockFeeder;
    }
};

const Gate = extern struct {
    cell: i32,
    low: u32,
    high: u32,
    flags: u32,
    left_s: f64,
};

/// Follows the header since LIV2: how far the grass has grown. Before, grass
/// was counted by the clock in the header.
const with_rain = "LIV2";
const Header = extern struct {
    magic: [4]u8 = with_rain.*,
    width: u32 = an.STOCK_W,
    slots: u32,
    rows: u32,
    kind_width: u32 = an.KIND_N,
    feeders: u32,
    patches: u32,
    counter: u32,
    steps: u64,
    acc: f64,
    clock: f64,

    fn check(h: Header, grass: *const an.Pasture) !void {
        if ((!std.mem.eql(u8, &h.magic, with_rain) and !std.mem.eql(u8, &h.magic, "LIV1")) or h.width != an.STOCK_W or h.kind_width != an.KIND_N or
            h.slots > max_slots or h.rows > h.slots or h.feeders > max_feeders or h.patches > grass.left.len or
            h.counter > std.math.maxInt(i32) or h.steps > 1 << 53 or
            !(h.acc >= 0 and h.acc <= 1) or !(h.clock >= 0 and h.clock <= 1 << 53))
            return error.InvalidStockHeader;
    }

    fn minimumBytes(h: Header) usize {
        return 2 * (@sizeOf(an.StockKind) + @sizeOf(Kind)) + h.feeders * @sizeOf(Gate) +
            h.patches * @sizeOf(Patch) + h.rows * (@sizeOf(Record) + @sizeOf(an.Stock));
    }
};

const Patch = extern struct {
    id: u32,
    left: f32,
    then: f64,

    fn check(p: Patch, grass: *const an.Pasture) !void {
        if (p.id >= grass.left.len or !(p.left >= 0 and p.left <= 1) or !(p.then >= 0 and p.then <= grass.rain))
            return error.InvalidPasture;
    }
};

const Record = extern struct {
    id: u32,
    points: u32,
    extra: Extra,
};

comptime {
    // Validation scans the entire saved row as a flat f64 array.
    const names = @typeInfo(an.Stock).@"struct".field_names;
    for (names, 0..) |name, i| {
        if (@FieldType(an.Stock, name) != f64 or @offsetOf(an.Stock, name) != i * @sizeOf(f64))
            @compileError("invalid livestock field: " ++ name);
    }
    std.debug.assert(names.len == an.STOCK_W and @sizeOf(an.Stock) == names.len * @sizeOf(f64));
    std.debug.assert(@sizeOf(Header) == 56 and @sizeOf(Gate) == 24 and @sizeOf(Patch) == 16);
    std.debug.assert(@sizeOf(Kind) == 32 and @sizeOf(Record) == 24);
    std.debug.assert(@sizeOf(an.P2) == 8 and @offsetOf(an.P2, "x") == 0 and @offsetOf(an.P2, "z") == 4);
}

fn integer(v: f64, low: f64, high: f64) bool {
    return v >= low and v <= high and v == @trunc(v);
}

fn checkRow(a: *const an.Stock, extra: Extra) !void {
    const fields: *const [an.STOCK_W]f64 = @ptrCast(a);
    for (fields) |v| if (!(@abs(v) <= 1 << 53)) return error.InvalidStockField;
    if (!integer(a.kind, sp.GOAT, sp.PIG) or !integer(a.flags, 0, 65535) or a.has(an.SF.SF_GONE) or
        !integer(a.state, 0, an.ST.ST_TRAFFIC) or !integer(a.number, 0, std.math.maxInt(i32)) or
        !integer(a.region, -2, std.math.maxInt(i32)) or !integer(a.mother, -1, max_slots - 1) or
        a.age < 0 or a.life <= 0 or @abs(a.side) != 1 or a.speed < 0 or a.speed > 128 or
        !(extra.meat_kg >= 0 and extra.meat_kg <= 1e6) or !(extra.dead_s >= 0 and extra.dead_s <= 1 << 53))
        return error.InvalidStockField;
    for ([_]f64{ a.growth, a.health, a.hunger, a.thirst, a.mud, a.head, a.lie }) |v|
        if (v < 0 or v > 1) return error.InvalidStockField;
    for ([_]f64{ a.x, a.z, a.goal_x, a.goal_z, a.anchor_x, a.anchor_z, a.threat_x, a.threat_z }) |v|
        if (@abs(v) > 8192) return error.InvalidStockField;
}

fn checkRoute(rt: *const an.Route) !void {
    if (rt.at > rt.pts.len or rt.pts.len > rt.pts.items.len) return error.InvalidStockRoute;
    const map = &park.world.get().map;
    const extent = @as(f64, @floatFromInt(map.n)) * map.cellSize();
    for (rt.pts.slice()[rt.at..]) |pt|
        if (!(pt.x >= 0 and pt.x < extent and pt.z >= 0 and pt.z < extent)) return error.InvalidStockRoute;
}

pub const Stock = struct {
    kernel: *an.Animals,
    slots: usize = 0,
    extra: []Extra = &.{},
    social: []Social = &.{},
    /// The spot each last grazed. `DinoBatch` saves them.
    crops: []Crop = &.{},
    illness: []Illness = &.{},
    /// Wounds and condition, saved by `DinoBatch` too.
    bodies: []Body = &.{},
    bands: @import("stock_bands.zig").Bands = .{},
    next_band: u32 = 1,
    feeders: []Feeder = &.{},
    kinds: [sp.KINDS]Kind = @splat(.{}),
    counter: u32 = 0,
    acc: f64 = 0,

    pub fn deinit(self: *Stock) void {
        allocator.free(self.extra);
        allocator.free(self.social);
        allocator.free(self.crops);
        allocator.free(self.illness);
        allocator.free(self.bodies);
        self.bands.deinit(allocator);
        allocator.free(self.feeders);
        self.kernel.kinds = @splat(.{});
        self.kernel.pasture.clock = 0;
        self.kernel.pasture.rain = 0;
        self.kernel.recs.clear();
        self.kernel.plans.clear();
        self.* = undefined;
    }

    pub fn setFeeders(self: *Stock, feeders: []const Feeder) !void {
        if (feeders.len > max_feeders) return error.InvalidStockHeader;
        for (feeders) |f| try f.check();
        const copy = try allocator.dupe(Feeder, feeders);
        allocator.free(self.feeders);
        self.feeders = copy;
    }

    fn reserve(self: *Stock, count: usize) !void {
        const old = self.extra.len;
        if (count <= old) return;
        if (count > max_slots) return error.StockLimit;
        const capacity = std.math.ceilPowerOfTwoAssert(usize, @max(count, 16));
        self.social = try allocator.realloc(self.social, capacity);
        @memset(self.social[old..], .{});
        self.crops = try allocator.realloc(self.crops, capacity);
        @memset(self.crops[old..], .{});
        self.illness = try allocator.realloc(self.illness, capacity);
        @memset(self.illness[old..], .{});
        self.bodies = try allocator.realloc(self.bodies, capacity);
        @memset(self.bodies[old..], .{});
        self.extra = try allocator.realloc(self.extra, capacity);
        @memset(self.extra[old..], .{});
    }

    pub fn add(self: *Stock, row: an.Stock, extra: Extra) !usize {
        const k = self.kernel;
        try checkRow(&row, extra);
        if (row.mother >= 0 and k.stockAt(@intFromFloat(row.mother)) == null) return error.InvalidStockMother;
        try self.reserve(k.stock.used + 1);
        const slot = k.stockAdd(0);
        if (slot < 0) return error.OutOfMemory;
        const id: usize = @intCast(slot);
        self.slots = @max(self.slots, id + 1);
        k.stockRow(id).* = row;
        self.extra[id] = extra;
        self.social[id] = .{};
        self.crops[id] = .{};
        self.illness[id] = .{};
        self.bodies[id] = .{};
        return id;
    }

    /// Between ticks only. The index is rebuilt by DinoBatch.begin before
    /// any neighbor query. Old row references must not follow the next goat.
    pub fn remove(self: *Stock, id: usize) !void {
        const k = self.kernel;
        if (id >= self.slots or k.s_live[id] == 0) return error.InvalidStockId;
        k.stock.remove(id);
        self.extra[id] = .{};
        self.social[id] = .{};
        self.crops[id] = .{};
        self.illness[id] = .{};
        self.bodies[id] = .{};
        k.routes.items[id].pts.deinit();
        k.routes.items[id] = .{};
        const target: f64 = @floatFromInt(id);
        for (k.s_live, 0..) |live, i| {
            if (live == 0) continue;
            const a = k.stockRow(i);
            if (a.mother == target) a.mother = -1;
            if (a.kind == sp.GOAT and self.social[i].opponent == id) self.social[i].opponent = -1;
        }
        for (k.d_live, 0..) |live, i| {
            if (live == 0) continue;
            const d = k.dinoRow(i);
            if (d.target != target) continue;
            d.target = -1;
            d.flags = @floatFromInt(@as(u32, @intFromFloat(d.flags)) & ~(sp.AFTER_STOCK | sp.STALKING));
        }
    }

    fn checkMothers(self: *const Stock) !void {
        const k = self.kernel;
        for (k.s_live, 0..) |live, id| {
            if (live == 0) continue;
            const mother: i64 = @intFromFloat(k.stockRow(id).mother);
            if (mother >= 0 and (mother == id or k.stockAt(mother) == null)) return error.InvalidStockMother;
        }
    }

    /// Called on an empty herd. DinoBatch owns cleanup on failure.
    pub fn readState(self: *Stock, in: *std.Io.Reader) !void {
        const k = self.kernel;
        const h = try in.takeStruct(Header, .little);
        const grass = k.grass();
        try h.check(grass);
        if (in.bufferedLen() < h.minimumBytes()) return error.InvalidStockLength;
        self.slots = h.slots;
        self.counter = h.counter;
        self.acc = h.acc;
        k.steps = h.steps;
        grass.clock = h.clock;
        grass.rain = if (std.mem.eql(u8, &h.magic, with_rain)) @bitCast(try in.takeInt(u64, .little)) else h.clock;
        if (!(grass.rain >= 0 and grass.rain <= 1 << 53)) return error.InvalidStockHeader;
        for ([_]usize{ sp.GOAT, sp.PIG }) |kind| {
            k.kinds[kind] = try in.takeStruct(an.StockKind, .little);
            self.kinds[kind] = try in.takeStruct(Kind, .little);
            try self.kinds[kind].check(k.kinds[kind]);
        }
        self.feeders = try allocator.alloc(Feeder, h.feeders);
        for (self.feeders) |*f| {
            const g = try in.takeStruct(Gate, .little);
            if (g.flags > 3) return error.InvalidStockFeeder;
            f.* = .{ .cell = g.cell, .low = g.low, .high = g.high, .on = g.flags & 1 != 0, .paused = g.flags & 2 != 0, .left_s = g.left_s };
            try f.check();
        }
        var next: usize = 0;
        for (0..h.patches) |_| {
            const p = try in.takeStruct(Patch, .little);
            try p.check(grass);
            if (p.id < next) return error.InvalidPasture;
            next = p.id + 1;
            grass.left[p.id] = p.left;
            grass.then[p.id] = p.then;
        }
        try self.reserve(h.slots);
        for (0..h.slots) |i| if (k.stockAdd(0) != i) return error.OutOfMemory;
        next = 0;
        var remaining: usize = max_points;
        for (0..h.rows) |_| {
            const rec = try in.takeStruct(Record, .little);
            if (rec.id < next or rec.id >= h.slots) return error.InvalidStockId;
            for (next..rec.id) |i| k.stock.remove(i);
            next = rec.id + 1;
            self.extra[rec.id] = rec.extra;
            const row = k.stockRow(rec.id);
            row.* = try in.takeStruct(an.Stock, .little);
            try checkRow(row, rec.extra);
            if (rec.points > remaining or rec.points * 8 > in.bufferedLen()) return error.InvalidStockRoute;
            remaining -= rec.points;
            const coords = try in.readSliceEndianAlloc(allocator, f32, rec.points * 2, .little);
            const rt = &k.routes.items[rec.id];
            rt.pts = .{ .items = @ptrCast(coords), .len = rec.points };
            try checkRoute(rt);
        }
        for (next..h.slots) |i| k.stock.remove(i);
        try self.checkMothers();
    }

    pub fn writeState(self: *const Stock, out: *std.Io.Writer) !void {
        const k = self.kernel;
        const grass = k.grass();
        var patches: u32 = 0;
        for (grass.left, grass.then) |left, then| {
            if (left != 1 or then != 0) patches += 1;
        }
        const h: Header = .{
            .slots = @intCast(self.slots),
            .rows = @intCast(k.stock.used),
            .feeders = @intCast(self.feeders.len),
            .patches = patches,
            .counter = self.counter,
            .steps = k.steps,
            .acc = self.acc,
            .clock = grass.clock,
        };
        try h.check(grass);
        try out.writeStruct(h, .little);
        try out.writeInt(u64, @bitCast(grass.rain), .little);
        for ([_]usize{ sp.GOAT, sp.PIG }) |kind| {
            try self.kinds[kind].check(k.kinds[kind]);
            try out.writeStruct(k.kinds[kind], .little);
            try out.writeStruct(self.kinds[kind], .little);
        }
        for (self.feeders) |f| {
            try f.check();
            const flags = @as(u32, @intFromBool(f.on)) | @as(u32, @intFromBool(f.paused)) << 1;
            try out.writeStruct(Gate{ .cell = f.cell, .low = f.low, .high = f.high, .flags = flags, .left_s = f.left_s }, .little);
        }
        // Retain the stored quantity and timestamp, even on fully regrown
        // patches. Rounding a recalculated share on save would change bites.
        for (grass.left, grass.then, 0..) |left, then, id| {
            if (left == 1 and then == 0) continue;
            const patch: Patch = .{ .id = @intCast(id), .left = left, .then = then };
            try patch.check(grass);
            try out.writeStruct(patch, .little);
        }
        var remaining: usize = max_points;
        for (k.s_live, 0..) |live, id| {
            if (live == 0) continue;
            const rt = &k.routes.items[id];
            const row = k.stockRow(id);
            try checkRow(row, self.extra[id]);
            try checkRoute(rt);
            if (rt.left() > remaining) return error.InvalidStockRoute;
            remaining -= rt.left();
            try out.writeStruct(Record{ .id = @intCast(id), .points = @intCast(rt.left()), .extra = self.extra[id] }, .little);
            try out.writeStruct(row.*, .little);
            try out.writeSliceEndian(u32, @ptrCast(rt.pts.slice()[rt.at..]), .little);
        }
        try self.checkMothers();
    }
};

test {
    _ = @import("stock_test.zig");
    _ = @import("cropping.zig");
    _ = @import("cropping_test.zig");
    _ = @import("contagion.zig");
    _ = @import("stock_rest_test.zig");
}
