//! A played Quetzalcoatlus's attack in the air (Matt, 2026-12-20): flying
//! low, it swoops down on a goat, a pig or a guest ahead and below and
//! carries it off. Attack again lets go, and what it held falls and is
//! hurt by the fall (`fall_damage.zig`). Guests are taken only by a flyer
//! the player controls: the AI's flyers never hunt people.
//!
//! The swoop is the played flyer's strike in the air (`played_animal.act`
//! sends the attack here while it flies). Livestock is carried as the AI's
//! hunting trips carry a kill (`wild_flight`: `air.carry`, the row's
//! `carrier`, `wild_flight.hold` for where it hangs), and is kept from its
//! own herd's steps while held as a played animal is (`SF_CONTROLLED`). A
//! held guest is a guest row the guest steps leave alone (`FROZEN`). The
//! grip is saved with the owner (`owner.State.grip`).
const std = @import("std");
const park = @import("park");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Handle = @import("../simulation/entities.zig").Handle;
const motor = @import("owner_motor.zig");
const control = @import("../dinosaurs/animal_control.zig");
const wild_flight = @import("../wildlife/wild_flight.zig");
const fall_damage = @import("../survival/fall_damage.zig");
const clock = @import("../../integration/clock.zig");
const an = park.animals;
const sp = park.spatial;
const SF = an.SF;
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
const turn = 2.2;
const dive = 14.0;
const longest = 4.0;
/// Its feet close on what passes within this many meters of them.
const grab_reach = 2.2;
/// After a swoop it pulls up for this long, toward this climb angle.
const pull_up = 1.0;
const climb_angle = 0.35;
const dt = clock.TICK;

pub const Phase = enum(u8) { none, swoop, carry, fall };
pub const Held = enum(u8) { none, stock, guest };

/// What the played flyer has in its feet, is swooping on, or has let
/// fall. One at a time: it can't swoop again until a dropped one lands.
pub const Grip = struct {
    phase: Phase = .none,
    held: Held = .none,
    /// The livestock number, for `held == .stock`.
    stock: u32 = 0,
    guest: ?Handle = null,
    /// The flyer, while it swoops or carries.
    flyer: ?Handle = null,
    /// Seconds into the swoop, then left of the pull-up after it.
    timer: f64 = 0,
    climb_out: f64 = 0,
    /// A falling one's velocity, and the highest it was on the way down.
    vx: f64 = 0,
    vy: f64 = 0,
    vz: f64 = 0,
    top: f64 = 0,

    pub fn valid(self: Grip) bool {
        for ([_]f64{ self.timer, self.climb_out, self.vx, self.vy, self.vz, self.top }) |v|
            if (!std.math.isFinite(v) or @abs(v) > 1e5) return false;
        if (self.timer < 0 or self.timer > longest + 1 or self.climb_out < 0 or self.climb_out > pull_up) return false;
        if ((self.held == .stock) != (self.stock != 0)) return false;
        if ((self.held == .guest) != (self.guest != null)) return false;
        if (self.guest) |h| if (h.kind != .guest or h.generation == 0) return false;
        if (self.flyer) |h| if (h.kind != .dinosaur or h.generation == 0) return false;
        return switch (self.phase) {
            .none => self.held == .none and self.flyer == null and self.climb_out == 0 or
                self.held == .none and self.flyer != null and self.climb_out > 0,
            .swoop, .carry => self.held != .none and self.flyer != null,
            .fall => self.held != .none,
        };
    }
};

fn grip(s: *Simulation) *Grip {
    return &s.owner.grip;
}

fn herd(s: *Simulation) *@import("../dinosaurs/dinos.zig").DinoBatch {
    return &s.population.?.herd;
}

/// What the flyer is carrying, if anything.
pub fn carrying(s: *const Simulation) Held {
    const gr = &s.owner.grip;
    return if (gr.phase == .carry) gr.held else .none;
}
/// Whether it can swoop from here: flying, holding nothing, low enough.
pub fn canSwoop(s: *const Simulation, h: Handle) bool {
    return s.owner.grip.phase == .none and height(s, h) <= low;
}
/// Its height over whatever is under it, as the glider sees the floor.
pub fn height(s: *const Simulation, h: Handle) f64 {
    const d = s.population.?.herd.kernel.dinoRow(h.index);
    return d.y - motor.floorAt(s, d.x, d.z).y;
}
/// What a held stock row or guest is called, for the HUD.
pub fn heldName(s: *const Simulation) []const u8 {
    const gr = &s.owner.grip;
    return switch (gr.held) {
        .none => "",
        .guest => "the guest",
        .stock => blk: {
            const a = control.stockAt(s, gr.stock) orelse break :blk "it";
            break :blk if (a.kind == @as(f64, @floatFromInt(sp.PIG))) "the pig" else "the goat";
        },
    };
}

// ---- Choosing prey ---------------------------------------------------------

const Prey = struct { held: Held, stock: u32 = 0, guest: ?Handle = null, x: f64, y: f64, z: f64 };

fn stockFree(b: anytype, i: usize) bool {
    const a = b.kernel.stockRow(i);
    return !a.has(SF.SF_DEAD | SF.SF_GONE | SF.SF_CONTROLLED) and !wild_flight.aloft(b, i) and !control.swimming(a);
}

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
            const a = control.stockAt(s, gr.stock) orelse return null;
            return .{ a.x, a.y, a.z };
        },
        .guest => {
            const h = gr.guest.?;
            if (!s.population.?.registry.contains(h)) return null;
            const r = s.visitors.kernel.d[h.index * g.ROW ..][0..g.ROW];
            if (g.int(r[g.FLAGS]) & (g.IN_PARK | g.DEAD) != g.IN_PARK) return null;
            return .{ r[g.SX], r[g.SY], r[g.SZ] };
        },
    }
}

/// The best prey ahead and below: the nearest by distance, with a penalty
/// for how far off the heading it lies.
fn choose(s: *Simulation, h: Handle) ?Prey {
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
    for (k.s_live, 0..) |live, i| {
        if (live == 0 or !stockFree(b, i)) continue;
        const a = k.stockRow(i);
        const rate = Look.rate(a.x - d.x, a.y - d.y, a.z - d.z, fx, fz) orelse continue;
        if (rate >= score) continue;
        score = rate;
        best = .{ .held = .stock, .stock = @intFromFloat(a.number), .x = a.x, .y = a.y, .z = a.z };
    }
    for (s.visits.parties.items) |*p| {
        for (p.people(), 0..) |person, m| {
            if (!guestFree(s, p, m)) continue;
            const r = person.row(&s.visitors);
            const rate = Look.rate(r[g.SX] - d.x, r[g.SY] - d.y, r[g.SZ] - d.z, fx, fz) orelse continue;
            if (rate >= score) continue;
            score = rate;
            best = .{ .held = .guest, .guest = person.handle, .x = r[g.SX], .y = r[g.SY], .z = r[g.SZ] };
        }
    }
    return best;
}

/// Whether the prey of a swoop can still be taken.
fn stillFree(s: *Simulation, gr: *const Grip) bool {
    switch (gr.held) {
        .none => return false,
        .stock => {
            const i = control.stockRow(s, gr.stock) orelse return false;
            return stockFree(herd(s), i);
        },
        .guest => {
            const h = gr.guest.?;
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
    if (gr.phase != .none) return error.AnimalBusy;
    if (height(s, h) > low) return error.TooHighToSwoop;
    const prey = choose(s, h) orelse return error.NothingToSwoopOn;
    gr.* = .{ .phase = .swoop, .held = prey.held, .stock = prey.stock, .guest = prey.guest, .flyer = h };
}

/// The flyer's feet: where it holds what it carries (`wild_flight.hold`).
pub fn feetNow(s: *Simulation, h: Handle) [3]f64 {
    return feet(s, h);
}
fn feet(s: *Simulation, h: Handle) [3]f64 {
    const b = herd(s);
    const d = b.kernel.dinoRow(h.index);
    const at = wild_flight.hold(d, &b.plans[h.index]);
    return .{ d.x + @sin(d.heading) * at.ahead, d.y - at.hang, d.z + @cos(d.heading) * at.ahead };
}

/// The middle of what it swoops on, where its feet close.
fn middle(gr: *const Grip, at: [3]f64) [3]f64 {
    return .{ at[0], at[1] + @as(f64, if (gr.held == .guest) 0.9 else 0.4), at[2] };
}

fn rotateToward(v: @Vector(3, f64), aim: @Vector(3, f64), most: f64) @Vector(3, f64) {
    const speed = @sqrt(@reduce(.Add, v * v));
    const aim_len = @sqrt(@reduce(.Add, aim * aim));
    if (speed < 1e-6 or aim_len < 1e-6) return v;
    const a = v / @as(@Vector(3, f64), @splat(speed));
    const b = aim / @as(@Vector(3, f64), @splat(aim_len));
    const cos = std.math.clamp(@reduce(.Add, a * b), -1, 1);
    const angle = std.math.acos(cos);
    if (angle <= most) return b * @as(@Vector(3, f64), @splat(speed));
    // Turn by `most` in the plane of the two directions.
    var side = b - a * @as(@Vector(3, f64), @splat(cos));
    const side_len = @sqrt(@reduce(.Add, side * side));
    if (side_len < 1e-9) return v;
    side /= @as(@Vector(3, f64), @splat(side_len));
    const out = a * @as(@Vector(3, f64), @splat(@cos(most))) + side * @as(@Vector(3, f64), @splat(@sin(most)));
    return out * @as(@Vector(3, f64), @splat(speed));
}

fn closest(from: [3]f64, to: [3]f64, point: [3]f64) f64 {
    const ab = @Vector(3, f64){ to[0] - from[0], to[1] - from[1], to[2] - from[2] };
    const ap = @Vector(3, f64){ point[0] - from[0], point[1] - from[1], point[2] - from[2] };
    const len = @reduce(.Add, ab * ab);
    const t = if (len > 1e-9) std.math.clamp(@reduce(.Add, ap * ab) / len, 0, 1) else 0;
    const off = ap - ab * @as(@Vector(3, f64), @splat(t));
    return @sqrt(@reduce(.Add, off * off));
}

/// The flight step's part in a swoop (`played_flight.step`, after the
/// glider has flown its tick): bend the dive toward the prey, close the
/// feet on it, and pull up after. `before` is where its feet were.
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
            const now = feet(s, h);
            if (closest(before, now, at) <= grab_reach) {
                try take(s, h);
            } else {
                // Aim the body so the feet meet it: a level offset of the
                // feet ahead, and their hang below.
                const b = herd(s);
                const hold = wild_flight.hold(b.kernel.dinoRow(h.index), &b.plans[h.index]);
                const ahead = @Vector(3, f64){ @sin(c.yaw) * hold.ahead, 0, @cos(c.yaw) * hold.ahead };
                const target = @Vector(3, f64){ at[0], at[1] + hold.hang, at[2] } - ahead;
                const aim = target - @Vector(3, f64){ c.x, c.y, c.z };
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

/// The feet close on the prey: from now on it hangs below the flyer.
fn take(s: *Simulation, h: Handle) !void {
    const gr = grip(s);
    const b = herd(s);
    switch (gr.held) {
        .none => return,
        .stock => {
            const i = try control.holdStock(s, gr.stock);
            b.plans[h.index].wild.air.carry = gr.stock;
            b.stock.social[i].carrier = @intCast(h.index);
        },
        .guest => {
            const id: i64 = @intCast(gr.guest.?.index);
            s.visitors.kernel.setFlag(id, g.FROZEN, 1);
            s.visitors.kernel.clearRoute(id);
        },
    }
    gr.phase = .carry;
    gr.timer = 0;
    gr.climb_out = pull_up;
    s.events.emit(.{ .tick = s.time.tick, .kind = .owner, .detail = if (gr.held == .guest) "swoop_guest" else "swoop_stock" });
    hang(s, h);
}

/// What it carries hangs below its feet, as a kill does.
fn hang(s: *Simulation, h: Handle) void {
    const gr = grip(s);
    var at = feet(s, h);
    const m = &park.world.get().map;
    const b = herd(s);
    const d = b.kernel.dinoRow(h.index);
    // On the map, under the flyer at its edge.
    const edge = @as(f64, @floatFromInt(m.n)) * m.cellSize() - 0.001;
    at[0] = std.math.clamp(at[0], 0, edge);
    at[2] = std.math.clamp(at[2], 0, edge);
    // Kept just off the ground: the feet never push it under.
    const y = @max(surface(m, at[0], at[2]) + 0.15, at[1]);
    switch (gr.held) {
        .none => {},
        .stock => if (control.stockAt(s, gr.stock)) |a| {
            a.x = at[0];
            a.y = y;
            a.z = at[2];
            a.heading = d.heading;
            a.speed = 0;
            a.region = @floatFromInt(an.Ground.now().regionOf(a.x, a.z));
        },
        .guest => {
            const r = s.visitors.kernel.d[gr.guest.?.index * g.ROW ..][0..g.ROW];
            r[g.SX] = at[0];
            r[g.SY] = y - 0.9;
            r[g.SZ] = at[2];
            r[g.SYAW] = d.heading;
        },
    }
    gr.top = y;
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
        w.air.carry = 0;
    };
    if (gr.held == .stock) if (control.stockRow(s, gr.stock)) |i| {
        herd(s).stock.social[i].carrier = -1;
    };
    const at = heldPosition(s, gr) orelse return free(s, gr);
    gr.* = .{ .phase = .fall, .held = gr.held, .stock = gr.stock, .guest = gr.guest, .vx = vx, .vy = std.math.clamp(vy, -40, 40), .vz = vz, .top = at[1] };
}

/// Each fixed step, after the flyer's own: what it carries follows it,
/// what it dropped falls, and a flyer that stopped flying lets go.
pub fn advance(s: *Simulation) !void {
    const gr = grip(s);
    if (gr.phase == .none) {
        if (gr.climb_out > 0 and !flyerFlying(s, gr)) gr.* = .{};
        return;
    }
    // Sold, eaten, taken home or out of the park while held.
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

/// Forget the grip, handing back whatever it held to its own steps: a
/// goat or pig to its herd, on walkable ground, and a guest to the guests'.
fn free(s: *Simulation, gr: *Grip) void {
    const was = gr.*;
    gr.* = .{};
    if (s.population == null or was.phase == .swoop or was.phase == .none) return;
    if (was.flyer) |h| if (s.population.?.registry.contains(h)) {
        const air = &herd(s).plans[h.index].wild.air;
        if (was.held == .stock and air.carry == was.stock) air.carry = 0;
    };
    switch (was.held) {
        .none => {},
        .stock => if (control.stockRow(s, was.stock)) |i| {
            herd(s).stock.social[i].carrier = -1;
            control.releaseStock(s, was.stock);
            ground(s, i);
        },
        .guest => if (s.population.?.registry.contains(was.guest.?)) {
            s.visitors.kernel.setFlag(@intCast(was.guest.?.index), g.FROZEN, 0);
        },
    }
}

/// A goat or pig put down where it can stand: on the nearest walkable
/// cell (not a building, a tree or water), at the ground's height.
fn ground(s: *Simulation, i: usize) void {
    const m = &park.world.get().map;
    const a = herd(s).kernel.stockRow(i);
    const c = m.cellOf(a.x, a.z);
    if (!m.inBounds(c.x, c.z) or !m.isWalkable(c.x, c.z) or m.isBuilt(c.x, c.z)) {
        const near = m.nearestWalkable(c.x, c.z, 24);
        if (m.inBounds(near.x, near.z)) {
            const pt = m.cellCenter(near.x, near.z);
            a.x = pt.x;
            a.z = pt.z;
        }
    }
    if (!control.swimming(a)) a.y = m.roadY(a.x, a.z);
    a.px, a.py, a.pz = .{ a.x, a.y, a.z };
    a.region = @floatFromInt(an.Ground.now().regionOf(a.x, a.z));
}

/// Handed back to the park view or the flyer brought down: let go.
pub fn letGo(s: *Simulation) !void {
    const gr = grip(s);
    switch (gr.phase) {
        .carry => try drop(s),
        .swoop => gr.* = .{},
        .none => gr.* = .{},
        .fall => {},
    }
}

/// The flyer lands with it: it sets it down at its feet.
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

fn surface(m: *const park.map.Map, x: f64, z: f64) f64 {
    const floor = m.roadY(x, z);
    const c = m.cellOf(x, z);
    return if (m.inBounds(c.x, c.z) and m.isWater(c.x, c.z) and !m.isBridge(c.x, c.z)) @max(floor, m.waterY(x, z)) else floor;
}

/// A dropped animal or guest falls under gravity, slowed a little by the
/// air, and is hurt by the fall when it lands.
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
    // A guest's row is at the feet; the drop is measured at the middle.
    const mid: f64 = if (gr.held == .guest) 0.9 else 0;
    gr.top = @max(gr.top, at[1] + mid);
    const floor = surface(m, x, z);
    const landed = y <= floor;
    if (landed) y = floor;
    place(s, gr, x, y, z);
    if (!landed) return;
    // A hurt guest whose party is in a building or on a ride lies where
    // the guest fell until the party is back on foot to be helped.
    const drop_m = gr.top - (floor + mid);
    const lc = m.cellOf(x, z);
    const water = m.inBounds(lc.x, lc.z) and m.isWater(lc.x, lc.z) and !m.isBridge(lc.x, lc.z);
    if (gr.held == .guest and fall_damage.injury(drop_m, water) > 0 and !partyOnFoot(s, gr.guest.?)) {
        gr.vx = 0;
        gr.vy = 0;
        gr.vz = 0;
        return;
    }
    try land(s, gr, x, z, drop_m);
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
        .none => {},
        .stock => if (control.stockAt(s, gr.stock)) |a| {
            a.x = x;
            a.y = y;
            a.z = z;
            a.region = @floatFromInt(an.Ground.now().regionOf(x, z));
        },
        .guest => {
            const r = s.visitors.kernel.d[gr.guest.?.index * g.ROW ..][0..g.ROW];
            r[g.SX] = x;
            r[g.SY] = y;
            r[g.SZ] = z;
        },
    }
}

/// It hits the ground (or the water) after falling `drop` meters.
fn land(s: *Simulation, gr: *Grip, x: f64, z: f64, drop_m: f64) !void {
    const m = &park.world.get().map;
    const c = m.cellOf(x, z);
    const water = m.inBounds(c.x, c.z) and m.isWater(c.x, c.z) and !m.isBridge(c.x, c.z);
    const hurt = fall_damage.injury(drop_m, water);
    const what = gr.*;
    gr.* = .{};
    switch (what.held) {
        .none => {},
        .stock => {
            const i = control.stockRow(s, what.stock) orelse return;
            // Its herd has it again (on the bank if it fell in the water).
            control.releaseStock(s, what.stock);
            ground(s, i);
            const b = herd(s);
            const a = b.kernel.stockRow(i);
            if (hurt > 0 and !a.has(SF.SF_DEAD)) {
                const kind = b.stock.kinds[@intFromFloat(a.kind)];
                _ = @import("../dinosaurs/hunting.zig").harm(b, i, hurt * kind.hp * (0.4 + 0.6 * a.growth), null);
            }
        },
        .guest => try landGuest(s, what.guest.?, hurt),
    }
}

fn landGuest(s: *Simulation, h: Handle, hurt: f64) !void {
    const k = &s.visitors.kernel;
    const id: i64 = @intCast(h.index);
    const r = k.d[h.index * g.ROW ..][0..g.ROW];
    const m = &park.world.get().map;
    // Out of the water onto the nearest bank: guests do not swim.
    var c = m.cellOf(r[g.SX], r[g.SZ]);
    if (!m.inBounds(c.x, c.z) or !m.isWalkable(c.x, c.z)) {
        const bank = m.nearestWalkable(c.x, c.z, 24);
        if (m.inBounds(bank.x, bank.z)) {
            const pt = m.cellCenter(bank.x, bank.z);
            r[g.SX] = pt.x;
            r[g.SZ] = pt.z;
            c = bank;
        }
    }
    r[g.SY] = m.groundY(r[g.SX], r[g.SZ]);
    r[g.PX] = r[g.SX];
    r[g.PY] = r[g.SY];
    r[g.PZ] = r[g.SZ];
    k.setFlag(id, g.FROZEN, 0);
    const medical = @import("../staff/dispatch_medical.zig");
    if (hurt >= fall_damage.fatal) {
        if (try medical.fatalityAs(s, h, "fell")) return;
    }
    if (hurt > 0) {
        if (try medical.emergency(s, h, .fall)) return;
    }
    // Unhurt. One who walks with a party rejoins it (`guests.follow`). One
    // alone goes back to the nearest path, or is treated for the fright.
    if (r[g.LEADER] >= 0) return;
    if (m.isPath(c.x, c.z)) return;
    const path = nearestPath(m, c.x, c.z, 24) orelse {
        _ = try medical.emergency(s, h, .panic);
        return;
    };
    const pt = m.cellCenter(path.x, path.z);
    r[g.SX] = pt.x;
    r[g.SZ] = pt.z;
    r[g.SY] = m.groundY(pt.x, pt.z);
    r[g.PX] = r[g.SX];
    r[g.PY] = r[g.SY];
    r[g.PZ] = r[g.SZ];
}

fn nearestPath(m: *const park.map.Map, cx: i64, cz: i64, radius: i64) ?park.map.Cell {
    var ring: i64 = 0;
    while (ring <= radius) : (ring += 1) {
        var best: ?park.map.Cell = null;
        var near: i64 = std.math.maxInt(i64);
        var z = cz - ring;
        while (z <= cz + ring) : (z += 1) {
            var x = cx - ring;
            while (x <= cx + ring) : (x += 1) {
                if (@max(@abs(x - cx), @abs(z - cz)) != ring) continue;
                if (!m.inBounds(x, z) or !m.isPath(x, z)) continue;
                const d2 = (x - cx) * (x - cx) + (z - cz) * (z - cz);
                if (d2 < near) {
                    near = d2;
                    best = .{ .x = x, .z = z };
                }
            }
        }
        if (best) |b| return b;
    }
    return null;
}

/// A restored grip must name what it holds, as it was left.
pub fn validate(s: *Simulation) !void {
    const gr = grip(s);
    if (!gr.valid()) return error.InvalidOwner;
    if (gr.phase == .none and gr.flyer == null) return;
    if (s.population == null) return error.InvalidOwner;
    if (gr.phase != .fall) if (gr.flyer) |h| if (!s.population.?.registry.contains(h)) return free(s, gr);
    switch (gr.held) {
        .none => {},
        .stock => {
            const i = control.stockRow(s, gr.stock) orelse return error.InvalidOwner;
            const a = herd(s).kernel.stockRow(i);
            if (gr.phase != .swoop and !a.has(SF.SF_CONTROLLED)) return error.InvalidOwner;
        },
        .guest => {
            const h = gr.guest.?;
            if (!s.population.?.registry.contains(h)) return error.InvalidOwner;
            const r = s.visitors.kernel.d[h.index * g.ROW ..][0..g.ROW];
            const frozen = g.int(r[g.FLAGS]) & g.FROZEN != 0;
            if (frozen != (gr.phase != .swoop)) return error.InvalidOwner;
        },
    }
}

test {
    _ = @import("played_swoop_test.zig");
    _ = fall_damage;
}
