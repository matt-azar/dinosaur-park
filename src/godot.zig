//! The Zig game as a Godot GDExtension (0.5.0, docs/godot.md).
//! One `ParkHost` object is one game. It runs the simulation, interface and
//! presentation exactly as the SDL viewer and the browser do, and records
//! what to draw (src/godot/gpu.zig). godot/scripts/host.gd reads the record
//! and draws it with Godot in 0.3.1's look.
//!
//! The binding (src/godot/gdext.zig, gde.zig) is 0.3.1's, from
//! `shipping/godot` native/src. Methods take and return numbers and packed
//! arrays only, so text travels as bytes.
const std = @import("std");
const gd = @import("godot/gdext.zig");
const sdl = @import("sdl");
const park = @import("park");
const trace = park.trace;
const Scene = @import("view.zig").Scene;
const Session = @import("presentation/platform/session.zig").Session;
const sim = @import("game/simulation/simulation.zig");
const format = @import("saves/format.zig");
const title = @import("ui/management/title.zig");
const files = @import("ui/management/filing.zig");
const models = @import("presentation/models.zig");
const gpu = @import("godot/gpu.zig");
const policy = @import("godot/policy.zig");
const inputdiff = @import("godot/inputdiff.zig");
const ground_hash = @import("godot/ground_hash.zig");
const film = @import("godot/film.zig");

/// A Debug host links src/host_codec.zig (build.zig, integration/quick_codec.zig).
pub const quick_codec = true;
const ModelSlots = @import("godot/model_slots.zig");
const TerrainVis = @import("godot/terrain_vis.zig");
const web_audio = @import("web/audio.zig");
const types = @import("core/assets/model_data.zig");

/// Read by src/presentation/rendering/host.zig and src/web/sdl.zig.
/// src/godot_traced.zig (the -Dtracy root) repeats each root declaration.
pub const godot_host = true;
/// Enabled by tools/godot-native.sh when linking libogg/libvorbis.
pub const compact_audio = @hasDecl(sdl, "park_compact_audio");
pub const sdl_host = struct {
    pub fn clock() f64 {
        return @as(f64, @floatFromInt(std.Io.Clock.awake.now(io()).toNanoseconds())) / 1e6;
    }
    pub fn focused() bool {
        return window_focused;
    }
    pub fn capture(value: bool) void {
        pointer_captured = value;
    }
    pub fn copy(ptr: [*]const u8, len: usize) bool {
        if (suppress_copy) return true;
        const n = @min(len, pending_clipboard.len);
        if (n > 0) @memcpy(pending_clipboard[0..n], ptr[0..n]);
        pending_clipboard_len = n;
        has_pending_clipboard = true;
        return n == len;
    }
    pub fn chooseFile() void {
        pending_choose_file = true;
    }
    pub fn releaseMesh(value: *sdl.SDL_GPUBuffer) void {
        gpu.releaseMesh(value);
    }
};

/// The browser's Godot loads this library as a WebAssembly side module that
/// shares the engine's memory, so every allocation goes through the engine's
/// malloc (docs/handoffs/godot-web.md). Growing memory directly would collide
/// with it.
const browser = @import("builtin").cpu.arch.isWasm();
const alloc = if (browser) std.heap.c_allocator else std.heap.smp_allocator;
/// Read by std.heap.page_allocator: the engine's malloc in the browser.
pub const os = if (browser) struct {
    pub const heap = struct {
        pub const page_allocator = std.heap.c_allocator;
    };
} else struct {};
const exit_warning = "Save failed. Choose again to leave unsaved.";

var pointer_captured = false;
var window_focused = true;
var suppress_copy = false;
var pending_clipboard: [4096]u8 = undefined;
var pending_clipboard_len: usize = 0;
var has_pending_clipboard = false;
var pending_choose_file = false;
var pending_open_url: [2048]u8 = undefined;
var pending_open_url_len: usize = 0;
var has_pending_open_url = false;
var local_utc_offset: i32 = 0;

var scene: Scene = undefined;
var session: Session = undefined;
var renderer: gpu.Renderer = .{};
var booted = false;
var quitting = false;
var pending_close = false;
var loading_pending = false;
/// A park opened from the loading screen stays under it while Godot
/// compiles its shaders (`settle`): Godot's warm-up progress, 0 to 1, as
/// host.gd reports it each frame (`set_warm`), and the frames so far.
var settling = false;
var warm_progress: f32 = 1;
var settle_frames: u32 = 0;
var settle_first_world: u8 = 0;
/// Where the loading bar stands once the park is built. The rest is the
/// shader warm-up's (Matt, 2026-12-20: the bar sat at 92% through a 42 s
/// load, nearly all of it shaders compiling after the bar).
const built_progress: f32 = 0.45;
var boot_threads: usize = 1;
var boot_immediate: u8 = 0;
var save_buf: [1024]u8 = undefined;
var save_len: usize = 0;
var showcase_buf: [1024]u8 = undefined;
var starter_buf: [1024]u8 = undefined;

var fps_sample_ns: i128 = 0;
var fps_frames: u32 = 0;
/// The latest frame's Zig split for the console (godot/scripts/diagnostics.gd):
/// input, simulation, drawing, static mesh rebuild, ticks stepped, autosave.
var diag: struct { input_ns: u64 = 0, sim_ns: u64 = 0, draw_ns: u64 = 0, rebuild_ns: u64 = 0, ticks: u64 = 0 } = .{};
var last_group_count: usize = 0;
var last_cache_count: usize = 0;

var failure: [128]u8 = undefined;
var failure_len: usize = 0;
/// The step of `boot` under way, named in `error_text()` when it fails.
var boot_stage: []const u8 = "";
var root_path: [1024:0]u8 = @splat(0);

fn io() std.Io {
    const base = std.Io.Threaded.global_single_threaded.io();
    if (!browser) return base;
    return web_io.wrap(base);
}

/// Two gaps in Zig's std.Io over Emscripten, the browser's C library:
/// it has no directory reading, and the browser's file system has no hard
/// links, which std's rename-without-replacing uses (saves are written to a
/// temporary name and then linked into place). getdents fills Linux's
/// dirent64 layout, so directories are read the way std reads them on
/// Linux. Rename-without-replacing checks for the name, then renames: one
/// game in one tab writes its profile. The rest is std's.
const web_io = if (!browser) struct {} else struct {
    var vtable: std.Io.VTable = undefined;
    var ready = false;
    extern fn getdents(fd: c_int, buf: [*]u8, len: usize) c_int;
    extern fn lseek(fd: c_int, offset: i64, whence: c_int) i64;
    extern fn faccessat(fd: c_int, path: [*:0]const u8, mode: c_int, flags: c_int) c_int;

    fn wrap(base: std.Io) std.Io {
        if (!ready) {
            vtable = base.vtable.*;
            vtable.dirRead = dirRead;
            vtable.dirRenamePreserve = renamePreserve;
            ready = true;
        }
        return .{ .userdata = base.userdata, .vtable = &vtable };
    }

    fn renamePreserve(userdata: ?*anyopaque, old_dir: std.Io.Dir, old_sub_path: []const u8, new_dir: std.Io.Dir, new_sub_path: []const u8) std.Io.Dir.RenamePreserveError!void {
        var name: [std.fs.max_path_bytes:0]u8 = undefined;
        if (new_sub_path.len >= name.len) return error.NameTooLong;
        @memcpy(name[0..new_sub_path.len], new_sub_path);
        name[new_sub_path.len] = 0;
        if (faccessat(new_dir.handle, &name, 0, 0) == 0) return error.PathAlreadyExists;
        std.Io.Threaded.global_single_threaded.io().vtable.dirRename(userdata, old_dir, old_sub_path, new_dir, new_sub_path) catch |err| return switch (err) {
            error.IsDir, error.NotDir, error.DirNotEmpty => error.Unexpected,
            else => |e| e,
        };
    }

    const Dirent = extern struct { ino: u64 align(1), off: i64 align(1), reclen: u16 align(1), kind: u8, name: [1]u8 };

    fn dirRead(_: ?*anyopaque, dr: *std.Io.Dir.Reader, buffer: []std.Io.Dir.Entry) std.Io.Dir.Reader.Error!usize {
        var count: usize = 0;
        while (count < buffer.len) {
            if (dr.end == dr.index) {
                // Refill only before handing out names that point into it.
                if (count != 0) break;
                if (dr.state == .reset) {
                    if (lseek(dr.dir.handle, 0, 0) < 0) return error.Unexpected;
                    dr.state = .reading;
                }
                const n = getdents(dr.dir.handle, dr.buffer.ptr, dr.buffer.len);
                if (n < 0) return switch (std.c._errno().*) {
                    @backingInt(std.c.E.NOENT) => blk: {
                        dr.state = .finished;
                        break :blk 0;
                    },
                    @backingInt(std.c.E.ACCES) => error.AccessDenied,
                    else => error.Unexpected,
                };
                if (n == 0) {
                    dr.state = .finished;
                    return 0;
                }
                dr.index = 0;
                dr.end = @intCast(n);
            }
            const entry: *align(1) const Dirent = @ptrCast(&dr.buffer[dr.index]);
            dr.index += entry.reclen;
            const name_ptr: [*]u8 = @ptrCast(@constCast(&entry.name));
            const padded = name_ptr[0 .. entry.reclen - @offsetOf(Dirent, "name")];
            const len = std.mem.findScalar(u8, padded, 0) orelse padded.len;
            const name = name_ptr[0..len :0];
            if (std.mem.eql(u8, name, ".") or std.mem.eql(u8, name, "..")) continue;
            buffer[count] = .{
                .name = name,
                .kind = switch (entry.kind) {
                    4 => .directory,
                    8 => .file,
                    10 => .sym_link,
                    else => .unknown,
                },
                .inode = @intCast(entry.ino),
            };
            count += 1;
        }
        return count;
    }
};

fn fail(err: anyerror) i64 {
    const name = @errorName(err);
    const text = if (boot_stage.len > 0)
        std.fmt.bufPrint(&failure, "{s} ({s})", .{ name, boot_stage }) catch name
    else
        name;
    failure_len = @min(text.len, failure.len);
    if (text.ptr != &failure) @memcpy(failure[0..failure_len], text[0..failure_len]);
    boot_stage = "";
    return 1;
}

fn copyBuf(dst: []u8, src: []const u8) ![]const u8 {
    if (src.len > dst.len) return error.NameTooLong;
    @memcpy(dst[0..src.len], src);
    return dst[0..src.len];
}

fn resetFps() void {
    fps_sample_ns = 0;
    fps_frames = 0;
}

/// `key=value` lines from host.gd.
const Config = struct {
    root: []const u8 = ".",
    profile: []const u8 = "godot-profile",
    /// 0.3's saves folder, offered for import in Load park.
    old_saves: []const u8 = "",
    save: []const u8 = "",
    showcase: []const u8 = "",
    starter: []const u8 = "",
    models: []const u8 = "",
    width: u32 = 1280,
    height: u32 = 720,
    quality: ?u8 = null,
    threads: usize = 1,
    mute: u8 = 0,
    immediate: u8 = 0,
    utc_offset: i32 = 0,

    fn parse(text: []const u8) !Config {
        var c: Config = .{};
        var lines = std.mem.tokenizeScalar(u8, text, '\n');
        while (lines.next()) |line| {
            const eq = std.mem.indexOfScalar(u8, line, '=') orelse continue;
            const key = line[0..eq];
            const value = line[eq + 1 ..];
            if (std.mem.eql(u8, key, "root")) c.root = value;
            if (std.mem.eql(u8, key, "profile")) c.profile = value;
            if (std.mem.eql(u8, key, "old_saves")) c.old_saves = value;
            if (std.mem.eql(u8, key, "save")) c.save = value;
            if (std.mem.eql(u8, key, "showcase")) c.showcase = value;
            if (std.mem.eql(u8, key, "starter")) c.starter = value;
            if (std.mem.eql(u8, key, "models")) c.models = value;
            if (std.mem.eql(u8, key, "width")) c.width = try std.fmt.parseInt(u32, value, 10);
            if (std.mem.eql(u8, key, "height")) c.height = try std.fmt.parseInt(u32, value, 10);
            if (std.mem.eql(u8, key, "quality")) c.quality = try std.fmt.parseInt(u8, value, 10);
            if (std.mem.eql(u8, key, "threads")) c.threads = try std.fmt.parseInt(usize, value, 10);
            if (std.mem.eql(u8, key, "mute")) c.mute = try std.fmt.parseInt(u8, value, 10);
            if (std.mem.eql(u8, key, "immediate")) c.immediate = try std.fmt.parseInt(u8, value, 10);
            if (std.mem.eql(u8, key, "utc_offset")) c.utc_offset = try std.fmt.parseInt(i32, value, 10);
        }
        return c;
    }
};

fn boot(text: []const u8) !void {
    trace.startup();
    boot_stage = "starting";
    const c = try Config.parse(text);
    if (c.root.len >= root_path.len) return error.NameTooLong;
    @memcpy(root_path[0..c.root.len], c.root);
    root_path[c.root.len] = 0;
    // Assets, speech and the model pack are read relative to the repository.
    if (std.c.chdir(&root_path) != 0) return error.RootUnavailable;

    local_utc_offset = c.utc_offset;
    boot_threads = @max(1, c.threads);
    boot_immediate = c.immediate;
    quitting = false;
    pending_close = false;
    loading_pending = false;
    window_focused = true;
    pointer_captured = false;
    has_pending_clipboard = false;
    pending_clipboard_len = 0;
    pending_choose_file = false;
    has_pending_open_url = false;
    pending_open_url_len = 0;
    resetFps();

    const save_slice = try copyBuf(&save_buf, c.save);
    save_len = save_slice.len;

    boot_stage = "reading staff stories";
    const io_ = io();
    var staff = try std.Io.Dir.cwd().openDir(io_, "assets/staff", .{});
    defer staff.close(io_);
    try @import("game/missions/story.zig").load(alloc, io_, staff);
    boot_stage = "reading the advisers";
    var advice = try std.Io.Dir.cwd().openDir(io_, "assets/dave", .{});
    defer advice.close(io_);
    try @import("game/advisers/advisers.zig").load(alloc, io_, advice);
    boot_stage = "opening the profile";
    const profile = try std.Io.Dir.cwd().createDirPathOpen(io_, c.profile, .{ .open_options = .{ .iterate = true } });
    scene = .{
        .world = &session.world,
        .session = &session,
        .window = &sdl.window,
        .io = io_,
        .profile = profile,
        .legacy = @import("import_park.zig").oldSaves(io_, c.old_saves),
        .width = @max(1, c.width),
        .height = @max(1, c.height),
        .mesh = @import("presentation/rendering/mesh.zig").Mesh.init(alloc),
        .orbit = .{ .target = @splat(0), .distance = 12, .extent = 32 },
        .renderer = &renderer,
    };
    sdl.window = .{ .width = @intCast(scene.width), .height = @intCast(scene.height) };
    scene.ui.at_title = true;
    // The park's notices, refused commands, rebuilds and the herd on
    // stderr; the frame figures come from godot/scripts/diagnostics.gd.
    // PARK_CONSOLE=0 turns both off.
    scene.console.enabled = if (std.c.getenv("PARK_CONSOLE")) |v| !std.mem.eql(u8, std.mem.span(v), "0") else true;
    if (c.showcase.len > 0) scene.lobby.showcase = try copyBuf(&showcase_buf, c.showcase);
    if (c.starter.len > 0) scene.lobby.starter = try copyBuf(&starter_buf, c.starter);
    // The title's short Credits page (Matt, 2026-12-21). Packages ship it
    // as credits.txt beside the full LICENSES.txt. ./play runs from the
    // repository.
    scene.lobby.notices_path = for ([_][]const u8{ "credits.txt", "assets/licenses/credits-page.txt" }) |path| {
        std.Io.Dir.cwd().access(io_, path, .{}) catch continue;
        break path;
    } else "credits.txt";
    boot_stage = "reading settings";
    scene.ui.settings = @import("ui/management/preferences.zig").Preferences.load(io_, profile) catch .{};
    if (c.quality) |q| scene.ui.settings.preset(q);
    if (browser) {
        // The browser edition: Small and Medium islands, conversations as
        // text without recorded voices (src/web.zig does the same).
        const edition = @import("web/edition.zig");
        scene.ui.settings.island_size = edition.selected(scene.ui.settings.island_size);
        scene.ui.settings.audio.vol_speech = 0;
        scene.ui.settings.audio.manager_voice = false;
        scene.ui.settings.audio.guest_remarks = false;
    }
    scene.records_active = true;
    scene.ui.awards = @import("game/progression/achievements.zig").State.load(alloc, io_, profile) catch |err| blk: {
        scene.records_active = false;
        std.log.warn("Profile records are unreadable ({s}). Preserving the original file.", .{@errorName(err)});
        scene.ui.message("Achievement file unavailable. Records are read only.");
        break :blk .{};
    };
    boot_stage = "loading sounds";
    if (c.mute == 1) scene.audio.initText(alloc, io_, "assets") else scene.audio.init(alloc, io_, "assets");
    boot_stage = "preparing the interface";
    try gpu.uploadAtlas();
    try title.stage(&renderer, &scene.mesh);
    boot_stage = "opening the model pack";
    if (c.models.len > 0) scene.models = try models.Library.open(alloc, io_, c.models, &renderer);

    boot_stage = "opening the title";
    if (save_len == 0) {
        try scene.lobby.refresh(.{ .dir = profile, .alloc = alloc, .io = io_ });
        var seed: u64 = undefined;
        io_.random(std.mem.asBytes(&seed));
        for (0..@as(usize, @intCast(seed % models.Exhibit.count))) |_| scene.lobby.exhibit.cycle(true);
        scene.lobby.clock.reset(sdl.SDL_GetTicksNS(), seed);
        syncPolicyAndMeta();
        try scene.lobby.draw(&scene, 0);
    } else if (boot_immediate == 1) {
        scene.lobby.pending = .{ .path = save_buf[0..save_len] };
        var init: std.process.Init = undefined;
        init.io = io_;
        init.gpa = alloc;
        try scene.enter(init, .{ .file = save_buf[0..save_len], .threads = boot_threads });
        save_len = 0;
    } else {
        scene.lobby.pending = .{ .path = save_buf[0..save_len] };
        var seed: u64 = undefined;
        io_.random(std.mem.asBytes(&seed));
        scene.lobby.clock.reset(sdl.SDL_GetTicksNS(), seed);
        loading_pending = true;
        try title.loading(&scene, 0.08, "Painting textures");
    }
    boot_stage = "";
    booted = true;
}

fn enterPending() !void {
    const file = save_buf[0..save_len];
    var init: std.process.Init = undefined;
    init.io = io();
    init.gpa = alloc;
    scene.enter(init, .{ .file = file, .threads = boot_threads }) catch |err| {
        save_len = 0;
        if (!scene.ui.at_title) return err;
        files.report(&scene, err);
        try title.stage(&renderer, &scene.mesh);
        resetFps();
        return;
    };
    save_len = 0;
    last_group_count = 0;
    last_cache_count = 0;
    resetFps();
}

fn saveOnExit() bool {
    files.save(&scene, .exit, null, "") catch |err| {
        if (scene.failed_exit == scene.returning and scene.ui.remaining > 0 and
            std.mem.eql(u8, scene.ui.notice[0..scene.ui.notice_len], exit_warning)) return true;
        scene.failed_exit = scene.returning;
        scene.returning = false;
        files.report(&scene, err);
        scene.ui.message(exit_warning);
        scene.ui.menu = .game;
        scene.overlay = true;
        return false;
    };
    return true;
}

fn step(seconds: f64) !void {
    if (quitting) return;
    const frame_zone = trace.zone(@src(), "Zig frame");
    defer frame_zone.end();
    if (!try scene.fitWindow(&sdl.window)) return;
    const dt: f32 = @floatCast(@min(0.1, @max(0, seconds)));
    const elapsed: u64 = @intFromFloat(@min(0.25, @max(0, seconds)) * 1e9);

    const close_requested = pending_close;
    pending_close = false;
    if (close_requested and loading_pending) {
        loading_pending = false;
        quitting = true;
        return;
    }
    if (close_requested and settling) {
        settling = false;
        scene.cover = null;
        quitting = true;
        return;
    }
    if (loading_pending) {
        loading_pending = false;
        const zone = trace.zone(@src(), "Open park");
        defer zone.end();
        try enterPending();
        if (scene.active and !scene.ui.at_title) {
            settling = true;
            warm_progress = 0;
            settle_frames = 0;
            settle_first_world = scene.lobby.clock.first_world;
            scene.lobby.clock.first_world = 0;
            try settle();
        }
        return;
    }
    if (settling) return settle();

    diag = .{};
    const t_input = clockNs();
    const keep_going = blk: {
        const input_zone = trace.zone(@src(), "Input");
        defer input_zone.end();
        break :blk try scene.events(&sdl.window, dt);
    };
    diag.input_ns = clockNs() -| t_input;
    if (!keep_going or close_requested) {
        if (keep_going and close_requested) scene.returning = false;
        if (scene.active and !scene.ui.at_title) {
            if (!saveOnExit()) return;
            const was_returning = scene.returning;
            try scene.leave();
            resetFps();
            if (!was_returning) quitting = true;
        } else {
            quitting = true;
        }
        return;
    }

    if (scene.lobby.pending != null) {
        if (boot_immediate == 0) {
            loading_pending = true;
            // 0.3.1's stage label: a new island is sown, a saved park rebuilt.
            if (scene.lobby.pending.? == .fresh)
                try title.loading(&scene, 0.25, "Sowing the forests")
            else
                try title.loading(&scene, 0.25, "Rebuilding the park");
            return;
        }
        try enterPending();
    }

    if (scene.ui.at_title) {
        const zone = trace.zone(@src(), "Title screen");
        defer zone.end();
        scene.audio.frame(scene.ui.settings.audio, null, scene.orbit);
        syncPolicyAndMeta();
        try scene.lobby.draw(&scene, dt);
        return;
    }

    const tick_before = scene.world.time.tick;
    const t_sim = clockNs();
    {
        const sim_zone = trace.zone(@src(), "Simulation");
        defer sim_zone.end();
        if (try scene.advance(dt, elapsed, .interactive, 0)) resetFps();
    }
    diag.sim_ns = clockNs() -| t_sim;
    diag.ticks = scene.world.time.tick -| tick_before;
    trace.plot("Ticks a frame", @floatFromInt(diag.ticks));
    const now = std.Io.Clock.awake.now(io()).toNanoseconds();
    if (fps_sample_ns == 0) fps_sample_ns = now;
    if (now - fps_sample_ns >= 500_000_000) {
        scene.ui.submissions = renderer.stats;
        const span_ns = now - fps_sample_ns;
        scene.ui.fps = @intCast(@as(u128, fps_frames) * 1_000_000_000 / @as(u128, @intCast(span_ns)));
        fps_frames = 0;
        fps_sample_ns = now;
    }
    fps_frames += 1;
    syncPolicyAndMeta();
    scene.console.rebuild_ns = 0;
    const t_draw = clockNs();
    {
        const draw_zone = trace.zone(@src(), "Scene draw");
        defer draw_zone.end();
        try scene.draw(true);
    }
    diag.draw_ns = clockNs() -| t_draw;
    diag.rebuild_ns = scene.console.rebuild_ns;
    scene.console.periodic(scene.world, clockNs());
}

/// One frame of a newly opened park under the loading screen. The park is
/// drawn (Godot compiles its shaders behind the screen) but neither steps
/// nor takes input. Ends once Godot's warm-up is done; the first park
/// frames then count toward the `[loading]` line as before.
fn settle() !void {
    const zone = trace.zone(@src(), "Settle park");
    defer zone.end();
    var ev: sdl.SDL_Event = undefined;
    while (sdl.SDL_PollEvent(&ev)) {}
    settle_frames += 1;
    const now = sdl.SDL_GetTicksNS();
    if (settle_frames > 1 and warm_progress >= 1) {
        settling = false;
        scene.cover = null;
        scene.lobby.clock.first_world = settle_first_world;
        scene.lobby.clock.frame(now, "First park frames");
        resetFps();
        try scene.draw(true);
        return;
    }
    if (settle_frames == 1) {
        // The park's first drawing loads the models in view: a frame of its
        // own, so the bar moves between it and building the park.
        try title.loading(&scene, (0.25 + built_progress) * 0.5, "Laying the turf");
        return;
    }
    scene.lobby.clock.frame(now, if (settle_frames == 2) "Bringing in the animals" else "Lighting the park");
    scene.cover = built_progress + (1 - built_progress) * std.math.clamp(warm_progress, 0, 1);
    try scene.draw(true);
}

/// Zones the Godot scripts opened and have not ended (traceBegin).
var script_zones: [16]trace.Zone = undefined;
var script_zone_count: usize = 0;

fn clockNs() u64 {
    return @intCast(@max(0, std.Io.Clock.awake.now(io()).toNanoseconds()));
}

fn deinitModels(lib: *models.Library) void {
    const a = lib.a;
    const b = &lib.batch;
    for (b.groups.items) |g| {
        if (g.vertices.gpu) |buf| gpu.releaseMesh(buf);
        a.free(g.surfaces);
        for (&g.ranges) |*range| range.placements.deinit(a);
        g.offscreen.deinit(a);
        a.destroy(g);
    }
    b.groups.deinit(a);
    b.terrain.deinit();
    b.textures.deinit(a);
    b.visible.deinit(a);
    b.bones.deinit(a);
    lib.stock.deinit(a);
    var animals = lib.herd.valueIterator();
    while (animals.next()) |animal| {
        if (animal.far.skin.len > 0) a.free(animal.far.skin);
        animal.far = .{};
    }
    lib.herd.deinit(a);
    lib.crowd.deinit(a);
    lib.cabins.deinit(a);
    lib.axles.deinit(a);
    lib.bridges.shapes.deinit(a);
    lib.fixed.deinit(a);
    lib.sliding.deinit(a);
    lib.cache.deinit(a);
    lib.textures.deinit(a);
    lib.arena.deinit();
    if (lib.interiors) |*store| store.deinit();
    if (lib.wildlife) |*store| store.deinit();
    if (lib.outpost) |*store| store.deinit();
    if (lib.camp_pack) |*store| store.deinit();
    if (lib.scenery_levels) |*store| store.deinit();
    lib.store.deinit();
    a.destroy(lib);
}

fn shutdownHost() void {
    defer trace.shutdown();
    inputdiff.end();
    if (!booted) {
        Part.deinit();
        renderer.deinit();
        gpu.releaseForShutdown();
        return;
    }
    // An autosave still writing finishes before the process ends.
    @import("ui/management/filing.zig").settle(&scene);
    // Mirror Scene.pinballRecord(false) (private in src/view.zig).
    if (scene.ui.pinball.high > scene.ui.pinball.saved) {
        if (scene.profile) |dir| {
            @import("ui/office/pinball_scores.zig").sync(&scene.ui.pinball, scene.io, dir) catch {
                scene.ui.pinball.save_failed = true;
            };
        }
    }
    @import("presentation/lake_step.zig").finish(&scene);
    scene.audio.deinit();
    files.close(&scene);
    scene.lobby.deinit(alloc);
    if (scene.active) {
        session.deinit();
        scene.active = false;
    }
    scene.mesh.deinit();
    scene.ui.map.deinit();
    park.world.shutdown();
    if (scene.models) |lib| {
        renderer.models = null;
        deinitModels(lib);
        scene.models = null;
    }
    if (scene.profile) |dir| {
        dir.close(io());
        scene.profile = null;
    }
    Part.deinit();
    renderer.deinit();
    gpu.releaseForShutdown();
    booted = false;
    quitting = false;
    pending_close = false;
    loading_pending = false;
    save_len = 0;
    last_group_count = 0;
    last_cache_count = 0;
    resetFps();
}

/// The trading-day fraction the scene lit this frame with (0.3.1's
/// Game.day_time: 6:00 + 16 h × phase). Above 1 during a reserve night.
fn dayPhase() f32 {
    if (!scene.active) return 0.3;
    if (scene.capture) |shot| if (shot.light_time) |t| return t;
    const cat = &(scene.world.catalog orelse return 0.3);
    const day = @import("game/economy/economy.zig").dayTicks(cat.data());
    const reserve = @import("game/survival/reserve.zig");
    const time = scene.world.time;
    const span = if (scene.world.isReserve()) reserve.dayTicks(scene.world) else day;
    if (day == 0 or span == 0) return 0.3;
    const t = time.tick % span;
    return @floatCast((@as(f64, @floatFromInt(t)) + time.alpha()) / @as(f64, @floatFromInt(day)));
}

fn nightFactors(phase: f32) struct { night: f32, deep: f32 } {
    if (phase < 1.0) return .{ .night = policy.nightAt(phase), .deep = 0.0 };
    const night_length: f32 = 240.0;
    const day_secs: f32 = if (scene.active) blk: {
        const cat = &(scene.world.catalog orelse break :blk 480.0);
        const day = @import("game/economy/economy.zig").dayTicks(cat.data());
        const hz = @import("integration/clock.zig").HZ;
        break :blk @as(f32, @floatFromInt(day)) / @as(f32, @floatFromInt(hz));
    } else 480.0;
    const elapsed_night = (phase - 1.0) * day_secs;
    const night_left = night_length - elapsed_night;
    return .{ .night = 1.0, .deep = policy.deepNight(night_left, night_length) };
}

fn isWalking() bool {
    if (!scene.active) return false;
    return switch (scene.world.owner.mode) {
        .foot, .deck, .room, .sitting => true,
        else => false,
    };
}

fn syncGroupMeta() void {
    const lib = scene.models orelse return;
    const group_count = lib.batch.groups.items.len;
    const cache_count = lib.cache.count();
    if (group_count == last_group_count and cache_count == last_cache_count) return;
    last_group_count = group_count;
    last_cache_count = cache_count;
    var it = lib.cache.iterator();
    while (it.next()) |entry| {
        const asset = entry.value_ptr.* orelse continue;
        const meta = policy.classify(entry.key_ptr.*, asset.extent, asset.level_error_m);
        gpu.frame.setGroupMeta(asset.group, meta);
        if (asset.close_tree) |g| gpu.frame.setGroupMeta(g, meta);
        if (asset.distant_tree) |g| gpu.frame.setGroupMeta(g, meta);
        if (asset.cluster) |g| gpu.frame.setGroupMeta(g, meta);
        if (asset.mid_tree) |g| gpu.frame.setGroupMeta(g, meta);
        if (asset.low_tree) |g| gpu.frame.setGroupMeta(g, meta);
    }
    if (lib.snag) |g| gpu.frame.setGroupMeta(g, .{ .role = .tree, .tree_index = null, .world_mode = 0, .extent = 2.0 });
    if (lib.beam) |g| gpu.frame.setGroupMeta(g, .{ .role = .road_bridge, .world_mode = 2, .extent = 1.0 });
    if (lib.foot_shadow) |g| gpu.frame.setGroupMeta(g, .{ .role = .effect, .world_mode = 0, .extent = 1.0 });
    for (lib.tires) |maybe_tire| {
        if (maybe_tire) |g| gpu.frame.setGroupMeta(g, .{ .role = .vehicle, .world_mode = 1, .extent = 0.5 });
    }
}

fn syncPolicyAndMeta() void {
    syncGroupMeta();
    const s = &scene.ui.settings;
    const phase = dayPhase();
    const nf = nightFactors(phase);
    const in_room = scene.active and scene.world.owner.mode == .room;
    const eye_y: f32 = if (scene.capture) |shot|
        (if (shot.camera) |cam| cam[1] else if (in_room) -90.0 else 0.0)
    else if (in_room)
        -90.0
    else
        0.0;
    const fov_deg: f32 = if (scene.capture) |shot|
        (shot.fov orelse scene.orbit.vertical_fov)
    else
        scene.orbit.vertical_fov;
    const shot_cam: ?[3]f32 = if (scene.capture) |shot|
        (if (shot.camera) |cam| .{ cam[0], cam[1], cam[2] } else null)
    else
        null;
    const focus: [3]f32 = shot_cam orelse if (isWalking())
        .{ @floatCast(scene.world.owner.x), 0.0, @floatCast(scene.world.owner.z) }
    else
        scene.orbit.target;
    gpu.frame.policy_ctx = .{
        .active = scene.active and !scene.ui.at_title and !loading_pending and eye_y > -60.0,
        .quality = s.quality,
        .shadow = s.shadow,
        .view_range = s.view_range,
        .walking = isWalking(),
        .fov_deg = @max(20.0, fov_deg),
        .viewport_h = @floatFromInt(@max(1, sdl.window.height)),
        .night = nf.night,
        .deep_night = nf.deep,
        .focus = focus,
    };
}

const digest_fields = [_][]const u8{
    "buildings", "finance", "visits", "operations", "research", "progress", "advisers", "owner", "story", "survival", "scenario", "park_log", "gates", "climate", "lakes",
};
comptime {
    if (digest_fields.len != format.optional_fields.len) @compileError("incomplete digest");
    for (format.optional_fields) |name| {
        var count: usize = 0;
        for (digest_fields) |field| count += @intFromBool(std.mem.eql(u8, field, name));
        if (count != 1) @compileError("expected one digest field for " ++ name);
    }
}

fn digestBytes(bytes: []const u8) ![32]u8 {
    const snapshot = try format.Capture.parse(bytes);
    var hash = std.crypto.hash.sha2.Sha256.init(.{});
    hash.update(bytes[0..32]);
    for ([_][]const u8{ snapshot.map, snapshot.scenery, snapshot.entities, snapshot.guests, snapshot.dinos }) |section| {
        var size: [4]u8 = undefined;
        std.mem.writeInt(u32, &size, @intCast(section.len), .little);
        hash.update(&size);
        hash.update(section);
    }
    hash.update(snapshot.commands);
    hash.update(snapshot.catalog);
    inline for (digest_fields) |field| hash.update(@field(snapshot, field));
    var out: [32]u8 = undefined;
    hash.final(&out);
    return out;
}

fn runCheckStep() !void {
    if (!scene.active) return error.NoActivePark;
    const initial = try scene.world.digest(alloc);
    scene.overlay = false;
    syncPolicyAndMeta();
    try scene.draw(false);
    syncPolicyAndMeta();
    try scene.draw(true);
    const after = try scene.world.digest(alloc);
    if (!std.mem.eql(u8, &initial, &after)) return error.DrawingChangedSimulation;
    _ = try scene.keyboard(sdl.SDLK_H);
    syncPolicyAndMeta();
    try scene.draw(true);
    _ = try scene.keyboard(sdl.SDLK_H);
    _ = try scene.keyboard(sdl.SDLK_1);
    const tick = scene.world.time.tick;
    const phase = scene.world.time.phase;
    for (0..60) |i| try scene.world.frame(sim.frameDuration(i, 60));
    if (scene.world.time.tick != tick + 15 or scene.world.time.phase != phase) return error.ClockMismatch;
    syncPolicyAndMeta();
    try scene.draw(true);
    _ = try scene.keyboard(sdl.SDLK_TAB);
    _ = try scene.keyboard(sdl.SDLK_H);
    syncPolicyAndMeta();
    try scene.draw(true);
    _ = try scene.keyboard(sdl.SDLK_M);
    syncPolicyAndMeta();
    try scene.draw(true);
}

fn runWindowTestStep() !void {
    if (!scene.active) return error.NoActivePark;
    for (0..6) |i| {
        const dt: f32 = 1.0 / 30.0;
        const elapsed = sim.frameDuration(i, 30);
        _ = try scene.events(&sdl.window, dt);
        _ = try scene.advance(dt, elapsed, .window_test, i);
        _ = try scene.fitWindow(&sdl.window);
        syncPolicyAndMeta();
        try scene.draw(true);
        switch (i + 1) {
            1 => {
                sdl.window.width = 736;
                sdl.window.height = 464;
            },
            // Mirror src/view.zig:3325-3331 and Scene.key (lines 1256, 1279).
            2 => scene.orbit.nextAnimal(scene.world),
            3 => {
                scene.world.time.pause();
                try scene.world.step();
            },
            4 => try scene.world.time.setSpeed(4),
            5 => scene.orbit.overview(),
            6 => {},
            else => unreachable,
        }
    }
    if (scene.world.time.speed != 4 or scene.world.time.paused) return error.WindowCheckFailed;
}

fn matchesAction(action: @import("ui/hud/hud.zig").Action, tag: []const u8) bool {
    const eq = std.mem.eql;
    if (eq(u8, tag, "new")) return action == .title and action.title == .new;
    if (eq(u8, tag, "continue")) return action == .title and action.title == .resume_park;
    if (eq(u8, tag, "showcase")) return action == .title and action.title == .showcase;
    if (eq(u8, tag, "starter")) return action == .title and action.title == .starter;
    if (eq(u8, tag, "quit")) return action == .quit;
    if (eq(u8, tag, "settings")) return action == .title and action.title == .settings;
    if (eq(u8, tag, "credits")) return action == .title and action.title == .credits;
    if (eq(u8, tag, "close")) return action == .close;
    if (eq(u8, tag, "island_park")) return action == .island and action.island == .mode and action.island.mode == .park;
    if (eq(u8, tag, "island_reserve")) return action == .island and action.island == .mode and action.island.mode == .reserve;
    if (eq(u8, tag, "island_sizes")) return action == .island and action.island == .sizes;
    if (eq(u8, tag, "island_size_128")) return action == .island and action.island == .size and action.island.size == 128;
    if (eq(u8, tag, "island_edit")) return action == .island and action.island == .edit;
    if (eq(u8, tag, "island_start")) return action == .island and action.island == .start;
    if (eq(u8, tag, "welcome_park")) return action == .welcome and action.welcome == .park;
    if (eq(u8, tag, "welcome_stock")) return action == .welcome and action.welcome == .stock;
    if (eq(u8, tag, "menu")) return action == .menu;
    if (eq(u8, tag, "confirm_quit")) return action == .menu_action and action.menu_action == .confirm_quit;
    if (eq(u8, tag, "to_title")) return action == .to_title;
    if (eq(u8, tag, "quicksave")) return action == .quicksave;
    if (eq(u8, tag, "finances")) return action == .key and action.key == sdl.SDLK_F;
    if (eq(u8, tag, "dinosaurs")) return action == .dinosaurs;
    return false;
}

fn msOf(ns: u64) f64 {
    return @as(f64, @floatFromInt(ns)) * 1e-6;
}
/// The model draw slots' own record (item-212) and this frame's rows for it.
var model_slots: ModelSlots.Slots = .{ .gpa = alloc };
var model_rows: std.ArrayList(f32) = .empty;
/// The ground cover chunks' visibility record (item-214).
var cover_vis: TerrainVis.Vis = .{ .gpa = alloc };

fn floats(n: usize) gd.PackedFloat32Array {
    var out = gd.PackedFloat32Array.init();
    out.resize(n);
    return out;
}
fn ints(n: usize) gd.PackedInt32Array {
    var out = gd.PackedInt32Array.init();
    out.resize(n);
    return out;
}
fn bytesOf(data: []const u8) gd.PackedByteArray {
    var out = gd.PackedByteArray.init();
    out.resize(data.len);
    if (data.len > 0) @memcpy(out.itemsMut(), data);
    return out;
}
fn idList(list: *std.ArrayList(u32)) gd.PackedInt32Array {
    var out = ints(list.items.len);
    for (out.itemsMut(), list.items) |*o, id| o.* = @intCast(id);
    list.clearRetainingCapacity();
    return out;
}

/// A compacted piece of a mesh: one surface at one level of detail.
const Part = struct {
    var key: [3]u32 = .{ 0, 0, 0 };
    var list: std.ArrayList(types.Vertex) = .empty;
    var indices: std.ArrayList(i32) = .empty;
    var remap: std.AutoHashMapUnmanaged(u32, i32) = .empty;

    fn deinit() void {
        list.deinit(alloc);
        indices.deinit(alloc);
        remap.deinit(alloc);
        list = .empty;
        indices = .empty;
        remap = .empty;
        key = .{ 0, 0, 0 };
    }

    fn build(mesh: i64, first: i64, count: i64) ![]const types.Vertex {
        const k: [3]u32 = .{ @intCast(mesh), @intCast(first), @intCast(count) };
        if (std.mem.eql(u32, &key, &k)) return list.items;
        list.clearRetainingCapacity();
        indices.clearRetainingCapacity();
        remap.clearRetainingCapacity();
        key = .{ 0, 0, 0 };
        if (k[0] == 0 or k[0] > gpu.frame.meshes.items.len) return error.UnknownMesh;
        const m = gpu.frame.meshes.items[k[0] - 1] orelse return error.ReleasedMesh;
        if (k[1] + k[2] > m.indices.len) return error.RangeOutsideMesh;
        for (m.indices[k[1] .. k[1] + k[2]]) |index| {
            const got = try remap.getOrPut(alloc, index);
            if (!got.found_existing) {
                got.value_ptr.* = @intCast(list.items.len);
                try list.append(alloc, m.vertices[index]);
            }
            try indices.append(alloc, got.value_ptr.*);
        }
        key = k;
        return list.items;
    }
};

fn vec3s(n: usize) gd.PackedVector3Array {
    var out = gd.PackedVector3Array.init();
    out.resize(n);
    return out;
}
fn vec2s(n: usize) gd.PackedVector2Array {
    var out = gd.PackedVector2Array.init();
    out.resize(n);
    return out;
}
fn colors(n: usize) gd.PackedColorArray {
    var out = gd.PackedColorArray.init();
    out.resize(n);
    return out;
}

/// Which attribute of a part or of the terrain a call returns.
const Attribute = enum(i64) { position, normal, uv, uv2, color, joints, weights };

fn worldOverlaySlice() []const @import("presentation/rendering/types.zig").Vertex {
    const all = gpu.frame.overlay.items;
    const end = @min(@as(usize, gpu.frame.hud_start), all.len);
    return all[0..end];
}

fn hudOverlaySlice() []const @import("presentation/rendering/types.zig").Vertex {
    const all = gpu.frame.overlay.items;
    const start = @min(@as(usize, gpu.frame.hud_start), all.len);
    return all[start..];
}

const ParkHost = struct {
    pub const VERSION: i64 = 1;
    unused: u8 = 0,

    pub fn init(_: *ParkHost) void {
        // A new host script starts with no slots of its own.
        model_slots.deinit();
        model_slots = .{ .gpa = alloc };
        cover_vis.deinit();
        cover_vis = .{ .gpa = alloc };
    }
    pub fn deinit(_: *ParkHost) void {}

    /// 0 when the park or title is open. Otherwise `error_text()` names the failure.
    pub fn boot_(_: *ParkHost, config: *const gd.PackedByteArray) i64 {
        if (booted) return 0;
        boot(config.items()) catch |err| return fail(err);
        return 0;
    }
    pub fn errorText(_: *ParkHost) gd.PackedByteArray {
        return bytesOf(failure[0..failure_len]);
    }
    /// Input, one simulation step and the scene's drawing for `seconds`.
    pub fn frame(_: *ParkHost, seconds: f64) i64 {
        if (!booted) return 1;
        step(seconds) catch |err| return fail(err);
        return 0;
    }
    pub fn shutdown(_: *ParkHost) void {
        shutdownHost();
    }
    pub fn shouldQuit(_: *ParkHost) i64 {
        return @intFromBool(quitting);
    }
    /// Godot's shader warm-up progress, 0 to 1, each frame (see `settle`).
    pub fn setWarm(_: *ParkHost, progress: f64) void {
        warm_progress = @floatCast(progress);
    }
    /// 1 while a newly opened park is still under the loading screen.
    pub fn isSettling(_: *ParkHost) i64 {
        return @intFromBool(settling);
    }
    pub fn atTitle(_: *ParkHost) i64 {
        return @intFromBool(booted and scene.ui.at_title);
    }
    pub fn resize(_: *ParkHost, width: i64, height: i64) void {
        sdl.window.width = @intCast(@max(1, width));
        sdl.window.height = @intCast(@max(1, height));
    }
    /// One event in the browser bridge's form: kind, SDL key or button,
    /// modifiers, x, y, dx, dy, repeat (src/web/sdl.zig `event`).
    /// Float64 preserves all 32 bits of SDL keycodes (e.g. 0x4000003a).
    pub fn input(_: *ParkHost, ev: *const gd.PackedFloat64Array) void {
        const e = ev.items();
        if (e.len < 8) return;
        const kind: u32 = @intFromFloat(e[0]);
        if (kind == sdl.SDL_EVENT_QUIT or kind == sdl.SDL_EVENT_WINDOW_CLOSE_REQUESTED) {
            pending_close = true;
            return;
        }
        sdl.event(
            kind,
            @intFromFloat(e[1]),
            @intFromFloat(e[2]),
            @floatCast(e[3]),
            @floatCast(e[4]),
            @floatCast(e[5]),
            @floatCast(e[6]),
            e[7] != 0,
            "",
        );
    }
    pub fn captured(_: *ParkHost) i64 {
        return @intFromBool(pointer_captured);
    }
    pub fn typing(_: *ParkHost) i64 {
        return @intFromBool(sdl.window.typing);
    }
    pub fn multiline(_: *ParkHost) i64 {
        if (!booted) return 0;
        return @intFromBool(scene.ui.at_title and scene.lobby.page == .challenge and scene.ui.challenge.typing() and scene.ui.challenge.form.tab == .data);
    }
    pub fn textInput(_: *ParkHost, utf8: *const gd.PackedByteArray) void {
        sdl.event(sdl.SDL_EVENT_TEXT_INPUT, 0, 0, 0, 0, 0, 0, false, utf8.items());
    }
    pub fn dropFile(_: *ParkHost, path: *const gd.PackedByteArray) void {
        sdl.event(sdl.SDL_EVENT_DROP_FILE, 0, 0, 0, 0, 0, 0, false, path.items());
    }
    pub fn setFocused(_: *ParkHost, value: i64) void {
        const now = value != 0;
        if (window_focused and !now) {
            sdl.event(sdl.SDL_EVENT_WINDOW_FOCUS_LOST, 0, 0, 0, 0, 0, 0, false, "");
        }
        window_focused = now;
    }
    pub fn setClipboard(_: *ParkHost, utf8: *const gd.PackedByteArray) void {
        var buf: [4096:0]u8 = @splat(0);
        const s = utf8.items();
        const n = @min(s.len, buf.len);
        if (n > 0) @memcpy(buf[0..n], s[0..n]);
        buf[n] = 0;
        suppress_copy = true;
        defer suppress_copy = false;
        _ = sdl.SDL_SetClipboardText(&buf);
    }
    pub fn takeClipboard(_: *ParkHost) gd.PackedByteArray {
        if (!has_pending_clipboard) return bytesOf(&.{});
        has_pending_clipboard = false;
        const n = pending_clipboard_len;
        pending_clipboard_len = 0;
        return bytesOf(pending_clipboard[0..n]);
    }
    pub fn takeChooseFile(_: *ParkHost) i64 {
        if (!pending_choose_file) return 0;
        pending_choose_file = false;
        return 1;
    }
    pub fn takeOpenUrl(_: *ParkHost) gd.PackedByteArray {
        if (!has_pending_open_url) return bytesOf(&.{});
        has_pending_open_url = false;
        const n = pending_open_url_len;
        pending_open_url_len = 0;
        return bytesOf(pending_open_url[0..n]);
    }
    /// A fixed camera and light for comparison pictures (the viewer's
    /// --shot): x, y, z, distance, yaw, pitch, fov, light time. Empty clears.
    pub fn setView(_: *ParkHost, view: *const gd.PackedFloat32Array) void {
        const v = view.items();
        if (v.len < 8) {
            scene.capture = null;
            return;
        }
        scene.capture = .{
            .camera = v[0..6].*,
            .fov = if (v[6] > 0) v[6] else null,
            .light_time = if (v[7] >= 0) v[7] else null,
        };
    }
    pub fn setLightTime(_: *ParkHost, phase: f64) void {
        const lt: ?f32 = if (phase >= 0) @floatCast(phase) else null;
        if (scene.capture) |*shot| {
            shot.light_time = lt;
            if (shot.camera == null and shot.fov == null and shot.light_time == null) scene.capture = null;
        } else if (lt != null) {
            scene.capture = .{ .light_time = lt };
        }
    }
    pub fn setQuality(_: *ParkHost, quality: i64) void {
        scene.ui.settings.preset(@intCast(std.math.clamp(quality, 0, 3)));
        scene.ui.settings.rematch();
    }

    pub fn allParts(_: *ParkHost) gd.PackedInt32Array {
        if (!booted) return ints(0);
        const batch = renderer.models orelse return ints(0);
        var list: std.ArrayList(i32) = .empty;
        defer list.deinit(alloc);
        for (batch.groups.items) |g| {
            const mesh_ptr = g.vertices.gpu orelse continue;
            const mesh_id: i32 = @intCast(gpu.idOf(mesh_ptr));
            for (g.surfaces) |*surface| {
                for (surface.first, surface.count) |first, count| {
                    if (count == 0) continue;
                    list.append(alloc, mesh_id) catch break;
                    list.append(alloc, @intCast(first)) catch break;
                    list.append(alloc, @intCast(count)) catch break;
                }
            }
        }
        var out = ints(list.items.len);
        if (list.items.len > 0) @memcpy(out.itemsMut(), list.items);
        return out;
    }
    pub fn newMeshes(_: *ParkHost) gd.PackedInt32Array {
        return idList(&gpu.frame.new_meshes);
    }
    pub fn releasedMeshes(_: *ParkHost) gd.PackedInt32Array {
        return idList(&gpu.frame.released_meshes);
    }
    /// Positions, normals or one of the other attributes of a part.
    pub fn partVec3(_: *ParkHost, mesh: i64, first: i64, count: i64, what: i64) gd.PackedVector3Array {
        const vs = Part.build(mesh, first, count) catch return vec3s(0);
        var out = vec3s(vs.len);
        for (out.itemsMut(), vs) |*o, v| {
            const p = if (what == @backingInt(Attribute.normal)) v.normal else v.position;
            o.* = .{ .x = p[0], .y = p[1], .z = p[2] };
        }
        return out;
    }
    pub fn partVec2(_: *ParkHost, mesh: i64, first: i64, count: i64, what: i64) gd.PackedVector2Array {
        const vs = Part.build(mesh, first, count) catch return vec2s(0);
        var out = vec2s(vs.len);
        for (out.itemsMut(), vs) |*o, v| {
            const p = if (what == @backingInt(Attribute.uv2)) v.uv2 else v.uv;
            o.* = .{ .x = p[0], .y = p[1] };
        }
        return out;
    }
    /// Four floats per vertex: color, joints or weights.
    pub fn partVec4(_: *ParkHost, mesh: i64, first: i64, count: i64, what: i64) gd.PackedFloat32Array {
        const vs = Part.build(mesh, first, count) catch return floats(0);
        var out = floats(vs.len * 4);
        const o = out.itemsMut();
        for (vs, 0..) |v, i| {
            o[i * 4 ..][0..4].* = switch (what) {
                @backingInt(Attribute.joints) => .{ @floatFromInt(v.joints[0]), @floatFromInt(v.joints[1]), @floatFromInt(v.joints[2]), @floatFromInt(v.joints[3]) },
                @backingInt(Attribute.weights) => v.weights,
                else => v.color,
            };
        }
        return out;
    }
    pub fn partColors(_: *ParkHost, mesh: i64, first: i64, count: i64) gd.PackedColorArray {
        const vs = Part.build(mesh, first, count) catch return colors(0);
        var out = colors(vs.len);
        for (out.itemsMut(), vs) |*o, v| o.* = .{ .r = v.color[0], .g = v.color[1], .b = v.color[2], .a = v.color[3] };
        return out;
    }
    /// Model triangles are counter-clockwise (mesh.zig, the model pack);
    /// Godot's front faces are clockwise. Swap the last two corners so the
    /// outside of a model is its front face. Left as they were, every
    /// outside face was a back face, and with cull_disabled Godot turned
    /// its normal inward: models were lit from the side away from the sun.
    pub fn partIndices(_: *ParkHost, mesh: i64, first: i64, count: i64) gd.PackedInt32Array {
        _ = Part.build(mesh, first, count) catch return ints(0);
        var out = ints(Part.indices.items.len);
        const o = out.itemsMut();
        @memcpy(o, Part.indices.items);
        var i: usize = 0;
        while (i + 2 < o.len) : (i += 3) std.mem.swap(i32, &o[i + 1], &o[i + 2]);
        return out;
    }
    /// Triples: id, width, height.
    pub fn newTextures(_: *ParkHost) gd.PackedInt32Array {
        const list = &gpu.frame.new_textures;
        var out = ints(list.items.len * 3);
        const o = out.itemsMut();
        for (list.items, 0..) |id, i| {
            const image = gpu.frame.textures.items[id - 1].?;
            o[i * 3 ..][0..3].* = .{ @intCast(id), @intCast(image.width), @intCast(image.height) };
        }
        list.clearRetainingCapacity();
        return out;
    }
    /// RGBA8 pixels, handed over once: the copy here is let go.
    pub fn texturePixels(_: *ParkHost, id: i64) gd.PackedByteArray {
        if (id <= 0 or id > gpu.frame.textures.items.len) return bytesOf(&.{});
        const slot = &gpu.frame.textures.items[@intCast(id - 1)];
        const image = slot.* orelse return bytesOf(&.{});
        const out = bytesOf(image.pixels);
        alloc.free(image.pixels);
        slot.* = null;
        return out;
    }
    pub fn terrainGradual(_: *ParkHost) i64 {
        return @intFromBool(gpu.frame.terrain_gradual);
    }
    pub fn terrainSerial(_: *ParkHost) i64 {
        return gpu.frame.terrain_serial;
    }
    /// Cover start, water start, total, shore side, shore serial, land paint side.
    pub fn terrainRanges(_: *ParkHost) gd.PackedInt32Array {
        var out = ints(6);
        const f = &gpu.frame;
        out.itemsMut()[0..6].* = .{
            @intCast(f.cover_start),
            @intCast(f.water_start),
            @intCast(f.total),
            if (f.shore) |s| @intCast(s.width) else 0,
            @intCast(f.shore_serial),
            if (f.land_paint) |p| @intCast(p.width) else 0,
        };
        return out;
    }
    pub fn terrainChunkCount(_: *ParkHost) i64 {
        return @intCast(gpu.frame.terrain_chunks.items.len);
    }
    /// `[layer, vertex_count, unbounded, cx, cz, rev]` for chunk `idx`.
    /// `rev` changes only when the chunk's vertices change.
    pub fn terrainChunkInfo(_: *ParkHost, idx: i64) gd.PackedInt32Array {
        const list = gpu.frame.terrain_chunks.items;
        if (idx < 0 or @as(usize, @intCast(idx)) >= list.len) return ints(0);
        const chunk = &list[@intCast(idx)];
        var out = ints(6);
        out.itemsMut()[0..6].* = .{
            @intCast(chunk.layer),
            @intCast(chunk.vertices.items.len),
            @intCast(chunk.unbounded),
            chunk.cx,
            chunk.cz,
            @bitCast(chunk.rev),
        };
        return out;
    }
    pub fn terrainChunkVec3(_: *ParkHost, idx: i64, what: i64) gd.PackedVector3Array {
        const list = gpu.frame.terrain_chunks.items;
        if (idx < 0 or @as(usize, @intCast(idx)) >= list.len) return vec3s(0);
        const vs = list[@intCast(idx)].vertices.items;
        var out = vec3s(vs.len);
        for (out.itemsMut(), vs) |*o, v| {
            const p = if (what == @backingInt(Attribute.normal)) v.normal else v.pos;
            o.* = .{ .x = p[0], .y = p[1], .z = p[2] };
        }
        return out;
    }
    pub fn terrainChunkColors(_: *ParkHost, idx: i64) gd.PackedFloat32Array {
        const list = gpu.frame.terrain_chunks.items;
        if (idx < 0 or @as(usize, @intCast(idx)) >= list.len) return floats(0);
        const vs = list[@intCast(idx)].vertices.items;
        var out = floats(vs.len * 4);
        const o = out.itemsMut();
        for (vs, 0..) |v, i| o[i * 4 ..][0..4].* = v.color;
        return out;
    }
    pub fn shorePixels(_: *ParkHost) gd.PackedByteArray {
        return bytesOf(if (gpu.frame.shore) |s| s.pixels else &.{});
    }
    pub fn landPaint(_: *ParkHost) gd.PackedByteArray {
        return bytesOf(if (gpu.frame.land_paint) |p| p.pixels else &.{});
    }
    /// The ground's noise lattice: side x side half floats
    /// (src/godot/ground_hash.zig).
    pub fn groundHash(_: *ParkHost) gd.PackedByteArray {
        var out = gd.PackedByteArray.init();
        out.resize(ground_hash.side * ground_hash.side * 2);
        ground_hash.fill(out.itemsMut());
        return out;
    }
    pub fn groundHashOrigin(_: *ParkHost) i64 {
        return ground_hash.origin;
    }
    pub fn groundHashSide(_: *ParkHost) i64 {
        return ground_hash.side;
    }
    /// [atlas_serial, atlas_width, atlas_height, minimap_serial, minimap_y, minimap_side, pasture_serial, pasture_side]
    pub fn atlasInfo(_: *ParkHost) gd.PackedInt32Array {
        const f = &gpu.frame;
        var out = ints(8);
        out.itemsMut()[0..8].* = .{
            @intCast(f.atlas_serial),
            @intCast(f.atlas_width),
            @intCast(f.atlas_height),
            @intCast(f.minimap_serial),
            @intCast(f.minimap_y),
            if (f.minimap) |m| @intCast(m.width) else 0,
            @intCast(f.pasture_serial),
            if (f.pasture) |p| @intCast(p.width) else 0,
        };
        return out;
    }
    pub fn atlasPixels(_: *ParkHost) gd.PackedByteArray {
        return bytesOf(gpu.frame.atlas_pixels);
    }
    pub fn minimapPixels(_: *ParkHost) gd.PackedByteArray {
        return bytesOf(if (gpu.frame.minimap) |m| m.pixels else &.{});
    }
    pub fn pasturePixels(_: *ParkHost) gd.PackedByteArray {
        return bytesOf(if (gpu.frame.pasture) |p| p.pixels else &.{});
    }
    /// [hud_start, total_overlay_vertices]
    pub fn overlayCounts(_: *ParkHost) gd.PackedInt32Array {
        const total = gpu.frame.overlay.items.len;
        const hud_start = @min(@as(usize, gpu.frame.hud_start), total);
        var out = ints(2);
        out.itemsMut()[0..2].* = .{ @intCast(hud_start), @intCast(total) };
        return out;
    }
    pub fn worldOverlayVec3(_: *ParkHost, what: i64) gd.PackedVector3Array {
        const vs = worldOverlaySlice();
        var out = vec3s(vs.len);
        for (out.itemsMut(), vs) |*o, v| {
            const p = if (what == @backingInt(Attribute.normal)) v.normal else v.pos;
            o.* = .{ .x = p[0], .y = p[1], .z = p[2] };
        }
        return out;
    }
    pub fn worldOverlayColors(_: *ParkHost) gd.PackedFloat32Array {
        const vs = worldOverlaySlice();
        var out = floats(vs.len * 4);
        const o = out.itemsMut();
        for (vs, 0..) |v, i| o[i * 4 ..][0..4].* = v.color;
        return out;
    }
    /// Unpacked vertex normals (tracks/dust store UV, shape, and age here).
    pub fn worldOverlayNormals4(_: *ParkHost) gd.PackedFloat32Array {
        const vs = worldOverlaySlice();
        var out = floats(vs.len * 4);
        const o = out.itemsMut();
        for (vs, 0..) |v, i| o[i * 4 ..][0..4].* = .{ v.normal[0], v.normal[1], v.normal[2], 0.0 };
        return out;
    }
    pub fn hudVertices(_: *ParkHost, vp_w: f64, vp_h: f64) gd.PackedVector2Array {
        const vs = hudOverlaySlice();
        const w: f32 = @floatCast(vp_w);
        const h: f32 = @floatCast(vp_h);
        var out = vec2s(vs.len);
        for (out.itemsMut(), vs) |*o, v| {
            o.* = .{
                .x = (v.pos[0] * 0.5 + 0.5) * w,
                .y = (0.5 - v.pos[1] * 0.5) * h,
            };
        }
        return out;
    }
    /// Overlay mode encoded in UV (docs/godot.md):
    /// - UV.x == -2.0: solid/shade (coverage in COLOR.a)
    /// - UV.x in [0, 1]: premultiplied atlas art
    /// - UV.x >= 1.5: text glyphs (subtract 2.0 in shader)
    pub fn hudUvs(_: *ParkHost) gd.PackedVector2Array {
        const vs = hudOverlaySlice();
        var out = vec2s(vs.len);
        for (out.itemsMut(), vs) |*o, v| {
            if (v.normal[2] == -1.0) {
                o.* = .{ .x = -2.0, .y = 0.0 };
            } else if (v.normal[2] == 2.0) {
                o.* = .{ .x = v.normal[0] + 2.0, .y = v.normal[1] };
            } else if (v.normal[2] == 1.0) {
                o.* = .{ .x = v.normal[0], .y = v.normal[1] };
            } else {
                o.* = .{ .x = -2.0, .y = 0.0 };
            }
        }
        return out;
    }
    pub fn hudColors(_: *ParkHost) gd.PackedColorArray {
        const vs = hudOverlaySlice();
        var out = colors(vs.len);
        for (out.itemsMut(), vs) |*o, v| {
            const a: f32 = if (v.normal[2] == -1.0) std.math.clamp(v.normal[0], 0.0, 1.0) else 1.0;
            o.* = .{ .r = v.color[0], .g = v.color[1], .b = v.color[2], .a = a };
        }
        return out;
    }
    /// Stereo f32 frames (`Vector2(left, right)`) from the shared mixer.
    pub fn audio(_: *ParkHost, frames_wanted: i64) gd.PackedVector2Array {
        if (!booted or frames_wanted <= 0) return vec2s(0);
        const n: usize = @min(@as(usize, @intCast(frames_wanted)), 4096);
        const zone = trace.zone(@src(), "Audio mix");
        defer zone.end();
        const addr = web_audio.render(n);
        if (addr == 0) return vec2s(0);
        const src: [*]const f32 = @ptrFromInt(addr);
        var out = vec2s(n);
        for (out.itemsMut(), 0..) |*o, i| {
            o.* = .{ .x = src[i * 2], .y = src[i * 2 + 1] };
        }
        return out;
    }
    /// The Camera block (44 floats), then the view taken apart for Godot:
    /// forward 3, up 3, vertical fov in degrees, near, far, day phase,
    /// simulation seconds, render scale, msaa, glow, has_models, quality,
    /// at_title/loading flag, pasture scale, then 0.3.1 policy lanes:
    /// shadow, view_range, surface, water, effects, night, deep_night, walking,
    /// then the view range in meters and the ground cover reach (item-214:
    /// policy.zig is their only copy).
    pub fn camera(_: *ParkHost) gd.PackedFloat32Array {
        const c = gpu.frame.camera;
        var out = floats(72);
        const o = out.itemsMut();
        const head: *const [44]f32 = @ptrCast(&c);
        @memcpy(o[0..44], head);
        const m = c.mvp;
        // Rows of the matrix (camera.zig Orbit.camera): x = right·f/aspect,
        // y = up·f, z = forward·depth, w = forward.
        const row = struct {
            fn get(mat: [16]f32, r: usize) [3]f32 {
                return .{ mat[r], mat[4 + r], mat[8 + r] };
            }
            fn len(v: [3]f32) f32 {
                return @sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]);
            }
        };
        const fwd = row.get(m, 3);
        const y = row.get(m, 1);
        const z = row.get(m, 2);
        const f = row.len(y);
        const depth = row.len(z);
        const eye_z = c.eye[0] * z[0] + c.eye[1] * z[1] + c.eye[2] * z[2];
        const near = (-m[14] - eye_z) / depth;
        const far = if (depth > 1.0001) depth * near / (depth - 1) else 4000;
        const phase = dayPhase();
        const nf = nightFactors(phase);
        const s = &scene.ui.settings;
        o[44..47].* = fwd;
        o[47..50].* = .{ y[0] / f, y[1] / f, y[2] / f };
        o[50] = 2 * std.math.radiansToDegrees(std.math.atan(1 / f));
        o[51] = near;
        o[52] = far;
        o[53] = phase;
        o[54] = gpu.frame.seconds;
        o[55] = gpu.frame.render_scale;
        o[56] = @floatFromInt(gpu.frame.msaa);
        o[57] = @floatFromInt(@intFromBool(gpu.frame.glow));
        o[58] = @floatFromInt(@intFromBool(gpu.frame.has_models));
        o[59] = @floatFromInt(s.quality);
        o[60] = if (scene.ui.at_title or loading_pending) 1.0 else 0.0;
        o[61] = gpu.frame.pasture_scale;
        o[62] = @floatFromInt(s.shadow);
        o[63] = @floatFromInt(s.view_range);
        o[64] = @floatFromInt(s.surface);
        o[65] = @floatFromInt(s.water);
        o[66] = @floatFromInt(@intFromBool(s.effects));
        o[67] = nf.night;
        o[68] = nf.deep;
        o[69] = if (isWalking()) 1.0 else 0.0;
        o[70] = policy.viewDistance(s.view_range);
        o[71] = policy.clutterDistance(c.graphics[1]);
        return out;
    }
    /// 12 floats per light: `[kind, px, py, pz, dx, dy, dz, r, g, b, energy, range]`.
    /// `kind`: `0.0` omni, `1.0` spot (max 1 spot + 7 omni, matching lamps.zig).
    pub fn lights(_: *ParkHost) gd.PackedFloat32Array {
        const c = &gpu.frame.camera;
        const l = &c.lights;
        const count = @min(l.count, @as(u32, @intCast(l.sources.len)));
        if (count == 0) return floats(0);
        var out = floats(@as(usize, count) * 12);
        const o = out.itemsMut();
        for (0..count) |i| {
            const src = l.sources[i];
            const col = l.colors[i];
            const is_spot = i < l.spot;
            const kind: f32 = if (is_spot) 1.0 else 0.0;
            const px = c.eye[0] + src[0];
            const py = c.eye[1] + src[1];
            const pz = c.eye[2] + src[2];
            const range: f32 = if (src[3] > 1.0e-6) 1.0 / src[3] else 0.0;
            const energy = @max(col[0], @max(col[1], col[2]));
            const r = if (energy > 1.0e-6) col[0] / energy else 0.0;
            const g = if (energy > 1.0e-6) col[1] / energy else 0.0;
            const b = if (energy > 1.0e-6) col[2] / energy else 0.0;
            const ax = l.axis;
            const ax_len = @sqrt(ax[0] * ax[0] + ax[1] * ax[1] + ax[2] * ax[2]);
            const dx: f32 = if (is_spot and ax_len > 1.0e-6) ax[0] / ax_len else 0.0;
            const dy: f32 = if (is_spot and ax_len > 1.0e-6) ax[1] / ax_len else -1.0;
            const dz: f32 = if (is_spot and ax_len > 1.0e-6) ax[2] / ax_len else 0.0;
            o[i * 12 ..][0..12].* = .{ kind, px, py, pz, dx, dy, dz, r, g, b, energy, range };
        }
        return out;
    }
    /// 12 floats per distant tree billboard (Godot 3×4 row-major transform).
    pub fn farTreeTransforms(_: *ParkHost) gd.PackedFloat32Array {
        const list = gpu.frame.far_trees.items;
        var out = floats(list.len * 12);
        const o = out.itemsMut();
        for (list, 0..) |t, i| {
            const w = t.world;
            o[i * 12 ..][0..12].* = .{ w[0], w[4], w[8], w[12], w[1], w[5], w[9], w[13], w[2], w[6], w[10], w[14] };
        }
        return out;
    }
    /// RGBAF bytes, width 1024, height max(1, ceil(count / 512)), 2 texels per tree:
    /// texel `2*i`:   (tree_index, browse, sway_phase, height_m), browse =
    ///   round(stripped * 255) + 256 * round(strain * 255), exact in a float
    ///   (the far shader has no browse texture: this is its only source)
    /// texel `2*i+1`: (tint.r, tint.g, tint.b, alpha)
    pub fn farTreeData(_: *ParkHost) gd.PackedByteArray {
        const list = gpu.frame.far_trees.items;
        const rows = @max(1, std.math.divCeil(usize, list.len, 512) catch 1);
        var out = gd.PackedByteArray.init();
        out.resize(rows * 1024 * 16);
        const f: []f32 = @alignCast(std.mem.bytesAsSlice(f32, out.itemsMut()));
        @memset(f, 0);
        for (list, 0..) |t, i| {
            const browse = @round(t.stripped * 255) + 256 * @round(t.strain * 255);
            f[i * 8 ..][0..4].* = .{ @floatFromInt(t.tree_index), browse, t.sway_phase, t.height_m };
            f[i * 8 + 4 ..][0..4].* = .{ t.tint[0], t.tint[1], t.tint[2], t.alpha };
        }
        return out;
    }
    /// Enters the first ready, non-broken building matching `building_id_utf8`
    /// (e.g. "park_hq", "restaurant"). When `sit_office != 0`, seats the owner
    /// at the HQ office computer so the CRT screen is visible.
    /// Returns 0 on success, negative error code on failure.
    pub fn enterRoom(_: *ParkHost, building_id_utf8: *const gd.PackedByteArray, sit_office: i64) i64 {
        if (!booted or !scene.active) return -1;
        const cat = &(scene.world.catalog orelse return -2);
        const target_id = building_id_utf8.items();
        if (target_id.len == 0) return -3;
        const rooms = @import("game/buildings/rooms.zig");
        const now = scene.world.time.tick;
        var found_id: ?u32 = null;
        for (scene.world.buildings.rows.items) |e| {
            if (e.ready > now or e.broken) continue;
            const def = e.definition(cat.data());
            if (!std.mem.eql(u8, def.id, target_id)) continue;
            if (rooms.Frame.init(scene.world, e) == null) continue;
            found_id = e.id;
            break;
        }
        const bid = found_id orelse return -3;
        rooms.enter(scene.world, bid) catch |err| {
            _ = fail(err);
            return -4;
        };
        scene.ui.at_desk = false;
        scene.ui.panel = .none;
        scene.ui.show_awards = false;
        scene.ui.counsel.typing = false;
        scene.ui.used = 0;
        scene.overlay = false;
        scene.capture = null;
        if (sit_office != 0) {
            const rf = rooms.current(scene.world) orelse return -5;
            const p = &scene.world.owner;
            for (rf.layout.uses) |seat| {
                if (std.mem.eql(u8, seat.action, "computer")) {
                    p.x = rf.origin[0] + seat.x;
                    p.z = rf.origin[2] + seat.z;
                    p.yaw = 1.5 * std.math.pi;
                    p.pitch = if (p.first) -0.5 else -0.18;
                    p.sync();
                    p.stop();
                    break;
                }
            }
            scene.ui.desktop = .{};
            scene.ui.desktop.start = false;
            scene.ui.at_desk = true;
            scene.ui.panel = .office;
            scene.ui.scroll = 0;
            scene.overlay = true;
        }
        syncPolicyAndMeta();
        return 0;
    }
    /// UTF-8 JSON mapping each drawing kind to `{draws, instances, triangles}`, plus `totals`.
    /// Returns `[center(3), gate(3), animal(3), route_p0(3), ...]` for the 0.3.1 benchmark route.
    pub fn benchmarkPlaces(_: *ParkHost) gd.PackedFloat32Array {
        if (!booted or !scene.active) return floats(0);
        const m = &@import("park").world.get().map;
        const n = m.n;
        var sum_x: f64 = 0;
        var sum_z: f64 = 0;
        var bcount: usize = 0;
        for (scene.world.buildings.rows.items) |e| {
            const p = m.cellCenter(@intCast(e.site.x), @intCast(e.site.z));
            sum_x += p.x;
            sum_z += p.z;
            bcount += 1;
        }
        const mid = m.cellCenter(@divTrunc(n, 2), @divTrunc(n, 2));
        const cx = if (bcount > 0) sum_x / @as(f64, @floatFromInt(bcount)) else mid.x;
        const cz = if (bcount > 0) sum_z / @as(f64, @floatFromInt(bcount)) else mid.z;
        const center = [3]f32{ @floatCast(cx), @floatCast(m.groundY(cx, cz)), @floatCast(cz) };

        const gcell: i64 = m.gate[0];
        const gate_pt = if (gcell >= 0 and gcell < n * n)
            m.cellCenter(@rem(gcell, n), @divTrunc(gcell, n))
        else
            m.cellCenter(@divTrunc(n, 2), @divTrunc(n, 2));
        const gate = [3]f32{ @floatCast(gate_pt.x), @floatCast(gate_pt.y), @floatCast(gate_pt.z) };

        var animal = center;
        var best_d2: f64 = std.math.inf(f64);
        if (scene.world.population) |*pop| {
            const reg = &pop.registry;
            for (0..reg.slots(.dinosaur)) |i| {
                const h = reg.handle(.dinosaur, i) orelse continue;
                const e = reg.get(h).?;
                if (!e.visible) continue;
                const dx = e.x - gate_pt.x;
                const dz = e.z - gate_pt.z;
                const d2 = dx * dx + dz * dz;
                if (d2 < best_d2) {
                    best_d2 = d2;
                    animal = .{ @floatCast(e.x), @floatCast(e.y), @floatCast(e.z) };
                }
            }
        }

        // Build simple fallback route (gate -> near animal) so the walk shot runs smoothly.
        var out = floats(15);
        const o = out.itemsMut();
        o[0..3].* = center;
        o[3..6].* = gate;
        o[6..9].* = animal;
        o[9..12].* = gate;
        o[12..15].* = .{
            gate[0] + (animal[0] - gate[0]) * 0.8,
            @floatCast(m.groundY(@as(f64, gate[0] + (animal[0] - gate[0]) * 0.8), @as(f64, gate[2] + (animal[2] - gate[2]) * 0.8))),
            gate[2] + (animal[2] - gate[2]) * 0.8,
        };
        return out;
    }

    /// Deterministically aims the camera for the 0.3.1 benchmark route.
    /// mode 0 = orbit, mode 1 = first-person walk at (x, z).
    pub fn benchmarkAim(_: *ParkHost, mode: i64, x: f64, y: f64, z: f64, yaw: f64, pitch: f64, dist: f64) void {
        if (!booted or !scene.active) return;
        scene.capture = .{ .light_time = 0.3 };
        if (mode == 1) {
            const gy = @import("park").world.get().map.groundY(x, z);
            scene.world.owner.mode = .foot;
            scene.world.owner.first = true;
            scene.world.owner.x = x;
            scene.world.owner.y = gy;
            scene.world.owner.z = z;
            scene.world.owner.yaw = yaw;
            scene.world.owner.pitch = pitch;
            scene.world.owner.sync();
        } else {
            scene.world.owner.mode = .map;
            scene.walk = .{};
            scene.orbit.target = .{ @floatCast(x), @floatCast(y), @floatCast(z) };
            scene.orbit.yaw = @floatCast(yaw);
            scene.orbit.pitch = @floatCast(pitch);
            scene.orbit.distance = @floatCast(dist);
        }
    }

    /// Test only (scripts/film.gd): picks what to picture and runs the park
    /// undrawn, at most `ticks`, until it fits `when`. Returns the ticks it
    /// took, -1 when nothing fits.
    pub fn filmFind(_: *ParkHost, want: *const gd.PackedByteArray, when: *const gd.PackedByteArray, nth: i64, ticks: i64) i64 {
        if (!booted or !scene.active) return -1;
        scene.world.time.paused = false;
        return film.wait(&scene, want.items(), when.items(), @intCast(@max(0, nth)), @intCast(@max(0, ticks))) catch -1;
    }
    pub fn filmRun(_: *ParkHost, ticks: i64) i64 {
        if (!booted or !scene.active) return 1;
        film.run(&scene, @intCast(@max(0, ticks))) catch |err| return fail(err);
        return 0;
    }
    pub fn filmNeed(_: *ParkHost, what: *const gd.PackedByteArray) i64 {
        return @intFromBool(booted and scene.active and film.need(&scene, what.items()));
    }
    pub fn filmTake(_: *ParkHost, first: i64) i64 {
        if (!booted or !scene.active) return 1;
        film.take(&scene, first != 0) catch |err| return fail(err);
        return 0;
    }
    /// Angle (film.Angle), zoom, turn, light time, field of view, seconds.
    pub fn filmFollow(_: *ParkHost, angle: i64, zoom: f64, turn: f64, light: f64, fov: f64, dt: f64) i64 {
        if (!booted or !scene.active) return 0;
        const from = std.enums.fromInt(film.Angle, angle) orelse .side;
        return @intFromBool(film.follow(&scene, from, @max(0.05, zoom), turn, light, fov, dt));
    }
    /// The top of the subject, empty once it is gone.
    pub fn filmTop(_: *ParkHost) gd.PackedFloat32Array {
        const at = (if (booted and scene.active) film.top(&scene) else null) orelse return floats(0);
        var out = floats(3);
        out.itemsMut()[0..3].* = at;
        return out;
    }
    pub fn filmText(_: *ParkHost) gd.PackedByteArray {
        if (!booted or !scene.active) return bytesOf(&.{});
        return bytesOf(film.describe(&scene));
    }
    pub fn filmCensus(_: *ParkHost) gd.PackedByteArray {
        if (!booted or !scene.active) return bytesOf(&.{});
        var out: std.Io.Writer.Allocating = .init(alloc);
        defer out.deinit();
        film.census(&scene, &out.writer) catch {};
        return bytesOf(out.written());
    }

    /// Test only (a shot's `"feeder"`): every Livestock Feeder with a release
    /// cell lets its next animal out within a second, to picture the lift.
    pub fn feederBench(_: *ParkHost, _: i64) i64 {
        if (!booted or !scene.active) return -1;
        const pop = if (scene.world.population) |*p| p else return -2;
        const m = &park.world.get().map;
        var n: i64 = 0;
        for (pop.herd.stock.feeders) |*f| {
            if (f.cell < 0) continue;
            f.left_s = 0.01;
            f.paused = false;
            f.high = 0;
            const c = m.cellCenter(@rem(f.cell, @as(i32, @intCast(m.n))), @divTrunc(f.cell, @as(i32, @intCast(m.n))));
            std.debug.print("FEEDER lot={d} at {d:.1},{d:.1},{d:.1}\n", .{ f.lot, c.x, c.y, c.z });
            n += 1;
        }
        return n;
    }

    /// Test only (`--sculpt_bench`): one raise or lower stamp, 4 x 4 cells,
    /// under the map view's focus, as a held terrain brush makes every 80 ms.
    pub fn sculptBench(_: *ParkHost, i: i64) i64 {
        if (!booted or !scene.active) return -1;
        @import("view.zig").report_rebuilds = true;
        const m = &park.world.get().map;
        const cell = m.cellSize();
        const cx: i64 = @intFromFloat(@floor(scene.orbit.target[0] / cell));
        const cz: i64 = @intFromFloat(@floor(scene.orbit.target[2] / cell));
        if (cx < 4 or cz < 4 or cx + 8 > m.n or cz + 8 > m.n) return -2;
        const edit = @import("world/edit.zig");
        const action = edit.Action{
            .tool = if (@mod(i, 2) == 0) .raise else .lower,
            .x = @intCast(cx),
            .z = @intCast(cz),
            .width = 4,
            .depth = 4,
            .amount = 0.25,
        };
        const t0 = sdl.SDL_GetTicksNS();
        scene.world.submit(.{ .edit = &.{action} }) catch return -3;
        std.debug.print("SCULPT submit ms={d:.1}\n", .{@as(f64, @floatFromInt(sdl.SDL_GetTicksNS() - t0)) / std.time.ns_per_ms});
        return @intCast(scene.world.input.graph_version);
    }

    /// Test only (`--edit_bench tree|fence`): the map changes the game makes
    /// by itself, near the map view's focus. Even `i` clears a tree or breaks
    /// a fence section (`damageFence`), odd `i` replants or mends it
    /// (`operation_fence.mend`), each a natural edit as in play. `kind` 1
    /// is a tree, 2 a fence, plus 10 to check each build that skipped
    /// chunks against a full one (`--verify_chunks`).
    pub fn editBench(_: *ParkHost, i: i64, kind: i64) i64 {
        if (!booted or !scene.active) return -1;
        @import("view.zig").report_rebuilds = true;
        gpu.verify_chunks = kind >= 10;
        const what = @mod(kind, 10);
        const m = &park.world.get().map;
        const s = scene.world;
        const n: usize = @intCast(m.n);
        const cell = m.cellSize();
        const cx: usize = @intFromFloat(std.math.clamp(@floor(scene.orbit.target[0] / cell), 0, @as(f64, @floatFromInt(n - 1))));
        const cz: usize = @intFromFloat(std.math.clamp(@floor(scene.orbit.target[2] / cell), 0, @as(f64, @floatFromInt(n - 1))));
        const edit = @import("world/edit.zig");
        const fence = @import("world/edit_fence.zig");
        const t0 = sdl.SDL_GetTicksNS();
        if (what == 1) {
            const Spot = struct {
                var cell_x: ?usize = null;
                var cell_z: usize = 0;
            };
            if (Spot.cell_x == null) {
                var best: ?[2]usize = null;
                var r: usize = 0;
                while (best == null and r < 40) : (r += 1) {
                    for (cz -| r..@min(n, cz + r + 1)) |z| for (cx -| r..@min(n, cx + r + 1)) |x| {
                        if (best == null and m.tree[z * n + x] == park.map.TREE) best = .{ x, z };
                    };
                }
                const spot = best orelse return -2;
                Spot.cell_x = spot[0];
                Spot.cell_z = spot[1];
            }
            var draft = edit.Draft.init(s) catch return -3;
            defer draft.deinit();
            draft.paint(.{ .tool = if (@mod(i, 2) == 0) .clear else .tree, .x = @intCast(Spot.cell_x.?), .z = @intCast(Spot.cell_z) }) catch return -4;
            draft.natural = true;
            draft.publish(s) catch return -5;
        } else {
            const Spot = struct {
                var id: ?u32 = null;
            };
            if (Spot.id == null) {
                var r: usize = 0;
                while (Spot.id == null and r < 60) : (r += 1) {
                    for (cz -| r..@min(n, cz + r + 1)) |z| for (cx -| r..@min(n, cx + r + 1)) |x| {
                        const e = fence.Edge{ .axis = .x, .x = x, .z = z };
                        if (Spot.id == null and m.fence_h[e.index(n)] != park.map.FENCE_NONE) Spot.id = @intCast(e.id());
                    };
                }
                if (Spot.id == null) return -2;
            }
            if (@mod(i, 2) == 0) {
                edit.damageFence(s, fence.Edge.decode(Spot.id.?), 1e9) catch return -3;
            } else {
                _ = @import("game/staff/operation_fence.zig").mend(s, Spot.id.?) catch return -4;
            }
        }
        std.debug.print("EDIT_BENCH kind={d} sim_ms={d:.1}\n", .{ what, @as(f64, @floatFromInt(sdl.SDL_GetTicksNS() - t0)) / std.time.ns_per_ms });
        return @intCast(scene.world.input.graph_version);
    }

    /// Test only (`--autosave_bench`): the time an autosave holds the frame,
    /// written in the frame as before (`i` even) or on the worker (odd).
    pub fn autosaveBench(_: *ParkHost, i: i64) i64 {
        if (!booted or !scene.active) return -1;

        const t0 = sdl.SDL_GetTicksNS();
        if (@mod(i, 2) == 0) {
            files.save(&scene, .auto, null, "") catch return -2;
        } else {
            files.autosave(&scene) catch return -2;
        }
        const held = sdl.SDL_GetTicksNS() - t0;
        files.settle(&scene);
        std.debug.print("AUTOSAVE {s} frame_ms={d:.1} total_ms={d:.1}\n", .{
            if (@mod(i, 2) == 0) "in_frame" else "worker",
            @as(f64, @floatFromInt(held)) / std.time.ns_per_ms,
            @as(f64, @floatFromInt(sdl.SDL_GetTicksNS() - t0)) / std.time.ns_per_ms,
        });
        return 1;
    }

    pub fn kindReport(_: *ParkHost) gd.PackedByteArray {
        gpu.frame.kind_counts.writeJson(alloc, &gpu.frame.kind_json) catch |err| {
            _ = fail(err);
            return bytesOf("{}");
        };
        return bytesOf(gpu.frame.kind_json.items);
    }
    /// Ten lanes per draw (src/godot/gpu.zig Draw).
    pub fn draws(_: *ParkHost) gd.PackedInt32Array {
        const raw: []const i32 = @ptrCast(gpu.frame.draws.items);
        var out = ints(raw.len);
        @memcpy(out.itemsMut(), raw);
        return out;
    }
    /// The model draw slots that changed this frame, three lanes each:
    /// slot id, op bits, draw index (src/godot/model_slots.zig, item-212).
    pub fn modelSlots(_: *ParkHost) gd.PackedInt32Array {
        const list = gpu.frame.instances;
        model_rows.resize(alloc, list.len * ModelSlots.row_floats) catch |err| {
            _ = fail(err);
            return ints(0);
        };
        const o = model_rows.items;
        for (list, 0..) |inst, i| {
            const w = inst.world;
            o[i * 12 ..][0..12].* = .{ w[0], w[4], w[8], w[12], w[1], w[5], w[9], w[13], w[2], w[6], w[10], w[14] };
        }
        const lanes: []const [10]u32 = @ptrCast(gpu.frame.draws.items);
        const ops = model_slots.update(lanes, o) catch |err| {
            _ = fail(err);
            return ints(0);
        };
        var out = ints(ops.len);
        @memcpy(out.itemsMut(), ops);
        return out;
    }
    /// The cover chunks' boxes, six floats each (min, max), after the
    /// script rebuilt its chunk list: every chunk is sent again.
    pub fn coverVisBoxes(_: *ParkHost, boxes: *const gd.PackedFloat32Array) void {
        cover_vis.setBoxes(boxes.items()) catch |err| {
            _ = fail(err);
        };
    }
    /// Cover chunks whose visibility changed, `index * 2 + shown` each
    /// (src/godot/terrain_vis.zig). `args`: eye x, y, z, reach, show.
    pub fn coverVis(_: *ParkHost, args: *const gd.PackedFloat32Array) gd.PackedInt32Array {
        const a = args.items();
        if (a.len < 5) return ints(0);
        const ops = cover_vis.update(a[0..3].*, a[3], a[4] > 0.5) catch |err| {
            _ = fail(err);
            return ints(0);
        };
        var out = ints(ops.len);
        @memcpy(out.itemsMut(), ops);
        return out;
    }
    /// Models off: the slot ids that were shown, now counted as hidden.
    pub fn modelSlotsHideAll(_: *ParkHost) gd.PackedInt32Array {
        const ids = model_slots.hideAll() catch |err| {
            _ = fail(err);
            return ints(0);
        };
        var out = ints(ids.len);
        @memcpy(out.itemsMut(), ids);
        return out;
    }
    /// The script hid slot `id` itself: show it when next drawn.
    pub fn modelSlotUnshown(_: *ParkHost, id: i64) void {
        if (id >= 0) model_slots.unshown(@intCast(id));
    }
    /// Materials dropped: every slot's first row (and material) again.
    pub fn modelSlotsDirty(_: *ParkHost) void {
        model_slots.dirty();
    }
    /// The script freed slot `id`.
    pub fn modelSlotDrop(_: *ParkHost, id: i64) void {
        if (id >= 0) model_slots.drop(@intCast(id)) catch |err| {
            _ = fail(err);
        };
    }
    /// Eight floats per surface id: base color, cutoff, normal and ORM
    /// amounts, finish (as its bits).
    pub fn params(_: *ParkHost) gd.PackedFloat32Array {
        const raw: []const f32 = @ptrCast(gpu.frame.params.items);
        var out = floats(raw.len);
        @memcpy(out.itemsMut(), raw);
        return out;
    }
    /// Twelve floats per visible instance, MultiMesh's own layout: the
    /// transform's three rows. The shader finds the rest in
    /// `instance_data` by the draw's start and Godot's INSTANCE_ID.
    pub fn instances(_: *ParkHost) gd.PackedFloat32Array {
        const list = gpu.frame.instances;
        var out = floats(list.len * 12);
        const o = out.itemsMut();
        for (list, 0..) |inst, i| {
            const w = inst.world;
            o[i * 12 ..][0..12].* = .{ w[0], w[4], w[8], w[12], w[1], w[5], w[9], w[13], w[2], w[6], w[10], w[14] };
        }
        return out;
    }
    /// An RGBA float image 2048 texels wide, 512 instances per row: gait,
    /// look, tint, then kind, first joint and the spare lanes.
    pub fn instanceData(_: *ParkHost) gd.PackedByteArray {
        const list = gpu.frame.instances;
        const rows = @max(1, std.math.divCeil(usize, list.len, 512) catch 1);
        var out = gd.PackedByteArray.init();
        out.resize(rows * 2048 * 16);
        const f: []f32 = @alignCast(std.mem.bytesAsSlice(f32, out.itemsMut()));
        @memset(f, 0);
        for (list, 0..) |inst, i| {
            f[i * 16 ..][0..4].* = inst.gait;
            f[i * 16 + 4 ..][0..4].* = inst.look;
            f[i * 16 + 8 ..][0..4].* = inst.tint;
            f[i * 16 + 12 ..][0..4].* = .{ @floatFromInt(@backingInt(inst.kind)), @floatFromInt(inst.first_joint), @floatFromInt(inst.spare[0]), @bitCast(inst.spare[1]) };
        }
        return out;
    }
    /// An RGBA float image 768 texels wide: three rows per joint, 256
    /// joints per image row (src/presentation/rendering/skin_palette.zig).
    pub fn bones(_: *ParkHost) gd.PackedByteArray {
        const list = gpu.frame.bones;
        const rows = @max(1, std.math.divCeil(usize, list.len, 256) catch 1);
        var out = gd.PackedByteArray.init();
        out.resize(rows * 768 * 16);
        const f: []f32 = @alignCast(std.mem.bytesAsSlice(f32, out.itemsMut()));
        @memset(f, 0);
        const raw: []const f32 = @ptrCast(list);
        @memcpy(f[0..raw.len], raw);
        return out;
    }
    /// The latest frame for the console: input, simulation, drawing and
    /// static rebuild ms, ticks stepped, tick, speed (0 when paused), at the
    /// title, guests, dinosaurs.
    pub fn frameReport(_: *ParkHost) gd.PackedFloat64Array {
        var out = gd.PackedFloat64Array.init();
        out.resize(10);
        const f = out.itemsMut();
        const title_open = !booted or scene.ui.at_title or !scene.active;
        f[0..5].* = .{ msOf(diag.input_ns), msOf(diag.sim_ns), msOf(diag.draw_ns), msOf(diag.rebuild_ns), @floatFromInt(diag.ticks) };
        f[5..10].* = @splat(0);
        f[7] = @floatFromInt(@intFromBool(title_open));
        if (title_open) return out;
        const w = scene.world;
        f[5] = @floatFromInt(w.time.tick);
        f[6] = if (w.time.paused) 0 else @floatFromInt(w.time.speed);
        f[8] = @floatFromInt(w.visitors.kernel.table.used);
        if (w.population) |*p| f[9] = @floatFromInt(p.registry.count(.dinosaur));
        return out;
    }
    /// 1 when this library was built with Tracy zones (-Dtracy=true).
    pub fn traceEnabled(_: *ParkHost) i64 {
        return @intFromBool(trace.enabled);
    }
    /// The start of a Godot frame (diagnostics.gd frame_start): one frame
    /// runs from one _process to the next, Godot's drawing included.
    pub fn traceFrame(_: *ParkHost) void {
        trace.frame();
    }
    /// A zone opened by the Godot scripts, such as their part of a frame.
    /// Ends in reverse order with `trace_end`, on the main thread.
    pub fn traceBegin(_: *ParkHost, name: *const gd.PackedByteArray) void {
        if (!trace.enabled) return;
        if (script_zone_count >= script_zones.len) {
            // Too deep: count it so its end is skipped too.
            script_zone_count += 1;
            return;
        }
        script_zones[script_zone_count] = trace.zoneNamed(name.items());
        script_zone_count += 1;
    }
    pub fn traceEnd(_: *ParkHost) void {
        if (!trace.enabled or script_zone_count == 0) return;
        script_zone_count -= 1;
        if (script_zone_count < script_zones.len) script_zones[script_zone_count].end();
    }
    pub fn tracePlot(_: *ParkHost, name: *const gd.PackedByteArray, value: f64) void {
        trace.plotNamed(name.items(), value);
    }
    pub fn traceMessage(_: *ParkHost, text: *const gd.PackedByteArray) void {
        trace.message(text.items());
    }
    /// "<preset> <view>" for the console, such as "Medium foot".
    pub fn frameLabel(_: *ParkHost) gd.PackedByteArray {
        if (!booted) return bytesOf("");
        const st = &scene.ui.settings;
        const preset = if (st.custom) "Custom" else @import("ui/management/preferences.zig").presets[st.quality];
        var buf: [64]u8 = undefined;
        const view = if (scene.ui.at_title or !scene.active) "title" else @tagName(scene.world.owner.mode);
        return bytesOf(std.fmt.bufPrint(&buf, "{s} {s}", .{ preset, view }) catch preset);
    }
    /// Where the view is, for the console (diagnostics.gd): the map camera's
    /// orbit as `--camera` takes it (target x, y, z, distance, yaw, pitch),
    /// the cell size, then 1 when in first person. Empty on the title.
    pub fn cameraReport(_: *ParkHost) gd.PackedFloat64Array {
        var out = gd.PackedFloat64Array.init();
        if (!booted or scene.ui.at_title or !scene.active) return out;
        out.resize(8);
        const f = out.itemsMut();
        const o = scene.orbit;
        f[0..6].* = .{ o.target[0], o.target[1], o.target[2], o.distance, o.yaw, o.pitch };
        f[6] = park.world.get().map.cellSize();
        f[7] = @floatFromInt(@intFromBool(scene.world.owner.first));
        return out;
    }
    /// Draw calls and triangles the scene counted this frame.
    pub fn stats(_: *ParkHost) gd.PackedInt32Array {
        var out = ints(4);
        const s = renderer.stats;
        out.itemsMut()[0..4].* = .{ @intCast(s.calls), @intCast(@min(s.triangles, std.math.maxInt(i32))), @intCast(gpu.frame.draws.items.len), @intCast(gpu.frame.instances.len) };
        return out;
    }

    pub fn inputdiffBegin(_: *ParkHost) i64 {
        inputdiff.begin(io()) catch |err| return fail(err);
        return 0;
    }
    pub fn inputdiffPrepare(_: *ParkHost, state: *const gd.PackedByteArray, emit_setup: i64) gd.PackedByteArray {
        const line = inputdiff.prepare(io(), state.items(), emit_setup != 0) catch |err| {
            _ = fail(err);
            return bytesOf("ERROR");
        };
        return bytesOf(line);
    }
    pub fn inputdiffFinish(_: *ParkHost, state: *const gd.PackedByteArray, key_name: *const gd.PackedByteArray) gd.PackedByteArray {
        const line = inputdiff.finish(state.items(), key_name.items()) catch |err| {
            _ = fail(err);
            return bytesOf("ERROR");
        };
        return bytesOf(line);
    }
    pub fn inputdiffEnd(_: *ParkHost) void {
        inputdiff.end();
    }

    pub fn worldDigest(_: *ParkHost) gd.PackedByteArray {
        if (!booted or !scene.active) return bytesOf(&.{});
        const hash = scene.world.digest(alloc) catch |err| {
            _ = fail(err);
            return bytesOf(&.{});
        };
        const hex = std.fmt.bytesToHex(hash, .lower);
        return bytesOf(&hex);
    }
    pub fn digestFile(_: *ParkHost, path: *const gd.PackedByteArray) gd.PackedByteArray {
        const bytes = std.Io.Dir.cwd().readFileAlloc(io(), path.items(), alloc, .limited(format.max_bytes)) catch |err| {
            _ = fail(err);
            return bytesOf(&.{});
        };
        defer alloc.free(bytes);
        const hash = digestBytes(bytes) catch |err| {
            _ = fail(err);
            return bytesOf(&.{});
        };
        const hex = std.fmt.bytesToHex(hash, .lower);
        return bytesOf(&hex);
    }
    pub fn saveWorld(_: *ParkHost, path: *const gd.PackedByteArray) i64 {
        if (!booted or !scene.active) return fail(error.NoActivePark);
        scene.world.saveTo(alloc, io(), path.items()) catch |err| return fail(err);
        return 0;
    }
    /// mode 0 = --check sequence, mode 1 = --window-test sequence.
    pub fn sessionRunStep(_: *ParkHost, mode: i64) i64 {
        if (!booted) return fail(error.NotBooted);
        switch (mode) {
            0 => runCheckStep() catch |err| return fail(err),
            1 => runWindowTestStep() catch |err| return fail(err),
            else => return fail(error.InvalidMode),
        }
        return 0;
    }
    /// Returns `[px_x, px_y]` in window pixel coords for a named UI action, or empty.
    pub fn uiActionCenter(_: *ParkHost, tag_bytes: *const gd.PackedByteArray) gd.PackedFloat32Array {
        if (!booted) return floats(0);
        const tag = tag_bytes.items();
        if (tag.len == 0 or scene.width == 0 or scene.height == 0) return floats(0);
        var i = scene.ui.used;
        while (i > 0) {
            i -= 1;
            const h = scene.ui.hits[i];
            if (!matchesAction(h.action, tag)) continue;
            const r = h.rect;
            const sx = scene.ui.scale * @as(f32, @floatFromInt(sdl.window.width)) / @as(f32, @floatFromInt(scene.width));
            const sy = scene.ui.scale * @as(f32, @floatFromInt(sdl.window.height)) / @as(f32, @floatFromInt(scene.height));
            var out = floats(2);
            out.itemsMut()[0..2].* = .{ (r.x + r.w * 0.5) * sx, (r.y + r.h * 0.5) * sy };
            return out;
        }
        return floats(0);
    }

    /// Every UI hit area on screen, one line each: the action as Zig prints it,
    /// then its center in window pixels, tab separated. For scripted play.
    pub fn uiHits(_: *ParkHost) gd.PackedByteArray {
        if (!booted or scene.width == 0 or scene.height == 0) return bytesOf("");
        const sx = scene.ui.scale * @as(f32, @floatFromInt(sdl.window.width)) / @as(f32, @floatFromInt(scene.width));
        const sy = scene.ui.scale * @as(f32, @floatFromInt(sdl.window.height)) / @as(f32, @floatFromInt(scene.height));
        var list: std.ArrayList(u8) = .empty;
        defer list.deinit(alloc);
        for (scene.ui.hits[0..scene.ui.used]) |h| {
            const r = h.rect;
            const line = std.fmt.allocPrint(alloc, "{any}\t{d:.0}\t{d:.0}\n", .{ h.action, (r.x + r.w * 0.5) * sx, (r.y + r.h * 0.5) * sy }) catch break;
            defer alloc.free(line);
            list.appendSlice(alloc, line) catch break;
        }
        return bytesOf(list.items);
    }

    fn register() void {
        const n = "ParkHost";
        gd.registerClass(ParkHost, n);
        gd.registerMethod(ParkHost, n, "boot", boot_);
        gd.registerMethod(ParkHost, n, "error_text", errorText);
        gd.registerMethod(ParkHost, n, "frame", frame);
        gd.registerMethod(ParkHost, n, "shutdown", shutdown);
        gd.registerMethod(ParkHost, n, "should_quit", shouldQuit);
        gd.registerMethod(ParkHost, n, "at_title", atTitle);
        gd.registerMethod(ParkHost, n, "set_warm", setWarm);
        gd.registerMethod(ParkHost, n, "settling", isSettling);
        gd.registerMethod(ParkHost, n, "resize", resize);
        gd.registerMethod(ParkHost, n, "input", input);
        gd.registerMethod(ParkHost, n, "captured", captured);
        gd.registerMethod(ParkHost, n, "typing", typing);
        gd.registerMethod(ParkHost, n, "multiline", multiline);
        gd.registerMethod(ParkHost, n, "text_input", textInput);
        gd.registerMethod(ParkHost, n, "drop_file", dropFile);
        gd.registerMethod(ParkHost, n, "set_focused", setFocused);
        gd.registerMethod(ParkHost, n, "set_clipboard", setClipboard);
        gd.registerMethod(ParkHost, n, "take_clipboard", takeClipboard);
        gd.registerMethod(ParkHost, n, "take_choose_file", takeChooseFile);
        gd.registerMethod(ParkHost, n, "take_open_url", takeOpenUrl);
        gd.registerMethod(ParkHost, n, "set_view", setView);
        gd.registerMethod(ParkHost, n, "set_light_time", setLightTime);
        gd.registerMethod(ParkHost, n, "set_quality", setQuality);
        gd.registerMethod(ParkHost, n, "all_parts", allParts);
        gd.registerMethod(ParkHost, n, "new_meshes", newMeshes);
        gd.registerMethod(ParkHost, n, "released_meshes", releasedMeshes);
        gd.registerMethod(ParkHost, n, "part_vec3", partVec3);
        gd.registerMethod(ParkHost, n, "part_vec2", partVec2);
        gd.registerMethod(ParkHost, n, "part_vec4", partVec4);
        gd.registerMethod(ParkHost, n, "part_colors", partColors);
        gd.registerMethod(ParkHost, n, "part_indices", partIndices);
        gd.registerMethod(ParkHost, n, "new_textures", newTextures);
        gd.registerMethod(ParkHost, n, "texture_pixels", texturePixels);
        gd.registerMethod(ParkHost, n, "terrain_serial", terrainSerial);
        gd.registerMethod(ParkHost, n, "terrain_gradual", terrainGradual);
        gd.registerMethod(ParkHost, n, "terrain_ranges", terrainRanges);
        gd.registerMethod(ParkHost, n, "terrain_chunk_count", terrainChunkCount);
        gd.registerMethod(ParkHost, n, "terrain_chunk_info", terrainChunkInfo);
        gd.registerMethod(ParkHost, n, "terrain_chunk_vec3", terrainChunkVec3);
        gd.registerMethod(ParkHost, n, "terrain_chunk_colors", terrainChunkColors);
        gd.registerMethod(ParkHost, n, "shore_pixels", shorePixels);
        gd.registerMethod(ParkHost, n, "land_paint", landPaint);
        gd.registerMethod(ParkHost, n, "ground_hash", groundHash);
        gd.registerMethod(ParkHost, n, "ground_hash_origin", groundHashOrigin);
        gd.registerMethod(ParkHost, n, "ground_hash_side", groundHashSide);
        gd.registerMethod(ParkHost, n, "atlas_info", atlasInfo);
        gd.registerMethod(ParkHost, n, "atlas_pixels", atlasPixels);
        gd.registerMethod(ParkHost, n, "minimap_pixels", minimapPixels);
        gd.registerMethod(ParkHost, n, "pasture_pixels", pasturePixels);
        gd.registerMethod(ParkHost, n, "overlay_counts", overlayCounts);
        gd.registerMethod(ParkHost, n, "world_overlay_vec3", worldOverlayVec3);
        gd.registerMethod(ParkHost, n, "world_overlay_colors", worldOverlayColors);
        gd.registerMethod(ParkHost, n, "world_overlay_normals4", worldOverlayNormals4);
        gd.registerMethod(ParkHost, n, "hud_vertices", hudVertices);
        gd.registerMethod(ParkHost, n, "hud_uvs", hudUvs);
        gd.registerMethod(ParkHost, n, "hud_colors", hudColors);
        gd.registerMethod(ParkHost, n, "audio", audio);
        gd.registerMethod(ParkHost, n, "camera", camera);
        gd.registerMethod(ParkHost, n, "lights", lights);
        gd.registerMethod(ParkHost, n, "far_tree_transforms", farTreeTransforms);
        gd.registerMethod(ParkHost, n, "far_tree_data", farTreeData);
        gd.registerMethod(ParkHost, n, "enter_room", enterRoom);
        gd.registerMethod(ParkHost, n, "benchmark_places", benchmarkPlaces);
        gd.registerMethod(ParkHost, n, "benchmark_aim", benchmarkAim);
        gd.registerMethod(ParkHost, n, "sculpt_bench", sculptBench);
        gd.registerMethod(ParkHost, n, "feeder_bench", feederBench);
        gd.registerMethod(ParkHost, n, "film_find", filmFind);
        gd.registerMethod(ParkHost, n, "film_run", filmRun);
        gd.registerMethod(ParkHost, n, "film_need", filmNeed);
        gd.registerMethod(ParkHost, n, "film_take", filmTake);
        gd.registerMethod(ParkHost, n, "film_follow", filmFollow);
        gd.registerMethod(ParkHost, n, "film_top", filmTop);
        gd.registerMethod(ParkHost, n, "film_text", filmText);
        gd.registerMethod(ParkHost, n, "film_census", filmCensus);
        gd.registerMethod(ParkHost, n, "edit_bench", editBench);
        gd.registerMethod(ParkHost, n, "autosave_bench", autosaveBench);
        gd.registerMethod(ParkHost, n, "kind_report", kindReport);
        gd.registerMethod(ParkHost, n, "draws", draws);
        gd.registerMethod(ParkHost, n, "model_slots", modelSlots);
        gd.registerMethod(ParkHost, n, "model_slots_hide_all", modelSlotsHideAll);
        gd.registerMethod(ParkHost, n, "cover_vis_boxes", coverVisBoxes);
        gd.registerMethod(ParkHost, n, "cover_vis", coverVis);
        gd.registerMethod(ParkHost, n, "model_slot_unshown", modelSlotUnshown);
        gd.registerMethod(ParkHost, n, "model_slots_dirty", modelSlotsDirty);
        gd.registerMethod(ParkHost, n, "model_slot_drop", modelSlotDrop);
        gd.registerMethod(ParkHost, n, "params", params);
        gd.registerMethod(ParkHost, n, "instances", instances);
        gd.registerMethod(ParkHost, n, "instance_data", instanceData);
        gd.registerMethod(ParkHost, n, "bones", bones);
        gd.registerMethod(ParkHost, n, "stats", stats);
        gd.registerMethod(ParkHost, n, "frame_report", frameReport);
        gd.registerMethod(ParkHost, n, "frame_label", frameLabel);
        gd.registerMethod(ParkHost, n, "camera_report", cameraReport);
        gd.registerMethod(ParkHost, n, "trace_enabled", traceEnabled);
        gd.registerMethod(ParkHost, n, "trace_frame", traceFrame);
        gd.registerMethod(ParkHost, n, "trace_begin", traceBegin);
        gd.registerMethod(ParkHost, n, "trace_end", traceEnd);
        gd.registerMethod(ParkHost, n, "trace_plot", tracePlot);
        gd.registerMethod(ParkHost, n, "trace_message", traceMessage);
        gd.registerMethod(ParkHost, n, "inputdiff_begin", inputdiffBegin);
        gd.registerMethod(ParkHost, n, "inputdiff_prepare", inputdiffPrepare);
        gd.registerMethod(ParkHost, n, "inputdiff_finish", inputdiffFinish);
        gd.registerMethod(ParkHost, n, "inputdiff_end", inputdiffEnd);
        gd.registerMethod(ParkHost, n, "world_digest", worldDigest);
        gd.registerMethod(ParkHost, n, "digest_file", digestFile);
        gd.registerMethod(ParkHost, n, "save_world", saveWorld);
        gd.registerMethod(ParkHost, n, "session_run_step", sessionRunStep);
        gd.registerMethod(ParkHost, n, "ui_action_center", uiActionCenter);
        gd.registerMethod(ParkHost, n, "ui_hits", uiHits);
    }
};

fn register() void {
    ParkHost.register();
}
fn unregister() void {}

export fn dinopark_host_init(get_proc: gd.c.GDExtensionInterfaceGetProcAddress, library: gd.c.GDExtensionClassLibraryPtr, r_init: [*c]gd.c.GDExtensionInitialization) gd.c.GDExtensionBool {
    return gd.start(get_proc, library, r_init, register, unregister);
}

const LocalDateTime = extern struct {
    year: c_int,
    month: c_int,
    day: c_int,
    hour: c_int,
    minute: c_int,
    second: c_int,
    nanosecond: c_int,
    weekday: c_int,
    utc_offset: c_int,
};

export fn SDL_TimeToDateTime(ticks_ns: i64, out: *LocalDateTime, local: bool) bool {
    const offset: i32 = if (local) local_utc_offset else 0;
    const ns_per_s: i128 = 1_000_000_000;
    const total_ns: i128 = @as(i128, ticks_ns) + @as(i128, offset) * ns_per_s;
    const secs: i128 = @divFloor(total_ns, ns_per_s);
    const nsec: i128 = @mod(total_ns, ns_per_s);
    const days: i128 = @divFloor(secs, 86400);
    const sod: i128 = @mod(secs, 86400);

    // Howard Hinnant's civil-from-days Gregorian conversion.
    const z: i128 = days + 719468;
    const era: i128 = @divFloor(if (z >= 0) z else z - 146096, 146097);
    const doe: i128 = z - era * 146097;
    const yoe: i128 = @divFloor(doe - @divFloor(doe, 1460) + @divFloor(doe, 36524) - @divFloor(doe, 146096), 365);
    const y: i128 = yoe + era * 400;
    const doy: i128 = doe - (365 * yoe + @divFloor(yoe, 4) - @divFloor(yoe, 100));
    const mp: i128 = @divFloor(5 * doy + 2, 153);
    const d: i128 = doy - @divFloor(153 * mp + 2, 5) + 1;
    const m: i128 = if (mp < 10) mp + 3 else mp - 9;
    const year: i128 = y + @as(i128, if (m <= 2) 1 else 0);
    if (year < -99999 or year > 99999) return false;

    const hour: i128 = @divFloor(sod, 3600);
    const minute: i128 = @divFloor(@mod(sod, 3600), 60);
    const second: i128 = @mod(sod, 60);
    const weekday: i128 = @mod(days + 4, 7);

    out.* = .{
        .year = @intCast(year),
        .month = @intCast(m),
        .day = @intCast(d),
        .hour = @intCast(hour),
        .minute = @intCast(minute),
        .second = @intCast(second),
        .nanosecond = @intCast(nsec),
        .weekday = @intCast(weekday),
        .utc_offset = offset,
    };
    return true;
}

export fn SDL_OpenURL(url: [*:0]const u8) bool {
    const s = std.mem.span(url);
    if (s.len == 0 or s.len > pending_open_url.len) return false;
    const allowed = std.mem.startsWith(u8, s, "file://") or
        std.mem.startsWith(u8, s, "https://") or
        std.mem.startsWith(u8, s, "http://");
    if (!allowed) return false;
    @memcpy(pending_open_url[0..s.len], s);
    pending_open_url_len = s.len;
    has_pending_open_url = true;
    return true;
}
