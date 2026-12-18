//! Record the production park mixer on a fixed clock for comparisons.
//! Build with probe.py --audio. Pass assets, a save, output .f32le,
//! lead-in ticks, recorded ticks, X Y Z distance yaw pitch and mode.
//! An active owner takes precedence over the camera as in normal play.
//! The SDL device is paused. The driver handles counter greetings like
//! a use action in the live scene. Scheduled adviser speech and animated
//! footfall callbacks still need the real window.
const std = @import("std");
const park = @import("park");
const sim = @import("src/game/simulation/simulation.zig");
const format = @import("src/saves/format.zig");
const Audio = @import("src/presentation/audio/audio.zig").Audio;
const mix = @import("src/presentation/audio/mixer.zig");
const sound = @import("src/presentation/audio/sound.zig");
const Mode = enum { play, music, pause, stop, mute, effects, ambience, fire, dart, dart_round, wind, crowd, fountain, engines, soundtrack };
extern fn SDL_PauseAudioStreamDevice(stream: *anyopaque) bool;
extern fn SDL_SetHintWithPriority(name: [*:0]const u8, value: [*:0]const u8, priority: c_int) bool;

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 13) return error.ExpectedAssetsSaveOutputLeadTicksCameraAndMode;
    if (!SDL_SetHintWithPriority("SDL_AUDIO_DRIVER", "dummy", 2)) return error.DummyUnavailable;
    const mode = std.meta.stringToEnum(Mode, args[12]) orelse return error.UnknownMode;
    const lead = try std.fmt.parseInt(usize, args[4], 10);
    const ticks = try std.fmt.parseInt(usize, args[5], 10);
    if (ticks == 0 or ticks > 15 * 120) return error.InvalidDuration;
    var c: [6]f32 = undefined;
    for (&c, args[6..12]) |*v, a| {
        v.* = try std.fmt.parseFloat(f32, a);
        if (!std.math.isFinite(v.*)) return error.InvalidCamera;
    }
    const orbit = .{ .target = c[0..3].*, .distance = c[3], .yaw = c[4], .pitch = c[5] };
    const bytes = try std.Io.Dir.cwd().readFileAlloc(init.io, args[2], init.gpa, .limited(format.max_bytes));
    defer init.gpa.free(bytes);
    defer park.world.shutdown();
    const input = try format.Capture.parse(bytes);
    try sim.loadMap(input, init.gpa);
    try park.jobs.start(init.io, 1);
    var s = try sim.Simulation.init(input, init.gpa);
    defer s.deinit();
    var audio = Audio{};
    defer audio.deinit();
    audio.init(init.gpa, init.io, args[1]);
    if (!audio.enabled() or audio.missing() != 0) return error.IncompleteSoundBank;
    const ctx = audio.ctx.?;
    // Let speech use the same channels as the rest of the game. Wait
    // for the dummy stream to quiesce before taking over the exact clock.
    if (!SDL_PauseAudioStreamDevice(ctx.device.stream)) return error.PauseFailed;
    if (!ctx.device.lock()) return error.LockFailed;
    const mixer = &ctx.device.mixer;
    mixer.* = .{};
    ctx.device.unlock();
    var settings = sound.Settings{ .music = mode == .music, .mute = mode == .mute };
    if (mode == .effects) settings.vol_ambience = 0;
    if (mode == .ambience) {
        settings.vol_effects = 0;
        settings.vol_ui = 0;
    }
    ctx.settings = settings;
    for (0..lead) |_| {
        try s.step();
        while (s.events.pop() != null) {}
    }
    const aiming = mode == .fire or mode == .dart or mode == .dart_round;
    if (aiming) {
        _ = ctx.observer.observe(&ctx.queue, settings, &s, orbit, 0);
        ctx.queue = .{};
        if (mode == .dart or mode == .dart_round) {
            try s.submit(.{ .survival = .{ .dart = .sights } });
            if (mode == .dart_round) try s.submit(.{ .survival = .{ .chamber = false } });
        } else try s.submit(.{ .survival = .{ .fire = .sights } });
    }
    const start = s.time.tick;
    std.debug.print("LISTEN start={d} mode={s} owner={s} bank={d} rate={d}\n", .{ start, @tagName(mode), @tagName(s.owner.mode), ctx.bank.cues.len, mix.rate });
    const block = mix.rate / 60 * 2;
    const out = try init.gpa.alloc(f32, block * 4 * ticks);
    defer init.gpa.free(out);
    var event_count: usize = 0;
    var voices: usize = 0;
    for (0..ticks * 4) |i| {
        if (mode == .pause or (mode == .stop and i >= ticks * 2)) s.time.pause();
        if (aiming) {
            // Advance the player's action clock as well as world time.
            const ns = std.time.ns_per_s;
            try s.playerFrame((i + 1) * ns / 60 - i * ns / 60);
        } else if (i % 4 == 0 and !s.time.paused) try s.step();
        if (aiming or i % 4 == 0) {
            while (s.events.pop()) |e| {
                event_count += 1;
                if (aiming or e.kind == .animal_call or e.kind == .lightning or e.kind == .death or e.kind == .scenario_won or e.kind == .scenario_lost) std.debug.print("EVENT {d} {s}\n", .{ e.tick, @tagName(e.kind) });
                audio.event(e, s.isReserve());
                if (std.mem.eql(u8, e.detail, "welcome")) {
                    const who = @import("src/game/buildings/rooms.zig").attendant(&s, e) orelse return error.MissingCounter;
                    const words = audio.greeting(who) orelse return error.MissingGreeting;
                    std.debug.print("WELCOME {d} {s} speaking={} {s}\n", .{ e.tick, who.title, mixer.speaking(.conversation), words });
                    if (!settings.mute and !mixer.speaking(.conversation)) return error.MissingVoice;
                }
            }
        }
        var f = ctx.observer.observe(&ctx.queue, settings, &s, orbit, 1.0 / 60.0);
        // Solo after observation so positions, events and engine assignment
        // still come from normal play. No changes to the production gain.
        switch (mode) {
            .wind, .crowd, .fountain, .engines, .soundtrack => {
                ctx.queue = .{};
                for (&f.ambient, mix.layers) |*volume, cue| {
                    if (!((mode == .wind and cue == .amb_wind) or (mode == .crowd and cue == .amb_crowd) or (mode == .fountain and cue == .amb_fountain))) volume.* = 0;
                }
                if (mode != .engines) f.engines = .{};
                if (mode == .soundtrack) {
                    const sec = i / 60;
                    f.menu = sec < 3 or sec >= 15;
                    f.settings.music = sec >= 6;
                    f.settings.vol_music = if (sec >= 10) 100 else 50;
                    f.settings.mute = sec >= 12 and sec < 14;
                }
            },
            else => {},
        }
        if (i % 60 == 0) {
            std.debug.print("AT {d} tick={d} motors={d} ambient={any}\n", .{ i / 60, s.time.tick, f.engines.count, f.ambient });
            for (f.engines.rows[0..f.engines.count]) |e| std.debug.print("ENGINE {d} {s} pitch={d:.3} level={d:.3}\n", .{ i / 60, @tagName(e.cue), e.pitch, e.volume });
        }
        if (ctx.queue.ui) |ui| std.debug.print("UI {d} {s}\n", .{ s.time.tick, @tagName(ui) });
        for (ctx.queue.shots[0..ctx.queue.n]) |shot| {
            std.debug.print("CUE {d} {s} dist={d:.1} db={d:.1} pitch={d:.2}\n", .{ s.time.tick, @tagName(shot.cue), @sqrt(mix.squared(shot.pos, f.listener.pos)), shot.db, shot.pitch });
            voices += 1;
        }
        mixer.apply(&ctx.bank, f, &ctx.queue);
        for (mixer.roars) |roar| if (roar) |j| {
            ctx.observer.animals[j].roar = ctx.observer.now + 0.15;
        };
        ctx.queue = .{};
        mixer.render(&ctx.bank, out[i * block ..][0..block]);
        if (mode == .soundtrack and i % 30 == 0) {
            std.debug.print("MUSIC t={d:.1} title={} enabled={} muted={} volume={d} cue={s} gain={d:.4}\n", .{
                @as(f32, @floatFromInt(i)) / 60, f.menu, f.settings.music, f.settings.mute, f.settings.vol_music, if (mixer.music.cue) |cue| @tagName(cue) else "-", mixer.music.amp,
            });
        }
    }
    var peak: f32 = 0;
    var energy: f64 = 0;
    for (out) |x| {
        if (!std.math.isFinite(x) or @abs(x) > 1) return error.OutOfRange;
        peak = @max(peak, @abs(x));
        energy += x * x;
    }
    if (mode == .mute and peak != 0) return error.AudibleMute;
    try std.Io.Dir.cwd().writeFile(init.io, .{ .sub_path = args[3], .data = std.mem.sliceAsBytes(out) });
    std.debug.print("LISTEN end={d} frames={d} events={d} cues={d} peak={d:.6} rms={d:.6}\n", .{ s.time.tick, out.len / 2, event_count, voices, peak, @sqrt(energy / @as(f64, @floatFromInt(out.len))) });
}
