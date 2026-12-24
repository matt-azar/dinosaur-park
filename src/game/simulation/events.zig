//! Observations for the current host. Emission never allocates or blocks the
//! simulation. The host can drain the stream at each tick or after a frame.
const std = @import("std");
const Handle = @import("entities.zig").Handle;
const Writer = std.Io.Writer;

pub const Kind = enum {
    applied,
    rejected,
    marker,
    transaction,
    notices_read,
    price_changed,
    feeder_changed,
    borrowed,
    repaid,
    statement,
    overdrawn,
    landscape,
    building_started,
    completed,
    relocated,
    demolished,
    dig_started,
    dig_returned,
    fossils_found,
    fossil_decoded,
    genome_ready,
    genome_complete,
    study_started,
    study_completed,
    project_started,
    project_completed,
    incubating,
    hatchling_ready,
    hatchling_released,
    hatched,
    hatch_failed,
    park_opened,
    park_closed,
    removed,
    sold,
    staff_changed,
    hired,
    dismissed,
    handover,
    commute,
    requested,
    dispatched,
    work_done,
    urgent,
    expired,
    bus_arrival,
    boarded,
    alighted,
    tour_started,
    tour_ended,
    tour_refunded,
    trip_blocked,
    guest_routes,
    admitted,
    departed,
    escorted,
    litter,
    queue_entered,
    queue_left,
    service,
    declined,
    sighting,
    meal,
    meat_meal,
    hunt,
    kill,
    release,
    drink,
    rest,
    blocked,
    death,
    day,
    season,
    storm_warning,
    storm_started,
    storm_passed,
    lightning,
    fence_damaged,
    fence_broken,
    breakdown,
    contracted,
    granted,
    objective,
    theft,
    theft_prevented,
    emergency,
    rescued,
    grounds,
    staff_outing,
    adviser,
    journal,
    survival_action,
    survival_hurt,
    survival_death,
    survival_respawn,
    owner,
    scenario_changed,
    scenario_won,
    scenario_lost,
    story,
    marketing,
    headline,
    campaign_ended,
    nest_laid,
    nest_hatched,
    nest_moved,
    named,
    spay_requested,
    sterilized,
    wildlife_released,
    wildlife_moved,
    animal_fled,
    animal_sick,
    animal_call,
    fish_caught,
    stock_born,
    stock_died,
    challenge,
    takeoff,
    landed,
    fossil_lab_needed,
    fossils_sold,
    // Append only. LOG1 persists these numeric tags.
    rain_shower,
    price_study_started,
    price_studied,
};

pub const Event = struct {
    tick: u64,
    kind: Kind,
    id: u64 = 0,
    subject: ?Handle = null,
    value: i64 = 0,
    /// Static text or an ID owned by the current catalog.
    detail: []const u8 = "",
    /// Live presentation policy. The simulation trace retains every event.
    history_only: bool = false,
};

pub const capacity = 256;

pub const Stream = struct {
    log: @import("park_log.zig").Log = .{},
    rows: [capacity]Event = undefined,
    head: usize = 0,
    len: usize = 0,
    dropped: u64 = 0,
    /// The kind of the latest refused commands, for the console. Not saved
    /// and never read by the simulation.
    refusals: [8]Refusal = @splat(.{}),
    refusal_next: u8 = 0,

    pub const Refusal = struct { id: u64 = 0, action: []const u8 = "", sub: []const u8 = "" };

    pub fn refuse(self: *Stream, note: Refusal) void {
        self.refusals[self.refusal_next % self.refusals.len] = note;
        self.refusal_next +%= 1;
    }

    pub fn refusal(self: *const Stream, id: u64) ?Refusal {
        if (id == 0) return null;
        for (self.refusals) |r| if (r.id == id) return r;
        return null;
    }

    /// Preserve emission order, including multiple events at the same tick.
    /// When the host falls behind, keep the latest events and count losses.
    pub fn emit(self: *Stream, event: Event) void {
        self.log.record(event);
        if (self.len == capacity) {
            _ = self.pop();
            self.dropped +|= 1;
        }
        self.rows[(self.head + self.len) % capacity] = event;
        self.len += 1;
    }

    /// Programmatic consumers can read dropped even after draining all rows.
    pub fn pop(self: *Stream) ?Event {
        if (self.len == 0) return null;
        const event = self.rows[self.head];
        self.head = (self.head + 1) % capacity;
        self.len -= 1;
        return event;
    }

    /// Drain as newline-delimited JSON. Consume a notice or event only after
    /// the writer accepts its newline. On failure the output may have a partial
    /// final line. Retry on a fresh writer or discard that fragment first.
    pub fn write(self: *Stream, out: *Writer) Writer.Error!void {
        if (self.dropped != 0) {
            try std.json.Stringify.value(.{ .kind = "overflow", .dropped = self.dropped }, .{}, out);
            try out.writeByte('\n');
            self.dropped = 0;
        }
        while (self.len != 0) {
            const e = self.rows[self.head];
            try std.json.Stringify.value(.{ .tick = e.tick, .kind = e.kind, .id = e.id, .subject = e.subject, .value = e.value, .detail = e.detail }, .{}, out);
            try out.writeByte('\n');
            _ = self.pop();
        }
    }

    pub fn clear(self: *Stream) void {
        self.head = 0;
        self.len = 0;
        self.dropped = 0;
    }
};

const t = std.testing;

test "events preserve order and equal ticks across repeated ring wrap" {
    var stream: Stream = .{};
    try t.expect(stream.pop() == null);
    for (0..capacity) |i| stream.emit(.{ .tick = i / 4, .kind = .applied, .id = i });
    for (capacity..capacity * 4) |i| {
        const event = stream.pop().?;
        try t.expectEqual(i - capacity, event.id);
        try t.expectEqual((i - capacity) / 4, event.tick);
        stream.emit(.{ .tick = i / 4, .kind = .marker, .id = i });
    }
    try t.expectEqual(0, stream.dropped);
    for (capacity * 3..capacity * 4) |i| try t.expectEqual(i, stream.pop().?.id);
    try t.expect(stream.pop() == null);
}

test "event output escapes details and keeps typed subjects on a single line" {
    var stream: Stream = .{};
    const event: Event = .{
        .kind = .rejected,
        .tick = std.math.maxInt(u64),
        .id = 42,
        .subject = .{ .kind = .dinosaur, .index = 3, .generation = 9 },
        .value = std.math.minInt(i64),
        .detail = "test \"quotes\"\nline\t\\end",
    };
    stream.emit(event);
    stream.emit(.{ .kind = .day, .tick = event.tick });
    var buf: [512]u8 = undefined;
    var out = Writer.fixed(&buf);
    try stream.write(&out);
    var lines = std.mem.splitScalar(u8, out.buffered(), '\n');
    const first = try std.json.parseFromSlice(Event, t.allocator, lines.next().?, .{});
    defer first.deinit();
    try t.expectEqualDeep(event, first.value);
    try t.expectEqualStrings(
        "{\"tick\":18446744073709551615,\"kind\":\"day\",\"id\":0,\"subject\":null,\"value\":0,\"detail\":\"\"}",
        lines.next().?,
    );
    try t.expectEqualStrings("", lines.next().?);
    try t.expect(lines.next() == null);
    try t.expectEqual(0, stream.len);
}

test "overflow counts overwritten events and acknowledges the notice once" {
    var stream: Stream = .{};
    for (0..capacity * 3 + 1) |i| stream.emit(.{ .tick = i, .kind = .drink });
    try t.expectEqual(capacity, stream.len);
    try t.expectEqual(513, stream.dropped);
    for (513..capacity * 3) |i| try t.expectEqual(i, stream.pop().?.tick);
    var buf: [256]u8 = undefined;
    var out = Writer.fixed(&buf);
    try stream.write(&out);
    try t.expectEqualStrings(
        "{\"kind\":\"overflow\",\"dropped\":513}\n" ++
            "{\"tick\":768,\"kind\":\"drink\",\"id\":0,\"subject\":null,\"value\":0,\"detail\":\"\"}\n",
        out.buffered(),
    );
    try t.expectEqual(0, stream.dropped);
    var fails = Writer.failing;
    try stream.write(&fails);
    for (0..capacity + 1) |i| stream.emit(.{ .tick = i, .kind = .death });
    stream.dropped = std.math.maxInt(u64);
    stream.emit(.{ .tick = 999, .kind = .death });
    try t.expectEqual(std.math.maxInt(u64), stream.dropped);
    stream.clear();
    try t.expectEqual(0, stream.dropped);
    try t.expect(stream.pop() == null);
}

test "a failed write retains the incomplete record, including a failed newline" {
    var stream: Stream = .{};
    for (0..capacity + 1) |i| stream.emit(.{ .tick = i, .kind = .marker });
    var fails = Writer.failing;
    try t.expectError(error.WriteFailed, stream.write(&fails));
    try t.expectEqual(1, stream.dropped);
    try t.expectEqual(capacity, stream.len);

    const notice = "{\"kind\":\"overflow\",\"dropped\":1}\n";
    const line = "{\"tick\":1,\"kind\":\"marker\",\"id\":0,\"subject\":null,\"value\":0,\"detail\":\"\"}\n";
    var buf: [notice.len + line.len * 2 - 1]u8 = undefined;
    var partial = Writer.fixed(&buf);
    try t.expectError(error.WriteFailed, stream.write(&partial));
    try t.expectEqual(buf.len, partial.buffered().len);
    try t.expect(std.mem.startsWith(u8, partial.buffered(), notice ++ line));
    try t.expectEqual(0, stream.dropped);
    try t.expectEqual(capacity - 1, stream.len);
    try t.expectEqual(2, stream.pop().?.tick);
    try t.expectEqual(3, stream.pop().?.tick);
}
