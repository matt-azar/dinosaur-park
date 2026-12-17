//! The pact reserves at least a quarter of all accessible island land.
//! Use the same flood, access cells and feeder clocks as park operations.
const std = @import("std");
const park = @import("park");
const Sim = @import("simulation.zig").Simulation;
const story = @import("story.zig");
const Sides = @import("building_feed.zig").Sides;
const Edge = @import("edit_fence.zig").Edge;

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
    var g = try @import("world_grid.zig").Grid.restore(s.allocator, s.input.map);
    defer g.deinit();
    for (gaps) |id| {
        const edge = Edge.decode(id);
        edge.hp(&g).* = @import("edit_fence.zig").health[edge.kind(&g).*];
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
            story.journal(s, if (st.flags.rachel) .search else .peace, st.wild_size);
            @import("plot.zig").reopen(s);
        } else if (st.flags.breach or st.flags.line_down) story.journal(s, .repair, 0);
        st.quests.finish(.line);
        st.flags.line_down = false;
        st.flags.breach = false;
        return;
    }
    if (st.stage != 6 or st.flags.breach) return;
    if (try accidental(s)) {
        st.line_graph = s.input.graph_version;
        if (!st.flags.line_down) story.journal(s, .damaged, 0);
        st.flags.line_down = true;
        return;
    }
    st.flags.line_down = false;
    st.flags.breach = true;
    st.quests.finished[@backingInt(story.Quest.line)] = false;
    story.journal(s, .breach, line.obstacle);
}
