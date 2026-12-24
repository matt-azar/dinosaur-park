//! Poses that can change the outcome of a shot run on the simulation
//! clock. Keep a small working set around the player's view. Other animals
//! still use their full geometry, settled in their current activity.
const std = @import("std");
const bite = @import("../game/dinosaurs/bite.zig");
const strike = @import("../game/dinosaurs/strike.zig");
const riding = @import("../game/dinosaurs/riding.zig");
const lurker = @import("../game/wildlife/lurker.zig");
const park = @import("park");
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const target = @import("../game/wildlife/wild_target.zig");
const skins = @import("wild_skin.zig");
const rig = @import("animation/dino_rig.zig");
const art = @import("../core/assets/model_data.zig");
const bounds = @import("rendering/bounds.zig");
const codec = @import("../game/visitors/visitor_codec.zig");
const dt = @import("../integration/clock.zig").TICK;
const alloc = park.storage.host.allocator;
const max_poses = 24;
const Mat = art.Mat4;

const Actor = struct {
    number: u32,
    start: rig.State = .{},
    current: rig.State = .{},
};

pub const Cache = struct {
    models: skins.Library = .{},
    active: std.ArrayList(Actor) = .empty,

    pub fn deinit(c: *Cache) void {
        c.models.deinit();
        c.active.deinit(alloc);
        c.* = .{};
    }
    pub fn write(c: *const Cache, w: *std.Io.Writer) !void {
        if (c.active.items.len == 0) return;
        try w.writeAll("POSE");
        try w.writeByte(@intCast(c.active.items.len));
        for (c.active.items) |*a| {
            try codec.put(w, a.number);
            try codec.put(w, a.current);
        }
    }
    pub fn restore(c: *Cache, r: *std.Io.Reader) !void {
        if (r.bufferedLen() == 0) return;
        if (!std.mem.eql(u8, try r.take(4), "POSE")) return error.InvalidTargetPoses;
        const count = try r.takeByte();
        if (count == 0 or count > max_poses) return error.InvalidTargetPoses;
        try c.active.ensureTotalCapacityPrecise(alloc, count);
        for (0..count) |_| {
            const number = try codec.take(u32, r);
            const value = try codec.take(rig.State, r);
            if (c.find(number) != null or !bounded(value)) return error.InvalidTargetPoses;
            c.active.appendAssumeCapacity(.{ .number = number, .current = value, .start = value });
        }
    }
    fn bounded(value: anytype) bool {
        const T = @TypeOf(value);
        switch (@typeInfo(T)) {
            .float => return @abs(value) <= 1e12,
            .optional => if (value) |v| return bounded(v),
            .array => for (value) |elem| if (!bounded(elem)) return false,
            .@"struct" => |s| inline for (s.field_names) |name| {
                if (!bounded(@field(value, name))) return false;
            },
            else => {},
        }
        return true;
    }
    fn find(c: *const Cache, number: u32) ?*const Actor {
        for (c.active.items) |*a| if (a.number == number) return a;
        return null;
    }
    pub fn start(c: *const Cache, number: u32) ?rig.State {
        const actor = c.find(number) orelse return null;
        return actor.start;
    }
};

fn model(s: *Sim, i: usize) !*skins.Mesh {
    const b = &s.population.?.herd;
    const bio = &b.plans[i].wild;
    const species = &s.catalog.?.data().species[bio.species];
    return s.survival.poses.models.get(bio.kind, species.model);
}

/// Load the hit model of every species that lives here, as the park opens.
/// Each takes about 25 ms, and the first step on foot would load all those
/// in view. A species that arrives later still loads when first needed.
/// Nothing in the simulation depends on whether a model is loaded yet.
pub fn prepare(s: *Sim) !void {
    if (s.catalog == null) return;
    const b = &(s.population orelse return).herd;
    for (b.kernel.d_live, 0..) |live, i| if (live != 0) {
        _ = try model(s, i);
    };
}

const Registry = @import("../game/simulation/entities.zig").Registry;
const geo = @import("rendering/mesh.zig");

fn eyes(e: anytype, height: f64) art.Vec {
    return .{ @floatCast(e.x), @floatCast(e.y + height), @floatCast(e.z) };
}

/// Dinosaur._interest prioritizes overhead flight, the owner on foot,
/// traffic and walkers. Bound guest work even in a full park. Sample the
/// same cohort throughout a glance, without touching the simulation RNG.
/// Guests in a viewing dome come last, through the glass, when no walker
/// is nearer and the floor is in sight.
fn interest(reg: *const Registry, at: art.Vec, player: ?art.Vec, seed: usize, domes: []const Spot) ?art.Vec {
    var best = player;
    var limit: f32 = 45 * 45;
    for (0..reg.slots(.vehicle)) |i| {
        const e = reg.read(reg.handle(.vehicle, i) orelse continue).?;
        if (!e.visible) continue;
        const gap = geo.sub(eyes(e, 0), at);
        const d = geo.dot(gap, gap);
        if (e.role == .helicopter and gap[1] > 6 and d < 110 * 110) return eyes(e, 1.6);
        if (player == null and d < limit and e.vx * e.vx + e.vz * e.vz > 1) {
            limit = d;
            best = eyes(e, 1.6);
        }
    }
    if (best != null) return best;
    const total = reg.slots(.guest);
    limit = 28 * 28;
    for (0..@min(total, 96)) |i| {
        const row = (seed +% i) % total;
        const e = reg.read(reg.handle(.guest, row) orelse continue).?;
        if (!e.visible or e.vehicle != null) continue;
        const gap = geo.sub(eyes(e, 0), at);
        const d = geo.dot(gap, gap);
        if (d < limit) {
            limit = d;
            best = eyes(e, 1.6);
        }
    }
    var glass: ?art.Vec = null;
    for (domes) |spot| {
        const eye: art.Vec = .{ @floatCast(spot.x), @floatCast(spot.y), @floatCast(spot.z) };
        const gap = geo.sub(eye, at);
        const d = gap[0] * gap[0] + gap[2] * gap[2];
        if (d >= limit) continue;
        limit = d;
        glass = eye;
    }
    if (glass) |eye| {
        const point = @import("../game/visitors/visitor_viewing.zig").point;
        const m = &park.world.get().map;
        if (m.sight(point(at[0], at[1] + 2, at[2]), point(eye[0], eye[1], eye[2])) >= 0.5) return eye;
    }
    return best;
}

const Spot = @import("../game/buildings/dome_guests.zig").Spot;

/// What an animal the player stalks with keeps its eyes on: the nearest
/// live prey ahead of it.
fn quarry(k: *park.animals.Animals, i: usize) ?art.Vec {
    const sp = park.spatial;
    const d = k.dinoRow(i);
    var best: f64 = 45;
    var found: ?art.Vec = null;
    var near = k.index.near(d.x, d.z, best);
    while (near.next()) |e| {
        const dino = e.kind() == sp.DINO;
        if (e.flags & (sp.DEAD | sp.CARRIED | sp.GONE) != 0 or (dino and (e.row() == i or e.flags & sp.CARNIVORE != 0))) continue;
        const x = e.x - d.x;
        const z = e.z - d.z;
        const gap = std.math.hypot(x, z);
        if (gap >= best or x * @sin(d.heading) + z * @cos(d.heading) < 0.5 * gap) continue;
        const at = if (dino)
            eyes(k.dinoAt(@intCast(e.row())) orelse continue, 1)
        else
            eyes(k.stockAt(@intCast(e.row())) orelse continue, 1);
        best = gap;
        found = at;
    }
    return found;
}

fn focus(s: *const Sim, i: usize, base: art.Vec, near: bool) ?art.Vec {
    const pop = &s.population.?;
    const k = pop.herd.kernel;
    const d = k.dinoRow(i);
    if (d.has(park.spatial.DEAD | park.spatial.CARRIED)) return null;
    const action = @import("../game/dinosaurs/behavior.zig").state(d);
    const p = &s.owner;
    const routine = &pop.herd.plans[i].routine;
    if (park.animals.creeping(d)) return quarry(k, i);
    if ((action == .watch or (action == .wander and routine.errand == .crowd)) and routine.focus >= 0) {
        const m = &park.world.get().map;
        return eyes(m.cellCenter(@rem(routine.focus, m.n), @divTrunc(routine.focus, m.n)), 1.6);
    }
    switch (action) {
        .hunt, .spar, .fight, .defend, .greet, .follow, .play, .yield => {
            if (d.target >= 0) {
                if (k.stockAt(@intFromFloat(d.target))) |animal| return eyes(animal, 1);
            }
            if (d.skip >= 0) {
                if (k.dinoAt(@intFromFloat(d.skip))) |animal| return eyes(animal, 1);
            }
            if (action == .hunt and pop.herd.plans[i].wild.pursuit >= 0 and p.exposed()) return eyes(p, 1);
            return null;
        },
        .idle, .watch, .wander, .patrol => {},
        else => return null,
    }
    if (!near) return null;
    const number: u32 = @intFromFloat(d.number);
    const period = 4 * @import("../integration/clock.zig").HZ;
    const window = (s.time.tick + number % period) / period;
    const seed: u32 = number *% 7919 +% @as(u32, @truncate(window)) *% 31;
    if (seed % 4 == 0) return null;
    const gap = geo.sub(eyes(p, 0), base);
    const player = if (p.mode == .foot and !p.dead and geo.dot(gap, gap) < 28 * 28) eyes(p, 1.6) else null;
    return interest(&pop.registry, base, player, seed, s.dome_guests.items());
}

// A captured swimmer's return route uses the ordinary waypoints. It
// clears the original fishing bank, even when the animal is still afloat.
// The pose and the shot target must agree as the feet meet the bottom.
pub fn afloat(d: *const park.animals.Dino, wading: bool, depth: f64) bool {
    if (wading or depth <= 0 or d.has(park.spatial.DEAD | park.spatial.CARRIED)) return false;
    return switch (@import("../game/dinosaurs/behavior.zig").state(d)) {
        .swim, .return_bank, .fish, .ambush => true,
        else => swimming(d),
    };
}

// A swimmer crossing deep water on an ordinary route rides above the bed
// (`Ground.standY`), where a walker or wader keeps its feet on it.
fn swimming(d: *const park.animals.Dino) bool {
    const m = &park.world.get().map;
    return m.n > 0 and lurker.swims(d);
}

test "a return stroke survives losing the fishing bank and stops on land" {
    const ai = @import("../game/dinosaurs/behavior.zig");
    const t = std.testing;
    var plan: @import("../game/dinosaurs/dinos.zig").Plan = .{};
    var d = park.animals.defaultDino();
    plan.wild.water.bank = 8;
    ai.pause(&plan, &d, .return_bank, 0);
    try t.expectEqual(-1, plan.wild.water.bank);
    try t.expect(afloat(&d, plan.wild.water.wading, 1.1));
    try t.expect(!afloat(&d, true, 1.1));
    try t.expect(!afloat(&d, false, 0));
    d.state = @backingInt(ai.State.wade);
    try t.expect(!afloat(&d, false, 0.2));
    d.state = @backingInt(ai.State.swim);
    d.flags = park.spatial.DEAD;
    try t.expect(!afloat(&d, false, 1.1));
}

pub const Victim = struct { row: usize, stock: bool };

/// The animal a carnivore is snapping at, or the carcass it pulls at, null
/// when it is not biting one.
pub fn victim(b: *const @import("../game/dinosaurs/dinos.zig").DinoBatch, i: usize) ?Victim {
    const k = b.kernel;
    const d = k.dinoRow(i);
    const p = &b.plans[i];
    const doing = @import("../game/dinosaurs/behavior.zig").state(d);
    const eats = (doing == .eat or doing == .to_food) and p.wild.food != .eggs;
    if (!d.has(park.spatial.CARNIVORE) or (p.wild.manual.action != .strike and !eats)) return null;
    var it: Victim = .{ .row = 0, .stock = d.target >= 0 };
    if (!eats and @as(u32, @intFromFloat(d.dflags)) & park.animals.DF.DF_CONTROLLED != 0) {
        const hit = strike.marked(b, i, false, p.wild.manual, d.heading) orelse return null;
        it = .{ .row = hit.row(), .stock = hit.kind() != park.spatial.DINO };
    } else {
        const id = if (it.stock) d.target else d.skip;
        if (id < 0) return null;
        it.row = @intFromFloat(id);
    }
    const live = if (it.stock) k.s_live else k.d_live;
    return if (it.row < live.len and live[it.row] != 0) it else null;
}

/// Where a carnivore's jaws close: the nearest part of the body it bites
/// (`bite.spot`), as high as its own head where the body is that tall, or
/// the owner it hunts. Null out of reach: it snaps at the air.
fn bitten(s: *const Sim, i: usize, base: art.Vec) ?art.Vec {
    const b = &s.population.?.herd;
    const k = b.kernel;
    const d = k.dinoRow(i);
    const p = &b.plans[i];
    const o = &b.ecology.traveler;
    const played = @as(u32, @intFromFloat(d.dflags)) & park.animals.DF.DF_CONTROLLED != 0;
    if (!played and p.wild.manual.action == .strike and @import("../game/dinosaurs/hunting_owner.zig").after(o, d))
        return if (std.math.hypot(o.x - d.x, o.z - d.z) < 12) .{ @floatCast(o.x), @floatCast(o.eye - 0.5), @floatCast(o.z) } else null;
    const it = victim(b, i) orelse return null;
    const row = it.row;
    const stock = it.stock;
    const at = bite.spot(b, d, p, row, stock);
    if (!bite.holds(d, p, at)) return null;
    const own = 1.9 * d.girth;
    const y = if (stock) blk: {
        const a = k.stockRow(row);
        break :blk a.y + @as(f64, if (a.has(park.animals.SF.SF_DEAD)) 0.2 else 0.5) * std.math.lerp(k.tune.Stock_YOUNG_SIZE, 1, a.growth);
    } else blk: {
        const f = k.dinoRow(row);
        const tall = 1.8 * f.girth * @as(f64, if (f.has(park.spatial.DEAD)) 0.5 else 1);
        break :blk f.y + std.math.clamp(own + base[1] - f.y, 0.5 * tall, 0.95 * tall);
    };
    return .{ @floatCast(at.x), @floatCast(y), @floatCast(at.z) };
}

pub fn inputs(s: *const Sim, i: usize, base: art.Vec, yaw: f32, elapsed: f64, near: bool) rig.Input {
    const b = &s.population.?.herd;
    const p = &b.plans[i];
    const d = b.kernel.dinoRow(i);
    const map = &park.world.get().map;
    return .{
        .dt = elapsed,
        .position = base,
        .heading = yaw,
        .size = rig.sizeOf(d, p.growth),
        .scale = p.growth.scale,
        .dino = d,
        .plan = p,
        .tick = s.time.tick,
        .map = map,
        .afloat = afloat(d, p.wild.water.wading, map.waterY(base[0], base[2]) - base[1]),
        .sunk = lurker.sunk(b, i),
        .ride = riding.stance(b, i),
        // The render path substitutes the fractional time between poses.
        .swim_seconds = (@as(f64, @floatFromInt(s.time.tick)) + 1) * dt,
        .near = near,
        .focus = focus(s, i, base, near),
        .bite = if (near) bitten(s, i, base) else null,
    };
}

fn baseOf(s: *const Sim, i: usize) art.Vec {
    const b = &s.population.?.herd;
    return @import("residents.zig").dinosaurPosition(b.kernel.dinoRow(i), b.plans[i].growth.body[3], 1);
}

const Candidate = struct { index: usize, priority: f64 };

/// Limit full animation work to the protected actor in The Tables Turn,
/// animals nearby and those near the sight line. No camera/renderer input.
pub fn advance(s: *Sim) !void {
    const cache = &s.survival.poses;
    const p = &s.owner;
    const rex = s.scenario.id == .rex;
    if (!rex and (!p.active() or s.scenario.playingAnimal() or p.dead or s.survival.life.asleep or (p.mode != .foot and p.mode != .deck))) {
        cache.active.clearRetainingCapacity();
        return;
    }
    const b = &s.population.?.herd;
    const view = target.Line.from(p, 0, 0);
    var order: [max_poses]Candidate = undefined;
    var count: usize = 0;
    for (b.kernel.d_live, 0..) |live, i| {
        if (live == 0 or b.plans[i].wild.airborne or (rex and i != s.scenario.subject.?.index)) continue;
        const d = b.kernel.dinoRow(i);
        if (d.has(park.spatial.DEAD | park.spatial.GONE | park.spatial.CARRIED) or d.walk <= 0) continue;
        const at = @Vector(3, f64){ d.x, d.y + d.girth * 1.8, d.z } - view.origin;
        const range = @reduce(.Add, at * at);
        const along = @max(0, @reduce(.Add, at * view.dir));
        const offset = @max(0, range - along * along);
        if (!rex and range > 70 * 70 and (offset > 18 * 18 or range > 720 * 720)) continue;
        const priority = range * 0.004 + offset;
        var pos = count;
        while (pos > 0 and order[pos - 1].priority > priority) : (pos -= 1) {
            if (pos < max_poses) order[pos] = order[pos - 1];
        }
        if (pos >= max_poses) continue;
        order[pos] = .{ .index = i, .priority = priority };
        count = @min(count + 1, max_poses);
    }
    var next: [max_poses]Actor = undefined;
    for (order[0..count], 0..) |choice, n| {
        const i = choice.index;
        const d = b.kernel.dinoRow(i);
        const number: u32 = @intFromFloat(d.number);
        const state = if (cache.find(number)) |last| last.current else rig.State{};
        next[n] = .{ .number = number, .start = state, .current = state };
        const m = try model(s, i);
        var scratch: [art.max_bones]Mat = undefined;
        const input = inputs(s, i, baseOf(s, i), @floatCast(d.heading), dt, true);
        m.rig.?.sample(&next[n].current, input, &scratch);
    }
    cache.active.clearRetainingCapacity();
    try cache.active.appendSlice(alloc, next[0..count]);
}

/// Evaluate the same end-of-tick pose used by the viewer. Start from
/// a copy, so extra traces or a different number of frames have no effect.
pub fn sample(s: *Sim, i: usize) !Body {
    return shown(s, i, 1, null);
}

pub const Body = struct { mesh: *skins.Mesh, world: Mat };

/// The body `alpha` of the way through the current tick, as a frame draws
/// it. `drawn` is the viewer's own pose state for an animal it animates.
pub fn shown(s: *Sim, i: usize, alpha: f64, drawn: ?rig.State) !Body {
    const b = &s.population.?.herd;
    const d = b.kernel.dinoRow(i);
    const base = @import("residents.zig").dinosaurPosition(d, b.plans[i].growth.body[3], alpha);
    const yaw: f32 = @floatCast(if (alpha == 1) d.heading else park.guests.lerpAngle(d.pheading, d.heading, alpha));
    const mesh = try model(s, i);
    if (b.plans[i].wild.airborne) {
        // The same rigged model in its gliding pose (one model walks and flies).
        const bird = @import("wild_wings.zig").airborne(b, i, base, yaw, alpha);
        var wings: [art.max_bones]Mat = undefined;
        const r = &mesh.rig.?;
        r.fly(bird.stroke, bird.open, wings[0..r.bones.len]);
        mesh.pose(wings[0..r.bones.len]);
        return .{ .mesh = mesh, .world = r.flightWorld(bird.transform(), @TypeOf(bird).lead) };
    }
    const actor = s.survival.poses.find(@intFromFloat(d.number));
    var state = drawn orelse if (actor) |a| a.current else rig.State{};
    var input = inputs(s, i, base, yaw, 0, true);
    if (alpha != 1) input.alpha = alpha;
    var palette: [art.max_bones]Mat = undefined;
    const skin = palette[0..mesh.rig.?.bones.len];
    mesh.rig.?.sample(&state, input, skin);
    mesh.pose(skin);
    return .{ .mesh = mesh, .world = bounds.world(base, yaw, @splat(@floatCast(input.size))) };
}

test "target pose follows an aircraft, owner, moving vehicle then visible visitor" {
    const t = std.testing;
    var reg = Registry.init(t.allocator);
    defer reg.deinit();
    _ = try reg.create(.guest, .{ .x = 5 });
    _ = try reg.create(.guest, .{ .x = 3, .visible = false });
    const truck = try reg.create(.vehicle, .{ .x = 12, .role = .maintenance, .vx = 4 });
    const heli = try reg.create(.vehicle, .{ .x = 80, .y = 18, .role = .helicopter });
    const player: art.Vec = .{ 8, 1.6, 0 };
    try t.expectEqual(@as(f32, 80), interest(&reg, @splat(0), player, 4, &.{}).?[0]);
    reg.get(heli).?.y = 0;
    try t.expectEqual(player, interest(&reg, @splat(0), player, 4, &.{}).?);
    try t.expectEqual(@as(f32, 12), interest(&reg, @splat(0), null, 4, &.{}).?[0]);
    reg.get(truck).?.vx = 0;
    try t.expectEqual(@as(f32, 5), interest(&reg, @splat(0), null, 4, &.{}).?[0]);
    try t.expectEqual(null, interest(&reg, @splat(100), null, 4, &.{}));
    // A dome guest draws the eye only when nearer than any walker.
    const domes = [_]Spot{.{ .x = 2, .y = 1.8, .z = 0, .dome = 1 }};
    try t.expectEqual(@as(f32, 2), interest(&reg, @splat(0), null, 4, &domes).?[0]);
    try t.expectEqual(@as(f32, 5), interest(&reg, .{ 9, 0, 0 }, null, 4, &domes).?[0]);
    try t.expectEqual(null, interest(&reg, @splat(100), null, 4, &domes));
}
