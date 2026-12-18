//! Plant each tree model once using the same generator as the player.
//! Output a save, then one line per planted tree for grove.py.
const std = @import("std");
const park = @import("park");
const sim = @import("src/game/simulation/simulation.zig");
const island = @import("src/world/island.zig");
const edit = @import("src/world/edit.zig");
const forest = @import("src/world/generation/forest.zig");
const trees = @import("src/presentation/scenery.zig");
const Catalog = @import("src/integration/catalog.zig").Catalog;
const Capture = @import("src/saves/format.zig").Capture;

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 2) return error.ExpectedSaveName;
    const a = init.gpa;
    var catalog = try Catalog.defaults(a);
    defer catalog.deinit();
    defer park.world.shutdown();
    try park.jobs.start(init.io, 1);
    const seed = 142731;
    const n = 128;
    const game = try island.create(a, &catalog, seed, n);
    defer a.free(game.bytes);
    var s = try sim.Simulation.init(try Capture.parse(game.bytes), a);
    defer s.deinit();
    const m = &park.world.get().map;
    var plant: [13]edit.Action = undefined;
    plant[0] = .{ .tool = .clear, .x = 0, .z = 0, .width = n, .depth = n };
    plant[1] = .{ .tool = .level, .x = 2, .z = 2, .width = n - 4, .depth = n - 4, .amount = 2 };
    var i: usize = 0;
    for ([_]trees.Kind{ .conifer, .cycad, .broadleaf, .giant }) |family| {
        const giant = family == .giant;
        const count: u8 = if (family == .cycad) 2 else 3;
        for (0..count) |variant| {
            const left = 12 + 29 * (i % 4);
            const front = 16 + 40 * (i / 4);
            const code: u8 = if (giant) park.map.TREE_GIANT else park.map.TREE;
            const tile = outer: for (0..13) |z| {
                for (0..13) |x| {
                    const at = left + x + n * (front + z);
                    const row = forest.treeRow(seed, n, 2, m.field.heights, at, code);
                    if (row.kind == family and row.variant == variant) break :outer at;
                }
            } else return error.MissingTree;
            plant[2 + i] = .{ .tool = if (giant) .giant_tree else .tree, .x = @intCast(tile % n), .z = @intCast(tile / n) };
            i += 1;
        }
    }
    try edit.apply(&s, &plant);
    if (s.scenery.rows.len != 11) return error.MissingTrees;
    for (s.scenery.rows) |tree| {
        if (@abs(tree.y - 1.9) > 0.001) return error.FloatingTree;
        std.debug.print("GROVE {s}{d} {d:.4} {d:.4} {d:.4} {d:.4} {d:.4} {d:.4}\n", .{ @tagName(tree.kind), tree.variant, tree.x, tree.y, tree.z, tree.width, tree.height, tree.yaw });
    }
    try s.saveTo(a, init.io, args[1]);
}
