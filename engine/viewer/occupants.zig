//! Keep a party's seats while the bus makes a stop. Only new arrivals need
//! a search. This display cache never moves an entity or decides who boards.
const std = @import("std");
const people = @import("people.zig");
const geo = @import("mesh.zig");
const ride = @import("../owner_ride.zig");
const Sim = @import("../simulation.zig").Simulation;
const entities = @import("../entities.zig");
const Handle = entities.Handle;
const Duty = @import("../operation_records.zig").Duty;
const Role = entities.Role;
const Vec = geo.Vec;

const Group = struct {
    members: [5]Handle = undefined,
    count: usize = 0,
    salt: u32 = 0,
    fn add(g: *Group, h: Handle) void {
        g.members[g.count] = h;
        g.count += 1;
    }
};

fn gap(a: ride.Seat, b: ride.Seat) f64 {
    return @abs(a.offset[2] - b.offset[2]) * 1.6 + @abs(a.offset[0] - b.offset[0]);
}

pub const Cabin = struct {
    generation: u32 = 0,
    places: [22]?Handle = @splat(null),

    fn contains(c: *const Cabin, h: Handle) bool {
        for (c.places) |taken| if (taken != null and taken.?.eql(h)) return true;
        return false;
    }

    fn assign(c: *Cabin, role: Role, g: *const Group) void {
        // Prefer a compact group of seats far from those already taken.
        // The salt is the park number of a guest, independent of draw order.
        const n: usize = if (role == .tour) 6 else 16;
        var seats: [16]ride.Seat = undefined;
        for (0..n) |i| seats[i] = ride.passenger(role, i).?;
        var selected: [5]usize = undefined;
        var best: f64 = -std.math.inf(f64);
        var seated: usize = 0;
        for (0..n) |anchor| {
            if (c.places[anchor] != null) continue;
            var order: [16]usize = undefined;
            var free: usize = 0;
            for (0..n) |i| {
                if (c.places[i] != null) continue;
                var j = free;
                while (j > 0 and gap(seats[anchor], seats[order[j - 1]]) > gap(seats[anchor], seats[i])) : (j -= 1) order[j] = order[j - 1];
                order[j] = i;
                free += 1;
            }
            const group = order[0..@min(g.count, free)];
            var spread: f64 = 0;
            var clear: f64 = 6;
            for (group) |i| {
                for (group) |j| spread = @max(spread, gap(seats[i], seats[j]));
                for (0..n) |j| if (c.places[j] != null) {
                    clear = @min(clear, gap(seats[i], seats[j]));
                };
            }
            const jitter = @as(f64, @floatFromInt((anchor * 7919 + (g.salt % 9973) * 31) % 97)) / 97;
            const score = clear - spread * 2.5 + jitter * 0.8;
            if (score > best) {
                best = score;
                seated = group.len;
                @memcpy(selected[0..seated], group);
            }
        }
        var near: f64 = 0;
        for (selected[0..seated], 0..) |at, i| {
            near += seats[at].offset[2] / @as(f64, @floatFromInt(seated));
            c.places[at] = g.members[i];
        }
        if (role != .bus) return;
        for (seated..g.count) |i| {
            var where: ?usize = null;
            var min: f64 = std.math.inf(f64);
            for (n..22) |j| {
                if (c.places[j] != null) continue;
                const d = if (i == 0) @as(f64, @floatFromInt(j)) else @abs(ride.passenger(role, j).?.offset[2] - near);
                if (d < min) {
                    min = d;
                    where = j;
                }
            }
            const at = where orelse break;
            if (i == 0) near = ride.passenger(role, at).?.offset[2];
            c.places[at] = g.members[i];
        }
    }

    fn update(c: *Cabin, s: *const Sim, d: *const Duty, role: Role) void {
        if (c.generation != d.person.generation) c.* = .{ .generation = d.person.generation };
        const reg = &s.population.?.registry;
        var retained: usize = 0;
        for (&c.places) |*slot| if (slot.*) |h| {
            if (reg.read(h)) |p| if (p.vehicle) |bus| if (bus.eql(d.person)) {
                retained += 1;
                continue;
            };
            slot.* = null;
        };
        if (retained >= d.seats) return;
        var groups: [22]Group = undefined;
        var count: usize = 0;
        for (s.visits.parties.items) |*party| {
            if (count == groups.len) break;
            if (party.size == 0) continue;
            const lead = reg.read(party.members[0].handle) orelse continue;
            const h = lead.vehicle orelse continue;
            if (!h.eql(d.person)) continue;
            var g = Group{ .salt = lead.number };
            for ([_]@import("../prices.zig").Age{ .senior, .child, .adult }) |age| {
                for (party.members[0..party.size]) |*p| if (p.age == age and !c.contains(p.handle)) g.add(p.handle);
            }
            if (g.count == 0) continue;
            var j = count;
            while (j > 0 and groups[j - 1].count < g.count) : (j -= 1) groups[j] = groups[j - 1];
            groups[j] = g;
            count += 1;
        }
        for (groups[0..count]) |*g| c.assign(role, g);
        if (role == .bus) for (s.ops.rides.items) |r| {
            const h = r.commuter orelse continue;
            // A reservation spans the walk to and from the door. Only
            // seat the commuter once the walker is inside this vehicle.
            const rider = reg.read(h) orelse continue;
            const vehicle = rider.vehicle orelse continue;
            if (!vehicle.eql(d.person) or c.contains(h)) continue;
            var g = Group{ .salt = h.index *% 131 };
            g.add(h);
            c.assign(role, &g);
        };
    }
};

fn person(lib: anytype, h: Handle, look: people.Style, base: Vec, yaw: f32, place: ride.Seat) !void {
    var style = look;
    var at = Vec{ @floatCast(place.offset[0]), @floatCast(place.offset[1]), @floatCast(place.offset[2]) };
    style.look[1] = @mod(style.look[1], 64);
    style.look[2] = 0;
    style.look[3] = 0;
    if (!place.standing) {
        at[1] += 0.49 * (1 - style.scale[1]);
        style.look[1] += 8 * 64;
    }
    const turn: f32 = if (place.standing) (@as(f32, @floatFromInt(h.index % 7)) - 3) * 0.22 else 0;
    _ = try lib.passenger(h, style, geo.local(base, yaw, at), yaw + turn);
}

pub fn draw(lib: anytype, s: *const Sim, e: *const entities.Entity, d: *const Duty, base: Vec, yaw: f32) !void {
    const distance = geo.sub(base, lib.view.eye);
    if (geo.dot(distance, distance) > 110 * 110 or !lib.view.sees(.{ .center = base, .radius = 8 })) return;
    const crew = @import("../vehicle_manual.zig").active(s, d.person);
    const driver = Handle{ .kind = .staff, .index = 0x110000 + d.person.index, .generation = d.person.generation };
    try person(lib, driver, people.worker(e.role, e.number), base, yaw, ride.driver(e.role, crew));
    if (d.seats == 0 or !ride.canRide(e.role)) return;
    const entry = try lib.cabins.getOrPut(lib.a, d.person.index);
    const cabin = entry.value_ptr;
    if (!entry.found_existing) cabin.* = .{};
    cabin.update(s, d, e.role);
    for (cabin.places, 0..) |item, i| {
        const h = item orelse continue;
        const place = ride.passenger(e.role, i) orelse continue;
        const style = if (h.kind == .staff) people.worker(.commuter, h.index) else people.guest(s, h.index);
        try person(lib, h, style, base, yaw, place);
    }
}

test "keep families together and fill the aisle only after the benches" {
    var c = Cabin{};
    for (0..6) |i| {
        var g = Group{ .salt = @intCast(i * 817) };
        for (0..if (i == 5) @as(usize, 2) else 4) |j| g.add(.{ .kind = .guest, .index = @intCast(i * 4 + j), .generation = 1 });
        c.assign(.bus, &g);
        if (i == 3) for (c.places[16..]) |h| try std.testing.expect(h == null);
    }
    for (0..22) |i| try std.testing.expect(c.contains(.{ .kind = .guest, .index = @intCast(i), .generation = 1 }));
}
