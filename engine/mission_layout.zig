//! MissionHerd, MissionOwner._hiding_place and Missions.find_stray_spot
//! use the start's connected land, not an arbitrary island-wide scatter.
const std = @import("std");
const park = @import("park");
const Simulation = @import("simulation.zig").Simulation;
const wildlife = @import("wildlife.zig");
const hatch = @import("hatch.zig");
const Handle = @import("entities.zig").Handle;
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

fn findStray(land: park.map.Region, spawn: i32) !i32 {
    const m = &park.world.get().map;
    var best: f64 = std.math.inf(f64);
    var chosen: i32 = -1;
    for ([_][]const i32{ land.fresh, land.cells }) |choices| {
        for (choices) |i| {
            if (!site(i)) continue;
            const d = @sqrt(@as(f64, @floatFromInt(distance2(i, spawn)))) * m.cellSize();
            if (d < 170 or d > 260) continue;
            const score = @abs(d - 215);
            if (score < best) {
                best = score;
                chosen = i;
            }
        }
        if (chosen >= 0) return chosen;
    }
    return error.NoStraySite;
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
    const def = st.id.definition();
    var rng = park.rng.at(def.seed, 0, 0, 0x6d697373696f6e);
    var occupied: [32]i32 = undefined;
    var n: usize = 0;
    for (def.herd) |entry| {
        const species = s.catalog.?.data().speciesById(entry.species) orelse return error.UnknownSpecies;
        for (0..entry.count) |_| {
            if (n >= occupied.len) return error.NoHerdSite;
            const shore = if (species.shore) land.fresh else &.{};
            const cell = for ([_][]const i32{ shore, land.cells }) |choices| {
                if (choices.len == 0) continue;
                const start: usize = @intCast(rng.below(choices.len));
                const picked = for (0..choices.len) |off| {
                    const i = choices[(start + off) % choices.len];
                    if (!site(i) or distance2(i, st.spawn) < 24 * 24) continue;
                    for (occupied[0..n]) |j| {
                        if (distance2(i, j) < 4 * 4) break;
                    } else break i;
                } else continue;
                break picked;
            } else return error.NoHerdSite;
            occupied[n] = cell;
            n += 1;
            const h = try founder(s, entry.species, cell, null);
            if (st.id == .pig) {
                const d = s.population.?.herd.kernel.dinoRow(h.index);
                d.hunger = @max(0.25, d.hunger);
            }
        }
    }
}

pub fn install(s: *Simulation) !void {
    if (s.scenario.id == .summit) return @import("scenarios/summit.zig").install(s);
    const st = &s.scenario;
    const m = &park.world.get().map;
    const x = @rem(st.spawn, m.n);
    const z = @divTrunc(st.spawn, m.n);
    const land = m.regionInfo(m.regionOf(x, z)) orelse return error.FindOpenGround;
    if (st.id == .pig) st.stock = try @import("stock_birth.zig").grown(&s.population.?.herd, park.spatial.PIG, @intCast(x), @intCast(z));
    if (st.id == .rex) {
        st.subject = try founder(s, "tyrannosaurus", st.spawn, true);
        st.runner = try hide(s, st.spawn);
    }
    if (st.id == .stray) {
        const spot = try findStray(land, st.spawn);
        st.goal = spot;
        _ = try wildlife.stockIsland(s, .{ .avoid = &.{ st.spawn, spot } });
        const h = try founder(s, "quetzalcoatlus", spot, false);
        const b = &s.population.?.herd;
        const data = &b.plans[h.index].wild;
        const name = "Jessica";
        @memcpy(data.name[0..name.len], name);
        data.name_len = name.len;
        const d = b.kernel.dinoRow(h.index);
        d.hunger = 0.05;
        d.thirst = 0.05;
        st.subject = h;
    }
    try herd(s, land);
    try s.population.?.sync(&s.visitors);
}
