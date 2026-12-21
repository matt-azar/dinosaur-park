//! Proposed edits are built from the current exhibit on every review and
//! again when accepted. No tree coordinates or client-owned picks are saved.
const std = @import("std");
const park = @import("park");
const edit = @import("../../world/edit.zig");
const view = @import("../visitors/visitor_viewing.zig");
const exhibits = @import("../visitors/exhibits.zig");
const advice = @import("advisers.zig");
const Sim = @import("../simulation/simulation.zig").Simulation;
const Map = park.map.Map;
const Cell = park.map.Cell;
const planting_limit = 200;
const clearing_limit = 24;
const front = 14;

pub const Plan = struct {
    rows: [planting_limit]edit.Action = undefined,
    len: usize = 0,

    fn add(self: *Plan, m: *const Map, cell: usize, tool: edit.Tool) void {
        const n: usize = @intCast(m.n);
        self.rows[self.len] = .{ .tool = tool, .x = @intCast(cell % n), .z = @intCast(cell / n) };
        self.len += 1;
    }
    fn selected(self: *const Plan, x: i64, z: i64) bool {
        for (self.rows[0..self.len]) |a| if (a.x == x and a.z == z) return true;
        return false;
    }
    pub fn target(self: *const Plan) advice.Target {
        if (self.len == 0) return .{};
        const a = self.rows[0];
        return .{ .kind = .cell, .id = @intCast(park.world.get().map.index(a.x, a.z)) };
    }
};

const Cover = struct {
    land: u32 = 0,
    trees: u32 = 0,
    want: f64 = 0,
    first: u32 = 0,
    name: exhibits.Name = .{},

    fn measure(s: *const Sim, r: i32) Cover {
        const m = &park.world.get().map;
        const area = m.regionInfo(r) orelse return .{};
        const herd = &s.population.?.herd;
        const data = s.catalog.?.data();
        var c = Cover{};
        for (herd.kernel.d_live, 0..) |live, i| {
            if (live == 0 or herd.kernel.dinoRow(i).has(park.spatial.DEAD) or exhibits.regionOf(herd, i) != r) continue;
            const species = herd.plans[i].wild.species;
            c.name.include(species);
            c.want = @max(c.want, data.species[species].forest);
        }
        if (c.want == 0) return c;
        for (area.cells) |cell| {
            const x = @mod(cell, m.n);
            const z = @divTrunc(cell, m.n);
            if (m.isWater(x, z)) continue;
            if (c.land == 0) c.first = @intCast(cell);
            c.land += 1;
            c.trees += @intFromBool(m.treeAt(x, z) != 0);
        }
        return c;
    }
    fn missing(c: Cover) u32 {
        const target = c.want * @as(f64, @floatFromInt(c.land));
        if (@as(f64, @floatFromInt(c.trees)) >= target * 0.9) return 0;
        return @as(u32, @intFromFloat(@ceil(target))) -| c.trees;
    }
};

fn pathGap(m: *const Map, x: i64, z: i64) u32 {
    var gap: u32 = 9;
    var row = @max(0, z - 8);
    while (row <= @min(m.n - 1, z + 8)) : (row += 1) {
        var col = @max(0, x - 8);
        while (col <= @min(m.n - 1, x + 8)) : (col += 1) {
            if (!m.isPath(col, row)) continue;
            gap = @min(gap, @as(u32, @intCast(@max(@abs(col - x), @abs(row - z)))));
            if (gap < 3) return gap;
        }
    }
    return gap;
}

fn blocked(s: *const Sim, m: *const Map, x: i64, z: i64) bool {
    const herd = &s.population.?.herd;
    for (herd.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = herd.kernel.dinoRow(i);
        const c = m.cellOf(d.x, d.z);
        if (c.x == x and c.z == z) return true;
    }
    for (herd.ecology.nests.items) |nest| if (nest.cell == m.index(x, z)) return true;
    for (s.scenery.rows) |obstacle| if (obstacle.kind == .rock) {
        const c = m.cellOf(obstacle.x, obstacle.z);
        if (c.x == x and c.z == z) return true;
    };
    return false;
}

pub fn plant(s: *const Sim, r: i32) Plan {
    var plan = Plan{};
    const m = &park.world.get().map;
    const info = m.regionInfo(r) orelse return plan;
    const need = Cover.measure(s, r).missing();
    const price = s.catalog.?.data().settings.cost_tree;
    const budget = if (price == 0) planting_limit else @divTrunc(@max(0, s.economy.?.cash), price);
    const limit: usize = @intCast(@min(need, budget, planting_limit));
    if (limit == 0) return plan;
    // Keep the highest-scoring positions. Equal distances get a fixed
    // per-cell shuffle so a square of bare ground fills evenly.
    var scores: [planting_limit]u64 = undefined;
    var count: usize = 0;
    for (info.cells) |id| {
        const cell: usize = @intCast(id);
        const x = @mod(id, m.n);
        const z = @divTrunc(id, m.n);
        if (!@import("../../world/edit_scenery.zig").plantable(m, x, z)) continue;
        const gap = pathGap(m, x, z);
        if (gap < 3) continue;
        const mix = (@as(u32, @intCast(cell)) *% 0x9e3779b1) >> 24;
        const score = @as(u64, gap * 1000 + mix) << 32 | cell;
        if (count == limit and score <= scores[count - 1]) continue;
        if (blocked(s, m, x, z)) continue;
        var at: usize = 0;
        while (at < count and score < scores[at]) at += 1;
        count = @min(count + 1, limit);
        std.mem.copyBackwards(u64, scores[at + 1 .. count], scores[at .. count - 1]);
        scores[at] = score;
    }
    for (scores[0..count]) |value| plan.add(m, @intCast(value & 0xffffffff), .tree);
    return plan;
}

const Vote = struct {
    cell: u32,
    n: u16,
    fn before(_: void, a: Vote, b: Vote) bool {
        return if (a.n == b.n) a.cell < b.cell else a.n > b.n;
    }
};
const Tally = struct {
    rows: [1024]Vote = undefined,
    len: usize = 0,
    fn cast(self: *Tally, cell: u32) void {
        for (self.rows[0..self.len]) |*v| if (v.cell == cell) {
            v.n +|= 1;
            return;
        };
        if (self.len == self.rows.len) return;
        self.rows[self.len] = .{ .cell = cell, .n = 1 };
        self.len += 1;
    }
};

fn trace(m: *const Map, start: Cell, end: Cell, lift: f64, tally: *Tally) void {
    const count: i64 = @intCast(@max(@abs(end.x - start.x), @abs(end.z - start.z)));
    if (count < 2 or count > front) return;
    const a = m.cellCenter(start.x, start.z);
    const b = m.cellCenter(end.x, end.z);
    const eye = view.point(a.x, a.y + 1.6, a.z);
    const target = view.point(b.x, b.y + lift, b.z);
    if (m.sight(eye, target) >= 0.5) return;
    var hits: [front]u32 = undefined;
    var used: usize = 0;
    var level: f64 = 1;
    var step: i64 = 1;
    while (step < count) : (step += 1) {
        const t = @as(f64, @floatFromInt(step)) / @as(f64, @floatFromInt(count));
        const x = start.x + @as(i64, @intFromFloat(@round(@as(f64, @floatFromInt(end.x - start.x)) * t)));
        const z = start.z + @as(i64, @intFromFloat(@round(@as(f64, @floatFromInt(end.z - start.z)) * t)));
        const height = eye.y + @as(f64, target.y - eye.y) * t;
        const ground = m.cornerHeight(x, z);
        if (ground > height + 0.4) return;
        if (m.treeAt(x, z) == park.map.TREE and height < ground + park.map.SIGHT_TREE_TOP) {
            level *= park.map.SIGHT_TREE;
            hits[used] = @intCast(m.index(x, z));
            used += 1;
        }
    }
    if (level < 0.5) for (hits[0..used]) |id| tally.cast(id);
}

fn paths(m: *const Map, c: Cell, lift: f64, tally: *Tally) void {
    var count: u8 = 0;
    var d: i64 = 1;
    while (d <= front * 2) : (d += 1) {
        var dz = -@min(d, front);
        while (dz <= @min(d, front)) : (dz += 1) {
            const dx = d - @as(i64, @intCast(@abs(dz)));
            if (dx > front) continue;
            for ([_]i64{ -dx, dx }, 0..) |offset, i| {
                if (dx == 0 and i == 1) continue;
                const p = Cell{ .x = c.x + offset, .z = c.z + dz };
                if (p.x < 0 or p.z < 0 or p.x >= m.n or p.z >= m.n or !m.isPath(p.x, p.z)) continue;
                trace(m, p, c, lift, tally);
                count += 1;
                if (count == 30) return;
            }
        }
    }
}

pub fn clear(s: *const Sim, r: i32) Plan {
    var plan = Plan{};
    const m = &park.world.get().map;
    const data = s.catalog.?.data();
    const herd = &s.population.?.herd;
    var tally = Tally{};
    for (s.visits.exhibits.rows.items, 0..) |*row, i| {
        if (row.region != r or i >= herd.kernel.d_live.len or herd.kernel.d_live[i] == 0) continue;
        const d = herd.kernel.dinoRow(i);
        if (d.has(park.spatial.DEAD)) continue;
        const head = view.headPoint(data, herd, i) orelse continue;
        const at = m.cellOf(d.x, d.z);
        var current = false;
        for (row.watch.cells[0..row.watch.used]) |cell| {
            if (at.x == cell.x and at.z == cell.z) current = true;
            paths(m, cell, head.y - d.y, &tally);
        }
        if (!current) paths(m, at, head.y - d.y, &tally);
    }
    std.mem.sortUnstable(Vote, tally.rows[0..tally.len], {}, Vote.before);
    const cover = Cover.measure(s, r);
    const floor: u32 = @intFromFloat(@ceil(cover.want * 0.9 * @as(f64, @floatFromInt(cover.land))));
    var remaining = cover.trees;
    for (tally.rows[0..tally.len]) |vote| {
        if (vote.n < 2 or plan.len == clearing_limit) break;
        const id = vote.cell;
        if (m.region[id] == r) {
            if (remaining <= floor) continue;
            remaining -= 1;
        } else if (m.isExhibit(m.region[id])) continue;
        plan.add(m, id, .clear);
    }
    return plan;
}

// A snag carries its original death time across saves. Weight each loss
// by 1/2 per park day and forget trees already removed or replanted.
fn grazing(s: *const Sim, l: *advice.List, r: i32) void {
    const m = &park.world.get().map;
    const herd = &s.population.?.herd;
    const now = herd.kernel.pasture.clock;
    const day = herd.kernel.tune.Game_DAY_LENGTH;
    var count: u32 = 0;
    var first: u32 = 0;
    var weight: f64 = 0;
    for (herd.ecology.plants.items) |row| {
        if (row.stage != .snag or m.region[@intCast(row.cell)] != r) continue;
        if (count == 0) first = @intCast(row.cell);
        count += 1;
        weight += @exp2(-@floor(@max(0, now - row.last) / day));
    }
    if (weight < 1.5) return;
    const c = Cover.measure(s, r);
    var buf: [220]u8 = undefined;
    l.scored(.cover, first | 0x8000_0000, 1, 3.2, .{ .kind = .cell, .id = first }, .{ .panel = .dinosaurs }, 0, "The {s} is overgrazed. Animals ate leaves faster than they grew back and {d} trees died. Plant more trees, enlarge the exhibit or move some of the animals.", .{ c.name.text(s, &buf), count });
}

pub fn coverAdvice(s: *const Sim, l: *advice.List, r: i32) void {
    grazing(s, l, r);
    const p = plant(s, r);
    if (p.len == 0) return;
    const cost = s.catalog.?.data().settings.cost_tree * @as(u32, @intCast(p.len));
    const c = Cover.measure(s, r);
    var buf: [220]u8 = undefined;
    l.add(.cover, c.first, 1, p.target(), .{ .plant = r }, cost, "{s}  •  {d} trees on {d} land tiles. The animals need {d:.0}% cover. Plant {d} trees away from the guest paths for ${d}.", .{ c.name.text(s, &buf), c.trees, c.land, c.want * 100, p.len, cost });
}
