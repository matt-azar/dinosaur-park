//! Hands and reading run in real seconds, even when the island is paused.
//! A script step supplies one 15 Hz interval. The host splits elapsed time
//! at each world step, so an animal crossing the blade sees the same blow at
//! 30 and 144 FPS. Fractions of the current interval survive a checkpoint.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const Event = @import("../simulation/events.zig").Event;
const camp = @import("camp.zig");
const gear = @import("survival_gear.zig");
const Work = @import("camp_supplies.zig").Work;
const target = @import("../wildlife/wild_target.zig");
const HZ = @import("../../integration/clock.zig").HZ;

// The host clock counts billionths of a tick. Four units per billionth
// represent all speed changes exactly, even halfway through a 4x tick.
pub const scale = 4;
pub const tick: u64 = scale * std.time.ns_per_s;
pub const per_ns = scale * HZ;
const ms = per_ns * std.time.ns_per_ms;
const bolt = 1150 * ms;
const dart = 2500 * ms;
const reload = 3000 * ms;
const thrust = 280 * ms;
const contact = 420 * ms;
const recover = 720 * ms;
const note = 40 * HZ * tick;

const Swing = struct { id: u64, mark: ?Work };
pub const State = struct {
    weapon: u32 = 0,
    blade: u32 = 0,
    breath: u32 = 0,
    reading: u32 = 0,
    swing: ?Swing = null,

    pub fn validate(c: *const State, s: *const Sim) !void {
        const st = &s.survival;
        const g = &st.gear;
        if (c.weapon >= tick or c.blade >= tick or c.breath >= tick or c.reading >= tick) return error.InvalidControlClock;
        if (g.cycle == 0 and g.dart_cycle == 0 and g.reload == 0 and c.weapon != 0) return error.InvalidControlClock;
        if (g.axe == 0 and g.jab == 0 and c.blade != 0) return error.InvalidControlClock;
        if (st.outpost.card == null and c.reading != 0) return error.InvalidControlClock;
        if (g.cycle > 0 and elapsed(g.cycle, gear.cycle_ticks, c.weapon) >= bolt) return error.InvalidControlClock;
        if (g.dart_cycle > 0 and elapsed(g.dart_cycle, gear.dart_cycle_ticks, c.weapon) >= dart) return error.InvalidControlClock;
        if (g.axe > 0 and elapsed(g.axe, gear.axe_ticks, c.blade) >= recover) return error.InvalidControlClock;
        if (g.axe == 0 and g.jab > 0 and elapsed(g.jab, gear.swing_ticks, c.blade) >= thrust) return error.InvalidControlClock;
        if (c.swing) |swing| {
            if (g.axe == 0) {
                if (g.jab == 0 or g.spear != .carried or swing.mark != null or elapsed(g.jab, gear.swing_ticks, c.blade) >= thrust / 2) return error.InvalidControlClock;
            } else if (elapsed(g.axe, gear.axe_ticks, c.blade) >= contact) return error.InvalidControlClock;
            if (swing.mark) |mark| {
                const n = park.world.get().map.n;
                if (mark.steps != 0 or mark.cell < 0 or mark.cell >= n * n) return error.InvalidCampWork;
            }
        }
    }

    pub fn weaponAlpha(c: *const State) f64 {
        return @as(f64, @floatFromInt(c.weapon)) / @as(f64, tick);
    }

    pub fn jab(c: *const State, left: u8) f32 {
        if (left == 0) return 0;
        const t: f32 = @floatFromInt(elapsed(left, gear.swing_ticks, c.blade));
        return @sin(std.math.pi * @min(1, t / @as(f32, thrust)));
    }

    pub fn chop(c: *const State, left: u8) ?f64 {
        if (left == 0) return null;
        const t: f64 = @floatFromInt(elapsed(left, gear.axe_ticks, c.blade));
        return t / @as(f64, tick * HZ);
    }
};

fn elapsed(left: u16, total: u16, part: u32) u64 {
    return @as(u64, total - left) * tick + part;
}

// Return the unused time, e.g. when an empty bolt feeds into a reload.
fn consume(left: anytype, phase: *u32, total: u16, duration: u64, units: u64) u64 {
    const now = elapsed(left.*, total, phase.*) + units;
    if (now >= duration) {
        left.* = 0;
        phase.* = 0;
        return now - duration;
    }
    left.* = @intCast(total - now / tick);
    phase.* = @intCast(now % tick);
    return 0;
}

// The four sine waves driving sight drift repeat together every 20 pi
// seconds. Integer phase keeps both save bytes and aim independent of FPS.
pub const sight_period: u64 = @intFromFloat(@round(20 * std.math.pi * @as(comptime_float, HZ * tick)));

pub fn weapon(s: *Sim, units: u64) void {
    const st = &s.survival;
    if (units != 0 and (st.live_controls or st.sight_phase != null)) {
        const phase = st.sight_phase orelse @as(u64, @intCast((@as(u128, s.time.tick) * tick) % sight_period));
        st.sight_phase = (phase + units) % sight_period;
    }
    const c = &s.survival.controls;
    const g = &s.survival.gear;
    if ((s.owner.mode != .foot and !gear.lookout(s)) or s.owner.dead or s.owner.swimming or s.survival.life.asleep) g.steady = false;
    if (g.steady or g.gasp != 0 or g.lungs < 225) {
        const breath = units + c.breath;
        c.breath = @intCast(breath % tick);
        for (0..@min(breath / tick, 60 * HZ)) |_| {
            g.gasp -|= 1;
            if (gear.holding(g)) {
                g.lungs -|= 3;
                if (g.lungs == 0) g.gasp = 23;
            } else g.lungs = @min(225, g.lungs + 5);
        }
        // 1.5 seconds is 22.5 simulation ticks.
        if (g.gasp == 1 and c.breath >= tick / 2) g.gasp = 0;
        if (!g.steady and g.gasp == 0 and g.lungs == 225) c.breath = 0;
    }
    var left = units;
    if (g.dart_cycle > 0) left = consume(&g.dart_cycle, &c.weapon, gear.dart_cycle_ticks, dart, left);
    if (g.cycle > 0) left = consume(&g.cycle, &c.weapon, gear.cycle_ticks, bolt, left);
    if (!g.dart_mode and g.reload == 0 and g.loaded == 0 and g.cycle == 0 and g.spare > 0) g.reload = gear.refill_ticks;
    if (g.reload == 0) return;
    _ = consume(&g.reload, &c.weapon, gear.refill_ticks, reload, left);
    if (g.reload != 0) return;
    const n = @min(gear.full - g.loaded, g.spare);
    g.spare -= n;
    g.loaded += n;
}

pub fn start(s: *Sim, id: u64) !void {
    if (s.owner.mode != .foot or s.owner.swimming) return error.FindDryGround;
    const st = &s.survival;
    if (st.gear.axe != 0 or st.gear.jab != 0) return error.GearBusy;
    st.controls.swing = .{ .id = id, .mark = try camp.chopTarget(s) };
    st.controls.blade = 0;
    st.gear.axe = gear.axe_ticks;
}

pub fn stop(s: *Sim) void {
    s.survival.gear.axe = 0;
    s.survival.gear.jab = 0;
    s.survival.controls.blade = 0;
    s.survival.controls.swing = null;
}

pub fn blade(s: *Sim, units: u64) !void {
    const st = &s.survival;
    const c = &st.controls;
    const spear = st.gear.axe == 0;
    if (spear and st.gear.jab == 0) return;
    if (s.owner.mode != .foot or s.owner.dead or s.owner.swimming or st.life.asleep) {
        return stop(s);
    }
    const left = if (spear) &st.gear.jab else &st.gear.axe;
    const ticks: u16 = if (spear) gear.swing_ticks else gear.axe_ticks;
    const at: u64 = if (spear) thrust / 2 else contact;
    const struck = elapsed(left.*, ticks, c.blade) + units >= at;
    _ = consume(left, &c.blade, ticks, if (spear) thrust else recover, units);
    const swing = c.swing orelse return;
    if (!struck) return;
    c.swing = null;
    var e = Event{ .kind = .survival_action, .tick = s.time.tick, .id = swing.id, .detail = "axe_miss" };
    // Sample live bodies at contact. A stationary object is selected at
    // the start of the swing and can disappear before the blade lands.
    if (spear) {
        e.detail = "spear_miss";
        _ = target.strike(s, target.Line.from(&s.owner, 0, 0), 2.9, .jab, &e);
    } else if (!try target.swing(s, &e)) {
        if (swing.mark) |mark| try camp.harvest(s, mark, &e);
    }
    s.events.emit(e);
}

pub fn read(s: *Sim, units: u64) void {
    const st = &s.survival.outpost;
    const c = if (st.card) |*card| card else return;
    _ = consume(&c.left, &s.survival.controls.reading, 40 * HZ, note, units);
    if (c.left == 0 or s.owner.dead or !s.owner.active() or std.math.hypot(c.x - s.owner.x, c.z - s.owner.z) > 4) {
        st.card = null;
        s.survival.controls.reading = 0;
    }
}

pub fn advance(s: *Sim, units: u64) !void {
    weapon(s, units);
    try blade(s, units);
    read(s, units);
}

test "the drawn axe reaches contact at the same elapsed time as the strike" {
    const controls = State{ .blade = contact % tick };
    const seconds: ?f64 = controls.chop(gear.axe_ticks - contact / tick);
    try std.testing.expectApproxEqAbs(0.420, seconds.?, 0.000001);
    try std.testing.expectEqual(null, controls.chop(0));
}
