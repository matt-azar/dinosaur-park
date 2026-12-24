//! Paired reserve probes. Use the same 128-cell island for every replay.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const simulation = @import("../simulation/simulation.zig");
const Sim = simulation.Simulation;
const owner = @import("../player/owner.zig");
const wildlife = @import("../wildlife/wildlife.zig");
const forage = @import("../wildlife/forage.zig");
const survival = @import("survival.zig");
const gear = survival.gear;
const camp = @import("camp.zig");
const station = @import("survival_outpost.zig");
const HZ = @import("../../integration/clock.zig").HZ;

pub fn island() ![]u8 {
    var data = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    defer park.world.shutdown();
    // The probes stand the owner at the landing: level it.
    return (try @import("../../world/island.zig").leveled(t.allocator, &data, 987, 128, .sandbox)).bytes;
}

pub fn load(bytes: []const u8) !Sim {
    const input = try @import("../../saves/format.zig").Capture.parse(bytes);
    try simulation.loadMap(input, t.allocator);
    var s = try Sim.init(input, t.allocator);
    errdefer s.deinit();
    s.progress.mode = .reserve;
    wildlife.prepare(&s);
    if (!s.owner.active()) try place(&s, 64, 7, 0);
    return s;
}

pub fn place(s: *Sim, x: i64, z: i64, yaw: f64) !void {
    const p = park.world.get().map.cellCenter(x, z);
    try owner.place(s, p.x, p.z, yaw);
}

fn snare(s: *Sim) !void {
    s.survival.life.pack = .{ .wood = 10, .fiber = 9 };
    try s.submit(.{ .survival = .{ .build = .snare } });
}

test "field parity picks the pack, spear and set snare before the neighboring fire" {
    const bytes = try island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try load(bytes);
    defer s.deinit();
    try snare(&s);
    const st = &s.survival;
    st.gear.spear = .down;
    st.gear.shaft = .{ .x = s.owner.x, .z = s.owner.z };
    st.drop = .{ .x = s.owner.x, .z = s.owner.z, .bag = .{ .wood = 3 } };
    try place(&s, 64, 7, std.math.pi * 0.5);
    try s.submit(.{ .survival = .{ .build = .fire } });
    try t.expect(forage.target(&s) == .pack);
    try s.submit(.{ .survival = .use });
    try t.expect(forage.target(&s) == .spear);
    try s.submit(.{ .survival = .use });
    try t.expectEqualStrings("A snare, set. Nothing yet.", forage.target(&s).prompt());
    const wood = st.life.pack.wood;
    try s.submit(.{ .survival = .use });
    try t.expectEqual(wood, st.life.pack.wood);
}

test "field parity snare holds for the player and fire, speeds up in trees, and resets after theft" {
    const bytes = try island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try load(bytes);
    defer s.deinit();
    try snare(&s);
    const sites = &s.survival.sites;
    const open = sites.items[0].remaining;
    try t.expect(open >= 200 and open <= 420);
    try s.step();
    try t.expectEqual(open, sites.items[0].remaining);
    try place(&s, 64, 7, std.math.pi * 0.5);
    try s.submit(.{ .survival = .{ .build = .fire } });
    try place(&s, 64, 15, 0);
    try s.step();
    try t.expectEqual(open, sites.items[0].remaining);
    sites.items[1].remaining = 0;
    try s.step();
    try t.expect(sites.items[0].remaining < open);
    camp.reset(&s, 0);
    const plain = sites.items[0].remaining;
    try s.submit(.{ .edit = &.{.{ .tool = .tree, .x = 63, .z = 9, .width = 3 }} });
    camp.reset(&s, 0);
    try t.expectApproxEqAbs(plain * 0.6, sites.items[0].remaining, 1e-6);
    sites.items[0].remaining = 0;
    for (1..480 * HZ) |_| try camp.tick(&s);
    try t.expect(sites.items[0].full());
    try camp.tick(&s);
    try t.expect(!sites.items[0].full());
}

test "field parity caught meat keeps age through save and respects the last pack slot" {
    const bytes = try island();
    defer t.allocator.free(bytes);
    const saved = blk: {
        defer park.world.shutdown();
        var s = try load(bytes);
        defer s.deinit();
        try snare(&s);
        const site = &s.survival.sites.items[0];
        site.remaining = 0;
        try s.submit(.{ .survival = .use });
        try t.expectEqual(2, s.survival.life.pack.raw);
        s.survival.life.pack = .{ .cooked = 9 };
        site.remaining = 0;
        for (0..450 * HZ) |_| try camp.tick(&s);
        break :blk try s.checkpoint(t.allocator);
    };
    defer t.allocator.free(saved);
    defer park.world.shutdown();
    var s = try load(saved);
    defer s.deinit();
    try s.submit(.{ .survival = .use });
    const pack = s.survival.life.pack;
    try t.expectEqual(10, pack.meat());
    try t.expectEqual(1, pack.raw);
    try t.expectEqual(384, pack.raw_age);
    try t.expect(!s.survival.sites.items[0].full());
}

test "field parity live rifle takes 1.15 seconds to cycle and three to reload at every speed" {
    const bytes = try island();
    defer t.allocator.free(bytes);
    for ([_]u8{ 1, 4, 0 }) |speed| {
        defer park.world.shutdown();
        var s = try load(bytes);
        defer s.deinit();
        try s.time.setSpeed(speed);
        const g = &s.survival.gear;
        try s.submit(.{ .survival = .{ .fire = .sights } });
        for (0..114) |_| try s.playerFrame(10_000_000);
        try t.expect(g.cycle > 0);
        try s.playerFrame(10_000_000);
        try t.expectEqual(0, g.cycle);
        try s.submit(.{ .survival = .reload });
        for (0..299) |_| try s.playerFrame(10_000_000);
        try t.expectEqual(4, g.loaded);
        try s.playerFrame(10_000_000);
        try t.expectEqual(5, g.loaded);
        try t.expectEqual(9, g.spare);
    }
}

test "field parity an open card lasts 40 real seconds even at pause and 4x" {
    const bytes = try island();
    defer t.allocator.free(bytes);
    for ([_]u8{ 0, 4, 1 }) |speed| {
        defer park.world.shutdown();
        var s = try load(bytes);
        defer s.deinit();
        try s.time.setSpeed(speed);
        const st = &s.survival.outpost;
        st.count = 1;
        st.written = 1;
        try s.submit(.{ .survival = .notes });
        for (0..399) |_| try s.playerFrame(100_000_000);
        try t.expect(st.card != null);
        try s.playerFrame(100_000_000);
        try t.expect(st.card == null);
    }
}

test "field parity a moving animal can enter the axe sweep before contact" {
    const bytes = try island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try load(bytes);
    defer s.deinit();
    try s.submit(.{ .wildlife = .{ .livestock = .{ .kind = .goat, .x = 64, .z = 9 } } });
    const goat = s.population.?.herd.kernel.stockRow(0);
    try s.submit(.{ .survival = .harvest });
    try t.expectError(error.GearBusy, s.submit(.{ .survival = .harvest }));
    try s.playerFrame(100_000_000);
    goat.x = s.owner.x;
    goat.y = s.owner.y;
    goat.z = s.owner.z + 1.25;
    for (0..3) |_| try s.playerFrame(100_000_000);
    try t.expect(!goat.has(park.animals.SF.SF_DEAD));
    try s.playerFrame(20_000_000);
    try t.expect(goat.has(park.animals.SF.SF_DEAD));
    try t.expectEqual(1, s.survival.gear.current.stock);
}

test "field parity halfway through raising the rifle changes actual shot dispersion" {
    const bytes = try island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try load(bytes);
    defer s.deinit();
    var fx = @import("../../presentation/aim_fx.zig").State{};
    s.owner.first = true;
    s.owner.pitch = 0;
    var yaw: [3]f64 = undefined;
    for ([_]f32{ 0, 0.5, 1 }, &yaw) |raised, *at| {
        s.survival.gear = .{};
        s.survival.life.rolls = 0;
        fx.raised = raised;
        try s.submit(.{ .survival = .{ .fire = fx.trigger() } });
        const v = s.survival.gear.air[0].?.velocity;
        at.* = std.math.atan2(v[0], v[2]) - s.owner.yaw;
    }
    try t.expectApproxEqAbs((yaw[0] + yaw[2]) * 0.5, yaw[1], 1e-8);
    try t.expect(@abs(yaw[0]) > @abs(yaw[1]) and @abs(yaw[1]) > @abs(yaw[2]));
}

test "field parity two goats, pig and dinosaur remain listed through death and a save" {
    const bytes = try island();
    defer t.allocator.free(bytes);
    const saved = blk: {
        defer park.world.shutdown();
        var s = try load(bytes);
        defer s.deinit();
        const target = @import("../wildlife/wild_target.zig");
        const Livestock = wildlife.Livestock;
        var e = @import("../simulation/events.zig").Event{ .tick = 0, .kind = .survival_action };
        const from = [3]f64{ s.owner.x, s.owner.y, s.owner.z };
        for ([_]Livestock{
            .{ .kind = .goat, .x = 64, .z = 8 },
            .{ .kind = .goat, .x = 64, .z = 9 },
            .{ .kind = .pig, .x = 64, .z = 10 },
        }, 0..) |animal, i| {
            try s.submit(.{ .wildlife = .{ .livestock = animal } });
            target.apply(&s, .{ .distance = 1, .zone = .stock, .row = i }, .axe, from, &e);
        }
        const h = try @import("../dinosaurs/hatch.zig").founder(&s.population.?, s.catalog.?.data(), .{ .species = "allosaurus", .x = 64, .z = 11 }, true);
        target.apply(&s, .{ .distance = 8, .zone = .head, .row = h.index }, .rifle, from, &e);
        try t.expectEqualStrings("game_head", e.detail);
        try t.expectEqual(4, s.survival.gear.current.total());
        try t.expect(s.survival.longest_shot >= 8);
        s.owner.thirst = 1;
        s.owner.health = 0.0001;
        try s.step();
        try t.expect(s.owner.dead);
        break :blk try s.checkpoint(t.allocator);
    };
    defer t.allocator.free(saved);
    defer park.world.shutdown();
    var s = try load(saved);
    defer s.deinit();
    const list = s.survival.trophies.list();
    try t.expectEqual(3, list.len);
    var buf: [80]u8 = undefined;
    for (list, [_][]const u8{ "2 goats", "1 hog", "1 Allosaurus" }) |entry, expected| {
        try t.expectEqualStrings(expected, try entry.label(&s, &buf));
    }
    const best = s.survival.longest_shot;
    try s.submit(.{ .survival = .respawn });
    try t.expectEqual(0, s.survival.trophies.len);
    try t.expectEqual(4, s.survival.gear.previous.total());
    try t.expectEqual(best, s.survival.longest_shot);
}

test "field parity the bolt moves at pause and every launched round resumes in order" {
    const bytes = try island();
    defer t.allocator.free(bytes);
    const saved = blk: {
        defer park.world.shutdown();
        var s = try load(bytes);
        defer s.deinit();
        s.time.pause();
        s.owner.pitch = -0.35;
        for (0..3) |_| {
            try s.submit(.{ .survival = .{ .fire = .sights } });
            try s.playerFrame(1_149_999_999);
            try t.expectError(error.GearBusy, s.submit(.{ .survival = .{ .fire = .sights } }));
            try s.playerFrame(1);
        }
        try t.expectEqual(0, s.time.tick);
        try t.expectEqual(2, s.survival.volleys.flights.items.len);
        try t.expectEqual(2, s.survival.gear.loaded);
        break :blk try s.checkpoint(t.allocator);
    };
    defer t.allocator.free(saved);
    defer park.world.shutdown();
    var s = try load(saved);
    defer s.deinit();
    try t.expect(s.time.paused);
    try t.expectEqual(2, s.survival.volleys.flights.items.len);
    s.time.unpause();
    try s.playerFrame(100_000_000);
    var hits: usize = 0;
    while (s.events.pop()) |e| {
        if (std.mem.eql(u8, e.detail, "shot_ground")) hits += 1;
    }
    try t.expectEqual(3, hits);
    try t.expectEqual(0, s.survival.volleys.flights.items.len);
    try t.expect(s.survival.gear.air[0] == null);
}

fn timedBlow(bytes: []const u8, fps: u32, restart: bool) ![]u8 {
    defer park.world.shutdown();
    var active: ?Sim = try load(bytes);
    defer if (active) |*s| s.deinit();
    var checkpoint: ?[]u8 = null;
    defer if (checkpoint) |data| t.allocator.free(data);
    const s = &active.?;
    try s.time.setSpeed(4);
    try s.submit(.{ .edit = &.{.{ .tool = .tree, .x = 64, .z = 8 }} });
    try s.submit(.{ .survival = .harvest });
    for (0..fps) |frame| {
        try active.?.playerFrame(simulation.frameDuration(frame, fps));
        if (frame == fps / 4) {
            try t.expectEqual(0, active.?.survival.work.items.len);
            if (restart) {
                checkpoint = try active.?.checkpoint(t.allocator);
                active.?.deinit();
                active = null;
                park.world.shutdown();
                active = try load(checkpoint.?);
            }
        }
    }
    try t.expectEqual(60, active.?.time.tick);
    try t.expectEqual(0, active.?.survival.gear.axe);
    try t.expectEqual(3, camp.workLeft(&active.?));
    return active.?.checkpoint(t.allocator);
}

test "field parity a saved mid-swing at 4x has identical bytes at 30 and 144 FPS" {
    const bytes = try island();
    defer t.allocator.free(bytes);
    const uninterrupted = try timedBlow(bytes, 30, false);
    defer t.allocator.free(uninterrupted);
    const restarted = try timedBlow(bytes, 144, true);
    defer t.allocator.free(restarted);
    try t.expectEqualSlices(u8, uninterrupted, restarted);
}

test "field parity stowing an axe during its raise cancels the strike" {
    const bytes = try island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try load(bytes);
    defer s.deinit();
    try snare(&s);
    try s.submit(.{ .survival = .harvest });
    try s.playerFrame(100_000_000);
    try s.submit(.{ .survival = .stow_axe });
    try s.playerFrame(700_000_000);
    try t.expectEqual(1, s.survival.sites.items.len);
    try s.submit(.{ .survival = .harvest });
    try s.playerFrame(420_000_000);
    try t.expectEqual(0, s.survival.sites.items.len);
    try t.expectEqual(10, s.survival.life.pack.wood);
}

test "field parity raising the sights survives command serialization and rejects invalid lifts" {
    const fire: survival.Action = .{ .fire = gear.Aim.lift(0.5) };
    const bytes = try std.json.Stringify.valueAlloc(t.allocator, fire, .{});
    defer t.allocator.free(bytes);
    const value = try std.json.parseFromSlice(survival.Action, t.allocator, bytes, .{});
    defer value.deinit();
    try t.expectEqualDeep(fire, value.value);
    const bad: survival.Action = .{ .dart = @fromBackingInt(@intCast(8501)) };
    try t.expectError(error.InvalidAim, bad.validate());
}

test "field parity hand-built panels cross paved paths in all directions without losing the paving" {
    const bytes = try island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try load(bytes);
    defer s.deinit();
    const m = &park.world.get().map;
    {
        var draft = try @import("../../world/edit.zig").Draft.init(&s);
        defer draft.deinit();
        try draft.paint(.{ .tool = .path, .x = 63, .z = 8, .width = 3, .depth = 3 });
        try draft.publish(&s);
    }
    s.survival.life.pack.wood = 40;
    for ([_][2]i64{ .{ 0, 1 }, .{ 1, 0 }, .{ 0, -1 }, .{ -1, 0 } }, 0..) |dir, i| {
        const a = 64 + dir[0];
        const b = 9 + dir[1];
        try place(&s, 64, 9, std.math.pi * 0.5 * @as(f64, @floatFromInt(i)));
        try camp.check(&s, .fence, camp.preview(&s, .fence).?);
        try s.submit(.{ .survival = .{ .build = .fence } });
        try t.expect(m.fenceBetween(64, 9, a, b) != park.map.FENCE_NONE);
        try t.expectError(error.FenceAlreadyHere, s.submit(.{ .survival = .{ .build = .fence } }));
        try camp.check(&s, .gate, camp.preview(&s, .gate).?);
        try s.submit(.{ .survival = .{ .build = .gate } });
        try t.expect(m.gateBetween(64, 9, a, b));
        try t.expect(m.isPath(64, 9) and m.isPath(a, b));
        try t.expectError(error.GateAlreadyExists, s.submit(.{ .survival = .{ .build = .gate } }));
    }
    try t.expectEqual(20, s.survival.life.pack.wood);
}

test "field parity sleep borrows 4x only until waking and honors subsequent pause" {
    const bytes = try island();
    defer t.allocator.free(bytes);
    for ([_]u8{ 0, 1, 2, 4 }) |rate| {
        defer park.world.shutdown();
        var s = try load(bytes);
        defer s.deinit();
        try s.time.setSpeed(2);
        try s.time.setSpeed(rate);
        try t.expectError(error.NotTired, s.submit(.{ .survival = .rest }));
        s.owner.energy = 0.5;
        s.owner.swimming = true;
        try t.expectError(error.FindDryGround, s.submit(.{ .survival = .rest }));
        s.owner.swimming = false;
        s.survival.life.hunter = 1;
        try t.expectError(error.HunterNearby, s.submit(.{ .survival = .rest }));
        s.survival.life.hunter = 0;
        try s.submit(.{ .survival = .rest });
        const before = s.time.tick;
        const hunger = s.owner.hunger;
        try s.playerFrame(100_000_000);
        try t.expectEqual(before + 6, s.time.tick);
        try t.expectApproxEqAbs(hunger + 0.2 / 960.0, s.owner.hunger, 1e-9);
        try t.expectApproxEqAbs(0.5 + 0.4 / 220.0, s.owner.energy, 1e-9);
        try t.expect(s.survival.life.asleep and s.owner.stance == .prone);
        s.time.pause();
        try s.playerFrame(100_000_000);
        try t.expectEqual(before + 6, s.time.tick);
        s.time.unpause();
        try s.submit(.{ .survival = .wake });
        try t.expectEqual(@max(1, rate), s.time.speed);
        try t.expect(!s.survival.life.asleep and s.owner.stance == .stand);
        try s.submit(.{ .survival = .rest });
        try owner.steer(&s, .{ .forward = 1, .ticks = 4 });
        try s.playerFrame(16_666_667);
        try t.expect(!s.survival.life.asleep);
    }
}

test {
    _ = @import("field_life_test.zig");
    _ = @import("field_owner_test.zig");
    _ = @import("field_park_test.zig");
    _ = @import("field_weapons_test.zig");
    _ = @import("field_contact_test.zig");
    _ = @import("field_camp_test.zig");
    _ = @import("field_outpost_test.zig");
}
