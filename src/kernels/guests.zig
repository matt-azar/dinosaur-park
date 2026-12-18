//! Guest simulation and drawing operations. Each row stores f64 fields
//! in the order of `F`. The batch owner is guest_kernel.zig.
//!
//!   the tick    `needs` (time in the park, the needs, the timers), then one
//!               of `stepSolo` (waiting, walking the route, a patient helped
//!               along), `standBy` (a leader by one of the party who is
//!               down) and `followRow` (the others, beside their leader)
//!   the frame   `draw`: `present` (the drawn place follows the simulated one
//!               a moment behind, the legs go by the ground covered) and
//!               `stand` (the pose, the turn to an animal), then `shown`,
//!               `instance` and `blob` for the instance buffers
//!
//! Use f64 for the row data. Transcendental functions can differ from
//! historical capture values by around 1e-12.
const std = @import("std");
const spatial = @import("spatial.zig");
const terrain = @import("map.zig");
const Map = terrain.Map;
const Cell = terrain.Cell;

/// A guest's numbers, in row order.
pub const F = enum(usize) {
    // What is drawn.
    DX, // draw_pos
    DY,
    DZ,
    DYAW, // draw_yaw
    WYAW, // walk_yaw
    PACE, // _pace
    STRIDE, // stride
    PHASE, // _phase
    WPHASE, // walk_phase
    HEADK, // head_k
    HEADYAW, // head_yaw
    PUSHX, // _push
    PUSHZ,
    PLX, // _placed
    PLZ,
    // Where the simulation has them, which way they face, how they lie.
    SX, // position
    SY,
    SZ,
    SYAW, // rotation.y
    ROTX, // rotation.x
    // Who they are.
    FRAME, // profile.frame
    SCALE, // scale_factor
    ZA, // look.x | look.y << 4 | gait << 7
    WA, // look.z | look.w << 3
    POSE,
    VARIANT,
    FLAGS,
    STRIDEK, // _stride_k
    // What the tick steps.
    STATE, // Visitor.S
    SPEED, // _speed
    TIRE, // _tire
    HUNGER,
    THIRST,
    BLADDER,
    ENERGY,
    TIME, // time_in_park
    LITTER, // _litter_t: seconds until the wrapper is dropped, below 0 none
    THINK, // _tick: seconds until the next thought
    TDT, // the time the thought that is due stands for
    WAIT, // _wait
    LEADER, // the row of the leader they follow, -1 none
    SLOTX, // their place beside the leader, in the leader's frame
    SLOTZ,
    HEAD, // the way they are heading, turned gradually: followers' places turn with the leader's
    STANDBY, // the row of the one of their party they stay with, -1 none
    ROUTE_N, // points left on the route
    ROUTE_VER, // _route_version
    PX, // where they were a tick ago: drawn between the two
    PY,
    PZ,
    // Where the crowd has them (placeGuest), for the drawing.
    PLACEX, // _place
    PLACEZ,
    FACE, // _face (not a number: as simulated)
    PTX, // push_to
    PTZ,
    PLACE_T, // _place_t
    EYED, // which animal they have the best view of (a slot of the kernel's list), -1 none
    CURB_WAIT, // seconds yielding on this approach
};

/// Numbers a guest.
pub const ROW = std.meta.fieldNames(F).len;
pub const DX = @backingInt(F.DX);
pub const DY = @backingInt(F.DY);
pub const DZ = @backingInt(F.DZ);
pub const DYAW = @backingInt(F.DYAW);
pub const WYAW = @backingInt(F.WYAW);
pub const PACE = @backingInt(F.PACE);
pub const STRIDE = @backingInt(F.STRIDE);
pub const PHASE = @backingInt(F.PHASE);
pub const WPHASE = @backingInt(F.WPHASE);
pub const HEADK = @backingInt(F.HEADK);
pub const HEADYAW = @backingInt(F.HEADYAW);
pub const PUSHX = @backingInt(F.PUSHX);
pub const PUSHZ = @backingInt(F.PUSHZ);
pub const PLX = @backingInt(F.PLX);
pub const PLZ = @backingInt(F.PLZ);
pub const SX = @backingInt(F.SX);
pub const SY = @backingInt(F.SY);
pub const SZ = @backingInt(F.SZ);
pub const SYAW = @backingInt(F.SYAW);
pub const ROTX = @backingInt(F.ROTX);
pub const FRAME = @backingInt(F.FRAME);
pub const SCALE = @backingInt(F.SCALE);
pub const ZA = @backingInt(F.ZA);
pub const WA = @backingInt(F.WA);
pub const POSE = @backingInt(F.POSE);
pub const VARIANT = @backingInt(F.VARIANT);
pub const FLAGS = @backingInt(F.FLAGS);
pub const STRIDEK = @backingInt(F.STRIDEK);
pub const STATE = @backingInt(F.STATE);
pub const SPEED = @backingInt(F.SPEED);
pub const TIRE = @backingInt(F.TIRE);
pub const HUNGER = @backingInt(F.HUNGER);
pub const THIRST = @backingInt(F.THIRST);
pub const BLADDER = @backingInt(F.BLADDER);
pub const ENERGY = @backingInt(F.ENERGY);
pub const TIME = @backingInt(F.TIME);
pub const LITTER = @backingInt(F.LITTER);
pub const THINK = @backingInt(F.THINK);
pub const TDT = @backingInt(F.TDT);
pub const WAIT = @backingInt(F.WAIT);
pub const LEADER = @backingInt(F.LEADER);
pub const SLOTX = @backingInt(F.SLOTX);
pub const SLOTZ = @backingInt(F.SLOTZ);
pub const HEAD = @backingInt(F.HEAD);
pub const STANDBY = @backingInt(F.STANDBY);
pub const ROUTE_N = @backingInt(F.ROUTE_N);
pub const ROUTE_VER = @backingInt(F.ROUTE_VER);
pub const PX = @backingInt(F.PX);
pub const PY = @backingInt(F.PY);
pub const PZ = @backingInt(F.PZ);
pub const PLACEX = @backingInt(F.PLACEX);
pub const PLACEZ = @backingInt(F.PLACEZ);
pub const FACE = @backingInt(F.FACE);
pub const PTX = @backingInt(F.PTX);
pub const PTZ = @backingInt(F.PTZ);
pub const PLACE_T = @backingInt(F.PLACE_T);
pub const EYED = @backingInt(F.EYED);
pub const CURB_WAIT = @backingInt(F.CURB_WAIT);

// FLAGS (bits).
pub const USED: i64 = 1;
pub const DRAWN: i64 = 2; // _drawn
pub const HIDDEN: i64 = 4; // hidden
pub const BUS_WALK: i64 = 8; // bus_walk: drawn by the bus, though hidden
pub const IN_PARK: i64 = 16; // in the scene: only these are stepped and drawn
pub const DEAD: i64 = 32; // dead: gone, the object not freed yet
pub const DOWN: i64 = 64; // emergency != "": a patient
pub const HURRY: i64 = 128; // _hurry: walking in a storm
pub const NO_NEEDS: i64 = 256; // the party is on its way out: needs no longer grow
pub const FIRM: i64 = 512; // _firm: the crowd's place is exact (a line)
pub const POSED: i64 = 1024; // _pose_set: the pose for this stop is chosen
pub const SPECIAL: i64 = 2048; // drawn by the script (a deck, a seat, at play, back to the party)
pub const GROUP: i64 = 4096; // one of a party of more than one
pub const PACING: i64 = 8192; // _follow_moving: walking to keep up with the leader
pub const FROZEN: i64 = 16384; // left alone by the tick and the frame (a test's `set_process(false)`)
pub const STAYING: i64 = 32768; // staying: a resort guest, not one of the day's guests

// A guest who stepped one cell aside still belongs to the original
// path, including while replanning or saving. Record the way back.
const back_east: i64 = 1 << 16;
const back_west: i64 = 2 << 16;
const back_south: i64 = 3 << 16;
const back_north: i64 = 4 << 16;
pub const ASIDE: i64 = 7 << 16;
pub const max_flags = back_north | 0xffff;

// Visitor.S.
pub const S_WALK: i64 = 0;
pub const S_PAUSE: i64 = 1;
pub const S_USE: i64 = 2;
pub const S_LEAVE: i64 = 3;
pub const S_FLEE: i64 = 4;
pub const S_QUEUE: i64 = 5;
pub const S_RIDE: i64 = 6;
pub const S_WAIT_BUS: i64 = 7;
pub const S_DOWN: i64 = 8;

// What `needs` answers (bits).
pub const LITTERED: u16 = 1; // the wrapper they carried is to be dropped or binned
pub const THINKS: u16 = 2; // a thought is due (`TDT` seconds' worth)
// What a step answers (bits).
pub const ARRIVED: u16 = 1; // the route is walked: Visitor._arrive
pub const WAITED: u16 = 2; // the wait is over: the stay, the queue's or the bus stop's patience
pub const REROUTE: u16 = 4; // the paths changed under the route
pub const TREATED: u16 = 8; // a patient's time in the clinic is up
pub const LOST: u16 = 16; // a patient in no state of a patient's: help is sent again
// What `draw` answers (bits).
pub const CHOOSE_POSE: u16 = 32; // internal, resolved before draw returns
pub const ASK_PLACE: u16 = 64; // internal, resolved in row order after the draw job
pub const BY_SCRIPT: u16 = 128; // not drawn here: the script draws this one
pub const FAR: u16 = 256; // (with BY_SCRIPT) too far to see well: asked once in FAR_EVERY frames, for that many frames' time
/// How seldom the script draws one of its own guests who is far from the camera.
pub const FAR_EVERY = 6;

// What `present` answers (bits).
pub const STAND: u16 = 1; // standing or lying: `stand` follows
pub const NEW: u16 = 4; // drawn here for the first time (or after a jump)
pub const WALKED: u16 = 8; // striding out: the standing pose is to be chosen again
pub const MOVING: u16 = 16; // (`follow`) walking to keep up, not standing in place

// Shared movement and crowd constants.
pub const LAG = 7.0; // Visitor.LAG
pub const RUN_SPEED = 3.8; // Visitor.RUN_SPEED
pub const RAIN_HURRY = 1.25; // Visitor.RAIN_HURRY
pub const WATCH_REACH = 70.0; // Visitor.WATCH_REACH
pub const HEAD_TURN = 0.75; // Visitor.HEAD_TURN
pub const PLACE_EVERY = 0.4; // Crowd.EVERY
const TAU = 6.283185307179586;
/// Crowd._lane. Half a cell, and how far a party or a lone guest stays from the edge.
const LANE_HALF = 1.0;
const LANE_ROOM_PARTY = 0.8;
const LANE_ROOM_ALONE = 0.4;
const LANE_AHEAD = 1.6;
const PI = 3.141592653589793;

/// Gait parameters for guest presentation.
pub const Gait = struct {
    leg: f64 = 0.9,
    walk_swing: f64 = 0.42,
    run_swing: f64 = 0.62,
    walk_pace: f64 = 1.6,
    run_pace: f64 = 4.0,

    /// Gait.swing.
    pub fn swing(self: *const Gait, pace: f64) f64 {
        if (pace <= self.walk_pace) return @max(0.14, self.walk_swing * @sqrt(pace / self.walk_pace));
        const t = @max(0.0, @min(1.0, (pace - self.walk_pace) / (self.run_pace - self.walk_pace)));
        return self.walk_swing + (self.run_swing - self.walk_swing) * t;
    }
    /// Gait.cadence.
    pub fn cadence(self: *const Gait, stride_now: f64, body_scale: f64) f64 {
        return PI / (2.0 * self.leg * @sin(stride_now) * body_scale);
    }
};

/// A guest's route: the points still to walk to, in order.
pub const Route = struct {
    pts: []f32 = &.{}, // x, z a point
    n: u32 = 0, // points
    at: u32 = 0, // the next to walk to

    pub inline fn left(self: *const Route) u32 {
        return self.n - self.at;
    }
};

const YIELD_NEAR = 18.0; // meters
const YIELD_ROLL = 1.0; // m/s
const YIELD_LIMIT = 3.5; // seconds
const YIELD_HURRY = 1.45;

/// The crossing check uses signed velocities. Drivers on shared paths can
/// also ask the crowd for room even when their wheels have stopped.
pub const Traffic = struct {
    // DPGUEST1 and the live vehicle feed use this same sequence of f64s.
    const Record = struct { x: f64, z: f64, vx: f64, vz: f64, half_width: f64 };
    pub const fields = std.meta.fieldNames(Record);
    pub const width = fields.len;
    pub const half_width_lane = std.meta.fieldIndex(Record, "half_width").?;

    const Vehicle = struct {
        dir_x: f64,
        dir_z: f64,
        half: f64,
        front: f64 = 0,
        rear: f64 = 0,
    };
    const Request = struct { x: f64, z: f64, lane: Vehicle };
    pending: spatial.List(Request) = .{},
    active: bool = false,
    grid: spatial.SpatialIndex = .{},
    vehicles: spatial.List(Vehicle) = .{},

    pub fn deinit(self: *Traffic) void {
        self.grid.deinit();
        self.vehicles.deinit();
        self.pending.deinit();
    }

    /// For this tick only, before set(). The driver supplies the unit
    /// direction of travel, including when reversing off the apron.
    pub fn makeWay(self: *Traffic, x: f64, z: f64, dir_x: f64, dir_z: f64, half: f64, nose: f64, speed: f64) void {
        self.pending.push(.{ .x = x, .z = z, .lane = .{
            .dir_x = dir_x,
            .dir_z = dir_z,
            .half = half,
            .front = nose + 2 + @min(11, @abs(speed)),
            .rear = nose + 0.5,
        } });
    }

    fn add(self: *Traffic, x: f64, z: f64, v: Vehicle) void {
        const row = self.vehicles.len;
        self.vehicles.push(v);
        if (self.vehicles.len > row) self.grid.add(x, z, 0, row, 0);
    }

    pub fn set(self: *Traffic, data: []const f64, extent: f64) void {
        std.debug.assert(data.len % width == 0);
        self.grid.begin();
        self.vehicles.clear();
        self.active = self.pending.len != 0;
        for (self.pending.slice()) |request| self.add(request.x, request.z, request.lane);
        self.pending.clear();
        for (0..data.len / width) |i| {
            var v: Record = undefined;
            inline for (fields, 0..) |field, lane| @field(v, field) = data[i * width + lane];
            const speed2 = v.vx * v.vx + v.vz * v.vz;
            if (speed2 < YIELD_ROLL * YIELD_ROLL) continue;
            const speed = @sqrt(speed2);
            self.add(v.x, v.z, .{ .dir_x = v.vx / speed, .dir_z = v.vz / speed, .half = v.half_width });
        }
        if (self.vehicles.len == 0) {
            self.grid.count = 0;
            return;
        }
        self.grid.resize(extent);
        self.grid.build();
    }

    /// Allow a meter beside the body for the guest and room to pass.
    fn approaching(self: *const Traffic, x: f64, z: f64) bool {
        var near = self.grid.near(x, z, YIELD_NEAR);
        while (near.next()) |e| {
            if (near.dist2(e) > YIELD_NEAR * YIELD_NEAR) continue;
            const v = self.vehicles.items[e.row()];
            if (v.front != 0) continue;
            const dx = x - e.x;
            const dz = z - e.z;
            if (v.dir_x * dx + v.dir_z * dz <= 0) continue;
            if (@abs(v.dir_x * dz - v.dir_z * dx) <= v.half + 1.0) return true;
        }
        return false;
    }
};

/// What a tick's steps share: the step and the eases that depend on it alone.
pub const Tick = struct {
    dt: f64,
    version: f64, // ParkMap.graph_version
    w9: f64,
    w5: f64,
    traffic: *const Traffic,

    pub fn of(dt: f64, version: f64, traffic: *const Traffic) Tick {
        return .{ .dt = dt, .version = version, .traffic = traffic, .w9 = 1.0 - @exp(-dt * 9.0), .w5 = 1.0 - @exp(-dt * 5.0) };
    }
};

/// What a frame's drawing shares.
pub const Frame = struct {
    dt: f64 = -1.0,
    /// How far the frame is from the tick before last to the last, 0 to 1.
    alpha: f64 = 1.0,
    w3: f64 = 0.0,
    lag: f64 = 0.0,
    w8: f64 = 0.0,
    w9: f64 = 0.0,
    w5: f64 = 0.0,
    w25: f64 = 0.0,
    w22: f64 = 0.0,
    w4: f64 = 0.0,
    /// The camera: beyond `far2` of it nobody asks the crowd for a place.
    has_eye: bool = false,
    eye: [3]f64 = .{ 0.0, 0.0, 0.0 },
    far2: f64 = 0.0,

    pub fn of(dt: f64) Frame {
        return .{
            .dt = dt,
            .w3 = 1.0 - @exp(-dt * 3.0),
            .lag = 1.0 - @exp(-dt * LAG),
            .w8 = 1.0 - @exp(-dt * 8.0),
            .w9 = 1.0 - @exp(-dt * 9.0),
            .w5 = 1.0 - @exp(-dt * 5.0),
            .w25 = 1.0 - @exp(-dt * 2.5),
            .w22 = 1.0 - @exp(-dt * 2.2),
            .w4 = 1.0 - @exp(-dt * 4.0),
        };
    }
};

/// A whole number kept in a row.
pub inline fn int(x: f64) i64 {
    return @intFromFloat(x);
}
/// A row's index kept in a row: -1 for none (or anything that is not one).
pub inline fn idOf(x: f64) i64 {
    return if (x >= 0.0 and x < 1.0e9) @intFromFloat(x) else -1;
}
inline fn lerp(a: f64, b: f64, t: f64) f64 {
    return a + (b - a) * t;
}
fn moveToward(from: f64, to: f64, delta: f64) f64 {
    if (@abs(to - from) <= delta) return to;
    return from + (if (to > from) @as(f64, 1.0) else -1.0) * delta;
}
/// Godot's lerp_angle.
pub fn lerpAngle(from: f64, to: f64, weight: f64) f64 {
    const difference = @rem(to - from, TAU);
    return from + (@rem(2.0 * difference, TAU) - difference) * weight;
}
/// Godot's wrapf(value, -PI, PI).
fn wrapPi(value: f64) f64 {
    return value - TAU * @floor((value + PI) / TAU);
}

// --- The tick -------------------------------------------------------------------

/// The start of `Visitor._simulate`: the time in the park, the needs, the
/// wrapper they carry and the time to the next thought. `every`: seconds
/// between thoughts at this game speed.
pub fn needs(st: []f64, dt: f64, every: f64) u16 {
    var code: u16 = 0;
    const flags = int(st[FLAGS]);
    const state = int(st[STATE]);
    st[TIME] += dt;
    // Once they have set off for the exit their visit is over as far as needs
    // go, and on a ride a minute is hours of park time: needs grow slowly aboard.
    if (state != S_LEAVE and flags & NO_NEEDS == 0) {
        const need_dt = dt * @as(f64, if (state == S_RIDE) 0.35 else 1.0);
        st[HUNGER] = @min(1.0, st[HUNGER] + need_dt / 220.0);
        st[THIRST] = @min(1.0, st[THIRST] + need_dt / 200.0);
        st[BLADDER] = @min(1.0, st[BLADDER] + need_dt / 200.0);
    }
    if (state != S_USE and state != S_RIDE and state != S_LEAVE) {
        st[ENERGY] = @max(0.0, st[ENERGY] - st[TIRE] * dt * @as(f64, if (state == S_FLEE) 2.5 else 1.0));
    }
    if (st[LITTER] >= 0.0 and flags & HIDDEN == 0) {
        st[LITTER] -= dt;
        if (st[LITTER] < 0.0) code |= LITTERED;
    }
    st[THINK] -= dt;
    if (st[THINK] <= 0.0) {
        // All the time since the last thought, which is more than `every`
        // when a step is long.
        st[TDT] = @min(every - st[THINK], every * 4.0);
        st[THINK] = every;
        code |= THINKS;
    }
    return code;
}

/// While a guest is giving a driver room, keep the route on the original
/// path tile. A newly placed fence or a removed path severs this link.
pub fn pathCell(st: []const f64, map: *const Map) Cell {
    const here = map.cellOf(st[SX], st[SZ]);
    var path = here;
    switch (int(st[FLAGS]) & ASIDE) {
        back_east => path.x += 1,
        back_west => path.x -= 1,
        back_south => path.z += 1,
        back_north => path.z -= 1,
        else => return here,
    }
    if (!map.isVisitorCell(path.x, path.z) or map.fenceBetween(here.x, here.z, path.x, path.z) != terrain.FENCE_NONE) return here;
    return path;
}

fn shoulder(map: *const Map, path: Cell, c: Cell) bool {
    if (path.eql(c)) return true;
    if (@abs(c.x - path.x) + @abs(c.z - path.z) != 1 or map.fenceBetween(path.x, path.z, c.x, c.z) != terrain.FENCE_NONE) return false;
    if (map.isRoad(c.x, c.z) or map.isTrack(c.x, c.z) or map.isBridge(c.x, c.z)) return false;
    return map.isVisitorCell(c.x, c.z) or (map.isWalkable(c.x, c.z) and !map.isPath(c.x, c.z) and
        !map.isWater(c.x, c.z) and !map.isBuilt(c.x, c.z) and map.treeAt(c.x, c.z) == 0);
}

/// A single lateral stride. Only move along one map axis, so a person
/// never cuts through a corner or wanders beyond the adjoining verge.
fn strideAside(st: []f64, map: *const Map, path: Cell, z_axis: bool, amount: f64, dt: f64) void {
    const speed = std.math.clamp(st[SPEED] * 1.65, 2.1, RUN_SPEED);
    const stride = std.math.clamp(amount, -speed * dt, speed * dt);
    if (@abs(stride) < 0.0001) return;
    const dx = if (z_axis) 0 else stride;
    const dz = if (z_axis) stride else 0;
    st[SX] += dx;
    st[SZ] += dz;
    st[SY] = map.groundY(st[SX], st[SZ]);
    st[SYAW] = std.math.atan2(dx, dz);
    const dest = map.cellOf(st[SX], st[SZ]);
    const back = if (dest.x != path.x)
        (if (dest.x < path.x) back_east else back_west)
    else if (dest.z != path.z)
        (if (dest.z < path.z) back_south else back_north)
    else
        0;
    st[FLAGS] = @floatFromInt(int(st[FLAGS]) & ~ASIDE | back);
}

/// Walk to the nearer edge of a shared path before the bumper arrives.
/// Stay clear through the rear bumper, then rejoin the saved route.
fn stepAside(st: []f64, map: *const Map, t: *const Tick) bool {
    const flags = int(st[FLAGS]);
    if (flags & ASIDE == 0 and (!t.traffic.active or st[STATE] == S_FLEE)) return false;
    if (flags & (DEAD | HIDDEN | DOWN | FROZEN | BUS_WALK | SPECIAL) != 0 or st[STATE] == S_RIDE or st[STATE] == S_DOWN) return false;
    const here = map.cellOf(st[SX], st[SZ]);
    const path = if (flags & ASIDE != 0) pathCell(st, map) else here;
    if (flags & ASIDE != 0 and path.eql(here)) st[FLAGS] = @floatFromInt(flags & ~ASIDE);
    if (!map.isVisitorCell(path.x, path.z) or map.isRoad(path.x, path.z) or map.isBridge(path.x, path.z) or map.isTrack(path.x, path.z)) return false;

    const center_x = (@as(f64, @floatFromInt(path.x)) + 0.5) * map.cellSize();
    const center_z = (@as(f64, @floatFromInt(path.z)) + 0.5) * map.cellSize();
    var nearest: f64 = std.math.inf(f64);
    var z_axis = false;
    var amount: f64 = 0;
    var near = t.traffic.grid.near(st[SX], st[SZ], YIELD_NEAR);
    while (near.next()) |e| {
        const v = t.traffic.vehicles.items[e.row()];
        if (v.front == 0) continue;
        const dx = st[SX] - e.x;
        const dz = st[SZ] - e.z;
        const ahead = dx * v.dir_x + dz * v.dir_z;
        if (ahead > v.front or ahead < -v.rear) continue;
        const side = dz * v.dir_x - dx * v.dir_z;
        const clear = v.half + 0.7;
        if (@abs(side) > clear + 0.15) continue;
        const distance = dx * dx + dz * dz;
        if (distance >= nearest) continue;
        nearest = distance;
        z_axis = @abs(v.dir_x) >= @abs(v.dir_z);
        const axis = if (z_axis) v.dir_x else -v.dir_z;
        const offset = side / axis;
        const sign: f64 = if (offset < 0 or (offset == 0 and st[SLOTX] < 0)) -1 else 1;
        const goal = sign * std.math.copysign(clear, axis);
        const coord = if (z_axis) st[SZ] else st[SX];
        const center = if (z_axis) center_z else center_x;
        // Between two walls, leave the maximum space on the pavement.
        amount = if (here.eql(path)) center + sign * (map.cellSize() * 0.5 - 0.15) - coord else 0;
        // A diagonal approach can leave room on just one map axis.
        // Try both before considering the other side of the vehicle.
        sides: for ([_]f64{ goal, -goal }, 0..) |target, i| {
            if (i == 1 and (ahead <= v.rear or !here.eql(path))) break;
            for ([_]bool{ z_axis, !z_axis }) |along_z| {
                const across = if (along_z) v.dir_x else -v.dir_z;
                if (@abs(across) < 0.4) continue;
                const shift = (target - side) / across;
                const dest = if (along_z) map.cellOf(st[SX], st[SZ] + shift) else map.cellOf(st[SX] + shift, st[SZ]);
                if (!shoulder(map, path, dest)) continue;
                z_axis = along_z;
                amount = shift;
                break :sides;
            }
        }
    }
    if (!std.math.isFinite(nearest)) {
        if (here.eql(path)) return false;
        z_axis = here.z != path.z;
        amount = if (z_axis) center_z - st[SZ] else center_x - st[SX];
    }
    strideAside(st, map, path, z_axis, amount, t.dt);
    return true;
}

/// Look one cell along the current leg, even if it ends beyond the road.
/// Test the lane the guest will enter, since the curb can be outside the
/// vehicle's width. A guest already in the road must never stop there.
fn crossingSpeed(st: []f64, map: *const Map, route: *const Route, t: *const Tick) f64 {
    const x = st[SX];
    const z = st[SZ];
    const here = map.cellOf(x, z);
    if (map.isOver(here.x, here.z)) return 1;
    if (map.isRoad(here.x, here.z)) {
        st[CURB_WAIT] = 0;
        return if (t.traffic.approaching(x, z)) YIELD_HURRY else 1;
    }

    const dx = route.pts[route.at * 2] - x;
    const dz = route.pts[route.at * 2 + 1] - z;
    const cell = map.cellSize();
    const d2 = dx * dx + dz * dz;
    const u = if (d2 > cell * cell) cell / @sqrt(d2) else 1.0;
    const tx = x + dx * u;
    const tz = z + dz * u;
    const next = map.cellOf(tx, tz);
    if (!map.isRoad(next.x, next.z) or map.isOver(next.x, next.z)) return 1;
    if (!t.traffic.approaching(tx, tz) and !t.traffic.approaching(x, z)) return 1;
    return if (st[CURB_WAIT] + t.dt < YIELD_LIMIT) 0 else YIELD_HURRY;
}

/// `Visitor._move`: along the route, what is left of a step past a point
/// going on toward the next. Answers REROUTE if the paths have changed since
/// the route was planned and ARRIVED once there is no route left to walk.
pub fn move(st: []f64, map: *const Map, route: *Route, t: *const Tick) u16 {
    if (route.at < route.n and st[ROUTE_VER] != t.version) return REROUTE;
    if (stepAside(st, map, t)) return 0;
    if (route.at >= route.n) return ARRIVED;
    const flags = int(st[FLAGS]);
    const state = int(st[STATE]);
    var step = (if (state == S_FLEE) RUN_SPEED else st[SPEED] * @as(f64, if (st[ENERGY] < 0.2) 0.75 else 1.0) * @as(f64, if (flags & DOWN != 0) 0.5 else 1.0)) * t.dt;
    if (flags & HURRY != 0) step *= RAIN_HURRY;
    const scale = if (t.traffic.grid.count == 0 or state == S_FLEE) 1.0 else crossingSpeed(st, map, route, t);
    if (scale == 0) {
        st[CURB_WAIT] += t.dt;
        return 0;
    }
    if (scale == 1) st[CURB_WAIT] = 0;
    step *= scale;
    while (route.at < route.n) {
        const tx: f64 = route.pts[route.at * 2];
        const tz: f64 = route.pts[route.at * 2 + 1];
        const dx = tx - st[SX];
        const dz = tz - st[SZ];
        const dist = @sqrt(dx * dx + dz * dz);
        if (dist <= step) {
            st[SX] = tx;
            st[SZ] = tz;
            route.at += 1;
            step -= dist;
            if (step < 0.02) break;
        } else {
            st[SX] += dx / dist * step;
            st[SZ] += dz / dist * step;
            st[SYAW] = std.math.atan2(dx, dz);
            break;
        }
    }
    st[ROUTE_N] = @floatFromInt(route.left());
    st[SY] = map.groundY(st[SX], st[SZ]);
    return 0;
}

/// The rest of `Visitor._simulate` for one who decides for themselves, and
/// for a patient (`_process_down`): the wait, the route, or nothing.
pub fn stepSolo(st: []f64, map: *const Map, route: *Route, t: *const Tick) u16 {
    const flags = int(st[FLAGS]);
    const state = int(st[STATE]);
    if (flags & DOWN != 0) {
        switch (state) {
            S_WALK => {
                // Helped along to the clinic.
                st[ROTX] = 0.0;
                return move(st, map, route, t);
            },
            S_USE => {
                st[WAIT] -= t.dt;
                return if (st[WAIT] <= 0.0) TREATED else 0;
            },
            S_DOWN, S_RIDE => return 0,
            else => return LOST,
        }
    }
    switch (state) {
        S_PAUSE, S_USE, S_QUEUE, S_WAIT_BUS => {
            _ = stepAside(st, map, t);
            st[WAIT] -= t.dt;
            return if (st[WAIT] <= 0.0) WAITED else 0;
        },
        S_RIDE => return 0,
        else => return move(st, map, route, t),
    }
}

/// `Visitor._stand_by`'s walking: a leader stays within a step of the one of
/// the party who is down (`down`: that guest's row).
pub fn standBy(st: []f64, down: []const f64, map: *const Map, t: *const Tick) void {
    if (stepAside(st, map, t)) return;
    const dx = down[SX] - st[SX];
    const dz = down[SZ] - st[SZ];
    const dist = @sqrt(dx * dx + dz * dz);
    if (dist > 1.6) {
        const step = @min(dist - 1.5, st[SPEED] * t.dt);
        st[SX] += dx / dist * step;
        st[SZ] += dz / dist * step;
        st[SYAW] = std.math.atan2(dx, dz);
        st[SY] = map.groundY(st[SX], st[SZ]);
    }
}

/// What `Visitor._follow` does on the ground for one who walks with a party:
/// their place beside the leader (`slot`, in the leader's frame, turned by the
/// way the leader is heading, `face`), walked to faster the further behind.
/// `st[SX..SZ]` and `st[SYAW]` are where the follower is and faces, in and
/// out. Answers MOVING while walking.
pub fn follow(st: []f64, map: *const Map, dt: f64, lead_x: f64, lead_z: f64, slot_x: f64, slot_z: f64, face: f64, top: f64, lead_yaw: f64) u16 {
    const c = @cos(face);
    const s = @sin(face);
    const tx = lead_x + slot_x * c + slot_z * s;
    const tz = lead_z - slot_x * s + slot_z * c;
    const dx = tx - st[SX];
    const dz = tz - st[SZ];
    const dist = @sqrt(dx * dx + dz * dz);
    var code: u16 = 0;
    if (dist > 10.0) {
        // Just off a bus or out of a building: rejoin at once.
        st[SX] = tx;
        st[SZ] = tz;
    } else if (dist > 0.06) {
        // The further behind, the faster: they settle into the leader's pace a
        // short step back instead of stopping and starting.
        const speed = @min(top, dist * 3.2);
        const step = @min(dist, speed * dt);
        st[SX] += dx / dist * step;
        st[SZ] += dz / dist * step;
        if (dist > 0.2) st[SYAW] = std.math.atan2(dx, dz);
        if (speed > 0.2) code |= MOVING;
    }
    if (code & MOVING == 0) st[SYAW] = lerpAngle(st[SYAW], lead_yaw, @min(1.0, dt * 4.0));
    st[SY] = map.groundY(st[SX], st[SZ]);
    return code;
}

/// `Visitor._follow` after it has copied what the leader is doing (the
/// script's, when that changes): beside the leader, whose row is `lead`.
pub fn followRow(st: []f64, lead: []const f64, map: *const Map, t: *const Tick) void {
    const aside = stepAside(st, map, t);
    var flags = int(st[FLAGS]) & ~PACING;
    if (flags & HIDDEN != 0) {
        st[SX] = lead[SX];
        st[SY] = lead[SY];
        st[SZ] = lead[SZ];
        flags = flags & ~ASIDE | (int(lead[FLAGS]) & ASIDE);
    } else if (aside) {
        if (st[SX] != st[PX] or st[SZ] != st[PZ]) flags |= PACING;
    } else {
        const top = if (int(st[STATE]) == S_FLEE) RUN_SPEED else @max(st[SPEED], lead[SPEED]) * 1.45;
        if (follow(st, map, t.dt, lead[SX], lead[SZ], st[SLOTX], st[SLOTZ], lead[HEAD], top, lead[SYAW]) & MOVING != 0) flags |= PACING;
    }
    st[FLAGS] = @floatFromInt(flags);
    st[HEAD] = st[SYAW];
}

/// The way they are heading comes round to the way they face: quickly while
/// they walk, as the way they are drawn turning does.
pub inline fn turnHead(st: []f64, t: *const Tick) void {
    const moved = st[SX] != st[PX] or st[SZ] != st[PZ];
    st[HEAD] = lerpAngle(st[HEAD], st[SYAW], if (moved) t.w9 else t.w5);
}

/// Two guests closer than `space` are eased apart, in the drawing only
/// (`ParkSim._separate`): each one's `push_to` is where its drawn place leans.
pub fn pushApart(a: []f64, b: []f64, ia: usize, ib: usize, space: f64, most: f64) void {
    var dx = a[SX] - b[SX];
    var dz = a[SZ] - b[SZ];
    const d2 = dx * dx + dz * dz;
    if (d2 >= space * space) return;
    var d = @sqrt(d2);
    const push = (space - d) * 0.5;
    if (d < 0.02) {
        // On the same spot: part them the same way every time.
        const mix = (@as(u64, ia) *% 2654435761) ^ (@as(u64, ib) *% 40503);
        const ang = @as(f64, @floatFromInt(mix % 628)) * 0.01;
        dx = @cos(ang);
        dz = @sin(ang);
        d = 1.0;
    }
    const px = dx / d * push;
    const pz = dz / d * push;
    limit(a, a[PTX] + px, a[PTZ] + pz, most);
    limit(b, b[PTX] - px, b[PTZ] - pz, most);
}
fn limit(st: []f64, x: f64, z: f64, most: f64) void {
    const len = @sqrt(x * x + z * z);
    if (len > 0.0 and most < len) {
        st[PTX] = x / len * most;
        st[PTZ] = z / len * most;
    } else {
        st[PTX] = x;
        st[PTZ] = z;
    }
}

// --- The frame ------------------------------------------------------------------

/// What `Visitor._present` does for a guest on the ground (not on a deck, a
/// seat or at play), simulated at (px, py, pz): the drawn place follows a
/// moment behind, keeping the place the crowd gave it (PLACEX, PLACEZ, exact
/// if FIRM) and clear of others (PTX, PTZ), and the legs go by the ground
/// really covered.
pub fn present(st: []f64, gait: *const Gait, map: *const Map, f: *const Frame, px: f64, py: f64, pz: f64) u16 {
    var flags = int(st[FLAGS]);
    const firm = flags & FIRM != 0;
    const yaw = st[SYAW];
    const place_x = st[PLACEX];
    const place_z = st[PLACEZ];
    const jx = px + st[PLX] - st[DX];
    const jz = pz + st[PLZ] - st[DZ];
    if (flags & DRAWN == 0 or jx * jx + jz * jz > 9.0) {
        // New here, or just off a bus or out of a building.
        flags |= DRAWN;
        st[FLAGS] = @floatFromInt(flags);
        st[PLX] = if (firm) place_x else 0.0;
        st[PLZ] = if (firm) place_z else 0.0;
        st[DX] = px + st[PLX];
        st[DY] = py;
        st[DZ] = pz + st[PLZ];
        st[DYAW] = yaw;
        st[WYAW] = yaw;
        st[PUSHX] = 0.0;
        st[PUSHZ] = 0.0;
        st[PACE] = 0.0;
        st[STRIDE] = 0.0;
        return NEW;
    }
    var code: u16 = 0;
    // The push from other guests eases in and out; none in an exact place.
    st[PUSHX] = lerp(st[PUSHX], if (firm) 0.0 else st[PTX], f.w3);
    st[PUSHZ] = lerp(st[PUSHZ], if (firm) 0.0 else st[PTZ], f.w3);
    // The place within the cell moves toward the one wanted.
    {
        const delta = f.dt * @as(f64, if (firm) 1.6 else 0.7);
        const vx = place_x - st[PLX];
        const vz = place_z - st[PLZ];
        const len = @sqrt(vx * vx + vz * vz);
        if (len <= delta or len < 0.00001) {
            st[PLX] = place_x;
            st[PLZ] = place_z;
        } else {
            st[PLX] += vx / len * delta;
            st[PLZ] += vz / len * delta;
        }
    }
    const dx = (px + st[PUSHX] + st[PLX] - st[DX]) * f.lag;
    const dz = (pz + st[PUSHZ] + st[PLZ] - st[DZ]) * f.lag;
    st[DX] += dx;
    st[DZ] += dz;
    st[DY] = if (st[PLX] * st[PLX] + st[PLZ] * st[PLZ] < 0.04) py else map.groundY(st[DX], st[DZ]);
    const dist = @sqrt(dx * dx + dz * dz);
    st[PACE] = lerp(st[PACE], dist / f.dt, f.w8);
    // Leg lengths: a child takes more, shorter steps over the same ground.
    const pace = st[PACE] / st[SCALE];
    if (pace < 0.1 or st[ROTX] != 0.0) {
        st[STRIDE] = moveToward(st[STRIDE], 0.0, f.dt * 2.5);
        code |= STAND;
    } else {
        const want = gait.swing(pace) * st[STRIDEK];
        st[STRIDE] = moveToward(st[STRIDE], want, f.dt * 2.5);
        if (dist > 0.0005) st[DYAW] = lerpAngle(st[DYAW], std.math.atan2(dx, dz), f.w9);
        st[WYAW] = st[DYAW];
        st[HEADK] = 0.0;
        st[HEADYAW] = 0.0;
        if (st[STRIDE] > 0.2) code |= WALKED;
    }
    st[PHASE] += dist * gait.cadence(@max(st[STRIDE], 0.12), st[SCALE]);
    st[WPHASE] = st[PHASE];
    return code;
}

/// `Visitor._present_deck`'s last part: one on a viewing deck (or on the way
/// up or down) is drawn a step nearer (gx, gy, gz), at the pace of the way
/// (`on_way`) or easing into the place, the legs by the ground covered. One
/// who stands turns to `turn_to` (not a number: stays as they are).
/// `stride_k`: how far this one swings the legs, of the usual.
pub fn deck(st: []f64, gait: *const Gait, dt: f64, gx: f64, gy: f64, gz: f64, on_way: bool, turn_to: f64, stride_k: f64) void {
    const tx = gx - st[DX];
    const ty = gy - st[DY];
    const tz = gz - st[DZ];
    const gap = @sqrt(tx * tx + ty * ty + tz * tz);
    // On the way the goal itself moves at walking pace: they keep up with it.
    const speed = (if (on_way) 2.2 else @min(1.0, gap * 3.0 + 0.15)) * st[SCALE];
    var dist = @min(gap, speed * dt);
    if (gap > 0.02) {
        st[DX] += tx / gap * dist;
        st[DY] += ty / gap * dist;
        st[DZ] += tz / gap * dist;
    } else {
        dist = 0.0;
    }
    st[PACE] = lerp(st[PACE], dist / @max(dt, 0.0001), 1.0 - @exp(-dt * 8.0));
    const pace = st[PACE] / st[SCALE];
    if (pace < 0.1) {
        st[STRIDE] = moveToward(st[STRIDE], 0.0, dt * 2.5);
        if (turn_to == turn_to) st[DYAW] = lerpAngle(st[DYAW], turn_to, 1.0 - @exp(-dt * 4.0));
    } else {
        st[STRIDE] = moveToward(st[STRIDE], gait.swing(@min(pace, 1.3)) * stride_k, dt * 2.5);
        if (@sqrt(tx * tx + tz * tz) > 0.03) st[DYAW] = lerpAngle(st[DYAW], std.math.atan2(tx, tz), 1.0 - @exp(-dt * 9.0));
    }
    st[PHASE] += dist * gait.cadence(@max(st[STRIDE], 0.12), st[SCALE]);
    st[WPHASE] = st[PHASE];
}

/// `Visitor._stand`: the arms settle into a pose chosen as they stop (the
/// kernel chooses: CHOOSE_POSE), and someone with a view of an animal turns
/// to it and follows it with the head. `eyes`: x, z of each animal that may
/// be watched; `center`: where the drawn members of their party are, on
/// average, when more than one is drawn.
pub fn stand(st: []f64, f: *const Frame, eyes: []const f32, center: ?[2]f64) u16 {
    var code: u16 = 0;
    const flags = int(st[FLAGS]);
    const lying = st[ROTX] != 0.0;
    if (flags & POSED == 0) {
        st[FLAGS] = @floatFromInt(flags | POSED);
        code |= CHOOSE_POSE;
    } else if (lying) {
        st[POSE] = 0.0;
    }
    const state = int(st[STATE]);
    var watching = !lying and st[STRIDE] <= 0.0 and (state == S_PAUSE or state == S_WAIT_BUS or state == S_QUEUE) and flags & DOWN == 0;
    var to_it: f64 = 0.0;
    if (watching) {
        const e = idOf(st[EYED]);
        watching = false;
        if (e >= 0 and @as(usize, @intCast(e)) * 2 + 1 < eyes.len) {
            const ex: f64 = eyes[@as(usize, @intCast(e)) * 2];
            const ez: f64 = eyes[@as(usize, @intCast(e)) * 2 + 1];
            if (ex == ex) {
                const dx = ex - st[DX];
                const dz = ez - st[DZ];
                watching = dx * dx + dz * dz < WATCH_REACH * WATCH_REACH;
                to_it = std.math.atan2(dx, dz);
            }
        }
    }
    if (watching and state == S_PAUSE) {
        // The whole body comes round to face it, unhurried.
        st[DYAW] = lerpAngle(st[DYAW], to_it, f.w22);
    } else {
        const plain = st[FACE] != st[FACE];
        var face = if (plain) st[SYAW] else st[FACE];
        if (plain and !watching and !lying and state == S_PAUSE and flags & GROUP != 0) {
            // A party that has stopped with nothing to look at turns to itself.
            if (center) |m| {
                const mx = m[0] - st[DX];
                const mz = m[1] - st[DZ];
                if (mx * mx + mz * mz > 0.04) face = std.math.atan2(mx, mz);
            }
        }
        st[DYAW] = lerpAngle(st[DYAW], face, if (face == st[SYAW]) f.w5 else f.w25);
        if (!watching and plain) st[WYAW] = lerpAngle(st[WYAW], st[SYAW], f.w5);
    }
    st[HEADK] = moveToward(st[HEADK], if (watching) 1.0 else 0.0, f.dt * 1.8);
    const want = if (watching) @max(-HEAD_TURN, @min(HEAD_TURN, wrapPi(to_it - st[DYAW]))) else 0.0;
    st[HEADYAW] = lerp(st[HEADYAW], want, f.w4);
    return code;
}

/// One guest's frame, for one the script does not draw itself and who is not
/// hidden: now and then their place is renewed (ASK_PLACE: near
/// the camera only), the place drawn follows where the simulation has them
/// (between the last two ticks by `f.alpha`), and one who stands, stands
/// (CHOOSE_POSE as they stop).
pub fn draw(st: []f64, id: usize, gait: *const Gait, map: *const Map, f: *const Frame, eyes: []const f32, center: ?[2]f64) u16 {
    var code: u16 = 0;
    var near = true;
    if (f.has_eye) {
        const ex = st[SX] - f.eye[0];
        const ey = st[SY] - f.eye[1];
        const ez = st[SZ] - f.eye[2];
        near = ex * ex + ey * ey + ez * ez <= f.far2;
    }
    if (near) {
        st[PLACE_T] -= f.dt;
        if (st[PLACE_T] <= 0.0) {
            st[PLACE_T] = PLACE_EVERY * (0.8 + 0.4 * @as(f64, @floatFromInt(id % 8)) / 8.0);
            code |= ASK_PLACE;
        }
    }
    var px = st[SX];
    var py = st[SY];
    var pz = st[SZ];
    if (f.alpha < 1.0) {
        const jx = px - st[PX];
        const jz = pz - st[PZ];
        // (A jump is not walked: off a bus, out of a building.)
        if (jx * jx + jz * jz <= 9.0) {
            px = st[PX] + jx * f.alpha;
            py = st[PY] + (py - st[PY]) * f.alpha;
            pz = st[PZ] + jz * f.alpha;
        }
    }
    const answer = present(st, gait, map, f, px, py, pz);
    if (answer & WALKED != 0) st[FLAGS] = @floatFromInt(int(st[FLAGS]) & ~POSED);
    if (answer & STAND != 0) code |= stand(st, f, eyes, center);
    return code;
}

/// Godot's `hash()` of an int: Thomas Wang's 64-to-32 mix (`hash_one_uint64`).
fn godotHash(x: i64) u32 {
    var v: u64 = @bitCast(x);
    v = (~v) +% (v << 18);
    v = v ^ (v >> 31);
    v = v *% 21;
    v = v ^ (v >> 11);
    v = v +% (v << 6);
    v = v ^ (v >> 22);
    return @truncate(v);
}

/// Crowd._frac: a fraction of the guest's park number, never the global RNG.
fn crowdFrac(n: i64, salt: i64) f64 {
    return @as(f64, @floatFromInt(godotHash(n *% 7919 +% salt) % 1000)) / 1000.0;
}

fn signf(x: f64) f64 {
    if (x > 0.0) return 1.0;
    if (x < 0.0) return -1.0;
    return 0.0;
}

/// Crowd._plain: a path cell that is not a bridge and not a bollard.
fn plainPath(map: *const Map, x: f64, z: f64) bool {
    const c = map.cellOf(x, z);
    if (!map.inBounds(c.x, c.z)) return false;
    return map.isPath(c.x, c.z) and !map.isBridge(c.x, c.z) and !map.hasBollard(c.x, c.z);
}

/// Infrequent changes passed to the guest kernel at casting, when a party
/// changes, and when a line changes. The stop count concerns drawing alone.
pub const Crowd = struct {
    number: i64 = 0,
    stops: u32 = 0,
    member: u32 = 0,
    size: u32 = 1,
    ahead: i32 = -1, // people in front of this party, -1 outside a queue
    style: enum(u8) { adult, child, senior, camera } = .adult,
    opening: bool = true, // an opening pause is still subject to the start budget
};

const Vec = @Vector(2, f32);
fn scaled(v: Vec, by: f64) Vec {
    return v * @as(Vec, @splat(@as(f32, @floatCast(by))));
}
fn position(st: []const f64) Vec {
    return .{ @floatCast(st[SX]), @floatCast(st[SZ]) };
}
fn watched(st: []const f64, targets: []const f32) ?Vec {
    const id = idOf(st[EYED]);
    if (id < 0) return null;
    const at: usize = @as(usize, @intCast(id)) * 2;
    if (at + 1 >= targets.len or std.math.isNan(targets[at])) return null;
    return .{ targets[at], targets[at + 1] };
}

/// Person's arm poses, in shader order.
const Pose = enum(u8) { none, hips, folded, point, camera, shade, behind, cheer };
fn pick(list: []const Pose, h: u32) f64 {
    return @floatFromInt(@backingInt(list[h % list.len]));
}
pub fn choosePose(st: []const f64, person: *Crowd, targets: []const f32) f64 {
    person.stops +%= 1;
    const state = int(st[STATE]);
    const flags = int(st[FLAGS]);
    if (st[ROTX] != 0.0 or state == S_DOWN or flags & DOWN != 0 or state == S_FLEE) return 0.0;
    const h = godotHash(person.number *% 31 +% @as(i64, person.stops) * 977);
    if (flags & HURRY != 0) return pick(&.{ .folded, .shade, .folded }, h);
    if (state == S_PAUSE and watched(st, targets) != null) {
        return switch (person.style) {
            .child => pick(&.{ .point, .cheer, .point, .none, .shade }, h),
            .senior => pick(&.{ .behind, .shade, .folded, .point, .none, .hips }, h),
            .camera => pick(&.{ .camera, .camera, .point, .shade }, h),
            .adult => pick(&.{ .camera, .point, .shade, .hips, .folded, .none, .camera }, h),
        };
    }
    return switch (person.style) {
        .child => pick(&.{ .none, .none, .hips }, h),
        .senior => pick(&.{ .behind, .none, .folded, .hips }, h),
        else => pick(&.{ .none, .hips, .folded, .none, .none }, h),
    };
}

/// Preserve Godot's Vector2 rounding at each step along the paving.
fn rail(st: []f64, lead: []const f64, person: Crowd, number: i64, targets: []const f32, map: *const Map) void {
    const target = watched(st, targets) orelse watched(lead, targets) orelse return;
    const from = position(lead);
    var to = target - from;
    const dist = @sqrt(to[0] * to[0] + to[1] * to[1]);
    if (dist < 3.0 or dist > WATCH_REACH or !plainPath(map, from[0], from[1])) return;
    to /= @as(Vec, @splat(dist));
    var edge: f64 = 0.0;
    while (edge < 5.0) : (edge += 0.5) {
        const q = from + scaled(to, edge + 0.5);
        if (!plainPath(map, q[0], q[1])) break;
    }
    if (edge >= 5.0) edge = 0.0;
    const back = person.style != .child and godotHash(number *% 131 +% person.member) % 3 == 0;
    const along = @max(edge - 0.2 - @as(f64, if (back) 0.6 else 0.0), -0.6);
    const side: Vec = .{ -to[1], to[0] };
    const own = (@as(f64, @floatFromInt(person.member)) - (@as(f64, @floatFromInt(person.size)) - 1.0) * 0.5) * 0.55;
    const lat = own + (crowdFrac(number, 2) - 0.5) * 2.4;
    const base = from + scaled(to, along);
    var at = base + scaled(side, lat);
    if (!plainPath(map, at[0], at[1])) {
        at = base + scaled(side, own);
        if (!plainPath(map, at[0], at[1])) at = base;
    }
    const offset = at - position(st);
    st[PLACEX] = offset[0];
    st[PLACEZ] = offset[1];
}

/// A line follows the current path from the stop for at most six cells.
/// Keep the original direction order on a tie.
fn line(st: []f64, lead: []const f64, ahead: u32, map: *const Map) void {
    const from = position(lead);
    const c = map.cellOf(from[0], from[1]);
    const cell = map.cellSize();
    const mid = scaled(.{ @as(f32, @floatFromInt(c.x)) + 0.5, @as(f32, @floatFromInt(c.z)) + 0.5 }, cell);
    const axes = [_]Vec{ .{ 1, 0 }, .{ 0, 1 }, .{ -1, 0 }, .{ 0, -1 } };
    var best = axes[0];
    var most: u32 = 0;
    for (axes) |axis| {
        var run: u32 = 0;
        while (run < 6) : (run += 1) {
            const here = mid + scaled(axis, cell * @as(f64, @floatFromInt(run + 1)));
            if (!plainPath(map, here[0], here[1])) break;
        }
        if (run > most) {
            most = run;
            best = axis;
        }
    }
    const side: Vec = .{ -best[1], best[0] };
    const per: u32 = @max(3, @as(u32, @intFromFloat((@as(f64, @floatFromInt(most)) * cell + 1.4) / 0.7)));
    const row = @min(ahead / per, 2);
    const start = mid - scaled(best, 0.6) + scaled(side, 0.5);
    const at = start + scaled(best, @as(f64, @floatFromInt(ahead % per)) * 0.7) + scaled(side, @as(f64, @floatFromInt(row)) * -0.65);
    const offset = at - position(st);
    st[PLACEX] = offset[0];
    st[PLACEZ] = offset[1];
    st[FLAGS] = @floatFromInt(int(st[FLAGS]) | FIRM);
    st[FACE] = std.math.atan2(-@as(f64, best[0]), -@as(f64, best[1]));
}

/// Place a guest in a walking lane, at a rail, or in a line.
/// Run in row order after the draw job so a follower sees the leader's place.
pub fn placeGuest(rows: []f64, slots: usize, id: usize, crowd: []const Crowd, targets: []const f32, map: *const Map) void {
    const st = rows[id * ROW ..][0..ROW];
    const person = crowd[id];
    const number = person.number;
    const child = person.style == .child;
    var lead_i: usize = id;
    const named = idOf(st[LEADER]);
    if (named >= 0) {
        const li: usize = @intCast(named);
        if (li < slots and li != id and rows.len >= (li + 1) * ROW) {
            const lf = int(rows[li * ROW + FLAGS]);
            if (lf & IN_PARK != 0 and lf & DEAD == 0) lead_i = li;
        }
    }
    const lead = rows[lead_i * ROW ..][0..ROW];
    const lead_state = int(lead[STATE]);
    const flags = int(st[FLAGS]);
    const lead_flags = int(lead[FLAGS]);
    const lead_yaw = lead[SYAW];
    const lead_time = lead[TIME];
    const lead_x = lead[SX];
    const lead_z = lead[SZ];
    const lead_px = lead[PLACEX];
    const lead_pz = lead[PLACEZ];
    st[FLAGS] = @floatFromInt(flags & ~FIRM);
    st[FACE] = std.math.nan(f64);
    st[PLACEX] = 0.0;
    st[PLACEZ] = 0.0;
    if (flags & DOWN != 0 or lead_flags & DOWN != 0 or st[ROTX] != 0.0 or int(st[STATE]) != lead_state) return;
    if (lead_state == S_PAUSE) return rail(st, lead, person, crowd[lead_i].number, targets, map);
    if (lead_state == S_QUEUE or lead_state == S_WAIT_BUS) {
        const ahead = crowd[lead_i].ahead;
        if (ahead >= 0) line(st, lead, @as(u32, @intCast(ahead)) + person.member, map);
        return;
    }
    if (lead_state != S_WALK and lead_state != S_LEAVE) return;
    const fx = @sin(lead_yaw);
    const fz = @cos(lead_yaw);
    if (lead_i != id) {
        st[PLACEX] = lead_px;
        st[PLACEZ] = lead_pz;
        if (child and lead_state == S_WALK and crowdFrac(number, 3) < 0.6) {
            const a = LANE_AHEAD * (1.0 + @sin(lead_time * 0.21 + crowdFrac(number, 4) * TAU));
            const tx = st[PLACEX] + fx * a;
            const tz = st[PLACEZ] + fz * a;
            if (plainPath(map, st[SX] + tx, st[SZ] + tz)) {
                st[PLACEX] = tx;
                st[PLACEZ] = tz;
            }
        }
        return;
    }
    if (!plainPath(map, lead_x, lead_z)) return;
    const ax = @abs(fx);
    const az = @abs(fz);
    const rx: f64 = if (ax > az) 0.0 else -signf(fz);
    const rz: f64 = if (ax > az) signf(fx) else 0.0;
    const cell = map.cellSize();
    var right: i32 = 0;
    while (right < 3 and plainPath(map, lead_x + rx * cell * @as(f64, @floatFromInt(right + 1)), lead_z + rz * cell * @as(f64, @floatFromInt(right + 1)))) right += 1;
    var left: i32 = 0;
    while (left < 3 and plainPath(map, lead_x - rx * cell * @as(f64, @floatFromInt(left + 1)), lead_z - rz * cell * @as(f64, @floatFromInt(left + 1)))) left += 1;
    const mid = @as(f64, @floatFromInt(right - left)) * LANE_HALF;
    const w = @as(f64, @floatFromInt(right + left + 1)) * LANE_HALF;
    const room: f64 = if (flags & GROUP != 0) LANE_ROOM_PARTY else LANE_ROOM_ALONE;
    const t = @min(mid + w * (0.15 + 0.6 * crowdFrac(number, 1)), mid + w - room);
    const along = @max(t, mid - w + room);
    st[PLACEX] = rx * along;
    st[PLACEZ] = rz * along;
}

/// Floats an instance in a MultiMesh buffer (VisitorRenderer.STRIDE) and a blob.
pub const INSTANCE = 20;
pub const BLOB = 12;

pub const View = struct {
    cam: [3]f64,
    reach2: f64,
    planes: []const f32, // normal x, y, z and d, four a plane
    margin: f64,
};

/// Whether guest `row` is sent to the shader, and where it is drawn.
pub fn shown(row: []const f64, view: *const View, at: *[3]f32) bool {
    const flags = int(row[FLAGS]);
    if (flags & IN_PARK == 0) return false;
    if (flags & HIDDEN != 0 and flags & BUS_WALK == 0) return false;
    const o: usize = if (flags & DRAWN != 0) DX else SX;
    const x = row[o];
    const y = row[o + 1];
    const z = row[o + 2];
    const ex = x - view.cam[0];
    const ey = y - view.cam[1];
    const ez = z - view.cam[2];
    if (ex * ex + ey * ey + ez * ez > view.reach2) return false;
    var i: usize = 0;
    while (i + 3 < view.planes.len) : (i += 4) {
        if (@as(f64, view.planes[i]) * x + @as(f64, view.planes[i + 1]) * y + @as(f64, view.planes[i + 2]) * z - @as(f64, view.planes[i + 3]) > view.margin) return false;
    }
    at.* = .{ @floatCast(x), @floatCast(y), @floatCast(z) };
    return true;
}

/// One guest's instance: the 3 x 4 transform row by row, white, and the
/// custom data (Person.custom).
pub fn instance(row: []const f64, at: [3]f32, out: []f32) void {
    const flags = int(row[FLAGS]);
    const yaw = if (flags & DRAWN != 0) row[DYAW] else row[SYAW];
    const rx = row[ROTX];
    const c = @cos(yaw);
    const s = @sin(yaw);
    const ca = @cos(rx);
    const sa = @sin(rx);
    const sf = row[SCALE];
    const wide = row[FRAME] * sf;
    out[0] = @floatCast(c * wide);
    out[1] = @floatCast(s * sa * sf);
    out[2] = @floatCast(s * ca * wide);
    out[3] = at[0];
    out[4] = 0.0;
    out[5] = @floatCast(ca * sf);
    out[6] = @floatCast(-sa * wide);
    out[7] = at[1];
    out[8] = @floatCast(-s * wide);
    out[9] = @floatCast(c * sa * sf);
    out[10] = @floatCast(c * ca * wide);
    out[11] = at[2];
    out[12] = 1.0;
    out[13] = 1.0;
    out[14] = 1.0;
    out[15] = 1.0;
    const pose = int(row[POSE]);
    const wa: i64 = int(row[WA]) | (pose << 6);
    if (row[STRIDE] <= 0.0 and row[HEADK] > 0.0) {
        out[16] = @floatCast(row[HEADYAW]);
        out[17] = @floatCast(-1.0 - row[HEADK]);
    } else {
        // fposmod(phase, TAU)
        var ph = @rem(row[WPHASE], TAU);
        if (ph < 0.0) ph += TAU;
        out[16] = @floatCast(ph);
        out[17] = @floatCast(row[STRIDE]);
    }
    out[18] = @floatCast(row[ZA]);
    out[19] = @floatFromInt(wa);
}

/// The soft shadow under a guest: a flat disk at the feet.
pub fn blob(row: []const f64, at: [3]f32, out: []f32) void {
    const flags = int(row[FLAGS]);
    const s: f32 = @floatCast(0.45 * row[SCALE]);
    @memset(out[0..BLOB], 0.0);
    out[0] = s;
    out[3] = at[0];
    out[5] = 1.0;
    out[7] = @floatCast(row[if (flags & DRAWN != 0) DY else SY] + 0.05);
    out[10] = s;
    out[11] = at[2];
}

/// The view of an exhibit from a guest's eyes. A glance that changes a
/// memory returns the animal's slot and what the guest noticed, in encounter
/// order (including for several animals of the same species). The growing
/// lists belong to the caller. No allocations per animal.
pub const ExhibitView = struct {
    const gd = @import("storage.zig").host;
    const an = @import("animals.zig");
    const dead = 1;
    const sick = 2;
    const seen = 4;
    const unhappy = 8;
    // Bits 4..6 are the spectacle (Visitor.SHOWS).
    const killed = 128;

    origin: gd.Vector3,
    eye: gd.Vector3,
    range: f64,
    seconds: f64,
    carn: f64,
    herb: f64,
    ignore: u32,
    hidden_sight: f64,
    kill_sight: f64,
    gain: f64 = 0.0,
    best: i64 = -1,
    best_gain: f64 = 0.08,
    obscured: f64,
    clear: f64,
    lines: usize = 0,

    /// Keep the distance and head point in float32, as Vector3 did.
    pub fn look(self: *ExhibitView, map: *const Map, slot: usize, d: *const an.Dino, watch: *an.Watch, pos: gd.Vector3, info: *const [5]f64) u32 {
        const x = self.origin.x - pos.x;
        const y = self.origin.y - pos.y;
        const z = self.origin.z - pos.z;
        // @sqrt takes its precision from its result type. Round the
        // length, not just the squared distance, before promoting it.
        const length: f32 = @sqrt(x * x + y * y + z * z);
        const dist: f64 = length;
        if (dist > self.range) return 0;
        const flags: u32 = @intFromFloat(info[4]);
        const carcass = d.has(spatial.DEAD);
        const ailment = @as(u32, @intFromFloat(d.dflags)) & an.DF.DF_SICK != 0;
        const concern: u32 = if (carcass) dead else if (ailment) sick else 0;
        const check = dist < 25.0 and concern & ~self.ignore != 0;
        const raw = info[1] * (1.0 - dist / self.range);
        if (!check and (carcass or raw <= 0.02)) return 0;
        var target = pos;
        target.y += @floatCast(info[3]);
        const visibility = map.sight(self.eye, target);
        self.lines += 1;
        var report: u32 = 0;
        if (check and visibility >= self.kill_sight and !(carcass and self.ignore & flags & killed != 0)) {
            report = concern;
            self.ignore |= concern;
        }
        if (carcass or raw <= 0.02) return report;

        const show = info[2];
        const weight = raw * self.seconds;
        watch.total[0] += weight;
        watch.total[1] += weight * visibility;
        watch.total[2] += weight * visibility * show;
        if (visibility < 0.5 and weight > 0.0) watch.note(map.cellOf(pos.x, pos.z));

        const strength = raw * visibility * show;
        self.gain += strength * (if (d.has(spatial.CARNIVORE)) self.carn else self.herb);
        if (strength > self.best_gain) {
            self.best_gain = strength;
            self.best = @intCast(slot);
        }
        if (raw > 0.25) {
            if (visibility < self.hidden_sight) self.obscured += self.seconds;
            if (visibility > 0.7) self.clear += self.seconds;
        }
        if (strength > 0.25) {
            report |= seen;
            if (visibility > 0.5) {
                report |= flags & 0x70;
                if (dist < 30.0) report |= flags & unhappy;
            }
        }
        return report;
    }
};

test "moving traffic uses signed velocity and each vehicle's half width" {
    const t = std.testing;
    var traffic: Traffic = .{};
    defer traffic.deinit();
    traffic.set(&.{ 14, 20, 3, -4, 1.5 }, 100);
    try t.expect(traffic.approaching(17, 16));
    try t.expect(!traffic.approaching(11, 24));
    try t.expect(traffic.approaching(18.6, 17.2)); // two meters beside the centerline
    try t.expect(!traffic.approaching(19.4, 17.8)); // three meters beside it
}
