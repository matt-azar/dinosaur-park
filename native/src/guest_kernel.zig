//! GuestKernel: every guest's row of numbers and the loops over them. The
//! script's side is `GuestDraw` (scripts/entities/guest_draw.gd), which keeps
//! the same field names and the GDScript references the tests compare each
//! loop with, and `ParkSim` (scripts/park_sim.gd), which calls the loops:
//!
//!   a tick     `needs` (time, needs and timers of all), then `step` (waits,
//!              routes, followers, a leader by one who is down), then `index`
//!              (who stands in which cell, eased apart where they overlap)
//!   a frame    `draw` (where each is drawn, between the last two ticks), then
//!              `render` (the MultiMesh buffers of those in view)
//!
//! `needs`, `step` and `draw` answer short lists of (guest, what happened) for
//! the script to act on: a thought that is due, a route walked, a wait over, a
//! guest using a building. Decisions stay the script's. Each loop also has an entry
//! for one guest (`needs_one`, `step_one`, `walk_one`, `follow_one`,
//! `stand_by_one`, `draw_one`), which is what `Visitor._simulate`, `_move`,
//! `_follow` and `_present` call when a test steps one guest by hand.
//!
//! The rows are the kernel's own (a `rows.Table`), not the World's: guests
//! outlive a park's world by a frame, and the world is let go at each new park.
//! The ground comes from the World's map (map.zig), always current.
const std = @import("std");
const gd = @import("storage.zig").host;
const g = @import("guests.zig");
const rows = @import("rows.zig");
const jobs = @import("jobs.zig");
const world = @import("world.zig");
const map_zig = @import("map.zig");
const spatial = @import("spatial.zig");
const AnimalKernel = @import("animal_kernel.zig").AnimalKernel;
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

/// GDScript's `clampi(int(v), 0, side - 1)`.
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

    /// Gait's constants: LEG, WALK_SWING, RUN_SWING, WALK_PACE, RUN_PACE.
    pub fn setGait(self: *GuestKernel, leg: f64, walk_swing: f64, run_swing: f64, walk_pace: f64, run_pace: f64) void {
        self.gait = .{ .leg = leg, .walk_swing = walk_swing, .run_swing = run_swing, .walk_pace = walk_pace, .run_pace = run_pace };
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
    /// Rows in use.
    pub fn count(self: *GuestKernel) i64 {
        return @intCast(self.table.used);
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
    /// Three fields from `field` on as a vector (draw_pos, position).
    pub fn get3(self: *GuestKernel, id: i64, field: i64) gd.Vector3 {
        const r = self.rowOf(id) orelse return .{};
        if (field < 0 or field + 2 >= g.ROW) return .{};
        const o: usize = @intCast(field);
        return .{ .x = @floatCast(r[o]), .y = @floatCast(r[o + 1]), .z = @floatCast(r[o + 2]) };
    }
    pub fn set3(self: *GuestKernel, id: i64, field: i64, v: *const gd.Vector3) void {
        const r = self.rowOf(id) orelse return;
        if (field < 0 or field + 2 >= g.ROW) return;
        const o: usize = @intCast(field);
        r[o] = v.x;
        r[o + 1] = v.y;
        r[o + 2] = v.z;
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
    /// What is left of guest `id`'s route (y is 0).
    pub fn routeOf(self: *GuestKernel, id: i64) gd.PackedVector3Array {
        var out = gd.PackedVector3Array.init();
        if (self.rowOf(id) == null) return out;
        const have = &self.routes[@intCast(id)];
        const left = have.left();
        if (left == 0) return out;
        out.resize(left);
        const pts = out.itemsMut();
        for (0..left) |k| {
            const at = (have.at + k) * 2;
            pts[k] = .{ .x = have.pts[at], .y = 0.0, .z = have.pts[at + 1] };
        }
        return out;
    }

    // --- The animals guests watch ---------------------------------------------------

    /// Animal `slot` of the list guests watch (a row's EYED) is at (x, z).
    pub fn setEye(self: *GuestKernel, slot: i64, x: f64, z: f64) void {
        if (slot < 0 or slot >= 1 << 20) return;
        const s: usize = @intCast(slot);
        if (s * 2 + 1 >= self.eyes.len) self.eyes = grown(f32, self.eyes, @max(64, (s + 1) * 4), NAN);
        self.eyes[s * 2] = @floatCast(x);
        self.eyes[s * 2 + 1] = @floatCast(z);
    }
    /// It is gone (dead, or taken away): nobody turns to it.
    pub fn clearEye(self: *GuestKernel, slot: i64) void {
        if (slot < 0) return;
        const s: usize = @intCast(slot);
        if (s * 2 + 1 >= self.eyes.len) return;
        self.eyes[s * 2] = NAN;
        self.eyes[s * 2 + 1] = NAN;
    }
    pub fn clearEyes(self: *GuestKernel) void {
        @memset(self.eyes, NAN);
    }

    // --- What thoughts ask about ----------------------------------------------------

    /// List `which` of places is `pts` from now on (ParkSim, once a tick: the
    /// animals, the scenery, the shelters).
    pub fn setPoints(self: *GuestKernel, which: i64, pts: *const gd.PackedVector3Array) void {
        if (which < 0 or which >= SETS) return;
        const w: usize = @intCast(which);
        const from = pts.items();
        if (self.points[w].len < from.len * 3) {
            drop(f32, &self.points[w]);
            self.points[w] = alloc.alloc(f32, @max(48, from.len * 6)) catch @trap();
        }
        for (from, 0..) |p, i| {
            self.points[w][i * 3] = p.x;
            self.points[w][i * 3 + 1] = p.y;
            self.points[w][i * 3 + 2] = p.z;
        }
        if (w == 0) { // GuestDraw.ANIMALS
            const map = &world.get().map;
            self.exhibits.resize(@as(f64, @floatFromInt(map.n)) * map.cellSize());
            self.exhibits.begin();
            for (from, 0..) |p, i| self.exhibits.add(p.x, p.z, spatial.DINO, i, 0);
            self.exhibits.build();
        }
        self.points_n[w] = from.len;
    }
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
    /// Candidate order is the park's, not the order of cells in the
    /// spatial index. A tie for the best view goes to the first dinosaur.
    fn visibleSlots(self: *GuestKernel, origin: gd.Vector3, radius: f64) []const usize {
        const r2: f32 = @floatCast(radius * radius);
        const pts = self.points[0];
        self.nearby.clear();
        var it = self.exhibits.near(origin.x, origin.z, radius);
        while (it.next()) |e| {
            const i = e.row();
            const dx = pts[i * 3] - origin.x;
            const dy = pts[i * 3 + 1] - origin.y;
            const dz = pts[i * 3 + 2] - origin.z;
            if (dx * dx + dy * dy + dz * dz <= r2) self.nearby.push(i);
        }
        const ids = self.nearby.slice();
        std.mem.sortUnstable(usize, ids, {}, std.sort.asc(usize));
        return ids;
    }

    /// Visitor._view_animals. The thought queue is serial. Read the shared
    /// show snapshot by slot, then the live row and node for the few nearby.
    /// Reports [gain, best, hidden seconds, clear seconds, rays, (slot, code)...].
    pub fn observe(self: *GuestKernel, data: *const gd.PackedFloat64Array, origin: *const gd.Vector3, eye: *const gd.Vector3, range: f64, slack: f64, seconds: f64, carn: f64, herb: f64, ignore: i64, obscured: f64, clear: f64, hidden_sight: f64, kill_sight: f64) gd.PackedFloat64Array {
        const info = data.items();
        if (info.len != self.points_n[0] * 5 or range <= 0.0) return gd.PackedFloat64Array.init();
        const park = world.get();
        const ids = self.visibleSlots(origin.*, range + slack);
        var view = g.ExhibitView{
            .origin = origin.*,
            .eye = eye.*,
            .range = range,
            .seconds = seconds,
            .carn = carn,
            .herb = herb,
            .ignore = @intCast(ignore),
            .obscured = obscured,
            .clear = clear,
            .hidden_sight = hidden_sight,
            .kill_sight = kill_sight,
        };
        const field_count = 5 + ids.len * 2;
        if (self.view.len() != field_count) self.view.resize(field_count);
        const out = self.view.itemsMut();
        var n: usize = 5;
        for (ids) |i| {
            const entry = info[i * 5 ..][0..5];
            const row: i64 = @intFromFloat(entry[0]);
            const d = park.animals.dinoAt(row) orelse continue;
            const at: usize = @intCast(row);
            const pos = AnimalKernel.guestViewPosition(park.animals.dino_ids.items[at]) orelse continue;
            const event = view.look(&park.map, i, d, &park.animals.watches.items[at], pos, entry);
            if (event != 0) {
                out[n] = @floatFromInt(i);
                out[n + 1] = @floatFromInt(event);
                n += 2;
            }
        }
        out[0] = view.gain;
        out[1] = @floatFromInt(view.best);
        out[2] = view.obscured;
        out[3] = view.clear;
        out[4] = @floatFromInt(view.lines);
        if (n != field_count) self.view.resize(n);
        return self.view.share();
    }

    /// How many guests' FLAGS have, of the bits `mask`, exactly `want` set.
    pub fn countFlags(self: *GuestKernel, mask: i64, want: i64) i64 {
        var n: i64 = 0;
        for (0..self.table.slots) |i| {
            if (self.live[i] == 0) continue;
            if (g.int(self.rowAt(i)[g.FLAGS]) & mask == want) n += 1;
        }
        return n;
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
        jobs.each(&ctx, self.table.slots, Ctx.body);
        return self.answers(.thoughts, budget, every);
    }
    pub fn needsOne(self: *GuestKernel, id: i64, dt: f64, every: f64) i64 {
        const r = self.rowOf(id) orelse return 0;
        return g.needs(r, dt, every);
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
            // Where everyone was, and those who go by themselves (who lead, too).
            fn solo(c: *@This(), _: usize, from: usize, to: usize) void {
                const k = c.k;
                for (from..to) |i| {
                    k.codes[i] = 0;
                    const r = k.about(i) orelse continue;
                    r[g.PX] = r[g.SX];
                    r[g.PY] = r[g.SY];
                    r[g.PZ] = r[g.SZ];
                    if (g.int(r[g.FLAGS]) & g.FROZEN != 0 or k.kindOf(r) != .solo) continue;
                    k.codes[i] = g.stepSolo(r, c.map, &k.routes[i], &c.t);
                    g.turnHead(r, &c.t);
                }
            }
            // A leader by one of the party who is down (who does not move in this pass).
            fn by(c: *@This(), _: usize, from: usize, to: usize) void {
                const k = c.k;
                for (from..to) |i| {
                    const r = k.stepped(i) orelse continue;
                    if (k.kindOf(r) != .by) continue;
                    g.standBy(r, k.other(r[g.STANDBY]).?, c.map, &c.t);
                    g.turnHead(r, &c.t);
                }
            }
            // Those who follow, beside where their leader now is.
            fn follow(c: *@This(), _: usize, from: usize, to: usize) void {
                const k = c.k;
                for (from..to) |i| {
                    const r = k.stepped(i) orelse continue;
                    if (k.kindOf(r) != .follower) continue;
                    g.followRow(r, k.other(r[g.LEADER]).?, c.map, &c.t);
                }
            }
        };
        var ctx = Ctx{ .k = self, .map = &world.get().map, .t = g.Tick.of(dt, version, &self.traffic) };
        const slots = self.table.slots;
        jobs.each(&ctx, slots, Ctx.solo);
        jobs.each(&ctx, slots, Ctx.by);
        jobs.each(&ctx, slots, Ctx.follow);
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
    /// `Visitor._follow`: beside the leader the row names. 1 if there is one.
    pub fn followOne(self: *GuestKernel, id: i64, dt: f64) i64 {
        const r = self.rowOf(id) orelse return 0;
        r[g.PX] = r[g.SX];
        r[g.PY] = r[g.SY];
        r[g.PZ] = r[g.SZ];
        const lead = self.other(r[g.LEADER]) orelse return 0;
        const t = g.Tick.of(dt, 0.0, &self.traffic);
        g.followRow(r, lead, &world.get().map, &t);
        return 1;
    }
    /// `Visitor._stand_by`'s walking: by the one the row names. 1 if there is one.
    pub fn standByOne(self: *GuestKernel, id: i64, dt: f64) i64 {
        const r = self.rowOf(id) orelse return 0;
        r[g.PX] = r[g.SX];
        r[g.PY] = r[g.SY];
        r[g.PZ] = r[g.SZ];
        const down = self.other(r[g.STANDBY]) orelse return 0;
        const t = g.Tick.of(dt, 0.0, &self.traffic);
        g.standBy(r, down, &world.get().map, &t);
        g.turnHead(r, &t);
        return 1;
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

    fn frameOf(self: *GuestKernel, dt: f64, alpha: f64, eye: *const gd.Vector3, far2: f64) *const g.Frame {
        if (self.frame.dt != dt) self.frame = g.Frame.of(dt);
        self.frame.alpha = alpha;
        // (No camera: the script passes a place that is no number.)
        self.frame.has_eye = @abs(eye.x) < 1.0e30 and @abs(eye.y) < 1.0e30 and @abs(eye.z) < 1.0e30;
        self.frame.eye = .{ eye.x, eye.y, eye.z };
        self.frame.far2 = far2;
        return &self.frame;
    }

    /// Where every guest is drawn this frame, `dt` game-seconds after the last:
    /// `alpha` of the way from where the tick before last had them to where the
    /// last has them. `eye`: the camera. Within `far2` (meters, squared) of it
    /// guests periodically renew their place on the path. Beyond `reach2`
    /// they stay at their simulated position. Only scripted guests (a seat,
    /// deck, play or return walk) need to cross back into the script.
    pub fn draw(self: *GuestKernel, dt: f64, alpha: f64, eye: *const gd.Vector3, far2: f64, reach2: f64, targets: *const gd.PackedFloat32Array) gd.PackedInt32Array {
        const slots = self.table.slots;
        // Where the drawn members of each party are: one who has stopped with
        // nothing to look at turns to the others.
        @memset(self.sums[0 .. slots * 3], 0.0);
        for (0..slots) |i| {
            const r = self.about(i) orelse continue;
            const flags = g.int(r[g.FLAGS]);
            if (flags & g.GROUP == 0 or flags & g.DRAWN == 0) continue;
            const lead = g.idOf(r[g.LEADER]);
            const key: usize = if (lead >= 0 and @as(usize, @intCast(lead)) < slots) @intCast(lead) else i;
            self.sums[key * 3] += r[g.DX];
            self.sums[key * 3 + 1] += r[g.DZ];
            self.sums[key * 3 + 2] += 1.0;
        }
        const Ctx = struct {
            k: *GuestKernel,
            map: *const Map,
            f: *const g.Frame,
            reach2: f64,
            slots: usize,
            fn body(c: *@This(), _: usize, from: usize, to: usize) void {
                const k = c.k;
                const f = c.f;
                for (from..to) |i| {
                    k.codes[i] = 0;
                    const r = k.stepped(i) orelse continue;
                    const flags = g.int(r[g.FLAGS]);
                    if (flags & g.BUS_WALK != 0) continue; // drawn by the bus
                    if (flags & g.SPECIAL != 0) {
                        // The script's own: every frame near the camera, now
                        // and then (for all the frames between) far from it.
                        var code: u16 = g.BY_SCRIPT;
                        if (f.has_eye) {
                            const ex = r[g.DX] - f.eye[0];
                            const ey = r[g.DY] - f.eye[1];
                            const ez = r[g.DZ] - f.eye[2];
                            if (ex * ex + ey * ey + ez * ez > f.far2) code = if ((k.frames + i) % g.FAR_EVERY == 0) g.BY_SCRIPT | g.FAR else 0;
                        }
                        k.codes[i] = code;
                        continue;
                    }
                    if (flags & g.HIDDEN != 0) {
                        // Indoors or aboard: not drawn, and drawn afresh where
                        // they are when next they are.
                        if (flags & g.DRAWN != 0) r[g.FLAGS] = @floatFromInt(flags & ~g.DRAWN);
                        r[g.STRIDE] = 0.0;
                        continue;
                    }
                    if (f.has_eye) {
                        const ex = r[g.SX] - f.eye[0];
                        const ey = r[g.SY] - f.eye[1];
                        const ez = r[g.SZ] - f.eye[2];
                        if (ex * ex + ey * ey + ez * ez > c.reach2) {
                            // Too far to be seen: kept where the simulation has
                            // them, standing. (Still DRAWN: whether a guest is
                            // on the ground must not depend on the camera.)
                            r[g.DX] = r[g.SX];
                            r[g.DY] = r[g.SY];
                            r[g.DZ] = r[g.SZ];
                            r[g.DYAW] = r[g.SYAW];
                            r[g.WYAW] = r[g.SYAW];
                            r[g.PLX] = 0.0;
                            r[g.PLZ] = 0.0;
                            r[g.PUSHX] = 0.0;
                            r[g.PUSHZ] = 0.0;
                            r[g.PACE] = 0.0;
                            r[g.STRIDE] = 0.0;
                            if (flags & g.DRAWN == 0) r[g.FLAGS] = @floatFromInt(flags | g.DRAWN);
                            continue;
                        }
                    }
                    var center: ?[2]f64 = null;
                    if (flags & g.GROUP != 0) {
                        const lead = g.idOf(r[g.LEADER]);
                        const key: usize = if (lead >= 0 and @as(usize, @intCast(lead)) < c.slots) @intCast(lead) else i;
                        const n = k.sums[key * 3 + 2];
                        if (n > 1.0) center = .{ k.sums[key * 3] / n, k.sums[key * 3 + 1] / n };
                    }
                    k.codes[i] = g.draw(r, i, &k.gait, c.map, f, k.eyes, center);
                }
            }
        };
        self.frames +%= 1;
        var ctx = Ctx{ .k = self, .map = &world.get().map, .f = self.frameOf(dt, alpha, eye, far2), .reach2 = reach2, .slots = slots };
        jobs.each(&ctx, slots, Ctx.body);
        // Lanes read the leader's place. Keep them in row order after the
        // job so nobody reads a row another chunk is still writing.
        const watched = targets.items();
        for (self.codes[0..slots], 0..) |*code, i| {
            if (code.* == 0 or code.* & g.BY_SCRIPT != 0) continue;
            self.finishDraw(i, code.*, watched);
            code.* = 0;
        }
        return self.answers(.none, 0, 0);
    }
    fn finishDraw(self: *GuestKernel, i: usize, code: u16, targets: []const f32) void {
        if (code & g.CHOOSE_POSE != 0) {
            const r = self.rowAt(i);
            r[g.POSE] = g.choosePose(r, &self.crowd[i], targets);
        }
        if (code & g.ASK_PLACE != 0) g.placeGuest(self.d, self.table.slots, i, self.crowd, targets, &world.get().map);
    }
    /// Hash the park number, never the engine's instance id.
    pub fn setCrowd(self: *GuestKernel, id: i64, number: i64, style: i64) void {
        if (self.rowOf(id) == null) return;
        const person = &self.crowd[@intCast(id)];
        person.number = number;
        person.style = switch (style) {
            1 => .child,
            2 => .senior,
            3 => .camera,
            else => .adult,
        };
    }
    pub fn setOpening(self: *GuestKernel, id: i64, opening: i64) void {
        if (self.rowOf(id) == null) return;
        self.crowd[@intCast(id)].opening = opening != 0;
    }
    pub fn setMember(self: *GuestKernel, id: i64, member: i64, size: i64) void {
        if (self.rowOf(id) == null) return;
        const person = &self.crowd[@intCast(id)];
        person.member = @intCast(member);
        person.size = @intCast(size);
    }
    /// The building owns boarding order. The kernel counts people, including
    /// followers, in one pass when that order or the party size changes.
    pub fn lineOrder(self: *GuestKernel, leaders: *const gd.PackedInt32Array) void {
        var ahead: i32 = 0;
        for (leaders.items()) |id| {
            if (self.rowOf(id) == null) continue;
            const person = &self.crowd[@intCast(id)];
            person.ahead = ahead;
            ahead += @intCast(person.size);
        }
    }
    pub fn leaveLine(self: *GuestKernel, id: i64) void {
        if (self.rowOf(id) == null) return;
        self.crowd[@intCast(id)].ahead = -1;
    }
    /// How many frames `draw` has drawn (the phase of the far guests' turns).
    pub fn frameCount(self: *GuestKernel) i64 {
        return @intCast(self.frames);
    }
    /// One on a viewing deck or on its stairs, drawn a step nearer `goal`
    /// (`guests.deck`: the end of `Visitor._present_deck`).
    pub fn deckStep(self: *GuestKernel, id: i64, dt: f64, goal: *const gd.Vector3, on_way: i64, turn_to: f64, stride_k: f64) void {
        const r = self.rowOf(id) orelse return;
        g.deck(r, &self.gait, dt, goal.x, goal.y, goal.z, on_way != 0, turn_to, stride_k);
    }
    /// One guest's frame (`Visitor._present`, once the script has seen to
    /// decks, seats and play): `party_n` drawn members of their party are
    /// about (party_x, party_z) on average.
    pub fn drawOne(self: *GuestKernel, id: i64, dt: f64, alpha: f64, eye: *const gd.Vector3, far2: f64, party_x: f64, party_z: f64, party_n: i64, targets: *const gd.PackedFloat32Array) void {
        const r = self.rowOf(id) orelse return;
        const f = self.frameOf(dt, alpha, eye, far2);
        const center: ?[2]f64 = if (party_n > 1) .{ party_x, party_z } else null;
        const code = g.draw(r, @intCast(id), &self.gait, &world.get().map, f, self.eyes, center);
        self.finishDraw(@intCast(id), code, targets.items());
    }

    /// `guests.present` alone for guest `id`, simulated at (px, py, pz): for the
    /// comparison with its GDScript reference.
    pub fn present(self: *GuestKernel, id: i64, dt: f64, px: f64, py: f64, pz: f64) i64 {
        const r = self.rowOf(id) orelse return 0;
        if (self.frame.dt != dt) self.frame = g.Frame.of(dt);
        return g.present(r, &self.gait, &world.get().map, &self.frame, px, py, pz);
    }
    /// `guests.follow` alone, likewise.
    pub fn follow(self: *GuestKernel, id: i64, dt: f64, lead_x: f64, lead_z: f64, slot_x: f64, slot_z: f64, face: f64, top: f64, lead_yaw: f64) i64 {
        const r = self.rowOf(id) orelse return 0;
        return g.follow(r, &world.get().map, dt, lead_x, lead_z, slot_x, slot_z, face, top, lead_yaw);
    }

    /// Fills a buffer a body type and the blobs' for the guests in view
    /// (within `reach` of the camera and inside the planes by `margin`).
    /// Answers how many are shown.
    pub fn render(self: *GuestKernel, cam: *const gd.Vector3, reach2: f64, planes: *const gd.PackedFloat32Array, margin: f64, variants: i64) i64 {
        const nv: usize = @intCast(@max(0, @min(MAX_VARIANTS, variants)));
        const view = g.View{ .cam = .{ cam.x, cam.y, cam.z }, .reach2 = reach2, .planes = planes.items(), .margin = margin };
        const slots = self.table.slots;
        var counts: [MAX_VARIANTS]usize = @splat(0);
        var total: usize = 0;
        var at: [3]f32 = undefined;
        for (0..slots) |i| {
            if (self.live[i] == 0) continue;
            const r = self.rowAt(i);
            if (!g.shown(r, &view, &at)) continue;
            const v: usize = @intFromFloat(@max(0.0, @min(1000.0, r[g.VARIANT])));
            if (v >= nv) continue;
            counts[v] += 1;
            total += 1;
        }
        var outs: [MAX_VARIANTS][]f32 = undefined;
        for (0..MAX_VARIANTS) |v| {
            const want = if (v < nv) counts[v] * g.INSTANCE else 0;
            if (self.buffers[v].len() != want) self.buffers[v].resize(want);
            outs[v] = self.buffers[v].itemsMut();
            counts[v] = 0;
        }
        if (self.blobs.len() != total * g.BLOB) self.blobs.resize(total * g.BLOB);
        const blob_out = self.blobs.itemsMut();
        var b: usize = 0;
        for (0..slots) |i| {
            if (self.live[i] == 0) continue;
            const r = self.rowAt(i);
            if (!g.shown(r, &view, &at)) continue;
            const v: usize = @intFromFloat(@max(0.0, @min(1000.0, r[g.VARIANT])));
            if (v >= nv) continue;
            g.instance(r, at, outs[v][counts[v] * g.INSTANCE ..]);
            counts[v] += 1;
            g.blob(r, at, blob_out[b * g.BLOB ..]);
            b += 1;
        }
        return @intCast(total);
    }
    /// The buffer `render` filled for body type `variant` (20 floats a guest).
    pub fn buffer(self: *GuestKernel, variant: i64) gd.PackedFloat32Array {
        if (variant < 0 or variant >= MAX_VARIANTS) return gd.PackedFloat32Array.init();
        return self.buffers[@intCast(variant)].share();
    }
    /// The blobs' buffer `render` filled (12 floats a guest).
    pub fn blobBuffer(self: *GuestKernel) gd.PackedFloat32Array {
        return self.blobs.share();
    }

    pub fn register() void {
        const n = "GuestKernel";
        gd.registerClass(GuestKernel, n);
        gd.registerMethod(GuestKernel, n, "fields", fields);
        gd.registerMethod(GuestKernel, n, "set_gait", setGait);
        gd.registerMethod(GuestKernel, n, "add", add);
        gd.registerMethod(GuestKernel, n, "remove", remove);
        gd.registerMethod(GuestKernel, n, "count", count);
        gd.registerMethod(GuestKernel, n, "get_f", getF);
        gd.registerMethod(GuestKernel, n, "set_f", setF);
        gd.registerMethod(GuestKernel, n, "get3", get3);
        gd.registerMethod(GuestKernel, n, "set3", set3);
        gd.registerMethod(GuestKernel, n, "set_flag", setFlag);
        gd.registerMethod(GuestKernel, n, "flag", flagOf);
        gd.registerMethod(GuestKernel, n, "place", place);
        gd.registerMethod(GuestKernel, n, "set_route", setRoute);
        gd.registerMethod(GuestKernel, n, "set_route_cells", setRouteCells);
        gd.registerMethod(GuestKernel, n, "clear_route", clearRoute);
        gd.registerMethod(GuestKernel, n, "route", routeOf);
        gd.registerMethod(GuestKernel, n, "set_eye", setEye);
        gd.registerMethod(GuestKernel, n, "clear_eye", clearEye);
        gd.registerMethod(GuestKernel, n, "clear_eyes", clearEyes);
        gd.registerMethod(GuestKernel, n, "set_points", setPoints);
        gd.registerMethod(GuestKernel, n, "near", near);
        gd.registerMethod(GuestKernel, n, "observe", observe);
        gd.registerMethod(GuestKernel, n, "count_flags", countFlags);
        gd.registerMethod(GuestKernel, n, "deck_step", deckStep);
        gd.registerMethod(GuestKernel, n, "frame_count", frameCount);
        gd.registerMethod(GuestKernel, n, "needs", needs);
        gd.registerMethod(GuestKernel, n, "needs_one", needsOne);
        gd.registerMethod(GuestKernel, n, "set_traffic", setTraffic);
        gd.registerMethod(GuestKernel, n, "step", step);
        gd.registerMethod(GuestKernel, n, "step_one", stepOne);
        gd.registerMethod(GuestKernel, n, "walk_one", walkOne);
        gd.registerMethod(GuestKernel, n, "follow_one", followOne);
        gd.registerMethod(GuestKernel, n, "stand_by_one", standByOne);
        gd.registerMethod(GuestKernel, n, "index", index);
        gd.registerMethod(GuestKernel, n, "cell_count", cellCount);
        gd.registerMethod(GuestKernel, n, "cell_ids", cellIds);
        gd.registerMethod(GuestKernel, n, "blocks", blocks);
        gd.registerMethod(GuestKernel, n, "draw", draw);
        gd.registerMethod(GuestKernel, n, "set_crowd", setCrowd);
        gd.registerMethod(GuestKernel, n, "set_opening", setOpening);
        gd.registerMethod(GuestKernel, n, "set_member", setMember);
        gd.registerMethod(GuestKernel, n, "line_order", lineOrder);
        gd.registerMethod(GuestKernel, n, "leave_line", leaveLine);
        gd.registerMethod(GuestKernel, n, "draw_one", drawOne);
        gd.registerMethod(GuestKernel, n, "present", present);
        gd.registerMethod(GuestKernel, n, "follow", follow);
        gd.registerMethod(GuestKernel, n, "render", render);
        gd.registerMethod(GuestKernel, n, "buffer", buffer);
        gd.registerMethod(GuestKernel, n, "blob_buffer", blobBuffer);
    }
};
