const std = @import("std");
const t = std.testing;
const park = @import("park");
const edit = @import("edit.zig");
const island = @import("island.zig");
const Catalog = @import("../integration/catalog.zig").Catalog;
const sim = @import("../game/simulation/simulation.zig");
const Capture = @import("../saves/format.zig").Capture;
const Search = @import("routes.zig").Search;
const edit_fence = @import("edit_fence.zig");

fn make() ![]u8 {
    var game = try Catalog.defaults(t.allocator);
    defer game.deinit();
    defer park.world.shutdown();
    return (try island.create(t.allocator, &game, 12345, 128)).bytes;
}

fn load(bytes: []const u8) !sim.Simulation {
    const input = try Capture.parse(bytes);
    try sim.loadMap(input, t.allocator);
    return sim.Simulation.init(input, t.allocator);
}

fn checkEdit(bytes: []const u8) ![]u8 {
    defer park.world.shutdown();
    var s = try load(bytes);
    defer s.deinit();
    const m = &park.world.get().map;
    const rev = m.rev;
    const old_version = s.input.graph_version;
    const rows = s.scenery.rows.len;
    try edit.apply(&s, &.{
        .{ .tool = .tree, .x = 62, .z = 10 },
        .{ .tool = .rock, .x = 66, .z = 10, .shape = 2, .size = 4 },
        .{ .tool = .path, .x = 64, .z = 7, .depth = 7 },
        .{ .tool = .raise, .x = 63, .z = 16, .amount = 0.25 },
    });
    try t.expectEqual(old_version + 1, s.input.graph_version);
    try t.expectEqual(@as(f64, @floatFromInt(old_version + 1)), s.visitors.version);
    try t.expect(m.rev > rev and !m.regions_dirty);
    try t.expectEqual(park.map.TREE, m.tree[10 * 128 + 62]);
    try t.expectEqual(rows + 2, s.scenery.rows.len);
    try t.expect(m.flags[7 * 128 + 64] & park.map.PATH != 0);
    var search: Search = .{};
    defer search.deinit();
    const inside = 12 * 128 + 61;
    const outside = 12 * 128 + 60;
    try t.expect((try search.find(m, .dinosaur, inside, outside, 1)).len == 2);
    try edit.apply(&s, &.{
        .{ .tool = .fence, .x = 61, .z = 12 },
        .{ .tool = .fence, .x = 61, .z = 13 },
        .{ .tool = .fence, .axis = .z, .x = 61, .z = 12 },
        .{ .tool = .high_fence, .axis = .z, .x = 62, .z = 12 },
    });
    try t.expect((try search.find(m, .dinosaur, inside, outside, 1)).len == 0);
    try t.expect(m.region[inside] != m.region[outside]);
    for (0..31) |_| try s.step();
    return s.checkpoint(t.allocator);
}

test "an edited park changes reachability, keeps placements and resumes from its new landscape" {
    const bytes = try make();
    defer t.allocator.free(bytes);
    const saved = try checkEdit(bytes);
    defer t.allocator.free(saved);
    defer park.world.shutdown();
    var s = try load(saved);
    defer s.deinit();
    const map = &park.world.get().map;
    try t.expect(map.region[12 * 128 + 61] != map.region[12 * 128 + 60]);
    try t.expectEqual(31, s.time.tick);
    const copy = try s.checkpoint(t.allocator);
    defer t.allocator.free(copy);
    try t.expectEqualSlices(u8, saved, copy);
    try edit.apply(&s, &.{
        .{ .tool = .remove_fence, .axis = .z, .x = 61, .z = 12 },
        .{ .tool = .clear, .x = 62, .z = 10, .width = 5 },
    });
    try t.expectEqual(0, map.tree[10 * 128 + 62]);
    try t.expectEqual(map.region[12 * 128 + 61], map.region[12 * 128 + 60]);
}

test "a refused edit never replaces a plane, advances the graph or publishes a partial checkpoint" {
    const bytes = try make();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try load(bytes);
    defer s.deinit();
    const m = &park.world.get().map;
    const rev = m.rev;
    try t.expectError(error.InvalidEditCount, edit.apply(&s, &.{}));
    try t.expectError(error.InvalidEditBounds, edit.apply(&s, &.{
        .{ .tool = .path, .x = 64, .z = 7 },
        .{ .tool = .smooth, .x = 128, .z = 10 },
    }));
    try t.expectError(error.NoChange, edit.apply(&s, &.{.{ .tool = .clear, .x = 64, .z = 7 }}));
    try t.expectEqual(rev, m.rev);
    try t.expect(s.landscape == null);
    const after = try s.checkpoint(t.allocator);
    defer t.allocator.free(after);
    try t.expectEqualSlices(u8, bytes, after);
    var stale = try edit.Draft.init(&s);
    defer stale.deinit();
    try edit.apply(&s, &.{.{ .tool = .path, .x = 64, .z = 7 }});
    try t.expectError(error.StaleEdit, stale.publish(&s));
}

test "cannot pave under a resident" {
    const bytes = try make();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try load(bytes);
    defer s.deinit();
    _ = try s.population.?.registry.create(.staff, .{ .role = .cleaner, .x = 129, .z = 15 });
    try t.expectError(error.OccupiedByResident, edit.apply(&s, &.{.{ .tool = .path, .x = 64, .z = 7 }}));
    try t.expect(s.landscape == null);
}

test "drag charges a road deck and the dry approach once, with no work on a declined purchase" {
    const bytes = try make();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try load(bytes);
    defer s.deinit();
    try edit.apply(&s, &.{
        .{ .tool = .level, .x = 40, .z = 5, .width = 40, .depth = 14, .amount = 1 },
        .{ .tool = .level, .x = 55, .z = 7, .width = 3, .depth = 9, .amount = -4 },
        .{ .tool = .raise, .x = 53, .z = 10, .amount = 0.7 },
    });
    const req = @import("edit_line.zig").fromDrag(.{ .tool = .road, .x = 46, .z = 10, .width = 26, .depth = 4 }).?;
    const e = &s.economy.?;
    const cash = e.cash;
    const version = s.input.graph_version;
    const m = &park.world.get().map;
    const price = 4 * (5 * 200 + (26 - 5 - 2) * 25);
    try t.expectEqual(price, (try edit.quoteLine(&s, req)).invoice.construction);
    e.cash = 100;
    try t.expectError(error.InsufficientFunds, s.submit(.{ .line = req }));
    try t.expectApproxEqAbs(1.7, m.cornerHeight(54, 10), 0.00001);
    try t.expectEqual(1, m.cornerHeight(54, 14));
    try t.expectEqual(version, s.input.graph_version);
    try t.expectEqual(0, park.world.get().map.bridge[11 * 128 + 56]);
    e.cash = cash;
    try s.submit(.{ .line = req });
    try t.expectEqual(version + 1, s.input.graph_version);
    try t.expectEqual(park.map.BRIDGE_ROAD, park.world.get().map.bridge[11 * 128 + 56]);
    try t.expectEqual(price, cash - e.cash);
    for (10..15) |z| try t.expectApproxEqAbs(1.28, m.cornerHeight(54, @intCast(z)), 0.00001);
}

test "bulldozer removes bollards first, protects a road below a bridge and drops manual gates" {
    const bytes = try make();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try load(bytes);
    defer s.deinit();
    try edit.apply(&s, &.{
        .{ .tool = .level, .x = 44, .z = 5, .width = 34, .depth = 23, .amount = 1 },
        .{ .tool = .path, .x = 50, .z = 6, .width = 6 },
        .{ .tool = .bollard, .x = 51, .z = 6 },
        .{ .tool = .fence, .x = 55, .z = 9, .length = 4 },
        .{ .tool = .gate, .x = 56, .z = 9, .length = 2 },
        .{ .tool = .open_gate, .x = 56, .z = 9, .length = 2 },
        .{ .tool = .road, .x = 45, .z = 14, .width = 30, .depth = 4 },
    });
    const m = &park.world.get().map;
    try s.submit(.{ .line = .{ .tool = .path, .x = 60, .z = 6, .to_x = 60, .to_z = 22 } });
    try t.expect(m.bridge[14 * 128 + 60] != 0);
    const cash = s.economy.?.cash;
    try s.submit(.{ .bulldoze = .{ .x = 51, .z = 6 } });
    try t.expect(m.isPath(51, 6));
    try s.submit(.{ .bulldoze = .{ .x = 51, .z = 6 } });
    try t.expect(!m.isPath(51, 6));
    try s.submit(.{ .bulldoze = .{ .x = 60, .z = 15, .depth = 2 } });
    try t.expectEqual(0, m.bridge[14 * 128 + 60]);
    try t.expect(m.flags[15 * 128 + 60] & park.map.ROAD != 0);
    try s.submit(.{ .bulldoze = .{ .x = 55, .z = 8, .width = 4, .depth = 2 } });
    try t.expectEqual(0, m.open_h[9 * 128 + 56]);
    try t.expect(!m.gateBetween(56, 8, 56, 9));
    try t.expectEqual(cash, s.economy.?.cash);
}

test "new turf charges once per worn patch and pauses at the cash limit" {
    const bytes = try make();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try load(bytes);
    defer s.deinit();
    const k = s.population.?.herd.kernel;
    const grass = k.grass();
    const ground = park.animals.Ground.now();
    const e = &s.economy.?;
    const patch: u16 = @intCast(grass.patch);
    const req = @import("../game/simulation/command.zig").Action{ .grass = .{ .x = 60, .z = 8, .width = 2 * patch, .depth = patch } };
    try t.expectError(error.NoChange, s.submit(req));
    _ = grass.graze(ground, 60, 8, 0.5);
    _ = grass.graze(ground, 64, 8, 0.5);
    const graph = s.input.graph_version;
    const cash = e.cash;
    e.cash = 20;
    try s.submit(req);
    try t.expectEqual(0, e.cash);
    try t.expectEqual(1, grass.at(ground, 60, 8));
    try t.expectEqual(0.5, grass.at(ground, 64, 8));
    try t.expectError(error.InsufficientFunds, s.submit(req));
    e.cash = cash - 20;
    try s.submit(req);
    try t.expectEqual(cash - 40, e.cash);
    try t.expectEqual(graph, s.input.graph_version);
    const day = 480 * @import("../integration/clock.zig").HZ;
    const rate = @import("weather.zig").growthRate;
    try t.expectApproxEqAbs(1.6, rate(6 * day, day), 1e-9);
    try t.expectApproxEqAbs(0.4, rate(18 * day, day), 1e-9);
}

test "storm fence damage survives a save, repairs bill staff and a breach reopens the region" {
    const bytes = try make();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var rng = park.rng.at(42, 1, 0, 0);
    var s = try load(bytes);
    defer s.deinit();
    try s.submit(.{ .edit = &.{.{ .tool = .fence, .x = 63, .z = 9 }} });
    const graph = s.input.graph_version;
    try edit.strike(&s, &rng, 190);
    try t.expectEqual(graph, s.input.graph_version);
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    var snap = try @import("world_grid.zig").Grid.restore(t.allocator, (try Capture.parse(saved)).map);
    defer snap.deinit();
    try t.expectEqual(210, snap.hp_h[9 * 128 + 63]);
    const cash = s.economy.?.cash;
    try s.submit(.{ .edit = &.{.{ .tool = .fence, .x = 63, .z = 9 }} });
    try t.expectEqual(30, cash - s.economy.?.cash);
    try t.expectEqual(30, s.economy.?.lifetime.get(.staff_work));
    try @import("../game/staff/operations.zig").validate(&s);
    try edit.strike(&s, &rng, 260);
    try t.expect(park.world.get().map.fenceBetween(63, 8, 63, 9) != 0);
    const before = s.input.graph_version;
    try edit.strike(&s, &rng, 150);
    try t.expectEqual(before + 1, s.input.graph_version);
    try t.expectEqual(0, park.world.get().map.fenceBetween(63, 8, 63, 9));
    try t.expectEqual(cash - 30, s.economy.?.cash);
}

test "flooded trees drown, rocks follow the bed and new submerged boulders cost the listed price" {
    const bytes = try make();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try load(bytes);
    defer s.deinit();

    const e = &s.economy.?;
    const m = &park.world.get().map;
    const level = edit.Action{ .tool = .level, .x = 60, .z = 8, .width = 10, .depth = 5, .amount = 2 };
    try edit.apply(&s, &.{level});
    const rows = s.scenery.rows.len;
    const big = edit.Action{ .tool = .rock, .x = 66, .z = 10, .shape = 4, .size = 7 };
    try edit.apply(&s, &.{ .{ .tool = .tree, .x = 62, .z = 10 }, big });
    try t.expectEqual(rows + 2, s.scenery.rows.len);
    const old = s.scenery.rows[rows + 1];
    var lake = level;
    lake.amount = -1;
    try edit.apply(&s, &.{lake});
    try t.expectEqual(0, m.tree[m.index(62, 10)]);
    try t.expect(m.flags[m.index(66, 10)] & park.map.WATER != 0);
    try t.expectEqual(rows + 1, s.scenery.rows.len);
    const wet = s.scenery.rows[rows];
    try t.expect(wet.kind == .rock and wet.variant == 4);
    try t.expectApproxEqAbs(old.y - 3, wet.y, 0.001);

    const cash = e.cash;
    const revision = s.input.graph_version;
    try t.expectError(error.SceneryBlocked, edit.apply(&s, &.{big}));
    try t.expectEqual(revision, s.input.graph_version);
    const small = edit.Action{ .tool = .rock, .x = 62, .z = 10 };
    try t.expectEqual(20, (try edit.quote(&s, small, null)).construction);
    try edit.apply(&s, &.{small});
    try t.expectEqual(cash - 20, e.cash);
    try s.submit(.{ .bulldoze = .{ .x = 62, .z = 10, .width = 5 } });
    try t.expectEqual(rows, s.scenery.rows.len);
    try t.expectEqual(cash - 20, e.cash);
}

fn expectPrice(s: *sim.Simulation, route: edit.Line, price: u64) !void {
    const before = s.economy.?.cash;
    const version = s.input.graph_version;
    const quote = try edit.quote(s, .{ .tool = .path, .x = route.x, .z = route.z }, route);
    try t.expectEqual(price, quote.construction);
    try t.expectEqual(before, s.economy.?.cash);
    try t.expectEqual(version, s.input.graph_version);
    try s.submit(.{ .line = route });
    try t.expectEqual(@as(i64, @intCast(price)), before - s.economy.?.cash);
    try t.expectEqual(version + 1, s.input.graph_version);
}

fn buildCrossing() ![]u8 {
    var data = try Catalog.defaults(t.allocator);
    defer data.deinit();
    const bytes = (try island.createMode(t.allocator, &data, 12345, 128, .park)).bytes;
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try sim.Simulation.init(try Capture.parse(bytes), t.allocator);
    defer s.deinit();
    // A three-cell water gap on otherwise dry ground, as in line_plan.
    try edit.apply(&s, &.{
        .{ .tool = .level, .x = 42, .z = 31, .width = 24, .depth = 26, .amount = 1 },
        .{ .tool = .level, .x = 56, .z = 32, .width = 1, .depth = 7, .amount = -4 },
    });
    const m = &park.world.get().map;
    const bridge: edit.Line = .{ .tool = .path, .x = 52, .z = 35, .to_x = 60, .to_z = 35 };
    try t.expectEqual(error.DevelopmentRequired, (try edit.quoteLine(&s, bridge)).warning.?);
    try expectPrice(&s, bridge, 90);
    for (52..61) |x| try t.expectEqual(x < 55 or x > 57, m.isPath(@intCast(x), 35));
    const balance = s.economy.?.cash;
    const version = s.input.graph_version;
    try t.expectError(error.DevelopmentRequired, s.submit(.{ .line = bridge }));
    try t.expectEqual(balance, s.economy.?.cash);
    try t.expectEqual(version, s.input.graph_version);

    const studies = &s.research.?;
    studies.r.unlocked[studies.required(s.catalog.?.data(), "bridge_foot").?] = true;
    try t.expect((try edit.quoteLine(&s, bridge)).warning == null);
    try expectPrice(&s, bridge, 360);
    for (55..58) |x| try t.expectEqual(park.map.BRIDGE_FOOT, m.bridge[35 * 128 + x]);

    var corner: edit.Line = .{ .tool = .path, .x = 50, .z = 44, .to_x = 55, .to_z = 47, .width = 3 };
    try expectPrice(&s, corner, 495);
    const after = s.economy.?.cash;
    try t.expectError(error.NoChange, s.submit(.{ .line = corner }));
    try t.expectEqual(after, s.economy.?.cash);
    corner.to_z = 50;
    try expectPrice(&s, corner, 135);
    const short: edit.Line = .{ .tool = .path, .x = 50, .z = 38, .to_x = 56, .to_z = 38 };
    try t.expectEqual(error.BridgeBankRequired, (try edit.quoteLine(&s, short)).warning.?);
    try expectPrice(&s, short, 75);
    var cursor = @import("../presentation/edit.zig").Editor{};
    cursor.settings.width = 3;
    var click = cursor.selection(m, .{ @floatCast(54.5 * m.cellSize()), 0, @floatCast(37.5 * m.cellSize()) });
    click.point(&s, null);
    try expectPrice(&s, click.route.?, 60);
    try expectPrice(&s, .{ .tool = .road, .x = 45, .z = 53, .to_x = 51, .to_z = 53 }, 1000);
    return s.checkpoint(t.allocator);
}

test "path quote follows the shipping dry approach, delayed bridge and widened corner prices" {
    const saved = try buildCrossing();
    defer t.allocator.free(saved);
    defer park.world.shutdown();
    var resumed = try load(saved);
    defer resumed.deinit();
    const m = &park.world.get().map;
    for (55..58) |x| try t.expectEqual(park.map.BRIDGE_FOOT, m.bridge[35 * 128 + x]);
    try t.expect(m.isPath(54, 37) and !m.isPath(55, 37));
    const copy = try resumed.checkpoint(t.allocator);
    defer t.allocator.free(copy);
    try t.expectEqualSlices(u8, saved, copy);
}

fn excavatePond() ![]u8 {
    const bytes = try make();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try load(bytes);
    defer s.deinit();
    const m = &park.world.get().map;
    try edit.apply(&s, &.{.{ .tool = .level, .x = 57, .z = 6, .width = 15, .depth = 10, .amount = 1 }});
    const p = &s.population.?;
    var animal = @import("../game/dinosaurs/behavior_test.zig").at(64, 11);
    animal.px = animal.x;
    animal.pz = animal.z;
    animal.y = m.roadY(animal.x, animal.z);
    animal.py = animal.y;
    const h = try p.hatch(animal, .{});
    const d = p.herd.kernel.dinoRow(h.index);
    const raise: edit.Action = .{ .tool = .raise, .x = 64, .z = 11, .amount = 0.4 };
    const path: edit.Action = .{ .tool = .path, .x = 64, .z = 11 };
    try edit.apply(&s, &.{raise});
    try t.expect(d.y > animal.y);
    try t.expectEqual(m.roadY(d.x, d.z), d.y);
    try t.expectEqual(d.y, d.py);
    try t.expectEqual(d.y, p.registry.get(h).?.y);
    try t.expectError(error.OccupiedByResident, edit.apply(&s, &.{ raise, path }));
    try t.expectEqual(m.roadY(d.x, d.z), d.y);

    for (0..4) |_| try s.submit(.{ .sculpt = .{ .mode = .pond, .x = 64.5, .z = 11.5 } });
    try t.expect(m.isWater(64, 11));
    try t.expectEqual(m.water_level, d.y);
    try t.expectEqual(d.y, d.py);
    try t.expect(p.herd.plans[h.index].home >= 0);
    try p.validate(&s.visitors);
    return s.checkpoint(t.allocator);
}

test "terrain follows every resident through grading, pond excavation and filling" {
    const saved = try excavatePond();
    defer t.allocator.free(saved);
    defer park.world.shutdown();
    var s = try load(saved);
    defer s.deinit();
    const p = &s.population.?;
    const d = p.herd.kernel.dinoRow(0);
    try t.expectEqual(park.world.get().map.water_level, d.y);
    try t.expectEqual(d.y, d.py);
    try edit.apply(&s, &.{.{ .tool = .level, .x = 61, .z = 8, .width = 7, .depth = 7, .amount = 2 }});
    try t.expectEqual(2, d.y);
    try t.expectEqual(d.y, d.py);
    try t.expectEqual(129, d.x);
    try t.expectEqual(23, d.z);
    try p.validate(&s.visitors);

    const m = &park.world.get().map;
    const worker = try p.registry.create(.staff, .{ .role = .cleaner, .x = d.x, .y = d.y, .z = d.z });
    const guest = try p.admit(&s.visitors, .{ .x = d.x, .y = d.y, .z = d.z });
    var goat = park.animals.defaultStock();
    goat.life = 28;
    goat.x = d.x;
    goat.y = d.y;
    goat.z = d.z;
    goat.px = goat.x;
    goat.py = goat.y;
    goat.pz = goat.z;
    const stock = try p.herd.stock.add(goat, .{});
    const a = p.herd.kernel.stockRow(stock);
    const g = park.guests;
    const row = s.visitors.kernel.d[guest.index * g.ROW ..][0..g.ROW];

    try edit.apply(&s, &.{.{ .tool = .raise, .x = 64, .z = 11, .amount = 0.4 }});
    try t.expect(d.y > 2);
    try s.submit(.{ .sculpt = .{ .mode = .lower, .x = 64.5, .z = 11.5 } });
    try t.expect(d.y > 2 and d.y < 2.4);
    for ([_]f64{ p.registry.get(worker).?.y, p.registry.get(guest).?.y, row[g.SY], row[g.PY], a.y, a.py }) |y|
        try t.expectEqual(d.y, y);

    // People and livestock never stop the brush (Matt, 2026-12-20). The pond
    // floods under them as in 0.3.1: people stand on the bed and walk out,
    // stock and the dinosaur swim at the surface.
    for (0..8) |_| try s.submit(.{ .sculpt = .{ .mode = .pond, .x = 64.5, .z = 11.5, .size = 5 } });
    try t.expect(m.isWater(64, 11));
    try t.expect(m.isWater(66, 11));
    try t.expectEqual(m.water_level, d.y);
    for ([_]f64{ a.y, a.py }) |y| try t.expectEqual(m.water_level, y);
    const bed = m.groundY(d.x, d.z);
    try t.expect(bed < m.water_level);
    for ([_]f64{ p.registry.get(worker).?.y, p.registry.get(guest).?.y, row[g.SY], row[g.PY] }) |y|
        try t.expectEqual(bed, y);
    try p.validate(&s.visitors);

    // A one-cell stroke right under all of them still digs and is paid for.
    const cash = s.economy.?.cash;
    const version = s.input.graph_version;
    try s.submit(.{ .sculpt = .{ .mode = .pond, .x = 64.5, .z = 11.5, .size = 0 } });
    try t.expect(s.economy.?.cash < cash);
    try t.expect(s.input.graph_version > version);
    try t.expect(m.groundY(d.x, d.z) < bed);
}

test "the grove preview marks only affordable trees and spends the same amount" {
    const groves = @import("../presentation/tree_brush.zig");
    const input = try make();
    defer t.allocator.free(input);
    defer park.world.shutdown();
    var s = try load(input);
    defer s.deinit();
    const map = &park.world.get().map;
    const center = edit.Action{ .tool = .tree, .x = 62, .z = 11 };
    const full = groves.plan(map, &s, center, 1, 0);
    try t.expect(full.count >= 5);
    var batch: groves.Batch = undefined;
    const before = s.input.graph_version;
    s.economy.?.cash = 24;
    const denied = groves.plan(map, &s, center, 1, 0);
    try t.expectError(error.InsufficientFunds, denied.actions(.tree, &batch));
    try t.expectEqual(0, denied.marked.count());
    s.economy.?.cash = 50;
    const partial = groves.plan(map, &s, center, 1, 0);
    try t.expect(partial.limited);
    try t.expectEqual(2, partial.marked.count());
    const actions = try partial.actions(.tree, &batch);
    try t.expectEqual(2, actions.len);
    try t.expectEqual(50, (try edit.quoteBatch(&s, actions)).construction);
    try t.expectEqual(50, s.economy.?.cash);
    try t.expectEqual(before, s.input.graph_version);
    try s.submit(.{ .edit = actions });
    try t.expectEqual(0, s.economy.?.cash);
    try t.expectEqual(before + 1, s.input.graph_version);
    for (full.trees[0..full.count], 0..) |cell, i|
        try t.expectEqual(i < 2, map.tree[map.index(cell.x, cell.z)] == park.map.TREE);
}

test "dragging a fence across a path blocks passage but skips only the bridge" {
    const bytes = try make();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try load(bytes);
    defer s.deinit();
    const m = &park.world.get().map;
    try edit.apply(&s, &.{.{ .tool = .path, .x = 64, .z = 9, .depth = 3 }});
    const a = edit.Action{ .tool = .fence, .x = 62, .z = 10, .length = 5 };
    const path = edit.FenceDrag.plan(&s, a);
    try t.expectEqual(null, path.reason);
    var storage: edit.FenceDrag.Batch = undefined;
    const path_actions = try path.actions(a, &storage);
    const original = s.economy.?.cash;
    try s.submit(.{ .edit = path_actions });
    try t.expectEqual(300, original - s.economy.?.cash);
    try t.expect(m.isPath(64, 9) and m.isPath(64, 10) and m.fenceBetween(64, 9, 64, 10) != 0);
    try t.expect(!m.canStep(64, 9, 64, 10));
    try edit.apply(&s, &.{
        .{ .tool = .level, .x = 60, .z = 15, .width = 10, .depth = 9, .amount = 1 },
        .{ .tool = .level, .x = 64, .z = 19, .amount = -0.5 },
    });
    try s.submit(.{ .line = .{ .tool = .path, .x = 64, .z = 16, .to_x = 64, .to_z = 22 } });
    try t.expect(m.bridge[19 * 128 + 64] != 0);
    const b = edit.Action{ .tool = .fence, .x = 62, .z = 19, .length = 5 };
    const cash = s.economy.?.cash;
    const drag = edit.FenceDrag.plan(&s, b);
    try t.expectEqual(error.FenceOnBridge, drag.reason.?);
    const actions = try drag.actions(b, &storage);
    try t.expectEqual(2, actions.len);
    const cost = (try edit.quoteBatch(&s, actions)).construction;
    try t.expectEqual(s.catalog.?.data().settings.cost_fence * 4, cost);
    try t.expectEqual(cash, s.economy.?.cash);
    try t.expectError(error.FenceOnBridge, s.submit(.{ .edit = &.{b} }));
    try s.submit(.{ .edit = actions });
    try t.expectEqual(cash - @as(i64, @intCast(cost)), s.economy.?.cash);
    for (62..67) |x| try t.expectEqual(x != 64, m.fence_h[19 * 128 + x] > 0);
    const gap = edit.Action{ .tool = .fence, .x = 64, .z = 19 };
    try t.expectError(error.FenceOnBridge, edit.FenceDrag.plan(&s, gap).actions(gap, &storage));
}

test "circular clearing preserves corner trees and paths and clips fence edges" {
    const bytes = try make();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try load(bytes);
    defer s.deinit();
    const m = &park.world.get().map;
    try edit.apply(&s, &.{
        .{ .tool = .tree, .x = 62, .z = 10 },
        .{ .tool = .tree, .x = 64, .z = 10 },
        .{ .tool = .path, .x = 62, .z = 14, .width = 5 },
        .{ .tool = .fence, .x = 62, .z = 10, .length = 5 },
    });
    try s.submit(.{ .bulldoze = .{ .x = 62, .z = 10, .width = 5, .depth = 5, .disc = .{ .x = 64, .z = 12, .radius = 2 } } });
    try t.expect(m.tree[m.index(62, 10)] != 0 and m.tree[m.index(64, 10)] == 0);
    for (62..67) |x| {
        try t.expectEqual(x == 62 or x == 66, m.isPath(@intCast(x), 14));
        try t.expectEqual(x == 62 or x == 66, m.fence_h[10 * 128 + x] != 0);
    }
}

test "circular turf quotes and buys exactly the worn patches it touches" {
    const bytes = try make();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try load(bytes);
    defer s.deinit();
    const grass = s.population.?.herd.kernel.grass();
    const g = park.animals.Ground.now();
    const patch = grass.patch;
    try t.expectEqual(4, patch);
    const brush = @import("edit_turf.zig").Brush{ .x = 59, .z = 7, .width = 11, .depth = 11, .disc = .{ .x = 64, .z = 12, .radius = 5 } };
    _ = grass.graze(g, 59, 7, 0.5);
    _ = grass.graze(g, 64, 7, 0.5);
    _ = grass.graze(g, 64, 12, 0.5);
    try t.expectEqual(40, try brush.quote(&s));
    try t.expectEqual(0.5, grass.at(g, 64, 7));
    const before = s.economy.?.cash;
    try s.submit(.{ .grass = brush });
    try t.expectEqual(40, before - s.economy.?.cash);
    try t.expectEqual(0.5, grass.at(g, 59, 7));
    try t.expectEqual(1, grass.at(g, 64, 7));
    try t.expectEqual(1, grass.at(g, 64, 12));
}

test "a one-patch budget buys the first cell reached by the circle" {
    const bytes = try make();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try load(bytes);
    defer s.deinit();
    const grass = s.population.?.herd.kernel.grass();
    const g = park.animals.Ground.now();
    const brush = @import("edit_turf.zig").Brush{ .x = 61, .z = 9, .width = 11, .depth = 11, .disc = .{ .x = 66, .z = 14, .radius = 5 } };
    _ = grass.graze(g, 63, 10, 0.5);
    _ = grass.graze(g, 66, 9, 0.5);
    s.economy.?.cash = 20;
    try t.expectEqual(20, try brush.quote(&s));
    try s.submit(.{ .grass = brush });
    try t.expectEqual(0, s.economy.?.cash);
    try t.expectEqual(0.5, grass.at(g, 63, 10));
    try t.expectEqual(1, grass.at(g, 66, 9));
}

test "construct tree previews match both shipping scatter sequences and charge exactly the marked trunks" {
    const grove = @import("../presentation/tree_brush.zig");
    const input = try make();
    defer t.allocator.free(input);
    defer park.world.shutdown();
    var s = try load(input);
    defer s.deinit();
    try edit.apply(&s, &.{
        .{ .tool = .clear, .x = 33, .z = 28, .width = 25, .depth = 25 },
        .{ .tool = .level, .x = 33, .z = 28, .width = 25, .depth = 25, .amount = 2 },
    });
    const m = &park.world.get().map;
    // Exact number and ordered cell signature from gardener.gd. Changing a
    // single position also changes which trunk an almost empty wallet buys.
    const samples = [_][14]usize{
        .{ 1, 5165, 9, 711781986, 11, 1223037713, 12, 1300101637, 16, 2034679189, 16, 1527516912, 15, 1361040848 },
        .{ 1, 5165, 9, 711781986, 10, 25585385, 10, 539559309, 15, 829498112, 10, 447801408, 13, 830527699 },
        .{ 1, 5165, 1, 5036, 1, 4909, 1, 4909, 3, 316948868, 4, 1981962320, 4, 1957060311 },
        .{ 1, 5165, 1, 5036, 1, 4908, 2, 1266904, 3, 308494854, 3, 308494854, 4, 1914855895 },
    };
    var a = edit.Action{ .tool = .tree, .x = 45, .z = 40 };
    const cash = s.economy.?.cash;
    for (samples, 0..) |expected, index| {
        a.tool = if (index < 2) .tree else .giant_tree;
        for (0..grove.max_radius + 1) |r| {
            const plan = grove.plan(m, &s, a, @intCast(r), @intCast(index % 2));
            var checksum: usize = 0;
            for (plan.trees[0..plan.count]) |c| {
                checksum = @intCast((@as(u64, checksum) * 257 + c.x + @as(u64, 128) * c.z) % 2147483647);
                const dx = @as(f64, @floatFromInt(@abs(@as(i64, c.x) - 45))) + 0.5;
                const dz = @as(f64, @floatFromInt(@abs(@as(i64, c.z) - 40))) + 0.5;
                try t.expect(std.math.hypot(dx, dz) < grove.outlineRadius(@intCast(r)));
            }
            try t.expectEqual(expected[2 * r], plan.count);
            try t.expectEqual(plan.count, plan.marked.count());
            try t.expectEqual(expected[2 * r + 1], checksum);
        }
    }
    try t.expectEqual(cash, s.economy.?.cash);
    a.tool = .tree;
    const first = grove.plan(m, &s, a, 4, 0);
    var batch: grove.Batch = undefined;
    try s.submit(.{ .edit = try first.actions(.tree, &batch) });
    try t.expectEqual(cash - 400, s.economy.?.cash);
    try t.expectEqual(0, grove.plan(m, &s, a, 4, 0).count);
    try t.expectEqual(12, grove.plan(m, &s, a, 4, 1).count);
    for (first.trees[0..first.count]) |c| try t.expectEqual(park.map.TREE, m.tree[m.index(c.x, c.z)]);
}

fn mixedRockSave() ![]u8 {
    const Rock = @import("edit_scenery.zig").Rock;
    const input = try make();
    defer t.allocator.free(input);
    defer park.world.shutdown();
    var s = try load(input);
    defer s.deinit();
    try edit.apply(&s, &.{
        .{ .tool = .clear, .x = 61, .z = 36, .width = 12, .depth = 3 },
        .{ .tool = .level, .x = 61, .z = 36, .width = 12, .depth = 3, .amount = 2 },
    });
    const cash = s.economy.?.cash;
    const widths = [_]f32{ 0.6, 0.84, 1.176, 1.6464, 2.30496, 3.226944, 4.5177216, 6.32481024 };
    const kinds = [_]u8{ 15, 15, 14, 11, 7, 12, 8, 7 };
    var moves: [8]edit.Action = undefined;
    for (&moves, kinds, widths, 0..) |*move, kind, width, i| {
        const size: u8 = @intCast(i);
        const x: u16 = 63 + size;
        const preview = Rock.shapeAt(&Rock.menu, Rock.mixed, x, 37);
        try t.expectEqual(kind, preview);
        try t.expectApproxEqAbs(width, Rock.width(size), 0.00001);
        try t.expectEqual((i + 1) * 20, Rock.cost(size));
        for (0..Rock.names.len) |shape| try t.expectEqual(shape, Rock.shapeAt(&Rock.menu, @intCast(shape), x, 37));
        move.* = .{ .tool = .rock, .x = x, .z = 37, .shape = preview, .size = size };
    }
    try t.expectEqual(720, (try edit.quoteBatch(&s, &moves)).construction);
    try s.submit(.{ .edit = &moves });
    try t.expectEqual(cash - 720, s.economy.?.cash);
    var seen: [8]bool = @splat(false);
    for (s.scenery.rows) |row| {
        if (row.kind != .rock) continue;
        const where = park.world.get().map.cellOf(row.x, row.z);
        if (where.z != 37 or where.x < 63 or where.x > 70) continue;
        const i: usize = @intCast(where.x - 63);
        try t.expectEqual(kinds[i], row.variant);
        try t.expect(!seen[i]);
        seen[i] = true;
    }
    try t.expectEqual(8, std.mem.countScalar(bool, &seen, true));
    return s.checkpoint(t.allocator);
}

test "construct mixed rocks keep the same eight quotes, shapes and widths as the preview" {
    const bytes = try mixedRockSave();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try load(bytes);
    defer s.deinit();
    const copy = try s.checkpoint(t.allocator);
    defer t.allocator.free(copy);
    try t.expectEqualSlices(u8, bytes, copy);
}

test "construct hand planting follows open slopes, respecting the same dry ground, obstacles and giant spacing" {
    const grove = @import("../presentation/tree_brush.zig");
    const input = try make();
    defer t.allocator.free(input);
    defer park.world.shutdown();
    var s = try load(input);
    defer s.deinit();
    const m = &park.world.get().map;
    try edit.apply(&s, &.{
        .{ .tool = .clear, .x = 52, .z = 52, .width = 38, .depth = 20 },
        .{ .tool = .level, .x = 52, .z = 52, .width = 38, .depth = 20, .amount = 2 },
        .{ .tool = .giant_tree, .x = 76, .z = 60 },
        .{ .tool = .path, .x = 69, .z = 68 },
        .{ .tool = .rock, .x = 70, .z = 68 },
        .{ .tool = .level, .x = 72, .z = 68, .amount = -5 },
    });
    for ([_]u16{ 69, 70, 72, 76 }) |x| {
        const a = edit.Action{ .tool = .tree, .x = x, .z = if (x == 76) 60 else 68 };
        try t.expectEqual(0, grove.plan(m, &s, a, 0, 0).count);
    }
    var giant = edit.Action{ .tool = .giant_tree, .x = 76, .z = 60 };
    for (1..7) |offset| {
        giant.x = @intCast(76 + offset);
        try t.expectEqual(offset > 2, grove.plan(m, &s, giant, 0, 0).count > 0);
        // At radius one the first possible x is one cell before the cursor.
        // Every tree, including the outer lane, must clear four cells.
        const patch = grove.plan(m, &s, giant, 1, 0);
        try t.expectEqual(offset >= 4, patch.count > 0);
        for (patch.trees[0..patch.count]) |site| try t.expect(site.x >= 81);
    }
    var batch: grove.Batch = undefined;
    for ([_]f64{ 2.49, 2.5, 2.51, 5 }, 0..) |slope, i| {
        const x: u16 = @intCast(54 + 3 * i);
        try edit.apply(&s, &.{.{ .tool = .level, .x = x + 1, .z = 65, .amount = 2 + slope }});
        try t.expectApproxEqAbs(slope, m.cellSlope(x, 64), 0.00001);
        const a = edit.Action{ .tool = .tree, .x = x, .z = 64 };
        const plan = grove.plan(m, &s, a, 0, 0);
        try t.expectEqual(1, plan.count);
        try t.expectEqual(slope <= 2.5, @import("edit_scenery.zig").plantable(m, x, 64));
        const cash = s.economy.?.cash;
        try s.submit(.{ .edit = try plan.actions(.tree, &batch) });
        try t.expectEqual(cash - 25, s.economy.?.cash);
        try t.expectEqual(park.map.TREE, m.tree[m.index(x, 64)]);
    }
}

fn lowPlants(s: *const sim.Simulation) usize {
    var count: usize = 0;
    for (s.scenery.rows) |row| count += @intFromBool(row.kind == .low_plant);
    return count;
}

fn undergrowthSave() ![]u8 {
    const grove = @import("../presentation/tree_brush.zig");
    const input = try make();
    defer t.allocator.free(input);
    defer park.world.shutdown();
    var s = try load(input);
    defer s.deinit();
    const m = &park.world.get().map;
    try edit.apply(&s, &.{
        .{ .tool = .clear, .x = 52, .z = 52, .width = 38, .depth = 20 },
        .{ .tool = .level, .x = 52, .z = 52, .width = 38, .depth = 20, .amount = 2 },
        .{ .tool = .tree, .x = 60, .z = 60 },
        .{ .tool = .rock, .x = 61, .z = 60 },
    });
    // The brush fills around the tree and under it, but not the rock's cell.
    const brush = edit.Action{ .tool = .low_plant, .x = 60, .z = 60 };
    var batch: grove.Batch = undefined;
    const plan = grove.plan(m, &s, brush, 1, 0);
    try t.expectEqual(8, plan.count);
    for (plan.trees[0..plan.count]) |c| try t.expect(c.x != 61 or c.z != 60);
    const cash = s.economy.?.cash;
    try s.submit(.{ .edit = try plan.actions(.low_plant, &batch) });
    try t.expectEqual(cash - 8 * 10, s.economy.?.cash);
    try t.expectEqual(8, lowPlants(&s));
    try t.expectEqual(park.map.TREE, m.tree[m.index(60, 60)]);
    try t.expectEqual(0, grove.plan(m, &s, brush, 1, 1).count);

    // A dead tree falls by itself. The player's bulldozer takes everything.
    var draft = try edit.Draft.init(&s);
    draft.fell(m.index(60, 60));
    try draft.publish(&s);
    draft.deinit();
    try t.expectEqual(0, m.tree[m.index(60, 60)]);
    try t.expectEqual(8, lowPlants(&s));
    try (edit.Bulldoze{ .x = 60, .z = 60 }).apply(&s);
    try t.expectEqual(7, lowPlants(&s));

    // Paving, a rock and rising water each take the plant below them.
    try edit.apply(&s, &.{.{ .tool = .path, .x = 59, .z = 59 }});
    try t.expectEqual(6, lowPlants(&s));
    try edit.apply(&s, &.{.{ .tool = .rock, .x = 60, .z = 59, .shape = 18, .size = 3 }});
    try t.expectEqual(5, lowPlants(&s));
    try edit.apply(&s, &.{.{ .tool = .level, .x = 59, .z = 61, .amount = -5 }});
    try t.expect(lowPlants(&s) < 5);
    for (s.scenery.rows) |row| {
        const cell = m.cellOf(row.x, row.z);
        if (row.kind == .low_plant) try t.expectEqual(0, m.flags[m.index(cell.x, cell.z)] & park.map.WATER);
    }
    // Raising the ground lifts them with it.
    const left = lowPlants(&s);
    try edit.apply(&s, &.{.{ .tool = .low_plant, .x = 75, .z = 60 }});
    try edit.apply(&s, &.{.{ .tool = .raise, .x = 73, .z = 58, .width = 5, .depth = 5, .amount = 1 }});
    try t.expectEqual(left + 1, lowPlants(&s));
    for (s.scenery.rows) |row| {
        if (row.kind == .low_plant) try t.expectApproxEqAbs(m.heightAt(row.x, row.z) - 0.02, row.y, 0.001);
    }
    return s.checkpoint(t.allocator);
}

test "construct low plants under trees, and what clears them" {
    const bytes = try undergrowthSave();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try load(bytes);
    defer s.deinit();
    try t.expect(lowPlants(&s) > 1);
    const copy = try s.checkpoint(t.allocator);
    defer t.allocator.free(copy);
    try t.expectEqualSlices(u8, bytes, copy);
}

/// Run the same random edits and ticks with patched maps and with maps
/// rebuilt from their bytes alone. Every patched map is also compared with
/// a whole rebuild as it is made (`edit.verify`).
fn randomEdits(bytes: []const u8, patching: bool) ![]u8 {
    defer park.world.shutdown();
    const was = edit.patching;
    edit.patching = patching;
    defer edit.patching = was;
    var s = try load(bytes);
    defer s.deinit();
    if (s.economy) |*e| e.cash = 1 << 40;
    var rng = std.Random.DefaultPrng.init(99);
    const r = rng.random();
    const tools = std.enums.values(edit.Tool);
    var done: std.ArrayList(edit.Action) = .empty;
    defer done.deinit(t.allocator);
    for (0..300) |step| {
        var action: edit.Action = undefined;
        if (done.items.len > 0 and r.uintLessThan(u8, 10) < 4) {
            // Undo or change something already there.
            action = done.items[r.uintLessThan(usize, done.items.len)];
            action.tool = switch (action.tool) {
                .tree, .giant_tree, .rock, .low_plant => .clear,
                .path => if (r.boolean()) .remove_path else .bollard,
                .road => .remove_road,
                .track => .remove_track,
                .bollard => .remove_bollard,
                .bridge_foot, .bridge_road, .bridge_track => .remove_bridge,
                .fence, .high_fence => switch (r.uintLessThan(u8, 3)) {
                    0 => .remove_fence,
                    1 => .gate,
                    else => .open_gate,
                },
                .gate => if (r.boolean()) .ungate else .close_gate,
                .raise => .lower,
                .lower, .level => .smooth,
                else => .raise,
            };
            // A gate spans its own width of an existing fence.
            if (action.tool == .gate) action.length = edit_fence.gate_width;
        } else {
            const tool = tools[r.uintLessThan(usize, tools.len)];
            // Work near the landing, where the land is dry and flat enough.
            const fence_tool = switch (tool) {
                .fence, .high_fence, .gate, .open_gate, .close_gate, .ungate, .remove_fence => true,
                else => false,
            };
            const length: u16 = if (tool == .gate) edit_fence.gate_width else if (fence_tool) 1 + r.uintLessThan(u16, 6) else 1;
            action = .{
                .tool = tool,
                .x = 40 + r.uintLessThan(u16, 48),
                .z = 40 + r.uintLessThan(u16, 48),
                .width = switch (tool) {
                    .road => 4,
                    .track => 2,
                    .gate => length,
                    else => if (fence_tool) 1 else 1 + r.uintLessThan(u16, 4),
                },
                .depth = if (fence_tool) 1 else 1 + r.uintLessThan(u16, 6),
                .length = length,
                .axis = if (r.boolean()) .x else .z,
                .amount = 0.25 + @as(f64, @floatFromInt(r.uintLessThan(u8, 8))) * 0.25,
            };
        }
        if (edit.apply(&s, &.{action})) |_| {
            try done.append(t.allocator, action);
        } else |err| switch (err) {
            error.PatchedMapDiffers, error.PatchedSectionDiffers => return err,
            else => {},
        }
        if (step % 8 == 0) for (0..20) |_| try s.step();
    }
    try t.expect(done.items.len > 90);
    return s.checkpoint(t.allocator);
}

test "patched maps match whole rebuilds through random edits of every tool" {
    const bytes = try make();
    defer t.allocator.free(bytes);
    const patched = try randomEdits(bytes, true);
    defer t.allocator.free(patched);
    const rebuilt = try randomEdits(bytes, false);
    defer t.allocator.free(rebuilt);
    try t.expectEqualSlices(u8, rebuilt, patched);
}
