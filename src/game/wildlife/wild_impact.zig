//! Dinosaur.shot and Dinosaur.dart. The caller owns the game's damage
//! values, dose and timing. Reactions use ordinary herd routes and senses.
const std = @import("std");
const park = @import("park");
const tm = park.timers;
const ai = @import("../dinosaurs/behavior.zig");
const an = park.animals;
const sp = park.spatial;
const Sim = @import("../simulation/simulation.zig").Simulation;
const Handle = @import("../simulation/entities.zig").Handle;
const Point = [3]f64;
const Batch = @import("../dinosaurs/dinos.zig").DinoBatch;
const codec = @import("../dinosaurs/ecology.zig");
const flight = @import("wild_flight.zig");
const herd = @import("../dinosaurs/herd.zig");

/// Keep DIN1 unchanged for untouched herds. These few seconds of animation,
/// intent and momentum matter when a checkpoint interrupts an encounter.
pub const State = struct {
    flinch: f64 = 0,
    power: f64 = 0,
    side: f64 = 0,
    charge: f64 = 0,
    fall: enum(u8) { none, dive, drop } = .none,
    elapsed: f64 = 0,
    velocity: Point = @splat(0),
    danger: [2]f64 = @splat(0),

    pub fn active(self: *const State) bool {
        return self.flinch > 0 or self.charge > 0 or self.fall != .none;
    }

    fn validate(self: *const State, airborne: bool) !void {
        if (!self.active() or !(self.flinch >= 0 and self.flinch <= 1 and self.power >= 0 and self.power <= 1 and
            @abs(self.side) <= 1 and self.charge >= 0 and self.charge <= 6 and self.elapsed >= 0 and self.elapsed < 1e4) or
            (self.fall != .none and !airborne)) return error.InvalidAnimalImpact;
        for (self.velocity) |v| if (!(@abs(v) <= 256)) return error.InvalidAnimalImpact;
        for (self.danger) |v| if (!(@abs(v) <= 8192)) return error.InvalidAnimalImpact;
    }
};

pub fn count(b: *const Batch) u32 {
    var n: u32 = 0;
    for (b.kernel.d_live, 0..) |live, i| {
        if (live != 0 and b.plans[i].impact.active()) n += 1;
    }
    return n;
}

pub fn write(b: *const Batch, out: *std.Io.Writer, n: u32) !void {
    try out.writeInt(u32, n, .little);
    for (b.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const p = &b.plans[i];
        if (!p.impact.active()) continue;
        try p.impact.validate(p.wild.airborne);
        try out.writeInt(u32, @intCast(i), .little);
        try codec.encode(out, p.impact);
    }
}

pub fn read(b: *Batch, in: *std.Io.Reader) !void {
    const n = try in.takeInt(u32, .little);
    if (n == 0 or n > b.slots) return error.InvalidAnimalImpact;
    for (0..n) |_| {
        const i = try in.takeInt(u32, .little);
        if (i >= b.slots or b.kernel.d_live[i] == 0) return error.InvalidAnimalImpact;
        const p = &b.plans[i];
        if (p.impact.active()) return error.InvalidAnimalImpact;
        try codec.decode(in, &p.impact);
        try p.impact.validate(p.wild.airborne);
    }
}

pub fn advance(b: *Batch, i: usize, dt: f64) bool {
    const p = &b.plans[i];
    const a = &p.impact;
    if (a.flinch > 0) {
        a.flinch = @max(0, a.flinch - dt * 2);
        if (a.flinch == 0) {
            a.power = 0;
            a.side = 0;
        }
    }
    if (a.charge > 0) a.charge = tm.down(a.charge, dt);
    if (!p.wild.airborne) return false;
    const d = b.kernel.dinoRow(i);
    switch (ai.state(d)) {
        .sleep, .doze => flight.comeDown(d, p, true),
        .hunt, .flee, .fight, .defend => flight.comeDown(d, p, false),
        else => {},
    }
    if (a.fall == .none) return false;
    flight.falling(b, i, dt);
    return true;
}

pub fn hit(s: *Sim, i: usize, share: f64, from: Point, limb: bool) void {
    react(s, i, share, from, limb, true);
}

pub fn mounted(s: *Sim, i: usize, share: f64, from: Point) void {
    react(s, i, share, from, false, false);
}

fn react(s: *Sim, i: usize, share: f64, from: Point, limb: bool, on_foot: bool) void {
    const b = &s.population.?.herd;
    const d = b.kernel.dinoRow(i);
    if (d.has(sp.DEAD | sp.GONE)) return;
    const a = &b.plans[i].impact;
    const strength = std.math.clamp(0.35 + 3 * share, 0.35, 1);
    a.flinch = 1;
    a.power = @max(a.power, strength);
    const x = d.x - from[0];
    const z = d.z - from[2];
    a.side = if (on_foot) std.math.clamp((x * @cos(d.heading) - z * @sin(d.heading)) / @max(0.001, an.hyp(x, z)), -1, 1) else 0;
    if (limb) d.lame = @min(0.9, d.lame + 0.5);
    if (d.has(sp.CARRIED) or ai.state(d) == .sleep) return;
    d.stagger = @max(d.stagger, 0.5 + 0.7 * ((strength - 0.35) / 0.65));
    b.plans[i].wild.called = s.time.tick;
    if (on_foot and charge(s, i, from)) return;
    scatter(s, i, from, 28);
}

/// A dart in a sleeping animal tops up its sleep without a fresh onset.
pub fn dart(s: *Sim, h: Handle, from: Point, sleep: f64) bool {
    if (h.kind != .dinosaur or s.population == null or !s.population.?.registry.contains(h)) return false;
    const b = &s.population.?.herd;
    const d = b.kernel.dinoRow(h.index);
    if (d.has(sp.DEAD | sp.GONE | sp.CARRIED)) return false;
    if (ai.state(d) == .sleep) {
        b.plans[h.index].timer = @max(b.plans[h.index].timer, sleep);
        return true;
    }
    scatter(s, h.index, from, 12);
    return false;
}

fn charge(s: *Sim, i: usize, from: Point) bool {
    const b = &s.population.?.herd;
    const d = b.kernel.dinoRow(i);
    const p = &s.owner;
    if (b.plans[i].wild.airborne or d.growth < 0.4 or !d.has(sp.CARNIVORE) or ai.state(d) == .fight or
        an.hyp(d.x - from[0], d.z - from[2]) >= 100 or !p.exposed() or p.spared_until > s.time.tick) return false;
    if (!s.isReserve() and @import("../staff/operations.zig").guardNear(s, p.x, p.z, 12)) return false;
    if (herd.fireGuards(b, i, s.isReserve() and @import("../survival/camp.zig").nearFire(s, 9) != null)) return false;
    const g = an.Ground.now();
    const r = g.regionOf(d.x, d.z);
    if (r < 0 or g.regionOf(p.x, p.z) != r) return false;
    const cell = g.m.cellOf(p.x, p.z);
    const goal: i32 = @intCast(g.m.index(cell.x, cell.z));
    var turn = ai.Turn{ .batch = b };
    var routine = ai.Routine.init(&turn, i, r, s.time.tick);
    if (!(routine.routeTo(goal, .hunt) catch false)) return false;
    @import("../dinosaurs/hunting.zig").forget(d);
    d.lease = 0;
    // However tired it is of the last chase.
    d.hunt_rest = 0;
    routine.plan.impact.charge = 6;
    routine.plan.wild.pursuit = goal;
    routine.plan.think = 0.4;
    return true;
}

fn canFlee(d: *const an.Dino) bool {
    if (d.has(sp.DEAD | sp.CARRIED | sp.GONE) or @as(u32, @intFromFloat(d.dflags)) & an.DF.DF_CONTROLLED != 0) return false;
    return switch (ai.state(d)) {
        .sleep, .rampage, .fight, .hunt, .defend, .ambush, .to_swim, .swim, .fish, .return_bank, .wade, .flee => false,
        else => true,
    };
}

fn bolt(turn: *ai.Turn, i: usize, region: i32, tick: u64, from: Point, nearby: bool) bool {
    var routine = ai.Routine.init(turn, i, region, tick);
    const ran = if (nearby) herd.warned(&routine, from[0], from[2]) else herd.fleeFrom(&routine, from[0], from[2]);
    if (!(ran catch false)) return false;
    @import("../dinosaurs/hunting.zig").forget(routine.d);
    routine.d.lease = 0;
    return true;
}

fn scatter(s: *Sim, i: usize, from: Point, reach: f64) void {
    const b = &s.population.?.herd;
    const k = b.kernel;
    const d = k.dinoRow(i);
    if (!canFlee(d)) return;
    const g = an.Ground.now();
    const r = g.regionOf(d.x, d.z);
    var turn = ai.Turn{ .batch = b };
    const p = &b.plans[i];
    if (p.wild.airborne) {
        ai.pause(p, d, .flee, 0);
        p.impact.danger = .{ from[0], from[2] };
        flight.comeDown(d, p, false);
    } else if (r < 0 or !bolt(&turn, i, r, s.time.tick, from, false)) return;
    if (r < 0) return;
    for (k.d_live, 0..) |live, j| {
        if (turn.searches == 0) break;
        if (live == 0 or i == j or b.plans[i].wild.species != b.plans[j].wild.species) continue;
        const peer = k.dinoRow(j);
        if (!canFlee(peer) or b.plans[j].wild.airborne or g.regionOf(peer.x, peer.z) != r or
            an.hyp(d.x - peer.x, d.z - peer.z) >= reach) continue;
        _ = bolt(&turn, j, r, s.time.tick, from, true);
    }
}

const t = std.testing;
const hatch = @import("../dinosaurs/hatch.zig");
const wildlife = @import("wildlife.zig");

fn fixture() ![]u8 {
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    defer park.world.shutdown();
    return (try @import("../../world/island.zig").leveled(t.allocator, &catalog, 987, 128, .sandbox)).bytes;
}

fn game(bytes: []const u8) !Sim {
    const input = try @import("../../saves/format.zig").Capture.parse(bytes);
    try @import("../simulation/simulation.zig").loadMap(input, t.allocator);
    var s = try Sim.init(input, t.allocator);
    s.progress.mode = .reserve;
    wildlife.prepare(&s);
    return s;
}

test "impact survivors scatter once, limp, recover and charge an exposed owner" {
    const start = try fixture();
    defer t.allocator.free(start);
    defer park.world.shutdown();
    var s = try game(start);
    defer s.deinit();
    const pop = &s.population.?;
    const b = &pop.herd;
    const h = try hatch.founder(pop, s.catalog.?.data(), .{ .species = "edmontosaurus", .x = 64, .z = 7 }, false);
    const peer = try hatch.founder(pop, s.catalog.?.data(), .{ .species = "edmontosaurus", .x = 64, .z = 8 }, true);
    const d = b.kernel.dinoRow(h.index);
    const from = Point{ d.x - 6, d.y, d.z };
    hit(&s, h.index, 0.1, from, true);
    try t.expectEqual(.flee, ai.state(d));
    try t.expectEqual(.flee, ai.state(b.kernel.dinoRow(peer.index)));
    try t.expectEqual(0.5, d.lame);
    try t.expect(d.stagger > 0.5 and d.stagger < 1.2);
    hit(&s, h.index, 0.4, from, true);
    try t.expectEqual(0.9, d.lame);
    try t.expectEqual(1.2, d.stagger);
    try t.expectEqual(1, count(b));
    for (0..40) |_| try s.step();
    try t.expect(d.lame < 0.9 and d.lame > 0.8 and d.stagger == 0);
    try t.expectEqual(0, count(b));
    const place = park.world.get().map.cellCenter(64, 7);
    const rex = try hatch.founder(pop, s.catalog.?.data(), .{ .species = "tyrannosaurus", .x = 64, .z = 8 }, true);
    try s.submit(.{ .owner = .{ .place = .{ .x = place.x, .z = place.z } } });
    hit(&s, rex.index, 0.1, .{ place.x, place.y, place.z }, false);
    try t.expectEqual(.hunt, ai.state(b.kernel.dinoRow(rex.index)));
    try t.expectEqual(6, b.plans[rex.index].impact.charge);
}

test "impact flight resumes a limp descent before its sleep, death or escape" {
    const start = try fixture();
    defer t.allocator.free(start);
    const air = blk: {
        defer park.world.shutdown();
        var s = try game(start);
        defer s.deinit();
        const pop = &s.population.?;
        const h = try hatch.founder(pop, s.catalog.?.data(), .{ .species = "quetzalcoatlus", .x = 64, .z = 7 }, false);
        const d = pop.herd.kernel.dinoRow(h.index);
        const w = &pop.herd.plans[h.index].wild;
        d.hunger = 0.8;
        for (0..120) |_| {
            try s.step();
            if (w.airborne and w.air.elapsed > 3) break;
        }
        try t.expect(w.airborne and d.y > w.air.y + 2);
        break :blk try s.checkpoint(t.allocator);
    };
    defer t.allocator.free(air);
    const descent = blk: {
        defer park.world.shutdown();
        var s = try game(air);
        defer s.deinit();
        const h = s.population.?.registry.handle(.dinosaur, 0).?;
        const b = &s.population.?.herd;
        const d = b.kernel.dinoRow(0);
        const p = &b.plans[0];
        const from = Point{ d.x - 3, d.y, d.z };
        const y = d.y;
        try t.expect(!dart(&s, h, from, 240));
        try t.expectEqual(.dive, p.impact.fall);
        try t.expectEqual(y, d.y);
        try s.step();
        try t.expect(wildlife.sedateFor(&s, h, 90));
        try t.expect(!wildlife.load(&s, h));
        try t.expectEqual(.drop, p.impact.fall);
        try t.expect(dart(&s, h, from, 240));
        for (0..6) |_| try s.step();
        try t.expect(p.wild.airborne and p.impact.elapsed > 0 and p.impact.velocity[1] < 0);
        try t.expectEqual(240, p.timer);
        break :blk try s.checkpoint(t.allocator);
    };
    defer t.allocator.free(descent);
    for ([_]enum { sleep, dead, flee }{ .sleep, .dead, .flee }) |scenario| {
        defer park.world.shutdown();
        var s = try game(if (scenario == .sleep) descent else air);
        defer s.deinit();
        const b = &s.population.?.herd;
        const d = b.kernel.dinoRow(0);
        const p = &b.plans[0];
        switch (scenario) {
            .sleep => try t.expect(p.impact.fall == .drop and p.impact.velocity[1] < 0),
            .dead => try t.expect(@import("../dinosaurs/dino_damage.zig").wound(b, 0, 1)),
            .flee => hit(&s, 0, 0.1, .{ d.x - 3, d.y, d.z }, false),
        }
        try t.expect(p.wild.airborne);
        const y0 = d.y;
        for (0..120) |frame| {
            try s.step();
            if (frame == 1 and scenario == .dead) try t.expect(d.y != y0 and p.impact.elapsed > 0);
            if (!p.wild.airborne) break;
        }
        try t.expect(!p.wild.airborne and p.impact.fall == .none);
        try t.expectApproxEqAbs(park.world.get().map.roadY(d.x, d.z), d.y, 0.01);
        switch (scenario) {
            .sleep => {
                try t.expect(p.timer <= 240 and p.timer > 239.9);
                try t.expectEqual(.sleep, ai.state(d));
                p.timer = 0.1;
                for (0..10) |_| try s.step();
                try t.expect(ai.state(d) != .sleep);
            },
            .dead => try t.expect(d.has(sp.DEAD) and p.dead_s < 0.1),
            .flee => try t.expectEqual(.flee, ai.state(d)),
        }
    }
}

test "impact alarm respects a grown guard and a campfire" {
    const start = try fixture();
    defer t.allocator.free(start);
    defer park.world.shutdown();
    var s = try game(start);
    defer s.deinit();
    const pop = &s.population.?;
    const b = &pop.herd;
    const data = s.catalog.?.data();
    const p = park.world.get().map.cellCenter(64, 7);
    try s.submit(.{ .owner = .{ .place = .{ .x = p.x, .z = p.z } } });
    s.survival.life.pack.wood = 3;
    try s.submit(.{ .survival = .{ .build = .fire } });
    const from = Point{ p.x, p.y, p.z };
    const rex = try hatch.founder(pop, data, .{ .species = "tyrannosaurus", .x = 64, .z = 9 }, true);
    hit(&s, rex.index, 0.1, from, false);
    try t.expectEqual(.flee, ai.state(b.kernel.dinoRow(rex.index)));
    try t.expectEqual(0, b.plans[rex.index].impact.charge);
    const bolter = try hatch.founder(pop, data, .{ .species = "triceratops", .x = 64, .z = 10 }, true);
    const guard = try hatch.founder(pop, data, .{ .species = "triceratops", .x = 64, .z = 8 }, false);
    const young = try hatch.founder(pop, data, .{ .species = "triceratops", .x = 64, .z = 7 }, false);
    const calf = b.kernel.dinoRow(young.index);
    calf.growth = 0.5;
    try t.expect(!dart(&s, bolter, from, 240));
    try t.expectEqual(.flee, ai.state(b.kernel.dinoRow(bolter.index)));
    try t.expectEqual(.idle, ai.state(b.kernel.dinoRow(guard.index)));
    try t.expectEqual(.watch, ai.state(calf));
    try t.expectEqual(2, b.plans[young.index].timer);
}
