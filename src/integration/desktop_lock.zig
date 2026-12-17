//! The lock belongs to the open writer until that handle is closed. Request
//! the same exclusive byte as Io.File.lock, including across Wine processes.
const std = @import("std");
const Io = std.Io;

pub fn acquire(dir: Io.Dir, io: Io, name: []const u8) !Io.File {
    if (@import("builtin").os.tag != .windows) {
        return dir.createFile(io, name, .{ .truncate = false, .lock = .exclusive, .resolve_beneath = true });
    }
    // Zig's direct NT lock returns STATUS_NOT_IMPLEMENTED in Wine 11.23.
    // Use the synchronous Win32 API and never fall through to an unlocked write.
    const file = try dir.createFile(io, name, .{ .truncate = false, .resolve_beneath = true });
    errdefer file.close(io);
    var region = std.mem.zeroes(Overlapped);
    const exclusive = 2;
    if (LockFileEx(file.handle, exclusive, 0, 1, 0, &region) == 0) return error.LockFailed;
    return file;
}

// OVERLAPPED with its file-offset arm selected.
const Overlapped = extern struct {
    internal: usize,
    internal_high: usize,
    offset: u32,
    offset_high: u32,
    event: ?*anyopaque,
};

extern "kernel32" fn LockFileEx(
    file: *anyopaque,
    flags: u32,
    reserved: u32,
    bytes: u32,
    bytes_high: u32,
    region: *Overlapped,
) callconv(.winapi) c_int;
