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
    if (st.playingAnimal()) return move(s, .{ .ticks = 0 });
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
}

fn rescue(s: *Simulation) !void {
    const st = &s.scenario;
    if (st.id != .stray or st.phase != .find or st.attempts == 0) return error.StrayUnavailable;
    const d = subject(s, st.subject.?) orelse return error.MissingMissionAnimal;
    if (distance(d, &s.owner) > 60) return error.MoveCloser;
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
    if (st.id == .stray and h.eql(st.subject.?)) return error.RescueJessica;
    if (!try s.population.?.remove(&s.visitors, h)) return error.NoCarnivores;
}

pub fn control(s: *Simulation, action: scenario.Action) !void {
    const st = &s.scenario;
    switch (action) {
        .input => |i| try move(s, i),
        .rescue => try rescue(s),
        .relocate => try relocate(s),
        .feed, .drink => {
            if (!st.playingAnimal()) return error.PlayableAnimalRequired;
            const ok = if (st.id == .pig) (if (action == .feed) try wildlife.feedStock(s, st.stock) else try wildlife.drinkStock(s, st.stock)) else (if (action == .feed) try wildlife.feed(s, st.subject.?) else try wildlife.drink(s, st.subject.?));
            if (!ok) return error.NoFoodOrWater;
        },
        .interact, .catch_owner => {
            if (!st.playingAnimal()) {
                if (st.id == .stray and st.phase == .find) return rescue(s);
                return relocate(s);
            }
            const x = @sin(st.input.yaw);
            const z = @cos(st.input.yaw);
            if (st.id == .pig) {
                if (!try wildlife.strikeStock(s, st.stock, x, z)) return error.AnimalBusy;
            } else {
                const d = subject(s, st.subject.?) orelse return error.MissingMissionAnimal;
                if (!try wildlife.strike(s, st.subject.?, x, z)) return error.AnimalBusy;
                if (distance(d, &st.runner) <= 4.5) st.runner.caught = true;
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
                _ = wildlife.load(s, h);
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

fn evade(s: *Simulation, d: *const park.animals.Dino) void {
    const r = &s.scenario.runner;
    const m = &park.world.get().map;
    const direct = std.math.atan2(r.x - d.x, r.z - d.z);
    r.speed = if (distance(r, d) < 50) 4.8 else 0;
    for ([_]f64{ 0, 0.5, -0.5, 1, -1, 1.5, -1.5, 2, -2, 3 }) |angle| {
        const yaw = direct + angle;
        const x = r.x + @sin(yaw) * r.speed / HZ;
        const z = r.z + @cos(yaw) * r.speed / HZ;
        const c = m.cellOf(x, z);
        if (!m.isWalkable(c.x, c.z) or m.isWater(c.x, c.z) or m.treeAt(c.x, c.z) != 0) continue;
        r.yaw = yaw;
        r.x = x;
        r.z = z;
        return;
    }
}
