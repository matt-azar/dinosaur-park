//! Visitor.species_seen and favorite_species. Each visible animal adds
//! time to its species. The first species wins a tie for longest watched.
const std = @import("std");
const records = @import("visitor_records.zig");
const codec = @import("visitor_codec.zig");
const Allocator = std.mem.Allocator;
const Glance = struct {
    species: u8,
    seconds: [records.max_party]u32 = @splat(0),
};
const List = std.ArrayList(Glance);
const threshold = 5;

fn bit(i: usize) u8 {
    return @as(u8, 1) << @intCast(i);
}

/// A sparse list per party, in first-sighting order. Keep a separate
/// duration for each member without allocating a full guest/species table.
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

    pub fn detached(self: *History, a: Allocator, p: *records.Party, index: usize) void {
        const list = self.by_party.getPtr(p.id) orelse return;
        var dst: usize = 0;
        for (list.items) |*v| {
            std.mem.copyForwards(u32, v.seconds[index .. p.size - 1], v.seconds[index + 1 .. p.size]);
            v.seconds[p.size - 1] = 0;
            const longest = std.mem.max(u32, &v.seconds);
            if (longest <= threshold) p.seen[v.species / 64] &= ~(@as(u64, 1) << @intCast(v.species % 64));
            if (longest == 0) continue;
            list.items[dst] = v.*;
            dst += 1;
        }
        list.shrinkRetainingCapacity(dst);
        if (dst == 0) self.forget(a, p.id);
    }

    pub fn favorite(self: *const History, p: *const records.Party, index: usize) ?u8 {
        const list = self.by_party.get(p.id) orelse return null;
        var picked: ?u8 = null;
        var longest: u32 = threshold;
        for (list.items) |v| {
            if (v.seconds[index] <= longest) continue;
            longest = v.seconds[index];
            picked = v.species;
        }
        return picked;
    }

    pub fn seen(self: *const History, p: *const records.Party, index: usize, species: u16) bool {
        if (species >= 256 or !p.hasSeen(species)) return false;
        // Older parks have only the shared set. Preserve that knowledge
        // without inventing a favorite when nothing has been timed.
        const list = self.by_party.get(p.id) orelse return true;
        for (list.items) |v| if (v.species == species) return v.seconds[index] > threshold;
        return true;
    }

    pub fn count(self: *const History, p: *const records.Party, index: usize) u16 {
        var n = p.observed();
        const list = self.by_party.get(p.id) orelse return n;
        for (list.items) |v| {
            if (p.hasSeen(v.species) and v.seconds[index] <= threshold) n -= 1;
        }
        return n;
    }

    pub fn observe(self: *History, a: Allocator, p: *records.Party, species: u16, seconds: u8) !bool {
        if (species >= 256) return false;
        const known = p.hasSeen(species);
        _ = try self.credit(a, p, species, seconds, bit(p.size) - 1);
        return !known and p.hasSeen(species);
    }

    /// Return the mask of visitors who crossed the five-second threshold
    /// on this update. Only those learners receive the novelty bonus.
    pub fn credit(self: *History, a: Allocator, p: *records.Party, species: u16, seconds: u8, members: u8) !u8 {
        if (species >= 256 or seconds == 0 or members & (bit(p.size) - 1) == 0) return 0;
        const result = try self.by_party.getOrPut(a, p.id);
        const list = result.value_ptr;
        if (!result.found_existing) list.* = .empty;
        const row = for (list.items) |*v| {
            if (v.species == species) break v;
        } else blk: {
            errdefer if (list.items.len == 0) self.forget(a, p.id);
            const v = try list.addOne(a);
            v.* = .{ .species = @intCast(species) };
            if (p.hasSeen(species)) @memset(v.seconds[0..p.size], threshold + 1);
            break :blk v;
        };
        var fresh: u8 = 0;
        for (row.seconds[0..p.size], 0..) |*total, i| {
            if (members & bit(i) == 0) continue;
            const before = total.*;
            total.* +|= seconds;
            if (before <= threshold and total.* > threshold) fresh |= bit(i);
        }
        if (fresh != 0) _ = @import("visitor_viewing.zig").mark(&p.seen, species);
        return fresh;
    }

    // Optional VIS1 section before WET1. Write in active party order,
    // independent of hash order. Omit inactive party members.
    pub fn write(self: *const History, w: *std.Io.Writer, parties: []const records.Party) !void {
        if (self.by_party.count() == 0) return;
        try w.writeAll("OBS1");
        try codec.put(w, @as(u16, @intCast(self.by_party.count())));
        for (parties) |*p| {
            const list = self.by_party.get(p.id) orelse continue;
            try codec.put(w, p.id);
            try codec.put(w, @as(u16, @intCast(list.items.len)));
            for (list.items) |row| {
                try w.writeByte(row.species);
                for (row.seconds[0..p.size]) |sec| try codec.put(w, sec);
            }
        }
    }

    pub fn read(self: *History, a: Allocator, r: *std.Io.Reader, parties: []const records.Party, species: usize) !void {
        if (r.bufferedLen() < 4 or !std.mem.eql(u8, try r.peek(4), "OBS1")) return;
        r.toss(4);
        const total = try codec.take(u16, r);
        if (total == 0 or total > parties.len) return error.InvalidSightings;
        var next: usize = 0;
        for (0..total) |_| {
            const id = try codec.take(u32, r);
            const n = try codec.take(u16, r);
            while (next < parties.len and parties[next].id < id) next += 1;
            if (next == parties.len or parties[next].id != id or n == 0 or n > @min(256, species)) return error.InvalidSightings;
            const p = &parties[next];
            next += 1;
            const result = try self.by_party.getOrPut(a, id);
            const list = result.value_ptr;
            list.* = .empty;
            var loaded: [4]u64 = @splat(0);
            for (0..n) |_| {
                var row = Glance{ .species = try r.takeByte() };
                if (row.species >= species or !@import("visitor_viewing.zig").mark(&loaded, row.species)) return error.InvalidSightings;
                for (row.seconds[0..p.size]) |*sec| sec.* = try codec.take(u32, r);
                const longest = std.mem.max(u32, &row.seconds);
                if (longest == 0 or (longest > threshold) != p.hasSeen(row.species)) return error.InvalidSightings;
                try list.append(a, row);
            }
        }
    }
};

test "open-operate unfinished sightings reject unknown, inconsistent, duplicate or mistimed observations" {
    const t = std.testing;
    var parties = [_]records.Party{
        .{ .id = 1, .kind = .alone, .tourist = false, .joined = 0, .through = 10, .entrance = 1, .purse = 0, .budget = 0, .size = 1 },
        .{ .id = 3, .kind = .alone, .tourist = false, .joined = 0, .through = 10, .entrance = 1, .purse = 0, .budget = 0, .size = 1 },
    };
    var pending = History{};
    defer pending.deinit(t.allocator);
    try t.expect(!try pending.observe(t.allocator, &parties[1], 0, 1));
    try t.expect(!try pending.observe(t.allocator, &parties[0], 1, 5));
    try t.expect(!try pending.observe(t.allocator, &parties[0], 0, 2));
    var storage: [64]u8 = undefined;
    var writer = std.Io.Writer.fixed(&storage);
    try pending.write(&writer, &parties);
    try writer.writeAll("WET1");
    const saved = writer.buffered();
    try t.expectEqual(37, saved.len);
    for ([_]struct { usize, u8 }{ .{ 6, 2 }, .{ 22, 1 }, .{ 12, 3 }, .{ 17, 1 }, .{ 13, 0 }, .{ 18, 6 }, .{ 10, 0 }, .{ 4, 0 } }) |change| {
        const index, const bad = change;
        const before = saved[index];
        saved[index] = bad;
        var decoded = History{};
        defer decoded.deinit(t.allocator);
        var reader = std.Io.Reader.fixed(saved);
        try t.expectError(error.InvalidSightings, decoded.read(t.allocator, &reader, &parties, 3));
        saved[index] = before;
    }
    var empty = History{};
    defer empty.deinit(t.allocator);
    var older = std.Io.Reader.fixed("WET1");
    try empty.read(t.allocator, &older, &parties, 3);
    try t.expectEqual(4, older.bufferedLen());
    var reader = std.Io.Reader.fixed(saved);
    try empty.read(t.allocator, &reader, &parties, 3);
    try t.expectEqual(4, reader.bufferedLen());
    try t.expect(try empty.observe(t.allocator, &parties[0], 1, 1));
    var already = History{};
    defer already.deinit(t.allocator);
    reader = std.Io.Reader.fixed(saved);
    try t.expectError(error.InvalidSightings, already.read(t.allocator, &reader, &parties, 3));
}
