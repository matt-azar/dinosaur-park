//! 0.3.1 staff dialogue and story incidents under controlled conditions.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const cast = @import("../player/conversation.zig");
const story = @import("story.zig");
const plot = @import("plot.zig");
const incident = @import("plot_incident.zig");
const giant = @import("moby.zig");
const build = @import("../buildings/construction.zig");
const Sim = @import("../simulation/simulation.zig").Simulation;
const Park = @import("../research/program_test.zig").Park;
const HZ = @import("../../integration/clock.zig").HZ;
const Text = []const u8;

fn load() !void {
    var dir = try std.Io.Dir.cwd().openDir(t.io, "assets/staff", .{});
    defer dir.close(t.io);
    try story.load(t.allocator, t.io, dir);
}

fn has(choices: cast.Choices, node: u16) bool {
    return std.mem.findScalar(u16, choices.items(), node) != null;
}

test "research-story all 572 voice clips, branches and once-only topics match the reference cast" {
    try load();
    defer story.unload();
    var p = try Park.init();
    defer p.deinit();
    const s = &p.sim;
    var digest = std.crypto.hash.sha2.Sha256.init(.{});
    var roles = std.StringHashMap(void).init(t.allocator);
    defer roles.deinit();
    var total: usize = 0;
    var conditioned: usize = 0;
    try t.expectEqual(61, cast.cast().len);
    for (cast.cast(), 0..) |*character, i| {
        const who: u8 = @intCast(i);
        const mem = &s.story.memory;
        const z = character.node("z").?;
        if (!character.loose) try roles.put(character.role, {});
        try t.expectEqual(0, mem.greeting(&s.story, who));
        try t.expect(!has(mem.choices(&s.story, .{ .person = who, .node = 0, .lot = 0 }), z));
        try t.expect(mem.record(who, 0, 1));
        try t.expectEqual(character.node("again").?, mem.greeting(&s.story, who));
        for (character.lines()) |*line| {
            const parent = switch (line.kind) {
                .topic, .last, .more => character.rows[line.parent].key,
                else => "",
            };
            for ([_]Text{ line.id, line.key, line.voice, line.clip, parent, line.ask, line.text, line.when }) |text| {
                digest.update(text);
                digest.update("\x00");
            }
            total += 1;
            const at = cast.Talk{ .person = who, .node = line.parent, .lot = 0 };
            const node = line.index;
            if (line.personal()) {
                try t.expect(has(mem.choices(&s.story, at), node));
                try t.expect(mem.record(who, node, 1));
                try t.expect(!mem.record(who, node, 2));
            } else if (line.when.len != 0) {
                conditioned += 1;
                var arc = story.State{};
                arc.flags = .{ .tooth = true, .sea_done = true, .beaten = true, .rachel = true, .logged = true };
                for ([_]u8{ 1, 2, 3, 4, 5, 6, 7 }) |stage| {
                    arc.stage = stage;
                    arc.moby.mode = if (stage == 4) .rage else .away;
                    if (!mem.permitted(&arc, who, line)) continue;
                    if (line.kind == .more) try t.expect(has(mem.choices(&arc, at), node));
                    try t.expect(mem.record(who, node, 1));
                    try t.expectEqual(std.mem.find(u8, line.when, "once") == null, mem.permitted(&arc, who, line));
                    break;
                } else return error.UnreachableLine;
            }
        }
        const progress = mem.progress(who);
        try t.expectEqual(6, progress[0]);
        try t.expectEqual(progress[0], progress[1]);
        try t.expectEqual(character.node("told").?, mem.greeting(&s.story, who));
    }
    try t.expectEqual(572, total);
    try t.expectEqual(23, conditioned);
    try t.expectEqual(20, roles.count());
    const expected = "707521db5a13b6118760ca67b9ea57fe9e9fb2fc44224712d52976631303f66f";
    try t.expectEqualStrings(expected, &std.fmt.bytesToHex(digest.finalResult(), .lower));
    s.economy.?.day = 2;
    s.time.tick = 7200;
    var saved = std.Io.Writer.Allocating.init(t.allocator);
    defer saved.deinit();
    try s.story.write(&saved.writer);
    const restored = try story.State.restore(t.allocator, saved.written(), s.catalog.?.data(), s.time.tick);
    try t.expectEqualDeep(s.story.memory, restored.memory);
}

fn ask(s: *Sim, key: Text) !void {
    const t0 = s.story.talk orelse return error.NoConversation;
    const id = cast.get(t0.person).?.node(key) orelse return error.MissingLine;
    const clip = try story.apply(s, .{ .reply = id }, 1);
    try t.expectEqualStrings(key, story.current(s).?.key);
    try t.expectEqualStrings(clip, story.current(s).?.clip);
}

fn hear(s: *Sim, who: Text) !void {
    const lot = s.story.memory.job(who) orelse return error.Unassigned;
    s.owner.mode = .room;
    s.owner.lot = lot;
    _ = try story.apply(s, .{ .talk = lot }, 1);
    try t.expectEqualStrings(who, story.current(s).?.id);
}

fn finish(s: *Sim) !void {
    for ([_]Text{ "a", "a1", "b", "b1", "c", "z" }) |key| try ask(s, key);
}

test "research-story displaced staff keep their names, journal entry and surf bonus" {
    try load();
    defer story.unload();
    for ([_]bool{ false, true }) |already_near| {
        var p = try Park.init();
        defer p.deinit();
        const s = &p.sim;
        for (0..3) |_| try p.place("resort");
        const rows = s.buildings.rows.items;
        rows[0].site.x = 64;
        rows[0].site.z = if (already_near) 1 else 64;
        const memory = &s.story.memory;
        memory.settle(s);
        const rupert = cast.index("rupert").?;
        try t.expectEqual(rupert, memory.at(1).?);
        try t.expect(memory.at(2) != null and memory.at(3) == null);
        try hear(s, "lucinda");
        try hear(s, "rupert");
        try finish(s);
        try t.expectEqual(already_near, s.story.flags.sea_done);
        try t.expect(s.story.recorded(if (already_near) .sea else .shore));
        try t.expectEqual(if (already_near) @as(u32, 100) else 0, story.roomBonus(s, 1, 1000));
        const written = s.story.written;
        try hear(s, "rupert");
        try ask(s, "z");
        try t.expectEqual(written, s.story.written);
        const entry = s.story.at(written - 1);
        try t.expectEqual(.employee, entry.kind);
        try t.expectEqualStrings(cast.get(rupert).?.journal, entry.text());
        try t.expectEqual(s.time.tick, entry.tick);
        _ = try story.apply(s, .read, 1);
        try t.expectEqual(0, s.story.unread);
        if (!already_near) {
            rows[0].site.z = 1;
            s.time.tick += HZ;
            try plot.advance(s);
            try t.expect(s.story.recorded(.moved));
            try t.expectEqual(1, s.story.unread);
        }
        try t.expect(s.story.quests.done(.sea));
        try t.expectEqual(100, story.roomBonus(s, 1, 1000));
        try t.expectEqual(0, story.roomBonus(s, 2, 1000));
        _ = try story.apply(s, .leave, 1);
        _ = s.buildings.rows.orderedRemove(0);
        memory.settle(s);
        try t.expectEqual(3, memory.job("rupert").?);
        try t.expectEqual(0, story.roomBonus(s, 2, 1000));
        try t.expectEqual(100, story.roomBonus(s, 3, 1000));
    }
}

pub fn opened() !Park {
    var p = try Park.init();
    errdefer p.deinit();
    const s = &p.sim;
    @memset(s.research.?.r.unlocked, true);
    s.research.?.r.species[1].genome = 1;
    s.research.?.r.species[2].genome = 1;
    s.research.?.r.studied[3] = true;
    s.research.?.r.studied[4] = true;
    try @import("../simulation/command.zig").load(s, @import("content").file("examples/open.json"));
    while (s.time.tick < 1000) try s.step();
    s.visits.stats.credit = 100;
    while (s.time.tick < 1200) try s.step();
    try t.expect(s.buildings.open and s.visits.count() > 0);
    return p;
}

test "research-story day two stranger follows a relocated gate and reveals his name once" {
    try load();
    defer story.unload();
    var p = try opened();
    defer p.deinit();
    const s = &p.sim;
    try t.expect(story.stranger(s) == null);
    s.economy.?.day = 2;
    const initial = story.stranger(s) orelse return error.NoStranger;
    s.owner.mode = .foot;
    s.owner.x = initial[0] + 3;
    s.owner.z = initial[1];
    try t.expectError(error.OutOfReach, story.apply(s, .{ .talk = 0 }, 1));
    s.owner.x = initial[0];
    _ = try story.apply(s, .{ .talk = 0 }, 1);
    try t.expectEqualStrings("A ragged stranger", story.speaker(s, 0).?);
    try finish(s);
    try t.expectEqualStrings(cast.get(cast.index("elijah").?).?.name, story.speaker(s, 0).?);
    try t.expect(s.story.quests.has(.noises));
    const grid = &park.world.get().map;
    grid.gate[0] = @intCast(grid.index(40, 68));
    const moved = story.stranger(s) orelse return error.NoStranger;
    try t.expect(!std.meta.eql(initial, moved));
    try t.expect(!story.nearStranger(s));
    s.story.stage = 2;
    try t.expect(story.stranger(s) == null);
}

test "research-story night risk, protected last animal and a three-section fence loss" {
    var p = try opened();
    defer p.deinit();
    const s = &p.sim;
    s.story.stage = 1;
    try t.expectEqual(0, incident.chance(&s.story));
    s.story.flags.warned = true;
    for ([_]f64{ 0.33, 0.44, 0.55, 0.66, 0.77, 0.80 }, 0..) |expanded, i| {
        s.story.incidents = @intCast(i);
        s.story.grew = false;
        try t.expectApproxEqAbs(expanded * 0.5, incident.chance(&s.story), 1e-9);
        s.story.grew = true;
        try t.expectApproxEqAbs(expanded, incident.chance(&s.story), 1e-9);
    }
    var rng = park.world.get().random(0, 0x6e69676874);
    try t.expect(!try incident.vanish(s, &rng));
    const hatch = @import("../dinosaurs/hatch.zig");
    for ([_]u16{ 54, 60, 71 }) |x| _ = try hatch.spawn(&s.population.?, s.catalog.?.data(), .{ .species = "edmontosaurus", .x = x, .z = 39 });
    for (0..3) |i| {
        s.story.incidents = @intCast(i);
        try t.expect(try incident.vanish(s, &rng));
        var note: [512]u8 = undefined;
        const line = try s.story.caption(s.story.written - 1, &note);
        try t.expect(std.mem.find(u8, line, "Edmontosaurus #") != null);
    }
    try t.expect(!try incident.vanish(s, &rng));
    s.story.incidents = 3;
    const before = incident.countFences();
    try t.expect(try incident.flatten(s, &rng));
    try t.expectEqual(before - 3, incident.countFences());
    const page = s.story.at(s.story.written - 1);
    try t.expect(page.kind == .fence and page.subject == 3);
    try s.ops.fences.refresh(s);
    try t.expectEqual(3, s.ops.fences.gaps.items.len);
    const ops = @import("../staff/operations.zig");
    var orders: [3]u32 = undefined;
    for (s.ops.fences.gaps.items, &orders) |edge, *id| {
        id.* = try ops.request(s, .{ .task = .mend, .lot = edge });
    }
    for (orders) |id| {
        const order = s.ops.request(id).?;
        try t.expectEqual(.mend, order.work.task);
        try t.expect(@import("../staff/operation_fence.zig").needed(s, order.work.lot));
    }
}

fn drawGiant(s: *const Sim) !void {
    const hud = @import("../../ui/hud/hud.zig");
    const display = @import("../../presentation/story.zig");
    var ui = hud.Ui{};
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    try display.encounter(.{ .ui = &ui, .mesh = &mesh, .width = 900, .height = 580 }, s);
    try t.expectEqual(s.story.moby.active(), mesh.vertices.items.len > 0);
}

test "research-story unscripted Moby trampling, fear and damage survive a mid-visit save" {
    const damage = @import("moby_damage.zig");
    var p = try opened();
    defer p.deinit();
    const s = &p.sim;
    try t.expect(try giant.summon(s, 0));
    const m = &s.story.moby;
    try t.expect(m.active() and m.goal.distance(m) > 0 and m.goal.kind != .home);
    try t.expectEqual(1, s.story.gun.roars);
    try t.expectEqual(.incoming, s.story.gun.cue);
    try t.expect(s.story.recorded(.giant));
    try drawGiant(s);
    // Place controlled contacts on the same step to check each effect,
    // without relying on a random walk to hit each possible target.
    const party = &s.visits.parties.items[0];
    const guest = party.members[0];
    const row = guest.row(&s.visitors);
    m.x = row[park.guests.SX];
    m.z = row[park.guests.SZ];
    try t.expect(@import("../visitors/visitor_outings.zig").notice(s, party));
    try t.expect(s.visits.feedback.note(guest.handle.index).fear > 0);
    try damage.trample(s, false);
    try t.expect(m.guests > 0);
    const grid = &park.world.get().map;
    for (s.buildings.rows.items) |lot| {
        if (!lot.canBreak(s.catalog.?.data())) continue;
        const point = grid.cellCenter(lot.site.x, lot.site.z);
        m.x = point.x;
        m.z = point.z;
        try damage.trample(s, false);
        try t.expect(s.buildings.get(lot.id).?.broken);
        break;
    } else return error.NoDamageableShop;
    const before = incident.countFences();
    const at = grid.cellCenter(60, 30);
    m.x = at.x;
    m.z = at.z;
    try damage.trample(s, true);
    try t.expect(m.fences > 0 and incident.countFences() < before);
    const d = s.population.?.herd.kernel.dinoRow(0);
    m.x = d.x;
    m.z = d.z;
    try damage.trample(s, false);
    try t.expect(d.has(park.spatial.DEAD));
    try t.expectEqual(1, m.dinosaurs);
    const damaged = m.*;
    try p.restart();
    try t.expectEqualDeep(damaged, m.*);
    try t.expect(m.buildings > 0 and m.guests > 0 and m.dinosaurs == 1);
    // Visit time expires. Let him walk home, including any further damage.
    m.arrived = true;
    m.stay = 1;
    try s.step();
    try t.expectEqual(.leaving, m.mode);
    try t.expectEqual(.retreat, s.story.gun.cue);
    for (0..1800) |_| {
        if (!m.active()) break;
        try s.step();
    }
    try t.expect(!m.active());
    try t.expectEqual(.gone, s.story.gun.cue);
    try t.expect(!m.scares(m.x, m.z));
    try drawGiant(s);
    try p.restart();
    try t.expect(!m.active() and m.visits == 1);
}

fn backHome(s: *Sim) !void {
    const m = &s.story.moby;
    try t.expectEqual(.leaving, m.mode);
    m.x = m.home_x;
    m.z = m.home_z;
    try giant.advance(s);
    try t.expect(!m.active());
}

test "research-story Moby health floors, final charge or escape, HQ reconstruction and later gates" {
    const route = @import("moby_route.zig");
    try load();
    defer story.unload();
    for ([_]bool{ false, true }) |beaten| {
        var p = try opened();
        defer p.deinit();
        const s = &p.sim;
        const m = &s.story.moby;
        const flags = &s.story.flags;
        s.story.stage = 3;
        try plot.decide(s, .chase);
        for (1..4) |i| {
            s.story.chase_day = @intCast(i);
            try t.expect(try giant.summon(s, @intCast(i)));
            try t.expectEqual(@as(f64, @floatFromInt((4 - i) * 4000)), m.health);
            try t.expectEqual(@as(f64, @floatFromInt((3 - i) * 4000)), m.floor());
            try drawGiant(s);
            if (i == 2) {
                try t.expect(!giant.hit(s, 2001));
                try t.expect(m.limping and s.story.gun.cue == .slowing);
                try t.expect(m.progress() > 0.5 and m.progress() < 0.51);
            }
            if (i < 3) {
                try t.expect(!giant.hit(s, 20000));
                try t.expectEqual(m.floor(), m.health);
                try t.expectEqual(.harmed, s.story.gun.cue);
                try backHome(s);
                if (i == 1) {
                    try t.expect(story.shut(s) and !s.buildings.open);
                    try t.expectError(error.ClosedForInvestigation, build.setOpen(s, true));
                    try plot.decide(s, .chase);
                    try t.expect(flags.gave_up);
                }
                continue;
            }
            try t.expect(m.limping and m.goal.kind == .hq);
            if (beaten) {
                try t.expect(!giant.hit(s, 4000));
                try t.expect(m.mode == .final and !m.limping);
                try t.expectEqual(.beaten, s.story.gun.cue);
                try drawGiant(s);
                try t.expect(!giant.hit(s, 42));
                m.x = m.goal.x;
                m.z = m.goal.z;
                try giant.advance(s);
                try t.expect(m.wrecked_hq and route.headquarters(s) == null);
                try t.expect(s.story.recorded(.hq));
            } else {
                m.arrived = true;
                m.stay = 1;
                m.x = m.goal.x;
                m.z = m.goal.z;
                try giant.advance(s);
            }
            try backHome(s);
        }
        try t.expectEqual(beaten, flags.beaten);
        try t.expectEqual(!beaten, flags.escaped);
        try t.expectEqual(5, s.story.stage);
        try t.expectEqual(!beaten, s.buildings.open);
        for ([_]Text{ "rupert", "silas", "starbuck", "horatio" }, [_]Text{ "g3", "g1", "g4", "g1" }) |id, expected| {
            const person = cast.index(id).?;
            const farewell = cast.get(person).?.node(expected).?;
            const memory = &s.story.memory;
            try t.expectEqual(beaten, farewell == memory.greeting(&s.story, person));
            if (beaten) {
                try clue(s, id, expected);
                try t.expect(memory.greeting(&s.story, person) != farewell);
            }
        }
        if (beaten) {
            try t.expect(s.story.recorded(.rebuilding));
            _ = try build.build(s, .{ .type = "park_hq", .x = 54, .z = 9 });
            for (0..200) |_| try s.step();
            try t.expect(s.story.recorded(.reopen));
        } else {
            try t.expect(route.headquarters(s) != null and s.story.recorded(.last));
        }
        try t.expect(s.buildings.open and !story.shut(s));
        const day = @import("../economy/economy.zig").dayTicks(s.catalog.?.data());
        for (1..4) |i| {
            s.time.tick = i * day;
            try plot.advance(s);
            try t.expect(!m.active() and m.visits == 3 and s.story.flags.epilogue);
        }
    }
}

fn clue(s: *Sim, id: Text, key: Text) !void {
    const person = cast.index(id) orelse return error.MissingCast;
    const character = cast.get(person).?;
    const node = character.node(key) orelse return error.MissingLine;
    const first = s.story.memory.record(person, node, 1);
    try plot.heard(s, character.rows[node], person, first);
}

test "research-story witness order, repeated clue pages and tooth pickup on foot" {
    try load();
    defer story.unload();
    for ([_]bool{ true, false }) |early| {
        var p = try Park.init();
        defer p.deinit();
        const s = &p.sim;
        const st = &s.story;
        const a: Text = if (early) "horatio" else "silas";
        const b: Text = if (early) "silas" else "horatio";
        try t.expectEqual(0, st.quests.items().len);
        if (early) {
            try clue(s, a, "z");
            try clue(s, b, "z");
        } else {
            try clue(s, "elijah", "z");
            try clue(s, "rupert", "a1");
        }
        const where = story.tooth(s) orelse return error.MissingTooth;
        try t.expectEqualSlices(story.Quest, &.{.noises}, st.quests.items());
        try t.expect(!st.quests.done(.seen));
        try t.expectError(error.OutOfReach, story.apply(s, .tooth, 1));
        s.owner = .{ .mode = .foot, .x = where[0], .z = where[1] };
        _ = try story.apply(s, .tooth, 2);
        try t.expectError(error.OutOfReach, story.apply(s, .tooth, 3));
        try t.expect(story.tooth(s) == null and st.quests.done(.noises));
        try t.expectEqualSlices(story.Quest, &.{ .noises, .read, .seen }, st.quests.items());
        try t.expectEqual(early, st.quests.done(.seen));
        if (!early) {
            try clue(s, a, "z");
            try t.expect(!st.quests.done(.seen));
            try clue(s, b, "z");
        } else {
            try clue(s, "rupert", "a1");
            try clue(s, "elijah", "z");
        }
        try clue(s, "jericho", "z");
        try t.expect(st.quests.done(.seen) and st.recorded(.seen) and st.recorded(.water));
        const count = st.written;
        try clue(s, "rupert", "a1");
        for ([_]Text{ "elijah", "jericho", "horatio", "silas" }) |name| try clue(s, name, "z");
        try t.expectEqual(count, st.written);
        try clue(s, "ansel", "m1");
        try t.expect(st.quests.done(.read) and st.recorded(.tooth_read));
        try t.expect(!st.flags.warned);
        try clue(s, "starbuck", "m4");
        try t.expect(st.flags.warned and st.quests.has(.nights));
    }
}

test "research-story the third real overnight loss opens the log once and leaves no carcass" {
    var p = try opened();
    defer p.deinit();
    const s = &p.sim;
    const st = &s.story;
    const hatch = @import("../dinosaurs/hatch.zig");
    for ([_]u16{ 54, 60, 71 }) |x| _ = try hatch.spawn(&s.population.?, s.catalog.?.data(), .{ .species = "edmontosaurus", .x = x, .z = 39 });
    st.stage = 1;
    st.grew = true;
    st.quests.add(.nights);
    const world = park.world.get();
    const before = s.population.?.registry.count(.dinosaur);
    for (0..32) |_| {
        world.tick += 1;
        try incident.roll(s);
    }
    try t.expectEqual(0, st.incidents);
    st.flags.warned = true;
    s.events.clear();
    for (0..1024) |_| {
        world.tick += 1;
        // Pick an eligible night on the same stream, leaving the actual
        // resident selection and incident sequencing to the live code.
        var rng = world.random(0, 0x6e69676874);
        if (rng.float() >= incident.chance(st) or rng.float() >= 0.5) continue;
        try incident.roll(s);
        try t.expectEqual(st.incidents >= 3, st.quests.has(.log));
        if (st.incidents == 3) break;
    }
    try t.expectEqual(3, st.incidents);
    try t.expectEqual(2, st.stage);
    try t.expect(st.quests.done(.nights) and st.quests.has(.log) and st.recorded(.closer));
    try t.expectEqual(before - 3, s.population.?.registry.count(.dinosaur));
    var removed: u8 = 0;
    while (s.events.pop()) |event| if (event.kind == .removed) {
        try t.expectEqualStrings("gone_in_the_night", event.detail);
        try t.expect(!s.population.?.registry.contains(event.subject.?));
        removed += 1;
    };
    try t.expectEqual(3, removed);
}

test "research-story exactly a quarter suffices for a pact and every deliberate obstruction can be repaired" {
    const line = @import("plot_line.zig");
    const records = @import("../buildings/building_records.zig");
    var p = try Park.init();
    defer p.deinit();
    const s = &p.sim;
    const data = s.catalog.?.data();
    const map = &park.world.get().map;
    // A flat island eliminates differences due to inaccessible shoreline
    // while testing 31/128, 32/128 and 33/128 of the traversable area.
    const n = 128;
    const empty: [n * n]u8 = @splat(0);
    const deck: [n * n]f32 = @splat(0);
    const top: [(n + 1) * (n + 1)]f32 = @splat(40);
    var heights = park.storage.host.PackedFloat32Array.fromSlice(&top);
    defer heights.deinit();
    try t.expect(map.setHeights(&heights, n, 2));
    try t.expect(map.setCells(n, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
    _ = try s.buildings.add(t.allocator, data, try records.typeIndex(data, "park_hq"), .{ .x = 60, .z = 78 }, 0);
    const feeder = try s.buildings.add(t.allocator, data, try records.typeIndex(data, "carnivore_feeder"), .{ .x = 60, .z = 20 }, 0);
    s.time.tick = 3000;
    // Three cells of headquarters and one feeder keep the quarter exact.
    for ([_]i64{ n * 78 + 60, n * 78 + 61, n * 78 + 62, n * 20 + 60 }) |i| {
        try t.expect(map.setCell(i, park.map.BUILT, 0, 0, 0, false));
    }
    map.settle();
    var update = try @import("../buildings/building_feed.zig").Update.prepare(map, &s.population.?.herd, data, s.buildings.rows.items[0..0], s.buildings.rows.items, s.time.tick);
    defer update.deinit();
    update.install(&s.population.?.herd);
    s.story.stage = 3;
    s.story.quests.add(.choice);
    try plot.decide(s, .peace);
    for ([_]i64{ 31, 33, 32 }) |z| {
        for (0..n) |x| try t.expect(map.setEdge(0, n * z + @as(i64, @intCast(x)), park.map.FENCE_BASIC));
        const status = line.status(s);
        try t.expectEqual(z >= 32, status.split);
        try t.expectEqual(z >= 32, status.fed());
        if (z >= 32) try t.expectEqual(n * z - 1, status.size);
        if (z != 32) for (0..n) |x| {
            try t.expect(map.setEdge(0, n * z + @as(i64, @intCast(x)), park.map.FENCE_NONE));
        };
    }
    try line.observe(s);
    try t.expectEqual(6, s.story.stage);
    try t.expect(s.story.quests.done(.line));
    const gap = n * 32 + 3;
    try t.expect(map.setEdge(0, gap, park.map.FENCE_NONE));
    try line.observe(s);
    try t.expect(s.story.flags.breach and !s.story.flags.line_down);
    try t.expectEqual(.opened, line.breach(s).cause);
    try t.expect(map.setEdge(0, gap, park.map.FENCE_BASIC));
    try line.observe(s);
    try t.expect(!s.story.flags.breach);
    const path = n * 11 + 10;
    map.gate[0] = path;
    try t.expect(map.setCell(path, park.map.PATH, 0, 0, 0, false));
    try line.observe(s);
    try t.expect(s.story.flags.breach);
    try t.expectEqual(.path, line.breach(s).cause);
    try t.expectEqual(path, line.breach(s).cell);
    map.gate[0] = -1;
    try t.expect(map.setCell(path, 0, 0, 0, 0, false));
    try line.observe(s);
    try t.expect(!s.story.flags.breach);
    try t.expect(map.setCell(n * 18 + 16, park.map.BUILT, 0, 0, 0, false));
    const shop = try s.buildings.add(t.allocator, data, try records.typeIndex(data, "food_stand"), .{ .x = 16, .z = 18 }, 0);
    try line.observe(s);
    try t.expect(s.story.flags.breach);
    try t.expectEqual(.building, line.breach(s).cause);
    try t.expectEqual(shop, line.breach(s).lot);
    _ = s.buildings.rows.pop();
    try t.expect(map.setCell(n * 18 + 16, 0, 0, 0, 0, false));
    try line.observe(s);
    try t.expect(!s.story.flags.breach);
    var row = park.animals.defaultDino();
    const point = map.cellCenter(23, 18);
    row.x = point.x;
    row.z = point.z;
    _ = try s.population.?.hatch(row, .{});
    try line.observe(s);
    try t.expect(s.story.flags.breach);
    try t.expectEqual(.animal, line.breach(s).cause);
    try t.expectEqual(n * 18 + 23, line.breach(s).cell);
    s.population.?.herd.kernel.dinoRow(0).z = map.cellCenter(23, 80).z;
    try line.observe(s);
    try t.expect(!s.story.flags.breach);
    const index = s.buildings.index(feeder).?;
    s.buildings.rows.items[index].feeding = false;
    build.refreshStock(s);
    try line.observe(s);
    try t.expect(s.story.flags.breach);
    try t.expectEqual(.switched_off, line.breach(s).cause);
    s.buildings.rows.items[index].feeding = true;
    build.refreshStock(s);
    try line.observe(s);
    try t.expect(!s.story.flags.breach and s.story.stage == 6);
}

test "research-story Moby roars on arrival and prioritizes the nearest edge of an unopened rex pen" {
    const route = @import("moby_route.zig");
    var p = try opened();
    defer p.deinit();
    const s = &p.sim;
    const rex = try @import("../dinosaurs/hatch.zig").spawn(&s.population.?, s.catalog.?.data(), .{ .species = "tyrannosaurus", .x = 54, .z = 39 });
    const region = @import("../visitors/exhibits.zig").regionOf(&s.population.?.herd, rex.index);
    try t.expect(region >= 0);
    try t.expect(try giant.summon(s, 0));
    const m = &s.story.moby;
    try t.expectEqual(1, s.story.gun.roars);
    try t.expectEqual(.pen, m.goal.kind);
    try t.expectEqual(region, m.goal.pen);
    var border = incident.Border{ .region = region };
    var count: usize = 0;
    while (border.next()) |edge| {
        const pos = incident.point(edge);
        try t.expect(m.goal.distance(m) <= ((pos[0] - m.x) * (pos[0] - m.x) + (pos[1] - m.z) * (pos[1] - m.z)) + 1e-8);
        count += 1;
    }
    try t.expect(count > 1);
    m.opened[0] = region;
    m.freed = 1;
    route.pick(s);
    try t.expect(m.goal.kind != .pen);
}
