//! Browser edition policy is confined to the host and its menus. Headless
//! simulation, archive formats and desktop island options remain unchanged.
/// Either browser host: the Zig page (src/web.zig) or Godot's web export.
pub const browser = @import("builtin").cpu.arch.isWasm();
/// The Zig page, whose JavaScript provides the "browser" imports.
pub const page = browser and !@hasDecl(@import("root"), "godot_host");
pub const largest = 192;
pub const label = "Desktop version only";

pub fn playable(cells: u32) bool {
    return !browser or cells <= largest;
}

pub fn selected(cells: u32) u32 {
    return if (playable(cells)) cells else largest;
}
