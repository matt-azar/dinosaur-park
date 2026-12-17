//! Shared queries used by the visitor, wildlife and staff controllers.
//! Keep only work history in the save. Patrol positions, staffing and
//! growing conditions are derived from the current park on each load.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const codec = @import("visitor_codec.zig");
const rules = @import("../../../data/rules.zig");
const buildings = @import("../buildings/building_records.zig");
const walk = @import("../staff/staff_walk.zig");
const Allocator = std.mem.Allocator;

pub const Totals = struct {
    thefts: u64 = 0,
    prevented: u64 = 0,
    losses: u64 = 0,
    mowed: u64 = 0,
    transfers_cost: u64 = 0,
    flown: u64 = 0,
    walked: u64 = 0,
    onsite: u64 = 0,
    evacuated: u64 = 0,
    lost: u64 = 0,
    sterilized: u64 = 0,
    spay_cost: u64 = 0,
    rescued: u64 = 0,
    recovered: u64 = 0,
    collected: u64 = 0,
};

// Only lots with a completed job have a record. A moved garden retains
// its care. Graph changes prune entries for demolished lots.
const Result = struct {
    lot: u32,
    tended: u64 = 0,
    kept: u64 = 0,
};

const bucket = 16.0; // meters, independent of the island cell size
const Patrol = struct {
    x: f64,
    z: f64,
    bin: usize,
    next: i32,
};

const Rangers = struct { billed: u64 = 0, settled: u64 = 0 };

pub const State = struct {
    totals: Totals = .{},
    // Payment happens when the animal falls asleep, even if damage to a
    // road later interrupts the return trip. Count the two independently.
    rangers: Rangers = .{},
    outings: u64 = 0,
    outing_sales: u64 = 0,
    grounds: @import("../staff/staff_grounds.zig").Cache = .{},
    results: std.ArrayList(Result) = .empty,
    surveying: u32 = 0,
    cleaning: u32 = 0,
    side: usize = 0,
    bins: []i32 = &.{},
    doors: []i32 = &.{},
    patrols: std.ArrayList(Patrol) = .empty,

    pub fn deinit(self: *State, a: Allocator) void {
        self.results.deinit(a);
        self.grounds.deinit(a);
        self.patrols.deinit(a);
        a.free(self.bins);
        a.free(self.doors);
        self.* = .{};
    }

    pub fn changed(self: *const State) bool {
        return self.rangers.billed != 0 or self.outings != 0 or self.results.items.len != 0 or !std.meta.eql(self.totals, Totals{});
    }

    pub fn write(self: *const State, w: *std.Io.Writer) !void {
        if (!self.changed()) return;
        try w.writeAll("SVCS");
        try codec.put(w, self.totals);
        try w.writeInt(u32, @intCast(self.results.items.len), .little);
        for (self.results.items) |row| try codec.put(w, row);
        if (self.outings != 0) {
            try w.writeAll("OFF1");
            try codec.put(w, self.outings);
            try codec.put(w, self.outing_sales);
        }
        if (self.rangers.billed != 0) {
            try w.writeAll("VET1");
            try codec.put(w, self.rangers);
        }
    }

    pub fn read(self: *State, a: Allocator, r: *std.Io.Reader, table: *const buildings.Table, tick: u64) !void {
        self.totals = try codec.take(Totals, r);
        const count = try r.takeInt(u32, .little);
        if (count > table.rows.items.len) return error.InvalidWorkTotals;
        try self.results.ensureTotalCapacity(a, count);
        var previous: u32 = 0;
        var kept: u128 = 0;
        for (0..count) |_| {
            const row = try codec.take(Result, r);
            const lot = table.get(row.lot) orelse return error.InvalidWorkTotals;
            if (row.lot <= previous or row.tended > tick or
                (row.tended != 0 and row.tended < lot.ready) or
                (row.kept == 0) == (row.tended == 0)) return error.InvalidWorkTotals;
            kept += row.kept;
            self.results.appendAssumeCapacity(row);
            previous = row.lot;
        }
        if (r.bufferedLen() >= 4 and std.mem.eql(u8, try r.peek(4), "OFF1")) {
            r.toss(4);
            self.outings = try codec.take(u64, r);
            self.outing_sales = try codec.take(u64, r);
            if (self.outings == 0) return error.InvalidWorkTotals;
        }
        if (r.bufferedLen() >= 4 and std.mem.eql(u8, try r.peek(4), "VET1")) {
            r.toss(4);
            self.rangers = try codec.take(Rangers, r);
            if (self.rangers.billed == 0 or self.rangers.settled > self.rangers.billed) return error.InvalidWorkTotals;
        }
        if (!self.changed() or kept > self.totals.prevented) return error.InvalidWorkTotals;
    }

    fn lowerBound(self: *const State, lot: u32) usize {
        var lo: usize = 0;
        var hi = self.results.items.len;
        while (lo < hi) {
            const i = lo + (hi - lo) / 2;
            if (self.results.items[i].lot < lot) lo = i + 1 else hi = i;
        }
        return lo;
    }

    pub fn record(self: *State, a: Allocator, lot: u32) !*Result {
        const i = self.lowerBound(lot);
        if (i == self.results.items.len or self.results.items[i].lot != lot)
            try self.results.insert(a, i, .{ .lot = lot });
        return &self.results.items[i];
    }

    fn axis(self: *const State, pos: f64) usize {
        return @intFromFloat(std.math.clamp(@floor(pos / bucket), 0, @as(f64, @floatFromInt(self.side - 1))));
    }
};

pub fn validate(s: *const Simulation) !void {
    const state = &s.ops.services;
    const totals = &state.totals;
    if (state.outings > s.ops.stats.commuters or state.outing_sales > s.visits.stats.spent) return error.InvalidWorkTotals;
    const min = @as(u128, totals.thefts) * 1000;
    if (totals.losses < min or totals.losses > min * 5 or (totals.losses - min) % 4000 != 0 or
        totals.losses != s.economy.?.lifetime.get(.theft)) return error.InvalidWorkTotals;
    for (state.results.items) |row| {
        const lot = s.buildings.get(row.lot) orelse return error.InvalidWorkTotals;
        const b = lot.definition(s.catalog.?.data());
        if ((row.tended != 0 and !b.tend) or (row.kept != 0 and b.kind != .security)) return error.InvalidWorkTotals;
    }
}

pub fn refresh(s: *Simulation) !void {
    const state = &s.ops.services;
    var n: usize = 0;
    for (state.results.items) |row| {
        if (s.buildings.index(row.lot) == null) continue;
        state.results.items[n] = row;
        n += 1;
    }
    state.results.shrinkRetainingCapacity(n);
    state.doors = try s.allocator.realloc(state.doors, s.buildings.rows.items.len);
    @memset(state.doors, @import("../staff/staff_paths.zig").empty);
    state.surveying = 0;
    state.cleaning = 0;
    var guards: usize = 0;
    for (s.ops.actors.items) |*a| switch (a.duty.post.role) {
        .guard, .security => guards += 1,
        .surveyor => state.surveying += 1,
        .cleaner => state.cleaning += 1,
        else => {},
    };
    try state.patrols.ensureTotalCapacity(s.allocator, guards);
    if (guards != 0 and state.bins.len == 0) {
        const m = &park.world.get().map;
        state.side = @intFromFloat(@ceil(@as(f64, @floatFromInt(m.n)) * m.cellSize() / bucket));
        state.bins = try s.allocator.alloc(i32, state.side * state.side);
        @memset(state.bins, -1);
    }
    positions(s);
}

pub fn positions(s: *Simulation) void {
    const state = &s.ops.services;
    if (state.bins.len == 0) return;
    for (state.patrols.items) |row| state.bins[row.bin] = -1;
    state.patrols.clearRetainingCapacity();
    for (s.ops.actors.items) |*a| {
        const role = a.duty.post.role;
        if (role != .guard and role != .security) continue;
        const e = s.population.?.registry.get(a.duty.person) orelse continue;
        if (!e.visible) continue;
        const bin = state.axis(e.x) + state.side * state.axis(e.z);
        const next = state.bins[bin];
        state.bins[bin] = @intCast(state.patrols.items.len);
        state.patrols.appendAssumeCapacity(.{ .x = e.x, .z = e.z, .bin = bin, .next = next });
    }
}

pub fn guardNear(s: *const Simulation, x: f64, z: f64, reach: f64) bool {
    const state = &s.ops.services;
    if (state.patrols.items.len == 0) return false;
    for (state.axis(z - reach)..state.axis(z + reach) + 1) |bz| {
        for (state.axis(x - reach)..state.axis(x + reach) + 1) |bx| {
            var i = state.bins[bx + state.side * bz];
            while (i >= 0) {
                const row = &state.patrols.items[@intCast(i)];
                const dx = row.x - x;
                const dz = row.z - z;
                if (dx * dx + dz * dz <= reach * reach) return true;
                i = row.next;
            }
        }
    }
    return false;
}

pub fn protected(s: *const Simulation, cell: i32) bool {
    if (cell < 0) return false;
    const at = walk.center(&park.world.get().map, cell);
    return guardNear(s, at.x, at.z, 12);
}

// Immediate inspection after loading precedes the first roster sync.
fn staffCount(s: *const Simulation, role: @import("../simulation/entities.zig").Role) u32 {
    var n: u32 = 0;
    for (s.ops.actors.items) |*a| n += @intFromBool(a.duty.post.role == role);
    return n;
}

pub fn surveyors(s: *const Simulation) u32 {
    if (s.ops.built_for == null) return staffCount(s, .surveyor);
    return s.ops.services.surveying;
}

pub fn cleaners(s: *const Simulation) u32 {
    if (s.ops.built_for == null) return staffCount(s, .cleaner);
    return s.ops.services.cleaning;
}

fn days(s: *const Simulation, ticks: u64) f64 {
    return @as(f64, @floatFromInt(ticks)) / @as(f64, @floatFromInt(@import("../economy/economy.zig").dayTicks(s.catalog.?.data())));
}

// Season.grown, measured relative to the zeroed cut grid in a new island.
// Grass starts at 30% length. Garden care uses ordinary calendar days.
pub fn growingClock(s: *const Simulation) f64 {
    const d = days(s, s.time.tick);
    const span = rules.days / std.math.tau;
    return park.world.get().map.upkeep.grow_days * 0.3 + d + rules.swing * span * (1 - @cos(d / span));
}

pub fn gardenCare(s: *const Simulation, id: u32) f64 {
    const state = &s.ops.services;
    const lot = s.buildings.get(id) orelse return 0;
    const i = state.lowerBound(id);
    const since = if (i < state.results.items.len and state.results.items[i].lot == id) state.results.items[i].tended else lot.ready;
    return @max(0, 1 - days(s, s.time.tick -| since) / 1.25);
}

pub fn blockOf(cell: i32) i64 {
    const m = &park.world.get().map;
    const size = m.upkeep.block_size;
    return @divTrunc(@divTrunc(cell, m.n), size) * m.upkeep.blocks + @divTrunc(@mod(cell, m.n), size);
}

pub fn grassLength(s: *const Simulation, cell: i32) f64 {
    if (cell < 0) return 0;
    return park.world.get().map.upkeep.length(blockOf(cell), growingClock(s));
}

pub fn dirtyGarden(s: *const Simulation, cell: i32) bool {
    return grassLength(s, cell) > park.world.get().map.upkeep.untidy_from;
}

pub fn mow(s: *Simulation, cell: i32) !void {
    // A cut changes the saved MAP1 plane and the live read slice without
    // invalidating any roads, walks, buildings or enclosure boundaries.
    const bytes = try @import("../../world/edit.zig").writableMap(s);
    var r = std.Io.Reader.fixed(bytes);
    const h = try r.takeStruct(@import("../../world/world.zig").Header, .little);
    const block: usize = @intCast(blockOf(cell));
    const offset = h.fenceOffset() - 4 * h.blocks() * h.blocks() + 4 * block;
    const upkeep = &park.world.get().map.upkeep;
    upkeep.cut(@intCast(block), growingClock(s));
    std.mem.writeInt(u32, bytes[offset..][0..4], @bitCast(upkeep.cuts.values[block]), .little);
    s.ops.services.totals.mowed += 1;
}
