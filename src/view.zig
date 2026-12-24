//! SDL3 GPU client for the same standalone world used by the park CLI.
const fast_forward = @import("presentation/fast_forward.zig");
const played = @import("game/player/played_animal.zig");
const std = @import("std");
const park = @import("park");
const sim = @import("game/simulation/simulation.zig");
const challenge = @import("ui/management/scenario.zig");
const mission = @import("presentation/mission.zig");
const workstation = @import("ui/office/workstation.zig");
const walking = @import("presentation/walk.zig");
const bindings = @import("ui/bindings.zig");
const camp_ui = @import("presentation/survival.zig");
const owner = @import("game/player/owner.zig");
const counsel = @import("ui/management/counsel.zig");
const typing = @import("ui/typing.zig");
const palette = @import("ui/palette.zig");
const Selection = @import("presentation/edit.zig").Selection;
const Editor = @import("presentation/edit.zig").Editor;
const Tools = @import("ui/management/build_tools.zig").Tools;
const finance = @import("ui/management/finance.zig");
const visits = @import("presentation/visits.zig");
const staff = @import("presentation/staff.zig");
const format = @import("saves/format.zig");
const gpu = @import("presentation/rendering/gpu.zig");
const Library = @import("presentation/models.zig").Library;
const terrain = @import("presentation/terrain.zig");
const landmarks = @import("presentation/landmarks.zig");
const residents = @import("presentation/residents.zig");
const world_pick = @import("presentation/world_pick.zig");
const hud = @import("ui/hud/hud.zig");
const Mesh = @import("presentation/rendering/mesh.zig").Mesh;
const Orbit = @import("presentation/rendering/camera.zig").Orbit;
const sdl = gpu.sdl;
pub const compact_audio = @hasDecl(sdl, "park_compact_audio");
const Allocator = std.mem.Allocator;
const photos = @import("presentation/shot.zig");
const Shot = photos.Shot;
const gestures = @import("presentation/gestures.zig");
const InputBot = @import("presentation/input_bot.zig").Bot;

test {
    _ = gestures;
    _ = mission;
    _ = @import("presentation/seabirds.zig");
    _ = @import("presentation/litter.zig");
    _ = InputBot;
}
const slots = @import("saves/slots.zig");
const files = @import("ui/management/filing.zig");
const Session = @import("presentation/platform/session.zig").Session;
const title = @import("ui/management/title.zig");
const lake_step = @import("presentation/lake_step.zig");
const Browser = @import("ui/management/browser.zig").Browser;
/// Print every static rebuild's stage times (`--sculpt_bench`, `--edit_bench`).
pub var report_rebuilds = false;
const Mode = enum { interactive, title_test, benchmark, ui_test, check, shot, shot_list, edit_test, build_test, finance_test, visitors_test, staff_test, window_test };

const Options = struct {
    file: []const u8,
    mode: Mode = .interactive,
    threads: usize = 1,
    save: ?[]const u8 = null,
    models: ?[]const u8 = null,
    shot: Shot = .{},
    views: ?[]const u8 = null,
    inputbot: ?[]const u8 = null,
    benchmark: @import("presentation/benchmark.zig").Options = .{},
    mute: bool = false,
    challenges: bool = false,
    play_test: bool = false,
    save_exit: bool = false,
    quality: ?u8 = null,

    fn parse(args: []const [:0]const u8) !Options {
        var opts: Options = .{ .file = undefined };
        var i: usize = 1;
        opts.challenges = args.len > 1 and std.mem.eql(u8, args[1], "--challenge-test");
        opts.play_test = args.len > 1 and std.mem.eql(u8, args[1], "--play-test");
        const title_test = opts.play_test or opts.challenges or (args.len > 1 and std.mem.eql(u8, args[1], "--title-test"));
        const scripted_title = args.len > 1 and (std.mem.startsWith(u8, args[1], "--inputbot=") or std.mem.eql(u8, args[1], "--inputbot"));
        if (args.len == 1 or title_test or scripted_title or std.mem.eql(u8, args[1], "--title")) {
            opts.file = "";
            opts.save_exit = true;
            if (title_test) opts.mode = .title_test;
            if (args.len > 1 and !scripted_title) i += 1;
        } else {
            if (std.mem.eql(u8, args[i], "--check")) {
                opts.mode = .check;
            } else if (std.mem.eql(u8, args[i], "--benchmark")) {
                opts.mode = .benchmark;
            } else if (std.mem.eql(u8, args[i], "--ui-test")) {
                opts.mode = .ui_test;
            } else if (std.mem.eql(u8, args[i], "--shot")) {
                opts.mode = .shot;
            } else if (std.mem.eql(u8, args[i], "--shot-list")) {
                opts.mode = .shot_list;
            } else if (std.mem.eql(u8, args[i], "--edit-test")) {
                opts.mode = .edit_test;
            } else if (std.mem.eql(u8, args[i], "--build-test")) {
                opts.mode = .build_test;
            } else if (std.mem.eql(u8, args[i], "--finance-test")) {
                opts.mode = .finance_test;
            } else if (std.mem.eql(u8, args[i], "--visitors-test")) {
                opts.mode = .visitors_test;
            } else if (std.mem.eql(u8, args[i], "--staff-test")) {
                opts.mode = .staff_test;
            } else if (std.mem.eql(u8, args[i], "--window-test")) opts.mode = .window_test;
            if (opts.mode != .interactive) i += 1;
            if (i >= args.len or (std.mem.startsWith(u8, args[i], "--") and !(opts.mode == .interactive and std.mem.eql(u8, args[i], "--continue")))) return error.InvalidArguments;
            opts.file = args[i];
            i += 1;
        }
        const windowed = opts.mode == .interactive or opts.mode == .benchmark;
        const taking_photos = opts.mode == .shot or opts.mode == .shot_list;
        if (windowed) {
            opts.shot.width = 1280;
            opts.shot.height = 720;
        }
        while (i < args.len) {
            if (opts.mode == .interactive and (std.mem.startsWith(u8, args[i], "--inputbot=") or std.mem.eql(u8, args[i], "--inputbot"))) {
                if (opts.inputbot != null) return error.InvalidArguments;
                if (args[i].len == "--inputbot".len) {
                    i += 1;
                    if (i == args.len) return error.InvalidArguments;
                    opts.inputbot = args[i];
                } else opts.inputbot = args[i]["--inputbot=".len..];
                if (opts.inputbot.?.len == 0) return error.InvalidArguments;
                i += 1;
                continue;
            }
            if (taking_photos and std.mem.eql(u8, args[i], "--hud")) {
                opts.shot.hud = true;
                i += 1;
                continue;
            }
            if (std.mem.eql(u8, args[i], "--mute")) {
                opts.mute = true;
                i += 1;
                continue;
            }
            if (opts.mode == .interactive and std.mem.eql(u8, args[i], "--save-on-exit")) {
                opts.save_exit = true;
                i += 1;
                continue;
            }
            if (i + 1 >= args.len) return error.InvalidArguments;
            defer i += 2;
            if (std.mem.eql(u8, args[i], "--threads")) {
                opts.threads = std.fmt.parseInt(usize, args[i + 1], 10) catch return error.InvalidArguments;
                if (opts.threads == 0 or opts.threads > park.jobs.MOST) return error.InvalidThreadCount;
            } else if (std.mem.eql(u8, args[i], "--quality")) {
                opts.quality = try photos.qualityIndex(args[i + 1]);
            } else if (opts.mode == .shot_list and std.mem.eql(u8, args[i], "--views") and opts.views == null and args[i + 1].len > 0) {
                opts.views = args[i + 1];
            } else if (std.mem.eql(u8, args[i], "--models") and opts.models == null) {
                opts.models = args[i + 1];
            } else if (std.mem.eql(u8, args[i], "--save") and opts.save == null) {
                opts.save = args[i + 1];
            } else if (windowed and std.mem.eql(u8, args[i], "--size")) {
                try opts.shot.option(args[i], args[i + 1]);
            } else if (opts.mode == .benchmark) {
                try opts.benchmark.option(args[i], args[i + 1]);
            } else if (taking_photos or opts.mode == .ui_test or opts.mode == .title_test) {
                try opts.shot.option(args[i], args[i + 1]);
            } else return error.InvalidArguments;
        }
        if (i != args.len or (taking_photos and opts.shot.output == null)) return error.InvalidArguments;
        if (opts.mode == .shot_list and opts.views == null) return error.InvalidArguments;
        if (!taking_photos and (opts.shot.fov != null or opts.shot.light_time != null)) return error.InvalidArguments;
        return opts;
    }
};

test "shot list requires a park, view file and output directory" {
    const t = std.testing;
    const list = try Options.parse(&.{ "view", "--shot-list", "park.save", "--views", "views.json", "--output", "shots", "--ticks", "20", "--hud", "--quality", "High" });
    try t.expectEqual(.shot_list, list.mode);
    try t.expectEqualStrings("views.json", list.views.?);
    try t.expectEqual(20, list.shot.ticks);
    try t.expectEqual(2, list.quality.?);
    try t.expect(list.shot.hud);
    try t.expectError(error.InvalidArguments, Options.parse(&.{ "view", "--shot-list", "park.save", "--output", "shots" }));
    try t.expectError(error.InvalidArguments, Options.parse(&.{ "view", "--shot-list", "park.save", "--views", "views.json" }));
    try t.expectError(error.InvalidArguments, Options.parse(&.{ "view", "--shot", "park.save", "--views", "views.json", "--output", "shot.png" }));
}

test "inputbot accepts the original schedule on a park and title only" {
    const t = std.testing;
    const title_args = try Options.parse(&.{ "view", "--inputbot=0:mark;0.5:quit" });
    try t.expectEqualStrings("", title_args.file);
    try t.expectEqualStrings("0:mark;0.5:quit", title_args.inputbot.?);
    const park_args = try Options.parse(&.{ "view", "park.save", "--inputbot", "0:Tab;2:quit", "--threads", "2" });
    try t.expectEqualStrings("0:Tab;2:quit", park_args.inputbot.?);
    try t.expectEqual(2, park_args.threads);
    try t.expectError(error.InvalidArguments, Options.parse(&.{ "view", "--inputbot=" }));
    try t.expectError(error.InvalidArguments, Options.parse(&.{ "view", "--inputbot=1:W", "--inputbot=2:quit" }));
    try t.expectError(error.InvalidArguments, Options.parse(&.{ "view", "--shot", "park.save", "--inputbot=1:quit" }));
}

test "window and benchmark share a requested size without changing offscreen defaults" {
    const t = std.testing;
    const menu_args = try Options.parse(&.{ "view", "--title" });
    try t.expectEqual(1280, menu_args.shot.width);
    try t.expectEqual(720, menu_args.shot.height);
    const play = try Options.parse(&.{ "view", "island.save", "--size", "1440x1080" });
    try t.expectEqual(1080, play.shot.height);
    const route_args = try Options.parse(&.{ "view", "--benchmark", "park.save", "--size", "932x1005", "--speed", "4", "--route", "walk" });
    try t.expectEqual(932, route_args.shot.width);
    try t.expectEqual(1005, route_args.shot.height);
    try t.expectEqual(.walk, route_args.benchmark.route);
    try t.expectEqual(4, route_args.benchmark.speed);
    const capture = try Options.parse(&.{ "view", "--shot", "park.save", "--output", "new.png" });
    try t.expectEqual(1440, capture.shot.width);
    try t.expectError(error.InvalidArguments, Options.parse(&.{ "view", "--title", "--size", "1280,720" }));
}

test "terrain and construction keep the current camera when switching from inspection or another tool" {
    const t = std.testing;
    var world: sim.Simulation = undefined;
    world.catalog = try @import("integration/catalog.zig").Catalog.defaults(t.allocator);
    defer world.catalog.?.deinit();
    var scene = Scene{
        .world = &world,
        .session = undefined,
        .window = null,
        .io = t.io,
        .mesh = Mesh.init(t.allocator),
        .renderer = undefined,
        .width = 1280,
        .height = 720,
        .orbit = .{ .target = .{ 81, 0, 16 }, .distance = 70, .extent = 512 },
    };
    for ([_]f32{ 9, 55, 320 }) |distance| {
        scene.inspector = visits.Inspector.init(&scene.orbit);
        const here = Orbit{ .target = .{ 112.75, 6.1, 215 }, .distance = distance, .extent = 512, .pitch = 0.38, .yaw = 2.7, .wheel_remaining = 0.04 };
        scene.orbit = here;
        scene.orbit.follow = 3;
        scene.orbit.tracking = true;
        scene.orbit.frame_subject = true;
        for ([_]bool{ false, true, false }) |build| {
            scene.selectEditor(build);
            try t.expect(scene.inspector == null and scene.editor.active);
            try t.expectEqual(build, scene.tools != null);
            try t.expectEqualDeep(here, scene.orbit);
        }
        scene.toggleEditor(false);
        try t.expect(!scene.editor.active);
        try t.expectEqualDeep(here, scene.orbit);
    }
}

pub const Scene = struct {
    world: *sim.Simulation,
    session: *Session,
    window: ?*sdl.SDL_Window,
    just_loaded: bool = false,
    storm: @import("presentation/storm_light.zig").Weather = .{},
    flock_time: f64 = 0,
    console: @import("presentation/dev_console.zig").Console = .{},
    drive_clock: @import("game/player/owner_ride.zig").PausedDrive = .{},
    ui: hud.Ui = .{},
    lobby: title.State = .{},
    returning: bool = false,
    return_page: ?challenge.Page = null,
    records_active: bool = false,
    // Set by the title's example parks: whatever awards they already meet
    // on opening stay closed to them for good (Matt, 2026-12-21).
    example_park: bool = false,
    last_survey: ?u64 = null,
    // Only the same immediate choice while the warning is on screen
    // confirms leaving unsaved. Resuming play or loading disarms it.
    failed_exit: ?bool = null,

    active: bool = false,
    io: std.Io,
    profile: ?std.Io.Dir = null,
    /// 0.3's saves folder beside the profile, offered in Load park.
    legacy: ?std.Io.Dir = null,
    export_folder: ?[]const u8 = null, // automatic picker response for --ui-test
    audio: @import("presentation/audio/audio.zig").Audio = .{},
    walk: walking.Controls = .{},
    animal_keys: mission.Controls = .{},
    // The park or reserve animal the player is, to notice its loss.
    played_last: ?played.Target = null,
    played_leaving: bool = false,
    // How hard the player's egg is rocking (seconds of push left) and the
    // rock's phase. Drawing only: the egg stays put in the simulation.
    egg_push: f32 = 0,
    egg_phase: f32 = 0,
    down: u8 = 0,
    touch: gestures.Gesture = .{},
    bot: ?InputBot = null,
    map_drag: ?hud.Rect = null,
    drag: f32 = 0,
    drag_start: [2]f32 = .{ 0, 0 },
    anchor: ?Selection = null,
    stamp_delay: f32 = 0,
    stamped: bool = false,
    rotating: bool = false,
    cursor: ?[3]f32 = null,
    orbit: Orbit,
    mesh: Mesh,
    renderer: *gpu.Renderer,
    models: ?*Library = null,
    room_elapsed: f32 = 0,
    overlay: bool = true,
    /// The loading screen still covers a park that is open: the Godot
    /// frontend compiles its shaders behind it (src/godot.zig `settle`).
    cover: ?f32 = null,
    /// Days of a reserve running undrawn (presentation/fast_forward.zig).
    skip: ?fast_forward.Run = null,
    capture: ?Shot = null,
    editor: Editor = .{},
    tools: ?Tools = null,
    finances: ?finance.Panel = null,
    inspector: ?visits.Inspector = null,
    roster: ?staff.Panel = null,
    graph_version: ?u64 = null,
    /// A lake's surface can move and wet no other cell (world/lakes.zig).
    lake_drop: f64 = 0,
    lake_look: u32 = 0,
    /// A step of the lakes waits a frame to be drawn.
    lake_waited: bool = false,
    /// The step of the lakes being worked out on a thread.
    lake_job: ?*lake_step.Job = null,
    /// `Library.rebuild`'s answer and the scenery it placed, at the last
    /// `load`.
    rails: bool = true,
    scenery_seen: u64 = 0,
    width: u32,
    height: u32,

    const exit_warning = "Save failed. Choose again to leave unsaved.";

    fn saveOnExit(self: *Scene) bool {
        files.save(self, .exit, null, "") catch |err| {
            if (self.failed_exit == self.returning and self.ui.remaining > 0 and
                std.mem.eql(u8, self.ui.notice[0..self.ui.notice_len], exit_warning)) return true;
            self.failed_exit = self.returning;
            self.returning = false;
            files.report(self, err);
            self.ui.message(exit_warning);
            self.ui.menu = .game;
            self.overlay = true;
            return false;
        };
        return true;
    }

    fn randomSeed(self: *Scene) u64 {
        var seed: u64 = undefined;
        self.io.random(std.mem.asBytes(&seed));
        return seed;
    }

    fn backToMenu(self: *Scene) !void {
        files.close(self);
        self.ui.menu = null;
        self.ui.rebinding = null;
        self.ui.scroll = 0;
        self.lobby.page = .home;
        self.ui.menu_nav = .{};
        if (self.profile) |dir| self.lobby.refresh(.{ .dir = dir, .alloc = self.mesh.allocator, .io = self.io }) catch |err| files.report(self, err);
    }

    pub fn syncChallenge(self: *Scene) void {
        const st = &self.world.scenario;
        self.ui.mode = self.world.progress.mode;
        self.ui.challenge = .{ .id = st.id, .editing = st.status == .editing, .practice = st.practice };
        self.ui.mission_best = if (st.practice) 0 else self.ui.awards.record(st.id);
        self.last_survey = null;
    }

    pub fn updateAwards(self: *Scene) void {
        if (!self.records_active or self.profile == null or self.world.catalog == null) return;
        const w = self.world;
        const tick = w.time.tick / 15;
        if (self.last_survey == tick and w.scenario.status != .won and w.owner.mode != .fly) return;
        self.last_survey = tick;
        const profile = &self.ui.awards;
        const prior = profile.*;
        const seconds = std.Io.Timestamp.now(self.io, .real).toSeconds();
        const day: u32 = @intCast(@max(1, @divFloor(seconds, 86400)));
        profile.survey(w, day);
        if (std.meta.eql(prior, profile.*)) return;
        profile.save(self.mesh.allocator, self.io, self.profile.?) catch {
            self.records_active = false;
            self.ui.message("Could not save achievements. Check profile storage.");
            return;
        };
        const level_id = w.scenario.id;
        if (profile.record(level_id) != prior.record(level_id)) {
            self.ui.mission_best = profile.record(level_id);
            self.ui.challenge.new_best = true;
        }
        var b: [154]u8 = undefined;
        for (@import("game/progression/achievements.zig").catalog) |entry| {
            if (prior.earned(entry.id) == 0 and profile.earned(entry.id) != 0) {
                if (w.scenario.mission() or (w.isReserve() and w.owner.active())) {
                    const text = std.fmt.bufPrint(&b, "Achievement   •   {s}", .{entry.title}) catch entry.title;
                    self.ui.message(text);
                } else {
                    self.ui.news.medal = entry.title;
                    self.ui.news.medal_time = 4;
                }
                break;
            }
        }
    }

    fn levelList(self: *Scene, page: challenge.Page) void {
        if (self.ui.at_title) self.clearTitleModals();
        var u = &self.ui.challenge;
        u.page = page;
        u.offset = 0;
        self.ui.scroll = 0;
        if (self.ui.at_title) {
            self.lobby.page = .challenge;
            u.refresh(self.profile, self.io);
        } else self.ui.show_awards = true;
    }

    fn challengeAction(self: *Scene, a: challenge.Action) !bool {
        const ui = &self.ui;
        switch (a) {
            .browse => |page| self.levelList(page),
            .back => if (ui.at_title) {
                try self.backToMenu();
            } else {
                ui.show_awards = false;
                if (ui.at_desk) self.office();
            },
            .next, .previous => ui.challenge.shift(a == .next),
            .design => |act| try ui.challenge.design(self.profile, self.io, act),
            .launch => |req| self.lobby.pending = .{ .challenge = req },
            .begin => {
                try self.world.submit(.{ .scenario = .begin });
                ui.remaining = 0;
                self.walk = .{};
                self.animal_keys = .{};
                self.ui.sense = .{};
                self.just_loaded = true;
                self.overlay = true;
            },
            .choose, .retry => {
                const st = &self.world.scenario;
                if (a == .retry) self.lobby.pending = .{ .challenge = .{ .id = st.id, .custom = st.practice, .variant = st.variant } } else self.return_page = if (st.practice) .developer else .missions;
                self.returning = true;
                return false;
            },
        }
        return true;
    }

    fn missionKey(self: *Scene, code: u32) !bool {
        const w = self.world;
        if (!played.active(w) and code != sdl.SDLK_B and (code == sdl.SDLK_F or camp_ui.handles(&self.ui, w, code))) return self.ownerKey(code);
        // 0.3.1 answered both keys on foot in a mission.
        if (!played.active(w) and (code == sdl.SDLK_TAB or code == sdl.SDLK_B)) {
            self.ui.message(if (code == sdl.SDLK_TAB) "No park view in a mission. Reach the flag." else if (w.owner.energy > 0.75) camp_ui.problem(error.NotTired) else "There is no time to sleep in a mission.");
            return true;
        }
        switch (code) {
            sdl.SDLK_ESCAPE => return self.activate(.menu),
            sdl.SDLK_F1 => self.overlay = !self.overlay,
            sdl.SDLK_F3 => return self.activate(.stats),
            // 0.3.1 hid and showed the mission's map with the minimap key.
            sdl.SDLK_M => return self.activate(.minimap),
            sdl.SDLK_V => if (played.active(w)) {
                try mission.submit(w, .view);
            } else {
                _ = self.issueOwner(.view);
            },
            sdl.SDLK_LCTRL, sdl.SDLK_RCTRL, sdl.SDLK_CAPSLOCK => {
                if (!played.active(w)) return self.ownerKey(code);
                self.walk.run = mission.standToRun(w) or !self.walk.run;
            },
            sdl.SDLK_C, sdl.SDLK_Z, sdl.SDLK_SPACE => {
                if (!played.active(w)) return self.ownerKey(code);
                if (code == sdl.SDLK_C and !self.freePointer()) mission.lieLow(w, &self.ui);
            },
            else => if (!self.freePointer()) try self.animal_keys.key(w, &self.ui, code),
        }
        return true;
    }

    fn clearTitleModals(self: *Scene) void {
        files.close(self);
        self.ui.menu = null;
        self.ui.rebinding = null;
        self.ui.scroll = 0;
        self.ui.menu_nav = .{};
        self.lobby.page = .home;
    }

    fn titleAction(self: *Scene, action: hud.TitleAction) !void {
        const l = &self.lobby;
        switch (action) {
            .new => {
                l.toggleNew(self.randomSeed(), self.ui.settings.island_size);
            },
            .starter => {
                self.example_park = true;
                l.pending = if (l.starter) |path| .{ .path = path } else .{ .fresh = .{ .seed = 12345, .size = 128, .staffed = true, .mode = .sandbox } };
            },
            .showcase => if (l.showcase) |path| {
                self.example_park = true;
                const alternate = self.modifiers() & sdl.SDL_KMOD_SHIFT != 0;
                l.pending = .{ .path = if (alternate) l.starter orelse path else path };
            },
            .resume_park => l.pending = .{ .path = "--continue" },
            .settings => {
                self.clearTitleModals();
                self.ui.menu = .graphics;
            },
            .credits => {
                self.clearTitleModals();
                if (!l.notices_loaded or l.notices.sections.items.len == 0) {
                    l.notices.load(self.mesh.allocator, self.io, l.notices_path) catch |err| {
                        std.log.warn("credits: {s}", .{@errorName(err)});
                        l.page = .credits;
                        return;
                    };
                    l.notices_loaded = true;
                }
                l.page = .credits;
            },
            .previous, .next => l.exhibit.cycle(action == .next),
        }
    }

    pub fn fitWindow(self: *Scene, window: *sdl.SDL_Window) !bool {
        var w: c_int = 0;
        var h: c_int = 0;
        if (!sdl.SDL_GetWindowSizeInPixels(window, &w, &h)) return error.NoWindowSize;
        if (w <= 0 or h <= 0 or sdl.SDL_GetWindowFlags(window) & sdl.SDL_WINDOW_MINIMIZED != 0) {
            sdl.SDL_Delay(50);
            return false;
        }
        self.width = @intCast(w);
        self.height = @intCast(h);
        return true;
    }

    pub fn packProgress(self: *Scene, checked: usize, total: usize) !void {
        const window = self.window orelse return;
        sdl.SDL_PumpEvents();
        if (sdl.SDL_HasEvent(sdl.SDL_EVENT_QUIT) or sdl.SDL_HasEvent(sdl.SDL_EVENT_WINDOW_CLOSE_REQUESTED)) return error.StartupClosed;
        if (sdl.SDL_GetTicksNS() - self.lobby.clock.previous < 100 * std.time.ns_per_ms) return;
        // fitWindow sleeps on minimized windows. Avoid adding that delay
        // to every chunk while the game starts in the background.
        if (sdl.SDL_GetWindowFlags(window) & sdl.SDL_WINDOW_MINIMIZED != 0) return;
        if (!(self.fitWindow(window) catch return error.StartupDisplayFailed)) return;
        const fraction = @as(f32, @floatFromInt(checked)) / @as(f32, @floatFromInt(total));
        title.loading(self, 0.08 + 0.8 * fraction, "Painting textures") catch return error.StartupDisplayFailed;
    }

    fn choose(self: *Scene, window: *sdl.SDL_Window) !bool {
        var prev = sdl.SDL_GetTicksNS();
        while (self.lobby.pending == null) {
            const now = sdl.SDL_GetTicksNS();
            const dt = @min(0.1, @as(f32, @floatFromInt(now - prev)) * 1e-9);
            prev = now;
            if (!try self.events(window, dt)) return false;
            if (!try self.fitWindow(window)) continue;
            self.audio.frame(self.ui.settings.audio, null, self.orbit);
            try self.lobby.draw(self, dt);
            self.inputFrame(window);
            // A menu needs no more than 60 updates a second on immediate displays.
            const spent = sdl.SDL_GetTicksNS() - now;
            if (spent < 16_666_667) sdl.SDL_DelayNS(16_666_667 - spent);
        }
        if (sdl.SDL_TextInputActive(window)) _ = sdl.SDL_StopTextInput(window);
        return true;
    }

    fn staffIsland(self: *Scene) !void {
        // Use the command queue shared with the player and the headless examples.
        try @import("game/simulation/command.zig").load(self.world, @import("content").file("examples/operations.json"));
        for (0..3320) |i| {
            if (i % 500 == 0) try title.loading(self, 0.3 + @as(f32, @floatFromInt(i)) * 0.00012, "Opening the gates");
            try self.world.step();
            // Start the visit when guests arrive. Leave the original
            // construction notifications out of the player's journal.
            while (self.world.events.pop()) |event| {
                if (event.kind == .rejected or event.kind == .hatch_failed) {
                    std.log.err("Staffed park at tick {d}: {s}", .{ event.tick, event.detail });
                    return error.StarterFailed;
                }
            }
        }
    }

    // The render thread keeps the title and SDL events moving during island
    // generation and decoding. Only the worker owns the world until join.
    // There are no simulation jobs running yet.
    const Opening = struct {
        done: std.atomic.Value(bool) = .init(false),
        failure: ?anyerror = null,
        destination: *Session,
        identity: *Browser,
        result: *LoadResult,

        fn work(self: *Opening, init: std.process.Init, request: title.Request, profile: ?std.Io.Dir) void {
            defer self.done.store(true, .release);
            self.destination.* = startSession(init, request, profile, self.identity, self.result) catch |err| {
                self.failure = err;
                return;
            };
        }
    };

    fn drawOpening(self: *Scene, request: title.Request) !void {
        if (request == .fresh) try title.loading(self, 0.16, "Raising the island") else try title.loading(self, 0.16, "Unrolling the park map");
    }

    fn openPark(self: *Scene, init: std.process.Init, request: title.Request, staged: bool, identity: *Browser, result: *LoadResult) !void {
        if (staged) {
            self.lobby.clock.reset(sdl.SDL_GetTicksNS(), self.randomSeed());
            try self.drawOpening(request);
        }
        if (staged and !@import("builtin").single_threaded) {
            var opening = Opening{ .destination = self.session, .identity = identity, .result = result };
            if (std.Thread.spawn(.{}, Opening.work, .{ &opening, init, request, self.profile })) |thread| {
                var paint_error: ?anyerror = null;
                var painted = sdl.SDL_GetTicksNS();
                while (!opening.done.load(.acquire)) {
                    sdl.SDL_Delay(4);
                    const now = sdl.SDL_GetTicksNS();
                    if (now - painted < 33 * std.time.ns_per_ms) continue;
                    painted = now;
                    if (self.window) |window| {
                        if (@hasDecl(sdl, "SDL_PumpEvents")) sdl.SDL_PumpEvents();
                        if (!(self.fitWindow(window) catch false)) continue;
                    }
                    self.drawOpening(request) catch |err| {
                        paint_error = err;
                        break;
                    };
                }
                thread.join();
                if (opening.failure) |err| return err;
                if (paint_error) |err| {
                    self.session.deinit();
                    return err;
                }
                return;
            } else |_| {} // A platform without spare threads still loads a park.
        }
        self.session.* = try startSession(init, request, self.profile, identity, result);
    }

    pub fn enter(self: *Scene, init: std.process.Init, opts: Options) !void {
        const request = self.lobby.pending.?;
        self.lobby.pending = null;
        const example = self.example_park;
        self.example_park = false;
        const staged = self.ui.at_title or opts.mode == .interactive;
        var identity = Browser{};
        var result: LoadResult = .current;
        errdefer park.world.shutdown();
        try self.openPark(init, request, staged, &identity, &result);
        errdefer self.session.deinit();
        try park.jobs.start(init.io, opts.threads);
        if (request == .fresh and request.fresh.staffed) {
            try self.staffIsland();
            self.world.events.log.clear();
        }
        if (example and self.world.catalog != null) {
            const p = &self.world.progress;
            p.waived = (p.waived orelse 0) | @import("game/progression/achievements.zig").State.met(self.world);
        }
        if (opts.mode == .shot or opts.mode == .shot_list or opts.mode == .ui_test) for (0..opts.shot.ticks) |_| try self.world.step();
        const m = &park.world.get().map;
        self.orbit = Orbit.home(self.world, @floatCast(m.cellSize() * @as(f64, @floatFromInt(m.n))));
        if (staged) try title.loading(self, 0.78, "Planting forests");
        try self.load();
        // The browser has little memory to spare and loads these as needed.
        if (!@import("web/edition.zig").browser) {
            const zone = park.trace.zone(@src(), "First-use models");
            defer zone.end();
            try @import("presentation/wild_pose.zig").prepare(self.world);
            if (self.models) |lib| try lib.loadProps();
        }
        files.close(self);
        self.ui = .{
            .settings = self.ui.settings,
            .browser = identity,
            .awards = self.ui.awards,
            .seed = if (self.world.catalog != null) self.world.input.seed else null,
            .map = self.ui.map,
        };
        self.active = true;
        if (staged and (self.console.enabled or (opts.mode == .title_test and init.environ_map.get("PARK_TEST_HUGE") != null))) self.lobby.clock.first_world = 3;
        self.syncChallenge();
        self.overlay = true;
        self.lobby.page = .home;
        switch (result) {
            .current => {},
            .earlier => self.ui.message("Skipped an unreadable save. Loaded an earlier park."),
        }
        const starting = request == .fresh and !request.fresh.staffed;
        // Keep a new park and a save made before the first hatch at the
        // landing. Leave room below it for the construction palette.
        if (starting or (self.world.catalog != null and self.world.progress.mode == .park and self.world.population.?.registry.count(.dinosaur) == 0)) {
            self.editor.landing(m, &self.orbit);
            // CameraRig starts sixteen cells inland from the landing.
            const shore = @import("world/island.zig").landing(m);
            const target = m.cellCenter(@mod(shore, m.n), @min(m.n - 1, @divTrunc(shore, m.n) + 16));
            self.orbit.target = .{ @floatCast(target.x), @floatCast(target.y), @floatCast(target.z) };
            self.orbit.distance = 70;
            self.orbit.pitch = std.math.degreesToRadians(48.0);
            self.editor.aim(m, &self.orbit);
        }
        if (starting) {
            self.ui.welcome = true;
            self.ui.intro = 10;
        }
    }

    pub fn leave(self: *Scene) !void {
        files.settle(self);
        self.audio.leavePark();
        files.close(self);
        self.skip = null;
        self.walk = .{};
        self.lake_waited = false;
        lake_step.finish(self);
        if (self.window) |window| _ = sdl.SDL_SetWindowRelativeMouseMode(window, false);
        self.session.deinit();
        self.active = false;
        park.world.shutdown();
        if (self.models) |lib| lib.resetPark();
        self.ui.map.deinit();
        self.ui = .{ .settings = self.ui.settings, .at_title = true, .awards = self.ui.awards };
        self.editor = .{};
        self.tools = null;
        self.finances = null;
        self.inspector = null;
        self.roster = null;
        self.graph_version = null;
        self.cursor = null;
        self.returning = false;
        self.failed_exit = null;
        self.just_loaded = false;
        self.down = 0;
        self.map_drag = null;
        self.drag = 0;
        self.anchor = null;
        self.lobby.picker_ready = false;
        self.lobby.exhibit.cycle(true);
        try title.stage(self.renderer, &self.mesh);
        try self.backToMenu();
        if (self.return_page) |page| self.levelList(page);
        self.return_page = null;
    }

    pub fn load(self: *Scene) !void {
        // An edit came while a lake step was still being worked out. Show
        // that first: what changed since is then all this has to build.
        lake_step.finish(self);
        const zone = park.trace.zone(@src(), "Park mesh rebuild");
        defer zone.end();
        const load_start = sdl.SDL_GetTicksNS();
        self.storm = .{};
        self.flock_time = @as(f64, @floatFromInt(self.world.time.tick)) / 15;
        const m = &park.world.get().map;
        var clock = LoadClock.start();
        // The desktop park keeps its static buffers between rebuilds.
        const kept: ?*terrain.Cache = if (@import("presentation/rendering/host.zig").page) null else if (self.models) |lib| &lib.batch.terrain else null;
        var land = if (kept) |c| c.borrow(0) else Mesh.init(self.mesh.allocator);
        defer if (kept) |c| c.keep(0, &land) else land.deinit();
        const n: usize = @intCast(m.n);
        // Reserve the real terrain and the typical scenery together. Avoid a
        // reallocating copy while uploading a dense forest.
        try land.reserve(3 * n * n + self.world.scenery.rows.len * 85);
        const rails = if (self.models) |models| try models.rebuild(&land, self.world) else true;
        // The cells changed since the last build: tiles and meadow patches
        // away from them keep their vertices, and Godot their chunks.
        land.climate = self.world.climate();
        if (land.terrain_cache) |tiles| try tiles.compare(m, self.world.input.seed ^ land.climate.id());
        // Godot sorts its own chunks: cached tiles and meadow patches are
        // handed over where they are, not copied into one buffer.
        const segmented = comptime @hasDecl(@TypeOf(self.renderer.*), "uploadSegments");
        if (land.terrain_cache) |tiles| tiles.segmented = segmented and kept != null;
        clock.lap(0);
        if (self.ui.at_title) try title.loading(self, 0.92, "Laying the turf");
        var lakes = if (kept) |c| c.borrow(1) else Mesh.init(self.mesh.allocator);
        defer if (kept) |c| c.keep(1, &lakes) else lakes.deinit();
        const c = try terrain.addLayers(&land, &lakes, m, rails);
        if (self.models == null) {
            if (self.world.catalog != null)
                try landmarks.addPark(&land, self.world.scenery.rows)
            else
                try landmarks.add(&land, self.world.scenery.rows);
        }
        try terrain.addSurroundings(&land, m);
        clock.lap(1);
        const cover_start = try terrain.addMeadow(&land, m, self.world.input.seed);
        clock.lap(2);
        const water_start: u32 = @intCast(land.vertices.items.len);
        try land.vertices.appendSlice(land.allocator, lakes.vertices.items);
        if (land.terrain_cache) |tiles| tiles.describe(self.renderer);
        const handed = if (comptime segmented) try self.uploadSegments(&land, cover_start, water_start) else false;
        if (!handed) try self.renderer.uploadStatic(land.vertices.items, cover_start, water_start);
        clock.lap(3);
        self.ui.seed = if (self.world.catalog != null) self.world.input.seed else null;
        try self.renderer.uploadMap(m);
        if (land.terrain_cache) |tiles| tiles.finish();
        clock.lap(4);
        self.ui.map.cells = @intCast(m.n);
        self.graph_version = self.world.input.graph_version;
        self.lake_drop = park.world.get().map.lake_drop;
        self.lake_look = park.world.get().map.lake_look;
        self.rails = rails;
        self.scenery_seen = lake_step.sceneryKey(self.world);
        var line: [320]u8 = undefined;
        self.console.parkBuilt(std.fmt.bufPrint(&line, "PARK terrain={d} water={d} paths={d} roads={d} tracks={d} bridges={d} fences={d} gates={d} scenery={d} static_triangles={d} stages_ms=(models {d:.1} land {d:.1} cover {d:.1} upload {d:.1} map {d:.1})", .{
            c.cells,     c.water,     c.paths,     c.roads,     c.tracks,    c.bridges, c.fences, c.gates, self.world.scenery.rows.len, land.vertices.items.len / 3,
            clock.ms[0], clock.ms[1], clock.ms[2], clock.ms[3], clock.ms[4],
        }) catch "PARK", sdl.SDL_GetTicksNS() -| load_start);
        if (report_rebuilds) std.debug.print("REBUILD ms={d:.1} stages_ms=(models {d:.1} land {d:.1} cover {d:.1} upload {d:.1} map {d:.1})\n", .{
            @as(f64, @floatFromInt(sdl.SDL_GetTicksNS() -| load_start)) / std.time.ns_per_ms, clock.ms[0], clock.ms[1], clock.ms[2], clock.ms[3], clock.ms[4],
        });
    }

    /// The static buffers hold only what no cache keeps (scenery without a
    /// model, fences, the open sea); the renderer takes the cached tiles
    /// and meadow patches where they are. False when the build was not
    /// segmented.
    fn uploadSegments(self: *Scene, land: *const Mesh, cover_start: u32, water_start: u32) !bool {
        const tiles = land.terrain_cache orelse return false;
        if (!tiles.segmented) return false;
        try self.renderer.uploadSegments(land.vertices.items, cover_start, water_start, try tiles.segments());
        return true;
    }

    fn brushSelection(self: *Scene) Selection {
        const m = &park.world.get().map;
        var current = self.editor.selection(m, self.targets());
        if (self.tools == null) current.point(self.world, if (self.anchor) |*first| first else null);
        if (self.tools == null and current.brush.planting()) {
            current.plants = @import("presentation/tree_brush.zig").plan(m, self.world, current.action(), current.settings.paint, current.settings.stroke);
            return current;
        }
        if (self.tools == null and current.disc() != null) return current;
        if (self.tools == null and (current.brush.tool == .fence or current.brush.tool == .high_fence)) {
            if (self.anchor) |start| if (self.drag >= 5) {
                current = current.withDrag(start);
            };
            current.fences = @import("world/edit.zig").FenceDrag.plan(self.world, current.action());
            return current;
        }
        if (self.anchor) |start| {
            if (self.drag >= 5 or start.round != null) return current.withDrag(start);
            // Use the initial contact for a click. Anchors remain bare so
            // even a drag ending in the same cell cannot demolish a lot.
            if (start.brush.extra == .bulldoze and current.brush.extra == .bulldoze) current = start;
        }
        if (self.tools == null and current.brush.extra == .bulldoze and current.settings.paint == 0)
            current.removal = @import("ui/management/bulldozer.zig").Target.pick(self.world, current.contact);
        return current;
    }

    pub fn hudInfo(self: *Scene) hud.Info {
        const w = self.world;
        const p = &w.population.?;
        var info = hud.Info{ .tick = w.time.tick, .guests = w.visitors.kernel.table.used, .dinos = p.registry.count(.dinosaur), .paused = w.time.paused or self.ui.welcome, .speed = w.time.speed, .following = null };
        if (self.orbit.follow) |i| {
            const d = p.herd.kernel.dinoRow(i);
            info.following = @intFromFloat(d.number);
            info.health = @floatCast(d.health);
            info.hunger = @floatCast(park.animals.felt(d.hunger));
            info.thirst = @floatCast(park.animals.felt(d.thirst));
        }
        info.can_build = w.catalog != null;
        if (w.economy) |*book| {
            info.cash = book.cash;
            if (self.finances) |*panel| {
                info.finances = panel.report(w.catalog.?.data(), book);
            }
        }
        // A tool held beside Finances or Staff still shows its cursor,
        // flyout and price (item-151).
        if (self.roster) |*panel| info.roster = panel.report(w);
        if (info.finances != null or info.roster != null) {} else if (self.inspector) |*panel| {
            info.visitors = panel.report(w);
            if (info.visitors.?.guest) |*guest| {
                if (guest.phase == .assisted) guest.destination = "MEDIC REQUESTED";
                // Aboard a bus or safari, the vehicle owns the interpolated
                // pose. The hidden guest row stores only the latest tick.
                const person = p.registry.get(panel.handle.?) orelse return info;
                const h = person.vehicle orelse return info;
                const carrier = p.registry.get(h) orelse return info;
                guest.position = residents.dutyPosition(carrier, w.time.alpha());
            }
            return info;
        }
        if (self.editor.active) {
            const sel = self.brushSelection();
            info.editing = sel;
            if (self.tools) |*tools| info.building = tools.aim(w, sel.x, sel.z);
            if (w.economy != null and w.catalog != null and !w.isReserve()) info.estimate = self.ui.quote.query(w, sel, if (self.tools) |*t| t else null, info.building);
        }
        return info;
    }

    pub fn observe(self: *Scene) void {
        const stream = &self.world.events;
        if (stream.dropped != 0) std.debug.print("Viewer missed {d} events\n", .{stream.dropped});
        while (stream.pop()) |event| {
            self.console.event(event);
            if (event.kind == .lightning) self.storm.flash = 1;
            self.audio.event(event, self.world.isReserve());
            @import("presentation/attack_bar.zig").event(&self.ui.attack, self.world, event, self.ui.story_ui.now_ns);
            camp_ui.notify(&self.ui, self.world, event);
            if (self.ui.encouragement.speaker(self.world, event)) |person| {
                if (self.audio.reply(self.world, person, event.detail)) |line| {
                    self.ui.message(line);
                    if (@import("game/advisers/speech.zig").speakerName(self.world, person)) |who| {
                        self.ui.attendant = who.first;
                        self.ui.speaker_surname = who.last;
                    }
                    self.ui.remaining = 6;
                } else if (person.kind == .guest) {
                    self.ui.message("The party is happy to have met you.");
                }
            }
            if (event.kind == .rejected) {
                self.console.refused(self.world, event);
            } else if (event.kind == .hatch_failed or (event.kind == .park_closed and event.detail.len != 0)) {
                std.debug.print("{s} at tick {d} due to {s}\n", .{ @tagName(event.kind), event.tick, event.detail });
                if (self.tools) |*tools| tools.due = null;
            } else continue;
            if (self.finances) |*panel| {
                panel.feedback = .{ .rejected = event.detail };
            } else if (self.roster) |*panel| {
                panel.feedback = .{ .rejected = event.detail };
            } else if (self.editor.active) self.editor.feedback = .{ .rejected = event.detail };
        }
        stream.clear();
        self.console.notices(self.world);
        self.ui.unread = stream.log.unread;
        @import("ui/management/advice.zig").notify(&self.ui, self.world);
    }

    pub fn draw(self: *Scene, actors: bool) !void {
        if (self.skip != null) return fast_forward.draw(self);
        self.observe();
        self.updateAwards();
        if (self.ui.modal(self.world)) self.overlay = true;
        try lake_step.take(self);
        const version = self.world.input.graph_version;
        const stepped = self.lake_drop != park.world.get().map.lake_drop or self.lake_look != park.world.get().map.lake_look;
        // A step of the lakes already took a good part of this frame, and
        // 5 cm of water can wait for the next one.
        // So can a tree that came up or fell by itself.
        const quiet = if (self.graph_version != version) lake_step.natural(self.world) else stepped;
        const lake_only = quiet and self.graph_version != null and version -% self.graph_version.? <= 1;
        if (lake_only and !self.lake_waited) {
            self.lake_waited = true;
        } else if (stepped or self.graph_version != version) {
            self.lake_waited = false;
            if (!(lake_only and lake_step.start(self))) try self.load();
        }
        self.mesh.clear();
        self.orbit.track(self.world);
        self.ui.range.update(self.world, &self.orbit);
        const info = self.hudInfo();
        if (info.roster) |report| {
            if (report.worker) |worker| self.roster.?.track(&self.orbit, worker);
        }
        if (info.visitors) |report| {
            if (report.guest) |guest| {
                if (self.ui.guests.page != .list) self.inspector.?.track(&self.orbit, guest);
            }
        }
        self.orbit.frame(&park.world.get().map, self.world);
        const aspect = @as(f32, @floatFromInt(self.width)) / @as(f32, @floatFromInt(self.height));
        self.ui.survival.free_pointer = self.freePointer();
        if (self.ui.survival.free_pointer) self.ui.survival.aiming = false;
        self.walk.aim = camp_ui.ready(&self.ui, self.world);
        self.walk.orient(self.world, &self.orbit);
        camp_ui.sight(&self.ui, self.world, &self.orbit);
        if (played.active(self.world)) {
            mission.camera(&self.orbit, self.world);
            if (!self.world.scenario.mission()) {
                const now = played.target(self.world);
                if (self.played_last) |last| if (last == .egg and now.? != .egg) self.ui.message("You hatched!");
                self.played_last = now;
            }
        } else if (self.played_last) |last| self.leftAnimal(last);
        const indoors = @import("game/buildings/rooms.zig").current(self.world);
        if (self.ui.at_desk and indoors != null) {
            workstation.focus(&self.orbit, self.world, aspect);
            const t = 1 - self.ui.desktop.approach;
            self.orbit.target[0] += 0.38 * t * t;
        }
        if (self.capture) |shot| {
            shot.apply(&self.orbit);
        } else if (!self.world.owner.active() and !played.active(self.world)) {
            self.orbit.clearTerrain(&park.world.get().map);
        }
        var camera = self.orbit.camera(aspect);
        const settings = &self.ui.settings;
        const quality = settings.quality;
        self.mesh.effects = settings.effects;
        camera.environment = .{ @floatFromInt(settings.water), @floatFromInt(@intFromBool(settings.effects)), 0.7, 0 };
        camera.graphics = .{ @floatFromInt(settings.shadow), @floatFromInt(settings.clutter), @floatFromInt(settings.surface), @floatFromInt(settings.night) };
        const sim_time = self.world.time;
        const seconds = (@as(f64, @floatFromInt(sim_time.tick % (4096 * 15))) + sim_time.alpha()) / 15;
        camera.details = .{ @floatCast(seconds), @floatFromInt(quality), @floatCast(park.world.get().map.cellSize()), 0 };
        // A comparison can pose clear outdoor light without moving any
        // visitors or changing the weather in the saved simulation.
        const fixed_sun = if (self.capture) |shot| shot.light_time else null;
        if (fixed_sun) |phase| {
            const sun = @import("presentation/sun.zig");
            if (phase > 1) sun.night(&camera, (phase - 1) * 2) else sun.illuminate(&camera, phase);
            if (self.capture.?.weather) |pose| pose.pose(&camera);
        } else if (self.world.catalog) |*cat| {
            const day = @import("game/economy/economy.zig").dayTicks(cat.data());
            const reserve = @import("game/survival/reserve.zig");
            const wild = self.world.isReserve();
            const t = sim_time.tick % (if (wild) reserve.dayTicks(self.world) else day);
            const phase = (@as(f64, @floatFromInt(t)) + sim_time.alpha()) / @as(f64, @floatFromInt(day));
            if (t >= day) @import("presentation/sun.zig").night(&camera, @floatCast((phase - 1) * 2)) else @import("presentation/sun.zig").illuminate(&camera, @floatCast(phase));
            const state = if (wild) reserve.season(self.world) else @import("game/missions/scenario.zig").forecast(self.world, sim_time.tick, sim_time.alpha());
            @import("presentation/sun.zig").weather(&camera, state);
            self.storm.outdoor(&camera);
        }
        if (indoors != null) {
            camera.graphics[0] = 0;
            camera.weather = @splat(0);
            camera.environment[2] = 0;
            camera.environment[3] = 0;
            camera.sunlight = .{ 0.24, 0.92, 0.27, 0.85 };
            camera.sky = .{ 0.96, 0.9, 0.8 };
            camera.fog_start = 34;
            camera.fog_end = 44;
        }
        @import("presentation/lamps.zig").collect(&camera, self.world, indoors);
        if (actors) try @import("presentation/passage.zig").nearby(&self.mesh, &camera, self.world, self.models != null);
        const range = [_]f32{ 0.70, 1, 1.24, 1.55 };
        camera.fog_end = camera.fog_start + (camera.fog_end - camera.fog_start) * range[settings.view_range];
        const graze = try self.renderer.pasture.refresh(self.world);
        if (self.models) |models| {
            if (graze) models.browse(self.world);
            const time = &self.world.time;
            models.roomTime(indoors != null, self.room_elapsed);
            self.room_elapsed = 0;
            const following = self.world.owner.active() or (self.orbit.follow != null and self.orbit.tracking) or self.ui.range.following or
                (self.inspector != null and self.inspector.?.following and self.ui.guests.page != .list) or
                (self.roster != null and self.roster.?.following);
            {
                const begin_zone = park.trace.zone(@src(), "Models begin");
                defer begin_zone.end();
                try models.begin(camera, self.orbit.target, self.orbit.distance, (@as(f64, @floatFromInt(time.tick)) + time.alpha()) / 15, following);
                models.sniff.update(self.world, self.ui.sense.open, models.seconds);
            }
            if (actors) try @import("presentation/passage.zig").nearbyModels(&self.mesh, &camera, self.world, models);
            if (actors and indoors == null)
                try models.shoals.draw(self.world, &models.view, &models.batch, models);
        }
        const actors_zone = park.trace.zone(@src(), "Actors and previews");
        if (actors) {
            if (indoors) |frame| try walking.interior(&self.mesh, self.models, self.world, frame) else try residents.addWithModels(&self.mesh, self.world, self.models);
            if (self.models) |models| self.audio.poses(models);
            if (self.ui.placing_owner and self.overlay) try walking.marker(&self.ui, &self.mesh, self.models, self.world, self.orbit, if (self.underMouse() == null) self.terrainPoint() else null);
            if (indoors == null) try @import("presentation/litter.zig").draw(&self.mesh, self.models, camera, self.world.visits.litter.items);
            if (indoors == null and settings.effects) {
                const clock = if (self.capture != null) @as(f64, @floatFromInt(sim_time.tick)) / 15 else self.flock_time;
                try @import("presentation/seabirds.zig").draw(&self.mesh, self.models, camera, self.world.input.seed, self.orbit.extent, clock);
            }
            if (self.world.scenario.mission() or @import("game/player/played_animal.zig").active(self.world)) try mission.world(&self.mesh, self.world, self.models, camera.environment[2]);
            if (indoors == null and self.world.catalog != null) try @import("presentation/animal.zig").world(&self.mesh, self.models, self.world, camera, self.eggView());
            if (indoors == null and self.world.isReserve() and !played.active(self.world)) try camp_ui.world(&self.mesh, self.models, &self.ui, self.world, self.orbit);
            try walking.draw(&self.mesh, self.models, self.world, self.orbit);
            if (self.world.owner.mode == .fly) try @import("presentation/story_gun.zig").world(&self.mesh, self.models, self.world, self.orbit);
        }
        if (info.editing) |sel| {
            const map = &park.world.get().map;
            var shown = sel;
            if (info.estimate) |estimate| if (estimate.reason) |why| {
                if (sel.feedback == .ready or sel.drag != null) shown.feedback = .{ .rejected = @errorName(why) };
            };
            if (info.building) |preview| {
                if (self.models) |models| try preview.showModel(models, self.world, shown.feedback == .rejected);
                try preview.draw(&self.mesh, map, shown.feedback == .rejected);
            } else {
                if (shown.brush.tool == .rock)
                    try @import("presentation/landscape.zig").previewRock(&self.mesh, self.models, self.world, &shown);
                try shown.draw(&self.mesh, map);
            }
        }
        if (self.ui.measuring and self.overlay) {
            self.ui.hover_point = self.terrainPoint();
            if (self.ui.from) |a| {
                if (self.ui.to orelse self.ui.hover_point) |b| {
                    const geo = @import("presentation/rendering/mesh.zig");
                    const marks = @import("presentation/rendering/marks.zig");
                    const lift: geo.Vec = .{ 0, 0.24, 0 };
                    const r = self.orbit.distance * 0.0016;
                    try self.mesh.mark(geo.add(a, lift), geo.add(b, lift), r, marks.ready);
                    for ([_]geo.Vec{ a, b }) |p| try self.mesh.mark(p, geo.add(p, geo.mul(lift, 4)), 2 * r, marks.gold);
                }
            }
        }
        try @import("presentation/rendering/marks.zig").draw(&self.mesh, &camera);
        actors_zone.end();
        self.ui.has_cursor = self.cursor != null;
        try @import("presentation/wild_splash.zig").drawDust(&self.mesh, &camera);
        if (!sim_time.paused or self.capture != null) try @import("presentation/rain.zig").around(&self.mesh, camera, self.orbit.target);
        const hud_start: u32 = @intCast(self.mesh.vertices.items.len);
        if (!self.overlay) self.ui.used = 0;
        if (self.cover) |progress| {
            try title.loadingOver(self, sdl.SDL_GetTicksNS(), progress, "Lighting the park");
        } else if (self.overlay) {
            const hud_zone = park.trace.zone(@src(), "HUD");
            defer hud_zone.end();
            try hud.render(&self.ui, &self.mesh, self.width, self.height, info, self.world, self.orbit, if (self.tools) |*t| t else null);
        }
        {
            const audio_zone = park.trace.zone(@src(), "Audio");
            defer audio_zone.end();
            self.audio.frame(settings.audio, self.world, self.orbit);
        }
        {
            const submit_zone = park.trace.zone(@src(), "Renderer submit");
            defer submit_zone.end();
            try self.renderer.draw(self.mesh.vertices.items, camera, hud_start, settings);
        }
        const clock = &self.lobby.clock;
        if (clock.first_world != 0) {
            clock.frame(sdl.SDL_GetTicksNS(), "First park frames");
            clock.first_world -= 1;
            if (clock.first_world == 0) {
                std.debug.print("[loading] {d} cells, {d} frames incl. 3 in park, {d} ms, longest {d} ms ({s})\n", .{ park.world.get().map.n, clock.frames, (clock.previous - clock.start) / std.time.ns_per_ms, clock.gap / std.time.ns_per_ms, clock.slowest });
            }
        }
    }

    fn toggleEditor(self: *Scene, construction: bool) void {
        if (construction and self.world.catalog == null) return;
        if (!dockPanel(self.ui.panel)) self.ui.panel = .none;
        self.ui.scroll = 0;
        self.ui.measuring = false;
        self.cursor = null;
        self.editor.active = !self.editor.active or construction != (self.tools != null);
        self.tools = null;
        if (self.editor.active) {
            if (construction) {
                self.tools = Tools.init(self.world.catalog.?.data());
                self.tools.?.food_theme = self.ui.food_theme;
            }
            self.overlay = true;
            self.ui.range.tracking = null;
            self.ui.range.following = false;
            self.orbit.follow = null;
            self.orbit.tracking = false;
            self.orbit.frame_subject = false;
            self.editor.feedback = .ready;
        }
    }

    // A palette click should leave the park exactly where the player was
    // looking, even when closing an inspector with a saved return view.
    fn selectEditor(self: *Scene, construction: bool) void {
        const here = self.orbit;
        self.dropTool();
        self.orbit = here;
        self.toggleEditor(construction);
    }

    fn refuse(self: *Scene, err: anyerror) void {
        self.editor.feedback = .{ .rejected = @errorName(err) };
        self.overlay = true;
    }

    fn inspectLot(self: *Scene, id: u32) void {
        self.overviewMode();
        self.ui.inspected = id;
        self.ui.scroll = 0;
        self.ui.inspected_fence = null;
        self.ui.panel = .inspection;
    }

    fn applyBrush(self: *Scene) void {
        const m = &park.world.get().map;
        const sel = self.brushSelection();
        const floor = self.orbit.focusFloor(m);
        if (self.tools == null and sel.alreadyPaved(m)) return self.refuse(error.AlreadyPaved);
        if (self.tools) |*tools| {
            const data = self.world.catalog.?.data();
            // A successful move or demolition clears the held building.
            const mode = tools.mode;
            const picked = tools.selected;
            const placed = tools.aim(self.world, sel.x, sel.z).site;
            const submitted = tools.apply(self.world, sel.x, sel.z) catch |err| return self.refuse(err);
            if (!submitted) {
                self.editor.feedback = .ready;
                return;
            }
            self.audio.ui(if (mode == .demolish) .bulldoze else .build);
            if (mode == .hatch and tools.release_only) {
                self.overviewMode();
                self.ui.panel = .dinosaurs;
                return;
            }
            if (mode == .demolish) return self.overviewMode();
            if (mode == .build or mode == .move) {
                const b = if (picked) |row| row.definition(data) else &data.buildings[tools.choices[tools.index]];
                // A second entrance has a different price. Make it an
                // explicit choice, and leave the player ready to lay paths.
                if (b.kind == .entrance) {
                    self.toggleEditor(false);
                    self.editor.index = palette.findTool(.path).index;
                    self.ui.message("Connect the gate to your park with a path.");
                    return;
                }
                // BuildTool posts this after a tour station that does not
                // yet touch track. The later inspector line is separate.
                if (mode == .build and b.kind == .tour) {
                    if (self.world.buildings.at(data, placed.x, placed.z)) |id| {
                        const lot = self.world.buildings.get(id).?;
                        const sites = @import("game/buildings/building_site.zig");
                        if (sites.trackAccess(&park.world.get().map, b, lot.site) < 0) {
                            self.ui.message("Now lay tour track starting beside the station.");
                        }
                    }
                }
                if (picked) |row| return self.inspectLot(row.id);
                if (b.unique) {
                    if (self.world.buildings.at(data, sel.x, sel.z)) |id| return self.inspectLot(id);
                    return self.overviewMode();
                }
            }
        } else {
            const action = sel.action();
            const command = sel.route;
            if (sel.plants) |*plan| {
                var batch: @import("presentation/tree_brush.zig").Batch = undefined;
                if (self.anchor == null) self.editor.settings.stroke +%= 1;
                const actions = plan.actions(action.tool, &batch) catch |err| return self.refuse(err);
                self.world.submit(.{ .edit = actions }) catch |err| return self.refuse(err);
            } else if (sel.fences) |*plan| {
                var batch: @import("world/edit.zig").FenceDrag.Batch = undefined;
                const actions = plan.actions(action, &batch) catch |err| return self.refuse(err);
                self.world.submit(.{ .edit = actions }) catch |err| return self.refuse(err);
            } else if (sel.round) |st| {
                self.world.submit(.{ .sculpt = st }) catch |err| return self.refuse(err);
            } else if (sel.brush.extra == .bulldoze) {
                if (sel.removal) |target| {
                    target.submit(self.world) catch |err| return self.refuse(err);
                } else self.world.submit(.{ .bulldoze = .{ .x = action.x, .z = action.z, .width = action.width, .depth = action.depth, .disc = sel.disc() } }) catch |err| return self.refuse(err);
            } else if (sel.brush.extra == .grass) {
                self.world.submit(.{ .grass = .{ .x = action.x, .z = action.z, .width = action.width, .depth = action.depth, .disc = sel.disc() } }) catch |err| return self.refuse(err);
                self.renderer.pasture.invalidate();
            } else if (command) |line| {
                self.world.submit(.{ .line = line }) catch |err| return self.refuse(err);
            } else self.world.submit(.{ .edit = &.{action} }) catch |err| return self.refuse(err);
        }
        // Only edits that actually change the ground under the focus move it.
        self.orbit.target[1] += self.orbit.focusFloor(m) - floor;
        self.editor.feedback = .applied;
        if (self.tools == null) self.audio.ui(if (sel.lifting() or sel.brush.extra == .bulldoze) .bulldoze else .build);
    }

    /// The finance sheet temporarily covers the cursor. Keep its selection
    /// and any held building intact when the player returns to the island.
    fn financeKey(self: *Scene, code: u32) bool {
        const w = self.world;
        if (w.economy == null) return false;
        if (code == sdl.SDLK_F) {
            self.ui.scroll = 0;
            self.finances = if (self.finances == null) .{} else null;
            self.overlay = true;
            return true;
        }
        const panel = if (self.finances) |*p| p else return false;
        const input: finance.Input = switch (code) {
            sdl.SDLK_ESCAPE => {
                self.finances = null;
                return true;
            },
            sdl.SDLK_TAB, sdl.SDLK_BACKSPACE => {
                panel.cycle(w.catalog.?.data(), code == sdl.SDLK_BACKSPACE);
                return true;
            },
            sdl.SDLK_PLUS, sdl.SDLK_EQUALS, sdl.SDLK_KP_PLUS => .increase,
            sdl.SDLK_MINUS, sdl.SDLK_KP_MINUS => .decrease,
            sdl.SDLK_L => .borrow,
            sdl.SDLK_P => .repay,
            sdl.SDLK_SPACE, sdl.SDLK_1, sdl.SDLK_2, sdl.SDLK_4, sdl.SDLK_PERIOD => return false,
            else => return true,
        };
        panel.submit(w, input) catch |err| {
            panel.feedback = .{ .rejected = @errorName(err) };
        };
        return true;
    }

    fn guestKey(self: *Scene, code: u32) bool {
        const w = self.world;
        if (w.catalog == null) return false;
        if (self.inspector) |*panel| {
            const parties = w.visits.parties.items;
            if (code == sdl.SDLK_TAB or code == sdl.SDLK_BACKSPACE or code == sdl.SDLK_N) {
                self.ui.guests.page = .guest;
                self.ui.scroll = 0;
            }
            switch (code) {
                sdl.SDLK_G, sdl.SDLK_ESCAPE => {
                    self.orbit = panel.return_to;
                    self.inspector = null;
                },
                sdl.SDLK_TAB, sdl.SDLK_BACKSPACE => panel.cycle(parties, code == sdl.SDLK_BACKSPACE),
                sdl.SDLK_N => panel.nextGuest(parties),
                sdl.SDLK_SPACE, sdl.SDLK_1, sdl.SDLK_2, sdl.SDLK_4, sdl.SDLK_PERIOD => return false,
                else => {},
            }
            return true;
        }
        if (code != sdl.SDLK_G) return false;
        self.inspector = visits.Inspector.init(&self.orbit);
        self.ui.guests = .{ .page = .list };
        self.ui.scroll = 0;
        self.overlay = true;
        return true;
    }

    fn staffKey(self: *Scene, code: u32) bool {
        const w = self.world;
        if (w.catalog == null or self.inspector != null) return false;
        if (self.roster) |*panel| {
            switch (code) {
                sdl.SDLK_J, sdl.SDLK_ESCAPE => {
                    self.orbit = panel.return_to;
                    self.roster = null;
                },
                sdl.SDLK_TAB, sdl.SDLK_BACKSPACE => panel.cycle(code == sdl.SDLK_BACKSPACE),
                sdl.SDLK_N => panel.nextWorker(w.ops.actors.items),
                sdl.SDLK_PLUS, sdl.SDLK_EQUALS, sdl.SDLK_KP_PLUS, sdl.SDLK_MINUS, sdl.SDLK_KP_MINUS => {
                    const hire = code != sdl.SDLK_MINUS and code != sdl.SDLK_KP_MINUS;
                    panel.adjust(w, hire) catch |err| {
                        panel.feedback = .{ .rejected = @errorName(err) };
                    };
                },
                sdl.SDLK_SPACE, sdl.SDLK_1, sdl.SDLK_2, sdl.SDLK_4, sdl.SDLK_PERIOD => return false,
                else => {},
            }
            return true;
        }
        if (code != sdl.SDLK_J) return false;
        self.ui.scroll = 0;
        self.roster = staff.Panel.init(&self.orbit, w.ops.actors.items);
        self.overlay = true;
        return true;
    }

    fn key(self: *Scene, code: u32) !bool {
        const w = self.world;
        if (code == sdl.SDLK_L or code == sdl.SDLK_HOME or code == sdl.SDLK_M) self.cursor = null;
        if (code == sdl.SDLK_F or code == sdl.SDLK_G or code == sdl.SDLK_J) {
            self.ui.panel = .none;
            // Finances temporarily covers the person being inspected.
            // A shortcut to that same report should uncover it, while
            // switching people restores the previous camera first.
            if (code != sdl.SDLK_F) {
                if (self.finances != null) {
                    self.dismiss();
                    if ((code == sdl.SDLK_G and self.inspector != null) or
                        (code == sdl.SDLK_J and self.roster != null)) return true;
                }
                if ((self.inspector != null and code == sdl.SDLK_J) or
                    (self.roster != null and code == sdl.SDLK_G)) self.dismiss();
            }
        } else if (code == sdl.SDLK_TAB) self.ui.panel = .none;
        if (self.financeKey(code) or self.staffKey(code) or self.guestKey(code)) return true;
        switch (code) {
            sdl.SDLK_ESCAPE => if (self.tools) |*tools| {
                if (tools.selected) |picked| {
                    self.inspectLot(picked.id);
                } else if (tools.door != null) {
                    tools.cancel();
                    self.editor.feedback = .ready;
                } else self.toggleEditor(true);
            } else return false,
            sdl.SDLK_SPACE => if (w.time.paused) w.time.unpause() else w.time.pause(),
            sdl.SDLK_1, sdl.SDLK_2, sdl.SDLK_4 => try w.time.setSpeed(@intCast(code - sdl.SDLK_0)),
            sdl.SDLK_PERIOD => {
                w.time.pause();
                try w.step();
            },
            sdl.SDLK_B, sdl.SDLK_C => self.toggleEditor(code == sdl.SDLK_C),
            sdl.SDLK_TAB, sdl.SDLK_BACKSPACE => {
                const backwards = code == sdl.SDLK_BACKSPACE;
                if (self.tools) |*tools| {
                    tools.cycle(w.catalog.?.data(), backwards);
                    self.editor.feedback = .ready;
                } else if (self.editor.active) self.editor.cycle(backwards) else if (!backwards) self.orbit.nextAnimal(w);
            },
            sdl.SDLK_R => if (self.tools) |*tools| {
                tools.rotate();
                self.editor.feedback = .ready;
            } else if (self.editor.active) self.editor.rotate(),
            sdl.SDLK_I => if (self.tools) |*tools| {
                tools.toggleHatch();
                self.editor.feedback = .ready;
            },
            sdl.SDLK_V, sdl.SDLK_X => if (self.tools) |*tools| {
                const sel = self.editor.selection(&park.world.get().map, self.targets());
                self.editor.feedback = .ready;
                tools.pick(&w.buildings, w.catalog.?.data(), sel.x, sel.z, code == sdl.SDLK_X) catch |err| self.refuse(err);
            },
            sdl.SDLK_O => if (self.tools) |*tools| {
                tools.due = null;
                self.editor.feedback = .applied;
                _ = try self.activate(.gate);
            },
            sdl.SDLK_L => if (self.editor.active) self.editor.landing(&park.world.get().map, &self.orbit),
            sdl.SDLK_RETURN, sdl.SDLK_KP_ENTER => if (self.editor.active) self.applyBrush(),
            sdl.SDLK_HOME, sdl.SDLK_M => {
                if (code == sdl.SDLK_HOME) self.orbit.resetView() else self.orbit.overview();
                if (self.editor.active) self.editor.aim(&park.world.get().map, &self.orbit);
            },
            sdl.SDLK_H => self.overlay = !self.overlay,
            else => {},
        }
        return true;
    }

    fn move(self: *Scene, dx: f32, dz: f32) void {
        if (self.inspector != null or (self.roster != null and self.roster.?.following) or (dx == 0 and dz == 0)) return;
        self.cursor = null;
        self.ui.range.tracking = null;
        self.ui.range.following = false;
        self.orbit.panTerrain(&park.world.get().map, dx, dz);
        if (self.editor.active) self.editor.feedback = .ready;
    }

    fn persist(self: *Scene) void {
        if (self.profile) |dir| self.ui.settings.save(self.io, dir) catch {
            self.ui.message("Could not write preferences.");
        };
    }

    fn targets(self: *Scene) [3]f32 {
        return self.cursor orelse self.orbit.target;
    }

    fn dismiss(self: *Scene) void {
        const ui = &self.ui;
        ui.animal.sale = null;
        ui.dev.sale = null;
        if (ui.menu == null) ui.range = .{};
        if (ui.menu != null) {
            ui.rebinding = null;
            ui.menu = null;
            ui.scroll = 0;
        } else if (self.finances != null) self.finances = null else if (self.roster) |panel| {
            self.orbit = panel.return_to;
            self.roster = null;
        } else if (self.inspector) |panel| {
            self.orbit = panel.return_to;
            self.inspector = null;
        } else if (self.editor.active) {
            self.toggleEditor(self.tools != null);
        } else if (ui.panel != .none) ui.panel = .none else self.orbit.follow = null;
    }

    // A click in the world or on the map should start from the place
    // under the pointer, even when a roster was following someone.
    fn leaveInspection(self: *Scene) void {
        if (self.roster == null and self.inspector == null) return;
        const here = self.orbit;
        self.dismiss();
        self.orbit = here;
        self.orbit.follow = null;
    }

    fn managementOpen(self: *const Scene) bool {
        return self.ui.panel != .none or self.finances != null or self.inspector != null or self.roster != null or self.ui.show_awards;
    }

    fn pinballRecord(self: *Scene, opening: bool) void {
        const g = &self.ui.pinball;
        if (!opening and g.high <= g.saved) return;
        const dir = self.profile orelse {
            g.save_failed = true;
            return;
        };
        @import("ui/office/pinball_scores.zig").sync(g, self.io, dir) catch {
            g.save_failed = true;
        };
    }

    fn hideGame(self: *Scene) void {
        if (self.ui.panel == .solitaire) self.ui.cards.hide();
        if (self.ui.panel == .pinball) {
            self.ui.pinball.hide();
            self.pinballRecord(false);
        }
    }

    fn office(self: *Scene) void {
        self.hideGame();
        self.overviewMode();
        if (!self.ui.at_desk) self.ui.desktop = .{};
        self.ui.show_awards = false;
        self.ui.desktop.start = false;
        self.ui.counsel.typing = false;
        self.ui.used = 0;
        self.ui.at_desk = true;
        self.ui.panel = .office;
        self.ui.scroll = 0;
        self.overlay = true;
    }

    fn leaveDesk(self: *Scene) void {
        self.hideGame();
        self.ui.at_desk = false;
        self.ui.show_awards = false;
        self.ui.counsel.typing = false;
        self.ui.used = 0;
        self.overviewMode();
    }

    /// Take over an animal from its inspector. The pointer is captured as
    /// in walk mode, and the walk key hands the animal back.
    fn playAnimal(self: *Scene, t: played.Target) void {
        self.overviewMode();
        self.world.submit(.{ .animal = .{ .take = t } }) catch |err| {
            self.ui.message(@import("ui/management/development.zig").reason(err));
            return;
        };
        // Matt (2026-12-20): a taken animal starts running, and the first
        // run toggle puts it back to walking.
        self.walk.run = true;
        self.played_leaving = false;
        self.animal_keys = .{};
        self.ui.sense = .{};
    }

    /// The Play button of the animal the player has selected, if any: a
    /// dinosaur the camera follows or a goat or pig being tracked.
    fn selectedAnimal(self: *const Scene) ?hud.Action {
        if (self.ui.placing_owner or played.active(self.world)) return null;
        if (self.ui.range.tracking) |n| return .{ .livestock = .{ .play = n } };
        const i = self.orbit.follow orelse return null;
        const p = if (self.world.population) |*pop| pop else return null;
        const h = p.registry.handle(.dinosaur, i) orelse return null;
        if (h.generation != self.orbit.generation) return null;
        return .{ .animal_action = .{ .play = h } };
    }

    /// The player's egg as drawn: a quick rock that dies away after the
    /// last push, toward the way the player faces.
    fn eggView(self: *const Scene) @import("presentation/animal_world.zig").Egg {
        const t = played.target(self.world) orelse return .{};
        if (t != .egg) return .{};
        const push = std.math.clamp(self.egg_push / 0.35, 0, 1);
        return .{
            .nest = t.egg,
            .rock = 0.2 * push * @sin(self.egg_phase),
            .yaw = @floatCast(played.input(self.world).yaw),
            .hidden = played.first(self.world),
        };
    }

    /// WASD or a click while the player is an egg.
    fn rockEgg(self: *Scene, seconds: f32) void {
        const t = played.target(self.world) orelse return;
        if (t == .egg) self.egg_push = @max(self.egg_push, seconds);
    }

    /// Back to the park view above where the animal was.
    fn leftAnimal(self: *Scene, last: played.Target) void {
        self.played_last = null;
        const o = &self.orbit;
        o.distance = 30;
        o.pitch = 0.72;
        o.vertical_fov = 48;
        o.follow = null;
        if (self.played_leaving) return;
        const dead = switch (last) {
            .dinosaur => |h| blk: {
                const p = &(self.world.population orelse break :blk true);
                break :blk !p.registry.contains(h) or p.herd.kernel.dinoRow(h.index).has(park.spatial.DEAD);
            },
            .stock => |n| blk: {
                const a = @import("game/dinosaurs/animal_control.zig").stockAt(self.world, n) orelse break :blk true;
                break :blk a.has(park.animals.SF.SF_DEAD);
            },
            .egg => return self.ui.message(eggNews(self.world)),
        };
        self.ui.message(if (dead) "Your animal died." else "Your animal was taken away.");
    }

    /// Why the player is no longer an egg: the latest egg event.
    fn eggNews(w: *const sim.Simulation) []const u8 {
        const stream = &w.events;
        var i: usize = 0;
        while (i < @min(stream.len, 32)) : (i += 1) {
            const e = stream.rows[(stream.head + stream.len - 1 - i) % stream.rows.len];
            if (e.kind != .owner or !std.mem.startsWith(u8, e.detail, "egg_")) continue;
            if (std.mem.eql(u8, e.detail, "egg_hatchery")) return "Your egg hatched. The hatchling went to the hatchery.";
            if (std.mem.eql(u8, e.detail, "egg_failed")) return "Your egg failed to hatch.";
            if (std.mem.eql(u8, e.detail, "egg_released")) return "Your egg hatched.";
            return "Your egg was lost.";
        }
        return "Your egg was lost.";
    }

    fn overviewMode(self: *Scene) void {
        self.ui.placing_owner = false;
        self.ui.relocating = null;
        self.ui.range = .{};
        self.ui.measuring = false;
        while (self.finances != null or self.inspector != null or self.roster != null or self.editor.active or self.ui.panel != .none) self.dismiss();
        self.orbit.follow = null;
        self.cursor = null;
    }

    /// The dock's own windows. In 0.3.1 these stayed open beside a build
    /// tool: picking, swapping or putting down a tool kept them, and opening
    /// one kept the tool (item-151). Inspectors and the desk are not here.
    fn dockPanel(panel: hud.Panel) bool {
        return switch (panel) {
            .journal, .notices, .advice, .marketing, .reserve, .paleo, .engineering, .goals, .report, .dinosaurs, .feedback => true,
            else => false,
        };
    }

    const DockWindows = struct {
        panel: hud.Panel = .none,
        finances: ?finance.Panel = null,
        roster: ?staff.Panel = null,

        fn any(self: DockWindows) bool {
            return self.panel != .none or self.finances != null or self.roster != null;
        }
    };

    /// The dock windows open now. A staff roster opened from a worker on
    /// the map is an inspector and is left out.
    fn dockWindows(self: *const Scene) DockWindows {
        var open = DockWindows{ .finances = self.finances };
        if (dockPanel(self.ui.panel)) open.panel = self.ui.panel;
        if (self.roster) |r| if (!r.on_map) {
            open.roster = r;
            open.roster.?.following = false;
        };
        return open;
    }

    /// Put down the tool (building, terrain, ruler, walk placement, move)
    /// and close inspectors, but keep the dock windows and the camera
    /// where it is. With no dock window open this is `overviewMode`.
    fn dropTool(self: *Scene) void {
        const open = self.dockWindows();
        const here = self.orbit;
        self.overviewMode();
        if (!open.any()) return;
        self.orbit = here;
        self.orbit.follow = null;
        if (open.panel != .none) self.ui.panel = open.panel;
        self.finances = open.finances;
        self.roster = open.roster;
    }

    fn holdingTool(self: *const Scene) bool {
        const ui = &self.ui;
        return self.editor.active or ui.measuring or ui.placing_owner or ui.relocating != null;
    }

    /// Close every window before opening another, keeping the tool in
    /// hand. With no tool held this is `overviewMode`.
    fn closeWindows(self: *Scene) void {
        if (!self.holdingTool()) return self.overviewMode();
        const ui = &self.ui;
        const editor = self.editor;
        const tools = self.tools;
        const range = ui.range;
        const measuring = ui.measuring;
        const from = ui.from;
        const to = ui.to;
        const placing = ui.placing_owner;
        const relocating = ui.relocating;
        const here = self.orbit;
        // An inspector that moved the camera puts it back as it closes.
        const moved = self.inspector != null or (self.roster != null and self.roster.?.following);
        self.overviewMode();
        if (!moved) self.orbit = here;
        self.orbit.follow = null;
        self.editor = editor;
        self.tools = tools;
        ui.range = range;
        ui.measuring = measuring;
        ui.from = from;
        ui.to = to;
        ui.placing_owner = placing;
        ui.relocating = relocating;
    }

    fn greet(self: *Scene, event: @import("game/simulation/events.zig").Event) void {
        const w = self.world;
        const who = @import("game/buildings/rooms.zig").attendant(w, event) orelse return;
        const ui = &self.ui;
        ui.message(self.audio.greeting(who) orelse "Welcome!");
        ui.attendant = who.title;
        ui.remaining = 6;
        ui.observation_len = 0;
        if (w.owner.mode == .room and who.slot == 0) {
            var buf: [176]u8 = undefined;
            const fact = @import("game/missions/story.zig").factAt(w, who.lot, who.role, &buf) catch return;
            ui.observation_len = @min(fact.len, ui.observation.len);
            @memcpy(ui.observation[0..ui.observation_len], fact[0..ui.observation_len]);
        }
    }

    fn issueOwner(self: *Scene, act: owner.Action) bool {
        const w = self.world;
        w.submit(.{ .owner = act }) catch |err| {
            self.ui.message(switch (err) {
                error.FindOpenGround, error.InvalidOwnerPosition => "Choose open ground closer to shore.",
                error.MoveCloser => "Move closer to a person, door or vehicle.",
                error.NoCall, error.NoWaitingCall => "The pilot has no calls waiting.",
                error.NoBusService => "No bus route serves this stop.",
                error.NoTourRoute => "Connect the station to a path and a safari track.",
                error.WaitForTour => "The jeep is away. Try again when it returns.",
                error.PilotBusy => "Wait for the pilot to finish the call.",
                error.LandFirst => "Land on a clear patch or helipad and come to a stop.",
                error.WaitForStop => "Wait for the bus or jeep to stop before boarding.",
                error.StopFirst => "Come to a stop before getting out.",
                error.NoVehicle => "Stand beside a vehicle to take the controls.",
                error.VehicleUnavailable => "Wait for a vehicle to return to its post.",
                error.NoWorkHere => "Move closer to the job or stop first.",
                error.ExitFirst => "Step outside or leave the vehicle first.",
                error.WakeFirst => "Wake up before leaving the hotel.",
                error.RespawnFirst => "Recover before returning to the map.",
                else => @errorName(err),
            });
            return false;
        };
        self.ui.remaining = 0;
        switch (act) {
            .use, .drive => {
                if (@import("game/missions/story.zig").current(w)) |line| self.audio.say(line.voice, line.clip, null);
                const stream = &w.events;
                if (stream.len != 0) {
                    const e = stream.rows[(stream.head + stream.len - 1) % stream.rows.len];
                    if (e.kind == .owner) {
                        const eq = std.mem.eql;
                        if (eq(u8, e.detail, "locker")) {
                            self.ui.survival.locker = true;
                            self.ui.panel = .inventory;
                        } else if (eq(u8, e.detail, "advice")) {
                            self.ui.panel = .advice;
                            self.speakCard(.dave);
                        } else if (eq(u8, e.detail, "journal")) {
                            self.ui.panel = .journal;
                            w.submit(.{ .story = .read }) catch {};
                        } else if (eq(u8, e.detail, "computer")) {
                            self.office();
                        } else if (eq(u8, e.detail, "awards")) {
                            self.levelList(.achievements);
                        } else if (eq(u8, e.detail, "rest")) {
                            self.ui.message("A comfortable seat. That's better.");
                        } else if (eq(u8, e.detail, "closed")) {
                            self.ui.message("Closed for repairs.");
                        } else if (eq(u8, e.detail, "shelter")) {
                            self.ui.message("Dry in here, at least.");
                        } else if (eq(u8, e.detail, "bladder")) {
                            self.ui.message("Feeling comfortable again.");
                        } else if (eq(u8, e.detail, "sleep")) {
                            self.ui.message("Up to the room, and straight to sleep.");
                        } else if (eq(u8, e.detail, "welcome") or eq(u8, e.detail, "meal") or eq(u8, e.detail, "drink") or eq(u8, e.detail, "food")) {
                            self.greet(e);
                        }
                    }
                }
            },
            .place, .take, .board => {
                self.overviewMode();
                self.walk = .{ .from = self.orbit };
                w.owner.first = self.ui.settings.first;
                self.ui.walk_tips = 7;
                w.time.setSpeed(1) catch unreachable;
                self.ui.used = 0;
            },
            .view => {
                self.ui.settings.first = w.owner.first;
                self.persist();
            },
            .map => {
                self.leaveDesk();
                self.walk.orient(w, &self.orbit);
            },
            else => {},
        }
        return true;
    }

    fn placeOwner(self: *Scene, where: [3]f32, near: bool) void {
        const pick = owner.startSpot(where[0], where[2], near) orelse {
            self.ui.message("Choose open ground close to a path or the shore.");
            return;
        };
        _ = self.issueOwner(.{ .place = .{ .x = pick[0], .z = pick[2], .yaw = walking.facing(self.orbit) } });
    }

    fn campCommand(self: *Scene, cmd: ?@import("game/survival/survival.zig").Action) void {
        const action = cmd orelse return;
        self.world.submit(.{ .survival = action }) catch |err| {
            // A repeated trigger or reload press during the visible cycle
            // must not cover the player's view or displace an alert.
            if (err == error.GearBusy and (action == .fire or action == .dart or action == .reload)) return;
            self.ui.message(camp_ui.problem(err));
            return;
        };
        camp_ui.applied(&self.ui, self.world, action);
    }

    fn ownerKey(self: *Scene, code: u32) !bool {
        const ui = &self.ui;
        if (ui.at_desk and walking.moveKey(code)) {
            self.leaveDesk();
            return true;
        }
        if (code == sdl.SDLK_M) return self.activate(.minimap);
        if (!self.world.isReserve()) {
            if (code >= sdl.SDLK_1 and code <= sdl.SDLK_3)
                return self.key(if (code == sdl.SDLK_3) sdl.SDLK_4 else code);
            if (self.finances != null or self.inspector != null or self.roster != null) {
                if (code == sdl.SDLK_ESCAPE) return self.activate(.close);
                if (code == sdl.SDLK_SPACE or code == sdl.SDLK_PERIOD) return true;
                return self.activate(.{ .key = code });
            }
            if (code == sdl.SDLK_N) return self.activate(.advice);
            if (code == sdl.SDLK_TAB) return self.activate(.walk);
        }
        if (code == sdl.SDLK_F and self.ui.panel == .none and self.world.owner.mode == .room and !self.world.survival.life.asleep and self.world.story.talk == null) {
            _ = self.issueOwner(.use);
            return true;
        }
        if (!played.active(self.world) and camp_ui.handles(&self.ui, self.world, code)) {
            self.campCommand(camp_ui.key(&self.ui, self.world, code) catch |err| {
                self.ui.message(camp_ui.problem(err));
                return true;
            });
            return true;
        }
        if (self.ui.panel != .none) {
            if (code == sdl.SDLK_ESCAPE) return self.activate(.close);
            // The pack sits beside the world. 0.3.1 still crouched, lay
            // down, ran, jumped, switched the view, hid the interface and
            // showed the stats or the park view with it open. At the office
            // desk it still hid the interface, showed the stats and switched
            // the view.
            const passes: []const u32 = switch (self.ui.panel) {
                .inventory => &.{ sdl.SDLK_F1, sdl.SDLK_F3, sdl.SDLK_TAB, sdl.SDLK_V, sdl.SDLK_C, sdl.SDLK_Z, sdl.SDLK_SPACE, sdl.SDLK_LCTRL, sdl.SDLK_RCTRL, sdl.SDLK_CAPSLOCK },
                .office => &.{ sdl.SDLK_F1, sdl.SDLK_F3, sdl.SDLK_V },
                else => &.{},
            };
            if (std.mem.indexOfScalar(u32, passes, code) == null) return true;
        }
        const p = &self.world.owner;
        switch (code) {
            sdl.SDLK_ESCAPE => return self.activate(.menu),
            sdl.SDLK_F1 => self.overlay = !self.overlay,
            sdl.SDLK_F3 => return self.activate(.stats),
            sdl.SDLK_TAB => return self.activate(.walk),
            sdl.SDLK_V => return self.activate(.walk_view),
            // On a deck 0.3.1 answered F only with a guest in front and
            // ignored E: he leaves by the stairs.
            sdl.SDLK_F => if (p.mode != .deck or @import("game/player/interaction.zig").target(self.world) != null) {
                _ = self.issueOwner(.use);
            },
            sdl.SDLK_E => if (p.mode != .deck) {
                _ = self.issueOwner(.drive);
            },
            sdl.SDLK_G => if (p.mode == .fly) return self.activate(.{ .story = .gun }),
            sdl.SDLK_H => if (p.mode == .fly) {
                _ = self.issueOwner(.pilot);
            },
            sdl.SDLK_LCTRL, sdl.SDLK_RCTRL, sdl.SDLK_CAPSLOCK => self.walk.press(p, .run),
            sdl.SDLK_C => self.walk.press(p, .crouch),
            sdl.SDLK_Z => self.walk.press(p, .prone),
            sdl.SDLK_SPACE => self.walk.press(p, .jump),
            sdl.SDLK_1 => try self.world.time.setSpeed(1),
            // Indoors nothing is in hand, so 0.3.1's 2 and 3 set the speed.
            sdl.SDLK_2 => if (p.mode == .room) try self.world.time.setSpeed(2),
            sdl.SDLK_3 => if (p.mode == .room) try self.world.time.setSpeed(4),
            else => {},
        }
        return true;
    }

    fn freePointer(self: *Scene) bool {
        return self.ui.at_title or !self.active or self.ui.modal(self.world) or (!self.world.owner.active() and !played.active(self.world)) or self.world.story.talk != null or self.world.owner.dead or self.managementOpen() or self.world.survival.life.asleep or self.ui.menu != null or self.held(.free_mouse);
    }

    fn pressedWalk(self: *Scene, button: u8, mod: u32) bool {
        if (!self.ui.placing_owner or self.ui.menu != null or self.ui.pressed != null or (button != sdl.SDL_BUTTON_LEFT and button != sdl.SDL_BUTTON_RIGHT)) return false;
        if (button == sdl.SDL_BUTTON_LEFT and mod & (sdl.SDL_KMOD_CTRL | sdl.SDL_KMOD_ALT) != 0) return false;
        self.down = 0;
        self.map_drag = null;
        if (self.terrainPoint()) |where| self.placeOwner(where, false) else self.ui.message("Point to land inside the island.");
        return true;
    }

    fn speakCard(self: *Scene, role: @import("game/advisers/advisers.zig").Role) void {
        if (!self.audio.enabled() or !self.ui.settings.audio.manager_voice) return;
        const list = @import("game/advisers/advisers.zig").list(self.world, role);
        if (list.items().len == 0) return;
        const card = list.items()[0];
        self.audio.card(self.world, &card);
    }

    pub fn activate(self: *Scene, a: hud.Action) anyerror!bool {
        const ui = &self.ui;
        const w = self.world;
        const settings = &ui.settings;
        if (a != .menu_action) _ = ui.menu_nav.cancel();
        // The title tabs share one dialog. Release the previous tab's
        // browser rows or editing state before switching to another one.
        if (ui.at_title and (a == .page or (a == .file and a.file == .open) or
            (a == .title and a.title == .credits) or (a == .challenge and a.challenge == .browse)))
        {
            if (ui.browser.mode != .closed) files.close(self);
            ui.menu = null;
            ui.rebinding = null;
            ui.scroll = 0;
            self.lobby.page = .home;
        }
        if (!ui.at_title and self.active and w.isReserve()) switch (a) {
            .report, .advice, .marketing, .paleo, .engineering, .goals, .feedback, .hatch, .build, .advice_action, .category => return true,
            .select => |choice| {
                switch (choice.kind) {
                    .land => if (choice.group(null, null) != .terrain and choice.group(null, null) != .bulldoze) return true,
                    .building, .egg => return true,
                }
            },
            else => {},
        };
        // Explicit map actions leave through the door.
        // A report's own toggle (e.g. J on the roster) closes just that
        // window, the same as its X button. The chair stays occupied.
        defer if (ui.at_desk and !self.managementOpen()) {
            self.office();
        };
        if (ui.at_desk and a != .block) {
            // A second click before the next frame cannot reach a
            // shortcut through the new window or the closed Start menu.
            ui.used = 0;
            ui.pressed = null;
            if (ui.desktop.start and a != .desktop and a != .close and a != .walk and a != .cards)
                self.office();
        }
        if (!ui.at_title and self.active and w.owner.active()) switch (a) {
            .take_vehicle, .animal, .animals, .select, .advice_action, .build, .hatch, .terrain, .home => if (!self.issueOwner(.map)) return true,
            else => {},
        };
        switch (a) {
            .close, .to_title => self.audio.ui(.close),
            .report, .advice, .marketing, .paleo, .engineering, .goals, .journal, .notices, .feedback, .dinosaurs, .menu, .page, .pinball => self.audio.ui(.open),
            .pin => {},
            .select, .category => self.audio.ui(.select),
            .block, .scroll, .volume => {},
            else => self.audio.ui(.click),
        }
        if (a != .map_control and a != .block) ui.map.layers.menu = false;
        if (a != .animal_action and a != .scroll and a != .block) {
            ui.animal.typing = false;
            ui.animal.sale = null;
        }
        if (a != .counsel and a != .scroll and a != .block) ui.counsel.typing = false;
        switch (a) {
            .walk => {
                if (w.catalog == null) return true;
                if (w.owner.active()) {
                    _ = self.issueOwner(.map);
                } else if (ui.placing_owner) {
                    self.placeOwner(self.orbit.target, true);
                } else {
                    self.dropTool();
                    self.overlay = true;
                    ui.placing_owner = true;
                    ui.remaining = 0;
                }
            },
            .walk_view => _ = self.issueOwner(.view),
            .office => if (ui.at_desk) self.office(),
            .pinball => if (ui.at_desk) {
                self.office();
                self.pinballRecord(true);
                ui.panel = .pinball;
                ui.pinball.minimized = false;
            },
            .pin => |request| if (ui.at_desk and ui.panel == .pinball) {
                if (request == .minimize) self.office() else ui.pinball.act(request);
            },
            .solitaire => if (ui.at_desk) {
                self.office();
                ui.panel = .solitaire;
                if (ui.cards.seed == null) ui.cards.start(sdl.SDL_GetTicksNS());
                ui.cards.minimized = false;
            },
            .cards => |request| if (ui.at_desk and ui.panel == .solitaire) {
                if (request == .minimize) self.office() else ui.cards.act(request, sdl.SDL_GetTicksNS());
            },
            .desktop => |action| if (ui.at_desk) switch (action) {
                .start => ui.desktop.start = !ui.desktop.start,
                .overview => {
                    ui.desktop.start = false;
                    ui.desktop.minimized = !ui.desktop.minimized;
                },
                .stand => self.leaveDesk(),
            },
            .survival => |r| self.campCommand(camp_ui.click(ui, w, r) catch |err| {
                ui.message(camp_ui.problem(err));
                return true;
            }),
            .story => |r| {
                w.submit(.{ .story = r }) catch |err| {
                    ui.message(switch (err) {
                        error.OutOfReach => "Move closer before speaking.",
                        error.FlyHelicopter => "Take the controls of a helicopter first.",
                        error.NoDryGround => "Moby needs dry ground to enter the island.",
                        error.GiantAlreadyHere => "Moby is already here.",
                        else => @errorName(err),
                    });
                    return true;
                };
                if (r == .gun) ui.message(if (!w.story.gun.armed) "Gun safe." else if (w.story.moby.active()) "Gun live. Keep the reticle on Moby." else "Gun live. Keep clear of guests and staff.");
                if (r == .summon) {
                    ui.remaining = 0;
                    self.dismiss();
                    if (!w.owner.active()) {
                        self.overviewMode();
                        const m = &w.story.moby;
                        self.orbit.target = .{ @floatCast(m.x), @floatCast(park.world.get().map.groundY(m.x, m.z) + 3), @floatCast(m.z) };
                        self.orbit.distance = 45;
                    }
                }
                ui.scroll = 0;
                if (r == .leave) self.audio.hush() else if (@import("game/missions/story.zig").current(w)) |line| self.audio.say(line.voice, line.clip, null);
            },
            .story_ui => |r| {
                if (try @import("presentation/story.zig").click(ui, w, r)) |at| {
                    if (w.owner.active() and !self.issueOwner(.map)) return true;
                    self.overviewMode();
                    self.orbit.target = .{ @floatCast(at[0]), @floatCast(park.world.get().map.groundY(at[0], at[1]) + 1.4), @floatCast(at[1]) };
                    self.orbit.distance = 38;
                }
            },
            .census => {
                if (!w.isReserve()) return true;
                const open = ui.panel != .reserve;
                self.closeWindows();
                if (open) ui.panel = .reserve;
                ui.scroll = 0;
            },
            .livestock => |action| switch (action) {
                .play => |n| self.playAnimal(.{ .stock = n }),
                else => @import("presentation/livestock.zig").click(ui, w, action, &self.orbit),
            },
            .reserve => |action| {
                const selected: @import("presentation/reserve.zig").Action = if (action == .stock and self.modifiers() & sdl.SDL_KMOD_SHIFT != 0) .full else action;
                const result = @import("presentation/reserve.zig").click(&ui.reserve, w, selected) catch |err| {
                    ui.message(if (err == error.DayCount) fast_forward.range_text else @errorName(err));
                    return true;
                };
                switch (result) {
                    .none => {},
                    .fast_forward => |days| fast_forward.start(self, days) catch |err| ui.message(if (fast_forward.blocked(w)) |why| why else @errorName(err)),
                    .stop => try fast_forward.finish(self),
                    .command => |cmd| w.submit(.{ .wildlife = cmd }) catch |err| ui.message(if (err == error.AnimalLimit) "The island is full." else @errorName(err)),
                    .follow => |index| return self.activate(.{ .animal = index }),
                    .stock => |number| {
                        self.overviewMode();
                        ui.range.tracking = number;
                        ui.range.following = true;
                        self.orbit.pitch = 0.38;
                        self.orbit.distance = 9;
                    },
                    .place => |animal| {
                        self.overviewMode();
                        ui.range.selected = animal;
                        ui.range.shelf = if (animal == .dinosaur and w.catalog.?.data().species[animal.dinosaur].diet == .carnivore) .carnivores else .herbivores;
                    },
                }
            },
            .wild_tool => |tool| {
                const clear = ui.range.shelf == tool;
                self.overviewMode();
                if (!clear) {
                    if (tool == .terrain) return self.activate(.{ .select = palette.findTool(.raise) });
                    if (tool == .clear) return self.activate(.{ .select = palette.extraChoice(.bulldoze) });
                    ui.range.selectShelf(w, tool);
                }
            },
            .counsel => |action| self.counselAction(action) catch |err| ui.message(counsel.reason(err)),
            .file => |action| {
                if (ui.at_title and action == .open) self.clearTitleModals();
                files.act(self, action) catch |err| files.report(self, err);
                if (ui.at_title and action == .back) try self.backToMenu();
            },
            .welcome => |choice| {
                try @import("ui/management/welcome.zig").accept(ui, w, choice);
                self.just_loaded = true;
            },
            .challenge => |action| return self.challengeAction(action),
            .title => |action| try self.titleAction(action),
            .island => |action| {
                const picker = &self.lobby.picker;
                switch (action) {
                    .back => try self.backToMenu(),
                    .start => {
                        if (picker.overflow) {
                            ui.message("Choose a seed in range.");
                            return true;
                        }
                        picker.act(.dismiss, 0);
                        self.lobby.pending = .{ .fresh = .{ .seed = picker.seed, .size = picker.size, .mode = picker.mode } };
                        ui.settings.island_size = picker.size;
                        self.persist();
                    },
                    else => picker.act(action, if (action == .random) 1 + self.randomSeed() % 999999 else 0),
                }
            },
            .credit => |action| switch (action) {
                .back => try self.backToMenu(),
                .copy => {
                    const text = try self.mesh.allocator.dupeSentinel(u8, self.lobby.notices.currentText(), 0);
                    defer self.mesh.allocator.free(text);
                    ui.message(if (sdl.SDL_SetClipboardText(text)) "Copied to clipboard." else "Clipboard unavailable.");
                },
                else => self.lobby.notices.act(action),
            },
            .to_title => {
                self.returning = true;
                return false;
            },
            .menu_action => |action| ui.menu_nav.act(action),
            .menu => {
                ui.menu_nav = .{};
                ui.menu = .game;
                ui.scroll = 0;
                self.overlay = true;
            },
            .sandbox_copy => {
                files.sandboxCopy(self) catch |err| {
                    files.report(self, err);
                    return true;
                };
                ui.message("Sandbox copy saved. Your original park is still in Load.");
                ui.menu = .sandbox;
                ui.used = 0;
            },
            .grant => |amount| {
                w.submit(.{ .grant = amount }) catch |err| {
                    ui.message(@errorName(err));
                    return true;
                };
                ui.message("Grant received. Check the ledger in Finances.");
            },
            .page => |page| {
                if (ui.at_title) self.clearTitleModals();
                ui.show_awards = false;
                ui.menu = page;
                ui.scroll = 0;
                ui.rebinding = null;
            },
            .quit => return false,
            .quicksave => files.save(self, .quick, null, "") catch |err| files.report(self, err),
            .close => {
                if (ui.at_title) {
                    try self.backToMenu();
                    return true;
                }
                if (ui.menu != null) ui.show_awards = false;
                if (!ui.at_desk or ui.menu != null) {
                    self.dismiss();
                } else if (ui.panel == .office and !ui.show_awards) {
                    self.leaveDesk();
                } else {
                    const closed_game = ui.panel;
                    self.office();
                    if (closed_game == .solitaire) ui.cards.minimized = false;
                    if (closed_game == .pinball) {
                        ui.pinball.restart();
                        ui.pinball.minimized = false;
                    }
                }
            },
            .control_group => |group| {
                ui.control_group = group;
                ui.scroll = 0;
                ui.rebinding = null;
            },
            .rebind => |id| ui.rebinding = if (ui.rebinding == id) null else id,
            .reset_key => |id| {
                settings.shortcuts.reset(id);
                ui.rebinding = null;
                self.persist();
            },
            .reset => {
                settings.shortcuts = .{};
                ui.rebinding = null;
                self.persist();
            },
            .scale => |v| {
                settings.scale = v;
                self.persist();
            },
            .volume => |level| {
                if (level.value > 100) return true;
                switch (level.which) {
                    inline else => |bus| {
                        @field(settings.audio, "vol_" ++ @tagName(bus)) = level.value;
                        self.audio.frame(settings.audio, if (self.active) self.world else null, self.orbit);
                        self.audio.preview(if (bus == .master) .ui else @field(@import("presentation/audio/sound.zig").Bus, @tagName(bus)));
                    },
                }
                self.persist();
            },
            .sound => |toggle_key| {
                switch (toggle_key) {
                    inline else => |tag| {
                        const toggle = &@field(settings.audio, @tagName(tag));
                        toggle.* = !toggle.*;
                    },
                }
                self.persist();
            },
            .dist_unit => |u| {
                settings.dist_unit = u;
                self.persist();
            },
            .height_unit => |u| {
                settings.height_unit = u;
                self.persist();
            },
            .minimap => {
                settings.minimap = !settings.minimap;
                self.persist();
            },
            .quality => |quality| {
                settings.preset(quality);
                self.persist();
            },
            .model_detail => |value| {
                settings.quality = value;
                settings.rematch();
                self.persist();
            },
            inline .glow, .effects => |_, tag| {
                @field(settings, @tagName(tag)) = !@field(settings, @tagName(tag));
                settings.rematch();
                self.persist();
            },
            inline .view_range, .clutter, .shadow, .surface, .water, .night, .render_scale, .msaa => |value, tag| {
                @field(settings, @tagName(tag)) = value;
                if (tag != .night) settings.rematch();
                self.persist();
            },
            .stats => {
                settings.stats = !settings.stats;
                self.persist();
            },
            .labels => {
                settings.labels = !settings.labels;
                self.persist();
            },
            .autosave => {
                settings.autosave = !settings.autosave;
                self.persist();
            },
            .scroll => |by| {
                ui.rebinding = null;
                ui.scrollBy(by);
            },
            .topic => |topic| ui.topic = topic,
            .key => |k| return self.key(k),
            .speed => |v| if (v == 0) {
                return self.key(sdl.SDLK_SPACE);
            } else try w.time.setSpeed(v),
            .next => return self.key(sdl.SDLK_TAB),
            .previous => return self.key(sdl.SDLK_BACKSPACE),
            .member => return self.key(sdl.SDLK_N),
            .landing => return self.key(sdl.SDLK_L),
            .rotate => return self.key(sdl.SDLK_R),
            .apply => return self.key(sdl.SDLK_RETURN),
            .home => return self.key(sdl.SDLK_HOME),
            .north => self.orbit.yaw = std.math.pi,
            .map_size => ui.large_map = !ui.large_map,
            .ruler => {
                const enabled = !ui.measuring;
                self.dropTool();
                ui.measuring = enabled;
                ui.from = null;
                ui.to = null;
            },
            .jump, .block => {},
            .gate => {
                w.submit(.{ .open = !w.buildings.open }) catch |err| {
                    ui.message(switch (err) {
                        error.EntranceRequired => "Finish an entrance before opening.",
                        error.HeadquartersRequired => "Finish your headquarters first.",
                        error.ExhibitDinosaurRequired => "Put a dinosaur on exhibit before opening.",
                        error.ClosedForInvestigation => "Wait for the investigation to finish before reopening.",
                        else => "The park gates could not change. Check the Park report.",
                    });
                    return true;
                };
                ui.message(if (w.buildings.open) "Park now open" else "Park now closed");
            },
            .inspect => self.dropTool(),
            .account => |action| if (self.finances) |*panel| {
                ui.scroll = 0;
                panel.act(action);
            },
            .brush_size => |by| self.editor.adjust(by),
            .brush_shape => {
                self.editor.settings.rectangular = !self.editor.settings.rectangular;
                self.editor.feedback = .ready;
                self.anchor = null;
            },
            .venue_style => |style| {
                ui.food_theme = style;
                if (self.tools) |*tools| tools.food_theme = style;
                self.editor.feedback = .ready;
            },
            .variant => |by| self.editor.variant(by),
            .dev => |action| {
                @import("ui/management/development.zig").activate(self, action) catch |err| ui.message(@import("ui/management/development.zig").reason(err));
                if (action == .tab and action.tab == .advice) self.speakCard(.paula);
            },
            .report, .advice, .marketing, .paleo, .engineering, .goals, .journal, .notices, .feedback, .dinosaurs => {
                const panel: hud.Panel = switch (a) {
                    .advice => .advice,
                    .marketing => .marketing,
                    .paleo => .paleo,
                    .engineering => .engineering,
                    .goals => .goals,
                    .report => .report,
                    .feedback => .feedback,
                    .dinosaurs => .dinosaurs,
                    .notices => .notices,
                    .journal => .journal,
                    else => unreachable,
                };
                const toggle = ui.panel != panel;
                self.closeWindows();
                ui.scroll = 0;
                ui.dev.sale = null;
                ui.dev.facts = false;
                if (toggle) ui.panel = panel;
                if (toggle and a == .advice) self.speakCard(.dave);
                if (toggle and a == .advice and w.advisers.unseen(.dave) > 0) try w.submit(.{ .adviser = .{ .seen = .dave } });
                const has_journal = w.progress.mode == .park or w.isReserve();
                if (a == .journal and toggle and has_journal and w.story.unread != 0) try w.submit(.{ .story = .read });
                if (toggle and (a == .notices or (a == .journal and !has_journal)) and w.events.log.unread != 0) {
                    w.submit(.read_notices) catch |err| ui.message(@errorName(err));
                    ui.unread = w.events.log.unread;
                }
            },
            .animals => {
                // Windows and the tool in hand stay (item-151). Only an
                // inspector that holds the camera lets go of it.
                if (self.inspector != null or (self.roster != null and self.roster.?.on_map)) self.leaveInspection();
                if (!dockPanel(ui.panel)) ui.panel = .none;
                self.orbit.nextAnimal(w);
                if (self.orbit.follow == null) ui.message("No visible animals to follow.");
            },
            .terrain, .build, .hatch, .advice_action => {
                self.selectEditor(a != .terrain);
                if (self.tools) |*tools| {
                    if (a == .hatch and tools.mode != .hatch) tools.toggleHatch();
                    if (a == .advice_action and a.advice_action < tools.count) tools.index = a.advice_action;
                }
            },
            .category => |group| {
                ui.scroll = 0;
                const data = if (w.catalog) |*cat| cat.data() else null;
                const current = palette.current(self.hudInfo().editing, if (self.tools) |*t| t else null);
                if (group == .inspect or (current != null and current.?.group(data, if (self.tools) |*t| t else null) == group)) {
                    self.dropTool();
                } else {
                    var list = palette.List{};
                    const choices = if (data) |d| Tools.init(d) else null;
                    list.collect(data, if (choices) |*t| t else null, group);
                    const candidates = if (choices) |*t| t else null;
                    if (group == .operations and w.buildings.rows.items.len == 0) {
                        for (list.items[0..list.len]) |choice| if (data.?.buildings[candidates.?.choices[choice.index]].kind == .hq)
                            return self.activate(.{ .select = choice });
                    }
                    for (list.items[0..list.len]) |choice| {
                        if (choice.locked(w, candidates)) continue;
                        if (choice.kind == .building and choice.isGate(candidates.?, data.?) and (w.buildings.count(data.?, .entrance, std.math.maxInt(u64)) != 0 or w.buildings.rows.items.len == 0)) continue;
                        return self.activate(.{ .select = choice });
                    }
                    if (list.len != 0) ui.message("Develop this category in Engineering first.");
                }
            },
            .select => |choice| {
                const idx = choice.index;
                const construct = choice.kind != .land;
                if (construct and w.catalog == null) return true;
                if (!self.editor.active or construct != (self.tools != null)) self.selectEditor(construct);
                if (self.tools) |*tools| {
                    const hatch = choice.kind == .egg;
                    if (idx >= if (hatch) w.catalog.?.data().species.len else tools.count) return true;
                    tools.cancel();
                    if (hatch) {
                        tools.mode = .hatch;
                        tools.species = idx;
                    } else {
                        const data = w.catalog.?.data();
                        tools.index = idx;
                        if (choice.isGate(tools, data)) {
                            var slot: usize = 0;
                            for (w.buildings.rows.items) |row| {
                                if (row.definition(data).kind != .entrance) continue;
                                if (slot == @as(usize, @intFromBool(choice.second))) {
                                    try tools.pick(&w.buildings, data, row.site.x, row.site.z, false);
                                    break;
                                }
                                slot += 1;
                            } else if (choice.second and slot == 0) {
                                ui.message("Build the main entrance first.");
                                return true;
                            }
                            tools.second = choice.second;
                        }
                    }
                } else if (idx < @import("presentation/edit.zig").brushes.len) self.editor.index = idx;
                if (w.isReserve()) {
                    ui.range.selected = null;
                    ui.range.shelf = if (construct) .carnivores else if (choice.group(null, null) == .bulldoze) .clear else .terrain;
                }
                self.editor.feedback = .ready;
            },
            .map_control => |request| {
                if (ui.at_desk and request == .choose and !self.issueOwner(.map)) return true;
                @import("ui/hud/overlay.zig").click(ui, w, request);
            },
            .fence_control => |request| if (try @import("ui/management/inspection.zig").fenceClick(ui, w, request)) |next| return self.activate(next),
            .notice_action => |request| if (@import("ui/management/advice.zig").click(ui, w, request)) |next| return self.activate(next),
            .take_vehicle => |h| {
                _ = self.issueOwner(.{ .take = h });
            },
            .staff => |request| if (self.roster) |*panel| panel.click(ui, w, request) catch |err| ui.message(@errorName(err)),
            .park_control => |request| {
                const next = @import("ui/management/report.zig").click(ui, w, request) catch |err| {
                    ui.message(@import("ui/management/development.zig").reason(err));
                    return true;
                };
                if (next) |item| return self.activate(item);
            },
            .editor => |request| return self.editDesign(request),
            .guests => |item| if (self.inspector) |*panel| @import("ui/management/guests.zig").click(ui, w, panel, item),
            .animal_action => |request| {
                const effect = @import("presentation/animal.zig").click(ui, w, request) catch |err| {
                    ui.message(@import("ui/management/development.zig").reason(err));
                    return true;
                };
                switch (effect) {
                    .none => {},
                    .follow => |i| return self.activate(.{ .animal = i }),
                    .play => |t| self.playAnimal(t),
                    .command => |action| w.submit(action) catch |err| ui.message(@import("ui/management/development.zig").reason(err)),
                    .place => |which| {
                        self.overviewMode();
                        ui.relocating = which;
                    },
                    .locate => |id| {
                        self.overviewMode();
                        const m = &park.world.get().map;
                        const cell: i64 = id;
                        const pt = m.cellCenter(@mod(cell, m.n), @divTrunc(cell, m.n));
                        self.orbit.target = .{ @floatCast(pt.x), @floatCast(pt.y), @floatCast(pt.z) };
                        self.orbit.distance = 18;
                    },
                }
            },
            .animal => |i| {
                const reg = &w.population.?.registry;
                const handle = reg.handle(.dinosaur, i) orelse return true;
                self.overviewMode();
                self.orbit.follow = i;
                self.orbit.generation = handle.generation;
                self.orbit.tracking = true;
                self.orbit.frame_subject = true;
                self.orbit.distance = @min(self.orbit.distance, 60);
                self.orbit.track(w);
            },
            .move, .remove => {
                if (ui.panel == .inspection) {
                    const b = w.buildings.get(ui.inspected orelse return true) orelse return true;
                    self.overviewMode();
                    self.toggleEditor(true);
                    const data = w.catalog.?.data();
                    const size = b.size(data);
                    const m = &park.world.get().map;
                    const cell: f32 = @floatCast(m.cellSize());
                    self.orbit.target[0] = (@as(f32, @floatFromInt(b.site.x + size[0] / 2)) + 0.5) * cell;
                    self.orbit.target[2] = (@as(f32, @floatFromInt(b.site.z + size[1] / 2)) + 0.5) * cell;
                    self.editor.aim(m, &self.orbit);
                }
                return self.key(if (a == .move) sdl.SDLK_V else sdl.SDLK_X);
            },
        }
        return true;
    }

    fn editDesign(self: *Scene, action: @import("ui/management/mission_editor.zig").Action) !bool {
        const w = self.world;
        const effect = @import("ui/management/mission_editor.zig").click(&self.ui, w, self.orbit, action) catch |err| {
            self.ui.message(@errorName(err));
            return true;
        };
        switch (effect) {
            .done => {
                if (self.orbit.follow) |i| {
                    const h = w.population.?.registry.handle(.dinosaur, i);
                    if (h == null or h.?.generation != self.orbit.generation) self.orbit.follow = null;
                }
            },
            .exit => {
                self.return_page = .developer;
                return self.activate(.to_title);
            },
            .save, .save_play => {
                const dir = self.profile orelse {
                    self.ui.message("A profile is required to save an island.");
                    return true;
                };
                @import("ui/management/designs.zig").store(dir, self.io, w) catch |err| {
                    files.report(self, err);
                    return true;
                };
                if (effect == .save_play) {
                    w.submit(.{ .scenario = .playtest }) catch |err| {
                        self.ui.message(@errorName(err));
                        return true;
                    };
                    self.overviewMode();
                    self.ui.menu = null;
                    self.syncChallenge();
                }
                self.ui.message("Island saved in Developer Tools.");
            },
        }
        return true;
    }

    fn naming(self: *const Scene) bool {
        const ui = &self.ui;
        return !ui.at_title and ui.menu == null and self.orbit.follow != null and ui.panel == .none and ui.animal.typing;
    }

    fn asking(self: *const Scene) bool {
        const ui = &self.ui;
        return !ui.at_title and ui.menu == null and ui.panel == .advice and ui.counsel.typing;
    }

    /// The days to fast forward are being typed (presentation/reserve.zig).
    fn counting(self: *const Scene) bool {
        const ui = &self.ui;
        return !ui.at_title and ui.menu == null and ui.browser.mode == .closed and ui.panel == .reserve and
            ui.reserve.tab == .fast_forward and ui.reserve.days.typing and fast_forward.blocked(self.world) == null;
    }

    fn counselAction(self: *Scene, act: counsel.Action) anyerror!void {
        const ui = &self.ui;
        const field = &ui.counsel;
        const w = self.world;
        switch (try counsel.click(field, w, act)) {
            .none => if (act == .accept) ui.message("Recommendation applied."),
            .focus => field.typing = true,
            .ask => {
                try counsel.ask(field, w, field.buffer[0..field.used], self.orbit.target[0], self.orbit.target[2], &ui.settings.shortcuts);
                ui.scroll = 0;
            },
            .go => |pos| {
                if (w.owner.active() and !self.issueOwner(.map)) return;
                self.overviewMode();
                self.orbit.target = .{ @floatCast(pos[0]), @floatCast(@import("park").world.get().map.groundY(pos[0], pos[1]) + 1.4), @floatCast(pos[1]) };
                self.orbit.distance = 34;
            },
            .panel => |panel| {
                const dest: hud.Action = switch (panel) {
                    .manager => .advice,
                    .report => .report,
                    .marketing => .marketing,
                    .paleo => .paleo,
                    .finance => .{ .key = 'f' },
                    .feedback => .feedback,
                    .dinosaurs => .dinosaurs,
                    .research => .engineering,
                    .goals => .goals,
                    .staff => .{ .key = 'j' },
                };
                self.overviewMode();
                _ = try self.activate(dest);
            },
            .paths => _ = try self.activate(.{ .category = .paths }),
            .build => |index| _ = try self.activate(.{ .dev = .{ .show = @intCast(index) } }),
            .release => |index| _ = try self.activate(.{ .dev = .{ .place = @intCast(index) } }),
        }
    }

    fn bound(self: *const Scene, physical: u32) u32 {
        const w = self.world;
        const context: bindings.Context = if (played.active(w)) .animal else switch (w.owner.mode) {
            .map => .park_view,
            .drive => .driving,
            .fly => .flying,
            else => if (w.isReserve()) .reserve else .walking,
        };
        const code = self.ui.settings.shortcuts.codeFor(context, physical, self.ui.panel == .inventory);
        // The hints key is only read as held (`events`).
        if (context != .park_view and code == bindings.catalog.get(.hints).defaults[0]) return 0;
        if (code != 0 or (context != .driving and context != .flying)) return code;
        // 0.3.1 read the game's own keys in every view, after the vehicle's
        // controls: speed, the minimap and Dave's window work at the wheel.
        for ([_]bindings.Id{ .speed_1, .speed_2, .speed_3, .map, .advice }) |id|
            if (self.ui.settings.shortcuts.hit(id, physical)) return bindings.catalog.get(id).defaults[0];
        return 0;
    }

    pub fn keyboard(self: *Scene, physical: u32) !bool {
        const ui = &self.ui;
        if (self.anchor != null) {
            if (physical == sdl.SDLK_ESCAPE) {
                self.anchor = null;
                self.down = 0;
                self.map_drag = null;
                self.cursor = null;
            }
            return true;
        }
        if (physical == sdl.SDLK_ESCAPE and ui.menu_nav.cancel()) return true;
        if (ui.rebinding) |id| {
            if (physical != sdl.SDLK_ESCAPE) {
                ui.settings.shortcuts.bind(id, physical) catch {
                    ui.message("Choose a different key.");
                    return true;
                };
                self.persist();
            }
            ui.rebinding = null;
            return true;
        }
        if (ui.at_desk and ui.desktop.start) {
            if (physical == sdl.SDLK_ESCAPE) return self.activate(.{ .desktop = .start });
            if (!walking.moveKey(self.bound(physical)) and !ui.settings.shortcuts.hit(.walk_mode, physical)) return true;
        }
        if (ui.show_awards or (ui.at_title and self.lobby.page == .challenge)) {
            if (ui.at_desk and walking.moveKey(self.bound(physical))) {
                self.leaveDesk();
                return true;
            }
            if (ui.at_title and ui.challenge.editKey(physical)) return true;
            if (ui.max_scroll != null) {
                switch (physical) {
                    sdl.SDLK_LEFT, sdl.SDLK_UP => ui.scrollBy(-1),
                    sdl.SDLK_RIGHT, sdl.SDLK_DOWN => ui.scrollBy(1),
                    sdl.SDLK_PAGEUP => ui.scrollBy(-8),
                    sdl.SDLK_PAGEDOWN => ui.scrollBy(8),
                    else => {},
                }
                if (physical != sdl.SDLK_ESCAPE) return true;
            }
            switch (physical) {
                sdl.SDLK_ESCAPE => return self.challengeAction(.back),
                sdl.SDLK_LEFT, sdl.SDLK_UP, sdl.SDLK_PAGEUP => ui.challenge.shift(false),
                sdl.SDLK_RIGHT, sdl.SDLK_DOWN, sdl.SDLK_PAGEDOWN => ui.challenge.shift(true),
                else => {},
            }
            return true;
        }
        if (ui.at_title) {
            if (ui.menu == null and self.lobby.page == .islands and
                (physical == sdl.SDLK_ESCAPE or physical == sdl.SDLK_RETURN or physical == sdl.SDLK_KP_ENTER) and
                self.lobby.picker.closeMenu()) return true;
            if (physical == sdl.SDLK_ESCAPE) {
                if (ui.browser.armed != null) ui.browser.armed = null else try self.backToMenu();
            } else if (ui.menu == null) switch (self.lobby.page) {
                .islands => {
                    const picker = &self.lobby.picker;
                    if (physical == sdl.SDLK_BACKSPACE) picker.backspace();
                    if (physical == sdl.SDLK_RETURN or physical == sdl.SDLK_KP_ENTER) {
                        if (picker.editing) {
                            if (!picker.overflow) picker.act(.dismiss, 0);
                        } else return self.activate(.{ .island = .start });
                    }
                    if (physical == sdl.SDLK_V and picker.editing and self.modifiers() & sdl.SDL_KMOD_CTRL != 0) {
                        if (sdl.SDL_GetClipboardText()) |text| {
                            defer sdl.SDL_free(text);
                            picker.typeSeed(std.mem.span(text));
                        }
                    }
                },
                .challenge => {},
                .home => if (physical == sdl.SDLK_LEFT or physical == sdl.SDLK_RIGHT) self.lobby.exhibit.cycle(physical == sdl.SDLK_RIGHT),
                .credits => if (physical == sdl.SDLK_UP or physical == sdl.SDLK_DOWN) self.lobby.notices.scroll(if (physical == sdl.SDLK_UP) -1 else 1),
            };
            return true;
        }
        if (self.counting()) {
            const days = &ui.reserve.days;
            switch (physical) {
                sdl.SDLK_ESCAPE => days.typing = false,
                sdl.SDLK_BACKSPACE => typing.backspace(days),
                sdl.SDLK_UP => days.add(1),
                sdl.SDLK_DOWN => days.add(-1),
                sdl.SDLK_RETURN, sdl.SDLK_KP_ENTER => return self.activate(.{ .reserve = .fast_forward }),
                sdl.SDLK_V => if (self.modifiers() & sdl.SDL_KMOD_CTRL != 0) {
                    if (sdl.SDL_GetClipboardText()) |text| {
                        defer sdl.SDL_free(text);
                        days.insert(std.mem.span(text));
                    }
                },
                else => {},
            }
            return true;
        }
        if (self.asking() or self.naming()) {
            const naming_animal = self.naming();
            const field = if (naming_animal) &ui.animal.typing else &ui.counsel.typing;
            switch (physical) {
                sdl.SDLK_ESCAPE => field.* = false,
                sdl.SDLK_BACKSPACE => if (naming_animal) typing.backspace(&ui.animal) else typing.backspace(&ui.counsel),
                sdl.SDLK_RETURN, sdl.SDLK_KP_ENTER => return self.activate(if (naming_animal) .{ .animal_action = .confirm_name } else .{ .counsel = .question }),
                sdl.SDLK_V => if (self.modifiers() & sdl.SDL_KMOD_CTRL != 0) {
                    if (sdl.SDL_GetClipboardText()) |text| {
                        defer sdl.SDL_free(text);
                        if (naming_animal) typing.insert(&ui.animal, std.mem.span(text)) else typing.insert(&ui.counsel, std.mem.span(text));
                    }
                },
                else => {},
            }
            return true;
        }
        const code = self.bound(physical);
        // Dialogue numbers are literal, but the interaction key can be rebound.
        if (self.world.story.talk != null and ui.menu == null) {
            if (physical >= '1' and physical <= '9') {
                const choices = @import("game/missions/story.zig").choices(self.world);
                const i = physical - '1';
                if (i == choices.len) return self.activate(.{ .story = .leave });
                if (i < choices.len) return self.activate(.{ .story = .{ .reply = choices.rows[i] } });
            } else if (code == sdl.SDLK_ESCAPE or ui.settings.shortcuts.hit(.use, physical)) return self.activate(.{ .story = .leave });
            return true;
        }
        const st = &self.world.scenario;
        if (ui.welcome) {
            switch (physical) {
                sdl.SDLK_RETURN, sdl.SDLK_KP_ENTER, sdl.SDLK_SPACE, sdl.SDLK_ESCAPE => return self.activate(.{ .welcome = if (!self.world.isReserve()) .park else if (physical == sdl.SDLK_ESCAPE) .empty else .stock }),
                else => return true,
            }
        }
        if (ui.menu == null and ui.challenge.modal(self.world)) {
            if (physical == sdl.SDLK_RETURN or physical == sdl.SDLK_KP_ENTER) return self.challengeAction(if (st.status == .ready) .begin else .retry);
            if (physical == sdl.SDLK_ESCAPE) return self.activate(.menu);
            return true;
        }
        // A desk game's physical shortcuts take precedence over any remap
        // (including walking and quick save) assigned to the same key.
        if (ui.menu == null and !ui.desktop.start) {
            if (ui.panel == .pinball) {
                if (@import("ui/office/pinball_table.zig").key(physical, &ui.pinball)) |request| {
                    ui.pinball.act(request);
                    return true;
                }
                if (physical == sdl.SDLK_ESCAPE) return self.activate(.{ .pin = .minimize });
            }
            if (ui.panel == .solitaire) {
                if (physical == sdl.SDLK_ESCAPE and ui.cards.dialog == .none and ui.cards.selected == null and ui.cards.dragging == null)
                    return self.activate(.close);
                if (@import("ui/office/card_table.zig").key(physical, ui.cards.dialog != .none)) |a|
                    return self.activate(.{ .cards = a });
            }
        }
        // 0.3.1 ignored quick save and quick load behind the Esc menu.
        if (ui.menu != null and ui.browser.mode == .closed and (code == sdl.SDLK_F5 or code == sdl.SDLK_F9)) return true;
        if ((st.mission() or st.status == .editing) and (code == sdl.SDLK_F5 or code == sdl.SDLK_F9)) {
            ui.message(if (st.status == .editing) "Save the island from Developer tools." else "Mission runs restart from the beginning.");
            return true;
        }
        if (code == sdl.SDLK_F9) {
            files.quickLoad(self) catch |err| files.report(self, err);
            return true;
        }
        const b = &ui.browser;
        if (b.mode != .closed) {
            if (physical == sdl.SDLK_ESCAPE) {
                if (b.armed != null) b.armed = null else files.close(self);
            } else if (b.mode == .save) {
                if (physical == sdl.SDLK_BACKSPACE) files.backspace(b);
                if (physical == sdl.SDLK_RETURN or physical == sdl.SDLK_KP_ENTER) return self.activate(.{ .file = .create });
            }
            return true;
        }
        if (code == sdl.SDLK_F5) return self.activate(.quicksave);
        if (ui.menu != null) {
            if (physical == sdl.SDLK_ESCAPE) self.dismiss();
            return true;
        }
        if ((ui.panel == .pinball or ui.panel == .solitaire) and code != sdl.SDLK_TAB and !walking.moveKey(code)) return true;
        // Ctrl toggles running except while the same key steadies the rifle.
        if (code == sdl.SDLK_LCTRL and physical != sdl.SDLK_CAPSLOCK and ui.survival.aiming and ui.settings.shortcuts.hit(.breath, physical)) return true;
        if (st.mission() and st.status == .running) return self.missionKey(code);
        if (played.active(self.world)) {
            if (code == sdl.SDLK_TAB) {
                self.played_leaving = true;
                self.world.submit(.{ .animal = .release }) catch {};
                return true;
            }
            if (code == sdl.SDLK_M) return self.activate(.minimap);
            return self.missionKey(code);
        }
        if (self.world.owner.active()) return self.ownerKey(code);
        if (self.world.catalog != null) {
            if (code == sdl.SDLK_M) return self.activate(.minimap);
            if (code == sdl.SDLK_TAB) {
                // The guest inspector steps through parties. Finances and
                // Staff stay open beside the walk tool, as in 0.3.1.
                if (self.inspector != null) return self.key(code);
                // Matt (2026-12-20): with an animal selected, the walk key
                // takes it over, as its Play button does.
                if (self.selectedAnimal()) |action| return self.activate(action);
                return self.activate(.walk);
            }
        }
        if (code == sdl.SDLK_ESCAPE and ui.relocating != null) {
            ui.relocating = null;
            return true;
        }
        if (code == sdl.SDLK_ESCAPE and ui.placing_owner) {
            ui.placing_owner = false;
            return true;
        }
        if (code == sdl.SDLK_ESCAPE and self.finances == null and self.inspector == null and self.roster == null and self.tools == null) {
            if (ui.measuring) {
                if (ui.from != null) {
                    ui.from = null;
                    ui.to = null;
                } else ui.measuring = false;
                return true;
            }
            if (self.editor.active or ui.panel != .none or self.orbit.follow != null or ui.range.tracking != null or ui.range.shelf != .inspect) self.dismiss() else return self.activate(.menu);
            return true;
        }
        if (self.world.isReserve()) switch (code) {
            sdl.SDLK_F4 => return self.activate(.census),
            sdl.SDLK_F6, sdl.SDLK_F7, sdl.SDLK_F8, sdl.SDLK_N => return true,
            else => {},
        };
        if (self.editor.active and self.inspector == null) {
            const brush = @import("presentation/edit.zig").brushes[self.editor.index];
            if ((self.tools != null or brush.tool == .rock or brush.bridge()) and ui.settings.shortcuts.hit(.rotate, physical)) return self.activate(.rotate);
            if (self.tools == null and brush.grading() and brush.extra == .regular and ui.settings.shortcuts.hit(.brush_shape, physical)) return self.activate(.brush_shape);
        }
        // Native menu clicks use semantic actions. Physical bindings follow
        // the park's context (R selects roads, or rotates the held building).
        switch (code) {
            sdl.SDLK_F1 => {
                self.overlay = !self.overlay;
                return true;
            },
            sdl.SDLK_F3 => return self.activate(.stats),
            sdl.SDLK_F4 => return self.activate(.dinosaurs),
            sdl.SDLK_F6 => return self.key(sdl.SDLK_F),
            sdl.SDLK_F7 => return self.key(sdl.SDLK_J),
            sdl.SDLK_F8 => return self.key(sdl.SDLK_G),
            sdl.SDLK_3 => return self.key(sdl.SDLK_4),
            else => {},
        }
        // Finances and Staff keep their own keys (close, step, hire and
        // fire). Every other key does what it does with no window open, as
        // in 0.3.1 (item-151). The guest inspector keeps all its keys.
        if (self.inspector != null) return self.key(code);
        if (self.finances != null or self.roster != null) switch (code) {
            sdl.SDLK_ESCAPE, sdl.SDLK_BACKSPACE, sdl.SDLK_PLUS, sdl.SDLK_EQUALS, sdl.SDLK_KP_PLUS, sdl.SDLK_MINUS, sdl.SDLK_KP_MINUS => return self.key(code),
            else => {},
        };
        if (self.world.catalog == null) return self.key(code);
        switch (code) {
            sdl.SDLK_V => {
                self.orbit.topDown();
                return true;
            },
            sdl.SDLK_N => return self.activate(.advice),
            sdl.SDLK_I => return self.activate(.inspect),
            sdl.SDLK_B => return self.activate(.ruler),
            sdl.SDLK_Y => return self.activate(.animals),
            sdl.SDLK_C, sdl.SDLK_Z, sdl.SDLK_PAGEUP, sdl.SDLK_PAGEDOWN => return true,
            else => {},
        }
        if (palette.byShortcut(code)) |tool| return self.activate(.{ .select = tool });
        return self.key(code);
    }

    fn modifiers(self: *const Scene) u16 {
        return sdl.SDL_GetModState() | if (self.bot) |*bot| bot.modifiers() else @as(u16, 0);
    }

    fn held(self: *const Scene, id: bindings.Id) bool {
        if (self.bot) |*bot| {
            for (self.ui.settings.shortcuts.entries[@backingInt(id)]) |k| {
                if (k == 0) break;
                if (bot.held(k)) return true;
            }
        }
        return self.ui.settings.shortcuts.held(id, keyDown);
    }

    fn keyDown(keycode: u32) bool {
        const sc = sdl.SDL_GetScancodeFromKey(keycode, null);
        if (sc == sdl.SDL_SCANCODE_UNKNOWN) return false;
        return sdl.SDL_GetKeyboardState(null)[@intCast(sc)];
    }

    fn point(self: *Scene, window: *sdl.SDL_Window, x: f32, y: f32) void {
        var width: c_int = 0;
        var height: c_int = 0;
        if (!sdl.SDL_GetWindowSize(window, &width, &height) or width <= 0 or height <= 0) return;
        self.ui.mouse = .{ x * @as(f32, @floatFromInt(self.width)) / @as(f32, @floatFromInt(width)) / self.ui.scale, y * @as(f32, @floatFromInt(self.height)) / @as(f32, @floatFromInt(height)) / self.ui.scale };
    }

    fn underMouse(self: *Scene) ?hud.Hit {
        return if (self.overlay) self.ui.hit(self.ui.mouse[0], self.ui.mouse[1]) else null;
    }

    pub fn terrainPoint(self: *Scene) ?[3]f32 {
        const p = self.ui.mouse;
        return @import("ui/hud/minimap.zig").pick(&park.world.get().map, self.orbit, @floatFromInt(self.width), @floatFromInt(self.height), p[0] * self.ui.scale, p[1] * self.ui.scale);
    }

    fn pointerRay(self: *const Scene) ?@import("ui/hud/minimap.zig").Ray {
        const p = self.ui.mouse;
        return @import("ui/hud/minimap.zig").pointerRay(self.orbit, @floatFromInt(self.width), @floatFromInt(self.height), p[0] * self.ui.scale, p[1] * self.ui.scale);
    }

    /// The animals, people, vehicles and building under the pointer, as drawn.
    pub fn bodies(self: *Scene) world_pick.Found {
        const ray = self.pointerRay() orelse return .{};
        return world_pick.pick(self.world, self.models, ray, self.orbit.distance + 2 * self.orbit.extent + 50);
    }

    fn inspectBody(self: *Scene, subject: world_pick.Subject) void {
        self.ui.scroll = 0;
        switch (subject) {
            .dinosaur => |h| {
                self.orbit.follow = h.index;
                self.orbit.generation = h.generation;
                self.orbit.tracking = false;
            },
            .stock => |number| self.ui.range.tracking = number,
            .guest => |g| {
                if (self.inspector == null) self.inspector = visits.Inspector.init(&self.orbit);
                self.ui.guests.page = .guest;
                self.inspector.?.in_place = true;
                self.inspector.?.party_id = g.party;
                self.inspector.?.handle = g.handle;
            },
            .crew => |h| self.roster = staff.Panel.inspect(&self.orbit, self.world, h) catch return,
        }
    }

    fn inspect(self: *Scene, pos: [3]f32) void {
        const w = self.world;
        const m = &park.world.get().map;
        const cell = m.cellOf(pos[0], pos[2]);
        const found = self.bodies();
        self.overviewMode();
        if (found.direct) |subject| return self.inspectBody(subject);
        if (found.lot) |id| return if (found.animal) |subject| self.inspectBody(subject) else self.inspectLot(id);
        if (w.catalog != null) if (@import("presentation/animal.zig").pick(w, pos[0], pos[2])) |id| {
            _ = self.activate(.{ .animal_action = .{ .open_nests = id } }) catch false;
            return;
        };
        if (found.animal) |subject| return self.inspectBody(subject);
        if (w.catalog) |*catalog| {
            if (cell.x < 0 or cell.z < 0 or cell.x >= m.n or cell.z >= m.n) return;
            if (w.buildings.at(catalog.data(), @intCast(cell.x), @intCast(cell.z))) |id| {
                return self.inspectLot(id);
            }
            if (found.other) |subject| return self.inspectBody(subject);
            if (found.grazed) |id| return self.inspectLot(id);
            if (@import("ui/management/inspection.zig").pickFence(w, pos[0], pos[2])) |edge| {
                self.ui.inspected = null;
                self.ui.inspected_fence = edge;
                self.ui.panel = .inspection;
                self.ui.scroll = 0;
            }
        }
    }

    pub fn beginStroke(self: *Scene) void {
        const ui = &self.ui;
        if (ui.at_title or ui.menu != null or ui.pressed != null or self.tools != null or !self.editor.active) return;
        const pos = self.terrainPoint() orelse return;
        const sel = self.editor.selection(&park.world.get().map, pos);
        if (!sel.draggable() and !sel.paintable()) return;
        self.cursor = pos;
        self.anchor = sel;
        self.anchor.?.point(self.world, null);
        self.stamp_delay = 0;
        self.stamped = false;
    }

    /// Repeat the shipping 80 ms brush only over the landscape. A slow
    /// frame cannot spend a backlog of steps at the newest mouse position.
    pub fn holdBrush(self: *Scene, seconds: f32) void {
        const start = self.anchor orelse return;
        if (!start.paintable() or self.down != sdl.SDL_BUTTON_RIGHT or self.ui.menu != null or self.tools != null or !self.editor.active) return;
        if (self.underMouse() != null or self.cursor == null) return;
        self.stamp_delay -= seconds;
        if (self.stamp_delay > 0) return;
        const pick = self.brushSelection();
        if (!pick.paintable() or pick.brush.tool != start.brush.tool or pick.brush.extra != start.brush.extra) {
            self.anchor = null;
            return;
        }
        self.stamp_delay = 0.08;
        if (pick.brush.tool == .rock or pick.brush.tool == .bollard or pick.disc() != null) {
            if (self.stamped and pick.x == start.x and pick.z == start.z) return;
            self.anchor = pick;
        }
        self.stamped = true;
        if (pick.brush.tool == .bollard and park.world.get().map.hasBollard(pick.x, pick.z) != pick.lifting()) return;
        // A filled patch remains empty for the rest of this drag.
        if (pick.plants) |*trees| if (trees.count == 0 and !trees.limited) return;
        // Keep a held flatten over level ground silent and free.
        if (!self.world.isReserve() and self.world.economy != null and self.world.catalog != null) {
            const estimate = self.ui.quote.query(self.world, pick, null, null);
            if (estimate.reason) |err| {
                if (err == error.InsufficientFunds) self.stamp_delay = std.math.inf(f32);
                if (err != error.NoChange) self.refuse(err);
                return;
            }
        }
        self.applyBrush();
        self.cursor = self.terrainPoint();
    }

    fn jumpToMap(self: *Scene, r: hud.Rect) void {
        if (self.world.owner.active() and !self.issueOwner(.map)) return;
        const ui = &self.ui;
        self.leaveInspection();
        ui.range.tracking = null;
        ui.range.following = false;
        self.orbit.follow = null;
        const spot = ui.map.at(std.math.clamp((ui.mouse[0] - r.x) / r.w, 0, 1), std.math.clamp((ui.mouse[1] - r.y) / r.h, 0, 1));
        const target = &self.orbit.target;
        target[0] = (1 - spot[0]) * self.orbit.extent;
        target[2] = (1 - spot[1]) * self.orbit.extent;
        const m = &park.world.get().map;
        target[1] = @floatCast(@max(m.waterY(target[0], target[2]), m.groundY(target[0], target[2])) + 1.4);
    }

    pub fn click(self: *Scene, button: u8) !bool {
        const ui = &self.ui;
        if (self.underMouse()) |hit| {
            if (ui.pressed == null or !std.meta.eql(ui.pressed.?, hit.action)) return true;
            if (button == sdl.SDL_BUTTON_RIGHT and hit.action == .cards and hit.action.cards == .pick) {
                const from = hit.action.cards.pick;
                if (ui.cards.board.card(from)) |card| ui.cards.drop(from, .{ .home = card.suit() });
                ui.used = 0;
                return true;
            }
            if (button == sdl.SDL_BUTTON_RIGHT and hit.action == .survival) {
                self.campCommand(camp_ui.rightClick(ui, self.world, hit.action.survival));
                return true;
            }
            if (button != sdl.SDL_BUTTON_LEFT) return true;
            if (hit.action == .jump) {
                self.jumpToMap(hit.rect);
                return true;
            }
            const keep_playing = try self.activate(hit.action);
            ui.used = 0;
            return keep_playing;
        }
        if (ui.at_title or self.world.owner.active() or ui.pressed != null or ui.menu != null) return true;
        // With a tool in hand the world takes the click and Finances or
        // Staff stays open beside it, as in 0.3.1 (item-151).
        if (self.finances != null and !self.holdingTool()) return true;
        if (self.inspector != null or (self.roster != null and (self.roster.?.on_map or !self.holdingTool()))) {
            if (button != sdl.SDL_BUTTON_LEFT or self.rotating) return true;
            if (self.roster) |r| if (!r.on_map) return true;
            if (self.inspector != null and ui.guests.page == .list) return true;
            self.leaveInspection();
        }
        const ground = self.terrainPoint();
        if (button == sdl.SDL_BUTTON_LEFT and !self.rotating and self.overlay and !ui.measuring and ui.relocating == null and !ui.placing_owner) {
            if (self.pointerRay()) |line| if (staff.pickFlight(self.world, line, ground)) |h| {
                self.overviewMode();
                self.ui.scroll = 0;
                self.roster = try staff.Panel.inspect(&self.orbit, self.world, h);
                return true;
            };
            // A head or a flyer against the sky has no ground behind it.
            if (ground == null) {
                const found = self.bodies();
                if (found.direct orelse found.animal) |subject| {
                    self.overviewMode();
                    self.inspectBody(subject);
                } else if (found.lot orelse found.grazed) |id| {
                    self.inspectLot(id);
                } else if (found.other) |subject| {
                    self.overviewMode();
                    self.inspectBody(subject);
                }
                return true;
            }
        }
        const pos = ground orelse return true;
        if (ui.relocating) |which| {
            if (button != sdl.SDL_BUTTON_RIGHT) return true;
            const m = &park.world.get().map;
            const at = m.cellOf(pos[0], pos[2]);
            if (!m.inBounds(at.x, at.z)) return true;
            self.world.submit(which.command(@intCast(at.x), @intCast(at.z))) catch |err| {
                ui.message(@import("ui/management/development.zig").reason(err));
                return true;
            };
            ui.relocating = null;
            ui.message("Moved to the new site.");
            return true;
        }
        if (button == sdl.SDL_BUTTON_RIGHT and ui.range.selected != null) {
            const m = &park.world.get().map;
            const cell = m.cellOf(pos[0], pos[2]);
            if (cell.x >= 0 and cell.z >= 0 and cell.x < m.n and cell.z < m.n) {
                const action = ui.range.selected.?.release(self.world, @intCast(cell.x), @intCast(cell.z));
                self.world.submit(.{ .wildlife = action }) catch |err| {
                    ui.message(switch (err) {
                        error.AnimalLimit => "The island is full.",
                        error.HatchSiteBlocked => "Choose a clear spot on dry ground.",
                        else => @errorName(err),
                    });
                    return true;
                };
                ui.message("Animal released.");
            }
            return true;
        }
        if (ui.measuring and button == sdl.SDL_BUTTON_RIGHT) {
            if (ui.from == null or ui.to != null) {
                ui.from = pos;
                ui.to = null;
            } else ui.to = pos;
            return true;
        }
        if (self.editor.active) {
            if (button == sdl.SDL_BUTTON_RIGHT) {
                if (self.tools != null and self.tools.?.mode == .demolish) return true;
                self.cursor = pos;
                self.applyBrush();
            } else if (button == sdl.SDL_BUTTON_LEFT and !self.rotating) {
                // An empty patch keeps the current tool, the dock windows
                // and the camera in place.
                const editor = self.editor;
                const tools = self.tools;
                const open = self.dockWindows();
                const here = self.orbit;
                self.inspect(pos);
                if (ui.panel == .none and self.orbit.follow == null and self.inspector == null and self.roster == null) {
                    self.editor = editor;
                    self.tools = tools;
                    self.cursor = pos;
                    if (open.any()) {
                        self.orbit = here;
                        if (open.panel != .none) ui.panel = open.panel;
                        self.finances = open.finances;
                        self.roster = open.roster;
                    }
                }
            }
        } else if (button == sdl.SDL_BUTTON_LEFT and !self.rotating and self.overlay) self.inspect(pos);
        return true;
    }

    fn inputFrame(self: *Scene, window: *sdl.SDL_Window) void {
        const bot = if (self.bot) |*b| b else return;
        var w: c_int = 0;
        var h: c_int = 0;
        if (sdl.SDL_GetWindowSize(window, &w, &h))
            bot.tick(sdl.SDL_GetTicksNS(), .{ @floatFromInt(w), @floatFromInt(h) });
    }

    fn nextEvent(self: *Scene, ev: *sdl.SDL_Event) bool {
        if (self.touch.poll(ev) or sdl.SDL_PollEvent(ev)) return true;
        const bot = if (self.bot) |*b| b else return false;
        while (true) switch (bot.poll(ev)) {
            .empty => return false,
            .event => return true,
            .mark => {
                const stats = self.renderer.stats;
                std.debug.print("[inputbot] t={d}ms pointer={d:.1},{d:.1} buttons={d} size={d}x{d} fps={d} draws={d} triangles={d} stats={} ", .{
                    bot.elapsed / std.time.ns_per_ms, self.ui.mouse[0],       self.ui.mouse[1], bot.buttons,
                    self.width,                       self.height,            self.ui.fps,      stats.calls,
                    stats.triangles,                  self.ui.settings.stats,
                });
                if (!self.active or self.ui.at_title) {
                    std.debug.print("title={s}\n", .{@tagName(self.lobby.page)});
                    continue;
                }
                const p = self.world.owner;
                std.debug.print("focus={} slow_hint={} sample_ms={d} ", .{ if (self.window) |win| sdl.SDL_GetWindowFlags(win) & sdl.SDL_WINDOW_INPUT_FOCUS != 0 else false, self.ui.performance.advised, self.ui.performance.elapsed / std.time.ns_per_ms });
                std.debug.print("tick={d} paused={} panel={s} mode={s} first={} capture={} position={d:.2},{d:.2},{d:.2} speed={d:.2} camera={d:.2},{d:.2},{d:.2},{d:.2},{d:.3},{d:.3}\n", .{
                    self.world.time.tick, self.world.time.paused, @tagName(self.ui.panel), @tagName(p.mode),    p.first,
                    !self.freePointer(),  p.x,                    p.y,                     p.z,                 p.speed,
                    self.orbit.target[0], self.orbit.target[1],   self.orbit.target[2],    self.orbit.distance, self.orbit.yaw,
                    self.orbit.pitch,
                });
            },
        };
    }

    fn parkGesture(self: *Scene) bool {
        const ui = &self.ui;
        return self.active and !ui.at_title and ui.menu == null and !ui.show_awards and
            self.down == 0 and self.anchor == null and ui.scroll_drag == null and
            !self.world.owner.active() and !played.active(self.world) and
            self.inspector == null and self.roster == null and self.finances == null and
            !ui.modal(self.world) and self.world.story.talk == null and self.underMouse() == null;
    }

    fn cancelPointer(self: *Scene) void {
        self.ui.cards.dragging = null;
        self.ui.scroll_drag = null;
        self.ui.pressed = null;
        self.ui.survival.aiming = false;
        self.anchor = null;
        self.map_drag = null;
        self.down = 0;
    }

    fn touchEvent(self: *Scene, window: *sdl.SDL_Window, ev: *const sdl.SDL_Event) void {
        const contact = ev.tfinger;
        if (contact.touchID == sdl.SDL_MOUSE_TOUCHID) return;
        var w: c_int = 0;
        var h: c_int = 0;
        if (!sdl.SDL_GetWindowSize(window, &w, &h) or w <= 0 or h <= 0) return;
        const size = [2]f32{ @floatFromInt(w), @floatFromInt(h) };
        const point_px = [2]f32{ contact.x * size[0], contact.y * size[1] };
        self.point(window, point_px[0], point_px[1]);
        const camera = self.parkGesture();
        switch (self.touch.finger(ev.type, contact.touchID, contact.fingerID, point_px, camera)) {
            .none => {},
            .cancel => self.cancelPointer(),
            .change => |change| if (camera) {
                if (self.orbit.dragBy(change.from, change.to, size)) |delta| self.move(delta[0], delta[1]);
                if (change.factor != 1) self.pinch(change.factor);
            },
        }
    }

    fn pinch(self: *Scene, factor: f32) void {
        if (!std.math.isFinite(factor) or factor <= 0) return;
        self.orbit.wheel_remaining = 0;
        self.orbit.zoom(@log(factor));
        self.cursor = null;
    }

    /// While days run undrawn there is only Stop, by click, tap or Escape,
    /// and closing the window.
    fn skipEvent(self: *Scene, window: *sdl.SDL_Window, ev: *const sdl.SDL_Event) !bool {
        switch (ev.type) {
            sdl.SDL_EVENT_QUIT, sdl.SDL_EVENT_WINDOW_CLOSE_REQUESTED => return false,
            sdl.SDL_EVENT_KEY_DOWN => if (ev.key.key == sdl.SDLK_ESCAPE and !ev.key.repeat) try fast_forward.finish(self),
            sdl.SDL_EVENT_MOUSE_MOTION => self.point(window, ev.motion.x, ev.motion.y),
            sdl.SDL_EVENT_MOUSE_BUTTON_DOWN => {
                self.point(window, ev.button.x, ev.button.y);
                self.ui.pressed = if (self.underMouse()) |hit| hit.action else null;
            },
            sdl.SDL_EVENT_MOUSE_BUTTON_UP => {
                self.point(window, ev.button.x, ev.button.y);
                defer self.ui.pressed = null;
                const hit = self.underMouse() orelse return true;
                if (self.ui.pressed != null and std.meta.eql(self.ui.pressed.?, hit.action)) return self.activate(hit.action);
            },
            else => {},
        }
        return true;
    }

    pub fn events(self: *Scene, window: *sdl.SDL_Window, seconds: f32) !bool {
        const ui = &self.ui;
        ui.remaining -= seconds;
        ui.news.advance(seconds);
        ui.encouragement.life = @max(0, ui.encouragement.life - seconds);
        ui.counsel.inbox.advance(seconds);
        ui.story_ui.now_ns = sdl.SDL_GetTicksNS();
        if (ui.panel != .journal and !ui.at_desk) ui.story_ui.journal_end = 0;
        if (ui.menu == null and !ui.welcome) {
            ui.intro = @max(0, ui.intro - seconds);
            ui.walk_tips = @max(0, ui.walk_tips - seconds);
        }
        if (!ui.at_title) ui.key_hints.frame(@import("ui/hud/key_hints.zig").role(self.world), seconds, ui.menu == null and !ui.welcome and self.world.story.talk == null, self.active and ui.panel == .none and self.held(.hints));
        camp_ui.frame(ui, self.world, seconds);
        if (self.asking() or self.naming() or self.counting() or ui.browser.mode == .save or (ui.at_title and self.lobby.page == .challenge and ui.challenge.typing()) or (ui.at_title and self.lobby.page == .islands and self.lobby.picker.editing)) {
            if (!sdl.SDL_TextInputActive(window)) _ = sdl.SDL_StartTextInput(window);
        } else if (sdl.SDL_TextInputActive(window)) _ = sdl.SDL_StopTextInput(window);
        const capture = !self.freePointer();
        if (sdl.SDL_GetWindowRelativeMouseMode(window) != capture) {
            _ = sdl.SDL_SetWindowRelativeMouseMode(window, capture);
            if (!capture) sdl.SDL_WarpMouseInWindow(window, @as(f32, @floatFromInt(self.width)) / 2, @as(f32, @floatFromInt(self.height)) / 2);
        }
        var ev: sdl.SDL_Event = undefined;
        while (self.lobby.pending == null and self.nextEvent(&ev)) {
            if (self.skip != null) {
                if (!try self.skipEvent(window, &ev)) return false;
                continue;
            }
            // SDL 3.2 on the software renderer reports raw contacts only.
            if (@hasDecl(sdl, "SDL_EVENT_PINCH_UPDATE") and ev.type == sdl.SDL_EVENT_PINCH_UPDATE) {
                if (self.touch.count == 0 and self.parkGesture()) self.pinch(ev.pinch.scale);
                continue;
            }
            switch (ev.type) {
                sdl.SDL_EVENT_QUIT, sdl.SDL_EVENT_WINDOW_CLOSE_REQUESTED => return false,
                sdl.SDL_EVENT_KEY_DOWN => if ((!ev.key.repeat or ((self.asking() or self.naming() or self.counting() or ui.browser.mode == .save or ui.at_title) and ev.key.key == sdl.SDLK_BACKSPACE)) and !try self.keyboard(ev.key.key)) return false,
                sdl.SDL_EVENT_TEXT_INPUT => if (ev.text.text != null) {
                    const text = std.mem.span(ev.text.text);
                    if (self.naming()) typing.insert(&ui.animal, text) else if (self.asking()) typing.insert(&ui.counsel, text) else if (self.counting()) ui.reserve.days.insert(text) else if (ui.at_title and self.lobby.page == .challenge) ui.challenge.insert(text) else if (ui.at_title and self.lobby.page == .islands) self.lobby.picker.typeSeed(text) else files.typeName(&ui.browser, text);
                },
                sdl.SDL_EVENT_DROP_FILE => if (ev.drop.data != null) {
                    files.importSave(self, std.mem.span(ev.drop.data)) catch |err| files.report(self, err);
                },
                sdl.SDL_EVENT_USER => files.selectedFile(self, &ev) catch |err| files.report(self, err),
                sdl.SDL_EVENT_FINGER_DOWN, sdl.SDL_EVENT_FINGER_UP, sdl.SDL_EVENT_FINGER_CANCELED, sdl.SDL_EVENT_FINGER_MOTION => self.touchEvent(window, &ev),
                sdl.SDL_EVENT_MOUSE_WHEEL => {
                    const sign: f32 = if (ev.wheel.direction == sdl.SDL_MOUSEWHEEL_FLIPPED) -1 else 1;
                    const y = ev.wheel.y * sign;
                    if (ev.wheel.x != 0 and self.parkGesture()) {
                        self.move(ev.wheel.x * sign * 0.02, -y * 0.02);
                        continue;
                    }
                    if (self.anchor != null or ui.welcome or ui.scroll_drag != null or y == 0) continue;
                    if (!self.freePointer()) {
                        if (camp_ui.wheel(ui, self.world, y)) self.campCommand(camp_ui.chamber(ui, self.world)) else self.walk.zoom(y);
                        continue;
                    }
                    const by: i32 = if (y > 0) -1 else 1;
                    if (self.underMouse()) |hit| if (hit.action == .jump) {
                        const r = hit.rect;
                        ui.map.zoom((ui.mouse[0] - r.x) / r.w, (ui.mouse[1] - r.y) / r.h, y);
                        continue;
                    };
                    if (ui.max_scroll != null and (ui.menu != null or ui.show_awards or ui.at_title)) {
                        if (ui.scroll_area == null or ui.scroll_area.?.contains(ui.mouse[0], ui.mouse[1])) {
                            ui.rebinding = null;
                            ui.scrollBy(by);
                        }
                    } else if (ui.show_awards or (ui.at_title and self.lobby.page == .challenge)) {
                        ui.challenge.shift(y < 0);
                    } else if (ui.browser.mode != .closed) {
                        files.act(self, if (y > 0) .previous else .next) catch |err| files.report(self, err);
                    } else if (ui.menu == .controls or (ui.menu == null and (ui.panel == .journal or ui.panel == .notices or ui.panel == .dinosaurs or ui.max_scroll != null) and self.underMouse() != null and
                        (ui.scroll_area == null or ui.scroll_area.?.contains(ui.mouse[0], ui.mouse[1]))))
                    {
                        ui.rebinding = null;
                        ui.scrollBy(by);
                    } else if (ui.at_title) {
                        if (self.lobby.page == .credits) self.lobby.notices.scroll(by * 3) else if (ui.menu == null) self.lobby.wheel(ui, by);
                    } else if (ui.menu == null and self.finances == null) {
                        // Hovering a dock icon or a panel must never cycle
                        // a held building, cancel a move or spend a tool.
                        if (self.underMouse() != null) continue;
                        const build_wheel = self.editor.active and self.tools != null and self.modifiers() & (sdl.SDL_KMOD_SHIFT | sdl.SDL_KMOD_CTRL) == 0;
                        if (build_wheel and self.tools.?.sizeGarden(self.world.catalog.?.data(), y > 0)) {
                            self.editor.feedback = .ready;
                        } else if (build_wheel and self.tools.?.themed(self.world.catalog.?.data())) {
                            _ = try self.activate(.{ .venue_style = ui.food_theme.cycle(y > 0) });
                        } else {
                            const brush = @import("presentation/edit.zig").brushes[self.editor.index];
                            const mods = self.modifiers();
                            const editing = self.editor.active and self.tools == null and mods & sdl.SDL_KMOD_CTRL == 0;
                            if (editing and mods & sdl.SDL_KMOD_SHIFT != 0) {
                                self.editor.variant(if (y > 0) 1 else -1);
                            } else if (editing and !brush.edge and brush.sizing() != .fixed) {
                                self.editor.adjust(if (y > 0) 1 else -1);
                            } else if (!self.editor.active and mods & sdl.SDL_KMOD_SHIFT != 0) {
                                self.orbit.turn(0, std.math.degreesToRadians(@as(f32, 4)) * y);
                            } else self.orbit.wheel(y);
                        }
                    }
                },
                sdl.SDL_EVENT_MOUSE_BUTTON_DOWN => {
                    if (ev.button.which == sdl.SDL_TOUCH_MOUSEID) continue;
                    if (!self.freePointer()) {
                        if (played.active(self.world)) {
                            if (ev.button.button == sdl.SDL_BUTTON_LEFT) {
                                self.rockEgg(0.6);
                                _ = try self.missionKey(sdl.SDLK_G);
                            }
                        } else if (ev.button.button == sdl.SDL_BUTTON_LEFT or ev.button.button == sdl.SDL_BUTTON_RIGHT) {
                            self.campCommand(camp_ui.use(ui, self.world, ev.button.button == sdl.SDL_BUTTON_RIGHT));
                        }
                        continue;
                    }
                    self.point(window, ev.button.x, ev.button.y);
                    self.down = ev.button.button;
                    self.rotating = self.down == sdl.SDL_BUTTON_MIDDLE or
                        (self.down == sdl.SDL_BUTTON_LEFT and self.modifiers() & (sdl.SDL_KMOD_CTRL | sdl.SDL_KMOD_ALT) != 0) or
                        (self.down == sdl.SDL_BUTTON_RIGHT and !self.editor.active);
                    self.drag = 0;
                    self.drag_start = ui.mouse;
                    const hovered = self.underMouse();
                    if (self.naming()) {
                        const keep = if (hovered) |hit| hit.action == .scroll or (hit.action == .animal_action and hit.action.animal_action == .name_field) else false;
                        if (!keep) {
                            _ = try self.activate(.{ .animal_action = .confirm_name });
                            if (self.naming()) {
                                self.down = 0;
                                self.map_drag = null;
                                ui.pressed = null;
                                continue;
                            }
                        }
                    }
                    if (self.counting()) {
                        const keep = if (hovered) |hit| hit.action == .reserve and (hit.action.reserve == .days or hit.action.reserve == .days_field) else false;
                        if (!keep) ui.reserve.days.typing = false;
                    }
                    ui.pressed = if (hovered) |hit| hit.action else null;
                    self.map_drag = null;
                    if (hovered) |hit| if (hit.action == .jump and self.down == sdl.SDL_BUTTON_LEFT and !self.world.owner.active()) {
                        self.map_drag = hit.rect;
                        self.jumpToMap(hit.rect);
                        continue;
                    };
                    ui.scroll_drag = null;
                    if (self.down == sdl.SDL_BUTTON_LEFT and ui.scroll_travel > 0) {
                        if (ui.pressed) |a| if (a == .scroll and a.scroll == 0) {
                            ui.scroll_drag = .{ .mouse_y = ui.mouse[1], .start = ui.scroll, .travel = ui.scroll_travel, .limit = ui.max_scroll orelse 0 };
                        };
                    }
                    if (hovered) |hit| if (hit.action == .cards and hit.action.cards == .pick) {
                        const r = hit.rect;
                        ui.cards.grab = .{ (ui.mouse[0] - r.x) / r.w, (ui.mouse[1] - r.y) / r.h };
                    };
                    self.anchor = null;
                    if (self.pressedWalk(self.down, self.modifiers())) continue;
                    if (self.down == sdl.SDL_BUTTON_RIGHT) self.beginStroke();
                },
                sdl.SDL_EVENT_MOUSE_BUTTON_UP => {
                    if (ev.button.which == sdl.SDL_TOUCH_MOUSEID) continue;
                    if (ev.button.button == sdl.SDL_BUTTON_RIGHT) ui.survival.aiming = false;
                    self.point(window, ev.button.x, ev.button.y);
                    defer {
                        ui.pressed = null;
                        self.down = 0;
                        self.map_drag = null;
                        if (self.anchor) |start| {
                            if (start.brush.planting()) self.editor.settings.stroke +%= 1;
                        }
                        self.anchor = null;
                    }
                    if (self.map_drag) |r| {
                        self.jumpToMap(r);
                        continue;
                    }
                    if (ui.scroll_drag != null) {
                        ui.dragScroll();
                        ui.scroll_drag = null;
                        continue;
                    }
                    if (ui.cards.dragging) |from| {
                        const hit = self.underMouse();
                        const target = if (hit != null and hit.?.action == .cards and ev.button.button == sdl.SDL_BUTTON_LEFT) hit.?.action.cards.target() else null;
                        ui.cards.drop(from, target);
                        ui.used = 0;
                        continue;
                    }
                    if (self.down == sdl.SDL_BUTTON_RIGHT and self.anchor != null and self.anchor.?.paintable() and self.stamped) continue;
                    if (self.down == sdl.SDL_BUTTON_LEFT and self.down == ev.button.button and ui.pressed != null and ui.pressed.? == .volume) {
                        _ = try self.activate(ui.pressed.?);
                        continue;
                    }
                    if (self.down == ev.button.button and (self.drag < 5 or self.anchor != null) and !try self.click(self.down)) return false;
                },
                sdl.SDL_EVENT_MOUSE_MOTION => {
                    if (ev.motion.which == sdl.SDL_TOUCH_MOUSEID) continue;
                    if (!self.freePointer()) {
                        if (played.active(self.world)) {
                            const view = played.inputOf(self.world);
                            view.yaw = @mod(view.yaw - ev.motion.xrel * 0.0031, 2 * std.math.pi);
                            view.pitch = std.math.clamp(view.pitch - ev.motion.yrel * 0.0027, -1.47, 1.47);
                        } else self.walk.look(&self.world.owner, ev.motion.xrel, ev.motion.yrel);
                        continue;
                    }
                    self.point(window, ev.motion.x, ev.motion.y);
                    if (self.down != 0) self.drag += @abs(ev.motion.xrel) + @abs(ev.motion.yrel);
                    if (self.map_drag) |r| {
                        self.jumpToMap(r);
                        continue;
                    }
                    if (ui.scroll_drag != null) {
                        ui.dragScroll();
                        continue;
                    }
                    if (self.drag >= 5 and self.down == sdl.SDL_BUTTON_LEFT and ui.panel == .solitaire and !ui.desktop.start and ui.cards.dialog == .none) {
                        if (ui.pressed) |a| if (a == .cards and a.cards == .pick) {
                            if (ui.cards.board.card(a.cards.pick) == null) continue;
                            ui.cards.dragging = a.cards.pick;
                            ui.cards.selected = null;
                            ui.cards.suggest = null;
                        };
                    }
                    if (ui.menu != null or self.finances != null or ui.pressed != null) continue;
                    if (ui.at_title) {
                        if ((self.lobby.page == .home or self.lobby.page == .islands) and ui.pressed == null and self.down == sdl.SDL_BUTTON_LEFT) self.lobby.turn(ev.motion.xrel);
                        continue;
                    }
                    if (self.world.owner.active()) continue;
                    if (self.editor.active and self.underMouse() == null) self.editor.feedback = .ready;
                    if (self.anchor != null) {
                        self.cursor = if (self.underMouse() == null) self.terrainPoint() else null;
                        continue;
                    }
                    if (self.drag >= 5 and self.down != 0 and self.rotating) {
                        self.orbit.turn(-ev.motion.xrel * 0.006, ev.motion.yrel * 0.005);
                    } else if (self.drag >= 5 and self.down == sdl.SDL_BUTTON_LEFT) {
                        const size = [2]f32{ @as(f32, @floatFromInt(self.width)) / ui.scale, @as(f32, @floatFromInt(self.height)) / ui.scale };
                        if (self.orbit.dragBy(self.drag_start, ui.mouse, size)) |delta| self.move(delta[0], delta[1]);
                        self.drag_start = ui.mouse;
                    }
                    self.cursor = if (self.editor.active and self.underMouse() == null and self.down == 0) self.terrainPoint() else null;
                },
                sdl.SDL_EVENT_WINDOW_FOCUS_LOST => {
                    if (ui.panel == .pinball) ui.pinball.suspendPlay();
                    self.touch.reset();
                    self.cancelPointer();
                },
                else => {},
            }
        }
        if (self.skip != null) return true;
        if (self.active and self.world.story.gun.armed) {
            const buttons = sdl.SDL_GetMouseState(null, null) | if (self.bot) |*bot| bot.buttons else @as(u32, 0);
            const held_fire = !self.freePointer() and !self.just_loaded and sdl.SDL_GetWindowRelativeMouseMode(window) and buttons & sdl.SDL_BUTTON_LMASK != 0;
            @import("game/missions/moby_gun.zig").controls(self.world, held_fire, self.orbit.distance);
        }
        if (!ui.at_title and !self.just_loaded and !ui.show_awards) self.holdBrush(seconds);
        if (self.asking() or self.naming() or self.counting() or self.anchor != null or ui.at_title or self.finances != null or ui.menu != null or self.just_loaded) return true;
        const dx = signed(self.held(.right), self.held(.left));
        const dz = signed(self.held(.back), self.held(.forward));
        if (ui.show_awards or ui.panel == .solitaire or ui.panel == .pinball or ui.modal(self.world)) return true;
        if (played.active(self.world)) {
            const free = self.freePointer();
            const view = played.input(self.world);
            mission.steer(self.world, .{
                .forward = if (free) 0 else -dz,
                .side = if (free) 0 else dx,
                // A flyer takes off and flies with the helicopter's keys.
                .lift = if (free or !(played.flying(self.world) or played.canFly(self.world))) 0 else signed(self.held(.climb), self.held(.descend)),
                .yaw = view.yaw,
                .pitch = view.pitch,
                .ticks = 8,
                .running = self.walk.run,
                .sprint = !free and self.held(.sprint),
                .stance = view.stance,
            }) catch |err| switch (err) {
                // Asleep, sold or carried off: the next step hands it back.
                error.AnimalUnavailable, error.PlayableAnimalRequired => return true,
                else => return err,
            };
            if (!free and (dx != 0 or dz != 0)) self.rockEgg(0.35);
            if (!free and dx == 0 and dz == 0 and self.held(.eat))
                try self.animal_keys.holdEat(self.world, &self.ui);
            return true;
        }
        if (self.world.owner.active()) {
            const p = &self.world.owner;
            if (p.dead or self.world.story.talk != null) return true;
            if (self.world.survival.life.asleep) {
                // Leave the sleeping pose alone. Sleeping frees the pointer,
                // so consume movement before the usual mouse capture gate.
                if (ui.panel == .none and (dx != 0 or dz != 0 or self.walk.jumping)) self.campCommand(.wake);
                self.walk.jumping = false;
                return true;
            }
            const free = self.freePointer();
            if (self.world.isReserve() and (p.mode == .foot or @import("game/survival/survival_gear.zig").lookout(self.world)) and !p.swimming and !self.world.survival.life.asleep) {
                const steady = !free and ui.survival.aiming and self.held(.breath);
                if (steady != self.world.survival.gear.steady) self.campCommand(.{ .steady = steady });
            }
            var movement = owner.Input{
                .forward = if (free) 0 else -dz,
                .side = if (free) 0 else dx,
                .lift = if (free or p.mode != .fly) 0 else signed(self.held(.climb), self.held(.descend)),
                .yaw = p.yaw,
                .pitch = p.pitch,
                .running = self.walk.run,
                .stance = self.walk.posture(p),
                .ticks = 8,
                .jump = self.walk.jumping,
            };
            if (!free and !p.swimming and self.world.isReserve() and ui.survival.aiming) movement.aim();
            try owner.steer(self.world, movement);
            self.walk.jumping = false;
            return true;
        }
        const stride = seconds * (0.9 + 20 / @max(self.orbit.distance, 1));
        self.move(dx * stride, dz * stride);
        const tilt = signed(self.held(.tilt_down), self.held(.tilt_up));
        self.orbit.turn(signed(self.held(.turn_left), self.held(.turn_right)) * seconds * 1.6, tilt * seconds * 1.2);
        if (self.roster == null or !self.roster.?.following) self.orbit.advanceZoom(seconds, signed(self.held(.zoom_in), self.held(.zoom_out)));
        if (self.cursor != null) self.cursor = self.terrainPoint();
        return true;
    }

    /// Shared by the desktop loop and the browser frame callback. Reset
    /// the host clock after a load to skip time spent rebuilding the scene.
    pub fn advance(self: *Scene, dt: f32, elapsed: u64, mode: Mode, frames: usize) !bool {
        if (self.skip != null) {
            try fast_forward.advance(self);
            // The host's clock and frame rate start again after it.
            self.drive_clock = .{};
            return true;
        }
        files.poll(self);
        self.storm.advance(dt);
        if (self.active and !self.world.time.paused and self.ui.settings.effects) self.flock_time += dt;
        self.egg_push = @max(0, self.egg_push - dt);
        self.egg_phase = @mod(self.egg_phase + dt * 13, 2 * std.math.pi);
        if (mode == .interactive and !self.just_loaded and !self.ui.performance.advised) {
            const focused = if (self.window) |window| sdl.SDL_GetWindowFlags(window) & sdl.SDL_WINDOW_INPUT_FOCUS != 0 else false;
            // The first picture can spend seconds uploading scenery. Don't
            // count the loading screen or the three recorded warmup frames
            // as sustained play. Require a full interval after the handoff.
            const playing = self.lobby.clock.first_world == 0 and !self.world.time.paused and !self.ui.modal(self.world) and self.overlay and
                self.world.scenario.status != .editing and self.world.story.talk == null;
            self.ui.watchPerformance(elapsed, focused, playing);
        }
        if (self.ui.at_desk) self.ui.desktop.approach = @min(1, self.ui.desktop.approach + dt * 3.6);
        self.room_elapsed = 0;
        if (self.ui.menu != .game or self.just_loaded or self.ui.remaining <= 0 or
            !std.mem.eql(u8, self.ui.notice[0..self.ui.notice_len], exit_warning)) self.failed_exit = null;
        if (self.just_loaded) {
            self.console.start(self);
            self.drive_clock = .{};
            self.just_loaded = false;
            return true;
        } else if (self.ui.panel == .pinball and self.ui.at_desk) {
            const g = &self.ui.pinball;
            if (self.ui.menu == null and !self.ui.desktop.start and !self.ui.show_awards) {
                const phase = g.phase;
                g.advance(dt, @import("ui/office/pinball_table.zig").held(&self.ui, if (self.bot) |*bot| bot else null));
                if (g.sound) |fx| self.audio.ui(switch (fx) {
                    .fire => .open,
                    .flipper => .click,
                    .ping => .coins_in,
                    .kick => .select,
                    .lane => .info,
                    .mission => .objective,
                    .lost => .close,
                    .tilt => .deny,
                    .finish => .good,
                });
                g.sound = null;
                if (phase != g.phase) self.pinballRecord(false);
            }
        } else if (self.ui.menu == null and !self.ui.show_awards and self.ui.panel != .solitaire and !self.ui.modal(self.world) and self.world.scenario.status != .editing) {
            const day = if (self.world.isReserve()) @import("game/survival/reserve.zig").dayTicks(self.world) else if (self.world.catalog) |*cat| @import("game/economy/economy.zig").dayTicks(cat.data()) else 7200;
            const before = self.world.time.tick;
            // Visitor and employee gestures run in real seconds at any
            // game speed. Screenshots and paused menus remain still.
            if (!self.world.time.paused) self.room_elapsed = if (mode == .window_test) 1.0 / 30.0 else dt;
            if (mode == .interactive) try self.drive_clock.update(self.world, elapsed, !self.freePointer());
            if (self.world.owner.until_morning > before and !self.world.time.paused) {
                // Hotel sleep borrows 4x speed. Keep the selected speed
                // for waking, and never step past dawn while asleep.
                const speed = self.world.time.speed;
                defer self.world.time.speed = speed;
                self.world.time.speed = 4;
                const due = try self.world.time.frame(elapsed);
                for (0..@min(due, self.world.owner.until_morning - before)) |_| try self.world.step();
                if (self.world.owner.until_morning == 0) self.ui.message("Slept well. Good morning!");
            } else if (mode == .interactive) {
                try self.world.playerFrame(elapsed);
            } else try self.world.frame(if (mode == .window_test) sim.frameDuration(frames, 30) else elapsed);
            if (mode == .interactive and self.ui.settings.autosave and before / day != self.world.time.tick / day) files.autosave(self) catch |err| files.report(self, err);
        }
        return false;
    }

    fn checkGestures(self: *Scene, window: *sdl.SDL_Window) !void {
        if (self.world.owner.active() or played.active(self.world)) return;
        const old = self.orbit;
        const editor = self.editor;
        const welcome = self.ui.welcome;
        const cursor = self.ui.mouse;
        defer {
            self.orbit = old;
            self.ui.mouse = cursor;
            self.ui.welcome = welcome;
            self.editor = editor;
        }
        self.ui.welcome = false;
        self.editor.active = true;
        const version = self.world.input.graph_version;
        const cash = if (self.world.economy) |book| book.cash else 0;
        self.orbit.wheel_remaining = 0;
        self.orbit.distance = 20;
        try gestures.enqueuePair();
        if (!try self.events(window, 0) or @abs(self.orbit.distance - 10) > 0.002 or
            (old.target[0] == self.orbit.target[0] and old.target[2] == self.orbit.target[2]))
            return error.TouchCameraFailed;
        try gestures.enqueuePinch();
        if (!try self.events(window, 0) or @abs(self.orbit.distance - 20) > 0.002 or
            self.touch.count != 0 or self.down != 0 or self.anchor != null or
            version != self.world.input.graph_version or (self.world.economy != null and self.world.economy.?.cash != cash))
            return error.TouchEditFailed;
        std.debug.print("PASS touch pan and pinch 20 -> 10 -> 20, no edit on focus loss\n", .{});
    }

    fn play(self: *Scene, window: *sdl.SDL_Window, mode: Mode) !void {
        self.console.start(self);
        var previous = sdl.SDL_GetTicksNS();
        var frames: usize = 0;
        var sample_start = previous;
        var sample_frames: u32 = 0;
        while (true) {
            const now = sdl.SDL_GetTicksNS();
            const elapsed = now - previous;
            if (sample_frames != 0 or self.ui.fps > 0) self.console.frame(self, elapsed);
            previous = now;
            const dt = @min(0.1, @as(f32, @floatFromInt(elapsed)) * 1e-9);
            if (!try self.events(window, dt)) break;
            if (try self.advance(dt, elapsed, mode, frames)) previous = sdl.SDL_GetTicksNS();
            if (!try self.fitWindow(window)) continue;
            if (now - sample_start >= std.time.ns_per_s / 2) {
                self.ui.submissions = self.renderer.stats;
                self.ui.fps = @intCast(@as(u64, sample_frames) * std.time.ns_per_s / (now - sample_start));
                sample_start = now;
                sample_frames = 0;
            }
            try self.draw(true);
            self.inputFrame(window);
            sample_frames += 1;
            if (mode == .window_test) {
                frames += 1;
                switch (frames) {
                    1 => {
                        if (!sdl.SDL_SetWindowSize(window, 736, 464)) return error.ResizeFailed;
                        _ = sdl.SDL_SyncWindow(window);
                    },
                    2 => {
                        try self.checkGestures(window);
                        _ = try self.key(sdl.SDLK_TAB);
                    },
                    3 => _ = try self.key(sdl.SDLK_PERIOD),
                    4 => _ = try self.key(sdl.SDLK_4),
                    5 => _ = try self.key(sdl.SDLK_M),
                    6 => break,
                    else => unreachable,
                }
            }
        }
        if (mode == .window_test) {
            var w: c_int = 0;
            var h: c_int = 0;
            var px: c_int = 0;
            var py: c_int = 0;
            if (!sdl.SDL_GetWindowSize(window, &w, &h) or !sdl.SDL_GetWindowSizeInPixels(window, &px, &py)) return error.NoWindowSize;
            std.debug.print("WINDOW logical={d}x{d} pixels={d}x{d} renderer={d}x{d} speed={d} paused={}\n", .{
                w, h, px, py, self.renderer.width, self.renderer.height, self.world.time.speed, self.world.time.paused,
            });
            if (frames != 6 or w != 736 or h != 464 or px <= 0 or py <= 0 or self.renderer.width != px or self.renderer.height != py or
                self.world.time.speed != 4 or self.world.time.paused) return error.WindowCheckFailed;
            std.debug.print("PASS window frames={d} resized={d}x{d}\n", .{ frames, self.width, self.height });
        }
    }

    /// One path, no ticks. Compare the static terrain with the same camera
    /// and no overlay before and after exercising the interactive keys.
    fn editTest(self: *Scene, alloc: Allocator) !void {
        const map = &park.world.get().map;
        if (self.world.catalog == null) return error.IslandRequired;
        const len = @as(usize, self.width) * self.height * 4;
        const before = try alloc.alloc(u8, len);
        defer alloc.free(before);
        const after = try alloc.alloc(u8, len);
        defer alloc.free(after);
        _ = try self.key(sdl.SDLK_B);
        _ = try self.key(sdl.SDLK_L);
        const selected = self.editor.selection(map, self.orbit.target);
        if (selected.x != @divFloor(map.n, 2) or selected.z != 7) return error.OffTarget;
        const at: usize = @intCast(map.n * selected.z + selected.x);
        if (map.flags[at] & park.map.PATH != 0) return error.LandingAlreadyPaved;
        const version = self.world.input.graph_version;
        const time = self.world.time;
        // Simulate the focus height after a minimap jump. Neither choosing
        // the path tool nor paving flat ground should move the camera.
        self.orbit.target[1] += 1.4;
        const orbit = self.orbit;

        self.overlay = false;
        _ = try self.key(sdl.SDLK_B);
        try self.draw(false);
        try self.renderer.readback(before);
        _ = try self.key(sdl.SDLK_B);
        self.overlay = false;
        try self.draw(false);
        try self.renderer.readback(after);
        const cursor = changed(before, after);
        if (cursor < 40) return error.NoCursor;

        _ = try self.key(sdl.SDLK_RETURN);
        if (self.editor.feedback != .applied or map.flags[at] & park.map.PATH == 0 or
            self.world.input.graph_version != version + 1 or !std.meta.eql(self.world.time, time)) return error.EditFailed;
        _ = try self.key(sdl.SDLK_B);
        if (!std.meta.eql(orbit, self.orbit)) return error.ToolMovedCamera;
        try self.draw(false);
        try self.renderer.readback(after);
        const pixels = changed(before, after);
        if (pixels < 40) return error.StaticMeshUnchanged;
        std.debug.print("PASS edit x={d} z={d} graph={d} cursor_pixels={d} terrain_pixels={d}\n", .{
            selected.x, selected.z, self.world.input.graph_version, cursor, pixels,
        });
    }

    /// Exercise the actual construction keys on a fresh island. Hold the
    /// camera still and mask the HUD to compare the site with the finished HQ.
    fn buildTest(self: *Scene, alloc: Allocator) !void {
        const w = self.world;
        const map = &park.world.get().map;
        if (w.catalog == null or w.buildings.rows.items.len != 0) return error.EmptyIslandRequired;
        const len = @as(usize, self.width) * self.height * 4;
        const a = try alloc.alloc(u8, len);
        defer alloc.free(a);
        const b = try alloc.alloc(u8, len);
        defer alloc.free(b);

        _ = try self.key(sdl.SDLK_C);
        _ = try self.key(sdl.SDLK_L);
        _ = try self.key(sdl.SDLK_TAB);
        _ = try self.key(sdl.SDLK_BACKSPACE);
        _ = try self.key(sdl.SDLK_I);
        if (self.hudInfo().building.?.mode != .hatch) return error.HatchSelectionFailed;
        _ = try self.key(sdl.SDLK_I);
        const selection = self.hudInfo().building.?;
        const orbit = self.orbit;
        if (selection.site.x != @divFloor(map.n, 2) - 1 or selection.site.z != 6) return error.OffTarget;
        self.overlay = false;
        try self.draw(false);
        try self.renderer.readback(a);
        _ = try self.key(sdl.SDLK_R);
        try self.draw(false);
        try self.renderer.readback(b);
        const rotation = changed(a, b);
        if (rotation < 40) return error.NoOrientationMarker;
        for (0..3) |_| _ = try self.key(sdl.SDLK_R);

        _ = try self.key(sdl.SDLK_RETURN);
        if (self.editor.active or self.ui.panel != .inspection or w.buildings.rows.items.len != 1 or self.ui.inspected != w.buildings.rows.items[0].id) return error.ConstructionFailed;
        const row = w.buildings.rows.items[0];
        if (row.definition(w.catalog.?.data()).kind != .hq or !std.meta.eql(row.site, selection.site) or
            row.ready <= w.time.tick or !map.isBuilt(row.site.x, row.site.z)) return error.WrongBuilding;
        self.dismiss();
        self.orbit = orbit;
        try self.draw(false);
        try self.renderer.readback(a);
        while (w.time.tick < row.ready) try w.step();
        try self.draw(false);
        try self.renderer.readback(b);
        const built = changed(a, b);
        if (built < 40) return error.NoBuildingProgress;

        _ = try self.key(sdl.SDLK_C);
        _ = try self.key(sdl.SDLK_V);
        if (self.hudInfo().building.?.mode != .move) return error.MoveSelectionFailed;
        _ = try self.key(sdl.SDLK_X);
        if (self.hudInfo().building.?.mode != .demolish) return error.RemovalSelectionFailed;
        try self.draw(false);
        try self.renderer.readback(a);
        const controls = changed(a, b);
        _ = try self.key(sdl.SDLK_ESCAPE);
        if (controls < 250 or self.editor.active or self.ui.inspected != row.id or w.buildings.get(row.id) == null) return error.BuildControlsFailed;
        self.dismiss();
        self.toggleEditor(true);
        if (self.tools == null) return error.ConstructionFailed;
        const catalog = w.catalog.?.data();
        var found_tour = false;
        for (self.tools.?.choices[0..self.tools.?.count], 0..) |index, i| {
            if (!std.mem.eql(u8, catalog.buildings[index].id, "tour_station")) continue;
            self.tools.?.index = @intCast(i);
            found_tour = true;
            break;
        }
        if (!found_tour) return error.NoTourStation;
        var placed_tour = false;
        var tz: u16 = 16;
        while (tz + 8 < map.n and !placed_tour) : (tz += 2) {
            var tx: u16 = 16;
            while (tx + 8 < map.n) : (tx += 2) {
                if (map.isBuilt(tx, tz) or map.cellHeight(tx, tz) < map.levelAt(tx, tz)) continue;
                w.submit(.{ .edit = &.{.{ .tool = .path, .x = tx, .z = tz + 2, .width = 2, .depth = 1 }} }) catch continue;
                const c = map.cellCenter(tx, tz);
                self.cursor = .{ @floatCast(c.x), @floatCast(c.y), @floatCast(c.z) };
                const before = w.buildings.rows.items.len;
                self.applyBrush();
                if (w.buildings.rows.items.len > before) {
                    placed_tour = true;
                    break;
                }
            }
        }
        if (!placed_tour) return error.TourSiteMissing;
        const hint = "Now lay tour track starting beside the station.";
        if (!std.mem.eql(u8, self.ui.notice[0..self.ui.notice_len], hint)) {
            std.debug.print("tour notice: {s}\n", .{self.ui.notice[0..self.ui.notice_len]});
            return error.MissingTourHint;
        }
        std.debug.print("PASS build x={d} z={d} ready={d} turn_pixels={d} progress_pixels={d} control_pixels={d} tour_hint=1\n", .{
            row.site.x, row.site.z, row.ready, rotation, built, controls,
        });
    }

    /// Four commands, zero ticks. Compare with the CLI's schedule on an
    /// empty island, including the per-day totals from a repaid loan.
    fn financeTest(self: *Scene, alloc: Allocator) !void {
        const w = self.world;
        const book = if (w.economy) |*book| book else return error.IslandRequired;
        if (book.debt != 0 or book.prices.fee != 300 or book.prices.concession(.child) != 0.5)
            return error.DefaultFinancesRequired;
        const time = w.time;
        const initial = book.cash;
        const len = @as(usize, self.width) * self.height * 4;
        const a = try alloc.alloc(u8, len);
        defer alloc.free(a);
        const b = try alloc.alloc(u8, len);
        defer alloc.free(b);

        _ = try self.key(sdl.SDLK_C);
        _ = try self.key(sdl.SDLK_L);
        const cursor = self.hudInfo().building.?.site;
        try self.draw(false);
        try self.renderer.readback(a);
        _ = try self.key(sdl.SDLK_F);
        if (self.hudInfo().editing != null or self.hudInfo().finances == null) return error.FinancePanelFailed;
        try self.draw(false);
        try self.renderer.readback(b);
        const panel = changed(a, b);
        if (panel < 1000) return error.NoFinancePanel;
        _ = try self.key(sdl.SDLK_EQUALS);
        _ = try self.key(sdl.SDLK_TAB);
        _ = try self.key(sdl.SDLK_KP_PLUS);
        if (book.prices.fee != 305 or book.prices.concession(.child) != 0.75) return error.PriceChangeFailed;
        _ = try self.key(sdl.SDLK_L);
        if (book.cash != initial + finance.installment or book.debt != finance.installment) return error.LoanFailed;
        try self.draw(false);
        try self.renderer.readback(a);
        const figures = changed(a, b);
        if (figures < 100) return error.FinanceFiguresUnchanged;
        _ = try self.key(sdl.SDLK_P);
        _ = try self.key(sdl.SDLK_ESCAPE);
        if (book.cash != initial or book.debt != 0 or !std.meta.eql(time, w.time) or
            self.finances != null or !std.meta.eql(cursor, self.hudInfo().building.?.site)) return error.FinanceRestoreFailed;
        std.debug.print("PASS finance cash={d} debt={d} fee={d} child={d} panel_pixels={d} figure_pixels={d}\n", .{
            book.cash, book.debt, book.prices.fee, book.prices.ticket(.child), panel, figures,
        });
    }

    /// Inspect the live decision tables without issuing any commands.
    /// Also exercise the empty-state card before the gates have opened.
    fn visitorsTest(self: *Scene, alloc: Allocator) !void {
        const w = self.world;
        if (w.catalog == null) return error.IslandRequired;
        const before = try w.digest(alloc);
        const len = @as(usize, self.width) * self.height * 4;
        const a = try alloc.alloc(u8, len);
        defer alloc.free(a);
        const b = try alloc.alloc(u8, len);
        defer alloc.free(b);
        _ = try self.key(sdl.SDLK_C);
        const orbit = self.orbit;
        const cursor = self.hudInfo().building.?.site;
        _ = try self.key(sdl.SDLK_G);
        self.overlay = false;
        try self.draw(true);
        try self.renderer.readback(a);
        self.overlay = true;
        try self.draw(true);
        try self.renderer.readback(b);
        const pixels = changed(a, b);
        const initial = self.hudInfo().visitors orelse return error.MissingVisitorPanel;
        const n = w.visits.parties.items.len;
        if ((initial.guest == null) != (n == 0) or pixels < 1000) return error.BadGuestInspector;
        _ = try self.key(sdl.SDLK_TAB);
        if (n > 1 and self.hudInfo().visitors.?.guest.?.party == initial.guest.?.party) return error.NoNextParty;
        _ = try self.key(sdl.SDLK_BACKSPACE);
        _ = try self.key(sdl.SDLK_N);
        try self.draw(true);
        if (initial.guest) |first| {
            const current = self.hudInfo().visitors.?.guest.?;
            if (current.party != first.party or current.member != 1 % current.size) return error.NoNextMember;
        }
        _ = try self.key(sdl.SDLK_F);
        if (self.hudInfo().finances == null or self.hudInfo().visitors != null) return error.OverlappingPanels;
        _ = try self.key(sdl.SDLK_ESCAPE);
        if (self.hudInfo().visitors == null) return error.GuestInspectorLost;
        _ = try self.key(sdl.SDLK_F);
        _ = try self.key(sdl.SDLK_G);
        if (self.hudInfo().visitors == null) return error.GuestInspectorLost;
        _ = try self.key(sdl.SDLK_ESCAPE);
        if (!std.meta.eql(orbit, self.orbit) or !std.meta.eql(cursor, self.hudInfo().building.?.site))
            return error.GuestCameraNotRestored;
        const after = try w.digest(alloc);
        if (!std.mem.eql(u8, &before, &after)) return error.DrawingChangedSimulation;
        std.debug.print("PASS visitors parties={d} guests={d} admitted={d} panel_pixels={d}\n", .{
            n, w.visits.count(), initial.stats.admissions, pixels,
        });
    }

    /// Exercise the live roster and its camera without hiring, dismissing or
    /// advancing any staff. This also accepts a new park with no posts.
    fn staffTest(self: *Scene, alloc: Allocator) !void {
        const w = self.world;
        if (w.catalog == null) return error.IslandRequired;
        const before = try w.digest(alloc);
        const len = @as(usize, self.width) * self.height * 4;
        const a = try alloc.alloc(u8, len);
        defer alloc.free(a);
        const b = try alloc.alloc(u8, len);
        defer alloc.free(b);
        _ = try self.key(sdl.SDLK_C);
        const orbit = self.orbit;
        const cursor = self.hudInfo().building.?.site;
        _ = try self.key(sdl.SDLK_J);
        self.overlay = false;
        try self.draw(true);
        try self.renderer.readback(a);
        self.overlay = true;
        try self.draw(true);
        try self.renderer.readback(b);
        const pixels = changed(a, b);
        const initial = self.hudInfo().roster orelse return error.MissingStaffPanel;
        const n = w.ops.actors.items.len;
        if ((initial.worker == null) != (n == 0) or pixels < 1000) return error.BadStaffPanel;
        _ = try self.key(sdl.SDLK_N);
        if (initial.filled > 1 and self.hudInfo().roster.?.worker.?.number != 2) return error.NoNextWorker;
        _ = try self.key(sdl.SDLK_TAB);
        if (self.hudInfo().roster.?.role == initial.role) return error.NoNextRole;
        try self.draw(true);
        try self.renderer.readback(a);
        const role_pixels = changed(a, b);
        if (role_pixels < 100) return error.NoRoleChange;
        _ = try self.key(sdl.SDLK_BACKSPACE);
        if (self.hudInfo().roster.?.role != initial.role) return error.NoPreviousRole;
        _ = try self.key(sdl.SDLK_F);
        if (self.hudInfo().finances == null or self.hudInfo().roster != null) return error.OverlappingPanels;
        _ = try self.key(sdl.SDLK_ESCAPE);
        if (self.hudInfo().roster == null) return error.StaffPanelLost;
        _ = try self.key(sdl.SDLK_F);
        _ = try self.key(sdl.SDLK_G);
        if (self.hudInfo().visitors == null or self.roster != null) return error.GuestInspectorLost;
        _ = try self.key(sdl.SDLK_F);
        _ = try self.key(sdl.SDLK_J);
        if (self.hudInfo().roster == null or self.inspector != null) return error.StaffPanelLost;
        _ = try self.key(sdl.SDLK_J);
        if (!std.meta.eql(orbit, self.orbit) or !std.meta.eql(cursor, self.hudInfo().building.?.site))
            return error.StaffCameraNotRestored;
        const after = try w.digest(alloc);
        if (!std.mem.eql(u8, &before, &after)) return error.DrawingChangedSimulation;
        std.debug.print("PASS staff actors={d} commuters={d} aboard={d} panel_pixels={d} role_pixels={d}\n", .{
            n, initial.bill.commuters, initial.aboard, pixels, role_pixels,
        });
    }

    /// Read the actual color target. Hold the camera and time still to
    /// distinguish the residents' pixels from changes to the HUD or viewpoint.
    fn photograph(self: *Scene, a: Allocator, io: std.Io, shot: Shot, start_ns: u64, strict: bool) !void {
        self.capture = shot;
        defer self.capture = null;
        self.overlay = shot.hud;
        // The cost and brush preview read the orbit before draw applies
        // its final camera override. Start both captures at the requested
        // location, including the first frame after switching views.
        shot.apply(&self.orbit);
        const before = try self.world.digest(a);
        const pixels = try a.alloc(u8, @as(usize, self.width) * self.height * 4);
        defer a.free(pixels);
        try self.draw(true);
        try self.renderer.readback(pixels);
        const loaded = sdl.SDL_GetTicksNS();
        if (self.models) |models| models.counts();
        self.renderer.describe();

        // Time a complete draw through a GPU fence. The initial frame includes
        // shader compilation and lazy uploads. Keep both out of the mean.
        const begin = sdl.SDL_GetTicksNS();
        for (0..shot.frames) |_| {
            try self.draw(true);
            if (!sdl.SDL_WaitForGPUIdle(self.renderer.device)) return error.FrameWaitFailed;
        }
        const end = sdl.SDL_GetTicksNS();
        const after = try self.world.digest(a);
        if (!std.mem.eql(u8, &before, &after)) return error.DrawingChangedSimulation;
        const repeat = try a.alloc(u8, pixels.len);
        defer a.free(repeat);
        try self.renderer.readback(repeat);
        if (!std.mem.eql(u8, pixels, repeat)) return error.PausedPoseChanged;
        if (strict and self.models.?.failures != 0) return error.ModelLoadFailed;
        const bytes = try @import("presentation/platform/snapshot.zig").encode(a, self.width, self.height, pixels);
        defer a.free(bytes);
        try @import("saves/save.zig").create(.cwd(), io, shot.output.?, bytes);
        const load_ms = @as(f64, @floatFromInt(loaded - start_ns)) / 1e6;
        const draw_ms = @as(f64, @floatFromInt(end - begin)) / 1e6 / @as(f64, @floatFromInt(shot.frames));
        const p = self.orbit;
        var sun_buf: [32]u8 = undefined;
        const sun = if (shot.light_time) |v| try std.fmt.bufPrint(&sun_buf, "{d:.5}", .{v}) else "scene";
        std.debug.print("SHOT tick={d} size={d}x{d} camera={d:.3},{d:.3},{d:.3},{d:.3},{d:.3},{d:.3} fov_deg={d:.3} light_time={s} first_ms={d:.1} frame_ms={d:.1} frames={d} path={s}\n", .{
            self.world.time.tick, self.width, self.height, p.target[0], p.target[1], p.target[2], p.distance, p.yaw, p.pitch, p.vertical_fov, sun, load_ms, draw_ms, shot.frames, shot.output.?,
        });
    }

    pub fn screen(self: *Scene, shot: Shot, name: []const u8) !void {
        const alloc = self.mesh.allocator;
        const pixels = try alloc.alloc(u8, @as(usize, self.width) * self.height * 4);
        defer alloc.free(pixels);
        try self.renderer.readback(pixels);
        if (distinct(pixels) < 40) return error.RenderCheckFailed;
        if (shot.output) |prefix| {
            const png = try @import("presentation/platform/snapshot.zig").encode(alloc, self.width, self.height, pixels);
            defer alloc.free(png);
            const path = try std.fmt.allocPrint(alloc, "{s}-{s}.png", .{ prefix, name });
            defer alloc.free(path);
            try @import("saves/save.zig").create(.cwd(), self.io, path, png);
        }
    }

    // Headless rendering exercises actual hit targets, loads each authored
    // island once and verifies that a playtest cannot replace Continue.
    fn challengeTest(self: *Scene, init: std.process.Init, opts: Options) !void {
        const shot = opts.shot;
        const l = &self.lobby;
        const original = if (l.latest) |save| save.id else 0;
        const saved = self.ui.awards;
        for (@import("game/missions/scenario.zig").list, 0..) |def, index| {
            const id = def.id;
            try l.draw(self, 0);
            try self.pressButton(.{ .challenge = .{ .browse = .missions } });
            try l.draw(self, 0);
            if (index == 0) try self.screen(shot, "missions");
            try self.pressTitleItem(.{ .challenge = .{ .launch = .{ .id = id } } });
            try self.enter(init, opts);
            if (self.world.scenario.id != id or self.world.scenario.status != .ready) return error.WrongScenario;
            try self.draw(true);
            if (index == 0) try self.screen(shot, "brief-mission");
            try self.pressButton(.{ .challenge = .begin });
            if (self.world.scenario.status != .running) return error.BeginFailed;
            files.save(self, .quick, null, "") catch |err| if (err != error.ScenarioSaveDisabled) return err;
            if (played.active(self.world)) {
                try self.world.submit(.{ .scenario = .{ .input = .{ .forward = 1, .ticks = 6, .yaw = self.world.scenario.input.yaw } } });
                _ = try self.keyboard(sdl.SDLK_V);
                if (!self.world.scenario.first) return error.CouldNotUseAnimal;
                try self.draw(true);
                _ = try self.keyboard(sdl.SDLK_V);
            } else {
                _ = try self.keyboard(sdl.SDLK_2);
                if (self.ui.survival.held != .timber) return error.MissingMissionAxe;
                _ = try self.keyboard(sdl.SDLK_1);
                if (self.ui.survival.held != .rifle) return error.MissingMissionRifle;
                if (id == .stray) {
                    _ = try self.keyboard(sdl.SDLK_4);
                    if (self.ui.survival.held != .darts or self.world.scenario.attempts != 4) return error.MissingMissionDarts;
                    _ = try self.keyboard(sdl.SDLK_E);
                    try self.draw(true);
                    try self.screen(shot, "kit");
                    _ = try self.keyboard(sdl.SDLK_E);
                }
            }
            for (0..8) |_| try self.world.step();
            if (self.world.scenario.elapsed != 8) return error.ClockFailed;
            try self.draw(true);
            try self.screen(shot, @tagName(id));
            if (id == .rex) {
                @import("game/missions/scenario.zig").finish(self.world, .animal_died);
                try self.draw(true);
                try self.screen(shot, "failed");
                try self.pressButton(.{ .challenge = .retry });
                try self.leave();
                try self.enter(init, opts);
                if (self.world.scenario.id != id or self.world.scenario.status != .ready or self.world.time.tick != 0) return error.BadRetry;
            }
            try files.save(self, .exit, null, "");
            try self.leave();
            if ((if (l.latest) |save| save.id else 0) != original) return error.MissionWrotePark;
        }
        try l.draw(self, 0);
        try self.pressButton(.{ .challenge = .{ .browse = .missions } });
        try l.draw(self, 0);
        try self.pressTitleItem(.{ .challenge = .{ .browse = .achievements } });
        try l.draw(self, 0);
        try self.screen(shot, "achievements");
        try self.pressTitleItem(.{ .challenge = .{ .browse = .developer } });
        try l.draw(self, 0);
        try self.screen(shot, "developer");
        try self.pressTitleItem(.{ .challenge = .{ .launch = .{ .id = .summit, .edit = true } } });
        try self.enter(init, opts);
        try self.draw(true);
        try self.screen(shot, "editor");
        try self.pressButton(.{ .editor = .save_play });
        if (!self.world.scenario.practice or self.world.scenario.status != .ready) return error.DevSaveFailed;
        try self.draw(true);
        try self.pressButton(.{ .challenge = .begin });
        try self.world.step();
        @import("game/missions/scenario.zig").finish(self.world, .none);
        try self.draw(true);
        try self.screen(shot, "practice");
        try self.leave();
        const fresh = try @import("game/progression/achievements.zig").State.load(init.gpa, init.io, self.profile.?);
        if (!std.meta.eql(fresh, saved)) return error.AwardFromPractice;
        try l.draw(self, 0);
        try self.pressButton(.{ .challenge = .{ .browse = .missions } });
        try l.draw(self, 0);
        try self.pressTitleItem(.{ .challenge = .{ .browse = .developer } });
        try l.draw(self, 0);
        try self.pressTitleItem(.{ .challenge = .{ .launch = .{ .id = .summit, .custom = true } } });
        try self.enter(init, opts);
        if (!self.world.scenario.practice or self.world.scenario.status != .ready) return error.DevLoadFailed;
        try self.leave();
        try l.draw(self, 0);
        try self.pressButton(.{ .challenge = .{ .browse = .missions } });
        try l.draw(self, 0);
        try self.pressTitleItem(.{ .challenge = .{ .browse = .developer } });
        try l.draw(self, 0);
        try self.pressTitleItem(.{ .challenge = .{ .design = .{ .select = .{ .id = .summit } } } });
        try l.draw(self, 0);
        try self.pressButton(.{ .challenge = .{ .design = .{ .field = .title } } });
        self.ui.challenge.insert("Summit practice");
        try l.draw(self, 0);
        try self.screen(shot, "design");
        try self.pressButton(.{ .challenge = .{ .design = .{ .tab = .data } } });
        try l.draw(self, 0);
        try self.pressButton(.{ .challenge = .{ .design = .{ .section = .mission } } });
        try l.draw(self, 0);
        try self.screen(shot, "design-data");
        const form = &self.ui.challenge.form;
        const at = std.mem.find(u8, form.buffer[0..form.used], "30") orelse return error.MissingMissionData;
        form.cursor = at + 2;
        _ = self.ui.challenge.editKey(sdl.SDLK_BACKSPACE);
        self.ui.challenge.insert("5");
        try self.pressButton(.{ .challenge = .{ .design = .apply } });
        if (form.dirty or form.draft.spec.extra.options.?.summit_least != 35) return error.MissionDataFailed;
        try l.draw(self, 0);
        try self.pressButton(.{ .challenge = .{ .design = .copy } });
        try l.draw(self, 0);
        try self.screen(shot, "variants");
        try self.pressTitleItem(.{ .challenge = .{ .launch = .{ .id = .summit, .custom = true, .variant = 1 } } });
        try self.enter(init, opts);
        const practice = &self.world.scenario;
        if (!practice.practice or practice.variant != 1 or practice.options().summit_least != 35 or !std.mem.eql(u8, practice.definition().title, "Summit practice")) return error.DevCopyFailed;
        try self.leave();
        try l.draw(self, 0);
        try self.pressButton(.{ .challenge = .{ .browse = .missions } });
        try l.draw(self, 0);
        try self.pressTitleItem(.{ .challenge = .{ .browse = .developer } });
        try l.draw(self, 0);
        try self.pressTitleItem(.{ .challenge = .{ .design = .{ .select = .{ .id = .summit, .variant = 1 } } } });
        try l.draw(self, 0);
        try self.pressButton(.{ .challenge = .{ .design = .revert } });
        try l.draw(self, 0);
        try self.pressButton(.{ .challenge = .{ .design = .confirm } });
        if (self.ui.challenge.library.find(.{ .id = .summit, .variant = 1 }) != null or self.ui.challenge.library.find(.{ .id = .summit }) == null) return error.DevDeleteFailed;
        std.debug.print("PASS five missions, playable animal views, retry, edited summit, practice copies and record boundaries\n", .{});
    }

    fn titleTest(self: *Scene, init: std.process.Init, opts: Options) !void {
        const shot = opts.shot;
        const l = &self.lobby;
        if (l.latest != null) return error.ExpectedCleanProfile;
        l.clock.reset(0, 7);
        try title.loadingAt(self, 1450 * std.time.ns_per_ms, 0.4, "Painting textures");
        try self.screen(shot, "opening");
        try title.loadingAt(self, 8 * std.time.ns_per_s, 0.65, "Rebuilding the park");
        try self.screen(shot, "next-tip");
        try title.loadingAt(self, 15 * std.time.ns_per_s, 0.92, "Laying the turf");
        try self.screen(shot, "fact");
        if (init.environ_map.get("PARK_TEST_HUGE") != null) {
            l.pending = .{ .fresh = .{ .seed = 142731, .size = 384 } };
            try self.enter(init, opts);
            if (self.world.input.seed != 142731 or self.session.summary().cells != 384) return error.WrongIsland;
            for (0..3) |_| try self.draw(true);
            try self.screen(shot, "huge");
            if (l.clock.frames < 6 or l.clock.first_world != 0) return error.LoadingFailed;
            std.debug.print("PASS huge island survey and first three frames\n", .{});
            return;
        }
        try l.draw(self, 0);
        try self.screen(shot, "title");
        if (self.models != null) {
            const first = l.exhibit.index;
            try self.titleAction(.next);
            l.turn(12);
            try l.draw(self, 0.05);
            if (l.exhibit.index == first) return error.ExhibitFailed;
        }
        try self.pressButton(.{ .title = .settings });
        try l.draw(self, 0);
        try self.pressButton(.{ .page = .sound });
        try l.draw(self, 0);
        try self.pressButton(.{ .volume = .{ .which = .master, .value = 65 } });
        try l.draw(self, 0);
        try self.pressButton(.{ .menu_action = .{ .open = .music } });
        try l.draw(self, 0);
        try self.pressButton(.{ .sound = .music });
        try l.draw(self, 0);
        try self.screen(shot, "sound");
        const saved_prefs = try @import("ui/management/preferences.zig").Preferences.load(self.io, self.profile.?);
        if (saved_prefs.audio.vol_master != 65 or !saved_prefs.audio.music) return error.SoundPreferenceFailed;
        try self.pressButton(.close);
        try l.draw(self, 0);
        try self.pressButton(.{ .title = .credits });
        try l.draw(self, 0);
        try self.screen(shot, "credits");
        try self.pressButton(.{ .credit = .back });
        try l.draw(self, 0);
        try self.pressButton(.{ .title = .new });
        try l.draw(self, 0);
        try self.pressButton(.{ .island = .sizes });
        try l.draw(self, 0);
        try self.pressButton(.{ .island = .{ .size = 128 } });
        try l.draw(self, 0);
        try self.pressButton(.{ .island = .edit });
        const prior_seed = l.picker.seed;
        _ = try self.keyboard(sdl.SDLK_BACKSPACE);
        _ = try self.keyboard(sdl.SDLK_RETURN);
        if (l.picker.seed != prior_seed or l.picker.editing or l.picker.selected or l.pending != null) return error.InvalidSeedFocus;
        try l.draw(self, 0);
        try self.pressButton(.{ .island = .edit });
        l.picker.typeSeed("18446744073709551616");
        _ = try self.keyboard(sdl.SDLK_RETURN);
        if (!l.picker.overflow or !l.picker.editing or l.pending != null) return error.InvalidSeedRange;
        try l.draw(self, 0);
        try self.screen(shot, "seed-limit");
        try self.pressButton(.{ .island = .edit });
        l.picker.typeSeed("12345");
        _ = try self.keyboard(sdl.SDLK_RETURN);
        try l.draw(self, 0);
        while (l.picker.worker != null) {
            sdl.SDL_Delay(5);
            try l.draw(self, 0);
        }
        try self.screen(shot, "island");
        try self.pressButton(.{ .island = .start });
        try self.enter(init, opts);
        if (self.world.input.seed != 12345 or self.session.summary().cells != 128) return error.WrongIsland;
        if (self.world.progress.mode != .park or self.world.research == null) return error.ExpectedNormalPark;
        try self.draw(true);
        try self.screen(shot, "welcome");
        _ = try self.keyboard(sdl.SDLK_F5);
        if (!self.ui.welcome or self.ui.browser.current != 0) return error.InputBehindWelcome;
        try self.pressButton(.{ .welcome = .park });
        if (self.ui.welcome or self.editor.active or self.world.time.tick != @import("world/island.zig").openingTick(&self.world.catalog.?)) return error.UnexpectedFirstTool;
        if (opts.play_test) return @import("tests/park_play_test.zig").run(self, init, opts);
        // The example schedule is relative to the start of play.
        const fixture = try std.json.parseFromSlice([]@import("game/simulation/command.zig").Request, init.gpa, @import("content").file("examples/park.json"), .{});
        defer fixture.deinit();
        for (fixture.value) |*order| order.tick += self.world.time.tick;
        try self.world.commands.schedule(init.gpa, self.world.time.tick, fixture.value);
        for (0..1100) |_| {
            try self.world.step();
            while (self.world.events.pop()) |ev| {
                if (ev.kind == .rejected or ev.kind == .hatch_failed) return error.StarterFailed;
            }
        }
        if (self.world.research.?.r.digs[0] == null) return error.DigMissing;
        self.ui.remaining = 0;
        try self.load();
        self.orbit = Orbit.home(self.world, self.orbit.extent);
        try self.draw(true);
        const preview = [_]struct { hud.Action, []const u8 }{
            .{ .paleo, "species" },
            .{ .{ .dev = .{ .tab = .studies } }, "studies" },
            .{ .{ .dev = .{ .tab = .sites } }, "sites" },
            .{ .{ .dev = .{ .tab = .advice } }, "paula" },
            .{ .engineering, "engineering" },
            .{ .goals, "goals" },
            .{ .dinosaurs, "dinosaurs" },
            .{ .marketing, "marketing" },
            .{ .advice, "manager" },
        };
        for (preview) |step| {
            try self.pressButton(step[0]);
            try self.draw(true);
            try self.screen(shot, step[1]);
        }
        try self.pressButton(.{ .counsel = .field });
        if (!self.asking()) return error.QuestionField;
        typing.insert(&self.ui.counsel, "How do I hatch a dinosaur?");
        _ = try self.keyboard(sdl.SDLK_RETURN);
        if (self.world.advisers.replies[0] == null) return error.AdviceFailed;
        try self.draw(true);
        try self.screen(shot, "answer");
        try self.pressButton(.close);
        try self.draw(true);
        const summary = self.session.summary();
        const workers = self.world.population.?.registry.count(.staff);
        if (!self.world.buildings.open or summary.animals == 0 or workers == 0) return error.StarterFailed;
        // The staffed park inherits the same shipping prices as a new island.
        if (self.world.economy.?.prices.modified()) return error.StarterPriceOverride;
        try self.pressButton(.{ .key = 'f' });
        try self.draw(true);
        if (self.finances == null) return error.FinanceFailed;
        try self.screen(shot, "books");
        try self.pressButton(.close);
        try self.draw(true);
        try self.pressButton(.menu);
        try self.draw(true);
        try self.pressButton(.{ .file = .save });
        try self.draw(true);
        try self.pressButton(.close);
        self.ui.remaining = 0;
        self.ui.mouse = .{ -1, -1 };
        try self.draw(true);
        try self.screen(shot, "before");
        const before = try self.world.digest(init.gpa);
        const saved_tick = self.world.time.tick;
        const saved_cash = self.world.economy.?.cash;
        const id = self.ui.browser.current;
        if (id == 0) return error.SaveFailed;
        try self.pressButton(.menu);
        try self.draw(true);
        try self.pressButton(.{ .menu_action = .confirm_quit });
        try self.draw(true);
        try self.pressButton(.to_title);
        if (!self.returning) return error.UnexpectedQuit;
        try files.save(self, .exit, null, "");
        try self.leave();
        if (l.latest == null or l.latest.?.kind != .auto) return error.SaveFailed;
        try l.draw(self, 0);
        try self.screen(shot, "continue");
        try self.pressButton(.{ .title = .resume_park });
        try self.enter(init, opts);
        try self.draw(true);
        try self.screen(shot, "after");
        const after = try self.world.digest(init.gpa);
        if (!std.mem.eql(u8, &before, &after) or self.ui.browser.current != id) return error.ContinueFailed;
        try self.leave();
        try l.draw(self, 0);
        try self.pressButton(.{ .file = .open });
        try l.draw(self, 0);
        if (self.ui.browser.rows.len != 2 or self.ui.browser.rows[1].id != id) return error.SaveFailed;
        try self.pressButton(.{ .file = .{ .load = 1 } });
        try self.enter(init, opts);
        const chosen = try self.world.digest(init.gpa);
        if (!std.mem.eql(u8, &before, &chosen)) return error.LoadFailed;
        try self.draw(true);
        try self.pressButton(.dinosaurs);
        try self.draw(true);
        const ix = @import("ui/management/development.zig").nameOf(self.world.catalog.?.data().species, "edmontosaurus").?;
        for (0..2) |_| {
            try self.pressButton(.{ .dev = .{ .incubate = ix } });
            try self.draw(true);
        }
        for (0..@import("game/buildings/building_records.zig").incubation(self.world.catalog.?.data())) |_| try self.world.step();
        if (self.world.buildings.waiting[ix] != 2) return error.IncubationFailed;
        try self.draw(true);
        const offer = hud.Action{ .dev = .{ .sell = .{ .baby = ix } } };
        try self.pressButton(offer);
        try self.draw(true);
        if (self.world.buildings.waiting[ix] != 2) return error.UnconfirmedSale;
        try self.pressButton(offer);
        try self.draw(true);
        if (self.world.buildings.waiting[ix] != 1) return error.ConfirmedSaleFailed;
        try self.screen(shot, "waiting");
        try self.pressButton(.{ .dev = .{ .place = ix } });
        const unit: f32 = @floatCast(park.world.get().map.cellSize());
        self.cursor = .{ 59.5 * unit, 0, 40.5 * unit };
        self.applyBrush();
        if (self.world.buildings.waiting[ix] != 0 or self.ui.panel != .dinosaurs or self.editor.active) return error.ReleaseFailed;
        try self.draw(true);
        try self.screen(shot, "released");
        self.overviewMode();
        self.orbit.target = .{ 64.5 * unit, 2, 17.5 * unit };
        self.orbit.yaw = std.math.pi;
        self.orbit.pitch = 0.83;
        self.orbit.distance = 27;
        try self.draw(true);
        try self.pressButton(.walk);
        self.ui.mouse = .{ 0.5 * @as(f32, @floatFromInt(self.width)) / self.ui.scale, 0.5 * @as(f32, @floatFromInt(self.height)) / self.ui.scale };
        try self.draw(true);
        try self.screen(shot, "walk-here");
        const spot = self.terrainPoint() orelse return error.NoMarker;
        if (!self.pressedWalk(sdl.SDL_BUTTON_LEFT, 0) or !self.world.owner.active() or @abs(self.world.owner.z - spot[2]) > 0.01) return error.WalkPickFailed;
        try owner.steer(self.world, .{ .forward = 1, .ticks = 7, .yaw = 0 });
        for (0..7) |_| try self.world.step();
        try self.draw(true);
        if (self.world.owner.walked < 2.5) return error.WalkFailed;
        try self.screen(shot, "walking");
        _ = try self.keyboard(sdl.SDLK_V);
        try self.draw(true);
        if (!self.world.owner.first or self.orbit.distance != 0) return error.FirstPersonFailed;
        try self.screen(shot, "first");
        _ = try self.keyboard(sdl.SDLK_TAB);
        if (self.world.owner.active() or self.orbit.distance < 20) return error.CouldNotLeave;
        std.debug.print("PASS walk pick, steps, first-person, return to map\n", .{});
        // Exercise the real door, dialogue, an interrupted conversation and
        // the way back outside. The placement is on the path south of HQ.
        const outside = 12.5 * unit;
        if (!self.issueOwner(.{ .place = .{ .x = 55.5 * unit, .z = outside, .yaw = std.math.pi } })) return error.NoDoor;
        _ = try self.keyboard(sdl.SDLK_F);
        if (self.world.owner.mode != .room) {
            if (@import("game/player/interaction.zig").target(self.world)) |t| std.debug.print("Door pick reached {s} ({s})\n", .{ @tagName(t.kind), t.label });
            return error.EnterFailed;
        }
        try self.draw(true);
        try self.screen(shot, "office");
        _ = try self.keyboard(sdl.SDLK_F);
        if (self.world.owner.talks == 0) return error.NoDesk;
        if (@import("game/missions/story.zig").loaded()) {
            if (self.world.story.talk == null) return error.NoConversation;
            try self.draw(true);
            try self.screen(shot, "meeting");
            const at_desk = try self.world.digest(init.gpa);
            try files.save(self, .exit, null, "");
            try self.leave();
            try l.draw(self, 0);
            try self.pressButton(.{ .title = .resume_park });
            try self.enter(init, opts);
            const resumed = try self.world.digest(init.gpa);
            if (!std.mem.eql(u8, &at_desk, &resumed) or self.world.story.talk == null) return error.MeetingLost;
            if (@import("game/missions/story.zig").choices(self.world).len != 0) _ = try self.keyboard(sdl.SDLK_1);
            if (self.world.story.talk != null) _ = try self.keyboard(sdl.SDLK_ESCAPE);
        }
        try owner.steer(self.world, .{ .forward = 1, .ticks = 3, .yaw = 0, .running = true });
        for (0..3) |_| try self.world.step();
        _ = try self.keyboard(sdl.SDLK_F);
        if (self.world.owner.mode != .foot or @abs(self.world.owner.z - outside) > 0.01) return error.ExitFailed;
        _ = try self.keyboard(sdl.SDLK_TAB);
        std.debug.print("PASS walk into HQ, meet secretary, return to the same path\n", .{});
        const medals = try @import("game/progression/achievements.zig").State.load(init.gpa, init.io, self.profile.?);
        if (medals.earned(.hq) == 0 or medals.earned(.open) == 0 or medals.earned(.exhibit) == 0 or medals.earned(.edmontosaurus) == 0 or !std.meta.eql(medals, self.ui.awards)) return error.MissingAwards;
        std.debug.print("PASS title seed=12345 tick={d} guests={d} animals={d} staff={d} cash={d} before=continue=load {x}\n", .{ saved_tick, summary.guests, summary.animals, workers, saved_cash, &before });

        const prior_park = self.ui.browser.park;
        const original = try self.world.digest(init.gpa);
        const opening = self.world.economy.?.cash;
        try self.draw(true);
        try self.pressButton(.menu);
        try self.draw(true);
        try self.pressButton(.{ .page = .sandbox });
        try self.draw(true);
        try self.screen(shot, "sandbox-copy");
        try self.pressButton(.sandbox_copy);
        try self.draw(true);
        if (self.ui.browser.park == prior_park or self.world.research != null or self.world.progress.mode != .sandbox) return error.SandboxCopyFailed;
        try self.pressButton(.{ .grant = 10000 });
        try self.draw(true);
        try self.screen(shot, "sandbox-grants");
        if (self.world.economy.?.cash != opening + 10000) return error.WrongGrant;
        try self.pressButton(.{ .story = .summon });
        for (0..16) |_| try self.world.step();
        if (self.world.story.moby.age != 16 or self.world.story.moby.mode != .rage) return error.SandboxSummonFailed;
        try self.draw(true);
        try self.screen(shot, "moby");
        const copy = try self.world.digest(init.gpa);
        try files.save(self, .exit, null, "");
        try self.leave();
        try l.draw(self, 0);
        try self.pressButton(.{ .title = .resume_park });
        try self.enter(init, opts);
        if (!std.mem.eql(u8, &copy, &try self.world.digest(init.gpa)) or self.world.progress.mode != .sandbox) return error.SandboxLost;
        try self.leave();
        try l.draw(self, 0);
        try self.pressButton(.{ .file = .open });
        try l.draw(self, 0);
        for (self.ui.browser.rows, 0..) |*row, i| {
            if (row.park != prior_park or !std.mem.eql(u8, row.name(), "Park before sandbox")) continue;
            try self.pressButton(.{ .file = .{ .load = i } });
            break;
        } else return error.MissingOriginal;
        try self.enter(init, opts);
        if (!std.mem.eql(u8, &original, &try self.world.digest(init.gpa)) or self.world.research == null or self.world.progress.mode != .park or !std.meta.eql(medals, self.ui.awards)) return error.SandboxChangedOriginal;
        std.debug.print("PASS sandbox copy, grant and encounter isolated from original park and medals\n", .{});
        try self.leave();
        try l.draw(self, 0);
        try self.pressButton(.{ .title = .new });
        try l.draw(self, 0);
        try self.pressButton(.{ .island = .modes });
        try l.draw(self, 0);
        try self.pressButton(.{ .island = .{ .mode = .reserve } });
        try l.draw(self, 0);
        try self.pressButton(.{ .island = .edit });
        l.picker.typeSeed("1002");
        _ = try self.keyboard(sdl.SDLK_RETURN);
        try l.draw(self, 0);
        while (l.picker.worker != null) {
            sdl.SDL_Delay(5);
            try l.draw(self, 0);
        }
        try self.screen(shot, "wild-island");
        try self.pressButton(.{ .island = .start });
        try self.enter(init, opts);
        if (!self.ui.welcome or @import("game/wildlife/stock_birth.zig").census(&self.world.population.?.herd).dinosaurs != 0) return error.StartedBeforeChoice;
        try self.draw(true);
        try self.screen(shot, "wildarrival");
        try self.pressButton(.{ .welcome = .stock });
        const census = @import("game/wildlife/stock_birth.zig").census(&self.world.population.?.herd);
        if (!self.world.isReserve() or census.dinosaurs == 0 or census.stock == 0) return error.EmptyReserve;
        self.ui.remaining = 0;
        try self.draw(true);
        try self.pressButton(.census);
        try self.draw(true);
        try self.screen(shot, "reserve");
        try self.pressButton(.close);
        try self.draw(true);
        try self.pressButton(.{ .wild_tool = .herbivores });
        try self.draw(true);
        try self.pressButton(.{ .reserve = .{ .place = .goat } });
        try self.draw(true);
        try self.screen(shot, "wildlife");
        try self.pressButton(.menu);
        try self.draw(true);
        try self.screen(shot, "reserve-menu");
        if (self.ui.range.shelf != .herbivores) return error.LostReserveShelf;
        _ = try self.keyboard(sdl.SDLK_ESCAPE);
        self.overviewMode();
        _ = try self.keyboard(sdl.SDLK_TAB);
        _ = try self.keyboard(sdl.SDLK_TAB);
        if (!self.world.owner.active()) return error.ReserveWalkFailed;
        try self.draw(true);
        try self.screen(shot, "camp");
        _ = try self.keyboard(sdl.SDLK_E);
        if (self.ui.panel != .inventory) return error.CannotOpenPack;
        try self.draw(true);
        try self.screen(shot, "pack");
        _ = try self.keyboard(sdl.SDLK_ESCAPE);
        if (self.ui.panel != .none) return error.CannotClosePack;
        for (0..30) |_| try self.world.step();
        const wild = try self.world.digest(init.gpa);
        try files.save(self, .exit, null, "");
        try self.leave();
        try l.draw(self, 0);
        try self.pressButton(.{ .title = .resume_park });
        try self.enter(init, opts);
        if (!std.mem.eql(u8, &wild, &try self.world.digest(init.gpa))) return error.ReserveRestore;
        if (!std.meta.eql(medals, self.ui.awards)) return error.ReserveAwards;
        std.debug.print("PASS reserve {d} dinosaurs and {d} livestock, before=continue {x}\n", .{ census.dinosaurs, census.stock, &wild });

        // This check runs only in the title test's private profile. Exercise
        // a damaged payload with a valid header, including the visible list.
        const original_id = self.ui.browser.park;
        try self.world.step();
        try files.save(self, .exit, null, "");
        try self.leave();
        const last = l.latest orelse return error.MissingExitSlot;
        if (last.park != original_id or last.kind != .auto) return error.WrongExitSlot;
        {
            const f = try self.profile.?.openFile(self.io, &slots.filename(last.id), .{ .mode = .write_only });
            defer f.close(self.io);
            try f.writePositionalAll(self.io, &.{last.digest[31] ^ 1}, try f.length(self.io) - 1);
        }
        try l.refresh(.{ .dir = self.profile.?, .alloc = self.mesh.allocator, .io = self.io });
        if (l.latest) |next| if (next.id == last.id) return error.DamagedContinue;
        try l.draw(self, 0);
        try self.pressButton(.{ .file = .open });
        try l.draw(self, 0);
        try self.screen(shot, "load-list");
        var automatic: usize = 0;
        for (self.ui.browser.rows) |row| automatic += @intFromBool(row.kind == .auto or row.kind == .exit);
        if (automatic != 1) return error.ExtraAutosaves;
        std.debug.print("PASS leaving writes the one autosave and Continue skips it when damaged\n", .{});
    }

    // Reveal an offscreen row through the same inputs as the player.
    fn pressTitleItem(self: *Scene, action: hud.Action) !void {
        const ui = &self.ui;
        while (true) {
            for (ui.hits[0..ui.used]) |hit| {
                if (std.meta.eql(action, hit.action)) return self.pressButton(action);
            }
            if (action.challenge != .browse and ui.scroll < (ui.max_scroll orelse 0)) {
                ui.scrollBy(1);
            } else return error.MissingControl;
            try self.lobby.draw(self, 0);
        }
    }

    pub fn pressButton(self: *Scene, action: hud.Action) !void {
        for (self.ui.hits[0..self.ui.used]) |hit| {
            if (!std.meta.eql(action, hit.action)) continue;
            self.ui.mouse = .{ hit.rect.x + hit.rect.w / 2, hit.rect.y + hit.rect.h / 2 };
            self.ui.pressed = action;
            defer self.ui.pressed = null;
            const palette_click = action == .select or (action == .category and action.category != .inspect);
            const view = if (palette_click and !self.world.owner.active()) self.orbit.camera(1).mvp else null;
            if (!try self.click(sdl.SDL_BUTTON_LEFT) and action != .to_title and !self.returning) return error.UnexpectedQuit;
            if (view) |before| {
                if (!std.meta.eql(before, self.orbit.camera(1).mvp)) return error.ToolMovedCamera;
                if (action == .select and action.select.kind == .land and
                    (!self.editor.active or self.tools != null or self.editor.index != action.select.index)) return error.TerrainToolNotSelected;
            }
            return;
        }
        if (action == .island) std.debug.print("Missing island control {s}\n", .{@tagName(action.island)}) else std.debug.print("Missing control {s}\n", .{@tagName(action)});
        return error.MissingControl;
    }

    // Route each click through the actual frame's hit list and input handler.
    fn uiTest(self: *Scene, alloc: Allocator, shot: Shot) !void {
        if (self.world.catalog == null) return error.IslandRequired;
        var before = try self.world.digest(alloc);
        shot.apply(&self.orbit);
        var folder: [60]u8 = undefined;
        const unique = try std.fmt.bufPrint(&folder, ".park-test-{x}", .{std.Io.Timestamp.now(self.io, .real).toNanoseconds()});
        const cwd = std.Io.Dir.cwd();
        try cwd.createDir(self.io, unique, .default_dir);
        defer cwd.deleteTree(self.io, unique) catch {};
        self.profile = try cwd.openDir(self.io, unique, .{ .iterate = true });
        defer {
            self.profile.?.close(self.io);
            self.profile = null;
        }
        try self.profile.?.createDir(self.io, "exports", .default_dir);
        const export_folder = try self.profile.?.realPathFileAlloc(self.io, "exports", alloc);
        defer alloc.free(export_folder);
        self.export_folder = export_folder;
        defer self.export_folder = null;
        self.ui.browser.park = 1;
        const shown = self.ui.settings.minimap;
        _ = try self.keyboard(sdl.SDLK_M);
        if (shown == self.ui.settings.minimap) return error.MapShortcutFailed;
        _ = try self.keyboard(sdl.SDLK_M);
        for ([_]u32{ sdl.SDLK_F6, sdl.SDLK_F7, sdl.SDLK_F8 }) |hotkey| {
            _ = try self.keyboard(hotkey);
            _ = try self.keyboard(sdl.SDLK_TAB);
            if (self.ui.placing_owner or (self.finances != null) != (hotkey == sdl.SDLK_F6) or
                (self.roster != null) != (hotkey == sdl.SDLK_F7) or
                (self.inspector != null) != (hotkey == sdl.SDLK_F8)) return error.ReportShortcutFailed;
        }
        self.dismiss();
        // Inspect a real service with a price and an animal before opening
        // the management screens. Reading a row leaves the world alone.
        for (self.world.buildings.rows.items) |e| {
            const def = e.definition(self.world.catalog.?.data());
            if (def.items.len == 0) continue;
            self.ui.inspected = e.id;
            self.ui.panel = .inspection;
            try self.draw(true);
            try self.screen(shot, "service");
            self.overviewMode();
            break;
        }
        for (self.world.population.?.herd.kernel.d_live, 0..) |live, i| {
            if (live == 0 or self.world.population.?.herd.kernel.dinoRow(i).has(park.spatial.DEAD | park.spatial.CARRIED)) continue;
            const orbit = self.orbit;
            _ = try self.activate(.{ .animal = i });
            try self.draw(true);
            try self.screen(shot, "animal");
            self.overviewMode();
            self.orbit = orbit;
            break;
        }
        const Step = struct { action: hud.Action, name: []const u8 = "" };
        const steps = [_]Step{
            .{ .action = .block, .name = "park" },                            .{ .action = .report, .name = "report" },                   .{ .action = .close },                                    .{ .action = .jump },                                      .{ .action = .{ .category = .operations }, .name = "build" },
            .{ .action = .{ .select = .{ .kind = .building, .index = 1 } } }, .{ .action = .dinosaurs, .name = "herd" },                  .{ .action = .{ .category = .terrain }, .name = "land" }, .{ .action = .{ .category = .inspect } },                  .{ .action = .advice, .name = "advice" },
            .{ .action = .close },                                            .{ .action = .journal },                                    .{ .action = .close },                                    .{ .action = .feedback, .name = "feedback" },              .{ .action = .close },
            .{ .action = .{ .key = 'g' }, .name = "visitors" },               .{ .action = .close },                                      .{ .action = .{ .key = 'j' }, .name = "staff" },          .{ .action = .{ .key = 'j' } },                            .{ .action = .{ .key = 'f' }, .name = "finance" },
            .{ .action = .{ .account = .ledger }, .name = "ledger" },         .{ .action = .{ .account = .history }, .name = "history" }, .{ .action = .close },                                    .{ .action = .menu, .name = "pause" },                     .{ .action = .{ .page = .controls }, .name = "keys" },
            .{ .action = .{ .rebind = .pause } },                             .{ .action = .reset },                                      .{ .action = .{ .page = .settings } },                    .{ .action = .{ .page = .graphics }, .name = "graphics" }, .{ .action = .{ .quality = 0 } },
            .{ .action = .{ .render_scale = 4 } },                            .{ .action = .{ .msaa = 1 } },                              .{ .action = .glow },                                     .{ .action = .{ .model_detail = 1 } },                     .{ .action = .{ .shadow = 2 } },
            .{ .action = .{ .clutter = 2 } },                                 .{ .action = .{ .surface = 0 } },                           .{ .action = .{ .view_range = 1 } },                      .{ .action = .{ .night = 2 }, .name = "custom" },          .{ .action = .{ .quality = 3 } },
            .{ .action = .{ .quality = 1 } },                                 .{ .action = .{ .page = .settings } },                      .{ .action = .stats },                                    .{ .action = .{ .scale = 1.15 }, .name = "settings" },     .{ .action = .{ .page = .game } },
            .{ .action = .{ .file = .save_as }, .name = "save" },             .{ .action = .{ .file = .create } },                        .{ .action = .quicksave },                                .{ .action = .{ .file = .open }, .name = "load" },         .{ .action = .{ .file = .{ .export_save = 1 } } },
            .{ .action = .{ .file = .back } },                                .{ .action = .close },
        };
        for (steps) |step| {
            if (step.action == .menu) before = try self.world.digest(alloc);
            if (step.action == .quicksave) {
                // Quick save is ignored behind the Esc menu, as in 0.3.1.
                self.ui.menu = null;
                _ = try self.keyboard(sdl.SDLK_F5);
            } else if (step.action == .key and step.action.key == 'g') {
                _ = try self.keyboard(sdl.SDLK_F8);
                if (self.inspector == null) return error.VisitorsNotOpened;
            } else if (step.action != .block) {
                if (@import("ui/management/menu.zig").choiceFor(step.action)) |choice| {
                    try self.pressButton(.{ .menu_action = .{ .open = choice } });
                    try self.draw(true);
                }
                // On a small display the Operations shelf can fit just one
                // row. Scroll its real flyout to the requested tool first.
                if (step.action == .select) {
                    while (self.ui.scroll < (self.ui.max_scroll orelse 0)) {
                        for (self.ui.hits[0..self.ui.used]) |hit| {
                            if (std.meta.eql(step.action, hit.action)) break;
                        } else {
                            if (self.ui.scroll_area == null) return error.NoShelfScroll;
                            self.ui.scrollBy(1);
                            try self.draw(true);
                            continue;
                        }
                        break;
                    }
                }
                try self.pressButton(step.action);
            }
            if (step.action == .file and step.action.file == .save_as) {
                files.typeName(&self.ui.browser, "Fern Bayé");
                files.backspace(&self.ui.browser);
            }
            if (step.action == .file and step.action.file == .open) {
                const b = &self.ui.browser;
                if (b.rows.len != 2 or !std.mem.eql(u8, b.rows[1].name(), "Fern Bay")) return error.SaveFailed;
            }
            if (step.action == .file and step.action.file == .export_save) {
                var event: sdl.SDL_Event = undefined;
                if (sdl.SDL_PeepEvents(&event, 1, sdl.SDL_GETEVENT, sdl.SDL_EVENT_USER, sdl.SDL_EVENT_USER) != 1 or
                    event.user.code != @import("ui/management/save_dialog.zig").code) return error.NoExportResponse;
                try files.selectedFile(self, &event);
                const dir = try self.profile.?.openDir(self.io, "exports", .{ .iterate = true });
                defer dir.close(self.io);
                var it = dir.iterate();
                const file = try it.next(self.io) orelse return error.ExportFailed;
                if (!std.mem.eql(u8, file.name, "fern-bay.dinopark.save")) return error.WrongExportName;
                var path: [256]u8 = undefined;
                try files.importSave(self, try std.fmt.bufPrint(&path, "{s}/exports/{s}", .{ unique, file.name }));
                if (self.ui.browser.rows.len != 3) return error.ImportFailed;
            }
            if (step.action == .rebind) {
                _ = try self.keyboard(sdl.SDLK_Z);
                if (!self.ui.settings.shortcuts.hit(.pause, sdl.SDLK_Z)) return error.RemapFailed;
            }
            try self.draw(true);
            if (step.name.len == 0) continue;
            try self.screen(shot, step.name);
            if (step.action == .key and step.action.key == 'g' and self.world.visits.count() != 0) {
                const p = self.world.visits.parties.items[0];
                try self.pressButton(.{ .guests = .{ .select = .{ .party = p.id, .person = p.leader() } } });
                try self.draw(true);
                try self.screen(shot, "guest");
                try self.pressButton(.{ .guests = .thoughts });
                try self.draw(true);
                try self.screen(shot, "rating");
            }
        }
        const after = try self.world.digest(alloc);
        if (!std.mem.eql(u8, &before, &after)) return error.DrawingChangedSimulation;
        try self.world.step();
        _ = try self.keyboard(sdl.SDLK_F9);
        if (self.ui.browser.armed == null) return error.MissingConfirmation;
        _ = try self.keyboard(sdl.SDLK_F9);
        try self.draw(true);
        const restored = try self.world.digest(alloc);
        if (self.ui.browser.current == 0 or !std.mem.eql(u8, &before, &restored)) return error.QuickLoadFailed;
        std.debug.print("PASS interface {d} steps at {d}x{d}\n", .{ steps.len, self.width, self.height });
    }

    fn check(self: *Scene, alloc: Allocator) !void {
        const len = @as(usize, self.width) * self.height * 4;
        const a = try alloc.alloc(u8, len);
        defer alloc.free(a);
        const b = try alloc.alloc(u8, len);
        defer alloc.free(b);
        const initial = try self.world.digest(alloc);
        self.overlay = false;
        try self.draw(false);
        try self.renderer.readback(a);
        try self.draw(true);
        try self.renderer.readback(b);
        const residents_drawn = changed(a, b);
        const actor_triangles = self.mesh.vertices.items.len / 3 + if (self.models) |models| models.batch.triangles - models.actor_start else 0;
        if (self.models) |models| models.counts();
        const after = try self.world.digest(alloc);
        if (!std.mem.eql(u8, &initial, &after)) return error.DrawingChangedSimulation;
        _ = try self.key(sdl.SDLK_H);
        try self.draw(true);
        try self.renderer.readback(a);
        const overlay_drawn = changed(a, b);
        _ = try self.key(sdl.SDLK_H);
        _ = try self.key(sdl.SDLK_1);
        const tick = self.world.time.tick;
        const phase = self.world.time.phase;
        for (0..60) |i| try self.world.frame(sim.frameDuration(i, 60));
        if (self.world.time.tick != tick + 15 or self.world.time.phase != phase) return error.ClockMismatch;
        try self.draw(true);
        try self.renderer.readback(a);
        const motion = changed(a, b);
        _ = try self.key(sdl.SDLK_TAB);
        _ = try self.key(sdl.SDLK_H);
        try self.draw(true);
        try self.renderer.readback(a);
        _ = try self.key(sdl.SDLK_M);
        try self.draw(true);
        try self.renderer.readback(b);
        const camera = changed(a, b);
        const coverage = distinct(b);
        if (coverage < 40 or camera < len / 40 or overlay_drawn < 250) return error.RenderCheckFailed;
        if (self.world.visitors.kernel.table.used != 0 and (residents_drawn < 8 or motion < 4)) return error.NoResidentsDrawn;
        std.debug.print("PASS offscreen {d}x{d} tick={d} actor_triangles={d} resident_pixels={d} motion_pixels={d} hud_pixels={d} camera_pixels={d} colors={d}\n", .{
            self.width, self.height, self.world.time.tick, actor_triangles, residents_drawn, motion, overlay_drawn, camera, coverage,
        });
    }
};

fn signed(positive: bool, negative: bool) f32 {
    return @as(f32, @floatFromInt(@intFromBool(positive))) - @as(f32, @floatFromInt(@intFromBool(negative)));
}
fn changed(a: []const u8, b: []const u8) usize {
    var n: usize = 0;
    for (0..a.len / 4) |i| n += @intFromBool(!std.mem.eql(u8, a[4 * i ..][0..4], b[4 * i ..][0..4]));
    return n;
}
fn distinct(pixels: []const u8) usize {
    var colors = std.StaticBitSet(32768).empty;
    for (0..pixels.len / 4) |i| {
        const p = pixels[i * 4 ..];
        colors.set((@as(usize, p[0] >> 3) << 10) | (@as(usize, p[1] >> 3) << 5) | (p[2] >> 3));
    }
    return colors.count();
}

const LoadResult = enum { current, earlier };

test "save parity failed exit protects the autosave until another explicit choice" {
    try @import("tests/save_comparison_test.zig").blockedExit(startSession, LoadResult, Scene.saveOnExit);
}

test "save parity two parks from first Save As through Continue, export, import and damage recovery" {
    try @import("tests/save_comparison_test.zig").roundTrip(startSession, LoadResult, Scene.saveOnExit);
}

test "save parity Continue advertises the same intact visit it actually opens" {
    try @import("tests/save_comparison_test.zig").continueVisit(startSession, LoadResult);
}

fn startSession(init: std.process.Init, request: title.Request, profile: ?std.Io.Dir, identity: *Browser, result: *LoadResult) !Session {
    const should_resume = request == .slot or (request == .path and std.mem.eql(u8, request.path, "--continue"));
    if (profile) |dir| {
        const store = slots.Store{ .io = init.io, .alloc = init.gpa, .dir = dir };
        if (should_resume) {
            var unsupported = false;
            const rows = try store.browse(&unsupported);
            defer init.gpa.free(rows);
            for (rows) |row| {
                if (request == .slot and row.id != request.slot.id) continue;
                const bytes = store.read(if (request == .slot) request.slot else row) catch |err| {
                    if (request == .slot) return err;
                    result.* = .earlier;
                    continue;
                };
                const candidate = Session.init(init.gpa, bytes) catch |err| {
                    init.gpa.free(bytes);
                    park.world.shutdown();
                    if (request == .slot) return err;
                    result.* = .earlier;
                    continue;
                };
                identity.resumePark(store, row, rows);
                return candidate;
            }
            if (unsupported) return error.UnsupportedSlotVersion;
            return if (request == .slot) error.StaleSlot else error.NoUsableSaves;
        }
        identity.park = store.newId();
    } else if (should_resume) return error.ProfileUnavailable;
    if (request == .challenge) {
        const level = request.challenge;
        if (level.custom) return @import("ui/management/designs.zig").openVariant(init.gpa, profile orelse return error.ProfileUnavailable, init.io, level.id, level.edit, level.variant);
        var catalog = try @import("integration/catalog.zig").Catalog.defaults(init.gpa);
        defer catalog.deinit();
        const land = try @import("game/missions/scenario.zig").start(init.gpa, &catalog, level.id, level.edit);
        errdefer init.gpa.free(land.bytes);
        return .{ .source = land.bytes, .world = try sim.Simulation.init(try format.Capture.parse(land.bytes), init.gpa) };
    }
    if (request == .fresh) {
        const plan = request.fresh;
        var catalog = try @import("integration/catalog.zig").Catalog.defaults(init.gpa);
        defer catalog.deinit();
        const island = @import("world/island.zig");
        const start = if (plan.staffed) 0 else island.openingTick(&catalog);
        const land = try island.startAt(init.gpa, &catalog, plan.seed, plan.size, plan.mode, if (plan.mode == .reserve) .empty else .normal, start);
        errdefer init.gpa.free(land.bytes);
        // create already installed the map. The simulation borrows the remaining sections.
        return .{ .source = land.bytes, .world = try sim.Simulation.init(try format.Capture.parse(land.bytes), init.gpa) };
    }
    const bytes = try std.Io.Dir.cwd().readFileAlloc(init.io, request.path, init.gpa, .limited(format.max_bytes));
    errdefer init.gpa.free(bytes);
    return Session.init(init.gpa, bytes);
}

fn run(init: std.process.Init) !void {
    const platform = @import("presentation/platform/platform.zig");
    try platform.prepare(init);
    @import("integration/park_assets.zig").staff(init);
    defer @import("game/missions/story.zig").unload();
    @import("game/advisers/adviser_assets.zig").load(init);
    defer @import("game/advisers/advisers.zig").unload();
    const opts = try Options.parse(try init.minimal.args.toSlice(init.arena.allocator()));
    // Validate the whole list before loading the park or writing any files.
    const views: []const photos.View = if (opts.views) |path| blk: {
        const a = init.arena.allocator();
        const json = try std.Io.Dir.cwd().readFileAlloc(init.io, path, a, .limited(64 * 1024));
        const list = try photos.parseList(a, json, opts.shot, opts.quality orelse (@import("ui/management/preferences.zig").Preferences{}).quality);
        try std.Io.Dir.cwd().createDirPath(init.io, opts.shot.output.?);
        break :blk list;
    } else &.{};
    var profile: ?std.Io.Dir = null;
    if (opts.mode == .interactive) {
        if (platform.profile(init)) |folder| {
            profile = std.Io.Dir.cwd().createDirPathOpen(init.io, folder, .{ .open_options = .{ .iterate = true } }) catch null;
        } else |err| std.log.warn("Profile folder unavailable ({s})", .{@errorName(err)});
    }
    var folder: [64]u8 = undefined;
    var temporary: ?[]const u8 = null;
    if (opts.mode == .title_test) {
        const name = try std.fmt.bufPrint(&folder, ".park-title-{x}", .{std.Io.Timestamp.now(init.io, .real).toNanoseconds()});
        try std.Io.Dir.cwd().createDir(init.io, name, .default_dir);
        temporary = name;
    }
    defer if (temporary) |name| std.Io.Dir.cwd().deleteTree(init.io, name) catch {};
    if (temporary) |name| profile = try std.Io.Dir.cwd().openDir(init.io, name, .{ .iterate = true });
    defer if (profile) |dir| dir.close(init.io);
    defer park.world.shutdown();
    // Session storage is live only from a successful enter until leave.
    var session: Session = undefined;
    if (!sdl.SDL_Init(sdl.SDL_INIT_VIDEO)) return error.VideoFailed;
    defer sdl.SDL_Quit();
    const start = sdl.SDL_GetTicksNS();
    const width: u32 = switch (opts.mode) {
        .interactive, .benchmark, .shot, .shot_list, .ui_test, .title_test => opts.shot.width,
        else => 800,
    };
    const height: u32 = switch (opts.mode) {
        .interactive, .benchmark, .shot, .shot_list, .ui_test, .title_test => opts.shot.height,
        else => 450,
    };
    const flags = platform.window_flag | sdl.SDL_WINDOW_RESIZABLE | sdl.SDL_WINDOW_HIGH_PIXEL_DENSITY;
    // A hidden window can have no swapchain images. The window exercise
    // needs real presentation to verify a resize, even on a virtual display.
    const window = if (opts.mode != .interactive and opts.mode != .benchmark and opts.mode != .window_test) null else sdl.SDL_CreateWindow("Dinosaur Park", @intCast(width), @intCast(height), flags) orelse return error.WindowFailed;
    defer if (window) |w| sdl.SDL_DestroyWindow(w);
    var renderer = try gpu.Renderer.init(window, width, height);
    defer renderer.deinit();
    var scene = Scene{
        .io = init.io,
        .profile = profile,
        .world = &session.world,
        .session = &session,
        .window = window,
        .orbit = .{ .target = @splat(0), .distance = 12, .extent = 32 },
        .mesh = Mesh.init(init.gpa),
        .renderer = &renderer,
        .width = width,
        .height = height,
    };
    if (opts.inputbot) |source| scene.bot = try InputBot.parse(init.arena.allocator(), source);
    defer scene.mesh.deinit();
    defer scene.ui.map.deinit();
    defer files.close(&scene);
    defer scene.lobby.deinit(init.gpa);
    defer if (scene.active) session.deinit();
    scene.console.enabled = (opts.mode == .interactive or opts.mode == .window_test) and
        (if (init.environ_map.get("PARK_CONSOLE")) |flag| !std.mem.eql(u8, flag, "0") else @import("builtin").mode == .debug);
    const adapter = if (@hasDecl(sdl, "SDL_PROP_GPU_DEVICE_NAME_STRING"))
        std.mem.span(sdl.SDL_GetStringProperty(sdl.SDL_GetGPUDeviceProperties(renderer.device), sdl.SDL_PROP_GPU_DEVICE_NAME_STRING, "unknown"))
    else
        "unknown";
    scene.lobby.notices_path = init.environ_map.get("PARK_CREDITS") orelse "credits.txt";
    scene.lobby.starter = init.environ_map.get("PARK_STARTER");
    scene.lobby.showcase = init.environ_map.get("PARK_SHOWCASE");
    if (profile) |dir| {
        scene.ui.settings = @import("ui/management/preferences.zig").Preferences.loadForDevice(init.io, dir, if (opts.mode == .interactive) adapter else "") catch blk: {
            scene.ui.message("Could not read preferences. Using defaults.");
            break :blk .{};
        };
    } else if (opts.mode == .interactive) scene.ui.message("Profile unavailable. Saving disabled.");
    if (opts.mode == .interactive) {
        const audio_root = init.environ_map.get("PARK_AUDIO") orelse "assets";
        if (opts.mute) scene.audio.initText(init.gpa, init.io, audio_root) else scene.audio.init(init.gpa, init.io, audio_root);
    }
    defer scene.audio.deinit();
    defer scene.pinballRecord(false);
    if (opts.quality) |quality| scene.ui.settings.preset(quality);
    if (profile) |dir| {
        scene.records_active = true;
        scene.ui.awards = @import("game/progression/achievements.zig").State.load(init.gpa, init.io, dir) catch |err| blk: {
            scene.records_active = false;
            std.log.warn("Profile records are unreadable ({s}). Preserving the original file.", .{@errorName(err)});
            scene.ui.message("Achievement file unavailable. Records are read only.");
            break :blk .{};
        };
    }
    scene.ui.at_title = opts.file.len == 0;
    if (scene.ui.at_title or opts.mode == .interactive) {
        if (window) |w| _ = try scene.fitWindow(w);
        try title.stage(&renderer, &scene.mesh);
        scene.lobby.clock.reset(sdl.SDL_GetTicksNS(), scene.randomSeed());
        try title.loading(&scene, 0.08, "Painting textures");
    }
    if (!scene.ui.at_title) scene.lobby.pending = .{ .path = opts.file };
    const source = opts.models orelse init.environ_map.get("PARK_MODELS") orelse "none";
    const models = if (std.mem.eql(u8, source, "none")) null else Library.openWithProgress(init.gpa, init.io, source, &renderer, if (opts.mode == .interactive) &scene else null) catch |err| blk: {
        if (err == error.StartupClosed) return;
        if (err == error.StartupDisplayFailed or opts.mode == .shot_list) return err;
        std.log.warn("model pack {s} ({s}), using stand-ins", .{ source, @errorName(err) });
        break :blk null;
    };
    defer if (models) |lib| lib.deinit();
    scene.models = models;
    if (scene.console.enabled) {
        const quality = scene.ui.settings.quality;
        std.debug.print("[graphics] {s}  {s}  {d}x{d}\n", .{ adapter, if (scene.ui.settings.custom) "Custom" else @import("ui/management/preferences.zig").presets[quality], renderer.width, renderer.height });
    }
    if (scene.ui.at_title) {
        try scene.backToMenu();
        if (opts.challenges) return scene.challengeTest(init, opts);
        if (opts.mode == .title_test) return scene.titleTest(init, opts);
        const turns = scene.randomSeed() % @import("presentation/models.zig").Exhibit.count;
        for (0..turns) |_| scene.lobby.exhibit.cycle(true);
    }
    while (true) {
        if (scene.ui.at_title and !try scene.choose(window.?)) return;
        if (scene.bot) |*bot| bot.last = null;
        scene.enter(init, opts) catch |err| {
            if (!scene.ui.at_title) return err;
            files.report(&scene, err);
            try title.stage(&renderer, &scene.mesh);
            continue;
        };
        switch (opts.mode) {
            .title_test => unreachable,
            .interactive, .window_test => {
                // An autosave still writing finishes before the process ends.
                defer files.settle(&scene);
                while (true) {
                    scene.play(window.?, opts.mode) catch |play_error| {
                        // A failed frame must not replace a good autosave.
                        // Keep recovery independent and report the first error.
                        if (opts.save_exit and opts.mode == .interactive) {
                            files.save(&scene, .manual, null, "Recovered visit") catch |save_error|
                                std.log.err("Recovery save failed ({s})", .{@errorName(save_error)});
                        }
                        return play_error;
                    };
                    if (!opts.save_exit and !scene.returning) break;
                    if (scene.saveOnExit()) break;
                }
            },
            .benchmark => try @import("presentation/benchmark.zig").run(&scene, window.?, opts.benchmark, start),
            .check => try scene.check(init.gpa),
            .ui_test => try scene.uiTest(init.gpa, opts.shot),
            .shot => try scene.photograph(init.gpa, init.io, opts.shot, start, false),
            .shot_list => {
                const lib = models orelse return error.ModelsRequired;
                const home = scene.orbit;
                if (@hasDecl(sdl, "SDL_PROP_GPU_DEVICE_NAME_STRING")) {
                    const name = sdl.SDL_GetStringProperty(sdl.SDL_GetGPUDeviceProperties(renderer.device), sdl.SDL_PROP_GPU_DEVICE_NAME_STRING, "unknown");
                    std.debug.print("GPU {s}\n", .{name});
                }
                for (views, 0..) |view, index| {
                    const begin = if (index == 0) start else sdl.SDL_GetTicksNS();
                    scene.orbit = home;
                    const settings = &scene.ui.settings;
                    settings.preset(view.quality);
                    if (view.water) |value| settings.water = value;
                    if (view.surface) |value| settings.surface = value;
                    if (view.effects) |enabled| settings.effects = enabled;
                    settings.rematch();
                    if (view.advance_ticks == 0) {
                        lib.resetView();
                    } else {
                        for (0..view.advance_ticks) |_| try scene.world.step();
                        // An advancing shot continues the previous visit. Give
                        // indoor customers and staff the elapsed 1x interval
                        // once, independent of shader warmup and redraw count.
                        scene.room_elapsed = @floatCast(@as(f64, @floatFromInt(view.advance_ticks)) * @import("integration/clock.zig").TICK);
                    }
                    std.debug.print("CAPTURE {d}/{d} quality={s}\n", .{ index + 1, views.len, @import("ui/management/preferences.zig").presets[view.quality] });
                    try scene.photograph(init.gpa, init.io, view.shot, begin, true);
                }
            },
            .edit_test => try scene.editTest(init.gpa),
            .build_test => try scene.buildTest(init.gpa),
            .finance_test => try scene.financeTest(init.gpa),
            .visitors_test => try scene.visitorsTest(init.gpa),
            .staff_test => try scene.staffTest(init.gpa),
        }
        if (!scene.returning) {
            if (opts.save) |path| try scene.world.saveTo(init.gpa, init.io, path);
            break;
        }
        try scene.leave();
    }
}

pub fn main(init: std.process.Init) u8 {
    run(init) catch |err| {
        std.debug.print("park-view: {s}\n", .{@errorName(err)});
        if (err == error.InvalidArguments)
            std.debug.print("park-view [--title | --title-test | --play-test | --challenge-test] or [--benchmark | --ui-test | --shot | --shot-list | --check | --edit-test | --build-test | --finance-test | --visitors-test | --staff-test | --window-test] FILE|--continue [--save-on-exit] [--size WxH] [--threads N] [--save NEW_FILE] [--models PACK|none] [--quality low|medium|high|ultra]\n  --inputbot=SECONDS:EVENT[;SECONDS:EVENT...] replays keys and mouse in a window (title or saved game).\n  --benchmark accepts [--route showcase|overview|walk] [--speed 1|2|4] [--warmup S] [--seconds S] [--output NEW.csv]\n  --shot requires --output NEW.png [--hud] [--camera X,Y,Z,DIST,YAW,PITCH] [--fov DEG (5..120)] [--light-time DAY_FRACTION (0..1)] [--ticks N] [--size WxH] [--frames N]\n  --shot-list requires --views VIEWS.json --output DIRECTORY. Each view has a name and optional camera, fov, light_time, weather (cloud, rain, flash with light_time), quality, water, surface, effects, hud and advance_ticks (0..15).\n", .{});
        if (err == error.VideoFailed or err == error.WindowFailed) std.debug.print("{s}\n", .{sdl.SDL_GetError()});
        return 1;
    };
    return 0;
}

/// Milliseconds spent in each stage of `Scene.load`, for the PARK line.
const LoadClock = struct {
    last: u64,
    ms: [5]f64 = @splat(0),

    fn start() LoadClock {
        return .{ .last = sdl.SDL_GetTicksNS() };
    }
    fn lap(self: *LoadClock, stage: usize) void {
        const now = sdl.SDL_GetTicksNS();
        self.ms[stage] = @as(f64, @floatFromInt(now - self.last)) / std.time.ns_per_ms;
        self.last = now;
    }
};
