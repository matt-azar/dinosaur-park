//! Reconcile jobs by building and post, independently of transient registry
//! slots. One desk, wage and bed survive a shift change. A replacement
//! arriving to relieve the worker has a separate, short-lived staff row.
const std = @import("std");
const park = @import("park");
const sim = @import("../simulation/simulation.zig");
const posts = @import("staff_posts.zig");
const payroll = @import("../economy/economy_payroll.zig");
const records = @import("operation_records.zig");
const entities = @import("../simulation/entities.zig");
const walk = @import("staff_walk.zig");
const site = @import("../buildings/building_site.zig");
const motor = @import("../vehicles/vehicle_motion.zig");
const routes = @import("../vehicles/tour_route.zig");
const Network = @import("../vehicles/bus_map.zig").Network;
const Allocator = std.mem.Allocator;
const Simulation = sim.Simulation;
pub const Staffing = struct { role: payroll.Role, count: u32 };

fn earlier(_: void, a: posts.Post, b: posts.Post) bool {
    return a.key() < b.key();
}

fn required(s: *const Simulation, vacancies: payroll.Counts) ![]posts.Post {
    const table = &s.buildings;
    const n = table.rows.items.len;
    var occupied: [@import("../buildings/building_records.zig").limit]u16 = @splat(0);
    for (s.visits.parties.items) |*p| {
        if (p.lodging == 0) continue;
        const i = table.index(p.lodging) orelse return error.InvalidLodging;
        occupied[i] += p.rooms();
    }
    const positions = try posts.list(s.allocator, s.catalog.?.data(), table.rows.items, s.time.tick, occupied[0..n], vacancies);
    std.mem.sort(posts.Post, positions, {}, earlier);
    return positions;
}

pub fn validate(s: *Simulation) !void {
    const office = &s.ops;
    const positions = try required(s, office.vacancies);
    defer s.allocator.free(positions);
    if (positions.len != office.actors.items.len) return error.InvalidRoster;
    for (positions, office.actors.items) |wanted, *actor| {
        const d = &actor.duty;
        if (!std.meta.eql(wanted, d.post) or wanted.kind() != d.person.kind or
            (!wanted.rotates() and (d.change != null or d.shift != 0))) return error.InvalidRoster;
    }
}

fn active(positions: []const posts.Post, key: u64) bool {
    var left: usize = 0;
    var right = positions.len;
    while (left < right) {
        const middle = (left + right) / 2;
        const order = positions[middle].key();
        if (order == key) return true;
        if (order < key) left = middle + 1 else right = middle;
    }
    return false;
}

pub fn employ(s: *Simulation, change: Staffing) !void {
    if (s.catalog == null) return error.GeneratedParkRequired;
    if (change.role.permanent()) return error.PermanentPosition;
    const bill = @import("../economy/economy.zig").projected(s);
    const cap = bill.capacity.get(change.role);
    if (change.count > cap) return error.PositionLimit;
    if (change.count == bill.filled.get(change.role)) return error.NoChange;
    var vacancies = s.ops.vacancies;
    vacancies.set(change.role, cap - change.count);
    const positions = try required(s, vacancies);
    defer s.allocator.free(positions);
    for (s.ops.actors.items) |*old| {
        const d = &old.duty;
        if (d.post.job == change.role and (old.occupied() or @import("../vehicles/vehicle_manual.zig").aboard(s, d.person)) and !active(positions, d.key())) return error.PositionInUse;
    }
    s.ops.vacancies = vacancies;
    s.ops.built_for = null;
}

/// A vacancy belongs to the post that was left empty. Removing a vacant
/// garage must not dismiss the driver of an occupied bus at another site.
pub fn closed(s: *Simulation, lot: u32, kind: @import("content").building.Kind) void {
    const job = payroll.Role.fromKind(kind) orelse return;
    if (job.permanent()) return;
    var empty = job.crewSize();
    for (s.ops.actors.items) |*a| {
        if (a.duty.post.lot == lot) empty -= 1;
    }
    const count = s.ops.vacancies.getPtr(job);
    count.* -|= empty;
}

pub fn door(s: *const Simulation, lot: u32) i32 {
    const m = &park.world.get().map;
    if (lot == 0) return m.gate[0];
    const e = s.buildings.get(lot) orelse return -1;
    const data = s.catalog.?.data();
    const b = e.definition(data);
    const place = site.access(m, b, e.site);
    const first = if (place >= 0) place else @as(i32, @intCast(m.index(e.site.x, e.site.z)));
    return walk.access(m, first, 8);
}

fn base(s: *const Simulation, p: posts.Post) i32 {
    const m = &park.world.get().map;
    const e = s.buildings.get(p.lot).?;
    const b = e.definition(s.catalog.?.data());
    switch (p.role) {
        .tour => return if (s.ops.station(p.lot)) |station| station.route[0] else -1,
        .bus => return site.roadAccess(m, b, e.site),
        .medic, .security => {
            const curb = site.roadAccess(m, b, e.site);
            return if (curb >= 0) curb else door(s, p.lot);
        },
        .gardener => return site.access(m, b, e.site),
        .manager, .paleontologist => return @import("staff_paths.zig").entrance(s, e),
        .helicopter => return @import("dispatch_air.zig").base(s, p.lot),
        .ranger, .maintenance => {
            if (@import("../vehicles/vehicle_garage.zig").forPost(s, p)) |bay| return bay.approach(m);
            const road = site.roadAccess(m, b, e.site);
            if (road >= 0) return road;
            return site.access(m, b, e.site);
        },
        else => return door(s, p.lot),
    }
}

pub fn parkAt(s: *Simulation, d: *records.Duty, e: *entities.Entity) void {
    if (d.post.role == .helicopter) {
        walk.place(e, @import("dispatch_air.zig").pad(s, d.post.lot));
        e.visible = true;
        d.motor.yaw = std.math.pi;
        return;
    }
    if (@import("../vehicles/vehicle_garage.zig").forPost(s, d.post)) |bay| {
        walk.place(e, bay.spot);
        e.visible = true;
        d.motor.yaw = bay.heading;
        return;
    }
    const m = &park.world.get().map;
    if (d.base >= 0) {
        const at = if (d.post.role == .tour) motor.trackPoint(m, d.base) orelse walk.center(m, d.base) else walk.center(m, d.base);
        walk.place(e, at);
    } else walk.halt(e);
    e.visible = d.base >= 0 and (d.person.kind == .staff or d.post.role == .tour);
}

pub fn number(post: posts.Post, shift: u8) u32 {
    return @truncate(post.key() * 2 + shift);
}

/// A commuter keeps the uniform of the post encoded in the roster number.
/// The low bit identifies the shift, the next byte the position at the lot.
pub fn uniformRole(s: *const Simulation, e: *const entities.Entity) entities.Role {
    if (e.role != .commuter) return e.role;
    const actor = s.ops.at(e.number >> 9, @truncate(e.number >> 1)) orelse return .commuter;
    return actor.duty.post.role;
}

fn hire(s: *Simulation, p: posts.Post, at: i32) !records.Actor {
    const day = @import("../economy/economy.zig").dayTicks(s.catalog.?.data());
    const shift = p.shiftAt(s.time.tick, day);
    const reg = &s.population.?.registry;
    const h = try reg.create(p.kind(), .{
        .number = number(p, shift),
        .role = p.role,
        .half_width = if (p.kind() == .vehicle) motor.halfWidth(p.role) else 0,
    });
    var d = records.Duty{
        .post = p,
        .person = h,
        .base = at,
        .shift = shift,
        .next_shift = p.nextChange(s.time.tick, day),
        .version = s.input.graph_version,
        .until = s.time.tick + (p.slot * 7),
    };
    const adviser = @import("staff_adviser.zig");
    if (adviser.role(p.role) != null) adviser.start(&d, s.time.tick);
    parkAt(s, &d, reg.get(h).?);
    return .{ .duty = d };
}

fn dismiss(s: *Simulation, actor: *records.Actor) void {
    const d = &actor.duty;
    const reg = &s.population.?.registry;
    if (d.change) |c| {
        for (s.ops.rides.items, 0..) |trip, i| {
            if (trip.commuter != null and trip.commuter.?.eql(c.person)) {
                if (trip.carrier) |h| {
                    if (s.ops.find(h)) |driver| {
                        driver.duty.seats -|= 1;
                        driver.cabin.release(c.person);
                    }
                }
                _ = s.ops.rides.orderedRemove(i);
                break;
            }
        }
        _ = reg.remove(c.person);
    }
    if (s.ops.request(d.job.order)) |o| o.worker = null;
    _ = reg.remove(d.person);
    s.ops.stats.dismissed += 1;
    s.events.emit(.{ .kind = .dismissed, .tick = s.time.tick, .subject = d.person, .value = d.post.lot, .detail = @tagName(d.post.role) });
    actor.deinit(s.allocator);
}

/// Staff.lost. Retire the actual handle, including its shift and any
/// outstanding job. The ordinary staffing reconciliation then moves the
/// vacancy to the last funded slot, which may be a different building
/// or a security cart. No surviving seat or job gets the old handle.
pub fn loss(s: *Simulation, person: entities.Handle) !bool {
    const office = &s.ops;
    for (office.actors.items, 0..) |*actor, i| {
        const d = &actor.duty;
        if (!d.person.eql(person)) continue;
        switch (d.post.role) {
            .cleaner, .gardener, .surveyor, .guard => {},
            else => return false,
        }
        const job = d.post.job orelse return false;
        const post = d.post;
        var vacancies = office.vacancies;
        vacancies.getPtr(job).* += 1;
        const wanted = try required(s, vacancies);
        defer s.allocator.free(wanted);
        try @import("dispatch.zig").charge(s, s.catalog.?.data().settings.death_compensation, true);
        office.vacancies = vacancies;
        office.built_for = null;
        dismiss(s, actor);

        // A vacancy can trim a later post. Transfer that worker instead
        // of dismissing a second person and inventing a new hire. Keep
        // their trip, assignment and relief worker on the same handles.
        // A security cart cannot become a pedestrian this way.
        var trim = i;
        if (active(wanted, post.key())) {
            for (office.actors.items, 0..) |*other, j| {
                if (j == i or other.duty.post.role != post.role or active(wanted, other.duty.key())) continue;
                actor.* = other.*;
                d.post = post;
                const reg = &s.population.?.registry;
                reg.get(d.person).?.number = number(post, d.shift);
                if (d.change) |relief| reg.get(relief.person).?.number = number(post, d.shift ^ 1);
                trim = j;
                break;
            }
        }
        _ = office.actors.orderedRemove(trim);
        try reconcile(s, wanted);
        s.events.emit(.{ .kind = .death, .tick = s.time.tick, .subject = person, .detail = "helicopter" });
        return true;
    }
    return false;
}

fn transport(s: *Simulation, wanted: []const posts.Post) !void {
    const a = s.allocator;
    const m = &park.world.get().map;
    const data = s.catalog.?.data();
    const office = &s.ops;
    var depots: std.ArrayList(u32) = .empty;
    defer depots.deinit(a);
    office.clearStations(a);
    for (wanted) |p| switch (p.role) {
        .bus => try depots.append(a, p.lot),
        .tour => {
            const e = s.buildings.get(p.lot).?;
            const at = site.trackAccess(m, e.definition(data), e.site);
            if (at < 0) continue;
            const route = try routes.route(a, m, at);
            if (route.len == 0) {
                a.free(route);
                continue;
            }
            errdefer a.free(route);
            try office.stations.append(a, .{ .lot = p.lot, .access = at, .route = route });
        },
        else => {},
    };
    const net = try Network.init(a, m, data, s.buildings.rows.items, s.time.tick, depots.items);
    s.network.deinit(a);
    s.network = net;
    office.routes_for = s.input.graph_version;
}

/// Loading restores manifests and current travel legs, leaving the walking
/// graph, line tables and safari tracks cold. A paused inspection can derive
/// those tables directly from existing posts without moving people, filling
/// any vacancies, touching payroll or advancing a single tick.
pub fn ensureRoutes(s: *Simulation) !void {
    const office = &s.ops;
    if (s.catalog == null or office.routes_for == s.input.graph_version) return;
    const current = try s.allocator.alloc(posts.Post, office.actors.items.len);
    defer s.allocator.free(current);
    for (current, office.actors.items) |*post, *a| post.* = a.duty.post;
    try transport(s, current);
}

fn reserve(s: *Simulation, wanted: []const posts.Post) !void {
    const office = &s.ops;
    office.reserved_rooms = try s.allocator.realloc(office.reserved_rooms, s.buildings.rows.items.len);
    @memset(office.reserved_rooms, 0);
    const data = s.catalog.?.data();
    for (wanted) |p| {
        if (p.home == 0) continue;
        const at = s.buildings.index(p.home).?;
        if (s.buildings.rows.items[at].definition(data).kind == .resort) office.reserved_rooms[at] += 1;
    }
    for (office.reserved_rooms) |*value| value.* = (value.* + 1) / 2;
    office.guest_rooms = s.visits.rooms();
}

/// Sync at tick boundaries. Transfer the existing worker's route, current
/// assignment and shift whenever the same position survives a rebuild.
pub fn synchronize(s: *Simulation) !void {
    const office = &s.ops;
    const a = s.allocator;
    if (office.built_for == s.input.graph_version and office.guest_rooms == s.visits.rooms()) return;
    const wanted = try required(s, office.vacancies);
    defer a.free(wanted);
    try reconcile(s, wanted);
}

fn reconcile(s: *Simulation, wanted: []const posts.Post) !void {
    const a = s.allocator;
    const office = &s.ops;
    if (office.built_for != s.input.graph_version) try transport(s, wanted);
    try reserve(s, wanted);
    var next: std.ArrayList(records.Actor) = .empty;
    errdefer next.deinit(a);
    try next.ensureTotalCapacity(a, wanted.len);
    // Remember newly allocated handles only until the last fallible spawn.
    var hired: std.ArrayList(records.Handle) = .empty;
    defer hired.deinit(a);
    try hired.ensureTotalCapacity(a, wanted.len);
    const reg = &s.population.?.registry;
    errdefer for (hired.items) |h| {
        _ = reg.remove(h);
    };
    for (wanted) |p| {
        const at = base(s, p);
        if (office.at(p.lot, p.slot)) |actor| {
            var existing = actor.*;
            existing.duty.post = p;
            existing.duty.base = at;
            next.appendAssumeCapacity(existing);
        } else {
            const actor = try hire(s, p, at);
            hired.appendAssumeCapacity(actor.duty.person);
            next.appendAssumeCapacity(actor);
        }
    }
    // Remove the old actors before copying surviving seats. An off-duty
    // rider may have disappeared with the position.
    for (office.actors.items) |*old| {
        if (!active(wanted, old.duty.key())) dismiss(s, old);
    }
    for (next.items) |*worker| {
        const d = &worker.duty;
        if (office.at(d.post.lot, d.post.slot)) |old| {
            d.seats = old.duty.seats;
            worker.cabin = old.cabin;
            if (old.duty.base != d.base and d.phase == .idle and !@import("../vehicles/vehicle_manual.zig").active(s, d.person)) parkAt(s, d, reg.get(d.person).?);
        } else {
            office.stats.hired += 1;
            s.events.emit(.{ .kind = .hired, .tick = s.time.tick, .subject = d.person, .value = d.post.lot, .detail = @tagName(d.post.role) });
        }
    }
    office.actors.deinit(a);
    office.actors = next;
    // The roster now owns the allocation and all newly created handles.
    next = .empty;
    hired.clearRetainingCapacity();
    try @import("../visitors/services.zig").refresh(s);
    office.built_for = s.input.graph_version;
    try s.population.?.traffic(&s.visitors);
}
