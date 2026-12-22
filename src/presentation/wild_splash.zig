//! Short-lived effects tied to simulation time. Pausing or repeating a
//! draw keeps the wave, airborne drops and fish in the same place.
const std = @import("std");
const park = @import("park");
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const geo = @import("rendering/mesh.zig");
const ai = @import("../game/dinosaurs/behavior.zig");
const Mesh = geo.Mesh;
const Vec = geo.Vec;
const Frame = @import("../game/buildings/decks.zig").Frame;
const Owner = @import("../game/player/owner.zig").State;
const terrain = @import("../game/player/owner_terrain.zig");
const clock = @import("../integration/clock.zig");
const tau = 2 * std.math.pi;

fn f(x: f64) f32 {
    return @floatCast(x);
}
fn wave(mesh: *Mesh, at: Vec, phase: f32, radius: f32, tint: u32) !void {
    // A broken edge lets the underlying water show between glints.
    const r = (0.12 + phase * 0.88) * radius;
    const outer = r + (0.04 - 0.034 * phase) * radius;
    for (0..14) |i| {
        if (i % 4 == 0) continue;
        const a = @as(f32, @floatFromInt(i)) * tau / 14;
        const b = a + 0.43;
        const p = geo.local(at, a, .{ 0, 0, r });
        const q = geo.local(at, b, .{ 0, 0, outer });
        try mesh.tri(p, geo.local(at, a, .{ 0, 0, outer }), q, tint);
        try mesh.tri(p, q, geo.local(at, b, .{ 0, 0, r }), tint);
    }
}
fn spray(mesh: *Mesh, position: Vec, age: f32, power: f32, dust: bool) !void {
    if (age >= 0.8 or age < 0) return;
    const at = if (dust) position else Vec{ position[0], f(park.world.get().map.waterY(position[0], position[2])) + 0.035, position[2] };
    if (!dust) try wave(mesh, at, age / 0.8, 1.3 * power, 0x9accc1);
    for (0..8) |i| {
        const seed: f32 = @floatFromInt(i);
        const t = age - seed * 0.011;
        if (t < 0) continue;
        const height = t * ((1.5 + 0.85 * @cos(seed * 2.8)) * @sqrt(power) - 4.9 * t);
        if (height <= 0) continue;
        const radius = power * (0.065 + t * (1.4 + 0.34 * @sin(seed)));
        const pos = geo.local(at, seed * 2.39996, .{ 0, height, radius });
        const size = @min(0.12, 0.037 * power * (1 - t));
        const tint: u32 = if (dust) (if (i % 2 == 0) 0x99764d else 0x8f6646) else if (i % 2 == 0) 0xb3dfe2 else 0xe3f2e8;
        try mesh.box(pos, .{ size, size * 1.7, size }, seed, tint);
    }
}

// The cell marked as water can begin well above the rendered waterline.
// Find the near edge on the wet side, including on saved, older banks.
fn bankSplash(base: Vec, cx: i64, cz: i64) ?Vec {
    const m = &park.world.get().map;
    if (!m.isWater(cx, cz) or m.isBridge(cx, cz)) return null;
    const point = m.cellCenter(cx, cz);
    const dx = point.x - base[0];
    const dz = point.z - base[2];
    const span = @max(0.01, park.animals.hyp(dx, dz));
    const end = 1 + 0.4 * m.cellSize() / span;
    for (1..13) |i| {
        const t = @as(f64, @floatFromInt(i)) * end / 12;
        const x = base[0] + dx * t;
        const z = base[2] + dz * t;
        const cell = m.cellOf(x, z);
        if (cell.x == cx and cell.z == cz and m.heightAt(x, z) <= m.waterY(x, z))
            return .{ f(x), f(m.waterY(x, z)) + 0.035, f(z) };
    }
    return null;
}

// The animal's origin is at its hips. Throw dust from the near shoulder,
// where a rolling torso meets the slope, instead of inside a folded wing.
fn shoulder(base: Vec, yaw: f32, side: f32, girth: f32, bulk: f32) Vec {
    const p = geo.local(base, yaw, .{ side * @max(0.94 * girth, 0.82 * bulk), 0, 0.24 * bulk });
    const y = park.world.get().map.roadY(p[0], p[2]);
    return .{ p[0], f(y) + 0.035, p[2] };
}

// Reconstruct both plumes directly from the age of the contact. The integral
// of the original drag e^(-2t) lets them expand and hang without keeping
// mutable particle state in game saves or advancing the simulation RNG.
pub fn puffDust(mesh: *Mesh, at: Vec, seed: f32, age: f32, scale: f32, span: f32) !void {
    if (!mesh.effects or age <= 0 or age >= span or scale <= 0) return;
    const distance = 0.5 * (1 - @exp(-2 * age));
    for (0..2) |i| {
        if (mesh.dust.items.len >= 500) return;
        const angle = seed + @as(f32, @floatFromInt(i)) * 2.4;
        const lifetime = span * (0.86 + 0.14 * @sin(angle * 2.6));
        if (age >= lifetime) continue;
        const k = 1 + 0.4 * @cos(angle * 1.8);
        const direction = geo.unit(.{ @sin(angle), 0.4, @cos(angle) });
        const velocity = geo.add(geo.mul(direction, scale * k), .{ 0, 0.4, 0 });
        const origin = geo.add(at, geo.mul(direction, 0.3 * scale));
        try mesh.dust.append(mesh.allocator, .{
            .at = geo.add(origin, geo.mul(velocity, distance)),
            .size = (0.35 + 0.9 * age) * scale,
            .phase = age / lifetime,
            .drift = .{ velocity[0] * distance, velocity[2] * distance },
        });
    }
}

fn farther(axis: Vec, a: geo.Puff, b: geo.Puff) bool {
    return geo.dot(a.at, axis) > geo.dot(b.at, axis);
}

pub fn drawDust(mesh: *Mesh, camera: *const @import("rendering/types.zig").Camera) !void {
    if (!mesh.effects or mesh.dust.items.len == 0) return;
    // Keep the depth of trees, feet and opaque grains. Sort by camera depth
    // so nearer dust can layer over more distant translucent strokes, too.
    const m = &camera.mvp;
    const right = geo.unit(.{ m[0], m[4], m[8] });
    const up = geo.unit(.{ m[1], m[5], m[9] });
    const axis = Vec{ m[3], m[7], m[11] };
    std.mem.sort(geo.Puff, mesh.dust.items, axis, farther);
    for (mesh.dust.items) |puff| {
        if (geo.dot(axis, geo.sub(puff.at, camera.eye)) <= 0.08) continue;
        const verts = try mesh.vertices.addManyAsArray(mesh.allocator, 6);
        for (verts, [_][2]f32{ .{ -1, -1 }, .{ 1, -1 }, .{ 1, 1 }, .{ -1, -1 }, .{ 1, 1 }, .{ -1, 1 } }) |*vert, uv| {
            const offset = geo.add(geo.mul(right, uv[0]), geo.mul(up, uv[1] * 0.76));
            vert.* = .{
                .pos = geo.add(puff.at, geo.mul(offset, puff.size)),
                .normal = .{ uv[0], uv[1], puff.phase },
                .color = .{ puff.drift[0], puff.drift[1], 0, -14 },
            };
        }
    }
}

fn dustBath(mesh: *Mesh, at: Vec, age: f32, bulk: f32, seed: f32) !void {
    try puffDust(mesh, at, seed, age, std.math.clamp(bulk, 0.72, 1.5), 1.31);
    if (age >= 0.93) return;
    const hues = [_]u32{ 0x896542, 0xcda371, 0xae804c, 0xd8b882 };
    const scale = std.math.clamp(bulk, 0.72, 1.5);
    for (0..16) |i| {
        const n: f32 = @floatFromInt(i);
        const t = age - 0.016 * n;
        if (t < 0) break;
        const span = 0.49 + 0.21 * @sin(3.1 + 1.4 * n);
        if (t >= span) continue;
        const phase = t / span;
        const height = scale * (0.8 + 0.85 * span) * phase * (1 - phase);
        const reach = scale * (0.08 + t * (1.2 + 0.54 * @cos(n)));
        const pos = geo.local(at, n * 2.39996, .{ 0, height, reach });
        const r = scale * (0.055 + 0.02 * @sin(n * 1.6)) * (1 - phase * phase);
        // Four faces give the small grains a broken silhouette as they turn.
        const turn = n * 0.61 + 6 * t;
        const a = geo.local(pos, turn, .{ -r, 0, -0.6 * r });
        const b = geo.local(pos, turn, .{ r, 0, -0.6 * r });
        const c = geo.local(pos, turn, .{ 0, -0.65 * r, r });
        const d = geo.local(pos, turn, .{ 0, r, 0 });
        const tint = hues[i % hues.len];
        try mesh.tri(a, d, b, tint);
        try mesh.tri(b, d, c, tint);
        try mesh.tri(c, d, a, tint);
        try mesh.tri(a, b, c, tint);
    }
}

// Reconstruct the last footfall or stroke along the actual direction of
// travel, including strafing. Keep an old ring behind as the next begins.
fn ownerWake(mesh: *Mesh, p: *const Owner, alpha: f64, seconds: f64) !void {
    if (p.mode != .foot or !p.exposed() or p.vehicle != null or p.jump > 0 or p.falling != 0 or p.under_deck or p.speed < 0.05) return;
    const m = &park.world.get().map;
    const pos = p.position(alpha);
    const depth = terrain.depth(m, .{ .x = pos[0], .z = pos[2] });
    if (depth <= 0) return;
    const interval: f64 = if (depth > terrain.swim_depth) 0.5 else 0.7;
    var age = @mod(seconds, interval);
    while (age < 0.8 and age <= seconds) : (age += interval) {
        const at = p.position(alpha - age * clock.HZ);
        if (terrain.depth(m, .{ .x = at[0], .z = at[2] }) <= 0) continue;
        try spray(mesh, .{ f(at[0]), f(m.waterY(at[0], at[2])), f(at[2]) }, f(age), 0.35, false);
    }
}

// A small glint aligned with the ballistic arc. Narrow the mark on return
// and retire it at the bowl rim, before it can pass through the fountain.
fn drop(mesh: *Mesh, top: Vec, view: Vec, velocity: Vec, age: f32, size: f32) !void {
    const life = @min(0.6, velocity[1] / 4.9);
    if (age >= life) return;
    var center = geo.add(top, geo.mul(velocity, age));
    center[1] -= 4.9 * age * age;
    const motion = geo.add(velocity, .{ 0, -9.8 * age, 0 });
    const width = size * @min(1, (life - age) * 10);
    const side = geo.mul(geo.unit(geo.cross(view, motion)), width * 0.46);
    const axis = geo.mul(geo.unit(geo.cross(side, view)), width * (0.66 + 0.19 * @abs(motion[1])));
    const left = geo.sub(center, side);
    const right = geo.add(center, side);
    try mesh.tri(left, geo.add(center, axis), right, 0xeff4e3);
    try mesh.tri(left, right, geo.sub(center, axis), 0xa3d7d5);
}

fn fountain(mesh: *Mesh, frame: Frame, eye: Vec, grand: bool, seconds: f64, seed: u64, id: u32) !void {
    const center = Vec{ f(frame.origin[0]), f(frame.origin[1]), f(frame.origin[2]) };
    const offset = geo.sub(eye, center);
    if (geo.dot(offset, offset) > 160 * 160) return;
    const nozzle = frame.world(if (grand) .{ 0, 2.9, 0 } else .{ -0.04, 1.02, 0.03 });
    const top = Vec{ f(nozzle[0]), f(nozzle[1]), f(nozzle[2]) };
    const view = geo.unit(geo.sub(eye, top));
    const scale: f32 = if (grand) 1.5 else 1;
    const count: usize = if (grand) 4 else 2;
    // Five bursts cover the full 0.6 s lifespan. Key each by its birth
    // time so pausing and returning the camera leave the spray intact.
    const pulse: u64 = @intFromFloat(@floor(seconds / 0.12));
    const since = seconds - @as(f64, @floatFromInt(pulse)) * 0.12;
    for (0..5) |i| {
        if (i > pulse) break;
        const age = f(since + @as(f64, @floatFromInt(i)) * 0.12);
        var rng = park.rng.at(seed, id, pulse - i, 0x7370726179);
        for (0..count) |_| {
            const angle = f(rng.float() * tau);
            const v = Vec{ 0.7 * @cos(angle), f(rng.range(1.6, 2.1)), 0.6 * @sin(angle) };
            try drop(mesh, top, view, geo.mul(v, scale), age, scale * 0.07);
        }
    }
}

pub fn outdoor(mesh: *Mesh, s: *const Sim, eye: Vec) !void {
    if (!mesh.effects) return;
    const alpha = s.time.alpha();
    const seconds = (@as(f64, @floatFromInt(s.time.tick)) + alpha) * clock.TICK;
    try ownerWake(mesh, &s.owner, alpha, seconds);
    const catalog = if (s.catalog) |*c| c.data() else return;
    const limit = mesh.vertices.items.len + 500 * 6;
    for (s.buildings.rows.items) |lot| {
        if (lot.ready > s.time.tick or lot.broken) continue;
        const id = lot.definition(catalog).id;
        const grand = std.mem.eql(u8, id, "grand_garden");
        if (!grand and !std.mem.eql(u8, id, "garden")) continue;
        if (mesh.vertices.items.len + 20 * 6 > limit) break;
        try fountain(mesh, Frame.init(s, lot), eye, grand, seconds, s.input.seed, lot.id);
    }
}

/// A fish held in a jaw this frame. `animal` runs inside the Library's
/// dinosaur draw, which cannot hand it the Library, so the fish wait here
/// until `heldFish` draws them after the herd.
const Held = struct { center: Vec, yaw: f32, growth: f32, age: f32 };
var held: [16]Held = undefined;
var held_count: usize = 0;

fn fish(mesh: *Mesh, center: Vec, yaw: f32, growth: f32, age: f32) !void {
    if (held_count < held.len) {
        held[held_count] = .{ .center = center, .yaw = yaw, .growth = growth, .age = age };
        held_count += 1;
    } else try codeFish(mesh, center, yaw, growth, age);
}

/// Draws the fish held this frame: the fishery's Blender fish when `lib`
/// (the model Library, or null) has it, the code fish otherwise.
pub fn heldFish(mesh: *Mesh, lib: anytype) !void {
    defer held_count = 0;
    for (held[0..held_count]) |h| {
        if (try modeledFish(lib, h)) continue;
        try codeFish(mesh, h.center, h.yaw, h.growth, h.age);
    }
}

fn shrink(growth: f32, age: f32) f32 {
    return growth * (1 - 0.9 * std.math.clamp((age - 0.92) / 0.18, 0, 1));
}

/// The model (snout +z, about 1.04 m) laid along the code fish's line from
/// tail to head, which swings with the wriggle.
fn modeledFish(lib: anytype, h: Held) !bool {
    if (@TypeOf(lib) == @TypeOf(null)) return false;
    const l = lib orelse return false;
    const wiggle = @sin((1.1 - h.age) * 24);
    const along = geo.unit(geo.local(@splat(0), h.yaw, .{ 0.91, 0.23 * wiggle, -0.08 * wiggle }));
    const side = geo.unit(geo.cross(.{ 0, 1, 0 }, along));
    const up = geo.cross(along, side);
    const k = 0.88 * shrink(h.growth, h.age);
    var m: @import("../core/assets/model_data.zig").Mat4 = undefined;
    for ([_]Vec{ geo.mul(side, k), geo.mul(up, k), geo.mul(along, k), h.center }, 0..) |v, i|
        m[i * 4 ..][0..4].* = .{ v[0], v[1], v[2], if (i == 3) 1 else 0 };
    return l.furnishing("camp/fishery_fish", m);
}

/// One wriggling fish. The center is a joint from the current skin palette.
fn codeFish(mesh: *Mesh, center: Vec, yaw: f32, growth: f32, age: f32) !void {
    const wiggle = @sin((1.1 - age) * 24);
    const size = shrink(growth, age);
    const tail = geo.local(center, yaw, geo.mul(.{ -0.47, -0.13 * wiggle, 0.05 * wiggle }, size));
    const head = geo.local(center, yaw, geo.mul(.{ 0.44, 0.1 * wiggle, -0.03 * wiggle }, size));
    try mesh.tube(tail, center, 0.032 * size, 0.14 * size, 6, 0x709998);
    try mesh.tube(center, head, 0.14 * size, 0.055 * size, 6, 0xb0ccca);
    const upper = geo.local(tail, yaw, geo.mul(.{ -0.2, 0.14, 0.06 * wiggle }, size));
    const lower = geo.local(tail, yaw, geo.mul(.{ -0.2, -0.14, 0.06 * wiggle }, size));
    try mesh.tri(tail, upper, lower, 0x40676b);
    try mesh.tri(tail, lower, upper, 0x40676b);
    for ([_]f32{ -1, 1 }) |side| {
        const dot = geo.local(head, yaw, geo.mul(.{ -0.074, 0.026, side * 0.06 }, size));
        try mesh.ellipsoid(dot, @splat(0.045 * size), yaw, 5, 3, 0x1c2927);
    }
}

// A short crest peels away from each shoulder. Reverse the wake
// when backing out of a channel and break it at the edge of the water.
fn bowWake(mesh: *Mesh, base: Vec, yaw: f32, size: f32, speed: f32, seconds: f64) !void {
    const m = &park.world.get().map;
    if (base[1] >= m.waterY(base[0], base[2]) or @abs(speed) < 0.25 or size <= 0) return;
    const drive = std.math.clamp((@abs(speed) - 0.25) * 0.6, 0, 1);
    const travel = if (speed < 0) yaw + std.math.pi else yaw;
    const at: Vec = .{ base[0], f(m.waterY(base[0], base[2])) + 0.026, base[2] };
    const phase = f(@mod(seconds * 5.4, tau));
    for ([_]f32{ -1, 1 }) |side| {
        var prev: ?[2]Vec = null;
        for (0..13) |i| {
            const t = @as(f32, @floatFromInt(i)) / 12;
            const ripple = @sin(phase - t * 16 + side * 1.1);
            const x = side * size * (0.28 + 1.28 * t + 0.33 * t * (1 - t) + 0.032 * ripple);
            const z = size * (1.96 - t * (3.3 + drive));
            const edge = geo.local(at, travel, .{ x, 0, z });
            if (terrain.depth(m, .{ .x = edge[0], .z = edge[2] }) <= 0) {
                prev = null;
                continue;
            }
            const width = size * drive * (0.025 + 0.022 * ripple) * 4 * t * (1 - t);
            const crest = geo.local(at, travel, .{ x + side * width, 0.24 * width, z + width * 0.5 });
            if (prev) |a| {
                const tint: u32 = if (ripple > 0.26) 0xc1dfd5 else 0x86b7b2;
                if (side > 0) try mesh.quad(a[0], a[1], crest, edge, tint) else try mesh.quad(a[1], a[0], edge, crest, tint);
            }
            prev = .{ edge, crest };
        }
    }
}

pub fn swimmer(mesh: *Mesh, s: *const Sim, a: *const park.animals.Stock) !void {
    if (a.speed < 0.2 or !@import("../game/dinosaurs/animal_control.zig").swimming(a)) return;
    const at = geo.between(.{ a.px, a.py, a.pz }, .{ a.x, a.y, a.z }, s.time.alpha());
    const seconds = (@as(f64, @floatFromInt(s.time.tick)) + s.time.alpha()) / 15;
    try bowWake(mesh, at, f(a.heading), 0.32, f(a.speed), seconds);
}

/// A few drops fly from the teeth when a bite lands, and only then: the
/// prey is jerking from it (`dino_damage.recoil`), or hurt, or dead.
fn blood(mesh: *Mesh, b: *const @import("../game/dinosaurs/dinos.zig").DinoBatch, i: usize, mouth: Vec, alpha: f64) !void {
    const strike = @import("../game/dinosaurs/strike.zig");
    if (b.plans[i].wild.manual.action != .strike) return;
    const it = @import("wild_pose.zig").victim(b, i) orelse return;
    const tick = @import("../integration/clock.zig").TICK;
    const length = strike.period(b, i);
    const age = f(length * (1 - strike.impact) - b.plans[i].wild.manual.remaining - (1 - alpha) * tick);
    if (age < 0 or age > 0.5) return;
    if (it.stock) {
        if (b.kernel.stockRow(it.row).health >= 1) return;
    } else if (b.plans[it.row].impact.flinch <= 0 and !b.kernel.dinoRow(it.row).has(park.spatial.DEAD)) return;
    const d = b.kernel.dinoRow(i);
    const power = std.math.clamp(f(d.girth), 0.45, 1.7);
    const m = &park.world.get().map;
    for (0..9) |n| {
        const seed = f(@as(f64, @floatFromInt(n)) + @mod(d.number, 7));
        const out = power * (0.05 + age * (0.7 + 0.5 * @sin(seed * 5.1)));
        const up = age * (1.1 + 0.9 * @cos(seed * 2.8)) * @sqrt(power) - 4.9 * age * age;
        const at = geo.local(mouth, seed * 2.39996, .{ 0, up, out });
        if (at[1] < f(m.roadY(at[0], at[2]))) continue;
        const size = 0.055 * power * (1 - 1.3 * age) * (0.7 + 0.3 * @cos(seed * 3.7));
        try mesh.box(at, .{ size, size * 1.5, size }, seed, if (n % 3 == 0) 0x8c1a14 else 0x5e0f0d);
    }
}

pub fn animal(mesh: *Mesh, s: *const Sim, i: usize, base: Vec, yaw: f32, muzzle: ?Vec, seconds: f64) !void {
    const b = &s.population.?.herd;
    const p = &b.plans[i];
    const d = b.kernel.dinoRow(i);
    const w = &p.wild;
    const state = ai.state(d);
    const last = w.water.catch_tick;
    const caught = w.water.catch_kg > 0 and last <= s.time.tick and s.time.tick - last < 18;
    if (!mesh.effects and !caught) return;
    if (d.has(park.spatial.DEAD | park.spatial.CARRIED)) return;
    if (muzzle) |mouth| if (mesh.effects) try blood(mesh, b, i, mouth, s.time.alpha());
    const m = &park.world.get().map;
    const swims = @import("wild_pose.zig").afloat(d, w.water.wading, m.waterY(base[0], base[2]) - base[1]);
    if (!caught and !swims and state != .drink and state != .spar and state != .wallow and !@import("../game/wildlife/wild_water.zig").moving(d)) return;
    const species = &s.catalog.?.data().species[w.species];
    const ratio = f(p.growth.build * (0.4 + 0.6 * d.growth));
    const size = f(p.growth.scale) * ratio;
    const bulk = std.math.clamp(size * @max(0.7, species.bulk), 0.35, 2.6);
    const at = m.cellOf(base[0], base[2]);
    const wet = m.isWater(at.x, at.z);
    const reach = @max(0.36, f(d.head_front) * 0.8);
    const jaw = muzzle orelse geo.local(base, yaw, .{ 0, f(d.girth) * 0.5, reach });
    if (caught) {
        const age = f((@as(f64, @floatFromInt(s.time.tick - last)) + s.time.alpha()) / 15);
        const pos = if (wet) base else if (w.food_cell >= 0) blk: {
            const cell: i64 = w.food_cell;
            const pt = m.cellCenter(@rem(cell, m.n), @divTrunc(cell, m.n));
            break :blk Vec{ f(pt.x), f(pt.y), f(pt.z) };
        } else jaw;
        if (mesh.effects) try spray(mesh, pos, age, size * @as(f32, if (wet) 1 else 0.6), false);
        if (age < 1.1) try fish(mesh, jaw, yaw, size, age);
        return;
    }
    const offset = @mod(d.number * 0.378, 0.55);
    if (wet and (w.manual.action == .grip or w.manual.action == .lunge or w.manual.action == .held or state == .ambush)) {
        // The rush out of the water, or the thrashing of the two of them.
        const beat: f64 = if (w.manual.action == .lunge or state == .ambush) 0.3 else 0.44;
        const spot = if (w.manual.action == .grip) geo.mul(geo.add(base, jaw), 0.5) else base;
        for ([_]f64{ 0, 0.5 }) |half| try spray(mesh, spot, f(@mod(seconds + offset + half * beat, 0.8)), bulk * 1.25, false);
        return;
    }
    if (state == .wallow) {
        const age = f(@mod(seconds + offset, 1.31));
        const splash = p.routine.focus;
        if (p.routine.errand == .mud and splash >= 0) {
            const x = @rem(splash, m.n);
            const z = @divTrunc(splash, m.n);
            if (age < 0.8) {
                const edge = bankSplash(base, x, z) orelse return;
                try spray(mesh, edge, age, bulk, false);
            }
        } else {
            const side: f32 = if (@mod(seconds + offset, 2.62) < 1.31) 1 else -1;
            try dustBath(mesh, shoulder(base, yaw, side, f(d.girth), bulk), age, bulk, f(offset * 11) + side);
        }
    } else if (state == .spar) {
        const contact = geo.local(base, yaw, .{ 0, 0.08, reach });
        const age = f(@mod(seconds + offset, 0.72));
        try spray(mesh, contact, age, bulk * 0.72, true);
        try puffDust(mesh, contact, f(offset * 11), age, bulk * 0.45, 0.72);
    } else if (state == .drink) {
        const cell = m.cellOf(jaw[0], jaw[2]);
        if (m.inBounds(cell.x, cell.z) and m.isWater(cell.x, cell.z)) {
            try spray(mesh, jaw, f(@mod(seconds + offset, 0.84)), bulk * 0.5, false);
        }
    } else if (wet and @abs(d.speed) > 0.3) {
        const age = f(@mod(seconds + offset, 0.55));
        const pos = geo.local(base, yaw, .{ 0, 0, -age * @min(3.5, f(d.speed)) });
        if (swims) {
            const along = f(d.x - d.px) * @sin(yaw) + f(d.z - d.pz) * @cos(yaw);
            // One that lies low leaves less of one.
            const calm: f32 = 1 - 0.55 * f(@import("../game/wildlife/lurker.zig").sunk(b, i));
            try bowWake(mesh, base, yaw, bulk * calm, if (along < 0) -f(@abs(d.speed)) else f(@abs(d.speed)), seconds + offset);
        } else {
            try spray(mesh, pos, age, bulk * 0.6, false);
        }
    }
}

test "owner wakes recur at swim and wade intervals and stay off bridges and dry land" {
    const t = std.testing;
    const m = &park.world.get().map;
    defer park.world.shutdown();
    var heights = park.storage.host.PackedFloat32Array.fromSlice(&@as([81]f32, @splat(0)));
    defer heights.deinit();
    try t.expect(m.setHeights(&heights, 8, 2));
    const empty: [64]u8 = @splat(0);
    const water: [64]u8 = @splat(1);
    const deck: [64]f32 = @splat(0);
    try t.expect(m.setCells(8, &water, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
    var mesh = Mesh.init(t.allocator);
    defer mesh.deinit();
    var p: Owner = .{ .mode = .foot, .first = true, .x = 6.1, .px = 6, .z = 6.1, .pz = 6.1, .speed = 1.5 };
    for ([_]f64{ 0.5, 1.5 }, [_]f64{ 0.7, 0.5 }) |depth, interval| {
        mesh.clear();
        m.water_level = depth;
        try ownerWake(&mesh, &p, 0.5, 0.32);
        const count = mesh.vertices.items.len;
        try t.expect(count > 0);
        try ownerWake(&mesh, &p, 0.5, 0.32 + interval);
        try t.expectEqualSlices(@import("rendering/types.zig").Vertex, mesh.vertices.items[0..count], mesh.vertices.items[count..]);
    }
    mesh.clear();
    p.jump = 0.2;
    try ownerWake(&mesh, &p, 0.5, 0.1);
    p.jump = 0;
    p.under_deck = true;
    try ownerWake(&mesh, &p, 0.5, 0.1);
    p.under_deck = false;
    p.speed = 0;
    try ownerWake(&mesh, &p, 0.5, 0.1);
    p.speed = 1.5;
    m.bridge[m.index(3, 3)] = park.map.BRIDGE_FOOT;
    try ownerWake(&mesh, &p, 0.5, 0.1);
    m.bridge[m.index(3, 3)] = 0;
    m.water_level = -0.1;
    try ownerWake(&mesh, &p, 0.5, 0.1);
    try t.expectEqual(0, mesh.vertices.items.len);
}

test "garden fountain spray follows the rotated bowl and repeats on pause" {
    const t = std.testing;
    var mesh = Mesh.init(t.allocator);
    defer mesh.deinit();
    const frame: Frame = .{ .origin = .{ 3, 1, 5 }, .turns = 1 };
    for ([_]bool{ false, true }) |grand| {
        mesh.clear();
        try fountain(&mesh, frame, .{ 3, 1, 166 }, grand, 0.08, 23, 2);
        try t.expectEqual(0, mesh.vertices.items.len);
        const eye = Vec{ 0, 2, 8 };
        try fountain(&mesh, frame, eye, grand, 0.08, 23, 2);
        const count = mesh.vertices.items.len;
        try t.expectEqual(@as(usize, if (grand) 24 else 12), count);
        for (mesh.vertices.items) |v| {
            try t.expect(v.pos[1] > @as(f32, if (grand) 3.9 else 2.02));
            try t.expect(@abs(v.pos[0] - @as(f32, if (grand) 3 else 3.03)) < 0.16);
            try t.expect(@abs(v.pos[2] - @as(f32, if (grand) 5 else 5.04)) < 0.16);
        }
        try fountain(&mesh, frame, eye, grand, 0.08, 23, 2);
        try t.expectEqualSlices(@import("rendering/types.zig").Vertex, mesh.vertices.items[0..count], mesh.vertices.items[count..]);
    }
}

test "a swimmer leaves the same wake on pause and sheds it on the bank" {
    const t = std.testing;
    const m = &park.world.get().map;
    defer park.world.shutdown();
    var heights = park.storage.host.PackedFloat32Array.fromSlice(&@as([81]f32, @splat(-1)));
    defer heights.deinit();
    try t.expect(m.setHeights(&heights, 8, 2));
    const empty: [64]u8 = @splat(0);
    const water: [64]u8 = @splat(1);
    const deck: [64]f32 = @splat(0);
    try t.expect(m.setCells(8, &water, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
    var mesh = Mesh.init(t.allocator);
    defer mesh.deinit();
    const at: Vec = .{ 8, -0.5, 8 };
    try bowWake(&mesh, at, 0, 1, 2, 12.5);
    const n = mesh.vertices.items.len;
    try t.expect(n > 0 and n <= 144);
    try bowWake(&mesh, at, 0, 1, 2, 12.5);
    try t.expectEqualSlices(@import("rendering/types.zig").Vertex, mesh.vertices.items[0..n], mesh.vertices.items[n..]);
    try bowWake(&mesh, at, 0, 1, -2, 12.5);
    for (mesh.vertices.items[0..n], mesh.vertices.items[2 * n ..]) |a, b| {
        try t.expectApproxEqAbs(16, a.pos[2] + b.pos[2], 0.0001);
        try t.expect(a.normal[1] >= 0);
    }
    mesh.clear();
    try bowWake(&mesh, at, 0, 1, 0, 12.5);
    try bowWake(&mesh, .{ 8, 0.1, 8 }, 0, 1, 2, 12.5);
    @memset(m.bridge[0..64], park.map.BRIDGE_FOOT);
    try bowWake(&mesh, at, 0, 1, 2, 12.5);
    try t.expectEqual(0, mesh.vertices.items.len);
}

test "wallow effects reach open water over a dry bank and throw dust from the uphill shoulder" {
    const t = std.testing;
    const m = &park.world.get().map;
    defer park.world.shutdown();
    var grid: [81]f32 = @splat(0);
    for (0..9) |z| {
        grid[z * 9 + 2] = 1;
        grid[z * 9 + 3] = 0.7;
        grid[z * 9 + 4] = -1;
    }
    var heights = park.storage.host.PackedFloat32Array.fromSlice(&grid);
    defer heights.deinit();
    try t.expect(m.setHeights(&heights, 8, 2));
    const empty: [64]u8 = @splat(0);
    var water = empty;
    water[3 * 8 + 3] = park.map.WATER;
    const deck: [64]f32 = @splat(0);
    try t.expect(m.setCells(8, &water, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
    const base = Vec{ 5, 0.85, 7 };
    try t.expect(m.heightAt(6.3, 7) > 0.4);
    const ripple = bankSplash(base, 3, 3).?;
    try t.expect(ripple[0] > 6.8 and ripple[0] < 7.2 and m.heightAt(ripple[0], ripple[2]) < ripple[1]);
    m.bridge[m.index(3, 3)] = park.map.BRIDGE_FOOT;
    try t.expect(bankSplash(base, 3, 3) == null);
    const uphill = shoulder(base, 0, -1, 1.07, 0.855);
    const downhill = shoulder(base, 0, 1, 1.07, 0.855);
    try t.expect(uphill[1] > base[1] and downhill[1] < base[1]);
    try t.expectApproxEqAbs(m.roadY(uphill[0], uphill[2]) + 0.035, @as(f64, uphill[1]), 0.0001);
    var mesh = Mesh.init(t.allocator);
    defer mesh.deinit();
    try dustBath(&mesh, uphill, 0.28, 0.855, 1);
    const count = mesh.vertices.items.len;
    try t.expect(count > 0 and count <= 192);
    try dustBath(&mesh, uphill, 0.28, 0.855, 1);
    try t.expectEqualSlices(@import("rendering/types.zig").Vertex, mesh.vertices.items[0..count], mesh.vertices.items[count..]);
    mesh.clear();
    try dustBath(&mesh, uphill, 0.95, 0.855, 1);
    try t.expectEqual(0, mesh.vertices.items.len);
}

test "dust expands as it slows, faces a tilted camera and fades out without frame state" {
    const t = std.testing;
    var mesh = Mesh.init(t.allocator);
    defer mesh.deinit();
    const at = Vec{ 4, 2, 1 };
    try puffDust(&mesh, at, 3.1, 0.1, 1, 1.3);
    try puffDust(&mesh, at, 3.1, 0.3, 1, 1.3);
    try puffDust(&mesh, at, 3.1, 0.5, 1, 1.3);
    const p = mesh.dust.items;
    try t.expectEqual(6, p.len);
    const first = geo.sub(p[2].at, p[0].at);
    const second = geo.sub(p[4].at, p[2].at);
    try t.expect(geo.dot(first, first) > geo.dot(second, second));
    try t.expect(p[0].size < p[2].size and p[2].size < p[4].size);
    const orbit = @import("rendering/camera.zig").Orbit{ .target = at, .distance = 12, .yaw = -1, .pitch = 1.1, .extent = 64 };
    const camera = orbit.camera(1.4);
    try drawDust(&mesh, &camera);
    const vertices = mesh.vertices.items;
    try t.expectEqual(36, vertices.len);
    const m = camera.mvp;
    const forward = Vec{ m[3], m[7], m[11] };
    var previous: f32 = std.math.inf(f32);
    for (vertices, 0..) |vertex, index| {
        const depth = geo.dot(forward, geo.sub(vertex.pos, camera.eye));
        try t.expect(depth <= previous + 1e-5);
        if (index % 6 != 0) try t.expectApproxEqAbs(previous, depth, 1e-5);
        try t.expectEqual(-14, vertex.color[3]);
        try t.expect(vertex.normal[2] > 0 and vertex.normal[2] < 1);
        previous = depth;
    }
    var copy: [36]@import("rendering/types.zig").Vertex = undefined;
    @memcpy(&copy, vertices);
    mesh.vertices.clearRetainingCapacity();
    try drawDust(&mesh, &camera);
    try t.expectEqualSlices(@import("rendering/types.zig").Vertex, &copy, mesh.vertices.items);
    mesh.clear();
    try puffDust(&mesh, at, 3.1, 1.3, 1, 1.3);
    mesh.effects = false;
    try puffDust(&mesh, at, 3.1, 0.1, 1, 1.3);
    try t.expectEqual(0, mesh.dust.items.len);
}
