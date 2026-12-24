//! On-foot play in managed parks has different recovery and service rules.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const field = @import("field_test.zig");
const owner = @import("../player/owner.zig");
const needs = @import("../player/owner_needs.zig");
const health = @import("survival_health.zig");
const rooms = @import("../buildings/rooms.zig");
const records = @import("../buildings/building_records.zig");
const build = @import("../buildings/construction.zig");
const HZ = @import("../../integration/clock.zig").HZ;

fn openPark(s: *Sim) void {
    s.progress.mode = .sandbox;
    @import("../wildlife/wildlife.zig").prepare(s);
    if (s.research) |*tech| @memset(tech.r.unlocked, true);
}

fn sandbox(bytes: []const u8) !Sim {
    var s = try field.load(bytes);
    openPark(&s);
    return s;
}

fn maul(s: *Sim, animal: usize, lot: ?u32) !void {
    const p = &s.owner;
    const cash = s.economy.?.cash;
    const before = p.maulings;
    s.story.talk = .{ .lot = lot orelse 0, .person = 1, .node = 0 };
    p.spared_until = 0;
    health.bite(s, animal, 1);
    try t.expect(p.dead);
    try owner.advance(s, 1);
    try t.expectEqual(0.5, p.health);
    try t.expect(s.story.talk == null);
    try t.expect(p.mode == .foot and !p.dead);
    try t.expectEqual(cash - 2500, s.economy.?.cash);
    try t.expectEqual(s.time.tick + 45 * HZ, p.spared_until);
    if (lot) |id| {
        const entry = s.buildings.get(id).?;
        const spot = @import("../buildings/decks.zig").Frame.init(s, entry).origin;
        try t.expect(std.math.hypot(p.x - spot[0], p.z - spot[2]) < 13);
    } else {
        const m = &park.world.get().map;
        const at = m.cellCenter(64, 7);
        try t.expect(std.math.hypot(p.x - at.x, p.z - at.z) < 4);
    }
    s.time.tick = p.spared_until - 1;
    health.bite(s, animal, 1);
    try t.expect(!p.dead);
    try t.expectEqual(0.5, p.health);
    s.time.tick += 1;
    health.bite(s, animal, 0.1);
    try t.expectApproxEqAbs(0.4, p.health, 1e-9);
    try t.expectEqual(before + 1, p.maulings);
}

test "field parity a park mauling ends talk and gives half health at landing, HQ or the nearest clinic" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    // Start with a loose adult. Switch to the managed park before any bite.
    var s = try field.load(bytes);
    defer s.deinit();
    const h = try @import("../dinosaurs/hatch.zig").founder(&s.population.?, s.catalog.?.data(), .{ .species = "allosaurus", .x = 64, .z = 11 }, true);
    openPark(&s);
    try field.place(&s, 64, 20, 0);
    try maul(&s, h.index, null);
    const hq = try build.build(&s, .{ .type = "park_hq", .x = 54, .z = 9 });
    s.time.tick += 1000;
    try build.tick(&s);
    try maul(&s, h.index, hq);
    try @import("../../world/edit.zig").apply(&s, &.{.{ .tool = .path, .x = 57, .z = 28, .width = 15 }});
    const clinic = try build.build(&s, .{ .type = "first_aid", .x = 68, .z = 26 });
    _ = try build.build(&s, .{ .type = "first_aid", .x = 58, .z = 26 });
    s.time.tick += 1000;
    try build.tick(&s);
    try field.place(&s, 68, 23, 0);
    try maul(&s, h.index, clinic);
}

test "field parity the park owner rests and uses food, drink, dining and restroom services without a guest payment" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try sandbox(bytes);
    defer s.deinit();
    const p = &s.owner;
    p.hunger = 0;
    p.thirst = 0;
    p.bladder = 0;
    p.energy = 1;
    p.speed = 1.6;
    for (0..300 * HZ) |_| needs.tick(p);
    try t.expectApproxEqAbs(0.5, p.hunger, 1e-8);
    try t.expectApproxEqAbs(0.6, p.thirst, 1e-8);
    try t.expectApproxEqAbs(300.0 / 520.0, p.bladder, 1e-8);
    try t.expectApproxEqAbs(400.0 / 700.0, p.energy, 1e-8);
    p.mode = .sitting;
    for (0..3 * HZ) |_| needs.tick(p);
    try t.expectApproxEqAbs(0.25 + 400.0 / 700.0, p.energy, 1e-8);
    p.mode = .foot;
    const before = s.economy.?.cash;
    const data = s.catalog.?.data();
    s.time.tick = 1000;
    for ([_][]const u8{ "food_stand", "drinks_stand", "restaurant", "restroom" }) |kind| {
        const id = try s.buildings.add(s.allocator, data, try records.typeIndex(data, kind), .{ .x = 56, .z = 18 }, 0);
        if (std.mem.eql(u8, kind, "restroom")) {
            try rooms.enter(&s, id);
            const f = rooms.current(&s).?;
            for (f.layout.uses) |use| if (std.mem.eql(u8, use.action, "bladder")) {
                p.x = f.origin[0] + use.x;
                p.z = f.origin[2] + use.z;
                try s.submit(.{ .owner = .use });
                break;
            } else return error.NoRestroomAction;
            try t.expectEqual(0, p.bladder);
            owner.leaveLot(&s);
            continue;
        }
        const dine = std.mem.eql(u8, kind, "restaurant");
        if (dine) {
            p.thirst = 0.5;
            p.hunger = 0.5;
        }
        needs.serve(&s, id, true, dine);
        try t.expectEqual(1, s.buildings.get(id).?.wear);
        if (dine or std.mem.eql(u8, kind, "food_stand")) try t.expectEqual(0, p.hunger);
        if (dine or std.mem.eql(u8, kind, "drinks_stand")) try t.expectEqual(0, p.thirst);
    }
    try t.expectEqual(1, p.energy);
    try t.expectEqual(before, s.economy.?.cash);
}

test "field parity public venues allow walking inside and back out, including the HQ desk" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try sandbox(bytes);
    defer s.deinit();
    const data = s.catalog.?.data();
    const p = &s.owner;
    const x = p.x;
    const z = p.z;
    var count: u32 = 0;
    var desk = false;
    s.time.tick = 1000;
    for (data.buildings, 0..) |definition, index| {
        if (@import("content").rooms.find(definition.id) == null) continue;
        // Include the small buildings that are still usable from old parks
        // even when they cannot be purchased in a new construction menu.
        const id = s.buildings.next_id;
        s.buildings.next_id += 1;
        try s.buildings.rows.append(s.allocator, .{ .id = id, .kind = @intCast(index), .site = .{ .x = 56, .z = 18 }, .started = 0, .ready = 0 });
        try rooms.enter(&s, id);
        const f = rooms.current(&s).?;
        const before = p.z;
        try owner.steer(&s, .{ .forward = 1, .running = false, .ticks = 1, .yaw = std.math.pi });
        try owner.advance(&s, 1);
        try t.expectApproxEqAbs(1.6 / 15.0, before - p.z, 1e-7);
        if (std.mem.eql(u8, definition.id, "park_hq")) {
            for (f.layout.uses) |seat| if (std.mem.eql(u8, seat.action, "computer")) {
                p.x = f.origin[0] + seat.x;
                p.z = f.origin[2] + seat.z;
                try s.submit(.{ .owner = .use });
                try t.expectApproxEqAbs(1.5 * std.math.pi, p.yaw, 1e-6);
                desk = true;
                break;
            };
        }
        p.x = f.origin[0];
        p.z = f.origin[2] + f.layout.depth / 2 - 0.58;
        try t.expect(f.target(&s).?.use == .leave);
        try s.submit(.{ .owner = .use });
        try t.expect(p.mode == .foot and p.lot == 0);
        try t.expectApproxEqAbs(x, p.x, 1e-7);
        try t.expectApproxEqAbs(z, p.z, 1e-7);
        count += 1;
    }
    try t.expect(desk);
    try t.expectEqual(24, count);
}

const deck = @import("../buildings/decks.zig");
const fixture = @import("../staff/operation_test.zig");
const interaction = @import("../player/interaction.zig");
const walkway = @import("../player/owner_deck.zig");

fn climb(s: *Sim, lot: u32) !deck.Way {
    const way = deck.route(s, lot) orelse return error.NoDeck;
    const p = &s.owner;
    const start = way.sample(0, false);
    try owner.place(s, start.pos[0], start.pos[2], start.yaw);
    try owner.enterDeck(s, lot);
    var height = start.pos[1];
    for (0..600) |_| {
        try owner.steer(s, .{ .running = false, .forward = 1, .yaw = walkway.aim(&way, p, false) });
        try owner.advance(s, 1);
        try t.expect(p.mode == .deck and @abs(p.y - height) < 0.11);
        height = p.y;
        if (p.deck_dist >= way.total) break;
    }
    try t.expectEqual(way.total, p.deck_dist);
    try t.expect(way.canStand(.{ p.x, p.y, p.z }));
    try t.expectApproxEqAbs(way.frame.origin[1] + deck.level(way.kind).?, p.y, 1e-6);
    return way;
}

test "field parity platform and tower rails let the owner back up without skipping to the stairhead" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const p = &s.owner;
    for ([_]u32{ 4, 13 }) |lot| {
        const way = try climb(s, lot);
        const landing = way.points[way.size - 1];
        // Follow the long edge to its limit without crossing the rail.
        const step = if (way.kind == .viewing) deck.Point{ 1, 0, 0 } else deck.Point{ 0, 0, 1 };
        const across = way.frame.world(step) - way.frame.origin;
        const yaw = std.math.atan2(across[0], across[2]);
        try owner.steer(s, .{ .running = false, .forward = 1, .yaw = yaw, .ticks = 40 });
        for (0..40) |_| try owner.advance(s, 1);
        try t.expect(way.canStand(.{ p.x, p.y, p.z }));
        try t.expect(std.math.hypot(p.x - landing[0], p.z - landing[2]) > 0.55);
        // Backing up walks back across the floor, never to the stairhead.
        try owner.steer(s, .{ .running = false, .forward = -1, .yaw = yaw, .ticks = 20 });
        for (0..20) |_| {
            try owner.advance(s, 1);
            try t.expectEqual(way.total, p.deck_dist);
            try t.expect(std.math.hypot(p.x - p.px, p.z - p.pz) <= 0.11);
        }
        // Then he walks down the stairs and off onto the ground.
        for (0..600) |_| {
            try owner.steer(s, .{ .running = false, .forward = 1, .yaw = walkway.aim(&way, p, true) });
            try owner.advance(s, 1);
            if (p.mode == .foot) break;
            try t.expect(std.math.hypot(p.x - p.px, p.z - p.pz) <= 0.11);
        }
        try t.expect(p.mode == .foot);
    }
}

test "field parity the deck prompt and greeting follow a named visitor at the rail" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const h = try fixture.firstCouple(s);
    const way = try climb(s, 4);
    const p = &s.owner;
    // Stand at the stairhead, just over half a meter from the first seat.
    const head = way.points[way.size - 1];
    p.x = head[0];
    p.z = head[2];
    const party = &s.visits.parties.items[0];
    party.phase = .serving;
    party.goal = .{ .lot = 4, .service = .view };
    party.due = s.time.tick + deck.visitTicks(s, 4, 10, party.size) / 2;
    const g = park.guests;
    const k = &s.visitors.kernel;
    k.setF(h.index, g.FLAGS, g.USED | g.IN_PARK | g.HIDDEN);
    s.population.?.registry.get(h).?.visible = false;
    const at = way.rail(0);
    p.yaw = std.math.atan2(at.pos[0] - p.x, at.pos[2] - p.z);
    const target = interaction.target(s).?;
    try t.expect(target.kind == .guest and target.h.?.eql(h));
    var buf: [160]u8 = undefined;
    const prompt = target.promptKeys(&buf, "J", "Q");
    try t.expect(std.mem.startsWith(u8, prompt, "J"));
    try t.expect(std.mem.indexOf(u8, prompt, target.person.?.first) != null and std.mem.indexOf(u8, prompt, target.person.?.last) != null);
    try s.submit(.{ .owner = .use });
    try t.expect(p.mode == .deck and s.visits.feedback.note(h.index).saw(.met_owner));
    // Facing away, or with the guest gone, F has nothing on a deck (0.3.1).
    p.yaw += std.math.pi;
    try t.expectEqual(null, interaction.target(s));
    k.setF(h.index, g.FLAGS, g.USED | g.HIDDEN | g.DEAD);
    p.yaw -= std.math.pi;
    try t.expectEqual(null, interaction.target(s));
}

fn walkTicks(s: *Sim, yaw: f64, count: u16) !void {
    try owner.steer(s, .{ .running = false, .yaw = yaw, .ticks = count, .forward = 1 });
    for (0..count) |_| try owner.advance(s, 1);
}

test "field parity footbridge junction keeps pedestrians on their own level and behind the rails" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const m = &park.world.get().map;
    const p = &s.owner;
    try s.submit(.{ .edit = &.{
        .{ .tool = .level, .x = 95, .z = 60, .width = 11, .depth = 11, .amount = 2 },
        .{ .tool = .clear, .x = 95, .z = 60, .width = 11, .depth = 11 },
    } });
    const bits = park.map.BRIDGE_OVER | park.map.BRIDGE_FOOT | park.map.BRIDGE_ALONG_Z;
    for (96..105) |x| _ = m.setCell(@intCast(65 * 128 + x), park.map.ROAD, 0, 0, 0, false);
    for (62..69) |z| {
        const path = park.map.PATH | if (z == 65) park.map.ROAD else @as(u8, 0);
        _ = m.setCell(@intCast(z * 128 + 100), path, bits, 0, 7, false);
    }
    // The road goes east, and never gains the five metres to the path.
    const east = std.math.pi / 2.0;
    try field.place(s, 99, 65, east);
    try walkTicks(s, east, 30);
    try t.expect(p.under_deck);
    try t.expectApproxEqAbs(m.heightAt(p.x, p.z), p.y, 1e-6);
    try walkTicks(s, 0, 21);
    try t.expect(p.under_deck and p.z < 132);
    try walkTicks(s, east, 19);
    try t.expect(!p.under_deck and p.x > 202);
    // The path goes south. Turning toward the road meets its handrail.
    try field.place(s, 100, 64, 0);
    try walkTicks(s, 0, 19);
    try t.expect(!p.under_deck);
    try t.expectApproxEqAbs(7.0, p.y, 1e-6);
    try walkTicks(s, east, 21);
    try t.expect(!p.under_deck and p.x < 202);
    try walkTicks(s, std.math.pi, 25);
    try t.expect(p.z < 130);
    try t.expectApproxEqAbs(7.0, p.y, 1e-6);
}

test "field parity tunnel holds the enclosed eye on both stairs before restoring the open camera" {
    const Catalog = @import("../../integration/catalog.zig").Catalog;
    const Capture = @import("../../saves/format.zig").Capture;
    var catalog = try Catalog.defaults(t.allocator);
    defer catalog.deinit();
    defer park.world.shutdown();
    const island = try @import("../../world/island.zig").create(t.allocator, &catalog, 12345, 128);
    defer t.allocator.free(island.bytes);
    var s = try Sim.init(try Capture.parse(island.bytes), t.allocator);
    defer s.deinit();
    try @import("../simulation/command.zig").load(&s, @import("content").file("examples/open.json"));
    try s.flush();
    while (s.time.tick < 615) try s.step();
    try s.submit(.{ .edit = &.{.{ .tool = .path, .x = 52, .z = 25 }} });
    const lot = s.buildings.next_id;
    try s.submit(.{ .build = .{ .type = "viewing_dome", .x = 51, .z = 47, .door = .{ .x = 52, .z = 26, .rotation = 2 } } });
    try s.flush();
    while (s.time.tick < s.buildings.get(lot).?.ready or s.time.tick < s.buildings.get(lot + 1).?.ready) try s.step();
    const way = deck.route(&s, lot + 1).?;
    const p = &s.owner;
    const start = way.sample(0, false);
    try owner.place(&s, start.pos[0], start.pos[2], start.yaw);
    try owner.enterDeck(&s, lot + 1);
    p.first = false;
    var control = @import("../../presentation/walk.zig").Controls{};
    var camera = @import("../../presentation/rendering/camera.zig").Orbit{ .target = @splat(0), .distance = 26, .extent = 256 };
    for ([_]bool{ false, true }) |back| {
        var down = false;
        var up = false;
        var inside: usize = 0;
        for (0..900) |_| {
            if (p.mode == .foot or (!back and p.deck_dist >= way.total)) break;
            try owner.steer(&s, .{ .running = false, .yaw = walkway.aim(&way, p, back), .forward = 1 });
            try owner.advance(&s, 1);
            control.orient(&s, &camera);
            try t.expect(!p.first);
            if (p.mode == .foot or p.deck_dist < way.lengths[1] or p.deck_dist > way.lengths[way.size - 2]) continue;
            try t.expectEqual(0, camera.distance);
            inside += 1;
            if (camera.pitch > 0.40) down = true;
            if (camera.pitch < -0.40) up = true;
            if (@abs(camera.pitch) > 0.4) {
                p.yaw += std.math.pi * 0.5;
                control.orient(&s, &camera);
                try t.expect(@abs(camera.pitch) < 0.08);
            }
        }
        try t.expect(down and up and inside > 180);
        if (!back) {
            try t.expectEqual(way.total, p.deck_dist);
            try t.expect(camera.distance > 0);
        }
    }
    try t.expect(p.mode == .foot);
}

test "field parity indoors the chase shortens to four metres and gives way to the owner's eyes against a wall" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try sandbox(bytes);
    defer s.deinit();
    const hq = try build.build(&s, .{ .type = "park_hq", .x = 54, .z = 9 });
    s.time.tick += 1000;
    try build.tick(&s);
    try rooms.enter(&s, hq);
    const room = rooms.current(&s).?;
    const p = &s.owner;
    p.pitch = 0.22;
    var controls = @import("../../presentation/walk.zig").Controls{ .width = 10 };
    var view = @import("../../presentation/rendering/camera.zig").Orbit{ .target = @splat(0), .distance = 25, .extent = 256 };
    for ([_]f64{ 0.45, 1.35, 1.70, 6 }) |gap| {
        p.first = true;
        p.z = room.origin[2] + room.layout.depth / 2 - gap;
        p.sync();
        controls.orient(&s, &view);
        const eyes = view;
        try s.submit(.{ .owner = .view });
        controls.orient(&s, &view);
        try t.expect(!p.first);
        if (gap < 1.55) {
            try t.expectEqual(0, view.distance);
            try t.expectEqual(eyes, view);
        } else {
            try t.expectApproxEqAbs(@as(f32, @floatCast(@min(4, gap - 0.25))), view.distance, 0.125);
        }
    }
    try t.expectEqual(10, controls.width);
}

/// Hold forward toward a spot until he is within `near` of it.
fn headFor(s: *Sim, way: *const deck.Way, x: f64, z: f64, near: f64, run: bool) !void {
    const p = &s.owner;
    const goal = way.frame.world(.{ x, 0, z });
    for (0..300) |_| {
        if (std.math.hypot(goal[0] - p.x, goal[2] - p.z) < near) return;
        try owner.steer(s, .{ .running = run, .forward = 1, .yaw = std.math.atan2(goal[0] - p.x, goal[2] - p.z) });
        try owner.advance(s, 1);
        try t.expect(std.math.hypot(p.x - p.px, p.z - p.pz) < 0.75);
    }
    const at = way.frame.local(.{ p.x, p.y, p.z });
    std.debug.print("stuck at {d:.2} {d:.2} {d:.2} on the way to {d:.2} {d:.2}, {s}\n", .{ at[0], at[1], at[2], x, z, @tagName(p.mode) });
    return error.Stuck;
}

test "a viewing platform is climbed by holding forward, walking or running, from any angle in front" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const p = &s.owner;
    const way = deck.route(s, 4).?;
    const top = way.frame.origin[1] + deck.level(way.kind).?;
    for ([_]bool{ false, true }) |run| for ([_]f64{ -40, -20, 0, 20, 40 }) |deg| for ([_]f64{ -0.7, -0.4, 0, 0.4, 0.7 }) |off| {
        // Held straight he would cross the foot of the stair `off` from its middle.
        const turn = std.math.degreesToRadians(deg);
        const from = way.frame.world(.{ off + @sin(turn) * 1.5, 0, 1.3 + @cos(turn) * 1.5 });
        const foot = way.frame.world(.{ off, 0, 1.3 });
        const yaw = std.math.atan2(foot[0] - from[0], foot[2] - from[2]);
        try owner.place(s, from[0], from[2], yaw);
        for (0..120) |_| {
            try owner.steer(s, .{ .running = run, .forward = 1, .yaw = yaw });
            try owner.advance(s, 1);
            try t.expect(std.math.hypot(p.x - p.px, p.z - p.pz) < 0.75);
        }
        errdefer std.debug.print("run {} heading {} offset {} reached {d:.2}\n", .{ run, deg, off, p.y - way.frame.origin[1] });
        try t.expect(p.mode == .deck);
        try t.expectApproxEqAbs(top, p.y, 1e-6);
        // Down again from a corner, straight at the front rail.
        try headFor(s, &way, if (off < 0) -0.6 else 0.6, -0.3, 0.15, run);
        const back = way.frame.world(.{ 0, 0, 5 }) - way.frame.origin;
        for (0..60) |_| {
            try owner.steer(s, .{ .running = run, .forward = 1, .yaw = std.math.atan2(back[0], back[2]) });
            try owner.advance(s, 1);
        }
        try t.expect(p.mode == .foot);
    };
}

test "a tower is entered from any side and climbed from landing to landing" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const p = &s.owner;
    const m = &park.world.get().map;
    const way = deck.route(s, 13).?;
    var sides: usize = 0;
    for ([_]bool{ false, true }) |run| for (0..4) |side| for ([_]f64{ -1.2, 0, 1.2 }) |off| {
        const out = [_][2]f64{ .{ off, 3.6 }, .{ -3.6, off }, .{ off, -3.6 }, .{ 3.6, off } };
        const start = way.frame.world(.{ out[side][0], 0, out[side][1] });
        const inner = way.frame.world(.{ out[side][0] * 0.8, 0, out[side][1] * 0.8 });
        const a = m.cellOf(start[0], start[2]);
        const b = m.cellOf(inner[0], inner[2]);
        if (m.isBuilt(a.x, a.z) or !m.isWalkable(a.x, a.z) or m.fenced(a.x, a.z, b.x, b.z)) continue;
        sides += 1;
        try owner.place(s, start[0], start[2], 0);
        errdefer std.debug.print("run {} side {} offset {}\n", .{ run, side, off });
        // Round the stairs to the west end, then up with careless turns.
        const reach = 0.35;
        if (side == 3) try headFor(s, &way, 1.8, 1.6, reach, run);
        if (side == 0 or side == 3) try headFor(s, &way, -1.7, 1.6, reach, run);
        if (side == 2) try headFor(s, &way, -1.7, -1.6, reach, run);
        try headFor(s, &way, -1.7, 0, reach, run);
        try t.expect(p.mode == .deck);
        for (0..4) |flight| {
            const sign: f64 = if (flight & 1 == 0) 1 else -1;
            const yaw_to = way.frame.world(.{ sign, 0, 0 }) - way.frame.origin;
            const yaw = std.math.atan2(yaw_to[0], yaw_to[2]);
            // Aimed off to one side, the rails keep him on the stair.
            for (0..75) |_| {
                try owner.steer(s, .{ .running = run, .forward = 1, .yaw = yaw + (if (off < 0) @as(f64, -0.3) else 0.3) });
                try owner.advance(s, 1);
            }
            try t.expectApproxEqAbs(way.frame.origin[1] + 2.14 * @as(f64, @floatFromInt(flight + 1)), p.y, 1e-6);
            if (flight < 3) try headFor(s, &way, 1.7 * sign, 0.45 * sign, 0.2, run);
        }
        try t.expect(p.deck_dist >= way.total);
        // Down again: pushing at the rail beside the opening finds the stair.
        try headFor(s, &way, -1.7, -0.05, 0.1, false);
        const down = way.frame.world(.{ 1, 0, 0 }) - way.frame.origin;
        for (0..60) |_| {
            try owner.steer(s, .{ .running = run, .forward = 1, .yaw = std.math.atan2(down[0], down[2]) });
            try owner.advance(s, 1);
        }
        try t.expectApproxEqAbs(way.frame.origin[1] + 6.42, p.y, 1e-6);
    };
    try t.expect(sides >= 6);
}

test "a tower inside fences lets nobody through them" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const p = &s.owner;
    const m = &park.world.get().map;
    const way = deck.route(s, 13).?;
    const e = s.buildings.get(13).?;
    // Fence every side of its footprint.
    const x: i64 = e.site.x;
    const z: i64 = e.site.z;
    for (0..3) |i| {
        const k: i64 = @intCast(i);
        for ([_]i64{ 0, 3 }) |edge| {
            _ = m.setEdge(0, (z + edge) * m.n + x + k, park.map.FENCE_BASIC);
            _ = m.setEdge(1, (z + k) * (m.n + 1) + x + edge, park.map.FENCE_BASIC);
        }
    }
    for (0..4) |side| for ([_]f64{ -1.2, 0, 1.2 }) |off| {
        const ways = [_]deck.Point{ .{ 0, 0, 1 }, .{ -1, 0, 0 }, .{ 0, 0, -1 }, .{ 1, 0, 0 } };
        const d = ways[side];
        const at = d * @as(deck.Point, @splat(2)) + deck.Point{ d[2], 0, -d[0] } * @as(deck.Point, @splat(off));
        const from = way.frame.world(at);
        const out = way.frame.world(d) - way.frame.origin;
        try owner.place(s, way.points[0][0], way.points[0][2], 0);
        p.mode = .deck;
        p.lot = 13;
        p.x = from[0];
        p.y = from[1];
        p.z = from[2];
        for (0..40) |_| {
            try owner.steer(s, .{ .running = true, .forward = 1, .yaw = std.math.atan2(out[0], out[2]) });
            try owner.advance(s, 1);
        }
        const now = way.frame.local(.{ p.x, p.y, p.z });
        try t.expect(p.mode == .deck and p.exposed() and @max(@abs(now[0]), @abs(now[2])) <= 3);
    };
    // Nor does the use key reach in through them.
    try owner.place(s, way.points[0][0], way.points[0][2], 0);
    try t.expectError(error.MoveCloser, owner.enterDeck(s, 13));
}
