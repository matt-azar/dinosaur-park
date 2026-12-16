//! The registry names residents. Guest and dinosaur kernels remain authoritative
//! for movement. Change membership between ticks, after outstanding jobs finish.
const std = @import("std");
const park = @import("park");
const g = park.guests;
const Vector3 = park.storage.host.Vector3;
const format = @import("format.zig");
const GuestBatch = @import("guests.zig").GuestBatch;
const dinos = @import("dinos.zig");
const entities = @import("entities.zig");
const Handle = entities.Handle;
const Entity = entities.Entity;
const Registry = entities.Registry;
const dt = @import("clock.zig").TICK;

pub const Population = struct {
    registry: Registry,
    herd: dinos.DinoBatch,

    pub fn init(input: format.Capture, batch: *const GuestBatch, alloc: std.mem.Allocator) !Population {
        var registry = try Registry.restore(input.entities, alloc);
        errdefer registry.deinit();
        var herd = if (input.kind == .save) try dinos.DinoBatch.restore(input.dinos) else try dinos.DinoBatch.init(input.dinos);
        errdefer herd.deinit();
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
        const words = reg.trafficCount() * 5;
        if (batch.traffic.len() != words) return error.TrafficMismatch;
        const records = try reg.alloc.alloc(f64, words);
        defer reg.alloc.free(records);
        try reg.writeTraffic(records);
        if (!std.mem.eql(f64, records, batch.traffic.items())) return error.TrafficMismatch;
    }

    pub fn traffic(self: *const Population, batch: *GuestBatch) !void {
        batch.traffic.resize(self.registry.trafficCount() * 5);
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
        if (!(y >= m.water_level and @abs(y) <= 1e9)) return null;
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
            next_traffic.resize(reg.trafficCount() * 5);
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
