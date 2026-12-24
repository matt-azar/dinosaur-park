//! Local construction cursor. Holding a building or the first half of a
//! viewing dome never changes the park. Only Enter submits a command.
const std = @import("std");
const park = @import("park");
const catalog = @import("../../integration/catalog.zig");
const economy = @import("../../game/economy/economy.zig");
const records = @import("../../game/buildings/building_records.zig");
const venue = @import("../../game/buildings/venue_design.zig");
const sites = @import("../../game/buildings/building_site.zig");
const dimensions = sites.dimensions;
const geo = @import("../../presentation/rendering/mesh.zig");
const marks = @import("../../presentation/rendering/marks.zig");
const Data = catalog.Data;
const Site = records.Site;
const Table = records.Table;
const Map = park.map.Map;

pub const Mode = enum { build, door, hatch, move, demolish };

fn fountain(id: []const u8) bool {
    return std.mem.eql(u8, id, "garden") or std.mem.eql(u8, id, "grand_garden");
}

pub const Preview = struct {
    mode: Mode,
    name: []const u8,
    site: Site,
    size: [2]u16,
    id: u32 = 0,
    cost: u64 = 0,
    door: ?Site = null,
    door_size: [2]u16 = .{ 0, 0 },
    existing: ?Site = null, // a dome selected for an additional entrance
    due: ?u64 = null,
    open: bool,
    model_kind: ?u16 = null,
    garden: bool = false,
    themed: bool = false,
    food_theme: venue.Style = .juniper,

    /// Show the selected design on the proposed foundation without adding
    /// a permanent draw instance or changing the park under the cursor.
    pub fn showModel(p: Preview, models: anytype, world: anytype, rejected: bool) !void {
        const kind = p.model_kind orelse return;
        if (rejected or p.mode == .demolish) return;
        const m = &park.world.get().map;
        const x = p.site.x;
        const z = p.site.z;
        const w = p.size[0];
        const d = p.size[1];
        if (x + w > m.n or z + d > m.n) return;
        var h: f64 = 0;
        for (z..z + d) |k| for (x..x + w) |i| {
            h += m.cellHeight(@intCast(i), @intCast(k));
        };
        const b = &world.catalog.?.data().buildings[kind];
        const row = @import("../../presentation/building_visual.zig").styled(b, x, z, p.site.rotation, m.cellSize(), h / @as(f64, @floatFromInt(w * d)), true, p.food_theme);
        try models.previewLot(row);
    }

    pub fn draw(p: Preview, mesh: *geo.Mesh, map: *const Map, rejected: bool) !void {
        const color: u32 = if (rejected or p.mode == .demolish or p.site.x + p.size[0] > map.n or
            p.site.z + p.size[1] > map.n) marks.rejected else marks.ready;
        if (p.door) |site| try outline(mesh, map, site, p.door_size, marks.hint, .front);
        if (p.existing) |deck| try outline(mesh, map, deck, p.door_size, if (rejected) marks.rejected else marks.hint, .none);
        try outline(mesh, map, p.site, p.size, color, if (p.mode == .hatch) .egg else .front);
    }
};

fn point(map: *const Map, x: u16, z: u16, cell: f32) geo.Vec {
    const y = @max(map.levelAt(x, z), map.cornerHeight(x, z));
    return .{ @as(f32, @floatFromInt(x)) * cell, @as(f32, @floatCast(y)) + cell * 0.09, @as(f32, @floatFromInt(z)) * cell };
}

/// Trace the perimeter at terrain height. The gold edge and chevron mark
/// the side that needs to face a path or road, even on a square building.
pub fn outline(mesh: *geo.Mesh, map: *const Map, site: Site, size: [2]u16, color: u32, mark: enum { front, egg, plant, none }) !void {
    const cell: f32 = @floatCast(map.cellSize());
    const r = cell * 0.04;
    for (0..4) |side| {
        const horizontal = side % 2 == 0;
        const x = site.x + if (side == 1) size[0] else 0;
        const z = site.z + if (side == 0) size[1] else 0;
        const count = if (horizontal) size[0] else size[1];
        var left = point(map, x, z, cell);
        for (1..count + 1) |j| {
            const offset: u16 = @intCast(j);
            const right = point(map, if (horizontal) x + offset else x, if (horizontal) z else z + offset, cell);
            try mesh.marks.append(mesh.allocator, .{
                .a = left,
                .b = right,
                .radius = r,
                .rgb = if (mark == .front and side == site.rotation) marks.gold else color,
                .light = mark == .plant,
            });
            left = right;
        }
    }
    if (mark == .none or mark == .plant) return;
    const x = (@as(f32, @floatFromInt(site.x)) + 0.5 * @as(f32, @floatFromInt(size[0]))) * cell;
    const z = (@as(f32, @floatFromInt(site.z)) + 0.5 * @as(f32, @floatFromInt(size[1]))) * cell;
    if (mark == .egg) {
        const y: f32 = @floatCast(@max(map.levelAt(site.x, site.z), map.cellHeight(site.x, site.z)));
        try mesh.ellipsoid(.{ x, y + cell * 0.31, z }, .{ cell * 0.34, cell * 0.5, cell * 0.34 }, 0, 8, 5, color);
        return;
    }
    const yaw = std.math.pi / 2.0 * @as(f32, @floatFromInt(site.rotation));
    const depth: f32 = @floatFromInt(size[1 - site.rotation % 2]);
    var mid = geo.local(.{ x, 0, z }, yaw, .{ 0, 0, cell * 0.5 * depth });
    mid[1] = @as(f32, @floatCast(@max(map.waterY(mid[0], mid[2]), map.heightAt(mid[0], mid[2])))) + cell * 0.25;
    for ([_]f32{ -0.35, 0.35 }) |offset| {
        try mesh.mark(geo.local(mid, yaw, .{ cell * offset, 0, 0 }), geo.local(mid, yaw, .{ 0, 0, cell * 0.48 }), r * 1.5, marks.gold);
    }
}

pub fn request(b: *const catalog.Building, site: Site, dome: u32, door: ?Site, food_theme: venue.Style) @import("../../game/buildings/construction.zig").Build {
    return .{ .type = if (dome != 0) "dome_entrance" else b.id, .x = site.x, .z = site.z, .rotation = site.rotation, .dome = dome, .door = door, .food_theme = food_theme };
}

fn selectable(b: *const catalog.Building) bool {
    return !b.hidden and b.kind != .dome_entrance and b.kind != .billboard;
}

pub const Tools = struct {
    // Catalog validation bounds the table at 512 types. Put the steps for
    // opening a park first, then expose the rest in their original order.
    choices: [512]u16 = undefined,
    count: usize = 0,
    index: usize = 0,
    species: usize = 0,
    release_only: bool = false,
    second: bool = false,
    turn: u8 = 0,
    food_theme: venue.Style = .juniper,
    mode: Mode = .build,
    selected: ?records.Entry = null,
    door: ?Site = null,
    due: ?u64 = null,

    pub fn init(data: *const Data) Tools {
        var self = Tools{};
        const startup = [_][]const u8{ "park_hq", "hatchery", "herbivore_feeder", "entrance", "viewing_platform" };
        var added: [512]bool = @splat(false);
        for (startup) |id| {
            const i = records.typeIndex(data, id) catch continue;
            if (!selectable(&data.buildings[i])) continue;
            self.choices[self.count] = i;
            self.count += 1;
            added[i] = true;
        }
        for (data.buildings, 0..) |*b, i| {
            if (added[i] or !selectable(b)) continue;
            if (b.kind == .dome and data.buildingById("dome_entrance") == null) continue;
            self.choices[self.count] = @intCast(i);
            self.count += 1;
        }
        if (self.count == 0) self.mode = .hatch;
        return self;
    }

    pub fn cancel(self: *Tools) void {
        self.mode = if (self.count == 0) .hatch else .build;
        self.selected = null;
        self.release_only = false;
        self.second = false;
        self.door = null;
        self.turn = 0;
        self.due = null;
    }

    pub fn toggleHatch(self: *Tools) void {
        const start = self.mode != .hatch;
        self.cancel();
        if (start) self.mode = .hatch;
    }

    pub fn cycle(self: *Tools, data: *const Data, backwards: bool) void {
        const hatch = self.mode == .hatch;
        self.cancel();
        if (hatch) self.mode = .hatch;
        const i = if (self.mode == .hatch) &self.species else &self.index;
        const n = if (self.mode == .hatch) data.species.len else self.count;
        i.* = (i.* + if (backwards) n - 1 else 1) % n;
    }

    /// Only the fountain gardens form a wheel pair. Stop at the smallest
    /// and largest sizes without changing the zoom or a held building.
    pub fn sizeGarden(self: *Tools, data: *const Data, larger: bool) bool {
        if (self.mode != .build or self.index >= self.count) return false;
        if (!fountain(data.buildings[self.choices[self.index]].id)) return false;
        const want: []const u8 = if (larger) "grand_garden" else "garden";
        for (self.choices[0..self.count], 0..) |kind, n| {
            if (std.mem.eql(u8, data.buildings[kind].id, want)) {
                self.index = n;
                break;
            }
        }
        return true;
    }

    pub fn themed(self: *const Tools, data: *const Data) bool {
        return self.mode == .build and self.index < self.count and venue.themed(data.buildings[self.choices[self.index]].id);
    }

    pub fn rotate(self: *Tools) void {
        if (self.mode != .demolish and self.mode != .hatch)
            self.turn = (self.turn + 1) % 4;
    }

    pub fn pick(self: *Tools, table: *const Table, data: *const Data, x: u16, z: u16, remove: bool) !void {
        self.cancel();
        const id = table.at(data, x, z) orelse return error.AimAtBuilding;
        const row = table.get(id).?;
        self.selected = row;
        self.turn = row.site.rotation;
        self.mode = if (remove) .demolish else .move;
    }

    pub fn aim(self: *Tools, world: anytype, x: u16, z: u16) Preview {
        const data = world.catalog.?.data();
        if (self.mode == .build or self.mode == .move) {
            const choice = if (self.selected) |e| e.definition(data) else &data.buildings[self.choices[self.index]];
            const placing = if (self.mode == .build and choice.kind == .dome and self.door == null) data.buildingById("dome_entrance").? else choice;
            const prior = if (self.selected) |e| e.site else null;
            self.turn = sites.fitTurn(&park.world.get().map, placing, x, z, self.turn, prior);
        }
        return self.preview(data, x, z, &world.buildings);
    }

    pub fn preview(self: *const Tools, data: *const Data, x: u16, z: u16, table: *const Table) Preview {
        if (self.mode == .hatch) {
            const species = data.species[self.species];
            return .{ .mode = .hatch, .name = species.name, .size = .{ 1, 1 }, .site = .{ .x = x, .z = z }, .cost = if (table.waiting[self.species] > 0) 0 else species.cost, .due = self.due, .open = table.open };
        }
        const choice = if (self.selected) |e| e.definition(data) else &data.buildings[self.choices[self.index]];
        const door = if (self.selected == null and choice.kind == .dome) data.buildingById("dome_entrance") else null;
        // The second click can point anywhere on a standing dome. Put
        // the new lot and charge at the entrance, leaving the deck intact.
        if (door != null and self.door != null) {
            if (table.at(data, x, z)) |id| {
                const deck = table.get(id).?;
                if (deck.definition(data).kind == .dome) return .{
                    .mode = .build,
                    .id = id,
                    .name = door.?.name,
                    .site = self.door.?,
                    .size = dimensions(door.?, self.door.?.rotation),
                    .existing = deck.site,
                    .door_size = deck.size(data),
                    .cost = door.?.cost,
                    .open = table.open,
                };
            }
        }
        const placing = if (door != null and self.door == null) door.? else choice;
        const size = dimensions(placing, self.turn);
        const site = if (self.mode == .demolish) self.selected.?.site else sites.held(placing, x, z, self.turn);
        return .{
            .mode = if (placing != choice) .door else self.mode,
            .site = site,
            .size = size,
            .id = if (self.selected) |e| e.id else 0,
            .name = placing.name,
            .garden = fountain(placing.id),
            .themed = venue.themed(placing.id),
            .model_kind = if (self.selected) |held| held.kind else if (placing == choice) self.choices[self.index] else records.typeIndex(data, placing.id) catch null,
            .food_theme = if (self.selected) |held| held.food_theme else if (venue.themed(placing.id)) self.food_theme else .juniper,
            .cost = switch (self.mode) {
                .move => economy.moveCost(data, self.selected.?.kind),
                .demolish => economy.refund(data, table, self.selected.?.id),
                else => if (placing != choice and table.count(data, .dome, records.never) != 0)
                    placing.cost
                else
                    economy.buildCost(data, table, self.choices[self.index]),
            },
            .door = self.door,
            .door_size = if (self.door) |held| dimensions(door.?, held.rotation) else .{ 0, 0 },
            .due = self.due,
            .open = table.open,
        };
    }

    /// Recheck a selected ID on confirmation. A queued command may have
    /// moved or removed the building while the player was looking around.
    pub fn apply(self: *Tools, world: anytype, x: u16, z: u16) !bool {
        const data = world.catalog.?.data();
        const p = self.aim(world, x, z);
        const site = p.site;
        if (self.selected) |held| {
            try world.flush();
            const current = world.buildings.get(held.id) orelse return error.BuildingGone;
            if (!std.meta.eql(current.site, held.site)) return error.BuildingMoved;
        }
        switch (p.mode) {
            .door => {
                // Catch an invalid path or blocked door before the player
                // leaves this spot. The final command checks both sites again.
                var draft = try @import("../../world/edit.zig").Draft.init(world);
                defer draft.deinit();
                try @import("../../game/buildings/building_site.zig").place(&draft.grid, data.buildingById("dome_entrance").?, site);
                self.door = site;
                self.turn = 0;
                return false;
            },
            .build => {
                const b = &data.buildings[self.choices[self.index]];
                try world.submit(.{ .build = request(b, site, p.id, p.door, p.food_theme) });
                self.door = null;
                const id = world.buildings.at(data, site.x, site.z).?;
                self.due = world.buildings.get(id).?.ready;
            },
            .hatch => {
                const req = @import("../../game/dinosaurs/hatch.zig").Request{ .species = data.species[self.species].id, .x = x, .z = z };
                if (self.release_only or world.buildings.waiting[self.species] > 0) {
                    try world.submit(.{ .release_hatchling = req });
                    self.due = null;
                } else {
                    try world.submit(.{ .hatch = req });
                    self.due = world.time.tick + records.incubation(data);
                }
            },
            .move, .demolish => {
                if (p.mode == .move) {
                    try world.submit(.{ .relocate = .{ .id = p.id, .x = site.x, .z = site.z, .rotation = site.rotation } });
                } else try world.submit(.{ .demolish = p.id });
                self.cancel();
            },
        }
        return true;
    }
};

test "startup buildings, all visible catalog choices, and all species cycle both ways" {
    const t = std.testing;
    var cat = try catalog.Catalog.defaults(t.allocator);
    defer cat.deinit();
    const data = cat.data();
    var tools = Tools.init(data);
    const first = tools.preview(data, 64, 7, &.{});
    try t.expectEqualStrings("Park Headquarters", first.name);
    try t.expectEqual(tools.choices[tools.index], first.model_kind.?);
    try t.expect(!first.themed);
    try t.expectEqual(Site{ .x = 63, .z = 6 }, first.site);
    var seen = std.StaticBitSet(512).empty;
    for (0..tools.count) |_| {
        const i = tools.choices[tools.index];
        try t.expect(!seen.isSet(i));
        seen.set(i);
        tools.cycle(data, false);
    }
    try t.expectEqual(0, tools.index);
    for (data.buildings, 0..) |*b, i| try t.expectEqual(selectable(b), seen.isSet(i));
    tools.cycle(data, true);
    try t.expectEqual(tools.count - 1, tools.index);
    tools.toggleHatch();
    tools.cycle(data, true);
    try t.expectEqualStrings(data.species[data.species.len - 1].name, tools.preview(data, 0, 0, &.{}).name);
    tools.cycle(data, false);
    try t.expectEqual(0, tools.species);
}

test "a move selects the building by its interior and demolition holds the original location" {
    const t = std.testing;
    var cat = try catalog.Catalog.defaults(t.allocator);
    defer cat.deinit();
    const data = cat.data();
    var table = Table{};
    defer table.deinit(t.allocator);
    const id = try table.add(t.allocator, data, try records.typeIndex(data, "restaurant"), .{ .x = 10, .z = 15 }, 0);
    var tools = Tools.init(data);
    try tools.pick(&table, data, 12, 16, false);
    tools.rotate();
    const move = tools.preview(data, 31, 40, &table);
    try t.expectEqual(.move, move.mode);
    try t.expectEqual(table.get(id).?.kind, move.model_kind.?);
    try t.expectEqual(1750, move.cost);
    try t.expectEqual([2]u16{ 2, 3 }, move.size);
    try t.expectEqual(Site{ .x = 31, .z = 39, .rotation = 1 }, move.site);
    try tools.pick(&table, data, 10, 15, true);
    const demolish = tools.preview(data, 63, 64, &table);
    try t.expectEqual(.demolish, demolish.mode);
    try t.expectEqual(3500, demolish.cost);
    try t.expectEqual(id, demolish.id);
    try t.expectEqual(table.get(id).?.site, demolish.site);
    try t.expectError(error.AimAtBuilding, tools.pick(&table, data, 0, 0, false));
    try t.expectEqual(.build, tools.mode);
}

test "construction cursor outlines rotated fronts, both dome sites and the hatched egg near a map edge" {
    const t = std.testing;
    var cat = try catalog.Catalog.defaults(t.allocator);
    defer cat.deinit();
    const data = cat.data();
    var tools = Tools.init(data);
    var map: Map = undefined;
    map.init();
    defer map.deinit();
    map.n = 128;
    map.field.cell = 2;
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    var dome = false;
    for (0..tools.count) |_| {
        for (0..4) |_| {
            mesh.clear();
            const p = tools.preview(data, 127, 127, &.{});
            try p.draw(&mesh, &map, false);
            try t.expect(mesh.marks.items.len > 0);
            for (mesh.marks.items) |line| {
                for (line.a ++ line.b) |coord| try t.expect(std.math.isFinite(coord));
            }
            if (p.mode == .door) {
                dome = true;
                tools.door = p.site;
                const second = tools.preview(data, 102, 113, &.{});
                try t.expectEqual(.build, second.mode);
                try t.expectEqual(p.site, second.door.?);
                try t.expectEqual(p.size, second.door_size);
                try t.expectEqual(p.cost, second.cost);
                const door_marks = mesh.marks.items.len;
                mesh.clear();
                try second.draw(&mesh, &map, false);
                try t.expect(mesh.marks.items.len > door_marks);
                tools.door = null;
            }
            tools.rotate();
        }
        tools.cycle(data, false);
    }
    try t.expect(dome);
    tools.toggleHatch();
    mesh.clear();
    try tools.preview(data, 0, 0, &.{}).draw(&mesh, &map, true);
    try t.expect(mesh.marks.items.len > 0);
}

test "construction cursor submits the selected site once and refuses a stale demolition" {
    const t = std.testing;
    const sim = @import("../../game/simulation/simulation.zig");
    var cat = try catalog.Catalog.defaults(t.allocator);
    defer cat.deinit();
    const bytes = (try @import("../../world/island.zig").leveled(t.allocator, &cat, 12345, 128, .sandbox)).bytes;
    defer t.allocator.free(bytes);
    park.world.shutdown();
    defer park.world.shutdown();
    const input = try @import("../../saves/format.zig").Capture.parse(bytes);
    try sim.loadMap(input, t.allocator);
    var world = try sim.Simulation.init(input, t.allocator);
    defer world.deinit();
    const data = world.catalog.?.data();
    var tools = Tools.init(data);
    try t.expect(try tools.apply(&world, 64, 7));
    const id = world.buildings.at(data, 64, 7).?;
    const row = world.buildings.get(id).?;
    try t.expectEqual(row.ready, tools.due.?);
    while (world.time.tick < row.ready) try world.step();
    try tools.pick(&world.buildings, data, 64, 7, true);
    try world.submit(.{ .relocate = .{ .id = id, .x = 63, .z = 10 } });
    const after_move = world.commands.next_id;
    try t.expectError(error.BuildingMoved, tools.apply(&world, 64, 7));
    try t.expectEqual(after_move, world.commands.next_id);
    try tools.pick(&world.buildings, data, 64, 11, false);
    tools.rotate();
    try t.expect(try tools.apply(&world, 64, 15));
    try t.expectEqual(Site{ .x = 63, .z = 14, .rotation = 1 }, world.buildings.get(id).?.site);
    try tools.pick(&world.buildings, data, 64, 15, true);
    try t.expect(try tools.apply(&world, 64, 15));
    try t.expectEqual(null, world.buildings.get(id));
    const dome = try records.typeIndex(data, "viewing_dome");
    tools.index = std.mem.findScalar(u16, tools.choices[0..tools.count], dome).?;
    const before_door = world.commands.next_id;
    try t.expectError(error.BuildingNeedsPath, tools.apply(&world, 64, 15));
    try t.expectEqual(null, tools.door);
    try t.expectEqual(before_door, world.commands.next_id);
    try world.submit(.{ .edit = &.{.{ .tool = .path, .x = 64, .z = 17 }} });
    const before_hold = world.commands.next_id;
    try t.expect(!try tools.apply(&world, 64, 15));
    try t.expect(tools.door != null);
    tools.cancel();
    try t.expectEqual(before_hold, world.commands.next_id);
    try t.expectEqual(0, world.buildings.rows.items.len);
}

test "construction preview charges for a second entrance and includes the dome door" {
    const t = std.testing;
    var cat = try catalog.Catalog.defaults(t.allocator);
    defer cat.deinit();
    const data = cat.data();
    var tools = Tools.init(data);
    var table = Table{};
    defer table.deinit(t.allocator);
    const entrance = try records.typeIndex(data, "entrance");
    tools.index = std.mem.findScalar(u16, tools.choices[0..tools.count], entrance).?;
    try t.expectEqual(0, tools.preview(data, 16, 10, &table).cost);
    _ = try table.add(t.allocator, data, entrance, .{ .x = 16, .z = 10 }, 0);
    try t.expectEqual(data.settings.second_entrance_cost, tools.preview(data, 66, 10, &table).cost);
    tools.index = std.mem.findScalar(u16, tools.choices[0..tools.count], try records.typeIndex(data, "viewing_dome")).?;
    try t.expectEqual(17500, tools.preview(data, 44, 10, &table).cost);
}

test "garden wheel selects only the two fountains and refreshes their footprints and prices" {
    const t = std.testing;
    var cat = try catalog.Catalog.defaults(t.allocator);
    defer cat.deinit();
    const data = cat.data();
    var tools = Tools.init(data);
    try t.expect(!tools.sizeGarden(data, true));
    for (tools.choices[0..tools.count], 0..) |kind, i| {
        if (std.mem.eql(u8, data.buildings[kind].id, "garden")) tools.index = i;
    }
    for ([_]bool{ false, true, true, false }) |large| {
        try t.expect(tools.sizeGarden(data, large));
        const p = tools.preview(data, 66, 10, &.{});
        try t.expect(p.garden and p.model_kind != null);
        const side: u16 = if (large) 9 else 2;
        try t.expectEqual([2]u16{ side, side }, p.size);
        try t.expectEqual(if (large) @as(u64, 9000) else 1200, p.cost);
    }
    tools.mode = .move;
    try t.expect(!tools.sizeGarden(data, true));
}

test "an older catalog with billboards still loads and the build menu leaves them out" {
    const a = std.testing.allocator;
    const marker = "\"buildings\": [";
    const at = (std.mem.indexOf(u8, catalog.source, marker) orelse return error.TestUnexpectedResult) + marker.len;
    const old = try std.mem.concat(a, u8, &.{
        catalog.source[0..at],
        \\{"id": "billboard", "name": "Billboard", "kind": "billboard", "cost": 6000, "upkeep": 120, "size": [2, 1], "color": [0.45, 0.35, 0.25], "desc": "A painted ad for the park."},
        ,
        catalog.source[at..],
    });
    defer a.free(old);
    var book = try catalog.Catalog.parse(a, old);
    defer book.deinit();
    const data = book.data();
    const board = data.buildingById("billboard").?;
    try std.testing.expectEqual(0, board.upkeep);
    try std.testing.expect(std.mem.indexOf(u8, board.desc, "no longer") != null);
    const tools = Tools.init(data);
    for (tools.choices[0..tools.count]) |i| try std.testing.expect(data.buildings[i].kind != .billboard);
}
