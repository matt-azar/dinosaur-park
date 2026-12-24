//! Goats and pigs on journeys (`stock_trek.zig`): they leave failing ground
//! together, walk there, sleep on the way, go out exploring, and a save keeps
//! them on their way.
const std = @import("std");
const t = std.testing;
const expect = t.expect;
const park = @import("park");
const memory = @import("../dinosaurs/memory.zig");
const trek = @import("../dinosaurs/trek.zig");
const stock_trek = @import("stock_trek.zig");
const birth = @import("stock_birth.zig");
const clock = @import("../../integration/clock.zig");
const Batch = @import("../dinosaurs/dinos.zig").DinoBatch;
const Band = @import("../dinosaurs/ecology.zig").Band;
const Scene = @import("../dinosaurs/life_test.zig").Scene;
const an = park.animals;
const sp = park.spatial;
const side = 128;

/// Five at (100, 100), with a lake that lasts at (20, 60), 180 m off.
const Field = struct {
    p: Scene,
    const home = 100 * side + 100;

    fn init(kind: usize) !Field {
        var p = try Scene.init(true);
        errdefer p.deinit();
        const m = &park.world.get().map;
        for (54..67) |z| for (14..27) |x| {
            _ = m.setCell(@intCast(z * side + x), park.map.WATER, 0, 0, 0, false);
        };
        const alloc = park.storage.host.allocator;
        alloc.free(m.lake);
        alloc.free(m.lakes);
        m.lake = try alloc.alloc(u16, side * side);
        @memset(m.lake, 0);
        for (53..68) |z| @memset(m.lake[z * side + 13 ..][0..15], 1);
        m.lakes = try alloc.alloc(park.map.Lake, 1);
        m.lakes[0] = .{ .first = 54 * side + 14, .cells = 13 * 13, .area = 676, .volume = 1400, .lasting = 0.9 };
        m.settle();
        const b = &p.s.population.?.herd;
        for (0..5) |i| {
            _ = try birth.grown(b, kind, @intCast(98 + i), 100);
            const a = b.kernel.stockRow(b.kernel.stock.used - 1);
            a.hunger, a.thirst = .{ 0.1, 0.1 };
            a.band = 5;
            a.think = 0;
        }
        p.s.time.tick = @intFromFloat(b.kernel.tune.Game_DAY_LENGTH * 0.15 * clock.HZ);
        var w: Field = .{ .p = p };
        try w.gather();
        const bank = m.cellCenter(27, 60);
        memory.sight(w.batch(), w.who(), .sighted, bank.x, bank.z, 45);
        return w;
    }

    fn batch(self: *Field) *Batch {
        return &self.p.s.population.?.herd;
    }

    fn who(self: *Field) memory.Who {
        return memory.livestock(self.batch().kernel.stockRow(0)).?;
    }

    fn gather(self: *Field) !void {
        const b = self.batch();
        b.kernel.buildIndex();
        try b.stock.bands.gather(b, &b.stock.next_band);
    }

    fn band(self: *Field) Band {
        return stock_trek.herdOf(self.batch(), 0, 5).?;
    }

    fn migrates(self: *Field) bool {
        const own = self.band();
        var rng = park.rng.at(1, 2, 3, 4);
        return trek.migrate(self.batch(), an.Ground.now(), &own, home, &rng);
    }

    fn step(self: *Field) !void {
        const s = &self.p.s;
        const b = self.batch();
        s.time.tick += 1;
        park.world.get().tick = s.time.tick;
        b.kernel.buildIndex();
        try @import("../dinosaurs/hunting.zig").move(b, s.time.tick, clock.TICK);
        try birth.advance(s);
    }

    /// The mean distance of the herd to (x, z).
    fn far(self: *Field, x: f64, z: f64) f64 {
        var sum: f64 = 0;
        for (0..5) |i| {
            const a = self.batch().kernel.stockRow(i);
            sum += an.hyp(a.x - x, a.z - z) / 5;
        }
        return sum;
    }
};

test "stock trek: goats and pigs leave dry ground for a lake that lasts, together and on foot" {
    for ([_]usize{ sp.GOAT, sp.PIG }) |kind| {
        var w = try Field.init(kind);
        defer w.p.deinit();
        const b = w.batch();
        const m = &park.world.get().map;
        m.lake_drop = 0;
        try expect(!w.migrates());
        m.lake_drop = 1;
        try expect(w.migrates());
        const bound = memory.single(b, w.who(), .bound).?.*;
        try expect(memory.single(b, w.who(), .home) != null);
        try expect(bound.x < 130);
        const start = w.far(bound.x, bound.z);
        // The needs of the day are left out, or it would walk to drink too.
        for (0..240 * clock.HZ) |_| {
            for (0..5) |i| {
                const a = b.kernel.stockRow(i);
                a.hunger, a.thirst = .{ 0.1, 0.1 };
                b.kernel.stock_tired.items[i] = 0;
            }
            try w.step();
            if (memory.single(b, w.who(), .bound) == null) break;
        }
        try t.expectEqual(null, memory.single(b, w.who(), .bound));
        try expect(start > 80 and w.far(bound.x, bound.z) < 30);
    }
}

test "stock trek: at night the journey waits, and a save keeps it" {
    var w = try Field.init(sp.GOAT);
    defer w.p.deinit();
    park.world.get().map.lake_drop = 1;
    try expect(w.migrates());
    const g = an.Ground.now();
    const own = w.band();
    w.batch().kernel.env.dark = true;
    try t.expectEqual(@as(?i32, Field.home), try trek.follow(w.batch(), g, &own, Field.home));
    w.batch().kernel.env.dark = false;
    try expect((try trek.follow(w.batch(), g, &own, Field.home)).? != Field.home);
    const bound = memory.single(w.batch(), w.who(), .bound).?.*;
    try w.p.reload();
    try t.expectEqual(bound, memory.single(w.batch(), w.who(), .bound).?.*);
}

test "stock trek: a contented herd goes to see new ground now and then" {
    var w = try Field.init(sp.PIG);
    defer w.p.deinit();
    const b = w.batch();
    const g = an.Ground.now();
    const at = g.m.cellCenter(100, 100);
    memory.sight(b, w.who(), .scouted, at.x, at.z, 40);
    const own = w.band();
    var rng = park.rng.at(1, 2, 3, 4);
    var tries: usize = 1;
    while (!trek.outing(b, g, &own, Field.home, false, &rng)) tries += 1;
    try expect(tries > 1 and tries < 60);
    const bound = memory.single(b, w.who(), .bound).?;
    try expect(an.hyp(bound.x - at.x, bound.z - at.z) >= 45);
    // It stays if it likes it there.
    try t.expectEqual(null, memory.single(b, w.who(), .home));
    // A thirsty one does not go.
    memory.forget(b, w.who(), .bound);
    for (0..5) |i| b.kernel.stockRow(i).thirst = 0.6;
    try expect(!trek.outing(b, g, &own, Field.home, true, &rng));
}

test "stock trek: the half that parts from a herd remembers the home, a newcomer keeps the herd's" {
    var w = try Field.init(sp.GOAT);
    defer w.p.deinit();
    const b = w.batch();
    memory.set(b, w.who(), .home, 60, 60);
    for (0..14) |i| {
        _ = try birth.grown(b, sp.GOAT, @intCast(92 + i), 104);
        b.kernel.stockRow(b.kernel.stock.used - 1).band = 5;
    }
    try w.gather();
    var parted: f64 = 0;
    for (0..b.kernel.stock.used) |i| {
        const a = b.kernel.stockRow(i);
        if (a.band != 5) parted = a.band;
        try t.expectEqual(60, memory.single(b, memory.livestock(a), .home).?.x);
    }
    try expect(parted > 0);
    const other = memory.Who{ .species = w.who().species, .band = 99 };
    memory.set(b, other, .home, 200, 200);
    memory.forget(b, w.who(), .home);
    memory.share(b, other, w.who());
    try t.expectEqual(null, memory.single(b, w.who(), .home));
}

test "stock trek: one cut off on an islet leaves the herd, and the journey goes on" {
    var w = try Field.init(sp.GOAT);
    defer w.p.deinit();
    const b = w.batch();
    const m = &park.world.get().map;
    m.lake_drop = 1;
    try expect(w.migrates());
    // The last one ends up on dry ground in the middle of the lake.
    _ = m.setCell(60 * side + 20, 0, 0, 0, 0, false);
    m.settle();
    const stray = b.kernel.stockRow(4);
    const at = m.cellCenter(20, 60);
    stray.x, stray.z = .{ at.x, at.z };
    try w.gather();
    try expect(stray.region != b.kernel.stockRow(0).region);
    try expect(stray.band != 5);
    for (0..4) |i| try t.expectEqual(5, b.kernel.stockRow(i).band);
    try stock_trek.census(b, 1);
    try expect(memory.single(b, w.who(), .bound) != null);
    try expect(memory.single(b, w.who(), .home) != null);
}
