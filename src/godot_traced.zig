//! The Godot host library with Tracy zones (zig build godot -Dtracy=true,
//! docs/profiling.md). The same host as src/godot.zig: this root only adds
//! `trace_enabled`, which src/kernels/trace.zig reads, and repeats the
//! root declarations src/godot.zig makes for other files.
const host = @import("godot.zig");

pub const trace_enabled = true;
pub const godot_host = host.godot_host;
pub const compact_audio = host.compact_audio;
pub const sdl_host = host.sdl_host;

comptime {
    // Analyze src/godot.zig so its exported entry point is emitted.
    _ = host;
}
