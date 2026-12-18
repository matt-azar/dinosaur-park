//! Draw each vehicle passenger exactly once. Crew on foot appear in
//! residents.zig, even when the parked vehicle is out of sight.
pub const Cabin = @import("../game/vehicles/bus_cabin.zig").Cabin;
const people = @import("people.zig");
const geo = @import("rendering/mesh.zig");
const ride = @import("../game/player/owner_ride.zig");
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const entities = @import("../game/simulation/entities.zig");
const Handle = entities.Handle;
const Actor = @import("../game/staff/operation_records.zig").Actor;
const Vec = geo.Vec;
const Tilt = @import("cockpit.zig").Tilt;

// The low ten bits carry skin, hair and pose. Mark only the crew member
// beside the camera so the normal close-walker fade cannot hollow them out.
pub const beside_camera: f32 = 1 << 10;

// Share one gait record across the cab and the walk. Room staff and
// kiosk vendors have their own ranges at 0x100000 and 0x110000.
pub fn driverHandle(vehicle: Handle) Handle {
    return .{ .kind = .staff, .index = 0x120000 + vehicle.index, .generation = vehicle.generation };
}

fn person(lib: anytype, h: Handle, look: people.Style, base: Vec, yaw: f32, tilt: Tilt, place: ride.Seat, beside: bool) !void {
    var style = look;
    var at = Vec{ @floatCast(place.offset[0]), @floatCast(place.offset[1]), @floatCast(place.offset[2]) };
    style.look[1] = @mod(style.look[1], 64);
    style.look[2] = 0;
    style.look[3] = 0;
    if (!place.standing) {
        at[1] += 0.49 * (1 - style.scale[1]);
        style.look[1] += 8 * 64;
    }
    if (beside) style.look[1] += beside_camera;
    const turn: f32 = if (place.standing) (@as(f32, @floatFromInt(h.index % 7)) - 3) * 0.22 else 0;
    _ = try lib.passenger(h, style, tilt.offset(base, yaw, at), yaw + turn);
}

pub fn draw(lib: anytype, s: *const Sim, e: *const entities.Entity, a: *const Actor, base: Vec, yaw: f32, tilt: Tilt) !void {
    const d = &a.duty;
    const distance = geo.sub(base, lib.view.eye);
    if (geo.dot(distance, distance) > 110 * 110 or !lib.view.sees(.{ .center = base, .radius = 8 })) return;
    if (!a.crew.onFoot()) {
        const crew = @import("../game/vehicles/vehicle_manual.zig").active(s, d.person);
        var seat = ride.driver(e.role, crew);
        if (e.role == .maintenance) {
            // Keep the passenger behind the dashboard and under the roof.
            seat.offset[1] -= 0.12;
            seat.offset[2] -= 0.38;
        }
        const beside = s.owner.vehicle != null and s.owner.vehicle.?.eql(d.person) and (s.owner.first or lib.in_cab);
        if (beside and e.role == .helicopter) {
            // The open cockpit is forward of the exterior cabin seats.
            seat.offset[2] = 1.01;
            // Keep the pilot clear of a centered gun sight.
            if (crew) seat.offset[0] = -0.48;
        }
        try person(lib, driverHandle(d.person), people.worker(e.role, e.number), base, yaw, tilt, seat, beside);
    }
    if (!ride.canRide(e.role)) return;
    if (a.exiting.generation != 0) try drawCabin(lib, s, e, &a.exiting, base, yaw, tilt);
    if (d.seats == 0 or (a.exiting.generation != 0 and a.cabin.generation == 0)) return;
    const cabin: *const Cabin = if (a.cabin.generation != 0) &a.cabin else fallback: {
        const entry = try lib.cabins.getOrPut(lib.a, d.person.index);
        if (!entry.found_existing) entry.value_ptr.* = .{};
        entry.value_ptr.update(s, d, e.role);
        break :fallback entry.value_ptr;
    };
    try drawCabin(lib, s, e, cabin, base, yaw, tilt);
}

fn drawCabin(lib: anytype, s: *const Sim, e: *const entities.Entity, cabin: *const Cabin, base: Vec, yaw: f32, tilt: Tilt) !void {
    for (cabin.places, 0..) |item, i| {
        const h = item orelse continue;
        const place = ride.passenger(e.role, i) orelse continue;
        const style = if (h.kind == .staff) blk: {
            const employee = s.population.?.registry.read(h) orelse continue;
            break :blk people.worker(@import("../game/staff/staff_roster.zig").uniformRole(s, employee), employee.number);
        } else people.guest(s, h.index);
        if (cabin.crossing[i]) |walk| {
            const p = walk.at(i, s.time.tick, s.time.alpha());
            if (!p.done or walk.exiting) {
                const at = Vec{ @floatCast(p.offset[0]), @floatCast(p.offset[1]), @floatCast(p.offset[2]) };
                var walking = style;
                walking.look[1] = @mod(style.look[1], 64);
                walking.look[2] = 0;
                walking.look[3] = 0;
                _ = try lib.person(h, walking, tilt.offset(base, yaw, at), yaw + @as(f32, @floatCast(p.yaw)), if (p.moving) 2.2 else 0);
                continue;
            }
        }
        try person(lib, h, style, base, yaw, tilt, place, false);
    }
}
