//! Public viewer bridge. No device, file or worker exists until the
//! interactive host calls init. The callback never touches a Simulation.
const std = @import("std");
const sound = @import("sound.zig");
const speech = @import("../../game/advisers/speech.zig");
const conversations = @import("../../game/advisers/conversations.zig");
const files = @import("library.zig");
const scene = @import("scene.zig");
const mix = @import("mixer.zig");
const builtin = @import("builtin");
// Unit tests drive the full scene with the portable input adapter. Use its
// clock and single-threaded mixer too, unless the test linked native SDL.
const portable = @import("../rendering/host.zig").bridged or (builtin.is_test and !@hasDecl(@import("sdl"), "SDL_InitSubSystem"));
const sdl = if (portable) @import("../../web/audio.zig") else @import("../platform/audio_device.zig");
const events = @import("../../game/simulation/events.zig");
const tips = @import("../../game/advisers/advisers.zig");
const notices = @import("../../game/simulation/park_log.zig");
const Simulation = @import("../../game/simulation/simulation.zig").Simulation;
const Handle = @import("../../game/simulation/entities.zig").Handle;
const Text = []const u8;
const Allocator = std.mem.Allocator;

const Recent = struct { base: Text, day: u64 };

/// What asked for a line, so a clip that fails to decode on the worker is
/// handled as a failed play was: a remark retries soon, a talk ends.
const Origin = enum { plain, remark, chat };

/// One spoken line decoded on a worker thread. Decoding takes 10 to 60 ms
/// a line, so the frame only starts the job and installs the finished
/// clip in a later frame (`collect`). The index and decoder outlive every
/// job: `destroy` joins them first.
const Decode = struct {
    thread: std.Thread = undefined,
    done: std.atomic.Value(bool) = .init(false),
    decoder: *const files.Decoder,
    reply: speech.Reply,
    slot: mix.Speech,
    pos: ?mix.Vec,
    speaker: ?Handle,
    origin: Origin,
    // A newer line for the same slot, leaving the park or a hush: the
    // clip is freed instead of played.
    stale: bool = false,
    result: anyerror!files.Clip = error.Pending,

    fn run(self: *Decode) void {
        defer self.done.store(true, .release);
        const trace = @import("park").trace;
        trace.threadName("Speech decode");
        const zone = trace.zone(@src(), "Speech decode");
        defer zone.end();
        self.result = self.reply.read(self.decoder);
    }
};
const threaded = !builtin.single_threaded;
const Conversation = struct { generation: u32, number: u32, turn: u32 = 0 };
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
    chat: ?conversations.Chat = null,
    chat_at: f64 = 0,
    recent_talks: [24]u64 = @splat(0),
    recent_at: usize = 0,
    turns: std.AutoHashMapUnmanaged(u64, Conversation) = .empty,
    subtitle: [128]u8 = undefined,
    next_message: [4]f64 = @splat(0),
    hello: [2]bool = @splat(false),
    reviewed: ?u64 = null,
    important: [2][7]u64 = @splat(@splat(0)),
    missing: usize = 0,
    decoding: [6]?*Decode = @splat(null),

    fn create(a: Allocator, io: std.Io, root: Text, play_sound: bool) !*Context {
        const self = try a.create(Context);
        errdefer a.destroy(self);
        self.* = .{ .decoder = if (play_sound) try files.Decoder.init(a, io, root) else try files.Decoder.textOnly(a, io, root) };
        self.index = speech.Index.init(&self.decoder) catch null;
        if (!play_sound) return self;
        const count = self.bank.load(&self.decoder);
        self.missing = self.bank.cues.len - count;
        if (count == 0 and self.index == null) return self;
        self.device.open(&self.bank) catch return self;
        self.active = true;
        return self;
    }

    fn destroy(self: *Context) void {
        for (&self.decoding) |*entry| if (entry.*) |job| {
            job.thread.join();
            self.retire(job);
            entry.* = null;
        };
        if (self.active) self.device.close();
        const a = self.decoder.allocator;
        if (self.index) |*index| index.deinit();
        self.turns.deinit(a);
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

    fn turn(self: *Context, h: Handle, number: u32) u32 {
        const id = @as(u64, @backingInt(h.kind)) << 32 | h.index;
        const slot = self.turns.getOrPut(self.decoder.allocator, id) catch return 0;
        const row = slot.value_ptr;
        if (!slot.found_existing or row.generation != h.generation or row.number != number)
            row.* = .{ .generation = h.generation, .number = number };
        defer row.turn +|= 1;
        return row.turn;
    }

    fn speakCard(self: *Context, s: *const Simulation, card: *const tips.Card) void {
        const index = if (self.index) |*i| i else return;
        const line = index.card(s, card) orelse return;
        self.schedule(line, s.economy.?.day);
    }

    // Suppress a burst from a loaded history. When the advisers review the
    // park, voice only a newly raised issue, once per adviser per review.
    fn headlines(self: *Context, s: *const Simulation) void {
        const index = if (self.index) |*i| i else return;
        const book = if (s.economy) |*b| b else return;
        const notes = &s.advisers;
        for ([_]Text{ "dave", "paula" }, [_]Text{ "dave_hello", "paula_hello" }, &self.hello) |voice, greeting, *hired| {
            if (!hired.*) continue;
            hired.* = false;
            if (index.exact(voice, greeting)) |line| self.schedule(line, book.day);
        }
        if (self.reviewed == notes.reviewed) return;
        defer {
            self.reviewed = notes.reviewed;
            self.important = notes.important;
        }
        if (self.reviewed == null or !self.settings.manager_voice or self.settings.mute or s.story.talk != null or s.scenario.mission()) return;
        for (std.enums.values(tips.Role), self.important, notes.important, notes.viewed) |role, prior, now, seen| {
            if (self.advice_count == self.advice_queue.len) break;
            const id = for (now) |candidate| {
                if (candidate != 0 and std.mem.findScalar(u64, &prior, candidate) == null and std.mem.findScalar(u64, &seen, candidate) == null) break candidate;
            } else continue;
            const list = tips.list(s, role);
            for (list.items()) |*item| if (item.id() == id) {
                self.speakCard(s, item);
                break;
            };
        }
    }

    fn play(self: *Context, slot: mix.Speech, phrase: speech.Phrase, pos: ?mix.Vec, speaker: ?Handle) bool {
        return self.playReply(slot, .{ .first = phrase }, pos, speaker);
    }

    fn playReply(self: *Context, slot: mix.Speech, reply: speech.Reply, pos: ?mix.Vec, speaker: ?Handle) bool {
        return self.request(slot, reply, pos, speaker, .plain);
    }

    /// Start decoding a line on a worker. A build without threads, or a
    /// worker that cannot start, decodes in the frame as before.
    fn request(self: *Context, slot: mix.Speech, reply: speech.Reply, pos: ?mix.Vec, speaker: ?Handle, origin: Origin) bool {
        if (!self.active or self.settings.gain(.speech) == 0) return false;
        // The newest line for a slot wins, as when each replaced the last
        // at once.
        self.drop(slot);
        if (threaded) start: {
            const free = for (&self.decoding) |*entry| {
                if (entry.* == null) break entry;
            } else break :start;
            const a = self.decoder.allocator;
            const job = a.create(Decode) catch break :start;
            job.* = .{ .decoder = &self.decoder, .reply = reply, .slot = slot, .pos = pos, .speaker = speaker, .origin = origin };
            job.thread = std.Thread.spawn(.{}, Decode.run, .{job}) catch {
                a.destroy(job);
                break :start;
            };
            free.* = job;
            return true;
        }
        const clip = reply.read(&self.decoder) catch {
            self.missing += 1;
            return false;
        };
        return self.install(slot, clip, pos, speaker, reply.first.pitch);
    }

    /// Exchanging a slot takes constant time and frees the retired sample
    /// only after the callback lets go.
    fn install(self: *Context, slot: mix.Speech, clip: files.Clip, pos: ?mix.Vec, speaker: ?Handle, pitch: f32) bool {
        const i = @backingInt(slot);
        const old = self.speech_buffers[i];
        if (!self.device.lock()) {
            clip.free(self.decoder.allocator);
            return false;
        }
        self.device.mixer.say(slot, clip, pos, pitch);
        self.device.unlock();
        self.speech_buffers[i] = clip;
        self.speakers[i] = speaker;
        old.free(self.decoder.allocator);
        return true;
    }

    /// Play the lines whose workers have finished, in the order asked.
    fn collect(self: *Context) void {
        for (&self.decoding) |*entry| {
            const job = entry.* orelse continue;
            if (!job.done.load(.acquire)) continue;
            job.thread.join();
            entry.* = null;
            if (job.stale) {
                self.retire(job);
                continue;
            }
            const clip = job.result catch {
                self.missing += 1;
                switch (job.origin) {
                    .plain => {},
                    .remark => self.next_remark = 3,
                    .chat => self.endChat(),
                }
                self.retire(job);
                continue;
            };
            job.result = error.Pending;
            const played = self.install(job.slot, clip, job.pos, job.speaker, job.reply.first.pitch);
            if (!played and job.origin == .chat) self.endChat();
            self.retire(job);
        }
    }

    fn retire(self: *Context, job: *Decode) void {
        if (job.result) |clip| clip.free(self.decoder.allocator) else |_| {}
        self.decoder.allocator.destroy(job);
    }

    /// A line still decoding counts as speaking, so nothing else starts
    /// over it.
    fn pending(self: *const Context, slot: mix.Speech) bool {
        for (self.decoding) |entry| if (entry) |job| {
            if (job.slot == slot and !job.stale) return true;
        };
        return false;
    }

    fn drop(self: *Context, slot: ?mix.Speech) void {
        for (self.decoding) |entry| if (entry) |job| {
            if (slot == null or job.slot == slot.?) job.stale = true;
        };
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
        // Two times in three, the guest talks with someone beside them
        // instead of remarking alone.
        const dice = self.observer.random.random();
        if (dice.uintLessThan(u32, 3) != 0) {
            if (conversations.start(index, s, h, dice.int(u64), &self.recent_talks)) |chat| {
                self.recent_talks[self.recent_at] = conversations.hash(chat.talk.id);
                self.recent_at = (self.recent_at + 1) % self.recent_talks.len;
                self.chat = chat;
                self.chat_at = self.observer.now;
                self.next_remark = self.observer.varying(45, 90);
                return;
            }
        }
        const line = index.talk(s, h, 0, true) orelse return;
        if (self.request(.remark, .{ .first = line }, speakerPosition(s, h), h, .remark)) self.next_remark = self.observer.varying(25, 50);
    }

    /// Play a conversation's turns one after another, with a short pause
    /// between speakers. Anything louder, or the owner walking away, ends it.
    fn converse(self: *Context, s: *Simulation, where: mix.Vec, busy: bool, talking: bool) void {
        const chat = if (self.chat) |*c| c else return;
        const index = if (self.index) |*idx| idx else return self.endChat();
        if (busy or self.advice_count != 0 or !self.settings.guest_remarks or !self.observer.on_foot or s.time.paused or s.time.speed > 2) return self.endChat();
        if (talking) {
            self.chat_at = self.observer.now + self.observer.varying(0.2, 0.55);
            return;
        }
        if (self.observer.now < self.chat_at) return;
        const said = chat.step(index) orelse return self.endChat();
        const pos = speakerPosition(s, said.speaker.handle) orelse return self.endChat();
        const dx = pos[0] - where[0];
        const dz = pos[2] - where[2];
        if (dx * dx + dz * dz > 14 * 14 or !self.request(.remark, .{ .first = said.phrase }, pos, said.speaker.handle, .chat)) return self.endChat();
        self.chat_at = self.observer.now + 0.5;
    }

    fn endChat(self: *Context) void {
        self.chat = null;
    }

    fn leavePark(self: *Context) void {
        self.turns.clearRetainingCapacity();
        self.last = @splat(null);
        self.reviewed = null;
        self.next_message = @splat(0);
        self.next_remark = 3;
        self.chat = null;
        self.next_advice = 0;
        self.advice_count = 0;
        self.hello = @splat(false);
        self.speakers = @splat(null);
        self.drop(null);
        self.queue = .{};
        self.observer.leavePark();
        if (!self.active or !self.device.lock()) return;
        defer self.device.unlock();
        self.device.mixer.leavePark();
    }

    fn advance(self: *Context, settings: sound.Settings, sim: ?*Simulation, orbit: anytype) void {
        if (self.observer.park_id != null and (sim == null or self.observer.park_id != sim.?.input.seed or self.observer.tick > sim.?.time.tick)) self.leavePark();
        if (!self.active) {
            // Text still has per-person turns when no stream exists.
            self.observer.park_id = if (sim) |s| s.input.seed else null;
            self.observer.tick = if (sim) |s| s.time.tick else 0;
            return;
        }
        self.settings = settings;
        const now = sdl.SDL_GetTicksNS();
        const dt: f32 = if (self.previous == 0) 0 else @min(1, @as(f32, @floatFromInt(now -| self.previous)) / std.time.ns_per_s);
        self.previous = now;
        self.collect();
        const f = self.observer.observe(&self.queue, settings, sim, orbit, dt);
        if (sim) |s| self.headlines(s);
        if (sim == null or !settings.manager_voice or settings.mute) self.advice_count = 0;
        if (sim == null) self.hello = @splat(false);
        if (!self.device.lock()) return;
        const mixer = &self.device.mixer;
        mixer.apply(&self.bank, f, &self.queue);
        for (mixer.roars) |roar| if (roar) |i| {
            self.observer.animals[i].roar = self.observer.now + 0.15;
        };
        self.follow(sim);
        const manager = mixer.speaking(.adviser) or self.pending(.adviser);
        const remarking = mixer.speaking(.remark) or self.pending(.remark);
        const mixer_talking = mixer.speaking(.conversation) or self.pending(.conversation);
        const chatting = mixer_talking or remarking;
        self.device.unlock();
        self.queue = .{};
        if (manager) self.next_advice = self.observer.now + 1.2;
        if (sim == null or settings.gain(.speech) == 0) return;
        if (self.advice_count != 0 and self.observer.now >= self.next_advice) {
            const line = self.advice_queue[0];
            self.advice_count -= 1;
            if (self.advice_count != 0) self.advice_queue[0] = self.advice_queue[1];
            _ = self.play(.adviser, line, null, null);
        } else if (self.chat != null) {
            self.converse(sim.?, f.listener.pos, manager or mixer_talking, remarking);
        } else self.remark(sim.?, f.listener.pos, dt, manager or chatting);
    }
};

pub const Audio = struct {
    ctx: ?*Context = null,

    pub fn init(self: *Audio, a: Allocator, io: std.Io, root: Text) void {
        if (self.ctx != null) return;
        self.ctx = Context.create(a, io, root, true) catch return;
    }

    /// --mute keeps the dialogue catalog without loading a codec, a sound
    /// clip, the music bank or opening a device.
    pub fn initText(self: *Audio, a: Allocator, io: std.Io, root: Text) void {
        if (self.ctx != null) return;
        self.ctx = Context.create(a, io, root, false) catch return;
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

    pub fn event(self: Audio, e: events.Event, reserve: bool) void {
        const ctx = self.ctx orelse return;
        if (!ctx.active) return;
        ctx.observer.event(e);
        // Hunting already has an impact cue. The per-tick death counter
        // belongs to park management, including deaths with no shooter.
        // Keep real casualties, a lost mission and the player's own death.
        if (reserve and e.kind == .death and (e.subject == null or e.subject.?.kind == .dinosaur)) return;
        if (e.kind == .hired) {
            if (std.mem.eql(u8, e.detail, "manager")) ctx.hello[0] = true;
            if (std.mem.eql(u8, e.detail, "paleontologist")) ctx.hello[1] = true;
        }
        if (e.kind == .objective or e.kind == .scenario_won) return self.ui(.objective);
        if (e.history_only or e.kind == .building_started) return;
        const style = notices.style(e.kind, e.detail) orelse return;
        if (style.minor) return;
        const at = &ctx.next_message[@backingInt(style.level)];
        if (ctx.observer.now < at.*) return;
        at.* = ctx.observer.now + switch (style.level) {
            .alert => @as(f64, 3),
            .info => 2,
            .good, .warning => 1,
        };
        self.ui(switch (style.level) {
            .alert => .alert,
            .warning => if (e.kind == .rejected) .deny else .warn,
            .good => .good,
            .info => .info,
        });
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

    pub fn card(self: Audio, s: *const Simulation, chosen: *const tips.Card) void {
        const ctx = self.ctx orelse return;
        ctx.speakCard(s, chosen);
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

    /// Non-story employees have recorded greetings. Use a turn per counter
    /// and post, just as we do for staff on the paths. The extra fact is text only.
    pub fn greeting(self: Audio, who: @import("../../game/buildings/rooms.zig").Attendant) ?Text {
        const ctx = self.ctx orelse return null;
        const index = if (ctx.index) |*i| i else return null;
        const turn = ctx.turn(.{ .kind = .staff, .index = 0x100000 + who.slot, .generation = who.lot }, who.lot);
        const number = @as(u64, who.lot) + who.slot;
        var key: [64]u8 = undefined;
        const id = std.fmt.bufPrint(&key, "desk_{s}", .{who.role}) catch return null;
        const line = index.pick(if (who.female) "f1" else "m2", id, turn + number % 5) orelse return null;
        _ = ctx.play(.conversation, line, who.pos, null);
        return line.text;
    }

    /// The words are available even when the device is muted or absent.
    /// Copy the returned subtitle before requesting the next reply.
    pub fn reply(self: Audio, s: *Simulation, h: Handle, detail: Text) ?Text {
        const ctx = self.ctx orelse return null;
        const index = if (ctx.index) |*i| i else return null;
        const e = (if (s.population) |*pop| pop.registry.get(h) else null) orelse return null;
        const line = index.reply(s, h, ctx.turn(h, e.number), detail) orelse return null;
        _ = ctx.playReply(.conversation, line, Context.speakerPosition(s, h), h);
        return line.subtitle(&ctx.subtitle);
    }

    /// Call after a successful replacement, even if both saves have
    /// identical seeds, ticks and entity handles.
    pub fn leavePark(self: Audio) void {
        if (self.ctx) |ctx| ctx.leavePark();
    }

    pub fn hush(self: Audio) void {
        const ctx = self.ctx orelse return;
        ctx.drop(.conversation);
        if (!ctx.active or !ctx.device.lock()) return;
        ctx.device.mixer.voices[@backingInt(mix.Speech.conversation)] = .{};
        ctx.speakers[@backingInt(mix.Speech.conversation)] = null;
        ctx.device.unlock();
    }
};
