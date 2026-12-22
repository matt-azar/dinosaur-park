//! Draw from the simulation's previous and current poses, without advancing
//! any clocks or random streams. Local +Z is the animal's nose.
const std = @import("std");
const park = @import("park");
const geo = @import("rendering/mesh.zig");
const Mesh = geo.Mesh;
const Vec = geo.Vec;
const tint = geo.tint;
const sp = park.spatial;
const g = park.guests;
const Entity = @import("../game/simulation/entities.zig").Entity;
const Duty = @import("../game/staff/operation_records.zig").Duty;
const occupants = @import("occupants.zig");
const tick = @import("../integration/clock.zig").TICK;
const pi = std.math.pi;
const Swim = @import("animation/dino_motion.zig").Swim;
const sides = [_]f32{ -1, 1 };
const cream = 0xe9dcc0;
const horn = 0xd9c9a4;
const ink = 0x2b231d;
const teal = 0x1e4a48;
const ochre = 0xc68a2e;

fn hidden(s: *const @import("../game/simulation/simulation.zig").Simulation, h: @import("../game/simulation/entities.zig").Handle) bool {
    const st = &s.scenario;
    const played = @import("../game/player/played_animal.zig");
    if (played.isDinosaur(s, h) and played.first(s)) return true;
    return st.subject != null and st.subject.?.eql(h) and st.id == .stray and st.status == .won;
}
fn hiddenStock(s: *const @import("../game/simulation/simulation.zig").Simulation, number: u32) bool {
    const played = @import("../game/player/played_animal.zig");
    return played.isStock(s, number) and played.first(s);
}

fn f(x: f64) f32 {
    return @floatCast(x);
}

fn mix(a: f32, b: f32, t: f32) f32 {
    return a + (b - a) * t;
}

fn unit(x: f32) f32 {
    return std.math.clamp(x, 0, 1);
}

const Pose = struct {
    mesh: *Mesh,
    base: Vec,
    yaw: f32,
    scale: f32 = 1,

    fn at(p: Pose, v: Vec) Vec {
        return geo.local(p.base, p.yaw, geo.mul(v, p.scale));
    }

    fn limb(p: Pose, a: Vec, b: Vec, ra: f32, rb: f32, n: usize, color: u32) !void {
        try p.mesh.tube(p.at(a), p.at(b), ra * p.scale, rb * p.scale, n, color);
    }

    fn oval(p: Pose, at_local: Vec, size: Vec, n: usize, rings: usize, color: u32) !void {
        try p.mesh.ellipsoid(p.at(at_local), geo.mul(size, p.scale), p.yaw, n, rings, color);
    }

    fn box(p: Pose, at_local: Vec, size: Vec, color: u32) !void {
        try p.mesh.box(p.at(at_local), geo.mul(size, p.scale), p.yaw, color);
    }

    fn tri(p: Pose, a: Vec, b: Vec, c: Vec, color: u32) !void {
        try p.mesh.tri(p.at(a), p.at(b), p.at(c), color);
    }

    // Limit the reach of a foot at a ledge. A wide animal's feet can be on
    // different triangles of terrain even when the hips are over level ground.
    fn ground(p: Pose, x: f32, z: f32) f32 {
        const m = &park.world.get().map;
        if (!m.hasHeights()) return 0;
        const foot = p.at(.{ x, 0, z });
        return std.math.clamp((f(m.groundY(foot[0], foot[2])) - p.base[1]) / p.scale, -0.27, 0.27);
    }
};

const Frame = struct {
    alpha: f64,
    seconds: f64,

    fn place(t: Frame, x: f64, y: f64, z: f64, px: f64, py: f64, pz: f64) Vec {
        return geo.between(.{ px, py, pz }, .{ x, y, z }, t.alpha);
    }

    fn animal(t: Frame, mesh: *Mesh, a: anytype, base: Vec, scale: f32) Pose {
        return .{
            .mesh = mesh,
            .base = base,
            .yaw = f(g.lerpAngle(a.pheading, a.heading, t.alpha)),
            .scale = scale,
        };
    }

    fn phase(t: Frame, rate: f64, id: f64) f32 {
        return f(@mod(t.seconds * rate + id * 2.39996, 2 * pi));
    }
};

// The unscaled measurements in Growth survive growth and the collision
// system's cap on sideways reach. Each model has a distinct joint-to-nose
// endpoint (`body[3]` in the exported profiles).
const Form = enum {
    hadrosaur,
    raptor,
    thescelosaur,
    crocodilian,
    stegosaur,
    theropod,
    ankylosaur,
    ceratopsian,
    pterosaur,
    sauropod,
    spinosaur,
    tyrannosaur,

    fn of(nose: f64, predator: bool) Form {
        for (&noses.values, 0..) |known, i| {
            if (@abs(nose - known) < 0.005) return @fromBackingInt(@as(u4, @intCast(i)));
        }
        return if (predator) .theropod else .hadrosaur;
    }

    const noses = blk: {
        const profiles = @import("content").rules.profiles;
        var table: std.EnumArray(Form, f64) = .initUndefined();
        if (profiles.len != std.enums.values(Form).len) @compileError("one drawn form per dinosaur profile");
        for (profiles, 0..) |pr, i| {
            for (profiles[0..i]) |prior| if (prior.body[3] == pr.body[3]) @compileError("two dinosaurs with one nose length");
            table.set(@field(Form, pr.model), pr.body[3]);
        }
        break :blk table;
    };

    fn biped(form: Form) bool {
        return switch (form) {
            .theropod, .tyrannosaur, .raptor, .thescelosaur, .spinosaur => true,
            else => false,
        };
    }

    // Width, depth and head carriage in hip heights. Use the actual body
    // lengths and joint locations from the moving row along the other axis.
    fn shape(form: Form) Shape {
        return switch (form) {
            .hadrosaur => .{ .hide = 0x81734e, .width = 0.32, .depth = 0.40, .head = 1.22 },
            .raptor => .{ .hide = 0x596670, .width = 0.24, .depth = 0.26, .head = 1.18 },
            .thescelosaur => .{ .hide = 0x937447, .width = 0.25, .depth = 0.30, .head = 1.13 },
            .crocodilian => .{ .hide = 0x50604b, .width = 0.91, .depth = 0.62, .head = 0.82 },
            .stegosaur => .{ .hide = 0x68715a, .width = 0.40, .depth = 0.45, .head = 0.63 },
            .theropod => .{ .hide = 0x956145, .width = 0.29, .depth = 0.33, .head = 1.30 },
            .ankylosaur => .{ .hide = 0x82604a, .width = 0.65, .depth = 0.50, .head = 0.72 },
            .ceratopsian => .{ .hide = 0x70685b, .width = 0.44, .depth = 0.45, .head = 0.93 },
            .pterosaur => .{ .hide = 0x736659, .width = 0.24, .depth = 0.29, .head = 1.74 },
            .sauropod => .{ .hide = 0x617269, .width = 0.46, .depth = 0.54, .head = 3.12 },
            .spinosaur => .{ .hide = 0x536b65, .width = 0.36, .depth = 0.40, .head = 1.24 },
            .tyrannosaur => .{ .hide = 0x7d5941, .width = 0.33, .depth = 0.37, .head = 1.32 },
        };
    }
};

const Shape = struct { hide: u32, width: f32, depth: f32, head: f32 };

// An octagonal section of the animal, from back to front. Adjacent
// sections share vertices across the hips, shoulders and moving joints.
const Rib = struct {
    center: Vec,
    rx: f32,
    ry: f32,
    yaw: f32 = 0,

    fn make(z: f32, y: f32, rx: f32, ry: f32) Rib {
        return .{ .center = .{ 0, y, z }, .rx = rx, .ry = ry };
    }

    fn bend(r: Rib, joint: f32, yaw: f32) Rib {
        var b = r;
        b.center = geo.local(.{ 0, 0, joint }, yaw, .{ 0, r.center[1], r.center[2] - joint });
        b.yaw = yaw;
        return b;
    }

    fn ring(r: Rib, p: Pose) [8]Vec {
        const s = [_]f32{ 0, 0.7071, 1, 0.7071, 0, -0.7071, -1, -0.7071 };
        var pts: [8]Vec = undefined;
        for (&pts, 0..) |*pt, i| {
            pt.* = p.at(geo.local(r.center, r.yaw, .{ s[i] * r.rx, s[(i + 2) % 8] * r.ry, 0 }));
        }
        return pts;
    }
};

fn hide(p: Pose, ribs: []const Rib, color: u32) !void {
    var a = ribs[0].ring(p);
    for (ribs[1..], 1..) |rib, section| {
        const b = rib.ring(p);
        const bar = section % 3 == 1;
        const spine = tint(color, if (bar) 0.68 else 0.91);
        const flank = tint(color, if (bar) 0.93 else 1.10);
        for (0..8) |i| {
            const j = (i + 1) % 8;
            const paint = switch (i) {
                0, 7 => spine,
                1, 6 => flank,
                2, 5 => tint(color, 1.22),
                else => 0xc6b48d,
            };
            if (ribs[section - 1].rx == 0) {
                try p.mesh.tri(a[i], b[i], b[j], paint);
            } else if (rib.rx == 0) {
                try p.mesh.tri(a[i], b[i], a[j], paint);
            } else try p.mesh.quad(a[i], b[i], b[j], a[j], paint);
        }
        a = b;
    }
}

fn leg(p: Pose, form: Form, body: Shape, side: f32, front: bool, z: f32, y: f32, phase: f32, stride: f32, swim: Swim) !void {
    const direction: f32 = if (front) -1 else 1;
    const swing = @sin(phase) * stride;
    const lift = @max(0, @cos(phase)) * stride * 0.38;
    const foot_x = body.width * side * (if (form == .crocodilian) @as(f32, 1.5) else 0.83);
    const k = f(swim.weight);
    const cycle = f(@mod(swim.phase, 2 * pi)) + (if (front) @as(f32, 2.4) else 0);
    const pull = side * @sin(cycle) * (0.08 + 0.12 * f(swim.drive));
    const tuck = 0.58 + 0.13 * side * @cos(cycle);
    const ankle = mix(if (k == 1) 0 else p.ground(foot_x, z + swing) + lift + 0.07, y - 1 + tuck, k);
    const hip: Vec = .{ foot_x * 0.76, y, z };
    const knee: Vec = .{ foot_x, mix(y * 0.62 + lift, y - 0.18, k), z + 0.14 * direction + mix(swing * 0.46, -0.19 + pull * 0.5, k) };
    const hock: Vec = .{ foot_x, mix(ankle, y, 0.23), z - direction * 0.1 + mix(swing * 0.83, -0.48 + pull, k) };
    const toe: Vec = .{ foot_x, ankle, z + mix(swing, -0.67 + pull, k) };
    const r = std.math.clamp(body.width * 0.48, 0.10, 0.22);
    const paint = tint(body.hide, if (side < 0) 0.90 else 1);
    try p.limb(hip, knee, r * 1.12, r * 0.74, 6, paint);
    try p.limb(knee, hock, r * 0.74, r * 0.44, 5, tint(paint, 0.92));
    try p.limb(hock, toe, r * 0.44, r * 0.53, 5, tint(paint, 0.84));
    try p.oval(geo.add(toe, .{ 0, 0, 0.05 }), .{ r * 1.62, 0.16, r * 2.2 }, 6, 3, tint(paint, 0.73));
    if (form.biped()) {
        for ([_]f32{ -1, 0, 1 }) |i| {
            try p.limb(geo.add(toe, .{ i * 0.04, 0, 0.085 }), geo.add(toe, .{ i * 0.13, -0.03, 0.30 - @abs(i) * 0.055 }), 0.045, 0, 4, 0x564437);
        }
    }
}

fn dorsal(p: Pose, form: Form, body: Shape, height: f32, front: f32, back: f32, tip: Rib) !void {
    const crest = height + body.depth;
    switch (form) {
        .stegosaur, .spinosaur => {
            const sail = form == .spinosaur;
            for (0..12) |i| {
                const t = @as(f32, @floatFromInt(i)) / 11;
                const z = mix(-back, front, t);
                const arch = @sin(t * pi);
                const y = crest - (1 - arch) * body.depth * 0.66;
                const h = (0.13 + arch * 0.47) * (if (sail) @as(f32, 1.43) else 1);
                const w = (back + front) / 12;
                const x: f32 = if (sail) 0 else if (i % 2 == 0) 0.065 else -0.065;
                const base: Vec = .{ x, y - 0.21, z };
                const top: Vec = .{ x * 1.6, y + h, z - w * 0.5 };
                const a: Vec = .{ x, y + h * 0.52, z - w * 0.96 };
                const b: Vec = .{ x, y + h * 0.51, z + w * 0.49 };
                try p.tri(base, a, top, 0x8f4f3c);
                try p.tri(base, top, b, 0xb67447);
                if (sail) {
                    try p.tri(a, top, .{ 0, y + h * 0.94, z - 1.6 * w }, 0x955840);
                } else {
                    try p.limb(base, top, 0.056, 0.009, 4, 0xc18750);
                }
            }
            if (!sail) {
                for (sides) |s| for ([_]f32{ 0.19, 0.43 }) |z| {
                    const from = geo.local(tip.center, tip.yaw, .{ 0, 0.04, z });
                    try p.limb(from, geo.add(from, .{ s * 0.34, 0.17, -0.17 }), 0.068, 0, 5, horn);
                };
            }
        },
        .ankylosaur, .crocodilian => {
            for (0..7) |i| {
                const t = (@as(f32, @floatFromInt(i)) + 1) / 8;
                const z = mix(-back, front, t);
                const y = crest - (1 - @sin(t * pi)) * 0.33;
                for (sides) |s| {
                    try p.oval(.{ s * body.width * 0.42, y - 0.08, z }, .{ 0.36, 0.26, 0.37 }, 5, 2, tint(body.hide, 0.73));
                    if (form == .ankylosaur) try p.limb(.{ s * 0.48, height + 0.05, z }, .{ s * 0.86, height + 0.16, z - 0.08 }, 0.11, 0, 5, 0xb6a27f);
                }
            }
            if (form == .ankylosaur) try p.oval(tip.center, .{ 0.55, 0.32, 0.54 }, 7, 4, 0x695744);
        },
        else => {},
    }
}

/// A return route can store the water surface as a navigation height,
/// even for swimmers. Keep a swimmer's actual depth when recorded.
/// The follow camera and the skeleton share this drawing position.
pub fn dinosaurPosition(d: anytype, nose: f64, alpha: f64) Vec {
    const base = geo.between(.{ d.px, d.py, d.pz }, .{ d.x, d.y, d.z }, alpha);
    const map = &park.world.get().map;
    if (d.has(park.spatial.DEAD)) return .{ base[0], @floatCast(park.animals.afloatDead(base[0], base[1], base[2], 0.75 * d.girth)), base[2] };
    if (d.state != park.animals.DS.DS_RETURN_BANK) return base;
    const form = Form.of(nose, false);
    // Resolve each endpoint before interpolation at a switch between a
    // navigation height and a recorded depth, avoiding a one-frame jump.
    if ((form == .crocodilian or form == .spinosaur) and (d.py == map.waterY(d.x, d.z)) != (d.y == map.waterY(d.x, d.z))) {
        const from = wade(map, .{ f(d.px), f(d.py), f(d.pz) }, d.girth, form);
        const to = wade(map, .{ f(d.x), f(d.y), f(d.z) }, d.girth, form);
        return geo.between(.{ d.px, from[1], d.pz }, .{ d.x, to[1], d.z }, alpha);
    }
    return wade(map, base, d.girth, form);
}

fn wade(map: *const park.map.Map, base: Vec, girth: f64, form: Form) Vec {
    if ((form == .crocodilian or form == .spinosaur) and base[1] != f(map.waterY(base[0], base[2]))) return base;
    // The simulation stores 55% of hip height as girth.
    const lowest = map.waterY(base[0], base[2]) - girth * (0.8 / 0.55);
    const y = @max(map.roadY(base[0], base[2]), lowest);
    return .{ base[0], f(y), base[2] };
}

test "a returning animal wades over the bed, floats in deep water and keeps recorded swimming depth" {
    const t = std.testing;
    var map: park.map.Map = undefined;
    map.init();
    defer map.deinit();
    map.field = .{ .n = 1, .cell = 8, .heights = &.{ -3, 1, -3, 1 } };
    const shallow: Vec = .{ 5, 0, 4 };
    try t.expectEqual(Vec{ 5, -0.5, 4 }, wade(&map, shallow, 1.1, .sauropod));
    try t.expectEqual(Vec{ 1, -1.6, 4 }, wade(&map, .{ 1, 0, 4 }, 1.1, .sauropod));
    try t.expectEqual(Vec{ 7, 0.5, 4 }, wade(&map, .{ 7, 0, 4 }, 1.1, .sauropod));
    for ([_]Form{ .spinosaur, .crocodilian }) |form| {
        try t.expectEqual(Vec{ 5, -0.5, 4 }, wade(&map, shallow, 1.1, form));
        const swimming: Vec = .{ 1, -1.25, 4 };
        try t.expectEqual(swimming, wade(&map, swimming, 1.1, form));
    }
}

fn dinosaur(pose: Pose, frame: Frame, d: *const park.animals.Dino, nose: f64, white: bool, submerged: f64) !void {
    if (d.has(sp.GONE)) return;
    const form = Form.of(nose, d.has(sp.CARNIVORE));
    var shape = form.shape();
    const color = if (white) @as(u32, 0xe5e4da) else tint(shape.hide, 0.94 + 0.04 * f(@mod(d.number, 5)));
    shape.hide = color;
    // Dinosaur._resize sets girth to 55% of the rig's hip height.
    const hip = std.math.clamp(f(d.girth) / 0.55, 0.25, if (white) @as(f32, 9) else 6) * (if (form == .crocodilian) @as(f32, 0.54) else 1);
    var p = pose;
    p.scale = hip;
    const down = d.has(sp.DEAD | sp.ASLEEP | sp.DOZING | sp.CARRIED);
    const eating = d.state == park.animals.DS.DS_EAT or d.state == 20 or d.state == 5; // DRINK
    const moving = if (down) 0 else unit(f(@abs(d.speed) / @max(0.5, d.walk)));
    const phase = if (down) 0 else frame.phase(4.6 * @sqrt(2 / @as(f64, hip)), d.number);
    const idle = if (d.has(sp.DEAD)) 0 else frame.phase(1.52, d.number);
    const swim = if (submerged > 0 and !down) Swim.init(submerged / @max(0.1, d.girth / 0.55), d.speed, frame.seconds, d.number, form.biped(), form == .crocodilian or form == .spinosaur) else Swim{};
    const k = f(swim.weight);
    const stride = moving * 0.24 * (1 - k);
    const trim = if (form == .crocodilian) @max(1.0, f(submerged) / hip - 0.13) else 1 - f(swim.sink);
    const center = if (down) shape.depth else mix(1 + 0.016 * @sin(idle) - 0.025 * moving * @cos(2 * phase), trim, k);
    p.base = geo.local(p.base, p.yaw, .{ f(swim.sway) * k * hip, 0, 0 });
    p.yaw += f(swim.yaw) * k;
    const shoulder_rise: f32 = if (form == .sauropod) 1.22 else if (form == .stegosaur) 0.81 else 0.98;
    const shoulder = center * shoulder_rise;
    const width = shape.width;
    const depth = shape.depth;
    const neck = @max(0.44, f(d.neck_at) / hip);
    const tail = @max(0.15, f(d.tail_at) / hip);
    const back = @max(tail + 0.18, f(d.tail_back) / hip);
    const front = @max(neck + 0.50, f(d.head_front) / hip);
    const long = form == .sauropod;
    const reach = if (long and !eating) mix(neck, front, 0.74) else front;
    const beak = form == .pterosaur;
    const head_len = @min((reach - neck) * 0.69, switch (form) {
        .sauropod, .stegosaur => @as(f32, 0.33),
        .ceratopsian => 0.84,
        .crocodilian => 1.85,
        .pterosaur, .spinosaur => 0.94,
        else => 0.55,
    });
    const jaw: f32 = switch (form) {
        .sauropod, .stegosaur => 0.095,
        .ceratopsian, .ankylosaur, .crocodilian => 0.25,
        .tyrannosaur => 0.19,
        else => 0.135,
    };
    const head_y = if (down) jaw + 0.05 else if (eating) jaw + 0.13 + @sin(idle * 2) * 0.044 else mix(shape.head + @sin(idle) * 0.035, if (form == .crocodilian) center + 0.17 else @max(f(submerged) / hip + 0.14, shape.head - 0.18), k);
    const head_z = reach - head_len * 0.72;
    const head_yaw = f(d.neck_bend) + 0.039 * @sin(idle) - f(swim.yaw) * k;
    const tail_yaw = f(d.tail_bend) + (0.04 + 0.06 * moving) * @sin(phase - 0.6);
    const tail_y = if (down) 0.11 else center * (if (form.biped()) @as(f32, 1.02) else 0.54);
    const point = Rib.make(-back, tail_y, 0, 0).bend(-tail, tail_yaw);
    const snout = if (beak) 0.025 else jaw * 0.61;
    const neck_radius = @min(width * 0.65, 0.22);
    var ribs = [_]Rib{
        point,
        Rib.make(-mix(tail, back, 0.77), mix(center, tail_y, 0.87), width * 0.13, depth * 0.17).bend(-tail, tail_yaw),
        Rib.make(-mix(tail, back, 0.48), mix(center, tail_y, 0.54), width * 0.29, depth * 0.27).bend(-tail, tail_yaw),
        Rib.make(-mix(tail, back, 0.22), mix(center, tail_y, 0.25), width * 0.40, depth * 0.43).bend(-tail, tail_yaw),
        Rib.make(-tail, center, width * 0.60, depth * 0.65),
        Rib.make(-tail * 0.53, center, width * 0.91, depth * 0.92),
        Rib.make(0, center, width, depth),
        Rib.make(neck * 0.46, center * 0.46 + shoulder * 0.54, width * 0.99, depth * 1.04),
        Rib.make(neck * 0.85, shoulder, width * 0.87, depth * 0.90),
        Rib.make(neck, shoulder, width * 0.68, depth * 0.66),
        Rib.make(mix(neck, head_z, 0.34), mix(shoulder, head_y, 0.27), neck_radius, neck_radius * 1.32).bend(neck, head_yaw),
        Rib.make(mix(neck, head_z, 0.72), mix(shoulder, head_y, 0.82), neck_radius * 0.71, neck_radius).bend(neck, head_yaw),
        Rib.make(head_z, head_y, jaw, jaw).bend(neck, head_yaw),
        Rib.make(reach - head_len * 0.45, head_y - 0.015, jaw * 0.91, jaw * 0.94).bend(neck, head_yaw),
        Rib.make(reach - head_len * 0.11, head_y - jaw * 0.26, snout, snout * 0.96).bend(neck, head_yaw),
        Rib.make(reach, head_y - jaw * 0.3, 0, 0).bend(neck, head_yaw),
    };
    if (k > 0) {
        // Follow the same four joints as the skinned model. Bend each
        // segment around its predecessor to keep its length in a turn.
        var turn: f32 = 0;
        var prev = ribs[4].center;
        var at = -tail;
        for (swim.tail, 0..) |angle, i| {
            const rib = &ribs[3 - i];
            turn += f(angle);
            const len = at - rib.center[2];
            at = rib.center[2];
            const next = geo.local(prev, turn, .{ 0, 0, -len });
            rib.center[0] = mix(rib.center[0], next[0], k);
            rib.center[1] = mix(rib.center[1], center - 0.1, k);
            rib.center[2] = mix(rib.center[2], next[2], k);
            rib.yaw = mix(rib.yaw, turn, k);
            prev = next;
        }
    }
    try hide(p, &ribs, color);
    try dorsal(p, form, shape, center, neck, tail, ribs[0]);

    const skull = Pose{ .mesh = p.mesh, .base = p.at(ribs[12].center), .yaw = p.yaw + head_yaw, .scale = hip };
    for (sides) |s| {
        const eye: Vec = .{ s * jaw * 0.96, jaw * 0.22, head_len * 0.09 };
        try skull.oval(eye, .{ 0.044, 0.059, 0.065 }, 5, 2, ochre);
        try skull.oval(geo.add(eye, .{ s * 0.019, 0, 0 }), .{ 0.019, 0.042, 0.033 }, 5, 2, ink);
        try skull.limb(.{ s * jaw * 0.92, -jaw * 0.28, 0.02 }, .{ s * snout, -jaw * 0.43, head_len * 0.58 }, 0.011, 0.004, 3, ink);
        if (form == .ceratopsian) {
            try skull.limb(.{ s * 0.14, 0.11, 0.08 }, .{ s * 0.23, 0.46, 0.59 }, 0.079, 0, 7, horn);
        }
        if (down) continue;
        const offset = phase + (if (s < 0) @as(f32, pi) else 0);
        try leg(p, form, shape, s, false, -tail * 0.31, center, offset, stride, swim);
        if (form.biped()) {
            const short: f32 = if (form == .tyrannosaur) 0.6 else 1;
            const elbow: Vec = .{ s * width, shoulder - 0.32 * short, neck * 0.78 };
            const wrist: Vec = .{ s * width, shoulder - 0.38 * short, neck + 0.14 * short };
            try p.limb(.{ s * width * 0.66, shoulder, neck * 0.84 }, elbow, 0.076 * short, 0.046 * short, 5, color);
            try p.limb(elbow, wrist, 0.049 * short, 0.032 * short, 5, tint(color, 0.9));
            try p.limb(wrist, geo.add(wrist, .{ 0, -0.12 * short, 0.025 }), 0.037 * short, 0, 4, 0x695649);
            if (form == .raptor) try p.tri(elbow, wrist, geo.add(elbow, .{ s * 0.18, -0.24, -0.27 }), 0xad8350);
        } else {
            try leg(p, form, shape, s, true, neck * 0.77, shoulder, offset + pi * 0.81, stride * 0.9, swim);
        }
        if (beak) {
            const wrist: Vec = .{ s * 0.56, shoulder * 0.86, neck * 0.78 };
            const tip: Vec = .{ s * 0.42, center * 1.51, -0.93 };
            const joint: Vec = .{ s * 0.13, shoulder, neck * 0.59 };
            try p.limb(joint, wrist, 0.093, 0.069, 5, 0x8a5e45);
            try p.limb(wrist, tip, 0.074, 0.016, 5, color);
            try p.tri(wrist, tip, .{ s * 0.18, 0.62, -0.13 }, 0xb97a5b);
            try p.tri(wrist, joint, .{ s * 0.18, 0.62, -0.13 }, 0x885744);
        }
    }
    switch (form) {
        .ceratopsian => {
            try skull.oval(.{ 0, 0.20, -0.18 }, .{ 0.99, 0.85, 0.23 }, 10, 5, 0x905b42);
            try skull.oval(.{ 0, 0.21, -0.14 }, .{ 0.82, 0.71, 0.24 }, 10, 4, 0x755645);
            try skull.limb(.{ 0, 0.02, 0.41 }, .{ 0, 0.27, 0.56 }, 0.073, 0, 6, horn);
        },
        .hadrosaur, .pterosaur => try skull.limb(.{ 0, 0.055, 0.06 }, .{ 0, 0.27, if (beak) -0.49 else -0.24 }, 0.097, 0.014, 6, 0xad6748),
        else => {},
    }
}

// Only played stock can enter open water. Keep the ground animation
// at the edge and blend into a paddle over the 0.4 m flotation depth.
/// `held`: in a Deinosuchus's jaws, the only way one the AI keeps gets there.
pub fn stockSwim(a: *const park.animals.Stock, at: Vec, held: bool) f32 {
    const sf = park.animals.SF;
    if ((!a.has(sf.SF_CONTROLLED) and !held) or a.has(sf.SF_DEAD | sf.SF_GONE)) return 0;
    const m = &park.world.get().map;
    const cell = m.cellOf(at[0], at[2]);
    if (!m.inBounds(cell.x, cell.z) or !m.isWater(cell.x, cell.z) or m.isBridge(cell.x, cell.z)) return 0;
    const t = unit((f(m.waterY(at[0], at[2])) - at[1] - 0.08) / 0.30);
    return t * t * (3 - 2 * t);
}

test "a controlled pig paddles at swimming depth and lands before the dry bank" {
    const t = std.testing;
    const m = &park.world.get().map;
    defer park.world.shutdown();
    const empty: [4]u8 = @splat(0);
    const wet: [4]u8 = @splat(1);
    const heights: [4]f32 = @splat(0);
    try t.expect(m.setCells(2, &wet, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &heights));
    m.water_level = 0;
    var a = park.animals.defaultStock();
    const at: Vec = .{ 0.5, -0.4, 0.5 };
    try t.expectEqual(0, stockSwim(&a, at, false));
    a.put(park.animals.SF.SF_CONTROLLED, true);
    try t.expectEqual(1, stockSwim(&a, at, false));
    try t.expectApproxEqAbs(0.5, stockSwim(&a, .{ 0.5, -0.23, 0.5 }, false), 1e-5);
    try t.expectEqual(0, stockSwim(&a, .{ 0.5, 0, 0.5 }, false));
    a.put(park.animals.SF.SF_DEAD, true);
    try t.expectEqual(0, stockSwim(&a, at, false));
    a.put(park.animals.SF.SF_DEAD, false);
    m.bridge[0] = park.map.BRIDGE_FOOT;
    try t.expectEqual(0, stockSwim(&a, at, false));
}

fn livestock(mesh: *Mesh, frame: Frame, a: *const park.animals.Stock, young: f64) !void {
    const sf = park.animals.SF;
    if (a.has(sf.SF_GONE)) return;
    const goat = a.kind == sp.GOAT;
    const resting = a.has(sf.SF_DEAD) or a.state == park.animals.ST.ST_REST;
    const base = frame.place(a.x, a.y, a.z, a.px, a.py, a.pz);
    const p = frame.animal(mesh, a, base, mix(std.math.clamp(f(young), 0.25, 1), 1, unit(f(a.growth))));
    const low = resting or a.has(sf.SF_HEAD_DOWN);
    const color: u32 = if (goat) (if (@mod(a.number, 3) == 1) 0x9b7955 else 0xd2c098) else 0x925f4d;
    const swim = stockSwim(a, base, false);
    const beat = frame.phase(6.48, a.number) + f(a.phase) * pi;
    const y = mix(if (resting) 0.22 else if (goat) 0.58 else 0.41, 0.39 + 0.018 * @cos(beat * 2), swim);
    const h = mix(if (low) 0.23 else if (goat) 0.84 else 0.43, 0.59, swim);
    const z: f32 = if (goat) 0.51 else 0.57;
    try p.oval(.{ 0, y, 0 }, if (goat) .{ 0.34, 0.41, 0.84 } else .{ 0.53, 0.56, 1.1 }, 7, 4, color);
    try p.limb(.{ 0, y, 0.27 }, .{ 0, h, z }, 0.16, 0.11, 5, color);
    try p.oval(.{ 0, h, z }, .{ 0.27, 0.29, 0.34 }, 6, 3, tint(color, 0.91));
    try p.limb(.{ 0, h, z + 0.05 }, .{ 0, h - 0.08, z + 0.23 }, 0.103, 0.076, 5, if (goat) 0x695449 else 0xbb8272);
    try p.limb(.{ 0, y + 0.06, -0.35 }, .{ 0, y + 0.19, -0.54 }, 0.052, 0.014, 4, color);
    for (sides) |s| {
        try p.limb(.{ 0.07 * s, h + 0.07, z }, .{ s * 0.21, h + 0.16, z - 0.055 }, 0.058, 0, 4, color);
        if (goat) try p.limb(.{ s * 0.06, h + 0.09, z }, .{ 0.12 * s, h + 0.29, z - 0.18 }, 0.043, 0, 4, 0x605243);
        if (resting) continue;
        for (sides) |end| {
            const angle = f(a.phase) * 2 * pi + (if (s == end) @as(f32, pi) else 0);
            const pace = unit(f(@abs(a.speed)));
            const stroke = beat + (if (s == end) @as(f32, pi) else 0) + 0.45 * end;
            const lift = mix(@max(0, @cos(angle)) * 0.09 * pace, 0.16 + 0.07 * @cos(stroke), swim);
            const step = 0.28 * end + mix(0.13 * @sin(angle) * pace, -0.07 + 0.14 * @sin(stroke), swim);
            try p.limb(.{ s * 0.12, y, end * 0.26 }, .{ s * 0.14, lift, step }, 0.066, 0.035, 4, tint(color, 0.78));
        }
    }
}

// GuestDraw.ZA and WA pack the choices made by NpcProfile. Keep the colors
// in the same order as Person, using the muted Living Paleoart cloth shades.
const shirts = [_]u32{ 0x9e4a37, 0x4f6a86, 0xd0a352, 0x738950, 0xe9dcc0, 0x71638a, 0xb57244, 0x3f7f6d, 0xb67a6e, 0x364863, 0x87adbf, 0x808054, 0x86888c, 0xc47669, 0xb9a77a, 0x507c99 };
const trousers = [_]u32{ 0x364463, 0xa5926b, 0x444044, 0x647d9b, 0x302e31, 0x556248, 0x664c38, 0xcfc5af };
const skins = [_]u32{ 0xebc4a7, 0xe1ac86, 0xc78f68, 0x9d6c4d, 0x77503a, 0x563c30 };
const hair = [_]u32{ 0x292221, 0x38271f, 0x61422b, 0x87442a, 0xbe9755, 0xdcc389, 0x8e8b87, 0xd1ccbc };
const Outfit = struct {
    shirt: u32,
    pants: u32,
    skin: u32,
    hair: u32,
    hat: bool = false,
    backpack: bool = false,
    shorts: bool = false,
    build: f32 = 1,
};

fn person(p: Pose, clothes: Outfit, pace: f32, phase: f32, reduced: bool) !void {
    const radius = clothes.build * 0.19;
    const bob = 0.024 * pace * @cos(phase * 2);
    const waist = 0.88 + bob;
    const shoulder = 1.39 + bob;
    try p.limb(.{ 0, waist - 0.04, 0 }, .{ 0, shoulder, 0.027 }, radius * 0.84, radius, if (reduced) 4 else 6, clothes.shirt);
    try p.oval(.{ 0, shoulder + 0.16, 0.04 }, .{ 0.258, 0.365, 0.271 }, 6, if (reduced) 2 else 3, clothes.skin);
    try p.oval(.{ 0, shoulder + 0.256, 0.021 }, .{ 0.28, 0.201, 0.298 }, 6, 2, if (clothes.hat) clothes.pants else clothes.hair);
    if (!reduced) {
        if (clothes.hat) try p.oval(.{ 0, shoulder + 0.244, 0.07 }, .{ 0.38, 0.051, 0.44 }, 7, 2, clothes.pants);
        if (clothes.backpack) try p.box(.{ 0, 1.19 + bob, -0.188 }, .{ 0.31, 0.42, 0.21 }, 0x9d6939);
    }
    for (sides) |s| {
        const x = s * radius;
        const swing = s * 0.28 * pace * @sin(phase);
        const lift = @max(0, s * @cos(phase)) * 0.103 * pace;
        const shoulder_at: Vec = .{ x, shoulder - 0.039, 0.03 };
        const hand: Vec = .{ x * 1.32, 0.80 + bob + @abs(swing) * 0.2, 0.083 - swing * 0.83 };
        const hip: Vec = .{ x * 0.48, waist + 0.04, 0 };
        const ankle: Vec = .{ x * 0.53, 0.077 + lift, swing };
        if (reduced) {
            try p.limb(shoulder_at, hand, 0.082, 0.046, 3, clothes.skin);
            try p.limb(hip, ankle, 0.109, 0.061, 3, clothes.pants);
        } else {
            const elbow: Vec = .{ x * 1.28, shoulder - 0.32, -0.03 - swing * 0.53 };
            const knee: Vec = .{ x * 0.52, 0.47 + lift, 0.052 + swing * 0.49 + lift };
            try p.limb(shoulder_at, elbow, 0.092, 0.066, 4, clothes.shirt);
            try p.limb(elbow, hand, 0.069, 0.049, 4, clothes.skin);
            try p.limb(hip, knee, 0.112, 0.081, 4, clothes.pants);
            try p.limb(knee, ankle, 0.081, 0.055, 4, if (clothes.shorts) clothes.skin else clothes.pants);
            try p.oval(geo.add(ankle, .{ 0, -0.004, 0.052 }), .{ 0.15, 0.146, 0.29 }, 4, 2, 0x413731);
        }
    }
}

/// The inspector camera, its marker and the person use the same position.
pub fn guestPosition(row: []const f64, alpha: f64) ?Vec {
    if (g.int(row[g.FLAGS]) & (g.IN_PARK | g.DEAD | g.HIDDEN) != g.IN_PARK) return null;
    const frame = Frame{ .alpha = alpha, .seconds = 0 };
    var base = frame.place(row[g.SX], row[g.SY], row[g.SZ], row[g.PX], row[g.PY], row[g.PZ]);
    base[0] += std.math.clamp(f(row[g.PTX]), -0.36, 0.36);
    base[2] += std.math.clamp(f(row[g.PTZ]), -0.36, 0.36);
    return base;
}

fn visitor(mesh: *Mesh, frame: Frame, row: []const f64, id: usize, reduced: bool) !void {
    const base = guestPosition(row, frame.alpha) orelse return;
    const speed = std.math.hypot(row[g.SX] - row[g.PX], row[g.SZ] - row[g.PZ]) * 15;
    try visitorAt(mesh, frame, row, id, reduced, base, f(row[g.SYAW]), speed);
}

fn visitorAt(mesh: *Mesh, frame: Frame, row: []const f64, id: usize, reduced: bool, base: Vec, yaw: f32, speed: f64) !void {
    const p = Pose{ .mesh = mesh, .base = base, .yaw = yaw, .scale = std.math.clamp(f(row[g.SCALE]), 0.5, 1.35) };
    const za = g.int(row[g.ZA]);
    const wa = g.int(row[g.WA]);
    const variant = g.int(row[g.VARIANT]);
    const clothes = Outfit{
        .shirt = shirts[@intCast(za & 15)],
        .pants = trousers[@intCast((za >> 4) & 7)],
        .skin = skins[@intCast(@mod(wa & 7, skins.len))],
        .hair = hair[@intCast((wa >> 3) & 7)],
        .hat = switch (variant) {
            1, 3, 4, 5, 8, 10 => true,
            else => false,
        },
        .backpack = variant == 1 or variant == 4 or variant == 9,
        .shorts = variant == 1 or variant == 3 or variant == 4 or variant == 8,
        .build = std.math.clamp(f(row[g.FRAME]), 0.82, 1.25),
    };
    if (row[g.STATE] == g.S_DOWN) {
        try p.oval(.{ 0, 0.15, 0 }, .{ 0.37, 0.31, 0.74 }, 6, 3, clothes.shirt);
        try p.oval(.{ 0, 0.12, 0.48 }, .{ 0.26, 0.27, 0.31 }, 6, 3, clothes.skin);
        try p.limb(.{ 0, 0.13, -0.22 }, .{ 0, 0.1, -1.07 }, 0.15, 0.085, 5, clothes.pants);
        return;
    }
    try person(p, clothes, unit(f(speed / 1.4)), frame.phase(5.85 / p.scale, @floatFromInt(id)), reduced);
}

fn vehicle(p: Pose, e: *const Entity, seats: u16) !void {
    const bus = e.role == .bus;
    const safari = e.role == .tour;
    const buggy = e.role == .medic or e.role == .security;
    const paint: u32 = switch (e.role) {
        .medic => cream,
        .security => 0x3d6b78,
        .maintenance => 0xb1874d,
        .tour => 0x769373,
        .old_truck => 0x925746,
        .bus => teal,
        else => 0x6c836a,
    };
    const width = std.math.clamp(f(e.half_width) * 2, 1.5, 2.8);
    const len: f32 = switch (e.role) {
        .medic, .security => 3,
        .tour => 5.6,
        .maintenance => 4.9,
        .old_truck => 4.4,
        .bus => 8,
        else => 4.2,
    };
    const radius = width * 0.17;
    const hood = width * 0.53;
    const cabin: f32 = if (bus or safari) 0.91 else if (buggy) 0.61 else 0.47;
    const center = if (bus or safari) -len * 0.02 else len * 0.074;
    const roof = hood + width * 0.40;
    try p.box(.{ 0, (hood + radius) / 2, 0 }, .{ width * 0.96, hood - radius, len }, paint);
    try p.box(.{ 0, hood - 0.07, 0 }, .{ width, 0.114, len + 0.02 }, if (e.role == .medic) 0xa8432f else cream);
    const glass = if (safari) center + len * cabin * 0.48 else center;
    try p.box(.{ 0, (hood + roof) * 0.5, glass }, .{ width * 0.87, roof - hood, if (safari) 0.085 else len * cabin }, 0x355260);
    try p.box(.{ 0, roof, center }, .{ width * 0.98, 0.12, len * cabin + 0.15 }, cream);
    const panes: usize = if (bus) 6 else if (safari) 4 else 2;
    for (0..panes + 1) |i| {
        const z = center + len * cabin * (@as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(panes)) - 0.5);
        for (sides) |s| try p.box(.{ s * width * 0.435, (roof + hood) * 0.5, z }, .{ 0.094, roof - hood, 0.085 }, paint);
        if (safari and i != panes) {
            try p.box(.{ 0, hood + 0.21, z + 0.13 }, .{ width * 0.75, 0.42, 0.14 }, 0x714e37);
        }
    }
    // A side silhouette through each occupied bus window. Tours have
    // open sides and show the seated riders between the roof supports.
    if (seats > 0 and (bus or safari)) {
        for (0..@min(seats, 2 * panes)) |i| {
            const z = center + len * cabin * ((@as(f32, @floatFromInt(i / 2)) + 0.5) / @as(f32, @floatFromInt(panes)) - 0.5);
            const x = sides[i % 2] * width * @as(f32, if (bus) 0.438 else 0.225);
            const depth: f32 = if (bus) 0.045 else 0.38;
            try p.box(.{ x, hood + 0.20, z }, .{ depth, 0.40, 0.29 }, shirts[(i * 5) % shirts.len]);
            try p.oval(.{ x, hood + 0.56, z + 0.03 }, .{ depth, 0.30, 0.25 }, 5, 3, skins[i % skins.len]);
        }
    }
    if (buggy) {
        try p.box(.{ 0, roof + 0.10, center }, .{ 0.57, 0.12, 0.19 }, if (e.role == .medic) 0xa8432f else ochre);
    } else if (!bus and !safari) {
        try p.box(.{ 0, hood + 0.06, -len * 0.35 }, .{ width * 0.78, 0.14, len * 0.24 }, 0x534b3e);
        if (e.role == .maintenance) try p.box(.{ 0, hood + 0.26, -len * 0.37 }, .{ width * 0.77, 0.45, len * 0.16 }, 0x74837a);
    }
    try p.box(.{ 0, hood - 0.26, len * 0.5 }, .{ width * 0.39, 0.19, 0.065 }, 0x383e3c);
    for (sides) |s| {
        for (sides) |end| {
            const x = width * s;
            const z = end * len * 0.323;
            try p.limb(.{ x * 0.34, radius, z }, .{ x * 0.516, radius, z }, radius, radius, 8, 0x302f34);
            try p.limb(.{ x * 0.51, radius, z }, .{ x * 0.528, radius, z }, radius * 0.58, radius * 0.53, 7, 0x928a76);
            try p.box(.{ x * 0.32, hood - 0.25, end * len * 0.5 }, .{ 0.28, 0.13, 0.044 }, if (end > 0) 0xedd8a9 else 0x9e4a37);
        }
        try p.box(.{ 0, radius + 0.09, s * len * 0.5 }, .{ width * 0.98, 0.16, 0.17 }, 0x464340);
    }
}

/// The registry carries velocities for traffic. Parked cars have no yaw
/// field, so use the dominant direction of the adjoining road or track.
fn heading(e: anytype) f32 {
    if (@abs(e.vx) + @abs(e.vz) > 0.01) return f(std.math.atan2(e.vx, e.vz));
    const m = &park.world.get().map;
    const c = m.cellOf(e.x, e.z);
    var axis: i32 = 0;
    for ([_]i64{ -3, -2, -1, 1, 2, 3 }) |k| {
        if (m.isRoad(c.x + k, c.z) or m.isTrack(c.x + k, c.z)) axis += 1;
        if (m.isRoad(c.x, c.z + k) or m.isTrack(c.x, c.z + k)) axis -= 1;
    }
    return if (axis > 0) pi * 0.5 else 0;
}

/// Generated workers and drivers report meters per second for the previous
/// simulation step. Reconstruct that step instead of extrapolating into the
/// next one. A captured registry has no previous staff pose.
pub fn dutyPosition(e: *const Entity, alpha: f64) Vec {
    const frame = Frame{ .alpha = alpha, .seconds = 0 };
    return frame.place(e.x, e.y, e.z, e.x - e.vx * tick, e.y, e.z - e.vz * tick);
}

fn dutyYaw(e: *const Entity, duty: *const Duty) f32 {
    // A vehicle's nose follows its steering, even while braking or waiting.
    return if (duty.motor.oriented) f(duty.motor.yaw) else heading(e);
}

fn rides(mesh: *Mesh, sim: anytype, models: anytype, frame: Frame, reduced: bool) !void {
    if (models != null) try models.?.gates(sim);
    const air = @import("../game/visitors/attractions.zig");
    const decks = @import("../game/buildings/decks.zig");
    const data = sim.catalog.?.data();
    for (sim.buildings.rows.items, 0..) |e, index| {
        const def = e.definition(data);
        if (def.kind == .bus_stop and sim.time.tick >= e.ready and models != null) {
            try @import("bus_board.zig").draw(mesh, sim, e, &models.?.view);
        }
        if (sim.time.tick >= e.ready and @import("../game/player/owner_needs.zig").counter(def.id)) {
            // Building._show_server places the employee in the open kiosk,
            // facing its rotated window. This is a permanent post, not a
            // second employee on the payroll or a guest inside a room.
            const drinks = def.serves == .thirst;
            const spot = decks.Frame.init(sim, e).world(if (drinks) .{ 0, -0.26, 0.25 } else .{ 0, 0.18, -0.1 });
            const base: Vec = .{ f(spot[0]), f(spot[1]), f(spot[2]) };
            const yaw: f32 = @as(f32, @floatFromInt(e.site.rotation)) * (pi * 0.5);
            const style = @import("room_staff.zig").vendor(sim, e.id, drinks);
            // Bound pose slots by the building table even after many moves.
            const handle = @import("../game/simulation/entities.zig").Handle{ .kind = .staff, .index = 0x110000 + @as(u32, @intCast(index)), .generation = e.id };
            if (models != null and try models.?.person(handle, style, base, yaw, 0)) continue;
            const za: u16 = @intFromFloat(style.look[0]);
            const wa: u16 = @intFromFloat(style.look[1]);
            try person(.{ .mesh = mesh, .base = base, .yaw = yaw, .scale = style.scale[1] }, .{
                .shirt = shirts[za & 15],
                .pants = trousers[(za >> 4) & 7],
                .skin = skins[wa & 7],
                .hair = hair[(wa >> 3) & 7],
                .build = style.scale[0],
            }, 0, 0, reduced);
            continue;
        }
        if (def.balloon == null) continue;
        const pos = air.balloonShown(sim, e.id, frame.alpha) orelse continue;
        const base = Vec{ f(pos[0]), f(pos[1]), f(pos[2]) };
        const p = Pose{ .mesh = mesh, .base = base, .yaw = 0 };
        if (models == null or !try models.?.balloon(base)) {
            try p.oval(.{ 0, 8.2, 0 }, .{ 7.8, 9.1, 7.8 }, 16, 9, 0xd56d35);
            try p.box(.{ 0, 0.48, 0 }, .{ 1.96, 0.96, 1.65 }, 0x935b31);
            for (sides) |x| for (sides) |z| {
                try p.limb(.{ x * 0.93, 0.84, z * 0.73 }, .{ x * 1.45, 5, z * 1.35 }, 0.025, 0.025, 4, ink);
            };
        }
        // Like the shop vendors the balloon pilot belongs to the field,
        // separate from park workers on the payroll.
        const pilot = Pose{ .mesh = mesh, .base = geo.add(base, .{ 0, 0.16, -0.58 }), .yaw = 0.35 };
        try worker(pilot, frame, models, .{ .kind = .staff, .index = 0x130000 + @as(u32, @intCast(index)), .generation = e.id }, &.{ .role = .ranger, .number = e.id }, false, reduced);
        if (e.flight) |flight| {
            if (sim.time.tick >= flight.start and (sim.time.tick - flight.start) % 60 < 15)
                try p.oval(.{ 0, 2.89, 0 }, .{ 0.22, 0.92, 0.22 }, 6, 3, 0xffca44);
        }
    }
    const spots = [_]Vec{ .{ 0.72, 0.16, 0.42 }, .{ -0.65, 0.16, -0.26 }, .{ 0.64, 0.16, -0.29 } };
    var occupied: [@import("../game/buildings/building_records.zig").limit]u16 = @splat(0);
    for (sim.visits.parties.items) |*p| {
        if ((p.phase != .serving and p.phase != .riding) or p.goal.service != .view or p.goal.lot == 0) continue;
        const i = sim.buildings.index(p.goal.lot) orelse continue;
        const ride = air.balloonShown(sim, p.goal.lot, frame.alpha);
        for (p.members[0..p.size], 0..) |m, member| {
            const seat = occupied[i];
            occupied[i] += 1;
            const id = m.handle.index;
            if (!sim.population.?.registry.contains(m.handle)) continue;
            const row = sim.visitors.kernel.d[id * g.ROW ..][0..g.ROW];
            if (g.int(row[g.FLAGS]) & (g.HIDDEN | g.DEAD) != g.HIDDEN) continue;
            var base: Vec = undefined;
            var yaw: f32 = undefined;
            var speed: f64 = 0;
            if (ride) |basket| {
                if (seat >= spots.len) break;
                const at = spots[seat];
                base = geo.add(.{ f(basket[0]), f(basket[1]), f(basket[2]) }, at);
                yaw = std.math.atan2(at[0], at[2]);
            } else {
                const at = decks.pose(sim, p, seat, member) orelse break;
                base = .{ f(at.pos[0]), f(at.pos[1]), f(at.pos[2]) };
                yaw = f(at.yaw);
                speed = at.speed;
            }
            if (models != null) {
                const drawn = if (ride != null)
                    models.?.passenger(sim.population.?.registry.handle(.guest, id) orelse continue, @import("people.zig").guest(sim, id), base, yaw)
                else
                    models.?.guestAt(sim, id, base, yaw, f(speed));
                if (try drawn) continue;
            }
            try visitorAt(mesh, frame, row, id, reduced, base, yaw, speed);
        }
    }
}

fn giant(mesh: *Mesh, frame: Frame, m: *const @import("../game/missions/moby.zig").Moby, models: anytype) !void {
    if (!m.active()) return;
    const map = &park.world.get().map;
    const y = map.groundY(m.x, m.z);
    const base = Vec{ f(m.x), f(y), f(m.z) };
    if (models != null and try models.?.moby(m, base)) return;
    // Use the same procedural rig as the rest of the park when the model
    // pack is unavailable.
    var d = std.mem.zeroes(park.animals.Dino);
    d.x, d.y, d.z = .{ m.x, y, m.z };
    d.px, d.py, d.pz = .{ d.x, d.y, d.z };
    d.heading, d.pheading = .{ m.yaw, m.yaw };
    d.walk, d.speed, d.growth = .{ 4.5, m.speed, 1 };
    d.flags = @floatFromInt(sp.CARNIVORE | if (m.mode == .dying) sp.DEAD else 0);
    for (@import("content").rules.profiles) |profile| {
        if (!std.mem.eql(u8, profile.model, "tyrannosaur")) continue;
        const growth = @import("../game/dinosaurs/dinos.zig").Growth{ .scale = 10.2 / profile.head, .girth = 0.55 * profile.hip, .body = profile.body };
        growth.resize(&d);
        try dinosaur(frame.animal(mesh, &d, base, 1), frame, &d, profile.body[3], true, 0);
        return;
    }
}

// Jobs.pick_up hides a passenger inside a jeep. A helicopter's sling is
// visible, with both the load and its two straps following the interpolated
// vehicle pose. Drawing never moves the rescued animal in the simulation.
fn sling(mesh: *Mesh, sim: *const @import("../game/simulation/simulation.zig").Simulation, i: usize, d: *const park.animals.Dino, alpha: f64) !?Pose {
    const reg = &sim.population.?.registry;
    const passenger = reg.handle(.dinosaur, i) orelse return null;
    for (sim.ops.actors.items) |*actor| {
        const duty = &actor.duty;
        if (duty.post.role != .helicopter or duty.phase != .delivering or duty.job.task != .rescue) continue;
        if (!passenger.eql(duty.job.subject orelse continue)) continue;
        const e = reg.read(duty.person) orelse continue;
        if (!e.visible) continue;
        const chopper = dutyPosition(e, alpha);
        const p = Pose{ .mesh = mesh, .base = .{ chopper[0], chopper[1] - 8, chopper[2] }, .yaw = dutyYaw(e, duty) };
        const width = std.math.clamp(f(d.girth), 0.28, 2.8);
        const belt = std.math.clamp(width * 0.065, 0.03, 0.1);
        try p.limb(.{ 0, 8.18, 0 }, .{ 0, 6.8, 0 }, 0.036, 0.036, 5, 0x454b48);
        for ([_]f32{ -0.15 * f(d.tail_at), 0.66 * f(d.neck_at) }) |z| {
            for (sides) |side| {
                const anchor = Vec{ side * width, width * 0.86, z };
                const under = Vec{ side * width * 0.65, 0.02, z };
                try p.limb(.{ 0, 6.8, 0 }, anchor, 0.018, 0.026, 5, 0x3c4240);
                try p.limb(anchor, under, belt, belt, 6, 0xbf8a36);
                try p.limb(under, .{ 0, -0.035, z }, belt, belt, 6, 0xb27b28);
            }
        }
        return p;
    }
    return null;
}

fn crewYaw(sim: *const @import("../game/simulation/simulation.zig").Simulation, d: *const Duty, e: *const Entity) f32 {
    if (e.vx != 0 or e.vz != 0) return f(std.math.atan2(e.vx, e.vz));
    if (d.job.subject) |h| {
        if (sim.population.?.registry.read(h)) |target| return f(std.math.atan2(target.x - e.x, target.z - e.z));
    }
    switch (d.job.task) {
        .repair, .inspect, .security => if (sim.buildings.get(d.job.lot)) |building| {
            const at = @import("../game/buildings/decks.zig").Frame.init(sim, building).origin;
            return f(std.math.atan2(at[0] - e.x, at[2] - e.z));
        },
        else => {},
    }
    return f(d.motor.yaw);
}

fn worker(p: Pose, frame: Frame, models: anytype, h: @import("../game/simulation/entities.zig").Handle, e: *const Entity, animated: bool, reduced: bool) !void {
    if (models != null and try models.?.worker(h, e, p.base, p.yaw, animated)) return;
    try person(p, .{
        .shirt = switch (e.role) {
            .guard, .cleaner, .security => 0x7293a6,
            .paleontologist, .manager, .medic => cream,
            .gardener, .ranger => 0x719370,
            else => 0xb9a77a,
        },
        .pants = teal,
        .skin = skins[h.index % skins.len],
        .hair = hair[h.index % hair.len],
        .hat = e.role != .manager and e.role != .paleontologist,
    }, unit(f(std.math.hypot(e.vx, e.vz) / 1.6)), frame.phase(5.6, @floatFromInt(h.index)), reduced);
}

pub fn add(mesh: *Mesh, sim: anytype) !void {
    return addWithModels(mesh, sim, null);
}

// Keep the primitive mesh path available to SDL-free tools and as the
// per-resident fallback for a missing or damaged model in the viewer.
pub fn addWithModels(mesh: *Mesh, sim: anytype, models: anytype) !void {
    const alpha = sim.time.alpha();
    const frame = Frame{ .alpha = alpha, .seconds = (@as(f64, @floatFromInt(sim.time.tick)) + alpha) / 15 };
    const k = &sim.visitors.kernel;
    const reduced = k.table.used > 420;
    for (k.live, 0..) |live, i| {
        if (live == 0) continue;
        const row = k.d[i * g.ROW ..][0..g.ROW];
        if (models != null) {
            const base = guestPosition(row, alpha) orelse continue;
            if (try models.?.guest(sim, i, base, row)) continue;
        }
        try visitor(mesh, frame, row, i, reduced);
    }
    const population = if (sim.population) |*p| p else return;
    if (sim.catalog != null) try rides(mesh, sim, models, frame, reduced);
    const lift = @import("feeder_lift.zig");
    var lift_buf: [64]lift.Lift = undefined;
    const lifts = lift.lifts(sim, alpha, &lift_buf);
    try lift.draw(mesh, lifts, models, frame.seconds);
    try giant(mesh, frame, &sim.story.moby, models);
    const herd = &population.herd;
    const animals = herd.kernel;
    const wings = @import("wild_wings.zig");
    var birds: usize = 80;
    for (animals.d_live, 0..) |live, i| {
        if (live == 0) continue;
        if (sim.scenario.subject != null or sim.owner.animal.kind == .dinosaur) if (population.registry.handle(.dinosaur, i)) |h| {
            if (hidden(sim, h)) continue;
        };
        const d = animals.dinoRow(i);
        if (d.has(sp.GONE)) continue;
        const plan = &herd.plans[i];
        const nose = plan.growth.body[3];
        const p = if (d.has(sp.CARRIED))
            try sling(mesh, sim, i, d, alpha) orelse continue
        else
            frame.animal(mesh, d, dinosaurPosition(d, nose, alpha), 1);
        if (plan.wild.airborne and !d.has(sp.CARRIED)) {
            try wings.airborne(herd, i, p.base, p.yaw, alpha).draw(mesh, models);
            continue;
        }
        if (d.has(sp.DEAD) and plan.wild.vulture > 20) {
            const size = @import("animation/dino_rig.zig").sizeOf(d, plan.growth);
            const perch = geo.local(@splat(0), p.yaw, .{ -f(d.girth * (0.8 / 0.55)), f(0.8 * (size + d.girth)), 0 });
            try wings.scavengers(mesh, models, &birds, p.base, plan.wild.vulture, d.number, perch, f(d.girth * 0.35), frame.seconds);
        }
        if (models != null) {
            if (try models.?.dinosaur(mesh, sim, i, @tagName(Form.of(nose, d.has(sp.CARNIVORE))), p.base, p.yaw, alpha)) continue;
        }
        const depth = park.world.get().map.waterY(p.base[0], p.base[2]) - p.base[1];
        const wet = @import("wild_pose.zig").afloat(d, plan.wild.water.wading, depth);
        try dinosaur(p, frame, d, nose, false, if (wet) depth else 0);
        if (sim.catalog != null) try @import("wild_splash.zig").animal(mesh, sim, i, p.base, p.yaw, null, frame.seconds);
    }
    try @import("wild_splash.zig").heldFish(mesh, models);
    for (animals.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const shown = animals.stockRow(i);
        if ((sim.scenario.stock != 0 or sim.owner.animal.kind == .stock) and hiddenStock(sim, @intFromFloat(shown.number))) continue;
        if (shown.has(park.animals.SF.SF_GONE)) continue;
        // A goat or pig let out by a feeder rides its lift cage up.
        var riding: park.animals.Stock = undefined;
        const row = for (lifts) |*l| {
            const drop = l.sink(shown.x, shown.z);
            if (drop <= 0) continue;
            riding = shown.*;
            riding.y -= drop;
            riding.py -= drop;
            break &riding;
        } else shown;
        if (row.has(park.animals.SF.SF_DEAD) and herd.stock.social[i].vulture > 20) {
            const at = frame.place(row.x, row.y, row.z, row.px, row.py, row.pz);
            try wings.scavengers(mesh, models, &birds, at, herd.stock.social[i].vulture, row.number, .{ 0, 0.35, 0 }, 0.9, frame.seconds);
        }
        if (models != null) {
            if (try models.?.livestock(sim, i, row, alpha)) continue;
        }
        try livestock(mesh, frame, row, animals.tune.Stock_YOUNG_SIZE);
    }
    const r = &population.registry;
    for (0..r.slots(.staff)) |i| {
        const h = r.handle(.staff, i) orelse continue;
        const row = r.get(h).?;
        if (!row.visible or row.vehicle != null) continue;
        var employee = row.*;
        employee.role = @import("../game/staff/staff_roster.zig").uniformRole(sim, row);
        const e = &employee;
        const id: f64 = @floatFromInt(i);
        var yaw = if (e.vx == 0 and e.vz == 0) f(id * 2.4) else f(std.math.atan2(e.vx, e.vz));
        if (sim.catalog != null and (e.role == .manager or e.role == .paleontologist)) {
            if (sim.ops.find(h)) |a| if (a.duty.motor.oriented) {
                yaw = f(a.duty.motor.yaw);
            };
        }
        const p = Pose{
            .mesh = mesh,
            .base = if (sim.catalog == null) .{ f(e.x), f(e.y), f(e.z) } else dutyPosition(e, alpha),
            .yaw = yaw,
        };
        try worker(p, frame, models, h, e, sim.catalog != null, reduced);
    }
    if (sim.catalog != null) {
        try @import("survival_vehicles.zig").draw(mesh, sim, models, alpha, vehicle);
        for (sim.ops.actors.items) |*actor| {
            const d = &actor.duty;
            if (d.person.kind != .vehicle) continue;
            const e = r.get(d.person) orelse continue;
            if (actor.crew.onFoot()) {
                const employee = actor.crew.worker(e);
                const walker = Pose{ .mesh = mesh, .base = dutyPosition(&employee, alpha), .yaw = crewYaw(sim, d, &employee) };
                try worker(walker, frame, models, occupants.driverHandle(d.person), &employee, true, reduced);
            }
            if (!e.visible) continue;
            const aboard = sim.owner.vehicle != null and sim.owner.vehicle.?.eql(d.person);
            const inside = aboard and (sim.owner.first or (models != null and models.?.in_cab));
            var p = Pose{ .mesh = mesh, .base = dutyPosition(e, alpha), .yaw = dutyYaw(e, d) };
            var tilt = @import("cockpit.zig").Tilt{};
            if (aboard) {
                const body = @import("../game/player/owner_ride.zig").pose(sim, e, alpha);
                tilt = .of(body);
                p.base = .{ f(body.base[0]), f(body.base[1]), f(body.base[2]) };
                p.yaw = f(body.yaw);
            }
            if (inside and e.role == .helicopter) {
                const terrain = &park.world.get().map;
                const height = e.y - @max(terrain.waterY(e.x, e.z), terrain.groundY(e.x, e.z));
                if (models) |lib|
                    try @import("cockpit.zig").flightModeled(mesh, lib, p.base, p.yaw, tilt, f(std.math.hypot(e.vx, e.vz)), f(height))
                else
                    try @import("cockpit.zig").flight(mesh, p.base, p.yaw, tilt, f(std.math.hypot(e.vx, e.vz)), f(height));
                if (models) |lib| try occupants.draw(lib, sim, e, actor, p.base, p.yaw, tilt);
                continue;
            }
            if (models) |lib| {
                const turning = e.role == .helicopter and (actor.flight.stage != .docked or @import("../game/vehicles/vehicle_manual.zig").active(sim, d.person));
                const furnished = inside or lib.furnishedCab(e.role, p.base);
                if (try lib.vehicleAt(e, p.base, p.yaw, .{
                    .cab = inside,
                    .pitch = tilt.pitch,
                    .roll = tilt.roll,
                    .handle = d.person,
                    .steering = if (aboard and sim.owner.mode == .drive) sim.owner.steering else null,
                    .spin = if (turning) frame.seconds else 0,
                    .doors = if (e.role == .bus) @import("../game/vehicles/bus_doors.zig").openness(sim, d) else 0,
                })) {
                    if (furnished) try @import("cockpit.zig").drawModeled(mesh, lib, e.role, tilt.matrix(p.base, p.yaw), if (aboard) f(sim.owner.steering) else 0, if (aboard) f(sim.owner.velocity) else 0, inside);
                    try occupants.draw(lib, sim, e, actor, p.base, p.yaw, tilt);
                    continue;
                }
            }
            if (!inside) try vehicle(p, e, d.seats);
        }
        return;
    }
    for (0..r.slots(.vehicle)) |i| {
        const e = r.get(r.handle(.vehicle, i) orelse continue).?;
        if (!e.visible) continue;
        const p = Pose{ .mesh = mesh, .base = .{ f(e.x), f(e.y), f(e.z) }, .yaw = heading(e) };
        if (models != null and try models.?.vehicle(e, p.base, p.yaw)) continue;
        try vehicle(p, e, 0);
    }
}

test "the twelve captured profiles produce finite limbs, outward hide normals and a nose along the heading" {
    const t = std.testing;
    defer park.world.shutdown();
    var mesh = Mesh.init(t.allocator);
    defer mesh.deinit();
    const frame = Frame{ .alpha = 0.5, .seconds = 3.5 };
    var d = park.animals.defaultDino();
    d.heading = pi * 0.5;
    d.pheading = d.heading;
    d.neck_at = 0.82;
    d.tail_at = 0.73;
    d.tail_back = 4.6;
    d.speed = 1.3;
    d.neck_bend = 0.14;
    for (@import("content").rules.profiles) |profile| {
        const nose = profile.body[3];
        const form = std.meta.stringToEnum(Form, profile.model).?;
        try t.expectEqual(form, Form.of(nose, false));
        d.head_front = nose;
        const before = d;
        mesh.clear();
        try dinosaur(frame.animal(&mesh, &d, dinosaurPosition(&d, nose, frame.alpha), 1), frame, &d, nose, false, 0);
        try t.expectEqualDeep(before, d);
        var forward: f32 = 0;
        for (mesh.vertices.items) |v| {
            for (v.pos) |coord| try t.expect(std.math.isFinite(coord));
            try t.expectApproxEqAbs(@as(f32, 1), geo.dot(v.normal, v.normal), 1e-4);
            forward = @max(forward, v.pos[0]);
        }
        try t.expect(forward > f(nose) * 0.71);
        try t.expect(mesh.vertices.items[0].pos[0] < -4.4);
        // The top edge between two central sections faces the sky.
        try t.expect(mesh.vertices.items[(8 + 5 * 16) * 3].normal[1] > 0.5);
        try t.expect(mesh.vertices.items.len < 3600);

        if (form == .crocodilian or form == .spinosaur) {
            var tail: [2]Vec = undefined;
            for (&tail, [_]f64{ 3.5, 4.2 }) |*tip, time| {
                mesh.clear();
                const at = Frame{ .alpha = 0.5, .seconds = time };
                try dinosaur(at.animal(&mesh, &d, .{ 0, -1.5, 0 }, 1), at, &d, nose, false, 1.5);
                tip.* = mesh.vertices.items[0].pos;
                for (mesh.vertices.items) |v| for (v.pos) |coord| try t.expect(std.math.isFinite(coord));
            }
            try t.expect(@abs(tail[1][2] - tail[0][2]) > 0.1);
            try t.expectEqualDeep(before, d);
        }
    }
}

test "a walking pose changes with time while the input stays fixed, hidden guests emit nothing" {
    const t = std.testing;
    var mesh = Mesh.init(t.allocator);
    defer mesh.deinit();
    var row: [g.ROW]f64 = @splat(0);
    row[g.SCALE] = 1;
    row[g.FRAME] = 1;
    row[g.SZ] = 0.09;
    row[g.FLAGS] = g.IN_PARK;
    const original = row;
    var frame = Frame{ .alpha = 0.5, .seconds = 9 };
    try visitor(&mesh, frame, &row, 3, false);
    const verts = mesh.vertices.items.len;
    const at = mesh.vertices.items[verts - 1].pos;
    mesh.clear();
    frame.seconds += 0.2;
    try visitor(&mesh, frame, &row, 3, false);
    try t.expectEqual(verts, mesh.vertices.items.len);
    try t.expect(!std.meta.eql(at, mesh.vertices.items[verts - 1].pos));
    try t.expectEqual(original, row);
    row[g.FLAGS] = g.IN_PARK | g.HIDDEN;
    mesh.clear();
    try visitor(&mesh, frame, &row, 3, false);
    try t.expectEqual(0, mesh.vertices.items.len);
}

test "guest position includes interpolated movement and crowd spacing and hides absent rows" {
    const t = std.testing;
    var row: [g.ROW]f64 = @splat(0);
    row[g.FLAGS] = g.IN_PARK;
    row[g.SX] = 4;
    row[g.SY] = 1;
    row[g.SZ] = 2;
    row[g.PTX] = 0.25;
    row[g.PTZ] = -0.125;
    try t.expectEqual(Vec{ 2.25, 0.5, 0.875 }, guestPosition(&row, 0.5).?);
    row[g.FLAGS] = g.IN_PARK | g.HIDDEN;
    try t.expectEqual(null, guestPosition(&row, 0.5));
}

test "staff poses use the last tick and steering, and loaded vehicles show passengers" {
    const t = std.testing;
    var e = Entity{ .role = .bus, .x = 8, .y = 1, .z = 5, .vx = 7.5, .vz = -3.75, .half_width = 1.4 };
    try t.expectEqual(Vec{ 7.5, 1, 5.25 }, dutyPosition(&e, 0));
    try t.expectEqual(Vec{ 7.75, 1, 5.125 }, dutyPosition(&e, 0.5));
    try t.expectEqual(Vec{ 8, 1, 5 }, dutyPosition(&e, 1));
    var d = Duty{
        .post = .{ .lot = 1, .slot = 0, .role = .bus, .job = .bus_depot },
        .person = .{ .kind = .vehicle, .index = 1, .generation = 1 },
        .next_shift = 1000,
        .motor = .{ .oriented = true, .yaw = 0.9 },
    };
    try t.expectEqual(@as(f32, 0.9), dutyYaw(&e, &d));
    d.motor.oriented = false;
    try t.expectEqual(f(std.math.atan2(e.vx, e.vz)), dutyYaw(&e, &d));
    var mesh = Mesh.init(t.allocator);
    defer mesh.deinit();
    const pose = Pose{ .mesh = &mesh, .base = dutyPosition(&e, 0.5), .yaw = 0.9 };
    for ([_]@FieldType(Entity, "role"){ .bus, .tour }) |role| {
        e.role = role;
        mesh.clear();
        try vehicle(pose, &e, 0);
        const empty = mesh.vertices.items.len;
        mesh.clear();
        try vehicle(pose, &e, 24);
        try t.expect(mesh.vertices.items.len > empty);
    }
}

test "a mechanic faces the shop during repairs and the direction of travel on foot" {
    const t = std.testing;
    const Sim = @import("../game/simulation/simulation.zig").Simulation;
    defer park.world.shutdown();
    var s = Sim{ .allocator = t.allocator, .input = undefined, .time = undefined, .visitors = undefined, .population = null, .scenery = undefined };
    s.catalog = try @import("../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer s.catalog.?.deinit();
    defer s.buildings.deinit(t.allocator);
    const data = s.catalog.?.data();
    const kind = try @import("../game/buildings/building_records.zig").typeIndex(data, "food_stand");
    const lot = try s.buildings.add(t.allocator, data, kind, .{ .x = 4, .z = 4 }, 0);
    const shop = @import("../game/buildings/decks.zig").Frame.init(&s, s.buildings.get(lot).?).origin;
    const duty = Duty{
        .post = .{ .lot = 2, .slot = 0, .role = .maintenance, .job = .maintenance },
        .person = .{ .kind = .vehicle, .index = 1, .generation = 1 },
        .job = .{ .task = .repair, .lot = lot },
        .next_shift = 1000,
    };
    var employee = Entity{ .role = .maintenance, .x = shop[0] - 3, .z = shop[2] };
    try t.expectApproxEqAbs(@as(f32, pi * 0.5), crewYaw(&s, &duty, &employee), 1e-5);
    employee.vx = -1.8;
    try t.expectApproxEqAbs(@as(f32, -pi * 0.5), crewYaw(&s, &duty, &employee), 1e-5);
}

test {
    _ = @import("bus_board.zig");
}

test {
    _ = @import("feeder_lift.zig");
}
