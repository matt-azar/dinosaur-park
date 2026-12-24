//! The most recent player-facing notifications survive a save, independently
//! of whether a renderer, script or event writer drained the transient queue.
const std = @import("std");
const Kind = @import("events.zig").Kind;
const Event = @import("events.zig").Event;
const Handle = @import("entities.zig").Handle;
const codec = @import("../visitors/visitor_codec.zig");
const Text = []const u8;

pub const capacity = 200; // Game.NOTICES_KEPT
pub const Severity = enum { info, good, warning, alert };
pub const Style = struct {
    level: Severity = .info,
    minor: bool = false,
};

fn same(a: Text, b: Text) bool {
    return std.mem.eql(u8, a, b);
}

fn storyStyle(detail: Text) ?Style {
    if (same(detail, "kitchen_rebate")) return .{ .minor = true };
    if (same(detail, "incoming") or same(detail, "wrecked") or same(detail, "beaten")) return .{ .level = .alert };
    if (same(detail, "escaped") or same(detail, "slowing") or same(detail, "retreat") or same(detail, "harmed")) return .{ .level = .warning };
    if (same(detail, "gone") or same(detail, "down")) return .{ .level = .good };
    return null;
}

/// Keep staff resolutions in the list without turning a routine patrol,
/// handover, meal or guest step into an alert.
pub fn style(kind: Kind, detail: Text) ?Style {
    return switch (kind) {
        .rain_shower => .{ .minor = true },
        .litter => if (same(detail, "build_hut") or same(detail, "hire_cleaners") or same(detail, "more_huts")) .{ .level = .warning } else null,
        .overdrawn, .death, .fence_broken, .animal_sick, .theft, .emergency, .survival_death, .scenario_lost, .expired => .{ .level = .alert },
        // A medical call has its own detailed notice. Automatic ranger
        // requests and press coverage repeat incidents already reported.
        .urgent => .{ .level = .warning, .minor = !same(detail, "security") },
        .headline => .{ .minor = same(detail, "death") or same(detail, "mauled") or same(detail, "loose") or same(detail, "loose_carnivore") or same(detail, "giant") },
        .fossil_lab_needed, .rejected, .hatch_failed, .trip_blocked, .fence_damaged, .breakdown, .storm_warning, .storm_started, .lightning, .park_closed, .tour_refunded, .survival_hurt, .animal_fled => .{ .level = .warning },
        .fossils_sold, .completed, .dig_returned, .fossils_found, .genome_ready, .genome_complete, .study_completed, .project_completed, .price_studied, .hatchling_released, .park_opened, .objective, .scenario_won, .wildlife_released, .survival_respawn => .{ .level = .good },
        .work_done => if (same(detail, "repair") or same(detail, "mend") or same(detail, "medical") or same(detail, "rescue") or same(detail, "care") or same(detail, "security") or same(detail, "spay") or same(detail, "settle") or same(detail, "collect")) .{ .level = .good, .minor = true } else null,
        // Births are listed in Notifications only (Matt, 2026-12-22).
        .hatched, .hatchling_ready, .nest_hatched => .{ .level = .good, .minor = true },
        .rescued, .sterilized, .theft_prevented, .storm_passed, .contracted => .{ .level = .good, .minor = true },
        .dispatched, .escorted, .fossil_decoded, .requested, .feeder_changed, .nest_moved, .wildlife_moved, .spay_requested, .nest_laid => .{ .minor = true },
        .building_started, .demolished, .relocated, .incubating, .dig_started, .study_started, .project_started, .repaid, .borrowed, .granted, .sold, .staff_changed, .day, .season, .journal, .campaign_ended, .marketing => .{},
        .story => storyStyle(detail),
        .removed => if (same(detail, "gone_in_the_night")) .{ .level = .alert } else null,
        else => null,
    };
}

pub const Entry = struct {
    tick: u64,
    kind: Kind,
    subject: ?Handle = null,
    value: i64 = 0,
    size: u8 = 0,
    text: [96]u8 = @splat(0),
    history_only: bool = false,

    // LOG1 permits at most 96 detail bytes. Use the spare high bit to
    // preserve whether a crew was available when the incident happened.
    // Existing records are unchanged. Pre-flag readers reject marked
    // lengths as InvalidParkLog before reading any detail bytes.
    const handled_bit: u8 = 0x80;
    const fields = .{ "tick", "kind", "subject", "value" };

    comptime {
        if (@typeInfo(@FieldType(Entry, "text")).array.len >= handled_bit)
            @compileError("LOG1 detail length overlaps the history flag");
    }

    fn sizeAndFlag(e: *const Entry) u8 {
        return if (e.history_only) e.size | handled_bit else e.size;
    }

    pub fn detail(e: *const Entry) Text {
        return e.text[0..e.size];
    }
    pub fn display(e: *const Entry) Style {
        if (e.kind == .campaign_ended and e.value > 0) return .{ .level = .warning };
        var appearance = style(e.kind, e.detail()).?;
        if (e.history_only or e.kind == .rejected or e.kind == .building_started) appearance.minor = true;
        return appearance;
    }
    fn copy(event: Event) Entry {
        var result = Entry{ .tick = event.tick, .kind = event.kind, .subject = event.subject, .value = event.value, .history_only = event.history_only };
        var n = @min(result.text.len, event.detail.len);
        while (n > 0 and !std.unicode.utf8ValidateSlice(event.detail[0..n])) n -= 1;
        result.size = @intCast(n);
        for (event.detail[0..n], 0..) |ch, i| result.text[i] = if (std.ascii.isControl(ch)) ' ' else ch;
        return result;
    }
    fn write(e: *const Entry, w: *std.Io.Writer) !void {
        inline for (fields) |field| try codec.put(w, @field(e, field));
        try w.writeByte(e.sizeAndFlag());
        try w.writeAll(e.detail());
    }
    fn take(r: *std.Io.Reader, earliest: u64, now: u64) !Entry {
        var e = Entry{ .tick = undefined, .kind = undefined };
        inline for (fields) |field| @field(e, field) = try codec.take(@FieldType(Entry, field), r);
        const size_and_flag = try r.takeByte();
        e.history_only = size_and_flag & handled_bit != 0;
        e.size = size_and_flag & ~handled_bit;
        if (e.tick < earliest or e.tick > now or e.size > e.text.len) return error.InvalidParkLog;
        if (e.subject) |h| if (h.generation == 0) return error.InvalidParkLog;
        @memcpy(e.text[0..e.size], try r.take(e.size));
        if (!std.unicode.utf8ValidateSlice(e.detail()) or style(e.kind, e.detail()) == null) return error.InvalidParkLog;
        for (e.detail()) |ch| if (std.ascii.isControl(ch)) return error.InvalidParkLog;
        return e;
    }
};

pub const Log = struct {
    rows: [capacity]Entry = undefined,
    total: u64 = 0,
    unread: u8 = 0,
    read_at: u64 = 0,
    litter_tick: ?u64 = null,

    pub fn count(self: *const Log) usize {
        return @intCast(@min(capacity, self.total));
    }
    pub fn clear(self: *Log) void {
        self.total = 0;
        self.litter_tick = null;
        self.read();
    }
    pub fn read(self: *Log) void {
        self.read_at = self.total;
        self.unread = 0;
    }

    /// Serial numbers survive wrap, save/load and new arrivals between a
    /// pointer-down and pointer-up. Zero never names a real message.
    pub fn find(self: *const Log, serial: u64) ?*const Entry {
        if (serial == 0 or serial > self.total or self.total - serial >= capacity) return null;
        return &self.rows[@intCast((serial - 1) % capacity)];
    }

    pub fn record(self: *Log, event: Event) void {
        _ = style(event.kind, event.detail) orelse return;
        if (event.kind == .urgent and same(event.detail, "medical")) return;
        if (event.kind == .litter) self.litter_tick = event.tick;
        const slot = &self.rows[@intCast(self.total % capacity)];
        if (self.total - self.read_at >= capacity and !slot.display().minor) self.unread -= 1;
        slot.* = Entry.copy(event);
        self.total += 1;
        if (!slot.display().minor) self.unread += 1;
    }
    pub fn write(self: *const Log, w: *std.Io.Writer) !void {
        if (self.total == 0) return;
        try codec.put(w, self.total);
        try codec.put(w, @as(u8, @intCast(@min(capacity, self.total - self.read_at))));
        const offset = self.total - self.count();
        var has_litter = false;
        for (0..self.count()) |i| {
            const item = self.find(offset + i + 1).?;
            has_litter = has_litter or item.kind == .litter;
            try item.write(w);
        }
        // Ordinarily the ring itself remembers today's warning. Only a
        // very busy park can evict it before the next daily check.
        if (!has_litter) if (self.litter_tick) |tick| {
            try w.writeAll("LIT1");
            try codec.put(w, tick);
        };
    }
    pub fn restore(bytes: Text, now: u64) !Log {
        if (bytes.len == 0) return .{};
        var r = std.Io.Reader.fixed(bytes);
        var log = Log{ .total = try codec.take(u64, &r) };
        const recent = try r.takeByte();
        if (log.total == 0 or log.total > std.math.maxInt(i64) or recent > log.count()) return error.InvalidParkLog;
        log.read_at = log.total - recent;
        const offset = log.total - log.count();
        var last: u64 = 0;
        for (0..log.count()) |i| {
            const row = try Entry.take(&r, last, now);
            log.rows[@intCast((offset + i) % capacity)] = row;
            if (offset + i >= log.read_at and !row.display().minor) log.unread += 1;
            if (row.kind == .litter) log.litter_tick = row.tick;
            last = row.tick;
        }
        if (r.bufferedLen() == 12 and offset != 0 and log.litter_tick == null) {
            if (!same(try r.take(4), "LIT1")) return error.InvalidParkLog;
            const warning = try codec.take(u64, &r);
            if (warning > log.find(offset + 1).?.tick) return error.InvalidParkLog;
            log.litter_tick = warning;
        }
        if (r.bufferedLen() != 0) return error.InvalidParkLog;
        return log;
    }
};

test "the notice ring owns its content, tracks unread through wrap and survives a drain" {
    const t = std.testing;
    var stream = @import("events.zig").Stream{};
    const log = &stream.log;
    stream.emit(.{ .kind = .applied, .tick = 0 });
    try t.expectEqual(0, log.count());
    for (0..capacity + 23) |tick| {
        var id = "food_stand".*;
        stream.emit(.{ .kind = .breakdown, .tick = tick, .detail = &id, .value = 10 });
        id[0] = 'H';
    }
    stream.clear();
    try t.expectEqual(capacity, log.count());
    try t.expectEqual(capacity, log.unread);
    try t.expect(log.find(23) == null);
    try t.expectEqualStrings("food_stand", log.find(24).?.detail());
    log.read();
    stream.emit(.{ .kind = .emergency, .tick = 400, .subject = .{ .kind = .guest, .index = 12, .generation = 3 }, .value = 44, .detail = "fall" });
    stream.emit(.{ .kind = .urgent, .tick = 400, .value = 44, .detail = "medical" });
    stream.emit(.{ .kind = .rescued, .tick = 402, .detail = "medic" });
    try t.expectEqual(1, log.unread);
    var out = std.Io.Writer.Allocating.init(t.allocator);
    defer out.deinit();
    try log.write(&out.writer);
    var restored = try Log.restore(out.written(), 403);
    try t.expectEqual(log.total, restored.total);
    try t.expectEqual(1, restored.unread);
    try t.expectEqualDeep(log.find(log.total - 1).?.*, restored.find(restored.total - 1).?.*);
    try t.expectError(error.InvalidParkLog, Log.restore(out.written(), 401));
    for (0..capacity) |i| restored.record(.{ .kind = .work_done, .tick = 403 + i, .detail = "repair" });
    try t.expectEqual(0, restored.unread);
}

test "notice ring keeps handled incidents quiet across checkpoints, reads and wrap" {
    const t = std.testing;
    var log = Log{};
    const detail: [96]u8 = @splat('x');
    log.record(.{ .kind = .breakdown, .tick = 0, .detail = &detail, .value = 17 });
    var out = std.Io.Writer.Allocating.init(t.allocator);
    defer out.deinit();
    try log.write(&out.writer);
    const size_index = out.written().len - detail.len - 1;
    try t.expectEqual(96, out.written()[size_index]);
    const legacy = try Log.restore(out.written(), 0);
    try t.expectEqual(1, legacy.unread);
    try t.expect(!legacy.find(1).?.history_only);

    for (1..capacity) |tick| log.record(.{ .kind = .breakdown, .history_only = true, .tick = tick, .detail = &detail, .value = 17 });
    try t.expectEqual(1, log.unread);
    log.record(.{ .kind = .emergency, .history_only = true, .tick = capacity, .detail = "fall" });
    try t.expectEqual(0, log.unread);
    log.record(.{ .kind = .building_started, .tick = capacity });
    log.record(.{ .kind = .rejected, .tick = capacity });
    try t.expectEqual(0, log.unread);
    log.record(.{ .kind = .fence_broken, .tick = capacity });
    try t.expectEqual(1, log.unread);
    out.clearRetainingCapacity();
    try log.write(&out.writer);
    try t.expect(out.written()[size_index] > detail.len);
    var after = try Log.restore(out.written(), capacity);
    try t.expectEqual(1, after.unread);
    try t.expectEqualDeep(log.find(5).?.*, after.find(5).?.*);
    var copy = std.Io.Writer.Allocating.init(t.allocator);
    defer copy.deinit();
    try after.write(&copy.writer);
    try t.expectEqualSlices(u8, out.written(), copy.written());
    for (0..capacity) |i| after.record(.{ .kind = .lightning, .tick = capacity + i, .history_only = true });
    try t.expectEqual(0, after.unread);
    after.read();
    for (0..capacity + 1) |i| after.record(.{ .kind = .storm_warning, .tick = 2 * capacity + i, .history_only = true });
    try t.expectEqual(0, after.unread);
    out.written()[size_index] = 0xff;
    try t.expectError(error.InvalidParkLog, Log.restore(out.written(), capacity));
}

test "LOG1 keeps UTF-8 and rejects unstyled notices and invalid handles" {
    const t = std.testing;
    const fixture = "\x01\x00\x00\x00\x00\x00\x00\x00\x01" ++
        "\x09\x00\x00\x00\x00\x00\x00\x00\x07\x01" ++
        "\x02\x0b\x00\x00\x00\x03\x00\x00\x00" ++
        "\x2a\x00\x00\x00\x00\x00\x00\x00\x85café";
    var log: Log = .{};
    log.record(.{
        .kind = .borrowed,
        .tick = 9,
        .detail = "café",
        .value = 42,
        .history_only = true,
        .subject = .{ .kind = .staff, .index = 11, .generation = 3 },
    });
    var buffer: [fixture.len]u8 = undefined;
    var out = std.Io.Writer.fixed(&buffer);
    try log.write(&out);
    try t.expectEqualSlices(u8, fixture, out.buffered());
    const restored = try Log.restore(fixture, 9);
    try t.expectEqualDeep(log.find(1).?.*, restored.find(1).?.*);
    for ([_]usize{ 17, 24, fixture.len - 1 }) |at| {
        var bad = fixture.*;
        bad[at] = 0; // unstylable event, zero generation, split UTF-8 sequence
        try t.expectError(error.InvalidParkLog, Log.restore(&bad, 9));
    }
}

test "open-operate LOG1 keeps old weather tags and showers stay out of the unread count" {
    const t = std.testing;
    // LOG1 payload from before rain_shower was appended. Two entries at
    // ticks 5 and 6, no subject, zero value, one length and detail each.
    const old = "\x02\x00\x00\x00\x00\x00\x00\x00\x02" ++
        "\x05\x00\x00\x00\x00\x00\x00\x00\x48\x00" ++
        "\x00\x00\x00\x00\x00\x00\x00\x00\x03Dry" ++
        "\x06\x00\x00\x00\x00\x00\x00\x00\x4a\x00" ++
        "\x00\x00\x00\x00\x00\x00\x00\x00\x06severe";
    var log = try Log.restore(old, 6);
    try t.expectEqual(.season, log.find(1).?.kind);
    try t.expectEqual(.storm_started, log.find(2).?.kind);
    try t.expectEqual(2, log.unread);
    var out = std.Io.Writer.Allocating.init(t.allocator);
    defer out.deinit();
    try log.write(&out.writer);
    try t.expectEqualSlices(u8, old, out.written());
    log.read();
    log.record(.{ .kind = .rain_shower, .tick = 8, .history_only = true });
    try t.expectEqual(0, log.unread);
    var second = std.Io.Writer.Allocating.init(t.allocator);
    defer second.deinit();
    try log.write(&second.writer);
    const restored = try Log.restore(second.written(), 8);
    try t.expectEqual(0, restored.unread);
    const latest = restored.find(3).?;
    try t.expectEqual(.rain_shower, latest.kind);
    try t.expect(latest.history_only and latest.display().minor);
    try t.expectEqual(.info, latest.display().level);
}
