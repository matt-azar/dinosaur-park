//! Mission objectives run once per fixed step. Owner movement and needs
//! remain with the owner. The two animal roles steer actual living rows.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Handle = @import("../simulation/entities.zig").Handle;
const wildlife = @import("../wildlife/wildlife.zig");
const played = @import("../player/played_animal.zig");
const scenario = @import("scenario.zig");
const HZ = @import("../../integration/clock.zig").HZ;
const terrain = @import("../player/owner_terrain.zig");
const sp = park.spatial;
const DS = park.animals.DS;
const finish = scenario.finish;

fn center(cell: i32) park.map.Point {
    const m = &park.world.get().map;
    return m.cellCenter(@rem(cell, m.n), @divTrunc(cell, m.n));
}
fn distance(a: anytype, b: anytype) f64 {
    return std.math.hypot(a.x - b.x, a.z - b.z);
}
fn subject(s: *const Simulation, h: Handle) ?*park.animals.Dino {
    const p = &s.population.?;
    if (!p.registry.contains(h)) return null;
    const d = p.herd.kernel.dinoRow(h.index);
    return if (d.has(sp.DEAD | sp.GONE)) null else d;
}

pub const Census = struct {
    count: u32 = 0,
    nearest: ?Handle = null,
    meters: f64 = std.math.inf(f64),
};
pub fn hunters(s: *const Simulation) Census {
    const p = &s.population.?;
    var result = Census{};
    for (p.herd.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = p.herd.kernel.dinoRow(i);
        if (!d.has(sp.CARNIVORE) or d.has(sp.DEAD | sp.GONE | sp.CARRIED)) continue;
        if (s.scenario.id == .stray and i == s.scenario.subject.?.index) continue;
        result.count += 1;
        const meters = std.math.hypot(distance(d, &s.owner), d.y - s.owner.y);
        if (meters >= result.meters) continue;
        result.nearest = p.registry.handle(.dinosaur, i);
        result.meters = meters;
    }
    return result;
}

pub fn setup(s: *Simulation) !void {
    wildlife.prepare(s);
    try @import("mission_layout.zig").install(s);
    if (s.scenario.id == .cull and s.scenario.status == .editing) return;
    try prepare(s);
}

pub fn prepare(s: *Simulation) !void {
    const st = &s.scenario;
    if (st.id == .stray or st.id == .rex or st.id == .ridge) {
        const h = st.subject orelse return error.MissingMissionAnimal;
        if (subject(s, h) == null) return error.MissingMissionAnimal;
    }
    if (st.id == .pig and !wildlife.stockControllable(s, st.stock)) return error.MissingMissionAnimal;
    if (st.id == .cull and hunters(s).count == 0) return error.NoCarnivores;
    s.owner = .{};
    st.input = .{ .ticks = 0 };
    st.elapsed = 0;
    st.remaining = 0;
    st.phase = .find;
    st.next = 0;
    st.attempts = if (st.id == .stray) st.darts() else 4;
    st.more_doses = null;
    st.gate = 0;
    st.flap = if (st.id == .ridge) @as(u32, st.definition().flaps) * HZ else 0;
    if (st.id == .ridge) st.goal = try @import("mission_layout.zig").marker(st.definition().course, 0);
}

pub fn enter(s: *Simulation) !void {
    const st = &s.scenario;
    if (st.playingAnimal()) {
        const animal = body(s) orelse return error.MissingMissionAnimal;
        const toward: ?park.map.Point = if (st.id == .rex) .{ .x = st.runner.x, .y = 0, .z = st.runner.z } else if (st.id == .ridge) center(st.goal) else null;
        const yaw = if (toward) |p| std.math.atan2(p.x - animal.x, p.z - animal.z) else animal.heading;
        // The flyer faces the first marker, as the rex faces its quarry.
        if (st.id == .ridge) if (subject(s, st.subject.?)) |d| {
            d.heading = yaw;
        };
        return move(s, .{ .ticks = 0, .yaw = yaw });
    }
    if (st.id == .cull) s.survival.gear.spare = st.options().spare_rounds;
    const start = center(st.spawn);
    const map = &park.world.get().map;
    const mid = @divTrunc(map.n, 2);
    const aim = if (st.goal >= 0) center(st.goal) else map.cellCenter(mid, mid);
    const collar = if (st.id == .stray) subject(s, st.subject.?) orelse return error.MissingMissionAnimal else null;
    const yaw = if (collar) |d| std.math.atan2(d.x - start.x, d.z - start.z) else std.math.atan2(aim.x - start.x, aim.z - start.z);
    try @import("../player/owner.zig").place(s, start.x, start.z, yaw);
    s.owner.first = true;
    if (collar) |d| fix(s, d);
}

fn move(s: *Simulation, i: scenario.Input) !void {
    if (!s.scenario.playingAnimal()) return @import("../player/owner.zig").steer(s, i);
    try played.steer(s, i);
}

// Keep primary-click actions tied to the player's view. The compass leads
// to a goal even when it is on the opposite side of the island.
pub fn facing(s: *const Simulation, x: f64, z: f64) bool {
    const actor = body(s) orelse return false;
    const yaw = if (s.scenario.playingAnimal()) s.scenario.input.yaw else actor.heading;
    const dx = x - actor.x;
    const dz = z - actor.z;
    const r = std.math.hypot(dx, dz);
    return r < 1.5 or dx * @sin(yaw) + dz * @cos(yaw) >= r * 0.75;
}
pub fn control(s: *Simulation, action: scenario.Action) !void {
    const st = &s.scenario;
    switch (action) {
        .input => |i| try move(s, i),
        .view, .feed, .drink, .interact, .call, .catch_owner => {
            if (action == .catch_owner and st.id != .rex) return error.PlayableAnimalRequired;
            if (!st.playingAnimal()) return error.PlayableAnimalRequired;
            try played.act(s, switch (action) {
                .view => .view,
                .feed => .feed,
                .drink => .drink,
                .call => .call,
                else => .interact,
            });
        },
        else => return error.InvalidMissionAction,
    }
}

fn fix(s: *Simulation, d: *const park.animals.Dino) void {
    const st = &s.scenario;
    const meters = distance(d, &s.owner);
    st.fix_x = d.x;
    st.fix_z = d.z;
    st.radius = 0;
    if (meters > 60 and st.phase != .waiting) {
        var rng = park.rng.at(s.input.seed, st.elapsed, 0, 0x636f6c6c6172);
        const theta = rng.range(0, std.math.tau);
        st.radius = std.math.clamp(meters * 0.15, 12, 90);
        const drift = st.radius * @sqrt(rng.float()) * 0.8;
        st.fix_x += @sin(theta) * drift;
        st.fix_z += @cos(theta) * drift;
    }
    st.next = st.elapsed + 6 * HZ;
}

fn stray(s: *Simulation) void {
    const st = &s.scenario;
    const h = st.subject.?;
    const d = subject(s, h) orelse return finish(s, .stray_died);
    if (st.elapsed >= st.next) fix(s, d);
    switch (st.phase) {
        .find => {},
        .settling => {
            st.remaining -|= 1;
            if (st.remaining != 0) return;
            if (!wildlife.sedateFor(s, h, 240)) {
                st.phase = .find;
                return;
            }
            st.phase = .waiting;
            st.remaining = st.rules().pickup * HZ;
            fix(s, d);
            s.events.emit(.{ .kind = .survival_action, .tick = s.time.tick, .subject = h, .detail = "stray_asleep" });
        },
        .waiting => {
            if (d.state != DS.DS_SLEEP) {
                st.remaining = 0;
                st.phase = .find;
                s.events.emit(.{ .kind = .survival_action, .tick = s.time.tick, .subject = h, .detail = "stray_awake" });
                return;
            }
            st.remaining -|= 1;
            // Missions._stray_step calls the rangers on sedation. Travel
            // time includes the descent, even in a short custom mission.
            if (st.remaining == 0 and !s.population.?.herd.plans[h.index].wild.airborne) {
                if (!wildlife.load(s, h)) return finish(s, .stray_died);
                finish(s, .none);
            }
        },
    }
}

/// Ridge Lift: fly the played Quetzalcoatlus (`played_flight`) on the
/// mission's flapping budget, pass each marker in the air, then land by
/// the last. Out of strength on the ground or the water, it is over.
fn ridge(s: *Simulation) !void {
    const st = &s.scenario;
    const h = st.subject.?;
    const d = subject(s, h) orelse return finish(s, .animal_died);
    const flight = @import("../player/played_flight.zig");
    const motor = @import("../player/owner_motor.zig");
    try played.hold(s);
    const course = st.definition().course;
    const radius: f64 = @floatFromInt(st.rules().radius);
    // Wing time goes on every beat: Climb in the air or to take off, and
    // the beats that keep it off water or ground it cannot stand on.
    const low = d.y <= motor.floorAt(s, d.x, d.z).y + 0.3 and !motor.floorAt(s, d.x, d.z).landing;
    if (st.input.lift > 0 or (flight.flying(s, h) and low)) st.flap -|= 1;
    st.input.yaw = @mod(st.input.yaw + try flight.stepWith(s, h, st.input, st.flap > 0), std.math.tau);
    const flying = flight.flying(s, h);
    const target = center(st.goal);
    const near = distance(d, target) <= radius;
    if (st.gate + 1 < course.len) {
        if (flying and near) {
            st.gate += 1;
            st.goal = try @import("mission_layout.zig").marker(course, st.gate);
            s.events.emit(.{ .kind = .survival_action, .tick = s.time.tick, .subject = h, .detail = "marker" });
        }
    } else if (!flying and near) return finish(s, .none);
    // Out of wing time it can still glide on, and touch down by the beach.
    if (st.flap != 0 or (near and st.gate + 1 == course.len)) return;
    const floor = motor.floorAt(s, d.x, d.z);
    if (!flying or d.y <= floor.y + 0.3) finish(s, .grounded);
}

pub fn step(s: *Simulation) !void {
    const st = &s.scenario;
    if (!st.playingAnimal() and (s.owner.dead or s.owner.health <= 0)) return finish(s, .owner_died);
    switch (st.id) {
        .summit => if (s.owner.mode == .foot and distance(&s.owner, center(st.goal)) <= @as(f64, @floatFromInt(st.rules().radius))) finish(s, .none),
        .stray => stray(s),
        .ridge => try ridge(s),
        .cull => if (hunters(s).count == 0) finish(s, .none),
        .pig, .rex => {
            if (st.id == .pig) {
                if (!wildlife.stockControllable(s, st.stock)) return finish(s, .animal_died);
                if (st.elapsed >= st.survivalTicks(s)) return finish(s, .none);
            } else {
                const d = subject(s, st.subject.?) orelse return finish(s, .animal_died);
                const traveler = &s.population.?.herd.ecology.traveler;
                st.runner.caught = traveler.caught;
                if (st.runner.caught) return finish(s, .none);
                if (traveler.taken) return finish(s, .runner_taken);
                evade(s, d, threat(s, d));
            }
            try played.hold(s);
        },
        else => unreachable,
    }
}

/// On a stocked island the owner minds whichever carnivore is closest
/// within 40 m, the played rex or another (Matt, 2026-12-20: "so that the
/// owner can't just focus on you"). Those in the air are left alone.
fn threat(s: *const Simulation, rex: *const park.animals.Dino) *const park.animals.Dino {
    const r = &s.scenario.runner;
    const k = s.population.?.herd.kernel;
    var best = rex;
    var closest = distance(r, rex);
    var near = k.index.near(r.x, r.z, 40);
    while (near.next()) |e| {
        if (e.kind() != sp.DINO or e.flags & (sp.DEAD | sp.CARRIED | sp.GONE) != 0 or e.flags & sp.CARNIVORE == 0) continue;
        const d = k.dinoRow(e.row());
        // Asleep it is no danger and not worth a round.
        if (d == rex or d.growth < 0.4 or d.state == DS.DS_SLEEP or s.population.?.herd.plans[e.row()].wild.airborne) continue;
        const gap = distance(r, d);
        if (gap >= closest) continue;
        best = d;
        closest = gap;
    }
    return best;
}

// MissionOwner alternates between watching from cover and running.
// A miss or an intervening animal now counts against the owner's ammunition.
// He watches, shoots at and runs from the nearest threat (`threat`).
fn evade(s: *Simulation, rex: *const park.animals.Dino, d: *const park.animals.Dino) void {
    const r = &s.scenario.runner;
    const m = &park.world.get().map;
    const flat = distance(r, d);
    const gap = std.math.hypot(flat, d.y - m.groundY(r.x, r.z));
    const direct = std.math.atan2(r.x - d.x, r.z - d.z);
    r.pressure = @max(0, r.pressure - @as(f64, 1) / HZ);
    r.speed = 0;
    // Another carnivore at close range is faster than he is: he stands
    // and shoots it rather than run. From the rex he still runs.
    const stand = d != rex and gap < 18 and s.survival.gear.loaded > 0;
    if (stand or (gap >= 18 and (r.pressure == 0 or gap >= 34))) {
        s.scenario.next = 0;
        r.yaw = direct + std.math.pi;
        if ((stand or gap < 40) and r.pressure == 0) {
            const clear = m.sight(.{ .x = @floatCast(r.x), .y = @floatCast(m.groundY(r.x, r.z) + 1), .z = @floatCast(r.z) }, .{ .x = @floatCast(d.x), .y = @floatCast(d.y + 2), .z = @floatCast(d.z) });
            if (clear > 0.1) {
                const who: @import("../player/owner.zig").State = .{
                    .mode = .foot,
                    .stance = .crouch,
                    .x = r.x,
                    .z = r.z,
                    .y = m.groundY(r.x, r.z),
                    .yaw = r.yaw,
                    .pitch = std.math.atan2(d.y + 1.8 * d.girth - m.groundY(r.x, r.z) - 1.05, flat),
                };
                // MissionOwner makes one attempt, even if the magazine
                // is still reloading. Give the rex the same escape window.
                _ = @import("../survival/survival_gear.zig").evade(s, &who);
                r.pressure = 2.5;
                if (rex.has(sp.DEAD)) finish(s, .animal_died);
            }
        }
        return;
    }
    // MissionOwner holds a chosen escape heading for 0.4 seconds. A
    // blocked step triggers a fresh choice on the very next tick.
    if (s.scenario.elapsed >= s.scenario.next) {
        var best: f64 = -std.math.inf(f64);
        for (0..8) |i| {
            const yaw = direct + std.math.tau * @as(f64, @floatFromInt(i)) / 8;
            const c = m.cellOf(r.x + @sin(yaw) * 3, r.z + @cos(yaw) * 3);
            if (!m.isWalkable(c.x, c.z) or m.isWater(c.x, c.z)) continue;
            const score = @cos(yaw - direct) + m.treeFraction(c.x, c.z, 2);
            if (score <= best) continue;
            best = score;
            r.yaw = yaw;
        }
        if (!std.math.isFinite(best)) return;
        s.scenario.next = s.scenario.elapsed + 6;
    }
    const stride = terrain.run_speed / @as(f64, HZ);
    const to = terrain.walk(s, .{ .x = r.x, .z = r.z }, @sin(r.yaw) * stride, @cos(r.yaw) * stride, true);
    r.speed = @min(terrain.run_speed, distance(r, to) * HZ);
    if (r.speed < 0.001) s.scenario.next = 0;
    r.x = to.x;
    r.z = to.z;
}

pub const Body = played.Body;
pub fn body(s: *const Simulation) ?Body {
    const st = &s.scenario;
    if (st.id == .pig) return played.bodyOf(s, .{ .stock = st.stock });
    if (st.id == .rex or st.id == .ridge) return played.bodyOf(s, .{ .dinosaur = st.subject orelse return null });
    const p = &s.owner;
    return .{ .x = p.x, .y = p.y, .z = p.z, .px = p.px, .py = p.py, .pz = p.pz, .heading = p.yaw, .health = p.health, .hunger = p.hunger, .thirst = p.thirst, .speed = p.speed, .energy = p.energy };
}
fn placeRow(d: anytype, cell: i32) void {
    const p = center(cell);
    d.x = p.x;
    d.y = p.y;
    d.z = p.z;
    d.px = p.x;
    d.py = p.y;
    d.pz = p.z;
}
pub fn moveSubject(s: *Simulation, cell: i32) !void {
    const h = s.scenario.subject orelse return error.MissingMissionAnimal;
    const d = subject(s, h) orelse return error.MissingMissionAnimal;
    placeRow(d, cell);
    s.population.?.herd.plans[h.index].home = cell;
    try s.population.?.sync(&s.visitors);
}
pub fn respawn(s: *Simulation, cell: i32) !void {
    const st = &s.scenario;
    if (st.id == .rex) {
        st.runner = try @import("mission_layout.zig").hide(s, cell);
        try moveSubject(s, cell);
    } else if (st.id == .ridge) {
        try moveSubject(s, cell);
    } else if (st.id == .pig) {
        const d = wildlife.stockAt(s, st.stock) orelse return error.MissingMissionAnimal;
        placeRow(d, cell);
        const m = &park.world.get().map;
        d.region = @floatFromInt(m.regionOf(@rem(cell, m.n), @divTrunc(cell, m.n)));
    }
}

pub const Mark = struct {
    label: []const u8,
    x: f64,
    y: f64,
    z: f64,
    map_x: f64,
    map_z: f64,
    radius: f64 = 0,
    meters: f64,
    approximate: bool = false,
    fn at(s: *const Simulation, label: []const u8, p: anytype) Mark {
        const here = body(s);
        return .{ .label = label, .x = p.x, .y = p.y, .z = p.z, .map_x = p.x, .map_z = p.z, .meters = if (here) |b| distance(p, b) else 0 };
    }
};
pub fn marker(s: *const Simulation) ?Mark {
    const st = &s.scenario;
    switch (st.id) {
        .summit => return Mark.at(s, "Flag", center(st.goal)),
        .ridge => return Mark.at(s, if (st.gate + 1 < st.definition().course.len) "Marker" else "Beach", center(st.goal)),
        .stray => {
            if (st.status == .won) return null;
            const d = subject(s, st.subject orelse return null) orelse return null;
            if (st.phase == .waiting) return Mark.at(s, st.strayName(), d);
            var mark = Mark.at(s, "Collar", d);
            if (st.radius > 0) {
                mark.radius = st.radius;
                mark.map_x = st.fix_x;
                mark.map_z = st.fix_z;
            }
            mark.approximate = mark.meters > 60;
            const unit: f64 = if (mark.approximate) 50 else 5;
            mark.meters = @round(mark.meters / unit) * unit;
            return mark;
        },
        .cull => {
            const d = subject(s, hunters(s).nearest orelse return null) orelse return null;
            return Mark.at(s, "Nearest", d);
        },
        .rex => {
            const r = &st.runner;
            return Mark.at(s, "Owner", .{ .x = r.x, .y = park.world.get().map.groundY(r.x, r.z), .z = r.z });
        },
        else => return null,
    }
}
pub fn timeText(buf: []u8, ticks: u64) []const u8 {
    const secs = ticks / HZ;
    if (secs >= 3600) return std.fmt.bufPrint(buf, "{d}:{d:0>2}:{d:0>2}", .{ secs / 3600, secs / 60 % 60, secs % 60 }) catch "";
    return std.fmt.bufPrint(buf, "{d}:{d:0>2}.{d}", .{ secs / 60, secs % 60, ticks % HZ * 10 / HZ }) catch "";
}
// A mission freezes on the fatal tick. Use the recorded kill location
// and tick, not the nearest living carnivore, to name Jessica's attacker.
fn strayDeath(s: *const Simulation, buf: []u8) []const u8 {
    const st = &s.scenario;
    var storage: [192]u8 = undefined;
    const cause: []const u8 = why: {
        const h = st.subject orelse break :why "unknown";
        const population = &s.population.?;
        if (!population.registry.contains(h)) break :why "unknown";
        const herd = &population.herd;
        const victim = herd.kernel.dinoRow(h.index);
        if (!victim.has(sp.DEAD)) break :why "unknown";
        for (herd.kernel.d_live, 0..) |live, i| {
            if (live == 0 or i == h.index) continue;
            const animal = &herd.plans[i].wild;
            if (animal.kills == 0 or animal.killed_tick != s.time.tick or
                animal.kill_x != victim.x or animal.kill_z != victim.z) continue;
            if (animal.name_len != 0) break :why std.fmt.bufPrint(&storage, "killed by {s}", .{animal.label()}) catch "killed by a predator";
            const name = s.catalog.?.data().species[animal.species].name;
            break :why std.fmt.bufPrint(&storage, "killed by {s} #{d:.0}", .{ name, herd.kernel.dinoRow(i).number }) catch "killed by a predator";
        }
        if (victim.health > 0 and victim.age >= victim.life) break :why "old age";
        if (victim.hunger >= 1) break :why "starvation";
        if (victim.thirst >= 1) break :why "dehydration";
        if (@as(u32, @intFromFloat(victim.dflags)) & park.animals.DF.DF_SICK != 0) break :why "illness";
        break :why "its injuries";
    };
    return std.fmt.bufPrint(buf, "{s} is dead ({s}).", .{ st.strayName(), cause }) catch st.result(buf);
}

pub fn line(s: *const Simulation, buf: []u8) []const u8 {
    const st = &s.scenario;
    var tmp: [40]u8 = undefined;
    if (st.status == .lost) return switch (st.reason) {
        .owner_died => @import("../survival/survival.zig").deathText(s, buf),
        .stray_died => strayDeath(s, buf),
        else => st.result(buf),
    };
    switch (st.id) {
        .cull => return std.fmt.bufPrint(buf, "{d} left", .{hunters(s).count}) catch "",
        .pig => return std.fmt.bufPrint(buf, "{s} left", .{timeText(&tmp, st.survivalTicks(s) -| st.elapsed)}) catch "",
        .rex => if (st.status == .won) return "Caught",
        .ridge => {
            if (st.status == .won) return "Landed";
            const mark = marker(s) orelse return "";
            const n = st.definition().course.len;
            const wings = timeText(&tmp, st.flap);
            if (st.gate + 1 < n) return std.fmt.bufPrint(buf, "Marker {d} of {d}, {d:.0} m. Wings {s}", .{ st.gate + 1, n - 1, mark.meters, wings }) catch "";
            return std.fmt.bufPrint(buf, "Land at the beach, {d:.0} m. Wings {s}", .{ mark.meters, wings }) catch "";
        },
        .stray => {
            if (st.status == .won) return std.fmt.bufPrint(buf, "{s} is home", .{st.strayName()}) catch "The stray is home";
            if (st.phase == .waiting) return std.fmt.bufPrint(buf, "Rangers in {s}", .{timeText(&tmp, st.remaining)}) catch "";
            if (st.phase == .settling) return std.fmt.bufPrint(buf, "Settling in {s}", .{timeText(&tmp, st.remaining)}) catch "";
        },
        else => {},
    }
    const mark = marker(s) orelse return "";
    if (st.id == .summit) return std.fmt.bufPrint(buf, "{d:.0} m to the flag", .{mark.meters}) catch "";
    return std.fmt.bufPrint(buf, "{s} {s}{d:.0} m", .{ mark.label, if (mark.approximate) "about " else "", mark.meters }) catch "";
}
