//! Make a Summit editor checkpoint and locate the live finish marker.
const std = @import("std");
const park = @import("park");
const sim = @import("src/game/simulation/simulation.zig");
const scene = @import("src/game/missions/scenario.zig");
const Capture = @import("src/saves/format.zig").Capture;
const Catalog = @import("src/integration/catalog.zig").Catalog;

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 2) return error.ExpectedOutputFile;
    var catalog = try Catalog.defaults(init.gpa);
    defer catalog.deinit();
    defer park.world.shutdown();
    try park.jobs.start(init.io, 1);
    const island = try scene.start(init.gpa, &catalog, .summit, true);
    defer init.gpa.free(island.bytes);
    var s = try sim.Simulation.init(try Capture.parse(island.bytes), init.gpa);
    defer s.deinit();
    const at = scene.marker(&s) orelse return error.NoFlag;
    try s.saveTo(init.gpa, init.io, args[1]);
    std.debug.print("SUMMIT flag={d:.4},{d:.4},{d:.4} owner={s}\n", .{ at.x, at.y, at.z, @tagName(s.owner.mode) });
}
