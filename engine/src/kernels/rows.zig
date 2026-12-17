//! Rows: the numbers of every entity of a kind, 64-bit, a fixed set of fields
//! a row (docs/perf-overhaul-plan.md, "Rows and the thin object"). An id is a
//! row's index: stable for the entity's life, reused after it is freed, and
//! the row is wiped when it is taken.
//!
//! A kind declares its fields once as an enum (`pub const F = enum(usize) {
//! X, Y, ... }`), keeps a `Table` in the World and offers `fields()` through
//! its class (`names(F)`), which a test compares with the GDScript constants
//! of the same names (`Native.fields_differ`).
const std = @import("std");
const check = @import("check.zig");
const gd = @import("storage.zig").host;

pub const Table = struct {
    data: gd.PackedFloat64Array, // slots * width numbers
    live: gd.PackedByteArray, // 1 where a row is taken
    width: usize,
    slots: usize,
    used: usize,
    free_from: usize, // no free slot below this

    pub fn init(self: *Table, width: usize) void {
        self.* = .{ .data = gd.PackedFloat64Array.init(), .live = gd.PackedByteArray.init(), .width = width, .slots = 0, .used = 0, .free_from = 0 };
    }
    pub fn deinit(self: *Table) void {
        self.data.deinit();
        self.live.deinit();
        self.slots = 0;
        self.used = 0;
        self.free_from = 0;
    }
    /// Every row let go (a new park).
    pub fn clear(self: *Table) void {
        const width = self.width;
        self.deinit();
        self.init(width);
    }

    /// A wiped row for a new entity: the lowest free id.
    pub fn add(self: *Table) usize {
        var i = self.free_from;
        if (self.slots > 0) {
            const held = self.live.items();
            while (i < self.slots and held[i] != 0) i += 1;
        }
        if (i >= self.slots) {
            i = self.slots;
            self.slots = if (self.slots == 0) 256 else self.slots * 2;
            self.data.resize(self.slots * self.width);
            self.live.resize(self.slots);
            @memset(self.data.itemsMut()[i * self.width ..], 0.0);
            @memset(self.live.itemsMut()[i..], 0);
        }
        @memset(self.data.itemsMut()[i * self.width .. (i + 1) * self.width], 0.0);
        self.live.itemsMut()[i] = 1;
        self.used += 1;
        self.free_from = i + 1;
        // Growth is where a short column would hide a bad row. The reads stay
        // out of ReleaseFast: items() talks to the engine.
        if (comptime std.debug.runtime_safety) {
            check.holds(self.live.items().len == self.slots, "live flags cover every row slot");
            check.holds(self.data.items().len == self.slots * self.width, "row columns are slots times width");
            check.holds(self.used <= self.slots, "used rows do not exceed slots");
        }
        return i;
    }
    pub fn remove(self: *Table, id: usize) void {
        if (id >= self.slots) return;
        const held = self.live.itemsMut();
        if (held[id] == 0) return;
        check.holds(self.used > 0, "removing a live row finds it counted");
        held[id] = 0;
        self.used -= 1;
        if (id < self.free_from) self.free_from = id;
    }
    pub inline fn isLive(self: *const Table, id: usize) bool {
        return id < self.slots and self.live.items()[id] != 0;
    }
    /// The row of `id`, or null if there is none.
    pub fn row(self: *Table, id: i64) ?[]f64 {
        if (id < 0) return null;
        const i: usize = @intCast(id);
        if (!self.isLive(i)) return null;
        const data = self.data.itemsMut();
        const start = i * self.width;
        check.holds(start + self.width <= data.len, "a row's fields sit inside the table");
        return data[start .. start + self.width];
    }
    /// All the numbers, to loop over: row `i` is at `i * width`, and is an
    /// entity's only where `taken()[i]` is not 0.
    pub inline fn all(self: *Table) []f64 {
        const data = self.data.itemsMut();
        if (comptime std.debug.runtime_safety) {
            check.holds(data.len == self.slots * self.width, "row columns are slots times width");
        }
        return data;
    }
    pub inline fn taken(self: *const Table) []const u8 {
        return self.live.items();
    }
};

/// The names of a field enum, joined by commas, for a class's `fields()`.
pub fn names(comptime F: type) []const u8 {
    comptime {
        var text: []const u8 = "";
        for (std.meta.fieldNames(F), 0..) |n, i| {
            if (i > 0) text = text ++ ",";
            text = text ++ n;
        }
        return text;
    }
}
