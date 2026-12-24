//! Player.slope_pace and clear_of_scenery. Collision uses the actual SCN1
//! transforms so hand-placed and newly planted obstacles match the picture.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const Map = park.map.Map;
const Cell = park.map.Cell;
const forest = @import("../../world/generation/forest.zig");
pub const Position = struct { x: f64, z: f64, under_deck: bool = false };
pub const run_speed = 5.5;
pub const swim_depth = 1.15;
const probe = 0.6;

fn slopeShare(grade: f64) f64 {
    if (grade > 0.2) return @max(0.3, 1 / (1 + 2.2 * (grade - 0.2)));
    if (grade < -0.5) return @max(0.6, 1 + (grade + 0.5) * 0.8);
    return 1;
}

pub fn depth(m: *const Map, p: Position) f64 {
    const c = m.cellOf(p.x, p.z);
    if (p.under_deck or !m.isWater(c.x, c.z) or m.isBridge(c.x, c.z)) return 0;
    return @max(0, m.waterY(p.x, p.z) - m.heightAt(p.x, p.z));
}

// The step is already scaled by the selected gait and the simulation clock.
fn share(m: *const Map, p: Position, dx: f64, dz: f64) f64 {
    if (p.under_deck) return 1;
    const water = depth(m, p);
    const distance = std.math.hypot(dx, dz);
    if (water > swim_depth or distance == 0) return 1;
    if (water > 0.3) {
        const cap = std.math.lerp(@as(f64, 1.6), 1.3, water / swim_depth);
        return @min(1, cap * @import("../../integration/clock.zig").TICK / distance);
    }
    const step = probe / distance;
    const rise = m.groundY(p.x + dx * step, p.z + dz * step) - m.groundY(p.x, p.z);
    return slopeShare(rise / probe);
}

// If a new obstacle overlaps the player, let them move out without being
// pushed or teleported. Otherwise trim only the inward part of the step.
fn keepOut(a: Position, b: *Position, x: f64, z: f64, radius: f64) void {
    var dx = b.x - x;
    var dz = b.z - z;
    if (dx * dx + dz * dz >= radius * radius) return;
    var dist = std.math.hypot(dx, dz);
    const keep = @min(radius, std.math.hypot(a.x - x, a.z - z));
    if (dist >= keep) return;
    if (dist < 0.001) {
        dx = a.x - x;
        dz = a.z - z;
        dist = std.math.hypot(dx, dz);
        if (dist < 0.001) {
            b.* = a;
            return;
        }
    }
    b.x = x + dx * keep / dist;
    b.z = z + dz * keep / dist;
}

/// One local window is enough. The hunter and the owner never move together.
/// Row numbers, not pointers, become invalid on the next scenery edit. A
/// checkpoint starts with an empty cache. Scan in cell order after every
/// fill so the same walk stays deterministic across reloads and edits.
pub const Footing = struct {
    const extent = 4;
    const side = extent * 2 + 1;
    origin: Cell = park.map.NO_CELL,
    version: u64 = std.math.maxInt(u64),
    rows: [side * side]u32 = @splat(0),

    fn index(self: *const Footing, x: i64, z: i64) usize {
        return @intCast((z - self.origin.z) * side + (x - self.origin.x));
    }

    fn fill(self: *Footing, m: *const Map, s: *const Sim, cell: Cell) void {
        if (self.version == s.input.graph_version and @abs(cell.x - self.origin.x - extent) <= extent - 2 and @abs(cell.z - self.origin.z - extent) <= extent - 2) return;
        self.origin = .{ .x = cell.x - extent, .z = cell.z - extent };
        self.version = s.input.graph_version;
        @memset(&self.rows, 0);
        const size = m.cellSize();
        const left = @as(f64, @floatFromInt(self.origin.x)) * size;
        const top = @as(f64, @floatFromInt(self.origin.z)) * size;
        for (s.scenery.rows, 0..) |r, i| {
            if (r.x < left or r.x >= left + size * side or r.z < top or r.z >= top + size * side) continue;
            switch (r.kind) {
                .conifer, .cycad, .broadleaf, .giant, .rock => {},
                else => continue,
            }
            const at = m.cellOf(r.x, r.z);
            if (m.inBounds(at.x, at.z)) self.rows[self.index(at.x, at.z)] = @intCast(i + 1);
        }
    }

    pub fn rockAt(self: *Footing, s: *const Sim, cell: Cell) bool {
        self.fill(&park.world.get().map, s, cell);
        const row = self.rows[self.index(cell.x, cell.z)];
        return row != 0 and s.scenery.rows[row - 1].kind == .rock;
    }

    /// First trunk intersecting a short axe stroke. Use the same tree
    /// positions and radii as the vehicle sweep, including off-centre trees.
    pub fn bladeTrunk(self: *Footing, s: *const Sim, start: [3]f64, span: [3]f64) ?f64 {
        const m = &park.world.get().map;
        const at = m.cellOf(start[0], start[2]);
        self.fill(m, s, at);
        const run = span[0] * span[0] + span[2] * span[2];
        const length = @sqrt(run + span[1] * span[1]);
        var best: ?f64 = null;
        for (0..5) |j| for (0..5) |i| {
            const cx = at.x + @as(i64, @intCast(i)) - 2;
            const cz = at.z + @as(i64, @intCast(j)) - 2;
            if (!m.inBounds(cx, cz)) continue;
            const id = self.rows[self.index(cx, cz)];
            if (id == 0) continue;
            const tree = s.scenery.rows[id - 1];
            if (tree.kind == .rock) continue;
            const x = start[0] - tree.x;
            const z = start[2] - tree.z;
            const radius: f64 = if (tree.kind == .giant) 0.95 else 0.32;
            const offset = x * x + z * z - radius * radius;
            const along = x * span[0] + z * span[2];
            const disc = along * along - run * offset;
            if (disc < 0 or (run < 1e-12 and offset > 0)) continue;
            const t = if (offset <= 0) 0 else (-along - @sqrt(disc)) / run;
            if (t < 0 or t > 1) continue;
            const y = start[1] + span[1] * t;
            if (y < tree.y or y > tree.y + tree.height) continue;
            best = @min(best orelse length, t * length);
        };
        return best;
    }

    // The reserve truck stops at the visible trunk or boulder, which can
    // be offset from the cell centre. Small loose stones are passable.
    pub fn truckClear(self: *Footing, s: *const Sim, from: Position, x: f64, z: f64, sn: f64, cs: f64, half: f64) bool {
        const m = &park.world.get().map;
        const c = m.cellOf(x, z);
        self.fill(m, s, c);
        var cz = c.z - 2;
        while (cz <= c.z + 2) : (cz += 1) {
            var cx = c.x - 2;
            while (cx <= c.x + 2) : (cx += 1) {
                if (!m.inBounds(cx, cz)) continue;
                const id = self.rows[self.index(cx, cz)];
                if (id == 0 and m.treeAt(cx, cz) == 0) continue;
                const center = m.cellCenter(cx, cz);
                const dx = (if (id == 0) center.x else s.scenery.rows[id - 1].x) - x;
                const dz = (if (id == 0) center.z else s.scenery.rows[id - 1].z) - z;
                var radius: f64 = if (m.isGiant(cx, cz)) 0.95 else 0.32;
                if (id != 0 and s.scenery.rows[id - 1].kind == .rock) {
                    const width = forest.obstacleWidth(s.scenery.rows[id - 1]);
                    if (width < 1) continue;
                    radius = width * 0.4;
                }
                if (!clearsObstacle(dx, dz, sn, cs, half, radius, x - from.x, z - from.z, s.owner.driver_yaw)) return false;
            }
        }
        return true;
    }

    fn clear(self: *Footing, s: *const Sim, a: Position, b: *Position) void {
        const m = &park.world.get().map;
        const c = m.cellOf(b.x, b.z);
        self.fill(m, s, c);
        var z = c.z - 2;
        while (z <= c.z + 2) : (z += 1) {
            var x = c.x - 2;
            while (x <= c.x + 2) : (x += 1) {
                if (!m.inBounds(x, z)) continue;
                const i = self.rows[self.index(x, z)];
                if (i == 0) continue;
                const r = s.scenery.rows[i - 1];
                if (r.kind == .rock) {
                    const width = forest.obstacleWidth(r);
                    if (width >= 1) keepOut(a, b, r.x, r.z, width * 0.4 + 0.2);
                } else if (@abs(x - c.x) <= 1 and @abs(z - c.z) <= 1) {
                    keepOut(a, b, r.x, r.z, if (r.kind == .giant) 1.1 else 0.4);
                }
            }
        }
    }
};

/// One axis at a time, so a diagonal cannot clip through a fence corner.
fn allowed(s: *const Sim, from_x: f64, from_z: f64, under_deck: bool, x: f64, z: f64, kind: enum { owner, runner, stock }) bool {
    const m = &park.world.get().map;
    const a = m.cellOf(from_x, from_z);
    if (!m.inBounds(a.x, a.z)) return false;
    const b = m.cellOf(x, z);
    if (!m.inBounds(b.x, b.z)) return false;
    if (s.survival.outpost.truck != null and (m.isBuilt(a.x, a.z) or m.isBuilt(b.x, b.z))) {
        if (@import("../survival/survival_truck.zig").canStep(s, from_x, from_z, x, z)) |ok| return ok;
    }
    if (kind == .runner and (!m.isWalkable(b.x, b.z) or m.isWater(b.x, b.z))) return false;
    if (a.x == b.x and a.z == b.z) return true;
    if (m.isBuilt(b.x, b.z) and !m.isVisitorCell(b.x, b.z)) return false;
    if (kind == .stock and m.isGiant(b.x, b.z)) return false;
    if (m.fenceBetween(a.x, a.z, b.x, b.z) != 0) {
        const vertical = a.x != b.x;
        if (!m.gateBetween(a.x, a.z, b.x, b.z) or s.gates.amount(@intCast(@max(a.x, b.x)), @intCast(@max(a.z, b.z)), vertical) < 0.92) return false;
    }
    if (m.isBridge(b.x, b.z) and !m.isBridge(a.x, a.z)) {
        if (m.isWater(a.x, a.z)) return false;
        const along = m.bridge[m.index(b.x, b.z)] & park.map.BRIDGE_ALONG_Z != 0;
        if (if (along) a.x != b.x else a.z != b.z) return m.isOver(b.x, b.z) and m.isRoad(b.x, b.z);
    }
    if (m.isBridge(a.x, a.z)) {
        const along = m.bridge[m.index(a.x, a.z)] & park.map.BRIDGE_ALONG_Z != 0;
        const side = if (along) a.x != b.x else a.z != b.z;
        if (under_deck) return side or m.isRoad(b.x, b.z);
        if (side and !m.isBridge(b.x, b.z)) return false;
    }
    return true;
}

// The controlled pig uses the same fences and bridge rules, with its
// existing land restrictions and its own gait and swimming controls.
pub fn stockStep(s: *const Sim, from_x: f64, from_z: f64, under_deck: bool, x: f64, z: f64) bool {
    return allowed(s, from_x, from_z, under_deck, x, z, .stock);
}

/// Whether the owner may step from one spot to the other on the ground.
pub fn ownerStep(s: *const Sim, from_x: f64, from_z: f64, x: f64, z: f64) bool {
    return allowed(s, from_x, from_z, false, x, z, .owner);
}

fn axis(s: *const Sim, p: *Position, x: f64, z: f64, runner: bool) bool {
    if (p.x == x and p.z == z) return true;
    if (!allowed(s, p.x, p.z, p.under_deck, x, z, if (runner) .runner else .owner)) return false;
    const m = &park.world.get().map;
    const c = m.cellOf(x, z);
    const along = m.bridgeAt(c.x, c.z) & park.map.BRIDGE_ALONG_Z != 0;
    const here = m.cellOf(p.x, p.z);
    const road_entry = (if (along) c.x != here.x else c.z != here.z) and m.isRoad(c.x, c.z);
    p.under_deck = m.isOver(c.x, c.z) and (p.under_deck or (road_entry and !m.isBridge(here.x, here.z)));
    p.x = x;
    p.z = z;
    return true;
}

pub fn walk(s: *Sim, from: Position, dx: f64, dz: f64, runner: bool) Position {
    if (dx == 0 and dz == 0) return from;
    const pace = share(&park.world.get().map, from, dx, dz);
    var p = from;
    _ = axis(s, &p, from.x + dx * pace, from.z, runner);
    _ = axis(s, &p, p.x, from.z + dz * pace, runner);
    if (p.under_deck or from.under_deck or (p.x == from.x and p.z == from.z)) return p;
    var q = p;
    s.footing.clear(s, from, &q);
    if (q.x == p.x and q.z == p.z) return p;
    // A slide cannot carry the walker through a fence or over a drop.
    p = from;
    if (!axis(s, &p, q.x, p.z, runner) or !axis(s, &p, p.x, q.z, runner)) return from;
    return p;
}

test "terrain slows steep slopes and lets a player escape newly placed scenery" {
    const t = std.testing;
    try t.expectEqual(1, slopeShare(0.2));
    try t.expectApproxEqAbs(@as(f64, 1.0 / 2.1), slopeShare(0.7), 1e-9);
    try t.expectEqual(0.3, slopeShare(3));
    try t.expectEqual(0.6, slopeShare(-2));
    const start = Position{ .x = 2, .z = 3 };
    var slide = Position{ .x = 2.25, .z = 3.1 };
    keepOut(start, &slide, 2.5, 3, 0.4);
    try t.expect(slide.x > 2 and slide.z > 3.1);
    try t.expectApproxEqAbs(@as(f64, 0.4), std.math.hypot(slide.x - 2.5, slide.z - 3), 1e-9);
    var leave = Position{ .x = 2.1, .z = 3 };
    keepOut(start, &leave, 2, 3, 0.4);
    try t.expectEqual(2.1, leave.x);
    keepOut(leave, &slide, slide.x, slide.z, 1.1);
    try t.expect(std.math.hypot(leave.x - slide.x, leave.z - slide.z) < 1e-8);
}

/// A boulder may have been added under a parked truck. Reject any
/// new overlap, but let the driver back out of an existing one.
fn clearsObstacle(dx: f64, dz: f64, sn: f64, cs: f64, half: f64, radius: f64, move_x: f64, move_z: f64, old_yaw: f64) bool {
    if (@abs(dx * cs - dz * sn) >= half + radius or @abs(dx * sn + dz * cs) >= 2.2 + radius) return true;
    const x = dx + move_x;
    const z = dz + move_z;
    if (@abs(x * @cos(old_yaw) - z * @sin(old_yaw)) >= half + radius or
        @abs(x * @sin(old_yaw) + z * @cos(old_yaw)) >= 2.2 + radius) return false;
    return dx * dx + dz * dz > x * x + z * z;
}

test "a station truck can retreat from an existing overlap without crossing a new one" {
    const check = std.testing.expect;
    try check(clearsObstacle(0, 2.01, 0, 1, 1, 0.5, 0, -0.01, 0));
    try check(!clearsObstacle(0, 1.99, 0, 1, 1, 0.5, 0, 0.01, 0));
    try check(!clearsObstacle(0, 2.69, 0, 1, 1, 0.5, 0, 0.02, 0));
    try check(clearsObstacle(0, 2.72, 0, 1, 1, 0.5, 0, -0.02, 0));
}
