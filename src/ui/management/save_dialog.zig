//! The OS file chooser may respond after the player has closed the list.
//! Pass the selected generation back to the game thread, never a pointer
//! into the open menu, profile or simulation.
const std = @import("std");
const sdl = @import("../../presentation/rendering/gpu.zig").sdl;
const slots = @import("../../saves/slots.zig");
const portable = @import("../../saves/portable.zig");
const alloc = std.heap.page_allocator;
const filter = [_]sdl.SDL_DialogFileFilter{.{ .name = "Dinosaur Park", .pattern = "save" }};
pub const code: i32 = 0x44504558;

const Folder = enum(c_int) { home, desktop, documents };
extern fn SDL_GetUserFolder(folder: Folder) ?[*:0]const u8;

pub const Pending = struct {
    row: slots.Info,
    proposal: [:0]u8,
    selected: ?[]u8 = null,

    pub fn release(self: *Pending) void {
        alloc.free(self.proposal);
        if (self.selected) |path| alloc.free(path);
        alloc.destroy(self);
    }
};

fn chosen(context: ?*anyopaque, paths: [*c]const [*c]const u8, _: c_int) callconv(.c) void {
    const request: *Pending = @ptrCast(@alignCast(context.?));
    if (paths != null) {
        if (paths[0] == null) return request.release(); // Cancel
        request.selected = alloc.dupe(u8, std.mem.span(paths[0])) catch null;
    }
    var event = std.mem.zeroes(sdl.SDL_Event);
    event.user.type = sdl.SDL_EVENT_USER;
    event.user.code = code;
    event.user.data1 = request;
    if (!sdl.SDL_PushEvent(&event)) request.release();
}

/// --ui-test accepts the suggested name in its disposable folder through
/// the same completion event. A real visit always opens the native picker.
pub fn begin(window: ?*sdl.SDL_Window, row: slots.Info, scripted: ?[]const u8) !void {
    var buffer: [80]u8 = undefined;
    const name = try portable.suggestedFile(row, &buffer);
    const directory = scripted orelse if (SDL_GetUserFolder(.documents)) |folder| std.mem.span(folder) else "";
    const request = try alloc.create(Pending);
    errdefer alloc.destroy(request);
    request.* = .{ .row = row, .proposal = try std.fs.path.joinZ(alloc, &.{ directory, name }) };
    if (scripted != null) {
        const selection = [_][*c]const u8{ request.proposal.ptr, null };
        return chosen(request, &selection, 0);
    }
    sdl.SDL_ShowSaveFileDialog(chosen, request, window, &filter, 1, request.proposal.ptr);
}
