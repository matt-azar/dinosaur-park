//! Prey is hurt by jaws that close on it, and by nothing else.
const std = @import("std");
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const ai = @import("behavior.zig");
const bite = @import("bite.zig");
const strike = @import("strike.zig");
const hatch = @import("hatch.zig");
const Batch = @import("dinos.zig").DinoBatch;
const Catalog = @import("../../integration/catalog.zig").Catalog;
const fixture = @import("behavior_test.zig");
const t = std.testing;
const expect = t.expect;

pub const Hunt = struct {
    b: Batch,
    data: Catalog,

    /// One hunter on the prey's trail, `gap` meters behind it, both with
    /// the bodies of their kind.
    pub fn init(hunter: []const u8, prey: []const u8, gap: f64) !Hunt {
        _ = try fixture.habitat(48);
        var catalog = try Catalog.defaults(t.allocator);
        errdefer catalog.deinit();
        var b = try Batch.empty(&.{});
        errdefer b.deinit();
        b.ecology.species = catalog.data().species;
        b.kernel.tune.Dinosaur_STALK_SEEN = 0.55;
        b.kernel.tune.Dinosaur_STALK_PACE = 0.85;
        b.kernel.tune.Dinosaur_STAGGER_SLOW = 0.85;
        park.world.get().tick = 90;
        for ([_][]const u8{ hunter, prey }, 0..) |name, i| {
            const index = try hatch.speciesIndex(catalog.data(), name);
            const def = b.ecology.species[index];
            var d = fixture.at(12, 24);
            d.number = @floatFromInt(i + 1);
            d.flags = if (def.attack > 0) sp.CARNIVORE else 0;
            d.walk = def.walk_speed;
            d.run = def.run_speed;
            d.hunger = 0.9;
            d.thirst_rate = 0;
            d.heading = 0.5 * std.math.pi;
            d.x += if (i == 0) 0 else gap;
            const body = for (@import("content").rules.profiles) |pr| {
                if (std.mem.eql(u8, pr.model, def.model)) break pr.body;
            } else return error.UnknownSpecies;
            _ = try b.add(d, .{
                .attack = def.attack,
                .food_kg = def.food,
                .mass_kg = def.mass,
                .growth = .{ .scale = def.scale, .body = body },
                .wild = .{ .species = @intCast(index), .kind = std.meta.stringToEnum(@import("ecology.zig").SpeciesId, name).? },
            });
            b.plans[i].growth.resize(b.kernel.dinoRow(i));
        }
        const d = b.kernel.dinoRow(0);
        d.state = an.DS.DS_HUNT;
        d.skip = 1;
        return .{ .b = b, .data = catalog };
    }

    pub fn deinit(self: *Hunt) void {
        self.b.deinit();
        self.data.deinit();
        park.world.shutdown();
    }
};

test "bite: prey loses health only on the tick the jaws close, by whole bites, and dies of one" {
    for ([_][2][]const u8{
        .{ "allosaurus", "edmontosaurus" },
        .{ "deinonychus", "thescelosaurus" },
        .{ "tyrannosaurus", "triceratops" },
        .{ "spinosaurus", "edmontosaurus" },
    }) |pair| {
        var h = try Hunt.init(pair[0], pair[1], 12);
        defer h.deinit();
        const k = h.b.kernel;
        const d = k.dinoRow(0);
        const f = k.dinoRow(1);
        const p = &h.b.plans[0];
        const whole = bite.force(d, p) / @import("dino_damage.zig").health(&h.b, 1);
        const length = strike.period(&h.b, 0);
        var landed: usize = 0;
        for (0..1200) |_| {
            const health = f.health;
            const before = p.wild.manual;
            _ = try fixture.run(&h.b, 1);
            const lost = health - f.health;
            if (lost > 1e-3) {
                // Only the snap that was under way, as it closed.
                try expect(before.action == .strike and before.remaining > length * (1 - strike.impact));
                if (!f.has(sp.DEAD)) {
                    try t.expectApproxEqAbs(whole, lost, 1e-3);
                    try expect(h.b.plans[1].impact.flinch > 0 and f.stagger > 0);
                }
                landed += 1;
            }
            if (f.has(sp.DEAD) or d.has(sp.DEAD)) break;
        }
        try expect(landed > 0);
    }
}

test "bite: a snap closes on air when the prey has gone, and costs it nothing" {
    var h = try Hunt.init("allosaurus", "edmontosaurus", 6.5);
    defer h.deinit();
    const k = h.b.kernel;
    const d = k.dinoRow(0);
    const f = k.dinoRow(1);
    const p = &h.b.plans[0];
    for (0..60) |_| {
        _ = try fixture.run(&h.b, 1);
        if (p.wild.manual.action == .strike) break;
    }
    try expect(p.wild.manual.action == .strike and f.health == 1);
    f.x += 12;
    f.px = f.x;
    var turn = ai.Turn{ .batch = &h.b };
    try strike.dinoTick(&turn, 0, strike.period(&h.b, 0) * 0.5);
    try t.expectEqual(1, f.health);
    // It gets its breath back before it snaps again.
    try strike.dinoTick(&turn, 0, strike.period(&h.b, 0) * 0.51);
    try expect(p.wild.manual.action == .none and p.wild.manual.remaining > 0);
    _ = bite.snap(&h.b, 0, d.x + 1, d.z);
    try t.expectEqual(.none, p.wild.manual.action);
}

test "bite: the jaws reach a flank before the tail, and nothing behind the hunter" {
    var h = try Hunt.init("allosaurus", "edmontosaurus", 0);
    defer h.deinit();
    const d = h.b.kernel.dinoRow(0);
    const f = h.b.kernel.dinoRow(1);
    const p = &h.b.plans[0];
    f.heading = 0;
    // Side on: the near flank.
    f.x = d.x + d.head_front + f.trunk_half;
    var at = bite.spot(&h.b, d, p, 1, false);
    try t.expectApproxEqAbs(d.x + d.head_front, at.x, 1e-6);
    try expect(bite.inReach(&h.b, d, p, 1, false));
    f.x += 3;
    try expect(!bite.inReach(&h.b, d, p, 1, false));
    // From behind, the tail comes first.
    f.heading = 0.5 * std.math.pi;
    f.x = d.x + d.head_front + 0.5 * f.tail_back;
    at = bite.spot(&h.b, d, p, 1, false);
    try expect(at.x < f.x - f.trunk_back and bite.inReach(&h.b, d, p, 1, false));
    f.x = d.x - f.trunk_front - f.trunk_half;
    try expect(!bite.inReach(&h.b, d, p, 1, false));
}

test "bite: prey pressed against the hunter's chest is bitten" {
    // Seen on film: a Deinonychus stood between two pigs and bit neither,
    // because the nearest hide was behind the base of its neck.
    for ([_][2][]const u8{ .{ "deinonychus", "thescelosaurus" }, .{ "allosaurus", "thescelosaurus" } }) |pair| {
        var h = try Hunt.init(pair[0], pair[1], 0);
        defer h.deinit();
        const d = h.b.kernel.dinoRow(0);
        const f = h.b.kernel.dinoRow(1);
        const p = &h.b.plans[0];
        f.heading = 0;
        for ([_]f64{ 0, 0.3, -0.3 }) |side| {
            f.x = d.x + d.neck_at + 0.5 * f.trunk_half;
            f.z = d.z + side;
            try expect(bite.inReach(&h.b, d, p, 1, false));
        }
    }
}
