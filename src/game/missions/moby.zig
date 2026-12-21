//! The white rex is a story visitor. He has no species slot, feed bill,
//! hatchery entry or effect on collection counts. Only the helicopter
//! can wound him. The first two mornings have distinct health floors.
const std = @import("std");
const park = @import("park");
const story = @import("story.zig");
const plot = @import("plot.zig");
const route = @import("moby_route.zig");
const damage = @import("moby_damage.zig");
const marketing = @import("../economy/marketing.zig");
const build = @import("../buildings/construction.zig");
const HZ = @import("../../integration/clock.zig").HZ;
const Sim = @import("../simulation/simulation.zig").Simulation;
pub const max_health = 12000;
pub const Moby = struct {
    mode: enum { away, rage, leaving, final, dying } = .away,
    x: f64 = 0,
    z: f64 = 0,
    yaw: f64 = 0,
    speed: f64 = 0,
    home_x: f64 = 0,
    home_z: f64 = 0,
    health: f64 = max_health,
    started: f64 = max_health,
    goal: route.Goal = .{},
    visits: u32 = 0,
    age: u32 = 0,
    due: u64 = 0,
    stay: u32 = 0,
    day: u8 = 0,
    limping: bool = false,
    arrived: bool = false,
    wrecked_hq: bool = false,
    buildings: u8 = 0,
    guests: u8 = 0,
    dinosaurs: u8 = 0,
    dino_cap: u8 = 1,
    trees: u32 = 0,
    fences: u32 = 0,
    fence_cap: u32 = 24,
    opened: [16]i32 = @splat(-1),
    freed: u8 = 0,

    pub fn active(m: *const Moby) bool {
        return m.mode != .away;
    }
    pub fn scares(m: *const Moby, x: f64, z: f64) bool {
        return m.active() and m.mode != .dying and dist2(x - m.x, z - m.z) < 50 * 50;
    }
    pub fn floor(m: *const Moby) f64 {
        return switch (m.day) {
            1 => 8000,
            2 => 4000,
            else => 0,
        };
    }
    pub fn timeLeft(m: *const Moby) u32 {
        const limit: u32 = if (m.day == 3) 520 * HZ else 260 * HZ;
        const left = limit -| m.age;
        return if (m.mode != .rage) 0 else if (m.arrived) @min(m.stay, left) else left;
    }
    pub fn progress(m: *const Moby) f64 {
        const change = m.started - m.floor();
        return if (change <= 0) 1 else std.math.clamp((m.started - m.health) / change, 0, 1);
    }
    pub fn validate(m: *const Moby) !void {
        const limit = @as(f64, @floatFromInt(park.world.get().map.n)) * park.world.get().map.cellSize();
        for ([_]f64{ m.x, m.z, m.home_x, m.home_z, m.goal.x, m.goal.z }) |v| if (v < 0 or v > limit) return error.InvalidGiant;
        if (m.health < 0 or m.health > m.started or m.started > max_health or m.day > 3 or m.age > 900 * HZ or m.stay > 200 * HZ or (m.active() and m.visits == 0) or m.speed < 0 or m.speed > 11.01 or @abs(m.yaw) > 1e5 or m.dino_cap < 1 or m.dino_cap > 4 or m.dinosaurs > m.dino_cap or m.guests > 8 or m.buildings > 5 or m.freed > m.opened.len or m.fence_cap < 24 or m.fence_cap > 1 << 22) return error.InvalidGiant;
        if (m.active() and m.health < m.floor()) return error.InvalidGiant;
        if (m.mode == .dying and (m.day != 0 or m.health != 0)) return error.InvalidGiant;
        if (m.mode == .final and (m.day != 3 or m.health != 0)) return error.InvalidGiant;
        if (m.goal.prey) |h| if (h.kind != .dinosaur or m.goal.kind != .prey) return error.InvalidGiant;
    }
};
pub fn schedule(s: *Sim) void {
    const grid = &park.world.get().map;
    const data = s.catalog.?.data();
    if (grid.gate[0] < 0 or !data.has(.park, "giant")) return;
    var rng = park.world.get().random(0, 0x6d6f6279);
    if (rng.float() < 0.001) s.story.moby.due = s.time.tick + @as(u64, @intFromFloat(@as(f64, @floatFromInt(@import("../economy/economy.zig").dayTicks(data))) * rng.range(0.08, 0.5)));
}
pub fn summon(s: *Sim, day: u8) !bool {
    const m = &s.story.moby;
    if (m.active()) return false;
    const start = route.origin(s) orelse return false;
    const health = if (day > 1 or (day > 0 and s.story.flags.rachel)) @max(1, m.health) else max_health;
    var count: usize = 0;
    const herd = &s.population.?.herd;
    for (herd.kernel.d_live, 0..) |live, i| if (live != 0 and !herd.kernel.dinoRow(i).has(park.spatial.DEAD) and !route.rex(s, i)) {
        count += 1;
    };
    m.* = .{
        .x = start.x,
        .z = start.z,
        .home_x = start.x,
        .home_z = start.z,
        .mode = .rage,
        .visits = m.visits +| 1,
        .day = day,
        .health = health,
        .started = health,
        .limping = health <= 6000,
        .stay = if (day == 3) 200 * HZ else 100 * HZ,
        .dino_cap = @intCast(std.math.clamp(count / 3, 1, 4)),
        .fence_cap = @max(24, @import("plot_incident.zig").countFences() / 5),
    };
    route.pick(s);
    if (day == 3) m.goal = route.headquarters(s) orelse m.goal;
    m.yaw = std.math.atan2(m.goal.x - m.x, m.goal.z - m.z);
    marketing.headline(s, .giant, null);
    s.story.gun.flinch = 0;
    roar(s);
    cue(s, .incoming);
    if (day != 0) try story.journal(s, switch (day) {
        1 => .dawn_one,
        2 => .dawn_two,
        else => .dawn_three,
    }, day) else if (story.active(s) and !s.story.flags.visit) {
        s.story.flags.visit = true;
        try story.journal(s, .giant, 0);
    }
    return true;
}
fn dist2(x: f64, z: f64) f64 {
    return x * x + z * z;
}
fn cue(s: *Sim, what: @FieldType(@import("moby_gun.zig").Gun, "cue")) void {
    const gun = &s.story.gun;
    gun.cue = what;
    gun.cue_until = s.time.tick + 6 * HZ;
    s.events.emit(.{ .tick = s.time.tick, .kind = .story, .detail = @tagName(what), .value = s.story.moby.day });
}

fn roar(s: *Sim) void {
    const g = &s.story.gun;
    g.roars +|= 1;
    var random = park.world.get().random(s.story.moby.visits, 0x726f6172);
    g.next_roar = s.time.tick + 14 * HZ + random.below(10 * HZ + 1);
}

fn leave(m: *Moby) void {
    m.mode = .leaving;
    m.goal = .{ .kind = .home, .x = m.home_x, .z = m.home_z };
}

fn depart(s: *Sim) !void {
    const m = &s.story.moby;
    const gone = m.mode == .dying;
    m.mode = .away;
    m.speed = 0;
    if (m.day == 3 and !s.story.flags.beaten) s.story.flags.escaped = true;
    if (m.day != 0) try plot.left(s);
    if (!gone) cue(s, if (m.day == 3 and s.story.flags.escaped) .escaped else .gone);
}

/// Titan.take_damage. He can take the remaining damage on his way
/// home, but the first two health floors and the last charge are final.
pub fn hit(s: *Sim, amount: f64) bool {
    const m = &s.story.moby;
    if ((m.mode != .rage and m.mode != .leaving) or m.health <= 0) return false;
    const gun = &s.story.gun;
    if (s.time.tick >= gun.flinch) {
        gun.flinch = s.time.tick + 6 * HZ;
        roar(s);
    }
    m.health = @max(m.floor(), m.health - amount);
    if (m.day == 1 or m.day == 2) {
        if (m.health == m.floor()) {
            if (m.mode == .rage) {
                leave(m);
                cue(s, .harmed);
            }
            return false;
        }
    }
    if (!m.limping and m.health <= 6000) {
        m.limping = true;
        cue(s, .slowing);
    }
    if (m.health > 0) return false;
    if (m.day == 3) {
        s.story.flags.beaten = true;
        m.mode = .final;
        m.limping = false;
        m.goal = route.headquarters(s) orelse .{ .kind = .home, .x = m.home_x, .z = m.home_z };
        roar(s);
        cue(s, .beaten);
        // The last charge unlocks the story ending. The gun only reports
        // a kill for an ordinary visit that reaches the dying state.
        return false;
    } else {
        marketing.headline(s, .giant_down, null);
        m.mode = .dying;
        m.age = 0;
        m.speed = 0;
        roar(s);
        cue(s, .down);
    }
    return true;
}

fn last(s: *Sim) !void {
    const m = &s.story.moby;
    m.goal = route.headquarters(s) orelse return leave(m);
    if (m.goal.distance(m) >= 25) return;
    if (build.wreck(s, m.goal.lot)) {
        m.wrecked_hq = true;
        cue(s, .wrecked);
        roar(s);
        try story.journal(s, .hq, 0);
    } else |err| switch (err) {
        error.HatcheryBusy, error.BuildingInUse, error.HeadquartersRequired, error.OccupiedByResident => {},
        else => return err,
    }
    leave(m);
}
pub fn advance(s: *Sim) !void {
    const m = &s.story.moby;
    if (m.due > 0 and s.time.tick >= m.due) {
        m.due = 0;
        if (!m.active() and s.story.stage == 0 and park.world.get().map.gate[0] >= 0) _ = try summon(s, 0);
    }
    if (!m.active()) return;
    if (m.age >= 900 * HZ) return depart(s);
    m.age += 1;
    if (m.mode == .dying) {
        if (m.age >= 14 * HZ) return depart(s);
        return;
    }
    if (m.arrived) m.stay -|= 1;
    if (m.mode == .rage) {
        if (m.timeLeft() == 0) {
            leave(m);
            roar(s);
            cue(s, .retreat);
        } else {
            if (m.age % HZ == 0) route.follow(s);
            if (s.time.tick >= s.story.gun.next_roar) roar(s);
        }
    }
    route.move(m);
    const reached = m.goal.distance(m) < 9;
    const opening = reached and m.mode == .rage and m.goal.kind == .pen;
    if (opening or m.age % (HZ / 5) == 1) try damage.trample(s, opening);
    if (m.mode == .final) return last(s);
    if (!reached) return;
    if (m.mode == .leaving) return depart(s);
    if (opening and m.freed < m.opened.len) {
        m.opened[m.freed] = m.goal.pen;
        m.freed += 1;
    }
    m.arrived = true;
    route.pick(s);
}
