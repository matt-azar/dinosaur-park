//! Which device draws the scene. The SDL viewer owns its GPU. The browser
//! and the Godot host (0.5.0 trial) take the same calls through a bridge.
const builtin = @import("builtin");
const root = @import("root");

/// The Godot GDExtension (src/godot.zig) declares `godot_host` in its root.
/// It is also the browser's host when built for WebAssembly as a side
/// module of Godot's web export (docs/handoffs/godot-web.md).
pub const godot = @hasDecl(root, "godot_host");
/// The Zig WebGL 2 page (src/web.zig), not Godot's web export.
pub const page = builtin.cpu.arch.isWasm() and !godot;
/// True when a host outside Zig owns GPU names (browser or Godot).
pub const bridged = builtin.cpu.arch.isWasm() or godot;
/// The bridge: `batchInit`, `texture`, `model` and `Renderer`.
pub const Gpu = if (godot) @import("../../godot/gpu.zig") else @import("../../web/gpu.zig");
