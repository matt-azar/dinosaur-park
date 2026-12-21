//! A saved bit position is an enum value. Masks accept only contiguous tags.
const std = @import("std");

pub fn mask(comptime E: type, comptime Bits: type) Bits {
    var bits: Bits = 0;
    for (std.enums.values(E), 0..) |tag, i| {
        if (@backingInt(tag) >= @bitSizeOf(Bits)) @compileError(@typeName(E) ++ " exceeds saved mask");
        if (@backingInt(tag) != i) @compileError(@typeName(E) ++ " requires dense saved ordinals");
        bits |= @as(Bits, 1) << @intCast(i);
    }
    return bits;
}

pub fn expectOrder(comptime E: type, names: []const u8) !void {
    var expected = std.mem.tokenizeScalar(u8, names, ' ');
    for (std.enums.values(E)) |tag| try std.testing.expectEqualStrings(expected.next() orelse return error.MissingTag, @tagName(tag));
    try std.testing.expect(expected.next() == null);
}

test "a saved mask may use the last bit" {
    try std.testing.expectEqual(0xff, comptime mask(enum { a, b, c, d, e, f, g, h }, u8));
}
