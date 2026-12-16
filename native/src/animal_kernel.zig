//! AnimalKernel: what the script calls to keep and step the animals' rows
//! (animals.zig, part of the one World). The object holds nothing of the
//! park's but the arrays it hands back; every park's animals are the
//! World's. Used through `Animals` (scripts/entities/animals.gd).
//!
//! This file is where the engine is touched: an animal is still a node the
//! rest of the game reads (`position`), so after a tick the places that
//! changed are handed to the nodes, and before one the nodes that other code
//! moved are taken in.
const std = @import("std");
const gd = @import("gdext.zig");
const world = @import("world.zig");
const sp = @import("spatial.zig");
const an = @import("animals.zig");
const List = sp.List;
const Ground = an.Ground;
const map_zig = @import("map.zig");

/// The engine's methods the mirror uses, looked up once (main thread only).
const Engine = struct {
    var ready = false;
    var ptrcall: gd.c.GDExtensionInterfaceObjectMethodBindPtrcall = null;
    var from_id: gd.c.GDExtensionInterfaceObjectGetInstanceFromId = null;
    var get_position: gd.c.GDExtensionMethodBindPtr = null;
    var set_position: gd.c.GDExtensionMethodBindPtr = null;
    var queued: gd.c.GDExtensionMethodBindPtr = null;

    fn load() void {
        if (ready) return;
        ptrcall = gd.proc(gd.c.GDExtensionInterfaceObjectMethodBindPtrcall, "object_method_bind_ptrcall");
        from_id = gd.proc(gd.c.GDExtensionInterfaceObjectGetInstanceFromId, "object_get_instance_from_id");
        get_position = gd.methodBind("Node3D", "get_position", 3360562783);
        set_position = gd.methodBind("Node3D", "set_position", 3460891852);
        queued = gd.methodBind("Object", "is_queued_for_deletion", 36873697);
        ready = true;
    }
    /// Whether the object is to be freed at the end of the frame.
    inline fn leaving(obj: gd.c.GDExtensionObjectPtr) bool {
        var b: u8 = 0;
        ptrcall.?(queued, obj, null, &b);
        return b != 0;
    }
    inline fn place(obj: gd.c.GDExtensionObjectPtr) gd.Vector3 {
        var v: gd.Vector3 = .{};
        ptrcall.?(get_position, obj, null, &v);
        return v;
    }
    inline fn move(obj: gd.c.GDExtensionObjectPtr, v: *const gd.Vector3) void {
        const args = [_]gd.c.GDExtensionConstTypePtr{v};
        ptrcall.?(set_position, obj, &args, null);
    }
};

inline fn bits32(v: f64) u32 {
    return @intFromFloat(@max(0.0, v));
}
inline fn the() *an.Animals {
    return &world.get().animals;
}
inline fn inf3() gd.Vector3 {
    const inf = std.math.inf(f32);
    return .{ .x = inf, .y = inf, .z = inf };
}

pub const AnimalKernel = struct {
    pub const VERSION: i64 = 17;

    recs: gd.PackedFloat64Array,
    plans: gd.PackedInt32Array,
    found: gd.PackedInt32Array,
    events: gd.PackedInt32Array,
    due: gd.PackedFloat32Array,
    posed: gd.PackedFloat32Array,
    eaten: gd.PackedFloat32Array,
    buffers: [sp.KINDS]gd.PackedFloat32Array,
    shown_n: [sp.KINDS]usize,
    grass: gd.PackedByteArray,
    scratch: List(i32),

    pub fn init(self: *AnimalKernel) void {
        self.recs = gd.PackedFloat64Array.init();
        self.plans = gd.PackedInt32Array.init();
        self.found = gd.PackedInt32Array.init();
        self.events = gd.PackedInt32Array.init();
        self.due = gd.PackedFloat32Array.init();
        self.posed = gd.PackedFloat32Array.init();
        self.eaten = gd.PackedFloat32Array.init();
        for (&self.buffers) |*b| b.* = gd.PackedFloat32Array.init();
        self.shown_n = @splat(0);
        self.grass = gd.PackedByteArray.init();
        self.scratch = .{};
    }
    pub fn deinit(self: *AnimalKernel) void {
        self.recs.deinit();
        self.plans.deinit();
        self.found.deinit();
        self.events.deinit();
        self.due.deinit();
        self.posed.deinit();
        self.eaten.deinit();
        for (&self.buffers) |*b| b.deinit();
        self.grass.deinit();
        self.scratch.deinit();
    }

    // --- What the script checks its constants against ---

    /// Names the script must share with the library: 0 a goat's or pig's
    /// fields, 1 a dinosaur's, 2 livestock flags, 3 livestock states, 4 a
    /// record's fields, 5 a record's flags, 6 action answers, 7 the tuning's
    /// names, 8 a livestock kind's, 9 the index's bits.
    pub fn names(_: *AnimalKernel, what: i64) gd.PackedByteArray {
        return gd.bytes(switch (what) {
            0 => comptime an.fieldNames(an.Stock, "S_"),
            1 => comptime an.fieldNames(an.Dino, "D_"),
            2 => comptime an.pairs(an.SF),
            3 => comptime an.pairs(an.ST),
            4 => comptime @import("rows.zig").names(an.Rec),
            5 => comptime an.pairs(an.RF),
            6 => comptime an.pairs(an.ACT),
            7 => comptime an.fieldNames(an.Tune, ""),
            8 => comptime an.fieldNames(an.StockKind, ""),
            9 => comptime an.pairs(sp.Bits),
            10 => comptime an.pairs(an.DF),
            11 => comptime an.pairs(an.GO),
            12 => comptime an.pairs(an.DS),
            13 => comptime an.pairs(an.DE),
            else => "",
        });
    }
    pub fn setTune(_: *AnimalKernel, i: i64, v: f64) void {
        if (i < 0 or i >= an.TUNE_N) return;
        const p: [*]f64 = @ptrCast(&the().tune);
        p[@intCast(i)] = v;
    }
    pub fn setKind(_: *AnimalKernel, kind: i64, i: i64, v: f64) void {
        if (kind < 0 or kind >= sp.KINDS or i < 0 or i >= an.KIND_N) return;
        const p: [*]f64 = @ptrCast(&the().kinds[@intCast(kind)]);
        p[@intCast(i)] = v;
    }

    /// Goes up when the world's animals are made anew (a new park): the rows
    /// the script knew and the tuning it handed over are gone.
    pub fn epoch(_: *AnimalKernel) i64 {
        _ = the();
        return @intCast(an.epoch);
    }

    // --- The moment ---

    /// The moment: dark or not, a nature reserve or not, the grass clock, and
    /// the owner on foot (`player_on`) at (x, z).
    pub fn setEnv(_: *AnimalKernel, dark: i64, reserve: i64, grass_clock: f64, player_on: i64, player_x: f64, player_z: f64) void {
        const a = the();
        a.env = .{ .dark = dark != 0, .reserve = reserve != 0, .player_on = player_on != 0, .player_x = player_x, .player_z = player_z };
        a.grass().clock = grass_clock;
    }
    /// The moving vehicles: x and z of each.
    pub fn setVehicles(_: *AnimalKernel, at: *const gd.PackedFloat32Array) void {
        const a = the();
        a.vehicles.clear();
        const v = at.items();
        var i: usize = 0;
        while (i + 1 < v.len) : (i += 2) a.vehicles.push(.{ .x = v[i], .z = v[i + 1] });
    }
    /// Every row let go and the grass grown back: a new park.
    pub fn clear(_: *AnimalKernel) void {
        the().clearRows();
    }

    // --- Rows ---

    pub fn stockAdd(_: *AnimalKernel, owner: i64) i64 {
        return the().stockAdd(@bitCast(owner));
    }
    pub fn stockRemove(_: *AnimalKernel, row: i64, owner: i64) void {
        the().stockRemove(row, @bitCast(owner));
    }
    pub fn dinoAdd(_: *AnimalKernel, owner: i64) i64 {
        return the().dinoAdd(@bitCast(owner));
    }
    pub fn dinoRemove(_: *AnimalKernel, row: i64, owner: i64) void {
        the().dinoRemove(row, @bitCast(owner));
    }
    /// Living rows: goats and pigs (0) or dinosaurs (1), those let go this tick not counted.
    pub fn count(_: *AnimalKernel, table: i64) i64 {
        const a = the();
        if (table == 0) return @intCast(a.stock.used - a.stock_freed.len);
        return @intCast(a.dinos.used - a.dino_freed.len);
    }

    pub fn sget(_: *AnimalKernel, row: i64, field: i64) f64 {
        const r = the().stockAt(row) orelse return 0.0;
        if (field < 0 or field >= an.STOCK_W) return 0.0;
        return @as([*]const f64, @ptrCast(r))[@intCast(field)];
    }
    pub fn sset(_: *AnimalKernel, row: i64, field: i64, v: f64) void {
        const r = the().stockAt(row) orelse return;
        if (field < 0 or field >= an.STOCK_W) return;
        @as([*]f64, @ptrCast(r))[@intCast(field)] = v;
    }
    pub fn sflag(_: *AnimalKernel, row: i64, bit: i64) i64 {
        const r = the().stockAt(row) orelse return 0;
        return @intFromBool(r.has(@intCast(bit)));
    }
    pub fn sput(_: *AnimalKernel, row: i64, bit: i64, on: i64) void {
        const r = the().stockAt(row) orelse return;
        r.put(@intCast(bit), on != 0);
    }
    /// Two fields from `field` on as (x, 0, z), or all infinite while flag `bit` is not set.
    pub fn spair(_: *AnimalKernel, row: i64, field: i64, bit: i64) gd.Vector3 {
        const r = the().stockAt(row) orelse return inf3();
        if (field < 0 or field + 1 >= an.STOCK_W or !r.has(@intCast(bit))) return inf3();
        const p: [*]const f64 = @ptrCast(r);
        return .{ .x = @floatCast(p[@intCast(field)]), .y = 0.0, .z = @floatCast(p[@intCast(field + 1)]) };
    }
    /// Sets two fields from `field` on and flag `bit`, or with `on` 0 clears the flag.
    pub fn spairSet(_: *AnimalKernel, row: i64, field: i64, bit: i64, x: f64, z: f64, on: i64) void {
        const r = the().stockAt(row) orelse return;
        if (field < 0 or field + 1 >= an.STOCK_W) return;
        r.put(@intCast(bit), on != 0);
        if (on == 0) return;
        const p: [*]f64 = @ptrCast(r);
        p[@intCast(field)] = x;
        p[@intCast(field + 1)] = z;
    }
    /// Puts the animal at a place at once (no easing from where it was). The
    /// script sets the node itself.
    pub fn stockPlace(_: *AnimalKernel, row: i64, x: f64, y: f64, z: f64) void {
        const a = the();
        const r = a.stockAt(row) orelse return;
        r.x = x;
        r.y = y;
        r.z = z;
        r.px = x;
        r.py = y;
        r.pz = z;
        a.stock_sent.items[@intCast(row)] = .{ @floatCast(x), @floatCast(y), @floatCast(z) };
    }

    pub fn watchGet(_: *AnimalKernel, row: i64, which: i64) f64 {
        const watch = the().watchAt(row) orelse return 0.0;
        if (which < 0 or which >= watch.total.len) return 0.0;
        return watch.total[@intCast(which)];
    }
    pub fn watchSet(_: *AnimalKernel, row: i64, which: i64, v: f64) void {
        const watch = the().watchAt(row) orelse return;
        if (which >= 0 and which < watch.total.len) watch.total[@intCast(which)] = v;
    }
    pub fn hiddenCells(_: *AnimalKernel, row: i64) gd.PackedInt32Array {
        var out = gd.PackedInt32Array.init();
        const watch = the().watchAt(row) orelse return out;
        if (watch.used == 0) return out;
        out.resize(watch.used * 2);
        const cells = out.itemsMut();
        for (watch.cells[0..watch.used], 0..) |c, i| {
            cells[2 * i] = @intCast(c.x);
            cells[2 * i + 1] = @intCast(c.z);
        }
        return out;
    }
    pub fn setHiddenCells(_: *AnimalKernel, row: i64, pairs: *const gd.PackedInt32Array) void {
        const watch = the().watchAt(row) orelse return;
        const cells = pairs.items();
        watch.used = 0;
        for (0..cells.len / 2) |i| watch.note(.{ .x = cells[i * 2], .z = cells[i * 2 + 1] });
    }

    /// A thought can run after the park moved the animal, or while its
    /// node is eased between ticks. Read exactly the position a script sees.
    pub fn guestViewPosition(id: u64) ?gd.Vector3 {
        Engine.load();
        return Engine.place(Engine.from_id.?(id) orelse return null);
    }

    pub fn dget(_: *AnimalKernel, row: i64, field: i64) f64 {
        const r = the().dinoAt(row) orelse return 0.0;
        if (field < 0 or field >= an.DINO_W) return 0.0;
        return @as([*]const f64, @ptrCast(r))[@intCast(field)];
    }
    pub fn dset(_: *AnimalKernel, row: i64, field: i64, v: f64) void {
        const r = the().dinoAt(row) orelse return;
        if (field < 0 or field >= an.DINO_W) return;
        @as([*]f64, @ptrCast(r))[@intCast(field)] = v;
    }
    /// Sets or clears bits of a dinosaur's field of flags (`D_FLAGS`, `D_DFLAGS`).
    pub fn dput(_: *AnimalKernel, row: i64, field: i64, bit: i64, on: i64) void {
        const r = the().dinoAt(row) orelse return;
        if (field < 0 or field >= an.DINO_W) return;
        const p = &@as([*]f64, @ptrCast(r))[@intCast(field)];
        const f: u32 = @intFromFloat(@max(0.0, p.*));
        const m: u32 = @intCast(bit & 0xFFFFFF);
        p.* = @floatFromInt(if (on != 0) f | m else f & ~m);
    }
    /// What a dinosaur is after: the row of a goat or pig (-1: none), or the
    /// row of a dinosaur (-1: none), which it does not shy from.
    pub fn dinoTarget(_: *AnimalKernel, row: i64, stock_row: i64, dino_row: i64) void {
        const r = the().dinoAt(row) orelse return;
        r.target = @floatFromInt(stock_row);
        r.skip = @floatFromInt(dino_row);
        const f: u32 = @intFromFloat(@max(0.0, r.flags));
        r.flags = @floatFromInt(if (stock_row >= 0) f | sp.AFTER_STOCK else f & ~sp.AFTER_STOCK);
    }

    /// animals.zig `dinoNeeds`: every dinosaur's needs and timers for a
    /// tick. Answers (row, what) pairs: 1 its model wants sizing, 2 its
    /// health or its days have run out.
    pub fn dinoNeeds(self: *AnimalKernel, dt: f64) gd.PackedInt32Array {
        const a = the();
        a.dinoNeeds(dt);
        return self.eventsOut();
    }
    /// One dinosaur's needs, as `dino_needs` does for all (a test stepping
    /// it by hand): 0, 1 or 2.
    pub fn dinoNeedsRow(_: *AnimalKernel, row: i64, dt: f64) i64 {
        const r = the().dinoAt(row) orelse return 0;
        return the().needsOne(r, dt);
    }
    /// animals.zig `dinoDue`: (row, game time) pairs of the dinosaurs whose
    /// script steps them this tick. The camera is not read. A park steps
    /// every living dinosaur; a reserve steps one every third tick unless
    /// it is busy.
    pub fn dinoDue(self: *AnimalKernel, dt: f64, tick: i64, eye: *const gd.Vector3, fwd: *const gd.Vector3, far: f64, cam: i64) gd.PackedFloat32Array {
        const a = the();
        a.dinoDue(dt, @bitCast(tick), .{ eye.x, eye.y, eye.z }, .{ fwd.x, fwd.y, fwd.z }, far, cam != 0);
        if (self.due.len() != a.d_due.len) self.due.resize(a.d_due.len);
        if (a.d_due.len > 0) @memcpy(self.due.itemsMut(), a.d_due.slice());
        return self.due.share();
    }
    /// The way a dinosaur walks from here: `n` waypoints left, the first
    /// two of them (x, z), and how it goes (`GO_...`).
    pub fn dinoGo(_: *AnimalKernel, row: i64, n: i64, w0x: f64, w0z: f64, w1x: f64, w1z: f64, go: i64) void {
        const r = the().dinoAt(row) orelse return;
        the().dinoGo(r, @floatFromInt(n), w0x, w0z, w1x, w1z, @floatFromInt(go));
    }
    /// It is on its feet with nowhere to go (it may still step clear of another).
    pub fn dinoStand(_: *AnimalKernel, row: i64) void {
        const r = the().dinoAt(row) orelse return;
        the().dinoGo(r, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0);
    }
    /// Whether the walker is making room for a turn or taking the
    /// checked step after it. Replanning from a temporary retreat
    /// would put the very step it is backing away from first again.
    pub fn dinoTurning(_: *AnimalKernel, row: i64) i64 {
        const a = the();
        _ = a.dinoAt(row) orelse return 0;
        return @intFromBool(a.footwork.items[@intCast(row)].active());
    }
    /// animals.zig `dinoMove`: the places their scripts gave the nodes this
    /// tick are taken in, every dinosaur on its feet walks, and the nodes
    /// that moved are placed. Answers (row, what) pairs: the low two bits
    /// waypoints reached, 16 the way was blocked.
    pub fn dinoMove(self: *AnimalKernel, dt: f64) gd.PackedInt32Array {
        const a = the();
        Engine.load();
        var i: usize = 0;
        while (i < a.dinos.slots) : (i += 1) {
            if (a.d_live[i] != 0) dinoPull(a, i, false);
        }
        a.dinoMove(dt);
        i = 0;
        while (i < a.dinos.slots) : (i += 1) {
            if (a.d_live[i] != 0) dinoPush(a, i);
        }
        return self.eventsOut();
    }
    /// The same rectangles as the walker, at the exact size requested.
    /// A growing animal's row is only resized when its model catches up.
    pub fn dinoBodyShapes(_: *AnimalKernel, dimensions: *const gd.PackedFloat64Array, neck: f64, tail: f64) gd.PackedFloat64Array {
        var out = gd.PackedFloat64Array.init();
        const b = dimensions.items();
        if (b.len != 9) return out;
        var d = std.mem.zeroes(an.Dino);
        const first = @offsetOf(an.Dino, "trunk_front");
        const end = @offsetOf(an.Dino, "neck_bend");
        comptime std.debug.assert(end - first == 9 * @sizeOf(f64));
        @memcpy(std.mem.asBytes(&d)[first..end], std.mem.sliceAsBytes(b));
        d.neck_bend = neck;
        d.tail_bend = tail;
        var shapes: [3]map_zig.Shape = undefined;
        const body = an.Animals.bodyOf(&d, &shapes);
        out.resize(body.len * map_zig.SHAPE_WIDTH);
        @memcpy(std.mem.sliceAsBytes(out.itemsMut()), std.mem.sliceAsBytes(body));
        return out;
    }

    /// Dinosaur.body_move: from (x, z) by (dx, dz), turning to `heading`, as
    /// far as its body clears the fences (animals.zig `bodyTo`, its neck and
    /// tail bending as they do in its walk), for what moves it outside its
    /// walk (wading, swimming, a lunge, a nudge, facing something). Its row
    /// takes the place, heading and bends; the answer is the share of the
    /// move made, for its node.
    pub fn dinoBodyMove(_: *AnimalKernel, row: i64, x: f64, z: f64, dx: f64, dz: f64, heading: f64) f64 {
        const a = the();
        const r = a.dinoAt(row) orelse return 1.0;
        const g = Ground.now();
        r.x = x;
        r.z = z;
        var shapes: [3]map_zig.Shape = undefined;
        const body = an.Animals.bodyOf(r, &shapes);
        var fences: map_zig.Fences = .{};
        an.Animals.fencesNear(g, r, body, @sqrt(dx * dx + dz * dz) + 0.5, &fences);
        r.fence_seen = 1.0 + @as(f64, @floatFromInt(fences.n));
        return an.Animals.bodyTo(g, r, body, &fences, x + dx, z + dz, heading);
    }
    /// One dinosaur's walking for `dt` (a test stepping it by hand): what
    /// `dino_move` answers for a row.
    pub fn dinoMoveRow(_: *AnimalKernel, row: i64, dt: f64) i64 {
        const a = the();
        const r = a.dinoAt(row) orelse return 0;
        Engine.load();
        const i: usize = @intCast(row);
        dinoPull(a, i, true);
        if (r.lease <= 0.0) return 0;
        r.lease = 0.0;
        const what = a.walkOne(r, i, dt, Ground.now());
        dinoPush(a, i);
        r.px = r.x;
        r.py = r.y;
        r.pz = r.z;
        r.pheading = r.heading;
        return what;
    }
    fn eventsOut(self: *AnimalKernel) gd.PackedInt32Array {
        const a = the();
        if (self.events.len() != a.d_events.len) self.events.resize(a.d_events.len);
        if (a.d_events.len > 0) @memcpy(self.events.itemsMut(), a.d_events.slice());
        return self.events.share();
    }
    /// Takes in a dinosaur's node where other code has put it since the
    /// library last placed it. Further than a few meters, or with `snap`, it
    /// was set down there: nothing is drawn across that.
    fn dinoPull(a: *an.Animals, i: usize, snap: bool) void {
        const id = a.dino_ids.items[i];
        if (id == 0) return;
        const obj = Engine.from_id.?(id) orelse return;
        const v = Engine.place(obj);
        const sent = &a.dino_sent.items[i];
        if (v.x == sent[0] and v.y == sent[1] and v.z == sent[2]) return;
        const r = a.dinoRow(i);
        const dx = @as(f64, v.x) - r.x;
        const dy = @as(f64, v.y) - r.y;
        const dz = @as(f64, v.z) - r.z;
        r.x = v.x;
        r.y = v.y;
        r.z = v.z;
        if (snap or dx * dx + dy * dy + dz * dz > 36.0) {
            r.px = r.x;
            r.py = r.y;
            r.pz = r.z;
            r.pheading = r.heading;
        }
        r.away = 0.0;
        sent.* = .{ v.x, v.y, v.z };
    }
    /// Places a dinosaur's node where its row has it, if it is not there.
    fn dinoPush(a: *an.Animals, i: usize) void {
        const id = a.dino_ids.items[i];
        if (id == 0) return;
        const r = a.dinoRow(i);
        const v: gd.Vector3 = .{ .x = @floatCast(r.x), .y = @floatCast(r.y), .z = @floatCast(r.z) };
        const sent = &a.dino_sent.items[i];
        if (v.x == sent[0] and v.y == sent[1] and v.z == sent[2]) return;
        const obj = Engine.from_id.?(id) orelse return;
        Engine.move(obj, &v);
        sent.* = .{ v.x, v.y, v.z };
        r.away = 0.0;
    }
    /// Before a tick: every dinosaur drawn between two places stands where
    /// the simulation has it again.
    pub fn restore(_: *AnimalKernel) void {
        const a = the();
        Engine.load();
        var i: usize = 0;
        while (i < a.dinos.slots) : (i += 1) {
            if (a.d_live[i] == 0) continue;
            if (a.dinoRow(i).away == 0.0) continue;
            dinoBack(a, i);
        }
    }
    fn dinoBack(a: *an.Animals, i: usize) void {
        const r = a.dinoRow(i);
        r.away = 0.0;
        const id = a.dino_ids.items[i];
        if (id == 0) return;
        const obj = Engine.from_id.?(id) orelse return;
        const v = Engine.place(obj);
        const sent = &a.dino_sent.items[i];
        // Moved since it was drawn: that is where it is (taken in at the tick's start).
        if (v.x != sent[0] or v.y != sent[1] or v.z != sent[2]) return;
        dinoPush(a, i);
    }
    /// animals.zig `dinoDraw`, and each dinosaur in view placed where it is
    /// drawn. Answers seven numbers for each in view or due a pose: its
    /// row, how closely it is watched (0 to 3), the time to pose it by, the
    /// way it faces, and where it is drawn.
    pub fn dinoDraw(self: *AnimalKernel, eye: *const gd.Vector3, fwd: *const gd.Vector3, far: f64, cam: i64, alpha: f64, frame: i64, dt: f64) gd.PackedFloat32Array {
        const a = the();
        Engine.load();
        a.dinoDraw(.{ eye.x, eye.y, eye.z }, .{ fwd.x, fwd.y, fwd.z }, far, cam != 0, alpha, @bitCast(frame), dt);
        const out = a.d_shown.slice();
        var o: usize = 0;
        while (o + 6 < out.len) : (o += 7) {
            const i: usize = @intFromFloat(out[o]);
            const r = a.dinoRow(i);
            if (bits32(r.flags) & sp.CARRIED != 0) continue;
            const id = a.dino_ids.items[i];
            if (id == 0) continue;
            const sent = &a.dino_sent.items[i];
            const q: gd.Vector3 = .{ .x = out[o + 4], .y = out[o + 5], .z = out[o + 6] };
            if (q.x == sent[0] and q.y == sent[1] and q.z == sent[2]) continue;
            const obj = Engine.from_id.?(id) orelse continue;
            // Moved by other code since it was last placed: left where it was put.
            const v = Engine.place(obj);
            if (v.x != sent[0] or v.y != sent[1] or v.z != sent[2]) continue;
            Engine.move(obj, &q);
            sent.* = .{ q.x, q.y, q.z };
            r.away = 1.0;
        }
        if (self.posed.len() != out.len) self.posed.resize(out.len);
        if (out.len > 0) @memcpy(self.posed.itemsMut(), out);
        return self.posed.share();
    }

    // --- The tick ---

    /// Before anything steps: the goats and pigs that other code moved are
    /// taken in from their nodes, those whose objects are being freed are
    /// counted out, the rows let go are freed and the index is built anew.
    pub fn beginTick(_: *AnimalKernel) void {
        takeIn(true);
        the().buildIndex();
    }
    /// The first half of `begin_tick` alone: places set by hand show while
    /// the game stands still.
    pub fn pull(_: *AnimalKernel) void {
        takeIn(false);
    }
    /// With `capture`, where each goat and pig stands and faces now is kept as
    /// where it was when the tick began: it is drawn between that and where
    /// the tick leaves it.
    fn takeIn(capture: bool) void {
        const a = the();
        Engine.load();
        var i: usize = 0;
        while (i < a.dinos.slots) : (i += 1) {
            if (a.d_live[i] == 0) continue;
            const r = a.dinoRow(i);
            const id = a.dino_ids.items[i];
            if (id == 0) continue;
            const obj = Engine.from_id.?(id);
            if (obj == null or Engine.leaving(obj)) {
                a.dinoOut(i);
                continue;
            }
            // Drawn between two places: back where it stands. Then, where
            // other code has put it since.
            if (capture and r.away != 0.0) dinoBack(a, i);
            if (capture) {
                r.px = r.x;
                r.py = r.y;
                r.pz = r.z;
                r.pheading = r.heading;
            }
            dinoPull(a, i, !capture);
        }
        i = 0;
        while (i < a.stock.slots) : (i += 1) {
            if (a.s_live[i] == 0) continue;
            const r = a.stockRow(i);
            if (capture) {
                r.px = r.x;
                r.py = r.y;
                r.pz = r.z;
                r.pheading = r.heading;
            }
            const id = a.stock_ids.items[i];
            if (id == 0) continue;
            const obj = Engine.from_id.?(id);
            if (obj == null or Engine.leaving(obj)) {
                a.stockOut(i);
                continue;
            }
            const v = Engine.place(obj);
            const sent = &a.stock_sent.items[i];
            if (v.x == sent[0] and v.y == sent[1] and v.z == sent[2]) continue;
            r.x = v.x;
            r.y = v.y;
            r.z = v.z;
            r.px = v.x;
            r.py = v.y;
            r.pz = v.z;
            sent.* = .{ v.x, v.y, v.z };
        }
    }
    /// The index built anew from the rows as they stand.
    pub fn buildIndex(_: *AnimalKernel) void {
        the().buildIndex();
    }

    /// animals.zig `stockSense`: the records of those due a decision (`Rec`).
    pub fn stockSense(self: *AnimalKernel, dt: f64) gd.PackedFloat64Array {
        const a = the();
        a.stockSense(dt);
        if (self.recs.len() != a.recs.len) self.recs.resize(a.recs.len);
        if (a.recs.len > 0) @memcpy(self.recs.itemsMut(), a.recs.slice());
        return self.recs.share();
    }
    /// animals.zig `stockMove`, then the places that changed handed to the
    /// nodes. Answers (row, what) pairs: 1 plan the way round, 2 it gave up.
    pub fn stockMove(self: *AnimalKernel, dt: f64) gd.PackedInt32Array {
        const a = the();
        a.stockMove(dt);
        Engine.load();
        var i: usize = 0;
        while (i < a.stock.slots) : (i += 1) {
            if (a.s_live[i] == 0) continue;
            const id = a.stock_ids.items[i];
            if (id == 0) continue;
            const r = a.stockRow(i);
            const v: gd.Vector3 = .{ .x = @floatCast(r.x), .y = @floatCast(r.y), .z = @floatCast(r.z) };
            const sent = &a.stock_sent.items[i];
            if (v.x == sent[0] and v.y == sent[1] and v.z == sent[2]) continue;
            const obj = Engine.from_id.?(id) orelse continue;
            Engine.move(obj, &v);
            sent.* = .{ v.x, v.y, v.z };
        }
        if (self.plans.len() != a.plans.len) self.plans.resize(a.plans.len);
        if (a.plans.len > 0) @memcpy(self.plans.itemsMut(), a.plans.slice());
        return self.plans.share();
    }

    /// One animal's look about, as `stock_sense` does for all (a test
    /// stepping it by hand). With `force` it decides now, `dt` being the time
    /// since its last decision. Its record, or nothing.
    pub fn stockSenseRow(self: *AnimalKernel, row: i64, dt: f64, force: i64) gd.PackedFloat64Array {
        const a = the();
        var n: usize = 0;
        if (a.stockAt(row)) |r| {
            if (a.stockSenseRow(@intCast(row), r, dt, force != 0)) n = a.recs.len;
        }
        if (self.recs.len() != n) self.recs.resize(n);
        if (n > 0) @memcpy(self.recs.itemsMut(), a.recs.slice());
        return self.recs.share();
    }
    /// One animal's walking, as `stock_move` does for all: 0, or what the
    /// script must do for it (1 plan the way round, 2 it gave up).
    pub fn stockMoveRow(_: *AnimalKernel, row: i64, dt: f64) i64 {
        const a = the();
        const r = a.stockAt(row) orelse return 0;
        const what = a.stockMoveRow(@intCast(row), r, dt);
        Engine.load();
        const i: usize = @intCast(row);
        const id = a.stock_ids.items[i];
        const v: gd.Vector3 = .{ .x = @floatCast(r.x), .y = @floatCast(r.y), .z = @floatCast(r.z) };
        const sent = &a.stock_sent.items[i];
        if (id != 0 and (v.x != sent[0] or v.y != sent[1] or v.z != sent[2])) {
            if (Engine.from_id.?(id)) |obj| {
                Engine.move(obj, &v);
                sent.* = .{ v.x, v.y, v.z };
            }
        }
        return what;
    }

    // --- What a goat or a pig asks at a decision ---

    /// animals.zig `headFor`: 0 nowhere it can go, 1 on its way, 2 on its way
    /// and the script must plan the way round (`stock_route`).
    pub fn stockHeadFor(_: *AnimalKernel, row: i64, x: f64, z: f64, trot: i64) i64 {
        const a = the();
        const r = a.stockAt(row) orelse return 0;
        return a.headFor(@intCast(row), r, x, z, trot != 0);
    }
    /// The way round to its goal: the path finder's cell indices from the
    /// cell it stands in. 0, and the goal given up, if there is no way.
    pub fn stockRoute(_: *AnimalKernel, row: i64, ids: *const gd.PackedInt64Array) i64 {
        const a = the();
        const r = a.stockAt(row) orelse return 0;
        return @intFromBool(a.setRoute(@intCast(row), r, ids.items()));
    }
    /// No goal and no route.
    pub fn stockStop(_: *AnimalKernel, row: i64) void {
        const a = the();
        const r = a.stockAt(row) orelse return;
        a.giveUp(@intCast(row), r);
    }
    /// Running for its life: the state, no goal, head up.
    pub fn stockFlee(_: *AnimalKernel, row: i64) void {
        const a = the();
        const r = a.stockAt(row) orelse return;
        r.state = an.ST.ST_FLEE;
        a.giveUp(@intCast(row), r);
        r.put(an.SF.SF_HEAD_DOWN, false);
    }
    /// Dead where it stands: the flag, no health, speed or goal.
    pub fn stockDie(_: *AnimalKernel, row: i64) void {
        const a = the();
        const r = a.stockAt(row) orelse return;
        r.put(an.SF.SF_DEAD, true);
        r.health = 0.0;
        r.speed = 0.0;
        r.put(an.SF.SF_HEAD_DOWN, false);
        a.giveUp(@intCast(row), r);
    }
    /// A fright at (x, z) for `time` game-seconds, `hops` animals from the one that saw it.
    pub fn stockAlarm(_: *AnimalKernel, row: i64, x: f64, z: f64, time: f64, hops: i64) void {
        const r = the().stockAt(row) orelse return;
        r.threat_x = x;
        r.threat_z = z;
        r.put(an.SF.SF_THREAT, true);
        r.scare_t = time;
        r.hops = @floatFromInt(hops);
    }
    /// Stock.scare: at least `time` of fright, from (x, z).
    pub fn stockScare(_: *AnimalKernel, row: i64, x: f64, z: f64, time: f64) void {
        const r = the().stockAt(row) orelse return;
        r.threat_x = x;
        r.threat_z = z;
        r.put(an.SF.SF_THREAT, true);
        r.scare_t = @max(r.scare_t, time);
        r.hops = 0.0;
    }
    /// Livestock.scare: every living animal within `r` of a point runs from it.
    pub fn stockScareNear(_: *AnimalKernel, at: *const gd.Vector3, r: f64, time: f64) void {
        the().scareNear(at.x, at.y, at.z, r, time);
    }
    /// What it is doing (`ST`), and its head: 1 down, 0 up, -1 as it is.
    pub fn stockPose(_: *AnimalKernel, row: i64, state: i64, head: i64) void {
        const r = the().stockAt(row) orelse return;
        r.state = @floatFromInt(state);
        if (head >= 0) r.put(an.SF.SF_HEAD_DOWN, head != 0);
    }
    pub fn stockKeepClear(_: *AnimalKernel, row: i64) i64 {
        const a = the();
        const r = a.stockAt(row) orelse return 0;
        return a.keepClear(@intCast(row), r);
    }
    pub fn stockMakeRoom(_: *AnimalKernel, row: i64) i64 {
        const a = the();
        const r = a.stockAt(row) orelse return 0;
        return a.makeRoom(@intCast(row), r);
    }
    pub fn stockRejoin(_: *AnimalKernel, row: i64, reach: f64) i64 {
        const a = the();
        const r = a.stockAt(row) orelse return 0;
        return a.rejoin(@intCast(row), r, reach);
    }
    /// animals.zig `eat`: its hunger afterward, plus 2 if there was nothing here.
    pub fn stockEat(_: *AnimalKernel, row: i64, days: f64) f64 {
        const a = the();
        const r = a.stockAt(row) orelse return 0.0;
        return a.eat(r, days);
    }
    /// Drinking where it stands for `dt` game-seconds: the state, head down,
    /// and its thirst afterward.
    pub fn stockDrink(_: *AnimalKernel, row: i64, dt: f64) f64 {
        const a = the();
        const r = a.stockAt(row) orelse return 0.0;
        r.state = an.ST.ST_DRINK;
        r.put(an.SF.SF_HEAD_DOWN, true);
        r.thirst = @max(0.0, r.thirst - dt / a.tune.Stock_DRINK_TIME);
        return r.thirst;
    }
    /// Whether it may stand at (x, z).
    pub fn stockOk(_: *AnimalKernel, row: i64, x: f64, z: f64) i64 {
        const a = the();
        const r = a.stockAt(row) orelse return 0;
        return @intFromBool(a.ok(r, x, z));
    }
    /// The rows of its herd in its sight.
    pub fn stockKin(self: *AnimalKernel, row: i64) gd.PackedInt32Array {
        const a = the();
        self.scratch.clear();
        if (a.stockAt(row)) |r| a.kinOf(@intCast(row), r, &self.scratch);
        return self.rowsOut();
    }
    /// The rows of the living of its kind in its region within `r` meters, `most` at most.
    pub fn stockNear(self: *AnimalKernel, row: i64, r: f64, most: i64) gd.PackedInt32Array {
        const a = the();
        self.scratch.clear();
        if (a.stockAt(row)) |s| a.stockNear(@intCast(row), s, r, @intCast(@max(1, most)), &self.scratch);
        return self.rowsOut();
    }
    /// Enclosed swimming water, in order, as (cell, cell toward shore).
    pub fn waterSurvey(self: *AnimalKernel, region: i64, wild: i64) gd.PackedInt32Array {
        @import("water_survey.zig").survey(Ground.now().m, region, wild != 0, &self.scratch);
        return self.rowsOut();
    }
    /// animals.zig `findWater`: the index of the shore cell it will drink at, or -1.
    pub fn stockFindWater(_: *AnimalKernel, row: i64, bad_x: i64, bad_z: i64) i64 {
        const a = the();
        const r = a.stockAt(row) orelse return -1;
        return a.findWater(r, @intCast(bad_x), @intCast(bad_z));
    }
    /// Stand straight to start. Ground.drinkEdge tries the bends that
    /// fit at the bank, independently of how it is standing now.
    fn drinkingBody(d: *const an.Dino, shapes: *[3]map_zig.Shape) []const map_zig.Shape {
        const body = an.Animals.bodyOf(d, shapes);
        for (body) |*b| b.angle = 0;
        return body;
    }
    /// The enclosure's water supply depends on the animal's body, but
    /// not on which banks the herd is using or it has given up for now.
    pub fn dinoHasWater(_: *AnimalKernel, row: i64, r: i64) i64 {
        const d = the().dinoAt(row) orelse return 0;
        var shapes: [3]map_zig.Shape = undefined;
        return @intFromBool(the().bank(.{
            .x = d.x,
            .z = d.z,
            .region = @intCast(r),
            .body = drinkingBody(d, &shapes),
            .any = true,
        }) >= 0);
    }
    /// Its best usable bank, or -1. Prefer to leave two cells around the
    /// last failure. Always skip the cells it would refuse to walk to.
    pub fn dinoFindWater(_: *AnimalKernel, row: i64, x: f64, z: f64, r: i64, near: i64, busy: *const gd.PackedInt64Array, bad_x: i64, bad_z: i64, refused: *const gd.PackedInt64Array) i64 {
        const d = the().dinoAt(row) orelse return -1;
        var shapes: [3]map_zig.Shape = undefined;
        return the().bank(.{
            .body = drinkingBody(d, &shapes),
            .refused = refused.items(),
            .x = x,
            .z = z,
            .region = @intCast(r),
            .near = near,
            .busy = busy.items(),
            .bad_x = @intCast(bad_x),
            .bad_z = @intCast(bad_z),
        });
    }
    /// animals.zig `vigorOf`: how much of its speed and strength dinosaur `row` still has.
    pub fn dinoVigor(_: *AnimalKernel, row: i64) f64 {
        const a = the();
        const d = a.dinoAt(row) orelse return 1.0;
        return a.vigorOf(d);
    }
    /// The water an animal standing on cell (cx, cz) drinks from: its index, or -1.
    pub fn drinkEdge(_: *AnimalKernel, cx: i64, cz: i64) i64 {
        return Ground.now().drinkEdge(cell(cx), cell(cz), the().env.reserve, &.{});
    }
    /// As drinkEdge, with room for this dinosaur to face the water.
    pub fn dinoDrinkEdge(_: *AnimalKernel, row: i64, cx: i64, cz: i64) i64 {
        const d = the().dinoAt(row) orelse return -1;
        var shapes: [3]map_zig.Shape = undefined;
        const body = drinkingBody(d, &shapes);
        return Ground.now().drinkEdge(cell(cx), cell(cz), the().env.reserve, body);
    }
    /// The nearest bank of fresh water in its region within `reach` meters: the cell's index, or -1.
    pub fn stockBankNear(_: *AnimalKernel, row: i64, reach: f64) i64 {
        const a = the();
        const r = a.stockAt(row) orelse return -1;
        return a.bankNear(r, reach);
    }
    /// The nearest shade within `cells` cells of it: the cell's index, or -1.
    pub fn stockShadeNear(_: *AnimalKernel, row: i64, cells: i64) i64 {
        const a = the();
        const r = a.stockAt(row) orelse return -1;
        return a.shadeNear(r, @intCast(@max(0, @min(64, cells))));
    }
    /// The nearest living goat or pig to a point in region `r`: its row, or -1.
    pub fn stockNearest(_: *AnimalKernel, at: *const gd.Vector3, r: i64) i64 {
        return the().stockNearest(at.x, at.y, at.z, @intCast(r));
    }
    /// The animal a ray passes nearest to (Livestock.pick): its row, or -1.
    pub fn stockPick(_: *AnimalKernel, from: *const gd.Vector3, dir: *const gd.Vector3, reach: f64, slack: f64, living: i64) i64 {
        return the().stockPick(.{ from.x, from.y, from.z }, .{ dir.x, dir.y, dir.z }, reach, slack, living != 0);
    }
    /// Living goats and pigs outside any exhibit, as of the index.
    pub fn wildCount(_: *AnimalKernel) i64 {
        return @intCast(the().wild);
    }

    // --- The index, for anyone ---

    /// How many entries within `r` of (x, z) are of `kinds` (bits 1 << kind:
    /// 1 dinosaurs, 2 goats, 4 pigs) with every bit of `need` and none of `skip`.
    pub fn countNear(_: *AnimalKernel, x: f64, z: f64, r: f64, kinds: i64, need: i64, skip: i64) i64 {
        return @intCast(the().countNear(x, z, r, @intCast(kinds), @intCast(need), @intCast(skip)));
    }
    /// The rows of the dinosaurs within `r` of (x, z) with every bit of `need` and none of `skip`.
    pub fn dinosNear(self: *AnimalKernel, x: f64, z: f64, r: f64, need: i64, skip: i64) gd.PackedInt32Array {
        self.scratch.clear();
        the().dinosNear(x, z, r, @intCast(need), @intCast(skip), &self.scratch);
        return self.rowsOut();
    }
    /// Which way dinosaur `row`, standing at (x, z), gives ground to those it
    /// is about to walk into (x and z of the answer, 1 long at most). `skip`:
    /// the row of the one it is making for, or -1.
    pub fn dinoShy(_: *AnimalKernel, row: i64, x: f64, z: f64, girth: f64, skip: i64) gd.Vector3 {
        if (row < 0) return .{};
        const v = the().dinoShy(@intCast(row), x, z, girth, skip);
        return .{ .x = @floatCast(v[0]), .y = 0, .z = @floatCast(v[1]) };
    }
    fn rowsOut(self: *AnimalKernel) gd.PackedInt32Array {
        if (self.found.len() != self.scratch.len) self.found.resize(self.scratch.len);
        if (self.scratch.len > 0) @memcpy(self.found.itemsMut(), self.scratch.slice());
        return self.found.share();
    }

    // --- The ground and the grass, for the script ---

    /// Whether the straight line between two points crosses no fence, water or building.
    pub fn clearLine(_: *AnimalKernel, ax: f64, az: f64, bx: f64, bz: f64) i64 {
        return @intFromBool(Ground.now().clear(ax, az, bx, bz));
    }
    /// Whether the point is over open water (not up on a bridge): Dinosaur._in_water.
    pub fn wet(_: *AnimalKernel, x: f64, z: f64) i64 {
        const g = Ground.now();
        const cx = g.cellOf(x);
        const cz = g.cellOf(z);
        return @intFromBool(g.inBounds(cx, cz) and g.m.isWater(cx, cz) and g.m.bridgeAt(cx, cz) == 0);
    }
    /// Whether open water an animal can drink lies beside cell (cx, cz).
    pub fn byWater(_: *AnimalKernel, cx: i64, cz: i64) i64 {
        return @intFromBool(Ground.now().byWater(cell(cx), cell(cz), the().env.reserve));
    }
    /// Whether fresh water (not the sea, not under a bridge) lies beside cell (cx, cz).
    pub fn freshBank(_: *AnimalKernel, cx: i64, cz: i64) i64 {
        return @intFromBool(Ground.now().freshBank(cell(cx), cell(cz)));
    }
    /// Grass left on the patch cell (cx, cz) is in, 0..1.
    pub fn pasture(_: *AnimalKernel, cx: i64, cz: i64) f64 {
        return the().grass().at(Ground.now(), cell(cx), cell(cz));
    }
    /// An animal at the cell eats up to `want` of its patch: what it got.
    pub fn graze(_: *AnimalKernel, cx: i64, cz: i64, want: f64) f64 {
        return the().grass().graze(Ground.now(), cell(cx), cell(cz), want);
    }
    /// The grass of every patch as a byte (255 full), a row of patches after
    /// another: a picture of the grazing for the ground's shader.
    pub fn pastureBytes(self: *AnimalKernel) gd.PackedByteArray {
        const p = the().grass();
        const n = p.side * p.side;
        if (self.grass.len() != n) self.grass.resize(n);
        if (n > 0) {
            const out = self.grass.itemsMut();
            for (p.left, 0..) |l, b| {
                const now = @max(0.0, @min(1.0, @as(f64, l) + (p.clock - p.then[b]) / p.regrow));
                out[b] = @intFromFloat(now * 255.0);
            }
        }
        return self.grass.share();
    }
    /// Patches a side.
    pub fn pastureSide(_: *AnimalKernel) i64 {
        return @intCast(the().grass().side);
    }
    /// The patches eaten into, as they stand now: block x, block z and grass
    /// left, three numbers each (for a save).
    pub fn pastureEaten(self: *AnimalKernel) gd.PackedFloat32Array {
        const p = the().grass();
        var n: usize = 0;
        for (p.left, 0..) |l, b| {
            if (@min(1.0, @as(f64, l) + (p.clock - p.then[b]) / p.regrow) < 0.97) n += 1;
        }
        if (self.eaten.len() != n * 3) self.eaten.resize(n * 3);
        const out = self.eaten.itemsMut();
        n = 0;
        for (p.left, 0..) |l, b| {
            const now = @min(1.0, @as(f64, l) + (p.clock - p.then[b]) / p.regrow);
            if (now >= 0.97) continue;
            out[n * 3] = @floatFromInt(b % p.side);
            out[n * 3 + 1] = @floatFromInt(b / p.side);
            out[n * 3 + 2] = @floatCast(now);
            n += 1;
        }
        return self.eaten.share();
    }
    /// A patch's grass, as of now (a save being read).
    pub fn pasturePut(_: *AnimalKernel, bx: i64, bz: i64, left: f64) void {
        const p = the().grass();
        if (bx < 0 or bz < 0 or bx >= p.side or bz >= p.side) return;
        const b = @as(usize, @intCast(bz)) * p.side + @as(usize, @intCast(bx));
        p.left[b] = @floatCast(left);
        p.then[b] = p.clock;
    }
    /// Every patch full again.
    pub fn pastureWipe(_: *AnimalKernel) void {
        the().grass().wipe();
    }
    /// The grass clock, set outside a tick (a park being loaded starts it at 0).
    pub fn pastureClock(_: *AnimalKernel, clock: f64) void {
        the().grass().clock = clock;
    }

    // --- Drawing ---

    /// The MultiMesh buffer of the goats (1) or pigs (2) within `reach2`
    /// (squared meters) of the eye: 20 floats each, drawn between the last
    /// two ticks by `alpha`, their heads and lying down eased by `step`
    /// seconds. The buffer is whole blocks of 64 animals (so the MultiMesh is
    /// seldom resized): `shown(kind)` says how many of them are filled.
    pub fn stockRender(self: *AnimalKernel, kind: i64, eye: *const gd.Vector3, reach2: f64, alpha: f64, step: f64) gd.PackedFloat32Array {
        const k: u32 = @intCast(@max(0, @min(sp.KINDS - 1, kind)));
        const a = the();
        const e = [3]f64{ eye.x, eye.y, eye.z };
        const n = a.stockShown(k, e, reach2, alpha);
        const room = (n + 63) / 64 * 64;
        const buf = &self.buffers[k];
        if (buf.len() != room * an.Animals.INSTANCE) buf.resize(room * an.Animals.INSTANCE);
        var used: usize = 0;
        if (room > 0) {
            const out = buf.itemsMut();
            used = a.stockRender(k, e, reach2, alpha, step, out);
            @memset(out[used * an.Animals.INSTANCE ..], 0.0);
        }
        self.shown_n[k] = used;
        return buf.share();
    }
    /// How many animals the last `stock_render` of `kind` filled in.
    pub fn shown(self: *AnimalKernel, kind: i64) i64 {
        const k: usize = @intCast(@max(0, @min(sp.KINDS - 1, kind)));
        return @intCast(self.shown_n[k]);
    }

    inline fn cell(c: i64) i32 {
        return @intCast(@max(-1, @min(1 << 20, c)));
    }

    pub fn register() void {
        const n = "AnimalKernel";
        gd.registerClass(AnimalKernel, n);
        gd.registerMethod(AnimalKernel, n, "names", names);
        gd.registerMethod(AnimalKernel, n, "set_tune", setTune);
        gd.registerMethod(AnimalKernel, n, "set_kind", setKind);
        gd.registerMethod(AnimalKernel, n, "epoch", epoch);
        gd.registerMethod(AnimalKernel, n, "set_env", setEnv);
        gd.registerMethod(AnimalKernel, n, "set_vehicles", setVehicles);
        gd.registerMethod(AnimalKernel, n, "clear", clear);
        gd.registerMethod(AnimalKernel, n, "stock_add", stockAdd);
        gd.registerMethod(AnimalKernel, n, "stock_remove", stockRemove);
        gd.registerMethod(AnimalKernel, n, "dino_add", dinoAdd);
        gd.registerMethod(AnimalKernel, n, "dino_remove", dinoRemove);
        gd.registerMethod(AnimalKernel, n, "count", count);
        gd.registerMethod(AnimalKernel, n, "sget", sget);
        gd.registerMethod(AnimalKernel, n, "sset", sset);
        gd.registerMethod(AnimalKernel, n, "sflag", sflag);
        gd.registerMethod(AnimalKernel, n, "sput", sput);
        gd.registerMethod(AnimalKernel, n, "spair", spair);
        gd.registerMethod(AnimalKernel, n, "spair_set", spairSet);
        gd.registerMethod(AnimalKernel, n, "stock_place", stockPlace);
        gd.registerMethod(AnimalKernel, n, "watch_get", watchGet);
        gd.registerMethod(AnimalKernel, n, "watch_set", watchSet);
        gd.registerMethod(AnimalKernel, n, "hidden_cells", hiddenCells);
        gd.registerMethod(AnimalKernel, n, "set_hidden_cells", setHiddenCells);
        gd.registerMethod(AnimalKernel, n, "dget", dget);
        gd.registerMethod(AnimalKernel, n, "dset", dset);
        gd.registerMethod(AnimalKernel, n, "dput", dput);
        gd.registerMethod(AnimalKernel, n, "dino_target", dinoTarget);
        gd.registerMethod(AnimalKernel, n, "dino_needs", dinoNeeds);
        gd.registerMethod(AnimalKernel, n, "dino_needs_row", dinoNeedsRow);
        gd.registerMethod(AnimalKernel, n, "dino_due", dinoDue);
        gd.registerMethod(AnimalKernel, n, "dino_go", dinoGo);
        gd.registerMethod(AnimalKernel, n, "dino_stand", dinoStand);
        gd.registerMethod(AnimalKernel, n, "dino_turning", dinoTurning);
        gd.registerMethod(AnimalKernel, n, "dino_move", dinoMove);
        gd.registerMethod(AnimalKernel, n, "dino_move_row", dinoMoveRow);
        gd.registerMethod(AnimalKernel, n, "dino_body_shapes", dinoBodyShapes);
        gd.registerMethod(AnimalKernel, n, "dino_body_move", dinoBodyMove);
        gd.registerMethod(AnimalKernel, n, "dino_draw", dinoDraw);
        gd.registerMethod(AnimalKernel, n, "restore", restore);
        gd.registerMethod(AnimalKernel, n, "begin_tick", beginTick);
        gd.registerMethod(AnimalKernel, n, "pull", pull);
        gd.registerMethod(AnimalKernel, n, "build_index", buildIndex);
        gd.registerMethod(AnimalKernel, n, "stock_sense", stockSense);
        gd.registerMethod(AnimalKernel, n, "stock_move", stockMove);
        gd.registerMethod(AnimalKernel, n, "stock_sense_row", stockSenseRow);
        gd.registerMethod(AnimalKernel, n, "stock_move_row", stockMoveRow);
        gd.registerMethod(AnimalKernel, n, "stock_pose", stockPose);
        gd.registerMethod(AnimalKernel, n, "stock_bank_near", stockBankNear);
        gd.registerMethod(AnimalKernel, n, "stock_shade_near", stockShadeNear);
        gd.registerMethod(AnimalKernel, n, "stock_head_for", stockHeadFor);
        gd.registerMethod(AnimalKernel, n, "stock_route", stockRoute);
        gd.registerMethod(AnimalKernel, n, "stock_stop", stockStop);
        gd.registerMethod(AnimalKernel, n, "stock_flee", stockFlee);
        gd.registerMethod(AnimalKernel, n, "stock_die", stockDie);
        gd.registerMethod(AnimalKernel, n, "stock_alarm", stockAlarm);
        gd.registerMethod(AnimalKernel, n, "stock_scare", stockScare);
        gd.registerMethod(AnimalKernel, n, "stock_scare_near", stockScareNear);
        gd.registerMethod(AnimalKernel, n, "stock_keep_clear", stockKeepClear);
        gd.registerMethod(AnimalKernel, n, "stock_make_room", stockMakeRoom);
        gd.registerMethod(AnimalKernel, n, "stock_rejoin", stockRejoin);
        gd.registerMethod(AnimalKernel, n, "stock_eat", stockEat);
        gd.registerMethod(AnimalKernel, n, "stock_drink", stockDrink);
        gd.registerMethod(AnimalKernel, n, "stock_ok", stockOk);
        gd.registerMethod(AnimalKernel, n, "stock_kin", stockKin);
        gd.registerMethod(AnimalKernel, n, "stock_near", stockNear);
        gd.registerMethod(AnimalKernel, n, "water_survey", waterSurvey);
        gd.registerMethod(AnimalKernel, n, "stock_find_water", stockFindWater);
        gd.registerMethod(AnimalKernel, n, "dino_has_water", dinoHasWater);
        gd.registerMethod(AnimalKernel, n, "dino_find_water", dinoFindWater);
        gd.registerMethod(AnimalKernel, n, "dino_drink_edge", dinoDrinkEdge);
        gd.registerMethod(AnimalKernel, n, "drink_edge", drinkEdge);
        gd.registerMethod(AnimalKernel, n, "dino_vigor", dinoVigor);
        gd.registerMethod(AnimalKernel, n, "stock_nearest", stockNearest);
        gd.registerMethod(AnimalKernel, n, "stock_pick", stockPick);
        gd.registerMethod(AnimalKernel, n, "wild_count", wildCount);
        gd.registerMethod(AnimalKernel, n, "count_near", countNear);
        gd.registerMethod(AnimalKernel, n, "dinos_near", dinosNear);
        gd.registerMethod(AnimalKernel, n, "dino_shy", dinoShy);
        gd.registerMethod(AnimalKernel, n, "clear_line", clearLine);
        gd.registerMethod(AnimalKernel, n, "by_water", byWater);
        gd.registerMethod(AnimalKernel, n, "wet", wet);
        gd.registerMethod(AnimalKernel, n, "fresh_bank", freshBank);
        gd.registerMethod(AnimalKernel, n, "pasture_bytes", pastureBytes);
        gd.registerMethod(AnimalKernel, n, "pasture_side", pastureSide);
        gd.registerMethod(AnimalKernel, n, "pasture", pasture);
        gd.registerMethod(AnimalKernel, n, "graze", graze);
        gd.registerMethod(AnimalKernel, n, "pasture_eaten", pastureEaten);
        gd.registerMethod(AnimalKernel, n, "pasture_put", pasturePut);
        gd.registerMethod(AnimalKernel, n, "pasture_wipe", pastureWipe);
        gd.registerMethod(AnimalKernel, n, "pasture_clock", pastureClock);
        gd.registerMethod(AnimalKernel, n, "stock_render", stockRender);
        gd.registerMethod(AnimalKernel, n, "shown", shown);
    }
};
