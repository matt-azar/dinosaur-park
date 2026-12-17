//! Seat families as a group. Preserve actual assignments on the driver
//! through stops and saves. Safari tours can still use this in the viewer
//! as a cache, since nobody boards or leaves partway round a tour.
const std = @import("std");
const doors = @import("bus_doors.zig");
const stairs = @import("bus_stairs.zig");
const Trip = @import("../staff/operation_records.zig").Trip;
const Party = @import("../visitors/visitor_records.zig").Party;
const guest = @import("park").guests;
const ride = @import("../player/owner_ride.zig");
const Sim = @import("../simulation/simulation.zig").Simulation;
const entities = @import("../simulation/entities.zig");
const Handle = entities.Handle;
const Duty = @import("../staff/operation_records.zig").Duty;
const Role = entities.Role;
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
    places: [doors.capacity]?Handle = @splat(null),
    crossing: [doors.capacity]?stairs.Walk = @splat(null),

    pub fn contains(c: *const Cabin, h: Handle) bool {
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

    pub fn update(c: *Cabin, s: *const Sim, d: *const Duty, role: Role) void {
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
            for ([_]@import("../economy/prices.zig").Age{ .senior, .child, .adult }) |age| {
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

    fn locate(c: *const Cabin, h: Handle) ?usize {
        for (c.places, 0..) |slot, i| if (slot != null and slot.?.eql(h)) return i;
        return null;
    }

    // An older checkpoint can have passengers but no manifest yet.
    pub fn prepare(c: *Cabin, s: *const Sim, d: *const Duty) void {
        if (c.generation != 0) return;
        // Riders on the way out still refer to this vehicle. If they
        // emptied the cabin there are no older assignments to rebuild.
        if (s.ops.find(d.person).?.exiting.generation != 0) {
            c.generation = d.person.generation;
        } else c.update(s, d, .bus);
    }

    pub fn employee(c: *Cabin, s: *const Sim, d: *const Duty, h: Handle) void {
        c.prepare(s, d);
        if (c.contains(h)) return;
        var group = Group{ .salt = h.index *% 131 };
        group.add(h);
        c.assign(.bus, &group);
    }

    pub fn board(c: *Cabin, s: *Sim, d: *const Duty, p: *Party) void {
        c.prepare(s, d);
        const reg = &s.population.?.registry;
        var group = Group{ .salt = reg.read(p.leader()).?.number };
        for ([_]@import("../economy/prices.zig").Age{ .senior, .child, .adult }) |age| {
            for (p.people()) |member| if (member.age == age) group.add(member.handle);
        }
        c.assign(.bus, &group);
        const frame = doors.Frame.init(s, d);
        for (p.people()) |member| {
            const row = member.row(&s.visitors);
            const pos = frame.local(row[guest.SX], row[guest.SZ]);
            c.crossing[c.locate(member.handle).?] = stairs.Walk.arrive(pos);
        }
    }

    pub fn countRiders(c: *const Cabin) u16 {
        if (c.generation == 0) return 0;
        var n: u16 = 0;
        for (c.places) |slot| n += @intFromBool(slot != null);
        return n;
    }

    /// Keep the place that each traveller is walking from separately
    /// so the very same seat is free to book for the next leg.
    pub fn leave(c: *Cabin, s: *const Sim, d: *const Duty, outbound: *Cabin, p: *Party, leaving: usize) bool {
        c.prepare(s, d);
        for (p.people()) |member| {
            if (outbound.places[c.locate(member.handle).?] != null) return false;
        }
        outbound.generation = d.person.generation;
        for (p.people(), 0..) |member, n| {
            const i = c.locate(member.handle).?;
            outbound.places[i] = member.handle;
            outbound.crossing[i] = stairs.Walk.leave(n, n + leaving);
            c.release(member.handle);
        }
        return true;
    }

    pub fn clearAt(c: *const Cabin, now: u64) u64 {
        var earliest = now + doors.swing;
        if (c.generation != 0) for (c.crossing, 0..) |entry, i| {
            if (entry) |w| earliest = @max(earliest, w.clearAt(i));
        };
        return earliest;
    }

    pub fn schedule(c: *Cabin, now: u64, after: ?*const Cabin) void {
        var order: [doors.capacity]usize = undefined;
        var n: usize = 0;
        const exiting = after == null;
        var earliest = if (after) |departing| departing.clearAt(now) else now + doors.swing;
        for (c.crossing, 0..) |entry, i| {
            const w = entry orelse continue;
            if (w.exiting != exiting) continue;
            if (w.start != 0) {
                earliest = @max(earliest, w.start + doors.exitDelay(1) - doors.swing);
                continue;
            }
            var j = n;
            while (j > 0 and stairs.first(i, order[j - 1], exiting)) : (j -= 1) order[j] = order[j - 1];
            order[j] = i;
            n += 1;
        }
        for (order[0..n], 0..) |seat, i| {
            c.crossing[seat].?.start = @min(now + doors.limit, earliest + doors.exitDelay(i) - doors.swing);
        }
    }

    pub fn finished(c: *const Cabin, s: *const Sim, trip: *const Trip) bool {
        if (s.time.tick - trip.from >= doors.limit) return true;
        const p = s.visits.party(trip.party).?;
        for (p.people()) |member| {
            const i = c.locate(member.handle).?;
            if (!c.crossing[i].?.at(i, s.time.tick, 1).done) return false;
        }
        return true;
    }

    pub fn settle(c: *Cabin, p: *Party) void {
        for (p.people()) |member| c.crossing[c.locate(member.handle).?] = null;
    }

    pub fn release(c: *Cabin, h: Handle) void {
        const i = c.locate(h) orelse return;
        c.places[i] = null;
        c.crossing[i] = null;
        for (c.places) |slot| if (slot != null) return;
        c.generation = 0;
    }

    pub fn validate(c: *const Cabin, s: *const Sim, d: *const Duty, exiting: bool) !void {
        const reg = &s.population.?.registry;
        var count: usize = 0;
        for (c.places, c.crossing, 0..) |slot, w, i| {
            if (slot) |h| {
                if (h.kind != .staff and h.kind != .guest) return error.InvalidBoarding;
                if (exiting and (w == null or s.ops.find(d.person).?.cabin.contains(h))) return error.InvalidBoarding;
                if (c.locate(h).? != i) return error.InvalidBoarding;
                const e = reg.read(h) orelse return error.InvalidBoarding;
                if (e.vehicle == null or !e.vehicle.?.eql(d.person) or e.visible) return error.InvalidBoarding;
                count += 1;
            }
            if (w) |walk| {
                if (slot == null or slot.?.kind != .guest or d.phase != .calling or
                    walk.exiting != exiting or walk.start == 0 or walk.start > s.time.tick +| doors.limit or
                    @abs(walk.x) > 8192 or @abs(walk.z) > 8192) return error.InvalidBoarding;
            }
        }
        if (count == 0 and c.generation == 0) return;
        if (count == 0 or (!exiting and count > d.seats) or d.post.role != .bus or c.generation != d.person.generation) return error.InvalidBoarding;
    }

    pub fn checkParty(c: *const Cabin, p: *Party, ride_leg: Trip) !void {
        const moving = ride_leg.phase == .boarding or ride_leg.phase == .alighting;
        if (!moving and c.generation == 0) return;
        for (p.people()) |member| {
            const i = c.locate(member.handle) orelse return error.InvalidBoarding;
            if (moving != (c.crossing[i] != null)) return error.InvalidBoarding;
            if (c.crossing[i]) |w| {
                if (w.exiting != (ride_leg.phase == .alighting) or w.start < ride_leg.from or
                    w.start > ride_leg.from +| doors.limit) return error.InvalidBoarding;
            }
        }
    }
};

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
