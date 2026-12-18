//! Repair targets come from the two MAP1 fence planes. Zero is bare ground.
//! A destroyed section retains its kind and gate and is open to movement
//! (the shared map treats all nonpositive health as absent).
const std = @import("std");
const fence = @import("../../world/edit_fence.zig");
const Header = @import("../../world/world.zig").Header;
const Simulation = @import("../simulation/simulation.zig").Simulation;
pub const destroyed: f32 = -1;

pub const Cache = struct {
    graph: ?u64 = null,
    gaps: std.ArrayList(u32) = .empty,
    damaged: std.ArrayList(u32) = .empty,

    pub fn deinit(self: *Cache, a: std.mem.Allocator) void {
        self.gaps.deinit(a);
        self.damaged.deinit(a);
    }

    pub fn refresh(self: *Cache, s: *const Simulation) !void {
        if (self.graph == s.input.graph_version) return;
        self.graph = null;
        self.gaps.clearRetainingCapacity();
        self.damaged.clearRetainingCapacity();
        const map = Planes.read(s.input.map);
        for (0..2 * map.len) |index| {
            const hp = map.health(index);
            if (hp != destroyed and (hp <= 0 or hp >= fence.health[map.kinds[index]])) continue;
            const stride = map.n + @as(usize, @intFromBool(index >= map.len));
            const edge = fence.Edge{
                .axis = if (index < map.len) .x else .z,
                .x = index % map.len % stride,
                .z = index % map.len / stride,
            };
            const queue = if (hp == destroyed) &self.gaps else &self.damaged;
            try queue.append(s.allocator, @intCast(edge.id()));
        }
        self.graph = s.input.graph_version;
    }
};

pub const Planes = struct {
    n: usize,
    len: usize,
    hp: []const u8,
    kinds: []const u8,

    pub fn read(bytes: []const u8) Planes {
        // world.load has checked the dimensions and both planes.
        var r = std.Io.Reader.fixed(bytes);
        const h = r.takeStruct(Header, .little) catch unreachable;
        return fromHeader(bytes, h);
    }

    pub fn fromHeader(bytes: []const u8, h: Header) Planes {
        // Staff scan the horizontal and vertical planes as one flat array.
        comptime {
            const Layers = @TypeOf(@import("../../world/world.zig").layers);
            for (.{ .{ "hp_h", "hp_v" }, .{ "kind_h", "kind_v" } }) |pair| {
                if (std.meta.fieldIndex(Layers, pair[0]).? + 1 != std.meta.fieldIndex(Layers, pair[1]).?)
                    @compileError("MAP1 fence planes must be adjacent");
            }
        }
        const len = h.n * (h.n + 1);
        return .{
            .n = h.n,
            .len = len,
            .hp = bytes[h.offset(.hp_h) .. h.offset(.hp_v) + len * @sizeOf(f32)],
            .kinds = bytes[h.offset(.kind_h) .. h.offset(.kind_v) + len],
        };
    }
    pub fn health(self: Planes, i: usize) f32 {
        return @bitCast(std.mem.readInt(u32, self.hp[4 * i ..][0..4], .little));
    }
};

pub fn cell(id: u32, n: usize) ?i32 {
    const edge = fence.Edge.decode(id);
    if (id != edge.id() or edge.x > n or edge.z > n or (if (edge.axis == .x) edge.x else edge.z) >= n) return null;
    const sides = edge.cells(n);
    return @intCast(sides[0] orelse sides[1].?);
}

pub fn needed(s: *const Simulation, id: u32) bool {
    const map = Planes.read(s.input.map);
    _ = cell(id, map.n) orelse return false;
    const e = fence.Edge.decode(id);
    const i = e.index(map.n) + if (e.axis == .x) @as(usize, 0) else map.len;
    const hp = map.health(i);
    return hp == destroyed or (hp > 0 and hp < fence.health[map.kinds[i]]);
}

/// Never rebuild over a new path, building or resident. Permanent
/// obstructions retire the job. A passing resident can be tried later.
pub fn mend(s: *Simulation, id: u32) !bool {
    if (!needed(s, id)) return false;
    var draft = try @import("../../world/edit.zig").Draft.init(s);
    defer draft.deinit();
    const e = fence.Edge.decode(id);
    const g = &draft.grid;
    const tool: fence.Tool = if (e.kind(g).* == 0) .fence else .high_fence;
    const usable = if (fence.apply(g, tool, e.axis, e.x, e.z, 1)) true else |err| switch (err) {
        error.FenceThroughBuilding, error.BlockedGate, error.FenceOnBridge, error.FenceAcrossPath => blk: {
            try fence.apply(g, .remove_fence, e.axis, e.x, e.z, 1);
            break :blk false;
        },
        else => return err,
    };
    draft.publish(s) catch |err| switch (err) {
        error.OccupiedByResident, error.InvalidEntranceFront => return false,
        else => return err,
    };
    return usable;
}
