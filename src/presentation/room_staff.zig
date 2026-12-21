//! Servers at open counters and indoor posts use the cast for their lot.
//! Inside buildings, turning and gaze belong to the current visit.
const std = @import("std");
const people = @import("people.zig");
const geo = @import("rendering/mesh.zig");
const dialogue = @import("../game/player/conversation.zig");
const rooms = @import("content").rooms;
const Handle = @import("../game/simulation/entities.zig").Handle;
const Sim = @import("../game/simulation/simulation.zig").Simulation;

const Pose = enum(u8) { relaxed = 0, hips = 1, behind = 6 };
const Clothes = struct { shirt: u8 = 14, trousers: u8 = 2, pose: Pose = .relaxed };

// Employee.setup dresses the lobby's dining staff like the receptionist.
// The service key affects speech only. Uniform meshes keep their own colors.
const clothes = std.StaticStringMap(Clothes).initComptime(.{
    .{ "clinic", Clothes{ .shirt = 4, .trousers = 0 } },
    .{ "lab", Clothes{ .shirt = 4, .trousers = 0 } },
    .{ "hatchery", Clothes{ .shirt = 4, .trousers = 0 } },
    .{ "food", Clothes{ .shirt = 7 } },
    .{ "drinks", Clothes{ .shirt = 11 } },
    .{ "restaurant", Clothes{ .shirt = 7, .pose = .behind } },
    .{ "lobby", Clothes{ .shirt = 7, .pose = .behind } },
    .{ "shop", Clothes{ .shirt = 7 } },
    .{ "guard", Clothes{ .shirt = 1, .pose = .behind } },
    .{ "depot", Clothes{ .shirt = 1 } },
    .{ "store", Clothes{ .pose = .hips } },
    .{ "museum", Clothes{ .pose = .behind } },
    .{ "hall", Clothes{ .pose = .behind } },
    .{ "ranger", Clothes{ .pose = .behind } },
});

const Uniform = struct { key: []const u8, person: u8 = 0, shirt: u8 = 0 };

pub fn vendor(sim: *const Sim, lot: u32, drinks: bool) people.Style {
    const actor = if (sim.story.memory.at(lot)) |id| dialogue.get(id) else null;
    return appearance(.{ .key = if (drinks) "drinks" else "food" }, lot, 0, actor);
}

fn appearance(layout: Uniform, lot: u32, slot: u32, actor: ?*const dialogue.Character) people.Style {
    // Use the same permanent ID as the counter's voice. Moving a building
    // preserves the face, and drawing never advances the simulation RNG.
    const bits = std.hash.int((@as(u64, lot) << 32) | slot);
    const female = if (actor) |a| a.female else rooms.employeeFemale(lot, slot, layout.person);
    const senior = if (actor) |a| a.senior else false;
    var body = layout.person;
    if (senior) {
        body = if (female) 11 else 10;
    } else if (body < 12 or (actor != null and female != rooms.uniformFemale(body))) {
        body = if (female) @intCast(6 + (bits & 1)) else 0;
    }
    const outfit = clothes.get(layout.key) orelse Clothes{};
    const shirt: u16 = if (body < 12) outfit.shirt else layout.shirt;
    const pants: u16 = if (body < 12) outfit.trousers else @intCast((bits >> 1) & 7);
    const skin: u16 = @intCast((bits >> 4) % 6);
    const hair: u16 = @intCast(if (senior) 6 + ((bits >> 8) & 1) else (bits >> 8) & 7);
    const pose: u16 = @backingInt(outfit.pose);
    const height = 0.95 + 0.10 * @as(f32, @floatFromInt((bits >> 16) & 255)) / 255.0;
    const width = 0.95 + 0.10 * @as(f32, @floatFromInt((bits >> 24) & 255)) / 255.0;
    return .{
        .type_id = body,
        .scale = .{ width, height, width },
        .look = .{ @floatFromInt(shirt | (pants << 4)), @floatFromInt(skin | (hair << 3) | (pose << 6)), 0, 0 },
    };
}

fn angle(from: f64, to: f64) f64 {
    return @mod(to - from + std.math.pi, std.math.tau) - std.math.pi;
}

const Facing = struct {
    yaw: f64,
    attention: f64 = 0,

    fn turn(self: *Facing, style: *people.Style, home: f64, dx: f64, dz: f64, dt: f64) void {
        const near = dx * dx + dz * dz < 3.5 * 3.5;
        const want = if (near) std.math.atan2(dx, dz) else home;
        const delta = angle(self.yaw, want);
        if (@abs(delta) > 0.001) self.yaw += delta * @min(1, 4 * dt);
        // As in Employee._process the eyes lead the remaining turn. At
        // zero attention the crowd shader resumes its normal idle glances.
        self.attention = std.math.clamp(self.attention + (if (near) dt else -dt) * 5, 0, 1);
        style.look[2] = @floatCast(std.math.clamp(angle(self.yaw, want), -0.72, 0.72));
        style.look[3] = @floatCast(self.attention);
    }
};

pub const State = struct {
    // The largest authored layout is the hotel with three occupied posts.
    const capacity = rooms.find("resort").?.posts.len;
    lot: ?u32 = null,
    entered: u64 = 0,
    staff: [capacity]Facing = undefined,

    pub fn draw(self: *State, lib: anytype, sim: *const Sim, layout: *const rooms.Layout, origin: geo.Vec, real_dt: f32) !void {
        const owner = &sim.owner;
        if (layout.posts.len > self.staff.len) return error.TooManyRoomPosts;
        if (self.lot != owner.lot or self.entered != owner.entered) {
            self.lot = owner.lot;
            self.entered = owner.entered;
            for (layout.posts, 0..) |post, i| self.staff[i] = .{ .yaw = post.yaw };
        }
        const actor = if (sim.story.memory.at(owner.lot)) |id| dialogue.get(id) else null;
        for (layout.posts, 0..) |post, i| {
            // All current Employee.setup calls use standing posts. Desks
            // and adjacent visitor chairs do not imply seated employees.
            const slot: u32 = @intCast(i);
            const h = Handle{ .kind = .staff, .index = 0x100000 + slot, .generation = owner.lot };
            const base = geo.add(origin, .{ @floatCast(post.x), 0, @floatCast(post.z) });
            var style = appearance(.{ .key = layout.key, .person = layout.person, .shirt = layout.shirt }, owner.lot, slot, if (i == 0) actor else null);
            const facing = &self.staff[i];
            facing.turn(&style, post.yaw, owner.x - base[0], owner.z - base[2], @max(0, real_dt));
            _ = try lib.person(h, style, base, @floatCast(facing.yaw), 0);
        }
    }
};
