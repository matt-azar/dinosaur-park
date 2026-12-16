//! The registry names residents. Guest and dinosaur kernels remain authoritative
//! for movement. Change membership between ticks, after outstanding jobs finish.
const std = @import("std");
const park = @import("park");
const g = park.guests;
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
                const actual = if (row[field] < 0) null else reg.handle(.guest, @intFromFloat(row[field]));
                if (!std.meta.eql(link, actual)) return error.GuestLinkMismatch;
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

    /// Keep positions in handles in step with the authoritative rows. The saved
    /// velocity is over the most recent whole tick, independent of frame rate.
    pub fn sync(self: *Population, batch: *const GuestBatch) void {
        const reg = &self.registry;
        const k = &batch.kernel;
        for (k.live, 0..) |live, i| {
            if (live == 0) continue;
            const row = k.d[i * g.ROW ..][0..g.ROW];
            move(reg.get(reg.handle(.guest, i).?).?, row[g.SX], row[g.SY], row[g.SZ]);
        }
        for (self.herd.kernel.d_live, 0..) |live, i| {
            if (live == 0) continue;
            const d = self.herd.kernel.dinoRow(i);
            move(reg.get(reg.handle(.dinosaur, i).?).?, d.x, d.y, d.z);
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
            .vehicle, .staff => {},
        }
        const removed = self.registry.remove(h);
        if (h.kind == .vehicle) try self.traffic(batch);
        return removed;
    }
};

test {
    _ = @import("population_test.zig");
}
