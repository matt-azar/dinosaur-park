//! BuildTool.gate_pick. The cursor chooses a fence and favors the two
//! panels nearest the contact point. The edit still validates both panels.
const park = @import("park");
const fence = @import("../../world/edit_fence.zig");
const Edge = fence.Edge;
const Action = @import("../../world/edit.zig").Action;
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const inspector = @import("../../game/visitors/visitor_fence.zig");
const Vec = @import("../../presentation/rendering/mesh.zig").Vec;

fn neighbor(e: Edge, n: usize, next: bool) ?Edge {
    var other = e;
    const value = if (e.axis == .x) &other.x else &other.z;
    if (next) {
        if (value.* + 1 >= n) return null;
        value.* += 1;
    } else {
        if (value.* == 0) return null;
        value.* -= 1;
    }
    return other;
}

fn leaves(e: Edge, count: u16, lift: bool) Action {
    return .{ .tool = if (lift) .ungate else .gate, .x = @intCast(e.x), .z = @intCast(e.z), .axis = e.axis, .length = count };
}

fn manual(s: *const Sim, e: Edge) bool {
    const part = inspector.section(s, @intCast(e.id())) orelse return false;
    return part.gate and part.hp > 0;
}

fn usable(s: *const Sim, e: Edge, high: bool) bool {
    const part = inspector.section(s, @intCast(e.id())) orelse return false;
    if (part.hp <= 0 or part.gate or part.high != high) return false;
    const m = &park.world.get().map;
    var through: u8 = park.map.ROAD | park.map.TRACK;
    for (e.cells(@intCast(m.n))) |maybe| {
        const i = maybe orelse return false;
        if (m.flags[i] & (park.map.BUILT | park.map.WATER) != 0 or m.bridge[i] != 0) return false;
        through &= m.flags[i];
    }
    return through == 0;
}

pub fn pick(s: *const Sim, pos: Vec) ?Action {
    const e = inspector.near(s, pos[0], pos[2], 1.2, .bulldoze) orelse return null;
    const m = &park.world.get().map;
    const n: usize = @intCast(m.n);
    const part = inspector.section(s, @intCast(e.id())) orelse return null;
    if (part.gate) {
        // Keep the fence, and stop before the automatic road or track
        // crossing which must continue to admit park vehicles.
        var first = e;
        while (neighbor(first, n, false)) |prev| {
            if (!manual(s, prev)) break;
            first = prev;
        }
        var last = e;
        while (neighbor(last, n, true)) |next| {
            if (!manual(s, next)) break;
            last = next;
        }
        return leaves(first, @intCast((last.x - first.x) + (last.z - first.z) + 1), true);
    }
    const along = if (e.axis == .x) pos[0] / m.cellSize() - @as(f64, @floatFromInt(e.x)) else pos[2] / m.cellSize() - @as(f64, @floatFromInt(e.z));
    var fallback: ?Edge = null;
    for ([_]bool{ along >= 0.5, along < 0.5 }) |next| {
        const other = neighbor(e, n, next) orelse continue;
        const first = if (next) e else other;
        if (fallback == null) fallback = first;
        if (usable(s, other, part.high) and usable(s, e, part.high)) return leaves(first, fence.gate_width, false);
    }
    return leaves(fallback orelse return null, fence.gate_width, false);
}
