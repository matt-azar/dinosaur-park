//! Local reusable components. This test root must compile without the game,
//! its data, native host, graphics SDK or access to a Geonomos checkout.
pub const commands = @import("simulation/command_queue.zig");
pub const png = @import("assets/png.zig");
pub const glb = @import("assets/glb.zig");
pub const model = @import("assets/model_data.zig");

test {
    _ = commands;
    _ = png;
    _ = glb;
    _ = model;
}
