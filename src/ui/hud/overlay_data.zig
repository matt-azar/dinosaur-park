//! Map overlays read the same crowd grid, guest memories, receipts and
//! sight lines as the simulation. None of the map controls advance time.
const std = @import("std");
const park = @import("park");
const sp = park.spatial;
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const Data = @import("../../integration/catalog.zig").Data;
const Service = @import("../../integration/catalog.zig").Service;
const venues = @import("../../game/visitors/visitor_outings.zig");
const viewing = @import("../../game/visitors/visitor_viewing.zig");
const records = @import("../../game/buildings/building_records.zig");
const shapes = @import("overlay_shapes.zig");
const Point = shapes.Point;
const f = shapes.f;
const both = shapes.both;
const Sheet = shapes.Sheet;
const red = 0xef604b;
const yellow = 0xf9d95a;
const green = 0x54ef82;
const blue = 0x68baff;
const white = shapes.white;
const ink = 0x2b231d;

fn blend(from: u32, to: u32, t: f32) u32 {
    var result: u32 = 0;
    inline for ([_]u5{ 0, 8, 16 }) |shift| {
        const a = f((from >> shift) & 255);
        const b = f((to >> shift) & 255);
        result |= @as(u32, @intFromFloat(@round(std.math.lerp(a, b, t)))) << shift;
    }
    return result;
}

pub fn center(data: *const Data, e: records.Entry) Point {
    const size = e.size(data);
    return .{ f(e.site.x) + 0.5 * f(size[0]), f(e.site.z) + 0.5 * f(size[1]) };
}

pub fn crowds(s: *const Sim, sheet: Sheet) !usize {
    // The simulation samples before arrivals. A paused game or a fresh
    // reload may not yet have a sampled grid. Count live rows here too.
    if (s.visits.parties.items.len == 0) return 0;
    const side = venues.blocksPerSide();
    const max_side = 1024 / venues.block_side;
    var counts: [max_side * max_side]u16 = undefined;
    const grid = counts[0 .. side * side];
    venues.countBlocks(s, side, grid);
    var drawn: usize = 0;
    const width = sheet.px * venues.block_side;
    for (grid, 0..) |n, i| {
        if (n == 0) continue;
        const t = @min(1, f(n) / 30);
        const p = sheet.base - Point{ f(i % side + 1), f(i / side + 1) } * both(width);
        try sheet.square(p, width, blend(yellow, red, t), 0.3 + 0.45 * t);
        drawn += 1;
    }
    return drawn;
}

fn needColor(need: venues.Need) u32 {
    return switch (need) {
        .food => 0xffa34c,
        .drink => blue,
        .seat => white,
        .restroom => 0xd08aff,
    };
}

fn amenities(serve: Service) ?venues.Need {
    return switch (serve) {
        .hunger, .meal => .food,
        .thirst => .drink,
        .bladder => .restroom,
        .rest => .seat,
        else => null,
    };
}

pub fn needs(s: *const Sim, sheet: Sheet) !usize {
    const data = s.catalog.?.data();
    const size = @max(2, sheet.px * 1.5);
    for (s.buildings.rows.items) |e| {
        const def = e.definition(data);
        var serves = if (def.serves) |kind| amenities(kind) else null;
        if (serves == null) for (def.also) |kind| {
            serves = amenities(kind);
            if (serves != null) break;
        };
        const color = needColor(serves orelse continue);
        const pt = sheet.base - center(data, e) * both(sheet.px);
        try sheet.square(pt - both(size), 2 * size, ink, 0.8);
        try sheet.square(pt - both(size - 1), 2 * (size - 1), color, 1);
    }
    const marks = &s.visits.outings.marks;
    const day = @import("../../game/economy/economy.zig").dayTicks(data);
    var drawn: usize = 0;
    for (0..marks.count) |i| {
        const m = marks.at(i);
        if (m.tick > s.time.tick or s.time.tick - m.tick > day) continue;
        const age = f(s.time.tick - m.tick) / f(day);
        try sheet.circle(sheet.at(m.x, m.z), @max(2, sheet.px * 1.6), 0.9 - 0.6 * age, 0, needColor(m.need), 0);
        drawn += 1;
    }
    return drawn;
}

fn receipts(s: *const Sim, id: u32) u64 {
    const v = s.visits.receipts(id) orelse return 0;
    return v.today().income + if (v.days[0]) |d| d.total.income else 0;
}

pub fn takings(s: *const Sim, sheet: Sheet) !usize {
    const data = s.catalog.?.data();
    var most: u64 = 1;
    for (s.buildings.rows.items) |e| most = @max(most, receipts(s, e.id));
    var drawn: usize = 0;
    for (s.buildings.rows.items) |e| {
        const b = e.definition(data);
        if (b.price == 0 and b.meal_price == 0 and b.items.len == 0) continue;
        const point = sheet.base - center(data, e) * both(sheet.px);
        const income = receipts(s, e.id);
        if (income == 0) {
            try sheet.circle(point, @max(3, sheet.px * 2), 0, 1.5, red, 1);
        } else {
            const r = std.math.lerp(@as(f32, 3), sheet.width * 0.045, @sqrt(f(income) / f(most)));
            try sheet.circle(point, r + 1, 0.6, 0, ink, 0);
            try sheet.circle(point, r, 0.85, 0, green, 0);
        }
        drawn += 1;
    }
    return drawn;
}

pub fn staff(s: *const Sim, sheet: Sheet) !usize {
    const data = s.catalog.?.data();
    var drawn: usize = 0;
    for (s.buildings.rows.items) |e| {
        const point = sheet.base - center(data, e) * both(sheet.px);
        // Medical.CLINIC_REACH in metres. Gardener and Guard.WORK_RADIUS
        // are in cells, independent of cell size.
        const radius, const color = switch (e.definition(data).kind) {
            .clinic => .{ @as(f32, 180) * sheet.unit, @as(u32, white) },
            .landscaping => .{ @as(f32, 40) * sheet.px, @as(u32, green) },
            .security => .{ @as(f32, 70) * sheet.px, @as(u32, blue) },
            else => continue,
        };
        try sheet.circle(point, radius, 0.14, 1.5, color, 0.9);
        try sheet.circle(point, 2.5, 1, 0, color, 0);
        drawn += 1;
    }
    return drawn;
}

const Path = struct {
    cell: u32,
    score: f32 = -1,
};

fn visibility(s: *const Sim, index: u32) f32 {
    const m = &park.world.get().map;
    const herd = &s.population.?.herd;
    const step = m.cellSize();
    const n: u32 = @intCast(m.n);
    const x = (@as(f64, @floatFromInt(index % n)) + 0.5) * step;
    const z = (@as(f64, @floatFromInt(index / n)) + 0.5) * step;
    const reach = 40 * 0.7;
    var near = herd.kernel.index.near(x, z, reach);
    var eye = viewing.point(x, 0, z);
    var best: f32 = -1;
    while (near.next()) |item| {
        if (item.kind() != sp.DINO) continue;
        const i = item.row();
        if (i >= herd.slots or herd.kernel.d_live[i] == 0) continue;
        const d = herd.kernel.dinoRow(i);
        if (@abs(d.x - x) > reach or @abs(d.z - z) > reach or d.has(sp.DEAD | sp.CARRIED | sp.GONE)) continue;
        if (@import("../../game/visitors/exhibits.zig").regionOf(herd, i) < 0) continue;
        const head = viewing.headPoint(s.catalog.?.data(), herd, i) orelse continue;
        if (best < 0) eye.y = @floatCast(m.groundY(x, z) + 1.6);
        best = @max(best, @as(f32, @floatCast(m.sight(eye, head))));
        if (best == 1) break;
    }
    return best;
}

pub const Views = struct {
    paths: std.ArrayList(Path) = .empty,
    cursor: usize = 0,
    surveyed: bool = false,
    revision: ?u64 = null,
    allocator: ?std.mem.Allocator = null,

    pub fn deinit(self: *Views) void {
        if (self.allocator) |a| self.paths.deinit(a);
        self.* = .{};
    }

    pub fn draw(self: *Views, s: *const Sim, sheet: Sheet) !usize {
        const m = &park.world.get().map;
        if (s.population == null) return 0;
        m.settle();
        // Keep the map cache in the viewer. Rebuild the path index only
        // when the graph changes and spread sight work across frames.
        if (self.revision != s.input.graph_version) {
            self.paths.clearRetainingCapacity();
            const a = sheet.c.mesh.allocator;
            self.allocator = a;
            for (m.flags, 0..) |flags, i| if (flags & park.map.PATH != 0) {
                try self.paths.append(a, .{ .cell = @intCast(i) });
            };
            self.cursor = 0;
            self.surveyed = false;
            self.revision = s.input.graph_version;
        }
        const paths = self.paths.items;
        const end = @min(paths.len, self.cursor + 150);
        for (paths[self.cursor..end]) |*it| {
            const best = visibility(s, it.cell);
            it.score = if (it.score < 0 or best < 0) best else (it.score + best) * 0.5;
        }
        if (end == paths.len) self.surveyed = true;
        self.cursor = if (end == paths.len) 0 else end;
        const n: u32 = @intCast(m.n);
        var drawn: usize = 0;
        for (paths) |it| {
            if (it.score < 0) continue;
            const p = sheet.base - Point{ f(it.cell % n + 1), f(it.cell / n + 1) } * both(sheet.px);
            try sheet.square(p, @max(1, sheet.px), blend(red, green, it.score), 0.95);
            drawn += 1;
        }
        return drawn;
    }
};
