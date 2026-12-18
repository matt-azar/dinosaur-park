//! Room coordinates are local to the same center as the building.
//! Use the same obstacles for movement, camera clipping and interaction.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const Entry = @import("building_records.zig").Entry;
const Point = @import("decks.zig").Point;
const data = @import("content").rooms;
const owner = @import("../player/owner.zig");
const needs = @import("../player/owner_needs.zig");
const Text = []const u8;
const eq = std.mem.eql;
pub const Layout = data.Layout;
pub const Use = enum { leave, speak, cot, locker, computer, advice, journal, awards, rest, sleep, bladder };
pub const Target = struct { use: Use, label: Text, post: ?usize = null };

// Indoor posts and kiosk counters keep their employee after a move or reload.
pub fn employee(s: *const Sim, lot: u32, slot: u32, person: u8) struct { name: Text, female: bool } {
    if (slot == 0) {
        if (s.story.memory.at(lot)) |id| {
            if (@import("../player/conversation.zig").get(id)) |actor| return .{ .name = actor.name, .female = actor.female };
        }
    }
    const identity = (@as(u64, lot) << 32) | slot;
    const female = data.employeeFemale(lot, slot, person);
    const name = @import("../simulation/people_names.zig").employee(s.input.seed, identity, !female);
    return .{ .name = name.first, .female = female };
}

pub const Frame = struct {
    origin: Point,
    layout: *const Layout,

    pub fn init(s: *const Sim, e: Entry) ?Frame {
        const layout = data.find(e.definition(s.catalog.?.data()).id) orelse return null;
        const m = &park.world.get().map;
        const edge = @as(f64, @floatFromInt(m.n)) * m.cellSize();
        const pivot = @import("decks.zig").Frame.init(s, e).origin;
        const x = std.math.clamp(pivot[0], layout.width / 2, edge - layout.width / 2);
        const z = std.math.clamp(pivot[2], layout.depth / 2, edge - layout.depth / 2);
        return .{ .origin = .{ x, -90, z }, .layout = layout };
    }

    pub fn local(f: Frame, x: f64, z: f64) [2]f64 {
        return .{ x - f.origin[0], z - f.origin[2] };
    }

    pub fn contains(f: Frame, x: f64, z: f64, margin: f64) bool {
        const a, const b = f.local(x, z);
        if (@abs(a) > f.layout.width / 2 - margin or @abs(b) > f.layout.depth / 2 - margin) return false;
        // Keep the camera on its side of the office partition too.
        if (eq(u8, f.layout.key, "hq") and @abs(a - 1.6) < margin and @abs(b - 2.6) > 0.54) return false;
        return true;
    }

    pub fn passable(f: Frame, x: f64, z: f64) bool {
        // Interior.can_stand leaves a 30 cm wall clearance. A grid sample
        // on that boundary must stay usable after adding the world origin.
        if (!f.contains(x, z, 0.30 - 1e-8)) return false;
        const a, const b = f.local(x, z);
        for (f.layout.blocks) |block| {
            if (a >= block[0] and a < block[2] and b >= block[1] and b < block[3]) return false;
        }
        for (f.layout.posts) |post| if (std.math.hypot(a - post.x, b - post.z) < 0.45) return false;
        return true;
    }

    pub fn target(f: Frame, s: *const Sim) ?Target {
        const p = &s.owner;
        const a, const b = f.local(p.x, p.z);
        if (std.math.hypot(a, b - f.layout.depth * 0.5 + 0.3) < 1.12) return .{ .use = .leave, .label = "Leave the building" };
        var best: ?Target = null;
        var distance: f64 = 3.1;
        for (f.layout.posts, 0..) |post, i| {
            const dx = post.x - a;
            const dz = post.z - b;
            const d = std.math.hypot(dx, dz);
            if (d >= distance or (d >= 1 and dx * @sin(p.yaw) + dz * @cos(p.yaw) < d * 0.2)) continue;
            distance = d;
            best = .{ .use = .speak, .post = i, .label = employee(s, s.owner.lot, @intCast(i), f.layout.person).name };
        }
        for (f.layout.uses) |u| {
            const d = std.math.hypot(u.x - a, u.z - b);
            if (d > u.radius or (best != null and d >= distance * (if (best.?.use == .speak) @as(f64, 0.6) else 1))) continue;
            const kind: Use = if (eq(u8, u.action, "window:manager")) .advice else if (eq(u8, u.action, "window:journal")) .journal else if (eq(u8, u.action, "window:awards")) .awards else std.meta.stringToEnum(Use, u.action) orelse continue;
            best = .{ .use = kind, .label = u.label };
            distance = d;
        }
        return best;
    }
};

pub fn current(s: *const Sim) ?Frame {
    if (s.owner.mode != .room) return null;
    return Frame.init(s, s.buildings.get(s.owner.lot) orelse return null);
}

pub fn enter(s: *Sim, id: u32) !void {
    const e = s.buildings.get(id) orelse return error.NoSuchBuilding;
    const f = Frame.init(s, e) orelse return error.NoInterior;
    if (e.ready > s.time.tick or e.broken) return error.ClosedBuilding;
    // A newly opened or imported park may not have run its first one-
    // second staff update yet. Cast the employee on successful entry,
    // before a placeholder name or uniform can appear at the desk.
    if (s.economy != null and !s.isReserve() and f.layout.posts.len != 0 and s.story.memory.at(id) == null)
        s.story.memory.settle(s);
    const p = &s.owner;
    p.entrance_x = p.x;
    p.entrance_z = p.z;
    p.x = f.origin[0];
    p.y = f.origin[1];
    p.z = f.origin[2] + f.layout.depth / 2 - 1.7;
    p.yaw = std.math.pi;
    p.pitch = 0;
    p.mode = .room;
    p.lot = id;
    p.entered = s.time.tick;
    p.falling = 0;
    p.jump = 0;
    p.swimming = false;
    p.stance = .stand;
    p.under_deck = false;
    p.sync();
    p.stop();
}

pub fn move(s: *Sim, dx: f64, dz: f64) void {
    const f = current(s) orelse return owner.leaveLot(s);
    const p = &s.owner;
    if (f.passable(p.x + dx, p.z)) p.x += dx;
    if (f.passable(p.x, p.z + dz)) p.z += dz;
}

// Both dining staff in the resort speak and serve as restaurant staff.
fn hotelDining(layout: *const Layout, slot: usize) bool {
    return slot != 0 and eq(u8, layout.key, "lobby");
}

pub const Attendant = struct {
    lot: u32,
    slot: u32,
    female: bool,
    role: Text,
    title: Text,
    pos: [3]f32,
};

/// Owner events identify indoor posts by their index and outdoor counters
/// by the lot ID. Neither kind needs an invented staff member in the registry.
pub fn attendant(s: *const Sim, event: @import("../simulation/events.zig").Event) ?Attendant {
    const index = std.math.cast(u32, event.value) orelse return null;
    if (current(s)) |f| {
        if (index >= f.layout.posts.len) return null;
        const post = f.layout.posts[index];
        const who = employee(s, s.owner.lot, index, f.layout.person);
        return .{
            .lot = s.owner.lot,
            .slot = index,
            .female = who.female,
            .role = if (hotelDining(f.layout, index)) "restaurant" else f.layout.key,
            .title = who.name,
            .pos = .{ @floatCast(f.origin[0] + post.x), @floatCast(f.origin[1] + 1.5), @floatCast(f.origin[2] + post.z) },
        };
    }
    const entry = s.buildings.get(index) orelse return null;
    const def = entry.definition(s.catalog.?.data());
    const at = @import("decks.zig").Frame.init(s, entry).origin;
    const vendor = employee(s, entry.id, 0, 0);
    return .{
        .lot = entry.id,
        .slot = 0,
        .female = vendor.female,
        .role = if (def.serves == .thirst) "drinks" else "food",
        .title = vendor.name,
        .pos = .{ @floatCast(at[0]), @floatCast(at[1] + 1.5), @floatCast(at[2]) },
    };
}

pub fn use(s: *Sim, id: u64, event: *@import("../simulation/events.zig").Event) !void {
    const f = current(s) orelse return error.NoInterior;
    const nearby = f.target(s) orelse return error.MoveCloser;
    const p = &s.owner;
    event.detail = @tagName(nearby.use);
    switch (nearby.use) {
        .leave => owner.leaveLot(s),
        .speak => {
            const slot = nearby.post.?;
            const main = slot == 0;
            if (main and @import("../missions/story.zig").speaker(s, p.lot) != null) {
                event.detail = try @import("../missions/story.zig").apply(s, .{ .talk = p.lot }, id);
                event.kind = .story;
            } else {
                event.detail = "welcome";
                event.value = @intCast(slot);
            }
            const host = hotelDining(f.layout, slot);
            needs.serve(s, p.lot, main, host);
            if (host) event.detail = "meal";
            p.talks += 1;
        },
        .cot => try @import("../survival/survival.zig").apply(s, .rest, id, event),
        .rest => {
            needs.refresh(p, .rest);
            p.stop();
        },
        .sleep => {
            // Leave the lobby through its entrance. The room is no longer
            // active while the owner rests safely out of sight until dawn.
            owner.leaveLot(s);
            if (!p.active()) return;
            const day = @import("../economy/economy.zig").dayTicks(s.catalog.?.data());
            p.until_morning = (s.time.tick / day + 1) * day;
            if (s.time.paused) try s.time.setSpeed(1);
        },
        .bladder => needs.refresh(p, .bladder),
        .computer => {
            // The interaction marker is the chair, on the right of the desk.
            for (f.layout.uses) |seat| if (eq(u8, seat.action, "computer")) {
                p.x = f.origin[0] + seat.x;
                p.z = f.origin[2] + seat.z;
                p.yaw = 1.5 * std.math.pi;
                p.pitch = if (p.first) -0.5 else -0.18;
                p.sync();
                break;
            };
            p.stop();
        },
        .locker, .advice, .journal, .awards => p.stop(),
    }
}

test "all public indoor entrances clear the furniture and have room at the exit" {
    const cat = @import("../../integration/catalog.zig");
    var catalog = try cat.Catalog.open(std.testing.allocator, std.testing.io, "default");
    defer catalog.deinit();
    var count: usize = 0;
    for (catalog.data().buildings) |b| {
        const room = data.find(b.id) orelse continue;
        const f = Frame{ .origin = @splat(0), .layout = room };
        if (!f.passable(0, room.depth / 2 - 1.7) or !f.passable(0, room.depth / 2 - 0.58)) {
            std.debug.print("obstruction inside {s}\n", .{b.id});
            return error.EntranceObstructed;
        }
        count += 1;
    }
    try std.testing.expect(count >= 21);
}

test "room prompts and greetings use stable employee names without replacing the story cast" {
    const t = std.testing;
    const dialog = @import("../player/conversation.zig");
    var dir = std.Io.Dir.cwd().openDir(t.io, "assets/staff", .{}) catch std.Io.Dir.cwd().openDir(t.io, "../assets/staff", .{}) catch return error.SkipZigTest;
    defer dir.close(t.io);
    try dialog.load(t.allocator, t.io, dir);
    defer dialog.unload();
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    defer park.world.shutdown();
    const bytes = (try @import("../../world/island.zig").createMode(t.allocator, &catalog, 12345, 128, .park)).bytes;
    defer t.allocator.free(bytes);
    var s = try Sim.init(try @import("../../saves/format.zig").Capture.parse(bytes), t.allocator);
    defer s.deinit();
    const defs = s.catalog.?.data();
    const lot = for (defs.buildings, 0..) |def, i| {
        if (eq(u8, def.id, "entrance")) break try s.buildings.add(t.allocator, defs, @intCast(i), .{ .x = 32, .z = 64 }, 0);
    } else return error.NoEntrance;
    s.time.tick = s.buildings.get(lot).?.ready;
    s.story.memory.working[dialog.index("winifred").?] = lot;
    try enter(&s, lot);
    const room = current(&s).?;
    for (room.layout.posts, 0..) |post, i| {
        s.owner.x = room.origin[0] + post.x;
        s.owner.z = room.origin[2] + post.z + 0.65;
        const worker = attendant(&s, .{ .tick = s.time.tick, .kind = .applied, .value = @intCast(i) }).?;
        const person = room.target(&s).?;
        try t.expectEqual(Use.speak, person.use);
        try t.expectEqual(i, person.post.?);
        if (i == 0) try t.expect(worker.female);
        const expected = if (i == 0) "Winifred" else @import("../simulation/people_names.zig").employee(s.input.seed, (@as(u64, lot) << 32) | i, !worker.female).first;
        try t.expectEqualStrings(expected, person.label);
        try t.expectEqualStrings(expected, worker.title);
    }
}

test "food and drink counter prompts and greetings identify the same employee" {
    const t = std.testing;
    const interaction = @import("../player/interaction.zig");
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    defer park.world.shutdown();
    const bytes = (try @import("../../world/island.zig").createMode(t.allocator, &catalog, 12345, 128, .park)).bytes;
    defer t.allocator.free(bytes);
    var s = try Sim.init(try @import("../../saves/format.zig").Capture.parse(bytes), t.allocator);
    defer s.deinit();
    const defs = s.catalog.?.data();
    const cell = park.world.get().map.cellSize();
    for ([_]Text{ "food_stand", "drinks_stand" }, 0..) |stand, i| {
        const kind = try @import("building_records.zig").typeIndex(defs, stand);
        const lot = try s.buildings.add(t.allocator, defs, kind, .{ .x = @intCast(32 + 12 * i), .z = 32 }, 0);
        const entry = s.buildings.get(lot).?;
        s.time.tick = entry.ready;
        s.owner = .{ .mode = .foot, .x = cell * @as(f64, @floatFromInt(entry.site.x)) + 0.5, .z = 32 * cell - 0.5 };
        const counter = interaction.target(&s).?;
        try t.expectEqual(.counter, counter.kind);
        const female = data.employeeFemale(lot, 0, 0);
        const name = @import("../simulation/people_names.zig").employee(s.input.seed, @as(u64, lot) << 32, !female).first;
        var line: [112]u8 = undefined;
        try t.expect(std.mem.endsWith(u8, counter.prompt(&line), name));
        var event = @import("../simulation/events.zig").Event{ .tick = s.time.tick, .kind = .owner };
        try interaction.apply(&s, 0, &event);
        const worker = attendant(&s, event).?;
        try t.expectEqualStrings(name, worker.title);
        try t.expectEqual(female, worker.female);
        try t.expectEqualStrings(if (i == 0) "food" else "drinks", worker.role);
    }
}
