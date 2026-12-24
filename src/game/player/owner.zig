//! Fixed-step owner. Positions are in the same metres as residents,
//! bridges, gates and viewing decks. Input is held for a bounded number
//! of ticks, so resuming the game cannot leave a movement key latched.
const std = @import("std");
const park = @import("park");
const clock = @import("../../integration/clock.zig");
const decks = @import("../buildings/decks.zig");
const codec = @import("../visitors/visitor_codec.zig");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const events = @import("../simulation/events.zig");
const Handle = @import("../simulation/entities.zig").Handle;
const Point = decks.Point;
const dt = clock.TICK;
const needs = @import("owner_needs.zig");
const rides = @import("owner_ride.zig");
const terrain = @import("owner_terrain.zig");
const pi = std.math.pi;
const walk_speed = 1.6;
const crouch_speed = 1.1;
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
    /// A played dinosaur's sprint. Its row keeps it (`DF_SPRINT`), so the
    /// saved input does not.
    sprint: bool = false,
    pub const unsaved = .{"sprint"};

    // Aiming caps standing movement at the crouching pace without lowering
    // the player's eyes. Keep the cap in both axes of the recorded input.
    pub fn aim(i: *Input) void {
        i.running = false;
        if (i.stance != .stand) return;
        const mag = std.math.hypot(i.forward, i.side);
        const limit = crouch_speed / walk_speed;
        if (mag <= limit) return;
        i.forward *= limit / mag;
        i.side *= limit / mag;
    }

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
    // Rotor start runs in real control steps, including deliberate flight
    // during pause. The boarding tick remains a stable identity for the gun.
    rotor_wait: u8 = 0,
    // A park or reserve animal the player has taken over. Written after
    // the other fields so older saves still read.
    animal: @import("played_animal.zig").State = .{},
    // What a played flyer swoops on, carries or has dropped. Written
    // last, only when there is one.
    grip: @import("played_swoop.zig").Grip = .{},
    // The played animal's call while it is in the air, also in a
    // mission. Written last, only while there is one.
    call: @import("../dinosaurs/calls.zig").Call = .{},
    const Boost = struct { person: ?Handle = null, expires: u64 = 0 };
    /// A boost lasts until `expires`, the end of the game day
    /// (`staff_effort.dayEnd`). Talking again the same day changes nothing.
    pub fn encourage(p: *State, h: Handle, expires: u64) void {
        var chosen: usize = 0;
        for (&p.buffs, 0..) |*slot, i| {
            if (slot.person != null and slot.person.?.eql(h)) {
                chosen = i;
                break;
            }
            if (slot.expires < p.buffs[chosen].expires) chosen = i;
        }
        p.buffs[chosen] = .{ .person = h, .expires = expires };
    }
    pub fn boosted(p: *const State, h: Handle, now: u64) bool {
        for (&p.buffs) |*slot| if (slot.expires > now and slot.person != null and slot.person.?.eql(h)) return true;
        return false;
    }
    pub fn active(p: *const State) bool {
        return p.mode != .map;
    }
    /// On the open ground, also under a tower's deck.
    pub fn grounded(p: *const State) bool {
        return p.mode == .foot or (p.mode == .deck and p.under_deck);
    }
    pub fn exposed(p: *const State) bool {
        return (p.grounded() or p.mode == .sitting) and !p.dead and p.until_morning == 0;
    }
    // The chase camera and the unaimed rifle share this focus point
    // and direction. Retracting the boom does not move the focus.
    pub fn chaseDrop(p: *const State) f64 {
        return if (p.swimming) 0.12 else 0.22;
    }
    pub fn chasePitch(p: *const State) f64 {
        return std.math.clamp(p.pitch - 0.22, -1.47, 1.32);
    }
    pub fn eye(p: *const State) f64 {
        if (p.vehicle != null or p.mode == .sitting) return 1.27;
        if (p.mode == .balloon) return 1.61;
        // The swim rig floats 1.12 m below the surface. Its eyes clear it by 27 cm.
        return if (p.swimming) 1.39 else switch (p.stance) {
            .stand => 1.65,
            .crouch => 1.05,
            .prone => 0.38,
        };
    }
    /// On the ground or in the water the owner's head leads the hips.
    /// Both camera and weapon use this origin. Stop the reach before
    /// crossing a wall, a fence or rising ground when facing cover.
    pub fn eyeAt(p: *const State, base: Point) Point {
        const root = base + Point{ 0, p.eye(), 0 };
        if (p.mode != .foot or (!p.swimming and p.stance != .prone)) return root;
        const reach: f64 = if (p.swimming) 1.5 else 1.3;
        const m = &park.world.get().map;
        const dx = @sin(p.yaw);
        const dz = @cos(p.yaw);
        var cell = m.cellOf(root[0], root[2]);
        var clear = root;
        var i: usize = 1;
        while (i <= 16) : (i += 1) {
            const d = @as(f64, @floatFromInt(i)) * 0.1;
            const x = root[0] + dx * d;
            const z = root[2] + dz * d;
            const next = m.cellOf(x, z);
            if (!m.inBounds(next.x, next.z)) break;
            if (!next.eql(cell) and (m.fenced(cell.x, cell.z, next.x, next.z) or m.isBuilt(next.x, next.z) or m.isGiant(next.x, next.z))) break;
            const ground = if (p.under_deck) m.heightAt(x, z) else m.groundY(x, z);
            if (ground + 0.12 > root[1]) break;
            if (d > reach) return root + Point{ dx * reach, 0, dz * reach };
            clear = root + Point{ dx * (d - 0.1), 0, dz * (d - 0.1) };
            cell = next;
        }
        return clear;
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
        if (std.meta.eql(p.*, State{})) return;
        inline for (@typeInfo(State).@"struct".field_names) |field| {
            if (comptime std.mem.eql(u8, field, "rotor_wait") or std.mem.eql(u8, field, "animal") or std.mem.eql(u8, field, "grip") or std.mem.eql(u8, field, "call")) continue;
            try codec.put(w, @field(p, field));
        }
        if (p.mode == .fly) {
            try w.writeAll("ROTR");
            try w.writeByte(p.rotor_wait);
        }
        if (p.animal.kind != .none) {
            try w.writeAll("ANML");
            try codec.put(w, p.animal);
        }
        if (p.grip.phase != .none or p.grip.flyer != null) {
            try w.writeAll("GRIP");
            try codec.put(w, p.grip);
        }
        if (p.call.tick != 0) {
            try w.writeAll("CALL");
            try codec.put(w, p.call);
        }
    }
    pub fn restore(bytes: []const u8, s: *const Simulation) !State {
        if (bytes.len == 0) return .{};
        var reader = std.Io.Reader.fixed(bytes);
        var p = State{};
        inline for (@typeInfo(State).@"struct".field_names) |field| {
            if (comptime std.mem.eql(u8, field, "rotor_wait") or std.mem.eql(u8, field, "animal") or std.mem.eql(u8, field, "grip") or std.mem.eql(u8, field, "call")) continue;
            @field(p, field) = try codec.take(@TypeOf(@field(p, field)), &reader);
        }
        if (p.mode == .fly) {
            const motor = @import("owner_motor.zig");
            if (reader.bufferedLen() == 0) {
                // Earlier saves measured spin-up from the boarding tick.
                const elapsed = s.time.tick -| p.entered;
                p.rotor_wait = @intCast((motor.spool -| elapsed) * motor.substeps);
            } else {
                if (!std.mem.eql(u8, try reader.take(4), "ROTR")) return error.InvalidOwner;
                p.rotor_wait = try reader.takeByte();
                if (p.rotor_wait > motor.spool * motor.substeps) return error.InvalidOwner;
            }
        }
        if (reader.bufferedLen() >= 4 and std.mem.eql(u8, try reader.peek(4), "ANML")) {
            reader.toss(4);
            p.animal = try codec.take(@TypeOf(p.animal), &reader);
            if (p.animal.kind == .none) return error.InvalidOwner;
        }
        if (reader.bufferedLen() >= 4 and std.mem.eql(u8, try reader.peek(4), "GRIP")) {
            reader.toss(4);
            p.grip = try codec.take(@TypeOf(p.grip), &reader);
            if (!p.grip.valid() or (p.grip.phase == .none and p.grip.flyer == null)) return error.InvalidOwner;
        }
        if (reader.bufferedLen() >= 4 and std.mem.eql(u8, try reader.peek(4), "CALL")) {
            reader.toss(4);
            p.call = try codec.take(@TypeOf(p.call), &reader);
            if (p.call.tick == 0 or !p.call.valid(s.time.tick)) return error.InvalidOwner;
        }
        const m = &park.world.get().map;
        const edge = @as(f64, @floatFromInt(m.n)) * m.cellSize();
        if (reader.bufferedLen() != 0 or !p.input.valid() or @abs(p.yaw) > 100000 or @abs(p.pitch) > 1.571 or p.entered > s.time.tick or p.hurt > s.time.tick) return error.InvalidOwner;
        // Briefly, the Zig preview could save inside a food stand or
        // leave a sleeping owner in the hotel lobby. Both now belong
        // outside at the original entrance. Keep the wake-up tick.
        if (p.mode == .room) {
            const lot = s.buildings.get(p.lot) orelse return error.InvalidOwnerLot;
            const def = lot.definition((s.catalog orelse return error.InvalidOwnerLot).data());
            const counter = std.mem.eql(u8, def.id, "food_stand") and p.until_morning == 0;
            if (counter or (def.kind == .resort and p.until_morning != 0)) {
                if (p.y != -90 or p.dead or p.vehicle != null or p.entrance_x < 0 or p.entrance_z < 0 or
                    p.entrance_x >= edge or p.entrance_z >= edge) return error.InvalidOwnerPosition;
                const pos = startSpot(p.entrance_x, p.entrance_z, false) orelse return error.InvalidOwnerPosition;
                standAt(&p, pos, p.yaw, s.time.tick);
            }
        }
        if (p.until_morning != 0) {
            const data = if (s.catalog) |*catalog| catalog.data() else return error.InvalidOwner;
            const day = @import("../economy/economy.zig").dayTicks(data);
            if (p.mode != .foot or p.lot != 0 or p.dead or s.isReserve() or p.until_morning != (s.time.tick / day + 1) * day) return error.InvalidOwner;
        }
        if (p.mode == .sitting and (s.isReserve() or p.lot != 0 or (!p.dead and s.time.tick - p.entered > needs.sit_ticks))) return error.InvalidOwner;
        if (p.mode == .foot and p.lot != 0 and !@import("../vehicles/vehicle_passenger.zig").validStop(s, &p)) return error.InvalidOwnerLot;
        if (p.mode == .room) {
            const room = @import("../buildings/rooms.zig").Frame.init(s, s.buildings.get(p.lot) orelse return error.InvalidOwnerLot) orelse return error.InvalidOwnerLot;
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
    if (s.isReserve()) p.bladder = 0;
    p.until_morning = 0;
    standAt(p, pos, yaw, s.time.tick);
}

fn standAt(p: *State, pos: Point, yaw: f64, tick: u64) void {
    p.mode = .foot;
    p.lot = 0;
    p.vehicle = null;
    p.velocity = 0;
    p.climb = 0;
    p.steering = 0;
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
    p.entered = tick;
    p.rotor_wait = 0;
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

pub const canStep = terrain.stockStep;

fn stride(p: *State, d: f64) void {
    p.speed = d / dt;
    p.stride = @mod(p.stride + d * 3.7, 2 * pi);
    if (p.swimming) p.swum += d else p.walked += d;
}

// OwnerBody.update used the same crawl blend as the rig. Sample it
// even in first person so changing camera cannot clean the clothes.
pub const Clothing = struct {
    mud: f64 = 0,
    prone: f64 = 0,

    fn update(c: *Clothing, p: *const State, depth: f64) void {
        c.prone = std.math.clamp(c.prone + if (p.stance == .prone) dt * 2.2 else -dt * 2.2, 0, 1);
        const crawling: f64 = if (c.prone > 0.5 and p.speed > 0.1) 0.08 else 0;
        const wading: f64 = if (depth > 0.05 and !p.swimming) 0.15 else 0;
        c.mud = std.math.clamp(c.mud + dt * (crawling + wading) - dt / 600, 0, 1);
        if (p.swimming) c.mud = @max(0, c.mud - dt * 0.2);
    }
};

fn foot(s: *Simulation, dx: f64, dz: f64) void {
    const p = &s.owner;
    const m = &park.world.get().map;
    s.gates.onFoot(s, p.x, p.z);
    const to = terrain.walk(s, .{ .x = p.x, .z = p.z, .under_deck = p.under_deck }, dx, dz, false);
    p.x = to.x;
    p.z = to.z;
    p.under_deck = to.under_deck;
    const floor = if (p.under_deck) m.heightAt(p.x, p.z) else m.groundY(p.x, p.z);
    const water = terrain.depth(m, to);
    p.swimming = water > terrain.swim_depth;
    if (water > 0.3) p.stance = .stand;
    if (p.swimming) {
        p.jump = 0;
        p.falling = 0;
    }
    if (p.jump > 0 or p.falling > 0) {
        p.jump = @max(0, p.jump + p.falling * dt - 6.5 * dt * dt);
        p.falling = if (p.jump > 0) p.falling - 13 * dt else 0;
    }
    p.y = if (p.swimming) m.waterY(p.x, p.z) - 1.12 else floor + p.jump;
    stride(p, std.math.hypot(p.x - p.px, p.z - p.pz));
    s.clothing.update(p, water);
}

pub fn enterDeck(s: *Simulation, id: u32) !void {
    const way = decks.route(s, id) orelse return error.ClosedDeck;
    const p = &s.owner;
    const pt = @import("owner_deck.zig").threshold(&way, p.x, p.z);
    if (p.mode != .foot or std.math.hypot(pt[0] - p.x, pt[2] - p.z) > 4) return error.MoveCloser;
    // The key reaches no farther through a fence than his feet do.
    if (@import("owner_deck.zig").isTower(way.kind)) {
        const m = &park.world.get().map;
        var a = m.cellOf(p.x, p.z);
        for (1..17) |i| {
            const k = @as(f64, @floatFromInt(i)) / 16;
            const b = m.cellOf(std.math.lerp(p.x, pt[0], k), std.math.lerp(p.z, pt[2], k));
            if (!a.eql(b) and m.fenced(a.x, a.z, b.x, b.z)) return error.MoveCloser;
            a = b;
        }
    }
    board(p, id, pt);
    p.under_deck = @import("owner_deck.zig").onGround(p, &way);
    p.sync();
    p.stop();
}

fn board(p: *State, id: u32, pt: Point) void {
    p.mode = .deck;
    p.lot = id;
    p.deck_dist = 0;
    p.entrance_x = p.x;
    p.entrance_z = p.z;
    p.x = pt[0];
    p.y = pt[1];
    p.z = pt[2];
}

fn deck(s: *Simulation, dx: f64, dz: f64) void {
    const p = &s.owner;
    const way = decks.route(s, p.lot) orelse return leaveLot(s);
    const walkway = @import("owner_deck.zig");
    const from = p.*;
    // Out from under a tower he meets the same fences and walls as on the
    // open ground. Slide along one instead of stopping dead.
    for ([_][2]f64{ .{ dx, dz }, .{ dx, 0 }, .{ 0, dz } }) |d| {
        if (walkway.move(p, &way, d[0], d[1])) break;
        const tower = walkway.isTower(way.kind);
        if (tower and !terrain.ownerStep(s, from.x, from.z, p.x, p.z)) {
            p.* = from;
            continue;
        }
        // Walked back out: stand where he stepped off.
        const m = &park.world.get().map;
        const pos = if (tower) Point{ p.x, m.groundY(p.x, p.z), p.z } else startSpot(p.x, p.z, false) orelse return leaveLot(s);
        p.mode = .foot;
        p.lot = 0;
        p.x = pos[0];
        p.y = pos[1];
        p.z = pos[2];
        p.under_deck = false;
        break;
    }
    if (p.mode == .deck) p.under_deck = walkway.onGround(p, &way);
    stride(p, std.math.hypot(p.x - p.px, p.z - p.pz));
}

/// Walking into a deck's or tunnel's way from the open ground steps onto
/// it, as 0.3.1's Walkway did. The use key still enters from nearby.
fn walkIn(s: *Simulation, dx: f64, dz: f64) bool {
    const p = &s.owner;
    if (p.swimming or p.jump > 0 or p.stance == .prone or (dx == 0 and dz == 0)) return false;
    const m = &park.world.get().map;
    const cell = m.cellSize();
    const data = s.catalog.?.data();
    for (s.buildings.rows.items) |e| {
        if (e.ready > s.time.tick or e.broken) continue;
        const kind = e.definition(data).kind;
        if (kind != .dome_entrance and decks.level(kind) == null) continue;
        if (kind == .dome) continue;
        const width, const depth = e.size(data);
        const x0 = cell * @as(f64, @floatFromInt(e.site.x));
        const z0 = cell * @as(f64, @floatFromInt(e.site.z));
        const x1 = x0 + cell * @as(f64, @floatFromInt(width));
        const z1 = z0 + cell * @as(f64, @floatFromInt(depth));
        if (p.x < x0 - 4 or p.z < z0 - 4 or p.x > x1 + 4 or p.z > z1 + 4) continue;
        const way = decks.route(s, e.id) orelse continue;
        const walkway = @import("owner_deck.zig");
        switch (walkway.entering(&way, p.x, p.z, dx, dz) orelse continue) {
            .at => |pt| {
                if (walkway.isTower(way.kind)) {
                    const a = m.cellOf(p.x, p.z);
                    const b = m.cellOf(pt[0], pt[2]);
                    if (m.fenced(a.x, a.z, b.x, b.z)) continue;
                }
                board(p, e.id, pt);
                p.under_deck = walkway.onGround(p, &way);
                stride(p, std.math.hypot(p.x - p.px, p.z - p.pz));
            },
            .toward => |d| foot(s, d[0], d[1]),
        }
        return true;
    }
    return false;
}

pub fn apply(s: *Simulation, act: Action, id: u64, event: *events.Event) !void {
    try act.validate();
    const p = &s.owner;
    if (s.catalog == null) return error.GeneratedParkRequired;
    if (!p.active() and act != .place and act != .take and act != .board) return error.WalkModeRequired;
    if (p.until_morning != 0) switch (act) {
        .use, .view, .move => {},
        else => return error.WakeFirst,
    };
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
            if (p.vehicle) |h| {
                if (s.population.?.registry.read(h)) |e| {
                    if (p.mode == .ride and e.role == .bus) {
                        // Switching views releases the spare seat immediately.
                        // No pedestrian needs to be placed in the street.
                        p.vehicle = null;
                        p.velocity = 0;
                        p.mode = .map;
                        p.lot = 0;
                        p.stop();
                        p.sync();
                        return;
                    }
                    rides.leaveForMap(s) catch {
                        rides.handBackForMap(s);
                        p.vehicle = null;
                        @import("interaction.zig").alight(s);
                    };
                } else {
                    p.vehicle = null;
                    @import("interaction.zig").alight(s);
                }
            }
            // Return to the park above the same door used to enter the room.
            if (p.mode == .room and !s.survival.life.asleep and s.story.talk == null) {
                leaveLot(s);
                if (!p.active()) return;
            }
            if (p.mode == .balloon) @import("interaction.zig").alight(s);
            if (p.mode != .foot and p.mode != .deck and p.mode != .sitting) {
                leaveLot(s);
                if (!p.active()) return;
            }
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
    if (p.until_morning != 0) return;
    if ((i.ticks != 0 and (i.forward != 0 or i.side != 0)) or i.jump) {
        if (p.mode == .sitting) p.mode = .foot;
        if (p.mode == .foot) p.lot = 0;
    }
    p.input = i;
    p.yaw = @mod(i.yaw, 2 * pi);
    p.pitch = i.pitch;
    p.running = i.running and @import("../survival/survival.zig").canRun(s);
    p.stance = if (p.swimming or p.vehicle != null) .stand else i.stance;
    if (i.jump and p.mode == .foot and p.stance == .stand and !p.swimming and p.jump == 0) p.falling = 4.2;
}

pub fn advance(s: *Simulation, drive_rate: u8) !void {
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
        if (s.time.tick >= p.until_morning) {
            p.until_morning = 0;
            p.energy = 1;
        }
        p.stop();
        return;
    }
    if (s.story.talk != null) {
        p.stop();
        return;
    }
    if (p.vehicle != null) {
        rides.advance(s, drive_rate);
        p.input.ticks -|= 1;
        return;
    }
    p.stood += 1;
    const i = p.input;
    const f = if (i.ticks > 0) i.forward else 0;
    const side = if (i.ticks > 0) i.side else 0;
    p.input.ticks -|= 1;
    const speed: f64 = if (p.swimming) (if (p.running) @as(f64, 2) else 1.3) else switch (p.stance) {
        .stand => if (p.running) @as(f64, terrain.run_speed) else walk_speed,
        .crouch => crouch_speed,
        .prone => 0.45,
    };
    const delta = dt * speed * @import("../survival/survival.zig").pace(s) / @max(1, std.math.hypot(f, side));
    const dx = (@sin(p.yaw) * f - @cos(p.yaw) * side) * delta;
    const dz = (@cos(p.yaw) * f + @sin(p.yaw) * side) * delta;
    switch (p.mode) {
        .foot => if (!walkIn(s, dx, dz)) foot(s, dx, dz),
        .room => {
            @import("../buildings/rooms.zig").move(s, dx, dz);
            stride(p, std.math.hypot(p.x - p.px, p.z - p.pz));
        },
        .balloon => @import("interaction.zig").float(s),
        .deck => deck(s, dx, dz),
        else => {},
    }
    if (p.mode == .room or p.mode == .deck) s.clothing.update(p, 0);
}

pub fn inspect(s: *const Simulation, out: *std.Io.Writer) !void {
    const p = &s.owner;
    try out.print("OWNER mode={s} first={} stance={s} x={d:.3} y={d:.3} z={d:.3} yaw={d:.3} speed={d:.2} swimming={} walked={d:.2} swum={d:.2} lot={d} health={d:.3}\n", .{ @tagName(p.mode), p.first, @tagName(p.stance), p.x, p.y, p.z, p.yaw, p.speed, p.swimming, p.walked, p.swum, p.lot, p.health });
    if (!s.isReserve() and p.active()) try out.print("NEEDS food={d:.4} drink={d:.4} restroom={d:.4} energy={d:.4}\n", .{ 1 - p.hunger, 1 - p.thirst, 1 - p.bladder, p.energy });
}
