//! Generate two equivalent park saves for inspecting the office and the
//! finance charts. Only the owner moves between the map and desk saves.
const std = @import("std");
const park = @import("park");
const simulation = @import("src/game/simulation/simulation.zig");
const format = @import("src/saves/format.zig");
const rooms = @import("src/game/buildings/rooms.zig");

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 4) return error.ExpectedInputMapAndDeskFiles;
    const bytes = try std.Io.Dir.cwd().readFileAlloc(init.io, args[1], init.gpa, .limited(format.max_bytes));
    defer init.gpa.free(bytes);
    defer park.world.shutdown();
    const capture = try format.Capture.parse(bytes);
    try simulation.loadMap(capture, init.gpa);
    try park.jobs.start(init.io, 1);
    var s = try simulation.Simulation.init(capture, init.gpa);
    defer s.deinit();
    if (s.scenario.id != .none or s.owner.active() or s.economy == null) return error.ExpectedParkView;
    const data = s.catalog.?.data();
    const hq = for (s.buildings.rows.items) |lot| {
        if (lot.definition(data).kind == .hq) break lot;
    } else return error.HeadquartersRequired;
    const book = &s.economy.?;
    const limit = s.time.tick + 2 * @import("src/game/economy/economy.zig").dayTicks(data) + 1;
    while (book.history.rows().len < 2 and s.time.tick < limit) try s.step();
    if (book.history.rows().len < 2) return error.NoHistory;
    try s.saveTo(init.gpa, init.io, args[2]);
    for (book.history.rows()) |row| std.debug.print("Day {d} cash {d} profit {d} fee {d} peak {d}\n", .{ row.day, row.cash, row.totals.profit(), row.fee, row.peak });
    const m = &park.world.get().map;
    const gate = m.gate[0];
    const at = m.cellCenter(@mod(gate, m.n), @divTrunc(gate, m.n));
    try @import("src/game/player/owner.zig").place(&s, at.x, at.z, std.math.pi);
    try rooms.enter(&s, hq.id);
    const f = rooms.current(&s).?;
    const owner = &s.owner;
    owner.first = true;
    owner.x = f.origin[0] + 5.4;
    owner.z = f.origin[2] + 0.4;
    owner.sync();
    if (!f.passable(owner.x, owner.z) or f.target(&s) != null) return error.BadApproach;
    try s.saveTo(init.gpa, init.io, args[3]);
    try s.submit(.{ .owner = .{ .move = .{ .yaw = std.math.pi, .forward = 1, .running = false, .ticks = 9 } } });
    for (0..9) |_| try s.step();
    const target = f.target(&s) orelse return error.CannotReachDesk;
    if (target.use != .computer) return error.WrongPrompt;
    try s.submit(.{ .owner = .use });
    std.debug.print("OFFICE PASS day {d} cash {d} profit {d} rating {?d} guests {d} chair {d},{d}\n", .{ book.day, book.cash, book.lastProfit(), s.visits.rating(), s.visits.count(), owner.x, owner.z });
}
