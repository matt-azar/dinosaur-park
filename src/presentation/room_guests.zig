//! Only the room the owner is visiting has indoor figures. A service starts
//! a visit, but the figure keeps its appearance, seat and real-time pace even
//! if the simulation has moved on and reused the guest's row.
const std = @import("std");
const rooms = @import("../game/buildings/rooms.zig");
const Layout = rooms.Layout;
const Simulation = @import("../game/simulation/simulation.zig").Simulation;
const Handle = @import("../game/simulation/entities.zig").Handle;
const Service = @import("../integration/catalog.zig").Service;
const people = @import("people.zig");
const steps = @import("park").guests.Gait{};
const Vec = [3]f32;

pub const Figure = struct {
    style: people.Style,
    at: Vec,
    yaw: f32,
    gait: [2]f32 = .{ 0, 0 },
    recline: f32 = 0,

    // Rotate the patient's local frame before applying individual height
    // and build. At rest +Y points toward the pillow and +Z faces up.
    pub fn transform(f: Figure, base: Vec) [16]f32 {
        const scale = f.style.scale;
        var m = @import("rendering/bounds.zig").world(base, f.yaw, scale);
        if (f.recline == 0) return m;
        const angle = f.recline * (std.math.pi / 2.0);
        const c = @cos(angle);
        const s = @sin(angle);
        const forward = Vec{ @sin(f.yaw), 0, @cos(f.yaw) };
        for (forward, 0..) |z, i| {
            const up: f32 = if (i == 1) 1 else 0;
            m[4 + i] = (c * up - s * z) * scale[1];
            m[8 + i] = (s * up + c * z) * scale[2];
        }
        return m;
    }
};

const walk = 1.2;
const turn_distance = 0.30;
const max_places = 64;
const max_figures = 256; // Includes departing guests and private visits.

fn own(number: u32, salt: u64) f32 {
    const hash = std.hash.Wyhash.hash(salt, std.mem.asBytes(&number));
    return @as(f32, @floatFromInt(hash % 1000)) / 999;
}

fn duration(service: Service, number: u32) f32 {
    const span: [2]f32 = switch (service) {
        .meal => .{ 50, 85 },
        .rest => .{ 30, 50 },
        .shelter => .{ 8, 12 },
        .museum => .{ 25, 40 },
        .souvenir => .{ 14, 24 },
        .first_aid => .{ 20, 30 },
        .room => .{ 0, 0 },
        .bladder => .{ 6, 10 },
        else => .{ 10, 15 },
    };
    return std.math.lerp(span[0], span[1], own(number, 1));
}

// All paths begin at the same door. Build one tree of walking distances
// on entry and reuse it in both directions for each place in the room.
const Grid = struct {
    // A 40 cm grid missed the 13 cm strip of legal foot positions
    // between the west restaurant tables and the wall. The 20 cm grid
    // samples the wall clearance itself so diners can round the table.
    const cell = 0.2;
    const pitch = 128;
    const count = pitch * 72; // The resort's 120 x 70 tiles, plus a solid rim.
    const Tile = struct { dist: f32 = -1, parent: u16 = 0 };
    tiles: [count]Tile,
    corner: [2]f32,
    stops: [max_places]u16,
    lift: u16,

    fn point(g: *const Grid, i: u16) Vec {
        return .{
            g.corner[0] + cell * @as(f32, @floatFromInt(i % pitch)),
            0,
            g.corner[1] + cell * @as(f32, @floatFromInt(i / pitch)),
        };
    }

    fn nearest(g: *const Grid, at: Vec, connected: bool) ?u16 {
        var winner: ?u16 = null;
        var best = std.math.inf(f32);
        for (&g.tiles, 0..) |tile, i| {
            if (tile.dist < 0 or (connected and !std.math.isFinite(tile.dist))) continue;
            const p = g.point(@intCast(i));
            const x, const z = .{ p[0] - at[0], p[2] - at[2] };
            const d = x * x + z * z;
            if (d < best) {
                best = d;
                winner = @intCast(i);
            }
        }
        return winner;
    }

    fn build(g: *Grid, layout: *const Layout) bool {
        const w: usize = @intFromFloat(@ceil(layout.width / cell));
        const h: usize = @intFromFloat(@ceil(layout.depth / cell));
        if (w + 2 > pitch or h + 2 > count / pitch or layout.places.len > max_places) return false;
        const room = rooms.Frame{ .origin = @splat(0), .layout = layout };
        g.corner = .{ @floatCast(-layout.width / 2 - cell * 0.5), @floatCast(-layout.depth / 2 - cell * 0.5) };
        @memset(&g.tiles, .{});
        for (1..h + 1) |z| {
            for (1..w + 1) |x| {
                const i: u16 = @intCast(z * pitch + x);
                const p = g.point(i);
                if (room.passable(p[0], p[2])) g.tiles[i].dist = std.math.inf(f32);
            }
        }
        const door = g.nearest(.{ 0, 0, @floatCast(layout.depth / 2 - 0.65) }, false) orelse return false;
        g.flood(door);
        for (layout.places, 0..) |place, i| g.stops[i] = g.nearest(place.approach, true).?;
        if (layout.lift) |lift| g.lift = g.nearest(lift, true).?;
        return true;
    }

    fn flood(g: *Grid, door: u16) void {
        var queue: [count]u16 = undefined;
        var queued: std.StaticBitSet(count) = .empty;
        var begin: usize = 0;
        var end: usize = 1;
        queue[0] = door;
        g.tiles[door] = .{ .dist = 0, .parent = door };
        while (begin < end) : (begin += 1) {
            const here = queue[begin % count];
            queued.unset(here);
            for ([_]i32{ -pitch, 0, pitch }) |dz| {
                for ([_]i32{ -1, 0, 1 }) |dx| {
                    if (dx == 0 and dz == 0) continue;
                    // Both adjacent tiles must be clear before cutting diagonally.
                    const diagonal = dx != 0 and dz != 0;
                    if (diagonal and (g.tiles[@intCast(here + dx)].dist < 0 or g.tiles[@intCast(here + dz)].dist < 0)) continue;
                    const next: u16 = @intCast(here + dx + dz);
                    const distance = g.tiles[here].dist + if (diagonal) @as(f32, cell * std.math.sqrt2) else cell;
                    if (distance >= g.tiles[next].dist) continue;
                    g.tiles[next] = .{ .dist = distance, .parent = here };
                    if (queued.isSet(next)) continue;
                    queue[end % count] = next;
                    queued.set(next);
                    end += 1;
                }
            }
        }
    }

    fn sample(g: *const Grid, stop: u16, dist: f32) Vec {
        if (dist >= g.tiles[stop].dist) return g.point(stop);
        var end = stop;
        while (true) {
            const start = g.tiles[end].parent;
            const from = g.tiles[start].dist;
            if (from <= dist) {
                const a = g.point(start);
                const b = g.point(end);
                const t = (dist - from) / (g.tiles[end].dist - from);
                return .{ std.math.lerp(a[0], b[0], t), 0, std.math.lerp(a[2], b[2], t) };
            }
            end = start;
        }
    }
};

const Body = struct {
    guest: Handle,
    style: people.Style,
    service: Service,
    here: bool = true,
    slot: ?usize,
    stop: u16,
    stage: enum { entering, staying, leaving } = .entering,
    dist: f32 = 0,
    delay: f32 = 0,
    stay: f32,

    // Spend part of a step turning into a marked spot or backing into a
    // chair. Keep that place occupied until the guest is back in the aisle.
    fn approach(b: *const Body, layout: *const Layout) f32 {
        const slot = b.slot orelse return 0;
        return switch (layout.places[slot].pose) {
            .sit => walk * 0.65,
            .stand => walk * 0.38,
            .sleep => walk * 1.65,
            .private => 0,
        };
    }

    fn advance(b: *Body, length: f32, dt: f32) bool {
        if (dt <= 0) return true;
        switch (b.stage) {
            .entering => {
                const held = @min(b.delay, dt);
                b.delay -= held;
                b.dist = @min(length, b.dist + walk * (dt - held));
                if (b.dist == length) b.stage = .staying;
            },
            .staying => {
                b.stay -= dt;
                if (b.stay <= 0 and !b.here) {
                    b.stage = .leaving;
                }
            },
            .leaving => {
                b.dist -= walk * dt;
                if (b.dist <= 0) return false;
            },
        }
        return true;
    }

    fn atPlace(b: *const Body, layout: *const Layout) ?Figure {
        const place = layout.places[b.slot orelse return null];
        var f = Figure{ .style = b.style, .at = place.at, .yaw = place.yaw };
        const height = b.style.scale[1];
        switch (place.pose) {
            .private => return null,
            .stand => {},
            .sit => {
                f.style.look[1] += 8 * 64;
                // people.vert lowers the hips by 0.38 before scaling.
                f.at[1] += 0.46 - (0.89 - 0.38) * height;
            },
            .sleep => {
                f.recline = 1;
                f.at[1] += 0.75;
                f.at[2] += 0.74 * height;
            },
        }
        return f;
    }

    fn ease(t: f32, start: f32, end: f32) f32 {
        const k = std.math.clamp((t - start) / (end - start), 0, 1);
        return k * k * (3 - 2 * k);
    }

    // Turn at the foot of the bed, sit on its edge, then lift the feet
    // and slide back. The same motion runs in reverse on discharge.
    fn lieBack(f: *Figure, stop: Figure, t: f32) void {
        const turn = @mod(stop.yaw - f.yaw + std.math.pi, std.math.tau) - std.math.pi;
        f.yaw += turn * ease(t, 0, 0.31);
        f.gait[1] *= 1 - ease(t, 0, 0.25);
        if (t <= 0.25) return;
        const h = stop.style.scale[1];
        const sit = ease(t, 0.25, 0.52);
        const recline = ease(t, 0.52, 1);
        const hips = sit * (1 - recline);
        const knees = sit * (1 - ease(t, 0.50, 0.75));
        f.gait = .{ 0, 0 };
        f.recline = recline;
        // Pose 9 in people.vert.glsl takes hip and knee bends in the
        // two otherwise unused gaze fields of the patient.
        f.style.look[1] += 9 * 64;
        f.style.look[2] = hips;
        f.style.look[3] = knees;
        const edge = stop.at[2] - 0.74 * h + 0.90;
        f.at[0] = std.math.lerp(f.at[0], stop.at[0], sit);
        f.at[1] = std.math.lerp(f.at[1], 0.62 - 0.51 * h, sit);
        f.at[2] = std.math.lerp(f.at[2], edge, sit);
        if (recline == 0) return;
        // Pivot around the actual hip joint after the seated hip drop.
        const angle = recline * (std.math.pi / 2.0);
        const hip = (0.89 - 0.38 * hips) * h;
        f.at[1] = std.math.lerp(0.62, stop.at[1], recline) - @cos(angle) * hip;
        f.at[2] = std.math.lerp(edge, stop.at[2] - 0.89 * h, ease(t, 0.57, 1)) + @sin(angle) * hip;
    }

    fn draw(b: *const Body, grid: *const Grid, layout: *const Layout) ?Figure {
        if (b.delay > 0) return null;
        if (b.stage == .staying) return b.atPlace(layout);
        const length = grid.tiles[b.stop].dist;
        const dist = @min(length, b.dist);
        const a = grid.sample(b.stop, @max(0, dist - turn_distance));
        const c = grid.sample(b.stop, dist + turn_distance);
        const returning = b.stage == .leaving;
        const dx = if (returning) a[0] - c[0] else c[0] - a[0];
        const dz = if (returning) a[2] - c[2] else c[2] - a[2];
        const covered = if (returning) 2 * length - dist else dist;
        // The shader expects a hip angle in radians. Keep short children
        // walking too, with more footfalls per meter instead of a run.
        const stride = @min(steps.walk_swing, b.style.swing(walk));
        var figure = Figure{
            .style = b.style,
            .at = grid.sample(b.stop, dist),
            .yaw = std.math.atan2(dx, dz),
            .gait = .{ @floatCast(b.style.phase + covered * steps.cadence(stride, b.style.scale[1])), @floatCast(stride) },
        };
        if (b.dist > length) {
            const stop = b.atPlace(layout).?;
            const t = @min(1, (b.dist - length) / b.approach(layout));
            if (stop.recline > 0) {
                lieBack(&figure, stop, t);
                return figure;
            }
            const blend = t * t * (3 - 2 * t);
            for (&figure.at, stop.at) |*v, dest| v.* = std.math.lerp(v.*, dest, blend);
            const turn = @mod(stop.yaw - figure.yaw + std.math.pi, std.math.tau) - std.math.pi;
            figure.yaw += turn * blend;
            // Below 0.2 radians the crowd shader eases into the seat pose.
            figure.style = stop.style;
            figure.gait[1] *= 1 - blend;
        }
        return figure;
    }
};

pub const State = struct {
    lot: u32 = 0,
    entered: u64 = 0,
    grid: Grid = undefined,
    bodies: [max_figures]Body = undefined,
    figures: [max_figures]Figure = undefined,
    len: usize = 0,

    pub fn clear(self: *State) void {
        self.lot = 0;
        self.len = 0;
    }

    /// real_dt is unscaled wall time. Discard all figures on room changes.
    pub fn frame(self: *State, s: *const Simulation, layout: *const Layout, real_dt: f32) []const Figure {
        if (s.owner.mode != .room or layout.places.len == 0 or s.population == null) {
            self.clear();
            return &.{};
        }
        const entered = s.owner.lot != self.lot or s.owner.entered != self.entered;
        if (entered) {
            self.clear();
            if (!self.grid.build(layout)) return &.{};
            self.lot = s.owner.lot;
            self.entered = s.owner.entered;
        }
        const building = s.buildings.get(self.lot) orelse {
            self.clear();
            return &.{};
        };
        for (self.bodies[0..self.len]) |*b| b.here = false;
        if (!building.broken) {
            for (s.visits.parties.items) |*p| {
                if (p.goal.lot != self.lot or p.phase != .serving) continue;
                for (p.members[0..p.size], 0..) |*member, i| {
                    if (p.served & (@as(u8, 1) << @intCast(i)) == 0) continue;
                    self.visit(s, layout, member.handle, p.goal.service, entered);
                }
            }
            // An emergency walk-in reaches a bed through the medical order,
            // not a shop sale. Only the patient uses it.
            for (s.ops.cases.rows.items) |*case| {
                if (case.visit.clinic != self.lot or case.visit.treated_at == 0) continue;
                const order = s.ops.request(case.visit.id) orelse continue;
                self.visit(s, layout, order.work.subject orelse continue, .first_aid, entered);
            }
        }
        return self.animate(layout, if (s.time.paused) 0 else real_dt);
    }

    fn remove(self: *State, i: usize) void {
        self.len -= 1;
        self.bodies[i] = self.bodies[self.len];
    }

    fn visit(self: *State, s: *const Simulation, layout: *const Layout, guest: Handle, service: Service, seated: bool) void {
        for (self.bodies[0..self.len], 0..) |*b, i| {
            if (!b.guest.eql(guest)) continue;
            if (b.service == service) {
                b.here = true;
                return;
            }
            // A hotel guest may already be back for dinner.
            self.remove(i);
            break;
        }
        if (self.len == self.bodies.len) return;
        const e = s.population.?.registry.read(guest) orelse return;
        var slot: ?usize = null;
        var overflow: ?u16 = null;
        for (layout.places, 0..) |place, i| {
            if (place.service != service) continue;
            if (service == .bladder and overflow == null) overflow = self.grid.stops[i];
            for (self.bodies[0..self.len]) |*b| {
                if (b.slot == i) break;
            } else {
                slot = i;
                break;
            }
        }
        // Restrooms and the hotel lift take visitors out of sight. Everyone
        // else waits outside if there is no matching place available.
        const stop = if (slot) |i| self.grid.stops[i] else if (service == .room and layout.lift != null) self.grid.lift else overflow orelse return;
        var style = people.guest(s, guest.index);
        // Retain personal carriage and arm swing, leave skipping outdoors.
        style.look[0] = @mod(style.look[0], 1024);
        style.look[1] = @mod(style.look[1], 64);
        style.look[2] = 0;
        style.look[3] = 0;
        // Parties are served together, but the narrow doorway only fits
        // one walker. Queue the rest just outside so their bodies don't
        // occupy identical positions for the whole shared aisle.
        var delay: f32 = 0;
        if (!seated) {
            for (self.bodies[0..self.len]) |*b| {
                if (b.stage != .entering) continue;
                delay = @max(delay, b.delay + (0.72 - b.dist) / walk);
            }
        }
        self.bodies[self.len] = .{
            .delay = delay,
            .guest = guest,
            .style = style,
            .service = service,
            .slot = slot,
            .stop = stop,
            .stage = if (seated) .staying else .entering,
            .dist = if (seated) self.grid.tiles[stop].dist else 0,
            .stay = duration(service, e.number) * if (seated) own(e.number, 2) else 1,
        };
        if (seated) self.bodies[self.len].dist += self.bodies[self.len].approach(layout);
        self.len += 1;
    }

    fn animate(self: *State, layout: *const Layout, dt: f32) []const Figure {
        var i: usize = 0;
        var n: usize = 0;
        while (i < self.len) {
            const b = &self.bodies[i];
            const length = self.grid.tiles[b.stop].dist;
            if (!b.advance(length + b.approach(layout), dt)) {
                self.remove(i);
                continue;
            }
            if (b.stage == .leaving and b.dist <= length) b.slot = null;
            if (b.draw(&self.grid, layout)) |f| {
                self.figures[n] = f;
                n += 1;
            }
            i += 1;
        }
        return self.figures[0..n];
    }
};

test "indoor guests walk both ways at room speed with a distance matched stride" {
    const t = std.testing;
    const lobby = @import("content").rooms.find("resort").?;
    var grid: Grid = undefined;
    try t.expect(grid.build(lobby));
    const length = grid.tiles[grid.lift].dist;
    for ([_]f32{ 1, 0.72, 0.97, 0.5 }, [_]f64{ 1, 1.1, 0.86, 1.1 }) |height, stride_k| {
        var walker = Body{
            .guest = .{ .kind = .guest, .index = 0, .generation = 1 },
            .style = .{ .type_id = 0, .scale = @splat(height), .look = @splat(0), .stride_k = stride_k },
            .service = .room,
            .slot = null,
            .stop = grid.lift,
            .stay = 0,
            .here = false,
        };
        for ([_]bool{ false, true }) |returning| {
            const start: f32 = if (returning) length else 0;
            const sign: f32 = if (returning) -1 else 1;
            for (0..120) |_| try t.expect(walker.advance(length, 1.0 / 60.0));
            const before = walker.draw(&grid, lobby).?;
            try t.expect(walker.advance(length, 0));
            try t.expectEqualDeep(before, walker.draw(&grid, lobby).?);
            for (0..30) |_| try t.expect(walker.advance(length, 1.0 / 30.0));
            const after = walker.draw(&grid, lobby).?;
            const stride = after.gait[1];
            const cycles = (after.gait[0] - before.gait[0]) / std.math.tau;
            try t.expect(stride <= steps.walk_swing and stride > 0.20);
            if (height == 1) try t.expect(cycles * 120 > 105 and cycles * 120 < 120);
            try t.expectApproxEqAbs(@as(f32, walk), @as(f32, @floatCast(4 * cycles * steps.leg * height * @sin(stride))), 0.001);
            try t.expectApproxEqAbs(start + sign * 3 * walk, walker.dist, 0.001);
            if (!returning) {
                for (0..1000) |_| {
                    if (walker.stage == .staying) break;
                    try t.expect(walker.advance(length, 1.0 / 60.0));
                } else return error.NoLift;
                try t.expect(walker.draw(&grid, lobby) == null);
                try t.expect(walker.advance(length, 0.01));
            }
        }
    }
}

test "indoor guests settle into lobby seats, pause and stand before releasing their seat" {
    const t = std.testing;
    const lobby = @import("content").rooms.find("resort").?;
    var state = State{};
    try t.expect(state.grid.build(lobby));
    const stop = state.grid.stops[0];
    const length = state.grid.tiles[stop].dist;
    state.len = 1;
    const walker = &state.bodies[0];
    walker.* = .{
        .guest = .{ .kind = .guest, .index = 0, .generation = 1 },
        .style = .{ .type_id = 0, .look = @splat(0) },
        .service = .rest,
        .slot = 0,
        .stop = stop,
        .dist = length,
        .stay = 0,
        .here = false,
    };
    const approach = state.animate(lobby, 0)[0];
    const midway = state.animate(lobby, 0.325)[0];
    const seated = state.animate(lobby, 0.326)[0];
    for (approach.at, midway.at, seated.at) |a, m, s| try t.expectApproxEqAbs((a + s) / 2, m, 0.001);
    try t.expectApproxEqAbs(approach.gait[1] / 2, midway.gait[1], 0.001);
    try t.expectEqual(@as(f32, 8 * 64), seated.style.look[1]);
    try t.expectEqual([2]f32{ 0, 0 }, seated.gait);
    try t.expectEqualDeep(seated, state.animate(lobby, 0)[0]);
    try t.expect(walker.stage == .staying);
    _ = state.animate(lobby, 0.01);
    const rising = state.animate(lobby, 0.325)[0];
    try t.expect(walker.stage == .leaving and walker.slot != null);
    for (rising.at, midway.at) |a, b| try t.expectApproxEqAbs(a, b, 0.001);
    _ = state.animate(lobby, 0.326);
    try t.expect(walker.slot == null);
}

test "indoor guests sit and recline in both clinic beds then step back into the aisle" {
    const t = std.testing;
    const clinic = @import("content").rooms.find("first_aid").?;
    var state = State{};
    try t.expect(state.grid.build(clinic));
    for ([_]f32{ 1, 0.7 }, 0..) |height, i| {
        const stop = state.grid.stops[i];
        const length = state.grid.tiles[stop].dist;
        state.len = 1;
        const walker = &state.bodies[0];
        walker.* = .{
            .guest = .{ .kind = .guest, .index = 0, .generation = 1 },
            .style = .{ .type_id = 0, .look = @splat(0), .scale = .{ 0.86 * height, height, 0.86 * height } },
            .service = .first_aid,
            .slot = i,
            .stop = stop,
            .dist = length,
            .stay = 0,
            .here = false,
        };
        var previous = state.animate(clinic, 0)[0];
        var turns: usize = 0;
        var bends: usize = 0;
        var resting = false;
        for (0..216) |_| {
            const f = state.animate(clinic, 1.0 / 60.0)[0];
            try t.expectEqualDeep(f, state.animate(clinic, 0)[0]);
            const m = f.transform(f.at);
            const p = previous.transform(previous.at);
            // Track feet and head as well as the inclining bed axis.
            for (0..3) |axis| {
                try t.expect(@abs(m[12 + axis] - p[12 + axis]) < 0.065);
                try t.expect(@abs(m[12 + axis] + 1.6 * m[4 + axis] - p[12 + axis] - 1.6 * p[4 + axis]) < 0.09);
            }
            try t.expectApproxEqAbs(height, std.math.hypot(m[5], std.math.hypot(m[4], m[6])), 0.001);
            if (f.style.look[2] > 0.9 and f.style.look[3] > 0.9) bends += 1;
            if (f.recline > 0 and f.recline < 1) {
                try t.expect(m[5] >= -0.001 and m[6] <= 0 and m[9] >= 0);
                try t.expect(walker.slot == i);
                turns += 1;
            }
            if (walker.stage == .staying) {
                const place = clinic.places[i];
                try t.expectApproxEqAbs(-height, m[6], 0.001);
                try t.expectApproxEqAbs(height * 0.86, m[9], 0.001);
                try t.expectEqual(place.at[0], f.at[0]);
                try t.expectEqual(@as(f32, 0.75), f.at[1]);
                try t.expectApproxEqAbs(place.at[2] + 0.74 * height, f.at[2], 0.001);
                resting = true;
            }
            previous = f;
        }
        try t.expect(turns > 70 and bends > 4 and resting);
        try t.expect(walker.stage == .leaving and walker.slot == null and walker.dist < length);
        try t.expectEqual(@as(usize, 0), state.animate(clinic, 20).len);
    }
}
