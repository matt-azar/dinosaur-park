//! The reserve's wildlife journal. Each completed day is immutable. Today's
//! counts are separate so a noon checkpoint can finish that day exactly once.
const std = @import("std");
const park = @import("park");
const Writer = std.Io.Writer;
const Reader = std.Io.Reader;
const alloc = park.storage.host.allocator;
const Batch = @import("../dinosaurs/dinos.zig").DinoBatch;
const ceiling = @import("../../../data/rules.zig").ceiling;

pub const goat = 256;
pub const pig = 257;
pub const kinds = 258;
pub const HistoryDays = 120;
pub const Week = 7;
pub const Cause = enum(u8) { killed, starved, thirst, old_age, other };
const Count = [kinds]u16;
const Causes = [std.meta.fieldNames(Cause).len]u16;
pub const Flow = struct {
    born: u16 = 0,
    trees: u32 = 0,
    causes: Causes = @splat(0),
    kills: Count = @splat(0),
    lost: Count = @splat(0),
    pub fn died(self: *const Flow) u32 {
        var n: u32 = 0;
        for (self.causes) |amount| n += amount;
        return n;
    }
    pub fn idle(self: *const Flow) bool {
        return self.born == 0 and self.trees == 0 and self.died() == 0;
    }
    fn valid(self: *const Flow, species: usize) bool {
        var taken: u32 = 0;
        var losses: u32 = 0;
        for (self.kills, self.lost, 0..) |hunter, victim, i| {
            if (i >= species and i < goat and (hunter != 0 or victim != 0)) return false;
            if (i >= goat and hunter != 0) return false;
            taken += hunter;
            losses += victim;
        }
        return taken == losses and taken <= self.causes[@backingInt(Cause.killed)];
    }
    pub fn add(self: *Flow, more: *const Flow) void {
        self.born +|= more.born;
        self.trees +|= more.trees;
        for (&self.causes, more.causes) |*dst, v| dst.* +|= v;
        for (&self.kills, more.kills) |*dst, v| dst.* +|= v;
        for (&self.lost, more.lost) |*dst, v| dst.* +|= v;
    }
};
pub const Row = struct {
    day: u64,
    herbivores: u16,
    carnivores: u16,
    eggs: u16,
    animals: Count = @splat(0),
    flow: Flow,
    pub fn livestock(self: *const Row) u32 {
        return @as(u32, self.animals[goat]) + self.animals[pig];
    }
    pub fn count(self: *const Row, line: usize) u32 {
        return switch (line) {
            0 => self.herbivores,
            1 => self.carnivores,
            kinds + 2 => self.flow.born,
            kinds + 3 => self.flow.died(),
            else => self.animals[line - 2],
        };
    }
    fn valid(self: *const Row, defs: []const @import("../../integration/catalog.zig").Species) bool {
        var herb: u32 = 0;
        var carn: u32 = 0;
        for (self.animals[0..goat], 0..) |n, i| {
            if (n == 0) continue;
            if (i >= defs.len) return false;
            if (defs[i].diet == .carnivore) carn += n else herb += n;
        }
        if (self.day == 0 or herb != self.herbivores or carn != self.carnivores or herb + carn + self.livestock() + self.eggs > ceiling) return false;
        return self.flow.valid(defs.len);
    }
};

pub const Ledger = struct {
    today: Flow = .{},
    history: std.ArrayList(Row) = .empty,

    pub fn active(self: *const Ledger) bool {
        return self.history.items.len > 0 or !self.today.idle();
    }
    pub fn deinit(self: *Ledger) void {
        self.history.deinit(alloc);
    }
    pub fn week(self: *const Ledger) Flow {
        var sum = self.today;
        const rows = self.history.items;
        for (rows[rows.len -| Week..]) |*row| sum.add(&row.flow);
        return sum;
    }
    pub fn validate(self: *const Ledger, defs: []const @import("../../integration/catalog.zig").Species, completed: u64) !void {
        if (!self.today.valid(defs.len)) return error.InvalidReserveRecord;
        var prev: ?u64 = null;
        for (self.history.items) |*row| {
            if (row.day > completed or (prev != null and row.day != prev.? + 1) or !row.valid(defs)) return error.InvalidReserveRecord;
            prev = row.day;
        }
    }
    pub fn finish(self: *Ledger, day: u64, census: anytype) !void {
        if (self.history.items.len == HistoryDays) _ = self.history.orderedRemove(0);
        var row = Row{ .day = day, .herbivores = census.herbivores, .carnivores = census.carnivores, .eggs = census.eggs, .flow = self.today };
        for (&row.animals, census.animals) |*dst, a| dst.* = a.living();
        try self.history.append(alloc, row);
        self.today = .{};
    }
    pub fn write(self: *const Ledger, out: *Writer) !void {
        if (!self.active()) return out.writeByte(0);
        const encode = @import("../dinosaurs/ecology.zig").encode;
        try out.writeByte(@intCast(1 + self.history.items.len));
        try encode(out, self.today);
        for (self.history.items) |*row| try encode(out, row.*);
    }
    pub fn read(self: *Ledger, in: *Reader) !void {
        const length = try in.takeByte();
        if (length == 0) return;
        const count = length - 1;
        if (count > HistoryDays) return error.InvalidReserveRecord;
        const decode = @import("../dinosaurs/ecology.zig").decode;
        try decode(in, &self.today);
        try self.history.ensureTotalCapacity(alloc, count);
        for (0..count) |_| {
            var row: Row = undefined;
            try decode(in, &row);
            self.history.appendAssumeCapacity(row);
        }
        if (!self.active()) return error.InvalidReserveRecord;
    }
};

pub fn birth(b: *Batch, count: usize) void {
    if (b.kernel.env.reserve) b.ecology.records.today.born +|= @intCast(count);
}
pub fn death(b: *Batch, cause: Cause) void {
    if (b.kernel.env.reserve) b.ecology.records.today.causes[@backingInt(cause)] +|= 1;
}
pub fn prey(b: *Batch, hunter: u8, lost: usize) void {
    if (!b.kernel.env.reserve) return;
    const flow = &b.ecology.records.today;
    if (flow.causes[@backingInt(Cause.killed)] < std.math.maxInt(u16)) {
        flow.kills[hunter] += 1;
        flow.lost[lost] += 1;
    }
    death(b, .killed);
}
pub fn natural(b: *Batch, d: *const park.animals.Dino) void {
    const cause: Cause = if (d.age > d.life) .old_age else if (d.thirst >= 1) .thirst else if (d.hunger >= 1) .starved else .other;
    death(b, cause);
}
