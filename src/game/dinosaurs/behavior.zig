//! The park's common land routines from Dinosaur._live and DinoRoutine.
//! Replay supplies recorded commands separately. Here each animal chooses
//! its own way through the shared map and remembers it across ticks.
const std = @import("std");
const rules = @import("content").rules;
const park = @import("park");
const tm = park.timers;
const dinos = @import("dinos.zig");
const hunting = @import("hunting.zig");
const bite = @import("bite.zig");
const chase = @import("chase.zig");
const stalking = @import("stalking.zig");
const flight = @import("../wildlife/wild_flight.zig");
const water = @import("../wildlife/wild_water.zig");
const habits = @import("habits.zig");
const needs_of = @import("needs.zig");
const tired = @import("rest.zig");
const risk = @import("risk.zig");
const explore = @import("explore.zig");
const memory = @import("memory.zig");
const drinking = @import("drinking.zig");
const waterside = @import("waterside.zig");
const Registry = @import("../simulation/entities.zig").Registry;
const leisure = @import("leisure.zig");
const brood = @import("brood.zig");
const social = @import("herd.zig");
const niche = @import("../wildlife/niche.zig");
const plants = @import("../wildlife/wild_plants.zig");
const cropping = @import("../wildlife/cropping.zig");
const elbow_room = @import("elbow_room.zig");
const animal = park.animals;
const Animals = animal.Animals;
const Ground = animal.Ground;
const sp = park.spatial;
const DS = animal.DS;
const DE = animal.DE;
const Shape = park.map.Shape;

// Dinosaur.State numbers, including the states only the script uses.
pub const State = enum(u8) {
    idle = DS.DS_IDLE,
    wander = 1,
    to_food = 2,
    eat = DS.DS_EAT,
    to_water = DS.DS_TO_WATER,
    drink = 5,
    hunt = DS.DS_HUNT,
    flee = DS.DS_FLEE,
    rampage = DS.DS_RAMPAGE,
    follow = 14,
    greet = DS.DS_GREET,
    fight = DS.DS_FIGHT,
    defend = DS.DS_DEFEND,
    spar = 27,
    play = DS.DS_PLAY,
    sleep = DS.DS_SLEEP,
    to_rest = 11,
    doze = DS.DS_DOZE,
    watch = DS.DS_WATCH,
    patrol = 16,
    investigate = 17,
    to_swim = 18,
    swim = DS.DS_SWIM,
    fish = 20,
    wade = 22,
    ambush = DS.DS_AMBUSH,
    return_bank = DS.DS_RETURN_BANK,
    yield = 26,
    wallow = 29,
    bask = DS.DS_BASK,
    _,
};

/// Counts for this run only. A meal or drink counts at the first bite or sip,
/// and a meal of grass on each spot.
pub const Stats = struct {
    decisions: u64 = 0,
    routes: u64 = 0,
    meals: u64 = 0,
    meat_meals: u64 = 0,
    hunts: u64 = 0,
    kills: u64 = 0,
    releases: u64 = 0,
    drinks: u64 = 0,
    blocked: u64 = 0,
    rests: u64 = 0,
    deaths: u64 = 0,
    /// The row of the last dinosaur that died, plus one (0 = none). The
    /// death notice points at it so the player can go to the body.
    last_dead: u64 = 0,

    pub fn add(self: *Stats, tick: Stats) void {
        inline for (comptime std.meta.fieldNames(Stats)) |field| {
            if (comptime std.mem.eql(u8, field, "last_dead")) {
                if (tick.last_dead != 0) self.last_dead = tick.last_dead;
            } else @field(self, field) += @field(tick, field);
        }
    }
};

pub const Turn = struct {
    batch: *dinos.DinoBatch,
    guests: ?*const Registry = null,
    // Guests seen through a viewing dome's glass, hidden from `guests`.
    domes: []const @import("../buildings/dome_guests.zig").Spot = &.{},
    stats: Stats = .{},
    // Spread a simultaneous release over several ticks. The animals whose
    // searches wait keep walking and look again on their next decision.
    searches: usize = dinos.route_budget,
};

/// Decides for a hunter in place of its routine, and returns false to leave
/// it to the routine. Null in the game: only the pack trainer sets it
/// (`training/pilot.zig`).
pub var pilot: ?*const fn (*Turn, usize, f64) error{OutOfMemory}!bool = null;

/// Needs, decisions, then movement for the entire herd, as in Dinosaur.Herd.
pub fn step(batch: *dinos.DinoBatch, tick: u64, dt: f64) !Stats {
    return stepWithGuests(batch, tick, dt, null, &.{});
}

pub fn stepWithGuests(batch: *dinos.DinoBatch, tick: u64, dt: f64, guests: ?*const Registry, domes: []const @import("../buildings/dome_guests.zig").Spot) !Stats {
    var turn: Turn = .{ .batch = batch, .guests = guests, .domes = domes };
    const kernel = batch.kernel;
    turn.stats.releases = try hunting.supply(batch, tick, dt);
    try @import("animal_control.zig").needs(batch, dt);
    batch.begin(tick, dt);
    const needs = kernel.d_events.slice();
    var i: usize = 0;
    while (i < needs.len) : (i += 2) {
        if (needs[i + 1] != DE.DE_END) continue;
        const id: usize = @intCast(needs[i]);
        @import("../survival/reserve_records.zig").natural(batch, kernel.dinoRow(id));
        @import("riding.zig").fall(batch, id);
        hunting.fallen(kernel.dinoRow(id), &batch.plans[id]);
        turn.stats.deaths += 1;
        turn.stats.last_dead = id + 1;
    }
    if (batch.ecology.lightning) {
        batch.ecology.lightning = false;
        try @import("signals.zig").thunder(&turn, tick);
    }
    const due = kernel.d_due.slice();
    const start = dinos.firstDue(tick, due.len / 2) * 2;
    for (0..due.len / 2) |index| {
        i = start + 2 * index;
        if (i >= due.len) i -= due.len;
        const id: usize = @intFromFloat(due[i]);
        const d = kernel.dinoRow(id);
        if (batch.plans[id].impact.fall != .none) {
            d.lease = 0;
            continue;
        }
        if (d.has(sp.DEAD)) {
            @import("animal_carrion.zig").dinosaur(batch, id, due[i + 1]);
            d.lease = 0;
            continue;
        }
        if (d.has(sp.CARRIED)) {
            d.lease = 0;
            continue;
        }
        if (@as(u32, @intFromFloat(d.dflags)) & animal.DF.DF_CONTROLLED != 0) {
            try @import("animal_control.zig").dinoTick(batch, id, dt);
            continue;
        }
        // One in another's jaws takes no step of its own, nor does the one
        // holding it until it lets go or its prey is dead.
        switch (batch.plans[id].wild.manual.action) {
            .held => {
                @import("../wildlife/lurker.zig").heldTick(batch, id, false, due[i + 1]);
                continue;
            },
            .grip => {
                try @import("../wildlife/lurker.zig").holdOn(&turn, id, due[i + 1]);
                continue;
            },
            // Prey carries the one on its back (`riding.step`).
            .ride => {
                d.lease = 0;
                continue;
            },
            else => {},
        }
        // A defending or bitten animal lands its blow beside its routine.
        // So does a hunter its bite, and it waits a moment after it.
        try @import("strike.zig").dinoTick(&turn, id, due[i + 1]);
        if (pilot) |decide| if (try decide(&turn, id, due[i + 1])) continue;
        var routine = Routine.init(&turn, id, kernel.dino_region.items[id], tick);
        try routine.live(due[i + 1]);
        if (routine.plan.wild.airborne or water.moving(d) or flight.afloat(&routine)) {
            // The walker leaves a swimmer alone, so it turns here.
            if (water.moving(d)) if (routine.look) |heading| {
                _ = turnTo(routine.g, d, heading, due[i + 1]);
            };
            d.lease = 0;
            d.go = 0;
            continue;
        }
        // It sprints for its life, or after prey that can sprint too. People
        // can't, so it runs them down.
        const all_out = animal.GO.GO_RUN | animal.GO.GO_SPRINT;
        const go: u32 = switch (state(d)) {
            .hunt => if (d.has(sp.STALKING)) animal.GO.GO_STALK else if (d.skip >= 0 or d.target >= 0) all_out else animal.GO.GO_RUN,
            // Under a rider it bucks as it runs (`riding.ride`).
            .flee => if (kernel.dino_mount.items[id] == .ridden) animal.GO.GO_RUN else all_out,
            .defend, .fight, .play => animal.GO.GO_RUN,
            else => 0,
        };
        if (state(d) == .hunt and @import("bite.zig").close(batch, id, go, due[i + 1])) continue;
        if (routine.look) |heading| if (routine.plan.route.empty()) {
            batch.face(id, heading);
            continue;
        };
        batch.go(id, go);
    }
    _ = try batch.finishMove(dt);
    const events = kernel.d_events.slice();
    i = 0;
    while (i < events.len) : (i += 2) {
        if (events[i + 1] & DE.DE_BLOCKED == 0) continue;
        const id: usize = @intCast(events[i]);
        const p = &batch.plans[id];
        turn.stats.blocked += 1;
        const d = kernel.dinoRow(id);
        refuse(p, d);
        // The clock of a chase of the player runs on (`hunting_owner.live`).
        const patience = if (state(d) == .hunt and d.skip < 0 and d.target < 0) p.timer else 0;
        pause(p, d, .idle, patience);
    }
    const conditions = kernel.env;
    defer kernel.env = conditions;
    const owner = &batch.ecology.traveler;
    kernel.env.player_on = owner.active and owner.stock == null;
    kernel.env.player_x = owner.x;
    kernel.env.player_z = owner.z;
    @import("../wildlife/stock_traffic.zig").snapshot(kernel, guests);
    try hunting.move(batch, tick, dt);
    try @import("riding.zig").step(batch, dt);
    try @import("../wildlife/flyer_load.zig").step(batch, dt);
    turn.stats.kills += batch.ecology.kills;
    turn.stats.deaths += batch.ecology.deaths;
    if (batch.ecology.last_dead != 0) turn.stats.last_dead = batch.ecology.last_dead;
    batch.ecology.kills = 0;
    batch.ecology.deaths = 0;
    batch.ecology.last_dead = 0;
    return turn.stats;
}

pub fn state(d: *const animal.Dino) State {
    return @fromBackingInt(@intFromFloat(d.state));
}

/// Both AI and player turns respect the animal's head and tail near a fence.
pub fn orient(g: Ground, d: *animal.Dino, heading: f64) void {
    var shapes: [3]Shape = undefined;
    const body = Animals.bodyOf(d, &shapes);
    var fences: park.map.Fences = .{};
    Animals.fencesNear(g, d, body, 0, &fences);
    _ = Animals.bodyTo(g, d, body, &fences, d.x, d.z, heading);
}

/// Close enough to `heading` for the neck to do the rest.
pub fn facing(from: f64, heading: f64) bool {
    return @abs(park.map.wrapPi(heading - from)) < 0.35;
}

/// Turns a standing animal toward `heading` at the walker's own turning
/// pace, hurried as at a run. False once a fence stops the turn. For one the
/// walker does not step this tick: the caller holds the walk lease back,
/// because the walker would reset the turn rate. The rest ask the walker
/// (`Routine.facePoint`).
pub fn turnTo(g: Ground, d: *animal.Dino, heading: f64, dt: f64) bool {
    var shapes: [3]Shape = undefined;
    const body = Animals.bodyOf(d, &shapes);
    var fences: park.map.Fences = .{};
    Animals.fencesNear(g, d, body, 0, &fences);
    return Animals.turnOnSpot(d, g, body, &fences, heading, dt);
}

/// A fence keeps the body from turning any farther toward `heading`.
pub fn jammed(g: Ground, d: *const animal.Dino, heading: f64) bool {
    // One tick's turn: a neck that must bend can stop that and not a wider one.
    const most = Animals.turnCap(d, true, 0) / @import("../../integration/clock.zig").HZ;
    const nudge = std.math.clamp(park.map.wrapPi(heading - d.heading), -most, most);
    if (@abs(nudge) < 1e-3) return false;
    var body = d.*;
    orient(g, &body, d.heading + nudge);
    return @abs(park.map.wrapPi(body.heading - d.heading)) < 0.1 * @abs(nudge);
}

pub fn pause(p: *dinos.Plan, d: *animal.Dino, next: State, seconds: f64) void {
    hunting.forget(d);
    // A challenge or defense can interrupt a neighbor after it already
    // handed this tick's route to the walker. Retire that lease together
    // with its waypoints so movement cannot pop a now-empty list.
    d.lease = 0;
    p.reply_at = 0;
    p.routine.errand = .none;
    p.routine.focus = -1;
    p.routine.lead = false;
    p.wild.edge = -1;
    p.wild.water.bank = -1;
    p.wild.water.target = -1;
    p.wild.food = .none;
    p.wild.food_cell = -1;
    d.state = @floatFromInt(@backingInt(next));
    p.route.clear();
    p.timer = seconds;
    p.feeder = -1;
    p.goal = -1;
}

// A failed approach is bad from here. Other sides of the same feeder or
// pond remain available. Retry after one minute, or once 10 m away.
pub fn refuse(p: *dinos.Plan, d: *const animal.Dino) void {
    if (p.goal >= 0) passOver(p, d, p.goal);
}

pub fn passOver(p: *dinos.Plan, d: *const animal.Dino, goal: i32) void {
    var slot: usize = 0;
    for (p.refuse_s, 0..) |left, i| {
        if (left < p.refuse_s[slot]) slot = i;
    }
    p.refused[slot] = goal;
    p.refuse_s[slot] = 60;
    p.refuse_x[slot] = @floatCast(d.x);
    p.refuse_z[slot] = @floatCast(d.z);
}

pub fn straightBody(d: *const animal.Dino, shapes: *[3]Shape) []const Shape {
    const body = Animals.bodyOf(d, shapes);
    for (body) |*shape| shape.angle = 0;
    return body;
}

pub const Routine = struct {
    turn: *Turn,
    id: usize,
    d: *animal.Dino,
    plan: *dinos.Plan,
    region: i32,
    rng: park.rng.Rng,
    g: Ground,
    /// The heading it turns to in this step if it stands still.
    look: ?f64 = null,

    pub fn init(turn: *Turn, id: usize, region: i32, tick: u64) Routine {
        const d = turn.batch.kernel.dinoRow(id);
        return .{
            .turn = turn,
            .id = id,
            .d = d,
            .plan = &turn.batch.plans[id],
            .region = region,
            .g = Ground.now(),
            .rng = park.rng.at(park.world.get().seed, @intFromFloat(d.number), tick, 0x64696e6f),
        };
    }

    fn live(self: *Routine, dt: f64) !void {
        const d = self.d;
        const p = self.plan;
        brood.shareMeal(self);
        if (state(d) != .greet) p.reply_at = 0;
        for (&p.refused, 0..) |*goal, i| {
            if (goal.* < 0) continue;
            p.refuse_s[i] = tm.down(p.refuse_s[i], dt);
            if (p.refuse_s[i] == 0 or animal.hyp(d.x - p.refuse_x[i], d.z - p.refuse_z[i]) > 10) {
                goal.* = -1;
                p.refuse_s[i] = 0;
            }
        }
        tired.tire(d, p, dt, self.turn.batch.kernel.tune.Game_DAY_LENGTH);
        p.wild.ease = @max(0, p.wild.ease - dt * 2 / self.turn.batch.kernel.tune.Game_DAY_LENGTH);
        if (state(d) == .sleep) {
            p.timer = tm.sub(p.timer, dt);
            if (p.timer <= 0) tired.rise(d, p);
            return;
        }
        if (tired.collapse(self)) return;
        if (try flight.step(self, dt) or try @import("hunting_owner.zig").live(self, dt) or try water.live(self, dt)) return;
        if (state(d) == .rampage and self.turn.batch.ecology.species.len != 0) {
            if (p.route.empty()) @import("../wildlife/wild_fence.zig").faceEdge(self);
            return;
        }
        if (state(d) != .fight and state(d) != .spar and state(d) != .defend and state(d) != .play and state(d) != .yield and state(d) != .greet and state(d) != .follow and
            (!d.has(sp.CARNIVORE) or (state(d) != .hunt and state(d) != .to_food and state(d) != .eat))) hunting.forget(d);
        if (self.region < 0 or self.stranded()) {
            try self.returnToBank(dt);
            return;
        }
        p.think = tm.sub(p.think, dt);
        const thinking = p.think <= 0;
        if (thinking) {
            p.think = self.rng.range(0.5, 0.9);
            self.turn.stats.decisions += 1;
        }
        if (p.wild.foray >= 0 and try flight.outside(self)) {
            if (!p.wild.airborne) try self.act(dt, thinking);
            return;
        }
        @import("signals.zig").dusk(self, thinking);
        if (try social.live(self, dt, thinking) or try leisure.patient(self, thinking)) return;
        if (thinking) {
            const lay = tired.lying(d);
            try self.decide();
            // It gets to its feet, then decides again where to go. A
            // breakout or a takeoff goes ahead at once.
            if (lay and !tired.lying(d) and !p.wild.airborne and state(d) != .rampage) return tired.rise(d, p);
        }
        if (self.plan.wild.airborne or state(d) == .to_swim or self.plan.wild.food == .fish) return;
        try self.act(dt, thinking);
    }

    fn decide(self: *Routine) !void {
        const d = self.d;
        if (self.turn.searches == 0) return;
        if (self.plan.wild.pursuit >= 0 and self.plan.wild.loose and d.has(sp.CARNIVORE) and d.hunt_rest <= 0 and d.thirst < 0.85) {
            if (state(d) == .hunt and self.plan.goal == self.plan.wild.pursuit and !self.plan.route.empty()) return;
            if (try self.routeTo(self.plan.wild.pursuit, .hunt)) {
                hunting.forget(d);
                self.turn.stats.hunts += 1;
                return;
            }
        }
        switch (state(d)) {
            .eat, .drink => return,
            .to_water => {
                _ = try needs_of.passing(self);
                return;
            },
            .to_food, .hunt => {
                // Thirst kills in 90 s and hunger in days, so it ends a walk
                // to food however hungry the animal is. A chase, with a meal
                // close at hand, only once thirst is also the greater need.
                const pressing = if (state(d) == .hunt) d.thirst > 0.85 and d.thirst > d.hunger else risk.pressing(self.turn.batch, self.id);
                if (pressing and try self.seekWater(needs_of.thirst(self.turn.batch, d, self.plan))) return;
                _ = try needs_of.passing(self);
                return;
            },
            else => {},
        }
        if (try needs_of.passing(self)) return;
        if (try tired.first(self)) return;
        if (state(d) == .idle and try @import("trek.zig").walk(self, true)) return;
        const dry = needs_of.thirst(self.turn.batch, d, self.plan);
        const first = d.thirst >= d.hunger or risk.pressing(self.turn.batch, self.id);
        if (first and try self.seekWater(dry)) return;
        const hungry = habits.wantsFood(self);
        if (hungry) {
            if (d.has(sp.CARNIVORE)) {
                if (try water.meal(self) or try self.goHunt() or flight.venture(self) or try social.raid(self)) return;
                if (self.tooTiredToHunt()) return habits.seekBed(self);
            } else if (try brood.tend(self) or try self.goPlants()) return;
        }
        if (!first and try self.seekWater(dry)) return;
        if (state(d) == .idle and !d.has(sp.CARNIVORE) and try brood.tend(self)) return;
        if (try @import("../wildlife/wild_fence.zig").testFence(self)) return;
        const territory = @import("territory.zig");
        const desperate = hungry and social.critical(self.turn.batch, d);
        if (state(d) != .idle and !desperate) return;
        if (hungry and try stalking.keepWatch(self)) return;
        if (hungry and d.has(sp.CARNIVORE) and try @import("hunting_select.zig").prowl(self)) return;
        if (try @import("trek.zig").walk(self, false)) return;
        if (desperate and try territory.rangeFar(self)) return;
        if (state(d) != .idle) return;
        if (try @import("nest_site.zig").seek(self)) return;
        if (habits.timeToRest(self)) return habits.seekBed(self);
        if (try self.seekMate() or try explore.scout(self)) return;
        if (try water.idle(self) or try social.leisure(self) or try leisure.choose(self)) return;
        const trait = self.plan.wild.temperament(d.number);
        const curious = trait == .curious;
        const lookout: f64 = if (trait == .watchful) 0.52 else 0.2;
        if (self.rng.float() < lookout) return pause(self.plan, d, .watch, self.rng.range(4, 9));

        const reserve = self.turn.batch.kernel.env.reserve;
        if (!reserve and d.has(sp.CARNIVORE) and try habits.returnToPost(self)) return;
        const here = self.g.m.cellOf(d.x, d.z);
        const range: territory.Range = if (reserve) territory.around(self) else .{
            .x = here.x,
            .z = here.z,
            .reach = if (curious or d.has(sp.CARNIVORE)) 12 else 7,
        };
        const reach = range.reach;
        const side: u64 = @intCast(2 * reach + 1);
        var candidate: ?i32 = null;
        const action: State = if ((!reserve and curious) or d.has(sp.CARNIVORE)) .patrol else .wander;
        for (0..10) |_| {
            // The better suited of a few places. Chance still sends it
            // everywhere it can go now and then.
            var cx: i64 = here.x;
            var cz: i64 = here.z;
            var best: f64 = -1;
            for (0..3) |_| {
                const x = range.x + @as(i32, @intCast(self.rng.below(side))) - reach;
                const z = range.z + @as(i32, @intCast(self.rng.below(side))) - reach;
                if ((x == here.x and z == here.z) or self.g.m.regionOf(x, z) != self.region) continue;
                const at = self.g.m.cellCenter(x, z);
                const suited = @max(0, niche.suit(self.g.m, .{ .dinosaur = self.plan.wild.kind }, x, z) + self.rng.range(0, 0.3) -
                    risk.dread(self.turn.batch, memory.dinosaur(self.turn.batch, self.id), at.x, at.z));
                if (suited <= best) continue;
                best = suited;
                cx = x;
                cz = z;
            }
            if (best < 0) continue;
            const goal: i32 = @intCast(self.g.m.index(cx, cz));
            if (self.refuses(goal)) continue;
            switch (self.stance(goal)) {
                .none => continue,
                .sideways => {
                    if (candidate == null) candidate = goal;
                    continue;
                },
                .forward => {
                    candidate = goal;
                    break;
                },
            }
        }
        if (candidate) |goal| if (try self.routeTo(elbow_room.near(self, goal, .stand), action)) {
            if (!reserve and d.has(sp.CARNIVORE) and self.plan.patrol_post < 0) self.plan.patrol_post = self.plan.goal;
            return;
        };
        pause(self.plan, d, .watch, 4);
    }

    /// A rested herbivore female with no male near walks to the nearest one
    /// of her kind. Carnivore mates already find each other
    /// (`breeding.sire` reaches 250 m for them). She waits until she can
    /// nearly lay, or her herd would call her back before she did.
    pub fn seekMate(self: *Routine) !bool {
        const b = self.turn.batch;
        const d = self.d;
        const w = &self.plan.wild;
        if (!b.kernel.env.reserve or d.has(sp.CARNIVORE | sp.MALE) or d.hunger > 0.6 or d.thirst > 0.6) return false;
        if (w.breeding != .mate_far and w.breeding != .unmated) return false;
        if (@import("condition.zig").layDays(b, self.plan, park.world.get().tick) > 0.5) return false;
        const breeding = @import("breeding.zig");
        const m = b.kernel.dinoRow(breeding.suitorNear(b, d, w.species, 200) orelse return false);
        const gap = animal.hyp(m.x - d.x, m.z - d.z);
        if (gap < 0.6 * breeding.sire_reach) return false;
        if (!try social.to(self, m.x + self.rng.range(-4, 4), m.z + self.rng.range(-4, 4), .follow)) return false;
        self.plan.timer = 15 + gap;
        return true;
    }

    // A point on dry ground is a poor invitation to a corner when
    // neither end of the animal will fit. For a casual walk, prefer a
    // place it can approach facing forward, without folding either end.
    // A sideways stance is still useful in a narrow pen or beside water.
    pub fn stance(self: *Routine, goal: i32) enum { forward, sideways, none } {
        const d = self.d;
        const dest = self.center(goal);
        var shapes: [3]Shape = undefined;
        const body = straightBody(d, &shapes);
        if (body.len == 0) return .forward;
        var reach: f64 = 0;
        for (body) |part| reach = @max(reach, part.reach());
        const m = self.g.m;
        var fences: park.map.Fences = .{};
        m.gatherFences(dest.x, dest.z, dest.x, dest.z, reach, park.map.BODY_ALL, &fences);
        if (fences.full) return .none;
        if (fences.n == 0) return .forward;
        const heading = std.math.atan2(dest.x - d.x, dest.z - d.z);
        if (m.depthAmong(&fences, dest.x, dest.z, @sin(heading), @cos(heading), body) <= 0) return .forward;
        for (0..8) |i| {
            const angle = @as(f64, @floatFromInt(i)) * (std.math.pi / 4.0);
            if (m.fitAmong(&fences, dest.x, dest.z, angle, body, null)) return .sideways;
        }
        return .none;
    }

    pub fn routeTo(self: *Routine, goal: i32, next: State) !bool {
        const p = self.plan;
        if (self.refuses(goal)) return false;
        // Map edits clear both the route and the planned turn. Until then
        // a fresh request for the same errand must not interrupt a retreat.
        if (p.goal == goal and state(self.d) == next and !p.route.empty() and
            self.turn.batch.kernel.footwork.items[self.id].active()) return true;
        if (self.turn.searches == 0) return false;
        const g = self.g;
        const here = g.m.cellOf(self.d.x, self.d.z);
        const from: i64 = @intCast(g.m.index(here.x, here.z));
        self.turn.searches -= 1;
        const path = try self.turn.batch.search.findWet(g.m, .dinosaur, from, goal, 1, self.crossing());
        if (path.len == 0) return false;
        const way = path[@intFromBool(path.len > 1)..];
        p.route.pts.reserve(way.len);
        if (p.route.pts.items.len < way.len) return error.OutOfMemory;
        p.route.clear();
        // One offset for the whole way, so that animals on the same route
        // walk apart, but no zigzag from cell to cell for it to sway along
        // (Matt, 2026-12-19).
        const jitter = @min(0.4, 0.2 * g.cell());
        const off_x = self.rng.range(-jitter, jitter);
        const off_z = self.rng.range(-jitter, jitter);
        for (way) |cell| {
            const point = self.center(cell);
            const shift: f64 = if (cell == goal) 0 else 1;
            p.route.pts.push(.{
                .x = @floatCast(point.x + off_x * shift),
                .z = @floatCast(point.z + off_z * shift),
            });
        }
        p.goal = goal;
        p.routine.errand = .none;
        p.routine.focus = -1;
        p.wild.food = .none;
        p.wild.food_cell = -1;
        p.feeder = -1;
        p.timer = 0;
        if (next != .hunt) hunting.forget(self.d);
        self.d.state = @floatFromInt(@backingInt(next));
        self.turn.stats.routes += 1;
        flight.route(self, goal);
        return true;
    }

    /// The water its routes may cross (`water.crossing`), over dry ground of
    /// its own region only. Out of every region (swimming home) none.
    pub fn crossing(self: *const Routine) park.map.Wet {
        const k = self.turn.batch.kernel;
        if (self.region < 0 or self.id >= k.dino_wet.len) return .{};
        var wet = k.dino_wet.items[self.id];
        wet.region = self.region;
        return wet;
    }

    pub fn refuses(self: *Routine, goal: i32) bool {
        return std.mem.findScalar(i32, &self.plan.refused, goal) != null;
    }

    pub fn center(self: *Routine, cell: i32) park.map.Point {
        return self.g.m.cellCenter(@rem(cell, self.g.n()), @divTrunc(cell, self.g.n()));
    }

    pub fn rest(self: *Routine) void {
        const night = habits.nightRest(self);
        const usual = if (night) self.rng.range(40, 70) else self.rng.range(14, 24);
        const easygoing = self.plan.wild.temperament(self.d.number) == .easygoing;
        pause(self.plan, self.d, .doze, @max(tired.nap(self.plan), if (easygoing) usual * 1.5 else usual));
        self.turn.stats.rests += 1;
    }

    pub fn seekWater(self: *Routine, need: f64) !bool {
        const b = self.turn.batch;
        const lost = explore.lost(b, self.g, memory.dinosaur(b, self.id), self.region);
        const reach = if (risk.late(b, self.id)) std.math.inf(f64) else needs_of.detour(need);
        if (!needs_of.looks(need, &self.rng)) return false;
        if (try self.goDrink(-1, reach)) return true;
        // It knows of no water, or cannot get at what it knows.
        return (lost or std.math.isInf(reach)) and try explore.forWater(self, need);
    }

    /// To a bank within `reach` meters, by a companion's if one is given.
    /// Danger counts as distance, by how badly it needs the drink (`risk.zig`).
    /// With every place at a nearer bank taken it may wait there.
    pub fn goDrink(self: *Routine, companion: i32, reach: f64) !bool {
        return self.bankFor(companion, reach, true);
    }

    /// The same on the way to something else: only where there is room now.
    pub fn drinkInPassing(self: *Routine, reach: f64) !bool {
        return self.bankFor(-1, reach, false);
    }

    fn bankFor(self: *Routine, companion: i32, reach: f64, patient: bool) !bool {
        const kernel = self.turn.batch.kernel;
        const d = self.d;
        // Account for nearby drinkers without a scan over the entire herd
        // per decision. Occupancy influences preference, never access.
        var busy: [32]i64 = undefined;
        var count: usize = 0;
        var near = kernel.index.near(d.x, d.z, 30);
        while (near.next()) |entry| {
            if (entry.kind() != sp.DINO or entry.flags & (sp.DEAD | sp.CARRIED) != 0) continue;
            const other = kernel.dinoRow(entry.row());
            if (other == d or (state(other) != .to_water and state(other) != .drink)) continue;
            busy[count] = self.turn.batch.plans[entry.row()].goal;
            count += 1;
            if (count == busy.len) break;
        }
        var shapes: [3]Shape = undefined;
        var refused: [8]i64 = undefined;
        for (&refused, self.plan.refused) |*to, from| to.* = from;
        const dangers = risk.Dangers.around(self);
        const who = memory.dinosaur(self.turn.batch, self.id);
        const known = risk.Known.of(self.turn.batch, who);
        var aware = explore.Aware.of(self.turn.batch, who, d.x, d.z);
        if (companion >= 0) {
            // It follows the other to water it need not know.
            const at = self.center(companion);
            aware.add(at.x, at.z, 10);
        }
        const ask: animal.Animals.BankAsk = .{
            .danger = dangers.slice(),
            .known = known.slice(),
            .aware = aware.slice(),
            .foul = drinking.avoid_m * risk.care(self.turn.batch, self.id),
            .x = d.x,
            .z = d.z,
            .region = self.region,
            .reach = reach,
            .body = straightBody(d, &shapes),
            .refused = &refused,
            .busy = busy[0..count],
            .room = 2 * self.plan.growth.flank(d) + 1,
            .near = companion,
        };
        const drinkers = waterside.held(self.turn.batch, .{ .dinosaur = self.id });
        const found = waterside.choose(kernel, ask, &drinkers, if (patient) waterside.manners(self) else .pass);
        if (found.wait) {
            const at = self.center(@intCast(found.bank));
            waterside.stand(self, at.x, at.z);
            return true;
        }
        return found.bank >= 0 and try self.routeTo(@intCast(found.bank), .to_water);
    }

    fn open(self: *Routine, feeder: dinos.Feeder) bool {
        const n = self.g.n();
        const x = @rem(feeder.access, n);
        const z = @divTrunc(feeder.access, n);
        const ix = @rem(feeder.inside, n);
        const iz = @divTrunc(feeder.inside, n);
        return self.g.regionAt(x, z) == self.region and self.g.m.isBuilt(ix, iz) and
            self.g.m.fenceBetween(x, z, ix, iz) == park.map.FENCE_NONE;
    }

    fn goTree(self: *Routine) !bool {
        const candidate = plants.browse(self.turn.batch, self.d, self.plan, self.region, 24) orelse return false;
        if (!try self.routeTo(candidate.goal, .to_food)) return false;
        self.plan.wild.food = .tree;
        self.plan.wild.food_cell = candidate.plant;
        return true;
    }

    /// Whether a body stands well at a place a few steps on.
    pub fn fits(self: *Routine, x: f64, z: f64) bool {
        const c = self.g.m.cellOf(x, z);
        if (self.g.m.regionOf(c.x, c.z) != self.region or !self.g.clear(self.d.x, self.d.z, x, z)) return false;
        const goal: i32 = @intCast(self.g.m.index(c.x, c.z));
        return !self.refuses(goal) and self.stance(goal) == .forward and !elbow_room.taken(self, x, z, null);
    }

    pub fn food(self: *Routine, cx: i32, cz: i32) f64 {
        return self.turn.batch.kernel.grass().at(self.g, cx, cz);
    }

    /// The spot under it is cropped: a few steps on to the next one.
    fn stepOn(self: *Routine) !bool {
        if (self.turn.searches == 0) return false;
        const d = self.d;
        const w = &self.plan.wild;
        const near = cropping.dinosaurReach(d) + 0.75 * self.g.cell();
        const company = w.group_size > 1;
        const q = cropping.next(.{
            .x = d.x,
            .z = d.z,
            .heading = d.heading,
            .near = near,
            .far = near + 2 * self.g.cell(),
            .least = 0.25,
            .spot = self.plan.crop,
            .clear = cropping.dinosaurReach(d),
            .center = if (company) .{ .x = w.center_x, .y = 0, .z = w.center_z } else null,
            .spread = @as(f64, @floatFromInt(w.kind.profile().spread)) * self.g.cell(),
        }, &self.rng, self) orelse return false;
        const c = self.g.m.cellOf(q.x, q.z);
        return self.goGrass(@intCast(self.g.m.index(c.x, c.z)));
    }

    /// Whether a cell has grass worth a walk that it has not just cropped.
    pub fn grazes(self: *Routine, cell: i32) bool {
        const c = self.center(cell);
        return self.turn.batch.kernel.grass().at(self.g, self.g.cellOf(c.x), self.g.cellOf(c.z)) >= 0.25 and
            self.plan.crop.fresh(c.x, c.z, cropping.dinosaurReach(self.d), cropping.dinosaur_s);
    }

    fn goGrass(self: *Routine, patch: i32) !bool {
        const goal = elbow_room.near(self, patch, .graze);
        if (!try self.routeTo(goal, .to_food)) return false;
        self.plan.wild.food = .grass;
        self.plan.wild.food_cell = goal;
        return true;
    }

    fn goPlants(self: *Routine) !bool {
        const b = self.turn.batch;
        if (b.ecology.species.len == 0) return self.goFeeder();
        const d = self.d;
        const p = self.plan;
        const coverage = p.wild.feeder_coverage;
        const share = p.wild.kind.profile().browse;
        if (coverage > 0 and self.rng.float() < 0.85 * coverage and try self.goFeeder()) return true;
        const prefer = share > 0 and self.rng.float() < share;
        if (prefer and try self.goTree()) return true;
        if (share >= 1 and d.hunger < 0.85) return self.goFeeder();
        const reach = cropping.dinosaurReach(d);
        if (p.crop.stale(d.x, d.z, reach, cropping.dinosaur_s) and try self.stepOn()) return true;
        const cropped = !p.crop.fresh(d.x, d.z, reach, cropping.dinosaur_s);
        if (plants.pasture(b, d, p, self.region, &self.rng)) |goal| {
            const here = self.g.m.cellOf(d.x, d.z);
            if (!cropped and goal == self.g.m.index(here.x, here.z)) {
                pause(p, d, .eat, needs_of.plants_stop_s);
                p.goal = goal;
                p.wild.food = .grass;
                p.wild.food_cell = goal;
                return true;
            }
            if (try self.goGrass(goal)) return true;
        }
        // For a grass eater even a feeder comes before the trees.
        if (p.wild.kind.profile().fallback_browse)
            return try self.goFeeder() or (plants.grazedOff(b, d, self.region) and try self.goTree());
        if (!prefer and share > 0 and try self.goTree()) return true;
        return self.goFeeder();
    }

    fn goFeeder(self: *Routine) !bool {
        const d = self.d;
        var best: ?usize = null;
        const reach = needs_of.detour(needs_of.hunger(self.turn.batch, d, self.plan));
        var best_dist = reach * reach;
        var shapes: [3]Shape = undefined;
        const body = straightBody(d, &shapes);
        const feeders = self.turn.batch.feeders;
        for (feeders, 0..) |feeder, i| {
            if (!self.open(feeder) or self.refuses(feeder.access)) continue;
            const at = self.center(feeder.access);
            const dist = (at.x - d.x) * (at.x - d.x) + (at.y - d.y) * (at.y - d.y) + (at.z - d.z) * (at.z - d.z);
            if (dist >= best_dist) continue;
            for (0..8) |heading| {
                const angle = @as(f64, @floatFromInt(heading)) * (std.math.pi / 4.0);
                if (!self.g.m.bodyFits(at.x, at.z, angle, body, park.map.BODY_ALL)) continue;
                best = i;
                best_dist = dist;
                break;
            }
        }
        const i = best orelse return false;
        if (!try self.routeTo(feeders[i].access, .to_food)) return false;
        self.plan.feeder = @intCast(i);
        return true;
    }

    pub fn facesCell(self: *Routine, cell: i32) bool {
        const at = self.center(cell);
        return self.faces(at.x, at.z);
    }

    /// Turns toward the point in this step, and says whether it faces it
    /// closely enough to begin. A fence in the way is as good: it eats,
    /// drinks or strikes from where it stands.
    pub fn faces(self: *Routine, x: f64, z: f64) bool {
        self.facePoint(x, z);
        const heading = self.look orelse return true;
        return facing(self.d.heading, heading) or jammed(self.g, self.d, heading);
    }

    /// Turns toward the point in this step, at its own pace. Ask again in
    /// each step until it has come round.
    pub fn facePoint(self: *Routine, x: f64, z: f64) void {
        const d = self.d;
        self.look = null;
        if (animal.hyp(x - d.x, z - d.z) > 0.1) self.faceTo(std.math.atan2(x - d.x, z - d.z));
    }

    pub fn faceTo(self: *Routine, heading: f64) void {
        self.look = if (@abs(park.map.wrapPi(heading - self.d.heading)) < 0.01) null else heading;
    }

    pub fn drinkingEdge(self: *Routine) i64 {
        const d = self.d;
        var shapes: [3]Shape = undefined;
        return self.g.drinkEdge(self.g.cellOf(d.x), self.g.cellOf(d.z), self.turn.batch.kernel.env.reserve, straightBody(d, &shapes));
    }

    /// It cannot run anything down, so it sleeps first unless it is
    /// desperate. A carcass it still walks to.
    fn tooTiredToHunt(self: *const Routine) bool {
        return tired.isWinded(self.d) and !social.critical(self.turn.batch, self.d);
    }

    fn goHunt(self: *Routine) !bool {
        const choice = hunting.nearest(self.turn.batch, self.d, self.plan, self.region);
        if (choice == null or choice.?.living()) {
            if (try brood.tend(self)) return true;
            if (try water.lurk(self)) |started| return started;
        }
        const prey = choice orelse return false;
        if (prey.living() and self.tooTiredToHunt()) return false;
        // A peckish raptor follows a distant Thescelosaurus before it
        // settles for livestock. A carcass or a local dinosaur still wins.
        if (prey.kind == .alive and self.d.hunger <= 0.5 and try @import("hunting_select.zig").prowl(self)) return true;
        if (flight.swoop(self, prey)) return true;
        if (!try self.routeTo(prey.cell, if (prey.living()) .hunt else .to_food)) return false;
        prey.choose(self.d, self.plan);
        if (prey.living()) {
            prey.rally(self.turn.batch, self.d);
            self.turn.stats.hunts += 1;
            try stalking.muster(self, prey);
        }
        return true;
    }

    fn hunt(self: *Routine, dt: f64, thinking: bool) !void {
        const d = self.d;
        const p = self.plan;
        const batch = self.turn.batch;
        var prey = hunting.current(batch, d, self.region) orelse return pause(p, d, .idle, 0);
        if (state(d) == .hunt and !prey.living()) {
            // A packmate caught it. End the rush and its alarm even if
            // the walker's current route still leads to the right cell.
            prey.choose(d, p);
            d.state = @backingInt(State.to_food);
            p.timer = 0;
        }
        if (prey.living()) {
            if (state(d) != .hunt or p.attack <= 0) return pause(p, d, .idle, 0);
            if (thinking) prey = stalking.nearer(self, prey);
            // Before the rush starts, so the pack is not sent after it.
            if (stalking.hopeless(self, prey, dt)) {
                d.hunt_rest = stalking.regroup_s;
                return pause(p, d, .watch, 3);
            }
            prey.pursue(batch, d, p, dt);
            if (prey.kind == .quarry and try @import("riding.zig").leap(batch, self.id, prey.row)) return;
            if (bite.inReach(batch, d, p, prey.row, prey.kind == .alive)) {
                // `bite.land` does the damage when the jaws close. Until
                // then and after it, it keeps up (`bite.close`).
                p.timer = 0;
                if (bite.snap(batch, self.id, prey.x, prey.z)) {
                    if (prey.kind == .quarry) try social.sidestep(self.turn, self.id, prey.row) else social.sidestepStock(batch, self.id, prey.row);
                }
                return;
            }
            // Its patience is up, soon if it was losing. It looks after the
            // prey for a moment and gets its breath back.
            if (!d.has(sp.STALKING) and p.timer > chase.patience_s) {
                if (batch.kernel.env.reserve and stalking.scented(prey, p)) return stalking.trail(d, p);
                d.hunt_rest = chase.recovery(p);
                @import("lessons.zig").failed(batch, d, prey.species(batch));
                return pause(p, d, .watch, 3);
            }
            if (bite.quarry(batch, self.id) != null) return;
            if (d.has(sp.STALKING) and try stalking.approach(self, prey, thinking)) return;
        } else if (prey.canTouch(d, p)) {
            p.route.clear();
            const faced = self.faces(prey.x, prey.z);
            if (state(d) != .eat) {
                prey.choose(d, p);
                if (!faced) return;
                // A flyer takes a small one somewhere safe before it eats.
                if (try @import("../wildlife/flyer_hunt.zig").carryOff(self, prey)) return;
                d.state = DS.DS_EAT;
                p.timer = needs_of.meat_s;
                return;
            }
            if (p.timer == needs_of.meat_s) {
                self.turn.stats.meals += 1;
                self.turn.stats.meat_meals += 1;
            }
            p.timer = tm.sub(p.timer, dt);
            if (prey.eat(batch, d, p, dt) or p.timer <= 0) pause(p, d, .idle, 0);
            return;
        }

        // Follow a moving target at the normal decision rate. When a
        // packmate gets there first, follow the carcass to its final cell.
        if (self.turn.searches == 0 or (!p.route.empty() and (!thinking or p.goal == prey.cell))) return;
        const elapsed = p.timer;
        if (!try self.routeTo(prey.cell, if (prey.living()) .hunt else .to_food))
            return pause(p, d, .idle, 0);
        if (prey.living()) p.timer = elapsed else prey.choose(d, p);
    }

    fn act(self: *Routine, dt: f64, thinking: bool) !void {
        const p = self.plan;
        const d = self.d;
        const action = state(d);
        if (action == .rampage) return;
        if (action == .hunt and d.skip < 0 and d.target < 0 and p.wild.pursuit >= 0) return;
        if (p.wild.food == .eggs and (action == .to_food or action == .eat)) return social.eatEgg(self, dt);
        if (d.has(sp.CARNIVORE) and (action == .hunt or action == .to_food or action == .eat))
            return self.hunt(dt, thinking);
        if ((action == .eat or action == .to_food) and (p.wild.food == .grass or p.wild.food == .tree)) {
            if (!p.route.empty()) {
                p.timer = if (d.speed > 0.05) 0 else p.timer + dt;
                if (p.timer > 8) {
                    refuse(p, d);
                    pause(p, d, .idle, 0);
                }
                return;
            }
            const faced = p.wild.food != .tree or self.facesCell(p.wild.food_cell);
            if (action == .to_food) {
                if (!faced) return;
                d.state = DS.DS_EAT;
                p.timer = needs_of.plants_stop_s;
            }
            if (p.timer == needs_of.plants_stop_s) self.turn.stats.meals += 1;
            p.timer = tm.sub(p.timer, dt);
            const more = try plants.eat(self.turn.batch, d, p, dt);
            // A meal of grass goes on a few steps away until it is full, or
            // more thirsty than hungry.
            if (!more and p.wild.food == .grass and d.hunger > 0.02 and (d.thirst < 0.55 or d.thirst < d.hunger) and
                !p.crop.fresh(d.x, d.z, cropping.dinosaurReach(d), cropping.dinosaur_s) and try self.stepOn()) return;
            if (!more or p.timer <= 0) pause(p, d, .idle, 0);
            return;
        }
        // One side can close without changing the feeder's region. Check
        // even while eating, including a meal already underway at capture.
        if (action == .to_food or action == .eat) {
            if (p.feeder < 0) return pause(p, d, .idle, 0);
            const feeder = self.turn.batch.feeders[@intCast(p.feeder)];
            if (p.goal != feeder.access or !self.open(feeder)) return pause(p, d, .idle, 0);
        }
        if ((action == .to_rest or action == .patrol) and !habits.reachable(self, p.goal)) return pause(p, d, .idle, 0);
        if (action == .to_food or action == .to_water or action == .patrol or action == .to_rest) {
            p.timer = if (d.speed >= 0.05) 0 else p.timer + dt;
            if (p.timer > 8) {
                refuse(p, d);
                return pause(p, d, .idle, 0);
            }
        }
        switch (action) {
            .to_food, .eat => {
                if (!p.route.empty()) return;
                const at = self.center(p.goal);
                if (animal.hyp(d.x - at.x, d.z - at.z) > d.head_front + 2 or !self.g.clear(d.x, d.z, at.x, at.z)) {
                    refuse(p, d);
                    return pause(p, d, .idle, 0);
                }
                const faced = self.facesCell(self.turn.batch.feeders[@intCast(p.feeder)].inside);
                if (action == .to_food) {
                    if (!faced) {
                        p.timer = 0;
                        return;
                    }
                    d.state = DS.DS_EAT;
                    p.timer = needs_of.feeder_s;
                    return;
                }
                if (p.timer == needs_of.feeder_s) self.turn.stats.meals += 1;
                p.timer = tm.sub(p.timer, dt);
                d.hunger = @max(0, d.hunger - dt / needs_of.feeder_s);
                if (d.hunger <= 0.02 or p.timer <= 0) pause(p, d, .idle, 0);
            },
            .to_water, .drink => {
                if (!p.route.empty()) return;
                const edge = self.drinkingEdge();
                if (edge < 0) {
                    refuse(p, d);
                    return pause(p, d, .idle, 0);
                }
                if (action == .to_water) {
                    if (!try waterside.arrive(self)) return;
                    if (!self.facesCell(@intCast(edge))) {
                        p.timer = 0;
                        return;
                    }
                    d.state = @backingInt(State.drink);
                    p.timer = needs_of.drink_s;
                    return;
                }
                // It eases through the last of the turn with its head down.
                _ = self.facesCell(@intCast(edge));
                if (p.timer == needs_of.drink_s) self.turn.stats.drinks += 1;
                p.timer = tm.sub(p.timer, dt);
                drinking.dinosaur(self.turn.batch, self.id, dt);
                if (d.thirst <= 0.02 and drinking.foul(d.x, d.z) < drinking.bad) memory.drankAt(self.turn.batch, memory.dinosaur(self.turn.batch, self.id), d.x, d.z);
                if (d.thirst <= 0.02 or p.timer <= 0) pause(p, d, .idle, 0);
            },
            .wander, .patrol => if (p.route.empty()) {
                if (leisure.arrive(self)) return;
                if (d.has(sp.CARNIVORE) or p.wild.temperament(d.number) == .curious) {
                    pause(p, d, .investigate, self.rng.range(3, 7));
                } else pause(p, d, .watch, self.rng.range(2, 5));
            },
            .to_rest => if (p.route.empty()) self.rest(),
            .watch, .doze, .investigate, .bask, .wallow => {
                if (action == .bask or action == .wallow) p.wild.ease = @min(1, p.wild.ease + dt / 8);
                p.timer = tm.sub(p.timer, dt);
                if (p.timer <= 0) if (tired.lying(d)) tired.rise(d, p) else pause(p, d, .idle, 0);
            },
            // A fresh decision can involve another animal. Let both actors
            // run the shared handler next turn rather than canceling the
            // initiator as soon as the partner has accepted.
            .idle, .play, .follow, .greet, .fight, .spar, .defend, .flee => {},
            else => pause(p, d, .idle, 0),
        }
    }

    /// In the water with no route on (a crossing cut short, a blocked
    /// stride): it heads for the bank before anything else.
    fn stranded(self: *const Routine) bool {
        if (!self.plan.route.empty() or water.moving(self.d) or state(self.d) == .to_swim) return false;
        const m = self.g.m;
        const here = m.cellOf(self.d.x, self.d.z);
        return m.isWater(here.x, here.z) and !m.isBridge(here.x, here.z);
    }

    // A capture can start mid-swim. Head back to an open bank of the
    // animal's own exhibit. Each short step stays in open water until the
    // landing and sweeps the body through the turn as well as the stride.
    fn returnToBank(self: *Routine, dt: f64) !void {
        const d = self.d;
        const p = self.plan;
        const g = self.g;
        const m = g.m;
        const here = m.cellOf(d.x, d.z);
        d.speed = 0;
        if (state(d) != .return_bank) pause(p, d, .return_bank, 0);
        if (!m.isWater(here.x, here.z) or p.home < 0) return;
        const home = g.regionAt(@rem(p.home, g.n()), @divTrunc(p.home, g.n()));
        if (home < 0) return;
        if (p.route.empty()) {
            p.timer = tm.down(p.timer, dt);
            if (p.timer > 0 or self.turn.searches == 0) return;
            self.turn.searches -= 1;
            if (!try water.findExit(self, home)) {
                p.timer = 2;
                return;
            }
        }
        const to = p.route.get(0);
        switch (water.stride(self, to.x, to.z, d.walk, dt)) {
            .arrived => p.route.pop(1),
            .progress => {},
            .blocked => {
                refuse(p, d);
                p.route.clear();
                p.goal = -1;
            },
        }
        if (g.regionOf(d.x, d.z) == home) {
            // The water stride has already used this tick. Do not coast
            // a second time when the land walker takes over.
            d.speed = 0;
            pause(p, d, .idle, 0);
        }
    }
};

test {
    _ = @import("behavior_test.zig");
    _ = @import("routine_test.zig");
    _ = @import("turning_test.zig");
    _ = @import("life_test.zig");
    _ = social;
    _ = habits;
    _ = needs_of;
    _ = @import("needs_test.zig");
    _ = tired;
    _ = memory;
    _ = risk;
    _ = @import("hunting.zig");
    _ = @import("strike.zig");
    _ = @import("../wildlife/lurker.zig");
}
