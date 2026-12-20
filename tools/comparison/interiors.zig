//! Generate shot lists and replay the real room entry inputs against
//! a disposable copy of the distributed Showcase park. Run via probe.py.
const std = @import("std");
const park = @import("park");
const Session = @import("src/presentation/platform/session.zig").Session;
const Sim = @import("src/game/simulation/simulation.zig").Simulation;
const Entry = @import("src/game/buildings/building_records.zig").Entry;
const owner = @import("src/game/player/owner.zig");
const rooms = @import("src/game/buildings/rooms.zig");
const interaction = @import("src/game/player/interaction.zig");
const Text = []const u8;
const eq = std.mem.eql;
const pi = std.math.pi;

fn load(init: std.process.Init, path: Text) !Session {
    const bytes = try std.Io.Dir.cwd().readFileAlloc(init.io, path, init.gpa, .limited(@import("src/saves/format.zig").max_bytes));
    errdefer init.gpa.free(bytes);
    return Session.init(init.gpa, bytes);
}

fn approach(s: *Sim, e: Entry) ?owner.Place {
    const old = s.owner;
    defer s.owner = old;
    const m = &park.world.get().map;
    const w, const h = e.size(s.catalog.?.data());
    const x: f64 = @floatFromInt(e.site.x);
    const z: f64 = @floatFromInt(e.site.z);
    const width: f64 = @floatFromInt(w);
    const depth: f64 = @floatFromInt(h);
    const center = [2]f64{ x + width / 2, z + depth / 2 };
    for (0..4) |side| {
        const yaw = (@as(f64, @floatFromInt(e.site.rotation + side)) + 2) * pi * 0.5;
        const dx = @sin(yaw);
        const dz = @cos(yaw);
        for ([_]f64{ 0, 0.35, -0.35, 1, -1, 1.5, -1.5, 2, -2 }) |offset| {
            const a = center[0] - dx * (width * 0.5 + 0.38) + dz * offset;
            const b = center[1] - dz * (depth * 0.5 + 0.38) - dx * offset;
            owner.place(s, a * m.cellSize(), b * m.cellSize(), yaw) catch continue;
            const t = interaction.target(s) orelse continue;
            if ((t.kind == .enter or t.kind == .counter) and t.lot == e.id and t.distance < 1.04)
                return .{ .x = s.owner.x, .z = s.owner.z, .yaw = yaw };
        }
    }
    return null;
}

const Photo = struct {
    name: Text,
    advance_ticks: u8 = 1,
    light_time: f32 = 0.51,
    weather: @import("src/presentation/storm_light.zig").Sky = .{},
    hud: bool = false,
};
const Plan = struct {
    const Step = struct { view: Photo, inside: u32, first: bool };
    s: *Sim,
    scratch: std.mem.Allocator,
    at: u64,
    steps: std.ArrayList(Step) = .empty,
    fn key(self: *Plan, action: owner.Action) !void {
        try self.s.commands.schedule(self.s.allocator, self.s.time.tick, &.{.{ .tick = self.at, .action = .{ .owner = action } }});
    }
    fn shot(self: *Plan, view: Photo, inside: u32, first: bool) !void {
        try self.steps.append(self.scratch, .{ .view = view, .inside = inside, .first = first });
        self.at += view.advance_ticks;
    }
    fn name(self: *Plan, kind: Text, suffix: Text) !Text {
        return std.fmt.allocPrint(self.scratch, "{s}-{s}", .{ kind, suffix });
    }
    fn visit(self: *Plan, lot: Entry, entry: owner.Place, key_name: Text) !void {
        if (self.steps.items.len != 0) try self.key(.map);
        try self.key(.{ .place = entry });
        const room = rooms.Frame.init(self.s, lot);
        if (room == null or eq(u8, room.?.layout.key, "restaurant") or eq(u8, room.?.layout.key, "hall")) {
            try self.key(.{ .move = .{ .yaw = entry.yaw, .pitch = -0.09 } });
            try self.shot(.{ .name = try self.name(key_name, "path"), .hud = true }, 0, true);
        }
        const layout = (room orelse return).layout;
        try self.key(.use);
        try self.key(.{ .move = .{ .yaw = pi, .pitch = -0.14 } });
        try self.shot(.{ .name = try self.name(key_name, "first") }, lot.id, true);
        if (eq(u8, layout.key, "hall") or eq(u8, layout.key, "museum")) {
            try self.shot(.{ .name = try self.name(key_name, "rain"), .weather = .{ .rain = 1, .cloud = 1 } }, lot.id, true);
            try self.shot(.{ .name = try self.name(key_name, "dusk"), .light_time = 0.96 }, lot.id, true);
        }
        try self.key(.view);
        try self.key(.{ .move = .{ .yaw = pi, .pitch = -0.2, .forward = 1, .ticks = 6 } });
        try self.shot(.{ .name = try self.name(key_name, "chase"), .advance_ticks = 7 }, lot.id, false);
        try self.key(.view);
        if (layout.posts.len != 0) {
            const post = layout.posts[0];
            const z = @max(0, layout.depth / 2 - 3.8);
            try self.key(.{ .move = .{ .yaw = std.math.atan2(post.x, post.z - z), .pitch = -0.12 } });
            try self.shot(.{ .name = try self.name(key_name, "staff"), .hud = true }, lot.id, true);
        }
        std.debug.print("ROOM {s} {s} lot {d} {d:.2}x{d:.2} posts {d} places {d} uses {d} fixtures {d} lights {d}\n", .{ key_name, layout.key, lot.id, layout.width, layout.depth, layout.posts.len, layout.places.len, layout.uses.len, layout.fixtures.len, layout.lights.len });
    }

    fn gallery(self: *Plan) !void {
        const s = self.s;
        s.owner.first = true;
        var seen = std.StringHashMapUnmanaged(void).empty;
        var restaurants: usize = 0;
        const buildings = s.buildings.rows.items;
        // The scenery tail stores the same venue finishes as the building
        // records. Update both together before checking the native reload.
        const scenery = @import("src/presentation/scenery.zig");
        const rows = try self.scratch.dupe(scenery.Row, s.scenery.rows);
        for (buildings, rows[rows.len - buildings.len ..]) |*e, *row| {
            const kind = e.definition(s.catalog.?.data()).id;
            const layout = @import("content").rooms.find(kind);
            if (layout == null and !eq(u8, kind, "food_stand") and !eq(u8, kind, "drinks_stand")) continue;
            // Showcase opens with its only resort closed for repairs.
            // Reopen that one copy to sample its lobby.
            if (eq(u8, kind, "resort")) e.broken = false;
            if (e.broken or e.ready > s.time.tick) continue;
            const entry = approach(s, e.*) orelse continue;
            var key_name = if (layout) |l| l.key else kind;
            if (eq(u8, kind, "restaurant")) {
                if (restaurants >= 3) continue;
                // Give the three existing venues distinct finishes. All
                // other dimensions, service and occupancy are unchanged.
                e.food_theme = @fromBackingInt(@intCast(restaurants));
                row.* = @import("src/presentation/building_visual.zig").styled(e.definition(s.catalog.?.data()), e.site.x, e.site.z, e.site.rotation, park.world.get().map.cellSize(), row.y, true, e.food_theme);
                key_name = @tagName(e.food_theme);
                restaurants += 1;
            }
            if ((try seen.getOrPut(self.scratch, key_name)).found_existing) continue;
            try self.visit(e.*, entry, key_name);
        }
        s.input.scenery = try scenery.Scenery.encode(self.scratch, rows);
        if (seen.count() != 24) {
            std.debug.print("Expected 20 park rooms + 2 extra kitchen themes + 2 counters, got {d}\n", .{seen.count()});
            return error.MissingRooms;
        }
    }
};

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 4) return error.ExpectedInputSaveOutputSaveAndShotList;
    var plan: Plan = undefined;
    {
        defer park.world.shutdown();
        var session = try load(init, args[1]);
        defer session.deinit();
        const s = &session.world;
        if (s.owner.active() or s.scenario.id != .none) return error.ExpectedShowcase;
        plan = .{ .s = s, .scratch = arena, .at = s.time.tick + 1 };
        try plan.gallery();
        try s.saveTo(init.gpa, init.io, args[2]);
    }
    defer park.world.shutdown();
    var session = try load(init, args[2]);
    defer session.deinit();
    const s = &session.world;
    const views = try arena.alloc(Photo, plan.steps.items.len);
    for (plan.steps.items, views) |step, *view| {
        view.* = step.view;
        for (0..view.advance_ticks) |_| {
            try s.step();
            s.events.clear();
        }
        const p = &s.owner;
        const expected: owner.Mode = if (step.inside == 0) .foot else .room;
        if (p.mode != expected or p.lot != step.inside or p.first != step.first) {
            std.debug.print("Wrong shot {s}: {s} target lot {d}, actual {s} lot {d} first {}\n", .{ view.name, @tagName(expected), step.inside, @tagName(p.mode), p.lot, p.first });
            return error.WrongRoom;
        }
        if (rooms.current(s)) |f| if (!f.passable(p.x, p.z)) return error.ThroughWall;
    }
    try std.Io.Dir.cwd().writeFile(init.io, .{ .sub_path = args[3], .data = try std.json.Stringify.valueAlloc(arena, views, .{ .whitespace = .indent_2 }) });
    std.debug.print("INTERIORS PASS {d} views through tick {d}\n", .{ views.len, s.time.tick });
}
