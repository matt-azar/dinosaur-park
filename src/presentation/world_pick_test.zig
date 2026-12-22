//! Click on every part of an animal in the park view, from several angles.
const std = @import("std");
const t = std.testing;
const expect = t.expect;
const park = @import("park");
const sp = park.spatial;
const geo = @import("rendering/mesh.zig");
const bounds = @import("rendering/bounds.zig");
const stock = @import("../game/wildlife/stock_birth.zig");
const wild_pose = @import("wild_pose.zig");
const Life = @import("../game/dinosaurs/life_test.zig").Scene;
const Scene = @import("../view.zig").Scene;
const Session = @import("platform/session.zig").Session;
const parity = @import("../ui/management/animal_parity_test.zig");
const fixture = @import("../tests/save_comparison_test.zig");
const button = @import("rendering/gpu.zig").sdl.SDL_BUTTON_LEFT;

/// Put the pointer over a point of the park, or return false off the screen.
fn aim(scene: *Scene, at: geo.Vec) bool {
    const width: f32 = @floatFromInt(scene.width);
    const height: f32 = @floatFromInt(scene.height);
    const a = scene.orbit.camera(width / height).mvp;
    var clip: [4]f32 = undefined;
    for (&clip, 0..) |*v, i| v.* = a[i] * at[0] + a[i + 4] * at[1] + a[i + 8] * at[2] + a[i + 12];
    if (clip[3] <= 0) return false;
    const x = (clip[0] / clip[3] + 1) * 0.5 * width;
    const y = (1 - clip[1] / clip[3]) * 0.5 * height;
    if (x < 1 or y < 1 or x >= width - 1 or y >= height - 1) return false;
    scene.ui.mouse = .{ x / scene.ui.scale, y / scene.ui.scale };
    return true;
}

fn click(scene: *Scene, at: geo.Vec) !bool {
    if (!aim(scene, at)) return false;
    scene.ui.used = 0;
    try expect(try scene.click(button));
    return true;
}

fn look(scene: *Scene, x: f64, z: f64, distance: f32, yaw: f32, pitch: f32) void {
    const m = &park.world.get().map;
    scene.orbit.target = .{ @floatCast(x), @floatCast(m.groundY(x, z) + 1), @floatCast(z) };
    scene.orbit.distance = distance;
    scene.orbit.yaw = yaw;
    scene.orbit.pitch = pitch;
}

test "world pick: a click anywhere on a dinosaur's drawn body selects it" {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    defer park.world.shutdown();
    var life = try Life.init(true);
    const names = [_][]const u8{ "tyrannosaurus", "brachiosaurus", "triceratops", "deinonychus" };
    var rows: [names.len]usize = undefined;
    for (names, &rows, 0..) |name, *row, i| row.* = (try life.founder(name, 60, @intCast(20 + 22 * i), true)).index;
    var session = Session{ .source = life.bytes, .world = life.s };
    defer session.deinit();
    const scene = try parity.open(&tmp, &session);
    defer fixture.close(scene);
    const s = scene.world;
    const m = &park.world.get().map;
    for (rows) |row| {
        const d = s.population.?.herd.kernel.dinoRow(row);
        for ([_]f32{ 0.3, 0.75, 1.3 }, [_]f32{ 0.4, 2.2, 4.5 }) |pitch, yaw| {
            const body = try wild_pose.shown(s, row, s.time.alpha(), null);
            var spots: [80]geo.Vec = undefined;
            const step = body.mesh.scratch.len / spots.len;
            for (&spots, 0..) |*spot, i| spot.* = bounds.point(body.world, body.mesh.scratch[i * step]);
            var tried: usize = 0;
            for (spots) |spot| {
                if (spot[1] < m.heightAt(spot[0], spot[2]) + 0.1) continue;
                look(scene, d.x, d.z, 45, yaw, pitch);
                if (!try click(scene, spot)) continue;
                tried += 1;
                try t.expectEqual(row, scene.orbit.follow);
            }
            try expect(tried > 40);
        }
    }
}

test "world pick: the nearer body wins, a near miss still counts and open ground does not" {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    defer park.world.shutdown();
    var life = try Life.init(true);
    const big = (try life.founder("triceratops", 60, 60, true)).index;
    const b = &life.s.population.?.herd;
    const number = try stock.grown(b, sp.GOAT, 60, 80);
    const row = b.kernel.stock.used - 1;
    var session = Session{ .source = life.bytes, .world = life.s };
    defer session.deinit();
    const scene = try parity.open(&tmp, &session);
    defer fixture.close(scene);
    const k = scene.world.population.?.herd.kernel;
    const d = k.dinoRow(big);
    const goat = k.stockRow(row);
    const y: f32 = @floatCast(goat.y);
    const x: f32 = @floatCast(goat.x);
    const z: f32 = @floatCast(goat.z);

    // Its back, then two pixels or so over it, then well clear of it.
    look(scene, goat.x, goat.z, 60, 0.5, 0.5);
    try expect(try click(scene, .{ x, y + 0.5, z }));
    try t.expectEqual(number, scene.ui.range.tracking);
    look(scene, goat.x, goat.z, 60, 0.5, 0.5);
    try expect(try click(scene, .{ x, y + 1.3, z }));
    try t.expectEqual(number, scene.ui.range.tracking);
    look(scene, goat.x, goat.z, 60, 0.5, 0.5);
    try expect(try click(scene, .{ x, y + 4, z }));
    try t.expectEqual(null, scene.ui.range.tracking);
    try t.expectEqual(null, scene.orbit.follow);

    // Stand the goat behind the dinosaur, then in front of it.
    look(scene, d.x, d.z, 30, 0, 0.3);
    const eye = scene.orbit.camera(1).eye;
    const toward = geo.unit(.{ eye[0] - @as(f32, @floatCast(d.x)), 0, eye[2] - @as(f32, @floatCast(d.z)) });
    const middle = geo.Vec{ @floatCast(d.x), @as(f32, @floatCast(d.y + d.girth)), @floatCast(d.z) };
    for ([_]f32{ -8, 12 }) |side| {
        goat.x = d.x + toward[0] * side;
        goat.z = d.z + toward[2] * side;
        goat.y = park.world.get().map.groundY(goat.x, goat.z);
        goat.px = goat.x;
        goat.py = goat.y;
        goat.pz = goat.z;
        const at = if (side < 0) middle else geo.Vec{ @floatCast(goat.x), @floatCast(goat.y + 0.4), @floatCast(goat.z) };
        look(scene, d.x, d.z, 30, 0, 0.3);
        try expect(try click(scene, at));
        try t.expectEqual(if (side < 0) @as(?usize, big) else null, scene.orbit.follow);
        try t.expectEqual(if (side < 0) @as(?u32, null) else number, scene.ui.range.tracking);
    }
}

test "world pick: a building is clicked anywhere on its walls and roof, behind whoever stands in front" {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    defer park.world.shutdown();
    var book = try @import("../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer book.deinit();
    const bytes = (try @import("../world/island.zig").create(t.allocator, &book, 12345, 128)).bytes;
    var session = Session{
        .source = bytes,
        .world = @import("../game/simulation/simulation.zig").Simulation.init(try @import("../saves/format.zig").Capture.parse(bytes), t.allocator) catch |err| {
            t.allocator.free(bytes);
            return err;
        },
    };
    defer session.deinit();
    const s = &session.world;
    try @import("../game/simulation/command.zig").load(s, @import("content").file("examples/open.json"));
    try s.flush();
    while (s.time.tick < 615) try s.step();
    const scene = try parity.open(&tmp, &session);
    defer fixture.close(scene);
    const w = scene.world;
    const m = &park.world.get().map;
    const data = w.catalog.?.data();

    // Aim just inside each face of every finished building, up to its eaves.
    var elsewhere: usize = 0;
    var tried: usize = 0;
    for (w.buildings.rows.items) |*row| {
        const def = row.definition(data);
        if (w.time.tick < row.ready) continue;
        switch (def.kind) {
            .helipad, .decor, .rest, .play => continue,
            else => {},
        }
        const wide, const deep = row.size(data);
        const x = m.cellSize() * (@as(f64, @floatFromInt(row.site.x)) + 0.5 * @as(f64, @floatFromInt(wide)));
        const z = m.cellSize() * (@as(f64, @floatFromInt(row.site.z)) + 0.5 * @as(f64, @floatFromInt(deep)));
        const top = @import("../game/player/owner_chase.zig").roofHeight(w, row.id);
        const site = m.groundY(x, z);
        for ([_]f32{ 0.3, 0.75, 1.3 }) |pitch| for ([_]f64{ 0.1, 0.4, 0.7, 0.95 }) |up| {
            const at = geo.Vec{ @floatCast(x), @floatCast(site + up * top), @floatCast(z) };
            look(scene, x, z, 40, 0.4, pitch);
            if (!aim(scene, at)) continue;
            // Leave the cases where somebody or another building is in front.
            const found = scene.bodies();
            if (found.direct != null or found.animal != null) continue;
            const eye = scene.orbit.camera(@as(f32, @floatFromInt(scene.width)) / @as(f32, @floatFromInt(scene.height))).eye;
            if (nearer(w, eye, at, row.id)) continue;
            scene.ui.inspected = null;
            try expect(try click(scene, at));
            try t.expectEqual(row.id, scene.ui.inspected);
            tried += 1;
            const ground = scene.terrainPoint() orelse {
                elsewhere += 1;
                continue;
            };
            const c = m.cellOf(ground[0], ground[2]);
            if (w.buildings.at(data, @intCast(c.x), @intCast(c.z)) != row.id) elsewhere += 1;
        };
    }
    // The old rule, by the ground alone, missed many of them.
    try expect(tried > 40 and elsewhere > 10);

    // An animal in front of the headquarters wins, one behind it does not.
    const hq = for (w.buildings.rows.items) |*row| {
        if (row.definition(data).kind == .hq) break row;
    } else return error.NoHeadquarters;
    const wide, const deep = hq.size(data);
    const x = m.cellSize() * (@as(f64, @floatFromInt(hq.site.x)) + 0.5 * @as(f64, @floatFromInt(wide)));
    const z = m.cellSize() * (@as(f64, @floatFromInt(hq.site.z)) + 0.5 * @as(f64, @floatFromInt(deep)));
    const b = &w.population.?.herd;
    const number = try stock.grown(b, sp.GOAT, 64, 25);
    const goat = b.kernel.stockRow(b.kernel.stock.used - 1);
    look(scene, x, z, 40, 3.5, 0.3);
    const eye = scene.orbit.camera(1).eye;
    const toward = geo.unit(.{ eye[0] - @as(f32, @floatCast(x)), 0, eye[2] - @as(f32, @floatCast(z)) });
    for ([_]f32{ 6, -6 }) |side| {
        goat.x = x + toward[0] * side;
        goat.z = z + toward[2] * side;
        goat.y = m.groundY(goat.x, goat.z);
        goat.px = goat.x;
        goat.py = goat.y;
        goat.pz = goat.z;
        look(scene, x, z, 40, 3.5, 0.3);
        scene.ui.inspected = null;
        scene.ui.range.tracking = null;
        try expect(try click(scene, .{ @floatCast(goat.x), @floatCast(goat.y + 0.4), @floatCast(goat.z) }));
        try t.expectEqual(if (side > 0) @as(?u32, number) else null, scene.ui.range.tracking);
        try t.expectEqual(if (side > 0) @as(?u32, null) else hq.id, scene.ui.inspected);
    }
}

/// Whether another lot lies on the straight way from the eye to a point.
fn nearer(s: anytype, eye: geo.Vec, at: geo.Vec, own: u32) bool {
    const m = &park.world.get().map;
    for (0..400) |i| {
        const p = geo.add(eye, geo.mul(geo.sub(at, eye), @as(f32, @floatFromInt(i)) / 400));
        const c = m.cellOf(p[0], p[2]);
        if (!m.inBounds(c.x, c.z)) continue;
        const id = s.buildings.at(s.catalog.?.data(), @intCast(c.x), @intCast(c.z)) orelse continue;
        if (id != own and p[1] < m.groundY(p[0], p[2]) + @import("../game/player/owner_chase.zig").roofHeight(s, id)) return true;
    }
    return false;
}
