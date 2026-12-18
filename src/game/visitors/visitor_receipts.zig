//! The inspector shows what this guest actually bought and why their
//! party booked a room. Later prices and new animals can't rewrite a stay.
const std = @import("std");
const codec = @import("visitor_codec.zig");
const Category = @import("../economy/finance.zig").Category;
const Allocator = std.mem.Allocator;

pub const Booking = struct {
    tourist: bool,
    happiness: f64,
    unseen: u16,
    wanted: [4]u64,
    tour_left: bool,
    price: u32,
    fair: u32,
    purse: u32,

    pub const Reasons = struct {
        enjoyed: u8,
        novelty: u8,
        safari: bool,
        penalty: u32,
        bargain: bool,
        nearby: bool,
        capped: bool,
        limited: bool,
        nights: u8,
    };

    pub fn reasons(b: Booking) Reasons {
        const price: f64 = @floatFromInt(b.price);
        const fair: f64 = @floatFromInt(@max(1, b.fair));
        const ratio = price / fair;
        const enjoyed: i64 = @intFromFloat(@round(2 * std.math.clamp((b.happiness - 0.55) / 0.45, 0, 1)));
        const novelty: i64 = if (b.unseen >= 3) 2 else if (b.unseen > 0) 1 else 0;
        const safari = novelty < 2 and b.tour_left;
        const penalty: i64 = @intFromFloat(@max(0, @round((ratio - 1) * 3)));
        const bargain = ratio <= 0.7;
        const wanted = 1 + enjoyed + novelty + @as(i64, @intFromBool(safari)) + @as(i64, @intFromBool(b.tourist)) + @as(i64, @intFromBool(bargain)) - penalty;
        const allowed: u64 = if (!b.tourist) 1 else @intCast(std.math.clamp(wanted, 1, 5));
        const affordable: u64 = if (b.price == 0) 5 else (@as(u64, b.purse) * 9 / 10) / b.price;
        return .{
            .enjoyed = @intCast(enjoyed),
            .novelty = @intCast(novelty),
            .safari = safari,
            .penalty = @intCast(@min(penalty, std.math.maxInt(u32))),
            .bargain = bargain,
            .nearby = !b.tourist and wanted > 1,
            .capped = b.tourist and wanted > 5,
            .limited = affordable < allowed,
            .nights = @intCast(@min(allowed, affordable)),
        };
    }
};

pub const Receipt = struct {
    food: u32 = 0,
    souvenirs: u32 = 0,
    tours: u32 = 0,
    museum: u32 = 0,
    resort: u32 = 0,
    booking: ?Booking = null,

    pub fn total(r: *const Receipt) u64 {
        return @as(u64, r.food) + r.souvenirs + r.tours + r.museum + r.resort;
    }
    fn empty(r: *const Receipt) bool {
        return r.booking == null and r.total() == 0;
    }
    pub fn charge(r: *Receipt, category: Category, amount: u32) void {
        const field = switch (category) {
            .food => &r.food,
            .souvenirs => &r.souvenirs,
            .tours => &r.tours,
            .museum => &r.museum,
            .resort => &r.resort,
            else => unreachable,
        };
        field.* += amount;
    }
};

pub const Ledger = struct {
    rows: std.ArrayList(Receipt) = .empty,

    pub fn deinit(self: *Ledger, a: Allocator) void {
        self.rows.deinit(a);
        self.* = .{};
    }
    pub fn grow(self: *Ledger, a: Allocator, n: usize) !void {
        const len = self.rows.items.len;
        if (len >= n) return;
        try self.rows.resize(a, n);
        @memset(self.rows.items[len..], .{});
    }
    pub fn clear(self: *Ledger, index: usize) void {
        if (index < self.rows.items.len) self.rows.items[index] = .{};
    }
    pub fn refundTour(self: *Ledger, index: usize, amount: u32) void {
        // A legacy save can contain a paid tour with no itemized receipt.
        if (index < self.rows.items.len) self.rows.items[index].tours -|= amount;
    }
    pub fn at(self: *const Ledger, index: usize) Receipt {
        return if (index < self.rows.items.len) self.rows.items[index] else .{};
    }

    pub fn write(self: *const Ledger, w: *std.Io.Writer) !void {
        var count: u32 = 0;
        for (self.rows.items) |*r| count += @intFromBool(!r.empty());
        if (count == 0) return;
        try w.writeAll("PAY1");
        try codec.put(w, count);
        for (self.rows.items, 0..) |*r, i| {
            if (r.empty()) continue;
            try codec.put(w, @as(u32, @intCast(i)));
            try codec.put(w, r.*);
        }
    }

    pub fn read(self: *Ledger, a: Allocator, r: *std.Io.Reader, active: []const bool, parties: []const @import("visitor_records.zig").Party, species: usize) !void {
        if (r.bufferedLen() < 4 or !std.mem.eql(u8, try r.peek(4), "PAY1")) return;
        r.toss(4);
        const n = try codec.take(u32, r);
        if (n == 0 or n > active.len) return error.InvalidGuestReceipt;
        try self.grow(a, active.len);
        var next: usize = 0;
        for (0..n) |_| {
            const i = try codec.take(u32, r);
            if (i < next or i >= active.len or !active[i]) return error.InvalidGuestReceipt;
            const row = try codec.take(Receipt, r);
            if (row.empty()) return error.InvalidGuestReceipt;
            self.rows.items[i] = row;
            next = i + 1;
        }
        for (parties) |*party| {
            for (party.members[0..party.size]) |member| {
                const row = &self.rows.items[member.handle.index];
                if (row.total() > member.spent) return error.InvalidGuestReceipt;
                const b = row.booking orelse continue;
                // The booker may be a wealthy tourist in a local party.
                // Keep the original quote even if the leader has since left.
                if (b.happiness < 0 or b.happiness > 1 or b.unseen > species or (party.tourist and !b.tourist) or b.purse > party.budget or b.reasons().nights == 0) return error.InvalidGuestReceipt;
                var count: usize = 0;
                for (b.wanted, 0..) |word, block| {
                    if (word == 0) continue;
                    if (block * 64 + 64 - @clz(word) > species) return error.InvalidGuestReceipt;
                    count += @popCount(word);
                }
                if (count != b.unseen) return error.InvalidGuestReceipt;
            }
        }
    }
};
