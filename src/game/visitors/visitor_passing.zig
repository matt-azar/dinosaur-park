//! The same shop is one opportunity as a party walks past its doors.
//! A small ordered list per interested party keeps the need and impulse
//! clocks independent, even after saving on the path.
const std = @import("std");
const records = @import("visitor_records.zig");
const codec = @import("visitor_codec.zig");
const buildings = @import("../buildings/building_records.zig");
const HZ = @import("../../integration/clock.zig").HZ;
const Allocator = std.mem.Allocator;
const List = std.ArrayList(Visit);

pub const need_delay = 20 * HZ;
pub const impulse_delay = 90 * HZ;
pub const floor = [_]f64{ 0.3, 0.25, 0.2 };

pub const Visit = struct {
    lot: u32,
    need_until: u64 = 0,
    impulse_until: u64 = 0,
    offered: u8 = 0, // 1 food, 2 drink, 3 restroom, 4 seat
    skipped: u8 = 0, // One bit for each of the first three.

    pub fn skip(self: *Visit, p: *records.Party, index: usize) void {
        const mask = @as(u8, 1) << @intCast(index);
        if (self.skipped & mask != 0 or p.passed[index] >= 4) return;
        self.skipped |= mask;
        p.passed[index] += 1;
        p.last_passed[index] = self.lot;
    }

    pub fn look(self: *Visit, now: u64) bool {
        if (now < self.need_until) return false;
        self.need_until = now + need_delay;
        self.offered = 0;
        return true;
    }

    pub fn roll(self: *Visit, now: u64) bool {
        if (now < self.impulse_until) return false;
        self.impulse_until = now + impulse_delay;
        return true;
    }
};

pub const History = struct {
    by_party: std.AutoHashMapUnmanaged(u32, List) = .empty,

    pub fn deinit(self: *History, a: Allocator) void {
        var it = self.by_party.valueIterator();
        while (it.next()) |list| list.deinit(a);
        self.by_party.deinit(a);
        self.* = .{};
    }

    pub fn forget(self: *History, a: Allocator, id: u32) void {
        if (self.by_party.fetchRemove(id)) |old| {
            var list = old.value;
            list.deinit(a);
        }
    }

    pub fn eraseLot(self: *History, parties: []records.Party, id: u32) void {
        if (self.by_party.count() == 0) return;
        for (parties) |*p| {
            const list = self.by_party.getPtr(p.id) orelse continue;
            for (list.items, 0..) |v, i| {
                if (v.lot != id) continue;
                for (0..floor.len) |k| {
                    if (v.skipped & (@as(u8, 1) << @intCast(k)) != 0) p.passed[k] -|= 1;
                    if (p.last_passed[k] == id) p.last_passed[k] = 0;
                }
                _ = list.orderedRemove(i);
                break;
            }
        }
    }

    /// Forget skipped offers once someone is comfortable again. Only trim
    /// the list on the next decision, never by polling a whole park.
    pub fn trim(self: *History, p: *records.Party, now: u64, levels: [3]f64) void {
        var keep: u8 = 0;
        for (levels, floor, 0..) |x, low, i| {
            if (x > low) {
                keep |= @as(u8, 1) << @intCast(i);
            } else {
                p.passed[i] = 0;
                p.last_passed[i] = 0;
            }
        }
        const list = self.by_party.getPtr(p.id) orelse return;
        var dst: usize = 0;
        for (list.items) |v| {
            if (v.need_until <= now and v.impulse_until <= now and v.skipped & keep == 0) continue;
            list.items[dst] = v;
            list.items[dst].skipped &= keep;
            dst += 1;
        }
        list.shrinkRetainingCapacity(dst);
    }

    pub fn at(self: *History, a: Allocator, id: u32, lot: u32) !*Visit {
        const entry = try self.by_party.getOrPut(a, id);
        const list = entry.value_ptr;
        if (!entry.found_existing) list.* = .empty;
        var i: usize = 0;
        while (i < list.items.len and list.items[i].lot < lot) i += 1;
        if (i == list.items.len or list.items[i].lot != lot) try list.insert(a, i, .{ .lot = lot });
        return &list.items[i];
    }

    pub fn write(self: *const History, w: *std.Io.Writer, parties: []const records.Party) !void {
        var count: u16 = 0;
        var it = self.by_party.valueIterator();
        while (it.next()) |list| count += @intFromBool(list.items.len > 0);
        if (count == 0) return;
        try w.writeAll("PAS1");
        try codec.put(w, count);
        for (parties) |*p| {
            const list = self.by_party.get(p.id) orelse continue;
            if (list.items.len == 0) continue;
            try codec.put(w, p.id);
            try codec.put(w, @as(u16, @intCast(list.items.len)));
            for (list.items) |row| try codec.put(w, row);
        }
    }

    pub fn read(self: *History, a: Allocator, r: *std.Io.Reader, parties: []const records.Party, table: *const buildings.Table, now: u64) !void {
        if (r.bufferedLen() < 4 or !std.mem.eql(u8, try r.peek(4), "PAS1")) return;
        r.toss(4);
        const count = try codec.take(u16, r);
        if (count == 0 or count > parties.len) return error.InvalidPassingHistory;
        var next: usize = 0;
        for (0..count) |_| {
            const id = try codec.take(u32, r);
            const n = try codec.take(u16, r);
            while (next < parties.len and parties[next].id < id) next += 1;
            if (next == parties.len or parties[next].id != id or n == 0 or n > table.rows.items.len) return error.InvalidPassingHistory;
            const p = &parties[next];
            next += 1;
            const entry = try self.by_party.getOrPut(a, id);
            const list = entry.value_ptr;
            list.* = .empty;
            var skipped: [3]u16 = @splat(0);
            for (0..n) |i| {
                const row = try codec.take(Visit, r);
                if (table.get(row.lot) == null or (i != 0 and row.lot <= list.items[i - 1].lot) or
                    row.offered > 4 or row.skipped > 7 or row.need_until < p.joined +| need_delay or row.need_until > now +| need_delay or
                    (row.impulse_until != 0 and (row.impulse_until < p.joined +| impulse_delay or row.impulse_until > now +| impulse_delay)))
                    return error.InvalidPassingHistory;
                for (&skipped, 0..) |*total, k| {
                    total.* += @intFromBool(row.skipped & (@as(u8, 1) << @intCast(k)) != 0);
                    if (total.* > @min(4, p.passed[k])) return error.InvalidPassingHistory;
                }
                try list.append(a, row);
            }
        }
    }
};
