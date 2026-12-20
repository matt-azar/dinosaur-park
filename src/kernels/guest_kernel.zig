//! Guest row storage and batch operations over the world's map.
//! A tick updates needs, advances routes and waits, and indexes the guests
//! by cell. A frame interpolates their positions and fills instance buffers.
//! The game handles events such as a completed wait or a building visit.
//! Single-row operations share the same calculations as batch operations.
const std = @import("std");
const gd = @import("storage.zig").host;
const g = @import("guests.zig");
const rows = @import("rows.zig");
const jobs = @import("jobs.zig");
const world = @import("world.zig");
const map_zig = @import("map.zig");
const spatial = @import("spatial.zig");
const Map = map_zig.Map;

const alloc = gd.allocator;
const MAX_VARIANTS = 64;
const NAN = std.math.nan(f32);

/// A longer array with what `old` held, the rest `fill`; `old` is let go.
fn grown(comptime T: type, old: []T, len: usize, fill: T) []T {
    const out = alloc.alloc(T, len) catch @trap();
    @memcpy(out[0..old.len], old);
    @memset(out[old.len..], fill);
    if (old.len != 0) alloc.free(old);
    return out;
}

fn drop(comptime T: type, held: *[]T) void {
    if (held.len != 0) alloc.free(held.*);
    held.* = &.{};
}

/// Truncate the coordinate and clamp it to the grid.
inline fn clampCell(v: f64, side: usize) usize {
    if (!(v > 0.0)) return 0;
    if (v >= @as(f64, @floatFromInt(side))) return side - 1;
    return @intFromFloat(v);
}

pub const GuestKernel = struct {
    pub const VERSION: i64 = 8;
    /// Lists of places the script asks about (`set_points`, `near`).
    pub const SETS = 4;

    table: rows.Table,
    /// The table's numbers and which rows are taken (taken again after every `add`).
    d: []f64,
    live: []const u8,
    traffic: g.Traffic,
    // A slot each:
    routes: []g.Route,
    codes: []u16, // what the loop under way answers for the guest
    steps: []Kind, // immutable party roles for a single parallel movement tick
    sums: []f64, // three: where a party's drawn members are (x, z summed, how many)
    next: []i32, // the next guest in the same cell, -1 none
    // Who stands where (`index`).
    cell_n: usize,
    heads: []i32, // a cell: its first guest, -1 none
    keys: []u32, // the cells with someone in them
    keys_len: usize,
    /// The animals guests may watch: x, z a slot, not a number once gone.
    eyes: []f32,
    /// Places guests' thoughts ask about (the animals, the scenery, shelter):
    /// x, y, z a place, `points_n` of them a list.
    points: [SETS][]f32,
    points_n: [SETS]usize,
    // Animal points are from the start of the guests' tick. The shared
    // animal index belongs to a later phase and can already be newer.
    exhibits: spatial.SpatialIndex,
    nearby: spatial.List(usize),
    view: gd.PackedFloat64Array,
    /// Frames drawn (`draw`).
    frames: usize,
    /// A guest's style, party and place in line. Updated on changes only.
    crowd: []g.Crowd,
    gait: g.Gait,
    frame: g.Frame,
    buffers: [MAX_VARIANTS]gd.PackedFloat32Array,
    blobs: gd.PackedFloat32Array,

    pub fn init(self: *GuestKernel) void {
        self.table.init(g.ROW);
        self.d = &.{};
        self.live = &.{};
        self.traffic = .{};
        self.routes = &.{};
        self.codes = &.{};
        self.steps = &.{};
        self.sums = &.{};
        self.next = &.{};
        self.cell_n = 0;
        self.heads = &.{};
        self.keys = &.{};
        self.keys_len = 0;
        self.eyes = &.{};
        for (&self.points) |*p| p.* = &.{};
        self.points_n = @splat(0);
        self.exhibits = .{};
        self.nearby = .{};
        self.view = gd.PackedFloat64Array.init();
        self.frames = 0;
        self.crowd = &.{};
        self.gait = .{};
        self.frame = .{};
        for (&self.buffers) |*b| b.* = gd.PackedFloat32Array.init();
        self.blobs = gd.PackedFloat32Array.init();
    }
    pub fn deinit(self: *GuestKernel) void {
        for (self.routes) |*r| drop(f32, &r.pts);
        drop(g.Route, &self.routes);
        self.traffic.deinit();
        drop(u16, &self.codes);
        drop(Kind, &self.steps);
        drop(f64, &self.sums);
        drop(i32, &self.next);
        drop(i32, &self.heads);
        drop(u32, &self.keys);
        drop(f32, &self.eyes);
        drop(g.Crowd, &self.crowd);
        self.exhibits.deinit();
        self.nearby.deinit();
        self.view.deinit();
        for (&self.points) |*p| drop(f32, p);
        self.table.deinit();
        for (&self.buffers) |*b| b.deinit();
        self.blobs.deinit();
    }

    /// After the table may have moved: its numbers again, and a slot of
    /// everything else for each of its rows.
    fn sync(self: *GuestKernel) void {
        self.d = self.table.all();
        self.live = self.table.taken();
        const slots = self.table.slots;
        if (self.routes.len < slots) {
            self.routes = grown(g.Route, self.routes, slots, .{});
            self.codes = grown(u16, self.codes, slots, 0);
            self.steps = grown(Kind, self.steps, slots, .none);
            self.sums = grown(f64, self.sums, slots * 3, 0.0);
            self.next = grown(i32, self.next, slots, -1);
            self.keys = grown(u32, self.keys, slots, 0);
            self.crowd = grown(g.Crowd, self.crowd, slots, .{});
        }
    }

    inline fn rowAt(self: *GuestKernel, i: usize) []f64 {
        return self.d[i * g.ROW ..][0..g.ROW];
    }
    fn rowOf(self: *GuestKernel, id: i64) ?[]f64 {
        if (id < 0) return null;
        const i: usize = @intCast(id);
        if (i >= self.live.len or self.live[i] == 0) return null;
        return self.rowAt(i);
    }
    /// The row of a guest another guest's row names (a leader, one they stay
    /// with), if that guest is still about.
    inline fn other(self: *GuestKernel, field: f64) ?[]f64 {
        const r = self.rowOf(g.idOf(field)) orelse return null;
        const flags = g.int(r[g.FLAGS]);
        if (flags & g.IN_PARK == 0 or flags & g.DEAD != 0) return null;
        return r;
    }

    pub fn fields(_: *GuestKernel) gd.PackedByteArray {
        return gd.bytes(comptime rows.names(g.F));
    }

    // --- Rows ----------------------------------------------------------------------

    /// A new guest's row, as a `Visitor` starts out.
    pub fn add(self: *GuestKernel) i64 {
        const i = self.table.add();
        self.sync();
        const r = self.rowAt(i);
        r[g.FLAGS] = g.USED;
        r[g.SCALE] = 1.0;
        r[g.FRAME] = 1.0;
        r[g.STRIDEK] = 1.0;
        r[g.STATE] = g.S_PAUSE;
        r[g.SPEED] = 1.4;
        r[g.TIRE] = 1.0 / 320.0;
        r[g.ENERGY] = 1.0;
        r[g.LITTER] = -1.0;
        r[g.LEADER] = -1.0;
        r[g.STANDBY] = -1.0;
        r[g.EYED] = -1.0;
        r[g.ROUTE_VER] = -1.0;
        r[g.FACE] = std.math.nan(f64);
        self.crowd[i] = .{ .number = @intCast(i) };
        self.routes[i].n = 0;
        self.routes[i].at = 0;
        return @intCast(i);
    }
    pub fn remove(self: *GuestKernel, id: i64) void {
        if (self.rowOf(id) == null) return;
        const i: usize = @intCast(id);
        drop(f32, &self.routes[i].pts);
        self.routes[i] = .{};
        self.table.remove(i);
    }

    /// One number of guest `id`'s row (`getF` and `setF`: not `get` and `set`,
    /// which every engine object has already).
    pub fn getF(self: *GuestKernel, id: i64, field: i64) f64 {
        const r = self.rowOf(id) orelse return 0.0;
        if (field < 0 or field >= g.ROW) return 0.0;
        return r[@intCast(field)];
    }
    pub fn setF(self: *GuestKernel, id: i64, field: i64, value: f64) void {
        const r = self.rowOf(id) orelse return;
        if (field < 0 or field >= g.ROW) return;
        r[@intCast(field)] = value;
    }
    pub fn setFlag(self: *GuestKernel, id: i64, which: i64, on: i64) void {
        const r = self.rowOf(id) orelse return;
        var f = g.int(r[g.FLAGS]);
        f = if (on != 0) f | which else f & ~which;
        r[g.FLAGS] = @floatFromInt(f | g.USED);
    }
    /// 1 if any bit of `which` is set.
    pub fn flagOf(self: *GuestKernel, id: i64, which: i64) i64 {
        const r = self.rowOf(id) orelse return 0;
        return if (g.int(r[g.FLAGS]) & which != 0) 1 else 0;
    }
    /// The script puts the guest somewhere (`Visitor.position = ...`): there
    /// now and a tick ago, so nothing is drawn of a walk between the two.
    pub fn place(self: *GuestKernel, id: i64, v: *const gd.Vector3) void {
        const r = self.rowOf(id) orelse return;
        r[g.FLAGS] = @floatFromInt(g.int(r[g.FLAGS]) & ~g.ASIDE);
        r[g.SX] = v.x;
        r[g.SY] = v.y;
        r[g.SZ] = v.z;
        r[g.PX] = v.x;
        r[g.PY] = v.y;
        r[g.PZ] = v.z;
    }

    // --- Routes ---------------------------------------------------------------------

    fn routeFor(self: *GuestKernel, i: usize, points: usize) *g.Route {
        const way = &self.routes[i];
        if (way.pts.len < points * 2) {
            drop(f32, &way.pts);
            way.pts = alloc.alloc(f32, @max(32, points * 2)) catch @trap();
        }
        self.rowAt(i)[g.CURB_WAIT] = 0;
        way.n = @intCast(points);
        way.at = 0;
        return way;
    }

    /// Guest `id` is to walk to these points in turn.
    pub fn setRoute(self: *GuestKernel, id: i64, points: *const gd.PackedVector3Array) void {
        const r = self.rowOf(id) orelse return;
        const src = points.items();
        const way = self.routeFor(@intCast(id), src.len);
        for (src, 0..) |p, k| {
            way.pts[k * 2] = p.x;
            way.pts[k * 2 + 1] = p.z;
        }
        r[g.ROUTE_N] = @floatFromInt(src.len);
    }
    /// The same along path cells (index z * n + x of a map `n` cells a side,
    /// `cell` meters each): through each one's middle moved by (off_x, off_z),
    /// the guest's own place on the path's width.
    pub fn setRouteCells(self: *GuestKernel, id: i64, cells: *const gd.PackedInt64Array, n: i64, cell: f64, off_x: f64, off_z: f64) void {
        const r = self.rowOf(id) orelse return;
        if (n <= 0) return;
        const src = cells.items();
        const way = self.routeFor(@intCast(id), src.len);
        for (src, 0..) |c, k| {
            const cx: f64 = @floatFromInt(@mod(c, n));
            const cz: f64 = @floatFromInt(@divFloor(c, n));
            // (As the script's Vector3: the middle in 32 bits, then the offset.)
            way.pts[k * 2] = @as(f32, @floatCast((cx + 0.5) * cell)) + @as(f32, @floatCast(off_x));
            way.pts[k * 2 + 1] = @as(f32, @floatCast((cz + 0.5) * cell)) + @as(f32, @floatCast(off_z));
        }
        r[g.ROUTE_N] = @floatFromInt(src.len);
    }
    pub fn clearRoute(self: *GuestKernel, id: i64) void {
        const r = self.rowOf(id) orelse return;
        const way = &self.routes[@intCast(id)];
        way.n = 0;
        way.at = 0;
        r[g.CURB_WAIT] = 0;
        r[g.ROUTE_N] = 0.0;
    }

    // --- The animals guests watch ---------------------------------------------------

    // --- What thoughts ask about ----------------------------------------------------

    /// Which places of list `which` are within `range` meters of `at`, in the
    /// list's order.
    pub fn near(self: *GuestKernel, which: i64, at: *const gd.Vector3, range: f64) gd.PackedInt32Array {
        var out = gd.PackedInt32Array.init();
        if (which < 0 or which >= SETS) return out;
        const w: usize = @intCast(which);
        const pts = self.points[w];
        const r2: f32 = @floatCast(range * range);
        var found: [64]i32 = undefined;
        var n: usize = 0;
        var more = false;
        for (0..self.points_n[w]) |i| {
            const dx = pts[i * 3] - at.x;
            const dy = pts[i * 3 + 1] - at.y;
            const dz = pts[i * 3 + 2] - at.z;
            if (dx * dx + dy * dy + dz * dz > r2) continue;
            if (n == found.len) {
                more = true;
                break;
            }
            found[n] = @intCast(i);
            n += 1;
        }
        if (more) {
            // (Seldom: more than a screenful near. Counted, then listed.)
            n = 0;
            for (0..self.points_n[w]) |i| {
                const dx = pts[i * 3] - at.x;
                const dy = pts[i * 3 + 1] - at.y;
                const dz = pts[i * 3 + 2] - at.z;
                if (dx * dx + dy * dy + dz * dz <= r2) n += 1;
            }
            out.resize(n);
            const ids = out.itemsMut();
            n = 0;
            for (0..self.points_n[w]) |i| {
                const dx = pts[i * 3] - at.x;
                const dy = pts[i * 3 + 1] - at.y;
                const dz = pts[i * 3 + 2] - at.z;
                if (dx * dx + dy * dy + dz * dz > r2) continue;
                ids[n] = @intCast(i);
                n += 1;
            }
            return out;
        }
        if (n == 0) return out;
        out.resize(n);
        @memcpy(out.itemsMut(), found[0..n]);
        return out;
    }

    // --- The tick -------------------------------------------------------------------

    /// The (guest, answer) pairs of the loop just run, in row order.
    /// Resolve both budgets in the first counting pass, after all workers
    /// finish. Only the main thread decides which rows get a slot.
    const Budget = enum { thoughts, starts, none };
    fn answers(self: *GuestKernel, comptime limit: Budget, budget: i64, every: f64) gd.PackedInt32Array {
        var out = gd.PackedInt32Array.init();
        const slots = self.table.slots;
        var n: usize = 0;
        var left = budget;
        for (self.codes[0..slots], 0..) |*c, i| {
            if (c.* == 0) continue;
            if (limit == .thoughts and c.* & g.THINKS != 0) {
                if (left > 0) {
                    left -= 1;
                } else {
                    // Restore overdue time for the next tick, keeping any
                    // LITTERED event due on this same tick.
                    const r = self.rowAt(i);
                    r[g.THINK] = every - r[g.TDT];
                    c.* &= ~g.THINKS;
                }
            }
            if (limit == .starts and c.* == g.WAITED and self.crowd[i].opening and
                self.rowAt(i)[g.STATE] == g.S_PAUSE)
            {
                if (left > 0) left -= 1 else c.* = 0;
            }
            if (c.* != 0) n += 1;
        }
        if (n == 0) return out;
        out.resize(n * 2);
        const pairs = out.itemsMut();
        n = 0;
        for (self.codes[0..slots], 0..) |c, i| {
            if (c == 0) continue;
            pairs[n] = @intCast(i);
            pairs[n + 1] = c;
            n += 2;
        }
        return out;
    }

    /// Whether row `i` is a guest in the park: stepped and drawn.
    inline fn about(self: *GuestKernel, i: usize) ?[]f64 {
        if (self.live[i] == 0) return null;
        const r = self.rowAt(i);
        const flags = g.int(r[g.FLAGS]);
        if (flags & g.IN_PARK == 0 or flags & g.DEAD != 0) return null;
        return r;
    }
    /// The same, and not one a test has stopped (FROZEN): those are where
    /// they are for everyone else, but no loop moves them.
    inline fn stepped(self: *GuestKernel, i: usize) ?[]f64 {
        const r = self.about(i) orelse return null;
        return if (g.int(r[g.FLAGS]) & g.FROZEN != 0) null else r;
    }

    // Five short phases per tick. Size dispatch by population even after
    // admissions have doubled table capacity or guests have left.
    const parallel_guests = 8 * jobs.CHUNK;

    /// Every guest's time in the park, needs and timers (`dt` game-seconds on;
    /// `every`: seconds between thoughts at this game speed). Answers who is to
    /// drop a wrapper (LITTERED) and who is due a thought (THINKS, TDT in the row).
    pub fn needs(self: *GuestKernel, dt: f64, every: f64, budget: i64) gd.PackedInt32Array {
        const Ctx = struct {
            k: *GuestKernel,
            dt: f64,
            every: f64,
            fn body(c: *@This(), _: usize, from: usize, to: usize) void {
                for (from..to) |i| {
                    c.k.codes[i] = if (c.k.stepped(i)) |r| g.needs(r, c.dt, c.every) else 0;
                }
            }
        };
        var ctx = Ctx{ .k = self, .dt = dt, .every = every };
        jobs.eachActive(&ctx, self.table.slots, self.table.used, parallel_guests, Ctx.body);
        return self.answers(.thoughts, budget, every);
    }

    /// What kind of step a row takes.
    const Kind = enum { solo, follower, by, none };
    fn kindOf(self: *GuestKernel, r: []const f64) Kind {
        const flags = g.int(r[g.FLAGS]);
        if (flags & g.DOWN != 0) return .solo;
        if (r[g.LEADER] >= 0.0 and self.other(r[g.LEADER]) != null) return .follower;
        if (r[g.STANDBY] >= 0.0) return if (self.other(r[g.STANDBY]) != null) .by else .none;
        return .solo;
    }

    /// Five numbers per vehicle, x, z, vx, vz and half width in meters.
    pub fn setTraffic(self: *GuestKernel, records: *const gd.PackedFloat64Array) void {
        const map = &world.get().map;
        self.traffic.set(records.items(), @as(f64, @floatFromInt(map.n)) * map.cellSize());
    }

    /// Every guest's step: `dt` game-seconds of waiting, of walking the route,
    /// of keeping beside the leader or by one who is down. `version`:
    /// ParkMap.graph_version (a route planned on another is asked for again).
    /// Answers ARRIVED, WAITED, REROUTE, TREATED and LOST.
    pub fn step(self: *GuestKernel, dt: f64, version: f64, starts: i64) gd.PackedInt32Array {
        const Ctx = struct {
            k: *GuestKernel,
            map: *const Map,
            t: g.Tick,
            // Classify before any leader changes its ASIDE flag. A party
            // can straddle worker chunks. Position snapshots are disjoint.
            fn prepare(c: *@This(), _: usize, from: usize, to: usize) void {
                const k = c.k;
                for (from..to) |i| {
                    k.codes[i] = 0;
                    k.steps[i] = .none;
                    const r = k.about(i) orelse continue;
                    r[g.PX] = r[g.SX];
                    r[g.PY] = r[g.SY];
                    r[g.PZ] = r[g.SZ];
                    if (g.int(r[g.FLAGS]) & g.FROZEN == 0) k.steps[i] = k.kindOf(r);
                }
            }
            fn solo(c: *@This(), _: usize, from: usize, to: usize) void {
                const k = c.k;
                for (from..to) |i| {
                    if (k.steps[i] != .solo) continue;
                    const r = k.rowAt(i);
                    k.codes[i] = g.stepSolo(r, c.map, &k.routes[i], &c.t);
                    g.turnHead(r, &c.t);
                }
            }
            // A leader by one of the party who is down (who does not move in this pass).
            fn by(c: *@This(), _: usize, from: usize, to: usize) void {
                const k = c.k;
                for (from..to) |i| {
                    if (k.steps[i] != .by) continue;
                    const r = k.rowAt(i);
                    g.standBy(r, k.other(r[g.STANDBY]).?, c.map, &c.t);
                    g.turnHead(r, &c.t);
                }
            }
            // Those who follow, beside where their leader now is.
            fn follow(c: *@This(), _: usize, from: usize, to: usize) void {
                const k = c.k;
                for (from..to) |i| {
                    if (k.steps[i] != .follower) continue;
                    const r = k.rowAt(i);
                    g.followRow(r, k.other(r[g.LEADER]).?, c.map, &c.t);
                }
            }
        };
        var ctx = Ctx{ .k = self, .map = &world.get().map, .t = g.Tick.of(dt, version, &self.traffic) };
        const slots = self.table.slots;
        jobs.eachActive(&ctx, slots, self.table.used, parallel_guests, Ctx.prepare);
        jobs.eachActive(&ctx, slots, self.table.used, parallel_guests, Ctx.solo);
        jobs.eachActive(&ctx, slots, self.table.used, parallel_guests, Ctx.by);
        jobs.eachActive(&ctx, slots, self.table.used, parallel_guests, Ctx.follow);
        return self.answers(.starts, starts, 0);
    }
    /// One guest's step, whichever it is (`Visitor._simulate`).
    pub fn stepOne(self: *GuestKernel, id: i64, dt: f64, version: f64) i64 {
        const r = self.rowOf(id) orelse return 0;
        const map: *const Map = &world.get().map;
        const t = g.Tick.of(dt, version, &self.traffic);
        r[g.PX] = r[g.SX];
        r[g.PY] = r[g.SY];
        r[g.PZ] = r[g.SZ];
        switch (self.kindOf(r)) {
            .solo => {
                const code = g.stepSolo(r, map, &self.routes[@intCast(id)], &t);
                g.turnHead(r, &t);
                return code;
            },
            .by => {
                g.standBy(r, self.other(r[g.STANDBY]).?, map, &t);
                g.turnHead(r, &t);
            },
            .follower => g.followRow(r, self.other(r[g.LEADER]).?, map, &t),
            .none => {},
        }
        return 0;
    }
    /// `Visitor._move`: along the route.
    pub fn walkOne(self: *GuestKernel, id: i64, dt: f64, version: f64) i64 {
        const r = self.rowOf(id) orelse return 0;
        const t = g.Tick.of(dt, version, &self.traffic);
        r[g.PX] = r[g.SX];
        r[g.PY] = r[g.SY];
        r[g.PZ] = r[g.SZ];
        const code = g.move(r, &world.get().map, &self.routes[@intCast(id)], &t);
        g.turnHead(r, &t);
        return code;
    }

    // --- Who stands where -----------------------------------------------------------

    /// Sorts the guests on foot into the cells of a map `n` cells a side
    /// (`cell` meters each) and eases apart those closer than `space` in the
    /// same cell (their rows' PTX, PTZ, at most `most` meters; the first eight
    /// of a cell). `n` 0 forgets the cells.
    pub fn index(self: *GuestKernel, n: i64, cell: f64, space: f64, most: f64) void {
        for (self.keys[0..self.keys_len]) |key| self.heads[key] = -1;
        self.keys_len = 0;
        if (n <= 0 or cell <= 0.0) return;
        const side: usize = @intCast(n);
        if (self.cell_n != side) {
            drop(i32, &self.heads);
            self.heads = grown(i32, self.heads, side * side, -1);
            self.cell_n = side;
        }
        const inv = 1.0 / cell;
        // From the last row down, so that each cell's list runs in row order.
        var i = self.table.slots;
        while (i > 0) {
            i -= 1;
            const r = self.about(i) orelse continue;
            if (g.int(r[g.FLAGS]) & g.HIDDEN != 0) continue;
            r[g.PTX] = 0.0;
            r[g.PTZ] = 0.0;
            const key = clampCell(r[g.SZ] * inv, side) * side + clampCell(r[g.SX] * inv, side);
            if (self.heads[key] < 0) {
                self.keys[self.keys_len] = @intCast(key);
                self.keys_len += 1;
            }
            self.next[i] = self.heads[key];
            self.heads[key] = @intCast(i);
        }
        for (self.keys[0..self.keys_len]) |key| {
            var ids: [8]usize = undefined;
            var m: usize = 0;
            var at = self.heads[key];
            while (at >= 0 and m < ids.len) : (at = self.next[@intCast(at)]) {
                ids[m] = @intCast(at);
                m += 1;
            }
            for (0..m) |a| {
                for (a + 1..m) |b| g.pushApart(self.rowAt(ids[a]), self.rowAt(ids[b]), ids[a], ids[b], space, most);
            }
        }
    }
    /// How many guests `index` found in cell `i` (z * n + x).
    pub fn cellCount(self: *GuestKernel, i: i64) i64 {
        if (i < 0 or @as(usize, @intCast(i)) >= self.heads.len) return 0;
        var n: i64 = 0;
        var at = self.heads[@intCast(i)];
        while (at >= 0) : (at = self.next[@intCast(at)]) n += 1;
        return n;
    }
    /// Their rows, in row order.
    pub fn cellIds(self: *GuestKernel, i: i64) gd.PackedInt32Array {
        var out = gd.PackedInt32Array.init();
        const n: usize = @intCast(self.cellCount(i));
        if (n == 0) return out;
        out.resize(n);
        const ids = out.itemsMut();
        var at = self.heads[@intCast(i)];
        var k: usize = 0;
        while (at >= 0 and k < n) : (at = self.next[@intCast(at)]) {
            ids[k] = at;
            k += 1;
        }
        return out;
    }
    /// Guests on foot in each square block of a grid `side` blocks a side,
    /// `block` meters each (ParkSim.crowd).
    pub fn blocks(self: *GuestKernel, side: i64, block: f64) gd.PackedInt32Array {
        var out = gd.PackedInt32Array.init();
        if (side <= 0 or block <= 0.0) return out;
        const s: usize = @intCast(side);
        out.resize(s * s);
        const counts = out.itemsMut();
        @memset(counts, 0);
        const inv = 1.0 / block;
        for (0..self.table.slots) |i| {
            const r = self.about(i) orelse continue;
            if (g.int(r[g.FLAGS]) & g.HIDDEN != 0) continue;
            counts[clampCell(r[g.SZ] * inv, s) * s + clampCell(r[g.SX] * inv, s)] += 1;
        }
        return out;
    }

    // --- The frame ------------------------------------------------------------------

    pub fn setOpening(self: *GuestKernel, id: i64, opening: i64) void {
        if (self.rowOf(id) == null) return;
        self.crowd[@intCast(id)].opening = opening != 0;
    }
};
