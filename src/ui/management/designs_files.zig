//! The folder is fixed by the profile. Titles and JSON never become part
//! of the pathname or get passed through a shell.
const std = @import("std");
const builtin = @import("builtin");
const data = @import("designs_data.zig");
const sdl = @import("sdl");
const Text = []const u8;

pub const web = builtin.cpu.arch.isWasm();

pub fn copy(raw: Text) !void {
    if (builtin.is_test) return;
    const owned = try data.memory.dupeSentinel(u8, raw, 0);
    defer data.memory.free(owned);
    if (!sdl.SDL_SetClipboardText(owned.ptr)) return error.ClipboardUnavailable;
}

extern fn SDL_OpenURL(url: [*:0]const u8) bool;

pub fn open(dir: std.Io.Dir, io: std.Io) !void {
    if (web or builtin.is_test) return error.ProfileUnavailable;
    const folder = try dir.createDirPathOpen(io, "designs", .{});
    defer folder.close(io);
    const name = try folder.realPathFileAlloc(io, ".", data.memory);
    defer data.memory.free(name);
    const target = try fileUri(data.memory, name, builtin.os.tag == .windows);
    defer data.memory.free(target);
    if (!SDL_OpenURL(target.ptr)) return error.CannotOpenFolder;
}

fn fileUri(a: std.mem.Allocator, name: Text, windows: bool) ![:0]u8 {
    var out = std.Io.Writer.Allocating.init(a);
    defer out.deinit();
    const w = &out.writer;
    var path = name;
    if (windows and std.mem.startsWith(u8, path, "\\\\?\\")) path = path[4..];
    try w.writeAll("file://");
    if (windows and !std.mem.startsWith(u8, path, "\\\\")) try w.writeByte('/');
    const hex = "0123456789ABCDEF";
    for (path, 0..) |ch, i| {
        if (std.ascii.isAlphanumeric(ch) or std.mem.findScalar(u8, "/-._~", ch) != null or (windows and ch == ':' and i == 1)) {
            try w.writeByte(ch);
        } else if (windows and ch == '\\') {
            try w.writeByte('/');
        } else try w.writeAll(&.{ '%', hex[ch >> 4], hex[ch & 15] });
    }
    return a.dupeSentinel(u8, w.buffered(), 0);
}

test "developer folder paths stay literal on desktop" {
    const t = std.testing;
    const posix = try fileUri(t.allocator, "/home/José/Park #2/%works/designs", false);
    defer t.allocator.free(posix);
    try t.expectEqualStrings("file:///home/Jos%C3%A9/Park%20%232/%25works/designs", posix);
    const win = try fileUri(t.allocator, "\\\\?\\C:\\Dinosaur Park\\designs", true);
    defer t.allocator.free(win);
    try t.expectEqualStrings("file:///C:/Dinosaur%20Park/designs", win);
}
