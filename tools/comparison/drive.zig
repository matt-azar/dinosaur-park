//! Build with tools/comparison/probe.py and pass an empty output directory.
//! Each checkpoint queues a repeatable scan of the driver's windows.
//! Optional --grade stages two trucks for a downhill shot after 15 ticks.
//! --parked queues the same six glances in chase view at each vehicle's berth.
//! --depart tracks leaving the garages in chase view over 48 ticks.
//! --play starts outside each normal berth and saves checkpoints without queued inputs.
//! --rides boards crew seats and the balloon and backs a jeep out of its bay.
//! Capture at 0, 2, 4, 6, 8 and 10 ticks for the complete passenger scan.
const std = @import("std");
const park = @import("park");
const sim = @import("src/game/simulation/simulation.zig");
const command = @import("src/game/simulation/command.zig");
const Capture = @import("src/saves/format.zig").Capture;
const island = @import("src/world/island.zig");
const owner = @import("src/game/player/owner.zig");
const truck = @import("src/game/survival/survival_truck.zig");
const walk = @import("src/game/staff/staff_walk.zig");
const Role = @import("src/game/simulation/entities.zig").Role;
const Sim = sim.Simulation;
const Scan = enum {
    windows,
    grade,
    parked,
    depart,

    fn inCab(scan: Scan) bool {
        return scan == .windows or scan == .grade;
    }
};
const angles = [_]f64{ 0, 0.72, 1.46, -0.72, -1.46, 0 };

// Pick a dry downhill stretch on the actual island. Leave spring, wheels,
// velocity and camera motion to the normal first-person driving path.
fn descend(s: *Sim) !void {
    const m = &park.world.get().map;
    const p = &s.owner;
    const e = s.population.?.registry.get(p.vehicle.?).?;
    const body = @import("src/game/vehicles/vehicle_motion.zig").fullBody(e.role);
    var best: f64 = 0;
    var start_at: park.map.Point = undefined;
    var yaw: f64 = 0;
    var z: i64 = 10;
    while (z < m.n - 10) : (z += 1) {
        var x: i64 = 10;
        while (x < m.n - 10) : (x += 1) {
            if (!m.isDrivable(x, z) or m.isWater(x, z)) continue;
            const at = m.cellCenter(x, z);
            for ([_]f64{ 0, std.math.pi, 0.5 * std.math.pi, -0.5 * std.math.pi }) |heading| {
                const sn = @sin(heading);
                const cs = @cos(heading);
                const y = m.roadY(at.x, at.z);
                const near = m.roadY(at.x + sn * 3, at.z + cs * 3);
                const far = m.roadY(at.x + sn * 6, at.z + cs * 6);
                const grade = @min(y - near, near - far) / 3;
                if (grade < 0.13 or grade > 0.34 or grade <= best) continue;
                if (m.bodySweep(at.x, at.z, heading, at.x + sn * 8, at.z + cs * 8, heading, &.{body}, park.map.BODY_WALLS | park.map.BODY_ALL) < 1) continue;
                var clear = true;
                for (0..10) |i| {
                    const u: f64 = @floatFromInt(i);
                    const cell = m.cellOf(at.x + sn * u, at.z + cs * u);
                    if (!m.isDrivable(cell.x, cell.z) or m.isWater(cell.x, cell.z) or
                        !s.footing.truckClear(s, .{ .x = at.x + sn * (u - 1), .z = at.z + cs * (u - 1) }, at.x + sn * u, at.z + cs * u, sn, cs, e.half_width))
                    {
                        clear = false;
                        break;
                    }
                }
                if (!clear) continue;
                best = grade;
                yaw = heading;
                start_at = .{ .x = at.x, .y = y, .z = at.z };
            }
        }
    }
    if (best == 0) return error.NoDownhillRun;
    walk.place(e, start_at);
    p.driver_yaw = yaw;
    p.velocity = 0;
    p.steering = 0;
    try owner.steer(s, .{ .forward = 1, .yaw = yaw, .pitch = -0.08, .ticks = 64 });
    for (0..3) |_| try s.step();
    std.debug.print("DRIVE grade={d:.3} ", .{best});
}

fn save(s: *Sim, io: std.Io, dir: []const u8, name: []const u8, scan: Scan) !void {
    const p = &s.owner;
    p.first = scan.inCab();
    if (scan == .depart) {
        const old = s.survival.outpost.truck != null;
        const input = owner.Input{ .forward = if (old) 1 else -1, .yaw = p.driver_yaw, .pitch = -0.08, .ticks = 48 };
        try owner.steer(s, input);
    } else if (scan == .grade) {
        try descend(s);
    } else {
        const heading = p.driver_yaw;
        for (angles[1..], 0..) |angle, i| {
            try s.commands.schedule(s.allocator, s.time.tick, &.{.{
                .tick = s.time.tick + i * 2 + 1,
                .action = .{ .owner = .{ .move = .{ .yaw = heading + angle, .pitch = -0.1, .ticks = 1 } } },
            }});
        }
        p.pitch = -0.1;
    }
    var buf: [4096]u8 = undefined;
    const path = try std.fmt.bufPrint(&buf, "{s}/{s}.save", .{ dir, name });
    try s.saveTo(s.allocator, io, path);
}

// Replay the camera inputs from the actual serialized checkpoint.
fn check(a: std.mem.Allocator, io: std.Io, dir: []const u8, name: []const u8, scan: Scan) !void {
    var buf: [4096]u8 = undefined;
    const path = try std.fmt.bufPrint(&buf, "{s}/{s}.save", .{ dir, name });
    const bytes = try std.Io.Dir.cwd().readFileAlloc(io, path, a, .limited(@import("src/saves/format.zig").max_bytes));
    defer a.free(bytes);
    defer park.world.shutdown();
    const input = try Capture.parse(bytes);
    try sim.loadMap(input, a);
    var s = try Sim.init(input, a);
    defer s.deinit();
    const p = &s.owner;
    if (p.first != scan.inCab() or p.vehicle == null) return error.MissingDriver;
    std.debug.print("DRIVE {s} xyz={d:.2},{d:.2},{d:.2} yaw={d:.3}", .{ name, p.x, p.y, p.z, p.yaw });
    if (scan == .depart) {
        const x = p.x;
        const z = p.z;
        for (0..48) |i| {
            try s.step();
            if (p.first or p.mode != .drive) return error.NoChase;
            if (i % 8 == 7) std.debug.print(" +{d}={d:.2}m", .{ i + 1, std.math.hypot(p.x - x, p.z - z) });
        }
        std.debug.print("\n", .{});
        if (std.math.hypot(p.x - x, p.z - z) < 8) return error.StuckInBay;
        return;
    }
    if (scan == .grade) {
        const y = p.y;
        for (0..15) |_| try s.step();
        std.debug.print(" pitch={d:.3} roll={d:.3} speed={d:.3} drop={d:.3}\n", .{ s.suspension.pitch.angle, s.suspension.roll.angle, p.velocity, y - p.y });
        if (p.velocity < 3 or s.suspension.pitch.angle < 0.09 or y - p.y < 0.25) return error.NoDownhillMotion;
        return;
    }
    for (angles[1..]) |angle| {
        for (0..2) |_| try s.step();
        const delta = park.map.wrapPi(p.yaw - p.driver_yaw);
        std.debug.print(" {d:.2}", .{delta});
        if (@abs(delta - angle) > 0.001) return error.BadCamera;
    }
    std.debug.print("\n", .{});
}

fn start(a: std.mem.Allocator, data: anytype) ![]u8 {
    defer park.world.shutdown();
    const archive = try island.create(a, data, 12345, 128);
    defer a.free(archive.bytes);
    var s = try Sim.init(try Capture.parse(archive.bytes), a);
    defer s.deinit();
    try command.load(&s, @import("content").file("examples/operations.json"));
    while (s.time.tick < 1100) try s.step();
    try s.submit(.{ .grant = 100000 });
    try s.submit(.{ .build = .{ .type = "helipad", .x = 45, .z = 6 } });
    while (s.time.tick < 1200) try s.step();
    return s.checkpoint(a);
}

fn fleet(a: std.mem.Allocator, io: std.Io, bytes: []const u8, dir: []const u8, role: Role, scan: Scan) !void {
    defer park.world.shutdown();
    const input = try Capture.parse(bytes);
    try sim.loadMap(input, a);
    var s = try Sim.init(input, a);
    defer s.deinit();
    const m = &park.world.get().map;
    for (s.ops.actors.items) |*actor| {
        const d = &actor.duty;
        if (d.post.role != role) continue;
        const h = d.person;
        const e = s.population.?.registry.get(h).?;
        if (scan.inCab() and role != .helicopter) {
            walk.place(e, .{ .x = 164, .y = m.roadY(164, 75), .z = 75 });
            d.motor.yaw = 0;
            d.motor.oriented = true;
        }
        try s.submit(.{ .owner = .{ .take = h } });
        if (scan.inCab() and role == .helicopter) {
            try owner.steer(&s, .{ .lift = 1, .ticks = 90, .yaw = s.owner.yaw });
            for (0..90) |_| try s.step();
        }
        if (role == .security) try s.submit(.{ .dispatch = .{ .task = .security, .lot = 12 } });
        try save(&s, io, dir, @tagName(role), scan);
        return;
    }
    return error.MissingVehicle;
}

fn station(a: std.mem.Allocator, io: std.Io, data: anytype, dir: []const u8, scan: Scan) !void {
    defer park.world.shutdown();
    const archive = try island.start(a, data, 1002, 128, .reserve, .empty);
    defer a.free(archive.bytes);
    var s = try Sim.init(try Capture.parse(archive.bytes), a);
    defer s.deinit();
    const st = &s.survival.outpost;
    const bay = truck.Bay.init(truck.garage(&s).?.site);
    const at = bay.world(1.5, -1.1);
    const entrance = bay.world(5.2, 0);
    try owner.place(&s, entrance.x, entrance.z, 0);
    for (truck.spots) |spot| {
        const pos = bay.spot(spot);
        s.owner.x = pos.x;
        s.owner.y = pos.y;
        s.owner.z = pos.z;
        s.owner.sync();
        try s.submit(.{ .survival = .use });
    }
    if (st.card != null) try s.submit(.{ .survival = .notes });
    s.owner.x = at.x;
    s.owner.y = at.y;
    s.owner.z = at.z;
    s.owner.sync();
    try s.submit(.{ .survival = .use });
    if (!st.fixed) return error.MissingTruckParts;
    try s.submit(.{ .survival = .use });
    if (s.owner.mode != .drive) return error.NoTruck;
    if (scan.inCab()) {
        try owner.steer(&s, .{ .forward = 1, .yaw = s.owner.yaw, .ticks = 36 });
        for (0..36) |_| try s.step();
    }
    try save(&s, io, dir, "old_truck", scan);
}

const Seat = enum { bus, tour, balloon, pilot, garage };

fn seatFile(buf: []u8, dir: []const u8, seat: Seat) ![]const u8 {
    return std.fmt.bufPrint(buf, "{s}/{s}.save", .{ dir, @tagName(seat) });
}

fn passenger(a: std.mem.Allocator, io: std.Io, bytes: []const u8, dir: []const u8, seat: Seat) !void {
    defer park.world.shutdown();
    const input = try Capture.parse(bytes);
    try sim.loadMap(input, a);
    var s = try Sim.init(input, a);
    defer s.deinit();
    const p = &s.owner;
    const air = @import("src/game/staff/dispatch_air.zig");
    const directory = @import("src/game/buildings/construction.zig");
    try s.step(); // Derive transport stops from the restored map.
    switch (seat) {
        .bus, .tour, .balloon => {
            const lot = switch (seat) {
                .bus => s.network.stop(33).?.id,
                .tour => s.ops.stations.items[0].lot,
                .balloon => for (s.buildings.rows.items) |entry| {
                    if (entry.definition(s.catalog.?.data()).balloon != null) break entry.id;
                } else return error.NoBalloon,
                else => unreachable,
            };
            const tile = if (seat == .bus) s.network.stop(lot).?.walk else directory.door(s.buildings.get(lot).?, s.catalog.?.data(), s.time.tick);
            const here = walk.center(&park.world.get().map, tile);
            const center = air.pad(&s, lot);
            try owner.place(&s, here.x, here.z, std.math.atan2(center.x - here.x, center.z - here.z));
            try s.submit(.{ .owner = .use });
            if (seat == .balloon) {
                if (p.mode != .balloon) return error.MissedBalloon;
                for (0..480) |_| try s.step();
            } else {
                while (s.time.tick < 3400 and (p.mode != .ride or p.speed < 1)) try s.step();
                if (p.mode != .ride) return error.MissedRide;
            }
        },
        .pilot => {
            const craft = for (s.ops.actors.items) |actor| {
                if (actor.duty.post.role == .helicopter) break actor.duty.person;
            } else return error.MissingAircraft;
            try s.submit(.{ .demolish = 19 });
            s.visits.stats.credit = 100;
            try @import("src/game/visitors/visitor_people.zig").arrivals(&s);
            const guest = s.visits.parties.items[0].leader();
            if (!try @import("src/game/staff/operations.zig").emergency(&s, guest, .heart)) return error.UnavailableGuest;
            try s.submit(.{ .owner = .{ .take = craft } });
            try s.submit(.{ .owner = .pilot });
            while (s.time.tick < 2700 and p.mode == .ride) {
                const actor = s.ops.find(craft).?;
                if (actor.duty.seats != 0 and actor.flight.stage == .cruising) break;
                try s.step();
            }
            if (p.mode != .ride or s.ops.find(craft).?.duty.seats == 0) return error.NoHandoff;
        },
        .garage => try s.submit(.{ .owner = .{ .take = s.ops.at(29, 0).?.duty.person } }),
    }
    p.first = true;
    p.pitch = if (seat == .balloon) -0.9 else -0.10;
    const heading = p.yaw;
    for ([_]f64{ 1.45, -1.45, 0.7, -0.7, 0 }, 0..) |delta, i| {
        const tick = s.time.tick + i * 2 + 1;
        if (i == 2) try s.commands.schedule(a, s.time.tick, &.{.{ .tick = tick, .action = .{ .owner = .view } }});
        const keys = owner.Input{ .forward = if (seat == .garage) -1 else 0, .yaw = heading + delta, .pitch = p.pitch, .ticks = 120 };
        try s.commands.schedule(a, s.time.tick, &.{.{ .tick = tick, .action = .{ .owner = .{ .move = keys } } }});
    }
    var buf: [4096]u8 = undefined;
    try s.saveTo(a, io, try seatFile(&buf, dir, seat));
}

fn checkPassenger(a: std.mem.Allocator, io: std.Io, dir: []const u8, seat: Seat) !void {
    defer park.world.shutdown();
    var buf: [4096]u8 = undefined;
    const bytes = try std.Io.Dir.cwd().readFileAlloc(io, try seatFile(&buf, dir, seat), a, .limited(@import("src/saves/format.zig").max_bytes));
    defer a.free(bytes);
    const input = try Capture.parse(bytes);
    try sim.loadMap(input, a);
    var s = try Sim.init(input, a);
    defer s.deinit();
    const p = &s.owner;
    const mode = p.mode;
    std.debug.print("RIDE {s} {s} tick={d} speed={d:.2} height={d:.2} yaw={d:.2}", .{ @tagName(seat), @tagName(mode), s.time.tick, p.speed, p.y, p.yaw });
    for (0..5) |i| {
        for (0..2) |_| try s.step();
        if (p.first != (i < 2) or p.mode != mode) return error.MissingPassenger;
        std.debug.print(" {d:.2}", .{p.yaw});
    }
    std.debug.print("\n", .{});
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const rides = args.len == 3 and std.mem.eql(u8, args[2], "--rides");
    const play = args.len == 3 and std.mem.eql(u8, args[2], "--play");
    const scan: Scan = if (args.len == 2 or play or rides)
        .windows
    else if (args.len == 3 and std.mem.eql(u8, args[2], "--parked"))
        .parked
    else if (args.len == 3 and std.mem.eql(u8, args[2], "--depart"))
        .depart
    else if (args.len == 3 and std.mem.eql(u8, args[2], "--grade"))
        .grade
    else
        return error.ExpectedOutputDirectory;
    const a = init.gpa;
    var data = try @import("src/integration/catalog.zig").Catalog.defaults(a);
    defer data.deinit();
    if (play) {
        const snapshot = try start(a, &data);
        defer a.free(snapshot);
        for ([_]Role{ .maintenance, .ranger, .helicopter, .tour, .bus, .medic, .security }) |role| try yard(a, init.io, snapshot, args[1], role);
        std.debug.print("DRIVE YARD PASS\n", .{});
        return;
    }
    if (rides) {
        const snapshot = try start(a, &data);
        defer a.free(snapshot);
        for (std.enums.values(Seat)) |seat| {
            errdefer std.debug.print("Failed passenger {s}\n", .{@tagName(seat)});
            try passenger(a, init.io, snapshot, args[1], seat);
            try checkPassenger(a, init.io, args[1], seat);
        }
        return;
    }
    try station(a, init.io, &data, args[1], scan);
    try check(a, init.io, args[1], "old_truck", scan);
    const bytes = try start(a, &data);
    defer a.free(bytes);
    for ([_]Role{ .maintenance, .ranger, .tour, .bus, .medic, .security, .helicopter }) |role| {
        if (scan == .grade and role != .maintenance) continue;
        if (scan == .depart and role != .maintenance and role != .ranger) continue;
        try fleet(a, init.io, bytes, args[1], role, scan);
        try check(a, init.io, args[1], @tagName(role), scan);
    }
}

// Native input and audio checkpoints have no queued camera commands.
fn ready(s: *Sim, io: std.Io, dir: []const u8, mode: []const u8, role: Role) !void {
    var buf: [4096]u8 = undefined;
    const path = try std.fmt.bufPrint(&buf, "{s}/{s}-{s}.save", .{ dir, mode, @tagName(role) });
    const p = &s.owner;
    s.events.clear();
    try s.saveTo(s.allocator, io, path);
    std.debug.print("DRIVE INPUT {s} {s} at {d} xyz={d:.2},{d:.2},{d:.2} heading={d:.3} speed={d:.3}\n", .{ mode, @tagName(role), s.time.tick, p.x, p.y, p.z, p.yaw, p.velocity });
}

fn wheelInput(s: *Sim, forward: f64, side: f64, ticks: u16) !void {
    try owner.steer(s, .{ .forward = forward, .side = side, .yaw = s.owner.yaw, .pitch = s.owner.pitch, .ticks = ticks });
    for (0..ticks) |_| try s.step();
}

fn yard(a: std.mem.Allocator, io: std.Io, bytes: []const u8, dir: []const u8, role: Role) !void {
    const manual = @import("src/game/vehicles/vehicle_manual.zig");
    const ride = @import("src/game/player/owner_ride.zig");
    defer park.world.shutdown();
    const state = try Capture.parse(bytes);
    try sim.loadMap(state, a);
    var s = try Sim.init(state, a);
    defer s.deinit();
    const p = &s.owner;
    errdefer std.debug.print("DRIVE failed {s} {s} at tick {d} xyz {d:.1},{d:.1},{d:.1}\n", .{ @tagName(role), @tagName(p.mode), s.time.tick, p.x, p.y, p.z });
    for (s.ops.actors.items) |*actor| {
        if (actor.duty.post.role != role) continue;
        const h = actor.duty.person;
        if (!manual.canTake(&s, h)) continue;
        const e = s.population.?.registry.read(h).?;
        const heading = ride.yaw(&s, h, e);
        // Walk up to the original vehicle without moving it to a test pad.
        var at_door = false;
        for ([_]f64{ 2.2, 3.8, 5.0, 6.2 }) |range| {
            for (0..16) |q| {
                const angle = heading + @as(f64, @floatFromInt(q)) * std.math.pi / 8.0;
                const x = e.x - @sin(angle) * range;
                const z = e.z - @cos(angle) * range;
                owner.place(&s, x, z, angle) catch continue;
                const near = ride.nearby(&s) orelse continue;
                if (near.h.eql(h)) {
                    at_door = true;
                    break;
                }
            }
            if (at_door) break;
        }
        if (!at_door) continue;
        p.first = true;
        try ready(&s, io, dir, "walk", role);
        try s.submit(.{ .owner = .{ .take = h } });
        if (@abs(park.map.wrapPi(p.yaw - p.driver_yaw)) > 0.0001) return error.BadHeading;
        try ready(&s, io, dir, "parked", role);
        try s.submit(.{ .owner = .view });
        if (p.first) return error.NoChase;
        try s.submit(.{ .owner = .view });
        if (!p.first) return error.NoCab;
        if (role == .helicopter) {
            try owner.steer(&s, .{ .lift = 1, .yaw = p.yaw, .ticks = 90 });
            for (0..90) |_| try s.step();
            try ready(&s, io, dir, "airborne", role);
        }
        if (role == .maintenance or role == .ranger) {
            const begin = p.travelled;
            try wheelInput(&s, -1, 0, 30);
            if (p.velocity >= -1 or p.travelled - begin < 1) return error.StuckInBay;
            try ready(&s, io, dir, "reverse", role);
            try wheelInput(&s, 0, 0, 90);
            try ready(&s, io, dir, "stopped", role);
            try s.submit(.{ .owner = .use });
            if (p.mode != .foot) return error.FailedExit;
            try ready(&s, io, dir, "outside", role);
            try s.submit(.{ .owner = .{ .take = h } });
            if (p.mode != .drive) return error.FailedReentry;
            if (role == .ranger) try circuit(&s, io, dir);
        }
        return;
    }
    return error.NoAvailableCrew;
}

// From the outside of the ranger bay to the two-leaf gate on this
// fixture's western side. Every turn uses the real manual vehicle driver.
fn circuit(s: *Sim, io: std.Io, dir: []const u8) !void {
    const p = &s.owner;
    const h = p.vehicle.?;
    const e = s.population.?.registry.read(h).?;
    errdefer std.debug.print("CIRCUIT at {d} center {d:.2},{d:.2}, angle {d:.3}, speed {d:.3}, steering {d:.3}, gate {d:.3}\n", .{ s.time.tick, e.x, e.z, p.driver_yaw, p.velocity, p.steering, s.gates.amount(79, 43, true) });
    const begin = p.travelled;
    try wheelInput(s, 1, 1, 25);
    try wheelInput(s, 1, 0, 5);
    const moving = p.velocity;
    const distance = p.travelled;
    if (moving < 9.9 or @abs(p.steering) > 0.001) return error.BadAcceleration;
    try ready(s, io, dir, "turn", .ranger);
    try wheelInput(s, -1, 0, 15);
    if (@abs(p.velocity) > 0.01) return error.BrakeDidNotStop;
    std.debug.print("CIRCUIT 2s {d:.2} m/s over {d:.2} m, after braking {d:.2} m\n", .{ moving, distance - begin, p.travelled - distance });
    var waited = false;
    var reached = false;
    for (0..90) |i| {
        try wheelInput(s, 1, if (p.driver_yaw > -1.46) 1 else 0, 1);
        const opening = s.gates.amount(79, 43, true);
        if (i % 3 == 0) std.debug.print("CIRCUIT {d} center {d:.2},{d:.2}, angle {d:.3}, speed {d:.3}, steering {d:.3}, gate {d:.3}\n", .{ s.time.tick, e.x, e.z, p.driver_yaw, p.velocity, p.steering, opening });
        if (opening != s.gates.amount(79, 44, true)) return error.DividedGate;
        if (opening > 0 and opening < 0.92 and p.velocity == 0) waited = true;
        if (e.x < 158 and opening < 0.92) return error.ClosedGate;
        if (e.x < 155) {
            reached = true;
            break;
        }
    }
    if (!reached or !waited) return error.FailedCrossing;
    try ready(s, io, dir, "gate", .ranger);
    std.debug.print("CIRCUIT crossed at {d:.2},{d:.2} opening={d:.2} waited={}\n", .{ e.x, e.z, s.gates.amount(79, 43, true), waited });
    try wheelInput(s, 0, 0, 90);
    if (s.gates.amount(79, 43, true) != 0) return error.GateNotShut;
    // Move only for the slope. The park's garage and gate are on flat land.
    try descend(s);
    const y = e.y;
    try wheelInput(s, 1, 0, 15);
    if (e.y >= y - 0.1 or p.velocity <= 0) return error.NoDescent;
    try ready(s, io, dir, "grade", .ranger);
    std.debug.print("CIRCUIT descended {d:.2} m\n", .{y - e.y});
}
