//! The white rex is a story visitor. He has no species slot, feed bill,
//! hatchery entry or effect on collection counts.
const std = @import("std");
const park = @import("park");
const story = @import("story.zig");
const plot = @import("plot.zig");
const marketing = @import("marketing.zig");
const build = @import("construction.zig");
const HZ = @import("clock.zig").HZ;
const Sim = @import("simulation.zig").Simulation;
const max_health = 12000;
pub const Moby = struct {
    mode: enum { away, rage, leaving, final, dying } = .away,
    x: f64 = 0,
    z: f64 = 0,
    yaw: f64 = 0,
    home_x: f64 = 0,
    home_z: f64 = 0,
    health: f64 = max_health,
    visits: u32 = 0,
    age: u32 = 0,
    due: u64 = 0,
    day: u8 = 0,
    pursuit: bool = false,
    wrecked_hq: bool = false,
    pub fn active(m: *const Moby) bool {
        return m.mode != .away;
    }
    pub fn validate(m: *const Moby) !void {
        const limit = @as(f64, @floatFromInt(park.world.get().map.n)) * park.world.get().map.cellSize();
        for ([_]f64{ m.x, m.z, m.home_x, m.home_z }) |v| if (v < 0 or v > limit) return error.InvalidGiant;
        if (m.health < 0 or m.health > max_health or m.day > 3 or m.age > 1000 * HZ or (m.active() and m.visits == 0)) return error.InvalidGiant;
    }
};
pub fn schedule(s: *Sim) void {
    const grid = &park.world.get().map;
    const data = s.catalog.?.data();
    if (grid.gate[0] < 0 or !data.has(.park, "giant")) return;
    var rng = park.world.get().random(0, 0x6d6f6279);
    if (rng.float() < 0.001) s.story.moby.due = s.time.tick + @as(u64, @intFromFloat(@as(f64, @floatFromInt(@import("economy.zig").dayTicks(data))) * rng.range(0.08, 0.5)));
}
pub fn summon(s: *Sim, day: u8) void {
    const m = &s.story.moby;
    const grid = &park.world.get().map;
    const size = @as(f64, @floatFromInt(grid.n)) * grid.cellSize();
    const x = size * 0.5;
    const z = size - 3;
    m.* = .{ .x = x, .z = z, .home_x = x, .home_z = z, .mode = .rage, .visits = m.visits + 1, .day = day, .health = if (day > 1) m.health else max_health };
    marketing.headline(s, .giant, null);
    if (day != 0) story.journal(s, switch (day) {
        1 => .dawn_one,
        2 => .dawn_two,
        else => .dawn_three,
    }, day) else if (!s.story.flags.visit) {
        s.story.flags.visit = true;
        story.journal(s, .giant, 0);
    }
}
fn dist2(x: f64, z: f64) f64 {
    return x * x + z * z;
}
fn withOwner(s: *const Sim) bool {
    const m = &s.story.moby;
    return s.owner.mode == .fly and !s.owner.dead and dist2(s.owner.x - m.x, s.owner.z - m.z) < 50 * 50;
}
pub fn confront(s: *Sim) !void {
    const m = &s.story.moby;
    if (!story.active(s) or m.mode != .rage) return error.NoGiant;
    if (!withOwner(s)) return error.OutOfReach;
    if (m.pursuit) return error.NoChange;
    m.pursuit = true;
}
fn depart(s: *Sim) !void {
    const m = &s.story.moby;
    m.mode = .away;
    m.pursuit = false;
    if (m.day != 0) try plot.left(s);
}
pub fn advance(s: *Sim) !void {
    const m = &s.story.moby;
    if (m.due > 0 and s.time.tick >= m.due) {
        m.due = 0;
        if (!m.active() and s.story.stage == 0 and park.world.get().map.gate[0] >= 0) summon(s, 0);
    }
    if (!m.active()) return;
    m.age += 1;
    if (m.age > 900 * HZ) return depart(s);
    if (m.mode == .dying) {
        if (m.age > 12 * HZ) return depart(s);
        return;
    }
    if (m.mode == .rage) {
        if (m.pursuit and !withOwner(s)) m.pursuit = false;
        if (m.pursuit) {
            const floor: f64 = switch (m.day) {
                1 => 8000,
                2 => 4000,
                else => 0,
            };
            m.health = @max(floor, m.health - 150.0 / HZ);
            if (m.health <= floor) m.mode = if (m.health == 0 and m.day == 3) .final else .leaving;
        }
        if (m.age > 260 * HZ and m.mode == .rage) m.mode = if (m.day == 3) .final else .leaving;
    }
    var x = m.home_x;
    var z = m.home_z;
    var lot: u32 = 0;
    const map = &park.world.get().map;
    if (m.mode == .rage or m.mode == .final) {
        var best: f64 = std.math.inf(f64);
        for (s.buildings.rows.items) |e| {
            const b = e.definition(s.catalog.?.data());
            if ((b.kind == .hq) != (m.mode == .final) or b.kind == .entrance) continue;
            const size = e.size(s.catalog.?.data());
            const p = map.cellCenter(e.site.x + size[0] / 2, e.site.z + size[1] / 2);
            const score = dist2(m.x - p.x, m.z - p.z);
            if (score >= best) continue;
            best = score;
            lot = e.id;
            x = p.x;
            z = p.z;
        }
    }
    const dx = x - m.x;
    const dz = z - m.z;
    const distance = @sqrt(dist2(dx, dz));
    if (distance > 3) {
        m.yaw = std.math.atan2(dx, dz);
        const stride: f64 = if (m.mode == .rage) @as(f64, 4.5) / HZ else @as(f64, 11) / HZ;
        m.x += stride * dx / distance;
        m.z += stride * dz / distance;
        return;
    }
    if (m.mode == .leaving) return depart(s);
    if (lot != 0 and m.age % HZ == 0) {
        if (build.wreck(s, lot)) {
            if (m.mode == .final) m.wrecked_hq = true;
        } else |err| switch (err) {
            error.HatcheryBusy, error.BuildingInUse, error.HeadquartersRequired => {},
            else => return err,
        }
    }
    if (m.mode == .final and (lot == 0 or m.age % HZ == 0)) {
        s.story.flags.beaten = m.health <= 0;
        s.story.flags.escaped = m.health > 0;
        if (m.health > 0) {
            m.mode = .leaving;
        } else {
            marketing.headline(s, .giant_down, null);
            m.mode = .dying;
            m.age = 0;
        }
    }
}
