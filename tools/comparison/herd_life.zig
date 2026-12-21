//! Inspect ground contacts and save comparable natural, injured, dozing,
//! tranquilized and dead poses at the same position on an existing map.
//! herd_life <save> [<directory> [--isolate] <row> ...]. Use "-" to inspect.
//! --isolate removes nearby unselected animals only in the generated copies.
const std = @import("std");
const park = @import("park");
const sim = @import("src/game/simulation/simulation.zig");
const Sim = sim.Simulation;
const format = @import("src/saves/format.zig");
const wildlife = @import("src/game/wildlife/wildlife.zig");
const damage = @import("src/game/dinosaurs/dino_damage.zig");
const impact = @import("src/game/wildlife/wild_impact.zig");
const ai = @import("src/game/dinosaurs/behavior.zig");
const out = std.debug.print;
const Stage = enum { natural, injured, dozing, sedated, dead };

fn report(s: *Sim, row: usize, stage: Stage) !void {
    const pop = &s.population.?;
    _ = pop.registry.handle(.dinosaur, row) orelse return error.NoDinosaur;
    const d = pop.herd.kernel.dinoRow(row);
    const p = &pop.herd.plans[row];
    const m = &park.world.get().map;
    const c = m.cellOf(d.x, d.z);
    const at = p.routine.focus;
    out("STAGE {s} row={d} {s} #{d:.0} tick={d} state={s} errand={s} xyz={d:.2},{d:.2},{d:.2} yaw={d:.3} girth={d:.2} size={d:.2} growth={d:.2} grade={d:.3} air={} health={d:.2} time={d:.2}\n", .{
        @tagName(stage), row, @tagName(p.wild.kind), d.number, s.time.tick, if (d.has(park.spatial.DEAD)) "dead" else @tagName(ai.state(d)), @tagName(p.routine.errand), d.x, d.y, d.z, d.heading, d.girth, p.growth.scale, d.growth, m.cellSlope(c.x, c.z) / m.cellSize(), p.wild.airborne, d.health, p.timer,
    });
    if (stage != .natural) return;
    if (p.routine.errand == .dust) {
        const species = &s.catalog.?.data().species[p.wild.species];
        const bulk = std.math.clamp(p.growth.scale * p.growth.build * (0.4 + 0.6 * d.growth) * @max(0.7, species.bulk), 0.35, 2.6);
        for ([_]f64{ -1, 1 }) |side| {
            const x = d.x + bulk * (side * @cos(d.heading) * 0.72 + @sin(d.heading) * 0.2);
            const z = d.z + bulk * (@cos(d.heading) * 0.2 - side * @sin(d.heading) * 0.72);
            out("DUST side={d} size={d:.3} xyz={d:.3},{d:.3},{d:.3} bank_minus_root={d:.3}\n", .{ side, bulk, x, m.roadY(x, z), z, m.roadY(x, z) - d.y });
        }
    }
    if (p.routine.errand != .mud or at < 0) return;
    const cell = m.cellCenter(@rem(at, m.n), @divTrunc(at, m.n));
    const delta = park.animals.hyp(cell.x - d.x, cell.z - d.z);
    out("BANK row={d} shore={d},{d} water={d},{d} level={d:.3} reach={d:.2}m\n", .{ row, c.x, c.z, @rem(at, m.n), @divTrunc(at, m.n), m.water_level, delta });
    const g = park.animals.Ground.now();
    const info = m.regionInfo(m.regionOf(c.x, c.z)) orelse return;
    for (info.shore) |bank| {
        const cx = @rem(bank, g.n());
        const cz = @divTrunc(bank, g.n());
        const dst = park.animals.hyp(g.center(cx) - d.x, g.center(cz) - d.z);
        if (dst > 18 * g.cell() or m.cellSlope(cx, cz) > 0.42 * g.cell()) continue;
        const wet = g.drinkEdge(cx, cz, s.isReserve(), &.{});
        if (wet < 0) continue;
        const point = m.cellCenter(@rem(wet, m.n), @divTrunc(wet, m.n));
        const h = m.heightAt(g.center(cx), g.center(cz)) - m.water_level;
        const foot = m.heightAt(std.math.lerp(g.center(cx), point.x, 0.5), std.math.lerp(g.center(cz), point.z, 0.5)) - m.water_level;
        out("CHOICE at={d},{d} distance={d:.3} height={d:.3} flank={d:.3} grade={d:.3}\n", .{ cx, cz, dst, h, foot, m.cellSlope(cx, cz) / g.cell() });
    }
    for (0..21) |i| {
        const t = @as(f64, @floatFromInt(i)) * 0.05;
        const x = std.math.lerp(d.x, cell.x, t);
        const z = std.math.lerp(d.z, cell.z, t);
        out("SHORE fraction={d:.2} dist_m={d:.3} ground_minus_water={d:.3}\n", .{ t, delta * t, m.heightAt(x, z) - m.water_level });
    }
}

fn apply(s: *Sim, row: usize, stage: Stage) !void {
    const pop = &s.population.?;
    const h = pop.registry.handle(.dinosaur, row) orelse return error.NoDinosaur;
    const d = pop.herd.kernel.dinoRow(row);
    const p = &pop.herd.plans[row];
    if (d.has(park.spatial.DEAD | park.spatial.CARRIED | park.spatial.GONE)) return error.Unavailable;
    switch (stage) {
        .natural => {},
        .injured => {
            if (damage.wound(&pop.herd, row, 0.17)) return error.TooWeak;
            impact.hit(s, row, 0.17, .{ d.x - 8, d.y, d.z }, true);
        },
        .dozing => if (!p.wild.airborne) ai.pause(p, d, .doze, 30),
        .sedated => if (!wildlife.sedateFor(s, h, 90)) return error.SedationFailed,
        .dead => if (!damage.wound(&pop.herd, row, 2)) return error.FatalHitFailed,
    }
}

fn isolate(s: *Sim, rows: []const [:0]const u8) !void {
    const pop = &s.population.?;
    const k = pop.herd.kernel;
    var removed: usize = 0;
    neighbors: for (0..pop.registry.slots(.dinosaur)) |i| {
        const h = pop.registry.handle(.dinosaur, i) orelse continue;
        const d = k.dinoRow(i);
        var close = false;
        for (rows) |arg| {
            const row = try std.fmt.parseInt(usize, arg, 10);
            if (i == row) continue :neighbors;
            _ = pop.registry.handle(.dinosaur, row) orelse return error.NoDinosaur;
            const focus = k.dinoRow(row);
            if (park.animals.hyp(d.x - focus.x, d.z - focus.z) < 24) close = true;
        }
        if (!close) continue;
        if (!try pop.remove(&s.visitors, h)) return error.LostNeighbor;
        removed += 1;
    }
    k.buildIndex();
    try @import("src/game/staff/dispatch.zig").lostTargets(s);
    out("ISOLATED {d} nearby animals removed\n", .{removed});
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len < 2 or args.len == 3) return error.ExpectedSaveOrSaveDirectoryRows;
    const bytes = try std.Io.Dir.cwd().readFileAlloc(init.io, args[1], init.gpa, .limited(format.max_bytes));
    defer init.gpa.free(bytes);
    defer park.world.shutdown();
    const snapshot = try format.Capture.parse(bytes);
    try park.jobs.start(init.io, 1);
    for (std.enums.values(Stage)) |stage| {
        defer park.world.reset();
        try sim.loadMap(snapshot, init.gpa);
        var s = try Sim.init(snapshot, init.gpa);
        defer s.deinit();
        if (args.len == 2) {
            for (0..s.population.?.registry.slots(.dinosaur)) |row| {
                _ = s.population.?.registry.handle(.dinosaur, row) orelse continue;
                try report(&s, row, stage);
            }
            return;
        }
        const separate = std.mem.eql(u8, args[3], "--isolate");
        const rows = if (separate) args[4..] else args[3..];
        if (rows.len == 0) return error.ExpectedRows;
        if (separate) try isolate(&s, rows);
        for (rows) |arg| {
            const row = try std.fmt.parseInt(usize, arg, 10);
            try apply(&s, row, stage);
        }
        if (stage != .natural) try s.step();
        for (rows) |arg| try report(&s, try std.fmt.parseInt(usize, arg, 10), stage);
        if (std.mem.eql(u8, args[2], "-")) return;
        try wildlife.validate(&s);
        var path: [2048]u8 = undefined;
        try s.saveTo(s.allocator, init.io, try std.fmt.bufPrint(&path, "{s}/{s}.save", .{ args[2], @tagName(stage) }));
    }
}
