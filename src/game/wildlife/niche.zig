//! The ground that suits each animal, from what the land is now: tree
//! cover, water, slope and height. Nothing is stored, so a felled forest or
//! a new pond changes who likes the place. A preference only: hunger,
//! thirst, danger and the herd always come first.
const std = @import("std");
const park = @import("park");
const Map = park.map.Map;
const land = @import("../../world/land.zig");
const Kind = @import("../dinosaurs/ecology.zig").SpeciesId;

/// Weights compare the parts of one niche. A part without weight is ignored.
pub const Niche = struct {
    /// The share of cells with trees the animal wants, least and most. On a
    /// new island open country has under 4 percent and a forest over 12.
    cover: [2]f64 = .{ 0, 1 },
    cover_weight: f64 = 0,
    /// Cells to the water it likes to stay within.
    water: f64 = 0,
    water_weight: f64 = 0,
    /// Any water will do, the sea included. Otherwise only fresh water.
    coast: bool = false,
    /// Level ground, for the heavy and the slow.
    level_weight: f64 = 0,
    /// High, steep ground, for the sure-footed.
    crag_weight: f64 = 0,
    /// Giant trees within reach, for the one that can eat from them.
    giants_weight: f64 = 0,
};

pub const Animal = union(enum) { dinosaur: Kind, goat, pig };

pub fn of(animal: Animal) Niche {
    return switch (animal) {
        // Hill climbers that outclimb what they can't outrun.
        .goat => .{ .crag_weight = 1 },
        // Rooters that want shade and mud.
        .pig => .{ .cover = .{ 0.12, 1 }, .cover_weight = 1, .water = 10, .water_weight = 0.6 },
        .dinosaur => |kind| switch (kind) {
            // No armor: open, wet lowland where a herd sees danger coming.
            .edmontosaurus => .{ .cover = .{ 0, 0.05 }, .cover_weight = 1, .water = 14, .water_weight = 0.7, .level_weight = 0.3 },
            // Small pack hunters that get close through trees.
            .deinonychus => .{ .cover = .{ 0.14, 1 }, .cover_weight = 1 },
            // Small and defenseless: thickets by streams.
            .thescelosaurus => .{ .cover = .{ 0.12, 1 }, .cover_weight = 1, .water = 12, .water_weight = 0.6 },
            // Helpless far from the water it ambushes from.
            .deinosuchus => .{ .water = 2, .water_weight = 1, .level_weight = 0.3 },
            // A slow browser with a tail to swing: open woodland.
            .stegosaurus => .{ .cover = .{ 0.07, 0.18 }, .cover_weight = 1, .level_weight = 0.4 },
            // An ambusher too big for thick forest: the forest's edge.
            .allosaurus => .{ .cover = .{ 0.06, 0.14 }, .cover_weight = 1 },
            // Too armored to need cover, too low to climb: dry open scrub.
            .ankylosaurus => .{ .cover = .{ 0.01, 0.07 }, .cover_weight = 1, .level_weight = 0.6 },
            // Horns work best with room to face a hunter.
            .triceratops => .{ .cover = .{ 0, 0.04 }, .cover_weight = 1, .level_weight = 0.5 },
            // Stalks and takes off in the open, fishes from any shore.
            .quetzalcoatlus => .{ .cover = .{ 0, 0.03 }, .cover_weight = 0.7, .water = 6, .water_weight = 1, .coast = true },
            .brachiosaurus => .{ .cover = .{ 0.05, 0.2 }, .cover_weight = 0.4, .level_weight = 0.4, .giants_weight = 1 },
            .spinosaurus => .{ .water = 5, .water_weight = 1, .level_weight = 0.3 },
            // Hunts big herds where they graze, from the nearest trees.
            .tyrannosaurus => .{ .cover = .{ 0.02, 0.09 }, .cover_weight = 1, .level_weight = 0.4 },
            .other => .{},
        },
    };
}

/// How much more or less cover than it likes leaves an animal none of the good of it.
const cover_slack = 0.12;
/// Cells past the wanted distance where water stops counting.
const water_slack = 18;

/// How well the ground at a cell suits an animal, 0 to 1. 0.5 for one with
/// no preference.
pub fn suit(m: *Map, animal: Animal, x: i64, z: i64) f64 {
    const n = of(animal);
    var sum: f64 = 0;
    var weight: f64 = 0;
    if (n.cover_weight > 0) {
        const share = land.cover(m, x, z);
        const off = if (share < n.cover[0]) (n.cover[0] - share) / n.cover[0] else (share - n.cover[1]) / cover_slack;
        sum += n.cover_weight * std.math.clamp(1 - off, 0, 1);
        weight += n.cover_weight;
    }
    if (n.water_weight > 0) {
        const far = land.waterWithin(m, x, z, @intFromFloat(n.water + water_slack), n.coast);
        sum += n.water_weight * std.math.clamp(1 - (far - n.water) / water_slack, 0, 1);
        weight += n.water_weight;
    }
    if (n.level_weight > 0) {
        sum += n.level_weight * (1 - land.steepness(m, x, z));
        weight += n.level_weight;
    }
    if (n.crag_weight > 0) {
        const high = std.math.clamp(land.height(m, x, z) / 16, 0, 1);
        sum += n.crag_weight * (0.6 * high + 0.4 * land.steepness(m, x, z));
        weight += n.crag_weight;
    }
    if (n.giants_weight > 0) {
        if (m.giantNear(x, z, land.around)) sum += n.giants_weight;
        weight += n.giants_weight;
    }
    return if (weight > 0) sum / weight else 0.5;
}

test "each species prefers its own ground, and a felled forest or a new pond changes who likes it" {
    const t = std.testing;
    const Scene = @import("../dinosaurs/life_test.zig").Scene;
    var p = try Scene.init(true);
    defer p.deinit();
    const m = &park.world.get().map;
    const side: i64 = m.n;
    const put = struct {
        fn put(map: *Map, x: i64, z: i64, flags: u8, tree: u8) void {
            _ = map.setCell(@intCast(map.index(x, z)), flags, 0, tree, 0, false);
        }
    }.put;
    // Clear meadow everywhere, then a wood around (40, 40).
    var z: i64 = 0;
    while (z < side) : (z += 1) {
        var x: i64 = 0;
        while (x < side) : (x += 1) {
            if (m.isWater(x, z)) continue;
            const wood = @abs(x - 40) <= 9 and @abs(z - 40) <= 9 and @mod(x + 2 * z, 5) == 0;
            put(m, x, z, 0, @intFromBool(wood));
        }
    }
    const open: Animal = .{ .dinosaur = .triceratops };
    const hidden: Animal = .{ .dinosaur = .deinonychus };
    const swimmer: Animal = .{ .dinosaur = .deinosuchus };
    try t.expect(suit(m, open, 80, 40) > suit(m, open, 40, 40) + 0.3);
    try t.expect(suit(m, hidden, 40, 40) > suit(m, hidden, 80, 40) + 0.3);
    try t.expectEqual(0.5, suit(m, .{ .dinosaur = .other }, 40, 40));
    // Fell the wood and dig a pond in its place.
    const dry = suit(m, swimmer, 40, 34);
    z = 31;
    while (z <= 49) : (z += 1) {
        var x: i64 = 31;
        while (x <= 49) : (x += 1) {
            const pond = @abs(x - 40) <= 4 and @abs(z - 40) <= 4;
            put(m, x, z, if (pond) park.map.WATER else 0, 0);
        }
    }
    try t.expect(suit(m, hidden, 40, 34) < 0.1);
    try t.expect(suit(m, swimmer, 40, 34) > dry + 0.5);
    // Raise a mountain where the meadow was.
    const climber: Animal = .goat;
    const low = suit(m, climber, 80, 80);
    const w: usize = @intCast(side + 1);
    var heights = park.storage.host.PackedFloat32Array.init();
    defer heights.deinit();
    heights.resize(@intCast(w * w));
    const corners = heights.itemsMut();
    @memcpy(corners, m.field.heights);
    for (60..101) |cz| for (60..101) |cx| {
        const off: f64 = @floatFromInt(@max(@abs(@as(i64, @intCast(cx)) - 80), @abs(@as(i64, @intCast(cz)) - 80)));
        corners[cz * w + cx] += @floatCast(1.2 * (20 - off));
    };
    try t.expect(m.setHeights(&heights, side, m.cellSize()));
    try t.expect(suit(m, climber, 80, 80) > low + 0.5);
    try t.expect(suit(m, open, 80, 80) < suit(m, open, 100, 40));
}
