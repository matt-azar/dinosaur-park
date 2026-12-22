//! Orbit the occupied part of the park. Clip depth is 0 to 1 and Y points up.
const std = @import("std");
const geo = @import("mesh.zig");
const Vec = geo.Vec;
const Camera = @import("types.zig").Camera;
const pi: f32 = std.math.pi;

pub const Orbit = struct {
    target: Vec,
    distance: f32,
    extent: f32,
    yaw: f32 = 0.52,
    pitch: f32 = 0.72,
    follow: ?usize = null,
    generation: u32 = 0,
    // Selection keeps the inspector open. Only Follow moves the camera.
    tracking: bool = false,
    frame_subject: bool = false,
    vertical_fov: f32 = 48,
    wheel_remaining: f32 = 0,

    const overhead = std.math.degreesToRadians(@as(f32, 89.5));
    const normal = std.math.degreesToRadians(@as(f32, 48));

    pub fn home(sim: anytype, extent: f32) Orbit {
        var lo: Vec = .{ extent, extent, extent };
        var hi: Vec = .{ 0, 0, 0 };
        var any = false;
        if (sim.population) |*p| {
            const reg = &p.registry;
            for (0..reg.slots(.dinosaur)) |i| {
                const e = reg.get(reg.handle(.dinosaur, i) orelse continue).?;
                if (!e.visible) continue;
                const pos: Vec = .{ @floatCast(e.x), @floatCast(e.y), @floatCast(e.z) };
                for (0..3) |c| {
                    lo[c] = @min(lo[c], pos[c]);
                    hi[c] = @max(hi[c], pos[c]);
                }
                any = true;
            }
        }
        if (!any) return .{ .target = .{ extent * 0.5, 0, extent * 0.5 }, .extent = extent, .distance = extent * 1.2 };
        const span = @max(hi[0] - lo[0], hi[2] - lo[2]);
        return .{ .target = geo.mul(geo.add(lo, hi), 0.5), .distance = std.math.clamp(1.1 * span + 38, 38, 180), .extent = extent };
    }

    pub fn overview(self: *Orbit) void {
        self.* = .{ .target = .{ self.extent * 0.5, 0, self.extent * 0.5 }, .extent = self.extent, .distance = self.extent * 1.24, .yaw = 0, .pitch = 1.39 };
    }

    pub fn nextAnimal(self: *Orbit, sim: anytype) void {
        const p = if (sim.population) |*p| p else return;
        const reg = &p.registry;
        const slots = reg.slots(.dinosaur);
        const first = if (self.follow) |i| i + 1 else 0;
        for (0..slots) |offset| {
            const i = (first + offset) % slots;
            const handle = reg.handle(.dinosaur, i) orelse continue;
            const e = reg.get(handle).?;
            if (!e.visible or e.vehicle != null) continue;
            self.follow = i;
            self.generation = handle.generation;
            self.tracking = true;
            self.frame_subject = true;
            self.pitch = 0.45;
            const body = p.herd.kernel.dinoRow(i);
            self.distance = std.math.clamp(@as(f32, @floatCast(body.trunk_front + body.trunk_back)) * 3 + 9, 12, 34);
            self.track(sim);
            return;
        }
        self.follow = null;
    }

    pub fn track(self: *Orbit, sim: anytype) void {
        const i = self.follow orelse return;
        const p = if (sim.population) |*p| p else return;
        const handle = p.registry.handle(.dinosaur, i) orelse {
            self.follow = null;
            return;
        };
        const e = p.registry.get(handle).?;
        if (handle.generation != self.generation or !e.visible or e.vehicle != null) {
            self.follow = null;
            return;
        }
        if (!self.tracking) return;
        const d = p.herd.kernel.dinoRow(i);
        self.target = @import("../residents.zig").dinosaurPosition(d, p.herd.plans[i].growth.body[3], sim.time.alpha());
        // Girth is 55 percent of hip height. Aim below the spine on both
        // young and adult animals, without following each stride's bob.
        self.target[1] += @floatCast(std.math.clamp(d.girth * (0.75 / 0.55), 0.45, 3.0));
    }

    pub fn focusFloor(self: Orbit, m: anytype) f32 {
        return @floatCast(@max(m.waterY(self.target[0], self.target[2]), m.groundY(self.target[0], self.target[2])));
    }

    // Keep the existing lift across a drag, whether a tool is open or not.
    // A high aerial subject or a buried overview target must not pull the
    // map out of reach. Use the same upper lift as animal tracking.
    pub fn panTerrain(self: *Orbit, m: anytype, dx: f32, dz: f32) void {
        if (dx == 0 and dz == 0) return;
        const lift = std.math.clamp(self.target[1] - self.focusFloor(m), 0, 3);
        self.pan(dx, dz);
        self.target[1] = self.focusFloor(m) + lift;
    }

    pub fn pan(self: *Orbit, dx: f32, dz: f32) void {
        if (dx == 0 and dz == 0) return;
        self.follow = null;
        self.target = geo.local(self.target, self.yaw, .{ dx * self.distance, 0, dz * self.distance });
        for ([_]usize{ 0, 2 }) |k| self.target[k] = std.math.clamp(self.target[k], 0, self.extent);
    }
    pub fn turn(self: *Orbit, x: f32, y: f32) void {
        self.yaw = @mod(self.yaw + x, 2 * pi);
        self.pitch = std.math.clamp(self.pitch + y, std.math.degreesToRadians(@as(f32, 8)), overhead);
    }
    // A wheel click is a ratio, independent of frame time. Ease the
    // remaining log ratio so consecutive clicks still reach the same zoom.
    pub fn wheel(self: *Orbit, clicks: f32) void {
        self.wheel_remaining += clicks * (if (clicks > 0) -@log(@as(f32, 0.88)) else @log(@as(f32, 1.12)));
    }

    pub fn advanceZoom(self: *Orbit, seconds: f32, keys: f32) void {
        if (keys != 0) self.wheel_remaining = 0;
        const rest = self.wheel_remaining;
        const step = if (@abs(rest) < 0.00025) rest else rest * (1 - @exp(-seconds * 10));
        self.wheel_remaining -= step;
        if (keys != 0 or step != 0) self.zoom(keys * seconds * 1.85 + step);
    }

    pub fn resetView(self: *Orbit) void {
        self.pitch = normal;
        self.yaw = pi;
        self.distance = 70;
        self.wheel_remaining = 0;
    }

    // Work in fractions of the current distance, in the camera's horizontal
    // axes. Intersect the pointer ray with the plane through the focus.
    fn dragPoint(self: Orbit, screen: [2]f32, size: [2]f32) ?[2]f32 {
        const tangent = @tan(self.vertical_fov * pi / 360);
        const y = (size[1] - 2 * screen[1]) * tangent / size[1];
        const down = @sin(self.pitch) - y * @cos(self.pitch);
        if (down <= 0.02) return null;
        const x = (2 * screen[0] - size[0]) * tangent / size[1];
        return .{ x * @sin(self.pitch) / down, -y / down };
    }

    pub fn dragBy(self: Orbit, from: [2]f32, to: [2]f32, size: [2]f32) ?[2]f32 {
        const a = self.dragPoint(from, size) orelse return null;
        const b = self.dragPoint(to, size) orelse return null;
        return .{ a[0] - b[0], a[1] - b[1] };
    }

    pub fn zoom(self: *Orbit, delta: f32) void {
        self.distance = std.math.clamp(self.distance * @exp(-delta), 3.5, @max(20, self.extent * 2.0));
    }

    /// When focusing on a new subject, clear the line of sight over roofs.
    /// Do this once, so a manual turn or zoom is always the player's choice.
    pub fn frame(self: *Orbit, m: anytype, w: anytype) void {
        if (!self.frame_subject) return;
        self.frame_subject = false;
        const data = if (w.catalog) |*catalog| catalog.data() else return;
        const x = @sin(self.yaw);
        const z = @cos(self.yaw);
        const start = m.cellOf(self.target[0], self.target[2]);
        var distance: f32 = 0.5;
        while (distance < @min(30, self.distance * @cos(self.pitch))) : (distance += 0.4) {
            const px = self.target[0] + x * distance;
            const pz = self.target[2] + z * distance;
            const cell = m.cellOf(px, pz);
            if (!m.inBounds(cell.x, cell.z) or (cell.x == start.x and cell.z == start.z)) continue;
            var height: f32 = @floatCast(m.groundY(px, pz));
            if (m.isBuilt(cell.x, cell.z)) {
                const id = w.buildings.at(data, @intCast(cell.x), @intCast(cell.z)) orelse continue;
                const b = w.buildings.get(id) orelse continue;
                const key = b.definition(data).id;
                const roof = if (b.food_theme != .juniper and @import("../../game/buildings/venue_design.zig").themed(key))
                    b.food_theme.height(key)
                else
                    @import("content").roof_heights.juniper.get(key) orelse 3.6;
                height += if (b.ready > w.time.tick) 2.5 else roof;
            }
            const above = height + 0.25 - self.target[1];
            if (above > 0) self.pitch = @max(self.pitch, @min(1.42, std.math.atan2(above, distance)));
        }
    }

    pub fn topDown(self: *Orbit) void {
        self.pitch = if (self.pitch > std.math.degreesToRadians(@as(f32, 80))) std.math.degreesToRadians(@as(f32, 48)) else overhead;
    }

    /// Raise the map eye vertically over a ridge, keeping the same focus
    /// and horizontal offset. Picking uses this corrected orbit too.
    pub fn clearTerrain(self: *Orbit, m: anytype) void {
        if (self.distance <= 0) return;
        const horizontal = self.distance * @cos(self.pitch);
        const x = self.target[0] + horizontal * @sin(self.yaw);
        const z = self.target[2] + horizontal * @cos(self.yaw);
        const floor: f32 = @floatCast(@max(m.waterY(x, z), m.heightAt(x, z)) + 2);
        const rise = floor - self.target[1];
        if (rise <= self.distance * @sin(self.pitch) + 0.001) return;
        self.pitch = std.math.atan2(rise, horizontal);
        self.distance = std.math.hypot(rise, horizontal);
    }

    pub fn camera(self: Orbit, aspect: f32) Camera {
        const tilt = @cos(self.pitch);
        const ray: Vec = .{ -tilt * @sin(self.yaw), -@sin(self.pitch), -tilt * @cos(self.yaw) };
        const right: Vec = .{ @cos(self.yaw), 0, -@sin(self.yaw) };
        const up = geo.cross(right, ray);
        const eye = geo.sub(self.target, geo.mul(ray, self.distance));
        const near = @max(0.08, self.distance * 0.002);
        const far = if (self.target[1] < -60) @as(f32, 45) else @max(self.extent * 3.0, self.distance + 2 * self.extent + 50);
        const f = 1 / @tan(self.vertical_fov * pi / 360);
        const depth = far / (far - near);
        const x = geo.mul(right, f / aspect);
        const y = geo.mul(up, f);
        const z = geo.mul(ray, depth);
        var mat: [16]f32 = undefined;
        for (0..3) |i| mat[i * 4 ..][0..4].* = .{ x[i], y[i], z[i], ray[i] };
        mat[12..16].* = .{ -geo.dot(eye, x), -geo.dot(eye, y), -geo.dot(eye, z) - near * depth, -geo.dot(eye, ray) };
        return .{
            .mvp = mat,
            .eye = eye,
            .sky = .{ 236.0 / 255.0, 220.0 / 255.0, 188.0 / 255.0 },
            .fog_start = self.distance * 0.83 + 9,
            .fog_end = self.distance * 1.72 + @max(120, self.extent * 0.4),
        };
    }
};

pub fn projected(cam: Camera, p: Vec) Vec {
    var xyzw: [4]f32 = undefined;
    for (&xyzw, 0..) |*v, i| v.* = cam.mvp[i] * p[0] + cam.mvp[i + 4] * p[1] + cam.mvp[i + 8] * p[2] + cam.mvp[i + 12];
    return .{ xyzw[0] / xyzw[3], xyzw[1] / xyzw[3], xyzw[2] / xyzw[3] };
}

test "target stays centered at every azimuth and clip depth increases with distance" {
    const t = std.testing;
    var orbit: Orbit = .{ .target = .{ 125, 2, 349 }, .extent = 512, .distance = 18 };
    for (0..24) |_| {
        orbit.turn(pi / 12, 0);
        const cam = orbit.camera(1.77);
        const center = projected(cam, orbit.target);
        try t.expect(@abs(center[0]) < 1e-4 and @abs(center[1]) < 1e-4);
        const near = projected(cam, geo.mul(geo.add(cam.eye, orbit.target), 0.5));
        try t.expect(near[2] > 0 and near[2] < center[2] and center[2] < 1);
        const high = projected(cam, geo.add(orbit.target, .{ 0, 1, 0 }));
        try t.expect(high[1] > 0);
    }
    orbit.overview();
    orbit.pan(1, -1);
    try t.expectEqual(orbit.extent, orbit.target[0]);
    try t.expectEqual(0, orbit.target[2]);
    orbit.zoom(20);
    try t.expectEqual(3.5, orbit.distance);
}

test "following tracks through fractional ticks and drops a hidden, carried or replaced dinosaur" {
    const Kernel = struct {
        fn dinoRow(_: @This(), i: usize) @import("park").animals.Dino {
            std.debug.assert(i == 1);
            var d = @import("park").animals.defaultDino();
            d.px = 10;
            d.py = 2;
            d.pz = 12;
            d.x = 12;
            d.y = 1;
            d.z = 13;
            d.girth = 0.55;
            return d;
        }
    };
    const Registry = @import("../../game/simulation/entities.zig").Registry;
    const Population = struct {
        registry: Registry,
        herd: struct { kernel: Kernel = .{}, plans: [2]@import("../../game/dinosaurs/dinos.zig").Plan = @splat(.{}) } = .{},
    };
    const t = std.testing;
    var sim: struct {
        population: ?Population,
        time: @import("../../integration/clock.zig").Clock,
    } = .{
        .population = .{ .registry = Registry.init(t.allocator) },
        .time = .{ .phase = 250_000_000 },
    };
    const reg = &sim.population.?.registry;
    defer reg.deinit();
    _ = try reg.create(.dinosaur, .{ .visible = false });
    const dinosaur = try reg.create(.dinosaur, .{});
    const truck = try reg.create(.vehicle, .{});
    var cam = Orbit.home(&sim, 256);
    cam.nextAnimal(&sim);
    try t.expectEqual(@as(?usize, 1), cam.follow);
    try t.expectEqual(Vec{ 10.5, 2.5, 12.25 }, cam.target);
    cam.tracking = false;
    sim.time.phase = 750_000_000;
    cam.track(&sim);
    try t.expectEqual(Vec{ 10.5, 2.5, 12.25 }, cam.target);
    cam.tracking = true;
    cam.track(&sim);
    try t.expectEqual(Vec{ 11.5, 2, 12.75 }, cam.target);
    cam.tracking = false;
    reg.get(dinosaur).?.vehicle = truck;
    cam.track(&sim);
    try t.expect(cam.follow == null);
    reg.get(dinosaur).?.vehicle = null;
    cam.nextAnimal(&sim);
    reg.get(dinosaur).?.visible = false;
    cam.track(&sim);
    try t.expect(cam.follow == null);
    reg.get(dinosaur).?.visible = true;
    cam.nextAnimal(&sim);
    try t.expect(reg.remove(dinosaur));
    const other = try reg.create(.dinosaur, .{});
    try t.expectEqual(dinosaur.index, other.index);
    cam.track(&sim);
    try t.expect(cam.follow == null);
}

test "raising an orbit above a hill preserves its focus and footprint" {
    const Hill = struct {
        water_level: f64 = 2,
        pub fn waterY(self: @This(), _: f64, _: f64) f64 {
            return self.water_level;
        }
        pub fn heightAt(_: @This(), _: f64, _: f64) f64 {
            return 14;
        }
    };
    var orbit = Orbit{ .extent = 400, .target = .{ 50, 3, 40 }, .pitch = 0.2, .distance = 18 };
    const before = orbit.camera(1).eye;
    orbit.clearTerrain(Hill{});
    const after = orbit.camera(1).eye;
    inline for (.{ 0, 2 }) |i| try std.testing.expectApproxEqAbs(before[i], after[i], 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, 16), after[1], 0.001);
    const settled = orbit;
    orbit.clearTerrain(Hill{});
    try std.testing.expectEqualDeep(settled, orbit);
    orbit.topDown();
    try std.testing.expect(orbit.pitch > 1.5);
    orbit.topDown();
    try std.testing.expectApproxEqAbs(std.math.degreesToRadians(@as(f32, 48)), orbit.pitch, 0.001);
}

test "terrain pans retain the current lift across flat land, slopes and water" {
    const Shore = struct {
        water_level: f64 = 1,
        pub fn waterY(self: @This(), _: f64, _: f64) f64 {
            return self.water_level;
        }
        pub fn groundY(_: @This(), x: f64, _: f64) f64 {
            return @min(5, x - 25);
        }
    };
    for ([_]f32{ 0, 0.95, 1.4 }) |lift| {
        var orbit = Orbit{ .extent = 256, .target = .{ 40, 5 + lift, 40 }, .yaw = 0, .distance = 10 };
        const start = orbit;
        orbit.panTerrain(Shore{}, -1, 0);
        try std.testing.expectEqual(start.target[1], orbit.target[1]);
        orbit.panTerrain(Shore{}, -0.2, 0);
        try std.testing.expectApproxEqAbs(3 + lift, orbit.target[1], 0.0001);
        orbit.panTerrain(Shore{}, -1, 0);
        try std.testing.expectApproxEqAbs(1 + lift, orbit.target[1], 0.0001);
        try std.testing.expectEqual(start.pitch, orbit.pitch);
        try std.testing.expectEqual(start.distance, orbit.distance);
    }
}

test "map dragging keeps a point under the cursor at oblique angles and different UI scales" {
    const size = [2]f32{ 1152, 720 };
    const from = [2]f32{ 512, 453 };
    const to = [2]f32{ 740, 331 };
    for ([_]f32{ 0.32, 0.82, 1.56 }) |pitch| {
        var orbit = Orbit{ .extent = 512, .target = .{ 260, 1, 260 }, .yaw = 2.3, .pitch = pitch, .distance = 54 };
        const pick = orbit.dragPoint(from, size).?;
        const spot = geo.local(orbit.target, orbit.yaw, .{ pick[0] * orbit.distance, 0, pick[1] * orbit.distance });
        const shift = orbit.dragBy(.{ 256, 226.5 }, .{ 370, 165.5 }, .{ 576, 360 }).?;
        orbit.pan(shift[0], shift[1]);
        const xy = projected(orbit.camera(size[0] / size[1]), spot);
        try std.testing.expectApproxEqAbs(to[0], size[0] * (xy[0] + 1) / 2, 0.01);
        try std.testing.expectApproxEqAbs(to[1], size[1] * (1 - xy[1]) / 2, 0.01);
        if (pitch < 0.4) try std.testing.expect(orbit.dragBy(.{ 10, 0 }, to, size) == null);
    }
}

test "wheel zoom eases to the shipping ratio and Home keeps the inspected location" {
    for ([_]u32{ 30, 60, 144 }) |hz| {
        var orbit = Orbit{ .extent = 512, .target = .{ 99, 2, 71 }, .distance = 100, .follow = 4 };
        orbit.wheel(2);
        for (0..hz) |_| orbit.advanceZoom(1.0 / @as(f32, @floatFromInt(hz)), 0);
        try std.testing.expectApproxEqAbs(@as(f32, 77.44), orbit.distance, 0.01);
        orbit.wheel(-1);
        orbit.resetView();
        orbit.advanceZoom(0.05, 0);
        try std.testing.expectEqual(@as(f32, 70), orbit.distance);
        try std.testing.expectEqual(@as(?usize, 4), orbit.follow);
        try std.testing.expectEqual(@as(f32, 99), orbit.target[0]);
    }
}
