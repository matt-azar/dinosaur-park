//! Headless Nature Reserve ambush trial. Build with tools/comparison/probe.py.
//! Example: survival-probe --survivalprobe=10,crouch --seed=1002 --cells=128
//! Cell choices use a separate stream, leaving the animals' RNG unchanged.
const std = @import("std");
const park = @import("park");
const Sim = @import("src/game/simulation/simulation.zig").Simulation;
const owner = @import("src/game/player/owner.zig");
const reserve = @import("src/game/survival/reserve.zig");
const behavior = @import("src/game/dinosaurs/behavior.zig");
const visibility = @import("src/game/dinosaurs/hunting_owner.zig");
const clock = @import("src/integration/clock.zig");
const Text = []const u8;
const print = std.debug.print;

const Options = struct {
    trials: u32 = 10,
    stance: owner.Stance = .stand,
    cells: u32 = 128,
    seed: u64 = 1002,

    fn parse(args: []const [:0]const u8) !Options {
        var opts: Options = .{};
        var specified = false;
        for (args) |arg| {
            if (std.mem.startsWith(u8, arg, "--seed=")) {
                opts.seed = try std.fmt.parseInt(u64, arg[7..], 10);
            } else if (std.mem.startsWith(u8, arg, "--cells=")) {
                opts.cells = try std.fmt.parseInt(u32, arg[8..], 10);
            } else {
                if (specified) return error.ExpectedTrialsAndStance;
                specified = true;
                const prefix = "--survivalprobe=";
                const spec = if (std.mem.startsWith(u8, arg, prefix)) arg[prefix.len..] else arg;
                var fields = std.mem.splitScalar(u8, spec, ',');
                const count = fields.first();
                if (count.len > 0) opts.trials = @max(1, try std.fmt.parseInt(u32, count, 10));
                if (fields.next()) |value| opts.stance = std.meta.stringToEnum(owner.Stance, value) orelse return error.ExpectedStandCrouchOrProne;
                if (fields.next() != null) return error.ExpectedTrialsAndStance;
            }
        }
        return opts;
    }
};

// Godot's RandomNumberGenerator.randi_range uses bounded PCG32 draws.
// Seeding the trial stream with 4242 lets every stance try the same cells.
fn coordinate(random: std.Random, size: i64) i64 {
    const n: u32 = @intCast(size - 20);
    const threshold = (0 -% n) % n;
    while (true) {
        const v = random.int(u32);
        if (v >= threshold) return 10 + v % n;
    }
}

fn drop(s: *Sim, random: std.Random) !park.map.Cell {
    if (s.owner.dead) try s.submit(.{ .survival = .respawn });
    const m = &park.world.get().map;
    const region = m.regionLargest();
    for (0..400) |_| {
        const x = coordinate(random, m.n);
        const z = coordinate(random, m.n);
        if (!m.isWalkable(x, z) or m.isWater(x, z) or m.regionAt(x, z) != region) continue;
        const point = m.cellCenter(x, z);
        try owner.place(s, point.x, point.z, 0);
        // A surviving trial resets injuries too, as Player.revive did.
        s.survival.life = .{ .rolls = s.survival.life.rolls, .pack = s.survival.life.pack };
        s.owner.health = 1;
        s.owner.spared_until = 0;
        return .{ .x = x, .z = z };
    }
    return error.NoOpenLand;
}

fn observe(s: *const Sim, cell: park.map.Cell, trial: usize) void {
    const batch = &s.population.?.herd;
    var nearest: f64 = std.math.inf(f64);
    var kind: Text = "";
    var count: u32 = 0;
    var nearby: u32 = 0;
    for (batch.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const animal = batch.kernel.dinoRow(i);
        if (!animal.has(park.spatial.CARNIVORE) or animal.has(park.spatial.DEAD | park.spatial.GONE)) continue;
        count += 1;
        const gap = std.math.hypot(animal.x - s.owner.x, animal.z - s.owner.z);
        if (gap <= 45) nearby += 1;
        if (gap >= nearest) continue;
        nearest = gap;
        kind = reserve.key(s, batch.plans[i].wild.species);
    }
    print("OBSERVE trial={d} cell={d},{d} visible={d:.2} predators={d} within45={d} nearest={s} gap={d:.2}\n", .{
        trial, cell.x, cell.z, visibility.seenFrom(s), count, nearby, kind, nearest,
    });
}

fn hunter(s: *const Sim) ?Text {
    const batch = &s.population.?.herd;
    const traveler = &batch.ecology.traveler;
    if (!traveler.active) return null;
    for (batch.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const animal = batch.kernel.dinoRow(i);
        const wild = &batch.plans[i].wild;
        if (wild.pursuit != traveler.cell or animal.has(park.spatial.DEAD | park.spatial.GONE | park.spatial.CARRIED)) continue;
        if (behavior.state(animal) == .hunt) return reserve.key(s, wild.species);
    }
    return null;
}

fn seconds(ticks: u64) f64 {
    return @as(f64, @floatFromInt(ticks)) * clock.TICK;
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const opts = try Options.parse(args[1..]);
    const alloc = init.gpa;
    var data = try @import("src/integration/catalog.zig").Catalog.defaults(alloc);
    defer data.deinit();
    defer park.world.shutdown();
    const archive = try @import("src/world/island.zig").start(alloc, &data, opts.seed, opts.cells, .reserve, .normal);
    defer alloc.free(archive.bytes);
    var s = try Sim.init(try @import("src/saves/format.zig").Capture.parse(archive.bytes), alloc);
    defer s.deinit();
    const increment = 1442695040888963407 * 2 + 1;
    var pcg = std.Random.Pcg{ .s = increment + 4242, .i = increment };
    const random = pcg.random();
    _ = random.int(u32);
    const first_hunts = try alloc.alloc(u64, opts.trials);
    defer alloc.free(first_hunts);
    var hunted: usize = 0;
    var deaths: u32 = 0;
    const day = @import("src/game/economy/economy.zig").dayTicks(data.data());
    print("SURVPROBE seed={d} cells={d} trials={d} stance={s} day={d:.0} s\n", .{ opts.seed, opts.cells, opts.trials, @tagName(opts.stance), seconds(day) });
    while (reserve.day(&s) < 2) try s.step();
    for (0..opts.trials) |trial| {
        const cell = try drop(&s, random);
        const start = s.time.tick;
        const night = @import("src/game/wildlife/wildlife.zig").dark(&s);
        var by: Text = "";
        var detection: f64 = -1;
        var attack: f64 = -1;
        s.owner.stance = opts.stance;
        observe(&s, cell, trial);
        while (s.time.tick - start < day and !s.owner.dead) {
            s.owner.stance = opts.stance;
            s.owner.hunger = 0.1;
            s.owner.thirst = 0.1;
            s.owner.energy = 1;
            try s.step();
            const elapsed = s.time.tick - start;
            if (detection < 0) {
                if (hunter(&s)) |species| {
                    by = species;
                    detection = seconds(elapsed);
                    first_hunts[hunted] = elapsed;
                    hunted += 1;
                }
            }
            if (attack < 0 and s.survival.life.last_bite >= start) attack = seconds(elapsed);
        }
        if (s.owner.dead) deaths += 1;
        print("SURVPROBE trial={d} hunted_at={d:.2} died={} at={d:.2} by={s} night={} first_bite={d:.2}\n", .{
            trial, detection, s.owner.dead, seconds(s.time.tick - start), by, night, attack,
        });
    }
    std.mem.sort(u64, first_hunts[0..hunted], {}, std.sort.asc(u64));
    const median = if (hunted > 0) seconds(first_hunts[hunted / 2]) else -1;
    print("SURVPROBE summary trials={d} deaths={d} hunted={d} median_first_hunter={d:.0} s\n", .{ opts.trials, deaths, hunted, median });
}
