//! An edit is a transaction at a tick boundary. Work on the source layers,
//! settle and validate a replacement, then publish without any fallible work.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../game/simulation/simulation.zig").Simulation;
const Grid = @import("world_grid.zig").Grid;
const Kind = @import("../game/simulation/entities.zig").Kind;
const terrain = @import("edit_ground.zig");
const decor = @import("edit_scenery.zig");
const transport = @import("edit_transport.zig");
const fence = @import("edit_fence.zig");
const routes = @import("edit_routes.zig");
const lakes = @import("lakes.zig");
const Scenery = @import("../presentation/scenery.zig").Scenery;
const lots = @import("../game/buildings/building_world.zig");
const feed = @import("../game/buildings/building_feed.zig");
const Table = @import("../game/buildings/building_records.zig").Table;
const Map = park.map.Map;
const Allocator = std.mem.Allocator;

pub const max_actions = 4096;
pub const max_bytes = 1024 * 1024;
pub const Invoice = @import("../game/economy/economy_land.zig").Invoice;
pub const Line = @import("edit_line.zig").Line;
pub const Bulldoze = @import("edit_bulldoze.zig").Bulldoze;
pub const Axis = fence.Axis;
const ToolUnlock = @import("content").research.ToolUnlock;
pub const Tool = enum {
    raise,
    lower,
    level,
    smooth,
    path,
    road,
    track,
    bollard,
    remove_bollard,
    remove_path,
    remove_road,
    remove_track,
    bridge_foot,
    bridge_road,
    bridge_track,
    remove_bridge,
    tree,
    giant_tree,
    rock,
    clear,
    fence,
    high_fence,
    gate,
    open_gate,
    close_gate,
    ungate,
    remove_fence,
    low_plant,

    fn unlockId(tool: Tool) []const u8 {
        // Track bridges share the rail project. Ordinary tool names can
        // also match custom building IDs, so preserve the fallback.
        return if (tool == .bridge_track) @tagName(ToolUnlock.track) else @tagName(tool);
    }
};

comptime {
    for (std.enums.values(ToolUnlock)) |id| {
        const tool: Tool = @field(Tool, @tagName(id));
        if (!std.mem.eql(u8, tool.unlockId(), @tagName(id)))
            @compileError("Unreachable tool unlock " ++ @tagName(id));
    }
}

test "research checks distinguish the two bridge permits and the track alias" {
    try std.testing.expectEqualStrings("bridge_foot", Tool.bridge_foot.unlockId());
    try std.testing.expectEqualStrings("bridge_road", Tool.bridge_road.unlockId());
    try std.testing.expectEqualStrings("track", Tool.bridge_track.unlockId());
}

pub const Action = struct {
    tool: Tool,
    x: u16,
    z: u16,
    width: u16 = 1,
    depth: u16 = 1,
    amount: f64 = 1,
    axis: Axis = .x,
    length: u16 = 1,
    shape: u8 = 0,
    size: u8 = 0,
};

/// BuildTool._commit_fence collects usable sections on both sides of
/// obstructions. Keep explicit, scripted edit batches strictly atomic.
pub const FenceDrag = struct {
    // MAP1 accepts at most 1024 cells on each side. Alternate usable and
    // blocked edges to get the largest possible number of separate runs.
    pub const Batch = [512]Action;
    gaps: std.StaticBitSet(1024) = .empty,
    reason: ?anyerror = null,

    pub fn plan(s: *const Simulation, a: Action) FenceDrag {
        var out = FenceDrag{};
        if (a.tool != .fence and a.tool != .high_fence) return out;
        const site = fence.Site.read(s.input.map);
        const n = site.h.n;
        if (a.x > n or a.z > n or a.length == 0 or a.length > n - (if (a.axis == .x) a.x else a.z))
            return .{ .reason = error.InvalidFenceBounds };
        const m = &park.world.get().map;
        const plane = if (a.axis == .x) m.fence_h else m.fence_v;
        for (0..a.length) |i| {
            const edge = fence.Edge{ .axis = a.axis, .x = a.x + if (a.axis == .x) i else 0, .z = a.z + if (a.axis == .z) i else 0 };
            if (plane[edge.index(n)] != 0) continue;
            site.check(edge) catch |err| {
                if (out.reason == null) out.reason = err;
                out.gaps.set(i);
            };
        }
        return out;
    }

    pub fn actions(self: *const FenceDrag, a: Action, storage: *Batch) ![]const Action {
        if (self.reason) |why| if (why == error.InvalidFenceBounds) return why;
        var count: usize = 0;
        var i: u16 = 0;
        while (i < a.length) {
            if (self.gaps.isSet(i)) {
                i += 1;
                continue;
            }
            const start = i;
            while (i < a.length and !self.gaps.isSet(i)) i += 1;
            var segment = a;
            if (a.axis == .x) segment.x += start else segment.z += start;
            segment.length = i - start;
            storage[count] = segment;
            count += 1;
        }
        if (count == 0) return self.reason orelse error.NoChange;
        return storage[0..count];
    }
};

pub fn apply(s: *Simulation, actions: []const Action) !void {
    const cost = try purchase(s, actions);
    cost.pay(s, 0);
}

/// Validate the price of the final draft. The caller records the payment
/// directly after successful publication, alongside the command result.
pub fn purchase(s: *Simulation, actions: []const Action) !Invoice {
    return batch(s, actions, true);
}

/// The brush preview follows the same bank, patch and connected-bridge
/// rules as a purchase. Only the final click publishes and checks funds.
pub fn quote(s: *Simulation, action: Action, route: ?Line) !Invoice {
    if (route) |req| return (try quoteLine(s, req)).invoice;
    return quoteBatch(s, &.{action});
}

pub fn quoteBatch(s: *Simulation, actions: []const Action) !Invoice {
    return batch(s, actions, false);
}

fn batch(s: *Simulation, actions: []const Action, submit: bool) !Invoice {
    if (actions.len == 0 or actions.len > max_actions) return error.InvalidEditCount;
    var draft = try Draft.init(s);
    defer draft.deinit();
    for (actions) |action| {
        switch (action.tool) {
            .raise, .lower, .smooth, .level => {},
            else => break,
        }
    } else try draft.grading(s);
    for (actions) |action| {
        if (s.research) |*state| try state.checkUnlock(s.catalog.?.data(), action.tool.unlockId());
        try draft.paint(action);
    }
    return finish(s, &draft, 0, submit);
}

pub const LineQuote = struct {
    invoice: Invoice,
    warning: ?anyerror,
};

pub fn quoteLine(s: *Simulation, req: Line) !LineQuote {
    return stroke(s, req, false);
}

pub fn line(s: *Simulation, req: Line) !Invoice {
    return (try stroke(s, req, true)).invoice;
}

fn stroke(s: *Simulation, req: Line, submit: bool) !LineQuote {
    var draft = try Draft.init(s);
    defer draft.deinit();
    var bridges = true;
    if (s.research) |*state| {
        const data = s.catalog.?.data();
        try state.checkUnlock(data, @tagName(req.tool));
        bridges = state.required(data, @tagName(if (req.tool == .path) ToolUnlock.bridge_foot else ToolUnlock.bridge_road)) == null;
    }
    const plan = try req.plan(&draft.grid, bridges);
    if (!plan.changed) return plan.warning orelse error.NoChange;
    return .{
        .invoice = try finish(s, &draft, plan.banks, submit),
        .warning = plan.warning,
    };
}

fn finish(s: *Simulation, draft: *Draft, road_banks: u64, submit: bool) !Invoice {
    var cost: Invoice = .{};
    if (s.isReserve()) {
        if (submit) try draft.publish(s);
        return .{};
    }
    if (s.economy) |*e| {
        var original = try Grid.view(s.allocator, s.input.map);
        defer original.deinit();
        cost = try @import("../game/economy/economy_land.zig").invoice(&original, &draft.grid, draft.changed, &s.catalog.?.data().settings, s.scenery.rows);
        // BuildTool._road_cells excludes the new banks in the bridge plan.
        cost.construction -= road_banks * s.catalog.?.data().settings.cost_road;
        if (!submit) return cost;
        try e.check(.{ .category = .construction, .amount = cost.construction });
        try e.check(.{ .category = .staff_work, .amount = cost.repairs });
        if (cost.patches > std.math.maxInt(u64) - s.ops.billed.patches) return error.AccountLimit;
        if (cost.repairs != 0 and cost.construction + cost.repairs > e.cash) return error.InsufficientFunds;
    }
    if (submit) try draft.publish(s);
    return cost;
}

pub const Draft = struct {
    grid: Grid,
    changed: []decor.Change,
    version: u64,
    home: *Simulation,
    natural: bool = false,
    /// Trees that seeded themselves, for the cells changed to `wild`.
    wild: std.ArrayList(@import("../presentation/scenery.zig").Row) = .empty,
    // Only pure terrain strokes use per-corner protection. Mixed commands
    // and construction retain the all-or-nothing occupancy check. People
    // and animals never hold the ground: residents follow it in reground.
    guards: ?[]const terrain.Guard = null,
    /// Meters the lakes stand below full on the new map (lakes.zig).
    drop: f64,
    /// Let each lake take the steps that drinking has moved it.
    drunk: bool = false,

    pub fn grading(self: *Draft, s: *Simulation) !void {
        const guards = try self.grid.arena.allocator().alloc(terrain.Guard, self.grid.water.len);
        @memset(guards, .open);
        const mask = ResidentMask{ .map = &park.world.get().map, .guards = guards };
        const reg = &s.population.?.registry;
        for (0..reg.slots(.vehicle)) |i| {
            const h = reg.handle(.vehicle, i) orelse continue;
            const e = reg.get(h).?;
            if (e.visible and !@import("../game/vehicles/vehicle_garage.zig").parkedAtPost(s, h, e))
                mask.mark(e.x, e.z, .fixed);
        }
        // Walk-through gardens include paved cells within their foundation.
        // Those have no built flag, but must stay level with the rest.
        if (s.catalog) |*catalog| {
            const data = catalog.data();
            for (s.buildings.rows.items) |e| {
                if (!e.definition(data).walks) continue;
                const w, const d = e.size(data);
                for (e.site.z..e.site.z + d) |z| {
                    const i = z * self.grid.h.n + e.site.x;
                    @memset(guards[i..][0..w], .fixed);
                }
            }
        }
        self.guards = guards;
    }

    const ResidentMask = struct {
        map: *const Map,
        guards: []terrain.Guard,
        fn mark(mask: ResidentMask, x: f64, z: f64, kind: terrain.Guard) void {
            const c = mask.map.cellOf(x, z);
            if (mask.map.inBounds(c.x, c.z)) mask.guards[mask.map.index(c.x, c.z)] = kind;
        }
    };

    pub fn init(s: *Simulation) !Draft {
        if (s.population == null) return error.CaptureRequired;
        if (s.input.graph_version >= 1 << 53) return error.GraphVersionOverflow;
        var g = try Grid.restoreInto(s.allocator, s.input.map, try takeSpare(s));
        errdefer g.deinit();
        const changed = try g.arena.allocator().alloc(decor.Change, g.water.len);
        decor.initChanges(&g, changed, s.scenery.rows);
        return .{ .grid = g, .changed = changed, .version = s.input.graph_version, .home = s, .drop = park.world.get().map.lake_drop };
    }

    pub fn deinit(self: *Draft) void {
        if (self.grid.takeBuffer()) |b| giveSpare(self.home, b);
        self.grid.deinit();
        self.* = undefined;
    }

    pub fn paint(self: *Draft, a: Action) !void {
        const g = &self.grid;
        if (a.width == 0 or a.depth == 0 or a.length == 0 or !std.math.isFinite(a.amount)) return error.InvalidEditBounds;
        switch (a.tool) {
            inline .raise, .lower, .level, .smooth => |tool| try terrain.grade(g, @field(terrain.Tool, @tagName(tool)), a.x, a.z, a.width, a.depth, a.amount, self.guards),
            inline .tree, .giant_tree, .rock, .low_plant, .clear => |tool| try decor.apply(g, self.changed, @field(decor.Tool, @tagName(tool)), a.x, a.z, a.width, a.depth, a.shape, a.size),
            inline .fence, .high_fence, .gate, .open_gate, .close_gate, .ungate, .remove_fence => |tool| try fence.apply(g, @field(fence.Tool, @tagName(tool)), a.axis, a.x, a.z, a.length),
            inline else => |tool| try transport.apply(g, @field(transport.Tool, @tagName(tool)), a.x, a.z, a.width, a.depth),
        }
    }

    pub fn publish(self: *Draft, s: *Simulation) !void {
        return self.publishWith(s, &s.buildings);
    }

    /// The caller owns any pending table until the new map, feeders and
    /// visual rows are fully validated. Nothing here changes the table.
    pub fn publishWith(self: *Draft, s: *Simulation, buildings: *const Table) !void {
        return self.install(s, buildings, false);
    }

    /// Natural damage can only knock down obstacles. An animal already
    /// walking by a tree or fence must not block its removal.
    pub fn breach(self: *Draft, s: *Simulation) !void {
        return self.install(s, &s.buildings, true);
    }

    /// Put a wild tree, `row`, on its cell, in place of a smaller one there.
    pub fn grow(self: *Draft, cell: usize, row: @import("../presentation/scenery.zig").Row) !void {
        try self.wild.append(self.grid.arena.allocator(), row);
        std.debug.assert(!self.changed[cell].existing_rock);
        if (self.grid.tree[cell] == 0) self.grid.tree[cell] = park.map.TREE;
        self.changed[cell].op = .wild;
    }

    /// Take a dead or felled tree away and leave the low plants around it.
    pub fn fell(self: *Draft, cell: usize) void {
        self.grid.tree[cell] = 0;
        self.changed[cell].op = .clear;
    }

    /// A step of the lakes or the woods. The people and animals in the way wade or walk on.
    pub fn level(self: *Draft, s: *Simulation) !void {
        return self.install(s, &s.buildings, true);
    }

    fn install(self: *Draft, s: *Simulation, buildings: *const Table, breach_only: bool) !void {
        const a = s.allocator;
        const old = &park.world.get().map;
        const g = &self.grid;
        if (s.input.graph_version != self.version or old.n != g.h.n) return error.StaleEdit;
        // A dig or a lake step wets and dries cells by the lakes' own level.
        var waters: lakes.Plan = .{};
        errdefer waters.deinit(old);
        if (s.hasLakes()) {
            old.settle();
            const same_ground = std.mem.eql(f32, g.heights, old.field.heights);
            try lakes.prepare(self, old, same_ground, &waters);
        }
        try fence.pruneOpen(g);
        decor.clearObstructions(g, self.changed, old);
        const data = if (s.catalog) |*c| c.data() else null;
        const projected = if (data) |d| try lots.project(g, buildings, d, s.time.tick) else null;
        var next: Map = undefined;
        next.init();
        errdefer next.releaseExcept(old);
        const section = try g.bakeFrom(a, &next, if (patching) .{ .map = old, .bytes = s.input.map } else null);
        errdefer g.giveBack(a, section);
        next.lake_drop = self.drop;
        if (s.hasLakes()) lakes.finish(&waters, &next);
        if (verify) try check(a, section, &next);
        if (!breach_only and self.guards == null) try visitResidents(s, true, MapChange{ .old = old, .next = &next }, protect);
        if (data) |d| try lots.checkDoors(&next, buildings, d);
        const herd = &s.population.?.herd;
        var feeders = if (data) |d| try feed.Update.prepare(&next, herd, d, s.buildings.rows.items, buildings.rows.items, s.time.tick) else null;
        defer if (feeders) |*f| f.deinit();
        var placements = Scenery{ .allocator = a, .rows = try decor.rebuild(a, g, self.changed, s.input.seed, s.scenery.rows, old, &next, self.wild.items, projected) };
        errdefer placements.deinit();
        const scene = try Scenery.encode(a, placements.rows);
        errdefer a.free(scene);
        // An imported capture can have a different sample layout. The
        // comparison excludes just the probes, never the authoritative data.
        const samples = g.h.probes * @sizeOf(@import("world.zig").Probe);
        const same_map = if (g.changed) |changed| !changed else std.mem.eql(u8, section[0 .. section.len - samples], s.input.map[0 .. s.input.map.len - samples]);
        // Rows, not the stored bytes: loading replaces a removed tree kind
        // (`scenery.withoutWillow`), which alone is no edit.
        if (same_map and std.mem.eql(u8, std.mem.sliceAsBytes(s.scenery.rows), std.mem.sliceAsBytes(placements.rows))) return error.NoChange;
        // The lakes' and woods' own edits stop only the animals whose way
        // they flood or dry out. Trees block nobody.
        const stepped = self.drunk or self.drop != old.lake_drop;
        const quiet = self.natural or stepped;
        const moved = try g.arena.allocator().alloc(u8, if (quiet) g.water.len else 0);
        // Caches may key on the address of the native map and a revision.
        // This replacement reuses the address, so all revisions must advance.
        inline for (.{ "rev", "ground_rev", "cells_rev", "tree_rev", "fence_rev", "region_rev", "road_rev" }) |name|
            @field(next, name) = @field(old, name) + 1;
        next.markBaked();
        @import("../game/wildlife/wild_trees.zig").edited(s, self.changed, self.natural);
        if (self.guards != null or g.bank_grades.count() > 0 or stepped) routes.reground(&s.population.?, &s.visitors, old, &next);
        const shore: ?routes.Shoreline = if (!quiet) null else .{ .moved = moved, .version = s.input.graph_version };
        for (moved, old.flags[0..moved.len], next.flags[0..moved.len]) |*on, was, now| on.* = (was ^ now) & park.map.WATER;
        old.releaseExcept(&next);
        old.* = next;
        s.gates.reapply(old);
        s.scenery.deinit();
        s.scenery = placements;
        var spare: []u8 = &.{};
        if (s.landscape) |prev| {
            a.free(prev.scenery);
            if (prev.spare.len != 0) a.free(prev.spare);
            spare = prev.map;
        }
        s.landscape = .{ .map = section, .scenery = scene, .spare = spare, .natural = self.natural };
        s.input.map = section;
        s.input.scenery = scene;
        s.input.graph_version += 1;
        if (feeders) |*f| f.install(herd);
        routes.refresh(&s.population.?, &s.visitors, s.input.graph_version, shore);
    }
};

/// A buffer the length of the map section for an edit to work in: the one
/// kept from the last edit when it fits, so no fresh memory is mapped.
fn takeSpare(s: *Simulation) ![]u8 {
    if (s.landscape) |*l| {
        if (l.spare.len == s.input.map.len) {
            defer l.spare = &.{};
            return l.spare;
        }
    }
    return s.allocator.alloc(u8, s.input.map.len);
}

fn giveSpare(s: *Simulation, buffer: []u8) void {
    if (s.landscape) |*l| {
        if (l.spare.len == 0 and buffer.len == s.input.map.len) {
            l.spare = buffer;
            return;
        }
    }
    s.allocator.free(buffer);
}

/// Build each edited map by patching the last one (false: from the bytes alone).
pub var patching = true;

/// Check every patched map against a whole rebuild from the same bytes (tests).
pub var verify = @import("builtin").is_test;

fn check(a: Allocator, section: []const u8, next: *Map) !void {
    const copy = try a.dupe(u8, section);
    defer a.free(copy);
    var full: Map = undefined;
    full.init();
    defer full.deinit();
    try @import("world.zig").finish(&full, copy, a);
    if (!std.mem.eql(u8, copy, section)) return error.PatchedSectionDiffers;
    if (@import("world.zig").same(&full, next)) |part| {
        std.log.err("patched map differs from a whole rebuild in {s}", .{part});
        return error.PatchedMapDiffers;
    }
}

/// A brush must omit the same people, vehicles and animals protected at commit.
pub fn visitResidents(s: *Simulation, include_dinosaurs: bool, context: anytype, comptime visit: anytype) !void {
    const p = &s.population.?;
    for (std.enums.values(Kind)) |kind| {
        if (kind == .dinosaur and !include_dinosaurs) continue;
        for (0..p.registry.slots(kind)) |i| {
            const h = p.registry.handle(kind, i) orelse continue;
            const e = p.registry.get(h).?;
            if (kind == .vehicle and @import("../game/vehicles/vehicle_garage.zig").parkedAtPost(s, h, e)) continue;
            if (e.visible) try visit(context, e.x, e.z);
        }
    }
    const k = p.herd.kernel;
    for (k.s_live, 0..) |active, i| {
        if (active == 0) continue;
        const stock = k.stockRow(i);
        // A fallen goat or pig keeps its row while there is meat to cut.
        // It cannot walk away, and must not reserve a construction site.
        if (stock.has(park.animals.SF.SF_DEAD | park.animals.SF.SF_GONE)) continue;
        try visit(context, stock.x, stock.z);
    }
}

const MapChange = struct { old: *const Map, next: *const Map };

fn protect(maps: MapChange, x: f64, z: f64) !void {
    const old = maps.old;
    const next = maps.next;
    const extent = old.field.cell * @as(f64, @floatFromInt(old.n));
    if (!(x >= 0 and x < extent and z >= 0 and z < extent)) return;
    const n: usize = @intCast(old.n);
    const cx: usize = @intFromFloat(x / old.field.cell);
    const cz: usize = @intFromFloat(z / old.field.cell);
    const i = cz * n + cx;
    const v = cz * (n + 1) + cx;
    // A crew can be partway out of its bay as the garage moves. Lifting
    // a footprint off unchanged, walkable ground leaves the vehicle safe.
    // Putting anything in its place or changing the surface still fails.
    const freed = old.flags[i] == park.map.BUILT and next.flags[i] == park.map.WALK;
    if ((!freed and old.flags[i] != next.flags[i]) or old.tree[i] != next.tree[i] or old.bridge[i] != next.bridge[i] or
        old.deck[i] != next.deck[i] or old.groundY(x, z) != next.groundY(x, z) or
        old.fence_h[i] != next.fence_h[i] or old.fence_h[i + n] != next.fence_h[i + n] or
        old.fence_v[v] != next.fence_v[v] or old.fence_v[v + 1] != next.fence_v[v + 1])
        return error.OccupiedByResident;
}

test {
    _ = @import("edit_test.zig");
}

/// Select one standing section in stable plane order. Damage above zero
/// lives only in MAP1, with no graph or mesh rebuild until a breach.
pub fn strike(s: *Simulation, rng: *park.rng.Rng, damage: f32) !void {
    const m = &park.world.get().map;
    const n: usize = @intCast(m.n);
    const standing = m.fence_h.len + m.fence_v.len -
        std.mem.countScalar(u8, m.fence_h, 0) - std.mem.countScalar(u8, m.fence_v, 0);
    if (standing == 0) return;
    var pick = rng.below(standing);
    for ([_][]const u8{ m.fence_h, m.fence_v }, [_]Axis{ .x, .z }) |plane, axis| {
        const stride = if (axis == .x) n else n + 1;
        for (plane, 0..) |kind, i| {
            if (kind == 0) continue;
            if (pick != 0) {
                pick -= 1;
                continue;
            }
            return damageFence(s, .{ .x = i % stride, .z = i / stride, .axis = axis }, damage);
        }
    }
    unreachable;
}

pub fn damageFence(s: *Simulation, edge: fence.Edge, damage: f32) !void {
    var in = std.Io.Reader.fixed(s.input.map);
    const h = try in.takeStruct(@import("world.zig").Header, .little);
    const plane = if (edge.axis == .x) h.offset(.hp_h) else h.offset(.hp_v);
    const at = plane + @sizeOf(f32) * edge.index(h.n);
    const hp: f32 = @bitCast(std.mem.readInt(u32, s.input.map[at..][0..4], .little));
    if (hp > damage) {
        std.mem.writeInt(u32, (try writableMap(s))[at..][0..4], @bitCast(hp - damage), .little);
    } else {
        var draft = try Draft.init(s);
        defer draft.deinit();
        edge.hp(&draft.grid).* = @import("../game/staff/operation_fence.zig").destroyed;
        try draft.breach(s);
    }
    s.ops.fences.graph = null;
    s.events.emit(.{
        .tick = s.time.tick,
        .kind = if (hp > damage) .fence_damaged else .fence_broken,
        .history_only = hp > damage and @import("../game/staff/dispatch.zig").maintenanceStaffed(s),
        .value = edge.id(),
        .detail = @tagName(edge.axis),
    });
}

/// Copy borrowed checkpoint bytes before an in-place maintenance update.
/// Such an update must leave every layer the native map takes from the section
/// as it is (fence health above zero, grass cuts written to both): the next edit
/// patches the live map from these bytes (world_patch.zig) and trusts that.
pub fn writableMap(s: *Simulation) ![]u8 {
    if (s.landscape == null) {
        const bytes = try s.allocator.dupe(u8, s.input.map);
        errdefer s.allocator.free(bytes);
        const scene = try s.allocator.dupe(u8, s.input.scenery);
        s.landscape = .{ .map = bytes, .scenery = scene };
        s.input.map = bytes;
        s.input.scenery = scene;
    }
    return s.landscape.?.map;
}
