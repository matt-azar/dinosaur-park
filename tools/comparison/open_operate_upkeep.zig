//! Read a park with litter, mow and graze neighbouring plots separately,
//! then inspect the saved result immediately and after a full day.
const std = @import("std");
const park = @import("park");
const sim = @import("src/game/simulation/simulation.zig");
const format = @import("src/saves/format.zig");
const grounds = @import("src/game/visitors/services.zig");
const day = @import("src/game/economy/economy.zig").dayTicks;
const Pair = struct { x: i32, z: i32, width: i32 };

fn plots(s: *sim.Simulation, at: i32) !Pair {
    const m = &park.world.get().map;
    const pasture = &s.population.?.herd.kernel.pasture;
    const n: i32 = @intCast(m.n);
    const width = pasture.patch;
    if (width != m.upkeep.block_size or width == 0) return error.MismatchedPlots;
    var best: ?Pair = null;
    var distance: usize = std.math.maxInt(usize);
    var z: i32 = width;
    while (z + width < n) : (z += width) {
        var x: i32 = width;
        while (x + 2 * width < n) : (x += width) {
            const score = @abs(x + width - @mod(at, n)) + @abs(z + @divTrunc(width, 2) - @divTrunc(at, n));
            if (score >= distance) continue;
            var blocked = false;
            for (0..@intCast(width)) |row| {
                for (0..@intCast(2 * width)) |col| {
                    const cx = x + @as(i32, @intCast(col));
                    const cz = z + @as(i32, @intCast(row));
                    if (m.flagsAt(cx, cz) & ~park.map.WALK != 0 or m.treeAt(cx, cz) != 0 or m.cellSlope(cx, cz) > 0.45 or pasture.at(.now(), cx, cz) < 0.95) blocked = true;
                }
                if (blocked) break;
            }
            if (blocked or grounds.grassLength(s, z * n + x) < 0.5) continue;
            distance = score;
            best = .{ .x = x, .z = z, .width = width };
        }
    }
    return best orelse error.NoOpenGround;
}

fn measure(s: *sim.Simulation, p: Pair, at: i32, label: []const u8) !void {
    const m = &park.world.get().map;
    const pasture = &s.population.?.herd.kernel.pasture;
    const block = p.z * @as(i32, @intCast(m.n)) + p.x;
    const cut = grounds.grassLength(s, block);
    const uncut = grounds.grassLength(s, block + p.width);
    const left = pasture.at(.now(), p.x, p.z);
    const right = pasture.at(.now(), p.x + p.width, p.z);
    const litter = for (s.visits.litter.items) |item| {
        if (item.cell == at) break item.amount;
    } else @as(u16, 0);
    std.debug.print("UPKEEP {s} tick={d} cut={d:.5}/{d:.5} edible={d:.5}/{d:.5} litter={d} cleaned={d}\n", .{ label, s.time.tick, cut, uncut, left, right, litter, s.ops.stats.swept });
    if (cut > 0.001 or uncut < 0.5 or left < 0.95 or right > 0.08) return error.ConflatedGrassState;
}
pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 3) return error.ExpectedParkAndDirectory;
    const bytes = try std.Io.Dir.cwd().readFileAlloc(init.io, args[1], init.gpa, .limited(format.max_bytes));
    defer init.gpa.free(bytes);
    defer park.world.shutdown();
    const input = try format.Capture.parse(bytes);
    try sim.loadMap(input, init.gpa);
    try park.jobs.start(init.io, 1);
    var s = try sim.Simulation.init(input, init.gpa);
    var live = true;
    defer if (live) s.deinit();
    if (s.visits.litter.items.len == 0) return error.NoLitter;
    const tile = s.visits.litter.items[0].cell;
    const pair = try plots(&s, tile);
    const m = &park.world.get().map;
    const at = m.cellCenter(pair.x + pair.width, pair.z + @divTrunc(pair.width, 2));
    const cell = pair.z * @as(i32, @intCast(m.n)) + pair.x;
    std.debug.print("UPKEEP plots=({d},{d}) width={d} camera={d:.2},{d:.2},{d:.2} litter_at={d}\n", .{ pair.x, pair.z, pair.width, at.x - 0.5 * m.cellSize(), at.y, at.z - 0.5 * m.cellSize(), tile });
    try grounds.mow(&s, cell);
    const removed = s.population.?.herd.kernel.pasture.graze(.now(), pair.x + pair.width, pair.z, 0.93);
    if (@abs(removed - 0.93) > 1e-5) return error.InsufficientGrass;
    try measure(&s, pair, tile, "fresh");
    const checkpoint = try s.checkpoint(init.gpa);
    defer init.gpa.free(checkpoint);
    var dir = try std.Io.Dir.cwd().openDir(init.io, args[2], .{});
    defer dir.close(init.io);
    try dir.writeFile(init.io, .{ .sub_path = "fresh.save", .data = checkpoint });
    s.deinit();
    live = false;
    park.world.reset();
    const restored = try format.Capture.parse(checkpoint);
    try sim.loadMap(restored, init.gpa);
    s = try sim.Simulation.init(restored, init.gpa);
    live = true;
    try measure(&s, pair, tile, "resumed");
    const clean = s.ops.stats.swept;
    const end = s.time.tick + day(s.catalog.?.data());
    while (s.time.tick < end) try s.step();
    const final = try s.checkpoint(init.gpa);
    defer init.gpa.free(final);
    try dir.writeFile(init.io, .{ .sub_path = "later.save", .data = final });
    s.deinit();
    live = false;
    park.world.reset();
    const next = try format.Capture.parse(final);
    try sim.loadMap(next, init.gpa);
    s = try sim.Simulation.init(next, init.gpa);
    live = true;
    const pasture = &s.population.?.herd.kernel.pasture;
    const residue = pasture.at(.now(), pair.x + pair.width, pair.z);
    const length = grounds.grassLength(&s, cell);
    std.debug.print("UPKEEP next day tick={d} cut={d:.5} grazed={d:.5} cleaned={d}\n", .{ s.time.tick, length, residue, s.ops.stats.swept - clean });
    if (residue < 0.08 or length < 0.01 or s.ops.stats.swept == clean) return error.IncompleteRecovery;
    for (s.visits.litter.items) |item| if (item.cell == tile) return error.LitterRemains;
    std.debug.print("UPKEEP PASS\n", .{});
}
