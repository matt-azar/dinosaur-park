//! Keep the footprint local. A step may take trees and multiple fence
//! sections, but publishes just one replacement map. Normal operations
//! own building repairs, guest emergencies and animal carcasses.
const std = @import("std");
const park = @import("park");
const g = park.guests;
const sp = park.spatial;
const Edge = @import("../../world/edit_fence.zig").Edge;
const Sim = @import("../simulation/simulation.zig").Simulation;
const Moby = @import("moby.zig").Moby;
const incident = @import("plot_incident.zig");
const Draft = @import("../../world/edit.zig").Draft;
const visitors = @import("../visitors/visitor_records.zig");
fn distance(m: *const Moby, x: f64, z: f64) f64 {
    const dx = x - m.x;
    const dz = z - m.z;
    return dx * dx + dz * dz;
}
fn landscape(s: *Sim, opening: bool) !void {
    const m = &s.story.moby;
    const grid = &park.world.get().map;
    const cell = grid.cellOf(m.x, m.z);
    const reach: i64 = @intFromFloat(@ceil((if (opening) @as(f64, 7.2) else 3.0) / grid.cellSize()) + 1);
    var draft: ?Draft = null;
    defer if (draft) |*d| d.deinit();
    var damaged: [512]Edge = undefined;
    var n: usize = 0;
    var trees: u32 = 0;
    var z = @max(0, cell.z - reach);
    while (z <= @min(grid.n - 1, cell.z + reach)) : (z += 1) {
        var x = @max(0, cell.x - reach);
        while (x <= @min(grid.n - 1, cell.x + reach)) : (x += 1) {
            const p = grid.cellCenter(x, z);
            const close = distance(m, p.x, p.z) <= 1.8 * 1.8;
            if (close and grid.treeAt(x, z) != 0) {
                if (draft == null) draft = try Draft.init(s);
                try draft.?.paint(.{ .tool = .clear, .x = @intCast(x), .z = @intCast(z) });
                trees += 1;
            }
            if (!close and !opening) continue;
            const cx: usize = @intCast(x);
            const cz: usize = @intCast(z);
            for ([_]Edge{ .{ .x = cx, .z = cz, .axis = .x }, .{ .x = cx, .z = cz + 1, .axis = .x }, .{ .x = cx, .z = cz, .axis = .z }, .{ .x = cx + 1, .z = cz, .axis = .z } }) |edge| {
                const plane = if (edge.axis == .x) grid.fence_h else grid.fence_v;
                if (n == damaged.len or plane[edge.index(@intCast(grid.n))] == park.map.FENCE_NONE) continue;
                const q = incident.point(edge);
                if (!(close and m.fences + n < m.fence_cap) and !(opening and distance(m, q[0], q[1]) < 7.2 * 7.2)) continue;
                if (draft == null) draft = try Draft.init(s);
                const hp = edge.hp(&draft.?.grid);
                if (hp.* <= 0) continue;
                hp.* = @import("../staff/operation_fence.zig").destroyed;
                damaged[n] = edge;
                n += 1;
            }
        }
    }
    if (draft) |*d| {
        try d.breach(s);
        m.trees += trees;
        m.fences += @intCast(n);
        if (n != 0) {
            m.arrived = true;
            s.ops.fences.graph = null;
            for (damaged[0..n]) |e| s.events.emit(.{ .tick = s.time.tick, .kind = .fence_broken, .value = e.id(), .detail = @tagName(e.axis) });
        }
    }
}
fn buildings(s: *Sim) void {
    const m = &s.story.moby;
    const data = s.catalog.?.data();
    const size = park.world.get().map.cellSize();
    for (s.buildings.rows.items) |*e| {
        const span = e.size(data);
        const left = @as(f64, @floatFromInt(e.site.x)) * size;
        const top = @as(f64, @floatFromInt(e.site.z)) * size;
        const right = left + @as(f64, @floatFromInt(span[0])) * size;
        const bottom = top + @as(f64, @floatFromInt(span[1])) * size;
        if (distance(m, std.math.clamp(m.x, left, right), std.math.clamp(m.z, top, bottom)) > 9) continue;
        m.arrived = true;
        if (m.buildings >= 5 or e.ready > s.time.tick or e.broken or !e.canBreak(data) or s.ops.repairing(e.id)) continue;
        e.broken = true;
        m.buildings += 1;
        @import("../staff/dispatch.zig").breakdown(s, e.*);
    }
}
fn dinosaurs(s: *Sim) !void {
    const ai = @import("../dinosaurs/behavior.zig");
    const m = &s.story.moby;
    const herd = &s.population.?.herd;
    var turn: ai.Turn = .{ .batch = herd };
    var lost = false;
    for (herd.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = herd.kernel.dinoRow(i);
        if (d.has(sp.DEAD | sp.CARRIED) or @import("moby_route.zig").rex(s, i)) continue;
        const d2 = distance(m, d.x, d.z);
        const reach = 3 + d.girth * 0.5;
        if (m.dinosaurs < m.dino_cap and d2 < reach * reach) {
            if (@import("../dinosaurs/dino_damage.zig").hurt(herd, i, 1e6, null)) {
                m.dinosaurs += 1;
                m.arrived = true;
                lost = true;
            }
        } else if (d2 < 45 * 45 and ai.state(d) != .sleep and ai.state(d) != .flee and turn.searches != 0) {
            // Titan._trample rolls once per animal. Keep the escape on
            // the animal's bank, including after Moby tears a gap.
            var rng = park.rng.at(park.world.get().seed, @intFromFloat(d.number), s.time.tick, 0x746974616e);
            if (rng.float() >= 0.2 or herd.plans[i].wild.airborne) continue;
            const region = park.animals.Ground.now().regionOf(d.x, d.z);
            if (region < 0) continue;
            var r = ai.Routine.init(&turn, i, region, s.time.tick);
            _ = try @import("../dinosaurs/herd.zig").fleeFrom(&r, m.x, m.z);
        }
    }
    if (lost) @import("../buildings/construction.zig").refreshStock(s);
    var rng = park.world.get().random(m.visits, 0x7363617265);
    if (rng.float() < 0.2) herd.kernel.scareNear(m.x, 0, m.z, 45, 6);
}
fn guests(s: *Sim) !void {
    const m = &s.story.moby;
    if (m.guests >= 8) return;
    var people: [8]visitors.Handle = undefined;
    var n: usize = 0;
    outer: for (s.visits.parties.items) |*party| {
        for (party.people()) |person| {
            const r = person.row(&s.visitors);
            if (g.int(r[g.FLAGS]) & g.HIDDEN != 0 or r[g.STATE] == g.S_RIDE or distance(m, r[g.SX], r[g.SZ]) > 2.4 * 2.4) continue;
            people[n] = person.handle;
            n += 1;
            if (n >= people.len - m.guests) break :outer;
        }
    }
    for (people[0..n]) |handle| {
        if (!try @import("../staff/operations.zig").emergency(s, handle, .mauled)) continue;
        m.guests += 1;
        m.arrived = true;
    }
}
pub fn trample(s: *Sim, opening: bool) !void {
    try landscape(s, opening);
    buildings(s);
    try dinosaurs(s);
    try guests(s);
}
