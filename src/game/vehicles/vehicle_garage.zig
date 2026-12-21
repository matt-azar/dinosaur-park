//! The local +Z face of a garage opens onto the apron. Each crew owns
//! the bay matching its position at the post. Only that garage is open
//! to its vehicle while it backs out or docks.
const std = @import("std");
const park = @import("park");
const motion = @import("vehicle_motion.zig");
const records = @import("../staff/operation_records.zig");
const building = @import("../buildings/building_site.zig");
const walk = @import("../staff/staff_walk.zig");
const Building = @import("../../integration/catalog.zig").Building;
const Site = @import("../buildings/building_records.zig").Site;
const Entity = @import("../simulation/entities.zig").Entity;
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Map = park.map.Map;
const Point = park.map.Point;
const Duty = records.Duty;
const Actor = records.Actor;
const pi: f64 = std.math.pi;

pub const Yard = struct {
    x0: i64,
    z0: i64,
    x1: i64,
    z1: i64,

    pub fn contains(self: Yard, x: i64, z: i64) bool {
        return x >= self.x0 and x < self.x1 and z >= self.z0 and z < self.z1;
    }
};

fn footprint(b: *const Building, at: Site) Yard {
    const w, const d = building.dimensions(b, at.rotation);
    return .{ .x0 = at.x, .z0 = at.z, .x1 = @as(i64, at.x) + w, .z1 = @as(i64, at.z) + d };
}

// Clear this rectangle only on placement, never when reading a park.
// Bounds are clipped to the map. The high end of either axis is exclusive.
pub fn yard(m: *const Map, b: *const Building, at: Site) ?Yard {
    const g = b.garage orelse return null;
    var land = footprint(b, at);
    const half: f64 = @as(f64, @floatFromInt(b.size[1])) * m.cellSize() * 0.5;
    const reach = (@as(f64, g.door) + @as(f64, g.length) * 0.5 + 4 - half) / m.cellSize();
    const deep: i64 = @intFromFloat(@floor(@max(0, reach)) + 1);
    switch (at.rotation) {
        0 => {
            land.z0 = land.z1;
            land.z1 = @min(m.n, land.z1 + deep);
        },
        1 => {
            land.x0 = land.x1;
            land.x1 = @min(m.n, land.x1 + deep);
        },
        2 => {
            land.z1 = land.z0;
            land.z0 = @max(0, land.z0 - deep);
        },
        3 => {
            land.x1 = land.x0;
            land.x0 = @max(0, land.x0 - deep);
        },
        else => return null,
    }
    return land;
}

pub fn driveway(m: *const Map, b: *const Building, at: Site, cell: i32) bool {
    const land = yard(m, b, at) orelse return false;
    return land.contains(@mod(cell, m.n), @divTrunc(cell, m.n));
}

pub const Bay = struct {
    spot: Point,
    door: Point,
    apron: Point,
    line: Point,
    heading: f64,
    footprint: Yard,
    mode: u64,

    pub fn approach(self: Bay, m: *const Map) i32 {
        const c = m.cellOf(self.line.x, self.line.z);
        return if (m.inBounds(c.x, c.z)) @intCast(m.index(c.x, c.z)) else -1;
    }

    pub fn usable(self: Bay, m: *const Map, shape: park.map.Shape) bool {
        const x = self.door.x - self.line.x;
        const z = self.door.z - self.line.z;
        const count: usize = @intFromFloat(@ceil(2 * @sqrt(x * x + z * z)));
        var last = m.cellOf(self.line.x, self.line.z);
        if (!m.isDrivable(last.x, last.z)) return false;
        for (1..count + 1) |i| {
            const t = @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(count));
            const c = m.cellOf(self.line.x + t * x, self.line.z + t * z);
            if (c.eql(last)) continue;
            if (m.vehicleFenced(last.x, last.z, c.x, c.z, false)) return false;
            if (self.footprint.contains(c.x, c.z)) break;
            if (!m.isDrivable(c.x, c.z)) return false;
            last = c;
        }
        // A bollard or wall off the center line can still catch a bumper.
        return m.bodyFence(self.spot.x, self.spot.z, self.heading, &.{shape}, self.mode) <= 0 and
            m.bodySweep(self.spot.x, self.spot.z, self.heading, self.line.x, self.line.z, self.heading, &.{shape}, self.mode) == 1;
    }

    pub fn parked(self: Bay, e: *const Entity) bool {
        return @abs(e.x - self.spot.x) < 1e-5 and @abs(e.z - self.spot.z) < 1e-5;
    }
};

// A quarter-turn is exact, so a point on a cell boundary cannot drift
// into the next row on a rotated building.
fn world(m: *const Map, box: Yard, r: u8, x: f64, z: f64) Point {
    const cx = @as(f64, @floatFromInt(box.x0 + box.x1)) * m.cellSize() * 0.5;
    const cz = @as(f64, @floatFromInt(box.z0 + box.z1)) * m.cellSize() * 0.5;
    const px = cx + switch (r) {
        0 => x,
        1 => z,
        2 => -x,
        else => -z,
    };
    const pz = cz + switch (r) {
        0 => z,
        1 => -x,
        2 => -z,
        else => x,
    };
    return .{ .x = px, .z = pz, .y = m.groundY(px, pz) };
}

pub fn geometry(m: *const Map, b: *const Building, at: Site, slot: usize) ?Bay {
    const g = b.garage orelse return null;
    if (slot >= g.bays.len or at.rotation > 3) return null;
    const box = footprint(b, at);
    const x, const z = g.bays[slot];
    const half = @as(f64, g.length) * 0.5;
    return .{
        .spot = world(m, box, at.rotation, x, z),
        .door = world(m, box, at.rotation, x, g.door),
        .apron = world(m, box, at.rotation, x, g.door + half + 1.2),
        .line = world(m, box, at.rotation, x, g.door + half + 4),
        .heading = switch (at.rotation) {
            0 => -pi,
            1 => -pi / 2,
            2 => 0,
            else => pi / 2,
        },
        .footprint = box,
        .mode = park.map.bodyWalls(park.map.BODY_OPEN, box.x0, box.z0, box.x1, box.z1),
    };
}

pub fn siteClear(m: *const Map, b: *const Building, at: Site) bool {
    const g = b.garage orelse return true;
    const shape = motion.body(if (g.kit == .workshop) .maintenance else .ranger);
    for (0..g.bays.len) |i| {
        const bay = geometry(m, b, at, i) orelse return false;
        if (!bay.usable(m, shape)) return false;
    }
    return true;
}

pub fn forPost(s: *const Simulation, p: @import("../staff/staff_posts.zig").Post) ?Bay {
    if (p.role != .maintenance and p.role != .ranger) return null;
    const m = &park.world.get().map;
    const e = s.buildings.get(p.lot) orelse return null;
    const bay = geometry(m, e.definition(s.catalog.?.data()), e.site, p.slot) orelse return null;
    return if (bay.usable(m, motion.body(p.role))) bay else null;
}

test "the apron rotates with the garage and a fence at the door blocks a bay" {
    const t = std.testing;
    defer park.world.shutdown();
    const m = &park.world.get().map;
    const side = 20;
    const blank: [side * side]u8 = @splat(0);
    const deck: [side * side]f32 = @splat(0);
    var h = park.storage.host.PackedFloat32Array.fromSlice(&@as([(side + 1) * (side + 1)]f32, @splat(1)));
    defer h.deinit();
    try t.expect(m.setHeights(&h, side, 2));
    try t.expect(m.setCells(side, &blank, &blank, &blank, &blank, &blank, &blank, &blank, &blank, &blank, &deck));
    var data = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    const i = try @import("../buildings/building_records.zig").typeIndex(data.data(), "maintenance");
    const b = &data.data().buildings[i];
    for (0..4) |r| {
        const at = Site{ .x = 8, .z = 8, .rotation = @intCast(r) };
        try t.expect(siteClear(m, b, at));
        const bay = geometry(m, b, at, 0).?;
        try t.expect(driveway(m, b, at, bay.approach(m)));
        try t.expect(!driveway(m, b, at, 8 * side + 8));
        const box = yard(m, b, at).?;
        try t.expectEqual(20, (box.x1 - box.x0) * (box.z1 - box.z0));
    }
    const at = Site{ .x = 8, .z = 8, .rotation = 3 };
    for (8..13) |z| _ = m.setEdge(1, @intCast(z * (side + 1) + 8), park.map.FENCE_BASIC);
    try t.expect(!siteClear(m, b, at));
}

// The map may be edited underneath vehicles that move with a building.
// Never exempt a working crew, a passenger or a vehicle left in the yard.
pub fn parkedAtPost(s: *const Simulation, h: records.Handle, e: *const Entity) bool {
    if (@import("vehicle_manual.zig").aboard(s, h)) return false;
    const a = s.ops.find(h) orelse return false;
    const d = &a.duty;
    if (d.phase != .idle or d.occupied() or e.vehicle != null or e.vx != 0 or e.vz != 0) return false;
    if (d.post.role == .helicopter) {
        const pad = @import("../staff/dispatch_air.zig").pad(s, d.post.lot);
        return @abs(e.x - pad.x) < 1e-5 and @abs(e.z - pad.z) < 1e-5;
    }
    // A safari jeep parks on its station track, not in a garage bay.
    // Match staff_roster.parkAt so a fence beside the station can close.
    if (d.post.role == .tour and d.base >= 0) {
        const m = &park.world.get().map;
        if (d.base >= m.n * m.n) return false;
        const station = motion.trackPoint(m, d.base) orelse walk.center(m, d.base);
        return @abs(e.x - station.x) < 1e-5 and @abs(e.z - station.z) < 1e-5;
    }
    const bay = forPost(s, d.post) orelse return false;
    return bay.parked(e);
}
