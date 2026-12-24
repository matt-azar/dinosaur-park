//! Buildings are changed only at a tick boundary. Stage the records and
//! foundation together. Activation and incubation finish on a fixed tick.
const std = @import("std");
const park = @import("park");
const catalog = @import("../../integration/catalog.zig");
const records = @import("building_records.zig");
const site = @import("building_site.zig");
const hatch = @import("../dinosaurs/hatch.zig");
const feed = @import("building_feed.zig");
const venue = @import("venue_design.zig");
const tunnel = @import("dome.zig");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Draft = @import("../../world/edit.zig").Draft;
const Table = records.Table;
const Data = catalog.Data;
const Site = records.Site;

pub const Build = struct {
    type: []const u8,
    x: u16,
    z: u16,
    rotation: u8 = 0,
    door: ?Site = null, // new entrance for a new viewing dome
    dome: u32 = 0, // existing dome served by a new entrance
    food_theme: venue.Style = .juniper,
};
pub const Move = struct { id: u32, x: u16, z: u16, rotation: u8 = 0 };

pub fn definitions(s: *const Simulation) !*const Data {
    return if (s.catalog) |*c| c.data() else error.GeneratedParkRequired;
}

pub fn exhibited(s: *const Simulation, id: usize) bool {
    const herd = &s.population.?.herd;
    const d = herd.kernel.dinoRow(id);
    if (d.has(park.spatial.DEAD | park.spatial.CARRIED)) return false;
    const map = &park.world.get().map;
    const c = map.cellOf(d.x, d.z);
    const region = if (map.isWater(c.x, c.z)) blk: {
        const bank = herd.plans[id].home;
        break :blk if (bank >= 0) map.region[@intCast(bank)] else -1;
    } else map.regionAt(c.x, c.z);
    return map.isExhibit(region);
}

fn canOpen(s: *const Simulation, data: *const Data) !void {
    if (s.buildings.count(data, .hq, s.time.tick) == 0) return error.HeadquartersRequired;
    const k = s.population.?.herd.kernel;
    for (k.d_live, 0..) |live, id| {
        if (live != 0 and exhibited(s, id)) return;
    }
    return error.ExhibitDinosaurRequired;
}

pub fn commit(s: *Simulation, draft: *Draft, next: *Table) !void {
    // A design is a starting layout. Its clock never runs while editing.
    if (s.scenario.status == .editing) for (next.rows.items) |*e| {
        e.ready = 0;
    };
    try draft.publishWith(s, next);
    std.mem.swap(Table, next, &s.buildings);
    s.buildings.reschedule(s.time.tick);
}

fn foundation(draft: *Draft, b: *const catalog.Building, loc: Site) !void {
    try site.place(&draft.grid, b, loc);
    const land = @import("../vehicles/vehicle_garage.zig").yard(&park.world.get().map, b, loc) orelse return;
    if (land.x1 <= land.x0 or land.z1 <= land.z0) return;
    // Only clear the apron in the draft. Cancelling a placement, loading or
    // rebuilding a route must never remove trees planted later by a player.
    try draft.paint(.{ .tool = .clear, .x = @intCast(land.x0), .z = @intCast(land.z0), .width = @intCast(land.x1 - land.x0), .depth = @intCast(land.z1 - land.z0) });
}

pub fn available(s: *const Simulation, index: u16) !void {
    const data = try definitions(s);
    const b = &data.buildings[index];
    if ((b.kind == .hut or b.kind == .lookout) and !s.isReserve()) return error.ReserveRequired;
    // Matt removed billboards on 2026-12-21. Older saves keep theirs, inert.
    if (b.kind == .billboard) return error.BuildingRetired;
    if (s.research) |*state| try state.checkUnlock(data, b.id);
    if (b.kind == .entrance) {
        const count = s.buildings.count(data, .entrance, records.never);
        if (count >= 2) return error.EntranceLimit;
        if (count == 0) try canOpen(s, data);
    }
    if (b.unique) for (s.buildings.rows.items) |e| {
        if (e.kind == index) return error.DuplicateBuilding;
    };
    if (!s.isReserve()) try s.economy.?.check(.{ .category = .construction, .amount = @import("../economy/economy.zig").buildCost(data, &s.buildings, index) });
}
pub fn build(s: *Simulation, req: Build) !u32 {
    return planBuild(s, req, true);
}

/// Cursor estimates validate the same lot, door and foundation in a
/// scratch map without installing it or changing IDs in the live park.
pub fn planBuild(s: *Simulation, req: Build, submit: bool) !u32 {
    const data = try definitions(s);
    const index = try records.typeIndex(data, req.type);
    const b = &data.buildings[index];
    if (req.food_theme != .juniper and !venue.themed(b.id)) return error.InvalidFoodTheme;
    try available(s, index);
    if ((b.kind == .dome_entrance) != (req.dome != 0) or (b.kind == .dome) != (req.door != null)) return error.InvalidDomePair;
    var next = try s.buildings.copy(s.allocator);
    defer next.deinit(s.allocator);
    const loc = Site{ .x = req.x, .z = req.z, .rotation = req.rotation };
    const id = try next.add(s.allocator, data, index, loc, s.time.tick);
    next.rows.items[next.index(id).?].food_theme = req.food_theme;
    var draft = try Draft.init(s);
    defer draft.deinit();
    if (b.kind == .dome) {
        const map = &park.world.get().map;
        if (!map.isExhibit(map.regionAt(loc.x, loc.z))) return error.ExhibitRequired;
        const kind = try records.typeIndex(data, "dome_entrance");
        if (data.buildings[kind].kind != .dome_entrance) return error.InvalidDomePair;
        const doorway = try next.add(s.allocator, data, kind, req.door.?, s.time.tick);
        try tunnel.link(data, &next.rows.items[next.index(doorway).?], next.get(id).?);
        next.rows.items[next.index(id).?].pair = doorway;
        try site.place(&draft.grid, &data.buildings[kind], req.door.?);
    } else if (b.kind == .dome_entrance) {
        const deck = s.buildings.get(req.dome) orelse return error.InvalidDomePair;
        try tunnel.link(data, &next.rows.items[next.index(id).?], deck);
    }
    try foundation(&draft, b, loc);
    if (b.kind == .dome or b.kind == .dome_entrance) tunnel.reconnect(&next, data);
    if (submit) try commit(s, &draft, &next);
    return id;
}

pub const Hold = enum { owner, eggs, bookings, occupied };

/// A move preserves the lot ID, reservations and unfinished incubation.
/// Do not detach a vehicle on duty or destroy prepaid rooms and eggs.
pub fn restriction(s: *const Simulation, e: records.Entry, removing: bool) ?Hold {
    if (removing and e.eggs[0] != null) return .eggs;
    if (tunnel.ownerInside(s, e) and (!removing or (s.owner.mode != .room and s.owner.mode != .deck) or
        s.story.talk != null or s.owner.until_morning != 0 or s.survival.life.asleep)) return .owner;
    if (e.flight != null or s.ops.holdsSite(e.id, !removing)) return .occupied;
    const data = s.catalog.?.data();
    for (s.visits.parties.items) |*p| {
        if (removing and p.lodging == e.id) return .bookings;
        if (p.phase == .riding and tunnel.includes(&s.buildings, data, e, p.goal.lot)) return .occupied;
    }
    return null;
}

/// Call only after the draft is installed. A failed placement or a hover
/// cannot serve a guest. Keep their original entrance as the exit.
fn vacate(s: *Simulation, previous: *const Table, e: records.Entry) void {
    const data = s.catalog.?.data();
    if (tunnel.includes(previous, data, e, s.owner.lot)) @import("../player/owner.zig").leaveLot(s);
    for (s.visits.parties.items) |*party| {
        if (party.phase == .serving and tunnel.includes(previous, data, e, party.goal.lot))
            @import("../visitors/visitor_service.zig").finishAt(s, party, previous);
    }
}

pub fn relocate(s: *Simulation, req: Move) !void {
    try planMove(s, req, true);
}

pub fn planMove(s: *Simulation, req: Move, submit: bool) !void {
    const data = try definitions(s);
    const i = s.buildings.index(req.id) orelse return error.NoSuchBuilding;
    const e = s.buildings.rows.items[i];
    const b = e.definition(data);
    if (b.kind == .ruin) return error.HiddenBuilding;
    const loc = Site{ .x = req.x, .z = req.z, .rotation = req.rotation };
    if (std.meta.eql(e.site, loc)) return error.NoChange;
    if (restriction(s, e, false) != null) return error.BuildingInUse;
    try tunnel.move(&s.buildings, data, e, loc);
    if (b.kind == .dome and !e.contains(data, loc.x, loc.z)) {
        const map = &park.world.get().map;
        if (!map.isExhibit(map.regionAt(loc.x, loc.z))) return error.ExhibitRequired;
    }
    var draft = try Draft.init(s);
    defer draft.deinit();
    site.erase(&draft.grid, b, e.site);
    if (b.kind == .entrance) {
        const n: usize = draft.grid.h.n;
        const old: usize = @intCast(site.front(n, b, e.site));
        var moved = e;
        moved.site = loc;
        if (moved.contains(data, @intCast(old % n), @intCast(old / n))) draft.grid.path[old] = 0;
    }
    try foundation(&draft, b, loc);
    if (!submit) return;
    var next = try s.buildings.copy(s.allocator);
    defer next.deinit(s.allocator);
    next.rows.items[i].site = loc;
    if (b.kind == .dome or b.kind == .dome_entrance) tunnel.reconnect(&next, data);
    try commit(s, &draft, &next);
    s.ops.moved(e.id);
    vacate(s, &next, e);
}

pub fn demolish(s: *Simulation, id: u32) !void {
    return erase(s, id, false, true);
}

pub fn checkRemoval(s: *Simulation, id: u32) !void {
    return erase(s, id, false, false);
}

/// Story destruction grants no refund. A closed park can lose its HQ
/// and must rebuild it before reopening. Occupancy checks still apply.
pub fn wreck(s: *Simulation, id: u32) !void {
    return erase(s, id, true, true);
}

fn erase(s: *Simulation, id: u32, emergency: bool, submit: bool) !void {
    const data = try definitions(s);
    const i = s.buildings.index(id) orelse return error.NoSuchBuilding;
    const e = s.buildings.rows.items[i];
    const b = e.definition(data);
    if (b.kind == .ruin) return error.HiddenBuilding;
    // BuildTool only allows the entrance to be relocated, even when closed.
    if (b.kind == .entrance) return error.MoveEntranceInstead;
    if (restriction(s, e, true)) |block|
        return if (block == .eggs) error.HatcheryBusy else error.BuildingInUse;
    var draft = try Draft.init(s);
    defer draft.deinit();
    var next = try s.buildings.copy(s.allocator);
    defer next.deinit(s.allocator);
    site.erase(&draft.grid, b, e.site);
    _ = next.rows.orderedRemove(i);
    if (b.kind == .dome or b.kind == .dome_entrance) tunnel.reconnect(&next, data);
    if (b.kind == .hq and (!emergency or next.open) and next.count(data, .entrance, records.never) != 0) return error.HeadquartersRequired;
    if (!submit) return;
    try commit(s, &draft, &next);
    vacate(s, &next, e);
    if (e.ready <= s.time.tick) @import("../staff/staff_roster.zig").closed(s, e.id, b.kind);
    s.visits.eraseLot(e.id);
    if (s.economy) |*book| book.studies.close(e.id);
}

pub fn setOpen(s: *Simulation, yes: bool) !void {
    const data = try definitions(s);
    if (s.buildings.open == yes) return error.NoChange;
    if (yes) {
        if (@import("../missions/story.zig").shut(s)) return error.ClosedForInvestigation;
        if (s.buildings.count(data, .entrance, s.time.tick) == 0) return error.EntranceRequired;
        try canOpen(s, data);
    }
    s.buildings.open = yes;
}

pub const Incubator = struct { row: usize, slot: usize, species: u16, due: u64 };

/// The same slot, eligibility and budget check is used for the hatchery
/// window and for the final command. Looking at an egg has no side effects.
pub fn incubator(s: *const Simulation, name: []const u8) !Incubator {
    const data = try definitions(s);
    const species = try hatch.speciesIndex(data, name);
    if (s.research) |*state| try state.canHatch(data, species);
    var found = false;
    for (s.buildings.rows.items, 0..) |*e, row| {
        if (e.ready > s.time.tick or e.definition(data).kind != .hatchery) continue;
        found = true;
        for (e.eggs, 0..) |slot, index| {
            if (slot != null) continue;
            try s.economy.?.check(.{ .category = .incubation, .amount = data.species[species].cost });
            const due = s.time.tick + records.incubation(data);
            if (due > std.math.maxInt(i64)) return error.TickOverflow;
            return .{ .row = row, .slot = index, .species = @intCast(species), .due = due };
        }
    }
    return if (found) error.HatcheryBusy else error.HatcheryRequired;
}

pub fn incubate(s: *Simulation, name: []const u8, target: ?records.Target) !u32 {
    const choice = try incubator(s, name);
    if (target) |spot| try hatch.check(&s.population.?, try definitions(s), .{ .species = name, .x = spot.x, .z = spot.z });
    const entry = &s.buildings.rows.items[choice.row];
    entry.eggs[choice.slot] = .{ .species = choice.species, .target = target, .due = choice.due };
    s.buildings.next_due = @min(s.buildings.next_due, choice.due);
    return entry.id;
}

/// Consume a waiting hatchling only after a successful placement or
/// preflighted sale. Failed placements leave the same animal available.
pub fn takeReady(s: *Simulation, name: []const u8, target: ?records.Target) !?@import("../simulation/entities.zig").Handle {
    const data = try definitions(s);
    const species = try hatch.speciesIndex(data, name);
    const waiting = &s.buildings.waiting[species];
    if (waiting.* == 0) return error.NoHatchlingReady;
    const h = if (target) |spot| try spawn(s, name, spot) else null;
    waiting.* -= 1;
    if (h != null) refreshStock(s);
    return h;
}

pub fn refreshStock(s: *Simulation) void {
    const data = definitions(s) catch return;
    feed.refreshStock(&park.world.get().map, &s.population.?.herd, data, s.buildings.rows.items, s.time.tick);
}

fn spawn(s: *Simulation, name: []const u8, spot: records.Target) !@import("../simulation/entities.zig").Handle {
    const data = try definitions(s);
    const genome = if (s.research) |*state| state.r.species[try hatch.speciesIndex(data, name)].genome else 1;
    return hatch.spawnWithGenome(&s.population.?, data, .{ .species = name, .x = spot.x, .z = spot.z }, genome);
}

// Older saves and the viewer reserve a release site up front. Keep
// their refund contract if an edit invalidates it during incubation.
fn releasePlanned(s: *Simulation, id: u32, name: []const u8, spot: records.Target, cost: u32) !void {
    const now = s.time.tick;
    const h = spawn(s, name, spot) catch |err| {
        if (err == error.OutOfMemory) return err;
        if (s.economy) |*ledger| {
            const line = @import("../economy/economy.zig").Line{ .category = .refunds, .amount = cost };
            try ledger.check(line);
            ledger.record(line, &s.events, now, 0);
        }
        s.events.emit(.{ .tick = now, .kind = .hatch_failed, .value = id, .detail = @errorName(err) });
        return;
    };
    refreshStock(s);
    s.events.emit(.{ .tick = now, .kind = .hatched, .value = id, .detail = name, .subject = h });
}

/// Batch simultaneous completions into one map update. The host sees
/// building and hatch events before commands scheduled for this same tick.
pub fn tick(s: *Simulation) !void {
    const now = s.time.tick;
    if (s.buildings.next_due > now) return;
    const data = try definitions(s);
    const first_gate = s.buildings.count(data, .entrance, now - 1) == 0;
    for (s.buildings.rows.items) |e| {
        if (e.ready != now) continue;
        var draft = try Draft.init(s);
        defer draft.deinit();
        try draft.publish(s);
        break;
    }
    for (s.buildings.rows.items) |*e| {
        @import("../visitors/attractions.zig").tick(s, e);
        if (e.ready == now) s.events.emit(.{ .tick = now, .kind = .completed, .value = e.id, .detail = e.definition(data).id });
        while (e.eggs[0]) |egg| {
            if (egg.due > now) break;
            const name = data.species[egg.species].id;
            if (egg.target) |spot| {
                try releasePlanned(s, e.id, name, spot, data.species[egg.species].cost);
            } else {
                const waiting = &s.buildings.waiting[egg.species];
                waiting.* = try std.math.add(u64, waiting.*, 1);
                s.events.emit(.{ .tick = now, .kind = .hatchling_ready, .value = e.id, .detail = name });
            }
            for (1..e.eggs.len) |i| e.eggs[i - 1] = e.eggs[i];
            e.eggs[e.eggs.len - 1] = null;
        }
    }
    s.buildings.reschedule(now);
    if (first_gate and s.buildings.count(data, .entrance, now) != 0) {
        canOpen(s, data) catch |err| {
            s.events.emit(.{ .tick = now, .kind = .park_closed, .detail = @errorName(err) });
            return;
        };
        s.buildings.open = true;
        s.events.emit(.{ .tick = now, .kind = .park_opened });
    }
}

/// Current, reachable path for service. A player can restore it by
/// reconnecting a path, without replacing the venue or losing its ID.
pub fn door(e: records.Entry, data: *const Data, now: u64) i32 {
    if (now < e.ready) return -1;
    const m = &park.world.get().map;
    const id = site.access(m, e.definition(data), e.site);
    if (id < 0 or m.reach[@intCast(id)] == 0) return -1;
    return id;
}

pub fn inspect(s: *const Simulation, out: *std.Io.Writer) !void {
    const data = try definitions(s);
    const m = &park.world.get().map;
    const table = &s.buildings;
    const now = s.time.tick;
    try out.print("BUILDINGS tick={d} count={d} open={} next_id={d} gates={d},{d} feeder_sides={d} release_gates={d}\n", .{
        now, table.rows.items.len, table.open, table.next_id, m.gate[0], m.gate[1], s.population.?.herd.feeders.len, s.population.?.herd.stock.feeders.len,
    });
    for (table.rows.items) |e| {
        const b = e.definition(data);
        const w, const d = e.size(data);
        try out.print("LOT id={d} type={s} x={d} z={d} rotation={d} width={d} depth={d} ready={d} complete={} access={d} connected={} pair={d} service={s}", .{
            e.id,                                                  b.id, e.site.x, e.site.z, e.site.rotation, w, d, e.ready, e.ready <= now, site.access(m, b, e.site), door(e, data, now) >= 0, e.pair,
            if (b.serves) |service| @tagName(service) else "none",
        });
        for (b.also) |service| try out.print(",{s}", .{@tagName(service)});
        if (e.canBreak(data)) try out.print(" wear={d} broken={}", .{ e.wear, e.broken or s.ops.repairing(e.id) });
        for (e.eggs) |slot| {
            const egg = slot orelse break;
            try out.print(" egg={s} hatch={d}", .{ data.species[egg.species].id, egg.due });
            if (egg.target) |spot| try out.print(" target={d},{d}", .{ spot.x, spot.z }) else try out.writeAll(" target=deferred");
        }
        try out.writeByte('\n');
    }
    for (data.species, 0..) |species, i| {
        if (table.waiting[i] > 0) try out.print("READY species={s} count={d}\n", .{ species.id, table.waiting[i] });
    }
}

test {
    _ = @import("construction_test.zig");
}
