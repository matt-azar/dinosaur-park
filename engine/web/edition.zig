//! Browser edition policy is confined to the host and its menus. Headless
//! simulation, archive formats and desktop island options remain unchanged.
pub const browser = @import("builtin").cpu.arch.isWasm();
pub const largest = 192;
pub const label = "Desktop version only";

pub fn playable(cells: u32) bool {
    return !browser or cells <= largest;
}

pub fn selected(cells: u32) u32 {
    return if (playable(cells)) cells else largest;
}
