//! A deliberate single press may lift a fence or demolish a lot. The
//! rectangular brush always sends the protected landscape command instead.
const std = @import("std");
const park = @import("park");
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const Edge = @import("../../world/edit_fence.zig").Edge;
const lots = @import("../../game/buildings/building_records.zig");
const geo = @import("../../presentation/rendering/mesh.zig");
const tools = @import("build_tools.zig");

pub const Target = union(enum) {
    fence: Edge,
    building: struct { id: u32, site: lots.Site, size: [2]u16, kind: u16, height: f32 },

    pub fn pick(s: *const Sim, point: geo.Vec) ?Target {
        const map = &park.world.get().map;
        const at = map.cellOf(point[0], point[2]);
        if (!map.inBounds(at.x, at.z)) return null;
        // ParkMap.fence_edge_near tries the horizontal edge first. A
        // click near a fence on the edge of a building lifts only the fence.
        if (@import("../../game/visitors/visitor_fence.zig").near(s, point[0], point[2], 0.7, .bulldoze)) |edge| return .{ .fence = edge };
        const data = if (s.catalog) |*c| c.data() else return null;
        const id = s.buildings.at(data, @intCast(at.x), @intCast(at.z)) orelse return null;
        const lot = s.buildings.get(id).?;
        const kind = lot.definition(data).kind;
        // Survival structures cost timber and go through their own camp
        // controls. Older reserves may still hold a
        // livestock feeder, which the player can remove.
        if (s.isReserve() and kind != .feeder) return null;
        const row = @import("../../presentation/building_visual.zig").styled(lot.definition(data), lot.site.x, lot.site.z, lot.site.rotation, map.cellSize(), 0, lot.ready <= s.time.tick, lot.food_theme);
        return .{ .building = .{ .id = id, .site = lot.site, .size = lot.size(data), .kind = lot.kind, .height = row.height } };
    }

    pub fn submit(self: Target, s: *Sim) !void {
        switch (self) {
            .building => |b| {
                const lot = s.buildings.get(b.id) orelse return error.BuildingGone;
                if (!std.meta.eql(lot.site, b.site)) return error.BuildingMoved;
                try s.submit(.{ .demolish = b.id });
            },
            .fence => |f| try s.submit(.{ .bulldoze = .{ .x = @intCast(f.x), .z = @intCast(f.z), .edge = f.axis } }),
        }
    }

    pub fn hint(self: Target, s: *const Sim, buf: []u8) ![]const u8 {
        return switch (self) {
            .building => |b| try std.fmt.bufPrint(buf, "Right-click to remove {s}.", .{s.catalog.?.data().buildings[b.kind].name}),
            .fence => "Right-click to remove this fence section.",
        };
    }

    pub fn draw(self: Target, mesh: *geo.Mesh, map: *const park.map.Map) !void {
        const red = 0xc8462d;
        switch (self) {
            .building => |b| {
                try tools.outline(mesh, map, b.site, b.size, red, .none);
                // A low perimeter can disappear beneath the eaves. Carry a
                // red cross over the roof so the whole lot stays visible.
                const x = @as(f32, @floatFromInt(b.site.x));
                const z = @as(f32, @floatFromInt(b.site.z));
                const width = @as(f32, @floatFromInt(b.size[0]));
                const depth = @as(f32, @floatFromInt(b.size[1]));
                const cell: f32 = @floatCast(map.cellSize());
                const y: f32 = @floatCast(map.cellHeight(b.site.x, b.site.z) + b.height + 0.1);
                try mesh.tube(.{ x * cell, y, z * cell }, .{ (x + width) * cell, y, (z + depth) * cell }, 0.1, 0.1, 5, red);
                try mesh.tube(.{ x * cell, y, (z + depth) * cell }, .{ (x + width) * cell, y, z * cell }, 0.1, 0.1, 5, red);
            },
            .fence => |e| {
                const x: i64 = @intCast(e.x);
                const z: i64 = @intCast(e.z);
                const dx: i64 = @intFromBool(e.axis == .x);
                const dz: i64 = @intFromBool(e.axis == .z);
                const cell: f32 = @floatCast(map.cellSize());
                const y1: f32 = @floatCast(@max(map.levelAt(x, z), map.cornerHeight(x, z)));
                const y2: f32 = @floatCast(@max(map.levelAt(x, z), map.cornerHeight(x + dx, z + dz)));
                const first = geo.Vec{ @as(f32, @floatFromInt(x)) * cell, y1, @as(f32, @floatFromInt(z)) * cell };
                const last = geo.Vec{ @as(f32, @floatFromInt(x + dx)) * cell, y2, @as(f32, @floatFromInt(z + dz)) * cell };
                const up = geo.Vec{ 0, 4, 0 };
                const a = geo.add(first, up);
                const b = geo.add(last, up);
                try mesh.tube(first, a, 0.09, 0.09, 5, red);
                try mesh.tube(last, b, 0.09, 0.09, 5, red);
                try mesh.tube(a, b, 0.09, 0.09, 5, red);
                try mesh.tube(first, b, 0.08, 0.08, 5, red);
                try mesh.tube(last, a, 0.08, 0.08, 5, red);
            },
        }
    }
};
