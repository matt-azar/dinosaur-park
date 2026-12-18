//! Replay a newly admitted family from the queue through a real indoor
//! service. Use probe.py to link this against the current simulator.
const std = @import("std");
const park = @import("park");
const g = park.guests;
const Session = @import("src/presentation/platform/session.zig").Session;
const Sim = @import("src/game/simulation/simulation.zig").Simulation;
const owner = @import("src/game/player/owner.zig");
const rooms = @import("src/game/buildings/rooms.zig");
const people = @import("src/game/visitors/visitor_people.zig");
const arrivals = @import("src/game/visitors/visitor_arrivals.zig");
const decisions = @import("src/game/visitors/visitor_decisions.zig");
const service = @import("src/game/visitors/visitor_service.zig");
const patrons = @import("src/presentation/room_guests.zig");
const Text = []const u8;
const Case = enum { clinic, restaurant, lobby };
const Photo = struct { name: Text, advance_ticks: u32, light_time: f32 = 0.51 };

fn load(init: std.process.Init, path: Text) !Session {
    const bytes = try std.Io.Dir.cwd().readFileAlloc(init.io, path, init.gpa, .limited(@import("src/saves/format.zig").max_bytes));
    errdefer init.gpa.free(bytes);
    return Session.init(init.gpa, bytes);
}

// Use the real admission, queue and purchase code, moving just the newly
// admitted family to the door to avoid waiting for a chance choice of lot.
fn arrange(s: *Sim, case: Case) !u32 {
    const kind: Text = switch (case) {
        .clinic => "first_aid",
        .restaurant => "restaurant",
        .lobby => "resort",
    };
    // Wait for the existing repair order before bringing diners to the
    // only hotel. The park continues to run while we wait.
    if (case == .lobby) {
        const hotel = for (s.buildings.rows.items) |e| {
            if (std.mem.eql(u8, kind, e.definition(s.catalog.?.data()).id)) break e.id;
        } else return error.MissingVenue;
        var waited: usize = 0;
        while (s.ops.repairing(hotel) or s.buildings.get(hotel).?.broken) : (waited += 1) {
            if (waited == 3000) return error.RepairTimedOut;
            try s.step();
            s.events.clear();
        }
        std.debug.print("OPEN resort after {d} steps\n", .{waited});
    }
    try decisions.prepare(s);
    var score: u32 = std.math.maxInt(u32);
    var selected: ?usize = null;
    for (s.buildings.rows.items, s.visits.loads.items, 0..) |*e, occupancy, i| {
        if (!std.mem.eql(u8, kind, e.definition(s.catalog.?.data()).id) or e.ready > s.time.tick) continue;
        const count = occupancy.busy + occupancy.waiting;
        std.debug.print("VENUE {s} {d} occupied {d} queued {d} door {d}\n", .{ kind, e.id, occupancy.busy, occupancy.waiting, occupancy.door });
        if (count < score and occupancy.door >= 0) {
            selected = i;
            score = count;
        }
    }
    const venue = &s.buildings.rows.items[selected orelse return error.MissingVenue];
    s.time.paused = false;

    const id = s.visits.stats.sequence + 1;
    var group = arrivals.rollSelected(s.catalog.?.data(), &s.economy.?.prices, id, 1, .{});
    group.tourist = true;
    group.purse = 50000;
    try people.admit(s, &group, id);
    s.visits.stats.sequence = id;
    try s.population.?.sync(&s.visitors);
    const party = &s.visits.parties.items[s.visits.parties.items.len - 1];
    try decisions.prepare(s);
    const door = s.visits.loads.items[s.buildings.index(venue.id).?].door;
    if (door < 0) return error.MissingDoor;
    const m = &park.world.get().map;
    const pos = m.cellCenter(@mod(door, m.n), @divTrunc(door, m.n));
    for (party.people()) |member| {
        const row = member.row(&s.visitors);
        row[g.SX] = pos.x;
        row[g.SY] = pos.y;
        row[g.SZ] = pos.z;
        row[g.HUNGER] = 0.9;
        std.debug.print("GUEST {d} age {s} height {d:.3} variant {d}\n", .{ member.handle.index, @tagName(member.age), row[g.SCALE], row[g.VARIANT] });
    }
    try s.population.?.sync(&s.visitors);
    party.goal = .{ .cell = door, .lot = venue.id, .service = if (case == .clinic) .first_aid else .meal };
    try service.arrived(s, party);

    try owner.place(s, pos.x, pos.z, 0);
    try rooms.enter(s, venue.id);
    const f = rooms.current(s).?;
    const aim: [4]f64 = switch (case) {
        .clinic => .{ -1.35, 2.22, -1.35, -1.5 },
        .restaurant => .{ -0.15, 2.95, -2.6, -0.5 },
        .lobby => .{ 3.35, 1.10, 6.45, -1.2 },
    };
    const p = &s.owner;
    p.first = true;
    p.x = f.origin[0] + aim[0];
    p.z = f.origin[2] + aim[1];
    if (!f.passable(p.x, p.z)) return error.BlockedCamera;
    p.yaw = std.math.atan2(aim[2] - aim[0], aim[3] - aim[1]);
    p.pitch = -0.21;
    p.sync();
    return id;
}

fn run(init: std.process.Init, path: Text, dir: Text, case: Case) !void {
    const a = init.arena.allocator();
    const save = try std.fmt.allocPrint(a, "{s}/{s}.save", .{ dir, @tagName(case) });
    const views_path = try std.fmt.allocPrint(a, "{s}/{s}.json", .{ dir, @tagName(case) });
    const id = blk: {
        defer park.world.shutdown();
        var session = try load(init, path);
        defer session.deinit();
        const id = try arrange(&session.world, case);
        try session.world.saveTo(init.gpa, init.io, save);
        break :blk id;
    };
    defer park.world.shutdown();
    var session = try load(init, save);
    defer session.deinit();
    const s = &session.world;
    const l = rooms.current(s).?.layout;
    var state = patrons.State{};
    var then: u32 = 0;
    var views: std.ArrayList(Photo) = .empty;
    const marks: []const u32 = switch (case) {
        .clinic => &.{ 0, 1, 9, 16, 23, 33, 39, 43, 47, 50, 54, 57, 61, 65, 69, 80 },
        .restaurant => &.{ 0, 1, 7, 13, 20, 29, 38, 45, 51, 57, 63, 69, 75, 90, 111, 135, 150, 165, 180, 195 },
        .lobby => &.{ 0, 1, 9, 16, 25, 34, 45, 59, 78, 93, 105, 116, 127, 135, 144, 152, 168, 180, 194, 210, 225, 240, 255, 270 },
    };
    var served = false;
    for (marks) |tick| {
        const dt = tick - then;
        for (0..dt) |_| {
            try s.step();
            s.events.clear();
        }
        const figures = state.frame(s, l, @as(f32, @floatFromInt(dt)) / 15);
        const worker = rooms.employee(s, s.owner.lot, 0, l.person);
        std.debug.print("COUNTER {s} +{d} lot {d} {s} female {} day {d}\n", .{ @tagName(case), tick, s.owner.lot, worker.name, worker.female, s.time.tick / 7200 });
        const party = s.visits.party(id) orelse return error.MissingParty;
        served = served or party.served != 0;
        std.debug.print("PATRONS {s} +{d} {s} served {d} figures {d}", .{ @tagName(case), tick, @tagName(party.phase), party.served, figures.len });
        for (figures) |f| std.debug.print(" ({d:.2},{d:.2},{d:.2}) stride {d:.2} recline {d:.2}", .{ f.at[0], f.at[1], f.at[2], f.gait[1], f.recline });
        std.debug.print("\n", .{});
        try views.append(a, .{ .name = try std.fmt.allocPrint(a, "{s}-{d:0>3}", .{ @tagName(case), tick }), .advance_ticks = dt });
        then = tick;
    }
    if (!served) return error.MissingService;
    try std.Io.Dir.cwd().writeFile(init.io, .{ .sub_path = views_path, .data = try std.json.Stringify.valueAlloc(a, views.items, .{ .whitespace = .indent_2 }) });
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const story = @import("src/game/missions/story.zig");
    var staff = try std.Io.Dir.cwd().openDir(init.io, "assets/staff", .{});
    defer staff.close(init.io);
    try story.load(init.gpa, init.io, staff);
    defer story.unload();
    if (args.len != 3) return error.ExpectedShowcaseAndOutputDir;
    for (std.enums.values(Case)) |case| try run(init, args[1], args[2], case);
    std.debug.print("PATRONS PASS\n", .{});
}
