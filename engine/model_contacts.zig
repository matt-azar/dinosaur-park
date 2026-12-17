//! Sample the displayed soles over eight simulated seconds. This is a
//! measurement of the original cohort, not a second locomotion controller.
//! It needs the same GLBs as the viewer, but no window or graphics driver.
const std = @import("std");
const park = @import("park");
const sim = @import("src/game/simulation/simulation.zig");
const format = @import("src/saves/format.zig");
const Store = @import("src/integration/resources.zig").Store;
const Handle = @import("src/game/simulation/entities.zig").Handle;
const data = @import("src/core/assets/model_data.zig");
const bounds = @import("src/presentation/rendering/bounds.zig");
const residents = @import("src/presentation/residents.zig");
const dino = @import("src/presentation/animation/dino_rig.zig");
const Allocator = std.mem.Allocator;
const fps = 60;
const per_tick = fps / @import("src/integration/clock.zig").HZ;
const FootPoint = struct {
    leg: usize,
    position: data.Vec,
    joints: [4]u16,
    weights: [4]f32,

    fn skinned(p: FootPoint, skin: []const data.Mat4, world: data.Mat4) data.Vec {
        var blend: data.Mat4 = @splat(0);
        for (p.joints, p.weights) |j, weight| {
            if (weight == 0) continue;
            for (&blend, skin[j]) |*x, v| x.* += weight * v;
        }
        return bounds.point(world, bounds.point(blend, p.position));
    }
};

const Asset = struct {
    rig: dino.Rig,
    points: []const FootPoint,

    fn load(a: Allocator, io: std.Io, store: ?*const Store, name: []const u8) !Asset {
        var upload = std.heap.ArenaAllocator.init(std.heap.page_allocator);
        defer upload.deinit();
        const tmp = upload.allocator();
        const path = try std.fmt.allocPrint(tmp, "assets/models/{s}.glb", .{name});
        const bytes = if (store) |s| try s.get(path, .model) else try std.Io.Dir.cwd().readFileAlloc(io, path, tmp, .limited(16 * 1024 * 1024));
        var model = try @import("src/core/assets/glb.zig").parseForUpload(a, tmp, bytes);
        const rig = try dino.Rig.init(a, &model, name);
        try rig.fitSkin(tmp, &model);
        var feet: std.ArrayList(FootPoint) = .empty;
        // The strongest joint identifies a vertex's foot. Keep its other
        // influences so the measurement includes the actual skin deformation.
        for (model.vertices) |v| {
            var best: usize = 0;
            for (1..4) |k| if (v.weights[k] > v.weights[best]) {
                best = k;
            };
            for (rig.legs, 0..) |leg, k| {
                if (leg.foot != v.joints[best]) continue;
                try feet.append(a, .{ .leg = k, .position = v.position, .joints = v.joints, .weights = v.weights });
                break;
            }
        }
        return .{ .rig = rig, .points = feet.items };
    }
};

const Report = struct {
    samples: usize = 0,
    misses: usize = 0,
    sum: f64 = 0,
    peak: f64 = 0,

    fn record(r: *Report, gap: f64) !void {
        if (!std.math.isFinite(gap)) return error.InvalidSole;
        const distance = @abs(gap);
        r.samples += 1;
        r.misses += @intFromBool(distance > 0.10);
        r.sum += distance;
        r.peak = @max(r.peak, distance);
    }

    fn write(r: Report, out: *std.Io.Writer) !void {
        const n: f64 = @floatFromInt(@max(1, r.samples));
        try out.print("{d},{d},{d:.3},{d:.3}", .{ r.samples, r.misses, 100 * r.sum / n, 100 * r.peak });
    }
};

const Animal = struct {
    handle: Handle,
    model: []const u8,
    asset: *const Asset,
    state: dino.State = .{},
    report: Report = .{},

    fn measure(animal: *Animal, in: dino.Input, total: *Report, opening: *Report) !void {
        const rig = &animal.asset.rig;
        var palette: [data.max_bones]data.Mat4 = undefined;
        const skin = palette[0..rig.bones.len];
        rig.sample(&animal.state, in, skin);
        if (animal.state.planted < 0.999) return;
        const world = bounds.world(in.position, @floatCast(in.heading), @splat(@floatCast(in.size)));
        const m = in.map.?;
        var low: [4]f64 = @splat(std.math.inf(f64));
        for (animal.asset.points) |p| {
            const at = p.skinned(skin, world);
            low[p.leg] = @min(low[p.leg], at[1] - m.roadY(at[0], at[2]));
        }
        const d = in.dino.?;
        const t = std.math.clamp((d.speed * in.scale / (in.size * d.walk) - 1) / 0.8, 0, 1);
        const duty = 0.63 - 0.19 * t * t * (3 - 2 * t);
        const cycle = animal.state.clock.phase / std.math.tau;
        for (rig.legs, 0..) |leg, k| {
            if (d.speed >= 0.05 and @mod(cycle + leg.offset, 1) > duty) continue;
            try animal.report.record(low[k]);
            try total.record(low[k]);
            if (in.dt == 0) try opening.record(low[k]);
        }
    }
};

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const args = try init.minimal.args.toSlice(a);
    if (args.len != 2) return error.ExpectedPark;
    const raw = try std.Io.Dir.cwd().readFileAlloc(init.io, args[1], a, .limited(format.max_bytes));
    const capture = try format.Capture.parse(raw);
    if (capture.kind == .legacy) return error.CaptureRequired;
    defer park.world.shutdown();
    try sim.loadMap(capture, init.gpa);
    try park.jobs.start(init.io, 1);
    var w = try sim.Simulation.init(capture, init.gpa);
    defer w.deinit();
    const p = if (w.population) |*p| p else return error.NoPopulation;
    const count = p.registry.count(.dinosaur);
    if (count == 0) return error.NoDinosaurs;
    var pack: ?Store = if (init.environ_map.get("PARK_MODELS")) |path| try Store.open(init.gpa, init.io, path) else null;
    defer if (pack) |*s| s.deinit();

    var cohort: std.ArrayList(Animal) = try .initCapacity(a, count);
    var models: std.StringHashMapUnmanaged(*Asset) = .empty;
    for (0..p.registry.slots(.dinosaur)) |i| {
        const h = p.registry.handle(.dinosaur, i) orelse continue;
        const name = @import("src/game/dinosaurs/hatch.zig").modelOf(p.herd.plans[i].growth) orelse return error.UnknownDinosaurRig;
        const slot = try models.getOrPut(a, name);
        if (!slot.found_existing) {
            slot.value_ptr.* = try a.create(Asset);
            slot.value_ptr.*.* = try Asset.load(a, init.io, if (pack) |*s| s else null, name);
        }
        cohort.appendAssumeCapacity(.{ .handle = h, .model = name, .asset = slot.value_ptr.* });
    }

    var opening: Report = .{};
    var total: Report = .{};
    for (0..8 * fps) |frame| {
        if (frame != 0 and frame % per_tick == 0) try w.step();
        const alpha = @as(f64, @floatFromInt(frame % per_tick)) / per_tick;
        for (cohort.items) |*animal| {
            const entity = p.registry.get(animal.handle) orelse continue;
            if (!entity.visible or entity.vehicle != null) continue;
            const i = animal.handle.index;
            const d = p.herd.kernel.dinoRow(i);
            const growth = p.herd.plans[i].growth;
            const input: dino.Input = .{
                .dino = d,
                .map = &park.world.get().map,
                .near = true,
                .position = residents.dinosaurPosition(d, growth.body[3], alpha),
                .heading = @as(f32, @floatCast(park.guests.lerpAngle(d.pheading, d.heading, alpha))),
                .dt = if (frame == 0) 0 else 1.0 / @as(f64, fps),
                .size = dino.sizeOf(d, growth),
                .scale = growth.scale,
            };
            if (!(input.size > 0 and input.scale > 0 and d.walk > 0)) return error.InvalidDinosaurRig;
            try animal.measure(input, &total, &opening);
        }
    }
    var buf: [4096]u8 = undefined;
    var stdout = std.Io.File.stdout().writerStreaming(init.io, &buf);
    const out = &stdout.interface;
    try out.writeAll("slot,model,planted,over_10_cm,mean_cm,peak_cm\n");
    for (cohort.items) |animal| {
        try out.print("{d},{s},", .{ animal.handle.index, animal.model });
        try animal.report.write(out);
        try out.writeByte('\n');
    }
    try out.writeAll("opening,all,");
    try opening.write(out);
    try out.writeAll("\nall_frames,all,");
    try total.write(out);
    try out.writeByte('\n');
    try out.flush();
}
