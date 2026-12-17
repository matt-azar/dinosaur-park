//! Install the authored layout before opening the park. One ordinary
//! landscape publication rebuilds the roads, scenery, regions and feeders.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Step = @import("scenarios/list.zig").Step;
const records = @import("../buildings/building_records.zig");
const site = @import("../buildings/building_site.zig");
const fence = @import("../../world/edit_fence.zig");
const Draft = @import("../../world/edit.zig").Draft;

fn level(d: *Draft, x: u16, z: u16, w: u16, h: u16) !void {
    try d.paint(.{ .tool = .clear, .x = x, .z = z, .width = w, .depth = h });
    try d.paint(.{ .tool = .level, .x = x, .z = z, .width = w, .depth = h, .amount = 1.8 });
}

fn pond(d: *Draft, x: u16, z: u16, radius: f32) void {
    const g = &d.grid;
    const r: usize = @intFromFloat(@ceil(radius));
    for (z - r..z + r + 1) |cz| for (x - r..x + r + 1) |cx| {
        const dx = @as(f32, @floatFromInt(cx)) - @as(f32, @floatFromInt(x));
        const dz = @as(f32, @floatFromInt(cz)) - @as(f32, @floatFromInt(z));
        const k = std.math.clamp(radius + 0.5 - @sqrt(dx * dx + dz * dz), 0, 1);
        const h = &g.heights[cz * (g.h.n + 1) + cx];
        h.* += (-1.4 - h.*) * k;
    };
    g.updateWater();
}

fn building(s: *Simulation, d: *Draft, key: []const u8, x: u16, z: u16, near_path: bool) !void {
    const data = s.catalog.?.data();
    const kind = try records.typeIndex(data, key);
    const b = &data.buildings[kind];
    var ring: i32 = 0;
    const limit: i32 = if (b.kind == .entrance) 0 else 8;
    while (ring <= limit) : (ring += 1) {
        var dz = -ring;
        while (dz <= ring) : (dz += 1) {
            var dx = -ring;
            while (dx <= ring) : (dx += 1) {
                if (@max(@abs(dx), @abs(dz)) != ring or x + dx < 0 or z + dz < 0 or x + dx >= d.grid.h.n or z + dz >= d.grid.h.n) continue;
                for (0..4) |turn| {
                    const loc = records.Site{ .x = @intCast(x + dx), .z = @intCast(z + dz), .rotation = @intCast(turn) };
                    if (near_path) {
                        const i = site.front(d.grid.h.n, b, loc);
                        if (i < 0 or d.grid.path[@intCast(i)] == 0) continue;
                    }
                    site.place(&d.grid, b, loc) catch |err| switch (err) {
                        error.OutOfMemory => return err,
                        else => continue,
                    };
                    _ = try s.buildings.add(s.allocator, data, kind, loc, 0);
                    s.buildings.rows.items[s.buildings.rows.items.len - 1].ready = 0;
                    return;
                }
            }
        }
    }
    return error.ExerciseSiteBlocked;
}

fn resident(s: *Simulation, key: []const u8, x: u16, z: u16, growth: f64, hunger: ?f64) !void {
    const pop = &s.population.?;
    const data = s.catalog.?.data();
    var ring: i32 = 0;
    while (ring <= 6) : (ring += 1) {
        var dz = -ring;
        while (dz <= ring) : (dz += 1) {
            var dx = -ring;
            while (dx <= ring) : (dx += 1) {
                if (@max(@abs(dx), @abs(dz)) != ring or !park.world.get().map.inBounds(x + dx, z + dz)) continue;
                const h = @import("../dinosaurs/hatch.zig").spawn(pop, data, .{ .species = key, .x = @intCast(x + dx), .z = @intCast(z + dz) }) catch |err| switch (err) {
                    error.HatchSiteBlocked, error.ExhibitRequired, error.HatchSiteOccupied => continue,
                    else => return err,
                };
                const row = pop.herd.kernel.dinoRow(h.index);
                row.age = row.grow * growth;
                row.growth = growth;
                row.shown = growth;
                if (hunger) |amount| row.hunger = amount;
                pop.herd.plans[h.index].growth.resize(row);
                return;
            }
        }
    }
    return error.NoExerciseAnimalSite;
}

pub fn install(s: *Simulation, steps: []const Step) !void {
    const n = s.scenario.definition().size;
    try @import("scenarios/plan.zig").validate(steps, n);
    const half: i16 = @intCast(n / 2);
    const cx: u16 = @intCast(half);
    var draft = try Draft.init(s);
    defer draft.deinit();
    for (steps) |act| switch (act) {
        .street => try level(&draft, cx - 22, 8, 46, 38),
        .flat => |r| try level(&draft, @intCast(half + r.x), r.z, @intCast(r.east - r.x), r.north - r.z),
        .pond => |r| pond(&draft, @intCast(half + r.x), r.z, r.radius),
        else => {},
    };
    for (steps) |act| switch (act) {
        .street, .entrance => {
            try building(s, &draft, "entrance", cx - 2, 6, false);
            if (act == .street) try draft.paint(.{ .tool = .path, .x = cx, .z = 12, .depth = 30 });
        },
        .path, .road => |r| {
            const route = @import("../../world/edit_line.zig").Line{
                .tool = if (act == .path) .path else .road,
                .x = @intCast(half + r.x),
                .z = r.z,
                .to_x = @intCast(half + r.east),
                .to_z = r.north,
            };
            if (act == .path and (r.x == r.east or r.z == r.north)) {
                try draft.paint(.{ .tool = .path, .x = @min(route.x, route.to_x), .z = @min(route.z, route.to_z), .width = 1 + @abs(r.east - r.x), .depth = 1 + @max(r.north, r.z) - @min(r.north, r.z) });
            } else if (r.x != r.east and @abs(r.east - r.x) == @max(r.north, r.z) - @min(r.north, r.z)) {
                // Main._line advances both axes together on a diagonal.
                for (0..1 + @abs(r.east - r.x)) |i| {
                    const k: u16 = @intCast(i);
                    var point = route;
                    point.x = if (r.east > r.x) route.x + k else route.x - k;
                    point.z = if (r.north > r.z) route.z + k else route.z - k;
                    point.to_x = point.x;
                    point.to_z = point.z;
                    _ = try point.lay(&draft.grid);
                }
            } else _ = try route.lay(&draft.grid);
        },
        .fence => |r| {
            for ([_]u16{ r.z, r.north }) |z| try fence.apply(&draft.grid, .fence, .x, @intCast(half + r.x), z, @intCast(r.east - r.x));
            for ([_]i16{ r.x, r.east }) |x| try fence.apply(&draft.grid, .fence, .z, @intCast(half + x), r.z, r.north - r.z);
        },
        else => {},
    };
    for (steps) |act| if (act == .lot) {
        const lot = act.lot;
        try building(s, &draft, lot.kind, @intCast(half + lot.x), lot.z, lot.near_path);
    };
    for (s.buildings.rows.items) |lot| if (s.catalog.?.data().buildings[lot.kind].kind == .entrance) {
        s.buildings.open = true;
        break;
    };
    s.buildings.reschedule(0);
    {
        // Feeder installation needs both the old and new lot tables.
        const built = s.buildings;
        s.buildings = .{};
        defer s.buildings = built;
        // An empty layout is a useful blank canvas in the island editor.
        draft.publishWith(s, &built) catch |err| if (err != error.NoChange) return err;
    }
    for (steps) |act| if (act == .group) {
        const g = act.group;
        for (0..g.n) |i| try resident(s, g.species, @as(u16, @intCast(half + g.x)) + @as(u16, @intCast(i % 3)) * 2, g.z + @as(u16, @intCast(i / 3)) * 2, g.growth, g.hunger);
    };
    // The escapees retain their original homes. Remove the side of the
    // enclosure only after placing the animals in the intact exhibit.
    for (steps) |act| if (act == .gap) {
        const gap = act.gap;
        var breach = try Draft.init(s);
        defer breach.deinit();
        for (gap.z..gap.end) |z| {
            const edge = fence.Edge{ .axis = .z, .x = @intCast(half + gap.x), .z = z };
            if (edge.hp(&breach.grid).* <= 0) return error.NoFenceAtGap;
            edge.hp(&breach.grid).* = @import("../staff/operation_fence.zig").destroyed;
        }
        try breach.publish(s);
    };
    @import("../buildings/construction.zig").refreshStock(s);
}
