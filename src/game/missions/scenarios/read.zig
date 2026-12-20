//! Typed reads of the JSON values in a mission design. Each one rejects the
//! wrong shape with a named error the developer tab can show.
const std = @import("std");
pub const Species = @import("../../dinosaurs/ecology.zig").SpeciesId;
const Json = std.json.Value;
const Text = []const u8;

pub fn array(v: Json) ![]const Json {
    if (v != .array) return error.ExpectedArray;
    return v.array.items;
}
pub fn text(v: Json) !Text {
    if (v != .string) return error.ExpectedString;
    return v.string;
}
pub fn animal(v: Json) !Species {
    const sp = Species.of(try text(v));
    if (sp == .other) return error.UnknownSpecies;
    return sp;
}
pub fn number(v: Json) !f64 {
    const n: f64 = switch (v) {
        .float => v.float,
        .integer => @floatFromInt(v.integer),
        else => return error.ExpectedNumber,
    };
    if (!std.math.isFinite(n)) return error.ExpectedNumber;
    return n;
}
pub fn integer(comptime T: type, v: Json) !T {
    if (v == .integer) return std.math.cast(T, v.integer) orelse error.ExpectedInteger;
    const n = try number(v);
    if (n < @as(f64, @floatFromInt(std.math.minInt(T))) or n > @as(f64, @floatFromInt(std.math.maxInt(T))) or n != @trunc(n)) return error.ExpectedInteger;
    return @intFromFloat(n);
}
pub fn boolean(v: Json) !bool {
    if (v != .bool) return error.ExpectedBoolean;
    return v.bool;
}
