//! Measurements outlive a routing graph rebuild. A changed line can
//! reuse seat and queue data at a stop, but only a matching pair of
//! consecutive stops can reuse a measured journey time.
const std = @import("std");
const codec = @import("visitor_codec.zig");
const HZ = @import("../../integration/clock.zig").HZ;
const capacity = @import("../vehicles/bus_doors.zig").capacity;
const limit = @import("../buildings/building_records.zig").limit * 2;
const Allocator = std.mem.Allocator;
const Line = @import("../vehicles/bus_map.zig").Line;
const Sample = struct {
    line: u32,
    stop: u32,
    next: u32 = 0,
    seconds: f64 = 0,
    free: f64 = capacity * 0.5,
    waited: f64 = 0,

    fn before(row: Sample, line: u32, stop: u32) bool {
        return row.line < line or (row.line == line and row.stop < stop);
    }
};
const Departure = struct { lot: u32, slot: u8, line: u32, stop: u32, next: u32, tick: u64 };

fn blend(previous: f64, seen: f64) f64 {
    return previous + 0.25 * (seen - previous);
}
fn baseline(line: Line, i: usize) f64 {
    return (if (i + 1 == line.stops.len) line.lap else line.times[i + 1]) - line.times[i];
}

pub const History = struct {
    samples: std.ArrayList(Sample) = .empty,
    last: std.ArrayList(Departure) = .empty,

    pub fn deinit(self: *History, a: Allocator) void {
        self.samples.deinit(a);
        self.last.deinit(a);
        self.* = .{};
    }
    fn lower(self: *const History, line: u32, stop: u32) usize {
        var lo: usize = 0;
        var hi = self.samples.items.len;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            if (self.samples.items[mid].before(line, stop)) lo = mid + 1 else hi = mid;
        }
        return lo;
    }
    fn get(self: *const History, line: u32, stop: u32) ?*const Sample {
        const i = self.lower(line, stop);
        if (i == self.samples.items.len) return null;
        const row = &self.samples.items[i];
        return if (row.line == line and row.stop == stop) row else null;
    }
    fn sample(self: *History, a: Allocator, line: u32, stop: u32) ?*Sample {
        var i = self.lower(line, stop);
        if (i < self.samples.items.len) {
            const row = &self.samples.items[i];
            if (row.line == line and row.stop == stop) return row;
        }
        // Learning is advisory. Large parks can replace estimates for old,
        // demolished stops without retaining an unbounded history.
        if (self.samples.items.len == limit) {
            _ = self.samples.orderedRemove(0);
            i -|= 1;
        }
        self.samples.insert(a, i, .{ .line = line, .stop = stop }) catch return null;
        return &self.samples.items[i];
    }
    pub fn room(self: *History, a: Allocator, line: u32, stop: u32, free: u16) void {
        const row = self.sample(a, line, stop) orelse return;
        row.free = blend(row.free, @floatFromInt(@min(capacity, free)));
    }
    pub fn learnWait(self: *History, a: Allocator, line: Line, stop: u32, seconds: f64) void {
        const first = self.gap(line) * 0.5;
        const row = self.sample(a, line.id, stop) orelse return;
        row.waited = blend(if (row.waited > 0) row.waited else first, seconds);
    }
    pub fn depart(self: *History, a: Allocator, lot: u32, slot: u8, line: Line, from: u32, next: u32, tick: u64) void {
        if (from == 0 or next == 0 or line.next(from) != next) return;
        const current = Departure{ .lot = lot, .slot = slot, .line = line.id, .stop = from, .next = next, .tick = tick };
        for (self.last.items) |*saved| {
            if (saved.lot != lot or saved.slot != slot) continue;
            const old = saved.*;
            saved.* = current;
            if (old.line != line.id or old.next != from or old.tick >= tick or line.next(old.stop) != from) return;
            const index = line.index(old.stop) orelse return;
            const seconds = @as(f64, @floatFromInt(tick - old.tick)) / HZ;
            // Ignore a trip interrupted by an overnight stay at the depot.
            if (seconds > 480) return;
            const row = self.sample(a, line.id, old.stop) orelse return;
            row.seconds = blend(if (row.next == from) row.seconds else baseline(line, index), seconds);
            row.next = from;
            return;
        }
        if (self.last.items.len == limit) _ = self.last.orderedRemove(0);
        self.last.append(a, current) catch return;
    }
    pub fn forget(self: *History, lot: u32, slot: u8) void {
        for (self.last.items, 0..) |row, i| if (row.lot == lot and row.slot == slot) {
            _ = self.last.orderedRemove(i);
            break;
        };
    }
    pub fn duration(self: *const History, line: Line, from: usize, to: usize) f64 {
        const first = self.lower(line.id, 0);
        if (first == self.samples.items.len or self.samples.items[first].line != line.id)
            return line.times[to] - line.times[from] + (if (to <= from) line.lap else 0);
        var seconds: f64 = 0;
        var i = from;
        while (true) {
            const next = (i + 1) % line.stops.len;
            const row = self.get(line.id, line.stops[i]);
            seconds += if (row != null and row.?.next == line.stops[next]) row.?.seconds else baseline(line, i);
            if (next == to) return seconds;
            i = next;
        }
    }
    pub fn gap(self: *const History, line: Line) f64 {
        return self.duration(line, 0, 0) / @as(f64, @floatFromInt(line.buses));
    }
    pub fn wait(self: *const History, line: Line, stop: u32, ahead: usize) f64 {
        const row = self.get(line.id, stop);
        const seats = if (row) |r| @max(2, r.free) else capacity * 0.5;
        const batches = @floor(@as(f64, @floatFromInt(ahead)) / seats);
        return @max(self.gap(line) * (0.5 + batches), if (row) |r| r.waited else 0);
    }
    pub fn write(self: *const History, w: *std.Io.Writer) !void {
        if (self.samples.items.len == 0 and self.last.items.len == 0) return;
        try w.writeAll("BUS1");
        try codec.put(w, @as(u16, @intCast(self.samples.items.len)));
        for (self.samples.items) |row| try codec.put(w, row);
        try codec.put(w, @as(u16, @intCast(self.last.items.len)));
        for (self.last.items) |row| try codec.put(w, row);
    }
    pub fn read(self: *History, a: Allocator, r: *std.Io.Reader, now: u64, after: u32) !void {
        if (r.bufferedLen() < 4 or !std.mem.eql(u8, try r.peek(4), "BUS1")) return;
        r.toss(4);
        const n = try codec.take(u16, r);
        if (n > limit) return error.InvalidBusMeasurements;
        for (0..n) |i| {
            const row = try codec.take(Sample, r);
            if (row.line == 0 or row.stop == 0 or row.line >= after or row.stop >= after or row.next >= after or row.stop == row.next or row.free < 0 or row.free > capacity or row.waited < 0 or row.waited > 86400 or row.seconds < 0 or row.seconds > 86400 or (row.next == 0) != (row.seconds == 0) or (i != 0 and !self.samples.items[i - 1].before(row.line, row.stop))) return error.InvalidBusMeasurements;
            try self.samples.append(a, row);
        }
        const m = try codec.take(u16, r);
        if (m > limit or (m == 0 and n == 0)) return error.InvalidBusMeasurements;
        var seen = std.AutoHashMapUnmanaged(u64, void).empty;
        defer seen.deinit(a);
        for (0..m) |_| {
            const d = try codec.take(Departure, r);
            if (d.lot == 0 or d.line == 0 or d.stop == 0 or d.next == 0 or d.lot >= after or d.line >= after or d.stop >= after or d.next >= after or d.stop == d.next or d.tick > now) return error.InvalidBusMeasurements;
            const key = (@as(u64, d.lot) << 8) | d.slot;
            if ((try seen.getOrPut(a, key)).found_existing) return error.InvalidBusMeasurements;
            try self.last.append(a, d);
        }
    }
};
