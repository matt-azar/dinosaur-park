//! Zones, frame marks and plots for the Tracy profiler (docs/profiling.md).
//!
//! Off unless the build's root declares `trace_enabled = true`, which only
//! `zig build godot -Dtracy=true` does (src/godot_traced.zig, desktop Godot
//! host). When off every function here is an empty inline body, so a zone
//! costs nothing and no Tracy code is linked. When on, the client in
//! src/trace/tracy/ (Tracy 0.14.1, BSD-3) is built with TRACY_ON_DEMAND:
//! nothing is collected or buffered until a profiler connects.
//!
//!     const trace = @import("park").trace; // inside park: @import("trace.zig")
//!     const z = trace.zone(@src(), "Guests");
//!     defer z.end();
//!
//! Tracing reads clocks only. It never touches simulation state, so seeded
//! runs and checkpoints are the same with or without it.
const std = @import("std");

const root = @import("root");
pub const enabled: bool = !@import("builtin").cpu.arch.isWasm() and @hasDecl(root, "trace_enabled") and root.trace_enabled;

const SourceLocation = extern struct {
    name: ?[*:0]const u8,
    function: ?[*:0]const u8,
    file: ?[*:0]const u8,
    line: u32,
    color: u32,
};

/// TracyCZoneCtx as built with TRACY_ON_DEMAND (tracy/tracy/TracyC.h).
const Context = extern struct {
    id: u32 = 0,
    active: i32 = 0,
    connection: u64 = 0,
};

const c = struct {
    extern fn ___tracy_startup_profiler() void;
    extern fn ___tracy_shutdown_profiler() void;
    extern fn ___tracy_connected() i32;
    extern fn ___tracy_set_thread_name(name: [*:0]const u8) void;
    extern fn ___tracy_emit_zone_begin(loc: *const SourceLocation, active: i32) Context;
    extern fn ___tracy_emit_zone_begin_alloc(loc: u64, active: i32) Context;
    extern fn ___tracy_alloc_srcloc_name(line: u32, source: [*]const u8, source_len: usize, function: [*]const u8, function_len: usize, name: [*]const u8, name_len: usize, color: u32) u64;
    extern fn ___tracy_emit_zone_end(ctx: Context) void;
    extern fn ___tracy_emit_zone_text(ctx: Context, text: [*]const u8, len: usize) void;
    extern fn ___tracy_emit_zone_value(ctx: Context, value: u64) void;
    extern fn ___tracy_emit_frame_mark(name: ?[*:0]const u8) void;
    extern fn ___tracy_emit_plot(name: [*:0]const u8, value: f64) void;
    extern fn ___tracy_emit_logString(severity: i8, color: i32, callstack_depth: i32, len: usize, text: [*]const u8) void;
};

pub const Zone = struct {
    ctx: if (enabled) Context else void = if (enabled) .{} else {},

    pub inline fn end(self: Zone) void {
        if (enabled and live()) c.___tracy_emit_zone_end(self.ctx);
    }
    /// Extra text shown on this zone, such as a file name or a count.
    pub inline fn text(self: Zone, s: []const u8) void {
        if (enabled and live()) c.___tracy_emit_zone_text(self.ctx, s.ptr, s.len);
    }
    pub inline fn value(self: Zone, v: u64) void {
        if (enabled and live()) c.___tracy_emit_zone_value(self.ctx, v);
    }
};

/// A named zone at the caller's source line. End it with `defer z.end()`.
pub inline fn zone(comptime src: std.builtin.SourceLocation, comptime name: [:0]const u8) Zone {
    if (!enabled or !live()) return .{};
    const static = struct {
        const loc: SourceLocation = .{ .name = name, .function = src.fn_name, .file = src.file, .line = src.line, .color = 0 };
    };
    return .{ .ctx = c.___tracy_emit_zone_begin(&static.loc, 1) };
}

/// A zone named at run time, for the Godot scripts' zones. Slower than
/// `zone`: Tracy copies the name each time.
pub fn zoneNamed(name: []const u8) Zone {
    if (!enabled or !live()) return .{};
    const file = "godot";
    const loc = c.___tracy_alloc_srcloc_name(0, file.ptr, file.len, name.ptr, name.len, name.ptr, name.len, 0);
    return .{ .ctx = c.___tracy_emit_zone_begin_alloc(loc, 1) };
}

/// The end of one displayed frame.
pub inline fn frame() void {
    if (enabled and live()) c.___tracy_emit_frame_mark(null);
}

/// A value graphed against time. `name` must live for the whole run.
pub inline fn plot(comptime name: [:0]const u8, v: f64) void {
    if (enabled and live()) c.___tracy_emit_plot(name, v);
}

/// A plot named at run time (interned, at most `max_plots` names).
pub fn plotNamed(name: []const u8, v: f64) void {
    if (!enabled or !live()) return;
    if (intern(name)) |n| c.___tracy_emit_plot(n, v);
}

/// A line in the profiler's message list, such as "autosave".
pub fn message(s: []const u8) void {
    // Severity 2 is TracyMessageSeverityInfo.
    if (enabled and live()) c.___tracy_emit_logString(2, 0, 0, s.len, s.ptr);
}

/// Names the calling thread in the profiler. Tracy copies the name.
pub fn threadName(name: [:0]const u8) void {
    if (enabled and live()) c.___tracy_set_thread_name(name);
}

/// Starts the client, once, from the main thread before any zone. It then
/// listens for a profiler on 127.0.0.1, TCP port 8086 (TRACY_PORT changes it).
pub fn startup() void {
    if (!enabled) return;
    if (running.load(.acquire)) return;
    c.___tracy_startup_profiler();
    running.store(true, .release);
    threadName("Main (Godot)");
}

pub fn shutdown() void {
    if (!enabled) return;
    if (!running.load(.acquire)) return;
    running.store(false, .release);
    c.___tracy_shutdown_profiler();
}

/// Whether a profiler is attached and collecting.
pub fn connected() bool {
    if (!enabled) return false;
    return live() and c.___tracy_connected() != 0;
}

/// Between `startup` and `shutdown`: Tracy's functions may only be called then.
var running: std.atomic.Value(bool) = .init(false);
inline fn live() bool {
    return running.load(.monotonic);
}

const max_plots = 32;
var plot_names: [max_plots][48:0]u8 = undefined;
var plot_count: usize = 0;
var plot_lock: std.atomic.Mutex = .unlocked;

fn intern(name: []const u8) ?[*:0]const u8 {
    if (name.len == 0 or name.len > 47) return null;
    while (!plot_lock.tryLock()) std.atomic.spinLoopHint();
    defer plot_lock.unlock();
    for (plot_names[0..plot_count]) |*p| {
        if (std.mem.eql(u8, std.mem.sliceTo(p, 0), name)) return p;
    }
    if (plot_count == max_plots) return null;
    const p = &plot_names[plot_count];
    @memcpy(p[0..name.len], name);
    p[name.len] = 0;
    plot_count += 1;
    return p;
}

test "zones and plots compile away when tracing is off" {
    if (enabled) return error.SkipZigTest;
    const z = zone(@src(), "Nothing");
    z.text("free");
    z.end();
    plot("nothing", 1);
    plotNamed("nothing", 1);
    frame();
    try std.testing.expect(!connected());
    try std.testing.expectEqual(0, @sizeOf(Zone));
}
