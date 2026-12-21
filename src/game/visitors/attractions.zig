//! The balloon belongs to a field, with one shared flight and boarding
//! deadline. Its route is frozen at boarding so a save needn't store samples.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Entry = @import("../buildings/building_records.zig").Entry;
const HZ = @import("../../integration/clock.zig").HZ;
const Vec = @Vector(2, f64);
const cruise: f64 = 4.5;
const circle: f64 = 16.0;
const radius: f64 = 16.0;
const climb: f64 = 2.2;
const sink: f64 = 1.6;
const wait = 8 * HZ;

pub const Flight = struct {
    start: u64,
    end: u64,
    target: [2]f64, // displacement from pad in world metres

    pub fn validate(f: Flight, now: u64, altitude: f64) !void {
        if (f.start > now + wait or f.end <= now or f.start >= f.end or
            !std.math.isFinite(f.target[0]) or !std.math.isFinite(f.target[1]) or
            norm(f.target) > 140.001 or f.end - f.start != airTime(f.target, altitude))
            return error.InvalidFlight;
    }
};

fn norm(v: Vec) f64 {
    return @sqrt(@reduce(.Add, v * v));
}

fn scale(v: Vec, k: f64) Vec {
    return v * @as(Vec, @splat(k));
}

fn orbit(t: f64) Vec {
    const angle = t * cruise / radius;
    return scale(.{ @cos(angle), @sin(angle) }, radius * @min(1, t / 4));
}

// Integrate the shipping descent rate, slowing smoothly below six metres.
// Time-to-pad also gives the inverse for a sample late in a flight.
fn descent(y: f64) f64 {
    if (y <= 2.1) return y / (sink * 0.35);
    return 6 / sink * (1 + @log(@min(y, 6) / 2.1)) + @max(0, y - 6) / sink;
}

fn altitudeLeft(t: f64) f64 {
    if (t <= 6 / sink) return t * sink * 0.35;
    if (t >= descent(6)) return 6 + (t - descent(6)) * sink;
    return 2.1 * @exp(t * sink / 6 - 1);
}

fn airTime(target: Vec, height: f64) u64 {
    const up = height / climb;
    const travel = @max(0, norm(target) / cruise - up * 0.35);
    return @intFromFloat(@ceil(HZ * (up + travel + circle + norm(target + orbit(circle)) / cruise + descent(height))));
}

fn position(f: Flight, height: f64, now: u64) [3]f64 {
    if (now <= f.start or now >= f.end) return .{ 0, 0, 0 };
    const elapsed = @as(f64, @floatFromInt(now - f.start)) / HZ;
    const dst: Vec = f.target;
    const distance = norm(dst);
    const up = height / climb;
    const out = up + @max(0, distance / cruise - up * 0.35);
    var y = height;
    var v: Vec = undefined;
    if (elapsed < out) {
        y = @min(height, elapsed * climb);
        const d = (0.35 * @min(up, elapsed) + @max(0, elapsed - up)) * cruise;
        v = scale(dst, @min(1, d / @max(0.001, distance)));
    } else if (elapsed < out + circle) {
        v = dst + orbit(elapsed - out);
    } else {
        const back = dst + orbit(circle);
        const remaining = norm(back) - (elapsed - out - circle) * cruise;
        if (remaining > 0) {
            v = scale(back, remaining / @max(0.001, norm(back)));
        } else {
            v = @splat(0);
            y = altitudeLeft(@max(0, descent(height) + remaining / cruise));
        }
    }
    return .{ v[0], y, v[1] };
}

fn pad(s: *const Simulation, e: Entry) [3]f64 {
    const center = @import("../buildings/decks.zig").Frame.init(s, e).origin;
    return .{ center[0], center[1] + 0.2, center[2] - 0.3 };
}

fn pick(s: *const Simulation, base: Vec) Vec {
    const k = s.population.?.herd.kernel;
    const sp = park.spatial;
    var nearest: f64 = 110;
    var anchor: Vec = undefined;
    for (k.d_live, 0..) |alive, i| {
        if (alive == 0) continue;
        const d = k.dinoRow(i);
        if (d.has(sp.DEAD | sp.CARRIED | sp.GONE)) continue;
        const p = Vec{ d.x, d.z };
        const delta = norm(p - base);
        if (delta < nearest) {
            nearest = delta;
            anchor = p;
        }
    }
    if (nearest >= 110) {
        const m = &park.world.get().map;
        const center: Vec = @splat(@as(f64, @floatFromInt(m.n)) * m.cellSize() * 0.5);
        const delta = center - base;
        return scale(delta, 60 / @max(60, norm(delta)));
    }
    var count: f64 = 0;
    var sum: Vec = @splat(0);
    for (k.d_live, 0..) |alive, i| {
        if (alive == 0) continue;
        const d = k.dinoRow(i);
        if (d.has(sp.DEAD | sp.CARRIED | sp.GONE)) continue;
        const p = Vec{ d.x, d.z };
        if (norm(p - anchor) < 30) {
            count += 1;
            sum += p;
        }
    }
    return scale(sum, 1 / count) - base;
}

fn balloonAt(s: *const Simulation, lot: u32, now: u64) ?[3]f64 {
    const e = s.buildings.get(lot) orelse return null;
    const config = e.definition(s.catalog.?.data()).balloon orelse return null;
    if (e.ready > now) return null;
    const at = pad(s, e);
    const f = e.flight orelse return at;
    const offset = position(f, config.altitude, now);
    return .{ at[0] + offset[0], at[1] + offset[1], at[2] + offset[2] };
}

pub fn balloonPosition(s: *const Simulation, lot: u32) ?[3]f64 {
    return balloonAt(s, lot, s.time.tick);
}

/// Drawing sits between the last two ticks, matching the owner camera.
pub fn balloonShown(s: *const Simulation, lot: u32, alpha: f64) ?[3]f64 {
    const now = balloonAt(s, lot, s.time.tick) orelse return null;
    if (s.time.tick == 0 or alpha <= 0) return now;
    const prev = balloonAt(s, lot, s.time.tick - 1) orelse return now;
    const t = std.math.clamp(alpha, 0, 1);
    return .{
        prev[0] + (now[0] - prev[0]) * t,
        prev[1] + (now[1] - prev[1]) * t,
        prev[2] + (now[2] - prev[2]) * t,
    };
}

pub fn canBoard(s: *const Simulation, lot: u32) bool {
    const e = s.buildings.get(lot) orelse return false;
    if (e.broken or e.ready > s.time.tick or e.definition(s.catalog.?.data()).balloon == null) return false;
    return if (e.flight) |f| s.time.tick < f.start else true;
}

/// Keep everyone on the shared itinerary when a full basket or the owner
/// brings takeoff forward. Never send the last passengers back to a new wait.
fn shorten(s: *Simulation, e: *Entry, ticks: u64) void {
    const f = &e.flight.?;
    const start = s.time.tick + ticks;
    if (start >= f.start) return;
    f.end -= f.start - start;
    f.start = start;
    s.buildings.next_due = @min(s.buildings.next_due, start);
    const seconds = @as(f64, @floatFromInt(f.end - s.time.tick)) / HZ;
    for (s.visits.parties.items) |*p| {
        if (p.phase != .riding or p.goal.service != .view or p.goal.lot != e.id) continue;
        p.due = f.end;
        for (p.people()) |person| person.row(&s.visitors)[park.guests.WAIT] = seconds;
    }
}

pub fn boardOwner(s: *Simulation, lot: u32) void {
    const e = &s.buildings.rows.items[s.buildings.index(lot).?];
    // The passenger seat is reserved, separate from paying parties.
    if (e.flight == null) _ = board(s, lot);
    shorten(s, e, 3 * HZ);
}

/// Called after ticket, capacity and canBoard checks. A second party inherits
/// the first party's itinerary, including the exact same disembarkation tick.
pub fn board(s: *Simulation, lot: u32) u64 {
    const i = s.buildings.index(lot).?;
    const e = &s.buildings.rows.items[i];
    if (e.flight != null) {
        // The load was counted before this party boarded. Start next tick
        // so the building can emit takeoff even after today's update.
        if (i < s.visits.loads.items.len and s.visits.loads.items[i].parties + 1 >= e.definition(s.catalog.?.data()).balloon.?.parties)
            shorten(s, e, 1);
        return e.flight.?.end;
    }
    const at = pad(s, e.*);
    const target = pick(s, .{ at[0], at[2] });
    const height = e.definition(s.catalog.?.data()).balloon.?.altitude;
    const start = s.time.tick + wait;
    const end = start + airTime(target, height);
    e.flight = .{ .start = start, .end = end, .target = target };
    s.buildings.next_due = @min(s.buildings.next_due, start);
    return end;
}

pub fn tick(s: *Simulation, e: *Entry) void {
    const f = e.flight orelse return;
    if (s.time.tick == f.start) s.events.emit(.{ .kind = .takeoff, .tick = f.start, .value = e.id, .detail = "balloon" });
    if (s.time.tick >= f.end) {
        s.events.emit(.{ .kind = .landed, .tick = f.end, .value = e.id, .detail = "balloon" });
        e.flight = null;
    }
}

test "balloon boards once, crests over a herd and touches down on the pad" {
    const t = std.testing;
    for ([_]Vec{ .{ 0, 0 }, .{ 65, -15 }, .{ -12, 96 } }) |target| {
        const f = Flight{ .start = wait, .end = wait + airTime(target, 28), .target = target };
        try f.validate(0, 28);
        try t.expectError(error.InvalidFlight, f.validate(f.end, 28));
        var prev = position(f, 28, 0);
        var high: f64 = 0;
        for (0..f.end + 1) |i| {
            const p = position(f, 28, i);
            high = @max(high, p[1]);
            try t.expect(norm(.{ p[0] - prev[0], p[2] - prev[2] }) < 0.45);
            try t.expect(@abs(p[1] - prev[1]) < 0.16);
            prev = p;
        }
        try t.expectEqual(@as(f64, 28), high);
        try t.expectEqual([3]f64{ 0, 0, 0 }, prev);
    }
}
