//! The registry names residents. Guest and dinosaur kernels remain authoritative
//! for movement. Change membership between ticks, after outstanding jobs finish.
const std = @import("std");
const park = @import("park");
const g = park.guests;
const Vector3 = park.storage.host.Vector3;
const format = @import("../../saves/format.zig");
const GuestBatch = @import("../visitors/guests.zig").GuestBatch;
const dinos = @import("../dinosaurs/dinos.zig");
const entities = @import("entities.zig");
const Handle = entities.Handle;
const Entity = entities.Entity;
const Registry = entities.Registry;
const dt = @import("../../integration/clock.zig").TICK;

/// What a goat and a pig eat from hungry to full, in full patches of grass
/// (`wild_plants.patch_kg`). They empty in 1.5 days, so this is 5.3 and 8 kg of
/// fresh grass a day. That is 2.7% of a 60 kg goat's weight in dry grass and
/// 3% of an 85 kg hog's, in line with what the dinosaurs eat for their size.
const goat_eats = 8.0 / @as(comptime_float, patch_kg);
const pig_eats = 12.0 / @as(comptime_float, patch_kg);
const weight = @import("../dinosaurs/dino_damage.zig");
const goat_meat = weight.goat_kg * weight.edible;
const hog_meat = weight.hog_kg * weight.edible;
const patch_kg = @import("../wildlife/wild_plants.zig").patch_kg;

pub const Population = struct {
    registry: Registry,
    herd: dinos.DinoBatch,

    /// A new island has no captured tuning tables. Seed both sides of the
    /// animal kernel from the same constants park_dinos.gd and park_prey.gd
    /// export. The first checkpoint carries them like any other park.
    pub fn empty(alloc: std.mem.Allocator) !Population {
        var herd = try dinos.DinoBatch.empty(&.{});
        const k = herd.kernel;
        const sp = park.spatial;
        k.tune = .{
            .Game_DAY_LENGTH = 480,
            // scripts/entities/stock.gd
            .Stock_YOUNG_SIZE = 0.45,
            .Stock_HUNGER_DAYS = 1.5,
            .Stock_THIRST_DAYS = 1.5,
            .Stock_MEAL_DAYS = 0.25,
            .Stock_DRINK_TIME = @import("../dinosaurs/needs.zig").drink_s,
            .Stock_STARVE_DAYS = 2,
            .Stock_PARCH_DAYS = 1,
            .Stock_HEAL_DAYS = 1,
            .Stock_WATER_REACH = 240,
            .Stock_SENSE = 32,
            .Stock_HERD_SEEN = 16,
            .Stock_ROUTE_MOST = 160,
            .Stock_RELAY_REACH = 14,
            .Stock_RELAY_HOPS = 3,
            .Stock_WARY = 6,
            .Stock_BOLT_REACH = 9,
            .Stock_COMPANY_REACH = 20,
            .Stock_COMPANY_SIGHT = 1.25,
            .Stock_BOLT_WITH = 14,
            .Stock_CURIOUS_LOOK = 14,
            .Stock_WILD_WARY = 30,
            .Stock_TRAFFIC = 14,
            // scripts/livestock.gd
            .Livestock_REGROW_DAYS = 12,
            .Livestock_PATCH = 4,
            // scripts/entities/dinosaur.gd
            .Dinosaur_STALK_SEEN = 0.55,
            .Dinosaur_NIGHT_SIGHT = 0.6,
            .Dinosaur_NIGHT_BURN = 0.5,
            .Dinosaur_DESPERATE = 0.8,
            .Dinosaur_DESPERATE_REST = 3,
            .Dinosaur_LAME_HEAL = 0.5,
            .Dinosaur_LAME_SLOW = 0.6,
            .Dinosaur_STAGGER_SLOW = 0.85,
            .Dinosaur_STALK_PACE = 0.85,
            .Dinosaur_QUICK_LEAST = 1,
            .Dinosaur_QUICK_MOST = 5,
            .Dinosaur_BRAKE = 1.6,
            .Dinosaur_STRIDE = 0.9,
            .Dinosaur_STEER = 0.45,
            .Dinosaur_POSE_NEAR = 70,
            .Dinosaur_POSE_FULL = 160,
        };
        // Stock.KINDS has movement and feeding in the native kernel and
        // life, health and meat on the host side.
        k.kinds[sp.GOAT] = .{ .walk = 1, .run = 5, .mature = 3, .alarm = 18, .eat = goat_eats };
        k.kinds[sp.PIG] = .{ .walk = 0.8, .run = 4.3, .mature = 3, .alarm = 12, .eat = pig_eats, .tusks = 1 };
        herd.stock.kinds[sp.GOAT] = .{ .meat_kg = goat_meat, .hp = 40, .life_min = 48, .life_max = 72 };
        herd.stock.kinds[sp.PIG] = .{ .meat_kg = hog_meat, .hp = 70, .life_min = 30, .life_max = 40 };
        return .{ .registry = Registry.init(alloc), .herd = herd };
    }

    pub fn init(input: format.Capture, batch: *const GuestBatch, alloc: std.mem.Allocator) !Population {
        var registry = try Registry.restore(input.entities, alloc);
        errdefer registry.deinit();
        var herd = if (input.kind == .save) try dinos.DinoBatch.restore(input.dinos) else try dinos.DinoBatch.init(input.dinos);
        errdefer herd.deinit();
        if (input.kind == .save) {
            const k = herd.kernel;
            // A save carries the appetites and weights it was made with. These
            // are today's.
            k.kinds[park.spatial.GOAT].eat = goat_eats;
            k.kinds[park.spatial.PIG].eat = pig_eats;
            herd.stock.kinds[park.spatial.GOAT].meat_kg = goat_meat;
            herd.stock.kinds[park.spatial.PIG].meat_kg = hog_meat;
            for (k.d_live, 0..) |live, id| {
                if (live != 0) @import("../dinosaurs/hatch.zig").refit(&herd.plans[id].growth, k.dinoRow(id));
            }
        }
        var result = Population{ .registry = registry, .herd = herd };
        try result.validate(batch);
        return result;
    }

    pub fn deinit(self: *Population) void {
        self.herd.deinit();
        self.registry.deinit();
    }

    /// Catch internally valid sections taken from different ticks or parks.
    pub fn validate(self: *Population, batch: *const GuestBatch) !void {
        const reg = &self.registry;
        const k = &batch.kernel;
        const herd = self.herd.kernel;
        if (reg.slots(.guest) != batch.slots or reg.slots(.dinosaur) != self.herd.slots or
            reg.count(.guest) != k.table.used or reg.count(.dinosaur) != herd.dinos.used) return error.EntityRowsMismatch;
        for (k.live, 0..) |live, i| {
            if (live == 0) continue;
            const h = reg.handle(.guest, i) orelse return error.MissingGuest;
            const e = reg.get(h).?;
            const row = k.d[i * g.ROW ..][0..g.ROW];
            if (row[g.SX] != e.x or row[g.SY] != e.y or row[g.SZ] != e.z) return error.GuestPositionMismatch;
            for ([_]usize{ g.LEADER, g.STANDBY }, [_]?Handle{ e.leader, e.standby }) |field, link| {
                // A vacant row must never be mistaken for an absent link.
                // It can have a new owner after the next admission.
                if (link) |other| {
                    if (other.kind != .guest or !reg.contains(other) or
                        row[field] != @as(f64, @floatFromInt(other.index))) return error.GuestLinkMismatch;
                } else if (row[field] != -1) return error.GuestLinkMismatch;
            }
        }
        for (herd.d_live, 0..) |live, i| {
            if (live == 0) continue;
            const h = reg.handle(.dinosaur, i) orelse return error.MissingDinosaur;
            const e = reg.get(h).?;
            const d = herd.dinoRow(i);
            if (d.number != @as(f64, @floatFromInt(e.number)) or d.x != e.x or d.y != e.y or d.z != e.z)
                return error.DinosaurMismatch;
        }
        const words = reg.trafficCount() * g.Traffic.width;
        if (batch.traffic.len() != words) return error.TrafficMismatch;
        const records = try reg.alloc.alloc(f64, words);
        defer reg.alloc.free(records);
        try reg.writeTraffic(records);
        if (!std.mem.eql(f64, records, batch.traffic.items())) return error.TrafficMismatch;
    }

    pub fn traffic(self: *const Population, batch: *GuestBatch) !void {
        batch.traffic.resize(self.registry.trafficCount() * g.Traffic.width);
        try self.registry.writeTraffic(batch.traffic.itemsMut());
    }

    /// Finish the tick once all movement and feeding jobs have joined. The
    /// saved velocity is over the most recent tick, independent of frame rate.
    pub fn sync(self: *Population, batch: *GuestBatch) !void {
        const reg = &self.registry;
        const k = &batch.kernel;
        for (k.live, 0..) |live, i| {
            if (live == 0) continue;
            const row = k.d[i * g.ROW ..][0..g.ROW];
            move(reg.get(reg.handle(.guest, i).?).?, row[g.SX], row[g.SY], row[g.SZ]);
        }
        for (self.herd.kernel.d_live, 0..) |live, i| {
            if (live == 0) continue;
            const h = reg.handle(.dinosaur, i) orelse return error.MissingDinosaur;
            const d = self.herd.kernel.dinoRow(i);
            // A carcass can feed several hunters in one tick. Release it only
            // after the last bite or spoilage, using the normal teardown so
            // targets are cleared before the row can be reused.
            if (d.has(park.spatial.DEAD) and !d.has(park.spatial.CARRIED) and self.herd.plans[i].meat_kg == 0) {
                if (!try self.remove(batch, h)) return error.MissingDinosaur;
                continue;
            }
            move(reg.get(h).?, d.x, d.y, d.z);
        }
    }

    fn move(e: *Entity, x: f64, y: f64, z: f64) void {
        e.vx = (x - e.x) / dt;
        e.vz = (z - e.z) / dt;
        e.x = x;
        e.y = y;
        e.z = z;
    }

    /// New guests enter as solo walkers. Set their party only after all
    /// members have their own handles.
    pub fn admit(self: *Population, batch: *GuestBatch, e: Entity) !Handle {
        if (e.leader != null or e.standby != null or e.vehicle != null) return error.InvalidGuestParty;
        const k = &batch.kernel;
        const id = k.add();
        errdefer k.remove(id);
        const i: usize = @intCast(id);
        const h = try self.registry.createAt(.guest, i, e);
        batch.slots = @max(batch.slots, i + 1);
        const row = k.d[i * g.ROW ..][0..g.ROW];
        row[g.SX] = e.x;
        row[g.SY] = e.y;
        row[g.SZ] = e.z;
        row[g.PX] = e.x;
        row[g.PY] = e.y;
        row[g.PZ] = e.z;
        row[g.FLAGS] = g.USED | g.IN_PARK;
        row[g.ROUTE_VER] = batch.version;
        return h;
    }

    pub fn hatch(self: *Population, row: park.animals.Dino, plan: dinos.Plan) !Handle {
        if (!(row.number >= 0 and row.number <= std.math.maxInt(u32))) return error.InvalidDinoNumber;
        const slots = self.herd.slots;
        const i = try self.herd.add(row, plan);
        errdefer {
            self.herd.remove(i) catch unreachable;
            self.herd.slots = slots;
        }
        return self.registry.createAt(.dinosaur, i, .{
            .number = @intFromFloat(row.number),
            .x = row.x,
            .y = row.y,
            .z = row.z,
        });
    }

    /// Vehicle.dismiss sends tour groups to the entrance and lets bus riders
    /// off at the bus. A missing stop or a vehicle between stops needs the
    /// nearest usable path. A footbridge counts at deck height, a road does not.
    fn landing(m: *const park.map.Map, x: i64, z: i64, visitors: bool) ?Vector3 {
        if (visitors) {
            if (!m.isVisitorCell(x, z)) return null;
            // Use the gate's connected paths when the park has an open gate.
            const gate = m.gate[0];
            if (!m.regions_dirty and gate >= 0 and m.reach[@intCast(gate)] != 0 and
                m.reach[m.index(x, z)] == 0) return null;
        } else if (!m.isStaffCell(x, z)) return null;
        if (m.isRoad(x, z) and !m.isOver(x, z)) return null;
        const p = m.cellCenter(x, z);
        const y: f32 = @floatCast(p.y);
        if (!(y >= m.waterY(p.x, p.z) and @abs(y) <= 1e9)) return null;
        return .{ .x = @floatCast(p.x), .y = y, .z = @floatCast(p.z) };
    }

    fn dropOff(vehicle: *const Entity, visitors: bool) !Vector3 {
        const m = &park.world.get().map;
        if (!m.hasCells() or !m.hasHeights()) return error.NoSafeDropOff;
        const gate = m.gate[0];
        if (vehicle.role == .tour and gate >= 0) {
            if (landing(m, @mod(gate, m.n), @divTrunc(gate, m.n), visitors)) |p| return p;
        }
        const at = m.cellOf(vehicle.x, vehicle.z);
        if (landing(m, at.x, at.z, visitors)) |p| return p;
        var nearest: ?Vector3 = null;
        var best = std.math.inf(f64);
        for (0..m.flags.len) |i| {
            const id: i64 = @intCast(i);
            const p = landing(m, @mod(id, m.n), @divTrunc(id, m.n), visitors) orelse continue;
            const dx = p.x - vehicle.x;
            const dz = p.z - vehicle.z;
            const distance = dx * dx + dz * dz;
            if (distance < best) {
                nearest = p;
                best = distance;
            }
        }
        return nearest orelse error.NoSafeDropOff;
    }

    /// Resolve the entire load before changing a rider or releasing the vehicle.
    /// Patients and transported dinosaurs need handoff logic outside this host.
    /// Leave those vehicles intact, along with their traffic and all passengers.
    fn unload(self: *Population, batch: *GuestBatch, h: Handle) !void {
        const reg = &self.registry;
        const vehicle = reg.get(h).?;
        const k = &batch.kernel;
        var riders: std.ArrayList(Handle) = .empty;
        defer riders.deinit(reg.alloc);
        var visitors = false;
        for ([_]entities.Kind{ .guest, .staff, .dinosaur }) |kind| {
            for (0..reg.slots(kind)) |i| {
                const rider = reg.handle(kind, i) orelse continue;
                const carrier = reg.get(rider).?.vehicle orelse continue;
                if (!carrier.eql(h)) continue;
                if (kind == .dinosaur) return error.DinosaurInTransit;
                if (kind == .guest) {
                    if (!k.table.isLive(i)) return error.MissingGuest;
                    if (vehicle.role == .medic or k.flagOf(rider.index, g.DOWN | g.DEAD) != 0 or
                        k.getF(rider.index, g.STATE) == g.S_DOWN) return error.PassengerRequiresCare;
                    visitors = true;
                }
                try riders.append(reg.alloc, rider);
            }
        }
        const drop = if (riders.items.len > 0) try dropOff(vehicle, visitors) else Vector3{};
        // Prepare traffic without this vehicle. Validation of another vehicle
        // can fail, so keep the original buffer and visibility until it succeeds.
        var next_traffic = park.storage.host.PackedFloat64Array.init();
        errdefer next_traffic.deinit();
        {
            const visible = vehicle.visible;
            vehicle.visible = false;
            defer vehicle.visible = visible;
            next_traffic.resize(reg.trafficCount() * g.Traffic.width);
            try reg.writeTraffic(next_traffic.itemsMut());
        }
        for (riders.items) |rider| {
            const e = reg.get(rider).?;
            e.visible = true;
            e.x = drop.x;
            e.y = drop.y;
            e.z = drop.z;
            e.vx = 0;
            e.vz = 0;
            if (rider.kind != .guest) continue;
            const id = rider.index;
            k.place(id, &drop);
            k.clearRoute(id);
            k.setOpening(id, 0);
            k.setFlag(id, g.HIDDEN | g.BUS_WALK | g.FIRM | g.POSED | g.SPECIAL | g.PACING, 0);
            k.setFlag(id, g.IN_PARK, 1);
            k.setF(id, g.STATE, g.S_WALK);
            k.setF(id, g.WAIT, 0);
            k.setF(id, g.ROUTE_VER, batch.version);
        }
        batch.traffic.deinit();
        batch.traffic = next_traffic;
    }

    pub fn remove(self: *Population, batch: *GuestBatch, h: Handle) !bool {
        if (!self.registry.contains(h)) return false;
        switch (h.kind) {
            .guest => {
                const k = &batch.kernel;
                k.remove(h.index);
                // Break row links before this index can name another visitor.
                for (k.live, 0..) |live, i| {
                    if (live == 0) continue;
                    const row = k.d[i * g.ROW ..][0..g.ROW];
                    for ([_]usize{ g.LEADER, g.STANDBY }) |field| {
                        if (row[field] == @as(f64, @floatFromInt(h.index))) row[field] = -1;
                    }
                }
            },
            .dinosaur => try self.herd.remove(h.index),
            .vehicle => try self.unload(batch, h),
            .staff => {},
        }
        return self.registry.remove(h);
    }
};

test {
    _ = @import("population_test.zig");
}

test "empty island survives reload and accepts its first visitor and hatchling" {
    const t = std.testing;
    const save = @import("../../saves/save.zig");
    defer park.world.shutdown();
    try @import("../dinosaurs/dino_test.zig").plainMap();
    const start = format.Capture{
        .kind = .save,
        .seed = 6,
        .tick = 0,
        .time = .{},
        .graph_version = 7,
        .map = "map",
        .scenery = "\x00\x00\x00\x00",
        .routes = &.{},
        .guests = &.{},
    };
    try t.expectError(error.InvalidGuestHeader, GuestBatch.empty((1 << 53) + 1));
    const bytes = blk: {
        var guests = try GuestBatch.empty(start.graph_version);
        defer guests.deinit();
        var empty = try Population.empty(t.allocator);
        defer empty.deinit();
        try empty.validate(&guests);
        for ([_]entities.Kind{ .guest, .dinosaur, .staff, .vehicle }) |kind| {
            try t.expectEqual(0, empty.registry.slots(kind));
            try t.expectEqual(0, empty.registry.count(kind));
        }
        try t.expectEqual(0, empty.herd.stock.slots);
        try t.expectEqual(0, guests.traffic.len());
        // A save from before the weights of 2026-12-24 takes today's.
        const kinds = empty.herd.stock.kinds;
        empty.herd.stock.kinds[park.spatial.PIG].meat_kg = 90;
        const old = try save.encode(t.allocator, start, start.time, &empty.registry, &guests, &empty.herd);
        defer t.allocator.free(old);
        const before = try format.Capture.parse(old);
        var again = try GuestBatch.restore(before.guests);
        defer again.deinit();
        var updated = try Population.init(before, &again, t.allocator);
        defer updated.deinit();
        try t.expectEqual(hog_meat, updated.herd.stock.kinds[park.spatial.PIG].meat_kg);
        empty.herd.stock.kinds = kinds;
        break :blk try save.encode(t.allocator, start, start.time, &empty.registry, &guests, &empty.herd);
    };
    defer t.allocator.free(bytes);
    const loaded = try format.Capture.parse(bytes);
    const populated = blk: {
        var guests = try GuestBatch.restore(loaded.guests);
        defer guests.deinit();
        var p = try Population.init(loaded, &guests, t.allocator);
        defer p.deinit();
        try t.expectEqual(7, guests.version);
        try t.expectEqual(3, guests.starts);
        try t.expectEqual(8, guests.budget);
        try t.expectEqual(0.5, guests.every);
        try t.expectEqual(0.6, guests.space);
        try t.expectEqual(0.36, guests.most);
        try t.expectEqual(160, p.herd.kernel.tune.Stock_ROUTE_MOST);
        try t.expectEqual(0.55, p.herd.kernel.tune.Dinosaur_STALK_SEEN);
        try t.expectEqual(45, p.herd.stock.kinds[park.spatial.GOAT].meat_kg);
        try t.expectEqual(hog_meat, p.herd.stock.kinds[park.spatial.PIG].meat_kg);
        try t.expectEqual(4.3, p.herd.kernel.kinds[park.spatial.PIG].run);
        const again = try save.encode(t.allocator, loaded, loaded.time, &p.registry, &guests, &p.herd);
        defer t.allocator.free(again);
        try t.expectEqualSlices(u8, bytes, again);
        const visitor = try p.admit(&guests, .{ .x = 5, .z = 7 });
        const hatchling = try p.hatch(dinos.defaultRow(), .{});
        try t.expectEqual(0, visitor.index);
        try t.expectEqual(0, hatchling.index);
        try t.expectEqual(7, guests.kernel.getF(visitor.index, g.ROUTE_VER));
        try p.validate(&guests);
        break :blk try save.encode(t.allocator, loaded, loaded.time, &p.registry, &guests, &p.herd);
    };
    defer t.allocator.free(populated);
    const current = try format.Capture.parse(populated);
    var guests = try GuestBatch.restore(current.guests);
    defer guests.deinit();
    var p = try Population.init(current, &guests, t.allocator);
    defer p.deinit();
    try t.expectEqual(1, p.registry.count(.guest));
    try t.expectEqual(1, p.registry.count(.dinosaur));
    try t.expectEqual(5, guests.kernel.getF(0, g.SX));
}

test "population: feral hogs weigh what real ones do, sows and piglets less" {
    const t = std.testing;
    var p = try Population.empty(t.allocator);
    defer p.deinit();
    const b = &p.herd;
    var a = park.animals.defaultStock();
    a.kind = park.spatial.PIG;
    try t.expectApproxEqAbs(80, weight.stockMass(b, &a), 0.1);
    a.put(park.animals.SF.SF_MALE, true);
    try t.expectApproxEqAbs(91, weight.stockMass(b, &a), 0.1);
    try t.expectApproxEqAbs(0.75 * 91, weight.stockMeat(b, &a), 0.1);
    a.growth = 0;
    const piglet = weight.stockMass(b, &a);
    try t.expect(piglet > 5 and piglet < 10);
    a.kind = park.spatial.GOAT;
    a.growth = 1;
    try t.expectApproxEqAbs(60, weight.stockMass(b, &a), 1e-9);
}
