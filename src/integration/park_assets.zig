//! Content roots for both the viewer and the headless park.
const std = @import("std");
pub fn staff(init: std.process.Init) void {
    const path = init.environ_map.get("PARK_STAFF") orelse "assets/staff";
    var dir = std.Io.Dir.cwd().openDir(init.io, path, .{}) catch return;
    defer dir.close(init.io);
    @import("../game/missions/story.zig").load(init.gpa, init.io, dir) catch |err| {
        std.log.warn("Staff conversations unavailable ({s}).", .{@errorName(err)});
    };
}
