//! Commands run at a tick boundary in (tick, submission ID) order.
//! Each action owns both its parsed data and its compact JSON representation.
//! The latter is also the exact payload written to checkpoints.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;

pub const max_pending = 4096;
pub const max_payload = 4 * 1024 * 1024;
// CMD1 integer fields in file order. Count their wire bytes without padding.
const Header = struct { next_id: u64, count: u32 };
const RecordPrefix = struct { id: u64, tick: u64, len: u32 };
const header_bytes = prefixBytes(Header);
const record_bytes = prefixBytes(RecordPrefix);

fn prefixBytes(comptime T: type) usize {
    var size: usize = 0;
    inline for (@typeInfo(T).@"struct".field_names) |name| size += @bitSizeOf(@FieldType(T, name)) / 8;
    return size;
}

fn writePrefix(out: *Writer, prefix: anytype) !void {
    inline for (@typeInfo(@TypeOf(prefix)).@"struct".field_names) |name| {
        const value = @field(prefix, name);
        try out.writeInt(@TypeOf(value), value, .little);
    }
}

fn readPrefix(in: *std.Io.Reader, comptime T: type) !T {
    var prefix: T = undefined;
    inline for (@typeInfo(T).@"struct".field_names) |name| @field(prefix, name) = try in.takeInt(@FieldType(T, name), .little);
    return prefix;
}

pub fn Queue(comptime Action: type) type {
    return struct {
        const Self = @This();
        pub const Request = struct { tick: u64, action: Action };
        pub const Record = struct { id: u64, tick: u64, action: Action };

        const Entry = struct {
            id: u64,
            tick: u64,
            bytes: []const u8,
            parsed: std.json.Parsed(Action),

            fn later(_: void, a: Entry, b: Entry) bool {
                return a.tick > b.tick or (a.tick == b.tick and a.id > b.id);
            }

            /// Takes ownership of bytes even when parsing or validation fails.
            fn init(alloc: Allocator, id: u64, tick: u64, bytes: []u8) !Entry {
                errdefer alloc.free(bytes);
                const parsed = try std.json.parseFromSlice(Action, alloc, bytes, .{});
                errdefer parsed.deinit();
                try parsed.value.validate();
                return .{ .id = id, .tick = tick, .bytes = bytes, .parsed = parsed };
            }

            fn deinit(self: Entry, alloc: Allocator) void {
                self.parsed.deinit();
                alloc.free(self.bytes);
            }
        };

        // Reverse execution order makes front/discard constant-time. Entries
        // can move during scheduling because no parsed slice points into a row.
        entries: std.ArrayList(Entry) = .empty,
        next_id: u64 = 1,
        payload_bytes: usize = 0,

        pub fn count(self: *const Self) usize {
            return self.entries.items.len;
        }

        /// Borrowed until this command is discarded or the queue is destroyed.
        pub fn front(self: *const Self) ?Record {
            const e = self.entries.getLastOrNull() orelse return null;
            return .{ .id = e.id, .tick = e.tick, .action = e.parsed.value };
        }

        pub fn discard(self: *Self, alloc: Allocator) void {
            const e = self.entries.pop() orelse return;
            self.payload_bytes -= e.bytes.len;
            e.deinit(alloc);
        }

        pub fn deinit(self: *Self, alloc: Allocator) void {
            for (self.entries.items) |e| e.deinit(alloc);
            self.entries.deinit(alloc);
            self.* = .{};
        }

        /// Allocate only after measuring the action against the remaining
        /// queue budget, including any JSON escaping of string contents.
        fn encode(alloc: Allocator, action: Action, budget: usize) ![]u8 {
            var scratch: [256]u8 = undefined;
            var measure: Writer.Discarding = .init(&scratch);
            try std.json.Stringify.value(action, .{}, &measure.writer);
            if (measure.fullCount() > budget) return error.CommandPayloadTooLarge;
            const bytes = try alloc.alloc(u8, @intCast(measure.fullCount()));
            errdefer alloc.free(bytes);
            var out: Writer = .fixed(bytes);
            try std.json.Stringify.value(action, .{}, &out);
            std.debug.assert(out.buffered().len == bytes.len);
            return bytes;
        }

        pub fn schedule(self: *Self, alloc: Allocator, now: u64, requests: []const Request) !void {
            if (requests.len == 0) return;
            if (requests.len > max_pending - self.count()) return error.CommandQueueFull;
            if (self.next_id == 0 or requests.len > std.math.maxInt(u64) - self.next_id)
                return error.CommandIdOverflow;
            for (requests) |r| {
                if (r.tick < now or r.tick > std.math.maxInt(i64)) return error.InvalidCommandTick;
                try r.action.validate();
            }

            // Do not reorder the old entries or spend any IDs until every
            // request has been copied. A failed batch leaves no partial work.
            const start = self.count();
            try self.entries.ensureUnusedCapacity(alloc, requests.len);
            errdefer while (self.count() > start) self.discard(alloc);
            for (requests, 0..) |r, i| {
                const bytes = try encode(alloc, r.action, max_payload - self.payload_bytes);
                const e = try Entry.init(alloc, self.next_id + i, r.tick, bytes);
                self.entries.appendAssumeCapacity(e);
                self.payload_bytes += e.bytes.len;
            }
            self.next_id += requests.len;
            std.mem.sortUnstable(Entry, self.entries.items, {}, Entry.later);
        }

        /// CMD1 body. Little-endian next ID (u64), count (u32), then rows
        /// in execution order: ID (u64), tick (u64), length (u32), action.
        pub fn writeState(self: *const Self, out: *Writer) !void {
            try writePrefix(out, Header{ .next_id = self.next_id, .count = @intCast(self.count()) });
            var i = self.count();
            while (i > 0) {
                i -= 1;
                const e = self.entries.items[i];
                try writePrefix(out, RecordPrefix{ .id = e.id, .tick = e.tick, .len = @intCast(e.bytes.len) });
                try out.writeAll(e.bytes);
            }
        }

        pub fn restore(alloc: Allocator, bytes: []const u8, now: u64) !Self {
            if (bytes.len < header_bytes) return error.InvalidCommandLength;
            var in = std.Io.Reader.fixed(bytes);
            const header = try readPrefix(&in, Header);
            var queue = Self{ .next_id = header.next_id };
            errdefer queue.deinit(alloc);
            if (queue.next_id == 0) return error.InvalidCommandId;
            const size = header.count;
            if (size > max_pending) return error.CommandQueueFull;
            if (size > in.bufferedLen() / (record_bytes + 1)) return error.InvalidCommandLength;
            if (in.bufferedLen() - size * record_bytes > max_payload) return error.CommandPayloadTooLarge;
            try queue.entries.ensureTotalCapacityPrecise(alloc, size);
            const ids = try alloc.alloc(u64, size);
            defer alloc.free(ids);
            for (ids) |*stored| {
                if (in.bufferedLen() < record_bytes) return error.InvalidCommandLength;
                const row = try readPrefix(&in, RecordPrefix);
                const id = row.id;
                const tick = row.tick;
                const len = row.len;
                if (id == 0 or id >= queue.next_id) return error.InvalidCommandId;
                if (tick < now or tick > std.math.maxInt(i64)) return error.InvalidCommandTick;
                if (queue.entries.getLastOrNull()) |prev| {
                    if (tick < prev.tick or (tick == prev.tick and id <= prev.id)) return error.InvalidCommandOrder;
                }
                if (len == 0 or len > in.bufferedLen()) return error.InvalidCommandLength;
                if (len > max_payload - queue.payload_bytes) return error.CommandPayloadTooLarge;
                const source = try in.take(len);
                const e = try Entry.init(alloc, id, tick, try alloc.dupe(u8, source));
                queue.entries.appendAssumeCapacity(e);
                queue.payload_bytes += len;
                stored.* = id;
                // Reject alternate spellings and implicit defaults. An
                // accepted checkpoint must reproduce every byte on re-save.
                const canonical = try encode(alloc, e.parsed.value, max_payload);
                defer alloc.free(canonical);
                if (!std.mem.eql(u8, source, canonical)) return error.NonCanonicalCommand;
            }
            if (in.bufferedLen() != 0) return error.InvalidCommandLength;
            std.mem.sortUnstable(u64, ids, {}, std.sort.asc(u64));
            for (ids, 0..) |id, i| {
                if (i > 0 and ids[i - 1] == id) return error.InvalidCommandId;
            }
            std.mem.reverse(Entry, queue.entries.items);
            return queue;
        }
    };
}

const t = std.testing;
const Example = union(enum) {
    mark: u32,
    names: []const []const u8,

    pub fn validate(action: Example) !void {
        switch (action) {
            .mark => |m| if (m == 0) return error.InvalidMarker,
            .names => |items| if (items.len == 0) return error.MissingNames,
        }
    }
};
const ExampleQueue = Queue(Example);
const ExampleRequest = ExampleQueue.Request;
const first: ExampleRequest = .{ .tick = 4, .action = .{ .mark = 1 } };

fn save(a: Allocator, q: *const ExampleQueue) ![]u8 {
    var out: Writer.Allocating = .init(a);
    defer out.deinit();
    try q.writeState(&out.writer);
    return out.toOwnedSlice();
}

test "schedule owns nested input, uses all tick bits and merges equal ticks by submission order" {
    const a = t.allocator;
    var q: ExampleQueue = .{};
    defer q.deinit(a);
    var name = "Grove".*;
    var names = [_][]const u8{ &name, "River\nGlen" };
    try q.schedule(a, 3, &.{
        .{ .tick = std.math.maxInt(i64), .action = .{ .mark = 3 } },
        first,
        .{ .tick = 3, .action = .{ .names = &names } },
    });
    @memset(&name, 'x');
    names[1] = "changed";
    const borrowed = q.front().?;
    try q.schedule(a, 3, &.{ first, first });
    try t.expectEqualStrings("Grove", borrowed.action.names[0]);
    try t.expectEqualStrings("River\nGlen", borrowed.action.names[1]);
    try t.expectEqual(5, q.count());
    try t.expectEqual(6, q.next_id);
    const bytes = try save(a, &q);
    var restored = blk: {
        defer a.free(bytes);
        const r = try ExampleQueue.restore(a, bytes, 3);
        @memset(bytes, 0);
        break :blk r;
    };
    defer restored.deinit(a);
    try t.expectEqualStrings("Grove", restored.front().?.action.names[0]);
    for ([_]u64{ 3, 2, 4, 5, 1 }) |id| {
        try t.expectEqual(id, q.front().?.id);
        try t.expectEqual(id, restored.front().?.id);
        q.discard(a);
        restored.discard(a);
    }
    try t.expect(restored.front() == null);
    try t.expectEqual(0, restored.payload_bytes);
    const empty = try save(a, &restored);
    defer a.free(empty);
    try t.expectEqual(header_bytes, empty.len);
    var resumed = try ExampleQueue.restore(a, empty, 4);
    defer resumed.deinit(a);
    try resumed.schedule(a, 4, &.{first});
    try t.expectEqual(6, resumed.front().?.id);
}

test "invalid and oversized batches cannot spend IDs or disturb existing records" {
    const a = t.allocator;
    var q: ExampleQueue = .{};
    defer q.deinit(a);
    try q.schedule(a, 4, &.{first});
    const start = try save(a, &q);
    defer a.free(start);
    try q.schedule(a, 4, &.{});
    try t.expectError(error.InvalidCommandTick, q.schedule(a, 5, &.{first}));
    try t.expectError(error.InvalidCommandTick, q.schedule(a, 0, &.{.{ .tick = 1 << 63, .action = first.action }}));
    try t.expectError(error.InvalidMarker, q.schedule(a, 4, &.{ first, .{ .tick = 4, .action = .{ .mark = 0 } } }));
    const huge = try a.alloc(ExampleRequest, max_pending);
    defer a.free(huge);
    @memset(huge, first);
    try t.expectError(error.CommandQueueFull, q.schedule(a, 4, huge));
    const name = try a.alloc(u8, max_payload / 2);
    defer a.free(name);
    @memset(name, '"');
    try t.expectError(error.CommandPayloadTooLarge, q.schedule(a, 4, &.{ first, .{ .tick = 4, .action = .{ .names = &.{name} } } }));
    const after = try save(a, &q);
    defer a.free(after);
    try t.expectEqualSlices(u8, start, after);
    q.next_id = std.math.maxInt(u64) - 1;
    try t.expectError(error.CommandIdOverflow, q.schedule(a, 4, &.{ first, first }));
    try q.schedule(a, 4, &.{first});
    try t.expectError(error.CommandIdOverflow, q.schedule(a, 4, &.{first}));
}

test "CMD1 rejects truncation, impossible lengths, invalid IDs and nonchronological rows" {
    const a = t.allocator;
    var q: ExampleQueue = .{};
    defer q.deinit(a);
    try q.schedule(a, 4, &.{ first, .{ .tick = 5, .action = first.action } });
    const bytes = try save(a, &q);
    defer a.free(bytes);
    const json = "{\"mark\":1}";
    const expected = "\x03\x00\x00\x00\x00\x00\x00\x00\x02\x00\x00\x00" ++
        "\x01\x00\x00\x00\x00\x00\x00\x00\x04\x00\x00\x00\x00\x00\x00\x00\x0a\x00\x00\x00" ++ json ++
        "\x02\x00\x00\x00\x00\x00\x00\x00\x05\x00\x00\x00\x00\x00\x00\x00\x0a\x00\x00\x00" ++ json;
    try t.expectEqualSlices(u8, expected, bytes);
    const second = header_bytes + record_bytes + json.len;
    try t.expectEqualSlices(u8, json, bytes[header_bytes + record_bytes .. second]);
    for (0..bytes.len) |len| try t.expectError(error.InvalidCommandLength, ExampleQueue.restore(a, bytes[0..len], 4));
    try t.expectError(error.InvalidCommandTick, ExampleQueue.restore(a, bytes, 5));
    const Change = struct { usize, u8, anyerror };
    for ([_]Change{
        .{ 0, 0, error.InvalidCommandId },
        .{ 0, 2, error.InvalidCommandId },
        .{ 8, 0, error.InvalidCommandLength },
        .{ 11, 255, error.CommandQueueFull },
        .{ header_bytes, 0, error.InvalidCommandId },
        .{ header_bytes + 15, 255, error.InvalidCommandTick },
        .{ header_bytes + 16, 0, error.InvalidCommandLength },
        .{ header_bytes + 19, 255, error.InvalidCommandLength },
        .{ second, 1, error.InvalidCommandId },
        .{ second + 8, 3, error.InvalidCommandOrder },
    }) |change| {
        const old = bytes[change[0]];
        bytes[change[0]] = change[1];
        defer bytes[change[0]] = old;
        try t.expectError(change[2], ExampleQueue.restore(a, bytes, 0));
    }
    bytes[header_bytes] = 2;
    bytes[second] = 1;
    bytes[second + 8] = 4;
    try t.expectError(error.InvalidCommandOrder, ExampleQueue.restore(a, bytes, 0));
}

fn invalidAction(json: []const u8, expected: anyerror) !void {
    var bytes: [128]u8 = undefined;
    var out: Writer = .fixed(&bytes);
    try out.writeInt(u64, 2, .little);
    try out.writeInt(u32, 1, .little);
    try out.writeInt(u64, 1, .little);
    try out.writeInt(u64, 0, .little);
    try out.writeInt(u32, @intCast(json.len), .little);
    try out.writeAll(json);
    try t.expectError(expected, ExampleQueue.restore(t.allocator, out.buffered(), 0));
}

test "restore requires validated canonical actions" {
    try invalidAction("{\"mark\":0}", error.InvalidMarker);
    try invalidAction("{\"mark\": 1}", error.NonCanonicalCommand);
    try invalidAction("{\"mark\":\"1\"}", error.NonCanonicalCommand);
    try invalidAction("{\"other\":1}", error.UnknownField);
    try invalidAction("{\"names\":[]}", error.MissingNames);
}

fn allocations(a: Allocator) !void {
    var q: ExampleQueue = .{};
    defer q.deinit(a);
    try q.schedule(a, 4, &.{first});
    const used = q.payload_bytes;
    const requests = [_]ExampleRequest{ .{ .tick = 4, .action = .{ .names = &.{ "one", "x\n" } } }, first };
    q.schedule(a, 4, &requests) catch |err| {
        try t.expectEqual(1, q.count());
        try t.expectEqual(2, q.next_id);
        try t.expectEqual(used, q.payload_bytes);
        try t.expectEqual(1, q.front().?.id);
        return err;
    };
    const bytes = try save(t.allocator, &q);
    defer t.allocator.free(bytes);
    var restored = try ExampleQueue.restore(a, bytes, 4);
    defer restored.deinit(a);
    const copy = try save(t.allocator, &restored);
    defer t.allocator.free(copy);
    try t.expectEqualSlices(u8, bytes, copy);
}

test "all schedule and restore allocation failures preserve ownership" {
    try t.checkAllAllocationFailures(t.allocator, allocations, .{});
}

test "capacity is inclusive and discard frees both slot and byte budgets" {
    // Keep the 4096 individually owned parser arenas off separate debug pages.
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const many = try a.alloc(ExampleRequest, max_pending);
    @memset(many, first);
    var q: ExampleQueue = .{};
    defer q.deinit(a);
    try q.schedule(a, 0, many);
    try t.expectEqual(max_pending, q.count());
    try t.expectError(error.CommandQueueFull, q.schedule(a, 0, &.{first}));
    q.discard(a);
    try q.schedule(a, 0, &.{first});
    for (2..max_pending + 2) |id| {
        try t.expectEqual(id, q.front().?.id);
        q.discard(a);
    }
    const name = try a.alloc(u8, max_payload - "{\"names\":[\"\"]}".len);
    @memset(name, 'q');
    try q.schedule(a, 0, &.{.{ .tick = 0, .action = .{ .names = &.{name} } }});
    try t.expectEqual(max_payload, q.payload_bytes);
    try t.expectError(error.CommandPayloadTooLarge, q.schedule(a, 0, &.{first}));
    q.discard(a);
    try q.schedule(a, 0, &.{first});
    try t.expectEqual(1, q.count());
}
