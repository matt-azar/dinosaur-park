//! Highest score belongs to the local office profile, across all parks.
const std = @import("std");
const Game = @import("pinball.zig").Game;
const name = "orbit-rex.txt";

pub fn sync(g: *Game, io: std.Io, dir: std.Io.Dir) !void {
    const lock = try @import("../../integration/desktop_lock.zig").acquire(dir, io, ".pinball.lock");
    defer lock.close(io);
    var buf: [32]u8 = undefined;
    const data: ?[]const u8 = dir.readFile(io, name, &buf) catch |err| switch (err) {
        error.FileNotFound => null,
        else => return err,
    };
    const old = if (data) |bytes| try std.fmt.parseInt(u64, std.mem.trim(u8, bytes, " \n\r"), 10) else 0;
    g.high = @max(g.high, old);
    if (g.high > old) {
        var file = try dir.createFileAtomic(io, name, .{ .replace = true });
        defer file.deinit(io);
        try file.file.writeStreamingAll(io, try std.fmt.bufPrint(&buf, "{d}\n", .{g.high}));
        try file.file.sync(io);
        try file.replace(io);
    }
    g.saved = g.high;
    g.save_failed = false;
}

test "highest pinball score survives a second game and a stale window" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var first = Game{ .high = 3100 };
    var stale = Game{ .high = 1290 };
    try sync(&first, t.io, tmp.dir);
    try sync(&stale, t.io, tmp.dir);
    try t.expectEqual(3100, stale.high);
    var reopened = Game{};
    try sync(&reopened, t.io, tmp.dir);
    try t.expectEqual(first.high, reopened.high);
}
