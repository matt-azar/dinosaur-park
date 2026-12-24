//! Daytime grazing, rest and choosing new ground for livestock. Share the
//! current activity's clock. In particular a lost bank, scare or expired
//! nap must not leave a wait running in the next activity.
const std = @import("std");
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const SF = an.SF;
const ST = an.ST;
const RF = an.RF;
const Herd = @import("../dinosaurs/hunting.zig").Herd;
const plants = @import("wild_plants.zig");
const niche = @import("niche.zig");
const memory = @import("../dinosaurs/memory.zig");
const risk = @import("../dinosaurs/risk.zig");
const explore = @import("../dinosaurs/explore.zig");
const trek = @import("../dinosaurs/trek.zig");
const waterside = @import("../dinosaurs/waterside.zig");
const cropping = @import("cropping.zig");
const Batch = @import("../dinosaurs/dinos.zig").DinoBatch;
const Hz = @import("../../integration/clock.zig").HZ;

fn daylight(k: *const an.Animals, tick: u64) f64 {
    const day: u64 = @intFromFloat(k.tune.Game_DAY_LENGTH * Hz);
    const local = (if (k.env.reserve) @import("../survival/reserve.zig").daytimeTick(tick, day) else tick) % day;
    return @as(f64, @floatFromInt(local)) / @as(f64, @floatFromInt(day));
}

fn anchor(a: *an.Stock, x: f64, z: f64) void {
    a.anchor_x = x;
    a.anchor_z = z;
    a.put(SF.SF_ANCHOR, true);
}

fn site(g: an.Ground, index: i64) park.map.Point {
    return g.m.cellCenter(@rem(index, g.n()), @divTrunc(index, g.n()));
}

/// Whether it stands and looks, for its turn at a full bank or for danger. In
/// a reserve it does so to the end before it thinks of water again.
pub fn waits(b: *const Batch, i: usize, a: *const an.Stock) bool {
    return b.kernel.env.reserve and a.state == ST.ST_WATCH and b.stock.social[i].rest > 0 and an.care(a.thirst, 0) > 0;
}

pub fn water(self: *Herd, i: usize, a: *an.Stock, flags: u32, elapsed: f64, need: f64) !bool {
    const k = self.batch.kernel;
    const g = an.Ground.now();
    const data = &self.batch.stock.social[i];
    // One that waits its turn or keeps watch finishes its look first.
    if (waits(self.batch, i, a) and data.rest > elapsed) {
        data.rest -= elapsed;
        return true;
    }
    var bad_x: i32 = -1000;
    var bad_z: i32 = -1000;
    if (a.state == ST.ST_WATER) {
        const x = g.cellOf(a.goal_x);
        const z = g.cellOf(a.goal_z);
        data.rest += elapsed;
        if (a.has(SF.SF_GOAL) and data.rest <= 90 and an.hyp(a.x - a.goal_x, a.z - a.goal_z) > 1.6 and
            k.ok(a, a.goal_x, a.goal_z) and g.byWater(x, z, k.env.reserve)) return true;
        // The water can have disappeared under a moving animal's goal.
        // The nearest alternative is more useful than a stale path.
        k.giveUp(i, a);
        bad_x = x;
        bad_z = z;
        a.state = ST.ST_GRAZE;
    }
    data.rest = 0;
    // The leader takes the herd to water, and not for every sip. Until it is
    // badly off, any other drinks only close by: one that wanders off alone
    // is easy prey, and one seldom beside a mate has fewer young.
    const near = a.herd > 1 and a.thirst <= @as(f64, if (flags & RF.RF_LEAD != 0) 0.4 else 0.55);
    const reach = @min(@as(f64, if (near) 20 else std.math.inf(f64)), @import("../dinosaurs/needs.zig").detour(need));
    // The need weighed against where the herd was attacked (`risk.zig`).
    const who = memory.livestock(a);
    var dangers: risk.Dangers = .{};
    dangers.recall(self.batch, who, an.care(a.thirst, 0));
    const known = risk.Known.of(self.batch, who);
    const aware = explore.Aware.of(self.batch, who, a.x, a.z);
    const range = risk.range(self.batch, who, a, k.tune.Stock_WATER_REACH);
    const foul = @import("../dinosaurs/drinking.zig").avoid_m * an.care(a.thirst, 0);
    const drinkers = waterside.held(self.batch, .{ .stock = i });
    var ask: an.Animals.BankAsk = .{
        .danger = dangers.slice(),
        .known = known.slice(),
        .aware = aware.slice(),
        .foul = foul,
        .x = a.x,
        .z = a.z,
        .region = @intFromFloat(a.region),
        .reach = @min(reach, range),
        .bad_x = bad_x,
        .bad_z = bad_z,
        // Not the very same cell as the rest of its herd.
        .spread = @intFromFloat(a.number),
    };
    var found = waterside.choose(k, ask, &drinkers, .wait);
    if (found.bank < 0 and bad_x >= 0) {
        ask.bad_x, ask.bad_z = .{ -1000, -1000 };
        found = waterside.choose(k, ask, &drinkers, .wait);
    }
    const bank = found.bank;
    if (bank < 0) {
        // The herd knows of no water, or what it knew has gone and it is
        // badly off, so it goes and looks for some.
        if (near or (!explore.lost(self.batch, g, who, @intFromFloat(a.region)) and a.thirst < risk.parched)) return false;
        if (a.state == ST.ST_MOVE and a.has(SF.SF_GOAL)) return true;
        const q = explore.stockForWater(self.batch, a, park.world.get().tick) orelse return false;
        if (!try self.go(i, a, q.x, q.z, a.thirst > 0.8, ST.ST_MOVE)) return false;
        if (flags & RF.RF_LEAD != 0 and !trek.travels(self.batch, a)) anchor(a, q.x, q.z);
        return true;
    }
    const q = site(g, bank);
    if (found.wait) {
        waterside.standBy(self.batch, i, q.x, q.z);
        return true;
    }
    if (!try self.go(i, a, q.x, q.z, a.thirst > 0.8, ST.ST_WATER)) return false;
    // A herd on a journey waits at the end of the leg, or each drink would
    // take it back.
    if (flags & RF.RF_LEAD != 0 and !trek.travels(self.batch, a)) anchor(a, q.x, q.z);
    return true;
}

/// Trees feed a goat or pig a little worse than fresh grass does.
const browse = 0.7;
/// What a goat or pig can eat at a cell, 0 to 1: the grass, or the trees
/// beside it once those are richer. Trees stay green through the dry season.
pub fn foodAt(b: *const Batch, a: *const an.Stock, cx: i32, cz: i32) f64 {
    const grass = b.kernel.grass().at(an.Ground.now(), cx, cz);
    return if (grass >= browse) grass else @max(grass, browse * plants.fodder(b, a, cx, cz).left);
}

/// How far a refuge outweighs other ground for one that is not hungry. By
/// half hungry it leaves for food, or it would starve on a bare crag.
const shelter = 10.0;
/// And how far a place where one of them was killed counts against it. The
/// lushest grass is worth 8.
const dread_ground = 14.0;

// A random sample of six cells, as for a herd split. Goats prefer a
// slope uphill and pigs favor low ground, each within its niche. A hungry
// one looks for grass before anything else.
pub fn fresh(b: *const Batch, a: *const an.Stock, cx: f64, cz: f64, reach: i32, rng: *park.rng.Rng, bed: bool) ?park.map.Point {
    const k = b.kernel;
    const g = an.Ground.now();
    const refuge = shelter * if (bed) 1 else @max(0, 1 - 2 * a.hunger);
    const width: u64 = @intCast(reach * 2 + 1);
    const liking: f64 = if (a.hunger > 0.4) 2 else 10;
    var best: f64 = -std.math.inf(f64);
    var at: ?park.map.Point = null;
    for (0..@as(usize, if (bed) 8 else 6)) |_| {
        const x = g.cellOf(cx) + @as(i32, @intCast(rng.below(width))) - reach;
        const z = g.cellOf(cz) + @as(i32, @intCast(rng.below(width))) - reach;
        if (!g.walkable(x, z) or !k.ok(a, g.center(x), g.center(z))) continue;
        const candidate = g.m.cellCenter(x, z);
        const food = foodAt(b, a, x, z);
        const liked = refuge * an.haven(a, g, x, z) + if (bed)
            rng.float() + food * 2 + (if (a.kind == sp.GOAT) candidate.y * 0.6 else g.m.treeFraction(x, z, 2) * 12)
        else
            liking * niche.suit(g.m, if (a.kind == sp.GOAT) .goat else .pig, x, z) + candidate.y * @as(f64, if (a.kind == sp.GOAT) 0.4 else -0.4) + food * 8 + rng.range(0, 2);
        const score = liked - dread_ground * an.care(a.thirst, a.hunger) * risk.dread(b, memory.livestock(a), candidate.x, candidate.z);
        if (score <= best) continue;
        best = score;
        at = candidate;
    }
    return at;
}

/// Where it looks for food: round it, or on a journey some way on, so that
/// the herd grazes as it goes.
fn ahead(b: *const Batch, a: *const an.Stock) park.map.Point {
    const g = an.Ground.now();
    const c = g.m.cellOf(a.anchor_x, a.anchor_z);
    if (!trek.travels(b, a) or !g.m.inBounds(c.x, c.z)) return .{ .x = a.x, .y = a.y, .z = a.z };
    const to = trek.onward(g, a.x, a.z, @intCast(g.m.index(c.x, c.z)));
    return g.m.cellCenter(to[0], to[1]);
}

fn due(tick: u64, elapsed: f64, seconds: u64) bool {
    const interval = seconds * Hz;
    const steps: u64 = @intFromFloat(@max(1, @round(elapsed * Hz)));
    return tick >= interval and tick % interval < steps;
}

pub fn lead(self: *Herd, i: usize, a: *an.Stock, flags: u32, elapsed: f64, tick: u64) !bool {
    const b = self.batch;
    const k = b.kernel;
    if (a.mother >= 0 or a.has(SF.SF_GOAL) or a.hunger > 0.55 or a.thirst > 0.55) return false;
    const g = an.Ground.now();
    const t = daylight(k, tick);
    if (b.ecology.storm) {
        if (a.state != ST.ST_SHELTER and a.hunger < 0.5) {
            const cell = k.shadeNear(a, 10);
            if (cell >= 0) {
                const q = site(g, cell);
                if (flags & RF.RF_LEAD != 0) anchor(a, q.x, q.z);
                if (an.hyp(a.x - q.x, a.z - q.z) >= 0.8) return self.go(i, a, q.x, q.z, false, ST.ST_SHELTER);
            }
        }
        return false;
    }
    if (flags & RF.RF_LEAD == 0 or k.env.dark or t < 0.02 or t > 0.93) return false;
    // On a journey its ground is where the leg ends, and it sleeps on the way.
    if (trek.travels(b, a)) return false;
    const number: u64 = @intFromFloat(a.number);
    if (t > 0.86) {
        // Avoid sending a group on another long daytime grazing trip
        // while it gathers on high ground or in cover before dusk.
        if (t - elapsed / k.tune.Game_DAY_LENGTH <= 0.86) {
            var rng = park.rng.at(park.world.get().seed, number, tick, 0x62656473);
            if (fresh(b, a, a.x, a.z, 12, &rng, true)) |q| anchor(a, q.x, q.z);
        }
        return false;
    }
    if (a.kind == sp.PIG and t > 0.36 and t < 0.62 and a.hunger < 0.5 and b.stock.social[i].pastime_cool == 0 and
        due(tick, elapsed, 12) and flags & RF.RF_BY_WATER == 0)
    {
        const bank = k.bankNear(a, 70);
        if (bank >= 0) {
            const q = site(g, bank);
            anchor(a, q.x, q.z);
            return self.go(i, a, q.x, q.z, false, ST.ST_MOVE);
        }
    }
    if (due(tick, elapsed, 50 + number *% 37 % 81)) {
        var rng = park.rng.at(park.world.get().seed, number, tick, 0x6c656164);
        for (0..3) |_| {
            const q = fresh(b, a, a.anchor_x, a.anchor_z, 12, &rng, false) orelse continue;
            if (an.hyp(q.x - a.anchor_x, q.z - a.anchor_z) <= 4) continue;
            anchor(a, q.x, q.z);
            break;
        }
    }
    return false;
}

fn rest(a: *an.Stock, state: u32) void {
    a.state = @floatFromInt(state);
    a.put(SF.SF_HEAD_DOWN, false);
}

/// Free to look up from what it does. One that badly needs water or food
/// carries on.
fn heeds(a: *const an.Stock) bool {
    if (a.has(SF.SF_DEAD | SF.SF_GONE | SF.SF_CONTROLLED) or a.scare_t > 0 or a.hunger > 0.9 or a.thirst > 0.8) return false;
    return switch (@as(u8, @intFromFloat(a.state))) {
        ST.ST_GRAZE, ST.ST_MOVE, ST.ST_FORAGE, ST.ST_WATCH, ST.ST_DRINK, ST.ST_SCAVENGE, ST.ST_CURIOUS, ST.ST_SHADE => true,
        else => false,
    };
}

/// How near to (x, z) the straight way to its goal leads.
fn passes(a: *const an.Stock, x: f64, z: f64) f64 {
    const dx = a.goal_x - a.x;
    const dz = a.goal_z - a.z;
    const along = std.math.clamp(((x - a.x) * dx + (z - a.z) * dz) / @max(0.01, dx * dx + dz * dz), 0, 1);
    return an.hyp(a.x + along * dx - x, a.z + along * dz - z);
}

/// Walks off from a carnivore at (x, z) that has come near without hunting
/// (`wary.zig` for the dinosaurs).
pub fn giveWay(herd: *Herd, i: usize, a: *an.Stock, x: f64, z: f64) !bool {
    const reserve = herd.batch.kernel.env.reserve;
    const gap = an.hyp(a.x - x, a.z - z);
    // One that drinks finishes first, or it would be back for each sip.
    if (!heeds(a) or a.state == ST.ST_DRINK or gap >= an.calm_m * @as(f64, if (reserve) 1 else an.pen_share)) return false;
    // Already on its way to somewhere clear of it.
    if (a.has(SF.SF_GOAL) and an.hyp(a.goal_x - x, a.goal_z - z) > gap + 2 and passes(a, x, z) > gap - 1) return true;
    const away = std.math.atan2(a.x - x, a.z - z);
    const far: f64 = if (reserve) 12 else 6;
    for ([_]f64{ 0, 0.7, -0.7, 1.3, -1.3 }) |turn| {
        if (try herd.go(i, a, a.x + far * @sin(away + turn), a.z + far * @cos(away + turn), false, ST.ST_MOVE)) return true;
    }
    return false;
}

/// Half noticing a hunter at (x, z), it stops, lifts its head and looks that
/// way.
pub fn uneasy(b: *@import("../dinosaurs/dinos.zig").DinoBatch, i: usize, a: *an.Stock, x: f64, z: f64) bool {
    if (!heeds(a)) return false;
    b.kernel.giveUp(i, a);
    rest(a, ST.ST_WATCH);
    a.threat_x = x;
    a.threat_z = z;
    a.put(SF.SF_THREAT, true);
    b.stock.social[i].rest = 2;
    return true;
}

/// Head down on the grass where it stands for `seconds`. False once the
/// spot is cropped or bare.
pub fn crop(b: *Batch, i: usize, a: *an.Stock, seconds: f64) !bool {
    const k = b.kernel;
    const time = b.stock.crops[i].take(a.x, a.z, cropping.stock_reach, cropping.stock_s, seconds);
    if (time <= 0) return false;
    const days = time / k.tune.Game_DAY_LENGTH;
    const g = an.Ground.now();
    const cx = g.cellOf(a.x);
    const cz = g.cellOf(a.z);
    if (foodAt(b, a, cx, cz) <= k.grass().at(g, cx, cz)) return k.eat(a, days) < 2;
    const stomach = k.kindOf(a).eat * k.sizeOf(a);
    const bite = @min(a.hunger, days / k.tune.Stock_MEAL_DAYS);
    const got = try plants.strip(b, a, plants.fodder(b, a, cx, cz).cell, bite * stomach * plants.patch_kg) / (stomach * plants.patch_kg);
    a.hunger = @max(0, a.hunger - got);
    return got >= 0.2 * bite;
}

const Mover = struct {
    b: *const Batch,
    a: *an.Stock,
    mother: ?*const an.Stock,
    pub fn food(m: Mover, cx: i32, cz: i32) f64 {
        return foodAt(m.b, m.a, cx, cz);
    }
    pub fn fits(m: Mover, x: f64, z: f64) bool {
        // Farther than this a young one is called back (`follow`).
        if (m.mother) |o| if (an.hyp(x - o.x, z - o.z) > @import("stock_routine.zig").by_mother - 0.1) return false;
        return m.b.kernel.ok(m.a, x, z) and an.Ground.now().clear(m.a.x, m.a.z, x, z);
    }
};

/// Off to better grass some way off, or farther on along a journey.
fn forage(self: *Herd, i: usize, a: *an.Stock, rng: *park.rng.Rng) !bool {
    const from = ahead(self.batch, a);
    const at = fresh(self.batch, a, from.x, from.z, 10, rng, false) orelse return false;
    const g = an.Ground.now();
    return foodAt(self.batch, a, g.cellOf(at.x), g.cellOf(at.z)) >= 0.08 and
        an.hyp(at.x - a.x, at.z - a.z) > cropping.stock_reach + 0.5 and
        try self.go(i, a, at.x, at.z, false, ST.ST_FORAGE);
}

/// Head up and a few steps on, within its herd. A hungry one with no grass
/// that near looks farther off. With nowhere to go it looks up until the
/// grass here is worth it again.
fn moveOn(self: *Herd, i: usize, a: *an.Stock, rng: *park.rng.Rng) !void {
    const k = self.batch.kernel;
    const mother = if (a.mother < 0) null else k.stockAt(@intFromFloat(a.mother));
    // On a journey each step leads a little farther on.
    const onward = mother == null and trek.travels(self.batch, a);
    const q = cropping.next(.{
        .x = a.x,
        .z = a.z,
        .heading = a.heading,
        .near = cropping.stock_reach + 0.6,
        .far = cropping.stock_reach + 2.5,
        .least = 0.08,
        .spot = self.batch.stock.crops[i],
        // The walker may stop half a meter short.
        .clear = cropping.stock_reach + 0.5,
        .center = if (onward) ahead(self.batch, a) else if (a.herd > 1) .{ .x = a.center_x, .y = 0, .z = a.center_z } else null,
        .spread = if (onward) 0 else @import("stock_bands.zig").spread(a),
    }, rng, Mover{ .b = self.batch, .a = a, .mother = mother });
    if (q) |at| if (try self.go(i, a, at.x, at.z, false, ST.ST_GRAZE)) return;
    if (mother == null and a.hunger > 0.4 and try forage(self, i, a, rng)) return;
    a.put(SF.SF_HEAD_DOWN, self.batch.stock.crops[i].fresh(a.x, a.z, cropping.stock_reach, cropping.stock_s));
    self.batch.stock.social[i].rest = rng.range(2, 5);
}

pub fn graze(self: *Herd, i: usize, a: *an.Stock, flags: u32, rng: *park.rng.Rng, elapsed: f64, tick: u64) !void {
    const b = self.batch;
    const k = b.kernel;
    const data = &b.stock.social[i];
    const g = an.Ground.now();
    const t = daylight(k, tick);
    const noon = t > 0.36 and t < 0.62;
    if ((k.env.dark or t > 0.93 or t < 0.02) and (!k.env.dark or (!@import("stock_routine.zig").forages(a) and a.thirst < 0.55))) {
        data.rest = 0;
        return rest(a, ST.ST_REST);
    }
    if (b.ecology.storm and a.hunger < 0.5 and a.thirst < 0.55) {
        data.rest = 0;
        return rest(a, ST.ST_SHELTER);
    }
    if (a.state == ST.ST_REST or a.state == ST.ST_WALLOW or a.state == ST.ST_WATCH or a.state == ST.ST_SHADE) {
        data.rest = @max(0, data.rest - elapsed);
        if (data.rest > 0 and a.hunger < 0.6 and a.thirst < 0.55) {
            if (a.state == ST.ST_WALLOW) a.mud = 1;
            return;
        }
        if (a.state == ST.ST_WALLOW) data.pastime_cool = rng.range(200, 400);
        data.rest = 0.5;
    } else if (a.state != ST.ST_GRAZE) data.rest = 0;
    a.state = ST.ST_GRAZE;
    const down = a.has(SF.SF_HEAD_DOWN);
    if (down) {
        const more = if (a.hunger > 0.02) try crop(b, i, a, elapsed) else b.stock.crops[i].take(a.x, a.z, cropping.stock_reach, cropping.stock_s, elapsed) > 0;
        if (!more) data.rest = 0;
    }
    const seek = a.hunger > 0.4;
    const bare = seek and foodAt(b, a, g.cellOf(a.x), g.cellOf(a.z)) < 0.08;
    if (bare) {
        const from = ahead(b, a);
        if (fresh(b, a, from.x, from.z, 10, rng, false)) |q| {
            if (try self.go(i, a, q.x, q.z, false, ST.ST_FORAGE)) {
                if (flags & RF.RF_LEAD != 0 and !trek.travels(b, a)) anchor(a, q.x, q.z);
                return;
            }
        }
    }
    data.rest = @max(0, data.rest - elapsed);
    if (data.rest > 0) return;
    const cropped = b.stock.crops[i].stale(a.x, a.z, cropping.stock_reach, cropping.stock_s);
    if (seek and cropped) return moveOn(self, i, a, rng);
    if (seek and !bare) {
        data.rest = rng.range(6, 12);
        a.put(SF.SF_HEAD_DOWN, true);
        return;
    }
    // A tired one naps through the middle of the day.
    if (noon and a.hunger < 0.4 and k.stock_tired.items[i] > park.tiredness.light) return @import("stock_rest.zig").lieDown(self, i, a);
    if (a.mother < 0) {
        if (noon and a.kind == sp.GOAT and a.hunger < 0.35 and a.thirst < 0.5 and rng.float() < 0.3) {
            const shade = k.shadeNear(a, 6);
            if (shade >= 0) {
                const q = site(g, shade);
                if (an.hyp(a.x - q.x, a.z - q.z) < 0.8 or try self.go(i, a, q.x, q.z, false, ST.ST_SHADE)) {
                    data.rest = rng.range(30, 60);
                    return rest(a, ST.ST_SHADE);
                }
            }
        }
        if (noon and a.kind == sp.PIG and flags & RF.RF_BY_WATER != 0 and data.pastime_cool == 0 and
            g.freshBank(g.cellOf(a.x), g.cellOf(a.z)))
        {
            data.rest = rng.range(25, 45);
            a.mud = 1;
            return rest(a, ST.ST_WALLOW);
        }
        if (a.herd >= 4 and flags & RF.RF_ADULT != 0 and flags & RF.RF_WATCHED == 0 and rng.float() < 0.5) {
            data.rest = rng.range(4, 9);
            a.put(SF.SF_THREAT, false);
            return rest(a, ST.ST_WATCH);
        }
        if (a.kind == sp.GOAT and flags & RF.RF_ADULT != 0 and @import("stock_bout.zig").offer(b, i, rng)) return;
        if (a.kind == sp.GOAT and a.hunger < 0.15 and rng.float() < 0.15) {
            data.rest = rng.range(20, 40);
            return rest(a, ST.ST_REST);
        }
    }
    if (down and cropped) return moveOn(self, i, a, rng);
    if (down and rng.float() < 0.45) {
        a.put(SF.SF_HEAD_DOWN, false);
        data.rest = rng.range(1.5, 4);
    } else if (!cropped and rng.float() < 0.5) {
        a.put(SF.SF_HEAD_DOWN, true);
        data.rest = rng.range(4, 11);
    } else {
        a.put(SF.SF_HEAD_DOWN, false);
        const angle = rng.range(0, std.math.tau);
        const distance = 3.5 * @sqrt(rng.float());
        _ = try self.go(i, a, a.x + @sin(angle) * distance, a.z + @cos(angle) * distance, false, ST.ST_GRAZE);
        data.rest = rng.range(2, 5);
    }
}
