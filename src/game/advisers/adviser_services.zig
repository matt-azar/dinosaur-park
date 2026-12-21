//! Pair complaints from departed guests with places where today's visitors
//! are still waiting for the same service. Group by the 16-cell crowd blocks
//! used in the original park survey, without mutating the routing graph.
const std = @import("std");
const park = @import("park");
const types = @import("../../integration/catalog.zig");
const advice = @import("advisers.zig");
const Thought = @import("../visitors/visitor_mood.zig").Thought;
const Summary = @import("../visitors/visitor_feedback.zig").Summary;
const Sim = @import("../simulation/simulation.zig").Simulation;
const lotKind = @import("../buildings/building_records.zig").typeIndex;
const distanceSquared = @import("../staff/dispatch_medical.zig").distanceSquared;
const Text = []const u8;
const g = park.guests;
const Check = struct {
    service: types.Service,
    want: Text,
    key: Text,
    unmet: Thought,
    far: ?Thought,
    column: usize,

    fn served(q: Check, b: *const types.Building) bool {
        if (b.supports(q.service)) return true;
        return switch (q.service) {
            .hunger, .thirst => b.supports(.meal),
            .rest => b.serves == .meal,
            else => false,
        };
    }
};
const checks = [_]Check{
    .{ .service = .hunger, .want = "food", .key = "food_stand", .unmet = .no_food, .far = .far_food, .column = g.HUNGER },
    .{ .service = .thirst, .want = "drinks", .key = "drinks_stand", .unmet = .no_drink, .far = .far_drink, .column = g.THIRST },
    .{ .service = .bladder, .want = "restrooms", .key = "restroom", .unmet = .no_restroom, .far = .far_restroom, .column = g.BLADDER },
    .{ .service = .rest, .want = "seats", .key = "picnic_area", .unmet = .no_seat, .far = .far_seat, .column = g.ENERGY },
    .{ .service = .first_aid, .want = "medical help", .key = "first_aid", .unmet = .no_help, .far = null, .column = 0 },
};
const Group = struct { count: u32 = 0, cell: u32 = 0 };

fn f(n: anytype) f64 {
    return @floatFromInt(n);
}

fn near(s: *const Sim, q: Check, x: f64, z: f64) bool {
    const data = s.catalog.?.data();
    const clinic = q.service == .first_aid;
    for (s.buildings.rows.items) |lot| {
        if (lot.broken or lot.ready > s.time.tick or !q.served(lot.definition(data))) continue;
        const d2 = distanceSquared(s, lot, x, z);
        if (if (clinic) d2 <= 180 * 180 else d2 < 90 * 90) return true;
    }
    return false;
}

fn landmark(s: *const Sim, target: advice.Target, out: []u8) Text {
    const pos = target.position(s) orelse return "on this path";
    const data = s.catalog.?.data();
    var distance = std.math.inf(f64);
    var name: ?Text = null;
    for (s.buildings.rows.items) |lot| {
        if (lot.broken or lot.ready > s.time.tick) continue;
        const d = distanceSquared(s, lot, pos[0], pos[1]);
        if (d >= distance) continue;
        name = lot.definition(data).name;
        distance = d;
    }
    return std.fmt.bufPrint(out, "about {d:.0} m from the {s}", .{ @sqrt(distance), name orelse return "on this path" }) catch "on this path";
}

pub fn survey(s: *const Sim, list: *advice.List, stats: *const Summary) void {
    const n = s.visits.count();
    if (n < 10) return;
    const data = s.catalog.?.data();
    const m = &park.world.get().map;
    const side: usize = @intCast(@divTrunc(m.n + 15, 16));
    var groups: []Group = &.{};
    defer s.allocator.free(groups);
    for (checks, 0..) |q, i| {
        const clinic = q.service == .first_aid;
        const unhappy = stats.said(q.unmet) + if (q.far) |key| stats.said(key) else 0;
        const share = if (stats.count == 0) 0 else f(unhappy) / f(stats.count);
        if (clinic) {
            if (n < 30 or s.buildings.count(data, .helipad, s.time.tick) > 0) continue;
        } else if (share < 0.12) continue;
        if (s.research) |*r| r.checkUnlock(data, q.key) catch continue;
        const kind = lotKind(data, q.key) catch continue;
        if (groups.len == 0) groups = s.allocator.alloc(Group, side * side) catch return;
        @memset(groups, .{});
        var best = Group{};
        for (s.visits.parties.items) |*party| {
            for (party.members[0..party.size]) |person| {
                const h = person.handle;
                const e = s.population.?.registry.read(h) orelse continue;
                if (!e.visible) continue;
                if (!clinic) {
                    const level = s.visitors.kernel.d[h.index * g.ROW + q.column];
                    if ((if (q.service == .rest) 1.0 - level else level) < 0.85) continue;
                }
                const cell = m.cellOf(e.x, e.z);
                if (!m.inBounds(cell.x, cell.z) or !m.isPath(cell.x, cell.z) or near(s, q, e.x, e.z)) continue;
                const k = @as(usize, @intCast(@divTrunc(cell.z, 16))) * side + @as(usize, @intCast(@divTrunc(cell.x, 16)));
                const slot = &groups[k];
                if (slot.count == 0) slot.cell = @intCast(m.index(cell.x, cell.z));
                slot.count += 1;
                if (slot.count > best.count) best = slot.*;
            }
        }
        if (best.count == 0) continue;
        const target = advice.Target{ .kind = .cell, .id = best.cell };
        var where: [128]u8 = undefined;
        const action = advice.Recommendation{ .build = kind };
        const venue = &data.buildings[kind];
        // Keep the lower IDs available for the general feedback summary.
        const key: u32 = @intCast(256 + i);
        if (clinic) {
            const none = s.buildings.count(data, .clinic, s.time.tick) == 0;
            if (!none and share < 0.03 and best.count < 25) continue;
            list.scored(.needs, key, if (none or share >= 0.03) 2 else 1, 3 + share * 10, target, action, venue.cost, "On the path {s}, {d} guests are beyond clinic reach. A {s} here would bring help within 180 m.", .{ landmark(s, target, &where), best.count, venue.name });
        } else if (best.count >= 3) {
            list.scored(.needs, key, if (share >= 0.15) 2 else 1, share * 10 + f(best.count) * 0.1, target, action, venue.cost, "{d:.0}% of recent visitors had trouble finding {s}. On the path {s}, {d} guests need {s} with none within 90 m. Add a {s} nearby.", .{ share * 100, q.want, landmark(s, target, &where), best.count, q.want, venue.name });
        }
    }
}

/// When guests actually gave up at stops, check driver vacancies before
/// proposing another depot. Avoid reusing the general staff card for both.
pub fn transit(s: *const Sim, list: *advice.List, stats: *const Summary, bill: *const @import("../economy/economy_payroll.zig").Bill) void {
    const data = s.catalog.?.data();
    const staff = @import("../economy/economy_payroll.zig");
    const role = staff.Role.bus_depot;
    const available = bill.capacity.get(role);
    const working = bill.filled.get(role);
    const percent = if (stats.count < 10) 0 else f(stats.said(.bus_slow)) / f(stats.count);
    if (working < available and s.buildings.count(data, .bus_stop, s.time.tick) >= 2 and (working == 0 or percent >= 0.1)) {
        const wages = @as(u64, available - working) * role.wage(data);
        list.scored(.staffing, @backingInt(role), 2, 4, .{}, .{ .staff = .{ .role = role, .count = available } }, 0, "{d} of our {d} buses have no driver. Fill the vacancies for ${d} a day before transport.", .{ available - working, available, wages });
        return;
    }
    if (s.research) |*r| r.checkUnlock(data, "bus_depot") catch return;
    const kind = lotKind(data, "bus_depot") catch return;
    const price = data.buildings[kind].cost;
    const key = 300;
    if (available == 0) {
        if (park.world.get().map.n < 192 or s.visits.count() < 80 or stats.count < 10) return;
        var far: u32 = 0;
        for ([_]Thought{ .far_food, .far_drink, .far_restroom, .far_seat, .few_dinos }) |thought| far = @max(far, stats.said(thought));
        const share = f(far) / f(stats.count);
        if (share >= 0.15) list.scored(.needs, key, 1, share * 5, .{}, .{ .build = kind }, price, "{d:.0}% of departing guests missed out because things were too far apart. Try a Bus Depot and at least two Bus Stops along a road beside a path.", .{100 * share});
        return;
    }
    if (percent < 0.1) return;
    var worst: ?usize = null;
    for (s.network.lines, 0..) |line, i| {
        if (line.stops.len == 0 or line.buses == 0) continue;
        if (worst == null or s.visits.transit.gap(line) > s.visits.transit.gap(s.network.lines[worst.?])) worst = i;
    }
    var at = advice.Target{};
    var trouble = advice.Buffer(180){};
    if (worst) |i| {
        const line = s.network.lines[i];
        at = .{ .kind = .building, .id = line.stops[line.stops.len / 2] };
        trouble.formatInto(" The longest gap is {d:.0} seconds on the line with {d} stops and {d} {s}.", .{ s.visits.transit.gap(line), line.stops.len, line.buses, if (line.buses == 1) @as(Text, "bus") else "buses" });
    } else {
        // Missing path/road access needs fixing before a depot can help.
        list.scored(.needs, key, 2, percent * 10, .{}, .{ .panel = .staff }, 0, "{d:.0}% of guests waited for a bus that never came. Check roads and path access at each stop. There is no active line.", .{percent * 100});
        return;
    }
    list.scored(.needs, key, if (percent >= 0.2) 2 else 1, percent * 10, at, .{ .build = kind }, price, "{d:.0}% of guests waited for a bus that never came.{s} Build a Bus Depot near those stops.", .{ percent * 100, trouble.text() });
}

const outings = @import("../visitors/visitor_outings.zig");
const Spot = struct {
    target: advice.Target,
    guests: u16,
};

/// Pick the public path nearest each block's center, then rank blocks by
/// visible guests plus 0.02 per path cell. Use the overlay's live count so
/// the answer still matches its map on a paused admission or after loading.
pub fn busiest(s: *const Sim, uncovered: bool) ?Spot {
    const map = &park.world.get().map;
    const side = outings.blocksPerSide();
    const size = outings.block_side;
    const Block = struct { paths: u16 = 0, distance: u16 = std.math.maxInt(u16), cell: u32 = 0 };
    const blocks = s.allocator.alloc(Block, side * side) catch return null;
    defer s.allocator.free(blocks);
    @memset(blocks, .{});
    const counts = s.allocator.alloc(u16, blocks.len) catch return null;
    defer s.allocator.free(counts);
    outings.countBlocks(s, side, counts);
    const width: usize = @intCast(map.n);
    for (map.flags, 0..) |flags, index| {
        if (flags & park.map.PATH == 0) continue;
        const x = index % width;
        const z = index / width;
        const block = &blocks[z / size * side + x / size];
        block.paths += 1;
        if (map.reach[index] == 0 or !map.isVisitorCell(@intCast(x), @intCast(z))) continue;
        const dx = @as(i32, @intCast(x % size)) - size / 2;
        const dz = @as(i32, @intCast(z % size)) - size / 2;
        const dist: u16 = @intCast(dx * dx + dz * dz);
        if (dist >= block.distance) continue;
        block.distance = dist;
        block.cell = @intCast(index);
    }
    var best: u32 = 0;
    var spot: ?Spot = null;
    outer: for (blocks, counts) |block, guests| {
        if (block.distance == std.math.maxInt(u16)) continue;
        const score = @as(u32, guests) * 50 + block.paths;
        if (score <= best) continue;
        const target = advice.Target{ .kind = .cell, .id = block.cell };
        if (uncovered) {
            const at = target.position(s) orelse continue;
            for (s.buildings.rows.items) |lot| {
                const b = lot.definition(s.catalog.?.data());
                if (lot.broken or lot.ready > s.time.tick or (b.kind != .shelter and b.kind != .resort and b.serves != .meal)) continue;
                if (distanceSquared(s, lot, at[0], at[1]) <= 20 * 20) continue :outer;
            }
        }
        best = score;
        spot = .{ .target = target, .guests = guests };
    }
    return spot;
}

pub const Comfort = struct { crowd: bool = false, shelter: bool = false };

/// Specific remedies replace generic feedback links only when a reachable
/// target and the corresponding tool are both available.
pub fn comfort(s: *const Sim, list: *advice.List, stats: *const Summary) Comfort {
    var offered = Comfort{};
    if (stats.count < 10) return offered;
    const data = s.catalog.?.data();
    const loss = -5 * stats.parts.crowding;
    if (loss >= 0.1) {
        if (busiest(s, false)) |here| {
            list.scored(.crowd, 0, 1, loss * 5, here.target, .paths, 0, "Crowding costs us {d:.1} stars. The busiest paths have {d} visitors in a 32 m square. Widen these paths or spread the attractions out.", .{ loss, here.guests });
            offered.crowd = true;
        }
    }
    const weather = -5 * stats.parts.weather;
    if (weather >= 0.1) shelter: {
        if (s.research) |*r| r.checkUnlock(data, "shelter") catch break :shelter;
        const kind = lotKind(data, "shelter") catch break :shelter;
        const here = busiest(s, true) orelse break :shelter;
        list.scored(.needs, 301, 1, weather * 5, here.target, .{ .build = kind }, data.buildings[kind].cost, "{d:.0}% of guests got soaked, costing {d:.1} stars. There is no shelter, restaurant or resort within 20 m of these paths. Build a Storm Shelter nearby.", .{ 100 * f(stats.said(.storm)) / f(stats.count), weather });
        offered.shelter = true;
    }
    const share = f(stats.said(.queue)) / f(stats.count);
    if (share >= 0.08) tour: {
        const kind = lotKind(data, "tour_station") catch break :tour;
        if (s.research) |*r| r.checkUnlock(data, "tour_station") catch break :tour;
        var worst: u32 = 0;
        var line: u32 = 0;
        for (s.buildings.rows.items) |lot| {
            if (lot.kind != kind or lot.ready > s.time.tick or lot.broken) continue;
            var waiting: u32 = 0;
            for (s.visits.parties.items) |party| {
                if (party.phase == .queuing and party.goal.lot == lot.id) waiting += party.size;
            }
            if (worst != 0 and waiting <= line) continue;
            worst = lot.id;
            line = waiting;
        }
        if (worst != 0) list.scored(.needs, 302, 1, share * 5, .{ .kind = .building, .id = worst }, .{ .build = kind }, data.buildings[kind].cost, "{d:.0}% of guests waited too long for a tour. Waiting at this station now: {d}. Open a second Safari Tour Station on the track.", .{ 100 * share, line });
    }
    return offered;
}
