//! Replace the static tires welded into the standalone vehicles. The
//! chassis, axles and tires share one pose in both color and shadow passes.
const std = @import("std");
const entities = @import("../game/simulation/entities.zig");
const data = @import("../core/assets/model_data.zig");
const bounds = @import("rendering/bounds.zig");
const geo = @import("rendering/mesh.zig");
const Vec = data.Vec;
const Mat = data.Mat4;

/// Godot's vehicle body is local Z roll followed by X pitch, then the
/// heading. Positive pitch lowers the hood and positive roll raises +X.
pub fn body(base: Vec, yaw: f32, pitch: f32, roll: f32) Mat {
    const y = @sin(yaw);
    const c = @cos(yaw);
    const p = @sin(pitch);
    const q = @cos(pitch);
    const r = @sin(roll);
    const s = @cos(roll);
    return .{
        c * s + y * p * r, q * r,   c * p * r - y * s, 0,
        y * p * s - c * r, q * s,   c * p * s + y * r, 0,
        y * q,             -p,      c * q,             0,
        base[0],           base[1], base[2],           1,
    };
}

// WheelSet's imported shells are asymmetric. Keep the measured outside
// faces (+X, -X) and axle positions rather than mirroring the body bounds.
pub const Fit = struct {
    radius: f32,
    rear: Vec,
    front: Vec,

    fn hub(self: Fit, i: usize) Vec {
        const axle = if (i < 2) self.rear else self.front;
        return .{ axle[i % 2] - side(i) * 0.34 * self.radius, self.radius, axle[2] };
    }

    fn side(i: usize) f32 {
        return if (i % 2 == 0) 1 else -1;
    }

    pub fn of(role: entities.Role) ?Fit {
        return switch (role) {
            .ranger => .{ .radius = 0.45, .rear = .{ 0.88, -1.05, -1.10 }, .front = .{ 1.01, -0.92, 1.27 } },
            .maintenance => .{ .radius = 0.44, .rear = .{ 0.93, -0.93, -1.23 }, .front = .{ 0.93, -0.92, 1.70 } },
            .tour => .{ .radius = 0.48, .rear = .{ 0.99, -1.00, -1.46 }, .front = .{ 0.99, -1.00, 1.84 } },
            .bus => .{ .radius = 0.50, .rear = .{ 1.14, -1.08, -1.78 }, .front = .{ 1.13, -1.10, 2.23 } },
            .old_truck => .{ .radius = 0.42, .rear = .{ 0.91, -0.93, -1.27 }, .front = .{ 0.92, -0.92, 1.48 } },
            .medic => .{ .radius = 0.31, .rear = .{ 0.76, -0.76, -0.88 }, .front = .{ 0.76, -0.76, 1.04 } },
            .security => .{ .radius = 0.33, .rear = .{ 0.75, -0.75, -0.88 }, .front = .{ 0.74, -0.75, 1.12 } },
            else => null,
        };
    }

    /// Each tire and the undercarriage are a single connected surface.
    /// Keep the seam sealed by contracting the molded tire into the axle.
    /// Do this once at upload, including the old truck's baked trim. Skip
    /// unfamiliar shells unless all four contact patches are present.
    fn recess(self: Fit, a: std.mem.Allocator, model: *data.Model) !bool {
        const r = self.radius;
        var contacts: [4]bool = @splat(false);

        const paint = for (model.surfaces) |s| {
            if (s.albedo != null) break s;
        } else return false;
        // Primitives occupy disjoint vertex ranges. Avoid unpainted
        // additions such as bus steps, doors, seats and window glass.
        if (paint.count == 0) return false;
        const indices = model.indices[paint.first..][0..paint.count];
        const vertices = try a.dupe(data.Vertex, model.vertices);
        for (vertices[std.mem.min(u32, indices) .. std.mem.max(u32, indices) + 1]) |*v| {
            const p = &v.position;
            if (p[1] > 2.10 * r) continue;
            const i: usize = @as(usize, @intFromBool(p[2] > 0)) * 2 + @as(usize, @intFromBool(p[0] < 0));
            const h = self.hub(i);
            if (@abs(p[0] - h[0]) > 0.69 * r) continue;
            const y = (p[1] - r) / r;
            const z = (p[2] - h[2]) / r;
            // The lower arcs are wide on the bus. Narrow the selection
            // toward the top so the chassis and wheelarches stay intact.
            const rim = 1.02 + 0.315 * std.math.clamp(0.72 - y * 1.65, 0, 1);
            const distance = @sqrt(y * y + z * z);
            // Round off the inside of the arch. The steered wheel can
            // expose residual facets that lie behind the straight tire.
            const amount = std.math.clamp((rim + 0.08 - distance) / 0.08, 0, 1);
            if (amount == 0) continue;
            if (y < -0.6) contacts[i] = true;
            p.* = geo.add(h, geo.mul(geo.sub(p.*, h), 1 - amount * 0.82));
            p[0] -= side(i) * r * 0.55 * amount;
            for (v.color[0..3]) |*c| c.* *= 1 - 0.67 * amount;
        }
        if (!std.mem.allEqual(bool, &contacts, true)) return false;
        model.vertices = vertices;
        return true;
    }
};

pub fn prepare(a: std.mem.Allocator, key: []const u8, model: *data.Model) !?Fit {
    if (!std.mem.startsWith(u8, key, "environment/")) return null;
    const places = @import("places.zig");
    for (std.enums.values(entities.Role)) |role| {
        const fit = Fit.of(role) orelse continue;
        if (std.mem.eql(u8, key, places.vehicleKey(role).?))
            return if (try fit.recess(a, model)) fit else null;
    }
    return null;
}

/// A presentation-only odometer. Read the same interpolated positions
/// used for the chassis, including reverse and manual driving on pause.
pub const State = struct {
    generation: u32,
    previous: Vec,
    heading: f32,
    roll: [4]f32 = @splat(0),
    steer: f32 = 0,

    pub fn advance(self: *State, fit: Fit, base: Vec, yaw: f32, manual: ?f64) void {
        const delta = geo.sub(base, self.previous);
        const angle = yaw - self.heading;
        self.previous = base;
        self.heading = yaw;
        if (manual) |input| self.steer = @floatCast(std.math.clamp(input, -0.60, 0.60));
        // Teleports and vertical suspension travel don't turn a wheel.
        if (delta[0] == 0 and delta[2] == 0) return;
        if (@abs(delta[0]) + @abs(delta[2]) > 6) {
            if (manual == null) self.steer = 0;
            return;
        }
        const turn = std.math.atan2(@sin(angle), @cos(angle));
        const mid = yaw - 0.5 * turn;
        const along = delta[0] * @sin(mid) + delta[2] * @cos(mid);
        const distance = @abs(along);
        if (distance < 1e-6) return;
        const wb = fit.front[2] - fit.rear[2];
        // Autonomous heading changes once per tick while position can
        // change every frame. Integrate curvature over a short road segment.
        if (manual == null) {
            const decay = @exp(-distance * 1.8);
            self.steer = std.math.clamp(self.steer * decay + turn * wb * ((1 - decay) / along), -0.60, 0.60);
        }
        const curve = @tan(self.steer) / wb;
        for (&self.roll, 0..) |*r, i| {
            const fraction = 1 - curve * fit.hub(i)[0];
            const path = if (i < 2) fraction else std.math.hypot(fraction, wb * curve);
            r.* = @mod(r.* + along * path / fit.radius, std.math.tau);
        }
    }

    /// Ackermann geometry: both fronts point along concentric arcs and
    /// the outer wheels cover more ground. The rear pair stays straight.
    pub fn matrix(self: State, fit: Fit, chassis: Mat, i: usize) Mat {
        const h = fit.hub(i);
        const sign = Fit.side(i);
        var m = data.identity;
        m[12..15].* = bounds.point(chassis, h);
        if (self.steer == 0 and self.roll[i] == 0) {
            // Parked vehicles and distant tires only need the axle basis.
            m[0..3].* = geo.mul(chassis[0..3].*, sign * fit.radius);
            m[4..7].* = geo.mul(chassis[4..7].*, fit.radius);
            m[8..11].* = geo.mul(chassis[8..11].*, sign * fit.radius);
            return m;
        }
        const wb = fit.front[2] - fit.rear[2];
        const turn = @tan(self.steer);
        const steer = if (i < 2) 0 else std.math.atan2(turn, 1 - h[0] * turn / wb);
        const c = @cos(steer);
        const s = @sin(steer);
        const p = @sin(self.roll[i]);
        const q = @cos(self.roll[i]);
        for (0..3) |j| {
            const forward = chassis[j] * s + chassis[8 + j] * c;
            m[j] = (chassis[j] * c - chassis[8 + j] * s) * sign * fit.radius;
            m[j + 4] = (chassis[4 + j] * q + forward * p) * fit.radius;
            m[j + 8] = (forward * q - chassis[4 + j] * p) * sign * fit.radius;
        }
        return m;
    }
};

// Lathe a single unit tire around X from the inner face to the hubcap.
// Each ring carries the hand-painted rubber, road dust or steel color.
const Ring = struct {
    x: f32,
    radius: f32,
    color: u32,
    detail: enum { plain, tread, spoke } = .plain,
};

const close = [_]Ring{
    .{ .x = -0.30, .radius = 0, .color = 0x342f2a },
    .{ .x = -0.34, .radius = 0.82, .color = 0x2e2c2c },
    .{ .x = -0.30, .radius = 0.965, .color = 0x49423c, .detail = .tread },
    .{ .x = -0.22, .radius = 1, .color = 0x524943, .detail = .tread },
    .{ .x = 0, .radius = 1, .color = 0x423e3b, .detail = .tread },
    .{ .x = 0.22, .radius = 1, .color = 0x544c46, .detail = .tread },
    .{ .x = 0.30, .radius = 0.965, .color = 0x48423e, .detail = .tread },
    .{ .x = 0.36, .radius = 0.86, .color = 0x504841 },
    .{ .x = 0.37, .radius = 0.73, .color = 0x29272a },
    .{ .x = 0.34, .radius = 0.59, .color = 0x443d36 },
    .{ .x = 0.36, .radius = 0.57, .color = 0xd7c7aa },
    .{ .x = 0.36, .radius = 0.50, .color = 0x9d927e },
    .{ .x = 0.31, .radius = 0.47, .color = 0xafa28b, .detail = .spoke },
    .{ .x = 0.31, .radius = 0.24, .color = 0xcfc2a7, .detail = .spoke },
    .{ .x = 0.36, .radius = 0.21, .color = 0x635e56 },
    .{ .x = 0.38, .radius = 0.19, .color = 0xd8ccb3 },
    .{ .x = 0.38, .radius = 0.13, .color = 0x837968 },
    .{ .x = 0.39, .radius = 0.12, .color = 0x4c4842 },
    .{ .x = 0.41, .radius = 0, .color = 0x676251 },
};

const distant = [_]Ring{
    close[0],                                        close[1],
    .{ .x = -0.26, .radius = 1, .color = 0x433e39 }, .{ .x = 0.26, .radius = 1, .color = 0x433e39 },
    close[8],                                        close[9],
    close[10],                                       close[close.len - 1],
};

const directions = @import("rendering/directions.zig");
const far_arc = directions.circle(10, .divide_last);
const near_arc = directions.circle(36, .divide_last);

/// All seven bodies instance these same two meshes. The distant one
/// retains the round silhouette and warm rim at less than 1/6 the cost.
pub fn mesh(a: std.mem.Allocator, far: bool) !data.Model {
    const rings: []const Ring = if (far) &distant else &close;
    const arc: []const directions.Sample = if (far) &far_arc else &near_arc;
    const n: u32 = @intCast(arc.len - 1);
    const vertices = try a.alloc(data.Vertex, rings.len * n);
    const indices = try a.alloc(u32, (rings.len - 2) * 6 * n);
    var cursor: usize = 0;
    for (rings, 0..) |ring, j| {
        const prev = rings[j -| 1];
        const next = rings[@min(j + 1, rings.len - 1)];
        const axial = prev.radius - next.radius;
        const radial = next.x - prev.x;
        for (0..n) |i| {
            const v: u32 = @intCast(j * n + i);
            const dir = arc[i];
            const tread = ring.detail == .tread;
            const spoke = ring.detail == .spoke;
            const recess = spoke and i % 6 >= 2;
            const groove = tread and i % 2 == 0;
            const theta = dir.angle + 0.40 * @abs(ring.x);
            const y = if (tread) @cos(theta) else dir.cos;
            const z = if (tread) @sin(theta) else dir.sin;
            const radius = ring.radius * @as(f32, if (groove) 0.991 else 1);
            const x = if (recess) 0.25 else ring.x;
            const color = if (recess or groove) 0x231f20 else ring.color;
            vertices[v] = .{
                .position = .{ x, y * radius, z * radius },
                .normal = geo.unit(.{ axial, radial * y, radial * z }),
                .color = geo.color(color),
            };
            if (j == 0) continue;
            const w: u32 = @intCast(j * n + (i + 1) % n);
            if (prev.radius != 0) {
                indices[cursor..][0..3].* = .{ v - n, w - n, v };
                cursor += 3;
            }
            if (ring.radius != 0) {
                indices[cursor..][0..3].* = .{ v, w - n, w };
                cursor += 3;
            }
        }
    }
    std.debug.assert(cursor == indices.len);
    const surface = try a.alloc(data.Surface, 1);
    surface[0] = .{ .first = 0, .count = @intCast(cursor) };
    return .{ .vertices = vertices, .indices = indices, .surfaces = surface, .min = .{ -0.34, -1, -1 }, .max = .{ 0.41, 1, 1 } };
}

test "wheels: reversing unwinds the visible travel and a held frame stays still" {
    const t = std.testing;
    var seen: usize = 0;
    for (std.enums.values(entities.Role)) |role| {
        const fit = Fit.of(role) orelse continue;
        seen += 1;
        var state = State{ .generation = 1, .previous = @splat(0), .heading = 0 };
        const advance = Vec{ 0, 0, fit.radius * (std.math.pi / 2.0) };
        state.advance(fit, advance, 0, null);
        const paused = state;
        state.advance(fit, advance, 0, null);
        try t.expectEqual(paused, state);
        for (0..4) |i| {
            const hub = fit.hub(i);
            const at = state.matrix(fit, data.identity, i);
            try t.expectEqual(hub, at[12..15].*);
            // A mark at the top of either side rolls toward the nose.
            try t.expectApproxEqAbs(hub[2] + fit.radius, bounds.point(at, .{ 0, 1, 0 })[2], 1e-5);
            try t.expectApproxEqAbs(@as(f32, 0), bounds.point(at, .{ 0, 0, Fit.side(i) })[1], 1e-5);
        }
        state.advance(fit, @splat(0), 0, null);
        for (state.roll) |r| try t.expectApproxEqAbs(@as(f32, 1), @cos(r), 1e-5);
        state.advance(fit, .{ 0, 0, 20 }, 0, null);
        for (state.roll) |r| try t.expectApproxEqAbs(@as(f32, 1), @cos(r), 1e-5);
    }
    try t.expectEqual(7, seen);
    try t.expectEqual(null, Fit.of(.helicopter));
}

test "wheels: only fronts steer, inner wheel turns tighter and shorter" {
    const t = std.testing;
    const fit = Fit.of(.maintenance).?;
    var state = State{ .generation = 1, .previous = @splat(0), .heading = 0 };
    state.advance(fit, @splat(0), 0, 0.40);
    const left = state.matrix(fit, data.identity, 2);
    const right = state.matrix(fit, data.identity, 3);
    try t.expect(left[2] < -right[2] and right[2] > 0);
    try t.expectEqual(@as(f32, 0), state.matrix(fit, data.identity, 0)[2]);
    state.advance(fit, .{ 0, 0, 0.2 }, 0.03, 0.40);
    try t.expect(state.roll[0] < state.roll[1]);
    try t.expect(state.roll[2] < state.roll[3]);
    var truck = State{ .generation = 1, .previous = @splat(0), .heading = std.math.pi - 0.02 };
    truck.advance(fit, .{ 0, 0, -0.3 }, -std.math.pi + 0.02, null);
    try t.expect(truck.steer > 0 and truck.steer < 0.5);
    const matrix = body(.{ 1, 3, 7 }, 0.4, 0.15, 0.10);
    try t.expect(matrix[9] < 0 and matrix[1] > 0);
    for (0..4) |i| {
        const wheel = state.matrix(fit, matrix, i);
        try t.expectEqual(bounds.point(matrix, fit.hub(i)), wheel[12..15].*);
        try t.expectApproxEqAbs(fit.radius * fit.radius * fit.radius, geo.dot(wheel[0..3].*, geo.cross(wheel[4..7].*, wheel[8..11].*)), 1e-5);
    }
}

test "wheels: shared detailed and distant meshes have closed, nondegenerate faces" {
    const t = std.testing;
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    for ([_]bool{ false, true }) |far| {
        const m = try mesh(arena.allocator(), far);
        try t.expectEqual(m.indices.len, m.surfaces[0].count);
        var i: usize = 0;
        while (i < m.indices.len) : (i += 3) {
            const a = m.vertices[m.indices[i]];
            const b = m.vertices[m.indices[i + 1]];
            const c = m.vertices[m.indices[i + 2]];
            const normal = geo.cross(geo.sub(b.position, a.position), geo.sub(c.position, a.position));
            try t.expect(geo.dot(normal, normal) > 1e-12);
            try t.expect(geo.dot(normal, geo.add(a.normal, geo.add(b.normal, c.normal))) > 0);
        }
    }
}

test "wheels: trim only a recognized four-tire surface and preserve the bus doors" {
    const t = std.testing;
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const fit = Fit.of(.bus).?;
    var vertices: [6]data.Vertex = undefined;
    for (vertices[0..4], 0..) |*v, i| {
        const h = fit.hub(i);
        v.* = .{ .position = .{ h[0], 0, h[2] }, .normal = .{ 0, -1, 0 } };
    }
    vertices[4] = .{ .position = .{ 1, 2, 3 }, .normal = .{ 1, 0, 0 } };
    vertices[5] = vertices[3];
    vertices[5].joints[0] = 2;
    var m = data.Model{
        .vertices = &vertices,
        .indices = &.{ 0, 1, 2, 2, 3, 4, 5, 5, 5 },
        .surfaces = &.{
            .{ .first = 0, .count = 6, .albedo = "bus.png" },
            .{ .first = 6, .count = 3 },
        },
        .min = @splat(0),
        .max = @splat(3),
    };
    const a = arena.allocator();
    const tire = vertices[3];
    vertices[3] = vertices[4];
    try t.expectEqual(null, try prepare(a, "environment/bus", &m));
    try t.expectEqualSlices(data.Vertex, &vertices, m.vertices);
    vertices[3] = tire;
    try t.expectEqual(fit, (try prepare(a, "environment/bus", &m)).?);
    for (m.vertices[0..4]) |v| try t.expect(v.position[1] > 0.35);
    try t.expectEqualSlices(data.Vertex, vertices[4..], m.vertices[4..]);
}
