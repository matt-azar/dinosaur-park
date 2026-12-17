//! Decode existing Vorbis clips once on the host side. No decoder runs
//! on the device thread. A PCM export of the same directory tree works
//! on a machine without a Vorbis decoder.
const std = @import("std");
const builtin = @import("builtin");
const executable = @import("root");
const compact = @hasDecl(executable, "compact_audio") and executable.compact_audio;
const Cue = @import("../sound.zig").Cue;
const Allocator = std.mem.Allocator;
const Text = []const u8;

pub const Clip = struct {
    samples: []const f32 = &.{},
    channels: u8 = 1,
    rate: u32 = 44100,

    pub fn frames(c: Clip) usize {
        return c.samples.len / c.channels;
    }

    pub fn free(c: Clip, a: Allocator) void {
        a.free(c.samples);
    }
};

const Info = extern struct {
    frames: i64 = 0,
    rate: c_int = 0,
    channels: c_int = 0,
    format: c_int = 0,
    sections: c_int = 0,
    seekable: c_int = 0,
};

// The Windows and web targets have no std.DynLib loader in this Zig
// version. Their prepared WAVs use the same PCM reader as the other builds.
const can_load = !compact and builtin.link_libc and builtin.os.tag != .windows and !builtin.cpu.arch.isWasm();
const Source = opaque {};
const Sndfile = struct {
    lib: std.DynLib,
    open: *const fn ([*:0]const u8, c_int, *Info) callconv(.c) ?*Source,
    read: *const fn (*Source, [*]f32, i64) callconv(.c) i64,
    close: *const fn (*Source) callconv(.c) c_int,

    fn init() ?Sndfile {
        if (!can_load) return null;
        const name = switch (builtin.os.tag) {
            .macos => "libsndfile.1.dylib",
            else => "libsndfile.so.1",
        };
        var lib = std.DynLib.open(name) catch return null;
        var result: Sndfile = undefined;
        inline for (.{ .{ "open", "sf_open" }, .{ "read", "sf_readf_float" }, .{ "close", "sf_close" } }) |entry| {
            @field(result, entry[0]) = lib.lookup(@TypeOf(@field(result, entry[0])), entry[1]) orelse {
                lib.close();
                return null;
            };
        }
        result.lib = lib;
        return result;
    }

    fn decode(self: *const Sndfile, a: Allocator, path: [:0]const u8, limit: usize) !Clip {
        var info: Info = .{};
        const file = self.open(path, 0x10, &info) orelse return error.MissingClip;
        defer _ = self.close(file);
        if (info.frames <= 0 or info.frames > limit or info.rate < 8000 or info.rate > 96000 or (info.channels != 1 and info.channels != 2)) return error.InvalidClip;
        const samples = try a.alloc(f32, @intCast(info.frames * info.channels));
        errdefer a.free(samples);
        if (self.read(file, samples.ptr, info.frames) != info.frames) return error.ShortClip;
        for (samples) |sample| if (!std.math.isFinite(sample)) return error.InvalidClip;
        return .{ .samples = samples, .rate = @intCast(info.rate), .channels = @intCast(info.channels) };
    }
};

fn pcm(a: Allocator, bytes: Text, limit: usize) !Clip {
    // Canonical 16-bit WAV from prepare.py. Validate every size before
    // allocating or touching an interleaved sample.
    if (bytes.len < 44 or !std.mem.eql(u8, bytes[0..4], "RIFF") or !std.mem.eql(u8, bytes[8..16], "WAVEfmt ") or !std.mem.eql(u8, bytes[36..40], "data")) return error.InvalidClip;
    const channels = std.mem.readInt(u16, bytes[22..24], .little);
    const rate = std.mem.readInt(u32, bytes[24..28], .little);
    const n = std.mem.readInt(u32, bytes[40..44], .little);
    if (std.mem.readInt(u32, bytes[16..20], .little) != 16 or std.mem.readInt(u16, bytes[20..22], .little) != 1 or
        std.mem.readInt(u16, bytes[34..36], .little) != 16 or (channels != 1 and channels != 2) or rate < 8000 or rate > 96000 or
        n == 0 or n != bytes.len - 44 or n % (channels * 2) != 0 or n / (channels * 2) > limit) return error.InvalidClip;
    const out = try a.alloc(f32, n / 2);
    for (out, 0..) |*value, i| value.* = @as(f32, @floatFromInt(std.mem.readInt(i16, bytes[44 + i * 2 ..][0..2], .little))) / 32768;
    return .{ .samples = out, .channels = @intCast(channels), .rate = rate };
}

pub const Decoder = struct {
    allocator: Allocator,
    io: std.Io,
    root: Text,
    snd: ?Sndfile,

    pub fn textOnly(a: Allocator, io: std.Io, root: Text) !Decoder {
        return .{ .allocator = a, .io = io, .root = try a.dupe(u8, root), .snd = null };
    }

    pub fn init(a: Allocator, io: std.Io, root: Text) !Decoder {
        var reader = try textOnly(a, io, root);
        reader.snd = Sndfile.init();
        return reader;
    }

    pub fn deinit(self: *Decoder) void {
        if (can_load) {
            if (self.snd) |*reader| reader.lib.close();
        }
        self.allocator.free(self.root);
        self.* = undefined;
    }

    pub fn read(self: *const Decoder, stem: Text) !Clip {
        const limit: usize = if (std.mem.startsWith(u8, stem, "sounds/music_")) 44100 * 240 else 48000 * 60;
        var path: [4096]u8 = undefined;
        if (self.snd) |*reader| {
            const full = try std.mem.printSentinel(&path, "{s}/{s}.ogg", .{ self.root, stem }, 0);
            if (reader.decode(self.allocator, full, limit)) |clip| return clip else |err| switch (err) {
                error.MissingClip => {},
                else => return err,
            }
        }
        const extension = if (compact) ".ogg" else ".wav";
        const file = try std.fmt.bufPrint(&path, "{s}/{s}{s}", .{ self.root, stem, extension });
        const max_bytes = if (compact) 4 << 20 else 44 + limit * 4;
        const raw = std.Io.Dir.cwd().readFileAlloc(self.io, file, self.allocator, .limited(max_bytes)) catch |err| switch (err) {
            error.FileNotFound => return error.MissingClip,
            else => return err,
        };
        defer self.allocator.free(raw);
        if (compact) return @import("vorbis.zig").decode(self.allocator, raw, limit);
        return pcm(self.allocator, raw, limit);
    }
};

pub const Bank = struct {
    cues: [std.enums.values(Cue).len]Clip = @splat(.{}),

    pub fn load(self: *Bank, reader: *const Decoder) usize {
        var count: usize = 0;
        for (std.enums.values(Cue)) |cue| {
            var buf: [128]u8 = undefined;
            const stem = std.fmt.bufPrint(&buf, "sounds/{s}", .{@tagName(cue)}) catch unreachable;
            self.cues[@backingInt(cue)] = reader.read(stem) catch continue;
            count += 1;
        }
        return count;
    }

    pub fn get(self: *const Bank, c: Cue) Clip {
        return self.cues[@backingInt(c)];
    }

    pub fn deinit(self: *Bank, a: Allocator) void {
        for (self.cues) |c| c.free(a);
        self.* = .{};
    }
};
