//! Overnight losses in the white rex story. Pick only live, enclosed
//! animals. Protect the last of a species and avoid an early predator
//! escape when a gentler enclosure has a fence we can use instead.
const std = @import("std");
const park = @import("park");
const sp = park.spatial;
const Edge = @import("../../world/edit_fence.zig").Edge;
const Sim = @import("../simulation/simulation.zig").Simulation;
const Rng = park.rng.Rng;
const story = @import("story.zig");
const exhibits = @import("../visitors/exhibits.zig");

pub fn countFences() u32 {
    const m = &park.world.get().map;
    var count: u32 = 0;
    for ([_][]const u8{ m.fence_h, m.fence_v }) |plane| for (plane) |f| {
        count += @intFromBool(f != park.map.FENCE_NONE);
    };
    return count;
}

pub fn chance(st: *const story.State) f64 {
    if (!st.flags.warned or st.stage < 1 or st.stage > 3) return 0;
    const rate = @min(0.8, 0.33 + 0.11 * @as(f64, @floatFromInt(st.incidents)));
    return if (st.grew) rate else rate * 0.5;
}
pub fn vanish(s: *Sim, rng: *Rng) !bool {
    const pop = &s.population.?;
    const h = &pop.herd;
    const k = h.kernel;
    var count: [256]u32 = @splat(0);
    for (k.d_live, 0..) |live, i| {
        if (live == 0 or k.dinoRow(i).has(sp.DEAD)) continue;
        count[h.plans[i].wild.species] += 1;
    }
    var picked: ?usize = null;
    var n: u64 = 0;
    for (k.d_live, 0..) |live, i| {
        if (live == 0 or k.dinoRow(i).has(sp.DEAD | sp.CARRIED | sp.CARNIVORE)) continue;
        const wild = &h.plans[i].wild;
        if (wild.loose or count[wild.species] < 2 or exhibits.regionOf(h, i) < 0) continue;
        const handle = pop.registry.handle(.dinosaur, i) orelse continue;
        @import("../staff/operations.zig").checkRemoval(s, handle) catch continue;
        n += 1;
        if (rng.below(n) == 0) picked = i;
    }
    const i = picked orelse return false;
    const handle = pop.registry.handle(.dinosaur, i) orelse return false;
    // Removal frees the occupied animal slot. Keep the name the player
    // saw, including a unique number when they haven't given it one.
    const wild = &h.plans[i].wild;
    const species = s.catalog.?.data().species[wild.species].name;
    var text: [128]u8 = undefined;
    const name = if (wild.name_len != 0) try std.fmt.bufPrint(&text, "{s}", .{wild.label()}) else try std.fmt.bufPrint(&text, "{s} #{d:.0}", .{ species, k.dinoRow(i).number });
    if (!try pop.remove(&s.visitors, handle)) return false;
    @import("../buildings/construction.zig").refreshStock(s);
    const repeated = s.story.recorded(.lost) or s.story.recorded(.lost_again);
    try story.journalDetail(s, if (repeated) .lost_again else .lost, s.story.incidents +| 1, 0, name);
    s.events.emit(.{ .tick = s.time.tick, .kind = .removed, .subject = handle, .detail = "gone_in_the_night" });
    return true;
}
fn choose(s: *Sim, rng: *Rng) !?i32 {
    const m = &park.world.get().map;
    m.settle();
    const seen = try s.allocator.alloc(u8, m.infos.len);
    defer s.allocator.free(seen);
    @memset(seen, 0);
    const h = &s.population.?.herd;
    var gentle = false;
    for (h.kernel.d_live, 0..) |live, i| {
        if (live == 0 or h.plans[i].wild.loose or h.kernel.dinoRow(i).has(sp.DEAD)) continue;
        const r = exhibits.regionOf(h, i);
        if (r < 0) continue;
        const kind: u8 = if (h.kernel.dinoRow(i).has(sp.CARNIVORE)) 2 else 1;
        seen[@intCast(r)] = @max(seen[@intCast(r)], kind);
    }
    if (s.story.incidents < 2) gentle = std.mem.findScalar(u8, seen, 1) != null;
    var picked: ?i32 = null;
    var n: u64 = 0;
    for (seen, 0..) |kind, i| {
        if (kind == 0 or (kind == 2 and gentle)) continue;
        n += 1;
        if (rng.below(n) == 0) picked = @intCast(i);
    }
    return picked;
}

pub const Border = struct {
    region: i32,
    cursor: usize = 0,
    pub fn next(self: *Border) ?Edge {
        const m = &park.world.get().map;
        const n: usize = @intCast(m.n);
        const len = m.fence_h.len;
        while (self.cursor < 2 * len) {
            const i = self.cursor;
            self.cursor += 1;
            const plane = if (i < len) m.fence_h else m.fence_v;
            const at = if (i < len) i else i - len;
            if (plane[at] == park.map.FENCE_NONE) continue;
            const stride = n + @as(usize, @intFromBool(i >= len));
            const e = Edge{ .x = at % stride, .z = at / stride, .axis = if (i < len) .x else .z };
            if (self.region < 0) return e;
            for (e.cells(n)) |cell| if (cell) |c| {
                if (m.region[c] == self.region) return e;
            };
        }
        return null;
    }
};
pub fn point(e: Edge) [2]f64 {
    const cs = park.world.get().map.cellSize();
    const x: f64 = @floatFromInt(e.x);
    const z: f64 = @floatFromInt(e.z);
    return .{ cs * (if (e.axis == .x) x + 0.5 else x), cs * (if (e.axis == .z) z + 0.5 else z) };
}
fn dist2(p: [2]f64, q: [2]f64) f64 {
    const x = p[0] - q[0];
    const z = p[1] - q[1];
    return x * x + z * z;
}
pub fn flatten(s: *Sim, rng: *Rng) !bool {
    const region = (try choose(s, rng)) orelse return false;
    const m = &park.world.get().map;
    // A dozen uniformly sampled standing sections. Prefer the approach
    // from open ground, away from buildings and the visiting public.
    var sample: [12]Edge = undefined;
    var seen: usize = 0;
    var border = Border{ .region = region };
    while (border.next()) |e| {
        const j: usize = if (seen < sample.len) seen else @intCast(rng.below(seen + 1));
        if (j < sample.len) sample[j] = e;
        seen += 1;
    }
    if (seen == 0) return false;
    var picked = sample[0];
    var best: f64 = -1;
    for (sample[0..@min(seen, sample.len)]) |e| {
        const p = point(e);
        var nearest: f64 = std.math.inf(f64);
        for (s.buildings.rows.items) |lot| {
            const size = lot.size(s.catalog.?.data());
            const q = m.cellCenter(lot.site.x + size[0] / 2, lot.site.z + size[1] / 2);
            nearest = @min(nearest, dist2(p, .{ q.x, q.z }));
        }
        if (nearest <= best) continue;
        best = nearest;
        picked = e;
    }
    const at = point(picked);
    const count = @min(seen, 5, 2 + s.story.incidents / 2);
    var edges: [5]Edge = undefined;
    var scores: [5]f64 = @splat(std.math.inf(f64));
    border.cursor = 0;
    while (border.next()) |e| {
        const d = dist2(at, point(e));
        if (d >= scores[count - 1]) continue;
        var i = count - 1;
        while (i > 0 and d < scores[i - 1]) : (i -= 1) {
            edges[i] = edges[i - 1];
            scores[i] = scores[i - 1];
        }
        edges[i] = e;
        scores[i] = d;
    }
    // A map change replaces the flood and its cell slices. Nothing
    // borrowed from the previous map survives into installation.
    for (edges[0..count]) |e| try @import("../../world/edit.zig").damageFence(s, e, 3000);
    const repeated = s.story.recorded(.fence) or s.story.recorded(.fence_again);
    try story.journalDetail(s, if (repeated) .fence_again else .fence, s.story.incidents +| 1, @intCast(count), "");
    return true;
}
pub fn roll(s: *Sim) !void {
    const st = &s.story;
    var rng = park.world.get().random(0, 0x6e69676874);
    if (rng.float() >= chance(st)) return;
    const happened = if (rng.float() < 0.5)
        try vanish(s, &rng) or try flatten(s, &rng)
    else
        try flatten(s, &rng) or try vanish(s, &rng);
    if (!happened) return;
    st.incidents +|= 1;
    if (st.stage == 1 and st.incidents >= 3) {
        st.stage = 2;
        st.quests.finish(.nights);
        st.quests.add(.log);
        try story.journal(s, .closer, st.incidents);
    }
}
