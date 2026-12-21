//! What a played animal knows of its family, its herd, other animals,
//! carcasses and nests, checked in parks and reserves.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const sp = park.spatial;
const Scene = @import("../dinosaurs/life_test.zig").Scene;
const Handle = @import("../simulation/entities.zig").Handle;
const Simulation = @import("../simulation/simulation.zig").Simulation;
const played = @import("played_animal.zig");
const sense = @import("played_sense.zig");
const control = @import("../dinosaurs/animal_control.zig");
const stock = @import("../wildlife/stock_birth.zig");
const wild = @import("../wildlife/wildlife.zig");
const ahead = std.math.pi / 2.0;

fn has(c: *const sense.Card, line: []const u8) bool {
    for (c.notes()) |n| if (std.mem.eql(u8, n, line)) return true;
    return false;
}

/// Stand `h` alone in front of the played animal and read it.
fn meet(s: *Simulation, me: Handle, h: Handle) !sense.Card {
    const k = s.population.?.herd.kernel;
    const m = k.dinoRow(me.index);
    const d = k.dinoRow(h.index);
    const x = d.x;
    const z = d.z;
    defer {
        d.x = x;
        d.z = z;
    }
    d.x = m.x + 3;
    d.z = m.z;
    k.buildIndex();
    played.inputOf(s).yaw = ahead;
    try t.expectEqualDeep(@as(?sense.Target, .{ .dinosaur = h }), sense.focus(s));
    // Nothing it is not looking at.
    played.inputOf(s).yaw = ahead + std.math.pi;
    if (sense.prey(s) == null) try t.expect(sense.focus(s) == null);
    played.inputOf(s).yaw = ahead;
    return sense.read(s, .{ .dinosaur = h }).?;
}

test "played sense: a Triceratops knows its family, its herd and a hunter, in a park and a reserve" {
    for ([_]bool{ false, true }) |reserve| {
        errdefer std.debug.print("reserve {}\n", .{reserve});
        var p = try Scene.init(true);
        defer p.deinit();
        const s = &p.s;
        const b = &s.population.?.herd;
        const me = try p.founder("triceratops", 60, 60, true);
        const mother = try p.founder("triceratops", 70, 60, false);
        const father = try p.founder("triceratops", 70, 66, true);
        const sister = try p.founder("triceratops", 70, 72, false);
        const other = try p.founder("triceratops", 60, 72, false);
        const rex = try p.founder("tyrannosaurus", 50, 50, false);
        try p.census();
        if (!reserve) {
            s.progress.mode = .sandbox;
            wild.prepare(s);
        }
        const k = b.kernel;
        const n = struct {
            fn of(q: anytype, h: Handle) u32 {
                return @intFromFloat(q.dinoRow(h.index).number);
            }
        }.of;
        const mine = &b.plans[me.index].wild;
        mine.mother = n(k, mother);
        mine.sire = n(k, father);
        b.plans[sister.index].wild.mother = n(k, mother);
        for ([_]Handle{ me, mother, father, sister, other }) |h| b.plans[h.index].wild.band = 7;
        for ([_]Handle{ me, mother, father, sister, other }) |h| b.plans[h.index].wild.leader = n(k, other);
        try s.submit(.{ .animal = .{ .take = .{ .dinosaur = me } } });

        const mom = try meet(s, me, mother);
        try t.expectEqualStrings("Your mother", mom.title);
        try t.expectEqualStrings("Adult female Triceratops", mom.kind());
        try t.expectEqualStrings("Your father", (try meet(s, me, father)).title);
        try t.expectEqualStrings("Your sister", (try meet(s, me, sister)).title);
        try t.expectEqualStrings("The leader of your herd", (try meet(s, me, other)).title);
        const hunter = try meet(s, me, rex);
        try t.expectEqualStrings("A hunter. Keep away", hunter.title);
        try t.expectEqual(sense.Tone.danger, hunter.tone);

        // A calf of his, then its mother is his mate.
        const calf = &b.plans[sister.index].wild;
        calf.mother = n(k, other);
        calf.sire = n(k, me);
        try t.expectEqualStrings("Your daughter", (try meet(s, me, sister)).title);
        try t.expectEqualStrings("Your mate", (try meet(s, me, other)).title);

        // What shows: a wound and sleep. A carcass keeps who it was.
        k.dinoRow(mother.index).health = 0.2;
        k.dinoRow(mother.index).state = park.animals.DS.DS_SLEEP;
        const hurt = try meet(s, me, mother);
        try t.expect(has(&hurt, "Badly hurt") and has(&hurt, "Asleep"));
        try t.expect(@import("../dinosaurs/dino_damage.zig").hurt(b, mother.index, 1e9, null));
        const body = try meet(s, me, mother);
        try t.expectEqualStrings("Your mother", body.title);
        try t.expectEqualStrings("Dead female Triceratops", body.kind());

        if (reserve) {
            // Another band's bull is a rival, and nobody's father.
            b.plans[father.index].wild.band = 9;
            try t.expectEqualStrings("A rival male", (try meet(s, me, father)).title);
        }
    }
}

test "played sense: a T. rex sizes up prey, knows its own nest and a goat knows its mother" {
    var p = try Scene.init(true);
    defer p.deinit();
    const s = &p.s;
    const b = &s.population.?.herd;
    const rex = try p.founder("tyrannosaurus", 60, 60, false);
    const small = try p.founder("thescelosaurus", 70, 60, false);
    const nanny = try stock.grown(b, sp.GOAT, 80, 60);
    const kid = try stock.grown(b, sp.GOAT, 80, 66);
    try p.census();
    const k = b.kernel;
    const d = k.dinoRow(rex.index);
    try s.submit(.{ .animal = .{ .take = .{ .dinosaur = rex } } });
    try t.expectEqualStrings("Prey", (try meet(s, rex, small)).title);

    const m = &park.world.get().map;
    const c = m.cellOf(d.x, d.z);
    const eggs: @import("../dinosaurs/ecology.zig").Nest = .{ .id = 5, .cell = @intCast(m.index(c.x, c.z)), .species = b.plans[rex.index].wild.species, .count = 3, .days = 0.5, .band = 1, .mother = @intFromFloat(d.number), .sire = 0, .genes = .{ .{}, .{} } };
    try b.ecology.nests.append(park.storage.host.allocator, eggs);
    k.buildIndex();
    const target = sense.focus(s).?;
    try t.expectEqualDeep(sense.Target{ .egg = 5 }, target);
    const nest = sense.read(s, target).?;
    try t.expectEqualStrings("Your eggs", nest.title);
    try t.expectEqualStrings("3 Tyrannosaurus eggs", nest.kind());
    try t.expect(has(&nest, "They will hatch soon"));

    const her = control.stockRow(s, nanny).?;
    const young = control.stockAt(s, kid).?;
    young.growth = 0.4;
    young.mother = @floatFromInt(her);
    young.x = k.stockRow(her).x - 1;
    young.z = k.stockRow(her).z;
    try s.submit(.{ .animal = .{ .take = .{ .stock = kid } } });
    k.buildIndex();
    played.inputOf(s).yaw = ahead;
    const seen = sense.focus(s).?;
    try t.expectEqualDeep(sense.Target{ .stock = nanny }, seen);
    try t.expectEqualStrings("Your mother", sense.read(s, seen).?.title);
    // Every line stays short and free of semicolons.
    for (sense.read(s, seen).?.notes()) |line| try t.expect(line.len < 40 and std.mem.indexOfScalar(u8, line, ';') == null);
}
