//! One hunt after another on a real island: a Deinonychus pack and a herd,
//! alone in a reserve. Everything but the pack's decisions is the game's own
//! simulation: the ground, the herd's senses and flight, bodies, stamina,
//! bites and wounds. tools/training/README.md explains how it is used.
const std = @import("std");
const park = @import("park");
const sim = @import("../game/simulation/simulation.zig");
const Capture = @import("../saves/format.zig").Capture;
const Catalog = @import("../integration/catalog.zig").Catalog;
const Handle = @import("../game/simulation/entities.zig").Handle;
const clock = @import("../integration/clock.zig");
const island = @import("../world/island.zig");
const hatch = @import("../game/dinosaurs/hatch.zig");
const wild = @import("../game/wildlife/wildlife.zig");
const economy = @import("../game/economy/economy.zig");
const ai = @import("../game/dinosaurs/behavior.zig");
const strike = @import("../game/dinosaurs/strike.zig");
const pilot = @import("pilot.zig");
const brain = @import("brain.zig");
const an = park.animals;
const sp = park.spatial;

/// Set from Python (`Setup` in tools/training/arena.py). Keep both alike.
pub const Setup = extern struct {
    seed: u64 = 1,
    size: u32 = 128,
    pack: u32 = 5,
    herd: u32 = 6,
    /// The catalog's index of the prey, from `speciesNamed`.
    prey: u32 = 0,
    /// How grown the prey is, 0 to 1.
    growth: f32 = 1,
    /// The prey's running speed beside its own in the game.
    prey_speed: f32 = 1,
    /// The bites it takes to kill it, beside its own in the game.
    prey_health: f32 = 1,
    /// How far from the herd the pack starts, in meters.
    near_m: f32 = 45,
    far_m: f32 = 80,
    /// A hunt without a kill ends after this long.
    seconds: f32 = 60,
    /// Ticks (15 a second) between two decisions.
    think: u32 = 3,
    /// Hunts on one island before the next is made.
    hunts: u32 = 12,
    /// Today's game decides for the pack instead of the network.
    game: u32 = 0,
};

/// What happened to one hunter since its last decision. The scoring in
/// Python turns these into a reward.
pub const Event = extern struct {
    /// Whether it was alive to decide. Nothing else counts otherwise.
    here: f32 = 0,
    /// Health its own bites took from prey, 1 a whole animal.
    bitten: f32 = 0,
    /// Its own bite killed.
    kill: f32 = 0,
    /// Anyone's bite in the pack killed.
    pack_kill: f32 = 0,
    /// Health it lost.
    hurt: f32 = 0,
    died: f32 = 0,
    /// Meters to the nearest prey, before and after.
    gap_before: f32 = 0,
    gap: f32 = 0,
    /// Stamina it used, 1 all of it.
    effort: f32 = 0,
    /// The share of the herd that runs or is on guard.
    alarm: f32 = 0,
    seconds: f32 = 0,
    /// The hunt ended here: a kill, the pack's death, prey lost or time up.
    over: f32 = 0,
};

/// One finished hunt.
pub const Hunt = extern struct {
    kill: f32 = 0,
    seconds: f32 = 0,
    lost: f32 = 0,
    /// How many hunters bit the animal that died.
    biters: f32 = 0,
    /// How evenly the pack stood round it at the first bite: 0 all on one
    /// side, 1 all round.
    round: f32 = 0,
    /// Seconds until the herd first ran.
    alarm: f32 = 0,
    /// Health the pack lost, 1 a whole hunter.
    hurt: f32 = 0,
    /// The nearest any hunter came to prey.
    gap: f32 = 0,
};

/// One animal at one tick, for `watch.py`.
pub const Frame = extern struct { x: f32, z: f32, heading: f32, speed: f32, health: f32, stamina: f32, state: f32, action: f32 };

const alloc = std.heap.c_allocator;

pub const Arena = struct {
    setup: Setup,
    catalog: Catalog,
    random: std.Random.DefaultPrng,
    bytes: []u8 = &.{},
    s: ?sim.Simulation = null,
    handles: [pilot.pack_most + pilot.herd_most]Handle = undefined,
    placed: usize = 0,
    hunts: u32 = 0,
    ticks: u32 = 0,
    /// Set once the current hunt is over.
    over: bool = true,
    now: Hunt = .{},
    bites: [pilot.herd_most]u8 = @splat(0),
    wind: park.senses.Wind = .{},

    pub fn init(setup: Setup) !Arena {
        if (setup.pack == 0 or setup.pack > pilot.pack_most or setup.herd == 0 or setup.herd > pilot.herd_most or setup.think == 0 or
            !(setup.near_m > 0 and setup.near_m <= setup.far_m) or !(setup.growth >= 0 and setup.growth <= 1) or
            !(setup.prey_speed > 0 and setup.prey_speed <= 4) or !(setup.prey_health > 0 and setup.prey_health <= 100)) return error.InvalidSetup;
        var a = Arena{ .setup = setup, .catalog = try Catalog.defaults(alloc), .random = .init(setup.seed) };
        if (setup.prey >= a.catalog.data().species.len) return error.InvalidSetup;
        ai.pilot = if (setup.game == 0) pilot.steer else null;
        return a;
    }

    pub fn deinit(a: *Arena) void {
        a.leave();
        a.catalog.deinit();
        ai.pilot = null;
    }

    fn leave(a: *Arena) void {
        if (a.s) |*s| s.deinit();
        a.s = null;
        a.placed = 0;
        if (a.bytes.len != 0) alloc.free(a.bytes);
        a.bytes = &.{};
        park.world.shutdown();
    }

    fn batch(a: *Arena) *@import("../game/dinosaurs/dinos.zig").DinoBatch {
        return &a.s.?.population.?.herd;
    }

    /// A new island with no animals.
    fn travel(a: *Arena) !void {
        a.leave();
        const seed = a.random.random().int(u32);
        const land = try island.start(alloc, &a.catalog, seed, a.setup.size, .reserve, .empty);
        a.bytes = land.bytes;
        park.world.shutdown();
        const input = try Capture.parse(a.bytes);
        try sim.loadMap(input, alloc);
        a.s = try sim.Simulation.init(input, alloc);
        // This island's own copy of the catalog.
        @constCast(&a.s.?.catalog.?.data().species[a.setup.prey]).health *= a.setup.prey_health;
    }

    /// Clears the last hunt away and sets out the next.
    pub fn begin(a: *Arena) !void {
        if (a.s == null or a.hunts % @max(1, a.setup.hunts) == 0) try a.travel();
        a.hunts += 1;
        var tries: usize = 0;
        while (true) : (tries += 1) {
            if (tries == 40) {
                try a.travel();
                tries = 0;
            }
            if (try a.place()) break;
        }
        a.ticks = 0;
        a.over = false;
        a.now = .{ .gap = 1000, .alarm = a.setup.seconds };
        a.bites = @splat(0);
        const cast = &pilot.cast;
        cast.pace = @splat(.stand);
        for (cast.hunters[0..cast.pack], cast.heading[0..cast.pack]) |row, *h| h.* = a.batch().kernel.dinoRow(row).heading;
    }

    fn clear(a: *Arena) !void {
        const s = &a.s.?;
        for (a.handles[0..a.placed]) |h| _ = try s.population.?.remove(&s.visitors, h);
        a.placed = 0;
        const e = &a.batch().ecology;
        e.bands.clearRetainingCapacity();
        e.places.clearRetainingCapacity();
    }

    fn place(a: *Arena) !bool {
        try a.clear();
        const s = &a.s.?;
        const r = a.random.random();
        // Any daylight hour of the first weeks.
        const day = economy.dayTicks(a.catalog.data());
        s.time.tick = (day + 240 * clock.HZ) * r.uintLessThan(u64, 12) + day / 10 + r.uintLessThan(u64, day * 7 / 10);
        park.world.get().tick = s.time.tick;
        wild.prepare(s);
        const yaw = r.float(f64) * std.math.tau;
        a.wind = .{ .x = @sin(yaw), .z = @cos(yaw), .strength = r.float(f64) };
        const m = &park.world.get().map;
        const n: i64 = m.n;
        const x = r.intRangeLessThan(i64, 4, n - 4);
        const z = r.intRangeLessThan(i64, 4, n - 4);
        if (!m.isWalkable(x, z) or m.isWater(x, z)) return false;
        const region = m.regionOf(x, z);
        const cast = &pilot.cast;
        cast.pack = 0;
        cast.herd = 0;
        const b = a.batch();
        const prey_band = b.ecology.next_band;
        b.ecology.next_band += 2;
        for (0..a.setup.herd) |_| {
            const h = try a.founder(a.setup.prey, x, z, 5, region) orelse return false;
            const d = b.kernel.dinoRow(h.index);
            const p = &b.plans[h.index];
            p.wild.band = prey_band;
            d.growth = a.setup.growth;
            d.shown = d.growth;
            if (d.growth < 1) d.age = d.grow * d.growth;
            p.growth.resize(d);
            d.run *= a.setup.prey_speed;
            cast.prey[cast.herd] = h.index;
            cast.herd += 1;
        }
        const from = r.float(f64) * std.math.tau;
        const far = std.math.lerp(a.setup.near_m, a.setup.far_m, r.float(f32)) / @as(f32, @floatCast(m.cellSize()));
        const px = x + @as(i64, @intFromFloat(@round(@sin(from) * far)));
        const pz = z + @as(i64, @intFromFloat(@round(@cos(from) * far)));
        if (!m.inBounds(px, pz) or !m.isWalkable(px, pz) or m.regionOf(px, pz) != region) return false;
        const species = try hatch.speciesIndex(a.catalog.data(), "deinonychus");
        for (0..a.setup.pack) |_| {
            const h = try a.founder(@intCast(species), px, pz, 4, region) orelse return false;
            const d = b.kernel.dinoRow(h.index);
            b.plans[h.index].wild.band = prey_band + 1;
            // Hungry enough to hunt, with nothing else on its mind.
            d.hunger = 0.8;
            d.thirst = 0.1;
            cast.hunters[cast.pack] = h.index;
            cast.pack += 1;
        }
        b.kernel.buildIndex();
        return true;
    }

    /// A grown animal within `spread` cells of a place, or null without room.
    fn founder(a: *Arena, species: u32, x: i64, z: i64, spread: i64, region: i32) !?Handle {
        const s = &a.s.?;
        const r = a.random.random();
        const m = &park.world.get().map;
        for (0..30) |_| {
            const cx = x + r.intRangeAtMost(i64, -spread, spread);
            const cz = z + r.intRangeAtMost(i64, -spread, spread);
            if (!m.inBounds(cx, cz) or m.regionOf(cx, cz) != region) continue;
            const h = hatch.founder(&s.population.?, a.catalog.data(), .{
                .species = a.catalog.data().species[species].id,
                .x = @intCast(cx),
                .z = @intCast(cz),
            }, null) catch |err| switch (err) {
                error.HatchSiteBlocked, error.HatchSiteOccupied, error.NoRoomForHatchling => continue,
                else => return err,
            };
            a.handles[a.placed] = h;
            a.placed += 1;
            return h;
        }
        return null;
    }

    fn gapOf(a: *Arena, row: usize) f64 {
        const b = a.batch();
        const d = b.kernel.dinoRow(row);
        var best: f64 = 200;
        for (pilot.cast.prey[0..pilot.cast.herd]) |prey| {
            if (!pilot.alive(b, prey)) continue;
            const o = b.kernel.dinoRow(prey);
            best = @min(best, an.hyp(o.x - d.x, o.z - d.z));
        }
        return best;
    }

    /// One tick of the island. Adds what happened to `events`.
    fn step(a: *Arena, events: []Event) !void {
        const s = &a.s.?;
        const b = a.batch();
        const cast = &pilot.cast;
        var health: [pilot.herd_most]f64 = undefined;
        for (cast.prey[0..cast.herd], health[0..cast.herd]) |row, *h| h.* = b.kernel.dinoRow(row).health;
        var before: [pilot.pack_most]struct { health: f64, spent: f64, snap: f64 } = undefined;
        for (cast.hunters[0..cast.pack], before[0..cast.pack]) |row, *was| was.* = .{
            .health = b.kernel.dinoRow(row).health,
            .spent = b.plans[row].spent,
            .snap = if (b.plans[row].wild.manual.action == .strike) b.plans[row].wild.manual.remaining else 0,
        };
        s.time.tick += 1;
        park.world.get().tick = s.time.tick;
        wild.prepare(s);
        b.kernel.env.wind = a.wind;
        _ = try ai.stepWithGuests(b, s.time.tick, clock.TICK, &s.population.?.registry, &.{});
        a.ticks += 1;

        // Share each animal's lost health among the jaws that closed on it.
        var closed: [pilot.pack_most]?usize = @splat(null);
        for (cast.hunters[0..cast.pack], before[0..cast.pack], closed[0..cast.pack]) |row, was, *prey| {
            const after = b.plans[row].wild.manual.remaining;
            const target = b.kernel.dinoRow(row).skip;
            if (was.snap > 0 and strike.atImpact(was.snap, after, strike.period(b, row)) and target >= 0)
                prey.* = std.mem.findScalar(usize, cast.prey[0..cast.herd], @intFromFloat(target));
        }
        var killed = false;
        for (cast.prey[0..cast.herd], health[0..cast.herd], 0..) |row, was, n| {
            const fell = was > 0 and !pilot.alive(b, row);
            const lost = was - if (fell) 0 else b.kernel.dinoRow(row).health;
            if (lost < 1e-4) continue;
            var jaws: f32 = 0;
            for (closed) |c| jaws += if (c == n) 1 else 0;
            if (jaws == 0) {
                // A kill moves its hunters on to the carcass or to other prey.
                if (!fell) continue;
                for (before[0..cast.pack], closed[0..cast.pack]) |bite, *c| if (bite.snap > 0) {
                    c.* = n;
                    jaws += 1;
                };
                if (jaws == 0) continue;
            }
            const first = std.mem.allEqual(u8, a.bites[0..cast.herd], 0);
            for (closed, 0..) |c, i| if (c == n) {
                if (events.len > 0) {
                    events[i].bitten += @as(f32, @floatCast(lost)) / jaws;
                    if (fell) events[i].kill += 1 / jaws;
                }
                a.bites[n] |= @as(u8, 1) << @intCast(i);
            };
            if (first) a.now.round = a.around(row);
            if (fell) {
                killed = true;
                a.now.biters = @floatFromInt(@popCount(a.bites[n]));
            }
        }
        var up: usize = 0;
        var gap: f64 = 200;
        for (cast.hunters[0..cast.pack], before[0..cast.pack], 0..) |row, was, i| {
            const living = pilot.alive(b, row);
            const d = b.kernel.dinoRow(row);
            const hurt: f32 = @floatCast(@max(0, was.health - if (living) d.health else 0));
            a.now.hurt += hurt;
            if (living) {
                up += 1;
                gap = @min(gap, a.gapOf(row));
            } else if (was.health > 0) a.now.lost += 1;
            if (events.len == 0) continue;
            events[i].hurt += hurt;
            events[i].effort += @floatCast(@max(0, b.plans[row].spent - was.spent));
            if (!living and was.health > 0) events[i].died = 1;
            if (killed) events[i].pack_kill = 1;
        }
        a.now.gap = @min(a.now.gap, @as(f32, @floatCast(gap)));
        a.now.seconds = @as(f32, @floatFromInt(a.ticks)) / clock.HZ;
        if (a.alarmed() > 0) a.now.alarm = @min(a.now.alarm, a.now.seconds);
        if (killed) a.now.kill = 1;
        a.over = killed or up == 0 or gap > 150 or a.now.seconds >= a.setup.seconds;
    }

    fn alarmed(a: *Arena) f32 {
        const b = a.batch();
        var up: f32 = 0;
        var awake: f32 = 0;
        for (pilot.cast.prey[0..pilot.cast.herd]) |row| {
            if (!pilot.alive(b, row)) continue;
            up += 1;
            const state = b.kernel.dinoRow(row).state;
            if (state == an.DS.DS_FLEE or state == an.DS.DS_DEFEND) awake += 1;
        }
        return if (up > 0) awake / up else 0;
    }

    /// How evenly the pack stands round an animal.
    fn around(a: *Arena, prey: usize) f32 {
        const b = a.batch();
        const o = b.kernel.dinoRow(prey);
        var sum = [2]f64{ 0, 0 };
        var count: f64 = 0;
        for (pilot.cast.hunters[0..pilot.cast.pack]) |row| {
            const d = b.kernel.dinoRow(row);
            const gap = an.hyp(d.x - o.x, d.z - o.z);
            if (!pilot.alive(b, row) or gap > 40) continue;
            sum[0] += (d.x - o.x) / @max(gap, 0.01);
            sum[1] += (d.z - o.z) / @max(gap, 0.01);
            count += 1;
        }
        return if (count < 2) 0 else @floatCast(1 - an.hyp(sum[0], sum[1]) / count);
    }

    fn film(a: *Arena, frames: []Frame) void {
        const b = a.batch();
        const cast = &pilot.cast;
        for (0..cast.pack + cast.herd) |i| {
            const row = if (i < cast.pack) cast.hunters[i] else cast.prey[i - cast.pack];
            const d = b.kernel.dinoRow(row);
            const p = &b.plans[row];
            frames[i] = .{
                .x = @floatCast(d.x),
                .z = @floatCast(d.z),
                .heading = @floatCast(d.heading),
                .speed = @floatCast(d.speed),
                .health = @floatCast(if (pilot.alive(b, row)) d.health else 0),
                .stamina = @floatCast(1 - p.spent),
                .state = @floatCast(d.state),
                .action = if (p.wild.manual.action == .strike) 1 else 0,
            };
        }
    }

    pub const Out = struct {
        /// By decision, then hunter.
        seen: [][pilot.senses]f32,
        orders: []pilot.Order,
        events: []Event,
        hunts: []Hunt,
        /// By tick, then hunters and prey. Empty when nobody watches.
        frames: []Frame = &.{},
    };

    /// `events.len / pack` decisions in a row, starting new hunts as they
    /// end. Returns how many hunts ended.
    pub fn roll(a: *Arena, weights: ?*const brain.Weights, best: bool, out: Out) !usize {
        const pack: usize = a.setup.pack;
        const each = pack + a.setup.herd;
        const random: ?std.Random = if (best) null else a.random.random();
        var done: usize = 0;
        var film_at: usize = 0;
        @memset(out.events, .{});
        for (0..out.events.len / pack) |t| {
            if (a.over) try a.begin();
            const b = a.batch();
            const events = out.events[t * pack ..][0..pack];
            for (0..pack) |i| {
                const row = pilot.cast.hunters[i];
                const o = t * pack + i;
                out.orders[o] = .{};
                @memset(&out.seen[o], 0);
                if (!pilot.alive(b, row)) continue;
                events[i].here = 1;
                events[i].gap_before = @floatCast(a.gapOf(row));
                if (weights) |w| {
                    pilot.sense(b, i, &out.seen[o]);
                    out.orders[o] = brain.decide(w, &out.seen[o], random);
                    pilot.cast.order(b, i, out.orders[o]);
                }
            }
            for (0..a.setup.think) |_| {
                if (a.over) break;
                try a.step(events);
                if (film_at + each <= out.frames.len) a.film(out.frames[film_at..][0..each]);
                film_at += each;
            }
            const alarm = a.alarmed();
            for (events, 0..) |*e, i| {
                e.gap = @floatCast(a.gapOf(pilot.cast.hunters[i]));
                e.alarm = alarm;
                e.seconds = @as(f32, @floatFromInt(a.setup.think)) / clock.HZ;
                e.over = if (a.over) 1 else 0;
            }
            if (a.over) {
                if (done < out.hunts.len) out.hunts[done] = a.now;
                done += 1;
                // One film shows one hunt.
                if (out.frames.len > 0) return done;
            }
        }
        return done;
    }
};
