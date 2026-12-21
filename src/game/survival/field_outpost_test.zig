//! Search, stop and resume at multiple stages of a single rescue.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const field = @import("field_test.zig");
const station = @import("survival_outpost.zig");
const truck = @import("survival_truck.zig");
const camp = @import("camp.zig");
const owner = @import("../player/owner.zig");
const HZ = @import("../../integration/clock.zig").HZ;
const Point = park.map.Point;

fn island() ![]u8 {
    var data = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    defer park.world.shutdown();
    return (try @import("../../world/island.zig").startLeveled(t.allocator, &data, 1002, 128, .reserve, .empty)).bytes;
}

fn approach(s: *Sim, site: station.Site) !Point {
    const lot = s.buildings.get(site.lot).?;
    const front = @import("../buildings/building_site.zig").front(128, lot.definition(s.catalog.?.data()), lot.site);
    const at = station.point(@intCast(front));
    try owner.place(s, at.x, at.z, 0);
    return at;
}

fn locate(s: *Sim, at: Point) void {
    s.owner.x = at.x;
    s.owner.y = at.y;
    s.owner.z = at.z;
    s.owner.sync();
}

fn use(s: *Sim) !void {
    try s.submit(.{ .survival = .use });
}

fn supply(s: *Sim) !void {
    const st = &s.survival.outpost;
    const g = &s.survival.gear;
    var seen: [7]bool = @splat(false);
    for (st.list(), 0..) |site, i| {
        seen[@backingInt(site.kind)] = true;
        _ = try approach(s, site);
        if (site.crate != null) {
            g.spare = 39;
            try t.expect(station.target(s).?.act == .crate);
            try use(s);
            const left = g.left[i];
            try t.expect(left >= 3 and left <= 8);
            try t.expectEqual(40, g.spare);
            if (site.kind.searchable()) try t.expect(station.target(s).?.act == .search);
            g.spare = 0;
            try use(s);
            try t.expectEqual(left, g.spare);
            try t.expectEqual(0, g.left[i]);
            try t.expect(st.sites[i].opened);
        }
        if (!site.kind.searchable()) continue;
        const before = st.found();
        try t.expect(station.target(s).?.act == .search);
        try use(s);
        try t.expectEqual(before + @as(u8, @intFromBool(site.part != null)), st.found());
        try t.expect(station.target(s) == null);
    }
    for (seen) |present| try t.expect(present);
    for (station.parts) |part| try t.expect(st.has(part));
}

test "field parity radio card and all seven ruin kinds, unique parts and notes across a restart" {
    const bytes = try island();
    defer t.allocator.free(bytes);
    const saved = blk: {
        defer park.world.shutdown();
        var s = try field.load(bytes);
        defer s.deinit();
        const st = &s.survival.outpost;
        const relay = st.sites[0];
        _ = try approach(&s, relay);
        try t.expect(station.target(&s).?.act == .radio);
        try use(&s);
        try t.expectEqual(1, st.written);
        try t.expect(st.flight == .idle);
        try use(&s);
        try t.expectEqual(1, st.written);
        try supply(&s);
        try t.expect(st.written >= 4);
        _ = try approach(&s, relay);
        try t.expect(station.target(&s).?.act == .call);
        try use(&s);
        try t.expect(st.flight == .called and station.target(&s) == null);
        try t.expectEqual(120 * HZ, st.timer);
        // Step to the second note, keeping a fractional display time in the save.
        if (st.card != null) try s.submit(.{ .survival = .notes });
        try t.expect(st.card == null);
        try s.submit(.{ .survival = .notes });
        try t.expectEqual(station.relay_note, st.card.?.index);
        try s.submit(.{ .survival = .notes });
        try t.expectEqual(st.read[1], st.card.?.index);
        s.time.pause();
        try s.playerFrame(125_000_000);
        break :blk try s.checkpoint(t.allocator);
    };
    defer t.allocator.free(saved);
    defer park.world.shutdown();
    var s = try field.load(saved);
    defer s.deinit();
    const st = &s.survival.outpost;
    try t.expectEqual(4, st.found());
    try t.expect(st.flight == .called and station.target(&s) == null);
    try t.expectEqual(st.read[1], st.card.?.index);
    try s.playerFrame(39_874_000_000);
    try t.expect(st.card != null);
    try s.playerFrame(1_000_000);
    try t.expect(st.card == null);
    for (st.read[0..st.written]) |entry| {
        try s.submit(.{ .survival = .notes });
        try t.expectEqual(entry, st.card.?.index);
    }
    try s.submit(.{ .survival = .notes });
    try t.expect(st.card == null);
    try s.submit(.{ .survival = .notes });
    s.owner.x += 4;
    try s.playerFrame(1_000_000);
    try t.expect(st.card != null);
    s.owner.x += 0.01;
    try s.playerFrame(1_000_000);
    try t.expect(st.card == null);
}

fn gather(s: *Sim) !void {
    const st = &s.survival.outpost;
    const bay = truck.Bay.init(truck.garage(s).?.site);
    const front = bay.world(2.5, -0.8);
    locate(s, front);
    try t.expect(truck.target(s).?.act == .inspect);
    try use(s);
    try t.expect(!st.fixed);
    for (truck.spots, 0..) |spot, i| {
        locate(s, bay.spot(spot));
        const item = truck.target(s).?;
        try t.expect(item.act == .spot and item.spot == spot);
        try use(s);
        try t.expectEqual(i + 1, @popCount(st.tools));
        try t.expect(!st.fixed);
    }
    locate(s, front);
    try t.expect(truck.target(s).?.act == .fix);
}

test "field parity garage parts persist before repair, drive out of the open bay and park" {
    const bytes = try island();
    defer t.allocator.free(bytes);
    const saved = blk: {
        defer park.world.shutdown();
        var s = try field.load(bytes);
        defer s.deinit();
        try gather(&s);
        break :blk try s.checkpoint(t.allocator);
    };
    defer t.allocator.free(saved);
    defer park.world.shutdown();
    var s = try field.load(saved);
    defer s.deinit();
    const st = &s.survival.outpost;
    try t.expectEqual(truck.complete, st.tools);
    try t.expect(truck.target(&s).?.act == .fix);
    try use(&s);
    try t.expect(st.fixed and truck.target(&s).?.act == .drive);
    try use(&s);
    try t.expect(s.owner.mode == .drive);
    const h = st.truck.?;
    const before = s.population.?.registry.read(h).?.*;
    const bay = truck.Bay.init(truck.garage(&s).?.site);
    const ground = park.world.get().map.groundY(bay.x, bay.z);
    const yaw = s.owner.driver_yaw;
    s.owner.first = false;
    var controls = @import("../../presentation/walk.zig").Controls{};
    var view = @import("../../presentation/rendering/camera.zig").Orbit{ .target = @splat(0), .distance = 25, .extent = 256 };
    try owner.steer(&s, .{ .forward = 1, .yaw = yaw, .ticks = 4 * HZ });
    var passed = false;
    for (0..4 * HZ) |_| {
        const center = s.population.?.registry.read(h).?.*;
        const forward = (center.x - bay.x) * bay.cs - (center.z - bay.z) * bay.sn;
        if (forward < 7.7) {
            for ([_]f64{ -1.46, -0.72, 0, 0.72, 1.46 }) |angle| {
                s.owner.yaw = yaw + angle;
                controls.orient(&s, &view);
                const eye = view.camera(16.0 / 9.0).eye;
                const x = (eye[0] - bay.x) * bay.cs - (eye[2] - bay.z) * bay.sn;
                const side = (eye[0] - bay.x) * bay.sn + (eye[2] - bay.z) * bay.cs;
                try t.expect(x > -1.9 and x < forward - 1.8 and @abs(side) < 2.25);
                try t.expect(eye[1] > ground + 2.25 and eye[1] < ground + 2.68);
                try t.expect(view.distance > 2);
            }
            s.owner.yaw = yaw;
        } else if (forward > 9) {
            controls.orient(&s, &view);
            try t.expect(view.distance >= 3.9);
            passed = true;
        }
        try owner.advance(&s, 1);
    }
    try t.expect(passed);
    const after = s.population.?.registry.read(h).?.*;
    try t.expect(std.math.hypot(after.x - before.x, after.z - before.z) > 5);
    try owner.steer(&s, .{ .ticks = 0, .yaw = s.owner.yaw });
    for (0..10 * HZ) |_| try owner.advance(&s, 1);
    try s.submit(.{ .owner = .use });
    try t.expect(s.owner.mode == .foot and st.fixed);
    try truck.validate(&s);
    const parked = s.population.?.registry.read(h).?.*;
    try t.expectEqual(0, parked.vx);
    try t.expectEqual(0, parked.vz);
}

fn advance(s: *Sim, frames: usize) void {
    for (0..frames) |_| {
        s.time.tick += 1;
        s.survival.life.elapsed += 1;
        station.tick(s);
    }
}

fn callAndWait(s: *Sim) !void {
    const st = &s.survival.outpost;
    _ = try approach(s, st.sites[0]);
    try t.expect(station.target(s).?.act == .call);
    try use(s);
    try t.expect(st.flight == .called);
    advance(s, 120 * HZ - 1);
    try t.expect(st.flight == .called and st.timer == 1);
    advance(s, 1);
    try t.expect(st.flight == .approaching);
    advance(s, 436);
    try t.expect(st.flight == .approaching and st.timer == 1);
    advance(s, 1);
    try t.expect(st.flight == .landed);
    try t.expectEqual(240 * HZ, st.timer);
}

test "field parity rescue misses the first pickup and boards the second with the cabin, notes and herd intact" {
    const bytes = try island();
    defer t.allocator.free(bytes);
    var home: u32 = 0;
    const saved = blk: {
        defer park.world.shutdown();
        var s = try field.load(bytes);
        defer s.deinit();
        const st = &s.survival.outpost;
        try field.place(&s, 64, 9, 0);
        s.survival.life.pack.wood = 40;
        try s.submit(.{ .survival = .{ .build = .cabin } });
        home = camp.homeLot(&s);
        try t.expect(home > 0);
        try s.submit(.{ .wildlife = .{ .livestock = .{ .kind = .goat, .x = 64, .z = 8 } } });
        try gather(&s);
        try use(&s);
        try t.expect(st.fixed);
        try supply(&s);
        try callAndWait(&s);
        const pad = station.point(st.pad);
        try owner.place(&s, pad.x, pad.z, 0);
        try t.expect(station.target(&s).?.act == .board);
        advance(&s, 10 * HZ);
        break :blk try s.checkpoint(t.allocator);
    };
    defer t.allocator.free(saved);
    defer park.world.shutdown();
    var s = try field.load(saved);
    defer s.deinit();
    const st = &s.survival.outpost;
    try t.expect(st.flight == .landed and st.fixed);
    try t.expectEqual(230 * HZ, st.timer);
    advance(&s, 230 * HZ - 1);
    try t.expect(st.flight == .landed and st.timer == 1);
    advance(&s, 1);
    try t.expect(st.flight == .leaving and st.missed);
    try callAndWait(&s);
    const pad = station.point(st.pad);
    locate(&s, pad);
    s.owner.x += 7.01;
    if (station.target(&s)) |option| try t.expect(option.act != .board);
    s.owner.x -= 0.02;
    try t.expect(station.target(&s).?.act == .board);
    const notes = st.written;
    const elapsed = s.survival.life.elapsed;
    const history = s.story.written;
    const census = @import("reserve.zig").census(&s);
    try t.expect(census.livestock > 0);
    s.survival.gear.loaded = 1;
    s.survival.gear.spare = 3;
    s.survival.life.pack.wood = 18;
    try use(&s);
    try t.expect(!s.owner.active());
    try t.expectEqual(elapsed, st.best);
    try t.expectEqual(elapsed, st.last);
    try t.expectEqual(1, st.rescues);
    try t.expectEqual(0, st.found());
    try t.expect(!st.fixed and st.tools == 0 and st.truck != null);
    try t.expectEqual(notes, st.written);
    try t.expectEqual(history, s.story.written);
    try t.expectEqual(5, s.survival.gear.loaded);
    try t.expectEqual(10, s.survival.gear.spare);
    try t.expectEqual(0, s.survival.life.pack.wood);
    try t.expectEqual(home, camp.homeLot(&s));
    try t.expectEqualDeep(census, @import("reserve.zig").census(&s));
    for (st.list()) |site| try t.expect(!site.opened and !site.searched);
    try station.validate(&s);
}

test {
    _ = @import("../../presentation/survival_vehicles.zig");
}
