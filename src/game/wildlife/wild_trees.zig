//! A tree stripped to death stands for four growing days. Its seed then
//! waits twelve growing days on the open cell. Manual clearing, replanting
//! or building there cancels the return. Changes to tree solids use a
//! single terrain transaction only when a tree actually falls or returns.
//! A reserve's trees spread instead (woodland.zig). There only a giant
//! returns to its own spot.
const park = @import("park");
const std = @import("std");
const Sim = @import("../simulation/simulation.zig").Simulation;
const Draft = @import("../../world/edit.zig").Draft;
const Change = @import("../../world/edit_scenery.zig").Change;
const woodland = @import("woodland.zig");
const plants = @import("wild_plants.zig");
const HZ = @import("../../integration/clock.zig").HZ;

/// Called at the last, infallible stage of a landscape publish, while the
/// original tree code is still available for the next generation.
pub fn edited(s: *Sim, changes: []const Change, natural: bool) void {
    const herd = &s.population.?.herd;
    const rows = &herd.ecology.plants;
    const m = &park.world.get().map;
    var used: usize = 0;
    for (rows.items) |row| {
        const id: usize = @intCast(row.cell);
        const op = changes[id].op;
        if (op == .keep) {
            rows.items[used] = row;
        } else if (natural and op == .clear and row.stage == .snag) {
            const giant = m.tree[id] == park.map.TREE_GIANT;
            if (!giant and woodland.lives(s)) continue;
            rows.items[used] = .{
                .stage = if (giant) .giant_seed else .seed,
                .cell = row.cell,
                .last = herd.kernel.pasture.clock,
                .leaves = 0,
                .fruit = 0,
                .strain = 1,
            };
        } else if (op == .wild) {
            rows.items[used] = row;
            const now = &rows.items[used];
            if (row.seed()) {
                now.* = .{ .cell = row.cell, .last = herd.kernel.pasture.clock, .leaves = 0.6, .fruit = 0, .stage = .sapling };
            } else {
                plants.growth(herd, now);
                if (now.fruit >= 1) now.stage = .growing;
            }
        } else if (natural and op == .plant and row.seed()) {
            rows.items[used] = .{ .cell = row.cell, .last = herd.kernel.pasture.clock, .leaves = 0.3 };
        } else continue;
        used += 1;
    }
    rows.shrinkRetainingCapacity(used);
    // A replacement never inherits a previous tree's partial harvest. A
    // sapling that grows is still the same tree.
    const work = &s.survival.work;
    var i: usize = 0;
    while (i < work.items.len) {
        const target = work.items[i];
        if (target.kind == .tree and changes[@intCast(target.cell)].op != .keep and changes[@intCast(target.cell)].op != .wild) {
            _ = work.orderedRemove(i);
        } else i += 1;
    }
}

pub fn occupied(s: *const Sim, cell: i32) bool {
    const m = &park.world.get().map;
    const x = @rem(cell, m.n);
    const z = @divTrunc(cell, m.n);
    if (s.owner.active()) {
        const c = m.cellOf(s.owner.x, s.owner.z);
        if (c.x == x and c.z == z) return true;
    }
    const pop = &s.population.?;
    const k = pop.herd.kernel;
    for (s.survival.sites.items) |spot| if (spot.cell == cell) return true;
    for (pop.herd.ecology.nests.items) |nest| if (nest.cell == cell) return true;
    for (std.enums.values(@import("../simulation/entities.zig").Kind)) |kind| {
        for (0..pop.registry.slots(kind)) |slot| {
            const h = pop.registry.handle(kind, slot) orelse continue;
            const e = pop.registry.read(h).?;
            if (!e.visible) continue;
            const c = m.cellOf(e.x, e.z);
            if (c.x == x and c.z == z) return true;
        }
    }
    for (k.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const a = k.stockRow(i);
        const c = m.cellOf(a.x, a.z);
        if (c.x == x and c.z == z) return true;
    }
    return false;
}

/// Whether a fallen giant's seed can come up on its old spot.
pub fn giantFits(s: *const Sim, cell: i32) bool {
    const g = park.animals.Ground.now();
    const x = @rem(cell, g.n());
    const z = @divTrunc(cell, g.n());
    return @import("../../world/edit_scenery.zig").plantable(g.m, x, z) and !g.m.giantNear(x, z, 2) and
        woodland.clearOfCamp(s, x, z) and s.population.?.herd.kernel.grass().at(g, x, z) >= 0.6;
}

pub fn advance(s: *Sim) !void {
    if (woodland.lives(s)) return woodland.advance(s);
    if (s.time.tick % HZ != 0) return;
    const b = &s.population.?.herd;
    const k = b.kernel;
    const g = park.animals.Ground.now();
    var draft: ?Draft = null;
    defer if (draft) |*d| d.deinit();
    var painted = false;
    for (b.ecology.plants.items) |row| {
        if (row.stage == .growing) continue;
        const days: f64 = if (row.stage == .snag) 4 else 12;
        if (k.pasture.clock - row.last < days * k.tune.Game_DAY_LENGTH) continue;
        const x = @rem(row.cell, g.n());
        const z = @divTrunc(row.cell, g.n());
        if (row.seed()) {
            if (!g.m.isWalkable(x, z) or g.m.treeAt(x, z) != 0 or g.m.isBridge(x, z) or g.m.cellSlope(x, z) > 2.5) continue;
            if (row.stage == .giant_seed and g.m.giantNear(x, z, 2)) continue;
            if (k.grass().at(g, x, z) < 0.6) continue;
        }
        if (occupied(s, row.cell)) continue;
        if (draft == null) draft = try Draft.init(s);
        if (row.stage == .snag) draft.?.fell(@intCast(row.cell)) else draft.?.paint(.{
            .tool = if (row.stage == .giant_seed) .giant_tree else .tree,
            .x = @intCast(x),
            .z = @intCast(z),
        }) catch |err| switch (err) {
            error.SceneryBlocked, error.GiantTooClose => continue,
            else => return err,
        };
        painted = true;
    }
    if (painted) {
        draft.?.natural = true;
        draft.?.publish(s) catch |err| switch (err) {
            error.OccupiedByResident, error.InvalidEntranceFront => return,
            else => return err,
        };
    }
}
