//! Headless motion comparison on any playable park or reserve save.
//! Pass a tick count followed by pairs, rigs or a single dinosaur row.
const std = @import("std");
const park = @import("park");
const sim = @import("src/game/simulation/simulation.zig");
const Sim = sim.Simulation;
const format = @import("src/saves/format.zig");
const sp = park.spatial;
const an = park.animals;
const ai = @import("src/game/dinosaurs/behavior.zig");
const contacts = @import("src/model_contacts.zig");
const skin = @import("src/core/assets/model_data.zig");
const bounds = @import("src/presentation/rendering/bounds.zig");
const geo = @import("src/presentation/rendering/mesh.zig");
const poses = @import("src/presentation/wild_pose.zig");
const residents = @import("src/presentation/residents.zig");
const dino = @import("src/presentation/animation/dino_rig.zig");
const out = std.debug.print;
const fps = 60;
const per_tick = fps / @import("src/integration/clock.zig").HZ;

fn f(i: anytype) f64 {
    return @floatFromInt(i);
}

const Axis = struct {
    x: f64,
    z: f64,
    fn dot(a: Axis, b: Axis) f64 {
        return a.x * b.x + a.z * b.z;
    }
};

const Part = struct {
    center: Axis,
    axis: [2]Axis,
    half: [2]f64,

    fn at(d: *const an.Dino, shape: park.map.Shape) Part {
        const yaw = d.heading + shape.angle;
        const axis = Axis{ .x = @sin(yaw), .z = @cos(yaw) };
        const length = shape.front + shape.back;
        const offset = 0.5 * (shape.front - shape.back);
        return .{
            .center = .{ .x = d.x + shape.pivot * @sin(d.heading) + offset * axis.x, .z = d.z + shape.pivot * @cos(d.heading) + offset * axis.z },
            .axis = .{ axis, .{ .x = axis.z, .z = -axis.x } },
            .half = .{ length * 0.5, shape.half },
        };
    }
    fn radius(p: Part, v: Axis) f64 {
        return @abs(v.dot(p.axis[0])) * p.half[0] + @abs(v.dot(p.axis[1])) * p.half[1];
    }
    fn overlap(p: Part, q: Part) bool {
        const gap = Axis{ .x = q.center.x - p.center.x, .z = q.center.z - p.center.z };
        for (p.axis ++ q.axis) |v| {
            if (@abs(v.dot(gap)) >= p.radius(v) + q.radius(v)) return false;
        }
        return true;
    }
};

const Pair = struct {
    minimum: f64 = std.math.inf(f64),
    samples: usize = 0,
    touch: usize = 0,
    trunk: usize = 0,
    busy: usize = 0,
    last: u64 = 0,
    run: usize = 0,
    worst: usize = 0,
    tick: u64 = 0,

    fn add(p: *Pair, a: *const an.Dino, b: *const an.Dino, now: u64) void {
        p.samples += 1;
        const dist = an.hyp(a.x - b.x, a.z - b.z);
        p.minimum = @min(p.minimum, dist);
        if (@abs(a.y - b.y) > @max(a.girth + b.girth, 1.0)) return;
        var lhs: [3]park.map.Shape = undefined;
        var rhs: [3]park.map.Shape = undefined;
        const right = an.Animals.bodyOf(b, &rhs);
        for (an.Animals.bodyOf(a, &lhs), 0..) |u, i| {
            const first = Part.at(a, u);
            for (right, 0..) |v, j| {
                if (!first.overlap(Part.at(b, v))) continue;
                p.touch += 1;
                if (i == 0 and j == 0) {
                    p.trunk += 1;
                    p.run = if (p.last + 1 == now) p.run + 1 else 1;
                    p.last = now;
                    if (p.run > p.worst) {
                        p.worst = p.run;
                        p.tick = now;
                    }
                    if (a.speed > 0.05 or b.speed > 0.05) p.busy += 1;
                    if (p.run == 15 or p.run == 45 or p.run == 90) {
                        out("CONTACT tick={d} ticks={d} gap={d:.3}", .{ now, p.run, dist });
                        for ([_]*const an.Dino{ a, b }) |d| out(" #{d:.0} {s} speed={d:.2} girth={d:.2} width={d:.2} front={d:.2} rear={d:.2} skip={d:.0} shy={d:.2},{d:.2} az={d:.2} xyz={d:.2},{d:.2},{d:.2}", .{ d.number, @tagName(ai.state(d)), d.speed, d.girth, d.trunk_half, d.trunk_front, d.trunk_back, d.skip, d.shy_x, d.shy_z, d.heading, d.x, d.y, d.z });
                        out("\n", .{});
                    }
                }
                return;
            }
        }
    }
};

fn nearby(s: *Sim, ticks: usize) !void {
    const herd = &s.population.?.herd;
    const k = herd.kernel;
    var pairs = std.array_hash_map.Auto(u64, Pair).empty;
    defer pairs.deinit(s.allocator);
    for (0..ticks) |_| {
        try s.step();
        for (k.d_live, 0..) |live, i| {
            if (live == 0) continue;
            const a = k.dinoRow(i);
            if (a.has(sp.CARRIED | sp.GONE | sp.DEAD) or herd.plans[i].wild.airborne) continue;
            var around = k.index.near(a.x, a.z, 32);
            while (around.next()) |e| {
                if (e.kind() != sp.DINO or e.row() <= i or e.flags & (sp.CARRIED | sp.GONE | sp.DEAD) != 0) continue;
                const b = k.dinoAt(@intCast(e.row())) orelse continue;
                if (herd.plans[e.row()].wild.airborne or b.has(sp.CARRIED | sp.GONE | sp.DEAD) or an.hyp(a.x - b.x, a.z - b.z) > 32) continue;
                const id = (@as(u64, @intFromFloat(a.number)) << 32) | @as(u64, @intFromFloat(b.number));
                const slot = try pairs.getOrPut(s.allocator, id);
                if (!slot.found_existing) slot.value_ptr.* = .{};
                slot.value_ptr.add(a, b, s.time.tick);
            }
        }
    }
    var hits: usize = 0;
    var trunks: usize = 0;
    var frames: usize = 0;
    var worst: usize = 0;
    for (pairs.keys(), pairs.values()) |id, row| {
        frames += row.samples;
        hits += row.touch;
        trunks += row.trunk;
        worst = @max(worst, row.worst);
        if (row.touch == 0 and id != 0x100000002) continue;
        out("PAIR {d} {d} samples={d} min={d:.3} touch={d} trunk={d} moving={d} longest={d} tick={d}\n", .{ id >> 32, @as(u32, @truncate(id)), row.samples, row.minimum, row.touch, row.trunk, row.busy, row.worst, row.tick });
    }
    out("PAIRS ticks={d} pairs={d} frames={d} touches={d} trunk={d} longest={d}\n", .{ ticks, pairs.count(), frames, hits, trunks, worst });
}

fn joint(rig: *const dino.Rig, palette: []const skin.Mat4, world: skin.Mat4, id: usize) skin.Vec {
    const bind = rig.bones[id].inverse_bind;
    var rest: skin.Vec = undefined;
    for (&rest, 0..) |*x, i| x.* = -geo.dot(bind[i * 4 ..][0..3].*, bind[12..15].*);
    return bounds.point(world, bounds.point(palette[id], rest));
}

const Report = struct {
    joint_samples: usize = 0,
    inverted: usize = 0,
    feet: usize = 0,
    slip_count: usize = 0,
    slip_sum: f64 = 0,
    horizontal: f64 = 0,
    high: usize = 0,
    low: usize = 0,
    sum: f64 = 0,
    peak: f64 = 0,
    speed: f64 = 0,
    speed_count: usize = 0,
    strides: usize = 0,
    slope: usize = 0,
    grounded: usize = 0,

    fn summary(r: Report, i: usize, name: []const u8) void {
        out("RIG {d} {s} joints={d} inverted={d} feet={d} high={d} low={d} mean_cm={d:.3} peak_cm={d:.3} stance_cm={d:.3} max_cm={d:.3} mps={d:.2} strides={d} sloped={d}/{d}\n", .{
            i, name, r.joint_samples, r.inverted, r.feet, r.high, r.low, 100 * r.sum / f(@max(1, r.feet)), 100 * r.peak, 100 * r.slip_sum / f(@max(1, r.slip_count)), 100 * r.horizontal, r.speed / f(@max(1, r.speed_count)), r.strides, r.slope, r.grounded,
        });
    }
};

const Subject = struct {
    handle: @import("src/game/simulation/entities.zig").Handle,
    asset: *const contacts.Asset,
    name: []const u8,
    state: dino.State = .{},
    previous: [4]?skin.Vec = @splat(null),
    report: Report = .{},

    fn frame(a: *Subject, s: *Sim, n: usize, trace: bool) !void {
        const p = &s.population.?;
        const entity = p.registry.get(a.handle) orelse return;
        if (!entity.visible or entity.vehicle != null) return;
        const i = a.handle.index;
        const herd = &p.herd;
        const d = herd.kernel.dinoRow(i);
        const plan = &herd.plans[i];
        if (d.has(sp.CARRIED | sp.GONE | sp.DEAD) or plan.wild.airborne) {
            a.previous = @splat(null);
            return;
        }
        const alpha = f(n % per_tick) / per_tick;
        const base = residents.dinosaurPosition(d, plan.growth.body[3], alpha);
        const yaw: f32 = @floatCast(park.guests.lerpAngle(d.pheading, d.heading, alpha));
        const in = poses.inputs(s, i, base, yaw, if (n == 0) 0 else 1.0 / @as(f64, fps), true);
        const rig = &a.asset.rig;
        var bones: [skin.max_bones]skin.Mat4 = undefined;
        const palette = bones[0..rig.bones.len];
        const old = a.state.clock.phase;
        rig.sample(&a.state, in, palette);
        if (a.state.planted < 0.999) {
            a.previous = @splat(null);
            return;
        }
        const r = &a.report;
        const m = in.map.?;
        const world = bounds.world(in.position, yaw, @splat(@floatCast(in.size)));
        var low: [4]f64 = @splat(std.math.inf(f64));
        var lowest: [4]*const contacts.FootPoint = undefined;
        for (a.asset.points) |*pt| {
            const pos = pt.skinned(palette, world);
            const gap = pos[1] - m.roadY(pos[0], pos[2]);
            if (gap < low[pt.leg]) {
                low[pt.leg] = gap;
                lowest[pt.leg] = pt;
            }
        }
        const side = geo.local(@splat(0), yaw, palette[0][0..3].*);
        const fast = std.math.clamp((d.speed * in.scale / (in.size * d.walk) - 1) / 0.8, 0, 1);
        const duty = 0.63 - 0.19 * fast * fast * (3 - 2 * fast);
        const cycle = a.state.clock.phase / std.math.tau;
        const c = m.cellOf(d.x, d.z);
        const grade = m.cellSlope(c.x, c.z) / m.cellSize();
        r.grounded += 1;
        if (grade >= 0.10) r.slope += 1;
        if (d.speed >= 0.05) {
            r.speed += d.speed;
            r.speed_count += 1;
            if (@floor(old / std.math.tau) != @floor(cycle)) r.strides += 1;
        }
        for (rig.legs, 0..) |leg, k| {
            const hip = joint(rig, palette, world, leg.thigh);
            const knee = joint(rig, palette, world, leg.shin);
            const pad = joint(rig, palette, world, leg.foot);
            const bend = geo.dot(side, geo.cross(geo.sub(knee, hip), geo.sub(pad, knee)));
            if (!std.math.isFinite(bend)) return error.InvalidPose;
            r.joint_samples += 1;
            if (if (k < 2) bend <= 0 else bend >= 0) r.inverted += 1;
            if (d.speed >= 0.05 and @mod(cycle + leg.offset, 1) > duty) {
                a.previous[k] = null;
                continue;
            }
            if (a.previous[k]) |before| {
                const delta = an.hyp(before[0] - pad[0], before[2] - pad[2]);
                r.horizontal = @max(delta, r.horizontal);
                r.slip_sum += delta;
                r.slip_count += 1;
            }
            a.previous[k] = pad;
            const gap = low[k];
            if (!std.math.isFinite(gap)) return error.InvalidFoot;
            r.feet += 1;
            r.high += @intFromBool(gap > 0.10);
            r.low += @intFromBool(gap < -0.10);
            r.sum += @abs(gap);
            r.peak = @max(r.peak, @abs(gap));
            if (trace and n % per_tick == 0 and @abs(gap) > 0.08) {
                const tip = lowest[k];
                const at = tip.skinned(palette, world);
                out("SOLE tick={d} leg={d} foot={d} rest={d:.3},{d:.3},{d:.3} model={d:.3} bones={any} weight={any} centerY={d:.3} road={d:.3} tipY={d:.3} rel={d:.3} hipY={d:.3} slope={any}\n", .{ s.time.tick, k, leg.foot, tip.position[0], tip.position[1], tip.position[2], leg.sole, tip.joints, tip.weights, base[1], m.roadY(pad[0], pad[2]), at[1], at[1] - pad[1], hip[1], a.state.slope });
            }
            if (trace and n % per_tick == 0) out("FOOT tick={d} state={s} leg={d} speed={d:.2} grade={d:.3} gap_cm={d:.3} ankle_cm={d:.3} bend={d:.3} xyz={d:.2},{d:.2},{d:.2} yaw={d:.2}\n", .{
                s.time.tick, @tagName(ai.state(d)), k, d.speed, grade, gap * 100, (pad[1] - m.roadY(pad[0], pad[2]) - leg.sole * in.size) * 100, bend, base[0], base[1], base[2], yaw,
            });
        }
    }
};

fn sample(s: *Sim, ticks: usize, target: ?usize, init: std.process.Init) !void {
    const a = init.arena.allocator();
    var models: std.StringHashMapUnmanaged(*contacts.Asset) = .empty;
    var subjects: std.ArrayList(Subject) = .empty;
    const p = &s.population.?;
    for (0..p.registry.slots(.dinosaur)) |i| {
        if (target != null and i != target.?) continue;
        const h = p.registry.handle(.dinosaur, i) orelse continue;
        const name = @import("src/game/dinosaurs/hatch.zig").modelOf(p.herd.plans[i].growth) orelse continue;
        const slot = try models.getOrPut(a, name);
        if (!slot.found_existing) {
            slot.value_ptr.* = try a.create(contacts.Asset);
            slot.value_ptr.*.* = try contacts.Asset.load(a, init.io, null, name);
        }
        try subjects.append(a, .{ .asset = slot.value_ptr.*, .name = name, .handle = h });
    }
    if (subjects.items.len == 0) return error.MissingAnimal;
    for (0..ticks * per_tick) |n| {
        if (n != 0 and n % per_tick == 0) try s.step();
        for (subjects.items) |*row| try row.frame(s, n, target != null);
    }
    for (subjects.items) |row| row.report.summary(row.handle.index, row.name);
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 4) return error.ExpectedSaveTicksAndPairsRigsOrRow;
    const ticks = try std.fmt.parseInt(usize, args[2], 10);
    const bytes = try std.Io.Dir.cwd().readFileAlloc(init.io, args[1], init.gpa, .limited(format.max_bytes));
    defer init.gpa.free(bytes);
    defer park.world.shutdown();
    const snapshot = try format.Capture.parse(bytes);
    try sim.loadMap(snapshot, init.gpa);
    try park.jobs.start(init.io, 1);
    var s = try Sim.init(snapshot, init.gpa);
    defer s.deinit();
    if (std.mem.eql(u8, args[3], "pairs")) return nearby(&s, ticks);
    return sample(&s, ticks, if (std.mem.eql(u8, args[3], "rigs")) null else try std.fmt.parseInt(usize, args[3], 10), init);
}
