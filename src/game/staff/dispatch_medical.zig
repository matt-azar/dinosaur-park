//! Medical.report snapshots the witnesses at the moment of collapse. They
//! can leave, move or be replaced before the response is known. A walking
//! patient's party also owns a route independent of the clinic's buggy.
const std = @import("std");
const park = @import("park");
const records = @import("operation_records.zig");
const walk = @import("staff_walk.zig");
const travel = @import("../vehicles/vehicle_travel.zig");
const people = @import("../visitors/visitor_people.zig");
const codec = @import("../visitors/visitor_codec.zig");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Party = @import("../visitors/visitor_records.zig").Party;
const Handle = records.Handle;
const Entity = @import("../simulation/entities.zig").Entity;
const Order = records.Order;
const Allocator = std.mem.Allocator;
const HZ = @import("../../integration/clock.zig").HZ;

pub const Cause = enum {
    dispatch, // an explicit call for patient transport
    faint,
    fall,
    allergy,
    asthma,
    heart,
    panic,
    fright_fall,
    mauled,

    pub fn critical(self: Cause) bool {
        return self == .heart or self == .mauled or self == .dispatch;
    }
    pub fn limit(self: Cause) u64 {
        return if (self.critical()) 90 * HZ else 150 * HZ;
    }
};

const Visit = struct {
    id: u32,
    cause: Cause,
    clinic: u32 = 0, // only the party walking in reserves this door
    version: u64 = 0,
    treated_at: u64 = 0,
    on_foot: bool = false,
};

pub const Case = struct {
    visit: Visit,
    witnesses: std.ArrayList(Handle) = .empty,
    path: walk.Path = .{},

    fn deinit(self: *Case, a: Allocator) void {
        self.witnesses.deinit(a);
        self.path.deinit(a);
    }
};

pub const Cases = struct {
    rows: std.ArrayList(Case) = .empty,

    pub fn deinit(self: *Cases, a: Allocator) void {
        for (self.rows.items) |*case| case.deinit(a);
        self.rows.deinit(a);
    }

    pub fn get(self: *const Cases, id: u32) ?*Case {
        for (self.rows.items) |*case| if (case.visit.id == id) return case;
        return null;
    }

    fn remove(self: *Cases, a: Allocator, id: u32) void {
        for (self.rows.items, 0..) |*case, i| {
            if (case.visit.id != id) continue;
            case.deinit(a);
            _ = self.rows.orderedRemove(i);
            return;
        }
    }

    pub fn write(self: *const Cases, w: *std.Io.Writer) !void {
        if (self.rows.items.len == 0) return;
        try w.writeAll("AID1");
        try w.writeInt(u32, @intCast(self.rows.items.len), .little);
        for (self.rows.items) |*case| {
            try codec.put(w, case.visit);
            try case.path.write(w);
            try w.writeInt(u32, @intCast(case.witnesses.items.len), .little);
            for (case.witnesses.items) |h| try codec.put(w, h);
        }
    }

    pub fn read(self: *Cases, a: Allocator, r: *std.Io.Reader, version: u64) !void {
        const count = try r.takeInt(u32, .little);
        if (count == 0 or count > records.max_orders) return error.InvalidDispatch;
        try self.rows.ensureTotalCapacity(a, count);
        var previous: u32 = 0;
        for (0..count) |_| {
            const meta = try codec.take(Visit, r);
            if (meta.id <= previous or meta.version > version or
                (meta.clinic != 0 and (meta.cause.critical() or meta.on_foot)) or
                (meta.clinic == 0 and meta.treated_at != 0)) return error.InvalidDispatch;
            previous = meta.id;
            var case = Case{ .visit = meta };
            errdefer case.deinit(a);
            case.path = try walk.Path.read(a, r, &park.world.get().map);
            if ((meta.clinic == 0 or meta.treated_at != 0) and !case.path.done()) return error.InvalidDispatch;
            const n = try r.takeInt(u32, .little);
            if (n > @import("../visitors/visitor_records.zig").max_guests) return error.InvalidDispatch;
            try case.witnesses.ensureTotalCapacity(a, n);
            for (0..n) |_| {
                const h = try codec.take(Handle, r);
                if (h.kind != .guest or h.generation == 0 or h.index >= @import("../visitors/visitor_records.zig").max_guests) return error.InvalidDispatch;
                case.witnesses.appendAssumeCapacity(h);
            }
            self.rows.appendAssumeCapacity(case);
        }
    }
};

// A group approaching or waiting at the bus stop is still on foot.
// An occupied vehicle or a party already under care owns its passengers.
pub fn reachable(s: *const Simulation, p: *const Party) bool {
    return switch (p.phase) {
        .leaving, .stranded, .walking, .choosing, .queuing => true,
        .transit => for (s.ops.rides.items) |ride| {
            if (ride.party == p.id) break ride.carrier == null;
        } else false,
        else => false,
    };
}

pub fn interruptTrip(s: *Simulation, p: *const Party) void {
    if (p.phase != .transit) return;
    for (s.ops.rides.items, 0..) |ride, i| {
        if (ride.party != p.id) continue;
        std.debug.assert(ride.carrier == null);
        _ = s.ops.rides.orderedRemove(i);
        return;
    }
}

fn lost(s: *Simulation, p: *Party, subject: Handle, cause: []const u8) !void {
    // Game.visitor_killed. The family retains its purse and a surviving
    // follower becomes the new leader. Never reuse a saved slot as proof
    // that the guest is still the same person.
    try @import("dispatch.zig").charge(s, s.catalog.?.data().settings.death_compensation, true);
    interruptTrip(s, p);
    p.through = @max(p.joined + 1, s.time.tick);
    people.incident(s, subject, .death);
    people.rate(s, p);
    @import("../visitors/visitor_service.zig").idle(s, p, HZ);
    if (!try s.population.?.remove(&s.visitors, subject)) return error.MissingGuest;
    people.detached(s, subject);
    s.ops.services.totals.lost += 1;
    s.events.emit(.{ .kind = .death, .tick = s.time.tick, .subject = subject, .detail = cause });
}

pub fn fatality(s: *Simulation, subject: Handle) !bool {
    return fatalityAs(s, subject, "mauled");
}

pub fn fatalityAs(s: *Simulation, subject: Handle, comptime cause: []const u8) !bool {
    if (subject.kind != .guest or !s.population.?.registry.contains(subject)) return false;
    for (s.visits.parties.items) |*p| {
        if (p.idAt(subject) == null or !reachable(s, p)) continue;
        try lost(s, p, subject, cause);
        s.ops.stats.cases += 1;
        return true;
    }
    return false;
}

pub fn open(s: *Simulation, id: u32, h: Handle, cause: Cause) !void {
    const reg = &s.population.?.registry;
    const guest = reg.get(h).?;
    var case = Case{ .visit = .{ .id = id, .cause = cause } };
    errdefer case.deinit(s.allocator);
    for (s.visits.parties.items) |*p| {
        for (p.people()) |other| {
            if (other.handle.eql(h)) continue;
            const e = reg.get(other.handle) orelse continue;
            if (!e.visible) continue;
            if (separationSquared(e, .{ .x = guest.x, .y = guest.y, .z = guest.z }) < 20 * 20) try case.witnesses.append(s.allocator, other.handle);
        }
    }
    try s.ops.cases.rows.append(s.allocator, case);
    people.incident(s, h, if (cause == .mauled) .mauled else .ill);
}

pub fn emergency(s: *Simulation, h: Handle, cause: Cause) !bool {
    const id = @import("operations.zig").requestAs(s, .{ .task = .medical, .subject = h }, cause) catch |err| switch (err) {
        error.PatientUnavailable, error.AlreadyDispatched, error.StaleHandle, error.InvalidDispatch, error.DispatchLimit => return false,
        else => return err,
    };
    s.events.emit(.{ .kind = .urgent, .tick = s.time.tick, .subject = h, .value = id, .detail = "medical" });
    return true;
}

fn riskFactor(age: @import("../economy/prices.zig").Age, hot: bool, energy: f64, thirst: f64) f64 {
    var risk: f64 = switch (age) {
        .senior => 2.5,
        .adult => 1,
        .child => 0.6,
    };
    if (hot) risk *= 1.5;
    if (energy < 0.15) risk *= 2;
    if (thirst > 0.85) risk *= 2;
    return risk;
}

test "staff response: illness risk scales with age, clear afternoon heat, exhaustion and thirst" {
    const t = std.testing;
    const rate: f64 = 1;
    try t.expectEqual(rate, riskFactor(.adult, false, 0.15, 0.85));
    try t.expectApproxEqAbs(0.6 * rate, riskFactor(.child, false, 1, 0), 1e-15);
    try t.expectApproxEqAbs(2.5 * rate, riskFactor(.senior, false, 1, 0), 1e-15);
    try t.expectApproxEqAbs(1.5 * rate, riskFactor(.adult, true, 1, 0), 1e-15);
    try t.expectEqual(2 * rate, riskFactor(.adult, false, 0.1499, 0.85));
    try t.expectEqual(2 * rate, riskFactor(.adult, false, 0.15, 0.8501));
    try t.expectApproxEqAbs(15 * rate, riskFactor(.senior, true, 0.01, 1), 1e-15);
}

// Visitor._roll_emergency. One independent decision per guest and second.
// A child has lower risk. Heat, fatigue and thirst each add to the risk.
pub fn monitor(s: *Simulation) !void {
    const data = s.catalog.?.data();
    const day = @import("../economy/economy.zig").dayTicks(data);
    const now = s.time.tick % day;
    const hot = s.forecast != null and s.forecast.?.kind == .clear and now * 100 > day * 35 and now * 100 < day * 70;
    for (s.visits.parties.items) |*p| {
        if (!reachable(s, p)) continue;
        for (p.people()) |member| {
            const row = member.row(&s.visitors);
            if (@import("../wildlife/wild_incidents.zig").frightDue(s, member.handle.index) != null) continue;
            const thirsty = row[park.guests.THIRST] > 0.85;
            const risk = riskFactor(member.age, hot, row[park.guests.ENERGY], row[park.guests.THIRST]);
            var draw = park.world.get().random(member.handle.index, 0x656d657267);
            // Medical.base_rate uses a measured mean multiplier of 1.2 to
            // produce one ordinary emergency per thousand guest-days.
            if (draw.float() >= risk / (1200 * data.settings.day_length)) continue;
            var kinds = [_]Cause{ .fall, .allergy, .asthma, .faint, .faint, .heart, .fall };
            var n: usize = if (hot or thirsty) 5 else 3;
            if (member.age == .senior or (member.age == .adult and draw.float() < 0.15)) {
                kinds[n] = .heart;
                n += 1;
                if (member.age == .senior) {
                    kinds[n] = .fall;
                    n += 1;
                }
            }
            if (try emergency(s, member.handle, kinds[@intCast(draw.below(n))])) break;
        }
    }
}

pub fn critical(s: *const Simulation, o: *const Order) bool {
    return s.ops.cases.get(o.id).?.visit.cause.critical();
}

// Medical.report and _dispatch compare world positions. A steep bank or
// a helicopter flying overhead can be much farther away than on the map.
pub fn separationSquared(e: *const Entity, at: park.map.Point) f64 {
    const dx = e.x - at.x;
    const dy = e.y - at.y;
    const dz = e.z - at.z;
    return dx * dx + dy * dy + dz * dz;
}

// Map advisers also use the horizontal footprint for ordinary services.
pub fn distanceSquared(s: *const Simulation, lot: @import("../buildings/building_records.zig").Entry, x: f64, z: f64) f64 {
    const size = lot.size(s.catalog.?.data());
    const cell = park.world.get().map.cellSize();
    const dx = @as(f64, @floatFromInt(2 * lot.site.x + size[0])) * 0.5 * cell - x;
    const dz = @as(f64, @floatFromInt(2 * lot.site.z + size[1])) * 0.5 * cell - z;
    return dx * dx + dz * dz;
}

pub fn clinicDistanceSquared(s: *const Simulation, lot: @import("../buildings/building_records.zig").Entry, at: park.map.Point) f64 {
    const dy = park.world.get().map.cornerHeight(lot.site.x, lot.site.z) - at.y;
    return distanceSquared(s, lot, at.x, at.z) + dy * dy;
}

fn walkIn(s: *Simulation, p: *Party, case: *Case, subject: Handle) !bool {
    const m = &park.world.get().map;
    const at = people.cell(s, p);
    if (at < 0) return false;
    const here = s.population.?.registry.get(subject) orelse return false;
    const graph = &s.visits.graph;
    const data = s.catalog.?.data();
    for (s.buildings.rows.items) |lot| {
        const b = lot.definition(data);
        if (b.kind != .clinic or lot.broken or lot.ready > s.time.tick) continue;
        if (clinicDistanceSquared(s, lot, .{ .x = here.x, .y = here.y, .z = here.z }) >= 36 * 36) continue;
        const door = @import("../buildings/building_site.zig").access(m, b, lot.site);
        if (door < 0) continue;
        graph.search(at, .guest);
        const path = graph.path(door) orelse continue;
        try case.path.set(s.allocator, path);
        case.visit.clinic = lot.id;
        case.visit.version = s.input.graph_version;
        p.goal = .{ .cell = door, .lot = lot.id, .service = .first_aid };
        s.events.emit(.{ .kind = .dispatched, .tick = s.time.tick, .subject = p.leader(), .value = case.visit.id, .detail = "walk_in" });
        return true;
    }
    return false;
}

// null means dispatch should keep looking for transport. A party walking
// together needs no buggy. Arrival stops the clock while the clinic works.
pub fn walking(s: *Simulation, o: *Order) !?bool {
    const case = s.ops.cases.get(o.id) orelse return error.InvalidDispatch;
    const visit = &case.visit;
    if (visit.cause.critical() or o.worker != null) return null;
    if (visit.treated_at != 0) return s.time.tick >= visit.treated_at;
    const p = s.visits.party(o.party) orelse return error.InvalidDispatch;
    if (visit.version != s.input.graph_version) {
        case.path.finish();
        visit.clinic = 0;
        visit.version = s.input.graph_version;
    }
    if (visit.clinic == 0) {
        if (s.time.tick != o.opened + 1 and s.time.tick % HZ != 0) return null;
        if (!try walkIn(s, p, case, o.work.subject.?)) return null;
    }
    const m = &park.world.get().map;
    const e = s.population.?.registry.get(p.leader()).?;
    const arrived = case.path.advance(m, e, 1);
    travel.place(s, p, .{ .x = e.x, .y = e.y, .z = e.z }, null);
    o.work.cell = walk.cell(m, e);
    if (arrived) {
        visit.treated_at = s.time.tick + 15 * HZ;
        o.helped = true;
        people.mode(s, p, park.guests.S_USE, 15, true);
    }
    return false;
}

pub fn release(s: *Simulation, o: *Order, success: bool) !void {
    const p = s.visits.party(o.party) orelse return error.InvalidDispatch;
    const case = s.ops.cases.get(o.id) orelse return error.InvalidDispatch;
    const subject = o.work.subject.?;
    const m = &park.world.get().map;
    const airborne = if (o.worker) |h| s.ops.find(h).?.duty.post.role == .helicopter else false;
    // If a route breaks mid-trip leave the party on a real guest path.
    if (s.population.?.registry.get(p.leader()).?.vehicle != null) {
        const near = walk.access(m, people.cell(s, p), 8);
        const fallback = if (m.gate[0] >= 0) m.gate[0] else p.entrance;
        travel.place(s, p, walk.center(m, if (near >= 0) near else fallback), null);
    }
    for (case.witnesses.items) |h| people.incident(s, h, if (success) .treated else .no_help);
    const totals = &s.ops.services.totals;
    const death = !success and case.visit.cause == .mauled;
    if (success) {
        if (airborne) totals.flown += 1 else if (case.visit.clinic != 0) totals.walked += 1 else if (case.visit.on_foot or !case.visit.cause.critical()) totals.onsite += 1;
        s.events.emit(.{ .kind = .rescued, .tick = s.time.tick, .subject = subject, .value = o.id, .detail = if (airborne) "air" else if (case.visit.clinic != 0) "walk_in" else if (case.visit.on_foot) "on_foot" else "medic" });
        people.incident(s, subject, .treated);
    } else if (!death) {
        people.incident(s, subject, .no_help);
        totals.evacuated += 1;
    }
    for (p.people()) |*member| {
        const row = member.row(&s.visitors);
        if (success) {
            member.mood.service(.first_aid);
            row[park.guests.ENERGY] = 1;
            row[park.guests.THIRST] = 0;
        } else member.mood.refuse(.first_aid);
    }
    if (death) {
        try lost(s, p, subject, "mauled");
    } else {
        if (!success or airborne or (case.visit.cause.critical() and !case.visit.on_foot)) p.through = @max(p.joined + 1, s.time.tick);
        @import("../visitors/visitor_service.zig").idle(s, p, HZ);
    }
    s.ops.cases.remove(s.allocator, o.id);
}
