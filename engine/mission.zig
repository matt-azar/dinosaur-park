//! Mission objectives run once per fixed step. Owner movement and needs
//! remain with the owner. The two animal roles steer actual living rows.
const std = @import("std");
const park = @import("park");
const Simulation = @import("simulation.zig").Simulation;
const Handle = @import("entities.zig").Handle;
const wildlife = @import("wildlife.zig");
const scenario = @import("scenario.zig");
const HZ = @import("clock.zig").HZ;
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
        const meters = distance(d, &s.owner);
        if (meters >= result.meters) continue;
        result.nearest = p.registry.handle(.dinosaur, i);
        result.meters = meters;
    }
    return result;
}

pub fn setup(s: *Simulation) !void {
    const st = &s.scenario;
    const def = st.id.definition();
    const m = &park.world.get().map;
    if (def.spawn) |p| st.spawn = @intCast(m.index(p[0], p[1]));
    if (def.goal_cell) |p| st.goal = @intCast(m.index(p[0], p[1]));
    wildlife.prepare(s);
    try @import("mission_layout.zig").install(s);
    try prepare(s);
}

pub fn prepare(s: *Simulation) !void {
    const st = &s.scenario;
    if (st.id == .stray or st.id == .rex) {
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
    st.attempts = 4;
}

pub fn enter(s: *Simulation) !void {
    const st = &s.scenario;
    if (st.playingAnimal()) {
        const animal = body(s) orelse return error.MissingMissionAnimal;
        return move(s, .{ .ticks = 0, .yaw = if (st.id == .rex) std.math.atan2(st.runner.x - animal.x, st.runner.z - animal.z) else animal.heading });
    }
    const start = center(st.spawn);
    const aim = if (st.goal >= 0) center(st.goal) else start;
    try @import("owner.zig").place(s, start.x, start.z, std.math.atan2(aim.x - start.x, aim.z - start.z));
    if (st.id == .stray) fix(s, subject(s, st.subject.?) orelse return error.MissingMissionAnimal);
}

fn move(s: *Simulation, i: scenario.Input) !void {
    const st = &s.scenario;
    if (!st.playingAnimal()) return @import("owner.zig").steer(s, i);
    const length = @max(1, std.math.hypot(i.forward, i.side));
    const x = (@sin(i.yaw) * i.forward - @cos(i.yaw) * i.side) / length;
    const z = (@cos(i.yaw) * i.forward + @sin(i.yaw) * i.side) / length;
    if (st.id == .pig) try wildlife.steerStock(s, st.stock, x, z, i.running) else try wildlife.steer(s, st.subject.?, x, z, i.running);
    st.input = i;
    if (st.id == .rex) {
        const action = &s.population.?.herd.plans[st.subject.?.index].wild.manual;
        if (action.action == .strike) {
            action.dx = @sin(i.yaw);
            action.dz = @cos(i.yaw);
        }
    }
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
fn rescue(s: *Simulation) !void {
    const st = &s.scenario;
    if (st.id != .stray or st.phase != .find or st.attempts == 0) return error.StrayUnavailable;
    const d = subject(s, st.subject.?) orelse return error.MissingMissionAnimal;
    if (distance(d, &s.owner) > 60) return error.MoveCloser;
    if (!facing(s, d.x, d.z)) return error.FaceTheAnimal;
    st.attempts -= 1;
    st.phase = .settling;
    st.remaining = 6 * HZ;
}

fn relocate(s: *Simulation) !void {
    const st = &s.scenario;
    if (st.playingAnimal()) return error.OwnerRequired;
    const nearby = hunters(s);
    const h = nearby.nearest orelse return error.NoCarnivores;
    if (nearby.meters > 45) return error.MoveCloser;
    const target = subject(s, h) orelse return error.NoCarnivores;
    if (!facing(s, target.x, target.z)) return error.FaceTheAnimal;
    if (!try s.population.?.remove(&s.visitors, h)) return error.NoCarnivores;
}

pub fn control(s: *Simulation, action: scenario.Action) !void {
    const st = &s.scenario;
    switch (action) {
        .view => {
            if (!st.playingAnimal()) return error.PlayableAnimalRequired;
            st.first = !st.first;
        },
        .input => |i| try move(s, i),
        .rescue => try rescue(s),
        .relocate => try relocate(s),
        .feed, .drink => {
            if (!st.playingAnimal()) return error.PlayableAnimalRequired;
            const ok = if (st.id == .pig) (if (action == .feed) try wildlife.feedStock(s, st.stock) else try wildlife.drinkStock(s, st.stock)) else (if (action == .feed) try wildlife.feed(s, st.subject.?) else try wildlife.drink(s, st.subject.?));
            if (!ok) return error.NoFoodOrWater;
        },
        .interact, .catch_owner => {
            if (action == .catch_owner and st.id != .rex) return error.PlayableAnimalRequired;
            if (!st.playingAnimal()) {
                if (st.id == .stray and st.phase == .find) return rescue(s);
                return relocate(s);
            }
            const x = @sin(st.input.yaw);
            const z = @cos(st.input.yaw);
            if (st.id == .pig) {
                if (!try wildlife.strikeStock(s, st.stock, x, z)) return error.AnimalBusy;
            } else {
                if (!try wildlife.strike(s, st.subject.?, x, z)) return error.AnimalBusy;
            }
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
            if (!wildlife.ground(s, h) or !wildlife.sedate(s, h)) {
                st.phase = .find;
                return;
            }
            s.population.?.herd.plans[h.index].timer = 240;
            st.phase = .waiting;
            st.remaining = 120 * HZ;
            fix(s, d);
        },
        .waiting => {
            if (d.state != DS.DS_SLEEP) {
                st.remaining = 0;
                st.phase = .find;
                return;
            }
            st.remaining -|= 1;
            if (st.remaining == 0) {
                if (!wildlife.load(s, h)) return finish(s, .stray_died);
                finish(s, .none);
            }
        },
    }
}

pub fn step(s: *Simulation) !void {
    const st = &s.scenario;
    if (!st.playingAnimal() and (s.owner.dead or s.owner.health <= 0)) return finish(s, .owner_died);
    switch (st.id) {
        .summit => if (s.owner.mode == .foot and distance(&s.owner, center(st.goal)) <= 4) finish(s, .none),
        .stray => stray(s),
        .cull => if (hunters(s).count == 0) finish(s, .none),
        .pig, .rex => {
            if (st.id == .pig) {
                if (!wildlife.stockControllable(s, st.stock)) return finish(s, .animal_died);
                if (st.elapsed >= @import("economy.zig").dayTicks(s.catalog.?.data())) return finish(s, .none);
            } else {
                const d = subject(s, st.subject.?) orelse return finish(s, .animal_died);
                st.runner.caught = s.population.?.herd.ecology.traveler.caught;
                if (st.runner.caught) return finish(s, .none);
                evade(s, d);
            }
            if (st.input.ticks > 0) {
                st.input.ticks -= 1;
                if (st.input.ticks == 0) try move(s, .{ .yaw = st.input.yaw, .pitch = st.input.pitch, .ticks = 0 });
            }
        },
        else => unreachable,
    }
}

// MissionOwner alternates between watching from cover and running.
// Pressure on the controlled animal uses the same health pool as wildlife.
fn evade(s: *Simulation, d: *const park.animals.Dino) void {
    const r = &s.scenario.runner;
    const m = &park.world.get().map;
    const gap = distance(r, d);
    const direct = std.math.atan2(r.x - d.x, r.z - d.z);
    r.pressure = @max(0, r.pressure - @as(f64, 1) / HZ);
    r.speed = 0;
    if (gap >= 18 and (r.pressure == 0 or gap >= 34)) {
        r.yaw = direct + std.math.pi;
        if (gap < 40 and r.pressure == 0) {
            const clear = m.sight(.{ .x = @floatCast(r.x), .y = @floatCast(m.groundY(r.x, r.z) + 1), .z = @floatCast(r.z) }, .{ .x = @floatCast(d.x), .y = @floatCast(d.y + 2), .z = @floatCast(d.z) });
            if (clear > 0.1) {
                r.pressure = 2.5;
                const b = &s.population.?.herd;
                const i = s.scenario.subject.?.index;
                const species = b.ecology.species[b.plans[i].wild.species];
                if (@import("dino_damage.zig").hurt(b, i, species.health * 0.12, null)) finish(s, .animal_died);
            }
        }
        return;
    }
    // Consider eight directions with a bias toward tree cover. Recheck
    // the immediate step too, including cells right beside the shore.
    var best: f64 = -std.math.inf(f64);
    for (0..8) |i| {
        const yaw = direct + std.math.tau * @as(f64, @floatFromInt(i)) / 8;
        const dx = @sin(yaw);
        const dz = @cos(yaw);
        const c = m.cellOf(r.x + dx * 3, r.z + dz * 3);
        if (!m.isWalkable(c.x, c.z) or m.isWater(c.x, c.z)) continue;
        const next_cell = m.cellOf(r.x + dx * 4.8 / HZ, r.z + dz * 4.8 / HZ);
        if (!m.isWalkable(next_cell.x, next_cell.z) or m.isWater(next_cell.x, next_cell.z) or m.treeAt(next_cell.x, next_cell.z) != 0) continue;
        const score = @cos(yaw - direct) + m.treeFraction(c.x, c.z, 2);
        if (score <= best) continue;
        best = score;
        r.yaw = yaw;
        r.speed = 4.8;
    }
    r.x += @sin(r.yaw) * r.speed / HZ;
    r.z += @cos(r.yaw) * r.speed / HZ;
}

pub const Body = struct {
    x: f64,
    y: f64,
    z: f64,
    px: f64,
    py: f64,
    pz: f64,
    heading: f64,
    health: f64,
    hunger: f64,
    thirst: f64,
    energy: f64 = 1,
    size: f64 = 1,
    speed: f64,
};
fn rowBody(d: anytype, size: f64) Body {
    return .{ .x = d.x, .y = d.y, .z = d.z, .px = d.px, .py = d.py, .pz = d.pz, .heading = d.heading, .health = d.health, .hunger = d.hunger, .thirst = d.thirst, .speed = d.speed, .size = size };
}
pub fn body(s: *const Simulation) ?Body {
    const st = &s.scenario;
    if (st.id == .pig) return rowBody(wildlife.stockAt(s, st.stock) orelse return null, 0.7);
    if (st.id == .rex) {
        const h = st.subject orelse return null;
        const d = subject(s, h) orelse return null;
        const g = s.population.?.herd.plans[h.index].growth;
        return rowBody(d, g.scale * g.build * (0.4 + 0.6 * d.growth));
    }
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
        st.runner = try @import("mission_layout.zig").hide(cell);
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
        .stray => {
            if (st.status == .won) return null;
            const d = subject(s, st.subject orelse return null) orelse return null;
            if (st.phase == .waiting) return Mark.at(s, "Jessica", d);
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
pub fn line(s: *const Simulation, buf: []u8) []const u8 {
    const st = &s.scenario;
    var tmp: [40]u8 = undefined;
    if (st.status == .lost) return st.reason.label();
    switch (st.id) {
        .cull => return std.fmt.bufPrint(buf, "{d} left", .{hunters(s).count}) catch "",
        .pig => return std.fmt.bufPrint(buf, "{s} left", .{timeText(&tmp, @import("economy.zig").dayTicks(s.catalog.?.data()) -| st.elapsed)}) catch "",
        .rex => if (st.status == .won) return "Caught",
        .stray => {
            if (st.status == .won) return "Jessica is home";
            if (st.phase == .waiting) return std.fmt.bufPrint(buf, "Rangers in {s}", .{timeText(&tmp, st.remaining)}) catch "";
            if (st.phase == .settling) return std.fmt.bufPrint(buf, "Settling in {s}", .{timeText(&tmp, st.remaining)}) catch "";
        },
        else => {},
    }
    const mark = marker(s) orelse return "";
    if (st.id == .summit) return std.fmt.bufPrint(buf, "{d:.0} m to the flag", .{mark.meters}) catch "";
    return std.fmt.bufPrint(buf, "{s} {s}{d:.0} m", .{ mark.label, if (mark.approximate) "about " else "", mark.meters }) catch "";
}
