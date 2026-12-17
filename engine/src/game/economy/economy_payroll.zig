//! The cost of running the completed park for a game day. As in staff.gd,
//! shifts share a post, a wage and a bed. People paid a fixed salary by
//! a venue do not draw from the park's staff accommodation.
const std = @import("std");
const rules = @import("../../../data/rules.zig");
const catalog = @import("../../integration/catalog.zig");
const records = @import("../buildings/building_records.zig");
const Kind = @import("../../../data/building.zig").Kind;
const Data = catalog.Data;

pub const lodge_rent = rules.lodge_rent;
pub const staff_per_room = rules.staff_per_room;
pub const commute_cost = rules.commute_cost;

// Keep role tags stable in saves. A missing or new shipping role must
// be reconciled here even if the order in Staff changes.
const staffing = blk: {
    var table: std.enums.EnumArray(Role, rules.Post) = undefined;
    if (@typeInfo(@TypeOf(rules.posts)).@"struct".field_names.len != std.enums.values(Role).len)
        @compileError("Update the saved staff roles to match Staff.CREW and Staff.WALKERS");
    for (std.enums.values(Role)) |role| table.set(role, @field(rules.posts, @tagName(role)));
    break :blk table;
};

/// Employment categories in the Staff window, in CREW and WALKERS order.
/// A security post, for example, supplies two guards and a cart driver.
pub const Role = enum(u8) {
    ranger,
    maintenance,
    tour,
    bus_depot,
    cleaning,
    landscaping,
    guest_services,
    security,
    hq,
    lab,

    pub fn fromKind(kind: Kind) ?Role {
        inline for (std.enums.values(Role)) |role| {
            if (kind == @field(Kind, @tagName(role))) return role;
        }
        return null;
    }

    pub fn crewSize(role: Role) u32 {
        return staffing.get(role).count;
    }

    pub fn permanent(role: Role) bool {
        return staffing.get(role).permanent;
    }

    pub fn wage(role: Role, data: *const Data) u32 {
        if (staffing.get(role).wage) |rate| return rate;
        const size = role.crewSize();
        for (data.buildings) |*b| {
            if (fromKind(b.kind) == role) return (b.salaries + size / 2) / size;
        }
        return 0;
    }
};

pub const Counts = std.enums.EnumArray(Role, u32);

pub const Bill = struct {
    upkeep: u64 = 0,
    salaries: u64 = 0,
    rent: u64 = 0,
    transport: u64 = 0,
    employees: u32 = 0,
    capacity: Counts = .initFill(0),
    filled: Counts = .initFill(0),
    crew_wages: u64 = 0,
    fixed_salaries: u64 = 0,
    beds: u32 = 0,
    lodged: u32 = 0,
    hotel: u32 = 0,
    rooms: u32 = 0,
    commuters: u32 = 0,
};

pub fn estimate(data: *const Data, rows: []const records.Entry, tick: u64, alive_dinos: usize, occupied_rooms: usize) Bill {
    return estimateWith(data, rows, tick, alive_dinos, occupied_rooms, .initFill(0));
}

/// Unfilled posts persist across changes in capacity. When a building is
/// removed, the number of vacancies may exceed the newly available posts.
pub fn estimateWith(data: *const Data, rows: []const records.Entry, tick: u64, alive_dinos: usize, occupied_rooms: usize, unfilled: Counts) Bill {
    std.debug.assert(rows.len <= records.limit and alive_dinos <= std.math.maxInt(u32));
    var bill = Bill{ .upkeep = @as(u64, data.settings.dino_upkeep) * alive_dinos };
    var entrance = false;
    var rooms: u32 = 0;
    for (rows) |row| {
        if (row.ready > tick) continue;
        const b = row.definition(data);
        if (b.kind == .entrance and entrance) {
            bill.upkeep += data.settings.second_entrance_upkeep;
        } else {
            bill.upkeep += b.upkeep;
        }
        if (b.kind == .entrance) entrance = true;
        if (Role.fromKind(b.kind)) |role| {
            const available = bill.capacity.getPtr(role);
            if (staffing.get(role).unique) available.* = role.crewSize() else available.* += role.crewSize();
        } else {
            bill.fixed_salaries += b.salaries;
        }
        bill.beds += b.beds;
        rooms += b.rooms;
    }
    for (std.enums.values(Role)) |role| {
        const cap = bill.capacity.get(role);
        if (cap == 0) continue;
        const posts = if (role.permanent()) cap else cap -| unfilled.get(role);
        bill.filled.set(role, posts);
        bill.employees += posts;
        bill.crew_wages += @as(u64, posts) * role.wage(data);
    }
    bill.salaries = bill.crew_wages + bill.fixed_salaries;

    // A booked room always belongs to the guest. House staff in the
    // remaining rooms only, after the lodge beds are full.
    bill.lodged = @min(bill.employees, bill.beds);
    bill.rent = @as(u64, bill.lodged) * lodge_rent;
    const left = bill.employees - bill.lodged;
    const free: u32 = @intCast(rooms -| occupied_rooms);
    bill.rooms = @min(free, std.math.divCeil(u32, left, staff_per_room) catch unreachable);
    bill.hotel = @min(left, bill.rooms * staff_per_room);
    bill.commuters = left - bill.hotel;
    bill.transport = @as(u64, bill.commuters) * commute_cost;
    return bill;
}

const t = std.testing;

fn lot(data: *const Data, name: []const u8, id: u32, ready: u64) !records.Entry {
    return .{ .id = id, .kind = try records.typeIndex(data, name), .site = .{ .x = 0, .z = 0 }, .started = 0, .ready = ready };
}

test "completion, second gate, live dinosaurs, and fixed salaries" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    const d = c.data();
    const lots = [_]records.Entry{
        try lot(d, "entrance", 1, 15),
        try lot(d, "first_aid", 2, 15),
        try lot(d, "helipad", 3, 15),
        try lot(d, "balloon_field", 4, 15),
        try lot(d, "entrance", 5, 30),
    };
    try t.expectEqualDeep(Bill{}, estimate(d, &lots, 14, 0, 0));
    const first = estimate(d, &lots, 15, 2, 0);
    try t.expectEqual(200 + 500 + 220 + 2 * 240, first.upkeep);
    try t.expectEqual(350 + 400 + 500, first.salaries);
    try t.expectEqual(first.fixed_salaries, first.salaries);
    try t.expectEqual(0, first.employees);
    try t.expectEqual(0, first.transport);
    const second = estimate(d, &lots, 30, 1, 0);
    try t.expectEqual(first.upkeep - 240 + 2000, second.upkeep);
    try t.expectEqual(first.salaries, second.salaries);
}

test "crew wages follow the game's schedule and pay the first lab only once" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    const d = c.data();
    const names = [_][]const u8{ "ranger_station", "maintenance", "tour_station", "bus_depot", "cleaning_hut", "landscaping_shed", "guest_office", "security_post", "park_hq", "fossil_lab", "fossil_lab" };
    var lots: [names.len]records.Entry = undefined;
    for (names, 0..) |name, i| lots[i] = try lot(d, name, @intCast(i + 1), 10);
    const full = estimate(d, &lots, 10, 0, 0);
    const sizes = [_]u32{ 2, 2, 1, 2, 2, 2, 2, 3, 1, 1 };
    const daily = [_]u32{ 200, 150, 120, 120, 80, 80, 100, 120, 500, 300 };
    for (std.enums.values(Role), sizes, daily) |role, size, amount| {
        try t.expectEqual(size, full.capacity.get(role));
        try t.expectEqual(size, full.filled.get(role));
        try t.expectEqual(amount, role.wage(d));
    }
    try t.expectEqual(18, full.employees);
    try t.expectEqual(18 * 150, full.transport);
    try t.expectEqual(400 + 300 + 120 + 240 + 160 + 160 + 200 + 360 + 500 + 300, full.salaries);
    try t.expectEqual(full.crew_wages, full.salaries);
    try t.expectEqual(0, full.fixed_salaries);
    var unfilled: Counts = .initFill(0);
    unfilled.set(.hq, 1);
    unfilled.set(.lab, 2);
    unfilled.set(.ranger, 1);
    unfilled.set(.cleaning, 3);
    const cut = estimateWith(d, &lots, 10, 0, 0, unfilled);
    try t.expectEqual(1, cut.filled.get(.hq));
    try t.expectEqual(1, cut.filled.get(.lab));
    try t.expectEqual(1, cut.filled.get(.ranger));
    try t.expectEqual(0, cut.filled.get(.cleaning));
    try t.expectEqual(15, cut.employees);
    try t.expectEqual(full.salaries - 200 - 2 * 80, cut.salaries);
    try t.expectEqual(full.upkeep, cut.upkeep);
}

test "lodgers pay rent and remaining employees share vacant rooms before commuting" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    const d = c.data();
    var lots: [7]records.Entry = undefined;
    for (lots[0..5], 0..) |*row, i| row.* = try lot(d, "security_post", @intCast(i + 1), 10);
    lots[5] = try lot(d, "resort", 6, 10);
    lots[6] = try lot(d, "staff_lodge", 7, 11);
    const empty = estimate(d, &lots, 10, 0, 0);
    try t.expectEqual(15, empty.employees);
    try t.expectEqual(0, empty.lodged);
    try t.expectEqual(8, empty.rooms);
    try t.expectEqual(15, empty.hotel);
    try t.expectEqual(0, empty.rent);
    try t.expectEqual(0, empty.transport);
    try t.expectEqual(2000 + 5 * 360, empty.salaries);
    const last = estimate(d, &lots, 11, 0, 47);
    try t.expectEqual(12, last.lodged);
    try t.expectEqual(12 * 20, last.rent);
    try t.expectEqual(1, last.rooms);
    try t.expectEqual(2, last.hotel);
    try t.expectEqual(1, last.commuters);
    try t.expectEqual(150, last.transport);
    const full = estimate(d, &lots, 11, 0, 48);
    try t.expectEqual(0, full.rooms);
    try t.expectEqual(0, full.hotel);
    try t.expectEqual(3 * 150, full.transport);
    try t.expectEqual(full.employees, full.lodged + full.hotel + full.commuters);
}

test "maximum lot count and high custom costs use whole dollars beyond 32 bits" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    var d = c.data().*;
    var station = d.buildingById("ranger_station").?.*;
    station.salaries = 99_999_999;
    station.upkeep = 100_000_000;
    d.buildings = &.{station};
    d.settings.dino_upkeep = 100_000_000;
    const rows = try t.allocator.alloc(records.Entry, records.limit);
    defer t.allocator.free(rows);
    const first = try lot(&d, "ranger_station", 1, 30);
    for (rows, 0..) |*row, i| {
        row.* = first;
        row.id = @intCast(i + 1);
    }
    const full = estimate(&d, rows, 30, 8192, 0);
    try t.expectEqual(records.limit * 2, full.employees);
    try t.expectEqual((records.limit + 8192) * 100_000_000, full.upkeep);
    try t.expectEqual(records.limit * 2 * 50_000_000, full.salaries);
    try t.expectEqual(0, full.fixed_salaries);
    try t.expectEqual(records.limit * 2 * 150, full.transport);
}
