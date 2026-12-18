//! The standalone population. A guest or dinosaur index is its kernel row,
//! including holes. A handle names one lifetime in that row. Staff and
//! vehicles have their own pools in Staff.sim_tick and Drive.all order.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Reader = std.Io.Reader;
const Writer = std.Io.Writer;

pub const Kind = enum(u8) { guest, dinosaur, staff, vehicle };
const Traffic = @import("park").guests.Traffic;
const limits = std.enums.EnumArray(Kind, u32).init(.{
    .guest = 32768,
    .dinosaur = 8192,
    .staff = 32768,
    .vehicle = 8192,
});

// DPENTITY pool order and the corresponding kind bytes in saved handles.
const pool_order = [_]Kind{ .guest, .dinosaur, .staff, .vehicle };
comptime {
    if (pool_order.len != std.enums.values(Kind).len) @compileError("Missing DPENTITY pool");
    for (pool_order, 0..) |kind, i| {
        if (@backingInt(kind) != i) @compileError("Changed DPENTITY kind byte");
    }
}

// Keep this order in park_entities.gd. Crew vehicles represent their posts,
// walkers and off-duty commuters have their own staff rows.
pub const Role = enum(u16) {
    none,
    cleaner,
    gardener,
    surveyor,
    guard,
    manager,
    paleontologist,
    commuter,
    ranger,
    maintenance,
    tour,
    bus,
    old_truck,
    medic,
    security,
    helicopter,
};

pub const Handle = struct {
    kind: Kind,
    index: u32,
    generation: u32,

    pub fn eql(a: Handle, b: Handle) bool {
        return a.kind == b.kind and a.index == b.index and a.generation == b.generation;
    }

    // Null is the all-zero word. Active generations start at one.
    fn encode(value: ?Handle) u64 {
        const h = value orelse return 0;
        return @as(u64, h.generation) << 32 | @as(u64, @backingInt(h.kind)) << 24 | h.index;
    }

    fn decode(bits: u64) !?Handle {
        if (bits == 0) return null;
        return .{
            .generation = @intCast(bits >> 32),
            .kind = std.enums.fromInt(Kind, @as(u8, @truncate(bits >> 24))) orelse return error.InvalidEntityLink,
            .index = @intCast(bits & 0xffffff),
        };
    }
};

pub const Entity = struct {
    // The game's visitor or dinosaur number, independent of the kernel row.
    number: u32 = 0,
    role: Role = .none,
    visible: bool = true,
    x: f64 = 0,
    y: f64 = 0,
    z: f64 = 0,
    vx: f64 = 0,
    vz: f64 = 0,
    half_width: f64 = 0,
    leader: ?Handle = null,
    standby: ?Handle = null,
    vehicle: ?Handle = null,
    target: ?Handle = null,

    fn check(e: Entity, registry: *const Registry, kind: Kind, index: usize) !void {
        for ([_]f64{ e.x, e.y, e.z, e.vx, e.vz, e.half_width }) |v| {
            if (!std.math.isFinite(v) or @abs(v) > 1e9) return error.InvalidEntityMotion;
        }
        if (e.half_width < 0 or e.half_width > 32 or (kind != .vehicle and e.half_width != 0))
            return error.InvalidEntityMotion;
        if (e.role != .none) {
            const walker = @backingInt(e.role) <= @backingInt(Role.commuter);
            if (kind != (if (walker) Kind.staff else Kind.vehicle)) return error.InvalidEntityRole;
        }
        for ([_]?Handle{ e.leader, e.standby }) |link| {
            if (link) |h| if (kind != .guest or h.kind != .guest) return error.InvalidEntityLink;
        }
        if (e.vehicle) |h| if (kind == .vehicle or h.kind != .vehicle) return error.InvalidEntityLink;
        for ([_]?Handle{ e.leader, e.standby, e.vehicle, e.target }) |link| {
            const h = link orelse continue;
            if ((h.kind == kind and h.index == index) or !registry.contains(h)) return error.InvalidEntityLink;
        }
    }

    fn detach(e: *Entity, old: Handle) void {
        for ([_]*?Handle{ &e.leader, &e.standby, &e.vehicle, &e.target }) |link| {
            if (link.*) |h| if (h.eql(old)) {
                link.* = null;
            };
        }
    }
};

const none = std.math.maxInt(u32);
const occupied = none - 1;
const retired = none - 2;
const Slot = struct {
    generation: u32 = 1,
    next: u32 = none,
    entity: Entity = undefined,
};

// Free indices stay in ascending order, matching the kernel's lowest free
// row rule. Store the head and every link, including leading and trailing
// holes. At the end of generation space retire the slot permanently.
const Pool = struct {
    rows: std.ArrayList(Slot) = .empty,
    first: u32 = none,
    used: u32 = 0,

    fn linkTo(self: *Pool, index: usize) *u32 {
        var link = &self.first;
        while (link.* < index) link = &self.rows.items[link.*].next;
        return link;
    }

    fn reserve(self: *Pool, alloc: Allocator, index: usize) !*Slot {
        const n = self.rows.items.len;
        if (index >= n) {
            try self.rows.resize(alloc, index + 1);
            if (index != n) {
                self.linkTo(n).* = @intCast(n);
                for (self.rows.items[n..index], n..) |*slot, i| {
                    slot.* = .{ .next = if (i + 1 == index) none else @intCast(i + 1) };
                }
            }
            self.rows.items[index] = .{};
        } else {
            const next = self.rows.items[index].next;
            if (next == occupied) return error.EntitySlotInUse;
            if (next == retired) return error.EntitySlotRetired;
            self.linkTo(index).* = next;
        }
        self.used += 1;
        self.rows.items[index].next = occupied;
        return &self.rows.items[index];
    }
};

pub const Registry = struct {
    alloc: Allocator,
    pools: [pool_order.len]Pool = @splat(.{}),

    pub fn init(alloc: Allocator) Registry {
        return .{ .alloc = alloc };
    }

    pub fn deinit(self: *Registry) void {
        for (&self.pools) |*p| p.rows.deinit(self.alloc);
    }

    pub fn slots(self: *const Registry, kind: Kind) usize {
        return self.pools[@backingInt(kind)].rows.items.len;
    }

    pub fn count(self: *const Registry, kind: Kind) usize {
        return self.pools[@backingInt(kind)].used;
    }

    pub fn handle(self: *const Registry, kind: Kind, index: usize) ?Handle {
        const rows = self.pools[@backingInt(kind)].rows.items;
        if (index >= rows.len or rows[index].next != occupied) return null;
        return .{ .kind = kind, .index = @intCast(index), .generation = rows[index].generation };
    }

    pub fn contains(self: *const Registry, h: Handle) bool {
        return h.eql(self.handle(h.kind, h.index) orelse return false);
    }

    /// The pointer is valid until the next create or remove in this pool.
    pub fn get(self: *Registry, h: Handle) ?*Entity {
        if (!self.contains(h)) return null;
        return &self.pools[@backingInt(h.kind)].rows.items[h.index].entity;
    }

    pub fn read(self: *const Registry, h: Handle) ?*const Entity {
        if (!self.contains(h)) return null;
        return &self.pools[@backingInt(h.kind)].rows.items[h.index].entity;
    }

    pub fn create(self: *Registry, kind: Kind, entity: Entity) !Handle {
        const p = &self.pools[@backingInt(kind)];
        return self.createAt(kind, if (p.first == none) p.rows.items.len else p.first, entity);
    }

    /// Claim a specific kernel row without renumbering any existing owner.
    pub fn createAt(self: *Registry, kind: Kind, index: usize, entity: Entity) !Handle {
        if (index >= limits.get(kind)) return error.EntityLimit;
        try entity.check(self, kind, index);
        const slot = try self.pools[@backingInt(kind)].reserve(self.alloc, index);
        slot.entity = entity;
        return .{ .kind = kind, .index = @intCast(index), .generation = slot.generation };
    }

    pub fn remove(self: *Registry, h: Handle) bool {
        if (!self.contains(h)) return false;
        const p = &self.pools[@backingInt(h.kind)];
        const slot = &p.rows.items[h.index];
        if (slot.generation == std.math.maxInt(u32)) {
            slot.next = retired;
        } else {
            const link = p.linkTo(h.index);
            slot.next = link.*;
            link.* = h.index;
            slot.generation += 1;
        }
        p.used -= 1;
        for (&self.pools) |*pool| {
            for (pool.rows.items) |*s| if (s.next == occupied) s.entity.detach(h);
        }
        return true;
    }

    pub fn trafficCount(self: *const Registry) usize {
        var n: usize = 0;
        for (self.pools[@backingInt(Kind.vehicle)].rows.items) |*s| {
            if (s.next == occupied and s.entity.visible and s.entity.role != .helicopter) n += 1;
        }
        return n;
    }

    /// ParkSim._traffic, in vehicle slot order. Hidden vehicles keep their ID.
    pub fn writeTraffic(self: *const Registry, dest: []f64) !void {
        if (dest.len != self.trafficCount() * Traffic.width) return error.InvalidTrafficLength;
        var i: usize = 0;
        for (self.pools[@backingInt(Kind.vehicle)].rows.items, 0..) |*s, index| {
            if (s.next != occupied or !s.entity.visible or s.entity.role == .helicopter) continue;
            const e = &s.entity;
            try e.check(self, .vehicle, index);
            inline for (Traffic.fields, 0..) |field, lane| dest[i + lane] = @field(e, field);
            i += Traffic.width;
        }
    }

    pub fn writeState(self: *const Registry, out: *Writer) !void {
        try out.writeAll(magic);
        for (&self.pools, pool_order) |*p, kind| {
            const header: Header = .{ .slots = @intCast(p.rows.items.len), .live = p.used, .first = p.first };
            try out.writeStruct(header, .little);
            for (p.rows.items, 0..) |*slot, index| {
                try out.writeInt(Generation, slot.generation, .little);
                try out.writeInt(Next, slot.next, .little);
                if (slot.next != occupied) continue;
                try slot.entity.check(self, kind, index);
                try out.writeStruct(Row.encode(slot.entity), .little);
            }
        }
    }

    pub fn restore(bytes: []const u8, alloc: Allocator) !Registry {
        var in = Reader.fixed(bytes);
        if (!std.mem.eql(u8, try in.take(magic.len), magic)) return error.UnknownEntityFormat;
        var r = init(alloc);
        errdefer r.deinit();
        for (&r.pools, pool_order) |*p, kind| {
            const h = try in.takeStruct(Header, .little);
            if (h.slots > limits.get(kind) or h.live > h.slots) return error.EntityLimit;
            var rows = Reader.fixed(try in.take(h.slots * slot_prefix_bytes + h.live * @sizeOf(Row)));
            try p.rows.resize(alloc, h.slots);
            p.first = h.first;
            var free = h.first;
            for (p.rows.items, 0..) |*s, i| {
                s.generation = try rows.takeInt(Generation, .little);
                if (s.generation == 0) return error.InvalidGeneration;
                s.next = try rows.takeInt(Next, .little);
                switch (s.next) {
                    occupied => {
                        const row = try rows.takeStruct(Row, .little);
                        s.entity = try row.decode();
                        p.used += 1;
                    },
                    retired => if (s.generation != std.math.maxInt(u32)) return error.InvalidGeneration,
                    else => {
                        if (free != i) return error.InvalidFreeList;
                        free = s.next;
                    },
                }
            }
            if (free != none) return error.InvalidFreeList;
            if (p.used != h.live or rows.bufferedLen() != 0) return error.InvalidEntityCount;
        }
        if (in.bufferedLen() != 0) return error.TrailingEntityData;
        // References may point at later pools or higher numbered rows.
        for (&r.pools, pool_order) |*p, kind| {
            for (p.rows.items, 0..) |*s, i| if (s.next == occupied) try s.entity.check(&r, kind, i);
        }
        return r;
    }
};

// All numbers little endian. Each pool header is followed by its slots.
// A slot has two u32s (generation, next) plus a Row only when occupied.
const magic = "DPENTITY";
const Generation = @FieldType(Slot, "generation");
const Next = @FieldType(Slot, "next");
const slot_prefix_bytes = @sizeOf(Generation) + @sizeOf(Next);
const Header = extern struct { slots: u32, live: u32, first: u32 };
const Row = extern struct {
    number: u32,
    role: u16,
    visible: u16,
    motion: [6]f64,
    refs: [4]u64,

    fn encode(e: Entity) Row {
        return .{
            .number = e.number,
            .role = @backingInt(e.role),
            .visible = @intFromBool(e.visible),
            .motion = .{ e.x, e.y, e.z, e.vx, e.vz, e.half_width },
            .refs = .{ Handle.encode(e.leader), Handle.encode(e.standby), Handle.encode(e.vehicle), Handle.encode(e.target) },
        };
    }

    fn decode(row: Row) !Entity {
        return .{
            .number = row.number,
            .role = std.enums.fromInt(Role, row.role) orelse return error.InvalidEntityRole,
            .visible = switch (row.visible) {
                1 => true,
                0 => false,
                else => return error.InvalidVisibility,
            },
            .x = row.motion[0],
            .y = row.motion[1],
            .z = row.motion[2],
            .vx = row.motion[3],
            .vz = row.motion[4],
            .half_width = row.motion[5],
            .leader = try Handle.decode(row.refs[0]),
            .standby = try Handle.decode(row.refs[1]),
            .vehicle = try Handle.decode(row.refs[2]),
            .target = try Handle.decode(row.refs[3]),
        };
    }
};

comptime {
    std.debug.assert(@sizeOf(Header) == 12 and @sizeOf(Row) == 88);
}

test {
    _ = @import("entity_test.zig");
}
