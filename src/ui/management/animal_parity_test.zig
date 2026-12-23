//! Drive the visitor's actual inspector, orbit and placement controls using
//! a disposable store. Check the Clay hit boxes after each layout change.
const std = @import("std");
const t = std.testing;
const expect = t.expect;
const equal = t.expectEqual;
const park = @import("park");
const fixture = @import("../../tests/save_comparison_test.zig");
const Life = @import("../../game/dinosaurs/life_test.zig").Scene;
const Scene = @import("../../view.zig").Scene;
const Session = @import("../../presentation/platform/session.zig").Session;
const Store = @import("../../saves/slots.zig").Store;
const hud = @import("../hud/hud.zig");
const animal = @import("../../presentation/animal.zig");
const Handle = @import("../../game/simulation/entities.zig").Handle;
const hz = @import("../../integration/clock.zig").HZ;
const keys = @import("../../presentation/rendering/gpu.zig").sdl;
const labels = @import("../../tests/hud_text.zig");
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const Mesh = @import("../../presentation/rendering/mesh.zig").Mesh;
const files = @import("filing.zig");
const wild = @import("../../game/wildlife/wildlife.zig");

pub fn open(tmp: *t.TmpDir, session: *Session) !*Scene {
    const store = Store{ .io = t.io, .dir = tmp.dir, .alloc = t.allocator };
    const scene = try fixture.open(store, session, null);
    scene.width = 1280;
    scene.height = 960;
    scene.ui.settings.minimap = false;
    scene.ui.menu = null;
    scene.ui.at_title = false;
    return scene;
}

pub fn canvas(scene: *Scene) hud.Canvas {
    scene.ui.used = 0;
    scene.ui.mouse = .{ -1, -1 };
    scene.mesh.clear();
    return .{ .ui = &scene.ui, .mesh = &scene.mesh, .width = @floatFromInt(scene.width), .height = @floatFromInt(scene.height) };
}

fn inspect(scene: *Scene, h: Handle) !void {
    const s = scene.world;
    const b = &s.population.?.herd;
    scene.orbit.track(s);
    try equal(h.index, scene.orbit.follow.?);
    try equal(h.generation, scene.orbit.generation);
    try expect(scene.orbit.tracking);
    const d = b.kernel.dinoRow(h.index);
    const info = hud.Info{ .guests = 0, .dinos = b.kernel.dinos.used, .tick = s.time.tick, .paused = true, .speed = 1, .following = @intFromFloat(d.number) };
    try animal.draw(canvas(scene), info, s, scene.orbit);
    try expect(scene.ui.animal.subject.?.eql(h));
    try expect(button(scene, .{ .follow = h }) != null);
}

fn select(scene: *Scene, h: Handle) !void {
    try expect(try scene.activate(.{ .animal = h.index }));
    try inspect(scene, h);
}

fn button(scene: *Scene, action: animal.Action) ?hud.Hit {
    for (scene.ui.hits[0..scene.ui.used]) |hit| {
        if (hit.action == .animal_action and std.meta.eql(hit.action.animal_action, action)) return hit;
    }
    return null;
}

fn click(scene: *Scene, action: animal.Action) !void {
    try press(scene, button(scene, action) orelse return error.MissingAnimalControl);
}

pub fn press(scene: *Scene, hit: hud.Hit) !void {
    const r = hit.rect;
    try expect(r.x >= 0 and r.y >= 0 and r.x + r.w <= @as(f32, @floatFromInt(scene.width)) and r.y + r.h <= @as(f32, @floatFromInt(scene.height)));
    scene.ui.mouse = .{ r.x + 0.5 * r.w, r.y + 0.5 * r.h };
    const actual = scene.ui.hit(scene.ui.mouse[0], scene.ui.mouse[1]) orelse return error.MissingAnimalControl;
    try expect(std.meta.eql(actual.action, hit.action));
    scene.ui.pressed = actual.action;
    defer scene.ui.pressed = null;
    try expect(try scene.click(keys.SDL_BUTTON_LEFT));
}

fn name(scene: *Scene, h: Handle, text: []const u8) !void {
    try select(scene, h);
    try click(scene, .{ .rename = h });
    try expect(scene.ui.animal.typing);
    @import("../typing.zig").insert(&scene.ui.animal, text);
    try expect(try scene.keyboard(keys.SDLK_RETURN));
    try expect(!scene.ui.animal.typing);
    try t.expectEqualStrings(text, scene.world.population.?.herd.plans[h.index].wild.label());
    try inspect(scene, h);
    try labels.expectText(&scene.mesh, text);
    try click(scene, .{ .follow = h });
    try inspect(scene, h);
}

pub fn checkpoint(scene: *Scene) !void {
    try files.save(scene, .quick, null, "");
    try files.quickLoad(scene);
    try files.quickLoad(scene);
    wild.prepare(scene.world);
}

test "herd UI: name, follow and revisit both parents before and after a death through two whole saves" {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    defer park.world.shutdown();
    const life = try Life.init(false);
    var session = Session{ .source = life.bytes, .world = life.s };
    defer session.deinit();
    const s = &session.world;
    const b = &s.population.?.herd;
    const hatch = @import("../../game/dinosaurs/hatch.zig");
    const mother = try hatch.founder(&s.population.?, s.catalog.?.data(), .{ .species = "edmontosaurus", .x = 64, .z = 7 }, false);
    const father = try hatch.founder(&s.population.?, s.catalog.?.data(), .{ .species = "edmontosaurus", .x = 64, .z = 9 }, true);
    const scene = try open(&tmp, &session);
    defer fixture.close(scene);
    try name(scene, mother, "Hazel");
    try name(scene, father, "Oak");
    b.plans[mother.index].wild.breed_days = b.plans[mother.index].wild.kind.profile().every;
    for (0..hz) |_| try s.step();
    const nest = &b.ecology.nests.items[0];
    try select(scene, mother);
    try expect(button(scene, .{ .open_nests = nest.id }) != null);
    try expect(nest.days >= 2 and nest.days <= 3);
    var when: [32]u8 = undefined;
    try labels.expectText(&scene.mesh, try std.fmt.bufPrint(&when, "hatches in {d:.1} days.", .{nest.days}));
    nest.days = 1 / s.catalog.?.data().settings.day_length;
    try checkpoint(scene);
    try select(scene, father);
    try t.expectEqualStrings("Oak", b.plans[father.index].wild.label());
    try labels.expectText(&scene.mesh, "Male");
    try labels.expectText(&scene.mesh, "Health");
    const dad = b.kernel.dinoRow(father.index);
    try labels.expectText(&scene.mesh, b.plans[father.index].wild.temperament(dad.number).label());
    var facts: [64]u8 = undefined;
    try labels.expectText(&scene.mesh, try std.fmt.bufPrint(&facts, "{d:.0} / {d:.0} d", .{ @floor(dad.age), dad.life }));
    const mass = @import("../../game/dinosaurs/dino_damage.zig").bodyMass(b, father.index);
    try labels.expectText(&scene.mesh, try std.fmt.bufPrint(&facts, "{d:.1} t", .{mass / 1000}));
    for (0..hz) |_| try s.step();
    const young = s.population.?.registry.handle(.dinosaur, 2).?;
    for ([_]Handle{ mother, father }) |parent| {
        try select(scene, young);
        try click(scene, .{ .follow = parent });
        try inspect(scene, parent);
    }
    b.kernel.dinoRow(father.index).age = b.kernel.dinoRow(father.index).life;
    try s.step();
    try checkpoint(scene);
    try select(scene, young);
    try labels.expectText(&scene.mesh, "Mother Hazel");
    try labels.expectText(&scene.mesh, "Father dead");
    try expect(button(scene, .{ .follow = father }) == null);
    try click(scene, .{ .follow = mother });
    try inspect(scene, mother);
    try t.expectEqualStrings("Hazel", b.plans[mother.index].wild.label());
}

fn aim(scene: *Scene, cell: u32, key: u8) !void {
    return aimBeside(scene, cell, .{ 0, 0 }, key);
}

fn aimBeside(scene: *Scene, cell: u32, off: [2]f32, key: u8) !void {
    const m = &park.world.get().map;
    const q = m.cellCenter(cell % 128, cell / 128);
    scene.orbit.target = .{ @as(f32, @floatCast(q.x)) + off[0], @floatCast(q.y), @as(f32, @floatCast(q.z)) + off[1] };
    scene.orbit.distance = 18;
    scene.orbit.topDown();
    scene.ui.mouse = .{ 640, 480 };
    scene.ui.used = 0;
    try expect(try scene.click(key));
}

fn pickNest(scene: *Scene, id: u32, cell: u32) !void {
    // A parent beside the nest can cover part of it, and wins a click there.
    const edge: f32 = 0.7;
    for ([_][2]f32{ .{ 0, 0 }, .{ edge, 0 }, .{ -edge, 0 }, .{ 0, edge }, .{ 0, -edge } }) |off| {
        try aimBeside(scene, cell, off, keys.SDL_BUTTON_LEFT);
        if (scene.ui.panel == .dinosaurs) break;
    }
    try expect(scene.ui.panel == .dinosaurs and scene.ui.animal.list);
    try equal(id, scene.ui.animal.selected);
    try expect(try animal.nests(canvas(scene), scene.world));
}

test "herd UI: pick an actual nest, visit both parents, locate, cancel, retry, move and sell only the other clutch" {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    defer park.world.shutdown();
    var session = try nursery(false);
    defer session.deinit();
    const mother = session.world.population.?.registry.handle(.dinosaur, 0).?;
    const father = session.world.population.?.registry.handle(.dinosaur, 1).?;
    const s = &session.world;
    const scene = try open(&tmp, &session);
    defer fixture.close(scene);
    const b = &s.population.?.herd;
    const nests = &b.ecology.nests;
    try equal(2, nests.items.len);
    const first = nests.items[0];
    const last = nests.items[1];
    const cash = s.economy.?.cash;
    for ([_]Handle{ mother, father }) |parent| {
        try pickNest(scene, first.id, first.cell);
        try click(scene, .{ .follow = parent });
        try inspect(scene, parent);
    }
    try pickNest(scene, first.id, first.cell);
    try click(scene, .{ .locate = first.id });
    const center = park.world.get().map.cellOf(scene.orbit.target[0], scene.orbit.target[2]);
    try equal(first.cell, @as(u32, @intCast(center.z * 128 + center.x)));
    try pickNest(scene, first.id, first.cell);
    try click(scene, .{ .move = .{ .move_nest = first.id } });
    try expect(scene.ui.relocating != null);
    try expect(try scene.keyboard(keys.SDLK_ESCAPE));
    try expect(scene.ui.relocating == null);
    try pickNest(scene, first.id, first.cell);
    try click(scene, .{ .move = .{ .move_nest = first.id } });
    try aim(scene, 9 * 128 + 6, keys.SDL_BUTTON_RIGHT);
    try expect(scene.ui.relocating != null);
    try equal(cash, s.economy.?.cash);
    try equal(first.cell, nests.items[0].cell);
    try aim(scene, 54 * 128 + 55, keys.SDL_BUTTON_RIGHT);
    try expect(scene.ui.relocating == null);
    try equal(cash - 500, s.economy.?.cash);
    try equal(54 * 128 + 55, nests.items[0].cell);
    try pickNest(scene, last.id, last.cell);
    const sale = animal.Action{ .sell = .{ .nest = last.id } };
    try click(scene, sale);
    try expect(try animal.nests(canvas(scene), s));
    try click(scene, .cancel);
    try expect(scene.ui.animal.sale == null);
    try equal(cash - 500, s.economy.?.cash);
    try expect(try animal.nests(canvas(scene), s));
    try click(scene, sale);
    try expect(try animal.nests(canvas(scene), s));
    try click(scene, sale);
    try equal(cash - 500 + 600 * @as(i64, last.count), s.economy.?.cash);
    try equal(1, nests.items.len);
    const gone = park.world.get().map.cellCenter(last.cell % 128, last.cell / 128);
    try expect(animal.pick(s, gone.x, gone.z) == null);
    nests.items[0].days = 0;
    s.time.tick += hz;
    park.world.get().tick = s.time.tick;
    wild.prepare(s);
    b.kernel.buildIndex();
    try @import("../../game/dinosaurs/breeding.zig").advance(s);
    try equal(0, nests.items.len);
    try equal(3 + first.count, @import("../../game/wildlife/stock_birth.zig").census(b).dinosaurs);
}

fn nursery(outside: bool) !Session {
    var life = try Life.init(true);
    errdefer life.deinit();
    _ = try life.founder("edmontosaurus", 41, 42, false);
    _ = try life.founder("edmontosaurus", 46, 45, true);
    _ = try life.founder("edmontosaurus", 44, 44, false);
    if (outside) _ = try life.founder("edmontosaurus", 68, 78, true);
    life.s.progress.mode = .park;
    Life.fence(29, 66);
    life.s.population.?.herd.plans[0].wild.breed_days = life.s.population.?.herd.plans[0].wild.kind.profile().every;
    life.s.population.?.herd.plans[2].wild.breed_days = life.s.population.?.herd.plans[2].wild.kind.profile().every;
    try life.census();
    return .{ .source = life.bytes, .world = life.s };
}

fn hatchery(scene: *Scene, action: @import("development.zig").Action) !void {
    try @import("hatchery.zig").draw(canvas(scene), scene.world);
    for (scene.ui.hits[0..scene.ui.used]) |hit| {
        if (hit.action == .dev and std.meta.eql(hit.action.dev, action)) return press(scene, hit);
    }
    return error.MissingHatcheryControl;
}

test "herd UI: cancel, leave and confirm exhibit, loose and waiting hatchling sales" {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    defer park.world.shutdown();
    var session = try nursery(true);
    defer session.deinit();
    const s = &session.world;
    const scene = try open(&tmp, &session);
    defer fixture.close(scene);
    const mother = s.population.?.registry.handle(.dinosaur, 0).?;
    const hatch = @import("../../game/dinosaurs/hatch.zig");
    const loose = s.population.?.registry.handle(.dinosaur, 3).?;
    const cash = s.economy.?.cash;
    try select(scene, loose);
    try ask(s, "Can I sell #4?", "back in an exhibit");
    try ask(s, "Can I sell #1?", "$600");
    try expect(button(scene, .{ .sell = .{ .animal = loose } }) == null);
    const sell = animal.Action{ .sell = .{ .animal = mother } };
    try select(scene, mother);
    try click(scene, sell);
    try inspect(scene, mother);
    try click(scene, .cancel);
    try expect(scene.ui.animal.sale == null);
    try equal(cash, s.economy.?.cash);
    try inspect(scene, mother);
    try click(scene, sell);
    try expect(try scene.activate(.close));
    try select(scene, mother);
    try expect(scene.ui.animal.sale == null);
    try click(scene, sell);
    try equal(cash, s.economy.?.cash);
    try inspect(scene, mother);
    try click(scene, sell);
    try expect(!s.population.?.registry.contains(mother));
    scene.orbit.track(s);
    try expect(scene.orbit.follow == null);
    try equal(cash + 600, s.economy.?.cash);
    const idx: u8 = @intCast(try hatch.speciesIndex(s.catalog.?.data(), "triceratops"));
    s.buildings.waiting[idx] = 1;
    try expect(try scene.activate(.dinosaurs));
    const sale = @import("development.zig").Action{ .sell = .{ .baby = idx } };
    try hatchery(scene, sale);
    try hatchery(scene, .cancel);
    try equal(1, s.buildings.waiting[idx]);
    try equal(cash + 600, s.economy.?.cash);
    try hatchery(scene, sale);
    try hatchery(scene, sale);
    try equal(0, s.buildings.waiting[idx]);
    try equal(cash + 600 + 1500, s.economy.?.cash);
}

test "herd UI: decline an airlift, cancel a second attempt, decline water and wake under a new enclosure camera" {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    defer park.world.shutdown();
    const operations = @import("../../game/staff/operation_test.zig");
    const stock = try operations.Park.init();
    var session = Session{ .source = stock.input, .world = stock.s };
    defer session.deinit();
    const s = &session.world;
    const scene = try open(&tmp, &session);
    defer fixture.close(scene);
    const h = s.population.?.registry.handle(.dinosaur, 0).?;
    const move = animal.Action{ .move = .{ .move = h } };
    try select(scene, h);
    try expect(button(scene, move) == null);
    try ask(s, "Can I move #1?", "Build a helipad");
    try expect(wild.sedate(s, h));
    try inspect(scene, h);
    try expect(button(scene, move) == null);
    _ = try operations.helipad(s);
    try ask(s, "Can I move #1?", "airlift costs $500");
    const b = &s.population.?.herd;
    const d = b.kernel.dinoRow(h.index);
    const p = &b.plans[h.index];
    const map = &park.world.get().map;
    // Partition the enclosure across the two sites. An animal on the
    // upper side can now be flown to the previously inaccessible side.
    const start = map.cellOf(d.x, d.z);
    try expect(start.z < 46);
    for (49..79) |x| _ = map.setEdge(0, @intCast(46 * 128 + x), park.map.FENCE_HIGH);
    map.settle();
    const destination = map.regionOf(65, 49);
    try expect(map.isExhibit(destination) and destination != map.regionOf(start.x, start.z));
    const cash = s.economy.?.cash;
    try inspect(scene, h);
    try click(scene, move);
    try expect(scene.ui.relocating != null);
    try expect(try scene.keyboard(keys.SDLK_ESCAPE));
    try expect(scene.ui.relocating == null);
    try equal(cash, s.economy.?.cash);
    try select(scene, h);
    try click(scene, move);
    try aim(scene, 44 * 128 + 70, keys.SDL_BUTTON_RIGHT);
    try expect(scene.ui.relocating != null);
    try equal(cash, s.economy.?.cash);
    try aim(scene, 49 * 128 + 65, keys.SDL_BUTTON_RIGHT);
    try expect(scene.ui.relocating == null);
    try equal(cash - 500, s.economy.?.cash);
    try equal(49 * 128 + 65, p.home);
    try expect(!wild.escaped(s, h));
    try equal(park.animals.DS.DS_SLEEP, d.state);
    try select(scene, h);
    try equal(destination, map.regionOf(map.cellOf(scene.orbit.target[0], scene.orbit.target[2]).x, map.cellOf(scene.orbit.target[0], scene.orbit.target[2]).z));
    p.timer = @import("../../integration/clock.zig").TICK;
    for (0..4) |_| try s.step();
    try inspect(scene, h);
    try expect(button(scene, move) == null and d.state != park.animals.DS.DS_SLEEP and !wild.escaped(s, h));
}

fn repaint(s: *const Sim, i: usize, mesh: *Mesh) !void {
    const p = &s.population.?;
    const h = p.registry.handle(.dinosaur, i).?;
    const d = p.herd.kernel.dinoRow(i);
    var ui = hud.Ui{};
    ui.settings.minimap = false;
    const c = hud.Canvas{ .mesh = mesh, .ui = &ui, .width = 1100, .height = 1080 };
    try @import("animal_card.zig").draw(c, s, h, @intFromFloat(d.number));
}

fn ask(s: *const Sim, question: []const u8, text: []const u8) !void {
    const reply = try @import("../../game/advisers/dave.zig").answer(s, .{ .text = question });
    if (std.mem.find(u8, reply.answer.text(), text) != null) return;
    std.debug.print("Expected '{s}' in Dave's reply to '{s}'. Got '{s}'\n", .{ text, question, reply.answer.text() });
    return error.MissingAnimalAdvice;
}

pub fn welfareCard(s: *const Sim, h: Handle, shown: []const []const u8, hidden: []const []const u8, advice: []const u8) !void {
    var mesh = Mesh.init(t.allocator);
    defer mesh.deinit();
    try repaint(s, h.index, &mesh);
    for (shown) |text| try labels.expectText(&mesh, text);
    for (hidden) |text| try expect(!try labels.has(&mesh, text));
    if (advice.len > 0) {
        var buf: [96]u8 = undefined;
        const d = s.population.?.herd.kernel.dinoRow(h.index);
        try ask(s, try std.fmt.bufPrint(&buf, "How is #{d:.0}'s pen?", .{d.number}), advice);
    }
}

/// Repaint after every single changed breeding condition in the simulation
/// test so the label has to be visible, including the reason disappearing.
pub fn breedingCard(s: *const Sim, i: usize, reason: @import("../../game/dinosaurs/ecology.zig").Block) !void {
    var mesh = Mesh.init(t.allocator);
    defer mesh.deinit();
    try repaint(s, i, &mesh);
    const expected: []const u8 = switch (reason) {
        .ready => "Lays her next eggs",
        .sterile => "Spayed. Cannot breed.",
        .immature => "Still too young to breed.",
        .old => "Too old to breed.",
        .outside => "Lays only in an exhibit.",
        .hungry => "Too hungry or thirsty to breed.",
        .thin => "Too thin to breed.",
        .injured => "Too hurt to breed.",
        .comfort => "Too uncomfortable to breed.",
        .subordinate => "Only the leading female",
        .unmated => "No mature male in her group.",
        .neutered => "All mature males in her group",
        .mate_far => "Her mate is too far away.",
        .contested => "A rival is on her ground.",
        .capacity => "No room left on the island.",
        .crowded => "The exhibit needs more room",
        .asleep => "Waiting to settle on open ground.",
        .scouting => "Looking for a safe place to nest.",
        .male => "Male",
    };
    try labels.expectText(&mesh, expected);
    if (reason != .ready) try expect(!try labels.has(&mesh, "Lays her next eggs"));
}

test "herd UI: approach, egg raid and guarding an unattended clutch change the inspector" {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    defer park.world.shutdown();
    const life = try Life.init(true);
    var session = Session{ .source = life.bytes, .world = life.s };
    defer session.deinit();
    const s = &session.world;
    const p = &s.population.?;
    const b = &p.herd;
    const hatch = @import("../../game/dinosaurs/hatch.zig");
    const ai = @import("../../game/dinosaurs/behavior.zig");
    const herd = @import("../../game/dinosaurs/herd.zig");
    const mother = try hatch.founder(p, s.catalog.?.data(), .{ .species = "allosaurus", .x = 14, .z = 51 }, false);
    const father = try hatch.founder(p, s.catalog.?.data(), .{ .species = "allosaurus", .x = 17, .z = 51 }, true);
    const thief = try hatch.founder(p, s.catalog.?.data(), .{ .species = "deinonychus", .x = 51, .z = 51 }, true);
    const target = 51 * 128 + 48;
    try b.ecology.nests.append(park.storage.host.allocator, .{ .id = 1, .cell = target, .species = b.plans[mother.index].wild.species, .count = 3, .days = 1, .band = 1, .mother = 1, .sire = 2, .genes = @splat(.{}) });
    b.ecology.next_nest = 2;
    const raptor = b.kernel.dinoRow(thief.index);
    raptor.hunger = 0.8;
    b.kernel.buildIndex();
    b.begin(s.time.tick, @import("../../integration/clock.zig").TICK);
    var turn = ai.Turn{ .batch = b };
    var raid = ai.Routine.init(&turn, thief.index, b.kernel.dino_region.items[thief.index], s.time.tick);
    try expect(try herd.raid(&raid));
    const scene = try open(&tmp, &session);
    defer fixture.close(scene);
    try select(scene, thief);
    try labels.expectText(&scene.mesh, "Going for a nest's eggs");
    // The parents start outside their 45 m guard radius.
    for (0..6 * hz) |_| {
        try s.step();
        if (ai.state(raptor) == .eat) break;
    }
    const adult = b.kernel.dinoRow(father.index);
    try select(scene, thief);
    try labels.expectText(&scene.mesh, "Raiding a nest");
    adult.x = raptor.x - 8;
    b.kernel.buildIndex();
    b.begin(s.time.tick, @import("../../integration/clock.zig").TICK);
    var guard = ai.Routine.init(&turn, father.index, b.kernel.dino_region.items[father.index], s.time.tick);
    try expect(try herd.live(&guard, @import("../../integration/clock.zig").TICK, true));
    try select(scene, father);
    try labels.expectText(&scene.mesh, "Guarding its nest");
}

test "dead dinosaur carcass opens the 0.3.1 popup with cause of death and meat left" {
    var p = try Life.init(true);
    defer p.deinit();
    const s = &p.s;
    const pop = &s.population.?;
    const b = &pop.herd;
    const hatch = @import("../../game/dinosaurs/hatch.zig");
    const victim = try hatch.founder(pop, s.catalog.?.data(), .{ .species = "edmontosaurus", .x = 60, .z = 42 }, false);
    const killer = try hatch.founder(pop, s.catalog.?.data(), .{ .species = "allosaurus", .x = 62, .z = 42 }, true);
    const d = b.kernel.dinoRow(victim.index);
    d.age = d.life + 1;
    d.flags = @floatFromInt(@as(u32, @intFromFloat(d.flags)) | park.spatial.DEAD);
    d.health = 0;
    d.state = 10;
    b.plans[victim.index].meat_kg = 420;
    const dino_name = "Bramble";
    @memcpy(b.plans[victim.index].wild.name[0..dino_name.len], dino_name);
    b.plans[victim.index].wild.name_len = dino_name.len;
    var mesh = Mesh.init(t.allocator);
    defer mesh.deinit();
    var ui = hud.Ui{};
    var orbit = @import("../../presentation/rendering/camera.zig").Orbit.home(s, 256);
    orbit.follow = victim.index;
    orbit.generation = victim.generation;
    const info = hud.Info{ .tick = 0, .guests = 0, .dinos = 2, .paused = true, .speed = 1, .following = @intFromFloat(d.number) };
    const c = hud.Canvas{ .mesh = &mesh, .ui = &ui, .width = 1600, .height = 900 };
    try animal.draw(c, info, s, orbit);
    try labels.expectText(&mesh, dino_name);
    try labels.expectText(&mesh, "Dead: old age");
    try labels.expectText(&mesh, "Meat left");
    try labels.expectText(&mesh, "About 420 kg of meat left.");
    try expect(!try labels.has(&mesh, "Rename"));
    try expect(!try labels.has(&mesh, "Tranquilize"));

    // Predator kill cause matching the killer's recorded kill position.
    d.age = 1;
    b.plans[killer.index].wild.killed_tick = 10;
    b.plans[killer.index].wild.kill_x = d.x;
    b.plans[killer.index].wild.kill_z = d.z;
    mesh.clear();
    ui.used = 0;
    try animal.draw(c, info, s, orbit);
    try labels.expectText(&mesh, "Dead: killed by");
}

test "herd UI: the walk key takes over the selected dinosaur, hands it back, and walks with nothing selected" {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    defer park.world.shutdown();
    const life = try Life.init(false);
    var session = Session{ .source = life.bytes, .world = life.s };
    defer session.deinit();
    const s = &session.world;
    const played = @import("../../game/player/played_animal.zig");
    const hatch = @import("../../game/dinosaurs/hatch.zig");
    const h = try hatch.founder(&s.population.?, s.catalog.?.data(), .{ .species = "edmontosaurus", .x = 64, .z = 7 }, false);
    const scene = try open(&tmp, &session);
    defer fixture.close(scene);
    try select(scene, h);
    _ = try scene.keyboard(keys.SDLK_TAB);
    try expect(played.isDinosaur(s, h));
    try expect(!s.owner.active());
    _ = try scene.keyboard(keys.SDLK_TAB);
    for (0..4) |_| try s.step();
    try expect(!played.active(s));
    try expect(scene.orbit.follow == null);
    _ = try scene.keyboard(keys.SDLK_TAB);
    try expect(scene.ui.placing_owner);
    try expect(!played.active(s));
}
