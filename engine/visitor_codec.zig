//! The controller records use declared field order, fixed-width little-endian
//! numbers, one-byte booleans and enum tags, and a presence byte for options.
//! Reject invalid tags and floating-point values before producing a typed row.
const std = @import("std");

pub fn put(w: *std.Io.Writer, value: anytype) !void {
    const T = @TypeOf(value);
    switch (@typeInfo(T)) {
        .int => try w.writeInt(T, value, .little),
        .bool => try w.writeByte(@intFromBool(value)),
        .float => |info| {
            if (!std.math.isFinite(value)) return error.InvalidControllerNumber;
            try w.writeInt(@Int(.unsigned, info.bits), @bitCast(value), .little);
        },
        .@"enum" => {
            comptime std.debug.assert(std.enums.values(T).len <= 256);
            try w.writeByte(@intCast(@backingInt(value)));
        },
        .optional => {
            try put(w, value != null);
            if (value) |v| try put(w, v);
        },
        .array => for (value) |v| try put(w, v),
        .@"struct" => |s| inline for (s.field_names) |field| try put(w, @field(value, field)),
        else => @compileError("No binary controller schema for " ++ @typeName(T)),
    }
}

pub fn take(comptime T: type, r: *std.Io.Reader) !T {
    return switch (@typeInfo(T)) {
        .int => r.takeInt(T, .little),
        .bool => switch (try r.takeByte()) {
            0 => false,
            1 => true,
            else => error.InvalidControllerFlag,
        },
        .float => |info| blk: {
            const v: T = @bitCast(try r.takeInt(@Int(.unsigned, info.bits), .little));
            if (!std.math.isFinite(v)) return error.InvalidControllerNumber;
            break :blk v;
        },
        .@"enum" => std.enums.fromInt(T, try r.takeByte()) orelse error.InvalidControllerTag,
        .optional => |info| if (try take(bool, r)) try take(info.child, r) else null,
        .array => |info| blk: {
            var result: T = undefined;
            for (&result) |*v| v.* = try take(info.child, r);
            break :blk result;
        },
        .@"struct" => |s| blk: {
            var result: T = undefined;
            inline for (s.field_names) |field| @field(result, field) = try take(@TypeOf(@field(result, field)), r);
            break :blk result;
        },
        else => @compileError("No binary controller schema for " ++ @typeName(T)),
    };
}

test "controller schema refuses every truncation, invalid option, enum and nonfinite number" {
    const t = std.testing;
    const Record = struct { kind: enum { first, second }, route: ?[2]i32, active: bool, value: f64 };
    const original = Record{ .kind = .second, .route = .{ -1, 77 }, .active = true, .value = -8.5 };
    var buf: [20]u8 = undefined;
    var out = std.Io.Writer.fixed(&buf);
    try put(&out, original);
    const bytes = out.buffered();
    try t.expectEqual(19, bytes.len);
    var r = std.Io.Reader.fixed(bytes);
    try t.expectEqualDeep(original, try take(Record, &r));
    for (0..bytes.len) |i| {
        r = std.Io.Reader.fixed(bytes[0..i]);
        try t.expectError(error.EndOfStream, take(Record, &r));
    }
    buf[0] = 2;
    r = std.Io.Reader.fixed(bytes);
    try t.expectError(error.InvalidControllerTag, take(Record, &r));
    buf[0] = 0;
    buf[1] = 2;
    r = std.Io.Reader.fixed(bytes);
    try t.expectError(error.InvalidControllerFlag, take(Record, &r));
    buf[1] = 1;
    @memset(buf[11..19], 255);
    r = std.Io.Reader.fixed(bytes);
    try t.expectError(error.InvalidControllerNumber, take(Record, &r));
}
