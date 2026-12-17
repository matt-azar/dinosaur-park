//! Public viewer bridge. No device, file or worker exists until the
//! interactive host calls init. The callback never touches a Simulation.
const std = @import("std");
const sound = @import("../sound.zig");
const speech = @import("../speech.zig");
const files = @import("../sound/library.zig");
const scene = @import("../sound/scene.zig");
const mix = @import("../sound/mixer.zig");
const sdl = @import("audio_device.zig");
const events = @import("../events.zig");
const Simulation = @import("../simulation.zig").Simulation;
const Handle = @import("../entities.zig").Handle;
const Text = []const u8;
const Allocator = std.mem.Allocator;

const Recent = struct { base: Text, day: u64 };
const Context = struct {
    decoder: files.Decoder,
    index: ?speech.Index = null,
    device: sdl.Device = undefined,
    active: bool = false,
    bank: files.Bank = .{},
    observer: scene.Observer = .{},
    queue: mix.Queue = .{},
    settings: sound.Settings = .{},
    previous: u64 = 0,
    speech_buffers: [3]files.Clip = @splat(.{}),
    speakers: [3]?Handle = @splat(null),
    advice_queue: [2]speech.Phrase = undefined,
    advice_count: usize = 0,
    last: [64]?Recent = @splat(null),
    index_last: usize = 0,
    next_advice: f64 = 0,
    next_remark: f32 = 3,
    missing: usize = 0,

    fn create(a: Allocator, io: std.Io, root: Text) !*Context {
        const self = try a.create(Context);
        errdefer a.destroy(self);
        self.* = .{ .decoder = try files.Decoder.init(a, io, root) };
        self.index = speech.Index.init(&self.decoder) catch null;
        const count = self.bank.load(&self.decoder);
        self.missing = self.bank.cues.len - count;
        if (count == 0 and self.index == null) return self;
        self.device.open(&self.bank) catch return self;
        self.active = true;
        return self;
    }

    fn destroy(self: *Context) void {
        if (self.active) self.device.close();
        const a = self.decoder.allocator;
        if (self.index) |*index| index.deinit();
        for (self.speech_buffers) |clip| clip.free(a);
        self.bank.deinit(a);
        self.decoder.deinit();
        a.destroy(self);
    }

    fn schedule(self: *Context, phrase: speech.Phrase, day: u64) void {
        if (!self.active or !self.settings.manager_voice or self.settings.mute or self.advice_count == self.advice_queue.len) return;
        const base = phrase.base();
        for (self.last) |entry| if (entry) |prev| {
            if (day >= prev.day and day - prev.day < 2 and std.mem.eql(u8, base, prev.base)) return;
        };
        self.advice_queue[self.advice_count] = phrase;
        self.advice_count += 1;
        self.last[self.index_last] = .{ .base = base, .day = day };
        self.index_last = (self.index_last + 1) % self.last.len;
    }

    fn play(self: *Context, slot: mix.Speech, phrase: speech.Phrase, pos: ?mix.Vec, speaker: ?Handle) bool {
        if (!self.active or self.settings.gain(.speech) == 0) return false;
        // Decode before taking the lock. Exchanging a slot takes constant
        // time and frees the retired sample only after the callback lets go.
        const clip = phrase.read(&self.decoder) catch {
            self.missing += 1;
            return false;
        };
        const i = @backingInt(slot);
        const old = self.speech_buffers[i];
        if (!self.device.lock()) {
            clip.free(self.decoder.allocator);
            return false;
        }
        self.device.mixer.say(slot, clip, pos, phrase.pitch);
        self.device.unlock();
        self.speech_buffers[i] = clip;
        self.speakers[i] = speaker;
        old.free(self.decoder.allocator);
        return true;
    }

    fn speakerPosition(s: *Simulation, h: Handle) ?mix.Vec {
        const pop = if (s.population) |*p| p else return null;
        const e = pop.registry.get(h) orelse return null;
        var p = scene.point(e);
        p[1] += 1.5;
        return p;
    }

    // Called with the stream locked. Sampling a handle is a bounds check,
    // generation check and row access. Detached speakers fall silent.
    fn follow(self: *Context, sim: ?*Simulation) void {
        for (&self.device.mixer.voices, &self.speakers) |*v, *speaker| {
            const h = speaker.* orelse continue;
            v.pos = if (sim) |s| speakerPosition(s, h) else null;
            if (v.pos == null or v.clip.samples.len == 0) {
                v.* = .{};
                speaker.* = null;
            }
        }
    }

    fn remark(self: *Context, s: *Simulation, where: mix.Vec, dt: f32, busy: bool) void {
        if (!self.settings.guest_remarks or !self.observer.on_foot or s.time.paused or s.time.speed > 2) return;
        const index = if (self.index) |*idx| idx else return;
        self.next_remark -= dt;
        if (self.next_remark > 0) return;
        self.next_remark = 3;
        if (busy or self.advice_count != 0) return;
        // Reservoir sampling avoids allocating a list of nearby guests.
        var n: u32 = 0;
        var selected: ?Handle = null;
        const pop = if (s.population) |*p| p else return;
        for (s.visits.parties.items) |*party| for (party.members[0..party.size]) |person| {
            const e = pop.registry.get(person.handle) orelse continue;
            if (!e.visible or @abs(e.x - where[0]) >= 7 or @abs(e.z - where[2]) >= 7) continue;
            n += 1;
            if (self.observer.random.random().uintLessThan(u32, n) == 0) selected = person.handle;
        };
        const h = selected orelse return;
        const line = index.talk(s, h, 0, true) orelse return;
        if (self.play(.remark, line, speakerPosition(s, h), h)) self.next_remark = self.observer.varying(22, 45);
    }

    fn advance(self: *Context, settings: sound.Settings, sim: ?*Simulation, orbit: anytype) void {
        if (!self.active) return;
        const now = sdl.SDL_GetTicksNS();
        const dt: f32 = if (self.previous == 0) 0 else @min(1, @as(f32, @floatFromInt(now -| self.previous)) / std.time.ns_per_s);
        self.previous = now;
        self.settings = settings;
        const f = self.observer.observe(&self.queue, settings, sim, orbit, dt);
        if (sim == null or !settings.manager_voice or settings.mute) self.advice_count = 0;
        if (sim == null) self.last = @splat(null);
        if (!self.device.lock()) return;
        const mixer = &self.device.mixer;
        mixer.apply(&self.bank, f, &self.queue);
        for (mixer.roars) |roar| if (roar) |i| {
            self.observer.animals[i].roar = self.observer.now + 0.15;
        };
        self.follow(sim);
        const manager = mixer.speaking(.adviser);
        const chatting = mixer.speaking(.conversation) or mixer.speaking(.remark);
        self.device.unlock();
        self.queue = .{};
        if (manager) self.next_advice = self.observer.now + 1.2;
        if (sim == null or settings.gain(.speech) == 0) return;
        if (self.advice_count != 0 and self.observer.now >= self.next_advice) {
            const line = self.advice_queue[0];
            self.advice_count -= 1;
            if (self.advice_count != 0) self.advice_queue[0] = self.advice_queue[1];
            _ = self.play(.adviser, line, null, null);
        } else self.remark(sim.?, f.listener.pos, dt, manager or chatting);
    }
};

pub const Audio = struct {
    ctx: ?*Context = null,

    pub fn init(self: *Audio, a: Allocator, io: std.Io, root: Text) void {
        if (self.ctx != null) return;
        self.ctx = Context.create(a, io, root) catch return;
    }

    pub fn deinit(self: *Audio) void {
        if (self.ctx) |ctx| ctx.destroy();
        self.ctx = null;
    }

    pub fn enabled(self: Audio) bool {
        return if (self.ctx) |ctx| ctx.active else false;
    }

    pub fn missing(self: Audio) usize {
        return if (self.ctx) |ctx| ctx.missing else 0;
    }

    pub fn frame(self: Audio, settings: sound.Settings, sim: ?*Simulation, orbit: anytype) void {
        if (self.ctx) |ctx| ctx.advance(settings, sim, orbit);
    }

    pub fn poses(self: Audio, models: anytype) void {
        if (self.ctx) |ctx| if (ctx.active) ctx.observer.poses(models);
    }

    pub fn event(self: Audio, e: events.Event) void {
        const ctx = self.ctx orelse return;
        ctx.observer.event(e);
        switch (e.kind) {
            .rejected => self.ui(.deny),
            .objective => self.ui(.objective),
            .emergency, .fence_broken => self.ui(.alert),
            .storm_warning, .breakdown, .overdrawn, .expired, .hatch_failed => self.ui(.warn),
            .genome_ready, .genome_complete, .study_completed, .project_completed, .hatchling_ready => self.ui(.good),
            else => {},
        }
    }

    pub fn ui(self: Audio, cue: sound.Ui) void {
        if (self.ctx) |ctx| ctx.queue.request(cue);
    }

    pub fn preview(self: Audio, bus: sound.Bus) void {
        const ctx = self.ctx orelse return;
        ctx.queue.preview = switch (bus) {
            .effects => .honk_hadrosaur,
            .ambience => .thunder_far,
            .music => .music_loop,
            .ui => .msg_good,
            .speech => {
                self.say("f1", "greet", null);
                return;
            },
        };
    }

    pub fn advice(self: Audio, key: Text, day: u64) void {
        const ctx = self.ctx orelse return;
        const index = if (ctx.index) |*i| i else return;
        ctx.schedule(index.advice(key, day) orelse return, day);
    }

    /// Explicit strings from the cast or story are checked against the
    /// recording index before attempting to build a file path.
    pub fn say(self: Audio, voice: Text, id: Text, where: ?mix.Vec) void {
        const ctx = self.ctx orelse return;
        const index = if (ctx.index) |*i| i else return;
        _ = ctx.play(.conversation, index.exact(voice, id) orelse return, where, null);
    }

    /// Text is borrowed until deinit. No sound driver or clip is required
    /// for the subtitle to be returned from an available speech index.
    pub fn talk(self: Audio, s: *Simulation, h: Handle, turn: u32) ?Text {
        const ctx = self.ctx orelse return null;
        const index = if (ctx.index) |*i| i else return null;
        const line = index.talk(s, h, turn, false) orelse return null;
        _ = ctx.play(.conversation, line, Context.speakerPosition(s, h), h);
        return line.text;
    }

    pub fn hush(self: Audio) void {
        const ctx = self.ctx orelse return;
        ctx.advice_count = 0;
        if (!ctx.active or !ctx.device.lock()) return;
        ctx.device.mixer.voices = @splat(.{});
        ctx.device.unlock();
    }
};
