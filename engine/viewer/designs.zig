//! Local edited islands live outside ordinary save slots. Saving a level
//! never replaces Continue, and playing it never rewrites the design.
const std = @import("std");
const levels = @import("../scenario.zig");
const Sim = @import("../simulation.zig").Simulation;
const Session = @import("session.zig").Session;
const Text = []const u8;
fn filename(key: levels.Id, buf: []u8) !Text {
    if (key == .none) return error.NoScenario;
    return std.fmt.bufPrint(buf, "{s}.island", .{@tagName(key)});
}
pub fn store(dir: std.Io.Dir, io: std.Io, w: *Sim) !void {
    if (w.scenario.status != .editing) return error.ScenarioEditorRequired;
    const bytes = try w.checkpoint(w.allocator);
    defer w.allocator.free(bytes);
    var folder = try dir.createDirPathOpen(io, "designs", .{});
    defer folder.close(io);
    var buf: [64]u8 = undefined;
    var f = try folder.createFileAtomic(io, try filename(w.scenario.id, &buf), .{ .replace = true });
    defer f.deinit(io);
    try f.file.writeStreamingAll(io, bytes);
    try f.file.sync(io);
    try f.replace(io);
}

pub fn available(dir: std.Io.Dir, io: std.Io, key: levels.Id) bool {
    var folder = dir.openDir(io, "designs", .{}) catch return false;
    defer folder.close(io);
    var buf: [64]u8 = undefined;
    const path = filename(key, &buf) catch return false;
    folder.access(io, path, .{}) catch return false;
    return true;
}
pub fn open(a: std.mem.Allocator, dir: std.Io.Dir, io: std.Io, key: levels.Id, edit: bool) !Session {
    var folder = try dir.openDir(io, "designs", .{});
    defer folder.close(io);
    var buf: [64]u8 = undefined;
    const bytes = try folder.readFileAlloc(io, try filename(key, &buf), a, .limited(384 * 1024 * 1024));
    var session = Session.init(a, bytes) catch |err| {
        a.free(bytes);
        return err;
    };
    errdefer session.deinit();
    const s = &session.world;
    if (s.scenario.id != key or s.scenario.status != .editing) return error.WrongDesign;
    if (!edit) try s.submit(.{ .scenario = .playtest });
    return session;
}
