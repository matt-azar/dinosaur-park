//! Controlled encounters with the live mission actors and projectiles.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const scenario = @import("scenario.zig");
const mission = @import("mission.zig");
const trial = @import("scenario_test.zig");
const Fixture = trial.Fixture;
const Simulation = @import("../simulation/simulation.zig").Simulation;
const HZ = @import("../../integration/clock.zig").HZ;

fn watch(s: *Simulation) !void {
    const layout = @import("mission_layout.zig");
    const r = &s.scenario.runner;
    const m = &park.world.get().map;
    const d = s.population.?.herd.kernel.dinoRow(s.scenario.subject.?.index);
    // A fixed 36 m range excludes the 34 m flight response.
    for (0..64) |n| {
        const theta = std.math.tau * @as(f64, @floatFromInt(n)) / 64;
        const x = d.x + @sin(theta) * 36;
        const z = d.z + @cos(theta) * 36;
        const c = m.cellOf(x, z);
        if (!layout.site(@intCast(m.index(c.x, c.z)))) continue;
        if (m.sight(.{ .x = @floatCast(x), .y = @floatCast(m.groundY(x, z) + 1), .z = @floatCast(z) }, .{ .x = @floatCast(d.x), .y = @floatCast(d.y + 2), .z = @floatCast(d.z) }) <= 0.1) continue;
        r.x = x;
        r.z = z;
        break;
    } else return error.NoClearShot;
}

// Arrange a cruising Quetzalcoatlus with a valid flight trajectory. Both
// hits use the actual aim, projectile, six-second onset and limp descent.
fn cruise(s: *Simulation, i: usize) void {
    const b = &s.population.?.herd;
    const p = &b.plans[i];
    const d = b.kernel.dinoRow(i);
    const m = &park.world.get().map;
    const cell = m.cellOf(d.x, d.z);
    const west = cell.x > @divTrunc(m.n, 2);
    const goal = m.index(cell.x + @as(i64, if (west) -28 else 28), cell.z);
    p.wild.airborne = true;
    p.wild.air = .{ .x = d.x, .z = d.z, .y = d.y, .top = d.y + 22, .span = 16, .elapsed = 6, .goal = @intCast(goal) };
    d.y += 22;
    d.heading = if (west) -std.math.pi / 2.0 else std.math.pi / 2.0;
    d.speed = 13;
    p.route.clear();
}

test "win-retry a darted Jessica starts the pickup clock in flight, stays asleep after a bite and needs another dose after waking" {
    const gear = @import("../survival/survival_gear.zig");
    const damage = @import("../dinosaurs/dino_damage.zig");
    const owner = @import("../player/owner.zig");
    var game = try Fixture.init(.stray, false);
    defer game.deinit();
    const s = &game.s;
    try s.submit(.{ .scenario = .begin });
    const st = &s.scenario;
    // Hunters are never stocked beside the start, so the owner waits there.
    const start = .{ .x = s.owner.x, .z = s.owner.z };
    try t.expect(mission.hunters(s).meters > 48);
    const i = st.subject.?.index;
    const herd = &s.population.?.herd;
    const d = herd.kernel.dinoRow(i);
    const p = &herd.plans[i];
    const attacker = mission.hunters(s).nearest.?;
    try s.submit(.{ .survival = .{ .chamber = true } });
    for (0..38) |_| gear.advance(s);
    cruise(s, i);
    try trial.placeForShot(s, i);
    try s.submit(.{ .survival = .{ .dart = .sights } });
    gear.advance(s);
    try t.expectEqual(.settling, st.phase);
    try t.expectEqual(3, st.attempts);
    try t.expectEqual(6 * HZ, st.remaining);
    // Hold the trajectory until onset so the descent starts at a known height.
    for (0..6 * HZ) |_| {
        gear.advance(s);
        try mission.step(s);
    }
    try t.expect(p.wild.airborne);
    try t.expectEqual(.drop, p.impact.fall);
    try t.expectEqual(.waiting, st.phase);
    try t.expectEqual(120 * HZ, st.remaining);
    try owner.place(s, start.x, start.z, 0);
    var descent: usize = 0;
    while (p.wild.airborne and descent < 5 * HZ) : (descent += 1) {
        try t.expectEqual(120 * HZ - descent, st.remaining);
        try s.step();
    }
    try t.expectEqual(120 * HZ - descent, st.remaining);
    try t.expect(!p.wild.airborne and descent > HZ);
    // This crossing ends in a deep inlet. A second shot on waking must
    // have a real target above the water, not just a marker on the map.
    const sea = &park.world.get().map;
    try t.expect(sea.roadY(d.x, d.z) < sea.water_level - 2);
    try t.expectApproxEqAbs(sea.water_level, d.y, 0.001);
    try t.expectEqual(.none, p.impact.fall);
    try t.expectEqual(park.animals.DS.DS_SLEEP, d.state);
    const before = d.health;
    try t.expect(!damage.bite(herd, attacker.index, i, 0.1));
    try t.expect(d.health < before);
    try s.step();
    try t.expectEqual(.waiting, st.phase);
    try t.expect(st.remaining < 120 * HZ);
    p.timer = 0.001;
    for (0..4) |_| if (st.phase == .waiting) try s.step();
    try t.expectEqual(.find, st.phase);
    try t.expectEqual(0, st.remaining);
    var awake: usize = 0;
    while (s.events.pop()) |e| {
        if (e.kind == .survival_action and std.mem.eql(u8, e.detail, "stray_awake")) awake += 1;
    }
    try t.expectEqual(1, awake);
    while (mission.hunters(s).nearest) |hunter| try t.expect(try s.population.?.remove(&s.visitors, hunter));
    try trial.placeForShot(s, i);
    try s.submit(.{ .survival = .{ .dart = .sights } });
    gear.advance(s);
    try t.expectEqual(2, st.attempts);
    try t.expectEqual(.settling, st.phase);
    try owner.place(s, start.x, start.z, 0);
    for (0..6 * HZ) |_| try s.step();
    try t.expectEqual(.waiting, st.phase);
    try t.expectEqual(120 * HZ, st.remaining);
    for (0..125 * HZ) |_| {
        if (st.status == .won) break;
        try s.step();
    }
    try t.expectEqual(.won, st.status);
    try t.expect(d.has(park.spatial.CARRIED));
    try t.expect(scenario.marker(s) == null);
}

test "win-retry a flyer wakes afloat after reload and flies to a dry bank without a sideways jump" {
    const flight = @import("../wildlife/wild_flight.zig");
    const ai = @import("../dinosaurs/behavior.zig");
    var game = try Fixture.init(.stray, false);
    defer game.deinit();
    const s = &game.s;
    try s.submit(.{ .scenario = .begin });
    while (mission.hunters(s).nearest) |hunter| try t.expect(try s.population.?.remove(&s.visitors, hunter));
    const i = s.scenario.subject.?.index;
    const m = &park.world.get().map;
    const info = m.regionInfo(m.regionLargest()).?;
    const wet = outer: for (info.shore) |bank| {
        for ([_]i64{ bank + 1, bank - 1, bank + m.n, bank - m.n }) |j| {
            const x = @rem(j, m.n);
            const z = @divTrunc(j, m.n);
            if (!m.isWater(x, z) or m.isBridge(x, z)) continue;
            const point = m.cellCenter(x, z);
            if (point.y < m.water_level - 0.05) break :outer point;
        }
    } else return error.MissingBank;
    {
        const b = &s.population.?.herd;
        const d = b.kernel.dinoRow(i);
        const p = &b.plans[i];
        cruise(s, i);
        d.x = wet.x;
        d.y = m.water_level + 0.01;
        d.z = wet.z;
        ai.pause(p, d, .sleep, 1);
        p.impact.fall = .drop;
        flight.falling(b, i, @import("../../integration/clock.zig").TICK);
        try t.expect(!p.wild.airborne);
        try t.expectEqual(wet.x, d.x);
        try t.expectEqual(wet.z, d.z);
        try t.expectApproxEqAbs(m.water_level, d.y, 0.001);
    }
    try s.step();
    try game.restart();
    const herd = &s.population.?.herd;
    const p = &herd.plans[i];
    const d = herd.kernel.dinoRow(i);
    try t.expectApproxEqAbs(m.water_level, d.y, 0.001);
    for (0..3 * HZ) |_| {
        try s.step();
        if (p.wild.airborne) break;
        try t.expectApproxEqAbs(m.water_level, d.y, 0.001);
    }
    try t.expect(p.wild.airborne);
    const goal = p.wild.air.goal;
    try t.expect(m.isWalkable(@rem(goal, m.n), @divTrunc(goal, m.n)));
    try t.expect(!m.isWater(@rem(goal, m.n), @divTrunc(goal, m.n)));
    for (0..30 * HZ) |_| {
        try s.step();
        if (!p.wild.airborne) break;
    }
    try t.expect(!p.wild.airborne);
    const arrived = m.cellOf(d.x, d.z);
    try t.expect(m.isWalkable(arrived.x, arrived.z) and !m.isWater(arrived.x, arrived.z));
}

test "win-retry the hidden owner waits through an empty bolt and can fire a second magazine" {
    const layout = @import("mission_layout.zig");
    for ([_]bool{ false, true }) |frames| {
        var game = try Fixture.unstocked(.rex);
        defer game.deinit();
        const s = &game.s;
        try s.submit(.{ .scenario = .begin });
        const r = &s.scenario.runner;
        const m = &park.world.get().map;
        const d = s.population.?.herd.kernel.dinoRow(s.scenario.subject.?.index);
        const hide = m.cellOf(r.x, r.z);
        const start = m.cellOf(d.x, d.z);
        try t.expectEqual(m.regionAt(start.x, start.z), m.regionAt(hide.x, hide.z));
        try t.expect(layout.site(@intCast(m.index(hide.x, hide.z))));
        try t.expect(m.treeFraction(hide.x, hide.z, 3) > 0);
        try t.expect(std.math.hypot(r.x - d.x, r.z - d.z) > 40);
        try mission.step(s);
        const g = &s.survival.gear;
        try t.expectEqual(5, g.loaded);
        try watch(s);
        var times: [6]u64 = @splat(0);
        var shots: usize = 0;
        var reloading = false;
        while (s.time.tick < 20 * HZ and shots < times.len) {
            if (frames) try s.playerFrame(66_666_667) else try s.step();
            if (g.reload > 0) reloading = true;
            if (g.air[0] == null) continue;
            try t.expectEqual(2.5, r.pressure);
            times[shots] = s.time.tick;
            shots += 1;
            // Keep the aim and magazine clock, omit damage to a stationary rex.
            g.air[0] = null;
        }
        try t.expect(reloading);
        try t.expectEqual(times.len, shots);
        try t.expectEqual(4, g.loaded);
        try t.expectEqual(5, g.spare);
        for (1..5) |k| try t.expectEqual(38, times[k] - times[k - 1]);
        // An attempted shot during the automatic reload starts a new
        // 2.5-second pause in MissionOwner.evade even if the bolt was empty.
        try t.expectEqual(76, times[5] - times[4]);
    }
}

test "win-retry a swimming pig can be pursued into a lake and can leave the water by steering" {
    const control = @import("../dinosaurs/animal_control.zig");
    const wild = @import("../wildlife/wildlife.zig");
    for ([_]bool{ false, true }) |leave| {
        var game = try Fixture.init(.pig, false);
        defer game.deinit();
        const s = &game.s;
        try s.submit(.{ .scenario = .begin });
        const m = &park.world.get().map;
        const b = &s.population.?.herd;
        const a = wild.stockAt(s, s.scenario.stock).?;
        var chosen: ?usize = null;
        var best: f64 = 0;
        // Keep all 32 hunters on their own islands with their normal hunger.
        // Find a straight channel from a Deinosuchus's home bank.
        for (b.kernel.d_live, 0..) |live, i| {
            if (live == 0 or b.plans[i].wild.kind != .deinosuchus) continue;
            const d = b.kernel.dinoRow(i);
            const bank = m.cellOf(d.x, d.z);
            for ([_]i64{ -1, 0, 1 }) |dx| {
                for ([_]i64{ -1, 0, 1 }) |dz| {
                    if (dx == 0 and dz == 0) continue;
                    var k: i64 = 1;
                    while (k <= 10) : (k += 1) {
                        const x = bank.x + k * dx;
                        const z = bank.z + k * dz;
                        if (!m.inBounds(x, z) or !m.isWater(x, z) or m.sea[m.index(x, z)] != 0) break;
                        const pos = m.cellCenter(x, z);
                        const distance = std.math.hypot(d.x - pos.x, d.z - pos.z);
                        if (distance > 21 or distance <= best) continue;
                        a.x = pos.x;
                        a.z = pos.z;
                        a.y = m.water_level - 0.4;
                        best = distance;
                        chosen = i;
                    }
                }
            }
        }
        const i = chosen orelse return error.NoSwimChannel;
        const d = b.kernel.dinoRow(i);
        const p = &b.plans[i];
        try t.expect(control.swimming(a));
        try t.expect(best > 18);
        if (leave) {
            // Cross beside a clear bank away from the ambushing hunters.
            const land = m.regionInfo(m.regionOf(62, 24)).?;
            const heading: f64 = at: for (land.fresh) |bank| {
                const x = @mod(bank, m.n);
                const z = @divTrunc(bank, m.n);
                const dry = m.cellCenter(x, z);
                if (m.treeAt(x, z) != 0 or s.footing.rockAt(s, .{ .x = x, .z = z })) continue;
                for (b.kernel.d_live, 0..) |live, j| {
                    if (live == 0) continue;
                    const h = b.kernel.dinoRow(j);
                    if (std.math.hypot(dry.x - h.x, dry.z - h.z) < 20) continue :at;
                }
                for ([_][2]i64{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } }) |delta| {
                    if (!m.isWater(x + delta[0], z + delta[1])) continue;
                    const wet = m.cellCenter(x + delta[0], z + delta[1]);
                    a.x = wet.x;
                    a.z = wet.z;
                    break :at std.math.atan2(dry.x - a.x, dry.z - a.z);
                }
            } else return error.NoShore;
            try t.expect(control.swimming(a));
            try s.submit(.{ .scenario = .{ .input = .{ .yaw = heading, .forward = 1, .running = true, .ticks = 20 } } });
            try s.step();
            try t.expect(a.speed > 0 and a.speed <= 2.001);
            for (0..24) |_| {
                if (!control.swimming(a)) break;
                try s.step();
            }
            try t.expect(!control.swimming(a));
        } else {
            // Just outside the 18 m ambush distance, before a second
            // crocodilian can reach the swimmer from the opposite bank.
            const angle = std.math.atan2(d.x - a.x, d.z - a.z);
            a.x += @sin(angle) * (best - 18.5);
            a.z += @cos(angle) * (best - 18.5);
            try t.expect(control.swimming(a));
            var closest: f64 = 18.5;
            for (0..125) |_| {
                try s.step();
                if (s.scenario.locked()) break;
                if (p.wild.pursuit < 0 or d.state != park.animals.DS.DS_SWIM) continue;
                const at = m.cellOf(d.x, d.z);
                if (!m.isWater(at.x, at.z)) continue;
                closest = @min(closest, std.math.hypot(d.x - a.x, d.z - a.z));
                if (closest <= 8) break;
            }
            errdefer std.debug.print("swim bank {d} start {d} nearest {d} tick {d} state {d} pursuit {d}\n", .{ i, best, closest, s.time.tick, d.state, p.wild.pursuit });
            try t.expect(closest <= 8);
            try t.expect(control.swimming(a));
        }
        try t.expectEqual(.running, s.scenario.status);
    }
}

fn animal(s: *Simulation, name: []const u8) !usize {
    const b = &s.population.?.herd;
    for (b.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        if (std.mem.eql(u8, name, s.catalog.?.data().species[b.plans[i].wild.species].id)) return i;
    }
    return error.MissingActor;
}

test "win-retry a Thescelosaurus crossing the owner's bullet shields the rex" {
    var game = try Fixture.unstocked(.rex);
    defer game.deinit();
    const s = &game.s;
    try s.submit(.{ .scenario = .begin });
    try watch(s);
    const b = &s.population.?.herd;
    const i = try animal(s, "thescelosaurus");
    const grazer = b.kernel.dinoRow(i);
    const rex = b.kernel.dinoRow(s.scenario.subject.?.index);
    const before = rex.health;
    const other = grazer.health;
    try mission.step(s);
    const g = &s.survival.gear;
    const round = g.air[0] orelse return error.NoRound;
    try t.expectEqual(4, g.loaded);
    const m = &park.world.get().map;
    grazer.speed = 4;
    grazer.heading = std.math.atan2(round.velocity[0], round.velocity[2]) + std.math.pi / 2.0;
    // Find a point on the flight path at head height on level ground.
    // Pose sampling includes the moving neck, so the hit uses the same
    // triangles as the renderer, not a bounding box or an injected injury.
    const center = try trial.head(s, i);
    const dx = center[0] - grazer.x;
    const dy = center[1] - grazer.y;
    const dz = center[2] - grazer.z;
    var closest: f64 = std.math.inf(f64);
    for (4..64) |n| {
        const dt = @as(f64, @floatFromInt(n)) / 2 / 820;
        const x = round.from[0] + dt * round.velocity[0] - dx;
        const z = round.from[2] + dt * round.velocity[2] - dz;
        const ground = m.groundY(x, z);
        const under = round.from[1] + dt * round.velocity[1] - dy;
        const offset = @abs(under - ground);
        const tile = m.cellOf(x, z);
        if (offset >= closest or !m.isWalkable(tile.x, tile.z)) continue;
        closest = offset;
        grazer.x = x;
        grazer.z = z;
        // The nearest cell can still leave the small head off the line.
        grazer.y = under;
    }
    errdefer std.debug.print("nearest head under line {d}, health {d}, rex {d}\n", .{ closest, grazer.health, rex.health });
    try t.expect(closest < 0.4);
    @import("../survival/survival_gear.zig").advance(s);
    try t.expect(g.air[0] == null and grazer.health < other);
    try t.expectEqual(before, rex.health);
    try t.expectEqual(.running, s.scenario.status);
}

test "win-retry Last Patrol can hit a moving airborne and swimming target" {
    for ([_]bool{ true, false }) |flying| {
        var game = try Fixture.init(.cull, false);
        defer game.deinit();
        const s = &game.s;
        try s.submit(.{ .scenario = .begin });
        const b = &s.population.?.herd;
        const i = try animal(s, if (flying) "quetzalcoatlus" else "deinosuchus");
        const d = b.kernel.dinoRow(i);
        const m = &park.world.get().map;
        if (flying) {
            const center = m.cellCenter(64, 64);
            d.x = center.x;
            d.z = center.z;
            d.y = m.groundY(center.x, center.z);
            cruise(s, i);
        } else {
            for (m.flags, 0..) |flags, cell| {
                if (flags & park.map.WATER == 0 or m.sea[cell] != 0) continue;
                const id: i64 = @intCast(cell);
                const at = m.cellCenter(@mod(id, m.n), @divTrunc(id, m.n));
                if (m.water_level - m.groundY(at.x, at.z) < 1) continue;
                d.x = at.x;
                d.y = m.water_level - 0.25;
                d.z = at.z;
                break;
            } else return error.NoDeepWater;
            d.speed = 2;
            d.state = park.animals.DS.DS_SWIM;
        }
        try trial.placeForShot(s, i);
        const g = &s.survival.gear;
        const before = d.health;
        try t.expectEqual(i, mission.hunters(s).nearest.?.index);
        try s.submit(.{ .survival = .{ .fire = .sights } });
        // Advance the body over the short muzzle-to-target flight.
        d.x += @sin(d.heading) * d.speed * 3 / 820;
        d.z += @cos(d.heading) * d.speed * 3 / 820;
        @import("../survival/survival_gear.zig").advance(s);
        errdefer std.debug.print("flying {any} hp {d}, y {d}, water {d}, hits {d}\n", .{ flying, d.health, d.y, m.water_level, g.current.hits });
        try t.expect(g.air[0] == null and d.health < before);
        try t.expectEqual(1, g.current.hits);
        try t.expectEqual(4, g.loaded);
    }
}

test "win-retry pig and rex can steer, rest, eat and interrupt a meal in role" {
    const wild = @import("../wildlife/wildlife.zig");
    for ([_]scenario.Id{ .pig, .rex }) |level| {
        errdefer std.debug.print("playing {s}\n", .{@tagName(level)});
        var game = try Fixture.init(level, false);
        defer game.deinit();
        const s = &game.s;
        try s.submit(.{ .scenario = .begin });
        const st = &s.scenario;
        const b = &s.population.?.herd;
        const before = mission.body(s).?;
        const yaw = before.heading + 0.3;
        try s.submit(.{ .scenario = .{ .input = .{ .forward = 1, .running = true, .yaw = yaw, .ticks = 8 } } });
        try t.expectError(error.NoFoodOrWater, s.submit(.{ .scenario = .feed }));
        for (0..8) |_| try s.step();
        const moving = mission.body(s).?;
        try t.expect(std.math.hypot(moving.x - before.x, moving.z - before.z) > 0.01);
        try t.expect(@abs(moving.heading - before.heading) > 0.001);
        try t.expectEqual(0, st.input.ticks);
        if (level == .rex) {
            const d = b.kernel.dinoRow(st.subject.?.index);
            d.health = 0.5;
            d.hunger = 0.6;
            d.thirst = 0.4;
            const i = try animal(s, "thescelosaurus");
            const meal = b.kernel.dinoRow(i);
            meal.x = d.x + @sin(d.heading);
            meal.z = d.z + @cos(d.heading);
            meal.y = park.world.get().map.groundY(meal.x, meal.z);
            try t.expect(@import("../dinosaurs/dino_damage.zig").hurt(b, i, 1e9, null));
        } else {
            const pig = wild.stockAt(s, st.stock).?;
            pig.health = 0.5;
            pig.hunger = 0.6;
            pig.thirst = 0.4;
        }
        for (0..5) |_| try s.step();
        const still = mission.body(s).?;
        try t.expect(still.speed < 0.01 and still.health > 0.5 and still.hunger >= 0.6);
        try s.submit(.{ .scenario = .feed });
        for (0..4) |_| try s.step();
        const fed = mission.body(s).?;
        try t.expect(fed.hunger < still.hunger);
        try s.submit(.{ .scenario = .{ .input = .{ .forward = 1, .yaw = yaw, .ticks = 1 } } });
        try s.step();
        try t.expect(mission.body(s).?.hunger >= fed.hunger);
        try t.expectEqual(.running, st.status);
    }
}

fn ridgePut(d: *park.animals.Dino, c: [2]u16, above: f64) void {
    const m = &park.world.get().map;
    const p = m.cellCenter(c[0], c[1]);
    d.x = p.x;
    d.z = p.z;
    d.y = @max(m.water_level, m.groundY(p.x, p.z)) + above;
}

fn ridgeClimb(s: *Simulation, ticks: usize) !void {
    const yaw = s.scenario.input.yaw;
    for (0..ticks) |n| {
        if (n % 8 == 0) try s.submit(.{ .scenario = .{ .input = .{ .lift = 1, .yaw = yaw, .ticks = 9 } } });
        try s.step();
    }
}

// Ridge Lift (Matt, 2026-12-20): the markers count only in order and in
// the air, and landing by the beach wins.
test "win-retry Ridge Lift passes markers in order and wins on the beach" {
    const layout = @import("mission_layout.zig");
    const flight = @import("../player/played_flight.zig");
    const thermals = @import("../../world/thermals.zig");
    const motor = @import("../player/owner_motor.zig");
    var game = try Fixture.init(.ridge, false);
    defer game.deinit();
    const s = &game.s;
    const st = &s.scenario;
    const course = st.definition().course;
    const budget = @as(u32, st.definition().flaps) * HZ;
    try s.submit(.{ .scenario = .begin });
    const h = st.subject.?;
    try t.expect(flight.canFly(s, h));
    try t.expectEqual(0, st.gate);
    try t.expectEqual(try layout.marker(course, 0), st.goal);
    try t.expectEqual(budget, st.flap);
    const m = &park.world.get().map;
    // The HUD and compass follow the flyer, and it starts facing the
    // first marker.
    const flyer = s.population.?.herd.kernel.dinoRow(h.index);
    try t.expectEqual(flyer.x, mission.body(s).?.x);
    const first = scenario.marker(s).?;
    const toward = std.math.atan2(first.x - flyer.x, first.z - flyer.z);
    try t.expect(@abs(park.map.wrapPi(flyer.heading - toward)) < 0.01);

    // The south wind lifts air up the south face of the first marker's
    // peak and sinks it on the north face.
    const sky = motor.sky(s);
    try t.expect(sky.wind_z > 5 and @abs(sky.wind_x) < 0.01);
    const peak = m.cellCenter(course[0][0], course[0][1]);
    var up: f64 = 0;
    var down: f64 = 0;
    for (1..20) |n| {
        const r: f64 = @floatFromInt(n * 4);
        up = @max(up, thermals.ridge(m, sky, peak.x, m.groundY(peak.x, peak.z - r) + 10, peak.z - r));
        down = @min(down, thermals.ridge(m, sky, peak.x, m.groundY(peak.x, peak.z + r) + 10, peak.z + r));
    }
    try t.expect(up > 2 and down < 0);

    // Climbing spends wing time only while it flaps in the air.
    try ridgeClimb(s, 45);
    try t.expect(flight.flying(s, h));
    try t.expect(st.flap <= budget - 40 and st.flap > budget - 46);

    // The second marker does not count before the first.
    const d = s.population.?.herd.kernel.dinoRow(h.index);
    ridgePut(d, course[1], 30);
    try s.step();
    try t.expectEqual(0, st.gate);
    for (0..course.len - 1) |i| {
        ridgePut(d, course[i], 30);
        try s.step();
        try t.expectEqual(i + 1, st.gate);
    }
    try t.expectEqual(.running, st.status);

    // Out of wing time over the beach, Descend sets it down and wins.
    st.flap = 0;
    ridgePut(d, course[course.len - 1], 1);
    // Slowed to a stall over it, as a player brings it in.
    const air = &s.population.?.herd.plans[h.index].wild.air;
    air.x = 0;
    air.z = 0;
    air.top = 0;
    for (0..HZ * 20) |n| {
        if (n % 8 == 0) try s.submit(.{ .scenario = .{ .input = .{ .lift = -1, .yaw = st.input.yaw, .ticks = 9 } } });
        try s.step();
        if (st.status != .running) break;
    }
    try t.expectEqual(.won, st.status);
}

test "win-retry Ridge Lift ends when a flyer out of wing time touches down short of the beach" {
    var game = try Fixture.init(.ridge, false);
    defer game.deinit();
    const s = &game.s;
    const st = &s.scenario;
    try s.submit(.{ .scenario = .begin });
    try ridgeClimb(s, 45);
    // No wing time left: Climb no longer flaps, and the glide ends on the
    // ground well short of the beach.
    st.flap = 0;
    const d = s.population.?.herd.kernel.dinoRow(st.subject.?.index);
    ridgePut(d, st.definition().course[2], 0.02);
    for (0..HZ * 60) |n| {
        if (n % 8 == 0) try s.submit(.{ .scenario = .{ .input = .{ .lift = 1, .yaw = st.input.yaw, .ticks = 9 } } });
        try s.step();
        if (st.status != .running) break;
    }
    try t.expectEqual(.lost, st.status);
    try t.expectEqual(.grounded, st.reason);
}
