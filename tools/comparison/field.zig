//! Save repeatable cameras for the reserve rescue on the native viewer.
//! Build with tools/comparison/probe.py. Pass an existing output directory.
//! Add --bank to record the same swim in both outfits and side-view shot lists.
//! Add --camera for a free first-person start and two queued V presses per obstacle.
const std = @import("std");
const park = @import("park");
const sim = @import("src/game/simulation/simulation.zig");
const Sim = sim.Simulation;
const island = @import("src/world/island.zig");
const station = @import("src/game/survival/survival_outpost.zig");
const owner = @import("src/game/player/owner.zig");
const truck = @import("src/game/survival/survival_truck.zig");
const entry = @import("src/game/buildings/building_site.zig");

fn approach(s: *Sim, site: station.Site) !void {
    const lot = s.buildings.get(site.lot).?;
    const front = entry.front(128, lot.definition(s.catalog.?.data()), lot.site);
    const at = station.point(@intCast(front));
    const center = station.center(s, lot);
    try owner.place(s, at.x, at.z, std.math.atan2(center.x - at.x, center.z - at.z));
}

fn save(s: *Sim, io: std.Io, dir: []const u8, name: []const u8) !void {
    var buf: [4096]u8 = undefined;
    const path = try std.fmt.bufPrint(&buf, "{s}/{s}.save", .{ dir, name });
    try s.saveTo(s.allocator, io, path);
    const st = &s.survival.outpost;
    const pad = station.point(st.pad);
    std.debug.print("FIELD {s} xyz={d:.2},{d:.2},{d:.2} yaw={d:.3} pad={d:.2},{d:.2},{d:.2} flight={s} timer={d} parts={d} notes={d}\n", .{ name, s.owner.x, s.owner.y, s.owner.z, s.owner.yaw, pad.x, pad.y, pad.z, @tagName(st.flight), st.timer, st.found(), st.written });
}

const terrain = @import("src/game/player/owner_terrain.zig");
const Bank = struct { begin: park.map.Point, end: park.map.Point };

fn crossing(m: *const park.map.Map) !Bank {
    var best: ?Bank = null;
    var low: f64 = std.math.inf(f64);
    var z: i64 = 6;
    while (z < m.n - 6) : (z += 1) {
        var x: i64 = 3;
        while (x < m.n - 12) : (x += 1) {
            if (!m.isWalkable(x, z) or m.isWater(x, z) or !m.isWater(x + 1, z)) continue;
            var shallow = false;
            var deep: usize = 0;
            var end = x + 1;
            while (end < m.n - 1 and m.isWater(end, z)) : (end += 1) {
                const at = m.cellCenter(end, z);
                const depth = terrain.depth(m, .{ .x = at.x, .z = at.z });
                if (depth > terrain.swim_depth) deep += 1 else if (depth > 0.05) {
                    shallow = true;
                }
            }
            if (!shallow or deep < 4 or end + 2 >= m.n or !m.isWalkable(end + 1, z)) continue;
            var score: f64 = @abs(@as(f64, @floatFromInt(end - x)) - 9);
            var clear = true;
            var cell = x - 1;
            while (cell <= end + 1) : (cell += 1) {
                if (m.isBuilt(cell, z) or m.tree[m.index(cell, z)] != 0) clear = false;
                for (1..4) |j| {
                    const row = z + @as(i64, @intCast(j));
                    if (m.isBuilt(cell, row) or m.tree[m.index(cell, row)] != 0) score += 1;
                }
            }
            if (!clear or score >= low) continue;
            low = score;
            best = .{ .begin = m.cellCenter(x - 1, z), .end = m.cellCenter(end + 1, z) };
        }
    }
    return best orelse error.NoRiverCrossing;
}

// The same ankle-deep pose at 0, 1, ... 7 seconds isolates trouser
// and boot colour from lighting, outfit, position and locomotion.
fn wade(s: *Sim, io: std.Io, dir: []const u8, line: Bank) !void {
    const m = &park.world.get().map;
    const p = &s.owner;
    var x = line.begin.x;
    while (x < line.end.x) : (x += 0.05) {
        const wet = terrain.depth(m, .{ .x = x, .z = line.begin.z });
        if (wet >= 0.10 and wet <= 0.18) break;
    } else return error.NoShallows;
    try owner.place(s, line.begin.x, line.begin.z, std.math.pi / 4.0);
    p.first = false;
    p.x = x;
    p.y = m.groundY(x, p.z);
    p.sync();
    var buf: [4096]u8 = undefined;
    try s.saveTo(s.allocator, io, try std.fmt.bufPrint(&buf, "{s}/mud.save", .{dir}));
    var json: std.Io.Writer.Allocating = .init(s.allocator);
    defer json.deinit();
    const out = &json.writer;
    try out.writeByte('[');
    for (0..8) |j| {
        if (j > 0) try out.writeByte(',');
        try out.print("{{\"name\":\"mud-{d}\",\"camera\":[{d:.3},{d:.3},{d:.3},1.80,-0.18,0.19],\"light_time\":0.38,\"quality\":\"high\",\"advance_ticks\":{d}}}", .{ j, p.x, p.y + 0.58, p.z, @as(usize, if (j == 0) 0 else 15) });
    }
    try out.writeByte(']');
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = try std.fmt.bufPrint(&buf, "{s}/mud.json", .{dir}), .data = json.written() });
}

fn bank(a: std.mem.Allocator, io: std.Io, dir: []const u8, catalog: anytype, reserve: bool) !void {
    defer park.world.shutdown();
    const name: []const u8 = if (reserve) "reserve" else "park";
    const archive = if (reserve) try island.start(a, catalog, 1002, 128, .reserve, .empty) else try island.create(a, catalog, 1002, 128);
    defer a.free(archive.bytes);
    var s = try Sim.init(try @import("src/saves/format.zig").Capture.parse(archive.bytes), a);
    defer s.deinit();
    const m = &park.world.get().map;
    const line = try crossing(m);
    const p = &s.owner;
    const yaw = std.math.pi / 2.0;
    if (reserve) try wade(&s, io, dir, line);
    try owner.place(&s, line.begin.x, line.begin.z, yaw);
    p.first = false;
    // Crawl, stand and let ordinary locomotion decide when to swim.
    // The reserve gear switches from rifle in hand to a shoulder sling.
    try owner.steer(&s, .{ .forward = 1, .yaw = yaw, .running = false, .stance = .prone, .ticks = 75 });
    try s.commands.schedule(a, s.time.tick, &.{.{ .tick = s.time.tick + 75, .action = .{ .owner = .{ .move = .{
        .forward = 1,
        .yaw = yaw,
        .running = true,
        .ticks = 900,
    } } } }});
    var buf: [4096]u8 = undefined;
    try s.saveTo(a, io, try std.fmt.bufPrint(&buf, "{s}/{s}.save", .{ dir, name }));
    var json: std.Io.Writer.Allocating = .init(a);
    defer json.deinit();
    const out = &json.writer;
    try out.writeByte('[');
    var deepest: f64 = 0;
    var dirt: f64 = 0;
    var entered = false;
    var left = false;
    var records: usize = 0;
    var ticks: usize = 0;
    while (ticks <= 600) : (ticks += 1) {
        if (ticks > 0) try s.step();
        if (p.dead) return error.Injured;
        const depth = terrain.depth(m, .{ .x = p.x, .z = p.z });
        deepest = @max(deepest, depth);
        dirt = @max(dirt, s.clothing.mud);
        if (p.swimming) entered = true else if (entered) {
            left = true;
        }
        const done = left and p.x >= line.end.x and depth <= 0.05;
        if (ticks % 15 != 0 and !done) continue;
        if (records > 0) try out.writeByte(',');
        const span = if (records == 0) 0 else ticks - (records - 1) * 15;
        const y = if (p.swimming) m.water_level + 0.12 else p.y + @as(f64, if (p.stance == .prone) 0.34 else 0.86);
        try out.print("{{\"name\":\"{s}-{d:0>3}\",\"camera\":[{d:.3},{d:.3},{d:.3},2.55,0.22,0.18],\"light_time\":0.38,\"quality\":\"high\",\"advance_ticks\":{d}}}", .{ name, ticks, p.x, y, p.z, span });
        records += 1;
        std.debug.print("FIELD {s} +{d} xyz={d:.2},{d:.2},{d:.2} {s} depth={d:.2} swimming={} mud={d:.4}\n", .{ name, ticks, p.x, p.y, p.z, @tagName(p.stance), depth, p.swimming, s.clothing.mud });
        if (done) break;
    }
    if (!entered or !left or dirt < 0.3 or deepest <= terrain.swim_depth or p.x < line.end.x or p.swimming) return error.IncompleteCrossing;
    try out.writeByte(']');
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = try std.fmt.bufPrint(&buf, "{s}/{s}.json", .{ dir, name }), .data = json.written() });
}

fn lens(s: *Sim, io: std.Io, dir: []const u8, name: []const u8) !void {
    s.owner.first = true;
    try save(s, io, dir, name);
    const tick = s.time.tick;
    try s.commands.schedule(s.allocator, tick, &.{
        .{ .tick = tick + 1, .action = .{ .owner = .view } },
        .{ .tick = tick + 5, .action = .{ .owner = .view } },
    });
    var buf: [32]u8 = undefined;
    try save(s, io, dir, try std.fmt.bufPrint(&buf, "{s}-pair", .{name}));
    for (0..7) |i| {
        try s.step();
        if (i == 2 and s.owner.first) return error.MissedChase;
    }
    if (!s.owner.first) return error.MissedReturn;
}

fn eyes(s: *Sim, io: std.Io, dir: []const u8) !void {
    const m = &park.world.get().map;
    try owner.place(s, 129, 19, 0);
    s.survival.life.pack.wood = 30;
    try s.submit(.{ .survival = .{ .build = .cabin } });
    const cabin = @import("src/game/survival/camp.zig").homeLot(s);
    while (s.time.tick < s.buildings.get(cabin).?.ready) try s.step();
    try s.submit(.{ .edit = &.{.{ .tool = .tree, .x = 65, .z = 9 }} });
    const tree = for (s.scenery.rows) |row| {
        const cell = m.cellOf(row.x, row.z);
        if (cell.x == 65 and cell.z == 9 and row.kind != .rock) break row;
    } else return error.NoTree;

    try owner.place(s, 129.55, 19.6, std.math.pi);
    try lens(s, io, dir, "corner");
    try owner.place(s, tree.x - 3.2, tree.z, 1.5 * std.math.pi);
    try lens(s, io, dir, "foliage");
    try owner.place(s, 129, 19, 0);
    try @import("src/game/buildings/rooms.zig").enter(s, cabin);
    try lens(s, io, dir, "indoor");
    owner.leaveLot(s);

    // Find a walkable dry point with rising ground immediately behind the camera.
    var high: f64 = 0;
    var spot: ?park.map.Point = null;
    var z: i64 = 5;
    while (z < m.n - 5) : (z += 1) {
        var x: i64 = 5;
        while (x < m.n - 5) : (x += 1) {
            if (!m.isWalkable(x, z) or m.isWater(x, z) or m.treeAt(x, z) != 0) continue;
            if (m.treeAt(x - 1, z) != 0 or m.treeAt(x - 2, z) != 0 or m.isBuilt(x - 1, z) or m.isBuilt(x - 2, z)) continue;
            const at = m.cellCenter(x, z);
            const rise = m.groundY(at.x - 3.6, at.z) - at.y;
            if (rise > high) {
                high = rise;
                spot = at;
            }
        }
    }
    if (high < 1.6) return error.NoSlope;
    std.debug.print("FIELD SLOPE rises {d:.2} m in 3.6 m\n", .{high});
    try owner.place(s, spot.?.x, spot.?.z, std.math.pi * 0.5);
    s.owner.pitch = 0.15;
    try lens(s, io, dir, "slope");
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const river = args.len == 3 and std.mem.eql(u8, args[2], "--bank");
    const cameras = args.len == 3 and std.mem.eql(u8, args[2], "--camera");
    if (args.len != 2 and !river and !cameras) return error.ExpectedOutputDirectory;
    const alloc = init.gpa;
    var data = try @import("src/integration/catalog.zig").Catalog.defaults(alloc);
    defer data.deinit();
    if (river) {
        try bank(alloc, init.io, args[1], &data, true);
        try bank(alloc, init.io, args[1], &data, false);
        return;
    }
    defer park.world.shutdown();
    const archive = try island.start(alloc, &data, 1002, 128, .reserve, .empty);
    defer alloc.free(archive.bytes);
    const input = try @import("src/saves/format.zig").Capture.parse(archive.bytes);
    var s = try Sim.init(input, alloc);
    defer s.deinit();
    if (cameras) return eyes(&s, init.io, args[1]);
    const st = &s.survival.outpost;
    const relay = st.sites[0];
    try approach(&s, relay);
    s.owner.first = true;
    try s.submit(.{ .survival = .use });
    try save(&s, init.io, args[1], "relay");
    for (st.list()) |site| {
        if (!site.kind.searchable()) continue;
        try approach(&s, site);
        if (station.target(&s).?.act == .crate) try s.submit(.{ .survival = .use });
        try s.submit(.{ .survival = .use });
    }
    if (st.found() != station.parts.len) return error.MissingParts;
    const bay = truck.Bay.init(truck.garage(&s).?.site);
    const front = bay.world(5.2, 0);
    try owner.place(&s, front.x, front.z, std.math.atan2(bay.x - front.x, bay.z - front.z));
    if (st.card != null) try s.submit(.{ .survival = .notes });
    try save(&s, init.io, args[1], "garage");
    try approach(&s, relay);
    try s.submit(.{ .survival = .use });
    const pad = station.point(st.pad);
    try owner.place(&s, pad.x, pad.z, 0);
    const m = &park.world.get().map;
    const mid = m.cellCenter(@divTrunc(m.n, 2), @divTrunc(m.n, 2));
    const outward = std.math.atan2(pad.x - mid.x, pad.z - mid.z);
    s.owner.yaw = outward;
    s.owner.pitch = 0.58;
    if (st.flight != .called) return error.CallFailed;
    for (0..station.radio_wait + 300) |_| try s.step();
    if (st.flight != .approaching) return error.ApproachFailed;
    try save(&s, init.io, args[1], "approach");
    for (0..station.arrival - 300) |_| try s.step();
    if (st.flight != .landed) return error.LandingFailed;
    try owner.place(&s, pad.x - 5.2 * @sin(outward), pad.z - 5.2 * @cos(outward), outward);
    s.owner.pitch = -0.05;
    try save(&s, init.io, args[1], "landed");
}
