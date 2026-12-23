//! Survival uses the park's ordinary terrain drafts, fences, gates and
//! building lots. Only fires, field supplies and unfinished work live here.
const std = @import("std");
const park = @import("park");
const tm = park.timers;
const alloc = park.storage.host.allocator;
const Sim = @import("../simulation/simulation.zig").Simulation;
const Event = @import("../simulation/events.zig").Event;
const edit = @import("../../world/edit.zig");
const supplies = @import("camp_supplies.zig");
const Build = supplies.Build;
const Site = supplies.Site;
const Work = supplies.Work;
const construction = @import("../buildings/construction.zig");
const dt = @import("../../integration/clock.zig").TICK;
const Text = []const u8;
const dist = park.animals.hyp;

fn building(s: *const Sim, lot: u32) ?Build {
    const b = s.buildings.get(lot) orelse return null;
    const id = b.definition(s.catalog.?.data()).id;
    if (std.mem.eql(u8, id, "camp_cabin")) return .cabin;
    if (std.mem.eql(u8, id, "camp_tower")) return .tower;
    return null;
}
pub fn cabin(s: *const Sim, lot: u32) bool {
    return building(s, lot) == .cabin;
}
/// The last cabin built or slept in takes priority over the newest
/// remaining one. Recover a usable lot after dismantling that cabin.
pub fn homeLot(s: *const Sim) u32 {
    var id = s.survival.life.home;
    if (!cabin(s, id)) {
        id = 0;
        for (s.buildings.rows.items) |e| if (e.id > id and std.mem.eql(u8, e.definition(s.catalog.?.data()).id, "camp_cabin")) {
            id = e.id;
        };
    }
    return id;
}
pub fn homePosition(s: *const Sim) ?park.map.Point {
    const b = s.buildings.get(homeLot(s)) orelse return null;
    const m = &park.world.get().map;
    const front = @import("../buildings/building_site.zig").front(@intCast(m.n), b.definition(s.catalog.?.data()), b.site);
    if (front < 0) return null;
    return m.cellCenter(@rem(front, m.n), @divTrunc(front, m.n));
}

pub fn locker(s: *const Sim) ?u32 {
    const p = &s.owner;
    if (p.mode == .room and cabin(s, p.lot)) return p.lot;
    return null;
}
pub fn contents(s: *const Sim, id: u32) supplies.Pack {
    for (s.survival.lockers.items) |l| if (l.lot == id) return l.store;
    return .{};
}

pub fn transfer(s: *Sim, into: bool, x: supplies.Transfer, event: *Event) !void {
    const id = locker(s) orelse return error.EnterCabin;
    const list = &s.survival.lockers;
    const bag = &s.survival.life.pack;
    const pos = for (list.items, 0..) |l, i| {
        if (l.lot == id) break i;
    } else blk: {
        if (!into or bag.count(x.item) == 0) return error.NothingToTransfer;
        try list.append(alloc, .{ .lot = id });
        break :blk list.items.len - 1;
    };
    const store = &list.items[pos].store;
    const n = if (into) bag.move(store, false, x) else store.move(bag, true, x);
    if (n == 0) return error.NothingToTransfer;
    event.value = n;
    if (x.item == .wood) s.survival.impact = null;
    event.detail = @tagName(x.item);
    if (store.empty()) _ = list.orderedRemove(pos);
}

pub fn point(cell: i32) park.map.Point {
    const m = &park.world.get().map;
    return m.cellCenter(@rem(cell, m.n), @divTrunc(cell, m.n));
}
fn nearby(s: *const Sim, radius: f64, fire: bool) ?usize {
    const p = &s.owner;
    if (!p.exposed()) return null;
    var best = radius;
    var found: ?usize = null;
    for (s.survival.sites.items, 0..) |site, i| {
        if (if (fire) !site.lit() else site.kind != .snare) continue;
        const q = point(site.cell);
        const d = dist(q.x - p.x, q.z - p.z);
        if (d > best or (!fire and d == best)) continue;
        found = i;
        best = d;
    }
    return found;
}
pub fn nearFire(s: *const Sim, radius: f64) ?usize {
    return nearby(s, radius, true);
}
pub fn nearSnare(s: *const Sim) ?usize {
    return nearby(s, 2.4, false);
}

pub fn reset(s: *Sim, index: usize) void {
    const st = &s.survival;
    const site = &st.sites.items[index];
    const m = &park.world.get().map;
    const x = @rem(site.cell, m.n);
    const z = @divTrunc(site.cell, m.n);
    var trees: usize = 0;
    for (0..5) |i| for (0..5) |j| {
        const cx = x + @as(i64, @intCast(i)) - 2;
        const cz = z + @as(i64, @intCast(j)) - 2;
        if (m.inBounds(cx, cz) and m.treeAt(cx, cz) != 0) trees += 1;
    };
    // Snare._roll is a per-cell stream. Neither collection nor unattended
    // theft should alter a shot or the result of eating raw meat.
    var rng = park.world.get().random(@intCast(z * 4099 + x), 0x534e4152);
    site.remaining = (200 + 220 * rng.float()) * @as(f64, if (trees >= 3) 0.6 else 1);
}

pub fn validate(s: *const Sim) !void {
    const st = &s.survival;
    const m = &park.world.get().map;
    const count = m.n * m.n;
    const side = @as(f64, @floatFromInt(m.n)) * m.cellSize();
    if (st.drop) |d| if (d.x < 0 or d.z < 0 or d.x > side or d.z > side) return error.InvalidDroppedPack;
    if (st.sites.items.len > count or st.lockers.items.len > count or st.work.items.len > 4 * count) return error.InvalidCampCount;
    var seen: std.AutoHashMapUnmanaged(u64, void) = .empty;
    defer seen.deinit(alloc);
    for (st.sites.items) |site| {
        if (site.cell < 0 or site.cell >= count) return error.InvalidCampCell;
        switch (site.kind) {
            .fire => if (site.remaining <= -240 or site.remaining > 600) return error.InvalidCampTimer,
            .snare => if (site.remaining <= -supplies.raw_keeps or site.remaining > 420) return error.InvalidCampTimer,
        }
        if ((try seen.getOrPut(alloc, @intCast(site.cell))).found_existing) return error.DuplicateCampCell;
    }
    seen.clearRetainingCapacity();
    for (st.lockers.items) |l| {
        if (l.lot == 0 or (try seen.getOrPut(alloc, l.lot)).found_existing) return error.InvalidLocker;
        if (s.isSurvival() and !cabin(s, l.lot)) return error.InvalidLocker;
        try l.store.validate(false);
    }
    seen.clearRetainingCapacity();
    for (st.work.items) |w| {
        if (w.cell < 0 or w.cell >= count or w.steps == 0 or w.steps >= workSteps(w)) return error.InvalidCampWork;
        const key = @as(u64, @intCast(w.cell)) * 4 + @backingInt(w.kind);
        if ((try seen.getOrPut(alloc, key)).found_existing) return error.InvalidCampWork;
    }
}

fn retireLockers(s: *Sim) void {
    const st = &s.survival;
    var i: usize = 0;
    while (i < st.lockers.items.len) {
        if (!cabin(s, st.lockers.items[i].lot)) {
            _ = st.lockers.orderedRemove(i);
            continue;
        }
        i += 1;
    }
    if (st.life.home != 0 and !cabin(s, st.life.home)) st.life.home = homeLot(s);
}

const scared = 12;

// A ring of snares must not scan every other snare for a fire. Snapshot
// the lit cells before countdown so the last ember affects every trap
// equally, independent of build order. The scratch is reused across ticks.
fn indexFires(s: *Sim) !bool {
    const st = &s.survival;
    if (st.sites.items.len < 2) return false;
    const m = &park.world.get().map;
    var indexed = false;
    for (st.sites.items) |site| {
        if (!site.lit()) continue;
        if (!indexed) {
            if (st.lit_cells.bit_length == 0) try st.lit_cells.resize(alloc, @intCast(m.n * m.n), false);
            st.lit_cells.unsetAll();
            indexed = true;
        }
        st.lit_cells.set(@intCast(site.cell));
    }
    return indexed;
}

fn scareByFire(s: *const Sim, x: i64, z: i64) bool {
    const m = &park.world.get().map;
    const radius: i64 = @intFromFloat(scared / m.cellSize());
    const side = m.cellSize();
    var dz = -radius;
    while (dz <= radius) : (dz += 1) {
        var dx = -radius;
        while (dx <= radius) : (dx += 1) {
            if (!m.inBounds(x + dx, z + dz) or !s.survival.lit_cells.isSet(@intCast(m.index(x + dx, z + dz)))) continue;
            if (@as(f64, @floatFromInt(dx * dx + dz * dz)) * side * side <= scared * scared) return true;
        }
    }
    return false;
}

pub fn tick(s: *Sim) !void {
    const st = &s.survival;
    const p = &s.owner;
    if (st.empty()) return;
    if (st.life.asleep and !p.active()) st.life.asleep = false;
    if (p.active() and !p.dead) st.records.spoiled +|= st.life.pack.spoil(dt);
    if (st.drop) |*d| {
        st.records.spoiled +|= d.bag.spoil(dt);
        if (d.bag.empty()) st.drop = null;
    }
    for (st.lockers.items) |*l| st.records.spoiled +|= l.store.spoil(dt);
    if (s.time.tick % @import("../../integration/clock.zig").HZ == 0) retireLockers(s);
    const fires = try indexFires(s);
    var i: usize = 0;
    const m = &park.world.get().map;
    while (i < st.sites.items.len) {
        const site = &st.sites.items[i];
        const x = @rem(site.cell, m.n);
        const z = @divTrunc(site.cell, m.n);
        if (m.isWater(x, z) or m.isBuilt(x, z)) {
            _ = st.sites.orderedRemove(i);
            continue;
        }
        if (site.kind == .fire) {
            site.remaining = tm.sub(site.remaining, dt);
            if (site.remaining <= -240) {
                _ = st.sites.orderedRemove(i);
                continue;
            }
        } else if (site.full()) {
            site.remaining = tm.sub(site.remaining, dt);
            if (site.remaining <= -supplies.raw_keeps + 1e-9) {
                reset(s, i);
                s.events.emit(.{ .kind = .survival_action, .tick = s.time.tick, .detail = "snare_lost", .value = site.cell });
            }
        } else {
            const q = point(site.cell);
            const close = p.active() and !p.dead and dist(q.x - p.x, q.z - p.z) < scared;
            if (!close and !(fires and scareByFire(s, x, z))) {
                site.remaining = tm.down(site.remaining, dt);
                if (site.full()) s.events.emit(.{ .kind = .survival_action, .tick = s.time.tick, .detail = "snare_caught", .value = site.cell });
            }
        }
        i += 1;
    }
}

/// One preview for the map renderer and final placement. A fence runs
/// along the edge the owner faces. A cabin's front door faces the owner.
pub const Preview = struct {
    x: u16,
    z: u16,
    width: u16 = 1,
    depth: u16 = 1,
    axis: edit.Axis = .x,
    rotation: u8 = 0,

    fn cell(site: Preview) i32 {
        return @intCast(park.world.get().map.index(site.x, site.z));
    }
};
fn faced(s: *const Sim) ?Preview {
    const p = &s.owner;
    const m = &park.world.get().map;
    const at = m.cellOf(p.x, p.z);
    var x: i64 = at.x;
    var z: i64 = at.z;
    const dx = @sin(p.yaw);
    const dz = @cos(p.yaw);
    const vertical = @abs(dx) > @abs(dz);
    if (vertical) x += @intFromBool(dx > 0) else z += @intFromBool(dz > 0);
    if (!m.inBounds(x, z) or (if (vertical) x == 0 else z == 0)) return null;
    return .{ .x = @intCast(x), .z = @intCast(z), .axis = if (vertical) .z else .x };
}

pub fn preview(s: *const Sim, kind: Build) ?Preview {
    if (!s.owner.exposed() or s.owner.swimming) return null;
    if (kind == .fence or kind == .gate) return faced(s);
    const p = &s.owner;
    const m = &park.world.get().map;
    const width: u16 = switch (kind) {
        .cabin => 2,
        .tower => 3,
        else => 1,
    };
    const reach: f64 = switch (kind) {
        .cabin => 3 + m.cellSize() * 0.5,
        .tower => 3 + m.cellSize(),
        else => 1.6,
    };
    const at = m.cellOf(p.x + @sin(p.yaw) * reach, p.z + @cos(p.yaw) * reach);
    const x = at.x - @as(i64, width / 2);
    const z = at.z - @as(i64, width / 2);
    if (x < 0 or z < 0 or x + width > m.n or z + width > m.n) return null;
    const angle = @mod(p.yaw + std.math.pi, std.math.tau);
    const rotation: u8 = @intFromFloat(@round(angle / (0.5 * std.math.pi)));
    return .{ .x = @intCast(x), .z = @intCast(z), .width = width, .depth = width, .rotation = rotation % 4 };
}

fn fence(site: Preview) bool {
    const m = &park.world.get().map;
    const x: i64 = site.x;
    const z: i64 = site.z;
    const value = if (site.axis == .x) m.fenceBetween(x, z - 1, x, z) else m.fenceBetween(x - 1, z, x, z);
    return value != park.map.FENCE_NONE;
}

pub fn check(s: *const Sim, kind: Build, site: Preview) !void {
    const m = &park.world.get().map;
    const bag = &s.survival.life.pack;
    if (bag.wood < kind.wood()) return error.MoreWoodRequired;
    if (bag.fiber < kind.fiber()) return error.MoreFiberRequired;
    if (kind == .fence or kind == .gate) {
        // A gate may replace an ordinary section. Both the dry preview
        // and a click use the same edge as edit_fence.campGate.
        const x: i64 = site.x;
        const z: i64 = site.z;
        const a = x - @as(i64, @intFromBool(site.axis == .z));
        const b = z - @as(i64, @intFromBool(site.axis == .x));
        if (kind == .gate) {
            if (m.gateBetween(a, b, x, z)) return error.GateAlreadyExists;
            if (m.isBridge(a, b) or m.isBridge(x, z)) return error.BlockedGate;
        } else if (fence(site)) return error.FenceAlreadyHere;
        if (m.isBuilt(a, b) and m.isBuilt(x, z)) return error.FenceThroughBuilding;
        // Paving remains on both sides. The standing edge, not the
        // presence of a path, decides whether the owner can cross.
        if (m.isBridge(a, b) or m.isBridge(x, z)) return error.FenceOnBridge;
        return;
    }
    const at = m.cellOf(s.owner.x, s.owner.z);
    for (site.x..site.x + site.width) |i| for (site.z..site.z + site.depth) |j| {
        const x: i64 = @intCast(i);
        const z: i64 = @intCast(j);
        if ((site.width > 1 and x == at.x and z == at.z) or m.isBuilt(x, z) or m.isWater(x, z) or m.isBridge(x, z) or m.treeAt(x, z) != 0) return error.CampSiteBlocked;
        // The water comes back to a dry bed. It puts out a fire and takes a
        // snare, but a hut has to stay.
        if (site.width > 1 and m.isLakeBed(x, z)) return error.CampSiteBlocked;
        for (s.survival.sites.items) |other| {
            if (other.cell == m.index(x, z)) return error.CampSiteBlocked;
            if ((kind == .snare and other.kind == .snare) or (kind == .fire and other.kind == .fire)) {
                const here = m.cellCenter(x, z);
                const there = point(other.cell);
                const gap = dist(here.x - there.x, here.z - there.z);
                if (if (kind == .snare) gap < 3 else gap <= 2.5) return error.CampSiteBlocked;
            }
        }
    };
}

pub fn build(s: *Sim, kind: Build, event: *Event) !void {
    const site = preview(s, kind) orelse return error.FindDryGround;
    try check(s, kind, site);
    const st = &s.survival;
    event.detail = @tagName(kind);
    event.value = site.cell();
    switch (kind) {
        .gate, .fence => {
            var draft = try edit.Draft.init(s);
            defer draft.deinit();
            if (kind == .gate)
                try @import("../../world/edit_fence.zig").campGate(&draft.grid, site.axis, site.x, site.z)
            else
                try draft.paint(.{ .tool = .fence, .axis = site.axis, .x = site.x, .z = site.z });
            try draft.publish(s);
        },
        .cabin, .tower => {
            const id = try construction.build(s, .{ .type = if (kind == .cabin) "camp_cabin" else "camp_tower", .x = site.x, .z = site.z, .rotation = site.rotation });
            event.value = id;
            if (kind == .cabin) st.life.home = id;
        },
        .fire, .snare => {
            try st.sites.append(alloc, .{ .kind = if (kind == .fire) .fire else .snare, .cell = site.cell(), .remaining = 360 });
            if (kind == .fire) st.records.fires +|= 1 else reset(s, st.sites.items.len - 1);
        },
    }
    st.life.pack.wood -= kind.wood();
    st.life.pack.fiber -= kind.fiber();
    st.records.builds +|= 1;
}

fn workSteps(w: Work) u8 {
    return switch (w.kind) {
        .tree => if (w.id == 1) 4 else 10,
        .building => 8,
        .fence_h, .fence_v => 2,
        .snare => 1,
    };
}

fn target(s: *const Sim) ?Work {
    const m = &park.world.get().map;
    if (faced(s)) |site| if (fence(site)) return .{
        .cell = site.cell(),
        .id = 0,
        .kind = if (site.axis == .x) .fence_h else .fence_v,
    };
    const p = &s.owner;
    if (@import("../wildlife/forage.zig").tree(p.x, p.z, p.yaw)) |cell| return .{
        .cell = cell,
        .id = m.treeAt(@rem(cell, m.n), @divTrunc(cell, m.n)),
        .kind = .tree,
    };
    for ([_]f64{ 1.2, 2.3, 3.2 }) |reach| {
        const c = m.cellOf(p.x + @sin(p.yaw) * reach, p.z + @cos(p.yaw) * reach);
        if (!m.inBounds(c.x, c.z) or !m.isBuilt(c.x, c.z)) continue;
        for (s.buildings.rows.items) |e| {
            if (!e.contains(s.catalog.?.data(), @intCast(c.x), @intCast(c.z)) or building(s, e.id) == null) continue;
            return .{ .cell = @intCast(m.index(e.site.x, e.site.z)), .id = e.id, .kind = .building };
        }
    }
    const x = p.x + 1.2 * @sin(p.yaw);
    const z = p.z + 1.2 * @cos(p.yaw);
    for (s.survival.sites.items) |site| {
        if (site.kind != .snare) continue;
        const q = point(site.cell);
        if (dist(q.x - x, q.z - z) < 1.6) return .{ .cell = site.cell, .kind = .snare, .id = 0 };
    }
    return null;
}
pub fn workLeft(s: *const Sim) ?u8 {
    const mark = target(s) orelse return null;
    for (s.survival.work.items) |w| if (w.kind == mark.kind and w.cell == mark.cell and w.id == mark.id) return workSteps(mark) - w.steps;
    return workSteps(mark);
}

pub fn chopTarget(s: *const Sim) !?Work {
    const mark = target(s) orelse return null;
    if (mark.kind == .building) {
        if (s.owner.lot == mark.id) return error.BuildingInUse;
        if (!contents(s, mark.id).empty()) return error.EmptyLockerFirst;
    }
    return mark;
}

pub fn harvest(s: *Sim, aimed: Work, event: *Event) !void {
    const st = &s.survival;
    var mark = aimed;
    const m = &park.world.get().map;
    const x: u16 = @intCast(@rem(mark.cell, m.n));
    const z: u16 = @intCast(@divTrunc(mark.cell, m.n));
    switch (mark.kind) {
        .tree => if (mark.id == 0 or m.treeAt(x, z) != mark.id) return,
        .building => if (building(s, mark.id) == null or !contents(s, mark.id).empty() or s.owner.lot == mark.id) return,
        .fence_h, .fence_v => {
            if ((if (mark.kind == .fence_h) z == 0 else x == 0) or !fence(.{ .x = x, .z = z, .axis = if (mark.kind == .fence_h) .x else .z })) return;
        },
        .snare => {},
    }
    const index = for (st.work.items, 0..) |w, i| {
        if (w.kind == mark.kind and w.cell == mark.cell) {
            if (w.id == mark.id) mark.steps = w.steps;
            break i;
        }
    } else st.work.items.len;
    mark.steps += 1;
    if (mark.steps < workSteps(mark)) {
        if (index < st.work.items.len) st.work.items[index] = mark else try st.work.append(alloc, mark);
        st.impact = mark;
        event.detail = "working";
        event.value = workSteps(mark) - mark.steps;
        return;
    }
    var wood: u16 = 1;
    switch (mark.kind) {
        .tree => {
            const row = @import("../wildlife/wild_plants.zig").now(&s.population.?.herd, mark.cell);
            const snag = row.stage == .snag;
            var draft = try edit.Draft.init(s);
            defer draft.deinit();
            draft.fell(@intCast(mark.cell));
            try draft.publish(s);
            wood = if (mark.id == 1) 4 else 12;
            // A sapling is poles, not logs.
            if (row.stage == .sapling) wood = @intFromFloat(@ceil(4 * @import("../wildlife/woodland.zig").sizeOf(row.fruit)));
            st.life.pack.fiber += @min(st.life.pack.room(.fiber), 2);
            const ecology = &s.population.?.herd.ecology;
            if (!snag) {
                ecology.lost_trees +|= 1;
                ecology.records.today.trees +|= 1;
            }
        },
        .building => {
            const kind = building(s, mark.id) orelse return error.NoSuchBuilding;
            wood = kind.wood() / 2;
            try construction.demolish(s, mark.id);
            retireLockers(s);
        },
        .snare => {
            for (st.sites.items, 0..) |site, i| {
                if (site.kind == .snare and site.cell == mark.cell) {
                    _ = st.sites.orderedRemove(i);
                    break;
                }
            } else return;
        },
        .fence_h, .fence_v => try edit.apply(s, &.{.{ .tool = .remove_fence, .x = x, .z = z, .axis = if (mark.kind == .fence_h) .x else .z }}),
    }
    // The landscape publish has already retired any work on a felled tree.
    if (mark.kind != .tree and index < st.work.items.len) _ = st.work.orderedRemove(index);
    const gained = @min(st.life.pack.room(.wood), wood);
    st.life.pack.wood += gained;
    st.records.timber +|= gained;
    st.impact = mark;
    event.detail = "wood";
    event.value = gained;
}
