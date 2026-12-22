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
