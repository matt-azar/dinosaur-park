//! Lakes and ponds in a reserve fall in the dry and fill again with rain
//! (Matt, 2026-12-22, reserves only). The sea never moves. Every lake stands
//! the same height below its full shore, `Map.lake_drop`, so a shallow pond
//! dries up while a deep lake only draws back. A full lake is the generated
//! one: water never spreads past that shore.
//!
//! The level follows from the seed and the clock alone (`State`), as the
//! weather does, so nothing is saved. The saved map holds the wet cells of
//! its tick.
const std = @import("std");
const park = @import("park");
const weather = @import("weather.zig");
const Grid = @import("world_grid.zig").Grid;
const Draft = @import("edit.zig").Draft;
const Simulation = @import("../game/simulation/simulation.zig").Simulation;
const HZ = @import("../integration/clock.zig").HZ;

/// Ticks between looks at the weather.
const stride = 15 * HZ;
/// The surface moves in steps of this, one a stride at most, meters. Every
/// step edits the map.
pub const step_m = 0.05;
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

    fn advance(self: *State, s: *const Simulation, day_ticks: f64) void {
        self.strides += 1;
        const now = weather.reserveAt(s, self.strides * stride);
        const season = (@as(f64, now.rate) - 1) / @import("content").rules.swing;
        self.due += (loss_m - swing_m * season - seep * self.due) * stride / day_ticks - rain_m * now.rain * stride / HZ;
        self.due = std.math.clamp(self.due, 0, lowest_m);
        const shown = self.drop();
        if (self.due >= shown + step_m) self.steps += 1 else if (self.due <= shown - step_m) self.steps -= 1;
    }

    /// Take every stride up to `tick`. A loaded reserve takes them all.
    fn catchUp(self: *State, s: *const Simulation, tick: u64) void {
        const day: f64 = @floatFromInt(@import("../game/survival/reserve.zig").dayTicks(s));
        while ((self.strides + 1) * stride <= tick) self.advance(s, day);
    }
};

/// Give a loaded map the level its wet cells were saved at. A reserve from
/// before the lakes moved has them full, and the first tick lowers them.
pub fn restore(s: *Simulation) void {
    if (!s.hasLakes() or s.catalog == null) return;
    s.lakes.catchUp(s, s.time.tick);
    const m = &park.world.get().map;
    m.settle();
    m.lake_drop = if (matches(m, s.lakes.drop())) s.lakes.drop() else 0;
}

pub fn advance(s: *Simulation) !void {
    if (!s.hasLakes()) return;
    s.lakes.catchUp(s, s.time.tick);
    const m = &park.world.get().map;
    const drop = s.lakes.drop();
    if (m.lake_drop == drop) return;
    var draft = try Draft.init(s);
    defer draft.deinit();
    draft.drop = drop;
    draft.natural = true;
    try @import("../game/wildlife/woodland.zig").ride(s, &draft);
    draft.level(s) catch |err| switch (err) {
        // Steep banks all round: the surface moves, no cell does.
        error.NoChange => m.lake_drop = drop,
        else => return err,
    };
}

/// Whether the lakes' wet cells are those of a level `drop` below full.
fn matches(m: *const park.map.Map, drop: f64) bool {
    for (m.flags, m.sea, 0..) |flags, sea, i| {
        if (sea != 0 or flags & park.map.BUILT != 0) continue;
        const h = m.cellHeight(@intCast(i % @as(usize, @intCast(m.n))), @intCast(i / @as(usize, @intCast(m.n))));
        if (h < m.water_level and (h < m.water_level - drop) != (flags & park.map.WATER != 0)) return false;
    }
    return true;
}

/// Wet the cells under the lakes' level and dry the rest of their beds. The
/// `sea` stays as it is. Without one it is the low ground joined to the map's
/// edge, as `Map.markSea` finds it.
pub fn fill(g: *Grid, drop: f64, sea: ?[]const u8) !void {
    const ocean = sea orelse found: {
        const a = g.arena.allocator();
        const low = try a.alloc(u8, g.water.len);
        for (low, g.built, 0..) |*on, built, i| on.* = @intFromBool(built == 0 and g.height(i) < g.h.level);
        try @import("generation/climate.zig").seaOnly(a, low, g.h.n);
        break :found low;
    };
    for (g.water, ocean, g.built, 0..) |*wet, salt, built, i| {
        // A building on the bed keeps its floor dry.
        if (built != 0) continue;
        const h = g.height(i);
        // The sea floods a lake's bed that a channel joins to it.
        if (salt != 0) wet.* = 1 else if (h < g.h.level) wet.* = @intFromBool(h < g.h.level - drop);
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
