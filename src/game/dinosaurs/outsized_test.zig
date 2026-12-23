//! A hungry large carnivore hunts a smaller one, and the smaller one keeps
//! away from it, on a flat known field.
const std = @import("std");
const t = std.testing;
const expect = t.expect;
const equal = t.expectEqual;
const park = @import("park");
const an = park.animals;
const ai = @import("behavior.zig");
const herd = @import("herd.zig");
const outsized = @import("outsized.zig");
const select = @import("hunting_select.zig");
const Batch = @import("dinos.zig").DinoBatch;
const Scene = @import("life_test.zig").Scene;
const clock = @import("../../integration/clock.zig");

const Pair = struct {
    p: Scene,
    big: usize,
    small: usize,

    fn init(big: []const u8, small: []const u8) !Pair {
        var p = try Scene.init(true);
        errdefer p.deinit();
        const a = (try p.founder(big, 40, 40, true)).index;
        const c = (try p.founder(small, 40, 45, true)).index;
        try p.census();
        const b = &p.s.population.?.herd;
        b.kernel.env.wind = .{};
        b.kernel.env.dark = false;
        return .{ .p = p, .big = a, .small = c };
    }

    fn batch(self: *Pair) *Batch {
        return &self.p.s.population.?.herd;
    }

    /// The big one's meal of choice, `hunger` hungry.
    fn meal(self: *Pair, hunger: f64) ?usize {
        const b = self.batch();
        const d = b.kernel.dinoRow(self.big);
        d.hunger = hunger;
        d.thirst = 0;
        b.kernel.buildIndex();
        const prey = select.pick(b, d, &b.plans[self.big], b.kernel.dino_region.items[self.big]) orelse return null;
        return prey.row;
    }

    /// What the small one does about the big one `gap` m ahead of it.
    fn meet(self: *Pair, gap: f64, doing: ai.State) !ai.State {
        const b = self.batch();
        const d = b.kernel.dinoRow(self.small);
        const f = b.kernel.dinoRow(self.big);
        d.hunger = 0.2;
        d.thirst = 0.2;
        d.heading = 0;
        b.plans[self.small].refused = @splat(-1);
        ai.pause(&b.plans[self.small], d, .idle, 0);
        ai.pause(&b.plans[self.big], f, doing, 60);
        if (doing == .hunt) f.skip = @floatFromInt(self.small);
        f.x = d.x;
        f.z = d.z + gap;
        return self.look();
    }

    fn look(self: *Pair) !ai.State {
        const b = self.batch();
        b.kernel.buildIndex();
        var turn = ai.Turn{ .batch = b };
        var r = ai.Routine.init(&turn, self.small, b.kernel.dino_region.items[self.small], park.world.get().tick);
        _ = try herd.live(&r, clock.TICK, true);
        return ai.state(r.d);
    }
};

test "outsized: a hungry Tyrannosaurus hunts a Deinonychus, and an Allosaurus only when it starves" {
    for ([_]bool{ true, false }) |reserve| {
        var w = try Pair.init("tyrannosaurus", "deinonychus");
        defer w.p.deinit();
        const b = w.batch();
        b.kernel.env.reserve = reserve;
        try expect(w.meal(0.7) == null);
        try equal(w.small, w.meal(0.8).?);
        // It never works the other way round.
        std.mem.swap(usize, &w.big, &w.small);
        try expect(w.meal(0.95) == null);
    }
    var w = try Pair.init("tyrannosaurus", "allosaurus");
    defer w.p.deinit();
    try expect(w.meal(0.7) == null);
    try equal(w.small, w.meal(0.9).?);
}

test "outsized: a Deinonychus too fast to run down is left alone unless it is near, asleep or hurt" {
    var w = try Pair.init("tyrannosaurus", "deinonychus");
    defer w.p.deinit();
    const b = w.batch();
    const d = b.kernel.dinoRow(w.small);
    try equal(w.small, w.meal(0.9).?);
    d.z = b.kernel.dinoRow(w.big).z + 65;
    try expect(w.meal(0.9) == null);
    d.health = 0.4;
    try equal(w.small, w.meal(0.9).?);
    d.health = 1;
    for ([_]ai.State{ .sleep, .doze }) |rest| {
        ai.pause(&b.plans[w.small], d, rest, 60);
        try equal(w.small, w.meal(0.9).?);
    }
}

test "outsized: a parched Deinonychus drinks beside a Tyrannosaurus, and one creeping after others is given room" {
    var w = try Pair.init("tyrannosaurus", "deinonychus");
    defer w.p.deinit();
    const b = w.batch();
    const d = b.kernel.dinoRow(w.small);
    _ = try w.meet(14, .doze);
    ai.pause(&b.plans[w.small], d, .drink, 60);
    d.thirst = 0.62;
    b.kernel.dinoRow(w.big).z = d.z + 6;
    try equal(.wander, try w.look());
    ai.pause(&b.plans[w.small], d, .drink, 60);
    d.thirst = 0.9;
    try equal(.drink, try w.look());

    _ = try w.meet(45, .hunt);
    const f = b.kernel.dinoRow(w.big);
    f.skip = -1;
    f.flags = @floatFromInt(@as(u32, @intFromFloat(f.flags)) | park.spatial.STALKING);
    ai.pause(&b.plans[w.small], d, .idle, 0);
    d.thirst = 0.2;
    f.z = d.z + 7;
    try equal(.flee, try w.look());
}

test "outsized: a Quetzalcoatlus takes off from a Tyrannosaurus after it, and the hunt ends" {
    var w = try Pair.init("tyrannosaurus", "quetzalcoatlus");
    defer w.p.deinit();
    const b = w.batch();
    try equal(.idle, try w.meet(18, .idle));
    try equal(.wander, try w.meet(12, .idle));
    _ = try w.meet(18, .hunt);
    try expect(b.plans[w.small].wild.airborne);
    const row = b.kernel.dinoRow(w.big);
    try expect(@import("hunting.zig").current(b, row, b.kernel.dino_region.items[w.big]) == null);
    // It stays up until it is well away.
    const d = b.kernel.dinoRow(w.small);
    const x = d.x;
    const z = d.z;
    var ticks: usize = 0;
    while (b.plans[w.small].wild.airborne and ticks < 600) : (ticks += 1) try w.p.s.step();
    try expect(ticks > 60 and ticks < 600);
    try expect(an.hyp(d.x - x, d.z - z) > 20);
}

test "outsized: a fishing Quetzalcoatlus and one on its way to a swim notice a hunter" {
    var w = try Pair.init("tyrannosaurus", "quetzalcoatlus");
    defer w.p.deinit();
    const b = w.batch();
    const plan = &b.plans[w.small];
    const d = b.kernel.dinoRow(w.small);
    for ([_]ai.State{ .fish, .to_swim }) |doing| {
        // Seen from its ordinary round it takes off at once. Start over.
        _ = try w.meet(18, .hunt);
        plan.wild.airborne = false;
        plan.wild.air = .{};
        plan.spent = 0;
        ai.pause(plan, d, doing, 0);
        d.y = b.kernel.dinoRow(w.big).y;
        const cell = park.world.get().map.cellOf(d.x, d.z);
        plan.route.pts.push(.{ .x = @floatCast(d.x + 20), .z = @floatCast(d.z) });
        if (doing == .fish) {
            plan.wild.food = .fish;
            plan.wild.food_cell = @intCast(park.world.get().map.index(cell.x + 1, cell.z));
        } else {
            plan.wild.water.bank = @intCast(park.world.get().map.index(cell.x, cell.z));
            plan.wild.water.version = b.ecology.survey.revision.?;
        }
        var turn = ai.Turn{ .batch = b };
        var r = ai.Routine.init(&turn, w.small, b.kernel.dino_region.items[w.small], 0);
        for (0..clock.HZ) |_| {
            _ = try @import("../wildlife/wild_water.zig").live(&r, clock.TICK);
            if (plan.wild.airborne) break;
            park.world.get().tick += 1;
        }
        try expect(plan.wild.airborne and plan.wild.food == .none);
        plan.wild.airborne = false;
        plan.wild.air = .{};
    }
}

test "outsized: a Quetzalcoatlus fishing or bound for a swim keeps clear of a calm Tyrannosaurus" {
    var w = try Pair.init("tyrannosaurus", "quetzalcoatlus");
    defer w.p.deinit();
    const b = w.batch();
    const plan = &b.plans[w.small];
    const d = b.kernel.dinoRow(w.small);
    const map = park.world.get().map;
    for ([_]ai.State{ .fish, .to_food, .to_swim }) |doing| for ([_]bool{ false, true }) |clear| {
        // At the bank it stands still. It has no way that leads clear.
        if (clear and doing == .fish) continue;
        _ = try w.meet(9, .idle);
        plan.route.clear();
        ai.pause(plan, d, doing, 0);
        const cell = map.cellOf(d.x, d.z);
        const bank: i32 = @intCast(map.index(cell.x, cell.z));
        if (doing == .to_swim) {
            plan.wild.water.bank = bank;
            plan.wild.water.version = b.ecology.survey.revision.?;
        } else {
            plan.wild.food = .fish;
            plan.wild.food_cell = bank;
        }
        if (doing != .fish) plan.route.pts.push(.{ .x = @floatCast(d.x), .z = @floatCast(d.z + @as(f64, if (clear) -30 else 8)) });
        b.kernel.buildIndex();
        var turn = ai.Turn{ .batch = b };
        var r = ai.Routine.init(&turn, w.small, b.kernel.dino_region.items[w.small], 0);
        try expect(try herd.startled(&r));
        if (clear) {
            // It is leaving already, so the errand stands.
            try equal(doing, ai.state(d));
            try equal(bank, if (doing == .to_swim) plan.wild.water.bank else plan.wild.food_cell);
        } else {
            try equal(.wander, ai.state(d));
            try expect(plan.wild.food == .none and plan.wild.water.bank < 0);
        }
    };
}

test "outsized: its own kind and one about its own size are neither food nor feared" {
    for ([_][2][]const u8{ .{ "tyrannosaurus", "tyrannosaurus" }, .{ "tyrannosaurus", "spinosaurus" } }) |kinds| {
        var w = try Pair.init(kinds[0], kinds[1]);
        defer w.p.deinit();
        try expect(!outsized.menaces(w.batch(), w.big, w.small));
        try expect(w.meal(0.95) == null);
        try equal(.idle, try w.meet(12, .idle));
    }
}

test "outsized: a Deinonychus walks off from a calm Tyrannosaurus and runs when it is close or hunting" {
    var w = try Pair.init("tyrannosaurus", "deinonychus");
    defer w.p.deinit();
    try equal(.idle, try w.meet(45, .idle));
    // It outruns the big one and lets it come nearer than prey would.
    try equal(.idle, try w.meet(20, .idle));
    try equal(.wander, try w.meet(12, .idle));
    try equal(.wander, try w.meet(12, .patrol));
    try equal(.flee, try w.meet(6, .idle));
    try equal(.flee, try w.meet(20, .hunt));
    // Its own hunt is not broken off for one that only passes.
    const b = w.batch();
    _ = try w.meet(20, .idle);
    const d = b.kernel.dinoRow(w.small);
    ai.pause(&b.plans[w.small], d, .hunt, 0);
    try equal(.hunt, try w.look());
    // A played one at a run counts as a hunter.
    const f = b.kernel.dinoRow(w.big);
    f.dflags = an.DF.DF_CONTROLLED;
    f.speed = f.run;
    try equal(.flee, try w.meet(20, .idle));
    // The big one does not mind the small one.
    f.dflags = 0;
    f.speed = 0;
    std.mem.swap(usize, &w.big, &w.small);
    try equal(.idle, try w.meet(6, .idle));
}

test "outsized: a Deinonychus flees in one straight run and turns aside at the water behind it" {
    var w = try Pair.init("allosaurus", "deinonychus");
    defer w.p.deinit();
    const b = w.batch();
    const d = b.kernel.dinoRow(w.small);
    const m = &park.world.get().map;
    for ([_]bool{ false, true }) |lake| {
        if (lake) {
            const c = m.cellOf(d.x, d.z);
            const x: usize = @intCast(c.x);
            const z: usize = @intCast(c.z);
            for (z - 16..z - 2) |cz| for (x - 6..x + 7) |cx| {
                _ = m.setCell(@intCast(cz * 128 + cx), park.map.WATER, 0, 0, 0, false);
            };
            m.settle();
            try w.p.census();
        }
        try equal(.flee, try w.meet(12, .hunt));
        const f = b.kernel.dinoRow(w.big);
        const route = &b.plans[w.small].route;
        const goal = route.get(route.left() - 1);
        const length = an.hyp(goal.x - d.x, goal.z - d.z);
        try expect(length > 10);
        for (0..route.left()) |i| {
            const at = route.get(i);
            const off = ((at.x - d.x) * (goal.z - d.z) - (at.z - d.z) * (goal.x - d.x)) / length;
            try expect(@abs(off) < 0.05);
            try expect(an.hyp(at.x - f.x, at.z - f.z) > 11);
        }
        try expect(an.Ground.now().clear(d.x, d.z, goal.x, goal.z));
    }
}

test "outsized: a Deinonychus runs on while its hunter is behind it, and stops once that gives up" {
    for ([_]bool{ true, false }) |chased| {
        var w = try Pair.init("allosaurus", "deinonychus");
        defer w.p.deinit();
        const b = w.batch();
        try equal(.flee, try w.meet(12, .hunt));
        const plan = &b.plans[w.small];
        plan.route.pop(plan.route.left() - 1);
        if (!chased) ai.pause(&b.plans[w.big], b.kernel.dinoRow(w.big), .idle, 60);
        // Out of its sight, so only the chase itself can keep it going.
        const goal = plan.goal;
        try equal(.flee, try w.look());
        try equal(chased, plan.goal != goal or plan.route.left() > 1);
    }
}

test "outsized: small prey jinks aside as the jaws come unless it is asleep or worn out, and big prey can't" {
    for ([_][]const u8{ "deinonychus", "thescelosaurus", "edmontosaurus" }, [_]bool{ true, true, false }) |kind, small| {
        var w = try Pair.init("allosaurus", kind);
        defer w.p.deinit();
        const b = w.batch();
        const d = b.kernel.dinoRow(w.small);
        const p = &b.plans[w.small];
        for ([_]ai.State{ .watch, .sleep, .doze }) |doing| {
            _ = try w.meet(5, .hunt);
            ai.pause(p, d, doing, 20);
            d.heading = 0;
            d.lease = 3;
            b.kernel.buildIndex();
            var turn = ai.Turn{ .batch = b };
            try herd.sidestep(&turn, w.big, w.small);
            const leaps = small and doing == .watch;
            try equal(if (leaps) ai.State.flee else doing, ai.state(d));
            if (!leaps) continue;
            try equal(0, d.lease);
            const goal = p.route.get(p.route.left() - 1);
            try expect(@abs(goal.x - d.x) > @abs(goal.z - d.z));
        }
    }
}

test "outsized: with nowhere to jink to, a Deinonychus on its way out keeps running" {
    var w = try Pair.init("allosaurus", "deinonychus");
    defer w.p.deinit();
    const b = w.batch();
    const d = b.kernel.dinoRow(w.small);
    const m = &park.world.get().map;
    try equal(.flee, try w.meet(12, .hunt));
    const p = &b.plans[w.small];
    const goal = p.goal;
    const left = p.route.left();
    // Water on three sides now. The only other way out is past the hunter.
    const c = m.cellOf(d.x, d.z);
    var z = c.z - 4;
    while (z <= c.z + 8) : (z += 1) {
        var x = c.x - 2;
        while (x <= c.x + 2) : (x += 1) {
            if (z == c.z - 4 or x == c.x - 2 or x == c.x + 2) _ = m.setCell(@intCast(z * 128 + x), park.map.WATER, 0, 0, 0, false);
        }
    }
    m.settle();
    b.kernel.dinoRow(w.big).z = d.z + 5;
    b.kernel.dino_region.items[w.small] = an.Ground.now().regionOf(d.x, d.z);
    var turn = ai.Turn{ .batch = b };
    try herd.sidestep(&turn, w.big, w.small);
    try equal(.flee, ai.state(d));
    try equal(goal, p.goal);
    try equal(left, p.route.left());
    // Standing there with no way out, it faces the hunter.
    ai.pause(p, d, .idle, 0);
    try herd.sidestep(&turn, w.big, w.small);
    try equal(.watch, ai.state(d));
}
