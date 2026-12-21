//! Admission burst in an ordinary operations checkpoint. Staff, paths,
//! litter drops, movement and guest decisions run through normal updates.
const std = @import("std");
const park = @import("park");
const sim = @import("src/game/simulation/simulation.zig");
const format = @import("src/saves/format.zig");
const people = @import("src/game/visitors/visitor_people.zig");
const arrival = @import("src/game/visitors/visitor_arrivals.zig");

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 4) return error.ExpectedInputOutputAndTarget;
    const target = try std.fmt.parseInt(u16, args[3], 10);
    const bytes = try std.Io.Dir.cwd().readFileAlloc(init.io, args[1], init.gpa, .limited(format.max_bytes));
    defer init.gpa.free(bytes);
    defer park.world.shutdown();
    const input = try format.Capture.parse(bytes);
    try sim.loadMap(input, init.gpa);
    try park.jobs.start(init.io, 1);
    var s = try sim.Simulation.init(input, init.gpa);
    defer s.deinit();
    while (s.visits.count() < target) {
        const sequence = s.visits.stats.sequence + 1;
        const party = arrival.roll(s.catalog.?.data(), &s.economy.?.prices, sequence);
        try people.admit(&s, &party, sequence);
        s.visits.stats.sequence = sequence;
    }
    try s.population.?.sync(&s.visitors);
    const initial = s.visits.count();
    const pressure = people.litterPressure(&s);
    for (0..1500) |_| try s.step();
    const m = &park.world.get().map;
    var heaviest: u16 = 0;
    var tile: i32 = -1;
    var pieces: usize = 0;
    for (s.visits.litter.items) |pile| {
        pieces += pile.pieces();
        if (pile.amount <= heaviest) continue;
        heaviest = pile.amount;
        tile = pile.cell;
    }
    if (pressure == 0 and s.visits.litter.items.len > 0) return error.UnexpectedSpill;
    if (pressure == 1 and pieces == 0) return error.MissingLitter;
    try s.saveTo(s.allocator, init.io, args[2]);
    std.debug.print("BURST invited={d} guests={d} pressure={d:.2} piles={d} pieces={d} tile={d} x={d} z={d} maximum={d}\n", .{ initial, s.visits.count(), pressure, s.visits.litter.items.len, pieces, tile, @mod(tile, m.n), @divTrunc(tile, m.n), heaviest });
}
