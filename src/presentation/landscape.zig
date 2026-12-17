//! The rock under the brush uses the same seeded shape, yaw, scale and
//! fractional ground contact as the SCN1 row committed by an edit.
const park = @import("park");
const forest = @import("../world/generation/forest.zig");
const Simulation = @import("../game/simulation/simulation.zig").Simulation;
const Selection = @import("edit.zig").Selection;
const Mesh = @import("rendering/mesh.zig").Mesh;
const Library = @import("models.zig").Library;

// Free reserve editing does not pass through the park's paid quote.
fn occupied(m: *const park.map.Map, s: *const Simulation, pick: *const Selection) bool {
    const i = m.index(pick.x, pick.z);
    if (m.tree[i] != 0 or m.bridge[i] != 0 or
        m.flags[i] & (park.map.BUILT | park.map.PATH | park.map.TRACK | park.map.ROAD) != 0) return true;
    for (s.scenery.rows) |row| {
        if (row.kind != .rock) continue;
        const cell = m.cellOf(row.x, row.z);
        if (cell.x == pick.x and cell.z == pick.z) return true;
    }
    return false;
}

pub fn previewRock(mesh: *Mesh, models: ?*Library, s: *const Simulation, pick: *Selection) !void {
    const m = &park.world.get().map;
    if (pick.feedback == .rejected or !m.hasHeights()) return;
    if ((s.isReserve() or s.economy == null or s.catalog == null) and occupied(m, s, pick)) {
        pick.feedback = .{ .rejected = "SceneryBlocked" };
        return;
    }
    const a = pick.action();
    const row = forest.rockRow(s.input.seed, @intCast(m.n), m.cellSize(), m.field.heights, m.index(a.x, a.z), a.shape, a.size);
    if (models) |lib| try lib.previewLot(row) else try @import("landmarks.zig").addPark(mesh, &.{row});
}
