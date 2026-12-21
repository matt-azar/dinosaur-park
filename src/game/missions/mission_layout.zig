//! MissionHerd, MissionOwner._hiding_place and Missions.find_stray_spot
//! use the start's connected land, not an arbitrary island-wide scatter.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const wildlife = @import("../wildlife/wildlife.zig");
const hatch = @import("../dinosaurs/hatch.zig");
const Handle = @import("../simulation/entities.zig").Handle;
const Runner = @import("scenario.zig").State.Runner;

fn center(i: i32) park.map.Point {
    const m = &park.world.get().map;
    return m.cellCenter(@rem(i, m.n), @divTrunc(i, m.n));
}
fn founder(s: *Simulation, id: []const u8, cell: i32, male: ?bool) !Handle {
    const m = &park.world.get().map;
    return hatch.founder(&s.population.?, s.catalog.?.data(), .{ .species = id, .x = @intCast(@rem(cell, m.n)), .z = @intCast(@divTrunc(cell, m.n)) }, male);
}
fn distance2(a: i32, b: i32) i64 {
    const n = park.world.get().map.n;
    const dx = @rem(a, n) - @rem(b, n);
    const dz = @divTrunc(a, n) - @divTrunc(b, n);
    return dx * dx + dz * dz;
}
pub fn site(i: i32) bool {
    const m = &park.world.get().map;
    const x = @rem(i, m.n);
    const z = @divTrunc(i, m.n);
    return m.isWalkable(x, z) and !m.isWater(x, z) and m.treeAt(x, z) == 0;
}

fn findStray(land: park.map.Region, spawn: i32, low: f64, high: f64) !i32 {
    const m = &park.world.get().map;
    var best: f64 = std.math.inf(f64);
    var chosen: i32 = -1;
    for ([_][]const i32{ land.fresh, land.cells }) |choices| {
        for (choices) |i| {
            if (!site(i)) continue;
            const d = @sqrt(@as(f64, @floatFromInt(distance2(i, spawn)))) * m.cellSize();
            if (d < low or d > high) continue;
            const score = @abs(d - (low + high) * 0.5);
            if (score < best) {
                best = score;
                chosen = i;
            }
        }
        if (chosen >= 0) return chosen;
    }
    // No fresh shore or clearing lies in the requested span. Follow
    // Missions.find_stray_spot towards the island centre.
    const x: f64 = @floatFromInt(@rem(spawn, m.n));
    const z: f64 = @floatFromInt(@divTrunc(spawn, m.n));
    const mid = @as(f64, @floatFromInt(m.n)) * 0.5;
    const r = (low + high) * 0.5 / m.cellSize() / @max(1, std.math.hypot(mid - x, mid - z));
    const near = m.nearestWalkable(@intFromFloat(@round(x + (mid - x) * r)), @intFromFloat(@round(z + (mid - z) * r)), 20);
    if (m.inBounds(near.x, near.z)) {
        const cell: i32 = @intCast(m.index(near.x, near.z));
        if (site(cell)) return cell;
    }
    return spawn;
}

pub fn hide(s: *Simulation, spawn: i32) !Runner {
    const m = &park.world.get().map;
    const origin = center(spawn);
    const region = m.regionOf(@rem(spawn, m.n), @divTrunc(spawn, m.n));
    for ([_]f64{ 50, 40, 30, 20, 10 }) |meters| {
        var chosen: i32 = -1;
        var cover: f64 = -1;
        for (0..32) |i| {
            const angle = std.math.tau * @as(f64, @floatFromInt(i)) / 32;
            const c = m.cellOf(origin.x + meters * @cos(angle), origin.z + meters * @sin(angle));
            if (!m.inBounds(c.x, c.z) or m.regionOf(c.x, c.z) != region) continue;
            const cell: i32 = @intCast(m.index(c.x, c.z));
            if (!site(cell) or s.footing.rockAt(s, c)) continue;
            const shade = m.treeFraction(c.x, c.z, 3);
            if (shade <= cover) continue;
            chosen = cell;
            cover = shade;
        }
        if (chosen < 0) continue;
        const at = center(chosen);
        return .{ .x = at.x, .z = at.z, .yaw = std.math.atan2(origin.x - at.x, origin.z - at.z) };
    }
    return error.NoHidingPlace;
}

pub fn herd(s: *Simulation, land: park.map.Region) !void {
    const st = &s.scenario;
    const def = st.definition();
    const groups = st.herd();
    if (groups.n == 0) return;
    const hunger = st.options().hunger;
    const m = &park.world.get().map;
    var rng = park.rng.at(def.seed, 0, 0, 0x6d697373696f6e);
    // A local mask preserves the four-cell spacing and choice order
    // without rescanning every placed animal for each candidate.
    const occupied = try s.allocator.alloc(bool, @intCast(m.n * m.n));
    defer s.allocator.free(occupied);
    @memset(occupied, false);
    for (groups.items()) |entry| {
        const key = @tagName(entry.species);
        const species = s.catalog.?.data().speciesById(key) orelse return error.UnknownSpecies;
        for (0..entry.count) |_| {
            const shore = if (species.shore) land.fresh else &.{};
            const cell = for ([_][]const i32{ shore, land.cells }) |choices| {
                if (choices.len == 0) continue;
                const start: usize = @intCast(rng.below(choices.len));
                const picked = for (0..choices.len) |off| {
                    const i = choices[(start + off) % choices.len];
                    if (occupied[@intCast(i)] or !site(i) or distance2(i, st.spawn) < 24 * 24) continue;
                    break i;
                } else continue;
                break picked;
            } else return error.NoHerdSite;
            const x = @rem(cell, m.n);
            const z = @divTrunc(cell, m.n);
            var dz: i32 = -3;
            while (dz <= 3) : (dz += 1) {
                var dx: i32 = -3;
                while (dx <= 3) : (dx += 1) {
                    if (dx * dx + dz * dz < 16 and m.inBounds(x + dx, z + dz)) occupied[m.index(x + dx, z + dz)] = true;
                }
            }
            const h = try founder(s, key, cell, null);
            const d = s.population.?.herd.kernel.dinoRow(h.index);
            d.hunger = @max(hunger, d.hunger);
        }
    }
}

// Missions.find_summit chooses the farthest local peak on the same land,
// with a lower height threshold when the whole island lies below it.
pub fn summit(s: *Simulation, least: f64) !i32 {
    const m = &park.world.get().map;
    const start = s.scenario.spawn;
    const region = m.regionOf(@rem(start, m.n), @divTrunc(start, m.n));
    const heights = try s.allocator.alloc(f32, @intCast(m.n * m.n));
    defer s.allocator.free(heights);
    var high: f32 = -std.math.inf(f32);
    for (heights, 0..) |*h, i| {
        const p = center(@intCast(i));
        h.* = @floatCast(m.groundY(p.x, p.z));
        high = @max(high, h.*);
    }
    const floor = @min(least, @as(f64, high) * 0.8);
    var farthest: i64 = -1;
    var flag = start;
    var z: i32 = 6;
    while (z < m.n - 6) : (z += 1) {
        var x: i32 = 6;
        while (x < m.n - 6) : (x += 1) {
            const i = m.index(x, z);
            if (heights[i] < floor or !site(@intCast(i)) or m.regionOf(x, z) != region) continue;
            var dz: i32 = -6;
            const peak = while (dz <= 6) : (dz += 1) {
                const begin = m.index(x - 6, z + dz);
                if (std.mem.max(f32, heights[begin..][0..13]) > heights[i]) break false;
            } else true;
            if (!peak) continue;
            const distance = distance2(@intCast(i), start);
            if (distance > farthest) {
                farthest = distance;
                flag = @intCast(i);
            }
        }
    }
    return flag;
}

pub fn openCell(cell: [2]u16) !i32 {
    const m = &park.world.get().map;
    if (!m.inBounds(cell[0], cell[1])) return error.InvalidScenarioCell;
    var radius: i32 = 0;
    while (radius <= 12) : (radius += 1) {
        var dz = -radius;
        while (dz <= radius) : (dz += 1) {
            var dx = -radius;
            while (dx <= radius) : (dx += 1) {
                const x = cell[0] + dx;
                const z = cell[1] + dz;
                if (@max(@abs(dx), @abs(dz)) != radius or !m.inBounds(x, z)) continue;
                const i: i32 = @intCast(m.index(x, z));
                if (site(i)) return i;
            }
        }
    }
    return error.FindOpenGround;
}

pub fn install(s: *Simulation) !void {
    const st = &s.scenario;
    const cfg = st.options();
    const authored = cfg.island == .summit;
    if (authored) {
        const built = @import("scenarios/summit.zig");
        if (cfg.stock) try built.install(s) else try built.ground(s);
    }
    if (cfg.start_cell) |c| st.spawn = try openCell(c);
    try place(s, !authored);
}

/// Ridge Lift's marker `i` as a cell: the markers stand in the air over
/// the slopes, so they need no open ground. The last is the landing.
pub fn marker(course: []const [2]u16, i: usize) !i32 {
    const m = &park.world.get().map;
    if (i >= course.len) return error.InvalidScenarioCell;
    const c = course[i];
    if (!m.inBounds(c[0], c[1])) return error.InvalidScenarioCell;
    return @intCast(m.index(c[0], c[1]));
}

pub fn goal(s: *Simulation) !i32 {
    const st = &s.scenario;
    const cfg = st.options();
    if (cfg.goal_cell) |c| return openCell(c);
    if (st.id == .ridge) return marker(st.definition().course, 0);
    if (st.id == .summit) return summit(s, cfg.summit_least);
    if (st.id != .stray) return -1;
    const m = &park.world.get().map;
    const land = m.regionInfo(m.regionOf(@rem(st.spawn, m.n), @divTrunc(st.spawn, m.n))) orelse return error.FindOpenGround;
    return findStray(land, st.spawn, cfg.stray_from, cfg.stray_to);
}

/// Stock the island as a reserve is, clear of the start and the goal, or
/// in The Tables Turn of the owner's first hiding place.
pub fn stock(s: *Simulation) !u32 {
    const st = &s.scenario;
    const m = &park.world.get().map;
    const other: i32 = if (st.goal >= 0) st.goal else if (st.id == .rex) hidden: {
        const c = m.cellOf(st.runner.x, st.runner.z);
        break :hidden @intCast(m.index(c.x, c.z));
    } else st.spawn;
    return wildlife.stockIsland(s, .{ .avoid = &.{ st.spawn, other } });
}

pub fn place(s: *Simulation, populate: bool) !void {
    const st = &s.scenario;
    const cfg = st.options();
    const m = &park.world.get().map;
    const x = @rem(st.spawn, m.n);
    const z = @divTrunc(st.spawn, m.n);
    const land = m.regionInfo(m.regionOf(x, z)) orelse return error.FindOpenGround;
    st.goal = try goal(s);
    if (st.id == .pig) st.stock = try @import("../wildlife/stock_birth.zig").grown(&s.population.?.herd, if (cfg.livestock == .goat) park.spatial.GOAT else park.spatial.PIG, @intCast(x), @intCast(z));
    if (st.id == .rex) {
        st.subject = try founder(s, @tagName(cfg.animal), st.spawn, true);
        st.runner = try hide(s, st.spawn);
    }
    if (st.id == .ridge) st.subject = try founder(s, "quetzalcoatlus", st.spawn, false);
    if (populate and cfg.stock) _ = try stock(s);
    if (st.id == .stray) {
        const h = try founder(s, @tagName(cfg.stray), st.goal, false);
        const b = &s.population.?.herd;
        const data = &b.plans[h.index].wild;
        const name = cfg.label();
        @memcpy(data.name[0..name.len], name);
        data.name_len = @intCast(name.len);
        const d = b.kernel.dinoRow(h.index);
        d.hunger = 0.05;
        d.thirst = 0.05;
        st.subject = h;
    }
    if (populate) try herd(s, land);
    try s.population.?.sync(&s.visitors);
}
