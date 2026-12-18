//! One stable position per person on the payroll. Two shifts share the
//! wage and bed of a post. Clinics and helipads supply fixed-salary crews.
const std = @import("std");
const rng = @import("park").rng;
const catalog = @import("../../integration/catalog.zig");
const records = @import("../buildings/building_records.zig");
const payroll = @import("../economy/economy_payroll.zig");
const entities = @import("../simulation/entities.zig");
const HZ = @import("../../integration/clock.zig").HZ;
const never = std.math.maxInt(u64);
pub const patience_ticks: u64 = 120 * HZ;
const guards_on_foot = @import("content").rules.guards_on_foot;

pub const Post = struct {
    lot: u32,
    slot: u8,
    role: entities.Role,
    job: ?payroll.Role, // null for emergency crews
    home: u32 = 0, // lodge or resort lot, zero if commuting or outside housing

    pub fn key(self: Post) u64 {
        return (@as(u64, self.lot) << 8) | self.slot;
    }

    pub fn kind(self: Post) entities.Kind {
        return switch (self.role) {
            .ranger, .maintenance, .tour, .bus, .medic, .helicopter, .security => .vehicle,
            .cleaner, .gardener, .surveyor, .guard, .manager, .paleontologist => .staff,
            else => unreachable,
        };
    }

    pub fn rotates(self: Post) bool {
        return if (self.job) |job| !job.permanent() else false;
    }

    // A handover can move by 2.5% of a day either way. Use the post
    // identity in place of a creation counter. Rebuilding the list after
    // a night, layoff or move cannot change a surviving post's hours.
    fn phase(self: Post, tick: u64, day_ticks: u64) u64 {
        std.debug.assert(day_ticks >= HZ and day_ticks <= 86400 * HZ);
        const spread = day_ticks / 40;
        var random = rng.at(0, self.key(), 0, 0x7368696674);
        const offset = random.below(2 * spread + 1);
        return (tick % day_ticks + day_ticks + spread - offset) % day_ticks;
    }

    /// 0 for the early shift from 06:00, 1 for the late shift from 14:00.
    pub fn shiftAt(self: Post, tick: u64, day_ticks: u64) u8 {
        if (!self.rotates()) return 0;
        return @intFromBool(self.phase(tick, day_ticks) >= (day_ticks + 1) / 2);
    }

    /// The first change strictly after tick. Odd day lengths round the
    /// half-day up to the first clock tick at or beyond 14:00.
    pub fn nextChange(self: Post, tick: u64, day_ticks: u64) u64 {
        if (!self.rotates()) return never;
        const at = self.phase(tick, day_ticks);
        const half = (day_ticks + 1) / 2;
        const due = if (at < half) half else day_ticks;
        return tick +| (due - at);
    }

    pub fn departure(self: Post, due: u64, day_ticks: u64, travel_ticks: u64) u64 {
        if (!self.rotates() or due == never) return never;
        return due -| @min(travel_ticks, day_ticks / 5);
    }
};

fn worker(job: payroll.Role, slot: u8) entities.Role {
    return switch (job) {
        .ranger => .ranger,
        .maintenance => .maintenance,
        .tour => .tour,
        .bus_depot => .bus,
        .cleaning => .cleaner,
        .landscaping => .gardener,
        .guest_services => .surveyor,
        .security => if (slot < guards_on_foot) .guard else .security,
        .hq => .manager,
        .lab => .paleontologist,
    };
}

// Shifts._assign_beds reserves the advisers' beds before Shifts.workers
// receives its share. Keep building order inside each group.
const Group = enum {
    advisers,
    drivers,
    cleaners,
    gardeners,
    surveyors,
    guards,
    carts,
    medics,

    fn of(role: entities.Role) Group {
        return switch (role) {
            .manager, .paleontologist => .advisers,
            .ranger, .maintenance, .tour, .bus => .drivers,
            .cleaner => .cleaners,
            .gardener => .gardeners,
            .surveyor => .surveyors,
            .guard => .guards,
            .security => .carts,
            .medic, .helicopter => .medics,
            else => unreachable,
        };
    }
};

// The counting pass reserves a single run per job, except security.
// Verify that the later per-slot assignment always lands inside that run.
comptime {
    // Beds go to the first bill.employees posts. Emergency crews must
    // remain outside that slice, and advisers have first choice of beds.
    const priority = [_]Group{ .advisers, .drivers, .cleaners, .gardeners, .surveyors, .guards, .carts, .medics };
    if (!std.mem.eql(Group, std.enums.values(Group), &priority))
        @compileError("staff group order must match housing priority");
    const Slot = @FieldType(Post, "slot");
    std.debug.assert(@bitSizeOf(Slot) == 8);
    std.debug.assert(guards_on_foot <= payroll.Role.security.crewSize());
    for (std.enums.values(payroll.Role)) |job| {
        const count = job.crewSize();
        std.debug.assert(count > 0 and count - 1 <= std.math.maxInt(Slot));
        for (0..count) |slot| {
            const group: Group = if (job == .security)
                (if (slot < guards_on_foot) .guards else .carts)
            else
                Group.of(worker(job, 0));
            std.debug.assert(group != .medics and Group.of(worker(job, @intCast(slot))) == group);
        }
    }
    std.debug.assert(Group.of(.medic) == .medics);
    std.debug.assert(Group.of(.helicopter) == .medics);
}

/// Return a caller-owned slice in housing order. Guest room counts are
/// aligned with the building table, or empty for a park with no guests.
/// Use payroll's capacity and vacancy rules so the roster and bill agree.
pub fn list(a: std.mem.Allocator, data: *const catalog.Data, rows: []const records.Entry, tick: u64, guest_rooms: []const u16, vacancies: payroll.Counts) ![]Post {
    if (guest_rooms.len != 0 and guest_rooms.len != rows.len) return error.InvalidGuestRooms;
    var booked: usize = 0;
    var medics: usize = 0;
    for (rows, 0..) |row, i| {
        const guests = if (guest_rooms.len == 0) 0 else guest_rooms[i];
        const b = row.definition(data);
        if (guests > b.rooms or (guests > 0 and row.ready > tick)) return error.InvalidGuestRooms;
        booked += guests;
        if (row.ready <= tick and (b.kind == .clinic or b.kind == .helipad)) medics += 1;
    }
    const bill = payroll.estimateWith(data, rows, tick, 0, booked, vacancies);
    const posts = try a.alloc(Post, bill.employees + medics);

    // Allocate one run for each group so no temporary lists or sort are
    // needed. Fill guards at every post before assigning any cart driver.
    var next = std.enums.EnumArray(Group, usize).initFill(0);
    for (std.enums.values(payroll.Role)) |job| {
        const count = bill.filled.get(job);
        if (job == .security) {
            const guards = @min(count, bill.capacity.get(job) / job.crewSize() * guards_on_foot);
            next.set(.guards, guards);
            next.set(.carts, count - guards);
        } else {
            next.getPtr(Group.of(worker(job, 0))).* += count;
        }
    }
    next.set(.medics, medics);
    var start: usize = 0;
    for (std.enums.values(Group)) |group| {
        const n = next.get(group);
        next.set(group, start);
        start += n;
    }
    std.debug.assert(start == posts.len);

    var assigned = payroll.Counts.initFill(0);
    for (rows) |row| {
        if (row.ready > tick) continue;
        const kind = row.definition(data).kind;
        if (kind == .clinic or kind == .helipad) {
            const index = next.getPtr(.medics);
            posts[index.*] = .{ .lot = row.id, .slot = 0, .role = if (kind == .clinic) .medic else .helicopter, .job = null };
            index.* += 1;
            continue;
        }
        const job = payroll.Role.fromKind(kind) orelse continue;
        const filled = bill.filled.get(job);
        if (filled == 0) continue;
        const lots = bill.capacity.get(job) / job.crewSize();
        const seen = assigned.getPtr(job);
        // Spread workers evenly. Earlier facilities get the extra slots.
        // The lab has one post park-wide, always at the first mature lab.
        const count = if (seen.* >= lots) 0 else filled / lots + @as(u32, @intFromBool(seen.* < filled % lots));
        seen.* += 1;
        for (0..count) |slot| {
            const role = worker(job, @intCast(slot));
            const index = next.getPtr(Group.of(role));
            posts[index.*] = .{ .lot = row.id, .slot = @intCast(slot), .role = role, .job = job };
            index.* += 1;
        }
    }

    var sheltered: usize = 0;
    for ([_]bool{ false, true }) |hotel| {
        for (rows, 0..) |row, i| {
            if (sheltered == bill.employees) break;
            if (row.ready > tick) continue;
            const b = row.definition(data);
            const guests = if (guest_rooms.len == 0) 0 else guest_rooms[i];
            const spaces = if (hotel) @as(usize, b.rooms - guests) * payroll.staff_per_room else b.beds;
            const end = @min(bill.employees, sheltered + spaces);
            for (posts[sheltered..end]) |*p| p.home = row.id;
            sheltered = end;
        }
    }
    std.debug.assert(sheltered == bill.lodged + bill.hotel);
    return posts;
}

const t = std.testing;
fn buildings(data: *const catalog.Data, comptime names: []const []const u8) ![names.len]records.Entry {
    var rows: [names.len]records.Entry = undefined;
    for (names, 0..) |name, i| rows[i] = .{
        .id = @intCast(i + 1),
        .kind = try records.typeIndex(data, name),
        .site = .{ .x = 0, .z = 0 },
        .started = 0,
        .ready = 15,
    };
    return rows;
}

test "working positions include one paleontologist, both guards and fixed-salary emergency crews" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    const d = c.data();
    var rows = try buildings(d, &.{ "first_aid", "security_post", "tour_station", "ranger_station", "maintenance", "bus_depot", "landscaping_shed", "guest_office", "cleaning_hut", "park_hq", "fossil_lab", "fossil_lab", "first_aid", "helipad" });
    rows[10].ready = 30;
    var unfilled = payroll.Counts.initFill(0);
    unfilled.set(.lab, 999);
    unfilled.set(.hq, 1);
    const empty = try list(t.allocator, d, &rows, 14, &.{}, unfilled);
    defer t.allocator.free(empty);
    try t.expectEqual(0, empty.len);
    const posts = try list(t.allocator, d, &rows, 15, &.{}, unfilled);
    defer t.allocator.free(posts);
    const bill = payroll.estimateWith(d, &rows, 15, 0, 0, unfilled);
    try t.expectEqual(bill.employees + 3, posts.len);
    const roles = [_]entities.Role{
        .manager, .paleontologist, .tour,       .ranger,   .ranger,   .maintenance, .maintenance, .bus,   .bus,
        .cleaner, .cleaner,        .gardener,   .gardener, .surveyor, .surveyor,    .guard,       .guard, .security,
        .medic,   .medic,          .helicopter,
    };
    try t.expectEqual(roles.len, posts.len);
    var wages: u64 = 0;
    var actual = payroll.Counts.initFill(0);
    for (posts, roles, 0..) |p, role, i| {
        try t.expectEqual(role, p.role);
        try t.expectEqual(0, p.home);
        try t.expectEqual(i >= 2 and role != .medic and role != .helicopter, p.rotates());
        try t.expectEqual(if (@backingInt(role) > @backingInt(entities.Role.commuter)) entities.Kind.vehicle else .staff, p.kind());
        for (posts[0..i]) |prior| try t.expect(p.key() != prior.key());
        if (p.job) |job| {
            wages += job.wage(d);
            actual.getPtr(job).* += 1;
        } else try t.expect(p.role == .medic or p.role == .helicopter);
    }
    try t.expectEqualDeep(bill.filled, actual);
    try t.expectEqual(bill.crew_wages, wages);
    try t.expectEqual(12, posts[1].lot);
    const later = try list(t.allocator, d, &rows, 30, &.{}, unfilled);
    defer t.allocator.free(later);
    try t.expectEqual(posts.len, later.len);
    try t.expectEqual(11, later[1].lot);
    try t.expectEqual(2, posts[17].slot);
}

test "layoffs spread crews across facilities, assigning guards before carts" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    const d = c.data();
    const rows = try buildings(d, &.{ "security_post", "cleaning_hut", "security_post", "cleaning_hut", "security_post", "cleaning_hut" });
    var vacancies = payroll.Counts.initFill(0);
    vacancies.set(.cleaning, 2);
    vacancies.set(.security, 2);
    const posts = try list(t.allocator, d, &rows, 15, &.{}, vacancies);
    defer t.allocator.free(posts);
    const expected = [_]u32{ 2, 2, 4, 6, 1, 1, 3, 3, 5, 5, 1 };
    try t.expectEqual(expected.len, posts.len);
    for (posts, expected) |p, id| try t.expectEqual(id, p.lot);
    try t.expectEqual(.security, posts[10].role);
    try t.expectEqual(.guard, posts[9].role);
    for (0..11) |cut| {
        vacancies.set(.security, @intCast(cut));
        vacancies.set(.cleaning, 900);
        const fewer = try list(t.allocator, d, &rows, 15, &.{}, vacancies);
        defer t.allocator.free(fewer);
        try t.expectEqual(@as(usize, 9) -| cut, fewer.len);
        var assigned = [_]u8{ 0, 0, 0 };
        for (fewer) |p| {
            const site = (p.lot - 1) / 2;
            try t.expectEqual(assigned[site], p.slot);
            try t.expectEqual(if (p.slot == 2) entities.Role.security else .guard, p.role);
            assigned[site] += 1;
        }
        for (assigned, 0..) |positions, i| {
            try t.expectEqual((fewer.len + 2 - i) / 3, positions);
        }
    }
}

test "advisers get beds first, guests keep booked rooms and commuters cover the shortfall" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    const d = c.data();
    var rows = try buildings(d, &.{ "resort", "security_post", "security_post", "security_post", "security_post", "security_post", "security_post", "fossil_lab", "park_hq", "staff_lodge", "resort", "first_aid", "staff_lodge" });
    rows[12].ready = 30;
    const full = payroll.Counts.initFill(0);
    var occupants: [rows.len]u16 = @splat(0);
    occupants[0] = 47;
    occupants[10] = 46;
    const posts = try list(t.allocator, d, &rows, 15, &occupants, full);
    defer t.allocator.free(posts);
    try t.expectEqual(21, posts.len);
    try t.expectEqual(.paleontologist, posts[0].role);
    try t.expectEqual(.manager, posts[1].role);
    for (posts[0..12]) |p| try t.expectEqual(10, p.home);
    for (posts[12..14]) |p| try t.expectEqual(1, p.home);
    for (posts[14..18]) |p| try t.expectEqual(11, p.home);
    for (posts[18..]) |p| try t.expectEqual(0, p.home);
    const bill = payroll.estimate(d, &rows, 15, 0, 93);
    try t.expectEqual(12 * payroll.lodge_rent, bill.rent);
    try t.expectEqual(2 * payroll.commute_cost, bill.transport);
    try t.expectEqual(3, bill.rooms);
    const housed = try list(t.allocator, d, &rows, 30, &occupants, full);
    defer t.allocator.free(housed);
    for (posts, housed, 0..) |before, after, i| {
        try t.expectEqual(before.key(), after.key());
        try t.expectEqual(before.nextChange(123, 7200), after.nextChange(123, 7200));
        if (i >= 12 and after.job != null) try t.expectEqual(13, after.home);
    }
    try t.expectError(error.InvalidGuestRooms, list(t.allocator, d, &rows, 15, &.{0}, full));
    occupants[0] = 49;
    try t.expectError(error.InvalidGuestRooms, list(t.allocator, d, &rows, 15, &occupants, full));
    occupants[0] = 48;
    rows[0].ready = 16;
    try t.expectError(error.InvalidGuestRooms, list(t.allocator, d, &rows, 15, &occupants, full));
}

test "handover hours survive long clocks, odd days, spread, lead caps and tick zero" {
    const static = Post{ .lot = 1, .slot = 0, .role = .manager, .job = .hq };
    try t.expectEqual(0, static.shiftAt(4000, 7200));
    try t.expectEqual(never, static.nextChange(4000, 7200));
    try t.expectEqual(never, static.departure(4000, 7200, 100));
    var before = false;
    var after = false;
    for (1..31) |i| {
        const worker_post = Post{ .lot = @intCast(i), .slot = 1, .role = .gardener, .job = .landscaping };
        for ([_]u64{ 15, 16, 7200, 7201, 86400 * HZ }) |day| {
            const midday = (day + 1) / 2;
            const margin = day / 40;
            const change = worker_post.nextChange(day / 4, day);
            try t.expect(change >= midday - margin and change <= midday + margin);
            try t.expectEqual(0, worker_post.shiftAt(change - 1, day));
            try t.expectEqual(1, worker_post.shiftAt(change, day));
            const morning = worker_post.nextChange(change, day);
            try t.expectEqual(change + day / 2, morning);
            try t.expectEqual(0, worker_post.shiftAt(morning, day));
            try t.expectEqual(change + day, worker_post.nextChange(morning, day));
            try t.expectEqual(change - day / 5, worker_post.departure(change, day, day));
            try t.expectEqual(0, worker_post.departure(1, day, day));
            try t.expectEqual(change - 2, worker_post.departure(change, day, 2));
            const first = worker_post.nextChange(0, day);
            try t.expect(first > 0);
            try t.expect(worker_post.shiftAt(0, day) != worker_post.shiftAt(first, day));
            try t.expectEqual(never, worker_post.nextChange(never - 1, day));
            before = before or change < midday;
            after = after or change > midday;
        }
    }
    try t.expect(before and after);
}

test "the largest staffed roster uses only its return allocation" {
    var c = try catalog.Catalog.defaults(t.allocator);
    defer c.deinit();
    const d = c.data();
    const station = (try buildings(d, &.{"security_post"}))[0];
    const rows = try t.allocator.alloc(records.Entry, records.limit);
    defer t.allocator.free(rows);
    for (rows, 1..) |*row, id| {
        row.* = station;
        row.id = @intCast(id);
    }
    const full = payroll.Counts.initFill(0);
    try t.expectError(error.OutOfMemory, list(t.failing_allocator, d, rows, 15, &.{}, full));
    var one = t.FailingAllocator.init(t.allocator, .{ .fail_index = 1 });
    const a = one.allocator();
    const posts = try list(a, d, rows, 15, &.{}, full);
    defer a.free(posts);
    try t.expectEqual(1, one.allocations);
    try t.expectEqual(3 * records.limit, posts.len);
    for (rows, 0..) |row, i| {
        for ([_]usize{ 2 * i, 2 * i + 1, 2 * records.limit + i }, 0..) |offset, slot| {
            try t.expectEqual(row.id, posts[offset].lot);
            try t.expectEqual(slot, posts[offset].slot);
        }
    }
}
