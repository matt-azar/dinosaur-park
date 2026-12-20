//! Focused offline audio checks, using the shipped assets and SDL's dummy
//! output only. The ordinary headless build has no dependency on SDL.
const std = @import("std");
const t = std.testing;
const sound = @import("../presentation/audio/sound.zig");
const mix = @import("../presentation/audio/mixer.zig");
const files = @import("../presentation/audio/library.zig");
const sdl = @import("../presentation/platform/audio_device.zig");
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
    const start = mixer.engines[0].index;
    try t.expect(start != mixer.engines[1].index);
    var out: [6]f32 = undefined;
    mixer.render(&bank, &out);
    try t.expect(out[1] > out[0]);
    try t.expectApproxEqAbs(mix.ceiling, out[1], 1e-6);
    mixer.apply(&bank, frame, &.{});
    try t.expectApproxEqAbs(@mod(start + 3, @as(f64, noise.len)), mixer.engines[0].index, 1e-6);
    mixer.say(.remark, bank.cues[0], null, 1);
    mixer.say(.conversation, bank.cues[0], null, 1);
    try t.expect(mixer.speaking(.conversation) and mixer.speaking(.remark));
    mixer.say(.adviser, bank.cues[0], null, 1);
    try t.expect(mixer.speaking(.adviser) and mixer.speaking(.conversation));
    try t.expect(!mixer.speaking(.remark));
    var switching = mixer;
    switching.leavePark();
    try t.expect(!switching.speaking(.conversation) and !switching.speaking(.adviser));
    try t.expectEqual(mixer.music.index, switching.music.index);
    for (switching.engines) |channel| try t.expect(channel.owner == null);
    for (switching.spatial) |channel| try t.expect(channel.clip.samples.len == 0);
    frame.settings.manager_voice = false;
    frame.settings.mute = true;
    mixer.apply(&bank, frame, &.{});
    try t.expect(!mixer.speaking(.adviser));
    try t.expect(mixer.speaking(.conversation) and !mixer.speaking(.remark));
    mixer.render(&bank, &out);
    for (out) |sample| try t.expectEqual(0, sample);
}

test "sound: listeners, weather and nearby animal calls do not advance simulation state" {
    const sim = @import("../game/simulation/simulation.zig");
    const park = @import("park");
    const scene = @import("../presentation/audio/scene.zig");
    defer park.world.shutdown();
    var data = try @import("../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    const island = try @import("../world/island.zig").create(t.allocator, &data, 12345, 128);
    defer t.allocator.free(island.bytes);
    var s = try sim.Simulation.init(try @import("../saves/format.zig").Capture.parse(island.bytes), t.allocator);
    defer s.deinit();
    try @import("../game/simulation/command.zig").load(&s, @import("content").file("examples/operations.json"));
    while (s.time.tick < 1100) try s.step();
    // Keep mixed-party speech deterministic even as the park's arrival
    // rate changes. Select two adults and two children from the real roll.
    const seq = s.visits.stats.sequence + 1;
    const group = @import("../game/visitors/visitor_arrivals.zig").rollSelected(s.catalog.?.data(), &s.economy.?.prices, seq, 1, .{});
    try @import("../game/visitors/visitor_people.zig").admit(&s, &group, seq);
    s.visits.stats.sequence = seq;
    try s.population.?.sync(&s.visitors);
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
    var host = @import("../presentation/audio/audio.zig").Audio{};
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
    var captions = @import("../presentation/audio/audio.zig").Audio{};
    defer captions.deinit();
    captions.initText(t.allocator, t.io, assets());
    captions.frame(.{}, &s, orbit);
    try t.expect(!captions.enabled());
    try t.expect(captions.ctx.?.decoder.snd == null);
    for (captions.ctx.?.bank.cues) |clip| try t.expectEqual(0, clip.samples.len);
    host.event(.{ .kind = .objective, .tick = s.time.tick }, false);
    host.advice("escape", 1);
    host.advice("loose", 2);
    try t.expectEqual(1, host.ctx.?.advice_count);
    host.advice("paula:study:embryo_small", 1);
    try t.expectEqual(2, host.ctx.?.advice_count);
    host.frame(.{}, &s, orbit);
    try t.expectEqual(1, host.ctx.?.advice_count);
    const staff = s.ops.actors.items[0].duty.person;
    try t.expect(host.reply(&s, staff, "worker_fresh").?.len > 0);
    // Spoken lines decode on a worker: the frame only starts the job, and
    // a later frame hands the finished clip to the mixer.
    const talk = host.ctx.?;
    const slot = @backingInt(mix.Speech.conversation);
    var started: usize = 0;
    for (talk.decoding) |entry| if (entry) |job| {
        started += 1;
        while (!job.done.load(.acquire)) std.atomic.spinLoopHint();
    };
    try t.expect(started > 0);
    host.frame(.{}, &s, orbit);
    for (talk.decoding) |entry| try t.expectEqual(null, entry);
    try t.expect(talk.speech_buffers[slot].samples.len > 0);
    try t.expect(talk.device.mixer.speaking(.conversation));
    try t.expectEqual(0, host.missing());
    const index = &host.ctx.?.index.?;
    var met: usize = 0;
    for (s.ops.actors.items) |*a| {
        const d = &a.duty;
        const role = @import("../game/staff/staff_adviser.zig").role(d.post.role) orelse continue;
        const saved_duty = d.*;
        defer d.* = saved_duty;
        const paula = role == .paula;
        for ([_]@import("../game/staff/operation_records.zig").Phase{ .idle, .outbound, .working, .returning }, [_][]const u8{ "desk", "walk", "out", "back" }) |phase, part| {
            d.phase = phase;
            d.job = .{};
            const answer = index.reply(&s, d.person, 0, "adviser").?;
            var buf: [64]u8 = undefined;
            try t.expect(answer.then == null);
            try t.expectEqualStrings(if (paula) "paula" else "dave", answer.first.voice);
            try t.expectEqualStrings(try std.fmt.bufPrint(&buf, "{s}_{s}", .{ @tagName(role), part }), answer.first.base());
        }
        met += 1;
    }
    try t.expectEqual(2, met);
    for (s.ops.actors.items) |*a| {
        if (a.duty.post.role != .cleaner) continue;
        const worker = a.duty.person;
        const first = index.reply(&s, worker, 0, "worker_fresh").?;
        try t.expectEqualStrings("staff_thanks", first.then.?.base());
        const hello = host.reply(&s, worker, "worker_fresh").?;
        try t.expect(std.mem.endsWith(u8, hello, first.then.?.text));
        const follow = index.reply(&s, worker, 1, "worker").?;
        try t.expectEqualStrings("staff_still", follow.first.base());
        try t.expectEqualStrings(follow.first.text, host.reply(&s, worker, "worker").?);
        break;
    } else return error.MissingCleaner;
    var mixed = false;
    for (s.visits.parties.items) |*party| {
        for (party.people()) |person| {
            const first = index.reply(&s, person.handle, 0, "guest_first").?;
            try t.expectEqualStrings("meet_owner", first.first.base());
            try t.expectEqualStrings(first.first.voice, first.then.?.voice);
            try t.expectEqual(first.first.pitch, first.then.?.pitch);
            const child = std.mem.eql(u8, first.first.voice, "boy") or std.mem.eql(u8, first.first.voice, "girl");
            try t.expectEqual(person.age == .child, child);
            if (party.size < 2 or !child or mixed) continue;
            mixed = true;
            var buf: [128]u8 = undefined;
            try t.expectEqualStrings(first.subtitle(&buf), host.reply(&s, person.handle, "guest_first").?);
            const reply = index.reply(&s, person.handle, 1, "guest").?;
            try t.expect(reply.then == null);
            try t.expectEqualStrings(reply.first.text, host.reply(&s, person.handle, "guest").?);
            try t.expectEqualStrings(first.subtitle(&buf), captions.reply(&s, person.handle, "guest_first").?);
            try t.expectEqualStrings(reply.first.text, captions.reply(&s, person.handle, "guest").?);
            captions.frame(.{}, null, orbit);
            captions.frame(.{}, &s, orbit);
            try t.expectEqualStrings(first.subtitle(&buf), captions.reply(&s, person.handle, "guest_first").?);
        }
    }
    if (!mixed) return error.MissingMixedParty;
    const loss = @import("../game/simulation/events.zig").Event{ .kind = .death, .tick = s.time.tick, .value = 1 };
    host.event(loss, true);
    try t.expect(host.ctx.?.queue.ui == null);
    host.event(loss, false);
    try t.expectEqual(.msg_alert, host.ctx.?.queue.ui.?);
    host.frame(.{}, &s, orbit);
    host.event(.{ .kind = .animal_sick, .tick = s.time.tick }, false);
    try t.expect(host.ctx.?.queue.ui == null);
    const research = s.catalog.?.data().paleo;
    for (research, 0..) |row, i| {
        if (!std.mem.startsWith(u8, row.id, "survey_")) continue;
        const card = @import("../game/advisers/advisers.zig").Card{ .role = .paula, .issue = .study, .action = .{ .study = @intCast(i) } };
        try t.expectEqualStrings("paula_survey", index.card(&s, &card).?.base());
        host.card(&s, &card);
        break;
    } else return error.MissingSurvey;
    for (std.enums.values(sound.Bus)) |bus| {
        host.preview(bus);
        host.frame(.{}, &s, orbit);
    }
    const Actor = struct { generation: u32, last: f64 = 0, state: struct { clock: struct { phase: f64 = 4, roar: f64 = 0 } = .{} } = .{} };
    var models: struct { herd: std.AutoHashMapUnmanaged(u32, Actor) = .empty, seconds: f64 = 0, titan: Actor = .{ .generation = 0 } } = .{};
    defer models.herd.deinit(t.allocator);
    try models.herd.put(t.allocator, 0, .{ .generation = h.generation });
    host.ctx.?.observer.animals[0].roar = host.ctx.?.observer.now + 0.15;
    host.poses(&models);
    try t.expectEqual(1.8, models.herd.get(0).?.state.clock.roar);
    try t.expectEqual(1, host.ctx.?.observer.animals[0].phase.?);
    host.hush();
    // Loading a save before the lightning strike must cancel its timer.
    // The previous simulation may even use the same seed and handles.
    host.event(.{ .kind = .lightning, .tick = s.time.tick }, false);
    try t.expect(host.ctx.?.observer.thunder > 0);
    host.ctx.?.observer.tick += 1;
    host.frame(.{}, &s, orbit);
    try t.expectEqual(0, host.ctx.?.observer.thunder);
    host.event(.{ .kind = .animal_call, .tick = s.time.tick, .subject = h }, false);
    host.event(.{ .kind = .lightning, .tick = s.time.tick }, false);
    host.advice("escape", 1);
    host.ui(.alert);
    try t.expect(host.ctx.?.observer.n_contact > 0 and host.ctx.?.queue.ui != null);
    host.leavePark();
    host.frame(.{}, &s, orbit);
    try t.expect(host.ctx.?.queue.ui == null);
    try t.expectEqual(0, host.ctx.?.observer.thunder);
    try t.expectEqual(0, host.ctx.?.observer.n_contact);
    try t.expectEqual(0, host.ctx.?.advice_count);
    captions.leavePark();
    try t.expectEqual(0, captions.ctx.?.turns.count());
    try t.expectEqual(0, host.missing());
    try t.expectEqual(saved, try s.digest(t.allocator));
}

const Listening = struct {
    observer: @import("../presentation/audio/scene.zig").Observer = .{},
    frame: mix.Frame = .{},
    const Sim = @import("../game/simulation/simulation.zig").Simulation;
    fn hear(l: *Listening, s: *Sim, dt: f32, cues: []const sound.Cue) !mix.Queue {
        const orbit = .{ .target = @as(mix.Vec, @splat(0)), .distance = @as(f32, 4), .yaw = @as(f32, 0), .pitch = @as(f32, 0.2) };
        while (s.events.pop()) |e| l.observer.event(e);
        var q: mix.Queue = .{};
        l.frame = l.observer.observe(&q, .{}, s, orbit, dt);
        try t.expectEqual(cues.len, q.n);
        for (cues, q.shots[0..q.n]) |want, got| try t.expectEqual(want, got.cue);
        return q;
    }
    fn loop(l: *const Listening, cue: sound.Cue) bool {
        const set = &l.frame.engines;
        for (set.rows[0..set.count]) |e| if (e.cue == cue) return true;
        return false;
    }
};

test "sound: camp, gear, weather and story follow accepted events and surviving clocks" {
    const park = @import("park");
    const m = &park.world.get().map;
    defer park.world.shutdown();
    var data = try @import("../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    const island = try @import("../world/island.zig").createMode(t.allocator, &data, 12345, 128, .reserve);
    defer t.allocator.free(island.bytes);
    var s = try Listening.Sim.init(try @import("../saves/format.zig").Capture.parse(island.bytes), t.allocator);
    defer s.deinit();
    const p = &s.owner;
    const cell = for (m.tree, 0..) |kind, i| {
        if (kind != 1) continue;
        const pos = @import("../game/survival/camp.zig").point(@intCast(i));
        @import("../game/player/owner.zig").place(&s, pos.x, pos.z - 2, 0) catch continue;
        if (p.x != pos.x or p.z != pos.z - 2) continue;
        if (@import("../game/wildlife/forage.zig").tree(p.x, p.z, p.yaw) == @as(i32, @intCast(i))) break i;
    } else return error.NoTree;
    var l = Listening{};
    _ = try l.hear(&s, 0, &.{});
    const controls = @import("../game/survival/control_time.zig");
    for (0..3) |_| {
        try s.submit(.{ .survival = .harvest });
        try controls.advance(&s, 419_000_000 * controls.per_ns);
        _ = try l.hear(&s, 0.419, &.{});
        try controls.advance(&s, 1_000_000 * controls.per_ns);
        _ = try l.hear(&s, 0.001, &.{.axe_chop});
        try controls.advance(&s, 300_000_000 * controls.per_ns);
    }
    try s.submit(.{ .survival = .harvest });
    p.yaw = 3; // Turn during the windup. The blade still hits the marked tree.
    try controls.advance(&s, 720_000_000 * controls.per_ns);
    const chop = try l.hear(&s, 0.72, &.{ .axe_chop, .tree_fall });
    try t.expectEqual(@import("../presentation/audio/scene.zig").point(@import("../game/survival/camp.zig").point(@intCast(cell))), chop.shots[1].pos);
    p.yaw = 0;
    try s.submit(.{ .survival = .{ .build = .fire } });
    _ = try l.hear(&s, 0, &.{});
    try t.expect(l.loop(.fire_loop));
    s.survival.sites.items[0].remaining = 0;
    try s.submit(.{ .survival = .{ .fire = .sights } });
    _ = try l.hear(&s, 0, &.{.rifle});
    try t.expect(!l.loop(.fire_loop));
    try t.expectError(error.GearBusy, s.submit(.{ .survival = .{ .fire = .sights } }));
    _ = try l.hear(&s, 0.1, &.{});
    for (0..7) |_| try s.step();
    _ = try l.hear(&s, 0.4, &.{.bolt_open});
    for (0..11) |_| try s.step();
    _ = try l.hear(&s, 0.7, &.{.bolt_close});
    try s.submit(.{ .survival = .reload });
    for (0..12) |_| try s.step();
    _ = try l.hear(&s, 0.8, &.{ .bolt_open, .round_in });
    l.observer.equipment = .{}; // A fresh listener mid-reload has no stale cues.
    _ = try l.hear(&s, 0, &.{});
    for (0..33) |_| try s.step();
    _ = try l.hear(&s, 2.2, &.{.bolt_close});

    // A delayed result is a separate strike at the listener's ear.
    s.events.emit(.{ .kind = .survival_action, .tick = s.time.tick, .detail = "game_head" });
    _ = try l.hear(&s, 0, &.{.hit_kill});
    _ = try l.hear(&s, 0, &.{});
    s.scenario.id = .stray;
    try s.submit(.{ .survival = .{ .chamber = true } });
    _ = try l.hear(&s, 0, &.{});
    try t.expectError(error.GearBusy, s.submit(.{ .survival = .{ .dart = .eye } }));
    for (0..38) |_| @import("../game/survival/survival_gear.zig").advance(&s);
    _ = try l.hear(&s, 2.5, &.{.rifle_bolt});
    try s.submit(.{ .survival = .{ .dart = .eye } });
    const dart = try l.hear(&s, 0, &.{.rifle});
    try t.expectEqual(-16, dart.shots[0].db);
    s.events.emit(.{ .kind = .survival_action, .tick = s.time.tick, .detail = "darted" });
    _ = try l.hear(&s, 0.3, &.{.hit_flesh});
    _ = try l.hear(&s, 0.1, &.{.rifle_bolt});
    _ = try l.hear(&s, 0.4, &.{});

    // A dart and a switch back to rounds can arrive before the next mix.
    // The report and the round's bolt remain, the dart's bolt does not.
    controls.weapon(&s, 3_000_000_000 * controls.per_ns);
    try s.submit(.{ .survival = .{ .dart = .eye } });
    try s.submit(.{ .survival = .{ .chamber = false } });
    _ = try l.hear(&s, 0, &.{.rifle});
    controls.weapon(&s, 400_000_000 * controls.per_ns);
    _ = try l.hear(&s, 0.4, &.{.bolt_open});
    controls.weapon(&s, 800_000_000 * controls.per_ns);
    _ = try l.hear(&s, 0.8, &.{.bolt_close});
    p.speed = 1;
    _ = try l.hear(&s, 0.2, &.{});
    p.stride = 3.5;
    _ = try l.hear(&s, 0.2, &.{.step_grass});
    p.x = 1;
    p.z = 1;
    p.stride = 0;
    try t.expect(m.isWater(0, 0));
    _ = try l.hear(&s, 0.2, &.{});

    s.scenario = .{};
    s.progress.mode = .sandbox;
    p.mode = .fly;
    p.vehicle = try s.population.?.registry.create(.vehicle, .{ .role = .helicopter, .x = p.x, .y = p.y, .z = p.z });
    s.story.gun = .{ .pilot = p.vehicle, .armed = true, .firing = true, .thuds = 1 };
    s.story.moby = .{ .mode = .rage, .x = 12, .z = 12, .visits = 1 };
    s.story.gun.roars = 1;
    const voice = try l.hear(&s, 0.1, &.{ .hit_flesh, .roar_tyrannosaurus });
    try t.expectEqual(0.8, voice.shots[1].pitch);
    try t.expect(l.loop(.rotor) and l.loop(.minigun));
    _ = try l.hear(&s, 0.1, &.{});
    s.story.gun.firing = false;
    s.story.gun.heavy = true;
    s.story.gun.thuds += 1;
    _ = try l.hear(&s, 0.1, &.{.hit_kill});
    try t.expect(l.loop(.rotor) and !l.loop(.minigun));
}

test "sound: paused driving follows only the moving owner through reverse, menus and braking" {
    const park = @import("park");
    const steer = @import("../game/player/owner.zig").steer;
    defer park.world.shutdown();
    var data = try @import("../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    const island = try @import("../world/island.zig").create(t.allocator, &data, 12345, 128);
    defer t.allocator.free(island.bytes);
    var s = try Listening.Sim.init(try @import("../saves/format.zig").Capture.parse(island.bytes), t.allocator);
    defer s.deinit();
    try @import("../game/simulation/command.zig").load(&s, @import("content").file("examples/operations.json"));
    while (s.time.tick < 1100) try s.step();
    const h = s.ops.at(30, 0).?.duty.person;
    try s.submit(.{ .owner = .{ .take = h } });
    s.time.pause();
    const tick = s.time.tick;
    var paused = @import("../game/player/owner_ride.zig").PausedDrive{};
    var l = Listening{};
    _ = try l.hear(&s, 0.5, &.{});
    try t.expectEqual(0, l.frame.engines.count);
    // Leave a second engine within earshot, frozen in mid-trip.
    const other = s.population.?.registry.get(s.ops.at(29, 0).?.duty.person).?;
    other.vx = 4;
    try steer(&s, .{ .forward = -1, .ticks = 900 });
    for (0..10) |_| {
        try paused.update(&s, 100_000_000, true);
        _ = try l.hear(&s, 0.1, &.{});
        try t.expectEqual(1, l.frame.engines.count);
        try t.expect(l.loop(.engine_truck));
    }
    try t.expect(s.owner.velocity < -1);
    const truck = l.frame.engines.rows[0].key;
    // Rendering can run faster than the motor's 60 Hz. A menu, though,
    // leaves the same velocity in memory with no further movement.
    _ = try l.hear(&s, 0.006, &.{});
    try t.expect(l.loop(.engine_truck));
    try paused.update(&s, 100_000_000, false);
    _ = try l.hear(&s, 0.1, &.{});
    try t.expectEqual(0, l.frame.engines.count);
    try steer(&s, .{ .forward = 1, .ticks = 900 });
    try paused.update(&s, 100_000_000, true);
    _ = try l.hear(&s, 0.1, &.{});
    try t.expect(l.loop(.engine_truck));
    try steer(&s, .{});
    for (0..10) |_| try paused.update(&s, 100_000_000, true);
    _ = try l.hear(&s, 1, &.{});
    try t.expectEqual(0, s.owner.velocity);
    try t.expectEqual(0, l.frame.engines.count);
    try t.expectEqual(tick, s.time.tick);
    other.vx = 0;
    s.time.unpause();
    s.time.tick += 1;
    _ = try l.hear(&s, 0.067, &.{});
    // Buses resume the same sound, but the parked truck must stay quiet.
    for (l.frame.engines.rows[0..l.frame.engines.count]) |e| try t.expect(e.key != truck);
}

test "sound: compare accepted messages, coin thresholds and successive lightning strikes" {
    const sim = @import("../game/simulation/simulation.zig");
    const park = @import("park");
    const scene = @import("../presentation/audio/scene.zig");
    defer park.world.shutdown();
    var data = try @import("../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    const island = try @import("../world/island.zig").create(t.allocator, &data, 12345, 128);
    defer t.allocator.free(island.bytes);
    var s = try sim.Simulation.init(try @import("../saves/format.zig").Capture.parse(island.bytes), t.allocator);
    defer s.deinit();
    const orbit = .{ .target = @as(mix.Vec, @splat(0)), .distance = @as(f32, 4), .yaw = @as(f32, 0), .pitch = @as(f32, 0) };
    const o = try t.allocator.create(scene.Observer);
    defer t.allocator.destroy(o);
    o.* = .{};
    var q = mix.Queue{};
    _ = o.observe(&q, .{}, &s, orbit, 0);
    // Same paused receipt, two independent cooldowns and one-second
    // boundary as the 0.3.1 sound_events.gd probe.
    const Receipt = struct { f64, i64, ?sound.Cue, bool };
    for ([_]Receipt{
        .{ 0, 1499, null, false }, .{ 0, 1500, .ui_coins_in, false },   .{ 1, 1500, null, false },     .{ 2, 1500, .ui_coins_in, false },
        .{ 2, -999, null, false }, .{ 2, -1000, .ui_coins_out, false }, .{ 2.99, -1000, null, false }, .{ 3, -1000, .ui_coins_out, false },
        .{ 4, 1500, null, true },  .{ 5, 0, null, false },
    }) |item| {
        o.now = item[0];
        s.economy.?.cash += item[1];
        s.time.paused = item[3];
        q = .{};
        _ = o.observe(&q, .{}, &s, orbit, 0);
        try t.expectEqual(item[2], q.ui);
    }
    var near: usize = 0;
    for (0..64) |_| {
        o.event(.{ .kind = .lightning, .tick = s.time.tick });
        const delay = o.thunder - o.now;
        try t.expect(delay >= 0.2 and delay <= 3.5);
        const close = delay < 1.2;
        if (close) near += 1;
        q = .{};
        o.now = o.thunder - 0.001;
        _ = o.observe(&q, .{}, &s, orbit, 0);
        try t.expectEqual(0, q.n);
        o.now = o.thunder;
        _ = o.observe(&q, .{}, &s, orbit, 0);
        _ = o.observe(&q, .{}, &s, orbit, 0);
        try t.expectEqual(1, q.n);
        try t.expectEqual(if (close) sound.Cue.thunder_near else sound.Cue.thunder_far, q.shots[0].cue);
    }
    try t.expect(near > 0 and near < 64);
    o.event(.{ .kind = .lightning, .tick = s.time.tick });
    q = .{};
    _ = o.observe(&q, .{ .mute = true }, &s, orbit, 0);
    _ = o.observe(&q, .{}, &s, orbit, 4);
    try t.expectEqual(0, q.n);

    var host = @import("../presentation/audio/audio.zig").Audio{};
    defer host.deinit();
    try t.expect(SDL_SetHintWithPriority("SDL_AUDIO_DRIVER", "dummy", 2));
    host.init(t.allocator, t.io, assets());
    try t.expect(host.enabled());
    host.frame(.{}, &s, orbit);
    const ctx = host.ctx.?;
    const Message = struct { f64, @import("../game/simulation/events.zig").Kind, ?sound.Cue };
    for ([_]Message{
        .{ 0, .rejected, .ui_deny },        .{ 0, .fence_damaged, null }, .{ 1, .fence_damaged, .msg_warn },
        .{ 1, .death, .msg_alert },         .{ 3.99, .death, null },      .{ 4, .death, .msg_alert },
        .{ 4, .objective, .msg_objective }, .{ 5, .requested, null },     .{ 6, .building_started, null },
    }) |entry| {
        ctx.queue = .{};
        ctx.observer.now = 30 + entry[0];
        host.event(.{ .tick = s.time.tick, .kind = entry[1] }, false);
        try t.expectEqual(entry[2], ctx.queue.ui);
    }
    host.event(.{ .tick = s.time.tick, .kind = .fence_damaged, .history_only = true }, false);
    try t.expectEqual(null, ctx.queue.ui);
    host.ui(.objective);
    host.ui(.alert);
    host.ui(.coins_in);
    try t.expectEqual(.msg_alert, ctx.queue.ui.?);
}
