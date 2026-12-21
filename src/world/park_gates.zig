//! Sliding gate leaves. Manual openings belong to the map. These short-lived
//! calls are made by vehicles (or the owner) and keep moving on the park clock.
//! Each contiguous run shares a motor and opens outwards from its centre.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../game/simulation/simulation.zig").Simulation;
const Entity = @import("../game/simulation/entities.zig").Entity;
const codec = @import("../game/visitors/visitor_codec.zig");
const Map = park.map.Map;
const steps = 25; // 0.6 per second at 15 Hz
const clear = 23; // 92 percent
const hold = 23; // 1.5 seconds rounded up
const Edge = struct {
    x: u16,
    z: u16,
    vertical: bool,

    fn id(e: Edge, m: *const Map) usize {
        const n: usize = @intCast(m.n);
        return e.z * (n + @as(usize, @intFromBool(e.vertical))) + e.x;
    }

    fn exists(e: Edge, m: *const Map) bool {
        const x: i64 = e.x;
        const z: i64 = e.z;
        if (x >= m.n or z >= m.n or (if (e.vertical) x == 0 else z == 0)) return false;
        const index = e.id(m);
        return if (e.vertical) m.fence_v[index] != 0 and m.gateBetween(x - 1, z, x, z) else m.fence_h[index] != 0 and m.gateBetween(x, z - 1, x, z);
    }

    fn along(e: Edge, i: u16) Edge {
        return .{ .x = if (e.vertical) e.x else e.x + i, .z = if (e.vertical) e.z + i else e.z, .vertical = e.vertical };
    }

    fn raised(e: Edge, m: *const Map) bool {
        return (if (e.vertical) m.open_v[e.id(m)] else m.open_h[e.id(m)]) != 0;
    }

    fn run(e: Edge, m: *const Map) Motor {
        var start = e;
        while ((if (e.vertical) start.z else start.x) > 0) {
            var prev = start;
            if (e.vertical) prev.z -= 1 else prev.x -= 1;
            if (!prev.exists(m) or prev.raised(m)) break;
            start = prev;
        }
        var n: u16 = 1;
        while (start.along(n).exists(m) and !start.along(n).raised(m)) n += 1;
        return .{ .edge = start, .length = n };
    }
};

const Motor = struct {
    edge: Edge,
    length: u16,
    slide: u8 = 0,
    timer: u8 = hold,

    fn contains(self: Motor, e: Edge) bool {
        if (self.edge.vertical != e.vertical) return false;
        if (e.vertical) return e.x == self.edge.x and e.z >= self.edge.z and e.z - self.edge.z < self.length;
        return e.z == self.edge.z and e.x >= self.edge.x and e.x - self.edge.x < self.length;
    }

    fn publish(self: Motor, m: *Map) void {
        for (0..self.length) |i| {
            const at = self.edge.along(@intCast(i));
            m.setGateOpen(@intFromBool(at.vertical), @intCast(at.id(m)), self.slide >= clear);
        }
    }

    fn valid(self: Motor, m: *const Map) bool {
        if (self.slide > steps or self.timer > hold or (self.slide == 0 and self.timer == 0) or self.length == 0 or self.length > m.n or !self.edge.exists(m)) return false;
        for (0..self.length) |i| {
            const at = self.edge.along(@intCast(i));
            if (!at.exists(m) or at.raised(m)) return false;
        }
        return true;
    }
};

pub const State = struct {
    active: std.ArrayList(Motor) = .empty,

    pub fn deinit(g: *State, a: std.mem.Allocator) void {
        g.active.deinit(a);
        g.* = .{};
    }

    pub fn write(g: *const State, out: *std.Io.Writer) !void {
        for (g.active.items) |v| try codec.put(out, v);
    }

    pub fn restore(g: *State, a: std.mem.Allocator, bytes: []const u8) !void {
        var in = std.Io.Reader.fixed(bytes);
        const m = &park.world.get().map;
        errdefer g.deinit(a);
        while (in.bufferedLen() > 0) {
            const item = try codec.take(Motor, &in);
            if (!item.valid(m)) return error.InvalidGateMotion;
            for (g.active.items) |other| if (other.contains(item.edge) or item.contains(other.edge)) return error.InvalidGateMotion;
            try g.active.append(a, item);
        }
        for (g.active.items) |v| v.publish(m);
    }

    // A fresh grid contains manual openings only. Preserve the movement of
    // intact gates across an unrelated tree, building or path edit.
    pub fn reapply(g: *State, m: *Map) void {
        var i: usize = 0;
        while (i < g.active.items.len) {
            const v = g.active.items[i];
            if (!v.valid(m)) {
                _ = g.active.orderedRemove(i);
                continue;
            }
            v.publish(m);
            i += 1;
        }
    }

    pub fn amount(g: *const State, x: u16, z: u16, vertical: bool) f32 {
        const e = Edge{ .x = x, .z = z, .vertical = vertical };
        for (g.active.items) |v| if (v.contains(e)) return @as(f32, @floatFromInt(v.slide)) / steps;
        return if (e.raised(&park.world.get().map)) 1 else 0;
    }

    pub fn advance(g: *State) void {
        const m = &park.world.get().map;
        var i: usize = 0;
        while (i < g.active.items.len) {
            const v = &g.active.items[i];
            if (v.timer > 0) {
                v.timer -= 1;
                v.slide = @min(steps, v.slide + 1);
            } else v.slide -|= 1;
            v.publish(m);
            if (v.slide == 0) {
                _ = g.active.orderedRemove(i);
            } else i += 1;
        }
    }

    fn call(g: *State, a: std.mem.Allocator, m: *const Map, e: Edge) bool {
        if (!e.exists(m)) return true;
        for (g.active.items) |*v| if (v.contains(e)) {
            v.timer = hold;
            return v.slide >= clear;
        };
        if (e.raised(m)) return true;
        g.active.append(a, e.run(m)) catch return false;
        return false;
    }

    // Foot traffic uses the closest segment at either side of the cell.
    pub fn onFoot(g: *State, s: *Simulation, x: f64, z: f64) void {
        const m = &park.world.get().map;
        const c = m.cellOf(x, z);
        if (!m.inBounds(c.x, c.z)) return;
        for (0..2) |i| {
            const a: u16 = @intCast(c.x);
            const b: u16 = @intCast(c.z);
            const dx = a + @as(u16, @intCast(i));
            const dz = b + @as(u16, @intCast(i));
            if (@abs(@as(f64, @floatFromInt(dx)) * m.cellSize() - x) <= 2.3)
                _ = g.call(s.allocator, m, .{ .x = dx, .z = b, .vertical = true });
            if (@abs(@as(f64, @floatFromInt(dz)) * m.cellSize() - z) <= 2.3)
                _ = g.call(s.allocator, m, .{ .x = a, .z = dz, .vertical = false });
        }
    }

    /// A manual driver has no route. Trace the body and the next second of
    /// travel to ask for a gate in time, including while reversing. The gate
    /// motor still decides when it is safe to cross.
    pub fn driving(g: *State, s: *Simulation, vehicle: *const Entity, heading: f64, speed: f64) void {
        if (vehicle.role == .bus) return;
        const m = &park.world.get().map;
        const half = @import("../game/vehicles/vehicle_motion.zig").bodyLength(vehicle.role) * 0.5;
        const sign: f64 = if (speed < 0) -1 else 1;
        const dx = @sin(heading) * sign;
        const dz = @cos(heading) * sign;
        var d = -half - 1.5;
        var a = m.cellOf(vehicle.x + dx * d, vehicle.z + dz * d);
        while (d < half + 6 + @abs(speed)) {
            d += 0.5;
            const b = m.cellOf(vehicle.x + dx * d, vehicle.z + dz * d);
            if (b.eql(a)) continue;
            defer a = b;
            if (!m.inBounds(a.x, a.z) or !m.inBounds(b.x, b.z)) continue;
            const x: u16 = @intCast(@max(a.x, b.x));
            const z: u16 = @intCast(@max(a.z, b.z));
            if (a.x != b.x) _ = g.call(s.allocator, m, .{ .x = x, .z = @intCast(a.z), .vertical = true });
            if (a.z != b.z) _ = g.call(s.allocator, m, .{ .x = @intCast(a.x), .z = z, .vertical = false });
            if (a.x != b.x and a.z != b.z) {
                _ = g.call(s.allocator, m, .{ .x = x, .z = @intCast(b.z), .vertical = true });
                _ = g.call(s.allocator, m, .{ .x = @intCast(b.x), .z = z, .vertical = false });
            }
        }
    }

    pub fn waiting(g: *State, s: *Simulation, vehicle: *const Entity, cells: []const i32, index: usize) bool {
        if (index >= cells.len or vehicle.role == .bus or vehicle.role == .helicopter) return false;
        const m = &park.world.get().map;
        const here = m.cellOf(vehicle.x, vehicle.z);
        var x = here.x;
        var z = here.z;
        var distance: f64 = 0;
        const length = if (vehicle.role == .tour) @as(f64, 3.5) else 3.0;
        // Hold the leaves for the rear even when the front is on the far side.
        for (g.active.items) |*v| {
            const ox = @as(f64, @floatFromInt(v.edge.x)) * m.cellSize();
            const oz = @as(f64, @floatFromInt(v.edge.z)) * m.cellSize();
            const normal = if (v.edge.vertical) vehicle.x - ox else vehicle.z - oz;
            const side = if (v.edge.vertical) vehicle.z - oz else vehicle.x - ox;
            if (@abs(normal) <= length and side >= -1 and side <= @as(f64, @floatFromInt(v.length)) * m.cellSize() + 1) v.timer = hold;
        }
        for (cells[index..]) |id| {
            if (id < 0 or id >= m.n * m.n) break;
            const nx = @mod(id, m.n);
            const nz = @divTrunc(id, m.n);
            if (distance > 18) break;
            if (@abs(nx - x) + @abs(nz - z) == 1) {
                const vertical = nx != x;
                const edge = Edge{ .x = @intCast(@max(nx, x)), .z = @intCast(@max(nz, z)), .vertical = vertical };
                if (!g.call(s.allocator, m, edge)) {
                    const cross = @as(f64, @floatFromInt(if (vertical) edge.x else edge.z)) * m.cellSize();
                    if (distance <= length + m.cellSize() and @abs((if (vertical) vehicle.x else vehicle.z) - cross) <= length) return true;
                }
            }
            if (nx != x or nz != z) distance += m.cellSize();
            x = nx;
            z = nz;
        }
        return false;
    }
};

test "a driver opens a pair together and the leaves keep their progress through save and closing" {
    const t = std.testing;
    var grid = try @import("world_grid.zig").Grid.init(t.allocator, 16, 2, 0);
    defer grid.deinit();
    const m = &park.world.get().map;
    defer park.world.shutdown();
    const mapBytes = try grid.bake(t.allocator, m);
    defer t.allocator.free(mapBytes);
    const a = Edge{ .x = 7, .z = 3, .vertical = true };
    const b = a.along(1);
    for ([_]Edge{ a, b }) |e| {
        m.fence_v[e.id(m)] = park.map.FENCE_BASIC;
        m.gate_v[e.id(m)] = 1;
    }
    var g: State = .{};
    defer g.deinit(t.allocator);
    for (0..11) |_| {
        try t.expect(!g.call(t.allocator, m, a));
        g.advance();
    }
    try t.expectEqual(g.amount(7, 3, true), g.amount(7, 4, true));
    try t.expect(!a.raised(m));
    var data: std.Io.Writer.Allocating = .init(t.allocator);
    defer data.deinit();
    try g.write(&data.writer);
    var restored: State = .{};
    defer restored.deinit(t.allocator);
    try restored.restore(t.allocator, data.written());
    try t.expectEqualSlices(Motor, g.active.items, restored.active.items);
    for (0..12) |_| restored.advance();
    try t.expect(a.raised(m) and b.raised(m));
    try t.expect(restored.call(t.allocator, m, b));
    for (0..50) |_| restored.advance();
    try t.expect(!a.raised(m) and !b.raised(m));
    try t.expectEqual(0, restored.active.items.len);
}
