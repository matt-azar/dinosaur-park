//! A viewing dome can have several entrances. Each hut points at the
//! dome it serves. The dome remembers one exit for direct deck journeys.
//! Lot IDs survive a move, and either end can stand alone after removal.
const records = @import("building_records.zig");
const Table = records.Table;
const Entry = records.Entry;
const Data = @import("../../integration/catalog.zig").Data;
const Sim = @import("../simulation/simulation.zig").Simulation;

// BuildTool.DOME_REACH, in half cells so odd and even footprints agree.
const reach2 = 60 * 60;

fn separation(data: *const Data, a: Entry, b: Entry) i64 {
    const aw, const ad = a.size(data);
    const bw, const bd = b.size(data);
    const dx = (@as(i64, a.site.x) - b.site.x) * 2 + aw - bw;
    const dz = (@as(i64, a.site.z) - b.site.z) * 2 + ad - bd;
    return dx * dx + dz * dz;
}

fn nearest(table: *const Table, data: *const Data, hut: Entry) u32 {
    var best: i64 = reach2;
    var id: u32 = 0;
    for (table.rows.items) |e| {
        if (e.definition(data).kind != .dome) continue;
        const distance = separation(data, hut, e);
        if (distance >= best) continue;
        best = distance;
        id = e.id;
    }
    return id;
}

pub fn link(data: *const Data, hut: *Entry, deck: Entry) !void {
    if (deck.definition(data).kind != .dome) return error.InvalidDomePair;
    if (separation(data, hut.*, deck) >= reach2) return error.DomeTooFar;
    hut.pair = deck.id;
}

/// Keep explicit destinations intact, let orphaned entrances find the
/// nearest dome in range, and replace a lost primary exit. Run only when
/// placing, moving or removing a tunnel endpoint.
pub fn reconnect(table: *Table, data: *const Data) void {
    for (table.rows.items) |*e| {
        if (e.definition(data).kind == .dome and e.pair != 0 and table.get(e.pair) == null) e.pair = 0;
    }
    for (table.rows.items) |*e| {
        if (e.definition(data).kind != .dome_entrance) continue;
        if (e.pair == 0 or table.get(e.pair) == null) e.pair = nearest(table, data, e.*);
        if (e.pair == 0) continue;
        const deck = &table.rows.items[table.index(e.pair).?];
        if (deck.pair == 0) deck.pair = e.id;
    }
}

pub fn validate(table: *const Table, data: *const Data, e: Entry) !void {
    const kind = e.definition(data).kind;
    if (e.pair == 0) {
        if (kind == .dome_entrance and nearest(table, data, e) != 0) return error.InvalidDomePair;
        return;
    }
    const other = table.get(e.pair) orelse return error.InvalidDomePair;
    switch (kind) {
        .dome => if (other.definition(data).kind != .dome_entrance or other.pair != e.id) return error.InvalidDomePair,
        .dome_entrance => if (other.definition(data).kind != .dome or other.pair == 0) return error.InvalidDomePair,
        else => return error.InvalidDomePair,
    }
    if (separation(data, e, other) >= reach2) return error.DomeTooFar;
}

pub fn move(table: *const Table, data: *const Data, e: Entry, site: records.Site) !void {
    var changed = e;
    changed.site = site;
    switch (e.definition(data).kind) {
        .dome => for (table.rows.items) |hut| {
            if (hut.pair == e.id and separation(data, changed, hut) >= reach2) return error.DomeTooFar;
        },
        .dome_entrance => if (table.get(e.pair)) |deck| {
            if (separation(data, changed, deck) >= reach2) return error.DomeTooFar;
        },
        else => {},
    }
}

pub fn ownerInside(s: *const Sim, e: Entry) bool {
    const here = s.owner.lot;
    if (here == 0) return false;
    if (here == e.id or here == e.pair) return true;
    if (e.definition(s.catalog.?.data()).kind != .dome) return false;
    const hut = s.buildings.get(here) orelse return false;
    return hut.pair == e.id;
}

pub fn guestsInside(s: *const Sim, e: Entry) bool {
    if (s.visits.activeAt(e.id) or (e.pair != 0 and s.visits.activeAt(e.pair))) return true;
    if (e.definition(s.catalog.?.data()).kind == .dome) {
        for (s.buildings.rows.items) |hut| {
            if (hut.pair == e.id and hut.id != e.pair and s.visits.activeAt(hut.id)) return true;
        }
    }
    return false;
}
