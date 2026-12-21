//! Keep the post and order on the vehicle. While the employee is out of
//! the cab, the same saved path follows the employee instead of the motor.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const Entity = @import("../simulation/entities.zig").Entity;
const records = @import("operation_records.zig");
const Actor = records.Actor;
const walk = @import("staff_walk.zig");
const paths = @import("staff_paths.zig");
const effort = @import("staff_effort.zig");

pub const Crew = struct {
    stage: enum { none, driving, walking, working, returning, home } = .none,
    parking: i32 = -1,
    from_post: bool = false,
    x: f64 = 0,
    y: f64 = 0,
    z: f64 = 0,
    vx: f64 = 0,
    vz: f64 = 0,

    pub fn onFoot(self: Crew) bool {
        return self.stage == .walking or self.stage == .working or self.stage == .returning;
    }

    pub fn worker(self: Crew, vehicle: *const Entity) Entity {
        return .{ .role = vehicle.role, .number = vehicle.number, .x = self.x, .y = self.y, .z = self.z, .vx = self.vx, .vz = self.vz };
    }

    fn set(self: *Crew, e: *const Entity) void {
        self.x = e.x;
        self.y = e.y;
        self.z = e.z;
        self.vx = e.vx;
        self.vz = e.vz;
    }

    pub fn valid(self: Crew, s: *const Sim, a: *const Actor) bool {
        if (self.stage == .none) return std.meta.eql(self, Crew{});
        const d = &a.duty;
        if (d.person.kind != .vehicle or (d.post.role != .maintenance and d.post.role != .security and d.post.role != .medic)) return false;
        const m = &park.world.get().map;
        if (self.parking < 0 or self.parking >= m.n * m.n) return false;
        if (self.onFoot()) {
            if (a.garage.stage != .none or d.seats != 0 or d.motor.index != 0 or d.motor.speed != 0) return false;
            const edge = @as(f64, @floatFromInt(m.n)) * m.cellSize();
            if (!std.math.isFinite(self.x) or !std.math.isFinite(self.y) or !std.math.isFinite(self.z) or !std.math.isFinite(self.vx) or !std.math.isFinite(self.vz)) return false;
            if (self.x < 0 or self.z < 0 or self.x >= edge or self.z >= edge or @abs(self.y) > 10000 or @abs(self.vx) > 10 or @abs(self.vz) > 10) return false;
            const end = if (self.stage == .returning) self.parking else d.job.cell;
            if (!a.path.done()) {
                if (a.path.cells.items[a.path.cells.items.len - 1] != end) return false;
            } else if (self.stage != .working and d.blocked_since == 0) {
                const tile = m.cellOf(self.x, self.z);
                if (m.index(tile.x, tile.z) != end) return false;
            }
            if (d.blocked_since != 0 and (self.stage != .returning or !a.path.done())) return false;
        }
        return switch (self.stage) {
            .none => unreachable,
            .driving => d.phase == .outbound and serves(d.job.task) and !self.from_post,
            .walking => d.phase == .outbound and serves(d.job.task),
            .working => d.phase == .working and serves(d.job.task) and a.path.done(),
            .returning => if (d.phase == .returning)
                std.meta.eql(d.job, records.Assignment{})
            else
                d.phase == .working and d.post.role == .medic and d.job.task == .medical and d.job.order != 0 and
                    !self.from_post and s.ops.cases.get(d.job.order) != null,
            .home => d.phase == .returning and !self.from_post,
        };
    }
};

pub fn serves(task: records.Task) bool {
    return switch (task) {
        .repair, .inspect, .security, .medical, .shield => true,
        else => false,
    };
}

fn plan(s: *Sim, path: *walk.Path, from: i32, to: i32) !bool {
    const m = &park.world.get().map;
    for ([_]i32{ from, to }) |id| {
        if (id < 0 or id >= m.n * m.n) return false;
        const x = @mod(id, m.n);
        const z = @divTrunc(id, m.n);
        if (!m.isStaffCell(x, z) and !m.isWalkable(x, z)) return false;
    }
    return try paths.plan(s, path, from, to, .gardening) != .blocked;
}

/// Cells walked from `from` to `to`, or null with no way on foot.
pub fn walkLength(s: *Sim, from: i32, to: i32) !?usize {
    var test_path = walk.Path{};
    defer test_path.deinit(s.allocator);
    if (!try plan(s, &test_path, from, to)) return null;
    return test_path.cells.items.len;
}

pub fn reachable(s: *Sim, from: i32, to: i32) !bool {
    var test_path = walk.Path{};
    defer test_path.deinit(s.allocator);
    return plan(s, &test_path, from, to);
}

pub fn leave(s: *Sim, a: *Actor, to: i32) !bool {
    const d = &a.duty;
    const m = &park.world.get().map;
    const e = s.population.?.registry.get(d.person).?;
    var at = walk.cell(m, e);
    const post = !e.visible or @import("../vehicles/vehicle_garage.zig").parkedAtPost(s, d.person, e);
    if (post) {
        at = if (d.post.role == .maintenance) paths.door(s, d.post.lot) else d.base;
    } else if (!@import("../vehicles/roadside.zig").parked(m, m.cellOf(e.x, e.z))) {
        // A traffic timeout in a travel lane or at a crossing is not parking.
        return false;
    }
    if (at < 0) return false;
    var foot = walk.Path{};
    defer foot.deinit(s.allocator);
    if (!try plan(s, &foot, at, to)) return false;
    const yaw = d.motor.yaw;
    a.stop();
    d.motor.yaw = yaw;
    d.version = s.input.graph_version;
    walk.halt(e);
    std.mem.swap(walk.Path, &a.path, &foot);
    const p = walk.center(m, at);
    a.crew = .{ .stage = .walking, .parking = at, .from_post = post, .x = p.x, .y = p.y, .z = p.z };
    return true;
}

pub fn redirect(s: *Sim, a: *Actor, to: i32) !bool {
    const d = &a.duty;
    const e = a.crew.worker(s.population.?.registry.read(d.person).?);
    d.version = s.input.graph_version;
    a.path.finish();
    a.crew.vx = 0;
    a.crew.vz = 0;
    return plan(s, &a.path, walk.cell(&park.world.get().map, &e), to);
}

pub fn advance(s: *Sim, a: *Actor) bool {
    const d = &a.duty;
    var e = a.crew.worker(s.population.?.registry.read(d.person).?);
    const speed: f64 = if (d.post.role == .medic or d.post.role == .security) 3.6 else paths.speed;
    const done = a.path.advance(&park.world.get().map, &e, if (s.owner.boosted(d.person, s.time.tick)) speed * effort.bonus else speed);
    if (done) walk.halt(&e);
    a.crew.set(&e);
    return done;
}
