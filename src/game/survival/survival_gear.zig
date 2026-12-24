//! Equipment and life records on the reserve. Only successful actions change
//! supplies. The camera can be put away while a reload or throw is in flight.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const Event = @import("../simulation/events.zig").Event;
const wild = @import("../wildlife/wild_target.zig");
const projectile = @import("../wildlife/wild_shot.zig");
const wildlife = @import("../wildlife/wildlife.zig");
const Handle = @import("../simulation/entities.zig").Handle;
const Owner = @import("../player/owner.zig").State;
const dt = @import("../../integration/clock.zig").TICK;

pub const capacity = 40;
pub const full = 5;
pub const cycle_ticks = 18;
pub const dart_cycle_ticks = 38;
pub const refill_ticks = 45;
pub const swing_ticks = 5;
pub const axe_ticks = 11;
const limit = @import("survival_outpost.zig").limit;
const reserve = @import("reserve.zig");
const codec = @import("../visitors/visitor_codec.zig");

// The survival record keeps first-kill order. A species appears once,
// including both livestock kinds, no matter how long this life lasts.
pub const Trophies = struct {
    pub const Entry = struct {
        kind: u16,
        count: u32,

        pub fn label(e: Entry, s: *const Sim, buf: []u8) ![]const u8 {
            const name: []const u8 = switch (e.kind) {
                reserve.goat => if (e.count == 1) "goat" else "goats",
                reserve.pig => if (e.count == 1) "hog" else "hogs",
                else => reserve.name(s, e.kind),
            };
            return std.fmt.bufPrint(buf, "{d} {s}", .{ e.count, name });
        }
    };
    entries: [reserve.kinds]Entry = undefined,
    len: u16 = 0,

    pub fn list(self: *const Trophies) []const Entry {
        return self.entries[0..self.len];
    }

    pub fn add(self: *Trophies, kind: u16) void {
        for (self.entries[0..self.len]) |*entry| {
            if (entry.kind == kind) {
                entry.count +|= 1;
                return;
            }
        }
        self.entries[self.len] = .{ .kind = kind, .count = 1 };
        self.len += 1;
    }

    pub fn validate(self: *const Trophies, s: *const Sim) !void {
        var seen = std.StaticBitSet(reserve.kinds).empty;
        var stock: u64 = 0;
        var quarry: u64 = 0;
        for (self.list()) |entry| {
            if (entry.kind >= reserve.kinds or entry.count == 0 or seen.isSet(entry.kind)) return error.InvalidTrophies;
            seen.set(entry.kind);
            if (entry.kind >= reserve.goat) {
                stock += entry.count;
            } else {
                if (entry.kind >= s.catalog.?.data().species.len) return error.InvalidTrophies;
                quarry += entry.count;
            }
        }
        // Older checkpoints retain aggregate kills whose species are unknown.
        const totals = &s.survival.gear.current;
        if (stock > totals.stock or quarry > totals.quarry) return error.InvalidTrophies;
    }

    pub fn write(self: *const Trophies, out: *std.Io.Writer) !void {
        if (self.len == 0) return;
        try out.writeAll("HUNT");
        try codec.put(out, self.len);
        for (self.list()) |entry| try codec.put(out, entry);
    }

    pub fn restore(self: *Trophies, in: *std.Io.Reader) !void {
        if (in.bufferedLen() < 4 or !std.mem.eql(u8, try in.peek(4), "HUNT")) return;
        in.toss(4);
        self.len = try codec.take(u16, in);
        if (self.len == 0 or self.len > self.entries.len) return error.InvalidTrophies;
        for (self.entries[0..self.len]) |*entry| entry.* = try codec.take(Entry, in);
    }
};

pub const Count = struct {
    quarry: u32 = 0,
    stock: u32 = 0,
    shots: u32 = 0,
    hits: u32 = 0,

    pub fn total(c: Count) u32 {
        return c.quarry +| c.stock;
    }
};

pub const Dart = struct {
    target: ?Handle = null,
    dose: f64 = 0,
    wait: u8 = 0,
};
pub const State = struct {
    steady: bool = false,
    lungs: u8 = 225,
    gasp: u8 = 0,
    dart_mode: bool = false,
    dart_cycle: u8 = 0,
    // The usual case is one active projectile per chamber. A paused
    // island can retain more while the player works the bolt.
    air: [2]?projectile.Shot = @splat(null),
    impact: projectile.Impact = .{},
    darts: [4]Dart = @splat(.{}),
    loaded: u8 = full,
    spare: u8 = 10,
    left: [limit]u8 = @splat(0),
    cycle: u8 = 0,
    reload: u8 = 0,
    axe: u8 = 0,
    jab: u8 = 0,
    spear: enum { none, carried, flying, down } = .none,
    shaft: wild.Flight = .{},
    current: Count = .{},
    previous: Count = .{},
    best: u32 = 0,

    pub fn validate(g: *const State, s: *const Sim) !void {
        if (g.lungs > 225 or g.gasp > 23) return error.InvalidBreath;
        if (g.dart_cycle > dart_cycle_ticks or (g.dart_cycle > 0 and !g.dart_mode) or (g.dart_mode and g.cycle != 0)) return error.InvalidGear;
        if (s.scenario.id != .stray and (g.dart_mode or g.air[1] != null)) return error.InvalidGear;
        for (g.air, 0..) |shot, n| {
            if (shot) |v| if (!v.valid(n == 1)) return error.InvalidShot;
        }
        const fx = g.impact;
        if (fx.tick > s.time.tick or @abs(fx.x) > 8192 or @abs(fx.z) > 8192 or @abs(fx.y) > 1800) return error.InvalidImpact;
        try checkDoses(&g.darts, s.scenario.id == .stray);
        if (s.scenario.more_doses) |*more| {
            if (s.scenario.darts() <= 4) return error.InvalidDart;
            try checkDoses(more, true);
        }
        const max_spare: u8 = if (s.scenario.id == .cull) @max(10, s.scenario.options().spare_rounds) else capacity;
        if (g.loaded > full or g.spare > max_spare or g.cycle > cycle_ticks or g.reload > refill_ticks or g.jab > swing_ticks or g.axe > axe_ticks or
            (g.reload > 0 and (g.cycle != 0 or g.spare == 0 or g.loaded == full)) or g.current.hits > g.current.shots or g.previous.hits > g.previous.shots or g.previous.total() > g.best) return error.InvalidGear;
        const st = &s.survival.outpost;
        for (g.left, 0..) |n, i| {
            if (n != 0 and (n > 9 or i >= st.count or st.sites[i].crate == null or st.sites[i].opened)) return error.InvalidCrate;
        }
        if (g.spear == .down or g.spear == .flying) {
            if (!g.shaft.valid(g.spear == .flying)) return error.InvalidSpear;
        } else if (!std.meta.eql(g.shaft, wild.Flight{})) return error.InvalidSpear;
    }
    pub fn finish(g: *State, rescued: bool) void {
        g.previous = g.current;
        g.best = @max(g.best, g.current.total());
        g.current = .{};
        g.air = @splat(null);
        g.impact = .{};
        g.axe = 0;
        g.steady = false;
        g.lungs = 225;
        g.gasp = 0;
        g.jab = 0;
        if (rescued) g.* = .{ .previous = g.previous, .best = g.best };
    }
    pub fn nearby(g: *const State, x: f64, z: f64) bool {
        return g.spear == .down and park.animals.hyp(g.shaft.x - x, g.shaft.z - z) <= 2.2;
    }
    pub fn collect(g: *State) void {
        g.spear = .carried;
        g.shaft = .{};
    }
    fn startReload(g: *State) !void {
        if (g.dart_mode or g.reload != 0) return error.GearBusy;
        if (g.loaded == full) return error.AlreadyLoaded;
        if (g.spare == 0) return error.NoSpareRounds;
        // A manual reload can begin immediately after firing. Its own
        // bolt animation supersedes the ordinary single-round cycle.
        g.cycle = 0;
        g.reload = refill_ticks;
    }
    pub fn crate(g: *State, s: *const Sim, index: usize) !u8 {
        if (g.spare >= capacity) return error.PackFull;
        const st = &s.survival.outpost;
        if (g.left[index] == 0) {
            var rng = park.rng.at(s.input.seed, st.sites[index].lot, st.rescues, 0x6372617465);
            g.left[index] = @intCast(4 + rng.below(6));
        }
        const n = @min(capacity - g.spare, g.left[index]);
        g.spare += n;
        g.left[index] -= n;
        return n;
    }
};

/// Only the platform at the top of a reserve lookout, never the stairs.
pub fn lookout(s: *const Sim) bool {
    const p = &s.owner;
    if (p.mode != .deck or p.dead) return false;
    const way = @import("../buildings/decks.zig").route(s, p.lot) orelse return false;
    return way.kind == .lookout and p.deck_dist >= way.total;
}

/// Where a weapon can be raised: on the ground or at a lookout's rail.
pub fn footing(s: *const Sim) bool {
    return s.owner.grounded() or lookout(s);
}

pub fn use(s: *Sim, action: @import("survival.zig").Action, e: *Event) !void {
    const can_use = s.owner.grounded() or (lookout(s) and switch (action) {
        .fire, .reload, .chamber, .steady, .dart => true,
        else => false,
    });
    if (s.scenario.playingAnimal() or !can_use or s.owner.swimming) return error.FindDryGround;
    const st = &s.survival;
    const g = &st.gear;
    switch (action) {
        .make_spear => {
            if (g.spear == .carried or g.spear == .flying) return error.SpearAlreadyMade;
            const bag = &st.life.pack;
            if (bag.wood < 2) return error.MoreWoodRequired;
            if (bag.fiber < 1) return error.MoreFiberRequired;
            bag.wood -= 2;
            bag.fiber -= 1;
            g.collect();
        },
        .chamber => |dart| {
            if (s.scenario.darts() == 0) return error.NoDarts;
            if (dart == g.dart_mode) return;
            @import("control_time.zig").stop(s);
            g.dart_mode = dart;
            if (g.reload == 0) {
                st.controls.weapon = 0;
                g.dart_cycle = if (dart) dart_cycle_ticks else 0;
                g.cycle = if (dart) 0 else cycle_ticks;
            }
        },
        .reload => {
            try g.startReload();
            st.controls.weapon = 0;
        },
        .steady => |pressed| g.steady = pressed,
        .fire => |aimed| try fire(s, &s.owner, aimed, e),
        .dart => |aimed| try sendDart(s, aimed, e),
        .thrust, .throw_spear => {
            if (g.spear != .carried) return error.NeedSpear;
            if (g.jab != 0 or g.axe != 0) return error.GearBusy;
            if (action == .throw_spear) {
                g.spear = .flying;
                g.shaft = wild.Flight.start(wild.Line.from(&s.owner, 0, 0));
            } else {
                g.jab = swing_ticks;
                st.controls.blade = 0;
                st.controls.swing = .{ .id = e.id, .mark = null };
            }
        },
        else => unreachable,
    }
}

pub fn advance(s: *Sim) void {
    const g = &s.survival.gear;
    if (s.scenario.id == .stray) advanceDarts(s);
    for (&g.air, 0..) |*flight, n| {
        if (flight.*) |*shot| if (shot.step(s, n == 1)) {
            flight.* = null;
        };
    }
    s.survival.volleys.step(s);
    const timing = @import("control_time.zig");
    if (!s.survival.live_controls) timing.weapon(s, timing.tick);
    if (g.spear == .flying) {
        var e: Event = .{ .kind = .survival_action, .tick = s.time.tick, .detail = "spear_down" };
        if (g.shaft.step(s, dt, &e)) {
            g.spear = .down;
            s.events.emit(e);
        }
    }
}

pub fn holding(g: *const State) bool {
    return g.steady and g.gasp == 0 and g.lungs > 0;
}

/// The boom can collapse against a wall, or move to the eye before
/// the sights finish rising. Carry the actual view with the trigger.
pub const Aim = enum(u16) {
    // Named positions keep the existing command vocabulary. Intermediate
    // trigger positions travel through JSON as ten-thousandths of a lift.
    eye = 0,
    sights = 10_000,
    chase = 10_001,
    _,

    pub fn lift(raised: f32) Aim {
        std.debug.assert(raised >= 0 and raised <= 1);
        if (raised > 0.85) return .sights;
        return @fromBackingInt(@intCast(@as(u16, @intFromFloat(@round(raised * 10_000)))));
    }

    pub fn amount(aim: Aim) f64 {
        if (aim == .chase) return 0;
        return @as(f64, @floatFromInt(@backingInt(aim))) / 10_000;
    }

    pub fn spread(aim: Aim, p: *const Owner) f64 {
        const loose = spreadAngle(p, false);
        const tight = spreadAngle(p, true);
        return loose + (tight - loose) * aim.amount();
    }
};

pub const Offset = struct { yaw: f64 = 0, pitch: f64 = 0 };

// This offset is shared by the camera and game hit test. Keep the look
// input unmodified so the view cannot drift when the button is released.
pub fn sway(s: *const Sim) Offset {
    const g = &s.survival.gear;
    const p = &s.owner;
    const t = if (s.survival.sight_phase) |phase|
        @as(f64, @floatFromInt(phase)) / @as(f64, @import("control_time.zig").tick) * dt
    else
        @as(f64, @floatFromInt(s.time.tick)) * dt;
    var amp: f64 = switch (p.stance) {
        .stand => 0.0035,
        .crouch => 0.002,
        .prone => 0.0007,
    };
    if (p.speed > 0.1) amp *= 3;
    if (holding(g)) amp *= 0.12 else if (g.gasp > 0) amp *= 2.5;
    return .{
        .yaw = (@sin(t * 0.9) * 0.6 + @sin(t * 2.3) * 0.25) * amp,
        .pitch = (@sin(t * 1.3 + 0.7) * 0.8 + @sin(t * 3.1) * 0.2) * amp,
    };
}

pub fn spreadAngle(p: *const Owner, aimed: bool) f64 {
    return @as(f64, if (aimed) 0.0012 else 0.05) * @as(f64, if (p.speed > 0.1) 2.5 else 1);
}

fn pitchAt(p: *const Owner, distance: f64) f64 {
    const pitch = p.chasePitch();
    return std.math.atan2(distance * @sin(pitch) - p.chaseDrop(), distance * @cos(pitch));
}

/// In third person the centre of the view runs through the shoulder,
/// below the eye. Trace it beyond the owner, then fire from the eye
/// toward the visible ground. The camera cannot shoot around cover.
fn hipPitch(p: *const Owner) f64 {
    if (p.first) return p.pitch;
    var focus = wild.Line.from(p, 0, p.chasePitch() - p.pitch);
    focus.origin[1] -= p.chaseDrop();
    return pitchAt(p, focus.surface(400, 0.25, 0.25));
}

fn sight(s: *Sim, p: *const Owner, aim: Aim) wild.Line {
    const spread = aim.spread(p);
    const life = &s.survival.life;
    const angle = 2 * std.math.pi * life.random(s.time.tick);
    const offset = spread * @sqrt(life.random(s.time.tick));
    var motion: Offset = .{};
    if (aim == .chase) {
        motion.pitch = hipPitch(p) - p.pitch;
    } else if (aim != .eye) {
        const drift = sway(s);
        motion = .{ .yaw = drift.yaw * aim.amount(), .pitch = drift.pitch * aim.amount() };
    }
    return wild.Line.from(p, motion.yaw + @cos(angle) * offset, motion.pitch + @sin(angle) * offset);
}

fn fire(s: *Sim, p: *const Owner, aim: Aim, e: *Event) !void {
    const g = &s.survival.gear;
    if (g.dart_mode or g.cycle != 0 or g.reload != 0 or g.jab != 0) return error.GearBusy;
    if (g.loaded == 0) return error.NoSpareRounds;
    const slot = try s.survival.volleys.next(&g.air, false);
    g.loaded -= 1;
    g.cycle = cycle_ticks;
    g.current.shots +|= 1;
    const line = sight(s, p, aim);
    const herd = @import("../dinosaurs/herd.zig");
    herd.gunfire(s, .{ p.x, p.y, p.z }, 98, 140);
    e.detail = "rifle";
    slot.* = projectile.Shot.launch(line, false);
}

/// The Tables Turn gives the crouching owner the same kit, view cone,
/// ammunition and collision test as a human player.
pub fn evade(s: *Sim, p: *const Owner) bool {
    var e: Event = .{ .tick = s.time.tick, .kind = .survival_action };
    // The runner already faces the animal. He has no chase camera.
    fire(s, p, .eye, &e) catch return false;
    s.events.emit(e);
    return true;
}

fn sendDart(s: *Sim, aim: Aim, e: *Event) !void {
    const g = &s.survival.gear;
    const st = &s.scenario;
    if (st.id != .stray or st.status != .running or st.attempts == 0) return error.NoDarts;
    if (!g.dart_mode or g.dart_cycle > 0 or g.reload != 0 or g.cycle != 0) return error.GearBusy;
    const slot = try s.survival.volleys.next(&g.air, true);
    st.attempts -= 1;
    g.dart_cycle = dart_cycle_ticks;
    e.value = st.attempts;
    e.detail = "dart";
    g.current.shots +|= 1;
    slot.* = projectile.Shot.launch(sight(s, &s.owner, aim), true);
}

pub fn dartHit(s: *Sim, h: Handle, from: [3]f64, e: *Event) void {
    const st = &s.scenario;
    e.subject = h;
    e.detail = "darted";
    if (@import("../wildlife/wild_impact.zig").dart(s, h, from, 240)) {
        if (h.eql(st.subject.?) and st.phase == .find) {
            st.phase = .waiting;
            st.remaining = st.rules().pickup * @import("../../integration/clock.zig").HZ;
        }
        return;
    }
    const dose = 1000 / @max(1, @import("../dinosaurs/dino_damage.zig").bodyMass(&s.population.?.herd, h.index));
    // Only the same target receives accumulated doses. A miss or a
    // dart into another animal still uses a charge.
    const slot = doseFor(s, h) orelse return;
    slot.target = h;
    slot.dose = @min(1, slot.dose + dose);
    if (slot.wait != 0 or slot.dose < 1) return;
    if (h.eql(st.subject.?)) {
        if (st.phase == .find) {
            st.phase = .settling;
            st.remaining = 6 * @import("../../integration/clock.zig").HZ;
        }
        slot.* = .{};
    } else slot.wait = 6 * @import("../../integration/clock.zig").HZ;
}

fn checkDoses(rows: []const Dart, available: bool) !void {
    for (rows) |dart| {
        if (dart.target) |h| {
            if (!available or h.kind != .dinosaur or dart.wait > 90 or dart.dose <= 0 or dart.dose > 1) return error.InvalidDart;
        } else if (dart.wait != 0 or dart.dose != 0) return error.InvalidDart;
    }
}

fn doseFor(s: *Sim, h: Handle) ?*Dart {
    var empty: ?*Dart = null;
    const st = &s.scenario;
    for ([_][]Dart{ &s.survival.gear.darts, if (st.more_doses) |*v| v else &.{} }) |rows| {
        for (rows) |*v| {
            if (v.target) |target| {
                if (target.eql(h)) return v;
            } else if (empty == null) empty = v;
        }
    }
    if (empty != null or st.darts() <= 4 or st.more_doses != null) return empty;
    st.more_doses = @splat(.{});
    return &st.more_doses.?[0];
}

fn advanceDarts(s: *Sim) void {
    const g = &s.survival.gear;
    advanceDoses(s, &g.darts);
    if (s.scenario.more_doses) |*v| advanceDoses(s, v);
}

fn advanceDoses(s: *Sim, rows: []Dart) void {
    for (rows) |*v| {
        if (v.wait == 0) continue;
        v.wait -= 1;
        if (v.wait != 0) continue;
        const h = v.target.?;
        _ = wildlife.sedateFor(s, h, 240);
        v.* = .{};
    }
}

test "hip shot leaves the eye toward the chase reticle at the first ground hit" {
    var p = Owner{ .pitch = -0.03 };
    for ([_]f64{ 2, 6.5, 45, 400 }) |distance| {
        const ground = p.eye() - p.chaseDrop() + distance * @sin(p.chasePitch());
        const reach = distance * @cos(p.chasePitch());
        try std.testing.expectApproxEqAbs(ground, p.eye() + reach * @tan(pitchAt(&p, distance)), 1e-7);
    }
    p.first = true;
    try std.testing.expectEqual(p.pitch, hipPitch(&p));
    try std.testing.expectEqual(0.05, spreadAngle(&p, false));
    p.speed = 2;
    try std.testing.expectEqual(0.125, spreadAngle(&p, false));
}
