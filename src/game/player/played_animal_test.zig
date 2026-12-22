//! Taking over a park or reserve animal uses the mission's role.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const sp = park.spatial;
const Scene = @import("../dinosaurs/life_test.zig").Scene;
const played = @import("played_animal.zig");
const control = @import("../dinosaurs/animal_control.zig");
const stock = @import("../wildlife/stock_birth.zig");
const wild = @import("../wildlife/wildlife.zig");

// Founders are placed as in a reserve, then the island becomes a park.
fn settle(p: *Scene, reserve: bool) !void {
    try p.census();
    if (reserve) return;
    p.s.progress.mode = .sandbox;
    wild.prepare(&p.s);
}

fn walked(s: *@import("../simulation/simulation.zig").Simulation, yaw: f64) !f64 {
    const before = played.body(s).?;
    try s.submit(.{ .animal = .{ .input = .{ .forward = 1, .yaw = yaw, .ticks = 8 } } });
    for (0..8) |_| try s.step();
    const after = played.body(s).?;
    try t.expectEqual(0, played.input(s).ticks);
    return std.math.hypot(after.x - before.x, after.z - before.z);
}

test "played animal: take over a dinosaur and a goat in a park and a reserve, walk, eat and hand them back" {
    for ([_]bool{ false, true }) |reserve| {
        errdefer std.debug.print("reserve {}\n", .{reserve});
        var p = try Scene.init(true);
        defer p.deinit();
        const s = &p.s;
        const b = &s.population.?.herd;
        const h = try p.founder("edmontosaurus", 60, 60, false);
        const goat = try stock.grown(b, sp.GOAT, 70, 60);
        try settle(&p, reserve);
        try t.expectEqual(reserve, s.isReserve() and b.kernel.env.reserve);
        try t.expect(!played.active(s));
        try t.expectError(error.PlayableAnimalRequired, s.submit(.{ .animal = .feed }));

        try s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
        try t.expect(played.isDinosaur(s, h));
        try t.expect(try walked(s, 0.4) > 0.05);
        const d = b.kernel.dinoRow(h.index);
        try t.expect(@as(u32, @intFromFloat(d.dflags)) & park.animals.DF.DF_CONTROLLED != 0);
        // The owner stays off the map while the player is the animal.
        try t.expectError(error.LeaveTheAnimalFirst, s.submit(.{ .owner = .{ .place = .{ .x = d.x + 4, .z = d.z } } }));
        // Hunger grows for a played animal in every mode.
        d.hunger = 0.5;
        for (0..30) |_| try s.step();
        try t.expect(d.hunger > 0.5);
        try s.submit(.{ .animal = .view });
        try t.expect(played.first(s));

        // Taking another animal hands the first back to its herd.
        try s.submit(.{ .animal = .{ .take = .{ .stock = goat } } });
        try t.expect(played.isStock(s, goat) and !played.first(s));
        try t.expect(@as(u32, @intFromFloat(d.dflags)) & park.animals.DF.DF_CONTROLLED == 0);
        try t.expect(try walked(s, 1.2) > 0.05);
        try s.submit(.{ .animal = .release });
        try t.expect(!played.active(s));
        try t.expect(!control.stockAt(s, goat).?.has(park.animals.SF.SF_CONTROLLED));
    }
}

test "played animal: a takeover survives a save and ends when the animal dies" {
    var p = try Scene.init(true);
    defer p.deinit();
    const h = try p.founder("allosaurus", 60, 60, false);
    try settle(&p, false);
    const s = &p.s;
    try s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
    try s.submit(.{ .animal = .view });
    try p.reload();
    try t.expect(played.isDinosaur(&p.s, h) and played.first(&p.s));
    try t.expect(try walked(&p.s, 2.0) > 0.05);
    const b = &p.s.population.?.herd;
    try t.expect(@import("../dinosaurs/dino_damage.zig").hurt(b, h.index, 1e9, null));
    for (0..3) |_| try p.s.step();
    try t.expect(!played.active(&p.s));
}

test "played animal: a dart or a sale hands the animal back, even while paused before a save" {
    var p = try Scene.init(true);
    defer p.deinit();
    const h = try p.founder("allosaurus", 60, 60, false);
    const other = try p.founder("allosaurus", 70, 60, false);
    try settle(&p, false);
    const s = &p.s;
    // A take that fails keeps the animal already played.
    try s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
    const b = &s.population.?.herd;
    b.kernel.dinoRow(other.index).state = park.animals.DS.DS_SLEEP;
    try t.expectError(error.AnimalUnavailable, s.submit(.{ .animal = .{ .take = .{ .dinosaur = other } } }));
    try t.expect(played.isDinosaur(s, h));
    // Asleep from a dart: it stays asleep and the player is handed back.
    const d = b.kernel.dinoRow(h.index);
    d.state = park.animals.DS.DS_SLEEP;
    try s.step();
    try t.expect(!played.active(s));
    try t.expectEqual(park.animals.DS.DS_SLEEP, d.state);
    try t.expect(@as(u32, @intFromFloat(d.dflags)) & park.animals.DF.DF_CONTROLLED == 0);
    // Lost without a step in between, the save still opens, in the park view.
    d.state = park.animals.DS.DS_IDLE;
    try s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
    d.state = park.animals.DS.DS_SLEEP;
    try p.reload();
    try t.expect(!played.active(&p.s));
}

test "played animal: a grown fertile male mates with a ready female beside him, and she lays his clutch" {
    for ([_]bool{ false, true }) |reserve| {
        errdefer std.debug.print("reserve {}\n", .{reserve});
        var p = try Scene.init(true);
        defer p.deinit();
        const s = &p.s;
        const b = &s.population.?.herd;
        const male = try p.founder("triceratops", 60, 60, true);
        const female = try p.founder("triceratops", 61, 60, false);
        // In a park she lays only inside an exhibit.
        if (!reserve) Scene.fence(40, 90);
        try settle(&p, reserve);
        const k = b.kernel;
        const m = k.dinoRow(male.index);
        const f = k.dinoRow(female.index);
        f.x = m.x + 3;
        f.z = m.z;
        const hen = &b.plans[female.index].wild;
        const every = hen.kind.profile().every;
        // Just laid: not ready, nothing to offer.
        hen.breed_days = 0;
        try p.census();
        try s.submit(.{ .animal = .{ .take = .{ .dinosaur = male } } });
        k.buildIndex();
        try t.expect(played.partner(s) == null);
        try t.expectError(error.NoMate, s.submit(.{ .animal = .mate }));
        // Rested half her interval: offered, and mating makes her ready.
        hen.breed_days = every * 0.6;
        hen.breeding = .ready;
        try t.expectEqual(female.index, played.partner(s).?.dinosaur);
        try s.submit(.{ .animal = .mate });
        try t.expectEqual(every, hen.breed_days);
        try t.expect(played.partner(s) == null);
        try p.census();
        errdefer std.debug.print("block {s} comfort {d} days {d}\n", .{ @tagName(hen.breeding), hen.comfort, hen.breed_days });
        try t.expectEqual(1, b.ecology.nests.items.len);
        const nest = b.ecology.nests.items[0];
        try t.expectEqual(@as(u32, @intFromFloat(m.number)), nest.sire);
        try t.expectEqual(@as(u32, @intFromFloat(f.number)), nest.mother);
        // A neutered male is offered no one.
        hen.breed_days = every * 0.6;
        hen.breeding = .ready;
        b.plans[male.index].wild.sterile = true;
        try t.expect(played.partner(s) == null);
    }
}

test "played animal: a young male cannot mate, and a played billy goat sires a litter" {
    var p = try Scene.init(true);
    defer p.deinit();
    const s = &p.s;
    const b = &s.population.?.herd;
    const male = try p.founder("triceratops", 60, 60, true);
    const female = try p.founder("triceratops", 61, 60, false);
    const nanny = try stock.grown(b, sp.GOAT, 80, 60);
    const billy = try stock.grown(b, sp.GOAT, 81, 60);
    try settle(&p, false);
    const k = b.kernel;
    k.dinoRow(male.index).growth = 0.8;
    k.dinoRow(female.index).x = k.dinoRow(male.index).x + 2;
    b.plans[female.index].wild.breed_days = b.plans[female.index].wild.kind.profile().every * 0.6;
    b.plans[female.index].wild.breeding = .ready;
    try s.submit(.{ .animal = .{ .take = .{ .dinosaur = male } } });
    k.buildIndex();
    try t.expect(played.partner(s) == null);

    try t.expect(control.stockAt(s, billy).?.has(park.animals.SF.SF_MALE));
    try s.submit(.{ .animal = .{ .take = .{ .stock = billy } } });
    const her = control.stockRow(s, nanny).?;
    const bio = &b.stock.social[her];
    bio.breed_days = stock.litter_days * 0.55;
    try t.expectEqual(her, played.partner(s).?.stock);
    try s.submit(.{ .animal = .mate });
    const before = stock.census(b).stock;
    for (0..2 * @import("../../integration/clock.zig").HZ) |_| try s.step();
    try t.expect(stock.census(b).stock > before);
    try t.expect(played.partner(s) == null);
}

// Matt (2026-12-20): entering water froze a played dinosaur. It wades and
// swims where the AI's routes would (`wild_water.crossing`).
test "played animal: a swimmer crosses a deep pond, a wader shallow water, and both land in their exhibit" {
    for ([_][]const u8{ "spinosaurus", "edmontosaurus" }) |species| {
        errdefer std.debug.print("playing {s}\n", .{species});
        var p = try Scene.init(true);
        defer p.deinit();
        const m = &park.world.get().map;
        Scene.fence(26, 82);
        for (27..82) |z| for (40..61) |x| {
            _ = m.setCell(@intCast(z * 128 + x), park.map.WATER, 0, 0, 0, false);
        };
        const h = try p.founder(species, 34, 60, false);
        // Over the wader's head for the swimmer, shallow for the wader.
        m.water_level = if (std.mem.eql(u8, species, "spinosaurus")) 3 else 0.6;
        try settle(&p, false);
        const s = &p.s;
        const home = m.regionOf(30, 30);
        try s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
        const d = s.population.?.herd.kernel.dinoRow(h.index);
        var wet: usize = 0;
        for (0..90) |_| {
            d.hunger = 0;
            d.thirst = 0;
            try s.submit(.{ .animal = .{ .input = .{ .forward = 1, .yaw = std.math.pi / 2.0, .ticks = 8 } } });
            for (0..8) |_| try s.step();
            const c = m.cellOf(d.x, d.z);
            if (m.isWater(c.x, c.z)) wet += 1;
            if (c.x >= 66) break;
        }
        try t.expect(wet > 0);
        try t.expect(m.cellOf(d.x, d.z).x >= 66);
        try t.expectEqual(home, m.regionOf(m.cellOf(d.x, d.z).x, m.cellOf(d.x, d.z).z));
        try t.expect(played.isDinosaur(s, h));
    }
}

// Matt (2026-12-20): a played dinosaur runs slightly faster than its own top speed.
test "played animal: a played dinosaur's run beats its own top speed" {
    var p = try Scene.init(true);
    defer p.deinit();
    const h = try p.founder("allosaurus", 20, 64, false);
    try settle(&p, false);
    const s = &p.s;
    try s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
    const d = s.population.?.herd.kernel.dinoRow(h.index);
    d.growth = 1;
    var fastest: f64 = 0;
    for (0..30) |_| {
        try s.submit(.{ .animal = .{ .input = .{ .forward = 1, .yaw = std.math.pi / 2.0, .ticks = 8, .running = true } } });
        for (0..8) |_| {
            try s.step();
            fastest = @max(fastest, d.speed);
        }
    }
    try t.expect(fastest > d.run * 1.05);
    try t.expect(fastest <= d.run * park.animals.PLAYED_RUN + 0.01);
}

test "played animal: a species that raids nests eats eggs one at a time in a park and a reserve, and others cannot" {
    for ([_]bool{ false, true }) |reserve| {
        errdefer std.debug.print("reserve {}\n", .{reserve});
        var p = try Scene.init(true);
        defer p.deinit();
        const s = &p.s;
        const raptor = try p.founder("deinonychus", 60, 60, false);
        const rex = try p.founder("tyrannosaurus", 61, 61, false);
        const grazer = try p.founder("edmontosaurus", 90, 90, false);
        try settle(&p, reserve);
        const id = blk: {
            const b = &s.population.?.herd;
            const id = b.ecology.next_nest;
            b.ecology.next_nest += 1;
            const cell: u32 = @intCast(park.world.get().map.index(61, 60));
            try b.ecology.nests.append(s.allocator, .{ .id = id, .cell = cell, .species = b.plans[raptor.index].wild.species, .count = 3, .days = 1.5, .band = 0, .mother = 0, .sire = 0, .genes = .{ .{}, .{} } });
            // A big carnivore's species leaves eggs alone.
            try s.submit(.{ .animal = .{ .take = .{ .dinosaur = rex } } });
            b.kernel.dinoRow(rex.index).hunger = 0.9;
            try t.expectError(error.NoFoodOrWater, s.submit(.{ .animal = .feed }));
            // Fed, so that it does not hunt the raptor once handed back.
            b.kernel.dinoRow(rex.index).hunger = 0;
            // No animal eats its own kind's eggs.
            try s.submit(.{ .animal = .{ .take = .{ .dinosaur = raptor } } });
            b.kernel.dinoRow(raptor.index).hunger = 0.9;
            try t.expectError(error.NoFoodOrWater, s.submit(.{ .animal = .feed }));
            b.ecology.nests.items[0].species = b.plans[grazer.index].wild.species;
            // Inspecting the nest says so.
            const card = @import("played_sense.zig").read(s, .{ .egg = id }).?;
            try t.expectEqualStrings("Good to eat", card.notes()[0]);
            // Moving off before the egg is eaten leaves it.
            try s.submit(.{ .animal = .feed });
            try t.expectEqual(.eggs, b.plans[raptor.index].wild.food);
            try s.submit(.{ .animal = .{ .input = .{ .side = 1, .ticks = 1 } } });
            try t.expectEqual(.none, b.plans[raptor.index].wild.food);
            try t.expectEqual(3, b.ecology.nests.items[0].count);
            break :blk id;
        };
        for (0..15) |_| try s.step();
        var left: u8 = 3;
        while (left > 0) {
            left -= 1;
            s.population.?.herd.kernel.dinoRow(raptor.index).hunger = 0.9;
            try s.submit(.{ .animal = .feed });
            for (0..15) |_| try s.step();
            // A save made during the meal carries on with it.
            if (left == 1) try p.reload();
            for (0..15 * 6) |_| {
                if (s.population.?.herd.plans[raptor.index].wild.manual.action == .none) break;
                try s.step();
            }
            const b = &s.population.?.herd;
            try t.expect(b.kernel.dinoRow(raptor.index).hunger < 0.7);
            const nest = b.ecology.index(id);
            try t.expectEqual(left, if (nest) |at| b.ecology.nests.items[at].count else 0);
            try t.expectEqual(left == 0, nest == null);
        }
        try t.expectError(error.NoFoodOrWater, s.submit(.{ .animal = .feed }));
    }
}

test "played animal: a pig eats eggs in a park and a reserve, a goat does not, and the mother beside the nest strikes" {
    for ([_]bool{ false, true }) |reserve| {
        errdefer std.debug.print("reserve {}\n", .{reserve});
        var p = try Scene.init(true);
        defer p.deinit();
        const s = &p.s;
        const b = &s.population.?.herd;
        // A herbivore mother, and a carnivore with no defense of its own.
        const hen = try p.founder(if (reserve) "tyrannosaurus" else "edmontosaurus", 90, 90, false);
        const mate = try p.founder(if (reserve) "tyrannosaurus" else "edmontosaurus", 95, 90, false);
        const pig = try stock.grown(b, sp.PIG, 60, 60);
        const goat = try stock.grown(b, sp.GOAT, 60, 61);
        try settle(&p, reserve);
        const m = &park.world.get().map;
        const cell: u32 = @intCast(m.index(60, 60));
        const d = b.kernel.dinoRow(hen.index);
        const id = b.ecology.next_nest;
        b.ecology.next_nest += 1;
        try b.ecology.nests.append(s.allocator, .{ .id = id, .cell = cell, .species = b.plans[hen.index].wild.species, .count = 3, .days = 1.5, .band = 0, .mother = @intFromFloat(d.number), .sire = 0, .genes = .{ .{}, .{} } });
        for ([_]u32{ goat, pig }) |n| {
            try s.submit(.{ .animal = .{ .take = .{ .stock = n } } });
            const a = control.stockAt(s, n).?;
            const at = m.cellCenter(60, 60);
            a.x, a.z = .{ at.x, at.z };
            a.hunger = 0.9;
            s.submit(.{ .animal = .feed }) catch |err| if (err != error.NoFoodOrWater or n == pig) return err;
            for (0..15 * 4) |_| try s.step();
            try t.expectEqual(@as(u8, if (n == pig) 2 else 3), b.ecology.nests.items[b.ecology.index(id).?].count);
        }
        const a = control.stockAt(s, pig).?;
        try t.expect(a.hunger < 0.5);
        const card = @import("played_sense.zig").read(s, .{ .egg = id }).?;
        try t.expectEqualStrings("Good to eat", card.notes()[0]);
        // With the mother standing over it, eating costs a blow.
        d.x, d.z = .{ a.x + d.girth, a.z };
        d.y = a.y;
        // Her mate is nearer to her than the pig. The blow is not for it.
        const other = b.kernel.dinoRow(mate.index);
        other.x, other.y, other.z = .{ d.x, d.y, d.z + 0.5 };
        b.kernel.buildIndex();
        a.hunger = 0.9;
        const health = a.health;
        try s.submit(.{ .animal = .feed });
        try t.expectEqual(.strike, b.plans[hen.index].wild.manual.action);
        for (0..15 * 2) |_| try s.step();
        try t.expect(control.stockAt(s, pig) == null or control.stockAt(s, pig).?.health < health);
    }
}

test "played animal: every stalker creeps with the key, a sprint ends it at once, and the choice survives a save" {
    const stalking = @import("../dinosaurs/stalking.zig");
    const lift = @import("played_flight.zig");
    for ([_][]const u8{ "allosaurus", "tyrannosaurus", "deinonychus", "spinosaurus", "quetzalcoatlus" }) |kind| for ([_]bool{ false, true }) |reserve| {
        errdefer std.debug.print("{s} reserve {}\n", .{ kind, reserve });
        var p = try Scene.init(true);
        defer p.deinit();
        const h = try p.founder(kind, 60, 60, false);
        try settle(&p, reserve);
        try p.s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
        try t.expect(played.canStalk(&p.s));
        const low: @import("owner.zig").Input = .{ .forward = 1, .ticks = 30, .stance = .crouch };
        try p.s.submit(.{ .animal = .{ .input = low } });
        for (0..20) |_| try p.s.step();
        const d = p.s.population.?.herd.kernel.dinoRow(h.index);
        try t.expect(park.animals.creeping(d));
        try t.expect(d.speed > 0 and d.speed < 0.9 * d.walk);
        try t.expect(stalking.shows(&p.s.population.?.herd, h.index) < 0.6);
        try p.reload();
        // The command runs out, and it still lies low.
        for (0..20) |_| try p.s.step();
        const e = p.s.population.?.herd.kernel.dinoRow(h.index);
        try t.expect(park.animals.creeping(e) and e.speed < 0.05);
        var fast = low;
        fast.sprint = true;
        try p.s.submit(.{ .animal = .{ .input = fast } });
        try t.expect(!park.animals.creeping(e));
        try t.expectEqual(.stand, played.input(&p.s).stance);
        fast.stance = .stand;
        // Let go within the same step, it stays up.
        fast.sprint = false;
        try p.s.submit(.{ .animal = .{ .input = fast } });
        try t.expect(!park.animals.creeping(e));
        fast.sprint = true;
        for (0..45) |_| {
            try p.s.submit(.{ .animal = .{ .input = fast } });
            try p.s.step();
        }
        try t.expect(!park.animals.creeping(e) and e.speed > e.walk);
        // Handed back, it is an ordinary animal again.
        try p.s.submit(.{ .animal = .{ .input = low } });
        try p.s.step();
        try t.expect(park.animals.creeping(e));
        if (lift.canFly(&p.s, h)) {
            var up = low;
            up.lift = 1;
            try p.s.submit(.{ .animal = .{ .input = up } });
            try t.expectEqual(.stand, played.input(&p.s).stance);
        }
        try p.s.submit(.{ .animal = .release });
        try t.expect(!e.has(sp.STALKING));
    };
}

test "played animal: a plant eater and a Deinosuchus on land do not stalk" {
    for ([_][]const u8{ "triceratops", "deinosuchus" }) |kind| {
        var p = try Scene.init(true);
        defer p.deinit();
        const h = try p.founder(kind, 60, 60, false);
        try settle(&p, true);
        try p.s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
        try t.expect(!played.canStalk(&p.s));
        try p.s.submit(.{ .animal = .{ .input = .{ .forward = 1, .ticks = 30, .stance = .crouch, .sprint = true } } });
        for (0..5) |_| try p.s.step();
        try t.expect(!park.animals.creeping(p.s.population.?.herd.kernel.dinoRow(h.index)));
        // Sprinting leaves the Deinosuchus's sink key as it is.
        try t.expectEqual(.crouch, played.input(&p.s).stance);
    }
}

test "played animal: prey makes out a stalking player as late as the AI's stalkers, and runs once it does" {
    const ai = @import("../dinosaurs/behavior.zig");
    const herd = @import("../dinosaurs/herd.zig");
    const wary = @import("../dinosaurs/wary.zig");
    var p = try Scene.init(true);
    defer p.deinit();
    const h = try p.founder("allosaurus", 60, 40, false);
    const prey = try p.founder("edmontosaurus", 60, 80, false);
    const goat = try stock.grown(&p.s.population.?.herd, sp.GOAT, 70, 70);
    try settle(&p, true);
    const b = &p.s.population.?.herd;
    try p.s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
    const d = b.kernel.dinoRow(h.index);
    const q = b.kernel.dinoRow(prey.index);
    const a = control.stockAt(&p.s, goat).?;
    // How near it comes, walking and stalking, before the prey is sure.
    var seen_at: [2]f64 = undefined;
    for (&seen_at, [_]@import("owner.zig").Stance{ .stand, .crouch }) |*out, stance| {
        try p.s.submit(.{ .animal = .{ .input = .{ .forward = 1, .running = false, .ticks = 60, .stance = stance } } });
        for (0..15) |_| try p.s.step();
        try t.expectEqual(stance == .crouch, park.animals.creeping(d));
        q.state = @backingInt(ai.State.idle);
        var turn = ai.Turn{ .batch = b };
        var self = ai.Routine.init(&turn, prey.index, park.animals.Ground.now().regionOf(q.x, q.z), park.world.get().tick);
        const was = [2]f64{ d.x, d.z };
        defer d.x, d.z = was;
        const open: ?f64 = if (stance == .crouch) null else wary.shows(b, h.index);
        out.* = 0;
        for (0..60) |k| {
            const gap = 60 - @as(f64, @floatFromInt(k));
            d.x = q.x + gap * @sin(q.heading);
            d.z = q.z + gap * @cos(q.heading);
            if (herd.notice(&self, h.index, open, null, 36, 0) < 1) continue;
            out.* = gap;
            break;
        }
    }
    errdefer std.debug.print("walking seen from {d:.0} m, stalking from {d:.0} m\n", .{ seen_at[0], seen_at[1] });
    try t.expect(seen_at[1] > 5 and seen_at[1] < 0.7 * seen_at[0]);
    // Seen creeping up, it is a hunter: they run and do not just walk off.
    d.x, d.z = .{ q.x + 9 * @sin(q.heading), q.z + 9 * @cos(q.heading) };
    a.x, a.z = .{ d.x + 6, d.z };
    var ran = false;
    var scared = false;
    for (0..60) |_| {
        try p.s.step();
        ran = ran or ai.state(q) == .flee;
        scared = scared or a.scare_t > 0;
    }
    try t.expect(ran and scared);
}

test "played animal: a goat behind a fence stays calm when the player stalks past it" {
    for ([_]bool{ false, true }) |fenced| {
        errdefer std.debug.print("fenced {}\n", .{fenced});
        var p = try Scene.init(true);
        defer p.deinit();
        const h = try p.founder("allosaurus", 60, 60, false);
        const goat = try stock.grown(&p.s.population.?.herd, sp.GOAT, 67, 60);
        try settle(&p, true);
        const m = &park.world.get().map;
        const column = 64;
        if (fenced) for (0..@intCast(m.n)) |z| {
            _ = m.setEdge(1, @as(i64, @intCast(z)) * (m.n + 1) + column, park.map.FENCE_HIGH);
        };
        for (0..2) |_| try p.s.step();
        try p.s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
        try p.s.submit(.{ .animal = .{ .input = .{ .forward = 1, .yaw = std.math.pi / 2.0, .ticks = 60, .stance = .crouch } } });
        var scared = false;
        for (0..60) |_| {
            try p.s.step();
            scared = scared or control.stockAt(&p.s, goat).?.scare_t > 0;
        }
        try t.expect(park.animals.creeping(p.s.population.?.herd.kernel.dinoRow(h.index)));
        try t.expectEqual(!fenced, scared);
    }
}
