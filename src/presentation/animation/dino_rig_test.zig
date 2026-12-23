//! Run from the repository root with the model tests. Follow
//! tools/rigging/check.gd's 120 Hz stance checks on the actual GLBs.
//! Measure a point on the final skin palette, after the full contact pass.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const data = @import("../../core/assets/model_data.zig");
const dino = @import("dino_rig.zig");
const math = @import("dino_math.zig");
const geo = @import("../rendering/mesh.zig");
const Rig = dino.Rig;
const tau = std.math.tau;
const dt = 1.0 / 120.0;

// Retain the game's f64 speed thresholds when counting 0.1-walk increments.
const Species = struct { id: []const u8, model: []const u8, walk_speed: f64, run_speed: f64, scale: f64, float: f64 = 1.5 };
const Roster = struct { species: []const Species };

fn point(rig: *const Rig, palette: []const data.Mat4, input: dino.Input, bone: usize) data.Vec {
    // Rest bones have rigid transforms. Multiply the inverse bind's
    // translation by its transposed basis to recover the joint origin.
    const bind = rig.bones[bone].inverse_bind;
    var rest: data.Vec = undefined;
    for (&rest, 0..) |*x, i| x.* = -geo.dot(bind[i * 4 ..][0..3].*, bind[12..15].*);
    const m = palette[bone];
    var at: data.Vec = undefined;
    for (&at, 0..) |*x, i| x.* = m[12 + i] + m[i] * rest[0] + m[4 + i] * rest[1] + m[8 + i] * rest[2];
    return geo.local(input.position, @floatCast(input.heading), geo.mul(at, @floatCast(input.size)));
}

// Measure flexion on the actual skinned joints in the torso's frame.
// A hind knee points forward, an elbow points back, on either side.
fn checkBends(rig: *const Rig, palette: []const data.Mat4, input: dino.Input) !void {
    const side = geo.local(@splat(0), @floatCast(input.heading), palette[0][0..3].*);
    for (rig.legs, 0..) |leg, k| {
        const hip = point(rig, palette, input, leg.thigh);
        const joint = point(rig, palette, input, leg.shin);
        const foot = point(rig, palette, input, leg.foot);
        const ankle = if (leg.hock) |hock| point(rig, palette, input, hock.bone) else foot;
        // Folded flat to rest, a hock can lie beside the thigh. The line
        // to the foot still shows which way the knee points.
        var bend = geo.dot(side, geo.cross(geo.sub(joint, hip), geo.sub(ankle, joint)));
        if (leg.hock != null) bend = @max(bend, geo.dot(side, geo.cross(geo.sub(joint, hip), geo.sub(foot, joint))));
        try t.expect(if (k < 2) bend > 0 else bend < 0);
        // A hock points back, never ahead.
        if (leg.hock != null) {
            const turn = geo.dot(geo.unit(side), geo.cross(geo.unit(geo.sub(ankle, joint)), geo.unit(geo.sub(foot, ankle))));
            try t.expect(turn < 0.1);
        }
    }
}

// Outside the placement range, include every key and halfway blends
// between walking and running. Catch flips even as a limb crosses straight.
fn freeStride(rig: *const Rig, sp: Species, palette: []data.Mat4) !void {
    var input: dino.Input = .{ .size = sp.scale, .scale = sp.scale, .walk = sp.walk_speed, .heading = -1.4 };
    for ([_]f64{ -0.5 * sp.walk_speed, sp.walk_speed, 1.4 * sp.walk_speed, sp.run_speed }) |speed| {
        input.speed = speed;
        var state: dino.State = .{ .clock = .{ .stride = 1 } };
        var previous: [4]data.Vec = undefined;
        var stance: [4]f32 = undefined;
        var swing: [4]f32 = undefined;
        for (0..65) |i| {
            state.clock.phase = @as(f64, @floatFromInt(i)) * tau / 64;
            rig.sample(&state, input, palette);
            try checkBends(rig, palette, input);
            for (rig.legs, 0..) |leg, k| {
                const knee = point(rig, palette, input, leg.shin);
                if (i > 0) try t.expect(math.length(geo.sub(previous[k], knee)) < 0.15 * sp.scale * rig.hip);
                previous[k] = knee;
                // The lifted limb should fold farther, even for a rest
                // pose that was already bent (e.g. crocodilian elbows).
                const frame = (i + @as(usize, @intFromFloat(64 * leg.offset))) % 64;
                if (frame == 16 or frame == 50) {
                    const hip = point(rig, palette, input, leg.thigh);
                    const foot = point(rig, palette, input, leg.foot);
                    const cosine = geo.dot(geo.unit(geo.sub(knee, hip)), geo.unit(geo.sub(foot, knee)));
                    if (frame == 16) stance[k] = cosine else swing[k] = cosine;
                }
            }
        }
        for (0..rig.legs.len) |k| try t.expect(swing[k] < stance[k]);
    }
}

// A lame animal lurches over its bad leg. The knees still bend the right
// way and the head stays off the ground, upright and in a stalk.
fn limping(rig: *const Rig, model: *const data.Model, sp: Species, palette: []data.Mat4) !void {
    const map = &park.world.get().map;
    var d = park.animals.defaultDino();
    d.lame = 0.9;
    d.speed = 0.5 * sp.walk_speed;
    d.walk = sp.walk_speed;
    d.run = sp.run_speed;
    const skull = for (rig.bones, 0..) |bone, i| {
        if (std.ascii.findIgnoreCase(bone.name, "head") != null) break @as(i64, @intCast(i));
    } else return error.NoHead;
    for ([_]bool{ false, true }) |stalks| {
        if (stalks and !@import("dino_motion.zig").stalker(rig)) continue;
        d.flags = if (stalks) park.spatial.CARNIVORE | park.spatial.STALKING else 0;
        d.state = if (stalks) park.animals.DS.DS_HUNT else 1;
        const plan: @import("../../game/dinosaurs/dinos.zig").Plan = .{ .wild = .{ .kind = std.meta.stringToEnum(@import("../../game/dinosaurs/ecology.zig").SpeciesId, sp.id).? } };
        var input: dino.Input = .{ .size = sp.scale, .scale = sp.scale, .walk = sp.walk_speed, .dino = &d, .plan = &plan, .map = map, .near = true, .dt = dt };
        var state: dino.State = .{ .clock = .{ .stride = 1 }, .prowl = if (stalks) 1 else 0 };
        for (0..1000) |i| {
            d.pz = d.z;
            d.z += d.speed * dt;
            input.position[2] = @floatCast(d.z);
            rig.sample(&state, input, palette);
            // Walking, and low if it stalks.
            try t.expect(state.clock.stride > 0.9 and stalks == (state.prowl > 0.9));
            try checkBends(rig, palette, input);
            if (i % 8 == 0) try t.expect(clearance(model, input, palette, skull, skull) > 0);
        }
    }
}

// Sample exactly one walk cycle, including its wrap. Test the actual hip
// trajectory at a fixed phase spacing so size and cadence do not skew it.
fn motion(rig: *const Rig, sp: Species, palette: []data.Mat4) !void {
    const count = 96;
    const height = sp.scale * rig.hip;
    var input: dino.Input = .{
        .size = sp.scale,
        .scale = sp.scale,
        .walk = sp.walk_speed,
        .speed = sp.walk_speed,
        .dt = rig.walk_stride * sp.scale / sp.walk_speed / count,
    };
    var state: dino.State = .{ .clock = .{ .stride = 1, .pace = 1 } };
    var prev: f64 = 0;
    var dy: f64 = 0;
    var left: f64 = 0;
    var right: f64 = 0;
    var high: f64 = -std.math.inf(f64);
    var low: f64 = std.math.inf(f64);
    for (0..count + 2) |i| {
        rig.sample(&state, input, palette);
        const hip = point(rig, palette, input, 0);
        const y = hip[1] / height;
        // The old absolute sine abruptly reversed velocity on touchdown.
        if (i >= 2) try t.expect(@abs((y - prev) - dy) < 0.001);
        dy = y - prev;
        prev = y;
        high = @max(high, y);
        low = @min(low, y);
        left = @max(left, hip[0] / height);
        right = @min(right, hip[0] / height);
    }
    try t.expect(left > 0.025 and right < -0.025);
    try t.expect(high - low > 0.018 and high - low < 0.065);

    // At rest, shifting weight and breathing cannot carry the feet along.
    state = .{};
    input.near = true;
    input.speed = 0;
    input.dt = 1.0 / 60.0;
    var feet: [4]data.Vec = undefined;
    for (0..180) |i| {
        rig.sample(&state, input, palette);
        if (i < 30) continue;
        for (rig.legs, 0..) |leg, k| {
            const at = point(rig, palette, input, leg.foot);
            if (i == 30) feet[k] = at;
            try t.expect(math.length(geo.sub(at, feet[k])) < 0.001 * height);
        }
    }
}

// Turning on the spot used to spin the feet around the pelvis without
// lifting a sole. Check actual ankles, including young animals and yaw wrap.
fn pivot(rig: *const Rig, sp: Species, palette: []data.Mat4) !void {
    for ([_]f64{ 1, -1 }) |direction| {
        const size = sp.scale * (if (direction > 0) @as(f64, 1) else 0.45);
        const height = size * rig.hip;
        var state: dino.State = .{};
        var input: dino.Input = .{ .dt = dt, .near = true, .size = size, .scale = sp.scale, .walk = sp.walk_speed };
        var prev: [4]data.Vec = undefined;
        var high: [4]f64 = @splat(0);
        var holds: [4]usize = @splat(0);
        for (0..360) |i| {
            input.heading = park.map.wrapPi(direction * (2 + 0.7 * dt * @as(f64, @floatFromInt(i))));
            rig.sample(&state, input, palette);
            try checkBends(rig, palette, input);
            if (i < 120) continue;
            var resting: usize = 0;
            for (rig.legs, 0..) |leg, k| {
                const at = point(rig, palette, input, leg.foot);
                const lift = at[1] - leg.sole * size;
                high[k] = @max(lift, high[k]);
                if (lift < 0.002 * height) {
                    resting += 1;
                    if (i > 120 and math.length(geo.sub(at, prev[k])) < 0.0001 * height) holds[k] += 1;
                }
                prev[k] = at;
            }
            try t.expect(resting > 0);
        }
        for (0..rig.legs.len) |k| {
            try t.expect(high[k] > 0.045 * height);
            try t.expect(holds[k] >= 80);
        }
    }
}

const Report = struct {
    cases: usize = 0,
    horizontal: f64 = 0,
    vertical: f64 = 0,

    fn check(self: *Report, rig: *const Rig, sp: Species, speed: f64, slope: f64, palette: []data.Mat4) !void {
        // A 6% cross grade and 8% forward grade at unit slope. Translate
        // the trial to the center so both directions stay on this plane.
        var map: park.map.Map = undefined;
        map.init();
        defer map.deinit();
        var heights = [_]f32{ -4.48, -0.64, 0.64, 4.48 };
        for (&heights) |*h| h.* *= @floatCast(slope);
        map.field = .{ .n = 1, .cell = 64, .heights = &heights };
        var input: dino.Input = .{ .dt = dt, .speed = speed, .walk = sp.walk_speed, .size = sp.scale, .scale = sp.scale, .map = &map, .near = true };
        var state: dino.State = .{ .clock = .{ .stride = 1 } };
        const blend = std.math.clamp((speed / sp.walk_speed - 1) / 0.8, 0, 1);
        const running = blend * blend * (3 - 2 * blend);
        const duty = rig.standing(running);
        const height = rig.hip * sp.scale;
        const walk = rig.profile.walk.stride();
        const clip_period = std.math.lerp(walk, rig.profile.run.stride(), running) * height / speed;
        const period = clip_period * rig.profile.gait[0];
        const stance: f64 = if (speed < 0) -2 else 2;
        var first: [4]?data.Vec = @splat(null);
        var z: f32 = 0;
        const frames: usize = @intFromFloat(@ceil(3 * @abs(period) / dt));
        for (0..frames) |_| {
            z += @floatCast(dt * speed);
            input.position = .{ 32, @floatCast(0.08 * z * slope), 32 + z };
            rig.sample(&state, input, palette);
            try checkBends(rig, palette, input);
            const cycle = state.clock.phase / tau;
            for (rig.legs, 0..) |leg, i| {
                const time = cycle + leg.offset;
                if (time < stance or time > stance + duty) continue;
                const at = point(rig, palette, input, leg.foot);
                if (first[i] == null) first[i] = at;
                const delta = geo.sub(at, first[i].?);
                const horizontal = std.math.hypot(delta[0], delta[2]);
                const ground = (@as(f64, at[0] - 32) * 0.06 + @as(f64, at[2] - 32) * 0.08) * slope;
                const vertical = @abs(at[1] - leg.sole * sp.scale - ground);
                try t.expect(horizontal < 0.02 * height and vertical < 0.025 * height);
                self.horizontal = @max(self.horizontal, horizontal);
                self.vertical = @max(self.vertical, vertical);
            }
            if (cycle > 2 + duty) break;
        }
        for (first[0..rig.legs.len]) |start| try t.expect(start != null);
        const phase = state.clock.phase;
        try t.expectApproxEqAbs(state.clock.time / period, phase / tau, 0.001);
        input.near = false;
        rig.sample(&state, input, palette);
        try t.expectApproxEqAbs(dt / clip_period, (state.clock.phase - phase) / tau, 1e-6);
        self.cases += 1;
    }
};

// A steep track in the showcase used to fold both forelegs under a
// ceratopsian. Open mid-stride on a 35% grade, then cross the camera's
// foot placement boundary. The animal should keep its footing and the
// hips should return to the uncorrected clip without a jump.
fn hillside(rig: *const Rig, sp: Species, grade: f32, palette: []data.Mat4) !void {
    var map: park.map.Map = undefined;
    map.init();
    defer map.deinit();
    const h = 32 * grade;
    map.field = .{ .n = 1, .cell = 64, .heights = &.{ -h, -h, h, h } };
    var row = park.animals.defaultDino();
    row.number = 2;
    row.walk = sp.walk_speed;
    row.speed = 0.8 * row.walk;
    row.z = 1;
    var input: dino.Input = .{ .dino = &row, .size = sp.scale, .scale = sp.scale, .map = &map };
    var state: dino.State = .{};
    const height = rig.hip * sp.scale;
    const steps: usize = @intFromFloat(@ceil(60 * 3 * height / row.speed));
    var previous: ?f32 = null;
    for (0..steps + 48) |frame| {
        input.near = frame < steps;
        input.dt = if (frame == 0) 0 else 1.0 / 60.0;
        const z: f32 = @floatCast(row.speed * @as(f64, @floatFromInt(frame)) / 60);
        input.position = .{ 32, grade * z, 32 + z };
        rig.sample(&state, input, palette);
        try checkBends(rig, palette, input);
        const hip = point(rig, palette, input, 0)[1] - input.position[1];
        if (previous) |last| try t.expect(@abs(hip - last) < 0.025 * height);
        previous = hip;
        if (!input.near) continue;
        const head = point(rig, palette, input, @intCast(rig.tracks.bones[3]));
        try t.expect(head[1] - map.roadY(head[0], head[2]) > 0.5 * height);
        for (rig.legs) |leg| {
            if (@mod(state.clock.phase / tau + leg.offset, 1) > rig.standing(0)) continue;
            const foot = point(rig, palette, input, leg.foot);
            const knee = point(rig, palette, input, leg.shin);
            const thigh = point(rig, palette, input, leg.thigh);
            const angle_cos = geo.dot(geo.unit(geo.sub(thigh, knee)), geo.unit(geo.sub(foot, knee)));
            try t.expect(angle_cos < @cos(std.math.degreesToRadians(@as(f32, 70))));
            const gap = foot[1] - map.roadY(foot[0], foot[2]) - leg.sole * sp.scale;
            try t.expect(@abs(gap) < 0.025 * height);
        }
    }
    try t.expectEqual(0, state.planted);

    // Sleepers keep the slope and settle their folded legs on the bank.
    input.near = true;
    row.speed = 0;
    row.state = park.animals.DS.DS_SLEEP;
    state = .{};
    rig.sample(&state, input, palette);
    try checkBends(rig, palette, input);
    try t.expectEqual(1, state.planted);
    for (rig.legs) |leg| {
        const pad = point(rig, palette, input, leg.foot);
        const gap = pad[1] - map.roadY(pad[0], pad[2]) - leg.sole * sp.scale;
        try t.expect(@abs(gap) < 0.025 * height);
    }
}

// The raptor looks across the bank in its rest pose. Check the skinned
// snout itself, since the head joint can stay clear while the jaw clips.
fn bank(rig: *const Rig, model: *const data.Model, palette: []data.Mat4) !void {
    var map: park.map.Map = undefined;
    map.init();
    defer map.deinit();
    map.field = .{ .n = 1, .cell = 64, .heights = &.{ -41.6, 22.4, -22.4, 41.6 } };
    var row = park.animals.defaultDino();
    row.number = 37;
    row.walk = 2.6;
    row.speed = row.walk;
    row.z = 1;
    const input: dino.Input = .{
        .position = .{ 32, 0, 32 },
        .dino = &row,
        .map = &map,
        .near = true,
        .size = 0.46,
        .scale = 0.42,
    };
    var state: dino.State = .{};
    rig.sample(&state, input, palette);
    const lowest = clearance(model, input, palette, rig.tracks.bones[3], rig.tracks.bones[4]);
    try t.expect(std.math.isFinite(lowest) and lowest >= 0);
    // The ankle alone misses a splayed toe reaching uphill. Check both
    // feet during their planted phases over a full stride.
    var step = input;
    step.dt = 1.0 / 60.0;
    var worst_sole: f64 = 0;
    for (0..30) |_| {
        step.position[2] += @floatCast(row.speed * step.dt);
        step.position[1] = @floatCast(map.roadY(step.position[0], step.position[2]));
        rig.sample(&state, step, palette);
        for (rig.legs) |leg| {
            if (@mod(state.clock.phase / tau + leg.offset, 1) > rig.standing(0)) continue;
            const low = clearance(model, step, palette, leg.foot, leg.foot);
            worst_sole = @max(worst_sole, @abs(low));
        }
    }
    try t.expect(worst_sole < 0.1);
}

fn clearance(model: *const data.Model, input: dino.Input, palette: []const data.Mat4, first: i64, second: i64) f64 {
    var lowest = std.math.inf(f64);
    for (model.vertices) |v| {
        var pos: data.Vec = @splat(0);
        var influence: f32 = 0;
        for (v.joints, v.weights) |id, weight| {
            if (weight == 0) continue;
            if (id == first or id == second) influence += weight;
            const at = @import("../rendering/bounds.zig").point(palette[id], v.position);
            pos = geo.add(pos, geo.mul(at, weight));
        }
        if (influence < 0.5) continue;
        const at = geo.add(input.position, geo.mul(pos, @floatCast(input.size)));
        lowest = @min(lowest, at[1] - input.map.?.roadY(at[0], at[2]));
    }
    return lowest;
}

// The second tail joint passes between the Quetzalcoatlus heels as
// it settles to rest. A single ankle check misses a heel still weighted
// to that joint. Check the displayed heel and folded wrists independently.
fn foldedWings(rig: *const Rig, model: *const data.Model, palette: []data.Mat4) !void {
    var map: park.map.Map = undefined;
    map.init();
    defer map.deinit();
    var row = park.animals.defaultDino();
    row.number = 12;
    row.walk = 2.2;
    const behavior = @import("../../game/dinosaurs/behavior.zig").State;
    const input = dino.Input{ .position = .{ 32, 0, 32 }, .dino = &row, .map = &map, .near = true, .dt = 1.0 / 60.0 };
    var low: f64 = 100;
    var high: f64 = -100;
    for ([_]f32{ -1, 1 }) |sign| {
        var state: dino.State = .{};
        for (0..180) |frame| {
            const ramp = std.math.clamp((@as(f32, @floatFromInt(frame)) - 60) / 90, 0, 1);
            const h = sign * (2 + 15 * ramp);
            map.field = .{ .n = 1, .cell = 64, .heights = &.{ -h, h, -h, h } };
            row.state = @floatFromInt(@backingInt(if (frame < 50) behavior.doze else behavior.idle));
            rig.sample(&state, input, palette);
            try checkBends(rig, palette, input);
            if (frame % 10 != 0) continue;
            var gaps: [4]f64 = @splat(100);
            for (model.vertices) |v| {
                var best: usize = 0;
                for (1..4) |k| if (v.weights[k] > v.weights[best]) {
                    best = k;
                };
                for (rig.legs, 0..) |leg, k| {
                    if (leg.foot != v.joints[best]) continue;
                    var point_on_foot: data.Vec = @splat(0);
                    for (v.joints, v.weights) |id, w| {
                        if (w == 0) continue;
                        const at = @import("../rendering/bounds.zig").point(palette[id], v.position);
                        point_on_foot = geo.add(point_on_foot, geo.mul(at, w));
                    }
                    const at = geo.add(input.position, point_on_foot);
                    gaps[k] = @min(gaps[k], at[1] - map.roadY(at[0], at[2]));
                    break;
                }
            }
            for (gaps) |gap| {
                low = @min(low, gap);
                high = @max(high, gap);
            }
        }
    }
    std.debug.print("PTEROSAUR heel and wrist range {d:.2}..{d:.2} cm\n", .{ low * 100, high * 100 });
    try t.expect(low >= -0.08 and high <= 0.08);
}

// Point the pterosaur and hadrosaur toes uphill in opposite directions.
// The sauropod's soles sit at slightly different heights at rest.
// On steep banks a ceratopsian pad or a tyrannosaur's long toes can
// still bury even with the ankle in place. Check the skin against the
// terrain directly underneath each pad.
fn soles(rig: *const Rig, model: *const data.Model, palette: []data.Mat4) !void {
    var map: park.map.Map = undefined;
    map.init();
    defer map.deinit();
    const h: f32 = switch (rig.profile.feet) {
        .rear_toes => 14.4,
        .broad => -19.2,
        else => if (std.mem.eql(u8, rig.profile.name, "sauropod")) 0 else -20.8,
    };
    map.field = .{ .n = 1, .cell = 64, .heights = &.{ h, h, -h, -h } };
    var row = park.animals.defaultDino();
    row.number = 19;
    row.walk = 1.5;
    const input: dino.Input = .{ .position = .{ 32, 0, 32 }, .dino = &row, .map = &map, .near = true };
    var state: dino.State = .{};
    rig.sample(&state, input, palette);
    for (rig.legs) |leg| {
        const minimum = clearance(model, input, palette, leg.foot, leg.foot);
        try t.expect(@abs(minimum) < 0.08);
    }
}

// Follow a running animal through the collapse. On the final skin, knees
// and elbows must keep their bend, both sides fold and all motion stops.
fn collapse(rig: *const Rig, model: *const data.Model, sp: Species, palette: []data.Mat4) !void {
    var map: park.map.Map = undefined;
    map.init();
    defer map.deinit();
    const height = rig.hip * sp.scale;
    for ([_]f32{ 0, 1, -1 }) |grade| {
        const h = grade * 8;
        map.field = .{ .n = 1, .cell = 64, .heights = &.{ -h, 0, 0, h } };
        var input: dino.Input = .{ .position = .{ 32, 0, 32 }, .near = true, .dt = 1.0 / 60.0, .walk = sp.walk_speed, .speed = sp.run_speed, .size = sp.scale, .scale = sp.scale, .map = &map };
        var state: dino.State = .{};
        for (0..64) |_| rig.sample(&state, input, palette);
        input.action = .dead;
        var last = point(rig, palette, input, 0);
        for (0..55) |_| {
            rig.sample(&state, input, palette);
            try checkBends(rig, palette, input);
            const hip = point(rig, palette, input, 0);
            try t.expect(math.length(geo.sub(last, hip)) < height * 0.14);
            last = hip;
        }
        try t.expectEqual(1, state.fall);
        try t.expectEqual(0, state.planted);
        for (rig.legs) |leg| {
            const hip = point(rig, palette, input, leg.thigh);
            const knee = point(rig, palette, input, leg.shin);
            const ankle = point(rig, palette, input, leg.foot);
            const length = math.length(geo.sub(hip, knee)) + math.length(geo.sub(knee, ankle));
            try t.expect(math.length(geo.sub(hip, ankle)) < 0.85 * length);
        }
        const ribs = clearance(model, input, palette, 0, 0) / height;
        const cheek = clearance(model, input, palette, rig.tracks.bones[3], rig.tracks.bones[4]) / height;
        const tail = clearance(model, input, palette, rig.tracks.bones[8], rig.tracks.bones[8]) / height;
        // On broad shoulders the lower arm supports the rib cage.
        // Check the contact on the skinned mesh, including the snout.
        try t.expect(ribs > -0.04 and ribs < 0.24);
        try t.expect(@abs(cheek) < 0.06 and @abs(tail) < 0.03);
        var paused: [data.max_bones]data.Mat4 = undefined;
        input.dt = 1;
        rig.sample(&state, input, &paused);
        try t.expectEqualSlices(data.Mat4, palette, paused[0..palette.len]);
        // First seen after loading or culling. A carcass cannot keep
        // breathing or change its rest pose with the previous gait.
        var row = park.animals.defaultDino();
        row.walk = sp.walk_speed;
        row.flags = park.spatial.DEAD;
        const plan: @import("../../game/dinosaurs/dinos.zig").Plan = .{ .dead_s = 0.5 };
        input.plan = &plan;
        input.dino = &row;
        input.dt = 0;
        state = .{};
        rig.sample(&state, input, &paused);
        try t.expectEqualSlices(data.Mat4, palette, paused[0..palette.len]);
    }
}

// Load actual models to verify that the pose kernel receives a moving
// gaze target, tree browsing and opposing swimming strokes.
fn attention(rig: *const Rig, sp: Species, palette: []data.Mat4) !void {
    var row = park.animals.defaultDino();
    row.walk = sp.walk_speed;
    row.number = 3;
    const ai = @import("../../game/dinosaurs/behavior.zig");
    var plan = @import("../../game/dinosaurs/dinos.zig").Plan{};
    var input = dino.Input{ .dt = dt, .dino = &row, .plan = &plan, .size = sp.scale, .scale = sp.scale };
    var state = dino.State{};
    row.state = @backingInt(ai.State.watch);
    input.focus = .{ 5, 25, 8 };
    rig.sample(&state, input, palette);
    try t.expect(state.clock.head_yaw > 0.5 and state.clock.head_pitch < -0.5);
    input.focus = .{ -5, 0, 8 };
    for (0..180) |_| rig.sample(&state, input, palette);
    try t.expect(state.clock.head_yaw < -0.5 and state.clock.head_pitch > -0.22);
    // Inspecting a nest, the head turns to it and goes down to sniff.
    row.state = @backingInt(ai.State.idle);
    input.sniff = true;
    for (0..180) |_| rig.sample(&state, input, palette);
    try t.expect(state.clock.head_yaw < -0.4 and state.clock.head_pitch > 0.02);
    input.sniff = false;
    input.focus = null;
    row.state = @backingInt(ai.State.eat);
    plan.wild.food = .tree;
    for (0..160) |_| rig.sample(&state, input, palette);
    try t.expect(state.clock.head_pitch < 0);
    plan.wild.food = .grass;
    for (0..160) |_| rig.sample(&state, input, palette);
    try t.expect(state.clock.head_pitch > 0);
    row.state = @backingInt(ai.State.swim);
    input.afloat = true;
    row.speed = 2.4;
    const hip = sp.scale * rig.hip;
    var ahead: [2]f64 = @splat(0);
    for (0..320) |_| {
        rig.sample(&state, input, palette);
        try checkBends(rig, palette, input);
        const r = point(rig, palette, input, rig.legs[0].foot);
        const l = point(rig, palette, input, rig.legs[1].foot);
        ahead[0] = @max(ahead[0], l[2] - r[2]);
        ahead[1] = @max(ahead[1], r[2] - l[2]);
    }
    for (ahead) |gap| try t.expect(gap > 0.21 * hip);
    try t.expectApproxEqAbs(ahead[0], ahead[1], 0.01 * hip);
}

// Exercise the skinned waterline, including a return with no fishing bank.
// Sample at rest, at cruising speed, and during the transition onto land.
fn swimming(rig: *const Rig, sp: Species, palette: []data.Mat4) !void {
    var map: park.map.Map = undefined;
    map.init();
    defer map.deinit();
    map.field = .{ .n = 1, .cell = 64, .heights = &.{ 0, 0, 0, 0 } };
    map.water_level = sp.float * sp.scale;
    var row = park.animals.defaultDino();
    row.walk = sp.walk_speed;
    row.number = 9;
    row.state = park.animals.DS.DS_RETURN_BANK;
    var input: dino.Input = .{ .dino = &row, .dt = dt, .afloat = true, .map = &map, .near = true, .size = sp.scale, .scale = sp.scale };
    var state: dino.State = .{};
    const tip: usize = @intCast(rig.tracks.bones[8]);
    const hip = sp.scale * rig.hip;
    // A sweep follows the tail's reach behind the hips, not the height of the legs.
    const reach = sp.scale * @abs(rig.bones[tip].inverse_bind[14] - rig.bones[0].inverse_bind[14]);
    for ([_]f64{ 0, 2.4 }, 0..) |speed, take| {
        row.speed = speed;
        var sweep: f64 = 0;
        var low: f64 = std.math.inf(f64);
        var high: f64 = -low;
        for (0..480) |frame| {
            input.swim_seconds = @as(f64, @floatFromInt(take * 480 + frame)) * dt;
            rig.sample(&state, input, palette);
            try checkBends(rig, palette, input);
            try t.expectEqual(0, state.planted);
            const tail = point(rig, palette, input, tip);
            const body = point(rig, palette, input, 0);
            const head = point(rig, palette, input, @intCast(rig.tracks.bones[3]));
            sweep = @max(sweep, @abs(tail[0]));
            high = @max(high, body[1]);
            low = @min(low, body[1]);
            // The hips ride at the surface, or as far under it as the
            // species floats deeper than its legs are long.
            try t.expect(@abs(body[1] + @max(0, map.water_level - hip) - map.water_level) < 0.12 * hip);
            try t.expect(head[1] > map.water_level - 0.10 * hip);
            for (rig.legs, 0..) |leg, k| {
                const ankle = point(rig, palette, input, leg.foot);
                try t.expect(ankle[1] > leg.sole * sp.scale + 0.02 * hip and ankle[1] < map.water_level);
                if (k < 2) {
                    try t.expect(ankle[2] < body[2] - 0.12 * hip);
                } else {
                    const elbow = point(rig, palette, input, leg.shin);
                    try t.expect(elbow[1] < map.water_level);
                }
            }
        }
        try t.expect(if (speed == 0) sweep > 0.03 * reach and sweep < 0.1 * reach else sweep > 0.2 * reach);
        try t.expect(high - low > 0.01 * hip);
        var paused: [data.max_bones]data.Mat4 = undefined;
        input.dt = 0;
        rig.sample(&state, input, &paused);
        try t.expectEqualSlices(data.Mat4, palette, paused[0..palette.len]);
        input.dt = dt;
    }
    const deep = map.water_level;
    var old: data.Vec = point(rig, palette, input, 0);
    for (0..240) |frame| {
        const now = @as(f64, @floatFromInt(frame + 1)) / 240;
        map.water_level = deep * (1 - now);
        input.swim_seconds = 8 + 2 * now;
        input.afloat = map.water_level > 0;
        rig.sample(&state, input, palette);
        try checkBends(rig, palette, input);
        const next = point(rig, palette, input, 0);
        try t.expect(math.length(geo.sub(next, old)) < 0.04 * hip);
        old = next;
    }
    try t.expectEqual(1, state.planted);
}

fn actions(rig: *const Rig, sp: Species, palette: []data.Mat4) !void {
    var state: dino.State = .{};
    var input: dino.Input = .{ .dt = 1.0 / 60.0, .size = sp.scale, .scale = sp.scale, .walk = sp.walk_speed };
    const jaw: usize = @intCast(rig.tracks.bones[4]);
    rig.sample(&state, input, palette);
    try checkBends(rig, palette, input);
    const rest = palette[jaw];
    input.action = .drink;
    for (0..90) |_| rig.sample(&state, input, palette);
    try t.expect(state.clock.head_pitch > 0.05 and !std.meta.eql(rest, palette[jaw]));
    input.action = .sleep;
    for (0..180) |_| {
        rig.sample(&state, input, palette);
        try checkBends(rig, palette, input);
    }
    try t.expect(state.clock.crouch > 0.99);
    for (rig.legs) |leg| {
        const foot = point(rig, palette, input, leg.foot);
        try t.expectApproxEqAbs(leg.sole * sp.scale, foot[1], 0.001);
    }
    input.action = .swim;
    for (0..180) |_| {
        rig.sample(&state, input, palette);
        try checkBends(rig, palette, input);
    }
    const bite_s = rig.profile.hunt[0];
    if (bite_s > 0) {
        state = .{};
        input.action = .bite;
        var gape: f64 = 0;
        for (0..@intFromFloat(@ceil(60 * bite_s))) |_| {
            rig.sample(&state, input, palette);
            gape = @max(gape, state.clock.jaw_open);
        }
        try t.expect(gape > 0.5 * rig.profile.hunt[1] and state.clock.jaw_open < gape * 0.5);
    }
    for (palette) |m| for (m) |x| try t.expect(std.math.isFinite(x));

    var row = park.animals.defaultDino();
    row.number = 13;
    row.walk = sp.walk_speed;
    row.speed = sp.walk_speed;
    row.z = 1;
    const before = row;
    state = .{};
    input.dino = &row;
    input.near = true;
    input.heading = 1.2;
    rig.sample(&state, input, palette);
    var paused: [data.max_bones]data.Mat4 = undefined;
    input.dt = 0;
    rig.sample(&state, input, &paused);
    try t.expectEqualSlices(data.Mat4, palette, paused[0..palette.len]);
    try t.expectEqualDeep(before, row);

    // Open a save while paused. The drinker should already be at the water.
    state = .{};
    row.speed = 0;
    row.state = @backingInt(@import("../../game/dinosaurs/behavior.zig").State.drink);
    rig.sample(&state, input, palette);
    try t.expect(state.clock.head_pitch > 0.05);
    rig.sample(&state, input, &paused);
    try t.expectEqualSlices(data.Mat4, palette, paused[0..palette.len]);
}

test "dinosaur rigs keep their footing on level ground and 10 and 35 percent grades" {
    const roster = try std.json.parseFromSlice(Roster, t.allocator, @import("../../integration/catalog.zig").source, .{ .ignore_unknown_fields = true });
    defer roster.deinit();
    var report: Report = .{};
    var steep: Report = .{};
    for (roster.value.species) |sp| {
        var arena = std.heap.ArenaAllocator.init(t.allocator);
        defer arena.deinit();
        const a = arena.allocator();
        const name = try std.fmt.allocPrint(a, "assets/models/{s}.glb", .{sp.model});
        const bytes = try std.Io.Dir.cwd().readFileAlloc(t.io, name, a, .limited(16 * 1024 * 1024));
        var model = try @import("../../core/assets/glb.zig").parse(a, bytes);
        const rig = try Rig.init(a, &model, sp.model);
        var scratch: [data.max_bones]data.Mat4 = undefined;
        const palette = scratch[0..model.bones.len];
        const source = model.vertices;
        try rig.fitSkin(a, &model);
        if (std.mem.eql(u8, sp.model, "pterosaur")) {
            try t.expect(model.vertices.ptr != source.ptr);
            var changed: usize = 0;
            for (model.vertices, source) |v, original| {
                var total: f32 = 0;
                for (v.weights) |w| {
                    try t.expect(w >= 0 and w <= 1.0001);
                    total += w;
                }
                try t.expectApproxEqAbs(@as(f32, 1), total, 0.0001);
                try t.expectEqual(original.joints, v.joints);
                if (std.meta.eql(v.weights, original.weights)) continue;
                changed += 1;
                const leg = rig.legs[@intFromBool(v.position[0] > 0)];
                try t.expect(v.position[1] < leg.sole);
                for (v.joints, original.weights, v.weights) |id, before, after| {
                    if (after > before) try t.expect(id == leg.foot and before > 0);
                }
            }
            try t.expect(changed > 0 and changed < source.len);
            try foldedWings(&rig, &model, palette);
            try soles(&rig, &model, palette);
        } else {
            // Only thigh weights away from the leg move, to the body.
            for (model.vertices, source) |v, original| {
                try t.expectEqual(original.position, v.position);
                var total: f32 = 0;
                for (v.weights) |w| total += w;
                try t.expectApproxEqAbs(@as(f32, 1), total, 0.001);
            }
            if (rig.profile.feet == .broad or std.mem.eql(u8, sp.model, "sauropod") or
                std.mem.eql(u8, sp.model, "ceratopsian") or std.mem.eql(u8, sp.model, "tyrannosaur"))
                try soles(&rig, &model, palette);
        }
        try actions(&rig, sp, palette);
        try attention(&rig, sp, palette);
        if (rig.profile.aquatic) try swimming(&rig, sp, palette);
        try collapse(&rig, &model, sp, palette);
        try freeStride(&rig, sp, palette);
        try limping(&rig, &model, sp, palette);
        try motion(&rig, sp, palette);
        try pivot(&rig, sp, palette);
        if (std.mem.eql(u8, sp.model, "raptor")) try bank(&rig, &model, palette);

        const walk = sp.walk_speed;
        for ([_]f64{ -1, 1 }) |sign| {
            try hillside(&rig, sp, @floatCast(0.35 * sign), palette);
            try steep.check(&rig, sp, 0.8 * walk, 3.5 * sign, palette);
        }
        for ([_]f64{ 0, 1, -1 }) |slope| {
            for ([_]f64{ -@max(0.6, walk * 0.35), -0.5 * walk, 0.5 * walk, walk, sp.run_speed }) |speed|
                try report.check(&rig, sp, speed, slope, palette);
        }
        const end: usize = @intFromFloat(@ceil(10 * sp.run_speed / walk));
        for (1..end) |i| {
            if (i == 5 or i == 10) continue;
            try report.check(&rig, sp, @as(f64, @floatFromInt(i)) * 0.1 * walk, 0, palette);
        }
        const bones = try a.dupe(data.Bone, model.bones);
        model.bones = bones;
        bones[0].parent = 0;
        try t.expectError(error.InvalidDinosaurRig, Rig.init(a, &model, sp.model));
        bones[0].parent = null;
        bones[0].inverse_bind[12] += 1;
        try t.expectError(error.InvalidDinosaurBind, Rig.init(a, &model, sp.model));
        model.bones = rig.bones;
        model.clips = &.{};
        try t.expectError(error.MissingDinosaurClip, Rig.init(a, &model, sp.model));
    }
    // Meters. The largest are the Stegosaurus at a run and the Brachiosaurus,
    // whose hips are 5.8 m up. Each case also has a limit by its own height.
    try t.expect(report.horizontal <= 0.0175 and report.vertical <= 0.0237);
    std.debug.print("DINO GAIT {d} rigs, {d} cases, max horizontal {d:.3} mm, vertical {d:.3} mm\n", .{
        roster.value.species.len, report.cases, report.horizontal * 1000, report.vertical * 1000,
    });
    std.debug.print("DINO SLOPE {d} cross-slope cases and {d} uphill/downhill transitions\n", .{ steep.cases, 2 * roster.value.species.len });
}

test "dinosaur rigs keep the knee and elbow pole when a ledge pushes the ankle towards its socket" {
    for ([_]bool{ false, true }) |front| {
        for ([_]f32{ 0.72, 1.4 }) |length| {
            for ([_]f32{ 0.01, 0.1, 0.35, 0.7, 1.3, 2.5 }) |height| {
                var thigh: math.Joint = .{ .position = .{ 0, 2, 0 } };
                var shin: math.Joint = .{ .position = .{ 0, 1, 0 } };
                var foot: math.Joint = .{ .position = .{ 0, 1 - length, 0 } };
                math.reachLimb(&thigh, &shin, &foot, .{ 0, 2 - height, 0 }, math.identity, front, 1);
                const upper = geo.sub(shin.position, thigh.position);
                const lower = geo.sub(foot.position, shin.position);
                const bend = geo.cross(upper, lower)[0];
                try t.expect(if (front) bend < 0 else bend > 0);
                const stretch = math.length(upper);
                try t.expect(stretch >= 0.999 and stretch <= 1.121);
                try t.expectApproxEqAbs(length * stretch, math.length(lower), 0.0001);
                try t.expectEqual(data.Vec{ 0, 2, 0 }, thigh.position);
            }
        }
    }
}

test "sedated pterosaur rests its bill above both banks while the folded wrists support its weight" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const bytes = try std.Io.Dir.cwd().readFileAlloc(t.io, "assets/models/pterosaur.glb", a, .limited(16 * 1024 * 1024));
    var model = try @import("../../core/assets/glb.zig").parse(a, bytes);
    const rig = try Rig.init(a, &model, "pterosaur");
    try rig.fitSkin(a, &model);
    var scratch: [data.max_bones]data.Mat4 = undefined;
    const palette = scratch[0..model.bones.len];
    var map: park.map.Map = undefined;
    map.init();
    defer map.deinit();
    var row = park.animals.defaultDino();
    row.number = 12;
    row.walk = 2.2;
    row.state = @floatFromInt(@backingInt(@import("../../game/dinosaurs/behavior.zig").State.sleep));
    const input = dino.Input{ .position = .{ 32, 0, 32 }, .dino = &row, .map = &map, .near = true };
    var low: f64 = 100;
    var high: f64 = -100;
    for ([_]f32{ 0, -8, 8, -14.4, 14.4 }) |grade| {
        map.field = .{ .n = 1, .cell = 64, .heights = &.{ grade, grade, -grade, -grade } };
        var state = dino.State{};
        rig.sample(&state, input, palette);
        try checkBends(&rig, palette, input);
        const bill = clearance(&model, input, palette, rig.tracks.bones[3], rig.tracks.bones[4]);
        std.debug.print("SLEEP grade={d:.2} head floor={d:.3}\n", .{ grade / 32, bill });
        for (rig.legs) |leg| {
            const touch = clearance(&model, input, palette, leg.foot, leg.foot);
            try t.expect(@abs(touch) <= 0.08);
        }
        low = @min(low, bill);
        high = @max(high, bill);
    }
    try t.expect(low >= 0 and high < 0.8);
}

test "herbivores draw their strike: kick, gore and tail swing landing at contact" {
    const ecology = @import("../../game/dinosaurs/ecology.zig");
    const Plan = @import("../../game/dinosaurs/dinos.zig").Plan;
    const cases = [_]struct { model: []const u8, kind: ecology.SpeciesId, action: dino.Action }{
        .{ .model = "sauropod", .kind = .brachiosaurus, .action = .kick },
        .{ .model = "hadrosaur", .kind = .edmontosaurus, .action = .kick },
        .{ .model = "thescelosaur", .kind = .thescelosaurus, .action = .kick },
        .{ .model = "ceratopsian", .kind = .triceratops, .action = .gore },
        .{ .model = "stegosaur", .kind = .stegosaurus, .action = .tail_swing },
        .{ .model = "ankylosaur", .kind = .ankylosaurus, .action = .tail_swing },
    };
    for (cases) |case| {
        var arena = std.heap.ArenaAllocator.init(t.allocator);
        defer arena.deinit();
        const a = arena.allocator();
        const name = try std.fmt.allocPrint(a, "assets/models/{s}.glb", .{case.model});
        const bytes = try std.Io.Dir.cwd().readFileAlloc(t.io, name, a, .limited(16 * 1024 * 1024));
        var model = try @import("../../core/assets/glb.zig").parse(a, bytes);
        const rig = try Rig.init(a, &model, case.model);
        var scratch: [2][data.max_bones]data.Mat4 = undefined;
        const idle = scratch[0][0..model.bones.len];
        const struck = scratch[1][0..model.bones.len];

        var row = park.animals.defaultDino();
        row.number = 7;
        row.walk = 2;
        var plan: Plan = .{};
        plan.wild.kind = case.kind;
        const input = dino.Input{ .position = .{ 32, 0, 32 }, .dino = &row, .plan = &plan };
        var calm: dino.State = .{};
        try t.expectEqual(dino.Action.idle, input.activity(&calm, 0));
        rig.sample(&calm, input, idle);

        // The same animal at contact, its target off to its +X side.
        const period = ecology.Weapon.period(case.kind);
        plan.wild.manual = .{ .action = .strike, .remaining = period * (1 - park.pose.impact), .dx = 1, .dz = 0.2 };
        var state: dino.State = .{};
        try t.expectEqual(case.action, input.activity(&state, 0));
        rig.sample(&state, input, struck);
        try t.expectEqual(case.action, state.strike);
        try t.expectApproxEqAbs(park.pose.impact, state.strike_t, 0.07);
        try t.expectEqual(@as(f64, 1), state.strike_side);
        try checkBends(&rig, struck, input);
        var moved: f32 = 0;
        for (idle, struck) |x, y| for (x, y) |p, q| {
            moved = @max(moved, @abs(p - q));
        };
        try t.expect(moved > 0.05);
        // The kicking foot is the one on the target's side, ahead of the other.
        if (case.action == .kick) {
            const k: usize = if (rig.legs.len == 4) 3 else 1;
            const kick = point(&rig, struck, input, rig.legs[k].foot);
            const other = point(&rig, struck, input, rig.legs[k - 1].foot);
            try t.expect(kick[2] - other[2] > 0.1 * rig.hip);
        }

        // Once the strike is over the pose fades back to the calm one.
        plan.wild.manual = .{};
        var later = input;
        later.dt = 1.0 / 60.0;
        for (0..30) |_| rig.sample(&state, later, struck);
        try t.expectEqual(@as(f64, 0), state.strike_w);
    }
}

test "dinosaur legs never jump as an animal lies down, gets up, stops or dies" {
    const roster = try std.json.parseFromSlice(Roster, t.allocator, @import("../../integration/catalog.zig").source, .{ .ignore_unknown_fields = true });
    defer roster.deinit();
    for (roster.value.species) |sp| {
        var arena = std.heap.ArenaAllocator.init(t.allocator);
        defer arena.deinit();
        const a = arena.allocator();
        const name = try std.fmt.allocPrint(a, "assets/models/{s}.glb", .{sp.model});
        const bytes = try std.Io.Dir.cwd().readFileAlloc(t.io, name, a, .limited(16 * 1024 * 1024));
        var model = try @import("../../core/assets/glb.zig").parse(a, bytes);
        const rig = try Rig.init(a, &model, sp.model);
        var palette: [data.max_bones]data.Mat4 = undefined;
        var state: dino.State = .{};
        var input: dino.Input = .{ .dt = dt, .near = true, .size = sp.scale, .scale = sp.scale, .walk = sp.walk_speed };
        const acts = [_]dino.Action{ .idle, .sleep, .idle, .idle, .idle, .idle, .dead };
        const paces = [_]f64{ 0, 0, 0, 1, 0, 1, 0 };
        var last: [4]data.Vec = undefined;
        var seen = false;
        for (acts, paces, 0..) |action, pace, act| {
            // Lying down and getting up are slow. Raptors step fast.
            const most: f32 = if (act == 1 or act == 2) 0.03 else 0.1;
            input.action = action;
            // The walk comes and goes over about a second, as in the park.
            for (0..480) |i| {
                const ramp = @min(1, @as(f64, @floatFromInt(i)) * dt);
                input.speed += (pace * sp.walk_speed - input.speed) * ramp * 0.1;
                input.position[2] += @floatCast(input.speed * dt);
                rig.sample(&state, input, palette[0..model.bones.len]);
                for (rig.legs, last[0..rig.legs.len]) |leg, *before| {
                    const knee = geo.sub(point(&rig, palette[0..model.bones.len], input, leg.shin), input.position);
                    const moved = math.length(geo.sub(knee, before.*)) / (sp.scale * rig.hip);
                    if (seen) try t.expect(moved < most);
                    if (leg.hock) |hock| if (action != .dead) {
                        // Its bones keep their length while it folds.
                        const skin = palette[0..model.bones.len];
                        const shank = math.length(geo.sub(point(&rig, skin, input, hock.bone), point(&rig, skin, input, leg.foot)));
                        try t.expectApproxEqRel(sp.scale * math.length(hock.up), @as(f64, shank), 0.05);
                    };
                    before.* = knee;
                }
                seen = true;
            }
        }
    }
}

test "dinosaur rigs stalk low with a level head, lift each foot over the ground and hold still in mid step" {
    const ecology = @import("../../game/dinosaurs/ecology.zig");
    const stalking = @import("../../game/dinosaurs/stalking.zig");
    const Plan = @import("../../game/dinosaurs/dinos.zig").Plan;
    const roster = try std.json.parseFromSlice(Roster, t.allocator, @import("../../integration/catalog.zig").source, .{ .ignore_unknown_fields = true });
    defer roster.deinit();
    for ([_]struct { []const u8, ecology.SpeciesId }{
        .{ "raptor", .deinonychus },
        .{ "theropod", .allosaurus },
        .{ "tyrannosaur", .tyrannosaurus },
        .{ "spinosaur", .spinosaurus },
        .{ "pterosaur", .quetzalcoatlus },
    }) |case| {
        errdefer std.debug.print("{s}\n", .{case[0]});
        const sp = for (roster.value.species) |sp| {
            if (std.mem.eql(u8, sp.model, case[0])) break sp;
        } else unreachable;
        var arena = std.heap.ArenaAllocator.init(t.allocator);
        defer arena.deinit();
        const a = arena.allocator();
        const name = try std.fmt.allocPrint(a, "assets/models/{s}.glb", .{case[0]});
        const bytes = try std.Io.Dir.cwd().readFileAlloc(t.io, name, a, .limited(16 * 1024 * 1024));
        var model = try @import("../../core/assets/glb.zig").parse(a, bytes);
        const rig = try Rig.init(a, &model, case[0]);
        var scratch: [data.max_bones]data.Mat4 = undefined;
        const palette = scratch[0..model.bones.len];
        const height: f32 = @floatCast(sp.scale * rig.hip);
        var row = park.animals.defaultDino();
        row.number = 7;
        row.walk = sp.walk_speed;
        row.dflags = park.animals.DF.DF_CONTROLLED;
        var plan: Plan = .{};
        plan.wild.kind = case[1];
        var input: dino.Input = .{ .dino = &row, .plan = &plan, .size = sp.scale, .scale = sp.scale, .dt = dt, .near = true };
        var state: dino.State = .{};
        const head: usize = @intCast(rig.tracks.bones[3]);
        var before: [4]data.Vec = undefined;
        var knees: [4]data.Vec = undefined;
        var upright: f32 = 0;
        var lowest = std.math.inf(f32);
        var highest: f32 = 0;
        for (0..12 * 120) |i| {
            const time = @as(f64, @floatFromInt(i)) * dt;
            // It walks, stalks, holds still, stalks on and is off at a sprint.
            const stalks = time >= 3 and time < 10;
            const want = sp.walk_speed * @as(f64, if (time >= 7 and time < 8.5) 0 else if (stalks) 0.85 else if (time >= 10) 2.4 else 1);
            row.speed += std.math.clamp(want - row.speed, -4 * dt, 6 * dt);
            row.state = if (row.speed > 0) 1 else 0;
            row.flags = park.spatial.CARNIVORE | if (stalks) park.spatial.STALKING else 0;
            input.position[2] += @floatCast(row.speed * dt);
            rig.sample(&state, input, palette);
            try checkBends(&rig, palette, input);
            const skull = point(&rig, palette, input, head)[1] / height;
            if (i == 2 * 120) upright = skull;
            if (time > 5 and time < 7) {
                lowest = @min(lowest, skull);
                highest = @max(highest, skull);
            }
            for (rig.legs, 0..) |leg, k| {
                const foot = point(&rig, palette, input, leg.foot);
                const knee = point(&rig, palette, input, leg.shin);
                // No foot goes under, and one that carries it stays put.
                try t.expect(foot[1] > (leg.sole + leg.clearance) * sp.scale - 0.03 * height);
                const phase = @mod(state.clock.phase / tau + leg.offset, 1);
                if (time > 5 and time < 6.8 and phase > 0.05 and phase < 0.55)
                    try t.expect(std.math.hypot(foot[0] - before[k][0], foot[2] - before[k][2]) < 0.004 * height);
                // No knee snaps through. A plain walk already reaches 0.09.
                if (i > 0) try t.expect(math.length(geo.sub(geo.sub(knee, knees[k]), .{ 0, 0, @floatCast(row.speed * dt) })) < 0.11 * height);
                before[k] = foot;
                knees[k] = knee;
            }
            if (i == 8 * 120 + 40 and rig.legs.len == 2) try t.expect(@abs(before[0][2] - before[1][2]) > 0.02 * height);
        }
        const low: f32 = @floatCast(stalking.of(case[1]).low);
        try t.expect(highest < upright - 0.12 - 0.15 * low);
        // It carries its head steady, but for a raptor's or pterosaur's nod.
        try t.expect(highest - lowest < 0.1 * upright);
        try t.expect(state.prowl < 0.01);
    }
}

test "a gaunt animal is slimmer, and still rests on the ground asleep and dead" {
    var map: park.map.Map = undefined;
    map.init();
    defer map.deinit();
    map.field = .{ .n = 1, .cell = 64, .heights = &.{ 0, 0, 0, 0 } };
    const roster = try std.json.parseFromSlice(Roster, t.allocator, @import("../../integration/catalog.zig").source, .{ .ignore_unknown_fields = true });
    defer roster.deinit();
    for (roster.value.species) |sp| {
        var arena = std.heap.ArenaAllocator.init(t.allocator);
        defer arena.deinit();
        const a = arena.allocator();
        const name = try std.fmt.allocPrint(a, "assets/models/{s}.glb", .{sp.model});
        const bytes = try std.Io.Dir.cwd().readFileAlloc(t.io, name, a, .limited(16 * 1024 * 1024));
        var model = try @import("../../core/assets/glb.zig").parse(a, bytes);
        const rig = try Rig.init(a, &model, sp.model);
        for ([_]dino.Action{ .idle, .sleep, .dead }) |action| {
            var low: [2]f64 = undefined;
            var wide: [2]f32 = undefined;
            for ([_]f64{ 1, 0 }, &low, &wide) |flesh, *bottom, *width| {
                const plan: @import("../../game/dinosaurs/dinos.zig").Plan = .{ .flesh = flesh };
                var state: dino.State = .{};
                var palette: [data.max_bones]data.Mat4 = undefined;
                const input: dino.Input = .{ .position = .{ 32, 0, 32 }, .plan = &plan, .action = action, .dt = dt, .near = true, .size = 1, .scale = sp.scale, .walk = sp.walk_speed, .map = &map };
                for (0..480) |_| rig.sample(&state, input, palette[0..model.bones.len]);
                bottom.* = clearance(&model, input, palette[0..model.bones.len], 0, 0) / rig.hip;
                width.* = math.length(palette[0][0..3].*);
            }
            try t.expect(wide[1] < 0.6 * wide[0]);
            if (action == .idle) {
                try t.expect(low[1] > low[0]);
            } else if (action == .dead or rig.lie != null) {
                // The pterosaur sleeps on its folded wings.
                try t.expect(low[1] > -0.01 and low[1] < low[0] + 0.03);
            }
        }
    }
}
