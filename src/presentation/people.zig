//! Person.meshes and Person.custom for the standalone viewer. Guest draw
//! fields survive capture but are never advanced by a simulation tick.
//! The renderer keeps Motion with its previous drawn position per person.
const std = @import("std");
const park = @import("park");
const g = park.guests;
const data = @import("../core/assets/model_data.zig");
const Role = @import("../game/simulation/entities.zig").Role;
const Simulation = @import("../game/simulation/simulation.zig").Simulation;
const steps = g.Gait{};

pub const Rig = struct {
    mid_z: f32 = 0,
    arm_x: f32 = 0.21,

    /// The body center can be over 10 cm from the mesh origin. Only
    /// strongly bound vertices above the shoes locate the leg axis.
    pub fn init(model: *const data.Model) Rig {
        var leg_z: f64 = 0;
        var legs: f64 = 0;
        var arm_x: f64 = 0;
        var arms: f64 = 0;
        for (model.vertices) |v| {
            const limb = @floor(v.uv2[0]);
            if (v.uv2[0] - limb < 0.22) continue;
            if (limb == 1 and v.position[1] > 0.25) {
                leg_z += v.position[2];
                legs += 1;
            } else if (limb == 3 or limb == 4) {
                arm_x += @abs(v.position[0]);
                arms += 1;
            }
        }
        return .{
            .mid_z = @floatCast(leg_z / @max(1, legs)),
            .arm_x = if (arms > 0) @floatCast(arm_x / arms) else 0.21,
        };
    }
};

pub const Style = struct {
    type_id: u8,
    scale: data.Vec = @splat(1),
    // ZA (shirt, pants, gait seed), WA (skin, hair, pose), head yaw and blend.
    look: data.Vec4,
    stride_k: f64 = 1,
    phase: f64 = 0,

    pub fn swing(self: Style, speed: f64) f64 {
        const pace = speed / self.scale[1];
        return if (pace < 0.1) 0 else steps.swing(pace) * self.stride_k;
    }
};

pub fn guest(s: *const Simulation, i: usize) Style {
    const row = s.visitors.kernel.d[i * g.ROW ..][0..g.ROW];
    const variant: u8 = @intFromFloat(std.math.clamp(row[g.VARIANT], 0, 11));
    const height = std.math.clamp(row[g.SCALE], 0.5, 1.35);
    const width: f32 = @floatCast(height * std.math.clamp(row[g.FRAME], 0.82, 1.25));
    var pose = g.int(row[g.POSE]) & 15;
    if (s.catalog != null) {
        // Generated parks have no captured gestures. Use the game's
        // age-specific idle poses without changing the kernel's stop count.
        var person = g.Crowd{
            .number = @intCast(i),
            .style = switch (variant) {
                2, 3 => .camera,
                8, 9 => .child,
                10, 11 => .senior,
                else => .adult,
            },
        };
        pose = g.int(g.choosePose(row, &person, &.{}));
    }
    return .{
        .type_id = variant,
        .scale = .{ width, @floatCast(height), width },
        .look = .{
            @floatFromInt(g.int(row[g.ZA]) & 2047),
            @floatFromInt((g.int(row[g.WA]) & 63) | (pose << 6)),
            @floatCast(row[g.HEADYAW]),
            @floatCast(std.math.clamp(row[g.HEADK], 0, 1)),
        },
        .stride_k = std.math.clamp(row[g.STRIDEK], 0.75, 1.1),
        .phase = row[g.WPHASE],
    };
}

/// StaffWalker uses unscaled bodies. Only the two advisers have authored
/// palettes. Other staff records retain a role and ID but no NpcProfile.
pub fn worker(role: Role, id: u32) Style {
    var rng = park.rng.at(0, id, 0, 0);
    const type_id: u8 = switch (role) {
        .manager => return .{ .type_id = 0, .look = .{ 9 | (2 << 4), 1 | (1 << 3), 0, 0 } },
        .paleontologist => return .{ .type_id = 4, .look = .{ 10 | (2 << 4), 1 | (2 << 3), 0, 0 } },
        .none => 0,
        else => @import("../game/simulation/people_names.zig").uniform(role, &rng),
    };
    const za = rng.below(14) | (rng.below(8) << 4);
    const hair = if (rng.float() < 0.08) 6 else rng.below(6);
    const wa = rng.below(6) | (hair << 3);
    return .{ .type_id = type_id, .look = .{ @floatFromInt(za), @floatFromInt(wa), 0, 0 } };
}

pub const Motion = struct {
    last_s: f32 = -1,
    pace: f64 = 0,
    stride: f64 = 0,
    phase: f64 = 0,

    /// Match guests.present and Gait.step. Measure each step at its own
    /// cadence so changing speed cannot change the phase of earlier steps.
    pub fn gait(self: *Motion, rig: Rig, style: Style, speed: f32, delta_m: f32, time_s: f32) data.Vec4 {
        const dt = @as(f64, time_s) - self.last_s;
        if (self.last_s < 0 or dt < 0) {
            self.pace = speed;
            self.stride = style.swing(speed);
            self.phase = @mod(style.phase, std.math.tau);
        } else if (delta_m > 3) {
            // Stepping off a bus or leaving a building is a jump.
            self.pace = 0;
            self.stride = 0;
        } else if (dt > 0) {
            self.pace += (delta_m / dt - self.pace) * (1.0 - @exp(-dt * 8.0));
            const wanted = style.swing(self.pace);
            if (@abs(wanted - self.stride) <= dt * 2.5) {
                self.stride = wanted;
            } else {
                self.stride += std.math.copysign(dt * 2.5, wanted - self.stride);
            }
            const cadence = steps.cadence(@max(self.stride, 0.12), style.scale[1]);
            self.phase = @mod(self.phase + delta_m * cadence, std.math.tau);
        }
        self.last_s = time_s;
        return .{ @floatCast(self.phase), @floatCast(self.stride), rig.mid_z, rig.arm_x };
    }
};

test "crowd pivots exclude toes, partial weights and the other leg" {
    const vertices = [_]data.Vertex{
        .{ .position = .{ -0.1, 0.7, 0.04 }, .normal = .{ 0, 0, 1 }, .uv2 = .{ 1.25, 0.4 } },
        .{ .position = .{ -0.1, 0.4, 0.16 }, .normal = .{ 0, 0, 1 }, .uv2 = .{ 1.23, 0.4 } },
        .{ .position = .{ -0.1, 0.1, 0.28 }, .normal = .{ 0, 0, 1 }, .uv2 = .{ 1.25, 0.4 } },
        .{ .position = .{ 0.1, 0.6, 0.18 }, .normal = .{ 0, 0, 1 }, .uv2 = .{ 2.25, 0.4 } },
        .{ .position = .{ -0.2, 1, 0 }, .normal = .{ 0, 0, 1 }, .uv2 = .{ 3.25, 1.1 } },
        .{ .position = .{ 0.3, 1, 0 }, .normal = .{ 0, 0, 1 }, .uv2 = .{ 4.25, 1.1 } },
        .{ .position = .{ 0.1, 1, 0 }, .normal = .{ 0, 0, 1 }, .uv2 = .{ 4.05, 1.1 } },
    };
    const rig = Rig.init(&.{ .vertices = &vertices, .indices = &.{}, .surfaces = &.{}, .min = @splat(0), .max = @splat(1) });
    try std.testing.expectApproxEqAbs(@as(f32, 0.1), rig.mid_z, 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0.25), rig.arm_x, 1e-6);
}

test "the viewer keeps the captured outfit, gesture and proportions without writing the row" {
    var s: Simulation = undefined;
    s.catalog = null;
    const k = &s.visitors.kernel;
    k.init();
    defer k.deinit();
    try std.testing.expectEqual(0, k.add());
    const row = k.d[0..g.ROW];
    row[g.VARIANT] = 9;
    row[g.SCALE] = 0.72;
    row[g.FRAME] = 1.05;
    row[g.ZA] = 13 | (3 << 4) | (12 << 7);
    row[g.WA] = 5 | (2 << 3);
    row[g.POSE] = 7;
    row[g.HEADYAW] = -0.45;
    row[g.HEADK] = 0.8;
    row[g.WPHASE] = 22.5;
    const before = row.*;
    var original: [g.INSTANCE]f32 = undefined;
    g.instance(row, @splat(0), &original);
    const style = guest(&s, 0);
    try std.testing.expectEqualSlices(u8, std.mem.asBytes(&before), std.mem.asBytes(row));
    try std.testing.expectEqual(9, style.type_id);
    try std.testing.expectEqual(data.Vec{ original[0], original[5], original[10] }, style.scale);
    try std.testing.expectEqual(data.Vec4{ original[18], original[19], original[16], 0.8 }, style.look);
    try std.testing.expectEqual(22.5, style.phase);
    try std.testing.expectEqual(16, worker(.guard, 7).type_id);
    try std.testing.expectEqual(13, worker(.gardener, 0).type_id);
    try std.testing.expectEqual(data.Vec4{ 42, 17, 0, 0 }, worker(.paleontologist, 3).look);
}

test "viewer steps match the guest kernel through a shuffle, walk, run, stop and pause" {
    const t = std.testing;
    var map: park.map.Map = undefined;
    map.init();
    defer map.deinit();
    for ([_]f32{ 0.72, 0.97, 1.06 }, [_]f64{ 1.08, 0.86, 1.0 }) |height, stride_k| {
        const style = Style{ .type_id = 0, .look = @splat(0), .scale = @splat(height), .stride_k = stride_k, .phase = 30.5 };
        var motion = Motion{};
        _ = motion.gait(.{}, style, 0, 0, 0);
        var row: [g.ROW]f64 = @splat(0);
        row[g.FLAGS] = g.DRAWN;
        row[g.SCALE] = height;
        row[g.STRIDEK] = stride_k;
        row[g.PHASE] = style.phase;
        var time: f32 = 0;
        for ([_]f32{ 0.35, 1.6, 4.0, 0.0 }) |speed| {
            for (0..90) |_| {
                const next = time + 1.0 / 60.0;
                const dist = (next - time) * speed;
                var frame = g.Frame.of(next - time);
                frame.lag = 1; // The host has already interpolated this displacement.
                _ = g.present(&row, &steps, &map, &frame, 0, 0, row[g.DZ] + dist);
                time = next;
                const pose = motion.gait(.{}, style, speed, dist, time);
                try t.expectApproxEqAbs(@mod(row[g.WPHASE], std.math.tau), @as(f64, pose[0]), 1e-5);
                try t.expectApproxEqAbs(row[g.STRIDE], @as(f64, pose[1]), 1e-6);
                try t.expectEqual(pose, motion.gait(.{}, style, speed, 0, time));
            }
        }
        try t.expectEqual(0, motion.stride);
        const phase = motion.phase;
        _ = motion.gait(.{}, style, 0, 8, time + 0.1);
        try t.expectEqual(phase, motion.phase);
    }
}

test {
    _ = @import("room_guests.zig");
}

test "employee names and greetings match each uniform on both shifts" {
    const t = std.testing;
    const names = @import("../game/simulation/people_names.zig");
    const entities = @import("../game/simulation/entities.zig");
    var decoder = try @import("audio/library.zig").Decoder.textOnly(t.allocator, t.io, "assets");
    defer decoder.deinit();
    var speech = @import("../game/advisers/speech.zig").Index.init(&decoder) catch |err| switch (err) {
        error.FileNotFound => return error.SkipZigTest,
        else => return err,
    };
    defer speech.deinit();
    var s = Simulation{
        .allocator = t.allocator,
        .input = undefined,
        .time = undefined,
        .visitors = undefined,
        .population = .{ .registry = entities.Registry.init(t.allocator), .herd = undefined },
        .scenery = undefined,
    };
    s.input.seed = 12345;
    const reg = &s.population.?.registry;
    defer reg.deinit();
    for (std.enums.values(Role)) |role| {
        if (role == .none or role == .manager or role == .paleontologist) continue;
        const kind: entities.Kind = if (@backingInt(role) > @backingInt(Role.commuter)) .vehicle else .staff;
        for (420..436) |id| {
            const number: u32 = @intCast(id);
            const h = try reg.create(kind, .{ .role = role, .number = number });
            const female = worker(role, number).type_id == 15;
            const expected = names.employee(s.input.seed, number, !female);
            try t.expectEqualStrings(expected.first, names.staff(&s, h).?.first);
            try t.expectEqualStrings(if (female) "f1" else "m2", speech.talk(&s, h, 0, false).?.voice);
            try t.expect(reg.remove(h));
        }
    }
}
