//! The extension's root supplies Godot storage. Standalone tools and tests
//! own their memory, with the same slice access and snapshot semantics.
const root = @import("root");
pub const is_godot = @hasDecl(root, "park_host");
pub const host = if (is_godot) root.park_host else @import("owned.zig");
