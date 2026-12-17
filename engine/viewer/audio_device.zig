//! SDL3 already supplies the viewer's device thread. Mix only the exact
//! amount of source audio it requests, even while loading a park or under
//! a slow graphics frame. The process owns SDL_Init / SDL_Quit.
const std = @import("std");
const builtin = @import("builtin");
const mix = @import("../sound/mixer.zig");
const Bank = @import("../sound/library.zig").Bank;
const Stream = opaque {};
const Spec = extern struct { format: c_int, channels: c_int, freq: c_int };
const Callback = *const fn (?*anyopaque, *Stream, c_int, c_int) callconv(.c) void;
extern fn SDL_InitSubSystem(flags: u32) bool;
extern fn SDL_QuitSubSystem(flags: u32) void;
extern fn SDL_OpenAudioDeviceStream(device: u32, spec: *const Spec, callback: Callback, data: ?*anyopaque) ?*Stream;
extern fn SDL_ResumeAudioStreamDevice(stream: *Stream) bool;
extern fn SDL_DestroyAudioStream(stream: *Stream) void;
extern fn SDL_PutAudioStreamData(stream: *Stream, data: *const anyopaque, len: c_int) bool;
extern fn SDL_LockAudioStream(stream: *Stream) bool;
extern fn SDL_UnlockAudioStream(stream: *Stream) bool;
pub extern fn SDL_GetTicksNS() u64;

const audio_subsystem = 0x10;
const default_output = 0xffffffff;
const float_native = if (builtin.cpu.arch.endian() == .little) 0x8120 else 0x9120;

pub const Device = struct {
    mixer: mix.Mixer = .{},
    bank: *const Bank,
    stream: *Stream,
    frames: u64 = 0,

    pub fn open(self: *Device, bank: *const Bank) !void {
        if (!SDL_InitSubSystem(audio_subsystem)) return error.NoAudioDriver;
        errdefer SDL_QuitSubSystem(audio_subsystem);
        const spec = Spec{ .format = float_native, .channels = 2, .freq = mix.rate };
        const stream = SDL_OpenAudioDeviceStream(default_output, &spec, fill, self) orelse return error.NoOutput;
        errdefer SDL_DestroyAudioStream(stream);
        self.* = .{ .bank = bank, .stream = stream };
        // Apply the user's saved mute setting before any sound can start.
        self.mixer.frame.settings.mute = true;
        if (!SDL_ResumeAudioStreamDevice(stream)) return error.OutputPaused;
    }

    pub fn close(self: *Device) void {
        SDL_DestroyAudioStream(self.stream);
        SDL_QuitSubSystem(audio_subsystem);
        self.* = undefined;
    }

    pub fn lock(self: *Device) bool {
        return SDL_LockAudioStream(self.stream);
    }
    pub fn unlock(self: *Device) void {
        _ = SDL_UnlockAudioStream(self.stream);
    }

    fn fill(userdata: ?*anyopaque, stream: *Stream, additional: c_int, _: c_int) callconv(.c) void {
        if (additional <= 0) return;
        const self: *Device = @ptrCast(@alignCast(userdata.?));
        var frames = (@as(usize, @intCast(additional)) + 7) / 8;
        var buffer: [512 * 2]f32 = undefined;
        while (frames > 0) {
            const count: usize = @min(frames, buffer.len / 2);
            self.mixer.render(self.bank, buffer[0 .. count * 2]);
            if (!SDL_PutAudioStreamData(stream, &buffer, @intCast(count * 8))) return;
            self.frames +%= count;
            frames -= count;
        }
    }
};
