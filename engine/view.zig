//! SDL3 GPU client for the same standalone world used by the park CLI.
const std = @import("std");
const park = @import("park");
const sim = @import("simulation.zig");
const Editor = @import("viewer/edit.zig").Editor;
const Tools = @import("viewer/build_tools.zig").Tools;
const finance = @import("viewer/finance.zig");
const visits = @import("viewer/visits.zig");
const staff = @import("viewer/staff.zig");
const format = @import("format.zig");
const gpu = @import("viewer/gpu.zig");
const Library = @import("viewer/models.zig").Library;
const terrain = @import("viewer/terrain.zig");
const landmarks = @import("viewer/landmarks.zig");
const residents = @import("viewer/residents.zig");
const hud = @import("viewer/hud.zig");
const Mesh = @import("viewer/mesh.zig").Mesh;
const Orbit = @import("viewer/camera.zig").Orbit;
const sdl = gpu.sdl;
const Allocator = std.mem.Allocator;
const Shot = @import("viewer/shot.zig").Shot;
const Mode = enum { interactive, benchmark, check, shot, edit_test, build_test, finance_test, visitors_test, staff_test, window_test };

const Options = struct {
    file: []const u8,
    mode: Mode = .interactive,
    threads: usize = 1,
    save: ?[]const u8 = null,
    models: ?[]const u8 = null,
    shot: Shot = .{},

    fn parse(args: []const [:0]const u8) !Options {
        var opts: Options = .{ .file = undefined };
        var i: usize = 1;
        if (args.len < 2) return error.InvalidArguments;
        if (std.mem.eql(u8, args[i], "--check")) {
            opts.mode = .check;
        } else if (std.mem.eql(u8, args[i], "--benchmark")) {
            opts.mode = .benchmark;
        } else if (std.mem.eql(u8, args[i], "--shot")) {
            opts.mode = .shot;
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
        if (i >= args.len or std.mem.startsWith(u8, args[i], "--")) return error.InvalidArguments;
        opts.file = args[i];
        i += 1;
        while (i + 1 < args.len) : (i += 2) {
            if (std.mem.eql(u8, args[i], "--threads")) {
                opts.threads = std.fmt.parseInt(usize, args[i + 1], 10) catch return error.InvalidArguments;
                if (opts.threads == 0 or opts.threads > park.jobs.MOST) return error.InvalidThreadCount;
            } else if (std.mem.eql(u8, args[i], "--models") and opts.models == null) {
                opts.models = args[i + 1];
            } else if (std.mem.eql(u8, args[i], "--save") and opts.save == null) {
                opts.save = args[i + 1];
            } else if (opts.mode == .shot) {
                try opts.shot.option(args[i], args[i + 1]);
            } else return error.InvalidArguments;
        }
        if (i != args.len or (opts.mode == .shot and opts.shot.output == null)) return error.InvalidArguments;
        return opts;
    }
};

const Scene = struct {
    world: *sim.Simulation,
    orbit: Orbit,
    mesh: Mesh,
    renderer: *gpu.Renderer,
    models: ?*Library = null,
    overlay: bool = true,
    editor: Editor = .{},
    tools: ?Tools = null,
    finances: ?finance.Panel = null,
    inspector: ?visits.Inspector = null,
    roster: ?staff.Panel = null,
    graph_version: ?u64 = null,
    width: u32,
    height: u32,

    fn load(self: *Scene) !void {
        const m = &park.world.get().map;
        var land = Mesh.init(self.mesh.allocator);
        defer land.deinit();
        const n: usize = @intCast(m.n);
        // Reserve the real terrain and the typical scenery together. Avoid a
        // reallocating copy while uploading a dense forest.
        try land.reserve(3 * n * n + self.world.scenery.rows.len * 85);
        const rails = if (self.models) |models| try models.rebuild(&land, self.world) else true;
        const c = try terrain.addWithFences(&land, m, rails);
        if (self.models == null) {
            if (self.world.catalog != null)
                try landmarks.addPark(&land, self.world.scenery.rows)
            else
                try landmarks.add(&land, self.world.scenery.rows);
        }
        // Draw the sky after land (far depth) but before transparent models.
        for ([_][2]f32{ .{ -1, -1 }, .{ 3, -1 }, .{ -1, 3 } }) |xy| {
            try land.vertices.append(land.allocator, .{
                .pos = .{ xy[0], xy[1], 1 },
                .normal = @splat(0),
                .color = .{ 0, 0, 0, -2 },
            });
        }
        try self.renderer.uploadStatic(land.vertices.items);
        self.graph_version = self.world.input.graph_version;
        std.debug.print("PARK terrain={d} water={d} paths={d} roads={d} tracks={d} bridges={d} fences={d} gates={d} scenery={d} static_triangles={d}\n", .{
            c.cells, c.water, c.paths, c.roads, c.tracks, c.bridges, c.fences, c.gates, self.world.scenery.rows.len, land.vertices.items.len / 3,
        });
    }

    fn hudInfo(self: *Scene) hud.Info {
        const w = self.world;
        const p = &w.population.?;
        var info = hud.Info{ .tick = w.time.tick, .guests = w.visitors.kernel.table.used, .dinos = p.registry.count(.dinosaur), .paused = w.time.paused, .speed = w.time.speed, .following = null };
        if (self.orbit.follow) |i| {
            const d = p.herd.kernel.dinoRow(i);
            info.following = @intFromFloat(d.number);
            info.health = @floatCast(d.health);
            info.hunger = @floatCast(d.hunger);
            info.thirst = @floatCast(d.thirst);
        }
        info.can_build = w.catalog != null;
        if (w.economy) |*book| {
            info.cash = book.cash;
            if (self.finances) |*panel| {
                info.finances = panel.report(w.catalog.?.data(), book);
                return info;
            }
        }
        if (self.roster) |*panel| {
            info.roster = panel.report(w);
            return info;
        }
        if (self.inspector) |*panel| {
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
            const sel = self.editor.selection(&park.world.get().map, self.orbit.target);
            info.editing = sel;
            if (self.tools) |*tools| info.building = tools.preview(w.catalog.?.data(), sel.x, sel.z, &w.buildings);
        }
        return info;
    }

    fn observe(self: *Scene) void {
        const stream = &self.world.events;
        if (stream.dropped != 0) std.debug.print("Viewer missed {d} events\n", .{stream.dropped});
        while (stream.pop()) |event| {
            if (event.kind == .rejected) {
                std.debug.print("Command {d} at tick {d} failed with {s}\n", .{ event.id, event.tick, event.detail });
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
    }

    fn draw(self: *Scene, actors: bool) !void {
        self.observe();
        if (self.graph_version != self.world.input.graph_version) try self.load();
        self.mesh.clear();
        self.orbit.track(self.world);
        const info = self.hudInfo();
        if (info.roster) |report| {
            if (report.worker) |worker| self.roster.?.track(&self.orbit, worker);
        }
        if (info.visitors) |report| {
            if (report.guest) |guest| {
                self.inspector.?.track(&self.orbit, guest);
            }
        }
        const aspect = @as(f32, @floatFromInt(self.width)) / @as(f32, @floatFromInt(self.height));
        const camera = self.orbit.camera(aspect);
        if (self.models) |models| {
            const time = &self.world.time;
            try models.begin(camera, self.orbit.target, self.orbit.distance, (@as(f64, @floatFromInt(time.tick)) + time.alpha()) / 15);
        }
        if (actors) try residents.addWithModels(&self.mesh, self.world, self.models);
        if (self.overlay and actors) {
            if (info.visitors) |report| {
                if (report.guest) |guest| try guest.mark(&self.mesh);
            }
        }
        if (info.editing) |sel| {
            const map = &park.world.get().map;
            if (info.building) |preview| {
                try preview.draw(&self.mesh, map, sel.feedback == .rejected);
            } else try sel.draw(&self.mesh, map);
        }
        if (self.overlay) try hud.add(&self.mesh, self.width, self.height, info);
        try self.renderer.draw(self.mesh.vertices.items, camera);
    }

    fn toggleEditor(self: *Scene, construction: bool) void {
        if (construction and self.world.catalog == null) return;
        self.editor.active = !self.editor.active or construction != (self.tools != null);
        self.tools = null;
        if (self.editor.active) {
            if (construction) self.tools = Tools.init(self.world.catalog.?.data());
            self.overlay = true;
            self.orbit.distance = @min(32, self.orbit.distance);
            self.orbit.pitch = @max(0.9, self.orbit.pitch);
            self.editor.aim(&park.world.get().map, &self.orbit);
        }
    }

    fn refuse(self: *Scene, err: anyerror) void {
        self.editor.feedback = .{ .rejected = @errorName(err) };
        self.overlay = true;
    }

    fn applyBrush(self: *Scene) void {
        const m = &park.world.get().map;
        const sel = self.editor.selection(m, self.orbit.target);
        if (self.tools) |*tools| {
            const submitted = tools.apply(self.world, sel.x, sel.z) catch |err| return self.refuse(err);
            if (!submitted) {
                self.editor.feedback = .ready;
                return;
            }
        } else {
            const action = sel.action();
            self.world.submit(.{ .edit = &.{action} }) catch |err| return self.refuse(err);
        }
        self.editor.aim(m, &self.orbit);
        self.editor.feedback = .applied;
    }

    /// The finance sheet temporarily covers the cursor. Keep its selection
    /// and any held building intact when the player returns to the island.
    fn financeKey(self: *Scene, code: u32) bool {
        const w = self.world;
        if (w.economy == null) return false;
        if (code == sdl.SDLK_F) {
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
        self.roster = staff.Panel.init(&self.orbit, w.ops.actors.items);
        self.overlay = true;
        return true;
    }

    fn key(self: *Scene, code: u32) !bool {
        const w = self.world;
        if (self.financeKey(code) or self.staffKey(code) or self.guestKey(code)) return true;
        switch (code) {
            sdl.SDLK_ESCAPE => if (self.tools) |*tools| {
                if (tools.door != null or tools.selected != null) {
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
                const sel = self.editor.selection(&park.world.get().map, self.orbit.target);
                self.editor.feedback = .ready;
                tools.pick(&w.buildings, w.catalog.?.data(), sel.x, sel.z, code == sdl.SDLK_X) catch |err| self.refuse(err);
            },
            sdl.SDLK_O => if (self.tools) |*tools| {
                tools.due = null;
                self.editor.feedback = .applied;
                w.submit(.{ .open = !w.buildings.open }) catch |err| self.refuse(err);
            },
            sdl.SDLK_L => if (self.editor.active) self.editor.landing(&park.world.get().map, &self.orbit),
            sdl.SDLK_RETURN, sdl.SDLK_KP_ENTER => if (self.editor.active) self.applyBrush(),
            sdl.SDLK_HOME, sdl.SDLK_M => {
                if (code == sdl.SDLK_HOME) self.orbit = Orbit.home(w, self.orbit.extent) else self.orbit.overview();
                if (self.editor.active) self.editor.aim(&park.world.get().map, &self.orbit);
            },
            sdl.SDLK_H => self.overlay = !self.overlay,
            else => {},
        }
        return true;
    }

    fn move(self: *Scene, dx: f32, dz: f32) void {
        if (self.inspector != null or self.roster != null or (dx == 0 and dz == 0)) return;
        self.orbit.pan(dx, dz);
        if (self.editor.active) return self.editor.aim(&park.world.get().map, &self.orbit);
        const target = &self.orbit.target;
        const m = &park.world.get().map;
        target[1] = @floatCast(@max(m.water_level, m.groundY(target[0], target[2])) + 1.4);
    }

    fn events(self: *Scene, seconds: f32) !bool {
        var ev: sdl.SDL_Event = undefined;
        while (sdl.SDL_PollEvent(&ev)) {
            switch (ev.type) {
                sdl.SDL_EVENT_QUIT, sdl.SDL_EVENT_WINDOW_CLOSE_REQUESTED => return false,
                sdl.SDL_EVENT_KEY_DOWN => if (!ev.key.repeat and !try self.key(ev.key.key)) return false,
                sdl.SDL_EVENT_MOUSE_WHEEL => if (self.finances == null) self.orbit.zoom(ev.wheel.y * @as(f32, if (ev.wheel.direction == sdl.SDL_MOUSEWHEEL_FLIPPED) -0.12 else 0.12)),
                sdl.SDL_EVENT_MOUSE_MOTION => if (self.finances == null) {
                    if (ev.motion.state & sdl.SDL_BUTTON_RMASK != 0) {
                        self.orbit.turn(-ev.motion.xrel * 0.006, ev.motion.yrel * 0.005);
                    } else if (ev.motion.state & sdl.SDL_BUTTON_LMASK != 0) {
                        const scale = 1.0 / @as(f32, @floatFromInt(self.height));
                        self.move(-ev.motion.xrel * scale, -ev.motion.yrel * scale);
                    }
                },
                else => {},
            }
        }
        if (self.finances != null) return true;
        const keys = sdl.SDL_GetKeyboardState(null);
        const dx = signed(keys[sdl.SDL_SCANCODE_D] or keys[sdl.SDL_SCANCODE_RIGHT], keys[sdl.SDL_SCANCODE_A] or keys[sdl.SDL_SCANCODE_LEFT]);
        const dz = signed(keys[sdl.SDL_SCANCODE_S] or keys[sdl.SDL_SCANCODE_DOWN], keys[sdl.SDL_SCANCODE_W] or keys[sdl.SDL_SCANCODE_UP]);
        self.move(dx * seconds * 0.68, dz * seconds * 0.68);
        self.orbit.turn(signed(keys[sdl.SDL_SCANCODE_E], keys[sdl.SDL_SCANCODE_Q]) * seconds * 1.45, 0);
        if (self.roster == null) self.orbit.zoom(signed(keys[sdl.SDL_SCANCODE_EQUALS], keys[sdl.SDL_SCANCODE_MINUS]) * seconds * 1.85);
        return true;
    }

    // Use identical camera paths across runs. Keep the real clock, HUD,
    // simulation, swapchain and animation, but ignore camera input.
    fn benchmark(self: *Scene, window: *sdl.SDL_Window) !void {
        const device = self.renderer.device;
        if (self.models == null) return error.ModelsRequired;
        if (@hasDecl(sdl, "SDL_PROP_GPU_DEVICE_NAME_STRING")) {
            const name = sdl.SDL_GetStringProperty(sdl.SDL_GetGPUDeviceProperties(device), sdl.SDL_PROP_GPU_DEVICE_NAME_STRING, "unknown");
            std.debug.print("GPU {s}\n", .{name});
        }
        var presentation: []const u8 = "vsync";
        for ([_]sdl.SDL_GPUPresentMode{ sdl.SDL_GPU_PRESENTMODE_IMMEDIATE, sdl.SDL_GPU_PRESENTMODE_MAILBOX }) |mode| {
            if (!sdl.SDL_WindowSupportsGPUPresentMode(device, window, mode)) continue;
            if (!sdl.SDL_SetGPUSwapchainParameters(device, window, sdl.SDL_GPU_SWAPCHAINCOMPOSITION_SDR, mode)) return error.PresentModeFailed;
            presentation = if (mode == sdl.SDL_GPU_PRESENTMODE_IMMEDIATE) "immediate" else "mailbox";
            break;
        }
        try self.world.time.setSpeed(1);
        // The first present maps the window. Its model uploads can outlast
        // warm-up, leaving the compositor's configure event pending.
        try self.draw(true);
        if (!sdl.SDL_WaitForGPUIdle(device)) return error.FrameWaitFailed;
        const home = self.orbit;
        const views = [_][]const u8{ "overview", "lakeside", "shops" };
        var times: [16384]u64 = undefined;
        for (views, 0..) |label, index| {
            self.orbit = home;
            switch (index) {
                0 => {},
                1 => (Shot{ .camera = .{ 234, 4.19, 260, 19.8, 1.02, 0.18 } }).apply(&self.orbit),
                else => (Shot{ .camera = .{ 193, 4.4, 53, 27, -0.84, 0.52 } }).apply(&self.orbit),
            }
            const yaw = self.orbit.yaw;
            for ([_]u64{ 2, 5 }, 0..) |duration, phase| {
                const begin = sdl.SDL_GetTicksNS();
                var previous = begin;
                var count: usize = 0;
                var spikes: usize = 0;
                var dt: u64 = 0;
                const tick = self.world.time.tick;
                while (previous - begin < duration * std.time.ns_per_s) {
                    var event: sdl.SDL_Event = undefined;
                    while (sdl.SDL_PollEvent(&event)) {
                        if (event.type == sdl.SDL_EVENT_QUIT or (event.type == sdl.SDL_EVENT_KEY_DOWN and event.key.key == sdl.SDLK_ESCAPE)) return error.BenchmarkCanceled;
                    }
                    var w: c_int = 0;
                    var h: c_int = 0;
                    if (!sdl.SDL_GetWindowSizeInPixels(window, &w, &h) or w <= 0 or h <= 0 or sdl.SDL_GetWindowFlags(window) & sdl.SDL_WINDOW_MINIMIZED != 0) return error.NoWindowSize;
                    if (phase == 1 and (self.width != w or self.height != h)) {
                        std.debug.print("Window changed from {d}x{d} to {d}x{d}\n", .{ self.width, self.height, w, h });
                        return error.BenchmarkResized;
                    }
                    self.width = @intCast(w);
                    self.height = @intCast(h);
                    const t = @as(f32, @floatFromInt(previous - begin)) / @as(f32, @floatFromInt(duration * std.time.ns_per_s));
                    self.orbit.yaw = yaw + (if (phase == 0) @as(f32, -0.5) else t - 0.5) * 0.6;
                    try self.world.frame(dt);
                    try self.draw(true);
                    const now = sdl.SDL_GetTicksNS();
                    dt = now - previous;
                    previous = now;
                    if (count == times.len) return error.TooManyFrames;
                    times[count] = dt;
                    count += 1;
                    if (dt > 33_000_000) spikes += 1;
                }
                if (!sdl.SDL_WaitForGPUIdle(device)) return error.FrameWaitFailed;
                if (phase == 0) continue;
                const elapsed = sdl.SDL_GetTicksNS() - begin;
                std.mem.sort(u64, times[0..count], {}, std.sort.asc(u64));
                const fps = @as(f64, @floatFromInt(count)) * 1e9 / @as(f64, @floatFromInt(elapsed));
                std.debug.print("BENCH {s} {d}x{d} {s} frames={d} ticks={d} fps={d:.1} p95_us={d} p99_us={d} worst_us={d} over33ms={d}\n", .{
                    label,                                self.width,                           self.height,             presentation, count, self.world.time.tick - tick, fps,
                    times[(count * 95 - 1) / 100] / 1000, times[(count * 99 - 1) / 100] / 1000, times[count - 1] / 1000, spikes,
                });
                self.models.?.counts();
            }
        }
    }

    fn play(self: *Scene, window: *sdl.SDL_Window, mode: Mode) !void {
        var previous = sdl.SDL_GetTicksNS();
        var frames: usize = 0;
        while (true) {
            const now = sdl.SDL_GetTicksNS();
            const elapsed = now - previous;
            previous = now;
            if (!try self.events(@min(0.1, @as(f32, @floatFromInt(elapsed)) * 1e-9))) break;
            try self.world.frame(if (mode == .window_test) sim.frameDuration(frames, 30) else elapsed);
            var w: c_int = 0;
            var h: c_int = 0;
            if (!sdl.SDL_GetWindowSizeInPixels(window, &w, &h)) return error.NoWindowSize;
            if (w <= 0 or h <= 0 or sdl.SDL_GetWindowFlags(window) & sdl.SDL_WINDOW_MINIMIZED != 0) {
                sdl.SDL_Delay(50);
                continue;
            }
            self.width = @intCast(w);
            self.height = @intCast(h);
            try self.draw(true);
            if (mode == .window_test) {
                frames += 1;
                switch (frames) {
                    1 => if (!sdl.SDL_SetWindowSize(window, 736, 464)) return error.ResizeFailed,
                    2 => _ = try self.key(sdl.SDLK_TAB),
                    3 => _ = try self.key(sdl.SDLK_PERIOD),
                    4 => _ = try self.key(sdl.SDLK_4),
                    5 => _ = try self.key(sdl.SDLK_M),
                    6 => break,
                    else => unreachable,
                }
            }
        }
        if (mode == .window_test) {
            if (self.renderer.width != 736 or self.renderer.height != 464 or self.world.time.speed != 4 or self.world.time.paused) return error.WindowCheckFailed;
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
        self.orbit = orbit;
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
        if (self.editor.feedback != .applied or w.buildings.rows.items.len != 1) return error.ConstructionFailed;
        const row = w.buildings.rows.items[0];
        if (row.definition(w.catalog.?.data()).kind != .hq or !std.meta.eql(row.site, selection.site) or
            row.ready <= w.time.tick or !map.isBuilt(row.site.x, row.site.z)) return error.WrongBuilding;
        _ = try self.key(sdl.SDLK_C);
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
        if (controls < 250 or self.hudInfo().building.?.mode != .build or w.buildings.get(row.id) == null) return error.BuildControlsFailed;
        _ = try self.key(sdl.SDLK_C);
        std.debug.print("PASS build x={d} z={d} ready={d} turn_pixels={d} progress_pixels={d} control_pixels={d}\n", .{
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
    fn photograph(self: *Scene, a: Allocator, io: std.Io, shot: Shot, start_ns: u64) !void {
        shot.apply(&self.orbit);
        self.overlay = false;
        const before = try self.world.digest(a);
        const pixels = try a.alloc(u8, @as(usize, self.width) * self.height * 4);
        defer a.free(pixels);
        try self.draw(true);
        try self.renderer.readback(pixels);
        const loaded = sdl.SDL_GetTicksNS();
        if (self.models) |models| models.counts();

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
        const bytes = try @import("viewer/snapshot.zig").encode(a, self.width, self.height, pixels);
        defer a.free(bytes);
        try @import("save.zig").create(.cwd(), io, shot.output.?, bytes);
        const load_ms = @as(f64, @floatFromInt(loaded - start_ns)) / 1e6;
        const draw_ms = @as(f64, @floatFromInt(end - begin)) / 1e6 / @as(f64, @floatFromInt(shot.frames));
        const p = self.orbit;
        std.debug.print("SHOT tick={d} size={d}x{d} camera={d:.3},{d:.3},{d:.3},{d:.3},{d:.3},{d:.3} first_ms={d:.1} frame_ms={d:.1} frames={d} path={s}\n", .{
            self.world.time.tick, self.width, self.height, p.target[0], p.target[1], p.target[2], p.distance, p.yaw, p.pitch, load_ms, draw_ms, shot.frames, shot.output.?,
        });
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

fn run(init: std.process.Init) !void {
    const opts = try Options.parse(try init.minimal.args.toSlice(init.arena.allocator()));
    const input = try std.Io.Dir.cwd().readFileAlloc(init.io, opts.file, init.gpa, .limited(format.max_bytes));
    defer init.gpa.free(input);
    const capture = try format.Capture.parse(input);
    if (capture.kind == .legacy) return error.CaptureRequired;
    defer park.world.shutdown();
    try sim.loadMap(capture, init.gpa);
    try park.jobs.start(init.io, opts.threads);
    var world = try sim.Simulation.init(capture, init.gpa);
    defer world.deinit();
    for (0..opts.shot.ticks) |_| try world.step();
    if (!sdl.SDL_Init(sdl.SDL_INIT_VIDEO)) return error.VideoFailed;
    defer sdl.SDL_Quit();
    const start = sdl.SDL_GetTicksNS();
    const width: u32 = switch (opts.mode) {
        .interactive, .benchmark => 1280,
        .shot => opts.shot.width,
        else => 800,
    };
    const height: u32 = switch (opts.mode) {
        .interactive, .benchmark => 720,
        .shot => opts.shot.height,
        else => 450,
    };
    const flags = sdl.SDL_WINDOW_VULKAN | sdl.SDL_WINDOW_RESIZABLE | sdl.SDL_WINDOW_HIGH_PIXEL_DENSITY;
    const window = if (opts.mode != .interactive and opts.mode != .benchmark and opts.mode != .window_test) null else sdl.SDL_CreateWindow("Dinosaur Park", @intCast(width), @intCast(height), flags | @as(u64, if (opts.mode == .window_test) sdl.SDL_WINDOW_HIDDEN else 0)) orelse return error.WindowFailed;
    defer if (window) |w| sdl.SDL_DestroyWindow(w);
    var renderer = try gpu.Renderer.init(window, width, height);
    defer renderer.deinit();
    const source = opts.models orelse init.environ_map.get("PARK_MODELS") orelse "none";
    const models = if (std.mem.eql(u8, source, "none")) null else Library.open(init.gpa, init.io, source, &renderer) catch |err| blk: {
        std.log.warn("model pack {s} ({s}), using stand-ins", .{ source, @errorName(err) });
        break :blk null;
    };
    defer if (models) |lib| lib.deinit();
    const m = &park.world.get().map;
    const extent: f32 = @floatCast(m.cellSize() * @as(f64, @floatFromInt(m.n)));
    var scene = Scene{
        .world = &world,
        .orbit = Orbit.home(&world, extent),
        .mesh = Mesh.init(init.gpa),
        .renderer = &renderer,
        .models = models,
        .width = width,
        .height = height,
    };
    defer scene.mesh.deinit();
    try scene.load();
    switch (opts.mode) {
        .interactive, .window_test => try scene.play(window.?, opts.mode),
        .benchmark => try scene.benchmark(window.?),
        .check => try scene.check(init.gpa),
        .shot => try scene.photograph(init.gpa, init.io, opts.shot, start),
        .edit_test => try scene.editTest(init.gpa),
        .build_test => try scene.buildTest(init.gpa),
        .finance_test => try scene.financeTest(init.gpa),
        .visitors_test => try scene.visitorsTest(init.gpa),
        .staff_test => try scene.staffTest(init.gpa),
    }
    if (opts.save) |path| try world.saveTo(init.gpa, init.io, path);
}

pub fn main(init: std.process.Init) u8 {
    run(init) catch |err| {
        std.debug.print("park-view: {s}\n", .{@errorName(err)});
        if (err == error.InvalidArguments)
            std.debug.print("park-view [--shot | --check | --edit-test | --build-test | --finance-test | --visitors-test | --staff-test | --window-test] FILE [--threads N] [--save NEW_FILE] [--models PACK|none]\n  --shot requires --output NEW.png [--camera X,Y,Z,DIST,YAW,PITCH] [--ticks N] [--size WxH] [--frames N]\n", .{});
        if (err == error.VideoFailed or err == error.WindowFailed) std.debug.print("{s}\n", .{sdl.SDL_GetError()});
        return 1;
    };
    return 0;
}
