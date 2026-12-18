//! Boarding a bus, safari or balloon must preserve the people and
//! reservations already aboard, including during a save or a map edit.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const entities = @import("../simulation/entities.zig");
const names = @import("../simulation/people_names.zig");
const fixture = @import("../staff/operation_test.zig");
const ops = @import("../staff/operations.zig");
const station = @import("../staff/dispatch_air.zig");
const manual = @import("../vehicles/vehicle_manual.zig");
const walk = @import("../../presentation/walk.zig");
const owner = @import("owner.zig");
const ride = @import("owner_ride.zig");
const drive = @import("drive_test.zig");
const close = drive.close;
const has = drive.has;
const put = drive.put;

test "drive parity balloon shares the family flight, stays outside the fabric and returns the owner on foot" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    _ = try fixture.firstCouple(s);
    const rides = @import("../visitors/attractions.zig");
    const service = @import("../visitors/visitor_service.zig");
    const prep = @import("../visitors/visitor_decisions.zig");
    try prep.prepare(s);
    const i = s.buildings.index(14).?;
    const door = s.visits.loads.items[i].door;
    const family = &s.visits.parties.items[0];
    family.goal = .{ .service = .view, .lot = 14, .cell = door };
    const purse = family.purse;
    try service.arrived(s, family);
    try prep.prepare(s);
    try service.serve(s, family, 0);
    try t.expectEqual(.riding, family.phase);
    try t.expectEqual(120, purse - family.purse);
    const end = family.due - 75;
    try t.expectEqual(s.time.tick + 120, s.buildings.get(14).?.flight.?.start);
    const from = @import("../staff/staff_walk.zig").center(&park.world.get().map, door);
    const to = station.pad(s, 14);
    try owner.place(s, from.x, from.z, std.math.atan2(to.x - from.x, to.z - from.z));
    const pad = rides.balloonPosition(s, 14).?;
    try s.submit(.{ .owner = .use });
    try t.expectEqual(.balloon, s.owner.mode);
    try t.expectEqual(end, s.buildings.get(14).?.flight.?.end);
    const takeoff = s.buildings.get(14).?.flight.?.start;
    try t.expectEqual(s.time.tick + 45, takeoff);
    try t.expectEqual(end, family.due);
    for (family.people()) |person| try close(@as(f64, @floatFromInt(end - s.time.tick)) / 15, person.row(&s.visitors)[park.guests.WAIT]);
    try close(pad[0] - 0.5, s.owner.x);
    try close(pad[1] + 1.77, s.owner.y + s.owner.eye());
    try close(pad[2] + 0.59, s.owner.z);
    try close(0, s.owner.yaw);
    try close(-0.20, s.owner.pitch);
    while (s.time.tick < takeoff + 380) try s.step();
    try t.expect(!rides.canBoard(s, 14));
    try t.expect(s.owner.y > pad[1] + 25);
    try t.expectError(error.WaitUntilLanding, s.submit(.{ .owner = .use }));
    try t.expectEqual(.balloon, s.owner.mode);
    const save = try s.checkpoint(t.allocator);
    defer t.allocator.free(save);
    try fixture.resumePark(s, save);
    try t.expectEqual(.balloon, s.owner.mode);
    try t.expectEqual(end, s.buildings.get(14).?.flight.?.end);
    var control = walk.Controls{};
    var camera = @import("../../presentation/rendering/camera.zig").Orbit{ .target = @splat(0), .distance = 25, .extent = 256 };
    for ([_]f32{ 2, 4.6, 11 }) |width| {
        control.width = width;
        for ([_]f64{ -1.47, -0.90, -0.30, 0 }) |pitch| {
            s.owner.first = false;
            s.owner.pitch = pitch;
            control.orient(s, &camera);
            try t.expect(camera.pitch <= 0.56 and camera.distance >= 5.4);
            s.owner.first = true;
            control.orient(s, &camera);
            try close(0, camera.distance);
            try close(-pitch, camera.pitch);
        }
    }
    try s.submit(.{ .owner = .map });
    try t.expectEqual(.map, s.owner.mode);
    try t.expect(s.owner.vehicle == null);
    try t.expect(s.buildings.get(14).?.flight != null);
    try t.expect(s.owner.y < pad[1] + 4);
    while (s.time.tick < end + 2) try s.step();
    try t.expectEqual(.map, s.owner.mode);
    try t.expectEqual(pad, rides.balloonPosition(s, 14).?);
    try t.expect(s.visits.parties.items[0].phase != .riding);
}

test "drive parity detached mechanics and security answer by name without abandoning the parked vehicle" {
    const interaction = @import("interaction.zig");
    for ([_]bool{ false, true }) |security| {
        var f = try fixture.Park.init();
        defer f.deinit();
        const s = &f.s;
        const id = try ops.request(s, .{ .task = if (security) .security else .repair, .lot = if (security) 12 else 6 });
        while (s.time.tick < 1700 and s.ops.request(id).?.worker == null) try s.step();
        const h = s.ops.request(id).?.worker orelse return error.Unassigned;
        const role = s.ops.find(h).?.duty.post.role;
        try t.expectEqual(if (security) entities.Role.security else .maintenance, role);
        while (s.time.tick < 2100 and !s.ops.find(h).?.crew.onFoot()) try s.step();
        const person = s.ops.find(h).?.crew;
        errdefer std.debug.print("Detached {s} stage {s} tick={d}\n", .{ @tagName(role), @tagName(person.stage), s.time.tick });
        try t.expectEqual(.walking, person.stage);
        try t.expect(!manual.canTake(s, h));
        try t.expectError(error.VehicleUnavailable, s.submit(.{ .owner = .{ .take = h } }));
        for (0..12) |_| try s.step();
        const step = s.ops.find(h).?.crew;
        try owner.place(s, step.x, step.z, 0);
        const talk = interaction.target(s) orelse return error.NoTalkPrompt;
        try t.expectEqual(.worker, talk.kind);
        try t.expect(talk.h.?.eql(h));
        var line: [168]u8 = undefined;
        const words = talk.promptKeys(&line, "J", "V");
        try has(words, "J");
        try has(words, names.staff(s, h).?.first);
        try has(words, names.staff(s, h).?.last);
        try s.submit(.{ .owner = .use });
        try t.expect(s.owner.boosted(h, s.time.tick));
        try s.submit(.{ .owner = .map });
        while (s.time.tick < 3900 and s.ops.find(h).?.duty.phase != .idle) try s.step();
        try t.expectEqual(.idle, s.ops.find(h).?.duty.phase);
        try t.expect(s.ops.request(id) == null);
        try t.expect(manual.canTake(s, h));
        try ops.validate(s);
    }
}

test "drive parity a stop without service refuses a wait and a waiting owner can leave before demolition" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const stop = s.network.stop(33).?;
    const from = @import("../staff/staff_walk.zig").center(&park.world.get().map, stop.walk);
    const to = station.pad(s, 33);
    try owner.place(s, from.x, from.z, std.math.atan2(to.x - from.x, to.z - from.z));
    try s.submit(.{ .owner = .use });
    try t.expectEqual(33, s.owner.lot);
    try s.submit(.{ .staff = .{ .role = .bus_depot, .count = 0 } });
    try s.step();
    try t.expectEqual(0, s.owner.lot);
    try t.expectError(error.NoBusService, s.submit(.{ .owner = .use }));
    try t.expect(s.owner.vehicle == null);
    try s.submit(.{ .owner = .map });
    try s.submit(.{ .demolish = 33 });
    try s.step();
    try t.expect(s.network.stop(33) == null);
    try ops.validate(s);
}

// Fill the same entrance during a single arrival interval. The normal
// market still draws the party sizes, members, budgets and names.
fn rush(s: *Sim) !void {
    s.visits.forecast.?.cap = 40;
    s.visits.forecast.?.tick = s.time.tick;
    s.visits.stats.credit = 40;
    try @import("../visitors/visitor_people.zig").arrivals(s);
}

test "drive parity safari keeps families together and refuses early exits at the station boundary" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    _ = try fixture.firstCouple(s);
    try rush(s);
    const lot = s.ops.stations.items[0].lot;
    const jeep = s.ops.at(lot, 0).?.duty.person;
    try s.submit(.{ .owner = .{ .take = jeep } });
    try @import("../visitors/visitor_decisions.zig").prepare(s);
    const door = s.visits.loads.items[s.buildings.index(lot).?].door;
    const dest = @import("../staff/staff_walk.zig").center(&park.world.get().map, door);
    var queued: u32 = 0;
    for (s.visits.parties.items) |*party| {
        party.goal = .{ .service = .tour, .lot = lot, .cell = door };
        try @import("../visitors/visitor_service.zig").arrived(s, party);
        queued += party.size;
        if (queued > 6) break;
    }
    try t.expect(queued > 6);
    try manual.work(s, jeep);
    const count = s.ops.find(jeep).?.duty.seats;
    try t.expect(count > 0 and count <= 6);
    var loaded: u32 = 0;
    for (s.visits.parties.items) |*party| {
        if (party.phase == .queuing) {
            try t.expect(loaded + party.size > 6);
            break;
        }
        if (party.phase != .riding) continue;
        for (party.people()) |person| {
            try t.expect(s.population.?.registry.read(person.handle).?.vehicle.?.eql(jeep));
        }
        loaded += party.size;
    }
    try t.expectEqual(count, loaded);
    const e = s.population.?.registry.get(jeep).?;
    const here = @import("../staff/staff_walk.zig").center(&park.world.get().map, s.ops.station(lot).?.access);
    put(e, here.x, here.z + 9.01);
    try t.expectError(error.NoWorkHere, manual.work(s, jeep));
    try t.expectEqual(count, s.ops.find(jeep).?.duty.seats);
    put(e, here.x, here.z + 9);
    s.owner.velocity = 1;
    try t.expectError(error.NoWorkHere, manual.work(s, jeep));
    s.owner.velocity = 0;
    try manual.work(s, jeep);
    try t.expectEqual(1, s.ops.stats.tours);
    try t.expectEqual(count, s.ops.stats.safari_guests);
    const guest = s.population.?.registry.read(s.visits.parties.items[0].leader()).?;
    try t.expect(guest.vehicle == null);
    try close(dest.x, guest.x);
    try close(dest.z, guest.z);
    try ops.validate(s);
}

test "drive parity full bus seats a commuter with whole parties and reports the nearest requested stop" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const mark = @import("../staff/staff_walk.zig");
    const doors = @import("../vehicles/bus_doors.zig");
    const via = s.buildings.next_id;
    try s.submit(.{ .build = .{ .type = "bus_stop", .x = 79, .z = 16, .rotation = 1 } });
    try s.submit(.{ .staff = .{ .role = .bus_depot, .count = 1 } });
    const first = try fixture.firstCouple(s);
    try rush(s);
    while (s.time.tick < 1600 and s.network.stop(via) == null) try s.step();
    try t.expect(s.network.stop(via) != null);
    const group = try fixture.waitingGroup(s, 0, 32, via);
    const employee = try fixture.queueRelief(s, s.ops.inTransit(group).?.*);
    var seats: u16 = 3;
    for (s.visits.parties.items[1..], 1..) |p, i| {
        if (seats + p.size > doors.capacity) continue;
        _ = try fixture.waitingGroup(s, i, 32, 33);
        seats += p.size;
        if (seats == doors.capacity) break;
    }
    try t.expectEqual(doors.capacity, seats);
    const m = &park.world.get().map;
    const a = s.ops.at(31, 0).?;
    const h = a.duty.person;
    const bus = s.population.?.registry.get(h).?;
    var departure = mark.center(m, s.network.stop(32).?.road);
    departure.x += 1;
    mark.place(bus, departure);
    a.duty.motor.yaw = 0;
    a.duty.motor.oriented = true;
    try s.submit(.{ .owner = .{ .take = h } });
    var hold: u64 = 0;
    var peak: f64 = 0;
    for (0..450) |_| {
        try s.step();
        const current = s.ops.find(h).?;
        if (doors.holding(s, &current.duty)) hold += 1;
        peak = @max(peak, doors.openness(s, &current.duty));
        if (manual.requests(s, h).aboard == doors.capacity and doors.openness(s, &current.duty) == 0) break;
    }
    const requests = manual.requests(s, h);
    try t.expect(hold > 0 and peak == 1);
    try t.expectEqual(doors.capacity, requests.aboard);
    try t.expectEqual(1, requests.staff);
    try t.expectEqual(via, requests.stop);
    try t.expectEqual(3, requests.people);
    const nearer = mark.center(m, s.network.stop(via).?.road);
    try close(std.math.hypot(nearer.x - departure.x, nearer.z - departure.z), requests.meters);
    try t.expectEqualStrings("N", requests.direction);
    const cabin = s.ops.find(h).?.cabin;
    try t.expect(cabin.contains(first) and cabin.contains(employee));
    var aisle: usize = 0;
    for (cabin.places, 0..) |slot, i| {
        const current = slot orelse return error.EmptySeat;
        const person = s.population.?.registry.read(current).?;
        try t.expect(person.vehicle.?.eql(h));
        const pos = ride.passenger(.bus, i).?;
        try t.expect(!std.meta.eql(pos, ride.driver(.bus, true)));
        try t.expect(!std.meta.eql(pos, ride.driver(.bus, false)));
        if (pos.standing) aisle += 1;
    }
    try t.expectEqual(6, aisle);
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    try fixture.resumePark(s, saved);
    try @import("../staff/staff_roster.zig").ensureRoutes(s);
    try t.expectEqualDeep(cabin, s.ops.find(h).?.cabin);
    try t.expectEqualDeep(requests, manual.requests(s, h));
    const occupants = @import("../../presentation/occupants.zig");
    var draws = Manifest{};
    defer draws.cabins.deinit(t.allocator);
    try occupants.draw(&draws, s, s.population.?.registry.read(h).?, s.ops.find(h).?, @splat(0), 0, .{});
    try t.expectEqual(23, draws.count);
    try t.expectEqual(6, draws.standing);
    try t.expect(draws.hasPerson(occupants.driverHandle(h)));
    for (cabin.places) |slot| try t.expect(draws.hasPerson(slot.?));
    try ops.validate(s);
}

test "drive parity balloon honors a late rider and a full basket launches without an extra wait" {
    const rides = @import("../visitors/attractions.zig");
    const service = @import("../visitors/visitor_service.zig");
    const prep = @import("../visitors/visitor_decisions.zig");
    for ([_]usize{ 0, 1, 3 }) |count| {
        var f = try fixture.Park.init();
        defer f.deinit();
        const s = &f.s;
        _ = try fixture.firstCouple(s);
        try rush(s);
        try prep.prepare(s);
        const i = s.buildings.index(14).?;
        const door = s.visits.loads.items[i].door;
        for (0..count) |n| {
            const p = &s.visits.parties.items[n];
            p.goal = .{ .service = .view, .lot = 14, .cell = door };
            const purse = p.purse;
            try service.arrived(s, p);
            try prep.prepare(s);
            try service.serve(s, p, n);
            try t.expectEqual(.riding, p.phase);
            try t.expectEqual(@as(u32, p.size) * 60, purse - p.purse);
        }
        if (count == 1) {
            const before = s.time.tick;
            while (s.time.tick < before + 105) try s.step();
        }
        try t.expect(rides.canBoard(s, 14));
        rides.boardOwner(s, 14);
        const flight = s.buildings.get(14).?.flight.?;
        const expected: u64 = switch (count) {
            0 => 45,
            1 => 15,
            else => 1,
        };
        try t.expectEqual(expected, flight.start - s.time.tick);
        try t.expect(s.buildings.next_due <= flight.start);
        for (s.visits.parties.items[0..count]) |p| try t.expectEqual(flight.end, p.due);
        while (s.time.tick < flight.start) try s.step();
        try t.expect(!rides.canBoard(s, 14));
    }
}

// Count the poses submitted by the actual vehicle renderer. A registered
// passenger can still disappear if the seated and door lists disagree.
const Manifest = struct {
    const Style = @import("../../presentation/people.zig").Style;
    const Vec = @import("../../presentation/rendering/mesh.zig").Vec;
    const View = struct {
        eye: Vec = @splat(0),
        pub fn sees(_: *const View, _: @import("../../presentation/rendering/bounds.zig").Sphere) bool {
            return true;
        }
    };
    a: std.mem.Allocator = t.allocator,
    cabins: std.AutoHashMapUnmanaged(u32, @import("../vehicles/bus_cabin.zig").Cabin) = .empty,
    view: View = .{},
    in_cab: bool = true,
    handles: [23]entities.Handle = undefined,
    count: usize = 0,
    standing: usize = 0,

    fn hasPerson(self: Manifest, h: entities.Handle) bool {
        for (self.handles[0..self.count]) |entry| if (entry.eql(h)) return true;
        return false;
    }

    pub fn passenger(self: *Manifest, h: entities.Handle, style: Style, _: Vec, _: f32) !bool {
        if (self.hasPerson(h) or self.count >= self.handles.len) return error.DuplicatePassenger;
        self.handles[self.count] = h;
        self.count += 1;
        if (@mod(style.look[1], 1024) < 8 * 64) self.standing += 1;
        return true;
    }

    pub fn person(_: *Manifest, _: entities.Handle, _: Style, _: Vec, _: f32, _: f32) !bool {
        return error.WalkAfterDeparture;
    }
};

test "drive parity cutting the safari track returns riders and blocks further boarding" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const lot = s.ops.stations.items[0].lot;
    const jeep = s.ops.at(lot, 0).?.duty.person;
    const door = @import("../buildings/construction.zig").door(s.buildings.get(lot).?, s.catalog.?.data(), s.time.tick);
    const from = @import("../staff/staff_walk.zig").center(&park.world.get().map, door);
    const to = station.pad(s, lot);
    const yaw = std.math.atan2(to.x - from.x, to.z - from.z);
    try owner.place(s, from.x, from.z, yaw);
    try s.submit(.{ .owner = .use });
    try t.expectEqual(.ride, s.owner.mode);
    for (0..116) |_| try s.step();
    try t.expectEqual(.touring, s.ops.find(jeep).?.duty.phase);
    const reroutes = s.ops.stats.reroutes;
    try s.submit(.{ .edit = &.{.{ .tool = .remove_track, .x = 39, .z = 33, .width = 2, .depth = 2 }} });
    for (0..12) |_| try s.step();
    // A dead end still serves the next party by retracing the usable line.
    const station_after = s.ops.station(lot) orelse return error.MissingReturn;
    try t.expect(station_after.route.len >= 6);
    try t.expectEqual(station_after.route[1], station_after.route[station_after.route.len - 1]);
    try t.expectEqual(.foot, s.owner.mode);
    try t.expect(s.owner.vehicle == null);
    try close(from.x, s.owner.x);
    try close(from.z, s.owner.z);
    try t.expectEqual(0, s.ops.stats.tours);
    try t.expect(s.ops.stats.reroutes > reroutes);
    // Remove the boarding section itself. A line with no access cannot sell a trip.
    try s.submit(.{ .edit = &.{.{ .tool = .remove_track, .x = 44, .z = 25, .width = 5, .depth = 2 }} });
    try s.step();
    try t.expect(s.ops.station(lot) == null);
    try owner.place(s, from.x, from.z, yaw);
    try t.expectError(error.NoTourRoute, s.submit(.{ .owner = .use }));
    try ops.validate(s);
}

test "drive parity chase stays outside the vehicle on rear and side looks, in the bay and on the pad" {
    const cab = @import("../../presentation/cockpit.zig");
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    _ = try fixture.helipad(s);
    const snapshot = try s.checkpoint(t.allocator);
    defer t.allocator.free(snapshot);
    for ([_]entities.Role{ .ranger, .maintenance, .bus, .tour, .helicopter, .medic, .security }) |role| {
        try fixture.resumePark(s, snapshot);
        const h = for (s.ops.actors.items) |actor| {
            if (actor.duty.post.role == role and manual.canTake(s, actor.duty.person)) break actor.duty.person;
        } else return error.NoVehicle;
        const p = &s.owner;
        p.yaw = 2.6;
        p.first = true;
        try s.submit(.{ .owner = .{ .take = h } });
        try close(p.driver_yaw, p.yaw);
        const bay = if (role == .ranger or role == .maintenance)
            @import("../vehicles/vehicle_garage.zig").forPost(s, s.ops.find(h).?.duty.post) orelse return error.NoBay
        else
            null;
        var controls = walk.Controls{};
        var view = @import("../../presentation/rendering/camera.zig").Orbit{ .target = @splat(0), .distance = 25, .extent = 256 };
        const m = &park.world.get().map;
        for ([_]f32{ 2, 4.6, 11 }) |width| {
            controls.width = width;
            for (0..16) |i| {
                const yaw = p.driver_yaw + @as(f64, @floatFromInt(i)) * std.math.pi / 8.0;
                p.yaw = yaw;
                controls.orient(s, &view);
                try t.expectEqual(0, view.distance);
                const original = view.target;
                try s.submit(.{ .owner = .view });
                controls.orient(s, &view);
                const eye = view.camera(16.0 / 9.0).eye;
                errdefer std.debug.print("Chase {s} width {d} step {d} eye {any} reach {d}\n", .{ @tagName(role), width, i, eye, view.distance });
                try t.expect(!p.first and view.distance >= cab.chaseClearance(role));
                if (bay) |b| {
                    // A clear lens outside the footprint can still look
                    // straight into a post or the side wall. Project its
                    // sightline onto the opening of this specific bay.
                    const sn = @sin(b.heading);
                    const cs = @cos(b.heading);
                    const depth = (view.target[0] - b.door.x) * sn + (view.target[2] - b.door.z) * cs;
                    const outward = (view.target[0] - eye[0]) * sn + (view.target[2] - eye[2]) * cs;
                    try t.expect(depth > 1 and outward > depth + 0.2);
                    const k = depth / outward;
                    const x = view.target[0] + k * (eye[0] - view.target[0]);
                    const z = view.target[2] + k * (eye[2] - view.target[2]);
                    const height = view.target[1] + k * (eye[1] - view.target[1]) - b.door.y;
                    try t.expect(@abs((x - b.door.x) * cs - (z - b.door.z) * sn) < 0.8);
                    try t.expect(height > 0.8 and height < 2.5);
                }
                if (role == .helicopter) {
                    const e = s.population.?.registry.read(h).?;
                    const line = @import("../missions/moby_aim.zig").sight(s, e, view.distance).eye;
                    inline for (0..3) |axis| try t.expectApproxEqAbs(line.origin[axis], @as(f64, eye[axis]), 0.0001);
                    try close(@sin(0.2 - @as(f64, view.pitch)), line.dir[1]);
                }
                const floor = @max(m.groundY(eye[0], eye[2]), m.water_level);
                try t.expect(eye[1] >= floor + 0.75);
                const cell = m.cellOf(eye[0], eye[2]);
                if (m.inBounds(cell.x, cell.z) and m.isBuilt(cell.x, cell.z) and !m.isVisitorCell(cell.x, cell.z)) {
                    const data = s.catalog.?.data();
                    const lot = s.buildings.at(data, @intCast(cell.x), @intCast(cell.z));
                    if (lot == null or s.buildings.get(lot.?).?.definition(data).kind != .helipad) try t.expect(eye[1] >= floor + 7);
                }
                try s.submit(.{ .owner = .view });
                controls.orient(s, &view);
                try t.expectEqual(original, view.target);
                try close(yaw, p.yaw);
            }
        }
    }
}

test "drive parity taking a truck in the road leaves both side glances free of its garage" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const snapshot = try s.checkpoint(t.allocator);
    defer t.allocator.free(snapshot);
    for ([_]entities.Role{ .ranger, .maintenance }) |role| {
        try fixture.resumePark(s, snapshot);
        const h = for (s.ops.actors.items) |*a| {
            if (a.duty.post.role != role or !manual.canTake(s, a.duty.person)) continue;
            a.duty.motor.yaw = 0;
            a.duty.motor.oriented = true;
            break a.duty.person;
        } else return error.NoVehicle;
        const vehicle = s.population.?.registry.get(h).?;
        put(vehicle, 164, 75);
        try owner.place(s, 162, 75, std.math.pi / 2.0);
        try t.expect(ride.nearby(s).?.h.eql(h));
        s.owner.first = false;
        try s.submit(.{ .owner = .{ .take = h } });
        try t.expect(!@import("owner_motor.zig").backingOut(s, vehicle));
        var controls = walk.Controls{};
        var view = @import("../../presentation/rendering/camera.zig").Orbit{ .target = @splat(0), .distance = 25, .extent = 256 };
        for ([_]f64{ -1.46, -0.72, 0, 0.72, 1.46 }) |angle| {
            s.owner.yaw = angle;
            controls.orient(s, &view);
            try t.expectApproxEqAbs(angle, park.map.wrapPi(walk.facing(view)), 0.0001);
            try t.expect(view.distance >= 3.9);
            try s.submit(.{ .owner = .view });
            controls.orient(s, &view);
            try t.expectEqual(0, view.distance);
            try t.expectApproxEqAbs(angle, park.map.wrapPi(walk.facing(view)), 0.0001);
            try s.submit(.{ .owner = .view });
        }
    }
}

test "drive parity the chase camera clears the exhibit beyond the ranger bay all the way out" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    try s.submit(.{ .grant = 100000 });
    try s.submit(.{ .build = .{ .type = "helipad", .x = 45, .z = 6 } });
    while (s.time.tick < 1200) try s.step();
    const h = for (s.ops.actors.items) |actor| {
        if (actor.duty.post.role == .ranger) break actor.duty.person;
    } else return error.NoRanger;
    try s.submit(.{ .owner = .{ .take = h } });
    const p = &s.owner;
    p.first = false;
    try owner.steer(s, .{ .forward = -1, .yaw = p.driver_yaw, .pitch = -0.08, .ticks = 48 });
    var controls = walk.Controls{};
    var view = @import("../../presentation/rendering/camera.zig").Orbit{ .target = @splat(0), .distance = 25, .extent = 256 };
    const m = &park.world.get().map;
    const edge: f64 = 79 * m.cellSize();
    var crossed: usize = 0;
    var gate: ?i64 = null;
    for (1..49) |step| {
        try s.step();
        controls.orient(s, &view);
        const eye = view.camera(16.0 / 9.0).eye;
        try t.expect(view.distance >= 3.9 and p.x > edge);
        if (eye[0] > edge) continue;
        // Intersect the rendered line with the actual east fence, not
        // with the ground or a cell center half a panel away.
        const ratio = (edge - view.target[0]) / (eye[0] - view.target[0]);
        const y = view.target[1] + (eye[1] - view.target[1]) * ratio;
        const z = view.target[2] + (eye[2] - view.target[2]) * ratio;
        const row = m.cellOf(edge, z).z;
        gate = row;
        try t.expectEqual(park.map.FENCE_BASIC, m.fenceBetween(78, row, 79, row));
        const height = y - m.heightAt(edge, z);
        errdefer std.debug.print("Ranger departure tick {d}, sightline {d:.3} m above ground at fence\n", .{ step, height });
        try t.expect(height >= 3.35);
        const bumper = view.target[0] - @import("../vehicles/vehicle_motion.zig").bodyLength(.ranger) * 0.5;
        const tire = view.target[1] - 1.9;
        const projected = tire + (eye[1] - tire) * (bumper - edge) / (bumper - eye[0]);
        try t.expect(projected - m.heightAt(edge, z) >= 3.35);
        crossed += 1;
    }
    try t.expect(crossed >= 9);
    // The matching aperture lets the chase drop back to the player's angle.
    const i: usize = @intCast(gate.? * (m.n + 1) + 79);
    m.open_v[i] = 1;
    controls.orient(s, &view);
    try t.expectApproxEqAbs(-p.chasePitch(), @as(f64, view.pitch), 0.001);
}

test "tab returns to the park view from a moving jeep" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    try s.submit(.{ .staff = .{ .role = .bus_depot, .count = 0 } });
    const h = s.ops.at(29, 0).?.duty.person;
    const car = s.population.?.registry.get(h).?;
    put(car, 164, 120);
    s.ops.find(h).?.duty.motor.yaw = 0;
    s.ops.find(h).?.duty.motor.oriented = true;
    try s.submit(.{ .owner = .{ .take = h } });
    try t.expectEqual(.drive, s.owner.mode);
    try s.submit(.{ .owner = .{ .move = .{ .forward = 1, .ticks = 45, .yaw = s.owner.yaw } } });
    for (0..20) |_| try s.step();
    try t.expect(@abs(s.owner.velocity) > 0.6);
    try t.expectError(error.StopFirst, s.submit(.{ .owner = .use }));
    try s.submit(.{ .owner = .map });
    try t.expectEqual(.map, s.owner.mode);
    try t.expect(s.owner.vehicle == null);
}

test "tab from a flying helicopter sets the owner down and the pilot flies it away" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const id = try fixture.helipad(s);
    const h = s.ops.at(id, 0).?.duty.person;
    try s.submit(.{ .owner = .{ .take = h } });
    try t.expectEqual(.fly, s.owner.mode);
    const pad = s.population.?.registry.read(h).?.*;
    var waited: u32 = 0;
    while (waited < 80 and s.owner.rotor_wait != 0) : (waited += 1) try s.step();
    try s.submit(.{ .owner = .{ .move = .{ .lift = 1, .ticks = 90, .yaw = s.owner.yaw } } });
    for (0..45) |_| try s.step();
    const airborne = s.population.?.registry.read(h).?.*;
    try t.expect(airborne.y > pad.y + 4);
    try t.expectError(error.LandFirst, s.submit(.{ .owner = .use }));
    try s.submit(.{ .owner = .map });
    try t.expectEqual(.map, s.owner.mode);
    try t.expect(s.owner.vehicle == null);
    try t.expect(s.owner.y < airborne.y - 2);
    try t.expect(!manual.active(s, h));
    const left = s.population.?.registry.read(h).?.*;
    for (0..45) |_| try s.step();
    const flown = s.population.?.registry.read(h).?.*;
    try t.expect(std.math.hypot(flown.x - left.x, flown.z - left.z) > 1 or @abs(flown.y - left.y) > 0.5);
}
