//! Built-in model keys follow the generated life and body profiles.
//! Hosts can keep their own ordering but must account for each profile.
const std = @import("std");
const profiles = @import("rules.zig").profiles;
const Text = []const u8;

const keys = blk: {
    @setEvalBranchQuota(5000);
    var entries: [profiles.len]struct { Text, u8 } = undefined;
    for (profiles, 0..) |profile, i| {
        if (profile.model.len == 0) @compileError("empty model key");
        for (profiles[0..i]) |prior| {
            if (std.mem.eql(u8, profile.model, prior.model)) @compileError("duplicate model " ++ profile.model);
        }
        entries[i] = .{ profile.model, @intCast(i) };
    }
    break :blk std.StaticStringMap(u8).initComptime(entries);
};

pub fn get(model: Text) ?u8 {
    return keys.get(model);
}

/// Require a one-to-one mapping, allowing explicit omissions (e.g. silent models).
pub fn order(comptime rows: anytype, comptime field: Text, comptime omitted: []const Text) [profiles.len]?u8 {
    @setEvalBranchQuota(5000);
    var result: [profiles.len]?u8 = @splat(null);
    var seen: [profiles.len]bool = @splat(false);
    for (rows, 0..) |row, index| {
        const name = @field(row, field);
        const i = get(name) orelse @compileError("unknown model " ++ name);
        if (seen[i]) @compileError("duplicate entry for " ++ name);
        seen[i] = true;
        result[i] = @intCast(index);
    }
    for (omitted) |name| {
        const i = get(name) orelse @compileError("unknown omitted model " ++ name);
        if (seen[i]) @compileError("duplicate omission or entry for " ++ name);
        seen[i] = true;
    }
    for (profiles, seen) |profile, found| {
        if (!found) @compileError("missing model " ++ profile.model);
    }
    return result;
}

test "explicitly omitted models cannot be confused with index zero" {
    const mapped = comptime order(profiles[1..], "model", &.{profiles[0].model});
    try std.testing.expect(mapped[0] == null and mapped[1] == 0);
    for (profiles, 0..) |p, i| try std.testing.expectEqual(i, get(p.model).?);
    try std.testing.expect(get("unknown") == null);
}
