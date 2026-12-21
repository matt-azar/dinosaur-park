//! Run the same needs, traffic, movement and separation passes as ParkSim.
//! The captured traffic is fixed. Events are returned to the caller, not
//! sent to the visitor scripts, so no new decisions overwrite these routes.
const std = @import("std");
const park = @import("park");
const host = park.storage.host;
const g = park.guests;
const GuestKernel = park.guest_kernel.GuestKernel;
const tick_s = @import("../../integration/clock.zig").TICK;
const Reader = std.Io.Reader;
const Writer = std.Io.Writer;
const Row = [g.ROW]f64;
const ticks = 60;
const max_slots = 32768;
const max_points = 4 * 1024 * 1024;
const max_vehicles = 2 * @import("../buildings/building_records.zig").limit;

// Little endian. See tools/engine-experiment/park_guests.gd. A saved batch
// has zero ticks and no expected answers. Both forms own just the remaining
// route points, so an old cursor never points into discarded route storage.
const Header = extern struct {
    magic: [8]u8 = "DPGUEST1".*,
    width: u32 = g.ROW,
    slots: u32,
    rows: u32,
    points: u32,
    vehicles: u32,
    starts: u32,
    budget: u32,
    steps: u32 = 0,
    version: u64,
    dt: f64 = tick_s,
    every: f64,
    space: f64,
    most: f64,

    fn check(h: Header, steps: u32) !void {
        if (!std.mem.eql(u8, &h.magic, "DPGUEST1") or h.width != g.ROW or h.steps != steps or
            h.slots > max_slots or h.rows > h.slots or h.points > max_points or h.vehicles > max_vehicles or
            h.starts > max_slots or h.budget > max_slots or h.version > (1 << 53) or h.dt != tick_s or
            !(h.every > 0 and h.every <= 1 and h.space > 0 and h.space <= 10 and h.most > 0 and h.most <= h.space))
            return error.InvalidGuestHeader;
    }

    fn stateSize(h: Header) usize {
        return @sizeOf(Header) + h.vehicles * g.Traffic.width * @sizeOf(f64) + h.rows * (@sizeOf(Guest) + @sizeOf(Row)) + h.points * 8;
    }
};

const Guest = extern struct { id: u32, opening: u32, points: u32 };

comptime {
    std.debug.assert(@sizeOf(Header) == 80 and @sizeOf(Guest) == 12);
}

fn checkpoint(tick: usize) bool {
    return tick == 1 or tick % 15 == 0;
}

fn checkRow(row: *const Row, points: u32) !void {
    for (row, 0..) |value, field| {
        if (field == g.FACE and std.math.isNan(value)) continue;
        if (!std.math.isFinite(value) or @abs(value) > (1 << 53)) return error.InvalidGuestField;
    }
    if (row[g.ROUTE_N] != @as(f64, @floatFromInt(points))) return error.InvalidGuestRoute;
    for ([_]usize{ g.FLAGS, g.STATE, g.LEADER, g.STANDBY }) |field|
        if (@trunc(row[field]) != row[field]) return error.InvalidGuestField;
    if (row[g.FLAGS] < 0 or row[g.FLAGS] > g.max_flags or g.int(row[g.FLAGS]) & g.USED == 0 or
        row[g.STATE] < 0 or row[g.STATE] > g.S_DOWN or row[g.SPEED] < 0 or
        row[g.LEADER] < -1 or row[g.LEADER] >= max_slots or row[g.STANDBY] < -1 or row[g.STANDBY] >= max_slots)
        return error.InvalidGuestField;
}

// The kernel runs each movement pass in parallel. A follower cannot read
// the position of another follower while it is moving. Likewise, a leader
// stays with a down guest, who already took their own step in the solo pass.
fn checkParties(k: *const GuestKernel) !void {
    for (k.live, 0..) |live, id| {
        if (live == 0) continue;
        const row = k.d[id * g.ROW ..][0..g.ROW];
        if (g.int(row[g.FLAGS]) & (g.IN_PARK | g.DEAD | g.DOWN | g.FROZEN) != g.IN_PARK) continue;
        for ([_]usize{ g.LEADER, g.STANDBY }) |field| {
            if (row[field] < 0) continue;
            const index: usize = @intFromFloat(row[field]);
            if (index >= k.live.len or k.live[index] == 0) continue;
            const target = k.d[index * g.ROW ..][0..g.ROW];
            const flags = g.int(target[g.FLAGS]);
            if (flags & (g.IN_PARK | g.DEAD) != g.IN_PARK) continue;
            if (flags & g.DOWN == 0 and (field == g.STANDBY or target[g.LEADER] >= 0))
                return error.InvalidGuestParty;
            // Removal of a leader can expose a standby link on the next tick.
            // Both targets must be safe even when only one is used today.
        }
    }
}

pub const Events = struct {
    needs: host.PackedInt32Array,
    steps: host.PackedInt32Array,

    pub fn deinit(self: *Events) void {
        self.needs.deinit();
        self.steps.deinit();
    }
};

pub const GuestBatch = struct {
    kernel: GuestKernel,
    traffic: host.PackedFloat64Array,
    version: f64,
    slots: usize,
    starts: u32,
    budget: u32,
    every: f64,
    space: f64,
    most: f64,

    /// As in scripts/park_sim.gd and park_guests.gd for zero visitors at
    /// normal speed. Reject graph versions that cannot round-trip through f64.
    pub fn empty(graph_version: u64) !GuestBatch {
        const h = Header{
            .slots = 0,
            .rows = 0,
            .points = 0,
            .vehicles = 0,
            .version = graph_version,
            .starts = 3,
            .budget = 8,
            .every = 0.5,
            .space = 0.6,
            .most = 0.36,
        };
        try h.check(0);
        return fromHeader(h);
    }

    fn fromHeader(h: Header) GuestBatch {
        var batch: GuestBatch = .{
            .kernel = undefined,
            .traffic = .init(),
            .version = @floatFromInt(h.version),
            .slots = h.slots,
            .starts = h.starts,
            .budget = h.budget,
            .every = h.every,
            .space = h.space,
            .most = h.most,
        };
        batch.kernel.init();
        return batch;
    }

    /// The expected answers never enter the simulation state.
    pub fn init(section: []const u8) !GuestBatch {
        var in = Reader.fixed(section);
        var batch = try readState(&in, ticks);
        errdefer batch.deinit();
        // Bound the event streams and check the length of every checkpoint
        // even when the caller only wants the input for a fresh simulation.
        const count = batch.kernel.table.used;
        for (1..ticks + 1) |tick| {
            for (0..2) |_| {
                const words = try in.takeInt(u32, .little);
                if (words % 2 != 0 or words > count * 2) return error.InvalidGuestEvents;
                _ = try in.take(words * 4);
            }
            if (checkpoint(tick)) _ = try in.take(count * (4 + @sizeOf(Row)));
        }
        if (in.bufferedLen() != 0) return error.InvalidGuestLength;
        return batch;
    }

    pub fn restore(bytes: []const u8) !GuestBatch {
        var in = Reader.fixed(bytes);
        return readState(&in, 0);
    }

    fn readState(in: *Reader, steps: u32) !GuestBatch {
        const len = in.bufferedLen();
        const h = try in.takeStruct(Header, .little);
        try h.check(steps);
        if (len < h.stateSize() or (steps == 0 and len != h.stateSize())) return error.InvalidGuestLength;
        var batch = fromHeader(h);
        const k = &batch.kernel;
        errdefer batch.deinit();
        batch.traffic.resize(h.vehicles * g.Traffic.width);
        try in.readSliceEndian(f64, batch.traffic.itemsMut(), .little);
        for (batch.traffic.items(), 0..) |value, i| {
            if (!std.math.isFinite(value) or @abs(value) > 1e9 or (i % g.Traffic.width == g.Traffic.half_width_lane and value < 0))
                return error.InvalidGuestTraffic;
        }

        // Reserve every ID before removing holes. Followers refer to the
        // original slots and the budgets admit events in that same order.
        for (0..h.slots) |_| _ = k.add();
        var next: usize = 0;
        var remaining = h.points;
        for (0..h.rows) |_| {
            const guest = try in.takeStruct(Guest, .little);
            if (guest.id < next or guest.id >= h.slots or guest.opening > 1) return error.InvalidGuestId;
            if (guest.points > remaining) return error.InvalidGuestRoute;
            for (next..guest.id) |i| k.remove(@intCast(i));
            next = guest.id + 1;
            remaining -= guest.points;
            k.setOpening(guest.id, guest.opening);
            const row = k.d[guest.id * g.ROW ..][0..g.ROW];
            try in.readSliceEndian(f64, row, .little);
            try checkRow(row, guest.points);
            const route = &k.routes[guest.id];
            route.n = guest.points;
            route.pts = try in.readSliceEndianAlloc(host.allocator, f32, guest.points * 2, .little);
            for (route.pts) |v| if (!std.math.isFinite(v)) return error.InvalidGuestRoute;
        }
        for (next..h.slots) |i| k.remove(@intCast(i));
        if (remaining != 0) return error.InvalidGuestRoute;
        try checkParties(k);
        return batch;
    }

    pub fn deinit(self: *GuestBatch) void {
        self.kernel.deinit();
        self.traffic.deinit();
    }

    pub fn writeState(self: *const GuestBatch, out: *Writer) !void {
        const k = &self.kernel;
        var points: usize = 0;
        var slots = self.slots;
        for (k.live, 0..) |live, id| {
            if (live == 0) continue;
            slots = @max(slots, id + 1);
            points += k.routes[id].left();
        }
        if (slots > max_slots or points > max_points or self.traffic.len() > max_vehicles * g.Traffic.width or
            self.traffic.len() % g.Traffic.width != 0 or !(self.version >= 0 and self.version <= (1 << 53) and @trunc(self.version) == self.version))
            return error.InvalidGuestHeader;
        const h: Header = .{
            .slots = @intCast(slots),
            .rows = @intCast(k.table.used),
            .points = @intCast(points),
            .vehicles = @intCast(self.traffic.len() / g.Traffic.width),
            .version = @intFromFloat(self.version),
            .starts = self.starts,
            .budget = self.budget,
            .every = self.every,
            .space = self.space,
            .most = self.most,
        };
        try h.check(0);
        try out.writeStruct(h, .little);
        try out.writeSliceEndian(u64, @ptrCast(self.traffic.items()), .little);
        for (k.live, 0..) |live, id| {
            if (live == 0) continue;
            const route = k.routes[id];
            const guest: Guest = .{ .id = @intCast(id), .opening = @intFromBool(k.crowd[id].opening), .points = route.left() };
            const row = k.d[id * g.ROW ..][0..g.ROW];
            try checkRow(row, guest.points);
            try out.writeStruct(guest, .little);
            try out.writeSliceEndian(u64, @ptrCast(row[0..]), .little);
            try out.writeSliceEndian(u32, @ptrCast(route.pts[route.at * 2 .. route.n * 2]), .little);
        }
        try checkParties(k);
    }

    /// Run all three movement passes and build the per-cell crowd index.
    /// The two arrays of (slot, code) pairs belong to the caller.
    pub fn tickEvents(self: *GuestBatch, dt: f64) Events {
        const k = &self.kernel;
        const map = &park.world.get().map;
        var events: Events = .{ .needs = k.needs(dt, self.every, self.budget), .steps = undefined };
        k.setTraffic(&self.traffic);
        events.steps = k.step(dt, self.version, self.starts);
        k.index(map.n, map.cellSize(), self.space, self.most);
        return events;
    }

    pub fn step(self: *GuestBatch, dt: f64) void {
        var events = self.tickEvents(dt);
        events.deinit();
    }
};

pub const Report = struct {
    ticks: usize = 0,
    rows: usize = 0,
    vehicles: usize = 0,
    moved: usize = 0, // guests who moved on the first step
    followers: usize = 0,
    separated: usize = 0,
    advanced: usize = 0, // total waypoints consumed over all steps
    needs: usize = 0,
    events: usize = 0,
    bit_differences: usize = 0,
};

fn checkEvents(in: *Reader, tick: usize, actual: []const i32) !void {
    if (try in.takeInt(u32, .little) != actual.len) return error.GuestEventCountMismatch;
    for (actual, 0..) |got, index| {
        const expected = try in.takeInt(i32, .little);
        if (expected == got) continue;
        if (!@import("builtin").is_test)
            std.debug.print("guest tick={d} event word={d} expected={d} got={d}\n", .{ tick, index, expected, got });
        return error.GuestEventMismatch;
    }
}

/// A detached run. Check the order of every event, plus every field and
/// remaining route length after a tick and after each whole game second.
pub fn verify(section: []const u8, graph_version: u64) !Report {
    var in = Reader.fixed(section);
    var batch = try GuestBatch.readState(&in, ticks);
    defer batch.deinit();
    if (graph_version > (1 << 53) or batch.version != @as(f64, @floatFromInt(graph_version))) return error.GuestVersionMismatch;
    const k = &batch.kernel;
    var report: Report = .{ .ticks = ticks, .rows = k.table.used, .vehicles = batch.traffic.len() / g.Traffic.width };
    for (1..ticks + 1) |tick| {
        var events = batch.tickEvents(tick_s);
        defer events.deinit();
        try checkEvents(&in, tick, events.needs.items());
        try checkEvents(&in, tick, events.steps.items());
        report.needs += events.needs.len() / 2;
        report.events += events.steps.len() / 2;
        if (!checkpoint(tick)) continue;
        for (k.live, 0..) |live, id| {
            if (live == 0) continue;
            if (try in.takeInt(u32, .little) != k.routes[id].left()) return error.GuestCursorMismatch;
            var expected: Row = undefined;
            try in.readSliceEndian(f64, &expected, .little);
            const row = k.d[id * g.ROW ..][0..g.ROW];
            for (row, expected, 0..) |got, want, field| {
                if (@as(u64, @bitCast(got)) == @as(u64, @bitCast(want))) continue;
                report.bit_differences += 1;
                // scripts/guest_test.gd treats an unset FACE as equal and
                // allows small differences in math library functions.
                if (field == g.FACE and std.math.isNan(got) and std.math.isNan(want)) continue;
                if (@abs(got - want) / @max(1, @abs(want)) < 1e-9) continue;
                if (!@import("builtin").is_test)
                    std.debug.print("guest tick={d} id={d} field={s} expected={d} got={d}\n", .{ tick, id, std.meta.fieldNames(g.F)[field], want, got });
                return error.GuestRowMismatch;
            }
            if (tick == 1) {
                if (row[g.SX] != row[g.PX] or row[g.SZ] != row[g.PZ]) report.moved += 1;
                if (row[g.LEADER] >= 0) report.followers += 1;
                if (row[g.PTX] != 0 or row[g.PTZ] != 0) report.separated += 1;
            }
            if (tick == ticks) report.advanced += k.routes[id].at;
        }
    }
    if (in.bufferedLen() != 0) return error.InvalidGuestLength;
    return report;
}

test {
    _ = @import("guest_test.zig");
}
