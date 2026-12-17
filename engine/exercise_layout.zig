//! Install the authored layout before opening the park. One ordinary
//! landscape publication rebuilds the roads, scenery, regions and feeders.
const std = @import("std");
const park = @import("park");
const Simulation = @import("simulation.zig").Simulation;
const Step = @import("scenarios/list.zig").Step;
const records = @import("building_records.zig");
const site = @import("building_site.zig");
const fence = @import("edit_fence.zig");
const Draft = @import("edit.zig").Draft;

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
                if (@max(@abs(dx), @abs(dz)) != ring or x + dx < 0 or z + dz < 0) continue;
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

fn adult(s: *Simulation, key: []const u8, x: u16, z: u16, hunger: ?f64) !void {
    const pop = &s.population.?;
    const data = s.catalog.?.data();
    var ring: i32 = 0;
    while (ring <= 6) : (ring += 1) {
        var dz = -ring;
        while (dz <= ring) : (dz += 1) {
            var dx = -ring;
            while (dx <= ring) : (dx += 1) {
                if (@max(@abs(dx), @abs(dz)) != ring) continue;
                const h = @import("hatch.zig").spawn(pop, data, .{ .species = key, .x = @intCast(x + dx), .z = @intCast(z + dz) }) catch |err| switch (err) {
                    error.HatchSiteBlocked, error.ExhibitRequired, error.HatchSiteOccupied => continue,
                    else => return err,
                };
                const row = pop.herd.kernel.dinoRow(h.index);
                row.age = row.grow;
                row.growth = 1;
                row.shown = 1;
                if (hunger) |amount| row.hunger = amount;
                pop.herd.plans[h.index].growth.resize(row);
                return;
            }
        }
    }
    return error.NoExerciseAnimalSite;
}

pub fn install(s: *Simulation, steps: []const Step) !void {
    const n = s.scenario.id.definition().size;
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
        .path => |r| try draft.paint(.{ .tool = .path, .x = @intCast(half + r.x), .z = r.z, .width = @intCast(1 + r.east - r.x), .depth = 1 + r.north - r.z }),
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
    s.buildings.open = true;
    s.buildings.reschedule(0);
    {
        // Feeder installation needs both the old and new lot tables.
        const built = s.buildings;
        s.buildings = .{};
        defer s.buildings = built;
        try draft.publishWith(s, &built);
    }
    for (steps) |act| if (act == .group) {
        const g = act.group;
        for (0..g.n) |i| try adult(s, g.species, @as(u16, @intCast(half + g.x)) + @as(u16, @intCast(i % 3)) * 2, g.z + @as(u16, @intCast(i / 3)) * 2, g.hunger);
    };
    // The escapees retain their original homes. Remove the side of the
    // enclosure only after placing the animals in the intact exhibit.
    for (steps) |act| if (act == .gap) {
        const gap = act.gap;
        var breach = try Draft.init(s);
        defer breach.deinit();
        for (gap.z..gap.end) |z| {
            const edge = fence.Edge{ .axis = .z, .x = @intCast(half + gap.x), .z = z };
            edge.hp(&breach.grid).* = @import("operation_fence.zig").destroyed;
        }
        try breach.publish(s);
    };
    @import("construction.zig").refreshStock(s);
}
