//! Focused offline audio checks, using the shipped assets and SDL's dummy
//! output only. The ordinary headless build has no dependency on SDL.
const std = @import("std");
const t = std.testing;
const sound = @import("sound.zig");
const mix = @import("sound/mixer.zig");
const files = @import("sound/library.zig");
const sdl = @import("viewer/audio_device.zig");
const Device = sdl.Device;
extern fn getenv(key: [*:0]const u8) ?[*:0]const u8;

fn assets() []const u8 {
    return if (getenv("PARK_AUDIO")) |root| std.mem.span(root) else "../assets";
}

extern fn SDL_SetHintWithPriority(name: [*:0]const u8, value: [*:0]const u8, priority: c_int) bool;
test "sound: ship the full cue table, mix a stereo menu and open the dummy callback" {
    try t.expect(SDL_SetHintWithPriority("SDL_AUDIO_DRIVER", "dummy", 2));
    var reader = try files.Decoder.init(t.allocator, t.io, assets());
    defer reader.deinit();
    var bank = files.Bank{};
    defer bank.deinit(t.allocator);
    const start = sdl.SDL_GetTicksNS();
    try t.expectEqual(bank.cues.len, bank.load(&reader));
    const prepared = sdl.SDL_GetTicksNS();
    try t.expectEqual(2, bank.get(.music_menu).channels);
    try t.expectEqual(44100, bank.get(.music_menu).rate);
    var dev: Device = undefined;
    try dev.open(&bank);
    defer dev.close();
    try t.expect(dev.lock());
    dev.mixer.apply(&bank, .{}, &.{});
    dev.unlock();
    for (0..500) |_| {
        try std.Io.sleep(t.io, .fromMilliseconds(1), .awake);
        try t.expect(dev.lock());
        const playing = dev.frames > 0 and dev.mixer.music.cue == .music_menu;
        dev.unlock();
        if (!playing) continue;
        const first = sdl.SDL_GetTicksNS();
        std.debug.print("bank {d} ms, dummy output ready in {d} ms\n", .{ (prepared - start) / std.time.ns_per_ms, (first - prepared) / std.time.ns_per_ms });
        return;
    }
    return error.DeviceTimeout;
}

test "sound: priorities, reach, stereo, phase continuity and independent speech" {
    var bank = files.Bank{};
    const noise = [_]f32{ 0.5, 0.2, 0.5, 0.3, 0.5, 0.3, 0.9, 0.7 };
    for (&bank.cues) |*clip| clip.* = .{ .samples = &noise };
    var mixer = mix.Mixer{};
    var queue = mix.Queue{};
    queue.request(.click);
    queue.request(.alert);
    queue.request(.build);
    var frame = mix.Frame{ .menu = false };
    for (0..14) |_| queue.add(.{ .cue = .step_heavy, .pos = .{ 2, 0, 0 } });
    queue.add(.{ .cue = .roar_tyrannosaurus, .pos = .{ 2, 0, 0 }, .roar = 7 });
    queue.add(.{ .cue = .call_raptor, .pos = .{ 1000, 0, 0 } });
    for (1..9) |i| frame.engines.add(frame.listener, .{ .key = i, .pos = .{ @floatFromInt(i), 0, 0 }, .cue = .engine_jeep });
    mixer.apply(&bank, frame, &queue);
    try t.expectEqual(1, mixer.stolen);
    try t.expectEqual(7, mixer.roars[0].?);
    try t.expectEqual(1, mixer.culled);
    try t.expectEqual(.msg_alert, mixer.clicks[0].cue.?);
    try t.expectEqual(1, mixer.next_ui);
    try t.expectEqual(6, mixer.engines[5].owner.?);
    var out: [6]f32 = undefined;
    mixer.render(&bank, &out);
    try t.expect(out[1] > out[0]);
    try t.expectEqual(1.0, out[1]);
    mixer.apply(&bank, frame, &.{});
    try t.expectEqual(3.0, mixer.engines[0].index);
    for (std.enums.values(mix.Speech)) |slot| mixer.say(slot, bank.cues[0], null, 1);
    frame.settings.manager_voice = false;
    frame.settings.mute = true;
    mixer.apply(&bank, frame, &.{});
    try t.expect(!mixer.speaking(.adviser));
    try t.expect(mixer.speaking(.conversation) and mixer.speaking(.remark));
    mixer.render(&bank, &out);
    for (out) |sample| try t.expectEqual(0, sample);
}

test "sound: listeners, weather and nearby animal calls do not advance simulation state" {
    const sim = @import("simulation.zig");
    const park = @import("park");
    const scene = @import("sound/scene.zig");
    defer park.world.shutdown();
    var data = try @import("catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    const island = try @import("island.zig").create(t.allocator, &data, 12345, 128);
    defer t.allocator.free(island.bytes);
    var s = try sim.Simulation.init(try @import("format.zig").Capture.parse(island.bytes), t.allocator);
    defer s.deinit();
    try @import("command.zig").load(&s, @embedFile("examples/operations.json"));
    while (s.time.tick < 1100) try s.step();
    const saved = try s.digest(t.allocator);
    const h = s.population.?.registry.handle(.dinosaur, 0).?;
    const p = scene.point(s.population.?.registry.get(h).?);
    const orbit = .{ .target = p, .distance = @as(f32, 42), .yaw = @as(f32, 0), .pitch = @as(f32, 0.1) };
    var o = scene.Observer{};
    var queue = mix.Queue{};
    o.event(.{ .tick = s.time.tick, .kind = .animal_call, .subject = h });
    o.event(.{ .tick = s.time.tick, .kind = .lightning });
    const f = o.observe(&queue, .{}, &s, orbit, 0.01);
    try t.expect(f.ambient[0] > 0);
    try t.expectApproxEqAbs(@as(f32, 30), @sqrt(mix.squared(p, f.listener.pos)), 0.001);
    try t.expect(queue.n > 0);
    _ = o.observe(&queue, .{}, &s, orbit, 4);
    const storm = queue.shots[queue.n - 1];
    try t.expect(storm.cue == .thunder_far or storm.cue == .thunder_near);
    var host = @import("viewer/audio.zig").Audio{};
    defer host.deinit();
    host.ui(.click);
    host.frame(.{}, null, orbit);
    try t.expect(!host.enabled());
    try t.expect(SDL_SetHintWithPriority("SDL_AUDIO_DRIVER", "dummy", 2));
    host.init(t.allocator, t.io, assets());
    try t.expect(host.enabled());
    try t.expectEqual(0, host.missing());
    host.frame(.{}, null, orbit);
    host.frame(.{}, &s, orbit);
    host.event(.{ .kind = .objective, .tick = s.time.tick });
    host.advice("escape", 1);
    host.advice("loose", 2);
    try t.expectEqual(1, host.ctx.?.advice_count);
    host.advice("paula:study:embryo_small", 1);
    try t.expectEqual(2, host.ctx.?.advice_count);
    host.frame(.{}, &s, orbit);
    try t.expectEqual(1, host.ctx.?.advice_count);
    const staff = s.ops.actors.items[0].duty.person;
    const line = host.talk(&s, staff, 0).?;
    try t.expect(line.len > 0);
    if (s.visits.parties.items.len != 0) {
        const person = s.visits.parties.items[0].leader();
        try t.expect(host.talk(&s, person, 1).?.len > 0);
    }
    for (std.enums.values(sound.Bus)) |bus| {
        host.preview(bus);
        host.frame(.{}, &s, orbit);
    }
    const Actor = struct { generation: u32, last: f64 = 0, state: struct { clock: struct { phase: f64 = 4, roar: f64 = 0 } = .{} } = .{} };
    var models: struct { herd: std.AutoHashMapUnmanaged(u32, Actor) = .empty, seconds: f64 = 0 } = .{};
    defer models.herd.deinit(t.allocator);
    try models.herd.put(t.allocator, 0, .{ .generation = h.generation });
    host.ctx.?.observer.animals[0].roar = host.ctx.?.observer.now + 0.15;
    host.poses(&models);
    try t.expectEqual(1.8, models.herd.get(0).?.state.clock.roar);
    try t.expectEqual(1, host.ctx.?.observer.animals[0].phase.?);
    host.hush();
    try t.expectEqual(0, host.missing());
    try t.expectEqual(saved, try s.digest(t.allocator));
}
