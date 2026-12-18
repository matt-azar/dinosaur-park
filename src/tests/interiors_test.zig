//! Living Paleo Art comparisons against tools/comparison/interiors.gd.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const fixture = @import("open_operate_test.zig");
const rooms = @import("../game/buildings/rooms.zig");
const owner = @import("../game/player/owner.zig");
const guest = @import("../presentation/room_guests.zig");

test "interior parity a treated visitor occupies one bed across a clinic checkpoint" {
    var f = try fixture.operations();
    defer f.deinit();
    const s = &f.sim;
    const id = try fixture.lotOf(s, "first_aid");
    try fixture.admitFamily(s);
    const index = s.visits.parties.items.len - 1;
    const msg = s.visits.parties.items[index].members[0].handle;
    const decisions = @import("../game/visitors/visitor_decisions.zig");
    try decisions.prepare(s);
    const m = &park.world.get().map;
    const door = s.visits.loads.items[s.buildings.index(id).?].door;
    const pos = m.cellCenter(@mod(door, m.n), @divTrunc(door, m.n));
    try owner.place(s, pos.x, pos.z, 0);
    try rooms.enter(s, id);
    const clinic = rooms.current(s).?.layout;
    var state = guest.State{};
    _ = state.frame(s, clinic, 0);
    try fixture.purchase(s, index, id, .first_aid);
    s.time.paused = false;
    const entering = state.frame(s, clinic, 0.25);
    try t.expectEqual(@as(usize, 1), entering.len);
    try t.expect(entering[0].gait[1] > 0);
    const rested = state.frame(s, clinic, 20)[0];
    try t.expectEqual(@as(f32, 1), rested.recline);
    try t.expect(state.bodies[0].guest.eql(msg));
    try f.restart();
    var reloaded = guest.State{};
    const figures = reloaded.frame(s, rooms.current(s).?.layout, 0);
    try t.expectEqual(@as(usize, 1), figures.len);
    try t.expectEqualDeep(rested, figures[0]);
    try t.expect(reloaded.bodies[0].guest.eql(msg));
    owner.leaveLot(s);
    try t.expectEqual(@as(usize, 0), reloaded.frame(s, clinic, 0).len);
    try t.expectEqual(.foot, s.owner.mode);
    try t.expectApproxEqAbs(pos.x, s.owner.x, 0.001);
    try t.expectApproxEqAbs(pos.z, s.owner.z, 0.001);
}

// Original fixtures sampled with Interior.can_stand at 20 cm intervals.
// Godot counts the exit as a use. In Zig it belongs to the room shell.
const Sample = struct {
    building: []const u8,
    width: f64,
    depth: f64,
    height: f64,
    clear: usize,
    blocks: usize,
    places: usize,
    posts: usize,
    actions: usize,
    lamps: usize,
};
const original = [_]Sample{
    .{ .building = "entrance", .width = 12.0, .depth = 9.0, .height = 3.8, .clear = 2056, .blocks = 6, .places = 0, .posts = 2, .actions = 1, .lamps = 1 },
    .{ .building = "restroom", .width = 6.0, .depth = 5.0, .height = 2.8, .clear = 416, .blocks = 4, .places = 3, .posts = 0, .actions = 2, .lamps = 1 },
    .{ .building = "first_aid", .width = 7.0, .depth = 5.5, .height = 2.9, .clear = 533, .blocks = 5, .places = 2, .posts = 1, .actions = 1, .lamps = 1 },
    .{ .building = "souvenir_shop", .width = 7.0, .depth = 6.0, .height = 3.0, .clear = 587, .blocks = 8, .places = 5, .posts = 1, .actions = 1, .lamps = 1 },
    .{ .building = "restaurant", .width = 10.0, .depth = 8.0, .height = 3.2, .clear = 795, .blocks = 10, .places = 18, .posts = 2, .actions = 2, .lamps = 1 },
    .{ .building = "fossil_museum", .width = 11.0, .depth = 10.0, .height = 5.2, .clear = 1459, .blocks = 9, .places = 10, .posts = 1, .actions = 1, .lamps = 1 },
    .{ .building = "resort", .width = 24.0, .depth = 14.0, .height = 4.0, .clear = 5774, .blocks = 33, .places = 36, .posts = 3, .actions = 4, .lamps = 2 },
    .{ .building = "fossil_lab", .width = 7.5, .depth = 6.0, .height = 3.0, .clear = 664, .blocks = 4, .places = 0, .posts = 2, .actions = 1, .lamps = 1 },
    .{ .building = "hatchery", .width = 7.5, .depth = 6.0, .height = 3.0, .clear = 517, .blocks = 7, .places = 0, .posts = 1, .actions = 1, .lamps = 1 },
    .{ .building = "rd_workshop", .width = 8.5, .depth = 6.0, .height = 3.2, .clear = 749, .blocks = 6, .places = 0, .posts = 2, .actions = 1, .lamps = 1 },
    .{ .building = "ranger_station", .width = 6.5, .depth = 6.0, .height = 2.9, .clear = 600, .blocks = 4, .places = 0, .posts = 1, .actions = 1, .lamps = 1 },
    .{ .building = "cleaning_hut", .width = 5.5, .depth = 5.0, .height = 2.8, .clear = 396, .blocks = 6, .places = 0, .posts = 1, .actions = 1, .lamps = 1 },
    .{ .building = "bus_depot", .width = 8.0, .depth = 5.5, .height = 3.0, .clear = 718, .blocks = 6, .places = 0, .posts = 1, .actions = 1, .lamps = 1 },
    .{ .building = "maintenance", .width = 8.5, .depth = 6.5, .height = 3.4, .clear = 837, .blocks = 8, .places = 0, .posts = 2, .actions = 1, .lamps = 1 },
    .{ .building = "landscaping_shed", .width = 5.5, .depth = 5.0, .height = 2.8, .clear = 386, .blocks = 3, .places = 0, .posts = 1, .actions = 1, .lamps = 1 },
    .{ .building = "guest_office", .width = 7.0, .depth = 6.0, .height = 2.9, .clear = 574, .blocks = 7, .places = 0, .posts = 1, .actions = 1, .lamps = 1 },
    .{ .building = "security_post", .width = 6.0, .depth = 5.5, .height = 2.9, .clear = 526, .blocks = 3, .places = 0, .posts = 1, .actions = 1, .lamps = 1 },
    .{ .building = "camp_cabin", .width = 4.6, .depth = 4.2, .height = 2.6, .clear = 228, .blocks = 6, .places = 0, .posts = 0, .actions = 3, .lamps = 1 },
    .{ .building = "staff_lodge", .width = 8.0, .depth = 6.5, .height = 2.9, .clear = 726, .blocks = 8, .places = 0, .posts = 1, .actions = 2, .lamps = 1 },
    .{ .building = "park_hq", .width = 14.0, .depth = 8.0, .height = 3.3, .clear = 1682, .blocks = 21, .places = 0, .posts = 1, .actions = 6, .lamps = 2 },
};

const Sim = @import("../game/simulation/simulation.zig").Simulation;
const records = @import("../game/buildings/building_records.zig");
const walk = @import("../presentation/walk.zig");
const Orbit = @import("../presentation/rendering/camera.zig").Orbit;

fn cameras(s: *Sim, f: rooms.Frame) !void {
    const p = &s.owner;
    p.sync();
    var controls = walk.Controls{};
    var orbit = Orbit{ .target = @splat(0), .distance = 25, .extent = 256 };
    for (0..8) |i| {
        p.yaw = @as(f64, @floatFromInt(i)) * std.math.pi / 4.0;
        p.pitch = switch (i % 3) {
            0 => -0.65,
            1 => 0.08,
            else => 0.5,
        };
        for ([_]bool{ true, false }) |first| {
            p.first = first;
            controls.orient(s, &orbit);
            const eye = orbit.camera(16.0 / 9.0).eye;
            const y = eye[1] - f.origin[1];
            errdefer std.debug.print("eye {any} local {any} floor {d} mode {}\n", .{ eye, f.local(p.x, p.z), y, first });
            if (first) try t.expectEqual(@as(f32, 0), orbit.distance);
            try t.expect(f.contains(eye[0], eye[2], 0.12));
            try t.expect(y > 0.16 and y <= f.layout.height - 0.20);
        }
    }
}

const Floor = struct {
    const pitch = 122;
    const capacity = pitch * 72;
    const Point = struct { x: f64, z: f64 };
    free: std.StaticBitSet(capacity) = .empty,
    todo: [capacity]usize = undefined,
    end: usize = 0,

    fn point(f: rooms.Frame, i: usize) Point {
        return .{
            .x = f.origin[0] - f.layout.width / 2 + 0.1 + @as(f64, @floatFromInt(i % pitch - 1)) * 0.2,
            .z = f.origin[2] - f.layout.depth / 2 + 0.1 + @as(f64, @floatFromInt(i / pitch - 1)) * 0.2,
        };
    }

    fn enqueue(grid: *Floor, tile: usize) void {
        if (!grid.free.isSet(tile)) return;
        grid.todo[grid.end] = tile;
        grid.end += 1;
        grid.free.unset(tile);
    }

    fn reach(grid: *Floor, f: rooms.Frame, p: *const owner.State) usize {
        var nearest: usize = 0;
        var count: usize = 0;
        var d = std.math.inf(f64);
        const width: usize = @intFromFloat(@ceil(f.layout.width * 5));
        const depth: usize = @intFromFloat(@ceil(f.layout.depth * 5));
        for (1..depth + 1) |z| for (1..width + 1) |x| {
            const i = z * pitch + x;
            const at = point(f, i);
            // Compare just off the exact obstacle edges, where converting
            // to Godot's float32 world coordinates can flip one sample.
            count += @intFromBool(f.passable(at.x + 0.003, at.z + 0.007));
            if (!f.passable(at.x, at.z)) continue;
            grid.free.set(i);
            const gap = std.math.hypot(p.x - at.x, p.z - at.z);
            if (gap < d) {
                d = gap;
                nearest = i;
            }
        };
        grid.enqueue(nearest);
        var n: usize = 0;
        while (n < grid.end) : (n += 1) {
            const i = grid.todo[n];
            grid.enqueue(i - 1);
            grid.enqueue(i + 1);
            grid.enqueue(i - pitch);
            grid.enqueue(i + pitch);
        }
        return count;
    }
};

test "interior parity walk from every doorway to posts, fixtures, walls and back in both cameras" {
    var world = try @import("../game/research/program_test.zig").Park.init();
    defer world.deinit();
    const s = &world.sim;
    const data = s.catalog.?.data();
    const p = &s.owner;
    const center = park.world.get().map.cellCenter(64, 64);
    try owner.place(s, center.x, center.z, 0);
    const outside = [2]f64{ p.x, p.z };
    for (original, 0..) |ref, n| {
        errdefer std.debug.print("in {s}\n", .{ref.building});
        const kind = try records.typeIndex(data, ref.building);
        const lot = try s.buildings.add(t.allocator, data, kind, .{ .x = @intCast(10 + 18 * (n % 5)), .z = @intCast(10 + 21 * (n / 5)) }, 0);
        s.buildings.rows.items[s.buildings.index(lot).?].ready = s.time.tick;
        try rooms.enter(s, lot);
        const f = rooms.current(s).?;
        const l = f.layout;
        try t.expectEqual(ref.width, l.width);
        try t.expectEqual(ref.depth, l.depth);
        try t.expectApproxEqAbs(ref.height, l.height, 0.001);
        try t.expectEqual(ref.blocks, l.blocks.len);
        try t.expectEqual(ref.places, l.places.len);
        try t.expectEqual(ref.posts, l.posts.len);
        try t.expectEqual(ref.actions, l.uses.len + 1);
        try t.expectEqual(ref.lamps, l.lights.len);
        try t.expect(f.passable(p.x, p.z));
        try cameras(s, f);
        var grid = Floor{};
        const clear = grid.reach(f, p);
        var posts: std.StaticBitSet(8) = .empty;
        var actions: std.StaticBitSet(8) = .empty;
        var door: ?Floor.Point = null;
        var blocked: usize = 0;
        for (grid.todo[0..grid.end]) |tile| {
            const at = Floor.point(f, tile);
            p.x = at.x;
            p.z = at.z;
            for (l.posts, 0..) |post, k| {
                if (posts.isSet(k)) continue;
                p.yaw = std.math.atan2(f.origin[0] + post.x - at.x, f.origin[2] + post.z - at.z);
                if (f.target(s)) |who| {
                    if (who.post == k and who.use == .speak) {
                        const face = rooms.employee(s, lot, @intCast(k), l.person);
                        try t.expectEqualStrings(face.name, who.label);
                        posts.set(k);
                        try cameras(s, f);
                    }
                }
            }
            if (actions.count() < l.uses.len or door == null) {
                for (0..4) |turn| {
                    p.yaw = @as(f64, @floatFromInt(turn)) * std.math.pi / 2.0;
                    const target = f.target(s) orelse continue;
                    if (target.use == .leave) door = at;
                    for (l.uses, 0..) |u, k| if (std.mem.eql(u8, target.label, u.label)) {
                        actions.set(k);
                    };
                }
            }
            for ([_][2]f64{ .{ 0.2, 0 }, .{ -0.2, 0 }, .{ 0, 0.2 }, .{ 0, -0.2 } }) |delta| {
                if (f.passable(at.x + delta[0], at.z + delta[1])) continue;
                rooms.move(s, delta[0], delta[1]);
                try t.expect(p.x == at.x and p.z == at.z);
                if (blocked % 17 == 0) try cameras(s, f);
                blocked += 1;
            }
        }
        try t.expectEqual(ref.clear, clear);
        try t.expectEqual(l.posts.len, posts.count());
        try t.expectEqual(l.uses.len, actions.count());
        try t.expect(blocked > 20);
        p.x = door.?.x;
        p.z = door.?.z;
        p.sync();
        var event = @import("../game/simulation/events.zig").Event{ .tick = s.time.tick, .kind = .owner };
        try rooms.use(s, 0, &event);
        try t.expectEqual(.foot, p.mode);
        try t.expectEqual(outside, [2]f64{ p.x, p.z });
    }
}

const geo = @import("../presentation/rendering/mesh.zig");
const Contents = @import("../presentation/room_displays.zig").Contents;

fn displayed(s: *Sim, name: []const u8, expected: Contents) !usize {
    const lot = try fixture.lotOf(s, name);
    const layout = @import("content").rooms.find(name).?;
    const c = try Contents.read(s, layout.key, lot);
    try t.expectEqualDeep(expected, c);
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    try c.draw(&mesh, layout.key, @splat(0));
    for (mesh.vertices.items) |v| {
        try t.expect(@abs(v.pos[0]) <= layout.width / 2);
        try t.expect(@abs(v.pos[2]) <= layout.depth / 2);
        try t.expect(v.pos[1] >= 0 and v.pos[1] <= layout.height);
    }
    return mesh.vertices.items.len;
}

test "interior parity route markers follow the depot through reload" {
    var f = try fixture.operations();
    defer f.deinit();
    const s = &f.sim;
    const depot = "bus_depot";
    const stops = try displayed(s, depot, .{ .stops = 2 });
    try t.expect(stops > 0);
    try t.expectEqualDeep(Contents{}, try Contents.read(s, "depot", try fixture.lotOf(s, "fossil_lab")));
    try f.restart();
    try t.expectEqual(stops, try displayed(s, depot, .{ .stops = 2 }));
}

test "interior parity fossil trays, egg lamps and hatchlings follow the live park and reload" {
    var f = try @import("../game/missions/story_comparison_test.zig").opened();
    defer f.deinit();
    const s = &f.sim;
    const lab = "fossil_lab";
    const nursery = "hatchery";
    try s.submit(.{ .build = .{ .type = lab, .x = 60, .z = 13, .rotation = 2 } });
    const venue = s.buildings.get(try fixture.lotOf(s, lab)).?;
    while (s.time.tick < venue.ready) try s.step();
    const base = try displayed(s, nursery, .{});
    try t.expectEqual(@as(usize, 0), try displayed(s, lab, .{}));
    s.research.?.r.species[1].fossils = 5;
    s.research.?.r.species[2].fossils = 6;
    const all = try displayed(s, lab, .{ .trays = 8 });
    try t.expect(all > 0);
    s.research.?.r.species[1].fossils = 1;
    s.research.?.r.species[2].fossils = 2;
    const three = try displayed(s, lab, .{ .trays = 3 });
    try t.expectEqual(all * 3, three * 8);
    const now = s.time.tick;
    try s.submit(.{ .incubate = .{ .species = "edmontosaurus" } });
    const one = try displayed(s, nursery, .{ .eggs = 1 });
    try t.expect(one > base);
    for (0..15) |_| try s.step();
    try s.submit(.{ .incubate = .{ .species = "edmontosaurus" } });
    const two = try displayed(s, nursery, .{ .eggs = 2 });
    try t.expect(two > one);
    try f.restart();
    try t.expectEqual(two, try displayed(s, nursery, .{ .eggs = 2 }));
    try t.expectEqual(three, try displayed(s, lab, .{ .trays = 3 }));
    while (s.time.tick < now + 450) try s.step();
    const mixed = try displayed(s, nursery, .{ .eggs = 1, .young = 1 });
    try t.expect(mixed > two);
    try f.restart();
    try t.expectEqual(mixed, try displayed(s, nursery, .{ .eggs = 1, .young = 1 }));
    for (0..15) |_| try s.step();
    try t.expect(try displayed(s, nursery, .{ .young = 2 }) > mixed);
    for (0..2) |_| try s.submit(.{ .sell_hatchling = .{ .species = "edmontosaurus" } });
    try t.expectEqual(base, try displayed(s, nursery, .{}));
    var decoded: usize = 0;
    while ((try Contents.read(s, "lab", 0)).trays > 0) : (decoded += 1) {
        if (decoded >= 12000) return error.StalledDecoder;
        try @import("../game/research/research.zig").advance(s);
    }
    try t.expectEqual(@as(usize, 0), try displayed(s, lab, .{}));
}

test "interior parity headquarters desk journal grows and the tooth appears only after discovery" {
    var f = try @import("../game/missions/story_comparison_test.zig").opened();
    defer f.deinit();
    const s = &f.sim;
    const hq = try fixture.lotOf(s, "park_hq");
    const initial = try Contents.read(s, "hq", hq);
    try t.expect(!initial.tooth);
    const before = try displayed(s, "park_hq", initial);
    const story = @import("../game/missions/story.zig");
    try story.journal(s, .tracks, 0);
    try t.expectEqual(@min(initial.pages + 1, 15), (try Contents.read(s, "hq", hq)).pages);
    for (0..16) |_| try story.journal(s, .tracks, 0);
    s.story.flags.tooth = true;
    const after = try displayed(s, "park_hq", .{ .pages = 15, .tooth = true });
    try t.expect(after > before);
    try f.restart();
    try t.expectEqual(after, try displayed(s, "park_hq", .{ .pages = 15, .tooth = true }));
    try rooms.enter(s, hq);
    const frame = rooms.current(s).?;
    for (frame.layout.uses) |u| {
        if (!std.mem.eql(u8, u.action, "computer")) continue;
        s.owner.x = frame.origin[0] + u.x + 0.15;
        s.owner.z = frame.origin[2] + u.z;
        var event = @import("../game/simulation/events.zig").Event{ .kind = .owner, .tick = s.time.tick };
        try rooms.use(s, 0, &event);
        try t.expectEqualStrings("computer", event.detail);
        try t.expectApproxEqAbs(frame.origin[0] + u.x, s.owner.x, 0.001);
        try t.expectApproxEqAbs(frame.origin[2] + u.z, s.owner.z, 0.001);
        try t.expectEqual(.room, s.owner.mode);
        return;
    }
    return error.NoComputer;
}

const staff = @import("../presentation/room_staff.zig");
const people = @import("../presentation/people.zig");
const Handle = @import("../game/simulation/entities.zig").Handle;

const Watcher = struct {
    yaw: f32 = 0,
    who: ?Handle = null,
    style: people.Style = undefined,

    pub fn person(o: *Watcher, h: Handle, style: people.Style, _: geo.Vec, yaw: f32, _: f32) !bool {
        if (o.who) |old| try t.expect(old.eql(h));
        o.who = h;
        o.yaw = yaw;
        o.style = style;
        return true;
    }
};

test "interior parity a clinic worker turns, looks back, greets and keeps one cast across a cold load" {
    const story = @import("../game/missions/story.zig");
    var dir = try std.Io.Dir.cwd().openDir(t.io, "assets/staff", .{});
    defer dir.close(t.io);
    var identity: ?u8 = null;
    for ([_]bool{ false, true }) |assigned_first| {
        // This seed was built with an empty cast, like a prebuilt park.
        var f = try fixture.operations();
        defer f.deinit();
        try story.load(t.allocator, t.io, dir);
        defer story.unload();
        try f.restart();
        const s = &f.sim;
        const id = try fixture.lotOf(s, "first_aid");
        const row = &s.buildings.rows.items[s.buildings.index(id).?];
        row.broken = true;
        const blank = s.story.memory;
        try t.expectError(error.ClosedBuilding, rooms.enter(s, id));
        try t.expectEqualDeep(blank, s.story.memory);
        row.broken = false;
        while (s.time.tick % 15 != 14) try s.step();
        if (assigned_first) try s.step();
        const m = &park.world.get().map;
        const door = @import("../game/buildings/construction.zig").door(row.*, s.catalog.?.data(), s.time.tick);
        const pos = m.cellCenter(@mod(door, m.n), @divTrunc(door, m.n));
        try owner.place(s, pos.x, pos.z, 0);
        try rooms.enter(s, id);
        const cast = s.story.memory.at(id) orelse return error.NoEmployee;
        if (identity) |other| try t.expectEqual(other, cast);
        identity = cast;
        const employee = rooms.employee(s, id, 0, 0);
        try t.expectEqualStrings(employee.name, story.speaker(s, id).?);
        const frame = rooms.current(s).?;
        const post = frame.layout.posts[0];
        const origin: geo.Vec = .{ @floatCast(frame.origin[0]), @floatCast(frame.origin[1]), @floatCast(frame.origin[2]) };
        const x = frame.origin[0] + post.x;
        const z = frame.origin[2] + post.z;
        s.owner.x = x + @sin(post.yaw + 2.7);
        s.owner.z = z + @cos(post.yaw + 2.7);
        s.owner.yaw = post.yaw + 2.7 - std.math.pi;
        s.owner.sync();
        try t.expect(frame.passable(s.owner.x, s.owner.z));
        try t.expectEqualStrings(employee.name, frame.target(s).?.label);
        const hash = try s.digest(t.allocator);
        var observer = Watcher{};
        var room = staff.State{};
        try room.draw(&observer, s, frame.layout, origin, 0.125);
        try t.expectApproxEqAbs(post.yaw + 1.35, @as(f64, observer.yaw), 0.0001);
        try t.expect(observer.style.look[3] > 0.6);
        try room.draw(&observer, s, frame.layout, origin, 0.25);
        try t.expectApproxEqAbs(post.yaw + 2.7, @as(f64, observer.yaw), 0.0001);
        const face = observer.style.type_id;
        const colors = observer.style.look[0..2].*;
        try t.expectEqual(hash, try s.digest(t.allocator));
        try s.step();
        try t.expectEqual(cast, s.story.memory.at(id).?);
        var event = @import("../game/simulation/events.zig").Event{ .kind = .owner, .tick = s.time.tick };
        try rooms.use(s, 0, &event);
        try t.expectEqual(cast, s.story.talk.?.person);
        try f.restart();
        try t.expectEqual(cast, s.story.talk.?.person);
        try t.expectEqualStrings(employee.name, rooms.current(s).?.target(s).?.label);
        try room.draw(&observer, s, frame.layout, origin, 0.25);
        try t.expectEqual(face, observer.style.type_id);
        try t.expectEqual(colors, observer.style.look[0..2].*);
        s.owner.x += 6;
        try room.draw(&observer, s, frame.layout, origin, 0.25);
        try t.expectApproxEqAbs(post.yaw, @as(f64, observer.yaw), 0.0001);
        try t.expectEqual(@as(f32, 0), observer.style.look[3]);
    }
}
