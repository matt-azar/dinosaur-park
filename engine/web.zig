//! One browser instance is one game. The WASI preopen at descriptor 3 is
//! a private tree assembled from read-only assets and this site's saves.
const std = @import("std");
const park = @import("park");
const sdl = @import("sdl");
const Scene = @import("view.zig").Scene;
const Session = @import("viewer/session.zig").Session;
const title = @import("viewer/title.zig");
const files = @import("viewer/filing.zig");
const models = @import("viewer/models.zig");
const gpu = @import("web/gpu.zig");
const alloc = std.heap.wasm_allocator;
const directory = std.Io.Dir{ .handle = 4 };
var scene: Scene = undefined;
var session: Session = undefined;
var renderer: gpu.Renderer = .{};
var last: f64 = 0;
var sample: f64 = 0;
var frames: u32 = 0;
var text: [256]u8 = undefined;
extern "browser" fn problem(ptr: [*]const u8, len: usize) void;
fn fail(err: anyerror) bool {
    const name = @errorName(err);
    problem(name.ptr, name.len);
    return false;
}

export fn boot(width: u32, height: u32) bool {
    initialize(width, height) catch |err| return fail(err);
    return true;
}
fn initialize(width: u32, height: u32) !void {
    const io = std.Io.Threaded.global_single_threaded.io();
    scene = .{
        .world = &session.world,
        .session = &session,
        .window = &sdl.window,
        .io = io,
        .profile = directory,
        .width = width,
        .height = height,
        .mesh = @import("viewer/mesh.zig").Mesh.init(alloc),
        .orbit = .{ .target = @splat(0), .distance = 12, .extent = 32 },
        .renderer = &renderer,
    };
    resize(width, height);
    scene.ui.at_title = true;
    scene.ui.settings = @import("viewer/preferences.zig").Preferences.load(io, directory) catch .{};
    scene.ui.settings.island_size = @min(192, scene.ui.settings.island_size);
    scene.records_active = true;
    scene.ui.awards = @import("achievements.zig").State.load(alloc, io, directory) catch blk: {
        scene.records_active = false;
        scene.ui.message("Achievement file unavailable. Records are read only.");
        break :blk .{};
    };
    scene.audio.init(alloc, io, "assets");
    try title.stage(&renderer, &scene.mesh);
    scene.models = try models.Library.open(alloc, io, "models.dpk", &renderer);
    try scene.lobby.refresh(.{ .dir = directory, .alloc = alloc, .io = io });
    var seed: u64 = undefined;
    io.random(std.mem.asBytes(&seed));
    for (0..@as(usize, @intCast(seed % models.Exhibit.count))) |_| scene.lobby.exhibit.cycle(true);
    try scene.lobby.draw(&scene, 0);
}
export fn resize(width: u32, height: u32) void {
    sdl.window.width = @intCast(width);
    sdl.window.height = @intCast(height);
}
export fn inputBuffer() usize {
    return @intFromPtr(&text);
}
export fn input(kind: u32, code: u32, mods: u16, x: f32, y: f32, dx: f32, dy: f32, repeat: bool, len: usize) void {
    if (len <= text.len) sdl.event(kind, code, mods, x, y, dx, dy, repeat, text[0..len]);
}
export fn typing() bool {
    return sdl.window.typing;
}
export fn audio(frames_wanted: u32) usize {
    return @import("web/audio.zig").render(frames_wanted);
}
export fn resetClock() void {
    last = 0;
    sample = 0;
    frames = 0;
}
export fn frame(now_ms: f64) bool {
    advance(now_ms) catch |err| return fail(err);
    return true;
}
fn advance(now: f64) !void {
    if (!try scene.fitWindow(&sdl.window)) return;
    const elapsed: u64 = if (last > 0 and now > last) @intFromFloat(@min(250, now - last) * 1e6) else 0;
    last = now;
    const dt = @min(0.1, @as(f32, @floatFromInt(elapsed)) * 1e-9);
    if (!try scene.events(&sdl.window, dt)) {
        if (scene.active) {
            files.save(&scene, .exit, null, "") catch |err| {
                files.report(&scene, err);
                if (scene.failed_exit == null) {
                    scene.ui.message("Save failed. Choose again to leave unsaved.");
                    scene.ui.menu = .game;
                    scene.failed_exit = scene.returning;
                    scene.returning = false;
                    return;
                }
            };
            try scene.leave();
            resetClock();
        }
    }
    if (scene.lobby.pending != null) {
        var init: std.process.Init = undefined;
        init.io = scene.io;
        init.gpa = alloc;
        scene.enter(init, .{ .file = "" }) catch |err| {
            files.report(&scene, err);
            try title.stage(&renderer, &scene.mesh);
        };
        resetClock();
    }
    if (scene.ui.at_title) {
        scene.audio.frame(scene.ui.settings.audio, null, scene.orbit);
        try scene.lobby.draw(&scene, dt);
        return;
    }
    if (try scene.advance(dt, elapsed, .interactive, 0)) resetClock();
    if (sample == 0) sample = now;
    if (now - sample >= 500) {
        scene.ui.fps = @intFromFloat(@as(f64, @floatFromInt(frames)) * 1000 / (now - sample));
        frames = 0;
        sample = now;
    }
    frames += 1;
    try scene.draw(true);
}
