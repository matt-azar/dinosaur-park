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
    try t.expectEqual(23, count);
}
