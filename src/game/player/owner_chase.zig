//! Shared helicopter view geometry. The gun must also use the lifted
//! sightline when looking over a short building beside the pad.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const Cell = park.map.Cell;

pub const flight_height = 2.2;

/// Skyward padding for a roof. The flight pad itself is open and never
/// pulls the camera into the cabin. Only called on occupied cells.
pub fn roof(s: *const Sim, cell: Cell) f64 {
    const data = s.catalog.?.data();
    const lot = s.buildings.at(data, @intCast(cell.x), @intCast(cell.z)) orelse return 7;
    if (s.buildings.get(lot).?.definition(data).kind == .helipad) return 0;
    return @max(7, roofHeight(s, lot));
}
/// How tall a building's mesh stands over its ground, as drawn.
pub fn roofHeight(s: *const Sim, lot: anytype) f64 {
    const data = s.catalog.?.data();
    const entry = s.buildings.get(lot).?;
    const def = entry.definition(data);
    return if (entry.food_theme != .juniper and @import("../buildings/venue_design.zig").themed(def.id))
        entry.food_theme.height(def.id)
    else
        @import("content").roof_heights.juniper.get(def.id) orelse 3.6;
}

fn crown(m: *const park.map.Map, cell: Cell) bool {
    const x = cell.x;
    const z = cell.z;
    return m.treeAt(x, z) != 0 or m.treeAt(x - 1, z) != 0 or m.treeAt(x + 1, z) != 0 or
        m.treeAt(x, z - 1) != 0 or m.treeAt(x, z + 1) != 0;
}

/// Preserve the length of the boom. Closer to the ground, follow the
/// highest obstacle along the backward ray. Once aloft only hills and
/// water can obscure the aircraft, avoiding jumps above a forest.
pub fn flight(s: *const Sim, head: [3]f64, yaw: f64, pitch: f64, boom: f64) f64 {
    if (boom < 0.64) return pitch;
    const m = &park.world.get().map;
    const low = head[1] <= m.groundY(head[0], head[2]) + 6;
    const here = m.cellOf(head[0], head[2]);
    const sn = -@sin(yaw);
    const cs = -@cos(yaw);
    var angle = pitch;
    var last = park.map.NO_CELL;
    var obstacle: f64 = 0;
    var run: f64 = 0.45;
    while (true) : (run += 0.45) {
        const span = boom * @cos(angle);
        const d = @min(run, span);
        const x = head[0] + sn * d;
        const z = head[2] + cs * d;
        const cell = m.cellOf(x, z);
        if (low and !cell.eql(last)) {
            last = cell;
            obstacle = 0;
            if (!cell.eql(here) and m.inBounds(cell.x, cell.z)) {
                if (m.isBuilt(cell.x, cell.z)) obstacle = roof(s, cell);
                if (crown(m, cell)) obstacle = @max(obstacle, 9);
            }
        }
        const top = @max(m.groundY(x, z) + obstacle, m.waterY(x, z));
        const rise = top + 0.4 - head[1];
        if (rise > d * @tan(angle)) angle = @min(1.46, std.math.atan2(rise, d));
        if (run >= span) break;
    }
    return angle;
}
