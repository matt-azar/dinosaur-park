//! How long a grazer can feed on one spot (Matt, 2026-12-22: "Herbivores
//! shouldn't be able to eat in the same spot on the ground for extended
//! periods of time"). A few seconds crop the grass within reach of its mouth.
//! Then it must step on, whether the player or the AI moves it. The pasture
//! (`animals.Pasture`) still decides how much food the land holds.
const std = @import("std");
const park = @import("park");
const an = park.animals;
const Hz = @import("../../integration/clock.zig").HZ;

/// Seconds of eating a dinosaur gets from one spot. A full meal takes 20.
pub const dinosaur_s = 4;
/// Goats and pigs take small bites. A full meal takes 120.
pub const stock_s = 8;
/// A spot comes back at this share of the time that passes, so an animal
/// with no room to step on can still live from the ground under it.
const recovery = 0.1;

/// The spot an animal last fed on.
pub const Crop = extern struct {
    x: f64 = 0,
    z: f64 = 0,
    /// Seconds of eating taken from it.
    used: f64 = 0,
    /// When it last ate here.
    tick: u64 = 0,

    pub fn valid(c: Crop) bool {
        return @abs(c.x) <= 8192 and @abs(c.z) <= 8192 and c.used >= 0 and c.used <= stock_s and c.tick <= 1 << 53;
    }

    fn cropped(c: Crop, x: f64, z: f64, reach: f64) f64 {
        if (c.used == 0 or an.hyp(x - c.x, z - c.z) >= reach) return 0;
        const now = park.world.get().tick;
        return @max(0, c.used - recovery * @as(f64, @floatFromInt(now -| c.tick)) / Hz);
    }

    /// Whether there is a mouthful worth lowering the head for.
    pub fn fresh(c: Crop, x: f64, z: f64, reach: f64, limit: f64) bool {
        return c.cropped(x, z, reach) <= 0.5 * limit;
    }

    /// Eats here for up to `seconds`. Returns the seconds it got. A spot
    /// with less than half of that left is finished, so nobody lingers over
    /// what grows back under its mouth.
    pub fn take(c: *Crop, x: f64, z: f64, reach: f64, limit: f64, seconds: f64) f64 {
        const used = c.cropped(x, z, reach);
        if (limit - used < 0.5 * seconds) return 0;
        const got = @min(limit - used, seconds);
        if (used == 0) {
            c.x = x;
            c.z = z;
        }
        c.used = used + got;
        c.tick = park.world.get().tick;
        return got;
    }
};

/// How far a dinosaur must move for fresh grass.
pub fn dinosaurReach(d: *const an.Dino) f64 {
    return 1.5 + d.girth;
}
/// How far a goat or pig must move for fresh grass.
pub const stock_reach = 1.5;

pub const Step = struct {
    x: f64,
    z: f64,
    heading: f64,
    /// The least and most it walks.
    near: f64,
    far: f64,
    /// It passes over ground with less grass than this.
    least: f64,
    /// The middle of its herd, and how far from it is far enough.
    center: ?park.map.Point = null,
    spread: f64 = 0,
};

/// The next few steps of a grazer: ahead of it for choice, onto the better
/// grass, and not away from its herd. `who.fits(x, z)` rules places out.
pub fn next(k: *an.Animals, ask: Step, rng: *park.rng.Rng, who: anytype) ?park.map.Point {
    const g = an.Ground.now();
    const grass = k.grass();
    var best = -std.math.inf(f64);
    var at: ?park.map.Point = null;
    for ([_]f64{ 0, 0.5, -0.5, 1.1, -1.1, 1.9, -1.9, std.math.pi }) |side| {
        const turn = side + rng.range(-0.25, 0.25);
        const far = rng.range(ask.near, ask.far);
        const x = ask.x + far * @sin(ask.heading + turn);
        const z = ask.z + far * @cos(ask.heading + turn);
        const cx = g.cellOf(x);
        const cz = g.cellOf(z);
        const lush = grass.at(g, cx, cz);
        if (lush < ask.least or !g.walkable(cx, cz)) continue;
        var score = lush + 0.4 * @cos(turn) + rng.range(0, 0.3);
        if (ask.center) |c| score -= 0.1 * @max(0, an.hyp(x - c.x, z - c.z) - ask.spread);
        if (score <= best or !who.fits(x, z)) continue;
        best = score;
        at = .{ .x = x, .y = 0, .z = z };
    }
    return at;
}

test "one spot feeds a grazer for a few seconds, then only a step away or a long wait helps" {
    const t = std.testing;
    const world = park.world.get();
    const before = world.tick;
    defer world.tick = before;
    world.tick = 100;
    var c = Crop{};
    var eaten: f64 = 0;
    while (true) {
        world.tick += 1;
        const got = c.take(50, 50, 3, dinosaur_s, 1.0 / @as(f64, Hz));
        if (got == 0) break;
        eaten += got;
    }
    try t.expect(eaten >= dinosaur_s and eaten < 1.2 * dinosaur_s);
    try t.expect(!c.fresh(50, 50, 3, dinosaur_s) and !c.fresh(52, 50, 3, dinosaur_s) and c.valid());
    try t.expect(c.fresh(53.1, 50, 3, dinosaur_s));
    var moved = c;
    try t.expectEqual(1, moved.take(53.1, 50, 3, dinosaur_s, 1));
    try t.expectEqual(53.1, moved.x);
    world.tick += 25 * Hz;
    try t.expect(c.fresh(50, 50, 3, dinosaur_s));
}
