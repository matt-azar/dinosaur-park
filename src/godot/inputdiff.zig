//! The Godot host's `--inputdiff` gate (G2a): the cases of
//! src/integration/input_diff_test.zig, staged by the same
//! src/integration/inputdiff_states.zig, with the key arriving through
//! Godot's input pipeline. Uses std.heap.smp_allocator and runtime std.Io so
//! it compiles inside `zig build godot` without std.testing.
const std = @import("std");
const park = @import("park");
const sdl = @import("sdl");
const stage = @import("../integration/inputdiff_states.zig");
const Scene = @import("../view.zig").Scene;
const Snap = stage.Snap;
const alloc = if (@import("builtin").cpu.arch.isWasm()) std.heap.c_allocator else std.heap.smp_allocator;

/// Every state, in the order host_checks.gd presses them.
pub const states = stage.states;

var active_world: ?stage.World = null;
var active_scene: ?Scene = null;
var case_before: Snap = undefined;
var case_cash: i64 = 0;
var case_ready = false;
var line_buf: [512]u8 = undefined;
var output_buf: std.ArrayList(u8) = .empty;

fn clearSdlState() void {
    sdl.event(sdl.SDL_EVENT_WINDOW_FOCUS_LOST, 0, 0, 0, 0, 0, 0, false, "");
    var ev: sdl.SDL_Event = undefined;
    while (sdl.SDL_PollEvent(&ev)) {}
}

fn deinitCase() void {
    if (active_scene) |*s| {
        s.mesh.deinit();
        s.ui.map.deinit();
        active_scene = null;
    }
    case_ready = false;
}

pub fn begin(io: std.Io) !void {
    _ = io;
    end();
    park.world.shutdown();
    clearSdlState();
    sdl.window = .{ .width = 1280, .height = 720 };
    active_world = try stage.World.init(alloc, .park);
}

pub fn prepare(io: std.Io, state: []const u8, emit_setup: bool) ![]const u8 {
    deinitCase();
    output_buf.clearRetainingCapacity();
    var w = if (active_world) |*ws| ws else return error.InputDiffNotStarted;
    // One world a run: the park, the reserve, the camp, each mission.
    if (w.run != stage.runOf(state)) {
        w.deinit();
        active_world = null;
        active_world = try stage.World.init(alloc, stage.runOf(state));
        w = &active_world.?;
    }
    sdl.window = .{ .width = 1280, .height = 720 };
    clearSdlState();
    try w.restore();
    active_scene = stage.newScene(w, io, alloc);
    const s = &active_scene.?;
    try stage.frames(s, 2);
    const ready = try stage.enter(s, w, state);
    try stage.frames(s, 2);
    // Clear any held keys/modifiers/queued events from setup while keeping
    // the scene's relative mouse mode untouched.
    clearSdlState();
    case_before = stage.snap(s);
    case_cash = if (s.world.economy) |*e| e.cash else 0;
    case_ready = ready;
    if (emit_setup) {
        var writer: std.Io.Writer.Allocating = .init(alloc);
        defer writer.deinit();
        const setup_text = if (ready) try stage.line(&line_buf, case_before, null, 0) else "FAILED";
        try writer.writer.print("{s}\tSETUP\t{s}\t\n", .{ state, setup_text });
        try output_buf.appendSlice(alloc, writer.written());
    }
    if (!ready) {
        deinitCase();
        if (!emit_setup) try output_buf.appendSlice(alloc, "FAILED");
        return output_buf.items;
    }
    s.ui.notice_len = 0;
    s.ui.news = .{};
    s.ui.walk_tips = 0;
    return output_buf.items;
}

pub fn finish(state: []const u8, key_name: []const u8) ![]const u8 {
    output_buf.clearRetainingCapacity();
    if (!case_ready or active_scene == null) return "";
    defer deinitCase();
    const s = &active_scene.?;

    var key_code: ?u32 = null;
    var ev: sdl.SDL_Event = undefined;
    while (sdl.SDL_PollEvent(&ev)) {
        if (ev.type == sdl.SDL_EVENT_KEY_DOWN and key_code == null) {
            key_code = ev.key.key;
        }
    }
    const code = key_code orelse return error.NoKeyEvent;

    var arena_state = std.heap.ArenaAllocator.init(alloc);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    if (!try s.keyboard(code)) {
        const out = try std.fmt.allocPrint(arena, "{s}\t{s}\tquit\t\n", .{ state, key_name });
        try output_buf.appendSlice(alloc, out);
        return output_buf.items;
    }
    try stage.frames(s, 12);
    const after = stage.snap(s);
    const now = if (s.world.economy) |*e| e.cash else 0;
    const spent: i64 = @max(0, case_cash - now);
    const msg = try stage.said(arena, s);
    const clean_msg = try std.mem.replaceOwned(u8, arena, msg, "\t", " ");
    const change = try stage.line(&line_buf, after, case_before, spent);
    const out = try std.fmt.allocPrint(arena, "{s}\t{s}\t{s}\t{s}\n", .{ state, key_name, change, clean_msg });
    try output_buf.appendSlice(alloc, out);
    return output_buf.items;
}

pub fn end() void {
    deinitCase();
    if (active_world) |*w| {
        w.deinit();
        active_world = null;
    }
    output_buf.deinit(alloc);
    output_buf = .empty;
    clearSdlState();
}
