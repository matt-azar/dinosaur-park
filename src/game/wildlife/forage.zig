//! Nearby food, water and fire actions. The HUD and the command use the
//! same priority, measured at the simulated feet rather than the camera.
const std = @import("std");
const park = @import("park");
const sp = park.spatial;
const SF = park.animals.SF;
const Sim = @import("../simulation/simulation.zig").Simulation;
const Event = @import("../simulation/events.zig").Event;
const station = @import("../survival/survival_outpost.zig");
const camp = @import("../survival/camp.zig");
const wildlife = @import("wildlife.zig");
const supplies = @import("../survival/camp_supplies.zig");
const Text = []const u8;

pub const Water = enum { dry, sea, fresh };
const Spot = struct { kind: Water, heading: ?f64 = null };
/// `toward` picks the fresh water nearest that heading, so an animal turns
/// no farther than it must.
fn waterSpot(x: f64, z: f64, toward: f64) Spot {
    const m = &park.world.get().map;
    const c = m.cellOf(x, z);
    var result = Spot{ .kind = .dry };
    var least = std.math.inf(f64);
    for (0..3) |j| for (0..3) |i| {
        const cx = c.x + @as(i64, @intCast(i)) - 1;
        const cz = c.z + @as(i64, @intCast(j)) - 1;
        if (!m.inBounds(cx, cz) or !m.isWater(cx, cz) or m.isBridge(cx, cz)) continue;
        if (!m.isSea(cx, cz)) {
            if (cx == c.x and cz == c.z) return .{ .kind = .fresh };
            const center = m.cellCenter(cx, cz);
            const heading = std.math.atan2(center.x - x, center.z - z);
            const turn = @abs(park.map.wrapPi(heading - toward));
            if (turn < least) {
                least = turn;
                result = .{ .kind = .fresh, .heading = heading };
            }
        } else if (result.kind == .dry) result.kind = .sea;
    };
    return result;
}

pub fn water(x: f64, z: f64) Water {
    return waterSpot(x, z, 0).kind;
}

/// The way to face the fresh water beside this spot, null when standing in it.
pub fn waterHeading(x: f64, z: f64, toward: f64) ?f64 {
    return waterSpot(x, z, toward).heading;
}

/// Shared by harvesting, hand picking and player-controlled pigs.
pub fn tree(x: f64, z: f64, yaw: f64) ?i32 {
    const m = &park.world.get().map;
    const c = m.cellOf(x, z);
    var range = 2.5 + m.cellSize() * 0.5;
    var picked: ?i32 = null;
    const fx = @sin(yaw);
    const fz = @cos(yaw);
    for (0..5) |j| for (0..5) |i| {
        const cx = c.x + @as(i64, @intCast(i)) - 2;
        const cz = c.z + @as(i64, @intCast(j)) - 2;
        if (!m.inBounds(cx, cz) or m.treeAt(cx, cz) == 0) continue;
        const center = m.cellCenter(cx, cz);
        const dx = center.x - x;
        const dz = center.z - z;
        const gap = park.animals.hyp(dx, dz);
        if (gap >= range or (gap >= 1 and dx * fx + dz * fz <= 0.5 * gap)) continue;
        picked = @intCast(m.index(cx, cz));
        range = gap;
    };
    return picked;
}

/// A handful for the owner.
pub fn handful(s: *Sim, cell: i32) !f64 {
    const got = try wildlife.takeForage(s, cell, 0.2);
    return 0.07 * (got / 0.2) * @as(f64, if (@import("../survival/reserve.zig").season(s).wet) 1 else 0.5);
}

const Source = struct {
    slot: usize,
    stock: bool,
    fn meat(source: Source, s: *Sim) *f64 {
        const b = &s.population.?.herd;
        return if (source.stock) &b.stock.extra[source.slot].meat_kg else &b.plans[source.slot].meat_kg;
    }
};
fn carcass(s: *const Sim) ?Source {
    const b = &s.population.?.herd;
    const p = &s.owner;
    var best: f64 = 3;
    var picked: ?Source = null;
    for (b.kernel.d_live, 0..) |v, i| {
        if (v == 0 or b.plans[i].meat_kg <= 0.05) continue;
        const d = b.kernel.dinoRow(i);
        if (!d.has(sp.DEAD) or d.has(sp.CARRIED | sp.GONE) or @import("flyer_load.zig").aloft(b, false, i)) continue;
        const dist = @max(0, park.animals.hyp(p.x - d.x, p.z - d.z) - d.girth);
        if (dist > best) continue;
        best = dist;
        picked = .{ .slot = i, .stock = false };
    }
    for (b.kernel.s_live, 0..) |v, i| {
        if (v == 0 or b.stock.extra[i].meat_kg <= 0.05) continue;
        const a = b.kernel.stockRow(i);
        if (!a.has(SF.SF_DEAD) or a.has(SF.SF_GONE) or @import("flyer_load.zig").aloft(b, true, i)) continue;
        const dist = park.animals.hyp(p.x - a.x, p.z - a.z);
        if (dist > best) continue;
        best = dist;
        picked = .{ .slot = i, .stock = true };
    }
    return picked;
}

pub const Target = union(enum) {
    none,
    pack,
    spear,
    cook: usize,
    fuel: usize,
    set_snare,
    collect: usize,
    cut: Source,
    drink,
    sea,
    fruit: i32,
    outpost: station.Interaction,

    pub fn prompt(t: Target) Text {
        return switch (t) {
            .none => "",
            .outpost => |item| item.prompt(),
            .spear => "F   Take your spear",
            .pack => "F   Pick up your pack",
            .cook => "F   Cook meat",
            .fuel => "F   Put wood on the fire",
            .set_snare => "A snare, set. Nothing yet.",
            .collect => "F   Take the catch from the snare",
            .cut => "F   Cut meat",
            .drink => "F   Drink and fill the canteen",
            .sea => "Seawater. Find a lake or a pond.",
            .fruit => "F   Pick fruit and nuts",
        };
    }
};

pub fn target(s: *const Sim) Target {
    const p = &s.owner;
    if (!p.exposed() or s.population == null or !s.isReserve()) return .none;
    const st = &s.survival;
    const l = &st.life;
    const bag = &l.pack;
    // A partially recovered pack beside a fire or doorway can still
    // contain more wood or meat than will fit. Keep the other use live.
    const near_drop = if (st.drop) |d| park.animals.hyp(d.x - p.x, d.z - p.z) <= 2.5 else false;
    if (near_drop) {
        const remains = &st.drop.?.bag;
        if ((remains.wood != 0 and bag.room(.wood) != 0) or (remains.meat() != 0 and bag.room(.raw) != 0)) return .pack;
    }
    if (st.gear.nearby(p.x, p.z)) return .spear;
    if (camp.nearSnare(s)) |i| return if (st.sites.items[i].full()) .{ .collect = i } else .set_snare;
    if (station.target(s)) |item| return .{ .outpost = item };
    if (camp.nearFire(s, 2.6)) |i| {
        if (bag.raw != 0) return .{ .cook = i };
        if (bag.wood != 0 and st.sites.items[i].remaining < 600) return .{ .fuel = i };
    }
    if (bag.room(.raw) > 0) {
        if (carcass(s)) |food| return .{ .cut = food };
    }
    const here = water(p.x, p.z);
    if (here == .fresh and (p.thirst > 0.02 or l.water < 4)) return .drink;
    if (p.hunger > 0.05) {
        if (tree(p.x, p.z, p.yaw)) |cell| if (wildlife.forageLeft(s, cell) >= 0.199) return .{ .fruit = cell };
    }
    if (near_drop) return .pack;
    return if (here == .sea and p.thirst > 0.25) .sea else .none;
}

pub fn use(s: *Sim, event: *Event) !void {
    const st = &s.survival;
    const p = &s.owner;
    const l = &st.life;
    const bag = &l.pack;
    const t = target(s);
    event.detail = @tagName(t);
    switch (t) {
        .none => return error.NothingNearby,
        .spear => st.gear.collect(),
        .outpost => |item| try station.use(s, item, event),
        .sea => return error.FindFreshWater,
        .drink => {
            l.water = supplies.water_max;
            p.thirst = 0;
            event.value = l.water;
        },
        .pack => {
            const n = st.drop.?.bag.recover(bag);
            if (n == 0) return error.PackFull;
            if (st.drop.?.bag.empty()) {
                st.drop = null;
                st.records.rescued_packs +|= 1;
            }
            event.value = n;
        },
        .cook => {
            const raw = bag.raw;
            bag.remove(.raw, raw);
            bag.add(.cooked, raw, 0);
            st.records.cooked +|= raw;
            event.value = raw;
        },
        .fuel => |i| {
            bag.wood -= 1;
            st.sites.items[i].remaining = @min(600, st.sites.items[i].remaining + 120);
        },
        .set_snare => {},
        .collect => |i| {
            const n = @min(2, bag.room(.raw));
            if (n == 0) return error.PackFull;
            const age = @min(-st.sites.items[i].remaining, supplies.raw_keeps * 0.8);
            bag.add(.raw, n, age);
            camp.reset(s, i);
            event.value = n;
        },
        .cut => |source| {
            const kg = source.meat(s);
            const limit = @min(2, bag.room(.raw));
            var n: u16 = 0;
            while (n < limit and kg.* > 0.05) : (n += 1) kg.* = @max(0, kg.* - 1.5);
            bag.add(.raw, n, 0);
            event.value = n;
        },
        .fruit => |cell| {
            p.hunger = @max(0, p.hunger - try handful(s, cell));
            st.records.foraged +|= 1;
            event.value = cell;
        },
    }
}
