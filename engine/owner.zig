//! Fixed-step owner. Positions are in the same metres as residents,
//! bridges, gates and viewing decks. Input is held for a bounded number
//! of ticks, so resuming the game cannot leave a movement key latched.
const std = @import("std");
const park = @import("park");
const clock = @import("clock.zig");
const decks = @import("decks.zig");
const codec = @import("visitor_codec.zig");
const Simulation = @import("simulation.zig").Simulation;
const events = @import("events.zig");
const Handle = @import("entities.zig").Handle;
const Point = decks.Point;
const dt = clock.TICK;
const needs = @import("owner_needs.zig");
const rides = @import("owner_ride.zig");
const pi = std.math.pi;
pub const Mode = enum { map, foot, room, deck, ride, drive, fly, balloon, sitting };
pub const Stance = enum { stand, crouch, prone };
pub const Input = struct {
    forward: f64 = 0,
    side: f64 = 0,
    lift: f64 = 0,
    yaw: f64 = 0,
    pitch: f64 = 0,
    running: bool = true,
    stance: Stance = .stand,
    jump: bool = false,
    ticks: u16 = 1,

    pub fn valid(i: Input) bool {
        return @abs(i.forward) <= 1 and @abs(i.side) <= 1 and @abs(i.lift) <= 1 and @abs(i.yaw) <= 100000 and @abs(i.pitch) <= 1.571 and i.ticks <= 900;
    }
};
pub const Place = struct { x: f64, z: f64, yaw: f64 = 0 };
pub const Action = union(enum) {
    place: Place,
    map,
    move: Input,
    use,
    drive,
    pilot,
    take: Handle,
    board: Handle,
    view,
    pub fn validate(action: Action) !void {
        switch (action) {
            .place => |p| if (!(@abs(p.x) <= 8192 and @abs(p.z) <= 8192 and @abs(p.yaw) <= 100000)) return error.InvalidOwnerPosition,
            .take, .board => |h| if (h.kind != .vehicle or h.generation == 0) return error.NoVehicle,
            .move => |i| if (!i.valid()) return error.InvalidOwnerMotion,
            else => {},
        }
    }
};

pub const State = struct {
    mode: Mode = .map,
    first: bool = false,
    stance: Stance = .stand,
    running: bool = true,
    dead: bool = false,
    under_deck: bool = false,
    swimming: bool = false,
    health: f64 = 1,
    bladder: f64 = 0.1,
    until_morning: u64 = 0,
    buffs: [32]Boost = @splat(.{}),

    hunger: f64 = 0.1,
    thirst: f64 = 0.1,
    energy: f64 = 1,
    x: f64 = 0,
    y: f64 = 0,
    z: f64 = 0,
    px: f64 = 0,
    py: f64 = 0,
    pz: f64 = 0,
    yaw: f64 = 0,
    pitch: f64 = 0,
    speed: f64 = 0,
    stride: f64 = 0,
    jump: f64 = 0,
    falling: f64 = 0,
    lot: u32 = 0, // On foot, a nonzero lot reserves a stop while waiting for a bus.
    vehicle: ?Handle = null,
    driver_yaw: f64 = 0,
    steering: f64 = 0,
    velocity: f64 = 0,
    climb: f64 = 0,
    deck_dist: f64 = 0,
    entrance_x: f64 = 0,
    entrance_z: f64 = 0,
    entered: u64 = 0,
    input: Input = .{ .ticks = 0 },
    stood: u64 = 0,
    spoken: u32 = 0,
    walked: f64 = 0,
    swum: f64 = 0,
    travelled: f64 = 0,
    flown: f64 = 0,
    hurt: u64 = 0,
    spared_until: u64 = 0,
    maulings: u32 = 0,
    talks: u32 = 0,
    const Boost = struct { person: ?Handle = null, expires: u64 = 0 };
    pub fn encourage(p: *State, h: Handle, now: u64) void {
        var chosen: usize = 0;
        for (&p.buffs, 0..) |*slot, i| {
            if (slot.person != null and slot.person.?.eql(h)) {
                chosen = i;
                break;
            }
            if (slot.expires < p.buffs[chosen].expires) chosen = i;
        }
        p.buffs[chosen] = .{ .person = h, .expires = now + 120 * clock.HZ };
    }
    pub fn boosted(p: *const State, h: Handle, now: u64) bool {
        for (&p.buffs) |*slot| if (slot.expires > now and slot.person != null and slot.person.?.eql(h)) return true;
        return false;
    }
    pub fn active(p: *const State) bool {
        return p.mode != .map;
    }
    pub fn exposed(p: *const State) bool {
        return (p.mode == .foot or p.mode == .sitting) and !p.dead;
    }
    pub fn eye(p: *const State) f64 {
        if (p.vehicle != null or p.mode == .sitting) return 1.27;
        return if (p.swimming) 1.42 else switch (p.stance) {
            .stand => 1.65,
            .crouch => 1.05,
            .prone => 0.38,
        };
    }
    pub fn position(p: *const State, t: f64) Point {
        return .{ p.px + (p.x - p.px) * t, p.py + (p.y - p.py) * t, p.pz + (p.z - p.pz) * t };
    }
    pub fn sync(p: *State) void {
        p.px = p.x;
        p.py = p.y;
        p.pz = p.z;
    }
    pub fn stop(p: *State) void {
        p.input = .{ .ticks = 0 };
        p.speed = 0;
    }
    pub fn write(p: *const State, w: *std.Io.Writer) !void {
        if (!std.meta.eql(p.*, State{})) try codec.put(w, p.*);
    }
    pub fn restore(bytes: []const u8, s: *const Simulation) !State {
        if (bytes.len == 0) return .{};
        var reader = std.Io.Reader.fixed(bytes);
        const p = try codec.take(State, &reader);
        const m = &park.world.get().map;
        const edge = @as(f64, @floatFromInt(m.n)) * m.cellSize();
        if (reader.bufferedLen() != 0 or !p.input.valid() or @abs(p.yaw) > 100000 or @abs(p.pitch) > 1.571 or p.entered > s.time.tick or p.hurt > s.time.tick) return error.InvalidOwner;
        if (p.until_morning != 0 and (p.mode != .room or p.until_morning <= s.time.tick or p.until_morning - s.time.tick > 144000)) return error.InvalidOwner;
        if (p.mode == .sitting and (s.isReserve() or p.lot != 0 or (!p.dead and s.time.tick - p.entered > needs.sit_ticks))) return error.InvalidOwner;
        if (p.mode == .foot and p.lot != 0 and !@import("vehicle_passenger.zig").validStop(s, &p)) return error.InvalidOwnerLot;
        if (p.mode == .room) {
            const room = @import("rooms.zig").Frame.init(s, s.buildings.get(p.lot) orelse return error.InvalidOwnerLot) orelse return error.InvalidOwnerLot;
            if (!room.contains(p.x, p.z, 0.10) or p.y != room.origin[1]) return error.InvalidOwnerPosition;
        }
        for ([_]f64{ p.bladder, p.health, p.energy, p.hunger, p.thirst }) |v| if (v < 0 or v > 1) return error.InvalidOwnerVitals;
        const extent: f64 = if (p.mode == .fly or p.mode == .ride) 123 else if (p.mode == .drive) 4 else 0;
        for ([_]f64{ p.x, p.z, p.px, p.pz, p.entrance_x, p.entrance_z }) |v| if (v < -extent or v > edge + extent) return error.InvalidOwnerPosition;
        if (@abs(p.climb) > 7.01) return error.InvalidOwnerPosition;
        if (@abs(p.y) > 1024 or @abs(p.py) > 1024 or p.jump < 0 or p.jump > 1 or @abs(p.falling) > 40 or @abs(p.speed) > 150 or @abs(p.velocity) > 150 or @abs(p.steering) > 10 or @abs(p.driver_yaw) > 100000 or p.deck_dist < 0 or p.deck_dist > 8192) return error.InvalidOwnerPosition;
        if ((p.mode == .room or p.mode == .deck or p.mode == .balloon) and s.buildings.get(p.lot) == null) return error.InvalidOwnerLot;
        if (p.mode == .drive or p.mode == .ride or p.mode == .fly) {
            const h = p.vehicle orelse return error.InvalidOwnerVehicle;
            if (h.kind != .vehicle or !s.population.?.registry.contains(h)) return error.InvalidOwnerVehicle;
            // The owner section loads before the outpost record. Its truck
            // and matching garage are checked together by survival.validate.
            if (s.isReserve() and p.mode == .drive and s.population.?.registry.read(h).?.role == .old_truck) return p;
            const duty = (s.ops.find(h) orelse return error.InvalidOwnerVehicle).duty;
            if (duty.post.lot != p.lot) return error.InvalidOwnerVehicle;
            if (duty.post.role == .helicopter) {
                if (p.mode != .fly and p.mode != .ride) return error.InvalidOwnerVehicle;
            } else {
                if (p.mode == .fly or (p.mode == .ride and !rides.canRide(duty.post.role))) return error.InvalidOwnerVehicle;
                for ([_]f64{ p.x, p.z, p.px, p.pz }) |v| if (v < -4 or v > edge + 4) return error.InvalidOwnerPosition;
            }
        } else if (p.vehicle != null) return error.InvalidOwnerVehicle;
        return p;
    }
};

fn center(x: i64, z: i64) Point {
    const pt = park.world.get().map.cellCenter(x, z);
    return .{ pt.x, pt.y, pt.z };
}
pub fn startSpot(x: f64, z: f64, prefer_path: bool) ?Point {
    const m = &park.world.get().map;
    const c = m.cellOf(x, z);
    if (!m.inBounds(c.x, c.z)) return null;
    if (!prefer_path and (m.isVisitorCell(c.x, c.z) or m.isWalkable(c.x, c.z))) {
        if (m.isBridge(c.x, c.z)) return center(c.x, c.z);
        return .{ x, m.groundY(x, z), z };
    }
    const radius: usize = if (prefer_path) 12 else 3;
    var pick: ?Point = null;
    var score: f64 = std.math.inf(f64);
    for (0..radius * 2 + 1) |j| for (0..radius * 2 + 1) |i| {
        const cx = c.x + @as(i64, @intCast(i)) - @as(i64, @intCast(radius));
        const cz = c.z + @as(i64, @intCast(j)) - @as(i64, @intCast(radius));
        if (!m.inBounds(cx, cz)) continue;
        const path = m.isVisitorCell(cx, cz);
        if (!path and !m.isWalkable(cx, cz)) continue;
        const pos = center(cx, cz);
        const d = std.math.hypot(pos[0] - x, pos[2] - z) + (if (prefer_path and !path) @as(f64, 1000) else 0);
        if (d < score) {
            pick = pos;
            score = d;
        }
    };
    return pick;
}

pub fn place(s: *Simulation, x: f64, z: f64, yaw: f64) !void {
    if (s.catalog == null or !(@abs(x) <= 8192 and @abs(z) <= 8192 and @abs(yaw) <= 100000)) return error.InvalidOwnerPosition;
    const pos = startSpot(x, z, false) orelse return error.FindOpenGround;
    const p = &s.owner;
    p.mode = .foot;
    if (s.isReserve()) p.bladder = 0;
    p.lot = 0;
    p.vehicle = null;
    p.velocity = 0;
    p.climb = 0;
    p.steering = 0;
    p.until_morning = 0;
    p.x = pos[0];
    p.y = pos[1];
    p.z = pos[2];
    p.yaw = @mod(yaw, 2 * pi);
    p.pitch = 0;
    p.under_deck = false;
    p.swimming = false;
    p.jump = 0;
    p.falling = 0;
    p.stride = 0;
    p.stance = .stand;
    p.entered = s.time.tick;
    p.stop();
    p.sync();
}

pub fn leaveLot(s: *Simulation) void {
    const p = &s.owner;
    const spot = startSpot(p.entrance_x, p.entrance_z, false) orelse startSpot(p.entrance_x, p.entrance_z, true) orelse {
        p.* = .{ .first = p.first };
        return;
    };
    place(s, spot[0], spot[2], p.yaw) catch unreachable;
}

fn tilt(p: *State, x: f64, z: f64) void {
    const m = &park.world.get().map;
    const c = m.cellOf(x, z);
    const along = m.bridge[m.index(c.x, c.z)] & park.map.BRIDGE_ALONG_Z != 0;
    const here = m.cellOf(p.x, p.z);
    const over = m.isOver(c.x, c.z);
    const road_entry = (if (along) c.x != here.x else c.z != here.z) and m.isRoad(c.x, c.z);
    p.under_deck = over and (p.under_deck or (road_entry and !m.isBridge(here.x, here.z)));
}

fn canMove(s: *const Simulation, x: f64, z: f64) bool {
    const p = &s.owner;
    return canStep(s, p.x, p.z, p.under_deck, x, z);
}

/// One axis at a time, so a diagonal cannot clip through a fence corner.
pub fn canStep(s: *const Simulation, from_x: f64, from_z: f64, under_deck: bool, x: f64, z: f64) bool {
    const m = &park.world.get().map;
    const a = m.cellOf(from_x, from_z);
    if (!m.inBounds(a.x, a.z)) return false;
    const b = m.cellOf(x, z);
    if (!m.inBounds(b.x, b.z)) return false;
    if (s.survival.outpost.truck != null and (m.isBuilt(a.x, a.z) or m.isBuilt(b.x, b.z))) {
        if (@import("survival_truck.zig").canStep(s, from_x, from_z, x, z)) |ok| return ok;
    }
    if (a.x == b.x and a.z == b.z) return true;
    if (m.isBuilt(b.x, b.z) and !m.isVisitorCell(b.x, b.z)) return false;
    if (m.isGiant(b.x, b.z)) return false;
    if (m.fenceBetween(a.x, a.z, b.x, b.z) != 0) {
        const vertical = a.x != b.x;
        if (!m.gateBetween(a.x, a.z, b.x, b.z) or s.gates.amount(@intCast(@max(a.x, b.x)), @intCast(@max(a.z, b.z)), vertical) < 0.92) return false;
    }
    if (m.isBridge(b.x, b.z) and !m.isBridge(a.x, a.z)) {
        if (m.isWater(a.x, a.z)) return false;
        const along = m.bridge[m.index(b.x, b.z)] & park.map.BRIDGE_ALONG_Z != 0;
        if (if (along) a.x != b.x else a.z != b.z) return m.isOver(b.x, b.z) and m.isRoad(b.x, b.z);
    }
    if (m.isBridge(a.x, a.z)) {
        const along = m.bridge[m.index(a.x, a.z)] & park.map.BRIDGE_ALONG_Z != 0;
        const side = if (along) a.x != b.x else a.z != b.z;
        if (under_deck) return side or m.isRoad(b.x, b.z);
        if (side and !m.isBridge(b.x, b.z)) return false;
    }
    return true;
}

fn stride(p: *State, d: f64) void {
    p.speed = d / dt;
    p.stride = @mod(p.stride + d * 3.7, 2 * pi);
    if (p.swimming) p.swum += d else p.walked += d;
}

fn foot(s: *Simulation, dx: f64, dz: f64) void {
    const p = &s.owner;
    const m = &park.world.get().map;
    s.gates.onFoot(s, p.x, p.z);
    if (dx != 0 and canMove(s, p.x + dx, p.z)) {
        tilt(p, p.x + dx, p.z);
        p.x += dx;
    }
    if (dz != 0 and canMove(s, p.x, p.z + dz)) {
        tilt(p, p.x, p.z + dz);
        p.z += dz;
    }
    const floor = if (p.under_deck) m.heightAt(p.x, p.z) else m.groundY(p.x, p.z);
    p.swimming = m.water_level - floor > 1.15;
    if (p.swimming) {
        p.jump = 0;
        p.falling = 0;
        p.stance = .stand;
    }
    if (p.jump > 0 or p.falling > 0) {
        p.jump = @max(0, p.jump + p.falling * dt - 6.5 * dt * dt);
        p.falling = if (p.jump > 0) p.falling - 13 * dt else 0;
    }
    p.y = if (p.swimming) m.water_level - 1.12 else floor + p.jump;
    stride(p, std.math.hypot(p.x - p.px, p.z - p.pz));
}

pub fn enterDeck(s: *Simulation, id: u32) !void {
    const way = decks.route(s, id) orelse return error.ClosedDeck;
    const p = &s.owner;
    const pt = way.points[0];
    if (p.mode != .foot or std.math.hypot(pt[0] - p.x, pt[2] - p.z) > 4) return error.MoveCloser;
    p.mode = .deck;
    p.lot = id;
    p.deck_dist = 0;
    p.entrance_x = p.x;
    p.entrance_z = p.z;
    p.x = pt[0];
    p.y = pt[1];
    p.z = pt[2];
    p.sync();
    p.stop();
}

fn deck(s: *Simulation, forward: f64, dx: f64, dz: f64) void {
    const p = &s.owner;
    const way = decks.route(s, p.lot) orelse return leaveLot(s);
    if (p.deck_dist >= way.total and forward >= 0) {
        if (way.canStand(.{ p.x + dx, p.y, p.z + dz })) {
            p.x += dx;
            p.z += dz;
        }
    } else {
        const dist = p.deck_dist + forward;
        if (dist < 0) return leaveLot(s);
        p.deck_dist = std.math.clamp(dist, 0, way.total);
        const pose = way.sample(p.deck_dist, false);
        p.x = pose.pos[0];
        p.y = pose.pos[1];
        p.z = pose.pos[2];
    }
    stride(p, std.math.hypot(p.x - p.px, p.z - p.pz));
}

pub fn apply(s: *Simulation, act: Action, id: u64, event: *events.Event) !void {
    try act.validate();
    const p = &s.owner;
    if (s.catalog == null) return error.GeneratedParkRequired;
    if (!p.active() and act != .place and act != .take and act != .board) return error.WalkModeRequired;
    event.kind = .owner;
    event.detail = @tagName(act);
    switch (act) {
        .place => |pos| {
            if (p.active()) return error.AlreadyWalking;
            try place(s, pos.x, pos.z, pos.yaw);
        },
        .view => p.first = !p.first,
        .map => {
            if (p.dead) return error.RespawnFirst;
            if (p.vehicle != null) try rides.leave(s);
            if (p.mode != .foot and p.mode != .deck and p.mode != .sitting) return error.ExitFirst;
            p.mode = .map;
            p.stop();
            p.lot = 0;
        },
        .move => |input| try steer(s, input),
        .take => |h| try rides.enter(s, h, false, event),
        .board => |h| try rides.enter(s, h, true, event),
        .drive => try rides.use(s, true, event),
        .pilot => try rides.pilot(s, event),
        .use => if (p.vehicle != null) try rides.use(s, false, event) else try @import("interaction.zig").apply(s, id, event),
    }
}

pub fn steer(s: *Simulation, i: Input) !void {
    if (!i.valid()) return error.InvalidOwnerMotion;
    const p = &s.owner;
    if (!p.active() or p.dead) return error.WalkModeRequired;
    if ((i.ticks != 0 and (i.forward != 0 or i.side != 0)) or i.jump) {
        if (p.mode == .sitting) p.mode = .foot;
        if (p.mode == .foot) p.lot = 0;
    }
    p.input = i;
    p.yaw = @mod(i.yaw, 2 * pi);
    p.pitch = i.pitch;
    p.running = i.running and @import("survival.zig").canRun(s);
    p.stance = if (p.swimming or p.vehicle != null) .stand else i.stance;
    if (i.jump and p.mode == .foot and p.stance == .stand and !p.swimming and p.jump == 0) p.falling = 4.2;
}

pub fn advance(s: *Simulation) !void {
    const p = &s.owner;
    if (!p.active()) return;
    if (p.dead) {
        if (!s.isReserve()) @import("interaction.zig").recover(s);
        return;
    }
    p.sync();
    if (!s.isReserve()) needs.tick(p);
    if (p.mode == .sitting) {
        p.stop();
        if (p.energy >= 1 or s.time.tick - p.entered >= needs.sit_ticks) p.mode = .foot;
        return;
    }
    if (p.until_morning > 0) {
        if (s.time.tick >= p.until_morning) p.until_morning = 0;
        p.stop();
        return;
    }
    if (s.story.talk != null) {
        p.stop();
        return;
    }
    if (p.vehicle != null) {
        rides.advance(s);
        p.input.ticks -|= 1;
        return;
    }
    p.stood += 1;
    const i = p.input;
    const f = if (i.ticks > 0) i.forward else 0;
    const side = if (i.ticks > 0) i.side else 0;
    p.input.ticks -|= 1;
    const speed: f64 = if (p.swimming) (if (p.running) @as(f64, 2) else 1.3) else switch (p.stance) {
        .stand => if (p.running) @as(f64, 5.5) else 1.6,
        .crouch => 1.1,
        .prone => 0.45,
    };
    const delta = dt * speed * @import("survival.zig").pace(s) / @max(1, std.math.hypot(f, side));
    const dx = (@sin(p.yaw) * f - @cos(p.yaw) * side) * delta;
    const dz = (@cos(p.yaw) * f + @sin(p.yaw) * side) * delta;
    switch (p.mode) {
        .foot => foot(s, dx, dz),
        .room => {
            @import("rooms.zig").move(s, dx, dz);
            stride(p, std.math.hypot(p.x - p.px, p.z - p.pz));
        },
        .balloon => @import("interaction.zig").float(s),
        .deck => deck(s, f * delta, dx, dz),
        else => {},
    }
}

pub fn inspect(s: *const Simulation, out: *std.Io.Writer) !void {
    const p = &s.owner;
    try out.print("OWNER mode={s} first={} stance={s} x={d:.3} y={d:.3} z={d:.3} yaw={d:.3} speed={d:.2} swimming={} walked={d:.2} swum={d:.2} lot={d} health={d:.3}\n", .{ @tagName(p.mode), p.first, @tagName(p.stance), p.x, p.y, p.z, p.yaw, p.speed, p.swimming, p.walked, p.swum, p.lot, p.health });
    if (!s.isReserve() and p.active()) try out.print("NEEDS food={d:.4} drink={d:.4} restroom={d:.4} energy={d:.4}\n", .{ 1 - p.hunger, 1 - p.thirst, 1 - p.bladder, p.energy });
}
