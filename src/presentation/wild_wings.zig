//! Flight and carrion birds use the original UV2 wing distances. Blend the
//! body with a joint at each shoulder. At the tip the rotation provides the
//! full stroke. At half span it gives the quadratic falloff of the artwork.
const std = @import("std");
const park = @import("park");
const geo = @import("rendering/mesh.zig");
const data = @import("../core/assets/model_data.zig");
const bounds = @import("rendering/bounds.zig");
const Batch = @import("../game/dinosaurs/dinos.zig").DinoBatch;
const Mat = data.Mat4;
const Mesh = geo.Mesh;
const Vec = geo.Vec;
const pi = std.math.pi;

fn f(v: f64) f32 {
    return @floatCast(v);
}

pub fn fit(upload: std.mem.Allocator, model: *data.Model) !void {
    const copy = try upload.dupe(data.Vertex, model.vertices);
    for (copy) |*v| {
        const blend = std.math.clamp(v.uv2[0], 0, 1);
        v.joints = .{ 0, if (v.position[0] < 0) 1 else 2, 0, 0 };
        v.weights = .{ 1 - blend, blend, 0, 0 };
    }
    model.vertices = copy;
}

pub const Flight = struct {
    kind: enum { quetzalcoatlus, vulture },
    position: Vec,
    yaw: f32,
    pitch: f32,
    roll: f32 = 0,
    scale: f32,
    stroke: f32,
    /// How far a Quetzalcoatlus has opened its wings from the folded
    /// walking pose (its one model walks and flies, Matt, 2026-12-20).
    open: f32 = 1,
    number: u32 = 0, // the animal's hide variant

    /// A Quetzalcoatlus turns about a point this far ahead of its hips,
    /// between its wings. The animal's own position stays at its feet.
    pub const lead: f32 = 2.8;

    fn halfSpan(a: Flight) f32 {
        return if (a.kind == .vulture) 1.2 else 5;
    }
    pub fn transform(a: Flight) Mat {
        var matrix = bounds.world(a.position, a.yaw, @splat(a.scale));
        const c = @cos(a.pitch);
        const s = @sin(a.pitch);
        for (0..3) |i| {
            const y = matrix[4 + i];
            const z = matrix[8 + i];
            matrix[4 + i] = c * y + s * z;
            matrix[8 + i] = c * z - s * y;
        }
        if (a.roll != 0) {
            const r = @cos(a.roll);
            const t = @sin(a.roll);
            for (0..3) |i| {
                const x = matrix[i];
                const y = matrix[4 + i];
                matrix[i] = r * x + t * y;
                matrix[4 + i] = r * y - t * x;
            }
        }
        return matrix;
    }
    pub fn joints(a: Flight) [3]Mat {
        const length = a.halfSpan();
        var skin = [3]Mat{ data.identity, data.identity, data.identity };
        for ([_]f32{ -1, 1 }, 1..) |side, i| {
            const s = side * a.stroke / (0.86 * length);
            const c = @sqrt(@max(0, 1 - s * s));
            const pivot = side * length * 0.14;
            skin[i][0] = c;
            skin[i][1] = s;
            skin[i][4] = -s;
            skin[i][5] = c;
            skin[i][12] = pivot * (1 - c);
            skin[i][13] = -pivot * s;
        }
        return skin;
    }
    pub fn draw(a: Flight, mesh: *Mesh, models: anytype) !void {
        if (models != null and try models.?.flight(a)) return;
        const large = a.kind == .quetzalcoatlus;
        const body: u32 = if (large) 0x655143 else 0x3c3631;
        const wing: u32 = if (large) 0xb3744c else 0x55473c;
        const mat = a.transform();
        const size = a.halfSpan();
        const scale = size * a.scale;
        const throat = bounds.point(mat, .{ 0, 0.015 * size, 0.11 * size });
        const head = bounds.point(mat, .{ 0, 0.034 * size, 0.31 * size });
        const bill = bounds.point(mat, .{ 0, 0.02 * size, (if (large) @as(f32, 0.56) else 0.4) * size });
        try mesh.ellipsoid(a.position, geo.mul(.{ 0.17, 0.14, 0.48 }, scale), a.yaw, 7, 4, body);
        try mesh.tube(throat, head, 0.062 * scale, 0.038 * scale, 6, if (large) 0xb77743 else 0x955047);
        try mesh.tube(head, bill, 0.044 * scale, 0.002 * scale, 6, 0xc6975a);
        try mesh.ellipsoid(head, geo.mul(.{ 0.11, 0.1, 0.15 }, scale), a.yaw, 6, 3, body);
        const bones = a.joints();
        for ([_]f32{ -1, 1 }, 1..) |side, i| {
            const shoulder = bounds.point(mat, .{ 0.04 * side * size, 0, 0.16 * size });
            const tail = bounds.point(mat, .{ 0.05 * side * size, 0, -0.19 * size });
            const elbow = bounds.point(mat, .{ 0.46 * side * size, a.stroke * 0.14, 0.15 * size });
            const back = bounds.point(mat, .{ 0.5 * side * size, a.stroke * 0.18, -0.1 * size });
            const tip = bounds.point(mat, bounds.point(bones[i], .{ side * size, 0, -0.08 * size }));
            try mesh.tube(shoulder, elbow, 0.034 * scale, 0.018 * scale, 5, body);
            try mesh.tube(elbow, tip, 0.018 * scale, 0.002 * scale, 4, body);
            for ([3][3]Vec{ .{ shoulder, elbow, tail }, .{ tail, elbow, back }, .{ back, elbow, tip } }) |triangle| {
                try mesh.tri(triangle[0], triangle[1], triangle[2], wing);
                try mesh.tri(triangle[2], triangle[1], triangle[0], wing);
            }
            const foot = bounds.point(mat, .{ side * 0.08 * size, -0.047 * size, -0.31 * size });
            try mesh.tube(tail, foot, 0.023 * scale, 0.012 * scale, 5, body);
        }
    }
};

/// Height of the Quetzalcoatlus rig's hips (body bone) above its feet in
/// the folded rest pose, from assets/models/pterosaur.glb (tools/rigging/wings.py).
const hip = 2.08;
const lead_m: f64 = Flight.lead;

fn smooth(t: f64) f64 {
    const w = std.math.clamp(t, 0, 1);
    return w * w * (3 - 2 * w);
}
fn wingTime(t: f64) f64 {
    // Integral of the extra effort at takeoff. Keep the phase continuous
    // when wingbeats slow for the glide or when a checkpoint is restored.
    if (t < 1.8) return t;
    const x = std.math.clamp((t - 1.8) / 3, 0, 1);
    return 1.8 + 3 * x * (1 - x * x + 0.5 * x * x * x);
}

pub fn airborne(b: *const Batch, i: usize, base: Vec, yaw: f32, alpha: f64) Flight {
    const p = &b.plans[i];
    const d = b.kernel.dinoRow(i);
    const a = &p.wild.air;
    const lag = (alpha - 1) * @import("../integration/clock.zig").TICK;
    const t = @max(0, a.elapsed + lag);

    const scale = p.growth.build * (0.4 + 0.6 * d.growth);
    var bird = flight(b, i, base, yaw, t, lag, scale);
    bird.number = @intFromFloat(@max(0, d.number));
    return bird;
}

fn flight(b: *const Batch, i: usize, base: Vec, yaw: f32, t: f64, lag: f64, scale: f64) Flight {
    const p = &b.plans[i];
    const d = b.kernel.dinoRow(i);
    const a = &p.wild.air;
    const fall = &p.impact;
    if (fall.fall != .none) {
        const seconds = @max(0, fall.elapsed + lag);
        const limp = fall.fall == .drop;
        return falling(&park.world.get().map, base, yaw, t, seconds, d.number, scale, limp);
    }
    if (a.stray == .played) {
        // The player's free flight: the span ends where the ground is, so
        // the legs come down and the wings beat hard near it. Climbing
        // beats them too, and the body banks into a turn.
        var bird = takeoff(&park.world.get().map, base, yaw, a.span, t, d.number, scale);
        const effort = std.math.clamp(a.top / 4, 0, 1);
        const beat = @sin(0.9 * t + 1.4 * wingTime(t) + @mod(d.number, 7) + 4.2 * t);
        bird.stroke += (f(beat * 2.2) - bird.stroke) * f(effort);
        bird.pitch -= f(std.math.clamp(a.top * 0.035, -0.3, 0.25));
        bird.roll += f(a.y);
        return bird;
    }
    return takeoff(&park.world.get().map, base, yaw, a.span, t, d.number, scale);
}

fn falling(m: *const park.map.Map, base: Vec, yaw: f32, t: f64, seconds: f64, number: f64, scale: f64, limp: bool) Flight {
    const r = @mod(number, 5) - 2;
    const flap = t + seconds;
    // The simulation lands the animal at its feet. The airborne mesh is
    // centered on the chest. Settle the chest just above its folded legs,
    // allowing a wounded animal to pitch and bank only as space permits.
    const surface = @max(m.water_level, m.roadY(base[0], base[2]));
    const height = (base[1] - surface) / scale;
    const free = smooth(height / 7.5);
    // Near the ground the wings fold back into the walking pose, which
    // the animal keeps once it is down, and the hips rise to standing.
    const open = smooth(height / 3);
    const settle = 1 - open;
    var pitch = if (limp) 1.12 * @sin(seconds * (2.2 + @abs(r) * 0.4)) else 0.5 * (1 - @exp(-4 * seconds));
    // The bill and the trailing feet are each about 5 m from the pivot:
    // pitch only as far as the height over the ground leaves room for.
    const room = (@max(base[1], surface) - surface + hip * scale * settle - 0.4 * scale) / (5 * scale);
    const steepest = std.math.asin(std.math.clamp(room, 0, 1));
    pitch = std.math.clamp(free * pitch + (1 - free) * 0.1, -steepest, steepest);
    const bank = if (limp) @sin(seconds * 1.6) * @as(f64, if (r >= 0) 0.93 else -0.93) else @sin(flap * 9) * 0.12;
    return bankClearance(m, .{
        .kind = .quetzalcoatlus,
        .position = geo.local(.{ base[0], f(@max(base[1], surface)), base[2] }, yaw, .{ 0, f(hip * scale * settle), f(lead_m * scale) }),
        .yaw = yaw,
        .pitch = f(pitch),
        .roll = f(free * bank),
        .scale = f(scale),
        .stroke = if (limp) 0 else f(0.45 + 0.35 * @sin(flap * 5)),
        .open = f(open),
    }, 1 - free, open);
}

fn takeoff(m: *const park.map.Map, base: Vec, yaw: f32, span: f64, t: f64, number: f64, scale: f64) Flight {
    const left = @max(0, span - t);
    const lift = 1 - smooth((t - 1.8) / 3) + 1 - smooth((left - 1.8) / 3);
    const effort = @min(1, lift);
    const beat = @sin(0.9 * t + 1.4 * (wingTime(t) + wingTime(span) - wingTime(left)) + @mod(number, 7));
    // The flight is placed at its pivot, level with the hips, which stand
    // `hip` above the feet. Keep them at standing height at either end of the arc. A
    // downstroke near the ground must shorten without lifting the whole body.
    // The wings open from the folded walking pose over the first second
    // and fold again over the last (one model, Matt, 2026-12-20).
    const ground = 1 - smooth(@min(t, left) / 1.8);
    const open = smooth(@min(t, left) / 1.1);
    const bird = Flight{
        .kind = .quetzalcoatlus,
        .position = geo.local(base, yaw, .{ 0, f(hip * scale * ground), f(lead_m * scale) }),
        .yaw = yaw,
        .pitch = f(open * (-0.25 * (1 - smooth(left / 3.6)) - 0.12 * (1 - smooth(t / 2.4)))),
        .scale = f(scale),
        .stroke = f(beat * (0.18 + 2.02 * effort)),
        .open = f(open),
    };
    const y = @max(m.water_level, m.roadY(base[0], base[2]));
    return bankClearance(m, bird, 1 - smooth(((bird.position[1] - y) / scale - 2) / 4), open);
}

// Bank parallel to the hillside until the full span clears it. Check
// each tip in the rolled frame so a bank on either side clips neither
// the leading nor trailing edge. No simulation or capture state changes.
/// `open` scales only the banking and pitching: the folded animal stands
/// level on its feet, as the walking pose does.
fn bankClearance(m: *const park.map.Map, pose: Flight, near: f64, open: f64) Flight {
    var bird = pose;
    const base = bird.position;
    const yaw = bird.yaw;
    const scale: f64 = bird.scale;
    if (near == 0) return bird;
    const half = bird.halfSpan() * bird.scale;
    const l = geo.local(base, yaw, .{ -half, 0, -bird.scale });
    const r = geo.local(base, yaw, .{ half, 0, -bird.scale });
    const slope = (@max(m.water_level, m.roadY(r[0], r[2])) - @max(m.water_level, m.roadY(l[0], l[2]))) / (2 * half);
    bird.roll += f(open * near * std.math.atan(std.math.clamp(slope, -0.48, 0.48)));
    const rear = geo.local(base, yaw, .{ 0, 0, -2.8 * bird.scale });
    const front = geo.local(base, yaw, .{ 0, 0, 2.8 * bird.scale });
    const grade = (@max(m.water_level, m.roadY(front[0], front[2])) - @max(m.water_level, m.roadY(rear[0], rear[2]))) / (5.6 * scale);
    bird.pitch -= f(open * near * std.math.atan(std.math.clamp(grade, -0.48, 0.48)));
    // The bill and the trailing feet reach 5 m either side of the pivot.
    // Raise whichever end would touch the ground by pitching about it.
    if (open > 0) for (0..3) |_| {
        for ([_]Vec{ .{ 0, -0.68, 4.96 }, .{ 0, -0.79, -4.9 } }, [_]f32{ -1, 1 }) |end, turn| {
            const at = bounds.point(bird.transform(), end);
            const short = @max(m.water_level, m.roadY(at[0], at[2])) + 0.45 * scale - at[1];
            if (short > 0) bird.pitch += turn * f(std.math.asin(std.math.clamp(short / (5 * scale), 0, 1)));
        }
    };
    const body = bird.transform();
    for ([_]f32{ -1, 1 }) |sign| {
        // The rig's wing tip in the gliding pose, from the pivot, a little
        // low for the arc of a half-open wing.
        const tip = bounds.point(body, .{ sign * bird.halfSpan(), -0.5, 0.02 });
        const surface = @max(m.water_level, m.roadY(tip[0], tip[2]));
        // On a pitched approach, lowering the tip also moves it along
        // the slope. Measure that change in clearance in shoulder space.
        const down = geo.sub(tip, body[4..7].*);
        const below = @max(m.water_level, m.roadY(down[0], down[2]));
        const gain = @max(scale * 0.5, body[5] + below - surface);
        bird.stroke = @max(bird.stroke, @min(2.2, f((surface - tip[1]) / gain)));
    }
    return bird;
}

/// A second bird, when present, glides down four seconds after the first.
pub fn scavengers(mesh: *Mesh, models: anytype, budget: *usize, at: Vec, timer: f64, number: f64, perch: Vec, radius: f32, seconds: f64) !void {
    if (timer <= 20 or budget.* == 0) return;
    const since = timer - @import("../game/dinosaurs/animal_carrion.zig").wait(number) + 10;
    if (since <= 0) return;
    const count = 1 + @as(usize, @intFromFloat(@mod(@floor(number / 2), 2)));
    for (0..@min(budget.*, count)) |j| {
        const index: f64 = @floatFromInt(j);
        const down = f(std.math.clamp((since - index * 4) / 10, 0, 1));
        if (down == 0) return;
        const side = f(index * pi + @mod(number, 2 * pi));
        const turn = f(@mod(seconds * 0.5, 2 * pi)) + side;
        const r = 9 - 7.5 * down;
        const flying = down < 1;
        const position = if (flying)
            geo.add(at, .{ down * perch[0] + @cos(turn) * r, 18 + down * (perch[1] - 17.75), down * perch[2] + @sin(turn) * r })
        else
            geo.local(geo.add(at, perch), side, .{ 0, 0, radius });
        const bird = Flight{
            .kind = .vulture,
            .position = position,
            .yaw = if (flying) -turn else side + pi,
            .pitch = if (flying) 0 else -0.9,
            .scale = 1,
            .stroke = f(@sin(seconds * 2.6 + index * 1.7 + number) * 0.32),
        };
        try bird.draw(mesh, models);
        budget.* -= 1;
    }
}

test "a wing rotates at the shoulder, keeping its full reach and intended vertical stroke" {
    var bird = Flight{ .kind = .quetzalcoatlus, .position = @splat(0), .yaw = 0, .pitch = 0, .scale = 1, .stroke = 0 };
    for ([_]f32{ -2.2, 0.18, 2.2 }) |height| {
        bird.stroke = height;
        const bones = bird.joints();
        for ([_]f32{ -1, 1 }, 1..) |side, i| {
            const root: Vec = .{ 0.7 * side, 0, 0 };
            const tip = bounds.point(bones[i], .{ 5 * side, 0, 0 });
            const reach = geo.sub(tip, root);
            try std.testing.expectApproxEqAbs(height, tip[1], 1e-5);
            try std.testing.expectApproxEqAbs(@as(f32, 4.3), @sqrt(geo.dot(reach, reach)), 1e-5);
        }
    }
}

/// The Quetzalcoatlus rig as the game loads it, for the clearance tests.
const Flyer = struct {
    model: data.Model,
    rig: @import("animation/dino_rig.zig").Rig,
    legs: [12]u16,

    fn load(a: std.mem.Allocator) !Flyer {
        const bytes = try std.Io.Dir.cwd().readFileAlloc(std.testing.io, "assets/models/pterosaur.glb", a, .limited(16 * 1024 * 1024));
        var model = try @import("../core/assets/glb.zig").parse(a, bytes);
        const rig = try @import("animation/dino_rig.zig").Rig.init(a, &model, "pterosaur");
        var legs: [12]u16 = undefined;
        for (rig.legs, 0..) |leg, k| legs[3 * k ..][0..3].* = .{ leg.thigh, leg.shin, leg.foot };
        return .{ .model = model, .rig = rig, .legs = legs };
    }

    /// The lowest point of the drawn bird over the ground. While the wings
    /// fold on the ground (`open` < 1) the feet stand on it and are left
    /// out. Below half open it stands as the walking animal does (feet
    /// level, folded wings at the ground) and is not measured.
    fn lowest(self: *const Flyer, m: *const park.map.Map, bird: Flight) f64 {
        if (bird.open < 0.5) return 100;
        var palette: [data.max_bones]Mat = undefined;
        const skin = palette[0..self.rig.bones.len];
        self.rig.fly(bird.stroke, bird.open, skin);
        const world = self.rig.flightWorld(bird.transform(), Flight.lead);
        var result: f64 = 100;
        for (self.model.vertices) |v| {
            var point: Vec = @splat(0);
            var leg: f32 = 0;
            for (v.joints, v.weights) |j, w| {
                point = geo.add(point, geo.mul(bounds.point(skin[j], v.position), w));
                if (std.mem.indexOfScalar(u16, &self.legs, j) != null) leg += w;
            }
            if (bird.open < 1 and leg > 0.5) continue;
            const at = bounds.point(world, point);
            result = @min(result, at[1] - m.roadY(at[0], at[2]));
        }
        return result;
    }
};

test "the Quetzalcoatlus clears both banks and keeps a steady body through launch and landing" {
    const t = std.testing;
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const flyer = try Flyer.load(arena.allocator());
    var m: park.map.Map = undefined;
    m.init();
    defer m.deinit();
    m.water_level = -32;
    var minimum: f64 = 100;
    for ([_]f32{ 0, -14.4, 14.4 }) |h| {
        m.field = .{ .n = 1, .cell = 64, .heights = &.{ -h, h, -h, h } };
        for ([_]f32{ 0, 0.78, -1.57 }) |yaw| {
            for ([_]f64{ 0.4, 1.1 }) |scale| {
                for ([_]f64{ 1, 3, 5 }) |number| {
                    var last: ?Flight = null;
                    for (0..181) |frame| {
                        const seconds = @as(f64, @floatFromInt(frame)) / 20;
                        const altitude = 22 * smooth(seconds / 4.8) * smooth((9 - seconds) / 4.8);
                        const bird = takeoff(&m, .{ 32, f(altitude), 32 }, yaw, 9, seconds, number, scale);
                        try t.expect(@abs(bird.stroke) <= 2.201);
                        if (last) |previous| {
                            try t.expect(@abs(bird.stroke - previous.stroke) < 0.29);
                            if (seconds < 1.8) try t.expect(bird.position[1] >= previous.position[1]);
                            if (seconds > 7.2) try t.expect(bird.position[1] <= previous.position[1]);
                        }
                        last = bird;
                        if (frame % 5 != 0 or altitude > 6 * scale) continue;
                        minimum = @min(minimum, flyer.lowest(&m, bird));
                    }
                }
            }
        }
    }
    std.debug.print("PTEROSAUR wing and body clearance {d:.2} cm\n", .{minimum * 100});
    try t.expect(minimum >= 0);
}

test "interrupted flight clears the beak and both wings during a limp drop and a struggling dive" {
    const t = std.testing;
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const flyer = try Flyer.load(arena.allocator());
    var m: park.map.Map = undefined;
    m.init();
    defer m.deinit();
    m.water_level = -32;
    var minimum: f64 = 100;
    var frames: usize = 0;
    var buried: usize = 0;
    for ([_]f32{ 0, -14.4, 14.4 }) |h| {
        m.field = .{ .n = 1, .cell = 64, .heights = &.{ -h, h, -h, h } };
        for ([_]f32{ 0, 0.78, -1.57 }) |yaw| {
            for ([_]f64{ 0.4, 1.1 }) |scale| {
                for ([_]bool{ true, false }) |limp| {
                    for ([_]f64{ 1, 12, 24 }) |number| {
                        for (0..36) |step| {
                            const before = @as(f64, @floatFromInt(step)) / 30;
                            const seconds = (if (number == 12) @as(f64, 0.91) else 2.9) - before;
                            if (seconds < 0) continue;
                            const speed: f64 = if (number == 12) 8 else 19;
                            const altitude = before * (speed - 4.9 * before);
                            if (altitude > 7 * scale) continue;
                            const base = Vec{ 32, f(altitude), 32 };
                            const lowest = flyer.lowest(&m, falling(&m, base, yaw, 1.3, seconds, number, scale, limp));
                            frames += 1;
                            if (lowest < 0) buried += 1;
                            minimum = @min(minimum, lowest);
                        }
                    }
                }
            }
        }
    }
    std.debug.print("PTEROSAUR clipped {d}/{d} interrupted approaches, minimum {d:.2} cm\n", .{ buried, frames, minimum * 100 });
    try t.expectEqual(0, buried);
}
