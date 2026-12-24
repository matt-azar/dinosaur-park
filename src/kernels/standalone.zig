//! Native simulation modules for the CLI, desktop and browser.
pub const storage = @import("storage.zig");
pub const map = @import("map.zig");
pub const world = @import("world.zig");
pub const guests = @import("guests.zig");
pub const guest_kernel = @import("guest_kernel.zig");
pub const route = @import("route.zig");
pub const jobs = @import("jobs.zig");
pub const animals = @import("animals.zig");
pub const senses = @import("senses.zig");
pub const spatial = @import("spatial.zig");
pub const body_route = @import("body_route.zig");
pub const ground = @import("ground.zig");
pub const pose = @import("pose.zig");
pub const pose_apply = @import("pose_apply.zig");
pub const rng = @import("rng.zig");
/// Tracy zones, off unless built with -Dtracy (docs/profiling.md).
pub const trace = @import("trace.zig");
pub const timers = @import("timers.zig");
pub const breath = @import("breath.zig");
pub const tiredness = @import("tiredness.zig");
pub const erosion = @import("erosion.zig");

test "a park and a guest batch can be created and released twice with owned storage" {
    const std = @import("std");
    for (0..2) |_| {
        world.reset();
        defer world.shutdown();
        const park = world.get();
        try std.testing.expectEqual(0, park.tick);
        park.tick = 1;
        var kernel: guest_kernel.GuestKernel = undefined;
        kernel.init();
        defer kernel.deinit();
        for (0..300) |i| try std.testing.expectEqual(@as(i64, @intCast(i)), kernel.add());
        kernel.remove(10);
        try std.testing.expectEqual(10, kernel.add());
        var needs = kernel.needs(1.0 / 15.0, 1, 0);
        defer needs.deinit();
        var events = kernel.step(1.0 / 15.0, 1, 0);
        defer events.deinit();
    }
}

test {
    _ = route.SearchCache;
    _ = trace;
    _ = timers;
    _ = senses;
}
