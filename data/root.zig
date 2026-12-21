//! Typed catalog definitions and compile-time inputs shared by every host.
pub const building = @import("building.zig");
pub const research = @import("research.zig");
pub const rooms = @import("rooms.zig");
pub const species = @import("species.zig");
pub const model_index = @import("model_index.zig");
pub const rules = @import("rules.zig");
pub const roof_heights = @import("roof_heights.zig");

pub fn file(comptime path: []const u8) @TypeOf(@embedFile(path)) {
    return @embedFile(path);
}

test {
    _ = building;
    _ = research;
    _ = rooms;
    _ = species;
    _ = model_index;
}
