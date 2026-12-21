//! The coastal research station. Search each ruin once during a run.
//! Notes also live in the journal, so they last beyond a successful rescue.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const text = @import("survival_notes.zig");
pub const Note = text.Note;
pub const note_count = text.stories.len;

pub fn note(index: u32) Note {
    if (index >= note_count) return .{ .title = "Weathered note", .text = "The writing has faded." };
    return text.stories[index];
}
const HZ = @import("../../integration/clock.zig").HZ;
const Event = @import("../simulation/events.zig").Event;
const Entry = @import("../buildings/building_records.zig").Entry;
const pool = @import("survival_truck.zig");
const Handle = @import("../simulation/entities.zig").Handle;
const Point = park.map.Point;
const Text = []const u8;

pub const Part = enum {
    battery,
    handset,
    tuning_coil,
    antenna_lead,

    pub fn name(part: Part) Text {
        return switch (part) {
            .battery => "battery",
            .handset => "handset",
            .tuning_coil => "tuning coil",
            .antenna_lead => "antenna lead",
        };
    }
};
pub const parts = std.enums.values(Part);
pub const garage_note = text.sites.garage;
pub const relay_note = text.sites.relay;
pub const ordinary_notes = text.sites.ordinary;
pub const Kind = enum {
    relay,
    lab,
    bunkhouse,
    shed,
    tank,
    truck,
    garage,

    pub fn id(kind: Kind) Text {
        return switch (kind) {
            inline else => |tag| "ruin_" ++ @tagName(tag),
        };
    }
    pub fn searchable(kind: Kind) bool {
        return switch (kind) {
            .lab, .bunkhouse, .shed, .truck => true,
            else => false,
        };
    }
};
pub const Site = struct {
    lot: u32 = 0,
    kind: Kind = .relay,
    part: ?Part = null,
    story: ?u8 = null,
    searched: bool = false,
    crate: ?u32 = null,
    opened: bool = false,
};
pub const Card = struct { index: u8, left: u16 = 40 * HZ, x: f64, z: f64 };
pub const Evacuation = enum { idle, called, approaching, landed, leaving };
pub const radio_wait = 120 * HZ;
// EvacFlight.sim_tick measured at 15 Hz in the reference reserve.
// The 120 s call delay precedes the approach from 600 m offshore.
pub const arrival = 437;
pub const stay = 240 * HZ;
pub const departure = 284;
pub const limit = 1 + 12 * 3 + 1; // relay, up to two extras per site, garage
pub const State = struct {
    sites: [limit]Site = @splat(.{}),
    count: u8 = 0,
    pad: u32 = 0,
    flight: Evacuation = .idle,
    timer: u16 = 0,
    rescues: u32 = 0,
    best: u64 = 0,
    last: u64 = 0,
    missed: bool = false,
    read: [note_count]u8 = @splat(0),
    written: u8 = 0,
    card: ?Card = null,
    truck: ?Handle = null,
    tools: u8 = 0,
    fixed: bool = false,
    heading: f64 = 0,

    pub fn list(st: *const State) []const Site {
        return st.sites[0..st.count];
    }
    pub fn has(st: *const State, part: Part) bool {
        for (st.list()) |site| if (site.part == part) return site.searched;
        return false;
    }
    pub fn found(st: *const State) u8 {
        var n: u8 = 0;
        for (st.list()) |site| n += @intFromBool(site.searched and site.part != null);
        return n;
    }
    fn seen(st: *const State, index: u8) ?usize {
        return std.mem.findScalar(u8, st.read[0..st.written], index);
    }
    pub fn remaining(st: *const State) u32 {
        const ticks: u32 = if (st.flight == .called) arrival else 0;
        return (ticks + st.timer + HZ - 1) / HZ;
    }
};

pub fn validate(s: *const Sim) !void {
    const st = &s.survival.outpost;
    const m = &park.world.get().map;
    var ruins: usize = 0;
    if (s.catalog) |*c| for (s.buildings.rows.items) |entry| {
        if (entry.definition(c.data()).kind == .ruin) ruins += 1;
    };
    if (ruins != st.count or st.count > limit) return error.InvalidOutpost;
    try pool.validate(s);
    if (st.count == 0) return;
    if ((s.progress.mode != .reserve and !s.isSurvival()) or st.written > note_count or
        st.sites[0].kind != .relay or st.pad >= m.n * m.n or st.last > s.time.tick or st.best > st.last or
        (st.rescues == 0 and (st.best != 0 or st.last != 0))) return error.InvalidOutpost;
    const max_time: u16 = switch (st.flight) {
        .idle => 0,
        .called => radio_wait,
        // A save from the longer 31 s approach can have extra time
        // remaining at the seaward end of the flight.
        .approaching => 31 * HZ,
        .landed => stay,
        .leaving => departure,
    };
    if ((st.timer == 0) != (max_time == 0) or st.timer > max_time or
        (st.flight != .idle and st.flight != .leaving and st.found() != parts.len)) return error.InvalidOutpostFlight;
    var available: [note_count]bool = @splat(false);
    var assigned: [parts.len]bool = @splat(false);
    var last: u32 = 0;
    for (st.list(), 0..) |site, i| {
        const lot = s.buildings.get(site.lot) orelse return error.InvalidOutpostLot;
        const def = lot.definition(s.catalog.?.data());
        if (site.lot <= last or (site.kind == .relay) != (i == 0) or !std.mem.eql(u8, site.kind.id(), def.id) or
            (site.kind == .garage and i + 1 != st.count) or (site.searched and !site.kind.searchable()) or (site.opened and site.crate == null)) return error.InvalidOutpostLot;
        if (site.crate) |cell| {
            if (cell >= m.n * m.n or cell != @import("../buildings/building_site.zig").front(@intCast(m.n), def, lot.site)) return error.InvalidOutpostCrate;
        }
        if (site.part) |part| {
            if (!site.kind.searchable() or assigned[@backingInt(part)]) return error.InvalidOutpostPart;
            assigned[@backingInt(part)] = true;
        }
        if (site.story) |index| {
            if (index >= note_count or available[index] or (index == garage_note) != (site.kind == .garage) or
                (index == relay_note) != (site.kind == .relay) or (site.searched and st.seen(index) == null)) return error.InvalidOutpostNote;
            available[index] = true;
        }
        last = site.lot;
    }
    if (!available[relay_note] or (st.truck != null) != available[garage_note] or
        (st.tools & pool.Spot.bench.bit() != 0 and st.seen(garage_note) == null)) return error.InvalidOutpostNote;
    if (std.mem.findScalar(bool, &assigned, false) != null) return error.InvalidOutpostPart;
    for (st.read[0..st.written], 0..) |index, k| if (index >= note_count or !available[index] or st.seen(index) != k) return error.InvalidOutpostNote;
    if (st.card) |c| {
        const edge = real(m.n) * m.cellSize();
        if (st.seen(c.index) == null or c.left == 0 or c.left > 40 * HZ or c.x < 0 or c.z < 0 or c.x >= edge or c.z >= edge) return error.InvalidOutpostNote;
    }
}

pub fn point(cell: u32) Point {
    const m = &park.world.get().map;
    const n: u32 = @intCast(m.n);
    return m.cellCenter(cell % n, cell / n);
}
pub fn center(s: *const Sim, lot: Entry) Point {
    const w, const d = lot.size(s.catalog.?.data());
    const size = park.world.get().map.cellSize() * 0.5;
    return .{ .y = 0, .x = real(lot.site.x * 2 + w) * size, .z = real(lot.site.z * 2 + d) * size };
}
fn real(value: anytype) f64 {
    return @floatFromInt(value);
}
fn gap(s: *const Sim, lot: Entry) f64 {
    const w, const d = lot.size(s.catalog.?.data());
    const c = center(s, lot);
    const half = park.world.get().map.cellSize() * 0.5;
    return std.math.hypot(@max(0, @abs(c.x - s.owner.x) - real(w) * half), @max(0, @abs(c.z - s.owner.z) - real(d) * half));
}

pub fn show(s: *Sim, index: u8) !void {
    const st = &s.survival.outpost;
    s.survival.controls.reading = 0;
    st.card = .{ .index = index, .x = s.owner.x, .z = s.owner.z };
    if (st.seen(index) == null) {
        try @import("../missions/story.zig").journal(s, .outpost, index);
        st.read[st.written] = index;
        st.written += 1;
    }
}

pub fn nextNote(s: *Sim, event: *Event) !void {
    const st = &s.survival.outpost;
    if (st.written == 0) return error.NoNotesFound;
    const next = if (st.card) |c| st.seen(c.index).? + 1 else 0;
    if (next >= st.written) {
        st.card = null;
        s.survival.controls.reading = 0;
        event.detail = "close_note";
    } else {
        try show(s, st.read[next]);
        event.value = @intCast(next + 1);
    }
}

pub const Interaction = struct {
    act: enum { search, crate, radio, call, board, spot, fix, inspect, drive },
    spot: pool.Spot = .bench,
    kind: Kind = .relay,
    index: u8 = 0,

    pub fn prompt(t: Interaction) Text {
        return switch (t.act) {
            .search => switch (t.kind) {
                .lab => "F   Search the old laboratory",
                .bunkhouse => "F   Search the bunkhouse",
                .shed => "F   Search the storage shed",
                .truck => "F   Search the abandoned truck",
                else => "F   Search",
            },
            .crate => "F   Open the supply crate",
            .radio => "F   Read the card by the radio",
            .call => "F   Call for evacuation",
            .board => "F   Board the rescue helicopter",
            .spot => switch (t.spot) {
                .bench => "F   Check the workbench",
                .boxes => "F   Open the boxes by the back wall",
                .crate => "F   Search the crate by the door",
            },
            .inspect => "F   Inspect the old truck",
            .fix => "F   Fit the three truck parts",
            .drive => "F   Drive the old truck",
        };
    }
};

fn distance(s: *const Sim, cell: u32) f64 {
    const at = point(cell);
    return std.math.hypot(at.x - s.owner.x, at.z - s.owner.z);
}
pub fn target(s: *const Sim) ?Interaction {
    const st = &s.survival.outpost;
    if (st.count == 0 or !s.owner.exposed()) return null;
    if (st.flight == .landed and distance(s, st.pad) < 7) return .{ .act = .board };
    if (pool.target(s)) |action| return action;
    for (st.list(), 0..) |site, i| {
        const lot = s.buildings.get(site.lot) orelse continue;
        if (site.crate) |cell| {
            // A full pack must not hide the search of the ruin behind it.
            if (!site.opened and distance(s, cell) < 2.2 and s.survival.gear.spare < @import("survival_gear.zig").capacity)
                return .{ .act = .crate, .index = @intCast(i) };
        }
        if (site.searched or gap(s, lot) > 2.2) continue;
        if (site.kind == .relay) {
            if ((st.flight == .idle or (st.flight == .leaving and st.missed)) and st.found() == parts.len) return .{ .act = .call };
            if (st.flight == .idle) return .{ .act = .radio };
        }
        if (site.kind.searchable()) return .{ .act = .search, .kind = site.kind, .index = @intCast(i) };
    }
    return null;
}

pub fn use(s: *Sim, t: Interaction, event: *Event) !void {
    const st = &s.survival.outpost;
    const site = &st.sites[t.index];
    event.detail = @tagName(t.act);
    switch (t.act) {
        .spot, .fix, .inspect, .drive => try pool.use(s, t, event),
        .crate => {
            const gear = &s.survival.gear;
            event.value = try gear.crate(s, t.index);
            site.opened = gear.left[t.index] == 0;
            event.detail = "rounds";
        },
        .search => {
            site.searched = true;
            if (site.story) |index| try show(s, index);
            if (site.part) |part| {
                event.detail = part.name();
                event.value = st.found();
            } else event.detail = if (site.story == null) "empty_ruin" else "found_note";
        },
        .radio, .call => {
            if (t.act == .radio or st.seen(relay_note) == null) try show(s, relay_note);
            event.value = st.found();
            if (t.act == .call) {
                st.flight = .called;
                st.timer = radio_wait;
                st.missed = false;
                event.detail = "coast_station";
            }
        },
        .board => {
            const life = &s.survival.life;
            const elapsed = life.elapsed;
            if (st.rescues == 0 or elapsed < st.best) st.best = elapsed;
            st.rescues +|= 1;
            st.last = elapsed;
            st.flight = .leaving;
            st.timer = departure;
            st.missed = false;
            st.card = null;
            for (st.sites[0..st.count]) |*row| {
                row.searched = false;
                row.opened = false;
            }
            pool.reset(s);
            s.survival.gear.finish(true);
            s.survival.volleys.flights.clearRetainingCapacity();
            s.survival.trophies.len = 0;
            s.survival.controls = .{};
            s.survival.records.longest = @max(elapsed, s.survival.records.longest);
            s.survival.records.last_life = elapsed;
            life.* = .{ .home = life.home, .rolls = life.rolls };
            const p = &s.owner;
            p.mode = .map;
            p.health = 1;
            p.hunger = 0.1;
            p.thirst = 0.1;
            p.energy = 1;
            p.stance = .stand;
            p.swimming = false;
            p.stop();
            event.detail = "rescued";
            event.value = @intCast(elapsed / HZ);
        },
    }
}

pub fn tick(s: *Sim) void {
    const st = &s.survival.outpost;
    if (st.count == 0) return;
    const timing = @import("control_time.zig");
    timing.read(s, if (s.survival.live_controls) 0 else timing.tick);
    if (st.timer == 0) return;
    st.timer -= 1;
    if (st.timer != 0) return;
    const what: Text = switch (st.flight) {
        .idle => return,
        .called => blk: {
            st.flight = .approaching;
            st.timer = arrival;
            break :blk "helicopter_approaching";
        },
        .approaching => blk: {
            st.flight = .landed;
            st.timer = stay;
            break :blk "helicopter_landed";
        },
        .landed => blk: {
            st.flight = .leaving;
            st.timer = departure;
            st.missed = true;
            break :blk "helicopter_left";
        },
        .leaving => {
            st.flight = .idle;
            return;
        },
    };
    s.events.emit(.{ .tick = s.time.tick, .kind = .survival_action, .detail = what, .value = st.timer / HZ });
}

pub fn inspect(s: *const Sim, out: *std.Io.Writer) !void {
    const st = &s.survival.outpost;
    if (st.count == 0) return;
    const n: u32 = @intCast(park.world.get().map.n);
    try out.print("OUTPOST sites={d} notes={d} parts={d}/{d} flight={s} seconds={d} pad={d},{d} rescued={d} last={d:.2} best={d:.2}\n", .{
        st.count, st.written, st.found(), parts.len, @tagName(st.flight), st.remaining(), st.pad % n, st.pad / n, st.rescues, real(st.last) / HZ, real(st.best) / HZ,
    });
    for (st.list()) |site| {
        const lot = s.buildings.get(site.lot).?;
        var door = lot.site;
        if (site.kind == .garage) door.rotation = (door.rotation + 1) % 4;
        const front: u32 = @intCast(@import("../buildings/building_site.zig").front(n, lot.definition(s.catalog.?.data()), door));
        try out.print("RUIN id={d} type={s} door={d},{d} searched={} crate={s} part={s}\n", .{
            site.lot,                                                                 @tagName(site.kind),                                                     front % n, front / n, site.searched,
            if (site.crate == null) "none" else if (site.opened) "empty" else "full", if (site.searched and site.part != null) @tagName(site.part.?) else "-",
        });
    }
    if (st.truck) |h| {
        const e = s.population.?.registry.read(h).?;
        try out.print("TRUCK parts={d}/3 fixed={} x={d:.2} z={d:.2} heading={d:.4}\n", .{ @popCount(st.tools), st.fixed, e.x, e.z, st.heading });
    }
    for (st.read[0..st.written]) |index| try out.print("NOTE id={d} title={s}\n", .{ index, note(index).title });
}
