//! A release locates its own resources, even when the shell or Finder starts
//! it from another directory. Test and source launches keep their overrides.
const std = @import("std");
const builtin = @import("builtin");
const sdl = @import("sdl");

pub const packaged = @hasDecl(sdl, "park_package");
const metal = builtin.os.tag == .macos;
pub const window_flag = if (metal) sdl.SDL_WINDOW_METAL else sdl.SDL_WINDOW_VULKAN;
pub const driver = if (metal) "metal" else "vulkan";
pub const entrypoint = if (metal) "main0" else "main";
pub const shader_format = if (metal) sdl.SDL_GPU_SHADERFORMAT_MSL else sdl.SDL_GPU_SHADERFORMAT_SPIRV;

// The minimal translated headers used by the source launcher omit filesystem.h.
extern fn SDL_GetBasePath() ?[*:0]const u8;
extern fn SDL_GetPrefPath(org: ?[*:0]const u8, app: [*:0]const u8) ?[*:0]u8;

pub fn prepare(init: std.process.Init) !void {
    if (!packaged) return;
    const base = std.mem.span(SDL_GetBasePath() orelse return error.NoInstallDirectory);
    const paths = .{
        .{ "PARK_MODELS", "models.dp" },
        .{ "PARK_CREDITS", "credits.txt" },
        .{ "PARK_ADVICE", "assets/dave" },
        .{ "PARK_STAFF", "assets/staff" },
        .{ "PARK_AUDIO", "assets" },
        .{ "PARK_SHOWCASE", "showcase.save" },
        .{ "PARK_STARTER", "starter.save" },
    };
    inline for (paths) |item| {
        if (!init.environ_map.contains(item[0])) {
            const path = try std.fs.path.join(init.arena.allocator(), &.{ base, item[1] });
            try std.Io.Dir.cwd().access(init.io, path, .{});
            try init.environ_map.put(item[0], path);
        }
    }
}

/// Interactive sessions only. A failed lookup must never write beside the app.
pub fn profile(init: std.process.Init) ![]const u8 {
    if (init.environ_map.get("PARK_PROFILE")) |path| return path;
    const a = init.arena.allocator();
    if (!packaged) {
        const base = init.environ_map.get("XDG_DATA_HOME") orelse try std.fmt.allocPrint(a, "{s}/.local/share", .{init.environ_map.get("HOME") orelse return error.ProfileUnavailable});
        return std.fs.path.join(a, &.{ base, "dinosaur-park-zig" });
    }
    // Keep the preview profile on Linux. The standalone name never overlaps
    // the historical app's saves on any platform.
    const raw = SDL_GetPrefPath(null, "dinosaur-park-zig") orelse return error.ProfileUnavailable;
    defer sdl.SDL_free(raw);
    return a.dupe(u8, std.mem.span(raw));
}
