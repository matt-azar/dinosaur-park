//! Equipment and life records on the reserve. Only successful actions change
//! supplies. The camera can be put away while a reload or throw is in flight.
const std = @import("std");
const park = @import("park");
const Sim = @import("simulation.zig").Simulation;
const Event = @import("events.zig").Event;
const wild = @import("wild_target.zig");
const wildlife = @import("wildlife.zig");
const Handle = @import("entities.zig").Handle;
const Owner = @import("owner.zig").State;
const dt = @import("clock.zig").TICK;

pub const capacity = 40;
pub const full = 5;
pub const cycle_ticks = 18;
pub const refill_ticks = 45;
pub const swing_ticks = 5;
pub const axe_ticks = 11;
const limit = @import("survival_outpost.zig").limit;

pub const Count = struct {
    quarry: u32 = 0,
    stock: u32 = 0,
    shots: u32 = 0,
    hits: u32 = 0,

    pub fn total(c: Count) u32 {
        return c.quarry +| c.stock;
    }
};

const Dart = struct {
    target: ?Handle = null,
    dose: f64 = 0,
    wait: u8 = 0,
};
pub const State = struct {
    steady: bool = false,
    lungs: u8 = 225,
    gasp: u8 = 0,
    dart_cycle: u8 = 0,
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
        if (g.dart_cycle > 38 or (g.dart_cycle != 0 and s.scenario.id != .stray)) return error.InvalidGear;
        for (g.darts) |dart| {
            if (dart.target) |h| {
                if (s.scenario.id != .stray or h.kind != .dinosaur or dart.wait > 90 or dart.dose <= 0 or dart.dose > 1) return error.InvalidDart;
            } else if (dart.wait != 0 or dart.dose != 0) return error.InvalidDart;
        }
        const max_spare: u8 = if (s.scenario.id == .cull) 55 else capacity;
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
        if (g.cycle != 0 or g.reload != 0) return error.GearBusy;
        if (g.loaded == full) return error.AlreadyLoaded;
        if (g.spare == 0) return error.NoSpareRounds;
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

pub fn use(s: *Sim, action: @import("survival.zig").Action, e: *Event) !void {
    if (s.scenario.playingAnimal() or s.owner.mode != .foot or s.owner.swimming) return error.FindDryGround;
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
        .reload => try g.startReload(),
        .steady => |pressed| g.steady = pressed,
        .fire => |aimed| try fire(s, &s.owner, aimed, e),
        .dart => |aimed| try sendDart(s, aimed, e),
        .thrust, .throw_spear => {
            if (g.spear != .carried) return error.NeedSpear;
            if (g.jab != 0) return error.GearBusy;
            g.jab = swing_ticks;
            const line = wild.Line.from(&s.owner, 0, 0);
            if (action == .throw_spear) {
                g.spear = .flying;
                g.shaft = wild.Flight.start(line);
            } else _ = wild.strike(s, line, 2.9, .jab, e);
        },
        else => unreachable,
    }
}

pub fn advance(s: *Sim) void {
    const g = &s.survival.gear;
    if (s.scenario.id == .stray) advanceDarts(s);
    if (s.owner.mode != .foot or s.owner.dead or s.owner.swimming or s.survival.life.asleep) g.steady = false;
    // At 15 Hz a full hold takes five seconds and recovery takes three.
    g.gasp -|= 1;
    if (holding(g)) {
        g.lungs -|= 3;
        if (g.lungs == 0) g.gasp = 23;
    } else g.lungs = @min(225, g.lungs + 5);
    g.axe -|= 1;
    g.jab -|= 1;
    g.cycle -|= 1;
    if (g.reload > 0) {
        g.reload -= 1;
        if (g.reload == 0) {
            const n = @min(full - g.loaded, g.spare);
            g.spare -= n;
            g.loaded += n;
        }
    } else if (g.loaded == 0 and g.cycle == 0 and g.spare > 0) g.reload = refill_ticks;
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

pub const Offset = struct { yaw: f64 = 0, pitch: f64 = 0 };

// This offset is shared by the camera and game hit test. Keep the look
// input unmodified so the view cannot drift when the button is released.
pub fn sway(s: *const Sim) Offset {
    const g = &s.survival.gear;
    const p = &s.owner;
    const t = @as(f64, @floatFromInt(s.time.tick)) * dt;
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

fn sight(s: *Sim, p: *const Owner, aimed: bool) wild.Line {
    const spread: f64 = if (aimed) 0.0012 else if (p.speed > 0.1) 0.125 else 0.05;
    const life = &s.survival.life;
    const angle = 2 * std.math.pi * life.random(s.time.tick);
    const offset = spread * @sqrt(life.random(s.time.tick));
    const motion = if (aimed) sway(s) else Offset{};
    return wild.Line.from(p, motion.yaw + @cos(angle) * offset, motion.pitch + @sin(angle) * offset);
}

fn fire(s: *Sim, p: *const Owner, aimed: bool, e: *Event) !void {
    const g = &s.survival.gear;
    if (g.cycle != 0 or g.reload != 0 or g.jab != 0) return error.GearBusy;
    if (g.loaded == 0) return error.NoSpareRounds;
    g.loaded -= 1;
    g.cycle = cycle_ticks;
    g.current.shots +|= 1;
    const line = sight(s, p, aimed);
    const herd = @import("herd.zig");
    herd.gunfire(s, .{ p.x, p.y, p.z }, 98, 140);
    e.detail = "miss";
    if (wild.strike(s, line, 700, .rifle, e)) |distance| {
        g.current.hits +|= 1;
        herd.gunfire(s, line.at(distance), 25, 25);
    }
}

/// The Tables Turn gives the crouching owner the same kit, view cone,
/// ammunition and collision test as a human player.
pub fn evade(s: *Sim, p: *const Owner) bool {
    var e: Event = .{ .tick = s.time.tick, .kind = .survival_action };
    fire(s, p, false, &e) catch return false;
    s.events.emit(e);
    return true;
}

fn sendDart(s: *Sim, aimed: bool, e: *Event) !void {
    const g = &s.survival.gear;
    const st = &s.scenario;
    if (st.id != .stray or st.status != .running or st.attempts == 0) return error.NoDarts;
    if (g.dart_cycle > 0 or g.reload != 0 or g.cycle != 0) return error.GearBusy;
    st.attempts -= 1;
    g.dart_cycle = 38;
    e.value = st.attempts;
    e.detail = "dart";
    const h = wild.dartTarget(s, sight(s, &s.owner, aimed)) orelse return;
    e.subject = h;
    e.detail = "darted";
    const dose = 1000 / @max(1, @import("dino_damage.zig").bodyMass(&s.population.?.herd, h.index));
    // The four available darts can affect at most four different animals.
    // A miss or a dart into another animal still uses a charge.
    const slot = for (&g.darts) |*v| {
        if (v.target != null and v.target.?.eql(h)) break v;
    } else &g.darts[st.attempts];
    slot.target = h;
    slot.dose = @min(1, slot.dose + dose);
    if (slot.wait != 0 or slot.dose < 1) return;
    if (h.eql(st.subject.?)) {
        if (st.phase == .find) {
            st.phase = .settling;
            st.remaining = 6 * @import("clock.zig").HZ;
        }
        slot.* = .{};
    } else slot.wait = 6 * @import("clock.zig").HZ;
}

fn advanceDarts(s: *Sim) void {
    const g = &s.survival.gear;
    g.dart_cycle -|= 1;
    for (&g.darts) |*v| {
        if (v.wait == 0) continue;
        v.wait -= 1;
        if (v.wait != 0) continue;
        const h = v.target.?;
        if (wildlife.ground(s, h) and wildlife.sedate(s, h)) s.population.?.herd.plans[h.index].timer = 240;
        v.* = .{};
    }
}
