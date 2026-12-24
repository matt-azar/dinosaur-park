//! What a Quetzalcoatlus carries (Matt, 2026-12-24): small prey it has just
//! caught or found dead, livestock or dinosaur. One mechanism for the AI's flyers and a
//! played one, in every mode.
//!
//! It holds its catch in its beak: azhdarchids had no grasping claws, and
//! "the jaws were the primary agents of prey apprehension" (Witton and
//! Naish, 2008). Weight decides everything. More than `most` of its own
//! weight stays on the ground, and a load slows its climb and its flight.
//!
//! Living prey dies as the beak closes on it (Matt, 2026-12-24: "the swoop
//! and grab should be a one-shot kill against small prey"), so a load is
//! always a body. It is `carried`, and `falling` once let go.
const std = @import("std");
const park = @import("park");
const tm = park.timers;
const an = park.animals;
const sp = park.spatial;
const SF = an.SF;
const eco = @import("../dinosaurs/ecology.zig");
const damage = @import("../dinosaurs/dino_damage.zig");
const hunting = @import("../dinosaurs/hunting.zig");
const lurker = @import("lurker.zig");
const breath = @import("../dinosaurs/rest.zig");
const dinos = @import("../dinosaurs/dinos.zig");
const Batch = dinos.DinoBatch;
const alloc = park.storage.host.allocator;

/// The heaviest load over its own weight. Big eagles manage about half of
/// theirs over a short way.
pub const most = 0.5;

/// Only saves of 2026-12-24 hold `pinned`: prey held down alive.
pub const Phase = enum(u8) { carried, falling, pinned };
pub const Load = struct {
    stock: bool,
    phase: Phase = .carried,
    /// The row and the permanent number of the catch and of its flyer. A
    /// falling one keeps its flyer's for the credit of the kill.
    row: u32,
    number: u32,
    flyer: u32,
    flyer_number: u32,
    /// A falling one's velocity.
    vx: f64 = 0,
    vy: f64 = 0,
    vz: f64 = 0,
    /// Only kept for the layout of saves.
    top: f64 = 0,
};
const width = 1 + 1 + 4 * 4 + 4 * 8;

fn liveStock(b: *const Batch, row: usize, number: u32) bool {
    const k = b.kernel;
    return row < k.s_live.len and k.s_live[row] != 0 and !k.stockRow(row).has(SF.SF_GONE) and
        k.stockRow(row).number == @as(f64, @floatFromInt(number));
}
fn liveDino(b: *const Batch, row: usize, number: u32) bool {
    const k = b.kernel;
    return row < k.d_live.len and k.d_live[row] != 0 and !k.dinoRow(row).has(sp.GONE) and
        k.dinoRow(row).number == @as(f64, @floatFromInt(number));
}
fn exists(b: *const Batch, l: *const Load) bool {
    return if (l.stock) liveStock(b, l.row, l.number) else liveDino(b, l.row, l.number) and !b.kernel.dinoRow(l.row).has(sp.CARRIED);
}
fn flyerOf(b: *const Batch, l: *const Load) ?usize {
    return if (liveDino(b, l.flyer, l.flyer_number)) l.flyer else null;
}
pub fn living(b: *const Batch, stock: bool, row: usize) bool {
    return if (stock) !b.kernel.stockRow(row).has(SF.SF_DEAD) else !b.kernel.dinoRow(row).has(sp.DEAD);
}

/// What this flyer carries.
pub fn of(b: *const Batch, flyer: usize) ?*Load {
    for (b.ecology.loads.items) |*l|
        if (l.phase == .carried and l.flyer == flyer and exists(b, l) and flyerOf(b, l) != null) return l;
    return null;
}
fn find(b: *const Batch, stock: bool, row: usize) ?*Load {
    for (b.ecology.loads.items) |*l| if (l.stock == stock and l.row == row and exists(b, l)) return l;
    return null;
}
/// Whether this animal is in a flyer's beak or falls from it. Nothing on the
/// ground can reach it.
pub fn aloft(b: *const Batch, stock: bool, row: usize) bool {
    return find(b, stock, row) != null;
}

/// Kilograms to lift. A carcass weighs what is left on it, bones and all.
pub fn weight(b: *const Batch, stock: bool, row: usize) f64 {
    if (living(b, stock, row)) return if (stock) damage.stockMass(b, b.kernel.stockRow(row)) else damage.bodyMass(b, row);
    return if (stock) b.stock.extra[row].meat_kg / damage.edible else 2 * b.plans[row].meat_kg;
}
/// Over the flyer's own weight.
pub fn share(b: *const Batch, flyer: usize, stock: bool, row: usize) f64 {
    return weight(b, stock, row) / @max(1, damage.bodyMass(b, flyer));
}
/// The share this flyer has in its beak now.
pub fn burden(b: *const Batch, flyer: usize) f64 {
    const l = of(b, flyer) orelse return 0;
    return share(b, flyer, l.stock, l.row);
}
/// Whether a flyer may take this animal: there, on dry ground, in nobody's
/// jaws, and not one the player is. `liftable` adds its weight.
pub fn free(b: *const Batch, flyer: usize, stock: bool, row: usize) bool {
    if (find(b, stock, row) != null or lurker.taken(b, row, stock)) return false;
    if (stock) {
        const a = b.kernel.stockRow(row);
        return !a.has(SF.SF_GONE | SF.SF_CONTROLLED) and !lurker.wetAt(a.x, a.z);
    }
    const d = b.kernel.dinoRow(row);
    return row != flyer and !d.has(sp.CARRIED | sp.GONE) and !lurker.isPlayed(d) and !b.plans[row].wild.airborne and !lurker.wetAt(d.x, d.z);
}
pub fn liftable(b: *const Batch, flyer: usize, stock: bool, row: usize) bool {
    return free(b, flyer, stock, row) and share(b, flyer, stock, row) <= most;
}

/// The beak closes on it. `step` kills it, so that every kill is counted
/// there. False if the flyer already has something.
pub fn take(b: *Batch, flyer: usize, stock: bool, row: usize) !bool {
    if (of(b, flyer) != null or !free(b, flyer, stock, row)) return false;
    try b.ecology.loads.append(alloc, .{
        .stock = stock,
        .row = @intCast(row),
        .number = @intFromFloat(if (stock) b.kernel.stockRow(row).number else b.kernel.dinoRow(row).number),
        .flyer = @intCast(flyer),
        .flyer_number = @intFromFloat(b.kernel.dinoRow(flyer).number),
    });
    const l = &b.ecology.loads.items[b.ecology.loads.items.len - 1];
    hang(b, l);
    return true;
}

/// A beak as long as a person is tall closes on small prey once.
fn kill(b: *Batch, l: *const Load) void {
    if (!living(b, l.stock, l.row)) return;
    const by = flyerOf(b, l);
    if (!l.stock) {
        _ = damage.hurt(b, l.row, 2 * damage.health(b, l.row), by);
        return;
    }
    const a = b.kernel.stockRow(l.row);
    const all = 2 * b.stock.kinds[@intFromFloat(a.kind)].hp;
    if (hunting.harm(b, l.row, all, if (by) |i| b.plans[i].wild.species else null)) if (by) |i| credit(b, i, a);
}
/// The kill of a goat or pig that did not die of a hunter's bite on foot.
fn credit(b: *Batch, i: usize, a: *const an.Stock) void {
    const memory = @import("../dinosaurs/memory.zig");
    b.ecology.kills += 1;
    b.plans[i].wild.kills +|= 1;
    memory.note(b, memory.dinosaur(b, i), .prey, a.x, a.z, memory.caught);
}

/// Where its beak is in the air, ahead of its position and below it, as it
/// is drawn (`presentation/wild_wings.zig`): it tips with the flight path.
pub fn beak(d: *const an.Dino, p: *const dinos.Plan) struct { ahead: f64, low: f64 } {
    const scale = p.growth.build * (0.4 + 0.6 * d.growth);
    const a = &p.wild.air;
    const path = if (a.stray.free()) std.math.clamp(std.math.atan2(a.top, @max(1, std.math.hypot(a.x, a.z))), -0.5, 0.35) else 0;
    // From the pivot over its chest, a little back from the very tip.
    return .{ .ahead = (2.8 + 4.6 * @cos(path) + 0.68 * @sin(path)) * scale, .low = (0.68 * @cos(path) - 4.6 * @sin(path)) * scale };
}
pub fn surface(m: *const park.map.Map, x: f64, z: f64) f64 {
    const floor = m.roadY(x, z);
    const c = m.cellOf(x, z);
    return if (m.inBounds(c.x, c.z) and m.isWater(c.x, c.z) and !m.isBridge(c.x, c.z)) @max(floor, m.waterY(x, z)) else floor;
}
fn edge(m: *const park.map.Map) f64 {
    return @as(f64, @floatFromInt(m.n)) * m.cellSize() - 0.001;
}
const Point = struct { x: f64, y: f64, z: f64 };
pub fn at(b: *const Batch, stock: bool, row: usize) Point {
    if (stock) {
        const a = b.kernel.stockRow(row);
        return .{ .x = a.x, .y = a.y, .z = a.z };
    }
    const d = b.kernel.dinoRow(row);
    return .{ .x = d.x, .y = d.y, .z = d.z };
}
fn place(b: *Batch, l: *const Load, x: f64, y: f64, z: f64) void {
    if (l.stock) {
        const a = b.kernel.stockRow(l.row);
        a.x, a.y, a.z = .{ x, y, z };
        a.speed = 0;
        a.region = @floatFromInt(an.Ground.now().regionOf(x, z));
        return;
    }
    const d = b.kernel.dinoRow(l.row);
    d.x, d.y, d.z = .{ x, y, z };
    d.speed = 0;
    d.lease = 0;
    d.route_n = 0;
    d.wn = 0;
}
/// From the feet of the catch to the middle of its back, where it is held.
pub fn back(b: *const Batch, stock: bool, row: usize) f64 {
    if (stock) return 0.55 * b.kernel.sizeOf(b.kernel.stockRow(row));
    return 1.5 * b.kernel.dinoRow(row).girth;
}

/// It hangs from the beak across the flyer's course.
pub fn hang(b: *Batch, l: *Load) void {
    const i = flyerOf(b, l) orelse return;
    const d = b.kernel.dinoRow(i);
    const m = &park.world.get().map;
    const tip = beak(d, &b.plans[i]);
    // On the ground it stands with its neck folded, and it folds it as it
    // comes in to land. In a dive its neck is out.
    const w = &b.plans[i].wild;
    const up = if (w.airborne and w.air.stray.free() and w.air.stray != .glide) 1 else std.math.clamp((d.y - surface(m, d.x, d.z)) / 3, 0, 1);
    const ahead = std.math.lerp(d.head_front, tip.ahead, up);
    const x = std.math.clamp(d.x + @sin(d.heading) * ahead, 0, edge(m));
    const z = std.math.clamp(d.z + @cos(d.heading) * ahead, 0, edge(m));
    const y = @max(surface(m, x, z) + 0.1, d.y - tip.low - back(b, l.stock, l.row));
    place(b, l, x, y, z);
    const heading = park.map.wrapPi(d.heading + 0.5 * std.math.pi);
    if (l.stock) b.kernel.stockRow(l.row).heading = heading else b.kernel.dinoRow(l.row).heading = heading;
}

/// How fast a flyer goes now, in meters a second along x, y and z.
fn velocity(b: *const Batch, i: usize) [3]f64 {
    const p = &b.plans[i];
    const d = b.kernel.dinoRow(i);
    if (p.impact.fall != .none) return p.impact.velocity;
    if (!p.wild.airborne) return @splat(0);
    if (p.wild.air.stray.free()) return .{ p.wild.air.x, std.math.clamp(p.wild.air.top, -40, 40), p.wild.air.z };
    const speed = @min(20, d.speed);
    return .{ speed * @sin(d.heading), 0, speed * @cos(d.heading) };
}

/// It opens its beak: the catch falls with the flyer's own speed.
pub fn drop(b: *Batch, flyer: usize) bool {
    const l = of(b, flyer) orelse return false;
    l.phase = .falling;
    l.vx, l.vy, l.vz = velocity(b, flyer);
    return true;
}

/// A goat or pig that fell when an older save was made falls on.
pub fn fell(b: *Batch, row: usize, v: [3]f64) !void {
    const number: u32 = @intFromFloat(b.kernel.stockRow(row).number);
    try b.ecology.loads.append(alloc, .{ .stock = true, .phase = .falling, .row = @intCast(row), .number = number, .flyer = 0, .flyer_number = 0, .vx = v[0], .vy = v[1], .vz = v[2] });
}

/// The player's flyer moves in its own step, after the animals': what it
/// carries goes along.
pub fn follow(b: *Batch, flyer: usize) void {
    const l = of(b, flyer) orelse return;
    if (b.plans[flyer].wild.airborne) hang(b, l);
}

/// One step for every load, after all animals have moved.
pub fn step(b: *Batch, dt: f64) !void {
    const loads = &b.ecology.loads;
    var i: usize = 0;
    while (i < loads.items.len) {
        const l = &loads.items[i];
        const done = !exists(b, l) or try advance(b, l, dt);
        if (done) _ = loads.orderedRemove(i) else i += 1;
    }
}

/// True once nothing holds it and it lies on the ground.
fn advance(b: *Batch, l: *Load, dt: f64) !bool {
    kill(b, l);
    switch (l.phase) {
        .carried => {
            const i = flyerOf(b, l) orelse {
                l.phase = .falling;
                return false;
            };
            const p = &b.plans[i];
            // Shot, asleep or dead in the air, its beak opens.
            if (p.wild.airborne and p.impact.fall != .drop) {
                hang(b, l);
                // Its load tires it, besides the flight itself (`rest.breathe`).
                if (!lurker.isPlayed(b.kernel.dinoRow(i))) breath.exert(&b.plans[i], share(b, i, l.stock, l.row) * dt / 60);
                return false;
            }
            const m = &park.world.get().map;
            const now = at(b, l.stock, l.row);
            if (p.wild.airborne or now.y - surface(m, now.x, now.z) > 3) {
                l.phase = .falling;
                l.vx, l.vy, l.vz = velocity(b, i);
                return false;
            }
            setDown(b, l, i);
            return true;
        },
        .falling => return fall(b, l, dt),
        .pinned => return true,
    }
}

/// At its feet, on ground the flyer can walk to.
fn setDown(b: *Batch, l: *Load, i: usize) void {
    const d = b.kernel.dinoRow(i);
    const m = &park.world.get().map;
    // Within reach of a meal (`Target.mealGap`).
    const ahead = @min(d.head_front, 2.5 + d.girth);
    const x = d.x + @sin(d.heading) * ahead;
    const z = d.z + @cos(d.heading) * ahead;
    const c = m.cellOf(x, z);
    const ok = m.inBounds(c.x, c.z) and m.isWalkable(c.x, c.z) and !m.isBuilt(c.x, c.z) and an.Ground.now().clear(d.x, d.z, x, z);
    const to = if (ok) [2]f64{ x, z } else [2]f64{ d.x, d.z };
    place(b, l, to[0], m.roadY(to[0], to[1]), to[1]);
}

/// It falls under gravity, slowed a little by the air, and into a building
/// straight down its side.
fn fall(b: *Batch, l: *Load, dt: f64) !bool {
    const m = &park.world.get().map;
    l.vy = @max(-50, l.vy - 9.8 * dt);
    const drag = tm.keep(0.25, dt);
    l.vx *= drag;
    l.vz *= drag;
    const from = at(b, l.stock, l.row);
    var x = std.math.clamp(from.x + l.vx * dt, 0, edge(m));
    var z = std.math.clamp(from.z + l.vz * dt, 0, edge(m));
    const c = m.cellOf(x, z);
    if (m.isBuilt(c.x, c.z)) {
        x, z = .{ from.x, from.z };
        l.vx, l.vz = .{ 0, 0 };
    }
    const y = from.y + l.vy * dt;
    const floor = surface(m, x, z);
    if (y > floor) {
        place(b, l, x, y, z);
        return false;
    }
    place(b, l, x, floor, z);
    // It lies where it fell, in the water too, but not in a building or
    // where nothing can walk.
    const end = m.cellOf(x, z);
    if (m.isBuilt(end.x, end.z) or !m.isWalkable(end.x, end.z) and !lurker.wetAt(x, z)) {
        const near = m.nearestWalkable(end.x, end.z, 24);
        if (m.inBounds(near.x, near.z)) {
            const pt = m.cellCenter(near.x, near.z);
            place(b, l, pt.x, m.roadY(pt.x, pt.z), pt.z);
        }
    }
    return true;
}

// --- Saves -----------------------------------------------------------------

/// How many a save holds. One whose animal was sold since the last step is
/// left out, as the next step would drop it.
pub fn count(b: *const Batch) u32 {
    var n: u32 = 0;
    for (b.ecology.loads.items) |*l| n += @intFromBool(exists(b, l));
    return n;
}
pub fn write(b: *const Batch, out: *std.Io.Writer) !void {
    try out.writeInt(u32, count(b), .little);
    for (b.ecology.loads.items) |*l| if (exists(b, l)) try eco.encode(out, l.*);
}
pub fn read(b: *Batch, in: *std.Io.Reader) !void {
    const n = try in.takeInt(u32, .little);
    if (n == 0 or n > in.bufferedLen() / width) return error.InvalidFlyerLoad;
    try b.ecology.loads.ensureTotalCapacity(alloc, n);
    for (0..n) |_| {
        var l: Load = undefined;
        try eco.decode(in, &l);
        if (!exists(b, &l) or find(b, l.stock, l.row) != null or !l.stock and l.row == l.flyer) return error.InvalidFlyerLoad;
        if (l.phase == .carried and flyerOf(b, &l) != null and of(b, l.flyer) != null) return error.InvalidFlyerLoad;
        for ([_]f64{ l.vx, l.vy, l.vz }) |v| if (@abs(v) > 256) return error.InvalidFlyerLoad;
        if (@abs(l.top) > 8192) return error.InvalidFlyerLoad;
        b.ecology.loads.appendAssumeCapacity(l);
    }
}
/// Saves up to 0.5.0 kept a kill on its way home in the flyer's `carry` and
/// the goat's or pig's `carrier`.
pub fn adopt(b: *Batch) !void {
    for (b.stock.social[0..b.stock.slots], 0..) |*social, row| {
        const i = social.carrier;
        social.carrier = -1;
        if (i < 0 or i >= b.slots or b.kernel.d_live[@intCast(i)] == 0 or b.kernel.s_live[row] == 0) continue;
        const w = &b.plans[@intCast(i)].wild;
        const a = b.kernel.stockRow(row);
        if (!w.airborne or w.air.carry == 0 or a.number != @as(f64, @floatFromInt(w.air.carry)) or of(b, @intCast(i)) != null) continue;
        try b.ecology.loads.append(alloc, .{ .stock = true, .row = @intCast(row), .number = w.air.carry, .flyer = @intCast(i), .flyer_number = @intFromFloat(b.kernel.dinoRow(@intCast(i)).number) });
    }
    for (b.plans[0..b.slots]) |*p| p.wild.air.carry = 0;
}
