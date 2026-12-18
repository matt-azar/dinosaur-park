//! Stable building identities and timers. Rows stay in allocation order.
//! Kind and egg species index the validated catalog embedded in this park.
const std = @import("std");
const catalog = @import("../../integration/catalog.zig");
const Data = catalog.Data;
const Building = catalog.Building;
const Kind = @import("content").building.Kind;
const venue = @import("venue_design.zig");
const codec = @import("../visitors/visitor_codec.zig");
const Allocator = std.mem.Allocator;
const HZ = @import("../../integration/clock.zig").HZ;

pub const limit = 4096;
pub const Site = struct { x: u16, z: u16, rotation: u8 = 0 };
pub const Target = struct { x: u16, z: u16 };
pub const Egg = struct { species: u16, target: ?Target, due: u64 };
const no_target = std.math.maxInt(u16);
const incubators = @import("content").rules.eggs_per_hatchery;
pub const never = std.math.maxInt(u64);
pub const Entry = struct {
    id: u32,
    kind: u16,
    site: Site,
    started: u64,
    ready: u64,
    pair: u32 = 0,
    // Packed in due order. Old saves store the same count (0 or 1).
    eggs: [incubators]?Egg = @splat(null),
    broken: bool = false,
    feeding: bool = true,
    food_theme: venue.Style = .juniper,
    // Events._roll_breakdowns reaches its maximum at 100 customers since
    // the last repair. Wear belongs to the lot even when no crew is hired.
    wear: u8 = 0,
    flight: ?@import("../visitors/attractions.zig").Flight = null,

    pub fn canBreak(e: Entry, data: *const Data) bool {
        return switch (e.definition(data).kind) {
            .shop, .tour, .attraction, .resort => true,
            else => false,
        };
    }

    pub fn breakdownRate(e: Entry) f64 {
        return 0.24 + 0.006 * @as(f64, @floatFromInt(e.wear));
    }

    pub fn fix(e: *Entry) void {
        e.broken = false;
        e.wear = 0;
    }

    pub fn served(e: *Entry, customers: u8) void {
        e.wear = @min(100, e.wear +| customers);
    }

    pub fn definition(e: Entry, data: *const Data) *const Building {
        return &data.buildings[e.kind];
    }

    pub fn displayName(e: Entry, data: *const Data, buf: []u8) ![]const u8 {
        const def = e.definition(data);
        return if (venue.themed(def.id)) try std.fmt.bufPrint(buf, "{s} ({s})", .{ e.food_theme.name(), def.name }) else def.name;
    }

    pub fn size(e: Entry, data: *const Data) [2]u16 {
        const dim = e.definition(data).size;
        return if (e.site.rotation & 1 == 0) dim else .{ dim[1], dim[0] };
    }

    pub fn contains(e: Entry, data: *const Data, x: u16, z: u16) bool {
        const w, const d = e.size(data);
        return x >= e.site.x and x - e.site.x < w and z >= e.site.z and z - e.site.z < d;
    }
};

pub fn constructionTime(b: *const Building) u64 {
    if (b.kind == .hut or b.kind == .lookout) return 0;
    // A short assembly phase proportional to floor area, capped at ten seconds.
    const area = @as(u32, b.size[0]) * b.size[1];
    return HZ * @as(u64, if (b.kind == .dome_entrance) 3 else @min(10, 1 + area / 4));
}

pub fn incubation(data: *const Data) u64 {
    return @max(1, @as(u64, @intFromFloat(@ceil(data.settings.incubation * HZ))));
}

pub fn typeIndex(data: *const Data, id: []const u8) !u16 {
    for (data.buildings, 0..) |b, i| if (std.mem.eql(u8, b.id, id)) return @intCast(i);
    return error.UnknownBuilding;
}

// The codec writes each integer separately, including the Site rotation
// byte. An absent egg target uses two sentinel coordinates on disk.
const lot_fields = .{ "id", "kind", "site", "started", "ready", "pair" };
const EggPayload = struct { species: u16, target: Target, due: u64 };

pub const Table = struct {
    rows: std.ArrayList(Entry) = .empty,
    next_id: u32 = 1,
    open: bool = false,
    next_due: u64 = never, // derived
    // Research.hatchlings is park-wide. No world entity exists until
    // release and waiting animals never occupy an incubator or a lot.
    waiting: [256]u64 = @splat(0), // catalog species limit

    pub fn deinit(self: *Table, a: Allocator) void {
        self.rows.deinit(a);
        self.* = .{};
    }

    pub fn copy(self: *const Table, a: Allocator) !Table {
        var result = self.*;
        result.rows = try self.rows.clone(a);
        return result;
    }

    pub fn index(self: *const Table, id: u32) ?usize {
        var lo: usize = 0;
        var hi = self.rows.items.len;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            const v = self.rows.items[mid].id;
            if (v == id) return mid;
            if (v > id) hi = mid else lo = mid + 1;
        }
        return null;
    }

    pub fn get(self: *const Table, id: u32) ?Entry {
        return self.rows.items[self.index(id) orelse return null];
    }

    pub fn at(self: *const Table, data: *const Data, x: u16, z: u16) ?u32 {
        for (self.rows.items) |e| if (e.contains(data, x, z)) return e.id;
        return null;
    }

    pub fn count(self: *const Table, data: *const Data, kind: Kind, tick: u64) usize {
        var n: usize = 0;
        for (self.rows.items) |e| {
            if (e.ready <= tick and e.definition(data).kind == kind) n += 1;
        }
        return n;
    }

    pub fn reschedule(self: *Table, now: u64) void {
        self.next_due = never;
        for (self.rows.items) |e| {
            if (e.flight) |f| self.next_due = @min(self.next_due, if (f.start > now) f.start else f.end);
            if (e.ready > now) self.next_due = @min(self.next_due, e.ready);
            if (e.eggs[0]) |egg| self.next_due = @min(self.next_due, egg.due);
        }
    }

    pub fn add(self: *Table, a: Allocator, data: *const Data, kind: u16, site: Site, now: u64) !u32 {
        if (self.next_id == std.math.maxInt(u32) or self.rows.items.len == limit) return error.BuildingLimit;
        const b = &data.buildings[kind];
        if (b.hidden and b.kind != .hut and b.kind != .lookout) return error.HiddenBuilding;
        if (b.unique) for (self.rows.items) |e| {
            if (e.kind == kind) return error.DuplicateBuilding;
        };
        const ready = now + constructionTime(b);
        if (ready > std.math.maxInt(i64)) return error.TickOverflow;
        const id = self.next_id;
        try self.rows.append(a, .{ .id = id, .kind = kind, .site = site, .started = now, .ready = ready });
        self.next_id += 1;
        self.next_due = @min(self.next_due, ready);
        return id;
    }

    pub fn writeState(self: *const Table, w: *std.Io.Writer) !void {
        try w.writeInt(u32, self.next_id, .little);
        try w.writeByte(@intFromBool(self.open));
        try w.writeInt(u16, @intCast(self.rows.items.len), .little);
        for (self.rows.items) |e| {
            inline for (lot_fields) |field| try codec.put(w, @field(e, field));
            var used: u8 = 0;
            while (used < e.eggs.len and e.eggs[used] != null) used += 1;
            try w.writeByte(used);
            for (e.eggs[0..used]) |slot| {
                const egg = slot.?;
                try codec.put(w, EggPayload{
                    .species = egg.species,
                    .target = egg.target orelse .{ .x = no_target, .z = no_target },
                    .due = egg.due,
                });
            }
        }
        var kinds: u16 = 0;
        for (self.waiting) |n| kinds += @intFromBool(n != 0);
        if (kinds != 0) {
            try w.writeAll("NURS");
            try w.writeInt(u16, kinds, .little);
            for (self.waiting, 0..) |n, i| {
                if (n == 0) continue;
                try w.writeByte(@intCast(i));
                try w.writeInt(u64, n, .little);
            }
        }
        var journeys: u16 = 0;
        for (self.rows.items) |e| journeys += @intFromBool(e.flight != null);
        if (journeys != 0) {
            try w.writeAll("AIR1");
            try w.writeInt(u16, journeys, .little);
            for (self.rows.items) |e| if (e.flight) |f| {
                try w.writeInt(u32, e.id, .little);
                try codec.put(w, f);
            };
        }
        var disabled: u16 = 0;
        for (self.rows.items) |e| disabled += @intFromBool(!e.feeding);
        if (disabled != 0) {
            try w.writeAll("OFF1");
            try w.writeInt(u16, disabled, .little);
            for (self.rows.items) |e| if (!e.feeding) {
                try w.writeInt(u32, e.id, .little);
            };
        }
        var kitchens: u16 = 0;
        for (self.rows.items) |e| kitchens += @intFromBool(e.food_theme != .juniper);
        if (kitchens != 0) {
            try w.writeAll("FOOD");
            try w.writeInt(u16, kitchens, .little);
            for (self.rows.items) |e| if (e.food_theme != .juniper) {
                try w.writeInt(u32, e.id, .little);
                try w.writeByte(@backingInt(e.food_theme));
            };
        }
        // Sparse and ordered so old parks and unused lots keep their bytes.
        var first = true;
        for (self.rows.items) |e| {
            if (e.wear == 0 and !e.broken) continue;
            if (first) try w.writeAll("WEAR");
            first = false;
            try w.writeInt(u32, e.id, .little);
            try w.writeByte(e.wear | (if (e.broken) @as(u8, 128) else 0));
        }
    }

    pub fn restore(a: Allocator, data: *const Data, bytes: []const u8, now: u64, n: usize) !Table {
        return restoreMode(a, data, bytes, now, n, .park);
    }
    pub fn restoreMode(a: Allocator, data: *const Data, bytes: []const u8, now: u64, n: usize, mode: @import("../progression/progress.zig").Mode) !Table {
        var in = std.Io.Reader.fixed(bytes);
        var result = Table{ .next_id = try in.takeInt(u32, .little) };
        errdefer result.deinit(a);
        const flag = try in.takeByte();
        const len = try in.takeInt(u16, .little);
        if (flag > 1 or len > limit or result.next_id <= len) return error.InvalidBuildingTable;
        result.open = flag == 1;
        try result.rows.ensureTotalCapacity(a, len);
        var last: u32 = 0;
        var seen: [512]bool = @splat(false);
        for (0..len) |_| {
            var e = std.mem.zeroInit(Entry, .{});
            inline for (lot_fields) |field| @field(e, field) = try codec.take(@FieldType(Entry, field), &in);
            if (e.id <= last or e.id >= result.next_id or e.kind >= data.buildings.len or
                e.site.rotation >= 4 or e.started > now or e.ready > std.math.maxInt(i64)) return error.InvalidBuilding;
            const b = e.definition(data);
            const w, const d = e.size(data);
            const scenario = mode == .exercise or mode == .mission;
            const camp = (mode == .reserve or mode == .survival or mode == .mission) and (b.kind == .hut or b.kind == .lookout);
            // Only the island generator installs the station. No player
            // construction or relocation path may create one of these rows.
            const ruin = (mode == .reserve or mode == .survival) and b.kind == .ruin and b.hidden and e.started == 0 and e.ready == 0;
            const prebuilt = ruin or (scenario and e.started == 0 and e.ready == 0);
            if ((b.hidden and !camp and !ruin) or (b.unique and seen[e.kind]) or @as(usize, e.site.x) + w > n or
                @as(usize, e.site.z) + d > n or (!prebuilt and e.ready != e.started + constructionTime(b))) return error.InvalidBuilding;
            seen[e.kind] = true;
            const used = try in.takeByte();
            if (used > e.eggs.len) return error.InvalidEgg;
            var earliest = e.ready + incubation(data);
            for (e.eggs[0..used]) |*slot| {
                const egg = try codec.take(EggPayload, &in);
                const spot = egg.target;
                const deferred = spot.x == no_target and spot.z == no_target;
                if (b.kind != .hatchery or e.ready > now or (!deferred and (spot.x >= n or spot.z >= n)) or egg.species >= data.species.len or
                    egg.due <= now or egg.due > std.math.maxInt(i64) or egg.due - now > incubation(data) or egg.due < earliest)
                    return error.InvalidEgg;
                slot.* = .{ .species = egg.species, .target = if (deferred) null else spot, .due = egg.due };
                earliest = egg.due;
            }
            result.rows.appendAssumeCapacity(e);
            last = e.id;
        }
        if (in.bufferedLen() >= 4 and std.mem.eql(u8, try in.peek(4), "NURS")) {
            in.toss(4);
            const kinds = try in.takeInt(u16, .little);
            if (kinds == 0 or kinds > data.species.len) return error.InvalidEgg;
            var first: usize = 0;
            for (0..kinds) |_| {
                const species = try in.takeByte();
                const waiting = try in.takeInt(u64, .little);
                if (species < first or species >= data.species.len or waiting == 0) return error.InvalidEgg;
                result.waiting[species] = waiting;
                first = @as(usize, species) + 1;
            }
        }
        if (in.bufferedLen() >= 4 and std.mem.eql(u8, try in.peek(4), "AIR1")) {
            in.toss(4);
            const count_flying = try in.takeInt(u16, .little);
            if (count_flying == 0 or count_flying > len) return error.InvalidFlight;
            last = 0;
            for (0..count_flying) |_| {
                const id = try in.takeInt(u32, .little);
                const e = &result.rows.items[result.index(id) orelse return error.InvalidFlight];
                const balloon = e.definition(data).balloon orelse return error.InvalidFlight;
                const f = try codec.take(@import("../visitors/attractions.zig").Flight, &in);
                if (id <= last or e.ready > now or f.start < e.ready + 8 * HZ) return error.InvalidFlight;
                try f.validate(now, balloon.altitude);
                e.flight = f;
                last = id;
            }
        }
        if (in.bufferedLen() >= 4 and std.mem.eql(u8, try in.peek(4), "OFF1")) {
            in.toss(4);
            const disabled = try in.takeInt(u16, .little);
            if (disabled == 0 or disabled > len) return error.InvalidBuildingTable;
            last = 0;
            for (0..disabled) |_| {
                const id = try in.takeInt(u32, .little);
                const e = &result.rows.items[result.index(id) orelse return error.InvalidBuilding];
                if (id <= last or e.definition(data).diet != .carnivore) return error.InvalidFeederBuilding;
                e.feeding = false;
                last = id;
            }
        }
        if (in.bufferedLen() >= 4 and std.mem.eql(u8, try in.peek(4), "FOOD")) {
            in.toss(4);
            const kitchens = try in.takeInt(u16, .little);
            if (kitchens == 0 or kitchens > len) return error.InvalidBuildingTable;
            last = 0;
            for (0..kitchens) |_| {
                const id = try in.takeInt(u32, .little);
                const e = &result.rows.items[result.index(id) orelse return error.InvalidBuilding];
                const style = std.enums.fromInt(venue.Style, try in.takeByte()) orelse return error.InvalidFoodTheme;
                if (id <= last or style == .juniper or !venue.themed(e.definition(data).id)) return error.InvalidFoodTheme;
                e.food_theme = style;
                last = id;
            }
        }
        if (in.bufferedLen() != 0) {
            if (!std.mem.eql(u8, try in.take(4), "WEAR") or in.bufferedLen() == 0) return error.InvalidBuildingTable;
            last = 0;
            while (in.bufferedLen() != 0) {
                const id = try in.takeInt(u32, .little);
                const status = try in.takeByte();
                const e = &result.rows.items[result.index(id) orelse return error.InvalidBuilding];
                if (id <= last or status == 0 or status & 127 > 100 or e.ready > now or !e.canBreak(data))
                    return error.InvalidBuilding;
                e.wear = status & 127;
                e.broken = status & 128 != 0;
                last = id;
            }
        }
        if (result.open and result.count(data, .entrance, now) == 0) return error.InvalidBuildingTable;
        result.reschedule(now);
        return result;
    }
};

test "stable IDs, rotated footprint, timed construction and incubation survive gaps" {
    const t = std.testing;
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    const data = c.data();
    const hq = try typeIndex(data, "park_hq");
    const lab = try typeIndex(data, "hatchery");
    const shop = try typeIndex(data, "restaurant");
    var table: Table = .{};
    defer table.deinit(t.allocator);
    const first: Site = .{ .x = 6, .z = 32 };
    try t.expectError(error.UnknownBuilding, typeIndex(data, "missing"));
    try t.expectError(error.HiddenBuilding, table.add(t.allocator, data, try typeIndex(data, "ruin_lab"), first, 0));
    try t.expectEqual(1, try table.add(t.allocator, data, hq, first, 0));
    try t.expectError(error.DuplicateBuilding, table.add(t.allocator, data, hq, first, 0));
    try t.expectEqual(2, try table.add(t.allocator, data, shop, .{ .x = 17, .z = 30, .rotation = 1 }, 0));
    try t.expectEqual(2, table.at(data, 18, 32).?);
    try t.expectEqual(null, table.at(data, 19, 31));
    try t.expectEqual(3, try table.add(t.allocator, data, lab, .{ .x = 11, .z = 30, .rotation = 2 }, 0));
    _ = table.rows.orderedRemove(1);
    const now = 100;
    const due = now + incubation(data);
    table.rows.items[1].eggs[0] = .{ .species = 3, .target = .{ .x = 25, .z = 23 }, .due = due };
    table.rows.items[1].eggs[1] = .{ .species = 1, .target = null, .due = due };
    table.reschedule(now);
    try t.expectEqual(due, table.next_due);
    var out = std.Io.Writer.Allocating.init(t.allocator);
    defer out.deinit();
    try table.writeState(&out.writer);
    const bytes = out.written();
    // Original writer: two lots with a gap, rotated site and both egg forms.
    const hex = "04000000000200" ++
        "010000003700060020000000000000000000002d000000000000000000000000" ++
        "0300000020000b001e000200000000000000001e000000000000000000000002" ++
        "03001900170026020000000000000100ffffffff2602000000000000";
    var expected: [hex.len / 2]u8 = undefined;
    try t.expectEqualSlices(u8, try std.fmt.hexToBytes(&expected, hex), bytes);
    var loaded = try Table.restore(t.allocator, data, bytes, now, 128);
    defer loaded.deinit(t.allocator);
    try t.expectEqualSlices(Entry, table.rows.items, loaded.rows.items);
    try t.expectEqual(due, loaded.next_due);
    try t.expectEqual(null, loaded.get(2));
    try t.expectEqual(4, try loaded.add(t.allocator, data, shop, .{ .x = 30, .z = 27 }, now));
    try t.expectError(error.InvalidEgg, Table.restore(t.allocator, data, bytes, due, 128));
    try t.expectError(error.InvalidBuilding, Table.restore(t.allocator, data, bytes, now, 32));
    for (0..bytes.len) |i| {
        if (Table.restore(t.allocator, data, bytes[0..i], now, 128)) |v| {
            var bad = v;
            bad.deinit(t.allocator);
            return error.TruncatedAccepted;
        } else |_| {}
    }
    bytes[17] = 4; // rotation
    try t.expectError(error.InvalidBuilding, Table.restore(t.allocator, data, bytes, now, 128));
    bytes[17] = 0;
    bytes[18] = now + 1; // future construction
    try t.expectError(error.InvalidBuilding, Table.restore(t.allocator, data, bytes, now, 128));
    bytes[18] = 0;
    bytes[bytes.len - 1] = 0x80; // due beyond the tick limit
    try t.expectError(error.InvalidEgg, Table.restore(t.allocator, data, bytes, now, 128));
    bytes[bytes.len - 1] = 0;
    bytes[34] = 2; // removed lot, validated when projecting the restored table
    var missing = try Table.restore(t.allocator, data, bytes, now, 128);
    defer missing.deinit(t.allocator);
    try t.expectError(error.InvalidDomePair, @import("dome.zig").validate(&missing, data, missing.get(1).?));
    bytes[34] = 0;
    bytes[4] = 1;
    try t.expectError(error.InvalidBuildingTable, Table.restore(t.allocator, data, bytes, now, 128));
    bytes[4] = 0;
    bytes[7] = 3;
    try t.expectError(error.InvalidBuilding, Table.restore(t.allocator, data, bytes, now, 128));
}

test "an idle stock gate stays off after load" {
    const t = std.testing;
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    const data = c.data();
    var table: Table = .{};
    defer table.deinit(t.allocator);
    const gate = try table.add(t.allocator, data, try typeIndex(data, "carnivore_feeder"), .{ .x = 2, .z = 4 }, 0);
    table.rows.items[table.index(gate).?].feeding = false;
    var bytes = std.Io.Writer.Allocating.init(t.allocator);
    defer bytes.deinit();
    try table.writeState(&bytes.writer);
    var again = try Table.restore(t.allocator, data, bytes.written(), 1200, 128);
    defer again.deinit(t.allocator);
    try t.expect(!again.get(gate).?.feeding);
}
