//! BuildTool's single-cell priority and area clearing. Buildings always
//! require an explicit demolish command, even for a one-cell drag.
const std = @import("std");
const Simulation = @import("../game/simulation/simulation.zig").Simulation;
const Draft = @import("edit.zig").Draft;
const fence = @import("edit_fence.zig");
const transport = @import("edit_transport.zig");
const site = @import("../game/buildings/building_site.zig");

pub const Bulldoze = struct {
    x: u16,
    z: u16,
    width: u16 = 1,
    depth: u16 = 1,
    edge: ?fence.Axis = null,
    disc: ?@import("paint.zig").Disc = null,

    pub fn apply(self: Bulldoze, s: *Simulation) !void {
        var draft = try Draft.init(s);
        defer draft.deinit();
        const g = &draft.grid;
        const n: usize = g.h.n;
        const w: usize = self.width;
        const d: usize = self.depth;
        if (self.edge) |axis| {
            if (w != 1 or d != 1) return error.InvalidEditBounds;
            try fence.apply(g, .remove_fence, axis, self.x, self.z, 1);
            return draft.publish(s);
        }
        const x: usize = self.x;
        const z: usize = self.z;
        if (w == 0 or d == 0 or x + w > n or z + d > n) return error.InvalidEditBounds;
        const area = w > 1 or d > 1 or self.disc != null;

        // Public paths in the Grand Garden and a gate under construction
        // belong to their lots even before the entrances go live in MAP1.
        var protected = try std.DynamicBitSet.initEmpty(g.arena.allocator(), n * n);
        if (s.catalog) |*catalog| {
            const data = catalog.data();
            for (s.buildings.rows.items) |entry| {
                const b = entry.definition(data);
                if (b.kind == .entrance) {
                    const door = site.front(n, b, entry.site);
                    if (door >= 0) protected.set(@intCast(door));
                }
                if (!b.walks) continue;
                const size = entry.size(data);
                for (entry.site.z..entry.site.z + size[1]) |row| {
                    const first = row * n + entry.site.x;
                    protected.setRangeValue(.{ .start = first, .end = first + size[0] }, true);
                }
            }
        }
        if (area) {
            try fence.eraseArea(g, x, z, w, d, self.disc);
            // Remove whole pieces before lifting any decks. In particular
            // an overpass protects the road underneath from this stroke.
            try transport.removePieces(g, .remove_track, x, z, w, d, true, self.disc);
            try transport.removePieces(g, .remove_road, x, z, w, d, true, self.disc);
        }
        for (z..z + d) |cz| {
            for (x..x + w) |cx| {
                if (self.disc) |disc| if (!disc.contains(cx, cz)) continue;
                const i = cz * n + cx;
                if (g.built[i] != 0 or protected.isSet(i) or g.h.entrance == i or g.h.entrance2 == i) continue;
                g.tree[i] = 0;
                draft.changed[i] = .{ .op = .clear };
                if (g.bollard[i] != 0 and !area) {
                    g.bollard[i] = 0;
                } else if (g.bridge[i] != 0) {
                    try transport.removeBridge(g, i);
                } else if (g.track[i] != 0) {
                    try transport.apply(g, .remove_track, cx, cz, 1, 1);
                } else if (g.path[i] != 0) {
                    try transport.apply(g, .remove_path, cx, cz, 1, 1);
                } else if (!area and g.road[i] != 0) {
                    try transport.apply(g, .remove_road, cx, cz, 1, 1);
                }
            }
        }
        try draft.publish(s);
    }
};
