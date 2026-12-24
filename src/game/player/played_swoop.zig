//! A played Quetzalcoatlus's attack in the air (Matt, 2026-12-20): flying
//! low, it swoops down on a small animal, a carcass or a guest ahead and
//! below and carries it off. The grab kills (Matt, 2026-12-24). Attack
//! again lets go, and what it held falls. Guests are taken only by a
//! flyer the player controls: the AI's flyers never hunt people.
//!
//! The swoop is the played flyer's strike in the air (`played_animal.act`
//! sends the attack here while it flies). An animal in its beak is a load
//! like any other flyer's (`wildlife/flyer_load.zig`): the same weight
//! limit and fall. Guests leave no body, so a held one is a guest row the
//! guest steps leave alone (`FROZEN`) in the grip here, and counts as dead
//! once it has come down. The grip is saved with the owner (`owner.State.grip`).
const std = @import("std");
const park = @import("park");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Handle = @import("../simulation/entities.zig").Handle;
const motor = @import("owner_motor.zig");
const control = @import("../dinosaurs/animal_control.zig");
const load = @import("../wildlife/flyer_load.zig");
const hunter = @import("../wildlife/flyer_hunt.zig");
const rotateToward = hunter.rotateToward;
const closest = hunter.closest;
const grab_reach = hunter.grab_reach;
const clock = @import("../../integration/clock.zig");
const an = park.animals;
const sp = park.spatial;
const g = park.guests;

/// Meters above the ground (or water, or treetops) at or below which the
/// attack is a swoop. Higher up, the player is told to fly lower.
pub const low = 20.0;
/// How far ahead (meters, level) it looks for something to swoop on, and
/// how wide either side of its heading (radians).
const sight = 60.0;
const cone = 1.05;
/// How fast it bends its dive toward the prey, radians a second, the
/// least speed it dives at, and the longest a swoop lasts.
const turn = hunter.dive_turn;
const dive = 14.0;
const longest = 4.0;
/// After a swoop it pulls up for this long, toward this climb angle.
const pull_up = 1.0;
const climb_angle = 0.35;
const dt = clock.TICK;

pub const Phase = enum(u8) { none, swoop, carry, fall };
/// Saves store the index, so new ones go at the end.
pub const Held = enum(u8) { none, stock, guest, dinosaur };

/// What the played flyer is swooping on, or the guest it carries or has
/// let fall. Saves up to 0.5.0 also kept a carried or falling goat or pig
/// here (`validate`).
pub const Grip = struct {
    phase: Phase = .none,
    held: Held = .none,
    /// The livestock number, for `held == .stock`.
    stock: u32 = 0,
    /// The guest or dinosaur, for the others.
    who: ?Handle = null,
    /// The flyer, while it swoops or carries.
    flyer: ?Handle = null,
    /// Seconds into the swoop, then left of the pull-up after it.
    timer: f64 = 0,
    climb_out: f64 = 0,
    /// A falling one's velocity.
    vx: f64 = 0,
    vy: f64 = 0,
    vz: f64 = 0,
    /// Only kept for the layout of saves.
    top: f64 = 0,

    pub fn valid(self: Grip) bool {
        for ([_]f64{ self.timer, self.climb_out, self.vx, self.vy, self.vz, self.top }) |v|
            if (!std.math.isFinite(v) or @abs(v) > 1e5) return false;
        if (self.timer < 0 or self.timer > longest + 1 or self.climb_out < 0 or self.climb_out > pull_up) return false;
        if ((self.held == .stock) != (self.stock != 0)) return false;
        if ((self.held == .guest or self.held == .dinosaur) != (self.who != null)) return false;
        if (self.who) |h| if (h.kind != (if (self.held == .guest) @TypeOf(h.kind).guest else .dinosaur) or h.generation == 0) return false;
        if (self.flyer) |h| if (h.kind != .dinosaur or h.generation == 0) return false;
        return switch (self.phase) {
            .none => self.held == .none and self.flyer == null and self.climb_out == 0 or
                self.held == .none and self.flyer != null and self.climb_out > 0,
            .swoop => self.held != .none and self.flyer != null,
            .carry => (self.held == .stock or self.held == .guest) and self.flyer != null,
            .fall => self.held == .stock or self.held == .guest,
        };
    }
};

fn grip(s: *Simulation) *Grip {
    return &s.owner.grip;
}

fn herd(s: *Simulation) *@import("../dinosaurs/dinos.zig").DinoBatch {
    return &s.population.?.herd;
}

/// What it has in its beak in the air.
fn loaded(s: *const Simulation) ?*load.Load {
    const t = s.owner.animal.target() orelse return null;
    if (t != .dinosaur or s.population == null) return null;
    return load.of(&s.population.?.herd, t.dinosaur.index);
}
/// What the flyer is carrying, if anything.
pub fn carrying(s: *const Simulation) Held {
    const gr = &s.owner.grip;
    if (gr.phase == .carry) return gr.held;
    const l = loaded(s) orelse return .none;
    return if (l.stock) .stock else .dinosaur;
}
/// Whether it can swoop from here: flying, holding nothing, low enough.
pub fn canSwoop(s: *const Simulation, h: Handle) bool {
    return s.owner.grip.phase == .none and loaded(s) == null and height(s, h) <= low;
}
/// Its height over whatever is under it, as the glider sees the floor.
pub fn height(s: *const Simulation, h: Handle) f64 {
    const d = s.population.?.herd.kernel.dinoRow(h.index);
    return d.y - motor.floorAt(s, d.x, d.z).y;
}
/// What it holds is called, for the HUD.
pub fn heldName(s: *const Simulation) []const u8 {
    if (s.owner.grip.phase == .carry) return if (s.owner.grip.held == .guest) "the guest" else "it";
    const l = loaded(s) orelse return "it";
    const b = &s.population.?.herd;
    if (!l.stock) return "the carcass";
    return if (b.kernel.stockRow(l.row).kind == @as(f64, @floatFromInt(sp.PIG))) "the hog" else "the goat";
}

// ---- Choosing prey ---------------------------------------------------------

const Prey = struct { held: Held, stock: u32 = 0, who: ?Handle = null };

/// A guest the flyer may take: in the park, on foot and seen, not one a
/// medic, a ride or a building has. A party's leader is taken only when
/// alone: the others keep beside the leader (`guests.follow`), so they
/// would trail along the ground under the flyer.
fn guestFree(s: *Simulation, p: *@import("../visitors/visitor_records.zig").Party, member: usize) bool {
    if (s.isReserve() or !@import("../staff/dispatch_medical.zig").reachable(s, p)) return false;
    if (member == 0 and p.size > 1) return false;
    const r = p.people()[member].row(&s.visitors);
    const flags = g.int(r[g.FLAGS]);
    if (flags & (g.IN_PARK | g.DEAD | g.DOWN | g.HIDDEN | g.FROZEN | g.SPECIAL | g.BUS_WALK) != g.IN_PARK) return false;
    const state = g.int(r[g.STATE]);
    return state != g.S_RIDE and state != g.S_DOWN;
}

fn heldPosition(s: *Simulation, gr: *const Grip) ?[3]f64 {
    switch (gr.held) {
        .none => return null,
        .stock => {
            const i = control.stockRow(s, gr.stock) orelse return null;
            return hunter.middle(herd(s), true, i);
        },
        .dinosaur => {
            const h = gr.who.?;
            return if (s.population.?.registry.contains(h)) hunter.middle(herd(s), false, h.index) else null;
        },
        .guest => {
            const h = gr.who.?;
            if (!s.population.?.registry.contains(h)) return null;
            const r = s.visitors.kernel.d[h.index * g.ROW ..][0..g.ROW];
            if (g.int(r[g.FLAGS]) & (g.IN_PARK | g.DEAD) != g.IN_PARK) return null;
            return .{ r[g.SX], r[g.SY], r[g.SZ] };
        },
    }
}

/// The best prey ahead and below: the nearest by distance, with a penalty
/// for how far off the heading it lies. Tells the player when all there is
/// is too heavy to lift.
fn choose(s: *Simulation, h: Handle) !Prey {
    const b = herd(s);
    const d = b.kernel.dinoRow(h.index);
    const fx = @sin(d.heading);
    const fz = @cos(d.heading);
    var best: ?Prey = null;
    var score = std.math.inf(f64);
    const Look = struct {
        fn rate(dx: f64, dy: f64, dz: f64, ax: f64, az: f64) ?f64 {
            const level = std.math.hypot(dx, dz);
            if (level > sight or dy > 0.5) return null;
            const off = if (level > 1) std.math.acos(std.math.clamp((dx * ax + dz * az) / level, -1, 1)) else 0;
            if (off > cone) return null;
            return std.math.hypot(level, dy) * (1 + off);
        }
    };
    const k = b.kernel;
    var heavy = false;
    for (k.s_live, 0..) |live, i| {
        if (live == 0 or !load.free(b, h.index, true, i)) continue;
        const a = k.stockRow(i);
        const rate = Look.rate(a.x - d.x, a.y - d.y, a.z - d.z, fx, fz) orelse continue;
        if (!load.liftable(b, h.index, true, i)) {
            heavy = true;
            continue;
        }
        if (rate >= score) continue;
        score = rate;
        best = .{ .held = .stock, .stock = @intFromFloat(a.number) };
    }
    for (k.d_live, 0..) |live, i| {
        if (live == 0 or !load.free(b, h.index, false, i)) continue;
        const o = k.dinoRow(i);
        const rate = Look.rate(o.x - d.x, o.y - d.y, o.z - d.z, fx, fz) orelse continue;
        if (!load.liftable(b, h.index, false, i)) {
            heavy = true;
            continue;
        }
        if (rate >= score) continue;
        score = rate;
        best = .{ .held = .dinosaur, .who = s.population.?.registry.handle(.dinosaur, i) orelse continue };
    }
    for (s.visits.parties.items) |*p| {
        for (p.people(), 0..) |person, m| {
            if (!guestFree(s, p, m)) continue;
            const r = person.row(&s.visitors);
            const rate = Look.rate(r[g.SX] - d.x, r[g.SY] - d.y, r[g.SZ] - d.z, fx, fz) orelse continue;
            if (rate >= score) continue;
            score = rate;
            best = .{ .held = .guest, .who = person.handle };
        }
    }
    return best orelse if (heavy) error.TooHeavyToLift else error.NothingToSwoopOn;
}

/// Whether the prey of a swoop can still be taken.
fn stillFree(s: *Simulation, gr: *const Grip) bool {
    switch (gr.held) {
        .none => return false,
        .stock => {
            const i = control.stockRow(s, gr.stock) orelse return false;
            return load.liftable(herd(s), gr.flyer.?.index, true, i);
        },
        .dinosaur => return s.population.?.registry.contains(gr.who.?) and load.liftable(herd(s), gr.flyer.?.index, false, gr.who.?.index),
        .guest => {
            const h = gr.who.?;
            if (!s.population.?.registry.contains(h)) return false;
            for (s.visits.parties.items) |*p| {
                const m = p.idAt(h) orelse continue;
                return guestFree(s, p, m);
            }
            return false;
        },
    }
}

// ---- The attack ------------------------------------------------------------

/// The played flyer's attack in the air: let go of what it holds, or swoop
/// on the best prey below if it is low enough.
pub fn attack(s: *Simulation, h: Handle) !void {
    const gr = grip(s);
    if (gr.phase == .carry) return drop(s);
    if (load.drop(herd(s), h.index)) return;
    if (gr.phase != .none) return error.AnimalBusy;
    if (height(s, h) > low) return error.TooHighToSwoop;
    const prey = try choose(s, h);
    gr.* = .{ .phase = .swoop, .held = prey.held, .stock = prey.stock, .who = prey.who, .flyer = h };
}

/// Kilograms in its beak, for the wings (`played_flight.stepWith`).
pub fn burden(s: *Simulation, h: Handle) f64 {
    if (s.owner.grip.phase == .carry) return guest_kg;
    const l = load.of(herd(s), h.index) orelse return 0;
    return load.weight(herd(s), l.stock, l.row);
}
const guest_kg = 70.0;

/// Where its beak is.
pub fn beakNow(s: *Simulation, h: Handle) [3]f64 {
    return hunter.bill(herd(s), h.index);
}
/// The middle of what it swoops on, where its beak closes.
fn middle(gr: *const Grip, at: [3]f64) [3]f64 {
    return .{ at[0], at[1] + @as(f64, if (gr.held == .guest) 0.9 else 0), at[2] };
}

/// The flight step's part in a swoop (`played_flight.step`, after the
/// glider has flown its tick): bend the dive toward the prey, close the
/// beak on it, and pull up after. `before` is where its beak was.
/// Answers whether it must not land this tick.
pub fn guide(s: *Simulation, h: Handle, c: *motor.Craft, before: [3]f64) !bool {
    const gr = grip(s);
    if (gr.flyer == null or !gr.flyer.?.eql(h)) return false;
    var v = @Vector(3, f64){ c.vx, c.climb, c.vz };
    if (gr.phase == .swoop) {
        gr.timer = @min(longest + 1, gr.timer + dt);
        const prey = heldPosition(s, gr);
        // Stalled against a tree or a building, it has missed too.
        if (prey == null or !stillFree(s, gr) or gr.timer > longest or @sqrt(@reduce(.Add, v * v)) < 2) {
            miss(gr);
        } else {
            const at = middle(gr, prey.?);
            const now = beakNow(s, h);
            if (closest(before, now, at) <= grab_reach) {
                try take(s, h);
            } else {
                // Its beak, well ahead of its body, is what has to meet it.
                const aim = @Vector(3, f64){ at[0] - now[0], at[1] - now[1], at[2] - now[2] };
                const level = @Vector(3, f64){ aim[0], 0, aim[2] };
                // Passed it: the swoop missed.
                if (@reduce(.Add, level * @Vector(3, f64){ v[0], 0, v[2] }) < 0 and @sqrt(@reduce(.Add, level * level)) > grab_reach) {
                    miss(gr);
                } else {
                    v = rotateToward(v, aim, turn * dt);
                    const speed = @sqrt(@reduce(.Add, v * v));
                    if (speed < dive) v *= @as(@Vector(3, f64), @splat(dive / @max(speed, 1e-3)));
                }
            }
        }
    } else if (gr.climb_out > 0) {
        gr.climb_out = @max(0, gr.climb_out - dt);
        const level = std.math.hypot(v[0], v[2]);
        if (level > 1e-3) {
            const up = @Vector(3, f64){ v[0] / level, @tan(climb_angle), v[2] / level };
            v = rotateToward(v, up, turn * dt);
        }
        if (gr.climb_out == 0 and gr.phase == .none) gr.flyer = null;
    }
    c.vx = v[0];
    c.climb = v[1];
    c.vz = v[2];
    if (std.math.hypot(v[0], v[2]) > 0.5) c.yaw = std.math.atan2(v[0], v[2]);
    return gr.phase == .swoop or gr.climb_out > 0;
}

fn miss(gr: *Grip) void {
    const flyer = gr.flyer;
    gr.* = .{ .flyer = flyer, .climb_out = pull_up };
}

/// The beak closes on the prey: from now on it hangs from it.
fn take(s: *Simulation, h: Handle) !void {
    const gr = grip(s);
    const what = gr.held;
    switch (what) {
        .none => return,
        .stock, .dinosaur => {
            const row = if (what == .stock) control.stockRow(s, gr.stock) orelse return miss(gr) else gr.who.?.index;
            if (!try load.take(herd(s), h.index, what == .stock, row)) return miss(gr);
            gr.* = .{ .flyer = h, .climb_out = pull_up };
        },
        .guest => {
            const id: i64 = @intCast(gr.who.?.index);
            s.visitors.kernel.setFlag(id, g.FROZEN, 1);
            s.visitors.kernel.clearRoute(id);
            gr.phase = .carry;
            gr.timer = 0;
            gr.climb_out = pull_up;
            hang(s, h);
        },
    }
    s.events.emit(.{ .tick = s.time.tick, .kind = .owner, .detail = if (what == .guest) "swoop_guest" else "swoop_stock" });
}

/// A guest hangs from its beak, as prey does (`flyer_load.hang`).
fn hang(s: *Simulation, h: Handle) void {
    const gr = grip(s);
    var at = beakNow(s, h);
    const m = &park.world.get().map;
    const b = herd(s);
    const d = b.kernel.dinoRow(h.index);
    // On the map, under the flyer at its edge.
    const edge = @as(f64, @floatFromInt(m.n)) * m.cellSize() - 0.001;
    at[0] = std.math.clamp(at[0], 0, edge);
    at[2] = std.math.clamp(at[2], 0, edge);
    // Kept just off the ground: the beak never pushes the guest under.
    const y = @max(load.surface(m, at[0], at[2]) + 0.15, at[1]);
    switch (gr.held) {
        .none, .stock, .dinosaur => {},
        .guest => {
            const r = s.visitors.kernel.d[gr.who.?.index * g.ROW ..][0..g.ROW];
            r[g.SX] = at[0];
            r[g.SY] = y - 0.9;
            r[g.SZ] = at[2];
            r[g.SYAW] = d.heading;
        },
    }
}

/// Attack again: it lets go, with its own speed, from where it is.
pub fn drop(s: *Simulation) !void {
    const gr = grip(s);
    if (gr.phase != .carry) return;
    var vx: f64 = 0;
    var vy: f64 = 0;
    var vz: f64 = 0;
    if (gr.flyer) |h| if (s.population.?.registry.contains(h)) {
        const b = herd(s);
        const w = &b.plans[h.index].wild;
        if (w.airborne and w.air.stray == .played) {
            vx = w.air.x;
            vy = w.air.top;
            vz = w.air.z;
        } else if (w.airborne) {
            vx = b.plans[h.index].impact.velocity[0];
            vy = b.plans[h.index].impact.velocity[1];
            vz = b.plans[h.index].impact.velocity[2];
        }
    };
    if (heldPosition(s, gr) == null) return free(s, gr);
    gr.* = .{ .phase = .fall, .held = gr.held, .who = gr.who, .vx = vx, .vy = std.math.clamp(vy, -40, 40), .vz = vz };
}

/// Each fixed step, after the flyer's own: what it carries follows it,
/// what it dropped falls, and a flyer that stopped flying lets go.
pub fn advance(s: *Simulation) !void {
    const gr = grip(s);
    if (gr.phase == .none) {
        if (gr.climb_out > 0 and !flyerFlying(s, gr)) gr.* = .{};
        return;
    }
    // Sold, eaten, taken home or out of the park meanwhile.
    if (s.population == null or heldPosition(s, gr) == null) return free(s, gr);
    switch (gr.phase) {
        .none => {},
        .swoop => if (!flyerFlying(s, gr)) {
            gr.* = .{};
        },
        .carry => if (flyerFlying(s, gr)) hang(s, gr.flyer.?) else try drop(s),
        .fall => try fall(s),
    }
}

fn flyerFlying(s: *Simulation, gr: *const Grip) bool {
    const h = gr.flyer orelse return false;
    if (s.population == null or !s.population.?.registry.contains(h)) return false;
    const w = &herd(s).plans[h.index].wild;
    return w.airborne and w.air.stray == .played and @import("played_animal.zig").isDinosaur(s, h);
}

/// Forget the grip, handing a guest it held back to the guests' own steps.
fn free(s: *Simulation, gr: *Grip) void {
    const was = gr.*;
    gr.* = .{};
    if (s.population == null or was.phase == .swoop or was.phase == .none) return;
    if (was.held == .guest and s.population.?.registry.contains(was.who.?))
        s.visitors.kernel.setFlag(@intCast(was.who.?.index), g.FROZEN, 0);
}

/// Handed back to the park view or the flyer brought down: let go.
pub fn letGo(s: *Simulation) !void {
    const gr = grip(s);
    if (s.owner.animal.target()) |t| if (t == .dinosaur and s.population != null) {
        _ = load.drop(herd(s), t.dinosaur.index);
    };
    switch (gr.phase) {
        .carry => try drop(s),
        .swoop => gr.* = .{},
        .none => gr.* = .{},
        .fall => {},
    }
}

/// The flyer lands with a guest: it sets the guest down before it, as
/// `flyer_load` does with an animal.
pub fn setDown(s: *Simulation) !void {
    const gr = grip(s);
    if (gr.phase != .carry) {
        if (gr.phase == .swoop or gr.phase == .none) gr.* = .{};
        return;
    }
    try drop(s);
    gr.vx = 0;
    gr.vy = 0;
    gr.vz = 0;
}

/// A dropped guest falls under gravity, slowed a little by the air.
fn fall(s: *Simulation) !void {
    const gr = grip(s);
    const m = &park.world.get().map;
    gr.vy = @max(-50, gr.vy - 9.8 * dt);
    const drag = park.timers.keep(0.25, dt);
    gr.vx *= drag;
    gr.vz *= drag;
    const at = heldPosition(s, gr).?;
    const edge = @as(f64, @floatFromInt(m.n)) * m.cellSize() - 0.001;
    var x = std.math.clamp(at[0] + gr.vx * dt, 0, edge);
    var z = std.math.clamp(at[2] + gr.vz * dt, 0, edge);
    // Into a building or a tree's trunk it drops straight down instead.
    const c = m.cellOf(x, z);
    if (m.isBuilt(c.x, c.z)) {
        x = at[0];
        z = at[2];
        gr.vx = 0;
        gr.vz = 0;
    }
    var y = at[1] + gr.vy * dt;
    const floor = load.surface(m, x, z);
    const landed = y <= floor;
    if (landed) y = floor;
    place(s, gr, x, y, z);
    if (!landed) return;
    // The death waits while the party is in a building or on a ride.
    if (!partyOnFoot(s, gr.who.?)) {
        gr.vx, gr.vy, gr.vz = .{ 0, 0, 0 };
        return;
    }
    const h = gr.who.?;
    gr.* = .{};
    if (!try @import("../staff/dispatch_medical.zig").fatality(s, h)) s.visitors.kernel.setFlag(@intCast(h.index), g.FROZEN, 0);
}

fn partyOnFoot(s: *Simulation, h: Handle) bool {
    for (s.visits.parties.items) |*p| {
        if (p.idAt(h) == null) continue;
        return @import("../staff/dispatch_medical.zig").reachable(s, p);
    }
    return false;
}

fn place(s: *Simulation, gr: *const Grip, x: f64, y: f64, z: f64) void {
    switch (gr.held) {
        .none, .stock, .dinosaur => {},
        .guest => {
            const r = s.visitors.kernel.d[gr.who.?.index * g.ROW ..][0..g.ROW];
            r[g.SX] = x;
            r[g.SY] = y;
            r[g.SZ] = z;
        },
    }
}

/// A restored grip must name what it holds, as it was left.
pub fn validate(s: *Simulation) !void {
    const gr = grip(s);
    if (!gr.valid()) return error.InvalidOwner;
    if (gr.phase == .none and gr.flyer == null) return;
    if (s.population == null) return error.InvalidOwner;
    const reg = &s.population.?.registry;
    if (gr.phase != .fall and !reg.contains(gr.flyer.?)) {
        if (gr.phase != .carry or gr.held != .stock) return free(s, gr);
        // Its flyer was sold in the air: what it held falls.
        gr.* = .{ .phase = .fall, .held = .stock, .stock = gr.stock };
    }
    // What it dives on may have been sold since the last step.
    if (gr.phase == .swoop) {
        if (gr.held == .stock and control.stockRow(s, gr.stock) == null or gr.who != null and !reg.contains(gr.who.?)) return free(s, gr);
    }
    switch (gr.held) {
        .none => {},
        .stock => {
            const i = control.stockRow(s, gr.stock) orelse return error.InvalidOwner;
            if (gr.phase != .swoop) try adopt(s, gr, i);
        },
        .dinosaur => if (!s.population.?.registry.contains(gr.who.?)) return error.InvalidOwner,
        .guest => {
            const h = gr.who.?;
            if (!s.population.?.registry.contains(h)) return error.InvalidOwner;
            const r = s.visitors.kernel.d[h.index * g.ROW ..][0..g.ROW];
            const frozen = g.int(r[g.FLAGS]) & g.FROZEN != 0;
            if (frozen != (gr.phase != .swoop)) return error.InvalidOwner;
        },
    }
}

/// Saves up to 0.5.0 kept a goat or pig a played flyer carried or let fall
/// in the grip, held out of its herd as a played animal is. The one in its
/// feet `flyer_load.adopt` has taken over already.
fn adopt(s: *Simulation, gr: *Grip, i: usize) !void {
    const b = herd(s);
    const a = b.kernel.stockRow(i);
    if (!a.has(an.SF.SF_CONTROLLED)) return error.InvalidOwner;
    a.put(an.SF.SF_CONTROLLED, false);
    const was = gr.*;
    gr.* = .{};
    if (was.phase == .fall) try load.fell(b, i, .{ was.vx, was.vy, was.vz });
}

test {
    _ = @import("played_swoop_test.zig");
}
