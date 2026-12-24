//! A played Quetzalcoatlus flies (Matt, 2026-12-20) with the helicopter's
//! controls through the shared free-flight model (`owner_motor.glide`),
//! as a glider (`owner_motor.Glider`): W/S pitch (fast or slow), A/D bank
//! and turn, Climb (Space) leaps off and flaps, Descend (C) spills lift,
//! and it lands when it touches ground it can walk on. In the air it
//! is airborne like the AI's flyers, so hunters, herds, fences and the
//! exhibit's accounting treat it the same; its free flight is marked
//! `Stray.played` and keeps its velocity in `Flight` (see `ecology.zig`).
const std = @import("std");
const park = @import("park");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Handle = @import("../simulation/entities.zig").Handle;
const Input = @import("owner.zig").Input;
const motor = @import("owner_motor.zig");
const flight = @import("../wildlife/wild_flight.zig");
const tired = @import("../dinosaurs/rest.zig");
const swoop = @import("played_swoop.zig");
const an = park.animals;
const sp = park.spatial;
const DS = an.DS;

/// It flies as a glider (`motor.Glider`, Matt 2026-12-20), not with the
/// helicopter's figures: no hover, speed and height trade, banks to turn.
pub const wings = motor.Wings{ .margin = -0.01, .glider = .{} };
/// The leap that launches it, as azhdarchids are thought to have vaulted
/// off all fours (Habib, 2008): meters a second forward and up. Flapping
/// carries it on to flying speed.
const leap = .{ 6.5, 4.5 };
/// Seconds after a takeoff of full burst power, and over which it then
/// eases to cruise power: the climb-out (`motor.Glider.launch`). Holding
/// Climb, it clears 10 m in about 40 m and stays up while its stamina lasts.
const climb_out = .{ 3.0, 3.0 };
/// Share of its flapping strength below which it comes down, Climb or not.
const weak = 0.5;
/// A takeoff needs this much growth, as the AI's flights do.
const grown = 0.5;
/// Seconds of flight per meter of height, for the legs and wingbeat of
/// the landing pose (`wild_wings.airborne`).
const flare = 1.0 / 3.0;

fn plan(s: *Simulation, h: Handle) *@import("../dinosaurs/dinos.zig").Plan {
    return &s.population.?.herd.plans[h.index];
}
fn row(s: *Simulation, h: Handle) *an.Dino {
    return s.population.?.herd.kernel.dinoRow(h.index);
}

/// Whether the dinosaur's species flies, and it is grown enough and not
/// too tired to take off.
pub fn isFlyer(s: *const Simulation, h: Handle) bool {
    const b = &(s.population orelse return false).herd;
    const w = &b.plans[h.index].wild;
    return w.species < b.ecology.species.len and b.ecology.species[w.species].flies;
}
pub fn canFly(s: *const Simulation, h: Handle) bool {
    const b = &(s.population orelse return false).herd;
    const defs = b.ecology.species;
    const w = &b.plans[h.index].wild;
    const d = b.kernel.dinoRow(h.index);
    return defs.len != 0 and w.species < defs.len and defs[w.species].flies and d.growth >= grown and tired.canLaunch(d, &b.plans[h.index]) and w.manual.action != .rest;
}
pub fn flying(s: *const Simulation, h: Handle) bool {
    const w = &(s.population orelse return false).herd.plans[h.index].wild;
    return w.airborne and w.air.stray == .played;
}

fn cell(m: *const park.map.Map, x: f64, z: f64) i32 {
    const c = m.cellOf(x, z);
    const n: i64 = @intCast(m.n);
    return @intCast(m.index(std.math.clamp(c.x, 0, n - 1), std.math.clamp(c.z, 0, n - 1)));
}

fn takeOff(s: *Simulation, h: Handle) void {
    const b = &s.population.?.herd;
    const d = row(s, h);
    const p = plan(s, h);
    const w = &p.wild;
    const m = &park.world.get().map;
    // Out of its own exhibit in a park it is on a foray, as the AI's
    // hunting trips are: not loose, and handed back it flies home.
    const here = m.cellOf(d.x, d.z);
    const home = if (p.home >= 0) m.regionAt(@rem(p.home, m.n), @divTrunc(p.home, m.n)) else -1;
    if (!b.kernel.env.reserve and !w.loose and w.foray < 0 and home >= 0 and m.isExhibit(home) and m.regionOf(here.x, here.z) == home)
        w.foray = cell(m, d.x, d.z);
    w.manual = .{};
    w.food = .none;
    w.food_cell = -1;
    w.airborne = true;
    w.air = .{ .stray = .played, .goal = cell(m, d.x, d.z), .span = 1, .x = leap[0] * @sin(d.heading), .z = leap[0] * @cos(d.heading), .top = leap[1] };
    p.route.clear();
    @import("../dinosaurs/hunting.zig").forget(d);
    d.state = DS.DS_IDLE;
    d.lease = 0;
    d.speed = 0;
    b.kernel.footwork.items[h.index] = .{};
}

fn land(s: *Simulation, h: Handle) void {
    const d = row(s, h);
    const p = plan(s, h);
    const w = &p.wild;
    const m = &park.world.get().map;
    w.airborne = false;
    w.air = .{};
    d.speed = 0;
    d.lease = 0;
    d.state = DS.DS_IDLE;
    d.y = m.roadY(d.x, d.z);
    if (w.foray >= 0) {
        const c = m.cellOf(d.x, d.z);
        if (m.regionOf(c.x, c.z) == m.regionAt(@rem(w.foray, m.n), @divTrunc(w.foray, m.n))) w.foray = -1;
    }
}

/// Each fixed step of a played flyer: Climb takes off from the ground,
/// then the helicopter's substeps fly it until it settles on open ground.
/// Returns how far it turned, for the view.
pub fn step(s: *Simulation, h: Handle, i: Input) !f64 {
    return stepWith(s, h, i, true);
}

/// `step` with a limit on flapping (Ridge Lift's budget): with `flaps`
/// false it can neither take off nor beat its wings, even low over water.
pub fn stepWith(s: *Simulation, h: Handle, given: Input, flaps: bool) !f64 {
    var i = given;
    if (!flaps) i.lift = @min(i.lift, 0);
    if (!flying(s, h)) {
        if (i.lift > 0 and canFly(s, h)) takeOff(s, h) else return 0;
    }
    const d = row(s, h);
    const a = &plan(s, h).wild.air;
    const old = d.heading;
    var c = motor.Craft{ .x = d.x, .y = d.y, .z = d.z, .vx = a.x, .vz = a.z, .yaw = d.heading, .bank = a.y, .climb = a.top };
    const m = &park.world.get().map;
    // Only where it can walk from: not a helipad or another building.
    const settle = struct {
        fn at(sim: *const Simulation, map: *const park.map.Map, x: f64, z: f64) bool {
            const under = map.cellOf(x, z);
            return motor.floorAt(sim, x, z).landing and map.inBounds(under.x, under.z) and map.isWalkable(under.x, under.z) and !map.isBuilt(under.x, under.z);
        }
    }.at;
    // Flapping weakens as it tires, and then it can only glide.
    var stick = i;
    stick.lift = @min(i.lift, tired.wingPower(plan(s, h)));
    // Climb keeps it off the ground only while its wings have the strength.
    // Without this it skimmed the ground forever with no stamina left.
    const climbing = i.lift > 0 and tired.wingPower(plan(s, h)) > weak;
    // Down on water, a roof or ground it cannot stand on, it flaps to stay up.
    if (flaps and c.y <= motor.floorAt(s, c.x, c.z).y + 0.3 and !settle(s, m, c.x, c.z)) stick.lift = 1;
    // A swoop dives: the stick is the swoop's, and it doesn't flap.
    const swooping = s.owner.grip.phase == .swoop;
    if (swooping) stick = .{ .forward = 1, .yaw = i.yaw, .ticks = i.ticks };
    const beak = swoop.beakNow(s, h);
    var w = wings;
    // What it carries it has to lift with the same wings and muscles.
    w.glider.?.mass += swoop.burden(s, h);
    w.glider.?.launch = std.math.clamp(1 - (a.elapsed - climb_out[0]) / climb_out[1], 0, 1);
    for (0..motor.substeps) |_| motor.glide(s, &c, stick, w, 0, false);
    if (!s.scenario.mission()) tired.flapped(plan(s, h), c.work);
    // The swoop bends its dive onto the prey and pulls up after.
    d.x = c.x;
    d.y = c.y;
    d.z = c.z;
    d.heading = c.yaw;
    const busy = try swoop.guide(s, h, &c, beak);
    const floor = motor.floorAt(s, c.x, c.z);
    const standing = settle(s, m, c.x, c.z);
    if (!busy and standing and c.y <= floor.y + 0.05 and !climbing) {
        d.x = c.x;
        d.z = c.z;
        d.heading = c.yaw;
        // It sets down a guest at its feet, and holds an animal down.
        try swoop.setDown(s);
        land(s, h);
        if (tired.wingPower(plan(s, h)) <= weak) tired.wearOut(d);
        return park.map.wrapPi(c.yaw - old);
    }
    d.x = c.x;
    d.y = c.y;
    d.z = c.z;
    d.heading = c.yaw;
    d.speed = std.math.hypot(c.vx, c.vz);
    d.state = DS.DS_IDLE;
    d.lease = 0;
    a.x = c.vx;
    a.z = c.vz;
    a.y = c.bank;
    a.top = c.climb;
    a.goal = cell(m, d.x, d.z);
    // Keep the wingbeat's phase when the clock wraps: whole turns of both
    // its rates (0.9 and 5.1 radians a second, `wild_wings.airborne`).
    a.elapsed += @import("../../integration/clock.zig").TICK;
    if (a.elapsed > 5e4) a.elapsed -= 2 * std.math.pi * 10.0 / 3.0 * 1000;
    // The drawn wings fold as the span runs out, and a spent span lands
    // it (`wild_flight`). Over ground it cannot land on, or while it flaps
    // along the ground to take off, keep them spread however low it flies.
    const least: f64 = if (standing and !climbing) 0.01 else 1.5;
    a.span = a.elapsed + @max(least, (c.y - floor.y) * flare);
    return park.map.wrapPi(c.yaw - old);
}

/// Rising (or sinking) air where the played flyer is, in m/s, for the
/// HUD's variometer: thermals it can circle in to climb.
pub fn risingAir(s: *const Simulation, h: Handle) f64 {
    if (!flying(s, h)) return 0;
    const d = s.population.?.herd.kernel.dinoRow(h.index);
    return @import("../../world/thermals.zig").rising(&park.world.get().map, motor.sky(s), d.x, d.y, d.z);
}

/// Handed back in the air, it glides down as an interrupted flight does
/// and the AI carries on from where it lands: away from its exhibit, as
/// on the AI's own forays, it hunts nearby for up to two minutes, then
/// flies home.
pub fn release(s: *Simulation, h: Handle) void {
    if (!flying(s, h)) return;
    flight.comeDown(row(s, h), plan(s, h), false);
}

test {
    _ = @import("played_flight_test.zig");
    _ = @import("../../world/thermals.zig");
}
