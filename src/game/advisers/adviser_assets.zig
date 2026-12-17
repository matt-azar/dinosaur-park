//! Load the trained questions model when installed. The rules-based
//! responses also work in minimal server packages with no audio or art.
const std = @import("std");
pub fn load(init: std.process.Init) void {
    const path = init.environ_map.get("PARK_ADVICE") orelse "assets/dave";
    var dir = std.Io.Dir.cwd().openDir(init.io, path, .{}) catch return;
    defer dir.close(init.io);
    @import("advisers.zig").load(init.gpa, init.io, dir) catch |err| {
        std.log.warn("Failed to read Dave's model ({s}). Using keywords.", .{@errorName(err)});
    };
}
