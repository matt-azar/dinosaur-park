//! Windowed benchmark with live simulation, animation and HUD. The default
//! paths and timing preserve the original showcase comparison.
const std = @import("std");
const park = @import("park");
const sdl = @import("rendering/gpu.zig").sdl;
const Shot = @import("shot.zig").Shot;
const bench = @import("../tests/benchmark.zig");
const walk = @import("../tests/benchmark_walk.zig");
const hz = @import("../integration/clock.zig").HZ;
const Text = []const u8;
const number = bench.number;
const print = std.debug.print;
const ns = std.time.ns_per_s;

pub const Options = struct {
    route: enum { showcase, overview, walk } = .showcase,
    speed: u8 = 1,
    seconds: ?u8 = null,
    warmup: ?u8 = null,
    output: ?Text = null,

    pub fn option(self: *Options, key: Text, value: Text) !void {
        const eq = std.mem.eql;
        if (eq(u8, key, "--route")) {
            self.route = std.meta.stringToEnum(@TypeOf(self.route), value) orelse return error.InvalidArguments;
        } else if (eq(u8, key, "--output") and self.output == null and value.len > 0) {
            self.output = value;
        } else {
            const n = std.fmt.parseInt(u8, value, 10) catch return error.InvalidArguments;
            if (n == 0 or n > 60) return error.InvalidArguments;
            if (eq(u8, key, "--warmup")) self.warmup = n else if (eq(u8, key, "--seconds")) self.seconds = n else if (eq(u8, key, "--speed") and (n == 1 or n == 2 or n == 4)) self.speed = n else return error.InvalidArguments;
        }
    }
};

const Frame = struct {
    tick: u64,
    time: u64,
    advance: u64,
    draw: u64,
    triangles: usize,
    calls: usize,
    visible: usize,
};

fn report(scene: anytype, frames: []const Frame, label: Text, presentation: Text, tick: u64, expected: u64, elapsed: u64, csv: ?*std.Io.Writer) !void {
    if (frames.len == 0 or scene.world.time.tick == tick) return error.BenchmarkDidNotAdvance;
    const a = scene.world.allocator;
    const times = try a.alloc(u64, frames.len);
    defer a.free(times);
    var advance: u64 = 0;
    var draw: u64 = 0;
    var triangles: u64 = 0;
    var calls: u64 = 0;
    var visible: u64 = 0;
    for (frames, 0..) |f, i| {
        times[i] = f.time;
        advance += f.advance;
        draw += f.draw;
        triangles += f.triangles;
        calls += f.calls;
        visible += f.visible;
        if (csv) |out| try out.print("{s},{d},{d},{d},{d},{d},{d},{d},{d}\n", .{ label, i + 1, f.tick, f.time, f.advance, f.draw, f.calls, f.triangles, f.visible });
    }
    const stat = bench.Stats.measure(times);
    const delta = scene.world.time.tick - tick;
    const n = frames.len;
    print("BENCH {s} {d}x{d} {s} frames={d} ticks={d} fps={d:.1} p95_us={d} p99_us={d} worst_us={d} over33ms={d} low1={d:.2} mean_us={d:.1} p50_us={d} elapsed_ms={d:.2} ticks_s={d:.2} dropped_ticks={d}\n", .{
        label, scene.width, scene.height, presentation, n, delta, number(n) * ns / number(elapsed), stat.p95 / 1000, stat.p99 / 1000, stat.worst / 1000, stat.spikes, stat.low1, stat.mean / 1000, stat.p50 / 1000, number(elapsed) / 1e6, number(delta) * ns / number(elapsed), expected -| delta,
    });
    print("MEAN {s} advance_us={d:.1} draw_submit_us={d:.1} model_calls={d} model_triangles={d} model_visible={d}\n", .{ label, number(advance) / number(n) / 1000, number(draw) / number(n) / 1000, calls / n, triangles / n, visible / n });
    scene.models.?.counts();
    bench.population(scene.world, "end");
    bench.memory();
}

fn uncapped(device: *sdl.SDL_GPUDevice, window: *sdl.SDL_Window) !Text {
    if (@hasDecl(sdl, "SDL_PROP_GPU_DEVICE_NAME_STRING")) {
        const name = sdl.SDL_GetStringProperty(sdl.SDL_GetGPUDeviceProperties(device), sdl.SDL_PROP_GPU_DEVICE_NAME_STRING, "unknown");
        print("GPU {s}\n", .{name});
    }
    for ([_]sdl.SDL_GPUPresentMode{ sdl.SDL_GPU_PRESENTMODE_IMMEDIATE, sdl.SDL_GPU_PRESENTMODE_MAILBOX }) |mode| {
        if (!sdl.SDL_WindowSupportsGPUPresentMode(device, window, mode)) continue;
        if (!sdl.SDL_SetGPUSwapchainParameters(device, window, sdl.SDL_GPU_SWAPCHAINCOMPOSITION_SDR, mode)) return error.PresentModeFailed;
        return if (mode == sdl.SDL_GPU_PRESENTMODE_IMMEDIATE) "immediate" else "mailbox";
    }
    return "vsync";
}

fn checkWindow(scene: anytype, window: *sdl.SDL_Window, measured: bool) !void {
    var event: sdl.SDL_Event = undefined;
    while (sdl.SDL_PollEvent(&event)) {
        if (event.type == sdl.SDL_EVENT_QUIT or (event.type == sdl.SDL_EVENT_KEY_DOWN and event.key.key == sdl.SDLK_ESCAPE)) return error.BenchmarkCanceled;
    }
    var w: c_int = 0;
    var h: c_int = 0;
    if (!sdl.SDL_GetWindowSizeInPixels(window, &w, &h) or w <= 0 or h <= 0 or sdl.SDL_GetWindowFlags(window) & sdl.SDL_WINDOW_MINIMIZED != 0) return error.NoWindowSize;
    if (measured and (scene.width != w or scene.height != h)) return error.BenchmarkResized;
    scene.width = @intCast(w);
    scene.height = @intCast(h);
}

pub fn run(scene: anytype, window: *sdl.SDL_Window, options: Options, started: u64) !void {
    const device = scene.renderer.device;
    const models = scene.models orelse return error.ModelsRequired;
    const world = scene.world;
    const presentation = try uncapped(device, window);
    try world.time.setSpeed(options.speed);
    // Include the first wave of model uploads in time to first presentation.
    try scene.draw(true);
    if (!sdl.SDL_WaitForGPUIdle(device)) return error.FrameWaitFailed;
    const loaded = sdl.SDL_GetTicksNS();
    const warmup: u64 = options.warmup orelse if (options.route == .showcase) @as(u8, 2) else 4;
    const seconds: u64 = options.seconds orelse if (options.route == .showcase) @as(u8, 5) else 12;
    const quality = @import("../ui/management/preferences.zig").presets[scene.ui.settings.quality];
    print("LOAD first_present_ms={d:.3} quality={s} speed={d} threads={d} warmup_s={d} seconds={d}\n", .{
        number(loaded - started) / 1e6, quality, options.speed, park.jobs.threads, warmup, seconds,
    });
    bench.population(world, "load");
    const home = scene.orbit;
    const a = world.allocator;
    var csv = std.Io.Writer.Allocating.init(a);
    defer csv.deinit();
    if (options.output != null) try csv.writer.writeAll("route,frame,tick,interval_ns,advance_ns,draw_submit_ns,model_calls,model_triangles,model_visible\n");
    const samples = try a.alloc(Frame, seconds * 2000);
    defer a.free(samples);
    const labels: []const Text = switch (options.route) {
        .showcase => &.{ "overview", "lakeside", "shops" },
        .overview => &.{"overview"},
        .walk => &.{"walk"},
    };
    for (labels, 0..) |label, index| {
        scene.orbit = home;
        switch (options.route) {
            .showcase => switch (index) {
                0 => {},
                1 => (Shot{ .camera = .{ 258, 4.19, 308, 19.8, 1.02, 0.18 } }).apply(&scene.orbit),
                else => (Shot{ .camera = .{ 217, 4.4, 101, 27, -0.84, 0.52 } }).apply(&scene.orbit),
            },
            .overview => {
                scene.orbit.distance = 150;
                scene.orbit.pitch = 0.95;
            },
            .walk => try walk.begin(world, seconds * hz * options.speed),
        }
        const yaw = scene.orbit.yaw;
        for ([_]u64{ warmup, seconds }, 0..) |duration, phase| {
            const measured = phase == 1;
            if (measured) bench.population(world, "start");
            const first = world.time.tick;
            const fraction = world.time.phase;
            const walked = world.owner.walked;
            var count: usize = 0;
            var dt: u64 = 0;
            var processed: u64 = 0;
            const begin = sdl.SDL_GetTicksNS();
            var previous = begin;
            while (previous - begin < duration * ns) {
                try checkWindow(scene, window, measured);
                const t: f32 = if (measured) @floatCast(number(previous - begin) / number(duration * ns)) else 0;
                switch (options.route) {
                    .walk => try walk.step(world, measured),
                    .overview => scene.orbit.yaw = 0.3 + 0.8 * t * t * (3 - 2 * t),
                    .showcase => scene.orbit.yaw = yaw + (t - 0.5) * 0.6,
                }
                const before = sdl.SDL_GetTicksNS();
                processed += dt;
                if (try scene.advance(@min(0.1, @as(f32, @floatFromInt(dt)) * 1e-9), dt, .benchmark, count)) return error.BenchmarkReloaded;
                const advanced = sdl.SDL_GetTicksNS();
                try scene.draw(true);
                const now = sdl.SDL_GetTicksNS();
                dt = now - previous;
                previous = now;
                if (!measured) continue;
                if (count == samples.len) return error.TooManyFrames;
                const batch = &models.batch;
                samples[count] = .{ .tick = world.time.tick, .time = dt, .advance = advanced - before, .draw = now - advanced, .triangles = batch.triangles, .calls = batch.calls, .visible = batch.visible.items.len - batch.shadow_only };
                count += 1;
            }
            if (!sdl.SDL_WaitForGPUIdle(device)) return error.FrameWaitFailed;
            if (!measured) continue;
            const elapsed = sdl.SDL_GetTicksNS() - begin;
            if (models.failures != 0) return error.MissingModels;
            if (options.route == .walk) try walk.finish(world, walked, world.time.tick - first);
            const expected = (fraction + processed * hz * options.speed) / ns;
            try report(scene, samples[0..count], label, presentation, first, expected, elapsed, if (options.output != null) &csv.writer else null);
        }
    }
    if (options.output) |path| try @import("../saves/save.zig").create(.cwd(), scene.io, path, csv.written());
}
