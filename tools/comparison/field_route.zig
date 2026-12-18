//! Set up repeatable native input and audio checks, then execute the
//! complete command sequence on the same state. Run with probe.py.
const std = @import("std");
const park = @import("park");
const Sim = @import("src/game/simulation/simulation.zig").Simulation;
const scene = @import("src/game/missions/scenario.zig");
const mission = @import("src/game/missions/mission.zig");
const island = @import("src/world/island.zig");
const owner = @import("src/game/player/owner.zig");
const target = @import("src/game/wildlife/wild_target.zig");
const camp = @import("src/game/survival/camp.zig");
const station = @import("src/game/survival/survival_outpost.zig");
const Capture = @import("src/saves/format.zig").Capture;
const Catalog = @import("src/integration/catalog.zig").Catalog;

fn save(s: *Sim, io: std.Io, dir: []const u8, name: []const u8) !void {
    var buf: [4096]u8 = undefined;
    const path = try std.fmt.bufPrint(&buf, "{s}/{s}.save", .{ dir, name });
    s.events.clear();
    try s.saveTo(s.allocator, io, path);
    const p = &s.owner;
    std.debug.print("FIELD INPUT {s} at tick {d}, eye {d:.3},{d:.3},{d:.3} yaw {d:.4} pitch {d:.4}, ammo {d}+{d}\n", .{ name, s.time.tick, p.x, p.y + p.eye(), p.z, p.yaw, p.pitch, s.survival.gear.loaded, s.survival.gear.spare });
}

fn report(s: *Sim) void {
    while (s.events.pop()) |e| {
        std.debug.print("FIELD EVENT {d} {s} {s}\n", .{ e.tick, @tagName(e.kind), e.detail });
    }
}

fn rifle(s: *Sim) !void {
    const g = &s.survival.gear;
    const loaded = g.loaded;
    const spare = g.spare;
    const pitch = s.owner.pitch;
    s.time.pause();
    s.owner.pitch = 1.2;
    try s.submit(.{ .survival = .{ .fire = .eye } });
    try s.playerFrame(1_000_000_000);
    try s.submit(.{ .survival = .reload });
    try s.playerFrame(3_000_000_000);
    if (g.loaded != loaded or g.spare != spare - 1) return error.BadReload;
    try s.submit(.{ .survival = .{ .steady = true } });
    try s.playerFrame(180_000_000);
    try s.submit(.{ .survival = .{ .steady = false } });
    s.owner.pitch = pitch;
    s.time.unpause();
    for (0..15) |_| try s.step();
    std.debug.print("FIELD RELOAD {d}+{d} to {d}+{d} health {d:.3}\n", .{ loaded, spare, g.loaded, g.spare, s.owner.health });
}

// Use the final encounter, keeping the mission's built-in count and
// species. Set up a wounded raptor on the dry strip in front of the owner.
fn patrol(a: std.mem.Allocator, io: std.Io, dir: []const u8, catalog: *const Catalog) !void {
    defer park.world.shutdown();
    const bytes = (try scene.start(a, catalog, .cull, false)).bytes;
    defer a.free(bytes);
    var s = try Sim.init(try Capture.parse(bytes), a);
    defer s.deinit();
    try s.submit(.{ .scenario = .begin });
    try rifle(&s);
    const b = &s.population.?.herd;
    var row: ?usize = null;
    for (b.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = b.kernel.dinoRow(i);
        if (!d.has(park.spatial.CARNIVORE) or d.has(park.spatial.DEAD | park.spatial.GONE | park.spatial.CARRIED)) continue;
        if (row == null and b.plans[i].wild.kind == .deinonychus) {
            row = i;
            continue;
        }
        if (!@import("src/game/dinosaurs/dino_damage.zig").hurt(b, i, 1e9, null)) return error.MissingAnimal;
    }
    try mission.step(&s);
    if (mission.hunters(&s).count != 1) return error.MissingHunter;
    const p = &s.owner;
    const d = b.kernel.dinoRow(row.?);
    const m = &park.world.get().map;
    const at = m.cellCenter(@divTrunc(m.n, 2), 7);
    try owner.place(&s, at.x, at.z, 0);
    p.first = true;
    d.x = p.x;
    d.z = p.z + 4.0;
    d.y = m.groundY(d.x, d.z);
    d.px = d.x;
    d.py = d.y;
    d.pz = d.z;
    d.heading = std.math.pi / 2.0;
    d.growth = 1;
    d.health = 0.05;
    try s.population.?.sync(&s.visitors);
    for (0..31) |n| {
        p.pitch = 0.10 - @as(f64, @floatFromInt(n)) * 0.02;
        const hit = target.trace(&s, target.Line.from(p, 0, 0), 8);
        if (hit.zone == .chest or hit.zone == .body) break;
    } else return error.BadAim;
    p.pitch -= 0.03;
    try save(&s, io, dir, "patrol");
    try s.submit(.{ .survival = .{ .fire = .sights } });
    for (0..12) |_| {
        if (s.scenario.status != .running) break;
        try s.step();
    }
    report(&s);
    if (s.scenario.status != .won) return error.MissedRaptor;
    std.debug.print("FIELD LAST PATROL {s}\n", .{@tagName(s.scenario.reason)});
}

fn darts(a: std.mem.Allocator, io: std.Io, dir: []const u8, catalog: *const Catalog) !void {
    defer park.world.shutdown();
    const bytes = (try scene.start(a, catalog, .stray, false)).bytes;
    defer a.free(bytes);
    var s = try Sim.init(try Capture.parse(bytes), a);
    defer s.deinit();
    try s.submit(.{ .scenario = .begin });
    try rifle(&s);
    const attempts = s.scenario.attempts;
    const g = &s.survival.gear;
    const spare = g.spare;
    try s.submit(.{ .survival = .{ .chamber = true } });
    try s.playerFrame(2_500_000_000);
    try save(&s, io, dir, "darts");
    try s.submit(.{ .survival = .{ .dart = .sights } });
    try s.submit(.{ .survival = .{ .chamber = false } });
    try s.playerFrame(1_000_000_000);
    if (g.dart_mode or g.spare != spare or s.scenario.attempts != attempts - 1) return error.Darts;
    std.debug.print("FIELD DART {d} to {d}, ammo {d}+{d}\n", .{ attempts, s.scenario.attempts, g.loaded, g.spare });
}

fn reserve(a: std.mem.Allocator, io: std.Io, dir: []const u8, catalog: *const Catalog) !void {
    defer park.world.shutdown();
    const bytes = (try island.start(a, catalog, 1002, 128, .reserve, .empty)).bytes;
    defer a.free(bytes);
    var s = try Sim.init(try Capture.parse(bytes), a);
    defer s.deinit();
    const m = &park.world.get().map;
    const at = m.cellCenter(64, 9);
    try owner.place(&s, at.x, at.z, 0);
    s.owner.first = true;
    try rifle(&s);
    try s.submit(.{ .wildlife = .{ .livestock = .{ .kind = .goat, .x = 64, .z = 11 } } });
    const goat = s.population.?.herd.kernel.stockRow(0);
    const p = &s.owner;
    p.pitch = std.math.atan2(goat.y + 0.42 - p.y - p.eye(), goat.z - p.z);
    try save(&s, io, dir, "reserve");
    try s.submit(.{ .survival = .{ .fire = .sights } });
    try s.step();
    report(&s);
    if (!goat.has(park.animals.SF.SF_DEAD)) return error.MissedGoat;
    try trek(&s, io, dir);
}

// Reposition only between activity sites. Carry the same inventory, timers,
// injuries and score through the swing, woodcutting, swim and relay visit.
fn trek(s: *Sim, io: std.Io, dir: []const u8) !void {
    const m = &park.world.get().map;
    const p = &s.owner;
    const g = &s.survival.gear;
    const bag = &s.survival.life.pack;
    p.pitch = 0;
    s.time.pause();
    try s.playerFrame(1_000_000_000);
    const down = g.current.stock;
    try s.submit(.{ .survival = .harvest });
    try s.playerFrame(720_000_000);
    if (g.current.stock != down or bag.wood != 0) return error.AxeNotClear;
    try s.submit(.{ .wildlife = .{ .livestock = .{ .kind = .goat, .x = 64, .z = 12 } } });
    const goat = s.population.?.herd.kernel.stockRow(1);
    try s.submit(.{ .survival = .harvest });
    try s.playerFrame(100_000_000);
    goat.x = p.x;
    goat.z = p.z + 1.25;
    goat.y = p.y;
    try s.playerFrame(319_000_000);
    if (goat.has(park.animals.SF.SF_DEAD)) return error.EarlyContact;
    try s.playerFrame(1_000_000);
    if (!goat.has(park.animals.SF.SF_DEAD) or g.current.stock != down + 1) return error.MissedGoat;
    try s.playerFrame(300_000_000);
    std.debug.print("FIELD AXE miss then moving goat at 420 ms, {d} game down\n", .{g.current.stock});

    var blows: usize = 0;
    var trees: usize = 0;
    // Find untouched trees with a dry approach on this island.
    for (2..126) |j| {
        const z: i64 = @intCast(j);
        for (2..126) |i| {
            const x: i64 = @intCast(i);
            if (m.treeAt(x, z) == 0 or !m.isWalkable(x, z - 1) or m.treeAt(x, z - 1) != 0) continue;
            const at = m.cellCenter(x, z - 1);
            try owner.place(s, at.x, at.z, 0);
            const tree = (try camp.chopTarget(s)) orelse continue;
            if (tree.kind != .tree or tree.cell != m.index(x, z)) continue;
            const count = camp.workLeft(s).?;
            for (0..count) |_| {
                try s.submit(.{ .survival = .harvest });
                try s.playerFrame(720_000_000);
            }
            if (m.treeAt(x, z) != 0) return error.TreeStillStanding;
            blows += count;
            trees += 1;
            if (bag.wood >= 30) break;
        }
        if (bag.wood >= 30) break;
    }
    if (bag.wood < 30) return error.NoWood;
    std.debug.print("FIELD TIMBER {d} trees, {d} swings, wood {d}, fiber {d}\n", .{ trees, blows, bag.wood, bag.fiber });

    s.time.unpause();
    const yaw = std.math.pi * 0.5;
    try owner.place(s, 69, 155, yaw);
    try owner.steer(s, .{ .forward = 1, .yaw = yaw, .running = true, .ticks = 600 });
    var water: usize = 0;
    const start = s.time.tick;
    while (p.x < 91 and s.time.tick - start < 600) {
        try s.step();
        if (p.swimming) water += 1;
    }
    if (water == 0 or p.swimming or p.x < 91 or p.dead) return error.InvalidSwim;
    std.debug.print("FIELD SWIM {d} of {d} ticks, x {d:.2}, health {d:.3}\n", .{ water, s.time.tick - start, p.x, p.health });

    const at = m.cellCenter(64, 9);
    try owner.place(s, at.x, at.z, 0);
    const wood = bag.wood;
    try camp.check(s, .cabin, camp.preview(s, .cabin).?);
    try s.submit(.{ .survival = .{ .build = .cabin } });
    if (bag.wood != wood - 30 or camp.homeLot(s) == 0) return error.NoCabin;
    try save(s, io, dir, "cabin");
    const st = &s.survival.outpost;
    const relay = s.buildings.get(st.sites[0].lot).?;
    const gate = @import("src/game/buildings/building_site.zig").front(128, relay.definition(s.catalog.?.data()), relay.site);
    const front = station.point(@intCast(gate));
    const center = station.center(s, relay);
    try owner.place(s, front.x, front.z, std.math.atan2(center.x - front.x, center.z - front.z));
    try s.submit(.{ .survival = .use });
    if (st.card == null) return error.NoRelay;
    try save(s, io, dir, "station");
    std.debug.print("FIELD RELAY cabin {d}, wood {d}, note {d}, health {d:.3}\n", .{ camp.homeLot(s), bag.wood, st.written, p.health });
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 2) return error.ExpectedOutputDirectory;
    const a = init.gpa;
    var data = try Catalog.defaults(a);
    defer data.deinit();
    try reserve(a, init.io, args[1], &data);
    try patrol(a, init.io, args[1], &data);
    try darts(a, init.io, args[1], &data);
    std.debug.print("FIELD ROUTE PASS\n", .{});
}
