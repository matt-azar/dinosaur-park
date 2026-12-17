//! Room coordinates are local to the same center as the building.
//! Use the same obstacles for movement, camera clipping and interaction.
const std = @import("std");
const park = @import("park");
const Sim = @import("simulation.zig").Simulation;
const Entry = @import("building_records.zig").Entry;
const Point = @import("decks.zig").Point;
const data = @import("data/rooms.zig");
const owner = @import("owner.zig");
const needs = @import("owner_needs.zig");
const Text = []const u8;
const eq = std.mem.eql;
pub const Layout = data.Layout;
pub const Use = enum { leave, speak, cot, locker, computer, advice, journal, awards, rest, sleep, bladder };
pub const Target = struct { use: Use, label: Text, post: ?usize = null };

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
        if (!f.contains(x, z, 0.32)) return false;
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
            best = .{ .use = .speak, .post = i, .label = if (i == 0) @import("story.zig").speaker(s, p.lot) orelse post.title else post.title };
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

pub fn use(s: *Sim, id: u64, event: *@import("events.zig").Event) !void {
    const f = current(s) orelse return error.NoInterior;
    const nearby = f.target(s) orelse return error.MoveCloser;
    const p = &s.owner;
    event.detail = @tagName(nearby.use);
    switch (nearby.use) {
        .leave => owner.leaveLot(s),
        .speak => {
            const main = nearby.post == 0;
            if (main and @import("story.zig").speaker(s, p.lot) != null) {
                event.detail = try @import("story.zig").apply(s, .{ .talk = p.lot }, id);
                event.kind = .story;
            } else event.detail = "welcome";
            const host = eq(u8, nearby.label, "Restaurant host");
            needs.serve(s, p.lot, main, host);
            if (host) event.detail = "meal";
            p.talks += 1;
        },
        .cot => try @import("survival.zig").apply(s, .rest, id, event),
        .rest => {
            needs.refresh(p, .rest);
            p.stop();
        },
        .sleep => {
            p.energy = 1;
            p.stop();
            p.until_morning = (s.time.tick / @import("economy.zig").dayTicks(s.catalog.?.data()) + 1) * @import("economy.zig").dayTicks(s.catalog.?.data());
        },
        .bladder => needs.refresh(p, .bladder),
        .locker, .computer, .advice, .journal, .awards => p.stop(),
    }
}

test "all public indoor entrances clear the furniture and have room at the exit" {
    const cat = @import("catalog.zig");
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
