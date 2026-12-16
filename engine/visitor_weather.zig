//! Visitor._sheltered and _think. Buildings use the shared spatial index,
//! rebuilt only when the landscape or the set of finished lots changes.
const std = @import("std");
const park = @import("park");
const g = park.guests;
const records = @import("visitor_records.zig");
const Simulation = @import("simulation.zig").Simulation;
const weather = @import("weather.zig");
const Allocator = std.mem.Allocator;

pub fn forecast(s: *const Simulation) weather.State {
    return weather.at(s.input.seed, s.time.tick, 0, @import("economy.zig").dayTicks(s.catalog.?.data()));
}

pub const Exposure = struct {
    shelters: park.spatial.SpatialIndex = .{},
    revision: ?u64 = null,
    next_lot: u64 = 0,
    rain: f64 = 0,
    // Active visits only, by native guest slot. Fifteen seconds at
    // strength 0.7 gives the full weather penalty for the rest of the visit.
    seconds: std.ArrayList(f64) = .empty,

    pub fn deinit(self: *Exposure, a: Allocator) void {
        self.shelters.deinit();
        self.seconds.deinit(a);
        self.* = .{};
    }

    pub fn soaked(self: *const Exposure, index: usize) f64 {
        return if (index < self.seconds.items.len) self.seconds.items[index] else 0;
    }

    pub fn clear(self: *Exposure, index: usize) void {
        if (index < self.seconds.items.len) self.seconds.items[index] = 0;
    }

    fn grow(self: *Exposure, a: Allocator, count: usize) !void {
        const old = self.seconds.items.len;
        if (old >= count) return;
        try self.seconds.resize(a, count);
        @memset(self.seconds.items[old..], 0);
    }

    pub fn prepare(self: *Exposure, s: *Simulation, state: weather.State) !void {
        self.rain = if (state.stormy()) state.rain else 0;
        if (self.rain == 0) return;
        try self.grow(s.allocator, s.visitors.slots);
        if (self.revision == s.input.graph_version and s.time.tick < self.next_lot) return;
        const data = s.catalog.?.data();
        const m = &park.world.get().map;
        const cell = m.cellSize();
        self.revision = null;
        self.next_lot = std.math.maxInt(u64);
        self.shelters.resize(cell * @as(f64, @floatFromInt(m.n)));
        self.shelters.begin();
        var count: usize = 0;
        for (s.buildings.rows.items, 0..) |e, i| {
            const b = e.definition(data);
            if (b.kind != .shelter and b.kind != .resort and b.serves != .meal) continue;
            if (e.ready > s.time.tick) {
                self.next_lot = @min(self.next_lot, e.ready);
                continue;
            }
            const w, const d = e.size(data);
            const x = @as(f64, @floatFromInt(2 * e.site.x + w)) * cell / 2;
            const z = @as(f64, @floatFromInt(2 * e.site.z + d)) * cell / 2;
            self.shelters.add(x, z, 0, i, 0);
            count += 1;
        }
        self.shelters.build();
        if (self.shelters.count != count) return error.OutOfMemory;
        self.revision = s.input.graph_version;
    }

    pub fn covered(self: *const Exposure, row: *const [g.ROW]f64) bool {
        const x = row[g.SX];
        const z = row[g.SZ];
        var nearby = self.shelters.near(x, z, 22);
        while (nearby.next()) |point| {
            const dx = x - point.x;
            const dz = z - point.z;
            const dy = row[g.SY] - park.world.get().map.groundY(point.x, point.z);
            if (dx * dx + dz * dz + dy * dy < 22 * 22) return true;
        }
        return false;
    }

    /// Called on the party's staggered one-second review. The native
    /// walker already applies the shipping 1.25 multiplier for HURRY.
    pub fn think(self: *Exposure, s: *Simulation, p: *records.Party) void {
        const deck = p.phase == .serving and p.goal.service == .view and p.goal.lot != 0;
        for (p.people()) |person| {
            const row = person.row(&s.visitors);
            const flags = g.int(row[g.FLAGS]) & ~g.HURRY;
            const hurry = self.rain > 0 and flags & g.DOWN == 0 and row[g.STATE] != g.S_FLEE and p.phase != .assisted;
            row[g.FLAGS] = @floatFromInt(if (hurry) flags | g.HURRY else flags);
            if (!hurry or flags & g.HIDDEN != 0 or deck or p.phase == .riding or p.phase == .transit or self.covered(row)) continue;
            const wet = &self.seconds.items[person.handle.index];
            wet.* = @min(15, wet.* + self.rain / 0.7);
        }
    }

    // Optional canonical tail of VIS1. Parks without exposed guests retain
    // their original bytes. Never copy a departing visitor to a reused slot.
    pub fn write(self: *const Exposure, w: *std.Io.Writer) !void {
        var started = false;
        for (self.seconds.items, 0..) |seconds, index| {
            if (seconds == 0) continue;
            if (!started) try w.writeAll("WET1");
            started = true;
            try w.writeInt(u32, @intCast(index), .little);
            try w.writeInt(u64, @bitCast(seconds), .little);
        }
    }

    pub fn read(self: *Exposure, a: Allocator, r: *std.Io.Reader, active: []const bool) !void {
        if (r.bufferedLen() == 0) return;
        if (r.bufferedLen() < 16 or !std.mem.eql(u8, try r.take(4), "WET1") or
            r.bufferedLen() % 12 != 0 or r.bufferedLen() / 12 > active.len) return error.InvalidVisitLength;
        try self.grow(a, active.len);
        var next: usize = 0;
        while (r.bufferedLen() != 0) {
            const index = try r.takeInt(u32, .little);
            const seconds: f64 = @bitCast(try r.takeInt(u64, .little));
            if (index < next or index >= active.len or !active[index] or !(seconds > 0 and seconds <= 15)) return error.InvalidExposure;
            self.seconds.items[index] = seconds;
            next = index + 1;
        }
    }
};
