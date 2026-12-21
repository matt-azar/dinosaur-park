//! Only linked by the desktop --compact-audio build. Keep the same host-side
//! allocation and ownership contract as the prepared PCM reader.
const std = @import("std");
const Clip = @import("library.zig").Clip;
const Source = opaque {};
extern fn dp_vorbis_open([*]const u8, usize, usize, *usize, *u32, *u8) ?*Source;
extern fn dp_vorbis_close(*Source) void;
extern fn dp_vorbis_read(*Source, [*]f32, usize) c_int;

pub fn decode(a: std.mem.Allocator, bytes: []const u8, max_frames: usize) !Clip {
    var count: usize = undefined;
    var clip: Clip = .{};
    const source = dp_vorbis_open(bytes.ptr, bytes.len, max_frames, &count, &clip.rate, &clip.channels) orelse return error.InvalidClip;
    defer dp_vorbis_close(source);
    const samples = try a.alloc(f32, count);
    errdefer a.free(samples);
    if (dp_vorbis_read(source, samples.ptr, count) == 0) return error.ShortClip;
    clip.samples = samples;
    return clip;
}
