//! A played animal substitutes input for AI. It lives in the same table,
//! takes the same physical steps, and remains vulnerable to hunger and age.
const std = @import("std");
const park = @import("park");
const tm = park.timers;
const Sim = @import("../simulation/simulation.zig").Simulation;
const Batch = @import("dinos.zig").DinoBatch;
const Handle = @import("../simulation/entities.zig").Handle;
const Manual = @import("ecology.zig").Manual;
const Bite = @import("ecology.zig").Bite;
const behavior = @import("behavior.zig");
const orient = behavior.orient;
const hunting = @import("hunting.zig");
const damage = @import("dino_damage.zig");
const herd = @import("herd.zig");
const tired = @import("rest.zig");
const plants = @import("../wildlife/wild_plants.zig");
const cropping = @import("../wildlife/cropping.zig");
const forage = @import("../wildlife/forage.zig");
const stock_day = @import("../wildlife/stock_day.zig");
const stock_food = @import("../wildlife/stock_routine.zig");
const an = park.animals;
const sp = park.spatial;
const SF = an.SF;
const DS = an.DS;
const ST = an.ST;
const controlled = an.DF.DF_CONTROLLED;
const drinking: f64 = @backingInt(behavior.State.drink);
/// One dip of the head. It drinks on, dip after dip, until it is full or walks
/// off, at the pace of the others (`needs.drink_s`).
pub const drink_time: f64 = 2.0;
pub const mouthful: f64 = 2.0;
/// How tired it must be to lie down when told to.
pub const nap_from = 0.25;
pub const rise_s = tired.rise_s;
pub const impact = strike_move.impact;
const strike_move = @import("strike.zig");
const lurker = @import("../wildlife/lurker.zig");
const stalking = @import("stalking.zig");
const fishery = @import("../wildlife/fishery.zig");
/// One try for a fish, as long as the AI's (`wild_water.clock`).
pub const fishing: f64 = 2.2;

pub fn controllable(s: *const Sim, h: Handle) bool {
    if (s.population == null or h.kind != .dinosaur) return false;
    const p = &s.population.?;
    if (!p.registry.contains(h)) return false;
    const d = p.herd.kernel.dinoRow(h.index);
    const w = &p.herd.plans[h.index].wild;
    return !d.has(sp.CARRIED | sp.DEAD | sp.GONE) and d.state != DS.DS_SLEEP and (!w.airborne or w.air.stray == .played);
}

pub fn stockRow(s: *const Sim, number: u32) ?usize {
    if (s.population == null or number == 0) return null;
    const k = s.population.?.herd.kernel;
    for (k.s_live, 0..) |live, i| {
        if (live != 0 and k.stockRow(i).number == @as(f64, @floatFromInt(number))) return i;
    }
    return null;
}
pub fn stockAt(s: *const Sim, number: u32) ?*an.Stock {
    const i = stockRow(s, number) orelse return null;
    return s.population.?.herd.kernel.stockRow(i);
}
/// What is left of a goat or pig's stamina, 0 to 1.
pub fn stockStamina(s: *const Sim, number: u32) f64 {
    const i = stockRow(s, number) orelse return 0;
    return 1 - s.population.?.herd.kernel.stock_spent.items[i];
}
/// How rested a goat or pig is, 0 to 1.
pub fn stockRest(s: *const Sim, number: u32) f64 {
    const i = stockRow(s, number) orelse return 0;
    return 1 - s.population.?.herd.kernel.stock_tired.items[i];
}
/// A played goat or pig lies asleep, not getting up.
pub fn stockAsleep(b: *const Batch, i: usize) bool {
    return b.stock.social[i].manual.action == .rest and b.kernel.stockRow(i).state == ST.ST_REST;
}
pub fn stockControllable(s: *const Sim, number: u32) bool {
    const a = stockAt(s, number) orelse return false;
    return !a.has(SF.SF_DEAD | SF.SF_GONE);
}

fn bits(d: *const an.Dino) u32 {
    return @intFromFloat(d.dflags);
}
fn take(s: *Sim, h: Handle) !*Batch {
    if (!controllable(s, h)) return error.AnimalUnavailable;
    const b = &s.population.?.herd;
    const d = b.kernel.dinoRow(h.index);
    if (bits(d) & controlled == 0) {
        d.dflags = @floatFromInt(bits(d) | controlled);
        d.state = DS.DS_IDLE;
        d.lease = 0;
        hunting.forget(d);
        const p = &b.plans[h.index];
        p.route.clear();
        p.wild.water.bank = -1;
        p.wild.water.target = -1;
        p.wild.manual = .{};
        p.wild.food = .none;
        p.wild.food_cell = -1;
        p.goal = -1;
        p.feeder = -1;
        p.timer = 0;
        b.kernel.footwork.items[h.index] = .{};
    }
    return b;
}

/// A goat or pig held off its herd's steps: played, or carried in a played
/// flyer's feet (`player/played_swoop.zig`). `releaseStock` gives it back.
pub fn holdStock(s: *Sim, n: u32) !usize {
    return takeStock(s, n);
}

fn takeStock(s: *Sim, n: u32) !usize {
    const i = stockRow(s, n) orelse return error.AnimalUnavailable;
    const b = &s.population.?.herd;
    const k = b.kernel;
    const a = k.stockRow(i);
    if (a.has(SF.SF_DEAD | SF.SF_GONE)) return error.AnimalUnavailable;
    if (!a.has(SF.SF_CONTROLLED)) {
        a.put(SF.SF_CONTROLLED, true);
        a.put(SF.SF_HEAD_DOWN | SF.SF_THREAT | SF.SF_BOLTER, false);
        k.giveUp(i, a);
        a.scare_t = 0;
        a.state = ST.ST_WATCH;
        b.stock.social[i].manual = .{};
    }
    return i;
}

pub fn releaseControl(s: *Sim, h: Handle) void {
    if (s.population == null or h.kind != .dinosaur or !s.population.?.registry.contains(h)) return;
    const b = &s.population.?.herd;
    const d = b.kernel.dinoRow(h.index);
    if (bits(d) & controlled == 0) return;
    const p = &b.plans[h.index];
    // What it holds comes loose on the next step (`lurker.heldTick`).
    p.wild.manual = .{};
    p.wild.food = .none;
    p.wild.food_cell = -1;
    p.route.clear();
    p.think = 0;
    d.dflags = @floatFromInt(bits(d) & ~@as(u32, controlled | an.DF.DF_SPRINT));
    d.lease = 0;
    hunting.forget(d);
    if (!d.has(sp.DEAD) and d.state != DS.DS_SLEEP) d.state = DS.DS_IDLE;
}

pub fn releaseStock(s: *Sim, n: u32) void {
    const i = stockRow(s, n) orelse return;
    const b = &s.population.?.herd;
    const a = b.kernel.stockRow(i);
    if (!a.has(SF.SF_CONTROLLED)) return;
    if (swimming(a)) {
        // The herd resumes on land. Otherwise its next off-map report
        // would retire the animal before it could reach a bank.
        const m = &park.world.get().map;
        const here = m.cellOf(a.x, a.z);
        const bank = m.nearestWalkable(here.x, here.z, m.n);
        if (!m.inBounds(bank.x, bank.z)) return;
        const pt = m.cellCenter(bank.x, bank.z);
        a.x, a.y, a.z = .{ pt.x, pt.y, pt.z };
        a.px, a.py, a.pz = .{ pt.x, pt.y, pt.z };
        a.region = @floatFromInt(m.regionOf(bank.x, bank.z));
    }
    a.put(SF.SF_CONTROLLED | SF.SF_SPRINT | SF.SF_HEAD_DOWN, false);
    a.speed = 0;
    b.kernel.giveUp(i, a);
    a.state = ST.ST_GRAZE;
    a.think = 0;
    b.stock.social[i].manual = .{};
}

fn check(dx: f64, dz: f64) !void {
    if (!(@abs(dx) <= 1e6 and @abs(dz) <= 1e6)) return error.InvalidDirection;
}

fn direction(action: *Manual, dx: f64, dz: f64, run: bool) void {
    const length = an.hyp(dx, dz);
    action.run = run;
    if (action.action == .strike or action.action == .lunge) return;
    // It pulls what it holds the way the player steers.
    if (action.action == .grip) {
        action.dx, action.dz = if (length < 1e-7) .{ 0, 0 } else .{ dx / length, dz / length };
        return;
    }
    if (length < 1e-7) {
        action.dx = 0;
        action.dz = 0;
        return;
    }
    // Thrown by a big animal (`heft.throw`), it still has to catch itself.
    const down = if (action.recovering()) action.remaining else 0;
    action.* = .{ .remaining = down, .dx = dx / length, .dz = dz / length, .run = run };
}

/// The next point a played animal walks to, through the water it can wade
/// or swim like the AI's routes (`g.wet`, `wild_water.crossing`). Out of
/// its depth anyway (pushed in, a bank worn away) it may step out the way
/// the walker lets any animal leave ground it should not stand on.
fn aim(g: an.Ground, x: f64, z: f64, dx: f64, dz: f64, sprint: bool) ?an.P2 {
    if (dx == 0 and dz == 0) return null;
    const ax = g.cellOf(x);
    const az = g.cellOf(z);
    const footing = g.m.wetCell(g.wet, ax, az);
    // Far enough ahead that braking for the point never caps the run, nor
    // the sprint of a heavy animal, which needs longer to stop.
    for ([_]f64{ 30, 20, 10, 5, 2, 1, 0.35 }) |distance| {
        if (distance > 10 and !sprint) continue;
        const tx = x + dx * distance;
        const tz = z + dz * distance;
        const bx = g.cellOf(tx);
        const bz = g.cellOf(tz);
        const open = if (footing)
            g.m.wetCell(g.wet, bx, bz) and g.clear(x, z, tx, tz)
        else
            @abs(bx - ax) <= 1 and @abs(bz - az) <= 1 and g.mayStep(ax, az, bx, bz);
        if (open) return .{ .x = @floatCast(tx), .z = @floatCast(tz) };
    }
    return null;
}

pub fn steer(s: *Sim, h: Handle, dx: f64, dz: f64, pace: bool, sprint: bool) !void {
    try check(dx, dz);
    const b = try take(s, h);
    const p = &b.plans[h.index];
    const a = &p.wild.manual;
    const d = b.kernel.dinoRow(h.index);
    const run = pace or sprint;
    const rest_of = bits(d) & ~@as(u32, an.DF.DF_SPRINT);
    d.dflags = @floatFromInt(if (sprint) rest_of | an.DF.DF_SPRINT else rest_of);
    // Moving wakes it, but not while it is too tired to get up.
    if (a.action == .rest) {
        if (dx == 0 and dz == 0 and d.state == DS.DS_DOZE or tired.dropped(d, p)) return;
        afterwards(a, dx, dz, run);
        return getUp(d, a);
    }
    direction(a, dx, dz, run);
    if (a.action == .none) {
        hunting.forget(d);
        crouch(b, h.index);
        p.wild.food = .none;
        p.wild.food_cell = -1;
    }
    p.route.clear();
}

/// Holds the heading for when it is on its feet.
fn afterwards(a: *Manual, dx: f64, dz: f64, run: bool) void {
    var next: Manual = .{};
    direction(&next, dx, dz, run);
    a.dx = next.dx;
    a.dz = next.dz;
    a.run = run;
}

/// Stalking is a flag of the row, as in the AI's hunts, so prey and the
/// drawing read both alike.
fn crouch(b: *Batch, i: usize) void {
    const d = b.kernel.dinoRow(i);
    const flags: u32 = @intFromFloat(d.flags);
    d.flags = @floatFromInt(if (stalking.prowls(b, i)) flags | sp.STALKING else flags & ~sp.STALKING);
}

/// PlayedDinosaur renews the single steering point every fixed step, even
/// when a scripted input is held longer than one point's travel time.
fn walk(d: *an.Dino, p: *@import("dinos.zig").Plan, a: *const Manual, wet: park.map.Wet) !void {
    p.route.clear();
    d.state = DS.DS_IDLE;
    if (aim(an.Ground.now().crossing(wet), d.x, d.z, a.dx, a.dz, bits(d) & an.DF.DF_SPRINT != 0)) |goal| {
        p.route.pts.push(goal);
        if (p.route.empty()) return error.OutOfMemory;
        d.state = 1;
    }
}

pub fn steerStock(s: *Sim, n: u32, dx: f64, dz: f64, pace: bool, sprint: bool) !void {
    try check(dx, dz);
    const i = try takeStock(s, n);
    const b = &s.population.?.herd;
    const k = b.kernel;
    const a = k.stockRow(i);
    const manual = &b.stock.social[i].manual;
    a.put(SF.SF_SPRINT, sprint);
    if (manual.action == .rest) {
        const asleep = stockAsleep(b, i);
        if (asleep and (dx == 0 and dz == 0 or k.stock_tired.items[i] >= tired.winded)) return;
        afterwards(manual, dx, dz, pace or sprint);
        if (asleep) getUpStock(a, manual);
        return;
    }
    direction(manual, dx, dz, pace or sprint);
    k.giveUp(i, a);
    if (manual.action == .none) a.put(SF.SF_HEAD_DOWN, false);
}

pub fn swimming(a: *const an.Stock) bool {
    const m = &park.world.get().map;
    const at = m.cellOf(a.x, a.z);
    return m.inBounds(at.x, at.z) and m.isWater(at.x, at.z) and !m.isBridge(at.x, at.z);
}

/// The land-only stock walker stands still for a played animal. Publish
/// the player's actual displacement and stride after that pass, including
/// the slower stroke and body height in water.
pub fn moveStock(s: *Sim, dt: f64) void {
    if (s.population == null) return;
    const b = &s.population.?.herd;
    const k = b.kernel;
    const m = &park.world.get().map;
    for (k.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const a = k.stockRow(i);
        if (!a.has(SF.SF_CONTROLLED) or a.has(SF.SF_DEAD | SF.SF_GONE)) continue;
        k.breathe(i, a, dt);
        // One a played flyer carries or let fall is moved by the swoop.
        const grip = &s.owner.grip;
        const input = &b.stock.social[i].manual;
        if (input.action != .none or
            ((grip.phase == .carry or grip.phase == .fall) and grip.held == .stock and a.number == @as(f64, @floatFromInt(grip.stock))))
        {
            a.speed = 0;
            // It comes round here and not in `stockTick`, which runs before
            // the tick's start (`stockTurned`): a turn made there is lost
            // from a save. The blow goes where it was aimed meanwhile.
            switch (input.action) {
                .drink => if (forage.waterHeading(a.x, a.z, a.heading)) |yaw| k.turnStock(i, yaw, false, 0, dt),
                .strike => k.turnStock(i, std.math.atan2(input.dx, input.dz), true, 0, dt),
                else => {},
            }
            continue;
        }
        const kind = k.kinds[@intFromFloat(a.kind)];
        const speed = if (!input.run or a.has(SF.SF_WINDED)) kind.walk else if (a.has(SF.SF_SPRINT)) kind.run * k.dash(a) else kind.run;
        const pace = if (swimming(a)) @min(speed, 2.0) else speed;
        const canStep = @import("../player/owner.zig").canStep;
        const x = a.x;
        const z = a.z;
        const moving = input.dx != 0 or input.dz != 0;
        // It turns as its herd does and walks the way it faces.
        if (moving) k.turnStock(i, std.math.atan2(input.dx, input.dz), input.run, a.speed, dt);
        const fx = @sin(a.heading);
        const fz = @cos(a.heading);
        const want = if (moving) pace * an.Animals.throughTurn(fx, fz, input.dx, input.dz) else 0;
        const step = an.moveToward(a.speed, want, @as(f64, if (moving) 9 else 15) * dt) * dt;
        const nx = x + fx * step;
        const nz = z + fz * step;
        if (nx != x and canStep(s, x, z, false, nx, z)) a.x = nx;
        if (nz != z and canStep(s, a.x, z, false, a.x, nz)) a.z = nz;
        const distance = an.hyp(a.x - x, a.z - z);
        // Its own pace, not the ground covered: a fence it runs along at an
        // angle would otherwise slow it more every tick.
        a.speed = if (distance > 0) step / dt else 0;
        if (distance > 0) {
            a.phase += distance / @as(f64, if (pace > 2) 0.9 else 0.55);
        }
        a.state = if (distance > 0) ST.ST_MOVE else ST.ST_WATCH;
        a.region = @floatFromInt(an.Ground.now().regionOf(a.x, a.z));
        a.y = if (swimming(a)) @max(m.heightAt(a.x, a.z), m.waterY(a.x, a.z) - 0.4) else m.roadY(a.x, a.z);
    }
}

fn fresh(x: f64, z: f64) bool {
    return forage.water(x, z) == .fresh;
}
fn beginDrink(a: *Manual, x: f64, z: f64) bool {
    if (!fresh(x, z) or a.recovering() or (a.action != .none and a.action != .eat and a.action != .fish) or a.dx != 0 or a.dz != 0) return false;
    a.* = .{ .action = .drink, .remaining = drink_time };
    return true;
}
/// `left`: the rest of this dip. Returns it, a new dip's, or 0 once done.
fn swallow(b: *Batch, who: @import("../wildlife/contagion.zig").Patient, left: f64, dt: f64) f64 {
    const x, const z = switch (who) {
        .dinosaur => |i| .{ b.kernel.dinoRow(i).x, b.kernel.dinoRow(i).z },
        .stock => |i| .{ b.kernel.stockRow(i).x, b.kernel.stockRow(i).z },
    };
    if (!fresh(x, z)) return 0;
    const thirst = switch (who) {
        .dinosaur => |i| thirst: {
            @import("drinking.zig").dinosaur(b, i, dt);
            break :thirst b.kernel.dinoRow(i).thirst;
        },
        .stock => |i| thirst: {
            @import("drinking.zig").stock(b, i, dt);
            break :thirst b.kernel.stockRow(i).thirst;
        },
    };
    if (left > 1e-8) return left;
    return if (thirst > 0) drink_time else 0;
}
pub fn drink(s: *Sim, h: Handle) !bool {
    const b = try take(s, h);
    const d = b.kernel.dinoRow(h.index);
    const wild = &b.plans[h.index].wild;
    if (wild.manual.action == .rest) return false;
    if (!beginDrink(&wild.manual, d.x, d.z)) return false;
    hunting.forget(d);
    wild.food = .none;
    wild.food_cell = -1;
    // It turns to the water first (`approach`), then puts its head down.
    const yaw = forage.waterHeading(d.x, d.z, d.heading);
    d.state = if (yaw == null or behavior.facing(d.heading, yaw.?)) drinking else DS.DS_IDLE;
    return true;
}
pub fn drinkStock(s: *Sim, n: u32) !bool {
    const i = try takeStock(s, n);
    const b = &s.population.?.herd;
    const a = b.kernel.stockRow(i);
    if (!beginDrink(&b.stock.social[i].manual, a.x, a.z)) return false;
    a.put(SF.SF_HEAD_DOWN, false);
    const yaw = forage.waterHeading(a.x, a.z, a.heading);
    a.state = if (yaw == null or behavior.facing(a.heading, yaw.?)) ST.ST_DRINK else ST.ST_WATCH;
    return true;
}

pub fn feed(s: *Sim, h: Handle) !bool {
    const b = try take(s, h);
    const k = b.kernel;
    const d = k.dinoRow(h.index);
    const p = &b.plans[h.index];
    const w = &p.wild;
    if (w.manual.recovering() or (w.manual.action != .none and w.manual.action != .drink) or w.manual.dx != 0 or w.manual.dz != 0 or d.hunger < 0.001) return false;
    const g = an.Ground.now();
    const r = mealRegion(b, h.index);
    if (r == -1) return false;
    if (d.has(sp.CARNIVORE)) {
        k.buildIndex();
        const food = hunting.nearest(b, d, p, r);
        if (food != null and food.?.mealGap(b, d) != null) {
            food.?.choose(d, p);
            w.food = .none;
            w.food_cell = -1;
        } else if (herd.eggsInReach(b, h.index)) |nest| {
            // With no carcass in reach it raids a nest, as its species does.
            hunting.forget(d);
            w.food = .eggs;
            w.food_cell = @intCast(nest.cell);
            w.raid = nest.id;
        } else return fishFrom(b, h.index);
    } else {
        const cx = g.cellOf(d.x);
        const cz = g.cellOf(d.z);
        const diet = w.kind.profile();
        const strips = diet.browse > 0 or (diet.fallback_browse and
            (k.grass().at(g, cx, cz) < 0.25 or !freshGround(b, h.index)) and plants.grazedOff(b, d, r));
        const crown = if (strips) plants.browse(b, d, p, r, 1) else null;
        if (crown) |site| {
            w.food = .tree;
            w.food_cell = site.plant;
        } else {
            if (k.grass().at(g, cx, cz) <= 0.001 or !freshGround(b, h.index)) return false;
            w.food = .grass;
            w.food_cell = @intCast(g.m.index(cx, cz));
        }
    }
    w.manual = .{ .action = .eat, .remaining = if (w.food == .eggs) herd.egg_time else mouthful };
    const yaw = actionHeading(b, h.index, .eat);
    d.state = if (yaw == null or behavior.facing(d.heading, yaw.?)) DS.DS_EAT else DS.DS_IDLE;
    return true;
}

/// Whether a herbivore has not yet cropped the grass where it stands.
pub fn freshGround(b: *const Batch, i: usize) bool {
    const d = b.kernel.dinoRow(i);
    return !b.plans[i].crop.stale(d.x, d.z, cropping.dinosaurReach(d), cropping.dinosaur_s);
}

/// The same for a goat or pig.
pub fn freshStockGround(b: *const Batch, i: usize) bool {
    const a = b.kernel.stockRow(i);
    return !b.stock.crops[i].stale(a.x, a.z, cropping.stock_reach, cropping.stock_s);
}

/// Where it can eat: the ground it stands on, or for an ambusher its water
/// and both banks as well.
fn mealRegion(b: *const Batch, i: usize) i32 {
    const d = b.kernel.dinoRow(i);
    return if (lurker.ambusher(b, i)) hunting.any else an.Ground.now().regionOf(d.x, d.z);
}

/// Whether there is fish to snap at where the played animal swims. Fish
/// only take the edge off its hunger.
fn fishFrom(b: *Batch, i: usize) bool {
    const d = b.kernel.dinoRow(i);
    const w = &b.plans[i].wild;
    if (!lurker.ambusher(b, i) or !lurker.inWater(d) or d.hunger <= lurker.fish_fills) return false;
    w.manual = .{ .action = .fish, .remaining = fishing };
    d.state = DS.DS_IDLE;
    return true;
}

fn landFish(b: *Batch, i: usize) !void {
    const p = &b.plans[i];
    const d = b.kernel.dinoRow(i);
    if (!lurker.inWater(d)) return;
    const m = &park.world.get().map;
    const at = m.cellOf(d.x, d.z);
    const tick = park.world.get().tick;
    var rng = park.rng.at(park.world.get().seed, @intFromFloat(d.number), tick, 0x66697368);
    const daily = p.food_kg * (0.25 + 0.75 * d.growth);
    const got = try fishery.take(b, @intCast(m.index(at.x, at.z)), daily * 0.3, &rng);
    if (got <= 0) return;
    d.hunger = @max(@min(d.hunger, lurker.fish_fills), d.hunger - got / (daily * d.meal));
    p.wild.water.catch_tick = tick;
    p.wild.water.catch_kg = got;
}

pub fn feedStock(s: *Sim, n: u32) !bool {
    const i = try takeStock(s, n);
    const b = &s.population.?.herd;
    const a = b.kernel.stockRow(i);
    const action = &b.stock.social[i].manual;
    if (action.action != .none and action.action != .drink or action.dx != 0 or action.dz != 0 or a.hunger < 0.001) return false;
    const g = an.Ground.now();
    const cx = g.cellOf(a.x);
    const cz = g.cellOf(a.z);
    if (swimming(a)) return false;
    var state: u32 = ST.ST_GRAZE;
    var time: f64 = mouthful;
    if (a.kind == sp.PIG) {
        const yaw = if (@import("../player/played_animal.zig").isStock(s, n)) @import("../player/played_animal.zig").input(s).yaw else a.heading;
        if (forage.tree(a.x, a.z, yaw)) |cell| {
            if (plants.forageLeft(s, cell) >= 0.199) {
                // The owner's handful scaled to its stomach, leaner in the dry season.
                const ripe: f64 = if (@import("../survival/reserve.zig").season(s).wet) 1 else 0.5;
                const stomach = b.kernel.kindOf(a).eat * b.kernel.sizeOf(a) * plants.patch_kg;
                a.hunger = @max(0, a.hunger - try plants.strip(b, a, cell, 0.07 * stomach) / stomach * ripe);
                state = ST.ST_FORAGE;
            }
        }
        if (state == ST.ST_GRAZE) {
            b.kernel.buildIndex();
            if (stock_food.carrion(b, a, true) != null) {
                state = ST.ST_SCAVENGE;
            } else if (stock_food.eggs(b, a)) |nest| {
                state = ST.ST_SCAVENGE;
                time = herd.egg_time;
                @import("brood.zig").strikeThief(b, &b.ecology.nests.items[nest], a.x, a.z);
            }
        }
    }
    if (state == ST.ST_GRAZE and (stock_day.foodAt(b, a, cx, cz) <= 0.001 or !freshStockGround(b, i))) return false;
    action.* = .{ .action = .eat, .remaining = time };
    // A played animal has no other use for this clock. It marks a meal of
    // eggs, so a carcass that runs out is not finished with an egg.
    b.stock.social[i].rest = if (time == herd.egg_time) herd.egg_time else 0;
    a.state = @floatFromInt(state);
    return true;
}

pub fn strike(s: *Sim, h: Handle, dx: f64, dz: f64) !bool {
    try check(dx, dz);
    const b = try take(s, h);
    const d = b.kernel.dinoRow(h.index);
    const p = &b.plans[h.index];
    if (p.wild.manual.action == .rest or p.wild.manual.recovering()) return false;
    // From the water it lunges. A second press lets go of what it holds.
    if (p.wild.manual.action == .grip) {
        var turn = behavior.Turn{ .batch = b };
        try lurker.letGo(&turn, h.index);
        lurker.finish(b, h.index);
        return true;
    }
    if (lurker.inWater(d) and lurker.ambusher(b, h.index)) return lurker.spring(b, h.index, dx, dz);
    if (!strike_move.start(&p.wild.manual, dx, dz, d.heading, strike_move.period(b, h.index))) return false;
    p.route.clear();
    hunting.forget(d);
    p.wild.food = .none;
    p.wild.food_cell = -1;
    d.state = if (d.has(sp.CARNIVORE)) DS.DS_HUNT else DS.DS_IDLE;
    return true;
}
pub fn strikeStock(s: *Sim, n: u32, dx: f64, dz: f64) !bool {
    try check(dx, dz);
    const i = try takeStock(s, n);
    const b = &s.population.?.herd;
    const a = b.kernel.stockRow(i);
    if (b.stock.social[i].manual.action == .rest) return false;
    if (!strike_move.start(&b.stock.social[i].manual, dx, dz, a.heading, strike_move.stockPeriod(a))) return false;
    b.kernel.giveUp(i, a);
    a.put(SF.SF_HEAD_DOWN, false);
    a.state = ST.ST_DEFEND;
    return true;
}

/// B lies down to sleep as it does for the owner, or gets up again. The
/// owner's rules hold: tired enough, on dry ground, and standing still.
pub fn rest(s: *Sim, h: Handle) !void {
    const b = try take(s, h);
    const d = b.kernel.dinoRow(h.index);
    const p = &b.plans[h.index];
    const a = &p.wild.manual;
    if (a.action == .rest) {
        if (tired.dropped(d, p)) return error.TooTiredToWake;
        return getUp(d, a);
    }
    if (!tired.canLie(d, p)) return error.FindDryGround;
    // A drink can wait, and it takes long.
    if (a.recovering() or (a.action != .none and a.action != .drink)) return error.AnimalBusy;
    if (p.fatigue < nap_from) return error.NotTired;
    lieDown(d, p);
}
/// It takes a moment to stand before it walks (`tired.rise_s`).
fn getUp(d: *an.Dino, a: *Manual) void {
    if (d.state != DS.DS_DOZE) return;
    d.state = DS.DS_IDLE;
    a.remaining = tired.rise_s;
}
fn lieDown(d: *an.Dino, p: *@import("dinos.zig").Plan) void {
    hunting.forget(d);
    p.route.clear();
    p.wild.food = .none;
    p.wild.food_cell = -1;
    p.wild.manual = .{ .action = .rest, .remaining = tired.rise_s };
    d.state = DS.DS_DOZE;
}

/// The same for a goat or pig.
pub fn restStock(s: *Sim, n: u32) !void {
    const i = try takeStock(s, n);
    const b = &s.population.?.herd;
    const a = b.kernel.stockRow(i);
    const manual = &b.stock.social[i].manual;
    const fatigue = b.kernel.stock_tired.items[i];
    if (manual.action == .rest) {
        if (!stockAsleep(b, i)) return;
        if (fatigue >= tired.winded) return error.TooTiredToWake;
        return getUpStock(a, manual);
    }
    if (swimming(a)) return error.FindDryGround;
    if (manual.recovering() or (manual.action != .none and manual.action != .drink)) return error.AnimalBusy;
    if (fatigue < nap_from) return error.NotTired;
    lieDownStock(b, i);
}
fn getUpStock(a: *an.Stock, manual: *Manual) void {
    a.state = ST.ST_WATCH;
    manual.remaining = tired.rise_s;
}
fn lieDownStock(b: *Batch, i: usize) void {
    const a = b.kernel.stockRow(i);
    b.kernel.giveUp(i, a);
    a.put(SF.SF_HEAD_DOWN, false);
    a.state = ST.ST_REST;
    b.stock.social[i].manual = .{ .action = .rest, .remaining = tired.rise_s };
}

/// Like the owner a played animal sleeps until rested, and on until morning.
/// It does not sleep through starving or parching, unless it is too tired
/// to be roused.
fn sleptEnough(b: *const Batch, fatigue: f64, by_night: bool, hunger: f64, thirst: f64) bool {
    const night = b.kernel.env.reserve and b.kernel.env.dark and !by_night;
    return (fatigue == 0 and !night) or ((hunger >= 1 or thirst >= 1) and fatigue < tired.winded);
}

fn inReach(g: an.Ground, x: f64, z: f64, reach: f64, dx: f64, dz: f64, target_x: f64, target_z: f64) bool {
    const tx = target_x - x;
    const tz = target_z - z;
    const gap = an.hyp(tx, tz);
    return gap < reach + 1.2 and tx * dx + tz * dz >= gap * 0.5 and g.clear(x, z, target_x, target_z);
}

/// The crosshair and the actual contact tick use the same test. A runner
/// can still move clear during the wind-up.
pub fn canCatch(s: *const Sim) bool {
    const st = &s.scenario;
    if (st.id != .rex) return false;
    const h = st.subject orelse return false;
    if (!controllable(s, h)) return false;
    const b = &s.population.?.herd;
    const d = b.kernel.dinoRow(h.index);
    const p = &b.plans[h.index];
    const reach = 3.4 * p.growth.scale * p.growth.build * (0.4 + 0.6 * d.growth);
    return inReach(an.Ground.now(), d.x, d.z, reach, @sin(st.input.yaw), @cos(st.input.yaw), st.runner.x, st.runner.z);
}

fn contact(b: *Batch, row: usize, stock: bool, manual: Manual, x: f64, z: f64, heading: f64) !void {
    const g = an.Ground.now();
    const k = b.kernel;
    // MissionOwner is independent of the wildlife registry. The player
    // may turn, miss, or lose reach while the jaws are still opening.
    const runner = &b.ecology.traveler;
    if (!stock and runner.runner_for == row) {
        const dx = runner.x - x;
        const dz = runner.z - z;
        const gap = an.hyp(dx, dz);
        if (inReach(g, x, z, strike_move.reach(b, row), manual.dx, manual.dz, runner.x, runner.z)) {
            runner.caught = true;
            if (gap > 0.1) orient(g, k.dinoRow(row), std.math.atan2(dx, dz));
            return;
        }
    }
    try strike_move.played(b, row, stock, manual, x, z, heading);
}

/// The way a played dinosaur faces to drink or to eat a carcass or eggs. Null when
/// it has no need to turn.
fn actionHeading(b: *Batch, i: usize, action: @FieldType(Manual, "action")) ?f64 {
    const d = b.kernel.dinoRow(i);
    switch (action) {
        .drink => return forage.waterHeading(d.x, d.z, d.heading),
        .eat => {
            if (!d.has(sp.CARNIVORE)) return null;
            if (herd.raided(b, i)) |n| {
                const m = &park.world.get().map;
                const cell: i64 = b.ecology.nests.items[n].cell;
                const at = m.cellCenter(@rem(cell, m.n), @divTrunc(cell, m.n));
                return if (an.hyp(at.x - d.x, at.z - d.z) > 0.1) std.math.atan2(at.x - d.x, at.z - d.z) else null;
            }
            const meal = hunting.current(b, d, mealRegion(b, i)) orelse return null;
            return if (meal.distance(d) > 0.1) std.math.atan2(meal.x - d.x, meal.z - d.z) else null;
        },
        .none, .strike, .rest, .lunge, .grip, .held, .fish => return null,
    }
}

const Approach = enum { ready, turning, wait };
/// It pulls up, turns to its water, carcass or nest at its own pace and only then
/// lowers its head (Matt, 2026-12-21: the body snapped round to drink).
/// It eases through the last of the turn with its head already going down.
fn approach(b: *Batch, i: usize, action: @FieldType(Manual, "action"), dt: f64) Approach {
    const d = b.kernel.dinoRow(i);
    const yaw = actionHeading(b, i, action) orelse return .ready;
    const faced = behavior.facing(d.heading, yaw);
    if (d.speed > 0.01) return if (faced) .ready else .wait;
    if (@abs(park.map.wrapPi(yaw - d.heading)) < 0.01) return .ready;
    // Against a fence it drinks or eats from where it stands.
    const free = behavior.turnTo(an.Ground.now(), d, yaw, dt);
    if (!free) return .ready;
    return if (faced) .turning else .wait;
}

pub fn dinoTick(b: *Batch, i: usize, dt: f64) !void {
    const p = &b.plans[i];
    const a = &p.wild.manual;
    const d = b.kernel.dinoRow(i);
    const g = an.Ground.now();
    // A dart puts a played animal to sleep. Leave it asleep until the
    // player is handed back on the next step.
    if (d.state == DS.DS_SLEEP) return;
    tired.tire(d, p, dt, b.kernel.tune.Game_DAY_LENGTH);
    // The player flies it (`player/played_flight.zig`). A dart or a
    // wound brings it down through the flight's own fall.
    if (p.wild.airborne) {
        d.lease = 0;
        d.go = 0;
        return;
    }
    lurker.playedTick(b, i, dt);
    switch (a.action) {
        .lunge, .grip => {
            d.lease = 0;
            d.go = 0;
            return if (a.action == .lunge) lurker.lunge(b, i, dt) else lurker.playedHold(b, i, dt);
        },
        else => {},
    }
    if (p.fatigue >= 1 and a.action == .none and tired.canLie(d, p)) lieDown(d, p);
    const near = approach(b, i, a.action, dt);
    if (a.action == .drink or a.action == .eat) {
        d.state = if (near == .wait) DS.DS_IDLE else if (a.action == .drink) drinking else DS.DS_EAT;
        if (near == .wait) {
            // Still pulling up, it needs the walker to slow it down.
            if (d.speed > 0.01) b.go(i, 0) else d.lease = 0;
            return;
        }
    }
    const before = a.remaining;
    a.remaining = tm.down(before, dt);
    switch (a.action) {
        .rest => {
            if (d.state == DS.DS_DOZE) {
                if (sleptEnough(b, p.fatigue, p.wild.kind.profile().night, d.hunger, d.thirst)) getUp(d, a);
            } else if (a.remaining <= 1e-8) a.* = .{ .dx = a.dx, .dz = a.dz, .run = a.run };
        },
        .none => try walk(d, p, a, if (i < b.kernel.dino_wet.len) b.kernel.dino_wet.items[i] else .{}),
        .drink => a.remaining = swallow(b, .{ .dinosaur = i }, a.remaining, before - a.remaining),
        .eat => {
            if (p.wild.food == .eggs) {
                // One egg an action, swallowed at its end.
                if (herd.raided(b, i)) |nest| {
                    if (a.remaining <= 1e-8) herd.swallowEgg(b, i, nest);
                } else a.remaining = 0;
            } else if (d.has(sp.CARNIVORE)) {
                if (hunting.current(b, d, mealRegion(b, i))) |meal| {
                    if (meal.mealGap(b, d) == null or meal.eat(b, d, p, dt)) a.remaining = 0;
                } else a.remaining = 0;
            } else if (!try plants.eat(b, d, p, dt)) a.remaining = 0;
        },
        .fish => if (a.remaining <= 1e-8) try landFish(b, i),
        .lunge, .grip, .held => {},
        .strike => {
            // A tail swings beside and behind. The body does not turn to the aim.
            if (!strike_move.weapon(b, i).behind()) {
                const yaw = std.math.atan2(a.dx, a.dz);
                const diff = @mod(yaw - d.heading + std.math.pi, 2 * std.math.pi) - std.math.pi;
                orient(g, d, d.heading + std.math.clamp(diff, -1.6 * dt, 1.6 * dt));
            }
            if (strike_move.atImpact(before, a.remaining, strike_move.period(b, i))) try contact(b, i, false, a.*, d.x, d.z, d.heading);
        },
    }
    if (a.action != .none and a.action != .rest and a.remaining <= 1e-8) {
        a.* = .{};
        p.wild.food = .none;
        p.wild.food_cell = -1;
        hunting.forget(d);
        d.state = DS.DS_IDLE;
    }
    if (d.has(sp.DEAD)) return;
    if (near == .turning) {
        d.lease = 0;
        d.go = 0;
        return;
    }
    // Hauled out on land a Deinosuchus cannot sprint, and spent it can
    // only walk (`lurker.playedTick`).
    const hauled = lurker.ashore(b, i) < 1 and !lurker.inWater(d);
    const sprint = bits(d) & an.DF.DF_SPRINT != 0 and !hauled;
    crouch(b, i);
    const go: u32 = if (d.has(sp.STALKING)) an.GO.GO_STALK else if (!a.run or (hauled and tired.isBlown(d))) 0 else if (sprint) an.GO.GO_RUN | an.GO.GO_SPRINT else an.GO.GO_RUN;
    b.go(i, go);
}

fn smooth(from: f64, to: f64, value: f64) f64 {
    const t = std.math.clamp((value - from) / (to - from), 0, 1);
    return t * t * (3 - 2 * t);
}

/// AnimalControl.steer_stock. The tusks travel up through contact, then
/// settle. Negative lift belongs to the drawn pose, outside the saved
/// zero-to-one amount the simulation uses for feeding.
pub fn goreHead(remaining: f64) f64 {
    const t = 1 - remaining / Bite.pig;
    return 0.78 * smooth(0, 0.22, t) - 1.36 * smooth(0.22, 0.44, t) + 0.58 * smooth(0.48, 0.92, t);
}

fn stockTick(b: *Batch, i: usize, dt: f64) !void {
    const k = b.kernel;
    const a = k.stockRow(i);
    const manual = &b.stock.social[i].manual;
    if (manual.action == .drink) if (forage.waterHeading(a.x, a.z, a.heading)) |yaw| {
        const faced = behavior.facing(a.heading, yaw);
        a.state = if (faced) ST.ST_DRINK else ST.ST_WATCH;
        if (!faced) return;
    };
    if (k.stock_tired.items[i] >= 1 and manual.action == .none and !swimming(a)) lieDownStock(b, i);
    const before = manual.remaining;
    manual.remaining = tm.down(before, dt);
    const head: f64 = switch (manual.action) {
        .none, .rest, .lunge, .grip, .held, .fish => 0,
        .drink => 0.88 + 0.05 * @sin(manual.remaining * 14),
        .eat => 0.82 + 0.13 * @sin(manual.remaining * 11),
        .strike => if (a.kind == sp.PIG) @max(0, goreHead(manual.remaining)) else 0,
    };
    a.head += std.math.clamp(head - a.head, -3 * dt, 3 * dt);
    switch (manual.action) {
        .none, .lunge, .grip, .held, .fish => {},
        .rest => if (stockAsleep(b, i)) {
            if (sleptEnough(b, k.stock_tired.items[i], false, a.hunger, a.thirst)) getUpStock(a, manual);
        } else if (manual.remaining <= 1e-8) {
            manual.* = .{ .dx = manual.dx, .dz = manual.dz, .run = manual.run };
        },
        .drink => manual.remaining = swallow(b, .{ .stock = i }, manual.remaining, before - manual.remaining),
        .eat => {
            a.put(SF.SF_HEAD_DOWN, true);
            if (a.state == ST.ST_SCAVENGE) {
                if (b.stock.social[i].rest > 0) {
                    if (stock_food.eggs(b, a)) |nest| {
                        if (manual.remaining <= 1e-8) stock_food.swallowEgg(b, a, nest);
                    } else manual.remaining = 0;
                } else if (stock_food.carrion(b, a, true)) |meal| {
                    stock_food.takeMeat(b, a, meal, dt);
                } else manual.remaining = 0;
            } else if (a.state == ST.ST_GRAZE and !try stock_day.crop(b, i, a, dt)) manual.remaining = 0;
        },
        .strike => {
            if (strike_move.atImpact(before, manual.remaining, strike_move.stockPeriod(a))) try contact(b, i, true, manual.*, a.x, a.z, a.heading);
        },
    }
    if (manual.action != .none and manual.action != .rest and manual.remaining <= 1e-8) {
        manual.* = .{};
        a.put(SF.SF_HEAD_DOWN, false);
        a.state = ST.ST_WATCH;
    }
}

// The kernel leaves controlled hunger, thirst and ordinary recovery to
// Survival.tick_animal. Age and illness are still ordinary kernel work.
pub fn needs(b: *Batch, dt: f64) !void {
    const k = b.kernel;
    const t = &k.tune;
    const days = dt / t.Game_DAY_LENGTH;
    for (k.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = k.dinoRow(i);
        if (bits(d) & controlled == 0 or d.has(sp.DEAD)) continue;
        d.hunger = @min(1, d.hunger + days / @max(0.01, d.meal) * lurker.appetite(b, i));
        d.thirst = @min(1, d.thirst + dt * d.thirst_rate);
        if (d.hunger >= 1) d.health -= @import("condition.zig").drain(&b.plans[i]) * dt / d.starve;
        if (d.thirst >= 1) d.health -= dt / 90;
        if (d.hunger < 0.7 and d.thirst < 0.7 and bits(d) & an.DF.DF_SICK == 0) d.health = @min(b.plans[i].wound.limit(), d.health + dt / 240);
    }
    for (k.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const a = k.stockRow(i);
        if (a.has(SF.SF_DEAD)) continue;
        if (!a.has(SF.SF_CONTROLLED)) {
            // A goat or pig the AI keeps lands its strike here too.
            try strike_move.stockTick(b, i, dt);
            continue;
        }
        a.hunger = @min(1, a.hunger + days / t.Stock_HUNGER_DAYS);
        a.thirst = @min(1, a.thirst + days / k.thirstDays(a));
        if (a.hunger >= 1) a.health -= days / t.Stock_STARVE_DAYS;
        if (a.thirst >= 1) a.health -= days / t.Stock_PARCH_DAYS;
        if (a.health <= 0) {
            @import("../survival/reserve_records.zig").death(b, if (a.thirst >= 1) .thirst else .starved);
            hunting.perish(b, i, a, true);
            continue;
        }
        if (a.hunger < 0.8 and a.thirst < 0.8) a.health = @min(1, a.health + days / t.Stock_HEAL_DAYS);
        try stockTick(b, i, dt);
    }
}

test {
    _ = @import("control_test.zig");
}
