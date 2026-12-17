//! The motor pool is part of the research station. Its truck has a normal
//! vehicle identity and driver controls, but no employee, payroll or route.
const std = @import("std");
const park = @import("park");
const records = @import("../buildings/building_records.zig");
const Sim = @import("../simulation/simulation.zig").Simulation;
const station = @import("survival_outpost.zig");
const entities = @import("../simulation/entities.zig");
const Event = @import("../simulation/events.zig").Event;
const Entry = records.Entry;
const Point = park.map.Point;
const pi = std.math.pi;

pub const Spot = enum {
    bench,
    boxes,
    crate,

    fn offset(which: Spot) [2]f64 {
        return switch (which) {
            .bench => .{ 0.9, -2.45 },
            .boxes => .{ -1.7, 1.3 },
            .crate => .{ 0.85, 2.25 },
        };
    }
    pub fn bit(which: Spot) u8 {
        return @as(u8, 1) << @backingInt(which);
    }
    pub fn part(which: Spot) []const u8 {
        return switch (which) {
            .bench => "fan belt",
            .boxes => "battery",
            .crate => "spark plugs",
        };
    }
};
pub const spots = std.enums.values(Spot);
pub const complete = (1 << spots.len) - 1;

/// Original model faces +X at rotation 0. All points are in meters.
pub const Bay = struct {
    x: f64,
    z: f64,
    sn: f64,
    cs: f64,

    pub fn init(loc: records.Site) Bay {
        const size = park.world.get().map.cellSize();
        const angle = @as(f64, @floatFromInt(loc.rotation)) * (pi / 2.0);
        return .{
            .x = @as(f64, @floatFromInt(loc.x + 2)) * size,
            .z = @as(f64, @floatFromInt(loc.z + 2)) * size,
            .sn = @sin(angle),
            .cs = @cos(angle),
        };
    }
    fn local(b: Bay, x: f64, z: f64) [2]f64 {
        return .{ (x - b.x) * b.cs - (z - b.z) * b.sn, (z - b.z) * b.cs + (x - b.x) * b.sn };
    }
    pub fn world(b: Bay, x: f64, z: f64) Point {
        const wx = b.x + x * b.cs + z * b.sn;
        const wz = b.z + z * b.cs - x * b.sn;
        return .{ .x = wx, .z = wz, .y = park.world.get().map.groundY(wx, wz) };
    }
    pub fn spot(b: Bay, which: Spot) Point {
        const loc = which.offset();
        return b.world(loc[0], loc[1]);
    }
    fn allowed(b: Bay, x: f64, z: f64) bool {
        const q = b.local(x, z);
        return q[0] > -3.24 and @abs(q[1]) < 3.18 and (q[0] < 2.9 or @abs(q[1]) < 2.45);
    }
    /// No side entry through the shed wall. Crossing the front requires
    /// both ends of this movement to line up with the open bay.
    fn crossed(b: Bay, x: f64, z: f64) bool {
        const q = b.local(x, z);
        return q[0] >= 3.45 and @abs(q[1]) < 2.45;
    }
};

pub fn garage(s: *const Sim) ?Entry {
    const st = &s.survival.outpost;
    if (st.count == 0) return null;
    const site = st.sites[st.count - 1];
    if (site.kind != .garage) return null;
    return s.buildings.get(site.lot);
}

fn vehicle(loc: records.Site) entities.Entity {
    const pos = Bay.init(loc).world(0.4, -1.1);
    return .{
        .x = pos.x,
        .y = pos.y,
        .z = pos.z,
        .role = .old_truck,
        .half_width = @import("../vehicles/vehicle_motion.zig").halfWidth(.old_truck),
    };
}

pub fn install(s: *Sim) !void {
    const lot = garage(s) orelse return;
    const st = &s.survival.outpost;
    st.truck = try s.population.?.registry.create(.vehicle, vehicle(lot.site));
    reset(s);
}
pub fn reset(s: *Sim) void {
    const st = &s.survival.outpost;
    const h = st.truck orelse return;
    const lot = garage(s) orelse return;
    const b = Bay.init(lot.site);
    st.tools = 0;
    st.fixed = false;
    st.heading = std.math.atan2(b.cs, -b.sn);
    s.population.?.registry.get(h).?.* = vehicle(lot.site);
    // Save can follow a rescue before the next traffic tick.
    s.population.?.traffic(&s.visitors) catch unreachable;
}

pub fn validate(s: *const Sim) !void {
    const st = &s.survival.outpost;
    const pop = if (s.population) |*p| p else return;
    const reg = &pop.registry;
    const h = st.truck orelse {
        if (st.tools != 0 or st.fixed or garage(s) != null) return error.InvalidMotorPool;
        if (s.catalog != null and reg.count(.vehicle) == 1 and s.ops.actors.items.len == 0) {
            if (reg.handle(.vehicle, 0)) |only| if (reg.read(only).?.role == .old_truck) return error.InvalidMotorPool;
        }
        return;
    };
    const lot = garage(s) orelse return error.InvalidMotorPool;
    if (h.kind != .vehicle or !reg.contains(h) or reg.count(.vehicle) != 1 or st.tools > complete or
        (st.fixed and st.tools != complete) or @abs(st.heading) > 2 * pi) return error.InvalidMotorPool;
    const e = reg.read(h).?;
    const m = &park.world.get().map;
    const cell = m.cellOf(e.x, e.z);
    if (e.role != .old_truck or !e.visible or !m.inBounds(cell.x, cell.z) or e.half_width != @import("../vehicles/vehicle_motion.zig").halfWidth(.old_truck)) return error.InvalidMotorPool;
    if (!st.fixed and !std.meta.eql(e.*, vehicle(lot.site))) return error.InvalidMotorPool;
    if (s.owner.vehicle) |riding| {
        if (!h.eql(riding) or !st.fixed or s.owner.mode != .drive or s.owner.lot != lot.id or s.owner.driver_yaw != st.heading) return error.InvalidOwnerVehicle;
    } else if (e.vx != 0 or e.vz != 0) return error.InvalidMotorPool;
}

pub fn stop(s: *Sim) void {
    const h = s.survival.outpost.truck orelse return;
    if (s.population.?.registry.get(h)) |e| {
        e.vx = 0;
        e.vz = 0;
        s.population.?.traffic(&s.visitors) catch unreachable;
    }
}

fn inside(s: *const Sim, lot: Entry, cell: park.map.Cell) bool {
    const m = &park.world.get().map;
    return m.inBounds(cell.x, cell.z) and lot.contains(s.catalog.?.data(), @intCast(cell.x), @intCast(cell.z));
}

pub fn canStep(s: *const Sim, from_x: f64, from_z: f64, x: f64, z: f64) ?bool {
    const lot = garage(s) orelse return null;
    const m = &park.world.get().map;
    const a = m.cellOf(from_x, from_z);
    const d = m.cellOf(x, z);
    const was = inside(s, lot, a);
    const now = inside(s, lot, d);
    if (!was and !now) return null;
    if ((a.x != d.x or a.z != d.z) and m.fenceBetween(a.x, a.z, d.x, d.z) != 0) return false;
    const b = Bay.init(lot.site);
    if (now and !b.allowed(x, z)) return false;
    return was == now or (if (was) b.crossed(x, z) else b.crossed(from_x, from_z));
}

/// Native body sweeps cover fences and all other lots. For this garage
/// test the four body corners against the open bay and nearby tree trunks.
pub fn drive(s: *const Sim, e: *const entities.Entity, x: f64, z: f64, yaw: f64) bool {
    const lot = garage(s) orelse return false;
    const m = &park.world.get().map;
    const mask = park.map.bodyWalls(park.map.BODY_GATES, lot.site.x, lot.site.z, lot.site.x + 4, lot.site.z + 4);
    const shape = @import("../vehicles/vehicle_motion.zig").body(.old_truck);
    if (m.bodySweep(e.x, e.z, s.owner.driver_yaw, x, z, yaw, &.{shape}, mask) < 1) return false;
    const bay = Bay.init(lot.site);
    const sn = @sin(yaw);
    const cs = @cos(yaw);
    const at = m.cellOf(x, z);
    const c = bay.local(x, z);
    if (@abs(c[0]) < 8 and @abs(c[1]) < 8) {
        for ([_]f64{ -1, 1 }) |side| for ([_]f64{ -1, 1 }) |end| {
            const px = x + side * cs * e.half_width + end * sn * 2.2;
            const pz = z - side * sn * e.half_width + end * cs * 2.2;
            const q = bay.local(px, pz);
            if (@abs(q[0]) < 4 and @abs(q[1]) < 4 and !bay.allowed(px, pz)) return false;
        };
    }
    for (0..5) |j| for (0..5) |i| {
        const cx = at.x + @as(i64, @intCast(i)) - 2;
        const cz = at.z + @as(i64, @intCast(j)) - 2;
        if (!m.inBounds(cx, cz) or m.treeAt(cx, cz) == 0) continue;
        const point = m.cellCenter(cx, cz);
        const dx = point.x - x;
        const dz = point.z - z;
        const radius: f64 = if (m.isGiant(cx, cz)) 0.95 else 0.32;
        if (@abs(dx * cs - dz * sn) < e.half_width + radius and @abs(dx * sn + dz * cs) < 2.2 + radius) return false;
    };
    return true;
}

fn nearby(s: *const Sim) bool {
    const h = s.survival.outpost.truck orelse return false;
    const e = s.population.?.registry.read(h) orelse return false;
    return std.math.hypot(e.x - s.owner.x, e.z - s.owner.z) < 3.2;
}
pub fn target(s: *const Sim) ?station.Interaction {
    const st = &s.survival.outpost;
    if (st.truck == null) return null;
    if (!st.fixed) {
        const b = Bay.init((garage(s) orelse return null).site);
        const p = &s.owner;
        var best: f64 = 2.2;
        var chosen: ?Spot = null;
        for (spots) |which| {
            if (st.tools & which.bit() != 0) continue;
            const q = b.spot(which);
            const distance = std.math.hypot(p.x - q.x, p.z - q.z);
            if (distance < best) {
                best = distance;
                chosen = which;
            }
        }
        if (chosen) |which| return .{ .act = .spot, .spot = which };
    }
    if (!nearby(s)) return null;
    return .{ .act = if (st.fixed) .drive else if (st.tools == complete) .fix else .inspect };
}
pub fn canEnter(s: *const Sim, h: entities.Handle) bool {
    const st = &s.survival.outpost;
    return s.owner.exposed() and !s.survival.life.asleep and st.fixed and st.truck != null and st.truck.?.eql(h) and nearby(s);
}
pub fn use(s: *Sim, action: station.Interaction, event: *Event) !void {
    const st = &s.survival.outpost;
    switch (action.act) {
        .spot => {
            const which = action.spot;
            st.tools |= which.bit();
            if (which == .bench) station.show(s, station.garage_note);
            event.detail = which.part();
            event.value = @popCount(st.tools);
        },
        .fix => {
            st.fixed = true;
            event.detail = "truck_ready";
        },
        .inspect => {
            event.detail = "search_the_garage";
            event.value = @popCount(st.tools);
        },
        .drive => try @import("../player/owner_ride.zig").enter(s, st.truck.?, false, event),
        else => unreachable,
    }
}
