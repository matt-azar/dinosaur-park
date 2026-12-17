//! A fixed pool mixes one interleaved stereo stream. The audio callback
//! sees only these numbers and immutable sample buffers. It never opens a
//! file, allocates a voice or reads the simulation.
const std = @import("std");
const sound = @import("../sound.zig");
const library = @import("library.zig");
const Cue = sound.Cue;
const Clip = library.Clip;
const Bank = library.Bank;
pub const rate = 44100;
pub const layers = [_]Cue{ .amb_wind, .amb_birds, .amb_night, .amb_jungle, .amb_surf, .amb_rain, .amb_crowd, .amb_fountain };
pub const Speech = enum { conversation, remark, adviser };
pub const Vec = [3]f32;
const Gain = struct {
    l: f32 = 1,
    r: f32 = 1,

    fn scaled(g: Gain, k: f32) Gain {
        return .{ .l = g.l * k, .r = g.r * k };
    }
};

pub fn squared(p: Vec, q: Vec) f32 {
    const x = p[0] - q[0];
    const y = p[1] - q[1];
    const z = p[2] - q[2];
    return x * x + y * y + z * z;
}

pub const Listener = struct {
    pos: Vec = @splat(0),
    right: Vec = .{ 1, 0, 0 },

    fn spatial(self: Listener, where: Vec, reach: f32) Gain {
        if (reach <= 0) return .{};
        const d = @sqrt(squared(self.pos, where));
        if (d >= reach) return .{ .l = 0, .r = 0 };
        if (d < 0.001) return .{};
        const pan = std.math.clamp(((where[0] - self.pos[0]) * self.right[0] + (where[2] - self.pos[2]) * self.right[2]) / d, -1, 1);
        const attenuation = @min(1, reach * 0.12 / d) * (1 - d / reach);
        return .{ .l = attenuation * @sqrt(1 - pan), .r = attenuation * @sqrt(1 + pan) };
    }
};

pub const Emitter = struct {
    key: u64,
    cue: Cue,
    pos: Vec,
    pitch: f32 = 1,
    volume: f32 = 1,
};

pub const LoopSet = struct {
    count: u8 = 0,
    rows: [6]Emitter = undefined,
    distance: [6]f32 = undefined,

    pub fn add(self: *LoopSet, listener: Listener, e: Emitter) void {
        const reach = e.cue.spec().reach;
        const d = squared(listener.pos, e.pos);
        if (d >= reach * reach or (self.count == self.rows.len and d >= self.distance[self.count - 1])) return;
        var i: usize = @min(self.count, self.rows.len - 1);
        while (i > 0 and self.distance[i - 1] > d) : (i -= 1) {
            self.rows[i] = self.rows[i - 1];
            self.distance[i] = self.distance[i - 1];
        }
        self.rows[i] = e;
        self.distance[i] = d;
        self.count = @min(self.count + 1, self.rows.len);
    }
};

pub const Frame = struct {
    listener: Listener = .{},
    menu: bool = true,
    settings: sound.Settings = .{},
    ambient: [layers.len]f32 = @splat(0),
    fountain: Vec = @splat(0),
    engines: LoopSet = .{},
};

pub const Shot = struct {
    cue: Cue,
    roar: ?u32 = null,
    pos: Vec,
    db: f32 = 0,
    pitch: f32 = 1,
};

pub const Queue = struct {
    ui: ?Cue = null,
    preview: ?Cue = null,
    clicks: f32 = 1,
    n: u8 = 0,
    shots: [32]Shot = undefined,

    pub fn request(self: *Queue, ui: sound.Ui) void {
        const c = ui.sound();
        if (self.ui == null or self.ui.?.spec().priority <= c.spec().priority) self.ui = c;
    }

    pub fn add(self: *Queue, shot: Shot) void {
        if (self.n >= self.shots.len) return;
        self.shots[self.n] = shot;
        self.n += 1;
    }
};

const Slot = struct {
    clip: Clip = .{},
    bus: sound.Bus = .effects,
    index: f64 = 0,
    pitch: f32 = 1,
    gain: Gain = .{},
    pos: ?Vec = null,
    reach: f32 = 0,
    score: f32 = 0,
    owner: ?u64 = null,
    cue: ?Cue = null,
    cycle: bool = false,
    amp: f32 = 1,
    want: f32 = 1,
    fade: f32 = 0,

    fn playing(s: *const Slot) bool {
        return s.clip.samples.len != 0;
    }

    fn start(bank: *const Bank, c: Cue, pitch: f32) Slot {
        const spec = c.spec();
        return .{ .clip = bank.get(c), .bus = spec.bus, .cue = c, .gain = .{ .l = sound.db(spec.level), .r = sound.db(spec.level) }, .reach = spec.reach, .pitch = pitch };
    }

    fn render(s: *Slot, out: []f32, frame: *const Frame) void {
        if (!s.playing()) return;
        const volume = frame.settings.gain(s.bus);
        const scale = if (s.pos) |p| frame.listener.spatial(p, s.reach) else Gain{};
        const left = s.gain.l * scale.l * volume;
        const right = s.gain.r * scale.r * volume;
        const frames = s.clip.frames();
        const size: f64 = @floatFromInt(frames);
        const step = @as(f64, @floatFromInt(s.clip.rate)) * s.pitch / rate;
        const channels = s.clip.channels;
        const data = s.clip.samples;
        const amount = @as(f32, @floatFromInt(out.len / 2));
        const delta = if (s.fade > 0) std.math.clamp(s.want - s.amp, -amount / (rate * s.fade), amount / (rate * s.fade)) else s.want - s.amp;
        const end = s.amp + delta;
        const change = delta / amount;
        if ((end == 0 and s.amp == 0) or volume == 0 or (left == 0 and right == 0)) {
            s.index += step * amount;
            if (s.index >= size) {
                if (s.cycle) s.index = @mod(s.index, size) else s.clip = .{};
            }
            s.amp = end;
            return;
        }
        for (0..out.len / 2) |i| {
            const base: usize = @intFromFloat(s.index);
            const next = if (base + 1 < frames) base + 1 else if (s.cycle) @as(usize, 0) else base;
            const fraction: f32 = @floatCast(s.index - @as(f64, @floatFromInt(base)));
            const a = base * channels;
            const b = next * channels;
            const l = data[a] + (data[b] - data[a]) * fraction;
            const r = if (channels == 1) l else data[a + 1] + (data[b + 1] - data[a + 1]) * fraction;
            out[2 * i] += l * left * s.amp;
            out[2 * i + 1] += r * right * s.amp;
            s.amp += change;
            s.index += step;
            if (s.index >= size) {
                if (!s.cycle) {
                    s.clip = .{};
                    return;
                }
                while (s.index >= size) s.index -= size;
            }
        }
        s.amp = end;
    }
};

pub const Mixer = struct {
    frame: Frame = .{},
    clicks: [3]Slot = @splat(.{}),
    next_ui: usize = 0,
    spatial: [14]Slot = @splat(.{}),
    engines: [6]Slot = @splat(.{}),
    ambient: [layers.len]Slot = @splat(.{}),
    music: Slot = .{},
    voices: [3]Slot = @splat(.{}),
    stolen: u64 = 0,
    culled: u64 = 0,
    played: u64 = 0,
    roars: [14]?u32 = @splat(null),

    fn ui(self: *Mixer, bank: *const Bank, c: Cue, pitch: f32, preview: bool) void {
        var value = Slot.start(bank, c, pitch);
        if (!value.playing()) return;
        if (preview) value.clip.samples = value.clip.samples[0..@min(value.clip.samples.len, value.clip.rate * value.clip.channels)];
        self.clicks[self.next_ui] = value;
        self.next_ui = (self.next_ui + 1) % self.clicks.len;
    }

    fn effect(self: *Mixer, bank: *const Bank, q: Shot) void {
        const c = q.cue;
        const spec = c.spec();
        const distance = if (spec.reach == 0) 0 else @sqrt(squared(q.pos, self.frame.listener.pos)) / spec.reach;
        if (distance >= 1 or bank.get(c).samples.len == 0) {
            self.culled += 1;
            return;
        }
        const score = @as(f32, @floatFromInt(spec.priority)) * 10 + q.db * 0.3 - distance * 10;
        var target: usize = 0;
        for (&self.spatial, 0..) |*v, i| {
            if (!v.playing()) {
                target = i;
                break;
            }
            if (v.score < self.spatial[target].score) target = i;
        }
        const slot = &self.spatial[target];
        if (slot.playing()) {
            if (slot.score > score) {
                self.culled += 1;
                return;
            }
            self.stolen += 1;
        }
        if (self.frame.settings.gain(.effects) > 0) self.roars[target] = q.roar;
        slot.* = Slot.start(bank, c, q.pitch);
        slot.gain = slot.gain.scaled(sound.db(q.db));
        slot.pos = q.pos;
        slot.score = score;
        self.played += 1;
    }

    fn loops(self: *Mixer, bank: *const Bank) void {
        for (&self.ambient, layers, self.frame.ambient) |*slot, c, amp| {
            if (!slot.playing() and amp > 0) {
                slot.* = Slot.start(bank, c, 1);
                slot.cycle = true;
                slot.amp = 0;
                slot.fade = 1.5;
            }
            slot.want = if (self.frame.menu) 0 else amp;
            if (c == .amb_fountain) slot.pos = self.frame.fountain;
        }
        const list = &self.frame.engines;
        // Keep each loop's phase when its distance ranking changes.
        // The same helicopter can have two emitters on its handle.
        var retained: [6]bool = @splat(false);
        for (&self.engines) |*slot| {
            slot.want = 0;
            if (self.frame.menu or !slot.playing()) continue;
            for (list.rows[0..list.count], 0..) |e, i| {
                if (slot.owner != e.key or slot.cue != e.cue) continue;
                slot.want = e.volume;
                slot.pos = e.pos;
                slot.pitch = e.pitch;
                retained[i] = true;
                break;
            }
        }
        if (self.frame.menu) return;
        for (list.rows[0..list.count], 0..) |e, i| {
            if (retained[i]) continue;
            for (&self.engines) |*slot| {
                if (slot.want > 0 and slot.playing()) continue;
                slot.* = Slot.start(bank, e.cue, e.pitch);
                slot.cycle = true;
                slot.owner = e.key;
                slot.pos = e.pos;
                slot.amp = 0;
                slot.want = e.volume;
                // Bursts start and stop with the trigger, much faster
                // than a vehicle spools up. Keep a short anti-click ramp.
                slot.fade = if (e.cue == .minigun) 0.01 else 0.22;
                break;
            }
        }
    }

    pub fn apply(self: *Mixer, bank: *const Bank, frame: Frame, queue: *const Queue) void {
        if (frame.menu and !self.frame.menu) {
            self.voices = @splat(.{});
            self.spatial = @splat(.{});
        }
        self.roars = @splat(null);
        self.frame = frame;
        self.loops(bank);
        if (!frame.settings.manager_voice) self.voices[@backingInt(Speech.adviser)] = .{};
        if (!frame.settings.guest_remarks) self.voices[@backingInt(Speech.remark)] = .{};
        if (frame.settings.mute) return;
        if (queue.preview) |c| self.ui(bank, c, 1, true) else if (queue.ui) |c| self.ui(bank, c, if (c == .ui_click) queue.clicks else 1, false);
        for (queue.shots[0..queue.n]) |q| self.effect(bank, q);
    }

    pub fn speaking(self: *const Mixer, slot: Speech) bool {
        return self.voices[@backingInt(slot)].playing();
    }

    pub fn say(self: *Mixer, slot: Speech, clip: Clip, pos: ?Vec, pitch: f32) void {
        // A player response and a headline outrank unsolicited speech.
        // Even if both arrive during a remark, never mix a third voice.
        if (slot == .remark and (self.speaking(.adviser) or self.speaking(.conversation))) return;
        if ((slot == .adviser and self.speaking(.conversation)) or (slot == .conversation and self.speaking(.adviser))) {
            self.voices[@backingInt(Speech.remark)] = .{};
        }
        const v = sound.db(switch (slot) {
            .adviser => -1,
            .conversation => 1,
            .remark => -2,
        });
        self.voices[@backingInt(slot)] = .{ .clip = clip, .bus = .speech, .gain = .{ .l = v, .r = v }, .pos = pos, .reach = 30, .pitch = pitch };
    }

    fn soundtrack(self: *Mixer, bank: *const Bank) void {
        const opts = self.frame.settings;
        const wanted: ?Cue = if (opts.mute) null else if (self.frame.menu) .music_menu else if (opts.music) .music_loop else null;
        if (self.music.cue != wanted and (!self.music.playing() or self.music.amp <= 1e-6)) {
            const fading = self.music.playing();
            self.music = .{};
            if (wanted) |c| {
                self.music = Slot.start(bank, c, 1);
                self.music.amp = if (fading) 0 else 1;
                self.music.cycle = true;
                self.music.fade = 1.5;
            }
        }
        self.music.want = if (self.music.cue == wanted) 1 else 0;
    }

    pub fn render(self: *Mixer, bank: *const Bank, out: []f32) void {
        std.debug.assert(out.len > 0 and out.len % 2 == 0);
        @memset(out, 0);
        self.soundtrack(bank);
        self.music.render(out, &self.frame);
        inline for (.{ "clicks", "spatial", "engines", "ambient", "voices" }) |group| {
            for (&@field(self, group)) |*v| v.render(out, &self.frame);
        }
        for (out) |*sample| sample.* = std.math.clamp(sample.*, -1, 1);
    }
};
