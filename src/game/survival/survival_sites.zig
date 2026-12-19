//! One-time layout for a newly generated reserve. All foundations, trees
//! and lots are published in one draft before any animals are introduced.
const std = @import("std");
const park = @import("park");
const station = @import("survival_outpost.zig");
const records = @import("../buildings/building_records.zig");
const site = @import("../buildings/building_site.zig");
const Kind = station.Kind;
const Site = records.Site;
const Draft = @import("../../world/edit.zig").Draft;
const Sim = @import("../simulation/simulation.zig").Simulation;
const pi = std.math.pi;
const mains = [_]Kind{ .lab, .bunkhouse, .shed };
const extras = [_]Kind{ .tank, .truck, .shed };

fn real(x: anytype) f64 {
    return @floatFromInt(x);
}
fn square(x: i32) u32 {
    return @intCast(x * x);
}
fn distance(a: Site, b: Site) u32 {
    return square(@as(i32, a.x) - b.x) + square(@as(i32, a.z) - b.z);
}
fn narrow(i: anytype) u16 {
    return @intCast(i);
}

const Layout = struct {
    sim: *Sim,
    n: u16,
    home: i32,
    landing: Site,
    draft: *Draft,
    rows: *records.Table,
    rng: park.rng.Rng,
    station: station.State = .{},
    catalog: [std.enums.values(Kind).len]u16 = undefined,

    fn random(self: *Layout, low: u16, high: u16) u16 {
        return low + narrow(self.rng.below(high - low + 1));
    }
    fn rotation(self: *Layout) u8 {
        return @intCast(self.rng.below(4));
    }
    fn randomSite(self: *Layout) Site {
        return .{ .x = self.random(6, self.n - 12), .z = self.random(6, self.n - 12), .rotation = self.rotation() };
    }

    /// Keep a continuous dry ring around every foundation. This prevents
    /// the ruin from cutting the only approach to it across a narrow ridge.
    fn fits(self: *const Layout, origin: Site, w: u16, d: u16, max_grade: f64) bool {
        const x = origin.x;
        const z = origin.z;
        const n = self.n;
        if (x < 2 or z < 2 or x + w + 1 >= n or z + d + 1 >= n) return false;
        const g = &self.draft.grid;
        const m = &park.world.get().map;
        var low = std.math.inf(f64);
        var high = -std.math.inf(f64);
        for (z - 1..z + d + 1) |row| for (x - 1..x + w + 1) |col| {
            const i = row * n + col;
            if (g.built[i] != 0 or g.water[i] != 0 or m.region[i] != self.home) return false;
            if (self.station.pad != 0) {
                const pad = self.station.pad;
                if (@abs(@as(i32, @intCast(row)) - @as(i32, @intCast(pad / n))) <= 2 and
                    @abs(@as(i32, @intCast(col)) - @as(i32, @intCast(pad % n))) <= 2) return false;
            }
            if (row < z or col < x or row >= z + d or col >= x + w) continue;
            const h = g.height(i);
            low = @min(low, h);
            high = @max(high, h);
            if (high - low >= max_grade) return false;
        };
        return true;
    }

    fn crowded(self: *const Layout, origin: Site, gap: f64) bool {
        for (self.rows.rows.items) |row| if (real(distance(row.site, origin)) < gap * gap) return true;
        return false;
    }
    fn put(self: *Layout, kind: Kind, origin: Site, crate: bool) !bool {
        const kind_idx = self.catalog[@backingInt(kind)];
        const b = &self.sim.catalog.?.data().buildings[kind_idx];
        const w, const d = site.dimensions(b, origin.rotation);
        if (!self.fits(origin, w, d, if (kind == .relay) 7 else 2.5)) return false;
        const g = &self.draft.grid;
        if (kind == .relay) {
            var sum: f64 = 0;
            for (origin.z..origin.z + d) |z| for (origin.x..origin.x + w) |x| {
                sum += g.height(z * self.n + x);
            };
            try @import("../../world/edit_ground.zig").apply(g, .level, origin.x, origin.z, w, d, sum / real(w * d));
        }
        try site.place(g, b, origin);
        const door: u32 = @intCast(site.front(self.n, b, origin));
        try self.clear(narrow(door % self.n), narrow(door / self.n), 1, 1);
        const lot = self.rows.next_id;
        try self.rows.rows.append(self.sim.allocator, .{ .id = lot, .kind = kind_idx, .site = origin, .started = 0, .ready = 0 });
        self.rows.next_id += 1;
        const state = &self.station;
        state.sites[state.count] = .{
            .lot = lot,
            .kind = kind,
            .crate = if (crate) door else null,
            .story = switch (kind) {
                .relay => station.relay_note,
                .garage => station.garage_note,
                else => null,
            },
        };
        state.count += 1;
        return true;
    }
    fn clear(self: *Layout, x: u16, z: u16, w: u16, d: u16) !void {
        try self.draft.paint(.{ .tool = .clear, .x = x, .z = z, .width = w, .depth = d });
    }
    fn relay(self: *Layout) !bool {
        const g = &self.draft.grid;
        var highest = -std.math.inf(f64);
        var best: ?Site = null;
        var z: u16 = 4;
        while (z < self.n - 8) : (z += 2) {
            var x: u16 = 4;
            while (x < self.n - 8) : (x += 2) {
                const h = g.height(@as(usize, z) * self.n + x);
                const origin = Site{ .x = x, .z = z };
                if (h <= highest or distance(origin, self.landing) < 100 or !self.fits(origin, 4, 4, 7)) continue;
                highest = h;
                best = origin;
            }
        }
        var chosen = best orelse return false;
        chosen.rotation = self.rotation();
        if (!try self.put(.relay, chosen, false)) return false;
        // A flat clearing near the summit, with a dry apron. Try the
        // shipping grade before allowing steeper terrain on a sharp peak.
        for ([_]f64{ 2.5, 7 }) |max_grade| for (6..30) |r| for (0..24) |i| {
            const a = real(i) * 2 * pi / 24 + self.rng.range(0, 0.2);
            const x = @as(i32, chosen.x) + @as(i32, @intFromFloat(@round(@cos(a) * real(r))));
            const row = @as(i32, chosen.z) + @as(i32, @intFromFloat(@round(@sin(a) * real(r))));
            if (x < 2 or row < 2 or x + 7 > self.n or row + 7 > self.n) continue;
            const pad: Site = .{ .x = narrow(x), .z = narrow(row) };
            if (!self.fits(pad, 5, 5, max_grade)) continue;
            self.station.pad = (@as(u32, pad.z) + 2) * self.n + pad.x + 2;
            const h = g.height(self.station.pad);
            try @import("../../world/edit_ground.zig").apply(g, .level, pad.x, pad.z, 5, 5, h);
            try self.clear(pad.x, pad.z, 5, 5);
            return true;
        };
        // A very narrow peak still has the walkable rim guaranteed above.
        const b = &self.sim.catalog.?.data().buildings[self.catalog[@backingInt(Kind.relay)]];
        self.station.pad = @intCast(site.front(self.n, b, chosen));
        return true;
    }

    fn scatter(self: *Layout) !void {
        const want: u32 = std.math.clamp((@as(u32, self.n) * self.n + 4000) / 8000, 4, 12);
        const spacing = real(self.n) * 0.6 / @sqrt(real(want + 1));
        var placed: u32 = 0;
        for (0..6000) |attempt| {
            if (placed >= want) break;
            const origin = self.randomSite();
            // Use a looser spacing only when a small island would otherwise
            // leave a radio part without a home.
            if (distance(origin, self.landing) < 900 or self.crowded(origin, if (attempt < 3000) spacing else 9)) continue;
            if (!try self.put(mains[placed % mains.len], origin, true)) continue;
            placed += 1;
            for (0..@as(usize, @intCast(self.rng.below(3)))) |_| {
                const kind = extras[@intCast(self.rng.below(extras.len))];
                for (0..12) |_| {
                    const dx = @as(i32, self.random(0, 20)) - 10;
                    const dz = @as(i32, self.random(0, 20)) - 10;
                    if (@abs(dx) < 6 and @abs(dz) < 6) continue;
                    const x = @as(i32, origin.x) + dx;
                    const z = @as(i32, origin.z) + dz;
                    if (x < 2 or z < 2) continue;
                    const extra = Site{ .x = narrow(x), .z = narrow(z), .rotation = self.rotation() };
                    if (try self.put(kind, extra, false)) break;
                }
            }
        }
    }

    /// The old motor pool faces an open stretch of country. Prefer a
    /// sparse stand of trees and keep its exit clear for the first drive.
    fn motorPool(self: *Layout) !void {
        const Bay = @import("survival_truck.zig").Bay;
        const g = &self.draft.grid;
        const m = &park.world.get().map;
        var best: ?Site = null;
        var fewest: usize = std.math.maxInt(usize);
        var found: u32 = 0;
        trial: for (0..20_000) |attempt| {
            if (found == 200) break;
            const origin = self.randomSite();
            const far = @sqrt(real(distance(origin, self.landing)));
            const size = real(self.n);
            if (far < size * 0.18 or far > size * 0.6 or self.crowded(origin, if (attempt < 10_000) 14 else 9)) continue;
            if (!self.fits(origin, 4, 4, 2.5)) continue;
            const bay = Bay.init(origin);
            var lo = std.math.inf(f64);
            var hi = -std.math.inf(f64);
            for ([_]f64{ 5, 7, 9, 11 }) |d| for ([_]f64{ -3, -1, 1, 3 }) |side| {
                const pos = bay.world(d, side);
                const cell = m.cellOf(pos.x, pos.z);
                if (m.regionAt(cell.x, cell.z) != self.home) continue :trial;
                const index = m.index(cell.x, cell.z);
                if (g.water[index] | g.built[index] != 0) continue :trial;
                lo = @min(lo, g.height(index));
                hi = @max(hi, g.height(index));
                if (hi - lo >= 2.5) continue :trial;
            };
            found += 1;
            var score: usize = 0;
            for (0..21) |j| for (0..21) |i| {
                const x = @as(i64, origin.x) + @as(i64, @intCast(3 * i)) - 28;
                const z = @as(i64, origin.z) + @as(i64, @intCast(3 * j)) - 28;
                if (!m.inBounds(x, z) or m.isWater(x, z) or m.treeAt(x, z) != 0) score += 1;
            };
            if (score < fewest) {
                best = origin;
                fewest = score;
            }
        }
        const origin = best orelse return;
        if (!try self.put(.garage, origin, false)) return;
        const bay = Bay.init(origin);
        for ([_]f64{ 5, 7, 9, 11, 13 }) |d| for ([_]f64{ -3, -1, 1, 3 }) |side| {
            const q = bay.world(d, side);
            const cell = m.cellOf(q.x, q.z);
            if (m.inBounds(cell.x, cell.z)) try self.clear(narrow(cell.x), narrow(cell.z), 1, 1);
        };
    }

    // Outpost._overgrow_site keeps the summit visible from a distance,
    // then closes the woods around the other buildings. Never put a new
    // trunk in the garage's exit, at a crate or over the helicopter pad.
    fn overgrow(self: *Layout) !void {
        const g = &self.draft.grid;
        const m = &park.world.get().map;
        const data = self.sim.catalog.?.data();
        const n = self.n;
        const summit = self.rows.rows.items[0].site;
        const pad = Site{ .x = narrow(self.station.pad % n), .z = narrow(self.station.pad / n) };
        var doors: [station.limit]Site = undefined;
        var bay: ?@import("survival_truck.zig").Bay = null;
        for (self.station.list(), 0..) |ruin, i| {
            const row = self.rows.get(ruin.lot).?;
            if (ruin.kind == .garage) bay = @import("survival_truck.zig").Bay.init(row.site);
            const front: u32 = @intCast(site.front(n, row.definition(data), row.site));
            doors[i] = .{ .x = narrow(front % n), .z = narrow(front / n) };
        }
        const mark = self.station.count;
        for (self.station.list()) |ruin| {
            const row = self.rows.get(ruin.lot).?;
            const origin = row.site;
            const w, const d = row.size(data);
            for (origin.z -| 5..@min(n, origin.z + d + 5)) |z| tile: for (origin.x -| 5..@min(n, origin.x + w + 5)) |x| {
                const cell = z * n + x;
                if (g.water[cell] | g.built[cell] != 0) continue;
                if (ruin.kind == .relay) {
                    if (g.tree[cell] != 0) try self.clear(narrow(x), narrow(z), 1, 1);
                    continue;
                }
                if (g.tree[cell] != 0) continue;
                const gap = @max(origin.x -| x, x + 1 -| (origin.x + w), origin.z -| z, z + 1 -| (origin.z + d));
                if (gap <= 1) continue;
                if (self.rng.float() >= (if (gap <= 3) @as(f64, 0.30) else 0.18)) continue;
                const loc = Site{ .x = narrow(x), .z = narrow(z) };
                if (distance(loc, pad) < 16 or distance(loc, self.landing) < 100 or distance(loc, summit) < 64) continue;
                for (doors[0..mark]) |door| if (distance(door, loc) <= 6) continue :tile;
                if (bay) |b| {
                    const p = m.cellCenter(@intCast(x), @intCast(z));
                    const along = (p.x - b.x) * b.cs - (p.z - b.z) * b.sn;
                    const side = (p.z - b.z) * b.cs + (p.x - b.x) * b.sn;
                    if (along > 0 and along < 14 and @abs(side) < 5) continue;
                }
                // This is a generated planting bed. Keep the seeded layout
                // by clearing its rock explicitly only where a tree fits.
                const p = z * (n + 1) + x;
                const h = g.heights;
                const hi = @max(h[p], h[p + 1], h[p + n + 1], h[p + n + 2]);
                const lo = @min(h[p], h[p + 1], h[p + n + 1], h[p + n + 2]);
                if (hi - lo > 2.5) continue;
                if (self.draft.changed[cell].existing_rock) try self.clear(loc.x, loc.z, 1, 1);
                try self.draft.paint(.{ .tool = .tree, .x = loc.x, .z = loc.z });
            };
        }
    }

    fn assign(self: *Layout) bool {
        var order: [station.limit]u8 = undefined;
        var count: usize = 0;
        for (self.station.list(), 0..) |ruin, i| {
            if (!ruin.kind.searchable()) continue;
            var j = count;
            const here = distance(self.landing, self.rows.get(ruin.lot).?.site);
            while (j > 0 and here < distance(self.landing, self.rows.get(self.station.sites[order[j - 1]].lot).?.site)) : (j -= 1) {
                order[j] = order[j - 1];
            }
            order[j] = @intCast(i);
            count += 1;
        }
        if (count < station.parts.len) return false;
        for (order[0..@min(count, station.ordinary_notes.len)], 0..) |index, i| self.station.sites[index].story = station.ordinary_notes[i];
        for (station.parts, 0..) |part, k| {
            const lo = k * count / station.parts.len;
            const hi = (k + 1) * count / station.parts.len;
            const pick: usize = @intCast(lo + self.rng.below(hi - lo));
            self.station.sites[order[pick]].part = part;
        }
        return true;
    }
};

pub fn place(s: *Sim) !void {
    // Interactive reserves begin at 10:48. Generated scenarios begin at
    // tick zero. Only a pristine island gets the initial outpost.
    if ((s.progress.mode != .reserve and !s.isSurvival()) or s.time.tick != s.input.tick or s.buildings.rows.items.len != 0) return error.NewReserveRequired;
    if (s.time.tick != 0 and s.time.tick != @import("../../world/island.zig").openingTick(&s.catalog.?)) return error.NewReserveRequired;
    const m = &park.world.get().map;
    const n = narrow(m.n);
    var draft = try Draft.init(s);
    defer draft.deinit();
    var rows = try s.buildings.copy(s.allocator);
    defer rows.deinit(s.allocator);
    // Measure from where the island's shore meets the landing.
    m.settle();
    const start = @import("../../world/island.zig").landing(m);
    var layout = Layout{
        .sim = s,
        .draft = &draft,
        .rows = &rows,
        .n = n,
        .home = m.regionAt(start % n, start / n),
        .landing = .{ .x = narrow(start % n), .z = narrow(start / n) },
        .rng = park.rng.at(s.input.seed, n, 0, 0x6f7574706f7374),
    };
    const data = s.catalog.?.data();
    for (std.enums.values(Kind)) |kind| {
        const index = records.typeIndex(data, kind.id()) catch return;
        const def = &data.buildings[index];
        if (!def.hidden or def.kind != .ruin or def.size[0] > 10 or def.size[1] > 10) return;
        if ((kind == .relay or kind == .garage) and (def.size[0] != 4 or def.size[1] != 4)) return;
        layout.catalog[@backingInt(kind)] = index;
    }
    if (!try layout.relay()) return;
    try layout.scatter();
    try layout.motorPool();
    // Do not publish a partial quest on a map too small to play it.
    if (!layout.assign()) return;
    try layout.overgrow();
    try @import("../buildings/construction.zig").commit(s, &draft, &rows);
    s.survival.outpost = layout.station;
    try @import("survival_truck.zig").install(s);
}
