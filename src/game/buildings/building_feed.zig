//! Buildings own feeder placement, DIN1 owns each livestock clock. Compute
//! replacements against the settled draft before publishing any of it.
const std = @import("std");
const park = @import("park");
const allocator = park.storage.host.allocator;
const sp = park.spatial;
const Map = park.map.Map;
const catalog = @import("../../integration/catalog.zig");
const Data = catalog.Data;
const site = @import("building_site.zig");
const dinos = @import("../dinosaurs/dinos.zig");
const Herd = dinos.DinoBatch;
const Side = dinos.Feeder;
const Release = @import("../wildlife/stock.zig").Feeder;
const first_s = 8; // Livestock.FIRST
const max_feeders = 32768; // DIN1

/// ParkMap.access_cells(b, "dino") visits footprint cells in row order,
/// and tests east, west, south and north in that order for each cell.
pub const Sides = struct {
    x: i64,
    z: i64,
    min_x: i64,
    max_x: i64,
    max_z: i64,
    direction: usize = 0,

    pub fn start(b: *const catalog.Building, place: anytype) Sides {
        const width, const depth = site.dimensions(b, place.rotation);
        return .{ .x = place.x, .z = place.z, .min_x = place.x, .max_x = @as(i64, place.x) + width, .max_z = @as(i64, place.z) + depth };
    }

    pub fn next(self: *Sides, map: *const Map) ?Side {
        const dirs = [_][2]i64{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } };
        while (self.z < self.max_z) {
            const x = self.x;
            const z = self.z;
            const dx, const dz = dirs[self.direction];
            self.direction += 1;
            if (self.direction == dirs.len) {
                self.direction = 0;
                self.x += 1;
                if (self.x == self.max_x) {
                    self.x = self.min_x;
                    self.z += 1;
                }
            }
            if (!map.isBuilt(x, z) or !map.isWalkable(x + dx, z + dz) or map.fenceBetween(x, z, x + dx, z + dz) != park.map.FENCE_NONE) continue;
            return .{ .inside = @intCast(map.index(x, z)), .access = @intCast(map.index(x + dx, z + dz)) };
        }
        return null;
    }
};

/// A gate serves its first side facing hungry carnivores in an exhibit,
/// falling back to the first open side. Gather demand once in row order.
const Demand = struct {
    region: i32,
    kg: f64,

    fn before(_: void, a: Demand, b: Demand) bool {
        return a.region < b.region;
    }

    fn compare(r: i32, value: Demand) std.math.Order {
        return std.math.order(r, value.region);
    }

    fn share(data: *const Data, growth: dinos.Growth) f64 {
        // Swimmers catch half their food themselves (Livestock.demand).
        const model = @import("../dinosaurs/hatch.zig").modelOf(growth) orelse return 1;
        for (data.species) |s| if (std.mem.eql(u8, s.model, model)) return if (s.aquatic) 0.5 else 1;
        return 1;
    }

    fn gather(map: *const Map, herd: *const Herd, data: *const Data, buffer: *[dinos.max_slots]Demand) []const Demand {
        var n: usize = 0;
        for (herd.kernel.d_live, 0..) |live, id| {
            if (live == 0) continue;
            const d = herd.kernel.dinoRow(id);
            if (!d.has(sp.CARNIVORE) or d.has(sp.DEAD | sp.CARRIED)) continue;
            const p = &herd.plans[id];
            const c = map.cellOf(d.x, d.z);
            const r = if (map.isWater(c.x, c.z) and !map.isBridge(c.x, c.z) and p.home >= 0) map.region[@intCast(p.home)] else map.regionAt(c.x, c.z);
            if (!exhibit(map, r)) continue;
            buffer[n] = .{ .region = r, .kg = p.food_kg * (0.25 + 0.75 * d.growth) * share(data, p.growth) };
            n += 1;
        }
        std.mem.sort(Demand, buffer[0..n], {}, before);
        var used: usize = 0;
        for (buffer[0..n]) |row| {
            if (used > 0 and buffer[used - 1].region == row.region) {
                buffer[used - 1].kg += row.kg;
            } else {
                buffer[used] = row;
                used += 1;
            }
        }
        return buffer[0..used];
    }
};

fn exhibit(map: *const Map, r: i32) bool {
    // Read-only equivalent of Map.isExhibit after the flood.
    return r >= 0 and r != map.largest and !map.infos.buf[@intCast(r)].public;
}

fn updateStock(map: *const Map, herd: *const Herd, data: *const Data, rows: anytype, tick: u64, stock: []Release) void {
    if (stock.len == 0) return;
    var scratch: [dinos.max_slots]Demand = undefined;
    const demand = Demand.gather(map, herd, data, &scratch);
    const mean = (herd.stock.kinds[sp.GOAT].meat_kg + herd.stock.kinds[sp.PIG].meat_kg) * 0.5;
    var cursor: usize = 0;
    for (rows) |row| {
        const b = &data.buildings[row.kind];
        if (b.diet != .carnivore) continue;
        const f = &stock[cursor];
        cursor += 1;
        f.* = .{ .lot = row.id, .left_s = f.left_s, .paused = f.paused };
        var kg: f64 = 0;
        if (row.feeding and row.ready <= tick) {
            var sides = Sides.start(b, row.site);
            while (sides.next(map)) |side| {
                const r = map.region[@intCast(side.access)];
                if (r < 0) continue;
                if (f.cell < 0) f.cell = side.access;
                if (std.sort.binarySearch(Demand, demand, r, Demand.compare)) |i| {
                    f.cell = side.access;
                    kg = demand[i].kg;
                    break;
                }
            }
        }
        f.on = f.cell >= 0;
        if (f.on) {
            const r = map.region[@intCast(f.cell)];
            if (exhibit(map, r)) {
                // Livestock.limits_region. Two days of meat, capped by
                // pasture (three quarters of one animal per 4x4 patch).
                const grass = map.infos.buf[@intCast(r)].cells_len * 3 / 64;
                const need = @ceil(kg * 2 / mean);
                f.high = @intCast(@max(3, @min(grass, @max(6, @as(u64, @intFromFloat(need))))));
                f.low = @max(1, f.high / 3);
            }
        }
        if (f.high == 0) f.paused = false;
    }
    std.debug.assert(cursor == stock.len);
}

/// A hatch or a loss can change which side needs meat. Keep elapsed
/// release time and hysteresis. This callback has no fallible work.
pub fn refreshStock(map: *const Map, herd: *Herd, data: *const Data, rows: anytype, tick: u64) void {
    std.debug.assert(!map.regions_dirty);
    updateStock(map, herd, data, rows, tick, herd.stock.feeders);
}

pub const Update = struct {
    sides: []Side = &.{},
    stock: []Release = &.{},
    indices: std.AutoHashMapUnmanaged(Side, i32) = .empty,

    pub fn deinit(self: *Update) void {
        allocator.free(self.sides);
        allocator.free(self.stock);
        self.indices.deinit(allocator);
        self.* = undefined;
    }

    pub fn prepare(map: *const Map, herd: *const Herd, data: *const Data, previous: anytype, next: anytype, tick: u64) !Update {
        if (map.regions_dirty) return error.UnsettledFeederMap;
        var before: usize = 0;
        for (previous) |row| {
            if (row.kind >= data.buildings.len) return error.InvalidFeederBuilding;
            if (data.buildings[row.kind].diet == .carnivore) before += 1;
        }
        if (before != herd.stock.feeders.len) return error.InvalidStockFeeder;
        var sides: std.ArrayList(Side) = .empty;
        defer sides.deinit(allocator);
        var gates: std.ArrayList(Release) = .empty;
        defer gates.deinit(allocator);
        var result = Update{};
        errdefer result.deinit();
        var old: usize = 0;
        var clock: usize = 0;
        for (next) |row| {
            if (row.kind >= data.buildings.len) return error.InvalidFeederBuilding;
            const b = &data.buildings[row.kind];
            switch (b.diet orelse continue) {
                .herbivore => {
                    if (row.ready > tick) continue;
                    var it = Sides.start(b, row.site);
                    while (it.next(map)) |side| {
                        if (sides.items.len >= max_feeders) return error.FeederLimit;
                        if (herd.feeders.len > 0) try result.indices.put(allocator, side, @intCast(sides.items.len));
                        try sides.append(allocator, side);
                    }
                },
                .carnivore => {
                    if (gates.items.len >= max_feeders) return error.FeederLimit;
                    // Rows stay in building ID order. Skip removed buildings
                    // without passing their timers on to the next occupant.
                    while (old < previous.len and previous[old].id < row.id) : (old += 1) {
                        if (data.buildings[previous[old].kind].diet == .carnivore) clock += 1;
                    }
                    const release: Release = if (old < previous.len and previous[old].id == row.id) retained: {
                        if (previous[old].kind != row.kind) return error.InvalidFeederBuilding;
                        break :retained herd.stock.feeders[clock];
                    } else .{ .left_s = first_s };
                    try gates.append(allocator, release);
                },
            }
        }
        result.sides = try sides.toOwnedSlice(allocator);
        result.stock = try gates.toOwnedSlice(allocator);
        updateStock(map, herd, data, next, tick, result.stock);
        return result;
    }

    /// Call before route refresh. A meal survives when the same edge
    /// exists, even if a different feeder lost one of its approaches.
    pub fn install(self: *Update, herd: *Herd) void {
        for (herd.kernel.d_live, 0..) |live, id| {
            if (live == 0) continue;
            const p = &herd.plans[id];
            if (p.feeder < 0) continue;
            const old = herd.feeders[@intCast(p.feeder)];
            if (self.indices.get(old)) |new| {
                p.feeder = new;
            } else {
                p.feeder = -1;
                p.goal = -1;
                p.route.clear();
                const d = herd.kernel.dinoRow(id);
                if (!d.has(sp.DEAD | sp.CARRIED | sp.CARNIVORE)) {
                    herd.stand(id);
                    d.state = park.animals.DS.DS_IDLE;
                    p.think = 0;
                    p.timer = 0;
                }
            }
        }
        std.mem.swap([]Side, &herd.feeders, &self.sides);
        std.mem.swap([]Release, &herd.stock.feeders, &self.stock);
    }

    /// Loading checks static access without replacing the saved timers.
    /// Demand changes as animals grow, so a valid saved upper bound can
    /// differ from a freshly calculated one.
    pub fn validate(map: *const Map, herd: *const Herd, data: *const Data, rows: anytype, tick: u64) !void {
        if (map.regions_dirty) return error.UnsettledFeederMap;
        var side_index: usize = 0;
        var gate_index: usize = 0;
        for (rows) |row| {
            if (row.kind >= data.buildings.len) return error.InvalidFeederBuilding;
            const b = &data.buildings[row.kind];
            var it = Sides.start(b, row.site);
            switch (b.diet orelse continue) {
                .herbivore => {
                    if (row.ready > tick) continue;
                    while (it.next(map)) |side| {
                        if (side_index >= herd.feeders.len or !std.meta.eql(side, herd.feeders[side_index])) return error.InvalidFeeder;
                        side_index += 1;
                    }
                },
                .carnivore => {
                    if (gate_index >= herd.stock.feeders.len) return error.InvalidStockFeeder;
                    // Derived from immutable lot identities, even after loading.
                    herd.stock.feeders[gate_index].lot = row.id;
                    const f = herd.stock.feeders[gate_index];
                    if (f.left_s > @max(first_s, herd.kernel.tune.Game_DAY_LENGTH * 0.25)) return error.InvalidStockFeeder;
                    gate_index += 1;
                    var any = false;
                    var found = false;
                    if (row.feeding and row.ready <= tick) {
                        while (it.next(map)) |side| {
                            if (map.region[@intCast(side.access)] < 0) continue;
                            any = true;
                            if (side.access == f.cell) found = true;
                        }
                    }
                    if (f.on != any or found != any or (!any and f.cell != -1)) return error.InvalidStockFeeder;
                    if (found and exhibit(map, map.region[@intCast(f.cell)])) {
                        const r: usize = @intCast(map.region[@intCast(f.cell)]);
                        const grass = map.infos.buf[r].cells_len * 3 / 64;
                        if (f.high < @max(3, @min(6, grass)) or f.high > @max(3, grass) or f.low != f.high / 3)
                            return error.InvalidStockFeeder;
                    } else if (f.high != 0 or f.low != 0 or f.paused) return error.InvalidStockFeeder;
                },
            }
        }
        if (side_index != herd.feeders.len or gate_index != herd.stock.feeders.len) return error.InvalidFeederCount;
    }
};
const t = std.testing;
const TestRow = struct { feeding: bool = true, id: u32, kind: u16, site: site.Site, ready: u64 = 0 };
fn kindOf(data: *const Data, diet: @import("content").building.Diet) u16 {
    for (data.buildings, 0..) |b, i| if (b.diet == diet) return @intCast(i);
    unreachable;
}

test "an open herbivore side survives renumbering and is forgotten when fenced" {
    defer park.world.shutdown();
    var game = try catalog.Catalog.defaults(t.allocator);
    defer game.deinit();
    const data = game.data();
    const kg = kindOf(data, .herbivore);
    const rows = [_]TestRow{
        .{ .id = 1, .kind = kg, .site = .{ .x = 3, .z = 2 } },
        .{ .id = 2, .kind = kg, .site = .{ .x = 8, .z = 8 } },
    };
    const m = &park.world.get().map;
    var g = try @import("../../world/world_grid.zig").Grid.init(t.allocator, 16, 2, 0);
    defer g.deinit();
    g.built[2 * 16 + 3] = 1;
    g.built[8 * 16 + 8] = 1;
    const bytes = try g.bake(t.allocator, m);
    defer t.allocator.free(bytes);
    var herd = try Herd.empty(&.{});
    defer herd.deinit();
    var build = try Update.prepare(m, &herd, data, rows[0..0], &rows, 0);
    defer build.deinit();
    try t.expectEqual(0, herd.feeders.len);
    build.install(&herd);
    try t.expectEqual(8, herd.feeders.len);
    try Update.validate(m, &herd, data, &rows, 0);
    const edge = herd.feeders[4];
    try t.expectEqual(8 * 16 + 9, edge.access);
    var d = dinos.defaultRow();
    d.state = park.animals.DS.DS_EAT;
    const id = try herd.add(d, .{ .goal = edge.access, .feeder = 4 });
    try t.expect(m.setCell(2 * 16 + 3, 0, 0, 0, 0, false));
    m.settle();
    var removed = try Update.prepare(m, &herd, data, &rows, rows[1..], 0);
    defer removed.deinit();
    removed.install(&herd);
    try t.expectEqual(0, herd.plans[id].feeder);
    try t.expectEqual(park.animals.DS.DS_EAT, herd.kernel.dinoRow(id).state);
    try t.expectEqual(edge, herd.feeders[0]);
    g.hp_v[8 * 17 + 9] = 100;
    try t.expect(m.setFences(g.hp_h, g.hp_v, g.kind_h, g.kind_v));
    m.settle();
    try t.expectError(error.InvalidFeeder, Update.validate(m, &herd, data, rows[1..], 0));
    var changed = try Update.prepare(m, &herd, data, rows[1..], rows[1..], 0);
    defer changed.deinit();
    changed.install(&herd);
    try Update.validate(m, &herd, data, rows[1..], 0);
    try t.expectEqual(3, herd.feeders.len);
    try t.expectEqual(-1, herd.plans[id].feeder);
    try t.expectEqual(-1, herd.plans[id].goal);
    try t.expectEqual(park.animals.DS.DS_IDLE, herd.kernel.dinoRow(id).state);
}

test "livestock gates keep clocks by building id, open on completion and respect exhibit limits" {
    defer park.world.shutdown();
    var game = try catalog.Catalog.defaults(t.allocator);
    defer game.deinit();
    const data = game.data();
    const meat = kindOf(data, .carnivore);
    const rows = [_]TestRow{
        .{ .id = 1, .kind = meat, .site = .{ .x = 18, .z = 2 } },
        .{ .id = 2, .kind = meat, .site = .{ .x = 5, .z = 5 }, .ready = 30 },
    };
    const m = &park.world.get().map;
    var g = try @import("../../world/world_grid.zig").Grid.init(t.allocator, 32, 2, 0);
    defer g.deinit();
    for (rows) |row| for (0..2) |dz| {
        const i = (row.site.z + dz) * 32 + row.site.x;
        @memset(g.built[i .. i + 2], 1);
    };
    for (0..32) |z| g.hp_v[z * 33 + 12] = 100;
    const bytes = try g.bake(t.allocator, m);
    defer t.allocator.free(bytes);
    var saved = std.Io.Writer.Allocating.init(t.allocator);
    defer saved.deinit();
    const left: f64 = snapshot: {
        var p = try @import("../simulation/population.zig").Population.empty(t.allocator);
        defer p.deinit();
        const herd = &p.herd;
        var build = try Update.prepare(m, herd, data, rows[0..0], &rows, 0);
        defer build.deinit();
        build.install(herd);
        try Update.validate(m, herd, data, &rows, 0);
        try t.expect(herd.stock.feeders[0].on);
        try t.expectEqual(0, herd.stock.feeders[0].high);
        try t.expectEqual(-1, herd.stock.feeders[1].cell);
        try t.expect(!herd.stock.feeders[1].on);
        try t.expectEqual(8, herd.stock.feeders[1].left_s);
        herd.stock.feeders[0].left_s = 0.5;
        var ready = try Update.prepare(m, herd, data, &rows, rows[1..], 30);
        defer ready.deinit();
        ready.install(herd);
        try Update.validate(m, herd, data, rows[1..], 30);
        const f = &herd.stock.feeders[0];
        try t.expectEqual(8, f.left_s);
        try t.expectEqual(5 * 32 + 4, f.cell);
        var off = rows[1];
        off.feeding = false;
        refreshStock(m, herd, data, &[_]TestRow{off}, 30);
        try t.expect(!f.on and f.cell == -1);
        try t.expectEqual(0, try @import("../dinosaurs/hunting.zig").supply(herd, 30, 12));
        try t.expectEqual(0, f.released); // switched off: nothing to pay for
        refreshStock(m, herd, data, rows[1..], 30);
        try t.expectEqual(8, f.left_s);
        try t.expect(f.on);
        try t.expectEqual(6, f.high);
        try t.expectEqual(2, f.low);
        var d = dinos.defaultRow();
        d.flags = sp.CARNIVORE;
        d.x = 3;
        d.z = 3;
        d.growth = 1;
        _ = try herd.add(d, .{ .food_kg = 400 });
        refreshStock(m, herd, data, rows[1..], 30);
        try t.expectEqual(12, f.high);
        try t.expectEqual(4, f.low);
        f.left_s = 1;
        try t.expectEqual(1, try @import("../dinosaurs/hunting.zig").supply(herd, 45, 1));
        try t.expectEqual(1, f.released);
        f.released = 0;
        try t.expectEqual(120, f.left_s);
        try Update.validate(m, herd, data, rows[1..], 45);
        for (46..78) |tick| _ = try @import("../dinosaurs/behavior.zig").step(herd, tick, @import("../../integration/clock.zig").TICK);
        try t.expect(f.left_s < 120);
        try herd.writeState(&saved.writer);
        f.cell = 0;
        try t.expectError(error.InvalidStockFeeder, Update.validate(m, herd, data, rows[1..], 77));
        break :snapshot f.left_s;
    };
    var herd = try Herd.restore(saved.written());
    defer herd.deinit();
    try Update.validate(m, &herd, data, rows[1..], 77);
    try t.expectEqual(left, herd.stock.feeders[0].left_s);
    try t.expectEqual(1, herd.stock.kernel.stock.used);
    for (0..2) |offset| {
        g.hp_h[5 * 32 + 5 + offset] = 100;
        g.hp_h[7 * 32 + 5 + offset] = 100;
        g.hp_v[(5 + offset) * 33 + 5] = 100;
        g.hp_v[(5 + offset) * 33 + 7] = 100;
    }
    try t.expect(m.setFences(g.hp_h, g.hp_v, g.kind_h, g.kind_v));
    m.settle();
    refreshStock(m, &herd, data, rows[1..], 77);
    const closed = herd.stock.feeders[0];
    try t.expect(!closed.on);
    try t.expectEqual(-1, closed.cell);
    try t.expectEqual(left, closed.left_s);
    try Update.validate(m, &herd, data, rows[1..], 77);
}

pub const Balance = struct { need: f64, supply: f64 };

/// Daily kilograms shown in the feeder inspector. Demand.gather accounts
/// for swimmers' catch, growth and animals carried out of the enclosure.
pub fn balance(map: *const Map, herd: *const Herd, data: *const Data, cell: i32) ?Balance {
    if (cell < 0 or cell >= map.n * map.n) return null;
    const r = map.region[@intCast(cell)];
    if (!exhibit(map, r)) return null;
    var scratch: [dinos.max_slots]Demand = undefined;
    const need = Demand.gather(map, herd, data, &scratch);
    const i = std.sort.binarySearch(Demand, need, r, Demand.compare) orelse return null;
    var gates: u32 = 0;
    for (herd.stock.feeders) |gate| {
        if (gate.on and gate.cell >= 0 and map.region[@intCast(gate.cell)] == r) gates += 1;
    }
    // Four releases per day at equal odds of a goat or a pig.
    const kinds = &herd.stock.kinds;
    return .{ .need = need[i].kg, .supply = @as(f64, @floatFromInt(gates)) * 2 * (kinds[sp.GOAT].meat_kg + kinds[sp.PIG].meat_kg) };
}
