//! The pact reserves at least a quarter of all accessible island land.
//! Use the same flood, access cells and feeder clocks as park operations.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const story = @import("story.zig");
const Sides = @import("../buildings/building_feed.zig").Sides;
const Edge = @import("../../world/edit_fence.zig").Edge;

pub const Status = struct {
    split: bool = false,
    cell: i32 = -1,
    size: u32 = 0,
    obstacle: u32 = 0,
    pub fn fed(self: Status) bool {
        return self.cell >= 0;
    }
};
pub fn wildRegion(s: *const Sim) i32 {
    const m = &park.world.get().map;
    const cell = s.story.wild;
    if (cell < 0 or cell >= m.n * m.n) return -1;
    m.settle();
    return m.region[@intCast(cell)];
}

pub fn status(s: *const Sim) Status {
    return measure(s, &park.world.get().map);
}
fn measure(s: *const Sim, m: *park.map.Map) Status {
    const h = &s.population.?.herd;
    m.settle();
    const previous = if (s.story.wild < 0) -1 else m.region[@intCast(s.story.wild)];
    var land: usize = 0;
    var r: i32 = 0;
    while (m.regionInfo(r)) |info| : (r += 1) land += info.cells.len;
    var result = Status{};
    if (land == 0) return result;
    // No more than four regions can reach the size threshold, so the
    // work below is bounded even on maps with thousands of tiny pens.
    r = 0;
    regions: while (m.regionInfo(r)) |info| : (r += 1) {
        if (info.public or 4 * info.cells.len < land) continue;
        var access: i32 = -1;
        var next: usize = 0;
        for (s.buildings.rows.items) |lot| {
            const b = lot.definition(s.catalog.?.data());
            const feeder = b.diet == .carnivore;
            if (feeder) {
                const idx = next;
                next += 1;
                if (lot.ready > s.time.tick or lot.broken or idx >= h.stock.feeders.len or !h.stock.feeders[idx].on) continue;
            }
            var sides = Sides.start(b, lot.site);
            while (sides.next(m)) |side| {
                if (m.region[@intCast(side.access)] != r) continue;
                if (!feeder) {
                    if (previous == r) result.obstacle = lot.id;
                    continue :regions;
                }
                access = side.access;
            }
        }
        for (h.kernel.d_live, 0..) |live, i| {
            if (live == 0) continue;
            const d = h.kernel.dinoRow(i);
            if (d.has(park.spatial.DEAD | park.spatial.CARRIED)) continue;
            const p = &h.plans[i];
            const c = m.cellOf(d.x, d.z);
            const region = if ((m.isWater(c.x, c.z) or p.wild.airborne or p.wild.foray >= 0) and p.home >= 0) m.region[@intCast(p.home)] else m.regionAt(c.x, c.z);
            if (region == r) continue :regions;
        }
        result.split = true;
        if (access >= 0) {
            result.cell = access;
            result.size = @intCast(info.cells.len);
        }
    }
    return result;
}
/// Once a fence breaks, the flood merges both sides of the line. A
/// building on the park side now looks like a trespass. Ask whether
/// mending the damaged sections alone would restore the pact. The
/// temporary flood stays private and is needed once per damaged graph.
fn accidental(s: *Sim) !bool {
    const r = wildRegion(s);
    if (r < 0) return false;
    if (s.story.flags.line_down and s.story.line_graph == s.input.graph_version) return true;
    const m = &park.world.get().map;
    try s.ops.fences.refresh(s);
    const gaps = s.ops.fences.gaps.items;
    for (gaps) |id| {
        const sides = Edge.decode(id).cells(@intCast(m.n));
        if (sides[0] == null or sides[1] == null) continue;
        if (m.region[sides[0].?] == r or m.region[sides[1].?] == r) break;
    } else return false;
    var g = try @import("../../world/world_grid.zig").Grid.restore(s.allocator, s.input.map);
    defer g.deinit();
    for (gaps) |id| {
        const edge = Edge.decode(id);
        edge.hp(&g).* = @import("../../world/edit_fence.zig").health[edge.kind(&g).*];
    }
    var repaired: park.map.Map = undefined;
    repaired.init();
    defer repaired.deinit();
    const copy = try g.bake(s.allocator, &repaired);
    defer s.allocator.free(copy);
    return measure(s, &repaired).fed();
}

pub fn observe(s: *Sim) !void {
    const st = &s.story;
    if (st.stage != 3 and st.stage != 6 and st.stage != 7) return;
    const line = status(s);
    if (line.fed()) {
        st.wild = line.cell;
        st.wild_size = line.size;
        if (st.stage != 6) {
            st.stage = 6;
            st.quests.finish(.choice);
            if (st.quests.has(.rachel)) st.quests.finish(.rachel);
            if (st.quests.has(.chase)) st.quests.finish(.chase);
            try story.journal(s, if (st.flags.rachel) .search else .peace, st.wild_size);
            try @import("plot.zig").reopen(s);
        } else if (st.flags.breach or st.flags.line_down) try story.journal(s, .repair, 0);
        st.quests.finish(.line);
        st.flags.line_down = false;
        st.flags.breach = false;
        return;
    }
    if (st.stage != 6 or st.flags.breach) return;
    if (try accidental(s)) {
        st.line_graph = s.input.graph_version;
        if (!st.flags.line_down) try story.journal(s, .damaged, 0);
        st.flags.line_down = true;
        return;
    }
    st.flags.line_down = false;
    st.flags.breach = true;
    st.quests.finished[@backingInt(story.Quest.line)] = false;
    var buf: [196]u8 = undefined;
    try story.journalDetail(s, .breach, line.obstacle, 0, try breach(s).describe(&buf));
}

/// Nonblocking previews. A damaged line can merge the two floods. In
/// that state the old side is ambiguous until the mechanics repair it.
pub fn beyond(s: *const Sim, x: u16, z: u16, width: u16, depth: u16) bool {
    if (s.story.stage != 6 or s.story.flags.line_down) return false;
    const r = wildRegion(s);
    if (r < 0) return false;
    const m = &park.world.get().map;
    const end_x = @min(m.n, @as(i64, x) + width);
    const end_z = @min(m.n, @as(i64, z) + depth);
    var j: i64 = z;
    while (j < end_z) : (j += 1) {
        var i: i64 = x;
        while (i < end_x) : (i += 1) {
            if (m.regionAt(i, j) == r) return true;
        }
    }
    return false;
}

pub fn boundary(s: *const Sim, edge: Edge) bool {
    if (s.story.stage != 6 or s.story.flags.line_down) return false;
    const r = wildRegion(s);
    if (r < 0) return false;
    const map = &park.world.get().map;
    const n: usize = @intCast(map.n);
    if (edge.x >= n or edge.z >= n) return false;
    const pair = edge.cells(n);
    const a = pair[0] orelse return false;
    const b = pair[1] orelse return false;
    return (map.region[a] == r) != (map.region[b] == r);
}

pub fn offering(s: *const Sim, id: u32) bool {
    if (s.story.stage != 6 or s.story.flags.line_down) return false;
    const r = wildRegion(s);
    if (r < 0) return false;
    const map = &park.world.get().map;
    const data = s.catalog.?.data();
    var mine = false;
    for (s.buildings.rows.items) |lot| {
        if (!lot.feeding or lot.broken or lot.ready > s.time.tick) continue;
        const b = lot.definition(data);
        if (b.diet != .carnivore) continue;
        var sides = Sides.start(b, lot.site);
        while (sides.next(map)) |side| {
            if (map.region[@intCast(side.access)] != r) continue;
            if (lot.id != id) return false;
            mine = true;
            break;
        }
    }
    return mine;
}

pub const Breach = struct {
    cause: enum { covered, opened, building, animal, path, switched_off, missing, small },
    cell: i32 = -1,
    lot: u32 = 0,
    name: []const u8 = "",

    pub fn describe(b: Breach, buf: []u8) ![]const u8 {
        return switch (b.cause) {
            .covered => "A building or a pond covers the land we left to Moby.",
            .opened => "There is a gap in the fence line.",
            .building => try std.fmt.bufPrint(buf, "The {s} stands beyond the line.", .{b.name}),
            .animal => try std.fmt.bufPrint(buf, "{s} is beyond the line.", .{b.name}),
            .path => "A guest path reaches beyond the line.",
            .switched_off => "The Livestock Feeder on Moby’s side is switched off.",
            .missing => "Moby’s side has no working Livestock Feeder.",
            .small => "Less than a quarter of the island’s land is left to Moby.",
        };
    }
};

/// Name the current obstruction. Never use a stored pointer or the old
/// region number because the player can move the obstruction while paused.
pub fn breach(s: *const Sim) Breach {
    const r = wildRegion(s);
    const m = &park.world.get().map;
    const info = m.regionInfo(r) orelse return .{ .cause = .covered, .cell = s.story.wild };
    const old: u64 = s.story.wild_size;
    if (old > 0 and 100 * info.cells.len > 105 * old + 800) return .{ .cause = .opened, .cell = s.story.wild };
    var on = false;
    var off: u32 = 0;
    const data = s.catalog.?.data();
    for (s.buildings.rows.items) |lot| {
        const b = lot.definition(data);
        var sides = Sides.start(b, lot.site);
        while (sides.next(m)) |side| {
            if (m.region[@intCast(side.access)] != r) continue;
            if (b.diet != .carnivore) return .{ .cause = .building, .lot = lot.id, .name = b.name };
            if (lot.feeding and !lot.broken and lot.ready <= s.time.tick) {
                on = true;
            } else if (!lot.feeding) off = lot.id;
            break;
        }
    }
    const h = &s.population.?.herd;
    for (h.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = h.kernel.dinoRow(i);
        if (d.has(park.spatial.DEAD | park.spatial.CARRIED)) continue;
        const p = &h.plans[i];
        const c = m.cellOf(d.x, d.z);
        const region = if ((m.isWater(c.x, c.z) or p.wild.airborne or p.wild.foray >= 0) and p.home >= 0) m.region[@intCast(p.home)] else m.regionAt(c.x, c.z);
        if (region != r) continue;
        const at: i32 = if (m.inBounds(c.x, c.z)) @intCast(m.index(c.x, c.z)) else s.story.wild;
        const name = if (p.wild.name_len != 0) p.wild.label() else data.species[p.wild.species].name;
        return .{ .cause = .animal, .name = name, .cell = at };
    }
    if (info.public) {
        for (info.cells) |cell| {
            if (m.flags[@intCast(cell)] & park.map.PATH != 0) return .{ .cause = .path, .cell = @intCast(cell) };
        }
        return .{ .cause = .path, .cell = s.story.wild };
    }
    if (!on and off != 0) return .{ .cause = .switched_off, .lot = off };
    return .{ .cause = if (on) .small else .missing, .cell = s.story.wild };
}
