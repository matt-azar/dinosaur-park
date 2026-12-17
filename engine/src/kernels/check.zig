//! Invariants the checked build enforces. ReleaseSafe and Debug panic with the
//! message; ReleaseFast and ReleaseSmall compile the check out, where a false
//! one would be undefined behavior (docs/principles.md, docs/native.md).
const std = @import("std");

pub inline fn holds(ok: bool, comptime msg: []const u8) void {
    if (comptime !std.debug.runtime_safety) return;
    if (!ok) std.debug.panic("native invariant failed: {s}", .{msg});
}
