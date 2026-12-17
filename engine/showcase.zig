//! Native starting parks distributed with the viewer. The two CLI recipes
//! always produce fresh standalone saves and never open a player's profile.
const std = @import("std");
const park = @import("park");
const island = @import("island.zig");
const Simulation = @import("simulation.zig").Simulation;
const Catalog = @import("catalog.zig").Catalog;
const Capture = @import("format.zig").Capture;

pub fn create(init: std.process.Init, args: []const [:0]const u8, out: *std.Io.Writer) !void {
    if (args.len != 4 or !std.mem.eql(u8, args[2], "--save")) return error.InvalidArguments;
    const starter = std.mem.eql(u8, args[1], "starter");
    const a = init.gpa;
    var catalog = try Catalog.defaults(a);
    defer catalog.deinit();
    defer park.world.shutdown();
    const land = if (starter)
        try island.start(a, &catalog, 12345, 128, .sandbox, .normal)
    else
        try island.start(a, &catalog, 3, 192, .park, .normal);
    defer a.free(land.bytes);
    var s = try Simulation.init(try Capture.parse(land.bytes), a);
    defer s.deinit();
    if (starter) {
        // Staffed Park uses the same sandbox commands, including its own
        // construction grants and incubation queue, as the in-game button.
        try @import("command.zig").load(&s, @embedFile("examples/operations.json"));
        try advance(&s, 3320);
    } else {
        const economy = @import("economy.zig");
        const data = s.catalog.?.data();
        s.time.tick = 12 * economy.dayTicks(data);
        park.world.get().tick = s.time.tick;
        s.economy = economy.Economy.init(data, s.time.tick);
        try @import("showcase_layout.zig").publish(&s);
        try @import("showcase_animals.zig").install(&s);
        try advance(&s, 1);
    }
    try s.saveTo(a, init.io, args[3]);
    try out.print("PARK recipe={s} mode={s} tick={d} lots={d} animals={d} guests={d} cash={d}\n", .{
        args[1], @tagName(s.progress.mode), s.time.tick, s.buildings.rows.items.len,
        s.population.?.registry.count(.dinosaur), s.visits.count(), s.economy.?.cash,
    });
}

fn advance(s: *Simulation, count: usize) !void {
    for (0..count) |_| {
        try s.step();
        while (s.events.pop()) |event| {
            if (event.kind == .rejected or event.kind == .hatch_failed) {
                std.log.err("Starting park at tick {d}: {s}", .{ event.tick, event.detail });
                return error.StartingParkFailed;
            }
        }
    }
}
