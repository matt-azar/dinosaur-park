//! A played Quetzalcoatlus swoops on livestock and guests, carries them,
//! lets go of them, and the fall hurts what it dropped.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const sp = park.spatial;
const SF = park.animals.SF;
const g = park.guests;
const Scene = @import("../dinosaurs/life_test.zig").Scene;
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Handle = @import("../simulation/entities.zig").Handle;
const played = @import("played_animal.zig");
const swoop = @import("played_swoop.zig");
const control = @import("../dinosaurs/animal_control.zig");
const stock = @import("../wildlife/stock_birth.zig");
const flight_ai = @import("../wildlife/wild_flight.zig");
const wild = @import("../wildlife/wildlife.zig");

fn fly(s: *Simulation, lift: f64, ticks: usize) !void {
    for (0..ticks) |n| {
        if (n % 8 == 0) try s.submit(.{ .animal = .{ .input = .{ .lift = lift, .yaw = played.input(s).yaw, .ticks = 9 } } });
        try s.step();
    }
}

/// Puts the flying animal `back` meters short of (x, z), `up` meters over
/// the ground, gliding at 20 m/s straight at it.
fn approach(s: *Simulation, h: Handle, x: f64, z: f64, back: f64, up: f64) void {
    const b = &s.population.?.herd;
    const d = b.kernel.dinoRow(h.index);
    const a = &b.plans[h.index].wild.air;
    const dx = x - d.x;
    const dz = z - d.z;
    const len = std.math.hypot(dx, dz);
    d.x = x - dx / len * back;
    d.z = z - dz / len * back;
    d.y = park.world.get().map.roadY(d.x, d.z) + up;
    d.heading = std.math.atan2(dx, dz);
    a.x = dx / len * 20;
    a.z = dz / len * 20;
    a.top = 0;
    a.y = 0;
    s.owner.animal.input.yaw = d.heading;
}

/// A bearing from (x, z) along which no cell within `reach` meters has a
/// building or a tree.
fn clearSide(x: f64, z: f64, reach: f64) ?f64 {
    const m = &park.world.get().map;
    for (0..32) |i| {
        const bearing = @as(f64, @floatFromInt(i)) / 32 * std.math.tau;
        var clear = true;
        var r: f64 = 1;
        while (r <= reach) : (r += 0.5) {
            const c = m.cellOf(x + @sin(bearing) * r, z + @cos(bearing) * r);
            if (!m.inBounds(c.x, c.z) or m.isBuilt(c.x, c.z) or m.tree[m.index(c.x, c.z)] != 0) {
                clear = false;
                break;
            }
        }
        if (clear) return bearing;
    }
    return null;
}

fn until(s: *Simulation, ticks: usize, comptime done: fn (*Simulation) bool) !void {
    for (0..ticks) |_| {
        if (done(s)) return;
        try fly(s, 0, 1);
    }
    return error.TimedOut;
}
fn holding(s: *Simulation) bool {
    return swoop.carrying(s) != .none;
}
fn settled(s: *Simulation) bool {
    return s.owner.grip.phase == .none;
}

fn airborne(p: *Scene) !Handle {
    const h = try p.founder("quetzalcoatlus", 60, 60, false);
    try p.census();
    p.s.progress.mode = .sandbox;
    wild.prepare(&p.s);
    const s = &p.s;
    try s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
    try fly(s, 1, 300);
    try t.expect(played.flying(s));
    return h;
}

test "played flight: a low swoop grabs a goat, carries it, survives a save, and a high drop kills it" {
    var p = try Scene.init(true);
    defer p.deinit();
    const goat = try stock.grown(&p.s.population.?.herd, sp.GOAT, 40, 40);
    var h = try airborne(&p);
    var s = &p.s;
    const a = control.stockAt(s, goat).?;
    const home = .{ a.x, a.z };
    // Too high: it is told to fly lower.
    approach(s, h, a.x, a.z, 30, swoop.low + 10);
    try t.expectError(error.TooHighToSwoop, s.submit(.{ .animal = .interact }));
    // Nothing ahead: nothing to swoop on.
    approach(s, h, a.x, a.z, 30, 12);
    const d = s.population.?.herd.kernel.dinoRow(h.index);
    d.heading += std.math.pi;
    try t.expectError(error.NothingToSwoopOn, s.submit(.{ .animal = .interact }));

    approach(s, h, a.x, a.z, 30, 12);
    try s.submit(.{ .animal = .interact });
    try t.expectEqual(swoop.Phase.swoop, s.owner.grip.phase);
    try until(s, 90, holding);
    try t.expectEqual(swoop.Held.stock, swoop.carrying(s));
    const b = &s.population.?.herd;
    const row = control.stockRow(s, goat).?;
    try t.expect(flight_ai.aloft(b, row));
    try t.expect(b.kernel.stockRow(row).has(SF.SF_CONTROLLED));
    // It flies on with the goat in its feet, below it.
    try fly(s, 1, 60);
    try t.expect(played.flying(s) and holding(s));
    const body = played.body(s).?;
    const held = control.stockAt(s, goat).?;
    try t.expect(held.y < body.y and std.math.hypot(held.x - body.x, held.z - body.z) < 3);

    // A save made while it carries the goat opens with the goat still held.
    try p.reload();
    s = &p.s;
    try t.expect(played.flying(s) and holding(s));
    try t.expect(control.stockAt(s, goat).?.has(SF.SF_CONTROLLED));

    // High over dry ground it lets go: the goat falls and dies of it.
    h = s.owner.animal.subject.?;
    const dd = s.population.?.herd.kernel.dinoRow(h.index);
    dd.x = home[0];
    dd.z = home[1];
    dd.y = park.world.get().map.roadY(dd.x, dd.z) + 40;
    try fly(s, 0, 1);
    try s.submit(.{ .animal = .interact });
    try t.expectEqual(swoop.Phase.fall, s.owner.grip.phase);
    try until(s, 15 * 6, settled);
    const dead = control.stockAt(s, goat).?;
    try t.expect(dead.has(SF.SF_DEAD));
    try t.expect(!dead.has(SF.SF_CONTROLLED));
    try t.expect(@abs(dead.y - park.world.get().map.roadY(dead.x, dead.z)) < 0.05);
    try t.expectEqual(@as(u32, 0), s.population.?.herd.plans[h.index].wild.air.carry);
}

test "played flight: a pig dropped from low walks away unhurt, and landing sets a carried one down" {
    var p = try Scene.init(true);
    defer p.deinit();
    const pig = try stock.grown(&p.s.population.?.herd, sp.PIG, 40, 40);
    const h = try airborne(&p);
    const s = &p.s;
    const a = control.stockAt(s, pig).?;
    approach(s, h, a.x, a.z, 30, 10);
    try s.submit(.{ .animal = .interact });
    try until(s, 90, holding);
    // Straight after the grab, just over the ground: a short, safe drop.
    const d = s.population.?.herd.kernel.dinoRow(h.index);
    d.y = park.world.get().map.roadY(d.x, d.z) + 3;
    try fly(s, 0, 1);
    const health = control.stockAt(s, pig).?.health;
    try s.submit(.{ .animal = .interact });
    try until(s, 15 * 3, settled);
    const down = control.stockAt(s, pig).?;
    try t.expect(!down.has(SF.SF_DEAD | SF.SF_CONTROLLED));
    try t.expect(down.health >= health - 1e-9);

    // Grab it again and land with it: it is set down unhurt.
    try fly(s, 1, 200);
    const again = control.stockAt(s, pig).?;
    approach(s, h, again.x, again.z, 30, 10);
    try s.submit(.{ .animal = .interact });
    try until(s, 90, holding);
    try fly(s, -1, 300);
    try t.expect(!played.flying(s));
    try until(s, 15 * 3, settled);
    const set = control.stockAt(s, pig).?;
    try t.expect(!set.has(SF.SF_DEAD | SF.SF_CONTROLLED));
    try t.expect(set.health >= health - 1e-9);
}

test "played flight: leaving the animal mid-air lets go of what it carries" {
    var p = try Scene.init(true);
    defer p.deinit();
    const goat = try stock.grown(&p.s.population.?.herd, sp.GOAT, 40, 40);
    const h = try airborne(&p);
    const s = &p.s;
    const a = control.stockAt(s, goat).?;
    approach(s, h, a.x, a.z, 30, 12);
    try s.submit(.{ .animal = .interact });
    try until(s, 90, holding);
    try s.submit(.{ .animal = .release });
    try t.expect(!played.active(s));
    try t.expectEqual(swoop.Phase.fall, s.owner.grip.phase);
    for (0..15 * 8) |_| try s.step();
    try t.expectEqual(swoop.Phase.none, s.owner.grip.phase);
    try t.expect(!control.stockAt(s, goat).?.has(SF.SF_CONTROLLED));
}

test "played flight: it swoops on a guest only while the player flies it, and the fall puts the guest in the clinic's care" {
    const fixture = @import("../staff/operation_test.zig");
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    _ = try fixture.firstCouple(s);
    const party = &s.visits.parties.items[0];
    const guest = party.members[1].handle;
    const r = party.members[1].row(&s.visitors);
    const hatch = @import("../dinosaurs/hatch.zig");
    const m = &park.world.get().map;
    // Hatched on open ground near the guest.
    const cell = m.cellOf(r[g.SX], r[g.SZ]);
    const spot = m.nearestWalkable(cell.x + 12, cell.z, 10);
    // Founders are a reserve's: hatch one as a reserve would.
    const env = &s.population.?.herd.kernel.env;
    env.reserve = true;
    const h = try hatch.founder(&s.population.?, s.catalog.?.data(), .{ .species = "quetzalcoatlus", .x = @intCast(spot.x), .z = @intCast(spot.z) }, false);
    env.reserve = false;
    s.population.?.herd.kernel.dinoRow(h.index).growth = 1;
    try s.step();
    try s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
    try fly(s, 1, 300);
    try t.expect(played.flying(s));
    // Until the guest walks to where one side has no building or tree in
    // the way of the dive.
    for (0..600) |_| {
        if (clearSide(r[g.SX], r[g.SZ], 24) != null) break;
        try fly(s, 1, 1);
    }
    // A party's leader is not taken: the follower is the prey here.
    // Every other guest is held still, out of the way.
    for (s.visits.parties.items) |*other| for (other.people()) |member| s.visitors.kernel.setFlag(@intCast(member.handle.index), g.FROZEN, if (member.handle.eql(guest)) 0 else 1);
    const from = clearSide(r[g.SX], r[g.SZ], 24) orelse return error.NoClearApproach;
    const d0 = s.population.?.herd.kernel.dinoRow(h.index);
    d0.x = r[g.SX] + @sin(from) * 30;
    d0.z = r[g.SZ] + @cos(from) * 30;
    approach(s, h, r[g.SX], r[g.SZ], 24, 9);
    try s.submit(.{ .animal = .interact });
    try t.expect(s.owner.grip.guest != null and s.owner.grip.guest.?.eql(guest));
    try until(s, 90, holding);
    try t.expectEqual(swoop.Held.guest, swoop.carrying(s));
    try t.expect(g.int(r[g.FLAGS]) & g.FROZEN != 0);
    try fly(s, 1, 30);
    try t.expect(r[g.SY] > m.groundY(r[g.SX], r[g.SZ]) + 0.5);
    // Dropped from about nine meters: hurt, not killed.
    const d = s.population.?.herd.kernel.dinoRow(h.index);
    d.y = m.roadY(d.x, d.z) + 10;
    try fly(s, 0, 1);
    try s.submit(.{ .animal = .interact });
    try until(s, 15 * 4, settled);
    try t.expect(g.int(r[g.FLAGS]) & g.FROZEN == 0);
    try t.expect(s.population.?.registry.contains(guest));
    var found = false;
    for (s.ops.cases.rows.items) |case| {
        if (case.visit.cause == .fall) found = true;
    }
    try t.expect(found);
}

test "played flight: a flyer darted high up drops the goat it carries, and the fall kills it" {
    var p = try Scene.init(true);
    defer p.deinit();
    const goat = try stock.grown(&p.s.population.?.herd, sp.GOAT, 40, 40);
    const h = try airborne(&p);
    const s = &p.s;
    const a = control.stockAt(s, goat).?;
    const home = .{ a.x, a.z };
    approach(s, h, a.x, a.z, 30, 12);
    try s.submit(.{ .animal = .interact });
    try until(s, 90, holding);
    const d = s.population.?.herd.kernel.dinoRow(h.index);
    d.x = home[0];
    d.z = home[1];
    d.y = park.world.get().map.roadY(d.x, d.z) + 35;
    try fly(s, 0, 1);
    d.state = park.animals.DS.DS_SLEEP;
    try s.step();
    try t.expect(!played.active(s));
    // It falls over several ticks, not all at once.
    try s.step();
    try t.expectEqual(swoop.Phase.fall, s.owner.grip.phase);
    try t.expect(control.stockAt(s, goat).?.y > park.world.get().map.roadY(home[0], home[1]) + 20);
    for (0..15 * 8) |_| try s.step();
    try t.expectEqual(swoop.Phase.none, s.owner.grip.phase);
    const dead = control.stockAt(s, goat).?;
    try t.expect(dead.has(SF.SF_DEAD) and !dead.has(SF.SF_CONTROLLED));
}
