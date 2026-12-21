//! Local conditions while a party walks. These small indexes are derived
//! from the guest rows and the current map. Only what a guest remembers
//! (including a fresh alarm) needs to live in a save.
const std = @import("std");
const park = @import("park");
const g = park.guests;
const sp = park.spatial;
const Simulation = @import("../simulation/simulation.zig").Simulation;
const records = @import("visitor_records.zig");
const people = @import("visitor_people.zig");
const services = @import("services.zig");
const HZ = @import("../../integration/clock.zig").HZ;
const Party = records.Party;
const Allocator = std.mem.Allocator;
pub const block_side = 16;
pub const Need = enum(u8) { food, drink, restroom, seat };
pub const Mark = struct { tick: u64, x: f32, z: f32, need: Need };

/// ParkSim.need_marks is a local one-day overlay, cleared on loading.
pub const Marks = struct {
    items: [400]Mark = undefined,
    count: usize = 0,
    head: usize = 0,

    pub fn add(self: *Marks, tick: u64, x: f64, z: f64, need: Need) void {
        self.items[self.head] = .{ .tick = tick, .x = @floatCast(x), .z = @floatCast(z), .need = need };
        self.head = (self.head + 1) % self.items.len;
        self.count = @min(self.items.len, self.count + 1);
    }

    pub fn at(self: *const Marks, i: usize) Mark {
        std.debug.assert(i < self.count);
        return self.items[(self.head + self.items.len - self.count + i) % self.items.len];
    }
};

pub const Alarm = struct {
    x: f64,
    z: f64,
    tick: u64,
    hops: u8,
};

const Garden = struct {
    x: f64,
    z: f64,
    bit: u64,
    care: ?f64,
};

pub fn blocksPerSide() usize {
    return (@as(usize, @intCast(park.world.get().map.n)) + block_side - 1) / block_side;
}

/// GuestKernel.blocks without allocating a PackedInt32Array every tick.
/// Members of one party can be in different 32 m squares.
pub fn countBlocks(s: *const Simulation, side: usize, counts: []u16) void {
    const k = &s.visitors.kernel;
    const inv = 1 / (park.world.get().map.cellSize() * block_side);
    const end: f64 = @floatFromInt(side - 1);
    @memset(counts, 0);
    for (k.live, 0..) |live, i| {
        if (live == 0) continue;
        const row = k.d[i * g.ROW ..][0..g.ROW];
        const flags = g.int(row[g.FLAGS]);
        if (flags & (g.HIDDEN | g.DEAD | g.IN_PARK) != g.IN_PARK) continue;
        const x: usize = @intFromFloat(std.math.clamp(row[g.SX] * inv, 0, end));
        const z: usize = @intFromFloat(std.math.clamp(row[g.SZ] * inv, 0, end));
        counts[z * side + x] += 1;
    }
}

pub const State = struct {
    side: usize = 0,
    crowd: std.ArrayList(u16) = .empty,
    marks: Marks = .{},
    gardens: std.ArrayList(Garden) = .empty,
    alarms: std.ArrayList(Alarm) = .empty,
    // One bit per need, in the order food, drink, toilet and rest.
    available: u8 = 0,
    broken: u8 = 0,

    pub fn deinit(self: *State, a: Allocator) void {
        self.crowd.deinit(a);
        self.gardens.deinit(a);
        self.alarms.deinit(a);
        self.* = .{};
    }

    fn block(self: *const State, at: i32) usize {
        const n: usize = @intCast(park.world.get().map.n);
        const i: usize = @intCast(at);
        return (i / n / block_side) * self.side + (i % n / block_side);
    }

    pub fn cost(self: *const State, at: i32) f64 {
        if (at < 0 or self.side == 0) return 0;
        return @min(1.2, 0.03 * @as(f64, @floatFromInt(self.crowd.items[self.block(at)] -| 8)));
    }

    // Crowd.alarm keeps the first 64 recent alarms. Retain chronological
    // order even if departing parties have changed the active array order.
    fn remember(self: *State, a: std.mem.Allocator, alarm: Alarm) !void {
        const n = self.alarms.items.len;
        if (n == 64 and self.alarms.items[n - 1].tick <= alarm.tick) return;
        if (n < 64) try self.alarms.append(a, alarm);
        var at = self.alarms.items.len - 1;
        while (at != 0 and self.alarms.items[at - 1].tick > alarm.tick) : (at -= 1) {
            self.alarms.items[at] = self.alarms.items[at - 1];
        }
        self.alarms.items[at] = alarm;
    }

    pub fn prepare(self: *State, s: *Simulation) !void {
        const a = s.allocator;
        self.side = blocksPerSide();
        try self.crowd.resize(a, self.side * self.side);
        countBlocks(s, self.side, self.crowd.items);
        self.alarms.clearRetainingCapacity();
        for (s.visits.parties.items) |*p| {
            const n = s.visits.feedback.note(p.leader().index);
            if (n.alarm) |alarm| {
                if (s.time.tick - alarm.tick <= 5 * HZ and alarm.hops < 2) try self.remember(a, alarm);
            }
        }
        const data = s.catalog.?.data();
        self.gardens.clearRetainingCapacity();
        self.available = 0;
        self.broken = 0;
        for (s.buildings.rows.items, s.visits.loads.items) |e, load| {
            if (e.ready > s.time.tick) continue;
            const b = e.definition(data);
            if (e.broken or load.door >= 0) {
                var covers: u8 = 0;
                if (b.supports(.hunger) or b.supports(.meal)) covers |= 1;
                if (b.supports(.thirst) or b.supports(.meal)) covers |= 2;
                if (b.supports(.bladder)) covers |= 4;
                if (b.supports(.rest) or b.supports(.meal)) covers |= 8;
                if (e.broken) self.broken |= covers else self.available |= covers;
            }
            if (b.scenery == null or e.broken) continue;
            const center = @import("../buildings/decks.zig").Frame.init(s, e).origin;
            var slot: usize = 0;
            for (data.buildings[0..e.kind]) |def| slot += @intFromBool(def.scenery != null);
            try self.gardens.append(a, .{
                .x = center[0],
                .z = center[2],
                .bit = @as(u64, 1) << @intCast(@min(slot, 63)),
                .care = if (b.tend) services.gardenCare(s, e.id) else null,
            });
        }
    }
};

fn distance(x: f64, z: f64, tx: f64, tz: f64) f64 {
    const dx = tx - x;
    const dz = tz - z;
    return dx * dx + dz * dz;
}

pub fn spread(s: *Simulation, p: *Party, x: f64, z: f64, direct: bool) bool {
    const events = s.visits.outings.alarms.items;
    if (!direct and events.len == 0) return false;
    const guarded = services.guardNear(s, x, z, 18);
    var hops: u8 = 0;
    if (!direct) {
        if (guarded) return false;
        for (events) |seen| {
            const d2 = distance(x, z, seen.x, seen.z);
            const age = @as(f64, @floatFromInt(s.time.tick - seen.tick)) / HZ;
            if (d2 >= 12 * 12 or age < 0.07 * @sqrt(d2)) continue;
            hops = seen.hops + 1;
            break;
        } else return false;
    }
    for (p.people()) |person| {
        const n = s.visits.feedback.note(person.handle.index);
        n.fear = @max(n.fear, if (direct and !guarded) @as(f64, 1) else 0.5);
        if (guarded) n.record(.saw_guard);
        // As in Visitor._tick, the leader sees the threat and can
        // collapse. The rest of the party follows the evacuation. Use
        // the guard at sighting even if that patrol moves away later.
        if (direct and !guarded and n.alarm == null and person.handle.eql(p.leader())) n.record(.fright_eligible);
        n.alarm = .{ .x = x, .z = z, .tick = s.time.tick, .hops = hops };
    }
    return true;
}

/// A direct sighting sets off a limited wave of panic. Guards calm
/// bystanders. The caller routes frightened parties to the gate.
pub fn notice(s: *Simulation, p: *Party) bool {
    const row = p.members[0].row(&s.visitors);
    if (p.exiting() or g.int(row[g.FLAGS]) & g.HIDDEN != 0 or row[g.STATE] == g.S_RIDE) return false;
    const map = &park.world.get().map;
    const at = people.cell(s, p);
    if (at < 0) return false;
    const x = row[g.SX];
    const z = row[g.SZ];
    const entrance = map.cellCenter(@mod(p.entrance, map.n), @divTrunc(p.entrance, map.n));
    const look = (s.time.tick + p.id) % (2 * HZ) == 0;
    var scenery: u64 = 0;
    var garden: ?f64 = null;
    if (look) for (s.visits.outings.gardens.items) |item| {
        if (distance(x, z, item.x, item.z) > 12 * 12) continue;
        scenery |= item.bit;
        if (garden == null) garden = item.care;
    };
    var wild: usize = 0;
    var danger = s.story.moby.scares(x, z);
    const pop = &s.population.?;
    var near = pop.herd.kernel.index.near(x, z, 28);
    while (near.next()) |item| {
        const d2 = distance(x, z, item.x, item.z);
        if (d2 > 28 * 28) continue;
        if (item.flags & sp.WILD != 0 and d2 <= 16 * 16) wild += 1;
        if (item.kind() != sp.DINO) continue;
        const h = pop.registry.handle(.dinosaur, item.row()) orelse continue;
        if (@import("../wildlife/wildlife.zig").frightens(s, h)) danger = true;
    }
    var dirt: f64 = 0;
    for (s.visits.litter.items) |item| {
        // ParkMap.litter_near gives the central tile full weight and
        // each cardinal neighbour half, saturating at three units.
        const dist = item.distance(map.n, at);
        if (dist <= 1) dirt += @as(f64, @floatFromInt(item.amount)) / (if (dist == 0) @as(f64, 300) else 600);
    }
    const guarded = look and services.protected(s, at);
    const grass = if (services.dirtyGarden(s, at)) std.math.clamp((services.grassLength(s, at) - map.upkeep.untidy_from) / @max(0.001, map.upkeep.untidy_full - map.upkeep.untidy_from), 0, 1) else 0;
    const ease = 1 - 0.96 * 0.96;
    for (p.people()) |person| {
        const n = s.visits.feedback.note(person.handle.index);
        const local = person.row(&s.visitors);
        if (g.int(local[g.FLAGS]) & g.HIDDEN == 0 and local[g.STATE] != g.S_RIDE) {
            const squared = distance(local[g.SX], local[g.SZ], entrance.x, entrance.z);
            if (squared > n.reach * n.reach) n.reach = @sqrt(squared);
        }
        n.noticeLitter(dirt);
        n.scruff += (grass - n.scruff) * ease;
        if (!look) continue;
        n.scenery |= scenery;
        if (garden) |care| if (!n.saw_garden) {
            n.saw_garden = true;
            n.neglected = care < 0.35;
        };
        n.noticeWild(wild);
        if (guarded) n.record(.saw_guard);
    }
    return spread(s, p, x, z, danger);
}

test "open-operate only the earliest 64 panic origins carry along the path" {
    var state = State{};
    defer state.deinit(std.testing.allocator);
    for (0..70) |i| try state.remember(std.testing.allocator, .{ .tick = 70 - i, .x = 1, .z = 2, .hops = 0 });
    try std.testing.expectEqual(64, state.alarms.items.len);
    for (state.alarms.items, 0..) |row, i| try std.testing.expectEqual(i + 1, row.tick);
    try state.remember(std.testing.allocator, .{ .tick = 80, .x = 20, .z = 20, .hops = 0 });
    try std.testing.expectEqual(64, state.alarms.items[63].tick);
}
