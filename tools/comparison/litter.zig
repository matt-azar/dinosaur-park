//! Load an ordinary Showcase save, set out a measured pile near a
//! cleaner, then follow the regular duty controller through two passes.
const std = @import("std");
const park = @import("park");
const sim = @import("src/game/simulation/simulation.zig");
const format = @import("src/saves/format.zig");
const walk = @import("src/game/staff/staff_walk.zig");

fn amount(s: *const sim.Simulation, at: i32) u16 {
    for (s.visits.litter.items) |item| if (item.cell == at) return item.amount;
    return 0;
}

fn save(s: *sim.Simulation, io: std.Io, dir: []const u8, name: []const u8, at: i32) !void {
    var buf: [4096]u8 = undefined;
    const path = try std.fmt.bufPrint(&buf, "{s}/{s}.save", .{ dir, name });
    try s.saveTo(s.allocator, io, path);
    std.debug.print("LITTER {s} at={d} tick={d} amount={d}\n", .{ name, at, s.time.tick, amount(s, at) });
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 3 and args.len != 4) return error.ExpectedSaveAndDirectory;
    const bytes = try std.Io.Dir.cwd().readFileAlloc(init.io, args[1], init.gpa, .limited(format.max_bytes));
    defer init.gpa.free(bytes);
    defer park.world.shutdown();
    const input = try format.Capture.parse(bytes);
    try sim.loadMap(input, init.gpa);
    try park.jobs.start(init.io, 1);
    var s = try sim.Simulation.init(input, init.gpa);
    defer s.deinit();
    const restarting = args.len == 4;
    const m = &park.world.get().map;
    const tile = if (restarting) try std.fmt.parseInt(i32, args[3], 10) else for (s.ops.actors.items) |*a| {
        if (a.duty.post.role != .cleaner or a.duty.base < 0) continue;
        const e = s.population.?.registry.get(a.duty.person) orelse continue;
        const pos = walk.cell(m, e);
        if (pos >= 0 and e.visible and m.isVisitorCell(@mod(pos, m.n), @divTrunc(pos, m.n))) break pos;
    } else return error.MissingCleaner;
    const center = walk.center(m, tile);
    std.debug.print("LITTER position={d:.3},{d:.3},{d:.3}\n", .{ center.x, center.y, center.z });
    if (!restarting) {
        s.visits.litter.clearRetainingCapacity();
        try s.visits.litter.append(s.allocator, .{ .cell = tile, .tick = s.time.tick, .amount = 300 });
        try save(&s, init.io, args[2], "before", tile);
    }
    var middle = restarting;
    for (0..3600) |_| {
        try s.step();
        const remaining = amount(&s, tile);
        if (!middle and remaining <= 180) {
            try save(&s, init.io, args[2], "sweep", tile);
            middle = true;
        }
        if (remaining == 0) {
            try save(&s, init.io, args[2], if (restarting) "reloaded" else "after", tile);
            return;
        }
    }
    return error.UnresolvedLitter;
}
