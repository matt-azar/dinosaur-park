//! Opt-in simulation probe. See docs/handoffs/comparison/herd.md.
//! The fence thresholds reproduce scripts/dino_stuck_test.gd, including
//! disjoint attempts where an animal gives up and retries in the same spot.
const std = @import("std");
const park = @import("park");
const ai = @import("src/game/dinosaurs/behavior.zig");
const sim = @import("src/game/simulation/simulation.zig");
const Simulation = sim.Simulation;
const reserve = @import("src/game/survival/reserve.zig");
const island = @import("src/world/island.zig");
const format = @import("src/saves/format.zig");
const clock = @import("src/integration/clock.zig");
const sp = park.spatial;
const out = std.debug.print;
const ecology = @import("src/game/dinosaurs/ecology.zig");

const Intent = struct {
    number: f64 = -1,
    x: f64 = 0,
    y: f64 = 0,
    z: f64 = 0,
    still: u64 = 0,
    near: u64 = 0,
    episode: bool = false,

    fn moved(self: Intent, d: *const park.animals.Dino) bool {
        const x = d.x - self.x;
        const y = d.y - self.y;
        const z = d.z - self.z;
        return self.number != d.number or x * x + y * y + z * z > 4;
    }
};

// Daily time budgets, in animal-seconds. Hunting and scavenging
// differ even if the same species happens to be eating at sunset.
const Foraging = struct {
    hunters: usize = 0,
    fed: usize = 0,
    hungry: usize = 0,
    desperate: usize = 0,
    hunting: usize = 0,
    stalk: usize = 0,
    rush: usize = 0,
    rest: usize = 0,
    carcass: usize = 0,
    stock: usize = 0,
    fish: usize = 0,
    roam: usize = 0,
    water: usize = 0,
    asleep: usize = 0,
    flee: usize = 0,
    grazer_dry: usize = 0,
    grazer_hungry: usize = 0,

    fn sample(self: *Foraging, d: *const park.animals.Dino, p: *const @import("src/game/dinosaurs/dinos.zig").Plan) void {
        if (!d.has(sp.CARNIVORE)) {
            if (d.hunger >= 0.9) self.grazer_hungry += 1;
            if (d.thirst >= 0.9) self.grazer_dry += 1;
            return;
        }
        self.hunters += 1;
        if (d.hunger <= 0.25) self.fed += 1;
        if (d.hunger > 0.5) self.hungry += 1;
        if (d.hunger > 0.85) self.desperate += 1;
        if (d.hunt_rest > 0) self.rest += 1;
        switch (ai.state(d)) {
            .hunt => {
                self.hunting += 1;
                if (d.has(sp.STALKING)) self.stalk += 1 else self.rush += 1;
            },
            .eat, .to_food => {
                if (p.wild.food == .fish) self.fish += 1 else if (d.target >= 0) self.stock += 1 else if (d.skip >= 0) self.carcass += 1;
            },
            .patrol, .wander => self.roam += 1,
            .to_water, .drink => self.water += 1,
            .doze, .to_rest => self.asleep += 1,
            .flee => self.flee += 1,
            else => {},
        }
    }

    fn reportDay(self: *Foraging, s: *Simulation) void {
        var carrion: usize = 0;
        var kilograms: f64 = 0;
        const b = &s.population.?.herd;
        for (b.kernel.d_live, 0..) |live, id| {
            if (live == 0 or !b.kernel.dinoRow(id).has(sp.DEAD)) continue;
            if (b.plans[id].meat_kg > 0.05) {
                carrion += 1;
                kilograms += b.plans[id].meat_kg;
            }
        }
        out("DIET day={d} bodies={d} meat_kg={d:.0}", .{ s.time.tick / reserve.dayTicks(s), carrion, kilograms });
        inline for (comptime std.meta.fieldNames(Foraging)) |field| out(" " ++ field ++ "={d}", .{@field(self, field)});
        out("\n", .{});
        self.* = .{};
    }
};

const Totals = struct {
    diet: Foraging = .{},
    land: u64 = 0,
    held: u64 = 0,
    longest: u64 = 0,
    episodes: u64 = 0,
    reverse: u64 = 0,
    turning: u64 = 0,
    penetration: u64 = 0,
    worst: f64 = 0,
    mud: u64 = 0,
    dust: u64 = 0,
    crowd: u64 = 0,
    calls: u64 = 0,
    thunder: u64 = 0,
    actions: [31]u64 = @splat(0),

    fn observe(self: *Totals, s: *Simulation, previous: []Intent, step: usize) void {
        const b = &s.population.?.herd;
        const m = &park.world.get().map;
        while (s.events.pop()) |e| switch (e.kind) {
            .animal_call => self.calls += 1,
            .lightning => self.thunder += 1,
            else => {},
        };
        for (b.kernel.d_live, 0..) |live, id| {
            if (live == 0) continue;
            const d = b.kernel.dinoRow(id);
            const p = &b.plans[id];
            const q = &previous[id];
            const cell = m.cellOf(d.x, d.z);
            if (d.has(sp.DEAD | sp.CARRIED)) {
                q.* = .{};
                continue;
            }
            const action = ai.state(d);
            if (s.isReserve() and s.time.tick % clock.HZ == 0) self.diet.sample(d, p);
            self.actions[@intFromFloat(d.state)] += 1;
            if (action == .wallow and p.routine.errand == .mud) self.mud += 1;
            if (action == .wallow and p.routine.errand == .dust) self.dust += 1;
            if (action == .watch and p.routine.errand == .crowd) self.crowd += 1;
            if (p.wild.airborne or action == .sleep or m.isWater(cell.x, cell.z)) {
                q.* = .{};
                continue;
            }
            self.land += 1;
            if (s.isReserve()) continue;
            if (b.kernel.footwork.items[id].active()) self.turning += 1;
            const along = (d.x - d.px) * @sin(d.pheading) + (d.z - d.pz) * @cos(d.pheading);
            if (along < -0.001) self.reverse += 1;
            var shapes: [3]park.map.Shape = undefined;
            const body = park.animals.Animals.bodyOf(d, &shapes);
            const depth = m.bodyFence(d.x, d.z, d.heading, body, park.map.BODY_ALL);
            if (depth > 0.0001) {
                self.penetration += 1;
                self.worst = @max(self.worst, depth);
            }
            if (q.moved(d)) {
                const reset = q.number == d.number;
                q.* = .{ .number = d.number, .x = d.x, .y = d.y, .z = d.z };
                if (reset) continue;
            }
            if (p.route.empty()) switch (action) {
                .to_food, .to_water, .patrol, .to_rest, .hunt, .flee, .wander => {},
                else => continue,
            };
            for (body) |*shape| {
                if (shape.front > 0) shape.front += 0.6;
                if (shape.back > 0) shape.back += 0.6;
                if (shape.half > 0) shape.half += 0.6;
            }
            q.still += 1;
            if (m.bodyFence(d.x, d.z, d.heading, body, park.map.BODY_ALL) > 0) q.near += 1;
            if (q.still < 15 * clock.HZ or q.near * 2 < q.still) continue;
            self.longest = @max(self.longest, q.still);
            self.held += 1;
            if (q.episode) continue;
            q.episode = true;
            self.episodes += 1;
            out("STUCK step={d} {s} #{d:.0} cell={d},{d} state={s} goal={d} hunger={d:.3} thirst={d:.3}\n", .{
                step, @tagName(p.wild.kind), d.number, cell.x, cell.z, @tagName(action), p.goal, d.hunger, d.thirst,
            });
        }
    }
};

// Only for a zero-tick opening probe. Count every pair once, including
// different species and animals sharing the same starting cell.
fn spacing(s: *Simulation) void {
    const cap = @import("content").rules.ceiling;
    const k = s.population.?.herd.kernel;
    var centers: [cap][2]f64 = undefined;
    var n: usize = 0;
    for (k.d_live, 0..) |present, i| {
        if (present == 0) continue;
        const d = k.dinoRow(i);
        if (d.has(sp.DEAD | sp.GONE | sp.CARRIED)) continue;
        centers[n] = .{ d.x, d.z };
        n += 1;
    }
    for (k.s_live, 0..) |present, i| {
        if (present == 0) continue;
        const a = k.stockRow(i);
        if (a.has(park.animals.SF.SF_DEAD | park.animals.SF.SF_GONE)) continue;
        centers[n] = .{ a.x, a.z };
        n += 1;
    }
    if (n < 2) return;
    var gap: [cap]f64 = @splat(std.math.inf(f64));
    for (centers[0..n], 0..) |p, i| {
        for (centers[0..i], 0..) |q, j| {
            const dx = p[0] - q[0];
            const dz = p[1] - q[1];
            const r = dx * dx + dz * dz;
            gap[i] = @min(gap[i], r);
            gap[j] = @min(gap[j], r);
        }
    }
    std.mem.sort(f64, gap[0..n], {}, std.sort.asc(f64));
    out("ISLAND count={d} nearest metres min/50/90/max={d:.2}/{d:.2}/{d:.2}/{d:.2} coincident={d}\n", .{ n, @sqrt(gap[0]), @sqrt(gap[n / 2]), @sqrt(gap[n * 9 / 10]), @sqrt(gap[n - 1]), std.mem.countScalar(f64, gap[0..n], 0) });
    for (reserve.notables(s)) |entry| if (entry) |who| {
        out("ISLAND {s} #{d} value={d:.2}\n", .{ @tagName(who.honor), who.number, who.value });
    };
}

fn report(s: *Simulation) void {
    const c = reserve.census(s);
    const b = &s.population.?.herd;
    const h = b.ecology.records.history.items;
    out("CENSUS tick={d} day={d} history={d} herbivores={d} carnivores={d} stock={d} eggs={d} available={d} wet={} trees_lost={d}", .{
        s.time.tick, b.ecology.day, h.len, c.herbivores, c.carnivores, c.livestock, c.eggs, c.room(), (s.forecast orelse reserve.season(s)).wet, b.ecology.lost_trees,
    });
    if (h.len > 0) {
        const flow = &h[h.len - 1].flow;
        out(" births={d} deaths={d} killed={d} hunger={d} thirst={d} age={d} other={d}", .{ flow.born, flow.died(), flow.causes[0], flow.causes[1], flow.causes[2], flow.causes[3], flow.causes[4] });
    }
    out("\n", .{});
    for (s.catalog.?.data().species, 0..) |def, i| {
        const a = c.animals[i];
        out(" {s}={d}/{d}/{d}", .{ def.id, a.males, a.females, a.herds });
    }
    for ([_]usize{ reserve.goat, reserve.pig }) |i| {
        const a = c.animals[i];
        out(" {s}={d}/{d}/{d}", .{ if (i == reserve.goat) "goats" else "pigs", a.males, a.females, a.herds });
    }
    out("\n", .{});
    if (!s.isReserve()) return;
    if (h.len > 0) {
        const flow = &h[h.len - 1].flow;
        out("HUNTS day={d}", .{h[h.len - 1].day});
        for (s.catalog.?.data().species, 0..) |def, i| {
            if (flow.kills[i] > 0) out(" killer_{s}={d}", .{ def.id, flow.kills[i] });
            if (flow.lost[i] > 0) out(" lost_{s}={d}", .{ def.id, flow.lost[i] });
        }
        out(" lost_goat={d} lost_pig={d}\n", .{ flow.lost[reserve.goat], flow.lost[reserve.pig] });
    }
    var thirsty: [31]u16 = @splat(0);
    var hungry: [31]u16 = @splat(0);
    var blocks: [std.meta.fieldNames(ecology.Block).len]usize = @splat(0);
    var prey: f64 = 0;
    var demand: f64 = 0;
    for (b.kernel.d_live, 0..) |present, i| {
        if (present == 0) continue;
        const d = b.kernel.dinoRow(i);
        if (d.has(sp.DEAD | sp.CARRIED)) continue;
        const p = &b.plans[i];
        const action = @backingInt(ai.state(d));
        if (d.thirst >= 0.9) thirsty[action] += 1;
        if (d.hunger >= 0.9) hungry[action] += 1;
        if (!d.has(sp.MALE)) blocks[@backingInt(p.wild.breeding)] += 1;
        if (d.has(sp.CARNIVORE)) {
            demand += p.food_kg * (0.25 + 0.75 * d.growth);
        } else if (!p.wild.kind.profile().safe or d.growth < 0.8) prey += @import("src/game/dinosaurs/dino_damage.zig").bodyMass(b, i);
    }
    for (b.kernel.s_live, 0..) |present, i| {
        if (present == 0) continue;
        const a = b.kernel.stockRow(i);
        if (!a.has(park.animals.SF.SF_DEAD)) prey += @import("src/game/dinosaurs/dino_damage.zig").stockMeat(b, a);
    }
    out("NEEDS", .{});
    for (thirsty, hungry, 0..) |a, hunger, i| {
        if (a == 0 and hunger == 0) continue;
        const state = @tagName(@as(ai.State, @fromBackingInt(@intCast(i))));
        if (a != 0) out(" thirsty_{s}={d}", .{ state, a });
        if (hunger != 0) out(" hungry_{s}={d}", .{ state, hunger });
    }
    out("\n", .{});
    out("BREED prey_days={d:.1}", .{prey / @max(1, demand)});
    for (blocks, 0..) |n, i| {
        if (n > 0) out(" {s}={d}", .{ @tagName(@as(ecology.Block, @fromBackingInt(@intCast(i)))), n });
    }
    out("\n", .{});
}

// An optional trace records either one hatch number or every animal
// with a critical need (number 0). Keep observation out of the hot loop.
fn trace(s: *Simulation, number: u32) void {
    const b = &s.population.?.herd;
    const m = &park.world.get().map;
    for (b.kernel.d_live, 0..) |live, id| {
        if (live == 0) continue;
        const d = b.kernel.dinoRow(id);
        if (number == 0) {
            if (@max(d.thirst, d.hunger) < 0.90 or d.has(sp.DEAD | sp.CARRIED)) continue;
        } else if (number != @as(u32, @intFromFloat(d.number))) continue;
        const p = &b.plans[id];
        const c = m.cellOf(d.x, d.z);
        // Dead rows retain their number until the carcass disappears.
        // Their state is a sentinel outside the living behavior enum.
        const action = if (d.has(sp.DEAD)) "dead" else @tagName(ai.state(d));
        const fresh = if (m.regionInfo(m.regionAt(c.x, c.z))) |region| region.fresh.len else 0;
        out("TRACE tick={d} {s} #{d:.0} cell={d},{d} goal={d},{d} action={s} speed={d:.2} route={d:.0} food={d:.2} thirst={d:.2} health={d:.3} fresh={d} timer={d:.1}\n", .{
            s.time.tick, @tagName(p.wild.kind), d.number, c.x, c.z, @rem(p.goal, m.n), @divTrunc(p.goal, m.n), action, d.speed, d.route_n, d.hunger, d.thirst, d.health, fresh, p.timer,
        });
    }
}

fn openPool(d: *const park.animals.Dino) bool {
    const m = &park.world.get().map;
    const c = m.cellOf(d.x, d.z);
    for ([_]i64{ -2, -1, 0, 1, 2 }) |x| {
        for ([_]i64{ -2, -1, 0, 1, 2 }) |z| {
            if (!m.isWater(c.x + x, c.z + z)) return false;
        }
    }
    return true;
}

fn capture(s: *Simulation, io: std.Io, directory: []const u8, seen: *[17]bool) !void {
    const b = &s.population.?.herd;
    for (b.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = b.kernel.dinoRow(i);
        if (d.has(sp.DEAD | sp.CARRIED)) continue;
        const p = &b.plans[i];
        const action = ai.state(d);
        const names = [_][]const u8{ "mud", "dust", "bask", "crowd", "play", "swim", "turn", "chorus", "spar", "yield", "greet", "fight", "raid", "defend", "fly", "paddle", "float" };
        const key: usize = if (b.kernel.footwork.items[i].active() and !seen[6]) 6 else if (p.routine.chorus_day != 0 and p.wild.called == s.time.tick and !seen[7]) 7 else if (p.wild.airborne and d.y > 3 and !seen[14]) 14 else switch (action) {
            .wallow => if (p.routine.errand == .mud) 0 else 1,
            .bask => 2,
            .watch => if (p.routine.errand == .crowd) 3 else continue,
            .play => 4,
            .swim => if (!seen[5]) 5 else if (!seen[15] and d.speed > 0.5 and openPool(d)) 15 else if (!seen[16] and p.timer > 5 and openPool(d)) 16 else continue,
            .spar => 8,
            .yield => 9,
            .greet => 10,
            .fight => 11,
            .eat => if (p.wild.food == .eggs) 12 else continue,
            .defend => 13,
            else => continue,
        };
        if (seen[key]) continue;
        var buf: [4096]u8 = undefined;
        const path = try std.fmt.bufPrint(&buf, "{s}/{s}.save", .{ directory, names[key] });
        try s.saveTo(s.allocator, io, path);
        seen[key] = true;
        out("CAPTURE {s} {s} #{d:.0} tick={d} xyz={d:.2},{d:.2},{d:.2} heading={d:.3} size={d:.2} time={d:.2}\n", .{
            names[key], @tagName(p.wild.kind), d.number, s.time.tick, d.x, d.y, d.z, d.heading, p.growth.scale, p.timer,
        });
    }
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const alloc = init.gpa;
    if (args.len == 3 and std.mem.eql(u8, args[1], "showcase")) {
        var buf: [4096]u8 = undefined;
        var writer = std.Io.File.stdout().writerStreaming(init.io, &buf);
        try @import("src/game/openings/showcase.zig").create(init, &.{ args[0], "showcase", "--save", args[2] }, &writer.interface);
        return writer.interface.flush();
    }
    if (args.len < 4 or args.len > 7) return error.ExpectedSaveTicksWorkers;
    const focus = if (args.len == 7) try std.fmt.parseInt(u32, args[6], 10) else null;
    const count = try std.fmt.parseInt(usize, args[2], 10);
    const workers = try std.fmt.parseInt(usize, args[3], 10);
    const stock = std.meta.stringToEnum(island.Stock, args[1]);
    const bytes = if (stock) |setting| blk: {
        var catalog = try @import("src/integration/catalog.zig").Catalog.defaults(alloc);
        defer catalog.deinit();
        const seed = if (args.len > 4) try std.fmt.parseInt(u64, args[4], 10) else 987;
        const land = try island.start(alloc, &catalog, seed, 192, .reserve, setting);
        break :blk land.bytes;
    } else try std.Io.Dir.cwd().readFileAlloc(init.io, args[1], alloc, .limited(format.max_bytes));
    defer alloc.free(bytes);
    defer park.world.shutdown();
    const input = try format.Capture.parse(bytes);
    if (stock == null) try sim.loadMap(input, alloc);
    try park.jobs.start(init.io, workers);
    var s = try Simulation.init(input, alloc);
    defer s.deinit();
    try @import("src/game/wildlife/wildlife.zig").validate(&s);
    const cycle = if (s.isReserve()) reserve.dayTicks(&s) else @import("src/game/economy/economy.zig").dayTicks(s.catalog.?.data());
    out("START seed={d} cycle={d} tick={d} threads={d}\n", .{ input.seed, cycle, input.tick, workers });
    report(&s);
    if (stock != null and count == 0) spacing(&s);
    if (focus) |id| trace(&s, id);
    var totals = Totals{};
    const memory = try alloc.alloc(Intent, @import("src/game/dinosaurs/dinos.zig").max_slots);
    defer alloc.free(memory);
    @memset(memory, .{});
    var seen: [17]bool = @splat(false);
    for (0..count) |step| {
        try s.step();
        totals.observe(&s, memory, step + 1);
        if (args.len == 6) {
            try capture(&s, init.io, args[5], &seen);
            if (s.isReserve() and s.time.tick == 6 * cycle + @import("src/game/economy/economy.zig").dayTicks(s.catalog.?.data()) * 9 / 10) {
                var buf: [4096]u8 = undefined;
                const path = try std.fmt.bufPrint(&buf, "{s}/dusk.save", .{args[5]});
                try s.saveTo(alloc, init.io, path);
                out("CAPTURE dusk day=7 tick={d}\n", .{s.time.tick});
            }
        }
        if (s.time.tick % cycle == 0) {
            report(&s);
            if (s.isReserve()) {
                totals.diet.reportDay(&s);
                const days = s.time.tick / cycle;
                if (args.len == 6 and (days == 14 or days == 22)) {
                    var buf: [4096]u8 = undefined;
                    const path = try std.fmt.bufPrint(&buf, "{s}/day{d}.save", .{ args[5], days });
                    try s.saveTo(alloc, init.io, path);
                }
            }
        }
        if (focus) |id| if (s.time.tick % clock.HZ == 0) trace(&s, id);
    }
    if (s.time.tick % cycle != 0) report(&s);
    const hash = try s.digest(alloc);
    out("RESULT ticks={d} hash={x} episodes={d} land_ticks={d} held_ticks={d} longest_ticks={d} reverse_ticks={d} turns={d} penetration_ticks={d} worst_m={d:.4} mud={d} dust={d} crowd={d} calls={d} lightning={d}\n", .{
        count, hash, totals.episodes, totals.land, totals.held, totals.longest, totals.reverse, totals.turning, totals.penetration, totals.worst, totals.mud, totals.dust, totals.crowd, totals.calls, totals.thunder,
    });
    for (totals.actions, 0..) |ticks, i| {
        if (ticks > 0) out(" {s}={d}", .{ @tagName(@as(ai.State, @fromBackingInt(@intCast(i)))), ticks });
    }
    out("\n", .{});
    if (totals.longest >= 60 * clock.HZ) return error.Stuck;
}
