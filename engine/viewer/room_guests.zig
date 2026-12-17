//! Only the room the owner is visiting has indoor figures. A service starts
//! a visit, but the figure keeps its appearance, seat and real-time pace even
//! if the simulation has moved on and reused the guest's row.
const std = @import("std");
const rooms = @import("../rooms.zig");
const Layout = rooms.Layout;
const Simulation = @import("../simulation.zig").Simulation;
const Handle = @import("../entities.zig").Handle;
const Service = @import("../catalog.zig").Service;
const people = @import("people.zig");
const steps = @import("park").guests.Gait{};
const Vec = [3]f32;

pub const Figure = struct {
    style: people.Style,
    at: Vec,
    yaw: f32,
    gait: [2]f32 = .{ 0, 0 },
    sleeping: bool = false,
};

const walk = 1.2;
const max_places = 64;
const max_figures = 256; // Includes departing guests and private visits.

fn own(number: u32, salt: u64) f32 {
    const hash = std.hash.Wyhash.hash(salt, std.mem.asBytes(&number));
    return @as(f32, @floatFromInt(hash % 1000)) / 999;
}

fn duration(service: Service, number: u32) f32 {
    const span: [2]f32 = switch (service) {
        .meal => .{ 50, 85 },
        .hunger => .{ 9, 15 },
        .thirst => .{ 7, 11 },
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
    const cell = 0.4;
    const pitch = 64;
    const count = pitch * 40; // The resort's 60 x 35 tiles, plus a solid rim.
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
    stay: f32,

    fn advance(b: *Body, length: f32, dt: f32) bool {
        switch (b.stage) {
            .entering => {
                b.dist = @min(length, b.dist + walk * dt);
                if (b.dist == length) b.stage = .staying;
            },
            .staying => {
                b.stay -= dt;
                if (b.stay <= 0 and !b.here) {
                    b.stage = .leaving;
                    b.slot = null;
                }
            },
            .leaving => {
                b.dist -= walk * dt;
                if (b.dist <= 0) return false;
            },
        }
        return true;
    }

    fn draw(b: *const Body, grid: *const Grid, layout: *const Layout) ?Figure {
        if (b.stage == .staying) {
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
                    f.sleeping = true;
                    f.at[1] += 0.75;
                    f.at[2] += 0.74 * height;
                },
            }
            return f;
        }
        const a = grid.sample(b.stop, @max(0, b.dist - 0.12));
        const c = grid.sample(b.stop, b.dist + 0.12);
        const returning = b.stage == .leaving;
        const dx = if (returning) a[0] - c[0] else c[0] - a[0];
        const dz = if (returning) a[2] - c[2] else c[2] - a[2];
        const covered = if (returning) 2 * grid.tiles[b.stop].dist - b.dist else b.dist;
        return .{
            .style = b.style,
            .at = grid.sample(b.stop, b.dist),
            .yaw = std.math.atan2(dx, dz),
            .gait = .{ @floatCast(covered * steps.cadence(0.75, b.style.scale[1])), 0.75 },
        };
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
        style.look[1] = @mod(style.look[1], 64);
        style.look[2] = 0;
        style.look[3] = 0;
        self.bodies[self.len] = .{
            .guest = guest,
            .style = style,
            .service = service,
            .slot = slot,
            .stop = stop,
            .stage = if (seated) .staying else .entering,
            .dist = if (seated) self.grid.tiles[stop].dist else 0,
            .stay = duration(service, e.number) * if (seated) own(e.number, 2) else 1,
        };
        self.len += 1;
    }

    fn animate(self: *State, layout: *const Layout, dt: f32) []const Figure {
        var i: usize = 0;
        var n: usize = 0;
        while (i < self.len) {
            const b = &self.bodies[i];
            if (!b.advance(self.grid.tiles[b.stop].dist, dt)) {
                self.remove(i);
                continue;
            }
            if (b.draw(&self.grid, layout)) |f| {
                self.figures[n] = f;
                n += 1;
            }
            i += 1;
        }
        return self.figures[0..n];
    }
};
