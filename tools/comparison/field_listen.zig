//! Prepare and verify short audio and input replays from drive.zig --play.
//! Run with the drive checkpoint directory followed by a fresh output folder.
const std = @import("std");
const park = @import("park");
const sim = @import("src/game/simulation/simulation.zig");
const Sim = sim.Simulation;
const format = @import("src/saves/format.zig");
const owner = @import("src/game/player/owner.zig");
const rooms = @import("src/game/buildings/rooms.zig");
const aim = @import("src/game/missions/moby_aim.zig");

fn load(a: std.mem.Allocator, io: std.Io, dir: []const u8, name: []const u8) ![]u8 {
    var buf: [4096]u8 = undefined;
    const file = try std.fmt.bufPrint(&buf, "{s}/{s}.save", .{ dir, name });
    return std.Io.Dir.cwd().readFileAlloc(io, file, a, .limited(format.max_bytes));
}

fn parkDeath(s: *Sim) !void {
    const herd = &s.population.?.herd;
    const d = herd.kernel.dinoRow(0);
    // Mark the end of its lifespan. Let the normal life step emit death.
    if (d.age <= 0 or d.has(park.spatial.DEAD)) return error.UnavailableAnimal;
    d.life = d.age;
    try s.submit(.{ .owner = .map });
    std.debug.print("FIELD SOUND animal {d:.0} at {d:.1},{d:.1}\n", .{ d.number, d.x, d.z });
}

fn counter(s: *Sim) !void {
    const p = &s.owner;
    try rooms.enter(s, 12);
    const frame = rooms.current(s).?;
    const post = frame.layout.posts[0];
    for ([_]f64{ 2.9, 2.6, 2.3, 2.0, 1.6 }) |gap| {
        const x = frame.origin[0] + post.x;
        const z = frame.origin[2] + post.z + gap;
        if (!frame.passable(x, z) or !frame.passable(x, z - 0.5)) continue;
        p.x = x;
        p.z = z;
        p.sync();
        try owner.steer(s, .{ .forward = 1, .yaw = std.math.pi, .ticks = 7, .running = false });
        try s.commands.schedule(s.allocator, s.time.tick, &.{.{ .tick = s.time.tick + 9, .action = .{ .owner = .use } }});
        std.debug.print("FIELD SOUND counter {s} at {d:.1} m\n", .{ roomName(s), gap });
        return;
    }
    return error.NoCounter;
}

fn roomName(s: *Sim) []const u8 {
    const layout = rooms.current(s).?.layout;
    return rooms.employee(s, s.owner.lot, 0, layout.person).name;
}

fn gunner(s: *Sim, giant: bool) !void {
    const p = &s.owner;
    const craft = s.population.?.registry.get(p.vehicle.?).?;
    const m = &park.world.get().map;
    const d = s.population.?.herd.kernel.dinoRow(0);
    if (giant) {
        // Reuse the operations layout, with the same research state a
        // managed park starts with and the first morning of the chase.
        s.progress.mode = .park;
        s.research = try @import("src/game/research/research.zig").State.init(s.allocator, s.catalog.?.data(), s.input.seed, &.{});
        if (!@import("src/game/missions/story.zig").active(s)) return error.MissingStory;
        if (!try @import("src/game/missions/moby.zig").summon(s, 1)) return error.MissingStory;
    } else d.health = 0.02;
    const boss = &s.story.moby;
    const x = if (giant) boss.x else d.x;
    const z = if (giant) boss.z else d.z;
    const reach: f64 = if (giant) 24 else 14;
    const yaw: f64 = if (x > 128) std.math.pi / 2.0 else -std.math.pi / 2.0;
    craft.x = x - @sin(yaw) * reach;
    craft.z = z;
    craft.y = @max(m.groundY(craft.x, craft.z), m.groundY(x, z)) + 17;
    craft.vx = 0;
    craft.vz = 0;
    p.stop();
    p.yaw = yaw;
    p.driver_yaw = yaw;
    p.climb = 0;
    p.first = true;
    try @import("src/game/player/owner_ride.zig").follow(s);
    p.sync();
    try s.submit(.{ .story = .gun });
    const g = &s.story.gun;
    var first: ?f64 = null;
    for (0..140) |i| {
        p.pitch = -0.1 - @as(f64, @floatFromInt(i)) * 0.01;
        const hit = aim.trace(s, aim.sight(s, craft, g.boom).muzzle);
        if ((giant and hit.kind == .giant) or (!giant and hit.kind == .dinosaur)) {
            if (first == null) first = p.pitch;
        } else if (first) |entry| {
            p.pitch = (entry + p.pitch + 0.01) * 0.5;
            break;
        }
    }
    if (first == null) return error.MissedSight;
    try s.commands.schedule(s.allocator, s.time.tick, &.{
        .{ .tick = s.time.tick + 3, .action = .{ .story = .{ .trigger = 18 } } },
        .{ .tick = s.time.tick + 36, .action = .{ .story = .gun } },
    });
    std.debug.print("FIELD SOUND aircraft first={} target={d:.2},{d:.2}, pitch={d:.3}\n", .{ p.first, x, z, p.pitch });
}

const Case = enum { death, counter, gun, story };

fn run(a: std.mem.Allocator, io: std.Io, from: []const u8, dir: []const u8, case: Case) !void {
    const name = @tagName(case);
    {
        defer park.world.shutdown();
        const bytes = try load(a, io, from, switch (case) {
            .death, .counter => "walk-ranger",
            .gun, .story => "airborne-helicopter",
        });
        defer a.free(bytes);
        const input = try format.Capture.parse(bytes);
        try sim.loadMap(input, a);
        var s = try Sim.init(input, a);
        defer s.deinit();
        switch (case) {
            .death => try parkDeath(&s),
            .counter => try counter(&s),
            .gun, .story => try gunner(&s, case == .story),
        }
        var buf: [4096]u8 = undefined;
        try s.saveTo(a, io, try std.fmt.bufPrint(&buf, "{s}/{s}.save", .{ dir, name }));
    }
    defer park.world.shutdown();
    const bytes = try load(a, io, dir, name);
    defer a.free(bytes);
    const input = try format.Capture.parse(bytes);
    try sim.loadMap(input, a);
    var s = try Sim.init(input, a);
    defer s.deinit();
    var died = false;
    var spoke = false;
    const start = s.time.tick;
    for (0..51) |_| {
        try s.step();
        while (s.events.pop()) |e| {
            if (e.kind == .death) died = true;
            if (std.mem.eql(u8, e.detail, "welcome")) spoke = true;
            if (e.kind == .death or e.kind == .story or std.mem.eql(u8, e.detail, "welcome"))
                std.debug.print("FIELD SOUND {s} +{d} {s} {s}\n", .{ name, e.tick - start, @tagName(e.kind), e.detail });
        }
    }
    const g = &s.story.gun;
    std.debug.print("FIELD SOUND {s} died={} spoke={} hits={d} downs={d} thuds={d}\n", .{ name, died, spoke, g.hits, g.downs, g.thuds });
    switch (case) {
        .death => if (!died) return error.MissingDeath,
        .counter => if (!spoke) return error.NoWelcome,
        .gun, .story => if (g.hits == 0 or g.armed or g.firing or g.thuds == 0) return error.NoGun,
    }
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 3) return error.ExpectedDriveAndOutputDirectory;
    for (std.enums.values(Case)) |case| try run(init.gpa, init.io, args[1], args[2], case);
    std.debug.print("FIELD SOUND PASS\n", .{});
}
