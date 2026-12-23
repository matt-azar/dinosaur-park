//! Lakes and ponds in a reserve fall in the dry and fill again with rain
//! (Matt, 2026-12-22, reserves only). The sea never moves. The weather puts
//! every lake the same height below its full shore, `Map.lake_drop`, so a
//! shallow pond dries up while a deep lake only draws back. A full lake is
//! the generated one: water never spreads past that shore.
//!
//! That part follows from the seed and the clock alone (`State`), as the
//! weather does, and is not saved. What animals do to a lake is its own: they
//! drink it down and foul it (`park.map.Lake`, Matt, 2026-12-23: "Large
//! populations shouldn't be able to sustain themselves on tiny ponds"). Rain
//! and time undo both. These figures are saved (`write`), and the saved map
//! holds the wet cells of its tick.
const std = @import("std");
const park = @import("park");
const weather = @import("weather.zig");
const Grid = @import("world_grid.zig").Grid;
const Draft = @import("edit.zig").Draft;
const Simulation = @import("../game/simulation/simulation.zig").Simulation;
const HZ = @import("../integration/clock.zig").HZ;
const Lake = park.map.Lake;
const Map = park.map.Map;
const maps = park.storage.host.allocator;

/// Ticks between looks at the weather.
const stride = 15 * HZ;
/// The surface moves in steps of this, one a stride at most, meters. Every
/// step edits the map.
pub const step_m = Lake.step;
/// A day's fall when the season neither feeds nor parches, meters.
const loss_m = 0.10;
/// What the height of a season adds to a day or takes from it, meters.
const swing_m = 0.09;
/// The share of the missing water that seeps back from the ground in a day.
const seep = 0.04;
/// Rise for a second of the heaviest rain, meters. An ordinary storm brings
/// half a meter.
const rain_m = 0.012;
/// The lowest a lake falls, meters. A deep lake keeps half its water.
pub const lowest_m = 1.5;
/// Strides between looks at whether drinking has moved a lake a step or
/// fouled it visibly. A step of the weather takes those along too.
const look = 4;
/// Days in which half of the dung and mud settles, and how fast rain that
/// runs in flushes it out: about half in an ordinary storm.
const settle_days = 1.5;
const flush_m = 1.4;
/// Water left at the lowest level, in cubic meters, that makes a lake half as
/// good as any (`Lake.lasting`). A few large herds foul it a little.
const ample_m3 = 500.0;
/// A cell this near a lake, in cells, belongs to it: its bank.
const bank = 2;

pub const State = struct {
    /// Strides taken since the reserve began.
    strides: u64 = 0,
    /// How far below full the weather puts the lakes, meters.
    due: f64 = 0,
    /// The same as the map shows it, in whole steps.
    steps: u32 = 0,

    pub fn drop(self: State) f64 {
        return @as(f64, @floatFromInt(self.steps)) * step_m;
    }

    /// Returns the rain that came once the lakes were full, in meters.
    fn advance(self: *State, s: *const Simulation, day_ticks: f64) Inflow {
        self.strides += 1;
        const now = weather.reserveAt(s, self.strides * stride);
        const season = (@as(f64, now.rate) - 1) / @import("content").rules.swing;
        self.due += (loss_m - swing_m * season - seep * self.due) * stride / day_ticks - rain_m * now.rain * stride / HZ;
        const over = @max(0, -self.due);
        self.due = std.math.clamp(self.due, 0, lowest_m);
        const shown = self.drop();
        if (self.due >= shown + step_m) self.steps += 1 else if (self.due <= shown - step_m) self.steps -= 1;
        return .{ .over = over, .rain = rain_m * now.rain * stride / HZ, .days = stride / day_ticks };
    }

    /// Take every stride up to `tick`. A loaded reserve takes them all.
    fn catchUp(self: *State, s: *const Simulation, tick: u64) void {
        const day: f64 = @floatFromInt(@import("../game/survival/reserve.zig").dayTicks(s));
        while ((self.strides + 1) * stride <= tick) _ = self.advance(s, day);
    }
};

/// What a stride brings to a lake that has been drunk down or fouled.
const Inflow = struct { over: f64, rain: f64, days: f64 };

/// Give a loaded map the level its wet cells were saved at. A reserve from
/// before the lakes moved has them full, and the first tick lowers them.
pub fn restore(s: *Simulation) !void {
    if (!s.hasLakes() or s.catalog == null) {
        if (s.input.lakes.len != 0) return error.InvalidLakes;
        return;
    }
    s.lakes.catchUp(s, s.time.tick);
    const m = &park.world.get().map;
    m.settle();
    forget(m);
    try number(m, m, m.sea, m.water_level, m.field.heights, false);
    errdefer forget(m);
    if (s.input.lakes.len != 0) try read(m, s.input.lakes);
    m.lake_drop = s.lakes.drop();
    if (!matches(m)) {
        // Saved under other weather figures: full, and the first tick
        // brings each to its level.
        m.lake_drop = 0;
        for (m.lakes) |*l| l.steps = 0;
    }
    survey(m);
    paint(m);
}

pub fn advance(s: *Simulation) !void {
    if (!s.hasLakes()) return;
    const m = &park.world.get().map;
    const day: f64 = @floatFromInt(@import("../game/survival/reserve.zig").dayTicks(s));
    var looks = false;
    while ((s.lakes.strides + 1) * stride <= s.time.tick) {
        const in = s.lakes.advance(s, day);
        for (m.lakes) |*l| renew(l, in);
        looks = looks or s.lakes.strides % look == 0;
    }
    const drop = s.lakes.drop();
    if (m.lake_drop == drop and !looks) return;
    defer paint(m);
    var moved = false;
    // A dry one waits for the weather: a step of it alone would edit the map
    // for nothing.
    for (m.lakes) |*l| moved = moved or (l.area > 0 and due(l) != l.steps);
    if (m.lake_drop == drop and !moved) return;
    var draft = try Draft.init(s);
    defer draft.deinit();
    draft.drop = drop;
    draft.drunk = true;
    draft.natural = true;
    try @import("../game/wildlife/woodland.zig").ride(s, &draft);
    draft.level(s) catch |err| switch (err) {
        // Steep banks all round: the surface moves, no cell does.
        error.NoChange => {
            for (m.lakes) |*l| l.steps = due(l);
            m.lake_drop = drop;
            survey(m);
        },
        else => return err,
    };
}

/// Water seeps and rains back into a lake, and its mud settles.
fn renew(l: *Lake, in: Inflow) void {
    // What is left is too little to see, and a lake at rest saves nothing.
    l.taken = @max(0, l.taken * (1 - seep * in.days) - in.over);
    if (l.taken < 1e-4) l.taken = 0;
    l.fouling *= @exp(-std.math.ln2 * in.days / settle_days - flush_m * in.rain);
    if (l.fouling < 1) l.fouling = 0;
}

/// The steps a lake should stand below the others.
fn due(l: *const Lake) u8 {
    if (l.taken >= l.extra() + step_m) return @intFromFloat(@floor(l.taken / step_m));
    if (l.taken <= l.extra() - step_m) return @intFromFloat(@ceil(l.taken / step_m));
    return l.steps;
}

var stamps: std.atomic.Value(u32) = .init(0);

/// A number no other map or change has had, also not one of a park loaded
/// before. It only tells the drawing what to look at again.
fn stamp() u32 {
    return stamps.fetchAdd(1, .monotonic) +% 1;
}

fn paint(m: *Map) void {
    for (m.lakes) |*l| {
        const now = l.foul() * 8;
        if (@abs(now - @as(f64, @floatFromInt(l.murk))) < 0.75) continue;
        l.murk = @intFromFloat(@round(now));
        m.lake_look = stamp();
    }
}

/// Whether the lakes' wet cells are those of the map's levels.
fn matches(m: *const Map) bool {
    for (m.flags, m.sea, 0..) |flags, sea, i| {
        if (sea != 0 or flags & park.map.BUILT != 0) continue;
        const h = m.cellHeight(@intCast(i % @as(usize, @intCast(m.n))), @intCast(i / @as(usize, @intCast(m.n))));
        if (h < m.water_level and (h < m.water_level - below(m, i)) != (flags & park.map.WATER != 0)) return false;
    }
    return true;
}

/// How far the surface at a lake's cell stands below full, meters.
fn below(m: *const Map, i: usize) f64 {
    return m.lake_drop + if (m.lake.len != 0 and m.lake[i] != 0) m.lakes[m.lake[i] - 1].extra() else 0;
}

fn cellHeight(heights: []const f32, n: usize, i: usize) f64 {
    const at = i / n * (n + 1) + i % n;
    return 0.25 * (@as(f64, heights[at]) + heights[at + 1] + heights[at + n + 1] + heights[at + n + 2]);
}

fn forget(m: *Map) void {
    maps.free(m.lake);
    maps.free(m.lakes);
    m.lake = &.{};
    m.lakes = &.{};
    m.lake_drunk = false;
}

/// Number the lakes of `next`: low ground that is not sea, joined side by
/// side, and the banks about it. What was drunk from and dropped into the
/// lakes of `old` goes to those that now cover the same ground.
fn number(next: anytype, old: *const Map, sea: []const u8, level: f64, heights: []const f32, carry: bool) !void {
    const nn = sea.len;
    const n = std.math.sqrt(nn);
    const ids = try maps.alloc(u16, nn);
    errdefer maps.free(ids);
    @memset(ids, 0);
    var list: std.ArrayList(Lake) = .empty;
    defer list.deinit(maps);
    var queue: std.ArrayList(u32) = .empty;
    defer queue.deinit(maps);
    for (0..nn) |start| {
        if (ids[start] != 0 or sea[start] != 0 or cellHeight(heights, n, start) >= level) continue;
        // Past this many, the rest share the weather's level.
        if (list.items.len == std.math.maxInt(u16)) break;
        const id: u16 = @intCast(list.items.len + 1);
        try list.append(maps, .{ .first = @intCast(start) });
        const l = &list.items[id - 1];
        ids[start] = id;
        const from = queue.items.len;
        try queue.append(maps, @intCast(start));
        var at = from;
        var had: u32 = 0;
        // The one lake that lay here before, unless two have joined.
        var only: ?*const Lake = null;
        var joined = false;
        while (at < queue.items.len) : (at += 1) {
            const i: usize = queue.items[at];
            if (carry and old.lake.len != 0 and old.lake[i] != 0 and cellHeight(old.field.heights, n, i) < level) {
                const was = &old.lakes[old.lake[i] - 1];
                joined = joined or (only != null and only.? != was);
                only = was;
                had += 1;
                l.taken += was.taken;
                // Each cell brings its share of the mud.
                l.fouling += was.fouling / @as(f64, @floatFromInt(@max(1, was.cells)));
            }
            const x = i % n;
            const near = [4]?usize{ if (x > 0) i - 1 else null, if (x + 1 < n) i + 1 else null, if (i >= n) i - n else null, if (i + n < nn) i + n else null };
            for (near) |maybe| {
                const j = maybe orelse continue;
                if (ids[j] != 0 or sea[j] != 0 or cellHeight(heights, n, j) >= level) continue;
                ids[j] = id;
                try queue.append(maps, @intCast(j));
            }
        }
        l.cells = @intCast(queue.items.len - from);
        if (joined) {
            l.taken /= @floatFromInt(had);
            l.steps = @intFromFloat(@floor(l.taken / step_m));
        } else if (only) |was| {
            l.taken = was.taken;
            l.steps = was.steps;
            if (had == was.cells) l.fouling = was.fouling;
        }
    }
    // Banks, one ring of cells at a time.
    var from: usize = 0;
    for (0..bank) |_| {
        const end = queue.items.len;
        for (from..end) |at| {
            const i: usize = queue.items[at];
            const x = i % n;
            const z = i / n;
            for (z -| 1..@min(n, z + 2)) |bz| for (x -| 1..@min(n, x + 2)) |bx| {
                const j = bz * n + bx;
                if (ids[j] != 0 or sea[j] != 0) continue;
                ids[j] = ids[i];
                try queue.append(maps, @intCast(j));
            };
        }
        from = end;
    }
    next.lakes = try list.toOwnedSlice(maps);
    next.lake = ids;
    next.lake_map = stamp();
}

/// Measure the water in each lake as the map now stands.
fn survey(m: *Map) void {
    m.lake_look = stamp();
    m.lake_drunk = false;
    const cell = m.cellSize() * m.cellSize();
    for (m.lakes) |*l| {
        l.area = 0;
        l.volume = 0;
        l.lasting = 0;
        m.lake_drunk = m.lake_drunk or l.steps != 0;
    }
    if (m.lakes.len == 0) return;
    const n: usize = @intCast(m.n);
    for (m.lake, 0..) |id, i| {
        if (id == 0) continue;
        const h = m.cellHeight(@intCast(i % n), @intCast(i / n));
        if (h >= m.water_level) continue;
        const l = &m.lakes[id - 1];
        l.lasting += @max(0, m.water_level - lowest_m - h) * cell;
        if (m.flags[i] & park.map.WATER == 0) continue;
        l.area += cell;
        l.volume += @max(0, m.water_level - below(m, i) - h) * cell;
    }
    for (m.lakes) |*l| l.lasting /= l.lasting + ample_m3;
}

/// The state of the lakes that still hold water, for the reports.
pub const Tally = struct {
    lakes: usize = 0,
    /// Those so foul that animals can fall ill of them.
    foul: usize = 0,
    foulest: f64 = 0,
    /// Meters that drinking has lowered the lowest.
    drunk: f64 = 0,
};

pub fn tally(m: *const Map) Tally {
    var all: Tally = .{};
    for (m.lakes) |*l| {
        if (l.area == 0) continue;
        all.lakes += 1;
        all.foul += @intFromBool(l.foul() >= @import("../game/dinosaurs/drinking.zig").bad);
        all.foulest = @max(all.foulest, l.foul());
        all.drunk = @max(all.drunk, l.taken);
    }
    return all;
}

/// How well the lake at a shore cell would keep several large herds through
/// the worst drought: 0 for a pond that dries up, up to nearly 1.
pub fn lasting(m: *const Map, cell: i32) f64 {
    if (cell < 0) return 0;
    const l = m.lakeAt(@rem(cell, m.n), @divTrunc(cell, m.n)) orelse return 0;
    return l.lasting;
}

/// The lakes of an edited map until it has its cells.
pub const Plan = struct {
    lake: []u16 = &.{},
    lakes: []Lake = &.{},
    lake_map: u32 = 0,

    pub fn deinit(self: *Plan, old: *const Map) void {
        if (self.lake.ptr != old.lake.ptr) maps.free(self.lake);
        maps.free(self.lakes);
        self.* = .{};
    }
};

/// Before an edit is baked: number its lakes and wet the cells under their
/// levels. `draft` is the edit (world/edit.zig).
pub fn prepare(draft: *Draft, old: *const Map, same_ground: bool, plan: *Plan) !void {
    const g = &draft.grid;
    const a = g.arena.allocator();
    const sea = if (same_ground) old.sea else try ocean(g, a);
    if (same_ground) {
        plan.lake = old.lake;
        plan.lakes = try maps.dupe(Lake, old.lakes);
        plan.lake_map = old.lake_map;
    } else {
        plan.lake_map = old.lake_map;
        try number(plan, old, sea, g.h.level, g.heights, true);
    }
    if (draft.drunk) for (plan.lakes) |*l| {
        l.steps = due(l);
    };
    var lowered = draft.drop != 0 or old.lowered();
    for (plan.lakes) |l| lowered = lowered or l.steps != 0;
    if (!lowered) return;
    for (g.water, sea, g.built, 0..) |*wet, salt, built, i| {
        // A building on the bed keeps its floor dry.
        if (built != 0) continue;
        const h = g.height(i);
        const id = if (plan.lake.len == 0) 0 else plan.lake[i];
        const low = draft.drop + if (id == 0) 0 else plan.lakes[id - 1].extra();
        // The sea floods a lake's bed that a channel joins to it.
        if (salt != 0) wet.* = 1 else if (h < g.h.level) wet.* = @intFromBool(h < g.h.level - low);
    }
}

/// The low ground joined to the map's edge, as `Map.markSea` finds it.
fn ocean(g: *Grid, a: std.mem.Allocator) ![]const u8 {
    const low = try a.alloc(u8, g.water.len);
    for (low, g.built, 0..) |*on, built, i| on.* = @intFromBool(built == 0 and g.height(i) < g.h.level);
    try @import("generation/climate.zig").seaOnly(a, low, g.h.n);
    return low;
}

/// The edited map has its cells: hand it its lakes.
pub fn finish(plan: *Plan, next: *Map) void {
    next.lake = plan.lake;
    next.lakes = plan.lakes;
    next.lake_map = plan.lake_map;
    plan.* = .{};
    survey(next);
}

/// Where a lake's own figures begin after the count. Lakes at rest are left
/// out, and with all of them at rest there is no section.
const Saved = struct { first: u32, taken: f64, steps: u8, fouling: f64 };

fn used(l: *const Lake) bool {
    return l.taken != 0 or l.steps != 0 or l.fouling != 0;
}

pub fn write(m: *const Map, out: *std.Io.Writer) !void {
    var count: u32 = 0;
    for (m.lakes) |*l| count += @intFromBool(used(l));
    if (count == 0) return;
    try out.writeInt(u32, count, .little);
    for (m.lakes) |*l| if (used(l)) {
        try out.writeInt(u32, l.first, .little);
        try out.writeInt(u64, @bitCast(l.taken), .little);
        try out.writeByte(l.steps);
        try out.writeInt(u64, @bitCast(l.fouling), .little);
    };
}

fn read(m: *Map, bytes: []const u8) !void {
    var in = std.Io.Reader.fixed(bytes);
    const count = try in.takeInt(u32, .little);
    if (count == 0 or bytes.len != 4 + @as(usize, count) * 21) return error.InvalidLakes;
    var at: usize = 0;
    for (0..count) |_| {
        const first = try in.takeInt(u32, .little);
        while (at < m.lakes.len and m.lakes[at].first < first) at += 1;
        if (at == m.lakes.len or m.lakes[at].first != first) return error.InvalidLakes;
        const l = &m.lakes[at];
        l.taken = @bitCast(try in.takeInt(u64, .little));
        l.steps = try in.takeByte();
        l.fouling = @bitCast(try in.takeInt(u64, .little));
        if (!(l.taken >= 0 and l.taken <= lowest_m and l.fouling >= 0 and l.fouling <= 1e12) or l.extra() > lowest_m + 1e-9) return error.InvalidLakes;
        m.lake_drunk = m.lake_drunk or l.steps != 0;
        at += 1;
    }
}

const t = std.testing;
const Capture = @import("../saves/format.zig").Capture;
const sim = @import("../game/simulation/simulation.zig");

const Pond = struct {
    data: @import("../integration/catalog.zig").Catalog,
    island: []u8,
    s: Simulation,

    fn open(self: *Pond, mode: anytype) !void {
        self.data = try .defaults(t.allocator);
        errdefer self.data.deinit();
        const island = try @import("island.zig").createMode(t.allocator, &self.data, 7, 128, mode);
        errdefer t.allocator.free(island.bytes);
        self.island = island.bytes;
        self.s = try .init(try Capture.parse(island.bytes), t.allocator);
    }
    fn close(self: *Pond) void {
        self.s.deinit();
        self.data.deinit();
        t.allocator.free(self.island);
        park.world.shutdown();
    }
    fn go(self: *Pond, tick: u64) !void {
        self.s.time.tick = tick;
        park.world.get().tick = tick;
        self.s.economy = @import("../game/economy/economy.zig").Economy.init(self.s.catalog.?.data(), tick);
        self.s.lakes = .{};
        try advance(&self.s);
    }
};

const Census = struct {
    sea: usize = 0,
    fresh: usize = 0,
    fn take(m: *park.map.Map) !Census {
        var c: Census = .{};
        for (0..m.flags.len) |i| {
            const x: i64 = @intCast(i % @as(usize, @intCast(m.n)));
            const z: i64 = @intCast(i / @as(usize, @intCast(m.n)));
            if (!m.isWater(x, z)) {
                if (m.isLakeBed(x, z)) {
                    try t.expect(m.cellHeight(x, z) >= m.levelAt(x, z));
                    // The sea would run in.
                    for ([_][2]i64{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } }) |d| try t.expect(!m.isSea(x + d[0], z + d[1]));
                }
                continue;
            }
            try t.expect(m.cellHeight(x, z) < m.levelAt(x, z));
            if (m.isSea(x, z)) {
                c.sea += 1;
                try t.expectEqual(m.water_level, m.levelAt(x, z));
            } else {
                c.fresh += 1;
                try t.expectEqual(m.water_level - m.lake_drop, m.levelAt(x, z));
            }
        }
        return c;
    }
};

test "a reserve's lakes shrink through the dry season and fill again, and the sea stays" {
    var pond: Pond = undefined;
    try pond.open(.reserve);
    defer pond.close();
    const m = &park.world.get().map;
    const full = try Census.take(m);
    try t.expect(full.fresh > 0 and m.lake_drop == 0);
    const day = @import("../game/survival/reserve.zig").dayTicks(&pond.s);
    try pond.go(23 * day);
    const low = try Census.take(m);
    try t.expect(m.lake_drop > 0.5 and m.lake_drop <= lowest_m);
    try t.expect(low.fresh < full.fresh);
    try t.expectEqual(full.sea, low.sea);

    // A goat on the dry bed steps ashore as the water comes back.
    const bed = for (0..m.flags.len) |i| {
        const x: i64 = @intCast(i % 128);
        const z: i64 = @intCast(i / 128);
        if (m.isLakeBed(x, z) and m.isWalkable(x, z) and m.isWalkable(x + 1, z) and !m.isLakeBed(x + 1, z)) break m.cellCenter(x, z);
    } else return error.NoDryBed;
    const herd = &pond.s.population.?.herd;
    var goat = park.animals.defaultStock();
    goat.life = 28;
    inline for (.{ "x", "y", "z" }) |axis| {
        @field(goat, axis) = @field(bed, axis);
        @field(goat, "p" ++ axis) = @field(bed, axis);
    }
    const id = try herd.stock.add(goat, .{});
    herd.kernel.buildIndex();
    try pond.go(0);
    try t.expectEqual(full, try Census.take(m));
    const at = m.cellOf(bed.x, bed.z);
    try t.expect(m.isWater(at.x, at.z));

    // As the surface falls a floating body goes with it. A flyer stays up.
    var fallen = m.*;
    fallen.lake_drop = 0.05;
    const surface = @import("edit_routes.zig").surface;
    try t.expectApproxEqAbs(m.water_level - 0.1, surface(m, &fallen, bed.x, m.water_level - 0.05, bed.z), 1e-9);
    try t.expectEqual(20, surface(m, &fallen, bed.x, 20, bed.z));

    const a = herd.kernel.stockRow(id);
    const now = m.cellOf(a.x, a.z);
    try t.expect(m.isWalkable(now.x, now.z));
}

test "a park's lakes never move" {
    var pond: Pond = undefined;
    try pond.open(.park);
    defer pond.close();
    try pond.go(23 * 10800);
    try t.expectEqual(0, park.world.get().map.lake_drop);
}

test "a dug pond fills to the lakes' level, and the shore survives a save" {
    var pond: Pond = undefined;
    try pond.open(.reserve);
    defer pond.close();
    const m = &park.world.get().map;
    const day = @import("../game/survival/reserve.zig").dayTicks(&pond.s);
    try pond.go(20 * day + 3 * stride - 1);
    const before = try Census.take(m);
    const x, const z = search: for (0..m.flags.len) |i| {
        const x: u16 = @intCast(i % 128);
        const z: u16 = @intCast(i / 128);
        const clear = scan: for (0..11) |dz| {
            for (0..11) |dx| if (!m.inBounds(x + @as(i64, @intCast(dx)), z + @as(i64, @intCast(dz))) or
                m.cellHeight(@intCast(x + dx), @intCast(z + dz)) < 0.5) break :scan false;
        } else true;
        if (clear) break :search .{ x, z };
    } else return error.NoOpenGround;
    try @import("edit.zig").apply(&pond.s, &.{.{ .tool = .level, .x = x + 2, .z = z + 2, .width = 6, .depth = 6, .amount = -1.6 }});
    const dug = try Census.take(m);
    try t.expect(dug.fresh > before.fresh);

    const bytes = try pond.s.checkpoint(t.allocator);
    defer t.allocator.free(bytes);
    for (0..3 * stride) |_| try pond.s.step();
    const expected = try pond.s.digest(t.allocator);
    const drop = m.lake_drop;
    park.world.reset();
    const capture = try Capture.parse(bytes);
    try sim.loadMap(capture, t.allocator);
    var again = try Simulation.init(capture, t.allocator);
    defer again.deinit();
    for (0..3 * stride) |_| try again.step();
    try t.expectEqual(drop, park.world.get().map.lake_drop);
    try t.expectEqual(expected, try again.digest(t.allocator));
}

test "a channel to the sea floods a low lake's whole bed" {
    var pond: Pond = undefined;
    try pond.open(.reserve);
    defer pond.close();
    const m = &park.world.get().map;
    const day = @import("../game/survival/reserve.zig").dayTicks(&pond.s);
    try pond.go(23 * day);
    const low = try Census.take(m);
    const edit = @import("edit.zig");
    for (0..m.flags.len) |i| {
        const x: u16 = @intCast(i % 128);
        const z: u16 = @intCast(i / 128);
        if (!m.isFresh(x, z)) continue;
        edit.apply(&pond.s, &.{.{ .tool = .level, .x = x, .z = z, .width = 128 - x, .depth = 1, .amount = -2 }}) catch continue;
        break;
    } else return error.NoChannel;
    const joined = try Census.take(m);
    try t.expect(joined.sea > low.sea + 128 / 4 and joined.fresh < low.fresh);
}

test "a reserve saved with full lakes settles on the first tick" {
    var pond: Pond = undefined;
    try pond.open(.reserve);
    defer pond.close();
    const day = @import("../game/survival/reserve.zig").dayTicks(&pond.s);
    // Its clock says it is the end of the dry season. No lake has moved.
    pond.s.time.tick = 23 * day;
    park.world.get().tick = 23 * day;
    pond.s.economy = @import("../game/economy/economy.zig").Economy.init(pond.s.catalog.?.data(), 23 * day);
    const bytes = try pond.s.checkpoint(t.allocator);
    defer t.allocator.free(bytes);
    park.world.reset();
    const capture = try Capture.parse(bytes);
    try sim.loadMap(capture, t.allocator);
    var again = try Simulation.init(capture, t.allocator);
    defer again.deinit();
    const m = &park.world.get().map;
    try t.expectEqual(0, m.lake_drop);
    const full = try Census.take(m);
    try again.step();
    try t.expect(m.lake_drop > 0.5);
    try t.expect((try Census.take(m)).fresh < full.fresh);
}

/// The biggest and the smallest wet lake.
fn extremes(m: *Map) ![2]*Lake {
    var out: ?[2]*Lake = null;
    for (m.lakes) |*l| {
        if (l.area == 0) continue;
        if (out == null) out = .{ l, l };
        if (l.volume > out.?[0].volume) out.?[0] = l;
        if (l.volume < out.?[1].volume) out.?[1] = l;
    }
    return out orelse error.NoLake;
}

test "a lake that is drunk down stands lower than the others, survives a save and fills again" {
    var pond: Pond = undefined;
    try pond.open(.reserve);
    defer pond.close();
    const m = &park.world.get().map;
    const day = @import("../game/survival/reserve.zig").dayTicks(&pond.s);
    // A second in, no weather has moved the lakes.
    try pond.go(1);
    var census: usize = 0;
    for (m.lakes) |l| census += l.cells;
    try t.expect(census > 0 and m.lakes.len > 1);
    const big = (try extremes(m))[0];
    try t.expect(big.lasting > lasting(m, -1));
    const first = big.first;
    const at = m.cellCenter(@rem(first, @as(i64, m.n)), @divTrunc(first, @as(i64, m.n)));
    const area = big.area;
    big.taken = 0.32;
    big.fouling = 1000 * big.volume / 14;
    try t.expectApproxEqAbs(0.5, big.foul(), 1e-9);
    pond.s.time.tick = look * stride;
    park.world.get().tick = look * stride;
    const version = pond.s.input.graph_version;
    try advance(&pond.s);
    try t.expectEqual(version + 1, pond.s.input.graph_version);
    const l = m.lakeAt(m.cellOf(at.x, at.z).x, m.cellOf(at.x, at.z).z).?;
    try t.expectEqual(first, l.first);
    try t.expectEqual(6, l.steps);
    try t.expect(l.area < area and l.murk >= 4);
    try t.expectApproxEqAbs(m.water_level - m.lake_drop - 0.3, m.waterY(at.x, at.z), 1e-9);
    for (m.lakes) |*other| if (other != l) try t.expectEqual(0, other.steps);

    // A checkpoint and the same ticks after it give the same reserve.
    const bytes = try pond.s.checkpoint(t.allocator);
    defer t.allocator.free(bytes);
    for (0..5 * stride) |_| try pond.s.step();
    const expected = try pond.s.digest(t.allocator);
    const kept = m.lakeAt(m.cellOf(at.x, at.z).x, m.cellOf(at.x, at.z).z).?.*;
    park.world.reset();
    const capture = try Capture.parse(bytes);
    try t.expect(capture.lakes.len > 0);
    try sim.loadMap(capture, t.allocator);
    var again = try Simulation.init(capture, t.allocator);
    defer again.deinit();
    for (0..5 * stride) |_| try again.step();
    try t.expectEqual(kept.taken, m.lakeAt(m.cellOf(at.x, at.z).x, m.cellOf(at.x, at.z).z).?.taken);
    try t.expectEqual(expected, try again.digest(t.allocator));

    // Left alone, it is clean and full in time.
    again.time.tick += 20 * day;
    park.world.get().tick = again.time.tick;
    try advance(&again);
    const rested = m.lakeAt(m.cellOf(at.x, at.z).x, m.cellOf(at.x, at.z).z).?;
    try t.expect(rested.foul() < 0.01 and rested.taken < 0.32 / 2.0);
}

test "a dam through a lake leaves both halves what they had, and a wrong section is refused" {
    var pond: Pond = undefined;
    try pond.open(.reserve);
    defer pond.close();
    const m = &park.world.get().map;
    try pond.go(1);
    const big = (try extremes(m))[0];
    const id = m.lake[big.first];
    big.taken = 0.2;
    big.fouling = 5000;
    const cells = big.cells;
    const n: usize = @intCast(m.n);
    // The middle row of its box.
    var lo: usize = n;
    var hi: usize = 0;
    for (m.lake, 0..) |on, i| if (on == id and m.cellHeight(@intCast(i % n), @intCast(i / n)) < m.water_level) {
        lo = @min(lo, i / n);
        hi = @max(hi, i / n);
    };
    const count = m.lakes.len;
    try @import("edit.zig").apply(&pond.s, &.{.{ .tool = .level, .x = 0, .z = @intCast((lo + hi) / 2), .width = @intCast(n), .depth = 2, .amount = 3 }});
    try t.expect(m.lakes.len > count);
    var mud: f64 = 0;
    var parts: usize = 0;
    for (m.lakes) |l| if (l.taken > 0) {
        try t.expectApproxEqAbs(0.2, l.taken, 1e-9);
        mud += l.fouling;
        parts += 1;
    };
    try t.expect(parts >= 2 and mud <= 5000 + 1e-6 and mud > 5000 * 0.3 and cells > 0);

    var out: [4096]u8 = undefined;
    var to = std.Io.Writer.fixed(&out);
    try write(m, &to);
    const bytes = to.buffered();
    for (m.lakes) |*l| l.fouling = 0;
    try read(m, bytes);
    try t.expectError(error.EndOfStream, read(m, bytes[0..2]));
    try t.expectError(error.InvalidLakes, read(m, bytes[0 .. bytes.len - 1]));
    bytes[4] ^= 1;
    try t.expectError(error.InvalidLakes, read(m, bytes));
}
